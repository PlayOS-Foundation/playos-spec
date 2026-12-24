# Sprint 70 — Shell Navigation, State and Parsing Hygiene

**Goal:** Remove the three structural hazards that make every new shell feature riskier than
it should be: navigation that bypasses the screen-switch helper, screen controller state split
between `struct playos_shell` and file-scope `g` structs, and hand-rolled JSON parsing duplicated
across the shell. Also close the known startup fd leak. Fixes `SHELL-02`, `SHELL-03`,
`SHELL-04` (remaining screens except an explicitly deferred Network state move), `SHELL-06`
from the shell issue register.

**Primary outcome:** every non-initial screen transition goes through
`shell_switch_screen()`, which owns the full-rate screen-change window, and `prev_screen` is
gone; Home/Library/Users/Gallery/About/Time controller state and the input remap state live in
plain-C structs owned by `struct playos_shell` with reset hooks (Network state is explicitly
deferred to Sprint 71); one host-tested tolerant `json_util` replaces every shell JSON reader
(trusted events, boot.json, network scan/status, manifest, profiles, time status, settings);
the gamepad fallback fd is closed; host suites cover the parser and state resets; navigation
and JSON-driven flows pass on QEMU and the Ally.

**Status:** ✅ Done (2026-12-19; evidence in `playos-memorymap/STATUS.md` §Sprints).

