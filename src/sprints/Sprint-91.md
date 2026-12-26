# Sprint 91 — Unified `playos` CLI and Project Scaffolding

**Goal:** Provide one cross-platform, scriptable `playos` command for the developer project
lifecycle: list templates, create a seeded project, validate its manifest/assets, build for
device/desktop/emulator, run desktop/emulator, and check SDK health — with stable JSON output
and exit codes for AI agents.

**Primary outcome:** `$PLAYOS_SDK/bin/playos` implements `templates`, `new`, `validate`,
`build`, `run`, `doctor` and `sdk info`; all three canonical templates build through the CLI;
existing `sdk/scripts/*.sh` remain compatible; host tests cover success and failure paths.

**Status:** 🟢 Done (2026-12-26) — unified `playos` CLI, scaffolding, validation, tests and
checker/CI updates implemented; see Result.

**Sequencing:** After [Sprint 90](Sprint-90.md) (done 2026-12-26); gates S92–S95. Touches
`playos-tools` (SDK scaffolding/CLI/templates/tests/docs/checker/CI) and `playos-spec`
(close-out). Emulator/desktop invocation reuses existing refdistro scripts; no image/runtime
changes.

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
  scaffolding `sdk/{cmake,scripts,meson,frameworks-src,perf,pkgconfig/playos.pc}` (docs live
  in `playos-tools/docs/`; there is no `sdk/docs`). `sdk/bin/`, `sdk/py/` and `sdk/tests/`
  do not exist yet; `export-sdk.sh` removes only generated dirs/pcs and preserves committed
  scaffolding.
- Templates are **four** canonical projects in `playos-tools/templates/`: `gl-wsi` (CMake,
  GLES3/GL46), `raylib-game` (CMake, ES3/GL43), `sdl3-game` (Meson only, no `CMakeLists.txt`,
  `gl33`), `vulkan-wsi` (CMake, no variant). Each has `manifest.json` with placeholder
  `com.example.template-*` ids, `README.md` and `assets/icon.png`.
- `playos-tools/tools/playos-dev/` has Python CLI/MCP for device operations but no project
  scaffold/build/validate/package commands.
- `playos-spec/schemas/game-manifest-v1.json` defines the manifest contract (required:
  `id`, `name`, `version`, `executable`, `api_version`, `architecture`; optional cloud
  `leaderboards`/`achievements`). **`sdk/scripts/validate-manifest.py` already exists (S112)**
  and is used by `validate-templates.sh`/`smoke.sh`; `validate-templates.sh` also has inline
  template checks requiring 11 keys. There is no `playos` CLI validator yet.
- Existing scripts require `PLAYOS_SDK` and use isolated `PKG_CONFIG_LIBDIR`/`PKG_CONFIG_PATH`;
  `build-device.sh`/`build-desktop.sh` take `<src> [build-dir] [cmake-args...]`, default the
  build dir **relative to cwd** (`build-device`/`build-desktop`), and emit `$BUILD/bin/game`
  (CMake) or `$BUILD/game` (Meson/older samples); desktop uses host compiler +
  `PLAYOS_PROFILE=desktop` + `RAYLIB_DIR`; `build-emulator.sh <src> [build-dir]
  [runner-args...]` builds the device artifact, stages `bin/game`, `manifest.json`,
  `assets/`, `resources/`, then **execs** refdistro `scripts/emulator-run.sh` (`--timeout`,
  `--display`, `--gamepad`, `--keep`); extra args are runner args, not CMake args.
- Variants are CMake cache variables: `raylib-game` accepts
  `-DPLAYOS_RAYLIB_VARIANT=es3|gl43`; `gl-wsi` accepts `-DPLAYOS_GL_API=gles3|gl46`;
  `vulkan-wsi` and `sdl3-game` have no variant. `build-desktop.sh` is CMake-only — there is
  no Meson desktop profile (S105 deferred it), so `sdl3-game` cannot build desktop.
- `.gitignore` contains the Visual Studio `**/[Bb]in/*` rule, which currently ignores
  `sdk/bin/playos` unless an explicit negation is added.
