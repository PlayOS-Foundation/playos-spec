# Sprint 119 — PlayOS Store Shell Screens, Navigation and Download/Install UX

**Goal:** Replace the placeholder Store screen in `playos-shell` with the complete
controller-first, touch-friendly PlayOS Store experience: browse store sources and the
signed catalog, open a game detail with Download & Install / Update / Play / Uninstall,
manage the global persisted download queue with progress and errors, and see installed
titles in the existing Library — wired to the S24 store worker/`playos_store.h` and usable
on the ROG Ally against the hosted `store.playos.dev` and LAN stores.

**Primary outcome:** on the ROG Ally, Home → Store opens the real store; a player can
select a source, browse the catalog, press A on a game to **Download & Install** (item
appears in the Downloads queue with progress, survives leaving the Store screen and a shell
reboot, then installs and appears in the Library and launches), update/uninstall with
confirmations, add/remove a LAN or hosted store source via OSK, and see friendly mapped
errors with Retry for offline/bad-signature/disk/install failures. B always returns to the
logical parent (Store Detail/Sources/Downloads → Store → Home).

**Status:** ✅ Done (2026-12-28) — implemented in `playos-shell` `d678ec6`..`c55ea4e`; host + Ally 0.3.43 E2E verified (see Result).

**Sequencing:** S24 P2 (worker, `libplayos-verify`, `playos_store.h` 0.8.0/minor 8, init
dirs/seed, default official store) is **done** (2026-12-27; Ally dev 0.3.42/0.3.43 and
production 0.3.43 images contain `/usr/bin/playos-store-worker`, `/usr/share/playos/
stores-default.json`, `libplayos.so.0.8.0`), as are S117/S118/S120 (`store.playos.dev`
live). **S119 is now order 1/next**: the real `playos_store_*` API is available for the
shell and host/device testing. The shell still keeps a pure mock/fixture provider for
deterministic unit tests and dev-only debug screens; production uses the real API.
Depends on Sprint 78 (Stitch screen contract / `check-screen-wiring.sh`), Sprint 116
Lucide icon pack, Sprint 60/68/72/79 shell tokens/theme/text scale, Sprint 23/114 shared
downloads queue/Network Downloads, Sprint 69 Library model. Touches `playos-shell`
(Store screens/models/runtime/backend seam/queue extensions/touch helper/real Library
provider/tests/docs), `playos-spec` (`playos-shell-spec.md` Store + Downloads sections,
this sprint, Result), `playos-memorymap` (close-out). No image/refdistro code change
except validation/hot-swap; no worker/API changes (S24 owns them).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-platform-api playos-marketplace \
  playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/sprints/Sprint-119.md`,
`playos-spec/src/playos-shell-spec.md` (Store section + navigation rules),
`playos-spec/src/store-client.md` (Part XII: `playos_store.h`, worker/events, error names,
storage layout), `playos-spec/src/marketplace.md` (§3–§5 store sources/catalog),
`playos-spec/src/sprints/{Sprint-24,Sprint-117,Sprint-118,Sprint-78,Sprint-116}.md`,
`playos-shell/AGENTS.md`, `playos-shell/docs/stitch-screen-contract.md`,
`playos-shell/include/shell.h`, `include/shell_screen_state.h`,
`src/shell_screen_state.c`, `src/main.c`, `src/screen_store.c`, `src/screen_home.c`,
`src/screen_library_view.c`, `src/screen_network_view.c` (Downloads sub-view), `src/downloads.{c,h}`,
`src/input.c`, `src/shell_tokens.h`, `src/xmb_ui.{c,h}`, `src/shell_icons.c`/`icon_registry`,
`tools/check-screen-wiring.sh`, `tests/test_downloads.c`, `tests/test_shell_state.c`,
`tests/test_library_model.c`, `tests/test_cloud_worker.c` (background worker pattern), and
`playos-tools/sdk/py/playos_cli/store.py` (catalog/store record semantics).

### State of the world (condensed — verified 2026-12-27)

- **Existing Store screen is a placeholder.** `src/screen_store.c` (227 lines, Sprint 78)
  shows fictional static cards ("Starlight Odyssey", "Iron Vanguard", …) with
  "COMING SOON", A shows a local toast ("Store catalog is coming soon"), B/EAST returns
  `SCREEN_HOME`; `screen_store_hud_owns()` returns true. `SCREEN_STORE` is in
  `enum playos_screen` (`include/shell.h`), wired in `main.c` (`shell_switch_screen`,
  update, draw, `shell_perf_scene` → `"store"`, debug route `"store"`). Home's Store tile
  (`screen_home.c`, Lucide `store` icon) calls `shell_switch_screen(s, SCREEN_STORE)`.
  `screen_library_view.c:536/609/633` still uses `library_placeholder_provider()`
  (12 fictional entries) and has `"Placeholder game — launch not wired yet"` /
  `"Placeholder — Store download coming soon"` texts; the real `/data/games` scan lives
  in `screen_library_load()` (`src/screen_library.c`) and feeds Home/Game Detail
  (`s->game_ids/names/versions/descriptions/game_has_icon`, `s->library`).
- **Screen wiring guard.** `tools/check-screen-wiring.sh` (ctest `screen_wiring`) requires
  for every `SCREEN_*` enum: `screen_<name>_enter/update/draw` prototypes in `shell.h`,
  definitions under `src/`, cases in `main.c` for enter/update/draw, a `shell_perf_scene()`
  mapping, a `shell_debug_screen_override()` route, and for **every**
  `struct shell_*_state` found in `shell_screen_state.h` a declared+defined
  `<state>_reset()` in `shell_screen_state.c` (do not name auxiliary structs
  `shell_*_state` unless they have a reset hook). `main.c` separately ORs each screen's
  `*_hud_owns()` into the `hud_owned` check (to suppress the global status bar); new
  screens must draw their own topbar/HUD and be added there. `shell_perf_scene()` maps
  `SCREEN_STORE` → `"store"`; add `"store_detail"`, `"store_sources"`,
  `"store_downloads"`.
- **Navigation model.** `shell_switch_screen(s, screen)` sets `previous_screen`/
  `current_screen`, clears `topbar_focus`, and runs the target's `*_enter`; there is no
  deep stack — screens explicitly return to their logical parent and preserve selection
  in their own state. `SCREEN_STORE` has **no** `struct shell_store_state` today; add
  four state structs (`shell_store_state`, `shell_store_detail_state`,
  `shell_store_sources_state`, `shell_store_downloads_state`) to `include/shell.h` and
  `include/shell_screen_state.h` with reset hooks in `shell_screen_state.c`.
  `topbar_section_for_screen(SCREEN_STORE)` falls through to section 0 (`Games`): Up from
  the Store top row enters the topbar with Games highlighted; A returns Home, Left/Right
  walks Media/Network/Profile/Settings. There is no Store topbar tab; keep that model
  (B in the topbar returns focus to the Store screen).
- **Input, OSK and touch.** Controller helpers: `shell_input_button_pressed(s,
  PLAYOS_BUTTON_SOUTH/EAST/WEST/NORTH/DPAD_*/L1/R1/SELECT/START)` (SOUTH=A, EAST=B,
  WEST=X, NORTH=Y); tones `shell_ui_tone_play(s, SHELL_TONE_MOVE/CONFIRM/BACK/ERROR)`.
  Text entry uses the system OSK: `playos_input_request_text(PlayOSTextRequest*)` returns
  0/-1; drain `playos_input_poll_text(PlayOSTextEvent*)` (`PLAYOS_TEXT_EVENT_CHANGED/
  COMMITTED/CANCELLED`, `event.text`, `PlayOSTextRequest{prompt,max_len,masked}`),
  pattern in `screen_network.c`/`screen_account*.c` (`PlayOSTextRequest` max_len is
  bounded by `PLAYOS_TEXT_MAX` 256; store URL/key fields fit). While the OSK is active the
  overlay owns the controller and the screen suspends its own input. **Touch today is
  minimal:** `main.c` latches `touch_down`/`touch_event` and only handles the top-right
  user pill and Library search tap; screens have no tap helper. S119 must add a shared
  one-frame tap latch/helper (e.g. `shell_input_touch_tap(s, x, y, w, h)`) in
  `shell.h`/`main.c` and use fractional hit rectangles on all four Store screens. No
  mouse/keyboard navigation.
- **Shared download queue already exists.** `src/downloads.{c,h}` is a pure-C global,
  device-wide, persisted queue at `SHELL_DOWNLOADS_STORE_PATH =
  "/data/config/downloads.json"` using the S102 durable store (`playos-runtime/store.h`):
  `SHELL_DOWNLOAD_MAX` (8) items with `id[64]`, `kind[16]`, `title[96]`, `subtitle[128]`,
  state `SHELL_DOWNLOAD_NONE/ACTIVE/PAUSED/COMPLETED/FAILED/STOPPED`, `percent`,
  `size_bytes`, `done_bytes`, `step[32]`, `error[128]`, timestamps, `order`;
  helpers `shell_downloads_init/load/save/begin/progress/complete/record_completed/fail/
  pause/resume/stop/remove/clear_completed/count/active_count/paused_count/completed_count/
  finished_count/at/active_at`. `downloads_alloc` evicts the oldest finished entry (never
  ACTIVE/PAUSED); persistence `v:1` JSON writes `state` as an int and converts ACTIVE
  items to PAUSED/`step="interrupted"` on load; `main.c` loads at startup and saves dirty
  state at most every 1 s and on exit. Today the System update flow feeds it
  (`screen_system.c`/`main.c` update events, id `"update"`, kind `"update"`); Network's
  Downloads sub-view (`screen_network_view.c`: `NET_TAB_DOWNLOADS`, `dl_cursor/dl_top/
  dl_actions/dl_action` in `shell_network_state`) lists it with `A/Right` action menu
  (Pause/Resume, Stop, Remove — active/paused only), `X` clear completed, `B` back, and
  delegates update actions to `playos_trusted_*_download`/`shell_update_*`. There is no
  `QUEUED` state or store-source/action fields yet; S119 extends this model (see
  Decisions) rather than adding a second queue.
- **Store API/worker (S24) is implemented and available (2026-12-27).**
  `playos-platform-api` **0.8.0 / `PLAYOS_API_VERSION_MINOR 8`** ships
  `include/playos/playos_store.h` (exact API below), `playos-marketplace/worker`
  builds `/usr/bin/playos-store-worker`, `playos-init` creates `/data/entitlements` +
  `/data/stores` (`0700`) and seeds `/data/config/stores.json` from
  `/usr/share/playos/stores-default.json` only when missing, and refdistro bakes the
  official record (`official` / `PlayOS Store` /
  `https://store.playos.dev/api/v1/marketplace/catalog.json` /
  `iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo=`). All ally dev/prod defconfigs enable
  `playos-store-worker`; dev 0.3.43 and prod 0.3.43 contain it. The shell calls the real
  API; host tests use a mock provider, and the S24 worker/API host tests already cover
  the file/network layer. `PlayOSStoreEvent` enum:
  `PLAYOS_STORE_EVENT_CATALOG_READY=0`, `DOWNLOAD_PROGRESS`, `INSTALL_PROGRESS`,
  `COMPLETE`, `ERROR`.
  - `int playos_store_list_sources(PlayOSStoreSource *out, int max)` → count written or
    negative errno (missing `stores.json` = 0).
  - `int playos_store_add_source(const PlayOSStoreSource *src)` → 0, `-EEXIST` duplicate,
    `-EINVAL` invalid, `-EACCES` non-root, `-EIO`/`-ENOSPC`. Validates safe `store_id`
    (`[A-Za-z0-9][A-Za-z0-9._-]{0,63}`), non-empty `name`, `catalog_url` https (http only
    with `/data/config/allow-http-store` dev marker), 32-byte Ed25519 `public_key`
    (base64 or 64-hex; normalized to base64 in `stores.json`), atomic write.
  - `int playos_store_remove_source(const char *store_id)` → 0, `-ENOENT`, `-EINVAL`.
  - `int playos_store_list_items(const char *store_id, PlayOSStoreItem *out, int max)` →
    count from verified cache `/data/stores/<store_id>/catalog.json`, `-ENOENT` when the
    cache is missing, `-EINVAL` unsafe id. Items are `app_id/type/name/description/
    version/installed_version/size/sha256/url/icon_url/min_api/installed`; libplayos
    collapses multiple catalog versions of one app to the **highest** version and sets
    `installed` (0 none, 1 installed, 2 update available/version differs) plus
    `installed_version` from `/data/games/<app_id>/manifest.json`. No `store_id` field and
    no `generated_at`/fingerprint fields.
  - Async: `playos_store_refresh_catalog(store_id)`, `playos_store_install(store_id,
    app_id)`, `playos_store_update(app_id)`, `playos_store_uninstall(app_id)` return 0 on
    request start, `-EBUSY` while one request is active process-wide, `-EINVAL`, `-EACCES`.
    `int playos_store_poll(PlayOSStoreEvent *ev)` returns 1 event / 0 none / negative
    errno; events carry `store_id`, `app_id`, `percent`, `error[64]`, `message[256]`.
  - Event sequences: `refresh-catalog` → `CATALOG_READY` (percent 100) then `COMPLETE`;
    `install`/`update` → `CATALOG_READY` (worker re-fetches/verifies the catalog itself) →
    `DOWNLOAD_PROGRESS` (0..100, throttled) → `INSTALL_PROGRESS` (50 then 100) →
    `COMPLETE`; `uninstall` → `COMPLETE` (empty `store_id`); failures emit terminal
    `ERROR` (no `COMPLETE`). If the worker exits without a terminal event,
    `playos_store_poll` synthesizes `ERROR` with `error="install_failed"`. Worker/client
    error names: `catalog_fetch_failed` (catalog or package HTTP/TLS/fetch failures),
    `catalog_signature_invalid`, `package_unsupported_format`,
    `package_signature_invalid`, `package_hash_mismatch`, `api_too_new`, `arch_mismatch`,
    `insufficient_space`, `not_entitled` (update without valid entitlement), `install_failed`
    (extract/swap, missing catalog item, unsupported type, entitlement write, synthetic
    poll failure).
  - There is **no pause/cancel** API for an active store request (single worker process;
    `-EBUSY` while active). `refresh`/`install`/`update` are fire-and-forget; catalog items
    only change in the shell after a subsequent `playos_store_list_items()`.
