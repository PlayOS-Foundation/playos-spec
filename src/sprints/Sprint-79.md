# Sprint 79 — Shell Typography Scale, Readable Small Type and Status HUD Icons

**Goal:** Make the shell legible on the 7-inch 1080p ROG Ally by fixing the two causes of tiny
text: the coarse font-size snap table that collapses small requests into 16 px, and the small
status telemetry icons/text. Ship a central typography scale with a per-user Text Size
preference (Compact / Standard / Large = 100 / 110 / 120%), a readable small-role floor, and
enlarged Wi-Fi/battery/telemetry content, without changing layout geometry or reintroducing
capsule fills/outlines.

**Primary outcome:** On the ROG Ally at 1920×1080, common small labels render at roughly
20–24 px instead of 16 px, the status HUD uses 28u icons and 18u text with a visibly larger
battery glyph, and Settings → Appearance exposes a working persisted Text Size option whose
default on handhelds is Standard (110%). Host tests, screen wiring check and the Ally
screenshot set pass.

**Status:** ✅ Done (2026-12-19) — T1–T5 implemented; verified on host and ROG Ally (`830a9f4`).

**Sequencing:** Follows [Sprint 78](Sprint-78.md) and the Settings hub/Login strip/Network
tab/removed-bottom-hints work on `playos-shell` (`040b0ff`). Touches `playos-shell` for implementation,
`playos-spec`/`playos-memorymap` for status, and `playos-refdistro` only for the shell pin
and rebuild at close-out. No platform API, IPC, compositor, init, runtime or SDK changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-memorymap playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, `playos-shell/AGENTS.md`,
`playos-shell/src/shell_tokens.h`, `playos-shell/src/ui_metrics.c`,
`playos-shell/src/render_util.c`, `playos-shell/src/shell_hud.c`,
`playos-shell/src/xmb_ui.c`, `playos-shell/src/screen_settings.c`,
`playos-shell/src/settings.c`/`include/settings.h`, and
`playos-shell/docs/stitch-screen-contract.md`.

### State of the world (verified 2026-12-19, after Settings hub `9642aac`)

- Typography has two idioms: OpenXMB screens call
  `xmb_font_scale(design_px, u)` where `u = output_height / 720` and
  `xmb_font_scale = design_px * u / 7`; classic screens call
  `ui_font_scale(height, frac)` with `UI_FONT_*_FRAC = 0.044 / 0.030 / 0.022 / 0.018 / 0.017`.
  Both feed `render_font_size(scale)` in `src/ui_metrics.c`, which multiplies by 7 and snaps
  to the 9-value table `{16, 20, 24, 28, 32, 40, 48, 64, 96}`.
- Consequence on the Ally (`u = 1.5`): design 11–12.5 px requests 16.5–18.75 and mostly lands
  on **16 px**; design 13–15 lands on 20–24 px. The snap table erases many small increases.
- Status telemetry (`src/shell_hud.c:shell_hud_draw_telemetry`, shared by
  `xmb_draw_topbar()` and `shell_hud_draw_login()`) uses `icon_sz = 22u`, text
  `xmb_font_scale(16u)`, `pill_h = 38u`, `gap = 16u`, `pad_x = 16u`. The battery glyph body is
  `0.78 × 0.46 × icon_sz` — about 15 px tall at 1080p; the Wi-Fi icon is 33 px.
- Per-user settings persist under `/data/profiles/<id>/settings/settings.json` via
  `src/settings.c`; `struct shell_settings` in `include/settings.h` carries theme, accent,
  status bar, reduce-motion and UI-sounds keys. `settings_apply()` is the one place where
  loaded values are pushed into shell state.
- Settings → Appearance (`draw_appearance_tab()` in `src/screen_settings.c`) currently has
  five rows (`settings_appearance_cursor` 0..4): Palette, Accent, Status bar, Reduce motion,
  UI sounds. Settings itself is now the Stitch 8-card hub with five detail areas; the
  capsule-free style is intentional (no pill fills/outlines around buttons/info bars; keep
  content cards/panels and primary filled action buttons).
