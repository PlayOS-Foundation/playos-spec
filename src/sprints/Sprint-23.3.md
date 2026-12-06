# Sprint 23.3 — Fetch, Preflight and Staging

**Goal:** The device can check for a release and download it over HTTPS, leaving exactly one
verified bundle staged in `/data/updates`. Applying it is still the existing `ApplyUpdate` path and
is out of scope here — this sprint ends when a bundle is on disk, verified, and reported as
`staged`.

**Primary outcome:** on QEMU against a local HTTP server, Check reports the published version and
size, a confirmed download survives a killed helper and resumes, a tampered bundle is refused, and
with no network or a bad clock the user gets `no_network` / `clock_invalid` instead of a generic
failure.

**Status:** 🟡 Specified (2026-12-06) — implementation not started.

**Sequencing:** after [23.1](Sprint-23.1.md) (verifier) and [23.2](Sprint-23.2.md) (manifest to
fetch). Touches `playos-refdistro` (packages, helper), `playos-init` (policy, IPC) and
`playos-runtime` (client helpers). [23.4](Sprint-23.4.md) adds the UI.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-runtime playos-spec; do
  git -C "$d" status -sb; done
```

Then read: umbrella [Sprint 23](Sprint-23.md) §Contract and **decisions 4–9, 11, 12**;
`playos-init/src/ipc_handler.c` (`ApplyUpdate`), `playos-init/src/time_sync.h` (the clock
contract), and `playos-refdistro/scripts/qemu-boot-check.sh` (the harness pattern).

### State of the world (verified 2026-12-06)

- There is **no HTTP client** in the image: no libcurl, no `ca-certificates` in any defconfig.
- `ApplyUpdate` runs synchronously inside the IPC handler. It is fine for a local file; a network
  download there would stall PID 1, which is why decision 4 puts fetching in a helper.
- The clock contract from S47 is live: `TimeStatus` / `SyncClock`, and
  `/run/playos/time/status` reports `synced`, `source`, `last_sync`.
- `/data/updates` already exists (`playos_data_create_dirs`) and the shell already scans it for
  offline bundles.

### Gotchas that will cost hours

- **PID 1 must not block.** Start the helper, poll its stdout in the existing loop, reap it. Do not
  `popen()` and read to EOF in the handler.
- **libcurl needs a valid clock**, not just a CA bundle: with a 2025 clock every certificate looks
  invalid. Ask S47 first; never set `CURLOPT_SSL_VERIFYPEER` to 0.
- **A resumed download may be a different object.** Resume only when the remote size matches the
  manifest's `bundle_size`; otherwise start over.
- **Space check before download**, not during: 140 MB bundles fill a small `/data` quickly.
- `UpdateProgress` already exists with `"stage":"verify"` from S11; fix the field to `step` in the
  same change (decision 11), or the shell and the new code will disagree.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 23.3 — Fetch, Preflight and Staging.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-23.md (contract) and
Sprint-23.3.md (this), then playos-init/src/ipc_handler.c (ApplyUpdate),
playos-init/src/time_sync.h, and playos-refdistro/scripts/create-update-bundle.sh.

WORK ISOLATED: playos-refdistro, playos-init and playos-runtime. No shell UI (that is 23.4) and
no changes to ApplyUpdate's slot-writing. The close-out task S23.3-T7 is coordinator-owned.

DELIVERABLE: libcurl + ca-certificates in the dev/prod images; /usr/bin/playos-update-fetch with
check/download; init preconditions using the S47 clock; CheckForUpdate/StartDownload served
without blocking PID 1; exactly one verified bundle staged with .part + resume + space checks; a
QEMU harness that exercises the happy path and every error reason.

FIRST ACTIONS: add the packages and the helper, then the init policy, then the QEMU harness.
```

---

## Design

### Helper

```
playos-update-fetch check    --url URL --out-dir DIR
playos-update-fetch download --url URL --sha256 HEX --size N --dest PATH --part PATH
```

- `check` fetches `URL` and `URL.sig`, writes both into `DIR`, prints
  `{"event":"fetched","manifest":"…","sig":"…"}`. Non-2xx, oversized (>256 KiB), or a redirect to
  `http://` is an error.
- `download` streams into `.part`, emits `{"event":"progress","percent":N}`, resumes with
  `CURLOPT_RESUME_FROM` when the partial's size is below the expected size, prints
  `{"event":"done"}` on completion. It never renames — init owns staging.
