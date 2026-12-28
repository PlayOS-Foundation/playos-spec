# Sprint 129 — Engine and Language Starter Expansion

**Goal:** Make the SDK productive beyond C/C++-with-raylib: bring SDL3 desktop parity, add
buildable C++ and Rust/Zig starter paths with C ABI/FFI guidance, and provide concrete
engine export kits (Godot/LOVE/Unity checklists/templates) without adding engine runtimes to
the OS.

**Primary outcome:** `playos new`/`build`/`run` works for an SDL3 desktop project and a C++
template across desktop/device profiles; Rust and Zig starter/FFI skeletons compile-check
against the same headers on hosts with those toolchains and document device cross-build
prerequisites; engine developers have a tested import/packaging playbook for Godot/LOVE/
Unity that produces a valid PlayOS manifest/`.gpk`.

**Status:** 🟡 Specified (2026-12-28) — implementation not started.

**Sequencing:** Requires S95-T2/T4 (C++ compile compatibility check, porting guide), S104–S106
(SDL3 framework/bridge), S57–S59/S129 does not change platform ABI; independent of S122–S127.
Touches `playos-tools`, `playos-samples`, `playos-refdistro` (SDK export helper if needed),
`playos-platform-api` (header compatibility/tests only), `playos-spec`, `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-samples playos-platform-api playos-refdistro playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/docs/sdk.md`, `docs/sdl3-porting.md`, `docs/graphics.md`,
`playos-tools/templates/` (raylib-game, gl-wsi, sdl3-game, vulkan-wsi),
`playos-tools/sdk/py/playos_cli/build.py`/`cli.py`/`doctor.py`,
`playos-tools/sdk/scripts/build-{device,desktop,emulator}.sh`, `lib-meson-device.sh`,
`playos-tools/sdk/frameworks-src/` (if present), `playos-platform-api/include/playos/*.h`,
`playos-spec/src/platform-api.md` §7 C++/engine wrappers,
`playos-spec/src/sdk-desktop-shim.md`, `Sprint-95.md`, `Sprint-104.md`–`Sprint-108.md`.

### State of the world (condensed — still authoritative)

- Templates: `raylib-game` (CMake, ES3/GL43), `gl-wsi` (CMake), `vulkan-wsi` (CMake),
  `sdl3-game` (Meson, device/emulator only; **desktop profile unsupported**). No C++,
  Rust or Zig starter; no engine export kit beyond the SDL3 porting playbook/docs.
- SDK frameworks: raylib 6.0 (device + desktop?), SDL3 3.4.20 device framework + `playos_sdl`
  bridge/cglm; standalone bundle `sdk/frameworks/{raylib,sdl3}`, host prerequisites listed
  in `docs/quickstart.md`. C headers are C99 with C++ guards; S95 plans a C++ compile test.
- `playos` CLI currently supports `--profile desktop|device|emulator` and variants per
  template; `sdl3-game` desktop intentionally exits 2. Unknown tools/profiles exit 2.
- `playos-platform-api` ABI is 1/0.9.0; new headers must remain C99 and C++11-consumable.
  Engine porting guidance exists in `docs/sdl3-porting.md`/`docs/graphics.md`; no engine
  runtime is bundled and none may be added to the OS image.
- Agent skill references are in `playos-skills` (`sdk.md`, `raylib.md`, `stitch-screen.md`
  etc.); checker `playos-tools/tools/check-sdk-docs.sh` enforces paths/tokens.

### Gotchas that will cost hours

- **Do not bundle or promise an engine runtime.** Engine templates/examples may be runnable
  projects or scripts, but the SDK/OS image must not add Godot/Unity/LOVE binaries as
  system packages; document third-party toolchain/prerequisites and license constraints.
- **SDL3 desktop must be explicit about where SDL3 comes from.** Either export a host
  framework build with SDK-relative pkg-config or require documented host SDL3-dev; keep
  device/emulator on the bundled framework and never leak host `/usr` paths into device
  pkg-config. Test the exact chosen path in a clean environment.
