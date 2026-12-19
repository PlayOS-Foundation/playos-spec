# Sprint 72 — Classic Screens Token and Chrome Convergence

**Goal:** Finish the visual-system convergence started in Sprints 60/68/71: make one token
header (`shell_tokens.h`) the source of palette/typography/layout roles, make `shell_theme` the
single palette/accent registry consumed by Settings Appearance, restyle classic hint chrome to
the OpenXMB visual grammar, and move Settings, Game Detail, Gallery, About, Date & Time,
Recovery and Installer off ad-hoc scales/colours and onto shared tokens, chrome and background
helpers. Recovery and Installer stay flat and no-GL-safe while adopting the same palette and
typography roles.

**Primary outcome:** `screen_settings`, `screen_gallery`, `screen_game_detail`, `screen_about`,
`screen_time`, `screen_recovery` and `screen_installer` use `shell_tokens.h`, `shell_theme`,
`shell_background` and `ui_chrome` with no private palette table, ad-hoc `h/240*dpi_scale`
typography or hardcoded colour triples; the Settings Appearance tab reads its palette/accent
entries from `shell_theme`; classic hints use the converged monochrome outline badge style with
only `render_*` primitives; `xmb_tokens.h` and `ui_tokens.h` are gone; all functionality,
themes (blue/dark/high-contrast/oled/midnight), accent modes, status-bar modes and
reduce-motion behavior are preserved; host suites pass; all screens are verified at 1920×1080
on the Ally and Recovery/Installer remain GL-safe on QEMU.

**Status:** 🟡 Specified (2026-12-19) — implementation not started. Readiness-reviewed
2026-12-19 against the post-Sprint-71 `playos-shell` tree.