**Sequencing:** Depends on [Sprint 68](Sprint-68.md) and [Sprint 69](Sprint-69.md) (shared kit
and `SCREEN_LIBRARY` already add the new screen/route). Gates
[Sprint 71](Sprint-71.md) (migrating Network/System/Power to OpenXMB) and
[Sprint 72](Sprint-72.md). Touches `playos-shell`, `playos-spec`, `playos-memorymap`;
`playos-refdistro` for verification/pins. No platform API, compositor, init, runtime or raylib
backend changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-shell/include/shell.h`, `src/main.c` (loop, `shell_switch_screen`,
screen switches, event parsing), `src/input.c` (`find_gamepad_device`, drain/process),
`src/screen_home.c`, `src/screen_users.c`, `src/screen_library_view.c` (from S69),
`src/screen_gallery.c`, `src/screen_about.c`, `src/screen_time.c`, `src/screen_network.c`,
`src/screen_library.c`, `src/settings.c`, `src/screen_installer.c`, `src/screen_settings.c`,
`src/screen_game_detail.c`, and memory-map `MODULES/shell/issues.md` (SHELL-02/03/04/06).

### State of the world (verified 2026-12-19, after Sprint 69 in `playos-shell`)

- **Navigation drift (`SHELL-02`):** `struct playos_shell` has both `previous_screen`
  (`include/shell.h:84`, set only by `shell_switch_screen`) and `prev_screen`
  (`include/shell.h:162`, used in the main loop at `main.c:1658-1660` to set
  `screen_change_until`). `shell_switch_screen` is at `main.c:1011` and currently only sets
  `previous_screen`/`current_screen` and calls `_enter` — it does **not** set
  `screen_change_until`. Direct `s->current_screen = ...` writes remain in
  `screen_settings.c:423`, `screen_game_detail.c:122`, `screen_installer.c:249,297,354,380`
  (each followed by a manual `screen_*_enter(s)` call). `main.c:1201,1204` set the initial
  `SCREEN_HOME`/early `SCREEN_RECOVERY` defaults before settings/window init (documented
  initialization exception). `screen_home.c:662` relies on `previous_screen == SCREEN_LIBRARY`
  to restore the Home Library tile on back from S69; keep `previous_screen`.
- **State ownership (`SHELL-04`):** file-scope mutable controller state after S69:
  - `screen_home.c:43-58` `static struct { list/count, tile/tile_pos/scroll, focus/sub/nav,
    legacy, play times, meta_game, initialized } g;`
  - `screen_library_view.c:25-29` `static struct { int filter; int cursor; } g;` and
    `static int s_pending_filter;` (set by Home quick cards / tile before entering).
  - `screen_users.c:68-116` `struct user_entry` + `static struct { struct user_entry *users;
    count/cap; active; cursor/pos; mode; cursors; pending_*; target_*; OSK fields; message } g;`
    — note `screen_users_enter` currently does `memset(&g,0,sizeof(g))` **without freeing the
    previous `g.users`**, so the move must fix that leak via reset.
  - `screen_gallery.c:34,36-83` `static char g_gallery_dir[360]` + `struct gallery_state g`
    (entries[512], cursor/view/scope/albums/modal/OSK/message) **plus GPU texture handles**
    `Texture2D thumb[6]`, `thumb_ok[6]`, `thumb_page`, `Texture2D full`, `full_ok`,
    `full_index` in the same struct.
  - `screen_about.c:25-34` `static struct { version/spec/shell/model/os/kernel/free_mb/
    total_mb } g;` (read-only cache filled on enter).
  - `screen_time.c:48-65` `static struct { sel/synced/source/status/zone/busy/poll_next/
    polls/editing/field/edit(struct tm)/picking/pick_sel/pick_top } g;`.
  - `screen_network.c:52-93` `static struct { ap[32]/count/cursor/top/scanning/have_scanned/
    next_scan/state/ssid/ip/lan_ip/next_status/kb_open/osk_req/pass/pass_len/message*/
    attempt_*/visible } g;` + `g_scan_pid`/`g_scan_fd`/`g_scan_buf`/`g_scan_len` (`:223-226`),
    accessed through the parameterless `net_*` API (`shell.h` ~400-430). **Decision: defer
    this state move to Sprint 71**, which rebuilds the Network screen and can thread
    `struct playos_shell *` through the net API once; do not partially convert it here.
  - `input.c:120-121` `static struct playos_db_remap g_db_remap; static int g_db_from;` used by
    functions that already receive `struct playos_shell *s` (`shell_input_detect_face_swap`,
    `shell_input_read_trigger_calibration`, `shell_input_process_event`,
    `shell_input_drain_fd`); move into owned input state.
  - Excluded process/resource caches (remain module-local with reset/unload APIs, documented):
    `main.c` audio `Sound`/`g_audio_*`/`g_shot_thumb`/`g_shell`, `render_util.c` fonts/shader,
    `shell_icons.c` textures, `screen_library.c` `s_game_icons`, `xmb_ui.c` glow texture,
    `cover_registry.c` slots, `screen_gallery.c` GPU textures (split into a local resource
    cache).
- **JSON parsing (`SHELL-03`):** separate hand-rolled readers exist in **six** files:
  - `main.c:63-95` (`json_int_field`/`json_ll_field`/`json_str_field` over trusted-event JSON)
    and `main.c:905-943` `shell_parse_boot_json_string` plus brace-based slot object extraction
    in `shell_refresh_boot_slot`, and `main.c:513` `strstr(buf,"\"synced\":true")` in
    `shell_clock_is_approximate`.
  - `screen_network.c:110-215` (`json_bool_field`/`json_str`/`json_int` + manual
    `parse_networks` array/object scan).
  - `screen_library.c:30-110` (`json_get_string`/`json_get_int` for manifests; string helper
    returns character count, int helper returns 1/0).
  - `screen_users.c:157-337` a full profile JSON scanner (`json_parse_string`,
    `json_find_string`, `json_skip_value`, `json_parse_profile_object`) + `"profiles"` array
    scan; used for profile replies and the `Last profiles` JSON body.
  - `screen_time.c:70-125` (`json_str`/`json_bool_field`/`json_ll` over the time status file).
  - `settings.c:150-245` (`find_value`, `json_string`, `json_bool`, `json_int`,
    `json_version_ok`, and `json_favorites` array-of-strings scan).
  Tolerance differs (spaces before colon, escapes, boolean handling); e.g. network/status
  helpers reject `"key" : "value"` while settings/library accept it.
- **Fd leak (`SHELL-06`):** `find_gamepad_device()` (`src/input.c:212-300`) opens a fallback
  `best_fd` during the `/dev/input/event*` scan; if a later preferred pad is found it returns
  that fd at `:264-268` without closing `best_fd`. `find_named_gamepad()` itself closes
  non-matches correctly.
- **Loop/pacing:** `main.c:1256-1257` enables frame pacing (`platform_playos_set_frame_pacing(1,
  60.0); SetTargetFPS(0)`); idle/suspended block in `shell_wait_for_events` (`main.c:386`);
  `screen_change_until` uses `PLAYOS_SCREEN_CHANGE_FULL_RATE_S 0.7` (`shell.h:22`). Preserve
  idle 1 fps/0% CPU and active ~60 fps (verified on Ally 2026-12-19).
- **Tests:** 14 suites post-S69: `library_view theme timezone settings gallery update_flow
  shader_compat layout_math xmb_layout library_model home_model hud_model icons perf_stats`.
  S70 adds `json_util` and `shell_state` -> 16 total. Pure tests link no Raylib; follow
  `test_layout_math.c`/`test_xmb_layout.c`/`test_library_model.c`; `test_hud_model.c` shows
  including `${PLAYOS_INCLUDE_DIR}` when a header needs playos types. CMake test targets live
  in the `BUILD_TESTS` block; add both to the `-UNDEBUG` foreach list.

### Gotchas that will cost hours

- **State reset semantics differ per screen — do not blanket-reset on `_enter`.**
  - `shell_users_state_reset` must `free(st->users)` then zero (fixes the current enter leak);
    call it at the start of `screen_users_enter` before `users_load`, and use the same free in
    `users_clear` (do not double-free).
  - `shell_home_state_reset` zeros Home state for explicit resets/tests only; `screen_home_enter`
    must keep its existing preservation behavior (tile/nav/initialized + S69
    `previous_screen == SCREEN_LIBRARY` restore) instead of resetting every enter.
  - `shell_library_view_state_reset` zeros filter/cursor/pending filter; `screen_library_view_enter`
    keeps consuming the pending filter set by Home quick cards and resets cursor to 0.
  - `shell_gallery_state_reset` zeros only plain state (`entries/scope/albums/modal/OSK/message/
    dir`); GPU `thumb[]`/`full` handles move to a file-local `gallery_resources` in
    `screen_gallery.c` and are unloaded/reset by the existing `unload_thumbs`/`unload_full`.
    `screen_gallery_enter` order: unload textures, reset state, set profile screenshots dir
    (fallback `/data/screenshots`), mark resource pages empty, refresh albums/rescan/load.
  - `shell_about_state_reset` and `shell_time_state_reset` zero their plain structs; `about_collect`
    and `screen_time_enter` keep their existing field initialization.
  - `shell_input_state_reset` zeros remap/db_from; `shell_input_detect_face_swap` continues to
    install the default remap and set db_from before use.
- **State header stays plain C:** `include/shell_screen_state.h` includes `<stdbool.h>`,
  `<time.h>`, `gallery_scan.h`, `gamepad_db.h`, `playos/playos_input.h` (for
  `PLAYOS_TEXT_MAX`), and defines `struct user_entry` + the `shell_*_state` structs. It must
  not include `raylib.h` or `shell.h`. Reset implementations go in `src/shell_screen_state.c`
  (free/memset only), embedded in `struct playos_shell` as named fields
  (`home`, `library_view`, `users`, `gallery`, `about`, `time`, `input`).
- **Network state is deferred, not forgotten:** leave `screen_network.c` globals and the
  parameterless `net_*` API untouched in S70; record the deferral in the Result/memory map as
  a Sprint 71 task so there are not two patterns claimed as fixed.
- **JSON helper is one tolerant scanner, not a full DOM and not strict JSON.** Required API and
  semantics are locked in Design; malformed/truncated input must not read past NUL or output
  buffers. Preserve each caller's fallback: main event fields use defaults; network defaults
  to empty/false; library treats empty string as missing (old `json_get_string` returned 0
  chars); settings expects 0/-1 style internally but can wrap `json_util` results; time defaults
  to false/0; profile parser keeps ignoring unknown fields and stops on malformed entries.
- **`shell_switch_screen` must refresh elapsed time before setting the change window.** Startup
  calls happen after `start_time` is set but before the main loop updates `elapsed_time`; if
  the helper used the stale 0, the first frame would lose the 0.7 s full-rate window that old
  `prev_screen`-based detection provided. In the helper compute `elapsed` from
  `CLOCK_MONOTONIC - start_time` (when `start_time` is set) before
  `screen_change_until = elapsed + PLAYOS_SCREEN_CHANGE_FULL_RATE_S`, or set a pending flag
  consumed on the first loop; remove the old `prev_screen` block from main.
- **Initial `current_screen` setup:** `main.c:1201,1204` (default HOME + early recovery before
  settings/window init) are the only allowed direct writes besides `shell_switch_screen`;
  document that grep exemption. Every other write (`screen_settings`, `screen_game_detail`,
  `screen_installer`) calls `shell_switch_screen` (which invokes `_enter`, so remove the
  following manual `screen_*_enter` calls to avoid double-enter).
- **`previous_screen` is still used** by S69 Home Library-back restore; keep it. `shell_switch_screen`
  ordering remains: save `previous_screen = current_screen`, set new `current_screen`, update
  change window, call `_enter`.
- **Fd fix:** close `best_fd` before returning a later preferred `fd` (and verify no other
  return path leaks; keep `find_named_gamepad` behavior/logs). Do not change virtual-pad
  preference.
- **Loop/pacing:** do not reintroduce `usleep` polling, do not call `SetTargetFPS(60)`, do not
  remove the frame-callback timeout fallback.
- **Tests/CMake:** `json_util` and `shell_state` tests are pure; add `shell_screen_state.c` to
  `SHELL_SOURCES`, both tests to the `BUILD_TESTS` `-UNDEBUG` list, and include
  `${PLAYOS_INCLUDE_DIR}` for the state test if needed. Keep `-Wall -Wextra` zero new warnings
  in touched/new files.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 70 — Shell Navigation, State and Parsing Hygiene.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-70.md,
playos-shell/{include/shell.h,src/main.c,src/input.c,src/screen_home.c,src/screen_users.c,
src/screen_library_view.c,src/screen_gallery.c,src/screen_network.c,src/screen_library.c,
src/settings.c,src/screen_installer.c,src/screen_settings.c,src/screen_game_detail.c} and
playos-memorymap/MODULES/shell/issues.md (SHELL-02/03/04/06).

WORK ISOLATED: implement only in playos-shell (plus docs in playos-spec / playos-memorymap).
Close-out task S70-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: single shell_switch_screen navigation path owning the screen-change window with
prev_screen removed and only the documented main startup writes left; plain-C owned state for
home/library_view/users/gallery/about/time/input with reset hooks (Users frees old heap; Gallery
textures split into local resources; Network explicitly deferred to S71); one tolerant
host-tested json_util replacing all six readers (main events + boot.json + synced, network
fields/scan array, library manifest, users profile scanner/replies, time status, settings +
favorites); fallback gamepad fd closed; 16 ctest suites green; QEMU/Ally navigation and
JSON-driven flow smoke; idle/active perf non-regression.

FIRST ACTIONS: git status/log; read files; add json_util + tests and migrate all six readers;
move navigation helper/window and remove direct assignments/prev_screen; add
shell_screen_state.h/.c + tests and migrate Home/Library/Users/Gallery/About/Time/input state
(defer network); fix fd; build/ctest; deploy and run navigation + JSON-flow smoke on Ally;
update docs/evidence.
```

