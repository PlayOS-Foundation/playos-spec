# Sprint 45 — Device Farm and CI

**Goal:** Turn the dev companion into a small device farm: discover and label targets, run
suites across them from one command, and gate changes in CI on a self-hosted Ally runner.

**Primary outcome:** `playos-dev targets` lists discovered devices with a stable id, labels
and capabilities; `playos-dev test --all` runs suites in parallel with per-device locks,
per-step timeouts/retries and an aggregate JSON report; a GitHub Actions self-hosted job runs
the smoke suite on the Ally and uploads only sanitized artifacts.

**Status:** 🟡 Implemented — host and Ally verified 2026-12-06; CI runner run pending.

**Sequencing:** Builds on [Sprint 42](Sprint-42.md) (discovery/deploy/screens) and
[Sprint 43](Sprint-43.md) (test harness). No kernel change, no defconfig change. Touches
`playos-tools` (registry, runner, CLI/MCP, tests), `playos-refdistro` (beacon `id`/`caps`,
artifact scanner, workflow), `playos-spec` (this sprint, protocol §5.22, `testing.md`) and
`playos-memorymap` (recipe + STATUS at close-out).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read `playos_dev.py` (`discover_targets`, `run_suite`, `_connect`, `resolve_host`), the
beacon sender in `playos-refdistro/src/playos-devd/main.c`, `suites/*.json`, and
`playos-refdistro/.github/workflows/` for workflow conventions.

### State of the world (verified 2026-12-06 — authoritative)

- `discover_targets()` (S42) listens for up to 3 s, accepts only `v == 1 && device ==
  "PlayOS"`, and caches `{host, port, model, build, ifname, last_seen}` in
  `~/.config/playos-dev/targets.json`. There is no `id`, no label, no capability field and
  no `targets` subcommand. `resolve_host()` returns `--host`, or the newest cache entry for
  `last`.
- The beacon (§5.22) is one UDP datagram to port 7789 per non-loopback IPv4 interface every
  2 s: `v, device, model, build{version,spec,shell}, ip, port, ifname`. It carries no token.
- `run_suite()` is sequential per device, stops at the first failed step, and writes a flat
  report `{suite, target, started, ok, steps[], artifacts}` to
  `output/tests/<stamp>/<host>/report.json`. Steps have no `status`, `reason`, `attempts`,
  timeout or retry. `artifacts` is a directory path, not a list.
- `playos-dev test` requires `--suite` to be a **file path** and connects to the global
  `--host`; there is no `--target`, `--all` or suite-name resolution.
- `Transport` shells `ssh [opts] user@host`; there is no port field. A non-22 SSH port is
  only possible through `--ssh-option`. Each run owns its SSH tunnel (`-N -L`), and a
  `Client` is not thread-safe, so parallel targets need separate transports.
- devd is single-threaded: two suites on one device interleave and corrupt input and
  screenshots. There is no lock anywhere today.
- **The emulator cannot be a target.** `playos_emulator_defconfig` has no
  `BR2_PACKAGE_PLAYOS_DEVD`, no Dropbear and no NIC; `scripts/emulator-run.sh` adds no
  networking. **The QEMU dev image cannot be a target either, without separate work:**
  init deliberately excludes wired NICs from dhcpcd (`-Z eth*`/`-Z en*` in
  `supervisor.c`), and the QEMU kernel config has no `CONFIG_IP_PNP`, so a hostfwd'd guest
  gets no routable address. Both are out of scope here (see Decisions §8).
- The **Ally dev image** has devd (supervised), Dropbear and a reachable wired path. It is
  the only physical target today. `playos_ally_production_defconfig` has no devd.
- `playos-refdistro/.github/workflows/` contains only manual image builds
  (`qemu-build`, `intel-build`, `production-build`, `dev-release`, `release`);
  `playos-tools` has no workflows. There is no self-hosted runner, no device secret and no
  artifact scanner.
- The discovery cache is per user (`$XDG_CONFIG_HOME`), so CI and a developer do not share
  labels/locks.

### Gotchas that will cost hours

- **Lock by device, not by host string or target id.** A second entry for the same Ally
  (`--host` vs beacon, DHCP rename) must collide on the same lock; otherwise two suites
  corrupt the device. Fold aliases into one `device_id` (Decisions §1) and lock on it.
- **`flock` releases itself when the process dies** — do not implement a TTL-only lock that
  can wedge a device after a killed run. `LOCK_EX|LOCK_NB` + a metadata payload is enough;
  a waiting run polls every 0.5 s.
