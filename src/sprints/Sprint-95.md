# Sprint 95 — SDK Developer Content, API Cookbook and Agent Integration

**Goal:** Make the SDK genuinely productive for new human developers and AI agents beyond
the build layer: a richer copyable starter, task-based API/engine documentation, a
validated per-module API reference, C++/FFI readiness, and current consolidated agent
skills/guides that exercise the real S90–S94/S117–S121 SDK loop.

**Primary outcome:** a new developer or cold agent can follow one guided path from
`playos new raylib-2d-starter` through desktop/emulator/device build, validation, packaging
and publishing using current CLI commands; the richer starter covers lifecycle, input,
storage, audio, assets, perf and packaging; docs include an updated quickstart, task
cookbook, per-module API reference, troubleshooting, CI guide and engine/FFI porting hub;
a C++ header compile/link check and API-symbol/doc checks pass; and the consolidated
`playos-skills` references accurately describe the current CLI, SDK, cloud, store and
device-debug loops.

**Status:** 🟢 Done (2026-12-28) — implemented, host/template/emulator-validated; Ally deployment of the new starter parked (see Result).

**Sequencing:** After [Sprint 90](Sprint-90.md)–[Sprint 94](Sprint-94.md) (docs baseline,
CLI, standalone bundle, packaging, deploy loop), plus completed S104–S106 (SDL3),
S112 (cloud services), S117/S118 (hosted store), S119/S121 (shell Store/icons) and S120
(hardened VPS). S95 is **next / order 1** in the roadmap and unblocks S122 (contract test
kit uses the richer starter/docs). Follow-up sprints hold adjacent scope and must not be
pre-implemented here: **S122** owns `playos check`/CI automation, **S123** owns developer
workbench/MCP parity, **S128** owns lockfile/SDK manager, **S129** owns SDL3 desktop,
C++/Rust/Zig starters and engine kits. Touches `playos-tools`, `playos-samples`,
`playos-platform-api` (header compile docs/tests only), `playos-spec` (docs/cross-links
only), `playos-skills` (consolidated agent references), `playos-refdistro` (close-out pins
only), `playos-memorymap` (close-out). No platform ABI, runtime, shell, image or sandbox
changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-samples playos-platform-api playos-spec playos-skills playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read, in this order:
- `playos-spec/src/sprints/Sprint-95.md` (this file) and `Sprint-122.md`/`Sprint-123.md`/`Sprint-128.md`/`Sprint-129.md` for adjacent scope
- `playos-tools/AGENTS.md`, `playos-samples/AGENTS.md`, `playos-platform-api/AGENTS.md`
- `playos-tools/docs/sdk.md`, `docs/quickstart.md`, `docs/graphics.md`,
  `docs/sdl3-porting.md`, `docs/cloud-services.md`, `docs/packaging.md`,
  `docs/benchmarking.md`
- `playos-tools/sdk/bin/playos`, `sdk/py/playos_cli/` and `sdk/tests/`
- `playos-tools/templates/` and `playos-tools/sdk/scripts/`
- `playos-samples/sdk-reference/` and `playos-samples/cloud-demo/`
- `playos-spec/src/platform-api.md`, `game-window-contract.md`,
  `performance-metrics.md`, `store-client.md`, `cloud-services.md`
- `playos-skills/skills/playos/SKILL.md` and `references/{sdk,raylib,device-debug,marketplace,setup}.md`
- `Sprint-90.md`–`Sprint-94.md`, `Sprint-104.md`–`Sprint-106.md`, `Sprint-112.md`,
  `Sprint-117.md`–`Sprint-121.md`, `Sprint-95.md` row in `roadmap.md`.

### State of the world (condensed — verified 2026-12-28)

