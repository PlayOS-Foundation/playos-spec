# PlayOS Game Window Contract

> **status:** normative (Sprint 56)
> **audience:** game engines, renderers and reference clients that present through
> `playos-compositor` without raylib
> **cross-references:** [architecture.md](architecture.md) §10, [wayland-protocol.md](wayland-protocol.md),
> [playos-compositor-spec.md](playos-compositor-spec.md), [runtime-ipc.md](runtime-ipc.md),
> [security-model.md](security-model.md), [platform-api.md](platform-api.md),
> [ADR-0020](adr/ADR-0020-renderer-agnostic-sdk.md)

This document is the contract a PlayOS game must follow to present a window through the
existing wlroots compositor while using `libplayos` for platform services. The keyword
**MUST** is normative. Existing raylib clients (`rcore_playos.c`) are a conforming EGL
reference implementation, except that they also bind shell/overlay PlayOS globals that a
game MUST NOT rely on.

## 1. Launch Environment and Sandbox

Games are spawned by `playos-init` from `/data/games/<game-id>/` (current working directory)
as uid/gid 1001 with supplementary groups `audio`, `render`, `input`, `PR_SET_NO_NEW_PRIVS`,
a Landlock default-deny allowlist and a seccomp deny-list. `playos-init` sets:

| Variable | Value / meaning |
|---|---|
| `XDG_RUNTIME_DIR` | `/run/playos` |
| `WAYLAND_DISPLAY` | `playos-0` |
| `PLAYOS_GAME_ID` | Manfiest id (directory name) |
| `PLAYOS_PROFILE_ID` | Active profile id (defaults to `default` if unset) |
| `PLAYOS_INSTALL_PATH` | `/data/games/<game-id>` |
| `PLAYOS_SAVE_PATH` | `/data/profiles/<profile-id>/saves/<game-id>` |
| `PLAYOS_CACHE_PATH` | `/data/profiles/<profile-id>/cache/<game-id>` |
| `PLAYOS_LAUNCH_TOKEN` | One-time launch identity token |
| `PLAYOS_LIFECYCLE_FD` | Read end of the lifecycle pipe (optional outside init) |
| `PLAYOS_METRICS` | `1` on dev images only; enables the optional SDK `playos_perf.h` frame telemetry (no-op otherwise) |

The game MUST use `libplayos` for lifecycle, controller input, storage, logging and audio
mixer operations; it MUST NOT open `/dev/input/*`, `/dev/dri/card*`, `/run/playos/control.sock`
or `/run/playos/compositor.sock`. Reads/writes are limited to the Landlock allowlist (game
directory, saves/cache, `/tmp`, `/dev/shm`, system libraries and the read-only graphics
config files).

## 2. Wayland Connection and Globals

1. Connect with `wl_display_connect(getenv("WAYLAND_DISPLAY"))` (fallback `playos-0`).
2. Bind only standard globals needed for presentation:
   - `wl_compositor` at version ≤ 4 (the compositor advertises v6);
   - `xdg_wm_base` at version 1 (the compositor advertises xdg-shell v3).
3. A game MUST NOT bind `playos_manager_v1`, `playos_shell_v1` or `playos_overlay_v1`.
   `playos_text_v1` is the only non-trusted PlayOS global and is optional (used for OSK
   requests; not required for presentation).
4. A `wl_seat` binding is not required and does not deliver gamepad or keyboard input — the
   compositor seat forwards pointer/touch only and consumes reserved buttons.
5. Fill every member of every Wayland listener struct. In particular implement
   `xdg_wm_base.ping` with `xdg_wm_base_pong`, `xdg_surface.configure` with
   `xdg_surface_ack_configure`, `xdg_toplevel.configure` and `xdg_toplevel.close`, and both
   `wl_registry` callbacks (`global`, `global_remove`). A NULL listener slot aborts the client.

## 3. Surface and First Frame

1. Create `wl_surface` → `xdg_surface` → `xdg_toplevel`; set a title and `app_id` (use the
   game id as a hint), request fullscreen with `xdg_toplevel_set_fullscreen(toplevel, NULL)`,
   and commit the surface **without a buffer** to request the initial configure.
2. Wait for the compositor configure event(s). On the initial commit the compositor calls
   `wlr_xdg_toplevel_set_size(output_width, output_height)`; the width/height may be `0×0`
   before an output is configured, so keep a sensible fallback. Do not hardcode display
   pixels. Acknowledge the `xdg_surface.configure` serial and use the configured size for
   your EGL window/swapchain/viewport.
3. Commit the first valid frame promptly after configure. The compositor's first-frame rule
   marks the game surface ready (`GameSurfaceReady`) and transitions the foreground state
   from `GAME_STARTING` to `GAME_FOREGROUND` only on the first committed non-null buffer.
   The initial commit is not counted in frame-rate accounting.
4. On later `xdg_toplevel.configure` events resize the native window/swapchain; on
   `xdg_toplevel.close` exit cleanly. No client-side decorations or user resize are used.
5. **Role classification:** the compositor assigns the game role to an unclaimed toplevel
   while the foreground state is `GAME_STARTING` or later (`GAME_FOREGROUND`,
   `PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND`, `TERMINATING_GAME`). It does not currently
   inspect `app_id`, title or `PLAYOS_LAUNCH_TOKEN`; a surface created outside an expected
   launch stays unclassified and does not trigger first-frame/foreground. Always launch
   through the manifest/init path for testing. (Launch-token enforcement is a documented
   follow-up in `playos-compositor-spec.md` / `runtime-ipc.md`.)

