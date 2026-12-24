# Sprint 92 — Reproducible Standalone SDK Distribution and Versioning

**Goal:** Produce a self-contained, versioned, checksummed PlayOS SDK release artifact that a
third-party developer or AI agent can download and use without a PlayOS Buildroot checkout,
with an `sdk-manifest.json` tying SDK, image, `libplayos` ABI, graphics stack and CLI/templates
together.

**Primary outcome:** `scripts/export-sdk-bundle.sh` (or documented equivalent) builds
`output/release/playos-sdk-<version>-linux-x86_64.tar.xz`; extracting it and running
`playos doctor`/template validation works with `PLAYOS_SDK` pointing inside the bundle; the
manifest reports SDK/image/API/raylib/Mesa/kernel versions and checksums; release CI publishes
the bundle alongside existing artifacts.

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

**Sequencing:** After [Sprint 91](Sprint-91.md) (CLI/scaffolding lives in the bundle); can
overlap S93. Touches `playos-refdistro` (export/bundle script, release workflow, docs),
`playos-tools` (bundled docs/CLI/tests, bundle verification), `playos-spec` (SDK manifest
contract/close-out), `playos-samples` only for docs pointers; no OS/runtime behavior changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-refdistro/AGENTS.md`, `scripts/export-sdk.sh`, `scripts/export-sdk-headers.sh`,
`versions.lock`, `.github/workflows/release.yml` and `dev-release.yml`,
`playos-tools/docs/sdk.md`, `playos-tools/sdk/bin/playos` and `sdk/py/playos_cli/sdk_info.py`
(from S91), `playos-spec/src/platform-api.md`, and `playos-memorymap/STATUS.md` §Pins vs HEAD.

### State of the world (condensed — still authoritative)

- `playos-refdistro/scripts/export-sdk.sh output/ally` populates the workspace
  `playos-tools/sdk/` tree from a Buildroot output: toolchain, core headers/libs/pc,
  `wayland-protocols`, raylib framework variants, desktop libplayos shim, raylib desktop.
- Generated SDK payload is gitignored; committed scaffolding (`sdk/cmake`, `sdk/scripts`,
  `sdk/pkgconfig/playos.pc`, `sdk/perf`, and S91 `sdk/bin`/`sdk/py`) survives export.
- Current release automation (`playos-refdistro/.github/workflows/release.yml`) publishes the
  production image/bundle/checksums and `sdk-headers.tar.gz`; it does **not** publish a full
  SDK bundle with toolchain/libs/templates/CLI.
- SDK export currently does not include `templates/` or `docs/` inside `sdk/`; templates are at
  `playos-tools/templates/` and docs at `playos-tools/docs/`. The SDK bundle layout must make
  these discoverable without a workspace.
- S91's `playos` CLI resolves templates via `PLAYOS_TEMPLATES_DIR` → `$SDK/templates` →
  `$SDK/../templates`; `sdk info`/`doctor` can read a future `sdk-manifest.json`.
- S84 stack: kernel 7.4, Mesa 26.3.2, linux-firmware 20261124, wlroots 0.20.2, raylib 6.0;
  `PLAYOS_API_VERSION 1`, `libplayos` 0.3.0. `/etc/playos/build-info` and `versions.lock` carry
  build identity.

### Gotchas that will cost hours

- **Do not commit the generated SDK/tarball.** Bundle output belongs under `output/` (ignored);
  release CI uploads it as a release asset/workflow artifact.
- **Determinism:** a `.gpk`-like deterministic promise applies to the SDK bundle as far as
  practical: sorted file order, fixed owner/mtime/permissions, canonical manifest JSON, fixed
  tar/xz options, no temp paths/hostnames/tokens. Record whether byte-identical across hosts
  is guaranteed or same-toolchain/same-input only.
- **Absolute host paths leak easily:** exported `.pc` files, toolchain wrappers/sysroot links,
  RPATHs and `sdk-manifest.json` must not contain the build host path or username; run the
  consistency check after extracting to a different directory.
- **Bundle layout must match all scripts:** `PLAYOS_SDK` must point at the extracted `sdk/`
  directory; `export-sdk.sh` currently expects `playos-tools/sdk/`; do not change workspace
  behavior or break `export-sdk.sh` callers. Decide whether the bundle root contains
  `sdk/`, `templates/`, `docs/` and a top-level convenience wrapper.
- **Version identity must be truthful:** derive from `PLAYOS_RELEASE_VERSION`/tag and
  `/etc/playos/build-info` or `versions.lock`; do not invent an SDK version decoupled from the
  image. If fields are unavailable, fail the bundle build rather than writing unknown strings.
- **Large artifact / CI time:** full SDK bundle includes the musl toolchain and host raylib
  build; keep compression/order sane, use existing CI cache/runner conventions, and do not add
  a new external publishing path that bypasses release review/authorization.
- **No secret leakage:** never include host SSH keys, dev signing keys, `/data` caches or
  credentials; bundle is a public distribution artifact.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 92 — Reproducible Standalone SDK Distribution and Versioning.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-92.md, then
playos-refdistro/AGENTS.md, scripts/export-sdk.sh, scripts/export-sdk-headers.sh,
versions.lock, .github/workflows/release.yml/dev-release.yml, playos-tools/docs/sdk.md and
the S91 CLI (sdk/bin/playos, sdk/py/playos_cli/), plus playos-memorymap/STATUS.md.

WORK ISOLATED: implement bundle export/versioning in playos-refdistro and bundle/CLI/docs
support in playos-tools; playos-spec and playos-memorymap are read-only except coordinator
close-out S92-T4. Do not add new runtime/OS behavior or packaging/.gpk work (S93).

DELIVERABLE: deterministic standalone SDK bundle script + sdk-manifest.json/checksums +
release workflow publication + CLI sdk info/doctor manifest verification + standalone
quickstart docs and extraction verification tests. The archive must work when extracted to
a clean directory and used without the PlayOS workspace.
```

