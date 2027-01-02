# Sprint 165 — Power, Thermal, Display and Audio Maturity

**Goal:** Validate and polish hardware behavior and expose trustworthy settings/telemetry: AC/DC and ON_BATTERY behavior (incl. charge-limit 'Not charging'), TDP/fan/thermal human measurements, suspend/resume soak, battery health/charge limit status, refresh-rate/VRR/HDR capability-gated settings, brightness/panel handling, and an audio-mixing direction decision.

**Primary outcome:** Power/thermal/display/audio behavior is measured and regression-tested: AC/DC transitions and ON_BATTERY boundaries work with correct charging-state mapping (no UNKNOWN for charge-limit hold), TDP/EPP/fan/thermal effects are measured and shown in System/Power, suspend/resume survives repeated cycles, battery health/charge limit are visible, refresh/VRR/HDR settings appear only when capability-detected and work, brightness/overdrive handling is honest, and an audio-mixing ADR/decision records the path for shell-sound mixing/per-app volume (implementation follow-up S169).

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Touches `playos-init`, `playos-shell`, `playos-platform-api` (additive only; ADR/minor version if API changes), `playos-compositor`, `playos-refdistro`, `playos-spec`, `playos-memorymap`. Hardware/measurement evidence on the Ally is operator/device-gated; QEMU/profile fixtures cover logic.

**Sequencing:** Phase 3 of Lane V; depends on shipped S97/S98/S125/S96/S9.5 and S124 hardware checks; uses S161 harness for automated suspend/telemetry where possible; delegates full mixer implementation to optional S169. Runs after Phase 1–2 or in parallel where conflict-free.
---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-shell playos-platform-api playos-compositor playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-9.md`, `Sprint-9.5.md`, `Sprint-97.md`, `Sprint-98.md`, `Sprint-125.md`, `Sprint-124.md`; `playos-platform-api/include/playos/{playos_power.h,playos_display.h,playos_audio.h}`; `playos-init/src/{thermal.c,suspend_util.c,net_health.c}`; `playos-shell/src/screen_{settings,system_view}.c`; `playos-compositor/src/`; `playos-memorymap/STATUS.md` §Parked checks (#22a S98, #29 S125).

### State of the world (condensed — still authoritative)

- **Power APIs shipped:** S125 added `playos_power_get_quality_recommendation()`/`PlayOSGameQuality` (libplayos 0.10.0), S98 battery care/TDP/display controls, S97 suspend/S0i3 + MCU wake, S96 thermal/EPP/profiles; libplayos is 0.12.0 with `playos_power.h`/`playos_display.h`/`playos_audio.h`.
- **Parked hardware evidence:** S125 AC/DC unplug parked (charger stayed connected; battery at 80% charge limit showed `BAT0 status=Not charging` mapped to `UNKNOWN` by the power reader; ON_BATTERY caps 0/15/20 boundaries unverified); S96 human fan/thermal/FPS effect unmeasured; S98 thermal/FPS effect + panel overdrive ghosting (attribute absent on this Ally); S124 real haptics/rumble bounded pulse feel parked.
- **Display/audio:** display info + refresh rate + brightness exist (S9.5); VRR/HDR are post-MVP; audio is direct ALSA via raylib/miniaudio (no mixer; shell sounds vs game audio conflict is G-013 territory; `playos_audio.h` control only, dedicated service is optional S169).
- **Suspend/resume:** S97 validated suspend/S0i3 + wake cycles (4/5 cycles on older dev images); no soak harness/regression test exists.

### Gotchas that will cost hours

- **Do not fake telemetry:** battery/thermal/fan/TDP values must come from the real kernel/sysfs/profile paths; absent attributes (e.g., panel overdrive) render as unsupported/absent, not as defaults.
- **Charge-limit 'Not charging' is a power state, not UNKNOWN:** map battery status/charge-limit hold explicitly in the power reader/API and tests; keep ON_BATTERY (discharging) caps logic separate from charge-limit hold.
- **Refresh/VRR/HDR must be capability-gated:** only offer controls when DRM/KMS reports support (connector modes/vrr_capable/HDR metadata); never force modes the panel/driver does not advertise; HDR/VRR may ship as probe+settings only where supported.
- **Suspend/resume soak can hang devices:** run automated cycles via devd/status/SSH with bounded watchdog and automatic recovery plan; record failures honestly; don't change kernel/firmware without a validated profile.
- **Audio scope discipline:** S165 does not implement a full mixer/service; it records the decision/ADR + any minimal measurement needed so S169 can build on it (avoid touching game audio exclusivity semantics without an ADR).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 165 — Power, Thermal, Display and Audio Maturity.

START HERE: read playos-spec/src/sprints/Sprint-165.md, S125/S96/S97/S98/S9.5 and the power/display/audio headers + init/shell code.

WORK ISOLATED: implement in playos-init, playos-shell, playos-platform-api (additive only), playos-compositor, playos-refdistro; close-out S165-T6 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: correct AC/DC/ON_BATTERY + charge-limit state mapping with tests, thermal/fan/TDP measurement protocol + shell telemetry, suspend/resume soak harness, capability-gated refresh/VRR/HDR and brightness/overdrive handling, audio-mixing decision/ADR (implementation deferred to S169), evidence recorded, docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-init status -sb && git -C playos-shell status -sb && git -C playos-platform-api status -sb, then read power/display/audio headers + parked checks #22a/#29.
```
---

