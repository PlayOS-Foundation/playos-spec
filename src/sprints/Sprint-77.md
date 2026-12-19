# Sprint 77 — Vector Renderer Evaluation Spike: NanoVG and nanovgXC

**Goal:** Decide with evidence whether PlayOS should add a general GPU vector-path renderer
(NanoVG or the exact-coverage nanovgXC fork) on top of the shell's GLES3/Raylib stack, or stay
with the Sprint 75 SDF primitives plus Sprint 76 prerasterized SVG textures until a concrete
product requirement needs arbitrary runtime vector paths.

**Primary outcome:** a timeboxed, isolated prototype compares NanoVG and nanovgXC against the
Sprint 75/76 baseline on host and ROG Ally (visual quality, GLES3/4× MSAA/stencil behavior,
frame/CPU/RSS/binary cost); `src/adr/ADR-0022-shell-vector-renderer-evaluation.md` records a
GO/NO-GO decision and explicit adoption trigger (created and registered in `SUMMARY.md` by
S77-T4); no new runtime dependency is merged into the
shell main branch unless a follow-up adoption sprint is approved.

**Status:** ✅ Done (2026-12-19) — spike executed on host and ROG Ally; decision recorded in
[ADR-0022](../adr/ADR-0022-shell-vector-renderer-evaluation.md) (**NO-GO now**, deferred trigger).
Strategy baseline is [ADR-0021](../adr/ADR-0021-shell-vector-rendering.md).

**Sequencing:** Depends on [Sprint 75](Sprint-75.md) (SDF primitive baseline) and
[Sprint 76](Sprint-76.md) (SVG asset baseline) for comparisons. It is a spike: production shell
main stays on S75/S76. Touches `playos-spec` (this sprint + ADR-0022 created at T4, registered in
`SUMMARY.md`) and `playos-memorymap`; experimental code lives on a throwaway branch/worktree and is not
merged. `playos-refdistro` only if a disposable spike artifact is needed for Ally testing.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-shell/AGENTS.md`, `src/render_util.c`, `src/xmb_ui.c`,
`src/shell_icons.c`, `external/raylib/src/platforms/rcore_playos.c` (EGL/GLES3 config),
`Sprint-54.md` (shader compatibility), `Sprint-75.md` and `Sprint-76.md` (baseline features),
and `playos-memorymap/MODULES/shell/architecture.md`/`devquality.md`.

### State of the world (verified 2026-12-19, after Sprint 74; S75/S76 are the baseline)

- Shell is C99, Raylib 6.0 (`PLATFORM=PlayOS`), GLES3 (`OPENGL_VERSION "ES 3.0"`), EGL with
  4× MSAA and **no stencil buffer** requested in `rcore_playos.c`; 1920×1080 on the Ally,
  60 fps shell target. Shader loading uses `LoadShaderFromMemory` with Sprint 54 translation
  for GLSL 330 plus native ES3/GLSL ES 100 shaders (gradient text is `#version 100`).
- After Sprint 75: analytic SDF shader handles rounded rectangles/capsules, circles, rings,
  sectors and arcs; `render_draw_line`, wave background and procedural icon fallback remain
  Raylib paths.
- After Sprint 76: PlutoVG/PlutoSVG are vendored for CPU rasterization of shipped SVG icons
  into cached textures; `shell_icons` keeps PNG/procedural fallbacks.
- Existing text uses six raylib fonts (Inter/Ubuntu/Space Grotesk/Space Mono faces) loaded in
  `render_util.c`; screens depend on exact font metrics/clipping. Shell hot path avoids dynamic
  allocation; idle scene profiles are ~1 fps, active interaction measured via
  `playos-dev profile`/`bench`/`shell-scenes`.
