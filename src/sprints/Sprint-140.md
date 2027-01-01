# Sprint 140 — MicroSD Card Support (Removable Storage)

**Goal:** The ROG Ally's microSD slot works end to end: the kernel binds the slot's Genesys Logic GL9755 SD host controller, `playos-init` detects an inserted card and mounts its filesystem read-only at a fixed path, `playos-shell` reports the card in Settings → Storage & Saves and can safely eject it, and sandboxed games can read files from it through the Landlock allowlist and `libplayos`.

**Primary outcome:** On the ROG Ally, inserting a FAT32 or exFAT microSD card makes `QueryStatus` report `removable.state = "mounted"` with the card's label, filesystem and free space within 2 s, Settings → Storage & Saves shows the same and offers Safe eject (which unmounts and latches until the card is removed or the device reboots), and a game running as uid 1001 can read a file from `/run/media/sdcard` and cannot write to it.

**Status:** 🟢 In progress (2027-01-01) — T1–T8 landed and host/QEMU-verified; ROG Ally hardware evidence parked (see Result).

**Sequencing:** Independent of the agent-native SDK track ([Sprint 139](Sprint-139.md)); the only shared repository is `playos-spec` (docs). Builds on S83/S84 (kernel 7.4 + Buildroot), S97 (1 Hz supervisor tick and after-resume hook), S98 (`SetHardwarePolicy`-style IPC request/response convention), S88/S89 (device profile), S119 (`playos-shell` OpenXMB screen patterns), S124 (optional Landlock rule pattern), S135 (path-root env overrides). Touches `playos-refdistro`, `playos-init`, `playos-runtime`, `playos-platform-api`, `playos-shell`, `playos-tools`, `playos-skills`, `playos-reference-devices`, `playos-spec`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-runtime playos-platform-api playos-shell playos-tools; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-spec/src/architecture.md` §12 (Storage Layout), `playos-spec/src/runtime-ipc.md` §5, this sprint, `playos-init/AGENTS.md`, `playos-refdistro/AGENTS.md`, `playos-shell/AGENTS.md`, `playos-platform-api/AGENTS.md`, and [Sprint 98](Sprint-98.md) (IPC request/response convention) and [Sprint 135](Sprint-135.md) (runtime/data path roots).

### State of the world (verified 2027-01-01)

**Hardware — live ROG Ally `192.168.0.115`, dev image build `2026-12-31T02:16:02Z` (spec `671d461`), kernel `7.4.0`:**

- The microSD slot is a **Genesys Logic GL9755 PCIe SD host controller**: `0000:07:00.0 vendor=0x17a0 device=0x9755 class=0x080501`, PCI-enumerated but **no driver bound** (`driver=` empty).
- No MMC support in the running kernel: `/sys/class/mmc_host` absent, `/dev/mmcblk*` absent, `grep -i mmc /proc/devices` empty, no `mmc`/`sdhci` lines in `dmesg`.
- `playos-refdistro/br2-external/board/ally/linux.config` (used by both `playos_ally_defconfig` and `playos_ally_production_defconfig`) has no MMC symbol; the built `output/ally/build/linux-7.4/.config` has `# CONFIG_MMC is not set` (line 4090) and `# CONFIG_EXFAT_FS is not set` (line 4728). `CONFIG_VFAT_FS=y`, `CONFIG_EXT4_FS=y`, `CONFIG_NLS_UTF8=y`, `CONFIG_NLS_CODEPAGE_437=y` are already set. All features are built-in (`# CONFIG_MODULES is not set`) — new symbols must be `=y`.
- Kernel 7.4 already supports this controller: `drivers/mmc/host/sdhci-pci-core.c:1959` has `SDHCI_PCI_DEVICE(GLI, 9755, gl9755)` and `:1964` a generic class match `{PCI_DEVICE_CLASS(SYSTEM_SDHCI, PCI_CLASS_MASK)}`; `drivers/mmc/host/Makefile:17` builds `sdhci-pci-gli.o` into `sdhci-pci.o`. `CONFIG_MMC_SDHCI_PCI` depends on `MMC_SDHCI && PCI` and selects `MMC_CQHCI`, `MMC_SDHCI_UHS2`, `IOSF_MBI if X86`, `MMC_SDHCI_IO_ACCESSORS` (`drivers/mmc/host/Kconfig:110`).
- The QEMU kernel config `br2-external/board/qemu-x86_64/linux.config` has no MMC either. Host QEMU 8.2.2 supports `-device sdhci-pci` + `-device sd-card`.

**PlayOS side today:**

