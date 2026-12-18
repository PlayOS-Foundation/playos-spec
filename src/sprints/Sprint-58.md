# Sprint 58 — Raylib Framework Variants: GLES 3.0 (default) and Desktop OpenGL 4.3

**Goal:** Make raylib an optional framework that can target more than one GL API on PlayOS:
keep the existing `libraylib.so.600` GLES 3.0 build byte/ABI-compatible for the shell, samples
and default SDK framework, and add a second build of the same vendored source,
`libraylib-gl43.so.600`, using the PlayOS Wayland/EGL backend with a desktop OpenGL 4.3 core
context, selected through its own pkg-config file and verified on the Ally.

**Primary outcome:** On the Ally, a raylib program built with the SDK's
`raylib-playos-gl43.pc` creates a desktop GL 4.3 core context through the PlayOS backend,
compiles native GLSL 330 shaders (no ES translation), and renders at 1080p 60 fps, while
existing ES3 raylib games (including Sprint 54's translated GLSL 330 path) remain unchanged.

**Status:** ✅ Done (2026-12-18) — layered raylib ES3 + desktop GL 4.3 variants implemented, packaged, exported and verified on host, images and the Ally.

**Sequencing:** Implements decision 4 of [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md).
Depends on [Sprint 55](Sprint-55.md) (desktop GL in image), [Sprint 57](Sprint-57.md) (SDK
framework layout) and is compatible with [Sprint 54](Sprint-54.md) (ES3-only shader translation).
Touches `playos-shell` (vendored raylib backend/CMake), `playos-refdistro` (wrapper, two
Buildroot packages, tests, export script), `playos-tools` (SDK framework export/pkg-config/
smoke/docs) and `playos-spec`. No shell source, compositor, platform-api or sample functional
changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-shell playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md),
`playos-shell/external/raylib/src/platforms/rcore_playos.c`,
`playos-shell/external/raylib/src/rcore.c` (`InitWindow` platform log, `#define
RLGL_IMPLEMENTATION` then `#include "platforms/rcore_playos.c"`),
`playos-shell/external/raylib/src/rlgl.h` (`rlLoadExtensions`, `rlGetVersion`,
`GRAPHICS_API_OPENGL_43` GLAD include),
`playos-shell/external/raylib/cmake/LibraryConfigurations.cmake` (`PLATFORM "PlayOS"`,
`OPENGL_VERSION` mapping), `playos-shell/external/raylib/cmake/CompileDefinitions.cmake`,
`playos-refdistro/src/playos-raylib/CMakeLists.txt`,
`playos-refdistro/br2-external/package/playos-raylib/{Config.in,playos-raylib.mk}`,
`playos-refdistro/br2-external/Config.in`,
`playos-refdistro/scripts/export-sdk.sh`, `playos-tools/sdk/scripts/smoke.sh`,
`playos-refdistro/tests/gfx_probe.c` (S55 verified desktop EGL probe), and Sprint 54/57 specs.

### State of the world (verified 2026-12-17 — treat as authoritative)

- **One raylib source:** `playos-shell/external/raylib`. The host shell builds it via
  `playos-shell/CMakeLists.txt` (`PLATFORM PlayOS` + `OPENGL_VERSION "ES 3.0"`, static
  `raylib` target). The image wrapper `playos-refdistro/src/playos-raylib/CMakeLists.txt`
  builds the same source via `PLAYOS_RAYLIB_SOURCE_DIR`, forces `PLATFORM "PlayOS"` and
  `OPENGL_VERSION "ES 3.0"`, adds generated `playos-v1`/`xdg-shell` protocol sources and
  links `libplayos`. `playos-raylib.mk` is one `$(eval $(cmake-package))` (in-source build)
  that installs `libraylib.so.6.0.0`, `libraylib.so.600`, `libraylib.so`, headers, `raylib.pc`
  and cmake files to staging/target. `BR2_PACKAGE_PLAYOS_RAYLIB=y` in all five defconfigs;
  `playos-samples` selects it and links `-lraylib`.
- **Current library:** `libraylib.so.600` NEEDED =
  `libwayland-client.so.0`, `libwayland-egl.so.1`, `libEGL.so.1`, `libGLESv2.so.2`,
  `libatomic.so.1`, `libplayos.so.0`, `libc.so`; 933 defined dynamic symbols (record
  `nm -D --defined-only` baseline before changes). No `libraylib-gl43` exists yet.
- **`rcore_playos.c` is compiled inside `rcore.c`:** `rcore.c` does
  `#define RLGL_IMPLEMENTATION` + `#include "rlgl.h"` (~line 119) and later
  `#include "platforms/rcore_playos.c"` (~line 552). Under `GRAPHICS_API_OPENGL_43`,
  `rlgl.h` includes `external/glad.h` (GL 4.3 core, header-only) and defines
  `glGetString`/all `gl*` as GLAD variables/macros; under ES3 it includes `<GLES3/gl3.h>`.
  `rcore_playos.c` today unconditionally includes `<GLES3/gl3.h>` or `<GLES2/gl2.h>`
  (lines ~52-56); under GL43 that conflicts with GLAD and must instead include **no** GL
  header (GL types and the `glGetString` macro are already supplied by `rlgl.h` in the same
  translation unit).
- **EGL setup is ES-only today (`rcore_playos.c` lines ~964-1055):**
  `eglBindAPI(EGL_OPENGL_ES_API)`; config attrs select
  `(rlGetVersion() == RL_OPENGL_ES_30) ? EGL_OPENGL_ES3_BIT : EGL_OPENGL_ES2_BIT`; context
  attrs select `EGL_CONTEXT_CLIENT_VERSION` 3/2 with the same expression. `rlGetVersion()`
  is **compile-time** (under GL43 it returns `RL_OPENGL_43`, not `RL_OPENGL_ES_30`), so
  without a compile-time branch GL43 would request an ES2 config/context. Both blocks must
  become `#if defined(GRAPHICS_API_OPENGL_43)` / `#else` branches. The sysroot
  `EGL/egl.h` (EGL 1.5) defines `EGL_OPENGL_API`, `EGL_OPENGL_BIT`,
  `EGL_CONTEXT_MAJOR_VERSION`, `EGL_CONTEXT_MINOR_VERSION`,
  `EGL_CONTEXT_OPENGL_PROFILE_MASK`, `EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT`.
