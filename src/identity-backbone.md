# Part XVI — Identity Backbone (OIDC / Keycloak reference)

> **Status:** v1 draft — spec-first. Defines the **OIDC contracts** for the
> single identity backbone that serves the PlayOS website, PlayOSUniverse
> (device accounts), and future publisher tooling. **Keycloak is the reference
> deployment**, not the product contract — the OIDC shapes below are what the
> platform depends on, and the reference may be swapped as long as they hold.
> Implementation lives in `playos-cloud` (self-hostable, multi-tenant).

## 1. Purpose

One identity system, three consumers:

| Consumer | Client | Grant |
|---|---|---|
| Website SignUp/SignIn (Sprint 26) | `playos-web` | Authorization code + PKCE (public client) |
| PlayOS device linking (Sprint 25) | `playos-device` | OAuth2 device authorization grant |
| SDK CLI publishing (Sprint 126) | `playos-cli` | OAuth2 device authorization grant (public client) |
| Publisher/SDK tooling (machine-to-machine) | `playos-publisher` | Client credentials |
| Account service admin (Sprint 25/126) | `playos-accountd` | Client credentials (least-privilege realm-management service account) |

## 2. Realm and roles

- Single realm: **`playos`** (the reference deployment; realm-per-tenant is the
  documented scaling path).
- Realm roles: **`admin`**, **`player`**, **`publisher`**, **`earlybird`**.
  - `player` — base role for every self-registration and social login.
  - `earlybird` — default for every new self-registration and social login via
    the realm default group `earlybird` (which maps the realm role `earlybird`,
    Sprint 176): while PlayOSUniverse is not open, Early Bird accounts are parked
    on the `/welcome` coming-soon page and refused by the BFF/account services
    (`403 earlybird`) and the Store pre-launch gate; `admin` and `publisher` are
    capability roles and bypass the gate. Removing `earlybird` from the user
    (or removing them from the default group) opens the account.
  - `publisher` — granted only after admin approval of a publisher
    application (Sprint 126, §9); never self-assigned.
  - `admin` — bootstrapped out-of-band; never self-assignable.
- Role claims: access tokens carry a `roles` claim (realm roles) so platform
  services authorize without extra calls.

## 3. Registration policy

- **Self-registration creates `player` + `earlybird` only.** No path from a
  public form to `admin` or `publisher`. Early Bird accounts have no account
  features until the role is removed (Sprint 176); they see the welcome /
  coming-soon page after sign-in.
- **Social login auto-provisions `player` + `earlybird`** on first sign-in.
- **Account linking by email:** signing in with a second IdP that asserts the
  same verified email merges into the existing account (reference: Keycloak
  identity-provider linking). Unverified-email IdPs must not auto-merge.
  The reference enables auto-link (`trustEmail`) for a provider only after a
  negative test proves a matching email with `email_verified=false` is refused;
  otherwise that provider uses explicit account linking. GitHub must supply a
  verified primary email; missing/unverified email never auto-links.

## 4. Identity providers (v1)

| Provider | Status |
|---|---|
| Email + password | Base, always enabled |
| Google | Enabled |
| GitHub | Enabled |
| Discord | **Post-v1 — no built-in Keycloak provider; enabled only with a pinned maintained provider** |
| Facebook | **Post-v1 — enabled when app review is approved** |

Each social provider is brokered through the reference (Keycloak identity
provider), with scopes limited to `openid profile email`.

## 5. Token contracts

- ID token and access token are JWTs with: `sub` (stable account id),
  `email`, `email_verified`, `preferred_username`, `roles`, `tenant`.
  The reference realm emits `tenant=playos`; per-tenant realms emit their own
  tenant value. Both tokens for both clients must carry the full claim set.
- **Device authorization grant** (for `playos-device` and `playos-cli`)
  follows RFC 8628:
  `device_code`, `user_code` (short, e.g. `ABCD-EFGH`), `verification_uri`,
  `verification_uri_complete`, `interval` (≥ 5 s), `expires_in`.
- Refresh tokens are long-lived and revocable; the on-device daemon
  (Sprint 25) stores them sealed, per Part XV §3.

## 6. Tenancy and self-hosting

- v1 reference: the `playos` realm is the default tenant and emits
  `tenant=playos` in its tokens.
