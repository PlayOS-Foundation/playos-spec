# Sprint 129 — Raylib and SDL Starter Expansion

**Goal:** Expand the PlayOS SDK within its supported **Raylib 6.0 and SDL3** surfaces:
bring SDL3 desktop parity, add a buildable C++/Raylib starter and Rust/Zig FFI starters with
C ABI guidance, and keep third-party engine runtimes out of the PlayOS image and SDK.

**Primary outcome:** `playos new`/`build`/`run` works for an SDL3 desktop project and a
C++/Raylib template across desktop/device profiles; Rust and Zig starter/FFI skeletons
compile-check against the same `libplayos` + SDL3/Raylib headers on hosts with those
toolchains and document device cross-build prerequisites; all Raylib/SDL3 templates and
starters validate/package through the existing CLI and contract checks.

**Status:** ✅ Done (2026-12-28) — SDL3 desktop profile, C++/Raylib starter, Rust/Zig FFI starters
and template matrix landed; no engine kits/runtimes added.

**Sequencing:** Done 2026-12-28 after S128 (done 2026-12-28); next SDK sprint is S125.
Requires S95-T2/T4 (C++ compile compatibility check, porting guide), S104–S106 (SDL3
framework/bridge) and S128 (lockfile/SDK manager/host matrix); S57–S59/S129 does not change
platform ABI. Touches `playos-tools`, `playos-samples`, `playos-refdistro` (SDK export
helper), `playos-skills`, `playos-spec`, `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-samples playos-platform-api playos-refdistro playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/docs/sdk.md`, `docs/sdl3-porting.md`, `docs/graphics.md`,
`playos-tools/templates/` (raylib-game, raylib-2d-starter, gl-wsi, sdl3-game, vulkan-wsi),
`playos-tools/sdk/py/playos_cli/build.py`/`cli.py`/`doctor.py`,
`playos-tools/sdk/scripts/build-{device,desktop,emulator}.sh`, `lib-meson-device.sh`,
`playos-tools/sdk/frameworks-src/` (if present), `playos-platform-api/include/playos/*.h`,
`playos-spec/src/platform-api.md` §7 C++/FFI wrappers,
`playos-spec/src/sdk-desktop-shim.md`, `Sprint-95.md`, `Sprint-104.md`–`Sprint-108.md`.

### State of the world (condensed — still authoritative)

- Templates (pre-S129 baseline): `raylib-game` (CMake, ES3/GL43), `raylib-2d-starter`
  (CMake, S95), `gl-wsi`/`vulkan-wsi` (CMake), `sdl3-game` (Meson, device/emulator only;
  desktop profile was unsupported). S129 delivery (see Result): eight templates including
  `cpp-game`, `rust-game`, `zig-game`, and `sdl3-game` device/desktop/emulator. Raylib 6.0
  and SDL3 are the supported SDK engine/framework surfaces; third-party engine runtimes are
  out of scope.
- SDK frameworks: raylib 6.0 (device + desktop), SDL3 3.4.20 device framework + `playos_sdl`
  bridge/cglm plus the S129 host SDL3 desktop framework under
  `sdk/frameworks/sdl3/desktop`; standalone bundle `sdk/frameworks/{raylib,sdl3}`, host
  prerequisites listed in `docs/quickstart.md`. C headers are C99 with C++ guards; S95
  added the C++ compile test.
- `playos` CLI supports `--profile desktop|device|emulator` and variants per template;
  after S129 `sdl3-game` desktop is supported through Meson + the host SDL3 desktop
  framework. Unknown tools/profiles exit 2.
- `playos-platform-api` ABI is 1/0.9.0; new headers must remain C99 and C++11-consumable.
  Porting guidance exists in `docs/sdl3-porting.md`/`docs/graphics.md`; no engine runtime
  is bundled and none may be added to the OS image or SDK. S129 does not add Godot/LOVE/
  Unity or other engine export kits or runtimes.
- Agent skill references are in `playos-skills` (`sdk.md`, `raylib.md`, `stitch-screen.md`
  etc.); checker `playos-tools/tools/check-sdk-docs.sh` enforces paths/tokens.

### Gotchas that will cost hours