- **Desktop GL via EGL/GLVND is proven:** Sprint 55 `playos-refdistro/tests/gfx_probe.c`
  creates a desktop GL 4.6 core context on the Ally with
  `eglBindAPI(EGL_OPENGL_API)` + `EGL_OPENGL_BIT` + context attrs
  `EGL_CONTEXT_MAJOR_VERSION 4`, `EGL_CONTEXT_MINOR_VERSION 6`,
  `EGL_CONTEXT_OPENGL_PROFILE_MASK = EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT`, resolves
  `glGetString` via `eglGetProcAddress("glGetString")`, and links only
  `-lEGL -lGLESv2 -lwayland-client -lvulkan -lm` (no `-lGL`). Therefore the GL43 raylib
  build links `libEGL` + Wayland but **not** `libGL` or `libGLESv2`: GL functions are loaded
  by GLAD through `eglGetProcAddress`. Image target already ships `libGL.so.1`,
  `libGLdispatch.so.0`, `libGLX.so.0`, `libEGL.so.1`, `libGLESv2.so.2`, `libraylib.so.600`
  (S55/S57).
- **`rlgl.h` behavior under GL43:** at ~line 1817 `#if defined(GRAPHICS_API_OPENGL_43)
  #define GRAPHICS_API_OPENGL_33`; `rlLoadExtensions` takes the non-ES3 path and calls
  `gladLoadGL((GLADloadfunc)loader)`; `rlGetVersion()` returns `RL_OPENGL_43`; GLAD include
  occurs only in the `RLGL_IMPLEMENTATION` TU. `rlgl.h` line ~113 includes
  `playos_shader_compat.h` only when `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3` — that
  internal header is **not** exported in the SDK framework, so never add
  `-DPLATFORM_PLAYOS -DGRAPHICS_API_OPENGL_ES3` to `raylib-playos.pc` Cflags.
- **Logs:** `rcore_playos.c` logs `PLATFORM: PLAYOS: GPU: %s / %s / GLES %s`; `rcore.c:630`
  logs `Platform backend: PLAYOS (Wayland + EGL/GLES2)`. Keep ES3 log strings unchanged;
  GL43 must log a distinct `OpenGL` renderer line and platform backend string.
- **Sprint 54 guard:** `rlgl.h` line ~4211 wraps `playos_shader_compat_330` in
  `#if defined(PLATFORM_PLAYOS) && defined(GRAPHICS_API_OPENGL_ES3)`; in the GL43 build the
  guard is false and native `#version 330` passes through untouched. `test_shader_compat`
  is a host unit test in `playos-shell` (ctest).
- **Sprint 57 SDK framework:** `export-sdk.sh` wipes/populates
  `sdk/frameworks/raylib/{include,lib,pkgconfig}` from the sysroot, copying `libraylib.so*`
  and writing `raylib-playos.pc` (ES3, currently `-lraylib -lm` and `-I${includedir}`).
  `sdk/scripts/smoke.sh` checks core pcs, `sdk-reference` device+desktop, and raw WSI
  samples; it does not yet check `raylib-playos-gl43.pc`. Host desktop profile builds
  raylib with upstream desktop backend under `sdk/frameworks/raylib/desktop` and is
  unaffected.
- **Samples:** 17 raylib samples build device+desktop via the SDK scripts; `cel-shading`
  includes `rlgl.h` without compile definitions (works; headers default GL33). Samples stay
  ES3 and unchanged.
- **Buildroot includes package Config.in explicitly:** `br2-external/Config.in` lists every
  `package/<name>/Config.in`; a new package directory must be added there (and `.mk` files
  are picked up automatically by `external.mk`).

### Gotchas that will cost hours

- **Do not change the default ES3 library's ABI or SONAME.** `libraylib.so.600` must keep
  its exported symbol set and behavior; the GL43 variant is a *separate* library/SONAME
  (`libraylib-gl43.so.600`) installed alongside it. Compare `nm -D --defined-only` and
  `readelf -d` before/after; keep all ES3 compile definitions/options/output name identical.
- **GL43 build must not compile ES headers.** In `rcore_playos.c` use:
  `#if defined(GRAPHICS_API_OPENGL_43)` → no GL/GLES include (GLAD from `rlgl.h` provides
  types/macros), `#elif defined(GRAPHICS_API_OPENGL_ES3)` → `<GLES3/gl3.h>`, `#else` →
  `<GLES2/gl2.h>`. Including `<GL/gl.h>` after GLAD triggers GLAD's header guard error;
  including GLES headers conflicts with GLAD macros.
- **EGL config/context must be a preprocessor branch, not `rlGetVersion()` runtime logic.**
  `rlGetVersion()` is compile-time in raylib; the current ES ternaries would request ES2
  under GL43. Use `#if defined(GRAPHICS_API_OPENGL_43)` with 4.3 core attrs; keep the ES3/ES2
  branch byte-for-byte equivalent.
- **Use EGL, not GLX; expect no `libGL`/`libGLESv2` NEEDED for GL43.** Load GL through
  `rlLoadExtensions(eglGetProcAddress)` (GLAD) after `eglMakeCurrent` and before any GL call
  (including GPU logging). `LibraryConfigurations.cmake` PlayOS GL43 link set is
  `wayland-client`, `wayland-egl`, `EGL`, `atomic`, `pthread`, `dl`, plus `m` public;
  remove `GLESv2_LIBRARY` only in the GL43 branch. Verify actual NEEDED; do not require
  `libGL.so.1` or `libGLESv2.so.2` in `libraylib-gl43.so.600`.
- **One wrapper build configures one variant; two Buildroot packages provide both libs.**
  The wrapper accepts `PLAYOS_RAYLIB_GL=es3|gl43` (default `es3`) and builds one raylib
  target per CMake configure; for gl43 it sets `OUTPUT_NAME raylib-gl43` (SOVERSION stays
  600). Do not try to build two raylib targets in one CMake configure (upstream CMake uses
  literal target/import names and global variables). Keep `playos-raylib` as the ES3
  package; add a second package `playos-raylib-gl43` selected by `playos-raylib/Config.in`
  that builds the same wrapper with `-DPLAYOS_RAYLIB_GL=gl43` and installs **only**
  `libraylib-gl43.so.6.0.0` + `.so.600`/`.so` symlinks (no headers/pc/cmake overwrite).