- `playos-init` owns all mounts (static musl PID 1). Reusable helpers: `device_is_removable()` (`playos-init/src/mount.c:372`, reads `/sys/block/<disk>/removable`), `partition_parent_disk()` (`:324`), `read_ext4_label()` (`:284`), `find_data_partition()`/`data_partition_is_preferred()` (`:558`/`:540` — `/data` discovery *prefers* removable media on live/installer boots), `playos_data_create_dirs()` (`:1884`). eudev is optional (`playos_udev_start()` `:180` skips when `/sbin/udevd` is absent and backgrounds `udevadm settle`), so insertion detection must not depend on uevents.
- No removable-storage code exists; there is no mount outside `/`, `/EFI`, `/data`, `/run`, `/tmp`.
- Landlock (`playos-init/src/security/landlock.c`) has `landlock_add_path_rule_optional(ruleset_fd, LL_GAME_RO, ...)`, used for `/run/resolv.conf`, the Vulkan ICD and GLVND dirs — the same pattern serves the card mount.
- IPC: `playos-init/ipc/ipc.h` defines message type names; `SetHardwarePolicy` (`runtime-ipc.md:259`) replies with the same `type` plus `accepted`/`reason`. The shell reaches init through `playos-runtime` (`src/trusted_control.c`): `playos_trusted_query_status(-1, buf, n)` returns raw JSON, `playos_trusted_set_hardware_policy(...)` is the command pattern.
- Shell: Settings hub card index 7 is "Storage & Saves" and currently toasts "Storage & saves tools are coming soon" (`playos-shell/src/screen_settings.c:654`); there is no `SCREEN_STORAGE`. New screens must satisfy `playos-shell/tools/check-screen-wiring.sh` (ctest `screen_wiring`, 23 screens today): enum in `include/shell.h`, `case SCREEN_X: screen_x_enter/update/draw` in `src/main.c`, prototypes, definitions, `shell_perf_scene()` name, debug route in `shell_debug_screen_override()`, and a reset in `src/shell_screen_state.c`.
- `libplayos` is **0.12.0** (`PLAYOS_API_VERSION_MINOR 12`); `include/playos/playos_storage.h` holds storage paths. The next additive minor is **0.13.0 / minor 13** (follow `playos-memorymap/RECIPES/08-add-public-api-symbol.md`).
- Host suites today: `playos-init` 19 (`ctest`), `playos-shell` 31 (`BUILD_TESTS=ON`), `playos-runtime` 7, `playos-platform-api` 12 (stub).

**Verification infrastructure:** `playos-refdistro/scripts/qemu-boot-check.sh` launches `qemu-system-x86_64 -machine q35` (OVMF + virtio data disk on the dev path; `-kernel` + SeaBIOS on the production path). Ally evidence comes from the live device (`python3 playos-tools/tools/playos-dev/playos_dev.py doctor|shot|logs` or SSH `root@192.168.0.115`).

### Gotchas that will cost hours

- **Silent Kconfig dependency drops kernel features** (G-011): enabling one symbol without its prerequisites drops the feature silently; `CONFIG_MMC` without `CONFIG_MMC_BLOCK` yields a host with no `/dev/mmcblk*`. Diff the `olddefconfig` audit and verify sysfs/`dmesg` on the running kernel, not the file.
- **`=m` is unusable** — modules are off; every new symbol must be `=y`.
- **Stale binaries/packages in the image** (G-006): a local kernel/package edit can be skipped by Buildroot; use `<pkg>-rebuild` and check the symbol/binary in the image or on device. `playos-init` and the kernel must be rebuilt into a bundle and applied, not just compiled on host.
- **Never treat the boot/live USB as a card** (G-004, G-007): `/data` discovery prefers removable media on live/installer boots and live and installed systems share GPT names. Candidate selection must exclude the disk backing `/`, `/data`, the mounted ESP, and any disk carrying a `playos-data` partition.
- **`/sys/block/mmcblk*/removable` reads `0`** — MMC does not set `GENHD_FL_REMOVABLE` (`drivers/mmc/core/block.c:2558`; `disk_removable_show()` in `block/genhd.c:1034` only reports that flag). An SD card is present exactly when the `mmcblk*` block node exists; do not filter MMC disks with the removable flag.
- **Mount points are preconditions** (G-018): `mount()` returns `EINVAL` if the target directory does not exist; create `/run/media/sdcard` before mounting and clean up after unmounting.
- **`playos_trusted_*` returns 0 on success, -1 on error** (G-020); parse the JSON defensively and never assume a body on error.
- **`test_security` uses exit codes, not `assert()`** (G-016) — add the new card allow/deny assertions the same way.
- **Layout/UI bugs are invisible in code — screenshot the screen** (G-022); the Ally screenshot/photo is the evidence.
- **Settings hub index 7 is documented** — S115/S116 reference the hub card order (`Sprint-115.md:176`, `Sprint-116.md`); keep "Storage & Saves" at index 7 when wiring the screen.
- **Landlock rules are path-beneath rules**: a rule on `/run/media/sdcard` covers content only while the mount exists; a missing path must stay a no-op (`landlock_add_path_rule_optional`).
- **Every new `SCREEN_*` enum fails `screen_wiring`** until all six wirings exist (enum, main.c cases, prototypes, definitions, perf scene, debug route, state reset).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 140 — MicroSD Card Support (Removable Storage).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-140.md — the complete,
agent-ready spec. Also read playos-spec/src/architecture.md §12 (Storage Layout),
playos-spec/src/runtime-ipc.md §5, playos-refdistro/AGENTS.md, playos-init/AGENTS.md,
playos-shell/AGENTS.md and playos-platform-api/AGENTS.md.