- **SDK stack:** `playos-platform-api` ABI `PLAYOS_API_VERSION 1`, `libplayos` **0.9.0**
  (`PLAYOS_API_VERSION_MINOR 9`, SONAME `libplayos.so.0`). Public headers are
  `playos.h`, `system`, `lifecycle`, `input`, `display`, `storage`, `audio`, `power`,
  `logging`, `device`, `account`, `cloud`, and `store` (`playos_store_icon_path` added
  S121). The normative contract is `playos-spec/src/platform-api.md`; SDK docs currently
  link to it but there is no task cookbook or per-module SDK API reference.
- **CLI (S91–S94/S117/S118):** `$PLAYOS_SDK/bin/playos` is stdlib Python with
  `templates/new/validate/build/run/deploy/logs/test/doctor/sdk info/pkg/store/publish`;
  all commands have `--json`/stable exit codes. `playos new` copies canonical templates;
  `playos validate` uses the bundled `game-manifest-v1`; `playos build` handles
  device/desktop/emulator; `deploy/run/logs` target dev devices; `pkg/store/publish`
  cover local and hosted `.gpk` workflows (`playos publish --store <url> --token`).
- **Existing docs:** `docs/quickstart.md` (standalone bundle download/extract/new/build/run
  from S92; needs extension for the richer starter/device/package/store/cloud path),
  `docs/sdk.md` (CLI, bundle, packaging, device loop, layout, profiles, pkg-config, SDL3,
  raw graphics, shaders, perf, ports, quick troubleshooting), `docs/graphics.md`,
  `docs/sdl3-porting.md`, `docs/cloud-services.md`, `docs/packaging.md`,
  `docs/benchmarking.md`. Missing as dedicated docs: task-based cookbook, per-module API
  reference beyond the normative spec, standalone troubleshooting guide, CI guide and
  engine/FFI porting hub.
- **Templates:** four canonical starters: `raylib-game` (minimal ~129 lines), `gl-wsi`
  (~758), `vulkan-wsi` (~1,303), `sdl3-game` (Meson; device/emulator only, desktop profile
  unsupported until S129). `templates list`/`validate`/`validate-templates.sh`/`smoke.sh`
  and `sdk/tests` cover them. No rich starter, no C++ starter, no minimal raw WSI template.
  Templates include `assets/icon.png` and manifest metadata; `sdk-reference` is the
  reference sample with an icon (S121) but its README/test evidence still cites
  `libplayos` 0.7.0/2026-12-26 and an old 2026-09-22 emulator run.
- **Validation/CI:** `sdk/tests` currently has 94 stdlib Python tests; `tools/check-sdk-docs.sh`
  has 326 checks (docs/paths/links/skills/manifests/syntax) and runs in
  `.github/workflows/sdk-verify.yml`; `playos-dev` fake-devd tests; `validate-templates.sh`
  and full `smoke.sh` are manual/self-hosted (no exported SDK in standard CI). No C++
  header compile/link compatibility test exists yet; the exported toolchain includes
  `x86_64-buildroot-linux-musl-g++` and host `g++` is available in CI.
- **Agent surface:** the canonical skill is the separate **`playos-skills`** repo
  (`skills/playos/SKILL.md` + `references/{sdk,raylib,device-debug,marketplace,setup,...}.md`),
  installed at `~/.kimi-code/skills/playos/SKILL.md` by `scripts/install-skill.sh`;
  old per-repo skills under `playos-refdistro/.kimi-code/skills/` are retired. Current
  references cover S90–S108/S112/S117–S121; `playos-dev` CLI/MCP exposes device operations
  (28 MCP tools), while the `playos` CLI project/device commands are documented separately.
  New workbench/MCP parity and lockfile commands are **S123/S128**, not part of S95.
- **Samples/cloud/store:** 20 samples including `sdk-reference` and `cloud-demo`;
  `playos_cloud.h` (S112) provides local-first leaderboard/achievement APIs, manifest
  schema supports definitions, `playos_store.h`/Store shell are S24/S119/S121, hosted
  publish is documented in `docs/packaging.md`/marketplace docs. `playos-tools/AGENTS.md`
  and sample docs contain stale "S95 planned"/"on-device `.gpk` future" wording that this
  sprint should clean up.

