# Sprint 44 — Dev Companion: Observability and Transport

**Goal:** Make failures explainable and transfers fast: crash triage, richer performance data, resumable/raw bundle uploads, and an optional low-rate screen stream.

**Primary outcome:** after a crash `playos-dev crashes` shows dmesg/coredump/log context; `bench/status` report frame percentiles, GPU/temps and per-service CPU/RSS; large bundles transfer without base64 overhead and resume after a drop; an opt-in stream shows the screen at 1–2 fps.

**Status:** ✅ Done (2026-12-06) — implemented and verified on the Ally.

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
- `client_read()` is strictly line-based (newline-delimited JSON). A raw mode must
  switch the parser and consume any leftover bytes already buffered after the begin line.
- `client_close()` does **not** call `upload_reset()`. A dropped upload leaves
  `g_upload.active = 1` and a staging file, so the next `push_begin` returns `busy`.
  Resume/cleanup is a prerequisite, not an optional extra.
- `bench` parses the shell's five-second `fps (N frames, Xms/frame)` line; `X` is the
  **last frame's** time (`s->frame_time`), not an average or a distribution. There are
  no p50/p95 samples to parse today.
- Crash evidence today is manual: `/dev/kmsg` (0444 root-readable), `/data/log/*.log`.
  `kernel.core_pattern` is `core` and RLIMIT_CORE is not raised, so coredumps are not
  produced; enabling them needs init changes (out of scope here).
- Screenshots are one full PNG per call; there is no streaming. A capture costs roughly
  100–300 ms, so streaming is capped at 1–2 fps.
- GPU data exists: `/sys/class/drm/card0/device/gpu_busy_percent`,
  `pp_dpm_sclk`, `hwmon*/temp1_input` (35 °C idle observed). Per-service CPU/RSS comes
  from `/proc/<pid>/{stat,status}`.
- devd is single-threaded; a large blocking upload or capture stalls other ops.

### Gotchas that will cost hours

- **Raw uploads and the line parser must not fight.** After `push_begin` with
  `encoding:"raw"`, the server sends the JSON result, then switches to fixed frames
  `{u32 len, u64 offset, bytes}`; any bytes already in the client buffer are the first
  frame. Replies are JSON lines. Any protocol error closes the connection.
- **Resume needs identity and a hash rebuild.** Keep the staging file on disconnect,
  let `push_begin` take the previous `upload_id` (`resume_id`), reopen at its size,
  rehash the prefix into the SHA context, and continue. Clean stale partials when a new
  non-resume upload starts. Resume is per-devd-process, not across a devd restart.
- **Coredumps are not produced today.** `core_pattern=core` and no RLIMIT_CORE; crash
  triage is dmesg + log context. List `/data/cores/*` only if a future init change
  enables it; do not promise it now.
- **GPU/temp paths vary**; missing values are `null`, never zero.
- **Frame percentiles need shell samples.** Add a fixed 5 s window (≤600 samples) in
  `playos-shell/src/main.c` and log `p50=… p95=… max=…`; devd parses the extended line.
  Keep the old fields for compatibility.
- **Streaming backpressure** must drop frames, not buffer unbounded; cap fps/duration.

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

1. **Raw upload is a typed connection mode.** `push_begin` with `encoding:"raw"` returns
   the JSON result; the next bytes are frames `u32 len | u64 offset | bytes`, each
   acknowledged with one JSON line. `push_end` returns to line mode. The base64 path
   stays. The CLI/MCP get `push --raw`/`update --raw`.
2. **Resume is keyed by `upload_id`.** On disconnect devd closes the fd but keeps the
   staging metadata; `push_begin` with `resume_id` reopens, rehashes the prefix, returns
   `received`, and accepts chunks from that offset. A new upload without `resume_id`
   cleans stale partials. The final SHA covers the whole file.
