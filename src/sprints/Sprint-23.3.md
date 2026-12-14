# Sprint 23.3 — Fetch, Preflight and Staging

**Goal:** The device can check for a release and download it over HTTPS, leaving exactly one
verified bundle staged in `/data/updates`. Applying it is still the existing `ApplyUpdate` path and
is out of scope here — this sprint ends when a bundle is on disk, verified, and reported as
`staged`.

**Primary outcome:** on QEMU against a local HTTP server, Check reports the published version and
size, a confirmed download survives a killed helper and resumes, a tampered bundle is refused, and
with no network or a bad clock the user gets `no_network` / `clock_invalid` instead of a generic
failure.

**Status:** 🟢 Implemented T1–T8 (2026-12-08) — guest end-to-end moves to 23.4.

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
- **There is an existing helper pattern to copy:** `playos-install-worker` runs for minutes,
  redirects its stderr to `/data/log/install-worker.log`, and reports progress **over the trusted
  control socket** (`worker.c`), which init relays to the shell. Use it rather than inventing a
  stdout protocol or a pipe in init's loop.
- `UpdateProgress` is emitted today with `"stage":"verify"` at `ipc_handler.c:1108` — the only
  producer, so the `step` rename is a one-site change plus the shell's reader.
- The clock contract from S47 is live: `TimeStatus` / `SyncClock`, and
  `/run/playos/time/status` reports `synced`, `source`, `last_sync`.
- `/data/updates` already exists (`playos_data_create_dirs`) and the shell already scans it for
  offline bundles.

### Gotchas that will cost hours

- **PID 1 must not block.** Spawn the helper, return from the handler immediately, and let the
  socket messages drive the state machine. Do not `popen()` and read to EOF in the handler.
- **Compare against the running rootfs, not boot.json.** `/etc/playos/build-info` carries
  `PLAYOS_VERSION`; compare it numerically as `MAJOR.MINOR.PATCH` (boot.json is the fallback).
  Treat an empty value or `dev` as `0.0.0`, so any signed release is newer. A clean install
  materializes boot.json with the manufactured `0.1.0` default; comparing that re-offered the
  installed version on the first device run (found 2026-12-14).
- **The route check already exists** as a static in `src/time_sync.c` (S47). Expose it
  (`playos_time_has_default_route()`) instead of copying `/proc/net/route` parsing.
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

Both modes report **over `/run/playos/control.sock`**, like `playos-install-worker`:

| Internal message | Body | init turns it into |
|---|---|---|
| `UpdateFetchFetched` | `manifest`, `sig` paths | verification, then `UpdateCheckResult` |
| `UpdateFetchProgress` | `step` (`manifest`/`download`), `percent` | `UpdateProgress` to the shell |
| `UpdateFetchComplete` | `path`, `size` | size/SHA check, rename, `DownloadComplete` |
| `UpdateFetchError` | `reason` | `UpdateError` with the mapped reason |

- `check` fetches `URL` and `URL.sig` into `DIR`. Non-2xx, oversized (>256 KiB), or a redirect to
  `http://` is an error.
- `download` streams into `.part`, emits progress, resumes with `CURLOPT_RESUME_FROM` only when
  the remote length matches the expected size, and never renames — init owns staging.
- Limits: 15 s connect, 300 s total, bundle ≤ 512 MiB, TLS on with the image's
  `/etc/ssl/certs/ca-certificates.crt`.
- Exit codes still matter (a helper that dies without a message must surface as
  `download_failed`), but the messages are the contract.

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
| S23.3-T1 | libcurl + `ca-certificates` in the dev/prod defconfigs; measure the image delta | `refdistro` | 🟢 done (delta: T9) |
| S23.3-T2 | `playos-update-fetch`: check/download, resume, progress over the control socket, limits | `refdistro` | 🟢 done |
| S23.3-T3 | Expose the S47 route check; semver compare with empty/`dev` = 0.0.0 | `init` | 🟢 done |
| S23.3-T4 | Init preconditions: route + clock, distinct reasons | `init` | 🟢 done |
| S23.3-T5 | `CheckForUpdate` + helper lifecycle, socket messages drive the state | `init` | 🟢 done |
| S23.3-T6 | `StartDownload` + staging (.part, space, one bundle, stale cleanup) | `init` | 🟢 done |
| S23.3-T7 | Runtime client helpers + the `stage`→`step` fix at `ipc_handler.c:1108` | `runtime`, `init` | 🟢 done |
| S23.3-T8 | QEMU harness: local HTTP server, happy path, every reason | `refdistro` | 🟢 host harness + rootfs assertion; guest E2E deferred to 23.4 |
| S23.3-T9 | Close-out: STATUS, recipe, result, pins | docs | 🟢 done (init pin `dacb06b`; dev-channel recipe) |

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
8. Insufficient free space returns `insufficient_space` before any bytes are written
   (`statvfs("/data")` with a 16 MiB margin over the bundle size).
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
| PID 1 blocks while the helper runs | the handler returns after spawning; progress arrives as socket messages, and a helper that exits without one becomes `download_failed` |
| A helper message arrives after the shell gave up | init ignores messages whose request id does not match the current fetch |
| Resume corrupts a bundle | resume only when the remote size matches; SHA-256 still decides |
| CA bundle missing in production | S23.3-T1 adds it to both defconfigs and the acceptance test checks TLS on the prod image |
| Reason sprawl between init and shell | one table in this sprint; 23.4 only renders it |

