# Sprint 63 — Dev Companion Profiling, Tune/Monitor and Baseline Compare

**Goal:** Make the dev companion the one-command measurement loop: truthful multi-role
`bench`/`perf`, game logs, downloadable `profile` reports with power/thermal context, a
`tune` command and host-side `monitor`, suite threshold checks and checked-in baseline
comparison that fails on regressions.

**Primary outcome:** `playos-dev tune` measures the shell or a running game and downloads a
report; `playos-dev test --suite bench-smoke --baseline baselines/ally-1080p.json` passes or
fails on measured regressions; `playos-dev monitor` shows live FPS/lows/CPU/GPU/temperature;
and `perf`/`logs` cover the game process and its logs with no fabricated fields.

**Status:** ✅ Done (2026-12-18) — T1–T6 complete; host tests, QEMU schema and ROG Ally verified.

**Sequencing:** Depends on [Sprint 62](Sprint-62.md) (`PERF` JSONL records and methodology);
builds on [Sprint 44](Sprint-44.md) (perf/bench) and [Sprint 45](Sprint-45.md)
(suites/device farm). Gates [Sprint 64](Sprint-64.md) (benchmark suites/CI reuse the runner
+ compare), [Sprint 65](Sprint-65.md) and [Sprint 66](Sprint-66.md). Touches
`playos-refdistro` (devd), `playos-tools` (CLI/MCP/suites/baseline/tests),
`playos-spec` (protocol), `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [dev-companion-protocol.md](../dev-companion-protocol.md), this
sprint, `performance-metrics.md` (S62 contract), `playos-devd/main.c` around
`op_bench`/`op_perf`/`log_path_for`, `playos_dev.py` (`run_suite`, `_do_step`, reports),
`playos_dev_mcp.py`, `suites/*.json`, and memory-map recipes 13 and 14.

### State of the world (verified 2026-12-18 — treat as authoritative)

- **Devd is one C99 file:** `playos-refdistro/src/playos-devd/main.c` (~4.8k lines) with
  host-testable helpers in `devd.h` and `tests/test_devd.c` (+ `third_party/cjson`); build via
  `cmake -B build -DBUILD_TESTS=ON && cmake --build build && ctest --test-dir build`
  (`devd-util` 1/1). Installed at `/usr/sbin/playos-devd`.
- **`op_bench` (~`main.c:2584`) is a stub:** parses only `/data/log/shell-stderr.log`'s
  `fps (` line and returns `fps_min = fps_avg`, `frame_ms_p95 = frame_ms_avg`,
  `cpu_percent = 0`; duration clamp 100..60000 ms; cannot target a game.
- **`op_perf` (~`main.c:3798`)** parses the newest shell line, samples shell/compositor/overlay
  CPU/RSS over 250 ms, reads `gpu_busy_percent`, `pp_dpm_sclk`, `hwmon*/temp1_input`; missing
  values are null. No game process, VRAM/mclk/power/thermal-zone/audio data.
- **Logs:** `log_path_for()` (~`main.c:2331`) maps `shell|compositor|init|devd|boot`; no game
  source, although init writes `/data/log/game-<id>-stderr.log` (S62 adds `PERF` lines there).
  `logs` supports tail/follow, `level`, `grep`, `since_boot`, `logs_stop`.
- **Download roots:** screenshots (profiles + legacy), `log/…`, `devd/staging/…`; paths are
  relative and canonicalised (`devd_path_join`). Reports need a new `reports/…` root.
- **Capabilities** (`main.c:1392-1400`) enumerate every op; new ops require a capability
  string. Protocol doc is `playos-spec/src/dev-companion-protocol.md` (§5.10 bench, §5.2
  status, §5.27 perf, §5.8 logs; time/wifi documented in §5.29/5.30).
- **CLI/MCP:** `playos_dev.py` (1557 lines, stdlib only) has `bench`, `perf`, `logs`, `test`,
  `download`, etc.; `playos_dev_mcp.py` exposes a fixed `TOOLS` list (26 entries) with
  `additionalProperties:false` schemas. Suites `suites/{display,game,smoke}.json`; `_do_step`
  (~:700-780) supports `screenshot`, `bench` (only `min_fps`), `expect_log`, `launch`,
  `terminate`, `wait`, `seq`, `expect_game`, `expect_display`, `attach`, `destroy`,
  `restart_shell`; steps accept `timeout_ms`, `retries`, `requires`, `optional`.
- **Reports/artifacts:** suite runs write `output/tests/<run>/targets/<id>/report.json` and
  redact `token|secret|password|passphrase|key`; `scan-artifacts.sh` rejects token/PEM leaks;
  host tests are `tests/test_farm.py` and `tests/test_helpers.py`.
- **Sensors on Ally kernel 6.12 / amdgpu:** `/sys/class/drm/card0/device/` has
  `gpu_busy_percent`, `pp_dpm_sclk`, `pp_dpm_mclk` (verify), `mem_info_vram_used`,
  `mem_info_vram_total`, `gpu_metrics` (binary; parse defensively), `hwmon*/temp1_input`;
  `/proc/asound/card*/pcm*/sub*/status` and `/proc/asound/card*/stat` for ALSA state/xruns;
  `/proc/<pid>/fdinfo/*` (`drm-engine`, `drm-memory`); power supply sysfs
  (`/sys/class/power_supply/*/{status,capacity,power_now,current_now}`). All optional → null.
- **Devd is single-threaded:** a blocking capture stalls other clients; bound durations and
  document the rule (as `update` already does). No S62 snapshot or game-metrics file exists —
  read `PERF` lines from the existing logs.
- **S62 status assumed delivered:** structured `PERF` lines in shell/compositor/game stderr
  and `PLAYOS_METRICS=1` dev-only env for the header-only SDK helper. Legacy lines remain
  parseable for older images.

### Gotchas that will cost hours

- **No fabricated values.** If a metric cannot be derived (legacy log, no records yet),
  return `null` and a `source` — never reuse the average as `fps_min`/`p95` as `op_bench`
  does today. Suite thresholds treat missing metrics as an explicit failure when a threshold
  was requested.
- **Game logs are untrusted text.** Bound tail reads and line lengths (4096-byte
  `truncated` semantics as logs do), parse with cJSON, cap arrays/fields, skip malformed
  lines, and ignore non-`PERF` lines. Game ids are validated with `devd_game_id_valid()`.
- **Parsing order:** prefer `PERF` JSON records; fall back to the legacy shell/compositor
  regexes only when no structured window exists. Include `"source":"metrics"|"legacy"` in
  results.
- **`profile` blocks the event loop.** Cap `duration_ms` to 300000, reject overlapping long
  ops with `busy` where detectable, document single-threaded behavior, and make CLI/suite
  steps set a matching `timeout_ms` (`DEFAULT_STEP_TIMEOUT_MS` is 30 s, short for long
  profiles; `tune` default is 10 s).
- **Report path must stay canonical.** Write `/data/devd/reports/<id>.json` and `<id>.csv`
  atomically (tmp + rename), retain a bounded number (newest ~20), and add a
  `reports/<name>` download mapping with the same `devd_path_join`/symlink checks as staging.
  Never accept absolute paths or `..`. Keep redaction/`scan-artifacts.sh` passing (no tokens,
  no base64 payloads).
- **Capture context for comparable numbers.** Every report/baseline includes image build-info,
  device id, active performance profile (from `/data/config`/shell state if present or
  `playos_power`-related sysfs; null if unavailable), power supply status, ambient/GPU
  temperatures and battery/power readings when present. Methodology (warm-up, repeat/median,
  tolerance) comes from S62 `performance-metrics.md`; do not average across mismatched power
  profiles silently — flag it.
- **Legacy image fallback:** check `/etc/playos/build-info` and whether `PERF` lines exist;
  verify legacy parsing separately rather than claiming structured metrics from an old shell.
- **MCP schema:** every new arg must be in the `TOOLS` tuple and `additionalProperties:false`
  schema; missing args are rejected before reaching the CLI.
- **`monitor` is host-side only.** Poll the existing `perf` (and optionally tail logs) once per
  second; no new devd streaming op. Handle disconnects/retries cleanly and stop on Ctrl-C.
- **`tune` is a CLI composition**, not a new protocol op: pick target, run `profile` with a
  warm-up (`wait`/launch if needed), print/write summary and optionally open `monitor`.
- **Baseline compare is in the runner, not devd:** compute on the host from the report JSON;
  compare only keys present on both sides; document per-metric direction and missing-metric
  skips.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 63 — Dev Companion Profiling, Tune/Monitor and Baseline Compare.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-63.md,
dev-companion-protocol.md, performance-metrics.md (Sprint 62), devd's main.c
(bench/perf/logs/download), playos_dev.py suites/reports, playos_dev_mcp.py and recipes 13/14.

WORK ISOLATED: implement in playos-refdistro (devd), playos-tools (CLI/MCP/suites/baseline/
tests), playos-spec (protocol/sprint), playos-memorymap (close-out). Close-out task S63-T6 is
coordinator-owned — do NOT do it.

DELIVERABLE: truthful bench (shell/game/compositor targets, real fps/lows/p95/CPU, null not
fabricated), richer perf (games, GPU mclk/VRAM/gpu_metrics, thermal zones, power, ALSA xruns,
fdinfo), logs game:<id>, a blocking `profile` op writing JSON+CSV reports under
/data/devd/reports with download support, `playos-dev tune` + `monitor`, suite bench threshold
+ profile steps, baseline/compare logic with `--baseline`/`--update-baseline`, bench-smoke
suite + first Ally baseline, host tests, protocol/recipe updates, QEMU/Ally evidence.

FIRST ACTIONS: git status in each repo; run devd host tests; add host-testable parsing/summary
helpers; implement devd ops; then CLI/MCP/suite/baseline; verify with fixtures and a QEMU run
(or Ally if online). Commit per task.
```

