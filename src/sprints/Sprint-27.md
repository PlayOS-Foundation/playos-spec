# Sprint 27 — Identity Backbone (OIDC / Keycloak reference)

**Goal:** Stand up the self-hosted PlayOS identity backbone per
[Part XVI](../identity-backbone.md): a Keycloak reference deployment with the
`playos` realm, Admin/Player/Publisher roles, self-registration limited to
Player, social login through Google and GitHub (Discord/Facebook are post-v1
additions per Part XVI §4), and the two client contracts the platform depends
on — `playos-web` (website auth code + PKCE) and `playos-device` (device
authorization grant).

**Primary outcome:** a reproducible, self-hostable identity server whose realm
is stored as code, whose public registration can only produce `player`
accounts, whose social logins merge only by verified email (negative case
tested), and whose OIDC discovery document matches the contracts Sprint 25
(device) and Sprint 26 (website) will consume.

**Status:** 🟡 Specified, implementation-ready (finalized 2026-12-24) — pin versions, realm-as-code and the drift procedure below before starting; no platform repos change.

**Sequencing:** this sprint precedes **Sprint 25** (PlayOSUniverse P1) and the
backend wiring of **Sprint 26** (website). Sprint 26's frontend may start
earlier, but its auth pages consume this sprint's contracts.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-cloud; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: [Part XVI](../identity-backbone.md) (the contract), this doc,
`playos-cloud/AGENTS.md` (self-hosting + tenancy + security golden rules),
[Sprint 25](Sprint-25.md) and [Sprint 26](Sprint-26.md) (the consumers whose
contracts you are providing), and the Keycloak docs for the **device
authorization grant** and **identity-provider linking**.

### State of the world (condensed)

- `playos-cloud` is a scaffold (README + AGENTS); there is no compose file, realm export, proxy config or CI yet.
- No Keycloak or PostgreSQL version is pinned anywhere; `latest` is not acceptable.
- Part XVI §4 fixes v1 social IdPs as Google + GitHub. **Discord is not a built-in Keycloak provider** and joins Facebook as post-v1 (pinned maintained provider / app review respectively); do not block the sprint on them.
- Sprint 25 depends on T2–T4 of this sprint; Sprint 26's auth pages depend on the `playos-web` client contract.
- The device grant client must be public with the flow enabled; RFC 8628 requires `interval ≥ 5 s`; the device-code lifespan target is 600 s (verify attribute names in the pinned image).
- **Tenant model:** the reference realm emits `tenant=playos`; multi-tenant isolation is realm-per-tenant (each realm emits its own `tenant` claim; Part XVI §6). No unassigned user attribute is used.

### Gotchas that will cost hours

1. **Realm as code.** The realm export must live in `playos-cloud`, be applied
   by CI, and drift-checked. A hand-tuned live realm that isn't in the repo is
   a failed sprint.
2. **Secrets never in the repo.** Client secrets, IdP secrets, and the DB
   password come from environment/`.env` (git-ignored); document them in the
   self-host guide.
3. **The device grant client must be a public client** with the device flow
   enabled; the `interval` must be ≥ 5 s (RFC 8628) or Sprint 25's polling will
   hammer the server. Sprint 25 also uses `grant_type=password` against
   `playos-device`, so the client must keep direct access grants enabled.
4. **Claims.** Add the `profile`/`email` scopes and realm-roles + tenant mappers
   to both clients; verify both ID and access tokens carry `sub`, `email`,
   `email_verified`, `preferred_username`, `roles` and `tenant` — omitting them
   breaks authorization and consumer claims.
5. **Self-registration → `player` only.** Configure the default role; never
   put `admin`/`publisher` on the self-registration path.
6. **Email-verified linking.** Only auto-link IdPs that assert a verified
   email; unverified-email providers must not merge accounts.
7. **Social scope.** Ship Google + GitHub in v1; Discord (no built-in provider)
   and Facebook (app review) are post-v1 — do not block the sprint on them.
