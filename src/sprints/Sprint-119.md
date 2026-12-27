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

**Status:** 🟡 Specified (2026-12-27) — implementation not started.

**Sequencing:** Shell UI work (T1–T7) can start in parallel with
[Sprint 24](Sprint-24.md) P2 (worker/`playos_store.h`) and [Sprint 117](Sprint-117.md)/
[Sprint 118](Sprint-118.md) (hosted store) using a host-testable fake/mock store backend;
T8 device E2E requires S24-T6/T7/T9 (worker, store API, default store record/image) and
S118 (`https://store.playos.dev`). Depends on Sprint 78 (Stitch screen contract /
`check-screen-wiring.sh`), Sprint 116 Lucide icon pack, Sprint 60/68/72/79 shell
tokens/theme/text scale, Sprint 23/114 shared downloads queue/Network Downloads.
Touches `playos-shell` (new Store screens/models/state/tests/docs), `playos-spec`
(`playos-shell-spec.md` Store section, this sprint, Result), `playos-memorymap`
(close-out). No image/refdistro code change except validation/hot-swap; no worker/API
changes (S24 owns them).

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
  `screen_library_view.c:597` still has "Placeholder — Store download coming soon" text.
- **Screen wiring guard.** `tools/check-screen-wiring.sh` (ctest `screen_wiring`) requires
  for every `SCREEN_*` enum: `screen_<name>_enter/update/draw` prototype in `shell.h`,
  definition under `src/`, cases in `main.c` for enter/update/draw, a `shell_perf_scene()`
  mapping, a `shell_debug_screen_override()` route, and (for any `struct shell_*_state` in
  `shell_screen_state.h`) a declared+defined `<state>_reset()` in `shell_screen_state.c`.
  Update `docs/stitch-screen-contract.md` screen map and `playos-shell/AGENTS.md`.
- **Navigation model.** `shell_switch_screen(s, screen)` sets `previous_screen`/
  `current_screen` and runs the target's enter logic; there is no deep stack — screens
  explicitly return to their logical parent (usually `SCREEN_HOME`) and preserve selection
  in their state. `SCREEN_STORE` currently has no `struct shell_store_state`; a new state
  struct + reset hook is required. Topbar focus uses `shell_topbar_focus_enter(s)`.
- **Input/touch.** Controller helpers: `shell_input_button_pressed(s, PLAYOS_BUTTON_SOUTH/
  EAST/WEST/NORTH/DPAD_*/...)` (SOUTH=A, EAST=B, WEST=X, NORTH=Y; check exact names in
  `input.c`/existing screens); `shell_ui_tone_play(s, SHELL_TONE_MOVE/CONFIRM/BACK/ERROR)`;
  touch is handled in `main.c`/screens via Raylib touch; OSK text entry is used by
  Network/Time/Account/Registration screens. Navigation is controller-only; keyboard is
  allowed only in dev text-entry (OSK). No mouse/keyboard navigation code.
- **Shared download queue already exists.** `src/downloads.{c,h}` is a pure-C global,
  device-wide, persisted queue at `SHELL_DOWNLOADS_STORE_PATH =
  "/data/config/downloads.json"` using the S102 durable store (`playos-runtime/store.h`):
  up to `SHELL_DOWNLOAD_MAX` (8) items with `id`, `kind` ("update", "game", …), `title`,
  `subtitle`, state `ACTIVE/PAUSED/COMPLETED/FAILED/STOPPED`, `percent`, `size_bytes`,
  `done_bytes`, `step`, `error`, timestamps, order; load/save/dirty with atomic
  temp+fsync+rename + `.bak`; active entries loaded after reboot become
  paused/interrupted; functions `shell_downloads_begin/progress/complete/fail/pause/
  resume/stop/remove/clear_completed`, counts/at/active_at. Today fed by the System update
  flow (`screen_system.c`, `main.c` update events); Network's Downloads sub-view
  (`screen_network_view.c`, `NET_DL_ACT_*` action menu, `dl_cursor/dl_top` state in
  `shell_screen_state.h`) lists it with A/Right action menu, X clear completed, B back.
  `downloads.h` explicitly says the Store/game downloader can reuse the queue later.
  Host tests exist (`tests/test_downloads.c`).
