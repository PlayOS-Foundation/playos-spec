# Sprint 142 — Store Portal Fluidity and Player Storefront Polish

**Goal:** Make the player storefront at `store.playos.dev` feel instant and predictable: shareable catalog
state in the URL, clean canonical app URLs with working back/forward and scroll restoration, an ETag-backed
cached catalog that paints offline/last-known content, store identity and key trust surfaced from the store
API, a session-aware account menu (with a Publisher link for publishers/admins), and an accessibility and CSP
cleanup.

**Primary outcome:** Browsing the Store survives reload and back/forward with the same search/filter/sort and
scroll, catalog and detail paint without a network round-trip when cached (revalidated with ETag/304), every
app has the canonical `/app/<app_id>` URL, the header shows an account menu with a Publisher link when the
session carries the role, the store identity/key fingerprint/last catalog update appear on the page, and the
portal tests + `node --check` + accessibility checks pass.

**Status:** ✅ Done (2027-01-01) — implemented in `playos-marketplace` + `playos-cloud`; Go/Node tests and a real headless-Chromium smoke pass (see Result).

**Sequencing:** Phase 1 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
items B1, B2[partial: sort + paging], B4, B6, B7, B9, B10[portal CSS cleanup], B11). Depends on S133 (portal
exists) and S126 (metrics/deltas/channels). Independent of S141/S143/S144 except shared files in
`playos-marketplace/web` and `playos-foundation/site` are untouched here; touches `playos-marketplace`
(`web/`, `internal/httpapi/` tests, `web/embed.go` if needed), `playos-cloud` (session `roles`), `playos-spec`
(docs/Result), `playos-memorymap`. No OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-cloud playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (`playos-foundation/docs/web-experience-propositions.md` §1.2–1.3, §2 G5–G7,
§4.2), `playos-marketplace/web/{index,app,notfound}.html`, `web/assets/{portal.js,portal.css,config.js}`,
`web/embed.go`, `internal/httpapi/portal_test.go`, `internal/httpapi/server.go` portal routes (search
`handlePortal`, `portalAppIDValid`), `playos-cloud/internal/web/server.go` (`handleSession`, CORS handling),
`playos-cloud/internal/web/server_test.go`, and [Sprint 133](Sprint-133.md), [Sprint 126](Sprint-126.md).

### State of the world (condensed — still authoritative)

- The portal is static, dependency-free, embedded by `web/embed.go` (`//go:embed index.html app.html
  notfound.html assets`) and served by `marketplaced`:
  - `GET /` → signed-out front page (`#store-front`) + catalog (`#catalog`), selected client-side by session;
  - `GET /app/<app_id>` and `GET /app.html?id=<app_id>` → detail page for a valid+present app, else
    `notfound.html`;
  - `GET /assets/*` → embedded assets; all `/api/...` routes unchanged; unknown paths stay JSON 404.
- `portal.js` (561 lines) loads `/api/v1/marketplace/catalog.json` with `cache: "no-store"`, collapses the
  latest version per `app_id` using a JS port of `ps_version_cmp`, sorts by display name, renders cards;
  search + `type` `<select>` filter live in memory only; `appHref()` returns `/app.html?id=<id>`;
  the detail page re-fetches the whole catalog and renders icon/title/badges/description/`.gpk` download/info
  grid; `#catalog-list` has `aria-live="polite"`; the header renders username/initial/Log out or Sign in/Sign up.
- CSP is a `<meta http-equiv="Content-Security-Policy">` in both `index.html` and `app.html` with `connect-src
  'self' https://auth.playos.dev https://auth.lvh.me:18443 https://playos.lan:8443 http://localhost:*
  http://127.0.0.1:*` (dev origins ship in production HTML). `app.html` sets `<meta name="robots" content="noindex">`.
