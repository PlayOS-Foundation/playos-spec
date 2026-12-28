# Sprint 128 — SDK Versioning, Lockfile and Cross-Platform Hosts

**Goal:** Make projects reproducibly tied to a known PlayOS SDK/image/API version and make
SDK installation/update explicit: a project lockfile, an SDK version manager in the CLI,
compatibility checks against the target image/API, and a documented host-support matrix
(Linux/WSL2 first, with native Windows/macOS host support explicitly assessed rather than
silently implied).

**Primary outcome:** `playos new` records a validated `playos.lock.json`; `playos sdk
install/use/update` can fetch/verify a standalone SDK bundle and activate it; `playos
validate`/`build`/`doctor` fail with an actionable error when the project lock, SDK
version/API minor and target image are incompatible; the supported host matrix and
WSL2 workflow are documented and tested, with native Windows/macOS deferred behind an
explicit decision/ADR.

**Status:** 🟢 Done (2026-12-28) — lockfile/compatibility, verified SDK manager/cache, host matrix/ADR-0026 and dev-latest SDK publication implemented and verified.

**Sequencing:** **Next / order 1** after S123 (done 2026-12-28). Builds on S91 (CLI),
S92 (standalone bundle/manifest/checksums), S94 (deploy loop), S122/S123
(contracts/workbench) and S95 docs; independent of ABI/runtime work. Touches
`playos-tools`, `playos-refdistro` (release metadata/CI), `playos-spec` (lockfile schema,
SDK docs/quickstart/ADR-0026), `playos-skills`, `playos-memorymap`. No platform ABI or OS
image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/docs/sdk.md` § Standalone SDK bundle / SDK-image compatibility /
playos CLI, `playos-tools/docs/quickstart.md`, `playos-tools/sdk/py/playos_cli/{{cli,sdk_info,sdk_manifest,doctor,manifest,build}}.py`,
`playos-tools/sdk/scripts/`, `playos-tools/sdk/tests/`,
`playos-refdistro/scripts/export-sdk-bundle.sh`, `playos-refdistro/versions.lock`,
`playos-spec/src/sdk-desktop-shim.md`, `sdk-emulator-profile.md`,
`playos-spec/schemas/sdk-manifest-v1.json`, `playos-skills/skills/playos/references/setup.md`,
and [`Sprint-91.md`](Sprint-91.md), [`Sprint-92.md`](Sprint-92.md).

### State of the world (condensed — still authoritative)

- `playos` CLI (`sdk/bin/playos`, stdlib Python) supports `templates/new/validate/check/
  build/run/dev/deploy/logs/profile/bench/crash/test/ci/doctor/sdk info|fetch-emulator/
  pkg/store/publish`; all commands have `--json` and stable exit codes. `playos sdk info`
  reads the bundle `sdk-manifest.json` and reports `manifest_valid`, version/API/frameworks/
  inventory; `playos doctor --verify-checksums` validates a bundle; `resolve_sdk_root`
  prefers `PLAYOS_SDK`, otherwise the launcher checkout.
- The standalone bundle is a versioned `.tar.xz` + `.sha256` with `sdk/`, `templates/`,
  `docs/`, `samples/`, `sdk-manifest.json` and `checksums.sha256`; it is currently
  downloaded/extracted manually. SDK manifests pin `sdk_version == image_version`,
  `PLAYOS_API_VERSION`/minor, `libplayos_version`, platform/arch, dependency versions,
  templates/frameworks, source commits and inventory.
- `playos-tools/.github/workflows/sdk-verify.yml` runs host CLI/fake-dev tests, packaging
  roundtrip, bundle-manifest fixture, doc checker and template manifest validation; release
  CI (`playos-refdistro`) builds/publishes SDK bundles. The SDK host toolchain is
  **Linux x86_64**; quickstart says Ubuntu/Linux host prerequisites; no Windows/macOS
  package exists.
- Projects have only `manifest.json` (game metadata + `api_version`); no lockfile records
  which SDK/image version was used. `playos validate` checks manifest API version <= SDK
  API version, but no SDK/image/lock compatibility check exists. Workspace `sdk/` exports
  commonly have no `sdk-manifest.json`; standalone bundles do. `playos sdk info` reports
  `sdk_root_source` (`PLAYOS_SDK` or `launcher`).
- Skills and docs live in `playos-skills` (`setup.md`, `sdk.md`, `raylib.md`) and
  `playos-tools/docs`; checker `tools/check-sdk-docs.sh` enforces paths/tokens.

### Gotchas that will cost hours

- **Do not fake native Windows/macOS support.** The toolchain/desktop/emulator stack is
  Linux-first; this sprint may support WSL2 and document native host assessment/ADR. Do
  not claim a zip/exe bundle or native host tools work without builds/tests.
- **Never break existing SDK-manifest/checksum contracts.** `sdk-manifest-v1` and
  `checksums.sha256` are consumed by releases/tools; add lock/schema versions separately
  and preserve backwards compatibility for projects without a lockfile.
- **Verification before activation:** downloaded bundles must be URL-allowlisted/HTTPS
  (dev override documented), SHA-256/size verified against the release manifest or explicit
  user input, extraction bounded/path-safe, and cache directories user-owned with safe
  modes. Never auto-run untrusted scripts from a bundle.
- **Lockfile must not drift silently.** `playos build`/`test`/`doctor` should report mismatches
  deterministically; updating a lock must be an explicit command/flag with a diff summary.
  Do not rewrite user files on read-only checks.
- **Do not break offline/workspace mode.** Developers use both repo-checkout SDK payloads
  and standalone bundles; `PLAYOS_SDK`/explicit paths must keep working. Lockfiles may
  record an environment override/parked status but must not require network for local
  builds when a compatible SDK is present.
- **Keep stdlib-only CLI and Linux host assumptions explicit in doctor.** Check
  Python/CMake/Meson/pkg-config/wayland/glslang etc. with actionable errors; do not add
  heavy dependencies to the CLI.
- **Platform/architecture compatibility:** `sdk-manifest-v1` platform is `linux-x86_64` and
  architecture `x86_64`; reject incompatible bundles clearly rather than failing deep in a
  compiler invocation.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 128 — SDK Versioning, Lockfile and Cross-Platform Hosts.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-128.md,
playos-tools/docs/sdk.md and quickstart.md; read playos-tools AGENTS, sdk/py/playos_cli/,
sdk/tests/, refdistro export-sdk-bundle.sh/versions.lock, sdk-manifest schema and Sprint-91/92.

WORK ISOLATED: implement CLI/lock/sdk-manager/docs in playos-tools, release metadata/CI in
playos-refdistro as specified, spec/skills updates; close-out S128-T6 is coordinator-owned.
No platform ABI, runtime, shell or image change.

DELIVERABLE: a versioned project lockfile written by `playos new`/explicit update, SDK
install/use/update with checksum/locked verification and cache, compatibility checks in
validate/build/doctor, documented/tested Linux and WSL2 host workflows, and a clear ADR/
parked decision for native Windows/macOS host support; all tests/docs/checker/spec checks
green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the files above. Commit per task. Run CLI unittests, fake bundle fixtures,
doc checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **Project lockfile `playos.lock.json` (schema v1, flat, canonical JSON):** fields
   `schema_version: 1`, `game_id` (safe manifest id), `manifest_sha256` (SHA-256 of
   `manifest.json` canonical JSON: sorted keys, compact separators, UTF-8, no trailing
   newline), `sdk_version`, `image_version`, `playos_api_version` (int >= 1),
   `playos_api_version_minor` (int >= 0), `libplayos_version`, `platform`
   (`linux-x86_64`), `architecture` (`x86_64`), optional `sdk_sha256` (64 lowercase hex),
   optional `sdk_source` (`workspace|explicit|cache|bundle`), optional `target_channel`
   (`dev|prod`). A workspace SDK export without `sdk-manifest.json` records
   `sdk_version`/`image_version` = `"workspace"`; a bundle records its manifest
   `sdk_version`/`image_version`. Unknown keys are ignored by validation and preserved
   across `lock update`; no secrets, tokens or host paths are written. Bundled/spec schema
   `schemas/playos-lock-v1.json` with a pinned SHA-256 (mirrors `game-manifest-v1`).
   `playos new` writes the lock after validating/scaffolding; `playos lock update [dir]
   [--sdk-sha256 HEX] [--json]` rewrites it atomically with explicit fields (preserving
   unknown keys) and reports change status; no other command rewrites the lock.
2. **SDK manager commands:** `playos sdk install <version|bundle-path|url> [--url URL]
   [--sha256 HEX] [--channel dev|prod] [--force] [--json]`,
   `playos sdk use <version|--unset> [--json]`, `playos sdk update [version|bundle-path]
   [--url URL] [--sha256 HEX] [--channel dev|prod] [--force] [--json]`, and `playos sdk list
   [--json]`. Cache root is `$XDG_CACHE_HOME/playos/sdk` (fallback
   `~/.cache/playos/sdk`): each installed bundle occupies `<cache>/<version>/` with the
   extracted bundle layout (`sdk/`, `templates/`, `docs/`, `samples/`, `sdk-manifest.json`,
   `checksums.sha256`); metadata lives in `<cache>/meta/<version>.json` (`version`,
   `sdk_version`, `sha256`, `source`), and active selection in `<cache>/current`
   (`<version>`). `sdk use` validates the installed manifest and atomically writes
   `current`; `--unset` removes it. `resolve_sdk_root` resolution order becomes
   `PLAYOS_SDK` override → active cache SDK (source `sdk_manager`) → launcher checkout.
   Default version URL convention (overridable by `--url`, `PLAYOS_SDK_BASE_URL`, or a
   local archive/`file://`): `--channel dev` (default) uses
   `https://github.com/PlayOS-Foundation/playos-refdistro/releases/download/dev-latest/playos-sdk-<version>-linux-x86_64.tar.xz`
   and `--channel prod` uses `.../releases/download/v<version>/playos-sdk-<version>-linux-x86_64.tar.xz`;
   the `.sha256` sidecar is fetched unless `--sha256` is given. Local archive paths require
   `--sha256` or a sibling `.sha256`. Install verifies archive SHA-256 before extraction,
   enforces 2 GiB download / 4 GiB extract / 30000 member bounds, rejects absolute/`..`/
   link/special tar entries, requires the bundle `sdk-manifest.json` + `checksums.sha256`,
   validates the schema/cross-check/checksums, rejects unsupported platform/arch and
   `dev` versions, and checks the manifest `sdk_version` matches a version target. The same
   version with a different SHA is refused unless `--force` (`version_conflict`). Never
   executes bundle scripts during install. `sdk update` requires a target (argument, active
   version, or cwd lockfile `sdk_version`), reinstalls with `--force`, and preserves the
   active selection. `sdk list` reports installed versions, cache dir, active version,
   sha/source and validity. The refdistro dev channel uploads the SDK bundle archive +
   `.sha256` to `dev-latest` so the default dev URL resolves; production releases already
   upload to the `v<version>` release.
