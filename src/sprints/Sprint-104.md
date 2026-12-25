# Sprint 104 — SDL3 Framework Runtime in Buildroot and Target Images

**Goal:** Make SDL3 3.4.20 and the small runtime dependency stack that SDL3 games link against
(FreeType, libpng, libwebp, zstd, opus/opusfile, libunibreak) a supported, shared PlayOS framework in every
x86_64 target image, configured for PlayOS (Wayland + EGL desktop GL/GLES + ALSA, SDL's X11/GLX video drivers,
KMSDRM, PulseAudio, PipeWire, DBus, libdecor and libudev disabled, HIDAPI joystick drivers/libusb off but the
HIDAPI subsystem on as the `SDL_VIRTUAL_JOYSTICK` CMake gate, virtual joystick enabled) with desktop-GL parity
on all five targets, so third-party SDL games can link them like `libraylib.so.600` instead of bundling private
copies.

**Primary outcome:** all five target images build with `libSDL3.so.0` and the dependency sonames present in
the target rootfs/squashfs/cpio, desktop GL parity on all five targets (GLVND + Mesa GLX + `GL/gl.h`, using the
Ally pattern), a recorded and bounded per-target image size delta, no X11-video/GLX-video/PulseAudio/PipeWire/
libdecor/libudev dependency compiled into `libSDL3.so.0`, and an image assertion script that proves the packages
and the `SDL_build_config.h` driver set from the built rootfs; QEMU boot and the Ally dev-image boot remain
green.

**Status:** ✅ Done (2026-12-25) — implemented in `playos-refdistro` `e720d4c`; S105/S106 follow.

**Sequencing:** Phase 1 of Lane O (framework work), first sprint. Phase 1 = S104 → S105 → S106; Phase 2 =
S107 → S108. S104 gates S105 (the SDK exports what the images contain) and S106 (the SDL3 build options the
bridge relies on). Independent of Lanes B/C/D/M/N and of S97–S100. Touches `playos-refdistro` (br2-external
package/defconfigs/image checks/docs) and close-out `playos-spec` + `playos-memorymap`. No C runtime application
code changes; the only non-Buildroot artifact is a host-side shell assertion script.

**Owner decisions (2026-12-25):** desktop-GL parity (GLVND + Mesa GLX + `XORG7` client libraries) on QEMU,
emulator and Intel is approved — implement it as in Decision 3. Applying the built S104 dev image to the Ally
via `playos-dev update --from-squashfs …` is pre-approved; record version/slot/rootfs hash.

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
  - `BR2_PACKAGE_SDL3_OPENGL` is gated on `BR2_PACKAGE_XORG7` (`"OpenGL (GLX)"`) — do **not** enable SDL's X11
    video driver to get desktop GL; `XORG7`/X11 client libraries are pulled only as the Buildroot dependency of
    GLVND + Mesa GLX (exactly as Ally dev/prod already do), never an Xorg server or Xwayland.
  - `sdl3.mk` hard-codes `-DSDL_DBUS=OFF -DSDL_HIDAPI=OFF -DSDL_PULSEAUDIO=OFF -DSDL_STATIC=ON -DSDL_VULKAN=OFF
    -DSDL_JOYSTICK_VIRTUAL=OFF`. The last is a **dead flag**: SDL3 3.4.20's CMake option is
    `SDL_VIRTUAL_JOYSTICK` (config header macro `SDL_JOYSTICK_VIRTUAL 1`). It is declared with
    `dep_option(..., ON SDL_HIDAPI OFF)`, so its value is forced OFF whenever `SDL_HIDAPI=OFF` — even if
    `-DSDL_VIRTUAL_JOYSTICK=ON` is passed (verified with CMake). `SDL_HIDAPI` therefore stays ON as the gate,
    with `SDL_HIDAPI_JOYSTICK=OFF` and `SDL_HIDAPI_LIBUSB=OFF` to keep HIDAPI gamepad drivers/libusb out
    (hidapi uses its inotify path with `SDL_LIBUDEV=OFF`). `sdl3.mk` also sets `-DSDL_HIDAPI=OFF`,
    `SDL_LIBUDEV=ON` whenever `BR2_PACKAGE_HAS_UDEV=y`, has **no** `SDL_ALSA`/`alsa-lib` dependency, and sets
    `SDL_OPENGLES=ON` for `BR2_PACKAGE_SDL3_OPENGLES`.
  - SDL3 3.4.20's `SDL_DEPS_SHARED` defaults ON for a shared build: Wayland/EGL/GL/ALSA dependencies may be
    loaded with `dlopen` rather than appearing in `libSDL3.so.0` `DT_NEEDED`; assert driver/backend presence via
    the generated `SDL_build_config.h` and `nm -D`, and NEEDED only for forbidden dependencies.
