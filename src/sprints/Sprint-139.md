# Sprint 139 — Generated-Game Acceptance Kit

**Goal:** Turn an AI-generated (or human) game into a single verifiable verdict: extend
`playos test` with an **acceptance** tier that runs validate + contract checks + session
build + headless PlayOS session smoke (first frame, `GameStarted`, clean exit) +
screenshot capture + package verify, and emits a deterministic machine report
(`playos-acceptance-v1` nested in `playos-test-report-v1`). Also add bounded host-side
performance profiling parity where it is cheap, or park it explicitly.

**Primary outcome:** `playos test <game> --acceptance [--report FILE] [--json]` (and the
matching `playos mcp` tool from S137) returns one JSON object/report with
`tiers.acceptance` and an `acceptance` step list (`validate`, `check`, `asset_check`
(S130), `build:session`, `session_smoke`, `screenshot`, `package_verify`, optional
`host_profile`) with
`pass`/`fail`/`warn`/`parked`/`skip` statuses and evidence (paths/hashes/log excerpts);
exit `0` only when required steps pass; missing headless display/Weston is reported as
`parked` with `completed: false` rather than a silent pass. Broken-game fixtures fail
with actionable step messages and a `playos report` hint (S131 lands before S139).

**Status:** 🟡 Specified (2027-01-01) — implementation not started.