- **Hosted store contract (S117/S118, live):** `store.playos.dev` exposes
  `/api/v1/marketplace/store` (metadata + key), signed
  `/api/v1/marketplace/catalog.json` (catalog-v1; items `app_id`, `type`, `version`,
  `size`, `sha256`, `url`, `min_api`, optional `name`, `description`, `icon_url`), package
  URL `https://store.playos.dev/packages/<app_id>/<version>/<app_id>-<version>.gpk`.
  Device-test packages `com.playos.s24-devtest` 1.0.0/1.1.0/1.2.0 are published there;
  LAN stores use the same `catalog.json` via `playos store serve` (HTTP dev marker).
- **Visual system:** `shell_tokens.h` tokens, `xmb_ui` backdrop/topbar/scene chrome,
  `shell_theme` palettes/accent slots, per-user text size scale, reduce-motion, Lucide
  icons via `icon_registry`/`shell_icons_draw_lucide`. **Actual bundle:** 34 pinned Lucide
  SVGs (`assets/xmb/icons/lucide`, commit `2f44fd7ca3943a86f73de4416ab316c8261eb232`)
  including `store`, `download`, `play`, `circle-play`, `rotate-cw`, `search`, `server`,
  `cloud`, `hard-drive`, `layout-grid`; **missing** action icons to add in S119:
  `plus`, `trash-2`, `refresh-cw`, `triangle-alert`, `package`, `package-check` (record
  them in the Lucide LICENSE list and use direct `shell_icons_draw_lucide("<name>", …)`;
  no icon-registry enum change is required unless using `SHELL_ICON_*`). `xmb_draw_hint_row`
  is a **no-op** (footer hints retired) — draw inline keycap+label hints instead. All
  dimensions as fractions/`u = H/720`; 60 fps target. `docs/stitch-screen-contract.md`
  defines the screen map/debug/PERF routes and Stitch→token mapping; no dedicated real
  Store design exists (placeholder only) — use the OpenXMB/Stitch language and record
  the four Store screens + gap-register update.

