# ADR-0022 — Shell Vector Renderer Evaluation: Defer NanoVG and nanovgXC (NO-GO Now)

**Status:** Accepted (2026-12-19)
**Related:** [ADR-0021](ADR-0021-shell-vector-rendering.md) (SDF primitives + prerasterized SVG strategy), [ADR-0006](ADR-0006-ui-framework.md) (Raylib), [Sprint 75](../sprints/Sprint-75.md), [Sprint 76](../sprints/Sprint-76.md), [Sprint 77](../sprints/Sprint-77.md).

## Context

ADR-0021 deferred a general GPU vector-path renderer until a concrete shell requirement
needs arbitrary runtime vector paths. Sprint 77 ran a timeboxed isolated spike comparing
classic NanoVG (`memononen/nanovg`, zlib) and nanovgXC (`styluslabs/nanovgXC`, zlib) against
the Sprint 75 SDF primitives and Sprint 76 PlutoVG/PlutoSVG cached assets.

The spike used a standalone GLES3/EGL surfaceless harness (FBO RGBA8 + DEPTH24_STENCIL8,
`EGL_SAMPLES=4`, `EGL_STENCIL_SIZE=8`) on the host (Mesa llvmpipe) and the ROG Ally
(Mesa 26.1.6, Ryzen Z1 Extreme / radeonsi). Pinned sources: NanoVG `ce3bf74`, nanovgXC
`5ffcd85`. Matrix: rounded rect/capsule fills and 1–2 px outlines, rings/arcs, dashed and
self-intersecting strokes, cubic Beziers, thin filled paths, gradients, clipping and 32/64/128 px
gamepad icon paths; raylib text/shapes were interleaved only in the temporary shell-interop
test. No prototype code remains in `playos-shell` main.

## Measurements

Ally 1080p, 60 frames (ms per frame; lower is better):

| Backend | avg | p50 | p95 | Notes |
|---|---|---|---|---|
| Classic NanoVG (`ANTIALIAS\|STENCIL_STROKES`) | 1.035 | 0.985 | 1.086 | Clean reference; 4K avg 1.994 / p95 3.769 |
| nanovgXC `nanovg_vtex` (`NVG_AUTOW_DEFAULT`) | 2.225 | 2.094 | 2.744 | Visually near-identical (mean abs diff ~0.03/255) |
| nanovgXC `nanovg_gl` (image load/store on Mesa) | 2.706 | 2.627 | 2.942 | **Visible artifacts on small 32/64 px gamepad icon paths**; 4K p95 **17.19 ms** (>16.7 ms) |
| nanovgXC `nanovg_gl` (`--no-ext`, two-FBO fallback) | 3.607 | 3.449 | 4.381 | Visually near-identical to classic; slowest path |

Host llvmpipe 1080p p50: classic 18.2 ms, XC vtex 39.5 ms, XC gl 48.8 ms (software
rasterizer; not device-representative). Standalone stripped binary size: classic 231,680 B,
XC 227,584 B vs 14,472 B EGL probe (~217 KB delta). Standalone RSS: 33–35 MB including Mesa.
Temporary shell link delta (classic NanoVG, `NVG_NO_STB` to avoid duplicate `stb_image` symbols
with raylib): 1,000,656 B vs 859,496 B baseline = **+141,160 B (~138 KiB)**.

EGL/stencil: `EGL_STENCIL_SIZE=8` with 4× MSAA config selected successfully on host and Ally
(`samples=4 stencil=8`); a 4× multisampled FBO worked with classic NanoVG (avg 1.288 ms).
A temporary shell build with `EGL_STENCIL_SIZE=8` started and rendered, but a naive RLGL
bridge (flush `rlDrawRenderBatchActive()`, clear stencil, `nvgBeginFrame`/`nvgEndFrame`) left
raylib/rlgl state corrupted on the following frame interleaved with raylib text and SDF
shapes: the screenshot showed white glyph/shape blocks and wrong colours. No state restore/FBO
compositing prototype was integrated, so full interop on the shell remains unproven.

Build hygiene: classic NanoVG/vendored `stb_image` emits `-Wmisleading-indentation` warnings
under `-Wall -Wextra`; nanovgXC emits 26 warnings in the same configuration (fontstash
declarations, `-Wformat-security`, etc.). Third-party warning isolation and `NVG_NO_STB`
handling are additional integration work. Licences (zlib) are acceptable; NanoVG upstream
README states it is not actively maintained, while nanovgXC is active but its GLES3 image
path showed the visual artifact above.

## Decision

**NO-GO now.** Do not add NanoVG or nanovgXC as production dependencies. The shell remains on
Sprint 75 analytic SDF primitives + Sprint 76 CPU-prerasterized SVG textures. The spike found
no concrete product requirement for runtime arbitrary vector paths in the current roadmap;
classic NanoVG is fastest and cleanest on the test matrix but still requires an EGL stencil
change, a correct RLGL/state bridge or FBO isolation, font/text strategy, third-party warning
handling and icon/texture integration. nanovgXC adds higher frame cost and a reproduced
GLES3 image-path quality failure.

**Adoption trigger (reopen this ADR with a new ADR if met):** a concrete screen/feature needs
runtime arbitrary vector paths, variable-width stroked curves, complex masks or animated
vector illustrations (for example animated SVG/Lottie Media or Store artwork) that S75 SDF +
S76 PlutoSVG cached textures cannot reasonably satisfy. At that point, prefer classic NanoVG
for performance/compatibility unless an exact-coverage requirement is proven; an adoption
sprint must include the EGL stencil config change, a verified RLGL bridge (full state
save/restore or offscreen/FBO composite), interleaved raylib text/icon/SDF tests, warning-
isolated vendored targets, and device visual/perf/state stress evidence.

## Consequences

- `playos-shell` main is unchanged by Sprint 77; no stencil buffer request, no NanoVG/
  nanovgXC dependency, no vendor source dropped into the tree.
- The S75/S76 baseline stays valid; host tests remain 18/18 and the shell build warning-free
  (raylib `jar_mod.h` only).
- The spike harness and pinned clones were temporary (`~/.s77-spike`), removed from the
  workspace; the temporary shell interop build was reverted and the Ally restored to the
  Sprint 76 shell (`fa2b829f…`, `a2cab7c`).
- If a future requirement triggers evaluation, the measurements above provide the comparison
  baseline and the interop/quality risks to address.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Adopt classic NanoVG now | No concrete runtime-vector requirement; naive RLGL interop corrupted the following frame; would add stencil/state/text integration risk and maintenance surface |
| Adopt nanovgXC now | Slower (2.2–3.6× classic), 4K p95 exceeded 16.7 ms in the spike, and the GLES3 image-atomic path produced visible small-icon artifacts; exact-coverage gain was not needed for current UI |
| Stay only on raylib primitives | Already superseded by S75 SDF primitives for capsules/rings/arcs and S76 SVG textures; no need to regress |
| Use Skia/ThorVG/PlutoVG for every primitive | Larger or CPU-only cost per frame; S75 SDF + S76 cached textures cover current assets |
| Keep the prototype as an optional hidden path | Violates the no-unproven-dependency rule and would require maintaining stencil/state bridges without serving a product requirement |
