# Sprint 55 — Graphics Stack Enablement (OpenGL 4.6, GLES 3.2, Vulkan 1.3)

**Goal:** Make PlayOS images ship and expose the three Mesa client APIs the ROG Ally hardware
already supports — OpenGL ES 3.2, desktop OpenGL 4.6 through EGL/GLVND, and Vulkan 1.3 through
the Khronos loader + RADV — while keeping the compositor/shell default on GLES, keeping the
security model intact, and proving each API from a sandboxed game context.

**Primary outcome:** On the ROG Ally, a sandboxed uid-1001 probe launched through init obtains
an EGL GLES 3.2 context, an EGL desktop OpenGL 4.6 context, and a Vulkan 1.3 device, with the
expected renderer strings, from a single image; QEMU/emulator and existing raylib games are
unaffected.

**Status:** 🟡 Specified (2026-12-16) — implementation not started.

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
  `libvulkan.so.1` loader** and no `libGL`/GLVND. The ICD filename looks malformed
  (`radeon_icd..json`); verify the loader actually discovers it (or fix the packaging).
- Buildroot's Mesa only exposes desktop GL through `BR2_PACKAGE_MESA3D_OPENGL_GLX`, which
  `depends on BR2_PACKAGE_XORG7` and selects `MESA3D_NEEDS_X11`; `libglvnd` enables its GL
  dispatch (`glx=enabled`) through `BR2_PACKAGE_LIBGLVND_DISPATCH_GL` and requires X11
  client/proto packages. There is no upstream Buildroot option for EGL-only desktop GL.
  Sprint 55 must decide between: (a) a small `br2-external` Mesa/Buildroot configuration path
  that enables desktop GL via EGL/GLVND without X11, or (b) enabling `BR2_PACKAGE_XORG7` +
  `libglvnd` + `OPENGL_GLX`, accepting X11 client libraries but **no** X server/Xwayland in
  the image. Measure the rootfs delta and record the choice in the Result.
- Mesa is 26.1.6; RDNA3 (`radeonsi` / RADV) supports desktop GL 4.6, GLES 3.2 and Vulkan 1.3+.
  QEMU/emulator defconfigs use `softpipe` only; they are not required to meet the version
  floors.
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
  `/etc/vulkan/icd.d`). The existing rootfs JSON is `radeon_icd..json` — do not assume the
  loader accepts it; inspect the file name/content and verify with a real instance creation.
