# Sprint 146 — Rich App Detail, Shareable Pages and Store Transitions

**Goal:** Turn the Store app page into a real product page (publisher, categories, screenshots, release notes,
version history, install guidance) and make every `/app/<app_id>` link shareable: server-rendered HTML head
metadata, JSON-LD, sitemap/robots, per-app OG images and an indexing decision, plus View Transitions between
the catalog grid and the detail page.

**Primary outcome:** `https://store.playos.dev/app/<app_id>` returns server-injected `<title>`, description,
canonical, Open Graph/Twitter metadata, JSON-LD and a generated `/app/<app_id>/og.png`; the page renders the
[Sprint 145](Sprint-145.md) metadata (screenshots gallery, release notes, version history, publisher,
categories) joined against the signed catalog with the catalog authoritative for version/size/sha256/url; the
list has category chips and a "Recently updated" sort; catalog ↔ detail animates with View Transitions and
degrades cleanly under `prefers-reduced-motion`; robots/sitemap let public app pages be crawled.

**Status:** 🟡 Specified (2027-01-01) — implementation not started. Realigned 2027-01-01 after S144 landed (browser tooling, trust/SEO pages, portal asset versions tokens.css?v=1 / portal.css?v=6 / portal.js?v=5 / config.js?v=3).

**Sequencing:** Phase 2 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.2 B2/B3/B5/B8, §8 open questions 2–3). Depends on [Sprint 145](Sprint-145.md) (metadata views) and
[Sprint 142](Sprint-142.md) (portal state/URL/cache); builds on [Sprint 133](Sprint-133.md). Gates
[Sprint 147](Sprint-147.md) (console shows the same metadata) and [Sprint 149](Sprint-149.md) (featured
shelves). Touches `playos-marketplace` (`web/`, `internal/httpapi/`, `web/embed.go`), `playos-spec`
(`store-client.md`/`marketplace.md` notes, Result), `playos-memorymap`. No OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§4.2 B2/B3/B5/B8, §4.7, §8), `playos-marketplace/internal/httpapi/server.go`
(`handlePortalApp`, `handlePortalAppQuery`, `servePortalPage`, `handlePortalAsset`, `handleCatalog`,
`handleApp`), `web/embed.go`, `web/{index,app,notfound}.html`, `web/assets/{portal.js,portal.css}`, the
Sprint 145 endpoints in `api/marketplace-v1.yaml`, `playos-marketplace/internal/httpapi/portal_test.go`, and
[Sprint 133](Sprint-133.md), [Sprint 142](Sprint-142.md), [Sprint 145](Sprint-145.md).

### State of the world (condensed — still authoritative)

- Portal routing in `marketplaced`: `GET /` serves embedded `index.html`; `GET /app.html?id=<id>` and
  `GET /app/<app_id>` validate `portalAppIDValid(id)` and `catalogHasApp` (checks the signed prod catalog) and
  then serve the **same embedded `app.html` bytes** via `servePortalPage` (Cache-Control: no-cache,
  X-Content-Type-Options: nosniff); invalid/unknown → embedded `notfound.html` with 404. `/assets/*` serves
  embedded assets with content types and 1-day cache (config.js no-cache). Unknown paths are JSON 404.
- `app.html` has a static `<title>App — PlayOS Store</title>`, static OG tags, `<meta name="robots"
  content="noindex">`, and a CSP meta; `portal.js` sets `document.title = item.name + " — PlayOS Store"` after
  the catalog loads, and renders the detail card (icon, title, version/size/store/API badges, description,
  "Download .gpk" primary button, back link, install note, info grid with App ID/version/size/type/min API/
  source/SHA-256).
- S145 adds `GET /api/v1/marketplace/meta.json` (per-app publisher, categories, updated_at, icon/name/description)
  and extends `GET /api/v1/marketplace/apps/{app_id}` with `metadata` (long_description, homepage, license,
  screenshots[], categories, publisher, updated_at) and per-version `release_notes`, `published_at`,
  `channels`, `size`, `sha256`, `min_api`, `architecture`. The signed catalog remains authoritative for the
  app set, version, size, sha256 and download URL; metadata is display-only. `catalog-v1` is unchanged and
  `playos-runtime` verification is strict (do not add signed fields).
