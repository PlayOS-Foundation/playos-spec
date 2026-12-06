# Sprint 44 — Dev Companion: Observability and Transport

**Goal:** Make failures explainable and transfers fast: crash triage, richer performance data, resumable/raw bundle uploads, and an optional low-rate screen stream.

**Primary outcome:** after a crash `playos-dev crashes` shows dmesg/coredump/log context; `bench/status` report frame percentiles, GPU/temps and per-service CPU/RSS; large bundles transfer without base64 overhead and resume after a drop; an opt-in stream shows the screen at 1–2 fps.

**Status:** 🟡 Specified (2026-12-06).

**Sequencing:** Builds on [Sprint 41](Sprint-41.md) (ops) and [Sprint 42](Sprint-42.md) (deploy/screens). Touches `playos-refdistro` (devd), `playos-tools`, `playos-spec`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read `playos-devd/main.c` (upload framing, `op_bench`, `op_logs`), the S31/S40 crash
evidence in the memory map, and `playos_dev.py` (`push`, `bench`, `logs_follow`).

### State of the world (condensed — still authoritative)

- Uploads are JSON lines with base64 chunks (64 KiB raw); bundles are ~58 MB, so ~33%
  overhead and no resume.
- `bench` samples the shell's `fps (N frames, Xms/frame)` lines and `/proc/stat`.
- `logs` returns raw lines; S41 adds filters.
- Crash evidence today is manual: `dmesg`, `/data/log/compositor-stderr.log`,
  `shell-stderr.log`, `init.log`. There is no coredump collection.
- Screenshots are one full PNG per call; there is no streaming.
- devd is single-threaded; a large blocking upload stalls other ops.

### Gotchas that will cost hours

- **Do not corrupt the JSON-line protocol.** A raw mode must be a typed state machine
  with a bounded frame size and a timeout; every error returns to line mode.
- **Resume needs a stable staging file** and a hash check at end; never trust offsets
  without checking the file size.
- **Coredumps can be huge.** List metadata and let the CLI fetch on request; cap size.
- **GPU/temp paths vary** (`/sys/class/drm/card*/device/hwmon*/`); missing values are
  `null`, never zero.
- **Frame percentiles need enough samples**; state the window and sample count.
- **Streaming backpressure** must drop frames, not buffer unbounded.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 44 — Dev Companion Observability and Transport.

START HERE: read playos-spec/src/sprints/Sprint-44.md, playos-devd/main.c (upload and
bench), playos_dev.py, and the crash/log paths in the memory map.

DELIVERABLE: `crashes` op (dmesg tail, coredump metadata, per-service log context);
`bench`/`status` with frame p50/p95, GPU clock/temp, per-service CPU/RSS; resumable raw
upload mode (no base64) with fallback; opt-in `screen_stream` at 1–2 fps. Unit tests,
protocol doc, and on-device evidence.

FIRST ACTIONS: git status; implement raw upload as a typed connection mode; then
observability; then streaming. Run devd CTest and CLI unittest; measure a bundle upload
before/after.
```

---

## Decisions locked

1. **Raw upload is a connection mode**, entered by `push_begin` with `encoding:"raw"`;
   subsequent frames are `u32 len | u64 offset | bytes`, each acknowledged; `push_end`
   returns to JSON. The base64 path stays for compatibility.
2. **Resume:** `push_begin` with `resume:true` returns the staged size; chunks may start
   at that offset; the final SHA covers the whole file.
3. **Crash triage** reads `/dev/kmsg` (bounded tail), lists coredump metadata without
   auto-uploading, and returns the last N lines of each service log around the newest
   `Assertion`/`signal` line.
4. **Performance:** frame p50/p95/p99 from the shell's 1 s log lines, per-service CPU/RSS
   from `/proc`, GPU clock/temp from sysfs; absent values are `null`.
5. **Streaming** is opt-in, ≤2 fps, sends PNG frames as events, and drops frames under
   backpressure; it never blocks the event loop.

---

## Design

### Protocol additions

| Op | Args | Result |
|---|---|---|
| `push_begin` (extended) | `{"encoding":"raw","resume":true,...}` | `{"raw":true,"received":N}` |
| `push_chunk_raw` | binary frame `len,offset,data` | `{"received":N}` |
| `crashes` | `{"lines":200}` | `{"dmesg":[...],"coredumps":[{name,size,mtime}],"context":{...}}` |
| `perf` | `{}` | `{"frame_p50_ms":... ,"gpu_clock_mhz":...,"services":[...]}` |
| `screen_stream` | `{"fps":2,"seconds":10}` | events `screen_frame` (base64 PNG) |

### CLI/MCP

`playos-dev crashes`, `perf`, `update --raw`, `push --raw`, `stream [--seconds N]`,
MCP `dev_crashes`, `dev_perf`, `dev_stream`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | raw/resumable upload mode, crash triage, perf fields, stream op, tests |
| `playos-tools` | CLI/MCP, raw push, stream writer, diff display, tests |
| `playos-spec` | sprint, protocol §5.23–§5.26, limits, roadmap/SUMMARY |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S44-T1 | Raw upload mode + resume, bounded frames, fallback; tests | `playos-refdistro` | not started |
| S44-T2 | `crashes` op (dmesg, coredump metadata, log context) | `playos-refdistro` | not started |
| S44-T3 | `perf` fields (frame percentiles, GPU/temp, CPU/RSS) | `playos-refdistro` | not started |
| S44-T4 | `screen_stream` with drop policy | `playos-refdistro` | not started |
| S44-T5 | CLI/MCP, protocol doc, tests, on-device evidence | `playos-tools`, `playos-spec` | not started |
| S44-T6 | Close-out | docs | not started |

---

## Acceptance Criteria (exit)

1. A 58 MB bundle uploads in raw mode with no base64 overhead; an interrupted upload resumes and verifies the same SHA.
2. A deliberately crashed service (kill/abort test binary) appears in `crashes` with dmesg/context; coredump metadata is listed without auto-download.
3. `perf` returns frame percentiles with a stated sample window, GPU clock/temp when available, and per-service CPU/RSS.
4. `stream --seconds 5` yields ~1–2 fps frames, drops rather than buffers, and stops cleanly.
5. Base64 uploads still work; existing tests pass; production absence unchanged.

---

## Test Strategy

- Host: frame parser, resume offset/hash, percentile math, coredump listing, stream backpressure.
- Device: raw vs base64 timing, interrupted upload, kill a test service, perf on idle/game, stream.
- Negative: bad raw frame, offset beyond size, missing sysfs, zero samples.

---

## Risks

| Risk | Mitigation |
|---|---|
| Raw mode desyncs the line protocol | Typed state, bounded frames, timeout → close; keep base64 fallback |
| Resume accepts wrong bytes | Compare file size, re-hash at end; reject offsets beyond staging |
| Coredumps fill /data | Metadata-only + explicit fetch; size cap; cleanup recipe |
| Perf values mislead | State window/sample count; null missing sysfs; compare with baseline |
| Streaming hides stalls | Drop counter in the result; never block the event loop |

---

## Result

**Closed:** — (filled at close-out).
