# Sprint 164 — Storage and Data Lifecycle

**Goal:** Make storage and user data manageable and verified: validate microSD/removable storage on the Ally, add storage usage and cleanup flows, handle uninstall/save leftovers safely, support save export/backup/restore and cloud-save conflict choices, define factory-reset/profile-deletion scopes, and warn on low storage.

**Primary outcome:** S140 SD-card support is validated on hardware (or honestly parked with device evidence steps) and cover FAT32/exFAT/ext4, hot-insert/eject and error messages; the shell Storage & Saves screen shows per-category usage with low-storage warnings and safe cleanup actions; uninstall cleans or explicitly preserves saves/cache; saves can be exported/restored via removable storage and cloud conflicts offer local/cloud/keep-both; factory reset and profile deletion scopes are documented and tested.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Touches `playos-init`, `playos-shell`, `playos-platform-api`, `playos-marketplace` (worker uninstall), `playos-refdistro`, `playos-spec`, `playos-memorymap`. Additive platform API only if needed (ADR + `PLAYOS_API_VERSION_MINOR` rules); no destructive auto-deletes without explicit user action.

**Sequencing:** Phase 2 of Lane V; depends on S140 removable storage (implemented, Ally hardware check parked), S127/S134 cloud saves, S38 gallery, S119/S121 store client/worker, S164 UI strings flow through S166 i18n; S167 consumes cleanup/queue hooks. Can run in parallel with S163.
---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-shell playos-platform-api playos-marketplace playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-140.md`, `Sprint-127.md`, `Sprint-134.md`, `Sprint-38.md`, `Sprint-119.md`, `src/architecture.md` storage schema; `playos-init/src/{removable.c,mount.c,store_seed.c,profile.c}`; `playos-shell/src/screen_{storage,settings,gallery,game_detail}.c`; `playos-platform-api/include/playos/playos_storage.h`; `playos-marketplace/worker/src/main.c`; `playos-refdistro/scripts/make-sdcard-image.sh`; `playos-memorymap/STATUS.md` §Parked checks (#33 S140).

### State of the world (condensed — still authoritative)

- **Storage layout:** `/data/{games,saves,cache,config,log,screenshots,downloads,updates,system,profiles,resources}`; rootfs is read-only squashfs; `playos-data` is a separate ext4 partition; removable microSD mounts read-only at `/run/media/sdcard` (S140) with `playos_storage_get_removable_path`; S140 T1–T8 landed host/QEMU verified with the Ally hardware evidence parked (S140 kernel/MMC bind, `/sys/class/mmc_host`, FAT32/exFAT/ext4, insert/eject).
- **Shell Storage screen exists:** S140 added a Storage & Saves area (removable status/eject); no comprehensive per-category usage accounting, cleanup, save export/import or low-storage warnings yet.
- **Uninstall/saves semantics:** the store worker uninstalls installed trees, while saves/cache policy (preserve vs clean) is not surfaced or systematically tested; cloud saves (S127/S134) sync per profile with conflict handling but the shell conflict UX is minimal.
- **Profile/reset:** local profiles (S21) have per-user saves/cache/screenshots/settings and Guest wipe; factory reset scope exists in settings/init; profile deletion and backup/restore scopes need explicit UX and tests.

### Gotchas that will cost hours

- **Never delete user data implicitly:** uninstall/profile-deletion/factory-reset must state what is kept/removed and require explicit confirmation/hold; preserve saves unless the user opts to remove them.
- **Removable storage can be read-only or hot-unplugged:** S140 mount is read-only by default; writes (export/backup) need explicit, error-handled paths and mount checks; never trust SD paths for executable/game install without validation.
- **Paths are profile-scoped and sandboxed:** respect S21 env/Landlock profile roots and S140 path API; don't add shell-only hardcoded `/data/...` assumptions that bypass platform-api contracts (device store worker/shell use libplayos).
- **SD hardware validation is operator/device-gated:** QEMU/loopback proves logic; Ally GL9755 bind/card insert needs the S140 image flashed — record parked/honest evidence.
- **Cloud saves conflict handling must never lose data:** offer keep-both/local/cloud choices; never auto-overwrite without clear timestamps/profile context.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 164 — Storage and Data Lifecycle.

START HERE: read playos-spec/src/sprints/Sprint-164.md, S140, S127/S134, S38, S119 and the init/removable, shell storage, platform-api storage and worker code.

WORK ISOLATED: implement in playos-init, playos-shell, playos-platform-api (additive only), playos-marketplace worker, playos-refdistro; close-out S164-T6 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: SD hardware-validation evidence or parked note + filesystem/edge tests, Storage & Saves usage/cleanup/low-storage UX, uninstall leftover policy/cleanup, save export/backup/restore + cloud conflict UX, factory-reset/profile-deletion scopes and tests, docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-init status -sb && git -C playos-platform-api status -sb, then read S140/removable.c/platform storage header and shell storage screen.
```
---