## 4. Frame Pacing and Presentation

- Use the compositor-provided output size; EGL clients use `eglSwapInterval(0)` and let the
  compositor present at output vsync, pumping Wayland events non-blockingly
  (`wl_display_dispatch_pending` + `wl_display_flush`) in the frame loop. Do not call
  blocking `wl_display_roundtrip` in the render loop.
- Vulkan clients create their swapchain from the Wayland surface, negotiate a supported
  format/colorspace and present mode (FIFO or MAILBOX preferred), handle
  `VK_ERROR_OUT_OF_DATE_KHR` / `VK_SUBOPTIMAL_KHR` by recreating the swapchain after
  configure, and destroy/recreate swapchain resources on resize and exit.
- Target 60 fps at the configured size; avoid busy-spinning without sleeping/polling.
- `libwayland` and EGL/Vulkan errors are fatal for the client; log them to stderr/`libplayos`
  logging and exit non-zero so the launch reads as a failure.

## 5. Lifecycle Events

Lifecycle events arrive as single bytes on `PLAYOS_LIFECYCLE_FD` and are read with the
non-blocking `playos_lifecycle_poll(&event)` (`1` event, `0` none, `-1` absent/error;
`playos_lifecycle_fd()` exposes the fd for polling). Events are idempotent and may repeat:

- **`FOREGROUND`** — init sends an initial `FOREGROUND` at spawn (before the first frame) and
  another when the compositor enters `GAME_FOREGROUND`. Resume/keep rendering.
- **`BACKGROUND`** — sent when the overlay takes foreground. Stop drawing/audio and expect
  init to send `SIGSTOP` after `PLAYOS_GAME_PAUSE_TIMEOUT_MS` (~500 ms); the process may be
  stopped even if it pauses cooperatively. Do not depend on running while backgrounded.
- **`RESUME`** — system resumed from suspend; restore state.
- **`SUSPEND`** — persist state and quiesce within 500 ms.
- **`TERMINATE`** — ordered shutdown; release rendering/Wayland resources and exit `0`
  within 2 s. init writes `TERMINATE` and immediately sends `SIGTERM`, so install a
  `SIGTERM`/`SIGINT` handler that requests clean shutdown and exits `0` (do not rely only on
  polling the lifecycle pipe).
- A missing lifecycle fd (manual/desktop run) returns `-1`; treat the game as foreground-only
  and do not busy-poll. Pipe EOF yields no synthesized event; treat a dying lifecycle pipe
  as shutdown when running under init.

## 6. Input

Use only `libplayos`:

- `playos_input_controller_connected()` and `playos_input_get_controller_state(&state)` each
  frame; button bits use `PLAYOS_BUTTON_*`, axes use `PLAYOS_AXIS_*`.
- `PLAYOS_BUTTON_SYSTEM`, `PLAYOS_BUTTON_QUICK_MENU` and `PLAYOS_BUTTON_POWER` are reserved
  and never delivered; the compositor also consumes reserved keycodes at the seat.
- Do not open raw evdev nodes; handle controller disconnect/reconnect without crashing.

## 7. Audio, Storage and Logging

- **Audio:** ALSA only (no PulseAudio/PipeWire); the foreground game is the sole PCM owner.
  Stop/silence playback on `BACKGROUND`/`SUSPEND` and resume on `FOREGROUND`/`RESUME`.
- **Storage:** use `playos_storage_*` helpers (paths come from `PLAYOS_SAVE_PATH` /
  `PLAYOS_CACHE_PATH` or their profile-aware defaults); never write outside allowed paths.
- **Logging:** use `playos_log`/`PLAYOS_LOG_*` or stderr; init captures stdout/stderr to
  `/data/log/game-<id>-stderr.log`. Do not talk to control/compositor sockets. On dev images a
  game may also emit `PERF {json}` frame records (via the optional SDK `playos_perf.h` helper)
  as specified in [performance-metrics.md](performance-metrics.md); production images neither
  set `PLAYOS_METRICS` nor expect these lines.

## 8. Exit and Crash

- On normal exit or `TERMINATE`, destroy swapchain/EGL context/surface, Wayland globals,
  listeners and registry in reverse order, close the display, and return `0` (exit within
  2 s of `TERMINATE`). A clean exit makes the shell visible again.
- A non-zero exit or fatal signal is treated as a crash: the Wayland connection closes, the
  compositor destroys the game surface/tree and resets the foreground state to
  `SHELL_FOREGROUND`; the shell reports the crash.
- Do not rely on staying mapped/foreground after `TERMINATE`, crash, or compositor restart.

## 9. Reference Implementations

- `playos-samples/gl-wsi-demo/` — EGL + Wayland xdg-shell client: GLES 3.2 default and
  desktop GL 4.6 core build mode (`PLAYOS_GL_API=gl46`).
- `playos-samples/vulkan-wsi-demo/` — Vulkan 1.3 + `VK_KHR_wayland_surface` client with
  committed SPIR-V shaders.
- `playos-shell/external/raylib/src/platforms/rcore_playos.c` — existing worked EGL/GLES3
  client; ignore its binding of shell/overlay PlayOS globals for game use.