### Gotchas that will cost hours

- **Agent skills now live in `playos-skills`.** Edit
  `playos-skills/skills/playos/SKILL.md` and its `references/`; do not recreate or edit
  retired `playos-refdistro/.kimi-code/skills/` copies. Run
  `playos-skills/scripts/install-skill.sh` and `tools/check-sdk-docs.sh` (it validates
  both the repo skill and the installed copy). Do not bundle divergent templates in the
  skill; point at canonical `playos-tools/templates/`.
- **Do not invent API behavior or change ABI/OS behavior.** Examples/docs must compile
  against current `include/playos/*.h` and follow `platform-api.md` /
  `game-window-contract.md` / `performance-metrics.md`. Use only `libplayos`; never
  suggest `/run/playos`, DRM/KMS, compositor internals or raw reserved-button/evdev bypass.
  ABI stays v1 / 0.9.0 unless a separate approved change occurs.
- **Extend existing docs; do not duplicate or overwrite them.** `docs/sdk.md` and
  `docs/quickstart.md` already exist; add cookbook/API/porting/CI/troubleshooting content
  with links to normative spec and existing graphics/SDL3/cloud/packaging docs. Every
  command in docs must exist in the current CLI/scripts; label future commands (S122/S123/
  S128/S129) as planned/not available, never as working.
- **`check-sdk-docs.sh` is strict.** It checks required doc tokens (`'0.9.0'`, templates,
  `gl-wsi`, `raylib-game`, `sdl3-game`, `vulkan-wsi`, `cloud-services.md`,
  `sdl3-porting.md`, `Meson`, `playos publish`, etc.), links, paths, markdown/format,
  Python syntax and installed skill content. Add any new docs/required tokens to the
  checker and run it; make sure new docs are copied by `export-sdk-bundle.sh` and appear
  in the bundle layout docs.
- **Templates/samples are shipped artifacts.** Keep one source per template/profile;
  preserve musl/device ABI; update `templates.py`/template registry if hardcoded; run
  `validate-templates.sh`, `smoke.sh`, CLI tests and manifest/icon validation. New starter
  must include a valid square `assets/icon.png` + `manifest.json` with safe id/version/
  executable/icon; `.gpk` packaging must not pick up build dirs.
- **Desktop/emulator/device differences matter.** Desktop shim stubs lifecycle/storage/
  input; device is musl/evdev/real lifecycle; emulator uses device musl build and needs a
  `playos-refdistro`/emulator image; CI has no display/Ally. Do not claim windowed desktop
  runs without a display; use build-only/parked notes where appropriate. Device validation
  is optional dev-image/Ally evidence, not a host requirement.
- **Assets/audio/shaders:** raylib ES3 shaders accept `#version 300 es` or translated
  `#version 330`; GL43 uses desktop GLSL; Vulkan needs host SPIR-V via the shader helper;
  audio uses raylib/miniaudio/ALSA (no general game network API; cloud services are
  local-first via `playos_cloud.h`). `playos_perf.h` is optional/header-only; guard its use
  (e.g. `PLAYOS_HAVE_PERF`) so templates still build when it is absent.
- **C++/FFI:** headers must stay C99 and C++11-consumable with C linkage; add a
  standalone C++ compile/link check rather than changing public structs/signatures. Rust/
  Zig FFI is documentation/compile-check only in S95; full starters/engine kits belong to
  S129. Use host `g++` where available and the exported musl `g++` only if present in the
  SDK payload; never silently skip a required host check in CI.
- **Don't bloat templates into demos or commit generated output.** The richer starter must
  stay copyable and testable; existing raw WSI references stay as-is (no new minimal raw
  template in S95). Never commit `book/`, generated SDK payloads, build dirs or secrets.
