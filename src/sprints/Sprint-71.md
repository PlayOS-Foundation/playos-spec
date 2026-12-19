# Sprint 71 — OpenXMB Network, System and Power Panels; Retire Legacy Media Bar

**Goal:** Replace the classic Media Bar's remaining live role — the hidden
`s->home.legacy` mode reached from Home's Network pill and used for Network/System/Power —
with first-class OpenXMB screens built on the Sprint 68–70 kit/navigation/state foundations.
Preserve every capability (Wi-Fi scan/connect/disconnect/forget, update/install/about/time/
gallery/user/logout actions, power sleep/restart/off confirmations), retire the Media Bar
presentation path and its hidden mode, and finish the Sprint 70 deferral by moving the Wi-Fi
controller state out of `screen_network.c` into `struct playos_shell`. Then the shell has one UI
family at the navigation layer and one ownership pattern for screen/controller state.

**Primary outcome:** `SCREEN_NETWORK` and `SCREEN_SYSTEM` (System actions + Power group) are
OpenXMB screens reachable from Home (Network top-nav pill; Y Options) with full feature parity.
`shell_home_state.legacy`, `screen_home_enter_legacy`, `media_bar_update/draw` routing,
`media_bar.c`, `media_bar_background.c`, `media_bar_theme.c/.h`, `media_bar.h` and
`struct media_bar_state` are gone. Theme storage lives in `shell_theme.c/.h` with
`SHELL_THEME_SLOT_*` constants, the shared backdrop in `shell_background.c/.h`. Network state
lives in `s->network` (`shell_network_state`) with the `net_*` API taking
`struct playos_shell *`; the unused embedded Wi-Fi panel functions are removed. Network/System/
Power flows are verified on QEMU and the Ally; idle/active performance is unchanged.

**Status:** 🟡 Specified (2026-12-19) — implementation not started. Readiness-reviewed
2026-12-19 against the post-Sprint-70 `playos-shell` tree.

**Sequencing:** Depends on [Sprint 68](Sprint-68.md) (kit), [Sprint 69](Sprint-69.md)
(screen split/models) and [Sprint 70](Sprint-70.md) (navigation/state/JSON hygiene). Gates
[Sprint 72](Sprint-72.md) (classic convergence and deleting remaining Media Bar token/asset
use). Touches `playos-shell`, `playos-spec`, `playos-memorymap`; `playos-refdistro` for
package/image verification and pins. No changes to `playos-platform-api`, `playos-compositor`,
`playos-init`, `playos-runtime`, `playos-tools`, or the raylib backend.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint; `playos-shell/include/shell.h` and
`include/shell_screen_state.h`; `src/screen_home.c` (enter/update/draw/footer);
`src/media_bar.c`, `src/media_bar.h`, `src/media_bar_background.c`, `src/media_bar_theme.c/.h`;
`src/screen_network.c`; `src/screen_system.c`; `src/screen_library.c` (`library_view_rebuild`);
`src/screen_users.c` (sign-in reset); `src/screen_settings.c` (tabs); `src/shell_hud.c`,
`src/shell_icons.c`, `src/icon_registry.c`; `src/main.c` (switches/debug/busy/HUD);
`CMakeLists.txt`; `tests/{test_theme,test_settings,test_icons,test_shell_state}.c`; and
memory-map `MODULES/shell/{architecture,restructure,issues}.md` (SHELL-11, SHELL-09/12
context).

### State of the world (verified 2026-12-19 after Sprint 70; grep symbols if lines shifted)

- **Legacy Media Bar today:**
  - `include/shell.h:15` includes `media_bar.h`; `shell.h:99` embeds
    `struct media_bar_state media_bar`. `shell_home_state` in
    `include/shell_screen_state.h` still has `int legacy;` (`s->home.legacy` replaced the old
    `g.legacy` in S70).
  - `screen_home.c`: `screen_home_enter()` at 629; `screen_home_enter_legacy()` at 673-678;
    `screen_home_hud_owns()` at 681 returns `!s->home.legacy`; `screen_home_busy()` at 688;
    update legacy branch at 710-716 routes to `media_bar_update(s)`; top-nav Network pill at
    824-827 does `s->home.legacy = 1; media_bar_enter(s, MEDIA_BAR_NETWORK)`; draw legacy branch
    at 848-852 routes to `media_bar_draw(s)`. Home focus 0/NORTH currently opens Settings
    (784-788); focus 1/2 have no NORTH handler. Footer is
    `xmb_draw_home_footer(s, u, "Select", "Options", "Switch Game")` at 963 (X Search, A Select,
    B Back, Y Options, L1/R1 Switch Game are hardwired in `xmb_ui.c:463-505`).
  - `screen_users.c:226-228` resets `s->media_bar.category/item/initialized` on sign-in;
    `screen_library.c:511` writes `s->media_bar.item` in `library_view_rebuild()`.
  - `media_bar.c`: categories Games/Settings/Network/System/Power; `activate()` calls
    `screen_system_activate(s, item)` and `screen_power_activate(s, item)`; `item_text()` has
    exact System labels (10): `Check for Update`, `Apply Update`, `Restart to Apply`,
    `Install PlayOS`, `Screenshot`, `About`, `Screenshots`, `Date & Time`, `Switch User`,
    `Log Out`; Power labels (3): `Sleep`, `Restart`, `Power Off`. It also owns the System/Power
    value strings (update-flow phases, install payload, screenshot toggle, profile name,
    battery percent). `media_bar_busy()` is in `main.c:1595`.
  - `main.c:1037-1045` debug override maps `network`/`system` by entering HOME then calling
    `screen_home_enter_legacy()`; switches at 930-943 / 1563-1572 / 1629-1638; HUD ownership at
    1641-1648; `net_link_tick()` at 1640; `main.c:806` still uses
    `const struct media_bar_theme *`.
