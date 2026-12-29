# Sprint 125 — Power, Thermal and Display-Aware Game Runtime

**Goal:** Make it straightforward for games to adapt to handheld reality: expose a small
game-facing quality/performance recommendation derived from existing power/thermal/display
capabilities, document high-refresh/frame-pacing patterns, and add a sample that adjusts
visual workload on battery/thermal pressure while respecting `PLAYOS_PERF` metrics.

**Primary outcome:** `libplayos` exposes a documented additive quality recommendation API
and SDK samples/docs demonstrate polling power/thermal/display state and adapting quality
and frame pacing on the Ally; host tests verify classification boundaries and a device
sample shows the recommendation changing with power/thermal state without blocking frames.

**Status:** 🟢 Ready for implementation (reviewed 2026-12-29).

**Sequencing:** Builds on S98 (power/thermal/display sysfs + profile), S88 (device
capabilities), S62/S63 (perf metrics/bench); S124 (haptics/input) follows this sprint
per the roadmap. Touches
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

### State of the world (verified against code 2026-12-29)

- `playos-platform-api` is `0.9.0`, `PLAYOS_API_VERSION_MINOR 9`,
  `PLAYOS_API_VERSION 1`, SONAME `0` (`CMakeLists.txt`, `include/playos/playos.h`,
  `playos-tools/sdk/pkgconfig/playos.pc`). S125 bumps the library to **0.10.0 / minor 10**;
  `PLAYOS_API_VERSION` stays 1 and SONAME stays 0. Update all four places plus
  `playos-platform-api/AGENTS.md` in the same change.
- `playos_power.h` provides `PlayOSPowerInfo` (`power_state`, `battery_percent`,
  `minutes_remaining`, `thermal_state` NORMAL/WARM/HOT/CRITICAL, CPU/GPU temp,
  `active_profile` BALANCED/POWER_SAVE/PERFORMANCE) and `playos_power_request_profile()`.
- **`playos_power_get_info()` already has a process-wide 1 s monotonic cache**
  (`g_cached*`, `monotonic_ms()`) and is best-effort: it always returns 0 for non-NULL
  `info` and fills defaults when sysfs is absent (`battery_percent = -1`,
  `power_state = UNKNOWN`, `thermal_state = NORMAL`, `active_profile` from
  platform_profile/EPP, fallback `BALANCED`). Do **not** add another cache layer; the
  quality function calls `playos_power_get_info()` and derives the tier from the snapshot.
- **There is no power/display backend split.** `playos_power.c` and `playos_display.c` are
  compiled directly into `libplayos` for every backend; `backend_stub.c` / `backend_evdev.c`
  cover input only. Host/stub behaviour comes from sysfs absence, not a stub power backend.
- `playos_display_get_info()` reads `/sys/class/drm/*/status` + EDID; it returns **-1 on
  hosts without DRM** (common for desktop builds). Callers must fall back to 60 Hz.
  `hdr_supported` is always 0 (post-MVP). Games never change display policy.
- `playos_device.h` reports `playos_device_has_capability("power.battery")`,
  `"display.brightness"`, etc. Capabilities are advisory; the classifier does **not** gate
  on them (battery presence is already visible as `battery_percent >= 0` and
  `power_state != UNKNOWN`).
- `playos_perf.h` is optional header-only SDK scaffolding with **three mirrored copies**:
  `playos-tools/sdk/perf/playos_perf.h`, `playos-tools/sdk/include/playos_perf.h`, and
  `playos-refdistro/br2-external/package/playos-samples/playos_perf.h`. It is not part of
  libplayos ABI. **Do not modify `playos_perf.h` in S125** — put the frame-cap helper in
  the sample + docs to avoid mirror/sync and spec churn.
- `sdk-reference` is the canonical reference sample (`playos-samples/sdk-reference/src/main.c`,
  optional `PLAYOS_HAVE_PERF` block, `REFERENCE_VERSION`/manifest `1.0.2`). No sample reacts
  to power/thermal/display state today.

