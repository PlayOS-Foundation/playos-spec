# Sprint 94 — SDK Device Deploy, Run and Log Loop

**Goal:** Replace manual `tar | ssh` game deployment with a safe, scriptable SDK/device loop:
deploy a built project or verified `.gpk` payload to a dev Ally/device, launch it, stream its
log, and clean up — using the existing `playos-dev` transport and dev-image capabilities.

**Primary outcome:** `playos-dev` (and `playos` CLI) can atomically install a game payload /
verified `.gpk` to `/data/games/<id>/` on a dev device, validate manifest/id/asset paths, run
it, and tail its log; the device deployment portion of `playos-raylib`/`rogallydeveloper`
skills uses this command (no manual SSH tar/rename snippet).

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

**Sequencing:** After [Sprint 93](Sprint-93.md) (verified payload/.gpk) and
[Sprint 91](Sprint-91.md) (CLI); parallel-safe with S92. Touches `playos-tools`
(`playos-dev`/`playos-devd` clients), `playos-refdistro` (`src/playos-devd`, dev image only),
`playos-spec` (dev deploy contract/close-out), `playos-memorymap`. No shell/init production
runtime or `.gpk` on-device package client changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/sprints/Sprint-94.md`,
`playos-spec/src/sdk-emulator-profile.md`, `playos-spec/src/package-format.md`,
`playos-spec/src/store-tooling.md`,
`playos-spec/schemas/game-manifest-v1.json`,
`playos-tools/tools/playos-dev/playos_dev.py` (CLI/transport/ops),
`playos-tools/tools/playos-dev/playos_dev_mcp.py`,
`playos-refdistro/src/playos-devd/main.c` (ops, push, games, logs),
`playos-tools/sdk/bin/playos` and `sdk/py/playos_cli/` (S91 CLI),
`playos-spec/src/sprints/Sprint-93.md`, and the SDK-device sections of
`playos-refdistro/.kimi-code/skills/{playos-raylib,rogallydeveloper}/SKILL.md`.

### State of the world (condensed — still authoritative)

- `playos-dev` talks to `playos-devd` over the devd protocol/tunnel (port 7788 via SSH in
  normal dev workflow) with `push` (binary/assets/raw), `hotswap`, `games list/launch/
  terminate`, `logs`, `shot`, `perf/profile`, `input`, etc. `playos-devd` runs only on dev
  images (`/etc/playos/devd.enable` gate) and supports `games_launch`/`games_terminate` +
  `logs`.
- Current game deployment: `rogallydeveloper`/`playos-raylib` recipes stage a payload
  (`bin/game`, `manifest.json`, `assets/`, `resources/`) and manually `tar` + SSH into
  `/data/games/<id>.new` then rename to `/data/games/<id>`; no devd install op exists.
- Manifest identity: game directory name must equal manifest `id`; shell/init reject mismatches.
  Payload paths must be relative/safe (no `..`/absolute). Saves/cache are separate `/data`
  paths and must never be overwritten by a deploy.
- S93 provides deterministic `.gpk` package/verify/inspect and payload extraction semantics;
  S91 CLI provides project validation/build/run commands. `.gpk` on-device runtime install
  client remains future work; S94 is a **dev-image deployment** path (playos-devd) and must not
  pretend to be the production store installer.
- Devd has `push` staging under `/data/devd/...` and existing atomic-ish patterns; preserve
  existing ops/protocol compatibility and production exclusion (devd only).

### Gotchas that will cost hours

- **Atomicity & save safety:** deploy to `<id>.new`, validate/write manifest + chmod, then
  swap `<id>` → `<id>.old`, `<id>.new` → `<id>`, with rollback on rename failure; never touch
  `/data/saves/<id>`, `/data/cache/<id>`, or other profiles. Preserve/clean `.old` according to
  documented behavior; avoid deleting a running game's files (terminate or require stopped).
- **Validate before moving:** reject invalid manifest/id mismatch, unsafe paths, absolute
  paths, missing executable/icons, wrong architecture/api; verify package/payload paths and
  file permissions; manifest `id` must match target directory and executable path must resolve
  inside the game dir.
- **Do not trust client-supplied paths:** devd must validate `game_id` (allowed chars/length,
  no `/`/`..`), resolve only under `/data/games`, reject symlink escapes, and never let a game
  payload write outside its `.new` directory.
- **Running game conflict:** if game `<id>` is currently running, terminate/refuse safely per
  policy; don't swap files out from under a running executable. Document deploy semantics.
- **Transport/protocol compatibility:** add a new devd op/idempotent request rather than
  changing existing push/hotswap semantics; update `playos-dev` CLI/MCP and keep older devd
  compatibility errors actionable. Dev-only paths and auth stay unchanged.
- **`.gpk` payload extraction:** if deploying a `.gpk`, run S93 verify first and extract only
  verified files (or accept a project payload); never deploy unverified/tampered packages;
  avoid duplicating `.gpk` parser logic (reuse shared package module).
- **Logs:** use existing devd/log streaming (`logs game:<id>`) rather than embedding SSH tail
  logic; handle log file absence/rotation gracefully.
- **No production path:** this is dev-only; do not weaken security/sandbox or expose new
  privileged ops to games. No production image/devd enablement changes.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 94 — SDK Device Deploy, Run and Log Loop.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-94.md, then
playos-tools/tools/playos-dev/playos_dev.py + tests, playos-refdistro/src/playos-devd/main.c,
Sprint-91 CLI, Sprint-93 package verification, schemas/game-manifest-v1.json, and the skill
device sections. WORK ISOLATED: implement dev deploy/run/log integration in playos-tools and
playos-devd (dev image only); playos-spec and playos-memorymap are read-only except
coordinator close-out S94-T4. Do not add production .gpk client or change sandbox/init.

DELIVERABLE: validated atomic game deploy op in playos-devd + playos-dev/playos CLI commands;
project or verified .gpk payload deployment to /data/games/<id>; launch/log tailing; rollback/
cleanup; tests/fakes; updated skills/docs removing manual tar/ssh; evidence on dev device or
emulator if available.
```

