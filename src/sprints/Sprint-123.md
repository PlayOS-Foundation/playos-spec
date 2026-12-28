# Sprint 123 — Developer Workbench and Remote Iteration Loop

**Goal:** Turn the separate SDK CLI, `playos-dev` CLI/MCP and devd operations into one
fast developer workbench: watch/rebuild/redeploy, structured bench/profile/crash/log access,
emulator discovery, and MCP parity over the same JSON contract — so a human or agent can
iterate on a game without memorizing SSH/tunnel commands.

**Primary outcome:** a developer or agent can run `playos dev <game> --profile device
--host <ally>` (or desktop) for watch-rebuild-deploy, query `playos profile`/`bench`/`crash`
against a live dev target, and get the same operations through the MCP server with
machine-readable JSON; `playos run --profile emulator` works from a documented/fetched
emulator payload when available.

**Status:** 🟡 Specified (2026-12-28) — implementation not started.

**Sequencing:** After S94 (deploy/run/log loop) and S123 can start alongside S95/S122.
Touches `playos-tools` (SDK CLI + `tools/playos-dev`), `playos-refdistro` (devd/emulator
release asset and CI), `playos-spec` (dev-companion-protocol/sdk docs), `playos-memorymap`.
No new ABI; dev-only functionality.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/docs/sdk.md` § Device deploy/run/log loop,
`playos-tools/tools/playos-dev/playos_dev.py` (commands and `push`/`request` protocol),
`playos-tools/tools/playos-dev/playos_dev_mcp.py`, `playos-tools/tools/playos-dev/tests/`,
`playos-refdistro/src/playos-devd/main.c` (`op_*` dispatch and `devd` doc),
`playos-spec/src/dev-companion-protocol.md`, `playos-tools/sdk/py/playos_cli/{deploy,run,device}.py`,
and [`Sprint-94.md`](Sprint-94.md).

### State of the world (condensed — still authoritative)

- `playos` CLI commands are `templates/new/validate/build/run/deploy/logs/test/doctor/sdk/
  pkg/store/publish`. `run --profile device` builds/deploys/launches the game via devd; `logs`
  fetches `/data/log/game-<id>-stderr.log`; `deploy` handles project or verified `.gpk`.
- `playos-dev` already exposes device operations including `doctor/status/targets/push/
  hotswap/deploy/shot/logs/restart/display/wifi/time/config/games/slots/rollback/discover/
  crashes/perf/stream/input/seq/test/bench/profile/tune/monitor/compare/update/
  device-profile/mcp`. Its MCP server exposes 28 tools. The SDK CLI does not yet expose
  watch mode, profiling, benchmarking, crash triage or device emulator discovery.
- `playos run --profile emulator` requires an external `PLAYOS_REFDISTRO` checkout and
  `output/emulator` image; `build-emulator.sh` is build-only. Emulator images are not in
  the standalone SDK bundle.
- Device deploy/run/log is dev-image only (`/etc/playos/devd.enable`, SSH tunnel/per-boot
  token); production images have no devd/SSH. Hot-swap is for shell/compositor/overlay, not
  arbitrary games; `games_deploy` is atomic `/data/games/<id>` install.
- `playos-dev` has fake-devd unit tests; `playos` CLI tests are stdlib unittest and live in
  `playos-tools/sdk/tests/`. No desktop display is guaranteed in CI.

### Gotchas that will cost hours

- **Do not weaken dev-image gating.** Every remote operation must require a dev target and
  keep the existing SSH/token authentication; never add production endpoints or disable
  token checks for convenience.
- **Keep the JSON contract identical across CLI and MCP.** MCP tools should wrap the same
  request/response schema; do not duplicate divergent logic. One object on stdout, errors
  as structured JSON, no secrets/token printing.
- **Watch mode must debounce and respect lifecycle.** Do not deploy while a game is
  running unless `--replace-running` is explicit; stop on Ctrl-C, clean up child processes,
  and avoid rebuilding when only ignored/build files change.
- **Emulator artifacts are large and versioned.** Verify SHA-256 and channel/version before
  extraction; never trust a bare URL; keep emulator payload out of git and reuse
  `sdk-manifest.json`/release metadata where possible.
- **Do not add blocking or network work to game launch.** Bench/profile/crash wrappers are
  explicit developer actions with timeouts and bounded output; logs remain bounded.
- **Port 22/7788 and device state:** use existing devd transport helpers; do not hardcode
  host IPs or parse human log text when JSON events exist.
- **Hot-swap/shell gotcha:** after shell restart, reattach virtual input before injecting
  controller events; this sprint does not change that behavior.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 123 — Developer Workbench and Remote Iteration Loop.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-123.md and
playos-spec/src/dev-companion-protocol.md; read playos-tools/docs/sdk.md (device loop),
playos-tools/tools/playos-dev/playos_dev.py + playos_dev_mcp.py + tests,
playos-tools/sdk/py/playos_cli/, playos-refdistro/src/playos-devd/main.c and Sprint-94.md.

WORK ISOLATED: implement in playos-tools and playos-refdistro (devd/CI only if needed),
update playos-spec docs; close-out S123-T6 is coordinator-owned. No platform ABI, shell,
compositor or production-image change.

DELIVERABLE: `playos dev` watch/rebuild/redeploy; unified `profile`/`bench`/`crash` wrappers
with JSON output; MCP parity for the new commands; documented/fetchable emulator payload
flow for the SDK; fake-devd/CLI tests and docs/skills updates; no secrets leaked and no
production/dev-gating regressions.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the files above. Commit per task. Run SDK unit tests, playos-dev fake-devd tests,
doc checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **`playos dev <project> --profile desktop|device [--host HOST]`** is a watch-loop
   workbench: initial validate/build/run, filesystem watch with a debounce (default 300 ms,
   bounded build queue), rebuild, and on device deploy/run with explicit
   `--replace-running`; Ctrl-C stops watchers/children cleanly. It reuses existing build
   and deploy/run code paths, not a second implementation.
2. **Structured developer queries:** add `playos profile [--target ...] [--seconds ...]`,
   `playos bench [--target ...] [--duration-ms ...]`, and `playos crash [--json]` (plus
   `playos logs --bundle` if not deferred to S131) as thin wrappers over devd's existing
   `profile`, `bench`, `crashes`, `logs` ops, preserving JSON schemas and requiring a dev
   `--host`. No new devd op is required unless a missing field is proven; any new op goes
   into `dev-companion-protocol.md` first.
3. **MCP parity:** expose the workbench actions through `playos_dev_mcp.py` (device
   select/profile/bench/crash/log/deploy) using the same client helpers and JSON shape;
   document the tool catalog. MCP remains stdio-only and dev-target only.
4. **Emulator payload discovery:** `playos run --profile emulator` resolves an explicitly
   configured `PLAYOS_EMULATOR_IMAGE`/`PLAYOS_REFDISTRO` first; add a verified
   `playos sdk fetch-emulator` (or equivalent documented download command) that takes an
   explicit bundle/URL + SHA-256, verifies it, caches under `~/.cache/playos/emulator`, and
   refuses unverified artifacts. Publishing an emulator asset from release CI is a preferred
   source, but no hosted URL is assumed to exist until the workflow adds it.
5. **Dev-only boundary:** all remote commands check devd capability/`--host`; no production
   image, SSH key handling, or security relaxation is added. Keep existing transport/tunnel
   and token-file behavior.
6. **No platform API/ABI change.** `playos_perf`/game logs are consumed; games do not gain
   new runtime hooks.

---

## Design

### Workbench flow

```text
playos dev my-game --profile device --host 192.168.0.115
  -> validate (manifest) -> build device (musl) -> deploy via devd
  -> launch (or --replace-running) -> logs --follow (bounded)
  -> watch source/assets -> debounce -> rebuild/redeploy
