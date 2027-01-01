# Sprint 66 — Optional On-Device Performance HUD

**Goal:** If host-side `monitor` (Sprint 63) is not enough, add a dev-only, display-only
performance panel inside the trusted overlay showing FPS, 1% low, p95 frame time, a sparkline,
GPU busy/temperature and CPU load from a compositor snapshot — working for every renderer.

**Primary outcome:** with the dev marker and HUD enabled, `playos-dev hud on` draws a live
panel over a running sample game and the shell; `hud off` removes it; production images never
render or poll it.

**Status:** 🟡 Specified (2026-12-18) — implementation not started (optional; schedule after
Sprint 63 host `monitor` and Sprints 62–64 have soaked). Realigned 2027-01-01 after the
platform/agent-native track landed (S62–S64 metrics/devd/CI and S137 agent-native SDK are
done; S62 already emits per-role PERF records; the `/run/playos/metrics.json` snapshot this
sprint adds is still absent).

**Sequencing:** Depends on [Sprint 62](Sprint-62.md) (✅ done 2026-12-18; `PERF`
records/schema) and [Sprint 63](Sprint-63.md) (✅ done 2026-12-18; devd capability pattern,
CLI/MCP, report helpers). Independent of [Sprint 64](Sprint-64.md) (✅ done 2026-12-23),
[Sprint 65](Sprint-65.md) and [Sprint 131](Sprint-131.md) (optional crash reporting).
Touches `playos-refdistro` (compositor snapshot, overlay HUD, devd/CLI),
`playos-compositor`, `playos-tools`, `playos-spec`, `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-compositor playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `performance-metrics.md` (S62), `dev-companion-protocol.md`,
this sprint, `playos-compositor/src/compositor.c` metrics/commit stats,
`playos-refdistro/src/playos-overlay/main.c` (state/render loop/power info),
`playos-devd/main.c` (capabilities/config ops), `playos-tools/docs/profiling.md` (to be added
by Sprint 65) and memory-map recipe 13.

### State of the world (verified 2026-12-18 — treat as authoritative)

- **S62 delivered (✅ 2026-12-18):** the compositor emits dev-image-only `PERF` JSONL lines
  (`compositor.c:1163`, gated by `/etc/playos/devd.enable`) with per-role (`shell`/`game`/
  `overlay`) `fps_avg`, `frame_ms` percentiles and 1%/0.1% lows every 5 s
  (`perf_stats.c`); no `/run/playos/metrics.json` snapshot exists yet (this sprint adds it
  for the overlay), and no new ABI/files/FDs exist from S62.
- **Compositor:** already tracks per-role commit counters; S62 (done) adds 5 s interval stats (see above).
  It is the only universal source for all games (regardless of SDK integration).
- **Overlay:** trusted root client in `playos-refdistro/src/playos-overlay/main.c` (1360
  lines, raylib; `overlay_state` at `:81`, `power_info` at `:97`; LVGL OSK lives in
  `osk.c`); supervised by init, log `/data/log/overlay-stderr.log`; shipped in dev **and**
  production images, so any HUD must be dormant without the dev marker.
- **Dev marker/state:** `/etc/playos/devd.enable` only on dev images; `/data/devd/` is dev
  writable state; devd is single-threaded and supports typed ops/capabilities. CLI is
  `playos-dev` (`tools/playos-dev/playos_dev.py`); MCP is `playos-dev mcp`
  (`tools/playos-dev/playos_dev_mcp.py`, 29 `dev_*` tools, strict
  `additionalProperties:false` schemas; no `dev_env`/`dev_hud` yet).
- **UI/measurement facts:** all shell/overlay dimensions are screen fractions (no hardcoded
  pixels); 1920×1080 Ally target, 1280×720 QEMU; shell idle ~8 fps (S63 baseline, treat as
  indicative not a hard policy); overlay has no host test target yet (extract pure logic for
  host tests). `power_info` thermal state is available; sysfs GPU temp/busy is
  `/sys/class/drm/card0/device/...`; `/proc/stat` gives CPU load. No X11/Xwayland.
- **S63 monitor:** host-side live terminal view of `perf` already exists; this on-device panel
  is optional convenience on top.

### Gotchas that will cost hours

- **Gate on both the dev marker and the HUD config file.** Without `/etc/playos/devd.enable`
  skip all HUD parsing/drawing and create no files; `hud off` or missing
  `/data/devd/hud.json` means zero HUD work (only cheap polling if enabled).
- **Do not call devd from the overlay.** Read `/run/playos/metrics.json` (atomic
  tmp+rename, tolerate missing/invalid) and sysfs/proc at ≤2 Hz; devd may be blocked on a
  profile or offline.
- **No per-frame allocation or file I/O per frame.** Cache parsed JSON/config; fixed-size
  sparkline ring (e.g. 60 samples); redraw only when a new sample arrives; never force
  shell/game redraw.
- **Do not steal input or change overlay behavior.** HUD is display-only; no reserved-button
  or lifecycle changes; toggle via devd/CLI (`playos-dev hud`); overlay OSK untouched.
- **Fraction-based layout** (no hardcoded 1920×1080 pixels); verify 1920×1080 and 1280×720
  and respect S60 visual style.
- **Stale/malformed snapshot:** timestamp older than ~3 s or partial JSON → show `--`/hide;
  never crash or print garbage; `temp1_input` may be missing on QEMU/Intel (fallback to
  `power_info`/`--`).
- **Snapshot is dev-only and atomic:** write `metrics.json.tmp` + `rename()` to
  `/run/playos/metrics.json` (0644) only when the dev marker exists; readers tolerate absence.
  Do not add production log/snapshot churn.
- **Overlay restarts** re-read `/data/devd/hud.json`; verify shell and overlay restarts
  preserve the enabled state.
- **Screenshots for evidence:** use devd `screenshot`; capture HUD on over game, on over shell,
  and off; stop any game/input cleanly.
- **MCP schemas strict:** add `dev_hud` to `TOOLS` with `additionalProperties:false` and
  update `_call`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 66 — Optional On-Device Performance HUD.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-66.md,
performance-metrics.md (S62), dev-companion-protocol.md, compositor commit/metrics code,
playos-overlay/main.c and devd ops/capabilities.

WORK ISOLATED: implement in playos-compositor (dev-gated atomic metrics snapshot to
/run/playos/metrics.json), playos-refdistro (overlay HUD model+render, devd `hud` op),
playos-tools (CLI/MCP `hud` + docs/tests), playos-spec (docs/sprint/Result), playos-memorymap
(close-out). Close-out task S66-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: dev-gated compositor snapshot; raylib-free hud_model (parse/select/ring/format)
with host tests; overlay display-only panel at ≤2 Hz with fps/full modes, fraction layout and
no input changes; devd `hud` op + CLI/MCP `hud on|off|status`; production dormant; QEMU/Ally
screenshots on/off and overhead evidence; docs.

FIRST ACTIONS: git status in each repo; verify S62 PERF shape; add snapshot with host test;
implement hud_model + tests; wire rendering; add devd/CLI/MCP toggle; capture evidence.
```

