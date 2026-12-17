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

**Status:** 🟡 Specified (2026-12-16) — implementation not started.

**Sequencing:** Implements decision 4 of [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md).
Depends on [Sprint 55](Sprint-55.md) (desktop GL in image), [Sprint 57](Sprint-57.md) (SDK
framework layout) and is compatible with [Sprint 54](Sprint-54.md) (ES3-only shader translation).
Touches `playos-shell` (vendored raylib backend/CMake), `playos-refdistro` (wrapper/package,
install both libs), `playos-tools` (SDK framework export/pkg-config/docs) and `playos-spec`.
No shell source, compositor, platform-api or sample functional changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-shell playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md),
`playos-shell/external/raylib/src/platforms/rcore_playos.c`,
`playos-shell/external/raylib/src/rlgl.h` (`rlLoadShader`, `rlLoadExtensions`,
`GRAPHICS_API_OPENGL_43`, glGetVersion),
`playos-shell/external/raylib/cmake/LibraryConfigurations.cmake`
(`PLATFORM "PlayOS"`, `OPENGL_VERSION` mapping),
`playos-refdistro/src/playos-raylib/CMakeLists.txt`,
`playos-refdistro/br2-external/package/playos-raylib/playos-raylib.mk`,
`playos-shell/CMakeLists.txt`, and Sprint 54/57 specs.

### State of the world (condensed — still authoritative)

- There is exactly one raylib source tree: `playos-shell/external/raylib`; the image wrapper
  `playos-refdistro/src/playos-raylib/CMakeLists.txt` builds it via
  `PLAYOS_RAYLIB_SOURCE_DIR` and forces `PLATFORM "PlayOS"` + `OPENGL_VERSION "ES 3.0"`.
  `playos-shell/CMakeLists.txt` also builds the shell's raylib as PlayOS + ES 3.0.
- `cmake/LibraryConfigurations.cmake` PlayOS branch sets `PLATFORM_CPP "PLATFORM_PLAYOS"` and
  `GRAPHICS "GRAPHICS_API_OPENGL_ES3"`, links Wayland/EGL/GLESv2; the generic
  `OPENGL_VERSION` mapping later recognizes `"4.3"` → `GRAPHICS_API_OPENGL_43` (and warns
  when overriding the platform suggestion). `CompileDefinitions.cmake` exports
  `PLATFORM_PLAYOS` and the selected `GRAPHICS_API_*` as PUBLIC definitions.
- `rcore_playos.c` is ES-only today: includes `<GLES3/gl3.h>`/`<GLES2/gl2.h>` (lines ~52-56),
  calls `eglBindAPI(EGL_OPENGL_ES_API)` (~981), chooses `EGL_OPENGL_ES3_BIT`/`ES2_BIT` (~993),
  creates context with `EGL_CONTEXT_CLIENT_VERSION` 3/2 (~1005), calls
  `rlLoadExtensions(eglGetProcAddress)` (~1048), and logs `GLES` via `glGetString` (~1051-1054).
  It owns the fullscreen `xdg_toplevel`, lifecycle/input/vsync loop.
- `rlgl.h` supports `GRAPHICS_API_OPENGL_43` using GLAD (`gladLoadGL` from the caller's
  loader) and `glGetVersion` returns `RL_OPENGL_43`; raylib's own maximum is GL 4.3 core
  (not 4.6). Desktop GLSL `#version 330` compiles natively in a desktop GL context.
- Sprint 54 adds `playos_shader_compat.h` called in `rlLoadShader()` only under
  `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`; in the GL43 build that guard is false, so
  native `#version 330` passes through uncompiled-transformed (verify this stays true).
- Current image rootfs installs `/usr/lib/libraylib.so.600` (SOVERSION 600, VERSION 6.0.0)
  via the `playos-raylib` Buildroot package; samples and the shell link/use it. The SDK
  framework (Sprint 57) exports headers/libs/pkg-config under `sdk/frameworks/raylib/`.