---

## Result (2026-12-08) — T1–T9

Implementation landed across three repositories; T9 closed the pins and the release recipe on
2026-12-13. T8's host harness and rootfs assertion are done; the booted-guest end-to-end moved
to 23.4 and now has a harness (`scripts/qemu-update-e2e.sh`).

### What shipped

- **Helper (`playos-refdistro`)** — `/usr/bin/playos-update-fetch` (`src/playos-update-fetch/`,
  package `br2-external/package/playos-update-fetch/`), selecting `BR2_PACKAGE_LIBCURL` and
  `BR2_PACKAGE_CA_CERTIFICATES`. Modes `check` and `download`; every result is reported over
  `/run/playos/control.sock` as `UpdateFetch*` with a `request_id`. `download` streams into
  `.part`, resumes from the existing partial only when the remote length matches `--size`, and
  never renames. `http://` is refused unless `--allow-http` is passed.
- **Init (`playos-init`)** — `src/update_client.c`: route and S47-clock preconditions
  (`no_network` / `clock_invalid`), signed-manifest verification with the embedded update key,
  channel and version gating, `.part` → `<version>.playosb` staging after SHA-256, one-bundle
  cleanup, and a helper deadline. Messages are matched by `request_id`; a helper that exits
  without a terminal message is given a 300 ms grace before becoming `download_failed`.
  `src/version.c` isolates `MAJOR.MINOR.PATCH` ordering (empty/`dev` = 0.0.0).
- **IPC (`playos-init/ipc/ipc.h`)** — `CheckForUpdate`, `StartDownload`, `UpdateCheckResult`,
  `DownloadComplete`; `UpdateProgress` now carries `"step"`, not `"stage"`.
- **Runtime (`playos-runtime`)** — `playos_trusted_check_update()` and
  `playos_trusted_start_download()` fire-and-forget helpers; results arrive on the registered
  shell listener.

### Why `StartDownload` needs no URL or hash

Sprint 23.4's shell only sends `StartDownload`. After a successful check init caches the signed
`bundle_url`, `bundle_sha256`, `bundle_size` and `version`; `StartDownload` uses that cache when
the message omits a field. This keeps the shell from handling unverified download details.

### Verification so far

- `playos-init`: 9/9 host tests (`ctest`), including the new `version` test.
- `playos-runtime`: 1/1 (`trusted-control`).
- Helper exercised against a local HTTP server with a fake control socket: check, download,
  resume from a pre-seeded `.part`, `insecure_url`, `http_error`, `size_mismatch`, `too_large`.
- `scripts/qemu-update-check.sh` (T8) builds the helper, runs it against a Range-aware HTTP
  server and a `SOCK_SEQPACKET` control-socket stub, and asserts the `UpdateFetch*` messages and
  the downloaded bytes; with `--image` it also asserts the helper, CA bundle and libcurl are in
  the built rootfs. 19/19 checks pass against the built Ally dev rootfs.
- A booted-guest end-to-end (PID 1 responsive during a real download, network-backed check) is
  left to 23.4, which owns the shell flow and the E2E run.

### Image delta (Ally dev, uncompressed)

| Item | Bytes |
|---|---|
| `usr/lib/libcurl.so.4.8.0` | 716 808 |
| `etc/ssl/certs/ca-certificates.crt` | 216 590 |
| `usr/bin/playos-update-fetch` | 18 200 |
| **Total** | **951 598 (~930 KiB)** |

libcurl's remaining NEEDED entries (`libssl`, `libcrypto`, `libz`, `libatomic`) were already in
the image for other packages, so no further broad dependency growth. The squashfs is `gzip`, so
the on-disk delta is smaller than the uncompressed figure.
