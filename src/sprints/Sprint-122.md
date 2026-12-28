# Sprint 122 — PlayOS Game Contract Test Kit and CI Automation

**Goal:** Give game authors — human or AI agent — a machine-checkable definition of a
shippable PlayOS game. Extend the SDK CLI with static and runtime contract checks, a stable
JSON report, a generated CI workflow, and a real exported-SDK CI smoke job so `playos check`
and `playos test` catch common game, manifest, packaging and lifecycle failures before a
device test.

**Primary outcome:** `playos check <game> --json` and `playos test <game> --report FILE`
validate a project against the PlayOS game contract (manifest, assets, package contents,
forbidden paths, build profiles, saved-state/cleanup guardrails), `playos ci init` writes a
working GitHub Actions workflow, and PlayOS CI runs the documented SDK/game path against a
real exported SDK with no device required.

**Status:** 🟢 Done (2026-12-28) — contract checks, test report/runtime tiers, `ci init` and exported-SDK CI smoke implemented and verified.

**Sequencing:** **Next / order 1** after S95 (done 2026-12-28). Builds on S91
(CLI/JSON contract), S94 (deploy/run/log), S95 (richer `raylib-2d-starter` and docs) and
S121 (current ABI/Store docs). Touches `playos-tools`, `playos-samples`, `playos-spec`,
`playos-refdistro` CI, `playos-skills` (agent docs), `playos-memorymap` close-out. No
image, ABI or runtime change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-samples playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read in this order: `playos-tools/docs/sdk.md` (CLI/machine contract), `playos-tools/AGENTS.md`,
`playos-tools/sdk/py/playos_cli/{cli,manifest,package,doctor}.py`,
`playos-tools/sdk/tests/`, `playos-tools/.github/workflows/sdk-verify.yml`,
`playos-tools/sdk/scripts/{smoke,validate-templates}.sh`,
`playos-spec/src/testing.md`, `playos-spec/src/package-format.md`,
`playos-spec/src/security-model.md`, `playos-spec/src/performance-metrics.md`,
[`Sprint-95.md`](Sprint-95.md), and `playos-samples/sdk-reference/`.

### State of the world (condensed — still authoritative)

- `playos` CLI (`playos-tools/sdk/py/playos_cli/cli.py`) currently has `templates`,
  `new`, `validate`, `build`, `run`, `deploy`, `logs`, `test`, `doctor`, `sdk`, `pkg`,
  `store`, `publish`. `playos test` currently means *validate + build supported profiles*;
  it does not inspect or exercise the game contract.
- Every command supports `--json` with exactly one JSON object on stdout and diagnostics on
  stderr; exit codes are `0`, `1` (runtime/validation/build), `2` (usage/unsupported), with
  packaging-specific codes. Preserve this contract.
- `playos-tools/.github/workflows/sdk-verify.yml` runs CLI unit tests, `playos-dev` fake-devd
  tests, CLI smoke, package/store round-trip, bundle-manifest fixture, doc/path/skill check
  and template manifest validation. It does **not** run an exported SDK or build a game.
  `playos-refdistro` release workflows build the SDK bundle; `sdk/scripts/smoke.sh` is
  manual.
- `playos-samples` has 20 samples; `sdk-reference` is the canonical reference. Five
  canonical templates live in `playos-tools/templates/`: `gl-wsi`, `raylib-game`,
  `raylib-2d-starter` (S95 richer starter), `sdl3-game`, `vulkan-wsi`; manifests follow
  `game-manifest-v1`; `.gpk` packaging embeds a verified manifest + icon + files.
  `sdk-reference` source has no checked-in `bin/game` (build output), so static `check`
  must treat an unstaged executable in a buildable source project as a warning, while a
  project without a build system (or an installed/packaging target) with a missing
  executable is an error.
- S95 added the cookbook/API-reference/troubleshooting docs (checker **396 checks**),
  95 SDK tests (including `test_agent_path.py`), five-template/11-variant validation,
  and the `raylib-2d-starter`; S122 must keep those green and update checker tokens for
  new `check`/`ci init` docs and behavior.
- `playos_perf.h` is optional header-only telemetry; `PLAYOS_BACKEND=stub` desktop builds
  exist for host tests, but CI currently does not run a game binary. `playos-dev` has
  fake-devd tests and a device `--profile device` path; hardware/device tests remain
  dev-image only.