- Sprint 55 enables desktop GL 4.6 + GLVND/libGL in the image; EGL desktop contexts require
  `eglBindAPI(EGL_OPENGL_API)`, an `EGL_OPENGL_BIT` config, and `EGL_CONTEXT_MAJOR_VERSION`/
  `MINOR_VERSION` + `EGL_CONTEXT_OPENGL_PROFILE_MASK` core attributes via `EGL_KHR_create_context`.
  `eglGetProcAddress` works for GLAD loading in both ES and desktop GL EGL contexts.
- `playos-refdistro` wrapper/package builds one shared lib into staging/target; the shell
  build must remain ES3 and unchanged. SDK `smoke.sh` verifies raylib samples build/install.

### Gotchas that will cost hours

- **Do not change the default ES3 library's ABI or SONAME.** `libraylib.so.600` must keep
  its exported symbol set and behavior; the GL43 variant is a *separate* library/SONAME
  (`libraylib-gl43.so.600`) installed alongside it. Compare `nm -D` before/after.
- **Do not edit two raylib copies.** Only `playos-shell/external/raylib` is source of truth;
  the refdistro wrapper builds it. Changes to LibraryConfigurations/rcore_playos must not
  change host/desktop or Android/DRM branches; guard under `PLATFORM_PLAYOS` + GL43 option.
- **Use EGL, not GLX.** Desktop GL context comes from the existing EGL display and
  `wl_egl_window`; no X11/GLX dependency in the raylib backend. Request 4.3 core, not ES.
- **GLAD loader.** For `GRAPHICS_API_OPENGL_43`, `rlgl.h` uses GLAD's desktop GL loader; make
  sure `rlLoadExtensions(eglGetProcAddress)` is called and the GL function pointer table is
  populated before any `gl*` call (including the startup `glGetString` logging). Include the
  right GL headers only in the desktop branch; don't accidentally include GLES headers in a
  GL43 TU.
- **`rlGetVersion()` branches in rcore_playos must not request ES bits in GL43.** Audit
  every `GRAPHICS_API_OPENGL_ES*`/`RL_OPENGL_ES_*` use in `rcore_playos.c` and the CMake
  link libraries.
- **Sprint 54 guard.** Confirm `playos_shader_compat.h`/translation is compiled only under
  `GRAPHICS_API_OPENGL_ES3`; the GL43 library must compile native `#version 330` without
  logging `translated GLSL 330 -> GLSL ES 3.00`.
- **Raylib max is 4.3.** Do not advertise GL 4.6 through raylib; document 4.3 core as the
  framework ceiling and 4.6 as the image driver API for custom engines.
- **pkg-config names must be unambiguous.** Existing `raylib-playos.pc` stays ES3
  (`-lraylib`); new `raylib-playos-gl43.pc` must link `-lraylib-gl43`; check
  `--cflags/--libs` and `readelf -d` on linked binaries.
- **Device runtime library presence.** Both libraries must be installed in the Ally image
  `/usr/lib` (and production), not only in the SDK; otherwise GL43-linked games fail at
  runtime after deployment. Rebuild `playos-raylib` package and rootfs.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 58 — Raylib Framework Variants (GLES 3.0 default and Desktop
OpenGL 4.3).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-58.md — the complete,
agent-ready spec. Also read ADR-0020, playos-shell/external/raylib/src/platforms/rcore_playos.c,
rlgl.h (GRAPHICS_API_OPENGL_43, rlLoadExtensions, rlGetVersion),
cmake/LibraryConfigurations.cmake, playos-refdistro/src/playos-raylib/CMakeLists.txt,
br2-external/package/playos-raylib/playos-raylib.mk, and Sprint 54/57 docs.

WORK ISOLATED: modify the single vendored raylib source in playos-shell, the refdistro
wrapper/package, playos-tools SDK framework export/pkg-config/docs and playos-spec. Do not
change shell screens, compositor, platform-api or sample behavior. Close-out task S58-T6 is
coordinator-owned — do NOT do it.

