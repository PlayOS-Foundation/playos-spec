# Sprint 159 — Boot, Update and Rollback Integrity

**Goal:** Make the boot, update and rollback path complete and provable on both QEMU/OVMF and the ROG Ally: the A/B payload must always carry the matching kernel/boot artifacts (the internal installer currently boots the old kernel because the A/B payload is rootfs-only), boot time must meet a tracked budget, rollback and boot-manager fallback must be re-verified, and installer reinstall/power-cut edge cases must be tested.

**Primary outcome:** Installing PlayOS to an internal disk and applying an OTA update both write matching rootfs + boot/kernel payloads (verified by version/kernel match on the booted system); `qemu-pivot-check.sh`, `qemu-boot-manager-check.sh`, `qemu-update-e2e.sh` and recorded Ally runs prove 3-strike rollback, forced failure and boot-manager fallback; a boot-time measurement script reports installed and live-USB timings against explicit budgets; installer reinstall/`wipefs` and power-cut staging/apply are covered by tests or documented evidence; post-update Wi-Fi association reconnects without manual help.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Touches `playos-init`, `playos-refdistro`, `playos-spec`, `playos-memorymap`; no ABI/API change. Ally flash/live-USB evidence requires explicit operator authorization and is recorded or honestly parked.

**Sequencing:** First sprint of the proposed OS maturity track (Lane V Phase 1). Depends on shipped S11/S23 A/B updates, S46/ADR-0016 boot manager, S83/S84 stack and S14 installer; independent of the web/cloud lanes. S161 and S164 consume its evidence; S163 uses its update/rollback guarantees.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-11.md`, `Sprint-23.md`, `Sprint-46.md`, `Sprint-83.md`, `Sprint-84.md`, `src/sprints/roadmap.md`; `playos-spec/src/adr/ADR-0016-boot-chain-ab.md`; `playos-init/src/{update.c,update_client.c,update_policy.c,boot_slot.c,init.c}`; `playos-refdistro/scripts/{create-update-bundle.sh,qemu-pivot-check.sh,qemu-boot-manager-check.sh,qemu-update-e2e.sh,qemu-install-check.sh,boot-timeline.sh,gen-ally-usb-image.sh,flash-usb.sh}`; `playos-refdistro/src/playos-installer/{worker.c,install_lib.c,disk.c}`; `playos-memorymap/STATUS.md` §Parked checks / §Open follow-ups.

### State of the world (condensed — still authoritative)

- **A/B update engine exists:** `playos-init/src/update.c` parses `playosb-1` (rootfs payload) and `playosb-2` (`payloads` with `rootfs` and `boot` kinds, HMAC/dev signature, staging, boot slot switch, 3-strike rollback); ADR-0016 boot manager covers rootfs-only guard.
- **Known gap:** the internal installer path writes/updates the rootfs slot but the A/B payload is rootfs-only in the install flow — a fresh internal install can boot the old kernel (STATUS §Open follow-ups: "Internal install runs the old kernel: the A/B payload is rootfs only").
- **Evidence scripts exist:** `qemu-pivot-check.sh`, `qemu-boot-manager-check.sh`, `qemu-update-e2e.sh`, `qemu-install-check.sh`, `boot-timeline.sh`, `create-update-bundle.sh`, `sign-update-manifest.sh`, `write-update-manifest.sh` in `playos-refdistro/scripts/`; image targets via `playos-refdistro/Makefile`.
- **Parked checks:** live-USB flash and on-device 3-strike rollback on kernel 7.4 (S83/S84) are unperformed (explicit flash authorization required); live-path boot measured 5.63 s vs <5 s target (installed path 3.28 s); post-update Wi-Fi association needed one manual reconnect in one S84 observation; installer `wipefs`-on-reinstall symptom never re-tested after the mount-release change.
- **Ally state:** runs the local `dev-s134-r2`/dev image in this environment; flash is destructive and gated — QEMU evidence is the default proof and Ally runs are recorded as operator evidence.

### Gotchas that will cost hours

- **Never resolve partitions by label/name alone:** live and installed systems share GPT names (`ESP`, `playos-a`, `playos-data`); use sysfs + the live-medium marker (`EFI/playos/live-usb`) and never strip a trailing digit from `nvme0n1p1` (G-004/G-007).
- **A live boot must not mutate the installed slot's `boot.json` counters;** keep live vs installed detection in the installer/update paths.
- **Buildroot stale packages:** after changing local packages, run `<pkg>-rebuild` for the specific output and verify the binary inside `images/rootfs.squashfs` (G-006).
- **Do not run destructive flash/partition operations without explicit human authorization;** record QEMU results plus a parked/operator note instead of claiming hardware proof.
- **Payload parity is a contract:** `playosb-2` payload kinds/hashes are verified; any installer/update change must keep signature/HMAC checks, payload size bounds and rootfs-only guard vs boot-manager behavior consistent (ADR-0016).
- **Boot-time measurement must use real boot marks** (`/run/playos/log/init.log`, `/data/log/boot-marks.log`, `scripts/boot-timeline.sh`), not SSH-ready wall time; boot logs are append-only across restarts — find boot boundaries via the timeline tool.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 159 — Boot, Update and Rollback Integrity.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-159.md, then playos-spec/src/sprints/Sprint-11/23/46/83/84.md, ADR-0016 and playos-init update/boot-slot code + playos-refdistro update/installer scripts.

WORK ISOLATED: implement in playos-init and playos-refdistro; playos-spec docs/Result are part of close-out (coordinator-owned S159-T6 — do NOT do it). Commit per task.

DELIVERABLE: installer + update bundles always write matching rootfs and boot/kernel payloads (booted kernel/version matches), QEMU pivot/boot-manager/update/install checks pass and are extended, boot-time budgets are measured and tracked, installer reinstall/wipefs + power-cut staging tested/document, post-update network reconnect verified, and spec/recipes updated.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-init status -sb && git -C playos-refdistro status -sb, then read the files above. Build host tests + run startable QEMU checks (make help); never flash hardware without explicit authorization.
```

