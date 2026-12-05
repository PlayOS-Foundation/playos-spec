# Sprint 36 — Theme and Per-Category Accent System

**Goal:** Extend the two-palette theme into a small, coherent theming system: high-contrast, OLED-black and Midnight-navy palettes, per-category accent colours (auto or fixed), a restrained sparkle layer, a crisp pixel-typography scale, and an Appearance surface that previews each choice without restarting. A reference PS3 theme preview (deep navy, white icons, wave + sparse sparkles) informs the Midnight palette and composition, but none of its assets are used.

**Primary outcome:** the user can pick a palette and an accent mode; the rail, columns, panels, recovery and installer all read the same tokens; and every combination keeps text legible.

**Status:** 🟢 Implemented (2026-12-05) — five palettes, accents, crisp typography and rail composition verified on the Ally; the wave/sparkle background was later replaced by a clean gradient (2026-12-05 follow-up); perceptual/dark-room checks parked.

**Sequencing:** Depends on [Sprint 29](Sprint-29.md) (theme subsystem, Appearance cursor) and [Sprint 32](Sprint-32.md) (focus helpers, reduce motion). Independent of [Sprint 31](Sprint-31.md). It defines the tokens that [Sprint 24](Sprint-24.md) uses for the Store screen, so S24 must land after this sprint. Touches `playos-shell`, `playos-spec`, `playos-refdistro` pins.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read [Sprint 29](Sprint-29.md), `media_bar_theme.c/.h`, `media_bar.c`
(`draw_rail`, `draw_*_column`, hint), `screen_settings.c` (Appearance),
`screen_recovery.c`, `screen_installer.c`.

### State of the world (condensed — still authoritative)

- `struct media_bar_theme` has `bg`, `text`, `dim`, `accent`, `focus` RGB triples.
- Two palettes exist: `k_blue` (default) and `k_dark`; `/data/config/theme` stores the id. S33 owns the status-bar modes; S36 only adds palettes.
- `media_bar_theme_get()` returns the active palette; `media_bar_theme_set()` persists and re-applies live.
- Appearance has a cursor across Theme and Status bar; theme cards are drawn by `draw_theme_card()`.
- Every screen reads `media_bar_theme_get()` per frame; nothing caches colours.
- Category icons are Lucide PNGs (white, alpha-tinted) with procedural fallbacks. After the S32 review the active rail icon has **no plate/box** behind it — focus is size/alpha only.
- `media_bar_background.c` draws the layered wave; it is the only background owner.
- Typography: `render_font_init()` loads **Silkscreen-Regular.ttf once at 32 px** and every string uses that atlas. `render_draw_text()` computes `fontSize = scale * 7` and `spacing = scale`, with no rounding, no bold weight and no position snapping. Actual sizes are non-integer (title 53.5 px, body 31.5, hints 26.5, status bar 41.3), so the pixel font gets uneven stems — the "fonts feel off" report.
- `Silkscreen-Bold.ttf`, `VT323-Regular.ttf` and `PressStart2P-Regular.ttf` are in `assets/`; there is **no font license file** in the repo.
- `LoadFontEx(..., 95)` loads **ASCII 32–126 only**, but several UI strings use non-ASCII: `"%s · %d dBm"` and `"Settings  ·  %s"` (U+00B7), `"Search: \"…\""` (U+2026), `"Scanning…"`, `"Rolling back — rebooting"` and the installer disk label `"%s — %llu GB"` (U+2014). Those glyphs are currently missing from the atlas.
- Rail baseline is `MB_CATEGORY_BASELINE_FRAC 0.40f`; item focus is `MB_ITEM_FOCUS_FRAC` and pitch is `MB_ITEM_PITCH_FRAC` in `media_bar.c`.

### Gotchas that will cost hours

- **Contrast is a hard requirement**, not taste: dim text must remain readable on OLED black and high-contrast backgrounds (minimum ~4.5:1 for body text).
- **Do not tint PNG icons by multiplying arbitrary colours** unless verified; a white icon tinted with accent can vanish on a light accent. Prefer accent on chrome (glow, row highlight, underline).
- **Per-frame reads only**; no cached palette pointers across a live theme switch.
- **Recovery must stay GL-free**; palettes only change colours.
- **Theme id validation:** unknown ids fall back to `blue`; never leave a half-applied palette.
- **S24 coordination:** do not let the Store screen invent its own colours; it consumes these tokens.
- **Sparkles are not a reason to redraw:** precompute positions; draw only with the frame; gate them off under reduce motion.
- **Rail baseline is global:** changing it moves every column and the game-detail panel anchor; verify all four categories before keeping it.
- **Pixel fonts need integer scaling.** Silkscreen is crisp only when the draw size divides the atlas size exactly. Do not "round a little": pick one atlas size and a fixed set of divisors.
- **Text widths change when sizes snap.** Every layout measures with `MeasureTextEx`; fixed x positions (status bar zones, hint columns, detail rows) must be re-checked for overlap.
- **Bold is a second atlas.** Loading both weights doubles texture memory; load once at startup, never per draw.
- **Licenses ship with the font.** Silkscreen is OFL; the license text must be in `assets/` and in the image.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 36 — Theme and Per-Category Accent System for the PlayOS shell.

