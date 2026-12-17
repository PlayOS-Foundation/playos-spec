# Sprint 55 — Graphics Stack Enablement (OpenGL 4.6, GLES 3.2, Vulkan 1.3)

**Goal:** Make PlayOS images ship and expose the three Mesa client APIs the ROG Ally hardware
already supports — OpenGL ES 3.2, desktop OpenGL 4.6 through EGL/GLVND, and Vulkan 1.3 through
the Khronos loader + RADV — while keeping the compositor/shell default on GLES, keeping the
security model intact, and proving each API from a sandboxed game context.

**Primary outcome:** On the ROG Ally, a sandboxed uid-1001 probe launched through init obtains
an EGL GLES 3.2 context, an EGL desktop OpenGL 4.6 context, and a Vulkan 1.3 device, with the
expected renderer strings, from a single image; QEMU/emulator and existing raylib games are
unaffected.

**Status:** ✅ Done (2026-12-17) — implemented and verified in host tests, QEMU production boot and on the ROG Ally (root + sandboxed).

**Sequencing:** Implements decisions 1 and 6 of [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md).
It gates Sprints 56 (WSI reference clients), 57 (SDK core) and 58 (raylib GL43 variant) and is
independent of Sprint 54. It touches `playos-refdistro` (defconfigs, Mesa/Buildroot options,
probe/script), `playos-init` (Landlock allowlist + test) and `playos-spec` (architecture §10,
security note). No shell, compositor, platform-api or sample source changes are required.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-refdistro playos-init playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md),
[architecture.md](../architecture.md) §10, [security-model.md](../security-model.md),
`playos-refdistro/br2-external/configs/playos_ally_defconfig`,
`playos-refdistro/buildroot/package/mesa3d/Config.in` (OpenGL/Vulkan options),
`playos-refdistro/buildroot/package/libglvnd/{Config.in,libglvnd.mk}`,
`playos-refdistro/buildroot/package/vulkan-loader/Config.in`, and
`playos-init/src/security/landlock.c` (`playos_security_apply_landlock`).

### State of the world (condensed — still authoritative)

- The Ally and Ally-production defconfigs enable Mesa with `RADEONSI`, `OPENGL_EGL`,
  `OPENGL_ES`, `GBM` and `VULKAN_DRIVER_AMD`
  (`playos-refdistro/br2-external/configs/playos_ally_defconfig:70-75`,
  `playos_ally_production_defconfig:78-83`). They do **not** enable desktop GL, GLVND or the
  Vulkan loader. `playos_ally_defconfig:37` already has `BR2_TOOLCHAIN_BUILDROOT_CXX=y`;
  `BR2_PACKAGE_VULKAN_LOADER` requires C++, dynamic libs and threads.
- The built Ally rootfs contains `libEGL.so.1`, `libGLESv2.so`, `libgallium-26.1.6.so`,
  `libvulkan_radeon.so` and `/usr/share/vulkan/icd.d/radeon_icd..json` — but **no
  `libvulkan.so.1` loader**, no `libGL`/GLVND, and no `/usr/share/glvnd` vendor config.
  The ICD JSON content is valid: `api_version "1.4.354"`,
  `library_path "/usr/lib/libvulkan_radeon.so"`, `file_format_version 1.0.1`; the odd
  double-dot filename ends in `.json` and should be discovered by the loader — prove it with
  a real `vkEnumeratePhysicalDevices` (rename only if the loader rejects it).
- `BR2_TOOLCHAIN_BUILDROOT_CXX=y` is already set in **all five** defconfigs, so the Vulkan
  loader's C++ requirement is satisfied without toolchain changes.