- **Store API/worker (S24) is not yet implemented:** `playos_store.h` (Part XII §3:
  `playos_store_list_sources/add_source/remove_source`, `refresh_catalog`, `install`,
  `update`, `uninstall`, `playos_store_poll`, events/errors) does not exist in
  `playos-platform-api/include/playos/` yet; `playos-store-worker` does not exist in the
  image yet; `/data/config/stores.json`, `/data/downloads`, `/data/entitlements` are
  created by S24-T9/init. The shell sprint must design a pure-C model + provider seam
  (`store_model`/mock backend) that calls the S24 `playos_store_*` API once available and
  uses deterministic fixtures in host tests/debug builds; do not touch the worker socket
  directly (`/run/playos/...`) from the shell.
- **Hosted store contract (S117/S118):** `store.playos.dev` exposes
  `/api/v1/marketplace/store` (store metadata + public key), signed
  `/api/v1/marketplace/catalog.json` (catalog-v1; items `app_id`, `type`, `version`,
  `size`, `sha256`, `url`, `min_api`, optional `name`, `description`, `icon_url`), package
  URL `https://store.playos.dev/packages/<app_id>/<version>/<app_id>-<version>.gpk`. LAN
  stores use the same `catalog.json` via `playos store serve` (HTTP dev override).
- **Visual system:** `shell_tokens.h` tokens, `xmb_ui` backdrop/topbar/scene chrome,
  `shell_theme` palettes/accent slots, per-user text size scale, reduce-motion, Lucide
  icons via `icon_registry`/`shell_icons_draw_lucide` (33 pinned SVGs; add any missing
  pinned Lucide SVGs + registry mappings per S116), inline A/B/X/Y button labels (footer
  hints are retired; use bottom space), all dimensions as fractions/`u = H/720`, 60 fps
  target. `docs/stitch-screen-contract.md` defines canonical screen map/debug/PERF routes
  and the Stitch→token mapping; no dedicated real Store design exists yet (placeholder
  only).

### Gotchas that will cost hours

- **Wiring guard catches half-wired screens.** Every new `SCREEN_*` needs: enum in
  `shell.h`, `enter/update/draw` prototypes + definitions, `main.c`
  enter/update/draw/debug routes, `shell_perf_scene()` name, and state + reset hook in
  `shell_screen_state.h/.c`; also add the debug-screen alias and update
  `docs/stitch-screen-contract.md`. Run `tools/check-screen-wiring.sh`/ctest
  `screen_wiring` and full shell ctest before claiming a screen done.
- **Back stack is per-screen.** `shell_switch_screen` only records `previous_screen`;
  implement explicit parents and preserve cursor/scroll/source selection: Store Detail,
  Store Sources, Store Downloads → `SCREEN_STORE`; `SCREEN_STORE` → `SCREEN_HOME`
  (Home preserves `home.tile`/focus/nav). B never logs out or exits unexpectedly; on a
  confirm modal B cancels the modal, not the screen. Do not rely on `previous_screen` for
  deep chains (pass an origin field in Store state if Downloads can be reached from more
  than one Store screen).
- **No blocking I/O / no direct IPC in the shell.** Catalog refresh, downloads, and
  install run in the S24 worker; the shell calls `playos_store_*` (weak/API calls) and
  drains `playos_store_poll()` each update tick (pattern: cloud worker `cloud_worker.c`).
  Never fork/exec or `curl` on the render thread; never open `/run/playos/*.sock`; no
  synchronous file/big-JSON parsing each frame (load catalog once per refresh, parse in
  the background/provider callback/host worker).
- **Download queue concurrency and persistence.** Reuse `shell_downloads_*` with
  **global device-wide persistence** (`/data/config/downloads.json`, not per profile):
  store item ids = `app_id` (never reuse `"update"`); keep the queue's 8-item cap/eviction
  rules (never evict active/paused); `main.c` already loads/saves dirty queue each frame
  and on exit — reuse that plumbing; after reboot active items are surfaced paused/
  interrupted (user can Retry/Resume); integrate worker progress events into
  `shell_downloads_progress/complete/fail` and phases (`Queued`, `Downloading xx%`,
  `Installing`, `Installed`, error text); do not duplicate a second queue store.