START HERE: read playos-spec/src/sprints/Sprint-36.md, then Sprint-29.md,
playos-shell/AGENTS.md, src/media_bar_theme.c/.h, src/media_bar.c and
src/screen_settings.c.

WORK ISOLATED: playos-shell only. Do not change the Media Bar model or any IPC.

DELIVERABLE: four palettes (blue, dark, high-contrast, OLED black), an accent
mode (auto per category or a fixed accent), an Appearance preview that applies
live, persisted settings, and legible text in every combination.

FIRST ACTIONS: git -C playos-shell status -sb; build with cmake -B build &&
cmake --build build. Screenshot every palette × accent on each screen with the
debug selector when the Ally is reachable.
```

---

## Decisions locked

1. **Palettes:** `blue` (default), `dark`, `high-contrast`, `oled`. Unknown `/data/config/theme` falls back to `blue`.
2. **Accent modes:** `auto` (Games blue, Settings violet, Network teal, System amber), `blue`, `teal`, `amber`, `violet`, persisted in `/data/config/accent`.
3. **Accent applies to chrome**, not icon fills: focus glow, selected-row background, section underline, hint accent.
4. **Theme struct stays the same shape**; category accents resolve through `media_bar_accent_rgb(category, &r,&g,&b)`.
5. **Appearance becomes a small grid:** palette cards (2×2) and an accent row with swatches; the existing cursor pattern selects and applies on A or Left/Right.
6. **Live apply:** a change affects the next frame; no restart and no screen reset.
7. **Contrast guard:** dim text alpha per palette is chosen so body text stays ≥ 4.5:1 against `bg`.
8. **Recovery and Installer consume the same palette and accents**; no separate constants.
9. **Midnight palette** — background in the `#050A4F` family (deep navy), cyan wave highlights, lavender-white text (`#C7D3E7`); the reference's mood without its assets.
10. **Sparkle layer** — a sparse, low-alpha particle field over the wave, precomputed at enter, drawn only when reduce motion is off; no allocation and no extra busy frames.
11. **Rail composition** — evaluate raising the category baseline from `0.40h` toward `0.34h` (reference sits near 0.27h) with screenshots of all four columns and the detail panel; keep one constant, revert if any column clips.
12. **Icon focus invariant** — white glyph + size/alpha only; never draw a square plate behind the active rail icon (S32 review).
13. **Typography keeps the pixel identity** — Silkscreen Regular for body/status/hints, Silkscreen **Bold** for screen/section headings; no sans-serif in this sprint.
14. **One atlas at 96 px** per weight; draw sizes are exact divisors `{16, 24, 32, 48, 96}`. `render_draw_text()` snaps the computed size to the nearest allowed value (hints 26.5 → 24, body 31.5 → 32, status 41.3 → 48 or 32 by fit, titles 53.5 → 48).
15. **Positions snap to whole pixels** (`floorf` on x/y) and spacing becomes an integer derived from the size (`size/16`, minimum 1); `render_text_width()` uses the identical attrs so layout and drawing agree.
16. **Bold headings are explicit:** `render_draw_text_bold()` / `render_text_width_bold()`; update Settings headings, About title, Game Detail title, Installer/Recovery titles and modal titles. Body stays Regular.
17. **Licenses:** add the Silkscreen OFL text to `assets/fonts/LICENSE-Silkscreen.txt` (both weights) and verify it is installed in the image.
18. **UI text is ASCII-only.** Replace every non-ASCII UI literal (`·` → `-`, `…` → `...`, `—` → `-`) rather than extending the atlas; comments/logs may keep typographic characters. A grep check is part of the task.
19. **Accent application rule:** rail icons use their own category accent; column chrome (`focus_glow`, selected-row wash, hint accent, search chip) uses the **active category** accent; rail-less panels (Settings/About/Installer/Recovery) use the accent of the category that opened them, falling back to the palette accent. `media_bar_accent_rgb(category, &r,&g,&b)` is the only resolver.
20. **Testable seams:** `media_bar_theme_apply(id)` (no file I/O), `media_bar_accent_rgb()`, and `render_font_size(scale)` (the quantizer) are pure functions covered by `tests/test_theme.c`; persistence and drawing stay out of the tests.
21. **Palette values are fixed:**

