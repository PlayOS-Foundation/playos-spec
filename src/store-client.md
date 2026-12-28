# Part XII — Store Client Surface

> **Status:** v1 draft — spec-first. Defines the on-device client contracts:
> the public C API, the worker-process download/install model, the shell Store
> screen, and the error surface. Implements Part X/XI; does not define the
> package or catalog formats.

## 1. Design constraints

- **No blocking I/O on the shell render thread.** The shell (raylib, Media Bar in
  Sprint 28) is single-threaded; catalog fetches and downloads run in a
  **worker process**, never inline. This mirrors Sprint 14.5's screen-less
  installer worker.
- **Verification before install.** The worker follows Part X §6 exactly:
  verify → extract to `.new` → rename-swap → rollback on failure.
- **Trusted worker, untrusted content.** The worker runs as the trusted store
  role; installed content still launches as the untrusted game uid.

## 2. Process model

```
shell (Store screen, root/trusted)
  │  playos_store_* (libplayos, platform-api; rejects non-root/games with -EACCES)
  │  source/list/items: atomic /data/config/stores.json + verified catalog cache
  │  async ops: spawn playos-store-worker per request + inherited event pipe
  ▼
playos-store-worker          (built in playos-marketplace/worker)
  │  reads /data/config/stores.json, fetches catalog → verifies catalog signature
  │  writes verified cache /data/stores/<store_id>/catalog.json
  │  update: fetch signed deltas.json → match installed version/entitlement sha
  │    → download/apply .gpd → verify target hashes/Merkle/manifest → swap
  │    → fallback to full .gpk on any delta failure
  │  download .gpk → verify platform key + hashes + Merkle + manifest
  │  extract/swap/rollback → HMAC entitlement record → events on event fd
  ▼
playos-init / playos-shell   (launch the installed app exactly as today)
```

- The worker is **one request per process** (`refresh-catalog`, `install`,
  `update`, `uninstall`, host/CLI selectable for tests), spawned by the trusted
  libplayos store client in the shell (not by init; no new control-socket message
  types). init only creates dirs and seeds the default store record; the game
  launch path is unchanged (v1 launch gating is deferred, see §6).
- **Delta updates (Sprint 132):** `update` first fetches the optional
  store-signed sibling `deltas.json` (replace trailing `/catalog.json` with
  `/deltas.json`; 404/missing/invalid is non-fatal), matches the installed
  `/data/games/<app_id>/manifest.json` version and the entitlement record's
  `package_sha256` to a delta entry whose `to_version`/`to_sha256` equal the
  selected catalog item, checks free space (delta + target payload + margin),
  downloads `.gpd`, verifies/applies into `/data/games/<app-id>.new/` with
  `libplayos-verify`, verifies target file hashes/Merkle/canonical manifest,
  then atomic-swaps and writes the entitlement target package sha (rollback on
  failure). Any delta/index/download/signature/base/op/hash/space/apply failure
  deletes delta/staging and transparently continues with the existing full
  `.gpk` update path; no user-visible error is raised solely for delta failure.
  Shell events/API are unchanged; the worker log distinguishes `update delta
  ... from=<version>` vs `update full ...`. `PLAYOS_STORE_FAULT_TEST=delta`
  forces a delta-stage failure for fallback tests.
- The worker CLI accepts `--data-dir DIR` (default `/data`) and
  `--allow-http` (or `/data/config/allow-http-store` marker) for LAN/dev HTTP
  stores. It receives line-delimited JSON events on the fd in
  `PLAYOS_STORE_EVENT_FD`, logs to `/data/log/store-worker.log`, and always emits
  a terminal `complete` or `error` event before exiting (exit 0 on success).
- `playos_store_*` async calls permit one active request (`-EBUSY` otherwise);
  `playos_store_poll()` drains events non-blocking. The trusted API only runs as
  root (the shell); games receive `-EACCES` and can never spawn the worker.

## 3. Public API — `playos_store.h`

Add to libplayos (`playos-platform-api`) once P2 starts. Weak-symbol hooks as in
`playos_input.h`, so games that link it remain portable.

