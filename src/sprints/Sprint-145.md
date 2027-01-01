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

**Status:** 🟡 Specified (2027-01-01) — implementation not started. Realigned 2027-01-01 after S144 (web trust/a11y/CI gates) landed.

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

- `packages` already stores per-version `publisher_id`, `publisher_name`, `release_notes`, `categories`,
  `published_at`, `updated_at`, `status`, `channels`, `architecture`, `storage_path` (migrations
  `0001_marketplace.sql`, `0003_release_channels.sql`). **`GET /api/v1/marketplace/apps/{app_id}` already
  returns per version:** `version, type, size, sha256, url, min_api, published_at` plus optional `name,
  description, icon_url, release_notes, categories, publisher_name` (`handleApp` in
  `internal/httpapi/server.go`). It does **not** return per-version `channels`/`architecture`, nor any
  app-level metadata (`long_description`, `homepage`, `license`, `screenshots`, `updated_at`), and there is no
  bulk per-app metadata index for the catalog grid. (`channels` and `architecture` are already persisted and
  exposed on the publisher/admin `Package` DTO — `packageDTO`/`handlePackageDetail` in
  `internal/httpapi/server.go`, OpenAPI `Package` schema — so the app-view extension only surfaces columns the
  store already stores.) `GET /api/v1/marketplace/store` returns `{ok, store_id,
  name, public_key, public_key_fingerprint, catalog_url, api_base, status}`.
- `market.Repository` (`internal/market/market.go`) is the storage interface, implemented by **both**
  `PostgresRepository` and `MemoryRepository` in the same file; any new repository method must be added to the
  interface and both implementations (handler tests run against the in-memory repository, Postgres tests
  against `PLAYOS_TEST_DATABASE_URL`). Migrations live in `internal/market/migrations/` and are applied from
  the embedded directory in lexical order (`RunMigrations(ctx, db, migrations.Files)` in
  `internal/market/migrate.go`); `TestMigrationsEmbedded` asserts the sorted list starts with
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
- Migrations live in `internal/market/migrations/` and are applied by the migration runner;
  `internal/market` is the store layer (`Package` struct with the columns above).
- `handleUpload` accepts multipart fields `file`, optional `release_notes`, optional `categories`
  (comma-separated, ≤8, normalized); `PUT /api/v1/marketplace/packages/{app}/{ver}/metadata` updates them on
  the owning publisher's package. Audit list (`GET /api/v1/marketplace/admin/audit`) is admin-only.
- Icons: the store worker (S121) fetches catalog `icon_url` and caches it; the portal renders `icon_url` with a
  Lucide/letter fallback. There is no store-hosted screenshot or asset upload endpoint.
- Marketplace Go tests: `go test ./...` (portal tests in `internal/httpapi/portal_test.go`; catalog, gpk,
  canonical, storage, market tests); DB tests may use `PLAYOS_TEST_DATABASE_URL` (see existing tests for the
  pattern); `marketplaced` stays Postgres + filesystem only.

### Gotchas that will cost hours

- **Do not add fields to signed `catalog-v1` items or the document.** Old devices reject unknown keys in
  `playos_verify_catalog`; the golden vector equality (`internal/catalog/catalog_test.go`) and the bundled
  schema pin in `playos-tools` would also churn. All new data goes on unsigned metadata endpoints.
- **Unsigned metadata is display-only.** The portal must never let metadata add apps, change package `url`,
  `sha256`, `size` or `version` — those remain from the signed catalog. Implement the join by `app_id`/`version`
  with the catalog winning on any conflict, and document it in the OpenAPI descriptions.
