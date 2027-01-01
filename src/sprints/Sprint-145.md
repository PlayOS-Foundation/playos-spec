# Sprint 145 — Store App Metadata and Rich View API

**Goal:** Give the storefront and the publisher console real app metadata (publisher identity, categories,
release notes, screenshots, homepage/license, updated timestamps, version history) through public,
**unsigned** storefront metadata views — without changing the signed `catalog-v1` item shape that existing
devices verify strictly.

**Primary outcome:** `GET /api/v1/marketplace/apps/{app_id}` and a new signed-catalog-independent
`GET /api/v1/marketplace/meta.json` expose the metadata the portal and console need (publisher name, per-version
release notes/dates/channels, categories, app-level screenshots/long description/homepage/license, updated_at)
from marketplace storage, with OpenAPI and tests; `catalog-v1` and its golden vectors stay byte-identical; the
spec documents that the signed catalog remains the authority for app list/hash/url and the metadata views are
presentation-only data.

**Status:** ✅ Done (2027-01-01) — implemented and verified locally (Go tests against the in-memory repository and a scratch PostgreSQL 16 instance); see Result. Realigned 2027-01-01 after S144 landed (verified against `playos-marketplace`: channels storage/`selectColumns`, `TEST_DATABASE_URL`, `marketplace_audit` CHECK constraint, apps-route split, `meta.json` latest-version semantics, write-handler conventions, OpenAPI `AppVersion`).

**Sequencing:** Phase 2 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.7, §8 open question 1 — resolved by the decision below). Depends on S117/S126 (marketplace package
metadata columns `publisher_name`, `release_notes`, `categories`; channels) and S133 (portal). Gates
[Sprint 146](Sprint-146.md) (rich detail), [Sprint 147](Sprint-147.md) (console metadata editing),
[Sprint 149](Sprint-149.md) (merchandising/stats). Touches `playos-marketplace`, `playos-spec`,
`playos-tools` (docs/OpenAPI consistency only if needed), `playos-memorymap`. Does **not** touch
`playos-runtime` (see decision 1) or any OS/kernel/ABI/image repo.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§4.7 table, §8 Q1), `playos-marketplace/internal/catalog/catalog.go`,
`internal/runtime` **not** modified (see `playos-runtime/src/verify.c` `catalog_item_key` around line 2225),
`playos-marketplace/internal/market/{market.go,migrations/000{1,2,3}_*.sql}`,
`internal/httpapi/server.go` (`handleApp`, `handleStore`, `handleCatalog`, `handleUpload`,
`handleMetadataUpdate`, `handleAuditList`), `api/marketplace-v1.yaml`, `playos-spec/src/marketplace.md` §7–§9,
`playos-spec/schemas/catalog-v1.json`, and [Sprint 126](Sprint-126.md), [Sprint 132](Sprint-132.md),
[Sprint 133](Sprint-133.md).

### State of the world (condensed — still authoritative)

- `packages` (0001 + 0003) already stores per-version `publisher_id`, `publisher_name`, `architecture`,
  `release_notes`, `categories`, `published_at`, `updated_at`, `status`, `storage_path`. **Channels are not a
  `packages` column:** `package_channels` (`0003_release_channels.sql`) holds `(package_id, channel)`, and
  every repository read joins it — `selectColumns` (`internal/market/market.go:174-178`) subselects
  `array_agg(pc.channel ORDER BY pc.channel)` into `Package.Channels`, and `MemoryRepository` keeps them on the
  struct. So `Package.Channels` and `Package.Architecture` are **already populated** on the `pkgs` slice
  `handleApp` iterates (no extra query needed to expose them). `ListPublished(ctx)` is
  `ListPublishedChannel(ctx, "prod")` — `status='published'` **and** an active `prod` row in
  `package_channels` — the same set `handleCatalog` uses by default; `handleApp` iterates it in
  `app_id, version` lexical order. **`GET /api/v1/marketplace/apps/{app_id}` already returns per version:**
  `version, type, size, sha256, url, min_api, published_at` plus optional `name, description, icon_url,
  release_notes, categories, publisher_name` (`handleApp`, `internal/httpapi/server.go:475`). It does **not**
  return per-version `channels`/`architecture`, nor any
  app-level metadata (`long_description`, `homepage`, `license`, `screenshots`, `updated_at`), and there is no
  bulk per-app metadata index for the catalog grid. (`channels` and `architecture` are already persisted and
  exposed on the publisher/admin `Package` DTO — `packageDTO`/`handlePackageDetail` in
  `internal/httpapi/server.go`, OpenAPI `Package` schema — so the app-view extension only surfaces columns the
  store already stores.) `GET /api/v1/marketplace/store` returns `{ok, store_id,
  name, public_key, public_key_fingerprint, catalog_url, api_base, status}`.
