# Sprint 149 — Community Store Identity, Offline Store, Merchandising and Publisher Stats

**Goal:** Finish the storefront product surface: self-hosted/community stores carry their own identity (name,
description, accent, logo), the portal renders curated "Featured" and "New" shelves, the portal shell and
catalog keep working offline via a conservative service worker, and publishers see aggregate download counts
for their packages (with an admin-managed featured list in the publisher console).

**Primary outcome:** `GET /api/v1/marketplace/store` exposes additive presentation fields used by the portal
to theme each store (still same-origin, signed catalog unchanged); an admin-managed featured list becomes a
public `featured.json` the portal renders as a shelf; a versioned service worker serves the portal shell and
last catalog/meta offline; download counts are recorded server-side (aggregate, privacy-preserving) and shown
in the publisher console package list and an additive stats endpoint; OpenAPI, spec docs and tests move with
the changes.

**Status:** 🟡 Specified (2027-01-01) — implementation not started; implementation-ready. Realigned 2027-01-01 after S147 landed and was deployed (verified against the current tree: S147 console + BFF `/publisher/api/marketplace/*` proxy exist and are live; **the store host's `identity/proxy/Caddyfile` mirrors an explicit path list** — `/api/v1/marketplace/*`, `/packages/*`, `/deltas/*`, `/healthz`, `/assets/*`, `/app.html`, `/app/*`, `/robots.txt`, `/sitemap.xml`, `/`, `/index.html`, fallback 404 — so a root-level **`/sw.js` must be added there + to `test-public-config.sh`** or it 404s publicly (the S147 deploy fixed `/robots.txt`/`/sitemap.xml` the same way, `playos-cloud` `8104318`); `handleDownload` uses `http.ServeContent` and serves both `.gpk` and `icon.png`; package routes dispatch `case 3` subpaths (publish/unpublish/deltas/metadata/channels) so `stats` slots in there; `meta.json` entries carry `updated_at` (New shelf is feasible); portal pins `tokens.css?v=1`/`portal.css?v=7`/`portal.js?v=6`/`config.js?v=3`; `web-test` has 31 tests and LHCI runs `serve.py 8142`).

**Sequencing:** Phase 3 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.2 B7[offline], B12, §4.3 C admin stats, §4.7 featured/store identity/publisher profile rows, §8 Q4/Q8).
Depends on [Sprint 145](Sprint-145.md) (metadata views), [Sprint 146](Sprint-146.md) (rich detail/meta join),
[Sprint 147](Sprint-147.md) (publisher console/BFF proxy) and [Sprint 142](Sprint-142.md) (portal caching).
Touches `playos-marketplace` (API, migrations, portal web, service worker route), `playos-cloud` (BFF proxy
route for stats + console), `playos-foundation` (`publisher.js` stats/featured UI), `playos-spec`
(marketplace.md/store-client.md, Result), `playos-memorymap`. No OS/kernel/ABI/image change; the signed catalog
is unchanged.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-cloud playos-foundation playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§4.2 B7/B12, §4.3, §4.7, §8 Q4/Q8), `playos-marketplace/internal/httpapi/server.go`
(`handleStore`, `handleDownload`, `handleCatalog`, `handlePackagesList`, `handleAuditList`),
`internal/market/migrations/000{1,2,3,4}_*.sql`, `api/marketplace-v1.yaml` (`Store`, `Package` schemas),
`playos-marketplace/web/assets/{portal.js,portal.css}`, `playos-cloud/internal/web/publisher.go` (proxy from
[Sprint 147](Sprint-147.md)), `playos-foundation/site/assets/publisher.js`, and
[Sprint 142](Sprint-142.md), [Sprint 145](Sprint-145.md), [Sprint 146](Sprint-146.md),
[Sprint 147](Sprint-147.md).

### State of the world (condensed — still authoritative)