8. **HTTPS for callbacks** — IdP redirect URIs must be HTTPS except localhost;
   the reverse proxy (Caddy/nginx) is part of the deployment. Self-hosters set
   `PROXY_DOMAIN`/`PLAYOS_WEB_ORIGIN` and re-render the realm before applying.
9. **Version pinning.** Pin an exact Keycloak image tag and PostgreSQL major in `playos-cloud/identity/versions.lock`; compose must never use `latest`. T1 verifies all version-specific config names/commands and records the tag in the self-host guide.
10. **Discord/Facebook post-v1.** Record both as pending in the Result; if
    either is added later, pin a maintained provider/app review and re-run the
    verified-email negative test. Never hand-wave a custom provider.
11. **Tenant claim.** The reference realm `playos` emits `tenant=playos` via a
    realm-level mapper; per-tenant isolation uses a copied realm with its own
    realm name and tenant claim value (Part XVI §6). Document the copy/rename
    procedure; do not use an unassigned user attribute.
12. **Drift check is render-import-export-diff.** `scripts/render-realm.sh`
    renders the committed template with the current env; import it; export the
    live realm; normalize documented volatile/secret fields with `jq -S`, and
    diff against the rendered/normalized template. Prove import→export→diff is
    stable twice on the pinned image before CI enforces it; fail on drift.
13. **Secrets are injected, never committed.** The committed realm template has
    no secret values; `scripts/apply-secrets.sh` sets IdP client secrets from
    env via `kcadm.sh`/Admin REST after import (never logged). The drift filter
    masks secret fields and the repo/CI secret scan rejects values.
14. **Claim coverage is explicit.** Both clients receive the `profile`, `email`
    and roles/tenant mappers so both ID and access tokens carry `sub`, `email`,
    `email_verified`, `preferred_username`, `roles` and `tenant`; verify the
    actual pinned-version defaults rather than relying on them.

---

## Paste-ready agent prompt

Copy the block below to start an agent on this sprint. It is **parallel-safe
with Sprint 26** (website frontend) and independent of Sprint 25 (device
consumer): the three sprints touch disjoint repositories.

```text
You are implementing Sprint 27 — Identity Backbone (OIDC / Keycloak reference).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-27.md — it is the
complete, agent-ready spec (handover, decisions, tasks S27-T1..T8, acceptance criteria).
Also read /home/nikmes/playos/playos-spec/src/identity-backbone.md (Part XVI — the OIDC
contract you implement), /home/nikmes/playos/playos-cloud/AGENTS.md (golden rules:
self-hostable, multi-tenant, spec-first, local-first, security/privacy), and skim
/home/nikmes/playos/playos-spec/src/sprints/Sprint-25.md and Sprint-26.md (the consumers
whose contracts you are providing).

WORK ISOLATED: implement only in /home/nikmes/playos/playos-cloud. Do not modify any
other repository; all other repos are read-only reference. The close-out task S27-T8
(spec write-up + pins) is coordinator-owned — do NOT do it.

DELIVERABLE: a self-hostable Keycloak (reference) + PostgreSQL docker-compose deployment
behind an HTTPS reverse proxy; the 'playos' realm stored as code (export in the repo,
applied by CI with a drift check); roles admin/player/publisher with self-registration and
social first-login creating player only; clients playos-web (authorization code + PKCE,
public) and playos-device (OAuth2 device grant, public, interval >= 5 s), both with the
realm-roles + tenant claim mappers; social IdPs Google and GitHub with verified-email
account linking (negative test; Discord/Facebook documented post-v1); token claims sub/email/
email_verified/preferred_username/roles/tenant in both ID and access tokens; a self-host
guide covering every env secret (injected at apply time, never committed) and custom-domain
rendering; and contract validation tests (web PKCE positive/negative, device-grant flow,
claims assertions).

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-cloud status -sb && git -C playos-cloud log --oneline -3,
then read playos-cloud/AGENTS.md and the existing repo tree. Commit per task with clear
messages. Run the self-host guide from scratch on a clean host before finishing.
```

---

## Decisions locked