```c
#define PLAYOS_STORE_SOURCE_MAX 512
#define PLAYOS_STORE_ICON_PATH_MAX 512

typedef struct PlayOSStoreSource {
    char store_id[64];
    char name[128];
    char catalog_url[512];
    char public_key[128];        /* base64 Ed25519 public key */
} PlayOSStoreSource;

typedef struct PlayOSStoreItem {
    char app_id[128];
    char type[32];
    char name[128];
    char description[256];
    char version[32];
    char installed_version[32];  /* empty if not installed */
    uint64_t size;
    char sha256[65];
    char url[512];
    char icon_url[512];          /* empty if absent */
    int  min_api;
    int  installed;              /* 0 none, 1 installed, 2 update available */
} PlayOSStoreItem;

/* Lifecycle (trusted/shell only; games get -EACCES) */
int  playos_store_list_sources(PlayOSStoreSource *out, int max);
int  playos_store_add_source(const PlayOSStoreSource *src);
int  playos_store_remove_source(const char *store_id);

/* Verified catalog cache (call after CATALOG_READY); sync, trusted only */
int  playos_store_list_items(const char *store_id,
                             PlayOSStoreItem *out, int max);

/* S121: worker-cached icon path; trusted only, returns 0 or -ENOENT/-EINVAL/-EACCES/-EIO */
int  playos_store_icon_path(const char *store_id, const char *app_id,
                            const char *version, char *out, size_t out_size);

/* Catalog + install (async; results arrive via playos_store_poll) */
int  playos_store_refresh_catalog(const char *store_id);
int  playos_store_install(const char *store_id, const char *app_id);
int  playos_store_update(const char *app_id);
int  playos_store_uninstall(const char *app_id);

/* Results */
typedef struct PlayOSStoreEvent {
    int  type;                   /* PLAYOS_STORE_EVENT_* */
    char store_id[64];
    char app_id[128];
    int  percent;                /* download/install progress 0..100 */
    char error[64];              /* Part XII §6 error name on ERROR, else "" */
    char message[256];           /* human-readable detail / error text */
} PlayOSStoreEvent;

enum {
    PLAYOS_STORE_EVENT_CATALOG_READY,
    PLAYOS_STORE_EVENT_DOWNLOAD_PROGRESS,
    PLAYOS_STORE_EVENT_INSTALL_PROGRESS,
    PLAYOS_STORE_EVENT_COMPLETE,
    PLAYOS_STORE_EVENT_ERROR
};

int playos_store_poll(PlayOSStoreEvent *ev);
```

- Catalog URLs may be static files (`catalog.json`) or the hosted API-first
  endpoint (`https://store.playos.dev/api/v1/marketplace/catalog.json`, Sprint
  117/118); item `url` values are ordinary HTTPS package URLs
  (`/packages/<app_id>/<version>/<app_id>-<version>.gpk` on the official store).
  The verified catalog is cached at `/data/stores/<store_id>/catalog.json`
  (root-only `0700` dir, atomic write by the worker); `playos_store_list_items`
  reads it and derives `installed`/`installed_version` from
  `/data/games/<app_id>/manifest.json`. The catalog/package formats and security
  rules are unchanged; the client follows the signed catalog URL and verifies the
  same store/platform keys.
- `PlayOSStoreSource` fields are validated on add: `store_id` safe id,
  `name` non-empty, `catalog_url` https (http only with the dev override), and a
  base64/64-hex 32-byte Ed25519 `public_key` (stored base64). `/data/config/stores.json`
  is a JSON array of these records, written atomically without overwriting user
  edits; the baked default is seeded only when the file is absent.

- **Icon cache (S121):** on an explicit `refresh-catalog` request the worker
  fetches each catalog item's signed `icon_url` (HTTPS; HTTP only with the dev
  `--allow-http`/marker, ≤2 MiB, PNG/JPEG header with 16–1024 px dimensions,
  per-icon connect ≤5 s / overall ≤15 s, ≤256 icons and 30 s total phase) and
  writes `/data/stores/<store_id>/icons/<app_id>/<version>.png` (root-only
  `0700` dirs/`0600` files, atomic). Icon failures are skipped/logged and never
  fail catalog refresh or emit `ERROR`; `install`/`update` keep catalog-only
  fetches. The icon phase runs after `catalog_ready` and before `complete`.
  `store_id` ≤63 chars, `app_id` ≤127 chars and `version` 1–31 chars use the
  safe alphabet; other versions fall back. `playos_store_icon_path()` returns
  the cached path (or `-ENOENT`) without creating dirs or fetching; the shell
  never constructs `/data/stores` paths or performs network I/O.
- `refresh_catalog` / `install` / `update` / `uninstall` are fire-and-forget
  requests to the worker; the UI drains `playos_store_poll()` every frame, the
  same pattern as the OSK's `playos_input_poll_text()`.
