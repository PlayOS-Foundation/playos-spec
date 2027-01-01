# Sprint 131 — Crash Reporting, Diagnostics and Support Bundles

**Goal:** Optional follow-up. Make game failures diagnosable by humans and AI agents without
manual SSH archaeology: a bounded, deterministic, redacted support-bundle command
(`playos report`), structured crash evidence from the existing device `playos crash`
triage, an additive crash summary on failed device runs, and S137/S139 parity
(`sdk_crash`/`sdk_report` MCP tools, catalogue/context entries, and the `playos report`
failure hint). Remote upload is explicitly **parked** in v1; the default and only path is
local-only.

**Primary outcome:** `playos report <project> --profile desktop|session|device [--out
FILE] [--json]` writes a deterministic `.tar.gz` support bundle (manifest/lock/SDK/build
metadata, bounded redacted logs, session/device status/crash evidence, optional perf
snapshot) and returns a deterministic `playos-crash-report-v1` JSON summary with sources,
observed evidence, redaction counts, warnings and parked/missing sources. `playos crash`
keeps its devd fields and adds the same structured summary/hint; `playos run --profile
device` adds `crash_summary`/`report_hint` when crash evidence is observed. No secrets/PII
leak; no fabricated causes; no network or production image changes.

**Status:** 🟡 Specified (2026-12-28; updated 2027-01-01 for the agent-native track) — implementation-ready (reviewed 2027-01-01 after S139 landed; realigned 2027-01-01 after S144 — web-only, no SDK/playos-tools facts changed); implementation not started, start with S131-T1; decisions below are locked.

