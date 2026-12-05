# Sprint 38 — Screenshot Gallery

**Goal:** Make captured screenshots browsable on the console: a rail-less gallery in the Media Bar style, opened from System, with lazy thumbnails, full-screen viewing and confirmed deletion.

**Primary outcome:** a user can open System → Screenshots, page through captures newest-first, view one full-screen, and delete it — without a keyboard, file manager or network.

**Status:** 🟢 Implemented (2026-12-05) — host tests pass; on-device grid/viewer/delete and texture-memory checks parked (Ally offline).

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
- System is a Media Bar column with **8 rows today** (0–7, About is 7); the gallery entry becomes row 8 (nine rows).
- Rail-less panels exist (`SCREEN_SETTINGS`, S33 `SCREEN_ABOUT`), drawn over `media_bar_background_draw()` with the theme.
- Raylib can load PNGs into `Texture2D`; textures must be unloaded explicitly. The API is `IsTextureValid()`, not `IsTextureReady()`.
- `include/shell.h` does **not** include raylib, so `Texture2D` fields cannot live in `struct playos_shell`. Gallery state belongs in a screen-local struct like `screen_network.c`.
- The shell has a `BUILD_TESTS` target (library_view/theme/settings), so the scan/sort logic must be a pure module to be testable without raylib.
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
9. **Scan cap:** read up to 4096 names, keep the newest 512; if more existed, the page indicator appends "showing newest 512".
10. **State is screen-local**, not in `struct playos_shell`: a static `gallery_state` in `screen_gallery.c` holds entries, cursor, page and textures (same pattern as Network).
11. **Scan/sort is pure:** `src/gallery_scan.c/.h` parses, sorts and clamps names without raylib; `tests/test_gallery.c` covers it.
12. **Filename grammar is strict:** `playos-<epoch>.<msec>.png`, digits only; anything else is ignored.
13. **Cursor is global (0..count-1); the page is derived** (`cursor / 6`). d-pad moves the global cursor and the page follows; no empty trailing page.
14. **The viewer uses one full-size texture**, loaded on A / step and unloaded on close. Thumbnails stay six-slot.
15. **A dev route `gallery`** starts the shell there for screenshot verification.

---

## Design

### Screen and data

```c
/* screen_gallery.c — static, like screen_network.c */
#define GALLERY_PAGE 6
#define GALLERY_MAX  512

struct gallery_entry {
    char name[64];      /* basename */
    long epoch;
    long msec;
};

struct gallery_state {
    struct gallery_entry entries[GALLERY_MAX];
    int  count;
    int  cursor;        /* global 0..count-1 */
    int  confirm_delete;
    int  truncated;     /* more than GALLERY_MAX existed */
    int  viewing;
    Texture2D thumb[GALLERY_PAGE];
    bool      thumb_ok[GALLERY_PAGE];
    int       thumb_page;     /* which page the thumb slots hold */
    Texture2D full;
    bool      full_ok;
};
```

`src/gallery_scan.c/.h` (pure):

```c
int  gallery_parse_name(const char *name, long *epoch, long *msec);
int  gallery_scan(const char *dir, struct gallery_entry *out, int max,
                  int *truncated);      /* newest first */
int  gallery_clamp(int cursor, int count);
int  gallery_page_for(int cursor);
```

- `screen_gallery_enter()` scans (IO), clamps, loads page 0.
- `screen_gallery_update()` handles d-pad/page (derived), delete confirm, viewer transitions.
- `screen_gallery_draw()` draws the grid or viewer; empty state via `shell_draw_empty_state`.

### Input map

| Context | Input | Action |
|---|---|---|
| Grid | d-pad | move the global cursor (page follows); left/right by column, up/down by row |
| Grid | L1/R1 | previous/next page (sets the cursor to that page) |
| Grid | A | open viewer |
| Grid | Y | delete confirm |
| Grid | B | back to System |
| Confirm | A | delete; B cancels |
| Viewer | left/right | previous/next capture (loads its full-size texture) |
| Viewer | B | back to grid |

### Thumbnails

- Load with `LoadTexture()` from the PNG path; check `IsTextureValid()`; on failure mark `ok=false` and draw a placeholder.
- Unload all six before loading a new page (`thumb_page != current_page`); unload on screen exit.
- Cell size derived from output fractions: `cell_w = 0.26 * w`, `cell_h = cell_w * 9/16`.
- Focus ring uses `media_bar_accent_rgb(MEDIA_BAR_SYSTEM)`.
- Viewer: load one full-size `Texture2D` for the selected capture; unload the previous one on step/close. Draw preserving aspect (letterbox).

