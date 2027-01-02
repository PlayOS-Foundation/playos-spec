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

**Status:** ✅ Done (2027-01-02) — store identity/presentation, admin featured list + shelves, conservative service worker, aggregate download stats and console Featured tab shipped and verified; see Result. Verified against the post-S148 tree: S147 console + BFF `/publisher/api/marketplace/*` proxy are live; **the store host's `identity/proxy/Caddyfile` mirrors an explicit path list** (`/api/v1/marketplace/*`, `/packages/*`, `/deltas/*`, `/healthz`, `/assets/*`, `/app.html`, `/app/*`, `/robots.txt`, `/sitemap.xml`, `/`, `/index.html`, fallback 404) — a root-level **`/sw.js` must be added there + to `test-public-config.sh`** (the S147 deploy fixed `/robots.txt`/`/sitemap.xml` the same way, `playos-cloud` `8104318`); `handleDownload` uses `http.ServeContent` and serves `.gpk` + `icon.png`; package routes dispatch `case 3` subpaths (publish/unpublish/deltas/metadata/channels) so `stats` slots in there; `packageDTO` (`server.go:603`) is used by the **public** published-detail handler too (`handlePackageDetail` line ~1067) — `downloads` must be gated to owner/admin (see gotchas); `marketplace_audit` has a `kind` CHECK constraint (0004: 4 kinds) and `AuditEvent.AppID` is `NOT NULL`; `meta.json` entries carry `updated_at` (New shelf feasible); portal pins `tokens.css?v=1`/`portal.css?v=7`/`portal.js?v=6`/`config.js?v=3`; portal HTML has **no inline scripts** (CSP `script-src 'self'`) and `loadStoreInfo` caches store info in `sessionStorage` for a TTL; `web-test` has 31 tests, its Playwright webServer is `python3 -m http.server` (LHCI uses `serve.py 8142`); S148 bumped Foundation `style.css?v=6` / `publisher.js?v=2` / `publish.css?v=2` and the S148 interaction suite is at `tools/web/tests/interaction.spec.js`.

**Sequencing:** Phase 3 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.2 B7[offline], B12, §4.3 C admin stats, §4.7 featured/store identity/publisher profile rows, §8 Q4/Q8).
Depends on [Sprint 145](Sprint-145.md) (metadata views), [Sprint 146](Sprint-146.md) (rich detail/meta join),
[Sprint 147](Sprint-147.md) (publisher console/BFF proxy) and [Sprint 142](Sprint-142.md) (portal caching).
Touches `playos-marketplace` (API, migrations, portal web, service worker route), `playos-cloud` (BFF proxy
route for admin featured, audit-kind allowlist, Caddy `/sw.js` route), `playos-foundation` (`publisher.js`
downloads + Featured tab, `publish.css`), `playos-spec` (marketplace.md/store-client.md, Result),
`playos-memorymap`. No OS/kernel/ABI/image change; the signed catalog is unchanged; the device store client
is untouched.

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
  (`server.go:603`) is shared by the owner/admin routes (list, publish/unpublish, metadata update, detail
  for owner) **and by the public published-detail path of `handlePackageDetail`** (prod-published package
  with no bearer token) — so `downloads` must NOT be added unconditionally to `packageDTO`.
- Audit schema: `marketplace_audit` (`0003`) has `kind CHECK (kind IN ('channel_publish',
  'channel_unpublish', 'metadata_update'))`, extended in `0004` to add `app_metadata_update`; `app_id` and
  `actor_sub` are `NOT NULL` with `detail` default `''`; `AuditEvent{ID,Kind,AppID,Version,Channel,
  ActorSub,ActorName,Detail,CreatedAt}`. `market.go` kinds: `AuditChannelPublish`, `AuditChannelUnpublish`,
  `AuditMetadataUpdate`, `AuditAppMetadataUpdate`. A featured change needs a new kind (`featured_update`)
  added to the migration constraint, `handleAuditList` validation (server.go ~1955 + message), BFF
  `validAuditKind` (playos-cloud/internal/web/marketplace.go:30), OpenAPI enums (`api/marketplace-v1.yaml`
  lines ~477 and ~503) and the console Audit kind select (`publisher.js` ~1428).
- Portal structure for shelves: `web/index.html` `<section id="catalog">` has the toolbar, `#category-chips`,
  `#catalog-notice`, `#catalog-list` (grid), `#load-more`, `#store-verify`; insert a `<div id="shelves" hidden>`
  between `#category-chips` and `#catalog-notice` (SSR-empty; rendered by `portal.js`). `portal.js`
  `parseMetaDoc` (line ~109) yields a map keyed by `app_id` with `name,type,description,publisher,categories,
  updated_at`; `metaIndex` already drives the `updated` sort/chips; catalog init (`initCatalogPage`, line
  ~865) awaits `metaPromise` before first paint (S146 CLS fix) — do the same with the featured promise.
  `loadStoreInfo`/`applyStoreInfo` (portal.js ~553/~588) fetch `/api/v1/marketplace/store` (sessionStorage
  TTL cache) and set store name/fingerprint text; theming extends these.