**Sequencing:** Depends on [Sprint 68](Sprint-68.md) (OpenXMB kit/tokens),
[Sprint 69](Sprint-69.md) (Home/Library split),
[Sprint 70](Sprint-70.md) (navigation/state/JSON) and
[Sprint 71](Sprint-71.md) (OpenXMB Network/System/Power, theme → `shell_theme`, background →
`shell_background`, dead Network panel removed). Gates [Sprint 73](Sprint-73.md) (stable scene
tagging) and any new Store/Media screen styling. Touches `playos-shell`, `playos-spec`,
`playos-memorymap`; `playos-refdistro` for package/image verification and pins. No changes to
platform API, compositor, init, runtime, raylib backend or samples.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-shell/AGENTS.md` visual-system section,
`src/{xmb_tokens.h,ui_tokens.h,ui_chrome.c,.h,layout_math.c,.h,ui_metrics.c,shell_hud.c,
shell_theme.c,.h,shell_background.c,.h,render_util.c,xmb_ui.c,.h}`, the classic screens
`screen_{settings,gallery,game_detail,about,time,recovery,installer}.c`, the OpenXMB screens
`screen_{home,users,library_view,network_view,system_view}.c`, `tests/{test_theme,
test_layout_math,test_xmb_layout,test_shell_state}.c`, and `playos-memorymap/MODULES/shell/*`.

### State of the world (verified 2026-12-19, after Sprint 71)

- **Two token headers exist; no `shell_tokens.h` yet.**
  - `src/xmb_tokens.h` holds the fixed OpenXMB palette (`XMB_*`), 1280×720 design metrics
    (`XMB_SAFE_X/Y`, `XMB_HINT_CIRCLE`, `XMB_CARD_*`, …) and `xmb_font_scale(design_px, u)`.
    Included by `screen_home.c`, `screen_users.c`, `screen_system_view.c`,
    `screen_network_view.c`, `screen_library_view.c`, `xmb_ui.h` (so `xmb_ui.c`),
    `xmb_layout.c`, `tests/test_xmb_layout.c`; `shell_hud.c` includes both headers.
  - `src/ui_tokens.h` holds classic fraction roles (`UI_TOP_HUD_FRAC`, `UI_SIDE_MARGIN_FRAC`,
    `UI_CARD_RADIUS_FRAC`, `UI_FONT_*_FRAC`, `UI_RAIL_*`, `UI_CONTENT_*`), plus
    `ui_clampf`, `ui_lerpf`, `ui_font_scale(h, frac)`. Included by `ui_chrome.c`,
    `shell_background.c`, `layout_math.c`, `main.c`, `shell_hud.c`, `screen_home.c`,
    `screen_users.c` and all seven classic screens; `tests/test_layout_math.c` includes it.
  - `ui_metrics.c` (`render_font_size` quantizer `{16,20,24,28,32,40,48,64,96}` and
    `render_font_spacing`) is tested in `test_theme.c` and remains unchanged in value.
- **Theme/background after S71:** `shell_theme.c/.h` owns palettes (`blue`, `dark`,
  `high-contrast`, `oled`, `midnight`), accent modes (`auto` + fixed), and
  `SHELL_THEME_SLOT_*`; `settings.c` persists `theme`/`accent`; `test_theme.c` and
  `test_settings.c` cover round-trips. `shell_background.c/.h` owns
  `shell_background_draw(s)` (themed backdrop; gradient-only for high-contrast/OLED, subdued
  for dark/midnight, waves only while busy/not reduce-motion) and
  `shell_background_static_draw(s)` (flat). `media_bar*` files and the old embedded Network
  panel are gone; Settings has exactly five tabs (Display, Audio, Power, Input, Appearance).
- **Current classic screens (already on `shell_background` + `ui_chrome` + `shell_theme`):**
  - `screen_settings.c` (806 lines): five tabs; uses `ui_header_draw`, `ui_glass_panel`,
    `ui_hint_bar_draw`, `shell_background_draw`, `shell_theme`; **duplicates palette and
    accent tables** in `draw_appearance_tab()` (`palettes[5]`, `accents[5]` at ~lines 607-627)
    that must match `shell_theme.c`; uses legacy `base = (float)h / 240.0f * s->dpi_scale`
    typography and scales (`base * 0.58/0.54/0.50/0.46/0.42/0.36`); theme-card active
    highlights use raw `1,1,1` white.
  - `screen_gallery.c` (1015 lines): grid/albums/viewer/move modals/confirm/OSK; uses
    `ui_glass_panel`, `ui_glass_modal_backdrop`, `ui_hint_bar_draw`, `ui_hint_row_draw`,
    `shell_background_draw`, `shell_theme`; still has legacy `base = h/240*dpi_scale` in
    `draw_grid`/`draw_viewer`, inline placeholder colour `0.10f, 0.12f, 0.18f` (~line 661),
    album badge scrim `0,0,0,0.66` (~line 676), OSK full-screen scrim `0,0,0,0.42` (~line 983).
    The viewer's black clear (`render_begin_frame(0,0,0,1)`) is intentional.
  - `screen_game_detail.c` (346 lines): already uses `ui_font_scale`/`ui_glass_panel`/
    `ui_chip_draw`/`ui_hint_bar_draw`/`shell_background_draw`/`shell_theme`; only leftover
    manual tint math for the icon fallback (`ar*0.20f, ag*0.24f, ab*0.34f`) and include swap.
  - `screen_about.c` (168 lines): already `ui_font_scale`/`ui_glass_panel`/`ui_header_draw`/
    `ui_hint_bar_draw`/`shell_background_draw`/`shell_theme`; include swap only + hint restyle.
  - `screen_time.c` (525 lines): uses `ui_header_draw`/`ui_glass_panel`/`ui_hint_bar_draw`/
    `shell_background_draw`/`shell_theme`; still uses `base = h/240*dpi_scale` (~393) and
    ad-hoc scales; some rows use `t->focus` highlight.
  - `screen_recovery.c` (524 lines): uses `shell_background_static_draw`, `ui_header_draw`,
    `ui_glass_panel`/`ui_glass_modal_backdrop`, `ui_hint_bar_draw`/`ui_hint_row_draw`,
    `shell_theme`; inline colours: log text `0.85f,0.85f,0.85f` (~257), confirm warning
    `0.9f,0.55f,0.55f`, progress track `0.16,0.16,0.20`, progress fill `0.85,0.40,0.35`.
    No `xmb_*`/glow/wave/texture calls.
  - `screen_installer.c` (625 lines): uses `shell_background_static_draw`, `ui_glass_panel`,
    `ui_hint_bar_draw`, `shell_theme`; no `ui_header_draw` (hand-draws title/subtitle), and
    uses literal scales (`title_scale 9.0`, `ls 5.0`, `ws 3.2`, `ms 3.6/3.2`, `ss 3.2`) and
    literal colours (error red `1,0.6,0.6`, warning/danger `1,0.45/0.55`, success green
    `0.5,1,0.5`, neutral `0.9/0.75/1.0`, selected yellow `1,0.75,0.2`).
- **Chrome divergence:** `ui_chrome.c` has one classic hint renderer with a filled bottom bar
  and `ui_hint_badge_rgb()` fixed badge colours (A green, B red, X blue, Y yellow);
  `xmb_ui.c` has separate `xmb_draw_home_footer()` and `xmb_draw_hint_row()` using circular
  outline badges/pills with no coloured fills. `ui_hint_bar_draw` and `ui_hint_row_draw`
  duplicate layout code inside `ui_chrome.c`; `ui_hint_badge_rgb` is used only by
  `ui_chrome.c` itself.
- **Other include-only modules:** `screen_system.c` (modal drawing, classic `h/240*dpi_scale`
  base), `screen_library.c`, `screen_library_view.c`, `screen_network_view.c`,
  `screen_system_view.c`, `shell_hud.c`, `main.c` use `ui_tokens.h`/`xmb_tokens.h`; update
  includes to `shell_tokens.h`; keep their layout/visual behavior unchanged except
  `ui_chrome` hints where they call them. `screen_library_view.c`/`xmb_ui.c`/`screen_users.c`/
  `screen_home.c`/`shell_icons.c`/`screen_gallery.c` have existing direct Raylib texture/ring
  calls (see Decision 7).
- **Recovery/Installer constraint:** these screens must keep using only `render_*` wrappers
  and `shell_background_static_draw(s)` — no `xmb_ui`/glow/wave textures, no `DrawRing`/
  `DrawCircleSector`/textures/shaders, no new GPU paths. The classic hint renderer they call
  (`ui_chrome.c`) is therefore limited to `render_*` primitives.
- **Direct Raylib boundary today:** `render_util.c` wraps primitive draws, but existing
  texture/ring code calls Raylib directly in `screen_gallery.c` (`DrawTexturePro`), `main.c`
  screenshot thumb, `xmb_ui.c` (`DrawCircleSector`/`DrawRing`/`DrawTexturePro`), `screen_home.c`
  (`DrawRing`), `screen_users.c` (`DrawCircleSector`/`DrawRing`), `shell_icons.c`,
  `screen_library.c`, `screen_library_view.c`, `cover_registry.c`. Sprint 72 does not rewrite
  these; new 2D primitive draws use `render_*`.
- **Tests (16 suites):** `library_view theme timezone settings gallery update_flow
  shader_compat layout_math xmb_layout library_model json_util shell_state home_model
  hud_model icons perf_stats`. `test_theme.c` includes `shell_theme.h`/`ui_metrics.h`;
  `test_layout_math.c` includes `ui_tokens.h`; `test_xmb_layout.c` includes `xmb_tokens.h`;
  `test_shell_state.c` covers S70/S71 state resets. No tests currently cover `ui_chrome`.
- **Verification tooling:** Buildroot Ally target shell is
  `playos-refdistro/output/ally/target/usr/bin/playos-shell` (re-`dirclean`/build
  `playos-shell` package); hot-swap via `playos-tools/tools/playos-dev/playos_dev.py deploy
  <binary> --assets <output/ally/target/usr/share/playos-shell/assets> --no-restart` then
  restart shell. Debug screen names include `settings`/`display`/`audio`/`power`/`input`/
  `appearance` (Settings tabs), `detail`, `about`, `gallery`, `recovery`, `installer`,
  `network`, `system`. Date & Time has no debug override name; reach it through System →
  Date & Time (do not add one in this sprint).
  QEMU scripts: `playos-refdistro/scripts/qemu-recovery-check.sh`,
  `scripts/qemu-install-check.sh` (and `make qemu-run` for boot smoke).
- **Loop/perf:** idle 1 fps/0% shell CPU, active ~60 fps, suspended 0% CPU; background phase
  advances only while busy (`s->bg_anim_time`).

### Gotchas that will cost hours

- **Do not reintroduce the Media Bar or a Settings Network tab.** S71 deleted
  `media_bar*`, the legacy Network panel and its `screen_network_*` presentation API;
  Settings is five tabs only and Network/System are OpenXMB screens. The S71 doc lines that
  mentioned the embedded panel are historical.
- **Typography convergence changes sizes; verify every screen.** Replace
  `base = h / 240.0f * s->dpi_scale` and literal scales in the seven classic screens with
  `ui_font_scale(h, UI_FONT_*_FRAC)` roles (Decision 4). Row heights/spacing must derive from
  the chosen role's rendered pixel size (`render_font_size(scale)`) and keep the same panel
  structure; capture screenshots at 1920×1080 for every tab/modal to catch clipping or
  overflow. Keep `dpi_scale` field/use for screens outside this sprint
  (`screen_users.c`, `screen_system.c` modal) unless intentionally migrated.
- **Palette values have one runtime source.** `shell_theme.c` owns the five palette structs
  and fixed accent colours; expose descriptors (Decision 2) and make Settings Appearance read
  labels/colours from them. Do not copy palette values into `shell_tokens.h` or a screen.
  Preserve palette order/labels (`Blue`, `Dark`, `Contrast`, `OLED`, `Midnight`) and accent
  order/labels (`Auto`, `Blue`, `Teal`, `Amber`, `Violet`), and `auto` resolving through
  `shell_accent_rgb(slot)`.
- **Hint style is deliberately changing.** Remove `ui_hint_badge_rgb` coloured fills; use the
  converged outline-circle/pill style (Decision 3). Keep `ui_hint_bar_draw` and
  `ui_hint_row_draw` signatures/`struct ui_hint` so call sites/labels stay unchanged. Use only
  `render_draw_circle_lines`/`render_draw_rect_rounded_lines`/`render_draw_text*`; never
  call `xmb_draw_hint_row`/`DrawRing`/`DrawCircleSector` from `ui_chrome.c` (Recovery/
  Installer safety).
- **Recovery/Installer no-GL guardrail:** keep `shell_background_static_draw(s)`, basic
  `render_*` primitives, `shell_tokens.h`/`shell_theme.h`/`shell_background.h`/`ui_chrome.h`/
  `layout_math.h` only. Do not include `xmb_ui.h`/`xmb_tokens.h`, load textures, call glow/
  wave helpers or add shaders. Verify `qemu-recovery-check.sh` and `qemu-install-check.sh`.
- **Token header merge must not rename values.** Fold `ui_tokens.h` and `xmb_tokens.h` into
  `shell_tokens.h` keeping all existing `UI_*` and `XMB_*` macro/inline names and values;
  delete the old headers and update every include (including `xmb_ui.h` and tests). Do not
  leave wrapper headers or duplicate constants.
- **Settings Appearance table is live.** Changing/removing `palettes`/`accents` tables must
  keep `shell_theme_apply(shell_theme_palette_at(i)->id)` / `shell_accent_apply(...)`
  behavior and the live theme/accent update on A/Left/Right identical. `test_theme.c` should
  assert descriptor order/values and active indices.
- **Semantic colours are limited to status roles.** Add `SHELL_COLOR_DANGER/SUCCESS/WARN/
  SURFACE/SCRIM` tokens in `shell_tokens.h` for installer/recovery/gallery literals and use
  theme `text`/`dim`/`focus`/`accent` for normal UI. Do not replace OpenXMB `XMB_*` palette
  values with theme palette values or vice versa; OpenXMB screens stay on `XMB_*`, classic
  screens use `shell_theme` + semantic tokens.
- **Status bar modes Off/Compact/Full:** classic layouts use `layout_math` top/hint insets;
  keep `ui_header_draw`/`layout_safe_area` behavior, including status-bar Off safe inset.
  Reduce-motion must continue to disable easing/scale without removing focus visibility;
  high-contrast/OLED backgrounds stay gradient-only.
- **Do not touch pacing/loop** (`platform_playos_set_frame_pacing`, `SetTargetFPS(0)`,
  `shell_wait_for_events`) or add `usleep` polling/continuous animation. Verify idle/active on
  Ally after restyle.
- **DEV DEPLOY trap:** restarting/killing the shell during crash loops exhausts init's
  5-restart limit; use `playos-dev deploy ... --no-restart` and a manual restart if needed;
  virtual pad needs `input attach` before shell restart and `input destroy` + physical pad
  restore afterwards. Never disconnect Ally Wi-Fi/SSH while verifying Network.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 72 — Classic Screens Token and Chrome Convergence.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-72.md,
playos-shell/AGENTS.md, playos-shell/src/{xmb_tokens.h,ui_tokens.h,ui_chrome.c,ui_chrome.h,
layout_math.c,ui_metrics.c,shell_hud.c,shell_theme.c,shell_theme.h,shell_background.c,
render_util.c,xmb_ui.c,xmb_ui.h}, src/screen_{settings,gallery,game_detail,about,time,
recovery,installer,home,users,library_view,network_view,system_view}.c, tests/test_theme.c
and playos-memorymap/MODULES/shell/*.

WORK ISOLATED: implement only in playos-shell (plus docs in playos-spec / playos-memorymap).
Close-out task S72-T5 is coordinator-owned — do NOT do it.

DELIVERABLE: one shell_tokens.h header (xmb_tokens.h + ui_tokens.h folded, old headers
deleted, all includes updated); shell_theme palette/accent descriptor API consumed by
Settings Appearance (no duplicate palette tables); semantic colour tokens; converged
theme-driven outline hint renderer in ui_chrome using render_* only (no xmb/DrawRing); the
seven classic screens migrated off h/240*dpi_scale/literal scales and hardcoded colour
triples onto UI_FONT roles/theme/semantic tokens while preserving layout, flows, labels,
themes/accent/status-bar/reduce-motion; Recovery/Installer static/no-GL-safe; tests updated
(16 suites green); Ally screenshot matrix and QEMU recovery/installer checks; idle/active
perf unchanged.

FIRST ACTIONS: git status/log; read files; create shell_tokens.h and migrate all includes/
tests; add shell_theme descriptors and migrate Settings Appearance; restyle ui_chrome hints
with primitive-only drawing; migrate classic screens one by one with screenshots;
verify Recovery/Installer static path; build/ctest; deploy/verify on Ally and QEMU; update
docs/evidence.
```

---

## Decisions locked

1. **Single token header (`src/shell_tokens.h`), existing symbol names preserved.**
   Create `shell_tokens.h` containing the union of `xmb_tokens.h` and `ui_tokens.h`:
   - OpenXMB fixed palette `XMB_*` and design-space metrics (`u = H/720`) + `xmb_font_scale`;
   - classic fractional roles `UI_*` (`UI_TOP_HUD_FRAC`, `UI_BOTTOM_HINT_FRAC`, `UI_SIDE_*`,
     `UI_CONTENT_*`, `UI_CARD_RADIUS_FRAC`, `UI_FONT_*_FRAC`, rail roles) + `ui_clampf`,
     `ui_lerpf`, `ui_font_scale`;
   - semantic status/colour constants `SHELL_COLOR_DANGER_{R,G,B}` (`1.00,0.45,0.45`),
     `SHELL_COLOR_SUCCESS_{R,G,B}` (`0.50,1.00,0.50`),
     `SHELL_COLOR_WARN_{R,G,B}` (`1.00,0.75,0.20`),
     `SHELL_COLOR_SURFACE_{R,G,B}` (`0.10,0.12,0.18`),
     `SHELL_COLOR_SCRIM_{R,G,B}` (`0,0,0`) and `SHELL_SCRIM_ALPHA` (`0.55f`);
   - a comment documenting the two geometry idioms: OpenXMB design units for `XMB_*`/Home/
     Library/Network/System/Users; classic fractions of output size for `UI_*`/classic panels.
   Delete `src/ui_tokens.h` and `src/xmb_tokens.h`. Update every include (including
   `xmb_ui.h`, `layout_math.c`, `xmb_layout.c`, `ui_chrome.c`, `shell_background.c`, all
   screens/`main.c`/`shell_hud.c`, and `tests/test_layout_math.c`/`tests/test_xmb_layout.c`)
   to `#include "shell_tokens.h"` once (remove duplicate includes in `screen_home.c`,
   `screen_users.c`, `shell_hud.c`). Values/names unchanged; no wrapper headers left.
2. **`shell_theme` is the single palette/accent registry.** Extend `shell_theme.h/.c`:
   ```c
   struct shell_palette_desc {
       const char *id;
       const char *label;
       struct shell_theme colors;
   };
   struct shell_accent_desc {
       const char *id;
       const char *label;
       int   is_auto;      /* 1 for "auto"; r/g/b unused */
       float r, g, b;
   };
   int shell_palette_count(void);
   const struct shell_palette_desc *shell_palette_at(int index);
   int shell_palette_index(void);
   int shell_accent_count(void);
   const struct shell_accent_desc *shell_accent_at(int index);
   int shell_accent_index(void);
   ```
   Move the five palette structs into an ordered descriptor table (`blue`/`Blue`,
   `dark`/`Dark`, `high-contrast`/`Contrast`, `oled`/`OLED`, `midnight`/`Midnight`) and the
   five accent entries (`auto`/`Auto`, `blue`/`Blue`, `teal`/`Teal`, `amber`/`Amber`,
   `violet`/`Violet`) into one ordered table; `shell_theme_get/id/apply`,
   `shell_accent_id/apply/rgb` and the Settings Appearance tab read these tables. Keep the
   exact existing colour values/order/labels and `auto` per-slot resolution
   (`SHELL_THEME_SLOT_*`) plus the high-contrast lift. Remove the local `palettes[5]`/
   `accents[5]` tables from `screen_settings.c`; draw cards/swatches by iterating the
   descriptors. Extend `test_theme.c` to assert counts, ids/labels, active index tracking and
   descriptor values agree with get/id/apply/accent.
3. **Converged classic hint chrome (no extra badge colours, no GL).** Rework `ui_chrome.c`
   hint drawing into one internal helper shared by `ui_hint_bar_draw` and
   `ui_hint_row_draw`, keeping their signatures and `struct ui_hint` unchanged:
   - remove `ui_hint_badge_rgb` from `ui_chrome.h/.c` (fixed green/red/blue/yellow fills are
     gone);
   - single-character badges (`A`, `B`, `X`, `Y`) draw as outline circles using
     `render_draw_circle_lines` with theme focus/dim colours; multi-character badges
     (`D-PAD`, `L/R`, `L1/R1`, `START`, `A/B`, `INFO`) draw as rounded outline pills using
     `render_draw_rect_rounded_lines`; labels use theme `text`/`dim`; no coloured fills;
   - `ui_hint_bar_draw` centers the row on the bottom hint band (`layout_hint_height`) with
     no full-width dark bar fill (OpenXMB floating grammar); `ui_hint_row_draw` draws the same
     row at the supplied `y`;
   - all drawing uses only `render_*` wrappers (`render_draw_circle_lines`,
     `render_draw_rect_rounded_lines`, `render_draw_text*`); no raylib `DrawRing`/
     `DrawCircleSector`/textures in `ui_chrome.c`. This keeps Recovery/Installer
     primitive-only safe. Text/badge colours use theme `text`/`dim`/`focus`.
   OpenXMB `xmb_draw_hint_row`/`xmb_draw_home_footer` keep their existing implementation
   (same visual grammar) and only change token includes.
4. **Typography roles for classic screens.** `ui_font_scale(h, UI_FONT_*_FRAC)` is the single
   classic typography helper. Migrate the seven classic screens off `base = h / 240.0f *
   s->dpi_scale` and literal scales:
   - use `UI_FONT_DISPLAY_FRAC` for large hero/confirm titles (Game Detail name, Installer
     stage title, Recovery confirm title), `UI_FONT_HEADER_FRAC` for section/modal headings
     and `ui_header_draw`, `UI_FONT_FOCUS_FRAC` for focused-row/primary values,
     `UI_FONT_BODY_FRAC` for normal labels/values/body copy, `UI_FONT_META_FRAC` for
     captions/status/secondary lines; derive row steps/padding from the rendered pixel size
     (`render_font_size(scale)`) so layout structure is preserved.
   - no `h / 240.0f * dpi_scale` expressions or raw numeric font scales remain in
     `screen_settings.c`, `screen_gallery.c`, `screen_game_detail.c`, `screen_about.c`,
     `screen_time.c`, `screen_recovery.c`, `screen_installer.c`.
   - `ui_metrics.c` quantizer/values stay unchanged; `render_util.c` faces/fallback loading
     stay unchanged. Screens outside the seven-screen list (`screen_users.c` modals,
     `screen_system.c` modal, `main.c` toast/empty state) only swap token includes and keep
     their current sizes.
5. **Classic screen colour migration.** Replace inline colours in the seven screens:
   - Settings: remove local palette/accent tables; theme-card active highlight and swatch
     rings use theme `focus`/`text` instead of raw white; slider track/bar use theme
     `dim`/`accent` (already mostly); all scale/base cleanup per Decision 4.
   - Game Detail: replace icon-fallback tint math with theme mixes/tokens; keep
     glass/chips/hints.
   - Gallery: placeholder cell background -> `SHELL_COLOR_SURFACE_*`; OSK scrim ->
     `ui_glass_modal_backdrop(w,h)` (or `SHELL_COLOR_SCRIM_*` + `SHELL_SCRIM_ALPHA`); album
     badge scrim -> `SHELL_COLOR_SCRIM_*` at existing 0.66 alpha; keep viewer's intentional
     black clear and texture draws; remove legacy `base` typography.
   - About: token include + hint restyle only; keep theme rows/glass.
   - Date & Time: remove legacy `base` typography; keep theme rows/glass/hints; ensure
     selection uses theme `focus`/accent.
   - Recovery: log text -> theme `text`/alpha; confirm warning and progress fill ->
     `SHELL_COLOR_DANGER_*`; progress track -> theme `dim`/surface; static backdrop and
     primitive-only rendering remain.
   - Installer: error/warning/danger text -> `SHELL_COLOR_DANGER_*`; success text ->
     `SHELL_COLOR_SUCCESS_*`; selection marker/row highlight -> theme accent/focus (no raw
     yellow); neutral text -> theme `text`/`dim`; use `ui_font_scale` roles and
     `ui_header_draw` or token-based title (preserve wording/layout); static backdrop and
     primitive-only rendering remain.
   No new `xmb_*`/glow/wave/texture calls in Recovery/Installer.
6. **Classic background/chrome reuse.** The seven screens keep `shell_background_draw(s)`
   (Settings/Gallery/GameDetail/About/Time) or `shell_background_static_draw(s)`
   (Recovery/Installer), `ui_chrome` glass/modal/chip/header/hint helpers, and
   `layout_math` safe-area/hint geometry. Do not add private background/hint/palette
   implementations; screen-specific layout stays in its screen.
7. **Direct Raylib boundary.** New primitive drawing in touched/new code goes through
   `render_util.c`. Existing direct Raylib calls for textures/rings
   (`screen_gallery.c`, `xmb_ui.c`, `screen_home.c`, `screen_users.c`, `shell_icons.c`,
   `screen_library.c`, `screen_library_view.c`, `cover_registry.c`, `main.c` thumbnail) are
   unchanged in this sprint. Recovery and Installer must not add any direct Raylib call.
8. **Scope boundary.** No changes to screen data/IPC/flows, no new screens (Network/System/
   Power are S71), no loop/pacing changes, no platform API/compositor/init/runtime/raylib
   backend changes; no asset renames. Keep existing wording, labels, modal/focus order,
   input mappings, theme/accent/status-bar/reduce-motion rules identical.

---

## Design

### Token header shape

```c
/* shell_tokens.h */
/* OpenXMB palette (fixed) */
#define XMB_BG_DEEP_R ...   /* all existing XMB_* values unchanged */
...
/* OpenXMB design metrics (1280×720 reference; u = H/720) */
#define XMB_SAFE_X 48.0f ...
static inline float xmb_font_scale(float design_px, float u);
/* Classic fractional roles (fractions of output size) */
#define UI_TOP_HUD_FRAC 0.060f ...
#define UI_FONT_BODY_FRAC 0.022f ...
static inline float ui_clampf(float v, float lo, float hi);
static inline float ui_lerpf(float a, float b, float t);
static inline float ui_font_scale(float h, float frac);
/* Semantic status/colour roles */
#define SHELL_COLOR_DANGER_R 1.00f ...
#define SHELL_COLOR_SUCCESS_R 0.50f ...
#define SHELL_COLOR_WARN_R 1.00f ...
#define SHELL_COLOR_SURFACE_R 0.10f ...
#define SHELL_COLOR_SCRIM_R 0.00f ...
#define SHELL_SCRIM_ALPHA 0.55f
```

`shell_tokens.h` has no Raylib dependency; `shell_theme.c` runtime palettes remain the only
dynamic theme palette source.

### Chrome migration pattern

- Classic screen draw: `render_begin_frame(theme bg)` → `shell_background_draw(s)` (or
  `shell_background_static_draw` for Recovery/Installer) → `ui_header_draw`/content using
  `shell_tokens.h` roles → `ui_chrome` panels/modals/chips/hints → HUD (main/`shell_hud`).
- No inline RGB triples in the seven classic screens except intentional material clears
  (gallery viewer black) and OpenXMB/theme palette tables in `shell_theme.c`.
- Settings Appearance cards/swatches use `shell_palette_at(i)` / `shell_accent_at(i)`.

### Screen checklist

1. Settings (5 tabs; Appearance palette/accent descriptors, live apply, brightness/volume/
   power/input/toggles, status-bar label, hints) — no Network tab.
2. Game Detail (metadata/actions/favorite/launch/back, chips, glass panels, hints).
3. Gallery (pages, viewer, albums modal/OSK/move/rename/delete confirm, scrims, hints).
4. About / Date & Time (info rows, clock status/sync/time-zone picker/manual edit, hints).
5. Recovery / Installer (static backdrop, confirms/hold bars/logs/steps; no-GL-safe).
6. Theme/status-bar/reduce-motion matrix: blue/dark/high-contrast/oled/midnight, accents
   auto/blue/teal/amber/violet, status bar Off/Compact/Full, reduce-motion on/off.

### Verification sequence

1. Host: configure `-DBUILD_TESTS=ON`, build with zero new warnings, run all 16 ctest suites;
   `grep` confirms no `ui_tokens.h`/`xmb_tokens.h`/`ui_hint_badge_rgb`/`h / 240.0f` in the
   seven classic screens and no `xmb_`/GL calls in Recovery/Installer.
2. QEMU: `make qemu-build` (or existing output), run `scripts/qemu-recovery-check.sh` and
   `scripts/qemu-install-check.sh`; confirm Recovery/Installer draw with static backdrop and
   no missing assets/fonts. If the QEMU image is stale, rebuild it before checking.
3. Ally: rebuild the Buildroot `playos-shell` package, deploy the target binary+assets
   (`playos_dev.py deploy ... --no-restart`), restart shell with virtual pad attached; drive
   Settings tabs, Game Detail, Gallery albums/viewer/confirm, About, Date/Time, Recovery/
   Installer via debug/config and normal navigation; capture screenshots for default blue,
   high-contrast, OLED, midnight/dark and reduce-motion; check idle 1 fps/0% CPU and active
   ~60 fps; destroy virtual pad and restart on physical controller.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Add `src/shell_tokens.h`; delete `src/xmb_tokens.h`/`src/ui_tokens.h`; update all includes/tests; extend `shell_theme` with palette/accent descriptor tables/API and update `settings.c`/`screen_settings.c`/`test_theme.c`; rework `ui_chrome` hint renderer and remove `ui_hint_badge_rgb`; migrate the seven classic screens to token roles/theme/semantic colours/primitive hints with no legacy base scaling; keep Recovery/Installer static/no-GL; update AGENTS/comments |
| `playos-spec` | this sprint; Result at close-out; update shell spec visual-system section/token names and note classic hint style |
| `playos-refdistro` | package/image rebuild verification (Ally), QEMU recovery/installer checks, pins at close-out; no source change expected |
| `playos-memorymap` | close-out: `MODULES/shell/{index,architecture,devquality,issues}.md` (SHELL-10 progress, visual system), STATUS |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S72-T1 | Create `shell_tokens.h` (merge `xmb_tokens.h` + `ui_tokens.h` + semantic colour tokens), delete old headers, update all includes/tests/callers; no visual change | `playos-shell` | not started |
| S72-T2 | Extend `shell_theme` with palette/accent descriptor tables/API; migrate Settings Appearance to descriptors; restyle `ui_chrome` hints to render-primitive outline style (remove `ui_hint_badge_rgb`); migrate Settings/Game Detail/About/Date & Time to token roles/theme/semantic colours and `ui_font_scale` (no legacy base scaling); verify flows | `playos-shell` | not started |
| S72-T3 | Migrate Gallery to converged tokens/theme/chrome (replace inline placeholder/scrim colours, legacy base scaling, keep albums/viewer/OSK/confirm intact and reduce-motion/no continuous animation) | `playos-shell` | not started |
| S72-T4 | Migrate Recovery and Installer to semantic/token colours and `ui_font_scale`, static backdrop and render-primitive hints only (no xmb/glow/wave/texture/direct Raylib calls); verify QEMU recovery/installer + no-GL safety | `playos-shell` | not started |
| S72-T5 | Full verification (host ctest, QEMU recovery/installer, Ally theme/status-bar/reduce-motion screenshot matrix and controller flows), perf check, docs/AGENTS, and close-out (Result, pins, roadmap/SUMMARY/memory-map updates) | `playos-shell`, `playos-refdistro`, `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `src/shell_tokens.h` is the only token header; `ui_tokens.h`/`xmb_tokens.h` are deleted
   with zero includes left; all existing `XMB_*`/`UI_*` values preserved; semantic
   `SHELL_COLOR_*`/`SHELL_SCRIM_ALPHA` tokens defined in it; tests updated and green.