**Sequencing:** S130, S137, S138 and S139 are **done (2027-01-01)**; S131 is the remaining
optional SDK/agent-native follow-up. Earlier drafts placed S131 before S139; S139 already
landed with a conditional `playos report` hint (`acceptance.py` checks for `cmd_report`),
so S131 implementation **activates** that hint and updates the S139 test/docs that expected
the explain fallback. S131 consumes S94 (deploy/run/log), S122 (test/report framework),
S123 (workbench/CLI-MCP), S135 (session logs/roots) and S139 (acceptance reports); reuses
existing devd crash/log/status/doctor/download/bench ops. Touches `playos-tools`,
`playos-spec`, `playos-skills`, `playos-memorymap`; no `playos-refdistro`/`playos-init`/
`playos-runtime`/`playos-platform-api`/`playos-cloud` code change is expected (devd ops and
the crash marker already exist).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-platform-api playos-spec playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/sprints/Sprint-131.md`; `playos-spec/src/dev-companion-protocol.md`
and `security-model.md`; `playos-tools/docs/{sdk,ci,troubleshooting,agent-api,recipes,session}.md`;
`playos-tools/sdk/py/playos_cli/{cli,workbench,device,deploy,acceptance,codes,context,mcp,sdk_info}.py`;
`playos-tools/sdk/tests/test_playos_workbench.py`, `test_playos_device.py`,
`test_playos_agent.py`, `test_playos_s139.py`;
`playos-tools/tools/playos-dev/playos_dev.py` / `playos_dev_mcp.py`;
`playos-refdistro/src/playos-devd/main.c` (`crashes`, `logs`, `download`, `status`, `doctor`,
`bench`); `playos-platform-api/include/playos/playos_logging.h` +
`src/playos_logging.c` (`playos_log_crash_marker`); [`Sprint-63.md`](Sprint-63.md),
[`Sprint-94.md`](Sprint-94.md), [`Sprint-123.md`](Sprint-123.md),
[`Sprint-135.md`](Sprint-135.md), [`Sprint-137.md`](Sprint-137.md),
[`Sprint-139.md`](Sprint-139.md).

### State of the world (verified 2027-01-01, after S139)

- `playos` CLI has **26 subcommands** (`asset,auth,bench,build,check,ci,context,crash,
  deploy,dev,doctor,explain,lock,logs,mcp,new,pkg,profile,publish,run,sdk,session,store,
  templates,test,validate`), stdlib Python 3, `--json` single-object contract and stable
  exit codes. S131 adds the **27th** command `report`; an existing `playos crash` command
  already performs device-only devd `crashes` triage (`--lines 10..500`, default 200;
  device args `--host/--direct/--port/--token/--token-file/--ssh-user/--ssh-port`; adds
  `ok`/`command:"crash"` to the verbatim devd result). `playos report` does **not** exist
  yet; `playos report` is the new command.
- S137 surface: `codes.py` has **131** entries (114 error + 9 check + 8 asset-finding,
  drift-tested); `context.py` has **9 templates, 16 docs, 10 limits**; `mcp.py` has **18**
  tools (`sdk_test` includes S139 acceptance options); `playos explain`/`context.json`
  and `docs/agent-api.md` are the catalogue/contract. S131 adds `sdk_crash`/`sdk_report`
  (**20 tools**), the `report` command, one new error code (+ new doc) and updates the
  hard-coded counts/tests.
- S138/S139: `playos test --acceptance` (`sdk/py/playos_cli/acceptance.py`) emits
  `playos-acceptance-v1` with failure warnings. It already contains the conditional hint
  `hasattr(cli_mod, "cmd_report")`: once S131 adds `cmd_report`, failed acceptance steps
  warn to run `playos report <project>`. `test_playos_s139.py
  ::test_failure_hint_without_report_command` currently expects the `playos explain`
  fallback and must be updated to expect the `playos report` hint (or a renamed test).
- `playos crash` device payload today (via `workbench.device_crashes`): `ok`, `command:
  "crash"`, `dmesg`, `dmesg_available`, `coredumps` (`name/size/mtime`), `context`
  (`shell`/`compositor`/`init` log tails), plus `_wrap_result` fields. Existing tests
  assert `ok`, `command`, `dmesg` and the `crashes` request; S131 must keep those fields.
- Devd existing ops usable without protocol changes: `status`, `doctor`, `crashes`,
  `logs` (`source: game`, `game_id`, lines), `download` allow-list includes `log/` (so
  `log/crash_marker` is readable), `bench` (`duration_ms`), `profile`. `playos-dev` CLI/MCP
  wraps these; `playos-dev logs game:<id>` is device-only.
- Logs/crash evidence: games log to stderr (`/data/log/game-<id>-stderr.log`); libplayos
  `playos_log_crash_marker()` appends `CRASH: <reason>` / `PLAYOS_DATA_DIR/log/crash_marker`
  and stderr `[CRASH] <reason>`. Session logs live at `$PLAYOS_SESSION_ROOT/data/log/
  {session,compositor,shell}.log` and `game-<id>-stderr.log` (S135); `playos session --json`
  gives roots/pids; S139 keeps session logs in temp only with `--keep`.
- `playos run --profile device` (S94) deploys, launches and follows logs for `--timeout`
  seconds (`deploy.run_device` returns `ok`, `id`, `deployed`, `launch`, `log_tail`,
  `timed_out`; exit code stays 0 unless launch/deploy fails). It does not query devd
  `crashes` after the tail.
- S130/S138/S139 validation: `tools/check-sdk-docs.sh` is **841 checks / 0 failures**; SDK
  unittest suite is **221/221**; `playos-skills/scripts/check-repo.sh` is 0 failures;
  `check-sprints.sh` passes; `mdbook build` passes.
- Redaction/safety boundary: S131 is host tooling; no production crash upload, no new
  production endpoints, no SSH/Keycloak tokens in bundles. Devd ops stay dev-image only.

### Gotchas that will cost hours

- **`playos crash` already exists — extend additively.** Keep its current request/args and
  fields (`ok`, `command:"crash"`, `dmesg`, `dmesg_available`, `coredumps`, `context`,
  device args, `--lines 10..500`); add the `playos-crash-report-v1` summary fields
  (`schema`, `profile`, `sources`, `observed`, `redactions`, `warnings`, `parked`,
  `report_hint`). Do not break `test_playos_workbench.py` assertions or rename fields.
- **`playos report` must not collide with existing `--report` options.** Existing
  `check --report FILE` / `asset check --report FILE` / `test --report FILE` write JSON
  reports; the new subcommand is `playos report <project>` with `--out FILE` for the
  archive. Do not reuse `report_write_failed` semantics blindly; add
  `support_bundle_failed` for archive write/creation failures and catalogue it.
- **Counts and tests are hard-coded.** Adding `report` changes `context.COMMANDS` 26→27,
  `DOC_INFO` 16→17 (new `docs/diagnostics.md`), `codes.py` 131→132, MCP tools 18→20 and
  possibly context limits 10→11. Update `test_playos_s138.py` (context counts/catalogue),
  `test_playos_agent.py`, `test_playos_mcp.py` (`EXPECTED_TOOLS`), `test_playos_s139.py`
  (MCP tool count 18→20 and report hint expectation), `tools/check-sdk-docs.sh` required
  files/tokens and docs/skills contracts.
- **S139 failure-hint coupling.** `acceptance.py` emits `playos report` only when
  `cli.cmd_report` exists; implement `cmd_report` with that exact name and update S139's
  test/docs. Keep the `playos explain` fallback for any call path where the command is
  absent.
- **Privacy/redaction first.** Logs/device info can contain profile names, usernames,
  tokens, SSID/credentials, paths, IPs; support bundles must redact/avoid secrets by
  default, be deterministic, and require explicit user action for any upload. Never include
  SSH private keys, Keycloak/admin tokens, `.env`, `/data/config` secrets or key files.
- **Never copy whole `/data` or project source trees.** Collect only allow-listed artifacts:
  manifest, lockfile, SDK metadata, explicit report files, bounded log tails, device
  status/doctor/crashes/crash-marker/bench JSON, optional `--log` files. Path allow-list +
  relative archive paths; reject symlinks/traversal; cap files/size.
- **No fabricated crash causes.** Report observed markers/evidence with source+line;
  distinguish missing/parked sources from confirmed failure; do not infer a stack trace or
  cause not present in evidence.
- **Archive determinism and circularity.** Put `summary.json` inside the `.tar.gz` with
  the canonical summary **without** `artifact`; compute the archive sha256/size after
  writing and add `artifact {path,bytes,sha256}` only to the CLI/MCP printed summary.
  Fixed tar member order/mtime=0/uid=gid=0/modes, gzip mtime=0; no timestamps generated
  by the tool (raw timestamps in log excerpts are evidence, not summary fields).
- **Device boundary.** `--profile device` uses the existing devd tunnel/auth
  (`device.connect`/`_device_kwargs`); connection/auth failures return existing structured
  `device_unreachable`/`not_a_dev_device` errors. Optional sources (`--with-perf`, missing
  game log/crash marker/core files) are `parked`/`missing`, never failures. Production
  images have no devd; do not claim production collection/upload.
- **`playos run --profile device` additive summary.** Only add `crash_summary` +
  `report_hint` when observed `log_tail` contains crash/error/exit evidence (define bounded
  patterns); do not change its exit code or existing fields; avoid an extra devd call if
  log-tail evidence suffices.
- **Optional remote upload is parked in this sprint.** Do not add endpoints, client
  tokens, `playos-cloud` services or production-image hooks; document the design note and
  parked status in `docs/diagnostics.md`/Result.
- **Docs/checker coupling.** New `docs/diagnostics.md` in `context.DOC_INFO` and checker
  required files/tokens; update `docs/{sdk,ci,troubleshooting,agent-api}.md`, README/
  AGENTS, skills (`references/sdk.md` diagnostics/verification loop), and run all
  checkers/spec/mdbook.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 131 — Crash Reporting, Diagnostics and Support Bundles (optional).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-131.md and
Sprint-63/94/123/135/137/139; playos-spec/src/{dev-companion-protocol,security-model}.md;
playos-tools/docs/{sdk,agent-api,troubleshooting,ci,session}.md,
sdk/py/playos_cli/{cli,workbench,device,deploy,acceptance,codes,context,mcp}.py,
sdk/tests/test_playos_{workbench,agent,mcp,s139}.py,
playos-tools/tools/playos-dev/playos_dev.py, playos-refdistro/src/playos-devd/main.c
(crashes/logs/download/status/doctor/bench), playos-platform-api playos_logging.

WORK ISOLATED: implement in playos-tools (report/crash collectors, deterministic redacted
support archive, crash summary, run-device summary, MCP tools, catalogue/context,
tests/docs/checker), playos-spec (diagnostics contract, testing/agent docs, roadmap),
playos-skills; close-out S131-T6 is coordinator-owned. No image/runtime/ABI change and no
cloud upload implementation.

DELIVERABLE: `playos report <project> --profile desktop|session|device [--out FILE]
[--json]` producing deterministic `playos-crash-report-v1` + redacted `.tar.gz` bundle;
extended `playos crash` with structured observed summary (existing fields preserved);
additive `crash_summary`/`report_hint` on failed `playos run --profile device`;
`sdk_report`/`sdk_crash` MCP tools (20 tools); `support_bundle_failed` catalogue entry;
`cmd_report` activating the S139 failure hint + test updates; `docs/diagnostics.md` +
docs/skills/checker; redaction/path-safety/caps/determinism tests and fixtures.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the files above. Commit per task. Run CLI/playos-dev tests, doc checker, skills
checker, spec checks and mdbook before finishing.
```