- **Do not overclaim agent automation.** S95 documents existing `playos` CLI and
  `playos-dev` MCP; executable CI generation (`playos ci init`), watch/workbench/MCP
  project tools, lockfiles and new `playos check` compliance reports are S122/S123/S128.
  Verify the documented flow uses only commands that exist in this branch.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 95 — SDK Developer Content, API Cookbook and Agent Integration.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-95.md, then read
playos-tools/docs/{sdk,quickstart,graphics,sdl3-porting,cloud-services,packaging,benchmarking}.md,
playos-tools/AGENTS.md, sdk/bin/playos + sdk/py/playos_cli/, sdk/tests/, templates/,
sdk/scripts/, playos-samples/sdk-reference + cloud-demo, playos-spec/src/{platform-api,
game-window-contract,performance-metrics,store-client,cloud-services}.md, and the
consolidated playos-skills repo references. WORK ISOLATED: implement content/templates/
samples/docs/skills/checks in playos-tools, playos-samples and playos-skills; update
playos-spec docs/cross-links only; playos-platform-api is header tests/docs only; close-out
S95-T5 is coordinator-owned. Do not change libplayos ABI, runtime, shell, OS image or
implement S122/S123/S128/S129 commands.

DELIVERABLE: a richer copyable `raylib-2d-starter` template (lifecycle, controller input,
saves/cache via playos_storage_*, audio, assets, guarded playos_perf, manifest/icon) that
builds/validates through the current CLI and validate-templates/smoke; updated quickstart
plus new cookbook, per-module API reference, porting/FFI, CI and troubleshooting docs linked
to normative spec; a C++ header compile/link compatibility test and API-symbol/doc checks;
refreshed sdk-reference evidence/current 0.9.0 stack docs; updated consolidated playos-skills
references + installed skill; agent-path smoke fixture/runbook using only existing
commands; stale AGENTS/S95 notes fixed; all checks green with parked hardware-only steps
recorded.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the current docs/CLI/templates/skills above. Commit per task. Run
`python3 -m unittest discover -s playos-tools/sdk/tests`, `tools/check-sdk-docs.sh`,
`validate-templates.sh`/`smoke.sh` (exported SDK if available), C++ header compile check,
`playos-skills/scripts/check-repo.sh`, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **Starter set:** keep the existing four templates unchanged in identity; add a required
   richer **`raylib-2d-starter`** template (name fixed, listed by `templates list`) that is
   copyable and demonstrates: lifecycle events (including background/suspend/resume/
   terminate and clean quit), controller input (buttons + stick/trigger with safe
   no-controller behavior), per-profile saves/cache using `playos_storage_*` and atomic
   writes, audio playback via the raylib audio module with graceful fallback, asset/icon
   loading and fractional resize layout, guarded `playos_perf.h` integration, and a valid
   `manifest.json`/`assets/icon.png` with packaging metadata. It builds for device,
   desktop and emulator where supported and passes CLI/manifest/template validation.
   **No new raw WSI template** (`minimal-wsi` is deferred; existing `gl-wsi`/`vulkan-wsi`
   stay reference templates and docs explain them).