- **The cache is not a device registry for CI.** The runner may start with no cache and
  broadcast may be filtered. CI uses `--host "$PLAYOS_ALLY_HOST"` and lets the runner derive
  the lock key from `status`/`doctor` (fallback `manual-<host>`); `test --all` is the
  interactive farm path.
- **Do not key identity on host, hostname or MAC.** DHCP moves the host, Wi-Fi and Ethernet
  have different MACs, and the build has no `machine-id`. Persist an id on `/data`.
- **Capabilities are observations, not wishes.** `hdmi` cannot be detected reliably; it is a
  label. A missing capability skips a step, never fails it.
- **Parallel means one transport per target.** Sharing a `Client` or its SSH tunnel across
  threads produces interleaved frames and silent hangs.
- **Unknown suite ops stay failures.** Do not silently skip a typo'd `op`; only `requires`
  and `optional` change the outcome.
- **Report compatibility.** `run_suite()` callers and the old flat `report.json` must keep
  working; add fields, do not rename existing ones. The per-target file stays at
  `.../<target>/report.json`.
- **Do not upload logs by default.** `expect_log` details can contain SSIDs and paths; the
  CI upload is report + screenshots only, and the scanner runs before `upload-artifact`.
- **Zero targets is a usage error (exit 2), not a pass.**

---

## Paste-ready agent prompt

```text
You are implementing Sprint 45 — Dev Companion Device Farm and CI.

START HERE: read playos-spec/src/sprints/Sprint-45.md, dev-companion-protocol.md §5.22,
playos_dev.py (discover_targets, run_suite, _connect, resolve_host), suites/*.json and
playos-refdistro/src/playos-devd/main.c (beacon_send).

DELIVERABLE: stable device ids (beacon id + caps, persisted on /data); a targets registry
with labels/caps, add/remove/set and --refresh; a device-level flock with device_busy and
--wait-lock; `test --all` with parallel targets, per-step timeout/retries/requires/optional,
an aggregate report with exit codes; CLI+MCP; a self-hosted Ally workflow with an artifact
scanner. Physical devices only — do not add emulator/QEMU targets.

FIRST ACTIONS: git status; implement id/caps + registry + lock; then the runner/report;
then the workflow; then prove lock contention and a green CI run on the Ally.
```

---

## Decisions locked

1. **Device identity is persisted, not derived.** devd creates
   `/data/config/device-id` (16 lowercase hex, `O_CREAT|O_EXCL`, mode 0644) on first start
   and advertises it as `id` in the beacon and in `status`/`doctor`. The CLI keys the
   registry and the lock on `device_id`. Explicit `targets add --host H` without `--id`
   gets `manual-<host>`; if a beacon target later appears with the same host, the explicit
   entry is folded into the beacon id (host match) and the id is rewritten in place. Two
   different ids on one host is an error, not a second target.
2. **Beacon v1 is extended additively.** It gains `id` (string) and
   `caps` (`{input,drm,audio,network}` booleans). `v` stays `1`; old CLIs ignore extra
   fields, and the new CLI works against an old devd (no `id` → `manual-<host>` with a
   warning). `caps` are computed at send time: `input` = `/dev/uinput` exists, `drm` =
   `/dev/dri/card*`, `audio` = `/dev/snd/controlC*`, `network` = any non-loopback UP
   interface. `hdmi` is **not** advertised; it is a user label.
3. **The registry is a merged view, and user fields win.** `targets.json` records
   `{schema, targets:[{id, host, port, ssh_port, ssh_user, labels[], caps{}, model, build,
   source, last_seen}]}`. `--refresh` updates `host/port/build/model/caps/last_seen` from
   beacons and never deletes explicit entries. User `labels`, `ssh_port`, `ssh_user` and
   cap overrides are preserved. A target matches `requires: [x]` when `caps.x == true` or
   `x` is in `labels`.
4. **One suite per device at a time, via `flock`.** Lock file
   `<config>/locks/<device_id>.lock`, held for the whole target run (connect, steps,
   artifacts). Metadata `{pid, run, host, started}`. A conflict returns `device_busy` with
   the holder; `--wait-lock S` polls every 0.5 s up to S seconds. The OS releases the lock
   on process death; no TTL. Cross-host concurrency is not covered — CI serialises with a
   GitHub `concurrency` group.
