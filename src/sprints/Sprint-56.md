# Sprint 56 — PlayOS Game Window Contract and Reference GL/Vulkan Clients

**Goal:** Define the normative PlayOS game-window/Wayland contract that every renderer must
follow and prove it with non-raylib reference clients built only on `libplayos` + system
graphics libraries: an EGL/GLES 3.x client, an EGL/desktop OpenGL 4.6 client, and a Vulkan 1.3
Wayland-surface client, all launching, rendering, handling input/lifecycle and exiting cleanly
on the ROG Ally.

**Primary outcome:** `src/game-window-contract.md` is published and three new reference
samples (`gl-wsi-demo` in GLES3 and GL46 build modes, `vulkan-wsi-demo`) run fullscreen on the
Ally through the existing compositor without raylib, with SYSTEM background/resume, controller
input, 1080p rendering and clean exit verified.

**Status:** 🟡 Specified (2026-12-16) — implementation not started.

**Sequencing:** Implements decision 2 of [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md);
depends on [Sprint 55](Sprint-55.md) for the image graphics stack and sandbox paths. It is
consumed by Sprint 57 (SDK core proofs) and Sprint 59 (templates/tooling/documents). Touches
`playos-spec`, `playos-samples`, `playos-refdistro` (sample packaging) and only touches
`playos-compositor` if the raw clients uncover a real contract bug.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-spec playos-samples playos-refdistro playos-compositor; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md),
[architecture.md](../architecture.md) §10, [wayland-protocol.md](../wayland-protocol.md),
[security-model.md](../security-model.md),
`playos-shell/external/raylib/src/platforms/rcore_playos.c` (the existing worked client),
`playos-samples/cel-shading/src/main.c` + `playos-samples/cel-shading/CMakeLists.txt`,
`playos-refdistro/br2-external/package/playos-samples/playos-samples.mk`, and
`playos-init/src/supervisor.c` game launch environment (`XDG_RUNTIME_DIR`, `WAYLAND_DISPLAY`,
`PLAYOS_LIFECYCLE_FD`).

### State of the world (condensed — still authoritative)

- `rcore_playos.c` is the only worked PlayOS window client: it connects to
  `WAYLAND_DISPLAY=playos-0` (`wl_display_connect`), binds `wl_compositor`/`xdg_wm_base`/
  `playos_*` as appropriate, creates a fullscreen `xdg_toplevel` (`xdg_toplevel_set_fullscreen`),
  `wl_egl_window`, an EGL ES3 context, `eglSwapInterval(0)`, and a frame loop. It also owns
  raylib's gamepad bridge from `playos_input_get_controller_state()`. It is the behavioural
  reference, not a public contract.
- init exports `XDG_RUNTIME_DIR=/run/playos` and `WAYLAND_DISPLAY=playos-0` to games
  (`supervisor.c:1896-1901`), passes `PLAYOS_LIFECYCLE_FD` for single-byte lifecycle events
  (`FOREGROUND`, `BACKGROUND`, `SUSPEND`, `RESUME`, `TERMINATE`), and launches games as
  uid/gid 1001 under Landlock + seccomp. Landlock allows `/run/playos`, `/usr/lib`,
  `/dev/dri`, `/dev/input`, `/dev/snd`, `/dev/shm`, `/etc`, `/usr/share/alsa` and per-game
  `/data` dirs (Sprint 55 adds Vulkan ICD/GLVND RO dirs).
- The compositor enforces the first-frame rule (a game is not switched to foreground until it
  commits a valid buffer), tracks foreground/background state, owns display mode/refresh policy
  and direct scanout, and expects clients to use generic Wayland `xdg_toplevel` (gaming/toplevel
  window) surfaces; trusted protocols (`playos_manager_v1`, etc.) are for trusted clients only.
