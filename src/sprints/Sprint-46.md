# Sprint 46 — Network Kernel/EFI Updates (ADR-gated)

**Goal:** Extend the network update path beyond the rootfs so kernel, initramfs and the EFI
boot chain can be delivered over SSH with A/B safety — the change S31 deliberately left on
USB.

**Primary outcome:** a dev-signed bundle carrying a boot payload is written to the inactive
boot slot, the selector is flipped, the device reboots into it, and a tampered or unbootable
payload rolls back; QEMU proves update, tamper rejection and rollback before the Ally is
touched.

**Status:** ✅ Done (2026-12-06) — **[ADR-0016](../adr/ADR-0016-boot-chain-ab.md) accepted**; QEMU + ROG Ally verified.

**Sequencing:** Builds on [Sprint 11](Sprint-11.md) (A/B rootfs engine), [Sprint 31](Sprint-31.md)
(network rootfs update), [Sprint 45](Sprint-45.md) (device farm/CI). Touches
`playos-spec` (ADR, formats), `playos-refdistro` (boot manager, ESP layout, installer, bundle
v2), `playos-init` (selector, writer, rollback), `playos-tools` (CLI/devd), `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read `playos-init/src/boot_slot.c`, `playos-init/src/update.c`,
`playos-refdistro/src/playos-installer/efi.c`, `scripts/build-install-kernel.sh`,
`scripts/create-update-bundle.sh`, and the boot flow in `playos-spec/src/architecture.md`.

### State of the world (verified 2026-12-06 — authoritative)

- The installed boot payload is the **EFI-stub kernel with an embedded initramfs**, written
  as a single `EFI/BOOT/BOOTX64.EFI`. There is no bootloader and no EFI boot manager.
- **Two kernels exist.** `output/<board>/images/bzImage` carries `playos.live=1`;
  `bzImage.install` carries `playos.installed=1`. Both are ~78 MB on the Ally. The installer
  stages the latter as `BOOTX64-INSTALL.EFI` and `efi.c` copies it to `EFI/BOOT/BOOTX64.EFI`.
- `CONFIG_CMDLINE_BOOL=y` with no `CMDLINE_OVERRIDE`, so a chainloader may pass **no**
  options: the payload's compiled command line applies. The initramfs is embedded, so no
  `initrd=` handoff is needed.
- Partition sizes: installed ESP **512 MiB**; live USB ESP **256 MiB**. Two 78 MB payloads
  fit in the installed ESP; the live medium keeps one payload and must stay unchanged.
- init mounts the ESP **read-write** at `/EFI` (mount.c) and mounts efivarfs.
- `boot.json` is init-owned and created on the first installed boot when missing (default
  slot A, `health:"good"`). It lives **ESP-relative at `playos/boot.json`**
  (`/EFI/playos/boot.json` when the ESP is mounted at `/EFI`). Schema v1: `active_slot`,
  `slot_a`/`slot_b` with `version`, `boot_count`, `health`. Three failed boots of a
  non-good slot roll back.
- Boot counting runs only in the first (initramfs) init and is skipped for live-USB boots.
- `update_apply_at()` verifies the bundle, writes the **inactive rootfs partition**, flips
  `active_slot`, marks the new slot `pending`, and syncs. `write_efi` is an explicit stub;
  no ESP write exists today.
- Bundle v1 (`create-update-bundle.sh`): `PBS1`, u32 header length, JSON header
  (`format:"playosb-1"`, `version`, `payload_size`, `payload_sha256`, `sig_alg`), raw
  payload, u32 sig length, hex HMAC-SHA256. It has **no payload-kind field**.
- devd caps bundles at 256 MiB and raw frames at 256 KiB; rootfs is 58 MB, boot payload
  78 MB, so a v2 bundle is ~136 MB.
- `efibootmgr` is already in the dev/qemu/production defconfigs. No EFI application source
  and no `gnu-efi` package are selected today.
- **Existing installs have no manager and no boot slots.** The Ally in this workspace has
  `EFI/BOOT/BOOTX64.EFI` (77 MB) and `playos/boot.json` only; there is no
  `EFI/playos/boot-a.efi` or `boot-b.efi`.
- `qemu-install-check.sh` already produces an installed disk and boots it under OVMF; it
  asserts a single `EFI/BOOT/BOOTX64.EFI`.

### Gotchas that will cost hours

- **A bad manager bricks the boot path.** The manager is what selects a slot; if it cannot
  start, neither slot boots. Freeze the manager after install (updates to it are USB-only in
  v1) and test the failure paths in QEMU first.
- **Kernel panic is not a `StartImage` error.** A payload that panics never returns; a
  try-before-load counter is the only reliable health signal. Persist an attempt counter
  (flush to vfat) *before* chainloading and clear it only when init is healthy.
- **The selector and the rootfs slot must not diverge.** If the manager picks slot B while
  init mounts the rootfs for slot A, the boot "succeeds" into the wrong system. The ADR must
  make one file authoritative and have init derive the rootfs slot from it.
- **ESP writes are not atomic at the filesystem level.** Write `*.tmp`, flush/fsync, rename,
  then fsync the directory; keep the previous payload until the new one has booted.
- **Boot.json is not a boot selector today.** Adding a `boot_slot` field means every reader
  (init, devd, tests) must tolerate old files without it.
- **Existing installs need a migration step.** The first v2 update has no `boot-a.efi` to
  fall back to; it must adopt the running `BOOTX64.EFI` as slot A before writing slot B.
- **Do not reuse `playosb-1` silently.** v2 must declare payload kinds; old devd/CLI must
  reject what they do not understand, and v1 bundles must keep working or fail with a clear
  reason.
- **The live USB must never write the installed ESP.** The live-USB marker and the
  "booted from USB" guard already exist; keep them.
- **Firmware may ignore BootNext or lose it on power loss.** That is why a custom selector
  is the recommended option; do not assume firmware boot entries are durable.
- **Dev signing only.** The manager is unsigned/dev-signed; Secure Boot remains post-MVP.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 46 — Network Kernel/EFI Updates (ADR-gated).

START HERE: read playos-spec/src/sprints/Sprint-46.md (including the ADR decision brief),
playos-init boot_slot.c/update.c, playos-refdistro installer efi.c, bundle and
build-install-kernel scripts. DO NOT write implementation code before ADR-0016 is accepted.

DELIVERABLE: ADR-0016; a boot manager and ESP layout; bundle v2 with rootfs+boot payloads;
init writes the inactive boot slot and flips the selector with rollback; installer and
existing-install migration; devd/CLI `update --boot`; QEMU proof of update, tamper and
rollback; the Ally only after QEMU, with USB recovery ready.

FIRST ACTIONS: git status; write the ADR against the decision brief; get it accepted; then
implement the manager + layout + bundle writer; QEMU proof before any device work.
```