- Bottom hint bars/footers are retired (`xmb_draw_hint_row`, `xmb_draw_home_footer`,
  `ui_hint_bar_draw`, `ui_hint_row_draw` are no-ops; `layout_hint_height() == 0`). Screens use
  the full height between the top chrome and the bottom safe margin; there is no bottom hint
  reservation to preserve when the typography grows.
- Host tests are 19 suites; `tests/test_theme.c` asserts the current 9-bucket snap
  (`render_font_size(7.65f) == 48`, etc.) and must be updated with the new quantizer.
  `tests/test_settings.c` covers settings persistence. `tools/check-screen-wiring.sh` is ctest
  `screen_wiring` and must stay green.

### Gotchas that will cost hours

- **The snap table hides scale changes.** Multiplying requested sizes by 1.10 is invisible for
  values that snap back to the same bucket. The quantizer change (T1) must land before the
  scale setting is judged.
- **Do not scale layout geometry.** Keeping `u` and card/panel geometry unchanged preserves
  every screen's layout; only text metrics and status HUD icons grow. Applying the multiplier
  to `u` would shrink available space and break the Stitch layouts.
- **Widths/heights must use the resolver.** Text measurement helpers
  (`render_text_width_face`, `render_text_width_bold`, `render_font_size`) all go through
  `render_font_size`; do not add ad-hoc font-size math that bypasses it or centering/clipping
  drifts.
- **Global resolver state leaks in tests.** The text-scale setter is process-global; default
  it to 1.0 and reset it in test teardown so `test_theme` is deterministic.
- **Capsule-free style stays.** Do not reintroduce pill fills/outlines around buttons, hints,
  status bars or info chips; selected top-nav items use bright white bold text.
- **Dev virtual pad steals physical input.** If you attach `playos-dev input attach` for Ally
  verification, always `input destroy` and restart the shell before handing the device back;
  confirm `/sys/class/input` has no `PlayOS Virtual Gamepad` and the log selects
  `Microsoft X-Box 360 pad`.
- **Ally is 1080p; QEMU/720p sees different buckets.** Verify both a 720p layout check
  (host/QEMU smoke) and the 1920×1080 Ally screenshots; the floor keeps 720p from shrinking.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 79 — Shell Typography Scale, Readable Small Type and Status HUD Icons.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-79.md — the complete,
agent-ready spec. Also read playos-shell/AGENTS.md, src/shell_tokens.h, src/ui_metrics.c,
src/render_util.c, src/shell_hud.c, src/xmb_ui.c, src/screen_settings.c, src/settings.c,
include/settings.h, tests/test_theme.c, tests/test_settings.c and
docs/stitch-screen-contract.md.

WORK ISOLATED: implement only in playos-shell. playos-spec, playos-refdistro and
playos-memorymap are read-only reference except the coordinator-owned close-out task S79-T5.