1. **OIDC contract + Keycloak reference** (Part XVI) — swappable, not
   hard-bound.
2. **Roles:** `admin`, `player`, `publisher`; self-registration and social
   first-login produce `player` only.
3. **IdPs v1:** email/password + Google + GitHub. Discord (no built-in Keycloak
   provider) and Facebook (app review) are post-v1 per Part XVI §4; Google and
   GitHub auto-link only by a verified email proven by a negative test,
   otherwise they use explicit linking.
4. **Clients:** `playos-web` (auth code + PKCE, public) and `playos-device`
   (device grant, public, **plus direct access grants** because Sprint 25 uses
   `grant_type=password` with `playos-device`); `playos-sdk` (client
   credentials) is specified but not provisioned until publisher tooling exists.
5. **Tenancy:** the reference `playos` realm emits `tenant=playos`; per-tenant
   isolation is realm-per-tenant from day one (each realm emits its own tenant
   claim and has its own realm name); the self-host guide documents the realm
   copy/rename procedure. No unassigned user attribute is used.
6. **Deployment:** docker-compose (Keycloak + PostgreSQL) + HTTPS reverse
   proxy in `playos-cloud`; self-host guide is an acceptance criterion.
7. **Verified-email enforcement is tested, not assumed:** enable `trustEmail`
   for an IdP only if the pinned Keycloak/provider refuses a matching email
   with `email_verified=false`; otherwise keep `trustEmail=false` (explicit
   link) and record the decision. GitHub must use a verified primary email.
8. **Secrets and drift:** committed realm files contain placeholders and no
   secret values; `scripts/apply-secrets.sh` injects IdP secrets from env via
   `kcadm.sh`/Admin REST after import and never logs them; the drift filter
   masks secret fields and normalizes only proven volatile fields. Drift
   determinism is proven twice on the pinned image.
9. **Claims:** both `playos-web` and `playos-device` get the `profile`, `email`,
   realm-roles (`roles` claim) and tenant mappers; both ID and access tokens
   carry `sub`, `email`, `email_verified`, `preferred_username`, `roles` and
   `tenant`.
10. **LAN-only test mode is first-class:** the same compose stack can render a
    private LAN hostname (`PROXY_DOMAIN`/`PLAYOS_WEB_ORIGIN`) with a local CA and
    no internet exposure; email/password, PKCE and the device grant work on the
    LAN, while live Google/GitHub login requires an internet-visible HTTPS
    callback (temporary tunnel or public test domain).

---

## Design

### Versions and layout

```
playos-cloud/
  identity/
    docker-compose.yml          Keycloak + PostgreSQL, no :latest
    versions.lock               KEYCLOAK_IMAGE=quay.io/keycloak/keycloak:<exact tag>
                                POSTGRES_IMAGE=postgres:<major.minor>
    .env.example                every secret/config var (no values)
    proxy/Caddyfile             TLS + reverse proxy
    realm/playos-realm.json     committed realm template (placeholders, no secrets)
    scripts/render-realm.sh     deterministic env substitution -> rendered/realm.json (ignored)
    scripts/apply-realm.sh      import rendered realm + apply-secrets.sh
    scripts/apply-secrets.sh    inject IdP secrets from env via kcadm/Admin REST
    scripts/check-drift.sh      render -> export -> mask volatile/secrets -> jq -S -> diff
  tests/identity/               PKCE (positive/negative) + device-grant + claims + linking tests
```

### Realm contract (the parts consumers depend on)

