# Sprint 54 — Raylib GLSL 330 Shader Compatibility on GLES 3.0

**Goal:** Let PlayOS games built with the SDK load upstream desktop GLSL 330
vertex/fragment shaders unchanged on the existing EGL/GLES 3.0 raylib backend. A
compile-time compatibility layer in the vendored PlayOS raylib translates
`#version 330` / `#version 330 core` shader source to GLSL ES 3.00 before
compilation, while native `#version 300 es` shaders pass through untouched.

**Primary outcome:** on the ROG Ally, a game using `#version 330` shaders
(including an unmodified raylib example shader pair) loads, compiles and renders
correctly through the existing `libraylib.so.600` with a clear translation log;
existing ES 3.00 shaders and the SDK ABI are unchanged; there is no second GL
backend, no new SDK profile, no Mesa/rootfs graphics change.

**Status:** ✅ Done (2026-12-17) — implemented, verified on the Ally and in the emulator; T1–T8 complete.

**Scope note (Sprint 58):** this compatibility layer remains specific to the ES3 raylib
variant (`libraylib.so.600`, `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`). The desktop
GL 4.3 variant (`libraylib-gl43.so.600`, `raylib-playos-gl43.pc`) compiles native desktop
GLSL 330 on a desktop GL context without translation.

**Sequencing:** builds on [Sprint 5.5](Sprint-5.5.md) (custom Wayland/EGL raylib
backend), [Sprint 15](Sprint-15.md) (SDK) and
[ADR-0006](../adr/ADR-0006-ui-framework.md). Touches `playos-shell` (vendored
raylib + host tests), `playos-tools` (SDK docs), `playos-spec` (this sprint and
graphics-stack note) and `playos-refdistro` (package rebuild/pin close-out). No
changes to `playos-compositor`, `playos-init`, `playos-platform-api`,
`playos-runtime`, Mesa/Buildroot graphics options or any shipped sample.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-shell playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, [architecture.md](../architecture.md)
§10 Graphics Stack, [ADR-0006](../adr/ADR-0006-ui-framework.md), the PlayOS
raylib backend `playos-shell/external/raylib/src/platforms/rcore_playos.c`,
`playos-shell/external/raylib/src/rlgl.h` (`rlLoadShader`,
`rlLoadShaderProgram`), `playos-shell/external/raylib/src/rcore.c`
(`LoadShader`, `LoadShaderFromMemory`), and
`playos-refdistro/scripts/export-sdk.sh`.

### State of the world (condensed — still authoritative)

- PlayOS builds raylib with `PLATFORM "PlayOS"` and `OPENGL_VERSION "ES 3.0"`
  in both `playos-shell/CMakeLists.txt:117` and
  `playos-refdistro/src/playos-raylib/CMakeLists.txt:74`. There is exactly one
  raylib source tree in the workspace: `playos-shell/external/raylib`; the
  image package `playos-refdistro/src/playos-raylib` is a wrapper that builds
  it via `PLAYOS_RAYLIB_SOURCE_DIR`, so edit only the shell tree. The custom
  backend `rcore_playos.c` binds `EGL_OPENGL_ES_API` and requires an ES3
  context (`rlGetVersion() == RL_OPENGL_ES_30`); the SDK ships this same
  raylib as `libraylib.so.600` (`VERSION 6.0.0`, `SOVERSION 600`), and the
  image installs it under `/usr/lib`. `PLATFORM_PLAYOS` and
  `GRAPHICS_API_OPENGL_ES3` reach both header and library compiles as PUBLIC
  compile definitions (`cmake/CompileDefinitions.cmake`), and `rlgl.h` makes
  `GRAPHICS_API_OPENGL_ES3` imply `GRAPHICS_API_OPENGL_ES2`, so a guard on
  `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3` is active exactly for the PlayOS
  ES3 build and never for desktop/native GL33.
- Every public raylib shader load funnels through one compile function:
  `LoadShader()` (`rcore.c:1238`) → `LoadShaderFromMemory()` (`rcore.c:1259`)
  → `rlLoadShaderProgram()` (`rlgl.h:4265`) → `rlLoadShader()`
  (`rlgl.h:4199`). `rlLoadShader()` is the single hook point for source-level
  translation. Raylib's own default shaders are compiled through the same
  function but already start with `#version 300 es` (see `rlgl.h:4995`).
