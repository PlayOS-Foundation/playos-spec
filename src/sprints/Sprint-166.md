# Sprint 166 — Device Localization and Accessibility Polish

**Goal:** Localize the device shell/OS UI (English baseline + German draft following the S150 web convention), verify and improve accessibility across screens (contrast, text scale, reduce motion, focus, screen-reader/eye-tracking sign-off) and finish the remaining input-feel polish (haptics/rumble tuning observation) without opening the separate input-service scope (S170).

**Primary outcome:** Shell strings come from per-locale JSON/C tables (`en` baseline + `de` draft) with a locale setting, locale-aware date/time/number formatting and an i18n parity checker; German renders core screens with per-key English fallback and correct font/OSK support (QWERTZ/umlauts); accessibility checks pass (automated contrast/text-scale/focus order, reduce-motion coverage) with documented manual sign-off; haptics/rumble feel checks are recorded or parked; new UI strings from S160/S162/S164/S165 use locale keys.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Touches `playos-shell`, `playos-refdistro` (`src/playos-overlay`/`playos-lvgl` OSK layouts + fonts/packages), `playos-spec`, `playos-memorymap`. No platform ABI change required; input-service remapping/rear buttons/gyro stay in optional S170.

**Sequencing:** Phase 3 of Lane V; depends on S150 web i18n convention (`playos-foundation/docs/web-i18n.md` for key/placeholder parity patterns), S130 game-asset locale convention, shipped S60/S115/S116 accessibility/palette work and S124 haptics; should land after S160/S164/S165 add strings (or those add stable keys). Runs before/parallel with S167/S168.
---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-60.md`, `Sprint-115.md`, `Sprint-116.md`, `Sprint-124.md`, `Sprint-130.md`; `playos-foundation/docs/web-i18n.md`; `playos-shell/src/screen_settings.c` (text_scale/reduce_motion/palette), `shell_theme.c`, `src/screen_*.c`; `playos-refdistro/src/playos-overlay` (with `playos-lvgl`) OSK/LVGL code (BGR pixel format gotcha G-032); `playos-refdistro` fonts packages; `playos-memorymap/STATUS.md` §Parked checks (#1 S32, #10 S60, #34 S144).

### State of the world (condensed — still authoritative)

- **Shell has partial accessibility settings:** `text_scale` (100/110/120) and `reduce_motion` exist in `screen_settings.c`; five palettes/accents exist (S36) with high-contrast/OLED human sign-off parked (S60); shell has no localization (`i18n`/locale strings absent in `playos-shell/src`), no language setting, and strings are inline English literals.
- **Web/game localization conventions exist:** S150 introduced per-surface JSON locale files with `en` baseline + `de` draft, placeholder/parity checkers and `?lang=`/localStorage; S130 defines game asset locale convention; the shell is a C99 static binary with raylib fonts (Space Grotesk/IBM Plex) packaged in refdistro.
- **OSK:** overlay OSK is LVGL (`playos-lvgl`), BGR pixel format gotcha G-032; S17 OSK text entry works through the broker; keyboard layouts/locale-specific characters (umlauts, QWERTZ) and font coverage are not addressed; parking check S35 OSK typing in library search.
- **Constants/UI strings:** most shell text is drawn through shared XMB/string helpers; inline strings sit in `screen_*.c`; UI dimensions are screen fractions; text scale is applied via `ui_metrics_set_text_scale`.

### Gotchas that will cost hours

- **Do not blow up raylib/UI metrics:** text can grow ~20–30% in German; check truncation/overflow across screens at 100/110/120% text scale and 360/1280-equivalent resolutions; use existing wrap/truncate helpers.
- **LVGL OSK is BGR:** adding keyboard layouts/diacritics must keep BGR/RGB channel handling correct (G-032); fonts must include German glyphs and stay within image size budgets.
- **C99/no dynamic allocation in hot paths:** locale lookup must not allocate per frame; load the active locale dictionary once at startup/settings change into a fixed table; precompile or parse at startup with bounded memory.
- **Parity checker must be authoritative:** mirror the S150 checker semantics (sorted keys, non-empty values, placeholder parity, `en.json` baseline, missing=error/extra=warning, duplicate JSON keys rejected) and run it in CI.
- **Strings stay English defaults in code:** if locale files fail to load, the shell must render English (never blank or key names); fallback per key to English.
- **Accessibility verification needs both automated and human checks:** contrast ratios can be computed in host tests; screen-reader/eye-tracking/panel inspection requires a recorded human pass — don't claim it from automation alone.
- **Defer input remapping to S170:** don't add a competing input config store here; only haptics/rumble feel checks and existing input behavior.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 166 — Device Localization and Accessibility Polish.

START HERE: read playos-spec/src/sprints/Sprint-166.md, S150 web-i18n conventions (playos-foundation/docs/web-i18n.md), S60/S115/S116/S124/S130 and the shell/OSK/font code.

WORK ISOLATED: implement in playos-shell and playos-refdistro (`src/playos-overlay`/`playos-lvgl` + fonts); close-out S166-T6 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: locale files + C loader/parity checker (en baseline + de draft), language/locale setting and date/time/number formatting, OSK layouts/fonts for German, automated+human accessibility pass with fixes, haptics/rumble feel checks recorded or parked, docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-refdistro status -sb, then read screen_settings.c, shell_theme, overlay OSK and web-i18n conventions.
```
---