WORK ISOLATED: implement tasks in the repositories the sprint names (playos-refdistro,
playos-init, playos-runtime, playos-platform-api, playos-shell, playos-tools, playos-skills,
playos-reference-devices, playos-spec). Every other repository is read-only reference.
The close-out task S140-T9 is coordinator-owned — do NOT do it.

DELIVERABLE: The ROG Ally microSD slot works end to end — the kernel binds the GL9755 SD host
(0000:07:00.0, 17a0:9755); playos-init mounts an inserted FAT32/exFAT/ext4 card read-only at
/run/media/sdcard and reports state via QueryStatus.removable, EjectRemovable and
RemovableStorageChanged; the shell's Settings → Storage & Saves shows the card and Safe eject;
sandboxed games read the card through a Landlock read-only rule and
playos_storage_get_removable_path(); QEMU validates the same path with an emulated PCI SDHCI
card. Boot/data discovery, live-USB and installer behaviour must be unchanged.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C playos-init
status -sb && git -C playos-shell status -sb, then read the facts in the sprint's "State of the
world". Commit per task with `subsystem: imperative summary`. Run `tools/check-sprints.sh` and
`mdbook build` in playos-spec, the repo ctests, `tools/check-screen-wiring.sh` in playos-shell,
`tools/check-sdk-docs.sh` in playos-tools, and `playos-skills/scripts/check-repo.sh`.
```

---

## Decisions locked

1. **Kernel ownership.** MMC support is enabled in the Ally kernel config (`br2-external/board/ally/linux.config`, shared by the Ally dev and production defconfigs) and the QEMU kernel config with `CONFIG_MMC=y`, `CONFIG_MMC_BLOCK=y`, `CONFIG_MMC_SDHCI=y`, `CONFIG_MMC_SDHCI_PCI=y` and `CONFIG_EXFAT_FS=y`. Everything built-in (`=y`) — modules are off. Intel and emulator configs are untouched.
2. **init owns the mount.** `playos-init` (PID 1, root) discovers, probes, mounts, unmounts and reports removable cards; the shell only reads state and sends `EjectRemovable`. No userspace daemon or udev rule is added.
3. **One fixed mount point.** Every card mounts at `/run/media/sdcard` (tmpfs-backed, created by init before mounting). No per-label or per-UUID directories in v1.
4. **Read-only v1.** Cards are mounted read-only (`MS_RDONLY`); PlayOS never writes, formats or fsck's a card. vfat/exFAT mount `ro,iocharset=utf8,umask=022`; ext4 mounts `ro,norecovery`. Files are readable by uid 1001; nothing writable is exposed.
5. **Supported filesystems.** vfat (FAT12/16/32), exFAT and ext4, identified by magic bytes (no libblkid — init is static musl). Anything else (NTFS, unknown, unreadable superblock) is reported as `state: "unsupported"` and never mounted.
6. **Card address.** The card's filesystem is the first partition of the removable disk when a partition table is present, otherwise the whole device. Partition naming uses the existing helper (`mmcblk0p1` vs `sda1`).
7. **Never a boot or data medium.** A candidate disk is either an `mmcblk*` disk whose block node exists (MMC does **not** set `GENHD_FL_REMOVABLE` — `drivers/mmc/core/block.c:2558` — so `/sys/block/mmcblk0/removable` reads `0`; the node itself exists only while a card is inserted; require `size > 0`) or an `sd*` disk with `/sys/block/<disk>/removable` = `1` (USB card readers). It is rejected when it backs `/`, `/data` or the mounted ESP, or when any partition carries a `playos-data` GPT partition/type name. A live-USB stick is therefore never mounted as a card, and `/data` discovery and installer disk enumeration keep today's behaviour.
8. **Detection is polled.** Card state is re-evaluated on the existing 1 Hz supervisor tick, at boot and after resume (S97); no uevent/udev dependency. Insert/remove transitions emit an async `RemovableStorageChanged` event.
9. **Eject latch is in memory.** `EjectRemovable` unmounts and remembers "ejected" until the card is removed; reinsertion or reboot clears the latch and re-mounts an inserted card. Nothing persists on `/data`.
10. **IPC shape follows S98.** `QueryStatus` gains a `removable` object; `EjectRemovable` replies `{ "type": "EjectRemovable", "accepted": true|false, "reason": "no_card"|"busy"|"failed" }`; an async `RemovableStorageChanged` carries the same `removable` object. `playos-runtime` gains the matching trusted client wrappers. An **absent** `removable` object (desktop session `playos-session`, older init) is treated by consumers as `empty`/unavailable and disables Safe eject.
11. **Landlock rule is fixed at exec.** A game launched while no card is mounted does not gain access when a card is inserted afterwards; the ruleset is immutable after `exec` and the game must be relaunched. This is documented behaviour, not a defect.
12. **Games read the card through the sandbox.** `playos-init` adds an optional read-only Landlock rule for `/run/media/sdcard` (no-op when absent). `libplayos` gains one additive symbol `playos_storage_get_removable_path()` returning the fixed path when a card is mounted and `NULL` otherwise — **0.13.0 / minor 13**, SONAME unchanged (`libplayos.so.0`). The path is not affected by `PLAYOS_DATA_DIR`; it is `NULL` whenever `/run/media/sdcard` is not a mount point.
13. **No device-profile capability.** The profile schema and capability ids are unchanged: a static capability cannot express "card inserted". Slot hardware is documented in `playos-reference-devices`; state comes from the runtime `removable` object.
14. **The shell surface is a screen, not a browser.** A new `SCREEN_STORAGE` reachable from Settings → Storage & Saves (hub card index 7) shows internal `/data` usage and the card state/label/filesystem/capacity/free space plus a Safe eject row. Browsing card contents, importing games and writing to the card are out of scope.
15. **QEMU proves the userspace path.** The QEMU kernel gets the same MMC symbols and `scripts/qemu-boot-check.sh` accepts an optional `--sdcard <img>` (emulated `sdhci-pci` + `sd-card`); without the flag the script behaves as today. Hardware acceptance still requires the live Ally.

---

## Design

### Hardware and kernel evidence

| Item | Value |
|---|---|
| PCI device | `0000:07:00.0` vendor `0x17a0` device `0x9755` class `0x080501` (SD Host controller) — Genesys Logic GL9755 |
| Driver today | none bound; `/sys/class/mmc_host` absent; `/dev/mmcblk*` absent |
| Kernel match (7.4) | `drivers/mmc/host/sdhci-pci-core.c:1959` `SDHCI_PCI_DEVICE(GLI, 9755, gl9755)`; `:1964` generic `PCI_DEVICE_CLASS(SYSTEM_SDHCI, PCI_CLASS_MASK)` |
| Build wiring | `drivers/mmc/host/Makefile:17` includes `sdhci-pci-gli.o` in `sdhci-pci.o` |
| Required symbols | `CONFIG_MMC=y`, `CONFIG_MMC_BLOCK=y`, `CONFIG_MMC_SDHCI=y`, `CONFIG_MMC_SDHCI_PCI=y`, `CONFIG_EXFAT_FS=y` (`MMC_SDHCI_PCI` selects `MMC_CQHCI`, `MMC_SDHCI_UHS2`, `IOSF_MBI`, `MMC_SDHCI_IO_ACCESSORS`) |
| Filesystems already present | `CONFIG_VFAT_FS=y`, `CONFIG_EXT4_FS=y`, `CONFIG_NLS_UTF8=y`, `CONFIG_NLS_CODEPAGE_437=y` |
| Current config | Ally `.config`: `# CONFIG_MMC is not set` (line 4090), `# CONFIG_EXFAT_FS is not set` (line 4728) |
| QEMU | host QEMU 8.2.2 supports `-device sdhci-pci` + `-device sd-card` |