- Multi-tenant isolation from day one is **realm-per-tenant**: each tenant
  realm carries its own realm name and `tenant` claim value; `playos-cloud`
  data is tenant-scoped. The self-host guide documents the realm copy/rename
  procedure. Do not use an unassigned user attribute for `tenant`.
- Deployment: docker-compose (Keycloak + PostgreSQL) behind an HTTPS reverse
  proxy (Caddy or nginx); all secrets via environment, never in the repo.
- LAN/offline test deployment is supported: the same stack can render a private
  LAN hostname with a local CA and no internet exposure; email/password, PKCE
  and device grant work on the LAN, while live social-provider login requires an
  internet-visible HTTPS callback (temporary tunnel or public test domain).
- Realm configuration is **code**: the realm export lives in `playos-cloud`
  and is applied by CI; drift between the export and a live realm is a test
  failure. Secret values are injected at apply time and masked in the drift
  comparison; committed realm files contain no secrets.

## 7. Integration rules

1. Sprint 25 (PlayOSUniverse P1) uses the `playos-device` client and the
   device grant; its daemon is a *consumer* of this backbone, not an owner of
   credentials.
2. Sprint 26 (website) uses the `playos-web` client: social buttons redirect
   through the backbone; email/password is the fallback; the forms never see
   tokens, only the redirect.
3. No service other than the backbone stores passwords; the backbone itself
   never logs them.
4. IdP callbacks require HTTPS except on localhost.
5. Sprint 126: the SDK CLI uses `playos-cli` (public device grant) with
   `preferred_username`, `email`, `email_verified`, `tenant` and `roles`
   claims identical to `playos-web`; `playos-cli` is listed in accountd's
   `PLAYOS_ALLOWED_CLIENTS` and marketplaced's `PLAYOS_MARKETPLACE_CLIENTS`.

## 8. Out of scope (v1)

- Payments/billing, MFA (TOTP later), passkeys (later), custom admin UI,
  SCIM provisioning, federation protocols beyond OIDC/OAuth2.

## 9. Publisher onboarding (Sprint 126)

Publisher access is self-service to apply and admin-approved to grant:

- **Application (`accountd`, Postgres `playos_accounts`):** migration
  `0002_publisher_applications.sql` adds `publisher_applications` (pending,
  approved, rejected; one pending row per tenant+subject) and the append-only
  `publisher_application_events` audit trail (`submitted`, `approved`,
  `rejected`, `role_grant_failed`).
- **Endpoints (`https://auth.playos.dev/api/v1/publisher/...`, Bearer token
  validated by accountd's existing validator with realm-role parsing):**
  - `GET /application` — caller's `role` (`publisher`/`none`) and latest
    application (any authenticated player).
  - `POST /applications` — submit `{publisher_name (2–80), website? (https,
    ≤ 200), reason (10–1000)}`; 409 `application_pending` /
    `already_publisher`, 400 `invalid_request`.
  - `GET /applications?status=&limit=` — `admin` only, newest first.
  - `POST /applications/{id}/approve` — `admin` only; grants the Keycloak
    realm role `publisher` to the applicant via the `playos-accountd` service
    account, then marks the application approved (audited); idempotent for
    approved rows; `502 role_grant_failed` leaves it pending and audited.
  - `POST /applications/{id}/reject` — `admin` only, optional `{"reason"}`
    (≤ 500 chars).
- **BFF browser surface (`auth.playos.dev`, `playos-cloud` `internal/web`,
  UI from `playos-foundation/site/publish.html`):** session now keeps
  `access_token`/`refresh_token` in memory only (never rendered/logged, one
  refresh on expiry) and parses realm roles from the ID token; routes
  `GET /publisher`, `GET /publisher/api/me`, `POST /publisher/api/apply`, and
  admin-only `GET /publisher/api/admin/applications` + `POST
  /publisher/api/admin/applications/{id}/approve|reject` (same-origin
  check; accountd re-checks the admin role). Caddy needs no change: `/api/*`
  already reaches accountd and the default auth-host handler reaches the BFF.
- **Eligibility:** any authenticated PlayOSUniverse account (`sub` present +
  allowed client + tenant); `email_verified` is not required (SMTP not live).
  Admin approval is the trust gate.
- **Service account permissions:** `playos-accountd` keeps least privilege
  (`manage-users`, `view-users`; `view-realm` is added only if role lookup
  requires it); it never gets `manage-realm`.