---

## Decisions locked

1. **One navigation function:** `shell_switch_screen(struct playos_shell *s,
   enum playos_screen screen)` is the only writer of `current_screen` except `main.c`'s
   documented early defaults (`:1201` HOME, `:1204` early recovery before settings/window).
   It saves `previous_screen`, sets `current_screen`, computes current elapsed time from
   `start_time` when available and sets `screen_change_until = elapsed +
   PLAYOS_SCREEN_CHANGE_FULL_RATE_S`, then calls the target `_enter`. Delete `prev_screen` from
   `struct playos_shell` and the main loop's screen-change block (`main.c:1658-1660`). Replace
   direct writes + manual `_enter` calls in `screen_settings.c:423`, `screen_game_detail.c:122`
   and `screen_installer.c:249,297,354,380` with `shell_switch_screen` only. Keep
   `previous_screen` (S69 Home uses it) and preserve back-navigation semantics.
2. **Owned plain-C screen state:** add `include/shell_screen_state.h` (plain C; includes
   `gallery_scan.h`, `gamepad_db.h`, `playos/playos_input.h`, `<time.h>`, `<stdbool.h>`; no
   `raylib.h`/`shell.h`) defining `struct user_entry` and:
   - `shell_home_state` (list[64]/count, tile, tile_pos, scroll, scroll_target, focus, sub,
     nav, legacy, play_seconds, last_epoch, meta_game, initialized),
   - `shell_library_view_state` (filter, cursor, pending_filter; set through
    `screen_library_view_set_filter(struct playos_shell *s, int filter)`),
   - `shell_users_state` (users pointer/count/cap, active, cursor/pos, mode, manage/delete/
     power/color cursors, pending_create/name, target id/name/color, OSK open/purpose/text,
     message/message_until),
   - `shell_gallery_state` (entries[GALLERY_MAX], count, cursor, truncated, viewing, scope,
     albums[GALLERY_MAX_ALBUMS][GALLERY_ALBUM_NAME_MAX], album_count, modal, album/move cursor,
     album_target, confirm_kind, OSK open/purpose/then_move/text, message/message_until,
     dir[360]; **no Texture2D fields**),
   - `shell_about_state` (version/spec/shell/model/os/kernel/free_mb/total_mb),
   - `shell_time_state` (sel/synced/source/status/zone/busy/poll_next/polls/editing/field/edit
     `struct tm`/picking/pick_sel/pick_top),
   - `shell_input_state` (`struct playos_db_remap db_remap; int db_from;`).
   Add `src/shell_screen_state.c` reset functions (`shell_home_state_reset`,
   `shell_library_view_state_reset`, `shell_users_state_reset` freeing `users` first,
   `shell_gallery_state_reset`, `shell_about_state_reset`, `shell_time_state_reset`,
   `shell_input_state_reset`) and embed the structs in `struct playos_shell` (`include/shell.h`
   includes `shell_screen_state.h`). Remove the corresponding file-scope state from
   home/library_view/users/gallery/about/time/input; Gallery GPU handles move to a local
   `gallery_resources` struct in `screen_gallery.c` with existing unload/reset hooks. Network
   state (`screen_network.c` `g`/scan globals/`net_*`) is explicitly deferred to Sprint 71.
   Process/resource caches in main/render_util/shell_icons/screen_library/xmb_ui/cover_registry
   stay module-local and are documented in architecture/memory map.