5. **Suites are resolved by name or path; steps gain four fields.** Resolution order:
   contains a path separator or exists as a file → use it; else
   `./suites/<name>.json`; else `tools/playos-dev/suites/<name>.json` next to the CLI.
   Step fields added: `timeout_ms` (default 30 000), `retries` (default 0, 250 ms backoff),
   `requires` (cap/label names), `optional` (failure recorded, suite continues). A missing
   `requires` entry produces `status:"skipped", reason:"missing_cap:<x>"`. Unknown `op` is
   a failure unless `optional`. Per-target wall-clock limit 900 000 ms; on timeout the
   transport is closed and the target is `failed` with `reason:"timeout"`.
6. **`test --all` runs targets in parallel, one worker per target.** Thread pool bounded by
   `--jobs` (default `min(4, targets)`), each worker owning its `Transport`/`Client`. Lock
   acquisition happens before connecting. `--fail-fast` stops starting new targets after the
   first failure; in-flight targets finish. Aggregate report and per-target reports are
   written under `output/tests/<run-id>/`, where `run-id` is
   `%Y%m%d-%H%M%S-<4 hex>`. Exit codes: `0` all targets passed (skips allowed), `1` any
   target failed/errored/busy, `2` usage error or zero targets.
7. **Artifacts are report + screenshots; redaction is enforced.** The token is fetched
   inside the transport and never enters a target record or report. `redact()` replaces
   keys matching `token|secret|password|passphrase|key` and the string
   `/run/playos/devd.token`. `expect_log` details are truncated to 5 lines. CI uploads
   `output/tests/<run>/report.json` and `**/screenshots/*.png` only; `--include-logs`
   exists for a human and is not used in CI. `scripts/scan-artifacts.sh` fails on a file
   named `*.token`/`devd.token` or content matching `-----BEGIN .*PRIVATE KEY-----` or
   `/run/playos/devd\.token`, and runs before upload.
8. **Scope is physical devices.** The emulator and QEMU targets are deferred: the emulator
   is minimal by design (no devd/Dropbear/NIC), and QEMU needs a wired-DHCP decision
   (init excludes `eth*`) plus `CONFIG_IP_PNP` or a devd transport that does not use SSH
   port 22. Enabling either is its own sprint/ADR, not a defconfig flag.

---

## Design

### CLI

```sh
# registry
playos-dev targets [--refresh] [--json]
playos-dev targets add --host H [--id ID] [--label L]... [--ssh-port P] [--ssh-user U]
playos-dev targets remove ID
playos-dev targets set ID [--label L]... [--ssh-port P] [--ssh-user U]

# suites
playos-dev test --suite smoke                       # last target (compat)
playos-dev --host H test --suite smoke              # one device, no registry
playos-dev test --suite smoke --target ally-1a2b3c4d
playos-dev test --all --suite smoke --jobs 2 --report /tmp/report.json
playos-dev test --all --suite smoke --fail-fast --wait-lock 60
```

`--suite` accepts `smoke`, `smoke.json`, `./suites/smoke.json` or any path.

### Suite step schema

```json
{"op":"seq","steps":[{"button":"SOUTH"}],"settle_ms":300,
 "requires":["input"],"timeout_ms":5000,"retries":1,"optional":false}
```

Existing ops keep their semantics: `attach`, `destroy`, `restart_shell`, `seq`, `wait`,
`launch`, `terminate`, `expect_game`, `expect_display`, `expect_log`, `screenshot`,
`bench`. `screenshot` writes to `<target-dir>/screenshots/`, and `artifacts` in the report
lists those paths relative to the target directory.

### Report (aggregate)

```json
{
  "schema": 1,
  "run": "20261206-101500-7c1e",
  "started": "2026-12-06T10:15:00Z",
  "finished": "2026-12-06T10:17:12Z",
  "ok": false,
  "jobs": 2,
  "targets": {
    "ally-1a2b3c4d": {
      "host": "192.168.0.115",
      "suite": "smoke",
      "status": "failed",
      "ok": false,
      "build": {"version": "dev", "spec": "…", "shell": "…"},
      "labels": ["ally", "hdmi"],
      "caps": {"input": true, "drm": true, "audio": true, "network": true},
      "started": "2026-12-06T10:15:01Z",
      "finished": "2026-12-06T10:17:10Z",
      "steps": [
        {"name": "screenshot:home", "status": "passed", "attempts": 1,
         "ms": 420, "detail": {}},
        {"name": "bench", "status": "failed", "attempts": 2,
         "reason": "fps 3.9 < 5", "ms": 2010, "detail": {"fps_avg": 3.9}}
      ],
      "artifacts": ["screenshots/home.png"],
      "report": "targets/ally-1a2b3c4d/report.json"
    }
  }
}
```

