# Sprint 35 — Games Library Organization (Groups and Search)

**Goal:** Make a growing library navigable on a controller: Favorites, Recently Played and All Games groups in the Games column, plus an OSK-driven search filter that narrows the column without leaving the Media Bar.

**Primary outcome:** with more than a handful of games, a user can reach a favourite or recent title in a few presses and can filter by name using the on-screen keyboard.

**Status:** 🟢 Implemented (2026-12-05) — groups, filter/no-match and view tests verified on the Ally; OSK typing, the Y toggle action and touch remain parked.

**Sequencing:** Depends on [Sprint 33](Sprint-33.md) for persisted playtime/last-played data. Uses the toast/feedback conventions from [Sprint 32](Sprint-32.md). Touches `playos-shell`, `playos-spec`, `playos-refdistro` pins.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read [Sprint 33](Sprint-33.md), `media_bar.c` (`item_count`, `item_text`,
`draw_games_column`, `activate`), `screen_library.c` (manifest load and arrays),
`screen_game_detail.c`, and `screen_network.c` for the working OSK pattern.

### State of the world (condensed — still authoritative)

- The Games column is flat: `mb->item` is both the visible row and the game index. `item_count`, `item_text`, `move_item`, `activate`, `handle_touch`, `media_bar_enter` clamps and `draw_games_column` all assume that equality.
- Shell arrays hold up to 64 games (id/name/version/description/icon flag). `sort_games()` is a **case-sensitive** insertion sort by display name.
- `screen_library_load()` rescans on enter; `screen_library_draw_icon()` indexes by game index.
- `PLAYOS_BUTTON_SELECT` and `PLAYOS_BUTTON_NORTH` are currently unused in the Media Bar and Game Detail.
- The OSK flow is proven in Network, but `media_bar_update()` gates input only on `net_kb_open()`.
- S33 writes `/data/playtime/<id>` as `seconds last_epoch`; it is read on Game Detail enter today.
- There is **no shell test target** in `CMakeLists.txt`; adding one is part of this sprint.
- Favourites do not exist.

### Gotchas that will cost hours

- **Do not reorder the underlying game arrays.** Keep them stable and compute a visible-order index array; manifests, icons and detail screens index by game id.
- **Headers are not rows.** They must be skipped by up/down, repeat and touch hit-testing.
- **OSK gating:** while the search OSK is open, the Media Bar must not also consume d-pad/A/B.
- **Filtering must not drop the selected game silently**; clamp to the first match and show "No matches".
- **Favourites are user data:** write atomically, tolerate missing/corrupt files, validate ids.
- **No per-frame sorting**; recompute the view on library load, favourite change, playtime update or filter change.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 35 — Games Library Organization for the PlayOS shell.

START HERE: read playos-spec/src/sprints/Sprint-35.md, then Sprint-33.md,
playos-shell/AGENTS.md, src/media_bar.c, src/screen_library.c,
src/screen_game_detail.c and src/screen_network.c.

WORK ISOLATED: playos-shell only. Do not change manifest format, libplayos,
trusted IPC or launch flow.

DELIVERABLE: Games column grouped into Favorites, Recently Played and All Games,
with a Y toggle in detail to favourite, plus SELECT-opened OSK search that filters
the column and clears with B.