2. **Canonical documentation structure (exact files):**
   - update **`docs/quickstart.md`** to extend the S92 guide: `playos new raylib-2d-starter`,
     desktop/emulator/device flow, validate/check current commands, package/verify/publish
     hosted store, and links to cookbook/API/CI/troubleshooting.
   - add **`docs/cookbook.md`**: task recipes for lifecycle/pause/quit, input/touch/OSK,
     storage/saves/cache/atomic writes, audio, assets/shaders, display/power/device
     capabilities, performance telemetry, and cloud leaderboards/achievements; include
     profile-specific caveats and link normative spec.
   - add **`docs/api-reference.md`**: curated per-module reference for every public header
     under `include/playos/` (system, lifecycle, input, display, storage, audio, power,
     logging, device, account, cloud, store), with signatures/semantics/examples linked to
     `platform-api.md`; do not duplicate normative prose.
   - add **`docs/porting.md`**: engine/FFI/C++/Rust/Zig hub linking `graphics.md` and
     `sdl3-porting.md`, with C++ header usage, Rust/Zig FFI notes and Godot/SDL/GLFW/custom
     checklists (no bundled engines).
   - add **`docs/ci.md`**: documented GitHub Actions/CI workflow examples using current
     CLI commands/scripts and a standalone SDK bundle; no secrets/host assumptions; optional
     emulator/device jobs separated and marked manual/parked. (Executable `playos ci init`
     is S122; do not document it as existing.)
   - add **`docs/troubleshooting.md`**: common SDK/profile/toolchain/pkg-config/display/
     emulator/device/packaging failures with exact diagnostics; link from `sdk.md` and
     quickstart.
   Update `docs/sdk.md`, `graphics.md`, `cloud-services.md`, `packaging.md`,
   `playos-tools/AGENTS.md` links/status wording as needed; all docs must remain in the
   SDK bundle export and pass checker tokens.
3. **API reference and doc checks:** `docs/api-reference.md` covers every public
   `playos_*` symbol/header; a deterministic check (in `check-sdk-docs.sh` or a dedicated
   unittest) verifies referenced API names exist in `playos-platform-api/include/playos/`
   and normative links point to existing docs. Add representative compile-check fixtures
   where feasible (headers + cookbook patterns) without requiring an exported SDK for
   unit-level checks. Do not alter headers/ABI to make docs compile.
4. **C++/FFI readiness:** add a C++11 compile/link compatibility test including
   `playos/playos.h` and all public headers (e.g. `sdk/tests/cpp_headers.cpp` + a script or
   CI step compiling with host `g++` and, when present in the exported SDK, the musl
   `g++`/CMake toolchain), with a minimal link check against `libplayos` where available.
   Document Rust/Zig FFI usage in `docs/porting.md`; no new language bindings or bundled
   Rust/Zig toolchains in this sprint.
5. **Agent surface (consolidated `playos-skills`):** update
   `playos-skills/skills/playos/SKILL.md` and relevant `references/{sdk,raylib,marketplace,
   device-debug,setup}.md` to the final S90–S94/S117–S121 commands, docs paths, cloud/store
   status and deployment loop; ensure the installed local skill matches via
   `scripts/install-skill.sh` and `tools/check-sdk-docs.sh`; document the existing
   `playos-dev` MCP tool catalog and CLI JSON contract. Do not claim new project/MCP tools
   from S122/S123/S128 exist. Add an **agent-path fixture/runbook test** using only current
   commands: temp `playos new raylib-2d-starter` → `validate` → (exported SDK) build →
   `pkg package`/`pkg verify`/inspect with a dev-key fixture; assert JSON/exit codes and
   parked hardware-only steps. Put unit-safe steps in `sdk/tests`; exported-SDK build step
   in `smoke.sh`/documented CI; no Ally required.
6. **Sample evidence refresh:** update `playos-samples/sdk-reference/README.md` and
   `playos-samples/AGENTS.md` to current 0.9.0/S84+ evidence (device/desktop/emulator
   build and recorded runs), update `cloud-demo`/store docs pointers, and correct stale
   `playos-tools/AGENTS.md` claims (on-device `.gpk` install, S95 planned wording). Keep
   samples spec-only.
7. **No game networking/feature promises:** MVP limitations remain explicit (no general
   game HTTP/network API, no general-purpose package manager; controller-first; cloud
   services are local-first via `playos_cloud.h`). Do not introduce engine dependencies
   into SDK/image or implement S129 engine starters here.
8. **No platform/OS behavior changes:** `PLAYOS_API_VERSION` stays 1 / library 0.9.0
   (minor 9); no Buildroot/image changes; refdistro only pins at close-out.