**Sequencing:** Recommended order in the agent-native track: **S130 (assets/localization)
→ S137 (agent surface) → S138 (recipes + procedural content kit) → S131 (crash/diagnostics)
→ S139 (this sprint)**. S139 consumes the already-landed S130 (`playos asset check`), S137 (`playos session
--screenshot`, `playos explain`/context, MCP `sdk_test` — S139 extends its options), S138
recipe fixtures, and S131 (`playos report` hint). Touches `playos-tools`, `playos-spec` (`testing.md`, report
schema docs, SUMMARY/roadmap), `playos-skills`, `playos-refdistro` (CI/docs only),
`playos-memorymap`. No OS/kernel/image/ABI change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-spec playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/sdk/py/playos_cli/{cli,check,run,session,build,package,delta,ci_init,workbench}.py`,
`sdk/tests/test_playos_check.py`, `test_playos_session.py`, `test_playos_cli.py`,
`playos-tools/docs/{sdk,ci,session,benchmarking,troubleshooting}.md`,
`playos-tools/tools/playos-dev/playos_dev_mcp.py`, `playos-tools/sdk/scripts/build-session.sh`,
`playos-refdistro/scripts/build-host-session.sh`, `playos-spec/src/{testing.md,
desktop-session.md,performance-metrics.md}`, `playos-skills/skills/playos/references/sdk.md`,
and [`Sprint-122.md`](Sprint-122.md), [`Sprint-135.md`](Sprint-135.md),
[`Sprint-137.md`](Sprint-137.md), [`Sprint-138.md`](Sprint-138.md),
[`Sprint-131.md`](Sprint-131.md).

### State of the world (verified 2027-01-01)

- `playos check` runs fixed static checks and returns `playos-test-report-v1` with
  `tiers: {static, build, host, device, …}`; `playos test [dir] [--profile P]...
  [--report FILE] [--runtime] [--json]` runs check + builds profiles and writes the
  deterministic report (`tiers` currently `static`/`build`/`host`/`device`; `--runtime`
  adds an opt-in bounded desktop probe, timeout pass / missing display `parked`).
- S130 (landed 2027-01-01) provides `playos asset check [dir] [--json] [--report FILE]`
  (`sdk/py/playos_cli/asset.py`: `run_asset_check`, `write_report`;
  `playos-asset-check-v1` with `ok`, `findings[]`, `summary`; exit 1 on error findings),
  plus `docs/assets.md`, `templates/raylib-2d-starter/assets/locales/en.json` and
  `playos-samples/sdk-reference/assets/locales/en.json` (live fixtures for the acceptance
  asset step). The SDK suite is 174 tests; `tools/check-sdk-docs.sh` runs 622 checks.
- `playos session` (S135) starts the real compositor/shell/overlay on a parent
  `WAYLAND_DISPLAY` (headless Weston works; software GL acceptable), stages a project
  from `build-session/` and `--launch` sends `LaunchGame`; exit JSON reports pids/exit
  codes. S137 provides `--screenshot FILE` capture (shell/compositor screencopy path) and S131
  provides `playos crash`/`report`. The shell log shows readiness (`entering main loop`, `shell ready notification`), session/
  compositor logs show `GameSurfaceReady`/`GameStarted`/`GameExited`/`SHELL_FOREGROUND`.
- `playos pkg package`/`pkg verify` builds and verifies `.gpk` packages; `playos test
  --report`/`check --report` write reports atomically; `playos ci init` generates GitHub
  Actions workflows. `playos profile`/`bench` are **device-only** (devd) today.
- `tools/playos-dev` has `dev_test`/`dev_compare` suites and baselines for devices; host
  session smoke has no acceptance/unified verdict command yet.
- No GPU is assumed in CI: the session runs under headless Weston + llvmpipe; a machine
  without `weston` cannot run the session tier and must report `parked` honestly.
- The CLI/machine contract (S91/S122/S123/S137) requires `--json` single objects, stable
  exit codes, deterministic reports (no timestamps/durations where avoidable) and bounded
  timeouts; `tools/check-sdk-docs.sh`, `sdk/tests` and `playos-skills/scripts/check-repo.sh`
  must stay green.

### Gotchas that will cost hours

- **Additive report change only.** `playos-test-report-v1` is consumed by S122 tests/docs
  and `--report`; add `tiers.acceptance` and an `acceptance` object (schema
  `playos-acceptance-v1` nested) without changing existing fields/values; keep the report
  deterministic (stable sort, no timestamps; if timings are included, keep them out of
  the deterministic report or mark non-deterministic/excluded).
- **Never fake a pass.** If `WAYLAND_DISPLAY` is unset and no headless Weston is
  available, the `session_smoke`/`screenshot` steps are `parked`/`skip` with
  `completed: false` (or non-zero when `--require-session`/`--strict` is passed). The
  top-level report `ok` must not hide unrun steps; document the semantics and test both.
- **Headless Weston lifecycle.** Auto-start `weston --backend=headless-backend.so` in a
  temp `XDG_RUNTIME_DIR` (set `WAYLAND_DISPLAY`/`XDG_RUNTIME_DIR` for children only),
  wait for the socket, run `playos session` with a bounded `--timeout`, then terminate
  Weston and clean temp dirs in `finally`; never leak processes/sockets, and never touch
  the developer's real `XDG_RUNTIME_DIR`.
- **Timeouts and child cleanup.** Session/game builds can hang; every step needs a
  bounded timeout; `playos session` already kills session then shell/compositor cleanly
  (S135); reuse its teardown and assert no leftover pids; a timeout in a deliberate
  "hang" fixture must produce a `fail`/`timeout` step, not an infinite wait.
- **Screenshot assertions must be honest and portable.** Use S137's capture; at minimum
  require the PNG exists, parses as PNG with the configured output dimensions and
  exceeds a small byte floor; optionally non-blank pixel sanity by decoding PNG headers/
  small IDAT with stdlib (no Pillow). Do **not** do pixel-exact/baseline comparisons in
  v1 (llvmpipe/GPU differ); a future `--screenshot-baseline` may compare bytes/pixels
  tolerant, but default must pass across software/hardware renderers.
- **Fixture scope: no game can hang the suite.** Add tiny fixture projects: a good
  minimal game (e.g. `sdk-reference` or S138 recipe project) and broken ones (no first
  frame, early crash, missing icon/forbidden `/run/playos`, bad manifest). Run them in
  the acceptance tests with short timeouts; skip/park Weston-dependent parts when
  unavailable but always test the step machine/report with fakes.
- **Package step must not pollute the project.** Package into a temp directory (or
  `--out`), verify, delete temp unless `--keep`; never modify project files; respect
  existing package rules (no build dirs/secrets). For projects without `assets/icon.png`
  or packaging prerequisites, report the step failure honestly (do not auto-fix).
- **Host profile/bench parity is optional.** `playos profile`/`bench` target devd; any
  host/session profiling must reuse existing `playos_perf.h`/PERF log parsing
  (`playos-tools/tools/playos-dev`) or be explicitly parked; do not invent metrics.
- **MCP/CLI parity.** S137 (landed before S139) provides the `sdk_test` tool; S139 extends
  its schema with the acceptance options/report fields so MCP and CLI results are
  identical — no duplicated acceptance logic outside the CLI.
- **Docs/checker coupling.** Register new docs/tokens/paths in
  `tools/check-sdk-docs.sh`; update `docs/ci.md`/`docs/sdk.md`/`testing.md` and skills;
  run `python3 -m unittest discover -s sdk/tests`, checker, skills checker,
  `check-sprints.sh`, `mdbook build`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 139 — Generated-Game Acceptance Kit.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-139.md and
Sprint-122/131/135/137/138; playos-tools docs/{sdk,ci,session,benchmarking}.md,
sdk/py/playos_cli/{cli,check,run,session,package,ci_init}.py, sdk/tests/test_playos_*.py,
playos-tools/tools/playos-dev/, playos-spec/src/{testing.md,desktop-session.md}.

WORK ISOLATED: implement in playos-tools (acceptance runner, report extension, CLI/MCP
wiring, fixtures, tests, docs, checker), playos-spec (testing/report docs, SUMMARY/
roadmap), playos-skills; close-out is coordinator-owned. No image/kernel/ABI change.

DELIVERABLE: `playos test <game> --acceptance [--report FILE] [--json]` with deterministic
`playos-acceptance-v1` steps (validate, check, asset_check, build:session, session_smoke,
screenshot, package_verify, optional host_profile), headless-Weston auto-support with honest parked/
skip states and `--require-session`/strict behavior, screenshot sanity checks, broken-game
fixtures, MCP parity via S137, docs/checker/skills updates.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the files above. Commit per task. Run CLI tests, checker, skills checker, spec
checks and mdbook before finishing.
```