- `market.Repository` (`internal/market/market.go:124`) is the storage interface, implemented by **both**
  `PostgresRepository` (:163) and `MemoryRepository` (:601) in the same file; any new repository method must be
  added to the interface and both implementations. Handler tests run against the in-memory repository via
  `newTestEnv(t, mutate)` (`internal/httpapi/server_test.go:63`); the Postgres integration test is
  `TestPostgresRepository` (`internal/market/postgres_test.go:13`) and runs only when **`TEST_DATABASE_URL`**
  is set (skips otherwise — there is no `PLAYOS_TEST_DATABASE_URL`). Migrations live in
  `internal/market/migrations/` and are applied from the embedded directory in lexical order via
  `RunMigrations(ctx, db, fsys fs.FS)` (`internal/market/migrate.go:14`, called with `migrations.Files`);
  `TestMigrationsEmbedded` (`internal/market/market_test.go:64`) asserts the sorted list starts with
  `0001_marketplace.sql`, so a new `0004_app_metadata.sql` is picked up automatically.
- `catalog-v1` is **strict**: `playos-spec/schemas/catalog-v1.json` has `additionalProperties: false` on the
  document and on items; required item keys are `app_id, type, version, size, sha256, url, min_api`; optional
  `name, description, icon_url`; `type` enum `game|theme`. `internal/catalog` builds canonical bytes and is
  byte-equality tested against `internal/catalog/testdata/catalog.json` (generated via Python
  `playos_cli.store`), and `playos-tools/sdk/py/playos_cli/schemas/catalog-v1.json` is the bundled schema with
  a SHA-256 pin (`CATALOG_SCHEMA_SHA256` in `package.py`/`store.py`).
- **Device verification is a strict allowlist:** `playos-runtime/src/verify.c` `catalog_item_key()` (line
  2225) accepts only the 10 known item keys (7 required + 3 optional), and `playos_verify_catalog()` (line
  2244) rejects any unknown item key (`items[%zu] unexpected key %s`, line 2381) and any unknown top-level
  document key (`unexpected catalog key %s`, line 2292); `catalog_allowed_key()` (line 2212) is the 5-key
  top-level allowlist (`catalog_version, store_id, generated_at, items, signature`). Devices run the
  embedded verifier from the image/bundle; a hosted catalog containing new item keys would fail verification
  on existing devices. **Therefore the signed catalog item shape must not change in this sprint.**
- `handleUpload` accepts multipart fields `file`, optional `release_notes`, optional `categories`
  (comma-separated, ≤8, normalized); `PUT /api/v1/marketplace/packages/{app}/{ver}/metadata` updates them on
  the owning publisher's package. Audit list (`GET /api/v1/marketplace/admin/audit`) is admin-only.
- Icons: the store worker (S121) fetches catalog `icon_url` and caches it; the portal renders `icon_url` with a
  Lucide/letter fallback. There is no store-hosted screenshot or asset upload endpoint.
- Marketplace Go tests: `go test ./...` (portal tests in `internal/httpapi/portal_test.go`; catalog, gpk,
  canonical, storage, market tests); the Postgres integration test runs only with `TEST_DATABASE_URL` set
  (`internal/market/postgres_test.go:16`, skipped otherwise); `marketplaced` stays Postgres + filesystem only.

### Gotchas that will cost hours

- **Do not add fields to signed `catalog-v1` items or the document.** Old devices reject unknown keys in
  `playos_verify_catalog`; the golden vector equality (`internal/catalog/catalog_test.go`) and the bundled
  schema pin in `playos-tools` would also churn. All new data goes on unsigned metadata endpoints.
- **Unsigned metadata is display-only.** The portal must never let metadata add apps, change package `url`,
  `sha256`, `size` or `version` — those remain from the signed catalog. Implement the join by `app_id`/`version`
  with the catalog winning on any conflict, and document it in the OpenAPI descriptions.
- **URLs from publishers are untrusted.** The marketplace server validates shape only (decision 5: `https`
  only, no credentials, ≤8 URLs × ≤500 chars, reject `javascript:`/`data:`) and **never fetches** screenshot
  or homepage URLs. Rendering-time host allowlisting is the portal's job in
  [Sprint 146](Sprint-146.md) (`img-src 'self' data: https://store.playos.dev` in the portal CSP today), where
  the allowlist is widened deliberately; the portal also escapes with `textContent`.