- The agent skill lives in the separate `playos-skills` repo (`references/sdk.md`,
  `references/raylib.md`, `references/device-debug.md`) and is installed at
  `~/.kimi-code/skills/playos`.

### Gotchas that will cost hours

- **Do not break the machine contract.** `--json` must emit one object for success and
  failure; do not print progress to stdout; keep exit codes stable and documented.
- **Do not pretend a build check is a runtime test.** Separate `static`, `build`, `host`
  and `device` checks in the report; hardware lifecycle/sandbox claims remain device-only
  and must be marked pending when not exercised.
- **CI has no display or Ally.** A host runtime check must run headlessly (`xvfb-run` or a
  headless/stub harness) and must not require a controller, network, or `/data`. Device
  jobs stay manual/self-hosted.
- **Runtime probes must not alter game files.** `playos check` is read-only; `playos test`
  writes only build output / temp report artifacts. Never rewrite a user’s `manifest.json`
  or source during a check.
- **Do not weaken sandbox/security rules to make a test pass.** Forbidden paths/symbols
  checks are advisory findings unless the spec says otherwise; a game cannot be given extra
  Landlock paths for test convenience.
- **Do not commit generated SDK payloads** (`sdk/` generated parts are gitignored in the
  workspace export) and keep all new Python stdlib-only.
- **Exported-SDK smoke needs a build artifact.** The CI job must export/verify a real SDK
  once (or use the release bundle) and record its manifest/version; do not hardcode host
  paths or skip the job silently.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 122 — PlayOS Game Contract Test Kit and CI Automation.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-122.md and
playos-tools/docs/sdk.md; then read playos-tools/AGENTS.md, sdk/py/playos_cli/,
sdk/tests/, .github/workflows/sdk-verify.yml, sdk/scripts/, playos-spec/src/testing.md,
security-model.md, package-format.md, performance-metrics.md and Sprint-95.md.

WORK ISOLATED: implement in playos-tools and playos-samples, update playos-spec docs and
playos-refdistro CI as specified. The close-out task S122-T6 is coordinator-owned — do NOT
do it. No platform ABI, runtime, image or shell changes.

DELIVERABLE: `playos check` with a versioned JSON report (manifest, assets, forbidden
paths, package hygiene, build/API compatibility), `playos test --report` with clear
static/build/host/device tiers, `playos ci init` generating a working workflow, and an
exported-SDK CI smoke job. Host tests, fake-devd tests, doc checker and template validation
must stay green; no hardware check may be claimed without device evidence.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the contract files above. Commit per task. Run `python3 -m unittest discover -s
playos-tools/sdk/tests`, `tools/check-sdk-docs.sh`, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **New command `playos check [dir] [--json] [--report FILE]`** performs read-only contract
   checks: manifest validation against the bundled schema, referenced asset/icon existence,
   safe relative paths, package-content hygiene (no build dirs/secrets/oversized junk),
   API-minor compatibility against the SDK, and a scoped source scan for forbidden runtime
   access (`/run/playos` IPC, raw DRM/KMS, compositor internals, reserved-button bypass).
   Findings carry severity `error`/`warning`/`info`, stable check IDs and
   `pass`/`fail`/`warn`/`parked`/`skip` statuses. Fixed check IDs (in this order):
   `manifest.valid` (error), `manifest.assets` (error; icon declared/safe/present),
   `manifest.executable` (error when missing with no build system; warning
   `executable_not_staged` when a CMake/Meson source project has not staged `bin/game`),
   `paths.safe` (error; package-collection symlink/path rules),
   `package.hygiene` (warning; build dirs/stray `.gpk`/large files),
   `security.secrets` (error; `.env`/private-key/credential-like filenames),
   `source.forbidden_runtime` (error for hard markers `/run/playos`, `control.sock`,
   `compositor.sock`, `/dev/dri`, `drmOpen`/`DRM_IOCTL_` in comment-stripped C/C++/Rust/
   Zig sources; raw `/dev/input` is a warning), `sdk.api_compatibility` (error;
   `manifest.api_version <= PLAYOS_API_VERSION`, with SDK headers fallback 1 and
   `sdk.exported` recorded). `ok` is true iff no `error`-severity check failed; warnings
   do not fail the command.