DELIVERABLE: a compile-time PlayOS raylib GL43 backend option (EGL_OPENGL_API + 4.3 core +
GLAD loading) building libraylib-gl43.so.600 alongside unchanged libraylib.so.600; both
installed in Ally image rootfs and SDK framework with distinct pkg-config files; device test
on the Ally showing GL43 variant reports RL_OPENGL_43 / GL >= 4.3, compiles native GLSL 330
with no Sprint 54 translation, renders at 1080p/60fps, while ES3 variant (including Sprint 54
GLSL 330 translation) and existing samples remain green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-shell
log --oneline -3; audit rcore_playos.c CMake/headers for all ES assumptions. Commit per
repo/task. Build host shell tests, rebuild playos-raylib + rootfs, export SDK, and verify on
the Ally with screenshots/logs and ABI symbol comparisons before finishing.
```

---

## Decisions locked

1. **Default ES3 library stays unchanged.** `libraylib.so.600` remains built with
   `PLATFORM_PLAYOS` + `GRAPHICS_API_OPENGL_ES3`; shell, existing samples and `raylib-playos.pc`
   keep working with no ABI/behavior change; Sprint 54's GLSL 330 translation stays active
   only in this variant.
2. **Add `libraylib-gl43.so.600`.** Same vendored source, built with a distinct CMake option
   (e.g. `PLAYOS_RAYLIB_GL=gl43` / `OPENGL_VERSION "4.3"` supported on PlayOS) and output
   name/SONAME `libraylib-gl43.so.600`; installed in image rootfs `/usr/lib` (dev +
   production) and exported under SDK framework with `raylib-playos-gl43.pc` (`-lraylib-gl43`).
   Existing `raylib-playos.pc` stays ES3 (`-lraylib`).
3. **PlayOS desktop-GL backend is compile-time, not runtime.** `rcore_playos.c`/CMake choose
   ES3 or desktop GL43 at build time via `GRAPHICS_API_OPENGL_43`; runtime EGL setup selects
   `EGL_OPENGL_API` + `EGL_OPENGL_BIT` + 4.3 core context attrs, uses `eglGetProcAddress` for
   `rlLoadExtensions`, and preserves the existing Wayland surface/fullscreen/lifecycle/input/
   vsync behavior. No GLX/X11 dependency.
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

---

## Design

### Backend conditional (`rcore_playos.c`)

```c
#if defined(GRAPHICS_API_OPENGL_43)
    /* desktop GL headers provided by rlgl/GLAD path; do not include GLES headers */
    eglBindAPI(EGL_OPENGL_API);
    /* config: EGL_RENDERABLE_TYPE = EGL_OPENGL_BIT, color/depth attrs */
    /* context attrs: EGL_CONTEXT_MAJOR_VERSION 4, EGL_CONTEXT_MINOR_VERSION 3,
       EGL_CONTEXT_OPENGL_PROFILE_MASK = EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
       EGL_CONTEXT_OPENGL_DEBUG (optional) */
#else
    /* existing ES3/ES2 path unchanged */
#endif
```

- Load GL functions via `rlLoadExtensions((rlglLoadProc)eglGetProcAddress)` / `gladLoadGL`
  before any GL call; log `GPU: ... / OpenGL <version>` (distinct from `GLES`) or keep a
  clearly readable renderer line.
- Keep `wl_egl_window` creation, `eglSwapInterval`, fullscreen surface, lifecycle and input
  bridge unchanged.

### CMake / packaging

- `LibraryConfigurations.cmake` PlayOS branch: honor an explicit desktop GL option (map to
  `GRAPHICS_API_OPENGL_43`, link the desktop GL dispatch library instead of GLESv2 while
  keeping EGL/Wayland; validate lib names on Buildroot sysroot) while default remains ES3.
- `playos-refdistro/src/playos-raylib/CMakeLists.txt`: accept `PLAYOS_RAYLIB_GL=es3|gl43`;
  set output name/SOVERSION per variant (`raylib` vs `raylib-gl43`, SOVERSION 600); keep
  existing defaults for callers building the shell/ES3.
- Buildroot `playos-raylib.mk`: build/install both variants (ES3 first, unchanged symbols;
  GL43 second with distinct lib); staging installs both + headers; target rootfs installs
  both; production debug sweep remains clean.
- SDK `export-sdk.sh`/framework: export both shared libs + `raylib-playos.pc` (ES3) and
  `raylib-playos-gl43.pc`; verify desktop framework build unaffected.

### Verification

- Build a temporary SDK test (or minimal sample variant) with `raylib-playos-gl43.pc` that
  prints `rlGetVersion()` / `glGetString(GL_VERSION/GL_RENDERER)`, loads a native `#version 330`
  shader (from an upstream raylib `glsl330` example), asserts non-default valid shader,
  renders frames/screenshot, checks FPS; confirm no `translated GLSL 330 -> GLSL ES 3.00` log
  from this variant.
