# Sprint 47 — System Time and a Trustworthy Clock

**Goal:** Give PlayOS a correct wall clock on every boot, keep it correct across suspend and
reboot, and expose it through one contract that every TLS-using component shares — so that
update delivery, the marketplace and account linking never each invent their own NTP call, and
so the shell's clock never shows a wrong time or silently disappears.

**Primary outcome:** a freshly installed Ally with Wi-Fi shows the right date and time within
seconds of the network coming up, keeps it after a reboot and a suspend, reports
`{"synced":true,"source":"ntp"}` at `/run/playos/time/status`, and later sprints'
HTTPS code can require a valid clock with a single call instead of doing time work itself.

**Status:** ✅ Done (2026-12-06) — T1–T12 landed; host tests, a live NTP exchange, image
contents and an on-device clean reboot all verified. The suspend check is now verified by
Sprint 97 (four s2idle cycles on the Ally, clock/NTP status preserved); the `playos-net`
profile-persistence defect remains tracked under S16.

**Sequencing:** no predecessor; parallel-safe with everything. **Gates:** [Sprint 23](Sprint-23.md)
(internet updates), [Sprint 24](Sprint-24.md) (marketplace), [Sprint 25](Sprint-25.md) (account
linking — its ±60 s `exp` skew tolerance assumes a roughly correct clock). Touches
`playos-init`, `playos-refdistro`, `playos-shell`, `playos-runtime`, `playos-tools` and the devd
daemon. The busybox-config edit collides with any in-flight image work.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-refdistro playos-shell playos-runtime playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0017](../adr/ADR-0017-system-time.md) (written by T1), this
sprint, `security-model.md` (the trust zones this must not weaken), `playos-init/AGENTS.md`,
`playos-refdistro/AGENTS.md`, and [Sprint 23](Sprint-23.md) §Preconditions (the first consumer).

### State of the world (condensed — still authoritative, verified 2026-12-06)

- **The kernel already reads a persistent clock — do not "add RTC support".**
  `arch/x86/kernel/rtc.c` is unconditionally built (`arch/x86/kernel/Makefile:87`, `obj-y`) and
  provides `x86_platform.get_wallclock`/`set_wallclock` through CMOS or EFI. `timekeeping_init`
  seeds `CLOCK_REALTIME` from it, and `timekeeping_suspend()`/`timekeeping_resume()`
  (`kernel/time/timekeeping.c:1869`, `:1880`) read it again to account for sleep time. That is
  where the Ally's `2025-05-07` came from: a wrong firmware clock, not an absent one.
- **`CONFIG_RTC_CLASS` is not set** (`output/ally/build/linux-6.12.103/.config`), so there is no
  `/dev/rtc0` and `hwclock` cannot work. Verified on the Ally on 2026-12-06: `/sys/class/rtc`
  does not exist, `dmesg` shows `efi: EFI v2.8 by American Megatrends`, and the running clock read
  `2025-05-07 03:22 UTC` at 2593 s of uptime. This is harmless and must stay that way — see the
  next two points.
- **A clock step does not reach the CMOS.** `sync_hw_clock()` (`kernel/time/ntp.c:617`) returns
  early while `!ntp_synced()`; a plain `settimeofday` leaves the kernel unsynced, so the
  firmware clock is **not** rewritten. Persistence therefore comes from our own floor file, not
  from the hardware.
- **Nothing in userspace ever set the clock.** `grep -rn "clock_settime\|settimeofday" playos-init/src/`
  matches only the game seccomp deny-list (`src/security/seccomp_filter.c:101-102`), which must stay.
- **The shell already has a clock and hides it.** `playos-shell/src/main.c:385`
  `shell_clock_text()` returns 0 — no time drawn — when the year is below 2020. Today the status
  bar silently omits the clock; the moment the clock becomes correct, a UTC time appears on a
  handheld unless this sprint decides the offset question.
- **There is no timezone data.** `localtime_r()` in the shell therefore renders UTC.
- **There is no Settings → System tab.** Settings is a five-tab panel — Display, Audio, Power,
  Input, Appearance (`enum playos_settings_tab`, `playos-shell/include/shell.h:49`). Updates,
  install, screenshots, restart and power live in the **System column of the Media Bar root**
  (`screen_system.c`). Clock UI must follow that structure, not invent a tab.
