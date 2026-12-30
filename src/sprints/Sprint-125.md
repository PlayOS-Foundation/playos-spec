# Sprint 125 — Power, Thermal and Display-Aware Game Runtime

**Goal:** Make it straightforward for games to adapt to handheld reality: expose a small
game-facing quality/performance recommendation derived from existing power/thermal/display
capabilities, document high-refresh/frame-pacing patterns, and add a sample that adjusts
visual workload on battery/thermal pressure while respecting `PLAYOS_PERF` metrics.

**Primary outcome:** `libplayos` exposes a documented additive quality recommendation API
and SDK samples/docs demonstrate polling power/thermal/display state and adapting quality
and frame pacing on the Ally; host tests verify classification boundaries and a device
sample shows the recommendation changing with power/thermal state without blocking frames.

**Status:** ✅ Done (2026-12-30) — implemented, host/desktop/ROG Ally validated; see Result.

**Sequencing:** Builds on S98 (power/thermal/display sysfs + profile), S88 (device
capabilities), S62/S63 (perf metrics/bench), S96 (profile read); S124 (haptics/input)
follows this sprint per the roadmap. Touches `playos-platform-api`, `playos-tools`,
`playos-samples`, `playos-spec`, `playos-refdistro` (pins only; no source/kernel/Buildroot
defconfig change), `playos-skills` (reference version/API updates), `playos-memorymap`.
A local rebuild of the `output/ally` Buildroot `playos-platform-api` package plus
`scripts/export-sdk.sh output/ally` is required to build/run the new sample against the
new symbol; that generated SDK payload is not committed.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-platform-api playos-tools playos-samples playos-spec playos-refdistro playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/platform-api.md` (§3 Versioning, §5.4 Display, §5.7 Power,
§5.10/§5.11 current-version statements), `performance-metrics.md`,
`playos-platform-api/include/playos/playos_power.h`, `include/playos/playos_display.h`,
`include/playos/playos_device.h`, `src/playos_power.c`, `src/playos_power_internal.h`,
`src/playos_display.c`, `tests/test_power.c`, `playos-samples/sdk-reference/`,
`playos-samples/cloud-demo/README.md`, `playos-tools/docs/benchmarking.md`,
`playos-tools/docs/{sdk,api-reference,cookbook,troubleshooting,sdl3-porting,cloud-services}.md`,
`playos-tools/tools/check-sdk-docs.sh`, `playos-refdistro/scripts/export-sdk.sh`,
`playos-skills/skills/playos/references/{sdk,marketplace}.md`,
`playos-spec/src/sprints/Sprint-98.md`, `Sprint-96.md`, `Sprint-62.md`, `Sprint-63.md`.

### State of the world (verified against code 2026-12-30)

- `playos-platform-api` is `0.9.0`, `PLAYOS_API_VERSION_MINOR 9`,
  `PLAYOS_API_VERSION 1`, SONAME `libplayos.so.0` (`CMakeLists.txt` project and target
  `VERSION 0.9.0`, `include/playos/playos.h`, committed
  `playos-tools/sdk/pkgconfig/playos.pc` 0.9.0). HEAD is `33ac09f`; host stub `ctest` is
  10/10 today (`test_power` only asserts guards, info fill, hwmon matchers and
  platform_profile mapping). S125 bumps the library to **0.10.0 / minor 10**;
  `PLAYOS_API_VERSION` stays 1 and SONAME stays 0.
- `playos_power.h` provides `PlayOSPowerInfo` (`power_state`, `battery_percent`,
  `minutes_remaining`, `thermal_state` NORMAL/WARM/HOT/CRITICAL, CPU/GPU temp,
  `active_profile` BALANCED/POWER_SAVE/PERFORMANCE) and
  `playos_power_request_profile()` (control-socket IPC; thermal policy may deny).
  `playos_power_get_info()` already has a process-wide 1 s monotonic cache
  (`g_cached*`, `monotonic_ms()`; `playos_power.c:40-49,361-414`) and is best-effort: it
  returns 0 for non-NULL `info` and fills defaults when sysfs is absent
  (`battery_percent = -1`, `power_state = UNKNOWN`, `thermal_state = NORMAL`,
  `active_profile` from platform_profile/EPP, fallback `BALANCED`). Do **not** add
  another cache layer; the quality function calls `playos_power_get_info()` and derives
  the tier from the snapshot.
- **There is no power/display backend split.** `playos_power.c` and `playos_display.c` are
  compiled into `libplayos` for every backend; `backend_stub.c` / `backend_evdev.c` cover
  input only. Host/stub builds read real host sysfs/DRM when those nodes exist (e.g. a
  laptop battery/platform_profile/display), so a desktop build is not guaranteed to report
  BALANCED/60 Hz; when the nodes are absent the defaults above apply and display falls
  back to 60 Hz. Pure classifier tests construct `PlayOSPowerInfo` and never depend on the
  host.
- `playos_display_get_info()` reads `/sys/class/drm/*/status` + EDID **without a cache**
  (only `get_brightness` has a 1 s cache); it zeroes `info` and returns **-1** on hosts
  without DRM or on failure (common for headless/container hosts). Callers must cache the
  result, treat `refresh_rate < 30.0f` as unusable, and fall back to 60 Hz.
  `hdr_supported` is always 0 (post-MVP). Games never change display policy;
  `playos_display_set_vsync()` remains a stub.
- `playos_device.h` reports `playos_device_has_capability("power.battery")`,
  `"display.brightness"`, etc. Capabilities are advisory; the classifier does **not** gate
  on them (battery presence is already visible as `battery_percent >= 0` and
  `power_state != UNKNOWN`).
- `playos_perf.h` is optional header-only SDK scaffolding with **three byte-identical
  mirrored copies**: `playos-tools/sdk/perf/playos_perf.h`,
  `playos-tools/sdk/include/playos_perf.h`, and
  `playos-refdistro/br2-external/package/playos-samples/playos_perf.h`. It is not part of
  libplayos ABI. **Do not modify `playos_perf.h` in S125** — put the frame-cap helper in
  the sample + docs to avoid mirror/sync and spec churn.
- `sdk-reference` is the canonical reference sample (`playos-samples/sdk-reference/src/main.c`,
  optional `PLAYOS_HAVE_PERF` block, `REFERENCE_VERSION`/manifest `1.0.2`,
  `SetTargetFPS(60)`, 7 rotating rectangles, HUD). No sample reacts to
  power/thermal/display state today. Its README documents the exercised API surface and
  carries a `2026-12-28` validation date.
- **SDK/tooling artifacts:** `playos-tools/sdk/{toolchain,lib,include,desktop,frameworks,
  share}` are generated (gitignored) and currently hold 0.9.0; they are refreshed by
  `playos-refdistro/scripts/export-sdk.sh output/ally`. The export builds the desktop
  `libplayos` shim from workspace `playos-platform-api` source but copies the device musl
  `libplayos.so` from `output/ally`, so rebuild the Buildroot `playos-platform-api`
  package there and re-export before `build-device.sh`/`build-desktop.sh` can link the new
  symbol. `playos-platform-api/install/` is a tracked legacy 0.3 install tree (not used by
  current builds) and `docs/api/html/` is generated; ignore both when bumping.
- **Version/checker docs:** `tools/check-sdk-docs.sh` requires the token `0.9.0` and the
  sample README token `2026-12-28`, and fails if any `playos_*` function in
  `include/playos/*.h` is missing from `docs/api-reference.md`. Version text also lives in
  `playos-tools/docs/sdk.md` (`minor 9`, `0.9.0`), `README.md`,
  `docs/troubleshooting.md`, `docs/sdl3-porting.md`, `docs/cloud-services.md`,
  `sdk-reference/README.md`, `cloud-demo/README.md`, `playos-platform-api/AGENTS.md`,
  `playos-spec/src/platform-api.md` (§3 example; §5.10/§5.11 current-version statements),
  and `playos-skills/skills/playos/references/{sdk,marketplace}.md`. Update them in the
  same change.
- **Device state:** the Ally was last observed on dev image `0.3.54` (SSH unreachable for
  a fresh check 2026-12-29); current images ship libplayos 0.9.0. A sample linked against
  the new symbol only runs once the device has `libplayos` 0.10.0 (refreshed dev
  image/update or library hot-swap); `playos deploy` installs only the game directory.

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

- **`playos_display_get_info()` is uncached.** It reads sysfs/EDID on every call (unlike
  the 1 s-cached `playos_power_get_info()`); poll it at ≤1 Hz in the sample refresh tick
  and cache the `PlayOSDisplayInfo` + `have_display` flag in state. Treat
  `refresh_rate < 30.0f` and `-1` as 60 Hz.
- **Host builds can read real host sysfs/DRM.** The stub/desktop `libplayos` has no
  synthetic power/display backend; on a laptop the classifier may reflect host
  battery/profile and display info may succeed. Only headless/hardware-less hosts yield
  the BALANCED/60 Hz defaults. Keep deterministic assertions on constructed
  `PlayOSPowerInfo` values, not on the host snapshot.
- **Checker traps:** `tools/check-sdk-docs.sh` hardcodes required tokens `'0.9.0'` and
  the sample README `'2026-12-28'`, and its API symbol check fails until the new header
  function is listed in `docs/api-reference.md`. Update the checker + docs in the same
  change. Also update the two `PLAYOS_API_VERSION_MINOR is 9 / library 0.9.0` statements
  in `platform-api.md` §5.10/§5.11 (and the §3 example), plus `playos-skills` references.
- **Never hand-edit generated payloads.** `playos-tools/sdk/{toolchain,lib,include,desktop,
  frameworks,share}` and `playos-platform-api/docs/api/html` are generated; the tracked
  legacy `playos-platform-api/install/` tree is stale (0.3) and unused. Refresh the SDK
  with `playos-refdistro/scripts/export-sdk.sh output/ally` after rebuilding the
  `playos-platform-api` Buildroot package in `output/ally`.
- **Device library mismatch:** the sample links `playos_power_get_quality_recommendation`
  from `libplayos.so.0`; an Ally on image `0.3.54`/`0.3.55` (libplayos 0.9.0) will fail
  to load the binary. Refresh the dev image/update or hot-swap `libplayos.so.0.10.0` (with
  `libplayos.so.0` symlink) before deploying; `playos deploy` only installs the game
  directory. Verify Ally SSH reachability first (unreachable in the 2026-12-29 check).
- **Test build options:** `cmake -B build -DPLAYOS_BACKEND=stub -DPLAYOS_BUILD_TESTS=ON`
  (`PLAYOS_BUILD_TESTS` defaults ON); use a separate `build-evdev` directory for
  `-DPLAYOS_BACKEND=evdev`. `tests/test_power.c` includes `${CMAKE_SOURCE_DIR}/src` so it
  can call the pure internal classifier; keep `playos_power_internal.h` internal-only.

---

## Locked API and rules (reviewed 2026-12-30)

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
| any other `active_profile` value | base = BALANCED (fail-safe) |
| `thermal_state == NORMAL` | thermal cap = HIGH |
| `thermal_state == WARM` | thermal cap = BALANCED |
| `thermal_state == HOT` or `CRITICAL` | thermal cap = LOW |
| any out-of-range thermal enum | thermal cap = LOW (fail-safe) |
| `power_state == ON_BATTERY` and `0 <= battery_percent <= 20` | battery cap = LOW |
| `power_state == ON_BATTERY` and `21 <= battery_percent <= 40` | battery cap = BALANCED |
| `power_state == ON_BATTERY` and (`battery_percent > 40` or battery out of `0..100`, incl. `-1`) | battery cap = HIGH (unknown/out-of-range never caps) |
| `power_state != ON_BATTERY` (CHARGING/CHARGED/UNKNOWN or any other value) | battery cap = HIGH |
| `info` is NULL | return PLAYOS_QUALITY_BALANCED (defensive; callers pass non-NULL) |

Threshold constants (`#define PLAYOS_QUALITY_BATTERY_LOW_PERCENT 20`,
`PLAYOS_QUALITY_BATTERY_MEDIUM_PERCENT 40`) documented in `playos_power.h`/`platform-api.md`.

Resulting examples (asserted in tests): default/unknown snapshot → BALANCED; PERFORMANCE
on AC, NORMAL → HIGH; PERFORMANCE + WARM → BALANCED; PERFORMANCE + HOT → LOW; BALANCED +
NORMAL on AC → BALANCED; POWER_SAVE + NORMAL on AC → LOW; BALANCED on battery 80% → BALANCED;
PERFORMANCE on battery 80% → HIGH; PERFORMANCE on battery 35% → BALANCED; BALANCED on
battery 15% → LOW; battery 20 → LOW cap, 21 → BALANCED cap, 40 → BALANCED cap, 41 → no cap;
invalid `active_profile` (e.g. 99) → BALANCED; invalid `thermal_state` (e.g. 99) with
PERFORMANCE → LOW; `ON_BATTERY` battery `-2`/`101` acts as unknown (PERFORMANCE → HIGH,
BALANCED → BALANCED). The public function returns -1 for a NULL `out`; the pure helper
returns `PLAYOS_QUALITY_BALANCED` for NULL `info` — test both distinct cases.

### Display/frame pacing (sample + docs, no perf-header change)

`playos_display_get_info()` is uncached and may return -1 (it zeroes the struct); the
sample keeps a cached `PlayOSDisplayInfo` + `have_display` flag refreshed in the ≤1 Hz
tick and falls back to 60 Hz when `have_display == 0` or `refresh_rate < 30.0f`.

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

Frame cap is enforced with raylib `SetTargetFPS`/`WaitTime`, not busy loops: convert the
cap with `SetTargetFPS((int)(1000.0 / cap_ms + 0.5))` (clamp ≥1) and call it only when the
tier or cached refresh rate changes, never every frame. Workload scaling: HIGH 2000
particles, BALANCED 1000, LOW 500 (no heap allocation in the render loop); HUD shows
quality, profile, refresh and cap. Polling: refresh quality + display info at most once
per second (and on profile/display changes), caching both in sample state; do not call
`playos_display_get_info()` per frame (uncached sysfs/EDID); `playos_power_get_info()` is
already 1 s cached inside the library; `playos_perf_frame(dt_ms)` stays optional.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 125 — Power, Thermal and Display-Aware Game Runtime.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-125.md,
playos-spec/src/platform-api.md (§3, §5.4, §5.7, §5.10/§5.11), performance-metrics.md; read
playos-platform-api/include/playos/playos_power.h, playos_display.h, playos_device.h,
src/playos_power.c, src/playos_power_internal.h, tests/test_power.c, playos-samples/sdk-reference,
playos-tools/docs/benchmarking.md, playos-tools/tools/check-sdk-docs.sh,
playos-refdistro/scripts/export-sdk.sh, playos-skills references and Sprint-98/96/62/63.

WORK ISOLATED: implement additive libplayos APIs/helpers in playos-platform-api, sample
and docs in playos-samples/playos-tools, spec/profile updates where specified. Close-out
S125-T6 is coordinator-owned; do not do it. No kernel, compositor policy or shell change.

GROUND TRUTH (verified 2026-12-30): `playos_power.c` and `playos_display.c` read
sysfs/DRM directly in every backend (only input is backend-split) — no stub power backend
exists; `playos_power_get_info()` already has a 1 s monotonic cache; default host snapshot
classifies BALANCED only when sysfs is absent (a laptop host may read real values);
`playos_display_get_info()` is uncached, zeroes info and returns -1 without DRM (cache at
≤1 Hz, fall back to 60 Hz); version bump 0.9.0/minor 9 -> 0.10.0/minor 10 across
CMake/header/pc/AGENTS/docs/platform-api.md/checker; rebuild `output/ally` platform-api +
`scripts/export-sdk.sh output/ally` before device/desktop sample builds; the device must
have libplayos 0.10.0 before the sample runs; do NOT modify `playos_perf.h` (three
mirrors); `check-sdk-docs.sh` requires `0.9.0` + README date `2026-12-28` tokens and
documents every header `playos_*` function in `docs/api-reference.md`; update
`playos-skills` references. Follow the exact classifier matrix in "Locked API and rules".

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
   lower the profile base; out-of-range thermal enums fail safe to LOW, out-of-range
   `active_profile` falls back to BALANCED, and unknown/out-of-range battery values
   (negative or >100) apply no battery cap (HIGH). The public function returns -1 only
   for NULL `out`; the pure helper returns BALANCED for NULL `info`.
3. **Display/frame pacing stays read-only and out of `playos_perf.h`:** use existing
   `playos_display_get_info()` (uncached; cache at ≤1 Hz, fall back to 60 Hz on `-1` or
   `refresh_rate < 30.0f`) and `playos_perf.h`; the refresh-aware cap helper lives in the
   sample + `benchmarking.md`, with `SetTargetFPS((int)(1000.0 / cap_ms + 0.5))` applied
   only when the tier/refresh changes. No new compositor API, no resolution/VRR/HDR
   change.
4. **No per-frame OS I/O:** `playos_power_get_info()` is cached 1 s inside the library,
   but `playos_display_get_info()` is uncached (sysfs/EDID each call). Samples refresh
   quality + display info at ≤1 Hz and cache the tier, `PlayOSDisplayInfo` and
   `have_display` in their state; document the cadence.
5. **Sample scope:** extend `sdk-reference` (no new sample repo entry) so it polls
   power/display/quality at ≤1 Hz, shows the tier/profile/refresh/cap on the HUD, scales
   workload/frame cap, and degrades cleanly on hosts without sysfs/DRM (BALANCED + 60 Hz
   fallback; a laptop host may read real sysfs/DRM); bump `REFERENCE_VERSION` + manifest
   to `1.0.3`, update the README API-surface table and validation date (and the checker's
   matching date token); keep `playos_perf.h` optional. Store republish is not required
   for S125 acceptance.
6. **ABI/version:** additive minor bump **0.9.0 → 0.10.0** (`PLAYOS_API_VERSION_MINOR` 9 → 10,
   `PLAYOS_API_VERSION` stays 1, SONAME stays 0); update `CMakeLists.txt` (project + target
   `VERSION`), `include/playos/playos.h`, `playos-tools/sdk/pkgconfig/playos.pc`,
   `playos-platform-api/AGENTS.md`, `playos-tools/docs/{sdk,api-reference,cookbook,
   benchmarking,troubleshooting,sdl3-porting,cloud-services}.md`, `playos-tools/README.md`,
   `playos-samples/{sdk-reference,cloud-demo}/README.md`, `tools/check-sdk-docs.sh`
   (required `0.10.0` + README date token + new API token), `platform-api.md` (§3, §5.4,
   §5.7, §5.10/§5.11 version statements), and `playos-skills` references (`sdk.md`/
   `marketplace.md`). Refresh generated SDK payloads via rebuild + `export-sdk.sh`; do not
   hand-edit `sdk/{include,lib,desktop,...}` or the tracked legacy
   `playos-platform-api/install/` tree.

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

Host/stub builds with no sysfs/DRM yield the `PlayOSPowerInfo` defaults (BALANCED) and a
60 Hz display fallback; on a real laptop host the existing sysfs/DRM readers may return
host values. Every classifier branch is covered by pure host tests with constructed
`PlayOSPowerInfo` values, and the sample degrades without hardware.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | Add `PlayOSGameQuality` + `playos_power_get_quality_recommendation()` + pure `playos__quality_recommend()` in `playos_power_internal.h`/`playos_power.c` (reuse existing 1 s cache, no new cache); bump 0.10.0/minor 10 in `CMakeLists.txt` (project + target `VERSION`), `include/playos/playos.h`, `AGENTS.md`; extend `tests/test_power.c` with full matrix incl. invalid profile/thermal, battery boundaries 20/21/40/41 and -2/-1/101, API NULL `-1` vs internal NULL `BALANCED`, default snapshot. Do not hand-edit the tracked legacy `install/` tree. |
| `playos-samples` | Extend `sdk-reference` (≤1 Hz quality + **cached** display poll, HUD quality/profile/refresh/cap, adaptive particle workload 2000/1000/500, refresh-aware `quality_frame_cap_ms` + `SetTargetFPS` change-only, 60 Hz fallback when `display_get_info` fails); bump `REFERENCE_VERSION` + manifest to `1.0.3`; update `README.md` API surface table + validation date; build device/desktop against a refreshed SDK. |
| `playos-tools` | `sdk/pkgconfig/playos.pc` `Version: 0.10.0`; docs: `docs/benchmarking.md` (frame-cap helper + cadence + uncached display), `docs/api-reference.md` (new symbol + enum/thresholds; required by the symbol checker), `docs/cookbook.md` (quality example/frame pacing), `docs/sdk.md` (minor 10 / libplayos 0.10.0 + power API row), `README.md`, `docs/troubleshooting.md`, `docs/sdl3-porting.md`, `docs/cloud-services.md`; update `tools/check-sdk-docs.sh` required `0.10.0` token, README date token, new API token; run `tools/check-sdk-docs.sh` + SDK tests. |
| `playos-spec` | `platform-api.md` §3 example + §5.4/§5.7 contract + §5.10/§5.11 current-version statements, `performance-metrics.md` quality/frame-pacing guidance, close-out Result/roadmap. |
| `playos-skills` | Update `skills/playos/references/sdk.md` current stack (minor 10, libplayos 0.10.0, quality API) and `marketplace.md` libplayos version references; refresh the installed skill (`scripts/install-skill.sh`); run `scripts/check-repo.sh`. |
| `playos-refdistro` | `br2-external/package/playos-platform-api/playos-platform-api.mk` package version `0.9.0` → `0.10.0` + close-out pins (`PLAYOS_PLATFORM_API_COMMIT`, `PLAYOS_TOOLS_COMMIT`, `PLAYOS_SAMPLES_COMMIT`, `PLAYOS_SPEC_COMMIT`); no kernel/defconfig change. Local (uncommitted) `output/ally` `playos-platform-api` rebuild + `scripts/export-sdk.sh output/ally` is the device/desktop build prerequisite. |
| `playos-memorymap` | Close-out STATUS/pins/parked checks (record the `playos-skills` commit in STATUS notes; no `versions.lock` skills pin exists). |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S125-T1 | Document the locked API, classifier matrix/thresholds (including fail-safe edges), polling cadence and display/pacing guidance in `platform-api.md` (§3, §5.4, §5.7, §5.10/§5.11 version statements) and `performance-metrics.md`; keep `playos_perf.h` untouched | `playos-spec` | done |
| S125-T2 | Implement `PlayOSGameQuality` + `playos_power_get_quality_recommendation()` + pure `playos__quality_recommend()`; bump 0.10.0/minor 10 (`CMakeLists.txt` project+target, `playos.h`, `playos.pc`, `AGENTS.md`); extend `tests/test_power.c` with the full matrix, battery boundaries (20/21, 40/41, -1/-2/101), invalid profile/thermal, unknown/default snapshot, API NULL `-1` and internal NULL `BALANCED`; verify stub and evdev builds + CTest | `playos-platform-api`, `playos-tools` | done |
| S125-T3 | Extend `sdk-reference` with ≤1 Hz power/display/quality polling (cache `PlayOSDisplayInfo` + tier in state), HUD, workload scaling (2000/1000/500 particles), `quality_frame_cap_ms` + `SetTargetFPS` applied on tier/refresh change (60 Hz fallback when `display_get_info` fails/<30 Hz); bump REFERENCE_VERSION+manifest to `1.0.3`; update README API table/date; add snippet/cadence to `playos-tools/docs/benchmarking.md`; rebuild `output/ally` platform-api package + `export-sdk.sh output/ally` before device/desktop builds | `playos-samples`, `playos-tools`, `playos-refdistro` | done |
| S125-T4 | Validate on Ally: ensure the device carries `libplayos` 0.10.0 (refreshed dev image/update or library hot-swap; `playos deploy` only installs the game), then `playos deploy . --host <ally>` / `playos run . --profile device --host <ally>` with `playos logs`; exercise AC/battery and Settings power-profile transitions (Balanced/Performance/Power Save), record recommendation/profile/refresh/cap and `PERF`/perf output; park impossible thermal states precisely; verify Ally SSH first | `playos-samples`, `playos-spec` | done |
| S125-T5 | Update SDK docs/API reference/cookbook/benchmarking/version rows, `check-sdk-docs.sh` tokens (0.10.0 + README date + new API), `playos-skills` references; verify sample device+desktop builds against refreshed SDK, platform-api CTest (stub + evdev compile), SDK tests, `check-sdk-docs.sh`, `playos-skills/scripts/check-repo.sh`, `check-sprints.sh`, mdbook | `playos-tools`, `playos-skills`, `playos-samples` | done |
| S125-T6 | Close-out: Result/evidence, pins (platform-api, tools, samples, spec), roadmap/STATUS/MODULES, parked checks (record skills commit in STATUS) | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos_power_get_quality_recommendation()` and `PlayOSGameQuality` exist in
   `playos_power.h`; library version is 0.10.0 / `PLAYOS_API_VERSION_MINOR 10` in
   `CMakeLists.txt` (project+target), `playos.h`, `playos.pc`, `playos-platform-api/AGENTS.md`,
   `docs/sdk.md`/`README.md` and `platform-api.md`; API 1/SONAME 0 and existing struct/enum
   layouts unchanged; host CTest `test_power` covers the full classifier matrix
   (NORMAL/WARM/HOT/CRITICAL, out-of-range thermal → LOW, invalid profile → BALANCED,
   CHARGING/CHARGED/ON_BATTERY/UNKNOWN, battery 0/15/20/21/40/41/80/-1/-2/101,
   POWER_SAVE/BALANCED/PERFORMANCE, default snapshot; public NULL `out` → -1; internal NULL
   `info` → BALANCED) and passes.
2. `sdk-reference` demonstrates ≤1 Hz polling with cached display info, refresh-aware frame
   caps (60 Hz fallback when `display_get_info()` returns -1 or <30 Hz), visible quality
   adaptation and `SetTargetFPS` applied only on change; device and desktop builds succeed
   against the refreshed SDK; `playos_perf.h` is unchanged (three byte-identical mirrors)
   and still optional; `playos-platform-api` stub and evdev builds both compile clean with
   zero new warnings.
3. On the Ally (device carrying `libplayos` 0.10.0), the sample log/HUD/screenshot shows
   the recommendation and quality changing across a controlled AC/battery or profile
   transition with no frame stalls/errors, and frame timings are recorded; unavailable
   thermal states (e.g. HOT/CRITICAL) are parked precisely.
4. Docs/skills/checker/spec checks/mdbook pass, including `docs/api-reference.md` listing
   the new symbol, `check-sdk-docs.sh` token/date updates, and `platform-api.md`
   §5.10/§5.11 version statements; `playos-skills/scripts/check-repo.sh` passes; no
   display-policy or ABI break.
5. Result lists evidence, parked checks and pins (platform-api, tools, samples, spec) plus
   the playos-skills commit in STATUS notes.

---

## Test Strategy

- **Host:** `cmake -B build -DPLAYOS_BACKEND=stub -DPLAYOS_BUILD_TESTS=ON && cmake --build build && ctest --test-dir build --output-on-failure`
  (10/10 baseline before S125; plus a separate `cmake -B build-evdev -DPLAYOS_BACKEND=evdev && cmake --build build-evdev`
  compile check); pure classifier matrix in `tests/test_power.c`; SDK tests
  (`python3 -m unittest discover -s sdk/tests` in `playos-tools`); `playos-samples/sdk-reference`
  desktop build after `export-sdk.sh output/ally` (or via sibling platform-api build);
  `tools/check-sdk-docs.sh`; `cmp` the three `playos_perf.h` mirrors; `playos-skills/scripts/check-repo.sh`.
- **SDK/device prerequisite:** rebuild `playos-platform-api` in `playos-refdistro/output/ally`
  (e.g. `make -C buildroot BR2_EXTERNAL="$PWD/br2-external" O="$PWD/output/ally" playos-platform-api-rebuild`),
  then `scripts/export-sdk.sh output/ally` (desktop shim from workspace source, device
  libplayos from `output/ally`). Device must also carry `libplayos` 0.10.0 (refreshed dev
  image/update or library hot-swap) before running a sample linked against the new symbol.
- **On device (ROG Ally):** `"$PLAYOS_SDK/scripts/build-device.sh" sdk-reference`, then
  `playos deploy . --host <ally>` and `playos run . --profile device --host <ally>` /
  `playos logs`; toggle AC/battery and switch power profile in Settings (Balanced /
  Performance / Power Save), read HUD/logs; record `PlayOSPowerInfo`, recommendation,
  profile, refresh rate, cap and `PERF` metrics. Verify SSH reachability first (last check
  2026-12-29 was unreachable). Do not force unsafe thermal conditions.
- **QEMU/emulator:** build-only; no hardware quality claims.

---

## Risks

| Risk | Mitigation |
|---|---|
| Polling sysfs every frame hurts performance | Existing 1 s cache in `playos_power_get_info()` is the bound; samples poll ≤1 Hz and cache the tier; tests guard the pure classifier. |
| Quality thresholds are wrong for some devices | Pure documented constants/threshold table, no capability gating, game-overridable; host matrix + Ally evidence. |
| Desktop/no-DRM build breaks adaptive sample | `playos_display_get_info()` is uncached and returns -1 on headless/no-DRM hosts; sample caches display info at ≤1 Hz and falls back to 60 Hz; when sysfs is absent the default snapshot classifies BALANCED (a laptop host may read real sysfs/DRM). |
| Accidental `playos_perf.h` / mirror drift | S125 does not modify `playos_perf.h`; frame-cap helper lives in the sample + docs. |
| Thermal/state changes unavailable in test environment | Constructed `PlayOSPowerInfo` inputs for host tests; record device transitions or park honestly. |
| API overreach into display/power policy | Read-only recommendation; profile requests remain existing policy-gated API; no compositor changes. |
| Version/ABI drift in SDK docs | Bump 0.10.0/minor 10 across `CMakeLists.txt`, `playos.h`, `playos.pc`, AGENTS, `platform-api.md` §3/§5.10/§5.11, `docs/sdk.md`/`README.md`/other docs, `check-sdk-docs.sh` tokens and `playos-skills` in the same change. |
| Checker breaks on new symbol / stale tokens | `check-sdk-docs.sh` enumerates every header `playos_*` function (document the new API in `docs/api-reference.md`) and hardcodes `0.9.0` + sample README `2026-12-28`; update both tokens with the docs. |
| Sample links new symbol but device has libplayos 0.9.0 | Rebuild/refresh the SDK payload and ensure the Ally carries libplayos 0.10.0 (new dev image/update or library hot-swap) before `playos deploy`/`run --profile device`; `playos deploy` installs only the game. |
| Uncached display read in the render loop | `playos_display_get_info()` reads sysfs/EDID per call; cache the result and poll at ≤1 Hz in the sample, with 60 Hz fallback on `-1`/`<30 Hz`. |
| Stale generated/legacy artifacts confuse the bump | Ignore tracked legacy `playos-platform-api/install/` (0.3) and gitignored `sdk/{include,lib,desktop,...}`/`docs/api/html`; update source + re-export. |

---

## Result

**Closed:** 2026-12-30 — implemented and validated on host, desktop and the ROG Ally.

### Implemented

- **`playos-platform-api` (`c47ecc1`)** — `PlayOSGameQuality` (`LOW=0`/`BALANCED=1`/`HIGH=2`),
  `PLAYOS_QUALITY_BATTERY_LOW_PERCENT` (20) / `_MEDIUM_PERCENT` (40) and
  `playos_power_get_quality_recommendation()` in `playos_power.h`; pure
  `playos__quality_recommend()` in `playos_power.c`/`playos_power_internal.h` (min of
  profile base, thermal cap, battery cap; invalid profile → BALANCED, invalid thermal →
  LOW, unknown/out-of-range battery → no cap; NULL snapshot → BALANCED while public NULL
  `out` → -1); library **0.10.0 / `PLAYOS_API_VERSION_MINOR 10`** (API 1, SONAME 0) in
  `CMakeLists.txt` (project + target), `include/playos/playos.h`, `AGENTS.md`; full
  classifier matrix in `tests/test_power.c`.
- **`playos-samples` (`8c6fe2b`)** — `sdk-reference` 1.0.3 polls quality + **cached**
  `PlayOSDisplayInfo` at ≤1 Hz, logs context changes, shows quality/profile/thermal/power/
  display/refresh/cap on the HUD, scales particles 500/1000/2000, computes
  `quality_frame_cap_ms()` (60 Hz fallback on `-1`/`<30 Hz`, 120 Hz clamp) and applies
  `SetTargetFPS` only when the tier/refresh changes; manifest/README/API-surface updated.
- **`playos-tools` (`d6a843f`)** — `sdk/pkgconfig/playos.pc` 0.10.0; docs updates
  (`sdk.md`, `api-reference.md` 82 symbols, `cookbook.md`, `benchmarking.md` quality
  section, `README.md`, troubleshooting/sdl3-porting/cloud-services); `check-sdk-docs.sh`
  tokens updated (`0.10.0`, sample README date, new API/type); `playos-skills` `41ab23b`
  references updated + installed skill refreshed.
- **`playos-spec`** — `platform-api.md` §3 example, §5.4 display (uncached/policy),
  §5.7 power (API + classifier matrix), §5.10/§5.11 version statements (minor 10/0.10.0);
  `performance-metrics.md` §6 quality-aware pacing guidance; sprint/roadmap close-out.
- **`playos-refdistro` (`playos-platform-api.mk` 0.10.0 + pins)** — Buildroot package
  version bumped; local `output/ally` `playos-platform-api` rebuilt and
  `scripts/export-sdk.sh output/ally` refreshed (gitignored payload). No kernel/defconfig
  change; `playos_perf.h` mirrors byte-identical (unchanged).

### Evidence

- **Host:** `playos-platform-api` stub CTest **10/10** (incl. full quality matrix),
  evdev build OK, no new warnings in `-Wall -Wextra -Wpedantic`; perf mirrors `cmp`
  identical; SDK tests **153/153**; `check-sdk-docs.sh` **533/0** (13 headers, 82
  symbols); `check-sprints.sh` **147/0**; `mdbook build` OK; `playos-skills/scripts/
  check-repo.sh` 0 failures.
- **Sample builds:** device (musl, NEEDED `libplayos.so.0` + `libraylib.so.600`, undefined
  `playos_power_get_quality_recommendation`) and desktop both build with zero
  `-Wall -Wextra` warnings against the refreshed SDK (`libplayos` 0.10.0); desktop bounded
  Xvfb run logged `quality BALANCED profile BALANCED thermal NORMAL power UNKNOWN battery
  -1% display fallback 60.0 Hz cap 16.7 ms target 60 fps particles 1000`.
- **ROG Ally** (dev `0.3.55`, AC CHARGING 79%, thermal NORMAL, display EDID 60.0 Hz;
  temporarily bind-mounted `libplayos` 0.10.0 over the shipped 0.9.0 path, restored after
  with SHA-256 match `a4d915a6…`): `playos deploy` 1.0.3 + `playos run --profile device`;
  profile changes via the same control-socket IPC as Settings (`setprof`) produced
  `quality BALANCED` → `HIGH`/PERFORMANCE (2000 particles) → `LOW`/POWER_SAVE (500
  particles, cap 33.3 ms, 30 fps) → `BALANCED`; HUD screenshot OCR confirmed
  `quality: LOW profile: POWER_SAVE thermal: NORMAL ... display: EDID 60.0 Hz cap 33.3 ms
  (30 fps, 500 particles)`; PERF windows recorded (LOW p50 33.33 ms; BALANCED p50
  ~19.4 ms / ~53 fps), no errors beyond the expected touch-panel warning.
- **Dev image follow-up (2026-12-30 23:20 UTC):** local `make ally-build` rebuilt the Ally
  dev image (`rootfs.squashfs` 81 MB; `libplayos.so.0.10.0` with
  `playos_power_get_quality_recommendation`; build-info spec `d689bad`);
  `scripts/build-install-kernel.sh ally` refreshed `bzImage.install`; a dev-signed v3
  bundle `dev-s125-20261230` (184 MB rootfs + boot) was applied over devd to the Ally
  slot b (active b; slot a `0.3.55` retained as rollback). The native slot-b run (no bind
  mount) with `/data/games/com.playos.sdk-reference` 1.0.3 logged `quality BALANCED ...
  cap 16.7 ms target 60 fps particles 1000` and the 80% charge-limit transition
  (`CHARGING 79%` → `CHARGING 80%` → `power UNKNOWN 80%`). The shipped `playos-samples`
  package does not contain `sdk-reference`, so the sample stays a `/data/games` deploy.
  Generated `output/` payloads and bundle are uncommitted.
- **Commits:** platform-api `c47ecc1`, samples `8c6fe2b`, tools `d6a843f`, skills `41ab23b`,
  refdistro package/pins + spec/memorymap close-out in this change set.

### Parked checks

- **AC/DC unplug on the Ally:** the device stayed on AC (`AC0 online=1`; the battery
  reached the 80% charge limit and reported `Not charging`, which the existing power
  reader maps to `UNKNOWN` — the sample logged `power UNKNOWN battery 80%`). Profile
  transitions were exercised live and `ON_BATTERY` battery caps/boundaries (0/15/20/21/40/
  41/80/-1/-2/101) are covered by host tests. The physical unplug/replug run remains open.
- **Thermal HOT/CRITICAL on hardware:** not induced (unsafe); host matrix covers WARM/HOT/
  CRITICAL and invalid enums; the Ally reported NORMAL during the run.
- **Device image:** done in the 2026-12-30 follow-up — local `make ally-build` image
  (`libplayos` 0.10.0 native) is active on Ally slot b with slot a `0.3.55` as rollback;
  `sdk-reference` 1.0.3 remains in `/data/games` (the image's `playos-samples` package
  does not ship it). The next published dev release (`dev-v*`) must still be cut by CI.
- **Emulator:** 1.0.3 was not re-run in QEMU (prior 1.0.2 run PASSED 2026-12-28; S125
  treats emulator as build-only/no hardware claims).