3. **One tolerant JSON utility:** add `src/json_util.c/.h` (pure C99, bounded, no new
   dependency) with:
   ```c
   int json_util_get_string(const char *json, const char *key, char *out, size_t outsz);
   int json_util_get_int(const char *json, const char *key, int *out);
   int json_util_get_ll(const char *json, const char *key, long long *out);
   int json_util_get_bool(const char *json, const char *key, int *out);
   int json_util_get_object(const char *json, const char *key, char *out, size_t outsz);
   int json_util_get_array_object(const char *json, const char *key, int index,
                                  char *out, size_t outsz);
   int json_util_get_array_string(const char *json, const char *key, int index,
                                  char *out, size_t outsz);
   ```
   All return `1` when found and parsed/copied, `0` when absent/malformed/out of range/too
   small for object/array output; strings truncate safely with NUL; objects/arrays are
   extracted with depth/string-aware scanning (braces/brackets inside quoted strings ignored,
   max depth e.g. 32); whitespace around key colon and values is tolerated; escapes
   `\" \\ \n \t \r` decoded in strings; int/ll range-checked (`ERANGE`/INT bounds -> 0);
   bool accepts `true`/`false`. Migrate **all six** reader families: `main.c` (event fields,
   `shell_parse_boot_json_string` → get_string, boot slot object → get_object, `"synced":true`
   check → get_bool), `screen_network.c` (fields + get_array_object loop for networks),
   `screen_library.c` (manifest strings/ints, empty string = missing), `screen_users.c`
   (replace the full profile scanner + `json_find_string`; get_string for replies, get_array_object
   loop for profiles + get_string/get_ll per object), `screen_time.c` (status string/bool/ll),
   and `settings.c` (`find_value`/json_* replaced; `json_favorites` via get_array_string loop,
   `json_version_ok` via get_int). Keep each caller's fallback behavior and update/del item
   tests (`test_settings`). Add `tests/test_json_util.c` (pure) covering all helpers, whitespace,
   escapes, arrays/objects with nested braces and quoted delimiters, absent/truncated/malformed,
   overflow, buffer-size edges and NULL arguments.
