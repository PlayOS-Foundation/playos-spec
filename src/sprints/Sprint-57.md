# Sprint 57 — Renderer-Agnostic SDK Core (Platform + Graphics Stacks, Raylib Optional)

**Goal:** Restructure the PlayOS SDK so its core is the platform contract — musl toolchain,
`libplayos`, and the system graphics headers/libs/pkg-config (Wayland, EGL, GLES, desktop GL,
Vulkan, ALSA) — while raylib becomes an optional framework under `sdk/frameworks/raylib/`,
with build scripts, pkg-config, smoke tests and docs proving both a non-raylib SDK build and
all existing raylib samples.

**Primary outcome:** A fresh `export-sdk.sh` run produces an SDK where `pkg-config playos` has
no raylib dependency, the Sprint 56 GL/Vulkan clients build for device (musl) using only the
SDK without linking raylib, and all 15+ existing raylib samples + `sdk-reference` still build
via the same SDK scripts.

**Status:** ✅ Done (2026-12-17) — layered SDK core implemented, exported and verified on host, QEMU emulator and the ROG Ally.

**Sequencing:** Implements decision 3 of [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md);
depends on [Sprint 55](Sprint-55.md) (system graphics stack in staging) and consumes the
[Sprint 56](Sprint-56.md) reference clients as build/device proof. Sprint 58 adds the raylib
GL43 framework variant on top of this layout. Touches `playos-tools` (SDK export, pkg-config,
CMake, scripts, docs), `playos-refdistro` (export/SDK staging scripts, host package setup)
and `playos-spec` (`sdk-desktop-shim.md`/architecture notes); may touch sample CMake discovery
only where the framework path moved.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-tools playos-refdistro playos-samples playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md),
`playos-refdistro/scripts/export-sdk.sh`,
`playos-refdistro/scripts/export-sdk-headers.sh`,
`playos-refdistro/scripts/setup-ubuntu.sh`,
`playos-tools/docs/sdk.md`,
`playos-tools/sdk/pkgconfig/{playos.pc,raylib-playos.pc}`,
`playos-tools/sdk/cmake/playos-toolchain.cmake`,
`playos-tools/sdk/scripts/{build-device.sh,build-desktop.sh,build-emulator.sh,smoke.sh}`,
`playos-tools/.gitignore`,
`playos-spec/src/sdk-desktop-shim.md`,
`playos-samples/gl-wsi-demo/CMakeLists.txt`, `playos-samples/vulkan-wsi-demo/CMakeLists.txt`,
and the [Sprint 56](Sprint-56.md) samples.

### State of the world (verified 2026-12-17 — treat as authoritative)

- `export-sdk.sh` wipes and repopulates `sdk/toolchain`, `sdk/lib`, `sdk/include`,
  `sdk/desktop`. It copies `playos/*.h`, `raylib.h`/`raymath.h`/`rlgl.h`, `libplayos.so/.a`,
  `libraylib.so/.a`, the cross toolchain, and builds a host desktop profile (host raylib from
  the vendored source into `sdk/desktop/raylib/{lib,include}` + host `libplayos` stub into
  `sdk/desktop/install/{lib,include}`). Generated SDK dirs are gitignored; committed
  scaffolding is `sdk/cmake/`, `sdk/pkgconfig/`, `sdk/scripts/`, `docs/sdk.md`.
  `playos-tools/.gitignore` currently ignores `sdk/toolchain/ sdk/lib/ sdk/include/
  sdk/desktop/ sdk/*.tar.gz` only.
- **Known existing defect:** both committed pkg-config files use
  `prefix=${pcfiledir}/../..`. Since they live in `playos-tools/sdk/pkgconfig/`, `../..`
  resolves to `playos-tools/`, not `sdk/` — `pkg-config --cflags playos` returns
  `-I.../playos-tools/include`. The correct value is `prefix=${pcfiledir}/..`. Do not copy the
  broken two-level pattern into any new `.pc` file.
- `sdk/pkgconfig/playos.pc` declares `Requires.private: raylib-playos`; `raylib-playos.pc`
  declares `-lraylib -lm`. Both are committed core scaffolding today.
- `sdk/cmake/playos-toolchain.cmake` sets the musl compiler, roots find paths at
  `toolchain/x86_64-buildroot-linux-musl/sysroot`, appends the SDK prefix to
  `CMAKE_PREFIX_PATH`, and adds `link_directories("${PLAYOS_SDK}/lib")`.
- `build-device.sh` configures with the toolchain and builds `game`; it currently sets no
  pkg-config environment and passes no framework/XML variables. `build-desktop.sh` requires
  BOTH `$SDK/desktop/install/lib/libplayos.so` AND `$SDK/desktop/raylib/lib/libraylib.so` and
  passes `-DPLAYOS_PLATFORM_API_DIR`/`-DRAYLIB_DIR`/rpath. `smoke.sh` builds
  `playos-samples/sdk-reference` device+desktop and checks interpreters only.
