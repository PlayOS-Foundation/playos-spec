# ADR-0017 — System Time: Platform Clock, User-Space SNTP, One Status Contract

**Status:** Accepted (2026-12-06)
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

The first instinct — "the kernel has no RTC, so enable `CONFIG_RTC_CLASS`" — is wrong, and
checking it changes the design. On x86 the persistent clock is **not** provided by the RTC class
driver:

| Fact | Evidence (Linux 6.12.103, the pinned kernel) |
|---|---|
| The platform wall clock is always available | `arch/x86/kernel/rtc.c` is unconditionally built (`arch/x86/kernel/Makefile:87`, `obj-y`) and provides `x86_platform.get_wallclock`/`set_wallclock` over CMOS or EFI |
| Boot seeds `CLOCK_REALTIME` from it | `timekeeping_init()` → `read_persistent_clock64()` (`kernel/time/timekeeping.c:1638`) |
| Resume corrects the clock from it | `timekeeping_suspend()` reads it (`:1880`); resume steps the clock by the elapsed sleep and compensates the delta |
| `CONFIG_RTC_CLASS` is off, so there is no `/dev/rtc0` | `output/ally/build/linux-6.12.103/.config` |
| A clock step does **not** rewrite the CMOS | `sync_hw_clock()` returns early while `!ntp_synced()` (`kernel/time/ntp.c:617`); a plain `settimeofday` leaves the kernel unsynced |

So the device already reads a clock at boot and already accounts for suspend. The clock is wrong
because the **firmware clock is wrong**, not because the kernel lacks a source. What the platform
lacks is any way to *correct* it and any notion of whether the current time is trustworthy.

Three further facts make this an architecture decision rather than a bugfix:

1. **The first TLS user is arriving.** [Sprint 23](Sprint-23.md) downloads update bundles over
   HTTPS; [Sprint 24](../sprints/Sprint-24.md) and [Sprint 25](../sprints/Sprint-25.md) add a
   marketplace and account linking. Certificate validity requires a plausible clock, and Sprint
   25's ±60 s token-expiry tolerance assumes a roughly correct one.
2. **The shell already exposes time.** `playos-shell/src/main.c` renders a status-bar clock and
   silently hides it when the year is below 2020. A wrong clock is a visible defect the moment
   any of the above lands.
3. **Every consumer would otherwise re-solve it.** Three sprints, three NTP clients, three retry
   policies and three failure taxonomies, with no single answer to "is the time trustworthy
   right now?".

The central tension is trust: NTP is unauthenticated and trivially spoofable by an on-path
attacker, yet the platform's integrity story must not depend on it.

## Decision

### 1. Do not add a kernel clock source

Leave `CONFIG_RTC_CLASS` off. The x86 platform clock already seeds the clock at boot and corrects
it on resume. Adding the class driver would create a second source driving the same hardware (the
`rtc_cmos` vs x86-CMOS conflict) and a `/dev/rtc0` that invites `hwclock --systohc` calls this
platform does not need.

### 2. Userspace owns plausibility, persistence and correction

"Plausible" means year ≥ 2024. Because the firmware clock is routinely wrong, "the kernel gave us
a time" proves nothing and is checked explicitly at boot and after resume.

A last-known-good time is persisted to `/data/system/clock` and restored at boot when the
firmware clock is implausible. This file is the **only** cross-reboot mechanism, precisely because
a clock step does not reach the CMOS. A restored value is reported as `source:"floor"` and never
counts as verified.

### 3. SNTP runs inside PID 1 as a non-blocking state machine

Two UDP packets, no TLS, no certificate store. It belongs in `playos-init` beside the existing
poll-driven IPC handling — not in a helper process, and not behind a blocking call. (Contrast
[Sprint 23](Sprint-23.md), where a libcurl download justified a separate helper: a CA store and
TLS negotiation do not belong in PID 1, two UDP packets do.)

Sync is event-driven: at boot once the network is up, after suspend returns (as verification,
since the kernel already corrected the clock), and on explicit consumer request. There is no
time daemon and no periodic wakeup.

### 4. One status contract, one writer

`playos-init` writes `/run/playos/time/status` and serves `TimeStatus`, `SyncClock` and
`SetClock` on the control socket. The status distinguishes `source` (`ntp`, `firmware`, `floor`,
`manual`) and `synced`. No other component runs NTP or reads the platform clock directly.

### 5. The system clock is UTC; the offset is a display setting

No `tzdata`, no `TZ` string construction (POSIX offsets are inverted and a common bug source), no
DST. The shell applies `time_offset_min` when formatting.

### 6. Time never gates signature verification

Update bundles and manifests are authenticated by Ed25519, which is time-independent. A wrong or
spoofed clock may break TLS — and therefore availability, or confidentiality against an attacker
who can already intercept traffic — but it must never cause a forged bundle to verify, and must
never be allowed to disable verification as a "fix".

