# Desktop-Hosted PlayOS Session (Sprint 135)

Status: implemented 2026-12-31. Related: [Sprint 135](sprints/Sprint-135.md),
[ADR-0027](adr/ADR-0027-desktop-session-fidelity-path.md),
[sdk-desktop-shim.md](sdk-desktop-shim.md), [testing.md](testing.md),
`playos-tools/docs/session.md`.

## Purpose

The `desktop` SDK profile runs a game in a plain host window with a stub `libplayos`
and no PlayOS UI. The `session` profile runs the **same PlayOS userspace** — the real
`playos-compositor`, `playos-shell` (raylib PlayOS backend), `playos-overlay` and a
session-profile game — inside a nested Wayland window on a developer's Linux desktop
(or WSL2/WSLg). It is the high-fidelity non-device path: same window contract, same
foreground state machine, same trusted control socket, same `/data` layout — with
the device paths and device roots overridable so nothing touches `/data` or
`/run/playos`.

A session is not a sandbox. Games run as the invoking user; Landlock/seccomp/uid
drop, DRM/KMS, A/B updates, device services and the account/store daemons are not
simulated. The emulator profile and Ally deploy remain the device-binary fidelity
paths.

## Session topology

```text
Desktop Wayland (host "wayland-0", or WSLg on Windows 11)
└─ playos-compositor   [host glibc, PLAYOS_BACKEND=wayland, WLR_WL_OUTPUTS=PlayOS:WxH]
   ├─ playos-shell     [host glibc, PlayOS raylib backend, playos-v1 trusted shell]
   ├─ playos-overlay   [host glibc, Raylib + LVGL OSK, optional: overlay + OSK]
   └─ game             [SDK session profile: host glibc; raylib PLATFORM_PLAYOS | raw WSI | SDL3]
playos-session         [host glibc, playos-init] control.sock + compositor.sock + launch/env
env: WAYLAND_DISPLAY=playos-0  PLAYOS_RUNTIME_DIR=<root>/run  PLAYOS_DATA_DIR=<root>/data
```

The parent display comes from the host `WAYLAND_DISPLAY` (mandatory; the CLI errors
`no_wayland_display` otherwise). Session processes use `WAYLAND_DISPLAY=playos-0`,
`XDG_RUNTIME_DIR=$PLAYOS_RUNTIME_DIR` and the session's own runtime/data roots.

## Path-root contract

Every component reads one root pair, defaulting to the device paths:

| Variable | Default | Consumers |
|---|---|---|
| `PLAYOS_RUNTIME_DIR` | `/run/playos` | compositor `XDG_RUNTIME_DIR`, `compositor.sock` chmod, `compositor-ready`, diagnostics log dir, IPC socket (`playos-compositor/src/paths.h`); `libplayos-trusted` control socket; `libplayos` power control socket; shell payload-check |
| `PLAYOS_DATA_DIR` | `/data` | shell settings/profiles/screenshots/playtime/updates/gallery/recovery/about; `libplayos` storage root, crash marker, store data dir; session data tree |
| `PLAYOS_DEVICE_PROFILE` | (unset) | optional device-profile override for the session; default `generic` |
| `PLAYOS_SESSION` | (unset) | set to `1` for session processes; shell startup gate before `StatusReport` |

Defaults are unchanged when the variables are unset or empty. Each component parses
the same roots through its own header-only helper (`playos-compositor/src/paths.h`,
`playos-shell/src/shell_paths.h`, `playos-runtime/src/trusted_control.c`,
`playos-platform-api/src/playos_{storage,power,logging,store,device}.c`).

## `playos-session` contract

`playos-init/session/` builds the host-only `playos-session` binary. It owns
`$PLAYOS_RUNTIME_DIR/{control.sock,compositor.sock}` (owner-only sockets plus a
same-uid `SO_PEERCRED` check), the session game and the overlay process, and serves
the subset of the trusted control protocol the shell and overlay need:

