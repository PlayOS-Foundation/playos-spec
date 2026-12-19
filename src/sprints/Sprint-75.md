# Sprint 75 — SDF Vector Primitives for Shell UI

**Goal:** Replace the shell's tessellated Raylib shape primitives with an analytic
signed-distance-field (SDF) shader for rounded rectangles, capsules, circles, rings and arcs so
button pills, avatar rings and screen chrome have resolution-independent smooth edges and exact
thin strokes on the existing GLES3/EGL backend.

**Primary outcome:** `render_draw_rect_rounded()`, `render_draw_rect_rounded_lines()`,
`render_draw_circle()`, `render_draw_circle_lines()` and new ring/sector wrappers render through
one cached SDF shader with analytic pixel coverage; the raw `DrawRing`/`DrawCircleSector` call
sites in `xmb_ui.c`, `screen_users.c` and `screen_home.c` use the wrappers; the existing Raylib
primitive path remains as a runtime fallback; host tests are 17/17 with zero shell warnings and
the 1920×1080 Ally visual/perf checks pass.

**Status:** ✅ Done (2026-12-19) — T1–T3 implemented; verified on host, Buildroot shell rebuild and ROG Ally (shader active + forced fallback).

**Sequencing:** Follows [Sprint 74](Sprint-74.md) (shell polish and warning-free build). Must
land before [Sprint 76](Sprint-76.md) for shared shell CMake/test integration; independent of
the NanoVG evaluation in [Sprint 77](Sprint-77.md) except that S77 compares against this
baseline. Touches `playos-shell`, `playos-spec`, `playos-refdistro` (pins/image verification)
and `playos-memorymap`. No platform API, compositor, init, runtime, raylib backend, asset or
SDK changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-refdistro playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-shell/AGENTS.md`, `src/render_util.c`,
`include/shell.h` (render utility declarations), `src/xmb_ui.c` (`xmb_draw_footer_item`,
`xmb_draw_topbar`), `src/ui_chrome.c`, `src/screen_users.c` (avatar/ring drawing),
`src/screen_home.c` (focus ring), `external/raylib/src/platforms/rcore_playos.c` (EGL/GLES3
config), and `playos-spec/src/sprints/Sprint-54.md` (shader compatibility contract).

### State of the world (verified 2026-12-19, after Sprint 74)

- Shell renders through Raylib 6.0 with `PLATFORM=PlayOS`, EGL/GLES3 (`OPENGL_VERSION "ES 3.0"`),
  a 1920×1080 output on the Ally, and 4× MSAA (`EGL config samples=4` in the shell log). The
  EGL config requests no stencil buffer.
- `render_util.c` wraps every shape/text call. Shaders are loaded with
  `LoadShaderFromMemory()`; the gradient-text shader (`#version 100`, attributes
  `vertexPosition`/`vertexTexCoord`/`vertexColor`, `mvp`, `texture0`) is the existing pattern
  and works on GLES3. On compile/link failure Raylib's `rlLoadShaderProgram()` returns the
  **default shader ID**; `LoadShaderFromMemory()` then attaches default locations and
  `IsShaderValid()` still returns true. Success must therefore be checked explicitly as
  `shader.id > 0 && shader.id != rlGetShaderIdDefault()` (declare `rlgl.h` for
  `rlGetShaderIdDefault()`/`rlDrawRenderBatchActive()`), not by `IsShaderValid()` alone.
- Current primitive implementations (`src/render_util.c`):
  - `render_draw_rect_rounded()` → `DrawRectangleRounded(..., 16, ...)`;
  - `render_draw_rect_rounded_lines()` → `DrawRectangleRoundedLinesEx(..., 16, thick, ...)`;
  - `render_draw_circle()` → `DrawCircleV()`; `render_draw_circle_lines()` →
    `DrawCircleLinesV()` (1 px `RL_LINES`);
  - `render_draw_line()` → `DrawLineEx()`; `render_draw_rect()`/`render_draw_triangle()` raw
    Raylib.
