# Sprint 121 — Store Catalog Icons and Device Icon Cache

**Goal:** Display each Store game's real square package icon in the Store catalog and
Store Detail on the ROG Ally. Every game package already carries `manifest.icon`
(`assets/icon.png`); the marketplace already extracts and serves it and the catalog/API
already expose `icon_url`, but the shell ignores `icon_url` and paints one generic Lucide
glyph for every row. This sprint adds a bounded, offline-tolerant icon cache owned by the
store worker, an additive libplayos accessor for cached icons, and real Store icon
rendering with installed-game and Lucide fallbacks — without shell network I/O or shell
access to `/data/stores` paths.

**Primary outcome:** On the ROG Ally against `store.playos.dev`, Store list rows and
Store Detail show the package's own square icon for every catalog item that has an
`icon_url`; icons survive offline/reboot, update when the catalog/version changes, and
fall back cleanly to the installed Library icon and then the Lucide placeholder when an
icon is missing or invalid.

**Status:** 🟢 Done (2026-12-28) — implemented, host-tested and validated on the ROG Ally (see Result).

**Sequencing:** Depends on Sprint 117/118 (hosted store + icon serving), Sprint 24
(worker, catalog cache, `playos_store.h`), and Sprint 119/120/121 predecessor state
(real Store screens and Ally E2E). Touches `playos-marketplace`,
`playos-platform-api`, `playos-tools`, `playos-shell`, `playos-samples`, `playos-spec`;
`playos-refdistro` changes only at close-out pins. No changes to `playos-init`,
`playos-runtime`, `playos-compositor`, or `playos-cloud` are required. Parallel-safe
with Sprint 95 (SDK documentation).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-platform-api playos-tools playos-shell playos-samples playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
- [`playos-spec/src/store-client.md`](../store-client.md) (§3 catalog/API, §4 shell Store)
- [`playos-spec/src/marketplace.md`](../marketplace.md) (icon URLs/serving)
- [`playos-spec/src/playos-shell-spec.md`](../playos-shell-spec.md) (Store screens/icons)
- this sprint
- `playos-marketplace/AGENTS.md`, `playos-platform-api/AGENTS.md`,
  `playos-shell/AGENTS.md`, `playos-tools/AGENTS.md`, `playos-samples/AGENTS.md`
- [`Sprint-24.md`](Sprint-24.md) and [`Sprint-119.md`](Sprint-119.md) for the existing
  catalog cache, worker request protocol, Store UI and fallback conventions.

### State of the world (condensed — still authoritative)

- Each game manifest declares `icon` (for example `"assets/icon.png"`). The sample icons
  are mostly 64×64 PNGs; the `.gpk` package includes the file.
- `marketplaced` already extracts `manifest.icon` from an uploaded `.gpk`, stores it at
  `/srv/marketplace/packages/<app_id>/<version>/icon.png`, serves it at
  `https://store.playos.dev/packages/<app_id>/<version>/icon.png`, and includes
  `icon_url` in the store-key-signed catalog. Catalog schema v1 and
  `playos_verify_catalog()` already accept/validate the optional `icon_url` field.
- `PlayOSStoreItem.icon_url[512]` already exists in
  `playos-platform-api/include/playos/playos_store.h`; `playos_store_list_items()` fills
  it from the cached catalog. The shell's mock backend also fills it.
- `playos-shell/src/screen_store.c` (row icon tile) and `screen_store_detail.c` (card
  icon) currently hard-code Lucide `package`/`store` glyphs and never read `icon_url`.
  Sprint 119 explicitly deferred remote icon fetching because neither the S24 worker nor
  the shell had an icon fetch/cache path.
- `playos-store-worker` (`playos-marketplace/worker/`) is one request per process:
  `refresh-catalog` fetches/verifies the catalog, writes
  `/data/stores/<store_id>/catalog.json` (root-only `0700`, file `0600`), emits
  `catalog_ready`, then `complete`. It owns all store HTTP/disk I/O. Its
  `wk_http_get_memory()` enforces HTTPS (HTTP only with `--allow-http`), protocol and
  redirect limits, TLS verification and a byte cap. `install`/`update` also fetch and
  verify the catalog internally before operating on a package.
- The current official catalog has 26 items; 25 have `icon_url`. The only exception is
  `com.playos.sdk-reference` 1.0.0, whose manifest has no `icon` field yet (the published
  1.0.1 task below adds it and unpublishes the legacy 1.0.0 catalog entry).
- Library icons live at `/data/games/<app_id>/assets/icon.png`; `screen_library.c`
  caches them in `s_game_icons[64]` and draws via `screen_library_draw_icon()` /
  `screen_library_icon_valid()`/`library_live` index helpers.