---

## Decisions locked

1. **Dev-only, dev-gated.** HUD renders only when `/etc/playos/devd.enable` exists and
   `/data/devd/hud.json` has `{"v":1,"enabled":true,"mode":"fps"|"full"}`. Without the marker,
   no polling, parsing, files or drawing. Productizing it later needs a settings key/decision.
2. **Snapshot:** compositor writes `/run/playos/metrics.json` atomically once per second on
   dev images only, containing per-role (`shell`, `game`, `overlay`) latest `fps_avg`,
   `fps_1pct_low`, `fps_0_1pct_low`, `frame_ms` percentiles, `window_ms`, `ts_ms` (from the
   S62 stats); no new protocol op.
3. **HUD is display-only:** polls snapshot/config at ≤2 Hz, keeps a 60-sample sparkline ring,
   reads GPU busy/temp + `/proc/stat` CPU% at ≤1 Hz, redraws on new samples; no input,
   surface, Wayland or lifecycle changes; no devd socket calls.
4. **Devd control:** new op `hud` `{action:"status"|"on"|"off"|"mode", mode?:"fps"|"full"}`
   writes `/data/devd/hud.json` atomically (0600 root), returns `{enabled, mode}`; capability
   `hud` in `hello`; CLI `playos-dev hud on|off|status [--mode fps|full]`; MCP `dev_hud`;
   invalid action/mode → `bad_request`.
5. **Layout/modes:** fraction-based compact semi-transparent panel using existing overlay
   fonts; `fps` mode (FPS, 1% low, p95, sparkline) and `full` mode (+ GPU busy/temp, CPU%);
   missing data renders `--`; active role is `game` when it has recent commits else `shell`.
6. **No new security boundary:** no new Landlock paths/sockets; only `/data/devd/hud.json` and
   `/run/playos/metrics.json` on dev images; production lint unchanged.

---

## Design

### Overlay HUD model (host-testable, raylib-free)

`hud_model.h/.c`: parse `metrics.json` (bounded/tolerant), select active role, maintain 60-point
ring of `fps_avg`, format lines (`59.8 FPS · 1% 42.1 · p95 17.2ms`,
`GPU 63% 72°C · CPU 41%`), expose `hud_should_redraw(now_ms, last_ms)`. Host test covers
valid/invalid/stale snapshots, missing roles, zero frames, ring wrap.

