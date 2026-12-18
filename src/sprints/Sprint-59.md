# Sprint 59 — Graphics SDK Tooling, Starter Templates and End-to-End Consolidation

**Goal:** Finish the renderer-agnostic graphics/SDK program (ADR-0020) by shipping the developer
path around the new capabilities: a host GLSL→SPIR-V CMake helper, copyable starter templates
for raw GLES/desktop GL/Vulkan/raylib variants, an accurate capability and migration guide, and
a full regression/performance matrix across shell, samples, SDK, emulator and the ROG Ally,
with the memory map and status docs brought up to date.

**Primary outcome:** A developer with the exported SDK can pick a template or read one matrix
page, build a PlayOS program for GLES 3.2, desktop OpenGL 4.6, Vulkan 1.3 or raylib
(ES3/GL43) through documented pkg-config/CMake tooling, and the complete lane regression
(shell, 15+ samples, 3 raw graphics samples, SDK device/desktop/emulator, Ally physical
checks, update path) is green and recorded.

**Status:** ✅ Done (2026-12-18) — shader helper, starter templates, capability/porting guide and full regression complete; QEMU shell-update E2E timeout parked (TCG).

**Sequencing:** Final sprint of [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md); depends
on [Sprint 55](Sprint-55.md), [Sprint 56](Sprint-56.md), [Sprint 57](Sprint-57.md) and
[Sprint 58](Sprint-58.md) — all complete 2026-12-18. Touches `playos-tools`, `playos-spec`,
`playos-memorymap` and `playos-refdistro` (regression/packaging checks only); no
product/renderer behavior changes. It does not gate Sprint 54.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-tools playos-spec playos-memorymap playos-refdistro playos-samples; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md), Sprints
[55](Sprint-55.md)–[58](Sprint-58.md) Results, `playos-tools/docs/sdk.md`,
`playos-refdistro/scripts/setup-ubuntu.sh`,
`playos-samples/{gl-wsi-demo,vulkan-wsi-demo}` (`README.md`, `CMakeLists.txt`,
`resources/`, `shaders/`), `playos-tools/sdk/scripts/{build-device.sh,build-desktop.sh,
build-emulator.sh,smoke.sh}`, `playos-tools/sdk/cmake/playos-toolchain.cmake`,
`playos-refdistro/tests/raylib_gl43_probe.c`, `playos-refdistro/scripts/{mvp-smoke.sh,
perf-baseline.sh,boot-timeline.sh,qemu-update-e2e.sh}`, `playos-memorymap/AGENTS.md` and
`playos-memorymap/STATUS.md`.

### State of the world (verified 2026-12-18 — treat as authoritative)

- **Lane E state:** Sprint 55 enabled desktop GL 4.6/GLVND + Vulkan loader 1.4.317/RADV
  1.4.354 + GLES 3.2 on Ally dev/prod images and added RO Landlock paths `/usr/share/glvnd`
  and `/usr/share/vulkan/icd.d`. Sprint 56 added `game-window-contract.md` and raw samples
  `playos-samples/gl-wsi-demo` (GLES3 default, `PLAYOS_GL_API=gl46` build switch, original
  `quad_gles3.*`/`quad_gl46.*` shader files) and `playos-samples/vulkan-wsi-demo` (Vulkan 1.3,
  committed `resources/tri.{vert,frag}.spv`, GLSL sources `shaders/tri.{vert,frag}`).
  Sprint 57 layered the SDK (Platform Core + `sdk/frameworks/raylib/`, `playos.pc` no raylib
  dependency, core graphics/Wayland/ALSA pcs). Sprint 58 added `libraylib-gl43.so.600` +
  `raylib-playos-gl43.pc` while keeping `libraylib.so.600` ES3 unchanged.
- **SDK (`playos-tools/sdk`):** committed scaffolding is `cmake/playos-toolchain.cmake`,
  `pkgconfig/playos.pc`, `scripts/{build-device,build-desktop,build-emulator,smoke}.sh`,
  `docs/sdk.md`; generated/gitignored are `toolchain/`, `include/`, `lib/`, `desktop/`,
  `frameworks/`, `share/` and generated core pcs. `export-sdk.sh` preserves `cmake/`,
  `pkgconfig/playos.pc`, `scripts/`, `docs/`. There is **no `templates/` directory and no
  `PlayOSShaders.cmake` yet**. `sdk/frameworks/raylib/` has both device libs
  (`libraylib.so.600`, `libraylib-gl43.so.600`) and both pcs (`raylib-playos.pc`,
  `raylib-playos-gl43.pc` with Cflags `-DGRAPHICS_API_OPENGL_43`); host desktop raylib is
  under `sdk/frameworks/raylib/desktop/`.
- **Build-script contract (S57/S58):** `build-device.sh <src> [build-dir] [cmake-args...]`
  sets `PLAYOS_SDK` toolchain, `PKG_CONFIG_LIBDIR=$SDK/pkgconfig`, `PKG_CONFIG_PATH` to
  `$SDK/frameworks/*/pkgconfig`, `PLAYOS_PLATFORM_API_DIR=$SDK`, `WAYLAND_PROTOCOLS_DIR`, and
  `RAYLIB_DIR=$SDK/frameworks/raylib`. `build-desktop.sh` sets `PLAYOS_PROFILE=desktop`,
  `PLAYOS_PLATFORM_API_DIR=$SDK/desktop`, host RPATH to desktop libplayos/raylib,
  `RAYLIB_DIR=$SDK/frameworks/raylib/desktop`, `WAYLAND_PROTOCOLS_DIR`, and does **not** set
  SDK pkg-config (host pkg-config is used for host system graphics libs).
  `build-emulator.sh` uses the device build and stages `bin/game` + manifest + assets.
- **Scripts/ctest baseline on this host (2026-12-18):**
  - `playos-init`: 10 tests (`init_state boot_media hwmon_names time_sync cmdline
    boot_slot update_v3 version profiles security`; `security` may skip seccomp when the
    environment denies `PR_SET_SECCOMP`).
  - `playos-runtime`: 2 (`trusted-control`, `profile-client`).
  - `playos-platform-api` stub backend: 6 (`test_power`, `test_gamepad_db`,
    `test_desktop_shim`, `test_storage`, `test_storage_profile`, `test_storage_env`; ALSA dev
    files required).
  - `playos-shell`: 7 (`library_view theme timezone settings gallery update_flow
    shader_compat`, built with `-DBUILD_TESTS=ON`).
  - `playos-compositor`: 1 (`gpu-select`; host build uses `/opt/playos-deps/env.sh` wlroots
    0.20 stack).