---

## Design

### Content map

```text
docs/
  quickstart.md          updated first project: new raylib-2d-starter → desktop → emulator/device → package/publish
  cookbook.md            lifecycle, input/touch/OSK, saves/cache, audio, assets/shaders, logging, power/device,
                         perf, cloud leaderboards/achievements, pause/quit patterns
  api-reference.md       per-module symbols/semantics/examples linking platform-api.md
  porting.md             engine/FFI/C++/Rust/Zig hub linking graphics/sdl3-porting
  ci.md                  GitHub Actions/CI workflow examples (docs only; S122 owns `playos ci init`)
  troubleshooting.md     common SDK/profile/toolchain/display/device/packaging failures
  sdk.md / graphics.md / cloud-services.md / packaging.md / benchmarking.md (updated links/status)
templates/
  raylib-2d-starter/     richer playable starter + assets/icon + perf/save/audio/lifecycle/input
  existing templates     kept canonical/current (no new minimal-wsi in S95)
samples/
  sdk-reference/         refreshed 0.9.0 evidence + API coverage links
  cloud-demo/            docs/API links checked
```

### Agent integration

- `playos-skills` is the single canonical skill; update references to current commands/docs
  and ensure installed skill parity via its scripts/checker.
- Document `playos` CLI JSON/exit contract and existing `playos-dev` MCP catalog in the
  skill/docs; link to S122/S123/S128 for future contract/workbench/lockfile commands.
- Agent-path fixture: no new protocol — drive existing CLI commands in a temp directory,
  assert exactly one JSON object/exit code, package round-trip, and record parked
  hardware/display steps in Result.

### API/docs verification

- Extend `tools/check-sdk-docs.sh` (or a sibling stdlib check) to verify new doc list,
  links, required tokens/version `0.9.0`, API names against headers, and skill parity.
- Add C++ header compile/link fixture; run host `g++` in `sdk-verify.yml` and exported
  SDK `smoke.sh` remain green; verify `playos_perf.h` optional guard in starter/template.
- Refresh `sdk-reference` README/sample docs with current stack evidence and refresh
  `playos-samples/AGENTS.md`/`playos-tools/AGENTS.md` stale statements.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Add `raylib-2d-starter` template + registry/tests; update quickstart/sdk/graphics/cloud/packaging docs; add cookbook/API-reference/porting/ci/troubleshooting; C++/doc/API checks; AGENTS/checker/CI updates. |
| `playos-samples` | Refresh `sdk-reference` README/evidence and samples AGENTS/cloud-demo docs; no ABI/runtime changes. |
| `playos-platform-api` | Header C++ compile compatibility test/docs/check references only; no public symbol/struct/ABI change. |
| `playos-skills` | Update consolidated SKILL/references for current CLI/SDK/store/cloud/device loop; install/check local skill; agent path runbook. |
| `playos-spec` | Sprint Result and API/docs cross-links/clarifications (no runtime code); update SUMMARY/roadmap only if needed. |
| `playos-refdistro` | Close-out pins only; ensure exported SDK bundle includes new docs/templates and record smoke evidence. |
| `playos-memorymap` | Close-out SDK/MODULES/STATUS/pins/evidence only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S95-T1 | Design/add `raylib-2d-starter` (lifecycle/input/storage/audio/assets/guarded perf/manifest/icon), registry/tests, build/validate via CLI and templates/smoke | `playos-tools` | done |
| S95-T2 | Update quickstart and write cookbook, API reference, troubleshooting, CI and porting/FFI docs; link normative spec; add doc/API-symbol checks | `playos-tools`, `playos-spec` (docs) | done |
| S95-T3 | Add C++ header compile/link compatibility check; verify all public headers/API symbols; refresh `sdk-reference`/`cloud-demo` evidence and sample docs | `playos-platform-api` (tests/docs), `playos-tools`, `playos-samples` | done |
| S95-T4 | Update consolidated `playos-skills` references + installed skill; document CLI/MCP/JSON contract; add agent-path fixture/runbook test; clean stale AGENTS/docs | `playos-skills`, `playos-tools` | done |
| S95-T5 | Close-out: run full validation matrix, Result evidence, pins, roadmap/STATUS/MODULES updates, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. A cold adopter/agent can follow `docs/quickstart.md` using current commands:
   `playos new raylib-2d-starter` → validate → desktop build/run (or documented
   headless/parked) → device/emulator build → package/verify → documented hosted publish;
   exact commands/exit behavior documented and tested; no stale pre-S57 paths or
   nonexistent commands remain.
