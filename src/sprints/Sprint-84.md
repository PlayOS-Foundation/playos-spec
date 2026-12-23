# Sprint 84 — Buildroot and Graphics Stack Refresh

**Goal:** Move the PlayOS Buildroot pin from the 2026-08 master snapshot to the 2026-12
master snapshot (`b13b064`, `2027.02-git`) so the image on Linux 7.4 ships Mesa 26.3.2
(RadeonSI + RADV/ACO), linux-firmware 20261124, wayland-protocols 1.50, wpa_supplicant
2.12.2, curl 8.24.0 and the refreshed platform packages, with 7.4-native kernel headers —
without changing application code or regressing hardware, sandbox or A/B update behaviour.

**Primary outcome:** `versions.lock` pins Buildroot `b13b064…`; all five defconfigs resolve
with kernel 7.4 plus the `7.4.x` custom headers series; QEMU, emulator, Intel PC, Ally dev
and Ally production build on kernel 7.4 with Mesa 26.3.2 and linux-firmware 20261124
verified inside the rootfs; QEMU/emulator/update suites pass; the Ally installed-path dev
image boots with the new graphics stack and passes `gfx_probe`/WSI/cel-shading/Raylib and
hardware checks; A/B update and tamper rejection are revalidated; evidence is recorded.

**Status:** ✅ Complete (2026-12-23) — all five targets built and validated; Ally installed-path
graphics/hardware/A-B verification passed.

**Sequencing:** Requires [Sprint 83](Sprint-83.md) complete and merged (done: Linux 7.4,
headers-as-kernel, `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y`). Touches
`playos-refdistro` (Buildroot pin, five defconfigs, any `br2-external` compatibility fixes,
validation), `playos-spec` (this sprint + close-out) and `playos-memorymap` (status/pins at
close-out). No expected changes to `playos-init`, `playos-compositor`, `playos-shell`,
`playos-platform-api`, `playos-runtime`, `playos-samples` or `playos-tools`. Independent of
the shell motion lanes S81/S82 (shell binaries are rebuilt but not edited).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [`playos-refdistro/AGENTS.md`](../../playos-refdistro/AGENTS.md),
this sprint, `playos-refdistro/versions.lock`, the `setup:` target in
`playos-refdistro/Makefile`, the five `br2-external/configs/playos_*_defconfig` files,
`br2-external/board/patches/linux/0001-c23-bool-fix.patch`, the board hash files under
`br2-external/board/patches/`, and the [Sprint 83](Sprint-83.md) Result.

### State of the world (condensed — still authoritative)

- `versions.lock` pins `BUILDROOT_COMMIT=d38b4915e9437c5492836914c0a0fff12b4f1031`
  (`2026.08-git`, 2026-08-10), kernel `7.4` (SHA-256 `59e4a449…`), and the PlayOS component
  commits. Buildroot transitively pins the toolchain and all third-party packages.
  `buildroot/` is a gitignored checkout; `make setup` fetches/checks out `BUILDROOT_COMMIT`.
- All five defconfigs use `BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="7.4"`,
  `BR2_KERNEL_HEADERS_AS_KERNEL=y` and
  `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y`. On the new Buildroot, `..._CUSTOM_7_1`
  means **7.1.x**; the 7.4 choice is `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_4=y`
  ("7.4.x or later", selects `BR2_TOOLCHAIN_HEADERS_AT_LEAST_7_4`).
- Current shipped versions (from `output/ally/build`): Mesa 26.1.6 (LLVM disabled; RadeonSI
  + RADV/ACO; `/usr/lib/libvulkan_radeon.so`), Vulkan headers/loader 1.4.317, libdrm
  2.4.134, linux-firmware 20260519 (675 AMDGPU files, ~110 MB target), wlroots 0.20.0,
  wayland 1.24.0, wayland-protocols 1.48, libinput 1.31.3, libxkbcommon 1.9.2, alsa-lib
  1.2.16.1 / alsa-utils 1.2.16, wpa_supplicant 2.11, dhcpcd 10.2.4, wireless-regdb
  2026.05.30, curl 8.21.0, OpenSSL 3.6.3, GCC 15.3.0, binutils 2.45.1, musl 1.2.6,
  busybox 1.38.0; Raylib 6.0 is vendored in `playos-shell`.
