# Sprint 94 — SDK Device Deploy, Run and Log Loop

**Goal:** Replace manual `tar | ssh` game deployment with a safe, scriptable SDK/device loop:
deploy a built project or verified `.gpk` payload to a dev Ally/device, launch it, stream its
log, and clean up — using the existing `playos-dev` transport and dev-image capabilities.

**Primary outcome:** `playos-dev` (and `playos` CLI) can atomically install a game payload /
verified `.gpk` to `/data/games/<id>/` on a dev device, validate manifest/id/asset paths, run
it, and tail its log; the device deployment portion of `playos-raylib`/`rogallydeveloper`
skills uses this command (no manual SSH tar/rename snippet).

**Status:** 🟢 Done (2026-12-26) — dev-only atomic game deploy/run/log loop implemented and verified on host/fake devd; real-device capability path checked on the Ally, full on-device deploy parked until a dev image carries the new devd (see Result).

**Sequencing:** After [Sprint 93](Sprint-93.md) and [Sprint 91](Sprint-91.md) (both done
2026-12-26); [Sprint 92](Sprint-92.md) done (bundle ships `sdk/` only — see Decision 8).
Touches `playos-tools` (`playos-dev`/`playos-devd` clients, SDK CLI), `playos-refdistro`
(`src/playos-devd`, dev image only, skills), `playos-spec` (`dev-companion-protocol.md`,
`package-format.md` note, this sprint), `playos-memorymap`. No shell/init production runtime
or on-device `.gpk` store client changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/sprints/Sprint-94.md`,
`playos-spec/src/dev-companion-protocol.md` (§2, §4, §5.8, §5.17–5.19, §7–§9),
`playos-spec/src/package-format.md`,
`playos-spec/src/store-tooling.md`,
`playos-spec/schemas/game-manifest-v1.json`,
`playos-tools/tools/playos-dev/playos_dev.py` (CLI/transport/ops) and `tests/`,
`playos-tools/tools/playos-dev/playos_dev_mcp.py`,
`playos-refdistro/src/playos-devd/main.c` (ops, push, tar extract, games, logs) and
`tests/test_devd.c`,
`playos-tools/sdk/py/playos_cli/{cli,run,build,manifest,package,errors}.py` (S91/S93),
`playos-tools/sdk/tests/`, `playos-tools/tools/check-sdk-docs.sh`,
`playos-spec/src/sprints/{Sprint-91,Sprint-92,Sprint-93}.md`, and the SDK-device sections of
`playos-refdistro/.kimi-code/skills/{playos-sdk,playos-raylib,rogallydeveloper}/SKILL.md`.

**Host build/test commands verified on this workspace (2026-12-26):**

```sh
# devd C host tests (build dir is preconfigured with BUILD_TESTS=ON)
cmake --build playos-refdistro/src/playos-devd/build --target test_devd
playos-refdistro/src/playos-devd/build/test_devd        # prints "devd host tests: ok"
# (fresh configure: cmake -S playos-refdistro/src/playos-devd -B /tmp/devd-b \
#    -DBUILD_TESTS=ON -DPLAYOS_LIB=... -DPLAYOS_INCLUDE_DIR=playos-platform-api/include)