- Limits: 15 s connect, 300 s total, bundle ≤ 512 MiB, CA bundle from the image, TLS on.
- Failures print `{"event":"error","reason":"…"}` and exit non-zero; init maps that to a
  `UpdateError` reason.

### Init policy

```
CheckForUpdate
  ├─ route? absent → no_network
  ├─ clock: TimeStatus → usable? else SyncClock once → still bad → clock_invalid
  ├─ start helper "check" (reaped in the loop) → manifest + sig
  ├─ verify manifest signature, channel, version > active
  └─ report up_to_date | update_available(version,size) | staged | error

StartDownload
  ├─ same preconditions; refuse if a staged bundle exists (bundle_staged)
  ├─ space check against bundle_size + a margin
  └─ start helper "download" → progress events → size + SHA-256 → rename → DownloadComplete
```

Both are asynchronous from the shell's point of view: the handler starts work and replies later
with `UpdateCheckResult` / `DownloadComplete` / `UpdateError`, exactly as S11 does for apply.

### Staging rules

`/data/updates/<version>.playosb` written as `.part`, fsynced, renamed. Stale `.part` files and
bundles of other versions are removed when a new check or download starts.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `libcurl`, `ca-certificates` in dev/prod defconfigs; `playos-update-fetch` package; QEMU harness server |
| `playos-init` | preconditions, `CheckForUpdate`/`StartDownload`, helper lifecycle, staging, `step` field, v3 verify wiring |
| `playos-runtime` | `playos_trusted_check_update` / `_start_download` helpers |
| `playos-spec` | This sub-sprint, reason table |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S23.3-T1 | libcurl + CA in defconfigs; measure the image delta | `refdistro` | not started |
| S23.3-T2 | `playos-update-fetch` (check/download, resume, progress, limits) | `refdistro` | not started |
| S23.3-T3 | Init preconditions: route + S47 clock, distinct reasons | `init` | not started |
| S23.3-T4 | `CheckForUpdate` + helper lifecycle, reaped in the loop | `init` | not started |
| S23.3-T5 | `StartDownload` + staging (.part, space, one bundle, stale cleanup) | `init` | not started |
| S23.3-T6 | Runtime client helpers + `UpdateProgress` `step` fix | `runtime`, `init` | not started |
| S23.3-T7 | QEMU harness: local server, happy path, every reason | `refdistro` | not started |
| S23.3-T8 | Close-out: STATUS, recipe, result, pins | docs | coordinator |

---

## Acceptance Criteria (exit)

1. With a local manifest and bundle on the QEMU host, Check reports `update_available` with the
   right version and size.
2. Confirm → progress events are emitted; the file appears as `.part` and becomes
   `<version>.playosb` only after size and SHA-256 match.
3. Killing the helper mid-download and re-running resumes rather than restarting.
4. A tampered bundle is rejected with `checksum_mismatch` and no file is left staged.
5. A manifest whose signature, channel, or version fails is rejected with the specific reason and
   no download starts.
6. With no route the result is `no_network`; with an implausible clock `clock_invalid`; neither
   reaches the network.
7. `http://` is refused unless `/data/config/allow-http-update` exists; TLS verification is never
   disabled.
8. Insufficient free space returns `insufficient_space` before any bytes are written.
9. PID 1 stays responsive throughout: supervision, input and the shell keep running.
10. The image-size delta for libcurl + CA is measured and recorded.

---

## Test Strategy

- **QEMU (`scripts/qemu-update-check.sh`, new):** a tiny HTTP server in the harness serves a
  manifest, its signature and a bundle; the test drives `playos-ctl`/IPC and asserts each reason.
- **Host:** unit tests for version comparison, channel matching, staging paths and space arithmetic.
- **Negative paths are the point:** tamper, truncate, wrong channel, older version, no route, bad
  clock, full disk, http URL, second download.

## Risks

| Risk | Mitigation |
|---|---|
| PID 1 blocks while the helper runs | the helper is a child polled in the main loop; the handler returns immediately |
| Resume corrupts a bundle | resume only when the remote size matches; SHA-256 still decides |
| CA bundle missing in production | S23.3-T1 adds it to both defconfigs and the acceptance test checks TLS on the prod image |
| Reason sprawl between init and shell | one table in this sprint; 23.4 only renders it |
