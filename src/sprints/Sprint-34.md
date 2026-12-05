# Sprint 34 — Robust Flows and Empty/Error States

**Goal:** Remove dead ends and silent failures: every column has a useful empty state, Network surfaces its own status/error text, update failures say why, the installer explains what it will erase, and Recovery destructive actions use the same hold-to-confirm language as the installer.

**Primary outcome:** a user can tell the difference between "nothing here", "still working", "not supported on this device" and "it failed, and here is why" on every screen without reading logs.

**Status:** 🟡 Specified (2026-12-04) — implementation not started.

**Sequencing:** Builds on [Sprint 29](Sprint-29.md). Uses the toast helper from [Sprint 32](Sprint-32.md). Independent of [Sprint 31](Sprint-31.md)/[Sprint 33](Sprint-33.md); touches `playos-shell`, `playos-spec`, `playos-refdistro` pins.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read [Sprint 29](Sprint-29.md), `media_bar.c` (columns and hints), `screen_network.c`
(`net_*` and `g.message`), `screen_system.c`, `screen_installer.c`, `screen_recovery.c`, and
`playos-init/src/update.c` reason strings.

### State of the world (condensed — still authoritative)

- Games column already draws `"No games installed"`; Network/System have no empty-state copy.
- `screen_network.c` maintains a `message[96]` with scan/connect results and exports `net_message()`; the Media Bar Network column does **not** render it.
- Update failures arrive as `UpdateError` with a `reason` field; `main.c` currently drops it and toasts a generic "Update failed".
- Installer picker already reads model and size (`installer_label`) and progress shows step `i/N`, percent and a step name.
- Installer destructive step already uses **hold-A**; Recovery destructive items use a one-press confirm modal.
- Recovery lists logs with names only; no size/time, no scroll acceleration.
- The idle policy applies; transient messages must not force continuous redraw beyond their lifetime.

### Already landed (pre-sprint hotfix, 2026-12-05)

Wi-Fi connect attempts now fail instead of showing "connecting" forever: the
shell tracks an attempt, fails it on `disconnected`/`failed`/20 s timeout and
shows `failed`; `playos-net` persists the PSK only after association, drops
transient networks on failure/disconnect, and maps `SSID-TEMP-DISABLED` to
`failed`. S34 still owns the detailed status line and wording.

### Gotchas that will cost hours

- **Do not invent error strings from errno** where a typed reason exists; map `update_reason_str()` and `net_message()` values.
- **Network messages are transient:** show for ~4 s after an action, then fall back to the link line.
- **Zero networks is not an error**; no radio/helper failure is.
- **Installer input is ignored during progress**; only completion/error cards accept A/B.
- **Recovery must stay GL-free**; no blur/shaders in the hold ring.
- **Long text truncation:** all messages go into fixed buffers; ellipsise, never overflow.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 34 — Robust Flows and Empty/Error States for the PlayOS shell.

START HERE: read playos-spec/src/sprints/Sprint-34.md, then Sprint-29.md,
playos-shell/AGENTS.md, src/media_bar.c, src/screen_network.c,
src/screen_system.c, src/screen_installer.c, src/screen_recovery.c.

WORK ISOLATED: playos-shell only. Do not change the installer worker, update
engine, trusted IPC or the game ABI.

DELIVERABLE: explicit empty/working/unsupported/failed states on Games, Network
and System; humanised update-failure reasons; installer erase summary with
elapsed time and a hold ring; Recovery hold-to-confirm and log scrolling.

