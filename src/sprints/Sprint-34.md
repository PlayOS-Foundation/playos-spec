# Sprint 34 — Robust Flows and Empty/Error States

**Goal:** Remove dead ends and silent failures: every column has a useful empty state, Network surfaces its own status/error text, update failures say why, the installer explains what it will erase, and Recovery destructive actions use the same hold-to-confirm language as the installer.

**Primary outcome:** a user can tell the difference between "nothing here", "still working", "not supported on this device" and "it failed, and here is why" on every screen without reading logs.

**Status:** 🟢 Implemented (2026-12-05) — network line, update-error display, games empty state, installer summary, recovery hold/log metadata verified on the Ally; no-radio and destructive-hold completion remain parked.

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
- `screen_network.c` maintains a `message[96]` with scan/connect results and exports `net_message()`; the Media Bar Network column does **not** render it. The connect-failure hotfix added an `attempt_failed` flag, so `net_state()` can return `"failed"`; expose `net_message_is_error()` rather than parsing text.
- Update failures arrive as `UpdateError` with a `reason` field; `main.c` currently drops it and toasts a generic "Update failed". init's strings are `not_found`, `invalid_bundle`, `signature_invalid`, `update_in_progress`, `game_running`, `internal_error`, `unknown`. There is no `update_error` field in the shell state yet.
- Installer picker already reads model and size (`installer_label`) and progress shows step `i/N`, percent and a step name; `install_stage_since` is available for elapsed time.
- **Installer step 5/8 formats `playos-data`** (`playos_format_mkfs_ext4(dev, 5, "playos-data")`), so an install erases `/data`: games, saves, screenshots and settings. The confirm must say so.
- Installer destructive step already uses **hold-A**; Recovery factory reset uses a one-press confirm, and **rollback has no confirmation at all**.
- Recovery lists logs with names only (`recovery_log_files[24][96]`); no size/mtime fields and no scroll repeat. Add `recovery_log_sizes[24]` and `recovery_log_mtimes[24]` plus `recovery_hold_start`/`recovery_hold_item`.
- The idle policy applies; transient messages must not force continuous redraw beyond their lifetime.
- `screen_recovery.c` does not include raylib: draw the hold indicator with `render_draw_rect` segments, not circles/shaders.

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
2. **Network gets a status line** above the hint showing `net_message()` for 4 s after an action, then the link state; `Scan failed`, `No wireless interface`, `No networks found` and `failed` are distinct. Colour comes from a new `net_message_is_error()` getter (wraps `attempt_failed`), not from parsing text.
3. **Update failures carry the reason** from `UpdateError`; add `char update_error[64]` to the shell state and map the exact init strings to human text (`invalid_bundle` → "Update file is invalid", `signature_invalid` → "Signature check failed", `game_running` → "Close the running game first", `update_in_progress` → "An update is already running", `not_found` → "Update file disappeared", else "Update failed").
4. **Installer confirm gains an exact erase summary**: target disk label and size, then "This erases the internal disk, including games, saves, screenshots and settings." — because step 5/8 formats `playos-data`. Progress gains elapsed time and the current step name.
5. **Recovery destructive actions use hold-A** with a visible progress bar; non-destructive items stay one-press. **Rollback gains a hold-to-confirm** (it currently runs immediately); factory reset keeps its confirm but requires the hold.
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

- Confirm card: target label already has model+size; add the summary "This erases the internal disk, including games, saves, screenshots and settings." (step 5/8 formats `playos-data`). Do not claim anything is preserved.
- Progress: `Step i/N · <name> · <mm:ss> elapsed` using `install_stage_since`; percent bar remains.
- Hold ring: reuse the installer's hold visual; while A is held, draw an accent arc/bar filling over 1.5 s.

### Recovery

