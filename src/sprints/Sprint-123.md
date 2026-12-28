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

**Status:** 🟢 Done (2026-12-28) — workbench watch loop, device queries, MCP parity, emulator fetch/cache and bundle exporter implemented and verified.

**Sequencing:** **Next / order 1** after S122 (done 2026-12-28). Builds on S94
(deploy/run/log loop) and S122 (`check`/test report/CI baseline). Touches `playos-tools`
(SDK CLI + `tools/playos-dev`), `playos-refdistro` (optional emulator bundle packaging +
pins), `playos-skills`, `playos-spec` (docs), `playos-memorymap`. No new ABI; dev-only
functionality.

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

- `playos` CLI commands are `templates/new/validate/check/build/run/deploy/logs/test/ci/
  doctor/sdk/pkg/store/publish`. `run --profile device` builds/deploys/launches the game via
  devd; `logs` fetches `/data/log/game-<id>-stderr.log`; `deploy` handles project or verified
  `.gpk`. `sdk/py/playos_cli/device.py` has a stdlib devd client with push/logs follow but no
  profile/bench/crash wrappers; `deploy.py` has reusable `prepare_project`/`deploy_with_client`
  and `run_device`.
- `playos-dev` already exposes device operations including `doctor/status/targets/push/
  hotswap/deploy/shot/logs/restart/display/wifi/time/config/games/slots/rollback/discover/
  crashes/perf/stream/input/seq/test/bench/profile/tune/monitor/compare/update/
  device-profile/mcp`. Its MCP server exposes 28 tools (`TOOLS` in
  `playos_dev_mcp.py`; stdio JSON-RPC, host/SSH args from the `playos-dev` invocation). The
  SDK CLI does not yet expose watch mode, profiling, benchmarking, crash triage or device
  emulator discovery.
- `playos run --profile emulator` resolves `PLAYOS_REFDISTRO` (and sibling refdistro
  layouts) and needs `scripts/emulator-run.sh` plus `output/emulator/images/{bzImage,
  rootfs.cpio}`; `build-emulator.sh` is build-only. Emulator images are not in the standalone
  SDK bundle, and `output/emulator/images` exists locally from `make emulator-build`.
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
   workbench. Options: required `--profile desktop|device`, `--variant`, `--build-dir`,
   `--debounce-ms` (default 300), `--once` (one iteration then exit), `--max-builds N`
   (stop after N iterations, 0 = unlimited, default 0; includes the initial cycle),
   `--replace-running` (device only), the shared device args (`--host/--direct/--port/
   --token/--token-file/--ssh-*`), and `--json`. It performs an initial validate +
   build + run, then watches project files with polling (~100 ms; stdlib only, no inotify),
   resets a debounce timer on changes and runs one rebuild/relaunch per quiet period
   (single active build queue; changes during a build schedule one follow-up rebuild).
   Ignored paths: `.git`, `build*`/`build-*`, `dist`, `out`, `cmake-build*`, `__pycache__`,
   `*.pyc`, `*.gpk`, `.playos-*`. Desktop: spawn/terminate/relaunch the built binary (same
   `no_display` / `PLAYOS_SDK` behavior as `playos run --profile desktop`). Device: reuse
   `deploy.prepare_project` + `deploy_with_client` + `games_launch` per cycle, never pass
   `replace_running` unless `--replace-running` is set. Build/deploy failures after the
   initial cycle are recorded in `iterations[]` and the loop keeps watching; Ctrl-C/SIGINT
   stops cleanly, terminates desktop children and closes tunnels. Human progress goes to
   stderr. `--json` emits exactly one final object at exit:
   `{"ok": bool, "command": "dev", "profile": ..., "project": ..., "iterations": [{
   "iteration", "ok", "build": {...}, "deploy"?: {...}, "run"?: {...}, "error"?: {...}}],
   "builds": N, "stopped": "once"|"max_builds"|"sigint"|"error"}`; exit `0` iff all
   iterations succeeded, `1` on a failed iteration, `2` usage. Reuses existing build/deploy
   code paths, not a second implementation.