- **C++ ABI/headers:** compiling as C++ must not break C linkage, struct layouts, enum
  values or C99 consumers; add `extern "C"`/compile tests and avoid C++-only constructs in
  public headers. Do not change ABI signatures for convenience.
- **Rust/Zig toolchains are external.** Do not claim they are bundled by the SDK unless
  actually exported/tested. Provide headers, build helpers and explicit prerequisites;
  skeleton compile checks may be parked when toolchain is absent, but never fake success.
- **Messy engine export trees break package/manifest rules:** `.gpk` must include only safe
  files (no build dirs, symlinks, secrets, huge junk), manifest must have safe id/version/
  icon/executable, and the game must launch under PlayOS lifecycle/sandbox rules. Engine
  scripts must not bypass `libplayos`.
- **Keep CLI machine contract:** new template ids/profiles/variants must appear in
  `templates list --json`, `validate`, `doctor` and exit codes consistently; update
  `validate-templates.sh`/`smoke.sh` and docs/checker.
- **Do not edit generated SDK payloads** or require a full Buildroot rebuild unless a
  host framework compilation step actually needs it; document any rebuild/pin change.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 129 — Engine and Language Starter Expansion.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-129.md,
playos-tools/docs/{sdk,sdl3-porting,graphics}.md; read templates/, SDK CLI/builder scripts,
platform-api headers, sdk-desktop-shim.md and Sprint-95/104–108.

WORK ISOLATED: implement templates/docs/CLI/SDK-export helpers in playos-tools,
playos-samples and playos-spec; platform-api header tests/docs only; close-out S129-T6 is
coordinator-owned. No engine runtime in the OS image and no ABI break.

DELIVERABLE: SDL3 desktop profile support with a documented/verified host SDL3 path; a
buildable C++ starter; Rust/Zig FFI starters/header checks with explicit external-tool
prerequisites; tested Godot/LOVE/Unity export/import/packaging kits (docs/examples) that
produce valid manifests/.gpk; all four existing templates still build; CLI/doctor/checker/
tests/docs updated and evidence recorded.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the templates and SDK build scripts. Commit per task. Run CLI tests, template
validation/smoke, sample builds, doc checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **SDL3 desktop profile:** enable `sdl3-game --profile desktop` using a documented host
   SDL3 path (prefer an SDK-exported host framework with SDK-relative pkg-config; otherwise
   require `sdl3`/deps pkg-config and fail with an actionable doctor hint). Device/emulator
   keep the bundled framework; VM/GL/audio behavior follows existing desktop shim rules.
2. **C++ starter:** add a copyable `cpp-game` template (CMake, C++11/17, raylib or raw GL
   as appropriate) that builds desktop/device through the normal CLI/scripts, uses only
   `libplayos`, includes manifest/icon/README and passes validate/smoke/template checks.
3. **Rust/Zig FFI starters:** add lightweight starter/FFI skeletons with correctness-first
   headers/build docs; they must use the same `libplayos` C ABI and produce the same game
   layout. External toolchains (`cargo`, `zig`/C cross compiler) are prerequisites, not
   bundled SDK obligations; tests compile-check on hosts where tools exist and park
   explicitly otherwise. No new language runtime bindings beyond starter/FFI examples unless
   trivially generated from headers.
4. **Engine export kits:** deliver practical, tested guides/templates for Godot, LOVE and
   Unity covering export layout, manifest/icon, `libplayos`/audio/window requirements,
   packaging `.gpk`, and a sample/smoke project where feasible; no engine binaries shipped
   in the OS/SDK. Document unsupported engine features honestly.
5. **Compatibility/versioning:** new template ids are additive and appear in
   `templates list --json`; existing template/profile behavior/exit codes stay compatible
   except the intentional new SDL3 desktop support (documented). No ABI changes.
6. **Documentation/agent surface:** update `docs/sdk.md`, `graphics.md`, `sdl3-porting.md`,
   quickstart, skills and checker tokens; examples must compile/run in evidence or be
   explicitly parked.

---

## Design

```text
templates/
  gl-wsi, raylib-game, vulkan-wsi, sdl3-game (desktop enabled)
  cpp-game/          (new)
  rust-game/, zig-game/ (FFI starter/check, external toolchains)
engine kits/         (Godot/LOVE/Unity export examples/docs)
```