- **`/data/system` and `/data/config` already exist.** `playos_data_create_dirs()`
  (`playos-init/src/mount.c:1884`) creates them every boot. Only the clock *file* is new.
- **DNS works once the link is up:** `/etc/resolv.conf` is a symlink to `../run/resolv.conf` in
  the built rootfs and dhcpcd writes through it, so hostname servers resolve.
- **init has no synchronous view of the network.** `NetworkStatus` is relayed to `playos-net`
  (`relay_network_request`, `ipc_handler.c:309`); init never learns the route state itself.
- **The busybox applet set is implicit.** `playos_ally_defconfig:58` points
  `BR2_PACKAGE_BUSYBOX_CONFIG` at `board/common/busybox.config`, which names only 24 options.
  Everything else takes **busybox's own `default y`** — `coreutils/Config.in:150` (date),
  `networking/Config.in:810` (ntpd) and `util-linux/Config.in:318` (hwclock) are all `default y`
  — which is why the built `output/ally/build/busybox-1.38.0/.config` has 891 `=y` symbols. So
  the set is reproducible in practice but pinned by upstream defaults, not by us: a busybox bump
  can change it silently. T10 names what we depend on and disables what ADR-0017 rejects.

### Gotchas that will cost hours

- **Do not enable `RTC_CLASS`/`RTC_DRV_CMOS` "to fix the clock".** The x86 platform clock already
  does the job, and adding the class driver creates a second source touching the same hardware —
  the classic `rtc_cmos` vs x86-CMOS conflict. It also creates a `/dev/rtc0`, which invites a
  `hwclock --systohc` call that buys nothing: the floor file is already exact to the second.
- **`RTC_HCTOSYS` would make a wrong RTC look authoritative.** Another reason to leave it off;
  plausibility is checked in userspace instead.
- **Never block the PID 1 loop for a network round trip.** An SNTP exchange is two packets and a
  timeout; implement it as a poll-driven state machine, exactly like the existing IPC handling.
- **`playos_wait_for_ipc()` polls a fixed `struct pollfd fds[3]` with a hardcoded 1000 ms
  timeout** (`main.c:87-115`). A 1500 ms reply deadline cannot be honoured at 1 Hz granularity:
  add the SNTP fd and compute the timeout as `min(1000, deadline - now)`.
- **Do not ask `playos-net` whether there is a route.** It answers asynchronously to the
  requesting client; init would have to invent correlation state. Read `/proc/net/route`.
- **POSIX `TZ` offsets are inverted** (`UTC-2` means +2 hours). Do not format time by
  constructing `TZ` strings; add the offset to a `gmtime_r()` result instead.
- **Do not treat NTP as authenticated.** It is not. See §Trust model — the update path's
  integrity must never depend on the clock.
- Buildroot may not rebuild busybox for a config change; verify with `busybox --list` inside the
  built squashfs, not in `output/<target>/target` alone.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 47 — System Time and a Trustworthy Clock.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-47.md — the complete,
agent-ready spec — then /home/nikmes/playos/playos-spec/src/adr/ADR-0017-system-time.md,
/home/nikmes/playos/playos-spec/src/security-model.md, playos-init/AGENTS.md and
playos-refdistro/AGENTS.md.

WORK ISOLATED: you may change playos-init, playos-refdistro, playos-shell, playos-runtime and
playos-tools. Every other repository is read-only reference. The close-out task S47-T12 is
coordinator-owned — do NOT do it. Do NOT change kernel configs; the x86 persistent clock already
works and ADR-0017 explains why RTC_CLASS stays off.

