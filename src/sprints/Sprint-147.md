# Sprint 147 — Publisher Console (Web Dashboard, Upload and Admin)

**Goal:** Turn `auth.playos.dev/publisher` from an application form into a real publisher console: a
server-side BFF proxy to the marketplace API using the session's in-memory access token, and a dependency-free
UI for overview/onboarding, package list and actions (publish/unpublish, channels, metadata), drag-and-drop
`.gpk` upload with honest verification errors, application lifecycle, and admin applications + audit views.

**Primary outcome:** An approved publisher signed in at `auth.playos.dev/publisher` can see their packages and
their status/channels, upload a `.gpk` from the browser (multipart through the BFF with role/size guards),
edit release notes/categories/app metadata, publish/unpublish per channel, download the package and open its
public store page — all without the browser ever holding an access token; an admin can review applications
with details and read the audit log; the existing CLI flow (`playos publish`) keeps working unchanged.

**Status:** 🟡 Specified (2027-01-01) — implementation not started. Realigned 2027-01-01 after S144 landed (pinned `publisher.js?v=1`→`?v=2` and `/activate` `auth.css?v=3` bump sites; `publish.html` is an AUTH_PAGE).

**Sequencing:** Phase 2 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.3 C2–C8). Depends on [Sprint 126](Sprint-126.md) (applications, roles, channels, metadata, audit),
[Sprint 145](Sprint-145.md) (app metadata endpoint for the Profile/Metadata forms) and benefits from
[Sprint 142](Sprint-142.md) (session `roles`) and [Sprint 146](Sprint-146.md) (public app page to link to).
Touches `playos-cloud` (BFF proxy + compose env + tests), `playos-foundation` (`publish.html`,
`assets/publisher.js`, `publish.css`), `playos-marketplace` (only if an endpoint needs pagination/filter
parameters — additive), `playos-spec` (docs/Result), `playos-memorymap`. No OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-foundation playos-marketplace; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§1.2 publisher route, §1.3, §2 G3, §4.3), `playos-cloud/internal/web/{server.go,
publisher.go,publisher_test.go}`, `playos-cloud/identity/docker-compose.yml` (`web` and `marketplaced` services),
`playos-foundation/site/{publish.html,assets/publisher.js,assets/publish.css}`, `playos-marketplace/api/marketplace-v1.yaml`
(packages/publish/channels/metadata/admin audit), `playos-marketplace/internal/httpapi/server.go` handlers
`handlePackagesList`, `handleUpload`, `handlePublish`, `handleChannelPublish`, `handleChannelsGet`,
`handleMetadataUpdate`, `handleAuditList`, and [Sprint 126](Sprint-126.md), [Sprint 117](Sprint-117.md),
[Sprint 145](Sprint-145.md), [Sprint 146](Sprint-146.md).

### State of the world (condensed — still authoritative)

- **BFF (`playos-cloud` `cmd/web`, `internal/web`)** serves `/publisher` from `playos-foundation/site/publish.html`
  (mounted at `/srv/site`) and implements: `GET /publisher/api/me`, `POST /publisher/api/apply`,
  `GET /publisher/api/admin/applications?status=pending`, `POST /publisher/api/admin/applications/{id}/approve`,
  `POST /publisher/api/admin/applications/{id}/reject`. It talks to `accountd` (`PLAYOS_WEB_ACCOUNTD_URL`),
  keeps the Keycloak access/refresh tokens **in memory** on the server-side session (`sess.AccessToken`,
  `sess.RefreshToken`, `sess.Roles`), refreshes via `accessTokenFor(sess)` and forwards requests with
  `publisherProxy(...)`; `sameOriginWrite` rejects cross-origin POST/PUT/DELETE by `Origin`/`Sec-Fetch-Site`.
  Existing tests: `internal/web/publisher_test.go` (fake accountd via httptest) and `server_test.go`.