- **Target Buildroot:** `b13b064aaa1de5ef25ac898e83ca7380bb959a0f` (2026-12-21,
  `2027.02-git`). It ships Mesa 26.3.2 (mesa3d-headers 26.3.2), linux-firmware 20261124,
  wlroots 0.20.2, wayland-protocols 1.50, wpa_supplicant 2.12.2, dhcpcd 10.5.3, curl
  8.24.0, wireless-regdb 2026.09.03, ca-certificates 20260816+nmu1, libopenssl 3.5.10,
  binutils 2.46.1 (default), GCC 15.3.0, musl 1.2.6, busybox 1.38.0. Unchanged:
  libdrm 2.4.134, Vulkan headers/loader 1.4.317, wayland 1.24.0, libinput 1.31.3,
  libxkbcommon 1.9.2, ALSA 1.2.16.x.
- **Fallback Buildroot:** the `2026.11` release tag (tag object `a5436d36…`, commit
  `fdd5941e9753447802dc5fdcd67da3fc31f86659`) ships Mesa 26.2.8, linux-firmware 20261019,
  wlroots 0.20.2, wpa_supplicant 2.12, curl 8.23.0 and only supports up to a
  `..._CUSTOM_7_3=y` ("7.3.x or later") header series — no 7.4 header symbol. Use only if
  the master snapshot is blocked and record the reason.
- Buildroot master's Mesa recipe moved Rusticl/OpenCL handling
  (`BR2_PACKAGE_MESA3D_RUSTICL` replaces the old OpenCL symbol). A scratch resolution of all
  five defconfigs against `b13b064` after switching the header series to `7_4` succeeds with
  no warnings or rejected symbols; still re-run the resolution after any defconfig edit.
- Kernel 7.4 board files remain: `br2-external/board/patches/linux/0001-c23-bool-fix.patch`,
  `board/patches/linux/linux.hash`, `board/patches/linux-headers/linux-headers.hash`. Verify
  the C23 patch is still applied and both tarball hash checks still print `OK`.
- Upstream versions newer than the Buildroot pin (Mesa 26.3.3, Vulkan 1.4.370, wayland
  1.26.0, libinput 1.33.1, libxkbcommon 1.13.3, wlroots 0.20.3, Raylib 6.2, GCC 16.2) are
  **deferred** — this sprint uses the Buildroot pin only.
- Device state after Sprint 83 (2026-12-22): Ally `192.168.0.115` is reachable over SSH
  (ICMP filtered), running 7.4 dev on installed slot **b** (`playos.installed=1`), slot
  **a** is `0.3.21`/6.12 good. The next update writes slot a; slot b remains the rollback
  target. Live-USB flashing for dev/production remains parked (needs explicit authorization).
- QEMU shell-driven update E2E needs KVM; under TCG it can hit the script's 1200 s timeout.
  In this workspace `/dev/kvm` access was granted with
  `sudo setfacl -m u:$USER:rw /dev/kvm` (equivalent to `usermod -aG kvm` + relogin).

### Gotchas that will cost hours

- **Header series symbol changed.** Replace
  `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y` with
  `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_4=y` in all five defconfigs. Leaving `7_1` tells
  Buildroot the headers are 7.1.x and mis-gates packages.
- **Buildroot checkout vs pin.** `buildroot/` is ignored by git; update it with `make setup`
  (it fetches/checks out `BUILDROOT_COMMIT`). Never hand-edit `buildroot/` files in a change
  set; the pin in `versions.lock` is the contract. Old checkouts may still have the retired
  `https://git.buildroot.net/buildroot` remote and fail the fetch; point `origin` at
  `https://github.com/buildroot/buildroot.git` (`BUILDROOT_SOURCE`) or remove `buildroot/`
  and let `make setup` clone it.
- **Stale host-python stamps across the Python 3.14 → 3.15 bump.** Existing
  `output/<target>/build/host-python-*` dirs from the old Buildroot carry `.stamp_*` files,
  so packages like `host-python-flit-core` are not reinstalled into the new
  `host/lib/python3.15/site-packages`. The build then fails with
  `ModuleNotFoundError: No module named 'flit_core'` in `host-python-installer`. Remove the
  old `output/<target>/build/host-python-*` dirs (keep the new `host-python3-3.15.3`), and
  delete stale console scripts under `output/<target>/host/bin` whose shebang references
  Python (including `#!/usr/bin/env python3`, e.g. `meson`, as well as `pyproject-build`,
  `wheel`, `cython`), or the installer fails with `FileExistsError: File already exists:
  …/host/bin/pyproject-build` or `…/host/bin/meson`. The same applies to stale docs under
  `output/<target>/host/share/man` (e.g. `man1/meson.1`). Cleaning the target output avoids
  all of these.
