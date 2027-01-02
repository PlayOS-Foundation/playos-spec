# Sprint 161 — Device QA, CI and Validation Automation

**Goal:** Give the OS one automatable validation spine: an aggregate host-test CI pipeline, scripted input injection (uinput/evdev) for controller/touch/keyboard UI matrices and frame-timing measurement, nightly QEMU boot/pivot/update/install/recovery smoke, on-device Ally smoke via the device-farm/devd path, and shell visual/perf baselines — retiring the largest parked-check backlog.

**Primary outcome:** A root/aggregate CI workflow builds and runs all C host suites on every relevant change; a reusable input-injection harness drives shell/compositor UI in QEMU/headless and records controller/touch/keyboard matrices plus shell frame timings; scheduled QEMU smoke workflows run boot/pivot/update/install/recovery and fail on regressions; the Ally device workflows run a smoke suite when the device is online and skip honestly when offline; shell visual snapshots and perf baselines are committed and compared.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Touches `playos-refdistro` (CI workflows + devd/scripts), `playos-shell`, `playos-compositor`, `playos-tools` (playos dev/test helpers), `playos-spec`, `playos-memorymap`. No OS image behavior change beyond test seams/dev tooling; dev tooling stays out of production images.

**Sequencing:** Phase 1 of Lane V; after/alongside S159–S160 and before the Phase 2/3 sprints that rely on automated UI/input verification (S164–S168). Depends on existing S135 host session, S137/S139 session screenshots, devd input (`playos dev input`), S144 Playwright patterns and existing QEMU scripts/workflows.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-shell playos-compositor playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/testing.md`, `Sprint-131/135/137/139.md`, `Sprint-28/29/35/60/75/119.md` parked checks; `playos-refdistro/.github/workflows/{qemu-build.yml,device-test.yml,device-bench.yml,production-build.yml}`; `playos-refdistro/scripts/{qemu-boot-check.sh,qemu-pivot-check.sh,qemu-install-check.sh,qemu-recovery-check.sh,perf-baseline.sh}`; `playos-dev/playos_dev.py` input command; `playos-shell` session screenshot (`PLAYOS_SHELL_SCREENSHOT`/`session --screenshot`); `playos-memorymap/STATUS.md` §Parked checks.

### State of the world (condensed — still authoritative)

- **No aggregate host-test workflow:** every C repo runs its own `ctest` locally/CI; `playos-refdistro` workflows are image builds (`qemu-build`, `production-build`, `intel-build`, `dev-release`, `release`, `device-test`, `device-bench`, `device-profile`, `license`), image builds manual-only; there is no root workflow.
- **Input injection exists on dev tooling:** `CONFIG_INPUT_UINPUT=y` in the Ally kernel config; `playos-dev input` injects a virtual uinput gamepad (`SOUTH/…/DPAD_*`, axes) and devd has input/games/session ops; S135 `playos session` runs the real compositor/shell/overlay in nested Wayland but does not forward input; earlier S28/29/35/60/119 input/touch/frame-timing checks were parked because injection was unavailable/serialized.
- **Screenshots/perf tools exist:** `playos session --screenshot` (S137), shell SIGUSR1 screencopy, `scripts/perf-baseline.sh`, `device-bench.yml`, QEMU scripts for boot/pivot/install/recovery/update; `testing.md` has no aggregate host CI; QEMU TCG is too slow for FPS thresholds (schema/tooling only).
- **Evidence style:** `tools/playos-dev` MCP/devd gives status/doctor/profile/bench/crash/logs ops; `playos-tools` has `playos test --report`/`playos-test-report-v1`; reuse rather than invent new formats.

### Gotchas that will cost hours

- **No uinput on production images/Ally**: injection is dev/test-only; never add uinput/devd to production images or loosen the production-image artifact checks (`production-build.yml` asserts no debug artifacts).
- **Input injection is serialized** (one device, no parallel injection); design UI matrix tests sequentially per context and isolate gamepad/keyboard/touch injection sessions.
- **Timing tests are not portable to QEMU TCG/softpipe:** record frame-time budgets from headless/session runs or device profiles with explicit thresholds/environment markers; don't gate QEMU on FPS numbers.
- **Screenshots are rendered by shell, not DRM scanout** (S137/S100 limits); visual baselines compare shell frames/session screenshots, not physical panels.
- **Workflows are manual-only today and path filters drift:** when adding aggregate/nightly workflows keep explicit path filters, avoid secret leakage, and make device workflows skip cleanly when the Ally is offline (existing preflight failures).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 161 — Device QA, CI and Validation Automation.

START HERE: read playos-spec/src/sprints/Sprint-161.md, testing.md, parked checks in STATUS.md, then the refdistro workflows/scripts, playos-dev input ops and playos session/screenshot code.

WORK ISOLATED: implement in playos-refdistro (CI, scripts, dev/test seams), playos-shell/compositor (test hooks only if needed) and playos-tools; close-out S161-T7 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: aggregate host-test workflow, reusable input-injection harness driving shell/compositor UI in QEMU/session with matrix + frame-timing capture, nightly QEMU boot/pivot/install/recovery/update smoke, device-farm smoke/skip path, shell visual/perf baselines, and parked-check closure updates.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C playos-shell status -sb && git -C playos-tools status -sb, then read the workflows/scripts and run existing QEMU checks locally where possible.
```

