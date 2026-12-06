# Sprint 49 — Time Zone Selection with Real DST

**Goal:** Date & Time lets the user pick a real time zone by name, and every clock the shell draws
— status bar, Date & Time, last-played — shows local time with correct daylight-saving
transitions. The system clock stays UTC; the zone is a display concern the shell owns.

**Primary outcome:** in Date & Time, selecting *Europe/Athens* shows the correct local time
immediately (UTC+02:00 in winter, UTC+03:00 in summer, without the user thinking about it), the
status bar agrees, the choice survives a reboot, and a manually entered time is interpreted in
that zone.

**Status:** ✅ Done (2026-12-06) — host-tested and verified on the Ally by the owner: Athens
selected, the displayed time correct, the choice surviving a reboot, and a manual set interpreted
as local time.

**Sequencing:** extends [Sprint 47](Sprint-47.md) (system time); needs nothing else. Touches
`playos-refdistro` (tzdata in the image), `playos-shell` (settings, UI, formatting) and
`playos-spec` ([ADR-0019](../adr/ADR-0019-time-zone-tzdata.md)). No `playos-init` change: init
keeps the system clock in UTC and knows nothing about zones.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: [ADR-0019](../adr/ADR-0019-time-zone-tzdata.md), [ADR-0017](../adr/ADR-0017-system-time.md)
decision 5 (which this supersedes in part), `playos-shell/src/screen_time.c`,
`playos-shell/src/settings.c`, and `playos-shell/src/main.c` `shell_clock_text()`.

### State of the world (verified 2026-12-06)

- The shell has a **display offset**, not a zone: `settings.time_offset_min`, a ±15 min stepper in
  Date & Time, applied by adding minutes to a `gmtime_r()` result in `main.c`
  (`shell_clock_text`). It cannot express DST, which is why Europe/Athens is wrong for half the
  year.
- **The image ships no zoneinfo.** `output/ally/target/usr/share/zoneinfo` does not exist, and no
  defconfig selects `BR2_PACKAGE_TZDATA`. Buildroot supports `BR2_TARGET_TZ_ZONELIST`; its
  default zonelist compiles every continent.
- **init is zone-agnostic** and must stay that way: `playos-init` writes UTC, `SetClock` takes a
  Unix epoch. Nothing in this sprint changes the wire.
- The status bar hides the clock below year 2024 and prefixes `~` for any clock init has not
  verified (`shell_clock_is_approximate`) — both stay.

### Gotchas that will cost hours

- **`setenv("TZ", …)` must be followed by `tzset()`**, and changing TZ affects every subsequent
  `localtime_r` in the process — including the library and Raylib. Set it once when the setting
  loads or changes, never inside a draw call.
- **Do not build `TZ` from an offset.** `UTC-2` means +2 hours; ADR-0017 rejected exactly this.
  IANA ids (`Europe/Athens`) have no such trap — that is why this sprint uses them.
- **`mktime()` is the only correct way to turn local fields into an epoch**, because it applies
  the zone and the DST rule for that date. Do not compute `epoch - offset`.
- **A DST gap/overlap makes some local times ambiguous or nonexistent** (02:30 on the spring
  transition). `mktime` resolves with `tm_isdst = -1`; accept its answer and do not try to be
  clever.
- musl reads `/usr/share/zoneinfo/<name>` directly; a missing zone silently falls back to UTC.
  Verify the file exists before offering it in the list.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 49 — Time Zone Selection with Real DST.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-49.md and
/home/nikmes/playos/playos-spec/src/adr/ADR-0019-time-zone-tzdata.md, then
playos-shell/src/screen_time.c, src/settings.c and src/main.c (shell_clock_text).

WORK ISOLATED: you may change playos-shell and playos-refdistro (defconfigs + image only).
playos-init and the IPC stay untouched — the system clock remains UTC. The close-out task S49-T7
is coordinator-owned — do NOT do it.

DELIVERABLE: Date & Time shows a Time zone row that opens a scrollable list of zones; selecting
one changes the status bar and the scene immediately, persists in the settings store, and shows
the correct UTC offset including DST. Manual entry is interpreted in the selected zone. The image
ships zoneinfo.

