# Agent-Native SDK Surface (Sprint 137)

Status: implemented 2027-01-01. Related: [Sprint 137](sprints/Sprint-137.md),
[Sprint 130](sprints/Sprint-130.md), [Sprint 138](sprints/Sprint-138.md),
[Sprint 139](sprints/Sprint-139.md),
[`playos-tools/docs/agent-api.md`](https://github.com/PlayOS-Foundation/playos-tools/blob/main/docs/agent-api.md).

## Contract

The SDK exposes a small, deterministic, stdlib-only machine surface for agents and
automation. The CLI stays the single implementation; MCP and context wrap the same Python
functions and `--json` contracts rather than duplicating validation or build logic.

### `playos context`

`playos context [--format json|markdown] [--template ID] [--json]` emits a deterministic
`playos-sdk-context-v1` object (default markdown; `--json` is an alias for
`--format json`):

- **Fields (stable order):** `schema`, `cli_version`, `api {version, minor, libplayos,
  exported, headers, symbols}`, `profiles[{id, toolchain, script, description}]`,
  `templates[{id, title, description, build_system, variants, default_variant,
  profiles}]`, `manifest_schema`, `commands[]` (sorted CLI subcommands), `error_codes[]
  {code, kind, summary, doc}`, `limits[]`, `docs[{path, topic}]`, and, with `--template`,
  `template` (the selected entry plus `required_files`).
- **Bounds/determinism:** ≤ 96 KiB (`MAX_CONTEXT_JSON_BYTES`), no timestamps, no host
  paths beyond the SDK root, deterministic ordering; repeated runs are byte-identical.
- **API/export state:** when the SDK is exported, `api` is derived from
  `include/playos/*.h` (`playos_*` functions, `PLAYOS_*` macros, `PLAYOS_API_VERSION`,
  `libplayos` version). In an unexported checkout `api.exported` is `false`,
  `headers`/`symbols` are empty and versions fall back to bundled header/schema
  constants; nothing is fabricated.
- **Errors:** unknown `--template` exits 2 with `unknown_template`; a missing templates
  directory yields an empty list, or `templates_missing` (exit 2) when a template is
  requested.

### `playos explain`

`playos explain <code> [--json]` returns `playos-explain-v1` (`schema`, `ok`, `code`,
`kind`, `summary`, optional `hint`, `doc`, `cli_commands`). An unknown code is a
structured exit-2 error `unknown_code`.

- **Kinds:** `error` (every literal `CliError` code in `sdk/py/playos_cli/*.py` plus
  `error`; 110 entries), `check` (each `playos check` check ID in
  `check.CHECK_IDS`; 8 entries) and `asset-finding` (each `playos asset check` finding ID
  in `asset.FINDING_IDS`; 8 entries). Total 126 entries in `sdk/py/playos_cli/codes.py`.
- **Single source of truth:** host tests enforce bidirectional drift coverage — every
  source `CliError` code, check ID and finding ID has a catalogue entry, every entry kind
  is valid, and every `doc` path exists. Adding a code/check/finding requires an entry in
  `codes.py`.

### Project `AGENTS.md`

`playos new <template> <dir>` writes `<dir>/AGENTS.md` alongside the manifest, README and
`playos.lock.json`. The file is deterministic and parameterised (project id/name/version,
template/build system/variants, CLI/API versions, command loop, rules, docs; no
timestamps or absolute workspace paths). An existing file is preserved unless `--force`
is passed; identical content is a no-op. `--json` reports `agents_md`,
`agents_md_written`, `lock_path` and `lock`.

### `playos mcp`

`playos mcp` is a stdlib-only line-delimited JSON-RPC 2.0 MCP server on stdio (logs on
stderr only), protocol `2024-11-05`, `serverInfo.name` `playos-sdk`, capabilities
`tools`.

- **Methods:** `initialize`, `notifications/initialized` (no response), `tools/list`,
  `tools/call`. Unknown method `-32601`, malformed JSON `-32700`, non-object request
  `-32600`. Tool results are one `content` item `{type:"text", text:<JSON payload>}`;
  failures return `isError: true` with `{"ok": false, "error": {...}}` data.
- **Tools (17, strict `additionalProperties: false` schemas):** in-process
  `sdk_context{format?, template?}`, `sdk_explain{code}`, `sdk_templates_list{}`,
  `sdk_project_new{template, dir, id?, name?, version?, description?, force?}`,
  `sdk_validate{dir?}`, `sdk_check{dir?, report?}`, `sdk_asset_check{dir?}`,
  `sdk_logs_local{session_root?, lines?}` (default 50, max 500), `sdk_doctor{}`,
  `sdk_lock_update{dir?}`, `sdk_pkg_package{dir?, out}`,
  `sdk_pkg_verify{file}`; child-CLI `sdk_build{profile, dir?, variant?, build_dir?,
  timeout_s?}`, `sdk_run_desktop{dir?, build?, timeout_s?}`,
  `sdk_session_run{dir?, build?, no_build?, size?, no_overlay?, launch?, screenshot?,
  timeout_s?}`, `sdk_session_screenshot{dir?, launch?, size?, no_overlay?,
  timeout_s?}`, `sdk_test{dir?, profiles?, report?, runtime?, timeout_s?}`.
- **Timeouts/safety:** default 900 s for build/test, 30 s for desktop/session tools,
  cap 3600 s (`timeout_s` ≤ 3600). Long-running tools spawn
  `sdk/bin/playos <args> --json` in a child process group and kill the group on timeout
  (structured error code `timeout`). Deploy/publish/store/device/auth/install tools are
  absent; `sdk_project_new` requires `force:true` for non-empty directories; no secrets
  are emitted; stdin is consumed only as JSON-RPC lines.

### `playos session --screenshot`

`playos session [dir] --screenshot FILE [--screenshot-timeout S]` (and `playos run
--profile session --screenshot FILE`) starts the hosted session, waits for shell
readiness (and, with `--launch`, game start via `shell.log` `async: game started`,
`session.log` `GameSurfaceReady` or `compositor.log` `GAME_FOREGROUND`), snapshots
`data/profiles/*/screenshots/playos-*.png`, sends `SIGUSR1` to the shell, waits for a new
non-empty PNG plus shell log `screenshot -> ... (ok=1)`, copies it to `FILE`, validates
the PNG signature/IHDR dimensions, adds a `screenshot` object to the `--json` payload
(`path`, `source_path`, `width`, `height`, `bytes`, `sha256`, `captured_by: "shell"`) and
stops the session (exit 0). The monitoring loop is replaced by capture; the session is
always torn down. Failure codes (exit 1, structured): `shell_not_ready`,
`game_start_timeout`, `screenshot_timeout`, `screenshot_failed`. Without `--screenshot`
existing behaviour is unchanged.

## Consumers

- **S138 (recipes + procedural content kit):** extends the context/MCP surface with
  recipe validation and `sdk_asset_generate`.
- **S131 (crash reporting, optional):** adds `sdk_crash`/`sdk_report` and explain entries.
- **S139 (generated-game acceptance):** extends `sdk_test` and `playos test` with
  acceptance steps and uses `session --screenshot` for preview verification.
- **Templates/agents:** every project scaffolded by `playos new` carries its own
  `AGENTS.md`; the installed `playos` skill (`playos-skills`) routes to
  `docs/agent-api.md`.