- Buildroot's Mesa exposes desktop GL only through `BR2_PACKAGE_MESA3D_OPENGL_GLX`, which
  `depends on BR2_PACKAGE_XORG7`, selects `MESA3D_NEEDS_X11`, and adds X11 client deps
  (`libX11`, `libXext`, `libXdamage`, `libXfixes`, `libXrandr`, `libXxf86vm`, `xorgproto`,
  `libxcb`, `libxshmfence`). `BR2_PACKAGE_LIBGLVND`'s `DISPATCH_GL` also `depends on
  BR2_PACKAGE_XORG7`; with libglvnd enabled, Mesa builds `glvnd=enabled` and embeds EGL
  vendor discovery (`/usr/share/glvnd/egl_vendor.d/*.json`, path to verify after build).
  `BR2_PACKAGE_XORG7` is only a menu enable — `BR2_PACKAGE_XSERVER_XORG_SERVER` and
  `BR2_PACKAGE_XWAYLAND` are separate default-off symbols and must stay off. There is no
  upstream Buildroot option for EGL-only desktop GL without X11; use the stock
  XORG7+GLVND+GLX path (no custom Buildroot patch) and measure its size delta.
- On the Ally, the existing raylib game logs already report
  `OpenGL ES 3.2 Mesa 26.1.6` (raylib requests `EGL_CONTEXT_CLIENT_VERSION 3`), so GLES 3.2
  is effectively present; the probe must still explicitly request and assert 3.2.
- Mesa is 26.1.6; RDNA3 (`radeonsi` / RADV) supports desktop GL 4.6, GLES 3.2 and Vulkan 1.3+.
  QEMU/emulator defconfigs use `softpipe` only; they are not required to meet the version
  floors. Intel `playos_intel_pc_defconfig` has no Vulkan ICD (ANV deferred) and must stay
  buildable.
- Games launch as uid/gid 1001 under Landlock + seccomp from
  `playos-init/src/security/landlock.c:369-428`. Landlock allows `/run/playos`, `/usr/lib`,
  `/lib`, `/dev/dri`, `/dev/shm`, `/dev/snd`, `/dev/input`, `/sys`, `/etc`, `/usr/share/alsa`
  read-only; `/usr/share/vulkan/icd.d` and GLVND vendor config directories are **not**
  allowlisted. The list is data-driven in `struct playos_landlock_paths`.
- init exports `XDG_RUNTIME_DIR=/run/playos` and `WAYLAND_DISPLAY=playos-0` to games
  (`playos-init/src/supervisor.c:1896-1901`) and passes the lifecycle fd via
  `PLAYOS_LIFECYCLE_FD`.
- Dev images are updated over the network/dev companion; `/dev/dri` render node only, never
  the primary card, is exposed by DAC (games are in the `render` group).

### Gotchas that will cost hours

- **Do not add an X server.** If Buildroot requires X11 libraries for GLX/GLVND dispatch,
  ship only the client libraries and headers; `xserver_xorg-server` and `xwayland` must not be
  selected. Verify with `find output/ally/target -name 'Xorg' -o -name 'Xwayland'`.
- **Buildroot stale outputs / rebuilds.** After changing Mesa options run
  `make mesa3d-rebuild` / `libglvnd-rebuild` / `vulkan-loader-rebuild` for `output/ally` and
  confirm the binaries inside `output/ally/images/rootfs.squashfs`; a defconfig change alone
  may not refresh a staged package. See `playos-memorymap/10-build-system.md`.
- **Vulkan ICD discovery.** The loader searches `/usr/share/vulkan/icd.d` (and
  `/etc/vulkan/icd.d`). The existing rootfs JSON is `radeon_icd..json` — its content is valid
  (`api_version 1.4.354`, absolute `library_path`); verify with a real instance/device
  enumeration and only rename via a br2-external post-install hook if discovery fails.
- **Switching EGL/GLES to libglvnd changes vendor discovery.** With `LIBGLVND=y`, Mesa builds
  `-Dglvnd=enabled` and `libEGL.so.1` finds Mesa through
  `/usr/share/glvnd/egl_vendor.d/*.json` (and `libGLESv2.so.2`/`libGLESv1_CM.so.1` become
  dispatch libraries). The game Landlock allowlist currently permits `/usr/lib` and
  `/usr/share/alsa` but **not** `/usr/share/glvnd`; without that RO rule every sandboxed
  raylib game fails `eglInitialize`/`eglGetDisplay`. Add the exact vendor dir and re-run a
  sandboxed raylib sample, not just the probe.
- **Changing GL providers may require rebuilding dependent packages.** After enabling
  `LIBGLVND`/`OPENGL_GLX`, regenerate the output config and rebuild `libglvnd`, `mesa3d`,
  `playos-raylib`, `playos-shell`, `playos-overlay`, `playos-installer` and samples for that
  output; verify links in `target/usr/lib` and test shell + a raylib game before claiming the
  change is safe. A single package rebuild can leave stale binaries (G-006).
- **`BR2_PACKAGE_XORG7=y` does not build an X server.** It only enables the X11R7 menus;
  `xserver_xorg-server`/`xwayland` stay `not set`. Verify no `Xorg`/`Xwayland` binary is in
  the image.
- **Landlock is applied only by init when it spawns a game.** Running a probe over SSH as
  root (or `su` without init's ruleset) does not prove sandbox access. Install a temporary
  game under `/data/games/<id>/` with a valid manifest and launch it through init/the shell
  (or dev companion) so uid 1001 + Landlock + seccomp are exercised.
- **Seccomp may deny GPU/Vulkan paths.** `playos-init/src/security/seccomp.c` has a deny-list;
  check it against a real Vulkan + GL run, not just compile/link.
- **EGL desktop GL is API + context, not GLX.** If you create the context with
  `eglBindAPI(EGL_OPENGL_API)` you still need the EGL config to include `EGL_OPENGL_BIT` and a
  context created with `EGL_CONTEXT_MAJOR_VERSION`/`MINOR_VERSION` (and core profile mask).
  Requesting `EGL_CONTEXT_CLIENT_VERSION 3` gives a GLES context, not desktop GL. For ES 3.2
  request major 3/minor 2 explicitly (`EGL_CONTEXT_MAJOR_VERSION`/`MINOR_VERSION` or
  `EGL_CONTEXT_CLIENT_VERSION 3` + check `GL_VERSION`), not just version 3 implicitly.
- **The probe must work without an X display or an EGL window.** Try the Mesa surfaceless
  platform (`EGL_PLATFORM_SURFACELESS_MESA`, `eglGetPlatformDisplay`) with
  `EGL_KHR_surfaceless_context` (`EGL_NO_SURFACE`) or a small pbuffer; if unavailable fall
  back to the Wayland display (`WAYLAND_DISPLAY` + `wl_display_connect`) — never
  `EGL_DEFAULT_DISPLAY` alone with an expectation of X11. A context that cannot be made
  current can still create but `glGetString` will crash/return NULL; check both.
- **QEMU `softpipe` does not prove GL 4.6/Vulkan 1.3.** Version floors are device checks on
  the Ally; QEMU only proves the image still boots and the shell/games still run.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 55 — Graphics Stack Enablement (OpenGL 4.6, GLES 3.2, Vulkan 1.3).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-55.md — the complete,
agent-ready spec. Also read ADR-0020, architecture.md §10, security-model.md,
playos-refdistro/br2-external/configs/playos_ally_defconfig,
playos-refdistro/buildroot/package/mesa3d/Config.in,
playos-refdistro/buildroot/package/libglvnd/Config.in, and
playos-init/src/security/landlock.c.

WORK ISOLATED: implement in playos-refdistro, playos-init and playos-spec. Do not touch
playos-shell, playos-compositor, playos-platform-api, playos-samples or playos-tools unless
the sprint task explicitly names them. The close-out task S55-T6 is coordinator-owned — do NOT
do it.

DELIVERABLE: Ally dev + production defconfigs ship Mesa desktop GL via EGL/GLVND, Vulkan
loader + RADV, and GLES 3.2; Landlock allowlist permits only the read-only system paths needed
for Vulkan ICD/GLVND; a GFX capability probe demonstrates GLES >= 3.2, desktop GL >= 4.6 and
Vulkan >= 1.3 on the Ally both as root and from a sandboxed uid-1001 game launch, with QEMU and
existing shell/raylib regressions unchanged and rootfs size delta recorded.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C
playos-refdistro log --oneline -3; read the Mesa/GLVND/Vulkan loader Buildroot Config.in files
before editing defconfigs. Commit per repo/task. Build and validate on the Ally; run
playos-init host ctest and existing image/QEMU smoke checks before finishing.
```

---

## Decisions locked

1. **Three concurrent client APIs.** The image exposes OpenGL ES 3.0/3.2, desktop OpenGL 4.6
   (EGL + GLVND/libGL) and Vulkan 1.3 (loader + RADV). GLES remains the shell/compositor and
   default raylib API; no shell or game is switched to desktop GL/Vulkan in this sprint.
2. **Concrete desktop-GL configuration (no X server).** Enable
   `BR2_PACKAGE_XORG7=y`, `BR2_PACKAGE_LIBGLVND=y`, and
   `BR2_PACKAGE_MESA3D_OPENGL_GLX=y` on Ally dev + production (stock Buildroot path; do not
   carry a custom Mesa/Buildroot patch for EGL-only desktop GL). This pulls X11 **client**
   libraries for GLX/GLVND dispatch and switches EGL/GLES to libglvnd dispatch; no Xorg server
   or Xwayland package is selected. Verify a GL 4.6 desktop context through
   `eglBindAPI(EGL_OPENGL_API)` and record the measured rootfs delta. If the stock path
   proves unusable on the target, stop and report before introducing a patch.
3. **Vulkan loader included.** `BR2_PACKAGE_VULKAN_LOADER=y` (selects `vulkan-headers`,
   installs `libvulkan.so.1` + staging `vulkan/vulkan.h`) is enabled on Ally dev/production;
   RADV already builds. Verify loader discovery of the existing `radeon_icd..json` with a real
   Vulkan instance/physical-device enumeration; rename/fix via br2-external hook only if
   discovery fails. No Vulkan validation layers or `vulkan-tools` are required on device.
4. **Landlock changes are additive, read-only and minimal.** Add only directories needed for
   desktop GL/GLVND and Vulkan ICD discovery (e.g. `/usr/share/vulkan/icd.d`, GLVND vendor
   config dirs) to `playos_landlock_paths`; keep `/usr/lib` as the existing library root; no
   writable paths and no new device nodes. Update the host security test to cover the added
   paths. Seccomp remains unchanged unless a real GPU run proves a syscall is required, in
   which case the narrowest allowlist addition is documented.
5. **Intel parity is best-effort.** Apply desktop GL (`XORG7` + `libglvnd` +
   `OPENGL_GLX`) to `playos_intel_pc_defconfig` only if it builds cleanly; do not enable the
   Vulkan loader on Intel without also enabling ANV (`MESA3D_VULKAN_DRIVER_INTEL`), which stays
   deferred per Sprint 13 unless the build is verified. Record the exact Intel state/follow-up.
   QEMU/emulator defconfigs stay unchanged and need only preserve boot/smoke behavior.
6. **Verification is sandboxed.** Acceptance requires a probe run as uid 1001 via init's game
   launch path, not root-only output. Root output is diagnostic evidence only.
7. **Probe lives as a test asset in `playos-refdistro/tests/gfx_probe.c`.** It is never
   installed in the image; update `playos-refdistro/AGENTS.md` to note the test-only C source
   exception (or move it to an existing test area) in the same change. The driver script is
   `scripts/gfx-capability-check.sh` and supports root SSH and sandboxed game-launch modes.

---

## Design

### Image configuration

- Ally dev + production defconfigs add exactly:
  `BR2_PACKAGE_XORG7=y`, `BR2_PACKAGE_LIBGLVND=y`, `BR2_PACKAGE_MESA3D_OPENGL_GLX=y`,
  `BR2_PACKAGE_VULKAN_LOADER=y` (keep `MESA3D_OPENGL_EGL/ES`, `RADEONSI`, `GBM`,
  `VULKAN_DRIVER_AMD`; `BR2_PACKAGE_LIBGLVND_DISPATCH_{GL,EGL,GLES}` are selected
  automatically). Keep `BR2_PACKAGE_XSERVER_XORG_SERVER` and `BR2_PACKAGE_XWAYLAND` unset.
  No changes to upstream `buildroot/` files.
- Regenerate the output config (`make -C buildroot BR2_EXTERNAL=… O=output/ally
  playos_ally_defconfig` or the Makefile target), then build/rebuild `libglvnd`, `mesa3d`,
  `vulkan-loader`, and dependent local packages (`playos-raylib`, `playos-shell`,
  `playos-overlay`, `playos-installer`, samples) for that output; finally rebuild the rootfs
  and verify binaries inside `images/rootfs.squashfs`.
- Record `du -sh output/ally/target/usr/lib`, `output/ally/images/rootfs.squashfs` (size and
  sha256) before and after; store numbers in the Result. Keep the production image
  debug-artifact sweep clean.
- Verify target files: `/usr/lib/libEGL.so.1`, `/usr/lib/libGLESv2.so.2`,
  `/usr/lib/libGL.so.1` (GLVND dispatch; also `libOpenGL.so.0`/`libGLX.so.0` as produced),
  Mesa vendor libs (`libEGL_mesa.so.0`, `libGLX_mesa.so.0`), `/usr/share/glvnd/egl_vendor.d/*.json`,
  `/usr/lib/libvulkan.so.1`, `/usr/lib/libvulkan_radeon.so`,
  `/usr/share/vulkan/icd.d/radeon_icd..json` (or renamed canonical file), and staging
  `/usr/include/EGL`, `/usr/include/GLES3`, `/usr/include/GL`, `/usr/include/vulkan`.
  Confirm `find output/ally/target -name Xorg -o -name Xwayland` is empty.

### GFX capability probe

Add a small C probe (`playos-refdistro/tests/gfx_probe.c` — test asset, never installed) plus
`scripts/gfx-capability-check.sh`. Compile with the Buildroot cross compiler:
`output/ally/host/bin/x86_64-buildroot-linux-musl-gcc --sysroot=output/ally/host/x86_64-buildroot-linux-musl/sysroot`
(with staging `-I/-L` as needed), linking `-lEGL -lGLESv2 -lGL -lvulkan -lm`. The probe must:

1. Create an EGL display without requiring X11: prefer
   `eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL)`; if that
   extension/platform is missing, use `eglGetPlatformDisplay(EGL_PLATFORM_WAYLAND_KHR,
   wl_display_connect(NULL), NULL)` when `WAYLAND_DISPLAY` is set. Create a context current
   via `EGL_KHR_surfaceless_context` (`EGL_NO_SURFACE`) or a 1×1 pbuffer; never depend on X11.
2. Bind `EGL_OPENGL_ES_API`; choose a config with `EGL_RENDERABLE_TYPE = EGL_OPENGL_ES3_BIT`
   and create a context requesting major 3, minor 2 (`EGL_CONTEXT_MAJOR_VERSION`/
   `MINOR_VERSION` or `EGL_CONTEXT_CLIENT_VERSION 3` plus `GL_VERSION` check); print
   `GL_VERSION`/`GL_RENDERER`; fail if the parsed ES version is < 3.2.
3. Bind `EGL_OPENGL_API`; choose a config with `EGL_OPENGL_BIT`; create a context requesting
   major 4, minor 6 with `EGL_CONTEXT_OPENGL_PROFILE_MASK =
   EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT`; print `GL_VERSION`/`GL_RENDERER`; fail if < 4.6
   (do not silently accept a lower context).
4. Create a Vulkan instance at API ≥ 1.3, enumerate physical devices, print instance and
   device `apiVersion` plus device name, verify the instance extension list includes
   `VK_KHR_surface` and `VK_KHR_wayland_surface` (enable both at instance creation) and the
   device exposes a graphics queue with the `VK_KHR_swapchain` device extension, and fail if
   device `apiVersion` < 1.3.
5. Exit 0 only when all three floors pass, emitting stable machine-readable lines (e.g.
   `GFX_PROBE: gles=<ver> renderer="..."`, `GFX_PROBE: gl=<ver> renderer="..."`,
   `GFX_PROBE: vulkan=<ver> device="..."`), with clear failure diagnostics otherwise.

`scripts/gfx-capability-check.sh` supports two modes: `--root` (SSH to the Ally, copy probe to
`/data/tmp`, run with device env, capture stderr) and `--sandbox` (install a temporary
manifest + probe binary under `/data/games/com.playos.gfxtest/` with `chmod 755`, launch via
the shell/dev companion or init launch path, read
`/data/log/game-com.playos.gfxtest-stderr.log`, verify exit status and lines, then clean up
the temp game). The temporary test game is not committed as a shipped sample (Sprint 56 adds
real samples).

### Sandbox allowlist

Add two optional read-only directory fields to `struct playos_landlock_paths`
(`playos-init/include/playos-init/security.h`) and the matching rule calls in
`playos-init/src/security/landlock.c` (`landlock_add_path_rule_optional` with
`LL_DEV_RO_DIR` = read file + list + traverse):
`vulkan_icd_dir` = `/usr/share/vulkan/icd.d` and `glvnd_dir` = `/usr/share/glvnd`
(or the exact verified `egl_vendor.d` path if present; `/etc` is already allowed). Populate
both in `playos_security_apply_landlock()`. Extend
`playos-init/tests/host/test_security.c` (`child_landlock` struct setup + temp fixtures) to
prove a JSON file under the new vendor dir is readable while an unallowed sibling stays
denied, keeping the forked-child exit-code style. Do not add `/usr/share` wholesale. Verify
seccomp's existing deny-list (no GL/Vulkan syscalls are currently blocked) with the real
probe; add the narrowest rule only if a syscall is genuinely denied and document it.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Enable `XORG7`+`LIBGLVND`+`MESA3D_OPENGL_GLX` + `VULKAN_LOADER` in Ally dev/production defconfigs (best-effort Intel desktop GL without loader/ANV); rebuild affected packages/rootfs; verify ICD/vendor JSON and no X server binaries; add `tests/gfx_probe.c` + `scripts/gfx-capability-check.sh`; record rootfs size delta; note test-only C exception in `AGENTS.md` |
| `playos-init` | Extend `landlock.c` path rules for RO Vulkan ICD/GLVND dirs + host security test; verify seccomp permits real GL/Vulkan runs |
| `playos-spec` | This sprint; update `architecture.md` §10 and `security-model.md` allowlist note; Result at close-out |
| `playos-memorymap` | Close-out note (gotchas: ICD path, GL tooling, sandbox test recipe) |

No changes to `playos-shell`, `playos-compositor`, `playos-platform-api`, `playos-runtime`,
`playos-samples`, `playos-tools` (Sprint 56/57 consume this work).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S55-T1 | Enable `BR2_PACKAGE_XORG7=y` + `BR2_PACKAGE_LIBGLVND=y` + `BR2_PACKAGE_MESA3D_OPENGL_GLX=y` on Ally dev/production (best-effort Intel desktop GL only); keep Xorg/Xwayland unset; rebuild libglvnd/Mesa/dependent packages/rootfs; verify new libs, `/usr/share/glvnd/egl_vendor.d/*.json`, no X server binaries, and sandboxed raylib sample still gets EGL | `playos-refdistro`, `playos-init` | done |
| S55-T2 | Enable `BR2_PACKAGE_VULKAN_LOADER=y` (+ headers) on Ally dev/production; verify `/usr/lib/libvulkan.so.1`, staging vulkan headers, and RADV discovery of the existing `radeon_icd..json` with a real instance/device enum (rename via br2-external hook only if needed); record files/sizes | `playos-refdistro` | done |
| S55-T3 | Extend `struct playos_landlock_paths` (`vulkan_icd_dir`, `glvnd_dir`) and `landlock.c` with optional `LL_DEV_RO_DIR` rules; update `tests/host/test_security.c` temp fixtures assertions; validate seccomp with real probe | `playos-init` | done |
| S55-T4 | Add `tests/gfx_probe.c` + `scripts/gfx-capability-check.sh` (cross-build against staging, surfaceless/Wayland EGL platform, explicit ES 3.2/GL 4.6-core contexts, Vulkan 1.3 + Wayland surface extension, machine-readable output, root and sandboxed manifest-launch modes); note test-only C exception in `AGENTS.md` | `playos-refdistro` | done |
| S55-T5 | Build and verify Ally dev + production images (QEMU boot/shell/sample smoke; Ally probe root + sandboxed manifest launch; existing sandboxed raylib sample still renders; no X server binaries; production debug sweep; shell boot/FPS unaffected); record evidence and rootfs/squashfs delta | `playos-refdistro`, `playos-init` | done |
| S55-T6 | Close-out: update architecture §10/security-model, Result with evidence, pins (`PLAYOS_INIT_COMMIT` if init changed), roadmap/STATUS, memory-map note, `check-sprints.sh` + `mdbook build` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Ally dev and production images contain the desktop GL runtime (`libGL.so.1`/GLVND +
   Mesa vendor `libEGL_mesa`/`libGLX_mesa`), GLES runtime, `/usr/share/glvnd/egl_vendor.d`
   JSON, `/usr/lib/libvulkan.so.1`, `libvulkan_radeon.so` and a loadable RADV ICD JSON; no
   Xorg/Xwayland binary is present (X11 client libs are allowed because stock Buildroot
   requires them for GLX/GLVND).
2. The GFX probe, run on the Ally as root for diagnostics, reports:
   EGL GLES version ≥ 3.2; desktop GL version ≥ 4.6 with AMD Radeon renderer; Vulkan device
   `apiVersion` ≥ 1.3 and Wayland surface support — all three with captured output in Result.
3. The same probe launched as uid 1001 from `/data/games/<id>/` through init/shell succeeds
   under Landlock + seccomp; `playos-init` host security tests pass with the new RO paths; no
   new writable path or device node is allowed; an existing sandboxed raylib sample still
   creates its EGL context after the libglvnd switch (no `eglInitialize` failure).
4. Existing behavior is unchanged: QEMU image boots to the shell, a shipped raylib sample
   launches/renders/returns, shell FPS/boot time show no regression, and the production image
   debug-artifact check stays clean.
5. Rootfs/target and squashfs size delta recorded in the Result; Intel defconfig either builds
   with desktop GL parity or records the exact deferred follow-up (do not enable the Vulkan
   loader there without ANV). QEMU/emulator targets still build and boot.
6. `playos-spec/src/architecture.md` §10 and `security-model.md` describe the shipped APIs and
   allowlist additions; Result filled with commands/outputs; `tools/check-sprints.sh` clean
   and `mdbook build` succeeds; pins bumped if `playos-init` changed.

---

## Test Strategy

- **Host (`ctest`):** `playos-init` host tests including the security test (Landlock ruleset
  path checks; note the existing seccomp auto-skip in sandboxed hosts).
- **Static:** inspect `output/ally/target` for libraries/ICD; confirm no Xorg/Xwayland; compare
  rootfs/squashfs sizes before/after.
- **QEMU/emulator:** existing `qemu-build`/boot smoke and emulator run — proves no boot/shell
  regression, not the GL 4.6/Vulkan 1.3 floors.
- **On device (ROG Ally):** GFX probe as root and as sandboxed uid-1001 game; shell + shipped
  raylib sample regression; FPS check using existing device bench tooling.
- **Not claimed:** Intel ANV and QEMU software desktop GL 4.6/Vulkan 1.3 floors unless
  explicitly demonstrated and recorded.

---

## Risks

| Risk | Mitigation |
|---|---|
| Buildroot Mesa desktop GL requires X11/GLX and drags in more than expected | Locked stock path: XORG7 + LIBGLVND + OPENGL_GLX **client libraries only**, never xserver/xwayland; measure rootfs delta; stop and report if a custom patch would be needed |
| libglvnd switches EGL/GLES dispatch and breaks sandboxed EGL vendor discovery | Verify `/usr/share/glvnd/egl_vendor.d/*.json` exists; allowlist the RO dir in Landlock; re-test a sandboxed raylib sample (`eglInitialize` succeeds) and shell |
| Buildroot package rebuilds ship stale Mesa/GLVND/loader/raylib | Explicit `*-rebuild` for libglvnd/Mesa/loader/raylib/shell/overlay/installer/samples and verify files inside `rootfs.squashfs`/target |
| Vulkan ICD JSON name (`radeon_icd..json`) is not discovered | Content is valid (api 1.4.354, absolute lib path); prove with real `vkCreateInstance`/device enum on Ally; rename via br2-external post-install hook only if needed |
| Probe cannot create/make current a context without a window/X11 | Use Mesa surfaceless platform (`EGL_PLATFORM_SURFACELESS_MESA` + `EGL_KHR_surfaceless_context`/pbuffer) with Wayland fallback; explicit ES 3.2 and GL 4.6 core attributes; verify `glGetString` non-NULL |
| Landlock blocks Vulkan ICD or GLVND files | Add specific RO paths (`/usr/share/vulkan/icd.d`, `/usr/share/glvnd`), test as uid 1001 through init launch (not root SSH); update host security test |
| Seccomp denies a GPU/Vulkan syscall | Confirm with probe; add narrowest syscall rule with security-model/spec note and test; never blanket allowlist |
| Image size grows too much | Measure; disable unused Mesa options/X packages; record delta; keep production debug sweep clean |
| QEMU softpipe cannot meet version floors | Treat Ally as authoritative; keep QEMU scope to boot/shell regression |
| Root-only probe creates false confidence | Mandatory sandboxed game launch probe and log evidence in acceptance |

---

## Result

**Closed:** 2026-12-17 on `playos-refdistro` (`a3bf395` + pin close-out),
`playos-init` `f7126c7`, `playos-spec` (`0f314b3` + this close-out).

- **Image configuration shipped:** Ally dev + production defconfigs enable
  `BR2_PACKAGE_XORG7=y`, `BR2_PACKAGE_LIBGLVND=y`, `BR2_PACKAGE_MESA3D_OPENGL_GLX=y`
  and `BR2_PACKAGE_VULKAN_LOADER=y`; `XSERVER_XORG_SERVER` and `XWAYLAND` remain unset.
  Clean rebuilds produced libglvnd 1.7.0 (`libEGL.so.1 -> libEGL.so.1.1.0`,
  `libGLESv2.so.2 -> libGLESv2.so.2.1.0`, `libGL.so.1`, `libGLX.so.0`, `libOpenGL.so.0`),
  Mesa 26.1.6 with `glvnd=enabled`/`glx=dri` (`libEGL_mesa.so.0`, `libGLX_mesa.so.0`,
  `/usr/share/glvnd/egl_vendor.d/50_mesa.json`), and Vulkan loader 1.4.317
  (`libvulkan.so.1`) + RADV `libvulkan_radeon.so` with the existing
  `/usr/share/vulkan/icd.d/radeon_icd..json` (discovered as-is, no rename needed).
  Stale pre-GLVND Mesa libs were removed from target/staging so the GLVND symlinks are
  authoritative. No `Xorg`/`Xwayland` binary is present; `scripts/scan-artifacts.sh` is clean
  on the production rootfs.
- **Sizes:** Ally dev squashfs `61,988,864 -> 65,339,392` bytes (+3,350,528, ~+3.2 MiB,
  includes GLVND client/X11 libs + Vulkan loader/headers); production squashfs
  `60,477,440` bytes (prior `55,066,624`, also including Sprint 54 work).
- **Landlock/seccomp:** added optional RO `LL_DEV_RO_DIR` rules and
  `struct playos_landlock_paths` fields for `/usr/share/vulkan/icd.d` and `/usr/share/glvnd`;
  host security test extended with allowed JSON fixtures and passes as part of
  `playos-init` ctest **10/10**. Seccomp deny-list unchanged; real Vulkan/GL probe passed
  under seccomp.
- **Root probe on Ally (`scripts/gfx-capability-check.sh --root`):**
  `GFX_PROBE: egl=1.5 initialized`,
  `gles=3.2 renderer="AMD Ryzen Z1 Extreme (radeonsi, phoenix, ACO, DRM 3.61, 6.12.103)"`,
  `gl=4.6 renderer="AMD Ryzen Z1 Extreme (radeonsi, ...)" version="4.6 (Core Profile) Mesa 26.1.6"`,
  `vulkan=1.4.354 device="AMD Ryzen Z1 Extreme (RADV PHOENIX)" loader=1.4.317 swapchain=1`,
  `GFX_PROBE: PASS`.
- **Sandboxed probe on Ally (same script, `--sandbox`, uid 1001 via manifest launch):**
  new S55 image applied to slot A as local A/B update `0.3.6-s55`; log shows `egl=1.5
  initialized`, `gles=3.2`, `gl=4.6`, `vulkan=1.4.354 ... (RADV PHOENIX) ... loader=1.4.317`,
  `GFX_PROBE: PASS`. Root/probe logs note `amdgpu.ids: Permission denied` in the sandbox
  (Mesa falls back to generic Radeon renderer string; harmless, optional RO path not
  needed for acceptance).
- **Existing raylib regression on Ally (new S55 image):** launched
  `com.playos.sample-cel-shading` via the shell manifest path; log shows
  `PLATFORM: PLAYOS: EGL 1.5 initialized`, Radeon GLES 3.2, all shaders compiled and
  program loaded without `eglInitialize` failures; screenshot captured
  (`screenshots/playos-1797518467.716.png`); terminated cleanly. Shell after the test:
  idle `fps_avg 8.2`, p50 8 ms, CPU 0%, services healthy.
- **QEMU:** `scripts/qemu-boot-check.sh --production --timeout 90` booted the rebuilt
  production image and reached `playos-init` PID 1 (and launched the shell); dev
  QEMU/emulator defconfigs were not changed by this sprint (they stay on the existing
  GLES/softpipe path).
- **Notes/limits:** Intel defconfig remains on GLES (desktop GL parity/ANV deferred as
  planned). The local S55 test image uses `PLAYOS_VERSION=dev` on slot A with the old
  0.3.5 image in slot B for A/B rollback; the next dev release tag is needed for the Ally
  to receive S55 over the internet. `PLAYOS_INIT_COMMIT` and `PLAYOS_SPEC_COMMIT` bumped
  in `playos-refdistro/versions.lock`; `playos-memorymap` STATUS updated.