### Gotchas that will cost hours

- **Do not turn power polling into a per-frame sysfs storm.** `playos_power_get_info()` is
  already cached for 1 s; still document and implement polling at ≤1 Hz or on state change
  in the sample, and keep the chosen `PlayOSGameQuality` in sample state for rendering.
- **Never promise display policy changes.** Games may query refresh/display info and
  request vsync as existing; resolution/HDR/VRR policy belongs to compositor/shell. HDR
  remains unsupported (0). Handle `playos_display_get_info() == -1` (no DRM on host).
- **Respect thermal protection.** A quality recommendation is advisory; profile requests
  can be denied and must not be retried in a tight loop or bypass init policy.
- **Classifier must be a pure function of `PlayOSPowerInfo`**, declared in
  `src/playos_power_internal.h` (like `playos__perf_profile_from_platform`) and implemented
  in `src/playos_power.c`, so `tests/test_power.c` can cover every branch without sysfs.
- **Error convention:** platform-api returns `0` on success and `-1` on failure; do not
  introduce `-ENOTSUP` for this API. The recommendation never fails for missing hardware —
  it degrades to the snapshot defaults.
- **Do not require hardware for CI.** Default `PlayOSPowerInfo` (unknown source, -1
  battery, NORMAL thermal, BALANCED profile) must classify to `BALANCED`. Ally validation
  is separate evidence and must not be faked.
- **Keep `PlayOSPowerInfo`/`PlayOSDisplayInfo` layouts stable.** Add new enum/function
  additively; update `platform-api.md` and SDK version docs in the same change.

---

## Locked API and rules (reviewed 2026-12-29)

### Public API (`include/playos/playos_power.h`)

```c
typedef enum {
    PLAYOS_QUALITY_LOW = 0,
    PLAYOS_QUALITY_BALANCED = 1,
    PLAYOS_QUALITY_HIGH = 2
} PlayOSGameQuality;

/**
 * Deterministic quality recommendation derived from the cached power snapshot.
 * Returns 0 on success, -1 if out is NULL. Never changes system profile or
 * display policy. Safe to call at low cadence (cached 1 s inside libplayos).
 */
int playos_power_get_quality_recommendation(PlayOSGameQuality *out);
```

Implementation: call `playos_power_get_info(&info)`; on failure write
`PLAYOS_QUALITY_BALANCED` and return 0 (best effort); otherwise
`*out = (PlayOSGameQuality)playos__quality_recommend(&info)`.

### Pure classifier (`src/playos_power_internal.h`)

```c
int playos__quality_recommend(const PlayOSPowerInfo *info); /* PlayOSGameQuality value */
```

Rules, evaluated as `result = min(base, thermal_cap, battery_cap)` where tier values are
LOW=0, BALANCED=1, HIGH=2:

| Input | Contribution |
|---|---|
| `active_profile == PERFORMANCE` | base = HIGH |
| `active_profile == BALANCED` | base = BALANCED |
| `active_profile == POWER_SAVE` | base = LOW |
| `thermal_state == NORMAL` | thermal cap = HIGH |
| `thermal_state == WARM` | thermal cap = BALANCED |
| `thermal_state == HOT` or `CRITICAL` | thermal cap = LOW |
| any out-of-range thermal enum | thermal cap = LOW (fail-safe) |
| `power_state == ON_BATTERY` and `0 <= battery_percent <= 20` | battery cap = LOW |
| `power_state == ON_BATTERY` and `21 <= battery_percent <= 40` | battery cap = BALANCED |
| `power_state == ON_BATTERY` and `battery_percent > 40` or `-1` | battery cap = HIGH |
| `power_state != ON_BATTERY` (CHARGING/CHARGED/UNKNOWN) | battery cap = HIGH |
| `info` is NULL | return PLAYOS_QUALITY_BALANCED (defensive; callers pass non-NULL) |