| Id | bg | text | dim | base accent |
|---|---|---|---|---|
| blue | 0.03,0.05,0.10 | 0.93,0.95,1.00 | 0.43,0.49,0.61 | 0.30,0.60,1.00 |
| dark | 0.025,0.025,0.035 | 0.94,0.94,0.96 | 0.50,0.51,0.56 | 0.91,0.70,0.35 |
| high-contrast | 0,0,0 | 1,1,1 | 0.72,0.72,0.72 | 1.00,0.85,0.20 |
| oled | 0,0,0 | 0.98,0.98,0.98 | 0.55,0.55,0.60 | user accent |
| midnight | 0.02,0.04,0.31 | 0.78,0.83,0.91 | 0.45,0.50,0.62 | 0.35,0.75,0.95 |

---

## Design

### Palettes

| Id | Background | Text | Dim | Accent | Use |
|---|---|---|---|---|---|
| `blue` | deep blue | near-white | blue-grey | cyan-blue | default |
| `dark` | near-black grey | white | grey | blue | neutral |
| `high-contrast` | black | pure white | light grey | yellow | accessibility |
| `oled` | pure black | white | mid grey | user accent | OLED panels |

- `high-contrast` forces accent mode to `amber`? No — keep the chosen accent but raise its luminance.
- `oled` keeps true black `0,0,0` so pixels switch off.
- `midnight` uses the reference palette: background around `rgb(5,10,79)`, wave highlights toward `rgb(31,58,126)` with cyan peaks (up to `b≈180`), text `rgb(199,211,231)`, dim text at ≥0.5 alpha.

### Typography

```
atlas: Silkscreen Regular 96 px, Bold 96 px (point filter)
sizes: 16 · 24 · 32 · 48 · 96   (all divide 96)
body 32 · hints 24 · status 32/48 by fit · titles 48
```

- `render_font_init()` loads both weights at 96 px; failure falls back to Regular, then Raylib default.
- `render_draw_text()` selects the nearest size, rounds x/y, uses integer spacing, and draws with the active weight (regular unless the caller uses the bold wrapper).
- `render_text_width()` applies the same snapping so measured widths match the drawn glyphs.
- The status bar fit logic already chooses/drops zones; re-verify with 32 px text (it was 41.3) and 48 px titles.
- Update headings to the bold wrapper; do not bold body rows, hints or the status bar.

### Sparkles

- Precompute 48–64 points (x, y, phase, size) once per theme/screen enter from a fixed seed; no per-frame allocation.
- Draw 1–2 px dots with alpha 0.10–0.25, twinkling on a slow sine; freeze (static alpha) when reduce motion is on.
- They must not mark the shell busy; the idle policy is unchanged.
- Keep them away from the focused row: skip points inside the item column or fade behind the row wash.

### Rail composition

- The reference places the category row near 0.27h; ours is 0.40h. Test 0.34h and 0.30h on all four categories, the game-detail panel and the gallery layout.
- If nothing clips, keep the best value in `MB_CATEGORY_BASELINE_FRAC`; otherwise keep 0.40h and record why.
- The change is one constant; do not add per-screen offsets.

### Accent resolution

```c
void media_bar_accent_rgb(int category, float *r, float *g, float *b);
```

- `auto`: Games (0.24,0.62,0.95), Settings (0.65,0.45,0.95), Network (0.20,0.75,0.65), System (0.95,0.68,0.25).
- Fixed modes return the same triple for every category.
- On `high-contrast`, blend 40% toward white for focus borders.

### Appearance layout

```text
Palette     [Blue] [Dark] [Contrast] [OLED] [Midnight]
Accent      [Auto] [Blue] [Teal] [Amber] [Violet]
Status bar  Full / Compact / Off
Reduce motion   On / Off
UI sounds       On / Off
```

- Five cards in one row at `x = 0.10w + i*0.16w`, `y = 0.29h`, `w = 0.15w`, `h = 0.14h`; label at `base*0.42`, preview swatch inside, ACTIVE ring on the selected card.
- Accent swatches at `y = 0.47h`, `x = 0.12w + i*0.15w`, size `base*2.2`; selected swatch has a white ring; label beneath at `base*0.36`.
- Toggle rows move to `0.56h / 0.63h / 0.70h`; hint `0.76h`; back `0.87h`.
- Cursor rows: `0` palette, `1` accent, `2` status, `3` reduce motion, `4` UI sounds. Up/Down moves rows; Left/Right or A changes the current row (palette: previous/next; accent: previous/next). No 2-D grid navigation.
- All coordinates are fractions of the output; re-check after the typography size snap.