- Re-run ES3 variant test with a `#version 330` shader to confirm Sprint 54 translation log
  and rendering still work, and an existing ES3 sample (`cel-shading`/`fog`) regression.
- ABI gate: `nm -D`/`readelf -d` on ES3 `libraylib.so.600` before/after identical exports;
  GL43 lib has distinct SONAME and expected NEEDED (`libEGL`, desktop GL dispatch, Wayland,
  `libplayos`).
- Both libs exist in `output/ally/target/usr/lib` and in image squashfs after rebuild.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Add compile-time desktop GL43 support to vendored raylib (`rcore_playos.c`, `cmake/LibraryConfigurations.cmake`, any `rlgl`/header guards); keep ES3 path and all other platforms unchanged; host build/tests green |
| `playos-refdistro` | Wrapper CMake builds ES3 + GL43 variants with distinct output names/SONAMEs; Buildroot package builds/installs both to staging/rootfs; update package comments/docs; rebuild + verify image |
| `playos-tools` | SDK framework export includes GL43 lib + `raylib-playos-gl43.pc`; update `docs/sdk.md` variant selection table and limits |
| `playos-spec` | This sprint; architecture §10 note; Result at close-out; note Sprint 54 scope remains ES3 variant |
| `playos-memorymap` | Close-out note on raylib variants/pkg-config/SONAMEs |

No changes to `playos-compositor`, `playos-init`, `playos-platform-api`, `playos-runtime`,
`playos-samples` (functional behavior), or Mesa/Buildroot graphics config (Sprint 55).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S58-T1 | Add PlayOS desktop GL43 compile-time branch to vendored raylib: CMake option/mapping, `rcore_playos.c` EGL desktop context (EGL_OPENGL_API, EGL_OPENGL_BIT, 4.3 core attrs), GLAD loading, GL headers/link libs; leave ES3 path unchanged | `playos-shell` | not started |
| S58-T2 | Build/package both variants: wrapper CMake builds `libraylib.so.600` (ES3) and `libraylib-gl43.so.600` (GL43), install staging/rootfs in image package; verify build for ally dev/production | `playos-refdistro` | not started |
| S58-T3 | Export GL43 framework in SDK: both libs/headers under framework, add `raylib-playos-gl43.pc`, keep `raylib-playos.pc` ES3; update export script and docs wording | `playos-tools`, `playos-refdistro` | not started |
| S58-T4 | Device + host verification: host shell build/ctest; `nm -D` ES3 ABI unchanged; GL43 SDK test on Ally (RL_OPENGL_43, GL>=4.3, native GLSL330 no translation log, screenshot, FPS); ES3 Sprint54 translated shader + existing sample regression; both libs in rootfs | `playos-shell`, `playos-refdistro` | not started |
| S58-T5 | Update docs/specs: architecture §10 variant note, SDK docs variant selection/limits (raylib 4.3 cap), Sprint 54 scope note, memory-map gotcha entries | `playos-tools`, `playos-spec`, `playos-memorymap` | not started |
| S58-T6 | Close-out: Result with ABI/device evidence, `PLAYOS_SHELL_COMMIT` pin bump, roadmap/STATUS, `check-sprints.sh` + `mdbook build` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `rcore_playos.c`/cmake build a PlayOS desktop GL43 raylib variant with EGL desktop GL
   (`EGL_OPENGL_API`, core 4.3 context) and GLAD loading, while the ES3 variant's ABI
   (`nm -D` exports), SONAME and behavior remain unchanged; all other platforms and the host
   desktop build are unaffected.
