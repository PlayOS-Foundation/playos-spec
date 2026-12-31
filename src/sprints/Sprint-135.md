# Sprint 135 — Desktop-Hosted PlayOS Session

**Goal:** Let a developer run the real PlayOS user experience — compositor, shell, overlay and a
game — in a window on a Linux Wayland desktop (and in WSL2/WSLg on Windows 11) without an OS
image, QEMU or a device. A host-built `playos-session` stands in for `playos-init` for the parts
the compositor and shell use, a new SDK `session` build profile compiles the same game source for
the real PlayOS Wayland/graphics path on the host, and the runtime/data roots become overridable
so nothing in the session touches `/run/playos` or `/data`. Same shell, same compositor, same
protocols, same Library/Game Detail/launch flow.

**Primary outcome:** `playos session` opens a window on a Linux Wayland desktop (or WSLg) showing
the real `playos-shell`; a project built with `playos build --profile session` appears in the
Library, launches from Game Detail, renders inside the nested compositor, receives lifecycle
events and returns to the shell on exit — with profiles, settings and screenshots persisted under
the session state root — demonstrated on a Linux desktop and in WSL2+WSLg.

**Status:** 🟡 Specified (2026-12-31) — implementation not started.

**Sequencing:** Builds on the nested compositor backend (S2/S55), the shell's PlayOS raylib
backend (S5.5), game launch/lifecycle/overlay (S7), OSK/text (S17), local profiles (S21),
shared durable store (S102), the SDK export and desktop profile (S15, S57, S92, S128, S129) and
the host wlroots build path (`scripts/build-host-deps.sh`, recipe 02). Independent of S127/S132
and the optional S130/S131, and parallel-safe with them; no shared runtime/cloud files. Touches
`playos-compositor`, `playos-shell`, `playos-init`, `playos-runtime`, `playos-platform-api`,
`playos-refdistro`, `playos-tools`, `playos-spec`, `playos-skills`, `playos-memorymap`. No
kernel, Buildroot defconfig or device-image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-compositor playos-shell playos-init playos-runtime \
  playos-platform-api playos-refdistro playos-tools playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read, in this order: this sprint, [`desktop-session.md`](../desktop-session.md) (created by
S135-T1), `playos-compositor/AGENTS.md` + `src/main.c`, `src/compositor.c`, `src/compositor_ipc.c`,
`src/readiness.c`, `src/trusted_client.c`, `src/input.c`; `playos-shell/AGENTS.md` + `src/main.c`,
`src/input.c`, `src/screencopy.c`, `src/store_backend.c`, `include/shell.h`; `playos-init/ipc/ipc.h`
+ `src/ipc_handler.c` + `src/supervisor.c` (game env) + `src/profile.c` + `include/playos-init/profile.h`;
`playos-runtime/src/trusted_control.c`; `playos-spec/src/sdk-desktop-shim.md`,
`playos-spec/src/adr/ADR-0026-sdk-host-support-matrix.md`; `playos-tools/docs/sdk.md`,
`playos-memorymap/RECIPES/02-build-compositor-host.md`, `17-sdk-build.md`.

### State of the world (verified against code 2026-12-31)

- **Compositor nested backend exists.** `PLAYOS_BACKEND=wayland` selects `wlr_backend_autocreate`
  via the Wayland backend (`playos-compositor/src/main.c:10`; values are `drm`, `wayland`,
  `headless` — any other value silently means headless). The compositor is a **client** on
  `/run/playos/compositor.sock` (`src/compositor_ipc.c:20`) and tolerates a missing server
  (exponential reconnect 100 → 5000 ms). It handles init→compositor messages `SetExpectedGame`,
  `ClearExpectedGame`, `ForceTerminateGame`, `ShowOverlay`, `HideOverlay`, and emits
  `GameSurfaceReady` / `CompositorStateChanged` (`src/compositor_ipc.c:135-165`).
- **`/run/playos` is hardcoded** in the compositor: `setenv("XDG_RUNTIME_DIR", "/run/playos", 0)`
  (`src/compositor.c:665`), socket chmod path (`src/compositor.c:683`), readiness file
  `/run/playos/compositor-ready` (`src/readiness.c`), diagnostics `mkdir /run/playos` and
  `/run/playos/log` (`src/diagnostics.c:61`), and `IPC_SOCK_PATH` (`src/compositor_ipc.c:20`).
  The chmod of `"/run/playos/%s"` is the first hard failure for a non-root session run.