### Delete

- Confirm modal: `Delete this screenshot?  A: Delete   B: Cancel`.
- `unlink()`; on failure toast "Delete failed"; on success rescan, reload page, clamp `gallery_cursor`, toast "Screenshot deleted".

### File plan

| File | Work |
|---|---|
| `src/gallery_scan.c/.h` | strict name parse, scan/cap/sort, clamp/page helpers (no raylib) |
| `src/screen_gallery.c` | state, grid, thumbnails, viewer, delete confirm, empty state |
| `include/shell.h`, `src/main.c` | `SCREEN_GALLERY` enum + 3 switch sites + `gallery` debug route |
| `src/media_bar.c`, `src/screen_system.c` | ninth System row and activation |
| `tests/test_gallery.c`, `CMakeLists.txt` | parse/sort/cap/clamp tests |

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
| S38-T1 | `gallery_scan.c/.h` + `test_gallery` (parse, cap, sort, clamp, page) | `playos-shell` | done — scan module + test_gallery |
| S38-T2 | `SCREEN_GALLERY` enum/dispatch/debug, ninth System row, entry/back | `playos-shell` | done — enum/dispatch/debug + ninth System row |
| S38-T3 | Grid layout, derived paging, empty state, per-page textures + placeholder | `playos-shell` | done — grid/textures/empty state (device parked) |
| S38-T4 | Full-screen viewer with one full-size texture, step/unload | `playos-shell` | done — viewer with full-size texture (device parked) |
| S38-T5 | Delete confirm, rescan, clamp, toasts | `playos-shell` | done — delete confirm/rescan/clamp |
| S38-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. System shows a ninth row "Screenshots"; A opens the gallery, B returns to the System column.
2. With 0 files the empty state and capture hint render; with 1–6 files one page renders; with more, paging works and the indicator is correct.
3. Order is newest-first by `(epoch, msec)`, independent of directory order.
4. At most six thumbnail textures plus one viewer texture exist at any time; flipping 20 pages and stepping the viewer does not grow RSS or leak textures.
5. A broken/truncated PNG shows a placeholder and does not crash or abort navigation.
6. A opens the viewer; left/right steps through captures; B returns to the same focus.
7. Y asks for confirmation, deletes on A, cancels on B; the grid rescans and the global cursor stays in range (page derived).
8. Status bar visibility follows the resolved mode.
9. `tests/test_gallery` covers name parsing, newest-first order, the 512 cap and clamp/page math.
10. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host build:** `-DBUILD_TESTS=ON`; `tests/test_gallery` with fake names (strict grammar, ms ordering, cap, clamp/page).
- **QEMU:** capture 8 screenshots via SIGUSR1, open the gallery, page, view and delete one.
- **On device (ROG Ally):** texture memory over repeated paging, delete on `/data`, viewer sharpness. Hardware-only claims stay parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| Texture leak / memory growth | Six-slot thumb array + one viewer texture; unload on page change/step/exit; RSS check |
| Corrupt PNG crashes load | Check `IsTextureValid`; placeholder |
| Delete loses the wrong file | Confirm modal plus filename display; clamp after rescan |
| Large directories slow enter | Read up to 4096, keep newest 512; sort once on enter |
| Status bar overlap | Follow the resolved mode; keep the viewer chrome minimal |

---

## Result

**Closed:** 2026-12-05 on `playos-shell` (host-verified; device checks parked).

**Delivered**

- `src/gallery_scan.c/.h`: strict `playos-<epoch>.<msec>.png` parsing, scan up to 4096 names, newest-first `(epoch, msec)` sort, 512 cap with truncation flag, clamp/page helpers; `tests/test_gallery`.
- `src/screen_gallery.c`: rail-less panel with 3×2 pages, derived page from a global cursor, six-slot thumbnail cache (unloaded on page change/exit), placeholder for invalid PNGs, `Page n/m (newest 512)`, System-accent focus ring.
- Full-screen viewer with one full-size texture (loaded on A/step, unloaded on close), prev/next navigation.
- `Y` delete confirm (A delete, B cancel), rescan + clamp + toast.
- `SCREEN_GALLERY` enum + dispatch + `gallery` debug route; ninth System row "Screenshots" and activation.

**Evidence**

- `ctest`: 4/4 (`library_view`, `theme`, `settings`, `gallery`).
- Host build clean; target `playos-shell` builds.
- `tests/test_gallery`: name grammar, ms ordering, cap/truncation, clamp/page.

**Parked**

- On-device grid/viewer rendering, per-page texture memory over 20 page flips, delete on `/data`, and status-bar modes (the Ally is offline).
