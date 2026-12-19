# Sprint 74 — Shell Residual Polish and Warning Cleanup

**Goal:** Close the remaining low-risk polish and hygiene items found in the post-Sprint-73
shell review: bring the shared System/update/power modal onto the `shell_tokens.h`
typography/theme system, correct stale comments, and remove compiler warnings from the
shell's own sources so the next feature starts from a clean tree.

**Primary outcome:** `screen_system_draw_modal()` uses `ui_font_scale()` roles and
`shell_theme`/`ui_chrome` conventions instead of legacy `h / 240.0f * dpi_scale`; stale
Settings/Media Bar comments are accurate; the shell host build has zero warnings in its own
sources; all 16 host suites pass and the modal is visually verified on the Ally.

**Status:** 🟡 Specified (2026-12-19) — implementation not started.

**Sequencing:** Follows [Sprint 72](Sprint-72.md) (tokens/chrome convergence) and
[Sprint 73](Sprint-73.md) (PERF scene attribution and baseline hygiene). Touches
`playos-shell`, `playos-spec`, `playos-refdistro` (image verification/pins) and
`playos-memorymap` close-out. No behavior, flow, platform API, compositor, init, runtime,
raylib backend or SDK changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -2; done
```

Then read: this sprint, `playos-shell/AGENTS.md`, `playos-shell/src/shell_tokens.h`,
`src/screen_system.c` (`screen_system_draw_modal`), `src/ui_chrome.c/.h`,
`src/screen_installer.c` (header comment), `CMakeLists.txt`, and the warning list from a
clean build of `playos-shell`.

### State of the world (verified 2026-12-19, after Sprint 73)

- `shell_tokens.h` is the single token header (`XMB_*`, `UI_*`, semantic `SHELL_COLOR_*`);
  classic screens use `ui_font_scale(h, UI_FONT_*_FRAC)` and `shell_theme` colours.
- `screen_system_draw_modal()` in `src/screen_system.c` still computes
  `base = (float)h / 240.0f * s->dpi_scale` and uses ad-hoc scale expressions for the title,
  body, progress bar and footer text, while using `ui_glass_modal_backdrop` /
  `ui_glass_panel` and `shell_theme` colours. `screen_system_update_modal()` input logic and
  all modal states/timings remain unchanged.
- Warning cleanup targets from the normal `cmake --build build` output include
  format-truncation warnings in `screen_about.c`, `screen_recovery.c`, `screen_settings.c`
  and `main.c`, plus string-copy warnings in `screen_library.c` and `input.c`; confirm the
  exact list on the current tree.
- `screen_installer.c` still says it is reached from Settings; it is launched from
  System → Install PlayOS.

### Gotchas that will cost hours

- **No behavior or wording change.** Keep modal titles, body strings, button labels, A/B
  confirm/cancel semantics, progress bar behavior and error/retry phases identical; only
  typography/spacing and colour roles change.
- **Use the converged tokens.** Modal text uses `ui_font_scale(h, UI_FONT_DISPLAY/HEADER/
  BODY/META_FRAC)` and theme `shell_theme_get()` colours (or `SHELL_COLOR_*` for semantic
  states); do not reintroduce `h / 240.0f * dpi_scale` or raw colour triples in the modal.
- **Warnings:** remove only warnings from `playos-shell`'s own sources with bounded
  `snprintf`/explicit termination; preserve existing truncation semantics and buffer sizes.
  Do not suppress warnings globally or change CMake flags to hide them.
- **Do not touch loop/pacing, PERF formatting, navigation, assets, or production gating.**
  Recovery/Installer stay static/no-GL; keep `assets/media_bar/icons/` fallback as-is.
- **Verification:** host build zero warnings and 16/16 ctest; deploy to Ally and screenshot
  recovery/update/power modal states if practical; no real reboot/power action. QEMU boot
  smoke optional if image rebuilt.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 74 — Shell Residual Polish and Warning Cleanup.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-74.md,
playos-shell/AGENTS.md, playos-shell/src/{shell_tokens.h,screen_system.c,ui_chrome.c,
screen_installer.c,CMakeLists.txt} and run a clean host build to capture the current warning
list.

WORK ISOLATED: implement in playos-shell (modal typography, comments, warnings), docs in
playos-spec/playos-memorymap. Close-out task S74-T3 is coordinator-owned — do NOT do it.

DELIVERABLE: `screen_system_draw_modal()` migrated to `ui_font_scale`/`shell_theme`/`ui_chrome`
with unchanged modal text/flows; stale installer comment fixed; shell host build zero
warnings from its sources; 16/16 ctest green; Ally modal screenshot/OCR check; docs updated.

FIRST ACTIONS: git status/log; clean host build and record warnings; edit modal/comment/
warnings; rebuild/tests; deploy/verify modal on Ally if online; update docs/evidence.
```