- `PLAYOS_API_VERSION` is `1`; `playos-platform-api` library/pkg-config version is
  `0.8.0` (`playos_store.h` was added in 0.8.0). Adding a new C function is an additive
  minor bump; do not change existing struct layouts or `PLAYOS_API_VERSION`.

### Gotchas that will cost hours

- **Do not fetch icons from the shell.** Sprint 119 forbids shell network I/O and shell
  access to `/data/stores/*`, `/data/config/stores.json`, `/data/entitlements` or worker
  sockets. The worker fetches and caches; the shell only receives an API-returned cache
  path.
- **Icon failure must never fail a catalog refresh or an install.** The catalog is
  useful without icons; a 404, timeout, bad image, HTTP-on-production URL or oversized
  icon must be logged/skipped and produce fallback rendering only.
- **Do not fetch icons on every install/update catalog revalidation.** Only the explicit
  `refresh-catalog` request should run the icon phase; install/update should keep their
  existing catalog fetch behavior and take the cache as-is.
- **`list_items` collapses multi-version catalogs to the highest version per app_id.**
  Cache icons per `(app_id, version)` and pass the item version to the API; never rely
  on the catalog iteration order for the file name.
- **Path/length safety.** Use the existing safe-id alphabet, but also respect the ABI
  buffer sizes: `store_id` is 64 bytes, `PlayOSStoreItem.app_id` is 128 bytes and
  `PlayOSStoreItem.version` is **32 bytes** (so cached versions are limited to 31
  characters; longer catalog versions are skipped with fallback). Validate all three in
  both worker and API so path names cannot escape `/data/stores/<store_id>/icons/`.
- **Decompression bombs.** A tiny PNG can decode to a huge image. The worker must
  validate PNG/JPEG magic and dimensions before accepting a file (see Decision 4);
  never pass arbitrary bytes to Raylib without a dimension cap.
- **Shell render-thread rules.** Load each icon once per catalog/version into a bounded
  texture cache; never call `LoadTexture` or touch disk in per-frame draw/update paths.
  Handle failed texture loads once (cache the fallback state, do not retry every frame).
  Clear/unload textures on catalog refresh and shell reset so updates replace old icons.
- **Keep the existing Store tile geometry.** Row icon tile is 56u at `screen_store.c`;
  Detail icon tile is 132u at `screen_store_detail.c`; preserve the current spacing,
  layout and inline hints. Rounded-corner clipping/alpha must work on dark/OLED themes.
- **`sdk-reference` has no icon.** Its manifest currently lacks `icon`; task S121-T6 adds
  one, publishes 1.0.1 and unpublishes legacy 1.0.0 so no published catalog item lacks
  `icon_url`. Publishing needs a publisher token; build/verify the `.gpk` first and park
  only the remote republish if no token/network is available.
- **Dev environment and image needed for T7.** The Ally is reachable at `192.168.0.115`
  (devd SSH); use `playos-dev` for hot-swap/screenshots and remember the S119 rule: after
  shell hot-swap/restart, reattach `playos-dev input attach` before injecting controller
  input. Keep `/data/config/shell-debug-screen` removed after visual checks. The current
  0.3.49 image has only a hot-swapped S119 shell; S121 changes `playos-store-worker`,
  `libplayos` (0.9.0) and the shell, so **T7 needs a rebuilt dev image** (or a
  devd/manual bind of worker + libplayos + shell) before device evidence is real; build
  the image once the code tasks are green and record the image/pin hashes.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 121 — Store Catalog Icons and Device Icon Cache.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-121.md — the complete,
agent-ready spec. Also read playos-spec/src/store-client.md, marketplace.md,
playos-shell-spec.md, Sprint-24.md, Sprint-119.md, and the AGENTS.md for every repo you touch.

WORK ISOLATED: implement in playos-marketplace, playos-platform-api, playos-tools,
playos-shell and playos-samples. playos-refdistro is close-out only. Do not change the
Store catalog schema or marketplace upload API; icon_url already exists. Do not let the
shell fetch icons or read /data/stores. Do not break PlayOS_API_VERSION 1 or existing
struct layouts. The close-out task S121-T8 is coordinator-owned — do NOT do it.