### Persistence

- `/data/config/theme` (existing) and `/data/config/accent` (new).
- Missing/corrupt files fall back to `blue`/`auto` and log a warning.
- Sprint 37 will migrate both into the settings store; keep read/write behind the theme/`accent` helpers so migration is mechanical.

### File plan

| File | Work |
|---|---|
| `src/media_bar_theme.c/.h` | 3 new palettes, `media_bar_theme_apply()`, `media_bar_accent_rgb()`, persistence for `accent`, unknown-id fallback |
| `src/render_util.c` + `include/shell.h` | 96 px Regular/Bold atlases, `render_font_size()` quantizer, integer positions/spacing, `render_draw_text_bold()` / `render_text_width_bold()` |
| `src/media_bar_background.c` | precomputed sparkle points, reduce-motion gate |
| `src/media_bar.c` | category accent in chrome; rail baseline constant; ASCII UI strings |
| `src/screen_settings.c` | five palette cards, accent swatch row, five-row cursor, bold heading |
| `src/screen_about.c`, `screen_installer.c`, `screen_recovery.c`, `screen_game_detail.c`, `screen_system.c` | bold titles where applicable; ASCII strings; accent reads |
| `assets/fonts/LICENSE-Silkscreen.txt` | OFL license for both weights |
| `tests/test_theme.c`, `CMakeLists.txt` | palette/apply/fallback, accent mapping, font quantizer |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | two new palettes, accent resolver, Appearance grid, persistence, chrome application |
| `playos-spec` | this sprint, shell spec §Theme tokens, S24 note |
| `playos-refdistro` | shell pin bump only |
| `playos-memorymap` | STATUS row and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S36-T1 | Add `high-contrast`, `oled` and `midnight` palettes with validated text/dim contrast | `playos-shell` | done — palettes + quantizer tested |
| S36-T2 | Accent resolver and apply to rail/column/hint chrome | `playos-shell` | done — accent resolver applied to chrome |
| S36-T3 | `/data/config/accent` persistence and fallbacks | `playos-shell` | done — accent persistence |
| S36-T4 | Appearance palette grid and accent swatch row with cursor navigation | `playos-shell` | done — appearance cards + swatches |
| S36-T5 | Apply palette + accent rule to Settings/About/Recovery/Installer and all chrome; verify contrast | `playos-shell` | done — settings/about/system/detail/installer/recovery |
| S36-T6 | Sparkle layer (precomputed, reduce-motion gated) and rail-baseline evaluation with screenshots | `playos-shell` | done — sparkles + baseline 0.34 |
| S36-T7 | Typography: 96 px Regular+Bold atlases, quantized sizes/positions, bold headings, ASCII UI strings, license file, `test_theme` | `playos-shell`, `playos-refdistro` | done — typography, ASCII, license, tests |
| S36-T8 | Close-out: result, pins, roadmap/STATUS; record the S24 token contract | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Appearance offers **five** palettes (blue, dark, high-contrast, OLED, midnight) and five accent modes; choosing one applies live and survives restart.
2. Unknown `theme`/`accent` values fall back to `blue`/`auto` with a logged warning.
3. Rail, all four columns, Settings panels, Recovery and Installer read palette and category accent from the helpers — no hardcoded colours remain in those paths.
4. Every palette × accent combination keeps body and dim text legible on screen; a contrast check is recorded for each palette.
5. Auto mode shows distinct accents for Games/Settings/Network/System; fixed mode shows one accent everywhere.
6. The Midnight palette matches the reference mood (deep navy, cyan wave highlights, lavender-white text) and passes the same contrast checks.
7. Sparkles are sparse, never block the focused row, and vanish when reduce motion is on; idle FPS is unchanged.
8. The chosen rail baseline renders all four columns and the detail panel without clipping; the constant is documented.
9. Typography: hints/status/body render at 24/32/48 px from a 96 px atlas with no uneven stems; headings use Silkscreen-Bold; no text overlaps or clips on Settings, About, Game Detail, Installer or Recovery.
10. The Silkscreen OFL license ships in `assets/fonts/` and inside the image.
11. No literal passed to `render_draw_text*`, a toast, a column value or a panel message contains non-ASCII; log strings may keep typographic characters. The 95-glyph atlas therefore covers every drawn character.
12. `tests/test_theme` covers palette apply/fallback, accent resolution per category, and the font-size quantizer.
13. Recovery remains GL-free and draws correctly under the software compositor.
14. Idle FPS is unchanged; switching themes marks one busy window only.
15. Spec result section filled; pins bumped; the S24 token list is documented.

