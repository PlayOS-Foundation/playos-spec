# Sprint 23.4 — Shell Flow and End-to-End

**Goal:** The user-facing half of internet updates, and the proof that the whole loop is safe: from
the System column the user checks, downloads, applies and restarts, and a bad payload still rolls
back.

**Primary outcome:** on the Ally, with the device on the internet and a published release, Check →
Confirm → Apply Update → Restart to Apply ends with the new version running; a deliberately
corrupted bundle is refused with a readable reason; a deliberately broken boot payload rolls back
through the existing 3-strike mechanism.

**Status:** 🟡 Specified (2026-12-06) — implementation not started.

**Sequencing:** last of the four. Needs [23.3](Sprint-23.3.md) (check/download/staging) and the
existing `ApplyUpdate`/`Restart to Apply` rows. Touches `playos-shell` and docs; `playos-init` only
if a reason needs a better message.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-init playos-spec; do git -C "$d" status -sb; done
```

Then read: umbrella [Sprint 23](Sprint-23.md) §Contract (IPC, reasons, decision 10–11),
`playos-shell/src/screen_system.c` (the update rows and their confirm modals),
`playos-shell/src/main.c` (`showUpdateModal`/`update_*` state), and Sprint 46's result for how a
boot payload rollback was verified.

### State of the world (verified 2026-12-06)

- System column rows: `Check for Update`, `Apply Update`, `Restart to Apply` (indices 0–2), plus
  Sleep/Restart in the Power column. The update rows currently scan `/data/updates` only.
- `UpdateProgress`/`UpdateComplete`/`UpdateError` already reach the shell over the persistent
  listener connection; 23.3 fixes the progress field to `step`.
- The apply path (`ApplyUpdate` → write inactive slot → reboot) is unchanged and already verified
  on the Ally in S11/S46.

### Gotchas that will cost hours

- **Apply is refused while a game runs** — keep that check and surface it as a reason, not a silent
  no-op.
- **The shell's idle redraw policy** means a progress bar must mark itself busy or it will update at
  ~8 fps and look stuck.
- **Do not re-implement the download in the shell.** It only sends `StartDownload` and renders
  events; the helper and init own everything else.
- A failed check must clear the previously shown "available" state, or the modal will offer to
  apply a version that is no longer known.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 23.4 — Shell Flow and End-to-End.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-23.md (contract) and
Sprint-23.4.md (this), then playos-shell/src/screen_system.c and src/main.c (update state).

WORK ISOLATED: playos-shell and docs. init/IPC work belongs to 23.3 — if a reason is missing,
coordinate rather than adding a parallel path. The close-out task S23.4-T6 is coordinator-owned.

DELIVERABLE: Check → available(version,size) → download progress → staged → Apply → Restart, with
every reason rendered readably; the QEMU end-to-end and the Ally end-to-end pass; tamper and
rollback are demonstrated and recorded with log quotes.

FIRST ACTIONS: wire the runtime helpers, add the states to the System column, then run the QEMU
harness against a local server before touching the Ally.
```

---

## Design

### States (`screen_system.c` + the update modal)

```
idle ──Check──▶ checking ──▶ up_to_date | available(version,size) | staged | error
available ──Confirm──▶ downloading(percent) ──▶ staged
staged ──Apply──▶ applying ──▶ reboot required
any ──error──▶ error(reason) with Retry
```

The row labels stay the same three; the modal carries the state. A `staged` bundle makes Check
report `staged` instead of re-offering the same version.

### Reasons to copy

Rendered as short sentences, not codes: `no_network` → "Not connected to the internet";
`clock_invalid` → "Clock is not set"; `channel_mismatch` → "This update is for a different
channel"; `bundle_staged` → "An update is already downloaded"; `insufficient_space` → "Not enough
storage". Unknown codes fall back to the raw string so nothing is swallowed.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | update states and modal, reason text, busy marking during download/apply |
| `playos-init` | only if a reason needs a distinct value (coordinate) |
| `playos-spec` | This sub-sprint, umbrella result |
| `playos-memorymap` | STATUS rows, recipe for an end-to-end release update |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S23.4-T1 | Shell states for check/download/stage and their transitions | `shell` | not started |
| S23.4-T2 | Reason text, retry action, clearing stale "available" | `shell` | not started |
| S23.4-T3 | Busy marking so progress renders at full rate; apply guard while a game runs | `shell` | not started |
| S23.4-T4 | QEMU end-to-end against the local server, including tamper | `shell`, harness | 🟡 harness passes check/download + channel mismatch (20/20); checksum-tamper case and the shell-driven run remain |
| S23.4-T5 | Ally end-to-end against a real GitHub release + rollback proof | device | not started |
| S23.4-T6 | Close-out: umbrella result, STATUS, recipe, pins | docs | coordinator |

---

## Acceptance Criteria (exit)

1. Check on a connected device with a newer release shows the version and size; with no newer
   release it says up to date.
2. Confirm downloads with visible progress at full frame rate; the bar survives a game running.
3. On completion the row offers Apply; Apply while a game runs is refused with a readable message.
4. Restart to Apply reboots into the new slot and `build-info` reports the new version.
5. A tampered bundle shows `checksum_mismatch` and no Apply is offered.
6. A broken boot payload rolls back (3-strike) and the device returns to the previous version.
7. Every reason in the contract's list renders as a sentence; none is a bare code.
8. The offline USB staging path is unaffected.
9. The Ally run is recorded with log quotes and the before/after `build-info`.

---

## Test Strategy

- **QEMU:** the 23.3 harness extended to drive the UI through the dev harness (input injection) or,
  where that is impractical, the IPC directly — the acceptance is about the state machine, not the
  pixels.
- **Device:** the real thing. Check against GitHub, download over Wi-Fi, apply, reboot, verify
  `build-info`; then a second run with a deliberately corrupted bundle, and a third with a broken
  boot payload for rollback. USB recovery stays at hand for the third.

## Risks

| Risk | Mitigation |
|---|---|
| A bad release bricks both slots during testing | rollback is verified with the USB image ready and a known-good bundle on `/data` |
| The download looks stalled because of the idle redraw policy | busy marking in T3, checked with a screenshot |
| Reason text drifts from the contract | one table in 23.3, rendered here; acceptance 7 enumerates it |