---

## Decisions locked

1. **Test-only tooling stays out of production images:** any uinput/devd/test seam must be gated by build profile or image type; production-build artifact checks remain authoritative.
2. **One aggregate host-test workflow** lives in `playos-refdistro/.github/workflows/` (checkout sibling repos pinned or working tree) and runs the real per-repo host suites — no new root repo/build system.
3. **Input-injection harness contract:** a documented CLI/script (reusing devd/`playos-dev input` or uinput helper) can inject gamepad, keyboard and touch events into QEMU/session, wait for rendered state, capture screenshot/state, and emit deterministic JSON results; used by workflow jobs.
4. **Perf/visual baselines are checked in with environment metadata** (QEMU/headless/device) and never fail on QEMU TCG timing without an explicit expected-env marker.
5. **Parked checks close only with evidence:** each closed parked item links to a workflow run/artifact or script output in Result/STATUS; unverifiable hardware items stay parked.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | New aggregate host-tests workflow; scheduled/nightly QEMU smoke workflow; extend device-test/device-bench skip/empty states; input-injection helper/scripts; QEMU scripts/artifacts; docs. |
| `playos-shell, playos-compositor` | Test-only hooks if needed (deterministic frame/timing log, screenshot/state echo); no production behavior change. |
| `playos-tools` | `playos dev`/test helper integration for the injection/matrix harness if the CLI is the right surface; docs/tests. |
| `playos-spec` | testing.md updates (P1–P7 status, new CI/validation layers), Sprint 161 Result, parked-check status. |
| `playos-memorymap` | STATUS §Parked checks/§Open follow-ups updates and pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S161-T1 | Aggregate host-test CI workflow (checkout sibling repos, build + ctest for init/runtime/platform-api/compositor/shell/marketplace-worker, runtime C tests; path filters + PR/schedule) | `playos-refdistro` | not started |
| S161-T2 | Input-injection harness for QEMU/session (uinput/evdev + devd/`playos-dev` integration): gamepad/keyboard/touch injection, wait-for-state, screenshot, deterministic JSON results; docs | `playos-refdistro, playos-tools` | not started |
| S161-T3 | Automated shell UI matrix + frame-timing measurement using the harness; retire/close S28/29/35/75/119 parked checks with recorded evidence (honest env markers) | `playos-shell, playos-compositor` | not started |
| S161-T4 | Nightly/scheduled QEMU smoke workflow: boot, pivot, install, recovery, update E2E, boot-manager checks; artifacts + failure logs | `playos-refdistro` | not started |
| S161-T5 | Device-farm smoke: scheduled Ally smoke via device-test/device-bench with offline skip + soak script (reboot/update cycles) and result artifact | `playos-refdistro, playos-memorymap` | not started |
| S161-T6 | Shell visual/perf baselines: deterministic screenshots + baseline compare, perf script thresholds/environment metadata; docs | `playos-shell, playos-refdistro` | not started |
| S161-T7 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. An aggregate host-test workflow runs on PR/push (and can be dispatched) and passes building/running all C host suites; failures are visible per repo.
2. An input-injection harness can drive controller, keyboard and touch input into QEMU/session and produce deterministic JSON + screenshots; at least the documented S28/29/35/75/119 matrix items are automated and recorded (or honestly parked with reasons).
3. Scheduled QEMU smoke workflows run boot/pivot/install/recovery/update/boot-manager checks and upload artifacts; a seeded failure produces a failing run.
4. Device workflows skip cleanly when the Ally is offline and run the smoke suite when online (no false failures); soak script and evidence recorded.
5. Shell visual/perf baselines are committed with env metadata; no QEMU-TCG timing false failure; production image artifact checks remain green; docs/spec/STATUS updated.

## Test Strategy

- **Host/CI:** workflow YAML lint/parse, runner-less script dry-runs where possible, aggregate host build/test locally (`RECIPES/01`) and in a dispatched workflow.
- **QEMU/headless:** input-injection matrix + screenshots + frame timing in QEMU/session; nightly QEMU smoke scripts.
- **On device:** scheduled device smoke/soak when Ally online; honest parked status when offline. No production-image behavior changes.

## Risks

| Risk | Mitigation |
|---|---|
| CI workflows too heavy/flaky | Split fast PR aggregate host tests from slower scheduled QEMU/device jobs; cache dependencies; add retries only for infrastructure, not logic |
| Input injection flakiness | Sequential injection, explicit wait-for-state, bounded timeouts, deterministic JSON output and screenshot artifacts |
| Test hooks leak into production | Gate by image/profile and keep production-build artifact assertions; review diffs |
| QEMU timing noise | Env-tagged baselines/thresholds; measure frame timing on supported environment (session/device), keep QEMU for functional asserts |

## Result

Not yet — filled at close-out.