- **Trusted roles** are claimed by protocol request in `src/trusted_client.c` (first shell/overlay
  wins; no credential check in that file). Comments in `src/compositor.c:680` mention SO_PEERCRED
  against `playos-trusted` — verify before relying on either; a same-user session is expected to
  work.
- **Input:** the compositor forwards pointer + touch only (`src/input.c` header: keyboard
  forwarding is deliberately not implemented and the seat keyboard capability stays off);
  `src/system_button.c` intercepts reserved keys at the seat. The **shell reads controller
  input directly from `/dev/input/event*`** (`playos-shell/src/input.c`), which works on a
  desktop for the logged-in user (logind ACLs) when a controller is attached.
- **Shell data paths are hardcoded `/data/...`** in ~24 places: `settings_init("/data/config")`
  (`src/main.c`), `/data/profiles`, `/data/games`, `/data/log`, `/data/screenshots`,
  `/data/playtime`, `/data/updates`, `/data/config/shell-debug-screen`,
  `/data/config/cloud-last-seen.json`, `/data/config/allow-http-store` (`src/settings.c`,
  `src/screen_*.c`, `src/cloud_seen.c`, `src/screen_gallery.c`, `src/screen_library_view.c`,
  `src/screen_store_sources.c`). `PLAYOS_DEBUG_SCREEN` env override exists. The shell accepts
  `SIGUSR1` for screenshots and uses `wlr-screencopy` over the current `WAYLAND_DISPLAY`
  (`src/screencopy.c`) with raylib `LoadImageFromScreen()` fallback (`src/main.c:609`). Output
  size is adopted from `GetScreenWidth()/GetScreenHeight()`.
- **Shell↔init contract:** `libplayos-trusted` on `/run/playos/control.sock` exposes ~56 calls
  (`playos-runtime/include/playos-runtime/trusted_control.h`). The shell uses `QueryStatus`,
  `register_shell` + listener (`GameStarted/GameExited/GameCrashed`), `LaunchGame`,
  `TerminateGame`, `ListProfiles`/`CreateProfile`/`UpdateProfile`/`DeleteProfile`/
  `SetActiveProfile`, `TimeStatus`/`SyncClock`/`SetClock`, network (`ScanNetworks`,
  `ConnectNetwork`, `DisconnectNetwork`, `NetworkStatus`, `ForgetNetwork`, `RestartNetwork`),
  Bluetooth (`BtStatus`, `BtSetPowered`, `BtStartDiscovery`, `BtStopDiscovery`, `BtPair`,
  `BtConnect`, `BtDisconnect`, `BtForget`), update (`CheckForUpdate`, `StartDownload`,
  `PauseDownload`, `StopDownload`, `ApplyUpdateEx`), hardware (`SetPerfProfile`,
  `SetHardwarePolicy`), installer (`StartInstallerTarget`, `PrepareInstall`), dev
  (`DevStatus`, `DevSetSsh`, `DevRestartSsh`, `DevSetDevd`, `DevRestartDevd`), `Suspend`,
  `Shutdown`, `Reboot`, `RollbackSlot`, `FactoryReset`. `screen_profile.c`/`screen_users.c`
  drive profiles only through this IPC; `profiles.json` lives at `/data/config/profiles.json`.
  **Control-socket caveat:** `src/main.c` warns the server is single-connection; `QueryStatus`
  opens its own connection and `register_shell` holds a persistent listener — the session host
  must serve sequential request connections plus one listener fd without deadlocking.
- **init game env contract** (`playos-init/src/supervisor.c:2961-2998`): `XDG_RUNTIME_DIR`,
  `WAYLAND_DISPLAY`, `PLAYOS_GAME_ID`, `PLAYOS_PROFILE_ID`, `PLAYOS_INSTALL_PATH`,
  `PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH`, `PLAYOS_LAUNCH_TOKEN`, `PLAYOS_LIFECYCLE_FD`
  (single-byte `FOREGROUND/BACKGROUND/SUSPEND/RESUME/TERMINATE`), `PLAYOS_ACCOUNT_FD`; dev-only
  `PLAYOS_METRICS` (`src/dev_env.c`). The **profile registry** (`src/profile.c` +
  `include/playos-init/profile.h`) is root-parameterized and host-testable
  (`playos_profiles_*` take the data root; only `playos_profiles_boot()` hardcodes `/data`).