DELIVERABLE: the Ally boots to a correct clock without a manual step; the clock survives reboot
through /data/system/clock and survives suspend through the kernel's own resume correction;
/run/playos/time/status reports synced/unsynced truthfully; update and account code can require a
valid clock through one IPC call; the shell's System column opens a Date & Time scene and the
status-bar clock shows local time once synced and stays hidden when it is not; a clean image
build produces a reproducible busybox applet set that includes `date`. No NTP round trip ever
blocks PID 1.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-init status -sb && git -C playos-init
log --oneline -3 (same for the other four), then read playos-init/src/main.c (poll loop),
src/ipc_handler.c (handle_message), src/shutdown.c:131, src/init.c (state struct), and
br2-external/board/common/busybox.config. Commit per task. Run `cmake -B build -DBUILD_TESTS=ON
&& cmake --build build && ctest --test-dir build --output-on-failure` in playos-init and
`tools/check-sprints.sh` in playos-spec before finishing.
```

---

## Decisions locked

1. **No kernel change.** The x86 platform persistent clock already seeds `CLOCK_REALTIME` at
   boot and accounts for sleep time on resume. `RTC_CLASS` stays off, there is no `/dev/rtc0`,
   and no `hwclock` call is added. This decision is the one most likely to be "helpfully" undone
   by a later agent — see the gotchas.

2. **Userspace owns plausibility, persistence and sync.** A clock is *plausible* when its year
   is ≥ 2024. The firmware clock on these devices is routinely wrong, so "the kernel gave us a
   time" proves nothing and is checked explicitly at boot and after resume.

3. **SNTP lives in PID 1 as a non-blocking state machine**, in a new
   `playos-init/src/time_sync.c`. Two UDP packets, no TLS, no CA store, no forks — this is not
   the S23 case, where libcurl justified a helper process. The socket sits in the existing poll
   set with a deadline; PID 1 never sleeps on the network.

4. **One status contract, one writer.** `playos-init` writes
   `/run/playos/time/status` (mode 0644) and exposes `TimeStatus`/`SyncClock`/`SetClock` over
   the control socket. No other component runs NTP or reads the persistent clock. Consumers ask
   init.

5. **A stored last-known-good time is the persistence mechanism.** `/data/system/clock` records
   the last accepted time atomically. At boot init uses it when the firmware clock is
   implausible **or when the floor is ahead of it** — time only moves forward, so a firmware
   clock behind a time we once synced is demonstrably wrong. (Learned on device: a 2025 firmware
   clock clears the ≥ 2024 plausibility bar, and trusting it left the device 578 days wrong for
   the whole Wi-Fi association.) This is the *only* persistence mechanism: a clock step does not
   reach the CMOS, and adding one would require enabling the RTC class driver that decision 1
   rejects. A restored value is reported as `source:"floor"` and never counts as synced.

6. **Step, never slew.** If the absolute offset exceeds 500 ms, set the clock; below that,
   ignore the reply. PlayOS is not a time server and has no long-running discipline loop.

7. **Sync is event-driven, not a daemon.** Attempt a sync (a) once the network is up at boot,
   (b) after `playos_suspend()` returns — where the check is a *verification*, because the
   kernel has already corrected the clock; it re-syncs only when the clock is implausible or the
   last sync is more than 6 hours old; and (c) on an explicit request from a consumer. There is
   no `playos-timed` process and no periodic wakeup.

8. **The system clock stays UTC.** The display offset is a setting (`time_offset_min`), applied
   by the shell when formatting; no `tzdata` package and no `TZ` string games. DST is explicitly
   out of scope.

9. **Manual time set is allowed and is not authoritative.** The Media Bar System column gains a
   *Date & Time* scene offering *Sync now* and manual entry (offset + date/time), because the
   Settings panel is a fixed five-tab layout that this sprint will not change.

10. **Time never gates signature verification.** Update bundles are verified by Ed25519, which is
    time-independent. A wrong or spoofed clock may break TLS, and therefore availability or
    confidentiality, but it must never make a forged bundle verify. See §Trust model.

11. **The busybox applet set is pinned where it matters.** The rootfs config names `date`
    explicitly, disables busybox `ntpd` and `hwclock` (ADR-0017 uses neither, and shipping them
    invites a second time policy), and leaves the rest on busybox's defaults — reproducing 891
    applets in our config would be maintenance without benefit. `date` must exist in a clean
    build; nothing may assume it came from a previous build directory.

12. **Dev tooling gets first-class verbs.** The `playos-devd` daemon (dev images only) gains
    `time status|sync|set <epoch>` ops, and the CLI/MCP in `playos-tools` mirror them, so the
    clock can be tested without a reboot or a USB cycle.

---

## Design

### Clock states

| State | Meaning | `source` | UI |
|---|---|---|---|
| `unsynced` | firmware clock implausible, no floor file, or the last sync failed | `—` | clock hidden, "Time not set" row |
| `floor` | restored from `/data/system/clock`, not verified | `floor` | clock shown, marked approximate |
| `manual` | set by the user | `manual` | clock shown, marked approximate |
| `firmware` | firmware clock was already plausible; no NTP yet | `firmware` | clock shown |
| `synced` | last SNTP exchange was accepted | `ntp` | clock shown, no marker |

`synced` decays: if the last successful sync is older than 24 h while the device is awake, the
next consumer request triggers a re-sync but the state stays `synced` until it fails.

### Boot sequence

```
kernel: timekeeping_init → read_persistent_clock64() → CMOS/EFI wall clock
init:
  1. if year < 2024, or the floor file is ahead of the firmware clock by > 5 s
     → clock_settime(floor), source=floor
  2. if year < 2024 → source=unsynced, log once, continue boot (never fail boot on time)
  3. otherwise source=firmware
  4. write /run/playos/time/status
  5. on the first 1 Hz tick that sees a default route in /proc/net/route
     (dest 00000000, flags RTF_UP|RTF_GATEWAY) → arm the SNTP state machine