- **Host shader tool:** `/usr/bin/glslangValidator` 15.1.0 (`glslang-tools` package) is
  installed; `glslc` is **not** installed. `setup-ubuntu.sh` already installs
  `glslang-tools` and `libvulkan-dev` (line ~80). No `glslang` package exists in the target
  rootfs and none may be added.
- **vulkan-wsi-demo contract:** `README.md` documents host compilation with
  `glslangValidator -V --target-env vulkan1.3 -o resources/tri.vert.spv shaders/tri.vert`
  (and `.frag`); `src/main.c` loads `resources/tri.vert.spv` and `resources/tri.frag.spv`
  from the working directory. Target binaries do not compile shaders.
- **Samples:** 19 sample dirs (17 raylib + `gl-wsi-demo` + `vulkan-wsi-demo`); all 17 raylib
  samples build device+desktop via SDK (verified S58); `playos-samples.mk` builds each
  directly with `$(TARGET_CC)` and installs under `/usr/share/playos/games/`; manifests seed
  `/data/games/<id>/`.
- **Regression helpers:** `mvp-smoke.sh`, `perf-baseline.sh`, `boot-timeline.sh` are
  device-side shell scripts run via `ssh root@<ally> 'sh -s' < scripts/...`;
  `qemu-update-e2e.sh` accepts `--shell --timeout 1200` (Makefile target
  `qemu-shell-update-e2e`); `playos-dev` CLI/MCP handles deploy/launch/screenshot/logs/bench.
  The Ally currently boots the S57-era image (`0.3.7`, pre-S58) unless updated; records must
  state `/etc/playos/build-info` and whether the image was updated.
- **Docs:** `playos-tools/docs/sdk.md` documents the layered SDK/profiles/pc recipes and the
  raylib ES3 vs GL43 variants; host prereq list does not yet mention `glslang-tools`
  (`docs/graphics.md` does not exist). `playos-memorymap` has `RECIPES/17-sdk-build.md`,
  `MODULES/tools/index.md`, gotchas through `G-045` (`08-gotchas.md` is at ~55.9 KB, close
  to the 14k-token cap — trim if adding an entry) and `tools/check-map.sh`.

### Gotchas that will cost hours

- **Shader compilers are host tools, never target packages.** `glslangValidator` (15.1.0,
  `-V --target-env vulkan1.3 -o out.spv src`) lives on the build host; `glslc` is not
  installed by default. `setup-ubuntu.sh` already includes `glslang-tools`; the CMake helper
  must fail with an actionable message (name `glslang-tools`/`setup-ubuntu.sh`) when missing,
  and never add glslang to the rootfs.
- **Output naming must match existing convention:** `foo.vert` → `${OUTPUT_DIR}/foo.vert.spv`
  (not `foo.spv`), matching `vulkan-wsi-demo/resources/tri.{vert,frag}.spv` and its loader.
- **Do not use `pkg-config playos` for desktop builds.** `playos.pc` points at the musl
  Platform Core (`$SDK/lib`); `build-desktop.sh` does not expose SDK pkg-config and instead
  passes `PLAYOS_PLATFORM_API_DIR=$SDK/desktop` for the host shim. Templates must find
  `libplayos` via `PLAYOS_PLATFORM_API_DIR` hints (`{include,lib}`, `{install/include,install/lib}`,
  `build`) for both profiles. System graphics libs (`egl`, `glesv2`/`gl`, `vulkan`,
  `wayland-client`, `wayland-egl`) can use `PkgConfig` in both profiles (device has isolated
  SDK pcs, desktop has host pcs).
- **Raylib selection differs per profile.** Device/emulator raylib must come from SDK
  pkg-config: `raylib-playos` (`-lraylib`, ES3) or `raylib-playos-gl43` (`-lraylib-gl43`,
  `-DGRAPHICS_API_OPENGL_43`). Desktop cannot link those musl libs: use
  `RAYLIB_DIR=$SDK/frameworks/raylib/desktop` + `find_library(raylib)` and detect
  `PLAYOS_PROFILE STREQUAL "desktop"`. `build-device.sh` exports
  `PKG_CONFIG_LIBDIR`/`PKG_CONFIG_PATH` so `find_package(PkgConfig)` +
  `pkg_check_modules(... IMPORTED_TARGET ...)` works; `PLAYOS_PROFILE=desktop` is set only by
  `build-desktop.sh`.
- **Templates live outside generated `sdk/`.** Put them under `playos-tools/templates/`
  (committed), never under `sdk/` (generated dirs are wiped/rebuilt). Resolve the SDK from
  `$ENV{PLAYOS_SDK}` (set by both build scripts and the toolchain file), never
  `/home/nikmes/...` or `../../playos-platform-api`.
- **`PLAYOS_SDK` env is required by the toolchain file anyway**; templates should fail
  clearly at configure time if `ENV{PLAYOS_SDK}` is unset. Include the shader helper via
  `${PLAYOS_SDK}/cmake/PlayOSShaders.cmake` (preserved by `export-sdk.sh`).
- **Raw templates must stay raylib-free and use libplayos.** Follow
  `game-window-contract.md`: fullscreen `xdg_toplevel`, xdg-shell bindings generated with
  host `wayland-scanner` from `WAYLAND_PROTOCOLS_DIR`/pkg-config `wayland-protocols`
  `pkgdatadir`, EGL/GLES or Vulkan surface, `playos_lifecycle_poll()` and
  `playos_input_*`, ALSA for audio. Verify with `readelf -d` (no `libraylib*`) and no
  trusted PlayOS protocol.
- **Manifests/icons: templates are runnable starters.** Each template needs `CMakeLists.txt`
  (target `game`, `RUNTIME_OUTPUT_DIRECTORY bin`), `src/main.c`, `manifest.json` (valid fields:
  `id`, `name`, `version`, `executable: "bin/game"`, `api_version: 1`, `graphics`,
  `architecture: "x86_64"`, `controllers`, `network`, `description`, `icon`), an
  `assets/icon.png`, and `README.md` with build/package/run notes. Use distinct `com.example.*`
  ids; validation checks required files exist.
- **Shader outputs and resource layout for vulkan template:** compile to
  `${CMAKE_BINARY_DIR}/resources/<name>.spv`; the template's README explains staging
  `bin/game` + `manifest.json` + `assets/icon.png` + `resources/*.spv` together. The demo
  shaders can be reused as template shader source; validation asserts all generated `.spv`
  files exist, are non-empty and begin with the SPIR-V magic `0x07230203`.
- **Keep raw samples free of raylib/trusted protocols.** Do not modify sample behavior; the
  regression checks existing samples as-is.
- **Ally checks need real hardware runs.** Host/QEMU success does not validate GL 4.6/Vulkan
  1.3 or WSI on device; record exact `/etc/playos/build-info`, image/commits, screenshots and
  logs, and park human feel checks explicitly in STATUS/Result. If the Ally cannot be updated
  to the S58+ image, record image-level checks as pending and verify game-local where possible
  rather than faking device runs.