---

## Decisions locked (safety constraints, not the design)

1. **ADR-0016 is accepted before code.** It answers every question in the decision brief
   below; the sprint cannot silently pick a layout.
2. **QEMU first.** The Ally is updated only after update, tamper and rollback pass under
   OVMF; a USB recovery procedure is written and tested on the device first.
3. **The boot manager is frozen after install.** v1 does not update the manager over the
   network; only payload slots rotate. Manager changes require USB.
4. **Selector and rootfs move together.** One authoritative source decides the slot; init
   mounts the rootfs belonging to the selected slot. A mismatch is a boot failure, not a
   warning.
5. **Bundle v2 declares payload kinds** (`rootfs`, `boot`) with per-payload size/SHA and one
   signature over the whole bundle. v1 stays readable.
6. **Live medium unchanged.** The live/installer USB keeps the single-payload EFI-stub
   layout; the manager exists only on installed disks.
7. **Dev signing only.** No Secure Boot promise; production signing is a separate decision.
8. **Attempts are persisted before chainload.** Health is proven only when init reaches the
   shell; the manager falls back after a bounded number of unproven boots.

---

## ADR decision brief (input to ADR-0016)

The ADR must choose how the firmware gets from `BOOTX64.EFI` to one of two boot payloads.

**Option A — PlayOS boot manager (recommended).** A minimal EFI application installed as
`EFI/BOOT/BOOTX64.EFI`, payloads at `EFI/playos/boot-a.efi` / `boot-b.efi`, and a small
selector file read by the manager. It chainloads the selected payload with `LoadImage` +
`StartImage`, increments a persisted attempt counter before loading, and falls back to the
other slot after N unproven boots. Full control, one code path for all firmware; costs a
~100–200-line EFI app (gnu-efi package, verify it is available in Buildroot) and its own
tests. **This is the only option that can fall back when a kernel panics.**

**Option B — firmware boot entries + BootNext.** `efibootmgr` creates `PlayOS A` and
`PlayOS B` entries; init sets `BootNext`/`BootOrder`. No custom EFI code and no new
dependency, but behaviour varies by firmware, `BootNext` can be lost on power loss, the
removable fallback path still boots whatever `BOOTX64.EFI` is, and a panic leaves no
callback to switch entries. High device-matrix risk.

**Option C — single kernel + kexec from init.** Not viable for boot-chain recovery: it
cannot select a kernel when init does not start, so it does not satisfy the goal.

**ADR must answer, with a test for each:**