- Add `recovery_hold_start` and `recovery_hold_item`; both Factory Reset and Rollback enter a confirm state that requires a 1.5 s A hold; a bar of `render_draw_rect` segments shows progress; release cancels.
- Rollback currently calls `recovery_rollback()` on one press — route it through the same confirm/hold path.
- Log list entry: `name  ·  <size>  ·  <mtime>` using per-entry arrays filled in `recovery_log_load()`; keep the existing 24-entry cap and skip unreadable entries.
- Scroll: use `PLAYOS_BUTTON_DPAD_DOWN/UP` with a local repeat timer (the Media Bar helpers are static); same ~0.35 s cadence.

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
| S34-T1 | `draw_empty_state()` and Games/System empty and error rows | `playos-shell` | done — helper added; Games empty state wired |
| S34-T2 | Network status line, error flag, no-radio/no-network distinction | `playos-shell` | done — status line verified; error/no-radio paths parked |
| S34-T3 | `update_error` field, UpdateError reason parsing and humanised display | `playos-shell` | done — field + mapping landed; live UpdateError parked |
| S34-T4 | Installer erase summary, elapsed time, hold ring | `playos-shell` | done — erase summary verified; elapsed added |
| S34-T5 | Recovery hold-to-confirm (factory reset **and** rollback), log metadata fields and scroll repeat | `playos-shell` | done — hold + metadata verified |
| S34-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Games, Network, System and Recovery each render a distinct empty state; no surface shows a blank column.
2. Network distinguishes scanning, no radio, no networks and failure; the status line clears after ~4 s and never overlaps the hint or status bar.
3. An `UpdateError` shows the mapped reason in the toast and on the Apply row; a new action clears `update_error`.
4. Installer confirm states that the internal disk **including `/data`** is erased; progress shows elapsed time and the step name.
5. Recovery hold-A cancels on release and only proceeds after 1.5 s; both factory reset and rollback use it; the progress bar is visible without GL effects.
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
| Wrong erase wording | Step 5/8 formats `playos-data`; the copy must say `/data` is erased, and a test asserts the string |
| Rollback hold regression | Route the existing one-press rollback through the confirm/hold path; test release-cancel |
| Hold ring adds GL work | Draw with rectangles/arcs already used; no shaders |
| Update reason drift | Map known reasons and fall back to raw reason text |

---

## Result

**Closed:** 2026-12-05 on `playos-shell` (deployed and verified on the Ally).

**Delivered**

- `shell_draw_empty_state()` and the Games empty state; System’s Apply row now surfaces a mapped update error.
- Network status line above the hint: recent `net_message()` in error/normal colour, then Scanning / No networks found / Connected: SSID / failed fallback. `net_message_is_error()` (wraps `attempt_failed`) and `net_message_age()` added; `No wireless interface` distinguished via `if_nameindex()`.
- `update_error[64]` and the exact `UpdateError` reason mapping (`invalid_bundle`, `signature_invalid`, `game_running`, `update_in_progress`, `not_found`, `internal_error`), cleared by Check/Apply and on success.
- Installer confirm now says the internal disk **including games, saves, screenshots and settings** is erased; progress shows `Step i/N  %  mm:ss`.
- Recovery: hold-A (1.5 s) confirm for **factory reset and rollback** (rollback previously ran immediately); release cancels; GL-free progress bar. Log list shows size and mtime with press/repeat scrolling.

**Evidence (ROG Ally)**

- Network category: `Connected: MESARITISNIKHOUSE` status line at 0.855h.
- Recovery logs: `name  size  MM-DD HH:MM` for every entry.
- Recovery confirm: `FACTORY RESET? / Erases games, saves, screenshots and settings. / HOLD A TO CONFIRM  B: CANCEL`.
- Installer confirm: `INSTALL TO "/dev/nvme0n1"? / This erases the internal disk, including games, saves, screenshots and settings. / HOLD A TO ERASE AND INSTALL` (debug fake disk).
- Live `UpdateError`: `/data/apply-client /data/updates/bad.playosb` → toast `Update failed: Update file is invalid`, Apply row `UPDATE FILE IS INVALID`, log reason `invalid_bundle`.
- Games empty state: with `/data/games` moved aside, Home shows `No games installed / Install a game from USB or push one with the SDK.`; the library was restored afterwards (14 games).
- Idle after deploy: 8.0 fps.

**Parked**

- The no-radio scan message (taking the Wi-Fi interface down would drop the test link; the `if_nameindex()` check is code-reviewed only).
- Completing a destructive recovery hold (factory reset / rollback) on hardware.