```

Boot never blocks on time. A device with no network reaches the shell in the same time as today.

### SNTP state machine (init)

```
idle → wait_network → send(server i) → await_reply (deadline 1500 ms)
       ├─ good reply → apply → write status → persist → done
       ├─ bad reply  → try server i+1
       └─ timeout    → try server i+1
   after 3 servers: backoff 30 s, up to 3 rounds, then report unsynced + reason
```

The socket joins `playos_wait_for_ipc()`'s poll set and the loop timeout becomes
`min(1000 ms, next deadline)`. All state lives in `struct playos_init_state` (`src/init.c:13`),
zeroed by `playos_init_state_init()` — no allocation, no new process.

- Request: 48-byte SNTP v4 packet, mode 3, transmit timestamp from `CLOCK_REALTIME` plus a
  monotonic jitter component. No RNG requirement — the origin check is for matching, not
  security.
- Reply validation: mode 4, `leap != 3`, `stratum` in 1..15, originate timestamp equals ours,
  receive and transmit timestamps non-zero, root delay < 2 s.
- Offset `= ((T2−T1) + (T3−T4)) / 2`, delay `= (T4−T1) − (T3−T2)`. Discard when
  `|delay| > 1.5 s`.
- Resulting year must fall in `[2024, build_year + 5]`; otherwise `ntp_bad_reply`.
- Servers come from `/data/config/ntp.conf` (one **numeric address** per line) when present,
  else Cloudflare `162.159.200.1`, Google `216.239.35.0`, Cloudflare `162.159.200.123`.
  Hostnames are rejected with a log line: `getaddrinfo` can block for seconds against a dead
  resolver, which PID 1 must never do. A site with its own NTP server puts its IP in the file.

### Persistence

| Artifact | Written when | Purpose |
|---|---|---|
| `/data/system/clock` | after an accepted sync, after a manual set, on clean shutdown, before suspend | the only cross-reboot source; restored at boot when the firmware clock is implausible |
| `/run/playos/time/status` | on every state change | the single source other components read |

`/data/system/clock` is written `.part` → fsync → rename, contains a single decimal epoch, and is
rejected if it is not parseable or is more than one day in the future. Nothing writes the RTC:
see decisions 1 and 5.

### Suspend and resume

The kernel corrects the clock from the persistent clock on resume, so the expected drift is
zero. `playos_suspend()` (`src/shutdown.c:131`) is a blocking call in PID 1 that returns after
resume; on return, init re-reads `CLOCK_REALTIME`, re-checks plausibility, writes the status
file, and arms a sync only when the clock is implausible or the last sync is over 6 hours old.
If the firmware clock was implausible, the clock is re-seeded from the floor file first. Do not
sleep or block here.

### Status and IPC

`/run/playos/time/status`:

```json
{"v":1,"synced":true,"source":"ntp","at":1796512345,"offset_ms":-32,
 "last_sync":1796512300,"reason":null}