3. **Compatibility checks:** a pure function compares `(lock, sdk_snapshot, manifest)`:
   missing lock → warning `lock_missing` (legacy projects keep working, no rewrite);
   schema/field errors → `lock_invalid`; manifest id or canonical digest mismatch →
   `lock_game_mismatch` / `lock_manifest_mismatch`; SDK platform/arch mismatch →
   `lock_platform_mismatch`; API major mismatch or lock minor > SDK minor →
   `lock_api_mismatch`; concrete SDK/image/libplayos version mismatch (when the active SDK
   has a bundle manifest or libplayos version) → `lock_sdk_mismatch`; active SDK minor >
   lock minor → warning `lock_sdk_newer_minor`. Workspace SDKs without a manifest compare
   API/libplayos and skip the version check when the lock says `workspace`. Applied in
   `playos validate` (errors merged into `errors`, warnings into `warnings`; human CLI
   prints warnings to stderr), `playos build`/`run`/`dev` via `run_build` (structured
   `CliError` with `errors[]` and `lock_path`; warnings appended to build `warnings`; build
   report adds `sdk` snapshot metadata and lock summary), `playos test` (same error on
   incompatible lock before building; warnings appended to the report), and `playos doctor
   --project DIR` (`project_lock` check: missing lock is optional/warning, mismatches fail
   the check). Error hints point at `playos lock update`. All commands exit 1 on lock
   failures per the existing JSON contract.