Threshold constants (`#define PLAYOS_QUALITY_BATTERY_LOW_PERCENT 20`,
`PLAYOS_QUALITY_BATTERY_MEDIUM_PERCENT 40`) documented in `playos_power.h`/`platform-api.md`.

Resulting examples (asserted in tests): default/unknown snapshot → BALANCED; PERFORMANCE
on AC, NORMAL → HIGH; PERFORMANCE + WARM → BALANCED; PERFORMANCE + HOT → LOW; BALANCED +
NORMAL on AC → BALANCED; POWER_SAVE + NORMAL on AC → LOW; BALANCED on battery 80% → BALANCED;
PERFORMANCE on battery 80% → HIGH; PERFORMANCE on battery 35% → BALANCED; BALANCED on
battery 15% → LOW; battery 20 → LOW cap, 21 → BALANCED cap, 40 → BALANCED cap, 41 → no cap.

### Display/frame pacing (sample + docs, no perf-header change)

Sample helper (in `sdk-reference/src/main.c`, documented snippet in
`playos-tools/docs/benchmarking.md`):

```c
static double quality_frame_cap_ms(PlayOSGameQuality q, const PlayOSDisplayInfo *d, int have_d)
{
    double hz = (have_d && d->refresh_rate >= 30.0f) ? (double)d->refresh_rate : 60.0;
    if (hz > 120.0) hz = 120.0;
    double native_ms = 1000.0 / hz;
    if (q == PLAYOS_QUALITY_HIGH) return native_ms;
    if (q == PLAYOS_QUALITY_BALANCED) return native_ms < 16.666 ? 16.666 : native_ms;
    return native_ms < 33.333 ? 33.333 : native_ms; /* LOW: <=30 fps */
}
```

Frame cap is enforced with raylib `SetTargetFPS`/wait, not busy loops. Workload scaling:
HIGH 2000 particles, BALANCED 1000, LOW 500; HUD shows quality, profile, refresh and cap.
Polling: `playos_power_get_quality_recommendation()` and `playos_display_get_info()` at most
once per second (or on profile changes); `playos_perf_frame(dt_ms)` stays optional.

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

GROUND TRUTH (verified 2026-12-29): `playos_power.c` and `playos_display.c` read
sysfs/DRM directly in every backend (only input is backend-split) — no stub power backend
exists; `playos_power_get_info()` already has a 1 s monotonic cache; default host snapshot
classifies BALANCED; `playos_display_get_info()` returns -1 without DRM (fall back to
60 Hz); version bump 0.9.0/minor 9 -> 0.10.0/minor 10; do NOT modify `playos_perf.h`
(three mirrors). Follow the exact classifier matrix in "Locked API and rules".

