# Sprint 46 — Network Kernel/EFI Updates (ADR-gated)

**Goal:** Extend the network update path beyond the rootfs so kernel, initramfs and the EFI boot chain can be delivered over SSH with A/B safety — the change S31 deliberately left on USB.

**Primary outcome:** a dev-signed bundle carrying a boot payload is written to the inactive boot slot by init, `boot.json` selects it, the device reboots into it, and a tampered or failed boot rolls back; QEMU proves the flow before the Ally.

**Status:** 🟡 Specified (2026-12-06) — **ADR required before implementation**; high risk.

**Sequencing:** Builds on [Sprint 11](Sprint-11.md) (A/B engine), [Sprint 31](Sprint-31.md) (network rootfs update), [Sprint 40](Sprint-40.md) (output lifecycle). Touches `playos-init` (boot selection + writer), `playos-refdistro` (ESP layout, bundle v2, boot manager), `playos-tools` (CLI/devd), `playos-spec`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read `playos-init/src/boot_slot.c`, `playos-init/src/update.c`, `playos-spec/src/architecture.md`
(boot flow), `playos-spec/src/package-format.md`, and S31's Result (rootfs-only boundary).

### State of the world (condensed — still authoritative)

- The kernel and initramfs are embedded in `EFI/BOOT/BOOTX64.EFI` (Linux EFI stub);
  the rootfs is a separate squashfs in `playos-a`/`playos-b`.
- `boot.json` records the **rootfs** active slot and per-slot version/health; it does
  not describe a kernel/EFI choice today.
- init's update engine verifies `PBS1` + payload SHA-256 + HMAC and writes **only the
  rootfs partition**; `write_efi` is a stub.
- The Ally's ESP is vfat; firmware boots `EFI/BOOT/BOOTX64.EFI` with no boot manager.
- A bad kernel means no SSH and no recovery UI — physical USB recovery is the fallback.
- S31 devd/CLI already handle rootfs bundles and `boot.json` verification.

### Gotchas that will cost hours

- **There is no A/B for the boot chain today.** Two EFI payloads plus a selector are the
  design question this sprint must answer in an ADR *before* writing code.
- **A bad boot payload bricks network access.** QEMU first, USB recovery documented,
  and never flip the boot slot before the payload is fully written and fsynced.
- **ESP writes are not atomic at the filesystem level.** Write to a temp name, fsync,
  rename, fsync the directory; keep the previous payload until the new one boots.
- **Firmware may cache/validate signatures.** Dev images are not Secure Boot signed;
  do not assume measured boot.
- **`boot.json` and the live boot payload must agree.** A mismatch after rollback is
  unrecoverable without USB.
- **Do not reuse the rootfs update path silently.** Bundle v2 must declare payload
  kind(s); old CLIs must reject what they do not understand.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 46 — Network Kernel/EFI Updates (ADR-gated).

START HERE: read playos-spec/src/sprints/Sprint-46.md, the boot/update docs, and
playos-init boot_slot.c/update.c. DO NOT write code before the ADR is accepted.

DELIVERABLE: an ADR for the boot A/B design; bundle v2 with a boot payload; init
selects/writes the inactive boot slot; devd/CLI deliver it; QEMU proves update,
tamper rejection and rollback; the Ally is only touched after QEMU and with a USB
recovery path ready.

FIRST ACTIONS: git status in all four repos; write the ADR; get it accepted; then
implement the bundle format and QEMU proof before any device work.
```

---

## Decisions locked

1. **ADR first.** The boot A/B design (two EFI payloads + a PlayOS boot manager, or an
   equivalent) is accepted before implementation; this sprint cannot silently pick one.
2. **Bundle v2 declares payloads** (`rootfs`, `boot`), each with its own SHA/signature;
   old clients reject unknown kinds.
3. **The boot payload is written to the inactive boot slot** (`EFI/playos/boot-a.efi` /
   `boot-b.efi` or the ADR's layout), fsynced, then `boot.json` records the boot slot.
4. **Rollback covers the boot chain:** a payload that fails to boot is marked bad and
   the previous boot slot is restored; rootfs and boot slots move together.
5. **QEMU is the first target.** The Ally is updated only after QEMU passes, with USB
   recovery documented and available.
6. **Dev-only until the ADR/release process says otherwise.** Production signing and
   Secure Boot remain post-MVP.

---

## Design (to be finalized by the ADR)

```
ESP
  EFI/BOOT/BOOTX64.EFI        <- small PlayOS boot manager (selects A/B)
  EFI/playos/boot-a.efi       <- kernel+initramfs payload A
  EFI/playos/boot-b.efi       <- kernel+initramfs payload B
  EFI/playos/boot.json        <- active boot slot + health + rootfs slot mapping
playos-a / playos-b           <- rootfs squashfs (unchanged)
```

Flow: verify bundle → write inactive boot payload → fsync/rename → update `boot.json`
→ reboot → boot manager selects the slot → init health-gates it → rollback on strikes.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | ADR, bundle v2 format, boot/update docs, this sprint |
| `playos-refdistro` | ESP layout + boot manager, bundle v2 script, image changes |
| `playos-init` | boot-slot selection, boot payload writer/verifier, rollback, health |
| `playos-tools` | devd/CLI `update --boot`, status fields, recipes |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S46-T1 | ADR: boot A/B design, recovery, threat model; accepted | `playos-spec` | not started |
| S46-T2 | Bundle v2 format + signing; writer/reader in the update engine | spec/refdistro/init | not started |
| S46-T3 | ESP layout + boot manager (or chosen selector); QEMU boot proof | `playos-refdistro` | not started |
| S46-T4 | init: write inactive boot payload, flip `boot.json`, rollback on strikes | `playos-init` | not started |
| S46-T5 | devd/CLI: `update --boot`, status; tamper/rollback tests | tools | not started |
| S46-T6 | QEMU acceptance (update/tamper/rollback), then Ally with USB recovery | device | not started |
| S46-T7 | Docs, recipes, close-out; production scope decision | docs | not started |

---

## Acceptance Criteria (exit)

1. ADR accepted and referenced by this sprint before code lands.
2. Bundle v2 carries rootfs and boot payloads; each is verified (SHA + HMAC) and old
   clients reject the new kind.
3. QEMU: a boot update flips the boot slot, boots the new kernel, and `/data` survives.
4. QEMU: a tampered boot payload is rejected and the active boot slot is untouched.
5. QEMU: a deliberately broken boot payload rolls back to the previous boot slot.
6. The Ally completes one boot update with a verified USB recovery path on hand.
7. `boot.json`, the boot manager and the rootfs slot agree after update and rollback.

---

## Test Strategy

- QEMU/OVMF: update, tamper, rollback, power-loss between write and flip.
- Host: bundle parser/writer, boot-slot selection, fsync/rename ordering.
- Ally: one update with USB recovery prepared; do not automate destructive retries.

---

## Risks

| Risk | Mitigation |
|---|---|
| Bricking the device | ADR + QEMU first + USB recovery + 3-strike rollback |
| Boot manager bug | Tiny, audited selector; keep the previous payload until success |
| Partial ESP write | Temp file, fsync, rename, fsync dir; verify before flipping |
| Rootfs/boot slot mismatch | Single `boot.json` transaction; rollback moves both |
| Secure Boot expectations | Explicitly out of scope; document dev-signed only |
| Scope creep into production | Dev-only until the release/signing process decides |

---

## Result

**Closed:** — (filled at close-out; may split after the ADR).