---

## Implementation-readiness notes (reviewed 2027-01-01, after S139)

- S130/S137/S138/S139 are landed with green tests (221 SDK tests, 841 doc checks, skills
  checker 0); S131 is the only remaining optional SDK sprint. No rebase needed.
- `playos crash` already exists as device-only devd triage, and `playos report` is the new
  command. S131 must extend crash additively and add `cmd_report` (the S139 hint keys off
  that function name).
- Existing devd ops cover every device source: `status`, `doctor`, `crashes`, `logs`,
  `download log/crash_marker` (allowed by the `log/` allow-list), `bench`; no devd/protocol
  change is expected. If a source is unavailable (capability missing/not requested), mark
  it `parked`/`missing` rather than failing the bundle.
- Hard-coded S137/S138/S139 counts must change together: CLI commands 26→27, docs 16→17,
  catalogue 131→132 (`support_bundle_failed`), MCP tools 18→20, context limits 10→11
  (support-bundle limit), S139 hint test/expectation. Enumerated in T5/T6.
- Optional cloud ingest (T4) is parked in this sprint with a design note; no
  `playos-cloud`/VPS changes and no production upload path.

---

## Decisions locked

1. **`playos report <project> [--profile desktop|session|device] [--host HOST and the
   existing device args] [--session-root DIR] [--out FILE] [--lines N] [--log FILE]...
   [--report-file FILE]... [--with-perf] [--json]`:**
   - Defaults: `--profile desktop`; `--lines` 10..500 (default 200, applied to device
     crashes/log tail and excerpt limits); `--session-root` defaults
     `session.session_root(env)` (`PLAYOS_SESSION_ROOT`/XDG/HOME); `--out` defaults to
     `playos-support-<game-id>.tar.gz` in the current directory (relative/absolute
     accepted; directory/symlink target fails `support_bundle_failed`; `--out -` is a
     usage error). `--log FILE` (≤4) and `--report-file FILE` (≤4) are optional explicit
     evidence inputs; `--with-perf` is device-only (devd `bench`, 1000 ms) and otherwise
     `parked`.
   - **Archive:** deterministic `.tar.gz` with sorted members, mtime=0, uid/gid=0 fixed
     modes, no symlinks/hardlinks; members: `summary.json` (canonical summary **without**
     `artifact`), `project/manifest.json` (if readable), `project/playos.lock.json` (if
     present), `sdk/info.json` (`sdk_version` if any, `api_version`, `api_minor`,
     `libplayos_version`, `exported`), `reports/<basename>` for `--report-file` inputs
     (bounded/redacted), `logs/...` (session/extra/game tails), `device/...`, `crash/...`.
     Caps: ≤200 files, ≤2 MiB per member, ≤16 MiB uncompressed total, ≤8 MiB archive;
     oversized content is truncated/skipped with a warning and source status (never
     silently included whole); no project source trees, `.env`, `*.sec`/`*.key`, SSH keys,
     `/data/config`, or `/data` trees.
   - **Sources** (fixed ids, sorted; each `{id,status:
     present|missing|parked|error, files:[...], bytes?, reason?}`):
     common `project.manifest`, `project.lock`, `sdk`, `reports`, `logs.extra`; session
     `logs.session`, `logs.compositor`, `logs.shell`, `logs.game`, `crash.marker` (from
     session data/log); device `device.status`, `device.doctor`, `device.crashes`,
     `device.logs` (game id from manifest), `device.crash_marker` (`download
     log/crash_marker`), `perf.bench` (`--with-perf`). Missing/parked sources are reported
     explicitly; a readable project bundle is still produced for missing manifest
     (project metadata partial, `project.manifest` `missing`/`error`), missing session
     root/logs, and missing optional device data. `--profile device` requires a working
     devd connection: connection/auth errors propagate existing structured
     `device_unreachable`/`not_a_dev_device` (exit 1) and no archive is written.
   - **Summary schema `playos-crash-report-v1`** (deterministic, no generated
     timestamps): `schema`, `ok` (true when the archive/collection was produced; false
     only in error summaries if used), `command` (`report`|`crash`|`run`), `profile`
     (`desktop`|`session`|`device`|null), `project {id?,name?,version?}`, `sources[]`,
     `files[] {path,bytes,sha256}` (archive members sorted), `observed {crash_markers,
     exit_events, evidence[{source,line,excerpt}]}` (redacted, bounded; fields present
     only when parsed; never inferred), `redactions[{kind,count}]` (sorted),
     `warnings[]`, `parked[]`, and for `report` the external-only `artifact {path,bytes,
     sha256}` (CLI/MCP output; omitted from `summary.json` inside the archive).
   - **Exit codes:** 0 when the bundle + summary are produced; 1 for
     `support_bundle_failed`/`project_missing`/device errors; 2 for usage. Project
     missing directory is an error; missing/invalid manifest still produces a bundle with
     partial project metadata and a source error/warning.