---

## Decisions locked

1. **Modal convergence:** migrate `screen_system_draw_modal()` from legacy
   `h / 240.0f * dpi_scale` typography to `ui_font_scale(h, UI_FONT_DISPLAY_FRAC/HEADER_FRAC/
   BODY_FRAC/META_FRAC)` roles and `shell_theme`/`SHELL_COLOR_*` tokens; keep the existing
   glass modal helpers and all modal strings, input handling and update-flow phase behavior
   unchanged.
2. **Hygiene:** correct the stale `screen_installer.c` header comment and remove the
   remaining warnings from `playos-shell` source files using behavior-preserving bounded
   formatting/copy fixes; no global warning suppression or flag changes.
3. **Scope:** no changes to navigation, rendering features, PERF records/scenes, Settings
   tab behavior, Recovery/Installer static path, assets, platform API, compositor, init,
   runtime or raylib backend.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | `screen_system.c` modal typography/theme cleanup; stale comment in `screen_installer.c`; warning fixes in shell sources; host build/tests |
| `playos-spec` | this sprint; Result at close-out |
| `playos-refdistro` | optional image/package verification; pins at close-out |
| `playos-memorymap` | close-out status note if needed |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S74-T1 | Migrate `screen_system_draw_modal()` typography/colours to `shell_tokens.h`/`shell_theme`; verify modal states/flows | `playos-shell` | not started |
| S74-T2 | Fix stale installer comment and remove remaining shell build warnings without behavior changes | `playos-shell` | not started |
| S74-T3 | Verify host tests/zero warnings + Ally modal smoke; update docs/evidence and close-out Result | `playos-shell`, `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `screen_system_draw_modal()` has no `h / 240.0f * dpi_scale` or raw palette triples and
   uses `ui_font_scale` roles + theme/token colours; update/power modal titles, bodies,
   progress bars and A/B behavior are unchanged.
2. Stale comments in touched shell files are accurate; a clean host build reports zero
   warnings from `playos-shell` sources.
3. All 16 shell host suites pass; Ally modal screenshot/OCR smoke passes if device is
   available; no changes to PERF/scene records, pacing/idle, or navigation.
4. Spec Result filled; roadmap/SUMMARY memory-map notes updated at close-out.

---

## Test Strategy

- **Host (`ctest`):** clean configure/build; zero warnings from shell sources; 16/16 suites.
- **On device (ROG Ally):** trigger update-status/power confirm modal states (without
  confirming destructive actions), capture screenshot/OCR for title/body/footer; restore
  physical controller.
- **QEMU:** optional boot smoke if image is rebuilt; no hardware-specific acceptance claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Modal text changes size or clips | Use existing UI font roles and verify 1920×1080 screenshot/OCR; keep modal dimensions/text unchanged |
| Warning fixes alter truncation behavior | Use bounded `snprintf`/explicit NUL termination preserving existing buffer sizes and fallback strings |
| Scope creep into flows | Touch only modal rendering/comments/warnings; keep update/power logic intact |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with evidence (warning-free build, ctest, modal screenshot/OCR).
- What was parked and why (`playos-memorymap/STATUS.md` carries it too).
- What this changed in the specs.