- **Config.in wiring is explicit.** Add
  `br2-external/package/playos-raylib-gl43/Config.in` with
  `config BR2_PACKAGE_PLAYOS_RAYLIB_GL43` (`bool`, hidden or promptless) and add its
  `source` line to `br2-external/Config.in`. In `playos-raylib/Config.in` add
  `select BR2_PACKAGE_PLAYOS_RAYLIB_GL43` so every defconfig that enables
  `BR2_PACKAGE_PLAYOS_RAYLIB` ships both libraries. Do not make gl43 depend on
  playos-raylib (avoid a Kconfig dependency cycle); give it the same library/build
  dependencies as playos-raylib.
- **Do not add compile definitions to `raylib-playos.pc` for ES3.** `rlgl.h` includes
  non-exported `playos_shader_compat.h` when both `PLATFORM_PLAYOS` and
  `GRAPHICS_API_OPENGL_ES3` are defined at consumer compile time. Leave the ES3 pc Cflags
  as `-I${includedir}`. The GL43 pc may add `-DGRAPHICS_API_OPENGL_43` (safe; does not
  include the compat header) and links `-lraylib-gl43 -lm`.
- **Raylib max is 4.3.** Do not advertise GL 4.6 through raylib; document 4.3 core as the
  framework ceiling and 4.6 as the image driver API for custom engines.
- **Sprint 54 guard.** Confirm `playos_shader_compat.h`/translation is compiled only under
  `GRAPHICS_API_OPENGL_ES3`; the GL43 library must compile native `#version 330` without
  logging `translated GLSL 330 -> GLSL ES 3.00`.
- **Device runtime library presence.** Both libraries must be installed in the Ally dev and
  production images `/usr/lib` (not only in the SDK/staging); rebuild `playos-raylib`,
  `playos-raylib-gl43`, dependent packages/rootfs as needed, and verify inside
  `target/usr/lib` and both `images/rootfs.squashfs` files.
- **Print a distinct GPU log.** GL43 `rcore_playos.c` must say
  `PLATFORM: PLAYOS: GPU: %s / %s / OpenGL %s` (and `rcore.c` backend
  `PLAYOS (Wayland + EGL/OpenGL 4.3)`); ES3 output strings stay exactly as today.
- **Cold/current repo state:** `playos-shell`, `playos-refdistro`, `playos-tools`,
  `playos-spec` are clean on `main` at the S57 close-out (`playos-spec ca1e990`,
  `playos-refdistro 5bf43a9`, `playos-tools c30d757`). Re-check `git status` first.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 58 — Raylib Framework Variants (GLES 3.0 default and Desktop
OpenGL 4.3).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-58.md — the complete,
agent-ready spec. Also read ADR-0020, playos-shell/external/raylib/src/platforms/rcore_playos.c,
rlgl.h (GRAPHICS_API_OPENGL_43, rlLoadExtensions, rlGetVersion),
cmake/LibraryConfigurations.cmake, rcore.c around InitWindow, playos-refdistro/src/playos-raylib/
CMakeLists.txt, br2-external/package/playos-raylib/*, playos-refdistro/scripts/export-sdk.sh,
playos-refdistro/tests/gfx_probe.c, and Sprint 54/57 docs.

WORK ISOLATED: modify the single vendored raylib source in playos-shell, the refdistro
wrapper + Buildroot packages + tests, playos-tools SDK framework export/pkg-config/smoke/docs
and playos-spec. Do not change shell screens, compositor, platform-api or sample behavior.
Close-out task S58-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: a compile-time PlayOS raylib GL43 backend option (EGL_OPENGL_API + 4.3 core +
GLAD loading through eglGetProcAddress) building libraylib-gl43.so.600 alongside unchanged
libraylib.so.600; both installed in Ally dev/prod rootfs and SDK framework with distinct
pkg-config files (raylib-playos.pc ES3, raylib-playos-gl43.pc GL43); device probe on the Ally
showing RL_OPENGL_43, GL >= 4.3, native GLSL 330 with no Sprint 54 translation log, renders
at 1080p with recorded FPS, while ES3 variant (including Sprint 54 translation) and existing
samples remain green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-shell
log --oneline -3; audit rcore_playos.c CMake/headers for all ES assumptions. Commit per
repo/task. Build host shell tests, rebuild packages/images, export SDK, and verify on the Ally
with the committed probe, screenshots/logs and ABI symbol comparisons before finishing.
```

---

## Decisions locked

1. **Default ES3 library stays unchanged.** `libraylib.so.600` remains built with
   `PLATFORM_PLAYOS` + `GRAPHICS_API_OPENGL_ES3`; shell, existing samples and `raylib-playos.pc`
   keep working with no ABI/behavior/log change; Sprint 54's GLSL 330 translation stays
   active only in this variant.
2. **Add `libraylib-gl43.so.600`.** Same vendored source, built with wrapper option
   `PLAYOS_RAYLIB_GL=gl43` (default `es3`), `OUTPUT_NAME raylib-gl43`, SOVERSION 600,
   installed in image rootfs `/usr/lib` (dev + production) and exported under the SDK
   framework with `raylib-playos-gl43.pc` (`-lraylib-gl43 -lm`,
   `Cflags: -I${includedir} -DGRAPHICS_API_OPENGL_43`). Existing `raylib-playos.pc` stays
   ES3 (`-lraylib -lm`, Cflags unchanged `-I${includedir}`).
3. **PlayOS desktop-GL backend is compile-time, not runtime.** `rcore_playos.c`/CMake choose
   ES3 or desktop GL43 at build time via `GRAPHICS_API_OPENGL_43`; runtime EGL setup selects
   `EGL_OPENGL_API` + `EGL_OPENGL_BIT` + 4.3 core context attrs, uses `eglGetProcAddress` for
   `rlLoadExtensions`/GLAD, and preserves the existing Wayland surface/fullscreen/lifecycle/
   input/vsync behavior. No GLX/X11 dependency, no `libGL`/`libGLESv2` linkage in the GL43
   variant.
4. **Raylib ceiling is GL 4.3 core.** Document that the framework exposes 4.3 core features;
   GL 4.6 is the image's desktop driver API for non-raylib engines. No feature-level promise
   beyond raylib's GL43 path.
5. **GL43 variant has native shader semantics.** Desktop GLSL `#version 330` passes straight
   to the desktop driver; Sprint 54 shader translation is not compiled/active for this build
   (guard stays `GRAPHICS_API_OPENGL_ES3`). ES3 variant retains translated `#version 330` and
   native `#version 300 es` behavior.
6. **No shell/compositor/platform-api/sample changes.** The shell remains on ES3; samples
   stay default ES3. SDK docs/architecture get a variant selection table and limits. Desktop
   SDK profile on host keeps its existing upstream raylib behavior (host GL33/default);
   GL43 verification is a device/SDK-target check on the Ally (optional QEMU if softpipe
   supports it).
7. **Packaging is two Buildroot packages over one wrapper.** `playos-raylib` stays the ES3
   package (installs headers + `libraylib.so*` + raylib.pc/cmake). New hidden package
   `playos-raylib-gl43` (selected by `BR2_PACKAGE_PLAYOS_RAYLIB` via
   `playos-raylib/Config.in`) configures the same wrapper with
   `-DPLAYOS_RAYLIB_GL=gl43` and installs only `libraylib-gl43.so*` to staging and target.
   `br2-external/Config.in` sources the new Config.in. No change to sample link lines
   (`-lraylib` remains ES3).
8. **Reproducible verification probe is committed test-only.** Add
   `playos-refdistro/tests/raylib_gl43_probe.c` (never installed/seeded) built with the SDK
   (`raylib-playos-gl43` pkg-config), staged as a temporary game on the Ally with manifest id
   `com.playos.test.raylib-gl43`, used to prove the device acceptance and left out of the
   rootfs.

---

## Design

### Backend conditional (`rcore_playos.c`, `rcore.c`)

```c
#if defined(GRAPHICS_API_OPENGL_43)
    /* GL types + gl* macros come from rlgl.h's GLAD include in this TU:
       do NOT include <GLES3/gl3.h>, <GLES2/gl2.h> or <GL/gl.h> here */
