# Sprint 135 — Desktop-Hosted PlayOS Session

**Goal:** Let a developer run the real PlayOS user experience — compositor, shell, overlay and a
game — in a window on a Linux Wayland desktop (and in WSL2/WSLg on Windows 11) without an OS
image, QEMU or a device. A host-built `playos-session` stands in for `playos-init` for the parts
the compositor, shell and overlay use, a new SDK `session` build profile compiles the same game
source for the real PlayOS Wayland/graphics path on the host, and the runtime/data roots become
overridable so nothing in the session touches `/run/playos` or `/data`. Same shell, same
compositor, same protocols, same Library/Game Detail/launch flow.

**Primary outcome:** `playos session` opens a window on a Linux Wayland desktop (or WSLg) showing
the real `playos-shell`; a project built with `playos build --profile session` appears in the
Library, launches from Game Detail, renders inside the nested compositor, receives lifecycle
events and returns to the shell on exit — with profiles, settings and screenshots persisted under
the session state root — demonstrated on a Linux desktop and in WSL2+WSLg.

**Status:** 🟢 Ready for implementation (reviewed 2026-12-31 against `playos-spec` `d5156f3`, `playos-compositor` `1d8ea05`, `playos-shell` `0b98444`, `playos-init` `f20d296`, `playos-runtime` `53fc9e1`, `playos-platform-api` `c151656`, `playos-refdistro` `02b10eb`, `playos-tools` `1c76d1e`, the host build on `/opt/playos-deps` and the workspace symlinks).

**Sequencing:** Builds on the nested compositor backend (S2/S55), the shell's PlayOS raylib
backend (S5.5), game launch/lifecycle/overlay (S7), OSK/text (S17), local profiles (S21),
shared durable store (S102), the SDK export, desktop profile and test/report tooling (S15, S57,
S92, S122, S128, S129) and the host wlroots build path (`scripts/build-host-deps.sh`,
recipe 02). Code-wise independent of S127/S132/S134 and the optional S130/S131; the close-out
files (`playos-spec` roadmap/STATUS, `playos-refdistro` pins, shared `playos-tools` docs/tests)
are also touched by S134 and must be coordinated or landed sequentially (S134 is done 2026-12-31). Touches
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
+ `ipc/ipc_server.c` + `src/ipc_handler.c` + `src/supervisor.c` (game env) + `src/profile.c` +
`include/playos-init/profile.h`; `playos-runtime/src/trusted_control.c`;
`playos-refdistro/src/playos-overlay/{main.c,osk.c,CMakeLists.txt}` +
`playos-refdistro/src/playos-lvgl/CMakeLists.txt` + `scripts/export-sdk.sh` +
`scripts/export-sdk-bundle.sh`; `playos-tools/sdk/py/playos_cli/{build,run,cli}.py` +
`sdk/scripts/{validate-templates.sh,smoke.sh}`; `playos-spec/src/sdk-desktop-shim.md`,
`playos-spec/src/testing.md`, `playos-spec/src/adr/ADR-0026-sdk-host-support-matrix.md`;
`playos-tools/docs/sdk.md`, `playos-memorymap/RECIPES/02-build-compositor-host.md`,
`17-sdk-build.md`.

### State of the world (verified against code 2026-12-31)

- **Compositor nested backend exists.** `PLAYOS_BACKEND=wayland` selects `wlr_backend_autocreate`
  via the Wayland backend (`playos-compositor/src/main.c:10`; values are `drm`, `wayland`,
  `headless` — any other value silently means headless). The compositor is a **client** on
  `/run/playos/compositor.sock` (`src/compositor_ipc.c:20`) and tolerates a missing server
  (exponential reconnect 100 → 5000 ms). It handles init→compositor messages `SetExpectedGame`,
  `ClearExpectedGame`, `ForceTerminateGame`, `ShowOverlay`, `HideOverlay`, and emits
  `GameSurfaceReady` / `CompositorStateChanged` (`src/compositor_ipc.c:135-165`). `SetExpectedGame`
  carries `game_id` + `launch_token`.
- **Nested output sizing is wlroots', not PlayOS's.** `handle_new_output` configures outputs only
  for `headless` (`compositor_configure_output`) and `drm` (mode select); for `wayland` it commits
  nothing, so the nested window uses the wlroots wl-backend default (1280×720, settable via
  `WLR_WL_OUTPUTS`) and there is no resize handling. `c->output_width/height` stay 0, so
  logical-size fallbacks remain 1920×1080 for scale/background math. The shell adopts the
  compositor output size via `GetScreenWidth()/GetScreenHeight()`.
- **`/run/playos` is hardcoded** in the compositor: `setenv("XDG_RUNTIME_DIR", "/run/playos", 0)`
  (`src/compositor.c:665`), socket chmod path (`src/compositor.c:683`), readiness file
  `/run/playos/compositor-ready` (`src/readiness.c`), diagnostics `mkdir /run/playos` and
  `/run/playos/log` (`src/diagnostics.c:61`), and `IPC_SOCK_PATH` (`src/compositor_ipc.c:20`).
  The chmod of `"/run/playos/%s"` is the first hard failure for a non-root session run.
  Note `setenv(..., 0)` does **not** overwrite an existing `XDG_RUNTIME_DIR`: a session that
  exports its own value would make libwayland create the socket in one directory while chmod,
  readiness, diagnostics and `IPC_SOCK_PATH` still point at `/run/playos`. T2 must resolve one
  runtime root (`PLAYOS_RUNTIME_DIR`, default `/run/playos`) in a helper and use it for all of
  them — including `diagnostics.c`, which runs from `main()` before compositor init.
- **Trusted roles** are claimed by protocol request in `src/trusted_client.c` (first
  shell/overlay wins, logs `trusted: shell client registered (pid N)` / `role already taken`).
  The SO_PEERCRED comment at `src/compositor.c:680` is stale — `grep -rn SO_PEERCRED
  playos-compositor/src` finds only that comment; no credential check exists, so a same-user
  session works as-is (do not add a group check).
- **Control-socket server helpers are root/device specific.** `playos-init/ipc/ipc_server.c`
  `playos_ipc_server_create()` does `chmod 0660` and **`chown(path, 0, 1000)`**, and
  `playos_ipc_server_check_peer()` accepts only gid 1000 or uid 0. A normal-user session host
  cannot call these as-is (EPERM on chown; same-user peers rejected). It needs a parameterized
  same-uid server socket variant; `ipc/ipc_framing.c` + `ipc/ipc_client.c` are reusable as-is.
- **Input:** the compositor forwards pointer + touch only (`src/input.c` header: keyboard
  forwarding is deliberately not implemented and the seat keyboard capability stays off);
  `src/system_button.c` intercepts reserved keys at the seat. The **shell reads controller
  input directly from `/dev/input/event*`** (`playos-shell/src/input.c`), which works on a
  desktop for the logged-in user (logind ACLs) when a controller is attached.
- **Shell data paths are hardcoded `/data/...`** in ~24 places: `settings.c` (`g_dir =
  "/data/config"`, `g_profiles_root = "/data/profiles"`, and `:998` **resets the profiles root
  to `/data/profiles`** — easy to miss), `main.c` (`settings_init("/data/config")`,
  `/data/screenshots`, `/data/playtime`, `/data/updates/`, `/data/config/shell-debug-screen`),
  `screen_about.c`/`screen_library_view.c`/`screen_settings.c` (`statvfs("/data")`,
  `/data/updates`), `screen_recovery.c` (`/data/log`), `screen_gallery.c` (`/data/screenshots`),
  `screen_installer.c` (`/data`), `screen_store_sources.c` (`/data/config/allow-http-store`),
  `cloud_seen.c` (`/data/config/cloud-last-seen.json`), and
  `screen_settings.c:331` (`/run/playos-payload-check`) — 27 `"/data` literals across
  `playos-shell/src`. `PLAYOS_DEBUG_SCREEN` and `PLAYOS_RECOVERY` are the only envs read in
  `main.c` today. **The shell does not parse `StatusReport`:** `main.c:1479` sends `QueryStatus`
  once into a **256-byte** `status_buf` and discards the body; `shell_status_refresh()`
  (`main.c:470`) only reads `playos_power_get_info`/`playos_display_get_info`, and device
  capabilities come from `playos_device_*` (`/usr/share/playos/device-profile.json`, generic
  fallback). T6 must add a real `StatusReport` parser (and grow the buffer for the extra
  `"session":true` field) plus a `PLAYOS_SESSION=1` startup env for pre-status gating. The
  shell accepts `SIGUSR1` for screenshots and uses `wlr-screencopy` over the current
  `WAYLAND_DISPLAY` (`src/screencopy.c`) with raylib `LoadImageFromScreen()` fallback
  (`src/main.c:609`).
