# Sprint 47 — System Time and a Trustworthy Clock

**Goal:** Give PlayOS a correct wall clock on every boot, keep it correct across suspend and
reboot, and expose it through one contract that every TLS-using component shares — so that
update delivery, the marketplace and account linking never each invent their own NTP call,
and so the shell's clock never shows a wrong time or silently disappears.

**Primary outcome:** a freshly installed Ally with Wi-Fi shows the right date and time within
seconds of the network coming up, keeps it after a reboot and a suspend, reports
`{"synced":true,"source":"ntp"}` at `/run/playos/time/status`, and previous sprints'
HTTPS code can require a valid clock with a single call instead of doing time work itself.

**Status:** 🟡 Specified (2026-12-06) — implementation not started.

**Sequencing:** no predecessor; parallel-safe with everything. **Gates:** [Sprint 23](Sprint-23.md)
(internet updates), [Sprint 24](Sprint-24.md) (marketplace), [Sprint 25](Sprint-25.md) (account
linking — its ±60 s `exp` skew tolerance assumes a roughly correct clock). Touches
`playos-init`, `playos-refdistro`, `playos-shell`, `playos-runtime` and `playos-devd`
(refdistro). Kernel-config and busybox-config edits collide with any in-flight image work.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-refdistro playos-shell playos-runtime playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0017](../adr/ADR-0017-system-time.md) (written by T1), this
sprint, `security-model.md` (the trust zones this must not weaken), `playos-init/AGENTS.md`,
`playos-refdistro/AGENTS.md`, and [Sprint 23](Sprint-23.md) §Network and time preflight (the
first consumer).

### State of the world (condensed — still authoritative, verified 2026-12-06)

- **There is no RTC in the image.** `output/ally/build/linux-6.12.103/.config` contains
  `# CONFIG_RTC_CLASS is not set`; the fragment `br2-external/board/ally/linux.config` has no
  RTC lines at all. `CONFIG_RTC_LIB=y` and `CONFIG_RTC_MC146818_LIB=y` are present but
  pointless without `RTC_CLASS`. So the kernel can neither read the hardware clock at boot nor
  correct the clock after suspend.
- **The clock comes from firmware and is wrong.** A clean Ally install on 2026-12-06 reported
  `Wed May 7 03:04:01 UTC 2025`. Nothing in `playos-init` ever sets the clock —
  `grep -rn "clock_settime\|settimeofday\|hwclock" playos-init/src/` matches only the game
  seccomp deny-list (`src/security/seccomp_filter.c:101-102`), which must stay.
- **The shell already has a clock and hides it.** `playos-shell/src/main.c:385`
  `shell_clock_text()` returns 0 — no time drawn — when the year is below 2020. Today the
  status bar silently omits the clock; the moment the clock becomes correct, a UTC time
  appears on a handheld unless this sprint decides the offset question.
- **There is no timezone data.** `localtime_r()` in the shell therefore renders UTC.
- **The busybox applet set is not reproducible.** `playos_ally_defconfig:58` sets
  `BR2_PACKAGE_BUSYBOX_CONFIG="$(BR2_EXTERNAL_PlayOS_PATH)/board/common/busybox.config"`, and
  that file is the 24-line Sprint 0 initramfs config (`date` and `hwclock` are not in it).
  Yet the built `output/ally/build/busybox-1.38.0/.config` has 891 `=y` symbols including
  `CONFIG_DATE=y`, `CONFIG_HWCLOCK=y`, `CONFIG_NTPD=y` — residue from an earlier build that
  `make oldconfig` preserved. Buildroot's own default has `# CONFIG_NTPD is not set`. A clean
  build therefore ships a *different* applet set than the image on the device. Do not assume
  any applet exists until T3 makes the set explicit.
- **`playos_suspend()` is a blocking call in PID 1.** `playos-init/src/shutdown.c:131` writes
  `mem` to `/sys/power/state` and returns after resume, logging `system resumed`. That is the
  only post-resume hook that exists and the natural place to re-check the clock.
- **No consumer may call NTP itself.** Sprint 23 currently specifies its own preflight;
  T8 of this sprint replaces that with a call into this contract, and S24/S25 inherit it.

### Gotchas that will cost hours