- `internal/catalog` holds the signed `Catalog`/`Item` structs and can rebuild the prod catalog
  (`rebuildCatalogLocked`, `catalogs[market.ChannelProd]` entries hold signed bytes); there is no
  per-app server-side HTML templating today — `servePortalPage` writes embedded bytes verbatim.
- Portal tests: `internal/httpapi/portal_test.go` (shell/assets, app detail + 404, unchanged API) — extend it.
- Go standard library only (plus `github.com/lib/pq`); no HTML templating engine other than `html/template`
  (already used in `playos-cloud`, not in `marketplace` yet — stdlib is fine). PNG encoding: `image/png` in
  stdlib; icons may be PNG/JPEG fetched by the worker (S121) — check the icon storage path handling in
  `internal/market` (`IconPath`, `icon_url`) before composing OG images; a missing/unreadable icon must fall
  back to a generated monogram, never fail the route.
- CSP in `index.html`/`app.html` is a `<meta>` tag; `img-src` currently allows `'self' data: https://store.playos.dev`.
  Screenshots from metadata may point to allowlisted external hosts — update `img-src` accordingly (see
  decisions) and keep `script-src 'self'`.

### Gotchas that will cost hours

- **HTML injection is the main risk.** Any server-injected `<title>`/meta/JSON-LD must be HTML-escaped
  (`html.EscapeString` or `html/template`) and JSON-LD must be built with `encoding/json` then escaped for the
  `<script type="application/ld+json">` context (`</script>` must not be injectable). Catalog names/descriptions
  are publisher-controlled strings.
- **JSON-LD vs `script-src 'self'`:** the injected `<script type="application/ld+json">` is a non-executable
  data block and is not governed by `script-src 'self'` under CSP3, so no CSP change (and no `'unsafe-inline'`)
  is required; `script-src 'self'` still blocks inline *executable* JS, which the portal has none of.
  Foundation's S144 uses inline JSON-LD but sets no CSP, so it is not a precedent for the store portal. Assert
  the JSON-LD block survives serving in the S144 Playwright test; if a target browser blocks it, add a
  per-element `nonce` (or hash) for that one element — never weaken `script-src`.
- **`app.html` is also served for `/app.html?id=`** — both routes must get the same injected head, or
  `/app.html?id=` should 302 to `/app/<id>` (S142) so only one URL carries metadata; do not leave a noindex
  duplicate. Canonical must point to `https://store.playos.dev/app/<app_id>`.
- **Keep the client boot working.** Injecting the head into the embedded `app.html` must not break the JS
  bootstrapping (`data-page="app"`, `#app-detail`, script tags). Use stable marker comments or a
  minimal templating of head placeholders; unit-test both the injected and default pages.
- **`web/embed.go` has an explicit embed list** (`//go:embed index.html app.html notfound.html assets`): any
  new template/asset (for example a head template fragment or extra script/CSS) must be added to that
  directive or it is missing from the binary; `servePortalPage`/`handlePortalAsset` read only from `webui.FS()`.
- **Asset versions are asserted in tests.** Portal assets are cached aggressively (`public, max-age=86400`),
  so the three pages pin versions — `tokens.css?v=1`, `portal.css?v=6`, `portal.js?v=5`, `config.js?v=3` in
  `web/index.html`, `web/app.html`, `web/notfound.html`. Any portal CSS/JS change must bump the version in all
  three pages **and** in `internal/httpapi/portal_test.go` (`TestPortalServesCatalogShellAndAssets` and
  `TestPortalAppDetailAndNotFound` assert `portal.js?v=5`; `TestPortalCSPAndShellMarkers` asserts
  `tokens.css?v=1`, `portal.js?v=5`, `portal.css?v=6`), and regenerate `web-test` visual baselines when UI
  changes (rule documented in `web/README.md`).
