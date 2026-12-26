# Sprint 115 — Dedicated Bluetooth Settings Area and Scrollable Settings Hub

**Goal:** Give Bluetooth its own Settings area instead of burying it inside Controller & Input,
and make the Settings hub scale past eight cards by turning the fixed 2×4 card grid into a
vertically scrolling grid that keeps the current card size and preview strip.

**Primary outcome:** the Settings hub shows nine cards including a **Bluetooth** card in a
4-column, vertically scrolling grid (focused card always visible, scroll indicator, fixed
preview strip); opening it gives a dedicated Bluetooth tab with adapter toggle, pairing flow
and paired-device list; Controller & Input returns to the read-only live input diagnostic.

**Status:** ✅ Done (2026-12-26) — implemented and verified on the ROG Ally (dev image `0.3.47`).

**Sequencing:** Follow-up to [Sprint 99](Sprint-99.md) (Bluetooth bridge + Settings → Input UI)
and [Sprint 114](Sprint-114.md) (System grid scrolling pattern). Independent of the
SDK/marketplace chain and the ROG Ally kernel lane; no kernel/Buildroot change. Touches
`playos-shell` (hub layout/model, new Settings tab, moved Bluetooth UI, tests), `playos-spec`
(close-out) and `playos-memorymap` (STATUS/pins); `playos-refdistro` only for the shell pin and
Ally dev image verification. No `playos-init`/`playos-runtime`/`playos-platform-api`/
`playos-bt` protocol change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-memorymap playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/sprints/Sprint-99.md` §Decisions 4/7 (Bluetooth UI contract),
`playos-spec/src/runtime-ipc.md` §Bluetooth control,
`playos-shell/AGENTS.md`,
`playos-shell/src/screen_settings.c` (hub draw/navigation, `draw_input_tab`,
`settings_input_update`, `settings_refresh_hw_caps`),
`playos-shell/src/screen_system_view.c` (S114 vertical scroll + scissor pattern),
`playos-shell/src/bt_model.c/.h` and `playos-shell/tests/test_bt_model.c`,
`playos-shell/include/shell.h` (`enum playos_settings_tab`, `struct playos_shell` settings
fields), `playos-shell/src/main.c` (Settings debug route and `screen_settings_wants_full_rate`),
and `playos-shell/src/screen_settings.c` `SETTINGS_HUB_CARDS` / `k_area_titles` /
`k_area_details` / `settings_area_tab` / `settings_hub_from_tab` / `settings_area_summary`.

### State of the world (condensed — still authoritative)

- **Settings hub today:** `SETTINGS_HUB_CARDS 8` in `src/screen_settings.c`, fixed 2×4 grid
  (4 columns × 2 rows) plus a preview strip below. `settings_draw_hub()` computes
  `card_w = (content_w - gap*3) / 4` and `card_h = (grid_h - gap) * 0.5`; there is no vertical
  scroll or clipping. Navigation in `screen_settings_update()` wraps `settings_hub_cursor`
  left/right by `% SETTINGS_HUB_CARDS`, up from card < 4 enters the topbar, and up/down jump by
  4 (`± SETTINGS_HUB_CARDS` wrap).
- **Hub card → target mapping today:** cards 0 Display & Video, 1 Appearance & Theme,
  2 Audio & Voice, 3 Controller & Input, 4 Performance & Power map to Settings tabs via
  `settings_area_tab()`; 5 Network opens `SCREEN_NETWORK`; 6 Storage & Saves shows a
  "coming soon" toast; 7 System & Updates opens `SCREEN_SYSTEM`.
- **Settings tabs today:** `enum playos_settings_tab` in `include/shell.h` is
  `DISPLAY, AUDIO, POWER, INPUT, APPEARANCE` (`COUNT = 5`). L1/R1 cycles tabs via
  `settings_select_tab()`. `settings_hub_from_tab()` maps tabs back to hub card indices.
  Debug routes in `main.c` map `display|audio|power|input|appearance` to
  `settings_pending_tab`; there is no `bluetooth` route yet.
- **Bluetooth UI today (S99):** lives in `screen_settings.c` inside Controller & Input:
  `settings_input_update()` + `draw_input_tab()` use `struct bt_status settings_bt`,
  `hw_cap_bluetooth`, `settings_input_cursor`, `settings_bt_pair_open`,
  `settings_bt_pair_cursor`, `settings_bt_status_valid`, `settings_bt_next_poll`,
  `settings_bt_confirm_addr/until`, `settings_bt_pair_notified`, `settings_bt_last_notified`,
  `settings_input_scroll`, and `bt_model.c/.h` (`bt_model_parse_status`,
  `bt_model_input_rows`, `bt_model_pair_row_count`, …). Rows: Bluetooth toggle (On/Off/Blocked),
  Pair controller (only when powered), paired device rows (A connect/disconnect, X forget with
  3 s confirm), plus the live input diagnostic below. Status is polled at 1 Hz through
  `playos_trusted_bt_status(-1, …)`; pairing/discovery results arrive in `BtStatusReport`.
  `screen_settings_wants_full_rate()` is true for `TAB_INPUT`.
- **Bluetooth backend is done and unchanged:** `playos-bt` bridge (`/run/playos/bt/bridge.sock`),
  init relay on `control.sock`, `libplayos-trusted` wrappers (`playos_trusted_bt_*`), device
  filter for input-class/HID devices only. `BtStatusReport` fields are documented in
  `runtime-ipc.md`; no new IPC is needed for this sprint.
- **Headset/audio scope:** BlueZ is built with HID/HOG only; A2DP/HFP/AVRCP audio plugins are
  disabled per [ADR-0007](../adr/ADR-0007-audio-stack.md). Discovery filters to input devices,
  so headsets are not listed or paired today. Do not enable audio plugins or promise headset
  audio in this sprint.
- **Scrolling reference:** `screen_system_view.c` (S114) implements
  `system_scroll_to_cursor()` + `render_begin_scissor()`/`render_end_scissor()` and
  section-aware navigation; its state is `struct shell_system_view_state` in
  `shell_screen_state.h`.
- **Icons:** `settings_draw_area_icon()` draws simple procedural glyphs per card index
  (display, palette, audio bars, games, power, network, storage, system). There is no dedicated
  Bluetooth glyph yet; add a simple procedural Bluetooth rune/icon in the same function.
- **Ally state:** dev image `0.3.44` (S100) is current; Bluetooth stack runs and the S99
  Settings → Input rows work. Real Bluetooth gamepad pairing remains owner-assisted/parked
  (see `playos-memorymap/STATUS.md` §Parked 22c).

### Gotchas that will cost hours

- **Renumbering hub cards breaks every index-keyed table.** `k_area_titles`,
  `k_area_details`, `settings_area_tab`, `settings_hub_from_tab`, `settings_area_summary`,
  `settings_draw_area_icon`, the hub activate block (`idx == 5` Network, `idx == 7` System),
  and `settings_hub_cursor == 4` power summary all use raw indices. Update all of them together
  and keep Network/Storage/System working after the shift; add a host test for the mapping.
- **Adding a Settings tab changes `SHELL_TAB_COUNT` assumptions.** Tab cycling
  (`(tab + 1) % TAB_COUNT`), `settings_select_tab` resets per-tab cursors,
  `settings_hub_from_tab`, `settings_area_tab`, the debug-route map in `main.c` and the hint
  switch in `screen_settings_draw` all need the new `SHELL_TAB_BLUETOOTH` case.
- **Hub scroll must clip.** Draw cards inside `render_begin_scissor(0, grid_top, width, grid_h)`
  and offset by `settings_hub_scroll`; without scissor the row below overlaps the fixed preview
  strip. Keep the preview strip and header outside the scissor region.
- **Do not shrink the cards to fit row 3.** The hub keeps 4 columns and the current two-row
  card height; the third row is reached by scrolling. Shrinking to 3×3 was rejected — titles and
  summaries already clip at 420-ish px cards and the handheld panel is 6.75″.
- **Scroll and cursor must stay in sync.** After any D-pad move and on enter/open, call the
  scroll-to-cursor clamp so the focused card is fully visible with a small margin; clamp the
  scroll to `[0, max(content_h - viewport_h, 0)]`. `settings_hub_cursor` must stay in
  `[0, SETTINGS_HUB_CARDS)`.
- **Topbar focus interaction:** existing behaviour enters the topbar from row 0 (`cursor < 4`).
  With row 3 added, up must *not* jump to the topbar from row 2; only from row 0. When the
  topbar is focused (`s->topbar_focus`), hub navigation is handled elsewhere in `main.c` —
  verify focus return keeps the same card and scroll.
- **Bluetooth tab state resets:** move the S99 reset block (`settings_input_reset` currently
  called on `TAB_INPUT`) to the new Bluetooth tab reset, and make `settings_select_tab()` /
  `settings_open_area()` / `screen_settings_enter()` reset the Bluetooth cursor, pairing view,
  scroll, confirm state and poll timer when entering `TAB_BLUETOOTH`, not when entering Input.
- **Controller & Input must not lose the live diagnostic.** Keep the Buttons/Left stick/Right
  stick rows and the "Live input diagnostic" note in `draw_input_tab`; remove only the
  Bluetooth rows/cursor. `screen_settings_wants_full_rate()` must stay true for `TAB_INPUT`
  (analog diagnostic) and for `TAB_BLUETOOTH` (pairing view/toasts).
- **Pairing view drawing currently calls `draw_toggle_row` with `settings_input_scroll`;**
  keep one scroll helper shared by the Bluetooth area/paired list/pairing list (rename to a
  settings-scoped helper) so the scroll clamp stays consistent with the new tab.
- **Host build include order:** `shell.h` now includes `bt_model.h` from `src/` (already on the
  shell include path); `bt_model` tests link `json_util.c`; new hub model tests must compile
  with `-Wall -Wextra` and zero new warnings.
- **No runtime/kernel/IPC changes:** do not touch `playos-bt`, init relay, trusted wrappers,
  `BtStatusReport` or the Ally kernel config. If a pairing bug needs protocol work, park it
  instead of widening this sprint.
- **Device testing:** use the virtual gamepad technique (unbind physical `1-2:1.0` xpad, attach
  playos-dev virtual input, restore afterwards) and remove `/data/config/shell-debug-screen`
  before the final reboot. Deploy the Buildroot target shell, not the host glibc binary.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 115 — Dedicated Bluetooth Settings Area and Scrollable Settings Hub.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-115.md, then
playos-spec/src/sprints/Sprint-99.md (Decisions 4/7), runtime-ipc.md §Bluetooth control,
playos-shell/AGENTS.md, playos-shell/src/screen_settings.c, screen_system_view.c,
bt_model.c/.h, include/shell.h and main.c.

WORK ISOLATED: implement only in playos-shell (settings hub grid/scroll/model, new
SHELL_TAB_BLUETOOTH Settings tab, move the S99 Bluetooth rows/pairing view out of Controller &
Input, tests). playos-spec and playos-memorymap are read-only except coordinator close-out
S115-T5. Do not change playos-bt/init/runtime/platform-api IPC, audio plugins, or the Ally
kernel config; do not add headset audio support.

DELIVERABLE: Settings hub shows 9 cards including Bluetooth in a 4-column vertically scrolling
grid with fixed preview strip, scissor clipping, scroll indicator, cursor/scroll sync and host
tests; Bluetooth card opens a dedicated Settings tab with toggle/On/Off/Blocked, Pair device
with bounded discovery view, paired-device rows (connect/disconnect, forget confirm),
unsupported state and 1 Hz poll, while Controller & Input returns to the read-only live
diagnostic with a pointer hint; L1/R1 cycles 6 tabs; debug route `bluetooth` works; host ctests
and screen wiring checker pass with zero new warnings; Ally screenshots verified.
```

