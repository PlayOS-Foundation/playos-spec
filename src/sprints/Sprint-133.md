# Sprint 133 — PlayOS Store Web Portal (Player Storefront)

**Goal:** Give players a web storefront at `https://store.playos.dev` where they can browse
the live, store-key-signed PlayOS Store catalog without a device, open an app page and
download its `.gpk`, and sign in / sign up with their existing PlayOSUniverse account
(the `auth.playos.dev` BFF) — hosted on the existing VPS behind the existing Caddy so the
portal and the Store API share one origin.

**Primary outcome:** `https://store.playos.dev/` serves a static, dependency-free player
portal that renders the signed catalog from `/api/v1/marketplace/catalog.json` (icons,
latest version, details, `.gpk` download), and a player can Sign in / Sign up via
`auth.playos.dev` and return to the portal signed in, verified by local stack tests and a
live VPS smoke run. Publisher self-service stays out of scope (Sprint 126).

**Status:** ✅ Done (2026-12-29) — live on `https://store.playos.dev` (themed portal + signed-out front page, PlayOSUniverse sign-in via `auth.playos.dev`, Foundation Store link); local public-stack rehearsal and live smoke/audit green.

**Sequencing:** Requires S117 (marketplaced), S118/S120 (public VPS + hardening),
S103/S101/S27 (public identity + web BFF), S24/S119/S121 (device Store catalog/icons) and
S132 (deltas API exists; its VPS deploy stays parked). Independent of the S125 → S124 →
S126 → S127 SDK lane and of every device/image repository: no kernel, init, compositor,
shell, runtime, platform-api, worker or Buildroot change is required. Touches
`playos-marketplace`, `playos-cloud` (web BFF + identity Caddy/compose/scripts),
`playos-foundation` (a link to the portal), `playos-spec`, and close-out pins in
`playos-refdistro` + `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-cloud playos-foundation playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read, in this order: [`marketplace.md`](../marketplace.md) (§4 catalog format, §7.1 hosted
API-first store, §11 hosting), [`store-client.md`](../store-client.md),
[`identity-backbone.md`](../identity-backbone.md), this sprint,
`playos-marketplace/AGENTS.md`, `playos-marketplace/api/marketplace-v1.yaml`,
`playos-marketplace/internal/httpapi/server.go`, `playos-marketplace/docs/vps-deploy.md`,
`playos-cloud/AGENTS.md`, `playos-cloud/internal/web/server.go`,
`playos-cloud/identity/proxy/Caddyfile`, `playos-cloud/identity/docker-compose.yml`,
`playos-cloud/identity/scripts/` (marketplace-smoke, security-audit, test-public-local),
`playos-foundation/site/index.html`, and Sprint-117/118/103/126.

### State of the world (condensed — still authoritative)

- **Live `https://store.playos.dev`** is a Go `marketplaced` container behind Caddy on the
  existing VPS (`2.31.11.15`, Compose stack in `playos-cloud/identity/`). Caddy routes
  `/api/v1/marketplace/*`, `/packages/*`, `/deltas/*` and `/healthz` to `marketplaced:8080`
  and the fallback currently returns `404 text/plain`; `/` and `/store` return 404. There is
  **no web storefront**.
- **Public read endpoints** (no auth): `GET /api/v1/marketplace/store` (API base + catalog
  URL), `GET /api/v1/marketplace/catalog.json` (store-key-signed `catalog-v1`, ~25 KB,
  ~20+ apps with `app_id`, `name`, `version`, `description`, `icon_url`, `size`, `sha256`,
  `min_api`, `type`, `url`), `GET /api/v1/marketplace/apps/{app_id}`, and
  `GET /packages/{app_id}/{version}/{filename}`. Catalog `additionalProperties:false`; the
  catalog **may contain multiple versions per `app_id`** (device clients collapse to the
  highest version). `/api/v1/marketplace/deltas.json` currently returns 404 on the VPS
  because the S132 deploy is parked — that is expected.
