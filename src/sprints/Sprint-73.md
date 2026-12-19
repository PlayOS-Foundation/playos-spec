# Sprint 73 — Per-Scene Shell Performance Attribution and Baselines

**Goal:** Make shell frame telemetry attributable to the screen the user is actually on.
Extend the Sprint 62 performance contract additively with an optional `scene` field on shell
`PERF` records (unknown additive fields are already allowed in v1), reset the shell window on
scene changes so one record never mixes screens, and teach `playos-devd`/`playos-dev`
profile/bench/perf/monitor/report paths to carry and summarise scenes. Add a scripted
`shell-scenes` profiling suite and an Ally evidence baseline so future tuning can attribute
frame windows to `users`, `home`, `library`, `settings`, etc.

**Primary outcome:** shell `PERF` lines on dev images include `"scene":"<name>"` for
single-scene windows (idle/suspended still emit nothing); `perf_stats` golden vectors stay
intact and scene formatting/reset cases pass; devd profile samples/summary/bench/perf expose
scene attribution (`summary.scenes` + `scene` fields) without breaking CSV/legacy/existing
fields; `suites/shell-scenes.json` runs on the Ally via the virtual pad and records a
sanitized evidence baseline with `users`/`home`/`library`/`settings` scenes; existing S62/S63
consumers and baselines keep working unchanged.

**Status:** ✅ Done (2026-12-19) — T1–T4 implemented; verified on host, QEMU boot check and ROG Ally (`shell-scenes` suite + baseline). Readiness-reviewed 2026-12-19 against the post-Sprint-72 tree.