2. **Structured developer queries:** add `playos profile [--target shell|game|overlay|
   game:<id>]... [--seconds S] [--label L] [--out FILE] [--csv FILE]`,
   `playos bench [--duration-ms N] [--target T]`, and `playos crash [--lines N]` (defaults:
   profile 10 s/all targets, bench 2000 ms/shell, crash 200 lines). Each accepts the shared
   device args and `--json`, requires the corresponding devd capability (`profile`/`bench`/
   `crashes`), extends the request timeout beyond the capture duration (duration + 20 s,
   minimum 30 s), and returns every devd result field verbatim plus additive
   `"ok": true` and `"command": "profile"|"bench"|"crash"`; `--out`/`--csv` download the
   profile report files and add `downloaded_json`/`downloaded_csv`. `playos logs` keeps its
   current fields; `logs --bundle` is deferred to S131. No new devd op is required; any new
   op goes into `dev-companion-protocol.md` first.
3. **MCP parity:** expose the workbench actions through `playos_dev_mcp.py` using the same
   client helpers and JSON shape. Add `dev_select` (`{"target": "id|host (optional; default
   last)"}`) which resolves a registered target or explicit host, remembers it in-process
   for subsequent MCP tool calls, and returns `{"ok": true, "command": "select", "target":
   {...}}`. `dev_profile` (`seconds`, `label`, `target`), `dev_bench` (`duration_ms`,
   `target`) and `dev_crashes` (`lines`) return the same additive `ok`/`command` fields as
   the CLI plus their existing tool-specific fields (`dev_profile` keeps inline `report`);
   `dev_logs` and `dev_games` deploy stay their existing schemas and actions. Document the
   tool catalog and CLI↔MCP mapping (`dev_*.md`/`sdk.md`), preserving all existing 28 tool
   names/schemas. MCP remains stdio-only and dev-target only.
