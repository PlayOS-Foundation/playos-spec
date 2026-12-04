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

**Status:** 🟡 Specified (2026-09-27) — implementation not started.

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

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | Part XVI + this sprint |
| `playos-cloud` | docker-compose deployment, realm export (roles/clients/IdPs/mappers), CI apply + drift check, self-host guide |

No platform repos change in this sprint.

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S27-T1 | Part XVI + this spec | `playos-spec` | not started |
| S27-T2 | docker-compose deployment (Keycloak + Postgres) + HTTPS reverse proxy + env secrets | `playos-cloud` | not started |
| S27-T3 | Realm as code: `playos` realm, admin/player/publisher roles, self-registration → player, tenant attribute | `playos-cloud` | not started |
| S27-T4 | Clients `playos-web` (PKCE) + `playos-device` (device grant) with the roles-claim mapper | `playos-cloud` | not started |
| S27-T5 | Social IdPs: Google, GitHub, Discord (Facebook when approved) with verified-email linking | `playos-cloud` | not started |
| S27-T6 | Contract validation: test web PKCE flow + device-grant flow; assert token claims (roles, email_verified) | `playos-cloud` | not started |
| S27-T7 | Self-host guide + OIDC discovery documentation; CI apply + realm drift check | `playos-cloud` | not started |
| S27-T8 | Close-out: result write-up, pins | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. A fresh `docker compose up` on a clean host reproduces the realm exactly
   (roles, clients, IdPs, mappers) — realm as code, no manual steps.
2. Public self-registration and every social first-login create **player**
   accounts only; `admin`/`publisher` are unreachable from public flows.
3. Google, GitHub, and Discord logins work and merge by verified email;
   Facebook is enabled or explicitly documented as pending app review.
4. `playos-web` completes an authorization-code + PKCE flow; `playos-device`
   returns a device code, user code, and `interval ≥ 5`, then completes the
   device grant.
5. Access tokens carry `sub`, `email`, `email_verified`, and `roles` claims;
   a test verifies the `roles` claim distinguishes player vs admin.
6. No secrets in the repository; the self-host guide covers every env var.
7. OIDC discovery (`/.well-known/openid-configuration`) matches Part XVI, so
   Sprint 25/26 can wire against it without surprises.
8. CI applies the realm export and fails on drift.
9. Spec result section filled; SUMMARY/roadmap updated; pins bumped.

## Test Strategy

- **CI:** realm apply + drift check; token-claims assertions; device-grant
  interval assertion.
- **Manual/self-host:** the self-host guide executed from scratch on a clean VM.
- **Consumer checks:** a stub `playos-web` PKCE flow and a stub device-grant
  client (small scripts in `playos-cloud/tests/`).

## Risks

| Risk | Mitigation |
|---|---|
| Facebook app review delay | Not a blocker; ship three IdPs, add Facebook later |
| Realm drift | Export in repo + CI drift check |
| Device grant misconfiguration | S27-T6 contract validation with a stub client |
| Secrets leakage | `.env` git-ignored; self-host guide documents every variable |
