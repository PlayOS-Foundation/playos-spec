# Sprint 69 — Home, Game Library and Library Model Split

**Goal:** Split the composite `SCREEN_HOME` into an explicit Home screen and an explicit Game
Library screen, and move recent/library ordering, filtering, selection and cover loading out
of `screen_home.c` into tested models, a placeholder provider and a cover registry. The
current placeholder Game Library content stays available behind a provider so the real
installed/store backend can replace it later without touching the view.

**Primary outcome:** `SCREEN_LIBRARY` is a first-class screen (`screen_library_view.c`) opened
from the Home Library tile and returning to Home on B with the Library tile still selected;
`SCREEN_HOME` no longer owns the library view or `g.view`; recent-list building and library
filtering/movement are pure, host-tested models (`home_model`, `library_model`); the
placeholder entries live in a `library_placeholder` provider and covers load through
`cover_registry`; the Game Library keeps its 12 entries (7 installed, 10 demos), filters,
search/sort placeholder toasts, cover art, shared top bar/footer and visual layout on the Ally.

**Status:** ✅ Done (2026-12-19; evidence in `playos-memorymap/STATUS.md` §Sprints).

**Sequencing:** Depends on [Sprint 68](Sprint-68.md) (shared `xmb_ui`/`xmb_layout`/
`xmb_tokens`; library screen must use the kit, not duplicate it). Gates
[Sprint 70](Sprint-70.md) (navigation/state hygiene), [Sprint 71](Sprint-71.md) and future
PlayOS Store/Media work. Touches `playos-shell`, `playos-spec`, `playos-memorymap`;
`playos-refdistro` for package/asset verification and pins. No changes to backend raylib,
platform API, compositor, init or runtime.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-shell/src/screen_home.c` (especially `g`, `k_home_lib`,
`home_rebuild_list`, `home_lib_*`, `home_draw_library`, `home_update_library`,
`screen_home_enter/update/draw`), `src/screen_library.c`, `src/main.c` screen switches,
`include/shell.h` (`enum playos_screen`, game arrays, screen prototypes), and the Sprint 68
kit files (`xmb_tokens.h`, `xmb_layout.*`, `xmb_ui.*`). Memory-map:
`playos-memorymap/MODULES/shell/{architecture,restructure,issues}.md` (SHELL-09).

### State of the world (verified 2026-12-19, after Sprint 68 in `playos-shell`)

- **Home file (post-S68):** `src/screen_home.c` is 1670 lines. Its file-local `g`
  (`screen_home.c:62-81`) holds `list[64]/count`, `tile/tile_pos/scroll/scroll_target`,
  `focus`, `sub`, `nav`, `legacy`, `view` (0 home, 1 Game Library), `lib_filter` (0 all, 1
  installed, 2 demos), `lib_cursor`, play metadata; the glow texture moved to shared
  `xmb_ui.c` in S68 (`glow_tex/glow_done` are gone). Shared Home chrome lives in
  `xmb_ui.c/.h` (backdrop/footer-item primitives) and `screen_home.c` still owns
  `k_home_backdrop_cfg`, `home_draw_topbar` (`:596`), `home_draw_footer` (`:722`) and
  `home_draw_tile`/`home_draw_subcards`.
- **Placeholder Library:** `k_home_lib[]` (`screen_home.c:91-105`) has 12 fictional entries
  (`title/source/size/installed/demo/cover`): 7 installed, 10 demos. `HOME_LIB_COUNT` is 12.
  Entries and flags are placeholders by explicit user decision until a real library/store
  backend exists. Covers are `assets/xmb/library/<cover>.png` (12 PNGs; target Raylib JPEG
  load failed, keep PNG). Cover lookup (`home_lib_texture`, `:928`) tries
  `/usr/share/playos-shell/assets/xmb/library/<cover>.png` then repo
  `assets/xmb/library/<cover>.png`; static caches `s_home_lib_tex[12]`/`_loaded`/`_tried`
  (`:107-109`).
- **Current Library behavior to preserve:** Library view is entered from the Home Library
  tile (`g.view=1`, filter 0, cursor 0); `home_draw_library` (`:1035`) draws the content
  (the caller already drew `xmb_draw_backdrop` + `home_draw_topbar`); `home_update_library`
  (`:1264`) handles L1/R1 filter cycle `(filter+2)%3` / `(filter+1)%3` with cursor reset,
  EAST sets `g.view=0`, WEST toast `Game Library search coming soon`, NORTH toast
  `Sort coming soon`, d-pad 4-column movements with clamping, SOUTH toasts
  `Placeholder game — launch not wired yet` (installed) or
  `Placeholder — Store download coming soon`. Draw shows `Game Library`, dynamic pills
  `All Games (12) / Installed (7) / Demos (10)`, real `/data` free space via
  `statvfs("/data")` (fallback `428 GB Free`), 4-column cover grid with focus glow,
  installed dots/download icon, cover fallback rect + title when the PNG is missing, and
  footer `A Play Game/Install Game`, `B Back`, `Y Sort`, `L1/R1 Filter Tab`.
- **Today's HUD/top bar on Library:** old `screen_home_draw` (`:1543`) draws
  `home_draw_topbar(s,u)` before dispatching `g.view==1`; main suppresses the global status
  bar whenever `current_screen == SCREEN_HOME && screen_home_hud_owns(s)` (true when not
  legacy, `screen_home_hud_owns` at `:1380`), so Library currently shows the OpenXMB top bar
  and never the classic status bar. `home_draw_topbar` draws brand/telemetry/user pill/settings
  button and nav pills with Games always active; only `g.focus==2 && g.nav` adds selection
  outlines. Entering Library from a tile has `g.focus==0` (no nav selection outline).
- **Home recent row semantics (must match exactly):** `home_rebuild_list` (`:148`) first
  collects game indices from `s->library.rows` where `group == LIB_GROUP_ALL` (this respects
  an active library search filter), falling back to `0..s->game_count-1` when the rows are
  empty and no filter. With no active search filter it reorders to **up to 10 games**: pick the
  highest `s->game_last_epochs[game]` values (strictly greater, ties keep input order, never
  played `0` not selected) for up to 10 slots, then fill remaining slots from the input order
  until 10. With an active search filter (`s->library.filter[0]`) it preserves the filtered
  input order, also capped at 10. Tile layout: index 0 Store, `1..count`
  games, `count+1` Library (`home_item_kind` `:129`, `home_item_game` `:139`,
  `home_selected_game` `:234`). On `screen_home_enter` (`:1326`) the selected tile is restored
  from `s->selected_game_index` if it matches a game, otherwise previous Store/Library/game
  tile is kept (`was_store`/`was_lib`/`want` logic); opening Library does not clear
  `s->selected_game_index`.
- **Navigation today:** `enum playos_screen` (`shell.h:36-46`) = HOME, GAME_DETAIL, SETTINGS,
  ABOUT, TIME, GALLERY, RECOVERY, INSTALLER, USERS. No `SCREEN_LIBRARY`. Main enter switch
  `main.c:1017`, update switch `:1632`, draw switch `:1703`, busy expression `:1657-1674`
  (`screen_home_busy` at `:1670`), HUD suppression `:1716-1717`. `shell_switch_screen()`
  (`main.c:1011`) sets `previous_screen`/`current_screen` and calls `screen_NAME_enter`.
  `PLAYOS_DEBUG_SCREEN`/`/data/config/shell-debug-screen` override is
  `shell_debug_screen_override` (`main.c:1082`); add `library`.
- **Legacy Media Bar:** `g.legacy` still switches Home update/draw to `media_bar_*` for the
  Network pill; do **not** remove that in this sprint (Sprint 71 migrates Network to OpenXMB
  and deletes Media Bar). Leave `g.legacy` behavior untouched.
- **Tests/loop (post-S68):** 12 host suites under `-DBUILD_TESTS=ON`: `library_view theme
  timezone settings gallery update_flow shader_compat layout_math xmb_layout hud_model icons
  perf_stats`. Pure tests link no Raylib (`tests/test_layout_math.c`/`test_xmb_layout.c` style);
  `library_view.c/.h` already exists as the classic grouped-Games-column model (different from
  the new `library_model`). Loop pacing/idle metrics from S62–S63 are the regression gate:
  idle 1 fps / 0% shell CPU, active ~60 fps; the Library view is static (no animation), so
  input-activity/screen-change/toast busy windows cover it — no new busy predicate needed
  unless animation is added.
- **Assets/build:** `playos-refdistro` package `playos-shell` local source; assets installed to
  `/usr/share/playos-shell/assets` (`*.png` patterns); the 12 covers are already packaged.
  Hot-swap deploy uses `playos-dev deploy ... [--assets ...]`; `playos-dev input` virtual pad
  uses `TR`/`TL` for R1/L1 and `DPAD_*`; attach before restarting the shell and destroy before
  restoring the physical pad. Targeted rebuild requires `playos-shell-rebuild`; rebuilding
  `playos-raylib` is only needed if `rcore_playos.c` symbols change (not here).

### Gotchas that will cost hours

- **Preserve placeholder copy and counts.** Acceptance checks `All Games (12) / Installed (7) /
  Demos (10)` and the current placeholder toasts; do not invent real launch/download behavior
  in this sprint. All 12 entries get stable `id` values (use the unique cover slug, e.g.
  `armored-core`, `elden-ring`); titles/sources/sizes/installed/demo/cover stay byte-identical.
  Real installed games remain Home-recent data only; no installed/store provider is wired
  into the Library view yet.
- **Covers are PNG.** Keep `assets/xmb/library/*.png` names and both lookup paths; never switch
  to JPG (target raylib failed JPEG upload even though the file loaded).
- **Recent ordering and search filter semantics are exact.** Keep ≤10 in the no-search case,
  Store → recent → Library order, selection by `game_last_epochs` descending (strict `>`,
  ties keep input order, `0`/never-played not selected) then fill from input order; when
  `s->library.filter[0]` is active preserve the filtered order (still capped at 10).
  Preserve existing Game Detail selection when a recent game tile is activated. Put this in
  pure `home_model` tests (empty, <10, >10, equal epochs, zeros, filter-active).
- **`SCREEN_LIBRARY` entry/exit must call `shell_switch_screen`.** Do not copy Home's hidden
  `g.view` pattern; the new screen is explicit and `B` returns to `SCREEN_HOME` preserving the
  Library tile selection. `screen_home_enter` normally overrides the tile from
  `s->selected_game_index`; handle the return explicitly (see Decisions: `previous_screen ==
  SCREEN_LIBRARY` restores `g.tile = g.count + 1`, skips the selected-game override, focus 0).
  Back from Library must not drop to the user picker.
- **Library needs the shared Home-family chrome, not copies.** Old Library drew the Home top
  bar, backdrop and footer inside `screen_home_draw`. S69 moves `home_draw_topbar` (with a
  `selected_nav` parameter; `-1` for Library), the Home backdrop preset draw helper and
  `home_draw_footer` (Home-style gap 28u/ring 0/device caption) into `xmb_ui`/shared helpers
  used by both Home and `screen_library_view`; classic global status bar must stay suppressed
  on `SCREEN_LIBRARY` via a `screen_library_view_hud_owns()` hook.
- **Library filtering/selection math is pure:** filters (`all/installed/demos`), visible index
  list, counts, cursor clamp and 4-column grid movement move into `library_model.c`; recent-row
  composition moves into `home_model.c`. Both take simple entry arrays/callbacks and return
  indices/counts with no Raylib.
- **Cover registry owns GPU lifetimes:** fixed-capacity name-keyed cache (validate the name
  `[A-Za-z0-9._-]{1,63}`, reject `/`/`..`), load at most once per key from the installed path
  then repo path, mark tried even on failure, return zero `Texture2D` on miss, expose
  `cover_registry_reset()` (unloads textures); no per-frame `LoadTexture` after first try.
  Missing cover must keep the current rounded-rect + title fallback rendering.
- **Main loop busy/HUD wiring:** the Library view is static, so no `screen_library_view_busy`
  is required (input activity/screen-change/toast windows already cover it); add
  `SCREEN_LIBRARY` to enter/update/draw switches and extend the main HUD-suppression check with
  `screen_library_view_hud_owns()` returning true. Global status bar must not paint over the
  OpenXMB top bar when `status_bar_mode` is Full/Compact.
- **Devd virtual pad:** `input attach` then `restart shell`; `R1`/`L1` are `TR`/`TL`, d-pad is
  `DPAD_*`; destroy virtual pad and restart on the physical controller afterwards. Check
  `playos-dev logs shell` if the shell exits (init restart limit 5).
- **No visual redesign here:** the Library screen uses Sprint 68's kit and keeps the same
  layout/metrics/tokens; this sprint changes state ownership/files/navigation, not visuals.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 69 — Home, Game Library and Library Model Split.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-69.md,
playos-shell/AGENTS.md, playos-shell/src/{screen_home.c,screen_library.c,main.c},
include/shell.h, and Sprint 68's xmb_tokens.h/xmb_layout.*/xmb_ui.*. Also read
playos-memorymap/MODULES/shell/{architecture,restructure,issues}.md.