4. **Fd hygiene:** in `find_gamepad_device()` close `best_fd` before returning a later
   preferred `fd` (and audit all scan paths); keep virtual-pad preference and log messages
   unchanged; verify static review + device boot log/open-fd check.
5. **Behavior preservation:** no visible navigation/flow/text changes in this sprint; JSON
   callers keep their existing missing/malformed fallbacks; pacing/idle policy and the
   screen-change full-rate window behavior stay intact; startup `SCREEN_HOME`/early recovery
   defaults remain.
6. **Scope boundary:** no new UI screens or icons; Network/System/Power OpenXMB migration and
   Network state ownership stay in Sprint 71; classic token convergence in Sprint 72; no
   Raylib/backend/platform API/compositor/init/runtime changes.

## Design

### Navigation helper

```c
static void
shell_refresh_elapsed(struct playos_shell *s)
{
    struct timespec now;
    if (s->start_time.tv_sec == 0 && s->start_time.tv_nsec == 0)
        return;
    clock_gettime(CLOCK_MONOTONIC, &now);
    s->elapsed_time = (now.tv_sec - s->start_time.tv_sec)
                    + (now.tv_nsec - s->start_time.tv_nsec) / 1e9;
}

void shell_switch_screen(struct playos_shell *s, enum playos_screen screen)
{
    shell_refresh_elapsed(s);
    s->previous_screen = s->current_screen;
    s->current_screen = screen;
    s->screen_change_until = s->elapsed_time + PLAYOS_SCREEN_CHANGE_FULL_RATE_S;
    switch (screen) { /* existing screen_NAME_enter(s) arms */ }
}
```