| Direction | Message | Behavior |
|---|---|---|
| shell/overlay → session | `QueryStatus` | `StatusReport` with init fields, `"session": true`, device model `PlayOS Session`, os `session` |
| shell → session | `ShellReady` | promotes the connection to the persistent listener; streams `GameStarted`/`GameExited`/`GameCrashed` |
| shell/overlay → session | `LaunchGame{game_id}` | validates `data/games/<id>/manifest.json`, spawns the executable with the init env contract (no `PLAYOS_ACCOUNT_FD`, no sandbox), sends `SetExpectedGame` to the compositor, replies `LaunchGameAck{game_id,pid,launch_token}` or `LaunchGameError` |
| shell/overlay → session | `TerminateGame` | `TERMINATE` on the lifecycle pipe then SIGTERM (2 s SIGKILL deadline); replies `TerminateGameAck` |
| shell → session | `ListProfiles`/`CreateProfile`/`UpdateProfile`/`DeleteProfile`/`SetActiveProfile` | served from `data/config/profiles.json` + `data/profiles/<id>/` via `profile.c`; `ProfilesReport`/`ProfileCreated`/`ProfileUpdated`/`ProfileDeleted`/`ActiveProfileChanged`/`ProfileError` |
| shell → session | `TimeStatus`/`SyncClock`/`SetClock` | host time; `SetClock` refused |
| shell/overlay → session | `Shutdown`/`Reboot` | replies `Shutdown` and stops the session; no power action |
| overlay → session | `Suspend`, `SetPerfProfile`, `SetHardwarePolicy` | no-op success / `accepted:false` typed refusals |
| shell/overlay → session | network, Bluetooth, update, installer, dev, account, rollback, factory reset | `Error{error:"unsupported",reason:<type>}` — never fake values |
| session → shell | `GameStarted`, `GameExited{game_id,exit_code,signal}`, `GameCrashed{…}` | mirror init's event shapes; `GameStarted` only after compositor `GameSurfaceReady` |
| session → compositor | `SetExpectedGame`, `ClearExpectedGame`, `ForceTerminateGame`, `ShowOverlay`, `HideOverlay` | same message types/fields init sends |
| compositor → session | `GameSurfaceReady`, `CompositorStateChanged` | `GameStarted` on surface ready |

On first start the session bootstraps `data/{config,profiles,games,log,screenshots,playtime,cache}`
and the default profile tree; it spawns the overlay unless `--no-overlay` (or
`--overlay PATH`). The game receives `PLAYOS_SESSION=1`, `PLAYOS_SESSION_ROOT`,
`PLAYOS_RUNTIME_DIR`, `PLAYOS_DATA_DIR`, `WAYLAND_DISPLAY=playos-0`,
`PLAYOS_PROFILE_ID`, `PLAYOS_INSTALL_PATH`, `PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH`,
`PLAYOS_LAUNCH_TOKEN` and `PLAYOS_LIFECYCLE_FD`.

## Session directory layout

```text
$PLAYOS_SESSION_ROOT/                     # default ${XDG_DATA_HOME:-$HOME/.local/share}/playos/session
  run/playos-0                            # compositor Wayland socket
  run/control.sock  run/compositor.sock  run/compositor-ready  run/session.pid
  data/config/…                           # settings.json, profiles.json, shell-debug-screen
  data/profiles/<id>/{settings,saves,cache,screenshots}
  data/games/<id>/…                       # staged project payload (/data/games layout)
  data/log/{session,compositor,shell}.log
  data/screenshots/  data/playtime/  data/cache/
```

## Session build profile

`playos build --profile session` (script: `sdk/scripts/build-session.sh`) builds a
host glibc binary from the same project source:

| Template family | Session linkage |
|---|---|
| `raylib-game`, `raylib-2d-starter`, `cpp-game`, `sdk-reference` | host `PLATFORM_PLAYOS` raylib (`raylib-playos` ES3 default, `raylib-playos-gl43`), host `libplayos` (evdev) |
| `gl-wsi`, `vulkan-wsi` | host EGL/GLES/GL/Vulkan + wayland-client/wayland-protocols pkg-config, host `libplayos` (evdev) |
| `sdl3-game` (Meson) | host SDL3 + `playos_sdl` framework (Wayland video driver), host `libplayos` (evdev) |
| `cloud-demo` (libplayos-only C) | host `libplayos` (evdev) + `libm` |
| `rust-game`, `zig-game` | not available — `unsupported_profile` with guidance |