- Sprint 55 verified staging contents under
  `output/ally/host/x86_64-buildroot-linux-musl/sysroot/usr`:
  - headers: `EGL/ GLES2/ GLES3/ KHR/ GL/ alsa/ vulkan/`, `wayland-client*.h`,
    `wayland-egl*.h`, `wayland-util.h`, `wayland-version.h`;
  - libs: glvnd `libEGL.so*` + `libEGL_mesa.so*`, `libGLESv1_CM.so*`, `libGLESv2.so*`,
    `libGL.so*` + `libGLX.so*`/`libGLX_mesa.so*`, `libOpenGL.so*`, `libGLdispatch.so*`,
    `libvulkan.so.1.4.317`, `libwayland-client.so.0.24.0`, `libwayland-egl.so.1.24.0`,
    `libwayland-cursor.so.0.24.0`, `libasound.so.2.0.0`, `libffi.so.8`, `libdrm.so.2`,
    `libdrm_amdgpu/radeon`, `libvulkan_radeon.so` (ICD, runtime-owned);
  - pkg-config files in `usr/lib/pkgconfig/`: `egl.pc` (26.1.6, `Requires.private: libdrm`),
    `glesv2.pc` (26.1.6), `gl.pc` (1.2), `vulkan.pc` (1.4.317), `wayland-client.pc` (1.24.0,
    `Requires.private: libffi`), `wayland-egl.pc` (`Requires: wayland-client`), `alsa.pc`
    (1.2.16.1); plus `wayland-scanner.pc` whose `wayland_scanner=` is an absolute
    Buildroot host path (do NOT export it);
  - `usr/share/pkgconfig/wayland-protocols.pc` (1.48, `pkgdatadir=${pc_sysrootdir}${datarootdir}/wayland-protocols`)
    and `usr/share/wayland-protocols/` (1.2 MB XML, `stable/xdg-shell/xdg-shell.xml` present).
- Sprint 56 samples (`gl-wsi-demo`, `vulkan-wsi-demo`) already do:
  `find_package(PkgConfig QUIET)` + `pkg_get_variable(WAYLAND_PROTOCOLS_DIR wayland-protocols
  pkgdatadir)`, `find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)`, generate
  `xdg-shell-client-protocol.h`/`xdg-shell-protocol.c` with `wayland-scanner`, and link
  `EGL`/`GLESv2` or `GL`/`vulkan` + `wayland-client`/`wayland-egl` + `playos`. They also
  accept `-DPLAYOS_PLATFORM_API_DIR`, `-DWAYLAND_PROTOCOLS_DIR`, and `PLAYOS_GL_API=gles3|gl46`.
  No sample CMake rewrite is needed if the SDK layout and script env below are implemented.
- Host on this machine: `/usr/bin/wayland-scanner` from `libwayland-bin` 1.22;
  `libwayland-dev` and `wayland-protocols` 1.45 installed; `scripts/setup-ubuntu.sh` does NOT
  currently list `libwayland-bin`, `libwayland-dev`, `wayland-protocols`, `libgl-dev`,
  `libdecor-0-dev`, or `libxkbcommon-dev` explicitly.

### Gotchas that will cost hours

- **The SDK tree is wiped on every export.** Anything generated/copied must be regenerated by
  `export-sdk.sh`; committed scaffolding (`cmake/`, `pkgconfig/playos.pc`, `scripts/`, `docs/`)
  must not be deleted by `rm -rf`. Do not hand-edit generated `sdk/include`/`sdk/lib`/
  `sdk/toolchain`/`sdk/desktop`/`sdk/frameworks`/`sdk/share` or generated graphics `.pc` files.
- **`prefix=${pcfiledir}/../..` is wrong for files inside `sdk/pkgconfig/`.** It must be
  `prefix=${pcfiledir}/..`; framework pcs inside `sdk/frameworks/<name>/pkgconfig/` also use
  `prefix=${pcfiledir}/..` (their `lib`/`include` are siblings under the framework root).
  Validate with `PKG_CONFIG_LIBDIR=$SDK/pkgconfig pkg-config --variable=prefix egl` resolving
  to the SDK root — not `playos-tools/`.
- **Isolate pkg-config from the host for device builds.** Set `PKG_CONFIG_LIBDIR` and
  `PKG_CONFIG_PATH` (framework pcs) and unset `PKG_CONFIG_SYSROOT_DIR`; otherwise a host
  `wayland-protocols.pc` or host `egl.pc` leaks host `/usr` paths into the musl build.
- **Never expose musl SDK libs to desktop link commands.** `sdk/lib` holds musl ELFs. The
  desktop profile links only the host `sdk/desktop/install/lib/libplayos.so` shim, the
  host-built `sdk/frameworks/raylib/desktop/lib/libraylib.so`, and host system
  GL/EGL/Vulkan/Wayland dev packages. Do not point desktop builds at `$SDK/pkgconfig` for
  graphics libs or add `$SDK/lib` to the desktop search path.
- **Do not export `wayland-scanner.pc`.** It embeds an absolute Buildroot host path. The
  supported mechanism is host `wayland-scanner` on `PATH` + exported XML under
  `sdk/share/wayland-protocols` + generated `wayland-protocols.pc` whose `pkgdatadir` is
  `${prefix}/share/wayland-protocols` with no `${pc_sysrootdir}`.
- **`Requires.private` breaks isolated pkg-config.** `egl.pc` requires `libdrm`, and
  `wayland-client.pc` requires `libffi`; neither is exported as a `.pc` package. Strip
  `Requires.private:` lines when generating core graphics pcs (keep `Requires:` —
  `wayland-egl.pc` requires `wayland-client`). The SDK does not promise static linking.
