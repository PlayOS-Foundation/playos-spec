# Sprint 36 — Theme and Per-Category Accent System

**Goal:** Extend the two-palette theme into a small, coherent theming system: high-contrast, OLED-black and Midnight-navy palettes, per-category accent colours (auto or fixed), a restrained sparkle layer, and an Appearance surface that previews each choice without restarting. A reference PS3 theme preview (deep navy, white icons, wave + sparse sparkles) informs the Midnight palette and composition, but none of its assets are used.

**Primary outcome:** the user can pick a palette and an accent mode; the rail, columns, panels, recovery and installer all read the same tokens; and every combination keeps text legible.

**Status:** 🟡 Specified (2026-12-04) — implementation not started.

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
Theme                        Accent
[Blue] [Dark] [High contrast]  [Auto] [Blue] [Teal] [Amber] [Violet]
[OLED] [Midnight]

Status bar: Full/Compact/Off     Reduce motion: On/Off
```

- Palette cards keep the preview swatch plus ACTIVE marker; lay the five cards out as a 3 + 2 grid so Midnight fits without scrolling.
- Accent swatches are filled circles/squares with the resolved colour; the selected swatch has a white ring.
- Selection order: palette grid → accent row → (existing rows).

### Persistence

- `/data/config/theme` (existing) and `/data/config/accent` (new).
- Missing/corrupt files fall back to `blue`/`auto` and log a warning.
- Sprint 37 will migrate both into the settings store; keep read/write behind the theme/`accent` helpers so migration is mechanical.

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
| S36-T1 | Add `high-contrast`, `oled` and `midnight` palettes with validated text/dim contrast | `playos-shell` | not started |
| S36-T2 | Accent resolver and apply to rail/column/hint chrome | `playos-shell` | not started |
| S36-T3 | `/data/config/accent` persistence and fallbacks | `playos-shell` | not started |
| S36-T4 | Appearance palette grid and accent swatch row with cursor navigation | `playos-shell` | not started |
| S36-T5 | Apply palette + accent to Settings panels, Recovery and Installer; verify contrast | `playos-shell` | not started |
| S36-T6 | Sparkle layer (precomputed, reduce-motion gated) and rail-baseline evaluation with screenshots | `playos-shell` | not started |
| S36-T7 | Close-out: result, pins, roadmap/STATUS; record the S24 token contract | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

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
9. Recovery remains GL-free and draws correctly under the software compositor.
10. Idle FPS is unchanged; switching themes marks one busy window only.
11. Spec result section filled; pins bumped; the S24 token list is documented.

---

## Test Strategy

- **Host build:** compile/link; unit-test palette lookup, unknown-id fallback and accent resolution.
- **QEMU:** screenshot each palette at HOME, Settings, Network, System, Recovery and Installer.
- **On device (ROG Ally):** perceptual check of dim text and OLED black in a dark room; touch/controller navigation of the grid. Subjective contrast remains a human check.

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

---

## Result

**Closed:** — (filled at close-out).
