# ADR-0021 — Shell Vector Rendering: SDF Primitives, Prerasterized SVG Assets, Deferred GPU Vector Layer

**Status:** Accepted (2026-12-19)
**Related:** [ADR-0006](ADR-0006-ui-framework.md) (Raylib), [Sprint 54](../sprints/Sprint-54.md) (GLSL 330 on GLES 3.0), [Sprint 75](../sprints/Sprint-75.md) (SDF primitives), [Sprint 76](../sprints/Sprint-76.md) (SVG rasterization), [Sprint 77](../sprints/Sprint-77.md) (NanoVG/nanovgXC evaluation spike).

## Context

The shell draws UI through Raylib 6.0 on an EGL/GLES 3.0 context with 4× MSAA. Its rounded
rectangles/capsules use Raylib's 16-segment `DrawRectangleRounded*` primitives, thin outlines
use `RL_LINES`, and circles/rings are drawn with segment-counted `DrawCircleSector`/`DrawRing`
calls. Sub-pixel coordinates and 1.5–2.25 px strokes make pill and ring edges look uneven;
there is no analytic antialiasing outside MSAA. The shell is C99, must build for musl/Buildroot,
is expected to have zero warnings from its own sources, and avoids dynamic allocation in its
steady-state render path. Its UI is 1080p on the Ally with a 60 fps target.

Two related needs are distinct:

1. **Primitive UI shapes** — capsules, buttons, rings, arcs and borders, built every frame.
2. **Vector assets** — the 16 shipped SVG sources (plus future SVG illustrations), which are
   static textures once loaded.

A general GPU path renderer (NanoVG / nanovgXC) could cover both, but requires a stencil EGL
buffer, its own shader/VAO/state management alongside raylib's rlgl batching, a second text
stack (fontstash), and per-frame path allocation. It is a larger interoperability and
performance risk than the current problem requires.

## Decision

1. **Primitive UI shapes use analytic SDF shaders.** Rounded rectangles/capsules (fill and
   outline), circles, rings, sectors and arcs render through a cached GLES3-compatible SDF
   shader in the shell's render layer with pixel-unit analytic coverage. Existing `render_*`
   call signatures and screen geometry are preserved; the Raylib primitive path remains as a
   runtime fallback when the shader is unavailable. No stencil buffer, EGL change or new
   vector dependency is added. (`Sprint 75`.)
2. **Static SVG assets are prerasterized on the CPU and cached as textures.** Vendor the
   pure-C MIT PlutoVG/PlutoSVG libraries, rasterize shipped SVG assets to straight-alpha RGBA
   images on first load, upload/cache raylib textures, and keep PNG/procedural fallbacks.
   Runtime SVG parsing/rendering is a one-time cold path, not part of steady-state drawing.
   (`Sprint 76`.)
3. **A general GPU vector renderer is deferred to a gated evaluation.** NanoVG and nanovgXC
   are not production dependencies now. `Sprint 77` may run a timeboxed, isolated spike
   comparing them against the SDF/PlutoSVG baseline (visual quality, stencil/EGL/MSAA, RLGL
   interop, frame/CPU/RSS/binary cost) and records a GO/NO-GO in a follow-up ADR (`ADR-0022`).
   Adoption requires a concrete requirement for arbitrary runtime vector paths (for example
   animated SVG illustrations or variable-width stroked curves) that SDF primitives plus
   prerasterized SVG textures cannot reasonably satisfy, plus a separate adoption sprint.
4. **Text stays on the shell's existing raylib fonts** unless a future ADR changes it; a
   vector layer is evaluated shapes-first and must not perturb text metrics/antialiasing.
5. **Scope remains the shell.** This decision adds no API, renderer or protocol obligations to
   `libplayos`, the compositor, games or the SDK.

## Rationale

- **SDF matches the problem**: pill/button/ring edges are simple analytic shapes; one shader
  gives exact thin strokes and smooth curves at any resolution without increasing tessellation
  or changing EGL/MSAA configuration.
- **PlutoVG/PlutoSVG is small and C-native**: it gives SVG asset support without a C++ engine,
  large binary, host converter or build-network dependency, and assets are cached so the
  steady-state frame path is unchanged.
- **Deferring NanoVG preserves a small, auditable core**: it avoids stencil/state/text-stack
  changes and per-frame allocation until a concrete product requirement justifies them.
- **Measured gate**: a timeboxed spike with explicit thresholds prevents both premature
  adoption and dismissing the technology without evidence.

## Consequences

- The shell gains a small SDF shader/math module and a pure-C SVG rasterizer module; host
  tests grow by two suites (`sdf_math`, `svg`) and shell CMake/Buildroot must build the
  vendored PlutoVG/PlutoSVG sources with their licenses.
- `render_util.c` becomes the single place where primitive smoothness is controlled; screens
  keep their existing render calls. Raw `DrawRing`/`DrawCircleSector` call sites move behind
  render wrappers.
- A shader compile failure falls back to Raylib primitives; an SVG parse failure falls back to
  PNG/procedural icons. Neither path may blank the UI.
- `rcore_playos.c` EGL configuration is unchanged by S75/S76. Any future NanoVG adoption would
  need an explicit EGL stencil change, RLGL state bridge, performance evidence and a new ADR.
- The vector-rendering evaluation must be revisited only when the documented trigger exists;
  until then NanoVG/nanovgXC are not required dependencies.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Adopt NanoVG immediately for all shell UI | Requires EGL stencil, RLGL/state bridge, font/text duplication and per-frame allocation before a concrete need; maintenance upstream is stable but not active |
| Increase Raylib tessellation / MSAA / stroke widths | Does not fix 1-px `RL_LINES`, outward `+0.5` outline offsets or resolution-dependent AA; costs fill rate |
| Use Skia/Blend2D/ThorVG as a general vector engine | C++ and large dependency/build cost for a console shell's small auditable core; CPU rasterizers are a poor fit for every-frame primitives |
| Pre-render all SVG icons manually to PNG only | No runtime SVG support for future animated/illustrated assets and manual regeneration burden; PlutoSVG keeps the source-of-truth SVG path with PNG fallback |
| Do nothing / keep Raylib rounded rectangles | Leaves the visible capsule/ring sharpness issue unresolved |