FIRST ACTIONS: git -C playos-shell status -sb; build with cmake -B build &&
cmake --build build. Commit per task.
```

---

## Decisions locked

1. **One empty-state helper** (`draw_empty_state(s, title, detail, hint)`) is used by every column/panel.
2. **Network gets a status line** above the hint showing `net_message()` for 4 s after an action, then the link state; `Scan failed`, `No wireless interface` and `No networks found` are distinct.
3. **Update failures carry the reason** from `UpdateError`; the toast and the System row show a humanised string (`signature`, `payload`, `slot`, `busy`, `unknown`).
4. **Installer confirm gains an erase summary**: target disk label, size, and the list of what is erased (installed system, not `/data`? — see design); progress gains elapsed time and the current step name.
5. **Recovery destructive actions use hold-A** with a visible progress ring; non-destructive items stay one-press.
6. **Recovery log list** shows size and mtime; long lists scroll with key repeat and a visible position.
7. **No new screen states**; everything stays inside existing columns/panels.

---

## Design

### Empty and error matrix

| Surface | Empty | Working | Unsupported | Failed |
|---|---|---|---|---|
| Games | "No games installed" + "Connect a USB with games or push one with the SDK" | — | — | manifest rejected count |
| Network | "No networks found" after a completed scan | "Scanning…" | "No wireless interface" | `net_message()` verbatim |
| System | "No update bundle found" / "No install payload on USB" | "Checking…", "Applying…" | — | humanised update/install reason |
| Recovery logs | "No logs on /data/log" | — | — | "Cannot read log" |

### Network status line

- Add `net_message_time` (elapsed) updated by actions; draw the line when `elapsed - message_time < 4`.
- Colour: dim for progress, accent for success, warm red for failure (address the failure flag from `net_message` prefix or a new `net_message_is_error()` getter).
- Keep the existing hint at `0.90h`; status line at `0.855h`.

### Update failure reasons

- Parse `reason` in the `UpdateError` branch into `s->update_error[64]`.
- Map: `invalid_bundle` → "Update file is invalid", `signature` → "Signature check failed", `payload` → "Payload is corrupt", `update_in_progress` → "An update is already running", else "Update failed".
- System's "Apply Update" row shows the reason while it is set; a new action clears it.

### Installer confirm and progress

- Confirm card: target label already has model+size; add a two-line summary — "This erases the internal disk and installs PlayOS." plus "Games and saves are not preserved." (verify against S10/S14.5 behaviour; if `/data` is preserved, say so explicitly instead).
- Progress: `Step i/N · <name> · <mm:ss> elapsed`; percent bar remains.
- Hold ring: reuse the installer's hold visual; while A is held, draw an accent arc/bar filling over 1.5 s.

### Recovery

- Add `recovery_hold_start` and `recovery_hold_item`; destructive confirm requires 1.5 s hold; a ring shows progress; release cancels.
- Log list entry: `name  ·  <size>  ·  <mtime>`; keep the existing 24-entry cap.
- Scroll: use `PLAYOS_BUTTON_DPAD_DOWN/UP` with the shell repeat helper (same cadence as Media Bar).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | empty-state helper, network status line, update reason mapping, installer confirm/progress polish, recovery hold/ring/log list |
| `playos-spec` | this sprint, shell spec §Status/§Installer/§Recovery notes |
| `playos-refdistro` | shell pin bump only |
| `playos-memorymap` | STATUS row and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S34-T1 | `draw_empty_state()` and Games/System empty and error rows | `playos-shell` | not started |
| S34-T2 | Network status line, error flag, no-radio/no-network distinction | `playos-shell` | not started |
| S34-T3 | Update-failure reason parsing and humanised display | `playos-shell` | not started |
| S34-T4 | Installer erase summary, elapsed time, hold ring | `playos-shell` | not started |
| S34-T5 | Recovery hold-to-confirm and log list metadata/scrolling | `playos-shell` | not started |
| S34-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Games, Network, System and Recovery each render a distinct empty state; no surface shows a blank column.
2. Network distinguishes scanning, no radio, no networks and failure; the status line clears after ~4 s and never overlaps the hint or status bar.
3. An `UpdateError` shows its humanised reason in the toast and on the Apply row; a new action clears it.
4. Installer confirm states exactly what is erased and whether `/data` survives; progress shows elapsed time and the step name.
5. Recovery hold-A cancels on release and only proceeds after 1.5 s; the ring is visible without GL effects.
6. Recovery log list shows size and mtime; holding down scrolls without dropping inputs.
7. Idle policy is unaffected by transient messages.
8. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host build:** compile/link; unit-test reason mapping and log-list formatting.
- **QEMU:** empty Games, Network no-radio, installer no-disk, Recovery empty log list.
- **On device (ROG Ally):** real Wi-Fi failure cases (wrong passphrase, AP out of range), installer confirm wording, recovery hold feel. Hardware-only claims stay parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| Message text overflows layout | Single-line ellipsis helper; fixed widths |
| Wrong erase wording | Confirm against S10/S14.5 behaviour before shipping; treat `/data` preservation explicitly |
| Hold ring adds GL work | Draw with rectangles/arcs already used; no shaders |
| Update reason drift | Map known reasons and fall back to raw reason text |

---

## Result

**Closed:** — (filled at close-out).