### State model

`QueryStatus` response gains a `removable` object:

```json
{
  "v": 1,
  "type": "StatusReport",
  "removable": {
    "state": "mounted",
    "device": "/dev/mmcblk0p1",
    "fs": "vfat",
    "label": "GAMES",
    "mount_path": "/run/media/sdcard",
    "total_bytes": 31914983424,
    "free_bytes": 12000000000
  }
}
```

`state` values: `empty` (no card), `mounted`, `ejected` (latched until removed), `unsupported` (card present, filesystem not supported), `error` (probe/mount failure). When the state is not `mounted`, `device`, `fs`, `label` and `mount_path` are `null` and the sizes are `0`; the shell handles every state explicitly. `RemovableStorageChanged` carries the same object with `"type": "RemovableStorageChanged"` and is emitted on every state transition.

### Candidate selection

```
for each /sys/block/<disk> (skip loop*, ram*, zero-size disks):
    removable media only when:
        disk name starts with "mmcblk"          (node exists only while the card is inserted;
                                                 GENHD_FL_REMOVABLE is NOT set for MMC)
        OR /sys/block/<disk>/removable == 1     (USB card readers / removable sd*)
    reject if the disk backs / , /data , or the mounted ESP
    reject if any partition carries the playos-data GPT name/type
    first accepted disk becomes the candidate
device = first partition of the candidate when a partition table exists, else the whole disk
```