- **Migration numbering/order:** the next migration is `0004_app_metadata.sql`; keep `IF NOT EXISTS` style used
  by 0002/0003 so re-application is safe; the runner applies every embedded file in lexical order.
- **Two repository implementations:** add new store methods to the `market.Repository` interface **and** to
  both `PostgresRepository` and `MemoryRepository` (`internal/market/market.go`); handler tests use the memory
  repository, so missing methods fail to compile or silently diverge if only Postgres is updated.
- **Don't re-add existing fields:** `release_notes`, `categories`, `publisher_name` and `published_at` are
  already on each `apps/{app_id}` version entry — the new per-version fields are `channels` and
  `architecture`; the new top-level object is `metadata`.
- **Publisher identity:** `publisher_name` already lives on packages and is set at upload from the token/flow;
  a publisher profile endpoint can update it for existing packages or the view prefers the package value.
  Do not invent identity joins against `accountd` — marketplace stays its own service.
- **OpenAPI + tests must move together:** `api/marketplace-v1.yaml` is the contract;
  `internal/httpapi` tests assert response shapes; `playos-spec/src/marketplace.md` documents endpoints.
- **`GET /apps/{app_id}` is public and cached by the portal; do not break its existing response keys** for
  S133 clients (additive fields only; the portal ignores unknown fields).
- **Categories normalization** already exists (`normalizeCategories(parseCategoryCSV(...))`): reuse it for
  metadata updates and the union across versions; sort for determinism.
- **`marketplace_audit.kind` CHECK allows only three kinds** (`channel_publish`, `channel_unpublish`,
  `metadata_update`) and `version` is `NOT NULL` (`0003_release_channels.sql`). For app-level metadata updates
  add `AuditAppMetadataUpdate = "app_metadata_update"` in `internal/market/market.go` and extend the
  constraint in `0004_app_metadata.sql` (`ALTER TABLE marketplace_audit DROP CONSTRAINT IF EXISTS
  marketplace_audit_kind_check; ALTER TABLE marketplace_audit ADD CONSTRAINT marketplace_audit_kind_check
  CHECK (kind IN ('channel_publish','channel_unpublish','metadata_update','app_metadata_update'));`; Postgres
  names the inline CHECK `marketplace_audit_kind_check`). Audit via
  `insertAuditTx(ctx, tx, market.AuditAppMetadataUpdate, appID, "", "", sub, name, "", now)` (empty
  version/channel strings — both columns accept `''`) and only when the stored metadata actually changed
  (mirror `UpdateMetadata`, `internal/market/market.go:442`). Keep `metadata_update` for the per-version
  endpoint.
- **Routing must be restructured for `PUT /api/v1/marketplace/apps/{app_id}/meta`:** the current switch case
  (`internal/httpapi/server.go:144-153`) accepts GET/HEAD only and returns 404 for any `/` inside the app id.
  Add `case path == "/api/v1/marketplace/meta.json"` with `requireMethod(GET, HEAD)` next to `catalog.json`,
  and split the `apps/` case on `/`: 1 segment → GET/HEAD `handleApp`; 2 segments where the second is `meta` →
  PUT `handleAppMetadataUpdate`; anything else 404 (wrong method → 405 via `requireMethod`).
- **`meta.json` "latest published version per app" needs a real version comparison:** `ListPublished` returns
  versions in lexical order (`version ASC`), so the last row is **not** the latest (`1.9.0` sorts after
  `1.10.0`). There is no Go version-compare helper today — add one with the same numeric-segment semantics as
  the portal's `versionCompare` (`playos-marketplace/web/assets/portal.js:24`; compare dot-separated numeric
  segments numerically, non-numeric segments lexically) plus tests (`1.10.0 > 1.9.0`). Per-app `updated_at` =
  `max(app_metadata.updated_at, latest published version's updated_at)`.
- **Cache/ETag pattern:** mirror `handleCatalog` (`internal/httpapi/server.go:434`): build canonical bytes
  (sorted apps; `encoding/json` map-key ordering; sorted `categories`), `sha256` the body into a quoted
  `ETag`, `Cache-Control: no-cache`, return `304` on a matching `If-None-Match`, and return headers only for
  `HEAD`. Use `catalog.Timestamp(s.now())` for `generated_at` (`internal/catalog/catalog.go:40`).