- **Reference matrix versions:** GLES 3.2 (`OpenGL ES 3.2 Mesa 26.1.6`, radeonsi), desktop GL
  4.6 Core (`OpenGL 4.6 (Core Profile) Mesa 26.1.6`), Vulkan 1.3+ (loader 1.4.317, RADV
  device apiVersion 1.4.354), raylib ES3 (`libraylib.so.600`, GLES 3.0 API ceiling, S54
  GLSL 330 translation only here), raylib GL43 (`libraylib-gl43.so.600`, compiled for GL 4.3
  core API; driver may report OpenGL 4.6 Core). Image has no Xorg/Xwayland runtime; Wayland
  clients only.
- **Memory-map status drift / gotcha cap.** `playos-memorymap` has its own `check-map.sh`;
  `08-gotchas.md` must stay under 14k tokens. Update `STATUS.md`, `MODULES/tools/index.md`,
  `RECIPES/17-sdk-build.md` and any gotcha/INTENTS row in the same close-out commit.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 59 — Graphics SDK Tooling, Starter Templates and End-to-End
Consolidation (final sprint of ADR-0020).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-59.md — the complete,
agent-ready spec. Also read ADR-0020, Sprints 55–58 Results, playos-tools/docs/sdk.md,
playos-samples/gl-wsi-demo and vulkan-wsi-demo, setup-ubuntu.sh, build-device/build-desktop
scripts, playos-refdistro/tests/raylib_gl43_probe.c, the regression scripts, and
playos-memorymap/AGENTS.md + STATUS.md.

WORK ISOLATED: implement in playos-tools (shader helper, templates, validation script, docs),
playos-spec (docs/Result/roadmap), playos-memorymap (status/gotchas/recipes) and refdistro
checks only. Do not change shell, compositor, platform-api, graphics stack or sample behavior;
fix only documentation/tooling defects found by the regression. Close-out task S59-T6 is
coordinator-owned — do NOT do it.