```

Control-socket additions — **additive, so `PLAYOS_IPC_PROTOCOL_VERSION` stays 1**. Replies go
back on the requesting connection exactly like `QueryStatus` (`ipc_handler.c:319`); event
broadcasts use `playos_ipc_emit_to_shell()`. Message-name constants belong in
`playos-init/ipc/ipc.h` beside `PLAYOS_IPC_TYPE_SET_PERF_PROFILE`:

| Message | Direction | Body |
|---|---|---|
| `TimeStatus` | shell/devd → init | `{}` |
| `TimeStatusResult` | init → caller | the status object above, plus `"pending": true` while a round is in flight |
| `SyncClock` | shell/devd → init | `{"force": false}` |
| `SetClock` | shell/devd → init | `{"epoch": 1796512345}` |

Reasons: `no_network`, `ntp_timeout`, `ntp_bad_reply`, `clock_implausible`, `manual`.
`SetClock` sets `source:"manual"`, writes the floor file, and never clears an existing
`last_sync`.

`SyncClock` arms a round and replies immediately with `"pending":true` — PID 1 must not block on
a network exchange, so the caller polls `TimeStatus` until `pending` clears (the shell polls from
its update loop, the CLI polls for up to 12 s).` The display offset is *not* part of this message: it is a shell setting
(`time_offset_min`), persisted by the shell, and has no bearing on the system clock.

### Shell

- **System column, not a Settings tab.** The Media Bar root's System column gains a **Date &
  Time** item that opens a new `SCREEN_TIME` scene in `screen_time.c` — copy the simple-scene
  shape of `screen_about.c` (`screen_time_enter/update/draw`, one value in the `SCREEN_*` enum,
  `include/shell.h:31`). The five Settings tabs are not touched.
- **System splits into System and Power** (user request during implementation). The rail gains a
  fifth category: *System* keeps maintenance (update, install, screenshot, about, screenshots,
  Date & Time) and *Power* owns the shutdown-ish actions (sleep, restart, power off). The
  Settings *Power* tab keeps battery and temperatures read-only and exposes the performance
  profile as an adjustable row (Balanced / Performance / Power Save); the sleep/restart/power-off
  actions belong on the rail, not in the tab. Sleep calls the same
  `playos_trusted_suspend()` as the in-game overlay, so init's post-resume clock verification
  applies. No confirmation: unlike power off, it is recoverable with the power button.
  This changes `enum media_bar_category`, the label/icon tables, the per-category item lists in
  `media_bar.c` and the action dispatch; `screen_power_activate()` is new and
  `screen_system_activate()` loses its last three cases. A `sliders` category icon was added
  (the `power` glyph now belongs to the Power column).
- **The System column is positional and lives in three places.** Adding one item is a
  four-place edit, and the indices are positional, so inserting in the middle renumbers every
  later `case`:

  | Place | Change |
  |---|---|
  | `src/media_bar.c:124` | `return 9;` → `10` for `MEDIA_BAR_SYSTEM` |
  | `src/media_bar.c:198` | `static const char *names[9]` → `[10]`, plus the label and the `idx > 8` bound |
  | `src/screen_system.c:25` | the `switch (item)` gains a case — **append at index 9** rather than inserting, to avoid renumbering |
  | `include/shell.h:31` | one `SCREEN_TIME` value in the `SCREEN_*` enum |

  System column: Check for Update, Apply Update, Restart to Apply, Install PlayOS, Screenshot,
  About, Screenshots, Date & Time.
  Power column: Sleep, Restart, Power Off (each is three places: count, label array, case).
- **The scene** shows the status line (`Synced 2 min ago` / `Not set` / `Manual`), **Sync now**,
  a **UTC offset** stepper (±15 min), and **Set manually** as D/M/Y and HH:MM steppers — no OSK
  and no text entry. A confirms, B backs out.
- **Store:** add `int time_offset_min;` to `struct shell_settings` (`src/settings.h:19`) and a
  **flat** JSON key `time_offset_min` to `parse_store()` and the writer in `settings.c` (the
  store uses `theme`, `status_bar`, `hdmi_mode` — no dotted paths). Default 0.
- **Status bar:** `shell_clock_text()` (`main.c:385`) keeps its "< 2020 → hide" rule and formats
  from `gmtime_r()` plus `time_offset_min`, so no `TZ` is required. `floor` and `manual` render a
  small "≈" marker.
- **Polling:** the scene requests `TimeStatus` on entry and every 30 s while it is open. Do not
  poll globally — the shell's idle rate is deliberate (see the memory map's settled list).

### Dev tooling (dev images only)

Three layers that already exist; follow their shape rather than adding a fourth:

| Layer | File | Change |
|---|---|---|
| Device daemon op | `playos-refdistro/src/playos-devd/main.c` | `time`, `time_sync`, `time_set` branches beside `display`/`config` (~:3754) and in the capability list (~:1388) |
| CLI | `playos-tools/tools/playos-dev/playos_dev.py` | `time` subparsers (`status`/`sync`/`set`) beside `display`/`config` (~:1183) |
| MCP | `playos-tools/tools/playos-dev/playos_dev_mcp.py` | `time_status`, `time_sync`, `time_set` wrappers |

`playos-devd time status` prints the status JSON; `time sync` forces a round and waits for the
result; `time set <epoch>` issues `SetClock` with `source:"manual"`. There is no new daemon and
nothing ships in production.

### Trust model

NTP is unauthenticated: an on-path attacker can move the clock. What that buys and does not buy:

- **Cannot** forge an update or a manifest — Ed25519 verification is independent of the clock.
- **Can** cause a denial of service (everything TLS fails) and can widen the window in which an
  *expired* certificate is accepted for a host the attacker does not control.
- **Mitigation:** signature-first verification everywhere (S23, S24); certificate validity is
  treated as defence in depth, not as the integrity mechanism; a replay window is bounded by the
  signed manifest's own version and payload hashes.

NTS (RFC 8915) is post-MVP; the design keeps the server list configurable so it can be added
without changing callers.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | This doc, `ADR-0017`, `SUMMARY.md`, `roadmap.md`, the S23/S25 amendments |
| `playos-init` | `time_sync.c` state machine, boot seeding, floor file, status writer, IPC handlers, post-resume verification, seccomp untouched |
| `playos-refdistro` | explicit rootfs busybox config (incl. `CONFIG_DATE`); devd `time` ops + capabilities |
| `playos-shell` | `SCREEN_TIME` scene, System-column entry, flat `time_offset_min` setting, offset-correct status-bar clock |
| `playos-runtime` | `playos_trusted_time_status`/`_sync_clock`/`_set_clock` client helpers |
| `playos-tools` | CLI `time` subcommands and MCP wrappers |
| `playos-memorymap` | STATUS row, a time recipe, a gotcha for the clock traps |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S47-T1 | ADR-0017 + this sprint reviewed; S23/S25 amended to consume the contract | `spec` | not started |
| S47-T2 | `time_sync.c`: packet encode/decode, validation, offset/delay math, clamp — plus host tests | `init` | not started |
| S47-T3 | Poll-loop integration, `/proc/net/route` arming, 3-server/backoff policy, reasons | `init` | not started |
| S47-T4 | Boot seeding: plausibility check, floor restore, status writer | `init` | not started |
| S47-T5 | Persistence: atomic floor write on sync/manual/shutdown, reject a bad or future file | `init` | not started |
| S47-T6 | Suspend hook: verify after `playos_suspend()` returns, re-seed from floor if needed, arm one sync | `init` | not started |
| S47-T7 | `PLAYOS_IPC_TYPE_*` in `ipc/ipc.h`, dispatch in `handle_message()`, runtime client helpers, host tests | `init`, `runtime` | not started |
| S47-T8 | `screen_time.c` + `SCREEN_TIME`; the four-place System-column edit (`media_bar.c` ×2, `screen_system.c`, `shell.h`); `time_offset_min` in the store; status-bar offset and ≈ marker | `shell` | not started |
| S47-T9 | devd ops + capabilities, CLI subcommands, MCP wrappers | `refdistro`, `tools` | not started |
| S47-T10 | Pin the rootfs busybox time applets (`date` on, `ntpd`/`hwclock` off); verify `date` in the built squashfs | `refdistro` | not started |
| S47-T11 | QEMU harness (local SNTP server, no-network, implausible clock), Ally E2E incl. suspend | all | not started |
| S47-T12 | Close-out: STATUS, recipe, gotcha, pins, S23 unblock, release note | docs | coordinator |

---

## Acceptance Criteria (exit)

1. A clean Ally install with Wi-Fi reaches a correct time automatically; `date` is within 2 s of
   a reference clock and `/run/playos/time/status` reports `"synced":true`.
2. The clock survives a reboot: after rebooting, `date` is within 60 s of the pre-reboot value
   *before* any network is available, restored from `/data/system/clock`. Nothing about this
   depends on `/dev/rtc0`, which still does not exist.
