# Sprint 131 — Crash Reporting, Diagnostics and Support Bundles

**Goal:** Optional follow-up. Make game failures diagnosable by humans and **AI agents**
without manual SSH archaeology: a structured, deterministic crash/log support-bundle
command, consistent crash marker/manifest/device/perf capture, devd/CLI/MCP parity for
crash triage, and an opt-in path for publishing sanitized diagnostics to PlayOSUniverse
with explicit consent. This closes the agent loop when a generated game fails.

**Primary outcome:** `playos report <project> --profile device|desktop|session [--out
FILE]` and `playos crash --json` collect logs, manifest, package/SDK/build metadata,
device/profile/session info, perf state and crash markers into a bounded redacted archive
plus a deterministic `playos-crash-report-v1` JSON summary (stable fields, no secrets);
`playos run`/failed acceptance runs surface a structured crash summary; a local support
bundle works without network; optional opt-in upload is scoped/sanitized/access-controlled
with the default remaining local-only.

**Status:** 🟡 Specified (2026-12-28; updated 2027-01-01 for the agent-native track) —
implementation not started.

**Sequencing:** Recommended order in the agent-native track: **S130 (assets/localization)
→ S137 (agent surface) → S138 (recipes + procedural content kit) → S131 (this sprint) →
S139 (generated-game acceptance)**; S139 consumes `playos report` as the failure hint,
and S137's `playos mcp`/`playos explain` surface the same JSON (S131 adds
`sdk_crash`/`sdk_report` tools and the new codes to the catalogue/context). Follow-up after S94
(deploy/run/log), S122 (test/report framework), S123 (workbench/CLI-MCP), S126/S127
(identity/cloud) and reuses S63 crash/perf tools; independent of runtime/ABI changes
unless an additive crash-report helper is needed.
Touches `playos-tools`, `playos-refdistro` (devd/logging if needed), `playos-platform-api`
(docs/test of existing crash marker only), `playos-cloud` (optional upload service),
`playos-spec`, `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-platform-api playos-cloud playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/docs/sdk.md` § Device deploy/run/log loop, `docs/session.md`
(S135 session logs/screenshots), `playos-tools/sdk/py/playos_cli/{cli,session,check}.py`,
`playos-tools/tools/playos-dev/playos_dev.py` (`crashes`, `logs`, `profile`, `bench`),
`playos-tools/tools/playos-dev/playos_dev_mcp.py`,
`playos-refdistro/src/playos-devd/main.c` (crash/log/perf handlers),
`playos-platform-api/include/playos/playos_logging.h` + `src/playos_logging.c`,
`playos-spec/src/dev-companion-protocol.md`, `security-model.md`,
`playos-spec/src/performance-metrics.md`, `playos-tools/docs/benchmarking.md`,
`playos-cloud/AGENTS.md`/service docs, and [`Sprint-63.md`](Sprint-63.md),
[`Sprint-94.md`](Sprint-94.md), [`Sprint-123.md`](Sprint-123.md).

### State of the world (condensed — still authoritative)

- Games log via `playos_log` to stderr; `playos_log_crash_marker()` writes a crash marker;
  device logs live under `/data/log/game-<id>-stderr.log` (bounded/rotated) and devd has
  `logs`/`crashes`/`profile`/`bench` operations. `playos-dev` CLI/MCP exposes these; SDK CLI
  exposes `logs`/`run`/`deploy` (23 subcommands incl. S130 `asset`), not crash/report
  bundling.
- **Session/desktop logs (S135):** `playos session` writes
  `$PLAYOS_SESSION_ROOT/data/log/{session,compositor,shell}.log` and
  `game-<id>-stderr.log` (plus screenshots under `data/profiles/<id>/screenshots/`);
  `playos session --json`/exit codes and `playos test --report`/`check --report` are
  deterministic JSON sources. `playos report --profile session|desktop` should collect
  these bounded logs and any `playos-test-report-v1`/`playos-asset-check-v1` file when
  present, alongside device devd evidence.
- `PLAYOS_METRICS`/`playos_perf.h` and devd `perf`/`profile`/`bench` produce frame/service
  metrics and baselines; device info/profile can be queried via devd `device_profile`/
  `status`/`doctor` (dev image only). No bundled support archive or remote crash ingest
  service exists.
- `playos-cloud` has account/leaderboard/achievement services, identity stack and
  ticket-based auth patterns; any new service must use S109/S120 hardened patterns.
- Game sandbox: root/devd reads `/data/log`; games cannot read `/data/config` or other
  profiles. Tokens/SSH keys/secrets must never enter a support bundle.
- CLI/machine contracts (S91/S122/S123) apply; `--json` single object, stable exit codes;
  output size/timeouts must be bounded.
- SDK/skills docs live in `playos-tools/docs` and `playos-skills`; generated payloads are
  gitignored.

### Gotchas that will cost hours

- **Privacy/redaction first.** Logs/device info can contain profile names, usernames,
  tokens, SSID/credentials, paths, IPs; support bundles must redact/avoid secrets by
  default, be deterministic, and require explicit user action for any upload. Never include
  SSH private keys, Keycloak/admin tokens or `/data/config` secrets.