---

## Decisions locked

1. **Dev-only path:** game deployment runs through `playos-devd` on dev images only, using the
   existing authenticated devd transport; production images have no devd and no new privilege.
2. **New device op:** add `games_deploy` (or equivalent clearly named op) to `playos-devd` that
   accepts a pushed/staged payload or verified `.gpk`, validates id/manifest/paths, installs
   atomically under `/data/games/<id>` and reports result; keep `games_launch/terminate/logs`
   compatibility. `playos-dev` exposes `games deploy` and SDK CLI exposes
   `playos deploy` / `playos run --profile device` + `playos logs --profile device`.
3. **Inputs:** accept a project directory (build device artifact or staged payload) and a
   verified `.gpk`; for `.gpk`, verify signature/hashes via the shared S93 verifier before
   extracting/deploying; never deploy an unverified package.
4. **Validation/security:** enforce manifest schema + id/directory match, safe relative paths,
   no symlink escapes, executable bit, api/arch compatibility checked against target device
   where available; target install root must be `/data/games/<id>` with `.new`/`.old` swap.
5. **Save safety/atomicity:** never touch saves/cache/other profiles; refuse or terminate
   running conflicting game according to documented policy; swap atomically and restore prior
   directory on failure; clean temporary stage on error.
6. **CLI/MCP contract:** `playos` and `playos-dev` return stable exit codes and `--json`
   results; add equivalent MCP tool(s) for deploy/run/log in `playos_dev_mcp.py` if the
   existing MCP surface exposes game ops; document examples.
7. **Skill/docs update:** replace manual `tar | ssh` deploy recipe in `playos-raylib` and
   `rogallydeveloper` with the new CLI/devd commands (keep a fallback note only if needed);
   update `docs/sdk.md`/dev companion docs; no claims of production store install.

---

## Design

### Device deploy flow

```text
playos [deploy|run --profile device] <project|file.gpk> --host <ally>
  ├─ resolve/build device payload (or verify .gpk + stage/extract verified payload)
  ├─ validate manifest id/fields/executable/assets + safe paths locally
  ├─ push staged payload via existing devd transport (or push archive + metadata)
  └─ POST games_deploy {game_id, payload_ref, ...}
       ├─ validate request + manifest in /data/devd staging
       ├─ if game running: terminate or refuse per documented policy
       ├─ build /data/games/<id>.new with exact payload + exec modes
       ├─ atomic swap old/current/new under /data/games (rollback on error)
       └─ return {ok,id,version,path,deployed_from,bytes,...}
  ├─ playos logs --profile device -> existing devd log stream (game:<id>)
  └─ optional --run launches via games_launch and tails startup/log; cleanup flag
```

- Deploy payload layout matches existing game payload: `bin/game` (manifest executable),
  `manifest.json`, `assets/`, `resources/` (and any extra safe files); preserve executable bit
  and read permissions.
- Prefer a single tar/raw stream + metadata over many small requests; enforce size limits and
  validate extraction paths server-side; report clear errors (`invalid_manifest`,
  `id_mismatch`, `unsafe_path`, `game_running`, `payload_too_large`, `io_error`).
- Device target check: if devd reports device architecture/API (or `QueryStatus`), compare
  manifest `architecture`/`api_version` and warn/refuse mismatch per spec.