4. **Emulator payload discovery:** add `playos sdk fetch-emulator <url|path> --sha256 HEX
   [--version V] [--force] [--json]`. Sources: `https://`, `file://`, an existing local
   archive path, or loopback `http://127.0.0.1`/`localhost` for local tests; other schemes
   are rejected (`invalid_url`, exit 2). Download to a temp file with a bounded size
   (2 GiB), verify SHA-256 before extraction (`checksum_mismatch`, exit 1), and reject
   unverified artifacts. Archives are `.tar.xz`/`.tar.gz`/`.tar` with a payload root
   containing `scripts/emulator-run.sh` and `output/emulator/images/bzImage` +
   `rootfs.cpio`; extraction rejects absolute paths, `..`, symlinks/hardlinks, devices and
   enforces member/size bounds (`invalid_emulator_bundle`/`unsafe_path`, exit 1). Cache
   under `$PLAYOS_EMULATOR_CACHE`, else `$XDG_CACHE_HOME/playos/emulator` or
   `~/.cache/playos/emulator`, as `<version-or-sha12>/` with `meta.json` (`sha256`,
   `version`, `source`, `runner`, `images_dir`) and a `current` pointer file; reuse a
   valid cached entry when `meta.json` matches the requested SHA-256 (unless `--force`).
   `--json` returns `{"ok": true, "command": "sdk fetch-emulator", "version", "sha256",
   "cached": bool, "cache_dir", "runner", "images_dir"}`. `playos run --profile emulator`
   resolves in order: `PLAYOS_EMULATOR_IMAGE` (extracted payload/refdistro-compatible
   directory) → `PLAYOS_REFDISTRO` checkout → cached `current` payload → sibling refdistro;
   it runs `scripts/emulator-run.sh` from that root with `PLAYOS_REFDISTRO` set to it.
   `playos-refdistro` adds a deterministic `scripts/export-emulator-bundle.sh` (stages
   `scripts/emulator-run.sh` + `output/emulator/images/{bzImage,rootfs.cpio}` into the
   fetch-compatible archive + `.sha256`) for manual/CI use. Release-workflow attachment is
   **parked** with reason: release/dev-release workflows build Ally images and do not build
   `output/emulator`; document the manual command until a release job builds the emulator
   target.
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
| `playos-tools` | Add `dev`/`profile`/`bench`/`crash` commands and emulator fetch/resolution; extend `device.py` request timeouts/capability checks; add `dev_select` + MCP parity fields; tests in `sdk/tests` and `tools/playos-dev/tests`; docs/checker tokens. |
| `playos-refdistro` | Add deterministic `scripts/export-emulator-bundle.sh` and document the parked release-attachment decision; pins at close-out; no production image or devd protocol change. |
| `playos-skills` | Update SDK/device-debug references for the workbench commands/MCP catalog and next sprint. |
| `playos-spec` | `testing.md`/protocol cross-references as needed, SDK docs pointer, close-out Result/roadmap. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S123-T1 | Implement `playos dev` watch/rebuild/redeploy and shared device helpers; fake-device tests | `playos-tools` | done |
| S123-T2 | Add `profile`/`bench`/`crash` CLI wrappers over devd with JSON schemas and timeouts | `playos-tools` | done |
| S123-T3 | Add MCP tool parity and tool-catalog tests; preserve existing MCP tools | `playos-tools` | done |
| S123-T4 | Add emulator image fetch/verify/cache flow and document release asset publication; support local `PLAYOS_REFDISTRO` fallback | `playos-tools`, `playos-refdistro` | done |
| S123-T5 | Docs/skills/checker updates; test watch/debounce/error paths and no-secret logging | `playos-tools`, `playos-skills`, `playos-spec` | done |
| S123-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked device/emulator checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos dev <game> --profile desktop` rebuilds once per debounced change and stops
   cleanly on SIGINT; `--profile device --host` deploys/launches/redeploys with explicit
   `--replace-running` behavior; `--once`/`--max-builds`/debounce/ignore rules and the
   final JSON object are covered by fake-SDK/fake-device tests.
2. `playos profile`, `playos bench` and `playos crash` return the documented JSON shape
   from a fake devd test and from a live dev Ally (or are explicitly parked if no device);
   capability gating, duration timeouts, `--out`/`--csv`, and no-token-logging are tested.
3. MCP exposes `dev_select` plus parity fields for profile/bench/crash and its tests pass;
   existing 28 tools keep their names/schemas with additive fields only; the tool catalog
   and CLI↔MCP mapping are documented.
4. `playos sdk fetch-emulator` rejects bad SHA/unsafe archives/URL schemes, caches a valid
   archive, reuses the cache, and `playos run --profile emulator` resolves
   `PLAYOS_EMULATOR_IMAGE`/`PLAYOS_REFDISTRO`/cached payload; `export-emulator-bundle.sh`
   packages a valid fetchable archive; release-workflow attachment is parked with reason.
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

---

## Result

**Closed:** 2026-12-28 — `playos-tools` `5cbdd03` (`workbench.py`, `emulator.py`, CLI
`dev`/`profile`/`bench`/`crash` + `sdk fetch-emulator`, device download/timeout/capability
helpers, MCP `dev_select`/parity, docs/checker/CI/tests), `playos-skills` `2e7d379`
(workbench/MCP references), `playos-refdistro` `a6bd45d`
(`scripts/export-emulator-bundle.sh`), plus this spec close-out; pins/memorymap updated in
close-out.

- **`playos dev`:** required `--profile desktop|device`, `--debounce-ms` (default 300),
  `--once`, `--max-builds`, `--replace-running`, shared device args and `--json` final
  object; polling watcher ignores `.git`/`build*`/`dist`/`out`/`cmake-build*`/
  `__pycache__`/`*.pyc`/`*.gpk`/`.playos-*`; one rebuild per debounced change (including
  changes during the initial build), later build/deploy failures recorded per iteration,
  SIGINT stops cleanly and desktop children are terminated. Tests cover desktop
  once/debounce/SIGINT/child cleanup, later build failure/max-builds, device deploy/launch
  with explicit `replace_running`, and snapshot ignores. Real smoke:
  `playos dev templates/gl-wsi --profile desktop --once --json` under Xvfb built the real
  template and launched the desktop binary (`ok:true`, glibc artifact, pid returned).
- **Structured dev-device queries:** `playos profile` (seconds 1–300, repeatable targets,
  `--label`, `--out`/`--csv`), `playos bench` (100–300000 ms, target), `playos crash`
  (10–500 lines) reuse existing devd ops, require capabilities (`not_a_dev_device`),
  extend request timeouts, return verbatim devd fields plus `ok`/`command`, and never print
  the token. Fake-devd tests cover JSON/downloads/capability gating/usage/no-token. **Live
  Ally `192.168.0.115`:** `crash --lines 20` ok; `bench --duration-ms 500 --target shell`
  ok (`source metrics`, fps_avg 15.3); `profile --seconds 1 --target shell --out/--csv`
  ok (report JSON 3886 B, CSV 151 B downloaded).
- **MCP parity:** `playos_dev_mcp.py` now exposes 29 tools (all 28 existing names/schemas
  preserved); `dev_select` resolves id/host/last, stores the selected target in-process and
  feeds `_connection_params`; `dev_profile`/`dev_bench`/`dev_crashes` return matching
  `ok`/`command` fields (plus existing inline `report` for profile) and `dev_crashes`
  accepts `lines`; `dev_games deploy` adds `ok`/`command`. Tests: `playos-dev` **50/50**
  (5 new MCP/catalog/select/parity tests, stdio `tools/list`). Live MCP stdio against the
  Ally: `dev_select last` + `dev_crashes lines=10` both ok (dmesg 10 lines).
- **Emulator payload flow:** `playos sdk fetch-emulator <url|path> --sha256 HEX
  [--version] [--force]` accepts https/file/local/loopback http, enforces 2 GiB download /
  4 GiB extract / 20000 member bounds, rejects bad checksums, unsafe paths and links
  (`checksum_mismatch`/`unsafe_path`/`invalid_emulator_bundle`), caches under
  `PLAYOS_EMULATOR_CACHE`/`XDG_CACHE_HOME`/`~/.cache` with `meta.json` + `current`, and
  reuses valid entries. `playos run --profile emulator` resolves `PLAYOS_EMULATOR_IMAGE` →
  `PLAYOS_REFDISTRO` → cached `current` → sibling refdistro and reports `emulator_root`.
  Tests cover fetch/cache/reuse/bad SHA/URL/unsafe archives/missing payload and run
  resolution via cache/explicit image. `scripts/export-emulator-bundle.sh` packages
  `output/emulator` into a deterministic fetch-compatible archive; its integration test
  builds a bundle and fetches it successfully.
- **Validation:** SDK tests **121/121** (13 new `test_playos_workbench.py`), `playos-dev`
  **50/50**, `tools/check-sdk-docs.sh` **436 checks / 0 failures**, `playos-skills/scripts/
  check-repo.sh` 0 failures, `check-sprints.sh` 145 docs / 0 failures / 0 warnings,
  `mdbook build` pass (pre-existing S106 HTML-tag warning).
- **Parked checks:** live `playos dev --profile device` watch redeploy on hardware (fake
  devd covers deploy/launch/replacement; live read-only device queries verified above and
  avoid modifying Ally state); real QEMU emulator run with a fetched payload (resolution,
  extraction and fake-runner execution are tested; no emulator image was built for this
  sprint); release-workflow emulator bundle attachment (dev/prod release jobs build Ally
  images only — manual `export-emulator-bundle.sh` documented); `playos-memorymap/
  check-map.sh` retains the pre-existing token-budget failures for `STATUS.md`/`08-gotchas.md`.