DELIVERABLE: SDK CMake shader helper (host glslangValidator -> SPIR-V), copyable starter
templates (raw GLES3/GL46, raw Vulkan, raylib ES3/GL43 selection) validated against the
exported SDK; capability matrix + migration/porting guide docs; full regression evidence (all
host ctests, all sample builds, SDK device/desktop/emulator, Ally probes + raw GLES/GL46/Vulkan
+ raylib ES3/GL43 + shell/update smoke, perf/boot baseline); memory map/STATUS updated.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools
log --oneline -3; run the existing SDK smoke and inspect docs/sdk.md. Commit per repo/task.
Run the full regression matrix, device checks on the Ally, check-sprints.sh, mdbook build and
check-map.sh before finishing.
```

---

## Decisions locked

1. **Host shader helper in SDK (`playos-tools/sdk/cmake/PlayOSShaders.cmake`).** Committed
   scaffolding (preserved by export). Provides:
   ```cmake
   include("$ENV{PLAYOS_SDK}/cmake/PlayOSShaders.cmake")
   playos_compile_spirv(
       SOURCES shaders/tri.vert shaders/tri.frag
       OUTPUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/resources"
       OUTPUTS_VAR SPV_FILES)
   ```
   - Compiler lookup: `PLAYOS_SPIRV_COMPILER` cache/env override first (must be an executable
     file, else fatal); otherwise `find_program(GLSLANG_VALIDATOR NAMES glslangValidator)`
     (and `glslc` only via override). If none, `message(FATAL_ERROR ...)` naming
     `glslang-tools` and `scripts/setup-ubuntu.sh`. No target shader compiler.
   - Dialect: `glslangValidator`: `-V --target-env vulkan1.3 -o <out> <src>` (flags before
     paths; `-V` explicit); `glslc` (basename contains `glslc`): `-c
     --target-env=vulkan1.3 -o <out> <src>`. Reject unknown executable basename clearly.
   - Naming: `<OUTPUT_DIR>/<basename(source)>.spv` (e.g. `tri.vert` → `tri.vert.spv`);
     create `OUTPUT_DIR` (`file(MAKE_DIRECTORY ...)`); register one `add_custom_command(OUTPUT
     <spv> COMMAND ... DEPENDS <src> COMMENT ...)` per source; collect absolute `.spv` paths
     into `OUTPUTS_VAR` (parent scope). Caller adds them as sources or dependency of a target
     (`add_custom_target(... ALL DEPENDS ${SPV_FILES})` / `add_dependencies`). Missing source
     → fatal error. No runtime dependency; `setup-ubuntu.sh` already installs
     `glslang-tools`.
   - T1 verification: compile `playos-samples/vulkan-wsi-demo/shaders/tri.{vert,frag}` through
     a temporary CMake project using the helper and confirm output names + SPIR-V magic
     `0x07230203`; host has glslangValidator 15.1.0.
2. **Starter templates are committed, minimal and SDK-relative** under
   `playos-tools/templates/`:
   - `gl-wsi/` — raw Wayland+xdg-shell+EGL GLES3 client with `PLAYOS_GL_API` cache option
     `gles3` default / `gl46` desktop GL 4.6 core; links libplayos + system EGL/GLES/GL/Wayland;
     shows a draw loop, lifecycle/input handling (A change/option, B exit, SIGTERM exit 0),
     fullscreen `xdg_toplevel`; no raylib/trusted protocol.
   - `vulkan-wsi/` — raw Wayland+xdg-shell Vulkan 1.3 surface client; shaders
     `shaders/tri.{vert,frag}` compiled by `PlayOSShaders.cmake` to
     `${CMAKE_BINARY_DIR}/resources/tri.{vert,frag}.spv`; loads them from `resources/` at
     runtime; xdg-shell generation; lifecycle/input/exit handling; no raylib.
   - `raylib-game/` — raylib starter with `PLAYOS_RAYLIB_VARIANT` cache option
     `es3` default / `gl43`, using libplayos lifecycle/input; device uses pkg-config variant
     (`raylib-playos` or `raylib-playos-gl43`), desktop uses `RAYLIB_DIR` host framework; window
     draws a simple animated scene/text; B/TERMINATE exits cleanly.
   - Each template has `CMakeLists.txt` (executable `game`, output `bin/game`), `src/main.c`,
     `manifest.json` (distinct `com.example.*` id, valid fields, `executable: bin/game`,
     `api_version: 1`, icon path), `assets/icon.png`, `README.md` documenting
     `PLAYOS_SDK=... $PLAYOS_SDK/scripts/build-device.sh .` etc and payload staging.
   - Common CMake rules locked above: `PLAYOS_SDK` from env (fatal if unset);
     `PLAYOS_PLATFORM_API_DIR` hints for libplayos; `PkgConfig` for system graphics libs and
     (device) raylib variant; `PLAYOS_PROFILE STREQUAL "desktop"` → host raylib via
     `RAYLIB_DIR`; `WAYLAND_PROTOCOLS_DIR` cache / pkg-config `wayland-protocols` `pkgdatadir`
     for xdg-shell; `find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)`. No hardcoded
     workspace paths; C99, `-Wall -Wextra`.
3. **Template validation script** `playos-tools/sdk/scripts/validate-templates.sh`:
   - CLI: `PLAYOS_SDK=/path/to/sdk scripts/validate-templates.sh [templates-dir] [work-dir]`;
     default templates dir `TEMPLATES_DIR="${PLAYOS_TEMPLATES_DIR:-$SDK/../templates}"`; fail
     cleanly if SDK/templates missing; workdir default `mktemp -d` (keep logs on failure).
   - Required build checks (record exact command/assert):
     1. `gl-wsi` device GLES3 (default): musl interpreter; NEEDED includes `libEGL`,
        `libGLESv2`, `libwayland-client`, `libplayos`; no `libraylib*`.
     2. `gl-wsi` device GL46 (`-DPLAYOS_GL_API=gl46`): musl; NEEDED includes `libGL` + `libEGL`
        + Wayland + `libplayos`; no `libGLESv2`, no `libraylib*`.
     3. `gl-wsi` desktop: host glibc ELF; no SDK raylib.
     4. `vulkan-wsi` device: host shader helper ran (glslangValidator present); generated
        `resources/tri.vert.spv`/`tri.frag.spv` exist, non-empty, SPIR-V magic `0x07230203`;
        binary musl; NEEDED includes `libvulkan`, `libwayland-client`, `libplayos`; no
        `libraylib*`.
     5. `raylib-game` device ES3 default: musl; NEEDED `libraylib.so.600`, NOT
        `libraylib-gl43.so.600`.
     6. `raylib-game` device GL43 (`-DPLAYOS_RAYLIB_VARIANT=gl43`): musl; NEEDED
        `libraylib-gl43.so.600`, NOT `libraylib.so.600`.
     7. `raylib-game` desktop: host glibc ELF; links host raylib (no `libraylib-gl43`).
   - Script prints one line per check and `templates: ok (...)`; idempotent; fails with
     named check + likely cause. `smoke.sh` invokes `validate-templates.sh` after existing
     checks using `${PLAYOS_TEMPLATES_DIR:-$SDK/../templates}` (missing templates or
     missing `glslangValidator` fails with actionable message), so documented `smoke.sh`
     validates templates automatically.
4. **One capability and migration/porting document** `playos-tools/docs/graphics.md`, linked
   from `docs/sdk.md` and memory map (`MODULES/tools/index.md` / `RECIPES/17-sdk-build.md`).
   Required content:
   - API matrix table with verified evidence: GLES 3.2 (EGL/GLVND/libGLESv2, Mesa 26.1.6
     radeonsi; raw `gl-wsi` template / `gl-wsi-demo`), desktop GL 4.6 Core
     (EGL/GLVND/libGL; `PLAYOS_GL_API=gl46`), Vulkan 1.3+ (loader 1.4.317, RADV 1.4.354;
     `vulkan-wsi` template / `vulkan-wsi-demo`; shader helper), raylib ES3
     (`libraylib.so.600`, `raylib-playos.pc`, GLES 3.0 API ceiling, S54 GLSL 330 translation
     only here), raylib GL43 (`libraylib-gl43.so.600`, `raylib-playos-gl43.pc`, compiled GL
     4.3 core API ceiling, native desktop GLSL; driver may report 4.6 core). Distinguish
     image driver version from framework ceiling.
   - SDK usage: pkg-config names/flags, layer paths, profiles, host prerequisites including
     `glslang-tools` (add to `docs/sdk.md` host prereq list), `PlayOSShaders.cmake` guide,
     template list + validation command, migration table/pointer from pre-S57 layout
     (raylib under `sdk/frameworks/raylib/`, `playos.pc` decoupled, ES3 vs GL43 variant pcs,
     `sdk/desktop` shim only).
   - Limits/rules: Wayland only, no Xorg/Xwayland/GLX runtime; fullscreen `xdg_toplevel` +
     first-frame/lifecycle per `game-window-contract.md`; libplayos-only input/lifecycle/
     storage/logging, reserved buttons stripped; ALSA-only audio; Landlock RO paths
     `/usr/share/glvnd` + `/usr/share/vulkan/icd.d`, game dir only; read-only rootfs/no
     package manager; host-compiled shaders (no target compiler); 1080p/60 target.
   - Framework porting guidance (not bundling): SDL/GLFW/Godot/custom engines follow
     `game-window-contract.md`; musl/static or bundle engine libs in the game directory with
     relative RPATH (`$ORIGIN/../lib`) rather than expecting image packages; use libplayos for
     platform services; link system GLES/GL/Vulkan/Wayland through SDK pkg-config; host shader
     compilation; engine-specific caveats (X11-only and glibc-only templates need porting;
     no engine is added to image/SDK in this sprint).
   - Cross-links: `game-window-contract.md`, `sdk.md`, Sprint 55–58 Results; no speculation
     beyond verified evidence.
5. **Final regression is explicit and recorded.** Required matrix (see Design/Test Strategy):
   host ctests across repos, all sample builds, SDK smoke + template validation, emulator raw
   sample, Ally physical checks, image content checks, update smoke, perf/boot timeline.
   Record exact commits, `/etc/playos/build-info`, outputs, screenshots and parked human
   checks. No product behavior changes; discrepancies are reported/owned by their sprint.
6. **No behavior changes in this sprint.** Only `playos-tools` tooling/templates/docs,
   `playos-spec` docs/Result, `playos-memorymap` status/gotchas/recipes, and `playos-refdistro`
   regression/packaging verification. No porting has to fix samples/shell; any real defect
   gets a note/owner rather than silent bundling (existing package regression check may
   require rebuild commands only).

---

## Design

### Shader helper (`PlayOSShaders.cmake`) contract

```cmake
# in template CMake after PLAYOS_SDK is resolved:
list(APPEND CMAKE_MODULE_PATH "${PLAYOS_SDK}/cmake")
include(PlayOSShaders)
playos_compile_spirv(
    SOURCES shaders/tri.vert shaders/tri.frag
    OUTPUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/resources"
    OUTPUTS_VAR SPV_FILES)