**Sequencing:** Depends on [Sprint 62](Sprint-62.md) (PERF contract) and
[Sprint 63](Sprint-63.md) (devd/CLI profile/bench/reports/baselines), and on
[Sprint 68](Sprint-68.md)–[Sprint 72](Sprint-72.md) for stable screen names/routes
(`SCREEN_LIBRARY`, `SCREEN_NETWORK`, `SCREEN_SYSTEM` and classic screens). Optionally
integrates with [Sprint 64](Sprint-64.md) workloads/baselines if landed. Touches
`playos-shell`, `playos-spec` (`performance-metrics.md` + sprint), `playos-tools`
(playos-dev CLI/MCP/suites/baselines/tests), `playos-refdistro` (devd metrics/profile/
bench + tests), `playos-memorymap` close-out. No platform API/compositor/init/runtime/raylib
backend changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-spec/src/performance-metrics.md` (§2 optional fields, §3
shell window rules, §4 golden vectors), `playos-shell/src/perf_stats.{c,h}`,
`tests/test_perf_stats.c`, `src/main.c` PERF section (init at ~1251-1258, add/tick/format at
~1692-1704), `playos-refdistro/src/playos-devd/{devd.h,metrics.c,main.c}`
(`devd_metrics_t`, `devd_parse_perf_line`, `devd_metrics_latest`,
`metrics_summary_json`, `build_profile_summary`, `op_profile`, `op_bench`, `op_perf`),
`src/playos-devd/tests/test_devd.c`, `playos-tools/tools/playos-dev/playos_dev.py`
(`request_profile`, `format_monitor_line`, `_do_step`, `_profile_threshold_metrics`,
`make_baseline_from_report`, `run_suite`), `playos_dev_mcp.py`, `tests/test_helpers.py`/
`test_farm.py`, `suites/*.json`, `baselines/`, and memory-map
`MODULES/shell/issues.md` (SHELL-12).

### State of the world (verified 2026-12-19, after Sprint 72)

- **Contract:** `performance-metrics.md` v1 already states "Unknown additive fields are
  allowed; consumers must ignore them." `PERF` schema required fields include `v`/`kind`/
  `ts_ms`/`origin`/`role`/`window_ms`/`frames`/`fps_avg`/`frame_ms`/`lows`; optional include
  `app`, `pid`, `zero_copy`, `copied`, `marks`. Shell emits `origin:"shell"`, `role:"shell"`;
  compositor emits roles `shell|game|overlay`; SDK helper emits `game/game`. Human `fps (...)`
  lines remain unchanged. Window closes at ≥5000 ms; shell samples rendered frames only; idle/
  suspended/no-render windows emit nothing; previous timestamp discarded on empty windows.
  The contract has no `scene` field yet.
- **Shell implementation (post-S72):** `src/perf_stats.c/.h` (`perf_window_init/add/tick`,
  `perf_stats_compute`, `perf_format_record(buf,size,origin,role,ts_ms,window_ms,stats)`
  with golden vectors V1–V3 in `tests/test_perf_stats.c` — the current signature has no
  scene parameter). `main.c` gates `perf_on` on `/etc/playos/devd.enable` at ~1254; init
  `perf_window_init` at 1255-1258; rendered-frame `perf_window_add` and `perf_window_tick` +
  `perf_format_record(..., "shell", "shell", now_ms, perf_window_ms, &perf_st)` at 1692-1704;
  it always emits `"shell","shell"`. `SCREEN_HOME` etc. enum has 12 values:
  `SCREEN_HOME`, `SCREEN_GAME_DETAIL`, `SCREEN_SETTINGS`, `SCREEN_ABOUT`, `SCREEN_TIME`,
  `SCREEN_GALLERY`, `SCREEN_RECOVERY`, `SCREEN_INSTALLER`, `SCREEN_USERS`, `SCREEN_LIBRARY`,
  `SCREEN_NETWORK`, `SCREEN_SYSTEM`. Screen transitions go through `shell_switch_screen()`
  (~924), which sets `current_screen` and `screen_change_until`. Shell host tests are 16
  suites including `perf_stats`.
- **Devd (post-S63):** `devd.h` defines `devd_metrics_t` (`origin`, `role`, `app`,
  timestamps, frames, fps/p95 fields, `have` bits; currently no scene field). `metrics.c`
  parses `PERF ` lines with cJSON (`devd_parse_perf_line`, ~34) and `devd_metrics_latest(path,
  origin, role, allow_legacy, out)` (~236) picks the last matching record (legacy fallback
  only when no PERF matched). `main.c` `metrics_summary_json` (~3987) builds the per-role
  metrics summary; `op_bench` (~2629) reads latest target metrics and returns existing
  top-level fields; `op_perf` (~4365) returns sensor/service/game data plus shell metrics;
  `build_profile_summary` (~4566) builds `summary.{shell,game,overlay,max_gpu_temp_c,
  cpu_percent}`; `op_profile` (~4634) samples once per second into `series[]`, writes JSON
  report (`summary`, `series`, context, methodology) and CSV header
  `t_ms,role,fps_avg,fps_1pct_low,frame_ms_p95,cpu_percent,gpu_busy,gpu_temp_c`
  (~4690). Devd is single-threaded; `profile` blocks other clients (1–300 s). Host tests are
  `src/playos-devd/tests/test_devd.c`, CMake target `test_devd`, CTest name `devd-util`; they
  currently test helper/parser/metrics-latest functions (no scene cases).
- **Playos-dev:** `request_profile` (~833) sends `duration_ms`/`targets`/`label`;
  `format_monitor_line` (~864) prints `shell fps=... p95=... cpu=... | gpu=...` plus optional
  game; `_do_step` (~1001) supports `attach`, `destroy`, `restart_shell`, `seq` (steps like
  `{"op":"button","code":"SOUTH","hold_ms":90}`), `wait`, `launch`, `terminate`,
  `expect_game`, `expect_display`, `expect_log`, `screenshot`, `bench`, `profile` (seconds/
  label/target/thresholds; downloads report JSON/CSV); `_profile_threshold_metrics` (~988)
  reads `summary[role]` and `cpu_percent`/`max_gpu_temp_c`; `run_suite` writes
  `benchmarks[]` entries (id/workload/op/target/metrics/thresholds/artifacts/context) and
  report artifacts under `reports/<id>.json|csv`. `make_baseline_from_report` (~770) writes
  schema `playos-bench-baseline-v1` with `workloads` metrics and optional context;
  `apply_baseline_to_report` compares `BENCH_COMPARE_KEYS`. Suites are `smoke`, `game`,
  `display`, `bench-smoke`; `baselines/ally-1080p.json` exists (S63 bench-smoke). Python tests
  are `tests/test_helpers.py` and `tests/test_farm.py`; MCP `TOOLS` are in
  `playos_dev_mcp.py` with `additionalProperties:false` (`dev_profile`/`dev_monitor` already
  exist and return the devd result; no new args are required for S73).
- **Loop/gating:** shell emits PERF only on dev images (`/etc/playos/devd.enable`), only for
  rendered frames, no production telemetry; idle 1 fps/0% CPU, active ~60 fps, suspended 0%
  CPU. `playos-shell` host build uses `cmake -B build -DBUILD_TESTS=ON && cmake --build
  build && ctest --test-dir build`; devd host build is `cmake -B build -DBUILD_TESTS=ON` in
  `playos-refdistro/src/playos-devd`.

### Gotchas that will cost hours

- **Contract stays v1 and additive.** Add optional `"scene":"<name>"` to shell records; do
  not change `v`, required fields, formulas, golden vectors or human FPS lines. Consumers
  must tolerate older records without `scene` (compositor/game/legacy lines never have it).
  Update `performance-metrics.md` §2 field table/example, §3 shell scene-window rule and §6
  methodology note (scene comparisons only valid for the same scene/conditions).
- **Exact scene grammar and omission rule:** scene names are the stable identifiers
  `users`, `home`, `library`, `settings`, `gallery`, `game_detail`, `network`, `system`,
  `recovery`, `installer`, `about`, `time` (1–32 bytes, `[A-Za-z0-9._-]`). Map from
  `enum playos_screen` in one shell helper with an explicit case per enum value; unknown
  returns NULL. Formatter validates; if scene is NULL, empty, contains an invalid character
  or exceeds 32 bytes, omit the `"scene"` field entirely (do not truncate/escape or emit
  empty/null). No JSON escaping is needed because the allowed alphabet excludes quotes/
  backslashes/controls.
- **One window = one scene, and exact reset point.** A PERF window covers ≥5 s, so a screen
  change inside a window would blend scenes. In `main.c`'s `if (perf_on)` block (runs every
  loop, not only rendered frames), before `perf_window_add`/`perf_window_tick`:
  derive `scene = shell_perf_scene(s->current_screen)`; if the scene string differs from the
  tracked `perf_scene` (including first loop when empty), call
  `perf_window_reset(&perf_win, now_ms)` and copy the new scene name into a `char
  perf_scene[33]` (empty when NULL); then if `rendered_frame` add `now_ms`; then tick/flush.
  Reset discards unflushed intervals, clears `last_ts`/`have_last`, sets
  `window_start_ms=now_ms`, `initialized=1`; no <5 s record, no old-scene record, and the
  first rendered frame after reset creates no interval. Idle/suspended still emit nothing;
  never force frames. This is the only scene-reset rule.
- **`perf_stats` API choice is locked:** add `void perf_window_reset(perf_window_t *w,
  long long now_ms)` and `int perf_format_record_scene(char *buf, size_t bufsize,
  const char *origin, const char *role, const char *scene, long long ts_ms,
  long long window_ms, const perf_stats_t *st)`. Keep `perf_format_record(...)` with its
  existing signature as a wrapper calling the new function with `scene=NULL`, preserving
  existing callers/tests. `perf_format_record_scene` emits `"scene":"<name>"` after
  `"role":"<role>"` and before `"window_ms"` when valid; output remains ≤1024 bytes,
  newline-terminated, `PERF ` prefix. Golden V1–V3 values unchanged.
- **Devd scene parsing/aggregation is locked:** add `char scene[33]` to `devd_metrics_t` and
  helper `int devd_scene_valid(const char *s)` (grammar above). `devd_parse_perf_line` parses
  optional `scene` string; valid → copy, missing/invalid/non-string/too-long → leave empty;
  legacy lines leave empty. No new `DEVD_M_*` bit. `metrics_summary_json` adds
  `"scene":"<name>"` only when non-empty (so `series[].roles.shell` and `summary.shell` carry
  it automatically; game/compositor/legacy have none). `summary.scenes` is built from the
  **last observed shell metrics per scene** during the profile sample loop: keep a bounded
  array (12 scene names max, or 16) of `{scene, devd_metrics_t}` updated whenever a shell
  sample has a non-empty scene; after the loop add `"scenes": {<scene>: metrics_summary_json(
  last_metrics_for_scene), ...}` with keys sorted lexicographically; omit `"scenes"` entirely
  if no shell scene was observed. `summary.shell` remains the latest shell sample. CSV header/
  columns stay unchanged (scene is JSON-only). `op_bench` adds optional `"scene"` to its
  result only when selected metrics' scene is non-empty (target shell or fallback); `op_perf`
  adds top-level optional `"scene"` only when shell metrics exist with non-empty scene
  (omit otherwise, no null). Existing fields/legacy fallbacks stay unchanged.
- **Profile timing and stale latest records:** `devd_metrics_latest` reads the last matching
  `PERF` line from the append-only log. After shell restart or navigation, the latest record
  can still belong to the previous scene/session until the new scene's first ≥5 s window
  flushes. Suite steps must wait at least **6500 ms after the scene change** (and after
  `restart_shell`; use ~7000 ms to be safe) before starting a profile; profile duration
  should be 7–8 s. Otherwise `summary.scenes` can contain the old scene or miss the new one.
  Never fabricate active numbers: shell idle scenes truthfully record ~1 fps; scene profiles
  may show idle FPS because devd is single-threaded and blocks concurrent input injection.
  Do not treat QEMU softpipe numbers as baselines.
- **Suite `shell-scenes` navigation (verify on device):** use virtual pad `attach` then
  `restart_shell` (settle 1500 ms) + `wait` ≥6500 ms for the `users` picker profile. `seq`
  `SOUTH` (hold 90 ms) signs in; `wait` ≥6500 ms for `home`. From Home with installed games
  (tile 1 = first recent game), `seq` `DPAD_LEFT`, `DPAD_LEFT`, `SOUTH` selects the Library
  tile (`tile` wrap: Store at 0, recent games, Library at count+1); wait ≥6500 ms, profile
  `library`; `EAST` returns Home; `DPAD_UP`, `DPAD_RIGHT` ×3, `SOUTH` opens Settings; wait
  ≥6500 ms, profile `settings`; `EAST` back; `destroy` input. If the device tile layout
  differs, verify the path on the Ally and adjust the suite sequence; no games are launched.
- **Suite/CLI scene assertions and evidence:** add optional `expect_scene` to the `profile`
  suite step (host-side check, no devd arg): if set and `summary.scenes` lacks that key,
  fail with `missing_scene:<scene>`. Include the downloaded report's `summary.scenes` in the
  profile benchmark entry (`"scenes": {...}` when present) so `--update-baseline` can preserve
  observed scene summaries under the baseline's optional top-level `"scenes": {<workload>:
  {...}}` map; compare still uses `workloads` metrics only. Keep `playos-dev profile`/`tune`
  JSON output (now enriched with `summary.scenes`/role `scene`) and `monitor`
  `scene=<name>` display; no new CLI/MCP args are required, so `TOOLS` schemas stay
  `additionalProperties:false` compatible (extend Python tests instead).
- **Monitor format:** `format_monitor_line(perf)` inserts `scene=<scene>` immediately after
  `fps=<fps>` when `perf.get("scene")` is a non-empty string; with no scene the line is
  byte-for-byte unchanged from S63. Add tests for both cases.
- **Baseline hygiene/CI:** keep baseline JSON sanitized (schema/target class/image/build info/
  workloads/scenes, no tokens/hostnames); `scan-artifacts.sh` must pass; update baselines
  explicitly; keep `baselines/ally-1080p.json` untouched and add a separate
  `baselines/ally-1080p-shell-scenes.json` evidence baseline. Python tests in both
  `test_helpers.py` and `test_farm.py`; devd tests in `src/playos-devd/tests/test_devd.c`.
- **Shell side:** derive scene from `current_screen` after S70 `shell_switch_screen()`; when
  `perf_on` is false do nothing (no clock read/allocation beyond existing perf path); do not
  touch pacing/idle polling; `PERF` writing remains direct stderr `write(2,...)`. Do not
  change rendering/navigation.
- **Devd/CLI build commands:** shell `cmake -B build -DBUILD_TESTS=ON && cmake --build build
  && ctest --test-dir build`; devd `cmake -B build -DBUILD_TESTS=ON && cmake --build build &&
  ctest --test-dir build` in `playos-refdistro/src/playos-devd`; Python `python3 -m unittest
  discover -s playos-tools/tools/playos-dev/tests` (or individual test modules);
  `scan-artifacts.sh` for baselines.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 73 — Per-Scene Shell Performance Attribution and Baselines.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-73.md and
performance-metrics.md, playos-shell/src/perf_stats.{c,h} + tests/test_perf_stats.c +
main.c PERF section, playos-refdistro/src/playos-devd/{devd.h,metrics.c,main.c} +
src/playos-devd/tests/test_devd.c, playos-tools/tools/playos-dev/playos_dev.py +
playos_dev_mcp.py + tests/test_helpers.py + tests/test_farm.py + suites/ + baselines/,
and playos-memorymap/MODULES/shell/issues.md (SHELL-12).

WORK ISOLATED: implement in playos-shell (PERF scene emission/reset), playos-spec (contract
+ sprint Result), playos-refdistro (devd metrics/profile/bench/perf), playos-tools (suite/
baseline/CLI monitor/tests), playos-memorymap (close-out docs). Close-out task S73-T5 is
coordinator-owned — do NOT do it.

DELIVERABLE: additive optional `scene` field on shell PERF records with exact scene mapping
and single-scene window reset on screen change; perf_stats format_scene + window_reset +
tests (V1–V3 unchanged); devd parser/validator, metrics summary scene, profile sample/
summary.scenes, bench/perf scene fields without breaking CSV/legacy; playos-dev suite
expect_scene/scenes metadata/baseline scenes + monitor scene display + tests; shell-scenes
suite and Ally evidence baseline; host/QEMU/Ally verification; existing consumers unchanged.

FIRST ACTIONS: git status/log; read files; update performance-metrics.md; extend shell
perf_stats/window/main + tests; extend devd structs/parser/profile/bench/perf + C tests;
extend CLI/suite/baseline/tests; add suite/baseline; build/ctest; deploy/verify on QEMU
(schema) and Ally (scene profiles); update docs/evidence.
```

---

## Decisions locked

1. **Contract extension (v1 additive):** shell `PERF` records gain optional
   `"scene":"<name>"` for the 12 screen identifiers (`users`, `home`, `library`, `settings`,
   `gallery`, `game_detail`, `network`, `system`, `recovery`, `installer`, `about`, `time`),
   matching `[A-Za-z0-9._-]{1,32}`. Unknown additive fields remain ignored; compositor/game
   records never emit `scene`; `v` stays `1`; formulas/golden vectors unchanged. Update
   `performance-metrics.md` §2 example/table, §3 shell scene-window rule, §6 methodology.
2. **Shell scene mapping and window rotation:** one `shell_perf_scene(enum playos_screen)`
   switch in `main.c` maps every enum value; unknown returns NULL. In the per-loop `perf_on`
   block, if the mapped scene differs from tracked `perf_scene`, call
   `perf_window_reset(&perf_win, now_ms)` and copy the name into `char perf_scene[33]` (empty
   for NULL) **before** `perf_window_add`/`perf_window_tick`. Reset clears samples, sets
   `window_start_ms=now_ms`, clears `last_ts`/`have_last`, `initialized=1`; no mixed-scene
   record, no <5 s record, first frame after reset creates no interval. Idle/suspended emit
   nothing; human FPS lines unchanged; only rendered frames add intervals.
3. **Formatter/API exact:** add `void perf_window_reset(perf_window_t*, long long now_ms)`;
   add `int perf_format_record_scene(char *buf, size_t bufsize, const char *origin,
   const char *role, const char *scene, long long ts_ms, long long window_ms,
   const perf_stats_t *st)`. Keep `perf_format_record(...)` as an unchanged wrapper calling
   with `scene=NULL`. Scene valid iff 1..32 chars `[A-Za-z0-9._-]`; NULL/empty/invalid →
   omit `"scene"` field entirely. Valid scene is emitted after `"role"` and before
   `"window_ms"`. Record ≤1024 bytes/newline, `PERF ` prefix. Golden V1–V3 unchanged; add
   tests for valid scene, NULL/empty, invalid/too-long, 1024 buffer, reset semantics.
4. **Devd:** add `char scene[33]` to `devd_metrics_t`, `int devd_scene_valid(const char*)`
   in devd.h/metrics.c; parser copies optional valid scene, ignores invalid/missing; legacy
   empty. `metrics_summary_json` adds `"scene"` when non-empty. `op_profile` tracks last
   observed shell metrics per scene during samples (bounded array) and adds sorted
   `summary.scenes` object (same summary shape, keys scene) when any observed; omit if none;
   `summary.shell` stays latest shell. `op_bench` adds optional `scene` when selected metrics
   has non-empty scene; `op_perf` adds optional top-level `scene` when shell metrics has one;
   CSV header/columns unchanged; existing fields/legacy fallbacks unchanged. Add `test_devd.c`
   cases (valid/invalid/missing/too-long scene parse, latest with scene, legacy empty,
   validator) and keep all devd tests green.
5. **Playos-dev/suite/monitor/baseline:** `format_monitor_line` appends ` scene=<name>`
   after `fps=...` only when perf has non-empty `scene` (otherwise unchanged). Profile/tune
   JSON output carries `summary.scenes`/role `scene` without changing CLI structure; MCP
   tools need no new args (`dev_profile`/`dev_perf`/`dev_bench` return the new fields
   automatically). Add optional `expect_scene` to profile suite steps (host check: fail
   `missing_scene:<name>` if absent); profile benchmark entries carry `"scenes"` when present;
   `make_baseline_from_report` copies per-workload scene summaries into an optional top-level
   `"scenes"` map without changing `workloads` metrics/compare. Add
   `suites/shell-scenes.json` with `attach`, `restart_shell`, settle waits ≥6500 ms, profiles
   for `users`/`home`/`library`/`settings`, `expect_scene` on each, and `destroy`; record a
   sanitized `baselines/ally-1080p-shell-scenes.json` on the Ally; leave `ally-1080p.json`
   untouched. Add/extend Python tests for monitor scene, profile step scenes/expect_scene,
   baseline scenes, suite schema.
6. **Scope boundary:** no changes to shell rendering/navigation, idle/pacing loop, platform
   API, compositor, init, runtime, raylib backend, production telemetering gating
   (`/etc/playos/devd.enable`), or existing baselines/CSV schema.

---

## Design

### PERF record example

```json
PERF {"v":1,"kind":"perf","ts_ms":123456,"origin":"shell","role":"shell","scene":"home","window_ms":5002,"frames":300,"fps_avg":60.00,"frame_ms":{"avg":16.67,"p50":16.60,"p95":17.10,"p99":18.90,"max":22.00},"lows":{"fps_1pct":54.20,"fps_0_1pct":41.00}}
```

### Shell scene derivation and window reset

```c
static const char *shell_perf_scene(enum playos_screen screen)
{
    switch (screen) {
    case SCREEN_USERS:       return "users";
    case SCREEN_HOME:        return "home";
    case SCREEN_LIBRARY:     return "library";
    case SCREEN_SETTINGS:    return "settings";
    case SCREEN_GALLERY:     return "gallery";
    case SCREEN_GAME_DETAIL: return "game_detail";
    case SCREEN_NETWORK:     return "network";
    case SCREEN_SYSTEM:      return "system";
    case SCREEN_RECOVERY:    return "recovery";
    case SCREEN_INSTALLER:   return "installer";
    case SCREEN_ABOUT:       return "about";
    case SCREEN_TIME:        return "time";
    default:                 return NULL;
    }
}

/* In the per-loop perf_on block before add/tick: */
const char *scene = shell_perf_scene(s->current_screen);
const char *new_name = scene ? scene : "";
if (strcmp(new_name, perf_scene) != 0) {
    perf_window_reset(&perf_win, now_ms);
    snprintf(perf_scene, sizeof(perf_scene), "%s", new_name);
}
if (rendered_frame)
    perf_window_add(&perf_win, now_ms);
