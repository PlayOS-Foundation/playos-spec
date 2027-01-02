# Sprint 162 — Diagnostics, Logging and Support Maturity

**Goal:** Make PlayOS supportable in the field: ship the S131 crash report/support bundle and on-device export flow, add log rotation/retention/redaction, provide a health/doctor summary, close the testing gaps (`playos-ctl`, hostname identity, dev-image diagnostic tools), and verify the DRM panic diagnostics.

**Primary outcome:** `playos report`/crash evidence (S131) is available/activated in SDK + image dev tooling and reachable from the device UI (export to USB); `/data/log` logs rotate/retain under caps with secrets redacted; an on-device health/doctor summary reports boot/update/network/storage/service state; `uname -n` reports the hostname (P5), dev images ship the listed diagnostic tools (P6), and a minimal `playos-ctl` (P7) drives launch/status/system-button/terminate/resume for automated lifecycle tests; DRM panic output is verified by a non-photo capture path or QEMU test.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. **Prerequisite: S131 (implementation-ready) must be implemented first or its tasks executed as S162-T1.** Touches `playos-tools`, `playos-init`, `playos-refdistro`, `playos-shell`, `playos-spec`, `playos-memorymap`. Dev-only tools (P6, `playos-ctl` where appropriate) must not ship in production images unless explicitly safe/read-only.