2. `raylib-2d-starter` builds for device/desktop/emulator via CLI where supported, passes
   `playos validate` and `validate-templates.sh`/`smoke.sh`-style checks, and demonstrates
   lifecycle, controller input, saves/cache atomic storage, audio, assets/resize layout,
   guarded `playos_perf.h`, and valid manifest/icon/packaging metadata without violating
   window/security contracts or ABI.
3. Docs include updated quickstart, cookbook, per-module API reference (all public headers
   and symbols checked against headers), engine/FFI porting hub, troubleshooting and CI
   guide; normative links resolve; `check-sdk-docs.sh` and doc/API consistency checks pass;
   new docs are included in the SDK bundle/export layout.
4. At least one C++11 header compile/link compatibility check passes (host, plus musl
   when available) with no ABI change; `playos_perf`/`test_playos_perf` stays green;
   `sdk-reference`/sample evidence is refreshed to the current 0.9.0/S84+ stack and stale
   `playos-tools/AGENTS.md`/`playos-samples/AGENTS.md` claims are corrected.
5. Consolidated `playos-skills` references + installed local skill describe the current
   S90–S94/S117–S121 CLI, packaging/store/cloud and deploy/debug loops accurately (no
   unimplemented S122/S123/S128/S129 commands claimed); existing `playos-dev` MCP catalog
   and CLI JSON contract are documented; agent-path fixture/runbook passes with explicit
   parked hardware/display steps.
6. `python3 -m unittest discover -s sdk/tests` (including new tests), `playos-dev` tests,
   `tools/check-sdk-docs.sh`, template validation/smoke, C++ check, `playos-skills` checker,
   spec `check-sprints.sh` and `mdbook build` pass; Result records test counts, docs/API
   checks, template/sample/agent-path evidence, skill commits, pins and parked checks.

---

## Test Strategy

- **Host:** `python3 -m unittest discover -s playos-tools/sdk/tests` (current 94 + new
  tests); template/manifest validation; `validate-templates.sh`; C++ header compile/link
  fixture; doc/API symbol/link checks; `test_playos_sdl.sh`; `playos-dev` fake-devd tests.
- **Exported SDK:** `sdk/scripts/smoke.sh` with the new starter/template and refreshed
  sample evidence; verify docs/templates are present in the standalone bundle
  (`sdk-manifest.json` inventory/docs); desktop build/run only if a display/headless
  harness exists, otherwise record build-only/parked.
- **Emulator/QEMU:** optional emulator boot/run of the richer starter/sample; record
  exact parked reason if image/QEMU budget unavailable.
- **Device (ROG Ally):** optional dev-image deployment of the starter/sdk-reference via
  documented `playos deploy/run/logs`; record evidence (image/pins/hashes) or park.
- **CI:** extend `sdk-verify.yml` for new unit/C++/doc/template checks; keep exported-SDK
  build/emulator/device jobs manual/self-hosted until S122 adds automated smoke.

---

## Risks