2. **Extend existing `playos crash [--lines N] [--host HOST] [device args] [--json]`**
   additively: preserve its current devd request and fields (`ok`, `command:"crash"`,
   `dmesg`, `dmesg_available`, `coredumps`, `context`); add `schema:
   "playos-crash-report-v1"`, `profile:"device"`, `sources` (device.crashes /
   device.context / device.dmesg / device.coredumps), `files: []`, `observed` (parsed
   crash markers/exit/signal evidence from coredumps/context/dmesg with source+line),
   `redactions`, `warnings`, `parked`, `report_hint` ("run `playos report <project>
   --profile device --host ...` for a full bundle"). No archive/`artifact`. Device-only
   behavior and auth/token handling unchanged; no `--host` invocation remains a device
   error as today.
3. **`playos run --profile device` additive summary:** keep exit 0 and current payload;
   add `crash_summary` (the same `playos-crash-report-v1` observed object, `command:
   "run"`) and `report_hint` only when the observed `log_tail` matches bounded
   crash/error patterns (`CRASH`, `crashed`, `sigsegv`, `sigabrt`, `segfault`, `exit
   code`, `exited with`, non-zero `exit=`/`code=`); otherwise omit both. Parsing is
   deterministic/redacted; no extra device call.
4. **Redaction/safety rules:** allow-list collection only; redact line-based patterns in
   every collected text/JSON member and summary evidence: `Authorization: Bearer <...>`,
   `Bearer <token>`, JWT-like tokens, `token=`, `password=`/`passwd=`, `secret=`,
   `api_key=`, `PLAYOS_*TOKEN`/`PLAYOS_DEV_KEY`, PEM private-key blocks, SSH key lines,
   email addresses; replacement `[REDACTED:<kind>]` with per-kind counts in
   `redactions` (never the secret). Deny/ignore filenames `.env*`, `*.sec`, `*.key`,
   `id_*`, `authorized_keys`, and any symlink; reject traversal; no raw `/data/config`
   or key material can enter a bundle. Redactions are always reported.
5. **Determinism/bounds:** no generated timestamps; sorted keys/members/sources; archive
   bytes repeatable for identical inputs/options; log excerpts capped at 40 lines / 4 KiB
   each; per-file/per-bundle caps from decision 1; write via temp file + atomic replace;
   no network except explicit device tunnel ops for `--profile device`; `playos crash`/
   `report` must not print tokens.
6. **Devd/refdistro/platform-api boundary:** reuse existing devd ops (`status`, `doctor`,
   `crashes`, `logs`, `download`, optional `bench`) and existing `playos_log_crash_marker`;
   no devd protocol or refdistro image change expected; if an op/field is genuinely
   missing, protocol-first bounded field plus tests would be required (currently none
   needed). No libplayos ABI change; docs may reference existing crash marker/logging.
7. **Agent/S137/S139 integration:** add `report` to `context.COMMANDS` (27 commands) and
   `docs/diagnostics.md` to `context.DOC_INFO` (17 docs), add `support_bundle_failed` to
   `codes.py` (132 entries; 115 error) + explain docs, and add a support-bundle limits
   string (11 limits). Add `sdk_report` and `sdk_crash` to `playos mcp` (**20 tools**) as
   child-CLI wrappers with strict schemas:
   `sdk_report{project? (default "."), profile? (desktop|session|device), out?,
   session_root?, report_file? (array of strings), log? (array of strings), host?, lines?,
   with_perf?, timeout_s?}` and `sdk_crash{host?, lines?, direct?, port?, timeout_s?}`
   (tokens/keys stay env/SSH; timeout default 120 s, max 3600 s). `cmd_report` activates
   S139's `playos report <project>` failure hint; update `test_playos_s139.py`
   (`test_failure_hint_without_report_command` → expects `playos report`; MCP tool count
   18→20) and the S139 docs/Result note that the hint is now active. Keep `playos explain`
   fallback behavior when `cmd_report` is absent.
8. **Optional PlayOSUniverse upload — parked in this sprint:** no `playos-cloud`/VPS
   service, no client credentials/consent flow, no production-image hooks. Record the
   design note in `docs/diagnostics.md` and Result (future service would require verified
   account/publisher scope, explicit opt-in/consent, TLS, retention/delete policy, caps,
   auth tests, self-host docs; default local-only).
9. **Docs/tests/checker:** new `playos-tools/docs/diagnostics.md` (commands, archive
   layout/caps, `playos-crash-report-v1` schema, sources/profiles, redaction rules,
   determinism, device-boundary, limits, parked remote upload); update
   `docs/{sdk,ci,troubleshooting,agent-api,quickstart}.md`, README/AGENTS,
   `check-sdk-docs.sh` (required file/tokens, counts), `playos-skills`
   `SKILL.md`/`references/sdk.md` (diagnostics/verification loop, installed skill
   refreshed), `playos-spec` (`testing.md`/agent docs/roadmap); add
   `sdk/tests/test_playos_s131.py` with fake devd/session fixtures, redaction/path/cap/
   determinism/golden summary tests, `playos crash` additive tests, `run --profile device`
   crash summary, MCP parity and context/catalogue drift.
10. **No runtime/ABI/image change:** no `playos-init`/compositor/shell/runtime/platform-api
    code, no kernel/image change, no `versions.lock` change (playos-tools/spec/skills/
    memorymap only; refdistro docs only if needed).

---

## Design

```text
playos report <project> --profile desktop|session|device --out FILE --json
  ├─ common: project manifest/lock, SDK metadata, explicit reports/extra logs
  ├─ session: $PLAYOS_SESSION_ROOT/data/log/{session,compositor,shell}.log,
  │           game-<id>-stderr.log, crash_marker
  ├─ device:  devd status/doctor/crashes/logs-game/download log/crash_marker,
  │           optional --with-perf bench (1000 ms)
  ├─ redaction pass (allow-list + deny patterns) with counted redactions
  ├─ deterministic .tar.gz (summary.json + bounded members) + sha256
  └─ playos-crash-report-v1 summary (artifact added only in CLI/MCP output)

playos crash --json (device)      -> existing devd fields + observed summary + report_hint
playos run --profile device --json -> existing fields + crash_summary/report_hint on observed failure
playos mcp: sdk_report / sdk_crash -> same JSON via child CLI (20 tools)
```

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | `sdk/py/playos_cli/{report,diagnostics}.py` (collectors, redaction, deterministic archive, `playos-crash-report-v1`, device/session/desktop sources), extend `cli.py` (`report` command, additive `crash`, `run --profile device` summary, `support_bundle_failed`), extend `mcp.py` (`sdk_report`/`sdk_crash`), update `codes.py`/`context.py`, `docs/diagnostics.md` + doc updates, `check-sdk-docs.sh`, `test_playos_s131.py` + update `test_playos_{workbench,s138,agent,mcp,s139}.py` counts/hint |
| `playos-spec` | `testing.md`/agent-surface/roadmap/post-mvp diagnostics contract & Result; no schema/ABI change |
| `playos-skills` | `SKILL.md`/`references/sdk.md` diagnostics/verification loop (`playos report` / `crash` / `sdk_report` / `sdk_crash`) |
| `playos-refdistro` | Docs only if needed (no devd/image/code change expected) |
| `playos-cloud` | Parked design note only (no service/upload implementation) |
| `playos-memorymap` | Close-out STATUS/MODULES/pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S131-T1 | Diagnostics contract/fixtures: document `playos-crash-report-v1` schema, archive layout/caps, source ids/statuses, redaction rules, exit/parked semantics, device/session/desktop profiles in `docs/diagnostics.md` + spec refs; add redaction/path/cap fixtures | `playos-spec`, `playos-tools` | not started |
| S131-T2 | Implement `playos report` (`report.py`/`diagnostics.py`): collectors for common/session/desktop/device (reuse devd ops/download), redaction scanner with counted categories, deterministic tar.gz writer/atomic `--out`, caps/truncation warnings, `playos-crash-report-v1` summary (`artifact` external), structured errors (`support_bundle_failed`) + tests | `playos-tools` | not started |
| S131-T3 | Extend existing `playos crash` additively (schema/sources/observed/redactions/report_hint, preserve legacy fields) + `playos run --profile device` `crash_summary`/`report_hint` on observed log evidence; fake-devd tests; verify no devd/protocol change needed (document if not) | `playos-tools` | not started |
| S131-T4 | Optional PlayOSUniverse ingest — **parked**: record design note (auth/consent/retention/TLS/caps/selfhost) in `docs/diagnostics.md`/Result; no `playos-cloud`/VPS changes | `playos-spec`, `playos-tools` | not started |
| S131-T5 | Agent/docs integration: `report` command + `diagnostics.md` in context (27 commands/17 docs), `support_bundle_failed` catalogue (132) + limits (11), `sdk_report`/`sdk_crash` MCP tools (20) + docs/agent-api, `cmd_report` activates S139 report hint and update `test_playos_s139.py` + S139 docs note; docs/sdk/ci/troubleshooting/README/AGENTS, skills, checker (required files/tokens/counts) | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S131-T6 | Close-out: full tests/checker/skills/spec/mdbook evidence, Result/parked (remote upload, production collection, real-Agent run), pins, roadmap/STATUS/MODULES | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos report <fixture> --profile desktop|session|device [--out FILE] --json` returns
   a deterministic `playos-crash-report-v1` summary and writes a deterministic safe
   `.tar.gz`; archive members/summary/sources/redactions/caps match the contract; missing
   sources (`project.manifest` absent/invalid, session root/logs absent, optional device
   data absent, `--with-perf` not requested) are `missing`/`parked` with reasons and the
   bundle is still produced; repeated identical runs are byte-identical (excluding
   external artifact path) and no generated timestamps appear.
2. Redaction tests prove tokens/passwords/SSH keys/PEM/email/auth headers/secrets are
   absent from summary and archive, replaced with `[REDACTED:<kind>]` and counted in
   `redactions`; traversal/symlink/`*.sec`/`.env`/`/data/config` inputs are rejected or
   skipped; per-file/per-total caps truncate or skip with warnings.
3. `playos crash --json` preserves existing devd fields and adds `schema`/`profile`/
   `sources`/`observed`/`redactions`/`report_hint` with observed evidence (no fabrication);
   `playos run --profile device --json` adds `crash_summary`/`report_hint` only on
   observed log failure evidence; devd/dev-only gating/auth behavior remains unchanged.
4. `playos report --profile device` works against the existing devd ops (`status`,
   `doctor`, `crashes`, `logs`, `download log/crash_marker`, optional `bench`) with no
   protocol/image change; connection/auth failures return existing structured errors.
5. S137/S139 parity: context 27 commands / 17 docs / 132 catalogue entries / 11 limits,
   MCP 20 tools (`sdk_report`, `sdk_crash`) with strict schemas and identical JSON;
   `cmd_report` activates S139's `playos report <project>` failure hint (updated test
   proves it); `playos explain support_bundle_failed` works; no secret output.