MMC card removal destroys the `mmcblk*` block device node, so the same scan that finds a
candidate also detects removal. QEMU's emulated `sdhci-pci` presents an `mmcblk0` device,
so the QEMU path exercises the same `mmcblk*` rule.

Reuses `device_is_removable()`, `partition_parent_disk()` and the partition helpers in `playos-init/src/mount.c`. Every rejection is logged via `playos_log_write(s, "storage", ...)`.

### Mount table

| fs | Detection | Mount options | Notes |
|---|---|---|---|
| vfat | boot sector `0x55AA` + FAT signature (offset 54 / 82) | `ro,iocharset=utf8,umask=022` | FAT12/16/32; label from the boot sector; free space via `statvfs` |
| exFAT | OEM name `"EXFAT   "` at offset 3 | `ro,iocharset=utf8,umask=022` | requires `CONFIG_EXFAT_FS=y` |
| ext4 | magic `0xEF53` at superblock offset `0x438` | `ro,norecovery` | `read_ext4_label()` already reads the label; `norecovery` avoids journal replay (never writes) |
| anything else | — | — | `state: "unsupported"` |

Labels come from bounded direct reads (no external tools). Sizes come from `statvfs("/run/media/sdcard")` after mount.

### Lifecycle

```
boot / 1 Hz tick / after-resume:
    scan candidates
      none                  → umount if mounted; state=empty; clear eject latch
      candidate && latched  → state=ejected (do not mount)
      candidate && !latched → probe fs
                                unsupported → state=unsupported
                                supported   → mount ro at /run/media/sdcard
                                                ok   → state=mounted
                                                fail → state=error (reason logged)
EjectRemovable:
    mounted      → umount, state=ejected, set latch → accepted:true
    no card      → accepted:false, reason:"no_card"
    umount fails → accepted:false, reason:"busy"
```

Every transition emits `RemovableStorageChanged`. A card pulled while mounted is detected on the tick (device/sysfs entry disappears); umount is attempted and the stale mount is never left behind.

### Shell screen (`SCREEN_STORAGE`)