Per-target `status` is `passed | failed | skipped | busy | error`. The legacy flat report
keeps `{suite,target,started,ok,steps,artifacts}` and is written to
`output/tests/<run>/<id>/report.json`; new fields are additive.

### Lock file

```
path: ~/.config/playos-dev/locks/<device_id>.lock
body: {"pid":1234,"run":"20261206-101500-7c1e","host":"192.168.0.115","started":...}
mode: held with fcntl.flock(LOCK_EX|LOCK_NB); released on close/exit
```

### CI — `playos-refdistro/.github/workflows/device-test.yml`

```yaml
on:
  workflow_dispatch:
  schedule: [{cron: "17 3 * * *"}]
concurrency: {group: playos-device-ally, cancel-in-progress: false}
jobs:
  device-test:
    runs-on: [self-hosted, linux, x64, playos-ally]
    timeout-minutes: 30
```

Steps: checkout `playos-tools` (and `playos-refdistro` as a sibling, for paths and the
scanner); preflight `playos_dev.py --host "$PLAYOS_ALLY_HOST" doctor`; run
`test --suite smoke --report output/ci-report.json` from `playos-tools/tools/playos-dev`;
`scripts/scan-artifacts.sh`; upload the report and screenshots. The workflow fails on a
non-zero run. `PLAYOS_ALLY_HOST` is a repository variable; the runner owns the SSH key.
Discovery is not required in CI.

### MCP

Add `dev_targets {refresh:bool}`; extend `dev_test` with
`{suite, target, all, jobs, report, wait_lock}`. The MCP process may be bound to one host
at startup, so `dev_targets`/`test --all` construct a client per target instead of reusing
the bound one. `dev_discover` stays.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | devd `device-id` + beacon `id`/`caps` + `status` fields; artifact scanner; `device-test.yml` |
| `playos-tools` | registry/labels/caps, flock, suite resolver, parallel runner, report/exit codes, CLI/MCP, tests |
| `playos-spec` | this sprint, protocol §5.22 (`id`,`caps`), `testing.md` layer 6/CI note |
| `playos-memorymap` | recipe for the farm + STATUS row at close-out |

No defconfig change. `playos_ally_production_defconfig` stays without devd.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S45-T1 | devd `device-id` persistence, beacon `id`/`caps`, `status` exposure; protocol §5.22 | `playos-refdistro`, `playos-spec` | done |
| S45-T2 | Registry: merge/fold, labels/caps, `targets --refresh/add/remove/set`, `--json`, `ssh_port` plumbing into `Transport`; tests | `playos-tools` | done |
| S45-T3 | Device flock (`device_busy`, `--wait-lock`), stale-release test | `playos-tools` | done |
| S45-T4 | Suite resolver + step `timeout_ms`/`retries`/`requires`/`optional`; skip/retry tests | `playos-tools` | done |
| S45-T5 | Parallel `test --all`, aggregate/per-target report, exit codes, `--fail-fast`; fake-transport tests | `playos-tools` | done |
| S45-T6 | CLI/MCP (`dev_targets`, extended `dev_test`), redaction + artifacts, docs | `playos-tools`, `playos-spec` | done |
| S45-T7 | `scan-artifacts.sh`, `device-test.yml`, runner prerequisites in `testing.md` | `playos-refdistro`, `playos-spec` | done |
| S45-T8 | Close-out: live lock contention, green workflow run, recipe, STATUS, pins | device/docs | done |

---

## Acceptance Criteria (exit)

1. `targets --refresh` lists the Ally with a stable `id`, model, build, labels and caps; a
   non-PlayOS UDP sender is ignored; explicit entries survive a refresh; a same-host alias
   folds into one id.
2. A second suite on the same device fails fast with `device_busy` (or waits with
   `--wait-lock`) and never runs concurrently; after the holder exits, the next run acquires
   immediately without manual cleanup.
3. `test --all` runs every registered target in parallel, writes one aggregate report and
   per-target reports, and exits `0` only when all targets pass or skip; multi-target
   ordering/aggregation is covered by host tests with a fake transport (the farm has one
   physical device today).
4. The self-hosted workflow completes green on the Ally for `smoke`, uploads only the
   report and screenshots, and the scanner rejects a synthetic `*.token`/PEM file.