### 7. Manual time set is permitted and non-authoritative

The Media Bar System column can set the clock without a network. It reports `source:"manual"` and
is never treated as proof of correctness by verification code.

## Rationale

- **Check the kernel before changing it.** The reported symptom ("2025 date, no RTC") looks like a
  missing driver. It is a missing *policy*: the platform clock works, it is simply wrong and
  nobody corrects it. Enabling an RTC driver would have added code, a second clock source and a
  false sense of having fixed something.
- **The floor file is not a workaround, it is the mechanism.** Because `settimeofday` does not
  rewrite the CMOS, no hardware path carries the corrected time across a reboot. A one-line file
  written atomically does exactly that, and can be validated on read.
- **Resume is verified, not re-implemented.** The kernel already steps the clock by the sleep
  duration. Re-syncing unconditionally would hide a regression rather than catch it.
- **PID 1 without a helper, because there is nothing to isolate.** SNTP needs no crypto, no
  dynamic loading and no filesystem access beyond the floor file. A fork per sync would add a
  process to supervise in exchange for a blocking risk that a poll-driven state machine removes
  for free.
- **One contract, because three consumers are arriving.** The cost of a shared status contract is
  one file and three messages; the cost of three independent implementations is three failure
  taxonomies in the UI.
- **Explicit trust boundary, because NTP is spoofable.** Naming what a spoofed clock can and
  cannot achieve keeps the update design honest: integrity rests on signatures, and TLS is defence
  in depth rather than the security mechanism.

## Consequences

**Positive**

- Update, marketplace and account code get a single "is the clock usable" call.
- The status bar shows a correct local time instead of hiding.
- A reboot restores the last good time without touching hardware.
- The device works offline with an approximate but honest clock.
- No kernel configuration change and no new device node.

**Negative / accepted costs**

- ~150 lines of network code inside PID 1, plus its tests. This is the one place where the "small
  trusted core" grows, and it must stay UDP-only and bounded.
- A `/data/system/clock` file is new persistent state that must be validated on read.
- The clock is wrong for the first second of a boot until init restores the floor; nothing may
  assume a valid clock before that point.
- NTP's unauthenticated nature is a permanent, documented limitation; NTS is post-MVP.

**Neutral**

- The busybox applet set is pinned only where PlayOS depends on it: `date` is enabled and busybox
  `ntpd`/`hwclock` are disabled, because this ADR uses neither. The remaining applets follow
  busybox's own defaults, so a busybox upgrade can still change them.
- `playos-devd` gains `time` verbs, which exist only on dev images.

## Alternatives considered

| Alternative | Why rejected |
|---|---|
| Enable `CONFIG_RTC_CLASS` + `RTC_DRV_CMOS` and use `hwclock --systohc` | The platform clock already covers boot and resume; the class driver adds a second source for the same hardware, and `/dev/rtc0` buys a persistence mechanism no better than an exact-to-the-second file |
| `RTC_HCTOSYS` so the kernel seeds from the RTC | It would make a *wrong* RTC look authoritative and remove the explicit plausibility check |
| A `playos-timed` daemon continuously disciplining the clock | A permanent process with its own supervision, wakeups and suspend story, for a device that is awake in bursts and suspends often |
| Per-consumer NTP in S23/S24/S25 | Three implementations, three retry policies, no shared answer to "is time trustworthy" |
| NTP only, no floor file | A device with a wrong firmware clock and no network would report an unusable time and could never persist a corrected one |
| NTP over TLS or NTS now | Worth doing eventually; adds a CA/trust dependency to the bootstrap problem you are trying to solve |
| Trusting the HTTPS `Date:` header to bootstrap | Circular: it requires a valid certificate, which requires a valid clock |
| Deriving time from the signed release manifest | Requires a valid clock to fetch the manifest over TLS; a signature says nothing about *when* it was made to a device with no time |

## Acceptance (tests the ADR requires)

1. A device whose firmware clock is plausible boots with `source:"firmware"` and no network.
2. A device whose firmware clock is implausible (2019) boots to the floor time and reports
   `source:"floor"`, never a pre-2024 time and never a 2019 clock.
3. A device with neither reaches the shell in unchanged boot time, reports `unsynced`, and makes
   no claim about the time.
4. After a ≥ 60 s suspend, the clock is correct within 2 s without a re-sync (the kernel's own
   correction), and the status file is rewritten.
5. A wrong or spoofed clock never causes a bundle that fails Ed25519 verification to be accepted
   (verified by the S23 tamper test with a skewed clock).
6. PID 1 remains responsive to supervision, reaping and IPC while SNTP retries are pending
   against an unreachable server.
7. A manual set works offline, survives reboot through the floor file, and reports
   `source:"manual"`.
8. The sprint ships no kernel config change and no `hwclock` call.