- **URLs from publishers are untrusted.** Validate every screenshot/homepage URL: `https` (or `http` only for
  explicitly configured local/dev hosts), no credentials, host either `store.playos.dev`/the configured store
  host or an allowlisted external host; cap count and length; reject `javascript:`/`data:`; the portal keeps
  its own allowlist and escapes with `textContent`.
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
- **Updated timestamps:** use `TIMESTAMPTZ` UTC and RFC3339 serialization (no fractional seconds). Existing
  handlers already do this: `handleApp` (`published_at`), `packageDTO` (`created_at`/`updated_at`) and
  `handleAuditList` (`created_at`) all use `time.RFC3339`, which for UTC is identical to
  `catalog.Timestamp`'s `2006-01-02T15:04:05Z` (`internal/catalog/catalog.go` line 40).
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
   updated_at, icon_url? } }}` computed from published packages (latest published version per app), sorted,
   deterministic, cached with `ETag`/`Cache-Control: no-cache` like the catalog. No signature field.
3. **Extended app view:** `GET /api/v1/marketplace/apps/{app_id}` keeps its existing keys and existing
   per-version fields (`version, type, size, sha256, url, min_api, published_at`, optional `name,
   description, icon_url, release_notes, categories, publisher_name`), and adds only what is missing:
   top-level `metadata` `{ publisher, categories[], long_description?, homepage?, license?, screenshots[],
   updated_at }` and, per `versions[]` entry, `channels[]` and `architecture` (only where available). Missing
   values are omitted, not null. Existing fields are not renamed or removed.
4. **App-level metadata storage (migration `0004_app_metadata.sql`):** a new `app_metadata` table keyed by
   `(app_id)` with `long_description TEXT`, `homepage TEXT`, `license TEXT`, `screenshots JSONB` (array of
   validated URLs), `updated_at TIMESTAMPTZ`; categories/release-notes/publisher stay on `packages`. Writes go
   through **`PUT /api/v1/marketplace/apps/{app_id}/meta`** (publisher who owns at least one version of the
   app, or admin; audited in `marketplace_audit`; same validation as decision 5). The existing package metadata
   `PUT /api/v1/marketplace/packages/{app}/{ver}/metadata` stays unchanged for per-version fields.
5. **Validation limits:** `long_description` ≤ 4000 chars; `homepage`/`license` ≤ 200 chars; `screenshots`
   ≤ 8 URLs, each ≤ 500 chars, https only, no credentials; category list ≤ 8, normalized lowercase slugs;
   reject with `invalid_metadata` style errors and stable status codes.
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
| `playos-marketplace` | migration `0004_app_metadata.sql`; `internal/market` store methods + structs; `internal/httpapi` handlers (`meta.json`, app view extension, app metadata PUT) + URL/limit validation; `api/marketplace-v1.yaml`; tests (incl. determinism, ownership, negatives) |
| `playos-spec` | `src/marketplace.md` new endpoints + metadata-is-display-only contract; Sprint 145 Result; roadmap row |
| `playos-tools` | none required (contract unchanged); update docs only if they enumerate marketplace endpoints |
| `playos-memorymap` | `STATUS.md` update at close-out |

Not changed: `playos-runtime`, `playos-refdistro`, `playos-init`, `playos-platform-api`, `playos-shell`,
`catalog-v1.json`, `internal/catalog` golden vectors, `playos-tools` bundled catalog schema.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S145-T1 | Spec: document unsigned metadata views + display-only authority rule (marketplace.md) | `playos-spec` | not started |
| S145-T2 | Migration `0004_app_metadata.sql` + `internal/market` store methods/structs | `playos-marketplace` | not started |
| S145-T3 | `GET /api/v1/marketplace/meta.json` (published-only latest per app, deterministic, ETag) + tests | `playos-marketplace` | not started |
| S145-T4 | Extend `GET /api/v1/marketplace/apps/{app_id}` (metadata + per-version fields) + tests | `playos-marketplace` | not started |
| S145-T5 | `PUT /api/v1/marketplace/apps/{app_id}/meta` (auth, ownership, validation, audit) + OpenAPI + tests | `playos-marketplace` | not started |
| S145-T6 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `go test ./...`, `go vet ./...`, `go build ./...` pass in `playos-marketplace`; `internal/catalog` golden
   vector test still passes byte-identically; `catalog-v1.json` (spec + playos-tools bundled copy) is unchanged.
2. `GET /api/v1/marketplace/meta.json` returns published-only, latest-per-app metadata with `ETag`/`304` support
   and deterministic output (same data → same bytes), and omits drafts/unpublished versions.
3. `GET /api/v1/marketplace/apps/{app_id}` keeps its existing keys and existing per-version fields unchanged
   and adds the documented `metadata` object and `channels`/`architecture` per version (omitting missing
   values); unknown apps still 404; drafts never leak; both `PostgresRepository` and `MemoryRepository`
   implement the new `Repository` methods and their tests pass.
4. `PUT /api/v1/marketplace/apps/{app_id}/meta` enforces publisher ownership (or admin), validates limits/URLs,
   audits the change, and returns the stored metadata; negative cases return stable error codes.
5. OpenAPI (`api/marketplace-v1.yaml`) and `playos-spec/src/marketplace.md` describe the new endpoints and the
   "signed catalog is authoritative; metadata is display-only" rule; tests assert the metadata never overrides
   catalog `url`/`sha256`/`size`/`version`.
6. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Go tests (host):** marketplace handler tests with the in-memory/Postgres test setup used by existing
  `internal/httpapi` tests: happy path, ownership/role denial, validation negatives (bad URL schemes, too many
  screenshots, overlong text, invalid categories), determinism/ETag, drafts hidden.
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

## Result

Not yet — filled at close-out.