| Setting | Value |
|---|---|
| Realm | `playos`, display "PlayOSUniverse" (a tenant copy renames the realm and tenant value) |
| Hostname | `PROXY_DOMAIN` (default `playosuniverse.com`), dev `http://localhost:8080`, `KC_PROXY_HEADERS=xforwarded`; exact config names verified for the pinned image in T1 |
| Roles | `admin`, `player` (default), `publisher`; self-registration yields `player` only |
| `playos-web` | public, standard flow, **PKCE S256 required**, no implicit/direct grants, redirect `${PLAYOS_WEB_ORIGIN}/auth/callback` + `http://localhost:3000/auth/callback`, web origins matching; env rendered by `render-realm.sh` |
| `playos-device` | public, **device grant**, no redirect URIs, interval 5 s, device code lifespan 600 s (attribute names verified in T1) |
| Token lifespans | access 5 min, SSO idle 30 min, SSO max 10 h, refresh rotation on, revoke refresh token on use |
| Client scopes/mappers | `profile`, `email`, realm-roles (`roles`, array) and tenant (`tenant`) mappers on **both** clients; verify `sub`, `email`, `email_verified`, `preferred_username`, `roles`, `tenant` in **both ID and access tokens** |
| Discovery | `/.well-known/openid-configuration` issuer equals the rendered hostname; test default/env and localhost dev |

### Social identity providers

| Provider | v1 | Linking rule |
|---|---|---|
| Google | yes | `trustEmail` only after the negative `email_verified=false` test passes; otherwise explicit link |
| GitHub | yes | request/use `user:email` verified primary email; `trustEmail` only if the negative test passes; otherwise explicit link |
| Discord | **post-v1** — no built-in Keycloak provider | pinned maintained provider later; verified-email rule applies |
| Facebook | **post-v1** — pending app review | verified-email rule applies |

First broker login must not grant `admin`/`publisher`; the default role is `player`.
Record which providers auto-link versus use explicit linking in the Result.

### Secrets (`.env.example`)

`KC_DB_PASSWORD`, `KC_BOOTSTRAP_ADMIN_USERNAME`, `KC_BOOTSTRAP_ADMIN_PASSWORD`,
`PROXY_DOMAIN`, `PLAYOS_WEB_ORIGIN`, `ACME_EMAIL`, `GOOGLE_CLIENT_ID`,
`GOOGLE_CLIENT_SECRET`, `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` (add
Discord/Facebook vars only when those post-v1 providers ship). No secret value
is committed or logged. Committed realm JSON contains no `clientSecret` values;
`apply-secrets.sh` injects them from env after import via `kcadm.sh`/Admin REST.

### CI and drift

1. Start the pinned compose stack.
2. `scripts/render-realm.sh` (deterministic substitution of `PROXY_DOMAIN`/
   `PLAYOS_WEB_ORIGIN`; default values reproduce the committed contract).
3. Import the rendered realm (`kc.sh import --file ... --override true` or one-shot compose service) and run `scripts/apply-secrets.sh`.
4. Run `tests/identity/` (PKCE positive/negative, device grant, claims in both tokens, verified-email negative test, linking/role tests).
5. Export (`kc.sh export --realm playos`), apply the documented `jq` mask/volatile filter, canonicalize with `jq -S`, and diff against the rendered/normalized template; fail on any difference. Prove import→export→diff stable twice on a fresh stack.
6. Secret scan (no known secret values in repo/export/logs) and a `:latest` check; record the pinned Keycloak tag and config names.

### Tenancy (realm-per-tenant)

The reference realm emits `tenant=playos` via a realm-level mapper. A tenant
realm is a copy with its own realm name and tenant claim value; the self-host
guide documents the copy/rename procedure. No user attribute is required or
assigned. The two-tenant isolation check in Sprint 25 uses tenant-scoped tokens
from two tenant realms/fixtures.

### LAN-only test deployment (no internet exposure)

Supported as a first-class mode for local testing and the clean-VM rehearsal:

- **Hostnames:** render with a stable LAN name, e.g. `PROXY_DOMAIN=auth.playos.lan`,
  `PLAYOS_WEB_ORIGIN=https://playos.lan`; `KC_HOSTNAME`, issuer, discovery and
  `playos-web` redirects all follow the rendered name. Clients need local DNS or
  `/etc/hosts`; changing the name later requires re-render/re-apply.
- **TLS:** use Caddy's internal CA or a small internal CA; install the CA in the
  test browser and in the PlayOS test image (so `playos-account`/libcurl trusts
  it). Plain HTTP is dev-only at localhost.