Remove `prev_screen` and the main loop's `if (s->prev_screen != ...)` block; busy still
checks `s->elapsed_time < s->screen_change_until`. Keep early main defaults at `:1201,1204`.

### State header and reset hooks

```c
/* include/shell_screen_state.h — plain C only (no raylib.h / shell.h) */
#include <stdbool.h>
#include <time.h>
#include "gallery_scan.h"
#include "gamepad_db.h"
#include "playos/playos_input.h"

#define SHELL_GALLERY_MAX 512
#define SHELL_GALLERY_PER_PAGE 6
#define SHELL_GALLERY_MAX_ALBUMS 64

struct user_entry { char id[33]; char name[65]; char color[16];
                    long long created_at, last_active_at; };
struct shell_home_state { int list[64]; int count; int tile; float tile_pos;
                          float scroll, scroll_target; int focus, sub, nav,
                          legacy; long play_seconds, last_epoch; int meta_game;
                          bool initialized; };
/* shell_library_view_state, shell_users_state, shell_gallery_state,
   shell_about_state, shell_time_state, shell_input_state as listed above */
```

`src/shell_screen_state.c` implements the seven reset functions (`memset` + `free(users)` in
users reset); `include/shell.h` includes `shell_screen_state.h` and `struct playos_shell`
embeds `home`, `library_view`, `users`, `gallery`, `about`, `time`, `input`. Screen files use
`&s->home` / local `struct shell_*_state *st = &s->…`; Gallery texture handles stay in a
file-local `gallery_resources`; no `Texture2D` enters the header. `tests/test_shell_state.c`
links `shell_screen_state.c` (+ `${PLAYOS_INCLUDE_DIR}`) and verifies zeroing, users pointer
free/NULL, and that resets do not touch unrelated fields.

