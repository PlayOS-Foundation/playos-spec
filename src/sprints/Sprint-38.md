# Sprint 38 — Screenshot Gallery

**Goal:** Make captured screenshots browsable on the console: a rail-less gallery in the Media Bar style, opened from System, with lazy thumbnails, full-screen viewing and confirmed deletion.

**Primary outcome:** a user can open System → Screenshots, page through captures newest-first, view one full-screen, and delete it — without a keyboard, file manager or network.

**Status:** 🟡 Specified (2026-12-04) — implementation not started.

**Sequencing:** Builds on [Sprint 29](Sprint-29.md) (Media Bar look), [Sprint 32](Sprint-32.md) (toast), [Sprint 33](Sprint-33.md) (System rows) and [Sprint 37](Sprint-37.md) (settings store, optional sort preference). Touches `playos-shell`, `playos-spec`, `playos-refdistro` pins.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read [Sprint 33](Sprint-33.md), `playos-shell/src/main.c` (screenshot capture/paths),
`media_bar.c` (panel layout), `screen_system.c` (System rows) and
`screen_installer.c` (rail-less panel pattern).

### State of the world (condensed — still authoritative)

- Screenshots are PNGs at `/data/screenshots/playos-<epoch>.<ms>.png`, written by the screencopy path (`ExportImage`).
- The screenshot reserved button is gated by `/data/config/screenshot` (default on).
- System is a Media Bar column; S33 adds an About row (8 items), so the gallery entry becomes row 9.
- Rail-less panels exist (`SCREEN_SETTINGS`, S33 `SCREEN_ABOUT`), drawn over `media_bar_background_draw()` with the theme.
- Raylib can load PNGs into `Texture2D`; textures must be unloaded explicitly.
- The shell is suspended while a game is foreground; the gallery is unreachable then.

### Gotchas that will cost hours

- **Never load every thumbnail at once.** One page only (6 max), unload on page change and on screen exit.
- **Do not allocate or read files per frame.** Directory scan on enter and after delete; textures on page change.
- **Filename order is the timestamp.** Parse the epoch from the name; do not rely on `readdir` order.
- **Deletion is destructive:** confirm with a modal, then `unlink`; refresh the page and clamp the cursor.
- **A broken PNG must not abort the shell.** Skip unreadable files and show a placeholder.
- **Memory monitor:** repeated page flips must not grow RSS; unload before loading the next page.
- **The gallery must not draw the status bar over the viewer** unless the mode allows it; follow the resolved status-bar mode.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 38 — Screenshot Gallery for the PlayOS shell.

START HERE: read playos-spec/src/sprints/Sprint-38.md, then Sprint-32/33/37,
playos-shell/AGENTS.md, src/main.c (screenshot path), src/media_bar.c and
src/screen_system.c.

WORK ISOLATED: playos-shell only. Do not change the capture path, IPC or libplayos.

DELIVERABLE: System → Screenshots opens a rail-less gallery with newest-first
pages of thumbnails, A full-screen view, d-pad navigation, Y delete with confirm,
B back, and an empty state. Textures load per page and unload on exit.