## Decisions locked

1. **Power state model is explicit:** battery status mapping distinguishes charging/discharging/full/charge-limit-hold/not-present; ON_BATTERY caps apply only when discharging; tests cover all transitions and profile fixtures.
2. **Settings reflect measured capability:** refresh-rate/VRR/HDR/overdrive/brightness rows enable only when probed as supported; unsupported rows explain why (no silent no-op toggles).
3. **Thermal/TDP telemetry is read-only reporting + existing profile switches:** no new privileged tuning paths without spec/ADR; any proposed new sysfs write needs security review.
4. **Audio decision is documented:** write an ADR/spec note choosing the direction for mixing/per-app volume/BT audio (candidate S169 stack: PipeWire/WirePlumber vs minimal ALSA mixer) with size/musl/Buildroot/risk analysis; implement only probes/minimal changes needed for measurement.
5. **Hardware proof honesty:** QEMU/profile fixtures test logic; Ally measurements/suspend soak are recorded as operator/device evidence or parked.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Power reader state mapping/charge-limit/ON_BATTERY boundaries; suspend soak hooks/logging; thermal/EPP/fan telemetry exposure; tests. |
| `playos-shell` | System/Power UI: battery health/charge-limit/state, thermal/fan/TDP telemetry display, refresh/VRR/HDR capability-gated rows, brightness/overdrive honest states; strings for S166; tests. |
| `playos-platform-api` | Additive power/display capability/status fields or helpers only if needed (ADR + minor version + stub/device backend + tests). |
| `playos-compositor` | Refresh/VRR/HDR capability probing/reporting if needed; no forced modes. |
| `playos-refdistro` | Profile fixtures/scripts for power states/suspend soak; docs. |
| `playos-spec` | Power/thermal/display contract notes + audio-mixing ADR; Sprint 165 Result. |
| `playos-memorymap` | STATUS parked checks updates + pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S165-T1 | Fix/verify AC/DC/ON_BATTERY + charge-limit state mapping (incl. 'Not charging' not UNKNOWN), boundary caps, tests + profile fixtures | `playos-init, playos-platform-api` | not started |
| S165-T2 | Thermal/fan/TDP/EPP measurement protocol + shell telemetry; record real Ally measurements (or parked); tests/units | `playos-init, playos-shell` | not started |
| S165-T3 | Suspend/resume soak harness (bounded cycles, wake verification, recovery, logs) + run on QEMU/profile and Ally when available | `playos-init, playos-refdistro` | not started |
| S165-T4 | Display capabilities: refresh-rate/VRR/HDR probing + capability-gated settings, brightness/overdrive handling; compositor/init/shell + tests | `playos-platform-api, playos-compositor, playos-shell` | not started |
| S165-T5 | Audio-mixing direction: ADR/spec note + probes/measurement for shell-sound/game mixing (implementation follow-up S169); no game-audio exclusivity break | `playos-spec, playos-platform-api` | not started |
| S165-T6 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. Power reader/API and shell report accurate battery state (charging/discharging/full/charge-limit-hold) with ON_BATTERY caps only when discharging; unit tests + QEMU/profile fixtures pass; AC/DC transition evidence recorded or parked.
2. System/Power shows battery health/charge limit, thermal/fan/TDP telemetry (real values, no fabrication) and capability-gated display settings; unsupported attributes render honestly.
3. Suspend/resume soak harness runs bounded cycles with automatic wake verification/logs; QEMU/profile run passes and Ally run is recorded or parked.
4. Refresh-rate/VRR/HDR support probing exists and only supported controls are offered; brightness/overdrive handling is honest.
5. Audio-mixing ADR/decision exists with concrete direction for S169; no regression to existing game audio; docs/spec/STATUS/Result updated.

## Test Strategy

- **Host:** init/platform-api/shell tests for power state mapping, capability gating, telemetry parsers, soak harness logic; stub backend builds.
- **QEMU/profile fixtures:** power/thermal/display capability fixtures; suspend soak logic without hardware suspend; shell UI tests.
- **On device (ROG Ally):** AC/DC unplug + ON_BATTERY caps, suspend/resume cycles, thermal/fan/TDP observations, panel overdrive/brightness — recorded evidence or parked with steps.

## Risks
| Risk | Mitigation |
|---|---|
| Power state regressions | Explicit state model + tests/fixtures; preserve existing caps/limits behavior unless changed with evidence |
| Hardware soak hangs | Bounded cycles, watchdog/timeout, automatic recovery path, honest failure recording |
| Unsupported display settings | Capability-gated rows with explanation; never force modes |
| Audio scope creep | Only ADR/decision + minimal probes in S165; implementation stays in S169 |

## Result

Not yet — filled at close-out.