---

## Decisions locked

1. **Entry point:** `playos test [dir] --acceptance [--acceptance-timeout S]
   [--screenshot FILE | --screenshot-dir DIR] [--require-session] [--keep]
   [--report FILE] [--json]` (name/signatures may add aliases but must keep existing
   `playos test` fields/flags working). It runs: `validate`/`check` (S122 contract
   checks), `asset_check` (S130 `playos asset check --json` / `asset.run_asset_check`:
   fail the step when `ok` is false or exit code is 1; include finding ids/paths in
   evidence; do not re-implement asset parsing), `build:session` (S135 profile),
   `session_smoke` (headless Weston auto-start
   when no `WAYLAND_DISPLAY`; `playos session <dir> --launch --timeout … --json` with
   positive assertions: shell ready log, `GameStarted`/`GameSurfaceReady`, clean exit/
   `GameExited` or graceful timeout-terminate, exit codes 0), `screenshot` (via S137's
   capture; PNG exists/valid/dimensions/bytes floor), `package_verify` (temp `pkg package`
   + `pkg verify`), optional `host_profile` (only if implemented; otherwise `parked`).
   A `--profile` subset remains supported for build-only `playos test`.
2. **Report contract:** deterministic `playos-acceptance-v1` object nested under
   `acceptance` with `schema`, `ok`, `completed` (bool: all non-optional steps evaluated),
   `steps: [{id, status: pass|fail|warn|parked|skip, message, evidence{…}, parked_reason?}]`,
   `artifacts {screenshot, report, logs}`, `warnings`, `parked`; `tiers.acceptance =
   pass|fail|parked`; existing `playos-test-report-v1` fields unchanged (schema/tiers
   extended additively). `--json` prints the same object; exit 0 only if `ok` (and, with
   `--require-session`, if session/screenshot steps actually ran).
3. **Headless display handling:** if `WAYLAND_DISPLAY` is set use it; else if `weston`
   is found, spawn a private headless Weston (`--backend=headless-backend.so`, temp
   `XDG_RUNTIME_DIR`, `WAYLAND_DISPLAY=wayland-0`) with cleanup; else mark
   `session_smoke`/`screenshot` `parked` with `completed:false` (and fail if
   `--require-session`). Never require a GPU (llvmpipe/software GL acceptable) and never
   commandeer the user's display/runtime dir.
4. **Bounded and safe:** per-step timeouts (configurable, defaults documented), kill
   process groups/session children in `finally`, temp dirs under `tempfile.mkdtemp`,
   no project mutation, no secrets in reports/log excerpts (bounded lines), no network,
   stdout machine contract clean (diagnostics to stderr).