DELIVERABLE: worker caches validated, bounded icons for catalog items during explicit
refresh-catalog; additive libplayos icon path accessor; shell Store list/detail renders
real per-game icons with installed-icon and Lucide fallbacks, bounded texture cache and
refresh invalidation; sdk-reference gets an icon and is republished; host tests + Ally
screenshots/OCR prove distinct icons, offline/reboot persistence and graceful fallback.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-marketplace status -sb &&
git -C playos-platform-api status -sb && git -C playos-shell status -sb, then read
playos-marketplace/worker/src/{main.c,http.c,http.h},
playos-platform-api/src/playos_store.c, playos-shell/src/{screen_store.c,screen_store_detail.c,
store_runtime.c,screen_library.c}. Commit per task. Run worker CTest, platform-api CTest,
shell CTest + tools/check-screen-wiring.sh before finishing.
```

---

## Decisions locked

1. **Marketplace stays the icon source of truth.** Packages already contain
   `manifest.icon`; `marketplaced` already extracts and serves it and signs `icon_url` in
   the catalog. No publisher upload API, catalog schema or database migration is added.
   Icon bytes are untrusted UI decoration: the signed catalog authenticates `icon_url`,
   HTTPS authenticates transport, and the worker/shell validate structure; content-hash
   pinning (`icon_sha256`) is explicitly out of scope (future hardening if required).
2. **Worker owns all icon network/disk work.** The icon phase runs only in an explicit
   `refresh-catalog` request, after the verified catalog has been written and
   `catalog_ready` emitted, and before `complete`. `install`/`update` catalog
   revalidation does not run the icon phase. Icon failures are logged and skipped; they
   never emit `ERROR` or fail the catalog refresh.
3. **Cache layout:** icons are written atomically (temp file + `fsync` + rename) under
   `/data/stores/<store_id>/icons/<app_id>/<version>.png` with root-only directories
   (`0700`) and files (`0600`). `store_id`, `app_id` and `version` must match the safe
   character rules in Decision 5; invalid records are skipped. The icon phase prunes
   files not referenced by the just-verified catalog. A cached file is valid input for
   the shell; a failed/oversized/corrupt fetch leaves any previous valid cache file
   untouched.
4. **Icon acceptance bounds:** fetch only `icon_url` values that pass the catalog
   verifier; fetch with the worker's existing TLS/protocol/redirect policy and the
   store's `--allow-http` setting; maximum **2 MiB** per icon; accept **PNG or JPEG**
   only; validate magic bytes and image dimensions **16–1024 px** (width and height)
   before writing. Per-icon fetch has a bounded timeout (connect ≤ 5 s, overall ≤ 15 s);
   at most **256 icons** and a **30 s** total icon phase per refresh; remaining icons are
   skipped and counted. Never decode full pixels in the worker.
5. **Safe record rule (aligned with existing structures):**
   - `store_id`: non-empty, at most 63 characters (field is 64 bytes), first
     `[A-Za-z0-9]`, rest `[A-Za-z0-9._-]`, no `".."`.
   - `app_id`: existing `safe_id` rules (`playos-platform-api`), at most 127 characters
     (field is 128 bytes), same alphabet, no `".."`.
   - `version`: 1–31 characters (matches `PlayOSStoreItem.version[32]`), first
     `[A-Za-z0-9]`, rest `[A-Za-z0-9._+-]`, no `".."`. Catalog versions failing this
     rule are skipped for icon caching with fallback; catalog/install behavior is
     unchanged. The API validates all three with the same rules.
6. **Additive libplayos API, no struct or ABI break:**

   ```c
   #define PLAYOS_STORE_ICON_PATH_MAX 512

   /* Trusted/shell only. Return 0 and write the absolute cached-icon path when a
    * worker-cached icon exists for this store/app/version; -ENOENT when absent;
    * -EINVAL on invalid args, -EACCES for non-root, -EIO on fs error. The caller
    * never constructs paths under /data/stores itself. */
   int playos_store_icon_path(const char *store_id, const char *app_id,
                              const char *version, char *out, size_t out_size);
   ```

   Keep `PLAYOS_API_VERSION` at 1; bump the library/pkg-config version and API minor
   from `0.8.0`/minor 8 to `0.9.0`/minor 9 in `playos-platform-api`
   (`CMakeLists.txt` + `include/playos/playos.h`) and
   `playos-tools/sdk/pkgconfig/playos.pc`; update the SDK/version docs. Do not add fields
   to `PlayOSStoreItem`/`PlayOSStoreEvent`.
7. **Shell rendering and fallback order.** Store list row and Store Detail draw a
   rounded-square icon tile (existing sizes 56u and 132u) using, in order:
   1. cached Store icon for `(store_id, app_id, item.version)` via
      `playos_store_icon_path()` + a bounded texture cache;
   2. installed Library icon for the same `app_id` via the existing Library icon
      lookup/`screen_library_draw_icon()` when installed;
   3. current Lucide `package`/`store` glyph.
   Icon textures are cached by store/app/version (capacity at least 128 entries),
   loaded only on catalog load/complete (or lazily once on first draw), never per frame;
   failures cache the fallback state; refresh/complete and screen/state reset clear
   stale textures. Missing or invalid icons never block interaction or network.
8. **Store screens keep one visual language.** Only icon pixels change (plus fallback
   behavior); row/detail layout, text scale, theme/accent/contrast/OLED and reduce-motion
   behavior stay consistent with S119 and `docs/stitch-screen-contract.md`. No new
   screens, debug routes or PERF scenes are added.
9. **Completeness:** add a 64×64 `assets/icon.png` and `"icon": "assets/icon.png"` to
   `playos-samples/sdk-reference`, bump its package version to `1.0.1`, rebuild/verify,
   publish 1.0.1 and unpublish legacy `com.playos.sdk-reference` 1.0.0 so no published
   official catalog item lacks `icon_url`. Build/verify is always done; the remote
   publish/unpublish step uses a publisher token and is parked only if credentials/network
   are unavailable (record which).
10. **No new runtime/init responsibilities:** `/data/stores` already exists (`0700`);
    the worker creates the `icons/` subdirectory. `playos-runtime` catalog verification
    already copies/validates `icon_url`; no new runtime field is needed.

---

## Design

### End-to-end flow

```text
publisher .gpk (manifest.icon = assets/icon.png)
  -> marketplaced extracts icon -> /packages/<app_id>/<version>/icon.png
  -> signed catalog item.icon_url

