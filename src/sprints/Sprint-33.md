# Sprint 33 — Information Surfaces (Status Bar, About, Game Detail)

**Goal:** Turn the shell's passive information into useful, tidy surfaces: a status bar with Full/Compact/Off modes plus clock, Wi-Fi and battery indicators; a System → About panel with the running build identity; and a Game Detail panel that reports playtime, last-played and install size.

**Primary outcome:** the status bar can be reduced or hidden without losing thermal safety, About shows the exact running commits, and every game detail answers "when did I last play, for how long, and how big is it".

**Status:** 🟡 Specified (2026-12-04) — implementation not started.

**Sequencing:** Builds on [Sprint 29](Sprint-29.md) (status bar toggle, System column) and [Sprint 32](Sprint-32.md) (toast helper, reduce motion). [Sprint 35](Sprint-35.md) consumes the playtime/last-played data introduced here. Touches `playos-shell`, `playos-spec`, `playos-refdistro` pins.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read [Sprint 29](Sprint-29.md), `playos-shell/src/main.c` (status bar, lifecycle
events), `media_bar.c` (System item model), `screen_game_detail.c`, `screen_system.c`,
`screen_network.c` (`net_*` view API), and `/etc/playos/build-info` producers in
`playos-refdistro/scripts`.

### State of the world (condensed — still authoritative)

- `shell_status_bar_draw()` draws three zones: battery left, CPU/GPU centre, profile + thermal chip right.
- Visibility is a boolean from `/data/config/status-bar` (`1`/`0`) added after S29.
- System is a seven-item Media Bar column: Check, Apply, Restart to Apply, Install, Screenshot, Restart, Power off (`item_count(MEDIA_BAR_SYSTEM) == 7`).
- Game Detail shows name, version, description and icon; no usage metadata exists anywhere.
- Playtime is not tracked; `/data/saves/<id>` and `/data/cache/<id>` exist per game.
- Lifecycle events arrive on the persistent listener: `GameStarted`, `GameExited`, `GameCrashed`; the shell sets `game_running`.
- Build identity lives in `/etc/playos/build-info` with `PLAYOS_VERSION`, `PLAYOS_SPEC_COMMIT`, `PLAYOS_SHELL_COMMIT` (devd reads the same file).
- The `net_*` API exposes `net_state()`, `net_ssid()`, `net_have_scanned()`, `net_scanning()`, `net_ap_count()`, `net_ap_get()`.
- The status bar is redrawn on all screens; hiding it is already implemented.

### Gotchas that will cost hours

- **Do not read `/etc/playos/build-info` per frame.** Read once on About enter into fixed buffers.
- **Clock:** hide it when `time()` is before 2020 (no RTC sync yet) instead of showing 1970.
- **Wi-Fi text width:** SSIDs are 32 bytes; ellipsise and reserve space before laying out the right-hand chip.
- **Playtime crash safety:** update with temp file + `rename()`; a partial write must not corrupt totals.
- **Clock jumps:** use `CLOCK_MONOTONIC` for the session delta and `CLOCK_REALTIME` only for "last played".
- **Game ids are untrusted strings:** validate `[a-z0-9._-]` before building `/data/playtime/<id>`.
- **Installer/Recovery** also draw the status bar; modes must apply there without crashing when power info is stale.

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

1. **Status bar has three modes** — `full`, `compact`, `off`, persisted in `/data/config/status-bar`; values `1`/`0` migrate to `full`/`off`.
2. **Full** adds a clock and a Wi-Fi chip to the current three zones; **Compact** keeps only battery and the thermal chip; **Off** draws nothing.
3. **Clock** is `HH:MM` local time, hidden when the system clock is before 2020.
4. **Wi-Fi chip** shows a signal glyph and the SSID (ellipsised) only when `net_state()` is `connected`; otherwise hidden. Wired state is out of scope.
5. **Battery** gets a glyph and a charging bolt; percentages stay text.
6. **About is a rail-less panel** reached from a new eighth System row; it shows version, spec commit, shell commit, model, OS version, kernel and `/data` free space, then B returns to the System column.
7. **Playtime is shell-owned** — start on `GameStarted`, accumulate on `GameExited`/`GameCrashed` from `CLOCK_MONOTONIC`, persist to `/data/playtime/<id>` as `seconds last_epoch`, atomically.
8. **Install size** is the recursive size of `/data/games/<id>`, computed on detail enter with a bounded walk (max 4096 files), cached for the session.
9. **No new screen for Game Detail**; it stays a panel and gains three rows.