2. `shell_theme` exposes palette/accent descriptor tables; Settings Appearance has no local
   palette/accent value tables and uses descriptors; palette/accent order/labels/values and
   live apply unchanged; `test_theme` covers descriptors and active indices.
3. `ui_chrome` has one shared classic hint renderer using `render_*` primitives only, with
   outline circle/pill badges and no coloured fills; `ui_hint_badge_rgb` removed;
   `ui_hint_bar_draw`/`ui_hint_row_draw` call sites and labels unchanged.
4. The seven classic screens contain no `h / 240.0f`/`dpi_scale` font scaling and no inline
   palette/colour triples beyond defined semantic/token/theme values; Settings/Game Detail/
   Gallery/About/Date & Time use shared chrome/background; all existing actions/labels/
   modals/flows behave unchanged.
5. Recovery and Installer use `shell_background_static_draw` + shared palette/type/semantic
   tokens + primitive `ui_chrome` hints only; no `xmb_*`/glow/wave/texture/direct Raylib
   calls; QEMU recovery/installer checks pass and no-GL safety is preserved.
6. Theme matrix verified on Ally at 1920×1080: blue/dark/high-contrast/oled/midnight + accent
   auto/fixed, status-bar Off/Compact/Full, reduce-motion; high-contrast/OLED backgrounds
   gradient-only; screenshots recorded.