- **OpenSSL shifts 3.6.3 → 3.5.10 (LTS).** This is Buildroot's selection, not a typo. Re-run
  the update/TLS E2E paths (`qemu-update-e2e`, `qemu-shell-update-e2e`) and the HTTPS
  fetch/verify checks; record the version change rather than silently overriding it.
- **Binutils 2.45.1 → 2.46.1 and a full toolchain rebuild.** Expect a long build; caches
  keyed on the toolchain will miss. Verify versions inside the rootfs/image, not just the
  build log (`G-006`, `RECIPES/07-rebuild-stale-package.md`). Binutils 2.46 also made
  `objcopy --target=TARGET` strict: cross-format EFI conversion now needs
  `--output-target=efi-app-x86_64` (the failure is `playos-boot.so: file format not
  recognized`). `playos-boot.mk` and `scripts/qemu-boot-manager-check.sh` were updated for
  this; check any new objcopy invocation.
- **Mesa 26.3 RADV/radeonsi changes are not proven by a boot.** Run the actual graphics
  evidence: `gfx_probe` as root and in the game sandbox, raw `gl-wsi`/`vulkan-wsi` samples,
  `cel-shading`, Raylib ES3 + GL43 probes, and shell rendering/PERF.
- **The emulator needs a staged game payload.** `emulator-run` takes `--game-dir` with a
  built musl game (`manifest.json` + `bin/game`); `output/ally/target/usr/share/playos/games/`
  exists only after `make ally-build` (or use the SDK's
  `sdk/scripts/build-emulator.sh <sample-dir>`). Run emulator validation after the Ally build
  or prepare an SDK payload first.
- **linux-firmware grows.** The target already carries ~110 MB of AMDGPU firmware; measure
  dev/prod `rootfs.squashfs` sizes and the boot timeline before/after.
- **Buildroot master is a moving snapshot.** Pin the exact commit `b13b064…`; do not use a
  branch. If it is regressed, switch to the `2026.11` fallback commit above (and the `7_3`
  headers series) and record the decision in the Result.
- **Local PlayOS packages may hit Buildroot API changes.** `br2-external/package/playos-*`
  and board post-build scripts are the only code expected to need compatibility edits; keep
  fixes in `playos-refdistro`.
- **Do not pass `-initrd` to QEMU for PlayOS dev kernels.** All defconfigs set
  `BR2_TARGET_ROOTFS_INITRAMFS=y`, so Buildroot embeds the real `rootfs.cpio` in the kernel
  (`CONFIG_INITRAMFS_SOURCE`). Passing the same cpio again via `-initrd` unpacks the rootfs
  twice; with the larger S84 image this fails in `do_populate_rootfs` with a kernel panic
  `write error` (observed in QEMU boot-check). The QEMU/emulator scripts were updated to
  drop the redundant `-initrd`.
- **QEMU shell E2E timing.** Use KVM (see above); under TCG it will hit the 1200 s timeout
  after the download step and look like a shell-restart failure.
- **Ally update path and authorization.** Applying a dev bundle writes the inactive slot;
  keep slot b healthy as rollback. Do not flash USB devices without explicit human
  authorization.
- **`build-install-kernel.sh` mutates the Ally config temporarily** (`playos.live=1` ↔
  `playos.installed=1`); check `git status` after running it.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 84 — Buildroot and Graphics Stack Refresh.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-84.md — the complete,
agent-ready spec. Also read playos-refdistro/AGENTS.md, versions.lock, the Makefile setup
target, the five br2-external/configs/playos_*_defconfig files, the board patch/hash files
and the Sprint 83 Result.

WORK ISOLATED: implement only in playos-refdistro. playos-spec, playos-memorymap and
playos-reference-devices are read-only except for the coordinator-owned close-out S84-T5 —
do NOT do it.

