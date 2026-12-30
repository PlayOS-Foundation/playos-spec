# Performance Metrics Contract (v1)

> **scope** structured frame-time telemetry on existing PlayOS stderr logs (shell, compositor,
> SDK games) ·
> **status** normative (Sprint 62; implemented 2026-12-18) ·
> **source of truth** this page for the `PERF` schema, formulas and SDK helper semantics;
> [ADR-0015](adr/ADR-0015-dev-companion.md) for the dev-only boundary;
> [game-window-contract.md](game-window-contract.md) for the game launch contract

This contract defines one machine-readable performance record so devd (`playos-dev`), the
shell, the compositor and SDK games agree on "FPS", percentiles and low-FPS values. It is
**dev-image telemetry**: production images emit no `PERF` lines and set no
`PLAYOS_METRICS` environment variable.

---

## 1. Transport and gating

| Source | Emits to | How gated |
|---|---|---|
| Shell | `/data/log/shell-stderr.log` | `/etc/playos/devd.enable` checked once at startup |
| Compositor | `/data/log/compositor-stderr.log` | `/etc/playos/devd.enable` checked once at startup |
| SDK game helper | `/data/log/game-<game-id>-stderr.log` (stderr) | `PLAYOS_METRICS=1` in the game env |

- Every record is one line: `PERF ` (one space) followed by a compact JSON object, newline
  terminated, ≤1024 bytes, no embedded newlines.
- `playos-init` applies `PLAYOS_METRICS=1` only in the game child environment and only when
  `/etc/playos/devd.enable` exists; when the marker is absent it unsets the variable.
- Existing human log lines (`fps (...)` in the shell, `fps shell=...` in the compositor) are
  unchanged and remain parseable by older tooling.
- No new files, file descriptors, sockets or Landlock paths are introduced.

`PERF` lines are written directly to stderr with `write(2, ...)` at line start; do not prepend
`PLAYOS_LOG`/timestamp prefixes (consumers match `PERF ` at the beginning of a line).

---

## 2. Record schema (v1)

```json
PERF {"v":1,"kind":"perf","ts_ms":123456,"origin":"shell","role":"shell","scene":"home","window_ms":5002,"frames":300,"fps_avg":60.00,"frame_ms":{"avg":16.67,"p50":16.60,"p95":17.10,"p99":18.90,"max":22.00},"lows":{"fps_1pct":54.20,"fps_0_1pct":41.00}}
```

| Field | Type | Required | Meaning |
|---|---|---|---|
| `v` | int | yes | Envelope version; always `1` |
| `kind` | string | yes | Always `"perf"` |
| `ts_ms` | int | yes | Integer `CLOCK_MONOTONIC` milliseconds since boot at flush |
| `origin` | string | yes | Emitter: `"shell"`, `"compositor"` or `"game"` |
| `role` | string | yes | Measured role: `"shell"`, `"game"` or `"overlay"` |
| `scene` | string | optional | Shell only: active shell scene identifier (`[A-Za-z0-9._-]{1,32}`, e.g. `home`, `library`, `settings`); omitted when unavailable/invalid; other emitters never emit it |
| `window_ms` | int | yes | Actual elapsed milliseconds of the measurement window (≥5000) |
| `frames` | int | yes | Number of frame intervals used in the statistics (`n`) |
| `fps_avg` | number | yes | `1000 / frame_ms.avg` (0 when avg is 0) |
| `frame_ms` | object | yes | `avg`, `p50`, `p95`, `p99`, `max` in milliseconds |
| `lows` | object | yes | `fps_1pct`, `fps_0_1pct` in frames per second |
| `app` | string | optional | Game helper: `PLAYOS_GAME_ID` when valid (`[A-Za-z0-9._-]`, ≤64 bytes) |
| `pid` | int | optional | Process id (the game helper always includes it) |
| `zero_copy` / `copied` | int | optional | Compositor counters when available |
| `marks` | array | optional | Game helper: `[{"name":"shader_compile","ms":12.30}, …]` |

Rules:

- Numbers are JSON numbers rounded to **2 decimal places**; `ts_ms`, `window_ms`, `frames`, `v`,
  `pid` and counters are integers.
- Omit optional fields when unavailable; never emit `null`.
- Unknown additive fields are allowed; consumers must ignore them.
- `scene` is an additive shell-only field (Sprint 73): exactly one scene per emitted window.
  A scene name outside `[A-Za-z0-9._-]` or longer than 32 bytes is omitted rather than
  escaped/truncated; compositor and SDK game records never include it.