---

## Decisions locked

1. **Metrics come from S62 `PERF` lines in existing stderr logs**, with legacy regex fallback;
   results report `source`. No new files/FDs/snapshot are added to shell/compositor/games in
   this sprint.
2. **`bench` is per-target:** args `{duration_ms, target?: "shell"|"compositor"|"overlay"|
   "game"|"game:<id>"}`, default `shell`; `compositor` means the compositor's `PERF` record for
   role `shell`, `overlay` its record for role `overlay`, `game` the running game (app `PERF`
   log preferred, compositor role `game` fallback) and returns `not_found` when no game is
   running; `game:<id>` validates the id and reads that game's log/fallback; duration
   100..300000 ms. Result keeps existing top-level keys (`duration_ms`, `fps_avg`, `fps_min`,
   `frame_ms_avg`, `frame_ms_p95`, `cpu_percent`) and adds `fps_1pct_low`, `fps_0_1pct_low`,
   `frame_ms_p50`, `frame_ms_p99`, `frame_ms_max`, `frames`, `window_ms`, `target`, `source`;
   unavailable values are `null`. `fps_min` is derived as `1000/frame_ms_max` when the max is
   known (else `null`); CPU percent is measured from the target process over the requested
   window (null when no pid/ticks).
3. **`profile` captures a cross-role report synchronously:** args `{duration_ms
   (1000..300000), label?, targets?: ["shell","game","overlay"]}`; samples once per ~1 s
   (first sample at `t_ms=0`), writes `/data/devd/reports/<id>.json` (schema v1:
   metadata/context, series, summary per role + `max_gpu_temp_c` + peak `cpu_percent`, sensors
   before/after, methodology fields) and `<id>.csv` (`t_ms,role,fps_avg,fps_1pct_low,
   frame_ms_p95,cpu_percent,gpu_busy,gpu_temp_c`); result `{report_id, path, csv_path,
   duration_ms, summary}` where `path`/`csv_path` are relative `reports/<id>.json|csv`.
   Game role is captured only while a game is running. Bounded retention (20 newest pairs).
   No separate `reports` list op; `download` accepts `reports/<name>`. CLI/suite steps
   download the report; `tune` prints the summary.