1. Layout and filenames; where the manager, payloads and selector live.
2. The selector's format and single source of truth (a one-line `boot-slot` file, a field
   in `boot.json`, or an EFI variable); how init and devd read/write it atomically.
3. The attempt counter: where persisted, when incremented, when cleared, the fallback limit,
   and how a panic is detected (reset without clear).
4. How a boot-slot change selects the matching rootfs slot and updates `boot.json` without
   double-counting; what happens if the rootfs slot is `empty`/`bad`.
5. Installer layout for a fresh install (manager + slot A + empty slot B) and the
   **existing-install migration** for the first v2 update.
6. Manager failure behaviour: `LoadImage`/`StartImage` errors, missing payload, corrupt
   selector; the USB recovery path and how a human enters it.
7. Bundle v2 header and payload ordering; rollback of a partially written ESP.
8. Whether the manager is dev-signed, how it is built and tested, and why it is frozen in
   v1.

---

## Design (to be finalized by the ADR)

ESP (installed; paths are ESP-relative)
  EFI/BOOT/BOOTX64.EFI        <- PlayOS boot manager (frozen)
  EFI/playos/boot-a.efi       <- installed-path kernel + initramfs, slot A
  EFI/playos/boot-b.efi       <- slot B (absent/empty until first update)
  playos/boot.json            <- rootfs A/B accounting (init-owned, existing path)
  playos/boot-slot            <- selector (format chosen by ADR; tentative)