- Reached from Settings → Storage & Saves (hub card index 7), replacing the "coming soon" toast.
- Rows: Internal storage (`/data` used/free), Removable card (state line, label, filesystem, `used / total`, free), and a **Safe eject** action row (enabled only when `mounted`, A confirms, toast on result).
- Every state (`empty`, `unsupported`, `error`, `ejected`) is explicit text, never a blank panel.
- 1 Hz refresh through `playos_trusted_query_status`; `RemovableStorageChanged` is optional acceleration (polling stays the source of truth).
- Debug route `storage`, PERF scene `storage`, state struct in `shell_screen_state.{h,c}`; all wirings so `playos-shell/tools/check-screen-wiring.sh` passes.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Ally + QEMU `linux.config` MMC/SDHCI-PCI/exFAT symbols; `scripts/qemu-boot-check.sh --sdcard <img>` optional emulated card; `br2-external/package/playos-platform-api/playos-platform-api.mk` 0.13.0 + `output/ally` rebuild and `scripts/export-sdk.sh output/ally`; rebuild dev/prod Ally kernels and verify the GL9755 binding in the image |
| `playos-init` | Removable-card scan + fs probe + read-only mount + unmount + eject latch on the 1 Hz/resume tick; `QueryStatus.removable`; `EjectRemovable` handler; `RemovableStorageChanged` event; Landlock optional RO rule for `/run/media/sdcard`; host suites `test_storage` and extended `test_security` |
| `playos-runtime` | Trusted client wrappers for `EjectRemovable` and the `removable` status/event; ctest updates |
| `playos-platform-api` | `playos_storage_get_removable_path()` + tests; bump 0.13.0 / minor 13 (`CMakeLists.txt` project + target, `playos.h`, `playos.pc`, AGENTS); `PLAYOS_BACKEND=stub` ctest |
| `playos-shell` | `SCREEN_STORAGE` OpenXMB screen, Settings hub index 7 wiring, `storage_model` + `test_storage_model`, perf scene/debug route/state reset, `check-screen-wiring.sh` |
| `playos-tools` | `docs/api-reference.md` (0.13.0 symbol list), `docs/sdk.md`, `pkgconfig/playos.pc` 0.13.0, `tools/check-sdk-docs.sh` counts |
| `playos-skills` | `references/sdk.md` API/version note if the symbol list is tracked |
| `playos-reference-devices` | `rog-ally/README.md` + `device-profile.toml` note: GL9755 slot, kernel symbols, mount-path contract |
| `playos-spec` | `runtime-ipc.md` storage messages, `security-model.md` §7 `/run/media/sdcard` row, `architecture.md` §12 removable layout, `playos-shell-spec.md` Storage screen, `testing.md` Layer 6 storage test, this sprint |
| No change | `playos-compositor`, `playos-cloud`, `playos-marketplace`, `playos-samples`, `playos-foundation` |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S140-T1 | Kernel: add `CONFIG_MMC=y`, `CONFIG_MMC_BLOCK=y`, `CONFIG_MMC_SDHCI=y`, `CONFIG_MMC_SDHCI_PCI=y`, `CONFIG_EXFAT_FS=y` to `br2-external/board/ally/linux.config` (dev + production) and `br2-external/board/qemu-x86_64/linux.config`; clean `olddefconfig` audit; record bzImage/squashfs size deltas | `playos-refdistro` | done |
| S140-T2 | `playos-init`: removable-card discovery (`mmcblk*` node presence / `sd*` removable), fs-magic probe (vfat/exFAT/ext4), `mkdir -p` `/run/media/sdcard`, read-only mount, 1 Hz/resume/boot re-probe, unmount, eject latch, `"storage"` log lines; `tests/host/test_storage.c` (injectable mount/probe seam) | `playos-init` | done |
| S140-T3 | IPC contract: `QueryStatus.removable`, `EjectRemovable` request/response (`accepted`/`reason`), async `RemovableStorageChanged`; `ipc.h` types, init handler + host test of the JSON, `playos-runtime` trusted client; `runtime-ipc.md` section | `playos-init`, `playos-runtime`, `playos-spec` | done |
| S140-T4 | Landlock: optional read-only rule for `/run/media/sdcard`; `test_security` allow-read/deny-write assertions; `security-model.md` §7 row | `playos-init`, `playos-spec` | done |
| S140-T5 | Platform API: `playos_storage_get_removable_path()` + tests; libplayos 0.13.0/minor 13 bumps; `platform-api.md` storage section; SDK docs/checker/pkgconfig; skills note; `playos-platform-api.mk` 0.13.0 | `playos-platform-api`, `playos-tools`, `playos-skills`, `playos-spec`, `playos-refdistro` | done |
| S140-T6 | Shell: `SCREEN_STORAGE` OpenXMB screen, Settings hub index 7 wiring, `storage_model` + `test_storage_model`, perf scene/debug route/state reset, `check-screen-wiring.sh`, `playos-shell-spec.md` (depends on the `playos-runtime` wrapper from S140-T3; `removable` absent = empty) | `playos-shell`, `playos-spec` | done |
| S140-T7 | QEMU validation: `scripts/qemu-boot-check.sh --sdcard <img>` (emulated `sdhci-pci` + `sd-card`), card image helper (`mkfs.vfat`/`mformat`), boot-time mount + `QueryStatus` assertion, no-SD regression run on dev and production paths | `playos-refdistro` | done |
| S140-T8 | Docs sync: `architecture.md` §12 removable layout, `testing.md` Layer 6 storage test, `kernel-config.md` MMC/SDHCI/exFAT block, `playos-reference-devices` slot note | `playos-spec`, `playos-reference-devices` | done |
| S140-T9 | Close-out: Result write-up, Ally evidence (GL9755 binds, card mount, shell screenshot, game read/deny, eject), `versions.lock` pins, roadmap/STATUS status | `playos-spec`, `playos-refdistro` | in progress (host + QEMU verified; Ally hardware parked) |

---

## Acceptance Criteria (exit)