- `web-test`: `playwright.config.js` runs `python3 -m http.server ${PORT} --directory ../web` (so `/sw.js`
  at the web root is served automatically; `serve.py 8142` is only the LHCI server in CI); `support.js`
  mocks `/api/v1/marketplace/{store,catalog.json,meta.json,apps/*}` via `page.route` (the static store mock
  has no presentation fields today); visual baselines are 8 (`catalog/front/detail/404` × desktop/mobile);
  catalog/meta fixtures exist in `web-test/fixtures/`.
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
- **Store theming must not allow CSS injection or break the CSP.** Accent/logo values from store config are
  validated (accent `^#[0-9a-fA-F]{6}$`; homepage http(s) URL without credentials; logo URL passes the same
  allowlist as S146 screenshots — same-origin path or `https://store.playos.dev`, because the portal CSP
  `img-src 'self' data: https://store.playos.dev` would block any other host) and applied via
  `document.documentElement.style.setProperty('--accent', …)` only — never interpolate arbitrary strings
  into `<style>` or class names. Text/links use `textContent`/validated `href` (`rel="noopener"` target
  `_blank`). CSP is `style-src 'self'` for the portal HTML; property writes on `element.style` are allowed,
  inline `<style>` injection is not. `internal/config` validates the four store env vars at startup
  (invalid accent/URL fails config load like `validateURL` does) and `handleStore` appends each field only
  when non-empty (so an unconfigured store keeps the exact S133 response). Extend `loadStoreInfo`'s cached
  info object with `description/homepage/accent/logo_url` (the existing TTL cache key stays valid).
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
  the file through `http.ServeContent`, which resolves HEAD/Range/conditional requests internally — wrap the
  `http.ResponseWriter` to capture the final status, call `ServeContent`, and only when `status == 200 &&
  r.Method == GET && filename == expectedGpk` fire a best-effort `repo.IncrementDownload(ctx, appID, version)`
  in a goroutine with its own short timeout (e.g. 2 s), logging failures at debug/warn — never block or
  alter the response (206/304/404 are naturally excluded by the status check). Never count `icon.png`.
  Repository additions: `IncrementDownload(ctx, appID, version)`, `DownloadCount(ctx, appID, version)
  (int64, error)`, `DownloadCounts(ctx) (map[string]int64, error)` (key `appID+"@"+version` or a struct) on
  the interface, `PostgresRepository` (upsert `INSERT … ON CONFLICT (app_id, version) DO UPDATE SET
  downloads = package_downloads.downloads + 1, updated_at = now()`) and `MemoryRepository`.
  `packageDTO` is shared with the public published-detail response — add `downloads` only via an
  owner/admin-aware variant/parameter (`handlePackagesList`, owner/admin `handlePackageDetail`,
  publish/unpublish/metadata update responses; public detail keeps the S145/S146 body unchanged). The
  stats route is a new `case 3` subpath in the packages switch (`stats`, GET, `requireIdentity`, 404 for
  unknown package, `403 forbidden_publisher` for other publishers, `id.Admin` sees all).
- **Privacy:** stats are aggregate only; publisher sees only their own packages (owner check); admin sees
  counts; no per-player data exists. Document in `playos-spec` and (if relevant) the privacy page.
- **Featured list must only reference real published apps:** validate on write (each `app_id` passes
  `safeID`, has at least one `published` version — any channel, duplicates rejected, `blurb` ≤ 200 chars,
  cap ≤ 20 entries, empty list allowed to clear) with `400 invalid_request`; filter on read to apps with ≥1
  published version; deterministic order (`position` 0..n-1); `featured.json` is public and unsigned
  presentation data — it never changes the catalog's app set. Admin API contract: `GET
  /api/v1/marketplace/admin/featured` → `{ok, items:[{app_id, position, blurb, updated_at}]}`; `PUT` body
  `{items:[{app_id, blurb?}]}` replaces the ordered list in one transaction, appends one `featured_update`
  audit row **only when the list changes** (`app_id:""`, `version:""`, `channel:""`, `detail`: JSON or
  comma-joined app ids), and returns the saved items. `featured.json` → `{ok, generated_at, items:[{app_id,
  blurb?}]}` with sha256 ETag + `Cache-Control: no-cache` + `If-None-Match`→304 + HEAD (same pattern as
  `handleMetaJSON`). Repo methods to add on all three implementations: `ListFeatured(ctx)
  ([]FeaturedEntry, error)` and `ReplaceFeatured(ctx, items []FeaturedEntry, actorSub, actorName string,
  now time.Time) error` (plus `Download*` above); `FeaturedEntry{AppID string; Position int; Blurb string;
  UpdatedAt time.Time}`.
- **Migration numbering:** next is `0005_*` (after S145's `0004_app_metadata.sql`; S146 and S147 add no
  migrations) and `0006_*`; keep
  `IF NOT EXISTS`; `internal/market/migrate.go` applies every embedded file in lexical order
  (`RunMigrations(ctx, db, migrations.Files)`) and `TestMigrationsEmbedded` asserts the sorted list starts
  with `0001_marketplace.sql`, so new files are picked up automatically.
- **Two repository implementations:** add new store methods to the `market.Repository` interface **and** both
  `PostgresRepository` and `MemoryRepository` in `internal/market/market.go` (handler tests use the memory
  repository).
- **The service worker must be embedded, routed AND registered from an external script:** `web/embed.go`
  lists `index.html app.html notfound.html assets` in its `//go:embed` directive — add a root `sw.js` there
  and a `path == "/sw.js"` case (GET/HEAD) in `internal/httpapi/server.go` returning `Content-Type:
  text/javascript; charset=utf-8`, `Cache-Control: no-cache`, `Service-Worker-Allowed: /`; **add
  `handle /sw.js { reverse_proxy marketplaced:8080 }` to `playos-cloud/identity/proxy/Caddyfile`** (the store
  block is an explicit path allowlist) and a matching check in `identity/scripts/test-public-config.sh`
  (mirror the `/robots.txt` check at ~line 72). Registration cannot be inline: portal CSP is `script-src
  'self'`, so register from `portal.js` (or a new versioned `portal-sw.js`) behind `'serviceWorker' in
  navigator`, secure-context check (`https:` or `localhost`/`127.0.0.1`), `!previewMode`, and
  `window.addEventListener("load", …)` so LHCI/LCP are unaffected; ignore registration errors. `default-src
  'self'` already allows a same-origin worker, so no CSP edit is required; if you add `worker-src 'self'`,
  only in `index.html` + `app.html` (never `notfound.html`, `script-src 'none'`) and keep
  `internal/httpapi/portal_test.go` CSP assertions (~lines 226–275) in sync.