4. **`perf` is read-only and best-effort:** adds `games[]` (id, name, version, running, pid,
   cpu_percent, rss_kb, latest metrics summary), GPU `mclk_mhz`, `vram_used_kb`,
   `vram_total_kb`, `gpu_metrics` (parsed header subset or null), `thermal_zones[]`, `power`
   (`performance_profile` plus battery status/capacity/power_now/current_now/voltage_now when
   present), `audio` (`xruns` count + `pcms[]` state/rate/period/buffer where readable; null
   when `/proc/asound` is absent); missing files → `null`, never error.
5. **`logs` gains game sources:** `source:"game"` with `game_id` → `/data/log/game-<id>-stderr.log`
   (which also carries S62 `PERF` lines); existing tail/follow/filters/`logs_stop` apply;
   invalid id → `bad_request`.
6. **CLI/MCP:** new `playos-dev tune [--target shell|game[:id]|...] [--seconds N] [--label S]
   [--out FILE]`, `playos-dev profile` (same capture, explicit), `playos-dev monitor
   [--interval 1]`, `logs game:<id>`, `bench --target`; MCP adds `dev_profile`/`dev_monitor`
   (host-side wrapper where appropriate) and updates `dev_bench`/`dev_perf`/`dev_logs`; all
   schemas stay `additionalProperties:false`.