# SDK CLI tests (71 currently)
cd playos-tools && python3 -m unittest discover -s sdk/tests
# playos-dev tests (37 currently; run from the tool dir)
cd playos-tools/tools/playos-dev && python3 -m unittest discover -s tests
# doc/path/skill checker
bash playos-tools/tools/check-sdk-docs.sh
```

### State of the world (condensed — verified 2026-12-26)

- `playos-dev` (`tools/playos-dev/playos_dev.py`, Python stdlib) talks to `playos-devd`
  over the devd protocol/tunnel (`Transport`: SSH `-L` tunnel to 127.0.0.1:7788 + token
  fetched via `ssh root@host cat /run/playos/devd.token`, or `--direct --port`), with
  `Client.push(path, kind, name, mode, raw, resume_id)` (sha256 + optional raw/resume),
  `Client.download`, `Client.logs_follow(source, lines, ..., game_id)`, and commands
  `doctor/status/push/hotswap/deploy/shot/logs/restart/rollback/bench/update/reboot/
  display/config/games/slots/discover/targets/crashes/perf/stream/input/seq/test/profile/
  tune/monitor/compare/device-profile/mcp`. **Name collision:** existing `playos-dev deploy`
  is the shell/compositor/overlay **hot-swap** deploy (binary+assets); the S94 command is
  `playos-dev games deploy` (see Decision 2). `games` actions today: `list|launch|terminate`
  (`games_launch {"id"}`, `games_terminate {}`); `logs game:<id>` maps to devd
  `logs {"source":"game","game_id":...}` and log file `/data/log/game-<id>-stderr.log`.
- `playos_dev.py::_make_ustar(src_dir, out_path)` writes an **uncompressed ustar** with
  sorted dirs/files, no `./` prefix, `tarfile.add` default modes/mtimes; existing tests
  cover it. `tools/playos-dev/tests/` has 37 tests (`test_helpers.py`, `test_farm.py`).
- `playos_dev_mcp.py` exposes `dev_games` (`action: list|launch|terminate`, `id`) and
  `dev_logs`; tool list + `_call` dispatch are table-driven.
- `playos-devd` (`src/playos-devd/main.c`, C99, links `libplayos`, includes
  `playos/playos_device.h`) dispatch lives in `process_line()`; `op_hello` advertises a
  capability string array (must add `games_deploy`). Existing upload machinery:
  kinds `binary`/`assets_tar`/`update_bundle` (`devd_upload_kind_valid`,
  `devd_upload_limit`: 64/64/256 MiB, `devd_upload_name_valid`), staging
  `/data/devd/staging/<upload-id>/<name>`, `upload_begin/chunk/end`, `op_push` maps rc
  `-2 busy`, `-3 verify_failed`, `-4 denied` ("unsafe assets archive" message — make it
  kind-neutral), `-5 unsupported`. `assets_tar` extracts into `<stage>/assets` with
  `devd_tar_extract()`.
- `devd_tar_extract()` is strict ustar (types `0`/NUL/`5` only; symlink/hardlink/device
  rejected; rejects absolute and `..`; single entry ≤ `DEVD_MAX_UPLOAD`), **but** it
  ignores header modes (always writes 0644) and does not reject `.`/leading `./` segments;
  long-name (PAX/GNU) entries are rejected (255/300 name limit). S94 must preserve
  executable bits for game payloads.
- `devd_game_id_valid()` today only checks `[A-Za-z0-9._-]{1,127}` and **accepts `.`,
  `..` and leading dots** — stricter than S91 `manifest.SAFE_ID_RE`
  `^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$` + no `..`. Fix it first (it is also used by
  `games_launch`, `games` scan, `logs game:<id>`).
- `op_games` scans `/data/games/*/manifest.json` (`id`/`name`/`version`, `running` via
  `cmdline_contains("/data/games/<id>/")`); `op_games_launch` sends `LaunchGame` on the
  control socket; `op_games_terminate` sends `TerminateGame` (returns `not_running` if no
  game). Helpers `find_game_pid`/`find_running_game` exist.
- `op_status` returns device model/kernel/os_version, profile, boot_id, caps; it has **no
  arch/api field** today. Devd is compiled for the image (x86_64; use compile-time
  `__x86_64__`/`__aarch64__`) and links `libplayos`; include `playos/playos.h` for
  `PLAYOS_API_VERSION` (=1).
- S91 CLI (`sdk/bin/playos`, stdlib-only Python 3, `sdk/py/playos_cli/`) has
  `templates list/new/validate/build/run/test/doctor/sdk info` plus S93 `pkg/store/publish`
  and S92 `sdk_manifest`. `cli.py cmd_run` currently exits 2 for `--profile device`
  ("not implemented until Sprint 94"); `run.py` docstring says the same.
  `run.stage_payload(project, build_dir, artifact)` creates `<build_dir>/game-payload`
  with `bin/game` (chmod 0755), `manifest.json`, `assets/`, `resources/` — it hard-codes
  `bin/game`; deploy staging must place the artifact at `manifest["executable"]`.
  `manifest.validate_manifest(..., installed_dir=)` checks id==dir and executable
  existence/exec bit; `manifest.is_safe_id`; `errors.CliError(message, code, exit_code,
  hint, extra)`; JSON envelope `{ok:false,error:{code,message,hint?},errors?}`; exit codes
  0 ok / 1 failure / 2 usage (plus S93 `pkg package` 0/2/3/4).
- S93 `package.py` has `verify_package(path, key=None, expected_arch="x86_64",
  max_api=None, sdk_root=None, env=None)` (returns metadata; checks
  structure→header→compat→signature→per-file sha256→Merkle→manifest) and
  `inspect_package`; `_parse_header` already rejects unsafe/duplicate paths; **there is no
  extraction helper** and the `.gpk` header carries **no file modes** (package-format.md).
- S92 bundle (`export-sdk-bundle.sh`) stages only `sdk/{bin,py,scripts,cmake,meson,
  frameworks-src,perf}`, `sdk/pkgconfig/playos.pc`, `templates/`, `docs/`, `samples/` — it
  does **not** ship `tools/playos-dev`. New `playos_cli` modules are picked up
  automatically by the `sdk/py` copy; `tools/check-sdk-docs.sh` in-memory compiles every
  `sdk/py/playos_cli/*.py`, `sdk/tests/*.py`, `tools/playos-dev/*.py` and checks required
  files/tokens. `.github/workflows/sdk-verify.yml` runs `sdk/tests`, CLI/pkg/store/bundle
  smokes and the checker (it does not yet run `tools/playos-dev/tests` — add a step).
- Current game deployment recipe (`playos-raylib` SKILL.md "manual tar | ssh install",
  `rogallydeveloper`) stages `bin/game`, `manifest.json`, `assets/`, `resources/`, tars,
  SSH-extracts to `/data/games/<id>.new`, renames `.old`/`<id>`/`.new`, `chmod -R a+rX`,
  then `games launch` and `tail -20 /data/log/game-<id>-stderr.log`. Both skills say the
  atomic `playos-dev games deploy` loop arrives in S94.
- Manifest identity: game directory name must equal manifest `id`; playos-init validates
  `api_version <= PLAYOS_API_VERSION` and resolves `executable` under
  `/data/games/<id>/`; manifest signatures are warn-only. Saves/cache are separate `/data`
  paths and must never be overwritten by a deploy.
- `.gpk` on-device runtime install client remains future work (S24+); S94 is a **dev-image
  deployment** path via `playos-devd` and must not pretend to be the production installer.

### Gotchas that will cost hours

- **Atomicity & save safety:** deploy to `<id>.new`, validate/chmod, then swap `<id>` →
  `<id>.old`, `<id>.new` → `<id>`, with rollback on rename failure; never touch
  `/data/saves/<id>`, `/data/cache/<id>`, or other profiles. Remove stale `.new`/`.old`
  before swapping; on success remove `.old`; on failure restore `.old` and remove `.new`.
  Staging and `/data/games` are both on `/data` (same fs) — `rename()` works; an `EXDEV`
  rename is `io_error` (no copy fallback). Avoid deleting a running game's files.
- **Validate before moving:** reject invalid manifest/id mismatch, unsafe paths, absolute
  paths, missing executable/icons, wrong architecture/api; manifest `id` must match the
  requested id (and target directory) and `executable` must resolve to a regular file inside
  the payload. Verify the tar archive itself (strict ustar, no symlinks/links, no `..`/`.`/
  leading `./`, size bounds) before extraction.
- **Executable bit survives:** `devd_tar_extract()` must apply tar modes (regular files:
  0755 if any execute bit else 0644; dirs 0755) so a Python `_make_ustar` of a payload
  keeps `bin/game` executable; `.gpk` has no modes, so `extract_package` and the devd
  deploy both chmod the manifest `executable` to 0755.
- **Do not trust client-supplied paths:** devd must validate `game_id` (aligned strict id
  rule — fix `devd_game_id_valid` first), resolve only under `/data/games`, reject symlink
  escapes (`lstat`/`realpath`), accept `path` only under `/data/devd/staging/`, and never
  let a game payload write outside its `.new` directory.
- **Running game conflict:** if game `<id>` is currently running (`cmdline_contains(
  "/data/games/<id>/")`), default is refuse with `game_running`; `replace_running:true`
  sends `TerminateGame` and polls up to 5 s (100 ms interval) until the process is gone,
  else `game_running`. Document this policy in the protocol doc.
- **Transport/protocol compatibility:** add the new upload kind + `games_deploy` op rather
  than changing `push`/`hotswap`/`games` semantics; add `games_deploy` to the `hello`
  capability array; update `dev-companion-protocol.md` (§2 example, §4 error table, new
  §5.x op, §7 limits, `game_tar` in push §5.x, versioning note) and keep older devd
  compatibility errors actionable (`hello` capabilities checked; unknown op →
  `unsupported` with a message noting devd is too old for `games_deploy`). Dev-only paths
  and auth stay unchanged.
- **`.gpk` payload extraction:** always run S93 `verify_package` first and extract only
  verified files via a new shared helper; never deploy unverified/tampered packages; do not
  duplicate `.gpk` parser logic.
- **Standalone SDK bundle:** `playos` CLI must not shell out to `tools/playos-dev`
  (not shipped in the S92 bundle). Put the stdlib devd client in
  `sdk/py/playos_cli/device.py` (see Decision 8); keep protocol logic consistent with
  `playos_dev.py`.
- **Logs:** use existing devd/log streaming (`logs game:<id>`) rather than embedding SSH
  tail logic; handle log file absence/rotation gracefully.
- **No production path:** dev-only; do not weaken security/sandbox or expose new privileged
  ops to games. No production image/devd enablement changes.
- **Host tests link libplayos:** `test_devd` builds `main.c` with `DEVD_NO_MAIN` and links
  `${PLAYOS_LIB}`; new validation/swap helpers must be declared in `devd.h` and take a
  root parameter so they can be tested against temp directories.

---

## Implementation-readiness review (2026-12-26)

Resolved against current code; these are locked for implementation.

### `game_tar` upload kind (devd)

- Add `kind: "game_tar"` to `devd_upload_kind_valid`, `devd_upload_name_valid` (name must
  end `.tar`, same charset/length rule as `update_bundle`'s `.playosb`) and
  `devd_upload_limit` (256 MiB, same as `update_bundle`).
- On `push_end`: `devd_tar_extract()` into `/data/devd/staging/<upload-id>/game`, unlink
  the tar, return `{"path":"staging/<upload-id>/game","kind":"game","sha256":"<hex>"}`.
  Failure returns `denied` (unsafe archive) or `verify_failed` as today; make the `-4`
  message kind-neutral ("unsafe archive").
- Archive constraints: uncompressed **ustar** only (Python `tarfile.USTAR_FORMAT`);
  regular files and dirs only; no symlink/hardlink/device/fifo; no absolute/`..`/`.`/leading
  `./`/empty/control-character path components; path ≤ 255 bytes (300 with 155-byte
  prefix); single file ≤ 64 MiB; archive ≤ 256 MiB; modes restricted to 0644 (regular,
  non-exec) / 0755 (regular, exec) / 0755 dirs.

### `games_deploy` op (devd)

Request (new op, capability `games_deploy`):

```json
{"v":1,"id":22,"op":"games_deploy","args":{
  "id":"com.example.game",
  "path":"staging/u-12/game",
  "replace_running":false
}}
```

- `replace_running` is optional, default `false`.
- `path` must resolve (via `devd_path_join("/data/devd", ...)`) to a directory under
  `/data/devd/staging/` (check resolved prefix → else `denied`); missing → `not_found`.
- Steps, in order:
  1. `id` validated by the tightened `devd_game_id_valid` → `bad_request`.
  2. Read `<payload>/manifest.json` (cap 256 KiB) → `invalid_manifest` if missing/unparseable/
     not an object; require string `id`, `name`, `version`, `executable`, `architecture`
     and integer `api_version >= 1`; `id` safe and equal to request `id` → `id_mismatch`;
     `executable` relative safe path (no absolute/`..`/`\`/empty/`.` segments) resolving to
     a regular file inside the payload (`lstat` + `realpath` confinement) →
     `missing_executable`/`unsafe_path`; optional `icon` relative safe path and present
     regular file → `invalid_manifest`; `architecture` == device arch (`x86_64`; compile-time
     macro) → `arch_mismatch`; `1 <= api_version <= PLAYOS_API_VERSION` → `api_too_new`.
     Cloud arrays are validated by the CLI/libplayos, not rejected here beyond type checks.
  3. Running-game policy on `/data/games/<id>/` per Gotchas (`game_running` or terminate +
     poll ≤ 5 s).
  4. `chmod 0755` the manifest `executable`; all other extracted files stay 0644/0755 as
     extracted; reject any non-regular file/symlink in the payload tree (defence in depth).
  5. Atomic install under `/data/games`: remove stale `<id>.new`, `rename(stage,
     <id>.new)`, remove stale `<id>.old`, if `<id>` exists `rename(<id>, <id>.old)`,
     `rename(<id>.new, <id>)`; on error restore `<id>.old` → `<id>`, remove `<id>.new`,
     return `io_error`; on success remove `<id>.old` and the stage's parent upload dir.
  6. Audit log a `games_deploy id=… version=… replaced=… files=… bytes=…` line.
- Success result:

```json
{"id":"com.example.game","name":"…","version":"1.0.0",
 "path":"/data/games/com.example.game","replaced":true,
 "previous_version":"0.9.0","files":12,"bytes":3481234}
```

`previous_version` is `null` when there was no previous install; `replaced` is true when a
previous directory was swapped out; `files`/`bytes` count regular files in the installed
tree.

- Add device facts to `status` (additive): `device.architecture` (`x86_64`) and
  `device.api_version` (`PLAYOS_API_VERSION`), so clients can pre-check and report.
- New devd error codes (documented in `dev-companion-protocol.md` §4): `invalid_manifest`,
  `id_mismatch`, `missing_executable`, `unsafe_path`, `arch_mismatch`, `api_too_new`,
  `io_error` (plus existing `game_running`, `not_found`, `denied`, `bad_request`).

### Client surfaces

- **`playos-dev games deploy <path>`** (`tools/playos-dev/playos_dev.py`): `<path>` is a
  staged payload directory (`bin/game`, `manifest.json`, `assets/`, `resources/`) or an
  uncompressed `.tar` (ustar). Read `manifest.json` locally (dir or tar member) to derive
  `id`/`version` unless `--id` is given; build a ustar in a temp file when given a dir
  (`_make_ustar`), `Client.push(tar, "game_tar", name="game.tar")`, then
  `request("games_deploy", {"id","path","replace_running"})`. Flags: `--id`,
  `--replace-running`; uses the existing global `--host/--direct/--port/--token/
  --token-file/--json`. JSON output is the devd result plus `{"uploaded": {…}}`. Error
  exit 1 with `playos-dev: <code>: <message>` on stderr (existing contract).
- **MCP**: extend `dev_games` with `action: "deploy"` and properties `path` (payload dir or
  tar), `id` (optional), `replace_running` (bool); keep `list|launch|terminate` unchanged.
  `dev_logs` already covers `game:<id>`; document the deploy action in the tool description.
- **`playos deploy <project-dir|file.gpk>`** (`sdk/py/playos_cli`): new module
  `deploy.py` + `device.py`; flags `--host HOST` (SSH target, required unless `--direct`),
  `--ssh-user` (default root), `--ssh-port` (default 22), `--token`, `--token-file`,
  `--direct`, `--port` (default 7788), `--key` (`.gpk` verify key), `--replace-running`,
  `--no-build` (project input; default builds the device profile with `--variant` /
  `--build-dir` like `playos build`), `--json`.
  - Project input: validate manifest (`validate_manifest(root=project, max_api=SDK API)`),
    build if needed (`build.run_build(project, "device", …)` or reuse
    `build.resolve_artifact` when `--no-build`), stage a payload dir under a temp dir with
    the artifact at `manifest["executable"]` (0755), `manifest.json`, and `assets/`/
    `resources/` when present (generalise `run.stage_payload` to the manifest executable
    path), make a ustar, push `game_tar`, call `games_deploy`.
  - `.gpk` input: verify with S93 `verify_package` (default dev key or `--key`), check
    `installed_manifest.id`, extract verified files with the new
    `package.extract_package(path, dest, key=…)` (verify-then-extract re-hashing each blob
    while writing; set the manifest executable 0755, other files 0644, dirs 0755), make a
    ustar, push, deploy. Never deploy an unverified/tampered package.
  - Success JSON: `{"ok":true,"input","kind":"project|gpk","id","version","path",
    "files","bytes","replaced","previous_version","archive_sha256","device"}` (device =
    `status.result.device` fields captured over the same connection).
  - Exit codes: 0 ok, 1 validation/device/deploy failure, 2 usage; error codes:
    `usage`, `invalid_manifest`, `missing_executable`, `unsafe_path`, `invalid_signature`,
    `arch_mismatch`, `api_too_new`, `game_running`, `not_a_dev_device` (hello missing
    `games_deploy` capability), `device_unreachable`, `deploy_failed`.
- **`playos run --profile device`** (extends `cmd_run`): same device flags plus
  `--build|--no-build`, `--variant`, `--build-dir`, `--timeout S` (default 10; `0` = return
  after launch ack), `--lines N` (default 50). Flow: deploy (as above) → `games_launch` →
  if timeout > 0 follow `game:<id>` logs for up to `--timeout` seconds (print lines; print
  to stderr in `--json` mode and include the last `--lines` in `log_tail`), report
  `{"ok":true,"profile":"device","id","deployed":{…},"launch":{…},"log_tail":[…],
  "timed_out":bool}`. A launch failure after a successful deploy is `run_failed` (exit 1)
  with the deploy result included; the installed game stays deployed.
- **`playos logs <id> --profile device`**: device flags plus `--lines N` (default 50),
  `--follow`, `--level`, `--grep`, `--since-boot`; proxies devd `logs` (`source:"game"`,
  `game_id:<id>`) using the same transport; JSON returns the devd tail result; `--follow`
  streams lines to stdout (non-JSON) until Ctrl-C and sends `logs_stop`.
- **Transport (`sdk/py/playos_cli/device.py`)**: stdlib-only devd client mirroring
  `playos_dev.py` — SSH `-L 127.0.0.1:<local>:127.0.0.1:7788` tunnel (preferred), token via
  `--token` > `--token-file` > `PLAYOS_DEV_TOKEN` > `ssh root@host cat
  /run/playos/devd.token`; `--direct --port` for a pre-tunnelled/test target; JSON-lines
  framing; `hello` capability check (`games_deploy` required for deploy/run); `push` with
  base64 chunks (64 KiB) + sha256; request/response and `logs` event stream with
  `logs_stop`; timeouts (hello 5 s, idle 30 s) and clean socket/tunnel teardown. No
  dependency on `tools/playos-dev`.

### Tests / fakes

- **Python fake devd server** (shared by both clients; in `sdk/tests/` and
  `tools/playos-dev/tests/`, or one fixture copied): a `socketserver` TCP server
  implementing `hello` (token check, capability list), `push_begin/chunk/end` (sha256,
  size, raw optional), `games_deploy` (fake install dir under a temp root or canned
  result/errors), `games_launch`, `games_terminate`, `logs` tail/follow + `logs_stop`.
  Tests: happy path project deploy, `.gpk` deploy (real S93 key/package round-trip),
  tampered `.gpk`/`invalid_signature` rejected before push, id mismatch, unsafe tar path,
  missing executable, arch mismatch, `game_running` with/without `--replace-running`,
  capability missing → `not_a_dev_device`, connection failure → `device_unreachable`,
  JSON envelope/exit codes, logs tail/follow, `run --profile device` timeout 0 and
  follow modes.
- **C host tests** (`test_devd`): `game_tar` kind/name/limit; tar extraction modes
  (0644/0755) and rejection of `./`, `.` segments, symlinks, `..`; tightened
  `devd_game_id_valid` (rejects `.`, `..`, leading dot, slash, empty; accepts valid ids);
  manifest validation helper (valid, missing fields, id mismatch, unsafe executable, icon,
  arch, api); atomic swap helper against temp roots (fresh install, replace preserving
  `.old` rollback on injected rename failure, stale `.new`/`.old` cleanup, saves/cache
  untouched).
- **Device/emulator**: if the Ally is reachable (`playos-dev --host <ally> doctor`), deploy
  a template/sample (e.g. `gl-wsi-demo` or `sdk-reference`) via `playos deploy` and via
  `.gpk`, then `playos run --profile device --timeout 10`, verify `/data/games/<id>` files/
  exec bits/version, saves untouched, `playos logs <id> --profile device`, invalid payload
  rejection leaves the previous install intact and `game_running` behavior; record commits,
  JSON output, log lines and any parked checks. No dev device → fake-devd tests + explicit
  parked note.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 94 — SDK Device Deploy, Run and Log Loop.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-94.md (including the
2026-12-26 readiness review), playos-spec/src/dev-companion-protocol.md,
playos-tools/tools/playos-dev/playos_dev.py + tests + playos_dev_mcp.py,
playos-refdistro/src/playos-devd/main.c + devd.h + tests/test_devd.c, S91/S93 CLI modules
(sdk/py/playos_cli/{cli,run,package,manifest,errors}.py), and the skill device sections.
Implement per the locked decisions and wire contract in the sprint: devd game_tar upload
kind + hardened tar/id/manifest validation + games_deploy atomic install + capability/status
fields + C tests; playos-dev games deploy + MCP action; playos CLI device client
(sdk/py/playos_cli/device.py), deploy.py (project + verified .gpk via package.extract_package),
run --profile device, logs --profile device; update dev-companion-protocol.md,
package-format.md note, docs/skills/checker/CI; verify with host tests, fake-devd tests and
a dev device if available; close out Result/roadmap/STATUS/feature-page/pins. Do not add a
production .gpk client or change sandbox/init.
```

---

## Decisions locked

1. **Dev-only path:** game deployment runs through `playos-devd` on dev images only, using
   the existing authenticated devd transport; production images have no devd and no new
   privilege.
2. **Device ops/upload kind:** add upload kind `game_tar` (uncompressed ustar, `.tar`,
   ≤ 256 MiB) and op `games_deploy` to `playos-devd`; add `games_deploy` (and `status`
   device arch/api fields) additively, keeping `games`/`games_launch`/`games_terminate`/
   `logs`/`push`/`hotswap` compatibility. `playos-dev` exposes `games deploy` (existing
   `playos-dev deploy` stays the shell hot-swap). SDK CLI exposes `playos deploy`,
   `playos run --profile device`, `playos logs --profile device`.
3. **Inputs:** `playos deploy` accepts a project directory (built device artifact or
   existing build via `--no-build`) or a `.gpk`; for `.gpk`, verify signature/hashes via the
   shared S93 verifier and extract via a new `package.extract_package` before staging; never
   deploy an unverified package. `playos-dev games deploy` takes a staged payload directory
   or ustar `.tar` (transport-level; project/`.gpk` staging lives in the SDK CLI).
4. **Validation/security:** enforce manifest schema (required fields/types), id == request
   id == directory, safe relative paths, no symlink escapes, executable regular file +
   0755, arch/api compatibility against compile-time device values; target install root is
   `/data/games/<id>` with `.new`/`.old` swap; tighten `devd_game_id_valid` to S91's rule.
5. **Save safety/atomicity:** never touch saves/cache/other profiles; default refuse running
   same-id game with `game_running`, `replace_running:true` terminates and waits ≤ 5 s;
   swap atomically and restore prior directory on failure; clean temporary stage on error
   and stale `.new`/`.old` before/after swap.
6. **CLI/MCP contract:** `playos` and `playos-dev` return stable exit codes and `--json`
   results (exact codes in the readiness review); MCP extends `dev_games` with a `deploy`
   action; document examples; `playos-dev` and SDK CLI protocol logic both covered by
   fake-devd tests.
7. **Skill/docs update:** replace the manual `tar | ssh` deploy recipe in `playos-raylib`
   and `rogallydeveloper` with the new CLI/devd commands (keep a fallback note only if
   needed); update `playos-sdk` skill, `docs/sdk.md`, `docs/packaging.md`,
   `docs/quickstart.md`, `README.md`, `AGENTS.md`, `.github/copilot-instructions.md`,
   `tools/check-sdk-docs.sh` (required modules/tests/tokens, remove stale S94 planned
   text), and the `sdk-verify` workflow (add `tools/playos-dev` tests);
   `playos-spec/src/dev-companion-protocol.md` gets the exact wire contract;
   `package-format.md` gets a note on extraction modes. No claims of production store
   install.
8. **Transport ownership:** the SDK CLI ships a stdlib devd client in
   `sdk/py/playos_cli/device.py` (works from the S92 standalone bundle, which does not
   contain `tools/playos-dev`); `playos-dev` keeps its own transport. Both are tested
   against a fake devd server; wire constants/shape documented in the protocol doc.
9. **Documented payload modes:** tar extraction preserves execute bits (0755/0644);
   `.gpk` extraction (no modes in GPK1) sets the manifest executable 0755 and everything
   else 0644; devd `games_deploy` enforces the executable 0755 as defence in depth.

---

## Design

### Device deploy flow

```text
playos [deploy|run --profile device] <project|file.gpk> --host <ally>
  ├─ resolve/build device payload (or verify .gpk + extract verified files)
  ├─ validate manifest id/fields/executable/assets + safe paths locally
  ├─ create uncompressed ustar (manifest.executable 0755) in temp dir
  ├─ push game_tar (sha256, base64 chunks or raw) via devd transport
  └─ request games_deploy {id, path:"staging/<upload>/game", replace_running}
       ├─ validate id/path/manifest/executable/icon/arch/api in /data/devd staging
       ├─ if same-id game running: refuse (game_running) or TerminateGame + poll ≤ 5 s
       ├─ chmod manifest executable 0755; verify tree regular-files-only
       ├─ swap /data/games/<id>.new → <id> (preserve `.old` for rollback)
       └─ return {id,name,version,path,replaced,previous_version,files,bytes}
  ├─ playos logs <id> --profile device -> devd logs game:<id> (tail/follow)
  └─ playos run --profile device: build/deploy + games_launch + tail log --timeout S
```

- `game_tar` layout matches existing game payload: `manifest.json`, the manifest
  `executable` (usually `bin/game`), `assets/`, `resources/`, and any extra safe files; tar
  is built sorted with no `./` prefix (`_make_ustar` / Python `tarfile.USTAR_FORMAT`).
- Prefer the single tar upload over many small requests; enforce size limits server-side;
  report clear errors (`invalid_manifest`, `id_mismatch`, `missing_executable`,
  `unsafe_path`, `arch_mismatch`, `api_too_new`, `game_running`, `io_error`, `not_found`,
  `denied`; `push_end` keeps `verify_failed`/`denied` for bad archives).
- Device target check: devd `status` exposes `device.architecture`/`device.api_version`;
  CLI compares manifest fields and warns/refuses mismatch (server also rejects with
  `arch_mismatch`/`api_too_new`).
- Logs: reuse `playos-dev logs game:<id>`/devd log tail; CLI `playos logs --profile device`
  proxies serialized lines/JSON; support `--follow`/`--lines` where transport supports.

### Protocol document changes (`dev-companion-protocol.md`)

1. §2 capabilities example adds `games_deploy` (actually list it, and note the status
   `device.architecture`/`device.api_version` additive fields).
2. §4 error table adds `invalid_manifest`, `id_mismatch`, `missing_executable`,
   `unsafe_path`, `arch_mismatch`, `api_too_new`, `io_error`, and notes `game_running`
   (existing) for deploy.
3. Push section: document `kind: "game_tar"` (name ends `.tar`, 256 MiB, uncompressed ustar,
   modes 0644/0755, extraction to `staging/<id>/game`, result
   `{"path","kind":"game","sha256"}`).
4. New section `### 5.22 games_deploy` (number after the last existing op; re-check numbering
   at implementation time) with the request/response/errors and the running-game policy.
5. §7 limits: `game_tar` 256 MiB; single archive file ≤ 64 MiB; path ≤ 255 bytes.
6. §9 versioning: additive op/capability note.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `src/playos-devd`: `game_tar` upload kind; `devd_tar_extract` mode preserve + `.`/`./` rejection; tighten `devd_game_id_valid`; server-side manifest/path/arch/api validation helper; `games_deploy` op with running policy + atomic swap/rollback (`devd.h` helpers parameterised by root); `status` device arch/api; hello capability; host tests in `tests/test_devd.c`; update devd docs/AGENTS and dev-image notes; update skills deployment recipe. |
| `playos-tools` | `sdk/py/playos_cli/device.py` devd client; `deploy.py` (project staging via generalised `run.stage_payload`, `.gpk` verify + `package.extract_package`); CLI `deploy`, `run --profile device`, `logs --profile device`; `package.py extract_package`; `sdk/bin/playos`/help text/version; `tools/playos-dev` `games deploy` + MCP `dev_games` deploy; tests (`sdk/tests`, `tools/playos-dev/tests`) with fake devd; docs/checker/CI updates. |
| `playos-spec` | `dev-companion-protocol.md` wire contract; `package-format.md` extraction-modes note; close-out Result (no production package-client claim). |
| `playos-memorymap` | Close-out SDK feature page/STATUS/pins only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S94-T1 | Devd: `game_tar` upload kind + tar mode/path hardening + tightened id validation; manifest/path/arch/api validation; `games_deploy` with running policy, atomic `.new`/`.old` swap/rollback, status arch/api, capability; C host tests | `playos-refdistro` | done |
| S94-T2 | SDK CLI: `playos_cli/device.py` transport, `package.extract_package`, `deploy.py`, `playos deploy`, `playos logs --profile device`; fake-devd tests | `playos-tools` | done |
| S94-T3 | `playos-dev games deploy` + MCP `dev_games` deploy; `playos run --profile device` (build/deploy/launch/tail); tests | `playos-tools` | done |
| S94-T4 | Protocol/package docs, skills (replace manual tar/SSH), docs/checker/CI updates, device/emulator validation, close-out Result/pins/roadmap/STATUS/feature-page | `playos-refdistro`, `playos-tools`, `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-dev games deploy <payload-dir|tar>` / `playos deploy <project|.gpk> --host
   <dev>` installs a valid payload or verified `.gpk` to `/data/games/<id>` on a dev
   device/emulator, preserving saves/cache and returning structured success metadata;
   invalid/tampered payloads (including bad `.gpk` signatures, unsafe tar paths, id
   mismatch, missing executable, arch/api mismatch) are rejected before modifying the
   installed game.
2. Atomic swap/rollback works (simulated rename failure leaves the previous install
   intact); a running same-id game is refused with `game_running` by default and
   terminated/waited (≤ 5 s) with `replace_running`; path traversal/symlink/`..` id/unsafe
   manifest cases are rejected by devd server-side validation with host tests; stale
   `.new`/`.old` handling and saves/cache preservation are tested.
3. `playos deploy`, `playos run --profile device`, and `playos logs <id> --profile device`
   work end-to-end (or fake-devd transport tests + explicit device evidence) with the
   documented JSON envelope/exit codes; existing `playos-dev` ops (`games`, `logs`, `push`,
   `hotswap`, `deploy`, MCP) remain compatible, and the new MCP `dev_games` deploy action
   works.
4. `dev-companion-protocol.md` documents the exact new upload kind/op/errors/limits and
   the `playos-raylib`/`rogallydeveloper`/`playos-sdk` skills use the new deploy/run/log
   commands instead of manual tar/SSH snippets; docs explain dev-only scope and no
   production package install; `tools/check-sdk-docs.sh` is green.
5. Tests cover CLI/MCP payload handling, `.gpk` verification/extraction reuse, fake-devd
   protocol round-trips, devd validation/tar/swap helpers and error paths; results/evidence
   (device log, CLI JSON, installed payload check) recorded.
6. Result records commands, commits/pins, device/emulator evidence and any parked checks.

---

## Test Strategy

- **Host/Python:** `cd playos-tools && python3 -m unittest discover -s sdk/tests` and
  `cd playos-tools/tools/playos-dev && python3 -m unittest discover -s tests`; fake-dev
  tests for project/`.gpk` staging, manifest validation, push/`games_deploy` request/
  response, running-game policy, logs tail/follow, JSON/exit codes; `python3 -m py_compile`
  via the checker.
- **Host/C:** `cmake --build playos-refdistro/src/playos-devd/build --target test_devd &&
  playos-refdistro/src/playos-devd/build/test_devd` (new: `game_tar` kind/name/limit, tar
  modes/rejections, id rule, manifest validation, swap/rollback on temp roots); keep the
  existing devd tests green; cross-build devd via the target build or CMake.
- **Emulator/device:** deploy/run/log smoke on dev Ally (`playos-dev --host <ally> doctor`
  first) with a project and a `.gpk`; verify `/data/games/<id>` files/exec/version, saves
  preserve, invalid payload rejection, running-game policy, rollback/failure case; record
  log lines/JSON/screenshots and any parked hardware checks; emulator if devd image exists.
- **CI:** `sdk-verify.yml` adds the `tools/playos-dev/tests` run; device deploy job
  manual/self-hosted and documented (never production image).

---

## Risks

| Risk | Mitigation |
|---|---|
| Atomic swap leaves game broken or loses saves | `.new`/`.old` swap with rollback; never touch saves/cache; temp-root failure injection tests |
| Tar extraction mode/`.` regression or path traversal/id injection via new ops | Explicit mode/path rules + tests; tightened id rule; server-side id/path/manifest validation; symlink escape checks |
| Devd transport/path limit (64 MiB/256 MiB, 255-byte names) surprises large games | Documented limits and `denied`/`too_large` errors; tar built with ustar and only game payload/non-dot files; CLI reports actionable errors |
| Protocol drift between `playos-dev` and `playos_cli/device.py` | Same documented wire contract, shared fake-devd fixture/tests, checker compiles both |
| `.gpk` verification duplicated/drifted | Reuse S93 `verify_package` + new `extract_package`; reject unverified before extraction; tests |
| Production security/devd exposure | Dev-image gate unchanged; no sandbox/init changes; docs explicitly dev-only |
| Device/emulator unavailable for validation | Fake devd/protocol tests + explicit parked hardware evidence in Result/STATUS |

---

## Result

**Closed:** 2026-12-26 — dev-only atomic game deploy/run/log loop implemented and verified
on host/fake devd; real-device capability path checked on the Ally (old devd), full
on-device deploy parked until a dev image carries the new devd.

**Commits:** `playos-refdistro` `c898d19` (devd `game_tar` upload kind + tar/id/manifest
validation + `games_deploy` atomic install + tests; skills), `playos-tools` `05cd3c0`
(SDK CLI `deploy`/`run --profile device`/`logs --profile device`,
`playos_cli/{device,deploy}.py`, `package.extract_package`, `playos-dev games deploy` +
MCP, docs/checker/CI), `playos-spec` (this close-out + protocol/package docs); pins updated
in `playos-refdistro/versions.lock`.

**What changed**

- `playos-devd` (`src/playos-devd/main.c`, `devd.h`, `tests/test_devd.c`): upload kind
  `game_tar` (`.tar`, 256 MiB, extracted to `staging/<upload-id>/game`); strict ustar
  extraction preserving `0755`/`0644` and rejecting `.`/`./`/trailing-slash-on-file
  segments and nested paths without dir entries; tightened `devd_game_id_valid` (first
  char alphanumeric, no `..`); `devd_rel_path_valid`, `devd_manifest_validate` (required
  fields, id/`id_mismatch`, safe executable/icon, arch, api) and `devd_game_swap`
  (`.new`/`.old` atomic swap with rollback, stale cleanup, never touches saves/cache),
  `devd_remove_tree`; `games_deploy` op (running-game policy `game_running` or
  `replace_running` + TerminateGame wait ≤ 5 s, file/byte count, `0755` executable, audit
  log, staging cleanup); `hello` capability `games_deploy`; `status.device.architecture`
  and `status.device.api_version`; push `-4` message neutralized; host tests green.
- `playos` CLI (`sdk/py/playos_cli/{device,deploy}.py`, `cli.py`, `package.py`, `run.py`,
  `__init__.py` 0.2.0): stdlib devd client (SSH tunnel + per-boot token or `--direct`;
  select-based line reader; capability check; base64 push; logs tail/follow with duration);
  `package.extract_package` (verify then re-hash while writing; executable `0755`, other
  files `0644`); deterministic `make_ustar` (sorted ustar, `0644`/`0755`, symlink and
  long-path rejection); `playos deploy <project|.gpk>` (project staging at
  `manifest.executable`, `.gpk` verify+extract; stable JSON/exit codes),
  `playos run --profile device` (build/deploy/launch/follow `--timeout`),
  `playos logs <id> --profile device` (tail/`--follow`); `run.stage_payload` places the
  artifact at `manifest.executable`.
- `playos-dev` (`tools/playos-dev/playos_dev.py`, `playos_dev_mcp.py`):
  `games deploy <payload-dir|payload.tar>` (`--path`, `--game-id`, `--replace-running`)
  and MCP `dev_games` action `deploy`; existing `deploy` (shell hot-swap) unchanged.
- Docs/skills: `dev-companion-protocol.md` (§2 capabilities, §4 error codes, §5.2 status
  fields, §5.3 `game_tar`, new §5.32 `games_deploy`, §7 limits, §8 writes allowlist, §9
  versioning) and `package-format.md` §6 extraction modes updated;
  `playos-tools/docs/{sdk,quickstart,packaging}.md`, `README.md`, `AGENTS.md`,
  `.github/copilot-instructions.md`, `tools/check-sdk-docs.sh` (315 checks, 0 failures),
  `sdk-verify.yml` (adds `tools/playos-dev` tests); `playos-raylib`, `rogallydeveloper`
  and `playos-sdk` skills use `playos deploy`/`run --profile device`/`logs`/`games deploy`
  instead of manual tar/SSH (manual fallback kept for dev images without devd).

**Verification**

- `test_devd`: `devd host tests: ok` (new: `game_tar` kind/name/limit, tar modes and
  `.`/`./` rejections, tightened id rule, rel-path rule, manifest validation, temp-root
  swap/replace/stale cleanup/missing-stage leaves install intact/saves untouched).
- SDK CLI: `python3 -m unittest discover -s sdk/tests` → 87 tests OK (16 new in
  `test_playos_device.py` against an in-process fake devd: project deploy + tar modes,
  `.gpk` verify+extract deploy, tampered `.gpk` rejected before push, `game_running` ±
  `--replace-running`, `not_a_dev_device`, `arch_mismatch` pre-check, `device_unreachable`,
  `run --profile device` timeout 0/follow, `logs` tail JSON/text + direct follow, usage
  errors, `extract_package` tamper, `make_ustar`).
- `playos-dev`: `python3 -m unittest discover -s tests` → 45 tests OK (8 new in
  `test_deploy.py`: dir/tar deploy, `--game-id` override, `--replace-running`, missing
  payload/manifest, MCP `dev_games` deploy dispatch).
- Checker: `tools/check-sdk-docs.sh` → 315 checks, 0 failures; `check-sprints.sh` 130
  docs, 0 failures; `mdbook build` OK.
- Real device (Ally `192.168.0.115`, dev image `0.3.49`, kernel 7.4, old `playos-devd`
  without S94): `playos-dev status` OK; `playos deploy /tmp/probe --no-build --host
  192.168.0.115 --json` exited 1 with `{"error":{"code":"not_a_dev_device","message":
  "device devd does not support games_deploy (too old?)","hint":"update the dev image so
  playos-devd advertises games_deploy"}}` — SSH tunnel, token, `hello` and capability
  gating verified end-to-end on hardware.
- **On-device (Ally `192.168.0.115`, dev-v0.3.41 via Internet OTA, 2026-12-27):** device
  reports `PLAYOS_VERSION=0.3.41`, `PLAYOS_CHANNEL=dev`, spec `ea1b04d`, kernel 7.4.0,
  active slot `a`; `status.device` = `{architecture:"x86_64", api_version:1}`; `hello`
  advertises `games_deploy`.
  - `playos new gl-wsi /tmp/s94-e2e --id com.example.s94test` then `playos deploy
    /tmp/s94-e2e --host 192.168.0.115 --json` → built (musl) and deployed: `kind:project`,
    `files:7`, `bytes:48677`, `archive_sha256:ece452f4…`, `replaced:false`; installed tree
    `/data/games/com.example.s94test` has `bin/game` `0755`, `manifest.json` `0644`,
    `assets/icon.png`, `resources/`, no `.new`/`.old`.
  - `playos run /tmp/s94-e2e --profile device --no-build --host 192.168.0.115 --timeout 8
    --json` → `kind:project`, `replaced:true`, `previous_version:"1.0.0"`, launch
    `{launched:true, pid:580}`, `log_tail:["[  2744.394] [INFO] [lifecycle] event:
    FOREGROUND"]`, `timed_out:true`; logs show EGL 1.5 / GLES3 (OpenGL ES 3.2 Mesa 26.3.2,
    AMD Radeon Graphics) and the X-Box 360 pad.
  - `playos logs com.example.s94test --profile device --lines 20 --json` returned the
    game's log lines (`stream_id:null`).
  - Deploying again while the game was running exited 1 with
    `{"code":"game_running","message":"game is running (use replace_running)"}`.
  - `playos pkg package /tmp/s94-e2e /tmp/s94-e2e.gpk --key /tmp/s94-key.sec` (49 files,
    sha256 `20570cb7…`) then `playos deploy /tmp/s94-e2e.gpk --key /tmp/s94-key.pub
    --replace-running --host 192.168.0.115 --json` → `kind:gpk`, `files:49`,
    `bytes:452506`, `replaced:true`, `previous_version:"1.0.0"`,
    `gpk_sha256:20570cb7…`; the running game was terminated (`pidof game` empty) and the
    installed tree replaced; a follow-up project deploy replaced it again (`replaced:true`).
  - `playos-dev --host 192.168.0.115 --json games list` lists `com.example.s94test`
    (`running:false`).
  - **Device finding fixed:** a failed `games_deploy` (`game_running`) left its
    `/data/devd/staging/<upload>` payload behind; fixed in `playos-refdistro` `bef5c98`
    (`devd_stage_cleanup` cleans the staging upload directory on every post-staging error,
    host test added; the leftover directory was removed from the Ally). Requires the next
    dev image to be picked up on-device.
- **OTA:** `dev-v0.3.39`/`dev-v0.3.40` image builds were green but their `dev-release`
  jobs failed in the first CI run of the S92 dev SDK bundle step (`--target output/ally`
  instead of `--target ally`; then missing GLFW X11/`libcurl` host dev headers); fixed in
  `playos-refdistro` `4374495`, `1bcff11`. `dev-v0.3.41` (run `52042878174`) succeeded:
  `dev-latest` manifest `0.3.41`, bundle sha256
  `cc9bae264c1b38d8177bb3bfabce8aee2b1dd66e5de725faf339907c8f323b91` (190,932,849 B),
  `ally-dev-sdk` artifact 109,686,560 B, `ally-dev-img` 402,075,862 B; the Ally applied it
  through the dev channel.
- **Parked:** emulator devd path; devd-side swap-rollback/terminate-timeout failure
  injection on hardware (covered by host tests); production `.gpk` installer (S24+).