- **libplayos:** lifecycle reads `PLAYOS_LIFECYCLE_FD` (`playos-platform-api/src/playos_lifecycle.c:40`);
  storage honors `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`/`PLAYOS_PROFILE_ID`/`PLAYOS_GAME_ID`,
  with `XDG_DATA_HOME`/`HOME` fallback in the stub (`src/playos_storage.c:47-136`, `:41`
  `#ifdef PLAYOS_BACKEND_STUB`); input backends are `evdev` (`backend_evdev.c`, Linux, reads
  `/dev/input`) and `stub` (`backend_stub.c`; keyboard→pad map is `#if defined(__linux__)`).
  Device-profile load falls back to the built-in generic profile when the installed JSON is absent.
- **SDK profiles today:** `device` (musl cross, `sdk/frameworks/raylib` is musl `PLATFORM_PLAYOS`,
  libplayos musl evdev), `desktop` (host glibc, `PLAYOS_BACKEND=stub` shim at
  `sdk/desktop/install`, host raylib upstream GLFW backend at `sdk/frameworks/raylib/desktop` or
  host SDL3 at `sdk/frameworks/sdl3/desktop`), `emulator` (device build booted in QEMU by
  `playos-refdistro/scripts/emulator-run.sh`). `build.py` calls `sh build-{device,desktop}.sh`
  with `PKG_CONFIG_LIBDIR`/`PKG_CONFIG_PATH` isolation; `export-sdk.sh` builds the host desktop
  artifacts on the Linux host. There is **no host glibc `PLATFORM_PLAYOS` raylib framework, no
  host libplayos evdev build and no `session` profile** today.
- **Host builds exist and need the host wlroots stack:** `playos-refdistro/scripts/build-host-deps.sh`
  installs wlroots 0.20.2 etc. under `/opt/playos-deps` (recipe 02 builds the compositor on the
  host); the shell has a host build (`-DBUILD_TESTS=ON`, libplayos + trusted IPC + vendored
  raylib `PLATFORM_PLAYOS`); the overlay is `playos-refdistro/src/playos-overlay` (LVGL Wayland
  client of `playos_overlay_v1`/text broker). All host builds are **glibc**; never link musl SDK
  libs into a host process.
- **Windows story:** ADR-0026 -> Linux x86_64 primary, WSL2 Ubuntu x86_64 supported (WSLg gives
  a Wayland display); no native Windows binaries are claimed.
- **Docs/checkers:** `playos-tools/tools/check-sdk-docs.sh` (tokens/paths/skills),
  `playos-spec/tools/check-sprints.sh` (structure), `mdbook build`, template matrix in
  `sdk/scripts/validate-templates.sh`.

### Gotchas that will cost hours

- **Host `wayland-scanner` 1.22 cannot parse wayland-protocols 1.50** — use the Buildroot host
  scanner (`output/<target>/host/bin/wayland-scanner`); the session host build must pick it up.
- **`PLAYOS_BACKEND` has no `nested` value** — `wayland` is the nested backend; anything else is
  silently headless (no window, nothing renders).
- **The compositor chmods `"/run/playos/%s"`** — with `XDG_RUNTIME_DIR` overridden but that path
  still hardcoded, the compositor aborts at "failed to chmod Wayland socket". Fix the path
  plumbing before trying a nested run.
- **Mixed ABIs:** host compositor/shell/overlay/session are glibc builds against host Mesa and
  `/opt/playos-deps`; the game for a session is a host glibc **session-profile** build (same
  source, `PLATFORM_PLAYOS` raylib + evdev libplayos). Do not try to launch the musl device
  binary inside the session in this sprint — that is the emulator/Ally path (see Decisions).
- **Shell control socket is single-connection** (see State of the world): serve one
  request/response per accepted connection and keep the `register_shell` listener fd separate;
  never pre-open a second `playos_trusted_connect()`.
- **First-frame rule:** the compositor hides a game until it commits a buffer; `playos-session`
  must send `SetExpectedGame` (with a `launch_token`) on launch, relay `GameSurfaceReady`, and
  send `ClearExpectedGame` on exit or spawn failure (init `e272920`), or the game stays in
  `GAME_STARTING`/invisible.
- **No compositor keyboard forwarding** — controller input comes from shell evdev; keyboard
  play needs a uinput virtual gamepad helper (the `playos-dev input` pattern; `/dev/uinput`
  permission/udev rule documented). Do not invent keyboard-as-seat input in this sprint.