- **Image today:** no SDL3 and none of `libfreetype`, `libpng16`, `libzstd`, `libwebp`, `libopus`,
  `libopusfile`, `libunibreak` in `output/ally/target/usr/lib` (verify for each target before/after). The
  rootfs already has EGL/GL/GLESv2, Vulkan loader + RADV, wayland-client/egl, libxkbcommon, ALSA, zlib,
  libudev (eudev), libcurl, libplayos 0.6.0 and `libraylib.so.600`.
- **Desktop GL differs by target today:** only Ally dev/prod select `BR2_PACKAGE_XORG7=y`,
  `BR2_PACKAGE_LIBGLVND=y`, `BR2_PACKAGE_MESA3D_OPENGL_GLX=y` (X11 client libraries only; never an Xorg server
  or Xwayland) and ship `libGL.so.1`/`libGLX_mesa`/`libOpenGL` plus `GL/gl.h`. QEMU, emulator and Intel select
  Mesa EGL+GLES only: their sysroots have `GLES3/gl3.h` but no `GL/gl.h`, and their rootfs has no libGL/GLVND/
  Vulkan. SDL3's `CheckOpenGL` requires `<GL/gl.h>`; without it `SDL_OPENGL=ON` silently yields GLES-only.
- **Build artifacts:** Ally dev/prod and Intel produce `images/rootfs.squashfs`; QEMU produces
  `images/rootfs.cpio`; emulator produces `images/rootfs.cpio` (+ `rootfs.ext2`/`rootfs.tar`). The image check
  script must accept `--target`, `--squashfs` and `--cpio` like `check-device-profile.sh`.
- **Ally dev image delivery:** after `make ally-build`, `playos-dev update --from-squashfs
  output/ally/images/rootfs.squashfs --version <ver>` builds, pushes and applies a dev-signed rootfs bundle
  through devd (rootfs-only is sufficient; S104 does not change the kernel). A `dev-v*` CI release is the
  alternative. Check `playos-memorymap/STATUS.md` for the Ally's current slot/image before applying.
- **Host resources at review (2026-12-25):** 20 cores, 62 GB RAM, ~81 GB free on `/` (85% used); the ccache/
  stamp caches (S67) help, but adding packages/GLVND triggers rebuilds in all five outputs — watch disk space.
- **Buildroot packages to select:** `BR2_PACKAGE_FREETYPE`, `BR2_PACKAGE_LIBPNG`, `BR2_PACKAGE_WEBP`,
  `BR2_PACKAGE_ZSTD`, `BR2_PACKAGE_OPUS`, `BR2_PACKAGE_OPUSFILE`, `BR2_PACKAGE_LIBUNIBREAK`,
  `BR2_PACKAGE_ALSA_LIB` (already), plus their normal closure (`libsharpyuv` from webp, `libogg` from
  opusfile, `zlib` already present).
- **Five defconfigs:** `playos_qemu_x86_64_defconfig`, `playos_emulator_defconfig`, `playos_intel_pc_defconfig`,
  `playos_ally_defconfig`, `playos_ally_production_defconfig` (all musl + `CXX`). Ally dev squashfs is ~77.6 MB,
  Ally production ~72.6 MB at S96/S104; record your own pre-change baseline first.
- **Image/build scripts:** `make ally-build`, `make ally-production-build`, `make qemu-build`,
  `make emulator-build`, `make intel-build`; `scripts/check-device-profile.sh` is the existing post-image
  assertion pattern (called in `qemu-build.yml`, `dev-release.yml`, `production-build.yml`, `intel-build.yml`,
  `release.yml` with `--target` + `--squashfs`/`--cpio`); `scripts/qemu-boot-check.sh` is the QEMU boot gate;
  dev images can be applied to the Ally via `playos-dev update --from-squashfs …` (devd) or the S23 OTA path.
- **Landlock facts (why the SDL build options matter):** games run with `/dev/input` read-only, `/dev/dri`
  render node and `/usr/share/{vulkan/icd.d,glvnd,alsa}` read-only; `/run/udev` is **not** allowed and `/proc`
  is denied. SDL3 built with `SDL_LIBUDEV=ON` wants udev; the PlayOS input path is `libplayos` → SDL virtual
  joystick in S106.
- **SDK/export:** `export-sdk.sh` copies only Core + raylib; S105 will add the SDL framework, so every image
  target must contain the same libraries.

### Gotchas that will cost hours