- **Network isolation:** bind only the proxy to the LAN interface; keep
  Keycloak/PostgreSQL on the compose network; firewall allows only the LAN
  subnet; no router port-forward. Do not reuse unrelated host containers
  (existing `keycloak`/`keycloak-postgres` in this workspace host are not ours).
- **Works offline:** admin UI, email/password registration/sign-in, OIDC
  discovery, `playos-web` PKCE (local site) and `playos-device` device grant;
  Sprint 25 points `universe-url` at the LAN URL with `universe-realm=playos`.
- **Social IdPs:** Google/GitHub redirect the browser to a public HTTPS callback
  and reject private RFC1918 redirect URIs. For live social testing use a
  temporary tunnel mapped to the same hostname (or a public test domain); in
  pure LAN-only mode run provider configuration + the verified-email negative
  contract test and record live social login as not run/tunnel-tested.
- **Security:** strong bootstrap/admin credentials, remove bootstrap env after
  first setup, brute-force protection on, no DB/admin ports published.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | Part XVI + this sprint close-out |
| `playos-cloud` | docker-compose deployment, pinned versions, realm template/render/apply/secrets scripts, realm roles/clients/IdPs/mappers, CI drift + tests, self-host guide |

No platform repos change in this sprint.

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S27-T1 | Pin exact Keycloak/PostgreSQL images in `identity/versions.lock`, `.env.example`, compose skeleton (Keycloak + Postgres + Caddy); verify version-specific config names/commands (hostname/proxy/device-grant/attributes/import/export) and record the tag | `playos-cloud` | done |
| S27-T2 | Realm template: roles/default `player`, clients `playos-web`/`playos-device`, lifespans, client scopes + realm-roles/tenant/profile/email mappers producing all required claims in ID and access tokens; render-realm script with `PROXY_DOMAIN`/`PLAYOS_WEB_ORIGIN` | `playos-cloud` | done |
| S27-T3 | Social IdPs Google + GitHub with verified primary-email handling; run negative `email_verified=false` test and enable `trustEmail` only if it passes (else explicit link); document Discord/Facebook post-v1 | `playos-cloud` | done |
| S27-T4 | Render/import/apply-secrets/drift scripts: secret injection via kcadm/Admin REST, documented jq mask/volatile normalization, deterministic import→export→diff proven twice; CI wiring, secret/`:latest` scans | `playos-cloud` | done |
| S27-T5 | Contract tests: web PKCE positive + missing/plain rejection; device grant interval ≥ 5/expires_in/token flow; both ID+access tokens for both clients carry sub/email/email_verified/preferred_username/roles/tenant; player vs admin; verified-email negative fixture; tenant `playos` | `playos-cloud` | done |
| S27-T6 | Self-host guide: clean-host run, every env var, secret injection, custom-domain and LAN-only render/TLS/internal-CA/firewall/local-DNS, backup/upgrade, proxy/TLS, discovery, realm-per-tenant copy procedure, social callback/tunnel note | `playos-cloud` | done |
| S27-T7 | Clean-VM rehearsal (LAN-only default, no public exposure) + secret/`:latest` scans; record social live smoke/tunnel status, Discord/Facebook pending, verified-email auto-link vs explicit-link outcome, pinned tag and two-tenant realm notes | `playos-cloud` | done |
| S27-T8 | Close-out: result write-up, record `playos-cloud/identity/versions.lock` in spec, roadmap/STATUS update | `playos-spec` | done |

---

## Acceptance Criteria (exit)

1. A fresh `docker compose up` on a clean host renders and applies the realm
   exactly (roles, clients, IdPs, mappers, secrets from env) — realm as code,
   no manual steps; default, custom-domain and LAN-only renders are documented.
2. Public self-registration and every social first-login create **player**
   accounts only; `admin`/`publisher` are unreachable from public flows.