device refresh-catalog:
  fetch + verify catalog -> write catalog.json -> emit catalog_ready
  -> for each catalog item with icon_url (bounded, HTTPS-only unless --allow-http)
       fetch <=2 MiB -> validate PNG/JPEG magic + dimensions 16..1024
       -> atomic write /data/stores/<store_id>/icons/<app_id>/<version>.png
     prune cache entries not in the verified catalog
  -> emit complete (catalog success regardless of icon failures)

device shell Store:
  playos_store_list_items() -> PlayOSStoreItem{app_id, version, icon_url, installed}
  playos_store_icon_path(store_id, app_id, version, path, sizeof)
  Store icon texture cache (bounded; keyed store/app/version)
    -> cached store icon | installed Library icon | Lucide package/store fallback
  Store list row (56u tile) + Store Detail (132u tile)
```

### Worker icon phase

- Add a bounded icon-fetch helper in `worker/src/http.c` (or extend
  `wk_http_get_memory()` with an explicit timeout) that uses the same TLS, protocol,
  redirect and `allow_http` checks as catalog/package transport, with the Decision 4
  per-icon limits (connect ≤5 s / overall ≤15 s, ≤2 MiB; icon phase wall-clock budget
  30 s and count cap 256).
- Refactor the call sites: `wk_cmd_refresh()` currently calls `wk_fetch_catalog()` and
  frees `cat` immediately; keep `cat` alive to run `wk_cache_icons()` after the
  `catalog_ready` event and before `wk_success()` (which emits `complete`).
  `wk_cmd_install_update()` must call the catalog-only path (no icon phase).
- Parse the verified `struct playos_verify_catalog` items (`app_id`, `version`,
  `icon_url`) after `catalog_ready`; skip items without `icon_url` or with unsafe ids/
  versions (Decision 5).
- Validate PNG (`\x89PNG\r\n\x1a\n` + IHDR width/height) or JPEG (SOI + SOF dimensions)
  before atomic cache write. Reject anything else; never execute/decode pixels in the
  worker. Keep the header parser in a small pure helper (host-testable) with strict
  bounds checks.
- Write `icons/<app_id>/<version>.png` under the existing `/data/stores/<store_id>`
  directory (`0700` dirs / `0600` files, atomic `wk_write_atomic`), creating/validating
  `icons/` safely; remove stale files/app dirs not present in this catalog without
  following symlinks. Keep worker log lines bounded and include counts
  (`icons cached=N failed=M skipped=K`).
- On `install`/`update`'s internal `wk_fetch_catalog()` call, do not run the icon phase
  (pass an explicit flag or call a catalog-only helper). A catalog refresh in progress
  has one worker process; the existing event/complete protocol remains unchanged.
  `catalog_ready` is still emitted before the icon phase and `complete` after it; the
  shell must not depend on a new event type.

### libplayos API and cache lookup

- Implement `playos_store_icon_path()` in `playos-platform-api/src/playos_store.c`
  using the same trusted-caller check (`caller_trusted()`) and Decision 5 validators as
  `list_items`; compose the deterministic path under `store_data_dir()` (the existing
  `PLAYOS_STORE_DATA_DIR` test override, default `/data`) and use `lstat()` to require a
  regular non-symlink file, returning 0 or `-ENOENT`; reject a short output buffer with
  `-EINVAL`.
- Keep the API read-only (it never creates directories or fetches anything). Because
  `list_items` returns the highest catalog version per app, the shell passes
  `item.version`; old-version files are harmless and are pruned by the worker refresh.
- Update `playos-platform-api/include/playos/playos_store.h`, `include/playos/playos.h`
  (`PLAYOS_API_VERSION_MINOR` 8 → 9), `CMakeLists.txt` library version 0.9.0,
  `playos-tools/sdk/pkgconfig/playos.pc` 0.8.0 → 0.9.0 and the SDK version docs; keep
  `PLAYOS_API_VERSION` 1. Update `playos-spec/src/platform-api.md` §5.11.

### Shell icon cache and rendering

- Add a small shell module (for example `src/store_icon_cache.c/.h`, following
  `cover_registry.c` patterns) with:
  - keys `(store_id, app_id, version)`, capacity ≥ 128, texture + state
    (missing/failed/loaded);
  - lookup/load from a path returned by `playos_store_icon_path()`, using Raylib
    `LoadTexture()` (or `LoadImage`/`LoadTextureFromImage` with explicit failure
    checks); unload on clear/reset and refresh; clear also on source change if the
    capacity is approached;
  - expose an installed-Library lookup helper from `screen_library.c`/`shell.h` (for
    example `int screen_library_find_index(const struct playos_shell *s, const char *app_id)`)
    rather than reaching into a static helper in `screen_library_view.c`; use it for the
    installed-icon fallback;
  - pure/testable key/fallback state helper for host tests (`tests/test_store_icons.c`
    or extension of `test_store_model.c`, registered in CMake).
- `screen_store.c` row: draw the cached Store icon in the existing 56u rounded tile
  with fit/letterbox and subtle border; fallback to installed Library icon, then current
  Lucide glyph. `screen_store_detail.c`: same for the 132u tile. Do not alter row
  heights/text positions/badges/actions.
- Hook invalidation precisely: clear/collect textures in `store_runtime.c` when a
  refresh terminal event completes (before/around `shell_store_load_items()`), when
  `shell_store_load_items()` sees a catalog version change, in `shell_store_init()`/
  shell initialization, and when Store state resets; the Store Detail screen uses
  `d->store_id` / item version when available, else falls back. Do not unload textures
  while referenced by a draw call; cap entries and reload only on catalog/version
  changes.
- Icons are drawn with texture alpha; add a dark tile background consistent with
  `XMB_SURF_LOW`/existing Library cover tiles so light/dark icons remain visible on all
  theme palettes (blue/dark/high-contrast/oled/midnight).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | Worker icon fetch/validate/cache/prune phase in `worker/src/{main.c,http.c,http.h}` (explicit `refresh-catalog` only), bounded transport/timeouts, bounded log summary; extend `worker/tests/test_worker.c` + fixtures for valid PNG/JPEG, missing `icon_url`, 404/malformed/oversize/dimension rejection, HTTPS/HTTP policy, cache prune, and refresh success when icon fetches fail. Verify existing server icon serving/`icon_url` behavior unchanged. |
| `playos-platform-api` | Add `playos_store_icon_path()` + `PLAYOS_STORE_ICON_PATH_MAX` in `include/playos/playos_store.h`/`src/playos_store.c`; validate safe ids/version and trusted caller; extend `tests/test_store.c` (use `PLAYOS_STORE_DATA_DIR` temp fixture); bump library version `0.8.0` → `0.9.0` and `PLAYOS_API_VERSION_MINOR` 8 → 9 (keep `PLAYOS_API_VERSION` 1). |
| `playos-tools` | Bump `sdk/pkgconfig/playos.pc` version to `0.9.0`; update SDK docs/version references that track the library minor. |
| `playos-shell` | Add bounded Store icon texture cache (`src/store_icon_cache.c/.h` or equivalent) + tests; render real icons in `screen_store.c` rows and `screen_store_detail.c` detail card with cached→installed→Lucide fallback; invalidate on refresh/version/reset; wire CMake; update `AGENTS.md`, `docs/stitch-screen-contract.md` and `docs` notes. |
| `playos-samples` | Add `sdk-reference/assets/icon.png` (64×64 PNG) and `"icon": "assets/icon.png"` to `sdk-reference/manifest.json`; bump version to `1.0.1`, build/verify `.gpk`; publish 1.0.1 and unpublish legacy 1.0.0 with a publisher token (build/verify always; remote step parked only if credentials/network unavailable). |
| `playos-spec` | This sprint, `store-client.md` (icon cache layout/API/limits/fallback), `playos-shell-spec.md` (Store icons + fallback), `platform-api.md` §5.11 (new function), `marketplace.md` (icon serving note if needed), roadmap/SUMMARY, Result. |
| `playos-skills` | Close-out update of consolidated references (`marketplace.md`/`sdk.md`/`setup.md`): icon cache/API version 0.9.0, real Store icon behavior, S121 status/evidence; local installed skill refresh. |
| `playos-refdistro` | Close-out pins only (`versions.lock` for spec/shell/platform-api/marketplace/tools/samples); no source/package/image changes expected. Device T7 requires a dev image rebuild carrying the worker/libplayos/shell changes. |
| `playos-runtime`, `playos-init`, `playos-cloud` | No changes required; catalog verification already carries/validates `icon_url`; `/data/stores` is already root-only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S121-T1 | Spec/contract refresh: `store-client.md` icon cache layout/limits/API/fallback, `playos-shell-spec.md` Store icons, `platform-api.md` §5.11, `marketplace.md` notes; register in roadmap/SUMMARY | `playos-spec` | done |
| S121-T2 | Worker icon phase: bounded HTTPS fetch/timeouts + PNG/JPEG header/dimension validation + atomic per-app/version cache + prune + fail-open log summary, `wk_cmd_refresh` keeps catalog alive and emits icons before `complete`, install/update stay catalog-only; HTTP/worker tests with fixtures and error negatives | `playos-marketplace` | done |
| S121-T3 | Additive `playos_store_icon_path()` API + `PLAYOS_STORE_ICON_PATH_MAX`, trusted/id/version validation (`lstat` regular file, `PLAYOS_STORE_DATA_DIR`), `test_store` coverage, version 0.9.0/minor 9 in platform-api + pkg-config/docs | `playos-platform-api`, `playos-tools` | done |
| S121-T4 | Shell Store icon cache module: keyed store/app/version, bounded textures, load/unload/failure fallback, installed-Library lookup helper in `screen_library.c`, pure host tests + CMake | `playos-shell` | done |
| S121-T5 | Shell Store list/detail rendering + refresh/version/reset invalidation + visual/theme checks; update `AGENTS.md`/`docs/stitch-screen-contract.md`; `check-screen-wiring.sh` + full shell ctest | `playos-shell` | done |
| S121-T6 | Add `sdk-reference` icon asset/manifest field, bump 1.0.1, build/verify `.gpk`, publish 1.0.1 and unpublish legacy 1.0.0 (token/network prerequisite; park only remote step if absent) | `playos-samples` | done |
| S121-T7 | Rebuild dev image carrying updated worker + libplayos 0.9.0 + shell; Ally device E2E: refresh official catalog, distinct icons in Store list/detail, update icon switch (Creepy Cavern 1.0.0→1.0.1), missing/invalid/offline fallbacks, reboot persistence, worker log/frame checks; screenshots/OCR + parked notes | `playos-shell`, `playos-spec` | done |
| S121-T8 | Close-out: Result write-up, pins, roadmap/SUMMARY/STATUS/MODULES, `playos-skills` reference update + local skill refresh, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap`, `playos-skills` | done |

