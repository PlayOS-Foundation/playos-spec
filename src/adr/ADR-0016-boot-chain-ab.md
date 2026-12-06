# ADR-0016 — Boot-Chain A/B with a PlayOS Boot Manager

**Status:** Proposed (2026-12-06)
**Related:** [ADR-0005](ADR-0005-update-engine.md) (custom A/B update engine),
[ADR-0011](ADR-0011-recovery-ui.md) (recovery), [Sprint 11](../sprints/Sprint-11.md),
[Sprint 31](../sprints/Sprint-31.md), [Sprint 46](../sprints/Sprint-46.md),
[`architecture.md`](../architecture.md) (boot flow)

## Context

PlayOS boots an installed system by loading a single EFI-stub kernel with an embedded
initramfs as `EFI/BOOT/BOOTX64.EFI`. There is no bootloader and no boot manager. The kernel
command line is compiled in (`CONFIG_CMDLINE_BOOL=y`, no override):

- live image: `playos.live=1`
- installed image: `playos.installed=1`

The rootfs already has A/B slots (`playos-a`/`playos-b`), `boot.json` accounting and a
three-strike rollback driven by init. The **boot chain does not**: kernel, initramfs and the
EFI payload are updated only by reflashing, and a bad kernel leaves no SSH, no shell and no
automatic recovery — only physical USB.

Sprint 31 removed the USB loop for rootfs updates and left the boot chain explicitly out of
scope. Sprint 46 wants network updates for kernel/initramfs with the same A/B safety.

Constraints and facts that shape the decision:

| Fact | Value |
|---|---|
| Installed payload size | ~77 MB per slot (`bzImage.install`, initramfs embedded) |
| Installed ESP | 512 MiB |
| Live/installer ESP | 256 MiB, single payload — must not change |
| `boot.json` | ESP-relative `playos/boot.json`, init-owned, created on first installed boot |
| ESP mount | `/EFI`, read-write, by init |
| Boot counting | first init only; live-USB boots excluded |
| Installer | writes one `EFI/BOOT/BOOTX64.EFI` from `BOOTX64-INSTALL.EFI`; no boot slots |
| Existing installs | no manager, no `EFI/playos/boot-*.efi` |
| EFI tooling | `efibootmgr` present; `gnu-efi` package available; no EFI app source yet |
| Bundle | `PBS1` v1, one rootfs payload, dev HMAC; devd cap 256 MiB |

The decision must deliver: two bootable payload slots, a selector, automatic rollback when a
payload does not boot to a mounted rootfs, no possibility of a manager bug bricking both
slots, and a migration for existing installs. It must work on firmware that only follows the
removable fallback path `EFI/BOOT/BOOTX64.EFI`.

## Decision

Adopt a **minimal PlayOS boot manager** as `EFI/BOOT/BOOTX64.EFI` on installed systems, and
give the boot chain its own A/B selector and attempt accounting.

### 1. Layout (installed ESP, paths ESP-relative)

```
EFI/BOOT/BOOTX64.EFI      PlayOS boot manager (frozen in v1)
EFI/playos/boot-a.efi     installed-path kernel + initramfs, slot A
EFI/playos/boot-b.efi     installed-path kernel + initramfs, slot B
playos/boot.json          init accounting (existing; rootfs slots, health, boot_count)
playos/boot-slot          selector: one byte 'a' or 'b' + '\n'
playos/boot-attempts      decimal count for the selected slot + '\n'
playos/boot-failed        optional: 'a' or 'b' — a slot the manager declared failed
playos/manager            present when the manager is installed; its first line is the
                          manager format version ("1"). Written by the installer/migration,
                          never by an update.
```

`playos/manager` is how software distinguishes a boot-A/B install from a legacy one without
inspecting the 77 MB `BOOTX64.EFI`: manager mode = `playos/manager` **and**
`EFI/playos/boot-a.efi` exist.

State lives under `playos/` to match the existing `boot.json`; EFI images live under
`EFI/playos/` by UEFI convention. The manager locates its own ESP through the loaded-image
device handle; all paths are ESP-relative and case-insensitive on vfat.

### 2. Manager behaviour

The manager is a C99 EFI application built with `gnu-efi`, linked freestanding, with no
shell, no network, no JSON parser and no crypto. It runs in this order:

1. Read `playos/boot-slot`. If missing or invalid, choose a slot: A if
   `EFI/playos/boot-a.efi` exists, else B if it exists, else fail (step 6).
2. Read `playos/boot-attempts` (garbage/missing = 0). If `attempts >= 3`, declare the
   selected slot failed (step 4) and switch to the other slot before loading; do not attempt
   the failing slot a fourth time.
3. Otherwise write `attempts + 1` through a temp file + rename and flush it to the volume
   **before** chainloading; a torn direct write could read as garbage and silently reset
   the counter.
4. `LoadImage` + `StartImage` the selected payload with **no load options**. On
   `LoadImage`/`StartImage` error, declare the slot failed, reset attempts to 0, switch the
   selector and try the other slot once. If that also fails, print
   `PlayOS: no bootable slot — insert USB recovery` to ConOut and return the error.
5. Declaring a slot failed writes `playos/boot-failed` = slot letter and leaves
   `boot-slot` pointing at the other slot. It does not rewrite `boot.json`.
6. Return to firmware on error; configured firmware boot entries (if any) are not relied on.

A kernel that panics never returns from `StartImage`; the reset leaves the incremented
attempt count on disk, so the next boot reaches step 2 and eventually falls back. This is
the property firmware `BootNext` cannot provide.

If the attempts file cannot be written, the manager prints a warning and still loads the
selected slot: availability wins over fallback accounting, and the ESP is normally
writable.

### 3. Selector is authoritative for the rootfs too

`playos/boot-slot` decides both the EFI payload and the rootfs partition. The first-init
order changes to:

1. read the selector **in manager mode only** (installed boots where `playos/manager` and
   `EFI/playos/boot-a.efi` exist); legacy installs and live USB keep today's path. If the
   selector is missing in manager mode, write `a`;
2. **before any boot counting**, reconcile `boot.json.active_slot` to the selector (the
   selector wins). Doing this after `boot_slot_increment()` would count and roll back the
   slot the manager just failed over *from*;
3. run the existing `boot_slot_increment()`/rollback logic for the reconciled slot;
4. pivot: mount `playos-<slot>` as the rootfs.

Every write that changes the slot updates `boot.json` first and the selector last, so a
crash leaves the selector pointing at a slot whose rootfs is already valid. `boot.json`
rollback (three strikes) also rewrites the selector, resets `boot-attempts` and records the
failed slot in `boot-failed`. The manager writes only the selector, attempts and failed
marker; init owns `boot.json`.

**Pivot failure must hand back to the manager.** If the selector points at a slot whose
rootfs is missing or not squashfs, init cannot pivot. With a manager installed it marks that
slot `bad` in `boot.json`, sets `active_slot` to the other slot, writes `boot.json`, flips
the selector, resets `boot-attempts`, syncs and reboots once. If the other slot also fails,
it stays in the initramfs for USB recovery instead of rebooting forever. Without this, a bad
rootfs would sit in the initramfs and the manager would never see an unproven boot again.