- **Install/update/uninstall ownership stays in the worker/init.** The shell only calls
  `playos_store_install/update/uninstall` and renders events; never write `/data/games`,
  `/data/downloads`, `/data/entitlements` or the store DB from the shell; after
  completion/re-entry refresh Library (`screen_library_load(s, true)` or the existing
  refresh path) so the title appears in `SCREEN_LIBRARY`/Home; Play launches through the
  existing shell game-launch flow/manifest path (do not exec games or duplicate
  launch/sandbox logic).
- **Status derivation and version compare.** Map catalog item + installed `/data/games/
  <app_id>/manifest.json` version + queue/worker state into UI states:
  `NOT_INSTALLED`, `DOWNLOADING/QUEUED/INSTALLING` (from queue/worker),
  `INSTALLED`, `UPDATE_AVAILABLE` (catalog version differs/newer — define deterministic
  semver-ish compare with fallback inequality; cover in model tests), `FAILED` (error
  string), `UNINSTALLING`. Catalog entries may omit `name`/`description`/`icon_url` —
  fall back to `app_id`, version-only, generated/placeholder icon; never crash on unknown
  JSON/extra fields (`json_util` tolerant parsing); filter unsupported `type`/`min_api`
  at worker/catalog layer but ignore unknown types gracefully.
- **Sources screen and `stores.json`.** Read/modify sources through `playos_store_list_
  sources/add_source/remove_source` (S24) backed by `/data/config/stores.json`; never
  hand-edit the file if the API exists; Add Store validates URL scheme (`https://`, or
  `http://` only under the S23/S24 dev override) and a base64/raw 32-byte Ed25519 public
  key, rejects duplicates/empty names; show key fingerprint/prefix + catalog URL; switch
  active source on the catalog (source pill) and in the sources list; removing the last
  source shows the empty state (warn/confirm) rather than crashing; use the existing OSK
  for URL/key entry (masked for none, keyboard allowed only via OSK).
- **Errors map to Part XII §6 names.** `catalog_fetch_failed`,
  `catalog_signature_invalid`, `package_unsupported_format`, `package_signature_invalid`,
  `package_hash_mismatch`, `api_too_new`, `arch_mismatch`, `insufficient_space`,
  `not_entitled`, `install_failed` — display friendly text + Retry/Back; log the raw
  worker error to `/data/log/` (worker log) without spamming; errors are non-fatal and
  never leave half-installed `/data/games/<id>`; toasts use `shell_toast_push`/`shell_set_toast`
  + tones.
- **Visual/UX consistency.** Follow `docs/stitch-screen-contract.md`/`playos-stitch-screen`
  skill: tokens (`XMB_*`, `shell_accent_rgb`), `xmb_font_scale` + per-user text size,
  Lucide icons, no footer hint bar (inline A/B/X/Y labels), theme/contrast/OLED variants,
  reduce-motion transition; all draw dimensions from fractions/`u`; no new hardcoded
  pixels; 60 fps. Touch must mirror every controller path (tap card/row/button, scroll);
  touch hit tests must scale with `u`.
- **Debug/test seam.** Add deterministic debug screens (`store`, `store-detail`,
  `store-sources`, `store-downloads`) and a mock/fixture store backend for host tests and
  `PLAYOS_DEBUG_SCREEN` screenshots/OCR without a live worker; production path uses the real
  `playos_store_*` backend. Document how to force the mock in dev (env/config read once,
  not in production default). Never ship placeholder/fictional store data or "COMING SOON"
  text in the real screen.
- **Stitch screen contract.** If Stitch designs are produced/updated, record labels in
  `docs/stitch-screen-contract.md` (rows for Store, Store Detail, Store Sources, Store
  Downloads) and map to shell names/debug/PERF scenes; if no new Stitch design is
  available, implement from the existing OpenXMB/Stitch token contract and mark it in the
  contract/gap register. Remove the placeholder status lines.
- **Library placeholder.** Remove `"Placeholder — Store download coming soon"` from
  `screen_library_view.c` and ensure a Store-installed title appears via the existing
  Library scan; do not alter offline `/data/games/<id>` drop-in behaviour.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 119 — PlayOS Store Shell Screens, Navigation and