- **`RTC_HCTOSYS` sets the clock from the RTC at boot and can make a bad RTC look authoritative.**
  If the Ally's firmware clock is unset, enabling RTC support alone will happily boot you into
  1970 or 2025 again. The plausibility check is what saves you; RTC support is not a fix by
  itself.
- **busybox `hwclock` needs `/dev/rtc0`** — which does not exist until `RTC_CLASS` and
  `RTC_DRV_CMOS` are enabled. Until then `--systohc` fails silently in a script and noisily
  otherwise.
- **Never block the PID 1 loop for a network round trip.** An SNTP exchange is two packets and
  a timeout; implement it as a poll-driven state machine, exactly like the existing IPC
  handling. A 3-second `sleep` in PID 1 delays reaping and supervision.
- **POSIX `TZ` offsets are inverted** (`UTC-2` means +2 hours). Do not format time by
  constructing `TZ` strings; add the offset to a `gmtime_r()` result instead.
- **Do not treat NTP as authenticated.** It is not. See §Trust model — the update path's
  integrity must never depend on the clock.
- Buildroot may not rebuild busybox for a config change; see
  `playos-memorymap/RECIPES/` and verify with `busybox --list` inside the squashfs, not in
  `output/<target>/target` alone.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 47 — System Time and a Trustworthy Clock.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-47.md — the complete,
agent-ready spec — then /home/nikmes/playos/playos-spec/src/adr/ADR-0017-system-time.md,
/home/nikmes/playos/playos-spec/src/security-model.md, playos-init/AGENTS.md and
playos-refdistro/AGENTS.md.

WORK ISOLATED: you may change playos-init, playos-refdistro, playos-shell and playos-runtime.
Every other repository is read-only reference. The close-out task S47-T10 is
coordinator-owned — do NOT do it.

DELIVERABLE: the Ally boots to a correct clock without a manual step; the clock survives
reboot and suspend; /run/playos/time/status reports synced/unsynced truthfully; update and
account code can require a valid clock through one IPC call; the shell's status-bar clock
shows local time once synced and stays hidden when it is not; a clean image build produces a
reproducible busybox applet set. RTC support is enabled in the Ally and QEMU kernel configs.
No NTP round trip ever blocks PID 1.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-init status -sb && git -C playos-init
log --oneline -3 (same for the other three repos), then read playos-init/src/main.c (poll
loop), src/ipc_handler.c, src/shutdown.c:131, src/init.c (state struct), and
br2-external/board/ally/linux.config. Commit per task. Run `cmake -B build -DBUILD_TESTS=ON &&
cmake --build build && ctest --test-dir build --output-on-failure` in playos-init and
`tools/check-sprints.sh` in playos-spec before finishing.
```

---

## Decisions locked

1. **The kernel owns the hardware clock.** Enable `CONFIG_RTC_CLASS`, `CONFIG_RTC_HCTOSYS=y`
   and `CONFIG_RTC_DRV_CMOS=y` in the Ally, Intel and QEMU kernel configs. The kernel then
   seeds the clock from the RTC at boot and corrects it across suspend. Userspace does not
   open `/dev/rtc` to read time; it only writes the RTC back after a good sync.

2. **Userspace owns plausibility, persistence and sync.** A clock is *plausible* when its year
   is ≥ 2024. RTC support makes a bad RTC look valid, so plausibility is checked explicitly at
   boot and after resume, never inferred from "the kernel gave us a time".

3. **SNTP lives in PID 1 as a non-blocking state machine**, in a new
   `playos-init/src/time_sync.c`. Two UDP packets, no TLS, no CA store, no forks — this is not
   the S23 case, where libcurl justified a helper process. The socket sits in the existing
   poll set with a deadline; PID 1 never sleeps on the network.

4. **One status contract, one writer.** `playos-init` writes
   `/run/playos/time/status` (mode 0644) and exposes `TimeStatus`/`SyncClock`/`SetClock` over
   the control socket. No other component runs NTP or reads the RTC. Consumers ask init.

5. **A stale clock is better than 1970.** `/data/system/clock` records the last good time
   atomically. If the RTC is implausible at boot and the file exists, init sets the clock from
   it and marks the source `floor`. This never counts as "synced".

6. **Step, never slew.** If the absolute offset exceeds 500 ms, set the clock; below that,
   ignore the reply. PlayOS is not a time server and has no long-running discipline loop.

7. **Sync is event-driven, not a daemon.** Attempt a sync (a) once the network is up at boot,
   (b) after `playos_suspend()` returns, and (c) on an explicit request from a consumer. There
   is no `playos-timed` process and no periodic wakeup.

8. **The system clock stays UTC.** The display offset is a setting
   (`config.time_offset_min`, from the S37 store), applied by the shell when formatting; no
   `tzdata` package and no `TZ` string games. DST is explicitly out of scope.

9. **Manual time set is allowed and is not authoritative.** Settings → System → Date & Time
   offers *Sync now* and manual entry (offset + date/time). A manual set reports
   `source:"manual"` and is never treated as proof of correctness by verification code.

10. **Time never gates signature verification.** Update bundles are verified by Ed25519, which
    is time-independent. A wrong or spoofed clock may break TLS, and therefore availability or
    confidentiality, but it must never make a forged bundle verify. See §Trust model.

11. **The busybox applet set becomes explicit.** The rootfs busybox config is completed so that
    `date`, `hwclock`, `sleep` and the shell applets are named rather than inherited from a
    stale build directory, and `ntpd` is *not* depended on. A clean build must reproduce the
    device's applet set.

12. **Dev tooling gets first-class verbs.** `playos-devd` (dev images only) gains
    `time status|sync|set <epoch>`, and the MCP surface mirrors them, so the clock can be
    tested without a reboot or a USB cycle.

---

## Design

### Clock states

| State | Meaning | `source` | UI |
|---|---|---|---|
| `unsynced` | no RTC, no floor file, or the last sync failed | `—` | clock hidden, "Time not set" row |
| `floor` | set from `/data/system/clock`, not verified | `floor` | clock shown, marked approximate |
| `manual` | set by the user | `manual` | clock shown |
| `rtc` | seeded from a *plausible* hardware RTC, no NTP yet | `rtc` | clock shown |
| `synced` | last SNTP exchange was accepted | `ntp` | clock shown, no marker |

`synced` decays: if the last successful sync is older than 24 h while the device is awake, the
next consumer request triggers a re-sync but the state stays `synced` until it fails.

### Boot sequence

```
kernel: RTC_HCTOSYS → CLOCK_REALTIME from /dev/rtc0   (if the RTC is plausible)
init:
  1. if year < 2024 and /data/system/clock exists → clock_settime(floor), source=floor
  2. if year < 2024 → source=unsynced, log once, continue boot (never fail boot on time)
  3. write /run/playos/time/status
  4. when the network reports a default route → arm the SNTP state machine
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