- NanoVG (`memononen/nanovg`) is C/zlib, GLES3 backend via
  `#define NANOVG_GLES3_IMPLEMENTATION` + `#include "nanovg_gl.h"` and
  `nvgCreateGLES3(NVG_ANTIALIAS | NVG_STENCIL_STROKES)`/`nvgDeleteGLES3`; the backend does not
  bundle a GL loader, so include the GLES3 headers/loader before it. API is stable but the
  upstream README says it is not actively maintained; it requires a stencil buffer and
  `NVG_STENCIL_STROKES` for best overlap quality, has its own shader/GL state and fontstash
  text. nanovgXC (`styluslabs/nanovgXC`) is C/zlib, active, adds exact-coverage AA, non-zero
  fill, dashed strokes and better thin-path quality; its backends are `nanovg_vtex.h`
  (single-pass vector texture) and `nanovg_gl.h` (two-pass; framebuffer fetch / shader-image
  atomics or a two-FBO fallback), created with `nvglCreate(NVG_SRGB | NVG_AUTOW_DEFAULT)` /
  `nvglDelete`; GLES3 build uses `NANOVG_GLES3_IMPLEMENTATION` and must be checked against the
  context/headers actually exposed on Mesa ES 3.x (GLES 3.1/3.2 symbols and extension macros).

### Gotchas that will cost hours

- **Stencil**: NanoVG needs a stencil buffer; adding `EGL_STENCIL_SIZE` changes the EGL config.
  Do this only on the spike branch/build, record the resulting config/samples/log, and verify
  it does not alter existing shell behaviour or 4× MSAA.
- **Raylib/RLGL interop**: `BeginShaderMode`/rlgl batches are flushed at shader/state changes;
  NanoVG sets its own program/VAO/blend/stencil/scissor state. Prototype an explicit bridge
  (flush rlgl before `nvgBeginFrame`, restore or render to FBO/composite after `nvgEndFrame`)
  and verify text/icons draw in the correct order and are not corrupted. A hidden state leak
  will only show on some screens.
- **Raylib never clears stencil**: `ClearBackground()` calls `rlClearScreenBuffers()`, which
  clears only `GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT` (`rlgl.h:2117`). NanoVG needs a clean
  stencil buffer per frame; explicitly clear/reset stencil in the spike bridge (and account
  for raylib/EGL ownership) before `nvgBeginFrame` without breaking existing frames.
- **Stencil EGL config**: add `EGL_STENCIL_SIZE, 8` to the ES config and its fallback in
  `rcore_playos.c` only on the spike branch; re-check `EGL config samples=4` and that the
  compositor/shell still present correctly.
- **Do not replace shell fonts**: test NanoVG shapes-only first; moving text to fontstash
  changes antialiasing/metrics and is out of scope for the decision. Record whether text can
  remain on raylib cleanly.
- **Allocation/hot path**: both libraries build path geometry/buffers per frame; measure CPU/
  RSS and check the shell's no-hot-path-allocation discipline; do not assume static shapes
  need no caching.
- **Experiment isolation**: spike files must not be committed to `playos-shell` main. Use a
  local branch/worktree or a patch; remove/ignore experimental changes before close-out.
- **Device safety**: hot-swap only the shell to test visuals, never compositor/init; restore
  the virtual-pad/debug-screen state, remove bind mounts only if rolled back, and leave the
  normal user picker/physical controller working.
- **Shader/GL version**: verify both `nanovg_vtex`/`nanovg_gl` backends on Mesa GLES 3.x on the
  Ally, not just host GL; record which extension/fallback actually ran. `nanovgXC` headers may
  assume GLES 3.1+/GLAD extension macros; document the exact headers/loader and any compile
  definitions needed, and test both the extension path and the two-FBO fallback where
  practical. Classic NanoVG's `nanovg_gl.h` requires GL declarations included before it and
  links the existing GLES library.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 77 — Vector Renderer Evaluation Spike: NanoVG and nanovgXC.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-77.md — the complete,
agent-ready spec. Also read playos-shell/AGENTS.md, render_util.c, xmb_ui.c, shell_icons.c,
rcore_playos.c, Sprint-54/75/76 docs, and the memory-map shell architecture/devquality notes.

WORK ISOLATED: do the prototype on a throwaway branch/worktree; do not merge prototype code
into playos-shell main. Only the ADR, sprint Result, roadmap/memory-map notes are committed.
The close-out task S77-T5 is coordinator-owned — do NOT do it (the spike writes evidence, not
final close-out).