4. **Host support matrix:** supported primary host is **Linux x86_64**; **WSL2 Ubuntu
   x86_64** is documented and validated via host-detection fixtures + the Linux host test
   run (clean-instruction workflow documented; no WSL2 CI runner assumed). Native Windows
   and macOS host builds are **out of scope** and recorded in ADR-0026; `doctor` adds a
   required `host_platform` check (and `host_python`) with actionable guidance, and
   `build`/`sdk install` reject unsupported hosts with `unsupported_host` (exit 1) instead
   of failing deep in the toolchain. No native bundles are claimed.
5. **Reproducibility metadata:** `build` reports include the active `sdk` snapshot
   (`sdk_version`, `image_version`, `playos_api_version/minor`, `libplayos_version`,
   `platform`, `architecture`, `manifest_present`, `manifest_sha256`, `source`) and lock
   path/status; existing `--json` fields remain. Bundle manifest/checksum verification is
   bounded/deterministic; no new network service.
6. **Backward compatibility:** existing `--json`/exit-code contracts, `## Layout`, bundle
   checksums/manifest v1, workspace symlink builds, projects without lockfiles (warn) and
   `playos new`/`validate`/`build` outputs stay valid; new commands/schema are additive.
   Package/project scans keep working with the new lockfile present.

---