5. **Screenshot checks v1:** real PNG signature + IHDR dimensions equal to session output
   size (parse `PLAYOS_SESSION_SIZE`/`--size` default 1280x720), byte floor (e.g. >1 KB),
   and a bounded stdout/stderr/log excerpt; no pixel-exact baseline comparison by
   default. Optional `--screenshot-baseline` may be added only as tolerant (dimensions/
   pixel similarity) and documented as non-deterministic across renderers.
6. **Fixtures and reporting:** add good and deliberately-broken fixture projects under
   `sdk/tests/` (not shipped templates) so the suite proves pass/fail/parked paths; S131
   provides `playos report`, and a failed acceptance step adds a hint to run it (the CLI
   stays functional if the command is somehow absent).
7. **Optional host profiling:** only implement `playos profile`/`bench` for
   desktop/session if it reuses existing PERF/`playos_perf.h` parsing and is bounded;
   otherwise record a `parked` step/design note. Do not fabricate metrics.
8. **No runtime/ABI/image change:** host tooling + docs/tests only; session/compositor/
   shell/init behavior unchanged (unless a tiny additive log/screenshot hook is strictly
   required and specified in the contract doc).

---

## Design

```text
playos test <game> --acceptance --report r.json --json
  ├─ validate / check            (S122 static + secrets/forbidden runtime)
  ├─ asset_check                 (S130 playos asset check --json; errors fail the step)
  ├─ build:session               (S135 host profile)
  ├─ session_smoke               (headless Weston or parent display; S135 session)
  │     assert: shell ready, GameSurfaceReady/GameStarted, clean exit, exit codes 0
  ├─ screenshot                  (S137 --screenshot; PNG dims/bytes floor)
  ├─ package_verify              (temp .gpk package + verify)
  └─ host_profile                (optional; else parked)
  -> playos-acceptance-v1 {ok, completed, steps[], artifacts, warnings, parked}
     inside playos-test-report-v1 (tiers.acceptance)
```

