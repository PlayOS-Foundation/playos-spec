# Sprint 83 — Linux 7.4 Kernel Upgrade

**Goal:** Move the PlayOS image from Linux 6.12.103 to Linux 7.4 across all five build
targets: pin the 7.4 tarball with its published hash, take UAPI headers from the same kernel
source, migrate the board kernel configurations without losing drivers or sandbox features,
and prove the upgrade on QEMU, the emulator profile and the ROG Ally (live, installed and A/B
update paths).

**Primary outcome:** `versions.lock` and all five defconfigs pin Linux 7.4; the kernel tarball
is hash-checked during the build; QEMU, emulator, Intel PC, Ally dev and Ally production
images build on 7.4 (QEMU, emulator and Ally booted) with AMDGPU/display, audio, Wi-Fi, HID
input and Landlock/seccomp intact; A/B update and rollback still work; evidence is recorded
in the Result.

**Status:** ✅ Done (2026-12-22) — QEMU, emulator, Intel build and Ally installed-path verified; Ally live-USB boots parked pending flash authorization (see Result).

**Sequencing:** Independent of the shell lanes; S81/S82 may proceed in parallel. Touches
`playos-refdistro` (pin, defconfigs, board kernel configs, board patch/hash, validation),
`playos-spec` (this sprint and close-out result) and `playos-memorymap` (status/pins at
close-out), with optional notes in `playos-reference-devices`. No changes to `playos-init`,
`playos-compositor`, `playos-shell`, `playos-platform-api`, `playos-runtime` or
`playos-tools`. Must land before any future work that depends on kernel 7.x interfaces.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [`playos-refdistro/AGENTS.md`](../../playos-refdistro/AGENTS.md),
this sprint, `playos-refdistro/versions.lock`, `playos-refdistro/scripts/verify-versions.sh`,
the five `playos-refdistro/br2-external/configs/playos_*_defconfig` files,
`playos-refdistro/br2-external/board/ally/linux.config`,
`playos-refdistro/br2-external/board/qemu-x86_64/linux.config`,
`playos-refdistro/br2-external/board/intel/linux-fragment.cfg`,
`playos-refdistro/br2-external/board/patches/linux/0001-c23-bool-fix.patch`,
[`playos-memorymap/RECIPES/06-bump-versions-lock.md`](../../playos-memorymap/RECIPES/06-bump-versions-lock.md),
[`playos-memorymap/RECIPES/07-rebuild-stale-package.md`](../../playos-memorymap/RECIPES/07-rebuild-stale-package.md)
and [`src/testing.md`](../testing.md).

### State of the world (condensed — still authoritative)

- `playos-refdistro/versions.lock` pins `LINUX_VERSION=6.12.103`,
  `LINUX_SOURCE=https://cdn.kernel.org/pub/linux/kernel/v6.x/`, and
  `LINUX_SHA256=f143aaade8877ba5616e788b4482576db28481bcf557ef537f4fcc3938fc3176`.
- All five defconfigs use `BR2_LINUX_KERNEL_CUSTOM_VERSION=y`,
  `BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="6.12.103"` and `BR2_KERNEL_HEADERS_6_12=y`.
  `playos_ally_defconfig` and `playos_ally_production_defconfig` share
  `board/ally/linux.config`; `playos_qemu_x86_64_defconfig` and `playos_emulator_defconfig`
  share `board/qemu-x86_64/linux.config`; `playos_intel_pc_defconfig` uses
  `x86_64_defconfig` plus `board/intel/linux-fragment.cfg`.
