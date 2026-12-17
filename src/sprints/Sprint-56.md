# Sprint 56 — PlayOS Game Window Contract and Reference GL/Vulkan Clients

**Goal:** Define the normative PlayOS game-window/Wayland contract that every renderer must
follow and prove it with non-raylib reference clients built only on `libplayos` + system
graphics libraries: an EGL/GLES 3.2 client, an EGL/desktop OpenGL 4.6 client, and a Vulkan
1.3 Wayland-surface client, all launching, rendering, handling input/lifecycle and exiting
cleanly on the ROG Ally.

**Primary outcome:** `src/game-window-contract.md` is published and the two new reference
sample projects (`gl-wsi-demo`: GLES3 default + GL46 build mode, and `vulkan-wsi-demo`:
Vulkan 1.3) run fullscreen on the Ally through the existing compositor without raylib, with
SYSTEM background/resume, controller input via `libplayos`, 1080p rendering and clean exit
verified under the sandbox; existing raylib samples and QEMU/emulator builds are unaffected.

**Status:** ✅ Done (2026-12-17) — contract published, samples built/packaged and verified on the Ally under the sandbox.

**Sequencing:** Implements decision 2 of [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md);
depends on [Sprint 55](Sprint-55.md) (**complete 2026-12-17**: GLVND/EGL/GL 4.6, Vulkan loader
1.4.317 + RADV, headers/pkg-config in staging, Landlock RO paths for `/usr/share/glvnd` and
`/usr/share/vulkan/icd.d`). Consumed by [Sprint 57](Sprint-57.md) (SDK core proofs) and
[Sprint 59](Sprint-59.md) (templates/tooling). Touches `playos-spec`, `playos-samples`,
`playos-refdistro` (sample packaging) and only touches `playos-compositor` if a raw client
exposes a real contract bug.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-spec playos-samples playos-refdistro playos-compositor; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md),
[architecture.md](../architecture.md) §10, [wayland-protocol.md](../wayland-protocol.md),
[playos-compositor-spec.md](../playos-compositor-spec.md) §Surface Policy/Lifecycle,
[runtime-ipc.md](../runtime-ipc.md) §6–7, `playos-shell/external/raylib/src/platforms/rcore_playos.c`,
`playos-compositor/src/{compositor.c,state_machine.c,compositor_ipc.c}`,
`playos-platform-api/include/playos/playos_{lifecycle,input,storage,logging}.h`,
`playos-samples/cel-shading/{CMakeLists.txt,manifest.json}`,
`playos-refdistro/br2-external/package/playos-samples/playos-samples.mk`, and
`playos-init/src/supervisor.c` game launch environment/background/terminate paths.

### State of the world (condensed — still authoritative)

- **Sprint 55 is shipped.** Ally dev/production now provide EGL 1.5 + GLVND
  (`libEGL.so.1`/`libGLESv2.so.2`/`libGL.so.1`, Mesa `libEGL_mesa.so.0`/`libGLX_mesa.so.0`,
  `/usr/share/glvnd/egl_vendor.d/50_mesa.json`), desktop GL 4.6 through EGL, and Vulkan
  1.4.317 loader + RADV (`/usr/share/vulkan/icd.d/radeon_icd..json`). Staging has headers and
  pkg-config files: `egl`, `glesv2`, `gl`, `vulkan`, `wayland-client`, `wayland-egl`
  (`output/ally/host/x86_64-buildroot-linux-musl/sysroot/usr/lib/pkgconfig`). Game Landlock
  allows `/usr/share/vulkan/icd.d` and `/usr/share/glvnd` read-only.
- **Wayland/xdg-shell tooling exists.** `output/ally/host/bin/wayland-scanner` and
  `staging/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml` are present; the
  raylib wrapper generates xdg-shell client bindings with `client-header` + `private-code`.
- **Compositor facts (current code):** exposes `wl_compositor` v6 and `wl_xdg_shell` v3;
  `handle_new_xdg_toplevel()` adds every xdg toplevel to the scene and sets its role from
  `compositor_role_for_client()`: shell/overlay clients by trusted registration, otherwise
  the surface is classified as **game** whenever the foreground state is `GAME_STARTING`,
  `GAME_FOREGROUND`, `PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND` or `TERMINATING_GAME`.
  Role classification does **not** inspect `app_id`, `title`, or `PLAYOS_LAUNCH_TOKEN` today.
  `playos-compositor-spec.md` and `runtime-ipc.md` claim launch-token matching; that claim is
  currently stale and S56-T1 must reconcile the docs with the actual behaviour rather than
  claim enforcement the code does not do.
- On the initial commit the compositor calls `wlr_xdg_toplevel_set_size(output_width,
  output_height)` (or `0x0` when no output is configured yet). After a client acknowledges
  configure and commits a non-null buffer, `handle_toplevel_commit()` calls
  `playos_state_game_surface_ready()` → compositor transitions to `GAME_FOREGROUND` and sends
  `GameSurfaceReady` to init. Frame counters exclude the initial commit.
- The compositor's seat sets pointer/touch capabilities only; keyboard forwarding is off and
  reserved SYSTEM/QUICK_MENU are consumed at the seat. Game input is therefore exclusively
  through `libplayos` evdev (`playos_input_get_controller_state()`,
  `playos_input_controller_connected()`); raw evdev is forbidden in samples. `playos_text_v1`
  is a non-trusted global for OSK requests (the raylib backend binds it for the shell/games;
  raw samples do not need it).