DELIVERABLE: a measured comparison of NanoVG and nanovgXC against the S75/S76 baseline on host
and Ally (visual quality, stencil/EGL behavior, RLGL interop, frame/CPU/RSS/binary cost),
completion of ADR-0022 with a GO/NO-GO decision and adoption trigger, and a restored device.

FIRST ACTIONS: git status/log; capture baseline metrics/screenshots; create the isolated spike
branch; stub a NanoVG GLES3 context with EGL_STENCIL_SIZE (spike only) and render test shapes;
repeat with nanovgXC; measure/compare; clean up and restore; write ADR-0022 and evidence.
```

---

## Decisions locked

1. **Evaluate, do not adopt yet**: S75+S76 remain the production path. No NanoVG/nanovgXC
   dependency, EGL change or shader change enters shell main during this sprint. Adoption
   requires a GO decision in ADR-0022 and a separate follow-up implementation sprint.
2. **Candidates**: evaluate classic NanoVG (`memononen/nanovg`) and nanovgXC
   (`styluslabs/nanovgXC`) on the existing GLES3 context; include at least the GLES3 backend
   path for each, with a shapes-only integration first (raylib text retained).
3. **Decision gate**: GO only if a concrete product requirement needs runtime arbitrary
   vector paths (e.g. animated SVG illustrations, variable-width/stroked curves, complex
   clipping/masks) that S75 SDF + S76 PlutoSVG cached textures cannot reasonably satisfy,
   **and** the spike meets the visual/perf/integration criteria below. Otherwise record NO-GO
   with the trigger that should reopen the evaluation.
4. **Evidence required**: create `playos-spec/src/adr/ADR-0022-shell-vector-renderer-evaluation.md`
   (registered in `src/SUMMARY.md`) from the upstream ADR format recording visual comparison,
   measured host/Ally metrics, EGL/stencil findings, integration effort/risk, license/
   maintenance assessment, the GO/NO-GO decision and adoption trigger, and scope of any future
   adoption. Put raw measurements/results in the sprint Result or a small memory-map note; do
   not commit large generated artifacts into the spec repo.
5. **Ship a baseline, not a half-adoption**: if a spike requires changing `rcore_playos.c`
   (EGL stencil) or render state, keep that change on the spike branch and document exactly
   what an adoption sprint must touch.

---

## Design

### Comparison matrix (minimum)

- **Shapes/quality**: rounded rect/capsule fill and 1–2 px stroke, ring/arc, overlapping dashed
  or self-intersecting strokes, cubic Bezier/arbitrary path, thin filled path, gradient/clip,
  SVG icon/path rendering, alpha blending at 1080p and a 2×/4K-sized target.
- **Integration**: stencil EGL config + 4× MSAA coexistence, rlgl flush/state restore, scissor
  handling, scissor/clipping, texture binding for raylib icons, no corruption when interleaved
  with raylib text and S74/S75 shapes.
- **Metrics**: idle scene FPS/CPU/RSS, active interaction frame p50/p95 (via existing
  `playos-dev profile`/`bench`/`shell-scenes`), binary size delta, build warnings, musl/
  Buildroot compatibility, hot-path allocation observations.
- **GO thresholds** (measurable): visual quality equal or better than S75/S76 on the matrix;
  active p95 frame time no worse than the S75 baseline by more than 5% (and within the 60 fps
  budget); idle scene behavior unchanged (~1 fps / no new busy-loop draw cost); RSS delta
  reported (target ≤4 MiB); stripped binary delta reported (target ≤1 MiB); zero new warnings
  or documented third-party exceptions; license/attribution acceptable (zlib).
- **Trigger evaluation**: check roadmap/product backlog (Media/Store/OpenXMB screens) for a
  concrete runtime-vector requirement. If none exists at review time, the default decision is
  NO-GO with a written trigger (not a rejection of the technology).

### Spike execution

1. Capture S75/S76 baseline screenshots/metrics and record build/commit state.
2. Build a minimal NanoVG GLES3 test renderer on a throwaway branch (EGL stencil +
   `glClear(GL_STENCIL_BUFFER_BIT)` only in the spike), draw the matrix over/alongside existing
   shell frames, and collect measurements on host and Ally if available.
3. Repeat for nanovgXC (`nvglCreate`, `nanovg_vtex.h` and `nanovg_gl.h`/fallback), explicitly
   testing its GLES3 backend/fallback path on Mesa and recording headers/definitions used.
4. Revert prototype changes; restore Ally/debug screens; write ADR-0022 (register it in
   `SUMMARY.md`) and Result evidence.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | this sprint; ADR-0022 (decision); roadmap/SUMMARY if needed; Result |
| `playos-memorymap` | record evaluation evidence/decision pointer and shell rendering note |
| `playos-shell` | spike branch/worktree only — prototype and measurements; no merge into main |
| `playos-refdistro` | none expected unless a disposable spike artifact is built for Ally testing |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S77-T1 | Capture S75/S76 baseline metrics/screenshots and build the isolated spike harness; implement NanoVG GLES3 prototype (spike-only EGL stencil) and measure matrix | `playos-shell` (spike branch) | done |
| S77-T2 | Implement nanovgXC GLES3 prototype (vtex/GL fallback), compare against NanoVG and the SDF/PlutoSVG baseline | `playos-shell` (spike branch) | done |
| S77-T3 | Verify spike visuals/integration on Ally if available (hot-swap only, restore device), or document host-only limits | `playos-shell` (spike branch) | done |
| S77-T4 | Write ADR-0022 (`src/adr/ADR-0022-shell-vector-renderer-evaluation.md`), register it in `SUMMARY.md`, with GO/NO-GO, thresholds, evidence, adoption trigger and follow-up scope; revert/clean prototype | `playos-spec`, `playos-memorymap` | done |
| S77-T5 | Close-out: Result write-up with metrics/evidence, roadmap/memory-map status, spec pin | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. A measured comparison exists for NanoVG and nanovgXC against the S75/S76 baseline covering
   visual quality, stencil/EGL/MSAA behavior, RLGL interop, frame/CPU/RSS/binary costs, and
   host/Ally verification status; raw measurements are recorded in the sprint Result or a
   small memory-map note.
2. ADR-0022 (`src/adr/ADR-0022-shell-vector-renderer-evaluation.md`) is committed and
   registered in `SUMMARY.md` with an explicit GO or NO-GO decision, the criteria/thresholds
   used, the concrete adoption trigger (or the requirement that justifies GO), and the exact
   scope an adoption sprint would need; all links resolve and `mdbook build` passes.
3. No prototype dependency, EGL stencil change or renderer change is merged into
   `playos-shell` main; shell main remains on S75/S76 with its existing tests/warning-free
   build intact.
4. Any Ally use is limited to shell hot-swap/spike testing; device state is restored
   (debug-screen removed, virtual pad destroyed, shell restarted to picker, physical
   controller works) or the limitation is stated.
5. Spec Result filled; roadmap/memory-map updated; `SUMMARY.md`/roadmap links and
   `check-sprints.sh`/`mdbook build` pass; spec pin updated at close-out.

---

## Test Strategy

- **Host:** shell baseline build/tests unchanged (17/18 suites); spike build compiles on host
  with the exact Classic NanoVG/libGLES headers and nanovgXC header/loader choices recorded,
  and records shader/compile logs and metrics; no dependency added to main.
- **On device (ROG Ally):** if available, hot-swap the spike shell only to capture
  screenshots/perf for the comparison; restore physical controller/debug state. If the device
  is unavailable, mark device evidence missing and keep the decision provisional or NO-GO.
- **QEMU:** not useful for vector-renderer frame cost; optional boot smoke only.
- **Artifacts:** ADR-0022 + compact measurement table in sprint Result; no large binaries or
  screenshots committed to the spec repo.

---

## Risks

| Risk | Mitigation |
|---|---|
| Stencil/EGL config change breaks existing rendering or loses 4× MSAA | Keep change spike-only; record EGL config/samples on Ally; test existing screens before/after |
| RLGL/NanoVG state leakage causes ordering/corruption bugs | Explicit flush/restore bridge, test interleaved text/icons/shapes/scissor; treat any corruption as NO-GO until solved |
| Font/metrics mismatch if text migrates | Shapes-only first; keep raylib text; document text as out-of-scope for GO |
| Spike becomes hidden adoption | Isolated branch/worktree; no main merge; ADR gate and follow-up sprint required |
| Perf/allocation regression hidden by desktop host | Require Ally measurement or mark provisional; measure idle/active, RSS and binary size |
| Timebox overrun | Fixed task list (baseline, NanoVG, nanovgXC, ADR); stop and record partial evidence if blocked |

---

## Result

**Closed:** 2026-12-19 on the spec/memory-map close-out and refdistro pin commit.

- **Decision:** **NO-GO now** — [ADR-0022](../adr/ADR-0022-shell-vector-renderer-evaluation.md)
  keeps S75 SDF primitives + S76 PlutoVG/PlutoSVG cached SVG textures as the production path.
  No concrete roadmap requirement for runtime arbitrary vector paths exists today; adoption
  is deferred with a written trigger (animated/variable-width runtime vector UI requirement).

| Backend | Ally 1080p avg/p50/p95 (ms, 60 frames) | 4K avg/p95 | Visual/quality notes | Stripped probe size |
|---|---|---|---|---|
| Classic NanoVG `ANTIALIAS\|STENCIL_STROKES` | 1.035 / 0.985 / 1.086 | 1.99 / 3.77 | Clean reference | 231,680 B |
| nanovgXC `nanovg_vtex` (`NVG_AUTOW_DEFAULT`) | 2.225 / 2.094 / 2.744 | not measured | Near-identical (mean abs diff ~0.03/255) | 231,680 B |
| nanovgXC `nanovg_gl` (image load/store) | 2.706 / 2.627 / 2.942 | 8.38 / **17.19** | Visible artifacts on small 32/64 px icon paths | 227,584 B |
| nanovgXC `nanovg_gl` (`--no-ext`, two-FBO) | 3.607 / 3.449 / 4.381 | not measured | Near-identical to classic; slowest | 227,584 B |

  Host llvmpipe p50 (1080p): classic 18.22 ms, XC vtex 39.46 ms, XC gl 48.81 ms. Standalone
  RSS 33–35 MB including Mesa. Temporary shell link delta for classic NanoVG:
  1,000,656 B vs 859,496 B = **+141,160 B** (required `NVG_NO_STB` to avoid duplicate
  `stb_image` symbols with raylib). EGL config with `EGL_STENCIL_SIZE=8` + 4× MSAA selected
  successfully on host/Ally (`samples=4 stencil=8`); 4× multisampled FBO worked with classic
  (avg 1.288 ms). Third-party `-Wall -Wextra` warnings: classic `stb_image` misleading-indentation
  warnings; XC 26 warnings (fontstash/format-security).
- **RLGL interop:** a temporary shell build with `EGL_STENCIL_SIZE=8` and classic NanoVG
  (flush rlgl, clear stencil, `nvgBeginFrame`/`nvgEndFrame`, interleaved raylib text) started
  and rendered, but the following frame was visually corrupted (white glyph/shape blocks and
  wrong colours) without a full state save/restore or FBO composite. This is the main
  integration risk and is recorded in ADR-0022.
- **Cleanup/device:** all prototype code/branches were removed from `playos-shell` main;
  host shell is clean (`a2cab7c`) with 18/18 tests and warning-free build; Ally spike shell
  `fa2b829f…` was restored, temporary `/data/spike` and marker removed, and the normal
  picker/physical controller verified. QEMU was not used (not representative for renderer
  performance); QEMU/boot image was not rebuilt.
- **Parked/provisional:** no adoption prototype was integrated; full FBO/state-restore bridge
  remains future work only if the adoption trigger is met.
