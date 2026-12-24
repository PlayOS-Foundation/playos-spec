# Sprint 68 — OpenXMB UI Kit and Design Tokens

**Goal:** Extract the OpenXMB (PS5) background, glow, wave and footer chrome that is
currently duplicated between the login picker (`screen_users.c`) and the Home screen
(`screen_home.c`) into one shared UI kit with pure layout math and one OpenXMB token module,
so future Media/Store/Library screens reuse the kit instead of copy-pasting 2k-line draw
functions. Home and Users differ in a few preset values (wave count/params, glow layers,
footer gap/ring geometry); the shared kit must parameterise these so each screen renders
exactly as it does today. This sprint changes structure only — the rendered result must stay
visually identical at 1920×1080.

**Primary outcome:** `screen_home.c` and `screen_users.c` call shared `xmb_*` helpers from new
`src/xmb_ui.c/.h`, `src/xmb_layout.c/.h` and `src/xmb_tokens.h`; duplicated glow/wave/backdrop/
footer-item implementations are gone from both screens (presets remain explicit); the
modal-only `users_draw_hint_row` stays local for now; `tests/test_xmb_layout.c` is registered
in CTest; at 1920×1080 Login, Home and Game Library match the pre-sprint build under the
defined comparison protocol, and idle/active performance does not regress.

**Status:** ✅ Done (2026-12-19; evidence in `playos-memorymap/STATUS.md` §Sprints).

**Sequencing:** First shell-restructuring sprint; depends on the completed S60/S61 OpenXMB
screens and S62/S63 perf tooling (for before/after measurement). Gates
[Sprint 69](Sprint-69.md)–[Sprint 73](Sprint-73.md) and should land before new Media/Store
screens. Touches `playos-shell`, `playos-spec`, `playos-memorymap`; `playos-refdistro` only
for package/image verification and pins. No changes to `playos-platform-api`,
`playos-compositor`, `playos-init`, `playos-runtime`, the raylib backend, or `playos-tools`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, `playos-shell/AGENTS.md`,
`playos-shell/src/{screen_home.c,screen_users.c,shell_hud.c,render_util.c,login_design.h,ui_tokens.h}`
and `playos-shell/include/shell.h`. Check the memory-map pages
`playos-memorymap/MODULES/shell/{architecture,restructure,issues}.md` for the duplication
inventory. The last specs of the shell are in [Sprint 60](Sprint-60.md).

### State of the world (verified 2026-12-19 — treat as authoritative)

- **Shell tree:** 33 C files, ~21.2k lines in `src/` + `include/`. `screen_users.c` is 2020
  lines, `screen_home.c` 1835, `shell_hud.c` 640, `render_util.c` 511, `include/shell.h` 577.
  Host tests: 11 suites (`library_view theme timezone settings gallery update_flow
  shader_compat layout_math hud_model icons perf_stats`), registered at `CMakeLists.txt:240-348`
  with `-DBUILD_TESTS=ON`; build with `cmake -B build -DBUILD_TESTS=ON && cmake --build build
  -j$(nproc) && ctest --test-dir build --output-on-failure`.
- **OpenXMB screens:** `screen_users.c` (login picker carousel, profile manage/recolour/delete,
  OSK add/rename, power modal) and `screen_home.c` (Home carousel, hero/quick cards, internal
  Game Library view, legacy Media Bar switch). Both draw a deep-navy gradient backdrop with
  cyan wave ribbons, a 256×256 radial glow texture, and bottom-right footer items, but their
  presets **differ**: Home = 12 waves (`base h*0.54`, spacing 12u, freq 0.0031/0.5,
  alpha 0.08+..., colour `LD_GLOW_CYAN_*`) + 28 particles + two glow ellipses
  (410u×220u @0.18, 300u×170u @0.10); Users = 10 waves (`base h*0.55`, spacing 13u,
  freq 0.0032/0.55, alpha 0.10+..., colour `LD_WAVE_*`) + one glow ellipse (380u×210u @0.16).
  Footer: both draw circular/pill badges + labels, but Home gap = 28u with primary ring
  `radius-border*1.5..radius-border*0.5`, Users gap = 32u with ring `users_ring(r-border*0.5,
  border)` (inner `r-border`, outer `r`) and different right caption. Preserve these via
  presets/parameters, not by forcing one style onto both. `shell_hud.c` owns the top HUD:
  `shell_hud_draw()` (classic status bar), `shell_hud_draw_brand()` +
  `shell_hud_draw_telemetry()` (Home top bar) and `shell_hud_draw_login()` (login capsule,
  drawn even when status bar is Off).