6. `docs/diagnostics.md` + docs/skills/checker updated; full
   `python3 -m unittest discover -s sdk/tests`, `tools/check-sdk-docs.sh`,
   `playos-skills/scripts/check-repo.sh`, `check-sprints.sh`, `mdbook build` pass.
7. Result records local bundle/redaction/parked evidence, optional upload parked with
   design note, no image/runtime/ABI/`versions.lock` change.

---

## Test Strategy

- **Host (Python unittest, stdlib):** new `sdk/tests/test_playos_s131.py`: redaction
  fixture logs/manifests/secrets (tokens, passwords, PEM/SSH keys, emails, auth headers)
  in summary + archive; traversal/symlink/.env/keys/huge-file caps; deterministic tar.gz
  (fixed metadata, repeat byte-identical), `summary.json` circularity (no `artifact`);
  profile collectors with temp session root/logs + fake devd (`status`, `doctor`,
  `crashes`, `logs`, `download`, `bench`); missing/invalid manifest and missing session
  root produce partial bundles with parked/missing sources; `playos crash` additive fields
  and legacy assertions; `run --profile device` crash summary detection with fake devd
  logs; MCP `sdk_report`/`sdk_crash` parity; context/catalogue counts and `explain
  support_bundle_failed`; CLI `--json`/exit codes. Update existing tests:
  `test_playos_workbench.py`, `test_playos_s138.py` (context counts/catalogue),
  `test_playos_agent.py`, `test_playos_mcp.py` (20 tools),
  `test_playos_s139.py` (report hint expectation, 20 tools).
