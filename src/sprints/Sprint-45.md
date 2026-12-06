# Sprint 45 — Device Farm and CI

**Goal:** Turn the dev companion into a small device farm: discover and label targets, run suites across them from one command, and gate changes in CI on a self-hosted Ally runner.

**Primary outcome:** `playos-dev targets` lists discovered devices with labels; `playos-dev test --all` runs suites in parallel with per-device locks and artifacts; a GitHub Actions self-hosted job runs the same suite on an Ally (and the emulator where available).

**Status:** 🟡 Specified (2026-12-06).

**Sequencing:** Builds on [Sprint 42](Sprint-42.md) (discovery/deploy/screens) and [Sprint 43](Sprint-43.md) (test harness). No kernel change. Touches `playos-tools` (CLI/MCP, runner), `playos-refdistro` (beacon labels, devd visibility), `playos-spec`/`playos-foundation` (CI docs), `.github` workflows in `playos-tools` or `playos-refdistro`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read `playos_dev.py` (`discover` from S42, `test` from S43), the beacon payload,
and the existing `.github/workflows/` in refdistro for runner conventions.

### State of the world (condensed — still authoritative)

- S42 adds a UDP discovery beacon and a local target cache; S43 adds JSON suites and
  `playos-dev test`.
- devd tokens are per-boot and fetched over SSH; there is no long-lived device secret.
- The Ally is the only physical target today; the emulator target can run devd if the
  emulator defconfig enables it (verify; add a dev-only package flag if needed).
- Tests produce screenshots/logs; artifacts must be sanitized (no tokens, no keys).
- There is no queue/lock or parallel runner yet.

### Gotchas that will cost hours

- **One test per device at a time.** Use a lock file or a devd-side lease; two suites
  fighting over input/screenshots produce flaky failures.
- **Do not put device tokens in CI logs/artifacts.** Fetch per boot; redact.
- **Discovery can see non-PlayOS hosts.** Match the `device`/build signature, not just
  an open port.
- **Emulator ≠ Ally.** Label capabilities (input, HDMI, GPU) and skip unsupported steps.
- **Flaky timing.** Retries belong to steps, not the whole suite; record attempts.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 45 — Dev Companion Device Farm and CI.

START HERE: read playos-spec/src/sprints/Sprint-45.md, the S42 discover and S43 test
sections, and playos_dev.py. Verify whether the emulator defconfig includes devd.

DELIVERABLE: `playos-dev targets` (labels/capabilities), per-device locks, `test --all`
with parallel execution and artifacts, a JSON report; a self-hosted GitHub Actions
workflow that runs the suite on the Ally (and emulator when available). No secrets in
logs/artifacts; skip unsupported steps by label.

FIRST ACTIONS: git status; implement target/lock/report, then the workflow, then run a
two-target suite (Ally + emulator) or a queued single-target run.
```

---

## Decisions locked

1. **Targets are discovered devices plus explicit `--host` entries**, stored in
   `~/.config/playos-dev/targets.json` with labels (`ally`, `emulator`, `hdmi`, `input`)
   and last build info.
2. **One suite per device at a time** via a lock file in the cache dir; a second run
   waits or fails fast with `device_busy`.
3. **`test --all` runs suites in parallel per target**, collects artifacts under
   `output/tests/<run>/<target>/`, and writes one JSON report with per-step results.
4. **CI uses a self-hosted runner** labelled `playos-ally`; the workflow runs
   `playos-dev test --suite smoke` and uploads the sanitized report/artifacts.
5. **Emulator is an optional target**; steps declare required capabilities and are
   skipped with a recorded reason.

---

## Design

### CLI

```sh
playos-dev targets [--refresh]
playos-dev test --suite smoke --target ally-1
playos-dev test --all --suite smoke --report /tmp/report.json
```

### Report

```json
{"run":"20261206-101500","targets":{
  "ally-1":{"build":{...},"suite":"smoke","ok":true,
            "steps":[{"name":"home","ok":true,"ms":420}, ...],
            "artifacts":["screenshots/home.png"]}}}
```

### CI

`.github/workflows/device-test.yml` on `[self-hosted, playos-ally]`:
checkout → `playos-dev test --suite smoke` → upload report/screenshots → fail on
non-zero. Manual `workflow_dispatch` plus a nightly schedule.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | targets/locks/report, `test --all`, MCP `dev_targets`/`dev_test`, tests |
| `playos-refdistro` | beacon labels/capabilities; emulator devd flag if needed |
| `playos-spec` | sprint, CI/testing docs, roadmap/SUMMARY |
| `.github` | self-hosted device-test workflow (refdistro or tools) |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S45-T1 | Target cache with labels/capabilities + `targets --refresh` | `playos-tools` | not started |
| S45-T2 | Per-device lock and `device_busy` handling | `playos-tools` | not started |
| S45-T3 | `test --all` parallel runner + JSON report + artifacts | `playos-tools` | not started |
| S45-T4 | Emulator target (devd flag, labels, skip rules) | `playos-refdistro` | not started |
| S45-T5 | Self-hosted CI workflow + sanitized upload | `.github` | not started |
| S45-T6 | On-device/CI acceptance + docs + close-out | device/docs | not started |

---

## Acceptance Criteria (exit)

1. `targets --refresh` finds the Ally and labels it; a non-PlayOS host on the LAN is not listed.
2. A second concurrent suite on the same device returns `device_busy` or waits, never runs concurrently.
3. `test --all` runs Alley and (when present) the emulator, writes one JSON report, and fails the run if any required step fails.
4. The self-hosted workflow completes green on the Ally and uploads only sanitized artifacts (no token/keys/log secrets).
5. Unsupported emulator steps are skipped with a reason, not failed.
6. Host tests pass; production absence unchanged.

---

## Test Strategy

- Host: cache/labels, lock, report schema, skip logic, redaction.
- CI: workflow on the self-hosted runner; artifact inspection for secrets.
- Device: two suites in parallel against one device (must reject), sequential pass, emulator skip.

---

## Risks

| Risk | Mitigation |
|---|---|
| Concurrent suites corrupt input/screenshots | Per-device lock + devd lease |
| CI leaks tokens | Per-boot tokens, redaction, artifact scan |
| Flaky device/network | Step-level retries, capability labels, timeouts |
| Emulator drift | Separate labels; skip rules; test the same suite on both |
| Discovery lists wrong hosts | Match beacon signature/build info |

---

## Result

**Closed:** — (filled at close-out).