### Gotchas that will cost hours

- **Wiring guard catches half-wired screens.** Every new `SCREEN_*` needs: enum in
  `shell.h`, `enter/update/draw` prototypes + definitions, `main.c` enter/update/draw/
  PERF/debug cases, state + reset hook in `shell_screen_state.h/.c`, plus `main.c`
  `hud_owned`/`busy` integration and `shell_perf_scene()` names. Do not name auxiliary
  structs `shell_*_state` (the checker requires resets for every such name in
  `shell_screen_state.h`). Run `tools/check-screen-wiring.sh`/ctest `screen_wiring` and
  the full shell ctest (the old "19 suites" note in the contract doc is stale; run all
  registered tests).
- **Use the S24 API, not files or catalog JSON.** The shell must call
  `playos_store_list_sources/add_source/remove_source/list_items/refresh_catalog/
  install/update/uninstall/poll`; never read `/data/config/stores.json`,
  `/data/stores/<id>/catalog.json`, `/data/entitlements`, `/data/downloads` or worker
  sockets directly, never parse catalog JSON in the shell, and never write `/data/games`.
  `playos_store_list_items`/`list_sources` perform synchronous file I/O inside libplayos:
  call on enter, after events/refresh, or on action — never every frame.
- **The API already derives installed/update state.** Use `PlayOSStoreItem.installed`
  (0/1/2) and `installed_version`; do not reimplement semver comparison in the shell for
  the badge (catalog is already collapsed to the highest version per app). `installed=2`
  means the catalog version differs from the installed manifest version. `list_items`
  returns `-ENOENT` until a catalog has been refreshed; show a "Refresh"/loading state
  instead of an error. `generated_at` is not exposed by the API — do not promise catalog
  freshness; use shell-side last-refresh time/state only.