- **Link inputs vs runtime libs.** Copy development symlinks/targets and the link-time NEEDED
  closure for `libEGL`, `libGLdispatch`, `libGLX`, `libOpenGL`, `libGLESv1_CM`, `libGLESv2`,
  `libGL`, `libvulkan`, `libwayland-client`, `libwayland-egl`, `libwayland-cursor`, `libasound`,
  `libffi`, `libdrm` into `sdk/lib`; runtime vendor/ICD modules (`libvulkan_radeon.so`,
  `libEGL_mesa.so`, `libGLX_mesa.so`) stay image-owned and need not be exported. Verify the
  final binaries' NEEDED names match image SONAMEs.
- **Raylib discovery is `RAYLIB_DIR` + headers/libs under one root.** Existing raylib samples
  and `sdk-reference` look in `RAYLIB_DIR/include` and `RAYLIB_DIR/lib`. After the move pass
  `-DRAYLIB_DIR="$SDK/frameworks/raylib"` for device/emulator builds and
  `-DRAYLIB_DIR="$SDK/frameworks/raylib/desktop"` for desktop builds when the framework exists.
- **Breaking layout affects every sample's discovery.** Keep `playos-samples.mk` (image build,
  direct `$TARGET_CC -lraylib`) working; the image still installs `/usr/lib/libraylib.so.600`.
  In-repo source builds remain unchanged because `build-device.sh`/`build-desktop.sh` supply
  the framework path.
