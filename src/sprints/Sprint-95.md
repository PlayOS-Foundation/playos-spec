# Sprint 95 — SDK Developer Content, API Cookbook and Agent Integration

**Goal:** Make the SDK genuinely productive for new human developers and AI agents beyond the
build layer: richer starter projects, task-based API/engine documentation, generated/validated
API reference, game CI guidance, and agent-facing templates/commands/automation that exercise
the full new SDK loop.

**Primary outcome:** a new developer or cold agent can follow one guided path from
`playos new` through desktop iteration, emulator/device test, packaging and CI; a richer
starter demonstrates input, lifecycle, saves, audio, assets, shaders/perf and packaging; API
cookbook docs cover every `libplayos` module; agent skills/MCP/JSON commands and validation
gates are current and tested.

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

**Sequencing:** After [Sprint 90](Sprint-90.md) (docs/skill baseline) and
[Sprint 94](Sprint-94.md) (deploy/run loop); can start documentation/template work after S91
and update final commands after S92–S94. Touches `playos-tools`, `playos-samples` (new/updated
starter samples), `playos-spec` (docs/API examples), `playos-refdistro` (skills/docs),
`playos-memorymap` (close-out). No platform ABI/OS behavior changes beyond optional
API-doc-example fixes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-samples playos-platform-api playos-spec playos-refdistro playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-tools/docs/sdk.md`, `docs/graphics.md`, `playos-tools/docs/quickstart.md` (S90/S91),
`playos-tools/sdk/bin/playos` + `sdk/py/playos_cli/`, `playos-tools/templates/`,
`playos-samples/sdk-reference/README.md` and sources,
`playos-spec/src/platform-api.md`, `game-window-contract.md`, `performance-metrics.md`,
`playos-games` examples, and the canonical skills `playos-sdk`/`playos-raylib` in
`playos-refdistro/.kimi-code/skills/`.

### State of the world (condensed — still authoritative)

- S90–S94 provide: truthful docs/skills, `playos` CLI (`new/validate/build/run/test/doctor`),
  standalone SDK bundles/manifest, deterministic `.gpk` packaging/store tooling, and dev device
  deploy/run/log loop. The canonical API is `playos-platform-api` ABI v1 / `libplayos` 0.3.0;
  SDK docs link to `platform-api.md` but there is no task-based API cookbook.
- Existing templates: `raylib-game` (minimal ~129 lines), `gl-wsi` (~758 lines),
  `vulkan-wsi` (~1,303 lines); `playos-samples/sdk-reference` is the reference backend sample
  and docs evidence is old (2026-09-22).
- Existing `playos-raylib` skill covers raylib-specific build/deploy; a generic `playos-sdk`
  skill exists after S90. `playos-dev` MCP server exposes device ops; the `playos` CLI's
  commands are not yet exposed via MCP or tested end-to-end as an agent workflow.
- `playos_perf.h` exists and is documented but templates do not pre-wire it; game asset/audio/
  save/lifecycle patterns are scattered across samples and the `playos-raylib` skill.
- `libplayos` headers (system/lifecycle/input/display/storage/audio/power/logging) are public
  and documented in `platform-api.md`; no generated API reference or per-module cookbook exists
  in the SDK docs; C ABI is C++/FFI-consumable in principle, no C++ example/wrapper test.

### Gotchas that will cost hours

- **Do not invent API behavior or change ABI:** examples/cookbook must compile against the
  current headers and follow `platform-api.md` / `game-window-contract.md`; any header/API
  change would be a separate platform-api sprint/ADR. Use only `libplayos` for platform
  services; no `/run/playos`, DRM/KMS, compositor internals, or raw evdev reserved buttons.
- **Templates and samples are shipped artifacts:** keep one source per template/profile, test
  through `validate-templates.sh`/`smoke.sh`, preserve musl/device ABI, SDK pkg-config isolation,
  and ensure `resources/`/`assets/` are staged by CLI/emulator/deploy flows.
- **Docs command accuracy:** use the S91–S94 commands exactly (`playos ...` and/or existing
  scripts); no stale pre-S57 paths or nonexistent packaging CLI; run doc path checks.
- **Agent skills must be self-contained and current:** canonical skills live in
  `playos-refdistro/.kimi-code/skills/`; update `playos-raylib`/`playos-sdk`/`rogallydeveloper`
  to the new CLI, packaging, and deploy loop. Do not paste secrets/device IPs or depend on local
  workspace paths/taboos; include preflight, validation, and failure recovery.
- **Desktop/emulator/device differences matter:** desktop shim stubs lifecycle/storage/input
  behavior; device uses musl/evdev/real lifecycle; emulator uses device musl build. Examples and
  cookbook must state profile-specific behavior and keep one source for all profiles.
- **Assets/shaders:** ES3 raylib shaders accept native `#version 300 es` or translated `#version
  330`; GL43 uses desktop GLSL; Vulkan needs host SPIR-V via `PlayOSShaders.cmake`. Audio uses
  ALSA/miniaudio via raylib or explicit audio; no network path for games in MVP.
- **Don't bloat templates into unmaintainable demos:** richer starter must stay copyable and
  testable, with clear comments and build/run instructions; keep the heavy WSI reference clients
  as references or add minimal raw templates rather than making them the first experience.
- **Do not commit generated outputs (`book/`, `sdk/` payload, build dirs).**

---

## Paste-ready agent prompt

```text
You are implementing Sprint 95 — SDK Developer Content, API Cookbook and Agent Integration.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-95.md, then
playos-tools/docs/{sdk,graphics}.md, quickstart, sdk/bin/playos + sdk/py/playos_cli/,
templates/, playos-samples/sdk-reference, platform-api headers/spec, window/performance
contracts, canonical skills (playos-sdk/playos-raylib/rogallydeveloper). WORK ISOLATED:
implement content/templates/docs/samples/agent integration in playos-tools, playos-samples,
playos-refdistro (skills) and docs; playos-spec and playos-memorymap are read-only except
coordinator close-out S95-T5. Do not change libplayos ABI/OS sandbox or production runtime.