- **Duplicated helpers today:** `screen_home.c`: `home_glow_ensure` (100-110),
  `home_draw_glow_ellipse` (112-129), `home_draw_glow` (130-137), `home_draw_waves` (461-508),
  `home_draw_background` (509-534), `home_footer_label_width` (816),
  `home_footer_badge_width` (823), `home_footer_item_width` (833),
  `home_draw_footer_item` (841), `home_draw_footer` (893). `screen_users.c`:
  `users_glow_ensure` (926-937), `users_draw_glow` (939-952), `users_draw_hint_row` (990,
  modal-only — keep local this sprint), `users_draw_glow_ellipse` (1101-1113),
  `users_draw_waves` (1115-1148), `users_draw_background` (1149-1168),
  `users_footer_label_width` (1776), `users_footer_badge_width` (1783),
  `users_footer_item_width` (1793), `users_draw_footer_item` (1801), `users_draw_footer`
  (1844).
- **Tokens:** `src/login_design.h` holds the OpenXMB palette (`LD_*` colours) and 1280×720
  design metrics (`LD_SAFE_X/Y`, `LD_CARD_*`, `LD_HINT_CIRCLE`, `LD_ROW_*`) with
  `ld_font_scale(design_px, u) = design_px*u/7`; callers use `u = H/720`. `src/ui_tokens.h`
  holds fraction-based classic tokens (`UI_*_FRAC`, `ui_font_scale`) and stays as-is until
  [Sprint 72](Sprint-72.md). Exactly three files include `login_design.h` and use the `LD_*`
  macros / `ld_font_scale`: `shell_hud.c`, `screen_home.c`, `screen_users.c` (verified by
  grep; no test or other screen includes it). `screen_users.c` also includes
  `ui_tokens.h`/`ui_chrome.h`/`layout_math.h`.
- **Rendering/fonts:** `render_util.c` is the only Raylib draw boundary; fonts are loaded once
  (`render_font_init()`; Inter for classic faces, Space Grotesk/Ubuntu/Space Mono through
  `render_draw_text_face()` with `RENDER_FONT_BODY/_BODY_MEDIUM/_DISPLAY/_DISPLAY_SEMIBOLD/
  _MONO`, `include/shell.h:562-566`). EGL requests 4× MSAA with single-sample fallback. Rounded
  rects use 16 corner segments.
- **Loop/pacing (do not regress):** `main.c:1250` enables `platform_playos_set_frame_pacing(1,
  60.0)` and calls `SetTargetFPS(0)`; idle redraw tick is 1 fps (`PLAYOS_IDLE_FRAME_INTERVAL`,
  `shell.h:26`) with blocking `poll()` (`shell_wait_for_events`, `main.c:386`); suspended shell
  blocks in poll. Verified on the ROG Ally 2026-12-19: idle 1.0 fps / 0.0% shell CPU; active
  carousel 60.0 fps avg (16.67 ms avg, p50 16 ms, p95 20 ms); suspended 0.0% CPU.
- **Assets:** `assets/fonts/` (OFL/UFL), `assets/xmb/icons/` (SVG/PNG), `assets/xmb/library/`
  12 cover PNGs, `assets/media_bar/icons/`. `CMakeLists.txt` installs `assets/` with the png/svg
  patterns; keep asset paths unchanged.