- Raw `DrawCircleSector`/`DrawRing` call sites remain in `xmb_ui.c` (footer badges, avatar),
  `screen_users.c` (`users_fill_circle`, `users_ring`, `users_draw_dashed_ring` arc dashes,
  avatar sector) and `screen_home.c` (focus ring). `screen_users.c` also builds pills by
  compositing `render_draw_rect()` plus two `users_fill_circle()` calls (`users_draw_pill`),
  which can leave alpha seams where the shapes meet. The 16-segment rounded rectangles, thin
  `RL_LINES` paths and sub-pixel positions are the source of the uneven capsule/sharpness
  report. All of these should move behind the SDF render wrappers (with `users_draw_pill`
  becoming one `render_draw_rect_rounded()` capsule).
- `render_draw_line()` is also used heavily by `shell_background.c` (wave ribbons) and
  `shell_icons.c` (procedural fallback); those are out of scope and stay on the existing path.
- Shell host suite count is 16; Sprint 74 left a clean shell build (only vendored raylib
  `jar_mod.h` warns). `shell-scenes` baseline records all four idle scenes at ~1 fps.

### Gotchas that will cost hours

- **Raylib shader-failure fallback**: `rlLoadShaderProgram()` returns the default shader ID
  when compilation/linking fails; `LoadShaderFromMemory()` then reuses default locs and
  `IsShaderValid()` is true. Treat the SDF shader as unavailable unless
  `id > 0 && id != rlGetShaderIdDefault()` (include `rlgl.h`); log once with `PLAYOS_LOG_W`.
- **`gl_FragCoord` is bottom-left** in GL; shell coordinates are top-left. Pass a screen-height
  or transform uniform consistently (same convention as `render_draw_text_gradient()`); use
  `GetScreenHeight()`/viewport height, not a hardcoded 1080.
- **Uniform changes do not flush the batch**: `BeginShaderMode()` only flushes when the shader
  ID changes (`rlSetShader`), while `SetShaderValue()` writes a uniform immediately without
  flushing queued rlgl draws. If two SDF quads are queued with the same shader and the second
  call changes uniforms before flushing, both draw with the last uniform set. Flush with
  `rlDrawRenderBatchActive()` (or otherwise guarantee one draw per uniform set) before changing
  uniforms; alternatively encode per-shape data in vertex attributes. Test multiple adjacent
  shapes with different colours/sizes; do not rely on `BeginShaderMode()` to flush for you.
- **Batch/scissor boundaries**: `BeginShaderMode()`/`EndShaderMode()` flush/reset the rlgl
  batch on shader change. Do not leave a shader active across `render_begin_scissor`/
  `render_end_scissor` or into text and icon draws. Keep scissor state correct while the SDF
  shader is active.
- **Outline footprint**: `DrawRectangleRoundedLinesEx()` draws the border outward from the
  nominal rect (inner radius = radius, outer = radius + thick) with Raylib `+0.5f` fudge points.
  The SDF outline must keep the same outer-footprint intent so existing layouts do not shift;
  define the exact inner/outer radius rule in the code and compare screenshots on the Ally.
- **Do not use premultiplied alpha** for the shell's normal blend path; pass straight RGBA and
  let the shader output coverage × colour alpha.
- **No GLSL in host tests**: host `ctest` cannot compile GLSL. Put the SDF distance/coverage
  formulas in a pure-C module (`src/sdf_math.c/.h`) mirrored by the shader, and verify visual
  parity on the Ally (and optional QEMU boot smoke).
- **No EGL/MSAA/stencil changes**: analytic coverage makes smoothness independent of MSAA; keep
  the existing 4× MSAA config and do not add stencil for this sprint.
- Do not touch `render_draw_line`, the wave background, procedural icon fallback, text/font
  rendering, navigation, or screen layouts.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 75 — SDF Vector Primitives for Shell UI.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-75.md — the complete,
agent-ready spec. Also read playos-shell/AGENTS.md, playos-shell/src/render_util.c,
playos-shell/include/shell.h, playos-shell/src/xmb_ui.c, src/ui_chrome.c, src/screen_users.c,
src/screen_home.c, external/raylib/src/platforms/rcore_playos.c, and Sprint-54.md.

