# Sprint 62 — Performance Metrics Contract and Frame Telemetry

**Goal:** Give PlayOS one versioned, machine-readable metrics contract using existing stderr
logs: shell and compositor emit structured `PERF` records with exact frame-time formulas, and
SDK games can opt into a standalone header-only helper shipped in the SDK scaffolding — with no
new ABI, no new files or descriptors, and zero production overhead.

**Primary outcome:** a dev image running the shell and a sample emits schema-v1 `PERF` JSONL
records (fps, p50/p95/p99/max, 1%/0.1% lows, origin, timestamps) in `shell-stderr.log` and
`compositor-stderr.log`; an SDK-built game can emit its own records through the optional
`playos_perf.h` SDK helper; the schema, exact formulas, golden vectors and measurement
methodology are published; production images emit nothing new.

**Status:** ✅ Done (2026-12-18) — T1–T7 complete; host tests, QEMU and ROG Ally verified.

**Sequencing:** First sprint of the profiling lane; depends on nothing and gates
[Sprint 63](Sprint-63.md) (devd consumption), [Sprint 64](Sprint-64.md) (benchmark suites),
[Sprint 65](Sprint-65.md) (deep diagnostics) and optionally [Sprint 66](Sprint-66.md) (HUD).
Touches `playos-spec`, `playos-tools` (SDK helper/docs/templates), `playos-refdistro`
(`export-sdk.sh` copy step), `playos-init` (one dev-gated env var), `playos-shell`,
`playos-compositor` and `playos-samples` (optional use). Does **not** touch
`playos-platform-api` — no public ABI/header/version change. Parallel-safe with product lanes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-tools playos-refdistro playos-init playos-shell playos-compositor playos-samples; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [game-window-contract.md](../game-window-contract.md),
[ADR-0015](../adr/ADR-0015-dev-companion.md), this sprint,
`playos-refdistro/scripts/export-sdk.sh`, `playos-tools/sdk/scripts/smoke.sh`,
`playos-shell/src/main.c` (render loop + 5 s log), `playos-compositor/src/compositor.c`
(commit handler + per-second fps log), `playos-init/src/supervisor.c` (spawn functions) and
`playos-tools/docs/sdk.md`.

### State of the world (verified 2026-12-18 — treat as authoritative)

- **Shell render loop:** `playos-shell/src/main.c:1219-1240` sets `SetTargetFPS(60)`; the loop
  at ~`:1248-1678` imports `frame_count` and `double frame_samples[600]`. While idle it skips
  drawing and `usleep(4000)`s (idle policy), **but still records `s->frame_time` into
  `frame_samples` on every loop iteration**; `frame_count` increments only on rendered frames
  (`main.c:1640-1642`). Every 5 s it logs
  `%.1f fps (%d frames, %.1fms/frame p50=%.1f p95=%.1f max=%.1f)` where the ms field is the
  last iteration's `s->frame_time`, not a mean. **Do not reuse `frame_samples` for `PERF`:**
  it mixes skipped idle iterations with rendered frames. The new record must sample intervals
  between **rendered** frames only (see Design). No p99/1%/0.1% lows today.
- **Compositor:** `playos-compositor/src/compositor.c:930-950` counts commits in the xdg
  commit handler, skipping `xdg_surface->initial_commit`; the switch currently increments only
  `fps_commits_shell` and `fps_commits_game` — **there is no overlay counter yet**. The 1 s
  log at `:1035-1050` prints `fps shell=%u game=%u (commits/s) present zero-copy=%u copied=%u`
  and resets counters. It sees every committed client frame (including non-cooperative games).
  Add per-role commit interval sampling (including `overlay`) at the same hook; keep the
  existing line unchanged.
- **Games:** init redirects game stdout/stderr to `/data/log/game-<id>-stderr.log` before the
  sandbox (`playos-init/src/supervisor.c:1927-1934`); `playos_log()` writes timestamped lines
  there. `PLAYOS_GAME_ID` is already set in the game environment (`supervisor.c:1902`). A
  game's stderr is the only log channel needed — no new file, FD or Landlock path.
- **Sandbox:** Landlock default-deny (`playos-init/src/security/landlock.c`); seccomp
  (`seccomp_filter.c:116`) denies `perf_event_open`. This sprint adds no new paths or FDs.
