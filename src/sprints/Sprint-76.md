# Sprint 76 — SVG Asset Rasterization and Texture Cache

**Goal:** Give the shell a small, deterministic SVG-to-texture path for its shipped vector
assets: vendor the pure-C PlutoVG/PlutoSVG rasterizer, rasterize SVG icons into straight-alpha
RGBA textures on first use (cached like the existing PNG textures), and keep the existing PNG
and procedural icon fallbacks so missing or malformed assets can never blank the UI.

**Primary outcome:** `shell_icons.c` loads `assets/xmb/icons/<name>.svg` through a host-tested
`shell_svg` rasterizer before falling back to the existing PNG/procedural paths; all 16 icons
render with correct white-on-transparent tinting at 256×256 on the Ally; the shell still builds
warning-free for musl/Buildroot and the 17 existing host suites plus the new SVG rasterizer
suite (18 total) pass.

**Status:** ✅ Done (2026-12-19) — T1–T3 implemented; verified on host, Buildroot shell rebuild
and ROG Ally. Readiness-reviewed 2026-12-19 against the post-Sprint-74 tree (`ba2e061`) and
re-aligned post-Sprint-75 (`b13cf7a`, 17 suites/CMake target layout).

**Sequencing:** Follows [Sprint 74](Sprint-74.md) and is sequenced after
[Sprint 75](Sprint-75.md) because both add sources/tests to the shell CMake build (can be
developed on separate branches, but land CMake/test registration sequentially). Independent of
the NanoVG evaluation in [Sprint 77](Sprint-77.md); S77 uses this asset path as its baseline.
Touches `playos-shell`, `playos-spec`, `playos-refdistro` (shell package/pins) and
`playos-memorymap`. No platform API, compositor, init, runtime, raylib backend, SDK or
canvas-screen changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-refdistro playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-shell/AGENTS.md`, `src/shell_icons.c`,
`src/icon_registry.c/.h`, `assets/xmb/icons/README`, `CMakeLists.txt`,
`br2-external/package/playos-shell/playos-shell.mk` (if present in the symlinked refdistro
tree), and `src/shell_icons.c` draw/tint paths.

### State of the world (verified 2026-12-19, post-Sprint-75 tree `b13cf7a`)

- The shell already ships editable SVG sources and 256×256 PNG exports for its 16 original
  white-on-transparent icons under `assets/xmb/icons/` (`games.svg` + `games.png`, etc.).
  `assets/xmb/icons/README` documents the manual `rsvg-convert -w 256 -h 256` regeneration.
- `shell_icons.c` lazy-loads PNGs from `/usr/share/playos-shell/assets/xmb/icons/<name>.png`
  then repo-relative `assets/xmb/icons/<name>.png`, caches `Texture2D` per icon in static
  arrays (`s_textures`, `s_attempted`), falls back to legacy category PNGs and then to a
  procedural glyph (`shell_icons_procedural()`); it tints at draw time using `shell_theme`.
- `icon_registry.c` is pure C (host-tested by `test_icons`) and exposes `.png` paths via
  `icon_registry_paths()`.
- `CMakeLists.txt` installs `assets/` with `FILES_MATCHING` that already includes `*.svg`,
  and the shell is built as a C99 musl static-ish target in Buildroot (`playos-shell` local
  package). There is no SVG parser/rasterizer linked today; raylib has no SVG loader.
- Shell host suites are 17 after Sprint 75 (`sdf_math` added); warning-free shell build is
  expected (only vendored raylib `jar_mod.h` warns). Sprint 75 added `sdf_math.c/.h` sources
  and the shared CMake/test registration pattern this sprint follows.
- PlutoVG and PlutoSVG (`sammycage/plutovg`, `sammycage/plutosvg`) are MIT-licensed;
  PlutoVG upstream sets `C_STANDARD 11` and uses `<stdatomic.h>` (PlutoSVG is C99). Build
  PlutoVG as an isolated C11 static target while the shell itself remains C99; PlutoSVG (`source/plutosvg.c`, `source/plutosvg.h`) is designed to be built
  against a `plutovg` CMake target (upstream uses a git submodule) and renders SVG documents
  through PlutoVG. `plutosvg_document_load_from_file(path, width, height)` +
  `plutosvg_document_render_to_surface(doc, NULL, width, height, NULL, NULL, NULL)` return a
  premultiplied native-endian ARGB32 `plutovg_surface_t`; destroy with
  `plutosvg_document_destroy()` and `plutovg_surface_destroy()`. PlutoVG provides
  `plutovg_convert_argb_to_rgba(dst, src, width, height, stride)` which unpremultiplies into
  straight RGBA; inspect `plutovg_surface_get_stride()` rather than assuming `width*4`.
  Pin specific upstream versions/commits and vendor both source trees (not submodules) under
  `playos-shell/external/` with LICENSE files; no Buildroot/network dependency at build time.

### Gotchas that will cost hours

- **Premultiplied alpha**: PlutoVG surfaces store native-endian 32-bit premultiplied ARGB
  (0xAARRGGBB). Raylib `Image`/texture blending and the `DrawTexturePro(..., tint)` path expect
  straight RGBA; use `plutovg_convert_argb_to_rgba()` (or an equivalent unpremultiply) before
  `LoadTextureFromImage`, otherwise antialiased edges darken or the theme tint is wrong. Test
  a half-alpha/colored SVG fixture.
- **Pixel order/stride**: check `plutovg_surface_get_stride()` and convert/copy into a tightly
  packed `width*4` RGBA buffer for a raylib `Image` (`PIXELFORMAT_UNCOMPRESSED_R8G8B8A8`);
  never assume stride == width*4. `LoadTextureFromImage()` copies pixels, so free the
  conversion buffer/surface only after upload.
- **Raylib failure vs valid texture**: `LoadTexture` returns `id == 0` on failure; a missing
  SVG must fall through to PNG and then procedural, never leave `s_attempted[id] = true` with
  a zero texture unless that is the existing fallback policy (keep existing behavior for PNG
  miss too).
- **No hot-path work**: rasterization allocates and parses; do it only on the first load of an
  icon (cached in `s_textures`), not every frame. Do not add per-frame file I/O or parsing.
- **Sizing/filtering**: match the existing 256×256 texture size and `LoadTexture` filtering so
  1080p layout/metrics do not shift; keep SVG viewBox scaling explicit. Do not rasterize at
  huge dimensions from untrusted files; cap requested dimensions (e.g. 1024) and reject
  malformed/huge documents.
- **Build warnings**: third-party C sources may warn under `-Wall -Wextra`; build them as a
  separate static target with their own appropriate flags, keep the warning-free guarantee
  for `playos-shell` sources, and record any third-party warnings instead of globally
  suppressing flags.
- **Do not use `rsvg-convert` at runtime/Buildroot**: it is not a device dependency; PlutoVG/
  PlutoSVG are vendored C sources compiled into the shell.
- **Upstream layout/build**: PlutoSVG's header is `source/plutosvg.h` (not `include/`), and
  its CMake expects a `plutovg` submodule/target. Vendor both trees flat, create our own
  static `plutovg`/`plutosvg` targets, set `PLUTOVG_BUILD` (private) + `PLUTOVG_BUILD_STATIC` (public) and
  `PLUTOSVG_BUILD` (private) + `PLUTOSVG_BUILD_STATIC` (public), expose include dirs only to
  the shell, and link `m`. Do not rely on git submodules at build time.
- **Icon path API**: `test_icons.c` asserts installed/repo `.png` path prefixes and checks
  both `.png` (256×256) and `.svg` sources exist. Keep `icon_registry_paths()` returning PNG
  paths for existing callers and add a sibling SVG path API (or equivalent) rather than
  silently changing the path suffix.
- Do not change icon artwork, SVG semantics, theme/tint math, or the procedural fallback.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 76 — SVG Asset Rasterization and Texture Cache.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-76.md — the complete,
agent-ready spec. Also read playos-shell/AGENTS.md, playos-shell/src/shell_icons.c,
src/icon_registry.c/.h, assets/xmb/icons/README, CMakeLists.txt, and the Buildroot
playos-shell package.

WORK ISOLATED: implement in playos-shell; docs in playos-spec/playos-memorymap. The close-out
task S76-T4 is coordinator-owned — do NOT do it.

DELIVERABLE: vendored MIT PlutoVG/PlutoSVG compiled as a small static target, a pure-C
shell_svg rasterizer with correct straight-alpha RGBA output, host test coverage including a
fixture and malformed-input fallback, SVG-first shell_icons loading with PNG/procedural
fallback and unchanged tinting, 17/18 host tests green with zero shell-source warnings, and
Ally verification of all 16 icons plus fallback.

FIRST ACTIONS: git status/log; read the shell icon loader and asset layout; vendor the pinned
PlutoVG/PlutoSVG sources with licenses; implement shell_svg + tests + CMake; wire
shell_icons; build/tests; Buildroot shell rebuild and Ally screenshots/icon check; restore the
device; update docs/evidence.
```