2. **`playos test` keeps its meaning (validate + build)** and gains `--report FILE`,
   repeatable `--profile device|desktop|emulator`, and opt-in `--runtime [--runtime-timeout
   SECONDS]` (default 3 s). The report records tiers: `static` (the `check` checks),
   `build` (per-profile builds, artifact/ABI/size), `host` (only when `--runtime` is
   requested and a display or `xvfb-run`/stub host path is available; a timeout without a
   crash is a pass, nonzero/signal/tool failure is a fail; missing display/Tool is
   `parked`), and `device` (always `parked` in S122 — device lifecycle/sandbox checks use
   explicit `playos deploy/run/logs`, not implicit test targets). No implicit device/network
   access. Preserve the existing `--json` top-level fields `ok`, `manifest`,
   `profiles_tested`, `results` alongside the new schema fields for existing consumers.
3. **Versioned report schema `playos-test-report-v1`:** top-level `schema`, `ok`,
   `project` (`{"id","name","version","root","build_system"}`), `sdk` (`version`,
   `libplayos_version`, `api_version`, `api_minor`, `exported`), `tiers` (`static`,
   `build`, `host`, `device` status strings), `checks` (`id`, `severity`, `status`,
   `message`, optional `evidence`), `profiles` (`profile`, `status`, `artifact`, `abi`,
   `size`, `build_dir`; plus legacy `results`/`profiles_tested` for test), `warnings`,
   `parked`. No timestamps; deterministic ordering; documented in
   `playos-spec/src/testing.md` and `playos-tools/docs/sdk.md`. `playos check --report`
   writes the same schema (profiles empty, tiers static/others parked/empty as appropriate).
4. **`playos ci init [dir] [--provider github] [--sdk-version VERSION] [--force] [--json]`**
   writes `<dir>/.github/workflows/playos-ci.yml` with a generated marker, using
   `playos doctor --verify-checksums`, `playos sdk info`, `playos validate`,
   `playos check`, `playos test`, `playos pkg package` and `playos pkg verify` (verify uses
   the generated `~/.playos/dev-key.pub` for the implicit dev key). It installs Linux host
   prerequisites, downloads/verifies the SDK bundle from a `workflow_dispatch`-overridable
   `SDK_VERSION` (default from `--sdk-version` or the current SDK manifest/fallback
   `0.3.51`) and never attempts hardware/emulator tests. Re-running with identical content
   is byte-identical (`unchanged`); existing generated files may be refreshed; a
   non-generated workflow is refused without `--force` (`workflow_exists` error). The
   generated file has no secrets.
5. **Exported-SDK CI smoke:** extend the PlayOS CI so at least one workflow builds/exports
   the SDK from the image output (or consumes the release SDK artifact), runs
   `sdk/scripts/smoke.sh`, `playos check` on a template, `playos test` on `sdk-reference`
   and the package round-trip, and records the SDK manifest/version. Keep heavy device and
   emulator jobs manual.
6. **No new platform API or sandbox change.** Static forbidden-path checks are lint
   findings; runtime enforcement remains S11/sandbox tests and S122 must not relax them.

---

## Design

### Report shape

```json
{
  "schema": "playos-test-report-v1",
  "ok": true,
  "command": "test",
  "project": {"id": "com.example.game", "name": "Game", "version": "1.0.0",
              "root": "/path/game", "build_system": "cmake"},
  "sdk": {"version": "0.3.51", "libplayos_version": "0.9.0",
          "api_version": 1, "api_minor": 9, "exported": true},
  "tiers": {"static": "pass", "build": "pass", "host": "skip", "device": "parked"},
  "checks": [
    {"id": "manifest.valid", "severity": "error", "status": "pass"},
    {"id": "manifest.assets", "severity": "error", "status": "pass"},
    {"id": "package.hygiene", "severity": "warning", "status": "pass"}
  ],
  "profiles": [{"profile": "device", "abi": "musl", "status": "pass"}],
  "warnings": [],
  "parked": ["device.lifecycle: device checks are explicit (playos deploy/run/logs)"]
}
```

### Host runtime tier