- **Docs/checker/spec/skills:** `check-sdk-docs.sh` (new docs/diagnostics tokens + counts),
  `playos-skills/scripts/check-repo.sh`, `check-sprints.sh`, `mdbook build`.
- **Device:** optional real-Ally run (deploy a failing fixture/devd logs, `playos crash`,
  `playos report --profile device`) documented/parked; fake-devd host tests are the
  required evidence bar. No production tooling.
- **Cloud:** optional upload parked (design note only; no Go/Compose tests in this
  sprint).

---

## Risks

| Risk | Mitigation |
|---|---|
| Secrets/PII leak in support bundles | Allow-list collection + deny/redaction patterns with counted report; fixtures with tokens/passwords/keys/emails; no `/data/config`/key files; opt-in upload parked. |
| Existing `playos crash` consumers break | Additive fields only; keep legacy fields/request and `--lines`/device args; regression tests in `test_playos_workbench.py`/`test_playos_s131.py`. |
| Archive non-deterministic / circular summary hash | Fixed tar/gzip metadata, sorted members, no generated timestamps; `summary.json` omits external `artifact`; repeat-byte equality test. |
| Bundle bloat/hang/unbounded device reads | Per-file/total/file-count caps, bounded log tails, atomic temp write, no network except explicit device ops; truncation warnings. |
| Fabricated crash causes vs missing evidence | Structured sources/statuses + evidence lines; empty observed evidence allowed; no inferred causes/stacks; parked/absent fields explicit. |
| S137/S138/S139 count/hint drift | T5 enumerates every hard-coded count/tool/test (`26→27`, `16→17`, `131→132`, `18→20`, limits `10→11`, S139 hint test) and updates docs/checker/skills together. |
| Optional cloud scope creep | T4 explicitly parked with design note; no `playos-cloud`/VPS/production code; default local-only. |
| Devd/protocol mismatch | Reuse existing ops/download allow-list verified in `main.c`; fake-devd + optional real-Ally check; protocol-first only if a field is genuinely missing. |