FIRST ACTIONS: git -C playos-shell status -sb; build with cmake -B build &&
cmake --build build. Commit per task.
```

---

## Decisions locked

1. **Groups:** Favorites, Recently Played (top 5 by last-played, excluding favourites already shown), All Games (everything, alphabetical). Empty groups are omitted.
2. **Visible order is computed** into `int game_view[]` with group boundaries; the canonical arrays never move.
3. **Favourites** persist in `/data/config/favorites` (one id per line) until S37; Y in Game Detail toggles, with a toast.
4. **Recently Played** uses Sprint 33's `last_epoch`; entries without playtime are omitted.
5. **Search:** SELECT opens the OSK with prompt "Search games"; the filter is a case-insensitive substring over the display name; B clears it; a persistent chip shows the active query.
6. **Search filters within the grouped view** (groups whose matches are empty disappear).
7. **While the OSK is open**, Media Bar input is gated exactly like the Network passphrase flow.
8. **Touch** hit-testing uses the visible rows only and ignores headers.
9. **View entry representation:** `struct library_row { int game; int group; }` where `game == -1` marks a header; groups are an enum (`LIB_GROUP_FAVORITES`, `RECENT`, `ALL`). Headers occupy a row for layout but are never selectable.
10. **Focus is retained by game id** across rebuilds (favourite toggle, playtime change, filter): remember the focused id, rebuild, find its row, else the first game row.
11. **Canonical sort becomes case-insensitive** (`strcasecmp`) so All Games needs no second sort; this is a one-line change in `sort_games()`.
12. **Favourites file:** `/data/config/favorites`, one id per line, max 64, order alphabetical in the group; unknown/corrupt/duplicate ids are dropped.
13. **Recently Played:** read the 64 playtime files once per library load; include `last_epoch > 0`, cap 5, exclude favourites, tie-break alphabetically.
14. **Search is live:** filter on every `PLAYOS_TEXT_EVENT_CHANGED`; COMMITTED keeps it, CANCELLED leaves the previous filter unchanged; `B` clears a non-empty filter before any navigation.
15. **Search gating:** `library_search_active()` is checked at the top of `media_bar_update()`; while true, only OSK events are consumed.
16. **Pure logic for tests:** view building, filtering, favourites parsing and playtime scanning live in `src/library_view.c/.h` (no raylib); `tests/test_library_view.c` is built behind `BUILD_TESTS`.
17. **All Games lists every installed game**, including those also shown in Favorites/Recently.

---

## Design

### Data model and call sites

```c
enum library_group { LIB_GROUP_FAVORITES, LIB_GROUP_RECENT, LIB_GROUP_ALL };
struct library_row { int game; int group; };  /* game == -1 = header */
struct library_view {
    struct library_row rows[64 + 3];
    int  count;
    char filter[33];
};
```

`screen_library.c` owns the instance and the pure helpers; `media_bar.c` reads it.

| Current assumption | Change |
|---|---|
| `item_count(GAMES) = game_count` | `= view.count` (headers included) |
| `item_text(GAMES, idx)` uses `game_names[idx]` | map row → game; header rows return the group label and `is_header` |
| `move_item()` clamps to count | skip header rows in both directions; clamp to the first/last game |
| `activate()` uses `selected_game_index = mb->item` | `= row.game`; header activation is a no-op |
| `handle_touch()` computes idx from y | map row; header taps do nothing |
| `media_bar_enter()` clamps item to count | clamp to a game row (never a header) |
| `draw_games_column()` iterates game indices | iterate rows; draw headers as labels, games through `draw_game_row` |
| `selected_game_index` after return | find the remembered game id in the rebuilt view |

- Rebuild triggers: library load, favourite toggle, playtime file update, filter change. No per-frame work.
- `library_view_rebuild(s)` is pure given the arrays + favourites + playtime + filter, so the test binary links it without raylib.
- Focus retention: save `game_ids[selected_game_index]` before a rebuild; after, `library_view_row_for_game()` or the first game row.

### Headers and layout

- Header rows use the same pitch as games; label at the game label x, 0.5 alpha, no icon, no focus glow.
- Group order: Favorites, Recently Played, All Games. Empty groups (and their header) are omitted.
- No games at all → the S34 empty state, not three empty headers.

### Groups

```text
FAVORITES
  Hades
RECENTLY PLAYED
  Celeste
ALL GAMES
  Audio Sine
  Background Scrolling
  ...