- **Stay within the Raylib/SDL3 SDK surfaces.** S129 adds Raylib/SDL3 language starters and
  SDL3 desktop parity only. Do not add engine runtimes, engine export kits, or new graphics
  frameworks; third-party engine integration (Godot/LOVE/Unity or others) is deferred to a
  separate spike/ADR if ever pursued.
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
You are implementing Sprint 129 — Raylib and SDL Starter Expansion.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-129.md,
playos-tools/docs/{sdk,sdl3-porting,graphics}.md; read templates/, SDK CLI/builder scripts,
platform-api headers, sdk-desktop-shim.md and Sprint-95/104–108.

WORK ISOLATED: implement templates/docs/CLI/SDK-export helpers in playos-tools,
playos-samples and playos-spec; platform-api header tests/docs only; close-out S129-T6 is
coordinator-owned. No engine runtime in the OS image and no ABI break.

DELIVERABLE: SDL3 desktop profile support with a documented/verified host SDL3 path; a
buildable C++/Raylib starter; Rust/Zig FFI starters/header checks against libplayos +
SDL3/Raylib with explicit external-tool prerequisites; all existing templates plus the new
starters validate/package through the CLI; CLI/doctor/checker/tests/docs updated and
evidence recorded. No engine export kits or engine runtimes.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the templates and SDK build scripts. Commit per task. Run CLI tests, template
validation/smoke, sample builds, doc checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **SDL3 desktop profile:** enable `sdl3-game --profile desktop` (and Meson project desktop
   builds generally). Preferred path: `export-sdk.sh` builds a host SDL3 desktop framework
   into `sdk/frameworks/sdl3/desktop` (host SDL3 headers/libs, desktop `sdl3.pc` + host
   `libplayos_sdl.a` + `playos-sdl.pc`) plus a desktop `playos.pc` under
   `sdk/desktop/install/pkgconfig`; `build-desktop.sh` handles Meson projects natively
   (`PKG_CONFIG_PATH` desktop paths + rpath) as well as CMake. Fallback: host `sdl3` +
   `playos-sdl` pkg-config with an actionable `doctor` `sdl3_desktop` hint; device/emulator
   keep the bundled framework; VM/GL/audio behavior follows existing desktop shim rules.
2. **C++ starter:** add a copyable `cpp-game` template (CMake, C++17, **raylib 6.0** as the
   rendering framework, `es3`/`gl43` variants, `device`/`desktop`/`emulator` profiles) that
   builds desktop/device through the normal CLI/scripts, uses only `libplayos`/Raylib,
   includes manifest/icon/README and passes validate/smoke/template checks. It is registered
   in `templates list --json` and `validate-templates.sh`; C++ consumers of SDL3 remain
   covered by the `sdl3-game` template plus the C++ header compatibility check.
3. **Rust/Zig FFI starters:** add lightweight `rust-game`/`zig-game` templates registered in
   `templates list --json` targeting the same `libplayos` C ABI plus **SDL3 and/or Raylib C
   libraries** (documented SDK pkg-config/framework paths) and the same game layout. External
   toolchains (`cargo`, `zig`/C cross compiler) are prerequisites, not bundled SDK
   obligations; a `sdk/scripts/check-ffi-starters.sh` helper compile-checks `rust-game`
   (`cargo check`) and `zig-game` (`zig build`) when an exported SDK + toolchain exist and
   emits an explicit `PARKED` result otherwise. No new language runtime bindings beyond
   starter/FFI examples unless trivially generated from headers.
4. **Raylib/SDL3 scope; engine kits deferred:** S129 delivers the Raylib 6.0 and SDL3
   starter/language paths only. Godot/LOVE/Unity or other third-party engine export kits and
   runtimes are explicitly out of scope for S129 (and remain out of the OS/SDK image);
   any future engine integration requires a separate timeboxed spike/ADR. Existing engine
   compatibility notes in the porting docs stay informational.
5. **Compatibility/versioning:** new template ids are additive and appear in
   `templates list --json`; existing template/profile behavior/exit codes stay compatible
   except the intentional new SDL3 desktop support (documented). No ABI changes.
6. **Documentation/agent surface:** update `docs/sdk.md`, `graphics.md`, `sdl3-porting.md`,
   `porting.md`, quickstart, skills and checker tokens; Raylib/SDL3 examples must
   compile/run in evidence or be explicitly parked. Remove any promise of engine export
   kits from S129 docs/roadmap.

---

## Design