- Request: 48-byte SNTP v4 packet, mode 3, transmit timestamp from `CLOCK_REALTIME` plus a
  monotonic jitter component. No RNG requirement — the origin check is for matching, not
  security.
- Reply validation: mode 4, `leap != 3`, `stratum` in 1..15, originate timestamp equals ours,
  receive and transmit timestamps non-zero, root delay < 2 s.
- Offset `= ((T2−T1) + (T3−T4)) / 2`, delay `= (T4−T1) − (T3−T2)`. Discard when
  `|delay| > 1.5 s`.
- Resulting year must fall in `[2024, build_year + 5]`; otherwise `ntp_bad_reply`.
- Servers come from `/data/config/ntp.conf` (one host per line) when present, else
  `pool.ntp.org`, `time.cloudflare.com`, `time.google.com`. Resolution uses the resolver
  `playos-net` writes; there is no PlayOS-run pool and no hardcoded IP.

### Persistence

| Artifact | Written when | Purpose |
|---|---|---|
| `/data/system/clock` | after an accepted sync, on clean shutdown, before suspend | floor across reboots when the RTC is dead |
| `/dev/rtc0` | after an accepted sync (`hwclock --systohc`), best effort | floor the kernel can read itself |
| `/run/playos/time/status` | on every state change | the single source other components read |

`/data/system/clock` is written `.part` → fsync → rename, contains a single decimal epoch, and
is rejected if it is not parseable or in the future by more than a day.

### Status and IPC

`/run/playos/time/status`:

```json
{"v":1,"synced":true,"source":"ntp","at":1796512345,"offset_ms":-32,
 "rtc":true,"last_sync":1796512300,"reason":null}
```

Control-socket additions (`playos-v1` message set, same framing):