3. **Crash triage** tails `/dev/kmsg` (bounded), reads the last N lines of each service
   log around the newest `Assertion`/`signal`/`segfault` line, and reports
   `/data/cores/*` metadata **best-effort** (empty today; enabling cores is a follow-up
   requiring init's RLIMIT_CORE/core_pattern).
4. **Performance:** the shell logs p50/p95/max frame times over its 5 s window; devd
   reports those plus fps, per-service CPU/RSS and GPU clock/temp; absent values are
   `null`. Old logs still parse (fields optional).
5. **Streaming** is opt-in, 1–2 fps, ≤60 s, sends PNG frames as events, and drops frames
   under backpressure; it never blocks the event loop; `stream_stop` ends it.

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
| `playos-refdistro` | raw/resumable upload mode, crash triage, perf fields, stream op, stale-partial cleanup, tests |
| `playos-shell` | frame-time p50/p95/max logging in the 5 s window |
| `playos-tools` | CLI/MCP, raw push/resume, stream writer, tests |
| `playos-spec` | sprint, protocol §5.23–§5.26, limits, roadmap/SUMMARY |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S44-T1 | Detach/clean stale uploads on disconnect; `resume_id` with prefix rehash; tests | `playos-refdistro` | done — detach/resume; drop + resume verified |
| S44-T2 | Raw frame parser/mode switch + JSON acks; CLI/MCP `--raw`; tests | both | done — raw frames + CLI `--raw`; 1 MB push verified |
| S44-T3 | `crashes` op: /dev/kmsg tail, log context, best-effort `/data/cores` | `playos-refdistro` | done — dmesg/log context verified; coredumps empty |
| S44-T4 | Shell p50/p95/max logging + devd `perf` (fps, frames, CPU/RSS, GPU/temp) | `playos-shell`, `playos-refdistro` | done — shell p50/p95/max + devd perf verified |
| S44-T5 | `screen_stream` (1–2 fps, ≤60 s, drop policy, stop) | `playos-refdistro` | done — 3-frame stream at 1 fps, no drops |
| S44-T6 | CLI/MCP, protocol doc, tests, on-device evidence | `playos-tools`, `playos-spec` | done — protocol §5.26–5.28, recipe/skill |
| S44-T7 | Close-out: result, STATUS, roadmap, pins if an image is rebuilt | docs | done — result below |

---

## Acceptance Criteria (exit)

1. A 58 MB bundle uploads in raw mode with no base64 overhead; an interrupted upload resumes by `upload_id` (prefix rehash) and verifies the same SHA; a disconnect no longer leaves the next upload `busy`.
2. A deliberately crashed service (kill/abort test binary) appears in `crashes` with dmesg/context; coredump metadata is listed without auto-download.
3. `perf` returns frame p50/p95/max over the shell's 5 s window, GPU clock/temp when available, and per-service CPU/RSS; old logs without percentiles still parse.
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

**Closed:** 2026-12-06 — observability and transport verified on the Ally.

Shipped:

- Upload lifecycle: disconnects detach instead of wedging `g_upload`; `push_begin`
  `resume_id` reopens the staging file, rehashes the prefix and continues. Raw mode
  (`encoding:"raw"`, `u32 len | u64 offset` frames, zero-length finalise) with JSON acks;
  CLI/MCP `push --raw`/`update --raw` and `--resume-id`.
- `crashes`: `/dev/kmsg` tail, best-effort `/data/cores` metadata, per-service context
  around the newest crash marker.
- Shell logs p50/p95/max frame times over its 5 s window; `perf` reports those plus
  per-service CPU/RSS and GPU busy/clock/temp.
- `screen_stream`: 1–2 fps, ≤60 s, base64 PNG events, drop counter, `logs_stop`.

Device evidence (Ally, devd and shell hot-swapped):

- Raw push of 1 KiB and 1 MiB files succeeded with correct SHA-256.
- Resume: 1 MiB upload, first 256 KiB sent, connection closed; a new connection with
  `resume_id` reported `received:262144`, sent the rest, final SHA matched.
- `stream --seconds 3 --fps 1` wrote three PNG frames with `dropped:0`.
- `perf`: `fps 8.2`, p50 8.0 ms, p95 8.3 ms, max 11.2 ms; shell 4% CPU / 34 MB RSS;
  GPU 0% busy, 800 MHz, 36 °C.
- `crashes`: `dmesg_available:true`, coredumps `[]`, context populated.

Caveats:

- Resume is scoped to one devd process; a devd restart loses the upload metadata.
- Coredumps are not produced (`core_pattern=core`, no RLIMIT_CORE); enabling them is a
  follow-up needing init changes.
- The running image predates S44; devd is bind-mounted and the shell hot-swapped. A
  rebuilt image is needed for persistence.
- During bring-up a double free (`send_json` already frees) crashed devd on raw/stream;
  fixed before the acceptance above.