FIRST ACTIONS: check `ls /usr/share/zoneinfo` on the host (for the tests) and in the built target
(for the image), then implement. Run `ctest` in playos-shell and `tools/check-sprints.sh` in
playos-spec before finishing.
```

---

## Decisions locked

1. **Real tzdata, not a fixed-offset table.** `BR2_PACKAGE_TZDATA=y` with the default zonelist
   (~2.1 MB on the host, compressed inside the squashfs). A table of offsets is wrong for half the
   year in every DST country, and the device would silently display an hour off.

2. **The zone is a shell setting; the system clock stays UTC.** `config.time_zone` (an IANA id,
   e.g. `Europe/Athens`) lives beside `theme` and `time_offset_min` in the versioned store.
   Nothing crosses the IPC: `SetClock` still takes an epoch.

3. **`time_offset_min` is retired, not kept in parallel.** Two ways to shift the clock is how the
   display drifts from the system. Migration: a store without `time_zone` gets `UTC`; the old
   offset is ignored (it was only ever settable to ±15 min steps and the owner's is 00:00).

4. **A curated list, not a file browser.** ~25 zones covering the regions PlayOS will ship into,
   each row showing the zone id and its **current** offset (`UTC+03:00` in July). Browsing
   `/usr/share/zoneinfo` would need a directory UI and the `posix/` duplicates; the list can grow
   by one `static const char *` when a region matters.

5. **Manual entry is local time.** The Date & Time editor's fields are interpreted in the selected
   zone and converted with `mktime()`; the resulting epoch goes to init. The editor's title says
   which zone it means.

6. **DST is the zone's business.** The shell never computes an offset itself; it asks
   `localtime_r` for the broken-down time and `tm_gmtoff`/`tm_zone` for the label. A unit test
   asserts Athens is +3 in July and +2 in January from the same zone id.

---

## Design

### Settings

```
config/settings.json
  { "v": 1, …, "time_zone": "Europe/Athens", "time_offset_min": 0 }
```

`struct shell_settings` gains `char time_zone[40]`; `parse_store()` validates it against the
shipped list (a typo must not silently fall back to UTC without the UI showing it);
`settings_apply()` calls `setenv("TZ", zone, 1); tzset();`.

### Date & Time

```
Date & Time
  Synced 3 min ago
  Sync now
  Time zone        Europe/Athens  UTC+02:00
  Set manually
