# Sprint 80 — Appearance Font Family Selector

**Goal:** Let the user choose the shell's UI font family from Settings → Appearance, next to
Text size, via a dropdown. Offer curated bundled families with readable weights on the ROG
Ally 7-inch 1080p panel and apply the choice live to every screen, persisted per profile.

**Primary outcome:** Appearance shows a `Font` row with the active family; A opens a dropdown
listing `PlayOS Default`, `Inter`, `Ubuntu`, and `IBM Plex Sans`. Selecting one reloads the
shell font faces immediately (no restart), persists `"font"` in the profile's
`settings.json`, and survives reboot/profile switch. Host tests and screen wiring stay green.

**Status:** implemented 2026-12-20 (host + Ally).

**Sequencing:** Follows [Sprint 79](Sprint-79.md) typography scale. Touches `playos-shell`
(settings store, Appearance UI, font registry, `render_util.c`, bundled IBM Plex assets) and
pins at close-out; no platform API, compositor, init or SDK changes.

## Design

- **Font registry (`src/shell_fonts.c/.h`, pure):** ordered descriptors `{id,label}`:
  - `default` — PlayOS Default (Stitch mix: Inter classic UI, Ubuntu body, Space Grotesk
    display, Space Mono telemetry).
  - `inter` — Inter Regular/SemiBold for UI/body/display; Space Mono telemetry.
  - `ubuntu` — Ubuntu Regular/Medium for UI/body/display; Space Mono telemetry.
  - `plex` — IBM Plex Sans Regular/Medium/SemiBold + IBM Plex Mono Regular.
- **Settings store (`src/settings.c`, `src/settings.h`):** per-profile `font` string (default
  `"default"`), validated against the registry, persisted in profile JSON, pushed into the
  registry on `settings_apply()`; unknown values fall back to default.
- **Font loading (`src/render_util.c`):** `render_font_init()` loads the active family;
  `render_font_sync_family()` (called from the main loop) compares `shell_font_id()` with the
  loaded family, unloads and reloads the face set when it changes. Missing family files fall
  back to the legacy Silkscreen assets so text never disappears.
- **Appearance UI (`src/screen_settings.c`):** new cursor row 12 `Font` drawn with a dropdown
  chevron; Left/Right cycles the family, A opens a four-item dropdown overlay; Up/Down moves
  the highlight, A selects/applies, B closes. State lives in `playos_shell`
  (`settings_font_open`, `settings_font_cursor`).
- **Assets:** `assets/fonts/IBMPlexSans-{Regular,Medium,SemiBold}.ttf`,
  `IBMPlexMono-Regular.ttf`, `LICENSE-IBMPlex.txt` (SIL OFL 1.1).

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Pure font registry (`shell_fonts.c/.h`), per-profile `font` setting, family-aware font loading/live reload, Appearance `Font` row and dropdown, bundled IBM Plex assets/licence, host tests |
| `playos-refdistro` | Rebuild the shell/rootfs and verify the Appearance dropdown on the Ally |
| `playos-memorymap` | Record the result, bump the shell pin, update `STATUS.md` evidence |

## Agent Task Breakdown

| Task | Deliverable | Repo | Status |
|---|---|---|---|
| S80-T1 | Pure font registry (`shell_fonts.c/.h`) with the 4 families | `playos-shell` | done |
| S80-T2 | Per-profile `font` setting persistence + validation + apply (`settings.c/.h`); host tests | `playos-shell` | done |
| S80-T3 | Family-aware font loading + live reload (`render_util.c`, main-loop sync) and bundled IBM Plex assets/license | `playos-shell` | done |
| S80-T4 | Appearance `Font` row + dropdown overlay + input handling | `playos-shell` | done |
| S80-T5 | Verify host ctest 19/19, Buildroot rebuild/hot-swap, Ally Appearance drop-down screenshots, font persistence | `playos-shell`/refdistro/memorymap | done |

## Acceptance Criteria (exit)

1. Appearance lists `Font` below `Text size`; A opens the dropdown, Up/Down chooses, A applies,
   B cancels.
2. Choosing `IBM Plex Sans`, `Inter` or `Ubuntu` reloads all text faces immediately and
   persists `"font":"<id>"` in the active profile store.
3. Invalid/missing font ids fall back to `default`; missing font files fall back face-by-face
   to the PlayOS Default faces, then bundled Silkscreen without blank text. Unavailable
   families are dimmed in the dropdown and rejected with a toast.
4. Settings/theme/layout tests remain green; no new compiler warnings.