DELIVERABLE: Buildroot pinned to b13b064aaa1de5ef25ac898e83ca7380bb959a0f, all five
defconfigs updated to BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_4 with kernel 7.4 unchanged;
QEMU, emulator, Intel PC, Ally dev and Ally production built and verified with Mesa 26.3.2,
linux-firmware 20261124, wlroots 0.20.2, wayland-protocols 1.50, wpa_supplicant 2.12.2 and
curl 8.24.0; QEMU boot/pivot/update/shell/boot-manager checks, emulator bunnymark, Ally
installed-path hardware + gfx_probe/WSI/cel-shading/raylib checks, A/B bundle apply/tamper
and production QEMU boot verified with recorded evidence.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C
playos-refdistro log --oneline -3; run make setup after updating the pin; resolve all five
defconfigs; commit per task. Run scripts/verify-versions.sh and the validation commands in
the sprint before finishing.
```

---

## Decisions locked

1. **Target Buildroot master commit `b13b064aaa1de5ef25ac898e83ca7380bb959a0f`**
   (`2027.02-git`, 2026-12-21) — the single-lever refresh giving Mesa 26.3.2,
   linux-firmware 20261124, wayland-protocols 1.50, wpa_supplicant 2.12.2, curl 8.24.0,
   dhcpcd 10.5.3 and 7.4-native headers. Fallback to the `2026.11` tag commit
   `fdd5941e9753447802dc5fdcd67da3fc31f86659` only if the master snapshot is blocked, with
   `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_3=y`; record the reason. A Buildroot LTS pin
   migration remains a separate future decision.
2. **Keep Linux 7.4 and headers-as-kernel.** No kernel pin, hash, config or board patch
   changes. Switch the custom header series to `..._CUSTOM_7_4=y` in all five defconfigs.
3. **Accept Buildroot-selected toolchain/library shifts** — libopenssl 3.5.10 (LTS),
   binutils 2.46.1, GCC 15.3.0, musl 1.2.6, busybox 1.38.0. Do not add manual package
   version overrides in this sprint.
4. **Defer upstream-beyond-Buildroot bumps** — Mesa 26.3.3, Vulkan 1.4.370, wayland 1.26,
   libinput 1.33, libxkbcommon 1.13, wlroots 0.20.3, Raylib 6.2 and GCC 16 are out of scope.
5. **No application/component changes.** Init, compositor, shell, platform API, runtime,
   samples and tools are rebuilt, not edited; compatibility fixes stay in `playos-refdistro`.
6. **Validation order:** QEMU/emulator/Intel gates pass before Ally; Ally dev installed
   path on 7.4 + new stack; production image QEMU boot; A/B bundle apply + tamper; live-USB
   Ally flash remains parked pending authorization.
7. **If the master Buildroot snapshot has a blocker** (build/toolchain/graphics regression):
   fall back to 2026.11 as in decision 1 and record the evidence; do not partially ship.

---

## Design

### File-by-file change set

| File | Change |
|---|---|
| `versions.lock` | `BUILDROOT_COMMIT=b13b064aaa1de5ef25ac898e83ca7380bb959a0f`; update the comment to the 2026-12 master snapshot (`2027.02-git`); kernel and other component pins unchanged (spec pin updates at close-out) |
| `br2-external/configs/playos_ally_defconfig`, `playos_ally_production_defconfig`, `playos_qemu_x86_64_defconfig`, `playos_intel_pc_defconfig`, `playos_emulator_defconfig` | replace `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y` with `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_4=y`; drop any symbol the new Buildroot rejects during defconfig resolution |
| `br2-external/board/patches/linux/0001-c23-bool-fix.patch`, `board/patches/linux/linux.hash`, `board/patches/linux-headers/linux-headers.hash` | keep; verify patch applied and both hashes print `OK` |
| `br2-external/package/playos-*` | expected unchanged; fix only if a Buildroot 2027.02-git API change breaks a local package |

### Version deltas from the Buildroot bump

| Package | Current (S83 image) | New pin (`b13b064`) | Note |
|---|---:|---:|---|
| Buildroot | `d38b4915` (2026.08-git) | `b13b064` (2027.02-git) | single source of package versions |
| Mesa / mesa3d-headers | 26.1.6 | **26.3.2** | RadeonSI + RADV/ACO; LLVM still disabled |
| linux-firmware | 20260519 | **20261124** | AMDGPU / MT7922 / CS35L41 payloads |
| wlroots | 0.20.0 | **0.20.2** | patch-level |
| wayland-protocols | 1.48 | **1.50** | protocol metadata |
| wpa_supplicant | 2.11 | **2.12.2** | MT7922 Wi-Fi |
| dhcpcd | 10.2.4 | **10.5.3** | network |
| curl | 8.21.0 | **8.24.0** | update fetch |
| wireless-regdb | 2026.05.30 | **2026.09.03** | regulatory DB |
| ca-certificates | 20260223 | **20260816+nmu1** | TLS trust store |
| libopenssl | 3.6.3 | **3.5.10** | Buildroot LTS line shift — verify TLS/update paths |
| binutils | 2.45.1 | **2.46.1** | default change; toolchain rebuild |
| Unchanged | GCC 15.3.0, musl 1.2.6, busybox 1.38.0, Vulkan 1.4.317, libdrm 2.4.134, wayland 1.24.0, libinput 1.31.3, libxkbcommon 1.9.2, ALSA 1.2.16.x, kernel 7.4, Raylib 6.0 | | |

### Validation workflow

```sh
cd ~/playos/playos-refdistro
# after updating versions.lock:
make setup                       # fetch/checkout Buildroot at the new pin
bash scripts/verify-versions.sh

