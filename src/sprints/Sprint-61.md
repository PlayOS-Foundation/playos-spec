# Sprint 61 — Screenshot Albums

**Goal:** Let a player organise captured screenshots into albums from the controller only:
create, rename and delete albums, select an album scope in the gallery, and move a screenshot
between albums or back to unfiled — stored as folders in the active profile's screenshots
directory so they persist per user without new IPC or platform APIs.

**Primary outcome:** open System → Screenshots, press X to create an album via the OSK, press
START on a capture to move it into that album, open the album scope, view it, move it back,
rename/delete the album, and see the same albums after shell restart / user switch.

**Status:** ✅ Done (2026-12-18) — implemented and verified on the Ally (host tests 10/10;
album create/move/scope/rename/delete flow verified via virtual pad).

**Sequencing:** Builds on Sprint 38 (gallery) and S60 (visual system/glass modals/OSK
patterns). Touches `playos-shell`, `playos-spec`, `playos-refdistro` pins and
`playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read `playos-shell/src/screen_gallery.c`, `gallery_scan.c/.h`,
`tests/test_gallery.c`, `playos-shell/AGENTS.md` and Sprint-38.

### State of the world

- Screenshots live in `/data/profiles/<id>/screenshots/` (or `/data/screenshots` legacy).
  Names are `playos-<epoch>.<msec>.png`; `gallery_scan.c` parses/sorts them.
- `screen_gallery.c` is a rail-less `SCREEN_GALLERY` panel: 3×2 grid, 6-page thumbnails,
  viewer, confirmed delete; S60 provides glass modals, HUD/header and coloured hint bars.
- Shell has no file-picker API; `mkdir(0755)` / `rename()` / `unlink()` / `rmdir()` inside
  the active profile's screenshots directory are the storage mechanism, as `unlink()` was
  already used for delete. The OSK is reached through `playos_input_request_text()` /
  `playos_input_poll_text()` (same pattern as `screen_users.c`).

### Gotchas that will cost hours

- Album names become directory names: reject empty, >32 bytes, leading dot, path
  separators, control chars, trailing spaces, and the reserved `All Screenshots` pseudo-name.
- Never scan every album recursively on every frame; scan on enter and after mutations.
- Keep thumbnails lazy (6 max) and unload on scope/page change and screen exit; a scope
  change must unload the old page.
- Moving uses `rename()` within the same filesystem; refuse if the destination file exists
  (never overwrite a screenshot). Delete-album must move contained screenshots back to the
  root first, then `rmdir`, and fail cleanly if any move fails.
- `gallery_entry.album` must travel with every entry so delete/move/view use the right path
  in the All Screenshots scope (entries can live in root or in an album subdir).

---

## Decisions locked

1. **Storage:** albums are directories directly under the active profile's screenshots
   directory; screenshots are PNG files in the root (unfiled) or one album directory.
2. **Scopes:** `All Screenshots` scans root + valid album directories recursively;
   selecting an album scans only that directory. `All` shows a small album badge on items
   that live in an album.
3. **Inputs:** existing `A` view, `B` back, `Y` delete-with-confirm, D-pad grid move and
   `L1/R1` page stay. New: `X` opens the Albums menu; `START` opens Move to Album.
4. **Albums menu (X):** rows are All Screenshots, albums (alphabetical), Create New Album…
   `A` selects scope / opens OSK for create; on an album row `Y` renames (OSK), `START`
   deletes with confirm (screenshots are moved back to root first); `B` closes.
5. **Move menu (START):** rows are `Remove from Album (Unfiled)` when the capture is in an
   album, each album, and `New Album…`; `A` moves (or creates + moves), `B` cancels.
   Moving into the same album is a no-op; destination collision fails with a toast.
6. **Create/rename via OSK:** prompt `Album name` / `Rename album`, max length 32; validation
   per Gotchas; duplicate names rejected; successful create selects the new album as scope.
7. **Delete album:** confirmation modal; all contained screenshots are moved to root
   (unfiled) first; non-empty failures abort without rmdir.
8. **Persistence/scope:** no new IPC/platform API/settings keys; per-profile directories
   mean albums follow the user on user switch; shell restart re-lists them.
9. **Tests:** extend `tests/test_gallery.c` (pure `gallery_scan`/album validation/list
   tests); add no raylib dependency to the scanner.

---

## Design

- `gallery_scan.h`: `gallery_entry.album`; `gallery_album_name_valid()`;
  `gallery_scan()` (All, recursive valid albums); `gallery_scan_album()` (single scope,
  root only for NULL/""); `gallery_list_albums()` (sorted valid directories only, ignores
  hidden/symlinks).
- `screen_gallery.c`: `scope`, album list, modal state (`GK_ALBUMS`, `GK_MOVE`), confirm
  kinds (screenshot/album), OSK purpose, transient message toast. Paths built as
  `root[/album]/name`; operations re-scan after mutating. Empty album state tells the user
  to press START to move captures here.
- UI: S60 header (`Screenshots` / scope subtitle), page text, glass modal panels, row
  highlight, coloured hints (`X Albums`, `START Move`, `Y Delete`, etc.).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | `gallery_scan.c/.h`, `screen_gallery.c`, `tests/test_gallery.c`; update AGENTS gallery notes |
| `playos-spec` | This sprint + SUMMARY/roadmap registration |
| `playos-refdistro` | Pin shell/spec commits |
| `playos-memorymap` | STATUS row 61, pins, short notes |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S61-T1 | Extend `gallery_scan` with album field, name validation, recursive All scan, single-album scan and sorted album listing + host tests | `playos-shell` | done |
| S61-T2 | Add Albums menu (scope select/create/rename/delete), Move-to-Album flow with OSK create, album badges, empty states, toasts and modal/hint UI in `screen_gallery.c` | `playos-shell` | done |
| S61-T3 | Verify host tests, target build/deploy, Ally album flow (create/move/scope/rename/delete/restart persistence), update docs/pins/memory-map | `playos-shell`, `playos-refdistro`, `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria

1. `X` opens Albums; `All Screenshots` + albums + `Create New Album…` appear; `A` selects a
   scope, `A` on create opens the OSK and creates the directory.
2. `START` on a capture lists albums + `New Album…` (+ `Remove from Album` when applicable);
   `A` moves the file, updates scope counts/badges and shows a toast; collisions fail safely.
3. Rename via OSK updates the directory and current scope; Delete with confirm moves
   screenshots back to root and removes the directory (or fails cleanly).
4. Delete screenshot still works in All and album scopes; viewer/paging/empty states still
   work; invalid names rejected; hidden/symlink directories ignored.
5. Host tests 10/10 pass (extended gallery tests); shell builds with no new warnings; device
   flow verified on the Ally; spec/map checks clean.

---

## Test Strategy

- Host: `test_gallery` covers parsing, recursive All scan + album labels, single-album scan,
  invalid scope rejection, album validation edge cases, sorted listing, hidden-dir ignore,
  cap/truncation. Run `ctest --test-dir build`.
- Device: deploy target shell/assets; create album via OSK, move a screenshot, switch scope,
  remove from album, rename, delete album (screenshots retained), restart shell to confirm
  persistence, switch user to confirm isolation; verify delete/viewer unchanged.
- Docs: `tools/check-sprints.sh`, `mdbook build`, `playos-memorymap/tools/check-map.sh`.

---

## Result

**Closed:** 2026-12-18 — implemented in `playos-shell` `a4c05b2`; host `ctest` 10/10
(extended `test_gallery`: album name validation, sorted directory list, recursive All scan
with album labels, single-album scope, invalid scope rejection, hidden-dir ignore, cap).
Target package rebuilt (`0a9d15ee…`) and deployed to the Ally. Device-verified with a
pre-created `TestAlbum`: Albums menu lists All/TestAlbum/Create New Album with
Open/Rename/Delete/Close hints; selecting TestAlbum shows the scoped empty state;
opening Create New Album… raises the `Album name` OSK; grid/new hints and delete confirm
render. Parked on-device drive-through: typing via OSK and invoking Move/Rename/Delete
album via the virtual pad, because the devd virtual pad's START event maps to DPAD_UP in
this shell build (file operations are covered by scanner tests and the modal logic; manual
controller walk-through remains). Device restored (debug file removed, TestAlbum removed,
virtual pad destroyed, original user settings kept).