## Decisions locked

1. **Read-only removable default stays:** S140 read-only mount at `/run/media/sdcard` is preserved; write operations (export/backup) use explicit checked write paths (copy into `/data` or user-confirmed SD write where supported) and never execute from removable media without verification.
2. **Uninstall keeps saves by default:** uninstalling a game removes its install tree/cache as today but preserves saves unless the user explicitly chooses to delete them; cleanup UI offers clear per-category deletion with hold confirmation.
3. **Storage accounting is shared:** add a small platform/init-backed usage summary (per category, plus removable) and render it in Storage & Saves; avoid duplicating filesystem logic in shell.
4. **Save export/restore format:** reuse the existing save directory + manifest/metadata; export as a portable archive (documented layout/version) with integrity check on import; profile-scoped.
5. **Factory reset/profile deletion scopes documented:** explicit table of what each action removes/keeps; Guest wipe remains limited; tests assert no cross-profile leakage.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Storage usage accounting helper/IPC if needed; removable hardening/error states; reset/profile-deletion scope enforcement + tests. |
| `playos-shell` | Storage & Saves UI: usage breakdown, low-storage warnings, cleanup actions with hold confirm, uninstall/save-scope prompts, save export/restore + cloud conflict UX; tests/strings for S166. |
| `playos-platform-api` | Additive storage/save APIs only if needed (header + stub/device backend + tests + ADR/SONAME check). |
| `playos-marketplace` | Worker uninstall leftover policy/cleanup hooks + tests; store client event for cleanup UI. |
| `playos-refdistro` | SD/loopback test scripts, mkfs/mount fixtures, QEMU checks, docs. |
| `playos-spec` | Storage/data lifecycle contract updates, Sprint 164 Result. |
| `playos-memorymap` | STATUS S140 parked/evidence + Result pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S164-T1 | SD/removable storage validation + edge cases (FAT32/exFAT/ext4, read-only, insert/eject, mount failure); QEMU/loopback script + Ally evidence or parked note | `playos-refdistro, playos-init` | not started |
| S164-T2 | Storage usage accounting + Storage & Saves UI: per-category breakdown, removable status, low-storage thresholds/warnings, refresh; tests | `playos-init, playos-shell` | not started |
| S164-T3 | Cleanup actions + uninstall leftover policy: clear cache/screenshots/downloads/update staging, uninstall save prompt/keep-default, worker/init support, hold confirmations | `playos-shell, playos-marketplace, playos-init` | not started |
| S164-T4 | Save lifecycle: export/backup/restore to removable/USB, portable save archive with integrity check, cloud-save conflict UX (keep local/cloud/both) and status | `playos-shell, playos-platform-api, playos-init` | not started |
| S164-T5 | Factory reset/profile deletion scopes: document/implement/verify per-category removal; no cross-profile leakage; tests | `playos-init, playos-shell` | not started |
| S164-T6 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. Storage & Saves shows accurate per-category usage + removable status and warns at documented low-storage thresholds; refresh updates after install/uninstall/cleanup.
2. Cleanup/uninstall flows follow the keep-saves-by-default contract with explicit hold confirmations; worker/init tests prove removed/kept files.
3. Save export to removable/USB and restore with integrity verification work (host/QEMU tests); cloud-save conflict UX offers local/cloud/keep-both without data loss.
4. Factory-reset and profile-deletion scopes are documented and tested (no cross-profile leakage); SD hardware evidence recorded or explicitly parked with the S140 procedure.
5. No destructive action possible without explicit confirmation; existing storage/removable/cloud-save tests remain green; docs/spec/STATUS/Result updated.

## Test Strategy

- **Host:** init/worker/shell tests for usage accounting, cleanup, save archive/restore, reset/profile scopes, removable error states.
- **QEMU/loopback:** SD/loopback filesystems, insert/eject/mount failure scripts; storage screen flows.
- **On device (ROG Ally):** S140 SD hardware checks (GL9755 bind/mmc_host/card insert) with authorized image; human UI check; parked if no image/hardware.

## Risks
| Risk | Mitigation |
|---|---|
| Accidental user-data loss | Keep-saves default, explicit confirmations, no automatic deletes; tests for preserve/delete paths |
| Removable write reliability | Explicit checked write path, error handling, read-only default preserved; never execute from SD without verification |
| Platform API ABI drift | Additive only; follow `PLAYOS_API_VERSION_MINOR`/ADR rules and symbol tests |
| Cloud-save conflict regressions | Keep conflict tests + explicit keep-both path; no silent overwrite |

## Result

Not yet — filled at close-out.