# defconfig resolution check (each target; scratch O= dir)
for cfg in playos_ally_defconfig playos_ally_production_defconfig \
           playos_qemu_x86_64_defconfig playos_intel_pc_defconfig playos_emulator_defconfig; do
  rm -rf /tmp/s84-br && mkdir -p /tmp/s84-br
  make -C buildroot O=/tmp/s84-br BR2_EXTERNAL="$PWD/br2-external" "$cfg" >/dev/null
  grep -E 'BR2_KERNEL_HEADERS_AS_KERNEL=y|BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_4=y' /tmp/s84-br/.config
done

# QEMU (with KVM access; see gotchas)
make qemu-build && bash scripts/qemu-boot-check.sh && make qemu-pivot-check
make qemu-update-e2e && make qemu-shell-update-e2e
bash scripts/qemu-boot-manager-check.sh

# Ally builds + installed kernels (also provides the emulator game payload)
make ally-build && make ally-production-build
FORCE=1 bash scripts/build-install-kernel.sh ally
FORCE=1 bash scripts/build-install-kernel.sh ally ally-production
bash scripts/qemu-boot-check.sh --production

# emulator + Intel
make emulator-build
make emulator-run ARGS='--game-dir output/ally/target/usr/share/playos/games/com.playos.sample-bunnymark --game-id com.playos.sample-bunnymark --timeout 300'
make intel-build

# update bundle + device (SSH root@192.168.0.115; flashing is authorization-gated)
make update-bundle VERSION=<next>
python3 ~/playos/playos-tools/tools/playos-dev/playos_dev.py --host 192.168.0.115 \
  update output/images/playos-<next>.playosb --reboot
bash scripts/gfx-capability-check.sh --build --root --sandbox --host 192.168.0.115
```

Verify package versions inside the built target/rootfs (e.g. `output/ally/build/mesa3d-26.3.2`,
`linux-firmware-20261124`, `wlroots-0.20.2`, `wpa_supplicant-2.12.2`, `libcurl-8.24.0`) and
record the kernel banner `Linux version 7.4.0` plus Mesa/Vulkan strings from `gfx_probe`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `versions.lock` Buildroot pin; five defconfigs header-series update and stale-symbol cleanup; verify kernel patches/hashes still applied; any `br2-external` compatibility fix; build/boot/graphics/update validation evidence |
| `playos-spec` | This sprint; close-out Result and any build/architecture version notes |
| `playos-memorymap` | Close-out `STATUS.md` pins/evidence; `G-###`/recipe entry for any new trap |
| `playos-reference-devices` | Optional: note any 7.4 + new Mesa/firmware behaviour change on the Ally |

