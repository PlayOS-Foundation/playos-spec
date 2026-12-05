# Sprint 27 — Identity Backbone (OIDC / Keycloak reference)

**Goal:** Stand up the self-hosted PlayOS identity backbone per
[Part XVI](../identity-backbone.md): a Keycloak reference deployment with the
`playos` realm, Admin/Player/Publisher roles, self-registration limited to
Player, social login through Google/GitHub/Discord (Facebook when approved),
and the two client contracts the platform depends on — `playos-web` (website
auth code + PKCE) and `playos-device` (device authorization grant).

**Primary outcome:** a reproducible, self-hostable identity server whose realm
is stored as code, whose public registration can only produce `player`
accounts, whose social logins merge by verified email, and whose OIDC discovery
document matches the contracts Sprint 25 (device) and Sprint 26 (website) will
consume.

**Status:** 🟡 Specified, implementation-ready (2026-12-05) — pin versions, realm-as-code and the drift procedure below before starting; no platform repos change.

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
- Keycloak ships Google and GitHub identity providers; **Discord is not a built-in provider** in current releases. v1 therefore ships Google + GitHub, and Discord is enabled only if a maintained provider for the pinned Keycloak version is available — otherwise it is documented pending exactly like Facebook.
- Sprint 25 depends on T2–T4 of this sprint; Sprint 26's auth pages depend on the `playos-web` client contract.
- The device grant client must be public with the flow enabled; the default interval is 5 s and the device-code lifespan 10 min.

### Gotchas that will cost hours

1. **Realm as code.** The realm export must live in `playos-cloud`, be applied
   by CI, and drift-checked. A hand-tuned live realm that isn't in the repo is
   a failed sprint.
2. **Secrets never in the repo.** Client secrets, IdP secrets, and the DB
   password come from environment/`.env` (git-ignored); document them in the
   self-host guide.
3. **The device grant client must be a public client** with the device flow
   enabled; the `interval` must be ≥ 5 s (RFC 8628) or Sprint 25's polling will
   hammer the server.
4. **Roles claim.** Add the realm-roles mapper to both clients, or platform
   services will have no `roles` claim and every authorization check breaks.
5. **Self-registration → `player` only.** Configure the default role; never
   put `admin`/`publisher` on the self-registration path.
6. **Email-verified linking.** Only auto-link IdPs that assert a verified
   email; unverified-email providers must not merge accounts.
7. **Facebook lag.** Ship Google/GitHub/Discord now; Facebook goes in when its
   app review passes — do not block the sprint on it.
8. **HTTPS for callbacks** — IdP redirect URIs must be HTTPS except localhost;
   the reverse proxy (Caddy/nginx) is part of the deployment.
9. **Version pinning.** Pin an exact Keycloak image tag and PostgreSQL major in `playos-cloud/versions.lock`; compose must never use `latest`. Record the tag in the self-host guide.
10. **Discord is not built-in.** Do not hand-wave it: either pin a maintained Discord provider compatible with the chosen Keycloak version or mark Discord pending (same status as Facebook) in the result.
11. **Tenant claim v1 is the constant `playos`.** The mapper emits the literal until per-tenant realms exist; do not invent a user attribute that nothing assigns.
12. **Drift check is export-and-diff.** `kc.sh export` the live realm, canonicalize with `jq -S`, and diff against `realm/playos-realm.json`; CI fails on any difference. Apply with `kc.sh import --file` (or `kcadm.sh create realms -f`).

---

## Paste-ready agent prompt

Copy the block below to start an agent on this sprint. It is **parallel-safe
with Sprint 28** (Media Bar shell) and **Sprint 26** (website): the three sprints
touch disjoint repositories.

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
realm-roles claim mapper; social IdPs Google, GitHub, Discord (Facebook when its app
review is approved) with verified-email account linking; token claims sub/email/
email_verified/roles; a self-host guide covering every env secret (never commit secrets);
and contract validation tests (web PKCE flow, device-grant flow, roles-claim assertions).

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
3. **IdPs v1:** email/password + Google + GitHub + Discord; Facebook enabled
   when approved.
4. **Clients:** `playos-web` (auth code + PKCE, public) and `playos-device`
   (device grant, public); `playos-sdk` (client credentials) is specified but
   not provisioned until publisher tooling exists.
5. **Tenancy:** single `playos` realm with a `tenant` attribute; realm-per-tenant
   documented as the scaling path.
6. **Deployment:** docker-compose (Keycloak + PostgreSQL) + HTTPS reverse
   proxy in `playos-cloud`; self-host guide is an acceptance criterion.

---

## Design

### Versions and layout

```
playos-cloud/
  identity/
    docker-compose.yml          Keycloak + PostgreSQL, no :latest
    versions.lock               KEYCLOAK_IMAGE=quay.io/keycloak/keycloak:<exact tag>
                                POSTGRES_IMAGE=postgres:<major.minor>
    .env.example                every secret (no values)
    proxy/Caddyfile             TLS + reverse proxy
    realm/playos-realm.json     canonical export (the only source of truth)
    scripts/apply-realm.sh      import
    scripts/check-drift.sh      export | jq -S | diff
  tests/identity/               PKCE + device-grant + claims scripts
```

### Realm contract (the parts consumers depend on)