DELIVERABLE: a deterministic `PlayOSGameQuality` recommendation API + pure classifier with
full host test matrix, refresh-aware frame-cap helper and ≤1 Hz polling in `sdk-reference`,
documented patterns in benchmarking/platform-api docs, docs/skills/checker updates, and
Ally evidence or a precise parked hardware check.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-platform-api status -sb && git -C playos-platform-api log --oneline -3,
then read the headers/implementations above. Commit per task. Run platform-api tests
(stub + evdev compile), sample device/desktop builds, doc checks, spec checks and mdbook
before finishing.
```

---

## Decisions locked

1. **Additive quality API in `playos_power.h`:**
   ```c
   typedef enum {
       PLAYOS_QUALITY_LOW = 0,
       PLAYOS_QUALITY_BALANCED = 1,
       PLAYOS_QUALITY_HIGH = 2
   } PlayOSGameQuality;

   int playos_power_get_quality_recommendation(PlayOSGameQuality *out);
   ```
   Returns 0 on success, -1 only when `out` is NULL; always derives from the existing
   1 s-cached `playos_power_get_info()`; never changes system profile or display policy.
2. **Classification rules:** the exact matrix and thresholds in "Locked API and rules"
   above; implemented as pure `playos__quality_recommend()` in `playos_power_internal.h` /
   `playos_power.c` and host-tested in `tests/test_power.c`. Unknown/missing inputs never
   lower the profile base; out-of-range thermal enums fail safe to LOW.
3. **Display/frame pacing stays read-only and out of `playos_perf.h`:** use existing
   `playos_display_get_info()` (fall back to 60 Hz on `-1`) and `playos_perf.h`; the
   refresh-aware cap helper lives in the sample + `benchmarking.md`. No new compositor API,
   no resolution/VRR/HDR change.
4. **No per-frame OS I/O:** the library's existing 1 s cache is the bound; samples poll at
   ≤1 Hz and cache the tier + display info in their state. Document the cadence.
5. **Sample scope:** extend `sdk-reference` (no new sample repo entry) so it polls
   power/display/quality, shows the tier on the HUD, scales workload/frame cap, and stays
   correct on desktop (BALANCED, 60 Hz); bump `REFERENCE_VERSION` + manifest to `1.0.3`;
   keep `playos_perf.h` optional. Store republish is not required for S125 acceptance.
6. **ABI/version:** additive minor bump **0.9.0 → 0.10.0** (`PLAYOS_API_VERSION_MINOR` 9 → 10,
   `PLAYOS_API_VERSION` stays 1, SONAME stays 0); update `CMakeLists.txt` (project + target
   `VERSION`), `include/playos/playos.h`, `playos-tools/sdk/pkgconfig/playos.pc`,
   `playos-platform-api/AGENTS.md`, and `platform-api.md` in the same change.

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

Host/stub builds (no sysfs/DRM) yield the `PlayOSPowerInfo` defaults, which classify to
BALANCED, and every branch is covered by pure host tests with constructed `PlayOSPowerInfo`
values.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | Add quality enum/function + pure classifier in `playos_power_internal.h`/`playos_power.c`, reuse existing 1 s cache, bump 0.10.0/minor 10 (`CMakeLists.txt`, `playos.h`, AGENTS), `tests/test_power.c` matrix + NULL/default paths. |
| `playos-samples` | Extend `sdk-reference` (HUD, adaptive workload, refresh-aware frame cap, ≤1 Hz polling, desktop fallback); bump `REFERENCE_VERSION`/manifest to `1.0.3`; build device/desktop. |
| `playos-tools` | `sdk/pkgconfig/playos.pc` Version 0.10.0; `docs/benchmarking.md` quality/frame-pacing/polling guidance; API reference/cookbook/SDK docs mention the new API; run `tools/check-sdk-docs.sh` + SDK tests. |
| `playos-spec` | `platform-api.md` §5.4/5.7, `performance-metrics.md` guidance, close-out Result/roadmap. |
| `playos-refdistro` | Only profile/capability docs/pins if needed; no kernel/image config change expected. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S125-T1 | Document the locked API, classifier matrix/thresholds, polling cadence and display/pacing guidance in `platform-api.md` §5.4/§5.7 and `performance-metrics.md`; keep `playos_perf.h` untouched | `playos-spec` | not started |
| S125-T2 | Implement `PlayOSGameQuality` + `playos_power_get_quality_recommendation()` + pure `playos__quality_recommend()`; bump to 0.10.0/minor 10 (`CMakeLists.txt`, `playos.h`, `playos.pc`, AGENTS); extend `tests/test_power.c` with the full matrix, battery boundaries (20/21, 40/41), unknown/default snapshot, out-of-range thermal, NULL guard | `playos-platform-api`, `playos-tools` | not started |
| S125-T3 | Extend `sdk-reference` with ≤1 Hz power/display/quality polling, HUD, workload scaling and `quality_frame_cap_ms` (60 Hz fallback when `display_get_info` fails); add the documented snippet/cadence to `playos-tools/docs/benchmarking.md` | `playos-samples`, `playos-tools` | not started |
| S125-T4 | Validate on Ally: deploy/run the device sample (`playos build-device.sh` + S94 `playos deploy`/`run --profile device`), exercise AC/battery and Settings power-profile transitions, record recommendation/profile/refresh and `PERF`/perf output; park impossible thermal states precisely | `playos-samples`, `playos-spec` | not started |
| S125-T5 | Update SDK docs/API reference/cookbook/skills/checker; verify sample device+desktop builds, platform-api CTest, SDK tests, `check-sdk-docs.sh`, `check-sprints.sh`, mdbook | `playos-tools`, `playos-skills`, `playos-samples` | not started |
| S125-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos_power_get_quality_recommendation()` and `PlayOSGameQuality` exist in
   `playos_power.h`; library version is 0.10.0 / `PLAYOS_API_VERSION_MINOR 10` in
   `CMakeLists.txt`, `playos.h`, `playos.pc` and AGENTS; API 1/SONAME 0 and existing
   struct/enum layouts unchanged; host CTest `test_power` covers the full classifier matrix
   (NORMAL/WARM/HOT/CRITICAL, out-of-range thermal, CHARGING/CHARGED/ON_BATTERY/UNKNOWN,
   battery 0/15/20/21/40/41/80/-1, POWER_SAVE/BALANCED/PERFORMANCE, default host snapshot,
   NULL → -1) and passes.