---

## Decisions locked

1. **Dedicated Bluetooth area.** Add `SHELL_TAB_BLUETOOTH` to `enum playos_settings_tab`
   (order `DISPLAY, AUDIO, POWER, INPUT, BLUETOOTH, APPEARANCE`; `SHELL_TAB_COUNT = 6`).
   The hub gets a **Bluetooth** card; Controller & Input keeps only the read-only live input
   diagnostic plus a one-line hint pointing to Settings → Bluetooth. All S99 Bluetooth rows,
   pairing view, 1 Hz status poll and toasts move to the Bluetooth tab unchanged in behaviour.
2. **Hub card order (9 cards):** 0 Display & Video, 1 Appearance & Theme, 2 Audio & Voice,
   3 Controller & Input, 4 Bluetooth, 5 Performance & Power, 6 Network, 7 Storage & Saves,
   8 System & Updates. Hub-to-tab mapping: 0→DISPLAY, 1→APPEARANCE, 2→AUDIO, 3→INPUT,
   4→BLUETOOTH, 5→POWER; 6→`SCREEN_NETWORK`; 7→"coming soon" toast; 8→`SCREEN_SYSTEM`.
   `settings_hub_from_tab()` maps `BLUETOOTH`→4 and `POWER`→5. Add a simple procedural
   Bluetooth glyph in `settings_draw_area_icon()` (no new SVG asset required).