- **Landlock is applied only by init when it spawns a game.** Running a probe over SSH as
  root (or `su` without init's ruleset) does not prove sandbox access. Install a temporary
  game under `/data/games/<id>/` with a valid manifest and launch it through init/the shell
  (or dev companion) so uid 1001 + Landlock + seccomp are exercised.
- **Seccomp may deny GPU/Vulkan paths.** `playos-init/src/security/seccomp.c` has a deny-list;
  check it against a real Vulkan + GL run, not just compile/link.
- **EGL desktop GL is API + context, not GLX.** If you create the context with
  `eglBindAPI(EGL_OPENGL_API)` you still need the EGL config to include `EGL_OPENGL_BIT` and a
  context created with `EGL_CONTEXT_MAJOR_VERSION`/`MINOR_VERSION` (and core profile mask).
  Requesting `EGL_CONTEXT_CLIENT_VERSION 3` gives a GLES context, not desktop GL.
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
2. **No X server.** Desktop GL is made available for Wayland/EGL clients; if Buildroot's Mesa
   path pulls X11 client libraries for GLX/GLVND, that is allowed and measured, but no Xorg
   server or Xwayland is shipped. Prefer the smallest configuration that yields a GL 4.6
   desktop context through `eglBindAPI(EGL_OPENGL_API)`.
3. **Vulkan loader included.** `BR2_PACKAGE_VULKAN_LOADER` (+ `vulkan-headers`) is enabled on
   Ally dev/production; RADV already builds; ICD JSON discovery is verified (and fixed if the
   `radeon_icd..json` name is wrong). No Vulkan validation layers are required on device.
4. **Landlock changes are additive, read-only and minimal.** Add only directories needed for
   desktop GL/GLVND and Vulkan ICD discovery (e.g. `/usr/share/vulkan/icd.d`, GLVND vendor
   config dirs) to `playos_landlock_paths`; keep `/usr/lib` as the existing library root; no
   writable paths and no new device nodes. Update the host security test to cover the added
   paths. Seccomp remains unchanged unless a real GPU run proves a syscall is required, in
   which case the narrowest allowlist addition is documented.
5. **Intel parity is best-effort.** Apply desktop GL + Vulkan loader to
   `playos_intel_pc_defconfig` if the same configuration builds without new surprises; Intel
   ANV (`MESA3D_VULKAN_DRIVER_INTEL`) may remain deferred per Sprint 13 and be recorded as a
   follow-up. QEMU/emulator defconfigs need only preserve their existing boot/smoke behavior.
6. **Verification is sandboxed.** Acceptance requires a probe run as uid 1001 via init's game
   launch path, not root-only output. Root output is diagnostic evidence only.

---

## Design

### Image configuration

- Ally dev + production defconfigs gain the desktop GL and Vulkan loader selections, plus any
  required Mesa/Buildroot patch/selection in `br2-external` (no changes to upstream Buildroot
  in `buildroot/` unless applied through a documented `br2-external` patch; prefer
  `br2-external` config + package patch hooks).
- Record `du -sh output/ally/target/usr/lib` / squashfs size before and after; target a
  minimal delta and store the numbers in the Result. Keep production image debug-artifact
  sweeps clean (`production-build.yml` assertion).
- Verify the target contains: `libEGL.so.1`, `libGLESv2.so`, desktop GL entry (`libGL.so.1`
  and/or GLVND dispatch + Mesa vendor lib), `libvulkan.so.1`, `libvulkan_radeon.so` and a
  loadable ICD JSON.

### GFX capability probe

Add a small C probe (e.g. `playos-refdistro/tests/gfx_probe.c` plus a script
`scripts/gfx-capability-check.sh` that cross-compiles it against `output/ally` staging and
deploys it for device runs). The probe must:

1. Open an EGL display on the default platform (surfaceless/device) and bind
   `EGL_OPENGL_ES_API`; create an ES 3.2 context (or highest available ≥3) and print
   `GL_VERSION`/`GL_RENDERER`; fail if GLES < 3.2.
2. Bind `EGL_OPENGL_API`; create a desktop GL context requesting 4.6 core (fall back to 4.5
   and report, but fail acceptance if <4.6); print `GL_VERSION`/`GL_RENDERER`; fail if <4.6.
3. Create a Vulkan instance and enumerate physical devices; print instance/device API
   versions and `VK_KHR_wayland_surface` availability; fail if device apiVersion < 1.3.
4. Exit 0 only when all three floors pass, with a stable machine-readable summary line per API
   for the Result section.

The script should support two modes: root/SSH (diagnostic) and sandboxed game launch (install a
temporary manifest+binary under `/data/games/<id>/`, launch it, collect its stderr/log). The
temporary test game is not committed as a shipped sample (Sprint 56 adds real samples).

### Sandbox allowlist

Extend the path-construction struct in `playos-init/src/security/landlock.c` with the minimal
read-only directories the probe needs when running as uid 1001; add matching host test
expectations in `playos-init/tests/` (the security test must keep its forked-child style).
Do not add `/usr/share` wholesale; add the specific ICD/GLVND directories.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Enable desktop GL + GLVND + Vulkan loader in Ally dev/production (and best-effort Intel) defconfigs; fix/verify ICD JSON; add GFX probe + capability check script; record rootfs size delta; update build docs/README target notes |
| `playos-init` | Extend `landlock.c` path rules for RO Vulkan ICD/GLVND dirs + host security test; verify seccomp permits real GL/Vulkan runs |
| `playos-spec` | This sprint; update `architecture.md` §10 and `security-model.md` allowlist note; Result at close-out |
| `playos-memorymap` | Close-out note (gotchas: ICD path, GL tooling, sandbox test recipe) |

No changes to `playos-shell`, `playos-compositor`, `playos-platform-api`, `playos-runtime`,
`playos-samples`, `playos-tools` (Sprint 56/57 consume this work).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S55-T1 | Implement desktop GL enablement: choose minimal EGL/GLVND path vs X11-client-libs+GLX path; update Ally dev/production defconfigs (and Intel if safe); rebuild Mesa/GLVND; verify `libGL`/EGL desktop context works with no X server in image | `playos-refdistro` | not started |
| S55-T2 | Enable Vulkan loader + headers on Ally dev/production; verify/fix RADV ICD JSON and loader discovery; record staging/target files and package size | `playos-refdistro` | not started |
| S55-T3 | Extend Landlock allowlist for Vulkan ICD/GLVND RO paths and update `playos-init` host security tests; validate seccomp against GL/Vulkan probe | `playos-init` | not started |
| S55-T4 | Add GFX capability probe + cross-build/deploy script; support root diagnostic and sandboxed uid-1001 launch; assert floors GLES 3.2 / GL 4.6 / Vulkan 1.3 and emit summary lines | `playos-refdistro` | not started |
| S55-T5 | Build and verify Ally dev + production images (QEMU boot/shell/sample smoke; Ally probe root + sandboxed; existing raylib sample Playback/perf unaffected); record evidence and rootfs delta | `playos-refdistro`, `playos-init` | not started |
| S55-T6 | Close-out: update architecture §10/security-model, Result with evidence, pins (`PLAYOS_INIT_COMMIT` if init changed), roadmap/STATUS, memory-map note, `check-sprints.sh` + `mdbook build` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Ally dev and production images contain the desktop GL runtime (`libGL.so.1`/GLVND +
   Mesa vendor), GLES runtime, `libvulkan.so.1`, `libvulkan_radeon.so` and a loadable RADV ICD
   JSON; no Xorg/Xwayland binary is present (client libs are allowed if required by Buildroot).
2. The GFX probe, run on the Ally as root for diagnostics, reports:
   EGL GLES version ≥ 3.2; desktop GL version ≥ 4.6 with AMD Radeon renderer; Vulkan device
   `apiVersion` ≥ 1.3 and Wayland surface support — all three with captured output in Result.
3. The same probe launched as uid 1001 from `/data/games/<id>/` through init/shell succeeds
   under Landlock + seccomp; `playos-init` host security tests pass with the new RO paths; no
   new writable path or device node is allowed.
4. Existing behavior is unchanged: QEMU image boots to the shell, a shipped raylib sample
   launches/renders/returns, shell FPS/boot time show no regression, and the production image
   debug-artifact check stays clean.
5. Rootfs size delta is recorded in the Result; Intel defconfig either builds with desktop GL
   parity or records the exact deferred follow-up (ANV/other). QEMU/emulator targets still
   build and boot.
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
| Buildroot Mesa desktop GL requires X11/GLX and drags in more than expected | Prefer EGL/GLVND without X11 via minimal `br2-external` patch; fallback to glvnd + XORG7 **libraries only**, never xserver/xwayland; measure rootfs delta and document decision |
| Buildroot package rebuilds ship stale Mesa/GLVND/loader | Explicit `*-rebuild` per package and verify files inside `rootfs.squashfs`/target |
| Vulkan ICD JSON name/content is broken (`radeon_icd..json`) | Fix packaging/deployment or ICD path; prove with real `vkCreateInstance`/device enumeration on Ally |
| Landlock blocks Vulkan ICD or GLVND files | Add specific RO paths, test as uid 1001 through init launch (not root SSH); update host security test |
| Seccomp denies a GPU/Vulkan syscall | Confirm with probe; add narrowest syscall rule with security-model/spec note and test; never blanket allowlist |
| Image size grows too much | Measure; disable unused Mesa options/X packages; record delta; keep production debug sweep clean |
| QEMU softpipe cannot meet version floors | Treat Ally as authoritative; keep QEMU scope to boot/shell regression |
| Root-only probe creates false confidence | Mandatory sandboxed game launch probe and log evidence in acceptance |

---

## Result

**Closed:** TBD at close-out.