1. On the Ally running the new dev image, `0000:07:00.0` (`17a0:9755`) is bound to `sdhci-pci`, `/sys/class/mmc_host` exists and `dmesg` reports the MMC host; `nvme`, `mt7921e`, `amdgpu` and `xhci` stay bound. Evidence: SSH output + `build-info` hash.
2. Inserting a FAT32 card before boot or at runtime on the Ally: within 2 s `playos-init` logs the mount and `QueryStatus.removable` reports `state:"mounted"` with correct `fs`, `label`, and `total_bytes`/`free_bytes` within 1 % of `df`; a file on the card is readable from the shell.
3. An exFAT card and an ext4 card mount read-only with the correct `fs`; a card with an unsupported filesystem reports `state:"unsupported"` and is not mounted; a mount failure reports `state:"error"` and never blocks boot or the tick.
4. Safe eject from Settings → Storage & Saves unmounts, reports `state:"ejected"` and does not remount while the card stays inserted; removing and reinserting clears the latch and remounts; a reboot with the card inserted remounts it.
5. Pulling a mounted card leaves no `/run/media/sdcard` entry in `/proc/mounts` within 2 s and state returns to `empty`; no kernel oops or hang.
6. A sandboxed game (uid 1001) reads a file from `/run/media/sdcard` when mounted, is denied a write attempt, and sees nothing when no card is mounted; `/data` selection, live-USB boot and installer disk enumeration behave exactly as before (existing suites + new negative test).
7. `libplayos` 0.13.0 exports `playos_storage_get_removable_path()` (returns `/run/media/sdcard` when mounted, `NULL` otherwise); SONAME `libplayos.so.0` and the rest of the ABI unchanged; `playos-platform-api` ctest green (12 → ≥13 suites).
8. QEMU with `--sdcard <img>` boots, mounts the emulated card and reports it in `QueryStatus`; `qemu-boot-check.sh` without the flag stays green; QEMU and Ally dev/prod kernels build clean.
9. Host suites: `playos-init` ctest green (19 → ≥21 incl. `test_storage`, extended `test_security`), `playos-shell` ctest green (31 → ≥32 incl. `test_storage_model`) with `screen_wiring` passing (24 wired screens), `playos-runtime` ctest green, `playos-tools` `tools/check-sdk-docs.sh` 0 failures, `playos-skills/scripts/check-repo.sh` 0 failures, `tools/check-sprints.sh` 0 failures, `mdbook build` clean.
10. Spec/result: Sprint-140 Result filled with commit hashes and evidence; `versions.lock` bumped in `playos-refdistro`; `SUMMARY.md`/`roadmap.md`/`playos-memorymap/STATUS.md` updated; parked items listed.

---

## Test Strategy

- **Host (`ctest`):** `playos-init` `test_storage` drives discovery/probe/mount/unmount/eject transitions through an injectable seam (no real mount), plus candidate rejection cases (boot disk, playos-data disk, live USB); `test_security` adds allow-read / deny-write assertions for the card path; `playos-platform-api` covers `playos_storage_get_removable_path()` (mounted/absent, env-root override); `playos-shell` `test_storage_model` covers every state string, label/fs/size formatting and action availability; `screen_wiring` covers the new enum.
- **QEMU (Layer 3/4):** `qemu-boot-check.sh --sdcard <fat32.img>` with the emulated `sdhci-pci`/`sd-card` proves kernel config, detection, mount and `QueryStatus` on the dev image; a run without the flag proves no regression.
- **On device (ROG Ally):** required for hardware acceptance (the GL9755 is only real on the Ally): card insert at boot and at runtime, FAT32/exFAT/ext4, unsupported filesystem, safe eject, pull, reboot remount, game read/write denial, Settings screenshot; record hashes and logs in the Result.
- Without hardware, criteria 1–6 stay unverified; kernel config/build, host suites and QEMU prove the rest.

---

## Risks

| Risk | Mitigation |
|---|---|
| GL9755 probe or timing quirk on 7.4 (UHS-I / 1.8 V switching) | The 7.4 driver already matches `GLI/9755`; if probe fails, capture `dmesg`, try quirks only in a scratch build, keep the card read-only, and record the hardware finding rather than shipping a workaround |
| Kconfig silently drops MMC (missing prerequisite) | `olddefconfig` audit + assert the four MMC symbols and `CONFIG_EXFAT_FS` in the built `.config` and on-device sysfs |
| Kernel size / boot time regression | Measure bzImage + squashfs delta and boot-ready time in the Result |
| Auto-mounting unintended removable media (USB stick, live USB) | Explicit rejection rules (backing disk of `/`, `/data`, ESP; `playos-data` name) + negative tests + QEMU live/USB checks |
| exFAT missing because the kernel was not rebuilt | `<pkg>-rebuild`, verify `CONFIG_EXFAT_FS=y` in the running kernel / `dmesg` |
| `umount` busy (open file) | Reply `accepted:false, reason:"busy"` and toast in the shell; no lazy umount in v1 |
| New libplayos symbol breaks ABI/checker | Follow `RECIPES/08-add-public-api-symbol.md`; additive minor 0.13.0, SONAME unchanged; C++ header check + SDK checker stay green |
| Shell screen wiring check fails on the new enum | Wire enum, main.c cases, prototypes, definitions, perf scene, debug route and state reset before running `screen_wiring` |
| Eject latch racing with a tick remount | Single-threaded init loop: the latch is checked inside the same tick that would mount |

---

## Result

**Closed:** 2027-01-01 — code, host tests and QEMU evidence landed; ROG Ally hardware evidence parked.