#elif defined(GRAPHICS_API_OPENGL_ES3)
    #include <GLES3/gl3.h>
#else
    #include <GLES2/gl2.h>
#endif

/* context setup, compile-time branch */
#if defined(GRAPHICS_API_OPENGL_43)
    if (!eglBindAPI(EGL_OPENGL_API)) { /* log + return -1 */ }
    EGLint config_attrs[] = {
        EGL_SURFACE_TYPE,    EGL_WINDOW_BIT,
        EGL_RED_SIZE,        8,
        EGL_GREEN_SIZE,      8,
        EGL_BLUE_SIZE,       8,
        EGL_ALPHA_SIZE,      8,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
        EGL_NONE
    };
    EGLint ctx_attrs[] = {
        EGL_CONTEXT_MAJOR_VERSION, 4,
        EGL_CONTEXT_MINOR_VERSION, 3,
        EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
        EGL_NONE
    };
#else
    /* existing ES3/ES2 path unchanged (eglBindAPI(ES), ES3/ES2 bit,
       EGL_CONTEXT_CLIENT_VERSION 3/2, rlGetVersion() check) */
#endif
```

- Keep `eglChooseConfig`, `eglCreateContext`, `eglSwapInterval(0)`,
  `wl_egl_window_create`, `eglCreateWindowSurface`, `eglMakeCurrent`, then
  `rlLoadExtensions(eglGetProcAddress)` **before** `platform_set_render_size`
  (`platform_set_render_size` calls `rlViewport`/`rlOrtho`, which go through GLAD
  in the GL43 build) and `CORE.Window.ready = true`. No GL/rl* call before
  `rlLoadExtensions`; GPU logging (`glGetString` via GLAD macro) stays immediately after.
- GPU log line: ES3 unchanged (`... / GLES %s`); GL43 `... / OpenGL %s`.
- `rcore.c:630` backend log: add `#if defined(GRAPHICS_API_OPENGL_43)` variant
  `"Platform backend: PLAYOS (Wayland + EGL/OpenGL 4.3)"`; keep the existing ES3 string
  exactly unchanged.
- No other behavior changes to Wayland listener, input, lifecycle, OSK hooks, vsync, swap.
- `LibraryConfigurations.cmake` PlayOS branch:
  - Choose `GRAPHICS_API_OPENGL_43` when `OPENGL_VERSION` matches `4.3` (or wrapper variable
    `PLAYOS_RAYLIB_GL` == gl43), else `GRAPHICS_API_OPENGL_ES3`.
  - Always find `WAYLAND_CLIENT_LIBRARY`, `WAYLAND_EGL_LIBRARY`, `EGL_LIBRARY`; find
    `GLESV2_LIBRARY` and add it to `LIBS_PRIVATE` only in the ES3 branch. GL43 `LIBS_PRIVATE`
    = Wayland client/egl, EGL, `atomic`, `pthread`, `dl`; `LIBS_PUBLIC` = `m`. Do not link
    `GL` or `GLESv2`. The generic `OPENGL_VERSION` mapping below must see the already-correct
    `GRAPHICS` and emit no override warning.
- `CompileDefinitions.cmake` stays unchanged (`PLATFORM_PLAYOS` + `${GRAPHICS}` PUBLIC).

### Wrapper + Buildroot packaging

- `playos-refdistro/src/playos-raylib/CMakeLists.txt`:
  - Add cache option `PLAYOS_RAYLIB_GL` (STRING, default `es3`, allowed `es3|gl43`; error on
    other values).
  - Keep `PLATFORM "PlayOS"` forced; set `OPENGL_VERSION` to `"ES 3.0"` for es3 or `"4.3"`
    for gl43 (no warning override).
  - After `add_subdirectory(${PLAYOS_RAYLIB_SOURCE_DIR} raylib)`:
    if gl43, `set_target_properties(raylib PROPERTIES OUTPUT_NAME raylib-gl43)`; attach the
    generated `playos-v1`/`xdg-shell` sources and libplayos headers/link as today.
  - `set(BUILD_EXAMPLES OFF)` and protocol generation unchanged.
- `br2-external/package/playos-raylib/Config.in`: add
  `select BR2_PACKAGE_PLAYOS_RAYLIB_GL43` to `BR2_PACKAGE_PLAYOS_RAYLIB`.
- New `br2-external/package/playos-raylib-gl43/Config.in`:
  `config BR2_PACKAGE_PLAYOS_RAYLIB_GL43 bool` (promptless/hidden; selected by playos-raylib).
