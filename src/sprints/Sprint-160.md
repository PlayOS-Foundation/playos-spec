# Sprint 160 — Installer and Recovery UX Maturity

**Goal:** Finish the installer and recovery flows as trustworthy, usable, controller/touch/OSK-friendly experiences on every hardware path, including no-GL/no-DRM fallback: standalone installer rerun and failure cards, reinstall/wipefs flow, recovery actions, destructive-action holds, and accurate progress/error states.

**Primary outcome:** A text-mode (no-DRM) recovery/installer fallback renders usable guidance; the standalone installer supports rerun and mid-install failure recovery; the shell installer/recovery screens handle controller, touch and OSK input with clear destructive-action holds and progress; recovery offers explicit rollback/reflash/reboot/log actions; QEMU scripts plus recorded evidence cover the flows and errors.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Touches `playos-refdistro` (installer/recovery/scripts), `playos-shell` (installer/recovery screens), `playos-init`, `playos-spec`, `playos-memorymap`. Depends on S159 for payload semantics; no new platform ABI.

**Sequencing:** Phase 1 of Lane V (OS maturity); depends on S159 boot/install payload rules and shipped S14/S14.5 installer/recovery; S161 automates its input/layout checks. Can run in parallel with S161 planning but after S159 content decisions.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-shell playos-init playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-11.md`, `Sprint-14.md`, `Sprint-14.5.md`, `Sprint-34.md`, `Sprint-83.md`, `src/recovery-and-installer.md` (if present) and `src/architecture.md`; `playos-refdistro/src/playos-installer/{main.c,worker.c,disk.c,format.c,install_lib.c}`; `playos-refdistro/src/playos-recovery/`; `playos-refdistro/scripts/{qemu-install-check.sh,qemu-recovery-check.sh,gen-ally-usb-image.sh}`; `playos-shell/src/screen_{installer,recovery}.c`; `playos-memorymap/STATUS.md` §Parked checks.

### State of the world (condensed — still authoritative)

- **Installer exists in two forms:** the PlayOS-app shell screens (`SCREEN_INSTALLER` / `screen_installer.c`, `SCREEN_RECOVERY` / `screen_recovery.c`) and the standalone `playos-installer` (screen-less worker; `src/playos-installer/{main.c,worker.c,disk.c,format.c,install_lib.c}`); install flow has a progress UI and destructive confirmation copy (S14/S34).
- **Recovery is GL-free wl_shm** (`playos-recovery`) but still depends on a DRM device; F3/no-DRM machines have no console text UI yet (STATUS parked checks #8).
- **Parked checks:** mid-install worker failure card not exercised by killing `playos-install-worker` (S14.5 #5); standalone installer rerun not exercised (`PLAYOS_INSTALL_TARGET=… playos-installer`, #6); installer/recovery input matrix (touch, controller, OSK) and no-radio/destructive-hold human checks parked (S34).
- **No separate toolkit for installer/recovery:** both draw through the shell/recovery renderers; text UI for no-DRM must avoid EGL/GL (console/KMS text or wl_shm only where a DRM device exists).

### Gotchas that will cost hours

- **No-GL is mandatory on recovery:** a GL client cannot run on the software (pixman) compositor; the no-DRM text fallback must use pure framebuffer/console or non-GL rendering and must not allocate GPU paths.
- **Recovery must remain reachable when the installed systems are broken:** keep the recovery watch/trigger and boot-menu semantics from S11/S83; don't tie recovery UI to `/data` state that may be corrupt.
- **Destructive holds are UX safety:** require explicit hold/confirm for format/install (see S34 contract) and never auto-start a destructive action on controller/touch bounce; keep OSK confirmation usable with controller.
- **Shell text/strings must later flow through S166 i18n:** add new UI strings using stable keys/plain English defaults now; do not build a parallel string system.
- **Input injection needs uinput/devd:** on the Ally validation may be human; use QEMU/emulator and devd injection where available (S161 builds the harness) and record honest parked checks otherwise.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 160 — Installer and Recovery UX Maturity.

START HERE: read playos-spec/src/sprints/Sprint-160.md, then S14/S14.5/S34/S159 and the installer/recovery code + QEMU scripts.

WORK ISOLATED: implement in playos-refdistro, playos-shell and (only if needed) playos-init; close-out S160-T6 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: a no-DRM console fallback for recovery/installer, standalone installer rerun + failure-card flow, recovery actions and evidence, controller/touch/OSK-complete installer/recovery UI with destructive holds and accurate progress/errors, QEMU scripts/extended tests + docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C playos-shell status -sb, then read screen_installer.c/screen_recovery.c, playos-installer and qemu-install/recovery checks.
```