- **Kernel (T1):** `CONFIG_MMC=y`, `CONFIG_MMC_BLOCK=y`, `CONFIG_MMC_SDHCI=y`, `CONFIG_MMC_SDHCI_PCI=y`, `CONFIG_EXFAT_FS=y` in `br2-external/board/ally/linux.config` (dev + production share it) and `br2-external/board/qemu-x86_64/linux.config`. `olddefconfig` audit of the merged Ally `.config`: selects resolve (`MMC_SDHCI_IO_ACCESSORS`, `MMC_SDHCI_UHS2`, `MMC_CQHCI`, `MMC_RICOH_MMC`, `MMC_BLOCK_MINORS=8`, `EXFAT_DEFAULT_IOCHARSET="utf8"`), nothing dropped. `make qemu-build` completed rc=0 (7m15s); the built `output/qemu` kernel carries all five symbols; `output/qemu/images/bzImage` is 39,695,872 B.
- **QEMU evidence (T7):** `scripts/make-sdcard-image.sh /tmp/s140-sdcard.img PLAYOSSD` (64 MiB FAT32) + `scripts/qemu-boot-check.sh --timeout 60 --sdcard /tmp/s140-sdcard.img` →
  `[storage] removable state=mounted device=/dev/mmcblk0 fs=vfat label=PLAYOSSD at /run/media/sdcard`
  (asserted by the script; boot log `/tmp/tmp.9Mo9CaUouv`). The same check without `--sdcard` passes (`playos-init started as PID 1`, no mount assertion).
- **`playos-init` `86b9b47` (T2–T4):** `include/playos-init/removable.h` + `src/removable.c` (mmcblk-presence / `sd*` removable scan with protected-disk and `playos-data` exclusion, vfat/exFAT/ext4 magic probe + label, read-only mount options, JSON, 1 Hz tick + after-resume re-probe, eject latch), `ipc_handler.c` (`QueryStatus.removable`, `EjectRemovable`, `RemovableStorageChanged`), `ipc/ipc.h` types, `main.c` tick, `shutdown.c` post-resume, Landlock optional read-only `/run/media/sdcard` rule; new `test_storage`, extended `test_security` → **ctest 20/20**.
- **`playos-runtime` `d62bbef` (T3):** `playos_trusted_eject_removable()`, `PLAYOS_TRUSTED_EVENT_REMOVABLE_STORAGE_CHANGED`; `eject-removable-client` fake-server test → **ctest 8/8**.
- **`playos-platform-api` `980a8d3` (T5):** `playos_storage_get_removable_path()` + `playos__storage_is_mount_point`; libplayos **0.13.0 / minor 13** (`CMakeLists.txt`, `playos.h`, `playos.pc`, `playos-platform-api.mk`); `test_storage_removable` → **ctest 13/13** (stub; evdev build compiles clean).
- **`playos-shell` `6cec024` (T6):** `storage_model.c/.h`, `screen_storage.c`, `SCREEN_STORAGE` enum + main.c enter/update/draw + PERF scene `storage` + debug route `storage`/`sdcard` + state reset, Settings hub index 7 opens the screen, `test_storage_model` → **ctest 32/32**, `check-screen-wiring.sh` **OK 24 screens**.
- **`playos-refdistro` `3001999` (T1/T5/T7):** kernel configs, `scripts/qemu-boot-check.sh --sdcard`, `scripts/make-sdcard-image.sh`, `playos-platform-api.mk` 0.13.0, `versions.lock` pins for init/runtime/platform-api/shell.
- **Docs:** `playos-spec` (`runtime-ipc.md`, `security-model.md` §7, `architecture.md` §12, `platform-api.md` §5.5, `kernel-config.md`, `testing.md` Layer 6, `playos-shell-spec.md`, `SUMMARY.md`, `roadmap.md` Lane Q); `playos-reference-devices` `4a502be`; `playos-tools` (`docs/api-reference.md` 93 symbols, `docs/sdk.md`/`troubleshooting.md`/README 0.13.0, `sdk/pkgconfig/playos.pc`, `tools/check-sdk-docs.sh` → **841 checks / 0 failures**); `playos-skills` ABI line (`check-repo.sh` 0 failures).
- **Parked (recorded in `playos-memorymap/STATUS.md` §Parked):** ROG Ally hardware evidence — the Ally still runs `dev-s125-20261230` without MMC; it needs a rebuilt dev image/bundle with this kernel + packages, then the `07:00.0` `sdhci-pci` bind, card insert at boot/runtime, FAT32/exFAT/ext4, unsupported card, safe eject, pull, reboot remount, Settings → Storage & Saves screenshot and sandboxed game read/deny. Also parked: Ally dev/production image builds (only the QEMU target was built) and the `playos-skills` commit (repo carries in-flight S139 edits).
- **Spec changes:** new removable-storage contract in `runtime-ipc.md`, `architecture.md` §12, `security-model.md` §7 and `playos-shell-spec.md`; additive libplayos 0.13.0 (minor 13); `kernel-config.md` MMC/SDHCI/exFAT block.