- New `br2-external/package/playos-raylib-gl43/playos-raylib-gl43.mk`:
  - `VERSION 6.0.0`, `SITE` same local wrapper dir, `SITE_METHOD=local`,
    `INSTALL_STAGING=YES`, same dependencies as `playos-raylib`
    (`wayland wayland-protocols mesa3d alsa-lib playos-platform-api`), no dependency on
    playos-raylib.
  - `CONF_OPTS = -DPLAYOS_RAYLIB_SOURCE_DIR=.../playos-shell/external/raylib -DPLAYOS_RAYLIB_GL=gl43`.
  - Override `INSTALL_STAGING_CMDS`/`INSTALL_TARGET_CMDS` to install only
    `$(@D)/raylib/raylib/libraylib-gl43.so.6.0.0` (mode 0755; note the nested
    `raylib/raylib/` build path produced by `add_subdirectory(... raylib)`) and symlinks
    `libraylib-gl43.so.600 -> libraylib-gl43.so.6.0.0`, `libraylib-gl43.so -> .so.600` into
    `usr/lib`; no headers/pc/cmake output from this package.
- `br2-external/Config.in`: add
  `source "$BR2_EXTERNAL_PlayOS_PATH/package/playos-raylib-gl43/Config.in"`.
- Leave `playos-raylib.mk`, `playos-samples.mk`, `playos-shell.mk` and `playos-raylib`'s ES3
  output unchanged.

### SDK export + smoke (`playos-refdistro`, `playos-tools`)

- `export-sdk.sh`: in the raylib framework step copy `libraylib-gl43.so*` from
  `$SYSROOT/usr/lib` (or target fallback) into `sdk/frameworks/raylib/lib/` when present;
  generate `sdk/frameworks/raylib/pkgconfig/raylib-playos-gl43.pc`:
  ```ini
  prefix=${pcfiledir}/..
  exec_prefix=${prefix}
  libdir=${prefix}/lib
  includedir=${prefix}/include

  Name: raylib-playos-gl43
  Description: Raylib with the PlayOS PLATFORM_PLAYOS backend, desktop OpenGL 4.3 core
  Version: 6.0.0
  Libs: -L${libdir} -lraylib-gl43 -lm
  Cflags: -I${includedir} -DGRAPHICS_API_OPENGL_43
  ```
  Keep `raylib-playos.pc` unchanged (ES3). If `libraylib-gl43.so` is missing, warn (S58
  export verification requires it present).
- `playos-tools/sdk/scripts/smoke.sh`: extend after the existing framework checks with
  isolated `PKG_CONFIG_PATH="$SDK/frameworks/raylib/pkgconfig"` checks:
  `raylib-playos-gl43` exists, Cflags contains `GRAPHICS_API_OPENGL_43`, Libs contains
  `-lraylib-gl43`, and `$SDK/frameworks/raylib/lib/libraylib-gl43.so` exists; also assert
  `raylib-playos` still reports `-lraylib` (no `-lraylib-gl43`). No new target compile in
  smoke is required (device probe is the compile/run proof).

### Verification probe (`playos-refdistro/tests/raylib_gl43_probe.c`)

- Test-only C99 file, never installed in the image. Built with the SDK cross toolchain and
  isolated pkg-config:
  ```sh
  PKG_CONFIG_LIBDIR=$SDK/pkgconfig \
  PKG_CONFIG_PATH=$SDK/frameworks/raylib/pkgconfig \
  pkg-config --cflags --libs raylib-playos-gl43 playos
  ```
  plus `-lm`; expected NEEDED includes `libraylib-gl43.so.600`, `libplayos.so.0`, `libEGL`,
  Wayland libs, `libc.so` (no `libraylib.so.600`, no `libGLESv2`).
- Program behavior: `InitWindow(1920, 1080, "raylib-gl43-probe")`; print
  `PROBE: raylib=<RAYLIB_VERSION> rlVersion=<symbolic RL_*>` (expect `RL_OPENGL_43`);
  compile a custom vertex/fragment shader pair containing `#version 330` (embedded source,
  e.g. simple colored triangle with uniform), assert `IsShaderValid(shader)` and shader id
  differs from raylib's default; install a `SIGTERM`/`SIGINT` handler that sets a stop flag
  (exit 0 on clean stop); draw a deterministic 1080p pattern using the shader for ≥120
  frames, compute average FPS from `GetTime()`, print
  `PROBE: shader=ok frames=<n> fps=<f>` and `PROBE: PASS`; stay rendering until stop
  signal/B/`WindowShouldClose` so a screenshot can be captured, then return 0.
- Fail path: any invalid shader, `rlGetVersion() != RL_OPENGL_43`, or `InitWindow` failure
  prints `PROBE: FAIL ...` and returns non-zero.

### Verification procedure

- **Host:** `cmake -B build -DBUILD_TESTS=ON && cmake --build build && ctest --test-dir build`
  in `playos-shell` (7 tests incl. `shader_compat`); host desktop raylib build unchanged.
- **ABI gate:** before changes save
  `nm -D --defined-only output/ally/target/usr/lib/libraylib.so.6.0.0` and
  `readelf -d`; after rebuild compare ES3 `libraylib.so.600` exports + SONAME + NEEDED equal.
  Check GL43 SONAME `libraylib-gl43.so.600` and NEEDED (see Gotchas).
- **Packages/images:** build `playos-raylib` + `playos-raylib-gl43` (or rebuild output), then
  rebuild ally dev + production rootfs; assert both libraries in
  `output/ally/target/usr/lib`, `output/ally-production/target/usr/lib`, and both
  `images/rootfs.squashfs` via `unsquashfs -ll`; staging has both symlink sets. No debug
  artifacts / X server binaries added (existing package sweeps remain clean).
- **SDK:** rerun `export-sdk.sh output/ally`; assert framework contains both libs + both pcs;
  `smoke.sh` green; existing sample regression (at least `cel-shading`/`fog` device+desktop,
  all 17 raylib samples build via SDK).
- **Device (ROG Ally):** build probe device artifact; stage `/data/games/com.playos.test.raylib-gl43/`
  (`bin/game`, manifest, icon) using the dev companion recipe; launch; verify:
  - log `Platform backend: PLAYOS (Wayland + EGL/OpenGL 4.3)` and
    `PLATFORM: PLAYOS: GPU: ... / OpenGL 4.6 ...` (Mesa reports 4.6 for a 4.3 core context);
  - `PROBE: raylib=6.0 rlVersion=RL_OPENGL_43`, `PROBE: shader=ok frames=... fps=...`,
    `PROBE: PASS`, and **no** `translated GLSL 330 -> GLSL ES 3.00` line;
  - screenshot via `playos-dev shot` showing the 1080p test pattern; FPS recorded (~60 fps
    target; note exact measurement);
  - stop via `playos-dev games terminate`, clean exit code 0; clean up test game dir.