- S90 truth gate: `tools/check-sdk-docs.sh` + `.github/workflows/sdk-verify.yml` exist and
  pass; they currently cover only `sdk/scripts`/`cmake`/`meson`/`frameworks-src`/`perf` and
  do not compile/lint `sdk/bin`, `sdk/py`, `sdk/tests` or run CLI unit tests.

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
- **`.gitignore` hides the CLI:** `playos-tools/.gitignore` has `**/[Bb]in/*`; add an explicit
  exception for `sdk/bin/playos` (and verify with `git check-ignore` / tracked-file check).
- **Four templates, profile matrix:** `sdl3-game` is Meson-only; `build-desktop.sh` is
  CMake-only, so **sdl3-game desktop is unsupported** (return a clear actionable error, exit 2,
  do not attempt CMake). Device supports all four; desktop supports the CMake templates
  (`gl-wsi`, `raylib-game`, `vulkan-wsi`); emulator uses the device build.
- **Source vs payload id rule:** source project directory names do not equal manifest ids
  (`sdk-reference` → `com.playos.sdk-reference`; template dirs → `com.example.template-*`).
  `playos validate` on a source project must check id is non-empty/path-safe (no `/`, `\`,
  `..`, whitespace/control chars); directory==id is a **staged/installed payload** check
  (`validate --installed <game-dir>` or equivalent) — do not enforce it on source projects,
  or `playos new` output, templates and CI manifest validation all fail.
- **`build-emulator.sh` boots QEMU:** it builds *and* `exec`s the runner and treats extra
  args as runner args. `playos build --profile emulator` must be build-only (device build via
  `build-device.sh`/Meson) and never boot; `playos run --profile emulator` owns staging and
  `emulator-run.sh` invocation (or `build-emulator.sh`), forwarding `--timeout/--display/
  --gamepad/--keep`. `--variant` is a CMake `-D` argument, not an env var, and cannot be
  forwarded through `build-emulator.sh`.
- **Explicit build dir:** always pass an explicit build dir to the shell scripts (default
  `<project>/build-<profile>`) — the script defaults are cwd-relative and an omitted build
  dir swallows the first extra flag as the build dir.
- **Single manifest validator:** `sdk/py/playos_cli/manifest.py` is authoritative;
  `sdk/scripts/validate-manifest.py` stays a thin argument/output-compatible wrapper so
  `validate-templates.sh`/`smoke.sh` keep working. Bundle `game-manifest-v1.json` under
  `sdk/py/playos_cli/schemas/` with a pinned SHA-256 (playos-tools CI has no
  `../playos-spec`) and a sibling byte-equality test when present.
- **JSON stays parseable:** when `--json` is passed, emit exactly one JSON object on stdout
  for success **and** failure; child script stdout/stderr and diagnostics go to stderr (or a
  bounded JSON field), never mixed into stdout.
- **Default SDK root:** when `PLAYOS_SDK` is unset, resolve the SDK root from the launcher's
  own location (`sdk/bin/playos` → `sdk/`) so `--help`, `templates list`, `new`, `validate`,
  `sdk info` work in a repo-only checkout with no exported SDK (CI). `PLAYOS_SDK` wins when
  set. `sdk info` reports unavailable exported artifacts as null/unknown rather than failing.
- **Template metadata:** use a Python registry in `playos_cli/templates.py` (not extra files
  inside template dirs) carrying id/title/description/variants/profiles/files; keep templates
  copyable as-is.
- **S90 truth gate must grow with the CLI:** extend `tools/check-sdk-docs.sh` (required
  `sdk/bin/playos`, `sdk/py/playos_cli/*.py`, bundled schema, `sdk/tests`; documented-path
  regex for `sdk/(bin|py|tests)/...`; Python compile; executable bit; CLI docs tokens) and
  `.github/workflows/sdk-verify.yml` (unit tests + headless CLI smoke). Unit tests must run
  without an exported SDK; build/Run integration checks are local/manual in S91.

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
   (`#!/usr/bin/env python3`, executable) plus package `playos-tools/sdk/py/playos_cli/`;
   preserved by `export-sdk.sh` and included in S92 bundles. Tests live under
   `playos-tools/sdk/tests/`. `.gitignore` gets an explicit `sdk/bin/playos` exception.
   SDK root resolution: `PLAYOS_SDK` env if set, else the launcher's parent `sdk/` directory.
2. **Stdlib only / no external deps:** JSON, pathlib, argparse, subprocess, unittest; no pip
   installation required. Do not require a specific workspace path. Target Python 3.8+.
3. **Commands and behavior:**
   - `playos sdk info [--json]` / `playos --version` — CLI version, SDK root, `PLAYOS_SDK`,
     exported `api_version`/`libplayos` version when present (null/unknown if not exported),
     template location, supported profiles. Works without an exported SDK.
   - `playos templates list [--json]` — deterministic template ids, descriptions, variants,
     supported profiles and required files (from the Python registry).
   - `playos new <template> <dir> [--id ID] [--name NAME] [--version VER] [--force] [--json]` —
     copy canonical template (no build dirs/registry files), substitute `manifest.json`
     `id`/`name`/`version`/`description` and occurrences of the template id/name in
     `README.md`, validate the result, refuse non-empty target unless `--force`. Default id
     when omitted: derived from target dir basename (safe slug) — invalid/unsafe → error with
     `--id` hint; no prompts.
   - `playos validate [dir] [--json] [--installed]` — validate `manifest.json` against the
     bundled `game-manifest-v1` schema/checks (required fields, types, `api_version` bounded by
     SDK `PLAYOS_API_VERSION`, safe ids, relative executable/icon paths, icon existence when
     declared, cloud arrays), plus `--installed` payload check (directory name == id, binary
     exists). Source projects do **not** require directory==id.
   - `playos build [dir] --profile device|desktop|emulator [--variant es3|gl43|gles3|gl46]
     [--build-dir DIR] [--json] [-- cmake args]` — delegate to `build-device.sh` /
     `build-desktop.sh` with an explicit build dir; variants map to CMake `-D` args
     (`PLAYOS_RAYLIB_VARIANT`/`PLAYOS_GL_API`) validated per template/profile; report artifact
     path, ABI (`musl`/`glibc`), warnings and log. `--profile emulator` is **build-only**
     (device build; no QEMU boot). Desktop is unsupported for Meson templates (`sdl3-game`)
     and returns exit 2 with a clear error.
   - `playos run [dir] --profile desktop|emulator [--build|--no-build] [runner args] [--json]` —
     default builds unless `--no-build`; desktop runs the built binary from the project cwd
     (requires a display); emulator stages the payload and delegates to `emulator-run.sh`
     (or `build-emulator.sh`), forwarding `--timeout`, `--display`, `--gamepad`, `--keep`.
     `--profile device` is not implemented until S94: exit 2 with a clear pointer.
   - `playos doctor [--json]` — checks SDK root/export state, toolchain, pkg-config isolation,
     templates dir, host tools per template (CMake, Meson+ninja for `sdl3-game`,
     `wayland-scanner`, host Wayland/EGL/GLES/GL/Vulkan/ALSA dev libs, `glslangValidator`),
     and `PLAYOS_REFDISTRO`/emulator image for emulator run; actionable failures, never
     mutates.
   - `playos test [dir] [--json]` — validate + build the project's supported profiles
     (device always; desktop for CMake templates) as the default smoke gate; records
     unsupported/optional profiles explicitly.
4. **Machine contract:** every command accepts `--json`; when passed it emits exactly one
   JSON object on stdout for success **and** failure (diagnostics and delegated child script
   logs on stderr or a bounded `log` field), with stable exit codes: `0` success, `2` usage/
   invalid arguments/unsupported profile or variant/template combination, `1` validation/
   build/runtime/environment failure (document the full table in docs).
5. **Manifest schema source:** canonical contract remains
   `playos-spec/schemas/game-manifest-v1.json`. The CLI validates against a bundled copy at
   `playos-tools/sdk/py/playos_cli/schemas/game-manifest-v1.json` with a pinned SHA-256
   asserted in tests plus byte-equality against the spec copy when the sibling is present.
   `sdk/py/playos_cli/manifest.py` is the single validator implementation;
   `sdk/scripts/validate-manifest.py` delegates to it with unchanged args/output/exit.
   Do not silently relax required fields or reject schema-valid minimal manifests by requiring
   template-only keys.
6. **Backward compatibility:** existing `sdk/scripts/*.sh` and CMake variables remain valid;
   CLI wraps/uses them rather than forking behavior. `--variant` maps to CMake `-D` args per
   template (`raylib-game`: `PLAYOS_RAYLIB_VARIANT=es3|gl43`; `gl-wsi`:
   `PLAYOS_GL_API=gles3|gl46`; `vulkan-wsi`/`sdl3-game`: none), rejected where unsupported.
7. **Templates are canonical in `playos-tools/templates/`;** `playos new` copies from resolved
   templates and never edits the template itself. S92 will include templates in standalone
   bundles.
8. **Template registry in Python:** metadata lives in `playos_cli/templates.py` (id, title,
   description, variants, supported profiles, required files) — no extra metadata files inside
   template directories. Templates stay copyable as-is.
9. **Profile support matrix:** device = all four templates; desktop = `gl-wsi`, `raylib-game`,
   `vulkan-wsi` (CMake; `sdl3-game` desktop unsupported); emulator = device build for all four
   (runtime needs the emulator image). `playos test` follows this matrix.
10. **Docs/truth gate:** S91-T4 updates `README.md`, `AGENTS.md`,
    `.github/copilot-instructions.md`, `docs/sdk.md` (CLI command reference) and template
    READMEs, moving the CLI from planned S91 to implemented (planned becomes S92–S95); no
    standalone `docs/quickstart.md` is required (deep quickstart/cookbook stays S95).
    `tools/check-sdk-docs.sh` and `.github/workflows/sdk-verify.yml` are extended for the CLI
    (required files, documented paths, Python compile, executable bit, unit tests, headless
    CLI smoke).

---

## Design

### Architecture

```text
sdk/bin/playos                  executable Python launcher (resolves $SDK/py on sys.path)
sdk/py/playos_cli/
  __init__.py
  cli.py                        argparse dispatch / --json / exit codes / error envelope
  templates.py                  template registry, path resolution, copy/substitute
  manifest.py                   manifest/asset validation against bundled schema
  schemas/game-manifest-v1.json bundled copy (pinned SHA-256)
  build.py                      profile/variant delegate to sdk/scripts (explicit build dir)
  run.py                        desktop/emulator launch (device -> S94 pointer)
  doctor.py                     SDK/prerequisite checks
  sdk_info.py                   SDK root/version/manifest/template resolution
sdk/tests/test_playos_cli.py    stdlib unittest + fixture project/template tests
sdk/scripts/validate-manifest.py  thin wrapper over playos_cli.manifest (compatible CLI)
docs/sdk.md                     CLI command reference (deep quickstart stays S95)
tools/check-sdk-docs.sh + .github/workflows/sdk-verify.yml  extended for CLI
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
| `playos-tools` | Add `sdk/bin/playos`, `sdk/py/playos_cli/` (+ bundled schema), `sdk/tests/`; template registry; manifest validation (single source; `validate-manifest.py` wrapper); `.gitignore` exception; build/run/doctor delegation; docs + template README updates; extend `tools/check-sdk-docs.sh` and `.github/workflows/sdk-verify.yml`; keep `sdk/scripts/*.sh` behavior compatible. |
| `playos-spec` | Close-out Result and any CLI/manifest specification notes. |
| `playos-memorymap` | Close-out SDK feature-page/STATUS/pins updates only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S91-T1 | Add stdlib Python CLI package/launcher (`.gitignore` exception, launcher, SDK-root resolution), `sdk info`, `templates list`, `doctor`, JSON-on-success-and-failure output/exit-code contract and path resolution | `playos-tools` | done |
| S91-T2 | Implement `new` + Python template registry/substitution and `validate` (bundled schema + checks, source vs `--installed` id rule, bundled schema SHA/equality tests, cloud arrays), make `validate-manifest.py` delegate; add fixtures and tests | `playos-tools` | done |
| S91-T3 | Implement `build`, `run` (desktop/emulator), and `test` delegation for the four-template/profile/variant matrix (build-only emulator build, explicit build dir, artifact/ABI reporting); keep shell scripts compatible; extend `check-sdk-docs.sh` + `sdk-verify.yml`; add tests | `playos-tools` | done |
| S91-T4 | Update SDK README/AGENTS/docs/template READMEs (implemented vs planned S92–S95) and close-out Result/pins/STATUS/feature-page links | `playos-tools`, `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `sdk/bin/playos` implements `sdk info`, `templates list`, `new`, `validate`, `build`, `run`
   (desktop/emulator), `test`, `doctor` with documented behavior/exit codes and `--json`;
   `--json` emits one valid JSON object on stdout for both success and failure.
2. `playos new` creates valid projects from all four templates; `playos validate` passes them
   and rejects invalid manifests (path-unsafe/empty id, missing required fields, missing
   declared icon, bad executable/icon paths, unsupported `api_version`, malformed cloud
   arrays) with clear errors; `--installed` checks id==directory and the payload binary;
   fixtures/tests cover both cases.
3. Build matrix verified through the CLI: **device** for all four templates and
   `sdk-reference`; **desktop** for `gl-wsi`, `raylib-game` and `sdk-reference` (`vulkan-wsi`
   if host Vulkan is present; `sdl3-game` desktop returns exit 2 with a clear unsupported
   error); **build --profile emulator** builds the device artifact without booting QEMU;
   **run --profile emulator** delegates to `emulator-run.sh`/`build-emulator.sh` (may be
   gated on the emulator image/KVM budget and recorded as such).
4. Existing `sdk/scripts/build-{device,desktop,emulator}.sh`, `smoke.sh`,
   `validate-templates.sh` and `validate-manifest.py` still pass; no duplicated profile/env
   behavior; validator parity test passes.
5. Host tests (`sdk/tests/`) pass with stdlib Python only and without an exported SDK; CI
   runs them plus headless CLI smoke (`--help`, `templates list --json`, template
   validation); extended `tools/check-sdk-docs.sh` passes locally and in CI.
6. Docs (`README.md`, `AGENTS.md`, copilot instructions, `docs/sdk.md`, template READMEs)
   describe the implemented CLI and label S92–S95 as planned; S90 checker tokens still pass.
7. Result records commands, test counts, build-matrix evidence, any parked
   emulator/display checks and pins.

---

## Test Strategy

- **Host (no exported SDK):** `python3 -m unittest discover -s sdk/tests` covering CLI
  parsing, template list/new/substitution, manifest valid/invalid fixtures, source vs
  `--installed` id rule, bundled-schema SHA-256 + sibling equality, JSON output/exit codes
  (including failure JSON), SDK-root resolution, `doctor` prerequisite failures via PATH
  stubs, and build/run command construction (mocked subprocess); CLI smoke
  (`sdk/bin/playos --help`, `templates list --json`, `validate templates/*`).
- **SDK build matrix (local, exported SDK):** `playos build` for all four templates +
  `sdk-reference`: device (all), desktop (CMake templates + sdk-reference), `sdl3-game`
  desktop unsupported error; `playos build --profile emulator` build-only; compare artifacts
  with `validate-templates.sh` expectations (musl, NEEDED libs, GL43 variant, SPIR-V).
- **Desktop runtime:** run `playos run --profile desktop` when a display is available;
  otherwise record the build-only check.
- **Emulator:** run `playos run --profile emulator` if the emulator image and KVM/TCG timeout
  budget are available; otherwise record the parked emulator check.
- **CI:** extend the S90 lightweight workflow with unit tests + headless CLI smoke (no
  exported SDK); full build matrix documented as local/manual.

---

## Risks

| Risk | Mitigation |
|---|---|
| CLI drifts from shell scripts/build profiles | Delegate to existing scripts with explicit build dir; tests run both paths; document single source of truth |
| Manifest validator diverges from spec schema | Single `playos_cli.manifest` implementation; `validate-manifest.py` wrapper parity test; bundled schema SHA-256 + sibling equality test |
| Scaffolding corrupts templates/overwrites work | Copy to temp/target safely; non-empty refusal; `--force` explicit; fixture tests; default id/path-safety tests |
| JSON/exit-code contract is inconsistent | Centralize output/exit codes in one module; JSON error envelope for every command; tests for failure paths |
| `.gitignore` hides the launcher or CI has no SDK export | Explicit `sdk/bin/playos` exception; unit tests use fixtures/mocks and run without exported SDK; CI runs unit tests + CLI smoke |
| Profile/template mismatch (Meson desktop, emulator boot during build) | Explicit four-template/profile/variant matrix; `sdl3-game` desktop error; emulator build is build-only; tests cover unsupported combos |
| Cross-platform/Windows assumptions sneak in | Stdlib pathlib/subprocess; keep shell-specific work in existing scripts; document supported hosts |
| Scope creep into packaging/deploy | `run --profile device`/package commands explicitly deferred to S93/S94 with clear errors |

---

## Result

**Closed:** 2026-12-26 — unified `playos` CLI, scaffolding, consolidated manifest validation,
host tests, checker/CI updates and documentation implemented in `playos-tools`; spec,
pin and memory-map close-out in the same change set. No runtime/image/`libplayos` changes.

### Changes

- **`playos-tools` `d64b131`**
  - `sdk/bin/playos` (`#!/usr/bin/env python3`, executable) + `sdk/py/playos_cli/`
    (`__init__.py`, `cli.py`, `templates.py`, `manifest.py`, `schemas/game-manifest-v1.json`,
    `build.py`, `run.py`, `doctor.py`, `sdk_info.py`, `errors.py`) — stdlib Python 3.8+ CLI:
    `templates list`, `new`, `validate` (`--installed`), `build`, `run` (desktop/emulator),
    `test`, `doctor`, `sdk info`, `--version`. `PLAYOS_SDK` wins; otherwise the SDK root
    resolves from the launcher location so commands work without an exported SDK.
  - `playos_cli/manifest.py` is the single validator (bundled schema pinned SHA-256
    `447c150b…`, byte-equality test against `playos-spec/schemas/game-manifest-v1.json` when
    the sibling exists); validates required fields/types, safe ids, relative paths, icon
    existence, `api_version` ≤ SDK `PLAYOS_API_VERSION`, cloud arrays; `--installed` adds
    id==directory + executable checks. `sdk/scripts/validate-manifest.py` is a compatible
    wrapper (same args/output/exit) so `validate-templates.sh`/`smoke.sh` are unchanged.
  - Python template registry (`templates.py`): metadata/variants/profiles/required files,
    copy/substitute (`manifest.json` id/name/version/description + README id/name
    occurrences), non-empty target refusal + `--force`, default id = target dir name
    (path-safety checked).
  - Delegation: explicit build dir (`<project>/build-<profile>` default), per-template CMake
    variant arguments validated against `CMakeLists.txt` (`es3`/`gl43` →
    `PLAYOS_RAYLIB_VARIANT`; `gles3`/`gl46` → `PLAYOS_GL_API`; Meson templates have no
    variant), artifact resolution (`bin/game` then `game`) with ELF interpreter ABI
    detection (`musl`/`glibc`/`unknown`), build warnings/log tail, child logs on stderr.
    `build --profile emulator` is build-only (device build); `run --profile emulator` stages
    `game-payload` and invokes `emulator-run.sh` (forwarding `--timeout`, `--display`,
    `--gamepad`, `--keep`); `run --profile device` exits 2 with an S94 pointer; Meson
    desktop (`sdl3-game`) exits 2 `unsupported_profile`.
  - Machine contract: `--json` emits one JSON object on stdout for success and failure
    (argparse errors included); exit `0` success, `2` usage/invalid args/unsupported
    combination, `1` validation/build/runtime/environment/doctor failure.
  - `.gitignore` exception (`!sdk/bin/`, `!sdk/bin/playos`) — the Visual Studio
    `**/[Bb]in/*` rule otherwise hides the launcher.
  - `sdk/tests/test_playos_cli.py`: 37 stdlib `unittest` tests (no exported SDK): CLI
    parsing/help/version, templates list/info, schema pin/equality, manifest valid/invalid
    fixtures, source vs installed id rule, validator wrapper parity, `new` all four
    templates/`--force`/invalid ids, build planning + variant/profile matrix, ELF ABI,
    fake-SDK CLI build/failure/artifact-missing/build-only emulator, `test`, `run` device
    error/no-display/emulator runner forwarding, `doctor` success/missing SDK/missing tool.
  - `tools/check-sdk-docs.sh` extended (required CLI files/schema/tests, `sdk/bin|py|tests`
    documented paths, `## playos CLI`/CLI docs tokens, in-memory compile of launcher/package/
    tests, launcher shebang+exec bit, `.gitignore` negation/check-ignore, workflow tokens);
    `.github/workflows/sdk-verify.yml` runs unit tests + headless CLI smoke + checker +
    manifest validation (no exported SDK).
  - Docs: `README.md`, `AGENTS.md`, `.github/copilot-instructions.md`, `docs/sdk.md`
    (`## playos CLI` section, quick-reference rows, profile/variant matrix, JSON/exit
    contract, troubleshooting rows, compatibility matrix row `playos 0.1.0`) and all four
    template READMEs updated; planned scope is now S92–S95.

### Verification

- `python3 -m unittest discover -s sdk/tests`: **37 tests, OK** (local; repo-only CI-like
  copy also 37 OK with `sdk_exported: false` in `sdk info`).
- `bash tools/check-sdk-docs.sh`: **231 checks, 0 failures** locally; repo-only copy:
  **201 checks, 0 failures**; `check-sprints.sh` (130 docs) and `mdbook build` pass at spec
  close-out.
- `.github/workflows/sdk-verify.yml` YAML parses (PyYAML) and GitHub Actions `sdk-verify`
  run `51997976310` **success**
  (https://github.com/PlayOS-Foundation/playos-tools/actions/runs/51997976310).
- Real exported-SDK matrix (freshly exported SDK, `playos new` + `validate` all four
  templates):
  - `build --profile device`: gl-wsi, raylib-game, sdl3-game, vulkan-wsi → rc 0, `abi=musl`;
  - `build --profile desktop`: gl-wsi, raylib-game, vulkan-wsi → rc 0, `abi=glibc`;
    sdl3-game → rc 2 `unsupported_profile` (expected);
  - `build --profile emulator` (raylib-game) → rc 0, `abi=musl`, build dir `build-emulator`
    without booting QEMU;
  - `test`: raylib-game `profiles_tested=[device, desktop]` rc 0; sdl3-game
    `profiles_tested=[device]` rc 0;
  - `run --profile emulator` (gl-wsi, `--timeout 60`, real emulator image/KVM): rc 0
    (`{"ok": true, "profile": "emulator", ... "exit_code": 0}`); runner log `init honoured
    playos.autostart=gl-wsi`, artifact manifest/exec/sandbox checks OK, `compositor rendered
    the game`, `emulator run PASSED`.
- `playos doctor --json` on the exported SDK: `ok: true` (all required + optional checks
  pass on this host).
- Existing scripts unchanged in behavior: `sdk/scripts/validate-templates.sh` rc 0
  (8/8 variants), `sdk/scripts/smoke.sh` rc 0 (host SDL3 tests, pkg-config isolation, LTO,
  sdk-reference device+desktop, raw WSI, all templates).
- `sdk-reference` device/desktop builds remain green through the wrapper validator.

### Parked

- `playos run --profile desktop` windowed runtime was not exercised in this headless session
  (desktop builds verified; missing-display path returns JSON `no_display` exit 1, unit
  tested).
- `run --profile device` is intentionally not implemented until Sprint 94 (exits 2 with a
  `playos-dev`/S94 pointer); device deploy/run/log loop is S94.
- Standalone SDK bundle (S92), `.gpk` packaging/store tooling (S93) and deep
  quickstart/cookbook content (S95) remain planned; `sdl3-game` has no desktop profile by
  design (S105).
- `sdk-verify` remains lightweight (unit tests + CLI smoke + doc/path/syntax/manifest
  checks, no exported SDK); full build matrix stays local/manual until S92.