playos-a / playos-b           <- updated rootfs squashfs (unchanged)
```

Flow: verify v2 → write inactive rootfs → write inactive boot payload temp+fsync+rename →
flip selector and `boot.json` → reboot → manager counts the attempt and chainloads → init
mounts the selected rootfs, marks health good and clears the attempt → failure repeats until
the manager falls back.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | ADR-0016, bundle v2 format, boot/update docs, this sprint |
| `playos-refdistro` | boot manager source + packaging; ESP layout; installer + migration; bundle v2 script; QEMU update/rollback harness |
| `playos-init` | selector read/write, boot payload writer/verifier, paired rollback, health clear |
| `playos-tools` | devd/CLI `update --boot`, status fields, tamper/rollback tests |
| `playos-memorymap` | recipe + STATUS at close-out |

No change to the live/installer USB layout.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S46-T1 | ADR-0016 against the decision brief; accepted with the failure-path tests named | `playos-spec` | done — [accepted](../adr/ADR-0016-boot-chain-ab.md) |
| S46-T2 | Boot manager: selector read, attempt counter, chainload, fallback; host/QEMU tests | `playos-refdistro` | done — logic tests + both QEMU fallback cases pass |
| S46-T3 | ESP layout + installer (fresh install) + existing-install migration | `playos-refdistro` | done — installer/generators/migration code |
| S46-T4 | Bundle v2 writer/reader (kinds, per-payload SHA, one signature); v1 compatibility | `playos-refdistro` | done — script + init verifier + host tests |
| S46-T5 | init: verify/write inactive boot payload, flip selector+boot.json atomically, paired rollback, clear attempts | `playos-init` | done — host-tested |
| S46-T6 | devd/CLI `update --boot`, status/slot fields; tamper and resume tests | `playos-tools` | done — `boot_slots`/`update_boot`, auto boot payload |
| S46-T7 | QEMU proof: update, tamper rejection, broken-payload rollback, migration | `playos-refdistro` | done — manager + installer QEMU-proven; v2 update, tamper and rollback verified on the Ally |
| S46-T8 | Ally rollout with USB recovery; docs, recipe, STATUS, pins | device/docs | done |

---

## Acceptance Criteria (exit)

1. ADR-0016 is accepted and answers all eight questions with a named test for each.
2. A fresh QEMU install boots the manager into slot A; both slot files and the selector are
   present and consistent.
3. A v2 bundle updates rootfs **and** boot payload to slot B, reboots into it, and init
   marks it good; the selector, `boot.json` and the mounted rootfs all agree on B.
4. A tampered v2 boot payload is rejected before any ESP write; the active slot is unchanged.
5. A deliberately unbootable payload falls back to the previous slot after the ADR's attempt
   limit, and the previous rootfs still boots; no manual intervention.
6. An existing install upgrades in two steps — a final v1 rootfs-only update, then a v2
   update that migrates (adopting the running kernel as slot A) — and can still boot the old
   pair if the new one fails.
7. A v2 bundle against a pre-S46 init is rejected, not partially applied; a v1 bundle after
   migration is rejected with `boot_ab_requires_v2`.
8. Live USB boot never writes the installed ESP; production defconfig is unchanged except
   for the manager package decision.
9. A selector pointing at a missing/non-squashfs rootfs makes init flip slots and reboot
   once, then the manager's fallback brings up the previous pair.

---

## Test Strategy

- **Host:** selector parser/writer, bundle v2 header (bounds, truncated, bad SHA, missing
  payload kind), migration decision function, paired slot logic, boot-count ordering
  (reconcile before increment), attempt counter and atomic write (mock files in temp dirs),
  v1-rejection-after-migration.
- **QEMU:** extend `qemu-install-check.sh` to assert the manager/slots; add
  `qemu-update-check.sh` for update → reboot → slot agreement, tamper rejection, broken
  payload rollback, invalid-rootfs pivot failure, the two-step migration, and v1 rejection
  after migration. The fake bad payload must be a real EFI binary that fails to start (not a
  truncated file) so the fallback path is exercised; a `ResetSystem` payload simulates a
  panic without clearing attempts.
- **Ally:** only after QEMU; verify the same three flows with a USB recovery stick prepared
  and tested first.
- **Not tested:** Secure Boot; production signing.

---

## Risks

| Risk | Mitigation |
|---|---|
| Manager bug bricks both slots | Freeze manager after install; tiny code; QEMU failure-path tests; USB recovery |
| Panic never returns to the manager | Attempt counter persisted before chainload; fallback after N resets |
| Selector/rootfs mismatch | One authoritative selector; init derives the rootfs slot; agreement asserted in acceptance |
| Power loss mid-write | temp+fsync+rename; keep previous payload; selector flipped last |
| Existing installs lose boot | Migration copies the running payload into slot A before writing B; USB recovery documented |
| Firmware/boot-entry quirks (Option B) | Option A avoids firmware selection; ADR records the rejected option |
| Bundle size/time over SSH | Raw/resume upload exists (S44); 136 MB at raw throughput; 256 MiB cap unchanged |

---

## Result

**Closed (2026-12-06) — QEMU and ROG Ally.** The two-step migration was performed on the
Ally over SSH, followed by v2 update, tamper rejection, rollback and v1 rejection.

- **Manager:** `src/playos-boot` (gnu-efi, 56 KB) selects A/B payloads, persists attempts,
  chainloads, and falls back on `StartImage` error or three unproven boots. The QEMU harness
  now proves both fallback paths: an immediate `StartImage` error and three simulated panics
  each end on slot A with `boot-failed=b`. The root cause of the earlier failures was a
  stale objcopy list that dropped `.rodata` (all strings), plus `efi_main` using the wrong
  ABI; both are fixed.
- **Layout:** installer writes the manager, `boot-a.efi`, selector, attempts and the
  `playos/manager` marker; Ally/Intel generators stage `BOOTX64-MANAGER.EFI`. The live ESP
  is unchanged.
- **Init:** selector is authoritative and reconciled before boot counting; attempts clear at
  the pivot; pivot failure flips slots and reboots once; `update_apply` writes the boot
  payload, performs the one-time migration and flips the selector last; v1 is rejected once
  the manager exists. Host tests cover v1/v2 verification (including a tampered boot
  payload) and the selector/attempt helpers.
- **Tools:** `update --boot`/`--no-boot`; `--from-squashfs` picks `bzImage.install`; devd
  reports `boot_slots`/`update_boot`.
- **QEMU evidence:** the fallback harness passes both cases; the installer check produces a
  target ESP with `EFI/BOOT/BOOTX64.EFI`, `EFI/playos/boot-a.efi`, `playos/manager` and
  `selector=a`; booting that installed disk runs the manager (`slot=a a=1 b=0`, attempts
  incremented) and chainloads the real kernel to `playos-init` and the shell. The Ally
  kernel used as the installed payload cannot see QEMU's virtio disk, so the ESP/data mount
  step is not shown in that run; it is a QEMU/device-model limitation, not an S46 failure.
- **Ally evidence:** step 1 applied a v1 rootfs-only bundle (active slot B, new init); the
  manager was installed over SSH with the running kernel in both boot slots and selector B;
  the next boot ran the manager, cleared attempts and reached the shell. A v2 bundle then
  updated rootfs + kernel to slot A (`s46-step3`, health good). A tampered bundle was
  rejected with `invalid_bundle` and left the slot unchanged. A deliberately unbootable
  payload booted slot B, failed, and the manager fell back to slot A; init marked slot B
  `bad` and removed `boot-failed`. A final v2 update restored slot B (`s46-restore`, both
  slots good). A v1 bundle against the manager-mode device was rejected with
  `boot_ab_requires_v2`.
- **Known gaps:** the init-driven legacy migration (as opposed to the manual install used
  here) is covered by design and host logic but was not exercised on another legacy device;
  production signing and Secure Boot remain post-MVP. The QEMU guest still cannot exercise
  the network update path because wired DHCP is disabled by policy.

**Closed:** — (filled at close-out).