- **A plain `BR2_PACKAGE_SDL3=y` will not give you what you need:** no desktop GL on most targets (X11-gated),
  the virtual-joystick option is never passed, Vulkan off, libudev on, and possibly no ALSA (sdl3.mk has no ALSA
  dependency/option). A same-name `sdl3` override in BR2_EXTERNAL is not a documented Buildroot mechanism;
  prefer a distinct `playos-sdl3` br2-external package (`br2-external/package/playos-sdl3/{Config.in,
  playos-sdl3.mk}`, sourced from `br2-external/Config.in`, using the pinned SDL3 3.4.20 source/hash) and record
  the choice. Do not edit upstream `package/sdl3`.
- **SDL3 option-name/dependency trap:** the real CMake option is `SDL_VIRTUAL_JOYSTICK`, and because it is a
  `cmake_dependent_option` depending on `SDL_HIDAPI`, setting `SDL_HIDAPI=OFF` forces it OFF even when
  `-DSDL_VIRTUAL_JOYSTICK=ON` is passed. Keep `SDL_HIDAPI=ON` as the gate with
  `-DSDL_HIDAPI_JOYSTICK=OFF -DSDL_HIDAPI_LIBUSB=OFF -DSDL_VIRTUAL_JOYSTICK=ON`; verify `SDL_JOYSTICK_VIRTUAL 1`
  and no `SDL_JOYSTICK_HIDAPI` in the generated `SDL_build_config.h`, and `SDL_AttachVirtualJoystick` in
  `nm -D libSDL3.so`. Also pass `-DSDL_JACK=OFF -DSDL_SNDIO=OFF -DSDL_OSS=OFF` (UNIX defaults on otherwise) and
  `-DSDL_PIPEWIRE=OFF` (a `set_option` defaulting on).
- **Shared vs static:** SDL3 defaults both `SDL_SHARED` and `SDL_STATIC` on; Buildroot's `sdl3.mk` sets
  `-DSDL_STATIC=ON` only. Pass `SDL_SHARED=ON SDL_STATIC=ON` explicitly (static archive is harmless for the
  SDK), and verify the target rootfs actually contains `libSDL3.so.0` (not only `.a`).
- **ALSA ordering:** `alsa-lib` is in the image but not in `sdl3.mk` dependencies. Add it explicitly and assert
  `SDL_ALSA=ON` in the generated `CMakeCache.txt`/build log (otherwise SDL3 may silently build without audio).
- **Wayland + desktop GL:** use the EGL path (libEGL + libGL/libOpenGL from GLVND); `SDL_X11=OFF`,
  `SDL_WAYLAND=ON`, `SDL_KMSDRM=OFF`, `SDL_WAYLAND_LIBDECOR=OFF`. SDL3's `CheckOpenGL` needs `<GL/gl.h>`;
  QEMU/emulator/Intel currently lack it — add the Ally GLVND/GLX + `BR2_PACKAGE_XORG7` selections there (X11
  client libs only, never Xorg/Xwayland), or gate `SDL_OPENGL=OFF` on a target that fails and record it.
  `SDL_X11=OFF` keeps the X11 video driver out of the SDL config; GLVND/X11 client libraries in the image are
  expected for desktop GL.
- **Assert drivers from `SDL_build_config.h`, not NEEDED:** because `SDL_DEPS_SHARED` defaults on, Wayland,
  EGL, ALSA and GL may be loaded with `dlopen` rather than listed in `DT_NEEDED`. Check the generated
  `SDL_build_config.h` (`SDL_VIDEO_DRIVER_WAYLAND`, `SDL_VIDEO_OPENGL_EGL`, `SDL_VIDEO_OPENGL`,
  `SDL_VIDEO_OPENGL_ES2`, `SDL_AUDIO_DRIVER_ALSA`, `SDL_JOYSTICK_VIRTUAL`; absence of
  `SDL_VIDEO_DRIVER_X11`/`SDL_VIDEO_DRIVER_KMSDRM`/`SDL_AUDIO_DRIVER_PULSEAUDIO`/`SDL_AUDIO_DRIVER_PIPEWIRE`/
  `SDL_JOYSTICK_HIDAPI`/`SDL_JOYSTICK_LIBUDEV`) and `nm -D libSDL3.so` for key symbols; keep the NEEDED check for
  forbidden
  dependencies only (X11/GLX video driver libs, libdecor, PulseAudio, PipeWire, libudev).
- **Artifacts differ:** check `target/` plus `images/rootfs.squashfs` (Ally dev/prod, Intel) or
  `images/rootfs.cpio` (QEMU, emulator); the assertion script must take `--target`, `--squashfs`, `--cpio`.
  Wiring points are the existing `check-device-profile.sh` calls in `qemu-build.yml`, `dev-release.yml`,
  `production-build.yml`, `intel-build.yml`, `release.yml`.
- **udev:** the image has eudev/libudev, so Buildroot defaults `SDL_LIBUDEV=ON`. Lock `SDL_LIBUDEV=OFF` for the
  sandbox and do not plan on SDL's raw evdev joystick path; S106 uses a virtual joystick fed by libplayos.