- **No blocking/game interference.** Crash capture/report collection is explicit and
  post-run; do not add heavy per-frame I/O or blocking signal handlers. Use existing
  crash marker/log files and bounded reads; cap archive size/total bytes.
- **Dev-only device access:** `crashes`/logs/device info come from devd over the existing
  dev tunnel; production images have no devd/SSH. Do not claim production automatic crash
  upload from the current image; spec any future production ingest/consent separately.
- **Do not fabricate crash causes.** Report observed signals/exit codes/log markers with
  timestamps; distinguish missing data from confirmed failure and include raw evidence
  references. Never infer/assert a cause without logs.
- **Remote upload is security-sensitive:** if an optional PlayOSUniverse crash service is
  added, require verified account/publisher scope, explicit opt-in/consent, retention/delete
  policy, TLS, size limits, auth tests and self-host docs; default local-only. Use existing
  S109/S120 patterns and avoid adding secrets to the client.
- **Bundle portability/safety:** archives must use safe relative paths (no traversal/
  symlinks), deterministic file list/timestamps where practical, bounded compression, and
  clear manifest/version metadata; an agent should be able to read the JSON summary without
  extracting untrusted files.
- **Machine contract:** `playos report`/`crash` must work with `--json` and avoid printing
  secrets; JSON summary is enough for agents while the archive holds detailed evidence.
- **Agent consumption (S137/S139):** emit one deterministic `playos-crash-report-v1`
  summary object (schema, `ok`, `observed` exit/signal markers, `sources` with
  present/parked/missing, `redactions`, `warnings`, `parked`, artifact path/sha256; no
  timestamps in the deterministic summary — keep raw timestamps inside bounded evidence
  excerpts), expose the same tool via S137 MCP (`sdk_crash`/`sdk_report`), and have S139
  acceptance failures include a hint to run it (optional dependency only). Never
  fabricate a cause; distinguish observed evidence from parked/missing sources.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 131 — Crash Reporting, Diagnostics and Support Bundles (optional).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-131.md,
playos-spec/src/dev-companion-protocol.md and security-model.md; read playos-tools
playos-dev CLI/MCP + tests, playos-refdistro devd crash/log handlers, playos-platform-api
playos_logging, playos-cloud service patterns, Sprint-63/94/123.

WORK ISOLATED: implement local diagnostics/bundling in playos-tools (and devd/refdistro if
needed), optional cloud ingest in playos-cloud, spec docs; close-out S131-T6 is
coordinator-owned. No platform ABI/runtime break and no production debug access.

DELIVERABLE: `playos crash`/`playos report` producing bounded redacted JSON summary +
support archive (logs/manifest/package/SDK/device/perf/crash markers), runner failure
summary integration, devd/MCP parity, tests/fixtures incl. redaction/path-safety; optional
opt-in remote ingest only if scoped and documented, otherwise explicitly parked.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the files above. Commit per task. Run CLI/playos-dev tests, Go tests if touched,
doc checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **`playos report <project> [--profile desktop|device] [--host HOST] [--out FILE]
   [--json]`:** creates a deterministic, bounded support bundle (tar.gz/zip with safe
   relative paths) containing manifest/package/SDK/build metadata, relevant logs,
   device/profile info (dev target only), perf/bench snapshot when available and crash
   markers. JSON summary (`schema`, `ok`, `files`, `warnings`, `redactions`,
   `parked_sources`) is printed for agents; no source code/secret token collection.
2. **`playos crash [--json] [--host HOST]`** wraps devd `crashes`/log evidence and gives a
   structured summary of recent signals/exit codes/crash-marker timestamps; `playos run
   --profile device` on a failed/terminated run includes the same structured crash summary
   and a hint to run `playos report`. No fabricated cause/stack trace claims without data.
3. **Redaction/safety:** explicit deny-list patterns (tokens, keys, passwords, auth headers,
   email/profile identifiers/config secrets) plus path allowlist for log/device metadata;
   caps on file size/count/archive size; safe extraction/relative paths; no symlinks.
   Redactions are reported, never silently pretending the bundle is complete.
4. **Dev-only boundary:** remote collection uses existing devd tunnel/auth; no new
   production endpoints or weakening of dev gating. Production crash upload remains out of
   scope unless explicitly designed/approved later.
5. **Agent/MCP + acceptance integration:** `playos crash`/`report` return the same JSON
   through CLI and S137 MCP tools (`sdk_crash`/`sdk_report` added to the S137 server, both
   tools in the S137 error/check catalogue + `playos context`); `playos test --acceptance`
   (S139, landed after this sprint) failure steps include a `playos report` hint;
   `playos explain` (S137) points at the relevant crash/check codes. S137 is a hard
   prerequisite for the MCP/catalogue integration; S139 consumes the hint.