FIRST ACTIONS: git -C playos-shell status -sb; build with cmake -B build &&
cmake --build build. Commit per task.
```

---

## Decisions locked

1. **Entry point:** a new ninth System row, "Screenshots"; A opens `SCREEN_GALLERY`.
2. **Gallery is rail-less**, drawn over the Media Bar background and theme; `B` returns to the System column.
3. **Layout:** 3 × 2 grid per page (6 thumbnails), 16:9 cells, newest first; page indicator `Page n/m`.
4. **Thumbnails load per page** (max 6 textures) and are unloaded on page change and screen exit.
5. **A opens a full-screen viewer**; d-pad left/right moves to the previous/next capture; B returns to the grid.
6. **Y deletes** the focused capture after a confirm modal; deletion refreshes the scan and clamps the cursor.
7. **Empty state:** "No screenshots yet" + "Press the Command button to capture".
8. **No sharing, uploading or editing** — local viewing and deletion only.
9. **Scan cap:** read at most 512 filenames, keep the newest 512; if more exist, the page indicator appends "showing newest 512".

---

## Design

### Screen and data

```c
#define SHELL_GALLERY_PAGE 6
struct gallery_entry { char name[64]; long epoch; };
struct playos_shell {
    int gallery_count;
    struct gallery_entry gallery[512];  /* newest first */
    int gallery_page;                   /* 0-based */
    int gallery_cursor;                 /* 0..page count-1 within the page */
    int gallery_viewing;                /* 1 = full-screen viewer */
    Texture2D gallery_tex[SHELL_GALLERY_PAGE];
    bool      gallery_tex_ok[SHELL_GALLERY_PAGE];
};
```

- `screen_gallery_enter()` scans, sorts, clamps and loads page 0.
- `screen_gallery_update()` handles navigation, delete confirm, viewer transitions.
- `screen_gallery_draw()` draws the grid or the viewer, then the toast.

### Input map

| Context | Input | Action |
|---|---|---|
| Grid | d-pad | move focus; left/right across columns, up/down across rows |
| Grid | L1/R1 | previous/next page |
| Grid | A | open viewer |
| Grid | Y | delete confirm |
| Grid | B | back to System |
| Confirm | A | delete; B cancels |
| Viewer | left/right | previous/next capture |
| Viewer | B | back to grid |

### Thumbnails

- Load with `LoadTexture()` from the PNG path; if it fails, mark `ok=false` and draw a placeholder.
- Unload all before scanning a new page.
- Cell size derived from output fractions: `cell_w = 0.26 * w`, `cell_h = cell_w * 9/16`.
- Focus ring uses the System category accent.

### Delete

- Confirm modal: `Delete this screenshot?  A: Delete   B: Cancel`.
- `unlink()`; on failure toast "Delete failed"; on success rescan, reload page, clamp `gallery_cursor`, toast "Screenshot deleted".

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | `screen_gallery.c/.h`, screen enum/dispatch, System row, texture lifecycle, delete flow |
| `playos-spec` | this sprint, shell spec §Screenshots and §Screen Architecture |
| `playos-refdistro` | shell pin bump only |
| `playos-memorymap` | STATUS row and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S38-T1 | Screen enum/dispatch, System row, scan + sort + page model | `playos-shell` | not started |
| S38-T2 | Grid layout, focus, paging, empty state | `playos-shell` | not started |
| S38-T3 | Per-page texture load/unload with placeholder fallback | `playos-shell` | not started |
| S38-T4 | Full-screen viewer navigation | `playos-shell` | not started |
| S38-T5 | Delete confirm, refresh, clamp, toasts | `playos-shell` | not started |
| S38-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. System shows a ninth row "Screenshots"; A opens the gallery, B returns to the System column.
2. With 0 files the empty state and capture hint render; with 1–6 files one page renders; with more, paging works and the indicator is correct.
3. Order is newest-first by filename epoch, independent of directory order.
4. At most six textures exist at any time; flipping 20 pages does not grow RSS or leak textures (verified by logs/diagnostics).
5. A broken/truncated PNG shows a placeholder and does not crash or abort navigation.
6. A opens the viewer; left/right steps through captures; B returns to the same focus.
7. Y asks for confirmation, deletes on A, cancels on B; the grid refreshes and the cursor stays in range.
8. Status bar visibility follows the resolved mode; the gallery respects reduce motion (S32) if present.
9. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host build:** compile/link; unit-test scan/sort/clamp with a temp directory of fake names.
- **QEMU:** capture 8 screenshots via SIGUSR1, open the gallery, page, view and delete one.
- **On device (ROG Ally):** texture memory over repeated paging, delete on `/data`, viewer sharpness. Hardware-only claims stay parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| Texture leak / memory growth | Fixed six-slot array, unload on page change and exit; RSS check |
| Corrupt PNG crashes load | Check `IsTextureReady`; placeholder |
| Delete loses the wrong file | Confirm modal plus filename display; clamp after rescan |
| Large directories slow enter | 512-entry scan cap; sort once on enter |
| Status bar overlap | Follow the resolved mode; keep the viewer chrome minimal |

---

## Result

**Closed:** — (filled at close-out).