---

## Acceptance Criteria (exit)

1. `playos-store-worker refresh-catalog` caches a validated icon for every catalog item
   with a valid `icon_url` at `/data/stores/<store_id>/icons/<app_id>/<version>.png`
   (root-only dirs/files, atomic writes); missing/404/malformed/oversized/out-of-range
   icons and fetch failures are skipped with a bounded log summary and never fail the
   catalog refresh or emit an `ERROR`; icons are not fetched by `install`/`update`;
   stale cache entries not in the verified catalog are pruned.
2. `playos_store_icon_path(store_id, app_id, version, path, size)` returns 0 with the
   expected absolute path for cached icons, `-ENOENT` when absent, `-EINVAL` for unsafe
   input, `-EACCES` for non-root callers; `PLAYOS_API_VERSION` remains 1 and no existing
   struct layout changes; platform-api `test_store`, worker `test-worker`, and
   `playos-tools` version checks pass.
3. Store list rows and Store Detail render each item's own square icon (56u row tile,
   132u detail tile) matching the package's `assets/icon.png`; fallback order is
   cached Store icon → installed Library icon → Lucide `package`/`store`; failed or
   missing icons are cached as fallback and do not retry per frame; catalog refresh/
   version change/reset invalidates and unloads textures; no shell network I/O or
   direct `/data/stores` path construction; host ctest + `check-screen-wiring.sh` pass.