```

- Group label drawn at 0.5 alpha, no icon, not selectable.
- Recently Played is capped at 5 and excludes already-listed favourites.
- All Games sorted case-insensitively by display name.

### Favourites

- `screen_game_detail` draws a "Y: Favorite / Unfavorite" hint.
- Toggle writes the file via temp+rename and rebuilds the view.
- Corrupt lines and unknown ids are ignored; duplicates deduplicated.

### Search

- `SELECT` (Games category only) opens `playos_input_request_text({prompt:"Search games", max_len:32, masked:0})`; a second SELECT while active is ignored.
- `library_search_poll()` drains events in `media_bar_update()`; CHANGED copies the query and rebuilds, COMMITTED keeps it, CANCELLED leaves the previous query.
- `library_search_active()` gates all Media Bar input (d-pad, A, B, touch) until the OSK closes.
- Chip `Search: "<query>"` under the rail; `B` clears a non-empty query and stays on Games; with no query, B behaves as before.
- Zero matches: "No games match" + "B: clear search"; the rail and status bar still draw.

### File plan

| File | Work |
|---|---|
| `src/library_view.c/.h` | pure view build/rebuild, headers, filter, favourites parse, playtime scan, focus lookup |
| `src/screen_library.c` | load favourites + playtime, call the view builder, expose search start/poll/active |
| `src/media_bar.c` | row-based count/text/move/activate/touch/draw; header rendering; search gating/chip |
| `src/screen_game_detail.c` | Y favourite toggle, hint, rebuild + focus retention |
| `tests/test_library_view.c` | group order, dedup, filter, corruption, focus retention |
| `CMakeLists.txt` | `BUILD_TESTS` option + test target |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | view model, groups, favourites, search/OSK gating, touch handling |
| `playos-spec` | this sprint, shell spec §Game Discovery/§Navigation notes |
| `playos-refdistro` | shell pin bump only |
| `playos-memorymap` | STATUS row and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S35-T1 | Extract `library_view.c/.h` (rows, headers, rebuild, focus lookup) + host test target | `playos-shell` | done — view module + host test |
| S35-T2 | Case-insensitive sort; row-based item count/text/move/activate/draw; header rendering | `playos-shell` | done — row-based column verified |
| S35-T3 | Favorites: file load/save, group, Y toggle in detail, focus retention + toast | `playos-shell` | partial — group/render verified; Y action parked |
| S35-T4 | Recently Played: playtime scan, cap 5, exclude favourites | `playos-shell` | done — recent from playtime files |
| S35-T5 | SELECT search: OSK start/poll, live filter, chip, B clear, input gating | `playos-shell` | partial — filter/chip/gating; OSK typing parked |
| S35-T6 | Touch mapping, empty/filtered states, header no-ops | `playos-shell` | partial — no-match state; touch parked |
| S35-T7 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. With playtime data present, Games shows Favorites, Recently Played and All Games; empty groups are absent.
2. Up/down, repeat and touch never land on a header; the focused row is always a game; a header tap is a no-op.
3. Y in Game Detail toggles favourite state, persists across restart, updates the groups immediately, and keeps focus on the same game (or the first row if it left the view).
4. SELECT opens the OSK; CHANGED filters live; CANCELLED keeps the previous filter; B clears a non-empty filter; while the OSK is open, the Media Bar does not react to A/B/d-pad/touch.
5. A query with no matches shows "No games match" and never an empty rail.
6. Launching a game from any group uses the same launch flow and returns to the same view and selection.
7. Library load with 64 games + 64 playtime files stays under 100 ms; no per-frame reads, sorts or allocations. `tests/test_library_view` covers order, filter, corruption and focus retention.
8. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host build:** `cmake -B build -DBUILD_TESTS=ON`; `tests/test_library_view` (no raylib) for group order, empty groups, dedup, filter, corrupt favourites, focus lookup.
- **QEMU:** grouped column screenshots, header rendering, search OSK, zero-match state.
- **On device (ROG Ally):** OSK search feel, 64-game navigation, touch targets, focus after favourite toggle. Hardware-only claims stay parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| Index drift between view and arrays | Single mapping function; assert bounds in debug builds |
| OSK input double-handling | Explicit gate identical to Network passphrase |
| Favourites file corruption | Atomic writes, tolerant parsing, dedup |
| Sort/rebuild per frame | Rebuild only on the four documented triggers |
| Recently Played duplicates | Exclude ids already in Favorites |
| Header/row index drift | Single `library_view` mapping; tests assert every row maps to a real game |
| Search OSK leaves the column blank | Keep the previous filter on CANCELLED; zero-match state draws the rail |

---

## Result

**Closed:** 2026-12-05 on `playos-shell` (deployed and smoke-verified on the Ally).

**Delivered**

- Pure `library_view.c/.h`: grouped rows (Favorites, Recently Played ≤5, All Games), header sentinels, case-insensitive filter, focus-by-game-id, host test target (`BUILD_TESTS`).
- Media Bar Games column now row-based: header rendering, header-skipping movement/touch/clamps, game-index mapping for detail/launch/icons; canonical sort is case-insensitive.
- Favorites `/data/config/favorites` (validated, deduped, atomic), Y toggle in Game Detail, group rebuilt with focus retention.
- Playtime scan at library load drives Recently Played (excludes favorites).
- SELECT search: system OSK, live filter, `Search: "…"` chip, B clears, all Media Bar input gated while the OSK is open; zero-match state.
- Dev routes `games_search` / `games_nomatch` for screenshot checks.

**Evidence (ROG Ally)**

- Grouped column renders `FAVORITES`, `RECENTLY PLAYED` and `ALL GAMES` headers with seeded favourite/playtime data.
- Filter `aud`: chip `Search: "aud"`, Favorites + All Games filtered to `Audio Sine`.
- `zzzz`: `Nothing matches the current search` + `B: Clear search`.
- `ctest`: `library_view` passes (group order, headers, recent cap, filter, focus helpers, id validation).
- Idle after deploy: ~7 fps.

**Parked**

- Typing in the real OSK (the filter was set via the debug route) and the Y-button toggle action (no input injection on the Ally).
- Touch header/row hit-testing on hardware.