- **Device loop:** `playos-dev shot/compare/seq/profile/logs` against the Ally; virtual pad
  requires `input attach` then `restart shell`; devd codes `TR`/`TL` are R1/L1 and `DPAD_*` are
  the d-pad. Hot-swap deploys shell+assets via bind mounts; the image rootfs is only updated by
  a full Buildroot rebuild. If `rcore_playos.c` symbols change, rebuild `playos-raylib` too
  (not needed for this sprint).

### Gotchas that will cost hours

- **Move draw code verbatim first.** Keep identical colours, segment counts, wave amplitudes,
  glow radii, draw order and alpha blends. Do not "improve" tokens or spacing in this sprint;
  visual parity is the acceptance test.
- **Design units vs pixels:** OpenXMB uses `u = H/720`; footer/font math multiplies design
  pixels by `u` and text scale by `u/7` (`ld_font_scale`). A pure layout helper must take `u`
  and design constants — never read `s->output_width/height` directly if it is to stay
  host-testable.
- **Glow textures are GPU resources:** one shared glow texture is enough; keep lazy creation
  and an explicit reset/unload path (no `LoadTexture` per frame, no `Texture2D` in a pure
  layout test). `render_util.c`/`shell_hud` fonts have a default-font fallback — keep it.
- **Do not fold `shell_hud` top bars into `xmb_ui`.** Brand/telemetry/login capsules are HUD
  ownership and read real power/display/time data; this sprint shares the body chrome only.
- **No new toolkit, no LVGL** (ADR-0006/ADR-0014), no hardcoded screen pixels, C99, `-Wall
  -Wextra`, zero new warnings.
- **Host tests must not link Raylib/GL** unless the existing test does; pure layout tests
  include only `xmb_layout.h`/`xmb_tokens.h` and compile with `-Wall -Wextra` like
  `test_layout_math`.
- **Pixel parity requires a deterministic capture protocol.** Live HUD telemetry (clock,
  battery, wattage) changes between runs, and the background wave phase advances while busy
  and freezes at an elapsed-time-dependent value. For pixel comparison: enable reduce-motion
  (freezes `bg_anim_time` at its initial phase), capture Login/Home/Library after animation
  settles via the same virtual-pad sequence, and diff with the live telemetry capsule region
  masked (or accept only that region) using `playos-dev shot` + `image-inspect`/PIL; record
  the diff summary. Separately capture normal-motion screenshots for a visual check of card
  scale/glow (not pixel-gated). The device must be returned to the physical controller
  (`input destroy`, restart shell).
- **Shared helpers must preserve per-screen differences.** Do not collapse wave count, glow
  layers, footer gap or ring geometry to one value: pass a preset/params struct so Home and
  Users keep their current exact rendering (see State of the world). The footer item helper
  should keep the exact text measurement/placement math (badge width, `+10*u`, font scales
  15/17 via `xmb_font_scale`, `render_font_size` quantizer).
- **Crash-loop trap:** if a hot-swapped shell fails to start repeatedly, init hits its 5-restart
  limit and leaves the compositor without a shell; check `playos-dev logs` before deploying,
  and remember manual start env (`XDG_RUNTIME_DIR=/run/playos WAYLAND_DISPLAY=playos-0`) if
  you must recover a dev boot.
- **Do not touch pacing:** do not call `SetTargetFPS(60)` alongside frame pacing and do not
  remove the frame-callback timeout fallback in `rcore_playos.c`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 68 — OpenXMB UI Kit and Design Tokens.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-68.md, playos-shell/AGENTS.md,
playos-shell/src/{screen_home.c,screen_users.c,shell_hud.c,render_util.c,login_design.h,ui_tokens.h,main.c},
include/shell.h and playos-memorymap/MODULES/shell/{architecture,restructure,issues}.md.

WORK ISOLATED: implement only in playos-shell (plus docs in playos-spec / playos-memorymap).
Every other repository is read-only reference. Close-out task S68-T5 is coordinator-owned — do
NOT do it.