- Logs: reuse `playos-dev logs game:<id>`/devd log tail; CLI `playos logs --profile device`
  proxies serialized lines/JSON; support `--follow`/`--lines` where transport supports.

### Tests/fakes

Add Python unit tests for CLI/transport requests, manifest/payload staging and error paths;
C host tests for devd path validation/atomic swap helpers (pure functions where possible) and
any new op parsing. If device/emulator unavailable, verify protocol requests against a fake
devd stub and record device validation parked or on Ally with explicit evidence.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Add devd `games_deploy` op + validation/atomic swap/rollback and tests in `src/playos-devd/main.c`; update devd docs/AGENTS and dev image persistence notes; update skill deployment recipe. |
| `playos-tools` | Add `playos-dev games deploy` + MCP tool; add SDK CLI `deploy`/`run --profile device`/`logs --profile device`; payload staging/validation using S93 package verify; tests/docs. |
| `playos-spec` | Close-out Result and dev-deploy contract notes (no production package-client claim). |
| `playos-memorymap` | Close-out SDK feature page/STATUS/pins only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S94-T1 | Add safe devd `games_deploy` op + server-side manifest/path/id validation, staging, atomic `.new`/`.old` swap and rollback; add tests | `playos-refdistro` | not started |
| S94-T2 | Add `playos-dev games deploy` + MCP tool and payload/archive push/staging; CLI JSON/errors; project/.gpk input handling using S93 verifier | `playos-tools` | not started |
| S94-T3 | Add SDK CLI `deploy`, `run --profile device`, `logs --profile device`; integrate with S91 commands and S93 packages; tests | `playos-tools` | not started |
| S94-T4 | Update skills/docs (replace manual tar/SSH), validate on dev Ally/emulator if available, close-out Result/pins/roadmap/STATUS/feature-page | `playos-refdistro`, `playos-tools`, `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos-dev games deploy` / `playos deploy --host <dev>` installs a valid project payload
   or verified `.gpk` to `/data/games/<id>` on a dev device/emulator, preserving
   saves/cache and returning structured success metadata; invalid/tampered payloads are
   rejected before modifying the installed game.
2. Atomic swap/rollback works (simulated failure leaves previous install intact); a running
   same-id game is handled by documented terminate/refuse behavior; path traversal/symlink/id
   mismatch/unsafe manifest cases are rejected by devd server-side validation with tests.
3. SDK CLI `playos deploy`, `playos run --profile device`, `playos logs --profile device`
   work end-to-end (or CLI transport tests + explicit device evidence) and existing
   playos-dev ops (`games`, `logs`, `push`, `hotswap`, MCP) remain compatible.
4. `playos-raylib`/`rogallydeveloper` skills use the new deploy/run/log commands instead of
   manual tar/SSH snippets; docs explain dev-only scope and no production package install.
5. Tests cover CLI/MCP payload handling, S93 package verification reuse, devd validation/swap
   helpers and error paths; results/evidence (device log, CLI JSON, installed payload check)
   recorded.
6. Result records commands, commits/pins, device/emulator evidence and any parked checks.

---

## Test Strategy

- **Host/Python:** `playos-dev` and `playos` CLI unit tests for project/.gpk staging, manifest
  validation, deploy request/response, logs proxy, JSON/exit codes; `python3 -m py_compile`.
- **Host/C:** devd pure helper tests (path/id/manifest validation, atomic swap simulation,
  error handling) plus existing Python 36+/devd tests; build cross/target devd.
- **Emulator/device:** deploy/run/log smoke on dev Ally (or emulator with devd if available);
  verify `/data/games/<id>` files/exec/version, saves preserve, invalid payload rejection,
  rollback/failure case; record log lines/JSON/screenshots and any parked hardware checks.
- **CI:** lightweight Python/doc checks in S90 workflow; device deploy job manual/self-hosted
  and documented (never production image).

---

## Risks

| Risk | Mitigation |
|---|---|
| Atomic swap leaves game broken or loses saves | `.new`/`.old` swap with rollback; never touch saves/cache; tests/failure injection |
| Path traversal/id injection via new deploy op | Strict server-side id/path validation, symlink escape checks, manifest/executable confinement, tests |
| Devd transport/protocol breaks existing tooling | Additive op/fields; keep existing push/games ops; Python tests + compatibility note |
| `.gpk` verification duplicated/drifted | Reuse S93 shared verifier; reject unverified before extraction; tests |
| Production security/devd exposure | Dev-image gate unchanged; no sandbox/init changes; docs explicitly dev-only |
| Device/emulator unavailable for validation | Fake devd/protocol tests + explicit parked hardware evidence in Result/STATUS |

---

## Result

**Closed:** _pending_ — fill at close-out with devd/CLI changes, test counts, device/emulator
deploy/run/log evidence, skill/docs updates, pins and parked checks.