2. `sdk-reference` demonstrates ≤1 Hz polling, refresh-aware frame caps (60 Hz fallback for
   `display_get_info() == -1`) and visible quality adaptation; device and desktop builds
   succeed; `playos_perf.h` is unchanged and still optional; `playos-platform-api` stub and
   evdev builds both compile clean with zero new warnings.
3. On the Ally, the sample log/HUD/screenshot shows the recommendation and quality changing
   across a controlled AC/battery or profile transition with no frame stalls/errors, and
   frame timings are recorded; unavailable thermal states are parked precisely.
4. Docs/skills/checker/spec checks/mdbook pass; no display-policy or ABI break.
5. Result lists evidence, parked checks and pins.

---

## Test Strategy

- **Host:** `cmake -B build -DPLAYOS_BACKEND=stub && cmake --build build && ctest --test-dir build --output-on-failure`
  (plus an `evdev` configure/compile check); pure classifier matrix in `tests/test_power.c`;
  SDK tests; `playos-samples/sdk-reference` desktop build; `tools/check-sdk-docs.sh`.
- **On device (ROG Ally):** `sdk/scripts/build-device.sh sdk-reference`, deploy with
  `playos deploy`/`playos run --profile device` (S94), toggle AC/battery and switch power
  profile in Settings, read `playos logs --profile device`/HUD; record `PlayOSPowerInfo`,
  recommendation, refresh rate and `PERF` metrics. Do not force unsafe thermal conditions.
- **QEMU/emulator:** build-only; no hardware quality claims.

---

## Risks

| Risk | Mitigation |
|---|---|
| Polling sysfs every frame hurts performance | Existing 1 s cache in `playos_power_get_info()` is the bound; samples poll ≤1 Hz and cache the tier; tests guard the pure classifier. |
| Quality thresholds are wrong for some devices | Pure documented constants/threshold table, no capability gating, game-overridable; host matrix + Ally evidence. |
| Desktop/no-DRM build breaks adaptive sample | `playos_display_get_info()` returns -1 on hosts; sample falls back to 60 Hz; default snapshot classifies BALANCED. |
| Accidental `playos_perf.h` / mirror drift | S125 does not modify `playos_perf.h`; frame-cap helper lives in the sample + docs. |
| Thermal/state changes unavailable in test environment | Constructed `PlayOSPowerInfo` inputs for host tests; record device transitions or park honestly. |
| API overreach into display/power policy | Read-only recommendation; profile requests remain existing policy-gated API; no compositor changes. |
| Version/ABI drift in SDK docs | Bump 0.10.0/minor 10 across `CMakeLists.txt`, `playos.h`, `playos.pc`, AGENTS and `platform-api.md` in the same change. |