2. `output/ally/target/usr/lib` (and dev + production images) contain both
   `libraylib.so.600` and `libraylib-gl43.so.600`; `readelf -d` shows distinct SONAMEs and
   expected NEEDED libraries for each.
3. SDK framework exposes both libraries with `raylib-playos.pc` (`-lraylib`, ES3) and
   `raylib-playos-gl43.pc` (`-lraylib-gl43`, GL43); docs show how to choose each.
4. On the Ally, an SDK-built GL43 test reports `rlGetVersion() == RL_OPENGL_43` (and GL
   version ≥ 4.3 from `glGetString`), compiles/renders a native `#version 330` shader with no
   Sprint 54 translation log, returns a valid non-default shader, renders the expected output
   (screenshot) at 1080p with recorded FPS; the ES3 variant still translates `#version 330`
   shaders per Sprint 54 and existing ES3 samples remain green.
5. No second raylib source tree; no shell/compositor/platform-api/sample functional changes;
   desktop SDK profile still builds/tests.
6. Results/docs updated; `playos-shell` host tests/build green; `PLAYOS_SHELL_COMMIT` bumped
   if vendored raylib changed; `tools/check-sprints.sh` clean; `mdbook build` succeeds.

---

## Test Strategy

- **Host:** build `playos-shell` (`cmake -B build -DBUILD_TESTS=ON && ctest`); compile-check
  vendored raylib ES3 and GL43 configurations; `nm -D`/`readelf` ABI comparisons.
- **Static:** verify GL43 translation guard inactive (grep/compile symbols), no GLES headers
  in GL43 TU, no GLX/X11 linkage in backend.
- **Device (ROG Ally):** GL43 SDK test with native GLSL330 shader + screenshot/FPS/orchestration
  logs; ES3 sample regression + Sprint 54 translation; shell still renders; both libs in
  rootfs; sandboxed uid-1001 launch.
- **QEMU/emulator:** existing ES3 smoke; optional GL43 check if softpipe/EGL desktop GL
  supports required context/version, otherwise record not claimed.
- **Specs/docs:** `check-sprints.sh`, `mdbook build`.

---

## Risks

| Risk | Mitigation |
|---|---|
| GLAD/desktop-GL symbol loading fails via `eglGetProcAddress` or wrong header inclusion/order | Audit `rlgl.h` GL43/GLAD path; load extensions before any GL call; test on Ally; keep ES3 path untouched |
| EGL config/context attributes differ on Mesa/GLVND; 4.3 core request fails | Use `EGL_KHR_create_context` attributes explicitly; log EGL errors; fall back/verify with `eglGetConfigAttrib`; document exact needed attrs |
| ES3 ABI/symbols accidentally change due to shared CMake edits | Build both separately, compare `nm -D`/`readelf -d`, keep default values identical; CI/host regression |
| Distinct SONAME/lib name causes runtime load failure for deployed games | Install both libs in image `usr/lib`; verify `readelf -d`; rebuild rootfs + SDK; deploy test game |
| Sprint 54 translation accidentally compiled/active in GL43 | Guard remains `defined(GRAPHICS_API_OPENGL_ES3)`; grep/compile checks; assertion in device test (no translation log) |
| pkg-config selection ambiguity (`raylib-playos.pc` vs gl43) | Separate names, explicit `-lraylib`/`-lraylib-gl43`, verification of `--libs` in smoke/docs |
| Dev/production image or SDK export misses one variant | Buildroot package installs both to staging+target; export script copies both; check image squashfs and SDK inventory |

---

## Result

**Closed:** TBD at close-out.