**Two health thresholds.** The manager's `boot-attempts` are cleared as soon as the second
init is running from a mounted squashfs rootfs: that proves the boot payload and the rootfs
pair work, which is the boot chain's health. `boot.json` still marks the slot `good` only
after the shell is started (today's 60 s mark-good), because that is about the session, not
the boot chain. If `boot-failed` names the other slot, init marks it `bad` in `boot.json`
and removes the marker.

### 4. Bundle v2

```
[4B "PBS1"][u32 header_len][JSON header][payload 0][payload 1 …][u32 sig_len][hex HMAC]
```

```json
{
  "format": "playosb-2",
  "version": "dev-20261206-1015",
  "payloads": [
    {"kind": "rootfs", "size": 60796928, "sha256": "…"},
    {"kind": "boot",   "size": 80871424, "sha256": "…"}
  ],
  "sig_alg": "hmac-sha256-dev"
}
```

- Payloads are concatenated in header order. `kind` is `rootfs` or `boot`; the boot payload
  is the **installed-path** kernel (`playos.installed=1`), never the live kernel, and the
  build asserts that string is present in the payload before signing. v2 carries exactly
  one `rootfs` and one `boot` payload; a bundle missing either is rejected.
- The HMAC covers every byte before the trailing `sig_len`, exactly as v1.
- v2 deliberately **omits** the v1 top-level `payload_size` / `payload_sha256` keys. An old
  init requires them, so it rejects v2 instead of applying only the first payload. The new
  init accepts v1 (rootfs only) **only in legacy mode** — no `playos/manager` marker — and
  rejects it once the manager is installed (see §6).
- devd/CLI advertise `update_boot:2` and `boot_slots:true` (manager mode) in
  `doctor`/`status`; a new CLI refuses to send v2 to a device without the former, or v1 to a
  device with the latter, with a clear `unsupported format` reason.

### 5. Update order and point of no return

init verifies the whole bundle (bounds, every payload SHA, HMAC) before any write. It also
checks that the ESP has room for the temp payload (~77 MB) plus the existing slot before
starting, and removes stale `boot-*.efi.tmp` files. Then:

1. write the rootfs payload to the inactive `playos-<x>` partition (existing path);
2. write `EFI/playos/boot-<x>.efi.tmp`, flush, rename to `boot-<x>.efi`, flush the
   directory;
3. write `playos/boot.json` with `active_slot` = `<x>`, slot health `pending`, count 0;
4. reset `boot-attempts` to 0, **then** write `playos/boot-slot` = `<x>` (temp + rename +
   flush). Resetting attempts before the selector matters: if a stale count survived the
   flip, the manager could reject the new slot on its very first boot;
5. sync and reboot.

Steps 1–3 are reversible (the old selector still points at the old slot). Step 4 is the
point of no return: after it the next boot starts the new pair, and failure is handled by
the attempt counter. A failure at any step returns an error and leaves the selector
unchanged.

### 6. Installation and migration

**Fresh install.** The installer writes:

- the manager (`BOOTX64-MANAGER.EFI` from the install payload) to `EFI/BOOT/BOOTX64.EFI`,
  then `playos/manager` = `1` (marker written last);
- the installed-path payload to `EFI/playos/boot-a.efi`;
- no `boot-b.efi`; `boot-slot` = `a`; `boot-attempts` = `0`;
- `boot.json` is left to init's first-boot creation, as today.

The installer payload gains `BOOTX64-MANAGER.EFI`; the live/installer USB layout is
otherwise unchanged and still boots the live kernel directly.

**Existing installs (two-step upgrade).** A pre-S46 init cannot apply v2 — it requires
`format == "playosb-1"` — and it has no manager. The supported path is:

1. **Rootfs-only update (v1) to an S46-capable image.** This is the last v1 update the
   device accepts. After reboot, init is S46-capable; `EFI/BOOT/BOOTX64.EFI` is still the
   old kernel, there is no selector and no boot slot.
2. **First v2 update.** init, now running from the new rootfs, migrates before the normal
   write order:

   1. copy the running `EFI/BOOT/BOOTX64.EFI` (the old installed kernel) to
      `EFI/playos/boot-a.efi` (temp + rename + flush) — the known-good fallback;
   2. install the manager from `/usr/lib/playos/bootx64.efi` in the new rootfs and write
      `playos/manager` = `1`, only because the marker does not exist yet;
   3. write the new payload to `EFI/playos/boot-b.efi` and continue with the normal order
      (selector last).

**After migration, v1 is rejected.** Once `playos/manager` exists, init refuses a v1
bundle with `boot_ab_requires_v2`: a rootfs-only flip would select a rootfs whose paired
boot payload is stale. devd/CLI report `boot_slots:true` and the CLI refuses v1 in that
state. The same rule makes a reinstall idempotent: an existing manager is never overwritten
by an update.

### 7. Manager updates are not network updates

The manager is the one component that can brick both slots. v1 installs it on fresh
installs and during migration, then treats it as **frozen**: `playos-init` never overwrites
an existing manager, and no bundle kind carries one. A manager fix ships by USB or by a
future ADR that adds a safe self-update scheme (for example, a second manager slot selected
by the manager itself).

### 8. Signing and trust

The manager and payloads are dev-signed only. Secure Boot is not assumed and remains
post-MVP. The ESP is writable by root; the manager adds no new privilege boundary. It does
not verify payload signatures itself — integrity is enforced by init before the write, and
a corrupt payload fails `StartImage`/boot and falls back.

## Rationale

- **Only a manager can recover from a panic.** `StartImage` does not return when the payload
  crashes; the persisted attempt counter is the only signal available on the next boot.
- **Firmware-independent.** The Ally boots `EFI/BOOT/BOOTX64.EFI` with no boot manager today.
  A manager uses the one path every UEFI implementation follows, instead of relying on
  BootNext/BootOrder behaviour that varies and can be lost on power failure.
- **One selector, one pairing.** Making `boot-slot` authoritative avoids the classic
  mismatch where EFI slot B boots the rootfs of A.
- **Bounded new code.** The manager is a few hundred lines with no crypto, no JSON and no
  filesystem driver of its own; it reuses `gnu-efi` and the UEFI file/load protocols.
- **No live-media change.** The live USB keeps its single-payload EFI-stub layout, so the
  installer and recovery path remain what they are today.
- **The dangerous component is frozen.** Rotating 77 MB payloads is routine; replacing the
  selector is not, and v1 does not do it over the network.

## Consequences

- The installed ESP carries two ~77 MB payloads (~156 MB of 512 MiB) plus the manager.
  Bundle v2 is ~136 MB; the existing raw/resume upload and 256 MiB devd cap cover it.
- init must write the ESP in the update path, reconcile the selector with `boot.json`, and
  clear attempts on health. These are new failure points and need host tests.
- `boot.json` gains no new schema field; the selector is separate. Every reader must
  tolerate a missing selector (live boots, pre-migration installs).
- Existing installs get a one-time, **two-step** upgrade: a final v1 rootfs-only update, then
  the first v2 update performs the migration. That path is the riskiest part of the rollout
  and is tested in QEMU before the Ally. v1 is rejected once the selector exists.
- init's boot path changes: selector read and `boot.json` reconciliation happen before boot
  counting, rootfs rollback rewrites the selector, and a pivot failure with a manager
  installed flips slots and reboots once. These are new failure points for host tests.
- The boot chain and the session have separate health thresholds: attempts clear when the
  rootfs pivot succeeds; `boot.json` marks good when the shell starts. They must not be
  conflated, or quick reboots would falsely exhaust the attempt counter.
- The installer and both image generators change; the production image gains `gnu-efi` and
  the manager, and a post-build check should assert its presence.
- QEMU must prove four flows: fresh install, update, tamper rejection, and fallback after
  an unbootable payload (including a reset-without-clear payload to simulate a panic).
- If the manager itself is broken, both slots are unreachable; USB recovery is the only
  path. The manager is deliberately tiny, frozen, and tested with a synthetic failure
  payload before any device rollout.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Firmware boot entries + `BootNext` (efibootmgr) | Firmware-dependent; BootNext can be lost on power failure; a panic leaves no callback; the removable fallback path still boots whatever `BOOTX64.EFI` is |
| GRUB or systemd-boot | Adds a large, generic bootloader and its config/parsing surface for two fixed slots; both are far more code than the decision needs |
| kexec from init | Cannot select a kernel when init does not start, so it does not recover a bad boot chain |
| RAUC / SWUpdate | ADR-0005 already chose the custom bundle; the boot-chain slot model would be custom handler code anyway, with a larger binary in a static musl initramfs |
| Keep USB-only boot updates | Does not meet Sprint 46; every kernel change keeps the physical-USB loop |
| Manager self-update in v1 | The manager can brick both slots; v1 freezes it and defers a dual-manager scheme to a future ADR |
| Store selector only in `boot.json` | Forces JSON parsing in a freestanding EFI app; a one-byte file is atomic, trivial to audit and independently testable |

## Acceptance (tests the ADR requires)

1. Fresh QEMU install boots the manager into slot A; selector, payloads and `boot.json`
   agree.
2. A v2 update writes rootfs + boot payload to B, flips the selector last, reboots into B,
   and init marks B good.
3. A tampered boot payload is rejected before any ESP write.
4. A payload that returns an error from `StartImage` falls back immediately.
5. A payload that resets the machine (simulated panic) falls back after three attempts.
6. An existing single-payload install upgrades in two steps: a v1 rootfs-only update, then a
   v2 update that migrates (adopting the old kernel as slot A) and can still boot the old
   pair if the new one fails.
7. The manager is never overwritten by an update; a second update keeps it byte-identical.
8. A v2 bundle against an old init is rejected, not partially applied; a v1 bundle after
   migration is rejected with `boot_ab_requires_v2`.
9. A selector pointing at a missing/non-squashfs rootfs makes init record the failure, flip
   the selector and reboot once; the fallback pair then boots.
10. The build rejects a boot payload without `playos.installed=1`.