- **`https://auth.playos.dev`** is the other Caddy host on the same VPS: Keycloak realm
  `playos` (public PKCE client `playos-web`, redirect URI
  `https://auth.playos.dev/auth/callback`; roles `player`/`publisher`/`admin`) plus the Go
  BFF `playos-cloud/cmd/web` (static Foundation site from `/srv/site`, routes
  `/auth/login`, `/auth/register`, `/auth/callback`, `/auth/logout`, `/auth/session`,
  `/activate`). Sessions are in-memory (8 h TTL, `PLAYOS_WEB_SESSION_KEY`), cookie
  `playos_session` is host-only `auth.playos.dev`, `Path=/`, `HttpOnly`, `SameSite=Lax`.
  `handleSession` returns `{"enabled":true,"authenticated":bool,"sub","email","username"}`.
  `cleanNext()` accepts **relative paths only** (starts with `/`, not `//`, no backslash);
  absolute return URLs are rejected to `/`.
- **`https://playos.dev`** is GitHub Pages from `playos-foundation` (static marketing site
  with Sign up/Sign in links to `auth.playos.dev`); it is not the storefront.
- `marketplaced` is Go 1.22, stdlib + `github.com/lib/pq`, with Postgres metadata and the
  `/srv/marketplace` Hetzner volume (uid 65532); tests are `go test ./...`, `go vet ./...`
  and CI `marketplace-verify`. It serves no static files today.

### Gotchas that will cost hours