4. All published items in the official `store.playos.dev` catalog have `icon_url`
   (including `com.playos.sdk-reference` 1.0.1; legacy 1.0.0 is unpublished) and their
   `/packages/<app_id>/<version>/icon.png` URLs serve valid images; signed catalog
   verifies. If the publisher token/network was unavailable, the local `.gpk` is built
   and verified and the remote publish/unpublish is explicitly recorded as parked.
5. On the Ally running a rebuilt dev image carrying the new worker, libplayos and shell:
   Store list and Detail screenshots/OCR show distinct per-game icons for at least six
   published samples; Creepy Cavern Crawl 1.0.0→1.0.1 shows the catalog version's icon;
   removing/blocking icon cache or going offline yields the installed Library icon then
   Lucide fallback without UI stalls; cached icons persist across a full reboot; worker
   log summary is bounded; install/update/uninstall/queue/60 fps behavior is unchanged;
   evidence and parked checks are recorded in the Result.
6. Spec docs/Result/roadmap/SUMMARY and close-out pins/memory map are updated;
   `tools/check-sprints.sh` and `mdbook build` (or the spec render check) pass.

---

## Test Strategy

- **Host (`ctest`):** `playos-marketplace/worker` `test-worker` with a local HTTP
  fixture serving a verified catalog + valid PNG/JPEG/malformed/oversized icon URLs
  (covers caching, prune, limits, HTTP policy, fail-open refresh; no external network);
  `playos-platform-api` `test_store` for the new path API (isolated data dir, missing,
  unsafe, non-root); `playos-shell` CTest for the icon cache key/state/fallback logic,
  existing `store_model`, `store_icons`/`screen_wiring`, and full shell suite.