The profile requires the session runtime payload under `sdk/session/`, built by
`playos-refdistro/scripts/build-host-session.sh` (from `export-sdk.sh` when host
deps are present or `PLAYOS_EXPORT_SESSION=1`): host `playos-compositor`, `playos-shell`,
`playos-overlay`, `playos-session`, host `libplayos` (evdev), host raylib
(`PLATFORM_PLAYOS`, ES3 + GL43), host LVGL, an `ldd`-closed `sdk/session/lib` with
`$ORIGIN/../lib` rpaths, and `sdk/session/pkgconfig/{playos,raylib-playos,raylib-playos-gl43}.pc`.
Host Mesa/EGL/Wayland-client/ALSA remain documented system prerequisites.

## `playos session` launcher

`playos session [DIR] [--size WxH] [--no-overlay] [--launch] [--timeout S] [--json]`
starts `playos-session`, `playos-compositor` (`PLAYOS_BACKEND=wayland`,
`WLR_WL_OUTPUTS=PlayOS:WxH`), `playos-shell` (from the session assets directory) and
the overlay, in that order, waiting for `control.sock`/`compositor.sock`,
`compositor-ready` and the shell's `entering main loop` log. With `DIR` it builds
(default, `--no-build` to reuse) the session profile and stages the project under
`data/games/<id>`; `--launch` sends `LaunchGame`. Teardown terminates the session
first (it reaps the game and notifies compositor/shell), then shell and compositor.
The JSON payload reports `ok`, roots, size, display, game id/install dir, pids and
exit codes. `playos run --profile session`, `playos test --profile session` and
`playos dev --profile session` are accepted; `playos doctor` checks the payload and
parent display.

## Shell behavior in a session

Driven by `"session": true` in the `StatusReport` reply plus the `PLAYOS_SESSION=1`
startup gate:

| Screen / action | Session behavior |
|---|---|
| Users picker, Home, Library, Game Detail, Settings, Profile, Gallery, Media, About, Time | Real; data under `PLAYOS_DATA_DIR`; screenshots via nested screencopy into `data/profiles/<id>/screenshots` |
| About | Shows `PlayOS Session` and `desktop session (no sandbox)` |
| Settings → Performance & Power rows | Hardware capability rows are zeroed/hidden (no battery, TDP, overdrive, Bluetooth) |
| Network, Bluetooth | Honest unavailable/offline state from typed `unsupported` replies |
| Store | Honest offline ("No store sources configured"); no worker spawn (store APIs refuse non-root callers) |
| Account, Trophies, Leaderboards | Unlinked/offline (no account daemon) |
| System → Check for Update / Apply Update / Restart to Apply / Install PlayOS | Value `unavailable`; activation toasted `Not available in desktop session` |
| OSK / text entry | Available when the overlay runs; `--no-overlay` has no overlay to render the OSK |

## Fidelity contract

| Real (same code) | Session-only difference | Not simulated |
|---|---|---|
| Compositor, shell, overlay, playos-v1/Wayland protocol, foreground state machine, first-frame rule, wlr-screencopy, raylib PlayOS backend, evdev input path, profiles/settings/saves/screenshot layouts, Library/Game Detail/launch/lifecycle, OSK (needs a controller/keyboard device) | Host GPU/Mesa instead of Ally RADV; nested output sized to at least the shell's 1920×1080 logical surface (`WLR_WL_OUTPUTS=name:WxH` honored above that; smaller requests clamp to 1920×1080 so the shell UI is never cropped); no `/data` or `/run/playos`; no `PLAYOS_ACCOUNT_FD`; device profile generic unless `PLAYOS_DEVICE_PROFILE` is set | Landlock/seccomp/uid sandbox; DRM/KMS/atomic modeset; 120 Hz vblank pacing; Wi-Fi/BT stacks; A/B updates/recovery/installer; Store worker/cloud/account daemons; battery/TDP/thermal; HDMI/4K output policy |

## Known limits

- The nested window is fixed-size; resize is future work.
- No compositor keyboard forwarding; controller input uses the host evdev path (needs
  membership in the `input` group). Keyboard-as-gamepad via a `uinput` virtual pad
  helper is parked: `/dev/uinput` is not accessible in the validation environment.
- WSL2/WSLg sessions are documented as supported but were not validated in the
  implementation environment (no WSL2 host).