---

## Decisions locked

1. **Vendored CPU rasterizer, no runtime dependency**: vendor pinned PlutoVG + PlutoSVG
   sources under `playos-shell/external/plutovg` and `external/plutosvg` (flat sources, no
   submodules; MIT, LICENSE files included and shipped with the shell assets/licenses).
   Compile them as static targets in the shell CMake build — PlutoVG as C11 (upstream uses
   `<stdatomic.h>`), PlutoSVG as C99, with upstream static-build definitions and
   `PLUTOVG_DISABLE_IMAGE_WRITE`/`PLUTOVG_DISABLE_FONT_FACE_CACHE_LOAD`; shell sources stay
   C99. No new Buildroot package, no host tool requirement, no network downloads.
2. **Rasterize to cached textures on first load**: add a pure-C `shell_svg` module that loads
   an SVG file (`plutosvg_document_load_from_file`), renders at the requested size (icons:
   256×256, matching existing assets) via `plutosvg_document_render_to_surface`, converts with
   `plutovg_convert_argb_to_rgba()` into a tightly packed straight-alpha RGBA buffer, and
   exposes a host-testable API with explicit error results and size limits. Destroy the
   document/surface on every path. `shell_icons.c` caches the resulting `Texture2D` in its
   existing static arrays.
3. **SVG-first with deterministic fallback**: for each icon try the installed/repo `.svg`
   path first (via a new sibling SVG path helper; keep `icon_registry_paths()` returning PNGs),
   then the existing `.png` path, then legacy category PNG, then procedural glyph. A
   parse/render/upload failure logs once and continues down the fallback chain; no blank icon
   is possible. Keep the existing installed/repo path conventions and `/usr/share` install.