- **Write-handler conventions (mirror `handleMetadataUpdate`, `internal/httpapi/server.go:1400`):**
  `requireIdentity`, `s.mu.Lock()`/`defer s.mu.Unlock()`, `json.Decoder` with `DisallowUnknownFields`, body
  capped with `http.MaxBytesReader` (use **32 KiB** here: 4000-char text × up to 4 bytes + 8×500-char URLs +
  JSON overhead; the existing 16 KiB cap is for release notes only), `writeError` with stable codes
  (`400 invalid_metadata` / `bad_request`, `401 unauthorized` from `requireIdentity`, `403
  forbidden_publisher`, `404 not_found`, `500 internal`) and the standard `{ok:false,error:{code,message}}`
  body; success returns `{ok:true, metadata:{…}}`. Reuse `categorySlugRe`
  (`^[a-z0-9][a-z0-9-]{0,23}$`), `normalizeCategories` (≤8, dedupe, sorted) and `normalizeReleaseNotes`
  (≤4000, rejects control chars except `\n`/`\t`).
- **Updated timestamps:** use `TIMESTAMPTZ` UTC and RFC3339 serialization (no fractional seconds). Existing
  handlers already do this: `handleApp` (`published_at`), `packageDTO` (`created_at`/`updated_at`) and
  `handleAuditList` (`created_at`) all use `time.RFC3339`, which for UTC is identical to
  `catalog.Timestamp`'s `2006-01-02T15:04:05Z` (`internal/catalog/catalog.go` line 40). Use the server's
  `s.now` clock hook (`internal/httpapi/server.go:49,74`) for every new timestamp so tests freeze time.
- **Screenshots are metadata URLs, not store-hosted assets in this sprint.** Do not build a file upload path
  (that needs limits, AV scanning, storage quota and retention — tracked as a follow-up in S149).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 145 — Store App Metadata and Rich View API.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-145.md — the complete, agent-ready
