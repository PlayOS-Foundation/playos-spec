# Sprint 104 — SDL3 Framework Runtime in Buildroot and Target Images

**Goal:** Make SDL3 3.4.20 and the small runtime dependency stack that SDL3 games link against
(FreeType, libpng, libwebp, zstd, opus/opusfile, libunibreak) a supported, shared PlayOS framework in every
x86_64 target image, configured for PlayOS (Wayland + EGL/GL/GLES + ALSA, no X11/KMSDRM/PulseAudio/PipeWire/
DBus/HIDAPI/libdecor/libudev, virtual joystick enabled), so third-party SDL games can link them like
`libraylib.so.600` instead of bundling private copies.

**Primary outcome:** all five target images build with `libSDL3.so.0` and the dependency sonames present in
the target rootfs/squashfs, a recorded and bounded squashfs size delta, no X11/GLX/PulseAudio/PipeWire/libdecor/
libudev dependency in `libSDL3.so.0`, and an image assertion script that proves it from the built rootfs; QEMU
boot and the Ally dev-image boot remain green.

**Status:** 🟡 Specified (2026-12-25) — implementation not started.

**Sequencing:** Phase 1 of Lane O (framework work), first sprint. Phase 1 = S104 → S105 → S106; Phase 2 =
S107 → S108. S104 gates S105 (the SDK exports what the images contain) and S106 (the SDL3 build options the
bridge relies on). Independent of Lanes B/C/D/M/N and of S97–S100. Touches `playos-refdistro` (br2-external
package/defconfigs/image checks/docs) and close-out `playos-spec` + `playos-memorymap`. No C runtime application
code changes; the only non-Buildroot artifact is a host-side shell assertion script.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-refdistro/AGENTS.md`, this sprint,
[`../adr/ADR-0024-sdl3-framework.md`](../adr/ADR-0024-sdl3-framework.md), [`Sprint-84.md`](Sprint-84.md),
[`Sprint-57.md`](Sprint-57.md), `playos-refdistro/buildroot/package/sdl3/{Config.in,sdl3.mk}`,
`playos-refdistro/br2-external/configs/playos_{qemu_x86_64,emulator,intel_pc,ally,ally_production}_defconfig`,
one existing `playos-refdistro/br2-external/package/playos-*/` package (for the br2-external pattern),
`playos-refdistro/scripts/check-device-profile.sh`, `playos-refdistro/scripts/export-sdk.sh`,
`playos-tools/docs/sdk.md` + `graphics.md` (what the SDK will export next), `playos-memorymap/STATUS.md` and
`playos-memorymap/10-build-system.md`.

### State of the world (condensed — still authoritative)

- **Buildroot pin:** `versions.lock` `BUILDROOT_COMMIT=b13b064…` (2027.02-git). Upstream package `sdl3` is
  `SDL3_VERSION = 3.4.20` (`package/sdl3/sdl3.mk`), `SDL3_SOURCE = SDL3-3.4.20.tar.gz`.
- **Buildroot sdl3 config gates/options (`package/sdl3/Config.in`, `sdl3.mk`):**
  - `BR2_PACKAGE_SDL3` requires dynamic libs, threads, wchar — PlayOS musl satisfies this.
  - `BR2_PACKAGE_SDL3_WAYLAND` requires `wayland` + `libegl` + `SDL3_OPENGLES` and selects `libxkbcommon` +
    `wayland-protocols`.
  - `BR2_PACKAGE_SDL3_OPENGL` is gated on `BR2_PACKAGE_XORG7`/X11 (`"OpenGL (GLX)"`) — do **not** enable X11 to
    get desktop GL.
  - `sdl3.mk` hard-codes `-DSDL_DBUS=OFF -DSDL_HIDAPI=OFF -DSDL_PULSEAUDIO=OFF -DSDL_STATIC=ON -DSDL_VULKAN=OFF
    -DSDL_JOYSTICK_VIRTUAL=OFF`; sets `SDL_LIBUDEV=ON` whenever `BR2_PACKAGE_HAS_UDEV=y`; has **no** `SDL_ALSA`/
    `alsa-lib` dependency; sets `SDL_OPENGLES=ON` for `BR2_PACKAGE_SDL3_OPENGLES`.
- **Image today:** no SDL3 and none of `libfreetype`, `libpng16`, `libzstd`, `libwebp`, `libopus`,
  `libopusfile`, `libunibreak` in `output/ally/target/usr/lib` (verify for each target before/after). The
  rootfs already has EGL/GL/GLESv2, Vulkan loader + RADV, wayland-client/egl, libxkbcommon, ALSA, zlib,
  libudev (eudev), libcurl, libplayos 0.6.0 and `libraylib.so.600`.
- **Buildroot packages to select:** `BR2_PACKAGE_FREETYPE`, `BR2_PACKAGE_LIBPNG`, `BR2_PACKAGE_WEBP`,
  `BR2_PACKAGE_ZSTD`, `BR2_PACKAGE_OPUS`, `BR2_PACKAGE_OPUSFILE`, `BR2_PACKAGE_LIBUNIBREAK`,
  `BR2_PACKAGE_ALSA_LIB` (already), plus whatever their normal dependency closure pulls.
- **Five defconfigs:** `playos_qemu_x86_64_defconfig`, `playos_emulator_defconfig`, `playos_intel_pc_defconfig`,
  `playos_ally_defconfig`, `playos_ally_production_defconfig` (all musl + `CXX`). Ally dev squashfs is ~77.6 MB,
  Ally production ~72.6 MB at S96/S104; record your own pre-change baseline first.
- **Image/build scripts:** `make ally-build`, `make ally-production-build`, `make qemu-build`,
  `make emulator-build`, `make intel-build`; `scripts/check-device-profile.sh` is the existing post-image
  assertion pattern; `scripts/qemu-boot-check.sh` is the QEMU boot gate; dev images can be installed on the
  Ally via the internet OTA path (S23) or `make ally-dev-usb-image` when authorized.
- **Landlock facts (why the SDL build options matter):** games run with `/dev/input` read-only, `/dev/dri`
  render node and `/usr/share/{vulkan/icd.d,glvnd,alsa}` read-only; `/run/udev` is **not** allowed and `/proc`
  is denied. SDL3 built with `SDL_LIBUDEV=ON` wants udev; the PlayOS input path is `libplayos` → SDL virtual
  joystick in S106.
- **SDK/export:** `export-sdk.sh` copies only Core + raylib; S105 will add the SDL framework, so every image
  target must contain the same libraries.

### Gotchas that will cost hours

- **A plain `BR2_PACKAGE_SDL3=y` will not give you what you need:** no desktop GL (X11-gated), virtual joystick
  off, Vulkan off, libudev on, and possibly no ALSA (sdl3.mk has no ALSA dependency/option). Use a thin
  `br2-external` package/override that reuses the pinned upstream SDL3 source/hash and sets PlayOS CMake options;
  record the chosen mechanism (external override vs `playos-sdl3` package) in the Result.
- **Buildroot `sdl3.mk` sets `-DSDL_STATIC=ON` but does not disable shared.** Verify the target rootfs actually
  contains `libSDL3.so.0` (not only `.a`); pass `SDL_SHARED=ON` explicitly if needed.
- **ALSA ordering:** `alsa-lib` is in the image but not in `sdl3.mk` dependencies. Add it explicitly and assert
  `SDL_ALSA=ON` in the generated `CMakeCache.txt`/build log (otherwise SDL3 may silently build without audio).
- **Wayland + desktop GL:** use the EGL path (libEGL + libGL/libOpenGL from GLVND); `SDL_X11=OFF`,
  `SDL_WAYLAND=OFF` is wrong, `SDL_WAYLAND=ON`, `SDL_KMSDRM=OFF`. Confirm `SDL_OPENGL=ON` did not pull X11
  headers/libraries into the link (`readelf -d`, `CMakeCache.txt`, no `X11` NEEDED).
- **udev:** the image has eudev/libudev, so Buildroot defaults `SDL_LIBUDEV=ON`. Lock `SDL_LIBUDEV=OFF` for the
  sandbox and do not plan on SDL's raw evdev joystick path; S106 uses a virtual joystick fed by libplayos.
- **Don't add cglm, glslang or SPIRV-Cross to the image:** cglm is header-only (SDK headers in S105); the shader
  translators are build-time only (`gles30`/`sdlgpu` are out of Phase 1 scope).
- **Stale Buildroot artifacts:** re-run `<pkg>-dirclean`/`<pkg>-rebuild` for the specific `output/<target>` when a
  `.mk`/defconfig changes; verify the libraries inside `images/rootfs.squashfs`, not only `target/`.
  The ccache/stamp caches from S67 survive; defconfig/sdl3 changes will rebuild the affected packages.
- **Production lint:** production builds assert no debug artifacts; keep `SDL` package options release-clean
  and record the production squashfs size separately.
- **`webp`/`zstd` package directory vs symbol:** package dirs are `webp` and `zstd`; Config symbols are
  `BR2_PACKAGE_WEBP` and `BR2_PACKAGE_ZSTD`.
- **Image scope:** add to all five x86_64 defconfigs (not Ally-only) — S105 exports the SDK from any output and
  games must behave identically; QEMU/emulator/Intel build-time cost is accepted.
- **Size budget:** record pre/post squashfs bytes for Ally dev/prod. Target aggregate compressed growth ≤ 3 MB;
  if > 5 MB, stop and report rather than silently exceeding the budget.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 104 — SDL3 Framework Runtime in Buildroot and Target Images.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-104.md — the complete,
agent-ready spec. Also read ADR-0024, Sprint-84.md, playos-refdistro/AGENTS.md,
playos-refdistro/buildroot/package/sdl3/{Config.in,sdl3.mk}, the five
playos-refdistro/br2-external/configs/playos_*_defconfig files, and an existing
br2-external package under playos-refdistro/br2-external/package/ for the pattern.

WORK ISOLATED: implement only in playos-refdistro. Every other repository is read-only reference.
The close-out task S104-T5 is coordinator-owned — do NOT do it.

DELIVERABLE: SDL3 3.4.20 + FreeType/libpng/libwebp/zstd/opus/opusfile/libunibreak built as
shared PlayOS framework libraries in all five x86_64 target images, configured Wayland +
EGL desktop GL/GLES + ALSA, no X11/GLX/PulseAudio/PipeWire/DBus/HIDAPI/libdecor/libudev,
virtual joystick on; image assertion script; recorded squashfs size deltas within budget;
QEMU boot and Ally dev image boot green. No Buildroot pin change, no SDL source patches,
no image change on any non-x86_64 target.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C playos-refdistro log --oneline -3,
record the pre-change Ally dev/prod squashfs sizes, then implement S104-T1..T4 in order.
Run check-sprints/mdbook only in the spec repo if you touch it (do not); do not commit outside the task scope.
```

