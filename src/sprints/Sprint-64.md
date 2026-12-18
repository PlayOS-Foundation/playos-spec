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

**Status:** 🟡 Specified (2026-12-18) — implementation not started.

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
`suites/{smoke,game,display}.json`, `playos_dev.py` tests, `device-test.yml`,
`perf-baseline.sh`, `scan-artifacts.sh`, memory-map recipes 13/14 and `testing.md`.

### State of the world (verified 2026-12-18 — treat as authoritative)

- **Suites after S63:** `suites/` has `smoke`, `game`, `display`, `bench-smoke`; `_do_step`
  supports `bench` with thresholds/target, `profile` steps and report artifacts; reports go
  to `output/tests/<run>/report.json` + per-target reports + screenshots; redaction and
  `scan-artifacts.sh` are in the runner/CI; baseline compare/update flags and `compare` exist
  in the host CLI (`--baseline`, `--update-baseline`, tolerance flags). There is no
  `bench-full` suite or full baseline yet.
- **Samples (19 dirs):** 17 raylib samples (incl. `bunnymark`, `bullet-hell`, `cel-shading`,
  `metracker`, `sdk-reference`) plus raw `gl-wsi-demo` (GLES3 default, GL46 build switch) and
  `vulkan-wsi-demo` (Vulkan 1.3). `playos-samples.mk` builds each and installs under
  `/usr/share/playos/games/`; manifests seed `/data/games/<id>/`. S62 added the optional
  header-only `playos_perf.h`; only a reference sample may use it so far — benchmark workloads
  should emit their own records where practical, but compositor `PERF` role records cover all
  games regardless.
- **Device farm:** registry `~/.config/playos-dev/targets.json`; per-target `flock`
  (`device_busy`); discovery beacon caps/labels (`input`, `drm`, `audio`, `network`);
  `test --all --jobs N --report`. CI `.github/workflows/device-test.yml` runs `smoke` on the
  self-hosted `playos-ally` runner (`17 3 * * *` and manual, `PLAYOS_ALLY_HOST`), checks out
  tools + refdistro, runs `scan-artifacts.sh`, uploads `report.json`/screenshots. No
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
- **Do not bake one machine's numbers into suites.** `bench-smoke` keeps lenient sanity
  thresholds; `bench-full` is compared against an explicit `--baseline baselines/ally-1080p.json`.
  QEMU/emulator runs validate schema/tooling only (softpipe numbers are not a baseline).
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
- **CI artifacts:** run `scan-artifacts.sh` before upload; upload report + per-target reports,
  CSVs and selected profile reports (not unbounded series); separate concurrency group or
  share the existing device group so two suites never hit one Ally; move to a different
  cron minute from `17 3 * * *`.
- **Offline Ally handling:** preflight `doctor` failure on a scheduled run should produce a
  clear `device_unavailable` notice rather than a false red code failure (manual dispatch may
  fail); record the attempt in the sprint Result like STATUS does. Never fake a device run.
- **MCP schema:** if `dev_test` forwards baseline args (S63 may already), update the `TOOLS`
  tuple and `_call` together (`additionalProperties:false`).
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

1. **Workloads:** `shell` idle, `shell` scripted interaction (virtual pad, `requires:["input"]`),
   raylib `bunnymark`, `bullet-hell`, `cel-shading` (ES3 translated), plus raw `gl-wsi-demo`
   (GLES3 build) and `vulkan-wsi-demo`. `sdk-reference`/`metracker` optional if caps/time
   allow. Each workload: launch → expect running → warm-up/settle (3–4 s) → `profile`
   (10 s smoke / 15 s full by default) → terminate → expect stopped. `bench-full` covers all;
   `bench-smoke` remains the fast suite from S63.
2. **Sample instrumentation:** add optional `playos_perf_frame()` calls to the benchmark
   samples via the S62 header-only helper; no new dependencies, no behavior change when
   metrics are disabled; keep device/desktop builds and packaging green.
3. **Baselines:** `baselines/ally-1080p.json` is the checked-in target-class baseline for
   `bench-full` (and `bench-smoke` where applicable), carrying schema/target class/image/
   build-info/power-profile context and per-workload summary values. Update only explicitly
   (`--update-baseline`); comparison uses S63 rules/tolerances; QEMU runs informational.