---

## Design

### Status bar modes

```text
full     [battery icon % + bolt]   [clock]  [CPU/GPU]        [profile] [thermal chip] [Wi-Fi]
compact  [battery icon %]                                     [thermal chip]
off      —
```

- Resolve mode once per frame from cached state; do not re-read the file every frame.
- Layout remains zone-based; if a zone does not fit, drop it in this order: clock, Wi-Fi text, temperatures, profile.
- Thermal chip keeps its colour mapping and must never be dropped in `compact`.

### About panel

- New `SCREEN_ABOUT` enum and `screen_about.c` with the three standard functions.
- System item 7 = "About"; `screen_system_activate()` switches to it.
- Data gathered on enter: `/etc/playos/build-info`, `playos_system_device_model()`, `playos_system_os_version()`, `uname()` release, `statvfs("/data")`.
- Draw with the Media Bar theme background, no rail, `B: Back`; no actions.

### Playtime and last played

- Shell state: `double game_started_at` (elapsed seconds), `char game_started_id[128]`.
- On `GameStarted`: capture id + `elapsed_time`; if a stale session id exists, discard it.
- On `GameExited`/`GameCrashed`: delta = `elapsed_time - game_started_at`, clamp to `> 0 && < 24h`; add to the stored total and write `last = time(NULL)`.
- File format: one line `"<total_seconds> <last_epoch>\n"`; missing file = zero.
- Game Detail formats `3h 12m`, `just now`, `2h ago`, `3d ago`.

### Install size

- `game_dir_size(path)` walks with `opendir/readdir`, sums `st_size`, skips symlinks, stops at 4096 entries.
- Cache per game id in the shell (`size_bytes`, `size_valid`) to avoid re-walking every enter.
- Show `—` when the directory is absent.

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
| S33-T1 | Status bar modes (Full/Compact/Off), config migration, layout drop order | `playos-shell` | not started |
| S33-T2 | Clock, Wi-Fi chip, battery glyph and charging bolt | `playos-shell` | not started |
| S33-T3 | `SCREEN_ABOUT` panel, System row and build-info reading | `playos-shell` | not started |
| S33-T4 | Playtime/last-played tracker on lifecycle events with atomic persistence | `playos-shell` | not started |
| S33-T5 | Game Detail size walk, cache and formatting | `playos-shell` | not started |
| S33-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Status bar cycles Full → Compact → Off → Full in Appearance and survives restart; `1`/`0` files migrate to `full`/`off`.
2. Full shows battery (with bolt while charging), clock, temperatures, profile, thermal chip and the connected SSID; Compact shows only battery and thermal chip; Off draws neither background nor text.
3. With an unsynchronised clock (1970) the time is hidden, not shown as `00:00`.
4. System has eight rows; About shows non-empty version, spec and shell commit, model and kernel; B returns to the System column.
5. Playing and exiting a game increments its persisted playtime; last-played is shown on the detail panel; a corrupted playtime file falls back to zero without crashing.
6. Detail shows install size within 200 ms on the Ally (bounded walk) and `—` when absent.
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
| Playtime double-counting | One active session id; ignore events for other ids; clamp deltas |
| Disk walk stalls on a large game | 4096-entry cap, cache per session |
| About reads unstable files | Fixed buffers, one read on enter, degrade to "unknown" |

---

## Result

**Closed:** — (filled at close-out).