- `origin` identifies the emitter, `role` the measured surface. The shell emits
  `origin:"shell"`, `role:"shell"`. The compositor emits up to three records per window:
  `origin:"compositor"` with `role:"shell"`, `"game"` and `"overlay"`. The SDK helper emits
  `origin:"game"`, `role:"game"`.
- A window with `n == 0` intervals emits nothing.

---

## 3. Measurement windows

- Windows close when at least **5000 ms** of `CLOCK_MONOTONIC` time have elapsed since the
  previous window start. `window_ms` is the actual elapsed value at the flush, not a constant.
- At a flush the implementation computes statistics over the intervals accumulated since the
  previous flush, emits one record per role with data, clears the interval ring, and restarts
  the window at the flush time. When a window closes with no intervals, the previous frame
  timestamp is discarded so a later pause/launch gap cannot be counted as one huge frame.
- Interval rings hold at most **2048 intervals** per window (sufficient for 400 fps over 5 s);
  if exceeded, the oldest interval is dropped and `frames` is the retained count.
- Invalid intervals (`NaN`, infinite, `<= 0` or `> 60000` ms) are ignored and do not enter the
  statistics.

### Shell

Sample the monotonic timestamp when a frame is actually rendered and presented (the
`render_end_frame(); frame_count++` path). The interval is the difference from the previous
rendered-frame timestamp; keep the previous timestamp across window boundaries. Idle skipped
loop iterations, suspended periods and no-render windows produce no intervals (a window with
no intervals emits nothing). Do **not** use the legacy `frame_samples` buffer, which records
every loop iteration including the idle `usleep(4000)` path.

**Per-scene windows (Sprint 73, shell only):** the shell derives a stable `scene` identifier
from the active screen (`users`, `home`, `library`, `settings`, `gallery`, `game_detail`,
`network`, `system`, `recovery`, `installer`, `about`, `time`). When the active screen
changes, the shell discards any unflushed intervals from the old scene, clears the previous
rendered-frame timestamp, and restarts the measurement window at that moment; the first
rendered frame after the reset creates no interval. No record is emitted for the old partial
window and a record is never emitted before 5000 ms in the new scene, so every `PERF` window
has a single `scene` value. If the screen does not map to a known identifier the `scene`
field is omitted. Idle and suspended periods still produce no intervals and no forced
frames.

### Compositor

Sample the monotonic timestamp in the xdg commit handler for each counted (non-`initial_commit`)
commit per role: `shell`, `game`, `overlay`. The same interval rule applies per role; keep a
per-role previous timestamp across window boundaries. The existing 1 s `fps shell=... game=...`
line stays unchanged. Track overlay commits for the `overlay` role even though the legacy 1 s
line does not print them.

### SDK helper

`playos_perf_frame(frame_ms)` records a rendered-frame interval directly. The window closes on
the first frame call at or after 5000 ms since the window start; if the ring has samples it
flushes one record with `window_ms` = actual elapsed ms, then clears the ring and marks and
starts the next window. If game rendering is paused, no records are emitted until frames resume.

---

## 4. Formulas (normative)

Given `n` valid intervals (ms), sorted ascending as `s[0..n-1]`:

- `avg = sum(s) / n`; `max = s[n-1]`.
- Percentiles use nearest-rank: for `p` in {50, 95, 99}, index `min(n-1, ceil(p/100 * n) - 1)`.
  Implemented exactly with integers as `(p*n + 99) / 100 - 1`.
- `fps_avg = 1000 / avg` (0 when `avg == 0`).
- `fps_1pct`: `k = max(1, ceil(0.01 * n))`; mean of the `k` largest intervals `m`;
  result `1000 / m` (0 when `m == 0`). `fps_0_1pct`: same with `k = max(1, ceil(0.001 * n))`.
- Compute in `double`; emit rounded to 2 decimals; tests compare parsed values within `0.02`.

The legacy human lines keep their historical index rules (for example `(n-1)/2` for p50) and
may differ slightly; `PERF` records always use the formulas above.

### Golden vectors

| Vector | Intervals (ms) | n | avg | p50 | p95 | p99 | max | fps_avg | fps_1pct | fps_0_1pct |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| V1 | `16, 16, 17, 20, 100` | 5 | 33.80 | 17.00 | 100.00 | 100.00 | 100.00 | 29.59 | 10.00 | 10.00 |
| V2 | 198×`16`, 2×`50` | 200 | 16.34 | 16.00 | 16.00 | 16.00 | 50.00 | 61.20 | 20.00 | 20.00 |
| V3 | 300×`16` | 300 | 16.00 | 16.00 | 16.00 | 16.00 | 16.00 | 62.50 | 62.50 | 62.50 |

These exact vectors are asserted in `playos-shell`, `playos-compositor` and the SDK helper
host tests.