---

## Decisions locked

1. **Bundle layout:** extracted root `playos-sdk-<version>-linux-x86_64/` contains:
   - `sdk/` (generate SDK payload + committed CLI/scripts/cmake/pkgconfig/perf + manifest)
   - `templates/` (canonical templates)
   - `docs/` (`sdk.md`, `graphics.md`, quickstart, licenses/notices)
   - `sdk-manifest.json` at bundle root and `sdk/sdk-manifest.json` mirrored (or one canonical
     with CLI resolution documented; choose one canonical and do not let copies drift).
   `PLAYOS_SDK` points at `.../sdk/`; `playos` is available at `.../sdk/bin/playos`.
2. **Archive format:** `tar.xz` (fixed sort/mtime/owner/permission options; document xz
   determinism scope), with `sha256sum` published next to it. No compression format not
   already available in release tooling.
3. **Manifest contract (`schemas/sdk-manifest-v1.json` in `playos-spec` or documented in
   `docs/sdk.md`):** fields include `schema_version`, `sdk_version`, `image_version`/tag,
   `playos_api_version`, `libplayos_version`, `platform` (`linux-x86_64`), `raylib_version`,
   `mesa_version`, `kernel_version`, `build_info`/source commits, `templates` list, and a
   checksum/inventory summary. The CLI `sdk info` reports it; `doctor` verifies required files
   and compatibility values. No timestamps/random IDs that break deterministic bundles unless
   explicitly documented.
4. **Version compatibility:** SDK bundle is built from and compatible with its originating
   PlayOS image/release; `PLAYOS_API_VERSION` is the hard ABI gate. Document the matrix
   (SDK version ↔ image/tag ↔ API ↔ framework variants); unsupported/missing manifest fields
   produce a warning or error per `--json` contract.
5. **Release integration:** `release.yml` builds/publishes the full SDK bundle plus checksum
   alongside existing artifacts; `dev-release.yml` may publish/upload a dry-run/non-publishing
   artifact as configured; do not alter existing release asset names/signing semantics without
   documenting it. Publishing remains tag/release-driven and authorization-sensitive.
6. **Standalone docs/templates:** S91 `playos new/build/run/validate` works from the extracted
   bundle with `PLAYOS_TEMPLATES_DIR`/`$SDK/templates` resolution; quickstart shows extraction,
   `export PATH=.../sdk/bin`, `playos doctor`, `playos new`, `playos build`.
7. **No network download/git assumptions at runtime:** the SDK bundle must not require a
   clone of `playos-tools` or `playos-refdistro` for `new/validate/build/desktop/emulator`
   (emulator runner may require a separately documented emulator image/refdistro path).

---

## Design

### Bundle creation flow

```text
buildroot output (ally/ally-production)
  └─ export-sdk.sh (existing, workspace/out)
       ├─ generate sdk payload (toolchain, core, frameworks, desktop)
       ├─ copy committed CLI/scripts/docs/templates into staging (or bundle root)
       ├─ write sdk-manifest.json from build-info/versions.lock/tool versions
       ├─ verify no absolute host paths / secrets in staging
       ├─ write/verify checksums inventory
       ├─ archive deterministically (sorted tar, fixed mtime/owner/mode) -> tar.xz
       └─ extract to temp, set PLAYOS_SDK, run `playos doctor` + `validate-templates.sh`
          (or documented smoke subset), emit sha256
```

The script must be callable from `playos-refdistro` scripts docs and CI, accept explicit
output/version arguments, and fail on missing build-info/required versions or absolute paths.