- **Shell↔init contract:** `libplayos-trusted` on `/run/playos/control.sock` exposes ~56 calls
  (`playos-runtime/include/playos-runtime/trusted_control.h`; `CONTROL_SOCK_PATH` is hardcoded,
  no env override). The shell uses `QueryStatus` (reply type **`StatusReport`**, fields `uptime,
  compositor_pid, game_pid, game_id, profile_id, device_profile, device_profile_schema,
  device_profile_hash, boot_stage, recovery`), **`ShellReady`** to promote a connection to the
  persistent listener (there is no `RegisterShell` message; `playos_trusted_register_shell()`
  sends `ShellReady` and keeps the fd open; init streams `GameStarted`/`GameExited`/`GameCrashed`
  frames on it), `LaunchGame` (reply `LaunchGameAck{game_id,pid,launch_token}` or
  `LaunchGameError{reason,game_id}`), `TerminateGame` (reply `TerminateGameAck`),
  profiles (`ListProfiles`→`ProfilesReport`, `CreateProfile`→`ProfileCreated`,
  `UpdateProfile`→`ProfileUpdated`, `DeleteProfile`→`ProfileDeleted`, `SetActiveProfile`→
  `ActiveProfileChanged`, errors `ProfileError`), `TimeStatus`/`SyncClock`/`SetClock`, network
  (`ScanNetworks`, `ConnectNetwork`, `DisconnectNetwork`, `NetworkStatus`, `ForgetNetwork`,
  `RestartNetwork`), Bluetooth (`BtStatus`, `BtSetPowered`, `BtStartDiscovery`,
  `BtStopDiscovery`, `BtPair`, `BtConnect`, `BtDisconnect`, `BtForget`), update
  (`CheckForUpdate`, `StartDownload`, `PauseDownload`, `StopDownload`, `ApplyUpdateEx`),
  hardware (`SetPerfProfile`, `SetHardwarePolicy`), installer (`StartInstallerTarget`,
  `PrepareInstall`), dev (`DevStatus`, `DevSetSsh`, `DevRestartSsh`, `DevSetDevd`,
  `DevRestartDevd`), `Suspend`, `Shutdown`, `Reboot`, `RollbackSlot`, `FactoryReset`.
  `screen_profile.c`/`screen_users.c` drive profiles only through this IPC; `profiles.json`
  lives at `/data/config/profiles.json`. **Control-socket caveat:** init serves one request
  connection at a time and keeps the `ShellReady` fd as a separate persistent listener;
  `QueryStatus` opens its own connection — the session host must serve sequential request
  connections plus one listener fd without deadlocking.
- **The overlay is a Raylib client** (`playos-refdistro/src/playos-overlay`: Raylib PlayOS
  backend + `libplayos-trusted` + `libplayos` + playos-v1 bindings; **LVGL only for the OSK**
  in `osk.c`). It is pre-spawned hidden and driven by the compositor via `playos_overlay_v1`
  (`about_to_show/hide`, `osk_show/hide`, `request_dismiss`, `osk_commit`), and calls
  `QueryStatus`, `TerminateGame`, `Suspend`, `Reboot`, `Shutdown`, `SetPerfProfile`. The OSK
  path is shell/game `playos_text_v1` → compositor broker → overlay `osk_show` → overlay
  `osk_commit`: **OSK requires the overlay running**.
- **init game env contract** (`playos-init/src/supervisor.c:2961-2998`): `XDG_RUNTIME_DIR`,
  `WAYLAND_DISPLAY`, `PLAYOS_GAME_ID`, `PLAYOS_PROFILE_ID`, `PLAYOS_INSTALL_PATH`,
  `PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH`, `PLAYOS_LAUNCH_TOKEN`, `PLAYOS_LIFECYCLE_FD`
  (single-byte `FOREGROUND/BACKGROUND/SUSPEND/RESUME/TERMINATE`), `PLAYOS_ACCOUNT_FD`; dev-only
  `PLAYOS_METRICS` (`src/dev_env.c`). The **profile registry** (`src/profile.c` +
  `include/playos-init/profile.h`) is root-parameterized and host-testable (`playos_profiles_*`
  take the data root; only `playos_profiles_boot()` hardcodes `/data`). It includes
  `playos-runtime/store.h` and links the shared durable store **`playos-store`**
  (`playos-runtime/src/store.c`, static; there is no `playos-init/src/store.c`).
  `playos-init/CMakeLists.txt` already wires `PLAYOS_STORE_DIR`/`PLAYOS_STORE_INCLUDE_DIR` — the
  `playos-session` host target links `profile.c` + `playos-store` + `ipc/ipc_framing.c`.
- **libplayos:** lifecycle reads `PLAYOS_LIFECYCLE_FD`
  (`playos-platform-api/src/playos_lifecycle.c:40`); input backends are `evdev`
  (`backend_evdev.c`, Linux `/dev/input`) and `stub` (`backend_stub.c`; keyboard→pad map is
  `#if defined(__linux__)`). **Existing path/env overrides to reuse:** storage
  (`PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH`, `PLAYOS_PROFILE_ID`, `PLAYOS_GAME_ID`, stub
  `XDG_DATA_HOME`/`HOME`, default `/data`, `playos_storage.c:47-136`), store
  (`PLAYOS_STORE_DATA_DIR`, `PLAYOS_STORE_WORKER`, defaults `/data` and
  `/usr/bin/playos-store-worker`), account (`PLAYOS_ACCOUNT_SOCKET`, `PLAYOS_ACCOUNT_FD`,
  default `/run/playos/account.sock`). **Still hardcoded with no override:** `playos_power.c`
  `/run/playos/control.sock`, `playos_logging.c` `/data/log/crash_marker`,
  `trusted_control.c` `/run/playos/control.sock`; device profile reads
  `/usr/share/playos/device-profile.json` (`playos_device.c:53`) with the built-in generic
  fallback when absent.
- **SDK profiles today:** `device` (musl cross, `sdk/frameworks/raylib` is musl `PLATFORM_PLAYOS`,
  libplayos musl evdev), `desktop` (host glibc, `PLAYOS_BACKEND=stub` shim at
  `sdk/desktop/install`, host raylib upstream GLFW backend at `sdk/frameworks/raylib/desktop` or
  host SDL3 at `sdk/frameworks/sdl3/desktop`), `emulator` (device build booted in QEMU by
  `playos-refdistro/scripts/emulator-run.sh`). `build.py` `PROFILES=("device","desktop",
  "emulator")`; `cli.py` `run`/`dev` validate explicit profile lists; `cmd_test` defaults
  `["device","desktop"]`; `testing.md` documents the same three profiles and report tiers
  `static/build/host/device`; `validate-templates.sh`/`smoke.sh` encode the template matrix.
  `build.py` calls `sh build-{device,desktop}.sh` with `PKG_CONFIG_LIBDIR`/`PKG_CONFIG_PATH`
  isolation; `export-sdk.sh` builds the host desktop artifacts on the Linux host. There is **no
  host glibc `PLATFORM_PLAYOS` raylib framework (ES3 or GL43), no host libplayos evdev build and
  no `session` profile** today. Raylib/C++ templates accept `PLAYOS_RAYLIB_VARIANT=es3|gl43`;
  `gl-wsi`/`vulkan-wsi` are plain Wayland xdg-shell EGL/Vulkan clients
  (`wl_display_connect`, `xdg_toplevel`, `eglCreateWindowSurface`) and `sdl3-game` uses SDL3's
  video driver (host SDL3 desktop framework builds with system deps, Wayland auto-detected) —
  all three can render inside the nested compositor via `WAYLAND_DISPLAY=playos-0`.
- **SDK bundle/CI constraint (S92/S128):** `export-sdk-bundle.sh` stages committed scaffolding
  dirs (`bin py scripts cmake meson frameworks-src perf`) and then runs `export-sdk.sh` into the
  bundle stage; it sanitizes ELFs/paths and scans for host paths/secrets, and
  `sdk-manifest-v1.json` has `additionalProperties:false` with `frameworks: ["raylib","sdl3"]`.
  **No GitHub workflow builds `/opt/playos-deps`** (`build-host-deps.sh` is not referenced in
  `.github/workflows`), so a mandatory session payload in `export-sdk.sh` would break
  dev-release/release builds — the payload must be opt-in/gated or the workflow must build host
  deps.
- **Host builds exist and need the host wlroots stack:** `playos-refdistro/scripts/build-host-deps.sh`
  installs wlroots 0.20.2 etc. under `/opt/playos-deps` (recipe 02 builds the compositor on the
  host); the shell has a host build (`-DBUILD_TESTS=ON` builds the `playos-shell` executable
  plus 30 host suites; needs libplayos, trusted IPC, wayland/EGL/GLES host libs and vendored
  raylib `PLATFORM_PLAYOS`); the overlay host build needs host raylib `PLATFORM_PLAYOS` + host
  LVGL (`playos-refdistro/src/playos-lvgl/CMakeLists.txt`) + host trusted/libplayos. All host
  builds are **glibc**; never link musl SDK libs into a host process.