A host probe should be opt-in and bounded: build the desktop profile, run with a timeout
under `xvfb-run` (or the existing stub/headless path), require clean startup/exit or the
documented terminate code, and capture no failing signal. If the environment lacks a
display, emit `parked` rather than a false failure.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Add `check`/`ci init` CLI commands, report schema and validators, extend `test`; tests in `sdk/tests/`; update `docs/sdk.md`, `docs/quickstart.md`, checker and `sdk-verify.yml`; add fake-devd/headless fixtures. |
| `playos-samples` | Ensure `sdk-reference` and at least one template pass `playos check`; add a bad-fixture project (or test fixture) for negative checks; keep sample docs truthful. |
| `playos-spec` | Update `testing.md` with report schema and check IDs; update platform/security docs only for cross-references; close-out Result/roadmap. |
| `playos-refdistro` | Extend CI to run the exported-SDK smoke and document the job; pins at close-out. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S122-T1 | Define `playos-test-report-v1`, fixed check IDs/severities/statuses and CLI flags (`check`, `test --profile/--report/--runtime`, `ci init`); document in `testing.md` and `docs/sdk.md`/`quickstart.md`; add report serialization tests | `playos-tools`, `playos-spec` | done |
| S122-T2 | Implement `playos check` static contract checks (manifest, assets, executable/build-system rule, paths, package hygiene, secrets, comment-stripped source lint, API compatibility) and `--report` output | `playos-tools` | done |
| S122-T3 | Extend `playos test` with legacy-compatible report fields, `--profile/--report/--runtime` tiers and parked semantics; implement `playos ci init` workflow generation/idempotence/refusal tests | `playos-tools` | done |
| S122-T4 | Add exported-SDK CI smoke job and verify it on a clean runner; document it in CI/release docs | `playos-refdistro`, `playos-tools` | done |
| S122-T5 | Update agent skill references and sample evidence/negative fixtures; run doc checker, template validation and full test suites | `playos-skills`, `playos-samples` | done |
| S122-T6 | Close-out: Result with report/test/CI evidence, pins, roadmap/STATUS/MODULES, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos check <sdk-reference> --json` passes with the documented report schema; a
   fixture with a bad icon path/forbidden `/run/playos` access/missing executable produces
   stable error codes and non-zero exit without modifying files.
2. `playos test` still validates/builds existing profiles, emits `--report` with
   `static`/`build`/`host`/`device` tiers, and marks unavailable host/device checks
   `parked` rather than failing or claiming success.
3. `playos ci init` writes a valid GitHub Actions workflow that runs validate/check/test and
   package verify with an SDK bundle input; generated workflow is tested in the repo fixture
   and documented in `docs/sdk.md`/`quickstart.md`.
4. PlayOS release/dev-release CI runs an exported-SDK smoke from the built bundle
   (`doctor --verify-checksums`, `sdk info`, `check` on a template, `smoke.sh`,
   `test` on `sdk-reference`, package/verify round-trip) and records the SDK
   manifest/version; no Ally required.
5. Host unit tests (`sdk/tests`), fake-devd tests, template validation, doc checker,
   `tools/check-sprints.sh` and `mdbook build` pass; no platform ABI/runtime change.
6. Result records all evidence and every unverified hardware/emulator check is parked.

---

## Test Strategy

- **Host:** CLI unit tests for report schema, check codes, `ci init` idempotence,
  headless/parked behavior and package round-trip; negative fixture projects.
- **Exported SDK:** CI smoke and `playos check`/`playos test` against the exported payload
  from the build; verify generated workflows parse with `actionlint` if available.
- **Emulator/QEMU:** build-only smoke optional; no requirement for every PR.
- **On device (ROG Ally):** optional manual `playos check` report and explicit
  `playos deploy`/`playos run --profile device`/`playos logs` against the dev Ally;
  hardware lifecycle/sandbox claims remain parked unless explicitly collected.
---

## Risks

| Risk | Mitigation |
|---|---|
| Report/CLI churn breaks existing `--json` consumers | Keep existing commands/exit codes; add schema version and backwards-compatible fields; snapshot tests. |
| Host runtime checks flake without a display | Explicit opt-in `--runtime`/profile, `xvfb-run` fixture, timeout and `parked` status. |
| Static forbidden-path scan has false positives | Scoped checks with warning/info severities and documented patterns; runtime enforcement stays authoritative. |
| Exported-SDK CI is slow/flaky | Run it in the release/refdistro job with cached Buildroot output; keep PR unit tests fast. |
| Agents treat warnings as failures or ignore critical checks | `ok` is derived from `error` severities only; document action mapping and include code IDs. |

---

## Result

**Closed:** 2026-12-28 — `playos-tools` `ad83334` (`playos check`, `playos-test-report-v1`,
`test --profile/--report/--runtime`, `ci init`, checker/CI/docs/tests),
`playos-samples` `a76fc41` (`sdk-reference` check/test docs), `playos-skills` `9dae75d`
(S122 agent contract), plus refdistro exporter/smoke/CI changes and this spec close-out;
pins/memorymap updated in close-out.

- **`playos check`:** read-only; fixed check IDs in order (`manifest.valid`,
  `manifest.assets`, `manifest.executable`, `paths.safe`, `package.hygiene`,
  `security.secrets`, `source.forbidden_runtime`, `sdk.api_compatibility`); statuses
  `pass/fail/warn/parked/skip`; `ok` true iff no error-severity check failed; `--report`
  writes the same schema. Negative fixture tests cover bad icon + `/run/playos` access,
  missing executable with/without a build system, hygiene/secrets, and symlink paths.
  All five templates and `sdk-reference` pass (one `executable_not_staged` warning).
- **`playos test`:** preserves legacy `manifest`/`profiles_tested`/`results`, adds
  deterministic `playos-test-report-v1` (`project`, `sdk`, `tiers`, `checks`, `profiles`,
  `warnings`, `parked`), repeatable `--profile`, `--report`, and opt-in `--runtime`
  (bounded desktop probe under `xvfb-run`; timeout pass, nonzero/signal fail, missing
  display `parked`). `device.lifecycle` remains `parked`; static failures skip builds.
  Manual `--runtime` probe on `raylib-2d-starter` passed under `xvfb-run`.
- **`playos ci init`:** generates `.github/workflows/playos-ci.yml` with a generated
  marker, SDK-bundle download/verify and doctor/sdk info/validate/check/test-report/pkg
  package+verify; deterministic/`unchanged` on re-run, refuses non-generated workflow
  (`workflow_exists`, exit 1) unless `--force`; tests cover default version, bad provider,
  idempotence/refusal/force.
- **Exported-SDK CI smoke:** `playos-refdistro/scripts/sdk-bundle-smoke.sh` runs doctor
  `--verify-checksums`, `sdk info`, `playos check` on a template, `smoke.sh`, `playos test
  --report` on `sdk-reference` and a clean staged package/verify round-trip; wired into
  `dev-release.yml` and `release.yml` with uploaded smoke reports. Local run against an
  exported `output/ally` bundle (`sdk 0.3.52`, API 1.9, libplayos 0.9.0, 6716 files)
  passed: doctor ok, `smoke.sh` ok (11 template variants, samples, SDL3/C++ checks),
  report device+desktop `pass` (host/device `parked`), package verified (`43,348 B`,
  sha256 `8ab80814…`). The smoke exposed and fixed two S95 bundle gaps in
  `export-sdk-bundle.sh`: `sdk-manifest.json` omitted `raylib-2d-starter`, and
  `sdk/tests/cpp_headers.cpp` was not staged.
- **Validation:** SDK tests **108/108** (13 new in `test_playos_check.py`), `playos-dev`
  **45/45**, `tools/check-sdk-docs.sh` **412 checks / 0 failures** (13 headers / 81 API
  symbols), `playos-skills/scripts/check-repo.sh` 0 failures, `check-sprints.sh` 145
  docs / 0 failures / 0 warnings, `mdbook build` pass (pre-existing S106 HTML-tag warning).
- **Parked checks:** GitHub Actions run of the new dev/prod release smoke (first exercised
  on the next tag/dispatch; local exported-bundle evidence collected instead); the full
  `export-sdk-bundle.sh` rebuild with the fixes (staged bundle manifest/checksums and
  smoke verified locally); device/emulator lifecycle checks stay `parked` in reports and
  use explicit `playos deploy`/`run --profile device`/`logs`; `playos-memorymap/check-map.sh`
  retains the pre-existing token-budget failures for `STATUS.md`/`08-gotchas.md`.