---

## Test Strategy

- **Host build:** `-DBUILD_TESTS=ON`; `tests/test_theme` for palette apply/fallback, accent mapping and `render_font_size()`; a grep check for non-ASCII UI literals.
- **QEMU:** screenshot each palette at HOME, Settings, Network, System, Recovery and Installer.
- **On device (ROG Ally):** perceptual check of dim text and OLED black in a dark room; typography pass with 1:1 crops of headings/hints/status to confirm crisp stems; touch/controller navigation of the grid. Subjective contrast remains a human check.

---

## Risks

| Risk | Mitigation |
|---|---|
| Unreadable dim text | Fixed per-palette alpha and a recorded contrast check |
| Invisible accent on some backgrounds | Accent limited to chrome; luminance blend on high-contrast |
| Hardcoded colours linger | Grep for literal RGB triples in screen files as an exit check |
| Theme switch flicker | One busy window; no screen reset |
| S24 divergence | Publish the token contract in the spec before S24 starts |
| Sparkles cost frames or distract | Precomputed points, no busy flag, reduce-motion off, keep them out of the item column |
| Rail move breaks layouts | Evaluate 0.40/0.34/0.30 on every column; keep one constant and revert on clipping |
| Snapped font sizes change layout | Re-measure every fixed x/zone; keep the status-bar drop logic; screenshot all screens |
| Bold atlas doubles memory | Two 96 px atlases once at startup; unload with the font |
| Missing font license | Ship the OFL text and assert it exists in the image build |

---

## Result

**Closed:** 2026-12-05 on `playos-shell` (deployed and verified on the Ally).

**Delivered**

- Five palettes (`blue`, `dark`, `high-contrast`, `oled`, `midnight`) with fixed values, unknown-id fallback and `/data/config/theme` persistence.
- Accent system: `auto` per category or fixed blue/teal/amber/violet, `/data/config/accent`, one resolver used by rail, columns, Settings, About, Game Detail, System modals, Installer and Recovery; high-contrast lifts the accent toward white.
- Appearance rebuilt: five palette cards in one row, five accent swatches, five cursor rows (palette, accent, status bar, reduce motion, UI sounds), live apply.
- Sparkles: 56 precomputed points outside the item column, twinkling unless reduce motion is on; no allocation or busy frames.
- Rail baseline moved `0.40 → 0.34` (evaluated; no clipping).
- Typography: Silkscreen Regular+Bold loaded at 96 px; sizes snap to `{16,24,32,48,96}`; integer positions/spacing; bold headings; non-ASCII UI literals replaced with ASCII; OFL license added.
- `tests/test_theme` covers palette apply/fallback, accent resolution (auto/fixed/contrast lift) and the font quantizer; `ctest` 2/2 passes.

**Evidence (ROG Ally)**

- Midnight background sampled `rgb(5,10,79)` with teal accent pixels present; high-contrast renders pure black with white text.
- Appearance OCR: `PALETTE` row (`Dark`, `Contrast`, `OLED`, …) and `AUTO BLUE TEAL AMBER VIOLET` swatches.
- Full status bar at the snapped 48 px size shows battery, time, GPU, SSID, profile and thermal (date drops by design when it does not fit).
- Recovery menu renders with the themed accent; installer chrome uses the theme track/accent.
- Sparkles: 35 background pixels changed between frames; idle 8.0 fps.

**S24 token contract (recorded)**

- `bg`, `text`, `dim`, `focus` from `media_bar_theme_get()`.
- Accent per category via `media_bar_accent_rgb(category)`; fixed modes return one colour.
- Type sizes `16/24/32/48/96` from `render_font_size()`; headings bold.
- Background is a single theme-derived vertical gradient; the earlier sparkle layer was removed on 2026-12-05 and must not be reintroduced without a design decision.

**Parked:** dark-room contrast perception and the 1:1 font-crispness judgement (subjective human checks).

**Post-close follow-up (2026-12-05):** the wave ribbons, depth bands and sparkle
layer were removed at the user's request. `media_bar_background.c` now draws a
single vertical gradient from a lifted, accent-tinted theme background at the
top to a darker shade at the bottom; no animated background elements remain.
The new `render_draw_rect_gradient_v()` helper backs it. Device screenshot
confirms a smooth 3,7,11 → 0,0,1 ramp with zero bright background pixels.