- **Playwright + service worker determinism:** set `use: { serviceWorkers: "block" }` in
  `web-test/playwright.config.js` so the existing 31 tests (and visual baselines) never touch the SW; the
  new offline/SW spec overrides with `test.use({ serviceWorkers: "allow" })` and its own context. The
  portal mocha-free SW registers on `http://127.0.0.1:8142` (secure context) — the static `python3 -m
  http.server` serves `/sw.js` from `web/` and `page.route` mocks cover the API calls; if a Chromium build
  bypasses route interception for SW-originated fetches, extend `web-test/serve.py` to serve the fixture
  API + `/sw.js` and point the webServer at it (document the choice in the Result). Bump portal versions
  in all HTML + `portal_test.go` pins (`portal.css?v=7`→`?v=8`, `portal.js?v=6`→`?v=7`; `notfound.html`
  also loads `portal.css`); the SW cache name must change whenever those versions change.
- **Console featured management is admin-only**; it goes through a new BFF proxy route in the S147 namespace
  — `GET/PUT /publisher/api/marketplace/admin/featured` (admin via `requireMarketplaceSession(w, r, true)`,
  `sameOriginWrite` CSRF + `readJSONBody` (≤ 16 KiB) on PUT, 503 `unsupported` when `MarketplaceURL` is empty,
  forward to `/api/v1/marketplace/admin/featured` with the session bearer token and stream status/JSON back)
  registered in `playos-cloud/internal/web/server.go` (~line 202) and implemented in `marketplace.go`, with
  `publisherAPIRoutes` (`publisher.go` line ~54) updated so wrong-method requests still return JSON 405, and
  tests in `marketplace_test.go`. `downloads` on the package list needs no extra BFF route (the S147
  `GET /publisher/api/marketplace/packages` proxy forwards the marketplace JSON unchanged). Console UI
  (foundation): show `downloads` in `packageRow` when present (`· N downloads`, `toLocaleString()`); add a
  new **admin-only `Featured` tab** (`tabsFor(me)` push after `audit`: `{id:"featured", label:"Featured"}`;
  `renderPanel` branch) with `renderAdminFeaturedPanel`: fetch the current list and the published apps
  (`GET /publisher/api/marketplace/packages` filtered to published, distinct `app_id`s), render ordered rows
  with move up/down, blurb input (≤ 200), remove, an add-app select, and Save → `PUT …/admin/featured` with
  `{items:[{app_id, blurb}]}`, status/errors via `#publisher-status`/`errorBlock`. Bump
  `publisher.js?v=2`→`?v=3` and `publish.css?v=2`→`?v=3` in `publish.html` when the JS/CSS change; add
  `featured_update` to the Audit kind select options in `publisher.js`.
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
   default `#5cc8ff`) and `logo_url` (same-origin path or `https://store.playos.dev` path), each appended
   **only when configured**, set by env/config (`PLAYOS_MARKETPLACE_STORE_DESCRIPTION`,
   `PLAYOS_MARKETPLACE_STORE_HOMEPAGE`, `PLAYOS_MARKETPLACE_STORE_ACCENT`, `PLAYOS_MARKETPLACE_STORE_LOGO_URL`,
   validated in `internal/config` at startup; documented in `docs/selfhost.md` / `docs/vps-deploy.md` /
   `deploy/docker-compose.dev.yml` and, if added to the official compose, `playos-cloud/identity/
   docker-compose.yml` + `.env.example`). Existing fields unchanged. The portal validates again client-side
   (same allowlists) and applies name/description/homepage/logo via `textContent`/`href`/`src` and accent via
   `documentElement.style.setProperty('--accent', …)`; invalid/missing values fall back to the current
   defaults. DOM hooks: `[data-store-name]` (existing), new `[data-store-description]` (footer paragraph),
   `#store-homepage` link (hidden unless valid), `#store-logo` img (hidden unless valid).