Download/Install UX.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-119.md (complete
contract/design/gotchas). Also read playos-spec/src/{playos-shell-spec,store-client,
marketplace}.md, Sprint-24/117/118/78/116, playos-shell/AGENTS.md,
playos-shell/docs/stitch-screen-contract.md, include/{shell.h,shell_screen_state.h},
src/{main.c,shell_screen_state.c,screen_store.c,screen_home.c,screen_library_view.c,
screen_network_view.c,downloads.c,downloads.h,input.c,shell_tokens.h,xmb_ui.h},
tools/check-screen-wiring.sh and the shell tests.

WORK ISOLATED: implement the Store screens/navigation/models/tests/docs in playos-shell
(and spec updates in playos-spec); S24 owns the worker/playos_store.h/catalog backend in
playos-marketplace/playos-platform-api/playos-runtime, S117/S118 own the hosted service.
Use the S24 playos_store_* API once available; use a fake/mock store backend for host tests
and debug screens until then. Do not implement worker/network code in the shell, do not
block the render thread, and do not touch /run/playos sockets. Keep B always back and
controller+touch parity.

DELIVERABLE: SCREEN_STORE (catalog with source pill/hero/grid/states) + new
SCREEN_STORE_DETAIL, SCREEN_STORE_SOURCES, SCREEN_STORE_DOWNLOADS wired in enum/main/
PERF/debug/state resets; pure store_model + mock backend + host tests; source add/remove/
select via OSK and catalog switch; Download & Install / Update / Play / Uninstall with
confirmations and progress/errors mapped from Part XII §6; shared global persisted
downloads queue integration (ids=app_id, survives screens/reboot), Downloads action menu
consistent with Network; Library refresh/entry and launch; remove placeholder text;
docs/Stitch contract/AGENTS updated; `check-screen-wiring.sh` + all shell ctests pass.
On the Ally: screenshot/OCR every screen/state, controller+touch walkthrough, queue
persistence across shell reboot, and live E2E against store.playos.dev (S118) + LAN store
(S24 worker) when available.
```

---

## Decisions locked

1. **Four Store screens in `playos-shell`:** `SCREEN_STORE` (catalog/browse; existing
   enum, real implementation replaces placeholder), `SCREEN_STORE_DETAIL` (game detail and
   actions), `SCREEN_STORE_SOURCES` (store sources management + Add Store), and
   `SCREEN_STORE_DOWNLOADS` (download queue). All are OpenXMB/Stitch-contract screens with
   debug routes `store`, `store-detail`, `store-sources`, `store-downloads`, PERF scenes
   `store`, `store_detail`, `store_sources`, `store_downloads`, state structs in
   `shell_screen_state.h` + resets, and wiring checked by `tools/check-screen-wiring.sh`.
2. **Navigation:** Home Store tile → `SCREEN_STORE`. Catalog D-pad focuses items; Up from
   the top row enters topbar (`shell_topbar_focus_enter`); A opens `SCREEN_STORE_DETAIL`;
   X opens `SCREEN_STORE_DOWNLOADS`; Y opens `SCREEN_STORE_SOURCES`; Left/Right on the
   source pill/catalog switches the active configured store. B from any Store sub-screen
   returns to `SCREEN_STORE` (or the recorded Store origin for Downloads), B from
   `SCREEN_STORE` returns `SCREEN_HOME` preserving Home state. Selections/scroll/source
   are preserved when returning to a parent screen; modal confirm dialogs consume B as
   cancel. Touch taps mirror these actions.
3. **Catalog/data model:** pure-C `store_model.c/.h` holds the parsed signed catalog items,
   source records, installed-state mapping (`installed` from `/data/games/<app_id>/
   manifest.json`), selection/scroll, version comparison, status badges, size formatting
   and error mapping; a provider seam (`store_backend`) wraps `playos_store_*` (real) or a
   deterministic mock fixture (host tests/debug). Keep parsing tolerant (`json_util`);
   catalog `catalog-v1` fields only, optional name/description/icon fallbacks; no new
   catalog schema. `min_api`/type unsupported items are hidden/flagged; never crash on
   missing fields.
4. **Actions:** Detail primary action (A) depends on state: not installed/not queued →
   **Download & Install** (queues id=`app_id` in `shell_downloads_*`, calls
   `playos_store_install`; worker downloads → verifies → installs automatically, progress
   phases Queued/Downloading/Installing/Installed); update available → **Update**
   (`playos_store_update`, queue/download/install, atomic swap + rollback); installed →
   **Play** (existing shell launch flow with `/data/games/<id>` manifest); busy/queued/
   downloading/installing → **View Downloads** (no duplicate install). X = **Uninstall**
   (installed only; confirm modal; calls `playos_store_uninstall`; saves untouched). B
   back. Show inline A/B/X labels/status/error and Retry where applicable.
5. **Downloads queue:** reuse the existing global device-wide `shell_downloads_*` queue
   and `/data/config/downloads.json` (persisted via S102 durable store, shared with the
   System update queue; item ids = `app_id`; `kind = "game"`); progress/status from worker
   events (`playos_store_poll`); `SCREEN_STORE_DOWNLOADS` lists the queue (all items, game
   items primary) with D-pad selection, A/Right action menu (Pause/Resume/Stop/Retry for
   failed/Remove), X clear completed, B back; states/phases/errors rendered; queued items
   survive leaving the screen and shell/Ally reboot (active items load paused/interrupted;
   Retry/Resume re-queues via worker). No second queue store.
6. **Sources:** read/list/add/remove via `playos_store_*` backed by
   `/data/config/stores.json` (S24), with a mock seam for tests; Add Store flow prompts
   URL then public key via the existing OSK, validates scheme (HTTPS; HTTP only with the
   dev override) and Ed25519 public key, rejects duplicates/invalid input with inline
   error/toast; list shows name/id, catalog URL, key fingerprint, active marker; A
   selects/refreshes, X adds, Y removes/disables (confirm; warn on official/last source);
   B back.
7. **Library/launch integration:** Store-installed games appear in the existing Library
   (and Home recent) after refresh/re-entry with no extra wiring; remove
   `screen_library_view.c` placeholder text; Play uses the existing game launch path
   (compositor/lifecycle) and does not exec directly; offline `/data/games/<id>` drop-in
   install still works; saves/cache are never touched by Store actions.
8. **Visual/accessibility:** follow `playos-shell/docs/stitch-screen-contract.md` +
   `playos-stitch-screen` skill and `shell_tokens.h`/`shell_theme`/`icon_registry`; Lucide
   icons for store/download/install/update/play/uninstall/refresh/add/remove/error (add
   pinned SVG + registry mappings if missing); themed/accent/contrast/OLED,
   reduce-motion, per-user text size, controller+touch, no footer hint bars, all
   dimensions fractional, 60 fps; no hardcoded pixels; no placeholder/fictional cards or
   "COMING SOON" strings remain.
9. **Shell-only scope:** no worker/network/install implementation in the shell; S24
   owns `playos_store.h`/worker/worker events/default store/image, S117/S118 own the
   hosted API/VPS. The shell calls libplayos APIs only (no direct `/run/playos` IPC, no
   blocking I/O on the render thread).

---

## Design

### Screen map / navigation

```text
HOME (Games/Media/Network/Settings top nav; Store tile)
  └── STORE [SCREEN_STORE / store]
       ├── Source pill (Left/Right switches configured store; Y → Sources)
       ├── Hero/featured + catalog grid/list (status badges: INSTALL / UPDATE /
       │   DOWNLOADING n% / INSTALLED / ERROR)
       ├── A → STORE DETAIL [SCREEN_STORE_DETAIL / store-detail]
       │       ├── A: Download & Install / Update / Play / View Downloads
       │       ├── X: Uninstall (confirm modal; saves kept)
       │       └── B → STORE
       ├── X → STORE DOWNLOADS [SCREEN_STORE_DOWNLOADS / store-downloads]
       │       ├── list: title, subtitle, state/phase/percent/bytes/error
       │       ├── A/Right: actions (Pause/Resume, Stop, Retry, Remove)
       │       ├── X: clear completed (B → STORE)
       └── Y → STORE SOURCES [SCREEN_STORE_SOURCES / store-sources]
               ├── list: source name/id, URL, key fingerprint, active marker
               ├── A: select & refresh; X: Add Store (URL + key OSK); Y: remove/disable
               └── B → STORE
