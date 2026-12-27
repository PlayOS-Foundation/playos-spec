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
shell (Store screen)
  │  spawn / supervise (like the installer worker)
  ▼
playos-store-worker          (built in playos-marketplace)
  │  fetch catalog → verify store key
  │  download .gpk → verify platform key + hashes + Merkle
  │  extract/swap/rollback → write entitlement record
  │  progress/result events over the existing trusted IPC channel
  ▼
playos-init / playos-shell   (launch the installed app exactly as today)
```

- The worker is one request per process (fetch-catalog | install | update |
  uninstall), so the shell's supervision logic stays simple.
- Progress events reuse the `UpdateProgress`-style envelope (step, percent) so
  the shell's existing progress UI pattern carries over.

## 3. Public API — `playos_store.h`

Add to libplayos (`playos-platform-api`) once P2 starts. Weak-symbol hooks as in
`playos_input.h`, so games that link it remain portable.

```c
#define PLAYOS_STORE_SOURCE_MAX 512

typedef struct PlayOSStoreSource {
    char store_id[64];
    char name[128];
    char catalog_url[512];
    char public_key[128];        /* base64 Ed25519 public key */
} PlayOSStoreSource;

typedef struct PlayOSStoreItem {
    char app_id[128];
    char name[128];
    char version[32];
    uint64_t size;
    char sha256[65];
    char url[512];
    int  min_api;
    int  installed;              /* 0 none, 1 installed, 2 update available */
} PlayOSStoreItem;

/* Lifecycle */
int  playos_store_list_sources(PlayOSStoreSource *out, int max);
int  playos_store_add_source(const PlayOSStoreSource *src);
int  playos_store_remove_source(const char *store_id);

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
    char message[256];           /* error text on failure */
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
  The catalog/package formats and security rules are unchanged; the client
  follows the signed catalog URL and verifies the same store/platform keys.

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
  `UPDATE`; A opens detail.
- **Detail** — description, size, Install/Update/Uninstall; confirm dialogs.
- **Progress** — bar + percent during download/install; cancel for downloads.
- **Errors** — mapped to user text (see §6).

## 5. Storage layout

| Path | Purpose |
|---|---|
| `/data/config/stores.json` | Configured store sources |
| `/data/downloads/` | Staged `.gpk` files (Part X §6) |
| `/data/games/<app-id>/` | Installed content (existing) |
| `/data/entitlements/` | Signed device-local entitlement records |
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
| `not_entitled` | Entitlement missing/revoked |
| `install_failed` | Extract/swap failure; previous version restored |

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