Step status semantics: `pass` (required step succeeded), `fail` (required step failed or
timed out), `warn` (non-blocking finding), `parked` (could not run in this environment;
`completed:false`), `skip` (not applicable, e.g. packaging disabled). `ok` is false if any
required step fails; with `--require-session`, `parked` session/screenshot also fails.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Acceptance runner/steps + `playos test --acceptance` CLI wiring, headless Weston manager, report extension, fixtures, MCP wiring (with S137), docs (`ci.md`/`sdk.md`/`troubleshooting.md`), `check-sdk-docs.sh`, tests |
| `playos-spec` | `testing.md` acceptance tier + `playos-acceptance-v1` report contract docs, SUMMARY/roadmap |
| `playos-refdistro` | Docs/CI workflow optional (`playos ci init`/CI template mentions acceptance; no image change) |
| `playos-skills` | `references/sdk.md` agent verification loop (`--acceptance` → report → report/crash) |
| `playos-memorymap` | Close-out STATUS/pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S139-T1 | Specify `playos-acceptance-v1` report + step statuses/CLI flags/headless/fixture contract; update `testing.md` + SUMMARY/roadmap | `playos-spec` | not started |
| S139-T2 | Implement acceptance runner steps (`validate`/`check`/`asset_check` via S130 `asset.run_asset_check`/`--json`/`build:session`/`session_smoke`/`screenshot`/`package_verify`) + report extension, bounded timeouts and process cleanup | `playos-tools` | not started |
| S139-T3 | Headless display manager (parent `WAYLAND_DISPLAY` or private headless Weston, temp runtime dir) + honest `parked`/`--require-session` semantics + tests | `playos-tools` | not started |
| S139-T4 | Screenshot validation (stdout path/metadata from S137 capture, PNG IHDR dims/byte floor, bounded evidence) + broken fixture coverage | `playos-tools` | not started |
| S139-T5 | Good/broken fixture projects + end-to-end acceptance evidence (real headless Weston when available, fakes otherwise) + `playos report` failure hint (S131) + optional host profile parity or park note | `playos-tools` | not started |
| S139-T6 | Docs/skills/checker/CI: `docs/ci.md`/`sdk.md`/`troubleshooting.md`, `check-sdk-docs.sh`, `playos-skills`, extend S137 MCP `sdk_test` schema with acceptance options + `playos context`/`explain` entries, optional `ci init` acceptance step | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S139-T7 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked checks (GPU renderer baseline, Ally device acceptance, host profile parity if parked) | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos test <good-fixture> --acceptance --report FILE --json` returns a deterministic
   `playos-acceptance-v1` object (steps `validate`, `check`, `asset_check`,
   `build:session`, `session_smoke`, `screenshot`, `package_verify`, optional
   `host_profile`) with
   `tiers.acceptance` in `playos-test-report-v1`; required steps pass, exit 0; existing
   `playos test`/`check` fields/flags unchanged.
2. With a parent `WAYLAND_DISPLAY` or headless Weston, the session step actually runs:
   logs prove shell ready + `GameSurfaceReady`/`GameStarted` + clean exit; screenshot is
   captured and validated (PNG signature/dims/byte floor) and the path/hash is in
   `artifacts`; no processes/sockets/temp dirs leak after success or failure.
3. Without any Wayland parent/Weston, session/screenshot are reported `parked` with
   `completed:false`; default exit/report does not claim full pass; `--require-session`
   makes the run fail with a clear step message.
4. Broken fixtures fail with actionable step-level messages (missing first frame/hang/
   timeout, crash/early exit, bad manifest/icon/asset, forbidden runtime path, invalid
   package) and non-zero exit; timeouts bound the run.
5. S137 MCP parity exposes the same acceptance option/result (S139 extends `sdk_test`
   schema); the S131 `playos report` hint appears on failure.
6. Docs (`testing.md`, `ci.md`, `sdk.md`, `troubleshooting.md`), `check-sdk-docs.sh`,
   `python3 -m unittest discover -s sdk/tests`, `playos-skills/scripts/check-repo.sh`,
   `check-sprints.sh` and `mdbook build` pass.
7. Result records evidence, limits and parked checks; no OS/kernel/ABI/image change.

---

## Test Strategy

- **Host (Python unittest, stdlib):** step machine + deterministic report schema/golden
  tests with fake session/runtime bins; headless Weston manager lifecycle (temp dirs,
  cleanup, unavailable→parked, `--require-session`); screenshot validator with tiny
  valid/corrupt PNG fixtures; CLI `--json`/exit-code matrix; existing `playos test`
  regression tests.
- **Real session smoke (when available):** headless Weston + `playos session` running a
  good fixture (S138 recipe or `sdk-reference`) with `--launch --acceptance`; record logs/
  screenshot/report; broken fixtures under short timeouts; mark real-run steps parked on
  hosts without Weston (CI documentation in `docs/ci.md`).
- **MCP:** invoke the S137 MCP `sdk_test` tool with acceptance options and assert the
  same JSON.
- **Docs/checker/spec:** `check-sdk-docs.sh`, skills `check-repo.sh`, `check-sprints.sh`,
  `mdbook build`.
- **Device:** not required; device acceptance remains `playos-dev` suites / Ally runs
  (parked).

---

## Risks

| Risk | Mitigation |
|---|---|
| False "ok" when session/screenshot never ran | Explicit `parked`/`completed:false`, `tiers.acceptance`, `--require-session` failure mode, tests for no-display host. |
| Headless Weston process/display leaks | Private temp `XDG_RUNTIME_DIR`, bounded waits/timeouts, `finally` teardown of session + Weston, pid/socket assertions in tests. |
| Brittle screenshot/visual assertions across renderers | Only PNG signature/dimensions/byte-floor (and documented non-deterministic tolerant baseline later); no default pixel compare; record renderer/parent in evidence. |
| Report schema breaks S122 consumers | Additive fields only (`tiers.acceptance`, `acceptance`); golden/regression tests on existing `playos-test-report-v1`; sorted deterministic output. |
| Hanging generated game stalls CI | Per-step timeouts + kill process groups + deliberate hang fixture test; default timeouts documented. |
| MCP/CLI duplication or S137 drift | Implement acceptance in CLI once; MCP wrappers call the same function; cross-sprint coordination note. |
| Docs/checker regressions | Register new docs/tokens/paths in `check-sdk-docs.sh` and update skills in the same change; run all checkers before close-out. |