- A game may only call these; results are delivered by the trusted shell (a
  background game is not rendering store UI).

## 4. Shell Store screen

A new **Store** destination (alongside Library), implemented after the Sprint 28
Media Bar port as another Media Bar list screen:

- **Source list** — configured stores, add-store row.
- **Catalog list** — items with icon, name, version; badge `INSTALLED` /
  `UPDATE`; A opens detail. Store list rows and Detail draw each item's square
  icon (56u row / 132u detail) from the cached Store icon via
  `playos_store_icon_path()`, falling back to the installed Library icon and
  then the Lucide `package`/`store` glyph; textures are cached in a bounded
  cache and invalidated on catalog refresh/version change/reset.
- **Detail** — description, size, Install/Update/Uninstall; confirm dialogs.
- **Progress** — bar + percent during download/install; cancel for downloads.
- **Errors** — mapped to user text (see §6).

## 5. Storage layout

| Path | Purpose |
|---|---|
| `/data/config/stores.json` | Configured store sources (JSON array; seeded from `/usr/share/playos/stores-default.json` if missing) |
| `/data/stores/<store-id>/catalog.json` | Verified catalog cache written by the worker (root-only dir, `0600` file) |
| `/data/stores/<store-id>/icons/<app-id>/<version>.png` | Worker-cached catalog icons (root-only `0700` dirs, `0600` files; S121) |
| `/data/downloads/` | Staged `.gpk` files and transient `.gpd` delta files (Part X §6/§7.1; delta files are deleted after update/fallback) |
| `/data/games/<app-id>/` | Installed content (existing) |
| `/data/entitlements/` | Device-local HMAC-protected entitlement records (`0700` root) |
| `/data/system/store-entitlement.key` | Per-device 32-byte HMAC key (`0600` root, generated on first use) |
| `/data/log/store-worker.log` | Worker log |

## 6. Error model

Worker errors map to user-visible text; all are non-fatal and leave the current
install intact:

| Error | Meaning |
|---|---|
| `catalog_fetch_failed` | Store unreachable or TLS failed |
| `catalog_signature_invalid` | Store key did not verify |
| `package_unsupported_format` | Not `gpk-1` (host code `unsupported_format`) |
| `package_signature_invalid` | Platform key did not verify (host `invalid_signature`) |
| `package_hash_mismatch` | File/Merkle mismatch (host `size_mismatch`/`hash_mismatch`/`bad_merkle`) |
| `api_too_new` | Package needs a newer PlayOS (`api_too_new`) |
| `arch_mismatch` | Package not for this architecture (`arch_mismatch`) |
| `insufficient_space` | Not enough `/data` space |
| `not_entitled` | Entitlement record missing/corrupt for an update (v1 update check; launch gating deferred, see §6 of marketplace.md) |
| `install_failed` | Extract/swap failure; previous version restored |

Delta updates add no new user-visible Shell error: any `.gpd`/index/base/target
failure falls back to the full package path and is logged. Host/tooling delta
error names are in `package-format.md` §10 (`base_mismatch`, `catalog_mismatch`
plus shared structure/signature/hash/Merkle names); server delta upload errors
include `delta_target_mismatch`, `delta_base_missing`, `delta_conflict`,
`delta_too_large`.

Host tooling (`playos pkg verify`) reports the canonical `package-format.md`
§10 host error names (`unsupported_format`, `invalid_structure`, `invalid_header`,
`invalid_manifest`, `manifest_missing`, `manifest_mismatch`, `unsafe_path`,
`duplicate_path`, `unsupported_type`, `api_too_new`, `arch_mismatch`,
`invalid_signature`, `size_mismatch`, `hash_mismatch`, `bad_merkle`); the worker
maps them to the `package_*` client names above.

## 7. Security invariants

1. The worker parses package paths before any write; absolute paths and `..`
   are fatal at parse time (Part X §3).
2. Signature verification precedes any blob write outside `/data/downloads/`.
3. The worker never writes outside `/data/games/<app-id>/` during install; the
   save-data bind-mounts are untouched.
4. Catalog fetches are HTTPS-only (HTTP allowed only with the Sprint 23-style
   dev override flag).
5. Uninstall deletes only `/data/games/<app-id>/` and the entitlement record;
   saves are kept unless the user explicitly chooses "delete saves".

## 8. Out of scope (v1)

- Background auto-refresh and notifications.
- LAN store auto-discovery (mDNS/DNS-SD).
- Delta package downloads.
- Parental controls, age ratings enforcement.