2. **Featured list is store config in the database, admin-managed.**
   Migration `0005_store_featured.sql` adds `store_featured (app_id TEXT PRIMARY KEY, position INT NOT NULL,
   blurb TEXT NOT NULL DEFAULT '', updated_at TIMESTAMPTZ NOT NULL DEFAULT now())` **and re-creates
   `marketplace_audit_kind_check` with `featured_update` added** (same DROP/ADD pattern as 0004); API
   `GET/PUT /api/v1/marketplace/admin/featured` (admin only, audited as `featured_update` only on change)
   accepts an ordered list of published apps (validated, capped at 20); public
   `GET /api/v1/marketplace/featured.json` returns `{ok, generated_at, items:[{app_id, blurb?}]}` filtered to
   apps with ≥1 published version, deterministic, sha256 ETag/no-cache/304/HEAD. No signature (display-only).
   Add `featured_update` to the audit-kind allowlists everywhere (see gotchas).
3. **Portal shelves:** a `<div id="shelves" hidden>` container in `web/index.html` (between `#category-chips`
   and `#catalog-notice`) renders two shelves by `portal.js`: "Featured" (from `featured.json`, hidden when
   empty) and "New" (top 6 catalog apps by `metaIndex[app].updated_at` desc, tie-break `app_id`; hidden
   without metadata or entries) above the catalog grid; each shelf has a "Browse all" link/button scrolling to
   `#catalog-list`; shelf cards reuse `catalogCard` and link `/app/<id>`. Shelves are hidden while a search /
   type / category filter is active (they describe the unfiltered catalog). All shelf data joins with the
   signed catalog (catalog wins on version/size/sha256/url; unknown/unpublished featured ids are dropped).
   Catalog init awaits `metaPromise` + `featuredPromise` before the first paint (same no-CLS rule as S146).
4. **Service worker is conservative and versioned.** `GET /sw.js` served by `marketplaced` from the embedded
   root `web/sw.js` (`Cache-Control: no-cache`, `Content-Type: text/javascript`,
   `Service-Worker-Allowed: /`; Caddy route + `embed.go` + `test-public-config.sh` check). Behavior:
   navigation requests (GET, `mode == "navigate"`) network-first → cache the 200 response, offline fallback to
   the cached same URL else cached `/`; same-origin `/assets/*` cache-first; data GETs stale-while-revalidate
   for an explicit allowlist — `/api/v1/marketplace/catalog.json` (any `?channel=`), `meta.json`,
   `featured.json`, `store`, `/api/v1/marketplace/apps/<id>` (cache 200 responses only). Never cache
   `POST/PUT/DELETE`, `/auth*`, `/api/v1/marketplace/admin/*`, `?catalog=` previews, 302s or non-2xx; pass
   everything else through. Cache names `playos-portal-<VERSION>`; `install` precaches the shell HTML + the
   versioned portal assets listed in one constant; the worker does not call `skipWaiting()` — the new worker
   activates on the next full navigation after old clients close and `activate` deletes non-current caches.
   Registration lives in `portal.js` (`window.addEventListener("load")`, `'serviceWorker' in navigator`,
   secure context check, skipped for `?catalog=` previews). Existing Playwright tests run with
   `serviceWorkers: "block"`; a dedicated `web-test` spec sets `"allow"` and tests offline + cache purge.
   Keep the S142 offline banner/`localStorage` catalog cache working with the SW present.
5. **Download counts are aggregate and privacy-preserving.** Migration `0006_package_downloads.sql` adds
   `package_downloads (app_id TEXT, version TEXT, downloads BIGINT NOT NULL DEFAULT 0, updated_at TIMESTAMPTZ,
   PRIMARY KEY(app_id, version))`. `handleDownload` counts successful full `GET` 200 `.gpk` responses
   (status-capture wrapper around `http.ServeContent`; best-effort async goroutine with its own timeout, no
   failure of the download; no personal data recorded). Owner/admin API:
   `GET /api/v1/marketplace/packages/{app_id}/{version}/stats` (new `case 3` subpath) returns `{ok, app_id,
   version, downloads}` to the owning publisher or admin (403 for other publishers, 404 unknown package); the
   publisher package list response and the owner/admin package responses gain an additive `downloads` field;
   the **public** published-detail response must stay unchanged (no `downloads`). The portal does not show
   download counts in this sprint; document the aggregate/approximate privacy rule in `marketplace.md`.