DELIVERABLE: new src/xmb_tokens.h (XMB_* tokens + xmb_font_scale), pure src/xmb_layout.c/.h
(injected text widths) + tests/test_xmb_layout.c registered in CTest, and src/xmb_ui.c/.h
shared render helpers with per-screen presets; screen_home.c and screen_users.c no longer
duplicate glow/waves/backdrop/footer-item helpers (modal users_draw_hint_row stays local);
visual parity for Login/Home/Library at 1920x1080 on the ROG Ally under the reduce-motion/
masked-telemetry protocol; existing 11 suites plus the new suite pass; idle 1 fps and active
60 fps behaviour unchanged.

FIRST ACTIONS: git status/log in each repo; read the files above; capture baseline Ally
screenshots of login/home/library; extract tokens, layout and render helpers incrementally with
host builds/tests after each task; verify parity and performance on the Ally; update docs and
evidence.
```

---

## Decisions locked

1. **Three new files own OpenXMB:** `src/xmb_tokens.h` (palette + 1280×720 metrics +
   `xmb_font_scale()`), `src/xmb_layout.c/.h` (pure geometry, no Raylib), and
   `src/xmb_ui.c/.h` (render helpers over `render_util.c`). Migrate exactly the three
   consumers of `login_design.h` (`shell_hud.c`, `screen_home.c`, `screen_users.c`): move
   every `LD_*` palette/metric macro to `XMB_*` unchanged (same numeric values, names like
   `LD_BG_DEEP_R` → `XMB_BG_DEEP_R`, `LD_WAVE_*` → `XMB_WAVE_*`) and rename `ld_font_scale`
   → `xmb_font_scale`; delete `src/login_design.h`. `src/ui_tokens.h` stays untouched for
   classic screens until Sprint 72. No other repo/file includes `login_design.h`.
2. **Kit scope is the duplicated body chrome only, parameterised per screen:** shared
   glow-texture/ellipse/radial glow, wave ribbons, backdrop and footer-item rendering with
   explicit preset/parameter structs preserving the Home vs Users differences (wave count
   and params, particles, glow layers, footer gap, ring geometry, label colours/captions).
   `users_draw_hint_row`/`users_draw_hints` (modal-only) stay in `screen_users.c` this
   sprint; promote them later if Sprint 71 modals need them. `shell_hud.c` keeps the top
   bar/login capsule/brand/telemetry; screen-specific cards/hero/top-nav stay in their
   screens. Keep the public API small and named `xmb_*`.
3. **Pure layout rules with injected text widths:** `xmb_layout.c/.h` defines
   `struct xmb_rect` and pure geometry helpers taking plain scalars and **precomputed text
   widths** (no Raylib, no `struct playos_shell`, no font measurement, no I/O). Locked API:
   `xmb_footer_badge_width(u, badge_text_w, pill)` (pill = `badge_text_w + 16u`; circle =
   `XMB_HINT_CIRCLE*u`), `xmb_footer_item_width(u, badge_text_w, label_text_w, pill)`
   (`badge + 10u + label`), and
   `xmb_footer_layout_item(x, cy, u, badge_text_w, label_text_w, pill, &out)` returning
   `struct xmb_footer_item_layout { float badge_w, badge_cx, label_x, label_w, item_w; }`.
   `xmb_ui.c` computes widths with `render_text_width_face(RENDER_FONT_MONO, badge,
   xmb_font_scale(15,u))` / `(RENDER_FONT_BODY_MEDIUM, label, xmb_font_scale(17,u))` and
   calls these pure helpers. Tests cover pill/circle cases, item width, badge center and
   label x at `u=1.0` and `u=1.5` (1920×1080). CLI-style clamping helpers may be added if
   shared by both screens; do not move text measurement into pure code.
4. **Rendering ownership:** `xmb_ui.c` owns one lazy process-lifetime 256×256 radial glow
   texture (`GenImageGradientRadial` + `LoadTextureFromImage`), with `xmb_glow_ensure()` /
   `xmb_glow_texture()` and an optional `xmb_ui_unload()` reset hook for cleanup/tests.
   `xmb_draw_glow*` ensures the texture before use. It calls `render_util.c` wrappers and
   the existing face APIs; no new shader, no new GL path; Recovery/Installer never call the
   OpenXMB glow kit. Preserve current RGBA conversion/clamping and fragment parameters.
5. **Visual parity contract:** palette values, design metrics, wave counts/amplitudes/
   frequencies/colours, particle count, glow layer geometry/alphas, footer measurement,
   badge/ring primitives, segment counts and draw order do not change in this sprint. Compare
   using the deterministic protocol (reduce-motion frozen backdrop, settled animations,
   telemetry region masked); any difference outside that mask is a regression to fix, not a
   design improvement.
6. **Scope boundary:** no changes to `rcore_playos.c`, startup/pacing, audio, trusted IPC,
   screen navigation, library data or assets. Packaging only needs a rebuild/verification; no
   new image package or platform API change.

---

## Design

### `xmb_tokens.h`

```c
/* Palette (sRGB 0..1), moved verbatim from login_design.h. */
#define XMB_BG_DEEP_R ...        /* etc. */
/* 1280x720 design-space metrics */
#define XMB_SAFE_X 48.0f
#define XMB_CARD_W 192.0f
...
static inline float xmb_font_scale(float design_px, float u) { return design_px * u / 7.0f; }
```

Keep names close to the old `LD_*` so call sites move mechanically; `login_design.h` is
deleted rather than kept as a competing header.

### `xmb_layout.c` (pure, injected widths)

```c
struct xmb_rect { float x, y, w, h; };
struct xmb_footer_item_layout {
    float badge_w, badge_cx, label_x, label_w, item_w;
};