7. **Suites + baselines:** extend `bench` step with `target`, `max_frame_ms_p95`,
   `min_fps_1pct_low`, `max_cpu_percent` (in addition to `min_fps`); add `profile` step
   (`seconds`, `label`, `target`, optional thresholds) saving report artifacts. Add
   `suites/bench-smoke.json` (fast: shell idle + `bunnymark`) and
   `baselines/ally-1080p.json` (bootstrap file with empty `workloads` until populated on a
   device via `--update-baseline`). Test runner gains `--baseline FILE` (compare after run, fail
   exit on regression), `--update-baseline FILE` (explicit), `--tolerance-pct` and
   `--tolerance-temp`; compare rules: fps/lows regression and p95/p99 increase beyond pct
   tolerance fail; GPU temp increase beyond temp tolerance fails; missing keys →
   `skipped:missing_metric`; report extends with `benchmarks[]` (workload metrics, baseline,
   delta_pct, passed, artifacts) without breaking existing fields. Add host `compare` command
   working off-device on reports/baselines.
8. **Capabilities/protocol:** add `profile` to the hello capabilities; document updated
   `bench`/`perf`/`logs`/`download` and new `profile` in `dev-companion-protocol.md` after
   §5.30; update recipe 13/14 commands and limits.

---

## Design

### Protocol ops (delta)

| Op | Args | Result |
|---|---|---|
| `bench` (updated) | `{duration_ms, target?}` | real stats + `target`/`source`; `null` unavailable |
| `perf` (updated) | `{}` | existing + `games[]`, GPU memory/mclk/metrics, thermal zones, power/profile, audio |
| `logs` (updated) | `{source:"game", game_id, ...}` | same log shape, includes `PERF` lines |
| `profile` (new) | `{duration_ms, label?, targets?}` | `{report_id, path, duration_ms, summary}` |
| `download` (updated) | path `reports/...` | existing chunked download |

### Report shape

```json
{"v":1,"kind":"profile_report","report_id":"p-1710000000-1","created_utc":"…",
 "context":{"device_id":"…","model":"ROG Ally RC71L","image":{…},"profile":{…},
            "performance_profile":"balanced","power":{"status":"Discharging","capacity":80}},
 "label":"bunnymark","duration_ms":10000,
 "summary":{"shell":{"fps_avg":…,"fps_1pct_low":…,"frame_ms_p95":…,"frames":…},
            "game":{"app":"com.playos.sample-bunnymark", …},
            "max_gpu_temp_c":…,"cpu_percent":…},
 "series":[{"t_ms":0,"roles":{…},"cpu":{…},"gpu":{…},"temp_c":…}],
 "sensors_before":{…},"sensors_after":{…}}
```

CSV: `t_ms,role,fps_avg,fps_1pct_low,frame_ms_p95,cpu_percent,gpu_busy,gpu_temp_c`.

### Baseline compare