- **Shell idle ~8 fps is the idle policy**, not a defect; screens must mark themselves busy for
  animation.
- **Hardcoded `/data` and `/run/playos`** exist in shell, compositor, runtime (`store.c`) and
  libplayos; add `PLAYOS_DATA_DIR`/`PLAYOS_RUNTIME_DIR` once in shared path helpers and grep the
  tree for leftovers before claiming isolation.
- **Store worker and cloud/account daemons are device-only**: `playos_store_*` spawns a
  worker + libcurl, account uses `/run/playos/account.sock`; the session must not spawn them
  and must show honest offline/unavailable states.
- **WSLg:** the parent Wayland server is supplied by WSLg; verify early that the wlroots Wayland
  backend creates a GL context there (Mesa d3d12). Controller USB forwarding needs `usbipd-win`;
  otherwise use the keyboard→virtual-pad helper.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 135 — Desktop-Hosted PlayOS Session.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-135.md — the complete,
agent-ready spec. Also read playos-spec/src/desktop-session.md (S135-T1), playos-compositor and
playos-shell AGENTS.md + src/main.c, playos-init/ipc/ipc.h, playos-init/src/ipc_handler.c,
playos-init/src/supervisor.c, playos-init/src/profile.c, playos-runtime/src/trusted_control.c,
playos-tools/docs/sdk.md and playos-spec/src/sdk-desktop-shim.md.

WORK ISOLATED: implement the tasks in order; a task's primary repo is the only repo you write
for that task unless the Required Repository Changes table lists more. S135-T8 close-out is
coordinator-owned — do NOT do it.

DELIVERABLE: the real playos-compositor (nested PLAYOS_BACKEND=wayland), playos-shell,
playos-overlay and a session-profile game in a window on a Linux Wayland desktop / WSLg, driven
by a host playos-session service with overridable runtime/data roots; `playos build --profile
session`, `playos session`, shell session states, docs/checker/CI smoke, and evidence on a
desktop and WSL2+WSLg. No kernel/defconfig/device-image change.

FIRST ACTIONS: cd /home/nikmes/playos && for d in playos-spec playos-compositor playos-shell playos-init playos-runtime playos-platform-api playos-refdistro playos-tools; do git -C "$d" status -sb && git -C "$d" log --oneline -3; done
then read the files above. Commit per repo/task. Run host ctests, check-sprints.sh, check-sdk-docs.sh and mdbook before finishing.
```

---

## Decisions locked

1. **Real components only.** The session runs the real `playos-compositor` (nested
   `PLAYOS_BACKEND=wayland`), `playos-shell` and `playos-overlay`; there is no separate mock
   shell or Windows UI port in this sprint.
2. **Host glibc session build; the musl device binary stays on emulator/Ally.** Compositor,
   shell, overlay and `playos-session` are host glibc builds (host Mesa + `/opt/playos-deps`).
   Games use a new SDK **`session`** profile: same source, host glibc, `PLATFORM_PLAYOS` raylib
   and host `libplayos` with the evdev backend. Running the musl device binary in the session is
   out of scope; the emulator profile remains the device-binary check.
3. **`playos-session` lives in `playos-init`.** It reuses `ipc/` framing, the profile registry
   (`src/profile.c`) and the supervisor env contract; it implements only the init subset the
   session needs. It never mounts, never runs as PID 1, and never applies Landlock, seccomp or
   uid/gid drops.
4. **Path roots are environment-overridable.** `PLAYOS_RUNTIME_DIR` (default `/run/playos`) and
   `PLAYOS_DATA_DIR` (default `/data`) are honored by the compositor, shell, `libplayos-trusted`
   and libplayos; defaults are unchanged on the device and no bind mounts or user namespaces are
   required.
5. **Session state root.** `PLAYOS_SESSION_ROOT` defaults to
   `${XDG_DATA_HOME:-$HOME/.local/share}/playos/session`, containing `run/` and `data/`; games
   are staged into `data/games/<id>` using the device `/data/games` layout.
6. **Windows is WSL2+WSLg only.** ADR-0026 is unchanged: the session needs a Wayland display;
   Windows 11 WSLg supplies one. No native Windows binaries are claimed.
7. **Unsupported services return typed results, never fake success.** OS-bound control-socket
   requests (network, Bluetooth, update, installer, hardware policy, dev services,
   rollback/factory-reset) return the existing `unsupported`/error shape, and `QueryStatus`
   carries a `"session": true` marker so the shell shows honest session states.
8. **Input:** controllers use the existing evdev path (`/dev/input`); keyboard play uses an
   opt-in `uinput` virtual gamepad helper (same pattern as `playos-dev input`), with documented
   permissions. No compositor keyboard forwarding is added.
9. **No sandbox.** The session is a development environment: the game runs as the user with no
   Landlock/seccomp/uid drop. This fidelity limit is stated in the docs and the About screen;
   never run untrusted games in it.
10. **No ABI change.** The `session` profile adds no public `libplayos` symbol; `PLAYOS_API_VERSION`
    and the SONAME are unchanged.

---

## Design

### Session topology

```text
Desktop Wayland (host "wayland-0", or WSLg on Windows 11)
└─ playos-compositor   [host glibc, PLAYOS_BACKEND=wayland, window 1280x720 default]
   ├─ playos-shell     [host glibc, PlayOS raylib backend, playos-v1 trusted shell]
   ├─ playos-overlay   [host glibc, LVGL, optional: in-game overlay + OSK]
   └─ game             [SDK session profile: host glibc, PLATFORM_PLAYOS raylib, libplayos evdev]