---

## Decisions locked

1. **No-DRM fallback is a first-class path:** when DRM/EGL is unavailable, recovery/installer render a bounded text console UI (keyboard + controller if input exists) with the same safety copy and actions as the graphical path.
2. **Installer semantics:** the standalone installer must be rerunnable against an existing target (mount release + `wipefs` correctness from S159), and the worker failure path must surface a retry/reboot card instead of a stalled bar.
3. **Recovery actions:** keep recovery minimal and safe — retry boot/rollback inactive slot, reboot, reflash/install from USB, and export/inspect logs; no data-wiping action without explicit hold confirmation.
4. **Input parity:** installer and recovery accept controller (A/B/dpad), touch targets and OSK text entry consistently; destructive confirmations use hold semantics.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Installer worker failure/rerun states; recovery no-DRM text UI; recovery action model; QEMU/lab tests; docs/scripts (gen-*-usb-image/qemu-*-install/recovery). |
| `playos-shell` | Installer/recovery screen UX: progress accuracy, error/failure card, destructive holds, controller/touch/OSK navigation, recovery actions, text-scale/reduce-motion compatibility. |
| `playos-init` | Only if recovery/install modes need new init-side actions/log hooks (minimal, no protocol break). |
| `playos-spec` | Recovery/installer UX contract updates + Sprint 160 Result. |
| `playos-memorymap` | STATUS parked checks updates (S14.5/F3/installer input) + Result pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S160-T1 | Implement no-DRM console text fallback for recovery/installer (detect no DRM/GL, text UI on console, safe actions/messages) with tests/QEMU check | `playos-refdistro` | not started |
| S160-T2 | Standalone installer rerun + worker failure card: retry/reboot states, mid-install kill behavior, idempotent reinstall/wipefs handoff | `playos-refdistro` | not started |
| S160-T3 | Recovery action set + state machine: rollback/retry boot, reflash/install-from-USB, log export; evidence in QEMU (`qemu-recovery-check.sh` extended) | `playos-refdistro, playos-shell` | not started |
| S160-T4 | Installer/recovery UI polish: progress accuracy, error mapping, destructive holds, controller/touch/OSK parity, text-scale/reduce-motion; shell screens + tests | `playos-shell` | not started |
| S160-T5 | Extend QEMU/automation scripts and docs; capture screenshots/evidence; record Ally manual checks as parked/verified honestly | `playos-refdistro, playos-spec` | not started |
| S160-T6 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. A no-DRM/no-GL machine (or QEMU without GPU) shows a usable console recovery/installer UI with correct safety copy and working actions; covered by a scripted QEMU check.
2. Standalone installer can be rerun on an existing target, and killing the install worker mid-install shows a retry/reboot error card (not a stalled progress bar); both covered by tests/evidence.
3. Recovery exposes explicit rollback/retry, reflash/install-from-USB and reboot actions with confirmation; `qemu-recovery-check.sh` passes.
4. Installer and recovery screens are fully navigable by controller, touch and OSK with hold-to-confirm destructive actions; progress/error states match actual installer/worker state; existing shell checks stay green.
5. Docs/spec/STATUS updated; human/device checks recorded or explicitly parked; no-graphics path does not require GL.

## Test Strategy

- **Host:** shell screen/state tests (installer/recovery models), installer script/unit tests, `bash -n` on scripts.
- **QEMU:** `qemu-install-check.sh`, `qemu-recovery-check.sh` extended with no-DRM and forced-failure/worker-kill cases; screenshots via shell capture where available.
- **On device (ROG Ally):** touch/controller/OSK walkthrough of install + recovery hold actions recorded when device available; otherwise parked.

## Risks

| Risk | Mitigation |
|---|---|
| No-DRM path duplicates UI logic | Keep a small shared action/state model; text renderer consumes the same actions and strings as the graphical screens |
| Failure injection flakiness | Use deterministic kill hooks/test seams (env/fault flags) and QEMU scripts |
| Recovery actions could wipe data | Require explicit hold confirmations and keep destructive actions opt-in; default to safe rollback/reboot |
| Input-dependent UI untested | Reuse devd/uinput injection from S161 where possible; record parked human checks honestly |

## Result

Not yet — filled at close-out.