---

## Decisions locked

1. **Shared system framework, not per-game static copies.** SDL3 and the listed dependency libraries are installed
   in the read-only rootfs and linked dynamically by games, like `libraylib.so.600`; A/B rootfs updates carry
   security fixes. SDL2 is out of scope for Phase 1.
2. **CMake configuration is locked to PlayOS:** `SDL_WAYLAND=ON`, `SDL_X11=OFF`, `SDL_KMSDRM=OFF`,
   `SDL_OPENGL=ON` (desktop GL via EGL/GLVND), `SDL_OPENGLES=ON`, `SDL_ALSA=ON`, `SDL_PULSEAUDIO=OFF`,
   `SDL_PIPEWIRE=OFF`, `SDL_DBUS=OFF`, `SDL_HIDAPI=OFF`, `SDL_LIBUDEV=OFF`, `SDL_JOYSTICK_VIRTUAL=ON`,
   `SDL_WAYLAND_LIBDECOR=OFF`, `SDL_VULKAN=OFF`, `SDL_SHARED=ON`, `SDL_STATIC=ON` (static archive is harmless).
3. **Integration mechanism:** a thin `br2-external` package/override under
   `playos-refdistro/br2-external/package/` reusing pinned upstream SDL3 3.4.20 source/version/hash, with no
   upstream Buildroot pin edit and no SDL patches. If Buildroot rejects a same-name override, add a
   `playos-sdl3` package and select it instead; record the choice in the Result.