### JSON utility contract

- Member lookup skips insignificant whitespace (` `, `	`, `
`, `
`) around `:` and values,
  matches the requested key, and parses the value at the top level of the supplied text
  (string-aware scanning; escaped quotes/backslashes handled).
- `json_util_get_string`: returns 1 and NUL-terminated output (truncates silently if `outsz`
  is smaller than value; `outsz == 0` invalid). Empty string is a valid found value; callers
  that need non-empty (manifest id/name/version/...) check `out[0]`.
- `json_util_get_int` / `_ll`: parse signed base-10 with `strtol`/`strtoll`, skip whitespace,
  reject overflow; `json_util_get_bool`: `true`/`false` only.
- `json_util_get_object`: finds key, expects `{`, copies the balanced object text (ignoring
  braces inside quoted strings; max depth 32) into `out`; returns 0 if not an object or too big.
- `json_util_get_array_object` / `_get_array_string`: find key, expect `[`, iterate elements
  with whitespace/comma handling, copy the `index`-th object (balanced, string-aware) or
  unescaped string; return 0 past the end / wrong type / malformed / too big.
- Caller mapping: main event defaults unchanged; boot slot reads `active_slot` then
  `get_object(slot_name)`; `synced` uses bool helper; network scan loops
  `get_array_object(json,"networks",i,...)` until 0; library manifest uses get_string/int with
  empty-as-missing; users profiles loop `get_array_object(buf,"profiles",i,...)`, fields via
  get_string/ll, malformed/absent fields follow current skip/stop behavior; time status fields
  default false/0; settings favorites loop `get_array_string` up to capacity and `v` check via
  get_int. Delete all old static JSON helpers after migration.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | `json_util.c/.h` + `tests/test_json_util.c`; `include/shell_screen_state.h` + `src/shell_screen_state.c` + `tests/test_shell_state.c`; refactor `main.c` navigation/window/JSON/boot, `screen_{home,library_view,users,gallery,about,time}.c` state ownership, `screen_{network,library,time}.c`/`users.c`/`settings.c` JSON migration, `screen_{settings,game_detail,installer}.c` transitions, `input.c` remap state + fd close; `CMakeLists.txt`; remove old helpers |
| `playos-spec` | this sprint; Result at close-out; update shell spec notes if navigation/state rules referenced |
| `playos-refdistro` | target package rebuild/verification and pins at close-out; no source change expected |
| `playos-memorymap` | close-out: `MODULES/shell/{architecture,devquality,issues}.md` (SHELL-02/03/04/06), STATUS |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S70-T1 | Add `src/json_util.c/.h` + `tests/test_json_util.c` (all helpers/edge cases); migrate main events+boot+synced, network fields/scan array, library manifest, users replies/profile scan, time status, settings+favorites; delete old helpers; keep fallbacks; register test | `playos-shell` | not started |
| S70-T2 | Move screen-change window into `shell_switch_screen` with elapsed refresh; delete `prev_screen` and main block; replace direct `current_screen` writes + manual `_enter` calls in settings/game_detail/installer; keep early main defaults + previous_screen behavior | `playos-shell` | not started |
| S70-T3 | Add `include/shell_screen_state.h` + `src/shell_screen_state.c` + `tests/test_shell_state.c`; embed owned state in `playos_shell`; migrate home/library_view/users(free-on-reset)/gallery(split texture resources)/about/time/input remap to owned state; reset hooks; document Network deferral to S71 and resource caches | `playos-shell` | not started |
| S70-T4 | Close fallback `best_fd` before returning a preferred gamepad fd; audit find_named_gamepad/find_gamepad_device return paths; record static/device verification | `playos-shell` | not started |
| S70-T5 | Build/ctest (16 suites); rebuild/deploy to Ally + QEMU; verify navigation matrix (login/home/library/detail/settings/gallery/about/time/users/installer/recovery), profile switch/logout reset, JSON-driven network/manifest/settings/time/update flows, fd count/logs, idle/active perf; update docs/AGENTS | `playos-shell`, `playos-refdistro` | not started |
| S70-T6 | Close-out: Result, pins, roadmap/SUMMARY status, memory-map pages, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. `grep` shows no `current_screen =` assignments outside `shell_switch_screen` and the two
   documented early `main()` defaults (`main.c:1201,1204`); `prev_screen` is removed from
   `struct playos_shell` and main; `shell_switch_screen` owns `screen_change_until` using a
   refreshed elapsed time; settings/game-detail/installer back transitions call it without a
   duplicate `_enter`; `previous_screen` and back semantics unchanged.
