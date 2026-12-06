# ADR-0017 — System Time: Kernel RTC, Unauthenticated SNTP, One Status Contract

**Status:** Proposed (2026-12-06)
**Related:** [ADR-0005](ADR-0005-update-engine.md) (A/B update engine),
[ADR-0002](ADR-0002-ipc-transport.md) (control-socket trust boundary),
[Sprint 12](../sprints/Sprint-12.md) (Ed25519 primitives),
[Sprint 23](../sprints/Sprint-23.md) (internet updates),
[Sprint 47](../sprints/Sprint-47.md) (this decision's implementation),
[`security-model.md`](../security-model.md)

## Context

PlayOS had no clock policy. A clean Ally install on 2026-12-06 reported
`Wed May 7 03:04:01 UTC 2025` while the real date was 2026-12-06, and nothing in `playos-init`
ever set the clock.

Three facts make this a decision rather than a bugfix:

1. **There is no RTC in the image.** The Ally kernel config leaves
   `# CONFIG_RTC_CLASS is not set`. The kernel can neither seed the clock from the hardware at
   boot nor correct it after suspend, so the clock is whatever the firmware handed over, and
   it stops advancing correctly across S3.
2. **The first TLS user is arriving.** [Sprint 23](Sprint-23.md) downloads update bundles over
   HTTPS; [Sprint 24](../sprints/Sprint-24.md) and [Sprint 25](../sprints/Sprint-25.md) add a
   marketplace and account linking. TLS certificate validity requires a plausible clock, and
   Sprint 25's ±60 s token-expiry tolerance assumes a roughly correct one.
3. **The shell already exposes time.** `playos-shell/src/main.c` renders a status-bar clock and
   silently hides it when the year is below 2020. A wrong clock is a visible defect the moment
   any of the above lands.

The alternative — every consumer doing its own time fix-up before HTTPS — puts an NTP client
in three sprints, three retry policies and three failure taxonomies, and gives the platform
no single answer to "is the time trustworthy right now?".

The central tension is trust: NTP is unauthenticated and trivially spoofable by an on-path
attacker, yet the platform's integrity story must not depend on it.

## Decision

### 1. The kernel owns the hardware clock

Enable `CONFIG_RTC_CLASS`, `CONFIG_RTC_HCTOSYS=y` and `CONFIG_RTC_DRV_CMOS=y` in the Ally,
Intel and QEMU kernel configs. The kernel seeds `CLOCK_REALTIME` from the RTC at boot and
restores timekeeping across suspend. Userspace writes the RTC back after a good sync; it does
not read time from `/dev/rtc`.

### 2. Userspace owns plausibility, persistence and sync

"Plausible" means year ≥ 2024. RTC support can make a *wrong* RTC look authoritative, so
plausibility is checked explicitly at boot and on resume, never inferred. A last-known-good
time is persisted to `/data/system/clock` and used as a **floor** when the RTC is dead; a
floor is reported as such and never counts as synced.

### 3. SNTP runs inside PID 1 as a non-blocking state machine

Two UDP packets, no TLS, no certificate store. It belongs in `playos-init` beside the existing
poll-driven IPC handling — not in a helper process, and not behind a blocking call. (Contrast
[Sprint 23](Sprint-23.md), where a libcurl download justified a separate helper: a CA store and
TLS negotiation do not belong in PID 1, two UDP packets do.)

Sync is event-driven: at boot once the network is up, after suspend returns, and on explicit
consumer request. There is no time daemon and no periodic wakeup.

### 4. One status contract, one writer

`playos-init` writes `/run/playos/time/status` and serves `TimeStatus`, `SyncClock` and
`SetClock` on the control socket. The status distinguishes `source` (`ntp`, `rtc`, `floor`,
`manual`) and `synced`. No other component runs NTP or reads the RTC.

### 5. The system clock is UTC; the offset is a display setting

No `tzdata`, no `TZ` string construction (POSIX offsets are inverted and a common bug source),
no DST. The shell applies `config.time_offset_min` when formatting.

### 6. Time never gates signature verification

Update bundles and manifests are authenticated by Ed25519, which is time-independent. A wrong
or spoofed clock may break TLS — and therefore availability, or confidentiality against an
attacker who can already intercept traffic — but it must never cause a forged bundle to
verify, and must never be allowed to disable verification as a "fix".

### 7. Manual time set is permitted and non-authoritative

Settings can set the clock without a network. It reports `source:"manual"` and is never treated
as proof of correctness by verification code.

## Rationale

- **Kernel RTC first, because suspend is a first-class case.** A handheld suspends constantly.
  Without `RTC_CLASS`, sleep time is not accounted to the wall clock, so a two-hour suspend
  silently shifts every subsequent TLS request. Fixing boot alone would leave a defect that
  appears only after resume.
- **Floor file, because hardware can be dead.** An RTC with a flat cell is common on
  refurbished and dev devices; a persisted floor keeps the clock sane and the status bar
  honest without pretending the time is verified.
- **PID 1 without a helper, because there is nothing to isolate.** SNTP needs no crypto, no
  dynamic loading and no filesystem access beyond the floor file. A fork per sync would add a
  process to supervise in exchange for a blocking risk that a poll-driven state machine
  removes for free.
- **One contract, because three consumers are arriving.** The cost of a shared status contract
  is one file and three messages; the cost of three independent implementations is three
  failure taxonomies in the UI.
- **Explicit trust boundary, because NTP is spoofable.** Naming what a spoofed clock can and
  cannot achieve keeps the update design honest: integrity rests on signatures, and TLS is
  defence in depth rather than the security mechanism.

## Consequences

**Positive**

- Update, marketplace and account code get a single "is the clock usable" call.
- The status bar shows a correct local time instead of hiding.
- Boot and resume no longer leave a stale clock.
- The device works offline with an approximate but honest clock.

**Negative / accepted costs**

- ~150 lines of network code inside PID 1, plus its tests. This is the one place where the
  "small trusted core" grows, and it must stay UDP-only and bounded.
- The kernel gains an RTC driver it did not have; a misbehaving RTC can now seed a
  wrong-but-plausible time, which the `rtc` vs `synced` distinction surfaces rather than hides.
- NTP's unauthenticated nature is a permanent, documented limitation; NTS is post-MVP.
- A `/data/system/clock` file is new persistent state that must be validated on read.

**Neutral**

- The busybox applet set must become explicit as a prerequisite; the current set is an accident
  of a stale build directory and is not reproducible.
- `playos-devd` gains `time` verbs, which exist only on dev images.

## Alternatives considered

| Alternative | Why rejected |
|---|---|
| A `playos-timed` daemon continuously disciplining the clock | A permanent process with its own supervision, wakeups and suspend story, for a device that is awake in bursts and suspends often |
| Per-consumer NTP in S23/S24/S25 | Three implementations, three retry policies, no shared answer to "is time trustworthy" |
| RTC only, no network sync | Firmware clocks on these devices are routinely wrong; and a dev unit with a dead cell would drift permanently |
| NTP over TLS or NTS now | Worth doing eventually; adds a CA/trust dependency to the bootstrap problem you are trying to solve |
| Trusting the HTTPS `Date:` header to bootstrap | Circular: it requires a valid certificate, which requires a valid clock |
| Setting the clock from the signed release manifest's timestamp | Requires a valid clock to fetch the manifest over TLS; signing does not authenticate *when* it was signed to a device that has no time |

## Acceptance (tests the ADR requires)

1. An Ally with a working RTC boots to a plausible time with no network and reports
   `source:"rtc"`.
2. An Ally with a dead or implausible RTC boots to the floor time and reports `source:"floor"`,
   never a pre-2024 time.
3. A device with neither reaches the shell in unchanged boot time, reports `unsynced`, and
   makes no claim about the time.
4. After a ≥ 60 s suspend, the clock is correct within 2 s, by RTC correction or a re-sync.
5. A wrong or spoofed clock never causes a bundle that fails Ed25519 verification to be
   accepted (verified by the S23 tamper test with a skewed clock).
6. PID 1 remains responsive to supervision, reaping and IPC while SNTP retries are pending
   against an unreachable server.
7. A manual set works offline, survives reboot and reports `source:"manual"`.