- `playos-samples` currently has 15+ raylib/libplayos samples. `playos-samples.mk` builds each
  sample directly with `$(TARGET_CC)` and links `-lraylib -lplayos -lm`; manifests live in
  `<sample>/manifest.json` and are seeded from `/usr/share/playos/games/<app-id>/` to
  `/data/games/<app-id>/` by init. There is no non-raylib sample yet.
- `libplayos` provides input (evdev, stripping reserved buttons), lifecycle, storage, logging,
  audio mixer, power, and read-only display info (`playos_display_get_info` is a stub today;
  games may hardcode/query compositor size from the Wayland configure). Audio playback is
  ALSA-only; there is no PulseAudio/PipeWire.
- The shell and existing samples are GLES3/raylib and must keep working; the compositor is
  GLES2/EGL wlroots and does not need a Vulkan renderer to display Vulkan client buffers.

### Gotchas that will cost hours

- **Do not bind trusted PlayOS protocols from a game sample.** Games are untrusted; use plain
  Wayland (`wl_compositor`, `xdg_wm_base`, `wl_seat` if needed) and `libplayos` for input,
  lifecycle, storage and logging. `playos_manager_v1` binding is restricted by the compositor.
- **Reserved buttons are not game input.** SYSTEM/QUICK_MENU are intercepted at the compositor
  seat layer and stripped by `libplayos` input. Do not open raw evdev in the samples.
- **First frame matters.** Show the window only after a buffer is committed; a client that
  never commits can hang the foreground transition. Handle `xdg_surface_handle_configure`
  before drawing and treat output size as fractional/fullscreen, not hardcoded pixels.
- **Frame pacing.** Existing raylib uses `eglSwapInterval(0)` and lets the compositor present;
  follow the same contract and measure actual frame rate. Do not busy-spin without sleeping
  or blocking on Wayland events between frames.
- **Wayland listener structs.** Fill every listener slot in generated Wayland structs; a NULL
  slot aborts the client (libwayland calls it).