WORK ISOLATED: implement only in playos-shell (plus docs in playos-spec / playos-memorymap).
Close-out task S69-T7 is coordinator-owned — do NOT do it.

DELIVERABLE: pure home_model + library_model with host tests; library_placeholder provider
(12 entries, 7 installed, 10 demos) + cover_registry; Home-family chrome moved to xmb_ui
(topbar/backdrop/footer); new SCREEN_LIBRARY screen_library_view.c with current Game Library
behavior/layout moved out of screen_home.c, HUD suppression, debug `library`, B-back restoring
the Library tile; Home uses home_model/recent list and no longer contains g.view/k_home_lib/
static covers; placeholders/toasts/covers preserved; Legacy Media Bar untouched; ctest green;
Ally verification of Home, recent row, Library open/filter/back/covers and perf.

FIRST ACTIONS: git status/log; read files; baseline Home/Library screenshots and flows on the
Ally; add library_model/home_model/provider/cover_registry + tests; share Home chrome in
xmb_ui; add SCREEN_LIBRARY and move the view; refactor Home; build/ctest; deploy and verify
flows/parity/perf on Ally; update docs/evidence.
```

---

## Decisions locked

1. **Explicit screen:** append `SCREEN_LIBRARY` to `enum playos_screen`; new
   `src/screen_library_view.c/.h` implements `screen_library_view_enter/update/draw` and
   `screen_library_view_hud_owns()` (returns true). Wire the main enter/update/draw switches
   and `PLAYOS_DEBUG_SCREEN=library`/`shell-debug-screen` `library`. `screen_home.c` keeps
   Home only and drops `g.view/lib_filter/lib_cursor`; its Library tile (kind 2) calls
   `shell_switch_screen(s, SCREEN_LIBRARY)`. Library B (EAST) calls
   `shell_switch_screen(s, SCREEN_HOME)`; `screen_home_enter` checks
   `s->previous_screen == SCREEN_LIBRARY` and restores `g.tile = g.count + 1` with focus 0
   (no `selected_game_index` override), then rebuilds scroll/tile_pos like today.
2. **Pure models (no `struct playos_shell`, no Raylib, no I/O):**
   - `src/library_model.c/.h` defines `struct library_entry` (add `id`; placeholder id = cover
     slug), `enum library_filter { LIBRARY_FILTER_ALL=0, _INSTALLED, _DEMOS, _COUNT }`,
     `struct library_provider { void *ctx; int (*count)(void *ctx);
     const struct library_entry *(*get)(void *ctx, int index); }`, and pure functions:
     `library_model_count(p, filter)`, `library_model_visible(p, filter, out, out_max)` (returns
     total visible count; fills up to `out_max` indices; `out` may be NULL),
     `library_model_next_filter(filter, dir)` (dir +1/R1 wrap, -1/L1 wrap),
     `library_model_move(cursor, enum library_move dir, visible_count, columns)` for exact
     4-column left/right/up/down clamping from the current code.
   - `src/home_model.c/.h` defines `struct home_recent_input { const int *order;
     int order_count; const long *last_epochs; int filter_active; }`,
     `home_model_recent(in, out, max)` implementing the exact ordering/cap/filter rules above
     (returns count), plus tile helpers `home_model_tile_count(game_count)`,
     `home_model_tile_kind(game_count, tile)` (0 Store / 1 game / 2 Library) and
     `home_model_tile_game(list, count, tile)`.
   Tests `tests/test_library_model.c`, `tests/test_home_model.c` link only the pure model and
   placeholder/provider sources; no Raylib/GL.
3. **Provider seam + placeholder module:** new `src/library_placeholder.c/.h` owns the 12
   fictional entries (moved out of `screen_home.c`) as `static const struct library_entry`
   and exposes `const struct library_provider *library_placeholder_provider(void)` with `ctx
   = NULL`. `library_model` reads only through the provider callback table. This sprint ships
   the placeholder provider for the Library view; the installed `screen_library.c` data stays
   the source for Home recent via `home_model_recent` input; real installed/store providers
   are later sprints.
4. **Cover registry:** new `src/cover_registry.c/.h` with
   `Texture2D cover_registry_get(const char *name)` and `void cover_registry_reset(void)`.
   Fixed capacity (e.g. 64 entries: `char name[64]; Texture2D tex; int tried;`); validate name
   `[A-Za-z0-9._-]{1,63}`; lazy-load once from installed path then repo path; mark tried even
   if missing; return zero texture on failure; reset unloads all loaded textures. Screen
   `screen_home.c` static cover arrays/code are removed; `screen_library_view.c` uses the
   registry for covers and keeps the current fallback rect+title when texture id is 0.
5. **Shared Home-family chrome:** move `home_draw_topbar` to `xmb_ui` as
   `xmb_draw_topbar(struct playos_shell *s, float u, int selected_nav)` (Home passes
   `(g.focus == 2) ? g.nav : -1`; Library passes `-1`; Games stays the active pill), expose
   Home's backdrop preset draw as `xmb_draw_home_backdrop(s,u)` (same 12-wave/particle/2-layer
   preset currently in `screen_home.c`), and move `home_draw_footer` to
   `xmb_draw_home_footer(s,u,a_label,y_label,lr_label)` (gap 28u, ring style 0, device-model
   caption). Home and Library both call them; Home's visual output must remain identical.
   Users keeps its own preset/footer.
6. **Library state:** `screen_library_view.c` holds a small file-local `static struct {
   int filter; int cursor; }` (initialized filter=0/cursor=0 on `_enter` like today) as
   temporary screen-local state; Sprint 70 will move it into the owned shell state. Preserve
   exact copy/toasts/counts/storage chip/footer/fallback rendering and filter reset behavior.
7. **Preserve behavior & scope:** Legacy Media Bar (`g.legacy`) stays untouched until Sprint
   71; no changes to `screen_library.c` installed loader/data, backend/pacing/trusted/API,
   assets, or xmb tokens/layout; CMake adds new sources + two test targets; target package
   rebuild and Ally verification required.

## Design

### Model and provider APIs

```c
/* library_model.h */
#define LIBRARY_MAX_ENTRIES 64