float xmb_footer_badge_width(float u, float badge_text_w, int pill);
float xmb_footer_item_width(float u, float badge_text_w, float label_text_w, int pill);
struct xmb_footer_item_layout xmb_footer_layout_item(float x, float cy, float u,
                                                     float badge_text_w,
                                                     float label_text_w, int pill);
```

No `render_text_width_face` call lives in `xmb_layout.c`; `xmb_ui.c` measures text once and
feeds widths in. Tests cover pill/circle badge width, item width, badge center and label x
for the 1280×720 reference (`u=1.0`) and 1920×1080 (`u=1.5`), plus zero/negative-width safety.

### `xmb_ui.c/.h` (render helpers + presets)

```c
struct xmb_backdrop_cfg {
    int   wave_count;        /* Home 12, Users 10 */
    float wave_base_frac;    /* 0.54 / 0.55 */
    float wave_spacing;      /* design px: Home 12, Users 13 */
    float wave_freq_a;                     /* 0.0031 / 0.0032 */
    float wave_freq_b_scale;               /* 0.5 / 0.55 (cos term second factor) */
    float wave_phase_mul;                  /* 0.7 / 0.65 */
    float wave_alpha_base, wave_alpha_step;/* 0.08/0.045 ; 0.10/0.05 */
    float wave_r, wave_g, wave_b;          /* cyan token vs wave token */
    int   wave_highlight;                  /* Home 5, Users 4 (2.2u stroke) */
    int   particle_count;                  /* Home 28, Users 0 */
    int   glow_layer_count;
    struct { float rx, ry, alpha; } glow_layers[2]; /* Home 2, Users 1 */
};
struct xmb_footer_item_cfg {
    int   pill;
    int   primary;
    int   ring_style;        /* 0 = Home (r-1.5b..r-0.5b), 1 = Users (inner r-b..r) */
    int   adaptive_segments; /* 0 = 32 (Home), 1 = clamp(32,192,r*1.1) (Users) */
    float label_r, label_g, label_b;
};
void xmb_glow_ensure(void);
Texture2D xmb_glow_texture(void);
void xmb_draw_glow_ellipse(float cx, float cy, float rx, float ry,
                           float r, float g, float b, float a);