spec. Also read playos-spec/src/marketplace.md (§7–§9), playos-marketplace/api/marketplace-v1.yaml,
playos-marketplace/internal/market/market.go, internal/market/migrations/*.sql, and
internal/httpapi/server.go (handleApp, handleUpload, handleMetadataUpdate).

WORK ISOLATED: implement in playos-marketplace (migration 0004, store layer, handlers, OpenAPI, tests) and
document the contract in playos-spec (marketplace.md, schema notes). Do NOT modify catalog-v1 schema,
internal/catalog golden vectors, playos-runtime verify, or playos-tools bundled schemas. Task S145-T6
(close-out) is coordinator-owned.

DELIVERABLE: new unsigned storefront metadata views — GET /api/v1/marketplace/meta.json (per-app aggregate:
publisher, categories, updated_at, type, name/description, icon_url) and an extended, additive
GET /api/v1/marketplace/apps/{app_id} (app metadata: long_description, homepage, license, screenshots[],
categories, publisher; per-version release_notes, published_at, channels, size, sha256, min_api) — backed by a
0004_app_metadata migration and metadata-update API, with URL validation, deterministic ordering, OpenAPI and
Go tests. catalog-v1 bytes and golden vectors are unchanged.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-marketplace status -sb && git -C playos-marketplace
log --oneline -3, then read the handlers and migration files. Commit per task. Run `go test ./...` (and
`go vet ./...`, `go build ./...`) before finishing; verify golden catalog tests still pass byte-identically.
```

---

## Decisions locked

1. **`catalog-v1` is unchanged.** The signed catalog keeps its current document/item shape (strict
   `additionalProperties: false`, strict verifier allowlist in `playos-runtime/src/verify.c`). Additive
   metadata rides on unsigned public endpoints. Rationale: existing device verifiers reject unknown item keys,
   so changing the signed catalog would break catalog refresh on every device that has not updated; the
   storefront needs presentation data, not signature-bearing data.
2. **New unsigned bulk metadata endpoint:** `GET /api/v1/marketplace/meta.json` returns
   `{ok, generated_at, apps: { "<app_id>": { name, type, description, publisher, categories[],
   updated_at, icon_url? } }}` computed from `ListPublished` (prod-published packages only — the same set as
   the default signed catalog and `handleApp`; beta/dev-only packages and drafts never appear), taking the
   **latest version per app by numeric-segment version comparison** (matching the portal's `versionCompare`,
   not lexical order), `publisher`/`categories` from the app-metadata row with package values as fallback and
   a sorted union across published versions, `updated_at` as the newer of the app-metadata row and the latest
   published version. Output is sorted and deterministic, cached with `ETag`/`Cache-Control: no-cache`/`304`
   exactly like `handleCatalog`. No signature field.
3. **Extended app view:** `GET /api/v1/marketplace/apps/{app_id}` keeps its existing keys and existing
   per-version fields (`version, type, size, sha256, url, min_api, published_at`, optional `name,
   description, icon_url, release_notes, categories, publisher_name`), and adds only what is missing:
   top-level `metadata` `{ publisher, categories[], long_description?, homepage?, license?, screenshots[],
   updated_at }` and, per `versions[]` entry, `channels[]` and `architecture` (read directly from the
   already-loaded `Package.Channels`/`Package.Architecture` — no extra query). Missing values are omitted,
   not null. Existing fields are not renamed or removed. OpenAPI `AppVersion` gains `channels`/`architecture`
   and the apps response schema gains `metadata` (`components/schemas/AppMetadata`).
4. **App-level metadata storage (migration `0004_app_metadata.sql`):** a new `app_metadata` table keyed by
   `(app_id)` with `long_description TEXT`, `homepage TEXT`, `license TEXT`, `screenshots JSONB` (array of
   validated URLs), `updated_at TIMESTAMPTZ`; categories/release-notes/publisher stay on `packages`. The same
   migration extends `marketplace_audit_kind_check` with `app_metadata_update` (Postgres constraint name from
   the inline CHECK in 0003). Writes go through **`PUT /api/v1/marketplace/apps/{app_id}/meta`** (publisher
   who owns at least one version of the app, or admin; audited with kind `app_metadata_update`, `version=''`,
   `channel=''` only when content changes; same validation as decision 5). The existing package metadata
   `PUT /api/v1/marketplace/packages/{app}/{ver}/metadata` stays unchanged for per-version fields (kind
   `metadata_update`).
5. **Validation limits:** `long_description` ≤ 4000 chars; `homepage`/`license` ≤ 200 chars; `screenshots`
   ≤ 8 URLs, each ≤ 500 chars, https only, no credentials; category list ≤ 8, normalized lowercase slugs
   (`^[a-z0-9][a-z0-9-]{0,23}$`, reuse `normalizeCategories`); reject with `400 invalid_metadata` (stable
   `{ok:false,error:{code,message}}` body). The server validates URL shape only and never fetches the URLs;
   render-time host allowlisting/CSP `img-src` belongs to the portal in S146.
6. **Join and authority rule:** consumers join metadata to the signed catalog by `app_id` (and version for
   per-version data); the signed catalog is authoritative for the set of apps, version, size, sha256 and
   download URL. Metadata never creates or removes catalog entries and never overrides hashes/URLs.
7. **No store-hosted screenshot uploads in this sprint.** Screenshots are external/store URLs validated by
   rule 5; an upload/asset pipeline is deferred (tracked in [Sprint 149](Sprint-149.md)).
8. **No `type` enum expansion.** `catalog-v1` `type` stays `game|theme`; metadata may report whatever the
   package manifest declares, but the schema is untouched (vocabulary decision recorded in §8 of the
   proposal doc).
9. **Docs and tests move with the code:** `api/marketplace-v1.yaml` and `playos-spec/src/marketplace.md`
   describe the new endpoints and the metadata-is-display-only rule; `internal/httpapi` tests cover happy
   paths, ownership/role denial, validation negatives and determinism.

---

## Design

### `meta.json` shape (illustrative)

```json
{
  "ok": true,
  "generated_at": "2027-01-02T00:00:00Z",
  "apps": {
    "com.example.cloud-demo": {
      "name": "Cloud Demo",
      "type": "game",
      "description": "Cloud saves sample",
      "publisher": "PlayOS Foundation",
      "categories": ["sample", "cloud"],
      "updated_at": "2026-12-31T10:00:00Z",
      "icon_url": "https://store.playos.dev/packages/.../icon.png"
    }
  }
}
```

### `apps/{app_id}` final shape (existing per-version fields + new `metadata`, `channels`, `architecture`)

```json
{
  "ok": true,
  "app_id": "com.example.cloud-demo",
  "metadata": {
    "publisher": "PlayOS Foundation",
    "categories": ["sample", "cloud"],
    "long_description": "…",
    "homepage": "https://playos.dev/",
    "license": "MIT",
    "screenshots": ["https://store.playos.dev/media/…"],
    "updated_at": "2026-12-31T10:00:00Z"
  },
  "versions": [
    { "version": "1.0.2", "release_notes": "…", "published_at": "2026-12-31T10:00:00Z",
      "channels": ["prod"], "size": 123456, "sha256": "…", "min_api": 1, "architecture": "x86_64" }
  ]
}
```

### Write path

- Existing `PUT /api/v1/marketplace/packages/{app}/{ver}/metadata` continues to update per-version
  `release_notes` and `categories` (already exists).
- New `PUT /api/v1/marketplace/apps/{app_id}/meta` (publisher owns an app version or admin) updates
  `app_metadata` fields; audited; returns the stored metadata.
- `GET /api/v1/marketplace/meta.json` derived from the latest **published (prod/any published)** package per
  app so drafts never leak; ETag computed from the canonical content bytes (sort keys, deterministic).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | migration `0004_app_metadata.sql` (new `app_metadata` table + `marketplace_audit_kind_check` extension); `internal/market` store methods/structs + `AuditAppMetadataUpdate` constant; version-compare helper for `meta.json`; `internal/httpapi` routes (`GET /meta.json`, apps route split for `PUT /apps/{app_id}/meta`, extended `handleApp`) + URL/limit validation; `api/marketplace-v1.yaml` (`meta.json`, `PUT /apps/{app_id}/meta`, `AppVersion` `channels`/`architecture`, `AppMetadata` schema); tests (incl. determinism, ownership, negatives, audit kind, latest-version semantics) |
| `playos-spec` | `src/marketplace.md` new endpoints + metadata-is-display-only contract; Sprint 145 Result; roadmap row |
| `playos-tools` | none required (contract unchanged); update docs only if they enumerate marketplace endpoints |
| `playos-memorymap` | `STATUS.md` update at close-out |

Not changed: `playos-runtime`, `playos-refdistro`, `playos-init`, `playos-platform-api`, `playos-shell`,
`catalog-v1.json`, `internal/catalog` golden vectors, `playos-tools` bundled catalog schema.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S145-T1 | Spec: document unsigned metadata views + display-only authority rule (marketplace.md) | `playos-spec` | done |
| S145-T2 | Migration `0004_app_metadata.sql` (`app_metadata` + `marketplace_audit_kind_check` extension) + `internal/market` store methods/structs + `AuditAppMetadataUpdate` | `playos-marketplace` | done |
| S145-T3 | `GET /api/v1/marketplace/meta.json` (`ListPublished` prod set, latest per app by numeric version compare, deterministic, ETag/304) + version-compare helper + tests | `playos-marketplace` | done |
| S145-T4 | Extend `GET /api/v1/marketplace/apps/{app_id}` (top-level `metadata` + per-version `channels`/`architecture` from loaded `Package` fields) + tests | `playos-marketplace` | done |
| S145-T5 | `PUT /api/v1/marketplace/apps/{app_id}/meta` (route split in `ServeHTTP`, auth/ownership, 32 KiB body cap, validation, audit `app_metadata_update`) + OpenAPI (`AppVersion` fields, `AppMetadata`, new paths) + tests | `playos-marketplace` | done |
| S145-T6 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `go test ./...`, `go vet ./...`, `go build ./...` pass in `playos-marketplace`; `internal/catalog` golden
   vector test still passes byte-identically; `catalog-v1.json` (spec + playos-tools bundled copy) is unchanged.
2. `GET /api/v1/marketplace/meta.json` returns the prod-published set (`ListPublished`) with latest-per-app
   metadata chosen by numeric-segment version comparison (`1.10.0` beats `1.9.0`, matching the portal's
   `versionCompare`), `ETag`/`304` support and deterministic output (same data → same bytes); drafts,
   unpublished and beta/dev-only versions never appear.
3. `GET /api/v1/marketplace/apps/{app_id}` keeps its existing keys and existing per-version fields unchanged
   and adds the documented `metadata` object and `channels`/`architecture` per version (omitting missing
   values); unknown apps still 404; drafts never leak; both `PostgresRepository` and `MemoryRepository`
   implement the new `Repository` methods and their tests pass.
4. `PUT /api/v1/marketplace/apps/{app_id}/meta` enforces publisher ownership (or admin), validates limits/URLs
   (32 KiB body cap, `DisallowUnknownFields`), audits the change with kind `app_metadata_update` (empty
   version/channel, only when content changes; constraint accepts it; `GET admin/audit` returns it), and
   returns the stored metadata; negative cases return stable error codes (`invalid_metadata`, `bad_request`,
   `unauthorized`, `forbidden_publisher`, `not_found`).
5. OpenAPI (`api/marketplace-v1.yaml`: new `meta.json` and `PUT /apps/{app_id}/meta` paths, `AppVersion`
   `channels`/`architecture`, `AppMetadata` schema) and `playos-spec/src/marketplace.md` describe the new
   endpoints and the "signed catalog is authoritative; metadata is display-only" rule; tests assert the
   metadata never overrides catalog `url`/`sha256`/`size`/`version`. The Postgres integration test
   (`TEST_DATABASE_URL` when set) covers the new repository methods and migration on a scratch database.
6. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Go tests (host):** `internal/httpapi` tests via `newTestEnv` (in-memory repository) for: happy path,
  ownership/role denial, validation negatives (bad URL schemes, too many screenshots, overlong text, invalid
  categories, unknown fields, over-cap body), determinism/ETag/304, drafts and beta/dev-only versions hidden,
  numeric version ordering (`1.10.0` > `1.9.0`), audit row (`app_metadata_update`, empty version/channel) and
  its absence on no-op updates, and route dispatch (`GET /apps/<id>`, `PUT /apps/<id>/meta`, 404/405 cases).
  Run the Postgres integration test (`internal/market/postgres_test.go`, `TEST_DATABASE_URL` set) against a
  scratch database to cover `0004_app_metadata.sql` and the `marketplace_audit_kind_check` change.
- **Golden vectors:** confirm `internal/catalog` tests unchanged and failing if catalog bytes drift.
- **CI:** `.github/workflows/marketplace-verify.yml` gates every marketplace change — `verify` runs `gofmt`,
  `go vet ./...`, `go test ./...`, `go build ./...`, portal asset checks (`node --check web/assets/portal.js`,
  `node --check web/assets/config.js`, `node web/tests/portal_logic_test.js`,
  `bash web/tools/check-web-tokens.sh`, CSP presence grep, `web/{index,app,notfound}.html` non-empty) and
  Playwright browser tests in `web-test/`; `worker-verify` builds the store worker against `playos-runtime`
  and runs `ctest`. Replicate the Go and portal checks locally before committing.
- **Docs:** ensure the YAML parses and new endpoints carry `operationId`s in the existing style (no dedicated
  OpenAPI lint in CI today); `playos-spec` `tools/check-sprints.sh`/`mdbook build`.
- **On device (ROG Ally):** none — no device or image changes; the signed catalog that devices consume is
  byte-identical, so no device verification is required. No hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Someone later adds fields to `catalog-v1` and breaks old devices | explicit decision 1 + a spec note; add a comment/test near `playos_verify_catalog` allowlist referencing the compatibility rule |
| Unsigned metadata could mislead the storefront | display-only rule + catalog-wins join + portal tests (S146) asserting hashes/URLs come from catalog only |
| Screenshot URLs used as an XSS/tracking vector | https-only, no credentials, host allowlist, escaped rendering in portal (S146), CSP img-src policy |
| Migration re-application issues | `IF NOT EXISTS` style; test on fresh and existing dev database |
| Response-shape regression for S133 portal clients | additive-only change; portal ignores unknown fields; portal tests in S145/S146 |

---

## Result (2027-01-01)

All six tasks are implemented; the signed `catalog-v1` and its golden vectors are byte-identical.

### Delivered

- **Migration `0004_app_metadata.sql`:** `app_metadata` table (`app_id` PK, `long_description`,
  `homepage`, `license`, `screenshots JSONB`, `updated_at`) plus an extension of
  `marketplace_audit_kind_check` to allow `app_metadata_update` (drop-if-exists + add constraint,
  idempotent on re-run).
- **Repository (`internal/market/market.go`):** `AppMetadata` struct, `AuditAppMetadataUpdate`
  constant and three methods on `Repository` implemented by both `PostgresRepository` and
  `MemoryRepository`: `GetAppMetadata` (`ErrNotFound` when absent), `UpsertAppMetadata`
  (transactional upsert; appends one `app_metadata_update` audit row with empty `version`/`channel`
  only when content changed; always refreshes `updated_at`) and `ListAppMetadata`.
- **HTTP API (`internal/httpapi/server.go`):**
  - `GET /api/v1/marketplace/meta.json` — prod-published (`ListPublished`) set only, latest version
    per app by numeric-segment `compareVersions` (mirrors the portal `versionCompare`; `1.10.0` beats
    `1.9.0`), `publisher`/`categories` from package rows (sorted category union), `updated_at` = newer
    of the app-metadata row and the latest published version, deterministic canonical bytes
    (sorted app keys), sha256 quoted `ETag`, `Cache-Control: no-cache`, `304` on `If-None-Match`,
    `HEAD` headers-only; `generated_at` via `catalog.Timestamp(s.now())`.
  - `GET /api/v1/marketplace/apps/{app_id}` — existing keys unchanged; adds top-level `metadata`
    (`publisher`, `categories[]`, optional `long_description`/`homepage`/`license`/`screenshots[]`,
    `updated_at`) and per-version `channels`/`architecture` read from the already-loaded
    `Package.Channels`/`Package.Architecture`.
  - `PUT /api/v1/marketplace/apps/{app_id}/meta` — route split in `ServeHTTP` (`/apps/<id>` GET/HEAD,
    `/apps/<id>/meta` PUT, everything else 404/405); `requireIdentity` + ownership (owner of ≥1 version
    or admin); partial-update semantics (omitted keeps, empty clears); `DisallowUnknownFields` +
    32 KiB `MaxBytesReader`; validation (`long_description` ≤ 4000 via `normalizeReleaseNotes`,
    `homepage` https URL ≤ 200, `license` ≤ 200, `screenshots` ≤ 8 https URLs ≤ 500, no credentials);
    stable errors (`invalid_metadata`, `bad_request`, `unauthorized`, `forbidden_publisher`,
    `not_found`); audited as `app_metadata_update` only on change; returns the display metadata view.
- **Contract + docs:** OpenAPI (`meta.json`, `PUT /apps/{app_id}/meta`, `AppVersion` `channels` +
  `architecture`, `AppMetadata`, `AppMetadataUpdate`, `AppMetadataResult`, `MetaIndex`, `MetaApp`,
  audit kind enum) and `playos-spec/src/marketplace.md` §7.1 (unsigned metadata views + display-only
  authority rule); `playos-marketplace/AGENTS.md` implemented-surface note.
- **Tests:** `internal/httpapi/app_metadata_test.go` (`TestCompareVersions`,
  `TestAppMetadataUpdateAndExtendedAppView`, `TestAppMetadataValidationNegatives` — 13 subtests,
  `TestAppMetadataAuthOwnershipAndRoutes`, `TestMetaJSONEndpoint`) and `internal/market/postgres_test.go`
  additions (metadata CRUD, audit rows, idempotence, migration re-run).

### Verification evidence

| Check | Result |
|---|---|
| `gofmt -l` (cmd/internal/web) | clean |
| `go vet ./...`, `go build ./...` | pass |
| `go test ./...` | pass — `internal/httpapi` (new S145 tests + existing suite), `internal/catalog` golden vectors unchanged (`TestBuildSignedMatchesPythonGolden`), `internal/gpk`, `internal/market`, `internal/storage`, `internal/keys`, `internal/ed25519stream` |
| Postgres integration (`TEST_DATABASE_URL` → `postgres:16-alpine` scratch DB) | `TestPostgresRepository` PASS — `RunMigrations` applied twice idempotently, `0004` table + `marketplace_audit_kind_check` verified in `pg_constraint`, app-metadata row and `app_metadata_update` audit rows (initial + changed = 2, no-op = no extra row) verified via `psql` |
| Portal checks (unchanged code) | `node --check web/assets/portal.js` + `config.js`, `node web/tests/portal_logic_test.js` (10 groups), `bash web/tools/check-web-tokens.sh` — all pass |
| OpenAPI | `api/marketplace-v1.yaml` parses (19 paths, 15 schemas) |
| Catalog pin | `playos-spec/schemas/catalog-v1.json` and `playos-tools/sdk/py/playos_cli/schemas/catalog-v1.json` untouched; no `internal/catalog` changes |

### Decisions taken during implementation

- `publisher`/`categories` stay on `packages` (per decision 4); `meta.json` and the `apps/{id}`
  `metadata` object derive `publisher` from the latest published version (first non-empty as
  fallback) and `categories` as the sorted union across published prod versions.
- The `PUT /apps/{app_id}/meta` response returns the same display `metadata` object as
  `GET /apps/{app_id}` (including derived `publisher`/`categories`) for one consistent shape.
- Fixed the pre-existing `TestPostgresRepository` seed step: `TRUNCATE packages RESTART IDENTITY`
  failed on a fresh database because `package_channels`/`package_deltas` reference `packages`; it now
  truncates all marketplace tables together.
- `go test ./...` is the merge gate; the Postgres integration test remains opt-in via
  `TEST_DATABASE_URL` as before.

### Remaining / follow-ups

- Portal consumption of `meta.json`/extended app view, screenshot URL allowlisting + CSP `img-src`
  and per-app OG images are [Sprint 146](Sprint-146.md); console metadata editing is
  [Sprint 147](Sprint-147.md).
- No store-hosted screenshot uploads (decision 7) and no `catalog-v1` change; both unchanged.