2. `include/shell_screen_state.h` + `src/shell_screen_state.c` define/implement reset hooks
   and `struct playos_shell` embeds `home`, `library_view`, `users`, `gallery`, `about`, `time`,
   `input`; no file-scope controller `g` structs remain in those seven screens/input; Gallery
   `Texture2D` handles live only in its local resource struct; `users_state_reset` frees old
   heap; screen enter/back/profile-switch behavior preserved; Network globals are explicitly
   documented as deferred to Sprint 71.
3. `json_util.c/.h` + `test_json_util` exists and all six reader families use it; no old JSON
   helper functions remain in main/network/library/users/time/settings; tests cover every
   helper, whitespace, escapes, nested objects/arrays, quoted braces/brackets, absent/
   truncated/malformed, overflow, buffer edges/NULL; `test_settings` and prior suites pass.
4. Fallback gamepad fd is closed before returning a preferred fd; every scan path audited;
   virtual-pad preference/logs unchanged; static review + device evidence recorded.
5. All 16 host suites pass (14 prior + `json_util` + `shell_state`) with zero new warnings in
   touched/new files; QEMU/device smoke covers every screen and back path, JSON-driven flows
   (Wi-Fi scan display, manifest load, profile list/switch/logout, settings load/save, time
   status, update events) behave; idle 1 fps/0% CPU and active ~60 fps unchanged on Ally.
6. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped; memory map pages updated
   (SHELL-02/03/04/06, Network state deferral noted).

---

## Test Strategy

- **Host (`ctest`):** new `json_util` parser suite and `shell_state` reset suite (16 total);
  existing settings/update/library view/gallery/hud/etc suites; pure tests compile without
  Raylib/GL; build with `-Wall -Wextra`, zero new warnings in touched/new files.
- **QEMU:** boot dev image, check startup to picker, sign-in, Home→Library→back, settings,
  gallery, users; feed malformed/space-formatted JSON in settings/manifest fixtures to prove
  tolerance; no perf assertion beyond booting.
- **On device (ROG Ally):** virtual-pad navigation matrix across every screen/back path;
  profile add/switch/logout reset; network scan/connect (existing AP) parsing; manifest list;
  settings reload; idle/active profile non-regression; physical controller restored.

---

## Risks

| Risk | Mitigation |
|---|---|
| State move changes reset behavior (users heap, selection) | Explicit reset hooks + tests; verify profile switch/logout and Home tile restore on device |
| JSON tolerance changes alter flow outcomes | Preserve caller fallbacks; add edge-case tests; verify network/manifest/settings on device |
| `net_*` threading expands scope | Decide deferral explicitly to S71 if needed; document in Result; do not mix partial conversions |
| Direct assignment missed somewhere | grep check + full navigation matrix; no compiler warning hides it |
| Navigation helper timing changes busy/idle | Use existing `screen_change_until` semantics; profile idle/active after deploy |
| Touching many files regresses build on target | Incremental commits per task; host build/ctest after each; target rebuild before deploy |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (grep checks, ctest output, QEMU/Ally
  navigation logs, profile numbers).
- What was parked and why (`playos-memorymap/STATUS.md` must carry it too).
- What this changed in the specs.