```

MCP uses the same inner functions and emits the same JSON objects to the agent; human CLI
adds concise progress text on stderr only.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Add `dev`/`profile`/`bench`/`crash` commands and emulator fetch/resolution; factor shared device helpers; extend MCP tools; tests in `sdk/tests` and `tools/playos-dev/tests`; docs/skills references; checker tokens. |
| `playos-refdistro` | Optional emulator asset publication in release workflow; devd protocol doc/any verified additive op; CI for any devd changes; no production image change. |
| `playos-spec` | `dev-companion-protocol.md` (if ops/fields added), `sdk.md`, close-out Result/roadmap. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S123-T1 | Implement `playos dev` watch/rebuild/redeploy and shared device helpers; fake-device tests | `playos-tools` | not started |
| S123-T2 | Add `profile`/`bench`/`crash` CLI wrappers over devd with JSON schemas and timeouts | `playos-tools` | not started |
| S123-T3 | Add MCP tool parity and tool-catalog tests; preserve existing MCP tools | `playos-tools` | not started |
| S123-T4 | Add emulator image fetch/verify/cache flow and document release asset publication; support local `PLAYOS_REFDISTRO` fallback | `playos-tools`, `playos-refdistro` | not started |
| S123-T5 | Docs/skills/checker updates; test watch/debounce/error paths and no-secret logging | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S123-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked device/emulator checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos dev <game> --profile desktop` rebuilds once per debounced change and stops
   cleanly on SIGINT; `--profile device --host` deploys/launches/redeploys with
   `--replace-running` behavior covered by fake-device tests.
2. `playos profile`, `playos bench` and `playos crash` return the documented JSON shape
   from a fake devd test and from a live dev Ally (or are explicitly parked if no device);
   no secret/token appears in logs or stdout.
3. MCP exposes the workbench operations and its tests pass; existing 28 tools keep their
   schemas/behavior (or documented additive changes).
4. `playos run --profile emulator` works with explicit local image config; verified fetch
   flow rejects bad SHA/unsafe names and caches a valid payload; release workflow decision
   is recorded (published or parked with reason).
5. CLI/SDK tests, playos-dev fake-devd tests, doc checker, spec checks and mdbook pass.
6. Result records live/fake evidence, emulator/device parked checks and pins.

---

## Test Strategy

- **Host:** fake devd server tests for `dev` watch/debounce, deploy/launch, profile/bench/
  crash JSON, MCP equivalence, emulator fetch verification and error paths.
- **Emulator/QEMU:** real emulator run if an image is available; otherwise record build/fetch
  verification and park runtime.
- **On device (ROG Ally):** run `playos dev` once with a harmless build, `profile`/`bench`/
  `crash` smoke against devd; leave shell/device state clean.
---

## Risks

| Risk | Mitigation |
|---|---|
| Watch loop forks stale processes or deploys during a running game | Single active build lock, debounce, explicit `--replace-running`, cleanup traps and fake-device tests. |
| MCP and CLI schemas diverge | Share helper/request layer; contract tests compare JSON keys/exit codes. |
| Emulator download is unauthenticated/unsafe | Require SHA-256/size validation, HTTPS allowlist, bounded extraction, no auto-execution. |
| Dev-only checks leak to production | Capability/host gating in every command; CI tests assert failure without dev marker/host. |
| Profiling commands slow or block the game | Bounded timeouts, explicit duration caps, stderr progress only; never call from game runtime. |