- **ES3 regression on Ally:** deploy/launch `cel-shading` (uses `#version 330` shaders and
  `rlgl.h`) or `fog`; confirm Sprint 54 translation log / ES3 rendering and shell boot still
  work; existing `libraylib.so.600` behavior unchanged. Re-run probe or a small ES3 test with
  a `#version 330` shader only if needed to re-show translation log.
- **Sandbox:** probe runs as uid 1001 under Landlock/seccomp via normal init launch (same
  path as other games); verify `file`/`readelf` of the built probe and device log.
- **Docs/spec:** `check-sprints.sh`, `mdbook build`.

### Docs

- `playos-tools/docs/sdk.md`: framework layout shows both libs/pcs; variant selection table
  (`raylib-playos.pc` ES3 vs `raylib-playos-gl43.pc` GL43), pkg-config recipe/CMake
  `find_library(raylib-gl43)` recipe, note GLAD/EGL desktop context, GL 4.3 ceiling,
  Sprint 54 translation ES3-only, runtime presence in image `/usr/lib`, no change to
  default samples/shell.
- `playos-spec/src/architecture.md` §10: raylib ES3 default + GL43 variant under framework,
  ceiling note, image ships both libs.
- `Sprint-54.md` scope note: translation remains ES3-variant only; GL43 uses native desktop
  GLSL.
- `playos-memorymap`: close-out STATUS row + gotcha/recipe note (T6).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Modify single vendored raylib: `rcore_playos.c` compile-time GL43 headers/EGL desktop context/GPU log, `rcore.c` backend log conditional, `cmake/LibraryConfigurations.cmake` PlayOS GL43 branch (no GLESv2 link, no warning); keep ES3 path, all other platforms and host build/tests unchanged |
| `playos-refdistro` | Wrapper CMake `PLAYOS_RAYLIB_GL=es3|gl43` + `OUTPUT_NAME raylib-gl43`; `playos-raylib/Config.in` select + new hidden `playos-raylib-gl43` package (Config.in/mk) installing only `libraylib-gl43.so*`; add Config.in source line; `export-sdk.sh` copies gl43 lib + writes `raylib-playos-gl43.pc`; add `tests/raylib_gl43_probe.c`; rebuild packages/rootfs and verify dev/prod images |
| `playos-tools` | `smoke.sh` checks both framework pcs/libs; `docs/sdk.md` variant selection/limits/recipes |
| `playos-spec` | This sprint (reviewed ready), architecture §10 note, Sprint 54 scope note, Result at close-out |
| `playos-samples` | None (functional/CMake behavior unchanged; ES3 samples keep `-lraylib`) |
| `playos-memorymap` | Close-out note on raylib variants/pkg-config/SONAMEs (T6) |

No changes to `playos-compositor`, `playos-init`, `playos-platform-api`, `playos-runtime`,
`playos-samples` (functional behavior), or Mesa/Buildroot graphics config (Sprint 55).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S58-T1 | Add PlayOS desktop GL43 compile-time branch to vendored raylib: `rcore_playos.c` GL include branch (no GLES/GL/gl.h under GL43), `#if GRAPHICS_API_OPENGL_43` EGL desktop context (`EGL_OPENGL_API`, `EGL_OPENGL_BIT`, 4.3 core attrs), GLAD/`eglGetProcAddress` loading and `OpenGL` GPU log, conditional `rcore.c` backend log; `LibraryConfigurations.cmake` PlayOS branch honors 4.3 and links EGL/Wayland/atomic/pthread/dl (no GLESv2 in GL43); leave ES3 path/ABI/log strings unchanged | `playos-shell` | done |
| S58-T2 | Build/package both variants: wrapper `PLAYOS_RAYLIB_GL` option + `OUTPUT_NAME raylib-gl43`; `playos-raylib/Config.in` select + new `playos-raylib-gl43` Config.in/.mk (custom install only gl43 lib symlinks); add Config.in source; rebuild packages and `output/ally`/`output/ally-production` rootfs; verify both libs in target/staging and both squashfs images; ES3 ABI/SONAME/NEEDED unchanged; GL43 NEEDED no `libGL`/`libGLESv2` and SONAME `libraylib-gl43.so.600` | `playos-refdistro` | done |
| S58-T3 | Export GL43 framework in SDK: `export-sdk.sh` copies `libraylib-gl43.so*` into `sdk/frameworks/raylib/lib` and writes `raylib-playos-gl43.pc` (`-lraylib-gl43 -lm`, Cflags `-DGRAPHICS_API_OPENGL_43`), keeps `raylib-playos.pc` ES3; `smoke.sh` verifies both framework pcs and libs; add `playos-refdistro/tests/raylib_gl43_probe.c` | `playos-refdistro`, `playos-tools` | done |
| S58-T4 | Device + host verification: host shell build/ctest (7/7); ES3 `nm -D`/`readelf` ABI gate; build probe with SDK pkg-config, deploy/stage `com.playos.test.raylib-gl43` on Ally; confirm backend/OpenGL logs, `RL_OPENGL_43`, valid native `#version 330` shader, no S54 translation log, 1080p screenshot, recorded FPS, clean TERMINATE exit; ES3 translation/`cel-shading` regression + all raylib samples build; both libs in dev/prod rootfs and SDK; sandboxed uid-1001 launch | `playos-refdistro`, `playos-shell`, `playos-tools` | done |
| S58-T5 | Update docs/specs: `playos-tools/docs/sdk.md` variant table/recipes/limits (raylib 4.3 cap, GLAD/EGL), `architecture.md` §10 variant note, `Sprint-54.md` ES3-only scope note; docs mention runtime both libs and no sample/shell changes | `playos-tools`, `playos-spec` | done |
| S58-T6 | Close-out: Result with ABI/device/probe evidence, `PLAYOS_SHELL_COMMIT` + `PLAYOS_SPEC_COMMIT` pin bumps, roadmap/STATUS, memory-map gotcha/recipe note, `check-sprints.sh` + `check-map.sh` + `mdbook build` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `rcore_playos.c`/cmake build a PlayOS desktop GL43 raylib variant with EGL desktop GL
   (`EGL_OPENGL_API`, `EGL_OPENGL_BIT`, 4.3 core context) and GLAD loading via
   `eglGetProcAddress`, with no GLES/GL/gl.h header conflict; the ES3 variant's ABI
   (`nm -D --defined-only` exports), SONAME (`libraylib.so.600`), NEEDED libraries and log
   strings remain unchanged; all other platforms and the host desktop build are unaffected.