- `GET /api/v1/marketplace/store` returns `{ok, store_id, name, public_key, public_key_fingerprint,
  catalog_url, api_base, status}` (`handleStore`, `internal/httpapi/server.go:465`); `store_id`/`name` come
  from `PLAYOS_MARKETPLACE_STORE_ID`/`PLAYOS_MARKETPLACE_STORE_NAME` (`internal/config/config.go`;
  `StoreName` default `PlayOS Store`); `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL` exists. The portal uses store
  name/fingerprint since S142.
- `marketplaced` serves packages via `GET /packages/{app_id}/{version}/{filename}` (`handleDownload`,
  `server.go:2021`: `http.ServeContent` with ETag for `.gpk`, also serves `icon.png`; handles GET/HEAD/Range/
  conditional requests), the signed catalog (`handleCatalog`), `deltas.json`, the portal (`/`, `/app/<id>`,
  `/app/<id>/og.png`, `/assets/*`; S146 adds `robots.txt`, `sitemap.xml`, the SSR app head and per-app OG
  images), and the publisher/admin API. Storage is Postgres (`internal/market`,
  migrations in `internal/market/migrations/`: 0001 marketplace, 0002 deltas, 0003 channels, 0004 app metadata
  from S145; S146/S147 added none) + filesystem under `PLAYOS_MARKETPLACE_DATA_DIR=/srv/marketplace`.
- Package API route dispatch (`server.go:186`+): `/api/v1/marketplace/packages/{app}/{ver}` (`case 2`),
  `.../{app}/{ver}/{publish|unpublish|deltas|metadata|channels}` (`case 3`), `.../channels/{ch}/{publish|unpublish}`
  (`case 5`) — `stats` is a new `case 3` subpath (`GET`, owner/admin via `requireIdentity`).
- Package metadata already includes `publisher_id`, `publisher_name`, `release_notes`, `categories`,
  `updated_at`, `published_at`, `channels`; S145 adds `meta.json` (per-app entries include `type`, `name`,
  `description`, `icon_url`, `publisher`, `categories`, **`updated_at`** — usable for the "New" shelf) and
  extended `/apps/{app_id}` with `screenshots` (external/store URLs, no upload pipeline). `packageDTO`
  (`server.go:603`) is shared by the package list and detail handlers.
- The S147 publisher console is live at `https://auth.playos.dev/publisher`: tabs Overview/Packages/Upload/
  Profile + admin Applications/Audit, served through the BFF `/publisher/api/marketplace/*` proxy (server-side
  session tokens, role checks, same-origin CSRF) and the additive `GET /publisher/api/marketplace/apps/{app}`
  route. Its Packages tab renders `packageDTO` rows (status/channels/size) where a downloads figure fits.
- The portal currently has no service worker; S142 added a localStorage catalog cache with ETag revalidation
  and an offline banner. `marketplaced` serves `/assets/*` with content types (`portalAssetContentType` knows
  `woff2` etc.) and 1-day cache for assets, no-cache for `config.js`/HTML. The portal HTML pins
  `/assets/tokens.css?v=1`, `/assets/portal.css?v=7`, `/assets/config.js?v=3`, `/assets/portal.js?v=6`
  (index.html:20–23, app.html:21–24; notfound.html loads tokens/portal.css only and has CSP
  `script-src 'none'`).
- **Store host routing (S147 deploy finding):** `playos-cloud/identity/proxy/Caddyfile` store block only
  proxies listed prefixes (`/api/v1/marketplace/*`, `/packages/*`, `/deltas/*`, `/healthz`, `/assets/*`,
  `/app.html`, `/app/*`, `/robots.txt`, `/sitemap.xml`, `/`, `/index.html`; anything else → 404). Any new
  root-level path (`/sw.js`) needs a `handle` block there plus a line in
  `playos-cloud/identity/scripts/test-public-config.sh`; `/api/v1/marketplace/featured.json` and
  `/api/v1/marketplace/packages/{app}/{ver}/stats` are already covered by `/api/v1/marketplace/*`.