playos-session         [host glibc, playos-init] control.sock + compositor.sock + launch/env
env: WAYLAND_DISPLAY=playos-0  PLAYOS_RUNTIME_DIR=<root>/run  PLAYOS_DATA_DIR=<root>/data
```

The parent display comes from `WAYLAND_DISPLAY` (host variable); session processes use the
session's own `WAYLAND_DISPLAY=playos-0` and `XDG_RUNTIME_DIR=$PLAYOS_RUNTIME_DIR`.

### `playos-session` contract

`playos-session` is the server on `$PLAYOS_RUNTIME_DIR/{control.sock,compositor.sock}` and the
owner of the session game process. Minimum message subset (JSON bodies, `v:1`):

| Direction | Message | Behavior |
|---|---|---|
| shell → session | `QueryStatus` | Status JSON + `"session": true`; device model `PlayOS Session`; OS `session`; active profile from the session registry; no battery/thermal/update claims |
| shell → session | `RegisterShell` (+ listener) | Store the persistent listener fd; send `GameStarted`/`GameExited`/`GameCrashed` on it |
| shell → session | `LaunchGame{game_id}` | Validate the manifest under `data/games/<id>`, spawn the session binary with the init env contract (no `PLAYOS_ACCOUNT_FD`, no sandbox), send `SetExpectedGame{launch_token,game_id}` to the compositor, reply `LaunchGameAck` |
| shell → session | `TerminateGame` | Send `TERMINATE` on the game lifecycle pipe, then SIGTERM; reply `TerminateGameAck` |
| shell → session | `ListProfiles`/`CreateProfile`/`UpdateProfile`/`DeleteProfile`/`SetActiveProfile` | Serve from `data/config/profiles.json` + `data/profiles/<id>/` using the existing profile module; emit the existing profile events |
| shell → session | `TimeStatus`/`SyncClock`/`SetClock` | Report host time; `SyncClock` is a no-op success; `SetClock` refused |
| shell → session | `Shutdown`/`Reboot` | Stop the session (terminate game, stop overlay/shell/compositor); no power action |
| shell → session | network, Bluetooth, update, installer, hardware policy, dev, rollback, factory reset | Typed `unsupported` failure with a reason string (no fake values) |
| session → shell | `GameStarted`, `GameExited{code}`, `GameCrashed{signal_or_code}` | Mirror init's event shapes; `GameStarted` only after the compositor reports `GameSurfaceReady` |
| session → compositor | `SetExpectedGame`, `ClearExpectedGame`, `ForceTerminateGame`, `ShowOverlay`, `HideOverlay` | Same message types/fields init sends |
| compositor → session | `GameSurfaceReady`, `CompositorStateChanged` | Relay to shell as `GameStarted` / idle state |

`playos-session` also bootstraps the data tree on first start: `config/profiles.json` (default
`Player 1`), `config/`, `profiles/<id>/{settings,saves,cache,screenshots}`, `games/`, `log/`,
`screenshots/`, `playtime/`, `cache/`, and creates the default profile directory tree (mirror
of `playos_profiles_boot` without mounts).

### Session directory layout

```text
$PLAYOS_SESSION_ROOT/                     # default ${XDG_DATA_HOME:-$HOME/.local/share}/playos/session
  run/playos-0                            # compositor Wayland socket
  run/control.sock  run/compositor.sock  run/compositor-ready  run/session.pid
  data/config/…                           # settings.json, profiles.json, shell-debug-screen
  data/profiles/<id>/{settings,saves,cache,screenshots}
  data/games/<id>/…                       # staged project payload (device /data/games layout)
  data/log/{session,compositor,shell}.log
  data/screenshots/  data/playtime/  data/cache/