2. `output/ally/target/usr/lib` (and dev + production images' `rootfs.squashfs`) contain both
   `libraylib.so.600` (SONAME `libraylib.so.600`) and `libraylib-gl43.so.600` (SONAME
   `libraylib-gl43.so.600`); GL43 NEEDED includes `libwayland-client.so.0`,
   `libwayland-egl.so.1`, `libEGL.so.1`, `libplayos.so.0`, `libc.so` (+ `libatomic.so.1` if
   emitted) and does **not** include `libGLESv2.so.2` or `libGL.so.1`; staging has both
   symlink sets; `playos-raylib` ES3 package install manifest/headers unchanged.
3. SDK framework exposes both libraries with `raylib-playos.pc` (`-lraylib -lm`, ES3,
   Cflags unchanged) and `raylib-playos-gl43.pc` (`-lraylib-gl43 -lm`,
   `-DGRAPHICS_API_OPENGL_43`); `smoke.sh` validates both; docs show how to choose each and
   state the 4.3 core ceiling and ES3-only shader translation.
4. On the Ally, the committed probe (built through `raylib-playos-gl43` pkg-config, launched
   as `com.playos.test.raylib-gl43` under uid 1001/sandbox) logs
   `PLATFORM: PLAYOS: GPU: ... / OpenGL 4.6 ...`, prints `PROBE: ... rlVersion=RL_OPENGL_43`,
   compiles/renders a native `#version 330` shader with no
   `translated GLSL 330 -> GLSL ES 3.00` log, returns `PROBE: PASS`, renders the expected
   1080p test pattern (screenshot captured) with recorded FPS, and exits cleanly (code 0)
   on terminate. The ES3 variant still translates `#version 330` shaders per Sprint 54 and
   existing ES3 samples remain green.
5. No second raylib source tree; no shell/compositor/platform-api/sample functional changes;
   desktop SDK profile still builds/tests; `playos-samples.mk` still links `-lraylib`.
6. Results/docs updated; `playos-shell` host tests/build green; `PLAYOS_SHELL_COMMIT` (and
   `PLAYOS_SPEC_COMMIT`) bumped in `versions.lock`; `tools/check-sprints.sh` clean;
   `playos-memorymap/tools/check-map.sh` clean; `mdbook build` succeeds.

---

## Test Strategy

- **Host:** build `playos-shell` (`cmake -B build -DBUILD_TESTS=ON && cmake --build build &&
  ctest --test-dir build`); verify host desktop raylib/shell build unaffected; check
  `S54` shader compat test passes.
- **Static/ABI:** save and diff `nm -D --defined-only` + `readelf -d` for ES3
  `libraylib.so.600`; verify no `libGL`/`libGLESv2` NEEDED in GL43; grep compiled flags/logs
  for GL43 backend; confirm GL43 translation guard inactive.
- **Packages/images:** rebuild `playos-raylib` + `playos-raylib-gl43`; rebuild Ally dev and
  production rootfs; `unsquashfs -ll` both images for both libs; verify staging symlinks and
  target libs; ensure production debug sweep stays clean.
- **SDK:** `export-sdk.sh output/ally` twice (idempotence); framework inventory includes both
  libs/pcs; `smoke.sh`; build all raylib samples device+desktop (at least `cel-shading`/`fog`
  regression).
- **Device (ROG Ally):** build probe with SDK pkg-config; deploy temporary
  `/data/games/com.playos.test.raylib-gl43`; launch via playos-dev; capture log lines
  (backend/OpenGL, `RL_OPENGL_43`, `shader=ok`, `PROBE: PASS`, FPS, absence of translation
  log), screenshot, clean terminate exit 0; run ES3 sample regression (`cel-shading`/`fog`)
  and shell boot; clean up test dir.
- **QEMU/emulator:** existing ES3 smoke; optional GL43 check only if softpipe/EGL desktop GL
  supports a 4.3 core context, otherwise record not claimed.
- **Specs/docs:** `check-sprints.sh`, `check-map.sh`, `mdbook build`.

---

## Risks

| Risk | Mitigation |
|---|---|
| GLAD/desktop-GL symbol loading fails via `eglGetProcAddress` or wrong header inclusion/order | GL43 branch includes no GLES/GL headers; rely on rlgl.h/GLAD in the same TU; call `rlLoadExtensions(eglGetProcAddress)` after `eglMakeCurrent` before any GL call; validated by S55 `gfx_probe` and device probe |
| EGL config/context attributes differ on Mesa/GLVND; 4.3 core request fails | Compile-time GL43 branch uses `EGL_OPENGL_API`/`EGL_OPENGL_BIT` + 4.3 core attrs from EGL 1.5 headers; log `eglGetError()`; S55 gfx_probe already proved desktop EGL contexts on the Ally |
| `rlGetVersion()` compile-time value traps ES ternaries | Replace config/context selection with `#if defined(GRAPHICS_API_OPENGL_43)`; do not use runtime `rlGetVersion()` for attr selection |
| Two-variant build breaks ES3 ABI or Buildroot packaging | One variant per configure; ES3 package/CMake defaults untouched; gl43 package installs only its lib; compare `nm -D`/`readelf`; verify dev/prod squashfs |
| Config.in select/dependency cycle or missing package in images | Add gl43 Config.in source + `select` in playos-raylib; no gl43→raylib dependency; verify both packages built in all targets |
| Distinct SONAME/lib name causes runtime load failure | Install both libs in staging+target rootfs (dev/prod); SDK framework copies both; verify probe `readelf -d` NEEDED and runtime on Ally |
| Sprint 54 translation accidentally compiled/active in GL43 | Guard remains `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`; device probe asserts absence of translation log; ES3 regression asserts presence |
| Consumer `rlgl.h` compile definitions | Keep ES3 pc Cflags unchanged (internal compat header not exported); GL43 pc adds only `-DGRAPHICS_API_OPENGL_43`; verify samples still compile |
| pkg-config selection ambiguity (`raylib-playos.pc` vs gl43) | Separate names, explicit `-lraylib`/`-lraylib-gl43`, smoke assertions, docs variant table |
| Temporary probe not reproducible / pollutes image | Commit test-only `playos-refdistro/tests/raylib_gl43_probe.c`, never install; stage manifest in `/tmp`; clean `/data/games/com.playos.test.raylib-gl43` after run |

---

## Result

**Closed:** 2026-12-18 on `playos-shell` (`23cbe82`), `playos-refdistro` (`a7b8a7b`),
`playos-tools` (`fe28089`) and `playos-spec` (this close-out); T1–T6 complete.

- **Raylib backend (`playos-shell`):** `rcore_playos.c` gains a compile-time
  `GRAPHICS_API_OPENGL_43` branch: no GLES/GL header include under GL43 (GL types and
  `gl*` macros come from `rlgl.h`/GLAD in the same TU), `KHRONOS_APIENTRY` fallback for
  GLAD's bundled khrplatform before `<EGL/egl.h>`, `eglBindAPI(EGL_OPENGL_API)` +
  `EGL_OPENGL_BIT` config + 4.3 core `EGL_CONTEXT_*` attrs, `OpenGL %s` GPU log, and
  `rlLoadExtensions(eglGetProcAddress)` moved **before** `platform_set_render_size()`
  (which calls `rlViewport`/`rlOrtho` through GLAD; load-order bug caught on the Ally).
  `rcore.c` logs `PLAYOS (Wayland + EGL/OpenGL 4.3)` for GL43 while the ES3 strings
  remain unchanged. `LibraryConfigurations.cmake` PlayOS branch honors `OPENGL_VERSION
  4.3` and links Wayland client/egl + EGL + atomic/pthread/dl (no `libGLESv2`, no
  `libGL`; GL loads through GLAD via `eglGetProcAddress`).
- **Packaging (`playos-refdistro`):** wrapper accepts `PLAYOS_RAYLIB_GL=es3|gl43`
  (default `es3`) and sets `OUTPUT_NAME raylib-gl43`; `playos-raylib` stays the ES3
  package and selects `BR2_PACKAGE_PLAYOS_RAYLIB_GL43`; new hidden
  `playos-raylib-gl43` package builds the same wrapper with `-DPLAYOS_RAYLIB_GL=gl43`
  and installs only `libraylib-gl43.so.6.0.0` + `.so.600`/`.so` symlinks (nested
  `raylib/raylib/` build path); Config.in source and `PLAYOS_LOCAL_PACKAGES` updated.
  `output/ally` and `output/ally-production` rebuilt: target `usr/lib` and both
  `images/rootfs.squashfs` contain `libraylib.so.600` and `libraylib-gl43.so.600`.
  - ES3: SONAME `libraylib.so.600`, NEEDED unchanged (Wayland, EGL, `libGLESv2.so.2`,
    atomic, libplayos, libc), 933 exported symbols identical to the pre-S58 baseline.
  - GL43: SONAME `libraylib-gl43.so.600`, NEEDED `libwayland-client.so.0`,
    `libwayland-egl.so.1`, `libEGL.so.1`, `libatomic.so.1`, `libplayos.so.0`, `libc.so`
    — no `libGLESv2.so.2` / `libGL.so.1`.
- **SDK (`playos-refdistro`/`playos-tools`):** `export-sdk.sh` copies
  `libraylib-gl43.so*` into `sdk/frameworks/raylib/lib` and writes
  `raylib-playos-gl43.pc` (`-lraylib-gl43 -lm`, Cflags `-I... -DGRAPHICS_API_OPENGL_43`);
  `raylib-playos.pc` stays ES3 (`-lraylib -lm`, Cflags unchanged). `smoke.sh` validates
  both framework pcs/libs plus the S57 core/raw checks (green); all 17 raylib samples
  build device+desktop via the SDK (0 failures); host `playos-shell` build + ctest 7/7
  (including `shader_compat`). Added test-only `playos-refdistro/tests/raylib_gl43_probe.c`
  (never installed); built through SDK pkg-config
  (`PKG_CONFIG_LIBDIR=$SDK/pkgconfig PKG_CONFIG_PATH=$SDK/frameworks/raylib/pkgconfig`),
  NEEDED `libraylib-gl43.so.600`, `libplayos.so.0`, `libc.so`.
- **Ally verification (probe built via SDK, launched as
  `com.playos.test.raylib-gl43` under uid 1001/sandbox):**
  - logs: `Platform backend: PLAYOS (Wayland + EGL/OpenGL 4.3)`,
    `PLATFORM: PLAYOS: GPU: AMD / AMD Radeon Graphics (radeonsi, phoenix, ACO,
    DRM 3.61, 6.12.103) / OpenGL 4.6 (Core Profile) Mesa 26.1.6`,
    `PROBE: raylib=6.0 rlVersion=RL_OPENGL_43`, native `#version 330` shader compiled
    (`shader=ok id=6`), `PROBE: PASS rlVersion=RL_OPENGL_43 frames=120 fps=55.79`;
    **no** `translated GLSL 330 -> GLSL ES 3.00` line; screenshot captured
    (`/tmp/s58-gl43-sdk.png`, 1920x1080 pattern); `games terminate` exited
    `code=0 signal=0`.
  - ES3 regression on the final SDK ES3 lib: `RL_OPENGL_ES_30`, both `#version 330`
    shaders logged `translated GLSL 330 -> GLSL ES 3.00 (PlayOS)`, `ES3PROBE: PASS
    frames=60`, clean exit 0; `cel-shading` rendered on GLES 3.2.
  - The probe's `libraylib-gl43.so.600` was staged in the temporary game payload
    (game-local RPATH) because the Ally still boots the pre-S58 image; both rebuilt
    dev/production images contain the system library for the next update.
- **Traps recorded:** GLAD's bundled khrplatform claims `__khrplatform_h_` but omits
  `KHRONOS_APIENTRY` (define before EGL include); GL entry points must be loaded before
  `platform_set_render_size()`; GL43 raylib links no `libGL`/`libGLESv2`.
- **Docs/host notes:** `playos-tools/docs/sdk.md` variant table, pkg-config/CMake
  recipes and limits; `architecture.md` §10, Sprint 54 scope note, Sprint 58 review
  updates; memory-map gotcha/recipe and STATUS updated; `PLAYOS_SHELL_COMMIT` and
  `PLAYOS_SPEC_COMMIT` bumped in `versions.lock`. `tools/check-sprints.sh`,
  `playos-memorymap/tools/check-map.sh` and `mdbook build` pass. QEMU/softpipe GL43 was
  optional and is not claimed.