- **Do not break sdk-reference/smoke.** `smoke.sh` is the documented post-export check; extend
  it (don't replace) so the raylib path and the new non-raylib path are both checked.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 57 — Renderer-Agnostic SDK Core (Platform + Graphics Stacks,
Raylib Optional).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-57.md — the complete,
agent-ready spec. Also read ADR-0020, playos-refdistro/scripts/export-sdk.sh,
playos-refdistro/scripts/export-sdk-headers.sh, playos-refdistro/scripts/setup-ubuntu.sh,
playos-tools/docs/sdk.md, playos-tools/sdk/pkgconfig/*, sdk/cmake/playos-toolchain.cmake,
sdk/scripts/*, playos-spec/src/sdk-desktop-shim.md, and the Sprint 56 samples.

WORK ISOLATED: implement in playos-tools, playos-refdistro (export scripts, setup-ubuntu.sh)
and playos-spec; touch playos-samples CMake only if framework discovery requires it. Keep
libplayos ABI/version unchanged. Close-out task S57-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: export-sdk.sh emits a Platform Core SDK (musl toolchain, libplayos, Wayland/EGL/
GLES/GL/Vulkan/ALSA headers+link inputs+pkg-config, wayland-protocols XML, CMake/scripts) with
raylib moved to sdk/frameworks/raylib/; playos.pc has no raylib requirement and a corrected
prefix; Sprint 56 GLES/GL46/Vulkan samples build for device using only the SDK and do NOT link
libraylib; all existing raylib samples and sdk-reference still build device+desktop; smoke.sh
verifies both paths; docs/sdk.md updated.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools
log --oneline -3; inspect export-sdk.sh and a sample CMakeLists. Commit per repo/task. Run
export-sdk.sh from the Ally output, smoke.sh, device+desktop builds of both sample classes,
and record readelf/pkg-config evidence before finishing.
```

---

## Decisions locked

1. **Layered SDK layout (exact):**
   ```text
   sdk/
     toolchain/                       generated  cross musl toolchain
     include/playos/                  core       libplayos public headers
     include/{EGL,GLES2,GLES3,KHR,GL,alsa,vulkan}/  core  system graphics/audio headers
     include/wayland-{client,egl}*.h, wayland-util.h, wayland-version.h  core
     lib/                             generated  libplayos + graphics/audio link closure
     pkgconfig/
       playos.pc                      committed  platform-only, prefix=${pcfiledir}/..
       egl.pc glesv2.pc gl.pc vulkan.pc wayland-client.pc wayland-egl.pc
       alsa.pc wayland-protocols.pc   generated  normalized from sysroot pcs
     share/wayland-protocols/         generated  copied XML tree (xdg-shell included)
     cmake/                           committed  playos-toolchain.cmake + helpers
     scripts/                         committed  build-device/desktop/emulator/smoke
     desktop/install/{include,lib}/   generated  host libplayos shim ONLY (no raylib)
     frameworks/raylib/
       include/ lib/                  generated  device raylib 6.0 ES3 framework
       pkgconfig/raylib-playos.pc     generated  framework-local pc
       desktop/{include,lib}/         generated  host-built raylib for desktop profile
   ```
   The committed `sdk/pkgconfig/raylib-playos.pc` is removed from core; `sdk/desktop/raylib`
   is removed (host raylib lives under `frameworks/raylib/desktop`). `sdk/frameworks/` and
   `sdk/share/` plus the generated graphics `.pc` filenames are added to `.gitignore`.
2. **Raylib is an optional framework.** Its headers/libs/pkg-config are exported only to
   `sdk/frameworks/raylib/`, and no core pkg-config file requires it. Default raylib remains
   ES3 `libraylib.so.600` (Sprint 58 adds the GL43 variant). A project that does not use raylib
   must not need `raylib.h`, `-lraylib` or `raylib-playos.pc`.
3. **System graphics stack is core.** Ship the development headers/link inputs and pkg-config
   for EGL, GLESv2/GLESv3, desktop GL/GLVND, Vulkan, Wayland client/EGL, and ALSA. The target
   runtime libraries stay image-owned; SDK link inputs come from the Buildroot staging sysroot.
4. **`playos.pc` is platform-only and fixes its path.** Remove
   `Requires.private: raylib-playos`; change `prefix=${pcfiledir}/../..` to
   `prefix=${pcfiledir}/..`; keep `Libs: -L${libdir} -lplayos`, `Cflags: -I${includedir}`,
   version 0.3.0 / API v1 unchanged.
5. **Profiles unchanged in name:** `device` (musl), `desktop` (host), `emulator` (device
   build in QEMU). Graphics API/framework is chosen per project; build scripts locate
   `frameworks/*` when present and never force raylib on a project.
6. **Compatibility:** all in-repo samples, `sdk-reference`, `playos-samples.mk` image package
   and existing developer scripts keep working after updating scripts/docs; external SDK
   consumers receive a documented path migration (`sdk/frameworks/raylib/`, host raylib under
   `frameworks/raylib/desktop`). No new SDK profile, no ABI change.
7. **xdg-shell mechanism is locked to host `wayland-scanner` + exported XML.** No pregenerated
   C/H bindings are stored in the SDK. `export-sdk.sh` copies
   `$SYSROOT/usr/share/wayland-protocols` to `sdk/share/wayland-protocols` and generates
   `sdk/pkgconfig/wayland-protocols.pc` from the sysroot's `share/pkgconfig/wayland-protocols.pc`
   with `prefix=${pcfiledir}/..`, `pkgdatadir=${prefix}/share/wayland-protocols`, and no
   `${pc_sysrootdir}`. `libwayland-bin` (provides `wayland-scanner`) and `wayland-protocols`
   are required host prerequisites; add `libwayland-dev libwayland-bin wayland-protocols`
   (plus `libgl-dev libdecor-0-dev libxkbcommon-dev`) to `setup-ubuntu.sh` and docs.
8. **Generated core pkg-config policy.** Generate `egl.pc`, `glesv2.pc`, `gl.pc`, `vulkan.pc`,
   `wayland-client.pc`, `wayland-egl.pc`, `alsa.pc`, `wayland-protocols.pc` from sysroot
   `usr/lib/pkgconfig/*.pc` and `usr/share/pkgconfig/wayland-protocols.pc`; fail the export if
   any source `.pc` is missing. Rewrite `prefix=/usr` (and `exec_prefix=/usr`) to
   `${pcfiledir}/..` / `${prefix}`, ensure `includedir=${prefix}/include`,
   `libdir=${prefix}/lib`, strip `Requires.private:` lines, preserve `Requires:` lines, and
   strip `${pc_sysrootdir}`. Do not export `wayland-scanner.pc`. No exported `.pc` may contain
   `/usr`, the Buildroot `output/` path, or any absolute host path.
9. **Build script environment contract.**
   - `build-device.sh` / `build-emulator.sh`: export
     `PKG_CONFIG_LIBDIR="$SDK/pkgconfig"`, `PKG_CONFIG_PATH` = colon-joined
     `"$SDK"/frameworks/*/pkgconfig` dirs that exist, and unset `PKG_CONFIG_SYSROOT_DIR`; pass
     `-DWAYLAND_PROTOCOLS_DIR="$SDK/share/wayland-protocols"` when that dir exists; pass
     `-DRAYLIB_DIR="$SDK/frameworks/raylib"` when the framework exists (harmless for
     non-raylib projects because it is only a cache hint). Both scripts keep working without a
     framework present.
   - `build-desktop.sh`: require only `$SDK/desktop/install/lib/libplayos.so`; if
     `$SDK/frameworks/raylib/desktop/lib/libraylib.so` exists, pass
     `-DRAYLIB_DIR="$SDK/frameworks/raylib/desktop"` and include its lib dir in RPATH;
     otherwise omit raylib arguments. Always use host pkg-config/graphics libs (never
     `$SDK/pkgconfig` or `$SDK/lib`); pass
     `-DWAYLAND_PROTOCOLS_DIR="$SDK/share/wayland-protocols"` when present so xdg-shell XML
     comes from the SDK while `wayland-scanner` remains host-provided.
   - `smoke.sh`: keep the `sdk-reference` device+desktop builds and add (a) isolated pkg-config
     assertions, (b) device builds of both Sprint 56 raw samples (`gl-wsi-demo` default gles3,
     `vulkan-wsi-demo`) with musl interpreter + no `libraylib` NEEDED, and (c) a desktop build
     of `gl-wsi-demo` using host graphics libraries without any SDK raylib. Raw sample location:
     `PLAYOS_SAMPLES_DIR` or `$(cd "$SDK/../.." && pwd)/playos-samples`.
10. **`export-sdk.sh` idempotence and preservation.** At start remove only generated dirs
    `toolchain lib include desktop frameworks share` and the generated core pc filenames from
    `sdk/pkgconfig/` (never `playos.pc`, never `cmake/`, `scripts/`, `docs/`). Re-running the
    export with the same output yields the same inventory and leaves `git status --porcelain`
    clean apart from ignored artifacts. Hard-fail on missing required core headers/libs/pcs
    (EGL, GLESv2, GLESv3, KHR, GL, vulkan, alsa, wayland-client, wayland-egl, wayland-util,
    wayland-version; `libEGL.so`, `libGLESv2.so`, `libGL.so`, `libvulkan.so`,
    `libwayland-client.so`, `libwayland-egl.so`, `libasound.so`, `libplayos.so`); raylib
    export warns and omits the framework if raylib artifacts are absent (acceptance runs
    require them present in the Ally output).
11. **`export-sdk-headers.sh` layout.** Mirror the layered names in the headers-only tarball:
    `playos/include/playos/*.h` for core and
    `playos/frameworks/raylib/include/{raylib.h,raymath.h,rlgl.h}` when raylib source exists;
    update its README to remove the stale "later milestone (Sprint 15)" sentence and describe
    core vs framework.

---

## Design

### Export flow (`export-sdk.sh`)

1. Validate `$OUT` and `$SYSROOT/usr/include/playos` as today.
2. Wipe only generated dirs (`toolchain`, `lib`, `include`, `desktop`, `frameworks`, `share`)
   and the listed generated graphics pcs in `sdk/pkgconfig/` (Decisions 1, 8, 10).
3. Core headers: copy `playos/*.h` to `include/playos/`; copy `EGL/ GLES2/ GLES3/ KHR/ GL/
   alsa/ vulkan/` directories and `wayland-client*.h`/`wayland-egl*.h`/`wayland-util.h`/
   `wayland-version.h` from `$SYSROOT/usr/include` preserving layout; hard-fail on missing
   required sets.
4. Core link inputs: copy the development `.so` symlinks + versioned targets and link-time
   closure from `$SYSROOT/usr/lib` (see Gotchas) into `lib/`; copy `libplayos.so*`/`.a`
   (staging preferred, target fallback); do not overwrite scaffolding.
5. Wayland protocols: copy `$SYSROOT/usr/share/wayland-protocols` to
   `share/wayland-protocols` (verify `stable/xdg-shell/xdg-shell.xml` exists).
6. Generate core pcs from sysroot pcs per Decision 8; validate each with isolated pkg-config.
7. Device raylib framework: copy `raylib.h`/`raymath.h`/`rlgl.h` and `libraylib.so*`/`.a` to
   `frameworks/raylib/{include,lib}`; write
   `frameworks/raylib/pkgconfig/raylib-playos.pc` (`prefix=${pcfiledir}/..`, `-lraylib -lm`,
   version 6.0.0). No raylib header or lib may remain in core `include/`/`lib/`.
8. Desktop profile: build host `libplayos` stub into `desktop/install/{include,lib}`; build
   host raylib from `playos-shell/external/raylib` with
   `-DGLFW_BUILD_WAYLAND=ON -DGLFW_BUILD_X11=ON` into
   `frameworks/raylib/desktop/{include,lib}`; keep the Wayland-symbol warning pointing at the
   new library path and the install hint
   (`apt install libdecor-0-dev libxkbcommon-dev wayland-protocols`).
9. Print an inventory separated into core artifacts and frameworks, and fail if a required
   core file is missing.

### Build scripts

- `build-device.sh` / `build-emulator.sh`: unchanged CLI; apply env/cache-var contract from
  Decision 9 before cmake configure. `build-emulator.sh` stages and launches the device binary
  as today.
- `build-desktop.sh`: unchanged CLI; apply Decision 9 desktop contract; keep `file` ABI
  reporting with a clearer error when the desktop shim is missing.
- `smoke.sh`: unchanged first two positional args; perform the checks in Decision 9 and print
  each check (`pkg-config`, `sdk-reference device`, `sdk-reference desktop`, `gl-wsi-demo
  device`, `vulkan-wsi-demo device`, `gl-wsi-demo desktop`). Failures name the check and the
  likely cause (missing host dev package / missing framework / leaked raylib dependency).

### Docs

Update `playos-tools/docs/sdk.md` for the layered layout tree, API/framework matrix,
pkg-config recipes (isolated `PKG_CONFIG_LIBDIR`/`PKG_CONFIG_PATH` invocation for `playos`,
`egl`, `glesv2`, `gl`, `vulkan`, `wayland-client`, `wayland-egl`, `alsa`,
`wayland-protocols`, framework `raylib-playos`), profile behavior (device musl libs vs desktop
host libs + shim), host prerequisites including `wayland-scanner`/`libwayland-bin`,
`wayland-protocols`, `libwayland-dev`, `libgl-dev`, Mesa EGL/GLES dev, Vulkan dev, ALSA dev,
migration notes (`sdk/include/raylib.h` → `sdk/frameworks/raylib/include`,
`sdk/lib/libraylib*` → `sdk/frameworks/raylib/lib`, `raylib-playos.pc` location,
`sdk/desktop/raylib` → `sdk/frameworks/raylib/desktop`), and platform rules (engine-agnostic,
musl, libplayos ABI, no reserved buttons/raw evdev, ALSA).

Update `playos-spec/src/sdk-desktop-shim.md` to describe the desktop shim only under
`sdk/desktop/install/`, host raylib under `sdk/frameworks/raylib/desktop/`, desktop non-raylib
projects using host graphics dev packages, and the layered SDK reference. Update any
architecture SDK layout note that lists old paths.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Update `export-sdk.sh` for layered core/framework export, graphic pcs generation, wayland-protocols XML, desktop relayout, idempotence and hard-fail checks; update `export-sdk-headers.sh` layout/README; add host packages (`libwayland-dev libwayland-bin wayland-protocols libgl-dev libdecor-0-dev libxkbcommon-dev`) to `setup-ubuntu.sh` |
| `playos-tools` | Fix `sdk/pkgconfig/playos.pc` prefix and remove raylib requirement; delete committed `sdk/pkgconfig/raylib-playos.pc`; update `.gitignore` for `sdk/frameworks/`, `sdk/share/`, generated core pcs; update `playos-toolchain.cmake` only if needed; update `build-device.sh`, `build-desktop.sh`, `build-emulator.sh`, `smoke.sh` per Decision 9; update `docs/sdk.md` |
| `playos-samples` | Only if sample CMake discovery must read the new framework path/variables; no functional sample changes |
| `playos-spec` | This sprint; update `sdk-desktop-shim.md`/architecture SDK notes; Result at close-out |
| `playos-memorymap` | Close-out note on SDK layout/export recipe |

No changes to `playos-platform-api`, `playos-shell`, `playos-compositor`, `playos-init`,
`playos-runtime` or raylib source (Sprint 58).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S57-T1 | Implement layered export in `export-sdk.sh`: wipe only generated dirs/known generated pcs; export core graphics headers/link closure; copy wayland-protocols XML; generate and isolate-validate core pcs (prefix `${pcfiledir}/..`, no `Requires.private`, no `${pc_sysrootdir}`, no `wayland-scanner.pc`); move raylib device framework to `frameworks/raylib/{include,lib,pkgconfig}` and host raylib to `frameworks/raylib/desktop`, keep desktop shim only under `desktop/install`; hard-fail on missing required core; idempotent rerun; update `export-sdk-headers.sh`; update `setup-ubuntu.sh` host packages | `playos-refdistro`, `playos-tools` | done |
| S57-T2 | Core pkg-config + scaffolding: fix `playos.pc` prefix to `${pcfiledir}/..`, remove `Requires.private: raylib-playos`; remove committed `sdk/pkgconfig/raylib-playos.pc`; update `playos-tools/.gitignore` (`sdk/frameworks/`, `sdk/share/`, generated core pcs); verify `PKG_CONFIG_LIBDIR=$SDK/pkgconfig pkg-config --cflags --libs` and `--variable=prefix`/`pkgdatadir` for every core pc; adjust `playos-toolchain.cmake` only if SDK discovery fails | `playos-tools` | done |
| S57-T3 | Update `build-device.sh`, `build-emulator.sh`, `build-desktop.sh` per Decision 9 (isolated device pkg-config env, `WAYLAND_PROTOCOLS_DIR`, conditional `RAYLIB_DIR`, desktop shim-only requirement + host graphics libs + framework desktop RPATH); extend `smoke.sh` with isolated pkg-config assertions, raw `gl-wsi-demo` (gles3) + `vulkan-wsi-demo` device builds asserting musl and no `libraylib` NEEDED, and raw desktop build without SDK raylib | `playos-tools` | done |
| S57-T4 | Update docs: `playos-tools/docs/sdk.md` (layout, framework selection, pkg-config recipes, profiles, host prerequisites, migration, rules) and `playos-spec/src/sdk-desktop-shim.md`/architecture SDK notes | `playos-tools`, `playos-spec` | done |
| S57-T5 | End-to-end verification: run `export-sdk.sh output/ally` twice (assert idempotence + no scaffolding loss); run smoke and all 15+ raylib samples device+desktop; build `gl-wsi-demo` gles3 + gl46 and `vulkan-wsi-demo` device via SDK, record `file`/`readelf -d` (musl, no `libraylib`, NEEDED matches image SONAMEs); run `build-emulator.sh` on a raw sample; deploy one SDK-built raw sample to Ally and verify launch/render/logs | `playos-tools`, `playos-refdistro` | done |
| S57-T6 | Close-out: Result with export/build/readelf/pkg-config/device evidence, roadmap/STATUS status, pins if sample/refdistro repos changed, memory-map note, `check-sprints.sh` + `mdbook build` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Fresh `export-sdk.sh output/ally` produces the Decision 1 layout: core has platform +
   system graphics headers/link inputs/pkg-config and `share/wayland-protocols` (with
   `stable/xdg-shell/xdg-shell.xml`); raylib headers/libs/pkg-config live only under
   `sdk/frameworks/raylib/` (device) and `sdk/frameworks/raylib/desktop/` (host); no raylib
   file or `raylib-playos.pc` remains in `sdk/include`, `sdk/lib`, `sdk/pkgconfig`, or
   `sdk/desktop/raylib`. Running the script a second time succeeds, produces the same
   inventory, and leaves committed scaffolding intact (`git -C playos-tools status --porcelain`
   shows no modification to `sdk/cmake/`, `sdk/scripts/`, `docs/`, or `sdk/pkgconfig/playos.pc`).
2. With `PKG_CONFIG_LIBDIR=$SDK/pkgconfig PKG_CONFIG_PATH= pkg-config --cflags --libs playos
   egl glesv2 gl vulkan wayland-client wayland-egl alsa wayland-protocols` succeeds using only
   the SDK; `pkg-config --variable=prefix playos` and `--variable=prefix egl` both resolve to
   `$SDK`; `pkg-config --variable=pkgdatadir wayland-protocols` resolves to
   `$SDK/share/wayland-protocols` and contains `stable/xdg-shell/xdg-shell.xml`; `playos.pc`
   contains no raylib reference; no exported `.pc` contains `/usr` or the Buildroot `output/`
   path; `raylib-playos.pc` works with `PKG_CONFIG_PATH=$SDK/frameworks/raylib/pkgconfig` and
   reports `$SDK/frameworks/raylib` include/lib paths.
3. `gl-wsi-demo` (GLES3 and GL46 modes) and `vulkan-wsi-demo` build for device with musl via
   `build-device.sh` using only the SDK; `file` reports the musl interpreter and
   `readelf -d` shows no `libraylib` NEEDED (and NEEDED libraries match image SONAMEs); at
   least one launches/renders on the Ally when deployed via the SDK.
4. All 15+ existing raylib samples and `sdk-reference` still build device+desktop with the
   updated SDK scripts (`smoke.sh` green); the raw desktop build (`gl-wsi-demo`) succeeds using
   host graphics libs with no SDK raylib NEEDED; `playos-samples.mk` image build remains green
   and existing games are unaffected.
5. `build-emulator.sh` builds and boots at least one raw WSI sample in QEMU, or the QEMU run
   is recorded with command/evidence.
6. `docs/sdk.md` documents layers, API/framework selection, pkg-config recipes, desktop/device
   differences, host prerequisites (`wayland-scanner`/`libwayland-bin`, `wayland-protocols`,
   graphics dev packages), migration notes and platform rules; `setup-ubuntu.sh` installs the
   new host prerequisites; `sdk-desktop-shim.md`/architecture note updated; Result filled;
   roadmap/SUMMARY updated; `check-sprints.sh` clean; `mdbook build` succeeds; pins updated if
   repos changed.

---

## Test Strategy

- **Host/SDK export:** run `export-sdk.sh output/ally`; check layout with explicit absence
  assertions for raylib in core; run it again and compare inventory + `git status`; run
  `PKG_CONFIG_LIBDIR=$SDK/pkgconfig pkg-config` checks from Acceptance 2; grep exported pcs for
  absolute `/usr`/`output/` paths; verify `wayland-scanner.pc` is not exported.
- **Host builds:** `smoke.sh` (sdk-reference device+desktop, both raw device samples, raw
  desktop sample); then loop over all raylib samples with `build-device.sh` and
  `build-desktop.sh`; record interpreters and `readelf -d` NEEDED lists for raw samples.
- **Emulator:** `build-emulator.sh` on a raw sample (QEMU smoke); record output.
- **Device (ROG Ally):** deploy an SDK-built raw GL/Vulkan sample through manifest/launch path
  and verify rendering/logs; existing raylib sample regression.
- **Specs/docs:** `tools/check-sprints.sh` and `mdbook build`.

---

## Risks

| Risk | Mitigation |
|---|---|
| Generated SDK dirs wiped/deleted committed scaffolding | Restrict `rm -rf` to generated subdirs and generated pc filenames; verify export idempotence; keep committed files in git |
| pkg-config prefix/absolute-path leakage (`pcfiledir/../..` bug, `/usr` from sysroot pcs, `wayland-scanner.pc`) | Correct `${pcfiledir}/..`; normalize and strip `${pc_sysrootdir}`/`Requires.private`; exclude `wayland-scanner.pc`; validate with isolated `PKG_CONFIG_LIBDIR` and grep assertions |
| Host pkg-config leaks into device build or musl SDK leaks into desktop build | Device scripts set `PKG_CONFIG_LIBDIR`/`PKG_CONFIG_PATH` and unset `PKG_CONFIG_SYSROOT_DIR`; desktop script never uses SDK graphics pcs/libs |
| Cross-link resolution for EGL/GL/Vulkan/Wayland fails | Copy sysroot link closure into `sdk/lib`; verify with isolated builds of both raw samples; check NEEDED SONAMEs against image |
| Moving raylib breaks sample CMake discovery or image build | Pass `RAYLIB_DIR` from scripts; keep `playos-samples.mk` direct link path working; run all samples |
| Host lacks `wayland-scanner`/`wayland-protocols`/graphics dev packages | Add packages to `setup-ubuntu.sh`; document prerequisites; `smoke.sh` failure messages name the missing package class |
| Desktop profile assumes raylib or musl libs | Require only desktop shim; conditional framework `RAYLIB_DIR`/RPATH; build raw desktop sample to prove non-raylib path |
| Docs drift from layout | Update docs in same change set; smoke builds validate; memory-map note at close-out |

---

## Result

**Closed:** 2026-12-17 on `playos-refdistro` (`5f95d2d`), `playos-tools` (`c30d757`) and
`playos-spec` (this close-out); T1–T6 complete.

- **Layered export (`export-sdk.sh`):** fresh plus repeated export from `output/ally`
  produces the Decision 1 layout and is idempotent (same inventory; committed
  `cmake/`, `scripts/`, `docs/`, `pkgconfig/playos.pc` untouched). Core `include/` holds
  `playos/*.h`, `EGL/ GLES2/ GLES3/ KHR/ GL/ alsa/ vulkan/`, Wayland client/EGL headers;
  core `lib/` holds `libplayos` plus the graphics/audio link closure (`libEGL`,
  `libGLESv2`, `libGL`, `libGLX`, `libGLdispatch`, `libOpenGL`, `libvulkan`,
  `libwayland-client`, `libwayland-egl`, `libasound`, `libffi`, `libdrm`); no raylib
  header/lib/`.pc` remains in core paths. Raylib lives under
  `sdk/frameworks/raylib/{include,lib,pkgconfig/raylib-playos.pc}` and its host build under
  `sdk/frameworks/raylib/desktop/{include,lib}`; `sdk/desktop/install/` holds only the host
  `libplayos` shim. `sdk/share/wayland-protocols/` carries the XML (xdg-shell present);
  `wayland-scanner.pc` is deliberately not exported (absolute Buildroot host path).
- **pkg-config:** fixed committed `playos.pc` prefix (`${pcfiledir}/..`, previously resolved
  to `playos-tools/`) and removed `Requires.private: raylib-playos`; deleted committed
  `sdk/pkgconfig/raylib-playos.pc`. Generated core pcs (`egl`, `glesv2`, `gl`, `vulkan`,
  `wayland-client`, `wayland-egl`, `alsa`, `wayland-protocols`) resolve with isolated
  `PKG_CONFIG_LIBDIR=$SDK/pkgconfig PKG_CONFIG_PATH=`, have SDK-relative prefixes, no
  `/usr`/`output/` paths, no `${pc_sysrootdir}`, and stripped `Requires.private`; the
  framework `raylib-playos.pc` reports the framework include/lib paths.
- **Scripts/smoke:** `build-device.sh`/`build-emulator.sh` isolate SDK pkg-config, pass
  `WAYLAND_PROTOCOLS_DIR` and conditional `RAYLIB_DIR`, and accept extra CMake args (used
  for `-DPLAYOS_GL_API=gl46`). `build-desktop.sh` requires only the desktop shim, uses host
  graphics libs, and adds the desktop raylib framework/RPATH when present.
  `smoke.sh` passes all checks: pkg-config isolation, `sdk-reference` device+desktop,
  `gl-wsi-demo` (gles3) and `vulkan-wsi-demo` device, `gl-wsi-demo` desktop.
- **Builds:** all 17 raylib samples build device + desktop with the SDK scripts (0
  failures). Raw device builds (`file`: musl interpreter; `readelf -d`, no `libraylib`):
  - `gl-wsi-demo` GLES3: NEEDED `libGLESv2.so.2`, `libEGL.so.1`, `libwayland-client.so.0`,
    `libwayland-egl.so.1`, `libplayos.so.0`, `libc.so`;
  - `gl-wsi-demo` GL46: NEEDED `libGL.so.1`, `libEGL.so.1`, Wayland libs, `libplayos.so.0`;
  - `vulkan-wsi-demo`: NEEDED `libvulkan.so.1`, `libwayland-client.so.0`, `libplayos.so.0`.
- **Emulator:** `build-emulator.sh playos-samples/gl-wsi-demo --timeout 200` **PASSED**
  (host has no KVM, ran under TCG): init honoured `playos.autostart=com.playos.sample-gl-wsi`,
  device artifact passed manifest/exec/sandbox checks, compositor added the game surface;
  serial log shows spawn + `GameSurfaceReady` + `GAME_FOREGROUND`.
- **Ally device:** SDK-built `gl-wsi-demo` (GLES3) staged at
  `/data/games/com.playos.sample-gl-wsi/` and launched through the dev companion; init log
  `spawning game` + `FOREGROUND`, game stderr shows `initialized EGL 1.5`,
  `WINDOW: API=GLES3 VERSION=OpenGL ES 3.2 Mesa 26.1.6 RENDERER=AMD Radeon Graphics
  (radeonsi, phoenix, ACO, DRM 3.61, 6.12.103)`, `API=GLES3 size=1920x1080`, clean exit
  (`exiting frames=83`, code 0). Existing raylib sample builds unchanged.
- **Docs/host prereqs:** `playos-tools/docs/sdk.md` rewritten for the layered layout,
  profiles, pkg-config recipes, raw graphics usage, migration table and rules;
  `sdk-desktop-shim.md` and `architecture.md` updated; `setup-ubuntu.sh` adds
  `libgl-dev`, `libwayland-dev`, `libwayland-bin`, `wayland-protocols`,
  `libdecor-0-dev`, `libxkbcommon-dev`. Memory map records the SDK export/build recipe
  (`RECIPES/17-sdk-build.md`) and STATUS pinned to this close-out; `PLAYOS_SPEC_COMMIT`
  bumped in `versions.lock`. `tools/check-sprints.sh` (0 failures/0 warnings),
  `mdbook build`, and `playos-memorymap/tools/check-map.sh` pass.
