# Sprint 33 — Information Surfaces (Status Bar, About, Game Detail)

**Goal:** Turn the shell's passive information into useful, tidy surfaces: a status bar with Full/Compact/Off modes plus clock, Wi-Fi and battery indicators; a System → About panel with the running build identity; and a Game Detail panel that reports playtime, last-played and install size.

**Primary outcome:** the status bar can be reduced or hidden without losing thermal safety, About shows the exact running commits, and every game detail answers "when did I last play, for how long, and how big is it".

**Status:** 🟢 Implemented (2026-12-05) — status modes, About and game metadata verified on the Ally; a real playtime session remains parked.

**Sequencing:** Builds on [Sprint 29](Sprint-29.md) (System column) and [Sprint 32](Sprint-32.md) (toast helper, reduce motion, boolean status-bar toggle). S33 **supersedes the S32 toggle** with a three-mode control and migrates `/data/config/status-bar`. [Sprint 35](Sprint-35.md) consumes the playtime/last-played data introduced here. Touches `playos-shell`, `playos-spec`, `playos-refdistro` pins.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read [Sprint 29](Sprint-29.md), `playos-shell/src/main.c` (status bar, lifecycle
events), `media_bar.c` (System item model), `screen_game_detail.c`, `screen_system.c`,
`screen_network.c` (`net_*` view API), and the build-info writer in
`playos-refdistro/br2-external/package/playos-devd/playos-devd.mk`.

### State of the world (condensed — still authoritative)

- `shell_status_bar_draw()` (main.c) draws three zones: battery left, CPU/GPU centre, profile + thermal chip right. It is gated by `status_bar_enabled`, a **boolean** added in S32 (`/data/config/status-bar` files contain `1`/`0`).
- The bar is only drawn when `power_info_valid` is true — a stale power read currently hides clock/Wi-Fi too, which S33 changes.
- System is a seven-item Media Bar column (`item_count(MEDIA_BAR_SYSTEM) == 7`); `screen_system_activate()` switches on items 0–6. About becomes item 7.
- Screens are dispatched at three switch sites in `main.c` (`shell_switch_screen()`, the update switch, the draw switch) plus `enum playos_screen` in `shell.h`; About must be added to all four.
- Game Detail is a modal panel over the Media Bar (`panel_h = 0.62h`): title/version top-left, icon at `panel_y + base*7`, description to its right, hints at `panel_h - base*5`. Three metadata rows fit under the icon.
- Lifecycle events arrive on the persistent listener with JSON payloads: `GameStarted` carries `"game_id"`, `GameExited`/`GameCrashed` carry `"game_id"` plus exit/signal. `main.c` currently ignores the payload.
- `net_tick()` is called **only while the Network category is active** and also starts scans on a cadence; it is not suitable for a global status chip. `net_state()`, `net_ssid()`, `net_have_scanned()`, `net_scanning()` are the exported view; there is **no current-link signal-strength API** (only scanned AP `dbm`).
- `/etc/playos/build-info` carries `PLAYOS_VERSION`, `PLAYOS_SPEC_COMMIT`, `PLAYOS_SHELL_COMMIT` as `KEY=value` lines. It is currently written by the **playos-devd package** (`br2-external/package/playos-devd/playos-devd.mk`), so a production image may not have it; About must show `unknown` rather than fail.
- `playos_system_device_model()` and `playos_system_os_version()` are available from libplayos.
- Game directories live at `/data/games/<id>`: `validate_and_load_manifest()` rejects a manifest whose `id` differs from the directory name, so the id is safe for the size walk. Saves/cache at `/data/saves/<id>` and `/data/cache/<id>`.
- Appearance already has a cursor over Theme / Status bar / Reduce motion / UI sounds (S32, cursor 0–3); S33 turns the Status bar row into a three-state control.
- `status_bar_enabled` is referenced in `shell_status_bar_draw()`, the screenshot-thumbnail placement and the Appearance toggle; all call sites must move to the mode enum.
- The dev debug selector (`PLAYOS_DEBUG_SCREEN` / `/data/config/shell-debug-screen`) already maps names to screens; About should be reachable as `about` for screenshots.

### Gotchas that will cost hours