- **Lifecycle facts (init + libplayos):** init sets `PLAYOS_GAME_ID`, `PLAYOS_PROFILE_ID`,
  `PLAYOS_INSTALL_PATH`, `PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH`, `PLAYOS_LAUNCH_TOKEN`, and
  `PLAYOS_LIFECYCLE_FD`; `XDG_RUNTIME_DIR=/run/playos`, `WAYLAND_DISPLAY=playos-0`; cwd is
  `/data/games/<id>`. init writes an initial `FOREGROUND` byte at spawn (before the first
  frame) and another `FOREGROUND` when the compositor enters `GAME_FOREGROUND`. In
  `PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND` init writes `BACKGROUND` and unconditionally
  sends `SIGSTOP` after ~500 ms (`PLAYOS_GAME_PAUSE_TIMEOUT_MS`); on foreground it sends
  `SIGCONT` then `FOREGROUND`. `terminate_game()` writes `TERMINATE` and sends `SIGTERM`.
  `playos_lifecycle_poll()` returns 1/0/-1, sets the fd non-blocking, and returns 0 on pipe
  EOF (it does not synthesize a `TERMINATE` on EOF); it returns -1 when the env var is absent.
  `playos_display_get_info()` is still a stub returning -1; use the Wayland configure size.
- **Manifest/shell rules:** the shell library requires `id`, `name`, `version`, `executable`,
  `architecture`, `api_version`; `id` must equal the directory name, `architecture` is
  `x86_64`, and the executable must exist relative to the game dir. The shell loads icons from
  the hardcoded path `<game>/assets/icon.png` (the `icon` manifest field is metadata only).
  `playos-init` validates `api_version`/`executable` and warns on missing/invalid signatures.
  Shipped samples live under `/usr/share/playos/games/<id>/` and are seeded recursively to
  `/data/games/<id>/` on first boot.
- `playos-samples` contains 16 shipped raylib samples + `galaga-psp` (local-only); every
  shipped sample has `src/main.c`, `CMakeLists.txt`, `manifest.json`, `assets/icon.png`, and
  optional `resources/`. `playos-samples.mk` compiles each sample directly with `$(TARGET_CC)`
  (no CMake) and links `-lraylib -lplayos -lm`; it is enabled in the Ally dev/prod, QEMU and
  emulator defconfigs, but **only Ally dev/prod enable `LIBGLVND`/`VULKAN_LOADER`**.
- `rcore_playos.c` is the existing reference for a fullscreen xdg_toplevel + wl_egl_window +
  EGL ES3 client (`wl_compositor` v4, `xdg_wm_base` v1, `xdg_toplevel_set_fullscreen(NULL)`,
  `eglSwapInterval(0)`, non-blocking `wl_display_dispatch_pending`/`wl_display_flush` each
  frame, configure-driven resize). It binds PlayOS trusted/overlay globals for the
  shell/overlay use case; raw game samples must bind only standard globals.

### Gotchas that will cost hours

- **Do not bind trusted PlayOS protocols from a game sample.** A raw sample binds only
  `wl_compositor` (≤ v4) and `xdg_wm_base` (≤ v1); never `playos_manager_v1`,
  `playos_shell_v1`, or `playos_overlay_v1`. Do not rely on `app_id`/title/launch token for
  compositor role: role is assigned by launch state, so launch only through the manifest
  path; a manually created surface outside `GAME_STARTING` stays unclassified.
- **Fill every Wayland listener slot.** Implement `xdg_wm_base` `ping` → `xdg_wm_base_pong`
  (raylib historically omitted this because the compositor does not ping in normal runs, but
  raw clients must be protocol-complete), `xdg_surface.configure` (ack after receiving the
  configure), `xdg_toplevel.configure` (record width/height, resize native window/swapchain),
  and `xdg_toplevel.close` (clean exit). Missing slots abort libwayland clients.
- **Two-step map is required.** Commit the `wl_surface` with no buffer to request configure,
  wait for `xdg_surface.configure` while you already ack the serial, then create/commit the
  first real frame. The compositor sends the fullscreen output size in the initial
  `xdg_toplevel.configure`; `0x0` is possible before output creation (fall back to a sensible
  default, never hardcode 1920×1080). The first committed non-null buffer triggers
  `GameSurfaceReady`; commit a frame promptly so the compositor is not stuck in
  `GAME_STARTING`.
- **Lifecycle has duplicate FOREGROUND and unconditional SIGSTOP.** Expect `FOREGROUND` at
  spawn and again at `GAME_FOREGROUND`; treat duplicates idempotently. After `BACKGROUND`,
  init will `SIGSTOP` the game ~500 ms later regardless of whether it paused, and later
  `SIGCONT` + `FOREGROUND`. Do not allocate/account on wall-clock across background/suspend;
  save on `SUSPEND`/`TERMINATE`; `TERMINATE` must exit 0 within ~2 s (`SIGTERM` follows).
  Handle missing `PLAYOS_LIFECYCLE_FD` (manual runs) without blocking or crashing.
- **Input comes only from `libplayos`.** The compositor seat does not forward a keyboard or
  gamepad snapshot; `playos_input_get_controller_state()` is the sole game input source and
  masks reserved buttons. Do not open `/dev/input/*` in the samples.
- **Use the Wayland configure size.** `playos_display_get_info()` is a stub (`-1`); render at
  the configure-provided output size, update on subsequent configure, and keep all layout
  derived from it. On the Ally the output is 1920×1080; QEMU/headless may be different.