6. **Optional PlayOSUniverse ingest:** if implemented, a separate opt-in service
   (`crashd` or documented ingest API) with verified account/publisher scope, explicit
   consent flag, retention/delete docs, Caddy/Compose/backup integration and self-host
   docs; default local-only and all upload failures non-fatal. If not implemented, record
   as parked with design notes rather than claiming remote support.
7. **No runtime/ABI change required:** `playos_log_crash_marker`/logging APIs remain
   additive/unchanged; any extra helper is documented/tested but this sprint primarily
   improves tooling/diagnostics.

---

## Design

```text
game logs/crash marker + devd logs/crashes/perf/profile
      -> playos report (bounded reads, redaction) -> support bundle + JSON summary
      -> optional explicit opt-in upload (auth/tenant/retention) [parked unless implemented]
```

An agent can run `playos report ... --json` and inspect the summary; detailed logs remain
in the archive for a human/support workflow.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Add `crash`/`report` CLI, redaction/archive/collector helpers, runner crash summary, MCP/devd parity, tests/docs/checker. |
| `playos-refdistro` | Only if devd needs a missing bounded field/op (protocol-first) or docs; no production image/debug access change. |
| `playos-platform-api` | Docs/tests for existing crash marker/logging only; no ABI change unless additive helper is approved. |
| `playos-cloud` | Optional opt-in ingest service/API/docs if T4 is implemented; otherwise parked design note. |
| `playos-spec` | `dev-companion-protocol.md`, `security-model.md`/cloud docs as needed, close-out Result/roadmap. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S131-T1 | Specify support-bundle layout/JSON schema, bounds, redaction rules and dev-only boundary; add fixtures/tests contract | `playos-spec`, `playos-tools` | not started |
| S131-T2 | Implement `playos crash`/`report` collectors, redaction, safe archive creation and JSON summary; integrate failed-run summary | `playos-tools` | not started |
| S131-T3 | Add devd/MCP parity where needed and safe host/device tests; update protocol/docs if a new bounded field is required | `playos-tools`, `playos-refdistro` | not started |
| S131-T4 | Optional opt-in PlayOSUniverse ingest (service/auth/consent/retention/selfhost) or park with design note | `playos-cloud`, `playos-spec` | not started |
| S131-T5 | Update SDK/agent skills/docs/checker (add `sdk_crash`/`sdk_report` to S137 MCP, `playos explain` + `playos context` entries, S139 failure hint); run bundle/redaction/path-safety tests and evidence capture | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S131-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked production/upload/device checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos report <fixture> --profile device|desktop --json` creates a bounded,
   deterministic, safe archive + JSON summary with logs/manifest/package/SDK/device/perf/
   crash markers as available; missing sources are reported as parked/absent, never
   fabricated.
2. Redaction tests ensure tokens/passwords/SSH keys/profile secrets are absent from
   summary and archive; path traversal/symlink/huge-file fixtures are rejected or safely
   skipped; archive extraction is not required to read the JSON summary.
3. `playos crash --json`/failed `playos run --profile device` surfaces structured observed
   exit/signal/crash-marker evidence and a report hint; devd/MCP tests pass and dev-only
   gating remains enforced.
4. SDK/CLI tests, fake-devd tests, doc checker, spec checks and mdbook pass; optional remote
   ingest is either implemented with auth/consent/retention/selfhost evidence or explicitly
   parked with design notes.
5. Deterministic `playos-crash-report-v1` JSON summary is exposed identically via CLI
   `--json` and S137 MCP tools; S139 acceptance failures include a report hint when
   available; `playos explain` covers the new error/check codes.
6. Result records local bundle/evidence, redaction proof, parked production/device/upload
   checks and pins.

---

## Test Strategy

- **Host:** Python unittest with fixture logs/manifests/secrets/huge files/symlinks;
  deterministic archive/JSON schema tests; MCP/fake-devd tests; redaction regression cases.
- **Local device/devd fixture:** collect logs/crashes/profile from fake devd; if dev Ally
  available, run a harmless failing fixture and inspect bundle; no game crash loops.
- **Cloud (optional):** Go tests/Compose fixture for opt-in ingest with auth negatives and
  retention; deploy/operator steps parked if unavailable.
---

## Risks

| Risk | Mitigation |
|---|---|
| Secrets/PII leak in support bundles | Deny-list + allowlist redaction, tests with token/password fixtures, explicit redaction report, opt-in upload only. |
| Bundle generation bloats memory/disk or hangs | Size/file/time caps, streaming archive, bounded reads, cancellation/timeout, fixture tests. |
| Agents misinterpret missing evidence as root cause | Structured `parked/absent` markers and evidence references; no fabricated diagnostics. |
| Production/dev boundary broken | Reuse devd tunnel/auth, no new production endpoints; explicit parked production crash upload. |
| Optional cloud ingest adds security/ops burden | Treat as optional task with auth/consent/retention/docs/tests; park cleanly if not implemented. |
| Agent summary schema drifts from CLI/MCP or leaks secrets | Single summary builder + schema/golden tests, MCP/CLI parity test, redaction regression fixtures, no timestamps in deterministic summary. |