- **Migrate the status-bar file, do not reinterpret it.** `1` must become `full`, `0` becomes `off`; `full`/`compact`/`off` are the new values. A missing file defaults to `full`. S32 shipped a boolean, so old units in the field will have `0`/`1`.
- **Do not call `net_tick()` from the main loop.** It starts scans and would keep the radio busy on every screen. Add a link-only refresh (`net_link_tick()` → `status_poll()` at most every 5 s) and call that.
- **No live signal strength.** The view API exposes `dbm` only for scanned APs; do not fake bars for the current link. Show a Wi-Fi glyph + SSID (ellipsised) when connected.
- **Clock sanity:** hide before 2020; `localtime_r` for local time; do not add a timezone database.
- **Playtime needs the event payload.** Parse `"game_id"` from `GameStarted`/`GameExited`/`GameCrashed`; fall back to the launched id only if parsing fails. Use `CLOCK_MONOTONIC` for the delta and `CLOCK_REALTIME` for last-played.
- **Atomic writes:** temp file + `rename()` in `/data/playtime/`; a corrupt file is treated as zero, never fatal.
- **Validate ids:** `[a-z0-9._-]` before building any path.
- **Detail panel space:** metadata goes under the icon; keep it inside `panel_h` and above the hint line. No scrolling.
- **About reads once on enter** into fixed buffers; never per frame.
- **Do not load a build-info parser into the render loop**; keep it a one-shot file read.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 33 — Information Surfaces for the PlayOS shell.

START HERE: read playos-spec/src/sprints/Sprint-33.md, then Sprint-29.md,
playos-shell/AGENTS.md, src/main.c, src/media_bar.c, src/screen_game_detail.c,
src/screen_system.c and src/screen_network.c.

WORK ISOLATED: playos-shell only. Do not change the Media Bar category model,
trusted IPC, libplayos or the game ABI.

DELIVERABLE: status bar modes Full/Compact/Off with clock, Wi-Fi and battery
indicators; System → About with version/spec/shell commits, model and OS; Game
Detail with total playtime, last played and install size, persisted safely.