4. **Preserve visual behavior**: all icons remain white-on-transparent and are tinted at draw
   time exactly as today; size, placement, theme/accent colours and screen layout are
   unchanged. Do not edit SVG artwork to make the renderer pass; use the PNG fallback (or fix
   the converter) if an SVG feature is unsupported.
5. **No hot-path parsing**: SVG parsing/rasterization happens only when the icon texture is
   first created; subsequent draws use the cached texture. No new dynamic allocation in steady
   state.
6. **Scope exclusions**: no NanoVG, no SDF shader changes (Sprint 75), no new screens/assets,
   no runtime SVG animation/CSS/filters, no compositor/init/runtime/SDK changes.

---

## Design

### Modules and build

- `external/plutovg/` + `external/plutosvg/`: pinned upstream source snapshots with LICENSE
  and a short provenance note (upstream URL + commit/version). CMake adds `plutovg` (C11) and
  `plutosvg` (C99) static libraries, links them into `playos-shell` and the SVG host test,
  and installs the third-party license texts under `assets/licenses/`. Keep their include
  directories private to the shell layer.
- `src/shell_svg.c/.h`: pure-C wrapper with no raylib dependency:
  - `shell_svg_rasterize(path, width, height, struct shell_svg_image *out)` returns 0/error,
    enforces non-zero/bounded dimensions (cap 1024), validates SVG loading, renders via
    `plutosvg_document_render_to_surface(document, NULL, width, height, NULL, NULL, NULL)`,
    converts premultiplied ARGB32 to straight-alpha RGBA8 rows via
    `plutovg_convert_argb_to_rgba()` (handling surface stride -> packed width*4), and leaves
    allocation/free ownership explicit.
  - `shell_svg_image_free()` for the caller/tests. Destroy the `plutosvg_document_t` and
    `plutovg_surface_t` on success and all error paths.