- **Store portal has no Lighthouse budget yet** (S144 added foundation-only budgets; the marketplace suite
  is smoke/axe/visual). Close that in this sprint:
  - Add `playos-marketplace/web-test/serve.py` (stdlib static server for `../web` on 127.0.0.1:8142, port arg,
    `PORT` override) that also serves the fixture endpoints same-origin: `/api/v1/marketplace/store` (Test
    Store JSON), `/api/v1/marketplace/catalog.json` = `fixtures/catalog.json` with `ETag: "cat-v1"` (304 on
    `If-None-Match`), `/auth/session` signed-in `{enabled:true,authenticated:true,username:"player",
    roles:["player","publisher"]}` with CORS headers, `/app/<id>` → `app.html`, `/assets/*` → `../web/assets`.
  - Add `@lhci/cli` 0.18.0 to `web-test/package.json` + lock and two configs: `web-test/lighthouserc.json`
    (mobile preset, `http://127.0.0.1:8142/`) and `web-test/lighthouserc.desktop.json` (desktop preset,
    `http://127.0.0.1:8142/`), one run each, `settings.blockedUrlPatterns` for `*auth.playos.dev*` and
    `https://store.playos.dev/*`, `skipAudits: ["is-on-https"]`, `chromeFlags: ["--no-sandbox"]`,
    `upload.target: filesystem` (`.lighthouseci` is already gitignored). Assertions mirror S144: performance
    ≥0.85, accessibility ≥0.95, best-practices ≥0.90, SEO ≥0.90, LCP ≤2000 ms, CLS ≤0.05, TBT ≤200 ms,
    `resource-summary:script:size` ≤81920 B, `resource-summary:stylesheet:size` ≤51200 B,
    `resource-summary:image:size` ≤819200 B.
  - Extend the `marketplace-verify.yml` `portal browser tests` step: after Playwright, start
    `python3 serve.py 8142 &`, wait for `GET /`, export `CHROME_PATH="$(node -e
    'console.log(require("playwright").chromium.executablePath())')"` and run
    `npx lhci autorun --config=lighthouserc.json` then `--config=lighthouserc.desktop.json`.
  - Record the measured values in the Result; adjust thresholds only with recorded evidence. S149's
    service-worker/featured changes must keep these budgets green. Update `web/README.md` test notes.
- **Per-version fields already exist:** `GET /api/v1/marketplace/apps/{app_id}` already returns
  `name`, `description`, `icon_url`, `release_notes`, `categories`, `publisher_name`, `published_at`, `size`,
  `sha256`, `min_api`, `url`, `type` per version — consume them instead of expecting new ones from S145; S145
  adds only `channels`, `architecture`, the top-level `metadata` object and `meta.json`.
- **No caching surprises:** `servePortalPage` sets `Cache-Control: no-cache`; keep that for HTML (metadata
  changes), allow long cache for `/assets/*` and `og.png` (`public, max-age=…` with content hash/ETag).
- **OG image generation must be bounded:** fixed 1200×630, icon decoded with size limits (reject huge images),
  no unbounded memory, on-demand with a small in-memory or temp-file cache keyed by `app_id`+icon hash+name;
  concurrent requests deduplicated; failure returns a deterministic monogram image (still 200) rather than an
  error for a valid app or 404 for an unknown app.
- **Metadata join rule (S145):** never let metadata override catalog `url`, `sha256`, `size`, `version`; the
  detail page must show the catalog values for those and metadata only for presentation fields.
- **Screenshots are untrusted URLs:** no screenshot-host allowlist helper exists in `marketplaced` today —
  `internal/config/config.go` `validateURL` only checks http(s)+host. This sprint must add a dedicated
  allowlist of permitted screenshot hosts and validate each metadata screenshot URL against it before
  rendering via `<img>` with `loading="lazy"` and `referrerpolicy="no-referrer"`; no HTML injection, no `on*`
  attributes.