## Design

```text
playos new -> playos.lock.json (sdk/image/API identity)
playos sdk install <version|url> -> verify sha256/release manifest -> cache
PLAYOS_SDK / `playos sdk use` -> active manifest -> validate/build/doctor compare lock
```

Compatibility result is a pure function over `(lock, sdk_manifest, target_api)` so host
tests cover exact/mismatched/missing fields without network or toolchain.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Lockfile schema/validation, `sdk install/use/update/list`, compatibility checks in validate/build/doctor/test, cache/verify tests, docs/checker updates. |
| `playos-refdistro` | Document/verify release bundle metadata and URLs, CI fixture if needed, pins at close-out; no image change. |
| `playos-spec` | Update `sdk-desktop-shim.md`/SDK docs/quickstart/compatibility matrix; lockfile schema docs; host-portability assessment; close-out Result/roadmap. |
| `playos-skills` | Update `setup.md`/`sdk.md` reference for SDK install/update/lock and WSL2/host matrix. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S128-T1 | Define lockfile/host-matrix/compatibility rules and schema; docs/ADR assessment; add pure compatibility tests | `playos-spec`, `playos-tools` | done |
| S128-T2 | Implement lockfile create/read/update and validate/build/doctor compatibility checks with structured errors | `playos-tools` | done |
| S128-T3 | Implement SDK install/use/update/list, verified download/extraction/cache and bundle fixtures/tests | `playos-tools` | done |
| S128-T4 | Document/test Linux and WSL2 host workflows; clear unsupported-host errors; update CI/doc fixtures | `playos-tools`, `playos-refdistro`, `playos-skills` | done |
| S128-T5 | Update SDK docs/quickstart/checker/skills; verify workspace/standalone/offline flows and no-secret/cache tests | `playos-tools`, `playos-skills`, `playos-spec` | done |
| S128-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked native host checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos new` produces a valid `playos.lock.json` (schema-pinned, no secrets); legacy
   projects without a lock validate/build with a `lock_missing` warning; `playos lock
   update` refreshes atomically and preserves unknown keys; mismatches produce stable
   `lock_*` codes/hints in validate/build/test/doctor.
2. `playos sdk install/use/update/list` verifies checksum/size and extracts safely into the
   cache; malformed/tampered/unsupported-platform/version-conflict fixtures fail; cached
   reuse works; offline/workspace SDK builds still pass; `resolve_sdk_root` respects
   `PLAYOS_SDK` > active cache > launcher; no active SDK is activated from an unverified
   bundle.
3. Linux and documented WSL2 workflows are tested/documented; unsupported native
   Windows/macOS hosts fail with clear `unsupported_host` guidance and ADR-0026 records
   the decision; `doctor` reports `host_platform`/`host_python`; host-detection fixtures
   cover linux/wsl/darwin/win32.
4. CLI unit tests, fake bundle tests, doc checker, spec checks and mdbook pass; no ABI/
   runtime change.
5. Result records evidence, test counts, bundle/cache/negative fixtures and any parked
   host-native/WSL2 checks.

---

## Test Strategy

- **Host:** CLI unittest with local fixture bundles/manifests/checksums, lockfile
  compatibility matrix, cache/permission/negative extraction tests, docs checker.
- **CI:** run existing `sdk-verify` tests plus lock/SDK-manager fixtures; no external
  network required.
- **WSL2/Linux:** documented clean-environment validation (manual/CI runner if available);
  native Windows/macOS explicitly parked/assessed.
---

## Risks

| Risk | Mitigation |
|---|---|
| Lockfile blocks existing workflows | Optional for legacy projects (warn), additive schema, explicit update command, docs and migration fixture. |
| Downloading SDK bundles becomes a security hole | HTTPS/allowlist, checksum/size verification, safe bounded extraction, no script execution, cache permissions tests. |
| Host matrix overpromised | Clear `doctor` errors and docs; native Windows/macOS assessed only, WSL2 verified separately. |
| Cache/version mismatch causes confusing failures | Deterministic compatibility function/structured errors, list/status commands, manifest/hash evidence in reports. |
| CLI grows dependencies/complexity | Stdlib-only Python, small pure functions, unit tests, reuse existing manifest/package helpers. |

---

## Result

**Closed:** 2026-12-28 — `playos-tools` `fef63fe` (`lock.py`, `sdk_manager.py`, `host.py`,
pinned `schemas/playos-lock-v1.json`, CLI `lock update`, `sdk install/use/update/list`,
`doctor --project`/`host_platform`, build/test/validate integration, docs/checker/CI,
`test_playos_lock_sdk.py`), `playos-skills` `b2100ee` (SDK/setup references), `playos-refdistro`
`2c772c5` (dev-release uploads the SDK bundle + `.sha256` to `dev-latest`; docs), plus this
spec close-out (schema, `sdk-lockfile.md`, ADR-0026, roadmap); pins/memorymap updated in
close-out.

- **Lockfile:** `playos.lock.json` schema v1 (bundled+spec schema SHA-256
  `9065a739…`, pinned test), canonical `manifest_sha256`, workspace `"workspace"` fallback
  for unexported/workspace SDKs, unknown-key preservation. `playos new` writes it; `playos
  lock update` is the only later writer (atomic, `changed` flag). Compatibility checks cover
  missing (`lock_missing` warning), invalid, game/manifest digest, platform, API
  major/lock-minor-too-new, concrete SDK/image/libplayos mismatch and newer-minor warning;
  applied in `validate`, `build`/`run`/`dev` (`run_build`), `test`, and `doctor --project`.
  Build reports include `sdk` snapshot and `lock` summary metadata.
- **SDK manager:** `playos sdk install/use/update/list`, cache
  `$XDG_CACHE_HOME/playos/sdk`/`~/.cache/playos/sdk` with `<version>/`, `meta/<version>.json`
  and `current`; resolution `PLAYOS_SDK` > active cache (`sdk_root_source: sdk_manager`) >
  launcher. Install accepts version/path/URL with default dev-latest/prod-v URL conventions,
  `--sha256` or sibling `.sha256`, enforces 2 GiB/4 GiB/30000 bounds and safe extraction,
  validates manifest/cross-check/checksums, rejects `dev`/version-mismatch/unsupported
  platform, refuses same-version different-SHA unless `--force` (`version_conflict`), and
  never executes bundle scripts. Fixture bundle tests cover install/cache reuse/list/use/
  unset/update/host rejection/bad checksum/unsafe tar/version mismatch/missing bundle and
  checksum verification through `doctor --verify-checksums`.
- **Host matrix:** Linux x86_64 supported primary; WSL2 Ubuntu x86_64 documented and
  detected (`host_platform` detail, `WSL_DISTRO_NAME` fixture); native Windows/macOS and
  non-x86_64 fail with `unsupported_host` guidance and ADR-0026 records the deferral.
  `doctor` adds required `host_platform`/`host_python`; `build`/`sdk install` reject
  unsupported hosts before toolchain work.
- **Validation:** SDK tests **133/133** (12 new `test_playos_lock_sdk.py` across schema/
  compat/lock/manager/host), `playos-dev` 50/50, `tools/check-sdk-docs.sh` **464 checks / 0
  failures**, `playos-skills/scripts/check-repo.sh` 0 failures, `check-sprints.sh` 145 docs
  / 0 failures / 0 warnings, `mdbook build` pass (pre-existing S106 HTML-tag warning).
- **Parked checks:** live public GitHub release download for `playos sdk install <version>`
  (offline tests use local archives/`file://`; the dev-latest publication workflow change is
  on `main` and takes effect on the next dev release — the in-progress `dev-v0.3.52` run
  started before it); a real WSL2 clean-host run (host-detection fixtures + the Linux host
  test run cover it; no WSL2 runner available); native Windows/macOS builds explicitly out
  of scope/ADR-0026; `playos-memorymap/check-map.sh` retains the pre-existing token-budget
  failures for `STATUS.md`/`08-gotchas.md`.