DELIVERABLE: a central typography resolver with a per-user Text Size setting
(Compact 100 / Standard 110 / Large 120%) defaulting to 110% on handheld/ROG and 100%
elsewhere; the coarse 9-bucket font snap replaced so small increases are visible; a readable
small-role floor; larger status HUD telemetry text and Wi-Fi/battery icons; Settings →
Appearance exposes Text Size and persists it; host tests and zero-warning build pass; Ally
screenshots show no clipped labels at the default 110%.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-shell log --oneline -3,
then read the files above. Commit per task. Run cmake --build build, ctest --test-dir build
--output-on-failure and bash tools/check-screen-wiring.sh . before finishing.
```

---

## Decisions locked

1. **Typography-only scale.** `text_scale` multiplies text resolution, not `u`, card sizes,
   row heights or hit targets. Layout geometry remains in `u`; text widths/heights are read
   back through the resolver so most reflow is automatic.
2. **Central resolver.** Add a process-global text scale to `ui_metrics.c` (for example
   `ui_metrics_set_text_scale(float)` / `ui_metrics_text_scale(void)`), default `1.0f`.
   `settings_apply()` sets it from the loaded per-user setting; tests reset it to `1.0f`.
3. **Quantizer.** Replace the 9-value snap with nearest-even integer quantization:
   `want = scale * 7.0f * text_scale`; `px = 2 * floor(want / 2 + 0.5)`; floor at `16 px`;
   no upper bucket. This keeps pixel sizes crisp, makes 110%/120% visibly different, and
   preserves the existing 16 px minimum at 720p.
4. **Small-role boost.** Add a continuous small-design boost inside `xmb_font_scale()`:
   for `design_px < 17.0f`, add `(17.0f - design_px) * 0.42f` before scaling. This lifts
   10–13 px design labels without touching headings ≥17 px and is continuous/monotonic.
   `ui_font_scale()` keeps its fractional roles; the text scale plus new quantizer already
   raises classic screens.
5. **Per-user Text Size setting.** Store an integer percent (`text_scale`: 100, 110 or 120)
   in the per-user settings JSON. Default is **110 on handheld/ROG** (model contains
   `ROG` or `Ally`) and **100 otherwise** when the key is absent; clamp loaded values to
   100–120. Settings → Appearance adds a sixth row `Text size` (Compact / Standard / Large)
   after UI sounds; L/R or A cycles it, applies immediately and persists.
6. **Status HUD growth.** In `shell_hud_draw_telemetry()` enlarge `icon_sz` 22u → 28u,
   text `xmb_font_scale(16u)` → `18u`, `pill_h` 38u → 42u, `pad_x` 16u → 18u, `gap`
   16u → 14u, separators 2u radius → 2.5u; battery body `0.78 × 0.46` → `0.88 × 0.56` and
   width factor 0.90 → 1.00. In `xmb_draw_topbar()` align the cluster to `pill_h = 42u`,
   settings button 38u → 42u, user pill 42u, avatar 28u → 30u, avatar icon 18u → 20u.
   Login uses the same telemetry helper and inherits the change.
7. **Capsule-free appearance is preserved.** No new pill outlines/fills; the larger status
   telemetry remains plain icons/text; primary action buttons keep their fill.

---

## Design

### Font-size resolution

```c
/* ui_metrics.c (global scale defaults to 1.0f) */
float want = scale * 7.0f * g_text_scale;
int px = (int)(want + 0.5f);
px = (px / 2) * 2;          /* nearest even; exact tie rounds up via +0.5 */
if (px < 16) px = 16;
return px;
```

Use `floorf(want * 0.5f + 0.5f) * 2` (or equivalent) so 16.5→16, 17.25→18, 18.75→18,
22.5→22? — implement the tie rule consistently and cover it in tests. Expected values at
1080p with Standard 110% and the small-role boost: design 11 → ~22 px, 12.5 → ~24 px,
13 → ~24–26 px, 17 → ~28 px, 34 → ~56 px. At 720p/100% the floor keeps the old 16 px
minimum for small text so QEMU does not get smaller.

### Settings and Appearance row

- `settings.h`: add `int text_scale;` (percent, 0 = unset while loading).
- `settings.c`: parse/write `"text_scale"`, apply default when absent based on
  `playos_system_device_model()` (`ROG`/`Ally` → 110, else 100), clamp 100..120; in
  `settings_apply()` call `ui_metrics_set_text_scale(s->text_scale / 100.0f)` before
  applying other shell state.
- `screen_settings.c`: extend `settings_appearance_cursor` max from 4 to 5; draw
  `Text size` with value `Compact` / `Standard` / `Large`; changing updates
  `s->text_scale`, calls the resolver immediately, marks settings dirty and saves. Keep
  existing five rows and their behavior unchanged.

### Status telemetry layout

Right-aligned computation stays driven by measured text widths and icon sizes. Check the
top bar at 1280×720 and 1920×1080: nav starts at the left safe margin; user pill and
settings button are positioned from the telemetry left edge, so growing the telemetry must
not overlap them. If necessary reduce inter-item gap before shrinking icons.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Typography resolver + quantizer + small-role boost; per-user Text Size persistence and Appearance row; enlarged telemetry icons/text/top-bar cluster; screen layout/clipping pass; tests and docs updates |
| `playos-spec` | This sprint; roadmap + SUMMARY registration; result section at close-out |
| `playos-refdistro` | Rebuild `playos-shell` via Buildroot and bump the shell pin at close-out |
| `playos-memorymap` | Status/pins/parked checks at close-out only |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S79-T1 | Done — Resolver: add text-scale global to `ui_metrics.c/.h`, nearest-even quantizer with 16 px floor, continuous small-role boost in `xmb_font_scale()`, update `test_theme` plus explicit 100/110/120 quantization tests | `playos-shell` | done |
| S79-T2 | Done — Setting: persist per-user `text_scale` (100/110/120, default 110 on ROG/Ally else 100, clamp), apply in `settings_apply()`, extend `test_settings`; add `Text size` row to Settings → Appearance with immediate apply + save | `playos-shell` | done |
| S79-T3 | Done — Status HUD: enlarge telemetry icon/text/pill/padding/battery body, align top-bar nav/user/settings cluster; verify Login + all XMB top bars at 1080p and 720p | `playos-shell` | done |
| S79-T4 | Done — Appearance pass: inspect Stitch-mapped screens at default 110% for clipped/overlapping labels (Login, Home, Library, Media, Store, Network tabs, Settings hub + detail, Splash); fix spacing or clipping, update `AGENTS.md`/`stitch-screen-contract.md` notes; ensure capsule-free style intact | `playos-shell` | done |
| S79-T5 | Done — Close-out: Buildroot rebuild + Ally deploy, capture 100/110/120 (default 110) screenshots for the Stitch album, run shell-scenes, record results, update spec Result/roadmap/pins/memory-map, restore normal picker and remove any virtual pad | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `render_font_size()` no longer uses the 9-value snap table: unit tests prove 110% and
   120% change representative sizes, the 16 px floor holds, and `render_font_spacing()`
   tracks the resulting size.
2. Small OpenXMB design labels (`1.0f < 17.0f`) receive the continuous boost and headings
   ≥17 design px do not; `test_theme` (and any new metrics assertions) pass with zero shell
   warnings.
3. Per-user `text_scale` is read/written in the profile settings JSON, defaults to 110 on
   the ROG Ally and 100 elsewhere when absent, clamps to 100–120, applies immediately in
   `settings_apply()`, and survives shell restart; `test_settings` covers default/load/save/
   clamp.
4. Settings → Appearance shows `Text size` (Compact / Standard / Large) as a sixth row;
   L/R or A cycles it and changes all text immediately without switching screens.
5. Status telemetry on the Ally renders 28u Wi-Fi/battery icons, 18u text and a battery
   body at least 0.88 × 0.56 × icon_sz; Login and XMB top bars have no overlap with the
   user/settings cluster at 1920×1080 and 1280×720.
6. Ally captures at default 110% for Login, Home, Game Library, Media, Store, Network
   (Overview/Wi-Fi/Downloads/Cloud & Remote), Settings hub/detail and Boot Splash show no
   clipped primary labels; 100% and 120% captures are recorded; the `Stitch` album is
   refreshed; normal picker restored and no virtual input device remains.
7. Existing capsule-free appearance is preserved; host ctest is green, `screen_wiring`
   passes, `shell-scenes` suite passes on the Ally; spec Result filled and
   `tools/check-sprints.sh`/`mdbook build` pass.

---

## Test Strategy

- **Host (`ctest`):** extend `test_theme` for quantizer/text-scale behavior and spacing;
  extend `test_settings` for default/load/save/clamp of `text_scale`; run
  `tools/check-screen-wiring.sh`; build with zero shell-source warnings.
- **Layout render check:** 1280×720 and 1920×1080 captures of Login, Settings hub, Network,
  Home and Store; inspect widths/clipping.
- **QEMU:** optional boot smoke to confirm 720p shell still starts and renders text at the
  16 px floor; full QEMU image not required for a shell-only change.
- **On device (ROG Ally):** Buildroot rebuild + hot-swap; verify default 110% persisted,
  cycle 100/110/120 in Settings → Appearance, capture screens, run `shell-scenes`; physical
  controller navigation spot-check; destroy any dev virtual pad before handback.

---

## Risks

| Risk | Mitigation |
|---|---|
| Larger text clips fixed-height cards/headers | Test all Stitch-mapped screens at 110 and 120; use existing clipped text helpers and adjust per-screen spacing only where needed; cap option at 120 |
| Quantizer change alters existing layout/test expectations | Update `test_theme` expected values; keep 16 px floor so 720p small text does not shrink; visual diff at 1080p/720p |
| Global font-scale leaks between tests | Default `1.0f` until `settings_apply`; provide reset in test teardown; document global state |
| Top-bar cluster overlaps at larger telemetry | Right-to-left measurements already drive layout; verify 1280×720 and 1920×1080; reduce gap before icon size if needed |
| Settings migration/default wrong on existing profiles | Absent key derives 110 on ROG/Ally else 100; clamp invalid; add persistence tests |
| Virtual pad left attached steals physical input | Always `playos-dev input destroy`, restart shell, confirm no `PlayOS Virtual Gamepad`, and verify `Microsoft X-Box 360 pad` in the log |
| Capsule-free style regresses during visual tuning | Keep pill outlines/fills removed; selected nav uses bright white bold text; review screenshots against current style |

---

## Result

**Closed:** 2026-12-19 on `playos-shell` `830a9f4`, plus the spec/refdistro/memory-map
close-out commits.

- **Shipped:** `ui_metrics.c/.h` now owns a process-global text scale
  (`ui_metrics_set_text_scale()`/`ui_metrics_text_scale()`) and nearest-even pixel
  quantization with a 16 px floor; `xmb_font_scale()` applies the continuous small-role
  boost `(17-d)*0.42` for design sizes below 17 px. Per-user `text_scale` (100/110/120,
  default 110 on ROG/Ally and 100 elsewhere, clamped) persists in the profile settings
  JSON and applies through `settings_apply()`; Settings → Appearance gained a `Text size`
  row (Compact / Standard / Large). Status telemetry uses 28u Wi-Fi/battery icons, 18u
  text, 42u pill and a 0.88 × 0.56 battery body; the top-bar nav/user/settings cluster
  aligns to 42u.
- **Evidence:** clean host build with zero shell-source warnings; ctest **19/19** including
  updated `test_theme` quantizer/scale assertions and `test_settings` default/persist/clamp
  coverage; `tools/check-screen-wiring.sh` OK. Buildroot `playos-shell-rebuild` succeeded;
  Ally hot-swap `252f77ea…` showed default Standard 110% across Login, Home, Game Library,
  Media, Store, Network/Wi-Fi, Settings hub and detail; Appearance cycled Compact/Standard/
  Large, persisted `"text_scale":110` after returning to Standard, and the Appearance
  screenshots at 100/110/120 were captured. Stitch album refreshed with all 11 default-110%
  screenshots; `shell-scenes` device suite `ok: true`; device restored to the normal picker
  with debug file removed and no virtual gamepad attached.
- **Parked:** QEMU 720p boot smoke was not run for this shell-only change (the 16 px floor
  and host tests cover the layout math); full image build not run.
- **Spec impact:** no platform API/ABI/protocol changes; `playos-shell/AGENTS.md` and
  `docs/stitch-screen-contract.md` updated for the S79 typography rules.