No `playos-init`, `playos-compositor`, `playos-shell`, `playos-platform-api`,
`playos-runtime`, `playos-samples` or `playos-tools` changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S84-T1 | Bump `BUILDROOT_COMMIT` in `versions.lock` to `b13b064…`; `make setup` the local checkout; switch all five defconfigs to `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_4=y`; resolve every defconfig and remove stale symbols; keep kernel 7.4 and verify C23 patch + tarball hashes; run `verify-versions.sh` | `playos-refdistro` | done |
| S84-T2 | Build all targets and validate QEMU/emulator/Intel: qemu boot/pivot/update E2E/shell E2E/boot-manager checks; Ally dev+production builds; emulator bunnymark run (payload from `output/ally/target` after `make ally-build`); Intel build; verify Mesa 26.3.2, firmware 20261124, wlroots 0.20.2, wayland-protocols 1.50, wpa 2.12.2, curl 8.24.0 and kernel `7.4.0` in the build tree/target artifacts | `playos-refdistro` | done |
| S84-T3 | Regenerate Ally live/installed 7.4 kernels; apply dev bundle to the Ally slot; verify hardware and graphics (`scripts/gfx-capability-check.sh --build --root --sandbox` and Mesa/Vulkan/GL strings, raw GLES3/GL46/Vulkan WSI, cel-shading, Raylib ES3/GL43, DCN/CS35L41/MT7921E/HID/IOMMU/microcode/sandbox, boot timeline and squashfs sizes) | `playos-refdistro`, `playos-reference-devices` | done |
| S84-T4 | A/B regression on the new stack: bundle creation/apply, tamper rejection, installed-kernel payload check, production image QEMU boot; record evidence and any boot-time/size delta | `playos-refdistro` | done |
| S84-T5 | Close-out: result write-up, pins, roadmap status, memory-map entry, gotcha/recipe updates | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `versions.lock` pins `BUILDROOT_COMMIT=b13b064aaa1de5ef25ac898e83ca7380bb959a0f` and the
   local `buildroot/` checkout is at that commit (CI `make setup` reproduces it); all five
   defconfigs resolve with `BR2_KERNEL_HEADERS_AS_KERNEL=y` and
   `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_4=y`; `scripts/verify-versions.sh` passes;
   kernel remains `7.4` with its SHA-256, the C23 patch applies and both linux/linux-headers
   tarball hash checks print `OK`.
2. QEMU, emulator, Intel PC, Ally dev and Ally production build on kernel `7.4.0`; the
   build tree/target artifacts confirm Mesa 26.3.2, linux-firmware 20261124, wlroots 0.20.2;
   build-tree wayland-protocols 1.50; and target runtime Mesa/Vulkan, wpa_supplicant 2.12.2,
   curl 8.24.0, dhcpcd 10.5.3, wireless-regdb 2026.09.03; libopenssl 3.5.10 and binutils
   2.46.1 are recorded; no unexpected defconfig warnings.
3. QEMU validation passes: boot (`Linux version 7.4.0`), pivot check, `qemu-update-e2e`
   21/21, `qemu-shell-update-e2e` 26/26 with KVM, boot-manager fallback. Emulator
   `bunnymark` run passes. Intel PC builds (hardware boot not claimed).
4. On the Ally installed-path dev boot on 7.4: Mesa 26.3.2 / GL 4.6 / GLES 3.2 / RADV
   Vulkan active; `gfx_probe` passes as root and in the sandbox; raw GLES3/GL46/Vulkan WSI
   samples render; `cel-shading` and Raylib ES3/GL43 render; DCN display, CS35L41 audio,
   MT7921E Wi-Fi, HID/controller, AMD-Vi IOMMU, microcode and Landlock/seccomp verified;
   boot-to-shell and dev/prod squashfs sizes recorded against the S83 baselines (boot-ready
   baseline 2.953 s) with any regression explained.
5. A/B `.playosb` update bundle applies and boots with the new stack; tamper rejection
   (`invalid_bundle`) leaves the active slot untouched; the bundle boot payload matches the
   7.4 `bzImage.install`; production image boots in QEMU (`qemu-boot-check --production`).
6. Close-out: Result filled with commands, logs, artifact/package versions and image hashes;
   pins/roadmap/memory-map updated; any new trap has a `G-###` entry.

---

## Test Strategy

- **Host (`ctest` + scripts):** `scripts/verify-versions.sh`, defconfig resolution for all
  five targets, `tools/check-sprints.sh` + `mdbook build` (spec), existing init / compositor
  / shell host tests unchanged; verify local PlayOS packages build under the new Buildroot.
- **QEMU:** layers 3–5 — boot, A/B pivot, shell/compositor, update E2E (`qemu-update-e2e`
  21/21, `qemu-shell-update-e2e` 26/26 with KVM), boot-manager fallback, production
  `qemu-boot-check --production`.
- **Emulator:** `make emulator-build` + `make emulator-run` bunnymark sample using the
  payload from `output/ally/target/usr/share/playos/games/` after `make ally-build` (or
  `sdk/scripts/build-emulator.sh`); TCG accepted, no FPS claim.
- **Intel PC:** `make intel-build` only; no hardware boot claimed.
- **On device (ROG Ally):** layer 6 — dev installed-path boot via v3 bundle, package and
  graphics-stack evidence, `gfx_probe` root + sandbox, raw GLES3/GL46/Vulkan WSI,
  cel-shading, Raylib ES3/GL43, hardware checks (DCN/CS35L41/MT7921E/HID/IOMMU/microcode/
  Landlock/seccomp), boot timeline/size, A/B apply + tamper. Live-USB flashing is parked
  requiring explicit authorization; on-device 3-strike rollback remains QEMU-covered.