- Buildroot is pinned at `d38b4915e9437c5492836914c0a0fff12b4f1031` (`2026.08-git`,
  2026-08-10). Defaults are GCC 15.3, binutils 2.45, musl. Its kernel-version menu only goes
  up to 7.1 and its headers menu knows `BR2_KERNEL_HEADERS_AS_KERNEL`, `BR2_KERNEL_HEADERS_7_1`
  and the custom-series choice `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1` ("7.1.x or
  later"). There is no 7.4 option; a Buildroot bump is not required.
- Buildroot's bundled kernel hashes live in version directories (`linux/7.1.8 -> from-6.17`);
  a custom kernel version gets no hash file unless one is supplied through
  `BR2_GLOBAL_PATCH_DIR`. Add it at `br2-external/board/patches/linux/linux.hash` — do **not**
  create `board/patches/linux/7.4/`, because a version subdirectory makes Buildroot read
  patches only from that subdirectory and skip `0001-c23-bool-fix.patch` in the parent. Without
  any hash file `check-hash` only warns `no hash file`; `LINUX_SHA256` in `versions.lock` is
  not enforced by the build today.
- The kernel is monolithic (`# CONFIG_MODULES is not set`), and no custom package in
  `br2-external/package` builds kernel modules.
- `0001-c23-bool-fix.patch` is still required: upstream 7.4 still has the unguarded
  `typedef _Bool bool;` and the `true`/`false` enum. The patch dry-runs cleanly on 7.4
  (one hunk offset).
- Linux 7.4 facts verified on 2026-12-21: tarball
  `https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz`, SHA-256
  `59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6`; minimum build tools
  GCC 8.1, binutils 2.30, GNU make 4.0, flex 2.5.35, Python 3.9 — all satisfied by the
  Buildroot defaults.
- `olddefconfig` runs successfully on the Ally, QEMU and Intel configs against 7.4, but it
  silently drops several 6.12 symbols:
  - Ally `=y` symbols removed/folded in 7.4: `AMD_IOMMU_V2` (folded into `AMD_IOMMU`, which
    selects `IOMMU_PT_AMDV1`/`IOMMU_PT_X86_64`), `DRM_AMD_DC_DCN` (DCN now included under
    `DRM_AMD_DC`; on x86_64 with GCC it selects `DRM_AMD_DC_FP`), `MICROCODE_AMD` (covered
    by `MICROCODE` + `CPU_SUP_AMD`), `HW_CONSOLE`. `HID_XBOX` is not a valid symbol in 6.12
    or 7.4 either; drop that stale line.
  - Ally `HID_PLAYSTATION` now depends on `LEDS_CLASS_MULTICOLOR` and is dropped as-is; add
    `CONFIG_NEW_LEDS=y`, `CONFIG_LEDS_CLASS=y` and `CONFIG_LEDS_CLASS_MULTICOLOR=y` to keep
    it, or record the drop.
  - Ally `VIRTIO_NET` now depends on `VIRTIO` and is dropped; not needed on Ally hardware
    unless virtio is wanted.
  - Ally/QEMU stale `=n` lines `COMPAT` and `CRASH_DUMP` no longer have symbols.
  - QEMU `FB_SIMPLE` now depends on `!DRM_SIMPLEDRM` and is dropped; the QEMU config already
    sets `DRM_SIMPLEDRM=y`, so this is expected. QEMU `.config:122` also warns on a duplicate
    `CONFIG_FB` line.
  - Intel `EFI_VARS` no longer exists upstream (`efivarfs` is unaffected); the fragment's
    `# CONFIG_X86_AMD_PSTATE is not set` flips `n → y` because 7.4's `SCHED_MC_PRIO`
    (default y) selects `X86_AMD_PSTATE` when `CPU_SUP_AMD && ACPI`.
- `scripts/verify-versions.sh` only cross-checks the Ally and QEMU defconfigs against
  `versions.lock`.
- `scripts/build-install-kernel.sh` temporarily rewrites the `CONFIG_CMDLINE` in
  `board/ally/linux.config` between `playos.live=1` and `playos.installed=1`, runs
  `linux-rebuild`, and restores `playos.live=1`. The working tree must be clean before and
  after.

### Gotchas that will cost hours

- **Do not commit `olddefconfig` output.** The board kernel configs are intentional minimal
  explicit lists (Ally 303 lines, QEMU 151, Intel fragment 61); `olddefconfig` expands them
  to ~4,000–5,600 symbols. Use a scratch `O=` build directory to check migration, then edit
  the source configs surgically.
- **A missing hash file is only a warning.** Add the 7.4 tarball hash at
  `br2-external/board/patches/linux/linux.hash` so Buildroot's `check-hash` actually verifies
  it; keep `versions.lock` `LINUX_SHA256` identical.
- **A version subdirectory under `board/patches/linux/` hides the parent patches.**
  `pkg-patches-dirs` prefers `<global-patch-dir>/linux/<version>/` when it exists, so creating
  `board/patches/linux/7.4/` for the hash would drop `0001-c23-bool-fix.patch` from
  `board/patches/linux/` and break the kernel build under GCC 15. Only the top-level
  `linux.hash` is needed.
- **Header series must be selected.** Replacing `BR2_KERNEL_HEADERS_6_12=y` with
  `BR2_KERNEL_HEADERS_AS_KERNEL=y` also requires the custom headers series choice
  `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y` ("7.1.x or later"); otherwise Kconfig falls
  back to `REALLY_OLD` and package visibility is wrong. The toolchain then builds with 7.4
  UAPI headers and must be rebuilt.
- **Silent config loss.** `olddefconfig` exits 0 even when options disappear. Diff the
  original symbol set against the generated `.config` after every change and re-check the
  required-options list.
- **Shared configs.** Ally production reuses `board/ally/linux.config`; the emulator reuses
  `board/qemu-x86_64/linux.config`. Edit once and re-check every consumer.
- **`build-install-kernel.sh` mutates the tracked config** (see above). Check `git status`
  after running it and never commit `playos.installed=1`.
- **Stale local packages.** If image behaviour does not match the config edit, rebuild the
  specific target and verify the kernel version inside `images/bzImage`/the image
  (`G-006`, `RECIPES/07-rebuild-stale-package.md`).
- **`LINUX_SOURCE` still says `v6.x/`.** Update it with the version or the lock file lies
  about provenance.
- **7.4 is a new mainline release, not a longterm line.** Pin exact `7.4`; following a
  future `7.4.y` stable (or staying on 6.12 LTS) is a separate decision, recorded in the
  Result.
- **Kernel config removals can silently disable hardware.** `AMD_IOMMU_V2`, `DRM_AMD_DC_DCN`
  and `MICROCODE_AMD` are folded upstream rather than lost, but verify the resulting kernel
  still enables AMD IOMMU v2 page tables, DCN display (`DRM_AMD_DC_FP=y`), AMD microcode
  loading and `HID_PLAYSTATION` (LED chain).
- **Flashing the Ally is destructive.** `make ally-dev-flash` / `ally-prod-flash` write a USB
  device and require explicit human authorization; preparing `ally-dev-usb-image` /
  `ally-prod-usb-image` is safe. For verification evidence follow
  `playos-memorymap/RECIPES/05-verify-on-ally.md` and
  `RECIPES/16-device-internet-update.md`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 83 — Linux 7.4 Kernel Upgrade.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-83.md — the complete,
agent-ready spec. Also read playos-refdistro/AGENTS.md, versions.lock, verify-versions.sh,
the five br2-external/configs/playos_*_defconfig files, the board kernel configs, and
playos-memorymap/RECIPES/06-bump-versions-lock.md and 07-rebuild-stale-package.md.

WORK ISOLATED: implement only in playos-refdistro. playos-spec, playos-memorymap and
playos-reference-devices are read-only except for the coordinator-owned close-out S83-T6 —
do NOT do it.

DELIVERABLE: Linux 7.4 pinned in versions.lock and all five defconfigs with matching 7.4
UAPI headers and an enforced tarball hash at board/patches/linux/linux.hash; migrated
Ally/QEMU/Intel kernel configs with no unintended symbol losses and HID_PLAYSTATION restored
via the NEW_LEDS/LEDS_CLASS/LEDS_CLASS_MULTICOLOR chain; QEMU, emulator, Intel PC, Ally dev
and Ally production images built on 7.4 (QEMU/emulator/Ally booted); display, audio, Wi-Fi,
HID, Landlock/seccomp, installed-path kernel and A/B update/rollback verified with recorded
evidence.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C
playos-refdistro log --oneline -3, then read the config files and run
scripts/verify-versions.sh. Commit per task. Run tools/check-sprints.sh (playos-spec) and
the validation commands in the sprint before finishing.
```

---

## Decisions locked

1. **Target `7.4` exactly** — pin the mainline kernel.org tarball (`linux-7.4.tar.xz`) with
   its published SHA-256, not a Buildroot "latest" selection. A stable `7.4.y` pin or an LTS
   line choice is a separate follow-up.
2. **Keep the Buildroot pin** — stay on `d38b4915`; do not bump Buildroot for this sprint.
   Select `BR2_KERNEL_HEADERS_AS_KERNEL=y` with the custom series
   `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y` so headers come from the 7.4 tree.
3. **Enforce the tarball hash in Buildroot** — add the 7.4 SHA-256 at
   `br2-external/board/patches/linux/linux.hash` (top level, no version subdirectory, so the
   C23 patch in the same directory still applies) in addition to `versions.lock`.
4. **Keep the kernel monolithic and keep the C23 patch** — `CONFIG_MODULES` stays unset; no
   module packaging; `0001-c23-bool-fix.patch` stays applied.
5. **Preserve the hardware and sandbox feature set** — AMDGPU/DC/DCN, AMD IOMMU, microcode,
   `HID_ASUS`, `HID_PLAYSTATION` (restore via the `NEW_LEDS`/`LEDS_CLASS`/
   `LEDS_CLASS_MULTICOLOR` chain), `MT7921E`, CS35L41 audio, EFI stub, Landlock/seccomp and
   SysV IPC must all remain enabled. Any intentional drop is recorded with a reason.
6. **Board configs stay minimal explicit lists** — delete stale/folded symbols, fix changed
   dependencies, update the "Linux 6.12 LTS" comment, preserve live/installed `CONFIG_CMDLINE`
   handling. Never commit `olddefconfig` expansions.
7. **No application changes** — no edits to init, compositor, shell, platform API, runtime,
   SDK or samples.
8. **Gate order** — QEMU and emulator validation pass before Ally validation; Ally dev and
   production both validate; installed-path kernel and A/B update/rollback are revalidated.
9. **If 7.4 is blocked by a hardware regression** — record the failing evidence and decide
   separately whether to stay on 6.12 (e.g. a 6.12.y stable bump); do not silently revert or
   ship a partially working kernel.

---

## Design

### File-by-file change set

| File | Change |
|---|---|
| `versions.lock` | `LINUX_VERSION=7.4`; `LINUX_SOURCE=https://cdn.kernel.org/pub/linux/kernel/v7.x/`; `LINUX_SHA256=59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6` |
| `br2-external/board/patches/linux/linux.hash` | new; add `sha256  59e4a449…  linux-7.4.tar.xz` (comment cites kernel.org `sha256sums.asc`); no version subdirectory |
| `br2-external/configs/playos_ally_defconfig`, `playos_ally_production_defconfig`, `playos_qemu_x86_64_defconfig`, `playos_intel_pc_defconfig`, `playos_emulator_defconfig` | `BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="7.4"`; replace `BR2_KERNEL_HEADERS_6_12=y` with `BR2_KERNEL_HEADERS_AS_KERNEL=y` and `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y` |
| `scripts/verify-versions.sh` | cross-check all five defconfigs, not just Ally and QEMU |
| `br2-external/board/ally/linux.config` | migrate symbols (table below); update the "Linux 6.12 LTS" header comment; keep `CONFIG_CMDLINE` live/installed values |
| `br2-external/board/qemu-x86_64/linux.config` | migrate symbols (table below) |
| `br2-external/board/intel/linux-fragment.cfg` | migrate symbols (table below) |

### Kernel config migration

| Board config | 6.12 line | 7.4 action |
|---|---|---|
| Ally | `CONFIG_AMD_IOMMU_V2=y` | delete — folded into `AMD_IOMMU` (`IOMMU_PT_AMDV1`/`IOMMU_PT_X86_64` selected) |
| Ally | `CONFIG_DRM_AMD_DC_DCN=y` | delete — DCN included under `DRM_AMD_DC`; confirm `CONFIG_DRM_AMD_DC_FP=y` in generated `.config` |
| Ally | `CONFIG_MICROCODE_AMD=y` | delete — `MICROCODE` + `CPU_SUP_AMD` cover AMD microcode |
| Ally | `CONFIG_HW_CONSOLE=y` | delete — no symbol in 7.4 |
| Ally | `CONFIG_HID_XBOX=y` | delete — not a valid symbol in 6.12 or 7.4 |
| Ally | `CONFIG_HID_PLAYSTATION=y` | keep; add `CONFIG_NEW_LEDS=y`, `CONFIG_LEDS_CLASS=y`, `CONFIG_LEDS_CLASS_MULTICOLOR=y` (new dependency) |
| Ally | `CONFIG_VIRTIO_NET=y` | delete (not needed on Ally) or add `CONFIG_VIRTIO=y` |
| Ally | `CONFIG_COMPAT=n`, `CONFIG_CRASH_DUMP=n` | delete stale lines |
| QEMU | `CONFIG_FB_SIMPLE=y` | delete — 7.4 enforces `depends on !DRM_SIMPLEDRM`; `DRM_SIMPLEDRM=y` stays |
| QEMU | duplicate `CONFIG_FB=y` | keep one line |
| QEMU | `CONFIG_HW_CONSOLE=y`, `COMPAT`/`CRASH_DUMP` | delete |
| Intel | `CONFIG_EFI_VARS=y` | delete — removed upstream; `efivarfs` unaffected |
| Intel | `# CONFIG_X86_AMD_PSTATE is not set` | 7.4's `SCHED_MC_PRIO` (default y) selects `X86_AMD_PSTATE` when `CPU_SUP_AMD && ACPI`; accept `=y` and remove the line (driver probes only AMD CPUs), or disable `SCHED_MC_PRIO` with rationale |

### Required symbols to confirm in the generated 7.4 `.config`

- Ally: `AMDGPU`, `DRM_AMD_DC`, `DRM_AMD_DC_FP`, `AMD_IOMMU`, `MICROCODE`, `CPU_SUP_AMD`,
  `HID_ASUS`, `HID_PLAYSTATION`, `LEDS_CLASS_MULTICOLOR`, `MT7921E`,
  `SND_HDA_SCODEC_CS35L41_I2C`, `EFI_STUB`, `SECURITY_LANDLOCK`, `SECCOMP`, `SYSVIPC`,
  `SQUASHFS`, `OVERLAY_FS`, `CMDLINE_BOOL`, `CMDLINE`.
- QEMU: `DRM_SIMPLEDRM`, `SYSFB_SIMPLEFB`, `DRM_VIRTIO_GPU`,
  `VIRTIO_PCI`/`VIRTIO_BLK`/`VIRTIO_NET`, `VT_CONSOLE` (the kernel command line is supplied
  by QEMU, not `CONFIG_CMDLINE`).
- Intel: `DRM_I915`, `X86_INTEL_PSTATE`, `USB_USBNET`, `CMDLINE_BOOL`, `CMDLINE`.

### Validation workflow

```sh
# host checks (run per task)
cd ~/playos/playos-refdistro && bash scripts/verify-versions.sh
cd ~/playos/playos-spec && bash tools/check-sprints.sh && mdbook build

# QEMU (layers 3-5)
cd ~/playos/playos-refdistro && make qemu-build
bash scripts/qemu-boot-check.sh
make qemu-pivot-check
make qemu-update-e2e
make qemu-shell-update-e2e

# emulator profile
make emulator-build
make emulator-run ARGS='--game-dir <dir> --game-id <id>'

# Intel PC build (hardware boot not claimed)
make intel-build

# Ally builds and images; flashing needs explicit human authorization
make ally-build && make ally-production-build
make ally-dev-usb-image && make ally-prod-usb-image
make update-bundle VERSION=<version>   # output/images/playos-<version>.playosb (v2 boot payload)
```

Record the kernel banner (`Linux version 7.4…`) / `uname -r` in each boot evidence.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `versions.lock` 7.4 pin/source/SHA; all five defconfigs kernel version + header selection; `board/ally/linux.config`, `board/qemu-x86_64/linux.config`, `board/intel/linux-fragment.cfg` migration; top-level `board/patches/linux/linux.hash`; `scripts/verify-versions.sh` coverage; QEMU/emulator/Intel/Ally build and boot/update validation evidence |
| `playos-spec` | This sprint; close-out Result and any `architecture.md`/build doc kernel-version notes |
| `playos-memorymap` | Close-out `STATUS.md` pins/evidence; recipe or `G-###` entry for any new trap |
| `playos-reference-devices` | Optional: 7.4 bring-up notes if Ally behaviour differs |

No `playos-init`, `playos-compositor`, `playos-shell`, `playos-platform-api`,
`playos-runtime` or `playos-tools` changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S83-T1 | Atomic pin: `versions.lock` (`7.4`, v7.x source, SHA-256 `59e4…`), add `board/patches/linux/linux.hash`, switch all five defconfigs to `7.4` + `BR2_KERNEL_HEADERS_AS_KERNEL` + custom 7_1 series, extend `verify-versions.sh` to all five; `verify-versions.sh` passes | `playos-refdistro` | done |
| S83-T2 | Migrate Ally/QEMU/Intel board kernel configs per the Design table (drop folded/stale symbols, keep `HID_PLAYSTATION` with the `NEW_LEDS`→`LEDS_CLASS`→`LEDS_CLASS_MULTICOLOR` chain, resolve `VIRTIO_NET`, `FB_SIMPLE`, `EFI_VARS`, `X86_AMD_PSTATE`, duplicate `CONFIG_FB`, update comments); prove with a scratch `olddefconfig` diff that no unintended drops remain and every required symbol is present | `playos-refdistro` | done |
| S83-T3 | Build and validate QEMU, emulator and Intel PC on 7.4: `make qemu-build` + boot check, `make qemu-pivot-check`, `make qemu-update-e2e`/`qemu-shell-update-e2e`, game launch + sandbox; `make emulator-build` + `emulator-run` sample; `make intel-build`; record kernel 7.4 banner evidence | `playos-refdistro` | done |
| S83-T4 | Build and validate ROG Ally dev and production images on 7.4: live boot, installed-path kernel boot, amdgpu/DCN display, CS35L41 audio, MT7921E Wi-Fi, HID controls, Landlock/seccomp, microcode/IOMMU logs and boot timeline; record evidence | `playos-refdistro`, `playos-reference-devices` | done (Ally installed path + QEMU production; live-USB parked) |
| S83-T5 | A/B regression on 7.4: dev-signed update bundle creation/apply, tamper rejection, 3-strike rollback and boot-chain update path; verify the bundle boot payload is the 7.4 installed-path kernel | `playos-refdistro` | done |
| S83-T6 | Close-out: result write-up, pins, roadmap status, memory-map entry, gotcha/recipe updates | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `versions.lock` pins `LINUX_VERSION=7.4`, the v7.x source URL and SHA-256
   `59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6`; all five defconfigs
   pin `7.4` with `BR2_KERNEL_HEADERS_AS_KERNEL=y` and
   `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y`; `scripts/verify-versions.sh` passes for all
   five; the Buildroot download step checks the 7.4 tarball against
   `board/patches/linux/linux.hash`.
2. QEMU, emulator, Intel PC, Ally dev and Ally production build on 7.4 with the C23 patch
   applied (Intel hardware boot is not claimed). The generated kernel config keeps
   `AMDGPU`/`DRM_AMD_DC`/`DRM_AMD_DC_FP`, AMD IOMMU, AMD microcode, `HID_ASUS`,
   `HID_PLAYSTATION` (or a documented deliberate drop), `MT7921E`, CS35L41 audio, EFI stub,
   Landlock, `SECCOMP`, SysV IPC, squashfs, overlayfs and the live/installed `CONFIG_CMDLINE`
   variants; every dropped 6.12 symbol is migrated, restored or documented.
3. QEMU and emulator validation passes: boot log reports Linux 7.4, the pivot check passes,
   shell/compositor become ready, a launched game renders its first frame, Landlock/seccomp
   is active, and the update smoke passes (`qemu-update-e2e` / `qemu-shell-update-e2e`).
4. On the ROG Ally, dev and production live images boot to the shell on kernel 7.4
   (`uname -r`/boot log reports 7.4); display (amdgpu/DCN), audio (CS35L41/ALSA), Wi-Fi
   (mt7921e), controller/HID input, microcode and AMD IOMMU state, and Landlock/seccomp are
   verified from logs/devd with no new GPU/firmware/kernel error regressions.
5. The installed-path kernel (`playos.installed=1`) is built from 7.4 and boots; A/B
   `.playosb` update, tamper rejection and 3-strike rollback are verified; boot-to-shell
   timing is recorded against the baselines (installed ~3.28 s, live ~5.63 s) and any
   regression is explained.
6. Close-out: Result filled with commands, logs and artifact hashes; pins updated; roadmap
   and `playos-memorymap/STATUS.md` reflect the 7.4 image; any new trap has a `G-###` entry.

---

## Test Strategy

- **Host (`ctest` + scripts):** `scripts/verify-versions.sh` across all five defconfigs,
  `tools/check-sprints.sh` and `mdbook build` (spec), scratch `olddefconfig` diff harness;
  existing init / compositor / shell host tests unchanged.
- **QEMU + emulator:** layers 3–5 — `make qemu-build`, `scripts/qemu-boot-check.sh`,
  `make qemu-pivot-check`, `make qemu-update-e2e`, `make qemu-shell-update-e2e`, game
  lifecycle/sandbox; `make emulator-build` + `make emulator-run ARGS='--game-dir DIR --game-id
  ID'` on a sample.
- **Intel PC:** `make intel-build` only; no hardware boot is claimed.
- **On device (ROG Ally):** layer 6 — build dev+production, boot live and installed images,
  check display/audio/Wi-Fi/HID, sandbox enforcement, microcode/IOMMU logs and boot timeline;
  A/B update, tamper and rollback per `RECIPES/16-device-internet-update.md`; record evidence
  per `RECIPES/05-verify-on-ally.md`. Flashing requires explicit human authorization.
  Hardware acceptance is required for the driver checks. Not claimed without hardware:
  suspend/resume (disabled in the Ally config), long thermal soak and strict TCG FPS
  thresholds.

---

## Risks

| Risk | Mitigation |
|---|---|
| AMDGPU/DCN behaviour changes between 6.12 and 7.4 | Boot QEMU first; then Ally with amdgpu/DCN logs and compositor/Vulkan checks; keep the 6.12 pin as the rollback reference |
| Silent config drops or renames disable a driver | Run scratch `olddefconfig` diffs, keep the required-options checklist in AC-2, add missing dependencies explicitly |
| Buildroot header/hash misconfiguration | Test a clean download/hash check; verify `BR2_KERNEL_HEADERS_AS_KERNEL` + custom 7_1 series in `.config`; confirm headers inside the sysroot |
| Driver/firmware regressions (mt7921e, cs35l41, hid-asus) | Targeted Ally smoke tests for each; document any change in `playos-reference-devices` |
| Toolchain header bump forces a long rebuild / stale caches | Expect one full rebuild; clear/invalidate CI caches for kernel and toolchain; verify kernel version inside squashfs/bzImage |
| Boot-time or image-size regression | Use `scripts/boot-timeline.sh` and compare to the recorded baseline; trim stale config additions if needed |
| Update bundle ships the wrong kernel variant | Run `make update-bundle` + `create-update-bundle.sh` checks and confirm the `boot` payload is the 7.4 installed-path kernel |
| New GCC 15 warnings fail the kernel build under `CONFIG_WERROR` | Keep `CONFIG_WERROR` off as today; fix/record warnings rather than disabling needed drivers |
| Hash file placed in `board/patches/linux/7.4/` shadows the C23 patch | Use top-level `board/patches/linux/linux.hash`; confirm the patch is listed/applied in the kernel build log |
| 7.4 is mainline, not LTS | Pin exact 7.4; record the follow-up decision (7.4.y stable vs return to an LTS line) in the Result |

---

## Result

**Closed:** 2026-12-22 on the `linux74` branch (`playos-refdistro` commits `3d3f5d2`, `9ae6a5b`, `36f0b58` plus
the close-out pin commit).

- Pinned Linux 7.4 in `versions.lock` (v7.x source, SHA-256
  `59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6`) and all five
  defconfigs (`BR2_KERNEL_HEADERS_AS_KERNEL=y` +
  `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_7_1=y`); tarball hash enforced for both `linux`
  and `linux-headers` (`linux-7.4.tar.xz: OK`, `sha256: 59e4…`) via
  `board/patches/linux/linux.hash` and `board/patches/linux-headers/linux-headers.hash`.
  `0001-c23-bool-fix.patch` still applies and is applied in every build.
- Board configs migrated (Ally, QEMU, Intel): scratch `olddefconfig` on 7.4 showed
  **0 dropped / 0 changed** symbols and every required symbol present
  (`DRM_AMD_DC_FP=y`, `IOMMU_PT_AMDV1=y`, `HID_PLAYSTATION=y` with the
  `NEW_LEDS`/`LEDS_CLASS`/`LEDS_CLASS_MULTICOLOR` chain, `SECCOMP=y`, etc.).
- Builds on kernel release `7.4.0`: QEMU, emulator, Intel PC, Ally dev, Ally production.
  Installed-path kernels regenerated for Ally dev (`bzImage.install` 92,792,320 bytes,
  sha256 `2dd8c127d6710744578539d72978113067f7afe93b508ccf1578cf11a2ca21ab`) and production
  (`1faa5144075114312b0e2cda013c9385b17d6907fa73f3601b9dbcdf08499a98`) with
  `playos.installed=1`.
- **QEMU:** boot check (`Linux version 7.4.0`, `playos-init` PID 1); `qemu-pivot-check`
  passed (slot-a pivot + forced rollback); `qemu-update-e2e` 21/21; `qemu-shell-update-e2e`
  26/26 (KVM; screenshot OCR "Update downloaded - ready to apply"); boot-manager check passed
  (immediate + panic fallback to slot A).
- **Emulator:** `emulator-run` `com.playos.sample-bunnymark` PASSED (autostart honoured,
  manifest/exec/sandbox checks ok, compositor added the game surface; TCG).
- **Intel PC:** image built on 7.4.0 (hashes OK, patch applied); hardware boot not claimed.
- **Ally dev (installed path):** v3 bundle `playos-0.3.22.playosb` (rootfs sha
  `be3bcb62…`, boot payload 92,792,320 bytes sha `2dd8c127…` matching
  `output/ally/images/bzImage.install`) applied to inactive slot b and rebooted. `uname -r`
  = `7.4.0`; `/proc/cmdline` = `console=tty1 quiet loglevel=3 playos.installed=1`;
  `boot.json` active slot b, health good; `/EFI` mounted; boot timeline system ready at
  **2.953 s** (baseline 3.118 s). amdgpu `Display Core v3.2.401 initialized on DCN 3.1.4`;
  MT7921E Wi-Fi `wlp6s0` 192.168.0.115; CS35L41 both amps firmware loaded + ALC294 codec;
  xpad + ASUS HID devices; AMD-Vi IOMMU groups; microcode revision `0x0a704107`; no
  Landlock/seccomp warnings; `/data` profiles and games preserved; `com.playos.sample-bunnymark`
  launched as `playos-g`, reached `GAME_FOREGROUND`, controller matched, screenshot sha
  `72d49189…`. Both `playos.installed=1` and `playos.live=1` kernels are 7.4.0.
- **Tamper:** byte-flipped bundle rejected with `apply_failed: invalid_bundle`;
  active slot stayed b, device remained on 7.4.0; staged test bundles removed.
- **Production Ally:** `qemu-boot-check --production` passed (playos-init PID 1 on 7.4).

**Parked:**

- Ally live-USB boot for dev and production images on 7.4 — requires explicit USB flash
  authorization; verified instead: dev installed-path boot on the Ally and dev/production
  boots in QEMU.
- On-device 3-strike rollback on the Ally was not repeated; 3-strike/pivot and boot-manager
  fallback were verified in QEMU (`qemu-pivot-check`, `qemu-boot-manager-check`).
- Emulator TCG run reported no commit-rate sample (script passed); hardware FPS not measured.

**Spec changes:** Sprint 83 registered in `SUMMARY.md` and `roadmap.md` (Lane K); no ADRs or
platform contracts changed.