void xmb_draw_glow(float cx, float cy, float radius,
                   float r, float g, float b, float a);
void xmb_draw_waves(struct playos_shell *s, float u,
                    const struct xmb_backdrop_cfg *cfg);
void xmb_draw_backdrop(struct playos_shell *s, float u,
                       const struct xmb_backdrop_cfg *cfg);
void xmb_draw_footer_item(float x, float cy, float u,
                          const char *badge, const char *label,
                          const struct xmb_footer_item_cfg *cfg);
```

`screen_home.c` and `screen_users.c` keep their own one-line preset constants (exact current
values) and footer caption loops/gaps; the shared kit owns the rendering primitives and
measurement. This preserves current visuals while removing duplicated implementations.

### Verification sequence

1. Baseline before edits on the Ally: enable Reduce Motion in Settings → Appearance (persisted
   setting on both baseline/after builds), capture Login/Home/Game Library via the same
   virtual-pad path after animations settle (`playos-dev shot`); also capture a normal-motion
   set for visual review.
2. After extraction: repeat the same capture path; mask the live telemetry capsule/clock
   region and diff with `image-inspect`/PIL (`playos-dev compare` if suitable); record the
   diff summary. Zero difference outside the mask (or documented GPU AA ≤1–2 colour levels on
   edges) is required.
3. `playos-dev profile` idle + scripted interaction: idle 1 fps / 0% CPU; active ~60 fps.
4. `ctest` 11 existing + new `xmb_layout` suite; rebuild target package and, if time allows,
   dev image (`make ally-build`) with screenshot spot check.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | `xmb_tokens.h`; `xmb_layout.c/.h` + `tests/test_xmb_layout.c`; `xmb_ui.c/.h` (preset structs/footer helpers/glow cache); refactor `screen_home.c`/`screen_users.c`/`shell_hud.c` token includes and duplicated helpers; remove `login_design.h`; CMake test registration |
| `playos-spec` | this sprint; Result at close-out; note in `playos-shell-spec.md` visual-system section if it names `login_design.h` |
| `playos-refdistro` | package/image rebuild verification and pins at close-out; no source change expected |
| `playos-memorymap` | close-out: update `MODULES/shell/{index,architecture,devquality,issues}.md` (SHELL-08 progress), STATUS |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S68-T1 | Add `src/xmb_tokens.h` (`XMB_*` palette/metrics + `xmb_font_scale` moved from `login_design.h`), migrate includes/usages in `shell_hud.c`/`screen_home.c`/`screen_users.c`, delete `login_design.h`; build + existing tests | `playos-shell` | not started |
| S68-T2 | Add pure `src/xmb_layout.c/.h` (`struct xmb_rect`, footer width/layout with injected text widths), `tests/test_xmb_layout.c`, register `xmb_layout` in CTest (`src/xmb_layout.c`, include `src`, `-Wall -Wextra`, `m` if needed) | `playos-shell` | not started |
| S68-T3 | Add `src/xmb_ui.c/.h` shared glow/waves/backdrop/footer-item render helpers with per-screen presets; refactor `screen_home.c`/`screen_users.c` to use them and delete duplicated glow/wave/backdrop/footer helpers (leave modal `users_draw_hint_row` local); remove warnings | `playos-shell` | not started |
| S68-T4 | Verify visual parity per deterministic protocol (Login/Home/Library 1080p, masked telemetry, reduce-motion backdrop) and idle/active perf on ROG Ally; update `playos-shell/AGENTS.md` visual-system notes and capture evidence | `playos-shell`, `playos-refdistro` | not started |
| S68-T5 | Close-out: Result write-up, pins, roadmap/SUMMARY status, memory-map pages, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `src/xmb_tokens.h`, `src/xmb_layout.c/.h`, `src/xmb_ui.c/.h` exist; `login_design.h` is
   removed; `grep -rnE '#include "login_design.h"|\bld_font_scale\(' src include tests` and
   a `\bLD_[A-Z0-9_]+` scan return no hits. In `screen_home.c`/`screen_users.c`, the duplicate
   helper definitions `home_glow_ensure`, `home_draw_glow_ellipse`, `home_draw_glow`,
   `home_draw_waves`, `home_draw_background`, `home_footer_label_width`,
   `home_footer_badge_width`, `home_footer_item_width`, `home_draw_footer_item` and their
   `users_*` equivalents are gone (screen-local preset constants/footer caption loops and
   the modal-only `users_draw_hint_row`/`users_draw_hints` may remain).
2. `tests/test_xmb_layout.c` exists and is registered; it covers pill/circle badge widths,
   item width, badge center and label x at `u=1.0` and `u=1.5` (plus zero/negative safety);
   `ctest --test-dir build` passes all 12 suites (11 existing + `xmb_layout`), clean build
   with zero new warnings.
3. Visual parity on the ROG Ally at 1920×1080: Login, Home and Game Library match the
   pre-sprint captures under the deterministic protocol (reduce-motion frozen backdrop,
   settled animations, live telemetry capsule masked; diff summary recorded) with no
   difference outside the mask except documented GPU MSAA edge noise; normal-motion shots
   show unchanged card scale/glow.
4. Idle and active performance on the Ally are not regressed: idle ~1 fps / 0% shell CPU;
   scripted active interaction averages ~60 fps (recorded in the Result).
5. No changes to `rcore_playos.c` pacing, assets paths, trusted IPC or platform API; target
   package links and runs on the Ally; Recovery/Installer do not call the OpenXMB kit.
6. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped; memory map pages updated.

---

## Test Strategy

- **Host (`ctest`):** new pure `xmb_layout` suite for geometry/clamping; all 11 existing
  suites (`library_view theme timezone settings gallery update_flow shader_compat
  layout_math hud_model icons perf_stats`) remain green; clean `-Wall -Wextra` build.
- **QEMU:** optional smoke — boot dev image to Login/Home to confirm the shared kit runs
  under the software/GL path without new asset/font failures (numbers not a perf gate).
- **On device (ROG Ally):** baseline/after captures for Login, Home and Game Library at
  1920×1080 using the deterministic protocol (reduce-motion frozen backdrop, masked live
  telemetry) plus normal-motion visual spot checks; virtual-pad navigation across
  cards/filters; idle and scripted-interaction `playos-dev profile`; confirm physical
  controller restored afterwards. Record screenshots + diff summaries; human aesthetic sign-off
  is not required for this structure-only sprint.

---

## Risks

| Risk | Mitigation |
|---|---|
| Subtle visual drift during extraction | Preserve per-screen presets (waves/glow/footer gaps/ring geometry); verbatim draw order; deterministic masked baseline/after comparison |
| Dynamic HUD/wave makes pixel diff fail spuriously | Reduce-motion frozen backdrop for capture; mask live telemetry capsule; record diff summary |
| Shared glow texture state breaks one screen | One lazy process-lifetime cache with ensure-before-use; optional unload hook; verify entering/leaving login/home doesn't blank glows |
| Pure layout cannot call Raylib text measurement | Inject text widths into pure geometry; keep a thin render wrapper for measured text |
| Perf regression from extra draw indirection | Keep helpers inline-friendly, no per-frame allocations; profile before/after on Ally |
| Device crash-loop on bad hot-swap | Host build/tests first; check `playos-dev logs` after deploy; know manual shell recovery env |
| Scope creep into redesign/Sprint 69+ | Decisions lock tokens/visuals; Library split is explicitly Sprint 69 |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (new files, ctest output, screenshot compare,
  Ally profile numbers).
- What was parked and why (`playos-memorymap/STATUS.md` must carry it too).
- What this changed in the specs.