- **Icons and keys are limited by the API.** `icon_url` is returned but neither S24
  worker nor shell downloads remote images; v1 uses bundled Lucide/placeholder icons (or
  the installed game's existing Library icon when installed), never blocks on a network
  icon fetch. Source public-key **fingerprint** is not exposed; show key prefix (e.g.
  first 12 base64 chars + `…`) and URL/name/id. Source records are moved to base64 by
  `add_source`; reload via `list_sources` after add/remove.
- **Add Store needs four fields.** `PlayOSStoreSource` requires `store_id`, non-empty
  `name`, `catalog_url`, `public_key`; there is no store-metadata HTTP fetch in the shell.
  Prompt ID (`[A-Za-z0-9][A-Za-z0-9._-]{0,63}`), Name, Catalog URL (https; http only when
  `/data/config/allow-http-store` exists), Public key (base64 or 64-hex 32-byte Ed25519)
  via the system OSK fields, pre-validate for inline errors, let the API be authoritative
  (duplicate `store_id` → `-EEXIST`), then refresh the new source. Do not invent a store
  id/name from the URL.
- **One store worker request at a time; no pause/cancel.** `playos_store_*` async calls
  return `-EBUSY` while any request is active. The shell must keep a single active store
  operation and queue further game installs in the shared queue as `QUEUED` (see
  Decisions), starting the next after the current terminal event. Never show Pause/Stop
  for an active store item (there is no cancel API); active game items are not removable
  until terminal. A `-EBUSY` start retries on the next tick while the item stays queued.
  Events from `poll` must be drained in `main.c` even while the shell is not on a Store
  screen (bounded loop per tick), and `screen_store_busy(s)` must be ORed into the
  `main.c` `busy` condition so progress redraws at full rate; refresh Library when an
  install completes (defer `screen_library_load(s, true)` if suspended, then refresh on
  resume/next tick).
- **Event/queue mapping details.** `CATALOG_READY` → reload `list_items` for that
  `store_id` (never treat as install progress). `DOWNLOAD_PROGRESS` → queue
  `shell_downloads_progress` (`percent`, `step="download"`, `done_bytes` computed as
  `percent * size_bytes / 100`; worker sends no bytes). `INSTALL_PROGRESS` 50/100 →
  `step="install"` with percent mapped (e.g., 50→"installing", 100→"activating").
  `COMPLETE` → `shell_downloads_complete`; `ERROR` → `shell_downloads_fail` storing the
  Part XII error **code** (max 128; map to friendly text in `store_model`, log raw
  `message` via `PLAYOS_LOG_W` once, not per frame). `uninstall` `COMPLETE` has empty
  `store_id`; use the app_id from the event. Re-read `list_items` after install/update/
  uninstall terminal events before redrawing status.
- **Queue persistence/state extension.** Reuse `shell_downloads_*` and
  `/data/config/downloads.json`; do not add a second queue store. Add
  `SHELL_DOWNLOAD_QUEUED` in the model and optional persisted fields (`source[64]`,
  `action[16]` = `"install"`/`"update"`, `version[32]`) while keeping `v:1` JSON
  compatible: serialize QUEUED as numeric state PAUSED (2) with `step="queued"` (or
  migrate on load) so an older shell does not reject the file; on load restore QUEUED
  when `state==PAUSED && step=="queued"`. ACTIVE→PAUSED/"interrupted" stays. Update
  `downloads_alloc` to never evict ACTIVE/PAUSED/QUEUED. `kind="game"` ids are `app_id`
  (never `"update"`); the System `"update"` item keeps its existing Pause/Resume/Stop/
  Remove semantics. Old/unknown JSON fields stay tolerated.
- **Game download actions differ from System update actions.** For `kind="game"`:
  ACTIVE/QUEUED show progress/queued status and no Pause/Stop (QUEUED allows Remove
  before start); PAUSED (interrupted after shell/reboot), FAILED/STOPPED offer **Retry**
  (re-queue; starts via `playos_store_install`/`update` when slot free) and **Remove**;
  COMPLETED offers Remove (X clears completed). For `kind="update"` keep existing
  Pause/Resume/Stop/Remove and delegate to `playos_trusted_*_download`/`shell_update_*`.
  Factor the shared queue action list/apply helper so Network Downloads and Store
  Downloads stay consistent (or keep the Network view forwarding to the shared helper).
- **Update vs install and `not_entitled`.** Detail primary action calls
  `playos_store_update(app_id)` when the item is installed and `installed==2`, otherwise
  `playos_store_install(store_id, app_id)`. An app installed offline/drop-in has no
  entitlement; update returns `not_entitled` — map it to a friendly message ("Installed
  outside the Store — use Install to replace it") and offer Download & Install
  (`playos_store_install`) on the next action. Disable duplicate actions while the queue
  has a non-terminal item for that `app_id` (show View Downloads).
- **Real Library provider is missing (blocker for "appears in Library").**
  `screen_library_view.c` uses `library_placeholder_provider()` with 12 fictional
  entries, not `/data/games`; only `screen_library_load()` fills the real arrays used by
  Home/Game Detail. S119-T7 must replace the Library provider with a real installed-game
  provider (from `s->game_*`/`s->library`, icons via `screen_library_draw_icon`, A opens
  `SCREEN_GAME_DETAIL` with `selected_game_index`, B Home), retire the fictional
  entries/strings, and update model tests + docs. Home recent/Games tile already use real
  data; offline `/data/games/<id>` drop-in behavior must stay.
- **Touch helper is missing.** Only `main.c` topbar user pill and Library search handle
  taps today. Add a shared one-frame tap latch/helper (`shell_input_touch_tap`) before
  implementing Store touch; compute fractional hit rects in update (or cache rects from
  draw) for source pill, cards/rows, inline action buttons, modal buttons, queue rows and
  sources rows; taps mirror controller selection/activation and must not fire while the
  OSK is open. Tap parity is required; drag/swipe scrolling may be parked if not
  implemented (note it explicitly).
- **Debug/test seam.** Keep the mock provider deterministic and network-free for host
  tests; select it only when `PLAYOS_STORE_MOCK=1` **and** `/etc/playos/devd.enable`
  exists (dev images) — production/default always uses the real API. Debug routes
  `store`, `store-detail`, `store-sources`, `store-downloads` must work with the real
  backend too (use the LAN/hosted store on device; `store-detail` selects the first item
  when present). Never ship placeholder/fictional catalog counts or "COMING SOON" text
  in the real screens.
- **Error mapping and retry.** Friendly-map all Part XII §6 names
  (`catalog_fetch_failed`, `catalog_signature_invalid`, `package_unsupported_format`,
  `package_signature_invalid`, `package_hash_mismatch`, `api_too_new`, `arch_mismatch`,
  `insufficient_space`, `not_entitled`, `install_failed`); show Retry/Back, log raw
  worker message once, use `shell_toast_push`/`shell_set_toast` + tones; errors are
  non-fatal and the worker leaves existing installs intact. Show cached items when a
  refresh fails over an existing cache (non-blocking error banner + Retry) instead of
  blanking the catalog.
- **Visual/UX consistency.** Follow `docs/stitch-screen-contract.md`,
  `playos-stitch-screen`, `shell_tokens.h`/`shell_theme`, `xmb_font_scale` + per-user
  text size, theme/contrast/OLED variants, reduce-motion; `xmb_draw_hint_row` is a no-op
  so inline keycaps/labels; all draw dimensions fractional/`u`; 60 fps; Lucide icons
  (add the six missing SVGs listed above with the pinned Lucide commit/mapping).
- **Screen map/contract docs.** Update `docs/stitch-screen-contract.md` (rows for Store,
  Store Detail, Store Sources, Store Downloads + debug/PERF names; Store placeholder
  status removed; Library provider note) and `playos-shell/AGENTS.md`; update
  `playos-shell-spec.md` Store and Downloads sections in the same change set.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 119 — PlayOS Store Shell Screens, Navigation and
Download/Install UX.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-119.md (complete
refreshed contract/design/gotchas). Also read playos-spec/src/{playos-shell-spec,
store-client,marketplace}.md, Sprint-24/117/118/78/116, playos-shell/AGENTS.md,
playos-shell/docs/stitch-screen-contract.md, include/{shell.h,shell_screen_state.h},
src/{main.c,shell_screen_state.c,screen_store.c,screen_home.c,screen_library.c,
screen_library_view.c,screen_network_view.c,downloads.c,downloads.h,library_placeholder.c,
input.c,shell_tokens.h,xmb_ui.h}, tools/check-screen-wiring.sh, tests/* and
playos-platform-api/include/playos/playos_store.h.

S24 P2 is DONE (2026-12-27): the shell builds against libplayos 0.8.0 with the real
playos_store_* API (list/add/remove sources, list_items, async refresh/install/update/
uninstall, poll events; one active request; no pause/cancel). S117/S118 hosted store
(store.playos.dev) is live. Do not implement worker/network code in the shell; call the
real API and poll events in main.c.

DELIVERABLE: real SCREEN_STORE (catalog with source pill/hero/grid/list/states) + new
SCREEN_STORE_DETAIL, SCREEN_STORE_SOURCES, SCREEN_STORE_DOWNLOADS wired in enum/main/
PERF/debug/hud/busy/state resets; pure store_model/store_backend with mock provider for
tests/dev + real API calls; source add (ID/Name/URL/key OSK) / remove / select / refresh;
Download & Install / Update / Play / View Downloads / Uninstall with confirmations,
progress/errors mapped from Part XII §6, and a QUEUED queue item model (one worker
request at a time, auto-start next, shared global persisted downloads queue ids=app_id;
no Pause/Stop for active game items; System update item keeps its actions); shared
touch tap helper + touch parity; real Library provider replacing library_placeholder
(S119-T7) so Store installs appear in SCREEN_LIBRARY and launch via SCREEN_GAME_DETAIL;
six missing Lucide SVGs added; remove placeholder/COMING SOON/fictional store data;
docs/Stitch contract/AGENTS/spec updated; `check-screen-wiring.sh` + all shell ctests
pass. On the Ally: screenshot/OCR every screen/state, controller+touch walkthrough,
queue persistence across shell reboot, and live E2E against store.playos.dev (published
com.playos.s24-devtest) + LAN store.
```

---

## Decisions locked

1. **Four Store screens in `playos-shell`:** `SCREEN_STORE` (catalog/browse; existing
   enum, real implementation replaces placeholder), `SCREEN_STORE_DETAIL` (game detail and
   actions), `SCREEN_STORE_SOURCES` (store sources management + Add Store), and
   `SCREEN_STORE_DOWNLOADS` (download queue). All are OpenXMB/Stitch-contract screens with
   debug routes `store`, `store-detail`, `store-sources`, `store-downloads`, PERF scenes
   `store`, `store_detail`, `store_sources`, `store_downloads`, state structs in
   `shell_screen_state.h` + resets, `hud_owns`/`busy` hooks in `main.c`, and wiring
   checked by `tools/check-screen-wiring.sh`.
2. **Navigation:** Home Store tile → `SCREEN_STORE`. Catalog D-pad focuses items; Up from
   the top row enters the topbar (Games section highlighted; B/topbar behavior unchanged);
   A opens `SCREEN_STORE_DETAIL`; X opens `SCREEN_STORE_DOWNLOADS`; Y opens
   `SCREEN_STORE_SOURCES`; Left/Right on the source pill cycles configured sources;
   Enter on a source with no cache (or Retry/empty state) calls `refresh_catalog`;
   Sources A selects + refreshes. B from any Store sub-screen returns to `SCREEN_STORE`
   (preserving Store selection/scroll/source); B from `SCREEN_STORE` returns
   `SCREEN_HOME` preserving Home state. Detail/Sources/Downloads record their origin
   screen in state. Modal confirm dialogs consume B as cancel. Touch taps mirror
   controller actions.
3. **Catalog/data model:** pure-C `store_model.c/.h` holds views derived from the real
   `PlayOSStoreSource`/`PlayOSStoreItem` structs (no catalog JSON parsing in production):
   source records, item view fields (`app_id`, `name` fallback `app_id`, version, size,
   description, source id, icon key, status/action/error/percent/phase), queue mapping,
   status/action label mapping, size formatting, selection/scroll/grid cursor clamps,
   source input validation helpers, and Part XII §6 error→friendly text mapping. Status
   uses `PlayOSStoreItem.installed` (0/1/2) and `installed_version` plus queue state
   (QUEUED/ACTIVE/PAUSED/FAILED/STOPPED/COMPLETED); no shell semver comparison. A
   `store_backend` provider seam wraps the real `playos_store_*` API; a deterministic mock
   provider is used by host tests and dev-only debug screens (`PLAYOS_STORE_MOCK=1` +
   `/etc/playos/devd.enable`; production default = real API). Optional `icon_url`/empty
   name/description fallbacks; never crash on API errors/unknown values; catalog
   `generated_at` is not available and is not displayed.
4. **Actions:** Detail primary action (A) depends on state: not installed / no queue item
   → **Download & Install** (queue id=`app_id`, kind `"game"`, action `"install"`; calls
   `playos_store_install(store_id, app_id)` when it can start, otherwise queues as
   `QUEUED`); update available (`installed==2`) → **Update** (action `"update"`, calls
   `playos_store_update(app_id)`; `not_entitled` → friendly message + offer Download &
   Install); installed current (`installed==1`) → **Play** (existing
   `playos_trusted_launch_game`/`SCREEN_GAME_DETAIL` launch path; no direct exec);
   busy/queued/downloading/installing → **View Downloads** (no duplicate); failed/paused/
   stopped → **Retry** (re-queue). X = **Uninstall** (installed only; confirm modal; calls
   `playos_store_uninstall(app_id)`; saves untouched; disabled while a store request is
   active; removes inactive queue entry after completion). Show inline A/B/X labels,
   status badges, progress and error with Retry. The shell never writes
   `/data/games`, `/data/downloads`, `/data/entitlements` or `stores.json`.
5. **Downloads queue:** reuse `shell_downloads_*` and `/data/config/downloads.json` (no
   second queue store). Add `SHELL_DOWNLOAD_QUEUED` plus optional persisted fields
   `source[64]`, `action[16]`, `version[32]` (v1 JSON compatible: QUEUED saves as
   PAUSED+`step="queued"` and restores on load; ACTIVE→PAUSED/`"interrupted"` stays;
   ACTIVE/PAUSED/QUEUED never evicted; 8-item cap unchanged). Shell runs **one** store
   worker request at a time (S24 `-EBUSY`): a confirmed action either starts the request
   immediately and marks the item ACTIVE, or marks it QUEUED; on terminal COMPLETE/ERROR
   the next oldest QUEUED game item auto-starts (retry on `-EBUSY` next tick). Event
   mapping: `CATALOG_READY` reload catalog; `DOWNLOAD_PROGRESS` percent→queue
   `step="download"`, done_bytes derived; `INSTALL_PROGRESS` 50/100→step `"install"`;
   `COMPLETE`→complete (+refresh Library); `ERROR`→fail with Part XII code (+toast/log).
   `SCREEN_STORE_DOWNLOADS` lists all queue items (game items primary): D-pad selection;
   A/Right action menu for `kind="game"`: no Pause/Stop on ACTIVE/QUEUED (QUEUED:
   Remove), Retry+Remove for PAUSED/FAILED/STOPPED, Remove for COMPLETED; for
   `kind="update"` keep Pause/Resume/Stop/Remove delegating to update flow; X clears
   completed; B back. Queued/paused items survive leaving the screen and shell/Ally
   reboot; Retry/Resume re-queues via the API. Share the action-list/apply helper with
   Network Downloads.
6. **Sources:** read/list/add/remove through `playos_store_list_sources/add_source/
   remove_source` (never hand-edit `stores.json`). Add Store prompts four OSK fields —
   Store ID, Name, Catalog URL, Public key (base64/64-hex) — validates URL scheme (HTTPS;
   HTTP only with `/data/config/allow-http-store`), key syntax and safe id/duplicate
   errors inline, lets the API normalize/authorize, then reloads and selects+refreshes
   the new source. List shows name/id, catalog URL, key prefix (fingerprint not exposed),
   active marker; A selects+refreshes, X adds, Y removes/disables (confirm; warn on
   official/last source); B back. Removing the last source shows the Store empty state
   with Add Store. Active source is shell state (default first source, e.g. `official`;
   persists across Store sub-screens, resets to first on shell restart; no new config
   file). Cache dirs for removed sources are left to the worker/root (shell never deletes
   `/data/*`). Refresh on Store enter when `list_items` returns `-ENOENT`; keep cached
   items and show a non-blocking error + Retry when a refresh fails.
7. **Library/launch integration:** add **S119-T7**: replace
   `library_placeholder_provider()` in `screen_library_view.c` with a real installed-game
   provider backed by `screen_library_load(s, true)`/`s->game_*` (`library_entry`:
   id/title/version/size/source "Local", `installed=1`, `demo=0`), real icons via
   `screen_library_draw_icon` (Lucide/placeholder fallback), A sets
   `s->selected_game_index` and opens `SCREEN_GAME_DETAIL` (existing launch flow), B
   Home; remove the fictional placeholder entries/strings and update tests/docs (retire
   or empty the Demos filter; keep All/Installed meaningful). Store-installed games then
   appear in the existing Library and Home recent after refresh/re-entry; offline
   `/data/games/<id>` drop-in launch is unchanged; saves/cache untouched.
8. **Touch and visual/accessibility:** add a shared one-frame touch tap latch/helper in
   `shell.h`/`main.c` (current touch only handles the topbar user pill and Library
   search), and use fractional hit rectangles for every visible Store control (source
   pill, cards/rows, inline action buttons, modal buttons, queue/source rows); taps
   select/activate exactly like controller input and are ignored while the OSK is open.
   Tap parity is required; drag/swipe scrolling may be parked explicitly. Follow
   `docs/stitch-screen-contract.md` + `playos-stitch-screen` skill, `shell_tokens.h`/
   `shell_theme`/`icon_registry`; add the six missing pinned Lucide SVGs (`plus`,
   `trash-2`, `refresh-cw`, `triangle-alert`, `package`, `package-check`) with the pinned
   Lucide commit in the LICENSE list; theme/accent/contrast/OLED, reduce-motion, per-user
   text size, no-op `xmb_draw_hint_row` replaced by inline A/B/X labels, fractional
   dimensions, 60 fps; no placeholder/fictional cards/`COMING SOON` strings remain.
9. **Shell-only scope:** no worker/network/install implementation in the shell; S24 owns
   `playos_store.h`/worker/worker events/default store/image, S117/S118 own the hosted
   API/VPS. The shell calls libplayos APIs only (no direct `/run/playos` IPC, no blocking
   I/O on the render thread); the shared `shell_downloads` queue and real Library provider
   remain in `playos-shell`.

---

## Design

### Screen map / navigation

```text
HOME (Games/Media/Network/Settings top nav; Store tile)
  └── STORE [SCREEN_STORE / store]  (origin reset to HOME)
       ├── Source pill (Left/Right cycles configured sources; Y → Sources)
       ├── Catalog grid/list (status: INSTALL / UPDATE / QUEUED / DOWNLOADING n% /
       │   INSTALLING / INSTALLED / ERROR; loading/empty/offline/error + Retry)
       ├── A → STORE DETAIL [SCREEN_STORE_DETAIL / store-detail]
       │       ├── A: Download & Install / Update / Play / View Downloads / Retry
       │       ├── X: Uninstall (confirm modal; saves kept; disabled while busy)
       │       └── B → STORE (preserves selection/scroll/source)
       ├── X → STORE DOWNLOADS [SCREEN_STORE_DOWNLOADS / store-downloads]
       │       ├── list: title, subtitle, state/phase/percent/bytes/error
       │       ├── A/Right: actions (game: Retry/Remove; active none; update: Pause/
       │       │   Resume/Stop/Remove)
       │       ├── X: clear completed; B → STORE (origin preserved)
       └── Y → STORE SOURCES [SCREEN_STORE_SOURCES / store-sources]
               ├── list: name/id, URL, key prefix, active marker
               ├── A: select & refresh; X: Add Store (ID, Name, URL, key OSK);
               │   Y: remove/disable (confirm); B → STORE
```

- Store states: `loading` while `refresh_catalog` runs; `loaded`; `empty` (no items —
  friendly message + Retry/Add Store); `error` (mapped Part XII §6 error + Retry);
  `offline` (refresh failed → show cached items if present, else empty/error + Retry).
  `list_items` `-ENOENT` = no cache yet → auto-refresh on enter; after `CATALOG_READY`
  call `list_items` again. No `generated_at` freshness UI (not in API); show active
  source name/id + key prefix and shell-side refresh state.
- Detail shows name/icon, version, size, source, description, installed version/status,
  action label/button, inline progress/phase/error, confirm modal for uninstall; busy
  states disable duplicate actions; `not_entitled` offers Download & Install fallback;
  if the item disappears after refresh/uninstall, B/toast back to Store.
- Downloads screen reuses the existing downloads list visual/semantics from Network
  Downloads (shared queue), with the same action-menu pattern (`A`/Right opens actions,
  confirm/cancel, `X` clear completed, `B` back) and progress/percent/step/error text;
  empty state when no items. Game vs update action rules are in Decision 5.
- Touch: shared tap helper + fractional hit rects mirror every controller target; OSK
  owns input while open; B/back remains controller/OSK cancel.

### State, runtime and backend (`playos-shell`)

- `include/shell.h`: add `SCREEN_STORE_DETAIL`, `SCREEN_STORE_SOURCES`,
  `SCREEN_STORE_DOWNLOADS` to `enum playos_screen`; prototypes
  `screen_store_*_enter/update/draw` + `_hud_owns`/`_busy`; add the four state fields
  (`store`, `store_detail`, `store_sources`, `store_downloads`) to `struct playos_shell`;
  add `shell_input_touch_tap(...)`/tap latch and `screen_store_busy` accessor.
- `include/shell_screen_state.h` + `src/shell_screen_state.c`: define
  `struct shell_store_state`, `struct shell_store_detail_state`,
  `struct shell_store_sources_state`, `struct shell_store_downloads_state` (source list
  cache, active store id, item view array/count, selection/scroll, loading/error,
  detail app_id/store_id/origin, sources cursor/modal/OSK field/input buffers, downloads
  cursor/top/actions/origin); add all four `*_state_reset()` hooks (zero state; do not
  name helper structs `shell_*_state` without resets).
- `src/store_model.c/.h` (pure, host-testable): conversions/views over
  `PlayOSStoreSource`/`PlayOSStoreItem`, status/action/badge derivation from
  `installed`/`installed_version` + queue state, size formatting, source input
  validation (safe id, URL https/http marker, base64/64-hex key syntax), error→text
  mapping (all Part XII §6 names), queue id/action/kind mapping, selection/scroll/grid
  clamp, source cycling. No JSON parsing of production catalog/stores files.
- `src/store_backend.c/.h` (provider seam): function table (`list_sources`, `add_source`,
  `remove_source`, `list_items`, `refresh_catalog`, `install`, `update`, `uninstall`,
  `poll`) with real provider calling `playos_store_*`; deterministic mock provider
  compiled in but selected only when `PLAYOS_STORE_MOCK=1` and
  `/etc/playos/devd.enable` exists (host tests set the env). Production/default = real
  API. `shell_store_tick(s)` drains events bounded per tick (called from `main.c` even
  when not on a Store screen), updates queue/store state, auto-starts next QUEUED item,
  and refreshes Library on completion (defer while suspended).
- `src/downloads.c/.h`: add `SHELL_DOWNLOAD_QUEUED`, optional fields
  `source[64]`, `action[16]`, `version[32]`, queue/start helpers (or extend existing
  begin/state helpers), JSON v1-compatible persistence (QUEUED ↔ PAUSED+step `"queued"`),
  eviction guard includes QUEUED, `active_count`/`finished_count` semantics reviewed;
  extend `tests/test_downloads.c` + `tests/test_shell_state.c`.
- `src/screen_store.c` (rewrite), `src/screen_store_detail.c`,
  `src/screen_store_sources.c`, `src/screen_store_downloads.c`; shared draw helpers from
  `xmb_ui`/tokens; use `store_backend`/`store_model`; add `screen_store_*_hud_owns` and
  `screen_store_busy`; `screen_store_busy` true while a store request/refresh is active
  or the screen animates/needs progress redraw; add the new screens to `main.c`
  `hud_owned` and `busy` chains.
- `src/screen_network_view.c`: factor/reuse the shared Downloads action list/apply for
  `kind="update"` + game queue actions (or keep Network Downloads forwarding to the
  shared helper); keep `NET_TAB_DOWNLOADS` working.
- `src/main.c`: add enter/update/draw/PERF/debug cases for the four screens; debug
  routes `store-detail`/`store-sources`/`store-downloads`; poll `shell_store_tick` in the
  loop; `shell_switch_screen` enter cases; `hud_owned` + `busy`; touch latch/helper.
- `src/screen_library_view.c` + `library_model`/provider (S119-T7): real installed-game
  provider, selection opens Game Detail, remove placeholder strings/provider; keep
  offline drop-in behavior; update tests.
- `assets/xmb/icons/lucide`: add `plus.svg`, `trash-2.svg`, `refresh-cw.svg`,
  `triangle-alert.svg`, `package.svg`, `package-check.svg` (pinned commit
  `2f44fd7ca3943a86f73de4416ab316c8261eb232`, update LICENSE list).
- CMake: add new sources + `tests/test_store_model.c` (and optional
  `test_store_backend.c`) to shell tests; `tools/check-screen-wiring.sh`; docs
  `AGENTS.md`/`docs/stitch-screen-contract.md`/`playos-shell-spec.md`.

### Queue/runtime flow

```text
Store enter: list_sources → active = state.active or first; list_items(active)
  -ENOENT → refresh_catalog(active) → CATALOG_READY → list_items; COMPLETE → loaded
Refresh failure: keep cached items when present; show error + Retry; otherwise empty/error
Detail A (install/update): preflight queue (existing active/queued → View Downloads;
  full of non-evictable → toast); if store worker idle: start API + queue ACTIVE; else
  queue QUEUED (source/action/version saved). On -EBUSY keep QUEUED and retry next tick.
Events: CATALOG_READY → list_items(store); DOWNLOAD_PROGRESS → progress(step download,
  percent, done=percent*size/100); INSTALL_PROGRESS 50/100 → step install; COMPLETE →
  complete + refresh Library + list_items; ERROR → fail(code) + toast/log; then start
  oldest QUEUED item (install/update by saved action).
Uninstall: confirm → playos_store_uninstall(app_id); busy disabled; COMPLETE → remove
  inactive queue entry + refresh Library/list_items; ERROR → toast.
Queue load: ACTIVE→PAUSED/interrupted; PAUSED+step=="queued"→QUEUED; Retry re-queues.
```

### Visual / Stitch

- Use OpenXMB kit (`xmb_ui`, `shell_tokens.h`, `shell_theme` accent slots, render SDF
  primitives, `shell_icons_draw_lucide`/`icon_registry`) and S78 contract. No dedicated
  Stitch Store design exists; implement the OpenXMB Store language consistent with the
  existing placeholder layout/tokens and record the four Store screens in
  `docs/stitch-screen-contract.md` (map + gap register), removing the placeholder
  status. All dimensions fractional/`u`; inline A/B/X hints (not `xmb_draw_hint_row`);
  toast/tones; theme/contrast/OLED; per-user text scale; reduce-motion; touch tap rects.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Rewrite `screen_store.c`, add `screen_store_detail.c`, `screen_store_sources.c`, `screen_store_downloads.c`; `store_model.c/.h` + `store_backend.c/.h` (real API + mock seam); `shell.h` enum/prototypes/states/touch helper; `shell_screen_state.{h,c}` resets; `main.c` enter/update/draw/PERF/debug/hud/busy/store tick/touch latch; `downloads.{c,h}` QUEUED/fields/persistence + tests; shared Downloads actions; real Library provider + remove placeholder strings (`screen_library_view.c`/`library_placeholder`); add six Lucide SVGs + LICENSE list; CMake host tests (`test_store_model`, extended `test_downloads`/`test_shell_state`/`test_library_*`); docs `AGENTS.md` + `docs/stitch-screen-contract.md`. |
| `playos-spec` | Update `playos-shell-spec.md` Store + Downloads sections to the real screens/queue semantics; Sprint 119 status/Result; roadmap/SUMMARY; cross-link S24/S117/S118. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins only. |

No worker/network/platform-api/image-code changes in this sprint (S24 owns them; the
shell builds against libplayos 0.8.0 already in the 0.3.43 image).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S119-T1 | Spec/design refresh: `playos-shell-spec.md` Store + Downloads sections, `docs/stitch-screen-contract.md` map/gap register + debug/PERF names, `AGENTS.md`, icon/touch/themes checklist | `playos-spec`, `playos-shell` | done |
| S119-T2 | Pure `store_model` + `store_backend` seam/mock: API struct→view mapping, status/action from `installed`/`installed_version` + queue state, source validation helpers, error→friendly text, selection/scroll/grid, size labels; mock fixture provider; host tests | `playos-shell` | done |
| S119-T3 | `SCREEN_STORE` real catalog screen: source pill/hero/grid/list, loading/empty/error/offline states + Retry, auto-refresh on `-ENOENT`/missing cache, navigation (A detail, X downloads, Y sources, B home, source Left/Right, D-pad/topbar/touch) | `playos-shell` | done |
| S119-T4 | `SCREEN_STORE_DETAIL`: item detail, Download & Install / Update / Play / View Downloads / Retry actions, `not_entitled` fallback, Uninstall confirm, progress/errors, launch/library hooks | `playos-shell` | done |
| S119-T5 | `SCREEN_STORE_SOURCES`: list/select+refresh/add (ID+Name+URL+key OSK validation)/remove sources, active mark, empty/error states, back navigation | `playos-shell` | done |
| S119-T6 | `SCREEN_STORE_DOWNLOADS` + queue integration: `SHELL_DOWNLOAD_QUEUED` + source/action/version fields (v1-compatible persistence), one worker request at a time + auto-start next, worker event/progress mapping in `main.c` (`shell_store_tick`), game vs update action rules/shared helper, reboot persistence, Library refresh | `playos-shell` | done |
| S119-T7 | Real installed-library provider: replace `library_placeholder_provider()` in `screen_library_view.c` with provider over `screen_library_load(s,true)`/`s->game_*` (icons, size, A→`SCREEN_GAME_DETAIL`, filters, empty state), remove fictional entries/Strings, update tests/docs; offline drop-in unchanged | `playos-shell` | done |
| S119-T8 | Wiring/visual/accessibility pass: enum/prototypes/main/PERF/debug/hud/busy/state resets, shared touch tap helper + Store hit rects, `check-screen-wiring.sh`, tokens/theme/text size/add six Lucide SVGs/touch/reduce-motion, remove all placeholder strings, docs/contract/AGENTS, full host ctest | `playos-shell` | done |
| S119-T9 | Device E2E on the Ally (0.3.43+ image with S24 worker + `store.playos.dev` + LAN store): screenshots/OCR every screen/state, controller+touch walkthrough, Download & Install/Update/Play/Uninstall, queue persistence across shell reboot, tamper/offline/space/not_entitled errors, library visibility; record evidence/parked | `playos-shell`, `playos-spec` | done (Ally E2E; touch/OSK-typed/LAN UI/error-state device checks parked — Result) |
| S119-T10 | Close-out: Result write-up, pins, roadmap/SUMMARY/STATUS, parked checks | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `SCREEN_STORE` is the real catalog (no fictional cards/"COMING SOON"/toast); Home
   Store tile opens it; it shows the active source, catalog games with icon/name/version/
   size and status badge derived from the S24 API (`installed`/`installed_version` +
   queue state), auto-refreshes when no cache exists, handles loading/empty/offline/error
   with Retry (cached items kept on refresh failure), and supports A detail, X downloads,
   Y sources, B Home, Left/Right source switching; controller + touch both work.
2. `SCREEN_STORE_DETAIL` shows game metadata/status and executes the state-appropriate
   action: **Download & Install** (queues id=app_id, kind `"game"`, action `"install"`),
   **Update** (`playos_store_update`, `not_entitled` fallback to Install), **Play**
   (existing `playos_trusted_launch_game`/Game Detail path), **View Downloads**, or
   **Uninstall** (confirm modal, worker uninstall, saves untouched); progress/phase/errors
   are visible and duplicate actions are prevented; B returns to Store preserving
   selection; touch works on actions/modals.
3. `SCREEN_STORE_SOURCES` lists configured sources with URL/key prefix/active mark,
   selects+refreshes, adds a store via OSK Store ID/Name/URL/public-key fields with
   inline validation (safe id, HTTPS or dev marker HTTP, 32-byte Ed25519 key, duplicate
   `-EEXIST`), removes/disables with confirm (warn on official/last), shows empty state;
   persists through the S24 `playos_store_*` API; B returns to Store; touch works.
4. `SCREEN_STORE_DOWNLOADS` shows the global `shell_downloads_*` queue (game items with
   `app_id` ids + `QUEUED`/source/action, update item preserved), live progress/phase/
   bytes/error, action menu (game: Retry/Remove for paused/failed/stopped, Remove for
   queued/completed, no Pause/Stop for active; update: Pause/Resume/Stop/Remove), X clear
   completed, B back; one store worker request at a time with queued items auto-starting;
   queued/paused items survive leaving Store and a shell/device reboot (paused/retryable,
   ACTIVE→PAUSED interrupted, QUEUED preserved via v1-compatible JSON); completed installs
   refresh Library; no second download store is introduced.
5. All Part XII §6 error classes map to friendly UI text with Retry/Back (and
   `not_entitled` offers Install); tampered catalog/package, offline, insufficient space
   and install failures leave the installed game intact; failed/completed downloads never
   leave a half-installed `/data/games/<id>`; no shell process touches `/run/playos`
   sockets, worker internals, `/data/games`, `/data/downloads`, `/data/entitlements` or
   `/data/config/stores.json` outside the `playos_store_*` API and queue helpers.
6. `tools/check-screen-wiring.sh`/ctest `screen_wiring` pass with the four Store screens
   (enum/prototypes/definitions/main enter-update-draw/PERF scenes/debug routes/state
   resets; plus `hud_owns`/`busy` in `main.c`); shell host build + full ctest pass
   (including `test_store_model`, `test_downloads`, `test_shell_state`,
   `test_library_model`/`test_library_view`); real Library provider from T7 shows
   installed/offline `/data/games` titles and launches them via Game Detail; placeholder
   strings/fictional provider removed; `docs/stitch-screen-contract.md` and
   `playos-shell/AGENTS.md` map the new screens/statuses/debug/PERF names; six Lucide SVGs
   added; `playos-shell-spec.md` Store + Downloads sections match; no hardcoded pixels,
   controller+touch parity (tap), theme/text-scale/reduce-motion/Lucide respected, 60 fps.
7. On the Ally (0.3.43+ with S24 worker + S117/S118 store): full walkthrough evidence
   (screenshots/OCR per screen/state, controller+touch, Download & Install → progress →
   Library → Play, Update, Uninstall, queue reboot persistence, hosted + LAN source,
   tamper/offline/space/not_entitled errors) recorded; Result/pins/roadmap/STATUS
   updated; parked checks noted.

---

## Test Strategy

- **Host C (`ctest` in `playos-shell`):** `test_store_model` (API struct→view/status from
  `installed`/`installed_version` + queue states, source validation helpers, error→text
  mapping for all Part XII names, version/size/status labels, selection/grid/scroll clamp,
  queue id/kind/action mapping, mock fixture provider), extended `test_downloads`
  (`SHELL_DOWNLOAD_QUEUED`, source/action/version persistence + v1-compatible QUEUED ↔
  PAUSED+step round-trip, ACTIVE→PAUSED, eviction/caps, Retry/re-queue ordering,
  `clear_completed`), extended `test_shell_state` (four Store state resets), extended
  `test_library_model`/`test_library_view` (real provider entries, empty/filters),
  `tools/check-screen-wiring.sh` (`screen_wiring` ctest); shell host build clean
  `-Wall -Wextra`, existing suites green. Mock/backend fixture tests are deterministic and
  network-free; no exported SDK needed. The S24 worker/API layer is already covered by
  `playos-runtime` `test-verify`, `playos-marketplace` `test-worker` and
  `playos-platform-api` `test_store`.
- **Mock/debug UI:** run shell with `PLAYOS_STORE_MOCK=1` (+ dev marker) and
  `PLAYOS_DEBUG_SCREEN=store`, `store-detail`, `store-sources`, `store-downloads` for
  screenshot/OCR/state checks (host headless or Ally hot-swap); test loading/empty/error/
  progress/confirm/not_entitled states. Production/default build ignores the mock env
  without the dev marker.
- **LAN loop:** with S24 worker + `playos store serve`/fixture server and
  `/data/config/allow-http-store`, install/update/uninstall over LAN; verify queue/QUEUED
  auto-start and reboot persistence; tamper/offline errors.
- **Hosted store (S118):** `https://store.playos.dev` source with S24 worker; use the
  published `com.playos.s24-devtest` (1.0.0/1.1.0/1.2.0) or publish a new test package
  via `playos publish`, browse/download/install/update on the Ally.
- **Device (ROG Ally):** shell hot-swap (per `rogallydeveloper`/`playos-stitch-screen`)
  and image rebuild check; controller + touch walkthrough of every screen/state;
  screenshot/OCR evidence; queue persistence across shell restart/reboot; saved data
  untouched; Library entry + Play; tamper/offline/space/not_entitled error handling;
  production image sanity (no mock data/debug defaults).
- **Unverified/parked:** Stitch designs if not created are marked in the contract gap
  register; drag/swipe touch scrolling unless implemented; real paid/account content;
  S24 pause/cancel (not in API; active game item actions deferred as specified).

---

## Risks

| Risk | Mitigation |
|---|---|
| Missing screen wiring/state resets breaks `screen_wiring` ctest | Follow S78 checklist; add enum/prototypes/definitions/main cases/PERF/debug/routes/reset + hud_owns/busy together; avoid `shell_*_state` names on helper structs; run checker + full ctests |
| Blocking I/O or direct IPC in shell | Worker owns network/disk; shell calls `playos_store_*` + polls events via `shell_store_tick`; mock/provider seam; no `/run/playos` or `/data` catalog file access |
| One worker request (`-EBUSY`) vs multi-item download queue | Explicit `QUEUED` state + save `source`/`action`/`version`, single active request, auto-start next, retry `-EBUSY`, disable duplicate/uninstall-while-busy; tests for ordering/persistence |
| No pause/cancel API for active game installs | Game ACTIVE/QUEUED have no Pause/Stop; only Retry/Remove for inactive states; System `update` item keeps existing Pause/Resume/Stop actions; document deferred cancel |
| Duplicate/conflicting download queues with System updates | Reuse `shell_downloads_*`/`/data/config/downloads.json`, ids=app_id vs `"update"`, shared save/dirty path, 8-item cap rules, v1-compatible QUEUED encoding, shared action helper, tests |
| Library is a fictional placeholder provider | S119-T7 replaces `library_placeholder_provider()` with the real installed-games provider; test `test_library_model`/`test_library_view`; offline drop-in unchanged |
| Touch has no shared helper today | Add `shell_input_touch_tap` latch in main.c + fractional hit rects in every Store screen; OSK suppresses screen input; controller remains the fallback |
| Source list needs id/name not returned by any metadata fetch | Add Store prompts four OSK fields (ID, Name, URL, key), pre-validates, API authoritative (`-EEXIST`/`-EINVAL`), no URL-derived invented ids |
| Back-navigation/state loss between Store screens | Explicit origins in state, preserved cursor/scroll/source, modal B cancels, tests for navigation state; B never exits unexpectedly |
| Worker/API or hosted store down | Real cached items shown with non-blocking refresh error + Retry; empty/error states; mock seam for UI; device E2E with real store; no fake production data |
| Catalog/package trust/error UX | Worker verifies signatures/hashes; shell maps Part XII §6 names with Retry/Back and `not_entitled` fallback; tamper/offline/space tests; no shell writes to games/downloads |
| Touch/OSK/theme/text-scale/icon regressions | Fractional layout, tap rects, OSK reused, six Lucide SVGs added with pinned commit, theme/accent/contrast/OLED/text-size/reduce-motion verification on Ally screenshots |
| Scope creep into worker/API or Stitch-only dependency | Shell sprint only; mock seam + OpenXMB tokens; spec updates in playos-spec; S24/S117/S118 own backend |

---

## Result

**Closed:** 2026-12-28 — `playos-shell` `d678ec6` (Store screens/model/backend/runtime/
queue/touch/real Library/Lucide/docs/tests), `46c3216` (Store heading/source-pill overlap),
`11aa1f8` (uninstall gated on installed items; Sources/Downloads spacing; cleaner Store
subtitle), `687462c` (Library paging beyond 16 real entries), `c55ea4e` (clear uninstall
message on completion/error). Companion fix: `playos-init` `e272920` clears the compositor's
expected game when a program exits before presenting; this was exposed by the S24 test
package (which exits without a Wayland frame) leaving the foreground stuck in
`GAME_STARTING` and refusing shell OSK requests. Close-out: spec/memorymap/pins.

- **Host:** `playos-shell` builds cleanly and **28/28 ctest suites** pass (`store_model`,
  `downloads` with QUEUED/fields/v1-compatible round-trip/eviction, `shell_state` four Store
  reset hooks, `library_model`/`library_view`, `screen_wiring`); `check-screen-wiring.sh`
  reports 23/23 enum screens wired (prototypes, enter/update/draw, PERF scene, debug route,
  state reset). `playos-init` **18/18** tests pass after `e272920`.
- **Ally device E2E** (0.3.43, kernel 7.4.0, hot-swapped shell sha `89a24566…` + assets;
  debug routes used one at a time and removed afterwards):
  - Real `store.playos.dev` official catalog loaded (PlayOS Store Test 1.2.0, 14.3 KB,
    INSTALL); Store, Store Detail, Store Sources and Store Downloads screenshots/OCR
    verified; controller A opened Detail, B/back worked.
  - Download & Install: toast "Game installed", badge INSTALLED, Play/Uninstall actions;
    worker log `installed app=com.playos.s24-devtest store=official version=1.2.0`.
  - Play: trusted launch accepted (`LaunchGameAck`, init spawned PID 959, exited code 0).
  - Real Library: 25 installed `/data/games` titles rendered with real icons/sizes/source
    `Local` (placeholder provider removed); "PlayOS Store Test" appeared and A opened
    Game Detail; fixed grid paging to full 64-entry capacity.
  - Uninstall: confirm modal → worker `uninstalled` → `/data/games/com.playos.s24-devtest`
    removed, badge/actions reverted to INSTALL, stale message cleared.
  - Sources/Downloads: official source URL/key prefix/Active shown; Add Store raised OSK
    ("Add Store ? Store ID (1/4)"); queue persisted across a full Ally reboot
    (`/data/config/downloads.json`, System Update v0.3.41 completed).
  - Layout bugs found and fixed on device: heading/source-pill overlap, Sources/Downloads
    subtitle-card collisions, Uninstall offered on not-installed items.
- **Parked checks:** touch injection (devd has no touchscreen injection; tap latch/rect
  parity covered by host tests and code review); completing the four OSK Add Store fields /
  remove-source validation on device (virtual keyboard/gamepad input is not delivered to the
  overlay OSK; host `store_model` validation tests cover safe id/URL/key/duplicate paths, and
  the OSK request/raise was verified); LAN source add/refresh/install and tamper/offline/
  space/`not_entitled` UI error states in the S119 shell (worker/API verified in S24; shell
  mapping covered by `test_store_model`); Update action on device (official item already at
  latest 1.2.0; host model covers update); QUEUED auto-start/reboot persistence on device
  (completed queue persistence verified across reboot; `test_downloads` covers QUEUED
  encode/decode/activate/requeue/eviction); production image rebuild carrying S119 and
  `playos-init` `e272920` (pinned; build next).