4. **CI workflow:** new `.github/workflows/device-bench.yml` on the self-hosted `playos-ally`
   runner, manual + scheduled (nightly `bench-smoke`, weekly or input `bench-full`), preflight
   `doctor`, baseline compare, `scan-artifacts.sh`, upload of report/per-target reports/CSVs
   and selected profile reports; offline preflight is classified `device_unavailable` (no
   false code failure on scheduled runs); concurrency group protects the device.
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
  {"op":"attach"},
  {"op":"restart_shell"},
  {"op":"seq","steps":[
    {"op":"button","code":"DPAD_RIGHT","hold_ms":80},
    {"op":"wait","ms":400},
    {"op":"button","code":"DPAD_DOWN","hold_ms":80},
    {"op":"wait","ms":400}]},
  {"op":"profile","seconds":10,"label":"shell-interaction","target":"shell",
   "requires":["input"]},
  {"op":"launch","id":"com.playos.sample-bunnymark"},
  {"op":"expect_game","id":"com.playos.sample-bunnymark","running":true},
  {"op":"wait","ms":4000},
  {"op":"profile","seconds":15,"label":"bunnymark","target":"game"},
  {"op":"terminate"},
  {"op":"expect_game","id":"com.playos.sample-bunnymark","running":false},
  {"op":"launch","id":"com.playos.sample-bullet-hell"},
  {"op":"wait","ms":4000},
  {"op":"profile","seconds":15,"label":"bullet-hell","target":"game"},
  {"op":"terminate"}
]}
```

Repeat the launch/profile/terminate pattern for `cel-shading`, `gl-wsi-demo`,
`vulkan-wsi-demo`; each optional workload can be marked optional where caps are missing.

### Baseline and compare

Reuse S63 `baselines/` schema and compare logic; `bench-full` updates the workload keyed by
label (`shell-idle`, `shell-interaction`, `bunnymark`, `bullet-hell`, `cel-shading`,
`gl-wsi-demo`, `vulkan-wsi-demo`). Records `metrics` (fps_avg, fps_1pct_low,
fps_0_1pct_low, frame_ms_p95, frame_ms_p99, cpu_percent, max_gpu_temp_c), `delta_pct`,
`passed`, artifact paths.

### CI workflow (`device-bench.yml`)

Checkout `playos-tools` + `playos-refdistro`, preflight `doctor` with `PLAYOS_ALLY_HOST`;
on success run `test --suite <bench-smoke|bench-full>` with the baseline and tolerance flags;
always run `scan-artifacts.sh` and upload `output/tests/**/report.json`, CSVs and recent
profile reports. Scheduled cron minute distinct from `17 3 * * *` (e.g. `43 4 * * *`); weekly
full via cron day-of-week or `workflow_dispatch` input.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | `suites/bench-full.json`; `baselines/ally-1080p.json` full baseline; sample/suite/report tests; `docs/benchmarking.md`; `dev_test` baseline args if not already wired |
| `playos-samples` | optional `playos_perf_frame()` calls in benchmark workloads; build/packaging verification |
| `playos-refdistro` | `.github/workflows/device-bench.yml`; sample packaging/seeding checks; evidence |
| `playos-spec` | sprint/Result, `testing.md` benchmark note, roadmap/SUMMARY |
| `playos-memorymap` | new recipe `18-benchmark-regression.md` (or recipe 14 extension), recipe 13/17 updates, STATUS/gotchas at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S64-T1 | Add optional perf helper calls to benchmark workload samples; verify device/desktop builds and packaging | `playos-samples` | not started |
| S64-T2 | Author `suites/bench-full.json` + per-workload steps/thresholds and the full Ally baseline; validate on QEMU (schema) and Ally (metrics) | `playos-tools` | not started |
| S64-T3 | Add `.github/workflows/device-bench.yml` (scheduled smoke/full, offline-aware preflight, baseline compare, artifact scan/upload, concurrency); record run/attempt | `playos-refdistro` | not started |
| S64-T4 | Write `docs/benchmarking.md` (workloads, suites, baselines/tolerances, CI, external-tool policy table); update spec `testing.md`; add memory-map recipe 18 | `playos-tools`, `playos-spec`, `playos-memorymap` | not started |
| S64-T5 | Close-out: Result, pins, roadmap/SUMMARY status, parked checks | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. `suites/bench-full.json` runs on a dev Ally and produces `report.json` with `benchmarks[]`
   for shell idle/interaction, `bunnymark`, `bullet-hell`, `cel-shading`, `gl-wsi-demo` and
   `vulkan-wsi-demo`, each with real metrics (or documented optional skip), profile artifacts
   and compare results against `baselines/ally-1080p.json`.
2. Baseline comparison works end-to-end: `bench-smoke --baseline` and `bench-full --baseline`
   pass within tolerances and fail on a seeded regression (unit test + CLI check); baseline
   metadata records image/build-info and power/thermal context; `--update-baseline` is
   explicit.
3. Benchmark workload samples emit `PERF` records when metrics are enabled, remain no-op
   otherwise, build for device/desktop and are packaged/seeded on the dev image; production
   artifacts unchanged and lint green.
4. `device-bench.yml` exists with manual + scheduled smoke (and weekly/input full), preflight
   doctor, baseline compare, `scan-artifacts.sh` before upload, sanitized report/CSV/profile
   uploads; a run attempt is recorded (green, or `device_unavailable` if the Ally is offline).
5. `docs/benchmarking.md` documents workloads, baseline/tolerance rules, CI usage and the
   external-tool policy table; `testing.md` notes the benchmark layer; memory-map recipe 18
   (or 14 extension) documents the workflow in six fields.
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
| Baseline churn after image/driver changes | Explicit `--update-baseline` with image/commit metadata and review; document reason in commit |
| Sample changes affect smoke/screenshots | Optional helper no-ops without env; run smoke/screenshot regression; keep manifests/icons/CMake intact |
| External tool policy expectations resurface | Policy table + S66 HUD + S63 reports; new integrations require a new sprint/ADR |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (report/baseline files, compare tests, CI
  run/attempt, Ally/QEMU evidence).
- What was parked and why (`playos-memorymap/STATUS.md` must carry it too).
- What this changed in the specs.