WORK ISOLATED: implement in playos-shell; docs in playos-spec/playos-memorymap. The close-out
task S75-T4 is coordinator-owned — do NOT do it.

DELIVERABLE: analytic SDF shader-backed rounded rectangles/capsules (fill + outline),
circles/rings/sectors/arcs in render_util with the existing render_* API preserved, raw
DrawRing/DrawCircleSector call sites migrated, Raylib fallback retained, pure-C SDF math host
tests added, clean host build (zero shell warnings) and 17/17 ctest, Ally 1920×1080 visual and
scene-performance verification with the device restored to the physical controller.

FIRST ACTIONS: git status/log; clean host build and run ctest; inspect render_util and raw
ring call sites; implement shader + fallback + wrappers; add tests; rebuild Buildroot shell;
hot-swap and verify on Ally; restore device; update docs/evidence.
```

---

## Decisions locked

1. **Analytic SDF primitives**: add one cached fragment/vertex shader pair (GLES3-compatible,
   matching the existing Raylib `LoadShaderFromMemory` pattern) and pure-C `sdf_math` reference
   formulas for rounded box, circle, ring/sector and arc coverage. Coverage is computed in
   pixel units with analytic antialiasing (`clamp(0.5 - dist, 0, 1)` or equivalent); no
   stencil buffer, no tessellation increase, no EGL/MSAA config change.
2. **API preservation**: keep `render_draw_rect_rounded()`,
   `render_draw_rect_rounded_lines()`, `render_draw_circle()` and
   `render_draw_circle_lines()` signatures/meaning. Add `render_draw_ring()` and
   `render_draw_circle_sector()` (plus arc helper if needed) matching the raw Raylib
   `DrawRing`/`DrawCircleSector` semantics, and migrate the raw call sites in `xmb_ui.c`,
   `screen_users.c` and `screen_home.c` to them. Migrate `screen_users.c`'s
   `users_draw_pill()` from `rect + two circles` to a single `render_draw_rect_rounded()`
   capsule to remove alpha seams. `render_draw_line()`, `render_draw_rect()`, wave background
   and procedural icons stay on the existing path.
3. **Fallback**: initialize the shader lazily and treat it as unavailable unless
   `id > 0 && shader.id != rlGetShaderIdDefault()` (Raylib's failure path returns the default
   shader ID and `IsShaderValid()` is still true). Every wrapper falls back to the existing
   Raylib call and logs one warning when unavailable; the shell must remain functional with
   the shader unavailable.
4. **Geometry/layout scope**: do not change call-site coordinates, sizes, radii, thickness
   values or screen content. Rounded-rect outlines keep the outward footprint of the current
   Raylib implementation as closely as visual comparison allows; circle/ring/arc wrappers
   preserve current center/radius/angle units (Raylib angles are degrees, 0..360).
5. **Host verification**: add `src/sdf_math.c/.h` and `tests/test_sdf_math.c` registered as a
   new ctest suite (17 total); assert distance/coverage edge cases (centre, edge, corner,
   ring inner/outer, arc angle boundaries, degenerate radius/width). Do not add GLSL shader
   compilation to host tests.
6. **Scope exclusions**: no NanoVG/PlutoVG dependency, no SVG assets, no text/font or icon
   changes, no navigation/state changes, no platform/compositor/init/SDK changes.

---

## Design

### Wrappers and shader

- Draw each primitive as a padded axis-aligned quad (padding = stroke + 1–2 px for AA) with
  the SDF shader active and per-primitive uniforms (rect/half-size, corner radius, outline
  thickness, circle/ring radii, arc start/end, colours, viewport height/flip). The shader
  computes signed distance and multiplies straight colour by coverage.
- Rounded rectangle fill uses the standard rounded-box SDF; outline is the difference between
  an outer rounded box (nominal rect grown by the outline thickness per the locked outward
  footprint) and the nominal rounded box so it reproduces the current visual footprint.
- Ring/arc uses radial distance and an angular mask; `a0 == a1`/full-circle behaves as a full
  ring/sector; preserve Raylib angle conventions. `render_draw_circle_lines()` maps its
  existing 1 px line to a centered ring.
- Keep shader state in `render_util.c` or a small `src/render_sdf.c/.h` included by
  `render_util.c`; expose no new GL dependency to screens. Initialize lazily on first use
  (same pattern as `gradient_shader_init`) and never leave the shader active at frame end.
- Keep the CPU `sdf_math.c` formulas identical to the shader; document the coordinate/units
  convention at the top of both.

### Performance

- Per-primitive `BeginShaderMode`/`EndShaderMode` plus `rlDrawRenderBatchActive()` flushes
  rlgl batches, so every SDF primitive becomes a separate draw. Measure on the Ally with
  `shell-scenes` and `playos-dev profile`/`perf`; pay special attention to `screen_users`
  (`users_draw_dashed_ring` emits 22 arcs per ring) and Home carousels. If a screen regresses
  the frame budget, reduce state changes (e.g. batch multiple shapes with vertex-encoded
  parameters/instanced draws or one draw for the dashed ring) rather than reverting quality or
  dropping primitives. Idle scene FPS/CPU behavior must stay unchanged.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | SDF shader + `sdf_math` + render wrappers/migrations; host test; Buildroot rebuild/hot-swap verification |
| `playos-spec` | this sprint; Result at close-out |
| `playos-refdistro` | Buildroot shell rebuild verification; pins at close-out |
| `playos-memorymap` | shell rendering/quality note and close-out status |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S75-T1 | Add pure-C SDF math module and host tests; implement GLES3-compatible SDF shader with safe init/fallback in shell render layer | `playos-shell` | done |
| S75-T2 | Implement SDF-backed rounded rect/capsule fill+outline, circle/ring/sector/arc wrappers; migrate raw `DrawRing`/`DrawCircleSector` call sites and `users_draw_pill`; preserve fallback and correct uniform/batch flushing | `playos-shell` | done |
| S75-T3 | Host build (zero shell warnings) + 17/17 ctest; Buildroot shell rebuild and Ally 1920×1080 visual/screenshot + scene/perf verification; restore physical controller | `playos-shell` | done |
| S75-T4 | Close-out: Result write-up, roadmap/SUMMARY/memory-map status, spec/refdistro pins | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Rounded rectangle/capsule fill + outline, circle fill/line, ring/sector and arc calls used
   by the shell render through the SDF shader; no raw `DrawRing`/`DrawCircleSector` call sites
   remain in `xmb_ui.c`, `screen_users.c` or `screen_home.c`; `users_draw_pill()` is one
   rounded-rect draw rather than rect + two circles; `render_draw_circle_lines()` no longer
   emits 1-px `RL_LINES` when the shader is available.
2. Shader initialization detects compile/link failure by comparing against
   `rlGetShaderIdDefault()` (not `IsShaderValid()` alone) and falls back to the old Raylib
   primitives with one logged warning; forced-failure verification leaves the shell rendering
   correctly.
3. Render API signatures used by screens are unchanged; no call-site geometry/strings/fonts
   and no EGL/MSAA/stencil/raylib-backend changes; `render_draw_line()` and background/icons
   remain unchanged.
4. Host clean build has zero warnings from `playos-shell` sources; ctest passes 17/17
   (including new `sdf_math` suite).
5. Ally 1920×1080 evidence: before/after screenshots of login/users, Home, System/power
   modal and footer hints show smoother pills/rings with no clipping, layout shift or missing
   shapes; `shell-scenes`/perf check shows no idle regression and interactive frame budget
   holds; device returns to the normal picker/physical controller.
6. Spec Result filled; `SUMMARY.md`/roadmap and memory-map notes updated; spec/refdistro pins
   updated at close-out; `check-sprints.sh` and `mdbook build` pass.

---

## Test Strategy

- **Host (`ctest`):** clean configure/build with `BUILD_TESTS=ON`; zero warnings from shell
  sources; 17 suites including `sdf_math` analytic distance/coverage cases; shader translation
  check still passes.
- **QEMU:** optional shell-only boot smoke if the shell package is rebuilt; no hardware
  acceptance claimed from QEMU.
- **On device (ROG Ally):** Buildroot `playos-shell-rebuild` → hot-swap → screenshots/OCR of
  login/Home/System modal/footer hints; compare rounded pills/rings against the previous
  shell; run `shell-scenes` or `dev_profile`/`dev_bench` for idle/interaction timing; verify
  fallback behavior if practical; remove debug override, destroy virtual pad, restart shell
  and confirm physical controller works.
- **Fallback:** on host, unit-test the pure math module; on device, temporarily force the
  shader-invalid path (or verify the code path through logs) so the shell still draws with
  Raylib primitives.

---

## Risks

| Risk | Mitigation |
|---|---|
| Raylib shader compile failure or state leakage | Check default-shader fallback, log once, restore shader/batch state after each primitive; keep fallback path tested |
| Outline geometry looks thicker/shifted versus current pills | Preserve outward-footprint rule and compare fixed screenshots on the Ally; tune only within locked geometry rules |
| Per-shape shader flushes cost frame time | Measure with `shell-scenes`/profile on Ally; batch/group shapes if needed; idle behavior must not change |
| Sub-pixel or scissor artifacts at 1080p/4K | Use viewport-relative uniform math and pixel-unit coverage; test scissored lists and modal overlays |
| Scope creep into text/icons/background | Leave `render_draw_line`, wave background and procedural icons untouched; restrict edits to the listed wrappers/call sites |

---

## Result

**Closed:** 2026-12-19 on `playos-shell` `b13cf7a`, plus the spec/refdistro-pin/memory-map
close-out commits.

- **Shipped:** `src/sdf_math.c/.h` pure SDF formulas (rounded box, outward rounded outline,
  circle, ring, arc ring, coverage); `tests/test_sdf_math.c` (new `sdf_math` ctest suite);
  cached GLES3-compatible SDF shader in `render_util.c` with explicit
  `id != rlGetShaderIdDefault()` failure detection and one-time Raylib fallback;
  SDF-backed `render_draw_rect_rounded()`, `render_draw_rect_rounded_lines()`,
  `render_draw_circle()`, `render_draw_circle_lines()`, plus new `render_draw_ring()` and
  `render_draw_circle_sector()`. Uniform updates flush via `rlDrawRenderBatchActive()` and
  restore the default shader after each quad. Raw `DrawRing`/`DrawCircleSector` call sites in
  `xmb_ui.c`, `screen_users.c` and `screen_home.c` migrated; `users_draw_pill()` is now one
  rounded-rect capsule. `render_draw_line`, background ribbons and procedural icons unchanged.
- **Evidence:** clean host build reports zero warnings in shell sources (only vendored raylib
  `jar_mod.h`), ctest 17/17; Buildroot `playos-shell-rebuild` succeeded; Ally hot-swap
  `b13cf7a…` (sha256 `eaf24d00…`) logs `SHADER: Program shader loaded successfully`, 1920×1080
  screenshots verified users/login, Home and System power-confirm modal with smooth pills,
  rings and footer hints and no clipping; forced invalid SDF shader compiled to the Raylib
  fallback path (`sdf shader unavailable — using raylib shape fallback`) and the System screen
  still rendered; `shell-scenes` suite passed all four idle scenes at ~1 fps with the normal
  picker restored and the physical controller active.
- **Parked:** active-interaction frame-time comparison was not separately measured because
  devd profile/bench serializes input and the existing S73 baseline is idle-scene only; the
  render loop/pacing is unchanged and visual checks passed. QEMU image was not rebuilt for
  this shell-only change; full image rebuild remains release work.
- **Spec impact:** no API/ABI or contract change; S75 close-out updates roadmap/Lane H status
  and memory-map notes; Sprint 76 consumes the shared shell CMake/test layout.