3. A boot with no network completes in the same time as today, ends `unsynced`, shows no bogus
   time in the status bar, and an update check returns `no_network` (not `clock_invalid`).
4. Suspend for ≥ 60 s and resume: the clock is correct within 2 s of resume (the kernel's
   persistent-clock correction, verified, not re-implemented), the status file is rewritten, and
   a running game still receives `RESUME`.
5. A firmware clock set to 2019 in the BIOS does not produce a 2019 clock: the floor file or a
   sync wins, and the state says which.
6. The status-bar clock appears once a plausible time exists, respects the configured UTC
   offset, and is marked approximate for `floor`/`manual`.
7. Manual set from the System column works with no network, survives a reboot through the floor
   file, and reports `source:"manual"`.
8. PID 1 never blocks on time: with an unreachable NTP server, supervision, reaping and the
   shell stay responsive throughout the retry rounds.
9. `busybox --list` inside the built squashfs contains `date` and does **not** contain `ntpd`
   or `hwclock`; the config file names each of those three decisions.
10. `playos-devd time status|sync|set` works over LAN and the CLI/MCP mirror it.
11. Host tests cover packet validation (mode, stratum, leap, origin, zero timestamps), offset and
    delay math, the clamp, floor-file parsing and rejection, and status JSON.
12. Production image: no devd, no SSH, time still syncs and persists.
13. No kernel config change is shipped by this sprint, and no `hwclock` call exists.

---

## Test Strategy

- **Host (`playos-init` `ctest`):** a new `test_time_sync` target registered in `CMakeLists.txt`
  beside `test_init_state` (~:134), driven by a table of crafted 48-byte replies — valid, kiss-o'-
  death (stratum 0), leap=3, wrong origin, zero timestamps, absurd offset, delay above threshold.
  Plus floor-file cases (missing, corrupt, future-dated, valid) and status serialisation.
- **QEMU (`scripts/qemu-*-check.sh` pattern):** a tiny UDP responder in the harness answers SNTP,
  so the end-to-end path is exercised without the internet. Cases: valid reply, no responder
  (timeout/backoff), no default route (`no_network`), responder one day off (accepted), responder
  ten years off (clamped/rejected).
- **Device (Ally):** clean install with Wi-Fi → time correct; reboot → floor restores it; suspend
  60 s → still correct and status rewritten; firmware clock forced to 2019 → floor wins; `devd
  time` verbs over LAN; status-bar clock visible with the configured offset.
- **Regression:** S23's preconditions now call this contract — verify `no_network` vs
  `clock_implausible` still map correctly after the amendment.

---

## Risks

| Risk | Mitigation |
|---|---|
| Someone "fixes" the clock later by enabling `RTC_CLASS` and `hwclock` | decision 1 and the first gotcha say why not; acceptance 13 fails the build review if a kernel config change appears |
| The firmware clock changes on its own (BIOS update, dead battery) | plausibility check at boot and after resume, floor file as the source of truth, `source` recorded in the status |
| A clock step never reaches the CMOS, so a *very* early boot reads a stale clock | init sets it from the floor within the first second, before the shell draws and before any TLS consumer starts |
| UDP 123 blocked (captive portal, hotel, corporate) | bounded retries, `ntp_timeout` reason, manual set, documented as the expected failure |
| NTP spoofing moves the clock | signature-first verification (decision 10); TLS treated as defence in depth; NTS post-MVP |
| Fixing the busybox config changes the applet set and image size | T10 measures the delta and records it; the explicit list means no future drift |
| Shell time formatting regressions on the 1080p bar | the ≈ marker and hidden-when-unsynced rules keep the layout stable; screenshot checks in T8 |

---

## Result

**Shipped (2026-12-06):**

| Repo | Commit | Content |
|---|---|---|
| `playos-init` | `da61a62` | `time_sync.c` state machine, floor file, status contract, IPC, resume hook; `test_time_sync` |
| `playos-runtime` | `a633a82` | `playos_trusted_time_status`/`_sync_clock`/`_set_clock` |
| `playos-shell` | `8976842` | `SCREEN_TIME`, `time_offset_min`, approximate marker, System/Power column split |
| `playos-refdistro` | this change | devd `time` ops, busybox pins, `versions.lock` |
| `playos-tools` | `4353664` | `playos-dev time status|sync|set`, MCP `dev_time` |