```

- Store states: `loading` spinner/text while `refresh_catalog` runs; `loaded`; `empty`
  (no items — friendly message + Retry/Add Store); `error` (mapped Part XII §6 error +
  Retry); `offline` (fetch failed → cached/empty + Retry). Catalog freshness
  (`generated_at`) shown subtly; source name/key short id.
- Detail shows icon (cached/placeholder), name, version, size, source, description,
  installed version/status, action label/button, progress/phase/error; confirm modal for
  uninstall; busy states disable duplicate actions.
- Downloads screen reuses the existing downloads list visual/semantics from the Network
  Downloads pane (shared queue), with the same action-menu pattern (`A`/Right opens action
  list, confirm/cancel, `X` clear completed, `B` back) and progress/percent/step/error
  text; empty state when no items.

### State and model (`playos-shell`)

- `src/store_model.c/.h` (pure C, host-testable): `struct store_item_view` (app_id, name,
  version, size, description, source id, icon, status/action/error/percent/phase),
  catalog parsing (`json_util`), installed-status derivation from manifests,
  version compare, source records, selection/grid cursor/scroll clamp, size formatting,
  status/action label mapping, error->friendly text mapping, queue item id/kind mapping.
- `src/store_backend.c/.h` (or provider in `screen_store.c`): wraps `playos_store_*`
  (list/add/remove sources, refresh catalog, install/update/uninstall, poll events) with
  weak/link-safe guards until S24-T7 lands; mock backend for host tests/debug (`store`
  fixtures) selected only in dev/test.
- `include/shell_screen_state.h`: `struct shell_store_state`, `struct shell_store_detail_state`,
  `struct shell_store_sources_state`, `struct shell_store_downloads_state` with reset
  hooks (`shell_store_state_reset` etc.) wired in `shell_screen_state.c`; keep selection/
  scroll/origin; include `shell.h` enum `SCREEN_STORE_DETAIL`, `SCREEN_STORE_SOURCES`,
  `SCREEN_STORE_DOWNLOADS`, prototypes, `main.c` enter/update/draw/debug/PERF cases.
- `src/screen_store.c` (rewrite), `src/screen_store_detail.c`,
  `src/screen_store_sources.c`, `src/screen_store_downloads.c` new screens; shared draw
  helpers/tokens; update `src/screen_library_view.c` placeholder removal; Home tile route
  unchanged (`SCREEN_STORE`).
- Worker event integration in `main.c` update loop: poll `playos_store_poll()` (S24-T7/
  worker) each tick, translate catalog/install/progress/error events into
  `shell_downloads_*` and Store state, trigger `screen_library_load(s, true)` when an
  install completes; queue save remains via existing dirty-save path; log worker errors.
- CMake: add new sources + `tests/test_store_model.c` (and maybe
  `test_store_views.c`) to shell host test target/ctest; `tools/check-screen-wiring.sh`
  passes; update docs/AGENTS.

### Visual / Stitch

- Use existing OpenXMB kit (`xmb_ui`, `shell_tokens.h`, `shell_theme` accent slots,
  `render_draw_*` SDF primitives, `shell_icons_draw_lucide`/`icon_registry`) and the
  S78 contract; if new Stitch screens are made (Store Home, Detail, Sources, Downloads),
  fetch via Stitch MCP per `playos-stitch-screen` skill and record them in
  `docs/stitch-screen-contract.md`; otherwise keep the OpenXMB Store language
  consistent with the existing placeholder's layout/tokens but replace all static
  fictional content with live catalog/state. All dimensions fractional/`u`; inline
  A/B/X/Y labels; toast/tones; theme/contrast/OLED; per-user text scale; reduce-motion;
  touch hit areas.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Rewrite `screen_store.c`, add `screen_store_detail.c`, `screen_store_sources.c`, `screen_store_downloads.c`; `store_model.c/.h` + mock/backend seam; enum/prototypes/main wiring/PERF/debug/state resets in `shell.h`/`shell_screen_state.{h,c}`/`main.c`; extend shared downloads queue integration (game ids/events) and remove library placeholder; Lucide icons/registry additions; CMake host tests (`test_store_model` etc.); docs `AGENTS.md` + `docs/stitch-screen-contract.md`. |
| `playos-spec` | Update `playos-shell-spec.md` Store section to the real screens/navigation; Sprint 119 spec/status/Result; roadmap/SUMMARY; cross-link S24/S117/S118. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins only. |

No worker/network/platform-api/image-code changes in this sprint (S24 owns them).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S119-T1 | Spec/design refresh: `playos-shell-spec.md` Store section, Stitch screen contract/map + debug/PERF names, icon/theme/touch checklist | `playos-spec`, `playos-shell` | not started |
| S119-T2 | Pure `store_model` + backend seam/mock: catalog parse, installed/update/queued/error status derivation, source records/validation, selection/scroll/grid, version compare/size labels; host tests | `playos-shell` | not started |
| S119-T3 | `SCREEN_STORE` real catalog screen: source pill/hero/grid/list, loading/empty/error/offline states, navigation (A detail, X downloads, Y sources, B home, D-pad/topbar/touch) | `playos-shell` | not started |
| S119-T4 | `SCREEN_STORE_DETAIL`: item detail, Download & Install / Update / Play / View Downloads actions, Uninstall confirm, progress/errors, launch/library hooks | `playos-shell` | not started |
| S119-T5 | `SCREEN_STORE_SOURCES`: list/select/refresh/add (URL+key OSK validation)/remove sources, active mark, empty/error states, back navigation | `playos-shell` | not started |
| S119-T6 | `SCREEN_STORE_DOWNLOADS` + queue integration: shared `shell_downloads_*` game entries, worker event/progress mapping in `main.c`, actions (pause/resume/stop/retry/remove/clear), reboot persistence, library refresh | `playos-shell` | not started |
| S119-T7 | Wiring/visual/accessibility pass: enum/prototypes/main/PERF/debug/state resets, `check-screen-wiring.sh`, tokens/theme/text size/Lucide icons/touch/reduce-motion, remove placeholder strings, AGENTS/contract docs, host ctest | `playos-shell` | not started |
| S119-T8 | Device E2E on the Ally (with S24 worker + S117/S118 `store.playos.dev` + LAN store): screenshots/OCR every state, controller+touch walkthrough, Download & Install/Update/Play/Uninstall, queue persistence across shell reboot, tamper/offline/space errors, library visibility; record evidence/parked | `playos-shell`, `playos-spec` | not started |
| S119-T9 | Close-out: Result write-up, pins, roadmap/SUMMARY/STATUS, parked checks | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `SCREEN_STORE` is the real catalog (no fictional cards/"COMING SOON"/toast); Home Store
   tile opens it; it shows the active source, catalog games with icon/name/version/size
   and status badge, and handles loading/empty/offline/error states with Retry; A opens
   detail, X opens downloads, Y opens sources, B returns Home, Left/Right switches
   configured sources; controller + touch both work.
2. `SCREEN_STORE_DETAIL` shows game metadata/status and executes the state-appropriate
   action: **Download & Install** (adds queue item id=app_id and calls worker install),
   **Update**, **Play** (existing launch flow), **View Downloads**, or **Uninstall**
   (confirm modal, worker uninstall, saves untouched); progress/phase/errors are visible
   and duplicate actions are prevented; B returns to Store preserving selection.
3. `SCREEN_STORE_SOURCES` lists configured sources with URL/key fingerprint/active mark,
   selects/refreshes, adds a store via OSK URL + public key validation (duplicate/invalid
   errors), removes/disables with confirm, shows empty state; persists through the S24
   `playos_store_*` source API/`stores.json`; B returns to Store.
4. `SCREEN_STORE_DOWNLOADS` shows the global `shell_downloads_*` queue (game items with
   `app_id` ids, update item preserved), live progress/phase/bytes/error, action menu
   (Pause/Resume, Stop, Retry, Remove), X clear completed, B back; queued items survive
   leaving Store and a shell/device reboot (paused/retryable), and completed installs
   refresh/enter Library; no second download store is introduced.
5. All Part XII §6 error classes map to friendly UI text with Retry/Back; tampered
   catalog/package, offline, insufficient space and install failures leave the installed
   game intact; failed/completed downloads never leave a half-installed `/data/games/<id>`;
   no shell process touches `/run/playos` sockets, worker internals, `/data/games` or
   `/data/config/downloads.json` outside the documented API/queue helpers.
6. `tools/check-screen-wiring.sh`/ctest `screen_wiring` pass with the four Store screens
   (enum/prototypes/definitions/main enter-update-draw/PERF scenes/debug routes/state
   resets); shell host build + all existing/new ctests pass (incl. `test_store_model`,
   `test_downloads`); `docs/stitch-screen-contract.md` and `playos-shell/AGENTS.md` map
   the new screens/statuses; placeholder strings removed; `playos-shell-spec.md` Store
   section matches; no hardcoded pixels, controller+touch parity, theme/text-scale/
   reduce-motion/Lucide respected, 60 fps target.
7. On the Ally (with S24 worker + S117/S118 store): full walkthrough evidence
   (screenshots/OCR per screen/state, controller+touch, Download & Install → progress →
   Library → Play, Update, Uninstall, queue reboot persistence, hosted + LAN source, tamper/
   offline errors) recorded; Result/pins/roadmap/STATUS updated; parked checks noted.

---

## Test Strategy

- **Host C (`ctest` in `playos-shell`):** `test_store_model` (catalog parsing with
  `json_util`, status/action derivation, version compare, source validation, selection/
  grid/scroll, size/error labels, queue id/kind mapping), extend `test_downloads`
  (game items/persistence/caps/pause/resume/complete/fail/retry) and `test_shell_state`
  (new Store states/resets); `tools/check-screen-wiring.sh` (`screen_wiring` ctest);
  shell host build clean `-Wall -Wextra` (existing test suites stay green). Mock backend
  fixtures make tests deterministic and network-free; no exported SDK needed.
- **Mock/debug UI:** run shell with the mock backend + `PLAYOS_DEBUG_SCREEN=store`,
  `store-detail`, `store-sources`, `store-downloads` for screenshot/OCR/state checks
  (host headless or Ally hot-swap); test loading/empty/error/progress/confirm states.
- **LAN loop:** with S24 worker + `playos store serve` on workstation and HTTP dev
  override, install/update/uninstall over LAN; verify queue/reboot persistence.
- **Hosted store (S118):** `https://store.playos.dev` source with S24 worker; publish a
  test game via `playos publish`, browse/download/install/update on the Ally.
