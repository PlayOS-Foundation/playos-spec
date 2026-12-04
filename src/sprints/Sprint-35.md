# Sprint 35 — Games Library Organization (Groups and Search)

**Goal:** Make a growing library navigable on a controller: Favorites, Recently Played and All Games groups in the Games column, plus an OSK-driven search filter that narrows the column without leaving the Media Bar.

**Primary outcome:** with more than a handful of games, a user can reach a favourite or recent title in a few presses and can filter by name using the on-screen keyboard.

**Status:** 🟡 Specified (2026-12-04) — implementation not started.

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

- The Games column lists every game in manifest-scan order; item index equals game index.
- Shell arrays hold up to 64 games with id, name, version, description and icon flag.
- `screen_library_load()` rescans on enter; sorting is stable.
- The OSK flow is proven in Network: `playos_input_request_text()` + `playos_input_poll_text()`, with shell input gated while `net_kb_open()`.
- Sprint 33 introduces `/data/playtime/<id>` (`seconds last_epoch`).
- No favourites concept exists.
- The Media Bar column is a flat list; there are no headers today.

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

---

## Design

### Data model

```c
struct game_view_entry { int game; int group; };  /* group -1 = header */
int  game_view_count;
int  game_view[64 + 3];      /* rows incl. headers */
int  game_view_sel;          /* index into game_view */
```

- Rebuild on: library load, favourite toggle, playtime file update, filter change.
- `media_bar` Games category reads `game_view` instead of `game_count`.
- `item_text(MEDIA_BAR_GAMES, idx)` maps through the view; headers return the group label and `is_header=true`.
- `move_item()` skips headers in both directions.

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

- `SELECT` opens `playos_input_request_text({prompt:"Search games", max_len:32, masked:0})`.
- Poll events in `media_bar_update`; on COMMITTED, store the query and rebuild; on CANCELLED, clear.
- Show `Search: "<query>"` as a chip under the rail; `B` clears the query before any screen navigation.
- Empty result: "No games match" with a "B: clear search" hint.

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
| S35-T1 | `game_view` model with headers and clamps; Games column reads it | `playos-shell` | not started |
| S35-T2 | Favorites group and Y toggle with atomic persistence | `playos-shell` | not started |
| S35-T3 | Recently Played group from Sprint 33 data | `playos-shell` | not started |
| S35-T4 | SELECT search: OSK request, event polling, filter, chip, gating | `playos-shell` | not started |
| S35-T5 | Touch hit-testing and empty/filtered states | `playos-shell` | not started |
| S35-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. With playtime data present, Games shows Favorites, Recently Played and All Games; empty groups are absent.
2. Up/down never lands on a header; the focused row is always a game; touch taps select the correct game.
3. Y in Game Detail toggles favourite state, persists across restart, and the Groups update immediately.
4. SELECT opens the OSK; typing filters the column live or on commit; B clears the filter; while the OSK is open, the Media Bar does not react to A/B/d-pad.
5. A query with no matches shows "No games match" and never an empty rail.
6. Launching a game from any group uses the same launch flow and returns to the same view and selection.
7. Library load with 64 games stays under 100 ms and allocates nothing per frame.
8. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host build:** compile/link; unit-test view building (group order, dedup, filter) with synthetic data.
- **QEMU:** grouped column screenshots, empty groups, search OSK with a real compositor.
- **On device (ROG Ally):** OSK search feel, 64-game navigation, touch hit targets. Hardware-only claims stay parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| Index drift between view and arrays | Single mapping function; assert bounds in debug builds |
| OSK input double-handling | Explicit gate identical to Network passphrase |
| Favourites file corruption | Atomic writes, tolerant parsing, dedup |
| Sort/rebuild per frame | Rebuild only on the four documented triggers |
| Recently Played duplicates | Exclude ids already in Favorites |

---

## Result

**Closed:** — (filled at close-out).