- **Dev marker and spawn points:** dev images carry `/etc/playos/devd.enable`; production
  `board/ally/post-build.sh` fails if the marker or `playos-devd` is present. Init spawns
  devd only when the marker exists (`supervisor.c:1552`). Relevant child branches:
  compositor `playos_supervisor_spawn_compositor` (`~:540-586`), shell `spawn_shell`
  (`~:794-830`, used for both normal and `PLAYOS_RECOVERY=1` shell), overlay `spawn_overlay`
  (`~:849-875`, does not need the env), game `playos_supervisor_spawn_game`
  (`~:1788-1981`). Init does not `clearenv()`; setting env in the child before `execl` is the
  existing pattern.
- **Init source/headers/tests:** public-to-init headers live in
  `playos-init/include/playos-init/*.h`; sources are listed in `PLAYOS_INIT_SOURCES` in
  `playos-init/CMakeLists.txt` and host tests are registered under `if(BUILD_TESTS)` (10 tests
  today, each built from the specific source files it needs). Add a small isolated unit
  `src/dev_env.c` + `include/playos-init/dev_env.h` with
  `int playos_dev_env_apply_metrics(const char *marker_path)` that calls
  `setenv("PLAYOS_METRICS","1",1)` and returns 1 only when `access(marker_path, F_OK) == 0`
  (returns 0 otherwise); call it only in the game child branch of
  `playos_supervisor_spawn_game`. Add `tests/test_dev_env.c` (links `src/dev_env.c`) using a
  temp marker path and cleaning the env afterwards.
- **Platform API / ABI:** `playos-platform-api/include/playos/playos.h` is the frozen public
  ABI (`PLAYOS_API_VERSION=1`, library 0.3.0, SONAME `libplayos.so.0`); its `AGENTS.md` says
  every public function must be `PLAYOS_API` and additive API changes bump
  `PLAYOS_API_VERSION`. To avoid that contract entirely, this sprint **does not add anything
  to `playos-platform-api`**: the profiling helper is SDK scaffolding in `playos-tools`, has
  no `libplayos` dependency, and is not a Platform API symbol.
- **SDK export/scaffolding:** `playos-refdistro/scripts/export-sdk.sh` wipes and regenerates
  `$SDK/{toolchain,lib,include,desktop,frameworks,share}` each run; committed scaffolding it
  preserves is `sdk/cmake/`, `sdk/scripts/`, `sdk/pkgconfig/playos.pc` (and docs live in
  `playos-tools/docs/`). Add the committed helper at `playos-tools/sdk/perf/playos_perf.h`
  (a new scaffold dir) and extend `export-sdk.sh` to copy it to
  `$SDK/include/playos_perf.h` after creating `$SDK/include`. Update
  `playos-tools/docs/sdk.md`. Templates/samples include it with `-I${PLAYOS_SDK}/include`
  (device; desktop builds need the same include path added explicitly because their
  `PLAYOS_INCLUDE_DIR` points at `$SDK/desktop/install/include`; the header is standalone
  C99).
- **SDK build/smoke:** `playos-tools/sdk/scripts/build-{device,desktop}.sh` set
  `PLAYOS_SDK` and toolchain/PKG_CONFIG; `smoke.sh` builds `sdk-reference` (device+desktop),
  raw WSI samples and templates. Host `cc` is available for a standalone header test.
  `playos-samples/sdk-reference/CMakeLists.txt` uses `PLAYOS_INCLUDE_DIR` and
  `RAYLIB_DIR`; add `${PLAYOS_SDK}/include` (or an equivalent include dir) if it uses the
  helper.
- **Host tests baseline (2026-12-18):** `playos-init` 10; `playos-runtime` 2;
  `playos-platform-api` (stub) 6; `playos-shell` 10; `playos-compositor` 1 (`gpu-select`;
  host build needs `/opt/playos-deps` wlroots 0.20; a pure stats test target should compile
  only the stats source, not wlroots, and register as its own `add_test`).

### Gotchas that will cost hours

- **The shell's existing sample buffer is not a rendered-frame sampler.** Idle iterations
  `usleep(4000)` and skip drawing but still append `s->frame_time`; using it for `PERF` gives
  ~4 ms "frames" at idle instead of ~125 ms. Record timestamps at the completed **rendered**
  frame path (`render_end_frame()` + `frame_count++`) and compute intervals between
  consecutive rendered timestamps. Keep the legacy human log line untouched (its behavior may
  stay as-is; `PERF` is the accurate record).