- **Don't add cglm, glslang or SPIRV-Cross to the image:** cglm is header-only (SDK headers in S105); the shader
  translators are build-time only (`gles30`/`sdlgpu` are out of Phase 1 scope).
- **Stale Buildroot artifacts:** re-run `<pkg>-dirclean`/`<pkg>-rebuild` for the specific `output/<target>` when a
  `.mk`/defconfig changes; verify the libraries inside the image artifact (`images/rootfs.squashfs` or
  `images/rootfs.cpio`), not only `target/`.
  The ccache/stamp caches from S67 survive; defconfig/sdl3 changes will rebuild the affected packages.
- **Production lint:** production builds assert no debug artifacts; keep `SDL` package options release-clean
  and record the production squashfs size separately.
- **`webp`/`zstd` package directory vs symbol:** package dirs are `webp` and `zstd`; Config symbols are
  `BR2_PACKAGE_WEBP` and `BR2_PACKAGE_ZSTD`.
- **Image scope:** add to all five x86_64 defconfigs (not Ally-only) — S105 exports the SDK from any output and
  games must behave identically; QEMU/emulator/Intel build-time cost is accepted.
- **Size budget:** record pre/post image bytes per target, split into (a) SDL3 + dependency stack and (b) the
  desktop-GL parity additions on QEMU/emulator/Intel. Target (a) ≤ 3 MB compressed; total per-target growth
  ≤ 6 MB; stop and report options before exceeding it.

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
EGL desktop GL/GLES + ALSA, SDL's X11/GLX/KMSDRM video drivers and PulseAudio/PipeWire/DBus/libdecor/
libudev disabled, HIDAPI joystick drivers/libusb off (HIDAPI subsystem on as the virtual-joystick gate),
virtual joystick on (`SDL_VIRTUAL_JOYSTICK=ON`; config `SDL_JOYSTICK_VIRTUAL 1`); desktop-GL parity (GLVND +
Mesa GLX + XORG7 client libs) added to
QEMU/emulator/Intel or recorded gate; image assertion script (target/squashfs/cpio +
SDL_build_config.h + NEEDED + symbols); recorded per-target size deltas within budget;
QEMU boot and Ally dev image boot green. No Buildroot pin change, no SDL source patches,
no image change on any non-x86_64 target.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C playos-refdistro log --oneline -3,
record the pre-change sizes for all five targets, then implement S104-T1..T4 in order.
Applications to the Ally go through `playos-dev update --from-squashfs` only with the owner's go-ahead.
Do not edit upstream buildroot/package/sdl3 or any non-x86_64 target.
```

---

## Decisions locked

1. **Shared system framework, not per-game static copies.** SDL3 and the listed dependency libraries are installed
   in the read-only rootfs and linked dynamically by games, like `libraylib.so.600`; A/B rootfs updates carry
   security fixes. SDL2 is out of scope for Phase 1.
2. **CMake configuration is locked to PlayOS:** `SDL_WAYLAND=ON`, `SDL_X11=OFF`, `SDL_KMSDRM=OFF`,
   `SDL_OPENGL=ON` (desktop GL via EGL/GLVND), `SDL_OPENGLES=ON`, `SDL_ALSA=ON`, `SDL_PULSEAUDIO=OFF`,
   `SDL_PIPEWIRE=OFF`, `SDL_JACK=OFF`, `SDL_SNDIO=OFF`, `SDL_OSS=OFF`, `SDL_DBUS=OFF`, `SDL_HIDAPI=ON` (only
   because `SDL_VIRTUAL_JOYSTICK` is a `cmake_dependent_option` gated on it; `SDL_HIDAPI=OFF` forces the
   virtual joystick OFF), `SDL_HIDAPI_JOYSTICK=OFF`, `SDL_HIDAPI_LIBUSB=OFF`, `SDL_LIBUDEV=OFF`,
   `SDL_VIRTUAL_JOYSTICK=ON`, `SDL_WAYLAND_LIBDECOR=OFF`, `SDL_VULKAN=OFF`, `SDL_SHARED=ON`, `SDL_STATIC=ON`.
   Driver/backend evidence comes from the generated `SDL_build_config.h` and `nm -D` symbols, not NEEDED,
   because `SDL_DEPS_SHARED` defaults on.
3. **Desktop GL parity on all five targets.** Ally dev/prod already select `BR2_PACKAGE_XORG7=y`,
   `BR2_PACKAGE_LIBGLVND=y`, `BR2_PACKAGE_MESA3D_OPENGL_GLX=y` (X11 client libraries only; never an Xorg server
   or Xwayland) and ship `GL/gl.h` + libGL/GLVND. Add the same block to QEMU, emulator and Intel so SDL3
   `CheckOpenGL` succeeds, `SDL_OPENGL=ON` really enables desktop GL, and `gl33` can run in software there. If
   a target cannot build it, build that target with `SDL_OPENGL=OFF` (GLES-only), record the gate and flag the
   impact on S106/S107 emulator smoke.
4. **Integration mechanism:** a distinct `br2-external` package `playos-sdl3`
   (`br2-external/package/playos-sdl3/{Config.in,playos-sdl3.mk}`, sourced from `br2-external/Config.in`) reusing
   the pinned upstream SDL3 3.4.20 source/version/hash and selecting its explicit dependencies (`alsa-lib`,
   `libegl`, `libgles`, `libgl` where desktop GL is enabled, `wayland`, `wayland-protocols`, `libxkbcommon`).
   No upstream Buildroot pin edit, no SDL patches, no editing upstream `package/sdl3`. Do not rely on a
   same-name `sdl3` override; record if a different mechanism is forced.
5. **Dependencies in all five defconfigs:** `BR2_PACKAGE_FREETYPE`, `BR2_PACKAGE_LIBPNG`, `BR2_PACKAGE_WEBP`,
   `BR2_PACKAGE_ZSTD`, `BR2_PACKAGE_OPUS`, `BR2_PACKAGE_OPUSFILE`, `BR2_PACKAGE_LIBUNIBREAK` (+ their normal
   closure), plus the desktop-GL block on the three targets that lack it. `cglm` is not an image package
   (header-only; SDK in S105). `glslang`/`SPIRV-Cross` stay out of the image. `alsa-lib` is an explicit SDL3
   build dependency.
6. **Size budget:** record pre/post image bytes per target split into (a) SDL3 + dependency stack and (b) the
   desktop-GL parity additions. Target (a) ≤ 3 MB compressed; total per-target growth ≤ 6 MB; stop and report
   options (drop optional libs, SDK-only static) before exceeding it.
7. **Assertion is mandatory:** an image check script inspects the built target plus `images/rootfs.squashfs` or
   `images/rootfs.cpio`, checks required libraries/sonames, forbidden NEEDED entries, the `SDL_build_config.h`
   driver/backend/virtual-joystick flags and key `libSDL3.so` symbols, and fails on a missing-lib fixture.
8. **All five x86_64 targets** get the framework and desktop GL parity so SDK export from any output is valid
   and game behavior is identical.
9. **No image/runtime behavior changes beyond adding libraries:** no shim, no input bridge, no launcher/shell
   changes in this sprint; S106 proves runtime use.
10. **The Ally needs a dev image containing the framework for Phase 2.** S104-T4 must leave a built (and, with
    the owner's go-ahead, applied) dev image available — `playos-dev update --from-squashfs
    output/ally/images/rootfs.squashfs --version <ver>` or a `dev-v*` CI image — and record its version, slot
    and rootfs hash so S107/S108 can target it.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `playos-sdl3` br2-external package; SDL3/dependency selections in all five defconfigs + desktop-GL parity (GLVND/Mesa GLX/XORG7) on QEMU/emulator/Intel; image assertion script (target/squashfs/cpio) + workflow wiring; build all five targets, record per-target size deltas; docs notes |
| `playos-spec` | Accept ADR-0024 at close-out; sprint Result; roadmap/SUMMARY status |
| `playos-memorymap` | Build-system notes (SDL3 options, size deltas), gotchas, STATUS update |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S104-T1 | Add `playos-sdl3` br2-external package (upstream 3.4.20 source/hash, locked CMake options incl. `SDL_HIDAPI=ON` gate + `SDL_HIDAPI_JOYSTICK/LIBUSB=OFF` + `SDL_VIRTUAL_JOYSTICK=ON`/`SDL_JACK/SNDIO/OSS/PIPEWIRE=OFF`, explicit ALSA + Wayland/EGL/GLES/GL/xkbcommon deps, explicit shared+static); record the mechanism chosen | `playos-refdistro` | done |
| S104-T2 | Select `playos-sdl3` + FreeType/libpng/webp/zstd/opus/opusfile/libunibreak (and closure) in all five x86_64 defconfigs; add the Ally desktop-GL block (XORG7 + LIBGLVND + MESA3D_OPENGL_GLX) to QEMU/emulator/Intel unless a target is recorded as gated; capture `SDL_build_config.h`/CMakeCache evidence for the locked options | `playos-refdistro` | done |
| S104-T3 | Add the image assertion script (`scripts/check-sdl-framework.sh` or extension of the existing check) for `--target` + `--squashfs`/`--cpio`: required libs/sonames, forbidden NEEDED, `SDL_build_config.h` driver flags (Wayland/EGL/GL/GLES/ALSA/virtual joystick; no X11/KMSDRM/Pulse/PipeWire/libudev) and `SDL_AttachVirtualJoystick` symbol; wire it into the image workflows (`qemu-build`, `dev-release`, `production-build`, `intel-build`, `release`) + negative fixture | `playos-refdistro` | done |
| S104-T4 | Build all five targets, record per-target pre/post image sizes split (a) SDL3+deps / (b) GL parity and within-budget check; run `scripts/qemu-boot-check.sh`; build/apply a dev image with the owner's go-ahead (`playos-dev update --from-squashfs …`) and record version/slot/rootfs hash for Phase 2 | `playos-refdistro` | done |
| S104-T5 | Close-out: accept ADR-0024, Result write-up, size table, pins/roadmap/STATUS, memorymap gotchas | `playos-spec`, `playos-memorymap`, `playos-refdistro` | done |

---

## Acceptance Criteria (exit)

1. `make ally-build`, `make ally-production-build`, `make qemu-build`, `make emulator-build` and
   `make intel-build` complete; each target's image artifact (`images/rootfs.squashfs` for Ally dev/prod and
   Intel, `images/rootfs.cpio` for QEMU/emulator) contains `libSDL3.so.0` plus the sonames of FreeType, libpng,
   libwebp, zstd, opus, opusfile and libunibreak, and their closure (`libsharpyuv`, `libogg`, `libz`).
2. Desktop-GL parity: all five targets have `GL/gl.h` in the sysroot and `libGL.so.1`/GLVND in the image (Ally
   already did; QEMU/emulator/Intel gain it), or a target is explicitly recorded as `SDL_OPENGL=OFF`/GLES-only
   with the impact noted. The generated `SDL_build_config.h` shows Wayland video, EGL, desktop GL (`SDL_VIDEO_OPENGL`)
   and GLES (`SDL_VIDEO_OPENGL_ES2`), ALSA audio and `SDL_JOYSTICK_VIRTUAL 1`, and shows no X11/KMSDRM video,
   no `SDL_JOYSTICK_HIDAPI`/PulseAudio/PipeWire audio and no libudev; `libSDL3.so.0` has no forbidden NEEDED
   entries and exports `SDL_AttachVirtualJoystick`.
3. `check-sdl-framework.sh` (or equivalent) passes on each target artifact (target + squashfs/cpio) and fails on
   fixtures for a missing `libSDL3.so.0`, a forbidden driver flag/NEEDED entry and a missing virtual-joystick
   symbol (negative tests recorded).
4. Pre/post image sizes are recorded per target, split (a) SDL3 + dependency stack and (b) desktop-GL parity;
   (a) is within 3 MB compressed and total per-target growth within 6 MB (or a documented stop/report exists).
5. `scripts/qemu-boot-check.sh` passes; an Ally dev image containing the framework boots to the shell (applied
   via `playos-dev update --from-squashfs` with owner go-ahead, or a `dev-v*` CI tag) and its version/slot/rootfs
   hash are recorded for S107/S108.
6. No Buildroot pin change, no SDL source patches, no non-x86_64 target edits; production image lint remains
   clean. ADR-0024 accepted; Result filled; `SUMMARY.md`/roadmap/`STATUS.md`/gotchas updated.

---

## Test Strategy

- **Host (`ctest`):** none affected; no C runtime sources change. Shell script syntax checked
  (`bash -n`/`sh -n`) for the assertion script.
- **Image builds (layer 2):** the five target builds plus the assertion script on target + `rootfs.squashfs`/
  `rootfs.cpio`; assert package presence, forbidden NEEDED, `SDL_build_config.h` driver/backend/virtual-joystick
  flags and `SDL_AttachVirtualJoystick`; negative fixtures must fail. Record per-target size deltas split
  SDL3+deps vs desktop-GL parity.
- **QEMU (layer 3):** `qemu-boot-check.sh` proves the QEMU image still boots with the added libs and GLVND/X11
  client libs.
- **On device (ROG Ally):** build/apply the S104 dev image (`playos-dev update --from-squashfs …` with owner
  go-ahead, or a `dev-v*` CI tag) and confirm the shell starts; no SDL3 application is run yet — runtime
  behavior is S106. If hardware access is unavailable, park the Ally boot with the reason and keep QEMU
  evidence plus the built dev image identity.
- **Not claimed:** SDL runtime behavior, audio, input, game launch; those are S105/S106.

---

## Risks

| Risk | Mitigation |
|---|---|
| SDL3's `SDL_VIRTUAL_JOYSTICK` not actually enabled (Buildroot passes the dead `SDL_JOYSTICK_VIRTUAL` flag and `SDL_HIDAPI=OFF` forces the option off) | Pass `-DSDL_HIDAPI=ON -DSDL_HIDAPI_JOYSTICK=OFF -DSDL_HIDAPI_LIBUSB=OFF -DSDL_VIRTUAL_JOYSTICK=ON`; assert `SDL_JOYSTICK_VIRTUAL 1`, no `SDL_JOYSTICK_HIDAPI`, and `SDL_AttachVirtualJoystick` in `nm -D` |
| QEMU/emulator/Intel lack desktop GL (`GL/gl.h`/GLVND) so `SDL_OPENGL=ON` yields GLES-only | Add the Ally GLVND/Mesa-GLX/XORG7 block (X11 client libs only) to those targets; verify `GL/gl.h` + `SDL_VIDEO_OPENGL` in config; if one target fails, gate `SDL_OPENGL=OFF`, record it and flag S106/S107 emulator smoke |
| `SDL_DEPS_SHARED` hides libs from NEEDED, making assertions vacuous/incorrect | Assert driver/backend flags from generated `SDL_build_config.h` + exported symbols; use NEEDED only for forbidden dependencies; consider `SDL_DEPS_SHARED=OFF` only if it simplifies and links all image libs |
| ALSA silently not built (no sdl3.mk dependency) | Explicit `alsa-lib` build dependency + assert `SDL_AUDIO_DRIVER_ALSA` in `SDL_build_config.h` and ALSA present in the sysroot/image |
| libudev auto-enabled and breaks under the sandbox | Lock `SDL_LIBUDEV=OFF`; assert `SDL_JOYSTICK_LIBUDEV` absent and no libudev NEEDED; S106 uses the virtual joystick bridge |
| Image growth exceeds budget, especially with GL parity on three targets | Measure (a) SDL3+deps and (b) GL parity separately per target; report before forcing; drop optional libs or move them to SDK-only/static |
| Artifact type mismatch (cpio vs squashfs) or wrong workflow wiring | Script accepts `--target`/`--squashfs`/`--cpio`; wire alongside the existing `check-device-profile.sh` steps in all five image workflows; test on a real target + fixture |
| Build time/disk pressure across five outputs (81 GB free, 85% used at review) | Use ccache/stamp caches; clean stale logs if needed; build once per target with evidence; note cold/warm times |
| Stale package output hides changes | Re-run `<pkg>-rebuild`/dirclean; verify libs inside the image artifact, not only `target/` |
| Production lint or debug artifacts | Keep SDL config release; run production build check and record result |
| Ally unavailable for image boot | Record QEMU boot + built dev image identity; park Ally application explicitly in the Result/STATUS |

---

## Result

**Closed:** 2026-12-25 (S104-T1..T5) — implementation `playos-refdistro` `e720d4c`.

### Implementation

- `br2-external/package/playos-sdl3/{Config.in,playos-sdl3.mk,playos-sdl3.hash}`: SDL3 3.4.20 as
  `playos-sdl3` reusing the upstream source/hash. CMake options: `SDL_WAYLAND=ON`, `SDL_X11=OFF`,
  `SDL_KMSDRM=OFF`, `SDL_OPENGL=ON`, `SDL_OPENGLES=ON`, `SDL_ALSA=ON`, `SDL_PULSEAUDIO/PIPEWIRE/JACK/SNDIO/OSS=OFF`,
  `SDL_DBUS=OFF`, `SDL_HIDAPI=ON` (virtual-joystick gate) with
  `SDL_HIDAPI_JOYSTICK=OFF SDL_HIDAPI_LIBUSB=OFF`, `SDL_LIBUDEV=OFF`, `SDL_VIRTUAL_JOYSTICK=ON`,
  `SDL_WAYLAND_LIBDECOR=OFF`, `SDL_VULKAN=OFF`, `SDL_SHARED=ON SDL_STATIC=ON`; explicit deps `alsa-lib libegl
  libgles libxkbcommon wayland wayland-protocols` (+ `libgl` when `BR2_PACKAGE_HAS_LIBGL`).
- All five defconfigs: `BR2_PACKAGE_PLAYOS_SDL3` + `FREETYPE LIBPNG WEBP ZSTD OPUS OPUSFILE LIBUNIBREAK`;
  QEMU/emulator/Intel gain the Ally desktop-GL block (`XORG7 + LIBGLVND + MESA3D_OPENGL_GLX`, X11 client
  libraries only).
- `scripts/check-sdl-framework.sh` (`--target`/`--squashfs`/`--cpio`/`--build-dir`/`--config-header`): generated
  `SDL_build_config.h` flags (Wayland/EGL/GL/GLES2/ALSA/virtual joystick on; X11/KMSDRM/Pulse/PipeWire/JACK/
  sndio/OSS/HIDAPI joystick/libudev off), target/squashfs/cpio libraries + closure, forbidden NEEDED and
  virtual-joystick symbols; negative fixtures (missing `libSDL3.so.0`; `SDL_VIDEO_DRIVER_X11`) fail as expected.
- Wired into `qemu-build`, `dev-release` (ally, intel, ally-production), `production-build`, `intel-build`,
  `release`.

### Evidence

- All five builds rc=0 (`make ally-build`, `ally-production-build`, `qemu-build`, `emulator-build`,
  `intel-build`); `check-sdl-framework.sh` passes on every target artifact (target + squashfs/cpio).
- Generated config: `SDL_VIDEO_DRIVER_WAYLAND 1`, `SDL_VIDEO_OPENGL(_EGL/_ES2)`, `SDL_AUDIO_DRIVER_ALSA 1`
  (alsa dynamic), `SDL_JOYSTICK_VIRTUAL 1`, joystick drivers `linux mfi virtual`; no X11/KMSDRM/HIDAPI/libudev.
- `scripts/qemu-boot-check.sh --timeout 60`: rc=0, `playos-init started as PID 1`.

### Size table (bytes, pre → post)

| Target | Baseline | S104 | Delta | Split |
|---|---:|---:|---:|---|
| Ally dev (squashfs) | 77,643,776 | 80,056,320 | +2,412,544 (2.30 MiB) | (a) SDL3+deps |
| Ally production (squashfs) | 72,617,984 | 75,014,144 | +2,396,160 (2.29 MiB) | (a) SDL3+deps |
| Intel (squashfs) | 74,633,216 | 79,134,720 | +4,501,504 (4.29 MiB) | (a) ≈2.3 MiB + (b) GL parity ≈2.0 MiB |
| QEMU (cpio, uncompressed) | 84,547,072 | 96,777,216 | +12,230,144 | (a)+(b); gzip now 32,648,858 |
| emulator (cpio, uncompressed) | 73,546,752 | 86,151,168 | +12,604,416 | (a)+(b); gzip now 27,457,336 |

(a) ≤ 3 MB compressed and total ≤ 6 MB compressed are verified on the compressed images (Ally dev/prod,
Intel); QEMU/emulator artifacts are uncompressed cpio (no pre-change gzip baseline recorded).

### Ally dev image (identity for S105–S108)

- `output/ally/images/rootfs.squashfs`: 80,056,320 bytes, sha256
  `f44c204db07b84f0902ffe69a05a1f5c54d8fbc5a325119c69311eca0dcee29c`; build-info `PLAYOS_VERSION=dev`,
  spec `05b35b2…`, shell `ef18772…`, kernel 7.4, build date 2026-12-25T16:52:32Z.
- Applied via `playos-dev update --from-squashfs output/ally/images/rootfs.squashfs --version 0.3.30`
  (v3 rootfs+boot bundle; v1 rootfs-only is rejected `boot_ab_requires_v2`; a failed earlier upload with the same
  filename blocks re-upload until `/data/updates/playos-0.3.30.playosb` is removed).
- After reboot: active slot **b**, health **good**, slot version **dev** (bundle 0.3.30); shell/compositor/devd
  running; `/usr/lib/libSDL3.so.0.4.20` plus freetype/libpng16/opus/opusfile/libunibreak/libwebp/libzstd
  present on device; host screenshot `/tmp/s104-ally-boot.png` (302,426 B, sha256 `131d143e…`).

### Notes

- SSH `reboot` did not restart the device; use the devd `reboot` request (init orderly reboot) instead.
- Production/QEMU/Intel runtime behavior is covered by the assertions and QEMU boot only; SDL runtime behavior
  is S106.
- **Post-close GLVND correction (2026-12-25, S106):** `mesa3d` in emulator/QEMU/Intel had been built before
  `BR2_PACKAGE_LIBGLVND`/`MESA3D_OPENGL_GLX` were enabled, leaving Mesa non-GLVND and the emulator shell failing
  `eglGetDisplay failed`. `mesa3d-dirclean` + rebuild produced `glvnd=enabled`/`glx=dri` with
  `libEGL_mesa`/`libGLX_mesa` + `usr/share/glvnd/egl_vendor.d/50_mesa.json` on all three targets; sizes above
  are the corrected artifacts (Intel 79,134,720; QEMU cpio 96,777,216; emulator cpio 86,151,168). The image
  check (`scripts/check-sdl-framework.sh`, `d4bee26`) now asserts `libEGL_mesa`/`libGLX_mesa`, the GLVND EGL
  vendor json and sysroot `GL/gl.h`; all five checks pass and `scripts/qemu-boot-check.sh` passes
  (`playos-init` PID 1).