5. A step whose `requires` is absent is `skipped` with `missing_cap:<x>`; an `optional` step
   that fails is recorded but does not fail the target.
6. `timeout_ms` and `retries` are enforced: a hung op fails with `reason:"timeout"` within
   the limit, and attempts are recorded.
7. Host tests pass; legacy flat reports still load; the production defconfig still has no
   devd.

---

## Test Strategy

- **Host (new `tests/test_farm.py`, fake `Client`/`Transport`):** beacon merge and alias
  folding; labels/caps overrides; `requires` skip and `optional`; retry attempts and
  timeout; lock contention with two threads and re-acquire after release; suite-name
  resolution; aggregate schema, per-target files and exit codes; redaction and the artifact
  scanner; zero-target usage error.
- **Device:** one suite green; two concurrent suites → one `device_busy`; `--wait-lock`
  acquires after the first; `test --host` (no registry) works.
- **CI:** run the workflow twice; inspect the artifact zip for tokens/PEMs; confirm the
  concurrency group prevents overlap.
- Not tested: emulator/QEMU targets (out of scope, Decisions §8).

---

## Risks

| Risk | Mitigation |
|---|---|
| Concurrent suites corrupt input/screenshots | Device-level flock + `device_busy`; CI concurrency group |
| Alias creates two locks for one device | Fold by host into one `device_id`; conflict is an error |
| Killed run wedges the device | `flock` released by the kernel; no TTL lock |
| CI leaks tokens or SSIDs | Token never in reports; report+screenshots only; scanner before upload |
| Flaky device/network | Step-level retries/timeouts; caps/labels; per-target isolation |
| Discovery blocked from the runner | CI uses `--host`, not discovery |
| Scope creep into QEMU/emulator | Explicitly deferred with the blockers recorded (Decisions §8) |

---

## Result

**Implemented 2026-12-06; one verification open.**

- **devd:** `/data/config/device-id` created on first start (16 hex, atomic write);
  beacon and `status`/`doctor` carry `id` and `caps`; host tests cover creation,
  persistence and corrupt-file regeneration.
- **Registry:** merge keeps user labels/`ssh_port`/cap overrides; an explicit alias adopts
  a beacon id by host; two real ids on one host are rejected.
- **Locking:** `DeviceLock` uses `flock` on `<config>/locks/<id>.lock`; a conflict returns
  `device_busy` with the holder, `--wait-lock` polls at 0.5 s, and the kernel releases the
  lock if the process dies.
- **Runner:** suite names resolve from `./suites` and the tool's `suites/`; steps support
  `timeout_ms`, `retries`, `requires`, `optional`; `test --all` runs targets in parallel
  with one transport per target; aggregate + per-target reports; exit `0/1/2`.
- **CI:** `playos-refdistro/.github/workflows/device-test.yml` (self-hosted `playos-ally`,
  manual + nightly, `concurrency` group) and `scripts/scan-artifacts.sh` (token files, PEM
  keys). The scanner was exercised with a synthetic token file and fails as intended.

**Evidence**

- Host: `devd-util` ctest 1/1; `playos-dev` 24 unit tests (9 existing + 15 farm) pass.
- Ally (dev image, S45 devd bind-mounted): beacon reports
  `id=9c2b20e8a3517029`, `caps={audio,drm,input,network}`; `targets --refresh` folds the
  old host-only alias into that id; `smoke` passes (screenshot + 8 fps bench + log check)
  in ~1 s; two concurrent runs → one `device_busy` with holder metadata; `--wait-lock 15`
  acquired after the holder and passed; a `requires:["hdmi"]` step was skipped with
  `missing_cap:hdmi`.
- MCP: `dev_targets` returns the live registry; `dev_test` accepts `target`/`all`.

**CI:** workflow run `47635048701` on the self-hosted `playos-ally` runner passed
(preflight, smoke, scan, upload). The uploaded artifact contained only the aggregate report,
the per-target report and `home.png`; `scan-artifacts.sh` reported clean. The runner is
repo-level with labels `self-hosted, Linux, X64, playos-ally`; `PLAYOS_ALLY_HOST` is a
repository variable and the workflow builds its own `known_hosts`.

**Closed:** the workflow passed on the self-hosted runner and a rebuilt dev USB image
(`output/ally/images/playos-ally-dev-usb.img`) carries the S45 devd — the binary inside
`rootfs.squashfs` hashes identically to the Buildroot target and contains the device-id
code. No runtime bind-mount is needed after installing that image.