### CLI/release integration

- S91 `playos sdk info --json` reads `$PLAYOS_SDK/sdk-manifest.json` (or bundle root) and
  prints version/compatibility fields; `playos doctor` validates expected files, toolchain,
  pkg-config, templates and reports mismatches.
- `release.yml` adds a job/step to create the bundle from the production Ally output (or
  documented target), uploads `playos-sdk-...tar.xz` + `.sha256`, and includes it in release
  notes/checksums. `dev-release.yml` gets a documented manual/dry-run path if desired.
- Add `playos-tools/.github/workflows/sdk-verify.yml` or extend S90 workflow with a
  bundle-verification job on a self-hosted/cached runner; document what runs per push vs tag.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Add deterministic SDK bundle export script; integrate bundle + checksum into release workflow; update docs/release notes; no runtime/image changes. |
| `playos-tools` | Bundle manifest schema/CLI reading (`sdk info`/`doctor`), standalone template/docs packaging support, extraction tests, docs quickstart/version compatibility. |
| `playos-spec` | Add/document `sdk-manifest-v1` contract (or link canonical schema); close-out Result. |
| `playos-memorymap` | Close-out SDK feature page/STATUS/pins only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S92-T1 | Define `sdk-manifest-v1` contract/fields and deterministic SDK bundle layout/version derivation from build-info/versions.lock | `playos-spec`, `playos-refdistro` | not started |
| S92-T2 | Implement/appendix export-sdk-bundle script (staging, manifest, secret/path scan, deterministic tar.xz, sha256, extraction verification) | `playos-refdistro` | not started |
| S92-T3 | Extend S91 CLI `sdk info`/`doctor` for manifest/compatibility; add tests and standalone extraction test with clean environment | `playos-tools` | not started |
| S92-T4 | Integrate bundle build/upload/checksum into release workflow + docs/release notes; update quickstart/version matrix; close-out Result/pins/STATUS | `playos-refdistro`, `playos-tools`, `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. A fresh extraction of `playos-sdk-<version>-linux-x86_64.tar.xz` to an unrelated directory
   with only `PATH`/`PLAYOS_SDK` set passes `playos doctor`, `playos templates list`, `playos
   new`, `playos validate` and `playos build` for at least a template device+desktop build, and
   `sdk/scripts/validate-templates.sh` (or documented equivalent) with no workspace paths.
2. The archive has a deterministic inventory/manifest with accurate SDK/image/API/raylib/Mesa/
   kernel/commit fields and a published SHA-256; no absolute host paths, usernames, secrets or
   generated build caches are inside.
3. `playos sdk info --json` reports manifest fields; `playos doctor` detects missing/corrupt
   SDK files and incompatible/missing manifest values with actionable errors.
4. `release.yml` includes the SDK bundle + checksum in its artifact/release outputs (verified
   by a dry-run/documented workflow evidence or explicit release checklist); existing release
   artifacts remain unchanged.
5. Documentation includes standalone download/extract/quickstart and version compatibility
   matrix; no command requires a local PlayOS workspace for the supported SDK workflow.
6. Result records archive name/hash, validation commands/output, CI run evidence and any parked
   platform/emulator checks.

---

## Test Strategy

- **Host/script tests:** manifest/schema fixtures, path/secret leak scan, deterministic archive
  generation (same inputs → same checksum within documented environment), extraction to temp,
  CLI doctor/info tests; `sha256sum` verification.
- **Bundle smoke:** extracted bundle without repository checkout builds/validates templates and
  `sdk-reference` for device/desktop; emulator check recorded if image available.
- **CI/release:** workflow syntax/dry-run, artifact upload/checksum verification; no tag/release
  publication during validation unless explicitly authorized.
- **QEMU/device:** none beyond existing emulator/device smoke workflows; no runtime changes.

---

## Risks

| Risk | Mitigation |
|---|---|
| Bundle contains host paths/secrets or huge caches | Staging scan/allowlist, no `/data`/keys/caches, test extraction in clean environment |
| Non-deterministic archive/checksum | Fixed tar/xz flags/order/mtime/owner; docs scope; dual-build test |
| Layout mismatch breaks scripts/CLI/export-sdk | Clear canonical layout + `PLAYOS_SDK`/templates resolution tests; keep workspace export path working |
| Manifest lies about versions | Derive from build-info/versions.lock and fail on missing fields; tests assert values |
| Release workflow changes break existing artifacts | Additive job/step; dry-run/checklist; preserve existing asset names/signing |
| Heavy CI runtime | Reuse caches/self-hosted/bundle checksum; full smoke optional/documented |

---

## Result

**Closed:** _pending_ — fill at close-out with bundle path/SHA, manifest values, extraction
smoke output, CI/release evidence, docs updates and parked checks.