**Verified**

- Host tests: `playos-init` 7/7 (packet validation, offset/delay maths, plausibility, status
  fields), `playos-runtime` 1/1, `playos-shell` 4/4.
- **Live SNTP from the host**, through the real state machine: synced with `216.239.35.0` at
  −3 ms after failing over from the first server, so the retry and validation paths ran.
- Image contents inside `rootfs.squashfs`: the shell carries the scene, init carries the state
  machine, busybox has `date` and no `ntpd`/`hwclock`.

**Bugs found while implementing**

- `capture_store()` rebuilt the settings store from UI state, so any unrelated settings change
  would have reset `time_offset_min` to 0. Fixed by carrying the value over.
- A refused `clock_settime` was reported as a successful sync. It now fails the round.

**Bugs found on device (first install, 2026-12-06)**

- `/run/playos/time/` was never created, so the status file silently never existed. Both
  directories are now made before the first write.
- `offset_ms` was an `int`; a 578-day correction wrapped to `-1556070852` in the API. It is now
  64-bit end to end (init, devd).
- The floor file was ignored for 60 s because a 2025 firmware clock passes "plausible". Fixed by
  the ahead-of-firmware rule in decision 5.
- **The floor rule then could not fire at all.** `floor_read()` rejected any value more than a
  day in the future *relative to `time(NULL)`* — but when the firmware clock is the broken thing,
  a correct floor is legitimately "in the future" by months, so it was always discarded. Validity
  is now bounded against the **build year**, not the current clock, and covered by
  `test_floor_validity` (a 2026 floor must be accepted while the clock says 2025).

**Drift from the specification text, corrected above**

- Servers must be numeric addresses (no DNS in PID 1); the draft said hostnames resolve through
  `playos-net`.
- `SetClock` carries no `offset_min`; the offset is a shell setting.
- The post-resume sync is conditional (implausible or stale), not unconditional.

**Verified on the Ally — manual path (first install, 2026-12-06)**

- `playos-dev time set <epoch>` moved the clock, reported `source:"manual"`, `synced:false`, and
  rewrote `/data/system/clock`.
- `playos-dev time sync` brought it back: the log shows `synced with 162.159.200.1: offset
  120950 ms`. The *reply* was stale because arming is instant — that produced the `pending`
  field and the polling described above.

**Verified on the Ally (first install, 2026-12-06)**

- `date` read `2025-05-07` at boot and `2026-12-06 16:12 UTC` after sync; the log shows
  `synced with 162.159.200.1: offset 49983536700 ms`.
- `/data/system/clock` contains the synced epoch.
- `playos-dev time status` over LAN returns `{"synced":true,"source":"ntp"}`.
- `/dev/rtc0` is absent, as designed.

**Verified on the Ally — second install, clean reboot through the Power column (2026-12-06)**

```
[ 2.887] [time ] using floor 1796576937 over firmware 1746593594
[ 3.502] [time ] no default route yet; waiting
[22.030] [time ] round 1 failed (ntp_timeout); backing off
[53.610] [time ] synced with 216.239.35.0: offset 194760 ms
[365.180] [time ] synced with 162.159.200.1: offset 353 ms
```

- **The floor rule fires at 2.9 s**: a 2026 floor beats the firmware's 2025 clock, so the
  displayed time is right before any network. This is the check the whole floor mechanism exists
  for, and the reason the `floor_read()` bug mattered.
- Round 1 timing out and round 2 succeeding is the retry path doing its job during a slow Wi-Fi
  association.
- `/run/playos/time/status` is present and truthful; the Date & Time scene shows
  `Synced N s ago`; the status-bar clock is offset-correct and loses its `~` on sync.
- The System/Power split renders as two columns and Sleep/Restart act on the right indices.

**Parked**

1. ~~Suspend ≥ 60 s on the final image~~ — verified by Sprint 97 on 2026-12-26 (s2idle
   entry/exit, clock/NTP status after wake, 4 cycles including a power-button wake).
2. Wi-Fi profile persistence across reboot — user-reported: the passphrase is requested again
   after a reboot even though the profile was saved. This is `playos-net` (S16), not this
   sprint; it also blocked automated verification for most of the session.