- **EGL desktop GL is not GLX.** For GLES3 bind `EGL_OPENGL_ES_API`, choose a config with
  `EGL_OPENGL_ES3_BIT`, create a context with client version 3; for GL46 bind
  `EGL_OPENGL_API`, choose `EGL_OPENGL_BIT`, and create a 4.6 core context with
  `EGL_CONTEXT_MAJOR_VERSION=4`, `EGL_CONTEXT_MINOR_VERSION=6`,
  `EGL_CONTEXT_OPENGL_PROFILE_MASK=EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT`. Use
  `eglGetDisplay((EGLNativeDisplayType)wl_display)` + `wl_egl_window_create`, then
  `eglSwapInterval(0)` like raylib. Link the GL46 build against GLVND `-lGL` (headers
  `/usr/include/GL`); do not link `-lGLX` or require X11.
- **Vulkan swapchain on the compositor.** Create the `wl_surface`/xdg_toplevel first, then
  `vkCreateWaylandSurfaceKHR` with instance extensions `VK_KHR_surface` +
  `VK_KHR_wayland_surface`; require a device with API ≥ 1.3, a graphics+present queue, and
  `VK_KHR_swapchain`. Negotiate format from `vkGetPhysicalDeviceSurfaceFormatsKHR` (prefer
  `VK_FORMAT_B8G8R8A8_UNORM`/`_SRGB`, fall back to listed format), pick present mode from
  `vkGetPhysicalDeviceSurfacePresentModesKHR` (FIFO or MAILBOX), and handle
  `VK_ERROR_OUT_OF_DATE_KHR`/`VK_SUBOPTIMAL_KHR` on acquire/present by recreating the
  swapchain after configure. Do not present before the Wayland configure/first-frame setup.
- **SPIR-V is built on the host, not on the target.** Commit `shaders/*.vert` / `*.frag` and
  their generated `.spv`; load the `.spv` from `resources/` (cwd is the game dir). Document
  the generator command (glslangValidator/glslc) in the sample README; never add a shader
  compiler to the target rootfs.
- **QEMU/emulator do not have GLVND/Vulkan.** `playos-samples` is enabled in QEMU and
  emulator defconfigs without `LIBGLVND`/`VULKAN_LOADER`; guard the two new sample build and
  install rules on `ifeq ($(BR2_PACKAGE_LIBGLVND),y)` / `ifeq
  ($(BR2_PACKAGE_VULKAN_LOADER),y)` (and declare conditional dependencies) so those targets
  keep building their existing samples unchanged.
- **`playos-samples.mk` builds directly, not via CMake.** Generate xdg-shell client bindings
  with `$(HOST_DIR)/bin/wayland-scanner client-header|private-code
  $(STAGING_DIR)/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml` into the
  package build dir, compile the generated `.c` with the sample, and keep `CMakeLists.txt`
  working for SDK/dev builds using the same generated protocol approach. Add the sample's
  `assets/icon.png` and `resources/` to install rules; the shell ignores the manifest `icon`
  field and looks for `assets/icon.png`.
- **Sandbox launch path.** Launch samples by installing `manifest.json` + binary under
  `/data/games/<id>/` and launching through shell/init (or `playos-dev games launch`); files
  must be world-readable/executable (`chmod 755` binary, `chmod a+rX` tree). Root SSH runs do
  not exercise uid 1001/Landlock/seccomp.
- **Logging/cleanup.** Use `PLAYOS_LOG_*` or stderr; init redirects to
  `/data/log/game-<id>-stderr.log`. Destroy swapchain/EGL context/surface/listeners in order
  on both normal exit and `TERMINATE`; a crashed client closes its connection and the
  compositor must return to shell state.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 56 — PlayOS Game Window Contract and Reference GL/Vulkan Clients.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-56.md — the complete,
agent-ready spec. Also read ADR-0020, architecture.md §10, wayland-protocol.md,
playos-compositor-spec.md and runtime-ipc.md §6–7, rcore_playos.c, playos-compositor/src/
{compositor.c,state_machine.c}, libplayos headers, an existing sample + manifest, and
playos-refdistro/br2-external/package/playos-samples/playos-samples.mk.