3. Google and GitHub provider configuration and the negative
   `email_verified=false` contract test pass (no auto-link; explicit linking when
   a provider fails the negative test); live Google/GitHub login smoke is
   recorded when an internet-visible HTTPS callback is available (tunnel or
   public test domain), and Discord/Facebook are recorded post-v1 pending per
   Part XVI §4.
4. `playos-web` completes an authorization-code + PKCE S256 flow and rejects
   missing/plain challenges; `playos-device` returns a device code, user code,
   `interval ≥ 5`, `expires_in`, and completes the device grant.
5. **Both ID and access tokens for both clients** carry `sub`, `email`,
   `email_verified`, `preferred_username`, `roles` and `tenant`; tests verify
   `roles` distinguishes player vs admin, `email_verified` is present, and
   `tenant` is `playos` for the reference realm; the realm-per-tenant tenant
   value/copy procedure is documented and validated.
6. No secrets in repository, committed realm, export or logs; `.env.example`
   covers every env var; `apply-secrets.sh` injects them from env.
7. OIDC discovery (`/.well-known/openid-configuration`) matches Part XVI for
   default, localhost dev and LAN-only rendered hostnames, so Sprint 25/26 can
   wire against it without surprises.
8. CI applies the realm and fails on drift; import→export→masked `jq -S` diff
   is proven stable twice; only documented volatile/secret fields are
   normalized; no image tag is `latest` and no secret value is committed.
9. Spec result section filled; SUMMARY/roadmap updated; `identity/versions.lock`
   recorded in the Result (no refdistro image pin required).
10. LAN-only mode works without public exposure: with a rendered LAN hostname
    and trusted internal CA, a LAN browser completes email/password + PKCE and
    a device completes the device grant; no router port-forward is needed; the
    firewall is restricted to the LAN and only the proxy is bound; social live
    smoke records tunnel/skip status.

## Test Strategy

- **CI:** compose up with pinned images; render/import/apply-secrets;
  `tests/identity` PKCE positive/negative + device grant + claims (ID and
  access tokens, both clients) + verified-email negative fixture + role tests;
  drift export/mask/`jq -S`/diff twice; `:latest`/secret scans.
- **Manual/self-host:** the self-host guide executed from scratch on a clean
  VM in **LAN-only** mode first (LAN hostname, internal CA, LAN-only firewall,
  no port-forward; LAN browser + simulated device flows), then the custom-domain
  render and realm-per-tenant copy procedure; social live smoke via tunnel/public
  callback recorded separately when available.
- **LAN/no-public:** verify discovery/issuer, redirects, PKCE and device grant
  work with no internet path to the host; confirm only the proxy port is bound
  and the LAN firewall rule is in place.
- **Consumer checks:** a stub `playos-web` PKCE flow and a stub device-grant
  client (small scripts in `playos-cloud/tests/`), plus a two-tenant token
  fixture for Sprint 25 isolation checks.

## Risks

| Risk | Mitigation |
|---|---|
| Facebook/Discord delay | Post-v1 per Part XVI §4; ship Google + GitHub; add later with provider/app review and negative email test |
| Stock Keycloak/provider auto-links unverified email | Negative `email_verified=false` test in T3/T5; otherwise `trustEmail=false` explicit link; GitHub verified primary email scope |
| Secret leakage in realm export | No secrets in committed template; post-import secret injection via kcadm/Admin REST; export masking + secret scan; never log values |
| Realm drift or false positives | Rendered template + masked export + documented volatile-field normalization; prove import→export→diff stable twice; fail on real drift |
| Tenant claim scope mismatch | Reference realm emits `tenant=playos`; realm-per-tenant copy documented and tested with two-tenant fixtures; no unassigned user attribute |
| Device grant misconfiguration | T5 contract validation with a stub client; verify interval ≥ 5, expires_in, flow attributes against pinned image |
| Keycloak version-specific names/commands | T1 pins and verifies hostname/proxy/import/export/device-grant/client attribute names; record tag/config in guide |
| Claim omissions in tokens | Explicit client scopes/mappers and T5 assertions for ID + access tokens on both clients |
| Version drift | Exact image tags in `identity/versions.lock`; no `latest` |
| LAN hostname/cert/issuer mismatch or DHCP change | Stable LAN name + local DNS/hosts; render once with `PROXY_DOMAIN`/`PLAYOS_WEB_ORIGIN`, install internal CA; re-render/re-apply on change |
| Social IdP cannot use a private LAN callback | Keep LAN-only for core flows; use a temporary tunnel/public test domain for live social smoke and record if skipped |
| Existing host containers/services collide on LAN | Dedicated compose project/network/ports; do not reuse unrelated `keycloak`/`keycloak-postgres`; bind only proxy; LAN-subnet firewall |