```text
templates/
  gl-wsi, raylib-game, raylib-2d-starter, vulkan-wsi, sdl3-game (desktop enabled)
  cpp-game/          (new; C++17 + Raylib 6.0)
  rust-game/, zig-game/ (FFI starter/check against libplayos + SDL3/Raylib, external toolchains)
```

`playos build` selects the right SDK/bridge/pkg-config per template/profile; all device
builds stay musl and rely only on SDK pkg-config/frameworks.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | SDL3 desktop support/doctor/host framework path; `cpp-game`/Rust/Zig starter skeletons + build docs/scripts; CLI/template tests/checker updates. |
| `playos-samples` | Add or update a sample proving C++/FFI/SDL3 desktop path (Raylib/SDL3 only); keep manifest/icon/docs. |
| `playos-platform-api` | Header C++ compile test/docs only; no ABI changes. |
| `playos-refdistro` | Export-sdk host framework packaging/CI if SDL3 desktop framework is SDK-exported; pins at close-out; no runtime image or engine additions. |
| `playos-spec` | `sdk-desktop-shim.md`, graphics/porting docs, S129 scope/results, close-out Result/roadmap (no engine-kit promise). |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S129-T1 | Enable SDL3 desktop profile with chosen host SDL3 path, doctor guidance, docs and build/test fixtures | `playos-tools`, `playos-refdistro` | done |
| S129-T2 | Add C++/Raylib starter template and verify desktop/device builds, validation/manifest/icon/docs | `playos-tools`, `playos-samples` | done |
| S129-T3 | Add Rust/Zig FFI starter skeletons against libplayos + SDL3/Raylib, header checks and external-toolchain documentation/parked handling | `playos-tools`, `playos-samples` | done |
| S129-T4 | Validate the Raylib/SDL3 starter matrix (existing templates + cpp/rust/zig) through CLI/validate-templates/smoke and sample packaging; confirm no engine runtimes/kits are added | `playos-tools`, `playos-samples` | done |
| S129-T5 | Update SDK docs/graphics/porting/skills/checker; run template matrix/smoke and C++ header checks | `playos-tools`, `playos-skills`, `playos-spec` | done |
| S129-T6 | Close-out: Result with build/CI/device evidence, pins, roadmap/STATUS/MODULES, parked engine/toolchain checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `sdl3-game --profile desktop` builds and runs via the documented host SDL3 path; device/
   emulator still build with bundled framework; clean-environment prerequisites are in
   `doctor` and docs; all four existing templates remain green.
2. `cpp-game` builds through CLI for desktop and device (musl), validates manifest/icon,
   includes only `libplayos`/Raylib, and is covered by template/smoke checks.
3. Rust and Zig starter/FFI skeletons appear in `templates list`/`new`/`validate`, compile-check
   through `check-ffi-starters.sh` where toolchains are available, and report explicit
   `PARKED` results with clear prerequisites otherwise; headers remain C99/C++11 compatible;
   no fake success or bundled runtime claim.
4. Raylib 6.0 and SDL3 remain the only SDK engine/framework paths: no engine export kits
   or engine runtimes are added in S129; all existing Raylib/SDL3 templates plus new
   starters validate/package cleanly, and engine kits are documented as deferred to a
   separate spike/ADR.
5. CLI/template tests, smoke/validation, doc checker, spec checks and mdbook pass; Result
   records evidence and parked checks.

---

## Test Strategy

- **Host:** CLI unit tests, template manifest validation, `validate-templates.sh`/`smoke.sh`,
  C++ header compile/link test, SDL3 desktop CMake/Meson build, Rust/Zig compile checks
  when tools exist, and packaging/inspection of the Raylib/SDL3 starters/samples.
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
| Scope creep into third-party engines | S129 is locked to Raylib/SDL3 starters; engine integration (Godot/LOVE/Unity or others) requires a separate spike/ADR and never adds runtimes to the image/SDK. |
| Template matrix expands maintenance/CI cost | Shared template checks/smoke tokens, keep starters copyable and small; CI runs matrix once. |

---

## Result (2026-12-28)

**Delivered**