- **SPIR-V needs a compiler at build time, not runtime.** Commit the GLSL source and generated
  `.spv` (or use Sprint 59's shader helper). Do not add `glslang` to the target rootfs.
- **Desktop GL context is EGL, not GLX.** Use `eglBindAPI(EGL_OPENGL_API)`, an
  `EGL_OPENGL_BIT` config and a 4.6 core context; there is no X server or GLX in the image.
  GLSL `#version 460`/`#version 330` works natively here (Sprint 54 translation is for the
  ES3 raylib variant only).
- **Lifecycle events are blocking reads on a pipe.** Poll the lifecycle fd in the frame loop
  without stalling rendering; handle `BACKGROUND` (pause/quiet audio), `RESUME`, `TERMINATE`
  (clean exit), and do not assume `PLAYOS_LIFECYCLE_FD` exists when run manually.
- **Sandbox test path.** Launch samples through the shell/init (manifest in
  `/data/games/<id>/`, valid `manifest.json` with `graphics`/`controllers` fields) so uid 1001,
  Landlock and seccomp are exercised; root SSH runs do not prove this.
- **Logging.** Use `libplayos` logging/stderr, not `/run/playos` control sockets; capture the
  child log via the existing dev tooling for evidence.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 56 — PlayOS Game Window Contract and Reference GL/Vulkan Clients.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-56.md — the complete,
agent-ready spec. Also read ADR-0020, architecture.md §10, wayland-protocol.md,
security-model.md, playos-shell/external/raylib/src/platforms/rcore_playos.c,
playos-refdistro/br2-external/package/playos-samples/playos-samples.mk and
playos-init/src/supervisor.c game-launch env.

WORK ISOLATED: write the contract in playos-spec, add two reference sample projects in
playos-samples, package/build them in playos-refdistro. Touch playos-compositor only if a raw
client exposes a real contract bug. Do not add rendering APIs to playos-platform-api or change
playos-shell. Close-out task S56-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: src/game-window-contract.md published and linked; playos-samples/gl-wsi-demo
(GLES3 default + GL46 build option) and playos-samples/vulkan-wsi-demo (Vulkan 1.3 Wayland
surface, committed SPIR-V) build and launch fullscreen on the Ally without raylib, render
1080p, accept controller input via libplayos, honor SYSTEM background/resume and clean exit;
sandboxed manifest launch verified; existing raylib samples unchanged.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-samples status -sb && git -C
playos-samples log --oneline -3; read rcore_playos.c window/EGL/lifecycle code and an existing
sample + manifest before writing samples. Commit per repo/task. Run device verification on the
Ally via manifest launch and capture screenshots/logs before finishing.
```

---

## Decisions locked

1. **One normative contract document.** Add `playos-spec/src/game-window-contract.md` (linked
   from `architecture.md` §10 and `wayland-protocol.md`) covering startup environment, fullscreen
   xdg_toplevel rules, configure/first-frame, frame pacing/vsync, lifecycle fd semantics,
   input via `libplayos` (reserved buttons excluded), ALSA audio discipline, storage/logging,
   clean exit and crash expectations. Existing `rcore_playos.c` is documented as a conforming
   reference implementation.
2. **Games use generic Wayland, not a new game protocol.** No new trusted protocol or
   compositor API for games in this sprint. Games bind `wl_compositor` + `xdg_wm_base` (and
   optional `wl_seat` only if needed; input stays on `libplayos`). Trusted PlayOS interfaces
   remain restricted.
3. **Reference clients use only `libplayos` + system graphics libraries.** No raylib linkage
   in `gl-wsi-demo` or `vulkan-wsi-demo`. Both use `libplayos` for input, lifecycle, storage,
   logging and platform info; shaders are original/minimal and license-clean.
4. **`gl-wsi-demo` covers two API modes from one source tree.** Default build produces a
   GLES 3.x client (`bin/game`); a CMake option (`PLAYOS_GL_API=gl46`, documented) builds a
   desktop GL 4.6 core client (separate build dir/binary) that prints `GL_VERSION` and
   `GL_RENDERER` at startup and renders an animated shader/textured quad.
5. **`vulkan-wsi-demo` targets Vulkan 1.3 + `VK_KHR_wayland_surface`.** It creates an instance,
   selects a device with API ≥ 1.3, uses a Wayland swapchain, renders a rotating triangle/quad
   with loaded SPIR-V shaders (GLSL source committed alongside the generated `.spv`), and
   prints instance/device version strings at startup.
6. **Samples are packaged like existing samples.** Add build rules to `playos-samples.mk`
   (linking `-lplayos -lEGL -lGLESv2/-lGL -lwayland-client -lwayland-egl -lm` as appropriate,
   and `-lvulkan` for the Vulkan sample), manifests with valid ids/graphics, install under
   `/usr/share/playos/games/<id>/`, seed via init's existing mechanism. No new image package
   is required beyond S55's libraries.
7. **No platform ABI or shell change.** `playos-platform-api` public headers/symbols stay
   untouched (`playos_display_get_info` stub remains; samples use Wayland configure size and
   documented defaults). `playos-shell` and raylib samples are regression-only.

---

## Design

### Window contract outline (`game-window-contract.md`)

- **Environment:** `XDG_RUNTIME_DIR=/run/playos`, `WAYLAND_DISPLAY=playos-0`; optional
  `PLAYOS_LIFECYCLE_FD`; `PLAYOS_GAME_ID`; per-game saves/cache paths via `libplayos`.
- **Surface:** bind `wl_compositor`/`xdg_wm_base`; create an `xdg_toplevel`, set fullscreen,
  no client-side decorations, app_id/title = game id/name; respond to configure with the
  compositor-provided size; scale/letterbox using fractions of the configured size.
- **Presentation:** commit an initial frame before waiting for foreground; treat
  `eglSwapInterval(0)`/FIFO choice according to compositor policy; no per-frame blocking IPC;
  first frame rule.
- **Lifecycle:** read lifecycle events from `PLAYOS_LIFECYCLE_FD` without blocking render;
  `BACKGROUND` pauses gameplay/audio where appropriate, `RESUME` continues, `SUSPEND` flushes
  state and stops drawing, `TERMINATE` exits cleanly (destroy swapchain/EGL/context/surface,
  close display).
- **Input:** `playos_input_*` APIs only; reserved SYSTEM/QUICK_MENU never delivered to games;
  controller disconnect/reconnect handled without crashing.
- **Audio:** ALSA-only, single foreground owner; silence when backgrounded; no PulseAudio/
  PipeWire dependencies.
- **Storage/logging:** `libplayos` per-game paths and logging; no writes outside allowed paths;
  no direct IPC socket access.
- **Exit/crash:** clean exit returns to shell; crash/terminate must not wedge the compositor
  or leave the foreground state stuck.

### Samples

- `playos-samples/gl-wsi-demo/`: `src/main.c` (Wayland + EGL + GLES/GL context setup, shader
  compile with error logging, animated quad, `libplayos` lifecycle/input/logging), `CMakeLists.txt`
  (option `PLAYOS_GL_API`), `manifest.json`, original GLSL shaders in `resources/`.
- `playos-samples/vulkan-wsi-demo/`: `src/main.c` (Wayland surface/registry, Vulkan instance/
  device/queue/swapchain, render pass, pipeline, frames-in-flight, resize/close handling,
  lifecycle/input), `shaders/*.vert/*.frag` + committed `.spv` (generated with documented host
  tool, not target), `CMakeLists.txt`, `manifest.json`.
- Both samples print a stable startup line (`WINDOW: API=<...> VERSION=<...> RENDERER=<...>`)
  for device evidence and exit non-zero on setup/compile failure.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | New `src/game-window-contract.md`; update `SUMMARY.md`, `architecture.md` §10, `wayland-protocol.md` link; this sprint; Result at close-out |
| `playos-samples` | Add `gl-wsi-demo` (GLES3 + GL46 option) and `vulkan-wsi-demo` (Vulkan 1.3, SPIR-V) with manifests/shaders; no raylib linkage; keep existing samples untouched |
| `playos-refdistro` | Add build/install rules for the two samples in `playos-samples.mk` (and manifest/seed compatibility); verify device/sandbox launch via existing tooling |
| `playos-compositor` | Only if a raw client reveals a contract bug (configure/first-frame/foreground/resize); otherwise unchanged |
| `playos-memorymap` | Close-out gotchas/recipe note for raw WSI clients |

No changes to `playos-platform-api`, `playos-shell`, `playos-init`, `playos-runtime` or
`playos-tools` (unless a contract bug forces a documented fix).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S56-T1 | Write `game-window-contract.md` (normative rules from Decisions/Design) and link from architecture §10, wayland-protocol.md, SUMMARY; review against `rcore_playos.c` | `playos-spec` | not started |
| S56-T2 | Implement `gl-wsi-demo`: Wayland+EGL GLES3 client and `PLAYOS_GL_API=gl46` desktop GL 4.6 mode, lifecycle/input/storage/logging via libplayos, shaders/resources, CMake + manifest | `playos-samples` | not started |
| S56-T3 | Implement `vulkan-wsi-demo`: Wayland surface + Vulkan 1.3 instance/device/swapchain/pipeline, committed SPIR-V + shader sources, lifecycle/input via libplayos, CMake + manifest | `playos-samples` | not started |
| S56-T4 | Add sample build/install rules in `playos-samples.mk` and verify manifests/seeding; build all samples for the device image | `playos-refdistro` | not started |
| S56-T5 | Device verification on Ally: all three clients render 1080p fullscreen, print API/version, handle input, SYSTEM background/resume, clean exit; sandboxed manifest launch; existing raylib sample regression; fix compositor only if a contract bug is found | `playos-samples`, `playos-refdistro` | not started |
| S56-T6 | Close-out: Result with logs/screenshots/version strings, docs/SUMMARY/roadmap status, memory-map gotchas, pins if samples/refdistro changed, `check-sprints.sh` + `mdbook build` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos-spec/src/game-window-contract.md` exists, is linked in `SUMMARY.md` and
   `architecture.md` §10, and normatively covers environment, surface/configure/first-frame,
   lifecycle events, input/reserved buttons, ALSA audio, storage/logging, exit/crash.
2. `gl-wsi-demo` builds for device (musl) in both default GLES3 mode and
   `PLAYOS_GL_API=gl46` desktop-GL mode with no raylib linkage; `vulkan-wsi-demo` builds for
   device (musl) with no raylib linkage and committed SPIR-V shaders; both have valid
   manifests.
3. On the ROG Ally, each built client launches via the manifest/game-launch path as uid 1001
   under Landlock + seccomp, renders fullscreen 1080p content with the expected API version
   printed (GLES ≥ 3.x, desktop GL ≥ 4.6, Vulkan ≥ 1.3), accepts controller input via
   `libplayos`, backgrounds on SYSTEM, resumes on return (or restarts per lifecycle contract),
   and exits cleanly back to the shell — with screenshots/logs captured in Result.
4. Existing shipped raylib samples (cel-shading/fog or equivalent) still launch, render and
   exit without regression; the shell is unaffected; QEMU boot/smoke remains green.
5. No trusted PlayOS protocol or raw evdev is used by the samples; no new Landlock allowlist
   entries beyond Sprint 55; no new platform-API symbol/header.
6. Docs, SUMMARY, roadmap status updated; `tools/check-sprints.sh` clean; `mdbook build`
   succeeds; Result includes device evidence and any parked manual checks.

---

## Test Strategy

- **Host build checks:** musl cross build of both samples (two GL modes) via existing
  Buildroot staging; verify dynamic dependencies (`readelf -d`) contain no `libraylib`; verify
  SPIR-V validity with host validation if available.
- **Device (ROG Ally):** install/seed samples; launch through manifest path; verify API/version
  lines, screenshots, timed run (frame rate/no hangs), SYSTEM background/resume, controller
  input, clean exit; re-run an existing raylib sample as regression.
- **Sandbox/security:** confirm uid 1001, Landlock + seccomp success from game logs; confirm
  no access beyond allowed paths; no reserved button leakage.
- **QEMU/emulator:** image build + boot smoke and a raylib sample (raw GL/Vulkan version
  floors not claimed in QEMU).
- **Documentation:** `check-sprints.sh` and `mdbook build`.

---

## Risks

| Risk | Mitigation |
|---|---|
| Raw clients expose compositor configure/first-frame/resize bugs | Spec first, then fix only the compositor issue found with a regression test; keep changes documented in this sprint |
| Wayland/Vulkan swapchain format or modifier assumptions fail on the Ally | Use compositor-recommended formats/modifiers; log chosen config; fall back to widely supported `VK_FORMAT_B8G8R8A8_UNORM`/`SRGB` after format negotiation |
| First-frame or lifecycle edge cases hang the session | Treat startup/lifecycle failures explicitly; test SYSTEM background/resume and kill paths; keep compositor fallback behavior |
| Samples accidentally link raylib or use trusted protocols | CI/host `readelf` check and grep guards; use only `libplayos` + generic Wayland |
| SPIR-V build drift | Commit GLSL + generated `.spv`, document generator/version, verify shader compilation in build/test |
| Sandbox differences masked by root runs | Acceptance requires manifest launch as uid 1001; retain logs as evidence |
| Sample packaging breaks existing samples | Add rules alongside existing samples, build all, verify seeding unaffected |

---

## Result

**Closed:** TBD at close-out.