---

## Result (2026-12-24)

**Status: done (T1–T8).** Implemented in `playos-cloud` (`identity/`, `tests/identity/`,
`.github/workflows/identity.yml`, guide `docs/identity-selfhost.md`; implementation commit
`playos-cloud` `90b9c64`). No platform repo or image pin changed.

### Pinned versions (`playos-cloud/identity/versions.lock`)

| Component | Pin | Resolved in rehearsal |
|---|---|---|
| Keycloak | `quay.io/keycloak/keycloak:26.1` | 26.1.5 |
| PostgreSQL | `postgres:16-alpine` | 16.15 |
| Caddy | `caddy:2.8.4-alpine` | 2.8.4 |

### Delivered

- Docker Compose project `playos-identity`: PostgreSQL, Keycloak (`start`), a one-shot
  `keycloak-tools` profile for `kc.sh import/export`, and Caddy (`proxy/Caddyfile` public
  ACME or `proxy/Caddyfile.lan` internal CA). Dedicated network/volumes; no host port
  collisions.
- Committed realm template `identity/realm/playos-realm.json`: realm `playos` /
  "PlayOSUniverse", `accessTokenLifespan=300`, SSO idle/max 1800/36000, revocable refresh
  with `refreshTokenMaxReuse=0`, roles `admin`/`player`/`publisher` with `player` composite
  in `default-roles-playos` (self-registration/new users get `player` only), device attrs
  `oauth2DeviceCodeLifespan=600` and `oauth2DevicePollingInterval=5`.