- `marketplace_audit` records admin/publisher actions (`handleAuditList`, S147 added `kind`/`actor_sub`/
  `offset`); `GET admin/audit` is admin-only. There are no download counters or featured/store-config tables
  today.
- **Portal browser tests:** 31 Playwright tests in 4 files — `portal.spec.js` 13, `detail.spec.js` 6,
  `a11y.spec.js` 4, `visual.spec.js` 8 (catalog/front/detail/404 × desktop+mobile) — against
  `web-test/serve.py 8142` (also the LHCI server command in `marketplace-verify.yml`; both
  `web-test/lighthouserc.json` and `lighthouserc.desktop.json` collect `http://127.0.0.1:8142/`);
  `web-test/tests/support.js` routes `/api/v1/marketplace/{store,meta.json,apps/*}`.

### Gotchas that will cost hours

- **The signed catalog stays unchanged** (strict verifier allowlist in `playos-runtime/src/verify.c`; golden
  vectors in `internal/catalog/catalog_test.go` + Python `playos_cli.store`). The allowlist is exact:
  `catalog_allowed_key` accepts only `catalog_version, store_id, generated_at, items, signature`, and
  `catalog_item_key` accepts only `app_id, type, version, size, sha256, url, min_api` (required) plus
  `name, description, icon_url` (optional) — 10 known keys total; any unknown item key fails with
  `invalid_catalog` `items[%zu] unexpected key %s`. New catalog fields must extend this allowlist or stay
  off the signed catalog. Store identity, featured lists and stats are unsigned presentation/ops data on
  separate endpoints.
- **Store theming must not allow CSS injection.** Accent/logo values from store config are validated (hex
  colour only, https URL for logo) and applied via `document.documentElement.style.setProperty('--accent', …)`
  or a fixed set of allowed values — never interpolate arbitrary strings into `<style>` or class names.
  CSP is `style-src 'self'` for the portal HTML; property writes on `element.style` are allowed, inline
  `<style>` injection is not.
- **Service worker scope and CSP:** `/sw.js` must be served from the portal root with `Content-Type:
  text/javascript`, `Cache-Control: no-cache`, and `Service-Worker-Allowed: /`. `script-src 'self'` allows it.
  The portal CSP (identical in `web/index.html` and `web/app.html`) is
  `default-src 'self'; img-src 'self' data: https://store.playos.dev; style-src 'self'; script-src 'self';
  connect-src 'self' https://auth.playos.dev; base-uri 'none'; form-action 'self'; object-src 'none'` —
  `default-src 'self'` already covers workers, so no explicit `worker-src` is required today. If you add an
  explicit `worker-src 'self'`, do it only in `index.html` + `app.html` (never `notfound.html`, whose CSP is
  `script-src 'none'`) and keep `internal/httpapi/portal_test.go` lines 218–231 and 252–264 in sync (they
  assert `connect-src 'self' https://auth.playos.dev;`).
  Never cache `/api/...` mutations or auth endpoints; only same-origin GETs with explicit allowlist; use
  versioned cache names and delete old caches on activate; skip interception for `?catalog=` previews and
  non-http schemes. Playwright tests must unregister or bypass the SW deterministically (`serviceWorkers:
  'block'` for non-SW tests).
- **Service worker staleness is a real risk:** navigations network-first with a cached-shell fallback;
  catalog/meta stale-while-revalidate; bump the cache version on every portal asset change; the worker does
  not call `skipWaiting()` — the new worker activates on the next full navigation and purges old caches
  (avoid a page pinned to old JS referencing new markup; test the update path explicitly). The asset-version
  pins live in `web/index.html` + `web/app.html` (`tokens.css?v=1`, `portal.css?v=7`, `config.js?v=3`,
  `portal.js?v=6`) and are asserted in `internal/httpapi/portal_test.go` (`tokens.css?v=1`, `portal.js?v=6`,
  `portal.css?v=7`) — bump all of them together.