---

## Risks

| Risk | Mitigation |
|---|---|
| Buildroot master snapshot (`2027.02-git`) has an integration regression | Pin exact `b13b064…`; fall back to `2026.11` tag commit `fdd5941e…` with `..._CUSTOM_7_3=y`; record the decision |
| Local `playos-*` packages/br2-external break on new Buildroot API | Build local packages early; keep fixes in `playos-refdistro`; no app-repo edits |
| Mesa 26.3.2 RADV/radeonsi regression on GFX11 (Phoenix) | Run `gfx_probe` root+sandbox, raw GLES3/GL46/Vulkan WSI, cel-shading, Raylib ES3/GL43 on QEMU and Ally; fall back to 2026.11/Mesa 26.2.8 if blocked |
| OpenSSL 3.6.3 → 3.5.10 LTS behaviour change | Re-run update/TLS E2E and HTTPS fetch probes; record the version shift; do not silently override |
| binutils 2.46.1 / full toolchain rebuild fails or produces warnings | Clean rebuild; inspect warnings; keep `CONFIG_WERROR` off; fall back to pinned 2026.11 if needed |
| linux-firmware growth pushes squashfs/boot budget | Record dev/prod squashfs sizes and boot timeline; prune only with justification and record |
| Header series symbol left at `7_1` | Defconfig resolution loop checks `..._CUSTOM_7_4=y`; wrong series mis-gates packages |
| QEMU shell E2E timeout under TCG | Use KVM access (`setfacl`/`usermod`); re-run alone without concurrent builds |
| Ally update path risks the device | Keep slot b (S83 7.4) healthy as rollback; verify with bundle apply + tamper; live USB flashing stays authorization-gated |

---

## Result

Completed 2026-12-23.

- **Pin and defconfigs (S84-T1):** `versions.lock` pins `BUILDROOT_COMMIT=b13b064aaa1de5ef25ac898e83ca7380bb959a0f`
  (`2027.02-git`, built as Buildroot `2026.11-518-gb13b064aaa`); `make setup` checked out
  that commit; all five defconfigs resolve with `BR2_KERNEL_HEADERS_AS_KERNEL=y` and
  `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_4=y`; `scripts/verify-versions.sh` passed. Kernel
  stays 7.4; the C23 patch applied and both linux / linux-headers tarball hashes printed
  `OK`. Written as `playos-refdistro` commits `056da20` (pin + defconfigs), `c65fc3e`
  (binutils 2.46 `--output-target=efi-app-x86_64` in `playos-boot.mk` and
  `scripts/qemu-boot-manager-check.sh`) and `efc00b3` (drop redundant `-initrd` in six
  QEMU/emulator scripts — the kernel embeds `rootfs.cpio`). No application-repo changes.
- **Builds and package evidence (S84-T2):** QEMU, emulator, Intel PC, Ally dev and Ally
  production all build on kernel `7.4.0`. Build-tree/target confirms Mesa 26.3.2
  (`mesa3d-26.3.2`, `libgallium-26.3.2.so`), linux-firmware 20261124 (743 AMDGPU files, MT7922
  and CS35L41 payloads), wlroots 0.20.2, wayland-protocols 1.50, wpa_supplicant 2.12.2, curl
  8.24.0, dhcpcd 10.5.3, wireless-regdb 2026.09.03, libopenssl 3.5.10, binutils 2.46.1, GCC
  15.3.0, musl 1.2.6; stale `libgallium-26.1.6.so`/old `libz.so.1.3.2` removed from `output/qemu/target`.
  QEMU boot (`Linux version 7.4.0`, `playos-init` PID 1), `qemu-pivot-check`,
  `qemu-update-e2e` 21/21, `qemu-shell-update-e2e` 26/26 (KVM) and `qemu-boot-manager-check.sh`
  all passed. Emulator `emulator-run` `com.playos.sample-bunnymark` PASSED (autostart, manifest,
  exec and sandbox checks; compositor added the game surface). Intel PC built (i915,
  `X86_INTEL_PSTATE=y`, `X86_AMD_PSTATE=y`, `USB_USBNET=y`, cmdline intact, Mesa 26.3.2,
  libdrm 2.4.134; hardware boot not claimed).