- **Compose:** `web` service env includes `PLAYOS_WEB_ACCOUNTD_URL: http://accountd:8080`,
  `PLAYOS_WEB_SITE_DIR: /srv/site`, `PLAYOS_WEB_ALLOWED_NEXT_ORIGINS`, `PLAYOS_WEB_CORS_ORIGINS`,
  `PLAYOS_WEB_SESSION_KEY`; `marketplaced` runs in the same compose file, **already on the same `identity`
  network as `web`** (both declare `networks: [identity]`), with `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL`,
  `PLAYOS_MARKETPLACE_STORE_ID`, `PLAYOS_MARKETPLACE_CLIENTS` (`playos-web,playos-publisher,playos-cli`),
  `PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES` (1 GiB default). Only a BFF→marketplace URL env (`PLAYOS_WEB_MARKETPLACE_URL`)
  and the proxy are missing today — no compose network change is needed.
- **`/publisher/api/me` returns the accountd application view** (proxied to `GET /api/v1/publisher/application`
  on accountd): `{ok, username, email, roles[], role, application}` where `role` is `"publisher"` when the
  account has `publisher` or `admin` (otherwise `"none"`) and `application` is the latest application
  `{id, username, email, publisher_name, website, reason, status, reject_reason, reviewed_by, reviewed_at,
  created_at, updated_at}` or null. `publisher.js` already renders from `me.roles`, `me.role`, `me.application`.
  Admin applications list (`GET /api/v1/publisher/applications`) accepts `status` and `limit` (1..100);
  admin audit (`GET /api/v1/marketplace/admin/audit`) accepts `app_id`, `version` and `limit` (1..200) and
  returns `{ok, events:[{id, kind, app_id, version, channel, actor_sub, actor_name, detail, created_at}]}`.
- **Marketplace publisher API (all require a Keycloak bearer token with realm role `publisher` or `admin`, `azp`
  in the allowed clients — `playos-web` is already allowed):**
  - `GET /api/v1/marketplace/packages?status=draft|published|unpublished` (publisher owns; admin sees all)
  - `POST /api/v1/marketplace/packages` (multipart `file`, optional `release_notes`, `categories`; returns
    `201` stored draft or `200 duplicate:true`; `409 package_conflict`; `422` verification failures with
    canonical error codes)
  - `GET /api/v1/marketplace/packages/{app_id}/{version}`
  - `POST .../publish`, `POST .../unpublish`, `GET .../channels`, `POST .../channels/{channel}/publish|unpublish`
  - `PUT .../metadata` (`release_notes`, `categories`) — S145 adds app-level metadata under
    `PUT /api/v1/marketplace/apps/{app_id}/meta`
  - `POST .../deltas` (multipart `.gpd`), `GET /api/v1/marketplace/deltas.json`
  - `GET /api/v1/marketplace/admin/audit` (admin)
  - Error bodies are JSON `{ok:false, error:{code,message,...}}` with codes like `unauthorized`,
    `forbidden_publisher`, `not_found`, `package_conflict`, `invalid_metadata`, `invalid_package`, …
- **`publisher.js` (324 lines)** today renders: signed-out card → Sign in/Create account; application form
  (`publisher_name` 2–80, optional `website` https, `reason` 10–1000) with `POST /publisher/api/apply`;
  pending card (publisher name, website, reason, submitted); rejected state with re-apply; approved card with a
  static CLI snippet (`playos auth login` / `playos publish …`) and Store/docs links; admin pending list with
  approve/reject buttons and an optional reject-reason input. All server data is rendered with `textContent`;
  `request(method, path, body)` uses same-origin credentials.
- `accountd` holds publisher applications (`publisher_application_events` audit); approval grants the Keycloak
  `publisher` realm role; the session's roles refresh only when the token is refreshed (`accessTokenFor`) —
  "run `playos auth login` again to pick up the role" applies to the CLI, while the browser session may need a
  re-login/refresh before the new role is visible in `sess.Roles`.
- BFF page/route smoke: `playos-cloud/identity/scripts/test-public-local.sh` exercises apply → approve → role
  grant → CLI device login/publish; `test-public-config.sh` checks env/routes; `publisher_test.go` covers the
  existing endpoints.