7. Host 16 `ctest` suites pass (updated theme/layout/xmb/etc.); zero new warnings;
   idle 1 fps/0% shell CPU, active ~60 fps, suspended 0% CPU unchanged on Ally.
8. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped; memory-map pages updated.

---

## Test Strategy

- **Host (`ctest`):** all 16 suites; updated `theme` (palette/accent descriptors, active
  index, existing values), `layout_math`/`xmb_layout` includes switched to `shell_tokens.h`;
  `shell_state`, `hud_model`, `icons`, `settings` and model suites remain green; clean
  `-Wall -Wextra` build.
- **QEMU:** boot dev image; `scripts/qemu-recovery-check.sh` and
  `scripts/qemu-install-check.sh`; confirm Recovery/Installer static backdrop, primitives and
  no missing fonts/assets; if `output/qemu` is stale, rebuild (`make qemu-build`).
- **On device (ROG Ally):** debug/normal navigation covers all Settings tabs, Game Detail,
  Gallery albums/viewer/move/delete confirm, About, Date/Time picker/manual edit, Recovery/
  Installer where practical; screenshot matrix across themes/accent/status-bar/reduce-motion;
  idle/active perf profile; restore physical controller (destroy virtual pad, restart shell).

---

## Risks

| Risk | Mitigation |
|---|---|
| Typography role migration causes clipping/overflow | Convert per screen, derive row spacing from `render_font_size`, screenshot every tab/modal at 1920×1080; keep panel structure/wording |
| Palette descriptor refactor changes theme behavior | Preserve descriptor order/labels/values and auto slot logic; extend `test_theme`; verify live Appearance apply |
| Hint restyle changes layout/contrast | Keep `struct ui_hint`/call sites, use theme dim/focus/text; verify Off/Compact/Full and high-contrast/OLED |
| Recovery/Installer gain GL/raylib dependency | Explicit render_* only guardrail, no xmb_ui include, grep review + QEMU checks |
| Token header merge breaks includes/tests | Mechanical include switch, delete old headers, build/test after T1; update test includes |
| Settings duplication missed | Grep palette/accent literals and `palettes[`/`accents[`; descriptor-driven loop |
| Perf regression from extra abstraction | Helpers remain thin/no allocations; profile idle/active on Ally |
| Scope creep into flows/new screens | S72 convergence only; Network/System are S71; no data/IPC changes |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (token header diff, descriptor API,
  ctest output, Ally screenshot matrix, QEMU recovery/installer logs, profile numbers).
- What was parked and why (`playos-memorymap/STATUS.md` must carry it too).
- What this changed in the specs.