6. **Console integration:** Packages tab shows the aggregate `downloads` per package (from the list response,
   `N downloads` when the field is present); admins get a new **`Featured` tab** (after `Audit`) with an
   ordered list editor (add published app from a select, move up/down, optional blurb ≤ 200, remove, Save →
   `PUT /publisher/api/marketplace/admin/featured`). Audit tab kind filter gains `featured_update`. Both go
   through the S147 BFF proxy patterns (role checks, `sameOriginWrite` CSRF, server-side token); non-admins
   never see the Featured tab and get 403 from the BFF. Bump `publisher.js`/`publish.css` to `?v=3`.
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
| `playos-marketplace` | migrations `0005_store_featured.sql` (table + audit kind `featured_update`) + `0006_package_downloads.sql`; `internal/config` store presentation env validation; `internal/market` `FeaturedEntry`, `ListFeatured`/`ReplaceFeatured`, `IncrementDownload`/`DownloadCount`/`DownloadCounts` (interface + Postgres + memory), `AuditFeaturedUpdate`; `internal/httpapi` `handleStore` additive fields, featured admin API + `featured.json`, stats route, owner/admin-only `downloads` DTO, `handleAuditList` kind, status-capturing `handleDownload` increment, `/sw.js` route + `web/embed.go`; `web/assets/portal.js` store theming + shelves + SW registration, `web/sw.js`, `web/index.html` `#shelves`/store hooks, `web/assets/portal.css` shelves, version bumps `portal.css?v=8`/`portal.js?v=7`; `api/marketplace-v1.yaml`; docs (`selfhost.md`, `vps-deploy.md`, `deploy/docker-compose.dev.yml`, `web/README.md`); Go tests + `portal_test.go` pins/markers; `web-test` fixtures (`featured.json`, store presentation), `support.js`, `playwright.config.js` `serviceWorkers: "block"`, new shelves/theming/offline specs, regen catalog visual baselines |
| `playos-cloud` | BFF proxy routes `GET/PUT /publisher/api/marketplace/admin/featured` (`server.go` + `marketplace.go`, `publisherAPIRoutes` regex, `marketplace_test.go`); `validAuditKind` gains `featured_update`; **`identity/proxy/Caddyfile` `handle /sw.js` + `identity/scripts/test-public-config.sh` check**; optional store env vars in `identity/docker-compose.yml` + `.env.example` (only if added to compose); `test-public-local.sh` rehearsal (featured + download stats) |
| `playos-foundation` | `site/assets/publisher.js` downloads in `packageRow`, admin `Featured` tab/panel, `featured_update` audit option; `publish.css`; `publish.html` `publisher.js?v=3`/`publish.css?v=3`; extend `tools/web/tests/publisher.spec.js` (downloads, Featured tab admin-only, save via mocked BFF), checks |
| `playos-spec` | `marketplace.md`/`store-client.md` updates; Sprint 149 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S149-T1 | Store presentation fields (`/store` additive only when set, config validation + env docs) + portal theming with client validation and CSP-safe logo/homepage (B6 follow-up) + hostile-value tests | `playos-marketplace` | done |
| S149-T2 | Featured list: `0005_store_featured.sql` (table + `featured_update` audit kind) + repo methods (Postgres + memory) + admin API (GET/PUT, audited, validated, capped) + public `featured.json` (ETag/304/HEAD) + tests; audit kind across `handleAuditList`, OpenAPI, BFF `validAuditKind`, console filter (B12) | `playos-marketplace`, `playos-cloud`, `playos-foundation` | done |
| S149-T3 | Portal shelves (`#shelves`: Featured + New) joined with signed catalog, awaited before first paint; hidden when empty or filtered; `#store-*` theming hooks; fixture `featured.json`; regen catalog visual baselines (B12) | `playos-marketplace` | done |
| S149-T4 | Service worker `web/sw.js` + embed/route/Caddy headers + `portal.js` deferred registration + versioned caches/allowlist + `serviceWorkers: "block"` default in web-test + offline/cache-purge spec (B7 offline) | `playos-marketplace`, `playos-cloud` | done |
| S149-T5 | Download counters (`0006_package_downloads.sql`, status-capturing best-effort increment) + stats endpoint (owner/admin 403/404) + owner/admin-only `downloads` in DTOs (public detail unchanged) + privacy docs + tests (C admin stats) | `playos-marketplace` | done |
| S149-T6 | Console UI: `packageRow` downloads, admin-only `Featured` tab/panel via BFF proxy (`publisher.js?v=3`/`publish.css?v=3`), `featured_update` audit filter; BFF featured routes + route-regex/405 + tests | `playos-foundation`, `playos-cloud` | done |
| S149-T7 | Docs/OpenAPI (`marketplace.md`, `web/README.md`, selfhost/vps docs, `api/marketplace-v1.yaml`) + `test-public-local.sh` rehearsal (featured → featured.json → download → stats) + LHCI/web checks + close-out: Result write-up, roadmap/STATUS updates | `playos-marketplace`, `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `GET /api/v1/marketplace/store` includes the additive presentation fields **only when configured** (the
   unconfigured response is byte-identical to S133); invalid config values fail `internal/config` validation;
   the portal applies name/description/logo/accent with client validation and falls back cleanly on hostile
   values (non-hex accent, `javascript:`/external logo, bad homepage); the logo passes the CSP `img-src`
   allowlist.
2. `GET/PUT /api/v1/marketplace/admin/featured` is admin-only, validated (≤20, unique safe ids, published
   apps only, blurb ≤200, empty clears), audited as `featured_update` only on change, and the new audit kind
   is accepted by `handleAuditList`, the BFF audit proxy and the console filter; `featured.json` lists only
   apps with ≥1 published version in order with sha256 ETag/no-cache/304/HEAD; the portal renders the
   Featured shelf (hidden when empty or filtered) and a New shelf from `meta.json`; shelf joins never
   override catalog version/size/sha256/url; no CLS from shelves.
3. `/sw.js` is served with correct headers (`Content-Type: text/javascript`, `Cache-Control: no-cache`,
   `Service-Worker-Allowed: /`), is routed through `identity/proxy/Caddyfile` + `test-public-config.sh` check,
   and is registered from `portal.js` after `load` on secure origins only (never for `?catalog=` previews);
   with Playwright (`serviceWorkers: "allow"` in the dedicated spec) the portal shell and last catalog load
   offline (network disabled); preview and mutations/auth/`admin/*`/302 requests are not intercepted; stale
   caches are purged on version bump; existing tests run with `serviceWorkers: "block"` and stay green.
4. Download counters increment only on successful full `GET` 200 `.gpk` responses (not HEAD/404/416/206/304 or
   `icon.png`), failures in counting never fail a download; `GET /packages/{app}/{ver}/stats` returns counts
   only to the owner/admin (403 other publisher, 404 unknown); the package list/owner responses expose
   `downloads` while the public published-detail response does **not**; no personal data stored.
5. Publisher console shows aggregate downloads per package; admins get the `Featured` tab (hidden for
   publishers) that saves the ordered list + blurbs through `PUT /publisher/api/marketplace/admin/featured`
   (admin role, CSRF, validation; BFF and console tests), and the audit filter includes `featured_update`.
6. `go test ./...` (marketplace), `go test ./internal/web/...` (cloud), `node web/tests/portal_logic_test.js`,
   `node --check` on changed JS, Foundation checks (`check-site.sh`, `check-public-auth.sh`,
   `check-web-tokens.sh`) + `tools/web` Playwright, `web-test` Playwright (31 existing with SW blocked + new
   shelves/theming/offline tests, visual baselines regenerated for catalog if shelves change them), the
   store-portal Lighthouse budgets (`web-test/lighthouserc.json` + `lighthouserc.desktop.json` against
   `web-test/serve.py`), `test-public-config.sh`, `security-audit.sh --static`, and an extended local rehearsal
   pass; signed catalog golden tests unchanged.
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
- **Browser (Playwright, S144/S146 tooling):** `web-test` with `serviceWorkers: "block"` for all existing
  specs (visual baselines stable) plus a dedicated SW-allowed spec: portal shelves rendering (new
  `fixtures/featured.json` + existing meta), store theming valid/invalid/hostile config (custom store mock),
  offline shell + last catalog with network disabled, cache purge after a version change, preview `?catalog=`
  and admin/auth mutations untouched; regenerate catalog visual baselines if the shelves change the default
  fixture view. Foundation `publisher.spec.js`: downloads text, admin `Featured` tab load/reorder/save,
  publisher sees no Featured tab, `featured_update` shows in the Audit kind filter.
- **Local stack:** `test-public-local.sh` extended: admin `PUT /api/v1/marketplace/admin/featured` →
  `featured.json` shows the published app → download the `.gpk` → `stats` reports 1 → console BFF
  (`/publisher/api/marketplace/packages` includes `downloads`; admin featured route round-trip) → audit row
  `featured_update`.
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
| Service worker breaks existing Playwright tests or visual baselines | `serviceWorkers: "block"` in `web-test/playwright.config.js`; SW only in the dedicated `allow` spec |
| SW registration hurts LHCI performance budgets | register on `window` `load` event; ignore failures; budgets re-measured |
| Public package detail accidentally exposes downloads | owner/admin-aware DTO variant; explicit test that anonymous prod-published detail has no `downloads` |
| New audit kind rejected by Postgres CHECK / BFF validation | migration 0005 recreates `marketplace_audit_kind_check`; update all four allowlists + OpenAPI + tests |

---

## Result (2027-01-02)

All seven tasks are implemented; the signed `catalog-v1`, the device Store client and the
golden vectors are unchanged.

### Delivered

- **Store presentation fields (T1):** `internal/config` adds `StoreDescription`,
  `StoreHomepage`, `StoreAccent`, `StoreLogoURL` (`PLAYOS_MARKETPLACE_STORE_{DESCRIPTION,
  HOMEPAGE,ACCENT,LOGO_URL}`) validated at startup (description ≤ 300 chars no control chars;
  homepage https/no credentials; accent `^#[0-9a-fA-F]{6}$`; logo same-origin `/path` or an
  https URL on the store's own public host). `handleStore` appends `description`, `homepage`,
  `accent`, `logo_url` **only when configured** (the unconfigured response is byte-identical
  to S133). `portal.js` extends `parseStoreInfo`/`loadStoreInfo`/`applyStoreInfo`: validated
  accent applied via `documentElement.style.setProperty("--accent", …)` (no CSS text
  injection), description/homepage/logo via `textContent`/`href`/`src` into
  `#store-description`, `#store-homepage`, `#store-logo` (hidden when absent/invalid; logo
  restricted to the CSP `img-src` allowlist). Docs: `docs/selfhost.md` env table,
  `docs/vps-deploy.md`, `deploy/docker-compose.dev.yml`.
- **Featured list API (T2):** migration `0005_store_featured.sql` creates `store_featured`
  (`app_id`, `position`, `blurb`, `updated_at`) and recreates `marketplace_audit_kind_check`
  with `featured_update`; `market.AuditFeaturedUpdate`, `FeaturedEntry`,
  `Repository.ListFeatured`/`ReplaceFeatured` (Postgres transactional replace + audit on
  change only + Memory equivalent). Admin `GET/PUT /api/v1/marketplace/admin/featured`
  (admin role; PUT body ≤ 16 KiB, ≤ 20 entries, unique `safeID` app ids, each app must have
  a published version, blurb ≤ 200 via `normalizeShortText`, empty clears; audited
  `featured_update` only on change with `detail` = comma-joined app ids) and public
  `GET /api/v1/marketplace/featured.json` (`{ok, generated_at, items:[{app_id, blurb?}]}`,
  filtered on read to apps with ≥1 published version, sha256 ETag, `Cache-Control:
  no-cache`, 304, HEAD). Audit kind added to `handleAuditList` (+ message), cloud BFF
  `validAuditKind`, OpenAPI enums (2), console Audit filter; OpenAPI endpoints/schemas
  added.
- **Portal shelves (T3):** `web/index.html` gains `<div id="shelves" hidden>` between
  `#category-chips` and `#catalog-notice`; `portal.js` adds `parseFeaturedDoc` and
  `shelfNewItems` (pure helpers exported for the Node tests), fetches `featured.json`
  alongside the catalog and `meta.json` before the first paint (no CLS), and renders a
  **Featured** shelf (cover cards + blurb) and a **New** shelf (top 6 by `meta.json`
  `updated_at` desc, tie-break app id) with a "Browse all" → `#catalog-list` link; shelves
  hide while search/type/category filters are active and when empty. `portal.css` shelf/
  store styles; versions bumped to `portal.css?v=8` / `portal.js?v=7` (all HTML + portal
  tests). Fixture `web-test/fixtures/featured.json`, `support.js`/`serve.py` mocks; catalog
  desktop/mobile visual baselines regenerated.
- **Service worker (T4):** `web/sw.js` (cache `playos-portal-playos-store-v8`): install
  precaches `/` + versioned assets; navigations network-first with cached-shell fallback;
  `/assets/*` cache-first; allowlisted data GETs (`catalog.json` incl. `?channel=`,
  `meta.json`, `featured.json`, `store`, `apps/<id>`) stale-while-revalidate; never
  intercepts non-GET, cross-origin, `/auth*`, `/api/v1/marketplace/admin/*`, `/sw.js`,
  `*.og.png` or `?catalog=` previews; no `skipWaiting()`; `activate` deletes old
  `playos-portal-*` caches and claims clients. Route `GET/HEAD /sw.js` in `server.go`
  (`Content-Type: text/javascript; charset=utf-8`, `Cache-Control: no-cache`,
  `Service-Worker-Allowed: /`), `web/embed.go` embeds `sw.js`, Caddy store block
  `handle /sw.js` + `test-public-config.sh` check. Registration in `portal.js`
  (`window` `load`, `'serviceWorker' in navigator`, https/localhost only, skipped for
  previews). `web-test/playwright.config.js` runs `serve.py` and sets `serviceWorkers:
  "block"` for existing suites; new SW-allowed `offline.spec.js` (offline shell+catalog,
  cache purge, preview no-registration).
- **Download counters + stats (T5):** migration `0006_package_downloads.sql`
  (`package_downloads`); `Repository.IncrementDownload`/`DownloadCount`/`DownloadCounts`
  (Postgres upsert + memory). `handleDownload` wraps `http.ServeContent` with a
  status-capturing writer and fires a best-effort goroutine (`2 s` timeout, logs failures)
  only for `GET` + status 200 + `.gpk` (HEAD/Range 206/304/404/`icon.png` excluded).
  `GET /api/v1/marketplace/packages/{app}/{ver}/stats` (new `case 3` subpath; owner/admin,
  401 anonymous, 403 other publisher, 404 unknown). Owner/admin package responses
  (list, owner detail, metadata update) include `downloads`; the **public** published-detail
  response is unchanged (no `downloads`). Portal does not show counts; privacy/display-only
  rules documented in `marketplace.md`.
- **Cloud BFF + console (T6):** `GET/PUT /publisher/api/marketplace/admin/featured`
  (admin only via `requireMarketplaceSession(…, true)`, `sameOriginWrite` CSRF on PUT,
  `readJSONBody` 16 KiB, 503 `unsupported` when unconfigured, bearer forward, upstream
  status/JSON passthrough), registered in `server.go`, `publisherAPIRoutes` updated for
  JSON 405 fallback, `marketplace_test.go` `TestPublisherMarketplaceAdminFeatured`,
  `validAuditKind` + `featured_update`. Foundation console: `packageRow` shows
  `N downloads`; new admin-only **Featured** tab (after Audit) with
  `renderAdminFeaturedPanel` (loads current list + published apps, add select, move
  up/down, remove, blurb input ≤ 200, Save → PUT), `featured_update` in the Audit kind
  filter; `publisher.js?v=3` / `publish.css?v=3`. Tests extended in
  `tools/web/tests/publisher.spec.js` (downloads text, no Featured tab for publishers,
  audit option, full admin Featured edit/reorder/save round-trip).
- **Docs/rehearsal/close-out (T7):** OpenAPI (`Store` additive fields, `featured.json`,
  `admin/featured`, `stats`, `/sw.js`, `FeaturedItem` schema, `Package.downloads`, audit
  enums), `marketplace.md` §12 paragraph, `web/README.md`, selfhost/vps docs,
  dev-compose envs, `playos-cloud/README.md`, `playos-foundation/README.md`,
  `playos-marketplace/AGENTS.md`; `test-public-local.sh` S149 rehearsal block; this
  Result, `roadmap.md`, `playos-memorymap/STATUS.md`.

### Verification evidence

| Check | Result |
|---|---|
| `playos-marketplace`: `gofmt -l`, `go vet ./...`, `go build ./...`, `go test ./...` | clean; all packages pass (new `storefront_test.go`: presentation fields, featured API/JSON/audit, download counters/stats/DTO gating, `/sw.js`) |
| Marketplace Postgres integration (`TEST_DATABASE_URL`, `postgres:16-alpine`) | **PASS** — migrations 0005/0006 idempotent; `ReplaceFeatured`/audit-on-change, `IncrementDownload`/counts on Postgres |
| Marketplace JS/portal: `node --check web/sw.js web/assets/portal.js`, `node web/tests/portal_logic_test.js`, `web/tools/check-web-tokens.sh` | pass (16 logic groups; token check OK) |
| `web-test` Playwright (`npx playwright test`) | **38 passed** (31 existing with `serviceWorkers: "block"` + 4 `storefront.spec.js` + 3 `offline.spec.js`); catalog visual baselines regenerated |
| `web-test` LHCI mobile + desktop (`serve.py 8142`) | all assertions pass (budgets unchanged) |
| `playos-cloud`: `gofmt` (changed files), `go vet ./...`, `go test ./internal/web/... ./internal/httpapi/ ./internal/publisher/` | pass (`TestPublisherMarketplaceAdminFeatured` covers admin/publisher 403, CSRF, content-type/size, passthrough, 405/404 fallback, audit filter, 503 unconfigured) |
| Cloud config/security: `test-public-config.sh`, `bash -n identity/scripts/*.sh`, `security-audit.sh --static`, compose YAML | pass (new `/sw.js` Caddy route check; audit 0 failures/0 warnings) |
| Local public-stack rehearsal (`identity/scripts/test-public-local.sh`, disposable compose stack) | **PASS** — existing flows + S149 block: publisher 403 on featured GET/PUT, admin featured round-trip, public `featured.json` shows curated app+blurb, `/sw.js` served with worker headers through Caddy, `.gpk` download increments the owner-visible `downloads`, stats 401 anonymously and public detail has no `downloads`, `featured_update` audit event |
| `playos-foundation`: `check-site.sh`, `check-public-auth.sh`, `check-web-tokens.sh`, `build-media.py --check`, `tools/web` Playwright | pass; **78 passed, 2 skipped** (80 tests; publisher spec 15 incl. Featured tab) |
| `playos-spec`: `bash tools/check-sprints.sh`, `mdbook build` | 168 docs, 0 failures; builds (pre-existing warnings only) |

### Decisions taken

- **No extra BFF route for package stats:** the console reads `downloads` from the package
  list response (already proxied by S147); the stats endpoint remains a direct marketplace
  API (used by CLI/tools), so the rehearsal verifies the counter through the owner package
  list and asserts anonymous stats → 401.
- **Service worker version/caches:** `playos-store-v8` matches `portal.css?v=8` /
  `portal.js?v=7`; registration lives in `portal.js` after `window.load` (CSP-friendly),
  skipped in preview mode.
- **`web-test` harness:** `python3 serve.py` is now the Playwright webServer (so
  SW-originated fetches hit fixture APIs) and `serviceWorkers: "block"` keeps the existing
  suites deterministic; the offline spec opts in with `"allow"`.
- **Existing suite selectors** were scoped to `#catalog-list .app-card`/`.app-name` so the
  new shelf cards do not change the grid counts.
- **Store presentation envs** are documented (selfhost/vps/dev-compose) but not added to
  the official `playos-cloud/identity/docker-compose.yml` (defaults leave `/store`
  unchanged); add them there when a community store wants custom branding.
- **Featured shelf in preview mode:** `featured.json` is still fetched (a static preview
  without the file just gets an empty shelf; `meta.json`-driven New shelf still works).

### Remaining / parked

- Live VPS/GitHub deploy of S149 is not part of this implementation turn.
- Optional store presentation envs in the official cloud compose (documented only).
- S150 (web localization, German draft) is the last Lane R sprint and is now next.