- The catalog API supports `ETag`/`If-None-Match` and `304` (`handleCatalog` in
  `internal/httpapi/server.go` already sets `ETag` and answers `304`; the packages list does the same);
  `GET /api/v1/marketplace/store` returns `{ok, store_id, name, public_key, public_key_fingerprint,
  catalog_url, api_base, status}` — the portal never calls it. `GET /api/v1/marketplace/apps/{app_id}`
  returns `{ok, app_id, versions[]}` (each version already carries `version, type, size, sha256, url,
  min_api, published_at` and optional `name, description, icon_url, release_notes, categories,
  publisher_name`) — unused by the portal today.
- The BFF `/auth/session` returns `{enabled, authenticated, sub, email, username}` (no roles). The BFF serves
  CORS for the store origin (`PLAYOS_WEB_CORS_ORIGINS`); `/publisher/api/me` (same origin at `auth.playos.dev`)
  returns role/application info. Session cookie is same-site at `auth.playos.dev`; the store fetches with
  `credentials: "include"`.
- Portal tests today: `internal/httpapi/portal_test.go` — `TestPortalServesCatalogShellAndAssets`,
  `TestPortalAppDetailAndNotFound`, `TestPortalDoesNotChangeAPIOrExposeAssets`. `node --check
  web/assets/portal.js` is the only JS check; no Playwright/axe in CI yet (S144 adds CI gates).
- `marketplaced` is embedded in the Go module (`go test ./...`); worker tests are separate (`worker/`).

### Gotchas that will cost hours

- **The portal must keep working without JS-based sign-in.** `/auth/session` may be unreachable (offline, CSP,
  local preview); a failed session fetch must fall back to signed-out UI, never block the catalog or error.
- **CORS and cookies:** `fetch(authOrigin + "/auth/session", {credentials: "include"})` only works with the
  BFF's exact-origin CORS allowlist (the BFF applies credentialed CORS to `/auth/session` and `/auth/logout`
  via `applyCORS`); keep the same request shape when adding `roles`.
- **`/app/<id>` validation happens server-side** (`portalAppIDValid` + `catalogHasApp`); the client must use
  the same `APP_ID_RE` (`^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`) and render with `textContent`.
- **Catalog URLs are untrusted publisher input** (S117/S126): validate hosts (`store.playos.dev` or same
  origin) and schemes; keep the existing `safeStoreUrl` allowlist; never interpolate into HTML.
- **`?catalog=` preview override** is documented in `web/README.md`; preserve it through the new URL-state
  logic (preview origin differs from store origin).
- **ETag handling with the signed catalog:** vendors' proxies may serve `no-cache`; store `etag` with the
  cached body; send `If-None-Match` only when you have a matching cached body; on `304` reuse the cached copy.
- **`localStorage` is per-origin** and can be unavailable (private mode); guard every access in try/catch and
  degrade to in-memory.
- **Existing portal tests assert unchanged API behavior** (`TestPortalDoesNotChangeAPIOrExposeAssets`); adding
  routes/HTML must not change `/api/...` responses.
- **No `app.html` server-side redirect** yet: implement the canonical redirect by keeping `/app.html?id=` as a
  client bootstrap (or a server 302) without breaking the existing `/app/<id>` test.