- **Service worker must preserve S146's SSR pages:** `/app/<id>` HTML is server-injected (via the
  `portal-head-start`/`portal-head-end` markers), `/app/<id>/og.png` is a generated image, `/app.html?id=` is a
  302, and `/robots.txt`/`/sitemap.xml` are server routes. The SW must not cache 302 responses permanently, must
  not treat `/app/<id>/og.png` as a navigation, must pass through `/api/...` mutations/auth unchanged, and must
  not rewrite the server-injected head. `web-test/tests/support.js` already routes
  `/api/v1/marketplace/meta.json` and `/api/v1/marketplace/apps/*`, so the catalog/detail pages render populated
  in the Playwright fixtures.
- **Download counting must not break downloads or inflate on range/retries:** count on a successful full
  response (`GET`, status 200, not `HEAD`, not a 416/404), increment best-effort (failure to count must never
  fail the download), dedupe per request not per byte; document that counts are approximate aggregate
  downloads, not unique players. Do not record IPs/user agents or anything personal. `handleDownload` serves
  the file through `http.ServeContent`, so count only for the `.gpk` filename (`filename == expectedGpk`),
  never for `icon.png`, and skip requests with a `Range` header (206) or a matching `If-None-Match` (304);
  fire the increment after `ServeContent` returns (or around it) without touching the response/error path.
- **Privacy:** stats are aggregate only; publisher sees only their own packages (owner check); admin sees
  counts; no per-player data exists. Document in `playos-spec` and (if relevant) the privacy page.
- **Featured list must only reference real published apps:** validate on write and filter on read (unpublished
  or removed apps drop out), cap the list (e.g. ≤ 20), deterministic order; `featured.json` is public and
  unsigned presentation data — it never changes the catalog's app set.
- **Migration numbering:** next is `0005_*` (after S145's `0004_app_metadata.sql`; S146 and S147 add no
  migrations) and `0006_*`; keep
  `IF NOT EXISTS`; `internal/market/migrate.go` applies every embedded file in lexical order
  (`RunMigrations(ctx, db, migrations.Files)`) and `TestMigrationsEmbedded` asserts the sorted list starts
  with `0001_marketplace.sql`, so new files are picked up automatically.
- **Two repository implementations:** add new store methods to the `market.Repository` interface **and** both
  `PostgresRepository` and `MemoryRepository` in `internal/market/market.go` (handler tests use the memory
  repository).
- **The service worker must be embedded AND routed:** `web/embed.go` lists
  `index.html app.html notfound.html assets` in its `//go:embed` directive — a root `sw.js` must be added to
  that directive and to the route dispatch in `internal/httpapi/server.go` (served by `handlePortalAsset` or a
  dedicated handler with `Content-Type: text/javascript`, `Cache-Control: no-cache`,
  `Service-Worker-Allowed: /`), and **`playos-cloud/identity/proxy/Caddyfile` must proxy `/sw.js` to
  `marketplaced`** (the store site block is an explicit path allowlist; without a `handle /sw.js` block the
  live worker 404s — add a matching check to `identity/scripts/test-public-config.sh`). `default-src 'self'`
  already allows a same-origin worker, so no CSP edit is strictly required; if you add an explicit
  `worker-src 'self'`, do it only in `index.html` + `app.html` (never `notfound.html`, whose CSP is
  `script-src 'none'`) and keep `internal/httpapi/portal_test.go` in sync (CSP assertions live around
  lines 226–270, incl. `connect-src 'self' https://auth.playos.dev;` at ~lines 231 and 265).
- **Console featured management is admin-only**; it goes through a new BFF proxy route in the S147 namespace
  — use `GET/PUT /publisher/api/marketplace/admin/featured` (admin role, `sameOriginWrite` CSRF on PUT,
  path/body validation, 503 `unsupported` when `MarketplaceURL` is empty) added to
  `playos-cloud/internal/web/{server.go,marketplace.go}` plus `marketplace_test.go`; the portal shelf renders
  it only when present. `downloads` on the package list needs no extra BFF route (the S147
  `GET /publisher/api/marketplace/packages` proxy already forwards the marketplace JSON), but `packageDTO` is
  shared with the detail handler — only expose `downloads` when the caller is the owner or an admin.