4. **Dependencies in all five defconfigs:** `BR2_PACKAGE_FREETYPE`, `BR2_PACKAGE_LIBPNG`, `BR2_PACKAGE_WEBP`,
   `BR2_PACKAGE_ZSTD`, `BR2_PACKAGE_OPUS`, `BR2_PACKAGE_OPUSFILE`, `BR2_PACKAGE_LIBUNIBREAK` (+ their normal
   closure). `cglm` is not an image package (header-only; SDK in S105). `glslang`/`SPIRV-Cross` stay out of the
   image. `alsa-lib` is an explicit SDL3 build dependency.
5. **Size budget:** record squashfs deltas for Ally dev and production. Target aggregate compressed growth
   ≤ 3 MB; if it exceeds 5 MB, stop and report options (drop optional libs, SDK-only static) before proceeding.
6. **Assertion is mandatory:** an image check script inspects the built target/squashfs and `libSDL3.so.0`
   (`readelf -d`) and fails if a required library is missing or a forbidden dependency/driver is present.
7. **All five x86_64 targets** get the framework so SDK export from any output is valid and game behavior is
   identical.
8. **No image/runtime behavior changes beyond adding libraries:** no shim, no input bridge, no launcher/shell
   changes in this sprint; S106 proves runtime use.
9. **The Ally needs a dev image containing the framework for Phase 2.** S104-T4 must leave a built (and, with
   the owner's go-ahead, OTA-installed) dev image available (`dev-v0.3.x`/local bundle) and record its identity
   so S107/S108 can target it.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Thin br2-external SDL3 package/override; dependency selections in all five defconfigs; image assertion script + wiring; build all five targets, record size deltas; docs notes (build guide / memorymap gotchas pointers) |
| `playos-spec` | Accept ADR-0024 at close-out; sprint Result; roadmap/SUMMARY status |
| `playos-memorymap` | Build-system notes (SDL3 options, size deltas), gotchas, STATUS update |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S104-T1 | Add the PlayOS SDL3 Buildroot package/override (upstream 3.4.20 source/hash, locked CMake options, explicit ALSA dependency, shared+static handling); record the mechanism chosen | `playos-refdistro` | not started |
| S104-T2 | Select SDL3 + FreeType/libpng/webp/zstd/opus/opusfile/libunibreak (and closure) in all five x86_64 defconfigs; capture CMakeCache/config evidence for the locked options | `playos-refdistro` | not started |
| S104-T3 | Add the image assertion script (`scripts/check-sdl-framework.sh` or extension of the existing check) verifying required libs in target/squashfs and allowed/forbidden NEEDED + driver config; wire it into image targets/CI | `playos-refdistro` | not started |
| S104-T4 | Build all five targets, record pre/post squashfs sizes and within-budget check; run `scripts/qemu-boot-check.sh`; install/boot a dev image on the Ally with the owner's go-ahead and record the image identity for Phase 2 | `playos-refdistro` | not started |
| S104-T5 | Close-out: accept ADR-0024, Result write-up, size table, pins/roadmap/STATUS, memorymap gotchas | `playos-spec`, `playos-memorymap`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. `make ally-build`, `make ally-production-build`, `make qemu-build`, `make emulator-build` and
   `make intel-build` complete, and each target's `images/rootfs.squashfs` contains `libSDL3.so.0` plus the
   sonames of FreeType, libpng, libwebp, zstd, opus, opusfile and libunibreak.
2. `libSDL3.so.0` has no NEEDED entries for X11/GLX/libdecor/PulseAudio/PipeWire/libudev; the CMake build
   evidence shows Wayland, EGL desktop GL + GLES, ALSA, virtual joystick enabled and the locked disables.
3. `check-sdl-framework.sh` (or equivalent) passes on each target rootfs and fails on a fixture missing
   `libSDL3.so.0` (negative test recorded).
4. Squashfs size deltas for Ally dev and production are recorded; compressed growth is within the 3 MB target
   (or a documented stop/report exists if > 5 MB).
5. `scripts/qemu-boot-check.sh` passes; an Ally dev image containing the framework boots to the shell and is
   identified for S107/S108.
6. No Buildroot pin change, no SDL source patches, no non-x86_64 target edits; production image lint remains
   clean. ADR-0024 accepted; Result filled; `SUMMARY.md`/roadmap/`STATUS.md`/gotchas updated.

---

## Test Strategy

- **Host (`ctest`):** none affected; no C runtime sources change. Shell script syntax checked
  (`bash -n`/`sh -n`) for the assertion script.
- **Image builds (layer 2):** the five target builds plus the rootfs/squashfs assertion script and a negative
  fixture prove package presence and allowed dependencies; size deltas are recorded.
- **QEMU (layer 3):** `qemu-boot-check.sh` proves the QEMU image still boots with the added libs.
- **On device (ROG Ally):** boot the S104 dev image on the Ally (OTA or local bundle) and confirm the shell
  starts; no SDL3 application is run yet — runtime behavior is S106. If hardware access is unavailable, park
  the Ally boot with the reason and keep QEMU evidence.
- **Not claimed:** SDL runtime behavior, audio, input, game launch; those are S105/S106.

---

## Risks

| Risk | Mitigation |
|---|---|
| Buildroot's SDL3 recipe cannot enable EGL desktop GL without X11 | Use the thin br2-external override and verify `SDL_OPENGL=ON` + `SDL_X11=OFF`; if the CMake check forces X11, evaluate GLVND/EGL-only configure or fall back to `gles30`/GLES-only and record it in S105/S108 |
| ALSA silently not built (no sdl3.mk dependency) | Explicit `alsa-lib` build dependency + assert `SDL_ALSA:BOOL=ON` in CMakeCache/build log |
| libudev auto-enabled and breaks under the sandbox | Lock `SDL_LIBUDEV=OFF`; assert no libudev NEEDED; S106 uses the virtual joystick bridge |
| Squashfs growth exceeds budget | Measure per library, report before forcing; drop optional libs or move them to SDK-only/static if needed |
| Build time/cache invalidation across five targets | Use existing ccache/stamp caches; run targets once with evidence; document warm/cold times |
| Stale package output hides changes | Re-run `<pkg>-rebuild`/dirclean; verify libs inside `images/rootfs.squashfs`, not only `target/` |
| Production lint or debug artifacts | Keep SDL config release; run production build check and record result |
| Driver/runtime library mismatch pulled in by Mesa/GL | Inspect NEEDED closure of `libSDL3.so.0`; keep only image libs; assert in the script |
| Ally unavailable for image boot | Record QEMU boot + image identity; park Ally boot explicitly in the Result/STATUS |

---

## Result

**Closed:** _pending_ — fill at close-out with package mechanism, CMake option evidence, target/squashfs
assertion output, size delta table, QEMU boot and Ally dev image identity.