- Raylib loads shader files with `LoadFileText()`; `rlLoadShader()` passes the
  caller's string directly to `glShaderSource()` and compiles it. A translated
  copy must be freed after `glShaderSource()` (GL copies the source strings).
- raylib's `LoadShaderFromMemory()` falls back to the default shader when
  compilation fails (with a warning log), so a verification test must assert
  the shader is valid / not the default shader, not merely that the app started.
- The PlayOS SDK desktop profile builds the same raylib source with the
  **desktop** backend, not `PLATFORM_PLAYOS` — the compatibility layer must be
  guarded by `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3` so desktop builds
  still compile native desktop GLSL 330 as before.
- `playos-shell` host tests live under `tests/` and are registered under
  `if(BUILD_TESTS)` in `playos-shell/CMakeLists.txt` (existing targets:
  `test_library_view`, `test_theme`, `test_timezone`, `test_settings`,
  `test_gallery`, `test_update_flow`; the suite adds `-UNDEBUG` because Release
  builds define `NDEBUG`). A pure-C shader-translator test fits the same
  pattern with no GL/raylib link dependency.
- Existing samples `cel-shading`, `fog` and `spotlight` already use hand-written
  `#version 300 es` shaders; upstream raylib examples and ports such as
  STRIBUN ship desktop `glsl330` shaders (STRIBUN also has `-100` variants).
  The SDK currently has no documented shader-version compatibility rule.
- Device verification needs the updated shared `libraylib.so.600` in the rootfs
  (not just the SDK copy) because games load `/usr/lib/libraylib.so.600` at
  runtime. Rebuild the `playos-raylib` package/rootfs and apply a dev update
  (or test in QEMU) as needed; the SDK device build alone does not swap the
  device's runtime library.
- The active Ally is reachable at `192.168.0.115` (Player 1/default profile);
  device images use the dev update path (`playos-dev update --from-squashfs`).

### Gotchas that will cost hours

- **Do not add a second GL backend here.** This sprint keeps EGL +
  OpenGL ES 3.0 and one `libraylib.so.600`; a desktop GL 3.3 context/library is
  explicitly out of scope (separate sprint if ever needed).
- **`#version` placement matters.** GLSL requires `#version` to be the first
  non-whitespace/non-comment token; handle a leading UTF-8 BOM, `//` and
  `/* … */` comments, and CRLF line endings. Do not translate a version token
  that appears inside a comment or string.
- **Preserve line numbers.** Injecting precision declarations shifts lines;
  emit `#line <original body line>` after the inserted lines so ES compiler
  errors still point at the original shader line.
