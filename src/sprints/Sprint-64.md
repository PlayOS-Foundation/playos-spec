# Sprint 64 — Benchmark Workloads and Regression CI

**Goal:** Turn the measurement loop into repeatable workloads and regression protection:
benchmark suites over representative PlayOS samples, a full baseline, a periodic device-farm
workflow that uploads sanitized reports, and documentation of the workload/baseline workflow
and external-tool policy.

**Primary outcome:** `bench-full` runs shell plus raylib/GL/Vulkan workloads on a dev Ally
and produces a comparable report against `baselines/ally-1080p.json`; the scheduled
`device-bench` workflow runs smoke nightly / full weekly and uploads sanitized artifacts;
`playos-tools/docs/benchmarking.md` documents workloads, baseline updates and the policy for
PTS/OpenBenchmarking, GHUL, MangoHud, vkmark, apitrace, hyperfine, fio/iperf3/stress-ng and
audio/content tools.

**Status:** ✅ Done (2026-12-23) — T1–T4 implemented and verified on host + Ally (full
baseline recorded, `bench-smoke` compare green); QEMU schema run, CI workflow dispatch and
an S84 re-baseline remain parked (see Result).

**Sequencing:** Depends on [Sprint 62](Sprint-62.md) (`PERF` records) and
[Sprint 63](Sprint-63.md) (truthful bench/profile, suite thresholds, baseline compare,
`bench-smoke`). Does not require [Sprint 65](Sprint-65.md) (profiling image) or
[Sprint 66](Sprint-66.md) (HUD). Touches `playos-tools`, `playos-samples`, `playos-refdistro`
(workflow/scripts), `playos-spec`, `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-samples playos-refdistro playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `performance-metrics.md` (S62), `dev-companion-protocol.md`, this
sprint, `playos_dev.py` (`run_suite`, `_do_step`, baseline compare from S63),
`suites/{smoke,game,display,bench-smoke,shell-scenes}.json`, `playos_dev.py` tests,
`device-test.yml`, `perf-baseline.sh`, `scan-artifacts.sh`, memory-map recipes 13, 14 and
`testing.md`.

### State of the world (verified 2026-12-18; re-checked 2026-12-23 — treat as authoritative)

- **Suites after S63/S73:** `suites/` has `smoke`, `game`, `display`, `bench-smoke` and
  `shell-scenes`; `_do_step` supports `bench` with thresholds/target, `profile` steps
  (including `expect_scene`) and report artifacts; reports go to
  `output/tests/<run>/report.json` (aggregate) and
  `output/tests/<run>/targets/<id>/report.json`, with `reports/*.json|*.csv` and
  `screenshots/*.png` under the target dir; redaction and `scan-artifacts.sh` are in the
  runner/CI; baseline compare/update flags (`--baseline`, `--update-baseline`,
  `--baseline-target-class`, tolerance flags) and `compare` exist in the host CLI. There is
  no `bench-full` suite or full baseline yet.
  - Existing baselines: `baselines/ally-1080p.json` is the S63 two-workload seed
    (`shell-idle`, `bunnymark`); `baselines/ally-1080p-shell-scenes.json` is S73's
    per-scene baseline. S64 replaces the former with the full workload set and must keep
    `shell-idle`/`bunnymark` keys intact so `bench-smoke` still compares; leave the
    shell-scenes baseline alone.
- **Samples (19 repo dirs):** 16 raylib samples (incl. `bunnymark`, `bullet-hell`,
  `cel-shading`, `metracker`, `sdk-reference`), 2 raw WSI clients (`gl-wsi-demo`, GLES3
  default/GL46 build switch; `vulkan-wsi-demo`, Vulkan 1.3), plus the local-only gitignored
  `galaga-psp`. `playos-samples.mk` builds the packaged samples directly with the target
  compiler (not CMake/SDK) and installs them under `/usr/share/playos/games/`; manifests
  seed `/data/games/<id>/`. S62 added the optional header-only `playos_perf.h`; only
  `sdk-reference` uses it so far — benchmark workloads should emit their own records where
  practical, but compositor `PERF` role records cover all games regardless.
- **Build state:** S84 (Buildroot 2026-12 refresh, Mesa 26.3.2, kernel 7.4) is in progress
  on `playos-refdistro` branch `sprint84`. S64 tooling/suites can proceed in parallel, but
  any Ally baseline must record its image build metadata and be re-recorded after S84 lands
  if Mesa/kernel changes the numbers.
- **Device farm:** registry `~/.config/playos-dev/targets.json`; per-target `flock`
  (`device_busy`); discovery beacon caps/labels (`input`, `drm`, `audio`, `network`);
  `test --all --jobs N --report`. CI `.github/workflows/device-test.yml` runs `smoke` on the
  self-hosted `playos-ally` runner (`17 3 * * *` and manual, `PLAYOS_ALLY_HOST`), checks out
  tools + refdistro, runs `scan-artifacts.sh`, uploads `report.json`/screenshots. Its
  workflow concurrency group is `playos-device-ally` (`cancel-in-progress: false`). No
  benchmark workflow exists yet.
- **Existing baseline helper:** `playos-refdistro/scripts/perf-baseline.sh` is a manual SSH
  shell script (CPU/memory/thermal/power/shell FPS/compositor commits), not automated or
  compared; keep it as a historical/manual helper or point to the new flow.
- **Image/build info:** devd `status`/reports and S63 profiles carry `/etc/playos/build-info`,
  device id, profile, power/thermal context; baselines record this metadata.
- **Sensors/tools:** S63 added GPU VRAM/mclk/busy/temp, thermal zones, power/profile, ALSA
  xruns, game process metrics to `perf`. Dev images include SSH/dropbear/busybox; S65 adds
  opt-in profiling tools (`perf`, `strace`, `gdb`/`gdbserver`, `glmark2`, `fio`, `iperf3`,
  `stress-ng`) — this sprint does not depend on them.
- **No X11/Xwayland; Wayland only; ALSA only (ADR-0007); musl/no PTS/GHUL/MangoHud/vkmark.**
- **CI runner may be offline** (STATUS open follow-ups: recent device-test failures were
  preflight `doctor` with the Ally offline, no code fault found).

### Gotchas that will cost hours

- **Workloads are real samples launched via devd**, not synthetic host benchmarks. Each
  workload: `launch`, `expect_game`, settle/warm-up, `profile` window, `terminate`,
  `expect_game running=false`; input-driven shell scenario uses the virtual pad
  (`attach`/`seq`, `requires:["input"]`). Keep suites deterministic and bounded.
- **`profile` blocks devd:** the op is synchronous and owns the single event loop for its
  duration, so input cannot be injected *during* a profile (same limitation noted for S75).
  `shell-interaction` is therefore a scripted navigation sequence followed by a profile of
  the resulting shell state; do not call it active-input frame timing. Real input-during-
  profile requires a new devd capability outside S64.
- **Picker after `restart_shell`:** S21 restarts land on the user picker after the boot
  splash; wait for it, press `SOUTH` to sign in, wait for Home, then navigate. Seed the
  virtual pad first; end with `destroy` and `restart_shell` (see `shell-scenes.json`).
- **Image sample builds are direct:** `playos-samples.mk` compiles samples with `TARGET_CC`
  (no CMake/SDK), and `playos_perf.h` is not in the Buildroot staging tree. T1 must make the
  header available to that build (stage it and pass the include path + `PLAYOS_HAVE_PERF`
  for the instrumented samples) and mirror `sdk-reference`'s optional CMake block for
  device/desktop SDK builds. Keep the helper no-op without `PLAYOS_METRICS` and do not
  change the libplayos ABI.
- **Do not bake one machine's numbers into suites.** `bench-smoke` keeps lenient sanity
  thresholds; `bench-full` is compared against an explicit `--baseline baselines/ally-1080p.json`.
  Keep the `shell-idle` and `bunnymark` labels identical to `bench-smoke`. When refreshing,
  pass `--baseline-target-class ally-1080p` — without it `--update-baseline` records the
  device model as `target_class`. QEMU/emulator runs validate schema/tooling only (softpipe
  numbers are not a baseline).
- **Compare direction and noise.** Use S63 compare rules (fps/lows down beyond pct tolerance
  or p95/p99 up beyond tolerance fail; GPU temp up beyond temp tolerance fails; missing metric
  skips). Allow warm-up and repeats; record image/commit/power profile/thermal context so a
  run is comparable; flag or skip comparison on mismatched power profile. Do not tighten
  tolerances without evidence.
- **Sample changes must stay sandbox-safe and behavior-neutral.** Optional helper calls no-op
  when `PLAYOS_METRICS=1` is absent; samples must still build for device (and desktop where
  supported), keep manifests/icons/CMake, and behave normally in smoke/screenshots.
- **Baseline file hygiene:** commit only JSON with schema/target class/image metadata; no
  hostnames, tokens, screenshots or raw logs; update baselines only via explicit
  `--update-baseline` in a reviewed change (and record the reason in the PR/commit).
- **CI artifacts:** run `scan-artifacts.sh` before upload; upload aggregate/per-target
  reports, `reports/*.csv` and selected profile reports (not unbounded series). Reuse the
  **same** workflow concurrency group `playos-device-ally` as `device-test.yml`
  (`cancel-in-progress: false`); a different group does not serialize the two workflows
  against the one Ally. Move to a different cron minute from `17 3 * * *`.
- **Offline Ally handling:** preflight `doctor` failure on a scheduled run should produce a
  clear `device_unavailable` notice rather than a false red code failure (manual dispatch may
  fail); record the attempt in the sprint Result like STATUS does. Never fake a device run.
- **MCP schema:** `dev_test` already forwards `baseline`, `update_baseline`,
  `baseline_target_class` and tolerances (S63); keep its `TOOLS` tuple and `_call` in sync
  if any argument changes (`additionalProperties:false`).
- **No new external frameworks in the image.** PTS/GHUL/MangoHud/vkmark stay rejected/blocked
  per the policy table; document host-side alternatives instead.
- **`testing.md` is spec-owned**; update it with the benchmark layer note and keep
  `SUMMARY.md` consistent if any new doc page is added. Memory map recipe fields: six fixed
  fields; `08-gotchas.md` stays under the 14k-token cap.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 64 — Benchmark Workloads and Regression CI.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-64.md,
performance-metrics.md, dev-companion-protocol.md, playos_dev.py suite/baseline/report code,
suites/*.json, tools tests, device-test.yml, perf-baseline.sh, scan-artifacts.sh, recipes
13/14 and testing.md.

WORK ISOLATED: implement in playos-tools (suites/baseline/docs/tests/CI helpers),
playos-samples (optional perf calls in benchmark workloads + build checks), playos-refdistro
(device-bench workflow/checks), playos-spec (docs/sprint/Result) and playos-memorymap
(close-out docs). Close-out task S64-T5 is coordinator-owned — do NOT do it.

DELIVERABLE: suites/bench-full.json over shell + bunnymark/bullet-hell/cel-shading/gl-wsi-demo/
vulkan-wsi-demo (bench-smoke from S63); full Ally baseline; benchmark workload samples emit
optional PERF records; scheduled device-bench workflow (nightly smoke / weekly full or input)
with baseline compare, offline-aware preflight, artifact scan/upload; docs/benchmarking.md
with workload, baseline and external-tool policy; Ally/QEMU evidence.

FIRST ACTIONS: git status in each repo; run existing host tests; add sample perf calls and
verify builds; author bench-full + baseline; wire workflow; write docs and evidence.
```

---

## Decisions locked

1. **Workloads:** `shell` idle, `shell` scripted navigation (virtual pad, `requires:["input"]`;
   profile the settled state after the sequence — see the profile/serialization gotcha),
   raylib `bunnymark`, `bullet-hell`, `cel-shading` (ES3 translated), plus raw `gl-wsi-demo`
   (GLES3 build) and `vulkan-wsi-demo`. `sdk-reference`/`metracker` optional if caps/time
   allow. Each workload: launch → expect running → warm-up/settle (3–4 s) → `profile`
   (10 s smoke / 15 s full by default) → terminate → expect stopped. `bench-full` covers all;
   `bench-smoke` remains the fast suite from S63.
2. **Sample instrumentation:** add optional `playos_perf_frame()` calls to the benchmark
   samples via the S62 header-only helper; no new dependencies, no behavior change when
   metrics are disabled; keep device/desktop builds and packaging green.
3. **Baselines:** `baselines/ally-1080p.json` is the checked-in target-class baseline for
   `bench-full` (and `bench-smoke` where applicable), carrying schema/target class/image
   build-info, S63 profile context (`performance_profile`, `power`) and per-workload summary
   values (including `max_gpu_temp_c`). Refresh it from a `bench-full` report with
   `--update-baseline baselines/ally-1080p.json --baseline-target-class ally-1080p`,
   retaining `shell-idle`/`bunnymark`; update only explicitly; comparison uses S63
   rules/tolerances; QEMU runs informational. Leave `ally-1080p-shell-scenes.json` alone.
4. **CI workflow:** new `.github/workflows/device-bench.yml` on the self-hosted `playos-ally`
   runner, manual + scheduled (nightly `bench-smoke`, weekly or input `bench-full`), preflight
   `doctor`, baseline compare, `scan-artifacts.sh`, upload of report/per-target reports/CSVs
   and selected profile reports; offline preflight is classified `device_unavailable` (no
   false code failure on scheduled runs); reuse the `playos-device-ally` concurrency group
   from `device-test.yml`.
5. **Documentation:** `playos-tools/docs/benchmarking.md` covers workloads, suite schema,
   baseline update/tolerance rules, CI usage, and an external-tool policy table: MangoHud/
   GOverlay not shipped (native HUD S66 + profile reports), PTS/OpenBenchmarking host-side
   model only (no exporter in scope; cookbook snippet if needed), GHUL ideas absorbed (ES3 vs
   native GL/Vulkan workloads), vkmark not packaged (use sample + glmark2 if S65 image),
   apitrace host desktop only, voglperf skipped, PipeWire/JACK/Easy Effects rejected on device
   (ADR-0007 ALSA), hyperfine host-side, fio/iperf3/stress-ng documented in S65 profiling
   docs, Blender/Audacity/Ardour host content only. Update `testing.md` benchmark note.
6. **No new daemon ops, no exporter, no new packages in this sprint.**

---

## Design

### `bench-full` shape

```json
{"name":"bench-full","steps":[
  {"op":"wait","ms":3000},
  {"op":"profile","seconds":15,"label":"shell-idle","target":"shell"},
  {"op":"attach","requires":["input"]},
  {"op":"restart_shell","settle_ms":1500,"requires":["input"]},
  {"op":"wait","ms":6500},
  {"op":"seq","settle_ms":800,"requires":["input"],"steps":[
    {"op":"button","code":"SOUTH","hold_ms":90}]},
  {"op":"wait","ms":6500},
  {"op":"seq","settle_ms":800,"requires":["input"],"steps":[
    {"op":"button","code":"DPAD_RIGHT","hold_ms":90},
    {"op":"wait","ms":400},
    {"op":"button","code":"DPAD_DOWN","hold_ms":90},
    {"op":"wait","ms":400}]},
  {"op":"profile","seconds":10,"label":"shell-interaction","target":"shell",
   "requires":["input"]},
  {"op":"destroy"},
  {"op":"restart_shell","settle_ms":1500},
  {"op":"launch","id":"com.playos.sample-bunnymark"},
  {"op":"expect_game","id":"com.playos.sample-bunnymark","running":true},
  {"op":"wait","ms":4000},
  {"op":"profile","seconds":15,"label":"bunnymark","target":"game"},
  {"op":"terminate"},
  {"op":"expect_game","id":"com.playos.sample-bunnymark","running":false},
  {"op":"launch","id":"com.playos.sample-bullet-hell"},
  {"op":"expect_game","id":"com.playos.sample-bullet-hell","running":true},
  {"op":"wait","ms":4000},
  {"op":"profile","seconds":15,"label":"bullet-hell","target":"game"},
  {"op":"terminate"},
  {"op":"expect_game","id":"com.playos.sample-bullet-hell","running":false}
]}
```

Use the manifest `id` in `launch`/`expect_game`; the short directory name is only the
workload label in reports/baselines:

| Workload label | Manifest id |
|---|---|
| `bunnymark` | `com.playos.sample-bunnymark` |
| `bullet-hell` | `com.playos.sample-bullet-hell` |
| `cel-shading` | `com.playos.sample-cel-shading` |
| `gl-wsi-demo` | `com.playos.sample-gl-wsi` |
| `vulkan-wsi-demo` | `com.playos.sample-vulkan-wsi` |

Repeat the launch → expect_game → wait → profile → terminate → expect_game(false) pattern
for `cel-shading`, `gl-wsi-demo`, and `vulkan-wsi-demo`. Put `requires` on every step of a
cap-dependent block (putting it only on `profile` still runs the earlier `attach`/`seq` and
fails); optional workload steps may carry `"optional": true` where a target legitimately
lacks them.

### Baseline and compare

Reuse S63 `baselines/` schema and compare logic; `bench-full` updates the workload keyed by
label (`shell-idle`, `shell-interaction`, `bunnymark`, `bullet-hell`, `cel-shading`,
`gl-wsi-demo`, `vulkan-wsi-demo`). Records `metrics` (fps_avg, fps_1pct_low,
fps_0_1pct_low, frame_ms_p95, frame_ms_p99, cpu_percent, max_gpu_temp_c), `delta_pct`,
`passed`, artifact paths. Refresh the checked-in baseline with:

```sh
python3 playos_dev.py --host <ally> test --suite bench-full \
  --update-baseline baselines/ally-1080p.json \
  --baseline-target-class ally-1080p
```

The existing `baselines/ally-1080p.json` is the S63 seed with `shell-idle`/`bunnymark`; the
full report must keep those two labels so `bench-smoke --baseline` still matches. Baseline
`image` comes from the report `build` (version/spec/shell), and `context` from the first
profile's `performance_profile`/`power`; `max_gpu_temp_c` is per workload.

### CI workflow (`device-bench.yml`)

Checkout `playos-tools` + `playos-refdistro` (mirroring `device-test.yml`), preflight
`doctor` with `PLAYOS_ALLY_HOST`; on success run `test --suite <bench-smoke|bench-full>`
with the baseline and tolerance flags; always run `scan-artifacts.sh` and upload
`output/tests/**/report.json`, per-target reports, `reports/*.csv` and selected profile
reports. Use the **same** `concurrency: group: playos-device-ally` as `device-test.yml`
(`cancel-in-progress: false`). Scheduled cron minute distinct from `17 3 * * *` (e.g.
`43 4 * * *`); weekly full via cron day-of-week or `workflow_dispatch` input. On a
scheduled preflight failure, write a `device_unavailable` notice to the step summary and
exit 0 without running the suite; manual dispatch may fail.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | `suites/bench-full.json`; `baselines/ally-1080p.json` full baseline; sample/suite/report tests; `docs/benchmarking.md`; MCP `dev_test` baseline args already wired (keep in sync) |
| `playos-samples` | optional `playos_perf_frame()` calls in benchmark workloads; mirror `sdk-reference` CMake optional block; build/packaging verification |
| `playos-refdistro` | `.github/workflows/device-bench.yml`; make `playos_perf.h` available to the direct `playos-samples.mk` build (include path + `PLAYOS_HAVE_PERF` for instrumented samples); sample packaging/seeding checks; evidence |
| `playos-spec` | sprint/Result, `testing.md` benchmark note, roadmap/SUMMARY |
| `playos-memorymap` | new recipe `19-benchmark-regression.md` (or recipe 13 extension), recipe 13/14 updates, STATUS/gotchas at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S64-T1 | Add optional perf helper calls to benchmark workload samples; stage `playos_perf.h` / flags for direct Buildroot build and mirror CMake optional block; verify device/desktop builds and packaging | `playos-samples`, `playos-refdistro` | done |
| S64-T2 | Author `suites/bench-full.json` + per-workload steps/thresholds and the full Ally baseline (`--baseline-target-class ally-1080p`, keep `shell-idle`/`bunnymark`); validate on QEMU (schema) and Ally (metrics) | `playos-tools` | done (Ally; QEMU schema parked) |
| S64-T3 | Add `.github/workflows/device-bench.yml` (scheduled smoke/full, offline-aware preflight, baseline compare, artifact scan/upload, shared `playos-device-ally` concurrency); record run/attempt | `playos-refdistro` | done (workflow authored; dispatch parked) |
| S64-T4 | Write `docs/benchmarking.md` (workloads, suites, baselines/tolerances, CI, external-tool policy table); update spec `testing.md`; add memory-map recipe 19 | `playos-tools`, `playos-spec`, `playos-memorymap` | done |
| S64-T5 | Close-out: Result, pins, roadmap/SUMMARY status, parked checks | `playos-spec`, `playos-refdistro` | done |

---

## Acceptance Criteria (exit)

1. `suites/bench-full.json` runs on a dev Ally and produces `report.json` with `benchmarks[]`
   for shell idle/interaction, `bunnymark`, `bullet-hell`, `cel-shading`, `gl-wsi-demo` and
   `vulkan-wsi-demo`, each with real metrics (or documented optional skip), profile artifacts
   and compare results against `baselines/ally-1080p.json`.
2. Baseline comparison works end-to-end: `bench-smoke --baseline` and `bench-full --baseline`
   pass within tolerances and fail on a seeded regression (unit test + CLI check); baseline
   records image build version/spec/shell, target class `ally-1080p`, power profile/context
   and per-workload `max_gpu_temp_c`; `--update-baseline` with
   `--baseline-target-class ally-1080p` is explicit and preserves the seed labels.
3. Benchmark workload samples emit `PERF` records when metrics are enabled, remain no-op
   otherwise, build for device/desktop (including direct `playos-samples.mk` and SDK CMake)
   and are packaged/seeded on the dev image; production artifacts unchanged and lint green.
4. `device-bench.yml` exists with manual + scheduled smoke (and weekly/input full), preflight
   doctor, baseline compare, `scan-artifacts.sh` before upload, sanitized report/CSV/profile
   uploads; a run attempt is recorded (green, or `device_unavailable` if the Ally is offline).
5. `docs/benchmarking.md` documents workloads, baseline/tolerance rules, CI usage and the
   external-tool policy table; `testing.md` notes the benchmark layer; memory-map recipe 19
   (or recipe 13 extension) documents the workflow in six fields.
6. Host tests pass; QEMU run validates schema without treating softpipe numbers as a
   performance baseline; Ally evidence (reports/baseline/CI attempt) recorded.
7. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped; parked checks listed in
   `STATUS.md`.

---

## Test Strategy

- **Host (`ctest`/Python):** suite step logic for `bench-full` (profile/bench thresholds,
  launch/terminate ordering), baseline compare matrix including full workload keys, report
  schema/artifact handling, MCP schema; sample build checks via SDK.
- **QEMU:** run `bench-full` or a subset against the dev image to prove launch/profile/
  terminate/report plumbing and baseline compare schema; never assert QEMU FPS numbers.
- **On device (ROG Ally):** run `bench-full`, record report/baseline/CSVs/profile artifacts,
  verify compare pass/fail and seeded regression on a host fixture; workflow attempt and
  artifact scan evidence. Numbers are recorded as the baseline, not guarantees across units.

---

## Risks

| Risk | Mitigation |
|---|---|
| Benchmark noise/flaky CI | Warm-up/settle, 15 s windows, generous tolerances, explanatory compare output, baseline metadata, rerun guidance |
| Suite leaves game/input state dirty | `terminate` + `expect_game running=false`, existing runner cleanup (`input_destroy` on failure), per-step timeouts |
| Artifact bloat / slow uploads | Cap profile durations, upload selected reports/CSVs only, retention/log trimming |
| Ally offline for scheduled CI | Preflight classified `device_unavailable` with clear notice; manual dispatch for real verification |
| Baseline churn after image/driver changes | Explicit `--update-baseline --baseline-target-class ally-1080p` with image/commit metadata and review; re-baseline on the final S84 image if Mesa/kernel changes numbers; document reason in commit |
| Sample changes affect smoke/screenshots | Optional helper no-ops without env; run smoke/screenshot regression; keep manifests/icons/CMake intact |
| External tool policy expectations resurface | Policy table + S66 HUD + S63 reports; new integrations require a new sprint/ADR |

---

## Result

**Closed:** 2026-12-23 on `playos-tools` `7d755d4`, `playos-samples` `22bcee2`,
`playos-refdistro` `45ec597` (branch `sprint84`), `playos-spec` `50a2481` + this close-out
commit, and `playos-memorymap` recipe 19.

- **S64-T1 (samples):** `bunnymark`, `bullet-hell`, `cel-shading`, `gl-wsi-demo` and
  `vulkan-wsi-demo` call the optional `playos_perf_frame()` helper behind
  `PLAYOS_HAVE_PERF`; their CMake files detect `$PLAYOS_SDK/include/playos_perf.h`, and
  `playos-samples.mk` compiles the same five with the mirrored
  `br2-external/package/playos-samples/playos_perf.h` and `PLAYOS_HAVE_PERF=1`. Verified SDK
  device builds for all five, desktop builds for the raylib + GL samples (Vulkan WSI is
  device-profile only), and an instrumented `bunnymark` on the Ally emitted a real
  `PERF` record (`fps_avg: 120.11`); the original `/data/games` sample was restored.
- **S64-T2 (suite + baseline):** `suites/bench-full.json` covers `shell-idle`,
  `shell-interaction`, `bunnymark`, `bullet-hell`, `cel-shading`, `gl-wsi-demo` and
  `vulkan-wsi-demo` with the manifest IDs, per-step `requires:["input"]`, picker sign-in and
  virtual-pad cleanup. A green Ally run on image `0.3.22` (kernel 7.4, report
  `output/tests/20261223-102441-8d09/report.json`, 154 s) refreshed
  `baselines/ally-1080p.json` with all seven workload keys
  (bunnymark 119.78 fps; bullet-hell 55.56, cel-shading 55.57, gl-wsi-demo 54.45,
  vulkan-wsi-demo 53.79 fps; shell idle/interaction 1 fps per idle policy).
  `bench-smoke --baseline baselines/ally-1080p.json` then passed
  (`output/tests/20261223-102724-d6e0/report.json`, baseline `ok: true`). Python tests
  37/37; `test_bench_full_suite_and_baseline_schema` covers labels, manifest IDs, input
  requirements, cleanup and baseline keys.
- **S64-T3 (CI):** `.github/workflows/device-bench.yml` runs nightly `bench-smoke`
  (`43 4 * * *`), weekly `bench-full` (`13 5 * * 0`) and manual dispatch on the
  `playos-ally` runner, shares the `playos-device-ally` concurrency group with
  `device-test.yml`, classifies scheduled preflight failures as `device_unavailable`
  (step summary + `output/device-unavailable.json`) and scans/uploads reports, CSVs and
  selected profile artifacts.
- **S64-T4 (docs):** `playos-tools/docs/benchmarking.md` documents workloads, suite schema,
  baseline/compare/update rules, CI and the external-tool policy table; `testing.md` notes
  the benchmark regression layer; memory-map recipe 19 documents the procedure and recipes
  13/14 are updated. `playos-memorymap/tools/check-map.sh` is clean (19 recipes, 0
  failures); `check-sprints.sh` has no Sprint-64 issues (three pre-existing Sprint-80
  section failures remain).
- **Parked checks:** an actual `device-bench.yml` CI run must wait until the workflow reaches
  the default branch (GitHub dispatch returns 404 for branch-only workflow files); the QEMU
  schema run was not executed because the available `output/qemu` image predates the current
  WSI sample set (host schema/runner tests cover step/report/baseline logic; run it on a
  fresh QEMU dev image); production image rebuild/lint and a baseline refresh on the final
  S84 Buildroot/Mesa image remain open. All are recorded in `playos-memorymap/STATUS.md`.
- **Spec changes:** this Result and the revised Sprint 64 review notes; `testing.md`
  gained the performance-regression paragraph and the shared device-bench concurrency note.