if (perf_window_tick(&perf_win, now_ms, &perf_st, &perf_window_ms)) {
    int len = perf_format_record_scene(perf_line, sizeof(perf_line),
                                       "shell", "shell",
                                       perf_scene[0] ? perf_scene : NULL,
                                       now_ms, perf_window_ms, &perf_st);
    if (len > 0) write(STDERR_FILENO, perf_line, (size_t)len);
}
```

`perf_window_reset` clears `samples`/`n`, sets `window_start_ms=now_ms`,
`last_ts_ms=0`, `have_last=0`, `initialized=1`. Golden V1–V3 `perf_stats_compute` values and
`perf_format_record` output (no scene) stay unchanged.

### Devd report shape

- `devd_metrics_t.scene[33]`; `devd_scene_valid()` grammar matches shell. `metrics_summary_json`
  includes `"scene":"<name>"` only when non-empty.
- Each profile sample's `roles.shell` is `metrics_summary_json(latest[0])` (includes `scene`);
  other roles unchanged.
- Profile `summary` gains optional `"scenes": {"home": {...}, "library": {...}}` keyed by
  observed shell scene, sorted by scene name, each value the last observed metrics summary
  for that scene; omitted when no shell scene observed. `summary.shell` remains the latest
  shell sample; `summary.max_gpu_temp_c`/`cpu_percent` unchanged.
- CSV header remains exactly `t_ms,role,fps_avg,fps_1pct_low,frame_ms_p95,cpu_percent,
  gpu_busy,gpu_temp_c`; scene is JSON-only.
- `op_bench` result has optional `"scene"` when selected metrics has non-empty scene;
  `op_perf` result has optional top-level `"scene"` when shell metrics has one; omit when
  absent (no `null`), preserving existing consumers.

### Suite and baseline

`suites/shell-scenes.json` (virtual pad; wait ≥6500 ms after each scene entry so the new
scene's ≥5 s window is the latest log record; profiles are 8 s):

1. `attach`, `restart_shell` (settle 1500 ms), `wait` ≥6500 ms; profile 8 s label
   `shell-scene-users`, `target:"shell"`, `min_fps:0.5`, `expect_scene:"users"`.
2. `seq` `SOUTH` (hold 90 ms, settle 800 ms), `wait` ≥6500 ms; profile 8 s label
   `shell-scene-home`, `min_fps:0.5`, `expect_scene:"home"`.
3. `seq` `DPAD_LEFT`, `DPAD_LEFT`, `SOUTH` (hold 90 ms each, settle 800 ms), `wait` ≥6500 ms;
   profile 8 s label `shell-scene-library`, `min_fps:0.5`, `expect_scene:"library"`; `seq`
   `EAST` (settle 600 ms) to return Home.
4. `seq` `DPAD_UP`, `DPAD_RIGHT` ×3, `SOUTH`, `wait` ≥6500 ms; profile 8 s label
   `shell-scene-settings`, `min_fps:0.5`, `expect_scene:"settings"`; `seq` `EAST`; `destroy`.
   (Verify the Library/Settings navigation path on the Ally; adjust the pad sequence if the
   Home tile layout differs; no games are launched.)

Profile benchmark entries include `"scenes"` when `summary.scenes` is present; generated
baseline `baselines/ally-1080p-shell-scenes.json` keeps `workloads` metrics for compare and
adds optional top-level `"scenes": {workload: scene_summary_map}` for evidence. Keep it
sanitized (no tokens/hostnames) and run `scan-artifacts.sh`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | `performance-metrics.md` optional `scene` field/example/table, shell scene-window reset rule and methodology note; this sprint; Result at close-out |
| `playos-shell` | `perf_stats.c/.h` `perf_window_reset`/`perf_format_record_scene` + wrapper; `tests/test_perf_stats.c` scene/reset cases; `main.c` scene map, reset-on-change, scene format |
| `playos-refdistro` | devd `devd.h`/`metrics.c` scene field/validator/parser and `metrics_summary_json`; `main.c` profile per-scene samples/`summary.scenes`, `op_bench`/`op_perf` scene fields; `src/playos-devd/tests/test_devd.c`; rebuild/verify |
| `playos-tools` | `playos_dev.py` monitor scene line, suite `expect_scene`/benchmark `scenes`/baseline scenes helper; `tests/test_helpers.py`/`test_farm.py`; `suites/shell-scenes.json`; `baselines/ally-1080p-shell-scenes.json` evidence; MCP/tests compatibility |
| `playos-memorymap` | close-out: `MODULES/shell/{issues,architecture,index}.md` (SHELL-12 fixed, perf note), `RECIPES/13`/14 note, STATUS |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S73-T1 | Update `performance-metrics.md` with optional `scene` field/example/table, shell per-scene window reset rule and methodology note (v1/golden vectors unchanged) | `playos-spec` | done |
| S73-T2 | Extend shell `perf_stats` (`perf_window_reset`, `perf_format_record_scene`, wrapper), `main.c` scene map/reset/format, and `tests/test_perf_stats.c` (golden vectors + scene/reset edge cases) | `playos-shell` | done |
| S73-T3 | Extend devd `devd_metrics_t`/parser/validator, `metrics_summary_json` scene, `op_profile` samples/`summary.scenes`, `op_bench`/`op_perf` scene fields without changing CSV/legacy/consumers; add `test_devd.c` cases | `playos-refdistro` | done |
| S73-T4 | Extend `playos-dev` monitor scene output, profile suite `expect_scene`/benchmark `scenes`/baseline scenes, Python tests/MCP compatibility; add `suites/shell-scenes.json` and record Ally evidence baseline; verify QEMU schema | `playos-tools`, `playos-refdistro`, `playos-shell` | done |
| S73-T5 | Close-out: Result, pins, roadmap/SUMMARY status, memory-map pages, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `performance-metrics.md` documents optional `scene` (grammar, example, field table, shell
   per-scene window reset, methodology note); v1/golden vectors unchanged; existing PERF
   consumers remain compatible.
2. Shell `PERF` records on dev images include `scene` for every active screen mapping; a
   scene change starts a fresh ≥5000 ms window (no mixed-scene/short record, first frame
   after reset no interval); idle/suspended emit no intervals; `perf_format_record` wrapper
   remains unchanged; `test_perf_stats` covers present/omitted/invalid/too-long/reset with
   V1–V3 intact.
3. Devd parses/validates `scene` (invalid/missing/legacy tolerated; legacy/other roles
   unaffected); profile samples/summary expose `scene`/`summary.scenes` (last observed per
   scene, omitted when none); bench/perf expose optional `scene`; CSV header/columns and
   existing fields unchanged; `test_devd` green.
4. `playos-dev` monitor shows `scene=<name>` when present and output is unchanged otherwise;
   profile/tune results expose `summary.scenes`/role scene; suite supports `expect_scene`,
   records profile benchmark `scenes`, baseline generator preserves optional scene summaries;
   Python tests pass; `suites/shell-scenes.json` runs on Ally via virtual pad, produces a
   sanitized `baselines/ally-1080p-shell-scenes.json` with observed `users`/`home`/`library`/
   `settings` scenes; QEMU validates schema only.
5. All shell/devd/tools host tests pass; idle 1 fps/0% CPU, active ~60 fps and suspended 0%
   CPU on Ally unchanged; production gating unchanged; host build zero new warnings.
6. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped; memory-map pages updated.

---

## Test Strategy

- **Host shell:** `test_perf_stats` (V1–V3 unchanged; scene present/omitted/NULL/empty/
  invalid/too-long; record size newline; `perf_window_reset` discards partial intervals and
  requires ≥5000 ms/new-scene window; wrapper unchanged); clean `-Wall -Wextra` build.
- **Host devd:** `src/playos-devd` `cmake -B build -DBUILD_TESTS=ON && cmake --build build &&
  ctest --test-dir build`: parser valid/invalid/missing/too-long scene, legacy empty,
  `devd_scene_valid`, `devd_metrics_latest` preserves scene; existing cases green.
- **Host Python:** `playos_dev.py` helper tests (monitor scene/no-scene, profile step
  `expect_scene` pass/fail, benchmark `scenes`, baseline `scenes` preservation and old
  baseline compare unchanged, suite JSON schema) in `tests/test_helpers.py`/`test_farm.py`;
  `scan-artifacts.sh` on evidence baseline.
- **QEMU:** boot dev image, run profile/bench and parse report JSON to validate attachment of
  `scene`/`summary.scenes` schema without asserting softpipe FPS or creating a QEMU baseline.
- **On device (ROG Ally):** build/deploy dev shell + devd if changed, run
  `playos-dev test --suite shell-scenes --update-baseline baselines/ally-1080p-shell-scenes.json`
  (or equivalent), verify shell logs contain scene-tagged PERF lines for each scene and
  profile JSON has scene summaries; monitor shows scene; confirm idle/suspended behavior;
  restore physical controller and remove debug files.

---

## Risks

| Risk | Mitigation |
|---|---|
| Scene change inside a 5 s window blends data | Reset/drop partial window on scene change before add/tick; exact rule + tests |
| Breaking existing S62/S63 consumers/baselines | Additive optional field only; keep wrapper, CSV header, summary.shell, workloads metrics and legacy fallback |
| Stale latest PERF record from previous scene after navigation/restart | Suite waits ≥6500 ms after scene entry; document timing; `expect_scene` fails loudly if missing |
| Profile shows idle 1 fps / cannot inject concurrent input | Truthful idle scene metrics; document devd single-threaded blocking; do not fabricate active numbers; QEMU schema-only |
| Scene name drift when screens change | Single shell switch map + devd validator + documented 12-name grammar; tests/docs updated with new screens |
| Baseline/artifact leakage or comparing mixed scenes | Sanitized separate evidence baseline, `scan-artifacts.sh`, compare only workloads metrics; document scene comparability |
| Perf regression from bookkeeping | Static switch + strcmp only in `perf_on` path; no production clocks/allocs; profile after change |

---

## Result

**Closed:** 2026-12-19 on `playos-shell` `e5e8876` (includes scoped busy-hook and Settings
L1/R1 fixes found in final review), `playos-tools` `f185847`, `playos-refdistro` devd commit
in the same close-out, and the spec/memory-map close-out commits.

- **Shipped:** additive shell `PERF` `scene` field with single-scene window reset
  (`perf_window_reset`, `perf_format_record_scene`; wrapper unchanged), devd scene
  validator/parser/summary/bench/perf fields, playos-dev monitor `scene=`, suite
  `expect_scene`, profile benchmark/baseline scene metadata, `suites/shell-scenes.json`,
  and sanitized `baselines/ally-1080p-shell-scenes.json`. Contract updated in
  `performance-metrics.md`.
- **Evidence:** shell host ctest 16/16, devd `devd-util` 1/1, playos-dev Python 36 tests,
  spec check-sprints/mdbook clean; QEMU rebuilt rootfs + boot check passed; Ally
  `shell-scenes` suite passed all four scenes after the busy-hook fix (`users`, `home`,
  `library`, `settings` each 1 fps idle; baseline refreshed), monitor printed `scene=home`,
  offline baseline compare passed, idle shell restored to 0% CPU on the physical pad.
- **Parked:** QEMU live profile/bench-run schema check is covered by host devd parser tests
  rather than a guest profile; full device evidence for secure-Wi-Fi/OSK paths stays manual.
- **Spec impact:** performance contract v1 gained optional shell `scene` and the shell
  per-scene window rule; no ABI/API change.