- **Installed-path kernels and bundle (S84-T3/T4):** Ally dev `bzImage.install`
  100,251,136 bytes sha256 `2b3ddc2c24afad2915ab71a725904612356523d5e0ad4b2bca3555f26b1af745`;
  production `bzImage.install` 95,360,512 bytes sha256
  `460c242ac31a54c4e84ad6c8fda907b1de77d9bc48451adbfc5de41aa1177e3b`. v3 bundle
  `output/images/playos-0.3.23.playosb` carries rootfs 77,410,304 bytes sha256
  `7ff880513f60029973754429297c46a10e27cf302d224db7d873b9788ca22517` and boot payload
  100,251,136 bytes sha256 `2b3ddc2c…` matching the dev `bzImage.install`. The bundle was
  applied to inactive slot a and booted; `boot.json` active slot a (`dev`, health good),
  slot b `0.3.22` good. Production image passed `bash scripts/qemu-boot-check.sh --production`.
- **Ally installed-path validation (S84-T3):** `uname -r` = `7.4.0`; `/proc/cmdline` =
  `console=tty1 quiet loglevel=3 playos.installed=1`; kernel banner includes
  Buildroot `2026.11-518-gb13b064aaa`, GCC 15.3.0, GNU ld 2.46.1.
  `gfx_probe` PASS as root and in the sandbox: GLES 3.2 / GL 4.6 Core `Mesa 26.3.2`
  (radeonsi phoenix, ACO, DRM 3.65, 7.4.0), Vulkan 1.4.363 `RADV PHOENIX`, loader 1.4.317.
  Raw `gl-wsi-demo` GLES3 WINDOW line (`OpenGL ES 3.2 Mesa 26.3.2`), SDK GL46 build
  (`OpenGL 4.6 (Core Profile) Mesa 26.3.2`), `vulkan-wsi-demo` (Vulkan 1.4.363, swapchain
  1920x1080); `cel-shading` loaded both shader programs and ran; `raylib_gl43_probe` PASS
  (`RL_OPENGL_43`, native `#version 330` shader id 6, 120 frames, **55.86 fps**).
  Hardware: AMDGPU `Display Core v3.2.401 initialized on DCN 3.1.4`; CS35L41 both amps
  firmware loaded (`hda.0`/`hda.1`) + ALC294 fixup; MT7921E ASIC 79220010, firmware build
  `20261027`, Wi-Fi `wlp6s0` 192.168.0.115; `xpad` Microsoft X-Box 360 pad + ASUS N-KEY
  HID; AMD-Vi IOMMU groups; microcode revision `0x0a704107`; sandboxed game `uid/gid 1001`,
  supplementary groups `29 102 108`, `NoNewPrivs=1`, `Seccomp=2` (1 filter), no Landlock/seccomp
  warnings. Shell screenshot captured (Network scene, sha256 `abec989e…`) and `bench` read
  58.46 fps average over a 5 s window. Boot timeline `system ready` **3.139 s** (S83 2.953 s,
  +0.186 s); dev `rootfs.squashfs` 77,410,304 bytes (+6,352,896 B / +8.9% vs S83 bundle rootfs
  71,057,408), production `rootfs.squashfs` 72,441,856 bytes (S83 production byte size not
  recorded), boot payload +7,458,816 B / +8.0%.
- **A/B tamper (S84-T4):** a byte-flipped `playos-0.3.23.playosb` was rejected with
  `apply_failed: ApplyUpdate failed: /data/updates/playos-tampered.playosb (invalid_bundle)`;
  active slot stayed a and slot b remained good; the staged tampered bundle was removed.
- **Observations:** after the slot-a boot the Ally's Wi-Fi association had to be re-established
  from the Network screen (ARP/beacons were visible but unicast TCP timed out) before SSH was
  reachable; all validation then ran normally. Watch this on future wpa_supplicant 2.12.2 /
  firmware 20261124 updates.

**Parked:**

- Ally live-USB boot/flash for dev and production images on the S84 stack requires explicit
  USB flash authorization; QEMU production boot and installed-path Ally validation cover the
  image instead.
- On-device 3-strike rollback was not repeated; pivot/rollback and boot-manager fallback are
  QEMU-covered.
- S64 benchmark baseline refresh: `baselines/ally-1080p.json` was recorded on the S83 image
  (Mesa 26.1.6), not the S84 stack; the S84 spot checks above are not a full baseline run.