- **View Transitions need stable element identities:** setting `view-transition-name` on every card causes
  duplicate-name failures; assign it only to the origin/destination pair (e.g. the clicked card's icon+title)
  around the navigation, or use a single named icon element keyed by app id; always guard
  `document.startViewTransition` existence and disable under `prefers-reduced-motion: reduce`.
- **Indexing decision is locked here** (see decision 3): remove `noindex` from the injected app pages, add
  `robots.txt`/`sitemap.xml`, and keep auth/admin routes out of the sitemap.
- **Existing portal tests assert unchanged API and asset exposure** (`TestPortalDoesNotChangeAPIOrExposeAssets`):
  new portal routes (`/robots.txt`, `/sitemap.xml`, `/app/<id>/og.png`) must live under the portal's route set
  without changing `/api/...` responses or exposing arbitrary files.
- **The store host is configurable in dev/LAN** (`store.playos.dev` in production, `auth.lvh.me`/`playos.lan`
  in local stacks — see CSP): derive absolute URLs for canonical/OG/sitemap from the configured public base
  (`PLAYOS_MARKETPLACE_*`/request host — check existing config for a public URL setting; fall back to the
  request's scheme+host) rather than hard-coding `store.playos.dev`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 146 — Rich App Detail, Shareable Pages and Store Transitions.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-146.md — the complete, agent-ready
spec. Also read playos-marketplace/internal/httpapi/server.go (portal routes), web/app.html,
web/assets/portal.js, api/marketplace-v1.yaml (S145 endpoints), and playos-foundation/docs/
web-experience-propositions.md (§4.2 B2/B3/B5/B8).

WORK ISOLATED: implement in playos-marketplace (web/ + internal/httpapi/ + tests). Task S146-T9
(close-out) is coordinator-owned.

DELIVERABLE: /app/<app_id> is server-rendered with escaped title/description/canonical/OG/Twitter/JSON-LD
and a generated /app/<app_id>/og.png; robots.txt + sitemap.xml expose public app pages; the detail page
renders S145 metadata (publisher, categories, screenshots gallery + lightbox, long description, release
notes, version history, homepage/license) joined to the signed catalog (catalog wins on version/size/
sha256/url), with an install-guidance primary CTA and a sideload disclosure carrying SHA-256 copy + verify
command; catalog gets category chips and a Recently updated sort; grid↔detail uses View Transitions with a
reduced-motion fallback; portal tests and Go tests extended; node --check and existing checks pass.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-marketplace status -sb && git -C playos-marketplace
log --oneline -3, then read the portal handlers and tests. Commit per task. Run go test ./...,
node --check web/assets/portal.js, node web/tests/portal_logic_test.js,
bash web/tools/check-web-tokens.sh, then cd web-test && npm ci && npx playwright install --with-deps chromium
&& npx playwright test, and verify a local preview with a fixture catalog + metadata.
```

---

## Decisions locked

1. **Server-injected head, same embedded body.** `marketplaced` serves `/app/<app_id>` by reading the embedded
   `app.html` and injecting escaped metadata into the head (title, description, canonical, `og:*`,
   `twitter:*`, JSON-LD, and a link to `/app/<app_id>/og.png` as the image) while keeping the body and
   scripts intact. No preload global is added — the client keeps booting as it does today (S142 hands the
   catalog state over). Default `app.html` stays valid if no injection happens (e.g. tests, static preview).
2. **Canonical URL is `/app/<app_id>`.** S142 makes `appHref()` emit `/app/<id>` and keeps a client-side
   fallback redirect on `/app.html?id=`; this sprint owns the **server-side** 302 from
   `/app.html?id=<id>` to `/app/<id>` (replacing the client redirect for valid ids; unknown ids keep the 404
   page) and the injected head on `/app/<id>`, so only one URL advertises metadata. Absolute URLs use
   `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL` (`s.cfg.PublicBaseURL`, already configured) when present, else the
   request scheme+host.
3. **Indexing decision: public app pages are indexable.** Remove `<meta name="robots" content="noindex">` from
   the served app page; add `GET /robots.txt` (allow `/app/`, disallow nothing sensitive, sitemap link) and
   `GET /sitemap.xml` (all published prod catalog app URLs, lastmod from metadata updated_at when available)
   on the store host.
4. **Per-app OG image** at `GET /app/<app_id>/og.png`: 1200×630 PNG composed server-side from the app icon
   **already stored by the upload path** (`Package.IconPath`, served at
   `/packages/<app_id>/<version>/icon.png`; use the latest published version's icon) with bounded decoding, the
   app name, version/type and PlayOS branding; deterministic per inputs, cached (`ETag`,
   `Cache-Control: public, max-age=3600`), 404 for unknown app IDs, monogram fallback on missing/unreadable
   icon or decode error. No external fetches during generation; update CSP `img-src` only if needed.
5. **Rich detail content is the S145 metadata joined by `app_id`/version:** publisher, categories, long
   description, homepage/license links, screenshots gallery (allowlist-validated), release notes for the
   current version, and a version-history list from `GET /apps/{app_id}` (with `published_at`, `channels`,
   sizes). Missing metadata sections are simply omitted. Placeholder blocks are not shown for absent data.
6. **Install guidance replaces the download CTA as primary:** "Install on your PlayOS device — open
   PlayOS Store and search for `<name>`" is the main action; "Download .gpk (sideload / developer)" is a
   disclosure that reveals the download button, SHA-256 with a copy button, and the `playos pkg verify <file>`
   command.
7. **Catalog list gains category chips and a "Recently updated" sort** driven by `meta.json`
   (`categories`, `updated_at`) plus the existing name/size sorts; chips combine with type and search and stay
   in URL state (S142). Without metadata, chips are hidden and the sort is disabled.
8. **Related rows and breadcrumb:** "More from this publisher" (same `publisher`, excluding the current app)
   and "Other apps" (up to 6, deterministic) computed client-side from the loaded catalog+meta; breadcrumb
   Store → Type → App; back link preserves query/scroll (S142).
9. **View Transitions (progressive enhancement):** `document.startViewTransition` wraps filter/sort
   re-renders and catalog→detail navigation where supported; a single shared element (icon/title) is animated;
   unsupported browsers and `prefers-reduced-motion: reduce` use the existing instant/fade behavior; no
   animation while typing in search.
10. **No store-hosted screenshot upload, no signed catalog change, no new dependencies.** All metadata comes
    from S145 endpoints; the portal stays dependency-free (no frameworks/build step); `marketplaced` stays
    stdlib + `lib/pq`.

---

## Design

### Head injection contract

```html
<title>{{name}} — PlayOS Store</title>
<meta name="description" content="{{description/long_description, truncated}}">
<link rel="canonical" href="https://store.playos.dev/app/{{app_id}}">
<meta property="og:type" content="website">
<meta property="og:title" content="{{name}} — PlayOS Store">
<meta property="og:description" content="…">
<meta property="og:image" content="https://store.playos.dev/app/{{app_id}}/og.png">
<meta property="og:url" content="https://store.playos.dev/app/{{app_id}}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="…">
<meta name="twitter:description" content="…">
<meta name="twitter:image" content="https://store.playos.dev/app/{{app_id}}/og.png">
<script type="application/ld+json">{ "@context": "https://schema.org", "@type": "SoftwareApplication",
  "name": "…", "applicationCategory": "Game", "softwareVersion": "…", "fileSize": "…", "operatingSystem": "PlayOS",
  "downloadUrl": "<signed catalog url>", "image": "…/og.png" }</script>
```

All values escaped for their context (HTML text/attribute and JSON-LD script context).

### Routes added by this sprint

| Route | Behavior |
|---|---|
| `GET /app/<app_id>` | injected head + existing app body; 404 `notfound.html` for unknown/invalid ids |
| `GET /app.html?id=<id>` | redirect to `/app/<id>` (or injected head if a redirect is not possible in the current routing) |
| `GET /app/<app_id>/og.png` | 1200×630 PNG, ETag/cache, 404 unknown app |
| `GET /robots.txt` | allow `/app/`, `Sitemap: <base>/sitemap.xml` |
| `GET /sitemap.xml` | `<urlset>` of `/app/<app_id>` URLs, lastmod from metadata |

### Detail page sections

1. Header: icon, name, publisher link/anchor, category chips, badges (version, size, type, official store,
   min API).
2. Install guidance panel (primary) + sideload disclosure (download `.gpk`, SHA-256 + copy, verify command).
3. Long description (fallback to short description if absent).
4. Screenshots gallery (1–8 images; click opens lightbox with keyboard/arrows/close, focus trap, captions
   from alt text if present).
5. Release notes for the current version (plain text preserved, line breaks only — no markdown renderer).
6. Version history (version, published date, channels, size; current version highlighted).
7. Info grid (App ID, version, size, type, min API, architecture, homepage, license, source, package SHA-256).
8. Related rows + breadcrumb/back.

### Transition behavior

- `catalog → detail`: `startViewTransition(() => location.assign('/app/<id>'))` when available; detail on load
  runs its normal render (no cross-document view transitions expected unless supported — a same-document
  enhancement is optional if `@view-transition { navigation: auto }` is usable with CSP `style-src 'self'`;
  otherwise the grid→detail transition is a simple crossfade).
- `filter/sort`: wrap the grid re-render in `startViewTransition`.
- Reduced motion: skip transitions (`matchMedia('(prefers-reduced-motion: reduce)').matches`).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | `internal/httpapi` SSR head injection + canonical redirect + `og.png` + `robots.txt`/`sitemap.xml`; `web/assets/portal.js` rich detail, screenshots lightbox, install guidance, category chips, updated sort, related rows, transitions; `web/assets/portal.css` new components; `web/app.html` marker/template updates; `web-test/` Playwright/axe/visual baseline updates + `serve.py` fixture server + `lighthouserc.json`/`lighthouserc.desktop.json` (`@lhci/cli` 0.18.0 in `web-test/package.json`/lock); `.github/workflows/marketplace-verify.yml` Lighthouse runs; `portal_test.go` + new tests; `api/marketplace-v1.yaml` if any API doc note; `web/README.md` |
| `playos-spec` | `store-client.md`/`marketplace.md` notes for crawlable app pages and metadata join rule; Sprint 146 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S146-T1 | Server-side head injection for `/app/<id>` (escaped title/meta/canonical/OG/Twitter/JSON-LD) + canonical redirect + tests | `playos-marketplace` | not started |
| S146-T2 | `robots.txt` + `sitemap.xml` routes from published catalog/meta + tests | `playos-marketplace` | not started |
| S146-T3 | Per-app OG image endpoint `GET /app/<id>/og.png` (bounded generation, cache, fallback) + tests | `playos-marketplace` | not started |
| S146-T4 | Rich detail page: metadata join, publisher/categories, screenshots gallery+lightbox, long description, release notes, version history, install guidance CTA + sideload disclosure | `playos-marketplace` | not started |
| S146-T5 | Category chips + Recently updated sort + related rows/breadcrumb (URL-state compatible) | `playos-marketplace` | not started |
| S146-T6 | View Transitions for grid/detail/filters with reduced-motion fallback | `playos-marketplace` | not started |
| S146-T7 | Tests + preview verification (portal/httpapi tests, node --check, Playwright/axe updates from S144, visual check) | `playos-marketplace` | not started |
| S146-T8 | Store portal Lighthouse CI budgets: `web-test/serve.py` fixture server, `lighthouserc.json` + `lighthouserc.desktop.json`, `marketplace-verify.yml` LHCI step, measured values recorded | `playos-marketplace` | not started |
| S146-T9 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `GET /app/<app_id>` returns HTML with escaped `<title>`, description, canonical, `og:*`, `twitter:*` and
   JSON-LD built from catalog+metadata; a malicious publisher name/description with `</script>`/`<img onerror>`
   cannot break the head or JSON-LD (test).
2. `/app.html?id=<id>` returns a 302 to `/app/<id>` for valid/present ids (server-side, replacing S142's
   client-side fallback) and the 404 page for unknown/invalid ids; the client page still boots and renders
   when JS runs.
3. `GET /app/<app_id>/og.png` returns a valid 1200×630 PNG (or monogram fallback) with ETag/cache headers;
   unknown apps return 404; generation does not fetch external hosts.
4. `GET /robots.txt` and `GET /sitemap.xml` are valid and list published catalog app URLs with the public base
   host; `noindex` is gone from served app pages per decision 3.
5. The detail page shows publisher, category chips, screenshots gallery (lightbox accessible, focus trap),
   long description, release notes, version history and the install-guidance primary CTA with a sideload
   disclosure (download + SHA-256 copy + verify command); catalog values win for version/size/sha256/url
   (test with conflicting metadata fixture).
6. Catalog list shows category chips and a "Recently updated" sort when metadata is available; URL state
   (S142) retains them across reload/back; without metadata the chips hide and sort is disabled.
7. Catalog ↔ detail/filter uses View Transitions where supported and is instant/faded elsewhere; reduced
   motion disables it; no animation during typing.
8. `go test ./...` passes with new tests for all server routes; `node --check` on portal JS plus
   `node web/tests/portal_logic_test.js` and `bash web/tools/check-web-tokens.sh`; existing portal/API tests
   unchanged in behavior; S144 web checks (links/axe/Lighthouse/Playwright) remain green.
9. Store portal Lighthouse budgets pass in CI: `web-test/lighthouserc.json` (mobile `/`) and
   `web-test/lighthouserc.desktop.json` (desktop `/`) run against `web-test/serve.py` with the S144-aligned
   budgets; measured values (category scores, LCP/CLS/TBT, script/stylesheet/image bytes) are recorded in the
   Result.
10. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Go tests (host):** `internal/httpapi` tests for head injection/escaping, JSON-LD, canonical redirect, 404,
  og.png content-type/dimensions/cache/fallback, robots/sitemap content, unchanged API routes.
- **Browser:** Playwright (S144 tooling, `web-test/`: 13 portal smoke, 4 axe, 8 visual baselines across
  desktop/mobile) assertions on the served page: document.title/meta/JSON-LD present, rich detail sections
  render from fixture metadata, conflict fixture proves catalog precedence, lightbox keyboard/focus, View
  Transition presence guarded, reduced-motion emulation. Run: `cd web-test && npm ci &&
  npx playwright install --with-deps chromium && npx playwright test` (config serves `../web` on
  127.0.0.1:8142). Node logic test: `node web/tests/portal_logic_test.js`; token check:
  `bash web/tools/check-web-tokens.sh`.
- **Visual:** update committed baselines (catalog with chips, detail rich, og.png sample).
- **Lighthouse (store portal):** `python3 web-test/serve.py 8142 &` then `npx lhci autorun
  --config=lighthouserc.json` (mobile) and `--config=lighthouserc.desktop.json` (desktop) with
  `CHROME_PATH` from Playwright; external hosts blocked; budgets per S144; values recorded in the Result.
- **Accessibility:** axe on detail/catalog remains clean (serious/critical 0); lightbox focus trap tested.
- **On device (ROG Ally):** none — the device Store (shell) is unchanged and consumes the unchanged signed
  catalog. No hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Structured-data/HTML injection from publisher strings | context-aware escaping (`html/template`/`json.Marshal` + `</` escaping); tests with hostile strings |
| Serverside injection breaks portal JS bootstrap | keep body/scripts intact with stable markers; unit tests assert script tags and `data-page` survive |
| OG PNG generation is a DoS vector | fixed size bounds, icon decode limits, cache + dedupe, timeouts, monogram fallback |
| Screenshots external hosts are blocked by CSP or leak referrers | explicit `img-src` allowlist; `referrerpolicy="no-referrer"`; lazy loading; validation |
| View Transitions duplicate names / unsupported browsers | single shared element, feature detection, reduced-motion guard, fallback path tested |
| Crawlability exposes stale/draft pages | sitemap built only from published prod catalog; `noindex` removal limited to `/app/<id>`; unchanged admin/API routes |

---

## Result

Not yet — filled at close-out.