`baselines/ally-1080p.json` records `schema:"playos-bench-baseline-v1"`, target class,
image/build-info and per-workload summary metrics; `--baseline` compares the run's
`benchmarks[]` against it and writes `baseline`, `delta_pct`, `passed` per workload; `tune`
is `profile` + summary print/write; `monitor` loops `perf` at ~1 Hz and prints a compact
terminal line (no new daemon op).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | host-testable parsing/summary helpers; real `bench`; richer `perf`; game log source; `profile` + download root + retention; capability/audit; devd host tests |
| `playos-tools` | CLI `tune`/`profile`/`monitor`/`bench --target`/`logs game:<id>`; MCP updates; suite `bench` thresholds + `profile` step; baseline compare + update flags; `suites/bench-smoke.json`; `baselines/ally-1080p.json`; host tests + docs |
| `playos-spec` | protocol updates (ops/fields/capabilities/limits/download roots), sprint/Result/roadmap |
| `playos-memorymap` | recipe 13/14 command/limit updates, STATUS at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S63-T1 | Add host-testable metrics parsing/aggregation helpers (PERF lines, legacy fallback, stats, threshold evaluation) with fixture tests | `playos-refdistro` | done |
| S63-T2 | Implement truthful `bench`, richer `perf` (games/GPU/thermal/power/audio/fdinfo), game log source, `profile` + report/CSV + retention + download root | `playos-refdistro` | done |
| S63-T3 | Add CLI `tune`/`profile`/`monitor`/`bench --target`/`logs game:<id>` and MCP updates/schemas; timeout handling | `playos-tools` | done |
| S63-T4 | Extend suite `bench` thresholds + `profile` step, baseline compare/update logic + `compare` command; add `bench-smoke` suite and first Ally baseline; host tests | `playos-tools` | done |
| S63-T5 | Update protocol doc + recipes; verify on QEMU (schema) and Ally if reachable; add fixture-based tests; docs | `playos-spec`, `playos-memorymap` | done |
| S63-T6 | Close-out: Result, pins, roadmap/SUMMARY, memory-map updates, parked checks | `playos-spec`, `playos-refdistro` | done |

---

## Acceptance Criteria (exit)

1. `bench` on a S62 dev image returns real distinct `fps_avg`/`fps_1pct_low`/`frame_ms_p95`/
   `cpu_percent` for `shell` and a running game with `source:"metrics"`; on legacy logs it
   returns `null` for underivable fields and never reuses the average as a percentile;
   `target:"game"` with no game returns `not_found`.
2. `playos-dev tune --target game --seconds 10 --out report.json` produces and downloads a
   report with context (image/build-info, performance profile/power if readable), per-role
   summary, per-second series and sensors; `profile` returns `report_id`/`path`; reports
   retain/redact correctly and validate against the documented shape.
3. `perf` reports game process CPU/RSS, GPU VRAM/mclk/busy/temp, thermal zones, power/profile
   and ALSA state/xruns on the Ally (null only when sysfs/proc absent); `logs game:<id>`
   returns game logs including `PERF` lines; invalid ids return `bad_request`.
4. `suites/bench-smoke.json` runs on the Ally (or QEMU schema-valid) and produces
   `benchmarks[]` with thresholds/pass and profile artifacts; `test --baseline` exits 0 within
   tolerance and non-zero on a seeded regression; `--update-baseline` is explicit; host tests
   cover pass, fps/p95 regression, temp failure, missing-metric skip and compare off-device.
5. `playos-dev monitor` shows live values updated ~1 Hz and exits cleanly; CLI/MCP host tests
   pass; devd host tests (`devd-util` + new) pass.
6. Protocol doc lists the `profile` capability and updated/new ops/fields/limits; recipes 13/14
   updated; QEMU evidence and Ally evidence (or explicitly parked Ally check) recorded.
7. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped.

---

## Test Strategy

- **Host (`ctest` + Python):** devd helper fixture tests (PERF/legacy parsing, malformed and
  oversized lines, retention, path canonicalisation, threshold eval); CLI tests for
  tune/profile/monitor parsing and suite/baseline compare matrix; MCP schema validation.
- **QEMU:** run `bench`, `profile`/`tune`, `download`, `logs game:<id>`, `bench-smoke` without
  performance assertions (softpipe numbers informational); assert report schema and artifacts.