```

### Session build profile

`playos build --profile session` (new `sdk/scripts/build-session.sh`, CMake and Meson) builds a
host glibc binary from the same project source:

- links the host session payload under `sdk/session/` (exported by `export-sdk.sh` from the
  workspace): host `libplayos` built with `PLAYOS_BACKEND=evdev`, host raylib built with
  `PLATFORM_PLAYOS` + `GRAPHICS_API_OPENGL_ES3`, and host EGL/GLES/Wayland system libs;
- defines `PLAYOS_PROFILE=session`, `-DPLAYOS_SESSION=1` (CMake) / `-Dplayos_session=true`
  (Meson) for templates that need it;
- supported templates: `raylib-game`, `raylib-2d-starter`, `cpp-game`, `sdk-reference`,
  `cloud-demo`; `sdl3-game`, `gl-wsi` and `vulkan-wsi` keep their desktop backend (own window)
  and return `unsupported_profile` for `session`, documented.

### Host session runtime payload

`export-sdk.sh` gains a host `session` payload (built with the host toolchain against
`/opt/playos-deps` and host graphics libs, `ldd`-closed into `sdk/session/lib` with an
`$ORIGIN/../lib` rpath so a standalone bundle needs no system wlroots):

```text
sdk/session/bin/playos-compositor  playos-shell  playos-overlay  playos-session
sdk/session/lib/…                  host wlroots/deps + libplayos (evdev) + raylib (PLATFORM_PLAYOS)
sdk/session/pkgconfig/             session playos.pc / raylib-playos.pc
```

### Shell behavior in a session

Session-aware behavior is driven by `"session": true` in `QueryStatus` (and an optional
`PLAYOS_SESSION=1` env for startup before status arrives):

| Screen / action | Session behavior |
|---|---|
| Users picker, Home, Library, Game Detail, Settings (appearance/audio/text/icon/theme rows), Profile, Gallery, Media, About, Time, Splash | Real; data under `PLAYOS_DATA_DIR`; screenshots via nested screencopy |
| Settings → Performance & Power rows, panel overdrive, battery limit, TDP, brightness | Hidden or shown as unavailable (no device sysfs/policy) |
| Network, Bluetooth | Honest unavailable state from the typed `unsupported` replies |
| System → Updates, Recovery, Installer, Developer Companion | Hidden/gated in session; actions refuse |
| Store screens | No worker/sources; offline/unavailable state, no worker spawn |
| Account, Trophies, Leaderboards | Unlinked/offline states (no account daemon) |
| About | Shows `PlayOS Session` and the no-sandbox fidelity note |

### Fidelity contract

| Real (same code) | Session-only difference | Not simulated |
|---|---|---|
| Compositor, shell, overlay, playos-v1/Wayland protocol, foreground state machine, first-frame rule, wlr-screencopy, raylib PlayOS backend, evdev input path, profiles/settings/saves/screenshot layouts, Library/Game Detail/launch/lifecycle, OSK (controller-driven) | Host GPU/Mesa instead of Ally RADV; window size/refresh from the parent display; no `/data` or `/run/playos`; no `PLAYOS_ACCOUNT_FD`; no device capabilities (generic profile) | Landlock/seccomp/uid sandbox; DRM/KMS/atomic modeset; 120 Hz vblank pacing; Wi-Fi/BT stacks; A/B updates/recovery/installer; Store worker/cloud/account daemons; battery/TDP/thermal; HDMI/4K output policy |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | This sprint, `src/desktop-session.md` contract (T1), ADR-0027 (session is the non-device fidelity path; no native Windows port), `SUMMARY.md` + roadmap registration, link from `sdk-desktop-shim.md`; close-out Result |
| `playos-compositor` | Honor `PLAYOS_RUNTIME_DIR` for `XDG_RUNTIME_DIR`, socket path/chmod, readiness file, diagnostics dirs and `IPC_SOCK_PATH` (defaults unchanged); nested-`wayland` smoke; host tests |
| `playos-shell` | Honor `PLAYOS_DATA_DIR` for every `/data/...` path (settings/profiles/games/log/screenshots/playtime/store/cloud/debug screen); session-mode states via `QueryStatus.session`; About session label; tests |
| `playos-runtime` | `libplayos-trusted` control-socket path honors `PLAYOS_RUNTIME_DIR` (default `/run/playos`); `store` path helpers if `/data` hardcoded; tests |
| `playos-platform-api` | Host-buildable `PLAYOS_BACKEND=evdev` library for the session profile; honor `PLAYOS_DATA_DIR` where hardcoded; device-profile generic fallback path documented; no ABI change |
| `playos-init` | New `session/` host target `playos-session` (control.sock/compositor.sock subset, profiles, game launcher + lifecycle pipe, data bootstrap, unsupported replies, session flag), reusing `ipc/` + `profile.c`; host tests; no PID1 changes |
| `playos-refdistro` | Host session payload in `export-sdk.sh` (`sdk/session/{bin,lib,pkgconfig}` + rpath `ldd` closure from `/opt/playos-deps`); host build of overlay; optional host-deps helper/check; **no** kernel/defconfig/image change |
| `playos-tools` | `PLAYOS session` profile in `build.py`/`build-session.sh`; `playos session`, `run --profile session`, `dev --profile session`; project staging into `data/games/<id>`; keyboard→uinput helper; `doctor` session check; `docs/session.md`, quickstart/WSL2, `sdk.md`, troubleshooting; tests; checker tokens |
| `playos-skills` | Update the PlayOS skill references for the session workflow (`sdk.md`, `setup.md` WSL2 note) |
| `playos-memorymap` | Close-out: STATUS/roadmap, session recipe, gotchas added while implementing |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S135-T1 | Spec contract: `src/desktop-session.md` (topology, IPC subset, paths, fidelity), ADR-0027, `SUMMARY.md`/link updates | `playos-spec` | not started |
| S135-T2 | Path-root overrides (`PLAYOS_RUNTIME_DIR`/`PLAYOS_DATA_DIR`) in compositor, shell, runtime and platform-api + host tests; defaults unchanged | `playos-compositor` | not started |
| S135-T3 | `playos-session` host service: control.sock subset + profiles, compositor.sock server, game launch/lifecycle, data bootstrap, unsupported replies, tests | `playos-init` | not started |
| S135-T4 | Host session runtime payload: host compositor/shell/overlay/session binaries + host libplayos (evdev) + host `PLATFORM_PLAYOS` raylib into `sdk/session/`; `build-session.sh` + `--profile session`; doctor check | `playos-refdistro` | not started |
| S135-T5 | `playos session` launcher + `run/dev --profile session`, project staging, keyboard→uinput helper, JSON contract and tests | `playos-tools` | not started |
| S135-T6 | Shell session-mode behavior: `QueryStatus.session` handling, About label, OS-bound screen unavailable/hidden states, store/cloud/account gating | `playos-shell` | not started |
| S135-T7 | Docs, checker and CI: `docs/session.md`, quickstart WSL2/WSLg section, `sdk.md`/troubleshooting, `check-sdk-docs.sh` tokens, headless-Weston smoke, skill references | `playos-tools` | not started |
| S135-T8 | Validation matrix (Linux Wayland desktop + WSL2/WSLg + headless smoke) and close-out: Result write-up, pins, roadmap/STATUS/memorymap | `playos-spec` | not started |

---

## Acceptance Criteria (exit)

1. On a Linux Wayland desktop (e.g. GNOME/KDE Wayland or Weston), `playos session` opens a
   nested compositor window (default 1280x720) showing the real `playos-shell` (picker → Home);
   compositor log shows `backend=wayland` and `trusted: shell client registered`.
2. A project built with `playos build --profile session` (at least `raylib-2d-starter` and
   `sdk-reference`) appears in the session Library, launches from Game Detail, renders inside
   the compositor window, receives `FOREGROUND`, exits/terminates as `GameExited` and returns
   to the shell — evidenced by session/shell/compositor logs plus a screenshot.
3. Settings, profile registry, saves/cache paths and screenshots are created under
   `$PLAYOS_SESSION_ROOT/data`; nothing is written to `/data` or `/run/playos` by a session
   run (verified by running as a non-root user without those directories).
4. OS-bound control requests (network, Bluetooth, update, installer, hardware policy, dev,
   rollback, factory reset) return typed unavailable results; the shell renders honest session
   states for Network, Bluetooth, Store and Account without errors or crashes; About shows
   `PlayOS Session`.
5. `PLAYOS_RUNTIME_DIR`/`PLAYOS_DATA_DIR` defaults are unchanged: existing host ctests pass
   (compositor `gpu-select`/`perf-stats`, shell suites, init 18+, runtime, platform-api), and
   the QEMU boot check (`qemu-boot-check.sh`) passes on an unchanged image config.
6. WSL2 (Ubuntu x86_64, Windows 11) + WSLg: the same session starts on `wayland-0`, shows the
   shell and launches the session-built sample; evidence recorded and the WSL2/WSLg steps are
   documented.
7. Docs and checks: `playos-tools/docs/session.md`, quickstart WSL2 section, `sdk.md` profile
   row and troubleshooting are updated; `tools/check-sprints.sh`, `tools/check-sdk-docs.sh` and
   `mdbook build` pass; skill references updated.
8. Result section filled; roadmap/`STATUS.md` updated; pins bumped if a component commit reaches
   the image (`versions.lock` stays unchanged when no image consumption changes; state that).

---

## Test Strategy

- **Host (`ctest`):** path-override resolution tests (compositor/shell/runtime/platform-api);
  session-host unit/integration tests with a fake game script (control.sock subset, profile
  CRUD, launch env, lifecycle pipe bytes, GameStarted/Exited/Crashed ordering, unsupported
  replies, single-connection behavior); shell model/session gating tests; CLI tests with fake
  runtime binaries (plan/stage/JSON/exit codes).
- **Session smoke (CI-able):** headless Weston (`weston --backend=headless-backend.so`) as the
  parent Wayland display; start session host + compositor + shell, launch a session-built
  `sdk-reference` until `GameSurfaceReady`, assert logs and clean exit; software GL acceptable.
- **Desktop validation (manual, evidence recorded):** GNOME/KDE Wayland or Weston with host GPU;
  screenshots of picker/Home/Library/Game Detail, a running game in the window, screenshots
  folder, About; controller and keyboard→uinput pad.
- **WSL2 + WSLg (manual, evidence recorded):** Ubuntu WSL2 on Windows 11; same run on
  `wayland-0`; note any WSLg/Mesa d3d12 limitations honestly.
- **QEMU:** `qemu-boot-check.sh` only, proving device defaults are unaffected.
- **On device (ROG Ally):** none claimed; no image/kernel change and no new device behavior.
  Device-binary fidelity stays with the emulator profile and Ally deploy.

---

## Risks

| Risk | Mitigation |
|---|---|
| Nested compositor fails to create a GL context under WSLg (Mesa d3d12) or a specific desktop | Spike T4 on WSLg early; test Weston headless/DRM-less; document supported parents and fall back to a Linux desktop; WSLg limitation recorded as parked if unfixable |
| Game invisible / stuck in `GAME_STARTING` (first-frame state machine mismatch) | Mirror init's `SetExpectedGame`/`ClearExpectedGame`/`GameSurfaceReady` flow exactly; integration test with a fake game that never commits a frame and one that exits early |
| Input gap (no keyboard forwarding; evdev permissions) | Controller via host evdev + documented group/ACL; opt-in uinput virtual pad for keyboard; never fake success in shell status |
| Host dependency burden (wlroots 0.20 `/opt/playos-deps`, host Mesa) | Export `ldd`-closed host libs into `sdk/session/lib` with `$ORIGIN` rpath; document `build-host-deps.sh`; WSL2 setup script |
| Hardcoded paths missed, session writes to `/data` or `/run/playos` | Single path helpers + grep gate; run as non-root with those paths absent; unit tests for every call site touched |
| Store/cloud/account screens block or spawn device workers | Session status flag + typed unsupported replies; disable worker spawn in session; shell tests for offline states |
| Regressing device behavior with env overrides | Defaults identical (`/run/playos`, `/data`); no env set on device; QEMU boot check; existing ctests |
| Scope creep into a native Windows port or sandbox emulation | Decisions 2, 6, 9; WSL2+WSLg only, host glibc session profile only, no sandbox claims |
| Bundle size growth from host session payload | Measure and report; keep `sdk/session` as a distinct optional payload with a documented size budget |

---

## Result

*(Pending — filled at close-out.)*