- **QEMU:** not required for the icon code path; run a boot smoke only if an image build
  is already part of the close-out; worker/shell host tests cover the contract.
- **On device (ROG Ally, rebuilt dev image with updated worker/libplayos/shell):**
  build the dev image after T2–T5 pass (the current 0.3.49 image has only the hot-swapped
  S119 shell, not worker/libplayos 0.9.0), then refresh the official catalog over
  `store.playos.dev`, capture Store list/Detail screenshots/OCR, compare icons to
  package `assets/icon.png`, verify version change (Creepy Cavern 1.0.0→1.0.1),
  delete/rename cached files and block network to exercise fallbacks, reboot and verify
  offline cache persistence, inspect bounded worker logs, and check
  install/update/uninstall/60 fps behavior. Production image rebuild/lint remains a
  parked check unless explicitly built.

---

## Risks

| Risk | Mitigation |
|---|---|
| Icon downloads slow or block catalog refresh | Emit `catalog_ready` before the icon phase; per-icon timeout, ≤256 icons and 30 s global budget; catalog success independent of icon results; shell reloads items/icons on `complete`. |
| Malformed/huge images crash the shell decoder | Worker accepts only PNG/JPEG magic with 16–1024 px dimensions and ≤2 MiB; shell checks texture load success once and caches fallback; never decodes arbitrary blobs in worker. |
| Cache path traversal / unsafe ids or versions | Same safe-id/version rules in worker and API; fixed cache root; root-only dirs/files; atomic temp+rename; tests cover `..`, slashes and overlong fields. |
| Stale or wrong icon after catalog/version changes | Version-qualified cache path; explicit refresh prunes unreferenced entries; shell invalidates on refresh/version/reset; fallback if path missing. |
| Duplicate icon work during install/update | Only the explicit `refresh-catalog` command runs the icon phase; install/update catalog revalidation stays catalog-only. |
| Shell render-thread stalls or per-frame syscalls | Bounded texture cache loaded once per catalog/version; no disk/network in draw/update loops; texture unload/reset on refresh and screen reset. |
| Store icons remain generic for a package without `icon_url` | Documented fallback chain (installed Library icon then Lucide); add the missing `sdk-reference` icon and republish as part of the sprint. |
| URLs/transport bypass TLS or fetch unsafe schemes (`file://`) | Reuse worker `wk_http_get_memory` scheme allowlist/TLS/redirect policy and `--allow-http` dev gating; catalog verifier validates `icon_url`; tests cover HTTP rejection without dev marker. |
| ABI/version churn breaks existing consumers | Additive function only; no struct changes; keep `PLAYOS_API_VERSION` 1; bump library/pkg-config minor to 0.9.0 and update SDK; run all existing tests. |
| Multi-version catalog lists collapse to one row | Cache per app/version and pass `item.version`; versions longer than 31 characters are skipped; tests cover multi-version entries and prune behavior. |
| Device test run lacks updated worker/libplayos | T7 requires a rebuilt dev image (or explicit bind-mount deployment of worker + libplayos + shell) with hashes recorded; hot-swapping only the shell cannot prove the new cache/API path. |
| `sdk-reference` 1.0.0 remains in the public catalog without `icon_url` | Publish 1.0.1 and unpublish 1.0.0 with the publisher token; if unavailable, explicitly park and record the catalog exception rather than claiming all items have icons. |