| Message | Direction | Body |
|---|---|---|
| `TimeStatus` | shell/devd → init | `{}` |
| `TimeStatusResult` | init → caller | the status object above |
| `SyncClock` | shell/devd → init | `{"force": false}` |
| `SetClock` | shell/devd → init | `{"epoch": 1796512345, "offset_min": 120}` |

Reasons: `no_network`, `ntp_timeout`, `ntp_bad_reply`, `clock_implausible`, `manual`.
`SetClock` sets `source:"manual"` and never clears an existing `last_sync`.

### Shell

- `shell_clock_text()` (`main.c:385`) keeps its "< 2020 → hide" rule and gains the offset:
  format from `gmtime_r()` and add `config.time_offset_min`, so no `TZ` is required.
- Settings → System gains **Date & Time**: current status line (`Synced 2 min ago` /
  `Not set` / `Manual`), **Sync now**, and a manual entry screen (Y-M-D, H:M, UTC offset in
  ±15 min steps, 15-minute granularity). Controller-only; A confirms, B cancels, per the
  shell's existing patterns.
- The status bar shows time only when the state is `rtc`, `floor`, `manual` or `synced`;
  `floor` and `manual` render with a small "≈" marker.

### devd / MCP (dev images only)

| Verb | Effect |
|---|---|
| `playos-devd time status` | prints the status JSON |
| `playos-devd time sync` | forces a sync round and waits for the result |
| `playos-devd time set <epoch>` | `SetClock` with `source:"manual"` |

MCP tools mirror these as `time_status`, `time_sync`, `time_set`. No new daemon; this is the
existing devd capability pattern.

### Trust model

NTP is unauthenticated: an on-path attacker can move the clock. What that buys and does not
buy:

- **Cannot** forge an update or a manifest — Ed25519 verification is independent of the clock.
- **Can** cause a denial of service (everything TLS fails) and can widen the window in which
  an *expired* certificate is accepted for a host the attacker does not control.
- **Mitigation:** signature-first verification everywhere (S23, S24); certificate validity is
  treated as defence in depth, not as the integrity mechanism; a replay window is bounded by
  the signed manifest's own version and payload hashes.

NTS (RFC 8915) is post-MVP; the design keeps the server list configurable so it can be added
without changing callers.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | This doc, `ADR-0017`, `SUMMARY.md`, `roadmap.md`, the S23 amendment |
| `playos-init` | `time_sync.c` state machine, boot seeding, floor file, status writer, IPC handlers, post-resume hook, status/clock settings integration |
| `playos-refdistro` | `RTC_CLASS`/`RTC_HCTOSYS`/`RTC_DRV_CMOS` in Ally + Intel + QEMU kernel configs; explicit rootfs busybox config; `/data/system` dir creation; devd `time` verbs + MCP |
| `playos-shell` | status-bar offset, Date & Time settings screen, manual entry, status polling |
| `playos-runtime` | `TimeStatus`/`SyncClock`/`SetClock` client helpers for trusted components |
| `playos-memorymap` | STATUS row, a time recipe, a gotcha for the RTC/pool pitfalls |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S47-T1 | ADR-0017 + this sprint reviewed; S23 amended to consume the contract | `spec` | not started |
| S47-T2 | Kernel RTC config in Ally/Intel/QEMU; device check that `/dev/rtc0` appears and survives reboot | `refdistro` | not started |
| S47-T3 | Explicit, reproducible rootfs busybox config (`date`, `hwclock`, no `ntpd` dependency); clean-build applet-set diff | `refdistro` | not started |
| S47-T4 | `time_sync.c`: packet encode/decode, validation, offset/delay math, clamp — plus host tests | `init` | not started |
| S47-T5 | Poll-loop integration, network-ready arming, 3-server/backoff policy, reasons | `init` | not started |
| S47-T6 | Boot seeding: plausibility check, floor file, status file writer | `init` | not started |
| S47-T7 | Persistence: atomic floor write, `hwclock --systohc`, clean-shutdown and pre-suspend writes | `init`, `refdistro` | not started |
| S47-T8 | Suspend/resume hook: drift detection after `playos_suspend()` returns | `init` | not started |
| S47-T9 | IPC `TimeStatus`/`SyncClock`/`SetClock` + runtime client helpers + host tests | `init`, `runtime` | not started |
| S47-T10 | Shell: offset-correct status-bar clock, Date & Time settings, manual entry, ≈ marker | `shell` | not started |
| S47-T11 | devd `time` verbs + MCP parity; docs for both | `refdistro` | not started |
| S47-T12 | QEMU harness (local SNTP server, no-network, bogus-RTC), Ally E2E incl. suspend | all | not started |
| S47-T13 | Close-out: STATUS, recipe, gotcha, pins, S23 unblock, release note | docs | coordinator |