---

## Decisions locked

1. **A/B payload completeness is mandatory:** every install/update path that replaces the rootfs must also install/preserve the matching `boot` payload (kernel/initramfs/EFI) unless the running boot payload is provably identical by build id/hash; version/kernel match is asserted by booted-system checks.
2. **Budget rule:** define explicit boot budgets per path (installed path must stay ≤3.5 s; live-USB target <5 s or a documented reviewed budget if USB/dock-bound), and fail/warn in the measurement script when exceeded.
3. **Evidence honesty:** QEMU scripts prove logic; Ally hardware evidence is recorded when an authorized flash exists, otherwise explicitly parked in Result/STATUS — no fabricated hardware claims.
4. **No partition-layout/ADR changes** without a new ADR; keep live/installed safety rules intact.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Update/installer payload handling: always stage/write both rootfs and boot/kernel payloads (or verify identity), keep signature/HMAC/size/boot-slot checks; regression tests for old-kernel gap and boot-manager guard. |
| `playos-refdistro` | Installer (`src/playos-installer`) writes matching boot payload; update bundle scripts include all payloads; extend `qemu-pivot-check.sh`, `qemu-boot-manager-check.sh`, `qemu-update-e2e.sh`, `qemu-install-check.sh` and `boot-timeline.sh`; retest `wipefs`/reinstall + power-cut staging; post-update network reconnect fix/regression; Makefile/docs. |
| `playos-spec` | Update boot/update/installer contract notes (A/B payload completeness, boot-time budgets, installer reinstall semantics) and Sprint 159 Result. |
| `playos-memorymap` | STATUS parked checks/open follow-ups updates + Result pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S159-T1 | Audit and close the A/B payload gap: internal installer + update bundles always write/verify matching boot/kernel payloads; add host/unit tests and a booted-version/kernel-match check | `playos-init, playos-refdistro` | not started |
| S159-T2 | Re-verify and extend rollback/boot-manager/boot-time evidence scripts (`qemu-pivot-check`, `qemu-boot-manager-check`, `qemu-update-e2e`, `qemu-install-check`, `boot-timeline.sh`), including forced-failure, 3-strike and power-cut staging cases; add boot-time budget reporting | `playos-refdistro` | not started |
| S159-T3 | Retest and fix installer reinstall/`wipefs` path and post-update Wi-Fi/network reconnect; add regression coverage | `playos-refdistro, playos-init` | not started |
| S159-T4 | Ally evidence run (operator/authorized flash only): recorded kernel/version match, rollback and boot-time numbers, or explicit parked note | `playos-refdistro, playos-memorymap` | not started |
| S159-T5 | Docs/spec/recipes: update boot/update/installer contract and verification steps (Sprint 159 Result, `boot-timeline` usage) | `playos-spec` | not started |
| S159-T6 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. A fresh internal-disk install and an OTA update both produce a booted system whose kernel/version match the installed/updated payload (verified in QEMU; recorded for Ally if flashed).
2. `qemu-pivot-check.sh`, `qemu-boot-manager-check.sh`, `qemu-update-e2e.sh`, `qemu-install-check.sh` pass and cover rollback, 3-strike, forced failure and power-cut staging; boot-manager/rootfs-only guard is tested.
3. `boot-timeline.sh` reports installed and live-USB boot timings against explicit budgets; installed path remains ≤3.5 s and live-path regression is tracked (target <5 s or documented exception).
4. Installer reinstall/`wipefs` path and post-update network reconnect are tested or fixed and documented.
5. Ally evidence or explicit parked note recorded; no destructive flash without authorization; spec/recipes/STATUS/Result updated; existing host/QEMU checks stay green.

## Test Strategy

- **Host:** update payload parser/stager unit tests (`playos-init`), installer disk/format tests, script `bash -n` and shellcheck-style checks.
- **QEMU/OVMF:** `qemu-boot-check.sh`, `qemu-install-check.sh`, `qemu-pivot-check.sh`, `qemu-boot-manager-check.sh`, `qemu-update-e2e.sh`; boot-time from `boot-timeline.sh`.
- **On device (ROG Ally):** only with explicit flash authorization — recorded kernel/version match, rollback and boot time; otherwise parked in Result/STATUS. No hardware claim without evidence.

## Risks

| Risk | Mitigation |
|---|---|
| A payload/boot mismatch bricks a slot | Keep A/B inactive-slot write + 3-strike rollback + boot-manager guard; test rollback paths in QEMU before/after changes |
| Live/installed partition confusion | Use sysfs + live-medium marker; keep existing safety helpers and tests |
| Boot-time budget regressions from measurement variance | Measure multiple runs via boot-marks with documented methodology; track trend rather than a single sample |
| Flash operations on the Ally are destructive | Gate on explicit operator authorization; QEMU evidence first; record parked check otherwise |

## Result

Not yet — filled at close-out.