- **Windows story:** ADR-0026 -> Linux x86_64 primary, WSL2 Ubuntu x86_64 supported (WSLg gives
  a Wayland display); no native Windows binaries are claimed. WSL2 typically has no `/dev/input`
  and may lack `/dev/uinput`; controllers via `usbipd-win` are the only native path there.
- **Docs/checkers:** `playos-tools/tools/check-sdk-docs.sh` (tokens/paths/skills),
  `playos-spec/tools/check-sprints.sh` (structure), `mdbook build`; `sdk-desktop-shim.md`
  declares the three-profile matrix and "no compositor, no overlay, no trusted IPC" for the
  desktop profile (S135 adds a fourth `session` profile and updates that doc).

### Review delta (2026-12-31) — verified host/source facts that shape the tasks

- **Host build recipes that already work today** (use them as the session build baseline):
  compositor — `PKG_CONFIG_PATH=/opt/playos-deps/lib/x86_64-linux-gnu/pkgconfig cmake -B build &&
  cmake --build build` (wlroots-0.20 from `/opt/playos-deps`); shell — `cmake -B build
  -DBUILD_TESTS=ON -DCMAKE_PREFIX_PATH="/opt/playos-deps;…/playos-platform-api/install"
  -DPLAYOS_INCLUDE_DIR=…/playos-platform-api/include -DPLAYOS_LIB=…/playos-platform-api/build/libplayos.so
  -DPLAYOS_TRUSTED_LIB=…/playos-runtime/build/libplayos-trusted.a
  -DPLAYOS_STORE_LIB=…/playos-runtime/build/libplayos-store.a` (see
  `playos-shell/build/CMakeCache.txt`); vendored raylib is built in-tree with `PLATFORM=PlayOS`,
  `OPENGL_VERSION=ES 3.0`. `playos-runtime`'s CMake reads IPC through
  `../playos-refdistro/src/playos-init/ipc` (`PLAYOS_IPC_DIR`) — the workspace symlink tree must
  exist before host builds. `/opt/playos-deps/bin/wayland-scanner` is 1.24; use it, not the
  distro 1.22.
- **Overlay and LVGL have no host mode yet.** `playos-refdistro/src/playos-overlay/CMakeLists.txt`
  finds raylib/libplayos-trusted/libplayos/LVGL only under `${CMAKE_SYSROOT}/usr/{lib,include}`
  (`REQUIRED`) — T4 adds `CMAKE_PREFIX_PATH`-driven discovery or a host option. Host raylib
  `PLATFORM_PLAYOS` comes from `src/playos-raylib/CMakeLists.txt` (`PLAYOS_RAYLIB_SOURCE_DIR`,
  `PLAYOS_RAYLIB_GL=es3|gl43`); host LVGL from `src/playos-lvgl/CMakeLists.txt`
  (`PLAYOS_LVGL_SOURCE_DIR=playos-shell/external/lvgl`, `lv_conf.h` hash-checked against the
  vendored copy).
- **SDK bundle manifest is strict but the session payload needs no schema change.**
  `sdk-manifest-v1.json` has top-level `additionalProperties:false`, `frameworks` enum
  `raylib|sdl3` (and `export-sdk-bundle.sh` asserts `frameworks == ["raylib","sdl3"]` from
  `sdk/frameworks/*`), and `sdk_manifest.py` pins `SCHEMA_SHA256 = 49862bcd…`. The payload lives
  at `sdk/session/` and is counted by the aggregate inventory (`file_count`/`total_bytes`) and
  `checksums.sha256` — no manifest key needed; adding one would require both schema copies and
  the pin. `export-sdk.sh` builds the desktop payload (`sdk/desktop`, desktop raylib, SDL3
  desktop) — the session build hooks in there.
- **`playos-tools` profile touchpoints:** `build.py::PROFILES=("device","desktop","emulator")` and
  `plan_build` script map + `--profile` help; `cli.py` `run` whitelist
  `("desktop","emulator","device")` (`cli.py:717`), `dev --profile choices=["desktop","device"]`
  (`cli.py:165`), `cmd_test` default `["device","desktop"]`; `sdk/scripts/build-{device,desktop,
  emulator}.sh` (add `build-session.sh`); `validate-templates.sh` per-template matrix;
  `smoke.sh` desktop-SDL3 block; `doctor.py` `sdl3_desktop` check as the template for a session
  check; `check-sdk-docs.sh` required path/token lists. `playos.lock.json` has no profile field
  (no lock change). Report tiers stay `static/build/host/device` — a session build reports in
  `build`, an optional session run in `host`.
- **Shell status gap (already folded into the state bullets):** no `StatusReport` parser exists,
  the startup `QueryStatus` buffer is 256 bytes, and the only envs read in `main.c` are
  `PLAYOS_DEBUG_SCREEN`/`PLAYOS_RECOVERY` — T6 adds the parser, a larger buffer and
  `PLAYOS_SESSION` startup gating.
- **`playos-spec` docs touched outside this file:** `sdk-desktop-shim.md` (the "no compositor, no
  overlay, no trusted IPC" statement is desktop-only), `testing.md` (seven CI layers — add the
  session-smoke layer), `SUMMARY.md` (new `desktop-session.md`). No existing `desktop-session.md`
  exists yet (T1 creates it).

### Gotchas that will cost hours

- **Host `wayland-scanner` 1.22 cannot parse wayland-protocols 1.50** — use the Buildroot host
  scanner (`output/<target>/host/bin/wayland-scanner`); the session host build must pick it up.
- **`PLAYOS_BACKEND` has no `nested` value** — `wayland` is the nested backend; anything else is
  silently headless (no window, nothing renders).
- **The compositor chmods `"/run/playos/%s"`** — with `XDG_RUNTIME_DIR` overridden but that path
  still hardcoded, the compositor aborts at "failed to chmod Wayland socket". Fix the path
  plumbing before trying a nested run.