---

## Acceptance Criteria (exit)

1. A clean Ally install with Wi-Fi reaches a correct time automatically; `date` is within 2 s
   of a reference clock and `/run/playos/time/status` reports `"synced":true`.
2. The clock survives a reboot: after rebooting, `date` is within 60 s of the pre-reboot value
   *before* any network is available. This holds with a working RTC and, with the RTC removed
   from the equation, through the floor file.
3. A boot with no network completes in the same time as today, ends `unsynced`, shows no
   bogus time in the status bar, and an update check returns `no_network` (not
   `clock_invalid`).
4. Suspend for ≥ 60 s and resume: the clock is correct within 2 s of resume, whether by RTC
   correction or an immediate re-sync, and a running game still receives `RESUME`.
5. A deliberately implausible RTC (set to 2019 in firmware) does not produce a 2019 clock:
   the floor file or a sync wins, and the state says which.
6. The status-bar clock appears once a plausible time exists, respects the configured UTC
   offset, and is marked approximate for `floor`/`manual`.
7. Manual set from Settings works with no network, survives a reboot, and reports
   `source:"manual"`.
8. PID 1 never blocks on time: with an unreachable NTP server, supervision, reaping and the
   shell stay responsive throughout the retry rounds.
9. A clean image build reproduces the applet set: `busybox --list` inside the built squashfs is
   identical before and after `make distclean`, and includes `date` and `hwclock`.
10. `playos-devd time status|sync|set` works over LAN and the MCP tools mirror it.
11. Host tests cover packet validation (mode, stratum, leap, origin, zero timestamps), offset
    and delay math, the clamp, floor-file parsing and rejection, and status JSON.
12. Production image: no devd, no SSH, time still syncs and persists.

---

## Test Strategy

- **Host (`playos-init` `ctest`):** `time_sync` unit tests against a table of crafted 48-byte
  replies — valid, kissed-by-a-stratum-0, leap=3, wrong origin, zero timestamps, absurd
  offset, delay above threshold. Plus floor-file cases (missing, corrupt, future-dated,
  valid) and status serialisation.
- **QEMU (`scripts/qemu-*-check.sh` pattern):** a tiny UDP responder in the harness answers
  SNTP, so the end-to-end path is exercised without the internet. Cases: valid reply, no
  responder (timeout/backoff), no default route (`no_network`), responder one day off
  (accepted), responder ten years off (clamped/rejected).
- **Device (Ally):** clean install with Wi-Fi → time correct; reboot → time persists; suspend
  60 s → correct on resume; firmware clock forced wrong → floor wins; `devd time` verbs over
  LAN; status-bar clock visible with the configured offset.
- **Regression:** S23's preflight now calls this contract — verify `no_network` vs
  `clock_implausible` still map correctly after the amendment.

---

## Risks

| Risk | Mitigation |
|---|---|
| `RTC_DRV_CMOS` may not bind on the Ally's AMD FCH | T2 verifies `/dev/rtc0` on the device early; the floor file keeps the sprint's outcome even if the RTC never works |
| `RTC_HCTOSYS` boots a wrong-but-plausible RTC time and hides the problem | explicit plausibility check plus the `rtc` vs `synced` distinction in the status contract |
| UDP 123 blocked (captive portal, hotel, corporate) | bounded retries, `ntp_timeout` reason, manual set, and a documented note that this is the expected failure |
| NTP spoofing moves the clock | signature-first verification (decision 10); TLS treated as defence in depth; NTS post-MVP |
| Enabling RTC adds boot time or dmesg noise | measure boot timeline; `RTC_HCTOSYS_DEVICE` set explicitly |
| Fixing the busybox config changes the applet set and image size | T3 measures the delta and records it; explicit list means no future drift |
| Shell time formatting regressions on the 1080p bar | the ≈ marker and hidden-when-unsynced rules keep the layout stable; screenshot checks in T10 |

---

## Result

_To be filled at close-out: what shipped, what was verified on device, what remains parked._
