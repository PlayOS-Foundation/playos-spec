# Sprint 23.4 — Shell Flow and End-to-End

**Goal:** The user-facing half of internet updates, and the proof that the whole loop is safe: from
the System column the user checks, downloads, applies and restarts, and a bad payload still rolls
back.

**Primary outcome:** on the Ally, with the device on the internet and a published release, Check →
Confirm → Apply Update → Restart to Apply ends with the new version running; a deliberately
corrupted bundle is refused with a readable reason; a deliberately broken boot payload rolls back
through the existing 3-strike mechanism.

**Status:** 🟢 Done (2026-12-15) — T1–T6 complete; QEMU shell E2E 26/26 and the Ally
apply, tamper and 3-strike rollback verified on hardware.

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

### Implementation decisions (2026-12-14)

These close the gaps between the design and the current shell code; they are binding for T1–T3.

1. **Check sends no URL.** The shell sends `CheckForUpdate` with no `url`; init resolves
   `/data/config/update-url`, else the channel default. The shell never hardcodes GitHub and
   never performs HTTP itself.
2. **One modal with explicit phases.** Add one update phase to `struct playos_shell`
   (`idle, checking, available, downloading, staged, applying, applied, error`) and one
   `last_action` (`check, download, apply`) for Retry. The three System rows keep their labels;
   the modal carries the state:
   - `checking` — "Checking for updates…", A/B do nothing, B hides.
   - `available` — "Version X — N MB", A: Download, B: Cancel.
   - `downloading` — step + percent bar, B hides the modal; the download continues (init exposes
     no cancel).
   - `staged` — "Update X is ready", A: Apply, B: Close.
   - `applying` — progress, A/B ignored.
   - `error` — sentence, A: Retry (repeats `last_action`), B: Close.
   The restart confirmation stays as it is today.
3. **Offline bundles remain first-class.** Check first scans `/data/updates` for an offline/USB
   bundle (existing behaviour), then starts the online check. If the online result is
   `no_network` and a local bundle exists, the modal offers the local bundle; otherwise it shows
   the reason. Apply always uses a local path.
4. **Event mapping.** `UpdateCheckResult`: `update_available` → `available(version,size)`;
   `up_to_date` → toast and clear the offer; `staged` → rescan and `staged`; `error` → `error`.
   `DownloadComplete` stores `path/version/size`, sets the bundle path and `staged`; it does not
   set the apply-complete flag. `UpdateProgress` parses `step` and `percent`; `download`/`verify`
   belong to a download, apply progress stays `applying`. `UpdateComplete` (apply) sets
   `applied`/reboot-required and refreshes the boot slot. `UpdateError` maps its reason through
   the same table.
5. **A failed check clears the offer.** Entering `checking` clears the previously shown
   `available` version/size and error but keeps a `staged` bundle. `up_to_date` and every error
   leave no stale Apply offer.
6. **Busy and duplicate requests.** Any phase other than `idle` marks the shell busy, so progress
   renders at full rate instead of the idle ~8 fps. The shell ignores a second Check/Download
   while `checking`, `downloading` or `applying`: init returns silently for a duplicate request
   (no `busy` event today), so the UI is the guard. `busy` stays in the reason table for
   completeness.
7. **Apply guard.** Apply calls `playos_trusted_apply_update_ex()`; `game_running` renders
   "Close the running game first" in the error modal. No parallel IPC path.
8. **One reason mapper.** A single shell function maps every contract reason to a sentence and
   falls back to the raw code. It covers `no_network`, `manifest_fetch_failed`,
   `manifest_signature_invalid`, `channel_mismatch`, `same_or_older_version`, `clock_invalid`,
   `tls_failed`, `download_failed`, `checksum_mismatch`, `insufficient_space`, `bundle_staged`,
   `busy`, `invalid_bundle`, `game_running` and `internal`.
9. **Testable reducer.** Put the transitions in a pure-C `src/update_flow.c` (no raylib) and unit
   test it on the host: available → download → staged, up-to-date clears the offer, an error
   clears the offer but preserves a staged bundle, `game_running` on apply, unknown reason
   fallback. `main.c` only marshals events and draws.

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
| S23.4-T1 | Shell states for check/download/stage and their transitions | `shell` | 🟢 done (reducer + modal; `test_update_flow`) |
| S23.4-T2 | Reason text, retry action, clearing stale "available" | `shell` | 🟢 done (mapper, retry by last action, stale clearing) |
| S23.4-T3 | Busy marking so progress renders at full rate; apply guard while a game runs | `shell` | 🟢 done (busy for every phase; `apply_update_ex` surfaces `game_running`) |
| S23.4-T4 | QEMU end-to-end against the local server, including tamper | `shell`, harness | 🟢 done (`--shell`, 26/26: check/download/staged/screenshot, channel_mismatch, checksum_mismatch) |
| S23.4-T5 | Ally end-to-end against a real GitHub release + rollback proof | device | 🟢 done (0.3.4 apply, checksum_mismatch tamper, 3-strike rollback without USB; logs recorded) |
| S23.4-T6 | Close-out: umbrella result, STATUS, recipe, pins | docs | 🟢 done (result, recipe 16, pins) |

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

- **Host:** `test_update_flow` exercises the pure reducer: event → phase/offer transitions,
  stale-offer clearing, staged-bundle preservation, `game_running` on apply, and the reason
  fallback. No raylib or IPC needed.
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

---

## Result (2026-12-14) — T1–T3

The shell flow is implemented in `playos-shell` at `b8ebc05`:

- `src/update_flow.c` is a pure reducer (no raylib/IPC) for
  idle → checking → available → downloading → staged → applying → applied, plus error. It
  clears a failed check's offer while preserving a staged bundle and keeps the version across
  download/apply failures so Retry works.