- **Do not call `playos_ipc_server_create()`/`playos_ipc_server_check_peer()` from the session
  host** — they `chown(root:1000)`/chmod 0660 and accept only gid 1000/uid 0; add a parameterized
  same-uid server variant instead (keep init's behavior unchanged).
- **The wire message is `ShellReady`** (no `RegisterShell`); its connection becomes the
  persistent listener. `QueryStatus` replies `StatusReport`; `LaunchGame` replies
  `LaunchGameAck{game_id,pid,launch_token}`/`LaunchGameError{reason,game_id}`; `TerminateGame`
  replies `TerminateGameAck`. `playos_trusted_launch_game()` treats `Error`/`LaunchGameError`
  as failure; success returns the body.
- **Shell data paths include `settings.c:998`**, which rewrites the profiles root to
  `/data/profiles` — fix `g_dir`/`g_profiles_root` initialization and every reset together.
- **Nested output size is fixed by wlroots** (`WLR_WL_OUTPUTS`, default 1280×720); there is no
  resize handling. Have the session host set `WLR_WL_OUTPUTS` from `PLAYOS_SESSION_SIZE`; do
  not promise a resizable window in this sprint.
- **Parent display must be Wayland** — the wlroots `wayland` backend needs `WAYLAND_DISPLAY`.
  An X11-only host needs `weston` (or an `XWayland`-less Wayland session); the CLI must fail
  with an actionable `no_wayland_display` error.
- **Mixed ABIs and per-template linkage:** host compositor/shell/overlay/session are glibc builds
  against host Mesa and `/opt/playos-deps`. Session-profile games are host glibc builds (raylib
  family uses host `PLATFORM_PLAYOS` raylib ES3 or GL43; `gl-wsi`/`vulkan-wsi` use host
  EGL/GLES/GL/Vulkan + wayland-client; `sdl3-game` uses host SDL3 + `playos_sdl`), all with host
  `libplayos` evdev. Do not try to launch the musl device binary inside the session in this
  sprint — that is the emulator/Ally path (see Decisions).
- **First-frame rule:** the compositor hides a game until it commits a buffer; `playos-session`
  must send `SetExpectedGame{game_id,launch_token}` on launch, relay `GameSurfaceReady`, and
  send `ClearExpectedGame` on exit or spawn failure (init `e272920`), or the game stays in
  `GAME_STARTING`/invisible.
- **No compositor keyboard forwarding** — controller input comes from shell evdev; keyboard
  play needs a `uinput` virtual gamepad helper (the `playos-dev input` pattern; `/dev/uinput`
  permission/udev rule documented). On WSL2 `/dev/uinput` is usually absent: verify early and
  document (usbipd-win controller or no input).
- **OSK requires the overlay** — the compositor's `playos_text_v1` broker raises the overlay's
  LVGL OSK; with `--no-overlay` the shell must report OSK unavailable.
- **Shell idle ~8 fps is the idle policy**, not a defect; screens must mark themselves busy for
  animation. Shell `PERF` emission is gated on `/etc/playos/devd.enable` (`main.c:1536`), so a
  session emits no PERF unless a flag is added.
- **Hardcoded `/data` and `/run/playos`** exist in shell, compositor, runtime
  (`trusted_control.c`, `store.c`) and libplayos (`playos_storage.c`, `playos_store.c`,
  `playos_account.c`, `playos_power.c`, `playos_logging.c`). Reuse existing envs and add
  `PLAYOS_DATA_DIR`/`PLAYOS_RUNTIME_DIR` once in shared path helpers; grep the tree for leftovers
  before claiming isolation.
- **Store worker and cloud/account daemons are device-only**: `playos_store_*` spawns a worker
  (`PLAYOS_STORE_WORKER`, default `/usr/bin/playos-store-worker`) + libcurl, account uses
  `/run/playos/account.sock`; the session must not spawn them and must show honest
  offline/unavailable states.
- **Exporting the session payload is opt-in** — release CI runners do not build
  `/opt/playos-deps`; `export-sdk.sh` must build `sdk/session` only when host deps are present
  or `PLAYOS_EXPORT_SESSION=1`, otherwise warn and skip so existing release/dev builds stay
  green. The bundle sanitizer strips ELFs and rewrites host paths — verify `$ORIGIN` rpaths and
  the clean-path scan on the new binaries.
- **WSLg:** the parent Wayland server is supplied by WSLg; verify early that the wlroots Wayland
  backend creates a GL context there (Mesa d3d12). `build-host-deps.sh` must run inside WSL.

- **`setenv("XDG_RUNTIME_DIR", …, 0)` does not overwrite** an already-set value
  (`compositor.c:665`) and `diagnostics.c` runs from `main()` before compositor init — resolve
  `PLAYOS_RUNTIME_DIR` once and use it for the socket, chmod, readiness, diagnostics log and
  `IPC_SOCK_PATH`.
- **The shell's `StatusReport`/`QueryStatus` path is a ready-notification only** — 256-byte
  buffer at `main.c:1479`, body ignored; adding `"session":true` without growing the buffer
  truncates the JSON. Add the parser + buffer bump + `PLAYOS_SESSION` early gate in T6.
- **`profile.c` links `playos-store`** (`playos-runtime/src/store.c`), not a `playos-init/src/store.c`
  — include `playos-runtime`'s header paths in the session target.
- **`playos-runtime` CMake reads IPC via `../playos-refdistro/src/playos-init/ipc`** (`PLAYOS_IPC_DIR`)
  — the workspace symlink tree must exist for host builds of runtime/init/session.
- **Overlay/LVGL/raylib host builds are new work**: overlay's CMake is sysroot-only; host LVGL
  needs `PLAYOS_LVGL_SOURCE_DIR` + the `lv_conf.h` hash check; host raylib needs the vendored
  `external/raylib` and `/opt/playos-deps` for wayland/EGL.
- **SDK bundle manifest `additionalProperties:false` + pinned schema hash**: put the session
  payload under `sdk/session/` (covered by inventory/checksums); adding a top-level key means
  updating both `sdk-manifest-v1.json` copies and `SCHEMA_SHA256` in `sdk_manifest.py`.
- **Every `playos-tools` profile list must learn `session`**: `build.py` PROFILES/script map,
  `cli.py` run/dev/test whitelists and help text, `sdk/scripts/`, `validate-templates.sh`,
  `smoke.sh`, `doctor.py`, `check-sdk-docs.sh` token lists.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 135 — Desktop-Hosted PlayOS Session.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-135.md — the complete,
agent-ready spec. Also read playos-spec/src/desktop-session.md (S135-T1), playos-compositor and
playos-shell AGENTS.md + src/main.c, playos-init/ipc/ipc.h + ipc/ipc_server.c,
playos-init/src/ipc_handler.c, playos-init/src/supervisor.c, playos-init/src/profile.c,
playos-runtime/src/trusted_control.c, playos-refdistro/src/playos-overlay,
playos-tools/docs/sdk.md and playos-spec/src/sdk-desktop-shim.md.

WORK ISOLATED: implement the tasks in order; a task's primary repo is the only repo you write
for that task unless the Required Repository Changes table lists more. S135-T8 close-out is
coordinator-owned — do NOT do it.

DELIVERABLE: the real playos-compositor (nested PLAYOS_BACKEND=wayland), playos-shell,
playos-overlay and a session-profile game in a window on a Linux Wayland desktop / WSLg, driven
by a host playos-session service with overridable runtime/data roots; `playos build --profile
session` (raylib es3/gl43, raw WSI, SDL3 templates), `playos session`, `playos test/run/dev
--profile session`, shell session states, docs/checker/CI smoke, and evidence on a desktop and
WSL2+WSLg. No kernel/defconfig/device-image change.

FIRST ACTIONS: cd /home/nikmes/playos && for d in playos-spec playos-compositor playos-shell playos-init playos-runtime playos-platform-api playos-refdistro playos-tools; do git -C "$d" status -sb && git -C "$d" log --oneline -3; done
then read the files above. Commit per repo/task. Run host ctests, check-sprints.sh, check-sdk-docs.sh and mdbook before finishing.
```

---

## Decisions locked

1. **Real components only.** The session runs the real `playos-compositor` (nested
   `PLAYOS_BACKEND=wayland`), `playos-shell` and `playos-overlay`; there is no separate mock
   shell or Windows UI port in this sprint. OSK/overlay fidelity requires the overlay; without
   it the shell reports the OSK unavailable.
2. **Host glibc session build; the musl device binary stays on emulator/Ally.** Compositor,
   shell, overlay and `playos-session` are host glibc builds (host Mesa + `/opt/playos-deps`).
   Games use a new SDK **`session`** profile: same source, host glibc, host `libplayos` with the
   evdev backend, and per-template host linkage — raylib/C++ templates link host
   `PLATFORM_PLAYOS` raylib (ES3 and GL43 variants); `gl-wsi`/`vulkan-wsi` link host
   EGL/GLES/GL/Vulkan + wayland-client; `sdl3-game` links the host SDL3 + `playos_sdl`
   framework. Rust/Zig external-toolchain starters are out of scope for `session`. Running the
   musl device binary in the session is out of scope; the emulator profile remains the
   device-binary check.
3. **`playos-session` lives in `playos-init` as a separate host target.** It reuses `ipc/`
   framing/client code, the profile registry (`src/profile.c` + `store.c`) and the supervisor
   env contract; it implements only the init subset the session needs. It never mounts, never
   runs as PID 1, and never applies Landlock, seccomp or uid/gid drops. A parameterized same-uid
   server-socket helper is added to `ipc/ipc_server.c` (init keeps its current ownership/peer
   rules).
4. **Path roots are environment-overridable.** Existing libplayos envs (`PLAYOS_SAVE_PATH`,
   `PLAYOS_CACHE_PATH`, `PLAYOS_PROFILE_ID`, `PLAYOS_GAME_ID`, `PLAYOS_STORE_DATA_DIR`,
   `PLAYOS_STORE_WORKER`, `PLAYOS_ACCOUNT_SOCKET`, `PLAYOS_ACCOUNT_FD`) are kept; the compositor,
   shell, `libplayos-trusted`, libplayos power/logging and the session host honor
   `PLAYOS_RUNTIME_DIR` (default `/run/playos`) and `PLAYOS_DATA_DIR` (default `/data`) for the
   remaining hardcoded paths. Defaults are unchanged on the device and no bind mounts or user
   namespaces are required. An optional `PLAYOS_DEVICE_PROFILE` path override on
   `playos_device.c` may simulate a target device profile.
5. **Session state root.** `PLAYOS_SESSION_ROOT` defaults to
   `${XDG_DATA_HOME:-$HOME/.local/share}/playos/session`, containing `run/` and `data/`; games
   are staged into `data/games/<id>` using the device `/data/games` layout.
6. **Windows is WSL2+WSLg only.** ADR-0026 is unchanged: the session needs a Wayland display;
   Windows 11 WSLg supplies one. No native Windows binaries are claimed. WSL2 input limitations
   (`/dev/input`/`/dev/uinput`) are documented and parked honestly.
7. **Unsupported services return typed results, never fake success.** OS-bound control-socket
   requests (network, Bluetooth, update, installer, hardware policy, dev services, perf profile,
   rollback/factory reset) return the existing `unsupported`/error shape, and `QueryStatus`'s
   `StatusReport` carries a `"session": true` marker so the shell shows honest session states.
8. **Input:** controllers use the existing evdev path (`/dev/input`); keyboard play uses an
   opt-in `uinput` virtual gamepad helper (same pattern as `playos-dev input`), with documented
   permissions. No compositor keyboard forwarding is added.
9. **No sandbox.** The session is a development environment: the game runs as the user with no
   Landlock/seccomp/uid drop. This fidelity limit is stated in the docs and the About screen;
   never run untrusted games in it.
10. **No ABI change.** The `session` profile adds no public `libplayos` symbol; `PLAYOS_API_VERSION`
    and the SONAME are unchanged.
11. **Session is a first-class fourth SDK profile.** `device`, `desktop`, `emulator`, `session`
    are recognized by `playos build/run/dev/test`, template validation, smoke, `doctor`, docs
    (`sdk.md`, `testing.md`, `sdk-desktop-shim.md`, new `docs/session.md`) and the checker.
12. **Session runtime export is opt-in in `export-sdk.sh`.** The host `sdk/session` payload is
    built when `/opt/playos-deps` is present or `PLAYOS_EXPORT_SESSION=1`; otherwise it is
    skipped with a warning so existing release/dev bundle CI stays green. The bundle
    sanitizer/manifest/checksums must cover the payload when present.

---

## Design

### Session topology

```text
Desktop Wayland (host "wayland-0", or WSLg on Windows 11)
└─ playos-compositor   [host glibc, PLAYOS_BACKEND=wayland, output via WLR_WL_OUTPUTS (default 1280x720)]
   ├─ playos-shell     [host glibc, PlayOS raylib backend, playos-v1 trusted shell]
   ├─ playos-overlay   [host glibc, Raylib + LVGL OSK, optional: overlay + OSK]
   └─ game             [SDK session profile: host glibc; raylib PLATFORM_PLAYOS | raw WSI | SDL3]
playos-session         [host glibc, playos-init] control.sock + compositor.sock + launch/env
env: WAYLAND_DISPLAY=playos-0  PLAYOS_RUNTIME_DIR=<root>/run  PLAYOS_DATA_DIR=<root>/data
```

The parent display comes from `WAYLAND_DISPLAY` (host variable, mandatory; the CLI errors
`no_wayland_display` otherwise); session processes use the session's own
`WAYLAND_DISPLAY=playos-0` and `XDG_RUNTIME_DIR=$PLAYOS_RUNTIME_DIR`. The session host sets
`WLR_WL_OUTPUTS` from `PLAYOS_SESSION_SIZE` (default `1280x720`); the nested window is fixed-size
in this sprint.

### `playos-session` contract

`playos-session` is the server on `$PLAYOS_RUNTIME_DIR/{control.sock,compositor.sock}` and the
owner of the session game and overlay processes. It has one request connection at a time plus
the persistent `ShellReady` listener fd (same shape as init). Minimum message subset (JSON
bodies, `v:1`):

| Direction | Message | Behavior |
|---|---|---|
| shell/overlay → session | `QueryStatus` | Reply `StatusReport` with the init fields + `"session": true`; device model `PlayOS Session`; OS `session`; active profile from the session registry; no battery/thermal/update claims |
| shell → session | `ShellReady` | No reply; promote the connection fd to the persistent listener; stream `GameStarted`/`GameExited`/`GameCrashed` frames on it |
| shell/overlay → session | `LaunchGame{game_id["manifest_path"]}` | Validate the manifest under `data/games/<id>`, spawn the session binary with the init env contract (no `PLAYOS_ACCOUNT_FD`, no sandbox), send `SetExpectedGame{game_id,launch_token}` to the compositor, reply `LaunchGameAck{game_id,pid,launch_token}` (or `LaunchGameError{reason,game_id}`) |
| shell/overlay → session | `TerminateGame` | Send `TERMINATE` on the game lifecycle pipe, then SIGTERM; reply `TerminateGameAck` |
| shell → session | `ListProfiles`/`CreateProfile`/`UpdateProfile`/`DeleteProfile`/`SetActiveProfile` | Serve from `data/config/profiles.json` + `data/profiles/<id>/` using the profile module; reply `ProfilesReport`/`ProfileCreated`/`ProfileUpdated`/`ProfileDeleted`/`ActiveProfileChanged`, errors `ProfileError` |
| shell → session | `TimeStatus`/`SyncClock`/`SetClock` | Report host time; `SyncClock` is a no-op success; `SetClock` refused |
| shell/overlay → session | `Shutdown`/`Reboot` | Stop the session (terminate game, stop overlay/shell/compositor); no power action; no reply needed (match init's `send_only` contract for `Suspend`; `Shutdown`/`Reboot` reply ack where the client waits) |
| overlay → session | `Suspend`, `SetPerfProfile` | Typed `unsupported`/no-op success per the client's expect-reply shape; never block the overlay |
| shell/overlay → session | network, Bluetooth, update, installer, hardware policy, dev, rollback, factory reset | Typed `unsupported` failure with a reason string (no fake values) |
| session → shell | `GameStarted`, `GameExited{code}`, `GameCrashed{signal_or_code}` | Mirror init's event frame shapes; `GameStarted` only after the compositor reports `GameSurfaceReady` |
| session → compositor | `SetExpectedGame{launch_token,game_id}`, `ClearExpectedGame`, `ForceTerminateGame`, `ShowOverlay`, `HideOverlay` | Same message types/fields init sends |
| compositor → session | `GameSurfaceReady`, `CompositorStateChanged` | Relay to shell as `GameStarted` / idle state; `ClearExpectedGame` on exit/spawn failure |

`playos-session` also bootstraps the data tree on first start: `config/profiles.json` (default
`Player 1`), `config/`, `profiles/<id>/{settings,saves,cache,screenshots}`, `games/`, `log/`,
`screenshots/`, `playtime/`, `cache/`, and creates the default profile directory tree (mirror
of `playos_profiles_boot` without mounts). It spawns the overlay (unless `--no-overlay`) and
maps it through the compositor's `ShowOverlay`/`HideOverlay` path; `SetExpectedGame`/game
lifecycle drives `playos_overlay_v1` as on device.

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
host glibc binary from the same project source with per-template linkage:

| Template family | Session linkage |
|---|---|
| `raylib-game`, `raylib-2d-starter`, `cpp-game`, `sdk-reference` | host `PLATFORM_PLAYOS` raylib framework (`raylib-playos` ES3 default + `raylib-playos-gl43`), host `libplayos` (evdev) |
| `gl-wsi`, `vulkan-wsi` | host EGL/GLES/GL/Vulkan + wayland-client + wayland-protocols (desktop-style pkg-config), host `libplayos` (evdev); renders as a Wayland xdg client in the session compositor |
| `sdl3-game` (Meson) | host SDL3 + `playos_sdl` framework (existing `sdk/frameworks/sdl3/desktop`, Wayland video driver) + host `libplayos` (evdev) |
| `cloud-demo` (libplayos-only C: `graphics:"none"`, CMake links only `playos`+`m`, no raylib) | plain C: host `libplayos` (evdev) + `libm`, like the desktop profile |
| `rust-game`, `zig-game` | external Cargo/Zig toolchains — `session` not claimed; return `unsupported_profile` with guidance |

- The profile exports `PLAYOS_PROFILE=session`, `PLAYOS_RUNTIME_DIR`/`PLAYOS_DATA_DIR`,
  `WAYLAND_DISPLAY=playos-0` (set by the launcher, not baked in), and optionally
  `-DPLAYOS_SESSION=1` (CMake) / `-Dplayos_session=true` (Meson) for templates that branch.
- `build-session.sh` is the fourth build script beside device/desktop/emulator and uses the
  host compiler with isolated pkg-config (never `PKG_CONFIG_LIBDIR` pointing at the musl SDK);
  it requires the session runtime payload under `sdk/session/` (see below).

### Host session runtime payload

`export-sdk.sh` gains an opt-in host `session` payload (built with the host toolchain against
`/opt/playos-deps` and host graphics libs; non-system deps from `/opt/playos-deps` plus the
PlayOS host libs are `ldd`-closed into `sdk/session/lib` with an `$ORIGIN/../lib` rpath; host
Mesa/EGL/GLES/Wayland-client/ALSA stay documented system prerequisites like the desktop
profile):

```text
sdk/session/bin/playos-compositor  playos-shell  playos-overlay  playos-session
sdk/session/lib/…                  host wlroots/deps + LVGL + libplayos (evdev) + raylib (PLATFORM_PLAYOS ES3/GL43)
sdk/session/pkgconfig/             session playos.pc / raylib-playos.pc / raylib-playos-gl43.pc
```

`export-sdk.sh` skips the payload with a warning when `/opt/playos-deps` is absent and
`PLAYOS_EXPORT_SESSION` is not set; `export-sdk-bundle.sh` must include it in inventory/checksums
and pass the sanitizer (strip ELF, rewrite host paths in rpaths/strings, clean-path scan) and a
documented size budget.

### Shell behavior in a session

Session-aware behavior is driven by `"session": true` in the `StatusReport` reply (and an
optional `PLAYOS_SESSION=1` env for startup before status arrives):

| Screen / action | Session behavior |
|---|---|
| Users picker, Home, Library, Game Detail, Settings (appearance/audio/text/icon/theme rows), Profile, Gallery, Media, About, Time, Splash | Real; data under `PLAYOS_DATA_DIR`; screenshots via nested screencopy |
| Settings → Performance & Power rows, panel overdrive, battery limit, TDP, brightness | Hidden or shown as unavailable (no device sysfs/policy) |
| Network, Bluetooth | Honest unavailable state from the typed `unsupported` replies |
| System → Updates, Recovery, Installer, Developer Companion | Hidden/gated in session; actions refuse |
| Store screens | No worker/sources; offline/unavailable state, no worker spawn |
| Account, Trophies, Leaderboards | Unlinked/offline states (no account daemon) |
| About | Shows `PlayOS Session` and the no-sandbox fidelity note |
| OSK / text entry | Available when the overlay runs; `--no-overlay` shows OSK unavailable |

### Fidelity contract

| Real (same code) | Session-only difference | Not simulated |
|---|---|---|
| Compositor, shell, overlay, playos-v1/Wayland protocol, foreground state machine, first-frame rule, wlr-screencopy, raylib PlayOS backend, evdev input path, profiles/settings/saves/screenshot layouts, Library/Game Detail/launch/lifecycle, OSK (controller-driven, needs overlay) | Host GPU/Mesa instead of Ally RADV; fixed nested window size from `WLR_WL_OUTPUTS`; no `/data` or `/run/playos`; no `PLAYOS_ACCOUNT_FD`; device profile generic unless `PLAYOS_DEVICE_PROFILE` is set | Landlock/seccomp/uid sandbox; DRM/KMS/atomic modeset; 120 Hz vblank pacing; Wi-Fi/BT stacks; A/B updates/recovery/installer; Store worker/cloud/account daemons; battery/TDP/thermal; HDMI/4K output policy |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | This sprint; `src/desktop-session.md` contract (T1); ADR-0027 (session is the non-device fidelity path; no native Windows port); update `sdk-desktop-shim.md` (fourth `session` profile, "no compositor/overlay" is desktop-only) and `testing.md` (`--profile session` + session smoke layer); `SUMMARY.md` + roadmap; close-out Result |
| `playos-compositor` | Honor `PLAYOS_RUNTIME_DIR` for `XDG_RUNTIME_DIR`, socket path/chmod, readiness file, diagnostics dirs and `IPC_SOCK_PATH` (defaults unchanged); nested-`wayland` smoke (size from `WLR_WL_OUTPUTS`, fixed window); host tests |
| `playos-shell` | Honor `PLAYOS_DATA_DIR` for every `/data/...` path (settings `g_dir`/`g_profiles_root` incl. `settings.c:998` reset, main.c debug/screenshots/playtime/updates, screens); session-mode states via `StatusReport.session`; About session label; OSK-unavailable state when overlay absent; tests |
| `playos-runtime` | `libplayos-trusted` `CONTROL_SOCK_PATH` honors `PLAYOS_RUNTIME_DIR` (default `/run/playos`); store path helpers if `/data` hardcoded; tests |
| `playos-platform-api` | Host-buildable `PLAYOS_BACKEND=evdev` library for the session profile; env/path matrix (reuse existing envs; override `playos_power.c` control socket, `playos_logging.c` crash marker, optional `PLAYOS_DEVICE_PROFILE`); no ABI change |
| `playos-init` | New `session/` host target `playos-session` (control.sock subset with `ShellReady`/`StatusReport`/acks, profiles via `profile.c`+`store.c`, compositor.sock server, game + overlay spawn, lifecycle pipe, data bootstrap, unsupported replies, session flag); parameterized same-uid server-socket helper in `ipc/ipc_server.c`; host tests; README host-build note (no `AGENTS.md`); no PID1 behavior change |
| `playos-refdistro` | Opt-in host session payload in `export-sdk.sh` (`PLAYOS_EXPORT_SESSION`/host-deps detect; `sdk/session/{bin,lib,pkgconfig}`; host compositor/shell/overlay[raylib+LVGL]/session + host raylib ES3/GL43 + host libplayos evdev; rpath closure of `/opt/playos-deps` libs; host LVGL); `export-sdk-bundle.sh` inventory/checksums/sanitizer/size budget (and optional workflow gating); **no** kernel/defconfig/image change |
| `playos-tools` | `PLAYOS session` in `build.py`/`build-session.sh` (CMake+Meson; per-template linkage; variants es3/gl43); `playos session`, `run/dev/test --profile session` and CLI profile whitelists; `validate-templates.sh`/`smoke.sh` session entries; project staging into `data/games/<id>`; Wayland-parent `no_wayland_display` error; keyboard→uinput helper (WSL2 caveat); `doctor` session check; `docs/session.md`, quickstart WSL2, `sdk.md`, `graphics.md`, troubleshooting; checker tokens; tests |
| `playos-skills` | Update the PlayOS skill references for the session workflow (`sdk.md`, `setup.md` WSL2 note) |
| `playos-memorymap` | Close-out: STATUS/roadmap, session recipe, gotchas added while implementing |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S135-T1 | Spec contract: `src/desktop-session.md` (topology, IPC subset incl. `ShellReady`/`StatusReport`/acks, paths, fidelity), ADR-0027, update `sdk-desktop-shim.md` + `testing.md` (seven-layer list + session-smoke layer), `SUMMARY.md`/link updates | `playos-spec` | done (2026-12-31) |
| S135-T2 | Path-root overrides: `PLAYOS_RUNTIME_DIR` helper used for compositor `XDG_RUNTIME_DIR` (override semantics — `setenv(...,0)` today), socket chmod, readiness, diagnostics log (`main()` init) and `IPC_SOCK_PATH`; shell `PLAYOS_DATA_DIR` for all 27 `/data` literals incl. `settings.c:998`, `main.c` screenshots/playtime/debug screen; `trusted_control.c` control socket; `playos_power.c` control socket, `playos_logging.c` crash marker, optional `PLAYOS_DEVICE_PROFILE`; host tests incl. default-unchanged and socket/chmod/path consistency | `playos-compositor` | done (2026-12-31) |
| S135-T3 | `playos-session` host service (target in `playos-init` CMake linking `profile.c` + `playos-store` + `ipc/ipc_framing.c`; `PLAYOS_IPC_DIR` workspace path): same-uid server-socket helper in `ipc/ipc_server.c`, `ShellReady` listener + `StatusReport` (fields + `"session":true`), Launch/Terminate acks (`LaunchGameAck`/`LaunchGameError`/`TerminateGameAck`), profiles via `profile.c`, compositor.sock server, game + overlay spawn/lifecycle (`SetExpectedGame`/`ClearExpectedGame`), data bootstrap from `PLAYOS_SESSION_ROOT`, typed `unsupported` replies, tests | `playos-init` | done (2026-12-31) |
| S135-T4 | Host session runtime payload: opt-in `sdk/session/` export in `export-sdk.sh` (host compositor/shell/overlay/session + host `PLATFORM_PLAYOS` raylib ES3/GL43 + host LVGL + host libplayos evdev; `CMAKE_PREFIX_PATH`/host-mode discovery for the overlay + `playos-lvgl`/`playos-raylib` host builds; `/opt/playos-deps/bin/wayland-scanner`; `$ORIGIN` rpath closure; bundle inventory/checksums/sanitizer/size check); `build-session.sh` + `--profile session` (per-template linkage); doctor check | `playos-refdistro` | done (2026-12-31; bundle sanitizer run parked) |
| S135-T5 | `playos session` launcher + `run/dev/test --profile session` whitelists (`build.py` PROFILES/script map, `cli.py` run/dev/test + help text), project staging under `PLAYOS_SESSION_ROOT/data/games/<id>`, `PLAYOS_SESSION_SIZE`/`WLR_WL_OUTPUTS`, Wayland-parent `no_wayland_display`, keyboard→uinput helper (WSL2 caveat), JSON contract and tests (fake session binaries) | `playos-tools` | done (2026-12-31; keyboard→uinput helper parked) |
| S135-T6 | Shell session-mode behavior: add a real `StatusReport` parser (grow the 256-byte startup buffer) + `PLAYOS_SESSION=1` env gate, About `PlayOS Session` label, OS-bound screen unavailable/hidden states, store/cloud/account gating (no worker spawn), OSK-without-overlay state; tests (status parse incl. `session:true`, gating model) | `playos-shell` | done (2026-12-31) |
| S135-T7 | Docs, checker and CI: `docs/session.md`, quickstart WSL2/WSLg section, `sdk.md` profile table/CLI rows, `graphics.md`/troubleshooting, `validate-templates.sh`/`smoke.sh` session entries, `check-sdk-docs.sh` tokens (`build-session.sh`, `docs/session.md`, `playos session`), headless-Weston smoke, skill references | `playos-tools` | done (2026-12-31; full validate-templates/smoke matrices parked) |
| S135-T8 | Validation matrix (Linux Wayland desktop + WSL2/WSLg + headless smoke) and close-out: Result write-up, pins, roadmap/STATUS/memorymap (S134/S136 close-outs already landed; rebase if needed) | `playos-spec` | done (2026-12-31; desktop/WSL2 manual validation parked) |

---

## Acceptance Criteria (exit)

1. On a Linux Wayland desktop (GNOME/KDE Wayland or Weston), `playos session` opens a nested
   compositor window sized from `PLAYOS_SESSION_SIZE`/`WLR_WL_OUTPUTS` (default 1280x720, fixed
   size) showing the real `playos-shell` (picker → Home); the compositor log shows
   `playos-compositor: ready, socket=playos-0, backend=wayland`, `compositor: new output '…'
   (WxH)` and `trusted: shell client registered (pid N)`; a missing `WAYLAND_DISPLAY` fails with
   `no_wayland_display`.
2. Session-profile builds succeed for `raylib-2d-starter` (es3 and gl43 variants), `sdk-reference`,
   `gl-wsi` and `sdl3-game`; at least one raylib project and one non-raylib project (`gl-wsi` or
   `sdl3-game`) launch from Game Detail, render inside the compositor window, receive
   `FOREGROUND`, exit/terminate as `GameExited` and return to the shell — evidenced by
   session/shell/compositor logs plus a screenshot.
3. Settings, profile registry, saves/cache paths and screenshots are created under
   `$PLAYOS_SESSION_ROOT/data`; nothing is written to `/data` or `/run/playos` by a session run
   (verified as a non-root user with `HOME` set to a temp dir and `/data` + `/run/playos`
   absent/unwritable — grep for `/data`/`/run/playos` leftovers in logs as a second check), and
   `playos-session` serves control/compositor sockets owned by the invoking user (compositor
   socket + chmod + readiness + diagnostics + IPC socket all under the one
   `PLAYOS_RUNTIME_DIR`).
4. OS-bound control requests (network, Bluetooth, update, installer, hardware policy, perf
   profile, dev, rollback, factory reset) return typed `unsupported` results; the shell parses
   `StatusReport` (`"session":true`, larger buffer) or reads `PLAYOS_SESSION=1` and renders
   honest session states for Network, Bluetooth, Store and Account without errors or crashes;
   About shows `PlayOS Session` and the no-sandbox note; with `--no-overlay` the OSK reports
   unavailable; with the overlay running, OSK text entry works.
5. `PLAYOS_RUNTIME_DIR`/`PLAYOS_DATA_DIR` defaults are unchanged: existing host ctests pass
   (compositor `gpu-select`/`perf-stats`, shell suites, init 18+, runtime, platform-api), the
   QEMU boot check (`qemu-boot-check.sh`) passes on an unchanged image config, and
   `playos test --profile session` reports a passing build tier.
6. WSL2 (Ubuntu x86_64, Windows 11) + WSLg: the same session starts on `wayland-0`, shows the
   shell and launches the session-built sample; evidence recorded; WSL2 input limitations
   (`/dev/input`/uinput absent) documented honestly.
7. Docs and checks: `playos-tools/docs/session.md`, quickstart WSL2 section, `sdk.md` profile
   table, `graphics.md` and troubleshooting are updated; `sdk-desktop-shim.md` and `testing.md`
   reflect the fourth profile; `tools/check-sprints.sh`, `tools/check-sdk-docs.sh`,
   `validate-templates.sh`/`smoke.sh` session entries and `mdbook build` pass; skill references
   updated. A bundle export without `/opt/playos-deps` (and without `PLAYOS_EXPORT_SESSION`)
   still succeeds, warning/skipping the session payload.
8. Result section filled; roadmap/`STATUS.md` updated; pins bumped only if a component commit
   reaches the image (`versions.lock` stays unchanged when no image consumption changes; state
   that). Close-out files coordinate with S134.

---

## Test Strategy

- **Host (`ctest`):** path-override resolution tests (compositor/shell/runtime/platform-api,
  including `settings.c:998` and one-root consistency for socket/chmod/readiness/diagnostics/
  IPC; defaults unchanged); same-uid socket helper and peer-check tests; session-host
  unit/integration tests with a fake game script (control.sock subset with `ShellReady`,
  `StatusReport` incl. `session:true`, `LaunchGameAck`/`LaunchGameError`, `TerminateGameAck`,
  profile replies, launch env, lifecycle pipe bytes, GameStarted/Exited/Crashed ordering,
  overlay messages, unsupported replies, single-connection behavior); shell status parsing and
  session gating tests; CLI tests with fake runtime binaries (plan/stage/JSON/exit codes,
  profile whitelists, `no_wayland_display`).
- **Bundle/export (CI-friendly):** `export-sdk.sh` without `/opt/playos-deps` and without
  `PLAYOS_EXPORT_SESSION` warns/skips the session payload and produces the byte-compatible
  existing bundle (no manifest schema change needed — inventory/checksums only); with the
  payload present the sanitizer, `checksums.sha256`, `file_count`/`total_bytes` and `$ORIGIN`
  rpath check pass.
- **Template/CLI matrices:** `validate-templates.sh`/`smoke.sh` build the session variants
  (raylib es3+gl43, gl-wsi, sdl3-game); `playos test --profile session` and `sdk-verify` doc
  checker run in CI.
- **Session smoke (CI-able):** headless Weston (`weston --backend=headless-backend.so`) as the
  parent Wayland display; start session host + compositor + shell (+ overlay), launch a
  session-built `sdk-reference` until `GameSurfaceReady`, assert logs and clean exit; software
  GL acceptable.
- **Desktop validation (manual, evidence recorded):** GNOME/KDE Wayland or Weston with host GPU;
  screenshots of picker/Home/Library/Game Detail, a running game in the window, screenshots
  folder, About, OSK; controller and keyboard→uinput pad.
- **WSL2 + WSLg (manual, evidence recorded):** Ubuntu WSL2 on Windows 11; same run on
  `wayland-0`; record WSLg/Mesa d3d12 limitations and input limitations honestly.
- **QEMU:** `qemu-boot-check.sh` only, proving device defaults are unaffected.
- **On device (ROG Ally):** none claimed; no image/kernel change and no new device behavior.
  Device-binary fidelity stays with the emulator profile and Ally deploy.

---

## Risks

| Risk | Mitigation |
|---|---|
| Nested compositor fails to create a GL context under WSLg (Mesa d3d12) or a specific desktop | Spike T4 on WSLg early; test Weston headless/DRM-less; document supported parents and fall back to a Linux desktop; WSLg limitation recorded as parked if unfixable |
| Game invisible / stuck in `GAME_STARTING` (first-frame state machine mismatch) | Mirror init's `SetExpectedGame`/`ClearExpectedGame`/`GameSurfaceReady` flow and ack fields exactly; integration test with a fake game that never commits a frame and one that exits early |
| Control-socket helper cannot run as a normal user (chown root:1000 / peer gid 1000) | Add a parameterized same-uid server-socket helper in `ipc/ipc_server.c`; unit tests for ownership and peer check; init behavior unchanged |
| Input gap (no keyboard forwarding; evdev permissions; WSL2 has no `/dev/input`/uinput) | Controller via host evdev + documented group/ACL; opt-in uinput virtual pad for keyboard with WSL2 caveat (verify, document, park if unavailable); never fake success in shell status |
| Host dependency burden (wlroots 0.20 `/opt/playos-deps`, host Mesa) | Export `/opt/playos-deps` libs into `sdk/session/lib` with `$ORIGIN` rpath; keep Mesa/EGL/Wayland as documented host prerequisites like desktop; document `build-host-deps.sh`; WSL2 setup script |
| Release/dev CI lacks `/opt/playos-deps` and would fail `export-sdk.sh` | Session payload opt-in/gated (`PLAYOS_EXPORT_SESSION` or host-deps detect) with warn+skip; verify bundle export without host deps; optional dedicated CI job |
| Bundle sanitizer/strip/path scan or size budget affected by host session binaries | Run the sanitizer on the payload, verify `$ORIGIN` rpaths, clean-path scan, manifest/inventory/checksums; documented size budget; no host Mesa in the payload |
| Hardcoded paths missed, session writes to `/data` or `/run/playos` | Single path helpers + grep gate (incl. `settings.c:998`, `playos_power.c`, `playos_logging.c`, `trusted_control.c`); run as non-root with those paths absent; unit tests for every call site touched |
| Store/cloud/account screens block or spawn device workers | Session status flag + typed unsupported replies; disable worker spawn in session; shell tests for offline states |
| Regressing device behavior with env overrides or IPC changes | Defaults identical (`/run/playos`, `/data`); init ownership/peer behavior unchanged; no env set on device; QEMU boot check; existing ctests |
| Fixed nested window size / no resize handling surprises users | Set output size via `WLR_WL_OUTPUTS` (`PLAYOS_SESSION_SIZE`); document fixed-size window; resize is future work |
| Scope creep into a native Windows port or sandbox emulation | Decisions 2, 6, 9; WSL2+WSLg only, host glibc session profile only, no sandbox claims |
| Close-out collisions with S134 (`roadmap.md`, `STATUS.md`, `versions.lock`, `playos-tools` docs) | S134 close-out landed 2026-12-31; rebase close-out if needed; code changes are independent |

---

## Result (2026-12-31)

**Implemented.**

- **T1 spec contract** — `src/desktop-session.md` (topology, path-root contract, `playos-session`
  IPC subset, session layout, build profile, launcher, shell behavior, fidelity contract,
  limits), ADR-0027, `sdk-desktop-shim.md` (fourth `session` profile; desktop-only "no
  compositor/overlay" wording), `testing.md` session-smoke layer, `SUMMARY.md`;
  `check-sprints.sh` 150/0, `mdbook build` OK.
- **T2 path roots** — compositor `src/paths.h` used for `XDG_RUNTIME_DIR`, socket chmod,
  `compositor-ready`, diagnostics and `IPC_SOCK_PATH`; shell `src/shell_paths.h` +
  `shell_profile_subdir` for settings/profiles/screenshots/playtime/debug screen/updates/
  gallery/recovery/about and payload-check; `libplayos-trusted` `control_sock_path()`
  (honors test `CONTROL_SOCK_PATH` first); `libplayos` storage/crash-marker/power control
  socket/store data dir/`PLAYOS_DEVICE_PROFILE`. Defaults unchanged. Host tests:
  compositor `paths` (ctest **3/3**), shell `shell_paths` (ctest **31/31**), runtime
  **7/7**, platform-api **12/12**.
- **T3 `playos-session`** — `playos-init/session/{main,handlers}.c` + host-only CMake target;
  `ipc_server.c` same-uid server-socket helper + `SO_PEERCRED` check; `QueryStatus`
  (`session:true`), `ShellReady` listener, `LaunchGame`/`TerminateGame` acks, profiles via
  `profile.c`, time, `Shutdown`/`Reboot` ack, typed `unsupported`/no-op replies, data-tree
  bootstrap, game + overlay lifecycle, lifecycle pipe, `SetExpectedGame`/`ClearExpectedGame`.
  Integration test `tests/host/test_session.py` (init ctest **19/19**) covers status, unsupported
  reply, shell listener, `LaunchGameAck` → `SetExpectedGame` → `GameSurfaceReady` →
  `GameStarted`/`GameExited`, `ClearExpectedGame`, launch env (`PLAYOS_SESSION=1`,
  `PLAYOS_PROFILE_ID`, `PLAYOS_SAVE_PATH`, `PLAYOS_LIFECYCLE_FD`, no `PLAYOS_ACCOUNT_FD`),
  `ListProfiles`, `SetPerfProfile` refusal, `Shutdown` → exit 0.
- **T4 host payload** — `playos-refdistro/scripts/build-host-session.sh` (host libplayos
  evdev, runtime static libs, host LVGL/raylib ES3+GL43 with `PLATFORM_PLAYOS`, compositor,
  shell+assets, overlay, `playos-session`; `$ORIGIN/../lib` rpath and `ldd` closure into
  `sdk/session/lib`; session pkg-config); `export-sdk.sh` opt-in hook (`/opt/playos-deps` or
  `PLAYOS_EXPORT_SESSION=1`). Evidence: full `export-sdk.sh output/ally` with
  `PLAYOS_DEPS_PREFIX=/tmp/no-such-deps` succeeded and skipped the session payload (no
  `sdk/session`; skip message printed); `build-host-session.sh` rebuild → **44M** `sdk/session`
  with `bin/{playos-session,playos-compositor,playos-shell,playos-overlay}`, `ldd` shows no
  `/opt/playos-deps` or missing libs.
- **T5 CLI** — `sdk/scripts/build-session.sh` (CMake + Meson, explicit
  `PLAYOS_INCLUDE_DIR/PLAYOS_LIB/RAYLIB_*`, isolated pkg-config), `build.py` `PROFILES`
  + `unsupported_profile` for Rust/Zig, `session.py` (`playos session`: staging, parent
  display check `no_wayland_display`, `WLR_WL_OUTPUTS`, `session.pid`, JSON payload,
  session-first graceful teardown with SIGTERM/SIGINT handling), `cli.py` `session`,
  `run/test/dev --profile session`, `doctor.py` `session_runtime`/`session_display`.
  `sdk/tests/test_playos_session.py` **9 tests**; full SDK unittest **162/162**. `dev --profile
  session` smoke: builds, starts session+game, clean stop with no leftover processes.
  Keyboard→uinput virtual pad helper **parked** (`/dev/uinput` is root-only here; documented
  with the WSL2 caveat).
- **T6 shell** — `StatusReport` parser (`session`/`overlay`, 1024-byte buffer), `PLAYOS_SESSION=1`
  gate, About (`PlayOS Session` / `desktop session (no sandbox)`), hardware capability rows
  zeroed, System update/install rows `unavailable` with refusal toast, store data dir honors
  `PLAYOS_DATA_DIR`, session screenshot path via `shell_data_dir`. Screenshot evidence from a
  headless-Weston session (`SIGUSR1` capture): profile picker (1280x720), About, Network
  (`Not connected` / `WI-FI OFFLINE`), Store (`No store sources configured`); all run
  exit codes 0.
- **T7 docs/checker/skills** — `docs/session.md`, `sdk.md` (commands/profile matrix/doctor),
  `quickstart.md` (WSL2+WSLg section), `graphics.md`, `troubleshooting.md`;
  `validate-templates.sh`/`smoke.sh` session entries (guarded, park note without payload);
  `check-sdk-docs.sh` **594/0**; `playos-skills` `SKILL.md` + `sdk.md`/`setup.md`,
  `check-repo.sh` **0 failures**.
- **T8 validation & close-out** — headless Weston
  (`weston --backend=headless-backend.so`, 1280x720) end-to-end: `playos session --timeout`
  → `ok:true`, pids, `exit_codes` all 0; compositor log `new output 'WL-1' (1280x720)`,
  `ready, socket=playos-0, backend=wayland`, `trusted: shell client registered`;
  shell `shell ready notification sent (session)`, `entering main loop`; `playos session
  ../playos-samples/sdk-reference --no-build --launch` → `launched:true`, session log
  `GameSurfaceReady from compositor` / `GameStarted` / `GameExited`, game stderr
  `saves at <session>/data/profiles/default/saves/com.playos.sdk-reference`, compositor
  `fps shell=0 game=40`, clean return `GAME_FOREGROUND -> SHELL_FOREGROUND`; no `/data` or
  `/run/playos` paths in logs. `versions.lock` unchanged — no component change reaches the
  OS image.

**Commits:** `playos-compositor` `09e883f`, `playos-runtime` `9fa5641`, `playos-platform-api`
`7841412`, `playos-shell` `29ddaa7`, `playos-init` `9c5fdcd`, `playos-refdistro` `36ee3ad`,
`playos-tools` `b3dd211`, `playos-skills` `9c3c011`, `playos-samples` `770e3d4` (ignore
`build-*/`); this close-out commit in `playos-spec`; STATUS/Pins in `playos-memorymap`.

**Parked / not verified:**

- Real GNOME/KDE Wayland desktop and WSL2/WSLg runs — no Wayland desktop or WSL2 host in the
  validation environment; headless Weston + llvmpipe is the recorded evidence.
- Controller/keyboard interaction and OSK text entry — no readable gamepad in
  `/dev/input`, `/dev/uinput` root-only; keyboard→uinput helper parked. `--no-overlay` OSK
  "unavailable" state not manually exercised (no input device to trigger text entry).
- `export-sdk-bundle.sh` sanitizer/checksums with the session payload.
- Full `validate-templates.sh`/`smoke.sh` matrices (session entries added; only the
  `sdk-reference` session build and the export skip/rebuild were executed here).
- `qemu-boot-check.sh` not rerun (no image/kernel/init boot-path change).