### Gotchas that will cost hours

- **Never send tokens to the browser.** The proxy must read the session cookie, call `accessTokenFor(sess)`,
  forward `Authorization: Bearer <token>`, and pass only the marketplace JSON/status back. Do not add a token
  endpoint; do not put the token in a cookie visible to JS; keep the in-memory session model.
- **Role enforcement server-side.** Check `sess.Roles` for `publisher`/`admin` on package routes and `admin` on
  admin routes before proxying; the marketplace also enforces, but the BFF must return 403 without calling it
  and must not leak other publishers' data (the marketplace filters by owner; admin sees all).
- **CSRF:** every mutating route must use the existing `sameOriginWrite` guard (checks `Origin` and
  `Sec-Fetch-Site`); keep `Content-Type: application/json` handling and reject unexpected content types.
- **Uploads are large and streamed — do not reuse `publisherProxy`.** The existing `publisherProxy` in
  `internal/web/publisher.go` takes a `[]byte` body (`bytes.NewReader`) and reads the upstream response with
  `io.LimitReader(..., 64*1024)`, which is fine for the small accountd JSON calls but wrong for uploads and
  large package lists. Add a second helper (e.g. `publisherProxyStream`) that takes an `io.Reader` body,
  forwards `Content-Type`/`Content-Length` (or chunked), and streams the response (`io.Copy`) with the
  marketplace status code preserved; cap the request body with `http.MaxBytesReader` against
  `PLAYOS_WEB_MAX_UPLOAD_BYTES`. Reuse `accessTokenFor(sess)` and the role checks.