- `shell_icons.c`: add an SVG attempt before the existing PNG loads using
  `shell_svg_rasterize()` → `Image` (`PIXELFORMAT_UNCOMPRESSED_R8G8B8A8`) →
  `LoadTextureFromImage()` → unload/free temporary data. Preserve static cache and fallback
  order. Keep a helper for installed/repo `.svg` paths (either extend
  `icon_registry_paths()` with a clear API/behavior or add a sibling function with host test
  updates).
- Keep `CMakeLists.txt` `install(DIRECTORY assets/ ... MATCHES "*.svg")` behavior; verify the
  Buildroot image target contains both SVG sources and PNG fallbacks.

### Tests

- Add `tests/test_svg.c` (pure host test, no raylib): rasterize a small fixture SVG (e.g.
  white rounded shape on transparent background plus a half-alpha/colored shape), verify
  dimensions, non-empty alpha, straight-alpha channel values (white stays 255 at half-alpha,
  not premultiplied) and zero outside edges; verify malformed/missing file returns an error
  cleanly; verify dimension limit rejection. Register as the new ctest suite (18 total after
  S75+S76).
- Extend/adjust `test_icons` only for any registry path API change; keep existing registry
  invariants.
- On device, verify all 16 icons render via SVG path (no fallback warning) and that the
  PNG/procedural fallback still works (e.g. missing/malformed path or log check).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Vendor PlutoVG/PlutoSVG + licenses; `shell_svg` rasterizer/tests/CMake; SVG-first `shell_icons` with fallback; clean build/tests |
