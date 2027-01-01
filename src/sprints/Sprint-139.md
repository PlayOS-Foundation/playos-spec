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
with actionable step messages and a `playos report` hint when that command exists
(S131 is optional; otherwise `playos explain`/log guidance).

**Status:** ✅ Done (2027-01-01) — implemented (`playos-tools` `7c38800`, `playos-skills`
`5e9cdd3`; see Result). Implementation-ready review completed 2027-01-01.

**Sequencing:** Recommended order in the agent-native track: **S130 (assets/localization)
→ S137 (agent surface) → S138 (recipes + procedural content kit) → S139 (this sprint)
→ optional S131 (crash/diagnostics)**. S139 consumes the landed S130 (`playos asset
check`), S137 (`playos session --screenshot`, `playos explain`/context, MCP `sdk_test` —
S139 extends its options) and S138 recipe fixtures. S131 is optional and **not** required:
the failure hint emits `playos report <dir>` only when that command exists (S131); the
built-in fallback is `playos explain <code>` plus the step message/log excerpt. Touches
`playos-tools`, `playos-spec` (`testing.md`, report schema docs, SUMMARY/roadmap),
`playos-skills`, `playos-refdistro` (CI/docs only), `playos-memorymap`. No
OS/kernel/image/ABI change.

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
  [--report FILE] [--runtime] [--json]` (`cli.py:cmd_test`) runs check + builds profiles
  and writes the deterministic report (`tiers` currently
  `static`/`build`/`host`/`device`; `--runtime` adds an opt-in bounded desktop probe;
  `--profile` is repeatable, default device+desktop). Static failures skip builds.
- S130 (landed 2027-01-01) provides `playos asset check [dir] [--json] [--report FILE]`
  (`sdk/py/playos_cli/asset.py`: `run_asset_check`, `write_report`;
  `playos-asset-check-v1` with `ok`, `findings[]`, `summary`; exit 1 on error findings)
  and `docs/assets.md`. S138 (landed 2027-01-01) adds `templates/raylib-recipe` (valid
  manifest/assets/recipe, fast session build) as the good acceptance fixture and
  `playos asset generate`; the SDK suite is **207 tests**; `tools/check-sdk-docs.sh`
  runs **797 checks**. S137 adds 131 catalogue entries, 9 templates, 16 docs and 18 MCP
  tools (`sdk_test` among them).
- `playos session` (S135) starts the real compositor/shell/overlay on a parent
  `WAYLAND_DISPLAY` (headless Weston works; software GL acceptable), stages a project
  from `build-session/` (including `data/`, S138) and `--launch` sends `LaunchGame`;
  exit JSON reports pids/exit codes. S137 provides `--screenshot FILE
  --screenshot-timeout S`: it waits for shell/game readiness (`async: game started`,
  `GameSurfaceReady` or `GAME_FOREGROUND`), captures via shell `SIGUSR1`, validates PNG
  signature/IHDR, returns `screenshot{path,source_path,width,height,bytes,sha256,
  captured_by}`, then tears the session down (the `--timeout` monitoring loop is skipped
  when `--screenshot` is used). The shell log shows readiness (`entering main loop`,
  `shell ready notification`), session/compositor logs show
  `GameSurfaceReady`/`GameStarted`/`GameExited`/`SHELL_FOREGROUND`. S131 is **optional
  and not implemented** — there is no `playos report` command today (only the device-only
  `playos crash` triage).
- `playos pkg package`/`pkg verify` builds and verifies `.gpk` packages; `playos test
  --report`/`check --report` write reports atomically; `playos ci init` generates GitHub
  Actions workflows. `playos profile`/`bench` are **device-only** (devd) today.
- `tools/playos-dev` has `dev_test`/`dev_compare` suites and baselines for devices; host
  session smoke has no acceptance/unified verdict command yet. The validation
  environment has `weston 13.0.0` (`/usr/bin/weston`) and `sdk/session/` exported, so
  the real headless-Weston acceptance path can be exercised locally.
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
- **Screenshot assertions must be honest and portable.** Use S137's single session run
  (`--launch --screenshot <file> --screenshot-timeout S --json`) for both
  `session_smoke` and `screenshot`; require the PNG exists, parses as PNG with the
  configured output dimensions and exceeds a small byte floor (1 KiB), and use the
  session JSON metadata (sha256/dims/bytes) plus log excerpts. Do **not** do
  pixel-exact/baseline comparisons in v1 (llvmpipe/GPU differ); a future
  `--screenshot-baseline` may compare bytes/pixels tolerant, but default must pass
  across software/hardware renderers. `--screenshot FILE` or `--screenshot-dir DIR`
  preserves the PNG; without either, the PNG lives in the acceptance temp dir and is
  recorded by metadata/path before cleanup (or kept with `--keep`).
- **Fixture scope: no game can hang the suite.** Use `templates/raylib-recipe` (or a
  temp scaffold of it) as the good fixture and add tiny broken fixtures under
  `sdk/tests/fixtures/` (no first frame, early crash, missing icon/unsafe asset,
  forbidden `/run/playos`, bad manifest). Run real fixtures with short timeouts; tests
  must always cover the step machine/report with fake `playos`/session scripts, and
  real headless-Weston runs are conditional (`skipTest`/parked when `weston` is absent).
- **Package step must not pollute the project.** Package into a temp directory (or
  `--out`), verify, delete temp unless `--keep`; never modify project files; respect
  existing package rules (no build dirs/secrets). For projects without `assets/icon.png`
  or packaging prerequisites, report the step failure honestly (do not auto-fix).
- **Host profile/bench parity is optional.** `playos profile`/`bench` target devd; any
  host/session profiling must reuse existing `playos_perf.h`/PERF log parsing
  (`playos-tools/tools/playos-dev`) or be explicitly parked; do not invent metrics.
- **MCP/CLI parity.** S137 provides the `sdk_test` tool (currently 18 tools total);
  S139 extends its schema with the acceptance options and passes them to the same CLI
  `test --acceptance` child so MCP and CLI results are identical — no duplicated
  acceptance logic outside the CLI. No new MCP tool is added, so the tool count stays
  18. S131 is optional: emit `playos report <dir>` hint only when the CLI subcommand
  exists; otherwise emit `playos explain <code>`/log guidance.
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

1. **Entry point and flags:** `playos test [dir] --acceptance [--acceptance-timeout S]
   [--screenshot FILE | --screenshot-dir DIR] [--require-session] [--keep]
   [--report FILE] [--json]`; existing `playos test` flags/fields keep working. With
   `--acceptance`, default profile builds are **none** (acceptance runs its own steps);
   an explicit `--profile P` adds the normal profile builds. Step order:
   `validate`, `check` (both derived from `check.run_check` static checks),
   `asset_check` (S130 `asset.run_asset_check`, fail when `ok` false; findings
   ids/paths in evidence; no re-implementation), `build:session` (S135 profile via
   child CLI), `session_smoke` and `screenshot` (one `playos session <dir> --no-build
   --launch --screenshot <file> --screenshot-timeout <acceptance-timeout> --json`
   child run; `session_smoke` asserts `ok`/`launched`, shell ready + game-start log
   evidence, exit codes 0, and teardown/no leftovers; `screenshot` validates the PNG
   metadata/dimensions/bytes/hash), `package_verify` (temp `pkg package` + `pkg verify`
   in a temp output dir; project untouched), `host_profile` (always `parked` in v1,
   optional; message says host profiling is device-only). `validate`/`check` are
   represented by the existing static check results; a static failure fails
   `validate`/`check`/`asset_check` as applicable and skips dependent build/session
   steps (`skip`, not `fail`).
2. **Report contract:** deterministic `playos-acceptance-v1` object nested under
   `acceptance`: `schema` (`playos-acceptance-v1`), `ok`, `completed`, `steps:
   [{id, status: pass|fail|warn|parked|skip, required, message, evidence{…},
   parked_reason?}]` in fixed order, `artifacts {screenshot, report, logs}`,
   `warnings`, `parked`; `tiers.acceptance = pass|fail|parked` added additively to
   `playos-test-report-v1`; existing fields/values unchanged (no timestamps/durations in
   the report). `completed` is true iff every required step has status `pass`/`warn`/
   `skip` (a `parked` required step or `host_profile` parked does not count as
   complete; `host_profile` is optional and ignored for `completed`). `acceptance.ok`
   is true iff no required step failed (and all required steps ran or were skipped by a
   documented dependency). Top-level `ok`/exit code:
   - all required steps ran and passed (or optional parked only) → `ok:true`, exit 0;
   - any required step `fail` → `ok:false`, exit 1;
   - `session_smoke`/`screenshot` `parked` due no display/Weston: with
     `--require-session` they become `fail` (`ok:false`, exit 1); without it they remain
     `parked`, `completed:false`, `tiers.acceptance="parked"`, `acceptance.ok=true`,
     and the top-level exit is 0 **only** if all other required steps passed — the
     report/tier explicitly does not claim a full pass (`completed:false`,
     `tiers.acceptance:"parked"`). Never report `pass` when steps did not run.
   `--json` prints the same object; `--report FILE` writes it atomically.
3. **Headless display handling:** if `WAYLAND_DISPLAY` is set, use the parent display
   (never touch `XDG_RUNTIME_DIR`); else if `weston` is on `PATH`, start a private
   headless Weston (`weston --backend=headless-backend.so --socket=wayland-0
   --width=1280 --height=720 --idle-time=0`) with a fresh 0700 temp `XDG_RUNTIME_DIR`,
   wait (bounded, default 10 s) for the socket, pass
   `XDG_RUNTIME_DIR`/`WAYLAND_DISPLAY=wayland-0`/temp `PLAYOS_SESSION_ROOT` to the
   session child only, and terminate the Weston process group + remove the temp dir in
   `finally` (no leaked sockets/processes); else `session_smoke`/`screenshot` are
   `parked` with `completed:false` and `parked_reason` (and `--require-session` fails).
   Never require a GPU (llvmpipe/software GL acceptable); never commandeer the user's
   display/runtime dir.
4. **Bounded and safe:** child CLI steps (`build:session`, `session`, `pkg package`,
   `pkg verify`) run in their own process group with timeouts; `--acceptance-timeout S`
   defaults to 60 s and bounds session/screenshot and package steps (build:session gets
   `max(acceptance_timeout, 300)` or the existing `--timeout` semantics; document
   defaults); kill the process group on timeout and convert to a `fail` step with
   `timeout` evidence. Temp dirs via `tempfile.mkdtemp`; no project mutation; bounded
   log excerpts (≤ 40 lines/4 KiB), no secrets, no network; stdout stays clean JSON when
   `--json`.
5. **Screenshot checks v1:** PNG file exists, signature valid, IHDR dimensions equal to
   the session size (default 1280×720, from session JSON `size`/width), `bytes` ≥ 1024,
   and `sha256`/`bytes`/`width`/`height` recorded in evidence; logs contain
   `screenshot requested (SIGUSR1)`/`screenshot -> ... (ok=1)` and game-start evidence.
   `--screenshot FILE` saves there; `--screenshot-dir DIR` saves
   `DIR/acceptance-<game-id>.png`; default saves in the acceptance temp dir and the file
   is removed with temp unless `--keep` (report keeps metadata and original path).
   `--screenshot-baseline` is not implemented in v1.
6. **Fixtures and failure hints:** good fixture = `templates/raylib-recipe` (or a temp
   scaffold of it); broken fixtures under `sdk/tests/fixtures/` cover bad
   manifest/icon/asset/forbidden runtime (static failures), early crash (game exits
   non-zero before first frame), no-first-frame/hang (session launch timeout), and a
   broken package fixture; unit tests use fake `playos`/session/weston scripts to cover
   all statuses and timeouts without a real display, plus one conditional real
   headless-Weston good-fixture run when `weston` exists. Failed steps carry an
   actionable message; add a hint `run "playos report <dir>"` **only if** the `report`
   subcommand is registered (S131); otherwise hint `playos explain <failed step/code>`
   and the bounded log excerpt. Keep the CLI functional with S131 absent.
7. **Optional host profiling:** **parked** in v1 (`host_profile` step `parked`, message
   "host profiling parked: playos profile/bench are device-only; PERF logs require a
   bounded parser sprint"). Do not fabricate metrics; reuse of `playos_perf.h`/PERF
   parsing can be added later without changing the report contract.
8. **No runtime/ABI/image change:** host tooling + docs/tests only; session/compositor/
   shell/init behavior unchanged; no new error codes required beyond existing `usage`
   (any literal `CliError` added must be catalogued in `codes.py`); no `versions.lock`
   change.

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
| `playos-tools` | `sdk/py/playos_cli/acceptance.py` (step machine, headless Weston manager, screenshot/package checks), `cli.py` `test --acceptance` flags/wiring + report extension, `mcp.py` `sdk_test` acceptance options, fixtures under `sdk/tests/fixtures/`, tests (`test_playos_s139.py`), docs (`ci.md`/`sdk.md`/`troubleshooting.md`/`agent-api.md`), `check-sdk-docs.sh` |
| `playos-spec` | `testing.md` acceptance tier + `playos-acceptance-v1` report contract docs, SUMMARY/roadmap |
| `playos-refdistro` | Docs/CI workflow optional (`playos ci init`/CI template mentions acceptance; no image change) |
| `playos-skills` | `references/sdk.md` agent verification loop (`--acceptance` → report → report/crash) |
| `playos-memorymap` | Close-out STATUS/pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S139-T1 | Implement-readiness contract: `playos-acceptance-v1` report/step statuses/CLI flags/headless/fixture/exit semantics in `testing.md`, linked from SUMMARY/roadmap (S130/S137/S138 landed; S131 optional) | `playos-spec` | done (2027-01-01) |
| S139-T2 | Implement acceptance runner steps (`validate`/`check`/`asset_check` via S130 `asset.run_asset_check`/`--json`/`build:session`/`session_smoke`/`screenshot`/`package_verify`) + report extension, bounded timeouts and process cleanup | `playos-tools` | done (2027-01-01) |
| S139-T3 | Headless display manager (parent `WAYLAND_DISPLAY` or private headless Weston, temp runtime dir) + honest `parked`/`--require-session` semantics + tests | `playos-tools` | done (2027-01-01) |
| S139-T4 | Screenshot validation (stdout path/metadata from S137 capture, PNG IHDR dims/byte floor, bounded evidence) + broken fixture coverage | `playos-tools` | done (2027-01-01) |
| S139-T5 | Good (`templates/raylib-recipe`) and broken fixture projects (`sdk/tests/fixtures/`) + fake-driven step tests + conditional real headless-Weston acceptance evidence + conditional `playos report` hint (S131 optional; explain/log fallback) + `host_profile` parked note | `playos-tools` | done (2027-01-01) |
| S139-T6 | Docs/skills/checker/CI: `docs/ci.md`/`sdk.md`/`troubleshooting.md`/`agent-api.md`, `check-sdk-docs.sh`, `playos-skills` `sdk.md` verification loop, extend S137 MCP `sdk_test` schema with acceptance options + `playos context`/`explain` entries (no new tool, stays 18; no new codes expected), optional `ci init` acceptance step | `playos-tools`, `playos-skills`, `playos-spec` | done (2027-01-01) |
| S139-T7 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked checks (GPU renderer baseline, Ally device acceptance, host profile parity if parked) | `playos-spec`, `playos-memorymap` | done (2027-01-01) |

---

## Acceptance Criteria (exit)

1. `playos test <good-fixture> --acceptance --report FILE --json` returns a deterministic
   `playos-acceptance-v1` object (steps `validate`, `check`, `asset_check`,
   `build:session`, `session_smoke`, `screenshot`, `package_verify`, optional parked
   `host_profile`) with `tiers.acceptance` in `playos-test-report-v1`; with a display
   all required steps pass (`completed:true`, `tiers.acceptance:"pass"`, exit 0);
   existing `playos test`/`check` fields/flags unchanged; acceptance mode skips default
   profile builds unless `--profile` is passed.
2. With a parent `WAYLAND_DISPLAY` or headless Weston, the session step actually runs:
   logs prove shell ready + `GameSurfaceReady`/`GameStarted` + clean exit; screenshot is
   captured and validated (PNG signature/dims/byte floor) and the path/hash is in
   `artifacts`; no processes/sockets/temp dirs leak after success or failure.
3. Without any Wayland parent/Weston, session/screenshot are reported `parked` with
   `completed:false`, `tiers.acceptance:"parked"` (no `pass` claim); default exit is 0
   only when the other required steps passed, and `--require-session` turns those steps
   into `fail` with `ok:false` exit 1 and a clear step message. Fake-driven tests cover
   both modes.
4. Broken fixtures fail with actionable step-level messages (missing first frame/hang/
   timeout, crash/early exit, bad manifest/icon/asset, forbidden runtime path, invalid
   package) and non-zero exit; timeouts bound the run.
5. S137 MCP parity exposes the same acceptance options/result via `sdk_test`
   (`acceptance`, `acceptance_timeout`, `screenshot`, `screenshot_dir`,
   `require_session`, `keep`) with 18 tools total; failed steps include the actionable
   message/log excerpt and emit a `playos report` hint only when S131's `report`
   command exists (otherwise `playos explain`/log guidance).
6. Docs (`testing.md`, `ci.md`, `sdk.md`, `troubleshooting.md`), `check-sdk-docs.sh`,
   `python3 -m unittest discover -s sdk/tests`, `playos-skills/scripts/check-repo.sh`,
   `check-sprints.sh` and `mdbook build` pass.
7. Result records evidence, limits and parked checks; no OS/kernel/ABI/image change.

---

## Test Strategy

- **Host (Python unittest, stdlib):** new `sdk/tests/test_playos_s139.py`: step
  machine + deterministic report schema/golden tests with fake `playos`/session/weston
  scripts (no real display needed); headless Weston manager lifecycle (private temp
  `XDG_RUNTIME_DIR`, socket wait, cleanup, unavailable→parked, `--require-session`);
  screenshot validator with tiny valid/corrupt PNG fixtures and dimension/sha/byte floor
  checks; package step in temp dir with no project mutation; CLI `--json`/exit-code
  matrix; MCP `sdk_test` acceptance parity; existing `playos test` regression tests
  stay green.
- **Real session smoke (when available):** headless Weston + `playos test
  templates/raylib-recipe --acceptance --report ... --json`; record logs/screenshot/
  report; broken fixtures under short timeouts; mark real-run steps parked on hosts
  without Weston (CI documentation in `docs/ci.md`).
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
| S131 dependency/optionality | S139 works without S131: emit `playos report` hint only when the command exists; fallback `playos explain` + log excerpt; catalogue any new literal `CliError` code. |
| Existing `playos test` consumers break on acceptance fields | Additive `tiers.acceptance`/`acceptance` only; acceptance mode does not change default `playos test` output; regression tests on `playos-test-report-v1`. |


---

## Result (2027-01-01)

**Implemented.**

- **T1 contract/docs** — `testing.md` § Acceptance tier documents the fixed step order
  (`validate`, `check`, `asset_check`, `build:session`, `session_smoke`, `screenshot`,
  `package_verify`, optional parked `host_profile`), `playos-acceptance-v1` fields,
  `tiers.acceptance`, exit/parked/`--require-session` semantics, private headless Weston
  handling, screenshot/package checks, timeouts and fixtures. S139 was realigned before
  implementation (optional S131 dependency removed; report hint conditional on the
  `report` command existing; single-session screenshot run; explicit `ok`/`completed`
  contract).
- **T2 acceptance runner + report** — new `sdk/py/playos_cli/acceptance.py` and
  `playos test [dir] --acceptance [--acceptance-timeout S] [--screenshot FILE |
  --screenshot-dir DIR] [--require-session] [--keep] [--report FILE] [--json]`
  (`cli.py:cmd_test`). Acceptance mode skips default device/desktop builds (explicit
  `--profile P` still builds them), writes `acceptance` (`playos-acceptance-v1`) and
  `tiers.acceptance` additively into `playos-test-report-v1` while preserving existing
  fields. `validate`/`check` derive from `check.run_check`; `asset_check` calls
  `asset.run_asset_check`; `build:session` runs the CLI child with a temp
  `--build-dir` (no project build-dir mutation); `session_smoke` + `screenshot` come from
  one `playos session <dir> --no-build --build-dir <temp> --launch --screenshot <file>
  --screenshot-timeout <S> --json` child; `package_verify` stages a temp project copy
  (ignoring build dirs/gpk), copies the session artifact to the manifest executable path
  when absent, packages and verifies a temp `.gpk` with the package public key (project
  untouched). `host_profile` is `parked` (optional; device-only `playos profile`/`bench`).
  Child CLI runs use process groups and `--acceptance-timeout` (default 60 s; build uses
  `max(timeout, 300)`), killing the group on timeout and reporting a `fail` step with
  `timeout` evidence. No new error codes/check IDs/tools (catalogue stays 131, MCP stays
  18 tools).
- **T3 headless display manager** — `HeadlessDisplay` in `acceptance.py`: parent
  `WAYLAND_DISPLAY` is used as-is (user runtime dir untouched); otherwise a private
  headless Weston (`--backend=headless-backend.so --socket=wayland-0 --width=1280
  --height=720 --idle-time=0`) starts with a fresh 0700 temp `XDG_RUNTIME_DIR`, bounded
  socket wait, child-only env (`WAYLAND_DISPLAY=wayland-0`, temp `PLAYOS_SESSION_ROOT`)
  and process-group teardown + temp removal in `finally`; missing `weston` yields
  `parked` session/screenshot with `completed:false` and `parked_reason`. Without
  `--require-session` the run exits 0 only when other required steps pass, with
  `tiers.acceptance:"parked"` and no full-pass claim; `--require-session` converts the
  parked steps to `fail` (`--require-session` message suffix, exit 1). Tests cover fake
  Weston lifecycle/cleanup, parent display, missing Weston, Weston startup failure.
- **T4 screenshot validation** — `validate_screenshot` checks PNG signature, IHDR
  length/CRC, dimensions against session `screenshot` metadata, non-zero dims, and a
  1 KiB byte floor; evidence carries `path`, `width`, `height`, `bytes`, `sha256`,
  `source_path`/`captured_by`. Unit tests cover valid/missing/corrupt/wrong-dimension/
  small PNGs and a fake session returning bad PNG bytes; real headless-Weston acceptance
  captured a valid 1280×720 PNG (37,818 B) and validated sha256 against session metadata.
- **T5 fixtures + end-to-end evidence** — added `sdk/tests/fixtures/`: `good` (minimal
  raylib first-frame/lifecycle game), `broken-bad-manifest`, `broken-bad-icon`,
  `broken-forbidden` (forbidden runtime path), `broken-crash` (exits before first
  frame), `broken-no-first-frame` (hangs before presenting). `test_playos_s139.py` adds
  14 tests: fake CLI good path (all required steps pass, project source tree unchanged,
  no build dir left in fixture), parked/`--require-session`, static/broken failures,
  fake crash/bad-package/bad-PNG paths, headless manager lifecycle, screenshot
  validator, MCP `sdk_test` schema + result parity, CLI static-fail/parked paths, and
  conditional real headless-Weston runs: good fixture passes
  (`tiers.acceptance:"pass"`, `completed:true`, 1280×720 screenshot, temp `.gpk`
  verified, project artifact-free) and `broken-crash` fails at `session_smoke` with
  `timed out waiting for GameStarted (game exited before first frame)` while package
  step still verifies. Failure hints use `playos explain`/log guidance because the
  optional S131 `report` command does not exist (the `playos report` hint activates
  automatically if that command is registered). `playos mcp` `sdk_test` now accepts
  `acceptance`, `acceptance_timeout`, `screenshot`, `screenshot_dir`, `require_session`,
  `keep` and returns the same payload (validated with a parity test; 18 tools total).
- **T6 docs/skills/checker** — `docs/sdk.md` (quick reference + test CLI row),
  `docs/ci.md` (acceptance verdict section), `docs/troubleshooting.md` (acceptance
  failure rows), `docs/agent-api.md` (`sdk_test` options), `docs/quickstart.md`,
  `README.md`, `AGENTS.md`; `playos-skills` `SKILL.md` + `references/sdk.md` §6d
  (installed skill refreshed; `check-repo.sh` 0 failures); `check-sdk-docs.sh` required
  files (acceptance.py, `test_playos_s139.py`, fixtures) and doc tokens → **841 checks /
  0 failures** (was 797); no refdistro change needed.
- **T7 close-out** — full SDK unittest suite **221/221** (+14 `test_playos_s139.py`),
  `check-sdk-docs.sh` 841/0, `playos-skills/scripts/check-repo.sh` 0 failures,
  `check-sprints.sh` 154 docs / 0 failures, `mdbook build` OK; no OS/kernel/ABI/image
  change and no `versions.lock` change; no temp acceptance dirs or Weston processes left
  after runs.

**Commits:** `playos-tools` `7c38800` (`tools: generated-game acceptance tier
(playos test --acceptance) and fixtures (S139)`), `playos-skills` `5e9cdd3` (`skills:
document S139 acceptance verification loop`); this spec commit; `playos-memorymap`
STATUS/Pins commit. `playos-refdistro` has no S139 change (`6e02570` was the S138 bundle
staging prune).

**Parked / not verified:**

- Visual pixel-baseline comparison is intentionally not implemented
  (`--screenshot-baseline` is future work; only PNG signature/IHDR/dims/sha/byte floor).
- `host_profile` profiling remains `parked` (host `playos profile`/`bench` parity is
  device-only; no fabricated metrics).
- Device acceptance stays with `playos-dev` suites / ROG Ally runs; S139 host acceptance
  did not add on-device acceptance.
- `playos report <dir>` failure hint remains conditional until optional S131 lands; the
  S139 fallback (`playos explain` + log excerpt) is tested.
- Acceptance reports include runtime artifact paths (temporary session/build/package
  dirs when `--keep` is not used); ordering/fields are deterministic and no timestamps
  are emitted, while paths vary per run.
- Real headless-Weston runs require `weston` + `sdk/session`; CI hosts without them park
  the session/screenshot steps honestly (unit tests cover the step machine with fakes).