WORK ISOLATED: write the contract in playos-spec, add two sample projects in playos-samples,
add conditional build/install rules in playos-refdistro. Touch playos-compositor only if a
raw client exposes a real contract bug. Do not add rendering APIs to playos-platform-api or
change playos-shell. Close-out task S56-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: src/game-window-contract.md published and linked (including reconciliation of the
launch-token claims in compositor-spec/runtime-ipc); playos-samples/gl-wsi-demo (GLES3 default
+ PLAYOS_GL_API=gl46 desktop GL 4.6 core mode) and playos-samples/vulkan-wsi-demo (Vulkan 1.3
Wayland surface, committed SPIR-V) build for device musl without raylib, package into Ally
images only when their graphics libraries are enabled, launch fullscreen under the sandbox on
the Ally, render 1080p, print WINDOW API/version lines, accept libplayos controller input,
honor SYSTEM background/resume and clean exit, with screenshots/logs captured; existing
raylib samples and QEMU/emulator builds unchanged.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-samples status -sb && git -C
playos-samples log --oneline -3; read rcore_playos.c window/EGL code and an existing sample +
manifest before writing samples. Commit per repo/task. Verify with Buildroot cross builds,
readelf no-libraylib checks, and device manifest launch (sandbox) before finishing.
```

---

## Decisions locked

1. **One normative contract document.** Add `playos-spec/src/game-window-contract.md` linked
   from `SUMMARY.md`, `architecture.md` §10 and `wayland-protocol.md`. Cover: launch
   environment (all `PLAYOS_*` vars, cwd, sandbox, uid 1001), allowed Wayland globals and
   versions, surface/configure/first-frame sequence, role classification (launch-state based;
   no app_id/token reliance), lifecycle sequence including duplicate `FOREGROUND` and the
   ~500 ms `SIGSTOP` after `BACKGROUND`, input via `libplayos`, ALSA audio discipline,
   storage/logging rules, frame pacing, clean exit and crash expectations. Reconcile
   `playos-compositor-spec.md` and `runtime-ipc.md` so they no longer claim
   `PLAYOS_LAUNCH_TOKEN` matching that the compositor does not enforce (note it as a
   known gap/follow-up; do not add enforcement in this sprint). `rcore_playos.c` is the
   conforming EGL reference (noting it binds shell-only PlayOS globals that games must skip).
2. **Games use generic Wayland, not a new game protocol.** No new trusted protocol or
   compositor API for games. Raw samples bind `wl_compositor` (version ≤ 4) + `xdg_wm_base`
   (version 1) only, plus Wayland's `wl_surface`/xdg objects; no `wl_seat` required, no
   `playos_manager_v1`/`playos_shell_v1`/`playos_overlay_v1`. `playos_text_v1` is optional
   and unused by these visual samples. Trusted PlayOS interfaces remain restricted.
3. **Reference clients use only `libplayos` + system graphics libraries.** No raylib linkage
   in `gl-wsi-demo` or `vulkan-wsi-demo`. Both use `libplayos` for input, lifecycle, storage
   and logging; no raw evdev, no direct IPC/DRM, no `/run/playos` socket access. Shaders and
   icons are original/minimal and license-clean.
4. **`gl-wsi-demo` covers two API modes from one source tree.** CMake option
   `PLAYOS_GL_API` accepts `gles3` (default) and `gl46`. Default `gles3` builds a GLES 3.x
   client (EGL_OPENGL_ES_API + ES3 context) installed/shipped as
   `com.playos.sample-gl-wsi` (`bin/game`). `gl46` builds a desktop GL 4.6 core client
   (EGL_OPENGL_API, 4.6 core context, `-lGL` via GLVND) for device verification as a
   temporary manifest (not installed in the shipped library seed). Both render an animated
   shader/textured quad, log `WINDOW: API=<GLES3|GL46> VERSION=<GL_VERSION> RENDERER=<GL_RENDERER>`,
   and use configure-driven fullscreen dimensions.
5. **`vulkan-wsi-demo` targets Vulkan 1.3 + `VK_KHR_wayland_surface`.** Instance requires
   `VK_KHR_surface` + `VK_KHR_wayland_surface`; device requires API ≥ 1.3, graphics+present
   queue and `VK_KHR_swapchain`; negotiate format/present mode from the Wayland surface and
   handle swapchain recreation/out-of-date. Render a rotating triangle/quad from committed
   SPIR-V (`shaders/*.vert|frag` source + generated `.spv` in `resources/`), print
   `WINDOW: API=VULKAN VERSION=<device apiVersion> RENDERER=<deviceName>`, installed as
   `com.playos.sample-vulkan-wsi` (`bin/game`).
6. **Sample manifests and icons follow existing rules.** IDs:
   `com.playos.sample-gl-wsi` and `com.playos.sample-vulkan-wsi`. Manifests include
   `id`, `name`, `version`, `executable: "bin/game"`, `api_version: 1`,
   `graphics: "gles3"` (GL sample) / `"vulkan"` (Vulkan sample), `architecture: "x86_64"`,
   `controllers: true`, `network: false`, `description`, `icon: "assets/icon.png"`; ship an
   original `assets/icon.png` (the shell loads this exact path). Sample ids equal the
   installed directory names; the temporary GL46 verification game uses a separate id (e.g.
   `com.playos.test.glwsi-gl46`).
7. **Build/package rules are conditional and generated.** Add conditional build/install
   rules in `playos-samples.mk`:
   - `gl-wsi-demo` only when `BR2_PACKAGE_LIBGLVND=y`; link `-lplayos -lEGL -lGLESv2
     -lwayland-client -lwayland-egl -lm` (GLES3) and build the GL46 variant for testing with
     `-lGL` instead of `-lGLESv2`;
   - `vulkan-wsi-demo` only when `BR2_PACKAGE_VULKAN_LOADER=y`; link `-lplayos -lvulkan
     -lwayland-client -lm`;
   - declare matching conditional dependencies (`libglvnd`, `vulkan-loader`, plus
     `wayland-protocols`/`wayland` as needed) so QEMU/emulator targets without those symbols
     keep building the existing samples unchanged;
   - generate `xdg-shell-client-protocol.h` + `xdg-shell-protocol.c` with
     `$(HOST_DIR)/bin/wayland-scanner` from the staging xdg-shell XML into `$(@D)` for each
     sample, compile it alongside `src/main.c`, and install binary/manifest/icon/resources
     under `/usr/share/playos/games/<id>/`.
   `CMakeLists.txt` for both samples must build the same sources for device/SDK use
   (find libplayos/system libs and generate xdg-shell bindings the same way); raw WSI
   samples target the device/emulator profile (no desktop window backend).
8. **No platform ABI, shell, or workflow changes.** `playos-platform-api` headers/symbols stay
   untouched (`playos_display_get_info` remains a stub; use configure size). `playos-shell`
   and existing raylib samples are regression-only. `playos-samples/AGENTS.md` is updated with
   the two new samples and their device/emulator-only profile note.
9. **Verification is sandboxed and visual.** Acceptance requires manifest launch as uid 1001
   (Landlock + seccomp), logs with `WINDOW:` API/version/renderer lines and `eglInitialize`/
   `Vulkan` success, screenshots, SYSTEM background + resume (and `TERMINATE` clean exit),
   controller input observed, existing raylib sample regression, and unchanged QEMU/emulator
   build/logic. Root SSH runs are diagnostic only.

---

## Design

### Window contract outline (`game-window-contract.md`)

- **Environment:** `XDG_RUNTIME_DIR=/run/playos`, `WAYLAND_DISPLAY=playos-0`,
  `PLAYOS_GAME_ID`, `PLAYOS_PROFILE_ID`, `PLAYOS_INSTALL_PATH`, `PLAYOS_SAVE_PATH`,
  `PLAYOS_CACHE_PATH`, `PLAYOS_LAUNCH_TOKEN`, and `PLAYOS_LIFECYCLE_FD` (optional when run
  outside init); cwd = `/data/games/<id>`; uid/gid 1001 with Landlock+seccomp.
- **Wayland connection:** connect `WAYLAND_DISPLAY`; bind `wl_compositor` ≤ v4 and
  `xdg_wm_base` v1; handle `xdg_wm_base.ping` with `pong`; do not bind trusted PlayOS globals
  or require `wl_seat`. Wayland errors are fatal for the client.
- **Surface:** create `wl_surface` → `xdg_surface` → `xdg_toplevel`; set title (and app_id to
  game id as a hint; compositor does not use it for role), request fullscreen; commit with no
  buffer to receive configure; wait for `xdg_surface.configure` + `xdg_toplevel.configure`;
  ack the serial; use configure width/height (>0; otherwise fallback default) and update on
  later configure; `xdg_toplevel.close` means clean exit. No decorations or user resize. Role
  is derived by the compositor from `GAME_STARTING`+ launch state; surfaces created before a
  launch are unclassified and do not trigger first-frame/foreground.
- **Presentation:** commit the first valid frame promptly after configure (compositor
  `GameSurfaceReady` + `GAME_FOREGROUND` happen on first non-null buffer). EGL clients use
  `eglSwapInterval(0)` and non-blocking Wayland pumping (no `wl_display_roundtrip` in the
  render loop); Vulkan clients present with swapchain and handle configure/resize. Target
  60 fps at the configure size; no busy-spin without sleeping/polling.
- **Lifecycle:** use `playos_lifecycle_poll()` each frame (non-blocking) and treat events
  idempotently: initial `FOREGROUND` at spawn + another at `GAME_FOREGROUND`; `BACKGROUND`
  (pause rendering/audio; expect `SIGSTOP` after ~500 ms and later `SIGCONT` + `FOREGROUND`);
  `SUSPEND` save/stop within 500 ms; `RESUME` restore; `TERMINATE` (also `SIGTERM`) release
  GL/Vulkan and Wayland resources and exit 0 within 2 s. Missing lifecycle fd (`poll` returns
  -1) is treated as foreground-only fail-safe, not an error.
- **Input:** `playos_input_controller_connected()` / `playos_input_get_controller_state()`
  only; reserved SYSTEM/QUICK_MENU/POWER never delivered; no raw evdev; handle disconnect.
- **Audio:** ALSA-only (single foreground PCM owner), silence/stop on background/suspend; no
  PulseAudio/PipeWire. Visual samples do not require audio output.
- **Storage/logging:** use `libplayos` storage paths/atomic writes and logging (`PLAYOS_LOG_*`);
  no writes outside allowed paths; no `/run/playos/control.sock` or `compositor.sock`; no raw
  DRM/KMS.
- **Exit/crash:** destroy Vulkan/EGL/context/surface/listeners/registry in reverse order and
  close Wayland; clean exit code 0 returns shell; abnormal exit/signal is a crash and closes
  the Wayland connection (compositor cleans the game surface and resets foreground state).

### Samples

- `playos-samples/gl-wsi-demo/` — `src/main.c` (C99, one global state struct, Wayland +
  xdg-shell + EGL setup, GLES3/GL46 compile switch, shader compile/error logging, animated
  quad, configure resize, lifecycle/input/storage/logging), `CMakeLists.txt` option
  `PLAYOS_GL_API` (`gles3` default, `gl46`), `manifest.json`, `assets/icon.png`,
  `resources/*.vs/*.fs` original GLSL, `README.md` (API surface + build commands).
- `playos-samples/vulkan-wsi-demo/` — `src/main.c` (C99, Wayland/xdg-shell surface,
  instance/device/queue/swapchain, render pass/pipeline/frames-in-flight, SPIR-V load,
  format/present negotiation, configure resize/out-of-date recreation, lifecycle/input/
  storage/logging), `shaders/*.vert/*.frag` + committed `.spv` (documented host generator),
  `CMakeLists.txt`, `manifest.json`, `assets/icon.png`, `README.md`.
- Both print a stable startup line
  `WINDOW: API=<GLES3|GL46|VULKAN> VERSION=<version> RENDERER=<renderer>` to stderr/stdout,
  visually react to controller input (e.g. A toggles color, B exits cleanly), pause on
  `BACKGROUND`, and exit 0 on `TERMINATE`/B.
- Runtime resources resolve relative to cwd (`resources/...`), matching seeded game dirs.

### Build integration (repository-specific)

- `playos-samples.mk`:
  - add `wayland-protocols` (and conditionally `libglvnd`, `vulkan-loader`) to
    `PLAYOS_SAMPLES_DEPENDENCIES`; keep `playos-platform-api`/`playos-raylib`;
  - generate xdg-shell bindings once into `$(@D)/gen/` (or per sample):
    `$(HOST_DIR)/bin/wayland-scanner client-header $(STAGING_DIR)/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml ...`
    and `private-code ...`; compile generated `.c` with `-I$(@D)/gen`;
  - build `gl-wsi-demo/bin/game` with `$(TARGET_CC) $(TARGET_CFLAGS) -std=c99 ... -lplayos
    -lEGL -lGLESv2 -lwayland-client -lwayland-egl -lm` under `ifeq
    ($(BR2_PACKAGE_LIBGLVND),y)`;
  - build `vulkan-wsi-demo/bin/game` with `-lplayos -lvulkan -lwayland-client -lm` under
    `ifeq ($(BR2_PACKAGE_VULKAN_LOADER),y)`;
  - install each built sample's `bin/game`, `manifest.json`, `assets/icon.png`, and
    `resources/` (SPIR-V/GLSL) into `/usr/share/playos/games/com.playos.sample-gl-wsi` and
    `/usr/share/playos/games/com.playos.sample-vulkan-wsi`; QEMU/emulator configs skip both.
- CMakeLists mirror the same compile/link inputs for device/SDK builds; desktop profile is
  not claimed for raw WSI samples (documented in their READMEs).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | New `src/game-window-contract.md`; update `SUMMARY.md`, `architecture.md` §10, `wayland-protocol.md`; reconcile launch-token wording in `playos-compositor-spec.md`/`runtime-ipc.md`; this sprint; Result at close-out |
| `playos-samples` | Add `gl-wsi-demo` (GLES3 + GL46 option) and `vulkan-wsi-demo` (Vulkan 1.3, shaders + committed SPIR-V) with manifests, `assets/icon.png`, READMEs, CMakeLists; no raylib linkage; existing samples untouched; update `AGENTS.md` |
| `playos-refdistro` | Add conditional build/install rules and dependencies for both samples in `playos-samples.mk`; generate xdg-shell bindings with host `wayland-scanner`; verify Ally dev/prod images include both samples and QEMU/emulator builds still build existing samples; update package comments/Config.in if needed |
| `playos-compositor` | Only if a raw client exposes a real contract bug (configure/first-frame/ping/foreground/resize); otherwise unchanged. Launch-token enforcement gap is documented, not implemented here |
| `playos-memorymap` | Close-out note/gotcha for raw WSI clients, sample packaging and lifecycle behavior |

No changes to `playos-platform-api`, `playos-shell`, `playos-init`, `playos-runtime` or
`playos-tools` (unless a contract bug forces a documented fix).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S56-T1 | Write `game-window-contract.md` (normative rules from Decisions/Design, including actual launch-state role classification, configure/first-frame, lifecycle/SIGSTOP, input, audio, storage/logging, exit/crash) and link from `SUMMARY.md`/architecture §10/wayland-protocol; reconcile launch-token claims in `playos-compositor-spec.md`/`runtime-ipc.md`; review against `rcore_playos.c` and compositor code | `playos-spec` | not started |
| S56-T2 | Implement `gl-wsi-demo`: Wayland + xdg-shell + EGL GLES3 client and `PLAYOS_GL_API=gl46` desktop GL 4.6 core mode, configure resize/first frame, shaders/resources, lifecycle/input/storage/logging via libplayos, CMake, manifest, icon, README | `playos-samples` | not started |
| S56-T3 | Implement `vulkan-wsi-demo`: Wayland + xdg-shell surface, Vulkan 1.3 instance/device/queue/swapchain/pipeline, format/present negotiation and resize handling, committed SPIR-V + shader sources, lifecycle/input via libplayos, CMake, manifest, icon, README; update `playos-samples/AGENTS.md` | `playos-samples` | not started |
| S56-T4 | Add conditional build/install rules/dependencies + xdg-shell generation for both samples in `playos-samples.mk`; verify Ally dev/prod (and QEMU/emulator unchanged existing sample builds), manifests/seeding, and `readelf -d` no-libraylib checks | `playos-refdistro` | not started |
| S56-T5 | Device verification on Ally: deploy GLES3/Vulkan samples and temporary GL46 manifest build via shell/init (uid 1001 + Landlock/seccomp); verify 1080p fullscreen rendering, `WINDOW:` API/version/renderer lines, controller input, SYSTEM background/resume (including ~500 ms SIGSTOP/SIGCONT), clean exit/TERMINATE, screenshots/logs; existing raylib sample regression; fix compositor only if a contract bug is found | `playos-samples`, `playos-refdistro` | done |
| S56-T6 | Close-out: Result with logs/screenshots/version strings, docs/SUMMARY/roadmap status, memory-map gotchas, bump `PLAYOS_SAMPLES_COMMIT`/`PLAYOS_SPEC_COMMIT` pins, `check-sprints.sh` + `mdbook build` + `check-map.sh` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-spec/src/game-window-contract.md` exists, is linked in `SUMMARY.md`,
   `architecture.md` §10 and `wayland-protocol.md`, and normatively covers environment vars,
   globals/versions, configure/first-frame, launch-state role classification, lifecycle
   (duplicate FOREGROUND, SIGSTOP after BACKGROUND, TERMINATE), input/reserved buttons, ALSA
   audio, storage/logging, exit/crash; `playos-compositor-spec.md`/`runtime-ipc.md` no longer
   claim unenforced launch-token matching.
2. `gl-wsi-demo` builds for device (musl) in both default GLES3 mode and
   `PLAYOS_GL_API=gl46` desktop GL 4.6 core mode with no raylib linkage; `vulkan-wsi-demo`
   builds for device (musl) with no raylib linkage and committed SPIR-V shaders; both have
   valid manifests (ids match directory names) and `assets/icon.png`.
3. Ally dev/prod images include both shipped samples under `/usr/share/playos/games/...` and
   seed them; QEMU/emulator builds still build/install the existing samples without
   `LIBGLVND`/`VULKAN_LOADER`.
4. On the ROG Ally, the GLES3, GL46 (temporary manifest) and Vulkan clients launch via the
   manifest/game-launch path as uid 1001 under Landlock + seccomp, render fullscreen 1080p
   content, print expected `WINDOW: API=... VERSION=... RENDERER=...` lines (GLES ≥ 3.x,
   desktop GL ≥ 4.6, Vulkan ≥ 1.3), accept controller input via `libplayos`, honor SYSTEM
   background/resume (observing lifecycle events/SIGSTOP/SIGCONT), exit cleanly on B and on
   `TERMINATE` (code 0), with screenshots/logs in Result.
5. Existing shipped raylib samples (cel-shading/fog) still launch, render and exit without
   regression; shell is unaffected; QEMU/emulator boot/smoke remains green.
6. No trusted PlayOS protocol or raw evdev is used by the samples; no new Landlock allowlist
   entries beyond Sprint 55; no new platform-API symbol/header; no shell/compositor change
   beyond a documented contract bug fix (if any).
7. Docs, SUMMARY, roadmap status and memory map updated; `tools/check-sprints.sh` clean;
   `mdbook build` and `check-map.sh` succeed; Result includes evidence and any parked manual
   checks; sample/spec pins bumped.

---

## Test Strategy

- **Host build checks:** Buildroot `playos-samples-rebuild` for `output/ally` (and
  `output/ally-production`), plus a QEMU/emulator config build verifying the conditional
  guards leave their existing sample builds intact; `readelf -d` on new sample binaries
  must contain no `libraylib` and no unexpected dependencies (GLES: `libEGL`/`libGLESv2`/
  `libwayland-client`/`libplayos`; GL46: `libGL`; Vulkan: `libvulkan`/`libplayos`).
- **Static:** generate/compile xdg-shell bindings; validate committed `.spv` with host
  glslang/validator if available; grep samples for forbidden `playos_manager_v1`,
  raw evdev, `/run/playos` IPC and raylib includes.
- **Device (ROG Ally):** deploy/seed samples through `/data/games/<id>/`; launch via shell or
  `playos-dev games launch` as uid 1001; verify `WINDOW:` lines, screenshots, 1080p
  fullscreen, controller input, SYSTEM background/resume, B/TERMINATE clean exit (code 0);
  temporary GL46 variant deployed under a test manifest; re-run an existing raylib sample as
  regression; capture `/data/log/game-<id>-stderr.log` evidence.
- **Sandbox/security:** confirm uid 1001, Landlock+seccomp success in logs, no access errors
  beyond allowed paths, reserved buttons not seen; shell service healthy after exit.
- **QEMU/emulator:** build/boot smoke and existing raylib sample (raw GL/Vulkan floors not
  claimed in QEMU).
- **Documentation:** `check-sprints.sh`, `mdbook build`, `check-map.sh`.

---

## Risks

| Risk | Mitigation |
|---|---|
| Raw clients expose compositor configure/first-frame/resize/ping bugs | Contract first; implement listener-complete clients; fix only the compositor bug with regression evidence and keep the change scoped |
| Launch-token spec/code mismatch confuses implementation or security claims | T1 documents actual launch-state classification in the contract and reconciles `playos-compositor-spec.md`/`runtime-ipc.md`; no false enforcement claim; record enforcement gap as follow-up |
| Wayland/Vulkan swapchain format/present/recreation issues on the Ally | Negotiate formats/present modes from surface capabilities; support `OUT_OF_DATE`/`SUBOPTIMAL`; log chosen config; fallback `VK_FORMAT_B8G8R8A8_UNORM`/SRGB |
| EGL desktop GL context/GLVND loading failure in GL46 mode | Use EGL platform Wayland + `EGL_OPENGL_API` + 4.6 core attrs; link GLVND `libGL`; verify with S55 probe/device logs |
| Lifecycle SIGSTOP/duplicate events hang or lose state | Poll `playos_lifecycle_poll` every frame; handle duplicate FOREGROUND idempotently; save/release on SUSPEND/TERMINATE; test SYSTEM overlay background/resume on device |
| SPIR-V build drift | Commit GLSL + `.spv`, document generator/tool version, validate in host build/test; no compiler on target |
| Samples accidentally link raylib/use trusted protocols/raw evdev | `readelf`/grep guards; build rules only link libplayos + system libs; code review |
| QEMU/emulator build breaks from new sample dependencies | Conditional build/install/dependencies on `BR2_PACKAGE_LIBGLVND`/`BR2_PACKAGE_VULKAN_LOADER`; test QEMU/emulator package build |
| Sample packaging/seeding breaks existing samples | Add rules alongside existing ones, preserve install layout/manifests/icons/resources, rebuild and inspect all samples/rootfs |

---

## Result

**Closed:** 2026-12-17 on `playos-samples` (new samples), `playos-refdistro` (conditional
packaging + pin close-out), `playos-spec` (contract, docs reconciliation and close-out).

- **Contract/docs:** `src/game-window-contract.md` published and linked from `SUMMARY.md`,
  `architecture.md` §10 and `wayland-protocol.md`; it documents exact launch env vars,
  allowed globals/versions, launch-state role classification, configure/first-frame,
  duplicate FOREGROUND + `BACKGROUND`/SIGSTOP lifecycle, `TERMINATE`+`SIGTERM` exit
  semantics, libplayos-only input, ALSA/storage/logging, and exit/crash rules.
  `playos-compositor-spec.md`/`runtime-ipc.md` reconciled (launch-token check documented as
  not yet enforced; EOF/poll semantics corrected).
- **Samples:** `playos-samples/gl-wsi-demo` (GLES3 default + `PLAYOS_GL_API=gl46` desktop GL
  4.6 core mode, original shaders, icon, manifest `com.playos.sample-gl-wsi`) and
  `playos-samples/vulkan-wsi-demo` (Vulkan 1.3 + `VK_KHR_wayland_surface`, original
  `shaders/tri.*` + committed `resources/tri.{vert,frag}.spv` generated with
  glslangValidator 15.1.0 `--target-env vulkan1.3`, manifest `com.playos.sample-vulkan-wsi`);
  both use only `libplayos` + system graphics libs (no raylib; no trusted PlayOS globals,
  no raw evdev), install `assets/icon.png` and runtime resources, and handle
  `SIGTERM`/`SIGINT` so `TERMINATE` exits 0.
- **Packaging:** `playos-samples.mk` conditionally builds/installs `gl-wsi-demo` on
  `BR2_PACKAGE_LIBGLVND=y` and `vulkan-wsi-demo` on `BR2_PACKAGE_VULKAN_LOADER=y`, generating
  xdg-shell client bindings with host `wayland-scanner` from staging xdg-shell XML.
  `output/ally` and `output/ally-production` rootfs squashfs contain both samples under
  `/usr/share/playos/games/<id>/` (verified via `unsquashfs -ll`); QEMU `playos-samples-rebuild`
  succeeded and did not install the new samples (no GLVND/Vulkan loader there), keeping the
  existing sample set intact. `readelf -d` confirms new binaries have no `libraylib` NEEDED:
  GLES3 links `libplayos/libEGL/libGLESv2/libwayland-client/libwayland-egl`; GL46 adds
  `libGL.so.1`; Vulkan links `libplayos/libvulkan/libwayland-client`.
- **Ally device verification (image `0.3.6-s55`, S55 stack; samples staged in
  `/data/games/` for testing):**
  - GLES3: `WINDOW: API=GLES3 VERSION=OpenGL ES 3.2 Mesa 26.1.6 RENDERER=AMD Radeon
    Graphics (radeonsi, phoenix, ACO, DRM 3.61, 6.12.103)`, size 1920x1080, screenshot
    `screenshots/playos-1797527275.485.png`; SYSTEM overlay injection produced lifecycle
    `BACKGROUND`/`FOREGROUND` and init SIGSTOP/SIGCONT; A input logged `tint 1.0`, B exited
    with init `code=0 signal=0`; TERMINATE logged `exiting frames=1043` and `code=0`.
  - Vulkan: `WINDOW: API=VULKAN VERSION=1.4.354 RENDERER=AMD Radeon Graphics (RADV
    PHOENIX)`, swapchain 1920x1080 format 50 present mode 2 (FIFO) 5 images; screenshot
    `screenshots/playos-1797527375.920.png`; background/resume lifecycle + SIGSTOP/SIGCONT
    verified; TERMINATE exited `code=0` (`frames=676`).
  - GL46 (temporary manifest `com.playos.test.glwsi-gl46`): `WINDOW: API=GL46
    VERSION=4.6 (Core Profile) Mesa 26.1.6 RENDERER=AMD Radeon Graphics (radeonsi, ...)`,
    size 1920x1080, screenshot `screenshots/playos-1797527387.271.png`; TERMINATE exited
    `code=0` (`frames=383`).
  - Input proof: with the dev companion virtual gamepad attaching as the game's controller
    (physical pad node temporarily masked, then restored), A/B were delivered through
    `playos_input_get_controller_state()` (`A pressed -> tint 1.0`, `B pressed -> exiting`,
    init exited code 0). Existing sandboxed uid-1001 behavior and Landlock paths unchanged.
  - Existing raylib regression: `com.playos.sample-cel-shading` logged EGL 1.5 initialized,
    Radeon GLES 3.2 and all shaders loaded cleanly on the same image.
- **QEMU boot + first-boot seeding (2026-12-17):** rebuilt `output/qemu` rootfs with the
  S56 packaging; booted QEMU/OVMF (`qemu-boot-check` dev path) with a combined initramfs
  overlay containing the two new sample dirs and a fresh empty ext4 `playos-data` disk.
  Serial log reached `playos-init starting as PID 1`, `System ready.`, spawned
  `playos-shell`, and logged `playos-init: seeded game com.playos.sample-gl-wsi` /
  `...com.playos.sample-vulkan-wsi` (19 seeded games total); `debugfs` on the fresh data
  disk confirmed both sample directories under `/games`. QEMU sample package build also
  stayed clean without GLVND/Vulkan (new samples guarded out).
- **Notes:** No compositor changes were required. The Ally still runs the local S55 test
  image (`0.3.6-s55`); the two shipped sample dirs were staged in `/data/games/` for
  verification, while the rebuilt Ally dev/prod rootfs images contain them in the seed path
  for the next dev release. `PLAYOS_SAMPLES_COMMIT` and `PLAYOS_SPEC_COMMIT` bumped in
  `playos-refdistro/versions.lock`; memory-map STATUS updated.