### Overlay hook

- Poll `/etc/playos/devd.enable` + `/data/devd/hud.json` at ≤2 Hz; cache enabled/mode.
- When enabled: read snapshot on change, read sysfs/proc at ≤1 Hz, draw panel after normal
  content; when disabled: no HUD drawing/I/O beyond cheap gating poll (none when marker absent).
- No input-region/surface changes.

### Devd/CLI

| Op | Args | Result |
|---|---|---|
| `hud` | `{action:"status"|"on"|"off"|"mode", mode?:"fps"|"full"}` | `{enabled, mode}` |

`playos-dev hud [on|off|status] [--mode full|fps]`; MCP `dev_hud`; docs addition to
`playos-tools/docs/profiling.md` (to be added by Sprint 65; or `docs/performance-hud.md`).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-compositor` | dev-gated atomic `/run/playos/metrics.json` snapshot from S62 stats + host test |
| `playos-refdistro` | overlay `hud_model` + draw; devd `hud` op/capability/audit; helper/host tests; QEMU/Ally builds |
| `playos-tools` | CLI `hud` + MCP `dev_hud` + tests; docs |
| `playos-spec` | sprint/Result, overlay/dev-gating note, schema linkage |
| `playos-memorymap` | recipe 13 command update, STATUS at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S66-T1 | Add dev-gated atomic compositor snapshot `/run/playos/metrics.json` with host test | `playos-compositor` | not started |
| S66-T2 | Add raylib-free `hud_model` parser/ring/formatter + host test; define hud config JSON | `playos-refdistro` | not started |
| S66-T3 | Implement overlay HUD rendering (fps/full modes, fraction layout, 2 Hz, dev-marker gate, sysfs/proc reads) with no input changes | `playos-refdistro` | not started |
| S66-T4 | Add devd `hud` op + capability/audit, CLI `hud` + MCP `dev_hud` + tests; docs/spec updates | `playos-refdistro`, `playos-tools`, `playos-spec` | not started |
| S66-T5 | Verify on QEMU/Ally: HUD on over game/shell, off, restart persistence, overhead measurement, screenshots | `playos-refdistro`, `playos-tools` | not started |
| S66-T6 | Close-out: Result, pins, roadmap/SUMMARY, memory-map, parked checks | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. On a dev image with `/etc/playos/devd.enable`, `playos-dev hud on --mode full` shows the
   panel over a running sample game and over the shell; values update at least every 2 s;
   `hud off` and missing/disabled config remove it; state survives shell and overlay restarts.
2. Panel shows FPS, 1% low, p95, sparkline, GPU busy/temp and CPU% (or `--` when missing),
   scales correctly at 1920×1080 and 1280×720, uses fraction-based layout.
3. No input/lifecycle/OSK regressions; HUD does not steal focus; overhead evidence shows
   shell/game FPS within noise of HUD-off (record numbers).
4. Production image (no marker) never renders or polls HUD and behaves identically; production
   lint green.
5. Host tests (`hud_model`, snapshot writer, devd/CLI hud, MCP schema) pass; `hud` capability
   documented; screenshots (on over game, on over shell, off) and QEMU/Ally evidence recorded.
6. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped.

---

## Test Strategy

- **Host (`ctest`/Python):** snapshot writer test (atomic, dev-gated); `hud_model` golden tests
  (valid/stale/malformed snapshots, role selection, ring wrap, formatting, zero/missing
  values); devd `hud`/CLI tests and MCP schema.
- **QEMU:** boot dev image, launch sample, `hud on/off`, screenshot, check overlay log for
  errors; verify production image starts without marker.
- **On device (ROG Ally):** screenshots with HUD over a sample and the shell, off comparison,
  restart persistence, FPS/CPU overhead observation; park aesthetic/human check if offline.

---

## Risks

| Risk | Mitigation |
|---|---|
| HUD overhead/busy loop | Poll ≤2 Hz, cached parse, fixed ring, redraw on change; measure on/off |
| Overlay changes affect production | Strict dev-marker gate; production image test; no input/surface changes |
| Stale/malformed metrics crash overlay | Bounded parser, staleness check, `--` fallback, host tests |
| Layout at other resolutions | Fraction-based sizing; test 1280×720 and 1920×1080 |
| Compositor snapshot regresses performance | Atomic write once per second on dev images only; host test; no blocking I/O in render path |
| Sensor paths absent | `--` fallback + `power_info` thermal state |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (screenshots, logs, test output, overhead
  numbers).
- What was parked and why (`playos-memorymap/STATUS.md` must carry it too).
- What this changed in the specs.