---

## 5. SDK helper: `playos_perf.h`

Optional, header-only SDK scaffolding at `playos-tools/sdk/perf/playos_perf.h`, exported to
`$SDK/include/playos_perf.h` by `scripts/export-sdk.sh`. It has no `libplayos` dependency and
is **not** part of the frozen Platform API/ABI: no new library symbols, headers under
`include/playos/`, version bump or SONAME change.

```c
/* Exactly one .c/.cc translation unit in the game: */
#define PLAYOS_PERF_IMPLEMENTATION
#include <playos_perf.h>

/* Other translation units: */
#include <playos_perf.h>

playos_perf_frame(frame_ms);                                /* once per rendered frame */
playos_perf_mark("shader_compile", shader_ms);              /* optional, before the flush */
```

- `int playos_perf_enabled(void)` — cached check that `PLAYOS_METRICS` equals `"1"`; returns 0
  otherwise. The helper is a no-op when disabled (no writes, no clock reads, no allocation).
- `void playos_perf_frame(double frame_ms)` — ignores non-finite, `<= 0` or `> 60000` values;
  appends to the fixed ring; flushes a single `PERF` line to stderr (`write(STDERR_FILENO, …)`)
  when the 5000 ms window closes and the ring has samples; errors are dropped silently and
  never fail the game. No heap allocation, no locks (single-threaded game assumption).
- `void playos_perf_mark(const char *name, double ms)` — records a mark for the next emitted
  record. `name` must match `[A-Za-z0-9._-]` and be 1–32 bytes; `ms` must be finite, `>= 0`
  and `<= 1000000`. At most 8 marks per record; extras/invalid marks are ignored; marks clear
  after the record is flushed.
- Emitted records use `origin:"game"`, `role:"game"`, `pid` = `getpid()`, and `app` from
  `PLAYOS_GAME_ID` only when it matches `[A-Za-z0-9._-]` and is ≤64 bytes.
- Build requirements: the header is C99/C++11-clean with `extern "C"` guards and relies on
  `clock_gettime(CLOCK_MONOTONIC)`. Include it first or compile with
  `-D_POSIX_C_SOURCE=199309L` (the header defines the macro when unset).
- Include path: `${PLAYOS_SDK}/include` on device; desktop builds add the same path
  explicitly because their Platform API include dir is `$SDK/desktop/install/include`.

---

## 6. Measurement methodology

Numbers from different runs are only comparable under the same conditions:

1. **Warm-up**: discard the first 3–4 s after launch/resume/screen entry (shader compilation,
   surface configuration, thermal ramp).
2. **Fixed window**: capture a 10 s smoke / 15 s full window; report the per-window records,
   not a single instantaneous sample.
3. **Repeats**: where possible perform at least 3 runs and report the median and spread
   (min–max); a single run is evidence, not a guarantee.
4. **Context metadata**: profiles and baselines record the image build info (`/etc/playos/build-info`),
   device id/model, active performance profile, power supply state, and before/after
   temperatures. Do not compare runs collected under different performance profiles or thermal
   states without flagging it.
5. **QEMU/emulator**: softpipe/TCG numbers validate schema and tooling only; they are not
   performance baselines.
6. **Roles**: prefer `origin:"game"`/`origin:"shell"` app-side records for detailed frame
   stats, and use compositor per-role records for universal coverage (including games that do
   not call the helper). Consumers tolerate legacy images without `PERF` lines.
7. **Scenes**: shell `PERF` records carry a single `scene` per window; compare numbers only
   for the same scene under the same conditions. An idle shell scene truthfully records
   roughly 1 fps (rendered idle ticks); devd is single-threaded, so a blocking profile does
   not inject concurrent input. Scene attribution is additive and older shell/consumer
   builds without `scene` remain usable.
8. **Quality-aware pacing (Sprint 125):** games may call
   `playos_power_get_quality_recommendation()` (derived from the 1 s-cached
   `playos_power_get_info()`; `LOW`/`BALANCED`/`HIGH`) and scale workload/frame cap with
   it. `playos_display_get_info()` is uncached (sysfs/EDID per call) — cache the
   `PlayOSDisplayInfo` and refresh it + the recommendation at ≤1 Hz (or on state changes),
   falling back to 60 Hz on `-1`/`refresh_rate < 30 Hz`; apply `SetTargetFPS` only when
   the tier or refresh changes. `PERF` records still measure actual rendered frames: keep
   the recommendation, active profile, power state and thermal state in the run context
   and do not compare frame stats across different quality tiers or profiles. A tier change
   inside a measurement window makes that window a transition sample, not a steady-state
   baseline.