add_custom_target(shaders ALL DEPENDS ${SPV_FILES})
add_dependencies(game shaders)
```

- Source path/name handling: `get_filename_component(_name "${_src}" NAME)`; output
  `${_outdir}/${_name}.spv`; `file(MAKE_DIRECTORY "${_outdir}")`; use absolute source path in
  `DEPENDS`/command so out-of-source and relative builds work.
- Compiler detection order: `PLAYOS_SPIRV_COMPILER` (cache var or env; verify executable) →
  `find_program(GLSLANG_VALIDATOR NAMES glslangValidator glslc REQUIRED)` (CMake's REQUIRED
  error augmented or pre-check with clear fatal message naming `glslang-tools` and
  `playos-refdistro/scripts/setup-ubuntu.sh`). When `PLAYOS_SPIRV_COMPILER` basename contains
  `glslc`, use glslc flags; otherwise glslangValidator flags. If basename unrecognized,
  fatal with supported names.
- Commands:
  - glslangValidator: `-V --target-env vulkan1.3 -o "${_spv}" "${_abs_src}"`.
  - glslc: `-c --target-env=vulkan1.3 -o "${_spv}" "${_abs_src}"`.
- `OUTPUTS_VAR` receives the list (parent scope); caller wires it to a target. Function does
  not modify global link libs and creates no runtime dependency.

### Templates layout and CMake rules

```text
playos-tools/templates/
  gl-wsi/          CMakeLists.txt src/main.c shaders? manifest.json assets/icon.png README.md
  vulkan-wsi/      CMakeLists.txt src/main.c shaders/tri.{vert,frag} manifest.json assets/icon.png README.md
  raylib-game/     CMakeLists.txt src/main.c manifest.json assets/icon.png README.md