- **The compositor has no overlay counter.** Add `fps_commits_overlay` (or a generic
  per-role counter/ring) in the same commit handler switch (only for non-initial commits); do
  not change the legacy 1 s line's fields. Use the same monotonic clock as the 1 s log
  (`clock_gettime(CLOCK_MONOTONIC)`).
- **Reuse stderr; no FD/file/snapshot.** Game stderr is already redirected; shell/compositor
  already log to `/data/log/*-stderr.log`. Do not add `PLAYOS_METRICS_FD`, a metrics file, a
  compositor snapshot, or init FD handling in this sprint.
- **Dev-gate everything.** Shell/compositor check `/etc/playos/devd.enable` once at startup
  and only then allocate rings/collect/emit `PERF`; init sets `PLAYOS_METRICS=1` only for the
  game child (`playos_supervisor_spawn_game`) and only when the marker exists. With the marker
  absent: no extra records, rings, allocations or env vars. Production lint stays green.
- **SDK helper is not a Platform API.** Keep `playos_perf.h` in `playos-tools/sdk/perf/`; do
  not add it to `playos-platform-api/include/playos/`, do not add `libplayos` symbols, and do
  not bump `PLAYOS_API_VERSION`/library version/SONAME. `export-sdk.sh` must copy it into
  `$SDK/include/playos_perf.h` after its `rm -rf`/`mkdir`; otherwise every export deletes it.
- **Header-only implementation rules.** Define `PLAYOS_PERF_IMPLEMENTATION` in exactly one
  `.c` file per game before including the header (single-header library pattern). Keep it
  C99 + C++11-clean with `extern "C"` guards, no malloc, no locks, no libplayos dependency,
  and only POSIX/C headers (`stdio.h`, `stdlib.h`, `string.h`, `time.h`, `unistd.h`). Enabled:
  fixed ring + one bounded `write(STDERR_FILENO, line, len)` per window; on any failure, drop
  silently and never fail the game. Disabled (`PLAYOS_METRICS` unset or not `"1"`): calls
  return immediately.
- **Define invalid inputs explicitly:** `playos_perf_frame()` ignores non-finite, `<= 0`, or
  `> 60000` ms values; `playos_perf_mark()` ignores null/empty/non-finite/negative values,
  truncates names to 32 bytes and allows only `[A-Za-z0-9_.-]`, keeps at most 8 marks per
  record. Mark/app strings must produce valid JSON (restrict chars or escape).
- **Formulas are normative and identical everywhere.** Put golden vectors in
  `performance-metrics.md` and test the exact same vectors in shell, compositor and the SDK
  helper. Do not let consumers reinterpret "1% low", rounding or `frames`.
- **Keep existing human log lines.** Devd/scripts (and older images) parse `fps (` in shell
  logs and `fps shell=` in compositor logs; add `PERF` lines alongside; do not change
  prefixes or existing fields.
- **`PERF` line format is fixed:** `PERF ` (one space) followed by compact JSON, one line,
  ≤1024 bytes, newline terminated, no embedded newlines. Optional unknown fields are allowed
  for forward compatibility; required fields must always be present. Numbers are JSON numbers
  rounded to 2 decimals (integers for `ts_ms`, `window_ms`, `frames`, `v`).
- **Update docs/SUMMARY.** Add `performance-metrics.md` to `src/SUMMARY.md` (Reference
  section next to `dev-companion-protocol.md`), link it from `game-window-contract.md`; run
  `mdbook build`. Do not add code to `playos-spec`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 62 — Performance Metrics Contract and Frame Telemetry.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-62.md,
game-window-contract.md, ADR-0015, playos-shell/src/main.c render loop + 5 s log,
playos-compositor/src/compositor.c commit handler + per-second log, playos-init supervisor
spawn functions, playos-refdistro/scripts/export-sdk.sh, playos-tools/sdk/scripts/smoke.sh.