**Sequencing:** Phase 1 of Lane V; depends on S131 (crash report/support bundles) and shipped S100 panic, S123/S135/S137/S139 diagnostics; S161 can use the support bundle in device workflows. Runs before S163 (which relies on diagnostics/security-audit evidence).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-init playos-refdistro playos-shell playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-131.md`, `Sprint-100.md`, `src/testing.md` (P5–P7), `src/security-model.md`; `playos-tools/sdk/py/playos_cli/{report.py,diagnostics.py,workbench.py,device.py,mcp.py}` (or equivalent after S131); `playos-init/src/logging.c`, `net_health.c`, `main.c`; `playos-refdistro/scripts/{security-audit.sh,boot-timeline.sh}`; `playos-shell/src/screen_{system,about,recovery}.c`; `playos-memorymap/STATUS.md` §Parked checks.

### State of the world (condensed — still authoritative)

- **S131 is specified/implementation-ready but unstarted:** its scope is the bounded, deterministic, redacted `playos report <project> --profile desktop|session|device` producing `playos-crash-report-v1` + `.tar.gz`, `playos crash` summary fields and MCP tools; remote upload is parked; it touches `playos-tools`/spec/skills.
- **Logs:** `playos-init/src/logging.c` writes `/run/playos/log/init.log` and `/data/log/init.log` append-only; boot marks persist in `/data/log/boot-marks.log`; compositor/shell/other logs live under `/data/log/*.log` append-only across restarts; no rotation/retention/redaction layer exists today.
- **Testing gaps (testing.md):** P5 `uname -n` reports `(none)` despite `/etc/hostname` and no PlayOS `/etc/os-release` marker; P6 dev images lack `evtest`, `modetest`, `weston-info`, `speaker-test`, `stress-ng`, `perf`, `apitrace`, `piglit`; P7 `playos-ctl` is specified (query-status/launch/terminate/simulate-system-button/send-resume) but unimplemented.
- **Panic:** S100 DRM panic diagnostics exist (kmsg + DRM_PANIC, 30 s window) with a parked physical-panel photo/scanout-capture check.
- **devd/CLI diagnostics:** `playos-dev`/devd already expose status/doctor/logs/crash/bench ops; S131 builds on them; production images exclude devd/SSH.

### Gotchas that will cost hours

- **Never leak secrets/PII into bundles or logs:** redact tokens, keys, email/username, Wi-Fi PSKs, device codes; use counted redaction categories and bounded sizes; no secret values in logs/tests.
- **Logs are append-only across reboots:** rotation must preserve boot boundary evidence and not break `grep -n "entering main loop"`/boot-timeline workflows; prefer rotate-at-size-with-rename and bounded retention.
- **S131 is local-only by design:** do not add cloud upload or network calls; remote ingest stays parked.
- **`playos-ctl` must not widen the security boundary:** it is a local test/control tool; use the existing trusted control socket/permissions and keep it out of game reach; production image policy must be explicit.
- **Dev tools are dev-only:** P6 tools belong in dev images (not production); verify production-build artifact checks still pass.
- **DRM panic capture:** shell screenshots capture rendered shell frames, not DRM scanout/panic plane; use QEMU DRM panic test or a dedicated kmsg/console capture, don't claim panel proof without hardware.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 162 — Diagnostics, Logging and Support Maturity.

START HERE: read playos-spec/src/sprints/Sprint-162.md, Sprint-131.md, testing.md P5–P7, and the logging/devd/CLI/device scripts.

WORK ISOLATED: implement in playos-tools, playos-init, playos-refdistro, playos-shell; close-out S162-T6 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: S131 report/crash flow landed/activated, log rotation/retention/redaction, on-device support export (to USB) and health/doctor summary, P5 hostname + P6 dev tools + minimal P7 playos-ctl, DRM panic verification, docs/spec/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-init status -sb && git -C playos-refdistro status -sb, then read Sprint-131 + logging/testing gaps.
```

---

## Decisions locked

1. **S131 is the canonical diagnostics format:** reuse `playos-crash-report-v1`/the S131 archive layout and redaction rules; S162 adds image/device integration, rotation and UI, not a second format.
2. **Rotation policy:** size- and retention-capped rotation per log (bounded total in `/data/log`), keeping one previous generation and never breaking boot-mark/timeline tooling; redaction happens before writing/export where feasible.
3. **Support export is local-only and user-initiated:** on-device action writes/offers a support bundle to removable storage or existing paths; no network upload; no automatic collection.
4. **P5/P6/P7 scope:** set hostname via init/sysctl `/etc/hostname` so `uname -n` matches; add P6 tools to the dev defconfig/profile only; implement minimal `playos-ctl` against the trusted control surface with explicit production-image policy (dev/test package or guarded path).
5. **DRM panic proof:** verify via QEMU DRM panic/kmsg capture or a documented console capture tool; physical panel proof remains parked/human.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | S131 `playos report`/crash summary + MCP/doc integration (or activate existing), report hint wiring, tests. |
| `playos-init` | Log rotation/retention/redaction helpers for `/data/log`, hostname fix (P5), boot/crash marker alignment with report sources, tests. |
| `playos-refdistro` | Dev-image P6 diagnostic tools, minimal `playos-ctl` packaging/CLI script (P7), QEMU DRM panic/console test, docs/scripts. |
| `playos-shell` | On-device support export entry and health/doctor summary surface (System/About/Recovery), strings follow S166 i18n keys. |
| `playos-spec` | testing.md P5–P7 updates, diagnostics/logging contract notes, Sprint 162 Result. |
| `playos-memorymap` | STATUS parked checks (§S100/S131/P5–P7) and Result pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S162-T1 | Land/activate S131 (`playos report` + crash summary + S137/S139 parity) if not already implemented; wire report hint/verification | `playos-tools` | not started |
| S162-T2 | Log rotation, retention and redaction in init/compositor/shell/game logs; bound `/data/log`; preserve boot marks; tests | `playos-init` | not started |
| S162-T3 | On-device support flow: health/doctor summary + export support bundle to removable storage / recovery path; shell UI + tests | `playos-shell, playos-refdistro` | not started |
| S162-T4 | Close testing gaps: P5 hostname identity (`uname -n`), P6 dev-image diagnostic tools, minimal P7 `playos-ctl` (query-status/launch/terminate/simulate-system-button/send-resume) with policy/tests | `playos-init, playos-refdistro` | not started |
| S162-T5 | DRM panic diagnostics verification: QEMU or console capture test + runbook; record hardware panel check as parked/human | `playos-refdistro` | not started |
| S162-T6 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. S131 `playos report`/crash summary is implemented and callable from the shipped dev tooling/image; output is deterministic, bounded and redacted (tests prove no secrets).
2. `/data/log` has bounded rotation/retention with redaction; boot-mark/timeline workflows still work; log growth is capped.
3. On-device health/doctor summary and user-initiated support export exist (USB/recovery path) and produce a valid bundle; no network upload.
4. `uname -n` returns the configured hostname; dev images include P6 tools (production excludes them); a minimal `playos-ctl` implements the listed commands with tests and documented production-image policy.
5. DRM panic verification has a reproducible test/capture artifact or explicit parked/hardware note; docs/spec/STATUS/Result updated.

## Test Strategy

- **Host:** Go/Python tests for report/redaction/rotation/hostname; `playos-tools` SDK tests/checkers; shell host tests for health/export UI; `bash -n` scripts.
- **QEMU/dev:** boot a dev image and run `playos report` + export flow; QEMU DRM panic/console verification; `playos-ctl` lifecycle script.
- **On device:** panel photo/scanout remains a parked human check; USB export walkthrough recorded when device available.

## Risks

| Risk | Mitigation |
|---|---|
| Secret leakage in bundles/logs | Counted redaction rules + tests with synthetic secrets; bounded archive caps; review exported sample |
| Log rotation breaks timeline tooling | Keep boot marks separate/retained; test timeline output after rotation |
| `playos-ctl` widens attack surface | Use trusted control socket/permissions, keep out of game reach and production unless explicitly guarded; audit checks |
| S131 not landed when S162 starts | S131 is implementation-ready and explicitly prerequisite (S162-T1); land it first |

## Result

Not yet — filled at close-out.