| `playos-spec` | this sprint; Result at close-out |
| `playos-refdistro` | shell package build verification + pins at close-out |
| `playos-memorymap` | shell asset/icon note and close-out status |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S76-T1 | Vendor pinned PlutoVG/PlutoSVG with licenses; wire CMake static targets and verify host/musl C99 builds | `playos-shell` | done |
| S76-T2 | Implement `shell_svg` straight-alpha rasterizer with bounds/error handling and add host `test_svg` suite | `playos-shell` | done |
| S76-T3 | Wire SVG-first `shell_icons` loading + fallback/tint preservation; build, tests, Buildroot shell rebuild and Ally icon/theme/fallback verification; restore device | `playos-shell` | done |
| S76-T4 | Close-out: Result write-up, roadmap/SUMMARY/memory-map status, spec/refdistro pins | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-shell` vendors pinned MIT PlutoVG/PlutoSVG (flat sources, no submodule fetch) with
   LICENSE/provenance shipped in the image, and builds them as static C99 targets as part of
   the normal CMake/Buildroot shell build; no new Buildroot package, host converter or network
   download is required at runtime/build.
2. `shell_svg` rasterizes a representative SVG fixture to straight-alpha RGBA at requested
   dimensions, rejects missing/malformed/oversized input cleanly, and is covered by a host
   ctest suite (18 suites total with Sprint 75; 17 if Sprint 75 has not landed at that point,
   final target 18).
3. `shell_icons.c` tries SVG first using a sibling SVG path helper (existing
   `icon_registry_paths()` PNG behavior preserved), logs no error for all 16 shipped SVGs,
   preserves existing PNG and procedural fallback behavior, and keeps cached textures and
   draw-time tinting unchanged; `test_icons` and the rest of the host suites pass.
4. Host build has zero warnings from shell sources; vendored third-party warnings, if any, are
   isolated to their target and documented.
5. Ally 1920×1080 evidence: all 16 icons appear correctly (no blank/missing icons, correct
   theme/accent tint and edge antialiasing) on login/Home/System/Settings screens; fallback
   path is verified (PNG/procedural); idle performance/scene behavior is unchanged; device is
   restored to the normal picker and physical controller.
6. Spec Result filled; `SUMMARY.md`/roadmap/memory-map updated; spec/refdistro pins updated;
   `check-sprints.sh` and `mdbook build` pass.

---

## Test Strategy

- **Host (`ctest`):** clean configure/build; zero shell-source warnings; `test_svg`
  fixture/format/error tests; `test_icons` + existing suites.
- **QEMU:** optional shell boot smoke if the shell package/rootfs is rebuilt; no hardware
  acceptance claimed from QEMU.
- **On device (ROG Ally):** Buildroot `playos-shell-rebuild` → hot-swap; screenshots/OCR of
  icon-bearing screens (login/users, Home, System, Settings) in at least two themes/accents to
  verify tinting and antialiasing; check logs for SVG parse failures; verify PNG/procedural
  fallback; run `shell-scenes`/perf check for no idle regression; remove debug override,
  destroy virtual pad, restart shell, confirm physical controller.
- **Fallback:** force a missing/malformed SVG in a non-shipped test path (or host test) and
  confirm the PNG/procedural chain still produces an icon.

---

## Risks

| Risk | Mitigation |
|---|---|
| Premultiplied ARGB/RGBA conversion produces dark fringes or wrong tint | Explicit unpremultiply/re-pack conversion with straight-alpha fixture tests and Ally theme screenshots |
| SVG features unsupported by PlutoSVG | Test all 16 shipped SVGs; keep PNG fallback per icon; do not rewrite artwork silently |
| Third-party source warnings or C99/musl incompatibility | Pin sources, build as isolated C target, verify Buildroot musl shell rebuild and zero shell-source warnings |
| First-use rasterization stalls the render loop | Lazy cache once per icon, bounded dimensions, keep PNG fallback; measure first screen entry on Ally |
| Malformed/large asset memory risk | Dimension cap and error returns; assets are trusted but parser must fail safely |

---

## Result

**Closed:** 2026-12-19 on `playos-shell` `a2cab7c`, plus the spec/refdistro-pin/memory-map
close-out commits.

- **Shipped:** vendored PlutoVG `557a818` (v1.3.3) and PlutoSVG `fd8a080` (v0.0.8) flat under
  `external/` with LICENSE/provenance, built as static `plutovg` (isolated C11) and
  `plutosvg` (C99) CMake targets; `shell_svg.c/.h` rasterizes SVG via
  `plutosvg_document_render_to_surface` and `plutovg_convert_argb_to_rgba` into tightly packed
  straight-alpha RGBA8 with 1024-dimension/error guards; `tests/test_svg.c` covers fixtures,
  channel order/unpremultiplication, requested 128px size, all 16 shipped SVGs, malformed,
  missing, null and oversized inputs; `icon_registry_svg_paths()` added while PNG paths stay
  unchanged; `shell_icons.c` tries installed/repo SVG → cached 256×256 texture, logs only on
  actual raster failure, then PNG → legacy PNG → procedural fallback; third-party licenses
  installed under `/usr/share/playos-shell/assets/licenses/`.
- **Evidence:** host clean build has zero warnings from the shell (raylib `jar_mod.h` only),
  ctest 18/18; `playos-shell-rebuild` succeeded with musl/Buildroot (shell binary 859 KB,
  licenses in target); Ally hot-swap `a2cab7c…` (sha256 `fa2b829f…`): texture logs show
  256×256 icon textures with no PNG `FILEIO` icon loads and no `SVG raster failed` warnings;
  1920×1080 users/login, Home and Settings screenshots verified icons/tints/footer pills;
  `shell-scenes` suite passed all four scenes at ~1 fps idle; debug override removed, virtual
  pad destroyed and shell restored to the normal picker/physical controller.
- **Parked:** full-device fallback exercise (forcing missing/malformed SVG on the read-only
  rootfs) was not performed; host tests cover malformed/missing SVG and the PNG/procedural
  branch remains unchanged. QEMU image was not rebuilt for this shell-only change.
- **Spec impact:** no API/ABI or contract change; S76 close-out updates roadmap/Lane H status
  and memory-map notes; shell AGENTS/icon README document the SVG-first path.