| Setting | Value |
|---|---|
| Realm | `playos`, display "PlayOSUniverse" |
| Hostname | `KC_HOSTNAME=https://playosuniverse.com` (dev `http://localhost:8080`), `KC_PROXY_HEADERS=xforwarded` (names per the pinned image; the guide records them) |
| Roles | `admin`, `player` (default), `publisher`; self-registration yields `player` only |
| `playos-web` | public, standard flow, **PKCE S256 required**, no implicit/direct grants, redirect `https://playosuniverse.com/auth/callback` + `http://localhost:3000/auth/callback`, web origins matching |
| `playos-device` | public, **device grant**, no redirect URIs, interval 5 s, device code lifespan 600 s |
| Token lifespans | access 5 min, SSO idle 30 min, SSO max 10 h, refresh rotation on, revoke refresh token on use |
| Mappers | realm-roles → claim `roles` (array); tenant → claim `tenant` = `playos`; `email_verified` built-in |
| Discovery | `/.well-known/openid-configuration` issuer equals the hostname above |

### Social identity providers

| Provider | v1 | Linking rule |
|---|---|---|
| Google | yes | `trustEmail`, auto-link only when `email_verified` |
| GitHub | yes | `trustEmail` only if the API returns a verified primary email; otherwise explicit link |
| Discord | only with a pinned maintained provider | no auto-link unless a verified email is asserted |
| Facebook | pending app review | same verified-email rule |

First broker login must not grant `admin`/`publisher`; the default role is `player`.

### Secrets (`.env.example`)

`KC_DB_PASSWORD`, `KC_BOOTSTRAP_ADMIN_USERNAME`, `KC_BOOTSTRAP_ADMIN_PASSWORD`,
`PROXY_DOMAIN`, `ACME_EMAIL`, `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`,
`GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, and (only if Discord ships)
`DISCORD_CLIENT_ID`, `DISCORD_CLIENT_SECRET`. No secret value is committed.

### CI and drift

1. Start the pinned compose stack.
2. `kc.sh import --file realm/playos-realm.json --override true` (or a one-shot compose service).
3. Run `tests/identity/` (PKCE, device grant, claims).
4. `kc.sh export --realm playos` → `jq -S` → diff against the repo export; fail on any difference.
5. Secret scan (`git grep` for the known secret env values) and a `:latest` check.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | Part XVI + this sprint |
| `playos-cloud` | docker-compose deployment, realm export (roles/clients/IdPs/mappers), CI apply + drift check, self-host guide |

No platform repos change in this sprint.

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S27-T1 | Versions lock, `.env.example`, compose skeleton (Keycloak + Postgres + Caddy) | `playos-cloud` | not started |
| S27-T2 | Realm export: roles/default `player`, clients `playos-web`/`playos-device`, lifespans, mappers | `playos-cloud` | not started |
| S27-T3 | Social IdPs Google + GitHub with verified-email linking; Discord only with a pinned provider | `playos-cloud` | not started |
| S27-T4 | Apply + drift scripts (`import`, `export | jq -S | diff`) and CI wiring | `playos-cloud` | not started |
| S27-T5 | Contract tests: web PKCE, device grant + interval, claims (roles/email_verified/tenant) | `playos-cloud` | not started |
| S27-T6 | Self-host guide: fresh-host run, secrets, backup/upgrade, proxy/TLS, discovery | `playos-cloud` | not started |
| S27-T7 | Clean-VM rehearsal + secret/`latest` scans; record Discord/Facebook status | `playos-cloud` | not started |
| S27-T8 | Close-out: result write-up, `playos-cloud/versions.lock` recorded in the spec | `playos-spec` | not started |

---

## Acceptance Criteria (exit)

1. A fresh `docker compose up` on a clean host reproduces the realm exactly
   (roles, clients, IdPs, mappers) — realm as code, no manual steps.
2. Public self-registration and every social first-login create **player**
   accounts only; `admin`/`publisher` are unreachable from public flows.
3. Google and GitHub logins work and merge only by verified email; Discord is enabled only with a pinned maintained provider, otherwise documented pending alongside Facebook.
4. `playos-web` completes an authorization-code + PKCE flow; `playos-device`
   returns a device code, user code, and `interval ≥ 5`, then completes the
   device grant.
5. Access tokens carry `sub`, `email`, `email_verified`, `roles` and `tenant`; a test verifies `roles` distinguishes player vs admin and `tenant` is `playos`.
6. No secrets in the repository; the self-host guide covers every env var.
7. OIDC discovery (`/.well-known/openid-configuration`) matches Part XVI, so
   Sprint 25/26 can wire against it without surprises.
8. CI applies the realm export and fails on drift (`export | jq -S | diff`); no image tag is `latest` and no secret value is committed.
9. Spec result section filled; SUMMARY/roadmap updated; pins bumped.

## Test Strategy

- **CI:** compose up with pinned images; realm import; `tests/identity` PKCE +
  device grant + claims; `export | jq -S | diff`; `:latest`/secret scans.
- **Manual/self-host:** the self-host guide executed from scratch on a clean VM.
- **Consumer checks:** a stub `playos-web` PKCE flow and a stub device-grant
  client (small scripts in `playos-cloud/tests/`).

## Risks

| Risk | Mitigation |
|---|---|
| Facebook app review delay | Not a blocker; ship three IdPs, add Facebook later |
| Realm drift | Export in repo + CI drift check |
| Device grant misconfiguration | S27-T6 contract validation with a stub client |
| Secrets leakage | `.env` git-ignored; self-host guide documents every variable; CI secret scan |
| Discord provider unavailable | Pin a maintained provider or mark pending; never block the sprint |
| Drift check false positives | Canonicalize with `jq -S`; compare only the realm, not runtime timestamps |
| Version drift | Exact image tags in `versions.lock`; no `latest` |