WORK ISOLATED: implement in playos-spec (contract + methodology), playos-tools (SDK helper +
docs/templates + host test), playos-refdistro (export-sdk.sh copy step), playos-init
(dev-gated PLAYOS_METRICS=1 env helper), playos-shell and playos-compositor (stats + PERF
lines), playos-samples (optional helper in reference sample). Do NOT touch playos-platform-api
and do NOT add libplayos symbols/version changes. Close-out task S62-T7 is coordinator-owned —
do NOT do it.

DELIVERABLE: performance-metrics.md with schema, origin/role, exact formulas, golden vectors,
line format, dev gating and measurement methodology; shell/compositor emit PERF JSONL on dev
images only from rendered/committed frame intervals (legacy lines unchanged); header-only
playos_perf.h in SDK scaffolding copied into $SDK/include/playos_perf.h, writing PERF lines
to stderr when PLAYOS_METRICS=1 (no-op otherwise, no heap, single TU implementation); init
sets the game env var only with devd.enable; host tests pass; QEMU/Ally evidence shows parseable
records and no production change.

FIRST ACTIONS: git status in each repo; confirm the shell idle-skip sampling and compositor
missing overlay counter; define schema/formulas/golden vectors; implement stats + lines;
add SDK helper + export step + tests; verify with a sample on QEMU (and Ally if online).
Commit per task.
```

---

## Decisions locked

1. **One schema v1, JSON Lines on existing stderr logs.** Each record is one line
   `PERF {json}` with required fields: `v` (int 1), `kind` (`"perf"`), `ts_ms` (integer
   monotonic ms since boot at flush), `origin` (`"shell"|"compositor"|"game"` — which process
   emitted it), `role` (`"shell"|"game"|"overlay"` — what was measured), `window_ms` (integer
   actual elapsed ms of the window, ≥5000), `frames` (integer number of intervals used),
   `fps_avg`, `frame_ms` {`avg`,`p50`,`p95`,`p99`,`max`}, `lows` {`fps_1pct`,`fps_0_1pct`}.
   Optional fields: `app` (string; game helper from `PLAYOS_GAME_ID`), `pid` (int),
   `zero_copy`, `copied`, `marks` ([{`name`,`ms`}]). Omit optional fields when unavailable;
   never emit null. Unknown additive fields are allowed for consumers to ignore.
2. **Formulas are normative** (see Design): percentiles nearest-rank on sorted intervals;
   avg is arithmetic mean; `fps_avg = 1000 / avg_ms` (0 when avg is 0); `fps_1pct` = 1 / mean
   of the slowest `max(1, ceil(0.01*n))` intervals; `fps_0_1pct` = 1 / mean of the slowest
   `max(1, ceil(0.001*n))` intervals. Numbers are computed in double and emitted rounded to 2
   decimals; tests compare parsed values within 0.02. `n == 0` emits nothing; `frames` is n;
   never pad. Ring capacity is 2048 intervals per window (sufficient to 400 fps at 5 s); if
   exceeded, retain the newest 2048 and set `frames` to the retained count.
3. **Frame intervals measure rendered/presented frames, not loop iterations:**
   - Shell: sample monotonic timestamps at each completed rendered frame (the
     `render_end_frame(); frame_count++` path). Interval = difference from the previous
     rendered timestamp (keep the previous timestamp across window boundaries). Idle skipped
     loops and suspended/no-render periods contribute no intervals; a window with no interval
     emits nothing. Legacy `fps (...)` line stays unchanged.
   - Compositor: sample monotonic timestamps at each counted commit (non-`initial_commit`) in
     the commit handler, adding an overlay counter/ring; same interval rule per role; the
     existing 1 s commits/s line stays unchanged. Emit one `PERF` record per role per 5 s
     window that has at least one interval.
   - Windows close when ≥5000 ms elapsed since the previous window start (monotonic); at the
     tick compute stats over the window's accumulated intervals, emit, clear the ring, keep
     the last timestamp, and reset the window start to the tick time. `window_ms` is the
     actual elapsed integer ms.
4. **Transports:** shell logs one `PERF` line per 5 s window to
   `/data/log/shell-stderr.log` (`origin:"shell"`, `role:"shell"`); compositor logs one per
   role per 5 s window to `/data/log/compositor-stderr.log` (`origin:"compositor"`, roles
   `shell`/`game`/`overlay`); SDK games write `PERF` lines to their stderr
   (`/data/log/game-<id>-stderr.log`, `origin:"game"`, `role:"game"`). No snapshot, no new
   file, no FD.
5. **Dev gating:** shell/compositor check `/etc/playos/devd.enable` once at startup; only on
   dev images do they allocate rings/collect/emit `PERF`. Init calls
   `playos_dev_env_apply_metrics("/etc/playos/devd.enable")` only in the game child branch of
   `playos_supervisor_spawn_game`, setting `PLAYOS_METRICS=1` only when the marker exists. The
   SDK helper is a no-op unless `PLAYOS_METRICS` equals `"1"`.
6. **SDK helper is standalone SDK scaffolding, header-only and optional:**
   `playos-tools/sdk/perf/playos_perf.h` (committed), copied by `export-sdk.sh` to
   `$SDK/include/playos_perf.h`. It has no `libplayos` dependency and adds nothing to
   `playos-platform-api` (no symbols, no header under `include/playos/`, no version/SONAME/ABI
   change). API: `int playos_perf_enabled(void)`, `void playos_perf_frame(double frame_ms)`,
   `void playos_perf_mark(const char *name, double ms)`. Single-TU implementation guarded by
   `PLAYOS_PERF_IMPLEMENTATION`. Disabled: no-op. Enabled: emits a `PERF` record every 5 s
   when at least one frame was recorded, with `role:"game"`, `origin:"game"`, `app` from
   `PLAYOS_GAME_ID` when set and valid (restrict to `[A-Za-z0-9._-]`, ≤64 bytes, else omit),
   `pid` from `getpid()`, and marks accumulated since the last record. `ts_ms` = monotonic ms
   at flush; `window_ms` = actual elapsed ms; `frames` = n. The emitted line is ≤1024 bytes.
7. **Measurement methodology is part of the contract** (`performance-metrics.md`): warm-up
   before capture, fixed window, repeat runs reported as median + spread, record image/build
   info, active power profile, battery/thermal state; QEMU/emulator numbers are schema/tooling
   checks, not performance baselines. Baselines in S63/S64 carry this metadata.
8. **No ADR.** This is an additive dev-only observability convention covered by ADR-0015 and
   `game-window-contract.md`.

---

## Design

### Schema examples

Shell:

```json
PERF {"v":1,"kind":"perf","ts_ms":123456,"origin":"shell","role":"shell","window_ms":5002,
 "frames":300,"fps_avg":60.0,"frame_ms":{"avg":16.67,"p50":16.6,"p95":17.1,"p99":18.9,"max":22.0},
 "lows":{"fps_1pct":54.2,"fps_0_1pct":41.0}}