`playos build` selects the right SDK/bridge/pkg-config per template/profile; all device
builds stay musl and rely only on SDK pkg-config/frameworks.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | SDL3 desktop support/doctor/host framework path; `cpp-game`/Rust/Zig starter skeletons + build docs/scripts; engine kit docs/examples; CLI/template tests/checker updates. |
| `playos-samples` | Add or update a sample proving C++/FFI/SDL3 desktop/engine path; keep manifest/icon/docs. |
| `playos-platform-api` | Header C++ compile test/docs only; no ABI changes. |
| `playos-refdistro` | Export-sdk host framework packaging/CI if SDL3 desktop framework is SDK-exported; pins at close-out; no runtime image engine additions. |
| `playos-spec` | `sdk-desktop-shim.md`, `platform-api.md` wrappers, graphics/porting docs, close-out Result/roadmap. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S129-T1 | Enable SDL3 desktop profile with chosen host SDL3 path, doctor guidance, docs and build/test fixtures | `playos-tools`, `playos-refdistro` | not started |
| S129-T2 | Add C++ starter template and verify desktop/device builds, validation/manifest/icon/docs | `playos-tools`, `playos-samples` | not started |
| S129-T3 | Add Rust/Zig FFI starter skeletons/header checks and explicit external-toolchain documentation/parked handling | `playos-tools`, `playos-samples` | not started |
| S129-T4 | Add Godot/LOVE/Unity export kits (templates/examples/docs) with packaging/manifest/launch validation where feasible | `playos-tools`, `playos-samples` | not started |
| S129-T5 | Update SDK docs/graphics/porting/skills/checker; run template matrix/smoke and C++ header checks | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S129-T6 | Close-out: Result with build/CI/device evidence, pins, roadmap/STATUS/MODULES, parked engine/toolchain checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `sdl3-game --profile desktop` builds and runs via the documented host SDL3 path; device/
   emulator still build with bundled framework; clean-environment prerequisites are in
   `doctor` and docs; all four existing templates remain green.
2. `cpp-game` builds through CLI for desktop and device (musl), validates manifest/icon,
   includes only `libplayos`, and is covered by template/smoke checks.
3. Rust and Zig starter/FFI skeletons compile-check where toolchains are available and fail
   with clear prerequisite messages otherwise; headers remain C99/C++11 compatible; no fake
   success or bundled runtime claim.
4. Godot/LOVE/Unity export kits produce valid manifests/.gpk (or documented parked engine
   export test with exact blocker) and clearly state OS/SDK boundaries; no engine binaries
   added to the image.
5. CLI/template tests, smoke/validation, doc checker, spec checks and mdbook pass; Result
   records evidence and parked checks.

---

## Test Strategy

- **Host:** CLI unit tests, template manifest validation, `validate-templates.sh`/`smoke.sh`,
  C++ header compile/link test, SDL3 desktop CMake/Meson build, Rust/Zig compile checks
  when tools exist, engine kit fixture packaging/inspection.
- **Emulator/QEMU:** optional build/run smoke for new templates.
- **On device (ROG Ally):** C++/SDL3/engine sample deploy/run where applicable; park with
  exact reason if hardware/toolchain unavailable.
---

## Risks

| Risk | Mitigation |
|---|---|
| Host SDL3 dependency breaks offline/clean builds | Export SDK-relative host framework or require documented pkg-config with `doctor` checks; device uses bundled framework. |
| C++/FFI drift from C ABI | Compile tests for every public header, C99/C++11 matrix, no ABI signature changes. |
| Rust/Zig toolchain variability | Treat as external prerequisites, compile-check when available, explicit parked results, no bundled runtime promise. |
| Engine kits become stale or violate packaging/sandbox | Keep minimal tested examples, validate manifests/.gpk/game launch, no engine runtime in image, document limits. |
| Template matrix expands maintenance/CI cost | Shared template checks/smoke tokens, keep starters copyable and small; CI runs matrix once. |