| Risk | Mitigation |
|---|---|
| Docs/examples rot or cite stale APIs/commands | API-symbol/version checks against headers and CLI docs, doc path/link checker, current 0.9.0 stack evidence, CI runs checks. |
| New starter becomes too complex/unmaintainable | Keep copyable structure/comments, guard optional perf/audio, validate via CLI/templates/smoke, retain existing minimal templates. |
| Agent skills drift or point at retired copies | Consolidated `playos-skills` repo + install script/checker; update references from canonical templates/docs; no old per-repo copies. |
| C++/FFI changes accidentally break C ABI | Compile-only header test, C99/C++11 matrix, no struct/signature changes without ADR. |
| Duplicating normative spec or overlapping S122/S123/S128/S129 | Link `platform-api.md`/graphics/SDL3/cloud docs; explicitly document only current commands; defer check/CI generator, workbench/MCP, lockfile and engine starters to their sprints. |
| Emulator/device validation unavailable | Host/compile/doc checks + explicit parked notes in Result/STATUS; never claim hardware evidence without hashes/logs. |

---

## Result

**Closed:** 2026-12-28 — `playos-tools` `b6c3951` (`raylib-2d-starter`, updated
quickstart/cookbook/API-reference/porting/CI/troubleshooting docs, C++ header check,
agent-path test, checker/CI/AGENTS updates), `playos-samples` `1a63d43` (sdk-reference/
cloud-demo/AGENTS evidence refresh), `playos-skills` `6393a66` (consolidated SDK/raylib
references + agent contract) and this spec close-out; pins/memorymap updated in close-out.

- **Host:** `python3 -m unittest discover -s sdk/tests` **95/95** (includes new
  `test_agent_path`: new `raylib-2d-starter` → validate → package → verify round-trip);
  `playos-dev` fake-devd tests **45/45**; `tools/check-sdk-docs.sh` **396 checks, 0 failures**
  (five-template/docs coverage, markdown links, API header/symbol consistency `13 headers /
  81 symbols`); `playos-skills/scripts/check-repo.sh` **0 failures** (installed skill
  refreshed via `install-skill.sh`); spec `check-sprints.sh` 145 docs/0 failures/0 warnings
  and `mdbook build` pass.
- **Templates/exports:** refreshed workspace SDK from `output/ally` (`libplayos` 0.9.0 /
  API 1) and `validate-templates.sh` built **11 variants**: `gl-wsi` GLES3/GL46/desktop,
  `vulkan-wsi` device+SPIR-V, `raylib-game` ES3/GL43/desktop, `raylib-2d-starter`
  ES3/GL43/desktop, `sdl3-game` device/Meson. Full `smoke.sh` passes (sdk-reference
  device/desktop, raw WSI samples, all templates, SDL3 framework smoke, `cpp-headers`).
- **C++ check:** `sdk/scripts/check-cpp-headers.sh` compiles/links/runs all public headers
  as C++11 with host `g++` and compiles/links the device musl `g++` probe (both pass).
- **Samples/docs:** `sdk-reference` re-verified 2026-12-28: device build musl, desktop
  build glibc + Xvfb start smoke (raylib/OpenGL/font initialized, timeout-killed after
  8 s), emulator build/run **PASSED** (`emulator run PASSED`, game spawned and compositor
  rendered) on the current 0.9.0 stack; README/cloud-demo/AGENTS refreshed. New starter
  desktop smoke under Xvfb renders with audio device unavailable → graceful fallback
  warning; new docs live in `playos-tools/docs/` and are listed in README/AGENTS/copilot and
  the SDK skill; stale on-device-store/S95 wording corrected.
- **Parked checks:** Ally device deploy/run of `raylib-2d-starter` and a visual human
  controller/audio check (host Xvfb + emulator sdk-reference evidence collected instead);
  full standalone bundle/release CI run after S95 (S122 owns automated exported-SDK
  compliance/CI); interactive desktop window review; `playos-memorymap/check-map.sh`
  retains the pre-existing token-budget failures for `STATUS.md`/`08-gotchas.md`.