3. **Hub grid stays 4 columns × 2 visible rows with vertical scroll.** Keep the current card
   width/height and the fixed preview strip; compute `rows = ceil(SETTINGS_HUB_CARDS / 4) = 3`,
   `content_h = rows*card_h + (rows-1)*gap`, viewport = current grid height, and scroll the card
   grid with `render_begin_scissor` (pattern from `screen_system_view.c`). Add
   `float settings_hub_scroll` to shell state and a small scroll indicator (dots/bar at the
   grid's right edge) when `rows > 2`. Do not shrink cards to 3×3.
4. **Hub navigation:** left/right step `±1` wrapping across cards; up/down step `±4` (next/
   previous row) clamped to `[0, SETTINGS_HUB_CARDS)` (no wrap); up on row 0 enters the topbar;
   down on the last row stays; after each move (and on enter/open) scroll so the focused card is
   fully visible with a margin and clamp scroll to `[0, max(content_h - viewport_h, 0)]`.
   Preview strip always describes the focused card.
5. **Bluetooth tab content:** row 0 Bluetooth toggle (On/Off/Blocked when rfkill-blocked);
   row 1 Pair device (only when powered and not blocked); paired-device rows (A connect/
   disconnect, X forget with 3 s confirm); device/pairing list scrollable with scissor clipping;
   pairing view bounded 25 s titled "Searching for devices…" with discovered input devices
   (A pair, B cancel). Label the button **Pair device** and the search text **Searching for
   devices...** (keyboards/mice/controllers, not just controllers). When capability is false or
   `present` is false show a readable "Bluetooth is not available on this device" state and no
   actionable rows. Poll `BtStatus` at 1 Hz and keep the S99 toast/reason mappings.
6. **Input devices only; headsets are out of scope.** Do not enable BlueZ audio plugins, do not
   extend `playos-bt` filtering, and do not promise headset pairing. Show/record that audio
   devices (headsets) are not supported until a Bluetooth audio service exists (ADR-0007). The
   `Bt*` protocol, bridge, init relay, runtime wrappers and `BtStatusReport` stay unchanged.
7. **Full-rate policy:** `screen_settings_wants_full_rate()` returns true for `TAB_INPUT`
   (live diagnostic) and `TAB_BLUETOOTH` (pairing view/toasts); other tabs keep the existing
   idle policy.
8. **Tab/route wiring:** L1/R1 cycles all six tabs; `settings_select_tab`,
   `settings_open_area` and `screen_settings_enter` reset the correct per-tab cursor/pairing/
   scroll/poll state; the debug route list in `main.c` gains `bluetooth` (and keeps
   `display|audio|power|input|appearance`). `settings_hub_cursor == 4` power-summary special
   case and all index-keyed switches are updated for the new order (power moves to index 5).
9. **Testable split:** add a pure `src/settings_hub_model.c/.h` for card count, row/column for
   a card index, `±1`/`±4` navigation with clamp/wrap rules and scroll clamp/ensure-visible
   math; host-test it in `tests/test_settings_hub.c`. Extend `test_bt_model.c` if the Bluetooth
   row model gains a `no-adapter`/unsupported case. Keep `bt_model` parsing unchanged.
10. **No runtime/kernel/IPC change; shell-only image change.** `playos-init`,
    `playos-runtime`, `playos-platform-api`, `playos-bt` and
    `playos-refdistro/br2-external/board/ally/linux.config` are unchanged. Only the shell pin
    in `versions.lock` moves; rebuild the Ally dev image (expected version `0.3.45`) and verify
    on device; production image rebuild/lint is optional and parked if not run.

---

## Design

### Settings hub (`screen_settings.c` + `settings_hub_model.c`)

- `SETTINGS_HUB_CARDS 9`; card arrays extended (Bluetooth title "Bluetooth", detail
  "Pair controllers, keyboards and mice; see paired devices."); summary for Bluetooth comes
  from `s->settings_bt` state when valid (`On • 2 paired`, `Off`, `Blocked`, `Unavailable`,
  or `Searching…` when discovering/pairing) and falls back to "Bluetooth" when unsupported.
- `settings_draw_hub()` keeps the existing header/preview geometry: `card_w` from 4 columns,
  `card_h` from 2 visible rows; `grid_h` is the viewport; cards drawn inside
  `render_begin_scissor(0, grid_top, output_width, grid_h)` at
  `cy = grid_top + row * (card_h + gap) - settings_hub_scroll`; the preview strip stays at its
  current fixed y below the grid. Draw a scroll indicator when the third row exists.
- Navigation: `settings_hub_move(cursor, dx, dy, count)` in the pure model for tests; in
  `screen_settings_update()` call it for D-pad left/right/up/down, enter topbar only when row 0
  and up, then scroll-to-cursor. The model also provides `hub_card_row(index)`,
  `hub_card_col(index)` and `hub_scroll_for(cursor, scroll, viewport_h, card_h, gap, rows)`.
- Existing `settings_area_summary()` gains a `case 4` (Bluetooth) and `POWER` moves to 5;
  `settings_draw_area_icon()` gets the Bluetooth glyph at case 4, power 5, network 6,
  storage 7, system 8 (update the switch labels/comments accordingly).

### Bluetooth tab

- Extract the S99 update/draw into `settings_bluetooth_update()` and `draw_bluetooth_tab()`
  (same file or a new `settings_bluetooth.c` with shared layout helpers passed in), reusing
  `draw_toggle_row`, `draw_info` and a renamed shared scroll helper. The tab keeps:
  toggle row, Pair device row, paired rows, pairing view, 1 Hz poll, toasts, confirm-forget,
  hidden/unavailable state, and the existing `settings_input_scroll` field (or rename to
  `settings_bt_scroll`; update reset/rules).
- `draw_input_tab()` returns to the pre-S99 read-only diagnostic: Buttons, Left stick,
  Right stick, "Live input diagnostic; animations keep full rate.", plus a small hint line:
  "Bluetooth devices are managed in Settings -> Bluetooth." No cursor, no Bluetooth rows.
- Reset helper: rename/rescope `settings_input_reset()` to reset the Bluetooth state on
  entering `TAB_BLUETOOTH` (cursor, pair view, scroll, confirm, poll timer, status cache) and
  leave `settings_img`/input state alone.

### Tab/debug wiring

- `enum playos_settings_tab`: insert `SHELL_TAB_BLUETOOTH` after `SHELL_TAB_INPUT`.
- `main.c` debug route: accept `bluetooth` and map to `SHELL_TAB_BLUETOOTH`; keep the existing
  route names.
- Hint switch in `screen_settings_draw()`: add `TAB_BLUETOOTH` (pairing view: A Pair / B Cancel;
  list: A Change / X Forget / B Back) and keep `TAB_INPUT` D-PAD/hint minimal.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | New `settings_hub_model.c/.h` + hub scrolling/clipping/indicator/navigation; 9-card order + mappings; new `SHELL_TAB_BLUETOOTH` tab with moved S99 Bluetooth UI (Pair device, pairing view, unavailable state, 1 Hz poll); Controller & Input back to diagnostics + hint; debug route; host tests (`test_settings_hub`, bt_model coverage) |
| `playos-spec` | Close-out Result, roadmap/sprint status; update shell-related notes if needed |
| `playos-memorymap` | Close-out STATUS row/evidence, pins, parked checks |
| `playos-refdistro` | Shell pin bump for the rebuilt Ally dev image; image verification only (no kernel/config change) |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S115-T1 | Add pure `settings_hub_model` (9-card order, row/col, ±1 wrap / ±4 clamp nav, scroll clamp/ensure-visible) + host tests; refactor `SETTINGS_HUB_CARDS` to 9 with Bluetooth card, mappings, icon/summary, 4-col scrolling grid with scissor clipping, scroll indicator and synced cursor/preview | `playos-shell` | done |
| S115-T2 | Add `SHELL_TAB_BLUETOOTH`, tab/debug-route/hint wiring; move S99 Bluetooth rows/pairing view/poll/toasts into dedicated Bluetooth tab with scroll and "not available" state; restore Controller & Input to read-only diagnostics + hint; reset rules | `playos-shell` | done |
| S115-T3 | Host tests and checks: `test_settings_hub`, extend `bt_model` tests for unhidden/unavailable mapping, zero new shell warnings, `tools/check-screen-wiring.sh`, full shell `ctest` | `playos-shell` | done |
| S115-T4 | Build Ally dev image with the new shell, update shell pin, deploy/verify on device: hub scrolled screenshots (row 2 visible, indicator), Bluetooth tab screenshots (On/Off/Blocked/Pairing view/paired rows if available), Input diagnostics, L1/R1 tab cycle, topbar focus, debug route; normal boot state restored | `playos-shell`, `playos-refdistro` | done |
| S115-T5 | Close-out: Result write-up, pins/roadmap/STATUS update, parked checks (real controller pairing if still unavailable, production image, headset audio note) | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Settings hub renders 9 cards in a 4-column vertically scrolling grid with the current card
   size and fixed preview strip; the third row (System & Updates) is reachable by D-pad with
   scissor clipping, focused card fully visible, scroll indicator shown; host model tests for
   row/col, ±1/±4 navigation and scroll clamp pass.
2. Hub card order/mappings match Decision 2: Bluetooth card opens the Bluetooth tab; Network,
   Storage & Saves (toast) and System & Updates still work after the renumber; preview strip
   and `settings_hub_cursor == 4` power summary behave for the new indices.
3. Bluetooth tab provides toggle On/Off/Blocked, Pair device with bounded discovery view and
   discovered input devices (A pair, B cancel), paired-device rows (A connect/disconnect, X
   forget confirm), 1 Hz status poll, toasts/reasons, scroll/clipping, and a readable
   "Bluetooth is not available" state when capability/presence is false; behaviour matches the
   S99 contract on `Bt*` IPC.
4. Controller & Input shows only the read-only live diagnostic (Buttons/sticks/note) + hint;
   it has no Bluetooth rows or cursor; Up enters the topbar; L1/R1 cycles all six tabs and
   debug route `bluetooth` opens the new tab.
5. No headset/audio support is added; `playos-init`/`playos-runtime`/`playos-platform-api`/
   `playos-bt` and the Ally kernel config are unchanged; shell host `ctest` passes (including
   new `bt_model`/`settings_hub` tests), screen-wiring check passes, zero new shell warnings.
6. Ally dev image builds and boots normal; on-device screenshots record hub scrolled states,
   Bluetooth tab (On/Off/Blocked/Pairing view; paired rows if a controller is available) and
   the restored Input tab; device left in normal boot (no debug override, physical controller
   restored); pins/STATUS/roadmap updated.

---

## Test Strategy

- **Host (`ctest`):** pure `settings_hub_model` tests (card count, row/column, navigation
  wrap/clamp, scroll clamp/ensure-visible) and `bt_model` tests (parse, hidden/unavailable and
  pairing rows); shell suite green; `tools/check-screen-wiring.sh`; zero new warnings.
- **QEMU:** optional boot check after the shell image rebuild (no kernel/runtime change); not
  required for UI acceptance.
- **On device (ROG Ally):** dev image with new shell; virtual-gamepad navigation through the
  hub (top row, row 2 via scroll, Bluetooth card), Bluetooth tab screenshots for On, Off,
  rfkill Blocked, Pairing view (and paired rows if a controller is present), Input diagnostic
  screen, L1/R1 tab cycling, topbar focus return, debug route; restore normal boot state.
- **Not claimed:** pairing a real headset (audio out of scope, ADR-0007); real Bluetooth
  controller pairing (owner-assisted/parked unless a controller is available); production
  image rebuild; haptics/mouse/keyboard pairing specifics beyond the existing bridge filter.

---

## Risks

| Risk | Mitigation |
|---|---|
| Hub index renumbering breaks existing cards (Network/System/Storage/power summary) | Update all index-keyed switches together; host test the card→target mapping; Ally screenshots of every card open path |
| Hub scroll/overscroll clips header or preview strip | Draw cards inside the grid scissor only; keep header/preview outside; clamp scroll; test host model + device screenshots |
| Topbar focus/return loses card or scroll position | Enter topbar only from row 0; preserve cursor and recompute scroll-to-cursor on return; device check |
| Adding a Settings tab breaks L1/R1 cycling or per-tab cursor resets | Update `SHELL_TAB_COUNT` paths, `settings_select_tab`/`settings_open_area` resets and debug route; verify all six tabs cycle on device |
| Bluetooth regression while moving S99 UI | Move update/draw and reset/hint logic as one unit; keep `bt_model` tests; verify toggle/pairing view/toast paths on device; no protocol change |
| Input tab loses live diagnostic or full-rate animation | Keep diagnostic draw + `screen_settings_wants_full_rate` for `TAB_INPUT`; screenshot and fps check on device |
| Scope creep into audio/headsets or IPC | Locked Decisions 6/10: no BlueZ/audio/playos-bt/init/runtime changes; headset support only in a future audio-service sprint |
| Pairing/idle full-rate or 1 Hz poll stalls UI | Keep polling via `settings_bt_next_poll` at 1 Hz and non-blocking status/draw; reuse S99 behaviour and verify frame timings on device |
| Device testing leaves virtual pad/debug override behind | Restore physical xpad bind, destroy virtual input, remove `/data/config/shell-debug-screen`, verify `scene: users` and physical gamepad before finishing |

---

## Result

**Closed:** 2026-12-26 — implemented in `playos-shell` (`65a8e2f` base; follow-ups `d9b29cb`
row-aligned scroll + unclipped card borders, `42d52b2` larger centred card icons, `8592b0a`
vertical navigation from any column onto a partial last row) and verified on the ROG Ally
dev image `0.3.47` (active slot a).

- **Settings hub:** 9 cards in the new order (Display & Video, Appearance & Theme, Audio &
  Voice, Controller & Input, **Bluetooth**, Performance & Power, Network, Storage & Saves,
  System & Updates), 4-column × 2-visible-row grid with vertical scroll: scissor-clipped card
  grid with vertical padding so the top/bottom card borders and focus glow are not clipped,
  row-snapped scroll (two complete rows always visible: rows 0+1 or 1+2), right-edge scroll
  dots (3 rows), fixed preview strip, ±1 wrap horizontal navigation, Up from row 0 enters
  the topbar, preview always follows the focused card, and the hub polls `BtStatus` at 1 Hz so
  the Bluetooth card summary shows `On` / `Off • N paired` / `Blocked` / `Searching…` /
  `Pairing…` / `No adapter` / `Not available`. Vertical navigation preserves the column when
  possible and clamps onto the last card of a partial last row (`8592b0a`), so Down scrolls
  the grid from any column. Card icons are larger (48u) and horizontally centred in the upper
  card area (`42d52b2`). Pure geometry/navigation/scroll model in
  `src/settings_hub_model.c/.h` with `tests/test_settings_hub.c`.
- **Dedicated Bluetooth tab:** new `SHELL_TAB_BLUETOOTH` (enum order DISPLAY, AUDIO, POWER,
  INPUT, BLUETOOTH, APPEARANCE; `TAB_COUNT=6`); hub card 4 opens it; debug route `bluetooth`
  added in `main.c`; L1/R1 cycles six tabs. The S99 UI moved here unchanged in protocol:
  Bluetooth On/Off/Blocked toggle (persists `/data/config/bluetooth-power`), **Pair device**
  row (only when powered and not rfkill-blocked), bounded **Searching for devices...** pairing
  view (25 s, A pair, B cancel), paired-device rows (A connect/disconnect, X forget with 3 s
  confirm), scrollable list with clipping, 1 Hz poll, toasts/reasons, and readable unavailable
  states ("Bluetooth is starting...", "No Bluetooth adapter found", "Bluetooth is not
  available on this device"). `bt_model_summary()` added to `bt_model` + host coverage.
- **Controller & Input:** restored to the read-only live diagnostic (Buttons/Left stick/Right
  stick + "Live input diagnostic; animations keep full rate.") with the hint "Bluetooth
  devices are managed in Settings -> Bluetooth."; no Bluetooth rows/cursor; Up enters topbar.
- **Wiring/index tables:** `settings_area_tab`, `settings_hub_from_tab`,
  `k_area_titles/details`, `settings_area_summary` (power → 5, network → 6, storage → 7,
  Bluetooth → 4), `settings_draw_area_icon` (procedural Bluetooth rune at 4), hub activate
  (network idx 6, system idx 8, storage idx 7 toast), power summary refresh at cursor 5,
  `settings_select_tab`/`settings_open_area` reset the Bluetooth tab state,
  `screen_settings_wants_full_rate` true for `TAB_INPUT` and `TAB_BLUETOOTH`.
- **Host checks:** shell CTest **27/27** (new `settings_hub`, extended `bt_model`), screen
  wiring checker green, zero new shell warnings. No changes in `playos-init`,
  `playos-runtime`, `playos-platform-api`, `playos-bt` or the Ally kernel config; only the
  shell pin moved (`playos-refdistro` `versions.lock`).
- **Ally evidence (hot-swapped target shell on 0.3.44, then final `0.3.45` image):**
  hub first screen + scrolled third row (System & Updates focused, dots indicator, preview
  fixed), topbar focus return; Bluetooth tab On / Off (file 0→1, `power -> off/on` logged) /
  Blocked (soft rfkill; Pair device hidden) / pairing view (`discovery started for 25 s`,
  `Searching for devices...`); Input diagnostic screenshot; TL (L1) → Input and TR (R1) →
  Bluetooth tab cycling; hub card mappings: System → System screen, Network → Network screen,
  Storage → "Storage & saves tools are coming soon" toast; follow-up screenshots verified
  row-snapped scroll with full card borders, larger centred icons, and DPAD from column 2
  (Performance & Power) landing on System & Updates with the third row scrolled into view;
  final `0.3.47` boots normal (slot a, shell SHA matching the built target, no bind mount, no
  debug override, scene `users`, physical controller bound, Bluetooth stack 3 daemons, power
  file `1`). The intermediate `0.3.46` image exposed the partial-row vertical-navigation gap
  and was replaced by `0.3.47`.
- **Parked:** real Bluetooth controller pairing rows on device (S99 §Parked 22c; no controller
  available — UI rows/model covered by tests and pairing view verified); production image
  rebuild/lint; QEMU boot check (kernel/runtime unchanged); headset/audio support remains out
  of scope per ADR-0007 (BlueZ HID/HOG only; no audio routing owner).