- **Store env documentation lives in four places:** `playos-marketplace/docs/selfhost.md` (env table),
  `docs/vps-deploy.md`, `deploy/docker-compose.dev.yml`, and `playos-cloud/identity/docker-compose.yml` +
  `identity/.env.example` (the official stack sets `PLAYOS_MARKETPLACE_STORE_ID`/`STORE_NAME` there at ~lines
  324–325 / 74–75). New optional envs (`STORE_DESCRIPTION`, `STORE_HOMEPAGE`, `STORE_ACCENT`,
  `STORE_LOGO_URL`) should be documented with safe defaults; add them to `.env.example` and
  `test-public-config.sh` only if they are added to compose.
- **Existing tests and checks are the contract:**
  - Marketplace: `go test ./...`, `node web/tests/portal_logic_test.js` (Node logic test; `portal.js` exports its pure helpers on
    `module.exports`),
    `bash web/tools/check-web-tokens.sh`, `cd web-test && npx playwright test` (webServer
    `python3 -m http.server`, default `PORT` 8142; `--update-snapshots` to refresh baselines).
  - Cloud BFF: `go test ./...` (or `go test ./internal/web/...`), `cd tools/webtest && npx playwright test`
    with `BFF_URL=http://127.0.0.1:18080` (skips unless `BFF_URL` is set).
  - Foundation: `bash tools/check-site.sh`, `bash tools/check-web-tokens.sh` (SHA pin
    `13e4725b…e175d991`), `bash tools/check-public-auth.sh`, `cd tools/web && npx playwright test`
    (`PORT` 8080, `python3 serve.py`), Lighthouse `npx lhci autorun`.
  - Cloud identity: `identity/scripts/test-public-config.sh`, `identity/scripts/test-public-local.sh`,
    `identity/scripts/security-audit.sh --static`.
- **Local preview and CSP** in the portal HTML still need the preview path (`?catalog=`) to work with the SW
  disabled; keep `web/README.md` accurate.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 149 — Community Store Identity, Offline Store, Merchandising and Publisher Stats.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-149.md — the complete, agent-ready
