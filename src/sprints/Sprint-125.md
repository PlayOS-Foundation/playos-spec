# Sprint 125 — Power, Thermal and Display-Aware Game Runtime

**Goal:** Make it straightforward for games to adapt to handheld reality: expose a small
game-facing quality/performance recommendation derived from existing power/thermal/display
capabilities, document high-refresh/frame-pacing patterns, and add a sample that adjusts
visual workload on battery/thermal pressure while respecting `PLAYOS_PERF` metrics.

**Primary outcome:** `libplayos` exposes a documented additive quality recommendation API
and SDK samples/docs demonstrate polling power/thermal/display state and adapting quality
and frame pacing on the Ally; host tests verify classification boundaries and a device
sample shows the recommendation changing with power/thermal state without blocking frames.

**Status:** 🟡 Specified (2026-12-28) — implementation not started.

**Sequencing:** Builds on S98 (power/thermal/display sysfs + profile), S88 (device
capabilities), S62/S63 (perf metrics/bench), S124 (optional haptics/input track). Touches
`playos-platform-api`, `playos-tools`, `playos-samples`, `playos-spec`, `playos-refdistro`
(device profile/docs/pins only unless a capability id changes), `playos-memorymap`. No
kernel/Buildroot change expected.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-platform-api playos-tools playos-samples playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/platform-api.md` (§5.4 Display, §5.5 Power, §5.7),
`performance-metrics.md`, `playos-platform-api/include/playos/playos_power.h`,
`include/playos/playos_display.h`, `include/playos/playos_device.h`, `src/playos_power.c`,
`src/playos_display.c`, `playos-samples/sdk-reference/`, `playos-samples/cloud-demo/`,
`playos-tools/docs/benchmarking.md`, `playos-spec/src/sprints/Sprint-98.md`,
`Sprint-62.md`, `Sprint-63.md`.

### State of the world (condensed — still authoritative)

- `playos_power.h` provides `PlayOSPowerInfo` (`power_state`, `battery_percent`,
  `minutes_remaining`, `thermal_state` NORMAL/WARM/HOT/CRITICAL, CPU/GPU temp,
  `active_profile` BALANCED/POWER_SAVE/PERFORMANCE) and `playos_power_request_profile()`.
  Requests may be denied/overridden by thermal state.
- `playos_display.h` provides `PlayOSDisplayInfo` (`width`, `height`, `refresh_rate`,
  `scale`, `orientation`, `hdr_supported`) and `playos_display_set_vsync`/brightness.
  Games do not configure display policy; the compositor owns it. HDR is post-MVP.
- `playos_device.h` reports profile and effective capabilities (`power.battery`,
  `display.brightness`, etc.). `playos_perf.h` is optional header-only frame telemetry;
  `playos-dev`/devd have profile/bench/perf tooling; S63 baselines exist.
- `PLAYOS_API_VERSION` is 1, library 0.9.0/minor 9. New functions/types are additive minor
  bumps; do not change existing struct layouts.
- `sdk-reference` is the canonical reference sample; no sample currently reacts to
  battery/thermal quality, and no quality recommendation API exists.

### Gotchas that will cost hours

- **Do not turn power polling into a per-frame sysfs storm.** Cache/bound sampling
  (e.g. ~1 Hz or on profile/thermal transitions); keep rendering hot paths allocation-free
  and non-blocking. Document a safe polling cadence.
- **Never promise display policy changes.** Games may query refresh/display info and
  request vsync as existing; resolution/HDR/VRR policy belongs to compositor/shell. HDR
  remains unsupported (0).
- **Respect thermal protection.** A quality recommendation is advisory; performance-profile
  requests can be denied and must not be retried in a tight loop or bypass init policy.
- **Quality tiers must be deterministic and testable.** Define pure classification
  boundaries (battery/thermal/profile/capability inputs) in one helper/header so host tests
  cover NORMAL/WARM/HOT/CRITICAL, charging/battery and missing capabilities without
  reading real `/sys`.
- **Do not require hardware for CI.** Stub backend returns sensible defaults/unsupported;
  Ally validation is separate evidence and should not be faked.
- **Keep `PlayOSPowerInfo`/`PlayOSDisplayInfo` layouts stable.** Add new enums/functions
  additively; update `platform-api.md` and SDK version docs in the same change.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 125 — Power, Thermal and Display-Aware Game Runtime.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-125.md,
playos-spec/src/platform-api.md, performance-metrics.md; read
playos-platform-api/include/playos/playos_power.h, playos_display.h, playos_device.h,
src/playos_power.c, src/playos_display.c, playos-samples/sdk-reference,
playos-tools/docs/benchmarking.md and Sprint-98/62/63.

WORK ISOLATED: implement additive libplayos APIs/helpers in playos-platform-api, sample
and docs in playos-samples/playos-tools, spec/profile updates where specified. Close-out
S125-T6 is coordinator-owned; do not do it. No kernel, compositor policy or shell change.

DELIVERABLE: a deterministic `PlayOSQuality` recommendation API/helper with pure host
tests, documented sampling/frame-pacing patterns using existing display info and perf
telemetry, an SDK sample that adapts quality/frame workload on battery/thermal state,
docs/skills/checker updates, and Ally evidence or a precise parked hardware check.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-platform-api status -sb && git -C playos-platform-api log --oneline -3,
then read the headers/implementations above. Commit per task. Run platform-api tests,
sample device builds, doc checks, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **Additive quality API in `playos_power.h` (final names documented in T1):**
   ```c
   typedef enum {
       PLAYOS_QUALITY_LOW = 0,
       PLAYOS_QUALITY_BALANCED = 1,
       PLAYOS_QUALITY_HIGH = 2
   } PlayOSGameQuality;

   int playos_power_get_quality_recommendation(PlayOSGameQuality *out);
   ```
   It reads current power/thermal/profile state (bounded/cached) and returns a
   deterministic recommendation; `-ENOTSUP` if unavailable; never changes system profile.
2. **Classification rules (pure helper, host-tested):** `CRITICAL`/missing capabilities →
   LOW; `HOT` or `POWER_SAVE` or on battery below a documented threshold → LOW/BALANCED;
   `WARM` → at most BALANCED; `NORMAL` on AC/PERFORMANCE → HIGH; defaults are documented
   and thresholds are constants in the API implementation/header comments. Games may
   override for their own content but should respect thermal warnings.
3. **Display/frame pacing stays read-only:** use existing `playos_display_get_info()`
   refresh_rate/width/height and `playos_perf.h`; add a small SDK helper/header or sample
   function for safe refresh-aware frame caps (no new compositor API, no resolution/VRR
   changes). Document 60/120 Hz pacing and idle vs active behavior.
4. **No per-frame OS I/O:** recommendation polling is throttled/cached by libplayos and
   documented as safe to call at low cadence; where a caller needs the raw snapshot, use
   existing `playos_power_get_info()` once per second or on state change.
5. **Sample scope:** extend `sdk-reference` or add a small sample that visibly changes a
   particle/resolution/quality setting and frame cap based on the recommendation, using
   `playos_perf.h`; no fake hardware readings on desktop/stub.
6. **ABI/version:** additive minor bump; existing structs/enums/semantics unchanged;
   update `platform-api.md`, SDK docs/checker and tests.

---

## Design

```text
PlayOSPowerInfo (existing) + active profile/thermal/battery
        |
        v