- **ES fragment precision.** Desktop GLSL 330 has no precision qualifiers;
  GLSL ES needs default float precision declarations. Inject
  `precision highp float;` and `precision highp int;` after `#version 300 es`
  (verify on the Ally's RadeonSI; a shader may still override precision later).
- **Only translate the exact supported versions.** Accept `#version 330` and
  `#version 330 core`; leave `#version 100`, `#version 300 es`, `#version 330
  compatibility`, newer desktop versions and missing/other versions untouched
  (the ES compiler then reports its normal error). Only vertex/fragment shaders
  are in scope.
- **Ownership and cleanup.** The translator returns a newly allocated copy;
  keep the original untouched; free the translated buffer after
  `glShaderSource()`/compile. On allocation failure, fall back to the original
  source and log, never crash or double-free.
- **Raylib fallback hides failures.** `LoadShaderFromMemory()` returns the
  default shader on compile failure; tests/verification must check
  `IsShaderValid`/shader id against `rlGetShaderIdDefault()` and the compile
  log, not only that the app did not crash.
- **Desktop SDK must not change.** Guard the hook on
  `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`; the SDK desktop profile (and
  native GL33 users) must keep compiling desktop GLSL 330 natively.
- **Runtime vs SDK library.** Rebuilding the SDK updates `sdk/lib/libraylib.so`
  for linking, but the device still loads its rootfs `/usr/lib/libraylib.so.600`;
  rebuild `playos-raylib` + rootfs and update the device (or QEMU) before
  claiming on-device verification.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 54 — Raylib GLSL 330 Shader Compatibility on GLES 3.0.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-54.md — the complete,
agent-ready spec. Also read playos-spec/src/architecture.md §10, ADR-0006,
playos-shell/external/raylib/src/platforms/rcore_playos.c, rlgl.h (rlLoadShader /
rlLoadShaderProgram), rcore.c (LoadShader / LoadShaderFromMemory), and
playos-refdistro/scripts/export-sdk.sh.

WORK ISOLATED: implement in playos-shell (vendored raylib + host test), then update
playos-tools docs and playos-spec notes; playos-refdistro only for package/SDK rebuild and pin
bump. Do not touch playos-init, playos-compositor, playos-platform-api, Mesa/Buildroot graphics
config or shipped samples. The close-out task S54-T8 is coordinator-owned — do NOT do it.

DELIVERABLE: a GL-free C99 shader compatibility header in vendored raylib that translates
#version 330 / 330 core vertex/fragment shaders to GLSL ES 3.00 (precision + #line) and is
called only from rlLoadShader() under PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3; a host CTest
shader_compat; SDK raylib rebuilt and SDK docs updated; device verification with a real GLSL 330
shader pair on the Ally showing translation logs and correct rendering; no API/ABI/SDK-profile
changes.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-shell
log --oneline -3, then read rlLoadShader() in rlgl.h. Commit per repo/task. Run
`cmake -B build -DBUILD_TESTS=ON && cmake --build build && ctest --test-dir build` in
playos-shell, rebuild playos-raylib + export-sdk, and run the device check before finishing.
```

---

## Decisions locked

1. **Keep EGL + GLES 3.0 and one raylib library.** `OPENGL_VERSION "ES 3.0"`
   and `libraylib.so.600` stay as they are; no desktop GL 3.3 backend, no second
   raylib build/SONAME, no Mesa/Buildroot graphics changes.
2. **Translate shader source, not context semantics.** Support desktop GLSL 330
   vertex/fragment source by rewriting the version/precision header to GLSL ES
   3.00 before compilation; do not attempt a full GLSL compiler or semantic
   interpreter.
3. **Single hook point: `rlLoadShader()`.** Add the compatibility call in
   `playos-shell/external/raylib/src/rlgl.h` inside `rlLoadShader()`, guarded
   by `#if defined(PLATFORM_PLAYOS) && defined(GRAPHICS_API_OPENGL_ES3)`.
   All public raylib paths (`LoadShader`, `LoadShaderFromMemory`,
   `rlLoadShaderProgram`) converge there; raylib default shaders are already
   `#version 300 es` and pass through untouched.
4. **Standalone GL-free header.** Put the translator in a C99 header
   `playos-shell/external/raylib/src/playos_shader_compat.h` (no GL/raylib
   include dependencies; configurable allocator macros
   `PLAYOS_SHADER_MALLOC` / `PLAYOS_SHADER_FREE`, defaulting to
   `malloc`/`free`) so `playos-shell/tests/test_shader_compat.c` can include it
   without linking raylib/GL. Keep it internal — do not add a public
   `raylib.h` symbol or SDK API.
5. **Accepted versions:** exactly `#version 330` and `#version 330 core`
   (optional trailing comments/whitespace) for vertex and fragment shaders.
   Rewrite to `#version 300 es`, inject `precision highp float;` and
   `precision highp int;`, and emit `#line <body-start-line>` so original line
   numbers survive in compile diagnostics. `body-start-line` is the 1-based
   original line number of the first line after the `#version` line; leading
   trivia before `#version` (BOM/comments/blank lines) is consumed and not
   re-emitted, and the original version line including any trailing comment is
   replaced. A file ending after the `#version` line yields an empty body and
   still emits `#line <directive-line + 1>`. All other versions/profiles and
   non-vertex/fragment shader types return "no translation" (leave original
   source untouched).
6. **Minimal, honest translation.** Rewrite only the header; preserve comments,
   whitespace and body bytes after the version line. Unsupported desktop-only
   features (330 compatibility profile, geometry/tessellation/compute shaders,
   desktop-only extensions, fp64, anything ES 3.00 lacks) fail at normal ES
   compiler diagnostics with original line numbers; log a clear warning naming
   the source/line rather than inventing substitutions.
7. **Diagnostics:** the helper reports outcome via a status enum so "not a
   330 shader" is distinguishable from allocation failure. On successful
   translation log `SHADER: [ID n] translated GLSL 330 -> GLSL ES 3.00
   (PlayOS)` (include original line count or source context only if useful).
   On allocation failure log
   `SHADER: [ID n] GLSL 330 translation allocation failed; compiling original source`
   and compile the original source so the existing raylib fallback/error path
   still reports the failure; never crash.
8. **No ABI/API/SDK-profile change.** No new public header, symbol, pkg-config
   entry, build script flag, manifest field or sample change. Existing games keep
   `#define GLSL_VERSION 330` and their upstream `glsl330/` files; manifests
   stay `graphics: "gles3"`. The SDK gets the change by rebuilding
   `playos-raylib` and re-running `scripts/export-sdk.sh`.
9. **Document the compatibility contract** in `playos-tools/docs/sdk.md` and a
   short note in `playos-spec/src/architecture.md` §10: native `#version 300 es`
   is preferred; `330`/`330 core` vertex/fragment is accepted and translated;
   unsupported desktop-only features are listed.
10. **Verification is real, not just startup.** A host test proves the
    translator byte-for-byte rules; an on-device SDK test using an unmodified
    desktop GLSL 330 shader pair proves raylib compiles/renders it through the
    new runtime `libraylib.so.600`, and existing ES 3.00 samples still work.

---

## Design

### Shader compatibility helper

Header: `playos-shell/external/raylib/src/playos_shader_compat.h` (C99,
self-contained, no GL headers). Surface:

```c
typedef enum {
    PLAYOS_SHADER_COMPAT_NO_MATCH = 0,    /* not a supported GLSL 330 source */
    PLAYOS_SHADER_COMPAT_TRANSLATED = 1,  /* result is allocated; caller frees */
    PLAYOS_SHADER_COMPAT_OOM = -1         /* allocation failed; result is NULL */
} playos_shader_compat_status;

/* shader_type: PLAYOS_SHADER_VERTEX / PLAYOS_SHADER_FRAGMENT (1 / 2).
 * Returns a PLAYOS_SHADER_MALLOC'd GLSL ES 3.00 copy on TRANSLATED, else NULL.
 * If status is non-NULL it is always written with the outcome. NULL src or an
 * unknown shader type yields NO_MATCH without reading past src. */
char *playos_shader_compat_330(const char *src, int shader_type,
                               playos_shader_compat_status *status);
```

Allocator hooks: `#ifndef PLAYOS_SHADER_MALLOC` / `#ifndef PLAYOS_SHADER_FREE`
defaulting to `malloc` / `free`, so the host test can inject a failing
allocator before including the header.

Parsing rules:

- Skip an optional UTF-8 BOM, then whitespace and `//` / `/* … */` comments
  (including nested-looking comment text; comments are not nested). Abort as
  `NO_MATCH` on an unterminated block comment.
- Expect `#version`; parse the integer version and optional profile token.
- Match only version `330` with no profile or `core` (case-sensitive keywords;
  tolerate `\r\n` and trailing whitespace/comments). The entire original
  `#version` line, including its trailing comment and line ending, is consumed.
- Emit `#version 300 es\n`, `precision highp float;\n`,
  `precision highp int;\n`, `#line <first-body-line>\n`, followed by the
  original source bytes starting at the line after the `#version` line.
- `first-body-line` is the 1-based original line number of that next line
  (for example: directive on line 1 → `#line 2`; three leading comment lines
  before the directive on line 4 → `#line 5`).
- On no match return `NULL` with `NO_MATCH`; on allocation failure return
  `NULL` with `OOM`.
- Do not translate `#version 300 es`, `#version 100`, `#version 330
  compatibility` or unknown/malformed directives.

Include `playos_shader_compat.h` near the top of `rlgl.h` under the same
guard. Integration in `rlgl.h` inside `rlLoadShader(const char *code, int
type)`:

```c
#if defined(PLATFORM_PLAYOS) && defined(GRAPHICS_API_OPENGL_ES3)
    char *translated = NULL;
    if (type == GL_VERTEX_SHADER || type == GL_FRAGMENT_SHADER)
    {
        playos_shader_compat_status compatStatus = PLAYOS_SHADER_COMPAT_NO_MATCH;
        translated = playos_shader_compat_330(code,
            (type == GL_VERTEX_SHADER) ? PLAYOS_SHADER_VERTEX
                                       : PLAYOS_SHADER_FRAGMENT,
            &compatStatus);
        if (compatStatus == PLAYOS_SHADER_COMPAT_OOM)
        {
            TRACELOG(RL_LOG_WARNING, "SHADER: [ID %i] GLSL 330 translation allocation failed; compiling original source", shaderId);
        }
    }
    const char *source = translated ? translated : code;
#else
    const char *source = code;
#endif
    glShaderSource(shaderId, 1, &source, NULL);
    glCompileShader(shaderId);
    /* ... existing status/logging ... */
#if defined(PLATFORM_PLAYOS) && defined(GRAPHICS_API_OPENGL_ES3)
    if (translated != NULL)
    {
        TRACELOG(RL_LOG_INFO, "SHADER: [ID %i] translated GLSL 330 -> GLSL ES 3.00 (PlayOS)", shaderId);
        PLAYOS_SHADER_FREE(translated);
    }
#endif
```

Ensure the translation log appears only on successful translation (even if
compile later fails, the translated log plus compiler error is useful), and
that `translated` is freed on both the compile-success and compile-failure
paths (single return at the end of `rlLoadShader()`). Keep the translation
helper out of default-shader compilation by checking the source version only —
the default shader begins `#version 300 es`, so it returns `NULL`/`NO_MATCH`.

### Host test

`playos-shell/tests/test_shader_compat.c` includes `"playos_shader_compat.h"`
with `${CMAKE_CURRENT_SOURCE_DIR}/external/raylib/src` on its include path and
is registered in the `if(BUILD_TESTS)` block of `playos-shell/CMakeLists.txt`:

```cmake
add_executable(test_shader_compat tests/test_shader_compat.c)
target_include_directories(test_shader_compat PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/external/raylib/src)
target_compile_options(test_shader_compat PRIVATE -Wall -Wextra)
add_test(NAME shader_compat COMMAND test_shader_compat)
```

Add `test_shader_compat` to the existing `-UNDEBUG` foreach list. Cases:

- `#version 300 es` and `#version 100` are returned untouched (`NULL`).
- `#version 330` and `#version 330 core` translate; output starts with
  `#version 300 es\nprecision highp float;\nprecision highp int;\n#line …`.
- Leading whitespace, UTF-8 BOM, `//`/`/* … */` comments and CRLF before
  `#version` are accepted; `#version` inside a comment is not matched.
- Original body bytes are preserved verbatim, including comments and CRLF.
- Line numbering: a body on line N reports `#line N` (adjust for comments/
  blank lines before the directive); assert the emitted `#line` value.
- `#version 330 compatibility`, `#version 400`, missing `#version`, truncated
  comment, and empty input return `NULL` without reading past the buffer.
- Both shader types (vertex/fragment) produce precision declarations; free
  returned buffers; run under ASan/valgrind on the host when available.
- Outcome contract: unsupported input reports `NO_MATCH` with `NULL` result;
  a controllable failing allocator injected via `PLAYOS_SHADER_MALLOC` reports
  `OOM` with `NULL` result; `NULL` src and unknown `shader_type` report
  `NO_MATCH`; a directive ending the file yields `TRANSLATED` with empty body
  and `#line <directive-line + 1>`.

### SDK and device verification

- Rebuild `playos-raylib` in `output/ally`, regenerate the SDK with
  `scripts/export-sdk.sh output/ally`, and verify the real library
  `sdk/lib/libraylib.so.6.0.0` (the `libraylib.so.600` symlink is its
  SONAME) contains the new string/logging (symbols/NEEDED unchanged).
- Because games load `/usr/lib/libraylib.so.600` from the rootfs, rebuild the
  Ally rootfs and apply a dev update (or bring up QEMU with the updated rootfs)
  for the device check.
- Build a temporary SDK test program (not committed as a sample) from an
  unmodified upstream raylib GLSL 330 shader pair (e.g. upstream
  `shaders_cel_shading` `cel.vs`/`cel.fs`, or a minimal 330 textured/lighting
  shader), deploy it to `/data/games/<test-id>/`, and run it on the Ally.
  Confirm: shader compiles (`IsShaderValid`, not default), translation log
  lines, correct visual output (screenshot), and no FPS regression. Also run an
  existing ES 3.00 sample (`cel-shading` or `fog`) to confirm no regression.
- If an upstream 330 shader contains a construct Mesa ES rejects, record the
  exact error and whether it is a documented ES 3.00 limitation; do not extend
  the translator into a full GLSL compiler in this sprint.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Add `external/raylib/src/playos_shader_compat.h`; hook `rlLoadShader()` in `rlgl.h` behind `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`; add `tests/test_shader_compat.c` + CMake/CTest target. |
| `playos-tools` | Document GLSL 330 compatibility and supported/unsupported shader subset in `docs/sdk.md`. |
| `playos-spec` | This sprint; short shader-compatibility note in `architecture.md` §10 (and Result at close-out). |
| `playos-refdistro` | Rebuild `playos-raylib` package/rootfs for verification; bump the `PLAYOS_SHELL_COMMIT` pin in `versions.lock` at close-out if the shell tree changes. |
| `playos-memorymap` | Close-out only: STATUS/module note if the shader compatibility changes the SDK guidance. |

No changes to `playos-init`, `playos-compositor`, `playos-platform-api`,
`playos-runtime`, `playos-samples`, Mesa/Buildroot config, or the SDK build
scripts/API.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S54-T1 | Implement `playos_shader_compat.h` (C99, GL-free) with version/comment/precision/`#line` rules and allocator macros | `playos-shell` | done |
| S54-T2 | Add `tests/test_shader_compat.c` covering accepted/rejected versions, comments/BOM/CRLF, line numbers, preserve-body, malformed input; register under `BUILD_TESTS` + `-UNDEBUG` | `playos-shell` | done |
| S54-T3 | Hook `rlLoadShader()` in `rlgl.h` behind `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`; translate/free/log; verify default ES3 shaders untouched and desktop build unaffected | `playos-shell` | done |
| S54-T4 | Rebuild `playos-raylib` + rootfs and regenerate/verify the SDK library; prepare a dev update or QEMU rootfs for device check | `playos-refdistro` | done |
| S54-T5 | Update SDK developer docs (`playos-tools/docs/sdk.md`) and `playos-spec/src/architecture.md` §10 with compatibility contract and limits | `playos-tools`, `playos-spec` | done |
| S54-T6 | On-device/SDK verification with an unmodified GLSL 330 shader pair on the Ally: translation logs, valid shader, rendered output/screenshot, existing ES3 sample regression, FPS check | `playos-shell`, `playos-refdistro` | done |
| S54-T7 | Static/quality gate: host CTest all green, `-Wall -Wextra` clean, no public ABI/symbol changes (`nm`/`readelf`), translation-only guard grep, allocation/free check | `playos-shell` | done |
| S54-T8 | Close-out: result write-up with evidence, docs/STATUS/roadmap status, pins bumped, `check-sprints.sh` + `mdbook build` green | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos_shader_compat.h` is a standalone C99 helper with no GL/raylib
   dependency; it translates `#version 330` and `#version 330 core`
   vertex/fragment sources to `#version 300 es` + highp float/int precision +
   correct `#line`, leaving all other versions/profiles untouched.
2. Host `ctest` in `playos-shell` passes, including `shader_compat`; tests
   cover accepted/rejected versions, BOM/whitespace/comments/CRLF, body
   preservation, line numbering, malformed input, and buffer ownership/free.
3. On the Ally with the updated rootfs `libraylib.so.600`, an SDK-built test
   with an unmodified desktop GLSL 330 shader pair compiles (`IsShaderValid`,
   shader id not the default fallback), logs the translation, and renders the
   expected output (screenshot evidence); translation happens at load time
   only.
4. Native `#version 300 es` shaders (including raylib's default shaders and
   existing `cel-shading`/`fog`/`spotlight` samples) remain untranslated and
   render without regression; `#version 100` / other versions are unchanged.
5. The PlayOS context, raylib ABI and SDK surface are unchanged: no new
   `raylib.h` symbols/headers, no new pkg-config/build profile/manifest field,
   same `libraylib.so.600` NEEDED/ABI, desktop SDK and native GL 3.3 behavior
   unchanged, and the hook exists only under
   `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`.
6. No translation buffer leaks/double-frees (host ASan/valgrind if available;
   code review of the compile/error paths); allocation failure falls back
   safely to the original source.
7. SDK docs and architecture §10 describe: native ES 3.00 preferred,
   `330`/`330 core` vertex/fragment accepted, unsupported desktop-only features
   (330 compatibility, geometry/tessellation/compute, desktop-only extensions,
   fp64, anything ES 3.00 lacks) fail with normal compiler diagnostics and
   original line numbers.
8. No second GL backend, no Mesa/Buildroot graphics change, no shipped-sample
   or manifest change.
9. Spec Result section filled with host + device evidence; `SUMMARY.md` and
   roadmap updated; `tools/check-sprints.sh` is clean and `mdbook build`
   succeeds; `PLAYOS_SHELL_COMMIT` pin bumped if the shell tree changed.

---

## Test Strategy

- **Host (`ctest`):** `cmake -B build -DBUILD_TESTS=ON && cmake --build build
  && ctest --test-dir build --output-on-failure` in `playos-shell`; new
  `shader_compat` test plus existing shell tests; compile the translator test
  with `-Wall -Wextra -UNDEBUG`; optionally ASan/valgrind for the helper.
- **Static:** `nm -D`/`readelf` comparison of `libraylib.so.600` public exports
  before/after; grep guard that the hook is only in the PlayOS ES3 branch; zero
  warnings in touched files.
- **SDK:** rebuild `playos-raylib` + `export-sdk.sh`, verify the SDK library is
  updated and device build links unchanged.
- **Device (ROG Ally):** deploy the updated rootfs (dev update or QEMU) and a
  temporary SDK-built 330-shader test; verify translation log, valid shader,
  correct visual output screenshot, existing ES3 sample still working, and FPS.
  Physical visual comparison remains an owner-observed check where needed.
- **QEMU:** optional fallback for shader compilation if no Ally is available;
  the EGL/GLES3 path is what matters (host desktop GL33 uses a different raylib
  build and does not exercise the translator).

---

## Risks

| Risk | Mitigation |
|---|---|
| ES 3.00 compiler rejects constructs valid in desktop GLSL 330 (strict conversions/precision/desktop built-ins) | Keep translator to version/precision/`#line`; test representative upstream raylib 330 shaders; report exact compiler errors with original lines; document unsupported features; never claim full semantic compatibility |
| `#version` parsing edge cases (BOM/comments/CRLF/whitespace) | Lexer-style skip rules + exhaustive host tests; never scan inside comments/strings |
| Fragment precision or highp availability differences | Inject highp float/int and verify on Ally RadeonSI; allow source precision overrides after injection; fall back to documented limitation if a GPU rejects it |
| Translated buffer ownership leak/double-free | Single allocation, free immediately after `glShaderSource()`/compile, cover error path; host ASan/valgrind; allocation-failure fallback test |
| Raylib fallback to default shader masks a failed compile | Tests assert valid/non-default shader id and translation log; verification checks compiler output |
| Mixing default ES3 vertex shader with translated 330 fragment shader (`LoadShader(NULL, fs)`) | Both compile to ES 3.00; add a host/device case for NULL vertex path |
| Desktop SDK/host build regressions from the hook | Guard on `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`; compile desktop profile and verify native GLSL 330 unaffected |
| Device test blocked because runtime libraylib lives in rootfs | Rebuild `playos-raylib` + rootfs and apply dev update/QEMU; A/B rollback remains available; keep SDK rebuild separate from image update |
| Scope creep into full desktop GL/Vulkan or a GLSL compiler | Explicitly out of scope; a separate sprint is required for a GL 3.3 backend/SDK profile |
| Shader load-time cost/perf | Translation runs only at shader load; measure device FPS and keep no per-frame work |

---

## Result

**Closed:** 2026-12-17 on `playos-shell` `ca3a8fb` (S54 implementation), `playos-tools`
`74b0840` (SDK docs), `playos-refdistro` (`PLAYOS_SHELL_COMMIT` pin bump) and
`playos-spec` (this close-out).

- **Implementation shipped:** `playos-shell/external/raylib/src/playos_shader_compat.h`
  (C99, GL-free, header-only translator; `PLAYOS_SHADER_MALLOC`/`PLAYOS_SHADER_FREE`
  hooks; status enum separates NO_MATCH from OOM) and the guarded hook in
  `rlLoadShader()` (`rlgl.h`) under `PLATFORM_PLAYOS && GRAPHICS_API_OPENGL_ES3`. No second
  GL backend, no new public header/symbol, `libraylib.so.600` SONAME/NEEDED unchanged
  (`nm -D` shows no `shader_compat` export).
- **Host evidence:** `playos-shell` `cmake -B build -DBUILD_TESTS=ON && cmake --build build`
  clean; `ctest --test-dir build --output-on-failure` 7/7 passed including
  `shader_compat`; standalone test passes ASan/UBSan (`-Wall -Wextra -Werror`); desktop
  SDK raylib contains 0 translation strings (guard inactive outside PlayOS ES3).
- **Image/SDK evidence:** `make -C buildroot ... playos-raylib-rebuild` for `output/ally`
  and `output/emulator`; `strings` on target and `rootfs.squashfs` `usr/lib/libraylib.so.6.0.0`
  shows `SHADER: [ID %i] translated GLSL 330 -> GLSL ES 3.00 (PlayOS)` and the allocation
  failure line; `scripts/export-sdk.sh output/ally` refreshed the SDK (`libraylib.so.6.0.0`
  carries the same strings; desktop profile built).
- **Ally evidence (2026-12-16):** rebuilt `libraylib.so.6.0.0` (sha256 `ef552995…`) was
  bind-mounted over `/usr/lib/libraylib.so.6.0.0` on the Ally at 0.3.5 (mount removed after
  the test; device restored to its image library). A temporary SDK-built musl game using the
  unmodified upstream raylib `base.vs` + `grayscale.fs` GLSL 330 pair launched via the shell
  as uid 1001: log shows `OpenGL ES 3.2 Mesa 26.1.6`, renderer `AMD Radeon Graphics
  (radeonsi, phoenix, ACO)`, `toplevel configured: 1920x1080`, both shaders
  `translated GLSL 330 -> GLSL ES 3.00 (PlayOS)`, `S54_TEST: valid=1 shader_id=6
  default_id=3`, `S54_TEST: PASS frames=721` (~120 fps), screenshot
  `screenshots/playos-1797462985.142.png`. Existing `com.playos.sample-cel-shading` (native
  `#version 300 es`) loaded/compiled its shaders with no translation log and rendered
  (screenshot `playos-1797462994.685.png`).
- **Emulator evidence:** temporary device-profile musl game with the same shader pair run
  through `scripts/emulator-run.sh` on the rebuilt emulator image: init honoured autostart,
  manifest/exec checks passed, compositor added the game surface, game log shows both
  translations, `valid=1 shader_id=6 default_id=3`, `S54_TEST: PASS`, exit code 0.
- **Docs:** `playos-tools/docs/sdk.md` § Shader compatibility and
  `playos-spec/src/architecture.md` §10 describe preferred native ES 3.00, accepted/translated
  330/330 core, untouched other versions and the unsupported desktop-only feature list.
- **Parked / notes:** none for Sprint 54. The rebuilt Ally rootfs contains the updated
  library; the Ally itself still runs the 0.3.5 image until the next dev/update apply
  (on-device verification used the exact rebuilt library bind-mounted, then restored).
  `PLAYOS_SHELL_COMMIT` bumped in `playos-refdistro/versions.lock`; `playos-memorymap`
  STATUS updated.