spec. Also read playos-marketplace/api/marketplace-v1.yaml, internal/httpapi/server.go (handleStore,
handleDownload, handlePackagesList), internal/market/migrations/*.sql, playos-marketplace/web/assets/*,
playos-cloud/internal/web/publisher.go (S147 proxy), playos-foundation/site/assets/publisher.js, and
playos-foundation/docs/web-experience-propositions.md (§4.2 B7/B12, §4.3, §4.7, §8 Q4/Q8).

WORK ISOLATED: implement in playos-marketplace (API/migrations/portal/SW), playos-cloud (BFF proxy routes),
playos-foundation (console UI), and playos-spec docs. Task S149-T7 (close-out) is coordinator-owned.

DELIVERABLE: additive store presentation fields on /api/v1/marketplace/store applied by the portal (validated
accent/logo, per-store identity); admin-managed featured list exposed as public featured.json and rendered as a
"Featured" shelf plus a "New" shelf; a conservative versioned service worker serving the portal shell and last
catalog/meta offline; aggregate download counters on package downloads with a publisher-owner/admin stats
endpoint and console display; OpenAPI/spec updates and tests. Signed catalog, golden vectors and device
behaviour unchanged.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-marketplace status -sb && git -C playos-cloud status
-sb && git -C playos-foundation status -sb, then read the handlers/migrations/proxy code. Commit per task.
Run go test ./... in playos-marketplace, go test ./internal/web/... in playos-cloud, node --check, the S144
web checks, and a local preview/stack rehearsal before finishing.
```

---

## Decisions locked

1. **Store presentation fields are additive and config-backed.**
   `GET /api/v1/marketplace/store` adds optional `description`, `homepage`, `accent` (a `#rrggbb` colour,
   default `#5cc8ff`) and `logo_url` (https), set by env/config (`PLAYOS_MARKETPLACE_STORE_DESCRIPTION`,
   `PLAYOS_MARKETPLACE_STORE_HOMEPAGE`, `PLAYOS_MARKETPLACE_STORE_ACCENT`, `PLAYOS_MARKETPLACE_STORE_LOGO_URL`,
   documented in `docs/selfhost.md` / `docs/vps-deploy.md` / `deploy/docker-compose.dev.yml`). Existing fields
   unchanged. The portal validates and applies them via CSS
   custom properties; invalid values fall back to defaults.
2. **Featured list is store config in the database, admin-managed.**
   Migration `0005_store_featured.sql` adds `store_featured (app_id TEXT PRIMARY KEY, position INT, blurb TEXT,
   updated_at TIMESTAMPTZ)`; API `GET/PUT /api/v1/marketplace/admin/featured` (admin only, audited) accepts an
   ordered list of published apps (validated, capped at 20); public
   `GET /api/v1/marketplace/featured.json` returns `{ok, generated_at, items:[{app_id, blurb?}]}` filtered to
   published apps, deterministic, ETag/no-cache. No signature (display-only).
3. **Portal shelves:** "Featured" (from `featured.json`, hidden when empty) and "New" (latest published apps by
   `updated_at` from S145 `meta.json`, top 6) above the catalog grid; a "Browse all" anchor scrolls to the
   grid; shelf links use `/app/<id>`. All shelf data joins with the signed catalog (catalog wins on
   version/size/sha256/url; unknown featured ids are dropped).
4. **Service worker is conservative and versioned.** `GET /sw.js` served by `marketplaced` from the embedded
   assets (`Cache-Control: no-cache`, `Content-Type: text/javascript`,
   `Service-Worker-Allowed: /`). Behavior: navigation requests network-first with cached shell fallback; same-
   origin GETs for portal assets stale-while-revalidate; `/api/v1/marketplace/catalog.json`, `meta.json`,
   `featured.json`, `/store` stale-while-revalidate with cache keyed by URL; never cache `POST`/`PUT`/`DELETE`,
   `/auth*` cross-origin, non-GET, or `?catalog=` previews; versioned cache name bumped with portal releases;
   `activate` deletes old caches; the worker does not call `skipWaiting()` — the update activates on the next
   full navigation after old clients close, and `activate` purges old caches (no reload-prompt UI in this
   sprint); registration only on `https`/`localhost` and only when the portal is served from `marketplaced`
   (not preview); an offline banner state is kept. Tests block the SW except the dedicated offline test.
5. **Download counts are aggregate and privacy-preserving.** Migration `0006_package_downloads.sql` adds
   `package_downloads (app_id TEXT, version TEXT, downloads BIGINT NOT NULL DEFAULT 0, updated_at TIMESTAMPTZ,
   PRIMARY KEY(app_id, version))`. `handleDownload` increments on a successful `GET` response (best-effort,
   non-blocking/failure-tolerant, no failure of the download); no personal data recorded. Public/owner API:
   `GET /api/v1/marketplace/packages/{app_id}/{version}/stats` returns `{ok, app_id, version, downloads}` to
   the owning publisher or admin; the publisher package list response gains an additive `downloads` field for
   the owner/admin view. The portal does not show download counts in this sprint.
6. **Console integration:** Packages tab shows the aggregate `downloads` per package (from the list response);
   Admin gains a "Featured" management panel (search/pick published apps, order, optional blurb, save via the
   new BFF proxy route). Both go through the S147 BFF proxy patterns (role checks, CSRF, server-side token).
7. **Signed catalog, golden vectors, `playos-runtime` and device behaviour are untouched.** Featured/identity/
   stats are unsigned ops/presentation data; the spec documents them as display-only.
8. **OpenAPI and spec docs move with the code:** `api/marketplace-v1.yaml` (`Store` additive fields, featured
   endpoints, download stats, package list `downloads`), `playos-spec/src/marketplace.md` (store config,
   featured, stats/privacy note), and tests. The existing `Store` fields — `ok, store_id, name, public_key,
   public_key_fingerprint, catalog_url, api_base, status` — are the contract and must not change; new
   presentation fields are optional and appended, and the OpenAPI `Store` required list stays
   `[ok, store_id, name, public_key, catalog_url, api_base, status]` (extension is additive-only).

---

## Design

### New/changed endpoints

| Endpoint | Method | Auth | Notes |
|---|---|---|---|
| `/api/v1/marketplace/store` | GET | public | additive `description`, `homepage`, `accent`, `logo_url` |
| `/api/v1/marketplace/featured.json` | GET | public | ordered published app ids + blurbs, deterministic, ETag |
| `/api/v1/marketplace/admin/featured` | GET/PUT | admin | read/replace the ordered list; audited |
| `/api/v1/marketplace/packages/{app}/{ver}/stats` | GET | publisher (owner)/admin | `{ok, app_id, version, downloads}` |
| `/api/v1/marketplace/packages` | GET | publisher/admin | additive per-package `downloads` |
| `/sw.js` | GET | public | service worker script (from embedded assets) |

### Service worker (sketch)

```js
const VERSION = 'playos-store-v3';
self.addEventListener('install', e => e.waitUntil(precacheShell()));
self.addEventListener('activate', e => e.waitUntil(purgeOldCaches()));
self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== location.origin) return;
  if (new URLSearchParams(url.search).get('catalog')) return;      // preview mode
  if (req.mode === 'navigate') return event.respondWith(networkFirst(req));
  if (isDataJson(url)) return event.respondWith(staleWhileRevalidate(req));
  if (url.pathname.startsWith('/assets/')) return event.respondWith(cacheFirst(req));
});
```

### Download counter

- In `handleDownload`, after opening/serving the file successfully (status 200 / first chunk), schedule a
  best-effort `UPDATE package_downloads SET downloads = downloads + 1, updated_at = now()
  WHERE app_id=$1 AND version=$2` (upsert) with a short timeout; ignore errors and log at debug; do not
  count `HEAD`, 404, 416, or failed responses.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | migration `0005_store_featured.sql` + `0006_package_downloads.sql`; `internal/market` store/config/featured/stats methods (interface + Postgres + memory); `internal/httpapi` store fields, featured endpoints, stats, package list `downloads`, `/sw.js` route + content type + `web/embed.go`; `web/assets/portal.js` shelves + store theming; `web/sw.js`; `web/assets/portal.css` shelves; `api/marketplace-v1.yaml`; docs (`selfhost.md`, `vps-deploy.md`, `deploy/docker-compose.dev.yml`); tests |
| `playos-cloud` | BFF proxy route `GET/PUT /publisher/api/marketplace/admin/featured` (+ tests in `marketplace_test.go`); **`identity/proxy/Caddyfile` `handle /sw.js` route + `identity/scripts/test-public-config.sh` check**; optional store env vars in `identity/docker-compose.yml` + `.env.example`; tests |
| `playos-foundation` | `site/assets/publisher.js` downloads display + Admin Featured panel; `publish.css`; checks |
| `playos-spec` | `marketplace.md`/`store-client.md` updates; Sprint 149 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S149-T1 | Store presentation fields (`/store` additive + config/env docs) + portal theming with validation (B6 follow-up) | `playos-marketplace` | not started |
| S149-T2 | Featured list: `0005_store_featured.sql` + admin API (GET/PUT, audited) + public `featured.json` + tests (B12) | `playos-marketplace` | not started |
| S149-T3 | Portal shelves (Featured + New) joined with signed catalog; hidden when empty (B12) | `playos-marketplace` | not started |
| S149-T4 | Service worker `/sw.js` + registration + versioned caches + offline test (B7 offline) | `playos-marketplace` | not started |
| S149-T5 | Download counters (`0006_package_downloads.sql` + best-effort increment) + stats endpoint + package list `downloads` + privacy docs (C admin stats) | `playos-marketplace` | not started |
| S149-T6 | Console UI: downloads column + Admin Featured panel via BFF proxy (+ tests) | `playos-foundation`, `playos-cloud` | not started |
| S149-T7 | Docs/OpenAPI + local stack rehearsal + close-out: Result write-up, roadmap/STATUS updates | `playos-marketplace`, `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `GET /api/v1/marketplace/store` includes the additive presentation fields when configured; the portal
   applies name/description/logo/accent with validation and falls back cleanly on invalid or missing values
   (test with hostile values).
2. `GET/PUT /api/v1/marketplace/admin/featured` is admin-only, validated, audited, capped; `featured.json`
   lists only published apps in order with ETag/no-cache; the portal renders the Featured shelf (hidden when
   empty) and a New shelf from `meta.json`; shelf joins never override catalog version/size/sha256/url.
3. `/sw.js` is served with correct headers and registers on the store origin; with Playwright (`serviceWorkers`
   allowed) the portal shell and last catalog load offline (network disabled); preview `?catalog=` and
   mutations/auth requests are not intercepted; stale caches are purged on version bump; the portal still
   works with the SW blocked.
4. Download counters increment only on successful full `GET`s (not HEAD/404/range errors), failures in counting
   never fail a download; `GET /packages/{app}/{ver}/stats` returns counts only to the owner/admin; the package
   list exposes `downloads` to owner/admin; no personal data stored (code review + test).
5. Publisher console shows aggregate downloads per package and an Admin Featured panel that saves the ordered
   list through the BFF proxy (role/CSRF enforced, tests).
6. `go test ./...` (marketplace), `go test ./internal/web/...` (cloud), `node --check`, the S144 web checks,
   the store-portal Lighthouse budgets added in S146 (`web-test/lighthouserc.json` +
   `lighthouserc.desktop.json` against `web-test/serve.py`), `test-public-config.sh`, and an extended local
   rehearsal pass; signed catalog golden tests unchanged; `security-audit.sh --static` baseline unchanged.
7. OpenAPI and `playos-spec` docs describe the additions and the privacy/display-only rules.
8. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Go tests (host):** migration/store methods; store fields config; featured validation/ordering/published
  filtering; download counter (200 increments, HEAD/404/416 do not, failure tolerated); stats ownership;
  package list `downloads`; service worker route headers.
- **Store portal Lighthouse budgets (added by S146):** `web-test/lighthouserc.json` and
  `web-test/lighthouserc.desktop.json` against `web-test/serve.py` must stay green after the service worker,
  shelves/featured and store theming land; new heavy assets are lazy/off the first paint and any budget
  change needs recorded evidence.
- **Browser (Playwright, S144 tooling):** portal shelves rendering (fixture featured/meta), store theming with
  valid/invalid config, offline flow with SW allowed vs blocked, preview mode unaffected; console Featured
  panel + downloads column against the local BFF.
- **Local stack:** `test-public-local.sh` extended to cover featured set → `featured.json`, a package download
  → stats increment → console/API visibility.
- **On device (ROG Ally):** none — signed catalog/worker/device paths unchanged. No hardware acceptance is
  claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Service worker serves stale shell after a release | versioned cache names bumped with assets, `activate` purge, network-first navigations, explicit update test |
| Store accent/logo injection | strict validation (hex colour, https URL), CSS variable writes only, fallback defaults, hostile-value tests |
| Featured list points at unpublished apps | filter on read, validate on write, test admin replacement |
| Download counting breaks downloads or grows unbounded | best-effort async/tolerant increment, single row per (app, version), no per-request logs; failure path tested |
| Stats expose publisher data cross-owner | owner/admin checks on stats and list; tests for 403 for other publishers |
| Migration/additive response issues | `IF NOT EXISTS`, additive-only JSON fields, Go tests for existing clients' expectations |
| Console work conflicts with S147 | build on the S147 proxy patterns/tabs; sequence after S147 |

---

## Result

Not yet — filled at close-out.
