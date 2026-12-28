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

**Status:** 🟡 Specified (2026-12-28) — implementation not started.

**Sequencing:** Builds on S91 (CLI), S92 (standalone bundle/manifest/checksums), S94
(deploy loop) and S95/S122 docs/contracts; independent of ABI/runtime work. Touches
`playos-tools`, `playos-refdistro` (release metadata/CI), `playos-spec` (SDK docs/
quickstart/sdk-desktop-shim), `playos-skills`, `playos-memorymap`. No platform ABI or OS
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

- `playos` CLI (`sdk/bin/playos`, stdlib Python) supports `templates/new/validate/build/
  run/deploy/logs/test/doctor/sdk info/pkg/store/publish`; all commands have `--json` and
  stable exit codes. `playos sdk info` reads the bundle `sdk-manifest.json` and reports
  `manifest_valid`, version/API/frameworks/inventory; `playos doctor --verify-checksums`
  validates a bundle.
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
  API version, but no SDK/image/lock compatibility check exists.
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

1. **Project lockfile `playos.lock.json` (version 1):** records `schema_version`, game
   `id`/manifest fingerprint, `sdk_version`, `image_version`, `playos_api_version`/minor,
   `libplayos_version`, optional `sdk_sha256`/source and `target_channel`; written by
   `playos new` and updated only by explicit `playos lock update`/build flag. Unknown fields
   preserved/ignored per schema conventions; no secret/token/host-path data.
2. **SDK manager commands:** `playos sdk install <version|bundle-path> [--url ...] [--sha256 ...]`,
   `playos sdk use <version>` (or project override via `PLAYOS_SDK`), `playos sdk update`,
   `playos sdk list`; cache under `$XDG_CACHE_HOME/playos/sdk/` (fallback
   `~/.cache/playos/sdk/`), verified before extraction/use. Release metadata/URL conventions
   documented; local/workspace SDK remains first-class.
3. **Compatibility checks:** `playos validate`, `build`, `test`, `doctor` compare lockfile,
   active SDK manifest and `PLAYOS_API_VERSION`/minor; incompatible target API/image emits
   the usual structured JSON error with actionable hints. Missing lockfile in legacy
   projects warns/prompts but does not brick existing workflows.
4. **Host support matrix:** Linux x86_64 is the supported primary host; WSL2 (Ubuntu
   x86_64) is documented and validated on a clean fixture/instructions. Native Windows and
   macOS host builds are **out of scope for implementation** in this sprint; add a short
   host-portability assessment/ADR recommendation and clear error/doc text so users are not
   misled. No unsupported binary bundles claimed.
5. **Reproducibility metadata:** record SDK manifest/digest/version in build reports and
   lock workflows; optional checksum verification of templates/toolchain stays bounded and
   deterministic. No new network service.
6. **Backward compatibility:** existing `--json`/exit-code contracts, `## Layout`, bundle
   checksums/manifest v1 and workspace symlink builds stay valid; new commands/schema are
   additive.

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
| S128-T1 | Define lockfile/host-matrix/compatibility rules and schema; docs/ADR assessment; add pure compatibility tests | `playos-spec`, `playos-tools` | not started |
| S128-T2 | Implement lockfile create/read/update and validate/build/doctor compatibility checks with structured errors | `playos-tools` | not started |
| S128-T3 | Implement SDK install/use/update/list, verified download/extraction/cache and bundle fixtures/tests | `playos-tools` | not started |
| S128-T4 | Document/test Linux and WSL2 host workflows; clear unsupported-host errors; update CI/doc fixtures | `playos-tools`, `playos-refdistro`, `playos-skills` | not started |
| S128-T5 | Update SDK docs/quickstart/checker/skills; verify workspace/standalone/offline flows and no-secret/cache tests | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S128-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked native host checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos new` produces `playos.lock.json` (valid schema, no secrets); legacy project
   without a lock still validates/builds with a documented warning; lock mismatches
   produce stable JSON errors/hints in validate/build/doctor.
2. `playos sdk install/use/update/list` verifies checksum/size and extracts safely into the
   cache; malformed/tampered/unsupported-platform fixtures fail; offline/workspace SDK
   builds still pass. No active SDK is activated from an unverified bundle.
3. Linux and documented WSL2 workflows are tested/documented; unsupported native
   Windows/macOS hosts fail with clear guidance and a recorded assessment/ADR decision.
4. CLI unit tests, fake bundle tests, doc checker, spec checks and mdbook pass; no ABI/
   runtime change.
5. Result records evidence, test counts and any parked host-native checks.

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