FIRST ACTIONS: git -C playos-shell status -sb; build with cmake -B build &&
cmake --build build. Commit per task. Verify with the debug screen selector and
playos-dev screenshots when the Ally is reachable.
```

---

## Decisions locked

1. **Status bar has three modes** — `full`, `compact`, `off`, persisted in `/data/config/status-bar`; `1`→`full`, `0`→`off`, missing→`full`. The shell stores `enum status_bar_mode`, not a bool.
2. **Full** adds a clock + date and a Wi-Fi chip to the current three zones; **Compact** keeps only the battery glyph/percentage and the thermal chip; **Off** draws neither background nor text. The bar draws even when power info is stale (battery `--`), so clock, date and Wi-Fi remain useful. Account/sign-in status is out of scope until S25.
3. **Clock** is `HH:MM` local time with a smaller date line (e.g. `Fri 5 Dec`), hidden when the system clock is before 2020. Day/month names are small static tables (no locale database).
4. **Wi-Fi chip** shows a glyph and the SSID (ellipsised) only when `net_state()` is `connected`; no signal bars (no live link-strength API). Wired state is out of scope. A `net_link_tick()` refreshes link status at most every 5 s without scanning.
5. **Battery** gets a glyph and a charging bolt; percentages stay text.
6. **About is a rail-less screen** (`SCREEN_ABOUT`) reached from a new eighth System row; it shows version, spec commit, shell commit, model, OS version, kernel and `/data` free space; B returns to the System column. The status bar follows the active mode.
7. **Playtime is shell-owned** — parse the event `game_id`, start on `GameStarted`, accumulate on `GameExited`/`GameCrashed` from `CLOCK_MONOTONIC`, persist to `/data/playtime/<id>` as `seconds last_epoch`, atomically (temp + rename).
8. **Install size** is the recursive size of `/data/games/<id>`, computed on detail enter with a bounded walk (max 4096 files), cached for the session.
9. **No new screen for Game Detail**; it stays a panel and gains three rows under the icon. About **is** a new rail-less screen (`SCREEN_ABOUT`) and must be added to the enum, `shell_switch_screen`, the update/draw switches and the debug selector (`about`).
10. **Replace every `status_bar_enabled` use** — draw, thumbnail placement, Appearance — with `status_bar_mode`; no boolean remains.
11. **Unknown power is shown as unknown:** when `power_info_valid` is false, battery is `--`, temperatures are omitted, profile is `--`, and the thermal chip reads `Unknown` in a neutral colour; clock and Wi-Fi still draw.
12. **Playtime fallback:** store the id accepted by the launch ack in `session_game_id`; prefer the event's `game_id`, fall back to the session id, and ignore exit events for a different id.

---

## Design

### Status bar modes

```text
full     [battery icon % + bolt]   [clock]  [CPU/GPU]        [profile] [thermal chip] [Wi-Fi]
compact  [battery icon %]                                     [thermal chip]
off      —
```

- Resolve mode once per frame from cached state; do not re-read the file every frame.
- Layout remains zone-based; if a zone does not fit, drop it in this order: date line, clock, Wi-Fi text, temperatures, profile. Clock and date share one zone: `HH:MM` on top, `Fri 5 Dec` at 0.7 scale beneath.
- Thermal chip keeps its colour mapping and must never be dropped in `compact`.
- Appearance's S32 On/Off row becomes a three-state row showing `Full`/`Compact`/`Off`: Left = previous mode, Right = next mode, A = cycle. Save through the existing status-bar setting functions (rewritten for strings).
- Thumbnail placement uses `mode != off` to decide whether to reserve the status-bar height.
- Draw the bar whenever mode != off, independent of `power_info_valid`; battery renders `--` when unknown.

### Link chip refresh

- `net_link_tick()` in `screen_network.c`: calls `status_poll()` only (no scan), at most every 5 s, and is safe on any screen.
- Called once per main-loop iteration before drawing; it is a no-op inside the 5 s window.
- The chip reads `net_state()`/`net_ssid()` from the cache; empty SSID hides the chip.

### About panel

- New `SCREEN_ABOUT` enum value, `screen_about.c` with the three standard functions, and cases in `shell_switch_screen()`, the update switch and the draw switch in `main.c`.
- System item 7 = "About"; `screen_system_activate()` calls `shell_switch_screen(s, SCREEN_ABOUT)`.
- Data gathered on enter into fixed buffers: `/etc/playos/build-info` (line parser for `KEY=value`, missing keys → "unknown"), `playos_system_device_model()`, `playos_system_os_version()`, `uname()` release, `statvfs("/data")` free/total.
- Add `about` to `shell_debug_screen_override()` so the screen can be screenshotted without input.
- Layout: title "About", two columns of label/value rows at `0.12w` and `0.55w`, hint `B: Back` at `0.86h`.
- Draw with the Media Bar background/theme, no rail, no actions; the status bar follows its mode.

### Playtime and last played

- Shell state: `double game_started_at` (elapsed seconds), `char session_game_id[128]`, `char game_started_id[128]`.
- On a successful `playos_trusted_launch_game()` ack: copy the id into `session_game_id`.
- On `GameStarted`: parse `game_id` from the event (fallback `session_game_id`); capture id + `elapsed_time`; if a stale session id exists, discard it.
- On `GameExited`/`GameCrashed`: parse `game_id`; if it differs from the active session id, ignore the event. Otherwise delta = `elapsed_time - game_started_at`, clamp to `> 0 && < 24h`; add to the stored total and write `last = time(NULL)`.
- `mkdir("/data/playtime", 0755)` before the first write.
- File format: one line `"<total_seconds> <last_epoch>\n"`; missing file = zero.
- Game Detail formats `3h 12m`, `just now`, `2h ago`, `3d ago`.

### Install size

- `game_dir_size(path)` walks with `opendir/readdir`, sums `st_size`, skips symlinks, stops at 4096 entries.
- Cache per game id in the shell (`size_bytes`, `size_valid`) to avoid re-walking every enter; invalidate when the selected game changes.
- Show `--` when the directory is absent.
- Detail layout: three rows under the icon at `panel_y + base*7 + icon + base*1.2`, stepping `base*2.2`: `Played 3h 12m`, `Last played 2h ago`, `Size 1.2 GB`; keep them above `panel_h - base*5`.
- Formatting: `<1m`, `Xm`, `Xh Ym`, `Xd Xh` for totals; `just now`, `Xm ago`, `Xh ago`, `Xd ago` for last played.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | status bar modes + indicators, About screen, playtime tracker, detail metadata |
| `playos-spec` | this sprint, shell spec §Status Bar and §Screens, Sprint 29 note |
| `playos-refdistro` | shell pin bump only |
| `playos-memorymap` | STATUS row, parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S33-T1 | `enum status_bar_mode`, string config load/save with `1`/`0` migration, three-state Appearance row, replace all boolean call sites | `playos-shell` | done — Full/Compact/Off verified, 1/0 migrated |
| S33-T2 | Clock + Wi-Fi chip + battery glyph/bolt; `net_link_tick()` (no scans); draw independent of power validity | `playos-shell` | done — clock/date, Wi-Fi chip and battery glyph verified |
| S33-T3 | `SCREEN_ABOUT` (enum, dispatch ×3, debug selector, System item 7), build-info parser, model/OS/kernel/free space | `playos-shell` | done — About verified with build commits, model, kernel, storage |
| S33-T4 | Playtime tracker: `session_game_id` on launch ack, event id with fallback, monotonic delta, atomic `/data/playtime/<id>` | `playos-shell` | done — read path verified; live session parked |
| S33-T5 | Detail metadata layout, size walk with cap/cache, humanised formatting | `playos-shell` | done — Played/Last played/Size verified |
| S33-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Status bar cycles Full → Compact → Off → Full in Appearance and survives restart; a `1` file becomes `full`, `0` becomes `off`, and a missing file is `full`.
2. Full shows battery (with bolt while charging), clock, temperatures, profile, thermal chip and the connected SSID; Compact shows only battery and thermal chip; Off draws neither background nor text. When power info is stale the bar still draws with battery `--`, no temperatures, profile `--` and a neutral `Unknown` thermal chip.
3. With an unsynchronised clock (1970) the time and date are hidden, not shown as `00:00`; a connected link refreshes the chip without starting a Wi-Fi scan.
4. System has eight rows; About is reachable (also via `PLAYOS_DEBUG_SCREEN=about`), shows version/spec/shell commit/model/OS/kernel/free space (or `unknown`), and B returns to the System column with the category preserved.
5. Playing and exiting a game increments its persisted playtime; last-played is shown on the detail panel; the event `game_id` is preferred and `session_game_id` is the fallback; exit events for another id are ignored; a corrupted playtime file falls back to zero without crashing.
6. Detail shows install size within 200 ms on the Ally (bounded walk), `--` when absent, and the three metadata rows never overlap the hint line.
7. Idle FPS and the 12 ms busy-frame rule are unaffected.
8. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host build:** compile/link; unit-test the playtime parser/formatter and the id validator with a temp directory.
- **QEMU:** status bar modes, About panel, detail metadata with a sample game.
- **On device (ROG Ally):** clock/RTC behaviour, Wi-Fi chip against a real link, playtime across suspend/resume, size walk timing. Hardware-only claims stay parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| Status bar layout regressions | Keep zone layout and the documented drop order; screenshot all modes |
| Clock without RTC | Hide before 2020; never show bogus times |
| Status-bar file migration regressions | Explicit `1`/`0` mapping test plus a `full/compact/off` round-trip |
| Wi-Fi chip triggers scans | `net_link_tick()` only calls `status_poll()`; scan cadence unchanged |
| Event payload parsing fails | Fall back to the launched id, then to zero-duration; never build a path from an unvalidated id |
| Playtime double-counting | One active session id; ignore events for other ids; clamp deltas |
| Disk walk stalls on a large game | 4096-entry cap, cache per session |
| About reads unstable files | Fixed buffers, one read on enter, degrade to \"unknown\" |
| Production image lacks build-info | Treat every missing key as `unknown`; flag moving build-info out of the devd package as follow-up work |

---

## Result

**Closed:** 2026-12-05 on `playos-shell` (implemented and verified on the Ally via the dev debug selector).

**Delivered**

- `enum status_bar_mode` with `Full` / `Compact` / `Off`; `/data/config/status-bar` stores words and migrates S32's `1`/`0`.
- Full bar: battery glyph + percentage, clock with weekday/date, CPU/GPU temperatures, Wi-Fi SSID, profile name and thermal chip, with the spec's fit/drop order (date → clock → Wi-Fi → temperatures → profile). Compact keeps battery + thermal; Off draws nothing. The bar draws even when power info is stale (`--`, neutral `Unknown` thermal).
- System → About (`SCREEN_ABOUT`): version, spec and shell commits, device model, OS, kernel and `/data` free/total; `unknown` fallbacks for a production image without build-info.
- Game Detail metadata: total playtime, last played and recursive install size (bounded, cached); humanised formatting.
- Playtime tracker: session id from the launch ack, event `game_id` preferred, monotonic delta, atomic `/data/playtime/<id>` writes.
- `net_link_tick()` refreshes the Wi-Fi chip every 5 s without starting scans.
- Dev debug routes: `about` and `detail` for screenshot verification.

**Evidence (ROG Ally, shell deployment `3c3f35e…` then current)**

- Full bar OCR: `Sat 5 Dec 21:45  GPU: 50C  MESARITISNIKHOUSE  Balanced  Normal` plus the battery glyph/percentage.
- Compact: battery + `Normal` only; Off: bottom band background with zero bright pixels; a legacy `0` migrated to Off and `1` to Full.
- About OCR: spec/shell commits, `ROG Ally RC71L`, OS `0.1.0`, kernel `6.12.103 x86_64`, storage free/total.
- Detail (seeded record): `Played 1h 02m`, `Last 2h ago`, `Size 14.2 KB`.
- Idle after deploy: 7.2 fps; no new compiler warnings.

**Parked**

- A real launch/exit session incrementing playtime (needs controller input or autostart).
- Production image without `/etc/playos/build-info` (About shows `unknown`).
- Subjective navigation feel is covered by the S28/S29 matrix, still parked.