## Decisions locked

1. **Locale file format:** `playos-shell/locales/{en,de}.json` (flat dotted keys, `_meta` with `status: community-draft` for de) matching the S150 conventions; a generator/loader builds a bounded C table; a stdlib checker (`playos-shell/tests/` or `tools/check-i18n.py` committed in the repo) validates parity/placeholders and scans source string keys.
2. **Selection and persistence:** locale follows the system/profile setting (`Settings → Language`, default from build/browser-less fallback `en`); timezone/date/time/number formats use the locale + existing timezone setting (S19); strings fall back per key to English when missing.
3. **OSK keyboard layouts:** support at least English QWERTY and German QWERTZ (umlauts ß/ä/ö/ü) via layout config in the overlay OSK; font subsets include required glyphs; keep BGR pipeline unchanged.
4. **Accessibility bar:** automated contrast ratio checks for palette foreground/background pairs (WCAG AA for text), text-scale coverage across all shell screens, focus order/labels tests, reduce-motion coverage; plus a documented manual pass (screen reader/eye tracking/high-contrast/OLED) recorded or explicitly parked.
5. **Scope boundary:** no input remapping/rear-button/multi-controller/gyro config here (S170); only haptics feel checks + existing input behavior.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Locale JSON files + C string table/loader + parity checker; replace inline strings with keys across screens; language setting; locale-aware date/time/number formatting; accessibility tests/fixes (contrast/text scale/focus/reduce motion). |
| `playos-refdistro` | `src/playos-overlay`/`playos-lvgl`: OSK layout config (QWERTY/QWERTZ + umlauts) and font glyph coverage; LVGL layout tests/screenshots; font subsets/packaging. |
| `playos-spec` | Shell localization/accessibility contract notes + Sprint 166 Result. |
| `playos-memorymap` | STATUS parked checks (S60/S144/S32/S124) + Result pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S166-T1 | Locale infrastructure: `playos-shell/locales/{en,de}.json`, C loader/string table, parity/placeholder/key-usage checker + CI, language setting persistence and English fallback | `playos-shell` | not started |
| S166-T2 | Extract and translate shell/OS core strings into en/de (de community draft), locale-aware date/time/number formatting; cover S160/S162/S164/S165 new strings | `playos-shell` | not started |
| S166-T3 | OSK layouts + fonts: QWERTZ/umlauts, glyph coverage/subsetting, BGR-safe rendering; tests/screenshots at text scales | `playos-refdistro` | not started |
| S166-T4 | Accessibility pass: automated contrast/text-scale/focus-order/reduce-motion checks + fixes; documented manual screen-reader/eye-tracking/high-contrast/OLED pass (recorded or parked) | `playos-shell, playos-spec` | not started |
| S166-T5 | Haptics/rumble feel verification (S124 parked human checks; bounded pulse tuning) + record or park results; docs | `playos-shell, playos-spec` | not started |
| S166-T6 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. `playos-shell/locales/{en,de}.json` exist with identical key/placeholder sets; parity checker runs in CI and fails on missing keys/placeholder mismatches; shell loads active locale with per-key English fallback and no runtime allocation per frame.
2. Changing language in Settings switches shell text (de draft shows German core screens, fallback English elsewhere) and persists; date/time/number formatting follows locale/timezone.
3. OSK offers QWERTZ with umlauts and renders correctly (no channel swap); fonts cover German glyphs within size budget; text at 100/110/120% does not overflow on core screens.
4. Automated accessibility checks pass (contrast/text-scale/focus/reduce-motion) and a documented manual pass is recorded or explicitly parked; no regressions in existing shell/overlay tests or visuals.
5. Haptics feel checks recorded or parked; docs/spec/STATUS/Result updated.

## Test Strategy

- **Host:** locale JSON/checker tests; shell host suites for strings/loader/formatting; contrast calculator/accessibility unit tests; overlay layout tests; font/subset checks.
- **Session/QEMU:** screenshots at text scales in en/de; OSK layout capture; visual regression where feasible; reduced-motion checks.
- **On device (ROG Ally):** physical touch/OSK typing with umlauts, haptics feel, high-contrast/OLED and screen-reader/eye-tracking manual pass recorded or parked.

## Risks
| Risk | Mitigation |
|---|---|
| German text overflow | Test text-scale × core screens; wrapping/truncation helpers; adjust column widths only via existing fraction layout |
| Locale loader memory/perf in C99 shell | Static/bounded tables loaded once; no per-frame allocation; measure frame budget |
| LVGL BGR/font pitfalls | Reuse G-032 guidance; verify channel order and glyph coverage in screenshots |
| Accessibility regressions across palettes | Automated contrast checks for every palette/accent; manual sign-off recorded |

## Result

Not yet — filled at close-out.
