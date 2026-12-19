# Sprint 74 — Shell Residual Polish and Warning Cleanup

**Goal:** Close the remaining low-risk polish and hygiene items found in the post-Sprint-73
shell review: bring the shared System/update/power modal onto the `shell_tokens.h`
typography/theme system, correct stale comments, and remove compiler warnings from the
shell's own sources so the next feature starts from a clean tree.

**Primary outcome:** `screen_system_draw_modal()` uses `ui_font_scale()` roles and
`shell_theme`/`ui_chrome` conventions instead of legacy `h / 240.0f * dpi_scale`; stale
Settings/Media Bar comments are accurate; the shell host build has zero warnings in its own
sources; all 16 host suites pass and the modal is visually verified on the Ally.

**Status:** ✅ Done (2026-12-19) — T1–T3 implemented; verified on host and ROG Ally. Readiness-reviewed 2026-12-19 against the post-Sprint-73 tree.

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
- Clean host build (`cmake --build build --clean-first`) reports 24 warnings; 23 are in
  `playos-shell` sources and 1 is in vendored raylib (`external/raylib/src/external/
  jar_mod.h`, out of scope). The 23 shell warnings are:
  - `gallery_scan.c`: 1 implicit declaration of `lstat` (line 231; the file lacks
    `_DEFAULT_SOURCE` even though it includes `<sys/stat.h>`) + 12 `-Wformat-truncation`
    (`snprintf` at lines 92, 167, 234).
  - `screen_library.c`: 4 `-Wstringop-truncation` (`strncpy` at lines 167, 170, 173, 178).
  - `screen_about.c`: 1 `-Wformat-truncation` (line 72 `snprintf` kernel string).
  - `screen_settings.c`: 1 `-Wformat-truncation` (line 232 `/dev/%s`).
  - `screen_recovery.c`: 2 `-Wformat-truncation` (lines 59, 62 `/data/log/%s` paths).
  - `main.c`: 1 `-Wformat-truncation` (line 1419 `game_id`).
  - `input.c`: 1 `-Wstringop-truncation` (line 273 `best_name`).
- `screen_system_draw_modal()` role targets: title `UI_FONT_DISPLAY_FRAC`, update body and
  confirm/footer `UI_FONT_BODY_FRAC`/`UI_FONT_META_FRAC` (match Recovery/Installer modals).
  Note that the current `base = h / 240 * dpi_scale` is roughly 2× larger on the Ally
  (`dpi_scale == 2.0`), so converged roles are intentionally smaller than today's modal
  text; verify on the 1920×1080 Ally screenshot/OCR that nothing clips or overlaps.
- `screen_installer.c` still says it is reached from Settings; it is launched from
  System → Install PlayOS.

### Gotchas that will cost hours

- **No behavior or wording change.** Keep modal titles, body strings, button labels, A/B
  confirm/cancel semantics, progress bar behavior and error/retry phases identical; only
  typography/spacing and colour roles change.
- **Use the converged tokens.** Modal text uses `ui_font_scale(h, UI_FONT_DISPLAY_FRAC)`
  for the title, `UI_FONT_BODY_FRAC` for the update body, and `UI_FONT_META_FRAC` for the
  confirm/footer line, with `shell_theme_get()` colours (or `SHELL_COLOR_*` for semantic
  states). Do not reintroduce `h / 240.0f * dpi_scale` or raw colour triples in the modal.
  `draw_progress_bar()` must use the theme text colour at 0.10 alpha for the track
  (`t->text_r/g/b, 0.10f`) and the accent colour for the fill. Replace `base * N` spacing
  with output-height fractions (keep panel `bw/bh/bx/by` geometry unchanged). Leave
  `ui_glass_modal_backdrop()` itself untouched.
- **Warnings:** remove only warnings from `playos-shell`'s own sources (the vendored raylib
  `jar_mod.h` warning is out of scope) with bounded `snprintf`/explicit termination;
  preserve existing truncation semantics and buffer sizes. `gallery_scan.c` needs
  `#define _DEFAULT_SOURCE 1` before its includes (with `<sys/stat.h>`) so C99 exposes
  `lstat()`, matching other shell files. Compiler may also raise `-Wformat-truncation` on
  `snprintf("%s", src)`; use precision-bounded formatting (`%.*s`) or an explicit bounded
  copy helper and keep NUL termination. Do not suppress warnings globally or change CMake
  flags to hide them.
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
   `h / 240.0f * dpi_scale` typography to `ui_font_scale` roles — title
   `UI_FONT_DISPLAY_FRAC`, update body `UI_FONT_BODY_FRAC`, confirm/footer
   `UI_FONT_META_FRAC` — and `shell_theme`/`SHELL_COLOR_*` tokens; progress-bar track uses
   `t->text_*` at 0.10 alpha; layout spacing derives from output-height fractions. Keep the
   existing glass modal helpers and all modal strings, input handling and update-flow phase
   behavior unchanged.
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
| S74-T1 | Migrate `screen_system_draw_modal()` typography/colours to `shell_tokens.h`/`shell_theme`; verify modal states/flows | `playos-shell` | done |
| S74-T2 | Fix stale installer comment and remove remaining shell build warnings without behavior changes | `playos-shell` | done |
| S74-T3 | Verify host tests/zero warnings + Ally modal smoke; update docs/evidence and close-out Result | `playos-shell`, `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `screen_system_draw_modal()` and `draw_progress_bar()` have no `h / 240.0f * dpi_scale`
   or raw palette triples and use `ui_font_scale` roles + theme/token colours; update/power
   modal titles, bodies, progress bars and A/B behavior are unchanged.
   (`ui_glass_modal_backdrop()` in `ui_chrome.c` is out of scope.)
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

**Closed:** 2026-12-19 on `playos-shell` `ba2e061`, plus the spec/refdistro-pin/memory-map
close-out commits.

- **Shipped:** `screen_system_draw_modal()` and `draw_progress_bar()` now use
  `ui_font_scale` roles (title `DISPLAY`, update body `BODY`, confirm/footer `META`),
  `shell_theme` colours (`t->text_*` track at 0.10 alpha, accent fill) and height-fraction
  layout spacing; panel geometry, strings, input and update-flow phases are unchanged.
  `screen_installer.c` header now says System → Install PlayOS. All 23 warnings in shell
  sources removed (gallery_scan `_DEFAULT_SOURCE` + bounded path join, precision-bounded
  copies in library/about/settings/recovery/main/input); vendored raylib `jar_mod.h`
  warning remains out of scope.
- **Evidence:** clean host build reports zero warnings in `playos-shell` sources; shell
  host ctest 16/16; spec check-sprints 88 docs 0 failures and mdbook clean; Buildroot
  `playos-shell-rebuild` succeeded; Ally hot-swap (`ba2e061…`, sha256 `a0d5388b…`) verified
  power-confirm and update-available modals visually (1920×1080 screenshots: title, body,
  footer clear, no clipping), virtual pad destroyed and shell restarted to the picker with
  debug-screen override removed.
- **Parked:** downloading/applying progress-bar state not driven live (would start a
  152.4 MB update); covered by unchanged renderer/update_flow host tests. QEMU image was
  not rebuilt for this shell-only change; full image rebuild remains release work.
- **Spec impact:** no contract or API change; sprint docs and roadmap G7 updated.