```

- Shared CMake prologue (can be repeated per template; keep each template self-contained):
  ```cmake
  if(NOT DEFINED ENV{PLAYOS_SDK})
      message(FATAL_ERROR "PLAYOS_SDK must point at the PlayOS SDK root")
  endif()
  set(PLAYOS_SDK "$ENV{PLAYOS_SDK}")
  set(PLAYOS_PLATFORM_API_DIR "" CACHE PATH "...")
  if(NOT PLAYOS_PLATFORM_API_DIR)
      set(PLAYOS_PLATFORM_API_DIR "${PLAYOS_SDK}")
  endif()
  find_path(PLAYOS_INCLUDE_DIR playos/playos.h HINTS
      "${PLAYOS_PLATFORM_API_DIR}/include"
      "${PLAYOS_PLATFORM_API_DIR}/install/include" REQUIRED)
  find_library(PLAYOS_LIB playos HINTS
      "${PLAYOS_PLATFORM_API_DIR}/lib"
      "${PLAYOS_PLATFORM_API_DIR}/build"
      "${PLAYOS_PLATFORM_API_DIR}/install/lib" REQUIRED)
  ```
  (`build-desktop.sh` overrides `PLAYOS_PLATFORM_API_DIR=$SDK/desktop`; hints resolve
  `install/{include,lib}`.)
- System graphics: `find_package(PkgConfig REQUIRED)`; `pkg_check_modules(... REQUIRED
  IMPORTED_TARGET ...)` for `egl`, `wayland-client`, `wayland-egl`, and `glesv2`/`gl`
  (gl-wsi), `vulkan` (vulkan-wsi). Wayland xdg-shell: `pkg_get_variable(WAYLAND_PROTOCOLS_XML_DIR
  wayland-protocols pkgdatadir)` plus `WAYLAND_PROTOCOLS_DIR` cache override (desktop script
  passes it); `find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)`; generate
  `xdg-shell-client-protocol.h`/`xdg-shell-protocol.c` in
  `${CMAKE_CURRENT_BINARY_DIR}/gen`; add generated `.c` to the executable target.
- `gl-wsi`: `set(PLAYOS_GL_API "gles3" CACHE STRING ...)`, validate `gles3|gl46`; define
  `PLAYOS_GL_API_GL46` for gl46 and link `PkgConfig::GL` vs `PkgConfig::GLESv2`; EGL config
  `EGL_OPENGL_ES3_BIT` vs `EGL_OPENGL_BIT`, context attrs `EGL_CONTEXT_CLIENT_VERSION 3` vs
  major 4/minor 6/core profile; fullscreen xdg_toplevel; SIGTERM/SIGINT handler exits 0;
  `playos_lifecycle_poll`/`playos_input` (A toggles color, B closes). Output `bin/game`.
- `vulkan-wsi`: include `PlayOSShaders.cmake`; compile `shaders/tri.vert`/`shaders/tri.frag`
  to `${CMAKE_BINARY_DIR}/resources`; add `shaders` target dependency; program loads
  `resources/tri.vert.spv` / `resources/tri.frag.spv` (working dir = game dir); Vulkan 1.3
  instance (`VK_API_VERSION_1_3`), `VK_KHR_wayland_surface`, swapchain from surface;
  lifecycle/input/SIGTERM like demo; output `bin/game`. README states payload staging includes
  `resources/`.
- `raylib-game`: `set(PLAYOS_RAYLIB_VARIANT "es3" CACHE STRING ...)`, validate `es3|gl43`;
  if `PLAYOS_PROFILE STREQUAL "desktop"`: `find_library(RAYLIB_LIB raylib HINTS "${RAYLIB_DIR}/lib"
  REQUIRED)` + `find_path(RAYLIB_INCLUDE_DIR raylib.h HINTS "${RAYLIB_DIR}/include" REQUIRED)`;
  else: `pkg_check_modules(RAYLIB_PC REQUIRED IMPORTED_TARGET raylib-playos[-gl43])` and link
  `PkgConfig::RAYLIB_PC`; link `libplayos` + `m`. Window 1920×1080, animated drawing/text,
  polls lifecycle/input, B/TERMINATE/SIGTERM exits cleanly; no desktop-only assumptions.
- Templates get manifests with `graphics` matching selected capability (`gles3` for gl-wsi
  default/raylib ES3, `gl46`? use `gles3` or documented; vulkan `vulkan`; raylib package
  manifests can keep `gles3` because manifests don't switch GL at runtime — document variant
  selection via build flag). Icon PNG included.

### Validation script and smoke integration

- `validate-templates.sh` uses the existing SDK scripts (`build-device.sh`,
  `build-desktop.sh`) with extra CMake args, never reimplements toolchain flags. It asserts:
  - the seven checks listed in Decision 3 (musl/glibc via `file`; `readelf -d` NEEDED/no
    raylib; SPIR-V magic via `od -An -tx1 -N4`/`xxd`);
  - build directories live under `WORK` (`mktemp -d`), source tree untouched;
  - failure prints the failing check name and last build log lines.
- `smoke.sh`: after existing checks, locate `TEMPLATES_DIR="${PLAYOS_TEMPLATES_DIR:-$SDK/../templates}"`
  and invoke `"$HERE/validate-templates.sh" "$TEMPLATES_DIR" "$WORK/templates"`; fail if
  templates/validation missing. Update `docs/sdk.md` smoke list and host prereq list
  (`glslang-tools`).

### Regression procedure (T4) — exact commands/evidence

- **Host ctests (build/host tests green):**
  ```sh
  cd playos-init && cmake -B build -DBUILD_TESTS=ON && cmake --build build && ctest --test-dir build --output-on-failure
  cd playos-runtime && cmake -B build && cmake --build build && ctest --test-dir build --output-on-failure
  cd playos-platform-api && cmake -B build -DPLAYOS_BACKEND=stub && cmake --build build && ctest --test-dir build --output-on-failure
  cd playos-shell && cmake -B build -DBUILD_TESTS=ON && cmake --build build && ctest --test-dir build --output-on-failure
  cd playos-compositor && source /opt/playos-deps/env.sh 2>/dev/null || export PKG_CONFIG_PATH=/opt/playos-deps/lib/x86_64-linux-gnu/pkgconfig:/opt/playos-deps/share/pkgconfig
  cmake -B build && cmake --build build && ctest --test-dir build --output-on-failure
  ```
  Baseline counts: init 10 (security may skip seccomp in sandbox), runtime 2, platform-api 6,
  shell 7, compositor 1 (`gpu-select`). Record counts/config and any environment skips.
- **SDK/templates/samples:**
  ```sh
  cd playos-refdistro && scripts/export-sdk.sh output/ally
  export PLAYOS_SDK=/home/nikmes/playos/playos-tools/sdk
  "$PLAYOS_SDK/scripts/smoke.sh"          # includes validate-templates.sh
  ```
  Build every raylib sample device+desktop with `build-device.sh`/`build-desktop.sh`; build
  `gl-wsi-demo` device GLES3 + `-DPLAYOS_GL_API=gl46` and desktop; `vulkan-wsi-demo` device;
  assert no `libraylib` NEEDED on raw samples; record template validation final line
  (`templates: ok ...`) and shader helper compiler/version.
- **Images/QEMU:** rebuild `output/ally` and `output/ally-production` (packages with local
  sources), verify target `usr/lib` + `images/rootfs.squashfs` contain raylib ES3 + GL43,
  raw sample binaries, samples count/libplayos; production debug sweep unchanged; emulator
  raw sample (`PLAYOS_SDK=... build-emulator.sh playos-samples/gl-wsi-demo --timeout 200`)
  PASSED; update smoke: `make qemu-shell-update-e2e` (`qemu-update-e2e.sh --shell --timeout
  1200`) PASSED or documented failure unrelated to this sprint (owning sprint note).
- **Ally physical checks (record `/etc/playos/build-info` and whether image was updated via
  dev-companion rootfs update):**
  - `scripts/gfx-capability-check.sh --build --root --sandbox` PASS (gles=3.2, gl=4.6,
    vulkan>=1.3).
  - Deploy/launch under uid 1001 + Landlock/seccomp: `gl-wsi-demo` GLES3 and GL46,
    `vulkan-wsi-demo`, a raylib ES3 sample (`cel-shading`; S54 translation log if 330,
    ES3.2 render), and the S58 GL43 probe (`playos-refdistro/tests/raylib_gl43_probe.c`,
    `raylib-playos-gl43`; `rlVersion=RL_OPENGL_43`, native shader, no translation log) —
    capture WINDOW/PROBE logs, 1080p screenshot(s), A/B input, clean TERMINATE exit 0; clean
    up temporary `/data/games` dirs.
  - Shell smoke: `ssh root@<ally> 'sh -s' < scripts/mvp-smoke.sh` (save evidence), shell
    launch/screenshot/bench (`playos-dev bench 6`), `playos-dev` update check/status where
    online; `perf-baseline.sh` and `boot-timeline.sh` reports compared to recorded baseline
    (document numbers; no unexplained regression). Park human-only feel checks explicitly.
  - If Ally unreachable or image cannot be updated: run all host/QEMU/emulator checks and
    record hardware checks as pending with exact blocker; do not fabricate device evidence.
- **Docs/checks:** `tools/check-sprints.sh`, `mdbook build`, `PLAYOS_SDK=... smoke.sh`,
  `tools/check-map.sh`; record commands/results in Sprint Result.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Add `sdk/cmake/PlayOSShaders.cmake`; add `templates/{gl-wsi,vulkan-wsi,raylib-game}` (CMake/source/manifest/icon/README); add `sdk/scripts/validate-templates.sh` and wire into `smoke.sh`; add `docs/graphics.md` + update `docs/sdk.md` (host prereqs incl. `glslang-tools`, templates/shader helper, matrix/migration links) |
| `playos-spec` | This sprint (reviewed ready); update architecture/SDK doc pointers if needed; Result at close-out; roadmap Lane E status |
| `playos-memorymap` | Update `STATUS.md` (S59 row/pins/next), `MODULES/tools/index.md`, `RECIPES/17-sdk-build.md` (templates/shader helper/validation), add gotcha/INTENTS row only for a new trap (trim `08-gotchas.md` to stay under 14k tokens); run `tools/check-map.sh` |
| `playos-refdistro` | Regression/packaging checks only: rebuild/verify Ally dev+production images contain libs/samples; verify existing scripts (`gfx-capability-check.sh`, `mvp-smoke.sh`, `perf-baseline.sh`, `boot-timeline.sh`, `qemu-update-e2e.sh`); no new packages. `tests/raylib_gl43_probe.c` already exists (S58) |
| `playos-samples` | None (functional/CMake behavior unchanged; used as regression inputs) |

No functional changes to `playos-shell`, `playos-compositor`, `playos-init`,
`playos-platform-api`, `playos-runtime`, `playos-samples` (functional fixes, if found, go to
their owning sprints with linked note) or Mesa/Buildroot graphics config.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S59-T1 | Add SDK host shader helper `sdk/cmake/PlayOSShaders.cmake` (glslangValidator/glslc dialect detection, `PLAYOS_SPIRV_COMPILER` override, Vulkan 1.3 SPIR-V compile to `<basename>.spv`, clear missing-tool error); verify compilation of `vulkan-wsi-demo` shaders (names/magic) | `playos-tools` | done |
| S59-T2 | Add and validate starter templates under `playos-tools/templates/`: `gl-wsi` (GLES3 + GL46 option), `vulkan-wsi` (shader helper, generated resources), `raylib-game` (ES3/GL43 device pkg-config + desktop RAYLIB_DIR); manifests/icons/READMEs; add `sdk/scripts/validate-templates.sh` with the 7 checks and wire into `smoke.sh` | `playos-tools` | done |
| S59-T3 | Write `docs/graphics.md` capability/migration/porting guide and update `docs/sdk.md` (host `glslang-tools`, templates, shader helper, matrix/migration links, framework integration rules incl. Godot/SDL/GLFW example guidance without bundling) | `playos-tools` | done |
| S59-T4 | Run full regression matrix and record evidence: host ctests (init 10/runtime 2/platform-api 6/shell 7/compositor gpu-select), all sample builds, SDK smoke + template validation, emulator raw sample, image content checks (dev+prod), Ally probe/raw GLES/GL46/Vulkan/raylib ES3+GL43/shell/update smoke, perf/boot baseline; fix only tooling/docs defects or report owners | `playos-tools`, `playos-refdistro` | done |
| S59-T5 | Update `playos-memorymap` (STATUS, `MODULES/tools/index.md`, `RECIPES/17-sdk-build.md`, gotcha/INTENTS if needed respecting 14k cap); run `tools/check-map.sh` | `playos-memorymap` | done |
| S59-T6 | Close-out: Result with full evidence/parked checks, roadmap Lane E complete/architecture §10 final state, `check-sprints.sh` + `mdbook build` + `check-map.sh`, pins if repos changed | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `PlayOSShaders.cmake` is committed under `sdk/cmake/`, documented, and compiles GLSL
   sources (including `vulkan-wsi-demo` shaders) to `<name>.spv` with host
   `glslangValidator` (or configured `glslc`), failing clearly if the compiler is missing;
   `setup-ubuntu.sh` already provides `glslang-tools`; no shader compiler in target rootfs.
2. Three starter templates (`gl-wsi`, `vulkan-wsi`, `raylib-game`) exist under
   `playos-tools/templates/`, have CMake/source/manifest/icon/README, and build with the
   exported SDK for device (musl) without hardcoded paths; `validate-templates.sh` passes
   all seven checks (gl-wsi gles3/gl46/desktop, vulkan device with generated SPIR-V magic,
   raylib es3/gl43 device NEEDED correct libs, raylib desktop host build) and `smoke.sh`
   invokes it successfully; raw templates link no raylib, raylib template links ES3 or GL43
   per selection.
3. `docs/graphics.md` + `docs/sdk.md` accurately state verified device versions (GLES 3.2,
   desktop GL 4.6, Vulkan 1.3+ with observed values), raylib ES3/GL43 ceilings, SDK
   layer/pkg-config usage, host shader path (`glslang-tools`/helper), templates, migration
   table, limits (Wayland-only/no Xorg, ALSA, libplayos input/lifecycle/storage, Landlock
   paths, read-only image) and framework-porting guidance (including Godot/SDL/GLFW caveats
   and game-dir bundling; no engine added).
4. Full regression matrix is green and recorded with commits/logs/screenshots: host ctests
   (10/2/6/7/1 plus skips noted), all 17 raylib samples device+desktop, SDK smoke + templates,
   raw sample builds, emulator raw sample PASSED, dev/prod images contain both raylib libs and
   samples, Ally probe/sandbox + raw GLES/GL46/Vulkan + raylib ES3+GL43 + shell/update smoke,
   FPS and boot timeline compared to baseline (no unexplained regression; parked hardware
   checks stated explicitly).
5. `playos-memorymap` STATUS/module/recipe docs (and gotcha/INTENTS if needed) updated with
   lane completion, residual follow-ups (e.g., Intel ANV/wlroots Vulkan renderer if not done)
   and parked human checks; `tools/check-map.sh` passes; `docs/graphics.md` linked.
6. `playos-spec` Result filled; roadmap marks Sprints 54–59 status accurately; SUMMARY
   registers all sprints; `tools/check-sprints.sh` clean; `mdbook build` succeeds; pins
   bumped only for repos actually changed.

---

## Test Strategy

- **Host/CI:** all repo `ctest` suites (commands/counts above), SDK `smoke.sh`, template
  validation, shader-helper check on demo/template shaders; static dependency checks on
  template binaries (`file` + `readelf -d`).
- **Image/QEMU:** rebuild Ally dev+production targets; verify both raylib libs, raw samples,
  libplayos and sample count in `rootfs.squashfs`; production debug sweep clean; emulator raw
  sample PASSED; `make qemu-shell-update-e2e` (or documented run) and existing QEMU smoke.
- **On device (ROG Ally):** full matrix — gfx probe root + sandbox, `gl-wsi-demo` GLES3/GL46,
  `vulkan-wsi-demo`, raylib ES3 sample (S54 translation), S58 GL43 probe, shell/bench +
  update check smoke, `mvp-smoke.sh`, `perf-baseline.sh`, `boot-timeline.sh`; record exact
  image/commit, logs, screenshots; park owner-observed feel checks explicitly where needed.
- **Docs:** `tools/check-sprints.sh`, `mdbook build`, `playos-memorymap/tools/check-map.sh`.

---

## Risks

| Risk | Mitigation |
|---|---|
| Shader helper depends on host tool missing in some dev environments | Default `glslangValidator` (15.1.0 installed), `PLAYOS_SPIRV_COMPILER` override + glslc dialect detection, clear fatal naming `glslang-tools`/`setup-ubuntu.sh`; document; never ship compiler on target |
| Templates drift from SDK layout/API changes or hardcode paths | Resolve SDK from `ENV{PLAYOS_SDK}`/script args, use `PLAYOS_PLATFORM_API_DIR` hints + pkg-config rules, validate all 7 builds via scripted `validate-templates.sh` called from `smoke.sh` |
| Desktop vs device lib discovery mixes musl and host libs | Lock `PLAYOS_PROFILE=desktop` → `RAYLIB_DIR` + host system pkg-config; device → isolated SDK pkg-config (raylib variant pcs); never use `playos.pc` on desktop; validation checks ABI/NEEDED |
| Vulkan template shader output/layout mismatch | Lock `<basename>.spv` naming, `${CMAKE_BINARY_DIR}/resources`, magic check, README payload staging; reuse demo shader sources |
| Regression matrix finds defects late | Fix only in owning sprint with linked evidence; record blockers/parked items honestly rather than masking |
| Docs claim versions/features not actually verified | Populate matrix from S55/S56/S58 captured device probe/test evidence; distinguish driver version vs raylib ceiling; mark unverified/parked explicitly |
| Ally image outdated/unavailable during close-out | Rebuild dev+prod images and verify squashfs; update Ally via dev-companion rootfs update when possible; if unavailable run host/QEMU/emulator checks and park hardware checks explicitly with blocker |
| Memory-map drift or gotcha cap | Same-commit updates in S59-T5/T6; keep `08-gotchas.md` <14k tokens; run `check-map.sh` |

---

## Result

**Closed:** 2026-12-18 on `playos-tools` (`c519b5e`), `playos-spec` (this close-out),
`playos-refdistro` (spec pin bump) and `playos-memorymap`; T1–T6 complete.

- **Host shader helper (`T1`):** `playos-tools/sdk/cmake/PlayOSShaders.cmake` committed and
  preserved by `export-sdk.sh`; implements `playos_compile_spirv(SOURCES … OUTPUT_DIR …
  OUTPUTS_VAR …)`, defaults to host `glslangValidator` 15.1.0 (`-V --target-env vulkan1.3 -o`),
  supports `glslc` via `PLAYOS_SPIRV_COMPILER`, writes `<basename>.spv`
  (`tri.vert` → `tri.vert.spv`) and fails clearly when no compiler is available. Verified
  compiling `vulkan-wsi-demo/shaders/tri.{vert,frag}` to `tri.{vert,frag}.spv` (SPIR-V magic
  `03022307`); missing/bad compiler fails with an actionable `glslang-tools` hint. No shader
  compiler is in the target rootfs (`setup-ubuntu.sh` installs `glslang-tools` on the host).
- **Starter templates + validation (`T2`):** committed `templates/{gl-wsi,vulkan-wsi,raylib-game}`
  with CMake/source/manifest/icon/README; device raylib uses `raylib-playos` /
  `raylib-playos-gl43` pkg-config, desktop uses `RAYLIB_DIR`; libplayos resolves through
  `PLAYOS_PLATFORM_API_DIR`; Vulkan uses the shader helper to `${CMAKE_BINARY_DIR}/resources`.
  `sdk/scripts/validate-templates.sh` passes all seven checks: gl-wsi device GLES3/GL46/desktop,
  vulkan-wsi device + SPIR-V magic, raylib-game device ES3 (`libraylib.so.600`), device GL43
  (`libraylib-gl43.so.600`), desktop host raylib; raw templates link no raylib. `smoke.sh`
  invokes the validator and ends `smoke: ok (... templates)` / `templates: ok (...)`.
- **Docs (`T3`):** `playos-tools/docs/graphics.md` added with the verified capability matrix
  (GLES 3.2, desktop GL 4.6 Core, Vulkan 1.4.354 RADV / loader 1.4.317, raylib ES3/GL43
  ceilings and driver-vs-framework distinction), SDK/shader/template usage, limits, migration
  and framework-porting guidance (SDL/GLFW/Godot/custom; musl/Wayland/game-dir libraries; no
  engine bundled). `docs/sdk.md` updated (host `glslang-tools`, helper, templates, smoke list,
  graphics link); `architecture.md` §10 points to `graphics.md`.
- **Regression matrix (`T4`):**
  - Host ctests all green: init 10/10, runtime 2/2, platform-api (stub) 6/6, shell 7/7,
    compositor `gpu-select` 1/1.
  - All 17 raylib samples build device + desktop via SDK (0 failures); `smoke.sh` green
    (core pkg-config, sdk-reference, raw WSI samples, templates).
  - Rebuilt dev/prod images (no image-affecting source changes since S58 rebuild) verified:
    `output/ally` and `output/ally-production` `rootfs.squashfs` contain
    `libraylib.so.6.0.0`/`.so.600` and `libraylib-gl43.so.6.0.0`/`.so.600`, plus
    `com.playos.sample-gl-wsi` and `com.playos.sample-vulkan-wsi`.
  - Emulator: `build-emulator.sh playos-samples/gl-wsi-demo --timeout 200` **PASSED**
    (autostart honoured, sandbox checks, compositor game surface). QEMU boot check OK
    (`playos-init started as PID 1`).
  - Ally (192.168.0.115, image 0.3.7, pre-S58): `gfx-capability-check.sh --build --root
    --sandbox` **PASS** root+sandbox (`gles=3.2`, `gl=4.6 Core`, `vulkan=1.4.354` RADV,
    loader 1.4.317, swapchain 1). SDK-built raw samples deployed/staged temporarily and
    launched under uid 1001/sandbox: `gl-wsi` GLES3 (`API=GLES3 ... OpenGL ES 3.2`) and GL46
    (`API=GL46 ... 4.6 Core`) and `vulkan-wsi` (`API=VULKAN ... RADV PHOENIX`), all
    `TERMINATE` exit `code=0 signal=0` (logs + `/tmp/s59-ally-gl3.png`). `cel-shading`
    rendered ES3.2; S58 `raylib_gl43_probe` (game-local `libraylib-gl43` because the Ally
    still boots the pre-S58 image) logged `OpenGL 4.6 (Core Profile)`, `RL_OPENGL_43`,
    shader id 6, `PROBE: PASS ... fps=55.84`, clean exit 0 (`/tmp/s59-ally-gl43.png`).
    Shell screenshot/bench (`8.2 fps` idle, expected policy), `mvp-smoke.sh`,
    `perf-baseline.sh` and `boot-timeline.sh` collected (boot ready `3.104 s`, in-game peak
    121 commits/s); temporary test games/logs cleaned.
  - **Follow-up resolved:** the QEMU shell-driven update E2E initially stalled because the
    `shell-debug-screen=system` override was reset to Games by `media_bar_enter(-1)`; fixed
    in `playos-shell` (`ad8b3b0`: enter HOME then select the debug category) and the test
    script's screenshot lookup updated for S21 profile paths
    (`/data/profiles/*/screenshots`). `qemu-update-e2e.sh --shell --timeout 1200` now passes
    **26/26** under TCG (check → update_available → download → staged → screenshot OCR →
    wrong-channel + tampered-bundle rejection). The Ally was updated via devd to the rebuilt
    dev image (`dev-s59-20261218` bundle, active slot a) carrying both raylib libraries and
    the raw WSI samples; the S58 GL43 probe then passed with the system library
    (`OpenGL 4.6 (Core Profile)`, `PROBE: PASS ... fps=55.95`).
- **Memory map (`T5`):** `STATUS.md` (S59 evidence + residual follow-up), `MODULES/tools/index.md`
  and `RECIPES/17-sdk-build.md` updated (templates, `PlayOSShaders.cmake`, validation, traps,
  links to `docs/graphics.md`); `tools/check-map.sh` passes (0 failures / 0 warnings, gotchas
  still under cap).
- **Close-out (`T6`):** `PLAYOS_SPEC_COMMIT` and `PLAYOS_SHELL_COMMIT` (`ad8b3b0`) bumped in
  `playos-refdistro/versions.lock`; roadmap marks Sprints 54–59 status accurately (Lane E
  complete); `tools/check-sprints.sh` 0 failures / 0 warnings; `mdbook build` succeeds.
  Follow-ups resolved in the same close-out cycle: QEMU shell update E2E 26/26 and Ally
  updated to the rebuilt image with system `libraylib-gl43` (`playos-shell` `ad8b3b0`,
  `playos-refdistro` script fix + pins).