---

## Result

**Closed:** 2026-12-28 — `playos-marketplace` `6d6e095` (worker icon validation/cache/prune
and tests), `playos-platform-api` `640e358` (`playos_store_icon_path`, 0.9.0/minor 9,
tests), `playos-tools` `1ac0837`/`162881f` (pkg-config/ABI docs + checker), `playos-shell`
`4337b7a` (icon cache/model, Store list/detail icons, fallback/invalidation, tests/docs)
and `2c14230` (load Library icons on Store/Detail enter so the installed-icon fallback
works on direct Store entry), `playos-samples` `eb81605` (`sdk-reference` 64×64 icon,
1.0.1), `playos-spec` `ecc4ef0` (contracts/docs) + this close-out; pins/memorymap/skills
updated in close-out.

- **Host:** `playos-marketplace` worker **1/1** CTest (PNG/JPEG accept, malformed/oversize
  /dimension/transport rejection, prune, fail-open refresh summary); `playos-platform-api`
  **10/10** (`test_store` icon path success/missing/unsafe/non-root/directory); `playos-shell`
  **29/29** (`store_icons` added) + `check-screen-wiring.sh` **23/23**; `playos-tools`
  SDK docs check **326 checks, 0 failures**.
- **Catalog:** official `store.playos.dev` has **26/26** items with `icon_url`; new
  `com.playos.sdk-reference` **1.0.1** published (`32d3c2e7…`, icon endpoint byte-identical
  to the local asset) and legacy **1.0.0** unpublished. The legacy `com.playos.s24-devtest`
  1.0.0/1.1.0/1.2.0 icons are 1×1 placeholders and are intentionally rejected by the
  16–1024 px bound (fail-open fallback).
- **Ally device E2E** (local dev image **0.3.50**, kernel 7.4.0, slot b, rootfs sha
  `81d7629b…`; worker `9a4f583d…`, libplayos 0.9.0 `a4d915a6…`, shell `30e74469…` plus
  hot-swapped `a92a1bf4…` for the installed-fallback check):
  - `refresh-catalog` from Store → Sources: worker log `catalog verified store=official
    items=26` then `icons store=official cached=23 failed=3 skipped=0`; cache files
    `0700` dirs / `0600` files under `/data/stores/official/icons/<app>/<version>.png`.
  - Store list and Store Detail show distinct per-game icons (Cloud Demo, SDL3 Game
    Template, Background Scrolling, Bullet Hell, Bunnymark, Cel Shading, Colors Palette,
    Controller Visualizer, Fog Rendering, GL WSI Demo, Invaders, Creepy Cavern Crawl,
    Rotating Squares, Spotlight, Vulkan WSI Demo, SDK Reference) at the existing 56u/132u
    tiles; `SDK Reference` 1.0.1 shows its new cyan play icon.
  - Creepy Cavern Crawl: 1.0.0 and 1.0.1 cache entries both exist and match the installed
    `1.0.1` asset (`7a4f7b46…`); the installed 1.0.1 item resolves its 1.0.1 cache path
    (the icon asset is identical across those versions; the live 1.0.0→1.0.1 update was
    completed in S119).
  - Fallback: removing the GL WSI cache dir and restarting shell yielded the Lucide
    `package` glyph while neighbors kept real icons; removing Creepy Cavern's cache dir
    with the fixed shell yielded the installed Library icon (cache dir absent).
  - Persistence/offline: after a full reboot the 23 cached files and icons remained; with
    `store.playos.dev` IP blackholed and shell restarted, icons still rendered from cache.
  - Install/uninstall from Store: `com.playos.sdk-reference` 1.0.1 installed and removed
    (`installed`/`uninstalled` worker logs, game dir removed); Store perf p50 16 ms /
    p95 20 ms, shell CPU 4%, RSS 42 MB; no ERROR/segfault.
- **Parked checks:** full dev image rebuild carrying `2c14230` (the installed-fallback
  fix was verified by hot-swap on the 0.3.50 image built from `4337b7a`); a fresh
  1.0.0→1.0.1 Store update on-device in S121 (icon bytes identical and version-qualified
  cache verified; S119 update flow unchanged); queue pause/resume during icon phase
  (refresh-only change, host tests + S119 queue evidence); production/QEMU image lint.
