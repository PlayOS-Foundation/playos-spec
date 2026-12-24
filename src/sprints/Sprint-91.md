# Sprint 91 — Unified `playos` CLI and Project Scaffolding

**Goal:** Provide one cross-platform, scriptable `playos` command for the developer project
lifecycle: list templates, create a seeded project, validate its manifest/assets, build for
device/desktop/emulator, run desktop/emulator, and check SDK health — with stable JSON output
and exit codes for AI agents.

**Primary outcome:** `$PLAYOS_SDK/bin/playos` implements `templates`, `new`, `validate`,
`build`, `run`, `doctor` and `sdk info`; all three canonical templates build through the CLI;
existing `sdk/scripts/*.sh` remain compatible; host tests cover success and failure paths.

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

**Sequencing:** After [Sprint 90](Sprint-90.md) (docs/truth baseline); gates S92–S95. Touches
`playos-tools` (SDK scaffolding/CLI/templates/tests/docs) and `playos-spec` (close-out).
Emulator/desktop invocation reuses existing refdistro scripts; no image/runtime changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-tools/AGENTS.md`, `playos-tools/docs/sdk.md`,
`playos-tools/sdk/scripts/{build-device,build-desktop,build-emulator,smoke,validate-templates}.sh`,
`playos-tools/sdk/cmake/playos-toolchain.cmake`,
`playos-tools/templates/{gl-wsi,vulkan-wsi,raylib-game}/{CMakeLists.txt,manifest.json,README.md}`,
`playos-spec/schemas/game-manifest-v1.json`, and `playos-spec/src/sprints/Sprint-90.md`.

### State of the world (condensed — still authoritative)

- After S90: docs/skills are current; `sdk/scripts/build-device.sh`, `build-desktop.sh`,
  `build-emulator.sh`, `smoke.sh`, `validate-templates.sh` exist and are the build truth.
- SDK layout: generated `sdk/{toolchain,lib,include,desktop,frameworks,share}`; committed
  scaffolding `sdk/{cmake,scripts,pkgconfig/playos.pc,perf,docs?}`. `sdk/bin/` and `sdk/py/` do
  not exist yet; `export-sdk.sh` preserves committed SDK scaffolding and removes generated
  paths.
- Templates live in `playos-tools/templates/{gl-wsi,vulkan-wsi,raylib-game}`; each has
  `manifest.json` with placeholder `com.example.*` ids and an `assets/icon.png`.
- `playos-tools/tools/playos-dev/` has Python CLI/MCP for device operations but no project
  scaffold/build/validate/package commands.
- `playos-spec/schemas/game-manifest-v1.json` defines the manifest contract; existing
  `validate-templates.sh` contains a small inline Python manifest check but no shared CLI
  validator.
- Existing scripts require `PLAYOS_SDK` and use isolated `PKG_CONFIG_LIBDIR`/`PKG_CONFIG_PATH`;
  desktop uses host compiler + `PLAYOS_PROFILE=desktop` + `RAYLIB_DIR`; emulator stages
  `bin/game`, `manifest.json`, `assets/`, `resources/` and calls refdistro
  `scripts/emulator-run.sh`.

### Gotchas that will cost hours

- **Do not duplicate build logic in the CLI.** Wrap/delegate to existing scripts or shared
  helpers so profile/env/path behavior stays identical across shell scripts, CLI and S92 bundles.
- **CLI must work without optional generated artifacts for `--help`, `new`, `validate`,
  `templates list`** and fail with actionable prerequisites for `build`/`run`/`doctor`; agents
  rely on deterministic exit codes and messages.
- **Use Python 3 stdlib only** (no `click`, `rich`, `jsonschema` dependency); target Python 3.8+
  where practical and keep POSIX paths/subprocess behavior portable. Do not require a
  workspace-relative path for SDK/project operations.
- **`PLAYOS_SDK` must point at `sdk/`**; templates are at `$PLAYOS_SDK/../templates` in the
  workspace and will be at `$PLAYOS_SDK/templates` or `$PLAYOS_SDK/../templates` in S92
  bundles. Resolve templates via `PLAYOS_TEMPLATES_DIR` → `$SDK/templates` →
  `$SDK/../templates`, with a clear error listing searched paths.
- **Manifest validation must mirror `game-manifest-v1.json`**, not just check non-empty JSON;
  reject invalid ids (directory/id consistency), invalid `api_version`, missing fields,
  missing icon, absolute/`..` executable or icon paths. Keep error messages actionable.
- **Scaffold substitution must not corrupt templates:** `new` replaces `id`, `name`, `version`,
  description/readme placeholders safely and rejects overwriting a non-empty target unless
  forced. Preserve executable bits and assets.
- **`playos new` may be called from anywhere;** build/run resolve the project directory
  explicitly and never assume cwd without documenting relative path behavior.
- **Don't break `sdk/scripts/*.sh`:** existing scripts and `smoke.sh`/`validate-templates.sh`
  must keep working; add tests that run both shell and CLI paths.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 91 — Unified playos CLI and Project Scaffolding.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-91.md, then
playos-tools/AGENTS.md, docs/sdk.md, sdk/scripts/, sdk/cmake/, templates/,
playos-spec/schemas/game-manifest-v1.json and Sprint-90.

WORK ISOLATED: implement the Python CLI/scaffolding/tests/docs in playos-tools. Do not
change image/runtime behavior or implement packaging/device deploy (S92–S94); playos-spec
and playos-memorymap are read-only except coordinator close-out S91-T4.

DELIVERABLE: committed `sdk/bin/playos` + `sdk/py/playos_cli/` (stdlib only) with
templates/new/validate/build/run/doctor/sdk info commands, manifest validation against the
schema, JSON output and stable exit codes for agents, template substitution, tests, and
docs/quickstart updates. All three templates must build through the CLI for
device/desktop/emulator profiles, with existing scripts kept compatible.
```

---

## Decisions locked

1. **CLI location/name:** canonical committed executable `playos-tools/sdk/bin/playos`
   (Python 3 launcher) plus package `playos-tools/sdk/py/playos_cli/`; preserved by
   `export-sdk.sh` and included in S92 bundles. Tests live under `playos-tools/sdk/tests/`.
2. **Stdlib only / no external deps:** JSON, pathlib, argparse, subprocess, unittest; no pip
   installation required. Do not require a specific workspace path.
3. **Commands and behavior:**
   - `playos sdk info` / `playos --version` — SDK root, `PLAYOS_SDK`, manifest/version info if
     present (S92), template location.
   - `playos templates list [--json]` — template ids, descriptions, variants, required files.
   - `playos new <template> <dir> [--id ID] [--name NAME] [--version VER] [--force]` — copy
     template, substitute manifest/readme project identity, validate result, refuse non-empty
     target unless `--force`.
   - `playos validate [dir] [--json]` — validate `manifest.json` against the bundled
     `game-manifest-v1` schema/checks, executable/icon/assets paths, id/directory consistency;
     optional `--built` checks payload binary exists.
   - `playos build [dir] --profile device|desktop|emulator [--variant es3|gl43|gles3|gl46]
     [--build-dir DIR] [--json] [-- cmake args]` — delegate profile config/build to the
     existing scripts/CMake; report artifact path, ABI and warnings.
   - `playos run [dir] --profile desktop|emulator [--build/--no-build] ...` — desktop runs the
     built binary from the project cwd with resolved SDK host libs; emulator delegates to the
     existing build-emulator script/runner. `--profile device` is explicitly not implemented
     until S94 and fails with a clear pointer.
   - `playos doctor [--json]` — checks SDK root, toolchain, pkg-config isolation, templates,
     host graphics/Vulkan/Wayland/glslang prerequisites, and reports actionable failures.
   - `playos test [dir] [--json]` — build device+desktop and run validate as the default
     project smoke gate (no device/emulator unless requested by later sprints).
4. **Machine contract:** every JSON-capable command emits one JSON object/document on stdout
   when `--json` is passed (diagnostics on stderr); stable exit codes: `0` success, `2` usage/
   invalid arguments, `1` validation/build/runtime failure (document exact table in docs).
5. **Manifest schema source:** canonical contract remains
   `playos-spec/schemas/game-manifest-v1.json`. The CLI validates against a bundled copy (or
   embedded equivalent) and has a test asserting the bundled schema matches the spec copy;
   do not silently relax required fields.
6. **Backward compatibility:** existing `sdk/scripts/*.sh` and CMake variables remain valid;
   CLI wraps/uses them rather than forking behavior. `--variant` maps to
   `PLAYOS_RAYLIB_VARIANT` / `PLAYOS_GL_API` according to the template.
7. **Templates are canonical in `playos-tools/templates/`;** `playos new` copies from resolved
   templates and never edits the template itself. S92 will include templates in standalone
   bundles.

---

## Design

### Architecture

```text
sdk/bin/playos                  executable Python launcher
sdk/py/playos_cli/
  cli.py                        argparse dispatch / --json / exit codes
  templates.py                  template registry, path resolution, copy/substitute
  manifest.py                   manifest/asset validation against schema
  build.py                      profile/variant delegate to sdk/scripts or cmake
  run.py                        desktop/emulator launch (device -> S94 pointer)
  doctor.py                     SDK/prerequisite checks
  sdk_info.py                   SDK root/version/manifest/template resolution
sdk/tests/test_playos_cli.py    stdlib unittest + fixture project/template tests
docs/sdk.md / docs/quickstart   command reference & first-game flow
```

### Agent-friendly output

```sh
$ $PLAYOS_SDK/bin/playos validate --json .
{"ok": true, "project": "...", "manifest": {"id": "...", ...}, "errors": []}

$ $PLAYOS_SDK/bin/playos build --profile device --json .
{"ok": true, "profile": "device", "artifact": ".../bin/game", "abi": "musl", ...}
```

Errors include `code`, `message`, and relevant path/field; no interactive prompts. `new`
prints a deterministic next-command summary.

### Template registry

Each canonical template gets a small metadata source (either a `template.json` in the template
or a registry file) listing id/title/description/variants/files; `templates list --json`
returns deterministic entries. `new` copies only tracked project files, never build dirs, and
substitutes `manifest.json` fields and README placeholders. Reject ids with `/`, `..`, spaces or
invalid reverse-DNS characters; ensure output id matches directory expectations.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Add `sdk/bin/playos`, `sdk/py/playos_cli/`, `sdk/tests/`; template registry/metadata; manifest validation; docs/quickstart updates; update `sdk/scripts` only if shared helpers are needed while preserving behavior. |
| `playos-spec` | Close-out Result and any CLI/manifest specification notes. |
| `playos-memorymap` | Close-out SDK feature-page/STATUS updates only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S91-T1 | Add stdlib Python CLI package/launcher with `sdk info`, `templates list`, `doctor`, JSON output/exit-code contract and path resolution | `playos-tools` | not started |
| S91-T2 | Implement `new` + template registry/substitution and `validate` (schema/manifest/asset checks) with fixtures and tests | `playos-tools` | not started |
| S91-T3 | Implement `build`, `run` (desktop/emulator), and `test` delegation for all three profiles/variants; keep shell scripts compatible; add tests | `playos-tools` | not started |
| S91-T4 | Update SDK docs/quickstart/template READMEs and close-out Result/pins/STATUS/feature-page links | `playos-tools`, `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `sdk/bin/playos` implements `sdk info`, `templates list`, `new`, `validate`, `build`, `run`
   (desktop/emulator), `test`, `doctor` with documented behavior/exit codes and `--json`.
2. `playos new` creates valid projects from all three templates; `playos validate` passes them
   and rejects invalid manifests (bad id, missing fields/icon, bad paths, unsupported
   api_version) with clear errors; fixtures/tests cover both cases.
3. All three templates and `sdk-reference` build through the CLI for device/desktop; emulator
   path delegates correctly (emulator run may be gated on a built emulator image and recorded
   as such).
4. Existing `sdk/scripts/build-{device,desktop,emulator}.sh`, `smoke.sh` and
   `validate-templates.sh` still pass; no duplicated profile/env behavior.
5. Host tests (`sdk/tests/`) pass with stdlib Python only; SDK docs/quickstart commands are
   verified against the CLI and CI/path checks.
6. Result records commands, test counts, any parked emulator/display checks and pins.

---

## Test Strategy

- **Host:** `python3 -m unittest` under `sdk/tests` (or documented command) covering CLI
  parsing, template list/new/substitution, manifest valid/invalid fixtures, path resolution,
  JSON output, exit codes, `doctor` prerequisite failures; shell syntax/smoke checks.
- **SDK build matrix:** `playos test`/`build` for all three templates and profiles where SDK
  export exists; compare artifacts against `validate-templates.sh` expectations (musl,
  NEEDED libs, GL43 variant, SPIR-V).
- **Desktop runtime:** run `playos run --profile desktop` when a display/headless test seam is
  available; otherwise record the build-only check.
- **Emulator:** run `playos run --profile emulator` / `build-emulator.sh` if emulator image and
  KVM/TCG timeout budget available; otherwise record parked hardware/emulator check.
- **CI:** S90 lightweight workflow runs CLI/unit/path checks; full build matrix documented.

---

## Risks

| Risk | Mitigation |
|---|---|
| CLI drifts from shell scripts/build profiles | Delegate to existing scripts/CMake; tests run both paths; document single source of truth |
| Manifest validator diverges from spec schema | Bundle/copy schema with a test asserting equality; required-field negative tests |
| Scaffolding corrupts templates/overwrites work | Copy to temp/target safely; non-empty refusal; `--force` explicit; fixture tests |
| JSON/exit-code contract is inconsistent | Centralize output/exit codes in one module; tests for every command; document contract |
| Cross-platform/Windows assumptions sneak in | Stdlib pathlib/subprocess; keep shell-specific work in existing scripts; document supported hosts |
| Scope creep into packaging/deploy | `run --profile device`/package commands explicitly deferred to S93/S94 with clear errors |

---

## Result

**Closed:** _pending_ — fill at close-out with CLI command table, test counts, template build
evidence, docs updates, commits/pins and parked display/emulator checks.