- **Device (ROG Ally):** shell hot-swap (per `rogallydeveloper`/`playos-stitch-screen`)
  and image rebuild check; controller + touch walkthrough of every screen/state;
  screenshot/OCR evidence; queue persistence across shell restart/reboot; saved data
  untouched; Library entry + Play; tamper/offline/space error handling; production image
  sanity (no mock data/debug defaults).
- **Unverified/parked:** no worker/API live path until S24-T6/T7/T9 land (mock seam
  evidence recorded); Stitch designs if not created are marked in the contract gap
  register.

---

## Risks

| Risk | Mitigation |
|---|---|
| Missing screen wiring/state resets breaks `screen_wiring` ctest | Follow S78 checklist; add enum/prototypes/definitions/main cases/PERF/debug/routes/reset together; run checker + all ctests |
| Blocking I/O or direct IPC in shell | Worker owns network/disk; shell calls `playos_store_*` + polls events; mock/provider seam; no `/run/playos` socket access |
| Duplicate/conflicting download queues with System updates | Reuse existing `shell_downloads_*`/`/data/config/downloads.json`, ids=app_id vs `"update"`, shared save/dirty path, 8-item cap rules, tests |
| Back-navigation/state loss between Store screens | Explicit parents/origin, preserved cursor/scroll/source, modal B cancels, tests for navigation state; B never exits unexpectedly |
| Worker/API not ready (S24) or hosted store down (S118) | Mock backend + LAN store fixtures for UI; T8 gated on S24-T6/T7/T9 + S118; errors/offline states handled; no fake production data |
| Catalog/package trust/error UX | Worker verifies signatures/hashes; shell maps Part XII §6 errors with Retry/Back; tamper/offline/space tests; no shell writes to games/downloads |
| Queue survives reboot but incomplete downloads | Existing queue load marks active as paused/interrupted; Retry/Resume calls worker; persist globally; no half-installs |
| Touch/OSK/theme/text-scale regressions | Fractional layout, touch hit tests, OSK reused, theme/accent/contrast/OLED/text-size/reduce-motion verification on Ally screenshots |
| Scope creep into worker/API or Stitch-only dependency | Shell sprint only; mock seam and OpenXMB tokens; spec updates in playos-spec; S24/S117/S118 own backend |

---

## Result

**Closed:** _pending_ — fill at close-out with screen commits, test counts, wiring check,
Ally screenshots/OCR, controller+touch walkthrough, queue persistence evidence, hosted +
LAN E2E results and parked checks.