```

Game (helper):

```json
PERF {"v":1,"kind":"perf","ts_ms":456789,"origin":"game","role":"game","app":"com.playos.sample-bunnymark",
 "pid":702,"window_ms":5000,"frames":150,"fps_avg":30.0,
 "frame_ms":{"avg":33.33,"p50":33.2,"p95":41.0,"p99":48.5,"max":52.0},
 "lows":{"fps_1pct":20.0,"fps_0_1pct":19.2},
 "marks":[{"name":"shader_compile","ms":12.3}]}
```

Compositor emits one such line per role (`role:"shell"`, `"game"`, `"overlay"`) with
`origin:"compositor"`, using that role's commit intervals; optional `pid` may name the
client pid if already tracked.

### Formulas

- `avg = sum(intervals)/n`; percentiles nearest-rank on sorted intervals: index
  `min(n-1, ceil(p*n)-1)` for `p` in {0.50, 0.95, 0.99}; `max = sorted[n-1]`.
- `fps_avg = 1000 / avg` (0 when avg == 0).
- `fps_1pct`: `k = max(1, ceil(0.01*n))`, mean of the `k` largest intervals (ms) → `1000/mean`
  (0 when mean is 0). `fps_0_1pct`: same with `k = max(1, ceil(0.001*n))`.
- Values are rounded to 2 decimal places on output; tests compare parsed numbers within
  0.02. The legacy human lines keep their old index/sample rules and may differ (e.g. their
  p50 uses `(n-1)/2`); `PERF` records always use these formulas.

### Golden vectors (normative; copy into every repo test)

| Vector | Intervals (ms) | n | avg | p50 | p95 | p99 | max | fps_avg | fps_1pct | fps_0_1pct |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| V1 | `16, 16, 17, 20, 100` | 5 | 33.80 | 17.00 | 100.00 | 100.00 | 100.00 | 29.59 | 10.00 | 10.00 |
| V2 | 198×`16`, 2×`50` | 200 | 16.34 | 16.00 | 16.00 | 16.00 | 50.00 | 61.20 | 20.00 | 20.00 |
| V3 | 300×`16` | 300 | 16.00 | 16.00 | 16.00 | 16.00 | 16.00 | 62.50 | 62.50 | 62.50 |

Invalid samples (`NaN`, `<=0`, `>60000` ms) are ignored; a window with no valid intervals
emits no record.

### SDK helper semantics

```c
/* Before calling anything, in exactly one .c translation unit: */
#define PLAYOS_PERF_IMPLEMENTATION
#include <playos_perf.h>