pure classifier (host-tested thresholds)
        |  PlayOSGameQuality LOW/BALANCED/HIGH
        v
game policy: particle count / render scale / frame cap
        + display refresh info + playos_perf.h
```

A stub/desktop backend returns a deterministic default (BALANCED or HIGH when power state
is unknown) and tests cover all documented branches with injected/fake inputs.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | Add quality enum/function/helper, bounded caching/implementation, stub parity, additive minor version/docs, host tests for classification and error paths. |
| `playos-samples` | Extend/add sample showing quality/frame adaptive behavior and safe polling; update docs/manifest/icon; build device/desktop. |
| `playos-tools` | Update SDK/docs/checker/benchmarking notes and skill references; add any helper/header docs; ensure C++/compile checks pass. |
| `playos-spec` | `platform-api.md` §5.4/5.7, `performance-metrics.md` guidance, close-out Result/roadmap. |
| `playos-refdistro` | Only profile/capability docs/pins if needed; no kernel/image config change expected. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S125-T1 | Specify quality API/classifier rules, sampling cadence and display/pacing guidance in `platform-api.md`/`performance-metrics.md`; add host test matrix | `playos-spec`, `playos-platform-api` | not started |
| S125-T2 | Implement quality recommendation/helper and stub/evdev parity; keep existing structs stable; tests | `playos-platform-api` | not started |
| S125-T3 | Add refresh-aware frame-pacing helper/docs and adaptive sample integration using `playos_perf.h` | `playos-tools`, `playos-samples` | not started |
| S125-T4 | Validate on Ally (battery/AC/thermal/profile transitions or documented pseudo-state) and record perf metrics; park unavailable thermal states precisely | `playos-samples`, `playos-spec` | not started |
| S125-T5 | Update SDK/docs/skills/checker and template validation; verify all sample builds | `playos-tools`, `playos-skills`, `playos-samples` | not started |
| S125-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked thermal/battery checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. New additive API builds in stub and device backends; host CTest covers all quality
   classifications (NORMAL/WARM/HOT/CRITICAL, battery/charging, POWER_SAVE/BALANCED/
   PERFORMANCE, unknown/unsupported) and error semantics; existing ABI/structs unchanged.
2. A sample/docs path demonstrates throttled power polling, refresh-aware frame caps and
   visible quality adaptation; `playos_perf.h` remains optional and tests/builds stay green.
3. On the Ally, the sample run/log or screenshot shows the recommendation/quality changing
   across a controlled state transition (or a precise parked note if hardware cannot be
   induced) with no frame stalls/errors; frame timings recorded.
4. Docs/skills/checker/spec checks/mdbook pass; no display-policy or ABI break.
5. Result lists evidence, parked checks and pins.

---

## Test Strategy

- **Host:** platform-api CTest with pure classification tests and stub behavior; sample
  compile; doc checker/unit tests.
- **On device (ROG Ally):** run adaptive sample; exercise AC/battery and power profile
  where possible; record `playos_perf`/devd perf output and thermal/battery values; do not
  force unsafe thermal conditions.
- **QEMU/emulator:** build-only; no hardware quality claims.
---

## Risks

| Risk | Mitigation |
|---|---|
| Polling sysfs every frame hurts performance | Cache/throttle inside library and document cadence; tests guard no hot-path I/O. |
| Quality thresholds are wrong for some devices | Pure documented constants, capabilities-gated, overrideable by game; add tests and device evidence. |
| Thermal/state changes unavailable in test environment | Inject/fake classifier inputs for host tests; record device state transitions or parked checks honestly. |
| API overreach into display/power policy | Read-only info/recommendation; profile requests remain existing policy-gated API; no compositor changes. |
| Version/ABI drift in SDK docs | Same change updates headers, platform-api.md, SDK pkg-config/docs/checker and tests. |