struct library_entry {
    const char *id;        /* stable key; placeholder = cover slug */
    const char *title;
    const char *source;
    const char *size;
    int installed;
    int demo;
    const char *cover;     /* cover_registry key */
};

enum library_filter {
    LIBRARY_FILTER_ALL = 0,
    LIBRARY_FILTER_INSTALLED,
    LIBRARY_FILTER_DEMOS,
    LIBRARY_FILTER_COUNT
};

enum library_move {
    LIBRARY_MOVE_LEFT = 0,
    LIBRARY_MOVE_RIGHT,
    LIBRARY_MOVE_UP,
    LIBRARY_MOVE_DOWN
};

struct library_provider {
    void *ctx;
    int (*count)(void *ctx);
    const struct library_entry *(*get)(void *ctx, int index);
};

int library_model_count(const struct library_provider *p, int filter);
int library_model_visible(const struct library_provider *p, int filter,
                          int *out_indices, int out_max);
int library_model_next_filter(int filter, int dir);
int library_model_move(int cursor, enum library_move dir,
                       int visible_count, int columns);
```

`library_model_visible` returns the total visible count (same as current
`home_lib_visible_indices`), filling at most `out_max` indices when `out_indices != NULL`.
`library_model_move`: LEFT `cursor%columns>0 ? cursor-1 : cursor`; RIGHT
`cursor+1<n ? cursor+1 : cursor`; UP `cursor>=columns ? cursor-columns : cursor`; DOWN
`cursor+columns<n ? cursor+columns : cursor`; clamp invalid cursor to `[0, max(0,n-1)]`.
`library_model_next_filter`: `(filter + (dir < 0 ? COUNT-1 : 1)) % COUNT` (wraps).

```c
/* home_model.h */
struct home_recent_input {
    const int *order;         /* game indices in current library order */
    int order_count;
    const long *last_epochs;  /* indexed by game index; 0 = never */
    int filter_active;        /* nonzero = search filter active */
};
int home_model_recent(const struct home_recent_input *in, int *out, int max);
int home_model_tile_count(int game_count);
int home_model_tile_kind(int game_count, int tile);
int home_model_tile_game(const int *list, int game_count, int tile);
```

`home_model_recent` with `filter_active` copies `min(order_count,max,10)` order entries;
otherwise selects up to 10: repeat 10 times scanning order 0..n-1 for the unused index with
strictly largest `last_epochs[game] > best` (ties keep earlier order; `0` never chosen), then
fill remaining slots from order until 10. Returns output count (0 on NULL/empty). Home builds
`order[]` from `s->library.rows[group==LIB_GROUP_ALL]` (or `0..game_count-1` fallback) exactly
like today, then calls the model; the existing `keep_id`/`was_store`/`was_lib` selection logic
stays in `screen_home.c` around the model output.

```c
/* cover_registry.h */
Texture2D cover_registry_get(const char *name);
void cover_registry_reset(void);
```

### New screen draw/update sequence

`screen_library_view_set_filter(filter)` / `screen_library_view_enter`: set a pending filter
(defaults to `LIBRARY_FILTER_ALL`) and reset local cursor=0 on entry; Home's Library tile A
uses ALL while the Home Library quick-card sub 0/1/2 requests ALL/INSTALLED/DEMOS before
switching (preserving `home_activate_sub` behavior).
`screen_library_view_draw`:
1. `render_begin_frame(XMB_BG_DEEP_R/G/B, 1.0f)`
2. `xmb_draw_home_backdrop(s,u)`
3. `xmb_draw_topbar(s,u,-1)`
4. existing `home_draw_library` layout moved here, using:
   - `library_placeholder_provider()` + `library_model_count/visible`
   - `cover_registry_get(entry->cover)` (fallback rect/title if zero texture)
   - current counts/storage chip/pills/focus glow/grid spacing/fallback text unchanged
5. `xmb_draw_home_footer(s,u, focused_installed ? "Play Game" : "Install Game",
   "Sort", "Filter Tab")` (or `"Install Game"` when n==0)
`screen_library_view_update`:
- L1/R1 → `library_model_next_filter` ±1, cursor=0
- EAST → `shell_switch_screen(s, SCREEN_HOME)`
- WEST/NORTH → existing toasts
- d-pad → `library_model_move` with columns=4, clamp cursor
- SOUTH → toast based on focused entry `installed`
- No mutation of Home's `g`; no `screen_library_load` call needed (placeholder provider).

### Main wiring / HUD

- Enter switch: `case SCREEN_LIBRARY: screen_library_view_enter(s); break;`
- Update/draw switches: `screen_library_view_update/draw`.
- Enter/debug override: `if (strcmp(wanted,"library")==0) { shell_switch_screen(s, SCREEN_LIBRARY); return; }`.
- HUD suppression: replace the inline Home-only check with a helper condition that suppresses
  the classic status bar for `(SCREEN_HOME && screen_home_hud_owns)` and
  `(SCREEN_LIBRARY && screen_library_view_hud_owns)`.
- Busy: Library is static; rely on input-activity/screen-change/toast busy windows (do not add
  a new busy predicate unless an animation is introduced).

### Verification sequence

1. Host: `cmake -B build -DBUILD_TESTS=ON && cmake --build build && ctest --test-dir build`
   — 12 existing suites + `home_model` + `library_model` = 14 green.
2. Target: rebuild `playos-shell` (`playos-shell-rebuild`), deploy shell + assets (or verify
   existing asset bind) to the dev Ally without touching `playos-raylib`.
3. Parity: capture Library before/after using S68's deterministic protocol (reduce-motion
   frozen backdrop, live telemetry masked); Library layout/copy/covers/footer should match;
   Home recent row/hero unaffected.
4. Flows on Ally with virtual pad: Home recent row (Store/recent/Library), open Library,
   L1/R1 filters (12/7/10), 4-col d-pad edges/clamps, A toasts, X/Y toasts, B returns Home with
   Library tile selected (and selected game detail still works for game tiles); debug
   `library`; missing-cover fallback (temporarily hide one cover, restore); perf idle 1 fps /
   active ~60 fps; restore physical pad/reduce-motion.
## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | `home_model.c/.h`, `library_model.c/.h`, `library_placeholder.c/.h`, `cover_registry.c/.h`, `screen_library_view.c/.h`; `xmb_ui.c/.h` shared `xmb_draw_topbar`/`xmb_draw_home_backdrop`/`xmb_draw_home_footer`; refactor `screen_home.c` (models, remove library view/static covers/`g.view`/`k_home_lib`, restore-on-B, shared chrome calls); `include/shell.h` enum/prototypes; main switches/debug/HUD; CMake sources/tests; `tests/test_home_model.c`, `tests/test_library_model.c` |
| `playos-spec` | this sprint; Result at close-out; update shell spec screen list/navigation notes if it enumerates screens |
| `playos-refdistro` | package rebuild/asset verification and pins at close-out; no source change expected |
| `playos-memorymap` | close-out: update `MODULES/shell/*` (SHELL-09 progress, screen graph), STATUS |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S69-T1 | Add pure `library_model.c/.h` (`library_entry`, provider callbacks, filter/count/visible/next-filter/move) and `tests/test_library_model.c` using synthetic in-test provider arrays; register in CTest | `playos-shell` | not started |
| S69-T2 | Add pure `home_model.c/.h` (recent ordering/cap/filter-active + Store/game/Library tile helpers) and `tests/test_home_model.c`; register in CTest | `playos-shell` | not started |
| S69-T3 | Add `cover_registry.c/.h` and `library_placeholder.c/.h` (exact 12 placeholder entries with stable ids = cover slugs; provider accessor); add placeholder assertions (counts 12/7/10, unique ids) to `test_library_model.c` (link placeholder source) | `playos-shell` | not started |
| S69-T4 | Move Home-family chrome to `xmb_ui` (`xmb_draw_topbar`, `xmb_draw_home_backdrop`, `xmb_draw_home_footer`) preserving Home pixels; refactor `screen_home.c` Home recent ordering onto `home_model` and shared chrome (keep the existing internal Library view working in this commit) | `playos-shell` | not started |
| S69-T5 | Add `SCREEN_LIBRARY` + `screen_library_view.c/.h` (move Library draw/update/content from `screen_home.c`; use models/provider/cover registry/HUD-owns; wire enum, main enter/update/draw, debug `library`, HUD suppression, Home Library tile + B-back tile restore; delete old `g.view`/`lib_*`/`k_home_lib`/static covers from Home) | `playos-shell` | not started |
| S69-T6 | Verify Home recent row, Library flows/parity/covers/fallback, B-back tile restore, debug screen, busy/idle/active perf on Ally; update docs/AGENTS; capture evidence | `playos-shell`, `playos-refdistro` | not started |
| S69-T7 | Close-out: Result, pins, roadmap/SUMMARY status, memory-map pages, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. `SCREEN_LIBRARY` exists in `enum playos_screen` and has a full enter/update/draw trio in
   `screen_library_view.c` plus `screen_library_view_hud_owns()`; main enter/update/draw
   switches, debug screen `library`, and global HUD suppression for `SCREEN_LIBRARY` work.
   `screen_home.c` no longer contains `g.view`, `lib_filter`, `lib_cursor`, `k_home_lib[]`,
   `struct home_lib_entry`, the library draw/update helpers or static cover textures.
2. Home Library tile opens `SCREEN_LIBRARY`; B returns to `SCREEN_HOME` with the Library tile
   still selected (not overridden by stale `selected_game_index`) and focus 0; game tiles still
   open Game Detail with the correct selected game.
3. Library behavior matches today: 12 entries / 7 installed / 10 demos; L1/R1 filters wrap and
   reset cursor; Home Library quick-card sub 0/1/2 opens ALL/INSTALLED/DEMOS; d-pad 4-column
   movement and clamping; `/data` storage chip (fallback `428 GB Free`); cover art +
   missing-cover fallback; `Game Library` title/pills/footer/hints and all four placeholder
   toasts match; `/usr/share/playos-shell/assets/xmb/library/*.png` and repo path lookup
   preserved.
4. Home recent row matches the old algorithm exactly (Store → ≤10 no-search recent/fill games →
   Library; filter-active preserves filtered order capped at 10; ties/first-order/
   never-played semantics), verified by `home_model` tests and Ally Home screenshots.
5. `library_model`, `library_placeholder` and `home_model` tests pass (provider filter counts
   12/7/10, visible truncation/max, NULL out, filter wrap, 4-column move/clamp; recent empty/
   <10/>10/equal/zero epochs/filter-active; tile kind/game); all 12 prior suites pass (14 total);
   clean `-Wall -Wextra` build.
6. `cover_registry` has fixed-capacity name validation/lazy-once load/reset and safe zero
   texture on missing/invalid names; no per-frame `LoadTexture` after first try; Library visual
   parity at 1920×1080 under the deterministic protocol (masked live telemetry), Home unchanged
   outside dynamic telemetry; idle 1 fps/0% CPU and active ~60 fps unchanged on Ally; legacy
   Media Bar untouched.
7. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped; memory map pages updated.

---

## Test Strategy

- **Host (`ctest`):** new `home_model` and `library_model` suites (with `library_placeholder`)
  plus the Sprint 68 kit and all prior suites = 14; pure tests compile without Raylib/GL.
- **QEMU:** optional smoke for Library screen open/filter/back under software rendering and
  cover fallback when assets are absent (no FPS assertions).
- **On device (ROG Ally):** virtual-pad sequence for Home recent row → Library → all three
  filters → cursor wrap/clamps → A/X/Y toasts → B back (Library tile still selected) → game
  tile detail; Library/Home screenshots under the S68 reduce-motion/masked-telemetry protocol
  (Library should match prior rendering), missing-cover fallback check (temporarily hide one
  cover, restore), debug `library`; storage chip reads real `/data`; `playos-dev profile` idle
  and active; physical controller restored.

---

## Risks

| Risk | Mitigation |
|---|---|
| Navigation/back regression between Home and Library | Explicit `shell_switch_screen` both ways; Home enter checks `previous_screen == SCREEN_LIBRARY` and restores Library tile/focus; device test covers open/filter/back + game tile detail |
| Library visual drift (top bar/HUD/backdrop/footer) | Share `xmb_draw_topbar`/`xmb_draw_home_backdrop`/`xmb_draw_home_footer`; suppress classic status bar via `screen_library_view_hud_owns`; masked before/after parity |
| Model/provider API leaks shell state into pure tests | Provider callbacks take `void *ctx`; `home_model` takes plain arrays/tile helpers; tests link no shell/raylib |
| Placeholder copy/count drift | Model tests assert 12/7/10 and toasts; screenshots before/after |
| Cover texture leak/missing asset | Registry cache/reset with lazy load and zero-texture fallback; verify with missing-file case |
| Library frames mis-scheduled | Library is static: input-activity/screen-change/toast busy windows cover it; verify idle 1 fps and active ~60 fps with `playos-dev profile`; add a busy predicate only if animation is introduced |
| Scope leaks into real library/store or legacy removal | Provider seam is placeholder-only here; legacy Media Bar untouched until S71 |
| Home recent list behavior changes | Preserve sort/limit/tile kinds; add `home_model` tests matching existing code |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (new files, ctest output, Ally screenshots,
  profile numbers).
- What was parked and why (`playos-memorymap/STATUS.md` must carry it too).
- What this changed in the specs.