- **On device (ROG Ally):** run `tune` on shell and a sample game, `perf`, a `bench-smoke`
  run with baseline recorded; record report JSON/CSV and compare pass/fail; park human checks
  if the device is offline.

---

## Risks

| Risk | Mitigation |
|---|---|
| Blocking `profile` stalls clients / CLI timeout | Bounded duration ≤300 s, documented single-threaded rule, per-step `timeout_ms`, CLI timeout tuned to duration |
| Untrusted game log lines poison parsing | Bounded tail/line reads, cJSON parse, caps, skip malformed/non-PERF lines; validated game ids |
| Reports leak secrets/grow unbounded | Atomic write, retention ~20, existing redaction + `scan-artifacts.sh`; no tokens/base64 |
| Sensor paths differ by device | Best-effort reads, nulls, document matrix; no failure on missing files |
| Baseline flakiness / noise | Methodology (warm-up, repeats/median, tolerance), context metadata (power profile/thermal), lenient bootstrap baseline |
| Bench shape breaks existing callers | Keep existing top-level keys; update CLI/MCP/suite tests; document null semantics |

---

## Result

**Closed:** 2026-12-18 on `playos-refdistro`, `playos-tools`, `playos-spec`,
`playos-memorymap` (pins in `versions.lock`).

- **What shipped:** devd `metrics.c` host-testable `PERF`/legacy parser + latest-record lookup;
  truthful per-target `bench` (shell/compositor/overlay/game[:id], real stats, null when
  unavailable, measured CPU, `fps_min` from max); richer `perf` (games, GPU mclk/VRAM/
  `gpu_metrics`, thermal zones, power/profile, ALSA xruns/pcms); `logs` game source;
  synchronous `profile` JSON+CSV reports under `/data/devd/reports/` (20 retained, reported
  via `reports/…` download); `profile` capability; CLI `bench --target`, `logs game:<id>`,
  `profile`, `tune`, `monitor`, host-only `compare`; MCP `dev_profile`/`dev_monitor`/
  `dev_compare` + updated schemas; suite `bench` thresholds and `profile` step + downloaded
  artifacts; `--baseline`/`--update-baseline`/tolerance flags with `benchmarks[]` reports;
  `suites/bench-smoke.json`; `baselines/ally-1080p.json` populated from the Ally; protocol doc
  + recipes 13/14 updated. Fixed during verification: devd log-tail returned oldest lines in
  the tail buffer (ring-buffer fix) and stale frame timestamps across empty windows polluted
  stats (reset fix).
- **Evidence:** `devd-util` 1/1 (new parser/latest tests), `playos-tools` Python 33/33
  (thresholds, profile artifacts, baseline matrix, compare CLI, update-baseline, MCP schemas);
  `check-sprints.sh` 0/0, `mdbook build` OK, `check-map.sh` 0/0. QEMU dev image (rebuilt, boot
  check OK): `perf` schema, `profile`/`tune` JSON+CSV downloads, `logs game:<id>` + invalid-id
  rejection, `sdk-reference` game `PERF` + `PLAYOS_METRICS=1`, `bench-smoke` report schema.
  ROG Ally (`dev-s63-20261218b`, slot A good): shell/compositor `PERF` lines, `bench 6
  --target shell` source metrics 8.09 fps / p95 128 ms / CPU 2.8%, `perf` full sensor/game
  data, `profile`/`tune` reports, game helper 55.67 fps, `tune --target game` 119.78 fps,
  `monitor`, `bench-smoke --update-baseline` then two `--baseline` passes; baseline recorded
  (`shell-idle` 8.11 fps, `bunnymark` 119.78 fps) with image + performance/power context.
- **Parked/limits:** QEMU TCG/softpipe is too slow to satisfy FPS thresholds (schema/tooling
  only); production image rebuild/lint not rerun; no separate `reports` list op (download only,
  intentional).
- **Spec changes:** protocol doc §5.7/5.8/5.10/5.27, capabilities, §5.31 `profile`, limits and
  allowlisted roots; performance-metrics doc clarifies empty-window reset; recipes 13/14
  updated; STATUS/roadmap/pins closed out.