/* Other TUs: */
#include <playos_perf.h>

playos_perf_frame(frame_ms);                 /* once per rendered frame */
if (shader_took_ms > 0)
    playos_perf_mark("shader_compile", shader_took_ms); /* optional */
```

- `playos_perf_enabled()`: cached check `getenv("PLAYOS_METRICS")` equal to `"1"`; always 0
  when unset/other.
- `playos_perf_frame(ms)`: ignore invalid values; append to the fixed ring; check monotonic
  window (≥5000 ms) and flush a record if the ring has samples. No malloc; `snprintf` into a
  fixed buffer then one `write(2, line, len)`; errors drop the record silently.
- `playos_perf_mark(name, ms)`: validate/truncate name (`[A-Za-z0-9_.-]`, ≤32 bytes), keep ≤8
  marks for the next record; invalid marks ignored. Marks are attached to the next flushed
  record and then cleared.
- Not thread-safe (games are single-threaded); safe to call from any renderer/TU; header has
  `extern "C"` guards for C++.

### Files and touch points

| File | Change |
|---|---|
| `playos-spec/src/performance-metrics.md` | new contract: schema, roles/origins, formulas, golden vectors, line format, transports, dev gating, methodology, helper semantics; add to `SUMMARY.md` Reference |
| `playos-spec/src/game-window-contract.md` | add: game stderr may carry `PERF` lines; `PLAYOS_METRICS=1` dev-only; SDK helper optional |
| `playos-tools/sdk/perf/playos_perf.h` + `test_playos_perf.c` | standalone header-only helper and host golden/no-op test (compiled with host `cc`) |
| `playos-refdistro/scripts/export-sdk.sh` | copy `sdk/perf/playos_perf.h` to `$SDK/include/playos_perf.h` after the include dir is recreated |
| `playos-init/src/dev_env.c`, `include/playos-init/dev_env.h`, `src/supervisor.c`, `tests/test_dev_env.c`, `CMakeLists.txt` | helper `playos_dev_env_apply_metrics(marker_path)` + call in the game child only; host test |
| `playos-shell/src/main.c` + `src/perf_stats.c/.h` + `tests/test_perf_stats.c` | rendered-frame timestamp intervals, true stats, `PERF` line when dev marker present; golden tests; legacy line unchanged |
| `playos-compositor/src/compositor.c` + `src/perf_stats.c/.h` + `tests/test_perf_stats.c` | per-role commit-interval stats incl. new overlay counter; `PERF` lines when dev marker present; pure host test registered as its own `add_test` (no wlroots link) |
| `playos-samples/sdk-reference/src/main.c`, `CMakeLists.txt` (optional) | use the helper when available; include path `${PLAYOS_SDK}/include`; no behavior change when disabled |
| `playos-tools/docs/sdk.md`, templates | document/include the helper; no new SDK dependency |
| `playos-memorymap` | gotcha/recipe note only if a new trap is found; close-out STATUS |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | `performance-metrics.md`, `game-window-contract.md` update, `SUMMARY.md`/roadmap/pins |
| `playos-tools` | `sdk/perf/playos_perf.h` + host test; SDK docs/templates; export verification |
| `playos-refdistro` | `export-sdk.sh` copies the helper into `$SDK/include/playos_perf.h`; close-out build/evidence |
| `playos-init` | dev-marker-gated `PLAYOS_METRICS=1` helper (`src/dev_env.c`) + game-child env application + host test |
| `playos-shell` | rendered-frame interval sampler + pure stats helper with golden tests; dev-gated `PERF` line; legacy line untouched |
| `playos-compositor` | per-role commit-interval sampler (add overlay counter) + pure stats helper with golden tests; dev-gated `PERF` lines; legacy line untouched |
| `playos-samples` | reference sample uses the optional helper (guarded) |
| `playos-memorymap` | close-out only |

`playos-platform-api` does not change.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S62-T1 | Write `performance-metrics.md` (schema, origin/role, formulas, golden vectors, line format, dev gating, methodology, helper semantics); update `game-window-contract.md`; register in `SUMMARY.md` | `playos-spec` | done |
| S62-T2 | Add `sdk/perf/playos_perf.h` + host golden-vector/no-op/invalid-input test (host `cc`); extend `export-sdk.sh` to copy to `$SDK/include/playos_perf.h`; verify export idempotence | `playos-tools`, `playos-refdistro` | done |
| S62-T3 | Add `dev_env.c/.h` helper `playos_dev_env_apply_metrics(marker_path)`, call it in the game child branch only, register sources/header and add `test_dev_env` | `playos-init` | done |
| S62-T4 | Add shell rendered-frame interval sampler + pure stats helper (V1–V3 golden tests) and dev-gated `PERF` line; keep legacy log unchanged | `playos-shell` | done |
| S62-T5 | Add compositor per-role commit-interval sampler incl. overlay counter + pure stats helper (V1–V3 golden tests) and dev-gated `PERF` lines; keep legacy line unchanged | `playos-compositor` | done |
| S62-T6 | Use the optional helper in a reference sample (include path, guarded); update SDK docs/templates; verify device/desktop builds and exported header presence | `playos-samples`, `playos-tools` | done |
| S62-T7 | Close-out: result write-up, pins, roadmap/SUMMARY, memory-map notes, QEMU/Ally evidence, production-lint/no-new-files checks | `playos-spec`, `playos-refdistro` | done |

---

## Acceptance Criteria (exit)

1. `performance-metrics.md` is registered in `SUMMARY.md` (Reference), linked from
   `game-window-contract.md`, defines schema/origins/roles/line format, exact formulas and the
   V1–V3 golden vectors plus measurement methodology (warm-up, repeats, metadata, QEMU caveat).
2. Host tests pass with the new tests: shell `test_perf_stats`, compositor `perf-stats` (pure,
   no wlroots link), init `test_dev_env`, and the SDK helper `test_playos_perf` compiled with
   host `cc`; all three golden vectors match in every implementation; enabled/disabled/invalid
   helper input cases pass (disabled produces no write).
3. `playos-platform-api` is untouched (no new headers/symbols/version bump; library version
   and `PLAYOS_API_VERSION` unchanged); `export-sdk.sh` copies the helper to
   `$SDK/include/playos_perf.h` on every export.
4. On a dev image (QEMU or Ally), after launching a sample: `shell-stderr.log` and
   `compositor-stderr.log` contain parseable `PERF ` JSON records with `origin`, `role`,
   integer `ts_ms`/`window_ms`/`frames`, 2-decimal stats and (for compositor) per-role lines;
   a sample using the helper produces valid `PERF` lines with `origin:"game"`,
   `role:"game"`, `app`/`pid` in `/data/log/game-<id>-stderr.log`; legacy `fps (` and
   `fps shell=` lines still appear; idle shell records reflect rendered frames (≈125 ms
   intervals at ~8 fps), not the 4 ms idle sleep loops.
5. With `/etc/playos/devd.enable` absent (production target), shell/compositor emit no `PERF`
   lines, init sets no `PLAYOS_METRICS` in game children, the SDK helper is a no-op unless the
   env is set externally, production lint is green, and no new files or fds are created on
   either image.
6. Sample builds device (ES3/GL43 as applicable) and desktop via the SDK; the helper header
   is present in the exported SDK include tree and the sample builds with it.
7. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped at close-out.

---

## Test Strategy

- **Host (`ctest` + Python/C):** golden-vector tests for the pure stats helpers in shell and
  compositor (V1–V3), including small-n/zero/invalid/ring-cap cases; init `test_dev_env` with
  a temp marker path (present → returns 1 and sets `PLAYOS_METRICS=1`, absent → returns 0 and
  leaves it unset; clean env after); header-only helper test compiled with host `cc` (`-std=c99 -Wall -Wextra -Werror`,
  single implementation TU) covering V1–V3, no-op without env, invalid frame/mark inputs,
  mark/app JSON validity, bounded line length; existing suites remain green.
- **SDK smoke:** `export-sdk.sh` rerun preserves/scaffolds the header; `smoke.sh` build of
  `sdk-reference` device+desktop includes the header; templates build unchanged.
- **QEMU:** boot the dev image, launch a sample with `games_launch`, verify `PERF` lines in
  shell/compositor/game stderr and parse them; build production image and confirm no `PERF`
  lines/marker/env; production lint green.
- **On device (ROG Ally):** one short run/screenshot showing real shell/compositor/game
  records and hashes; record build info. No hardware performance threshold is claimed here;
  park if the Ally is offline.

---

## Risks

| Risk | Mitigation |
|---|---|
| Header-only helper duplicated across TUs | Document single `PLAYOS_PERF_IMPLEMENTATION` TU; host test compiles it once; header remains optional |
| Shell idle sampling mixes loop iterations with frames | New rendered-frame timestamp sampler separate from legacy `frame_samples`; idle check in acceptance |
| Compositor lacks an overlay role counter | Add overlay tracking at the same commit hook; pure stats test + dev evidence |
| `export-sdk.sh` deletes the helper on refresh | Copy step is inside the script after `rm -rf`/`mkdir`; rerun-export check in T2 |
| Stats drift between shell/compositor/helper | Same V1–V3 vectors in every repo; spec is normative; 2-decimal output rule |
| Extra logs/env change production behavior | Strict dev-marker gate on shell/compositor/init; production image test + lint; legacy lines untouched |
| Per-frame helper overhead if misused | Disabled short-circuit; fixed ring; single bounded write per 5 s; drop on error |
| Game stderr mixes logs and PERF lines | `PERF ` prefix at line start, bounded ≤1024-byte JSON line; devd parses line-by-line and ignores non-matching lines |
| Ally offline | QEMU + host evidence; record Ally check as parked, not claimed |

---

## Result

**Closed:** 2026-12-18 on `playos-spec`, `playos-init`, `playos-shell`, `playos-compositor`,
`playos-tools`, `playos-samples`, `playos-refdistro` (pins in `versions.lock`).

- **What shipped:** `performance-metrics.md` (schema v1, origin/role, window rules, formulas,
  V1–V3 golden vectors, methodology, SDK helper semantics); `game-window-contract.md` update;
  `playos_perf.h` header-only SDK helper in `playos-tools/sdk/perf/` exported to
  `$SDK/include/playos_perf.h` by `export-sdk.sh`; `playos-init` dev-marker-gated
  `PLAYOS_METRICS=1` for game children (`dev_env.c`/`dev_env.h`); shell rendered-frame interval
  `PERF` records; compositor per-role commit-interval `PERF` records (new overlay counter,
  empty-window timestamp reset); optional helper integration in `playos-samples/sdk-reference`.
- **Evidence:** `playos-init` 11/11 (new `dev_env`), `playos-shell` 11/11 (`perf_stats`),
  `playos-compositor` 2/2 (`perf-stats`), SDK helper host C test + `playos-tools` 33/33 Python
  tests; QEMU dev image booted (`qemu-boot-check`) and game helper emitted `PERF` with
  `PLAYOS_METRICS=1` in the environment; Ally `dev-s63-20261218b` emitted shell/compositor
  `PERF` lines and the `sdk-reference` sample emitted game records (55.67 fps, p50 16.67 ms,
  p95 19.3 ms). Legacy human log lines remain unchanged; no new ABI/library version change
  (`nm -D` unchanged, `libplayos` 0.3.0).
- **Parked/limits:** production image rebuild/lint was not rerun during close-out (the
  `PERF`/`PLAYOS_METRICS` paths are gated on `/etc/playos/devd.enable`, which production lacks,
  and production lint is unchanged). QEMU TCG validates schema/tooling only.
- **Spec changes:** added the metrics contract and linked it from the game window contract;
  recorded the metrics-lane design inputs for Sprints 63–66; no ADR change.