```

Selecting **Time zone** opens a scrollable list (same interaction as the Settings appearance
list): up/down moves, A selects and returns, B cancels. The current zone is pre-focused; each row
shows `id  UTC±HH:MM` computed for *now*, so a user in a DST zone sees the summer offset in July.

### Clock formatting

`shell_clock_text()` switches from `gmtime_r(now + offset)` to `localtime_r(now)`, keeping the
`< 2024 → hide` rule and the `~` marker. One TZ for the whole process, set at settings load and
on change.

### Manual entry

The editor title becomes `Set date and time (Europe/Athens)`; fields feed `mktime()` with
`tm_isdst = -1`. Cancelling or an invalid date leaves the clock alone.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `BR2_PACKAGE_TZDATA` + `BR2_TARGET_TZ_ZONELIST` in the ally, ally-production, intel, qemu and emulator defconfigs; measure the image delta |
| `playos-shell` | `time_zone` in the store, TZ setup, zone list UI, `localtime_r` formatting, `mktime` manual entry, unit test for DST offsets |
| `playos-spec` | This sprint, ADR-0019 |
| `playos-memorymap` | STATUS row, recipe 15 (system time) gains the zone step |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S49-T1 | `time_zone` in the settings store with validation and `TZ` setup; drop the offset from the draw path | `shell` | not started |
| S49-T2 | Zone list UI in Date & Time, current offset per row, A/B semantics | `shell` | not started |
| S49-T3 | Manual entry in local time via `mktime` | `shell` | not started |
| S49-T4 | Host unit test: Athens +3 in July, +2 in January; invalid zone rejected; migration defaults to UTC | `shell` | not started |
| S49-T5 | tzdata in all five defconfigs; verify `/usr/share/zoneinfo/Europe/Athens` in the squashfs; record the size delta | `refdistro` | not started |
| S49-T6 | Device: select Athens, check status bar + scene + reboot persistence + manual set round-trip | device | not started |
| S49-T7 | Close-out: ADR accepted, STATUS, recipe, result | docs | coordinator |

---

## Acceptance Criteria (exit)

1. Date & Time shows a **Time zone** row with the current zone and its offset; opening it lists
   zones and selecting one returns to the scene with the new value.
2. The status-bar clock and the scene agree with the selected zone **including DST**: with
   `Europe/Athens`, the displayed time is UTC+03:00 during summer time and UTC+02:00 outside it.
3. The choice persists across a reboot (settings store) and is re-applied before the first frame.
4. Manual entry sets the clock to the entered **local** time: entering 18:00 with Athens selected
   leaves `date -u` showing 15:00 (winter) or 16:00 (summer).
5. A store without `time_zone` loads as `UTC` and the UI says so; an unknown id is rejected rather
   than silently mapping to UTC.
6. The image contains `/usr/share/zoneinfo/Europe/Athens`, and the rootfs delta is measured and
   recorded.
7. No offset arithmetic remains in the shell: `grep -rn "time_offset_min" playos-shell/src` shows
   only the migration read.

---

## Test Strategy

- **Host (`playos-shell` `ctest`):** a new `test_timezone` that sets `TZ` directly and asserts
  `localtime_r` offsets for two fixed dates (2026-01-15 and 2026-07-15) in `Europe/Athens`
  (+2/+3), `UTC` (0/0) and `America/New_York` (-5/-4). Skips with a clear message if the host has
  no zoneinfo. Plus store tests: `time_zone` round-trip, unknown id rejected, missing key → `UTC`.
- **QEMU:** boot and select a zone through the same code path; verify the status-bar text via a
  screenshot.
- **Device (Ally):** acceptance 1–4 by hand, with a screenshot; `date -u` quoted before and after
  the manual-set check.

---

## Risks

| Risk | Mitigation |
|---|---|
| tzdata grows the image more than expected | measure the squashfs delta in T5; the zonelist is one config line if it must shrink |
| `setenv` at the wrong moment changes times mid-frame | set TZ only in `settings_apply`/on change (decision 2), never in draw code |
| `mktime` returns -1 for an ambiguous local time | treat -1 as "invalid date" in the UI rather than writing an epoch near 0 |
| A zone is missing from the image but offered in the list | the list is curated; T5 verifies a sample, and a unit test asserts every offered id exists on the host |
| Two clocks disagree because the offset path survived somewhere | acceptance 7 greps for it |

---

## Result

**Shipped**

| Repo | Content |
|---|---|
| `playos-shell` | `timezone.c/h` (curated list, offsets via `localtime_r`, city labels), `time_zone` in the store, Time zone list in Date & Time, `mktime` manual entry, `test_timezone` |
| `playos-refdistro` | `BR2_TARGET_TZ_INFO` + default zonelist in all five defconfigs |

**Verified here**

- `test_timezone`: Athens +120/+180 min, New York −300/−240, UTC 0, junk ids rejected, every
  offered zone exists under `/usr/share/zoneinfo` (32 entries).
- Shell suite 5/5.

**A defect found while testing this**

Every `playos-shell` test was compiled with `-DNDEBUG` (CMake Release), so **every `assert()` was
a no-op** — the suite had been passing vacuously. `-UNDEBUG` on all test targets restores them;
verified that the undef wins over the Release define and that the tests still pass with assertions
live. Worth knowing before trusting any earlier "4/4 passed" claim from this repo.

**Device verification (2026-12-06, owner)**

- `Europe/Athens` selected in Date & Time; the status bar and the scene showed Athens time and
  agreed with `date -u` plus two hours (December, so the winter offset).
- The choice persisted across a reboot — the store keeps `"time_zone":"Europe/Athens"`.
- A manual entry was interpreted as local time.

**Measured**

`rootfs.squashfs` grew from 60,829,696 to 61,124,608 bytes — **+295 KB compressed** for the whole
time-zone database, which is a fair price for correct civil time.

**Not exercised**

- A date inside a DST transition (only the winter offset is observable in December). The unit
  test covers July independently.