- Check sends `CheckForUpdate` with no URL (init resolves `/data/config/update-url` or the
  channel default). The scan of `/data/updates` runs first, and `no_network` with a local bundle
  offers that bundle.
- The System column gains one update modal: checking, available (version + size), downloading
  (step + percent bar), staged (A: Apply), applying, and error (A: Retry, B: Close). The three
  row labels are unchanged; their values now reflect the phase.
- Apply calls `playos_trusted_apply_update_ex()`; `game_running` renders as "Close the running
  game first" instead of a generic failure. After an apply, further Check/Apply is refused until
  the restart.
- Busy marking covers every non-idle phase, so the progress bar draws at full rate.
- `test_update_flow` covers the transitions, the stale-offer rules, the duplicate-request guard
  and the reason fallback; the shell suite is 6/6 green.
- **T4 shell-driven QEMU (`scripts/qemu-update-e2e.sh --shell`, 26/26):** the QEMU kernel now
  enables `INPUT_MISC`/`INPUT_UINPUT`; devd's virtual gamepad drives the real shell. The shell
  starts on the System column via the dev-only debug screen and buttons are held across the
  ~0.1 fps TCG frames. Asserted: check → `update_available`, download → `DownloadComplete` and
  the staged file, a screenshot whose OCR reads "UPDATE READY / VERSION 9.9.9 / A: APPLY
  B: CLOSE", a wrong-channel manifest → `channel_mismatch`, and a tampered bundle →
  `checksum_mismatch` with no staged file.

**Device finding (2026-12-14):** the first installed 0.3.2 image offered **0.3.2 itself**.
A clean install materializes `boot.json` with the manufactured `0.1.0` slot version, and the
check compared the manifest against that instead of the running rootfs. Fixed in `playos-init`
`30e5b68`: `active_version()` now reads `/etc/playos/build-info` (`PLAYOS_VERSION`) and falls
back to boot.json, and boot reconciles the active slot's recorded version. `dev-v0.3.3` carries
the fix.

**Second device finding (2026-12-14):** applying 0.3.3 on a 0.3.2 install failed with
`internal_error` and damaged the running slot. The CI-built rootfs contained no `/EFI`
directory, so after the pivot the ESP was never mounted; `update_apply_at_root` then read
boot.json into uninitialized memory, chose slot B (the running slot), overwrote it with the
0.3.3 rootfs and failed writing the boot payload. Fixed: `post-build.sh` creates `/EFI` in
every rootfs; `playos-init 91e9752` mounts the ESP on demand and refuses to apply when
boot.json is unreadable or the target device is the running root. The Ally was recovered to
the valid slot A and `dev-v0.3.4` carries both fixes.

**T5 on the Ally (2026-12-15):** the whole loop ran against `dev-latest` and the local test
server:

- **Apply (0.3.2 → 0.3.4):** init `ApplyUpdate complete: /data/updates/0.3.4.playosb`, shell
  `async: update applied`; after reboot `PLAYOS_VERSION=0.3.4`, active slot B (then slot A after
  the repair below), `/EFI` mounted, `boot.json` slot_b `0.3.4` / `good`. The device helper
  fetched the `dev-latest` 0.3.4 manifest directly after the test URL was removed.
- **Tamper:** a dev-signed 9.9.9 manifest with an all-zero `bundle_sha256` produced
  `update check: update_available` then `async: update error (checksum_mismatch)`; nothing was
  staged and no Apply was offered.
- **Rollback:** a dev-signed 9.9.9 bundle with the real 0.3.4 boot payload and a broken
  squashfs (`/init` exits 1) applied to the inactive slot; after three boot attempts the
  3-strike path fired. Pre-repair `boot.json` showed `slot_a {version 0.3.4, boot_count 3,
  health bad}`, `active_slot b`, `slot_b {0.3.4, boot_count 0, health good}`, selector `b`;
  the device returned to 0.3.4 without USB recovery. Slot A was then repaired with the good
  0.3.4 bundle: both slots `0.3.4` / `good`, active `a`.
- The `/data/config/update-url` override was removed and the test bundle deleted; the device is
  back on the default `dev-latest` channel.

**Third device finding (2026-12-19):** applying 0.3.11 after an earlier 0.3.10 update had been
applied but not rebooted failed with `internal_error`. The apply writes the *inactive* slot and
flips `boot.json`/`boot-slot` to it; without a reboot, `/` remains the old slot while
`active_slot` already names the new one, so the next apply picked the *running* root as its
target and the running-root guard refused. Fixed: the target slot is now chosen relative to
the partition actually mounted at `/` (matched by block-device identity, so by-label symlinks
work), falling back to `boot.json` only when the running slot cannot be identified. Host test
covers `update_choose_target_slot` for pending-reboot states.

**Verified:** acceptance criteria 1–9 are covered by the host tests, the QEMU shell-driven run
and the Ally run above; no open verification items remain.

**Fourth device finding (2026-12-22):** on the Ally, four `CheckForUpdate` attempts failed
with `helper error: no_network` (each ~5 s, a DNS/connect timeout) while the Wi-Fi link was
reconnecting, but the shell displayed "Could not reach the update server". `handle_fetch_error`
mapped every helper reason except `tls_failed` to `manifest_fetch_failed`, discarding
`no_network` even though Sprint 23.4 defines "Not connected to the internet" for it. Fixed in
`playos-init`: `playos_update_check_result_reason()` passes `no_network` and `tls_failed`
through, and a check retries transient `no_network`/`timeout`/`download_failed` helper errors
up to three attempts (1 s apart) before reporting the final mapped reason. Host test:
`test_update_policy`.
