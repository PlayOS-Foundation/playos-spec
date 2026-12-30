# Sprint 126 — Publisher Self-Service and Release Channels

**Goal:** Make it possible for an outside developer to become a PlayOS publisher without
manual Keycloak administration, log in from the SDK CLI, publish drafts/private releases,
and promote versioned releases through explicit channels with validated metadata.

**Primary outcome:** a verified PlayOS account can submit a publisher application through
the authenticated web flow; an admin approves it (audited) and the account receives the
Keycloak `publisher` realm role; the developer runs `playos auth login` (device flow, cached
0600 token) and publishes a signed `.gpk` as a draft and to `dev`/`beta`/`prod` channels;
the official `/api/v1/marketplace/catalog.json` stays production-only and catalog-v1
compatible, while explicit channel catalogs are signed and readable; release notes and
categories are validated and readable via the developer API.

**Status:** ✅ Done (2026-12-30) — implemented, locally rehearsed and deployed to the live VPS;
see Result.

**Sequencing:** Requires S117 (marketplaced), S118/S120 (public VPS + hardening),
S103/S101/S27 (public identity, BFF, realm roles/clients), S132 (delta index/upload is
prod-only and must stay compatible), S133 (web store portal + BFF CORS/next allowlists).
Independent of every device/image repository (no kernel, init, compositor, shell, runtime,
platform-api, worker or Buildroot change). Touches `playos-marketplace`, `playos-cloud`
(accountd + web BFF + identity realm/compose/scripts), `playos-foundation` (publisher
page/link), `playos-tools` (CLI auth + publish flags), `playos-spec`, and close-out pins in
`playos-refdistro` + `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-cloud playos-foundation playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read, in this order: [`marketplace.md`](../marketplace.md) (§4 catalog, §7.1 hosted store,
§7.2 deltas, §11 hosting), [`store-tooling.md`](../store-tooling.md) (publish/`.gpk`),
[`identity-backbone.md`](../identity-backbone.md), [`cloud-services.md`](../cloud-services.md),
this sprint, `playos-marketplace/AGENTS.md`, `playos-marketplace/api/marketplace-v1.yaml`,
`playos-marketplace/internal/{config,auth,catalog,market,httpapi}`,
`playos-cloud/AGENTS.md`, `playos-cloud/internal/{web,httpapi,registration,auth}`,
`playos-cloud/cmd/{accountd,web}`, `playos-cloud/identity/realm/playos-realm.json`,
`playos-cloud/identity/{proxy/Caddyfile,docker-compose.yml,.env.example}`,
`playos-cloud/identity/scripts/{apply-secrets.sh,apply-realm.sh,render-realm.sh,check-drift.sh}`,
`playos-tools/sdk/py/playos_cli/{cli.py,store.py}`, `playos-tools/docs/packaging.md`,
`playos-foundation/site/{index.html,assets/auth.js}`, and Sprint-117/118/120/132/133.

### State of the world (condensed — still authoritative)

- **`marketplaced`** (Go 1.22, stdlib + `github.com/lib/pq`, Postgres `playos_marketplace`
  + `/srv/marketplace` volume) implements S117/S132:
  - Public read endpoints: `GET /healthz`, `/api/v1/marketplace/store`,
    `/api/v1/marketplace/catalog.json` (store-key-signed `catalog-v1`, built from
    `Repository.ListPublished`), `/api/v1/marketplace/deltas.json` (prod deltas index),
    `/api/v1/marketplace/apps/{app_id}`, `/api/v1/marketplace/packages/{app}/{ver}`
    (published only for public), `/packages/{app}/{ver}/<file>` downloads,
    `/deltas/{app}/{from}/{to}/<file>` downloads. Embedded S133 portal: `/`,
    `/index.html`, `/app.html?id=`, `/app/<app_id>`, `/assets/*`.
  - Publisher endpoints (Bearer JWT): `POST /api/v1/marketplace/packages` (multipart
    `file`, verifies GPK1 signature against `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS`,
    manifest/sha/Merkle/arch/min_api; creates `draft`), `GET /api/v1/marketplace/packages`
    (owner/admin, `?status=`), `GET .../packages/{app}/{ver}` (published public; drafts
    owner/admin), `POST .../packages/{app}/{ver}/publish|unpublish` (owner/admin; toggles
    `status` `published`/`unpublished`, rebuilds catalog + deltas index synchronously),
    `POST .../packages/{app}/{ver}/deltas` (owner/admin).
  - `internal/auth`: RS256 JWKS verification; `PLAYOS_MARKETPLACE_CLIENTS` (default
    `playos-web,playos-publisher`) must contain the token `azp`/`aud`; roles come from
    `realm_access.roles` or top-level `roles`; `publisher` or `admin` required;
    `Identity{Subject,Name,Roles,Publisher,Admin}`; ownership enforced per package.
  - DB: `packages` table (`internal/market/migrations/0001_marketplace.sql`) with
    `status` CHECK (`draft`,`published`,`unpublished`), `UNIQUE(app_id, version)`,
    immutable blobs under `packages/<app>/<ver>/`; `0002_package_deltas.sql` adds
    `package_deltas` + `deltas/` blobs. No channels, release metadata, publisher
    applications or audit tables yet. Legacy `publish` always targets the one catalog.
  - Config (`internal/config`): `PLAYOS_MARKETPLACE_CLIENTS`,
    `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS` (default S93 dev key), `PLAYOS_MARKETPLACE_STORE_KEY[_FILE]`,
    `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL`, `PLAYOS_MARKETPLACE_DELTA_MAX_BASES`.
- **Identity (`playos-cloud`):**
  - Keycloak realm `playos` (`identity/realm/playos-realm.json` template + rendered copies;
    render/apply/drift scripts): realm roles `admin`, `publisher`, `player` (+ default
    roles). Clients: `playos-web` (public, standard flow + PKCE S256, mappers
    `preferred_username`, `email`, `email_verified`, hardcoded `tenant=playos`, top-level
    `roles` realm-role mapper; default scopes include `roles` → `realm_access.roles`),
    `playos-device` (public, device + password grant), `playos-publisher` (confidential
    service account, allowed on marketplaced), `playos-accountd` (confidential service
    account with realm-management `manage-users` + `view-users`, mapped by
    `identity/scripts/apply-secrets.sh`). **There is no `playos-cli` client.** Email
    verification/SMTP is operator-gated and mostly off; many accounts have
    `emailVerified=false` — do **not** gate publisher applications on `email_verified`.
  - `accountd` (`cmd/accountd`, `internal/httpapi`, `internal/accounts`, `internal/registration`):
    Postgres `playos_accounts` (`migrations/0001_accounts.sql`); routes `GET /healthz`,
    `GET /api/v1/.well-known/jwks.json`, `GET /api/v1/account`, `POST /api/v1/tickets`
    (both validate Bearer tokens), `POST /api/v1/accounts` (device account creation via
    `registration.Service` + Keycloak Admin API using `KEYCLOAK_ADMIN_URL`,
    `KEYCLOAK_ADMIN_CLIENT_ID` default `playos-accountd`, `KEYCLOAK_ADMIN_CLIENT_SECRET`).
    `internal/auth.Validator` checks RS256/JWKS, issuer→tenant, `tenant` claim,
    `azp` in `PLAYOS_ALLOWED_CLIENTS` (VPS `.env` currently `playos-device`) and reads
    only `sub/email/preferred_username` (no roles yet).
  - Web BFF (`cmd/web`, `internal/web`): OIDC code+PKCE for `playos-web`; in-memory
    sessions (`8h`, `PLAYOS_WEB_SESSION_KEY`) storing only `Sub/Email/Username/IDToken`;
    routes `/auth/login|register|callback|logout|session`, `/activate`, static site from
    `/srv/site`; S133 CORS/next allowlists (`PLAYOS_WEB_ALLOWED_NEXT_ORIGINS`,
    `PLAYOS_WEB_CORS_ORIGINS`). `tokenResponse` already receives `access_token` +
    `refresh_token` but `exchangeToken` keeps only `id_token`; `verifyIDToken` (`idClaims`)
    does not parse roles.
  - Caddy (`identity/proxy/Caddyfile`, `auth.playos.dev`): `/realms/*` & `/resources/*` →
    keycloak; `/api/v1/leaderboards/*`, `/api/v1/achievements/*`, `/api/*` → **accountd**;
    `/auth/*` & `/activate*` & default → **web BFF**. The `store.playos.dev` block routes
    `/api/v1/marketplace/*`, `/packages/*`, `/deltas/*`, `/healthz`, `/`, `/index.html`,
    `/app.html`, `/app/*`, `/assets/*` → marketplaced, fallback 404. Consequence: a new
    accountd JSON API under `/api/v1/publisher/*` is exposed at `auth.playos.dev` with no
    Caddy change, and BFF-owned browser routes must be under `/publisher...`, **not**
    `/api/...`.
- **`playos-tools` CLI** (`sdk/py/playos_cli/cli.py`, `store.py`): `playos pkg`,
  `playos store`, `playos publish`. `publish_hosted()` requires `--token` (or
  `PLAYOS_MARKETPLACE_TOKEN`), POSTs multipart to `/packages`, then `POST .../publish`
  (unless `--no-publish`), and auto-uploads `.gpd` deltas against previous prod catalog
  entries. There is **no `playos auth` command** and no token cache; CLI errors/JSON
  envelopes follow the existing `CliError`/exit-code conventions.
- **`playos-foundation`**: static site (`site/`) on GitHub Pages (`playos.dev`) and
  mounted read-only as the BFF static site at `auth.playos.dev` (`/srv/site`); S133 added
  Store links/frontend and made `signin.html`/`signup.html` redirect stubs to hosted
  login. There is a publishers marketing section but no publisher application page.
- **VPS `2.31.11.15`** runs the hardened Compose stack (`playos-identity-*`:
  keycloak 26.8.4, postgres 16, accountd, web, leaderboardd, achievementd, marketplaced,
  caddy 2.11.9) with `.env`; `store.playos.dev` is live with the S133 portal,
  `security-audit.sh` reports 0 failures / 3 pre-existing operator warnings, and
  `test-public-local.sh` is the disposable local rehearsal.

### Gotchas that will cost hours

- **BFF routes cannot live under `/api/*` on `auth.playos.dev`.** Caddy sends `/api/*`
  straight to `accountd`; browser-facing BFF endpoints must use `/publisher/api/...` (and
  the page `/publisher`). Accountd's own API stays at `/api/v1/publisher/...` (Bearer).
- **`accountd` rejects otherwise-valid tokens unless `azp` is allowed and the `tenant`
  claim is present.** `playos-web` tokens already carry `tenant=playos` (hardcoded
  mapper). A new `playos-cli` client needs the same `tenant` claim mapper and top-level
  `roles` mapper as `playos-web`; `PLAYOS_ALLOWED_CLIENTS` (accountd) must list
  `playos-web,playos-cli` and `PLAYOS_MARKETPLACE_CLIENTS` must list
  `playos-web,playos-publisher,playos-cli` on the VPS, in compose defaults and examples,
  or uploads/api calls will 401/403. Do not edit only one list.
- **Keycloak realm is rendered from a template.** Edit `identity/realm/playos-realm.json`,
  run the render script (it writes `realm/rendered/*`), update `tests/identity`
  expectations where they enumerate clients/claims, and apply with the user-preserving
  `apply-realm.sh` (never `FORCE_REALM_IMPORT` on live users). `check-drift.sh` must stay
  clean.
- **`playos-accountd` service-account permissions:** it currently has realm-management
  `manage-users` + `view-users`. Granting the realm role `publisher` uses
  `/admin/realms/{realm}/users/{id}/role-mappings/realm`; verify against local Keycloak
  whether role lookup needs `view-realm` (add the minimum required role in
  `apply-secrets.sh` and document it; never grant `manage-realm`/admin).
  Role grant must succeed **before** marking an application approved; leave it pending
  with a clear error if Keycloak fails.
- **Email verification is not live.** Do not require `email_verified=true` for publisher
  eligibility; the admin approval is the trust gate. Eligibility = authenticated
  PlayOSUniverse account (token has `sub` and `azp` allowed).
- **`catalog-v1` is frozen (`additionalProperties: false`).** Never add `channel`,
  `release_notes` or `categories` fields to catalog items or change canonicalization/
  signing. Channel catalogs use the same `catalog-v1` document shape signed by the store
  key (only item selection differs); metadata lives in API/DTO responses.
- **Legacy publish/unpublish semantics must stay green.** S117/S132/S133 tests assume
  `POST .../publish` makes the package appear in `/catalog.json` and `unpublish` removes
  it; with channels, production is the default/back-filled channel and a package is
  `published` exactly when it has ≥1 active channel. Backfill existing `published` rows
  into `prod` in the migration; keep `/deltas.json` prod-only and delta auto-upload
  reading the prod catalog.
- **Channel visibility is not confidentiality (v1 free content).** Drafts stay private,
  but a `beta`/`dev` package that is active is downloadable via its `/packages/...` URL;
  only catalog listing is channel-scoped. Say so in docs rather than implying DRM.
- **Tokens are secrets.** BFF sessions may hold `access_token`/`refresh_token` in memory
  only (never render them, never log); CLI cache is mode `0600` in a `0700` dir and
  `playos auth status`/`--json` must redact tokens. Tests assert no token substring in
  logs/JSON.
- **Caddyfile on the VPS is a single-file bind mount:** after any `git pull` that changes
  it, restart the caddy container (G-058); `/publisher`/`/publisher/api/*` need no Caddy
  change because the default auth-host handler already proxies to the BFF.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 126 — Publisher Self-Service and Release Channels.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-126.md — the complete,
agent-ready spec. Also read playos-spec/src/marketplace.md (§4, §7.1/7.2, §11),
store-tooling.md, identity-backbone.md, cloud-services.md, playos-marketplace/AGENTS.md +
api/marketplace-v1.yaml + internal/{config,auth,catalog,market,httpapi}, playos-cloud/AGENTS.md
+ internal/{web,httpapi,registration,auth} + cmd/{accountd,web} +
identity/{realm/playos-realm.json,proxy/Caddyfile,docker-compose.yml,scripts/*},
playos-tools/sdk/py/playos_cli/{cli.py,store.py}, playos-foundation/site/, and
Sprint-117/118/120/132/133.

WORK ISOLATED: implement in playos-marketplace, playos-cloud, playos-foundation,
playos-tools and the contract docs in playos-spec; close-out S126-T7 is coordinator-owned.
Do not change device repos (init/compositor/shell/runtime/platform-api/worker), catalog-v1
schema/signing, or Keycloak admin exposure; VPS deploy is operator-gated at S126-T6.

DELIVERABLE: accountd-owned publisher applications (player submit; admin list/approve/
reject; audit; Keycloak publisher role grant) with BFF session proxy + themed /publisher
page on auth.playos.dev served from the Foundation site and linked from playos.dev;
playos-cli public device-grant client + `playos auth login|status|logout` with 0600 cache;
marketplaced package_channels dev/beta/prod + promotion/demotion/audit + prod-only official
catalog and signed opt-in channel catalogs + validated release notes/categories metadata;
`playos publish --channel/--release-notes-file/--category` and cached-token support
(`--token` backwards compatible); migrations/OpenAPI/docs/smoke/audit/realm/tests green.

FIRST ACTIONS: cd /home/nikmes/playos && for d in playos-marketplace playos-cloud
playos-foundation playos-tools playos-spec; do git -C "$d" status -sb && git -C "$d"
log --oneline -3; done; then read the files above. Commit per repo/task. Run go test/vet,
CLI unit tests, doc checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **Publisher applications and approvals are owned by `accountd` (`playos-cloud`).**
   - Storage: `playos_accounts` Postgres, new migration
     `playos-cloud/migrations/0002_publisher_applications.sql`:
     - `publisher_applications(id BIGSERIAL PRIMARY KEY, tenant TEXT NOT NULL,
       keycloak_sub TEXT NOT NULL, username TEXT NOT NULL, email TEXT NOT NULL,
       publisher_name TEXT NOT NULL, website TEXT NOT NULL DEFAULT '',
       reason TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending'
       CHECK (status IN ('pending','approved','rejected')), reject_reason TEXT NOT NULL
       DEFAULT '', reviewed_by TEXT NOT NULL DEFAULT '', reviewed_at TIMESTAMPTZ,
       created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
       updated_at TIMESTAMPTZ NOT NULL DEFAULT now())`
       with a partial unique index `(tenant, keycloak_sub) WHERE status = 'pending'` and
       an index on `(status, created_at)`.
     - `publisher_application_events(id BIGSERIAL PRIMARY KEY, application_id BIGINT NOT
       NULL REFERENCES publisher_applications(id) ON DELETE CASCADE, tenant TEXT NOT NULL,
       actor_sub TEXT NOT NULL, actor_name TEXT NOT NULL, action TEXT NOT NULL
       CHECK (action IN ('submitted','approved','rejected','role_grant_failed')),
       detail TEXT NOT NULL DEFAULT '', created_at TIMESTAMPTZ NOT NULL DEFAULT now())`
       — append-only audit trail.
   - Eligibility: any authenticated PlayOSUniverse account token (`sub` present, allowed
     client, tenant). No automatic role grant; `email_verified` is not required (SMTP is
     not live). Already-`publisher` tokens get a 409 `already_publisher` on submit; one
     `pending` application per account (409 `application_pending`); a rejected account may
     re-apply with a new row.
   - Validation: `publisher_name` 2–80 printable chars (no control chars);
     `website` optional absolute `https://` URL ≤ 200 chars; `reason` 10–1000 printable
     chars. Responses and logs never echo tokens or secrets.
   - Accountd JSON API (`https://auth.playos.dev/api/v1/publisher/...`; Bearer token
     validated by existing `internal/auth.Validator`, which gains realm-role parsing from
     `realm_access.roles` + top-level `roles`):
     - `GET /api/v1/publisher/application` — caller's role + latest application
       (`{ok, role: "publisher"|"none", application: {...}|null}`), any player token.
     - `POST /api/v1/publisher/applications` — submit (player token);
       201 `{ok, application}`; 400 `invalid_request`, 409 `application_pending` /
       `already_publisher`.
     - `GET /api/v1/publisher/applications?status=pending|approved|rejected&limit=1..100`
       — `admin` role only; returns applications (newest first, bounded).
     - `POST /api/v1/publisher/applications/{id}/approve` — `admin` only: grants the
       Keycloak realm role `publisher` to the applicant user via the existing
       `playos-accountd` admin client, then sets `status='approved'`, `reviewed_by`,
       `reviewed_at`, audit event; idempotent for an already-approved application;
       502 `role_grant_failed` leaves it `pending` (audited).
     - `POST /api/v1/publisher/applications/{id}/reject` — `admin` only, body optional
       `{"reason":"..."}` (≤500 chars); sets `rejected`, `reject_reason`, audit event.
     - 401/403 semantics match accountd (`unauthorized`/`forbidden`), malformed JSON
       rejected with `DisallowUnknownFields` + bounded body (≤8 KiB).
2. **CLI authentication uses a new public Keycloak client `playos-cli` with the OAuth 2.0
   Device Authorization Grant (no loopback redirect, no client secret).**
   - Realm template adds `playos-cli`: public, `standardFlowEnabled=false`,
     `directAccessGrantsEnabled=false`, `serviceAccountsEnabled=false`,
     `oauth2.device.authorization.grant.enabled=true`, no redirect URIs/web origins;
     protocol mappers identical in claims to `playos-web`: `preferred_username`, `email`,
     `email_verified`, hardcoded `tenant=playos`, top-level `roles` realm-role mapper,
     default scopes including `roles` (`realm_access.roles`).
   - `playos auth login [--issuer URL] [--store URL] [--no-browser] [--json]`:
     issuer default `https://auth.playos.dev` (realm URL derived as
     `<issuer>/realms/playos`); device endpoint
     `<realm>/protocol/openid-connect/auth/device`; client_id `playos-cli`; scopes
     `openid profile email`; print/emit the `verification_uri_complete` (or URI + user
     code) and poll the token endpoint honoring `interval`/`expires_in` and
     `authorization_pending`/`slow_down`/`expired_token`/`access_denied`; open the browser
     unless `--no-browser`.
   - Token cache: `$XDG_CONFIG_HOME/playos/auth.json` (fallback
     `~/.config/playos/auth.json`), directory `0700`, file `0600`, written atomically
     (temp + rename); JSON `{v:1, issuer, client_id:"playos-cli", access_token,
     refresh_token, expires_at (unix), default_store, username?, subject?}`. Tokens are
     never printed (including `--json`) or logged.
   - `playos auth status [--json]`: issuer, username/subject (if known), expiry, default
     store, cache path and whether permissions are 0600; never tokens. Exit non-zero when
     not signed in (with `auth_required`).
   - `playos auth logout [--json]`: best-effort refresh-token revocation via the
     discovery/token endpoint (`/protocol/openid-connect/revoke` if available), then
     delete the cache; always succeeds when the cache is absent.
   - Access-token use: CLI refreshes once via `grant_type=refresh_token` when the token is
     missing/expired or on HTTP 401, updates the cache atomically, and otherwise fails
     with `auth_required` and a hint to run `playos auth login`.
3. **Release channels are `dev`, `beta`, `prod` with a membership table; production stays
   the default and the only device catalog.**
   - Migration `playos-marketplace/internal/market/migrations/0003_release_channels.sql`:
     - `ALTER TABLE packages ADD COLUMN release_notes TEXT NOT NULL DEFAULT ''` and
       `ADD COLUMN categories TEXT[] NOT NULL DEFAULT '{}'`;
     - `CREATE TABLE package_channels (package_id BIGINT NOT NULL REFERENCES packages(id)
       ON DELETE CASCADE, channel TEXT NOT NULL CHECK (channel IN ('dev','beta','prod')),
       promoted_by TEXT NOT NULL DEFAULT '', promoted_at TIMESTAMPTZ NOT NULL DEFAULT
       now(), PRIMARY KEY (package_id, channel))`;
     - backfill: every existing `status='published'` package gets a `prod` row;
     - `CREATE TABLE marketplace_audit (id BIGSERIAL PRIMARY KEY, kind TEXT NOT NULL
       CHECK (kind IN ('channel_publish','channel_unpublish','metadata_update')),
       app_id TEXT NOT NULL, version TEXT NOT NULL, channel TEXT NOT NULL DEFAULT '',
       actor_sub TEXT NOT NULL, actor_name TEXT NOT NULL, detail TEXT NOT NULL DEFAULT '',
       created_at TIMESTAMPTZ NOT NULL DEFAULT now())` with `(app_id, version,
       created_at)` index.
   - Lifecycle: upload = `draft` (no channel rows, no catalog). A package's `status` is
     `published` iff it has ≥1 active channel row, `unpublished` when previously
     published and now has none, otherwise `draft`. Blobs and `(app_id, version)` remain
     immutable; promotion/demotion never rewrites bytes or hashes.
   - Endpoints (owner or `admin` required; idempotent; audited in `marketplace_audit`):
     - Existing `POST .../publish` (no body) publishes to `prod`; existing
       `POST .../unpublish` removes `prod`.
     - New `POST .../packages/{app_id}/{version}/channels/{channel}/publish` and
       `.../channels/{channel}/unpublish` for `channel ∈ {dev,beta,prod}`; invalid channel
       → 400 `invalid_channel`. `GET .../packages/{app_id}/{version}/channels` (owner/
       admin) and the package DTO add `channels` (sorted active channel names).
     - `GET /api/v1/marketplace/admin/audit?app_id=&version=&limit=1..200` — `admin` only,
       newest-first bounded audit rows.
   - Catalogs: `GET /api/v1/marketplace/catalog.json` (no query or `channel=prod`) is the
     unchanged official signed `catalog-v1` containing active `prod` packages only.
     `GET /api/v1/marketplace/catalog.json?channel=beta|dev` returns a store-key-signed
     `catalog-v1` document (same schema, `store_id` and signature format) of active
     packages in that channel; invalid `channel` → 400 `invalid_channel`. Per-channel
     bytes/timestamps are cached in memory and rebuilt on publish/unpublish/channel
     changes, same `no-cache`/ETag semantics as today.
   - `deltas.json` and delta downloads stay **production-only** (S132 contract); delta
     uploads keep their existing rules; `dev`/`beta` clients fall back to full `.gpk`.
   - Public reads: public `/api/v1/marketplace/apps/{app_id}` lists active `prod`
     versions only; `/packages/...` downloads serve a package when it has ≥1 active
     channel (so channel catalog entries work); drafts/unpublished stay 404. Channel
     visibility is not confidentiality — document this.
4. **Release metadata is validated, stored per version, and never added to `catalog-v1`.**
   - `release_notes`: plain text, ≤ 4000 UTF-8 bytes, no control chars except `\n`/`\t`
     (trimmed; rendered as text by clients, never HTML).
   - `categories`: ≤ 8 unique slugs matching `^[a-z0-9][a-z0-9-]{0,23}$`.
   - Upload (`POST /api/v1/marketplace/packages` multipart) accepts optional form fields
     `release_notes` and `categories` (comma-separated slugs); validation runs before
     storage (400 `invalid_metadata`) and duplicate uploads do not overwrite metadata.
   - `PUT /api/v1/marketplace/packages/{app_id}/{version}/metadata` (owner/admin) with
     JSON `{release_notes?, categories?}` updates metadata and appends a
     `metadata_update` audit row; same validation; idempotent.
   - `GET /api/v1/marketplace/packages/{app_id}/{version}` and list responses include
     `release_notes`, `categories`, `channels` (additive); public app detail for prod
     versions may include `publisher_name`, `release_notes`, `categories` (additive).
5. **BFF session + publisher page (`playos-cloud` web BFF, `playos-foundation` UI).**
   - Session gains `AccessToken`, `RefreshToken`, `AccessExp` (from the existing token
     response; in-memory only, never serialized to the browser or logs); a helper refreshes
     an expired access token once via `grant_type=refresh_token` (public `playos-web`
     client, no secret) and updates the session; on failure the session is cleared and the
     API returns 401.
   - `idClaims` also parses realm roles (`realm_access.roles` and top-level `roles`);
     session stores roles for UI checks (admin gating still re-checked server-side by
     accountd on every call).
   - BFF routes (all same-origin on `auth.playos.dev`):
     - `GET /publisher` (and `/publisher/`) serves `publisher.html` from `SiteDir`
       (same-origin; `auth.playos.dev/publisher` is the canonical UI URL).
     - `GET /publisher/api/me` — session-required; returns `{ok, username, roles,
       application, role}` by calling accountd `GET /api/v1/publisher/application` with
       the session access token.
     - `POST /publisher/api/apply` — session-required, same-origin (Origin/Sec-Fetch-Site
       check) proxy to accountd `POST /api/v1/publisher/applications`.
     - `GET /publisher/api/admin/applications` — session + `admin` role proxy to accountd
       admin list; `POST /publisher/api/admin/applications/{id}/approve|reject` — session
       + `admin` role proxy (defense-in-depth; accountd re-checks admin from the bearer
       token). Non-admin calls → 403.
     - Unauthenticated JSON calls → 401 `auth_required`; JSON errors mirror accountd codes.
   - `playos-foundation/site/publish.html`: PlayOS-themed page (Foundation style tokens /
     auth.css) with signed-out state (Sign in via `/auth/login?next=/publisher`), player
     application form + status (pending / rejected with reason / re-apply), publisher
     welcome state (`playos auth login` + `playos publish` quick start), and an admin
     section (pending list + Approve / Reject) visible only for admins. Uses textContent
     for all response data; no inline scripts/handlers; `assets/auth.js` untouched.
   - `playos-foundation/site/index.html` publishers section links “Become a publisher” to
     `https://auth.playos.dev/publisher`; footer/nav unchanged otherwise.
6. **Keycloak / identity / env alignment.**
   - Add `playos-cli` to `identity/realm/playos-realm.json` (as in Decision 2), re-render,
     update `tests/identity` expectations, apply user-preservingly and confirm
     `check-drift.sh` clean.
   - `PLAYOS_ALLOWED_CLIENTS` (accountd): add `playos-web,playos-cli` (keep
     `playos-device`) in `.env.example`, compose default and VPS `.env`.
   - `PLAYOS_MARKETPLACE_CLIENTS`: default becomes
     `playos-web,playos-publisher,playos-cli` (`internal/config`, compose, `.env.example`,
     VPS `.env`, docs/OpenAPI text).
   - `playos-accountd` service account keeps least privilege: extend
     `scripts/apply-secrets.sh` with the minimum realm-management role needed for realm
     role grants (verify in local Keycloak; expected `manage-users` + `view-users` to
     suffice for `/role-mappings`, add `view-realm` only if role lookup requires it) and
     document it in `docs/identity-selfhost.md`/`security-hardening.md`.
   - Caddy needs no change (auth host default → BFF; `/api/*` → accountd already covers
     `/api/v1/publisher/*`). If a BFF route is added under `/api/*`, it will be misrouted —
     see Gotchas.
7. **CLI publish integration (`playos-tools`).**
   - Token resolution order for hosted `playos publish`: explicit `--token` >
     `PLAYOS_MARKETPLACE_TOKEN` > cached `playos auth` access token (refreshed once if
     needed). A missing token fails with `auth_required` and a hint to run
     `playos auth login` or pass `--token`.
   - New flags: `--channel dev|beta|prod` (repeatable; default `prod` when publishing;
     with `--no-publish` it is rejected/ignored as a draft), `--release-notes-file FILE`
     (≤ 4000 bytes; sent as multipart field), `--category SLUG` (repeatable, ≤ 8; sent
     comma-separated). `--no-publish` still uploads a draft only. `--token` and all
     existing flags/output fields stay backwards compatible; JSON result gains
     `channels`, `release_notes`, `categories` when present.
   - `playos publish` uploads, then for each requested channel calls the channel publish
     endpoint (`prod` may use the legacy `/publish`); delta auto-upload stays based on the
     prod catalog. Existing static-store `playos publish <dir>` path is unchanged except
     the new optional metadata flags (stored in the static catalog? no — static store
     path ignores metadata unless already supported; document).
8. **Compatibility, security and scope invariants.**
   - No change to `catalog-v1` schema/signing, `.gpk`/GPK1, the device store worker,
     shell Store UI, libplayos, init, compositor, kernel or images.
   - Every write path enforces JWKS/role/ownership server-side; admin endpoints require
     the `admin` realm role; player tokens never reach publisher/admin routes.
   - No payments, moderation, ratings, editor/screenshot media, multi-user organization
     teams, channel catalogs in the device UI (test devices opt in with an explicit
     `catalog_url` `?channel=beta|dev` source), or delta channel indexes in v1.
9. **Deployment is operator-gated.** Implement and prove locally first (`test-public-local`
   rehearsal + unit tests); apply realm/client/env changes, build `accountd`, `web`,
   `marketplaced`, run migrations and execute live smoke/audit in S126-T6 only after
   explicit go-ahead; record rollback (previous commits + `docker compose up -d`).

---

## Design

```text
player (playos-web token / BFF session)
  → POST /api/v1/publisher/applications (accountd; or BFF /publisher/api/apply)
  → pending  ── admin (realm role admin; BFF /publisher admin UI or bearer API)
                 list / approve → accountd grants Keycloak realm role `publisher`
                                 (audited: publisher_application_events) → approved

publisher: playos auth login (device grant, client playos-cli) → 0600 token cache
           playos publish --store https://store.playos.dev [--channel dev|beta|prod]
                         [--release-notes-file ...] [--category ...] app.gpk
  → marketplaced: upload (draft) → publish to channels (package_channels, marketplace_audit)
  → signed catalog.json (prod, official) / catalog.json?channel=beta|dev (opt-in)
  → device Store (prod only) / web portal / explicit channel source on test devices
```

### DB / API summary

| Plane | Change |
|---|---|
| `playos_accounts` | `publisher_applications`, `publisher_application_events` (migration 0002) |
| `playos_marketplace` | `packages.release_notes/categories`, `package_channels`, `marketplace_audit` (migration 0003 + prod backfill) |
| marketplaced API | channel publish/unpublish/list, `catalog.json?channel=dev|beta`, metadata PUT + upload fields, DTO `channels/release_notes/categories`, admin audit list |
| accountd API | `/api/v1/publisher/application`, `/applications`, `/applications/{id}/approve|reject` (admin) |
| BFF | session access/refresh token + roles, `/publisher`, `/publisher/api/{me,apply,admin/...}` |
| Foundation | `site/publish.html`, publishers link to `https://auth.playos.dev/publisher` |
| Keycloak | `playos-cli` public device-grant client + claims; accountd role-grant permission; env client lists |
| CLI | `playos auth login|status|logout`; `playos publish --channel/--release-notes-file/--category`; cached token resolution |

### Validation/limits quick table

| Field | Limit / rule |
|---|---|
| `publisher_name` | 2–80 chars, no control chars |
| `website` | optional `https://` URL ≤ 200 chars |
| `reason` | 10–1000 chars, no control chars |
| `reject_reason` | ≤ 500 chars |
| `release_notes` | ≤ 4000 UTF-8 bytes, `\n`/`\t` only; trimmed |
| `categories` | ≤ 8 unique `^[a-z0-9][a-z0-9-]{0,23}$` |
| channels | exactly `dev`, `beta`, `prod` |
| list/audit `limit` | 1–100 (applications), 1–200 (audit) |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | Migration 0003 (channels, metadata, audit, prod backfill); channel endpoints + catalog `?channel=` + admin audit; metadata upload/PUT validation; DTO fields; embeds/OpenAPI/docs; Go tests (channels/prod invariants/ownership/negatives) |
| `playos-cloud` | accountd publisher applications + approval/role grant + audit + migrations + role parsing + tests; BFF access/refresh token + roles + `/publisher` page/proxy routes + CSRF/tests; realm `playos-cli` client + scripts/env/compose/docs; publisher smoke/audit/local-rehearsal additions |
| `playos-foundation` | `site/publish.html` (sign-in/apply/status/publisher/admin UI; Foundation theme) and publisher link on `index.html`; `check-public-auth.sh` stays green |
| `playos-tools` | `playos auth login/status/logout` (device grant, 0600 cache, refresh/revoke, `--json`), `playos publish` cached-token + `--channel/--release-notes-file/--category`, tests, docs/checker |
| `playos-spec` | `marketplace.md` §7.1/§7.2 + publisher onboarding/channels/metadata contract text, `store-tooling.md`, `identity-backbone.md`/`cloud-services.md` as needed, close-out Result |
| `playos-refdistro` | Close-out only: pins (`PLAYOS_SPEC_COMMIT`, `PLAYOS_CLOUD_COMMIT`, `PLAYOS_MARKETPLACE_COMMIT`, `PLAYOS_TOOLS_COMMIT`) |
| `playos-memorymap` | Close-out: `STATUS.md`/pins/parked checks |

No change to `playos-init`, `playos-compositor`, `playos-shell`, `playos-runtime`,
`playos-platform-api`, `playos-samples`, the store worker, `catalog-v1`, `.gpk`, or any
image defconfig.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S126-T1 | Lock the contract in spec docs + OpenAPI: marketplace.md (publisher onboarding, channels, metadata), store-tooling.md (CLI auth + publish flags), identity docs (playos-cli/accountd clients), `api/marketplace-v1.yaml` schemas/paths, realm/env plan | `playos-spec`, `playos-marketplace` | done |
| S126-T2 | Implement marketplaced channels + metadata: migration 0003 + prod backfill, `package_channels`/audit repository methods (Postgres + memory), channel publish/unpublish/list + prod-only `catalog.json` + signed `?channel=` catalogs, metadata upload/PUT validation, DTO fields, admin audit list, Go tests (incl. legacy S117/S132/S133 invariants) | `playos-marketplace` | done |
| S126-T3 | Implement accountd publisher applications/approval: migration 0002, storage/validation/rate/audit, role parsing in `internal/auth`, `playos-accountd` Keycloak realm-role grant (least privilege + `apply-secrets.sh`), `/api/v1/publisher/*` endpoints + admin checks + tests; realm `playos-cli` client/mappers/render; env client lists (`PLAYOS_ALLOWED_CLIENTS`, `PLAYOS_MARKETPLACE_CLIENTS`) in compose/example/scripts/tests | `playos-cloud` | done |
| S126-T4 | Implement BFF session access/refresh token + roles and `/publisher` + `/publisher/api/*` proxy (me/apply/admin; same-origin CSRF check; redaction) with tests; Foundation `publish.html` + playos.dev publisher link; `check-public-auth.sh` green | `playos-cloud`, `playos-foundation` | done |
| S126-T5 | Implement CLI: `playos auth login/status/logout` (device grant, 0600 cache, refresh/revoke, JSON), `playos publish` cached token resolution + `--channel/--release-notes-file/--category`, deltas prod-only behavior, unit tests + docs/checker/AGENTS updates | `playos-tools` | done |
| S126-T6 | Verify end-to-end and (operator-gated) deploy: local `test-public-local.sh` rehearsal (apply → approve → publisher token → draft → channel catalogs → prod-only device catalog; permission negatives; CLI fixture), realm apply/drift, rebuild/redeploy `accountd`/`web`/`marketplaced` + VPS env/migrations, live smoke/audit/evidence and parked checks; docs/security audit updates | `playos-marketplace`, `playos-cloud`, `playos-tools` | done |
| S126-T7 | Close-out: Result write-up, pins, roadmap/STATUS/MODULES, `check-sprints.sh` + `mdbook build` + `check-map.sh` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. A signed-in PlayOSUniverse player can submit a publisher application through the web UI
   (`https://auth.playos.dev/publisher` or `POST /api/v1/publisher/applications`) and sees
   its pending status; a pending application cannot be duplicated (409); an admin-role
   session sees pending applications, approves one, and the applicant's account receives
   the Keycloak `publisher` realm role; reject records a reason; the admin-only endpoints
   return 403/401 for player/anonymous callers; every submit/approve/reject/grant-failure
   is in `publisher_application_events`.
2. `playos auth login` completes the device flow with the public `playos-cli` client,
   writes `$XDG_CONFIG_HOME/playos/auth.json` (or fallback) with mode `0600` in a `0700`
   directory, and `playos auth status --json` / `logout` report bounded metadata with no
   token ever printed; expired access tokens refresh once; missing/expired auth fails
   with `auth_required`; a `publisher`-role `playos-cli` token is accepted by
   marketplaced and `--token` continues to work.
3. A package uploaded as draft stays out of every catalog; `playos publish --channel
   beta` (or `POST .../channels/beta/publish`) makes it appear in the signed
   `catalog.json?channel=beta` and not in the official `catalog.json`; promoting to `prod`
   makes it appear in the official catalog; demoting removes it from that channel; an
   invalid channel is rejected; channel changes are audited; `(app_id, version)` bytes
   remain immutable and existing publish/unpublish/S117/S132 tests stay green.
4. `GET /api/v1/marketplace/catalog.json` remains a valid store-key-signed `catalog-v1`
   document with the same schema/canonicalization and contains only active `prod`
   packages; `catalog.json?channel=dev|beta` verifies with the store public key with the
   same schema; `deltas.json` stays prod-only; public app detail lists prod versions only
   and `/packages/...` serves active-channel packages.
5. Release metadata: `--release-notes-file` / `--category` / multipart fields /
   `PUT .../metadata` validate limits/slugs and reject unsafe input; notes and categories
   are returned on authenticated package/app DTOs and never added to `catalog-v1`.
6. Keycloak realm template/rendered include `playos-cli` with device grant + tenant/roles
   mappers; `PLAYOS_ALLOWED_CLIENTS` and `PLAYOS_MARKETPLACE_CLIENTS` are updated in
   example/compose/tests/VPS docs; accountd has only the minimum realm-management role
   needed for role grants; `check-drift.sh`/realm tests pass.
7. BFF holds access/refresh tokens only in memory; `/publisher/api/admin/*` is admin-only
   (403 otherwise) and rejects cross-origin POSTs; no token appears in BFF responses/logs;
   Foundation `publish.html` is themed, accessible (labels/keyboard), and does not render
   untrusted data as HTML; `check-public-auth.sh` passes.
8. Local end-to-end rehearsal (`identity/scripts/test-public-local.sh` extended) proves
   account → apply → approve → role grant → `playos-cli` token → upload/draft →
   `beta`/`prod` channel catalogs → prod-only official catalog + permission negatives;
   Go tests/vet, CLI tests, doc checker, `tools/check-sprints.sh` and `mdbook build` pass.
9. VPS deploy (operator-gated) applied with evidence: realm client/roles applied, env
   updated, `accountd`/`web`/`marketplaced` rebuilt + migrations run, existing
   `marketplace-smoke.sh`/`public-smoke.sh`/`security-audit.sh` green (plus new
   publisher/channel smoke checks); live sign-in/apply/approve/publish/channel check or
   parked manual steps recorded in `playos-memorymap/STATUS.md`.
10. Spec Result filled; `SUMMARY.md`/roadmap/status/pins updated; `check-sprints.sh`,
    `mdbook build`, `check-map.sh` run with results recorded.

---

## Test Strategy

- **Host / Go tests:** marketplaced (channel publish/unpublish/list, prod-only catalog
  bytes/signature unchanged, signed beta/dev catalogs, legacy publish/unpublish, metadata
  validation/PUT, ownership/admin/role negatives, audit rows, migration backfill on
  Postgres if available); accountd (application validation/duplicates/re-apply, admin
  approve/reject, fake Keycloak admin role-grant success/failure rollback, role parsing,
  audit events); BFF (access/refresh token flow with mock OIDC, roles from ID token,
  `/publisher/api/*` session/admin/CSRF/redaction tests); CLI (`playos auth` device-flow
  fake server, 0600 cache, refresh/logout, publish token precedence/`--channel`/metadata
  payloads, JSON envelopes).
- **Fixture / local Docker+Keycloak:** extend `identity/scripts/test-public-local.sh` with
  a disposable publisher account → BFF/admin application approval (role grant) → CLI
  token fixture or real device-flow automation → upload/draft → beta/prod catalogs →
  prod-only official catalog and permission negatives; realm render/drift checks.
- **VPS (operator-gated S126-T6):** apply realm/client/env changes, deploy images +
  migrations, run extended `marketplace-smoke.sh`/`security-audit.sh`/`public-smoke.sh`,
  and verify one real apply → approve → `playos auth login` → publish → beta/prod channel
  catalog cycle (or record precisely parked operator/manual steps).
- **QEMU / ROG Ally:** none — no image, device protocol or runtime change; device Store
  continues reading the official prod catalog unchanged.

---

## Risks

| Risk | Mitigation |
|---|---|
| Breaking device catalogs with channel/metadata fields | `catalog-v1` schema/signature untouched; channel catalogs are item-selection variants; metadata lives in API DTOs; regression tests on prod catalog bytes/signature and device-facing endpoints |
| Privilege escalation / weak approval | Server-side role checks on every route (`admin` on approvals, `publisher` on writes), owner checks, Keycloak role grant only after admin approval, audit events, negative tests, no auto-grant on sign-up |
| Token leakage in BFF/CLI/CI | Tokens stay in memory/session (never rendered/logged); CLI cache 0600 in 0700 dir with atomic writes; `--json`/status redaction; revoke logout; tests scan outputs |
| Client/claim mismatch (`playos-cli`, `tenant`, roles) | Explicit realm client spec + mappers, allowed-client env updates in all copies, accountd role parsing tests, realm tests/drift check + local rehearsal before VPS |
| BFF route misrouted by Caddy `/api/*` → accountd | Browser BFF endpoints live under `/publisher/api/*`; Caddy unchanged; test URLs explicitly |
| Legacy publish/unpublish/S132 delta behavior regressions | Keep legacy endpoints defaulting to `prod`, backfill prod rows, keep `deltas.json` prod-only; run full existing suites in every task |
| Keycloak admin permission gap for role grant | Verify realm role mapping call against local Keycloak in T3; add only the minimum realm-management role in `apply-secrets.sh`, document it; fail approval cleanly (pending + audited) if grant fails |
| Channel visibility mistaken for DRM | Document explicitly: only drafts/unpublished are private; beta/dev packages remain downloadable by URL; v1 free content has no DRM |
| VPS deployment coupling | Local rehearsal + unit tests prove logic first; deploy is an operator-gated final task with documented rollback and parked checks |
| Postgres migration/backfill regressions | Idempotent embedded migrations + backfill, memory repository parity tests, migration tests where Postgres is available, backup/restore docs unchanged |

---

## Result

**Closed:** 2026-12-30 — see `playos-memorymap/STATUS.md` and the live VPS evidence below.

### Implemented

- **`playos-marketplace` (`5b7b863`)** — migration `0003_release_channels.sql`
  (`package_channels` dev/beta/prod with prod backfill, `release_notes`, `categories`,
  `marketplace_audit`), channel publish/unpublish/list + admin audit endpoints, signed
  per-channel catalogs (`catalog.json?channel=beta|dev`, official catalog stays prod-only;
  invalid channel → 400 `invalid_channel`), metadata validation + `PUT .../metadata` +
  upload fields, DTO fields, OpenAPI and tests.
- **`playos-cloud` (`e4564f0`, `20f0dd5`)** — accountd publisher applications/approval
  (`internal/publisher`, migration `0002_publisher_applications.sql`,
  `/api/v1/publisher/*`, admin list/approve/reject, Keycloak realm-role grant via the
  `playos-accountd` service account with `kc-admin-api` client scope and `view-realm`,
  append-only `publisher_application_events`); BFF in-memory access/refresh tokens +
  realm roles and `/publisher`, `/publisher/api/{me,apply,admin/*}` proxy with same-origin
  CSRF checks; public `playos-cli` device-grant client (no PKCE), `playos-cli` in the realm
  template/rendered client-role map; `apply-secrets.sh` creates/normalizes `playos-cli`
  user-preservingly; client env defaults; contract/smoke/audit/local-rehearsal updates.
- **`playos-foundation` (`b9400ea`)** — PlayOS-themed `site/publish.html` +
  `assets/publisher.js` + `assets/publish.css` (signed-out/sign-in, application form and
  status, publisher quick start, admin approval queue) and the `index.html` "Become a
  publisher" link to `https://auth.playos.dev/publisher`.
- **`playos-tools` (`57d3a9c`)** — `playos auth login|status|logout` (OAuth 2.0 device
  grant, atomic `0600` cache in a `0700` dir, token redaction, refresh, revoke),
  `playos publish` cached-token resolution and `--channel`/`--release-notes-file`/
  `--category`, multipart metadata fields, channel catalog URLs; tests and docs.
- **`playos-spec` (`f71b1f6` + close-out)** — contract text in `marketplace.md`,
  `store-tooling.md`, `identity-backbone.md` (§9 onboarding) and `cloud-services.md`.

### Evidence

- **Host:** `playos-cloud` go test/vet and `playos-marketplace` go test/vet green;
  SDK tests **153/153**; `check-sdk-docs.sh` **529/0**; `security-audit.sh --static`
  0 failures/0 warnings; `test-public-config.sh` OK; contract tests **20/20** (2 skipped:
  second tenant + broker callback); `check-public-auth.sh` OK; `check-sprints.sh`
  147/0; `mdbook build` OK.
- **Local disposable public-stack rehearsal (`identity/scripts/test-public-local.sh`)
  PASS** — apply → admin approve (role grant) → `playos auth login` device flow with
  `playos-cli` (0600 cache) → `playos publish --channel beta` with release notes/category
  → signed beta catalog contains the package while the official prod catalog stays
  empty → promote to prod → official catalog contains it → channel unpublish removes
  beta while prod remains → logout/`auth_required`; `marketplace_audit` has 2
  `channel_publish` + 1 `channel_unpublish` rows and `publisher_application_events` has
  `submitted,approved`.
- **Live VPS (`2.31.11.15`, 2026-12-30):** PostgreSQL + restic backup taken
  (`20261230T224741Z`); pulled cloud `e4564f0`/`20f0dd5`, marketplace `5b7b863`,
  foundation `b9400ea`; `.env` client lists updated; `apply-secrets.sh` applied the realm
  user-preservingly (created `playos-cli`, added `kc-admin-api` + `view-realm` to
  accountd, normalized `playos-cli` redirect/web origins); `accountd`, `web`,
  `marketplaced` rebuilt and healthy (migrations ran); `check-drift.sh` clean;
  `public-smoke.sh` OK (`/publisher` 200, `/api/v1/publisher/application` 401);
  `marketplace-smoke.sh` OK (official catalog 46 items, `?channel=beta|dev` signed 0
  items, invalid channel 400, admin audit 401); `security-audit.sh` **0 failures /
  4 warnings** (host packages upgradable, Keycloak writable-rootfs exception, SMTP and
  offsite restic operator actions — pre-existing).
- **Rollback:** previous commits (`cloud 405a8c7`, `marketplace 3bcbacf`,
  `foundation 2afe9f4`) plus `docker compose up -d --build`; DB dumps from
  `20261230T224741Z`; `.env.bak-s126` retained on the VPS.

### Parked checks

- Live production walkthrough with a real PlayOSUniverse account on the VPS (player
  applies at `https://auth.playos.dev/publisher` → admin approves → `playos auth login`
  → `playos publish --channel beta|prod`): covered end-to-end in the disposable local
  public-stack rehearsal and CLI/Go tests; live smoke/drift/audit verify the routes,
  client and catalogs without mutating production content.
- VPS publisher-page visual pass (headless/static checks and local rehearsal cover the
  page markup and assets; no browser screenshot on production).
- `playos accountd` live registration/account-creation path unchanged and not re-tested
  on the VPS beyond the client-credentials contract check.