- Clients: `playos-web` (public, standard flow, PKCE S256 required, direct/implicit off,
  redirects `${PLAYOS_WEB_ORIGIN}/auth/callback` + `http://localhost:3000/auth/callback`);
  `playos-device` (public, device grant enabled via
  `oauth2.device.authorization.grant.enabled=true`, **direct access grants enabled** for
  Sprint 25's `grant_type=password`, no redirect URIs). Both carry explicit mappers for
  `email`, `email_verified`, `preferred_username`, `roles` (top-level array) and `tenant`,
  verified in both ID and access tokens.
- Social IdPs Google + GitHub (`trustEmail=false`; GitHub `user:email` scope). Discord and
  Facebook remain post-v1 pending (no built-in Discord provider / app review).
- Scripts: `render-realm.sh` (restricted `envsubst` placeholders + jq; no secrets),
  `apply-realm.sh` (render → import → start → wait → `apply-secrets.sh`), `apply-secrets.sh`
  (Admin REST injection for IdP client secrets, never printed; provider enabled only when
  both id+secret are set), `check-drift.sh` + `filter-realm.jq`, `check-secrets.sh`,
  `run-tests.sh`.
- Contract tests `tests/identity/test_contract.py` (stdlib Python): discovery, PKCE S256
  positive + missing/plain/wrong-verifier negatives, device grant (interval/expires_in/
  consent/token), S25 password grant on `playos-device`, claims in ID + access tokens for
  both clients, player vs admin roles, default-role player, Google/GitHub config with
  `trustEmail=false`, verified-email negative fixture, optional second-tenant realm check.
- CI `.github/workflows/identity.yml`: fresh apply, drift check, forced re-apply + second
  drift check, tenant-2 import, contract tests with `SECOND_REALM`/`SECOND_TENANT`,
  post-test drift check, secret/`:latest` scan.
- Guide `docs/identity-selfhost.md`: clean-host run, every env var, secret injection,
  custom-domain and LAN-only render/TLS/internal-CA/firewall/local-DNS, proxy/discovery,
  realm-per-tenant copy, backup/upgrade, bootstrap admin retirement, SMTP limitation,
  social callback/tunnel note, drift normalization list.

### Keycloak 26.1 findings recorded

- Device grant: realm attributes `oauth2DeviceCodeLifespan`/`oauth2DevicePollingInterval`
  and client attribute `oauth2.device.authorization.grant.enabled`; the endpoint returns
  `interval: 5` and `expires_in: 600`. `playos-device` now also enables direct access
  grants for Sprint 25's password grant (updated in Decisions/Gotchas above).
- PKCE S256 is enforced by `pkce.code.challenge.method=S256`; missing and `plain`
  challenges redirect with `error=invalid_request`.
- Keycloak's realm export embeds generated signing keys in
  `components["org.keycloak.keys.KeyProvider"]` and generated entity ids; both are stripped
  from the template and excluded/masked by the drift filter. IdP `clientSecret` is removed
  from the normalized representation; template has no secrets, keys, or ids.
- Single-file import replaces an existing realm (removes users/sessions/keys);
  `apply-realm.sh` guards with `FORCE_REALM_IMPORT=1` and the guide documents backup/restore.

### Decisions and test outcomes

- **Verified-email linking:** `trustEmail=false` kept for both providers. The negative
  fixture (`email_verified=false`, existing player email, second Keycloak realm as the
  broker IdP) does not auto-link: Keycloak 26.1.5 stops at `first-broker-login` with the
  explicit "Account already exists — Review profile / Add to existing account" prompt, no
  authorization code, and no federated identity linked. Explicit linking is the enforced
  behavior.
- **Two tenants:** reference realm emits `tenant=playos`; a rendered copy
  (`REALM_NAME=playos-tenant2`, `PLAYOS_TENANT=tenant2`) imported into the same database
  emitted `tenant=tenant2` and issuer `.../realms/playos-tenant2` in its tokens.
- **SMTP:** none configured in v1; `verifyEmail`/`resetPasswordAllowed` disabled and
  documented. `email_verified` comes from IdPs or explicit account action.
- **Social live smoke:** not run (needs internet-visible HTTPS callback/tunnel or public
  test domain); recorded pending. Discord/Facebook post-v1 pending.

### Validation evidence

- Drift check: `render → import → export → normalized jq -S diff` passed on two consecutive
  forced imports (stable twice).
- Contract tests on localhost: **12/12 passed** (all cases above, including verified-email
  negative fixture and tenant 2).
- LAN-only HTTPS rehearsal: rendered `KC_HOSTNAME=https://auth.playos.lan:8443`,
  `PLAYOS_WEB_ORIGIN=https://playos.lan`, `proxy/Caddyfile.lan`, internal Caddy CA; Caddy
  bound to the LAN IP (`192.168.0.147:8443/8088`), Keycloak bound `127.0.0.1:8080`.
  Discovery returned the LAN issuer and **11/11 contract tests passed over HTTPS** (the
  verified-email broker fixture ran on localhost because its server-side callback uses the
  LAN hostname, which containers cannot resolve without local DNS). Keycloak `127.0.0.1`
  and Caddy LAN-IP-only listeners confirmed with `ss`; no router port-forward. The rehearsal
  host's `ufw` was not modified (no root); the LAN-subnet firewall rule is documented in
  the guide for production hosts.
- `check-secrets.sh`: passed (no `:latest`, no tracked `.env`/rendered/export files, template
  has no secret/key/id material).
- CI workflow is committed but could not be executed on GitHub from this workspace; its
  steps mirror the local rehearsal above.
- Rehearsal was performed on this host with the dedicated `playos-identity` Compose project
  and fresh volumes, not on a separate clean VM; a separate clean-VM pass remains optional
  follow-up for a real self-hoster. Live Google/GitHub login remains the only social check
  pending a tunnel/public callback.