DELIVERABLE: richer copyable starter(s) demonstrating lifecycle/input/storage/audio/assets/
perf/package metadata; task-based API cookbook + generated/validated API reference links;
getting-started/CI/engine-porting docs; C++/FFI compatibility example or check; updated agent
skills + MCP/JSON command coverage; all templates/samples build/validate and the documented
agent/human path is tested end-to-end.
```

---

## Decisions locked

1. **Starter set:** keep `raylib-game`, `gl-wsi`, `vulkan-wsi`; add a richer
   `raylib-2d-starter` (name may be finalized in implementation) demonstrating lifecycle,
   controller input, saves/cache via `playos_storage_*`, audio, asset loading, resize/fraction
   layout, `playos_perf.h`, and manifest/packaging fields; add a smaller `minimal-wsi` raw
   starter if `gl-wsi`/`vulkan-wsi` remain reference-sized. All starters build through S91
   `playos new/build/validate` and pass `validate-templates.sh`/`smoke.sh`.
2. **Canonical documentation structure:** `docs/quickstart.md` (first game to desktop/emulator/
   device/package), `docs/cookbook.md` or per-module guides (system/lifecycle/input/display/
   storage/audio/power/logging), `docs/porting.md` (engine/FFI), `docs/ci.md`, plus existing
   `docs/sdk.md`/`graphics.md` links and a version compatibility matrix. Docs examples must be
   compiled/tested where feasible (fixtures or `samples` builds).
3. **API reference:** add a curated API reference/links generated or checked against
   `playos-platform-api/include/playos/*.h` and `playos-spec/src/platform-api.md`; at minimum
   provide per-module signatures/semantics/examples and a compile check that examples match
   current headers. Do not duplicate normative spec text; link it.
4. **C++/FFI readiness:** add a C++ compile/link compatibility test (e.g. existing sample or
   test target including `playos/playos.h` compiled as C++11) and a documented Rust/Zig/FFI
   guide/example outline; no new language bindings required in this sprint.
5. **Agent surface:** make `playos` CLI and `playos-dev` machine outputs stable and document a
   command catalog/skill recipe; expose SDK lifecycle operations through `playos_dev_mcp.py`
   where the MCP server is the agent entry point (or document why CLI is the MCP tool surface);
   update canonical `playos-sdk` and `playos-raylib` skills + user shims to the final S90–S94
   commands, validation gates and deployment/packaging loop; add an agent smoke/runbook test.
6. **Game CI guide:** document and provide a template/example CI pipeline (`playos validate`,
   device/desktop build, package verify, optional emulator/device smoke) with no secret/host
   assumptions; ensure it runs in PlayOS CI fixture where practical.
7. **No game networking/feature promises:** keep MVP limitations (`network: false`, no package
   manager, controller-first) explicit; do not introduce external engine dependencies into the
   SDK/image.

---

## Design

### Content map

```text
docs/
  quickstart.md          first project: new → build desktop → emulator/device → package
  cookbook.md            lifecycle, input, saves/cache, audio, assets/shaders, logging, power,
                         perf, pause/quit patterns (with compile-checked snippets)
  api/                   per-module reference (source of truth = platform-api headers/spec)
  porting.md             engine/FFI/C++/Rust/Zig notes; SDL/GLFW/Godot/custom checklists
  ci.md                  build/validate/package/device smoke pipeline examples
  troubleshooting.md     common SDK/profile/toolchain/log failures
templates/
  raylib-2d-starter/     richer playable starter + assets/icon + perf/save/audio metadata
  minimal-wsi/           compact raw GL/Vulkan base (if added)
  existing templates     polish README/manifest/CMake to current conventions
samples/
  sdk-reference/         refreshed evidence + API coverage; optional C++ compatibility sample
```

### Agent integration

- Provide a concise agent command contract (commands, JSON flags, exit codes, validation gates)
  and ensure `playos-sdk`/`playos-raylib` skills route through S91–S94 commands rather than
  stale/manual steps.
- Add/verify MCP parity for project/device operations where it makes sense (e.g. MCP tool
  calls `playos` CLI JSON or `playos-dev` deploy/run/log); preserve existing `playos-dev` MCP.
- Add a test/fixture that executes the documented agent path: `new` → `validate` → `build` →
  `package` → verify/parse JSON (and emulator/deploy where environment allows), asserting
  command output/exit codes; record any hardware-only step as parked.

### API/docs verification

- Extend doc checks to verify code examples compile/link against the exported SDK (host/desktop
  or device stub) where feasible, and check API function names/macros against headers.
- Add `playos_perf.h` integration to the richer starter/template or docs; verify host
  `test_playos_perf` remains in SDK CI.
- Refresh `playos-samples/sdk-reference/README.md` with current S90–S95 validation evidence and
  record a desktop/emulator/sample run where environment allows.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Add/refresh templates and docs (quickstart/cookbook/API/porting/CI/troubleshooting), doc-example checks, CLI/MCP docs/tests, template validation updates. |
| `playos-samples` | Refresh `sdk-reference` evidence; optional C++ compile sample/API coverage updates if needed; keep samples spec-only. |
| `playos-refdistro` | Update canonical `playos-sdk`/`playos-raylib`/`rogallydeveloper` skills + user shims for final S90–S94 commands; docs pointers. |
| `playos-spec` | Close-out Result and any API documentation cross-links/clarifications (no runtime code). |
| `playos-memorymap` | Close-out SDK feature page/STATUS/pins/evidence only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S95-T1 | Design and add richer `raylib-2d-starter` (and optional minimal-WSI starter) with lifecycle/input/storage/audio/assets/perf/manifest; validate through `playos new/build/validate` and templates/smoke checks | `playos-tools` | not started |
| S95-T2 | Write quickstart, task-based API cookbook, troubleshooting, CI and engine/FFI porting docs; link normative spec; add compile/doc-example checks and C++ compatibility test | `playos-tools`, `playos-samples`, `playos-spec` (docs) | not started |
| S95-T3 | Add/refresh API reference/examples per `libplayos` module and verify names/signatures against headers; refresh `sdk-reference` evidence/demo coverage | `playos-tools`, `playos-samples`, `playos-platform-api` (docs/tests only) | not started |
| S95-T4 | Update canonical SDK/raylib/rogally skills + user shims and MCP/JSON command coverage; add agent-path fixture/smoke test and CI guide validation | `playos-refdistro`, `playos-tools` | not started |
| S95-T5 | Close-out: run validation matrix (builds/templates/docs/agent path), Result evidence, pins/roadmap/STATUS/feature-page updates and parked checks | `playos-spec`, `playos-tools`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. A new guide path works end-to-end for a cold adopter/agent: `playos new` → desktop build/run
   → emulator or device run → validate → package/verify (and deploy where dev device available)
   with exact commands documented and tested; no stale paths/commands remain.
2. Richer starter(s) build for device/desktop/emulator via CLI, pass `playos validate` and
   `validate-templates.sh`/`smoke.sh`-style checks, and cover lifecycle/input/storage/audio/
   assets/perf/packaging metadata without violating window/security contracts.
3. Docs include quickstart, per-module API cookbook/examples, C++/FFI/engine porting guide,
   troubleshooting and CI guide; examples compile/link against current SDK/headers; normative
   links point to `platform-api.md`/game-window/performance docs.
4. At least one C++ compile/link compatibility check and API symbol/example consistency check
   pass; `playos_perf` test remains green; sample evidence is refreshed to current stack.
5. Canonical `playos-sdk` and `playos-raylib` skills (and user shims) describe the final CLI,
   package and deploy loop accurately; MCP/JSON agent command coverage is documented/tested;
   the agent-path smoke fixture passes (with explicit parked hardware-only steps if any).
6. Result records test counts, doc/API checks, template/sample evidence, agent-path output,
   docs/skill commits, pins and parked checks.

---

## Test Strategy

- **Host:** template/sample builds via `playos` CLI and `validate-templates.sh`; C++ compile
  test; cookbook/API example compile checks; `test_playos_perf`; Python CLI/MCP tests; doc path
 /license/link checks; `mdbook build` if spec docs edited.
- **Desktop/emulator:** run richer starter on desktop if display/headless harness available;
  emulator run if image/KVM/TCG budget allows; record build-only/parked environment steps.
- **Device:** optional dev Ally validation of guided path (`playos new/build/deploy/run/logs`
  or documented device commands) if device available; record evidence and parked checks.
- **CI:** extend S90/S92 SDK verify workflow to run template/doc/CLI checks and sample/packaging
  round-trip; keep heavy device/emulator jobs manual/self-hosted and documented.

---

## Risks

| Risk | Mitigation |
|---|---|
| Docs/examples rot or don't compile | Compile-check examples/API names against headers/SDK in CI; doc path checks; date/version evidence |
| Richer starter becomes too complex/unmaintainable | Keep copyable structure/comments; test via CLI/validate-templates; retain minimal templates |
| Agent skills drift again after final CLI changes | Update skills from canonical templates/commands; doc/command checker; include agent-path smoke |
| Scope creep into ABI/engine support | No ABI changes; C++ compatibility compile only; engine porting is guidance, no bundled engines |
| Emulator/device validation unavailable | Explicit host/compile checks + record parked emulator/device evidence in Result/STATUS |
| Duplicating spec/API docs | Link normative `platform-api.md`/game-window/performance docs; cookbook shows task patterns, not new contract |

---

## Result

**Closed:** _pending_ — fill at close-out with starter/docs/API/skill changes, test/doc-check/
agent-path evidence, sample/matrix results, pins and parked checks.