- **Publisher-controlled strings are untrusted.** Catalog `name`, `description`, `version`,
  `app_id`, `icon_url` and `url` are publisher input. Render with `textContent` (never
  `innerHTML` with catalog data); validate `app_id` against `^[A-Za-z0-9._-]+$`; only allow
  `https://store.playos.dev/...` (or the catalog's own `http(s)` same-origin) for icon and
  package URLs — reject `javascript:`, `data:`, protocol-relative and foreign hosts.
- **Never break device catalog consumers.** Do not change `catalog-v1` fields,
  canonicalization or signature, and do not collapse/rewrite what `catalog.json` returns.
  Multi-version collapsing happens **in the portal UI**, using the same "highest version
  wins" ordering as `playos_store_list_items` (S24/S119) — verify against a catalog with
  duplicate `app_id` entries (the live catalog has them).
- **Cross-origin sign-in must stay exact-origin.** `auth.playos.dev` and `store.playos.dev`
  are same-site (`playos.dev`), so the `SameSite=Lax`, host-only session cookie is sent on
  `fetch(..., {credentials:'include'})` to `https://auth.playos.dev/auth/session` — but only
  if the BFF replies with `Access-Control-Allow-Origin: <exact origin>` +
  `Access-Control-Allow-Credentials: true` + `Vary: Origin`. Never use `*` with
  credentials, never reflect arbitrary `Origin` headers, and never put tokens in portal
  storage, URLs or logs. Verify in a **real browser**, not only curl.
- **Return-URL allowlist, not open redirect.** Extending `cleanNext` to absolute URLs must
  accept only exact allowlisted origins (scheme `https`, exact host, no userinfo/backslash/
  `//`/control chars), and must keep rejecting everything else to `/`. Add negative tests
  (`https://evil.example/`, `//evil`, `https://store.playos.dev.evil.example/`,
  `javascript:...`, `HTTP://...`, ports).
- **Caddy route order is security.** The `store.playos.dev` block currently ends in
  `respond 404`. Add portal routes as explicit `handle` blocks (`/`, `/app/*`, `/assets/*`)
  to `marketplaced` and **keep** the API/package/delta/healthz handles and the 404 fallback;
  keep the shared `playos_security_headers` import. Do not turn the fallback into a broad
  proxy that exposes future internal paths.
- **`go:embed` paths cannot escape the package directory.** Keep the static site
  self-contained under the embedded directory so `python3 -m http.server` preview works
  from the same files; test both the embedded binary and the standalone preview.
- **Sessions are in-memory at the BFF.** A `web` restart logs players out (existing
  behavior); the portal must handle `authenticated:false` gracefully and must not claim
  persistent login. Do not add a new session store in this sprint.
- **`/deltas.json` 404 on the live VPS is S132's parked deploy**, not a portal failure.
  Do not "fix" it here.
- **VPS deploy is operator-gated.** Never print `.env` values, publisher secrets, store
  keys or tokens; do not touch the Postgres `playos_marketplace` data or `/srv/marketplace`
  volume. Prepare the change, get explicit go-ahead for the deploy task, and record a
  rollback (revert compose/Caddyfile commit + `docker compose up -d` / previous images).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 133 — PlayOS Store Web Portal (Player Storefront).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-133.md — the complete,
agent-ready spec. Also read playos-spec/src/marketplace.md (§4 catalog, §7.1, §11),
identity-backbone.md, store-client.md, playos-marketplace/AGENTS.md + api/marketplace-v1.yaml
+ internal/httpapi/server.go, playos-cloud/AGENTS.md + internal/web/server.go +
identity/proxy/Caddyfile + identity/docker-compose.yml + identity/scripts/, and
Sprint-117/118/103.

WORK ISOLATED: implement in playos-marketplace, playos-cloud, playos-foundation (one link)
and the spec contract update in playos-spec; the close-out task S133-T9 is
coordinator-owned. Do not touch device repos (init/compositor/shell/runtime/platform-api/
worker), catalog-v1, Keycloak realm clients, publisher self-service (S126), or the VPS
without explicit operator go-ahead for S133-T8.

DELIVERABLE: a static, dependency-free player portal at https://store.playos.dev served
same-origin by marketplaced (embedded assets): catalog grid with search/filter and latest
version per app, app detail with .gpk download, loading/empty/error states, responsive
accessible layout; Sign in / Sign up / Log out via auth.playos.dev with allowlisted return
origins and exact-origin credentialed CORS on /auth/session; unchanged catalog/packages/
deltas/healthz endpoints and security headers; smoke/security-audit/docs/spec updates;
local tests + browser verification + (operator-gated) VPS deploy evidence.

FIRST ACTIONS: cd /home/nikmes/playos && for d in playos-marketplace playos-cloud
playos-foundation playos-spec; do git -C "$d" status -sb && git -C "$d" log --oneline -3; done,
then read the files above. Commit per repo/task. Run go test/vet, smoke/security-audit,
tools/check-sprints.sh and mdbook before finishing.
```

---

## Decisions locked

1. **Hosting and origin.** The portal is served on `https://store.playos.dev` from the
   existing VPS, same origin as the Store API and package downloads. No new server,
   domain, TLS certificate, volume or database. Static assets live in
   `playos-marketplace/web/` and are embedded into the `marketplaced` binary with
   `go:embed`, so one container/image carries both API and portal. Caddy adds explicit
   `handle` blocks for `/`, `/app/*` and `/assets/*` → `marketplaced:8080`; the existing
   API/delta/healthz handles and the `playos_security_headers` import stay, and the
   fallback stays `404`. The same `web/` directory must work standalone with
   `python3 -m http.server` for local preview.
2. **Catalog is read-only.** The portal consumes the existing signed
   `/api/v1/marketplace/catalog.json` same-origin. No new catalog fields, no schema or
   signature changes, no new store API for browsing. Multi-version `app_id` entries are
   collapsed client-side to the highest version using the same ordering as the device
   client (`playos_store_list_items`), and the card links to the package `url` from the
   catalog. Icons use `icon_url` with a local fallback tile on failure.
3. **Player auth reuses `auth.playos.dev`.** No new auth service, no new Keycloak client,
   no self-service publisher flow, and no email-only intermediate form: credentials are
   entered on the PlayOS-themed Keycloak login/register page. Portal Sign in / Sign up
   link to `https://auth.playos.dev/auth/login|register?next=<portal URL>` (configurable
   via `PLAYOS_SIGNIN_URL`/`PLAYOS_SIGNUP_URL`); `playos.dev` `signin.html`/`signup.html`
   accept `?next=` (relative path or the allowlisted `https://store.playos.dev` origin
   only), redirect an authenticated session straight to `next`, and otherwise forward
   immediately to `auth.playos.dev/auth/login|register?next=...`. The BFF returns to the
   allowlisted portal origin after the existing OIDC callback. Portal session state comes
   from `GET https://auth.playos.dev/auth/session` with `credentials: 'include'`. Log out
   links to `https://auth.playos.dev/auth/logout` (existing Keycloak end-session flow;
   realm post-logout URIs stay on the auth origin).
4. **BFF cross-origin support is env-gated and exact.**
   - `PLAYOS_WEB_ALLOWED_NEXT_ORIGINS` (comma-separated absolute origins, default empty):
     `cleanNext` accepts a relative path as today, or an absolute `https` URL whose origin
     exactly matches an allowlisted origin; everything else falls back to `/`.
   - `PLAYOS_WEB_CORS_ORIGINS` (comma-separated absolute origins, default empty): on
     `/auth/session` and `/auth/logout` (and `OPTIONS` preflight) reply with
     `Access-Control-Allow-Origin: <exact request origin>` + `Access-Control-Allow-Credentials: true`
     + `Vary: Origin` only when the request `Origin` is allowlisted; otherwise emit no CORS
     headers. Never wildcard.
   - VPS `.env`/compose sets `PLAYOS_WEB_ALLOWED_NEXT_ORIGINS=https://store.playos.dev` and
     `PLAYOS_WEB_CORS_ORIGINS=https://store.playos.dev,https://playos.dev` (the Foundation
     needs CORS for the session-aware Store link); local/LAN stacks set their local portal
     origin. Missing/empty env keeps today's same-origin-only behavior.
5. **Portal scope (players only) with a signed-out front page.** Signed-out visitors to
   `/` see a PlayOS-themed front page asking them to sign in (Sign in / Create account
   through the playos.dev sign-in pages with `?next=`) with a "Browse the catalog without
   signing in" option; authenticated visitors land directly in the catalog with username
   + Log out in the nav. Catalog browse/search/filter, app detail with package download
   link, and static informational links (playos.dev, docs, "Publisher onboarding is
   coming"). No publisher upload, no drafts, no billing, no entitlements/library UI, no
   device pairing beyond a link to `https://auth.playos.dev/activate`. Desktop and mobile
   responsive; accessible keyboard/focus and labels; no external CDNs, fonts or trackers
   (system/self-hosted assets). The Foundation site's `Store` link is session-aware:
   signed-in visitors go straight to `https://store.playos.dev/`, everyone else to the
   PlayOS sign-in page (`signin.html?next=...`), which returns to the Store after login.
6. **Security posture.** Catalog fields are untrusted: escape via `textContent`, validate
   `app_id` and URLs (same-origin `https`), never `innerHTML`/`eval`/dynamic script.
   Portal pages carry a restrictive CSP meta (`default-src 'self'; img-src 'self' data:;
   style-src 'self'; script-src 'self'; connect-src 'self' https://auth.playos.dev;
   base-uri 'none'; form-action 'self'`) and keep the Caddy security headers. No secrets
   or tokens in browser storage/logs/URLs.
7. **No device impact.** No change to `catalog-v1`, `.gpk`, the store worker, shell Store
   UI, libplayos, init, compositor, kernel or images. `playos-refdistro/versions.lock`
   only gets the routine `PLAYOS_MARKETPLACE_COMMIT` bump at close-out (and the spec pin
   per existing convention).
8. **VPS deployment is a separate, operator-gated task.** Implement and verify locally
   first; deploy the rebuilt `marketplaced` + `web` images, Caddyfile and compose env on
   the VPS only after explicit go-ahead, then run the live smoke/audit and record evidence.
9. **PlayOS theme parity with playos.dev.** The portal uses the Foundation website's
   visual identity (`playos-foundation/site/assets/style.css`): the OpenXMB palette
   (`--bg: #06142e`, `--bg-soft: #0a1d3d`, `--accent: #5cc8ff`, `--accent-strong: #38b6ff`,
   `--accent2: #8ea6ff`, `--accent3: #ffd68a`, glass `--surface`/`--border` tokens,
   `--accent-grad` primary buttons), the same self-hosted fonts — **Space Grotesk**
   (display), **IBM Plex Sans** (body), **IBM Plex Mono** (mono) — copied from
   `playos-foundation/site/assets/fonts` with their OFL licenses into
   `playos-marketplace/web/assets/fonts`, the same dark navy gradient/aurora backdrop,
   glass cards with rounded corners, sticky translucent nav, pill status/kicker markers,
   footer layout and focus ring. No external fonts, CDNs or trackers; the theme tokens live
   in the portal's own stylesheet (copied/adapted, not a runtime cross-repo fetch) so the
   embedded portal stays self-contained.

---

## Design

### Visual theme (PlayOS / OpenXMB, same as playos.dev)

Copy the Foundation site's design tokens and fonts into the portal so it reads as the same
product: dark navy gradient background with blue aurora glows, `Space Grotesk` display
headings, `IBM Plex Sans` body copy, `IBM Plex Mono` metadata (version/size/sha256/SHA
labels), glass cards (`--surface` gradient + `1px` `--border`, `22px` radius), sticky
translucent nav with the PlayOS play-mark and **PlayOS / Store** brand suffix, blue
gradient primary buttons (`Sign up`, `Download .gpk`), ghost buttons, gamepad focus ring,
and the website's footer grid (brand blurb + Store / PlayOSUniverse / Developers columns +
legal line). Self-host the OFL font files (`SpaceGrotesk-*`, `IBMPlexSans-*`,
`IBMPlexMono-*` + license texts) under `web/assets/fonts/`; no external requests.

### Routes and files

| Path | Served by | Purpose |
|---|---|---|
| `/` | marketplaced (embedded) | Catalog grid, search, auth header |
| `/app/<app_id>` | marketplaced (embedded) | App detail + `.gpk` download; unknown/invalid id → 404 page. Cards link `app.html?id=<app_id>` (static-preview friendly); `/app/<app_id>` is the server alias |
| `/assets/*` | marketplaced (embedded) | `portal.css`, `portal.js`, local icons |
| `/api/v1/marketplace/*`, `/packages/*`, `/deltas/*`, `/healthz` | marketplaced (existing) | Unchanged Store API |
| Other paths | Caddy fallback | `404` (unchanged) |

`playos-marketplace/web/` is standalone (open with `python3 -m http.server`; the JS uses
`location.origin` + `/api/v1/marketplace/catalog.json`). Marketplaced serves it only for
`GET`/`HEAD` on `/`, `/app/*`, `/assets/*`; API and unknown-path JSON 404 behavior is
unchanged. `index.html` and `app.html` (or one shell with client routing) load
`portal.js`, which fetches the catalog, collapses `app_id` duplicates to the highest
version, sorts by name, filters by search text, and renders cards (`img` icon with
fallback, name, version, size, snippet). The detail view shows the full description,
version/size/sha256, source, a "Download .gpk" link to the catalog `url`, install-notes
("Install from the PlayOS Store on your device"), and a back link. States: loading,
empty catalog, fetch error with Retry, app not found.

### Sign-in flow

```text
playos.dev "Store" link → session check (auth.playos.dev/auth/session, CORS for playos.dev)
   ├ authenticated → https://store.playos.dev/ (catalog, username + Log out)
   └ signed out    → signin.html?next=https%3A%2F%2Fstore.playos.dev%2F
                      └ Continue → https://auth.playos.dev/auth/login?next=<encoded store URL>
                                   └ Keycloak (playos-web, PKCE S256)
                                      └ callback → playos_session (auth.playos.dev)
                                         └ redirect to allowlisted next = https://store.playos.dev/

store.playos.dev (signed-out front page):
   Sign in / Create account → playos.dev/signin.html|signup.html?next=<portal URL>
   "Browse the catalog without signing in" → catalog
   signed in (fetch auth.playos.dev/auth/session, credentials include) → catalog + username
```

`handleLogout` keeps clearing the cookie and redirecting to Keycloak's end-session endpoint
at the auth origin; portal "Log out" navigates there. The portal re-reads
`/auth/session` on load and after returning.

### VPS topology (unchanged except routes/env)

- `playos-cloud/identity/proxy/Caddyfile`: store host gains `handle /`, `handle /app/*`,
  `handle /assets/*` → `reverse_proxy marketplaced:8080`; everything else stays.
- `playos-cloud/identity/docker-compose.yml`: `web` gets
  `PLAYOS_WEB_CORS_ORIGINS` and `PLAYOS_WEB_ALLOWED_NEXT_ORIGINS` from `.env`;
  `marketplaced` is rebuilt with the embedded portal.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | Static player portal (`web/`) with PlayOS theme tokens + self-hosted fonts from playos.dev, `go:embed` serving in `marketplaced` with route/cache/error tests, docs/AGENTS update |
| `playos-cloud` | BFF env-gated CORS + allowlisted absolute `next` (+ tests/docs); Caddy store route handles; compose env; smoke/security-audit updates; deploy docs |
| `playos-foundation` | Session-aware Store link on playos.dev (nav/hero/footer) → store or sign-in page; `signin.html`/`signup.html` `?next=` + authenticated redirect; keep `check-public-auth.sh` green |
| `playos-spec` | This sprint; add the web-portal contract section to `marketplace.md`; close-out result |
| `playos-refdistro` | Close-out only: `PLAYOS_MARKETPLACE_COMMIT` (+ spec pin per convention) |
| `playos-memorymap` | Close-out: `STATUS.md` row/parked checks |

No change to `playos-init`, `playos-compositor`, `playos-shell`, `playos-runtime`,
`playos-platform-api`, `playos-tools`, `playos-samples`, the store worker, `catalog-v1`,
Keycloak realm clients, or any image defconfig.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S133-T1 | Build the static player portal in `playos-marketplace/web/` with the PlayOS theme copied from playos.dev (tokens + self-hosted Space Grotesk / IBM Plex fonts, nav/footer/cards/buttons), signed-out front page (Sign in / Create account via playos.dev sign-in + browse-without-signing-in), catalog grid + search/filter, latest-version collapse, app detail, `.gpk` download, loading/empty/error/not-found states, responsive/accessible, restrictive CSP, local preview | `playos-marketplace` | done |
| S133-T2 | Embed and serve the portal from `marketplaced` (`go:embed`, `/`, `/app/*`, `/assets/*`, cache headers, API/404 semantics preserved, Go tests + JS/asset checks) | `playos-marketplace` | done |
| S133-T3 | Add env-gated BFF cross-origin support in `playos-cloud/internal/web` (`PLAYOS_WEB_ALLOWED_NEXT_ORIGINS`, `PLAYOS_WEB_CORS_ORIGINS`, exact-origin CORS on `/auth/session`/`/auth/logout`, negative tests, docs) | `playos-cloud` | done |
| S133-T4 | Update VPS deployment config and checks: Caddy store portal handles, compose env for both BFF vars, `marketplace-smoke.sh`/`security-audit.sh` portal + CORS + next-allowlist checks, `docs/vps-deploy.md`/`docs/selfhost.md` | `playos-cloud`, `playos-marketplace` | done |
| S133-T5 | Local end-to-end verification of browse/detail/download and cross-origin Sign in/Register/Log out on the local Compose/BFF stack (real browser or documented curl+browser evidence); wire tests into CI (`marketplace-verify`, `sdk`/cloud checks as appropriate) | `playos-marketplace`, `playos-cloud` | done |
| S133-T6 | Document the web-portal contract in `playos-spec/src/marketplace.md` (URL/routes, read-only catalog use, auth/CORS/return-URL contract, out of scope) and update repo AGENTS/README pointers | `playos-spec` | done |
| S133-T7 | Link the Store from the Foundation site (nav/hero/footer Store link, session-aware → store or sign-in page), add `?next=` + authenticated-redirect support to signin/signup, keep `check-public-auth.sh` green | `playos-foundation` | done |
| S133-T8 | **Operator-gated:** deploy rebuilt `marketplaced` + `web` images, Caddyfile and compose env to the VPS; run live smoke/security-audit and a real Sign in/Sign up/Log out + browse evidence; record rollback | `playos-cloud` (ops) | done |
| S133-T9 | Close-out: result write-up, pin bumps (`PLAYOS_MARKETPLACE_COMMIT`, `PLAYOS_CLOUD_COMMIT`, `PLAYOS_SPEC_COMMIT`), `STATUS.md`/roadmap status, `check-sprints.sh` + `mdbook build` + `check-map.sh` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `https://store.playos.dev/` returns `200 text/html` with the portal, fetches the live
   `/api/v1/marketplace/catalog.json` same-origin, and renders one card per app (highest
   version) with icon or fallback, name, version and size; search filters the list
   client-side; loading, empty, fetch-error/retry and not-found states are visible and
   tested.
2. `GET https://store.playos.dev/app/<app_id>` returns `200` with the app's details and a
   `.gpk` download link equal to the catalog `url`; an unknown/invalid `app_id` returns a
   clean 404 page (no stack traces, no path traversal).
3. Existing endpoints are unchanged: `/api/v1/marketplace/store`,
   `/api/v1/marketplace/catalog.json` (same bytes/signature semantics),
   `/packages/...` downloads and `/healthz` respond as before; unknown API paths still
   return JSON 404; `/deltas/*` behavior is unchanged; Caddy security headers still apply.
4. Portal Sign in / Sign up go to `https://auth.playos.dev/auth/login|register?next=` with
   the absolute portal URL; after a successful login the user returns to the portal, the
   header shows the signed-in username and Log out, and `/auth/session` replies with
   exact-origin `Access-Control-Allow-Origin` + `Access-Control-Allow-Credentials: true` +
   `Vary: Origin` only for allowlisted origins (no CORS headers for another origin).
5. Disallowed `next` values (`https://evil.example/`, `//evil`, backslash, non-https,
   allowlisted-host lookalikes) fall back to `/` — covered by Go unit tests; browser
   sign-in/register/logout works end-to-end; no token or secret appears in portal JS,
   storage, DOM, logs or URLs.
6. Portal pages are usable at desktop and mobile widths (no horizontal overflow, visible
   focus, labelled controls), make no external CDN/tracker requests, and carry the
   restrictive CSP; catalog text/URLs are escaped and URL-validated (unit/browser check
   with a hostile fixture description/name/URL).
7. Automated checks pass: `go test ./...` + `go vet ./...` in `playos-marketplace` and
   `playos-cloud`; portal asset/JS syntax and link checks; `marketplace-smoke.sh` (local +
   live) and `security-audit.sh` (static + live); `playos-foundation`
   `tools/check-public-auth.sh`.
8. Docs/spec updated: `marketplace.md` web-portal section, `playos-marketplace` and
   `playos-cloud` AGENTS/docs (vps-deploy/selfhost, env vars), and playos.dev links to
   `https://store.playos.dev/`.
9. Live VPS evidence recorded (run ID/SHA, smoke + audit output, `/` and `/app/<id>` curl,
   sign-in/register/logout live check) with any manual/visual checks parked in
   `playos-memorymap/STATUS.md`.
10. Spec result section filled; `SUMMARY.md`/roadmap updated; pins and status updated;
    `tools/check-sprints.sh`, `mdbook build` and `check-map.sh` pass.
11. Visual parity with playos.dev: the portal uses the OpenXMB/PlayOS palette tokens,
    self-hosted Space Grotesk + IBM Plex Sans/Mono fonts, glass cards, gradient buttons,
    sticky nav and footer styling from the Foundation site (no external font/CDN
    requests), verified by a desktop + mobile visual check.
12. Signed-out portal `/` shows the PlayOS Store front page (Sign in / Create account
    going to the PlayOS-themed Keycloak login/register page with `?next=`, plus "Browse
    the catalog without signing in"); signed-in sessions go straight to the catalog with
    username + Log out. The playos.dev nav/hero/footer `Store` link checks
    `/auth/session`: signed-in → `https://store.playos.dev/`, signed-out → the hosted
    login page with `next=https://store.playos.dev/`; `signin.html`/`signup.html?next=`
    redirect authenticated sessions to `next`, otherwise forward immediately to the
    hosted login/register flow, which returns to the Store after login.

---

## Test Strategy

- **Host / Go tests:** `marketplaced` route tests for `/`, `/app/<valid>`, `/app/<invalid>`,
  `/assets/*`, embedded asset presence, API routes unchanged, unknown-path JSON 404;
  `playos-cloud` BFF unit tests for allowlisted-absolute vs relative `next`, CORS headers
  for allowed/disallowed origins, `OPTIONS`, `Vary`, no wildcard with credentials, logout.
  Portal JS syntax check (`node --check` or existing checker) and a static link/asset check.
- **Local Compose / BFF stack:** browse catalog, open app detail, fetch a `.gpk`, and a
  real-browser (or documented curl + browser) Sign in → return to portal → session →
  Log out on the local stack (`identity/test-public-local.sh`-style run); hostile-fixture
  catalog rendering check (escaped text, rejected URLs).
- **Live VPS (operator-gated S133-T8):** rebuild/redeploy `marketplaced` + `web`, apply
  Caddy compose change, run `marketplace-smoke.sh` and `security-audit.sh` (static + live),
  verify `/` + `/app/<id>` + catalog + downloads, exact-origin CORS, allowlisted `next`,
  and one real Sign in / Sign up / Log out cycle; record run output and rollback notes.
- **QEMU / ROG Ally:** none — this is a web/VPS-only change; no image or device acceptance
  is claimed. Visual review is on desktop and mobile browser viewports.

---

## Risks

| Risk | Mitigation |
|---|---|
| Browser cookie/SameSite behavior differs for credentialed cross-subdomain fetch | Same-site `playos.dev` origins with exact-origin ACAO+ACAC; verify in a real browser on the local and live stacks; fallback documented (serve portal under the auth origin) if a browser blocks it |
| Untrusted catalog content causes XSS or open redirect | `textContent` only, strict `app_id`/`https` URL validation, CSP meta, hostile-fixture tests, no `eval`/inline scripts |
| Open-redirect via `next`/CORS changes | Exact-origin allowlist, no wildcard with credentials, `Vary: Origin`, negative unit tests for lookalike hosts and schemes |
| Caddy/compose change breaks existing Store API or hides security headers | Explicit portal `handle` blocks, keep API handles/fallback/security headers, smoke every existing endpoint before/after, review diff |
| VPS deploy/secrets exposure | Operator-gated task, no secrets in commands/logs, no DB/volume changes, documented revert + redeploy |
| Catalog duplicates or large catalog performance | Collapse to latest version matching device ordering, lazy icons, bounded DOM render, error/retry states |
| Quick v1 limits read as missing features | Portal states Publisher onboarding, install/entitlements, cloud saves are not yet available (links to S126/docs) |
| In-memory BFF sessions reset on restart | Existing behavior; portal handles signed-out gracefully, documented, no new session store |

---

## Result

**Closed:** 2026-12-29 on `playos-marketplace` `21488d0`, `playos-cloud` `f5baaff`,
`playos-foundation` `2afe9f4`, spec `f642931` + this close-out commit.

- **Shipped:** static PlayOS-themed portal (`playos-marketplace/web/`: `index.html`,
  `app.html`, `notfound.html`, `portal.css`, `portal.js`, `config.js`, self-hosted
  Space Grotesk + IBM Plex fonts, `embed.go`, `README.md`) embedded and served by
  `marketplaced` on `store.playos.dev` (`/`, `/app/<app_id>`, `/assets/*`; API routes and
  JSON 404 semantics unchanged). Signed-out `/` shows the Store front page (Sign in /
  Create account through `playos.dev/signin.html|signup.html?next=…`, plus "Browse the
  catalog without signing in"); an authenticated session lands in the catalog with
  username + Log out. Catalog read-only consumption with latest-version collapse using
  the device ordering, `textContent`/URL validation and CSP. `playos-cloud` BFF adds
  env-gated `PLAYOS_WEB_ALLOWED_NEXT_ORIGINS` / `PLAYOS_WEB_CORS_ORIGINS` (exact-origin
  credentialed CORS + preflight on `/auth/session` and `/auth/logout`, `Vary: Origin`,
  no wildcard), Caddy store portal route handles, compose/`.env.example` wiring,
  smoke/audit/local-rehearsal checks and docs. `playos-foundation` adds the session-aware
  `Store` nav/hero/footer link and `?next=`/authenticated-redirect support on
  `signin.html`/`signup.html`. `marketplace.md` §12 documents the web-portal contract.
- **Evidence:** `go test ./...` + `go vet ./...` green in `playos-cloud` (CORS/next
  allowlist, lookalike-host rejections, preflight, callback return-to-store tests) and
  `playos-marketplace` (portal routes, assets, traversal rejection, themed 404, unchanged
  API); `security-audit.sh --static` 0 failures/0 warnings; `check-public-auth.sh` OK;
  `node --check` on portal/auth JS; headless Chromium renders for the signed-out front
  page, authenticated catalog, app detail (`.gpk` download) and mobile width; local
  `identity/scripts/test-public-local.sh` PASS (portals/asset/`404` page, CORS allow +
  reject, authenticated session from the store origin; `marketplace-smoke.sh` +
  `public-smoke.sh` green); VPS deploy on `2.31.11.15` (`web` + `marketplaced` rebuilt,
  caddy restarted for the rebind; env keys added): live `marketplace-smoke.sh` OK,
  `security-audit.sh` 0 failures / 3 pre-existing operator warnings; live checks:
  `https://store.playos.dev/` 200 HTML portal, `/app/<known>` 200, `/app/<unknown>` 404
  themed page, `/assets/portal.css` 200, CORS headers exact for
  `https://store.playos.dev` and `https://playos.dev` with none for an unlisted origin,
  `/auth/login?next=https://store.playos.dev/` 302 into Keycloak; playos.dev Pages
  deploy `52628292916` green with the `Store` link live.
- **Parked:** live authenticated browser walkthrough on the VPS with a real account
  (sign in → return to Store → Log out, plus clicking the playos.dev `Store` link while
  signed in/out) — CORS/redirects are verified live, the complete flow was verified in
  the local rehearsal and a mock-session browser run; physical phone/tablet visual pass;
  publisher self-service remains Sprint 126. Operational note: the VPS bind-mounts a
  single Caddyfile file, so after `git pull` the caddy container must be restarted (or
  recreated) before the new config is visible — recorded in `playos-memorymap` STATUS.
- **Spec changes:** `marketplace.md` §12 (Store web portal routes, read-only catalog rule,
  signed-out front page, Foundation Store link, BFF `next`/CORS contract, out of scope);
  this sprint's decisions 1/3/4/5 updated for the front page, Foundation sign-in-page
  reuse, `https://playos.dev` CORS origin and the session-aware Store link.