- **Session roles are user-visible data:** return only the caller's own roles; never expose admin lists.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 142 — Store Portal Fluidity and Player Storefront Polish.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-142.md — the complete, agent-ready
spec. Also read playos-foundation/docs/web-experience-propositions.md (§4.2), playos-marketplace/web/*,
playos-marketplace/internal/httpapi/portal_test.go, and playos-cloud/internal/web/server.go.

WORK ISOLATED: implement in playos-marketplace (web/ + internal/httpapi tests) and playos-cloud
(internal/web session roles + tests). Task S142-T8 (close-out) is coordinator-owned.

DELIVERABLE: store.playos.dev keeps search/filter/sort and scroll across reload/back/forward via URL state;
app pages use canonical /app/<app_id>; the catalog paints instantly from an ETag-validated localStorage cache
with an honest offline banner; the header shows an account menu with a Publisher link when the session has
publisher/admin roles (roles added to /auth/session); the page shows store identity, key fingerprint and
catalog generated_at from /api/v1/marketplace/store plus a "how downloads are verified" disclosure; no-match
and malformed-catalog states are clear; skip link, focus handling, contrast, touch targets and the production
CSP are fixed. Existing portal tests extended; node --check and go test ./... green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-marketplace status -sb && git -C playos-cloud status
-sb, then read the portal files and tests. Commit per task with `marketplace: ...` / `bff: ...`. Run
`go test ./...` in playos-marketplace (and `go test ./internal/web/...` in playos-cloud) plus
`node --check web/assets/portal.js` before finishing.
```

---

## Decisions locked

1. **Canonical app URL is `/app/<app_id>`.** `appHref()` emits it; `/app.html?id=<id>` remains supported and
   redirects client-side (`location.replace`) to `/app/<id>` (preserving the `?catalog=` preview override).
2. **URL state is query state.** `q`, `type`, `sort` live in the query string; typing uses `replaceState`,
   filter/sort changes use `pushState`; `popstate` restores controls and scroll (`history.state.scrollY`).
   `sort` values: `name` (default), `size`. A `updated` sort lands with S146 once metadata exists.
3. **Paging is "Load more".** Page size 24; append rather than re-render everything; reset on filter/sort change.
4. **Data layer is stale-while-revalidate.** Cache keyed by catalog URL in `localStorage`
   (`{etag, bodyHash, items, savedAt}`), paint immediately, revalidate with `If-None-Match`; only re-render on
   change. Detail pages consume the already-loaded catalog (`sessionStorage` handoff or `history.state`),
   falling back to a fetch on deep links. On fetch failure with cache: show the cached catalog plus an
   "offline — showing the last known catalog" banner. No service worker in this sprint.
5. **Session roles are added to `GET /auth/session`** as an additive `roles` string array (the caller's own
   realm roles, e.g. `["player"]`, `["player","publisher"]`, `["admin"]`); other fields unchanged, `roles`
   omitted/empty when signed out. The BFF session already stores `sess.Roles` populated from the ID-token
   claims by `rolesFromClaims` (`playos-cloud/internal/web/oidc.go`), so `handleSession` only adds the field.
   Both the Store and the BFF publisher page consume it; no role data for other users is exposed.
6. **Account menu:** signed-in state opens a small menu with **Publisher console**
   (`https://auth.playos.dev/publisher`, only when `roles` contains `publisher` or `admin`) and **Log out**;
   signed-out keeps Sign in / Sign up. There is no account/profile page today (the BFF `/` serves the
   Foundation site), so the menu does not link an "Account" item — an account page is the open question §8 Q5
   in the proposal doc, owned by a later decision.
7. **Store identity comes from `GET /api/v1/marketplace/store`**: display `name` (nav/footer), the
   `public_key_fingerprint`, and the catalog `generated_at` from the loaded catalog; a "How downloads are
   verified" disclosure explains the store-key-signed catalog and `.gpk` verification with a link to the
   package-format spec. Failure to load yields a neutral fallback ("PlayOS Store").
8. **Production CSP removes dev origins.** Keep the `<meta http-equiv="Content-Security-Policy">` in the
   portal HTML, but **inject the `connect-src` allowlist server-side** in `servePortalPage` from config: the
   production default is `'self'` + the configured auth origin (`https://auth.playos.dev`); a dev-only config
   value (e.g. `PLAYOS_MARKETPLACE_PORTAL_EXTRA_CONNECT_SRC`, empty in production) adds LAN/localhost auth
   origins for local stacks. The dev origins currently hard-coded (`auth.lvh.me:18443`, `playos.lan:8443`,
   `localhost:*`, `127.0.0.1:*`) must not appear in production responses; `img-src` stays
   `'self' data: <public store host>`.
9. **No-match/empty/offline/error states are distinct** and always offer a clear-filter or retry action where
   applicable; the `aria-live` announcement is the result count only, not the grid.
10. **Accessibility baseline:** skip link (`#main`), `<main id="main">`, focus moved to the detail heading on
    navigation, 44 px touch targets on nav/controls, `color-scheme: dark` metadata, contrast of small muted
    text raised to AA where it fails.

---

## Design

### Catalog page flow

```
URL (/ ?q=&type=&sort=)
  ├─ controls reflect query (input/select values)
  ├─ cache hit → render immediately (skeleton only on cold load)
  │     └─ revalidate: GET catalog (If-None-Match) → 304 reuse | 200 re-render if changed
  └─ cache miss → skeletons → render → store cache {etag, items, savedAt}
filter/sort → pushState/URL + render (client-side, instant)
card click → /app/<id> (detail uses handoff or fetches; back restores query + scroll)
```

### Detail page flow

- Validate id (client `APP_ID_RE`); fetch catalog only if not handed off; if the id is missing → 404 state
  (existing `showNotFound`), if the catalog fetch fails → error state with retry and a cached fallback.
- Render store identity badges: publisher/official store name (from `/store` when fetched), version, size,
  minimum API, type, SHA-256; keep the download action unchanged in this sprint (S146 replaces the CTA).
- Breadcrumb + "Back to the store" link preserving the previous query/scroll when available.

### Session payload (additive)

```json
{ "enabled": true, "authenticated": true, "sub": "…", "email": "…", "username": "…",
  "roles": ["player", "publisher"] }
```

`roles` is omitted or empty when signed out. Update `playos-cloud/internal/web/server.go` `handleSession` and
`server_test.go` (authenticated/unauthenticated cases), plus `playos-spec` docs if session fields are documented.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | `web/assets/portal.js` (URL state, cache/ETag, detail handoff, account menu, store identity, states), `web/{index,app,notfound}.html` (skip link, CSP, accessibility), `web/assets/portal.css` (a11y/touch/states), `internal/httpapi/server.go` + `portal_test.go` (canonical URL, CSP/HTML assertions, unchanged API), `web/README.md` |
| `playos-cloud` | `internal/web/server.go` (`roles` in `/auth/session`) + `server_test.go`; CORS tests if affected |
| `playos-spec` | Session field docs if present; Sprint 142 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` row update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S142-T1 | Canonical `/app/<app_id>` links + `/app.html?id=` redirect + portal tests (B1) | `playos-marketplace` | done |
| S142-T2 | URL query state (q/type/sort), history push/replace, scroll restore (B1) | `playos-marketplace` | done |
| S142-T3 | Sort control (name/size), Load-more paging, result-count-only live region (B2, B9) | `playos-marketplace` | done |
| S142-T4 | Catalog data layer: localStorage + ETag revalidation, detail state handoff, offline banner (B7) | `playos-marketplace` | done |
| S142-T5 | Store identity + key fingerprint + catalog generated_at + verification disclosure via `/store` (B6) | `playos-marketplace` | done |
| S142-T6 | `roles` in `/auth/session` + account menu with Publisher link (B4) | `playos-cloud`, `playos-marketplace` | done |
| S142-T7 | Accessibility/touch/CSP cleanup + edge states (no-match clear, malformed notice) (B9, B10, B11) | `playos-marketplace` | done |
| S142-T8 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `go test ./...` passes in `playos-marketplace`; `internal/httpapi/portal_test.go` gains tests for canonical
   `/app/<id>`, the `app.html?id=` redirect behavior (or documented fallback), no dev origins in the served
   CSP, and unchanged `/api/...` responses; `node --check web/assets/portal.js` passes.
2. `go test ./internal/web/...` passes in `playos-cloud` with `roles` in `/auth/session` for authenticated and
   signed-out cases; roles are the caller's own only.
3. Reload or back/forward on a filtered catalog restores the same search/type/sort and scroll position
   (Playwright or a documented manual script with evidence).
4. With a cached catalog and an offline/failed fetch, the portal renders the cached catalog with an offline
   banner instead of an error page; on a `304` it does not re-render the grid.
5. The detail page renders without a second catalog request when navigated from the grid, and still loads on
   a direct `/app/<id>` deep link; unknown/invalid ids still show the 404 state.
6. Header shows the account menu with Publisher only for `publisher`/`admin` roles; store name, key
   fingerprint and catalog generated_at render from `/api/v1/marketplace/store` (with neutral fallback on error).
7. Accessibility: skip link, landmarks, focus moved to detail heading, result-count-only live region, 44 px
   touch targets, `color-scheme: dark`, AA contrast for muted text on both pages.
8. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Host Go tests:** `go test ./...` (marketplace, including portal tests), `go test ./internal/web/...`
  (cloud BFF). Add table tests for the catalog URL/cache logic if extracted into pure helpers.
- **Static JS check:** `node --check web/assets/portal.js`.
- **Browser verification:** local `marketplaced` dev mode with a fixture catalog (or `python3 -m http.server`
  with `?catalog=catalog.json` per `web/README.md`) exercised with a scripted browser pass (Playwright smoke is
  added in S144; in this sprint record a manual/scripted session with screenshots): filter/sort/back/forward,
  offline banner, account menu, store identity.
- **On device (ROG Ally):** none — the storefront web portal is browser-side; the device Shell Store is
  untouched. Hardware acceptance is not claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Cache serves stale catalog | ETag revalidation on every load; `generated_at` shown; cache cleared on catalog URL change; bounded size |
| URL-state/history bugs lose the user's place | keep q/type/sort in the URL; restore from `popstate`; tests for push/replace/back |
| Session roles change is assumed by other consumers | additive field only; server tests; document in `playos-spec` if session fields are documented |
| CSP cleanup breaks local preview | preserve `?catalog=` preview path and a localhost-only allow path; verify both production HTML and local preview |
| Hidden API coupling in detail fetch | handoff via storage with fetch fallback; assert detail renders on deep link in tests |

---

## Result

**Closed:** 2027-01-01 on the `playos-marketplace` + `playos-cloud` working trees (uncommitted at close-out; no OS/image/ABI change).

- **Canonical app URLs:** catalog cards link to `/app/<app_id>` (`appHref`); `/app.html?id=<id>`
  forwards client-side (`location.replace`) to `/app/<id>` outside preview mode. In `?catalog=`
  preview mode cards keep `app.html?id=…&catalog=…` so the standalone preview still works.
  Server routes/404 behaviour unchanged.
- **URL state + history:** `?q=`, `?type=`, `?sort=name|size` (default `name`; unknown sort falls back
  to `name`) live in the query string; typing uses `replaceState`, filter/sort use `pushState`;
  `popstate` restores controls, results and scroll. Scroll is saved to `history.state.scrollY`
  (card click, `pagehide`, filter changes), restored after the first render with instant scrolling
  (`scrollTo({behavior:"instant"})`), and the unrelated `catalog` param is preserved.
- **Catalog data layer:** `localStorage` cache under `playos.catalog.v1:<url>`
  (`{etag, bodyHash, generatedAt, items, savedAt}`); cached catalog paints immediately and
  revalidates with `If-None-Match`; a `304` or unchanged body hash skips the re-render; refresh
  failure with cache keeps the catalog and shows the offline banner; cold failure shows the
  retry state. Card→detail hand-off via `sessionStorage` (no second catalog request); deep links
  paint from cache and revalidate, or fetch when cold.
- **Store identity + trust:** `GET /api/v1/marketplace/store` populates the footer store name, the
  "How downloads are verified" disclosure (name, key fingerprint, catalog `generated_at`, link to
  the package-format spec), the detail badge (`<name> · official` for `store_id=official`) and the
  Source cell; failures fall back to "PlayOS Store"; info is cached per tab for 5 minutes.
- **Session roles + account menu:** `GET /auth/session` adds caller-only `roles` (omitted when
  signed out; BFF already had `sess.Roles` from the ID token). The signed-in header opens an
  accessible menu (`aria-haspopup/expanded`, `role="menu"`, Escape/outside-click/focus handling)
  with **Publisher console** only for `publisher`/`admin` and **Log out**; no Account item.
- **CSP:** static portal HTML now ships the production policy only (`connect-src 'self'
  https://auth.playos.dev`); `servePortalPage` injects validated extra origins from
  `PLAYOS_MARKETPLACE_PORTAL_EXTRA_CONNECT_SRC` (`config.Config.PortalExtraConnectSrc`; comma-
  separated, regex-validated `'self'`/http(s) origins; empty default; compose, `.env.example` and
  `test-public-local.sh` wired). Dev origins (`auth.lvh.me`, `playos.lan`, `localhost`,
  `127.0.0.1`) no longer appear in served production HTML; the 404 page is untouched.
- **States + accessibility:** sort select, "Load more" paging (24/page with remaining count),
  clear-filters action on no-match, malformed-entry notice, result count as the only `aria-live`
  region; skip link + `main#main`, `color-scheme: dark`, focus-visible on selects, 44 px touch
  targets on coarse pointers/small screens, focusable account menu. Measured contrast:
  `--muted` 7.7–9.6 : 1, `--faint` 4.8–6.1 : 1 on the page/card/surface colours (WCAG AA pass; no
  token changes needed).
- **Tests/evidence:**
  - `go test ./...` + `go vet ./...` in `playos-marketplace`; `go test ./internal/web/...` +
    `go vet` in `playos-cloud` (roles tests: authenticated roles returned verbatim, signed-out
    carries no roles).
  - `internal/config` tests for extra connect-src parsing/validation negatives;
    `internal/httpapi/portal_test.go` bumped to `?v=4` and extended with
    `TestPortalCSPAndShellMarkers` (production CSP, no dev origins, landmarks/controls/verify
    markers, live-region rule, portal.js ETag/cache/store-info/redirect markers) and
    `TestPortalCSPInjectsConfiguredDevOrigins` (injection only when configured; 404 excluded).
  - `node --check web/assets/portal.js`; new `node web/tests/portal_logic_test.js` (10 groups:
    version compare, item/URL validation, latest collapse + skip count, sorting/filtering, URL
    state/buildURL, cache parsing, role check, helpers).
  - `identity/scripts/test-public-config.sh` passes; compose/env/local-stack updated.
  - **Real headless-Chromium smoke** (Playwright 1.66.1, static `web/` server + routed
    catalog/store/session fixtures): **22 checks** — first page 24/30 + Load more, malformed
    notice, store name/fingerprint/catalog timestamp, result-count-only live region, search/
    filter/size-sort URL writes with preview `catalog` preserved, reload restore, back/forward
    popstate restore, card→detail handoff with no extra catalog request, back with scroll
    restore + `If-None-Match` revalidation (`304` handled), offline cached catalog + banner and
    online clear, no-match + Clear filters, account menu with Publisher only for
    `publisher`/`admin` and Escape close, signed-out front + guest browse, preview deep link,
    `/app.html?id=` → `/app/<app_id>` canonical redirect + deep-link fetch, no page/console
    errors.
- **Parked:** none for this sprint; Playwright/axe/Lighthouse CI wiring and the broader
  accessibility/visual gates remain in [S144](S144.md). No device/OS/image change.
- **Follow-ups:** S146 builds on the canonical URL/head injection for server-rendered meta and OG
  images; S149 adds store theming on top of the store-identity plumbing.