- **SDL3 desktop profile:** `playos-refdistro/scripts/export-sdk.sh` builds host SDL3 3.4.20
  into `sdk/frameworks/sdl3/desktop/{include,lib,pkgconfig}` with host `sdl3.pc` +
  `playos-sdl.pc` + static `libplayos_sdl.a`, and copies the core `playos.pc` to
  `sdk/desktop/install/pkgconfig/playos.pc`. `build-desktop.sh` detects Meson projects and
  runs native `meson setup`/`meson compile` with desktop pkg-config paths + rpath fallback
  to host `sdl3`/`playos-sdl`; `playos build`/`test`/`run --profile desktop` support Meson;
  `playos doctor` reports `sdl3_desktop`. `playos test --runtime` parks with a clear
  Wayland-session message when only Xvfb is available.
- **C++ starter + sample:** `templates/cpp-game` (C++17, CMake, Raylib 6.0 es3/gl43,
  device/desktop/emulator, manifest/icon/README) registered in `templates list`; new
  `playos-samples/cpp-demo` validated and built device (musl) + desktop (glibc).
- **Rust/Zig FFI starters:** `templates/rust-game` (Cargo + `build.rs`) and
  `templates/zig-game` (`build.zig`) registered with `cargo`/`zig` build-system detection,
  `unsupported_build_system` guidance from `playos build`, and
  `sdk/scripts/check-ffi-starters.sh` (`cargo check --offline` / `zig build` when available,
  explicit `PARKED` otherwise; wired into `smoke.sh` and CI).
- **Bundle/docs/skills:** `export-sdk-bundle.sh` stages eight canonical templates;
  `validate-templates.sh` validates all eight manifests and builds 15 variants;
  `docs/sdk.md`, `quickstart.md`, `graphics.md`, `sdl3-porting.md`, `porting.md`,
  README/AGENTS/copilot, `playos-skills` references, `sdk-desktop-shim.md` and
  `check-sdk-docs.sh` updated (508 checks). No engine kits or engine runtimes added.

**Commits:** `playos-tools` `04f3974`, `playos-samples` `b023712`,
`playos-refdistro` `53b2218`, `playos-skills` `e049fc9` (spec/refdistro pins in the close-out commits).

**Evidence**

- `python3 -m unittest discover -s sdk/tests` → **140/140 OK** (7 new `test_playos_s129.py`;
  CLI/check/lock/bundle tests updated for eight templates and Meson desktop).
- `PLAYOS_SDK=sdk bash sdk/scripts/validate-templates.sh templates <tmp>` → **15 variants
  ok** (gl-wsi gles3/gl46/desktop, vulkan-wsi device+SPIR-V, raylib-game/raylib-2d-starter/
  cpp-game es3/gl43/desktop, sdl3-game device/desktop via Meson).
- `PLAYOS_SDK=sdk bash sdk/scripts/smoke.sh` → **ok** (samples, templates, sdl3 framework
  smoke, host+musl C++ header check, FFI check).
- `PLAYOS_SDK=sdk bash sdk/scripts/check-ffi-starters.sh` → `ffi-starters: checked=0
  parked=2` (explicit `PARKED` for `rust-game`/`zig-game`; no cargo/zig on this host).
- `playos validate playos-samples/cpp-demo --json` → ok; `build-device.sh` →
  `ld-musl-x86_64.so.1`; `build-desktop.sh` → glibc host binary.
- SDL3 desktop runtime: built `templates/sdl3-game` desktop and ran it under headless
  Weston Wayland (`XDG_RUNTIME_DIR`/`WAYLAND_DISPLAY`) — 1920x1080 GL 3.3 context
  (llvmpipe), virtual gamepad opened, **113 frames**, clean `TERMINATE`/exit. `playos test
  templates/sdl3-game --profile desktop --runtime --runtime-timeout 3` under Wayland →
  `ok: true`, tiers `static/build/host: pass`, `device: parked`; without Wayland it parks
  the runtime probe.
- `tools/check-sdk-docs.sh` → **508 checks, 0 failures**; `playos-spec` `check-sprints.sh`
  → 145 docs, 0 failures; `playos-skills/scripts/check-repo.sh` → 0 failures.

**Parked checks**

- Rust/Zig compile checks were not executed (no `cargo` or `zig` installed); the script
  emits explicit `PARKED` with prerequisites. Rust/Zig device cross-builds remain
  unverified.
- New templates/samples were not deployed/run on the ROG Ally or emulator; no full
  Buildroot image rebuild (SDK export ran against the existing `output/ally`).
- No engine export kits or runtimes (Godot/LOVE/Unity or others) were added; any future
  engine integration remains a separate spike/ADR.