- **Wi-Fi model (`screen_network.c`) and S70 deferral:**
  - File-scope mutable state is still present despite S70: `g` at lines 52-93 (`net_ap` array/
    count/cursor/top/scanning/have_scanned/next_scan/state/ssid/ip/lan_ip/next_status/kb_open/
    osk_req/pass/pass_len/message/last_message/message_at/message_error/attempt_*/
    visible`), scan child `g_scan_pid`/`g_scan_fd`/`g_scan_buf[16384]`/`g_scan_len` at 223-226,
    forget state `g_forget_pending`/`g_forget_deadline` (~820), and `static double next` in
    `net_link_tick()` (~1012). S70 explicitly deferred this move to S71.
  - The old embedded panel entry points `screen_network_enter/update/draw(x,y,...)` at
    510-798 and `screen_network_keyboard_open()` at 799 have **no callers** in the post-S70
    tree: Settings has five tabs (Display/Audio/Power/Input/Appearance, no Network tab) and
    Media Bar uses only the `net_*` API. They are dead presentation code and should be
    removed, not preserved.
  - `net_*` API lives at `shell.h:414-455` (parameterless except actions); callers are
    `media_bar.c` (deleted by this sprint), `shell_hud.c` (`net_state`/`net_ssid` at 127-128
    and 586-587), and `main.c:1640` (`net_link_tick()`). `net_cursor`/`net_cursor_set` are used
    only by `media_bar.c`. OSK commit in `net_pass_poll()` uses `g.cursor` and
    `g.ap[g.cursor]`; if a rescan reorders APs while the OSK is open it can connect the wrong
    network. Fix by saving the target AP with the passphrase request.
  - Media Bar Network column rows were: link state, APs, Rescan, Disconnect, optional
    `Forget <ssid>` when `net_current_saved()`; A on state/Rescan calls `net_rescan()`, A on
    Disconnect calls `net_disconnect()`, A on Forget calls `net_forget(net_ssid())` (two-press
    confirm via `net_forget_pending()`), A on an AP calls `net_cursor_set(i)` then
    `net_select(i)`.
- **System/Power actions (`screen_system.c`):** `screen_system_activate(s, item)` 0..9
  (update check/apply/restart confirm, install, screenshot toggle, about, screenshots,
  date/time, switch user, log out); `screen_power_activate(s, item)` 0..2 (activate item 0
  calls `playos_trusted_suspend`, 1/2 set `settings_power_cursor` and `power_confirm`);
  `screen_system_update_modal(s)` owns update restart confirm + update-flow modal + power
  confirm input; `screen_system_draw_modal(s)` draws them. `screen_system.c` includes
  `media_bar_theme.h` and uses `struct media_bar_theme` in its modal drawing. Update flow
  reducer (`update_flow.c`) is tested and unchanged. `shell_update_modal_visible()` is true for
  CHECKING/AVAILABLE/DOWNLOADING/STAGED/APPLYING/ERROR while `modal_open`; `APPLIED`/`IDLE`
  close it.
- **Home routes after S69:** top-nav pills Games/Media/Network/Settings (`xmb_draw_topbar`
  draws Games/Media/Network plus the Settings icon; `s->home.nav` 0..3). Games focuses tiles,
  Media opens `SCREEN_GALLERY`, Network enters legacy Media Bar, Settings opens
  `SCREEN_SETTINGS`. Y (NORTH) on Home focus 0 opens Settings; X/SELECT start search; B returns
  to the user picker (`users_from_switch = 1`); L1/R1 switch tiles. `screen_home_enter()`
  restores the Library tile when `previous_screen == SCREEN_LIBRARY` (644-646) and otherwise
  maps `selected_game_index` to a tile (647-655); that override must not undo Home selection
  on back from the new Network/System screens.
- **Background helper coupling:** `media_bar_background.c` defines
  `shell_background_static_draw(s)` (declared only in `media_bar.h:55`) and
  `media_bar_background_draw(s)` (declared in `media_bar.h:53`). Animated callers:
  `screen_about.c:129`, `screen_gallery.c:951`, `screen_game_detail.c:216`,
  `screen_settings.c:768`, `screen_time.c:409`. Static callers: `screen_installer.c:491`,
  `screen_recovery.c:436`. Move both to `shell_background.c/.h` before deleting Media Bar.
- **Theme/icon consumers:** `media_bar_theme.c/.h` owns palettes
  blue/dark/high-contrast/oled/midnight and auto/fixed accents; it includes `media_bar.h` for
  `MEDIA_BAR_GAMES/SETTINGS/NETWORK/SYSTEM/POWER` (0..4) in `media_bar_accent_rgb()`. Used by
  `main.c`, `settings.c`, `screen_home.c`, `screen_users.c`, `screen_settings.c`,
  `screen_gallery.c`, `screen_system.c`, `screen_game_detail.c`, `screen_about.c`,
  `screen_time.c`, `screen_recovery.c`, `screen_installer.c`, `shell_hud.c`, `shell_icons.c`,
  `ui_chrome.c`, `media_bar_background.c`, `media_bar.c`, plus tests. Consumers passing the
  category constants: `screen_recovery.c:508`, `screen_gallery.c:686`,
  `screen_settings.c:655,666,711,730,740` (SETTINGS), `screen_installer.c:390,561`,
  `screen_game_detail.c:214`, `shell_hud.c:292` (NETWORK). `media_bar_category_icon()` is
  declared in `media_bar_theme.h` but implemented in `shell_icons.c:276`; only `shell_hud.c`
  and legacy call sites use it. `icon_registry.c` maps categories 0..4 to the first five icons
  (same numeric order). `shell_icons.c:52-57` falls back to
  `assets/media_bar/icons/<name>.png` when an xmb icon PNG is missing.
- **Tests (16 suites):** `library_view theme timezone settings gallery update_flow
  shader_compat layout_math xmb_layout library_model home_model json_util shell_state
  hud_model icons perf_stats`. `test_theme.c`, `test_settings.c` and `test_icons.c` include
  `media_bar_theme.h` and `media_bar.h` and link `src/media_bar_theme.c`; `test_shell_state.c`
  tests the S70 owned-state resets. S71 extends `test_shell_state` for the two new states and
  updates the theme tests; suite count stays 16.
- **Loop/pacing:** idle 1 fps / blocked in `shell_wait_for_events`, active ~60 fps, suspended
  0% CPU; `screen_change_until` 0.7 s window owned by `shell_switch_screen()`; frame pacing is
  frame-callback based. Keep all of it.

### Gotchas that will cost hours

- **Feature parity is the acceptance.** Network: connection state/SSID/IP/LAN IP/message and
  error coloring, AP rows with signal bars/security/saved marker/cursor, scanning/no-scan/
  no-radio messaging, connect open/saved/secured via OSK with masked pass, disconnect, rescan,
  forget with two-press confirm; call `net_tick(s)` and `net_pass_poll(s)` every update and
  `net_link_tick(s)` stays called once per draw from `main.c`. System/Power: all 10
  `screen_system_activate` items + all 3 `screen_power_activate` items with the exact labels
  and current value strings; update modal/confirm progress and retry/dismiss; install payload
  check; switch/logout flows; power confirm/cancel without executing power in tests.
- **Remove dead Wi-Fi panel code, keep the model.** `screen_network.c` becomes the Wi-Fi model/
  action/OSK module consumed by `screen_network_view.c` (and HUD/main accessors). Delete
  `screen_network_enter/update/draw` and `screen_network_keyboard_open` from `screen_network.c`
  and `shell.h`; do not carry a second presentation path forward. Keep the OSK
  `playos_input_request_text` / `playos_input_poll_text` flow and the attempt timeout/failure
  logic unchanged.
- **Network state move is not a blind `memset`.** `shell_network_state_reset()` zeroes the
  struct then sets `scan_pid = -1` and `scan_fd = -1`. `scan_poll()` treats `scan_pid <= 0` as
  no child, but an in-flight scan child/pipe still exists across screen changes. Add an
  internal cancel-before-reset helper (`net_enter(s)`): if `scan_pid > 0`, close `scan_fd`,
  `kill(scan_pid, SIGTERM)` and `waitpid(scan_pid, NULL, 0)` before resetting and starting a
  fresh scan; set `state` to `"off"`, start scan. Call it from
  `screen_network_view_enter()`; tests only exercise the pure reset sentinels.
- **OSK target AP:** store the requested AP in the network state (`pass_ap`, copied in
  `pass_request()`) instead of relying on `g.cursor`/`g.ap[g.cursor]` at commit time. A rescan
  while the OSK is open must not change which AP receives the passphrase. `net_select(s, idx)`
  may still record `n->cursor = idx` for highlighting, but commit uses `n->pass_ap`.
- **System values ownership:** move the label/value logic out of `media_bar.c` before deleting
  it. Put `screen_system_item_count/label/value` and `screen_power_item_count/label/value` in
  `screen_system.c` (declared in `shell.h`) or in `screen_system_view.c` if kept static; no
  duplicate value strings. Keep exact current labels (`Sleep`, `Restart`, `Power Off`).
- **System modal ordering:** in `screen_system_view_update()` check
  `s->power_confirm || s->update_restart_confirm || shell_update_modal_visible(&s->update_flow)`
  first, call `screen_system_update_modal(s)` and return; while a modal is up the list must not
  move or activate. Do not close the screen while the update modal is visible. Draw the grid
  first, then `screen_system_draw_modal(s)`.
- **Power actions are destructive.** Automated tests stop at modal open/cancel; a real power
  action is manual/parked and must not leave the Ally unreachable. Never call
  `playos_trusted_suspend/reboot/shutdown` from tests. `screen_system_activate(0)` and update
  IPC calls should only run in interactive/QEMU flows where safe.
- **Theme rename is mechanical but touches everything.** Replace `struct media_bar_theme` →
  `struct shell_theme`, `media_bar_theme_*` → `shell_theme_*`, `media_bar_accent_*` →
  `shell_accent_*`, `MEDIA_BAR_GAMES/SETTINGS/NETWORK/SYSTEM/POWER` →
  `SHELL_THEME_SLOT_*` with identical numeric values 0..4 (auto accent colors must not change).
  Move `media_bar_category_icon` out of the theme header into `shell_icons.h` as
  `shell_icons_draw_category_icon(int slot, ...)`; delete `assets/media_bar/icons/` only if the
  fallback in `shell_icons.c:52-57` is removed too — keep the fallback and assets for this
  sprint and document that choice.
- **Home back restoration:** `screen_home_enter()` must keep `tile`, `focus`, and `nav` when
  returning from `SCREEN_NETWORK`/`SCREEN_SYSTEM`; skip the `selected_game_index` tile mapping
  for those previous screens (keep the `SCREEN_LIBRARY` special case and keep the mapping for
  detail/other returns). Y Options on Home opens `SCREEN_SYSTEM` from any focus (move the
  handler before the focus branches); the Home footer labels stay accurate.
- **New screens own the top chrome.** Use `render_begin_frame(XMB_BG_DEEP...)`,
  `xmb_draw_home_backdrop(s,u)`, `xmb_draw_topbar(s,u,selected_nav)` (`2` on Network, `-1` on
  System), `xmb_font_scale`/faces and XMB tokens; no classic status bar. Set
  `screen_network_view_hud_owns()`/`screen_system_view_hud_owns()` to true and include them in
  `main.c`'s `hud_owned` expression. `xmb_draw_home_footer()` hardcodes X Search/Y/L1/R1, so
  add a generic `xmb_draw_hint_row()` helper in `xmb_ui.c/.h` (using
  `xmb_footer_measure_item`/`xmb_draw_footer_item`) for the new screens' hints:
  Network `A Select, B Back, Y Rescan, X Disconnect`; System `A Select, B Back`.
- **Keep idle cheap.** Network polling runs in `net_tick(s)` each loop; do not add a 60 fps
  busy flag for scanning/connecting (idle draws at 1 fps and input wakes immediately). The
  update flow/power/restart modals already keep full rate through existing `busy` terms.
- **Networking on QEMU/no-radio:** expect `net_state` off / empty AP list, message text and no
  crash; hardware Wi-Fi scan/connect/disconnect/forget verified on Ally with the existing AP.
- **Devd virtual pad codes:** `TR`/`TL` = R1/L1, `DPAD_*`; `input attach` then restart shell;
  destroy/restart on physical pad afterwards. Crash-loop can trip init's 5-restart limit.
- **Perf verification:** idle 1 fps / ~0 CPU, active ~60 fps, suspended 0 CPU; check with
  `playos-dev profile` before/after.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 71 — OpenXMB Network, System and Power Panels; Retire Legacy Media Bar.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-71.md,
playos-shell/{include/shell.h,include/shell_screen_state.h,src/screen_home.c,src/media_bar.c,
src/media_bar.h,src/media_bar_background.c,src/media_bar_theme.c/.h,src/screen_network.c,
src/screen_system.c,src/screen_library.c,src/screen_users.c,src/screen_settings.c,
src/shell_hud.c,src/shell_icons.c,src/icon_registry.c,src/main.c,CMakeLists.txt,tests/} and
memory-map MODULES/shell/{architecture,restructure,issues}.md.

WORK ISOLATED: implement only in playos-shell (plus docs in playos-spec / playos-memorymap).
Close-out task S71-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: new OpenXMB SCREEN_NETWORK and SCREEN_SYSTEM (10 System + 3 Power rows) using the
S68 kit and existing net_*/screen_system_*/screen_power_* logic; Home wired (Network pill ->
SCREEN_NETWORK, Y -> SCREEN_SYSTEM) with preserved Home tile/focus/nav on B; generic OpenXMB
hint row; Network state moved to s->network with parameterless net_* API converted to take
struct playos_shell * and dead embedded Wi-Fi panel functions removed; media_bar_theme renamed
shell_theme with SHELL_THEME_SLOT_* and background moved to shell_background; g.legacy/
s->home.legacy, screen_home_enter_legacy, media_bar.c, media_bar_background.c, media_bar.h and
struct media_bar_state deleted; main busy/debug/HUD/switches updated; CMake/tests updated;
16 ctest suites green; QEMU and Ally verification; idle/active perf unchanged.

FIRST ACTIONS: git status/log; read files; rename theme and move background/category icon;
add shell_network_state and convert net_* API + remove dead panel; add the two OpenXMB screens
and shared hint row; wire Home/main/debug; delete legacy Media Bar files and fields; build and
ctest; deploy and verify Network/System/Power on Ally (and QEMU if available); update docs.
```

---

## Decisions locked

1. **Two explicit OpenXMB screens; dead panel removed.** Add `SCREEN_NETWORK` and
   `SCREEN_SYSTEM` to `enum playos_screen`. New `screen_network_view.c/.h` (enter/update/draw/
   hud_owns) renders the OpenXMB Network screen over the existing Wi-Fi model/OSK logic; new
   `screen_system_view.c/.h` renders the OpenXMB System screen with a **System** group (10
   items) and a **Power** group (3 items), reusing `screen_system_activate`,
   `screen_power_activate`, `screen_system_update_modal/draw_modal`. `screen_network.c` becomes
   the Wi-Fi model/action module only: delete its unused embedded panel functions
   `screen_network_enter/update/draw` and `screen_network_keyboard_open`, and delete their
   declarations from `shell.h`. No Settings Network tab is added in this sprint.
2. **Home reachability and back behavior.**
   - Top-nav **Network** pill (`s->home.nav == 2` + A) opens `SCREEN_NETWORK`;
     **Media** stays `SCREEN_GALLERY`; **Settings** stays `SCREEN_SETTINGS`; **Games** focuses
     tiles.
   - **Y (Options)** on Home opens `SCREEN_SYSTEM` from any focus state (move the NORTH check
     before the focus branches; remove the focus-0-only Settings NORTH branch).
   - **B** on either new screen returns to `SCREEN_HOME`. `screen_home_enter()` preserves
     `home.tile`, `home.focus`, and `home.nav` when `previous_screen` is `SCREEN_NETWORK` or
     `SCREEN_SYSTEM`: skip the `selected_game_index` tile remap for those two previous screens,
     while keeping the `SCREEN_LIBRARY` restore branch and the existing mapping for other
     returns.
   - Debug screen names: `network` -> `SCREEN_NETWORK`, `system` -> `SCREEN_SYSTEM` (direct
     `shell_switch_screen`, no HOME/legacy pre-step). Update the debug-name comment to include
     `library`, `users`, `about`, `gallery`, `detail` and the new names.
3. **Controller grammar and exact Network controls.**
   - Both screens use the S68 OpenXMB kit (`xmb_tokens`, `xmb_ui`, `xmb_layout`), OpenXMB
     top bar/backdrop and a generic shared hint row helper in `xmb_ui.c/.h` built from the
     existing footer-item primitives. Hints: Network `A Select, B Back, Y Rescan,
     X Disconnect`; System `A Select, B Back`.
   - Network selectable rows are: AP rows `0..ap_count-1`, then `Rescan`, `Disconnect`, and
     `Forget <ssid>` only when `net_current_saved(s)` is true. The connection card (state,
     SSID, IP, LAN IP, message, scanning) is non-selectable above the list. D-pad Up/Down moves
     the view cursor with clamp and keeps it visible (windowed list, up to 6 rows at 720p
     design units); A activates the row: AP -> `net_select(s, idx)`, Rescan ->
     `net_rescan(s)`, Disconnect -> `net_disconnect(s)`, Forget -> `net_forget(s,
     net_ssid(s))` (two-press confirm via `net_forget_pending(s)`). Y = rescan, X = disconnect,
     B = Home. `net_cursor`/`net_cursor_set` are removed from the public API; the view owns
     `view_cursor`/`view_top`.
   - While the OSK is open (`net_kb_open(s)`), update only calls `net_tick(s)` and
     `net_pass_poll(s)` and returns before list input; draw shows the passphrase field using
     `net_pass_masked(s)` and the prompt/message text. The passphrase request stores a copy of
     the target AP (`pass_ap`) and commit uses that copy, never `g.ap[g.cursor]`.
   - `screen_network_view_enter(s)` calls `net_enter(s)` (cancel any in-flight scan child,
     reset state, set state `"off"`, start scan). Update always calls `net_tick(s)` and
     `net_pass_poll(s)`; `main.c` keeps calling `net_link_tick(s)` once per draw.
4. **Exact System/Power list and modal semantics.** `shell_system_view_state { int cursor; }`
   (reset hook) selects a flat list of 13 rows in a two-column grid:
   `row = i / 2`, `col = i % 2`; System rows `0..9`, Power rows `10..12`. Left/Right move by 1
   within the grid row (`library_model_move`-style column semantics), Up/Down move by 2, all
   clamped to `0..12`. A dispatches `screen_system_activate(s, cursor)` for `cursor < 10` and
   `screen_power_activate(s, cursor - 10)` for `cursor >= 10`. B returns Home. Labels/values
   come from shared helpers in `screen_system.c` (exported via `shell.h`):
   `screen_system_item_count/label/value` and `screen_power_item_count/label/value`, matching
   the current `media_bar.c` strings exactly (including update-flow phase values, `USB`/`--`,
   `On`/`Off`, profile name or `Sign in`, and Sleep battery percent). If a System/Power modal
   is visible (`power_confirm || update_restart_confirm ||
   shell_update_modal_visible(&s->update_flow)`), update calls
   `screen_system_update_modal(s)` and returns without list input; draw draws the grid then
   `screen_system_draw_modal(s)`.
5. **Retire legacy presentation.** Delete `media_bar.c`, `media_bar_background.c`,
   `media_bar.h`, `media_bar_theme.c/.h`; delete `s->home.legacy` (field + resets + all
   branches), `screen_home_enter_legacy`, `media_bar_enter/update/draw/busy`,
   `media_bar_category_label/count`, `struct media_bar_state media_bar`, `screen_users.c`
   media_bar reset, `screen_library.c` `s->media_bar.item` write (remove now-unused focus row
   code only if it becomes unused), and every `media_bar.h` include. `screen_home_hud_owns`
   returns true with no legacy condition; `screen_home_busy` drops its legacy branch. Keep
   `assets/media_bar/icons/` and the `shell_icons.c` fallback path (verified still referenced);
   mention the retained fallback in the Result.
6. **Theme and background split.** New `shell_theme.h/.c`:
   `struct shell_theme`, `shell_theme_get/id/apply`, `shell_accent_id/apply/rgb`, and
   `enum shell_theme_slot { SHELL_THEME_SLOT_GAMES = 0, SHELL_THEME_SLOT_SETTINGS,
   SHELL_THEME_SLOT_NETWORK, SHELL_THEME_SLOT_SYSTEM, SHELL_THEME_SLOT_POWER,
   SHELL_THEME_SLOT_COUNT }` with the same numeric values/palettes/colors as today. Update all
   consumers, tests and the `main.c` theme pointer; update consumers using the old category
   constants to the new slot names. Move `media_bar_category_icon` out of the theme header into
   `shell_icons.h` as `shell_icons_draw_category_icon(int slot, float x, float y, float size,
   float alpha)` implemented in `shell_icons.c`; update `shell_hud.c`. New
   `shell_background.h/.c` with `shell_background_draw(s)` (animated) and
   `shell_background_static_draw(s)` (flat, unchanged name); update the five animated and two
   static callers and remove the old declarations/includes. No visual change intended.
7. **Network/System state ownership.** Add to `include/shell_screen_state.h` (plain C, no
   raylib/shell.h; include `<sys/types.h>` for `pid_t`):
   - `struct shell_net_ap { char ssid[64]; char security[16]; int dbm; int saved; };`
   - `struct shell_network_state` holding all current `screen_network.c` state: `ap[32]`,
     `count/cursor/top/visible`, `scanning/have_scanned`, `next_scan`, link fields
     `state[24]/ssid[64]/ip[64]/lan_ip[64]/next_status`, `kb_open/osk_req/pass[64]/pass_len`,
     `pass_ap`, message fields (`message[96]/last_message[96]/message_at/message_error`),
     attempt fields (`attempt_active/attempt_failed/attempt_got_connecting/attempt_started/
     attempt_deadline/attempt_ssid[64]`), scan child (`scan_pid/scan_fd/scan_buf[16384]/
     scan_len`), forget (`forget_pending[64]/forget_deadline`), `link_next`, and
     `view_cursor/view_top`. `shell_network_state_reset()` memsets then sets `scan_pid = -1`,
     `scan_fd = -1`.
   - `struct shell_system_view_state { int cursor; };` with zeroing reset.
   Embed as `s->network` and `s->system_view`; extend `test_shell_state.c` (heap-allocate the
   ~20 KB network state like gallery) to check reset sentinels/fields, NULL safety, and
   system_view reset. Convert `net_*` API declarations in `shell.h` to take
   `struct playos_shell *s` first; update `shell_hud.c`, `main.c`, `screen_network.c` and the
   new view. Internal helpers should take `struct shell_network_state *` or `s`.
8. **Scope boundary.** No changes to net bridge/protocol, power hardware policy, update flow
   reducer, platform API, compositor, init, runtime, tools or raylib backend; no classic
   screen restyle beyond the mechanical theme/background rename (Sprint 72); do not invoke real
   power-off/suspend in automated verification.

---

## Design

### Screen shape

Both new screens use the S68 kit: deep-navy backdrop + wave ribbons (`xmb_draw_home_backdrop`),
OpenXMB top bar (`xmb_draw_topbar`), Space Grotesk/Ubuntu/Space Mono faces, XMB palette, focused
glass card/row treatment and the shared OpenXMB hint row.

- **Network (`screen_network_view.c`):**
  - Header: title `Network`, subtitle `Wi-Fi & connection`.
  - Connection card: state line (`Connected - <ssid>`, `Connecting...`, `Not connected` or
    off), IP and LAN IP rows when present, scanning indicator, message line colored by
    `net_message_is_error(s)`, and message age handling if desired (keep existing semantics).
  - AP/action list: windowed rows with up to 6 visible at 720p design units; AP rows show
    signal bars (same dBm thresholds as current `bars_for`), SSID, security and saved marker;
    action rows `Rescan`, `Disconnect`, `Forget <ssid>` (or `Forget? A again` when pending);
    focused row uses the XMB focus ring/glow.
  - OSK state: passphrase card using `net_pass_masked(s)` and the prompt/message; list input
    suspended while `net_kb_open(s)`.
  - Footer hints: `A Select`, `B Back`, `Y Rescan`, `X Disconnect`.
- **System (`screen_system_view.c`):**
  - Header: title `System`, subtitle `Updates, device and power`.
  - Two-column vertical grid of 13 cards, with group headings `System` (above rows 0..9) and
    `Power` (above rows 10..12). Each card shows the item label and, when non-empty, the live
    value right-aligned/dim; focused card gets the focus ring/glow. Row/column math as locked
    in Decision 4, sized in `u = H / 720` fractions with `XMB_SAFE_X/Y` and leaving room for
    the hint row.
  - Modals: `screen_system_draw_modal(s)` drawn after the grid; input owned by
    `screen_system_update_modal(s)` while active.
  - Footer hints: `A Select`, `B Back`.

### Shared hint row

Add to `xmb_ui.h/.c`:

```c
struct xmb_hint_item {
    const char *badge;
    const char *label;
    int pill;
    int primary;
};

void xmb_draw_hint_row(struct playos_shell *s, float u,
                       const struct xmb_hint_item *items, int count);
```

It lays items out centered at the existing footer baseline using
`xmb_footer_measure_item()` / `xmb_footer_item_width()` and draws each with
`xmb_draw_footer_item()`. Home and Library keep `xmb_draw_home_footer()`; no geometry
duplication.

### Home wiring

```
top-nav (focus == 2):
  Games   -> focus tiles
  Media   -> SCREEN_GALLERY
  Network -> SCREEN_NETWORK          (was legacy Media Bar)
  Settings-> SCREEN_SETTINGS

Y Options (any focus) -> SCREEN_SYSTEM (was focus-0 Settings)
B on Network/System   -> SCREEN_HOME, preserving home.tile/focus/nav
B on Home             -> SCREEN_USERS (existing)
```

Delete `s->home.legacy` branches from `screen_home_update/draw`, `screen_home_enter_legacy`,
and the legacy includes. `main.c` debug `network`/`system` switch straight to the new screens;
`main.c` busy drops `media_bar_busy`; switches handle the two new screens; `hud_owned` includes
their `_hud_owns()` true returns.

### Theme/background migration map

| Old | New |
|---|---|
| `media_bar_theme.c/.h` | `shell_theme.c/.h` |
| `struct media_bar_theme` | `struct shell_theme` |
| `media_bar_theme_get/id/apply` | `shell_theme_get/id/apply` |
| `media_bar_accent_id/apply/rgb` | `shell_accent_id/apply/rgb` |
| `MEDIA_BAR_*` (0..4) | `SHELL_THEME_SLOT_*` (same numeric values) |
| `media_bar_category_icon` (declared in theme header, defined in `shell_icons.c`) | `shell_icons_draw_category_icon` in `shell_icons.h/.c` |
| `media_bar_background.c` | `shell_background.c/.h` |
| `media_bar_background_draw(s)` | `shell_background_draw(s)` |
| `shell_background_static_draw(s)` | same name, declared in `shell_background.h` |

### Verification sequence

1. Host: configure with `-DBUILD_TESTS=ON`, build with zero new warnings, run all 16 ctest
   suites.
2. QEMU: boot dev image; Home → Network (off/empty state/no-radio, Y rescan, B back preserves
   Home selection), Home → Y System (About, Date & Time, Gallery, Switch/Log Out; update check
   modal open/cancel; power modal open/cancel without executing), confirm no legacy Media Bar
   route and debug `network`/`system` land on the new screens.
3. Ally: Wi-Fi scan/connect (saved/open and secured via OSK masked pass)/disconnect/forget with
   existing AP, B back; System actions (screenshot toggle, About, Date & Time, Screenshots,
   Switch User, Log Out), update check/modal if available (apply/restart only if safe), power
   modal open/cancel only; `playos-dev profile` idle/active check and physical pad restored.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | New `screen_network_view.c/.h`, `screen_system_view.c/.h`; shared hint row in `xmb_ui`; enum/header/main/debug/Home/HUD wiring; `shell_network_state`/`shell_system_view_state` + reset tests; convert `net_*` API to take `s`, remove dead panel functions and `net_cursor`/cursor_set, fix OSK target AP; `shell_theme.c/.h` + slot constants + category-icon relocation; `shell_background.c/.h`; delete Media Bar files/fields/branches and update all includes/consumers; move System/Power label/value helpers; CMake sources/tests; AGENTS.md/comments |
| `playos-spec` | this sprint; Result at close-out; update shell spec screen/navigation descriptions (Media Bar retired from nav) |
| `playos-refdistro` | rebuild/verify image/package; pins at close-out; no source change expected |
| `playos-memorymap` | close-out: `MODULES/shell/*` (SHELL-11 fixed, architecture/restructure status, index key files), STATUS |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S71-T1 | Rename `media_bar_theme.c/.h` → `shell_theme.c/.h` with `shell_theme_*`/`shell_accent_*`/`SHELL_THEME_SLOT_*`; relocate category icon to `shell_icons.h/.c`; move background helpers to `shell_background.c/.h`; update all includes/callers/tests; no visual change | `playos-shell` | not started |
| S71-T2 | Add `shell_network_state` + reset hook/test, convert `net_*` API to take `struct playos_shell *`, cancel/reset scan helper, OSK `pass_ap` target, delete dead embedded panel functions and `net_cursor`/cursor_set; update HUD/main callers | `playos-shell` | not started |
| S71-T3 | Add OpenXMB `SCREEN_NETWORK` (`screen_network_view.c/.h`) with connection card, AP/action list, OSK card, hints; wire enum/main/debug (`network`); verify QEMU/Ally network flows | `playos-shell` | not started |
| S71-T4 | Add OpenXMB `SCREEN_SYSTEM` (`screen_system_view.c/.h`) with 13-row two-column grid, move System/Power label/value helpers, modal ordering, hints; add `shell_system_view_state` + reset test; wire Home Y, main/debug (`system`); verify flows | `playos-shell` | not started |
| S71-T5 | Delete legacy Media Bar: `s->home.legacy`, `screen_home_enter_legacy`, `media_bar_state`/`media_bar.c`/`media_bar_background.c`/`media_bar.h`, Home/main legacy branches, `screen_users`/`screen_library` hooks, busy/debug cleanup; Home back-preserve rule + Network pill wiring; CMake cleanup | `playos-shell` | not started |
| S71-T6 | Build/ctest; deploy to Ally + QEMU; full Network/System/Power parity matrix, navigation/backs, idle/active perf; update docs/AGENTS; capture evidence; close-out (Result, pins, roadmap/SUMMARY status, memory-map pages, parked checks) | `playos-shell`, `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `SCREEN_NETWORK` and `SCREEN_SYSTEM` exist with OpenXMB enter/update/draw implementations
   using the S68 kit and shared hint row; Home Network pill opens Network and Y Options opens
   System from any Home focus; B returns Home preserving tile/focus/nav for both new screens;
   debug names map directly to the new screens.
2. Network feature parity: connection state/SSID/IP/LAN IP/message, AP list with
   signal/security/saved markers and cursor, scanning/no-radio/empty states, rescan (Y and
   action row), connect open/saved/secured via OSK with masked pass, disconnect (X and action
   row), forget with two-press confirm; OSK commit targets the AP that was selected even if a
   scan completes mid-entry; no crash with radio off/no APs (QEMU).
3. System/Power parity: every `screen_system_activate` item (0..9) and every
   `screen_power_activate` item (0..2) is present with the exact current labels/values and
   working outcomes (update check/apply/restart confirm and modal retry/dismiss, install
   payload handling, screenshot toggle, About, Screenshots, Date & Time, Switch User, Log Out);
   power rest/restart/turn-off confirm/cancel and dispatch work; update/power modals render,
   own input, and block list movement while active.
4. Legacy Media Bar is unreachable and removed from source/navigation: no `home.legacy`,
   `screen_home_enter_legacy`, `media_bar_*` calls/files, `struct media_bar_state`,
   `media_bar_busy`, `media_bar.h` includes, `screen_users`/`screen_library` media_bar hooks,
   or `net_cursor`/`net_cursor_set`/dead Wi-Fi panel functions; grep evidence recorded (retained
   `assets/media_bar/icons/` fallback documented).
5. Theme/background rename complete: `shell_theme.c/.h` and `shell_background.c/.h` APIs used
   by all classic/recovery/installer/HUD consumers and tests; slot numeric values unchanged;
   accent/theme persistence and static backdrop still work; 16 ctest suites pass including
   extended `shell_state` reset tests and updated theme/settings/icons tests.
6. Network/System state ownership complete: no mutable file-scope screen state remains in
   `screen_network.c` or `screen_system_view.c`; reset hooks handle sentinels (`scan_pid/-fd =
   -1`) and are tested; `test_shell_state` passes.
7. Idle/active performance on Ally/QEMU unchanged (idle 1 fps/0% CPU, active ~60 fps,
   suspended 0% CPU); host build zero new warnings; spec Result filled; `SUMMARY.md`/roadmap
   updated; pins bumped; memory map updated.

---

## Test Strategy

- **Host (`ctest`):** build with `-DBUILD_TESTS=ON`; all 16 existing suites after the theme
  rename; extend `test_shell_state` for `shell_network_state`/`shell_system_view_state` resets
  and NULL safety; update `test_theme`/`test_settings`/`test_icons` to the renamed APIs/slots;
  confirm clean `-Wall -Wextra` build.
- **QEMU:** offline/no-radio Network screen and back; System/Power modal open/cancel and
  About/Time/Gallery/Users flows; debug `network`/`system`; verify no Media Bar path or legacy
  symbols; do not execute real suspend/power-off.
- **On device (ROG Ally):** Wi-Fi scan/connect/disconnect/forget and OSK passphrase; System
  actions and update check/confirm; power modal open/cancel (real power action only if a human
  accepts device disconnect/downtime — otherwise parked); Home back-preservation; screenshots;
  idle/scripted interaction profile; physical controller restored.

---

## Risks

| Risk | Mitigation |
|---|---|
| Parity gaps in Network/System/Power | Explicit parity checklist; reuse `net_*`/`screen_system_*` functions and moved label/value helpers rather than reimplementing; device matrix |
| Accidentally suspending/rebooting test device | Automated tests stop at modal/cancel; real power actions are manual/parked |
| Network state move breaks scan child cleanup or OSK target | `shell_network_state_reset` sentinels + `net_enter` cancel/reap; `pass_ap` copy for OSK commit; host reset test + QEMU/Ally flows |
| Theme rename breaks classic screens/tests | Mechanical rename with build + `test_theme`/`test_settings`/`test_icons` + classic-screen visual check; slot numeric values unchanged |
| Deleting Media Bar too early | Land theme/background split and new screens first (T1–T4), then delete legacy (T5); keep git history |
| Perf regression in dense lists (AP list/System grid) | Use shared kit, no per-frame allocations/texture loads; no 60 fps busy flag for polling; profile idle/active on Ally |
| Dead Wi-Fi panel assumed live | Remove it in T2; grep confirms Settings has no Network tab and `net_*` is the only live API |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (new screen files, grep/no-legacy evidence,
  ctest output, QEMU/Ally flows and profile numbers).
- What was parked and why (`playos-memorymap/STATUS.md` must carry it too).
- What this changed in the specs.