- **Error mapping is user-facing.** Marketplace `error.code` values must map to plain-language messages and
  next steps ("signed with a key the store does not allow", "this version already exists with different
  bytes", "the package targets a newer PlayOS API than the store accepts"). Unknown codes fall back to the
  server message plus the code.
- **Session role staleness after approval.** An admin approving the current user (or a user approved in another
  tab) may not see the publisher role until the session refreshes/re-logs in; show a clear "sign out and in
  again" hint and treat a marketplace `forbidden_publisher` as "role not yet refreshed".
- **Compose networking:** `web` and `marketplaced` are both already on `networks: [identity]`; only
  `PLAYOS_WEB_MARKETPLACE_URL` (default `http://marketplaced:8080` inside compose) needs adding to the `web`
  service env, `.env.example`, `test-public-config.sh` and `test-public-local.sh`. Running `web` outside
  compose falls back to the env value or `unsupported` state.
- **Same `site/` directory is also on playos.dev.** `publish.html` and `publisher.js` are published to GitHub
  Pages too; the page already forwards to `auth.playos.dev/publisher` when opened from another host
  (`boot()`), keep that guard so new console markup never runs unauthenticated off-origin.
- **No frameworks and no build step** for `publisher.js`/`publish.css`; keep `script-src 'self'`-friendly
  code (no inline handlers/styles); keep rendering server data with `textContent`.
- **Existing tests and scripts are the contract:** `go test ./internal/web/...`, `identity/scripts/run-tests.sh`,
  `test-public-config.sh`, `test-public-local.sh`, `security-audit.sh --static`. Extend, don't bypass.
- **`auth.css` is shared but versioned per page.** `publish.html` loads `assets/auth.css?v=2` while `/activate`
  loads `assets/auth.css?v=3`; `playos-cloud/internal/web/theme_tokens_test.go` asserts only the `/activate`
  `?v=3` reference. Cache-bust the console by bumping `publish.html`'s own `publisher.js?v=1`→`?v=2` and
  `publish.css?v=1`→`?v=2` when the console stylesheet changes (both are on `publish.html` only); do not
  touch the `auth.css?v=3` reference or its test when restyling the console.
- **Audit endpoint may return a large list:** add pagination/filter params in the marketplace endpoint if it
  lacks them (additive, admin only) rather than loading everything into the browser.
- **Application `me` shape:** the console needs role (`role: "publisher"` or roles array), application status,
  username/email; confirm the exact `/publisher/api/me` JSON before coding the tabs.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 147 — Publisher Console (Web Dashboard, Upload and Admin).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-147.md — the complete, agent-ready
spec. Also read playos-cloud/internal/web/{publisher.go,server.go,publisher_test.go},
playos-foundation/site/{publish.html,assets/publisher.js,assets/publish.css},
playos-marketplace/api/marketplace-v1.yaml, and playos-foundation/docs/web-experience-propositions.md (§4.3).

WORK ISOLATED: implement in playos-cloud (BFF proxy routes, env/compose, tests), playos-foundation
(publish.html, publisher.js, publish.css), playos-marketplace only if an additive pagination/filter param is
needed for audit/packages. Task S147-T9 (close-out) is coordinator-owned.

DELIVERABLE: /publisher becomes a tabbed console: Overview (identity + onboarding checklist), Packages
(list with status/channel badges; publish/unpublish, channel toggles, metadata edit, download, copy link,
view in store), Upload (drag-and-drop .gpk with preflight, progress, verification result, error mapping),
Profile (publisher name/site), Admin (applications details/approve/reject, audit log table with
pagination) — all via new same-origin BFF routes under /publisher/api/marketplace/* that use the server-side
session token, enforce roles and same-origin writes, and stream uploads within a size cap. Browser never sees
a token. Existing CLI publish flow and all existing tests/scripts stay green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-cloud status -sb && git -C playos-foundation status
-sb && git -C playos-marketplace status -sb, then read publisher.go, publisher_test.go, publisher.js and the
marketplace OpenAPI. Commit per task. Run go test ./internal/web/... in playos-cloud, go test ./... in
playos-marketplace, bash identity/scripts/test-public-config.sh, node --check, and a local publisher
rehearsal before finishing.
```

---

## Decisions locked

1. **New BFF proxy namespace `/publisher/api/marketplace/*`** with same-origin session auth, `sameOriginWrite`
   CSRF guard, role checks (`publisher`/`admin` for package/metadata routes, `admin` for admin routes), and the
   server-side `accessTokenFor(sess)` bearer token. Routes: `GET packages` (status filter), `POST packages`
   (multipart upload, streamed), `GET packages/{app}/{ver}`, `POST packages/{app}/{ver}/publish|unpublish`,
   `GET packages/{app}/{ver}/channels`, `POST packages/{app}/{ver}/channels/{channel}/publish|unpublish`,
   `PUT packages/{app}/{ver}/metadata`, `PUT apps/{app}/meta` (S145), `GET admin/audit`; accountd
   applications admin routes (list with added offset, approve/reject) stay where they are. Tokens never reach
   the browser.
2. **Upload streaming and limits:** the BFF streams the multipart body to the marketplace with a hard cap
   (`PLAYOS_WEB_MAX_UPLOAD_BYTES`, default 1 GiB or the configured marketplace limit if smaller), bounded
   read/write timeouts, and no full-body buffering. The response status and JSON body are forwarded unchanged
   (`201`, `200 duplicate`, `409`, `422`, `401`, `403`).
3. **Environment:** add `PLAYOS_WEB_MARKETPLACE_URL` (default `http://marketplaced:8080`; both services
   already share the `identity` network) to `identity/docker-compose.yml` (`web` service), `.env.example`,
   `test-public-config.sh` and `test-public-local.sh`. Missing URL → the publisher console shows a clear
   "publisher service unavailable" state (not a crash) and the page still renders.
4. **Console tabs:** `Overview`, `Packages`, `Upload`, `Profile`; `Applications` and `Audit` for admins.
   Signed-out, pending, rejected and approved states remain the gate; the existing application form is kept
   (prefilled on re-apply) under Overview.
5. **Package actions use explicit confirmations** for unpublish/unpublish-channel and show the resulting status
   from the server response (no optimistic status without confirmation). Channel toggles are `dev`, `beta`,
   `prod`; actions call the matching channel endpoints. Metadata edit covers `release_notes`, `categories`
   (per version) and S145 app-level fields (long description, homepage, license, screenshots) under Profile or
   the package detail.
6. **Upload UX:** drag-and-drop or picker; client preflight (`.gpk` extension, size ≤ cap, first bytes `GPK1`);
   optional release notes/categories; visible progress; on `201` show stored draft + a Publish CTA; on `200`
   show "already stored" with the existing package; on `409`/`422` show a mapped explanation from the error
   code plus the server message and the exact code in a details line.
7. **Application lifecycle UX:** timeline (submitted → pending → approved/rejected) from the existing
   application data/events where exposed; rejection shows the reason and a prefilled re-apply form; approved
   shows the CLI quickstart and a "refresh your session if the role is missing" hint when
   `forbidden_publisher` appears.
8. **Admin surfaces:** pending applications list gains search and pagination beyond the existing `status` and
   `limit` (1..100) parameters (add an additive `offset`/cursor parameter to the accountd list endpoint and
   pass it through the BFF) plus a details drawer (username, email, website, reason, submitted); the audit
   log table gains filters and pagination on top of the existing `app_id`/`version`/`limit` (1..200)
   parameters — add additive `offset` (or `before` cursor), `kind` and `actor_sub` parameters to
   `GET /api/v1/marketplace/admin/audit` and pass them through the BFF; approve/reject keep the optional
   reject reason.
9. **UI engineering:** dependency-free ES5-style JS in `assets/publisher.js` (or small split files under
   `assets/` loaded with `<script defer>`), CSS in `assets/publish.css` using the S143 tokens/components,
   rendered with `textContent`, keyboard-accessible dialogs/tabs, focus management, skeletons and empty states,
   responsive down to 360 px. The existing off-origin redirect guard in `publisher.js` stays.
10. **The CLI remains first-class.** The console does not replace `playos publish`; the approved state keeps
    copyable CLI commands and the console links to the same store app pages. No changes to the token format or
    the `playos-cli` client id.
11. **Existing behaviour preserved:** `/publisher/api/me`, `/apply`, admin applications endpoints keep their
    contract (additive fields only) and all existing Go/identity tests keep passing.

---

## Design

### Proxy route map (BFF → marketplaced)

| BFF route | Method | Upstream | Roles |
|---|---|---|---|
| `/publisher/api/marketplace/packages` | GET (`?status=`) | `GET /api/v1/marketplace/packages` | publisher/admin |
| `/publisher/api/marketplace/packages` | POST (multipart) | `POST /api/v1/marketplace/packages` | publisher/admin |
| `/publisher/api/marketplace/packages/{app}/{ver}` | GET | `GET /api/v1/marketplace/packages/{app}/{ver}` | publisher/admin |
| `/publisher/api/marketplace/packages/{app}/{ver}/publish` | POST | `POST …/publish` | publisher/admin |
| `/publisher/api/marketplace/packages/{app}/{ver}/unpublish` | POST | `POST …/unpublish` | publisher/admin |
| `/publisher/api/marketplace/packages/{app}/{ver}/channels` | GET | `GET …/channels` | publisher/admin |
| `/publisher/api/marketplace/packages/{app}/{ver}/channels/{ch}/publish` | POST | `POST …/channels/{ch}/publish` | publisher/admin |
| `/publisher/api/marketplace/packages/{app}/{ver}/channels/{ch}/unpublish` | POST | `POST …/channels/{ch}/unpublish` | publisher/admin |
| `/publisher/api/marketplace/packages/{app}/{ver}/metadata` | PUT | `PUT …/metadata` | publisher/admin |
| `/publisher/api/marketplace/apps/{app}/meta` | PUT | `PUT /api/v1/marketplace/apps/{app}/meta` (S145) | publisher/admin |
| `/publisher/api/marketplace/admin/audit` | GET (`?action=&actor=&before=&limit=&offset=`) | `GET /api/v1/marketplace/admin/audit` | admin |

Validate path segments (`app_id` with the portal rule, version with a safe charset, channel in
`dev|beta|prod`) before building the upstream URL; reject anything else with 400.

### Console screens (wire sketch)

```
Overview:  identity card (username, role, publisher name/website) · onboarding checklist
           [Apply ✓] [Approved ✓] [playos auth login] [First upload] [Publish]
           CLI quickstart block · links (Store, docs, public app page)
Packages:  filter (all/draft/published/unpublished) · rows: icon, app, version, status, channels,
           size, updated · actions: Publish/Unpublish · Channels · Metadata · Download · Copy link · View
Upload:    dropzone + file picker · preflight errors · optional release notes/categories ·
           progress bar · result card (stored / duplicate / error explanation + code)
Profile:   publisher name, website, app-level metadata (S145) for selected app
Admin:     Applications (search, paginate, drawer, approve/reject) · Audit (filters, table, JSON drawer)
```

### Error mapping (examples)

| Code | User message |
|---|---|
| `package_conflict` | "This app version already exists with different bytes — bump the version and upload again." |
| `invalid_metadata` | "Release notes or categories are invalid." + field hint |
| `forbidden_publisher` | "Your session does not have the publisher role yet — sign out and sign in again." |
| `unauthorized` | "Your session expired — sign in again." |
| verification `422` detail (signature/key/merkle/api_version/architecture) | specific explanation + the server code in a details line |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `internal/web/publisher.go` marketplace proxy + streaming helper + role/CSRF/size guards + streaming upload; `server.go` route registration; `publisher_test.go` (fake marketplace: auth/role/CSRF/size/error passthrough/upload) and `server_test.go`; **accountd** `internal/publisher`/`internal/httpapi/publisher.go`: additive `offset` (and optional `query` search) on the applications list + tests; `identity/docker-compose.yml`, `.env.example`, `test-public-config.sh`, `test-public-local.sh` (publisher console rehearsal: apply → approve → profile → upload → publish → metadata → channels → audit; CLI publish still green) |
| `playos-foundation` | `site/publish.html` tabs/markup, `assets/publisher.js` console logic, `assets/publish.css` components; `site/assets/publisher.js` syntax check via `tools/check-public-auth.sh` (`node --check` on every `site/assets/*.js`); `tools/check_site.py` already classifies `publish.html` as an AUTH_PAGE (no GoatCounter/`site.js` requirement); bump the `publisher.js?v=1`→`?v=2` asset version when the console ships; README/AGENTS updates |
| `playos-marketplace` | only additive changes if needed: `GET admin/audit` filter/pagination parameters, `GET packages` response fields already sufficient; OpenAPI + tests; no contract breaks |
| `playos-spec` | Document the BFF proxy boundary and console in `marketplace.md`/`store-client.md` if applicable; Sprint 147 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S147-T1 | BFF marketplace proxy namespace (`packages`, actions, metadata, channels, audit) with role/CSRF/token handling + tests | `playos-cloud` | not started |
| S147-T2 | Streaming multipart upload proxy with size cap + error/status passthrough + tests | `playos-cloud` | not started |
| S147-T3 | Compose/env wiring (`PLAYOS_WEB_MARKETPLACE_URL`, network, `.env.example`, config/local test scripts) | `playos-cloud` | not started |
| S147-T4 | Console shell + tabs + Overview tab/onboarding checklist + signed-out/pending/rejected/approved states | `playos-foundation` | not started |
| S147-T5 | Packages tab: list, filters, publish/unpublish, channel toggles, metadata edit, download, copy link, view in store | `playos-foundation` | not started |
| S147-T6 | Upload tab: drag-and-drop, preflight, progress, result and mapped verification errors | `playos-foundation` | not started |
| S147-T7 | Profile/app metadata tab + application lifecycle UX (timeline, re-apply prefill, role-refresh hint) | `playos-foundation` | not started |
| S147-T8 | Admin tabs (applications search/details, audit table with filters/pagination) + additive accountd list `offset`/search + marketplace audit `offset`/`kind`/`actor_sub` params + tests | `playos-cloud`, `playos-foundation`, `playos-marketplace` | not started |
| S147-T9 | Local publisher rehearsal in `test-public-local.sh` + console docs/check updates | `playos-cloud`, `playos-foundation` | not started |
| S147-T10 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `go test ./internal/web/...` passes in `playos-cloud` with tests covering: role checks (player denied,
   publisher allowed on packages, admin-only audit), same-origin CSRF denial, token refresh path, upload
   streaming/size cap, upstream status/body passthrough, missing marketplace URL state.
2. An authenticated approved publisher at `/publisher` sees their packages with status/channel badges and can
   perform publish/unpublish, channel toggles, metadata edits, package download and open the public app page;
   browser network traces contain no bearer token.
3. Drag-and-drop `.gpk` upload works end-to-end through the BFF against the local stack: success (`201` draft +
   Publish CTA), duplicate (`200`), conflict (`409`), verification failure (`422` mapped explanation), and
   over-size rejection; no full-body buffering in the BFF (verified by code/test or a boundary test).
4. Application lifecycle states render correctly (signed-out, form, pending, rejected with reason + prefilled
   re-apply, approved) and the role-refresh hint appears on `forbidden_publisher`.
5. Admin sees applications with search/pagination/details and approve/reject, and the audit log table with
   filters/pagination; non-admin gets 403 from the BFF.
6. `identity/scripts/test-public-config.sh` and an extended `test-public-local.sh` pass (includes the console
   rehearsal and the existing CLI publish path unchanged); `security-audit.sh --static` stays at its baseline;
   `node --check` passes for every changed JS file; S144 web checks (links/axe/Lighthouse) remain green.
7. The console is keyboard-accessible and responsive to 360 px; dialogs manage focus; all server data is
   rendered with `textContent`; off-origin page load still redirects to `auth.playos.dev/publisher`.
8. Existing `/publisher/api/me|apply|admin/applications` behaviour unchanged (tests); `go test ./...` in
   `playos-marketplace` passes (with any additive audit parameters tested).
9. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Go tests (host):** `playos-cloud/internal/web` with an `httptest` fake marketplace (auth, role, CSRF,
  upload size/streaming, error passthrough, audit filters) and the existing fake accountd tests;
  `playos-marketplace` tests for any additive endpoint parameters.
- **Local stack rehearsal:** `identity/scripts/test-public-local.sh` extended with the browser-independent
  BFF proxy flow (using the BFF session or a scripted HTTP session) plus the existing CLI flow; run
  `test-public-config.sh`, `run-tests.sh`, and `security-audit.sh --static`.
- **Browser:** Playwright smoke for `/publisher` against the local BFF (stubbed or local stack) — tabs,
  upload, error mapping, admin views — and axe checks per S144.
- **On device (ROG Ally):** none — web console only; the device Store and CLI publish paths are unchanged. No
  hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Token leakage via proxy mistakes | server-side only; tests assert no Authorization/token appears in responses; never log headers |
| Large upload path opens a DoS/memory hole | stream with `io.Copy` on bounded readers, `MaxBytesReader` cap, timeouts, reject non-multipart; size aligned with marketplace limit |
| CSRF/cross-origin writes | `sameOriginWrite` on every mutating route + `Content-Type` checks + tests |
| Marketplace API mismatch discovered late | read `api/marketplace-v1.yaml` first; add only additive params; fake server tests mirror real routes |
| Role/session staleness confuses publishers | explicit hint + 403 handling; refresh path tested |
| Console JS grows into an unmaintainable blob | split into small files (`publisher.js` + optional `publisher-console.js` etc.) with shared helpers; keep ES5-compatible style and `node --check`; document structure in `playos-foundation/AGENTS.md`/README |
| Compose network change breaks local stack | verify `docker compose config`, run `test-public-local.sh`, update docs (`identity-selfhost.md`) |

---

## Result

Not yet — filled at close-out.
