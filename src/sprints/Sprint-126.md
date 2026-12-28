# Sprint 126 — Publisher Self-Service and Release Channels

**Goal:** Make it possible for an outside developer to become a PlayOS publisher without
manual Keycloak administration, log in from the SDK CLI, publish drafts/private releases,
and promote versioned releases through explicit channels with validated metadata.

**Primary outcome:** a verified PlayOS account can request/obtain the publisher role
through the web flow, run `playos auth login` and publish a signed `.gpk` as a draft/private
release; an authorized publisher promotes it to beta/production, the official device catalog
continues to expose only production releases, and release notes/metadata are validated and
visible through the developer API.

**Status:** 🟡 Specified (2026-12-28) — implementation not started.

**Sequencing:** Requires S117 (marketplaced), S118 (public VPS), S120 (hardened VPS),
S103/S101 (public identity/web BFF); independent of SDK/runtime image changes. Touches
`playos-marketplace`, `playos-cloud` (identity/account/web), `playos-foundation` (website
UI), `playos-tools` (CLI auth/publish), `playos-spec`, `playos-refdistro` pins;
`playos-shell` needs no UI change because devices keep the production catalog.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-cloud playos-foundation playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/marketplace.md` (§ trust/catalog/publishing/roles),
`store-tooling.md`, `cloud-services.md`,
`playos-marketplace/AGENTS.md`, `api/marketplace-v1.yaml`, `docs/selfhost.md`,
`playos-cloud/identity/realm/playos-realm.json`,
`playos-cloud/identity/docker-compose.yml`, `identity/proxy/Caddyfile`, `identity/scripts/`,
`playos-foundation/` web pages/BFF docs,
`playos-tools/sdk/py/playos_cli/store.py`, `cli.py`, `docs/packaging.md`, and
`playos-spec/src/sprints/Sprint-117.md`, `Sprint-118.md`, `Sprint-103.md`.

### State of the world (condensed — still authoritative)

- `marketplaced` (Go, `playos-marketplace`) accepts publisher-authenticated `.gpk` uploads
  with Keycloak RS256 JWT (`publisher`/`admin` roles), verifies GPK1/signature, stores
  packages under `/srv/marketplace` (uid 65532) and metadata in Postgres, exposes
  draft/published/unpublished status, store-key-signed `/api/v1/marketplace/catalog.json`,
  package/download/icon routes, and publisher/admin endpoints. Package versions are
  immutable; same bytes are idempotent, different bytes conflict.
- Keycloak realm `playos` has `player` (default), `publisher`, `admin` roles and clients
  `playos-web`, `playos-device`, `playos-publisher` (service account with secret on VPS).
  `playos-cloud` accountd/leaderboardd/achievementd and the web BFF (`/auth/login`,
  `/auth/register`, `/activate`) run on `auth.playos.dev` behind Caddy; normal sign-up
  creates a **player**. There is no self-service publisher onboarding/approval flow and no
  CLI login; publishing requires manually obtaining a bearer token (e.g. the publisher
  client secret) and passing `--token`.
- Catalog schema v1 (`playos-spec/schemas/catalog-v1.json`, `additionalProperties:false`)
  has no channel field; devices use the official `catalog.json` and expect production
  packages. `playos_store_list_items`/Store worker consume the catalog as-is.
- The official site at `playos.dev` is GitHub Pages (`playos-foundation`); the live BFF
  handles auth/redirects on `auth.playos.dev`; no publisher console or release-channel API
  exists.

### Gotchas that will cost hours

- **Never store or print secrets/tokens in the workspace or logs.** CLI token caches must
  be mode 0600 in the user config dir (or OS keyring if available), never in git or process
  output; do not embed the VPS `playos-publisher` service secret in the CLI.
- **Keep device catalog compatibility.** Do not add required fields to `catalog-v1.json`
  or change its signature/canonicalization. Production official catalog bytes/shape must
  remain valid for existing devices; channel filtering must not break S24/S119/S121
  clients. If a schema extension is needed, version it or keep it on the API side.
- **Role escalation must be explicit.** Signing up as a player must not grant `publisher`;
  require a verified account and an approval/request mechanism (admin approval preferred
  over self-promotion). Enforce role checks server-side on every upload/publish/channel
  action, not just in UI.
- **Keycloak token validation:** use existing JWKS/issuer/audience checks and service
  account/role mapping; do not trust `roles` claims from unverified tokens or accept
  tokens from another realm. Preserve VPS security headers/limits from S120.
- **Package immutability and channel promotion:** publishing a version to another channel
  must not silently overwrite/replace bytes or bypass signature/tamper checks; define
  explicit promotion/rollback behavior and audit it.
- **Keep the Go service dependency-light and stdlib/PQ consistent** with S117/S109;
  migrations must be idempotent/embedded; update OpenAPI, Dockerfiles, compose/backup
  discovery and security-audit/docs if a new DB or route appears.
- **Do not assume the publisher flow works on device or full offline local Docker only;**
  test web/BFF/Keycloak live on the VPS or a documented local Compose fixture; park
  operator-only steps explicitly.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 126 — Publisher Self-Service and Release Channels.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-126.md and
playos-spec/src/marketplace.md; read playos-marketplace AGENTS/OpenAPI/service code,
playos-cloud identity/realm/web docs, playos-foundation auth pages, playos-tools CLI
store/publish and Sprint-117/118/103.

WORK ISOLATED: implement in playos-marketplace, playos-cloud (identity/web/account where
needed), playos-foundation, playos-tools and playos-spec; close-out S126-T6 is
coordinator-owned. Do not change device Store UI or runtime protocols.

DELIVERABLE: publisher request/approval flow for verified accounts, `playos auth login/
logout/status` with secure token caching, release channels/draft-private preview/promote/
rollback with audit and migration, validated release metadata (notes/categories/etc.),
production catalog remains compatible and exposes only production releases; tests, docs,
OpenAPI/Compose/VPS smoke evidence, and parked operator checks recorded.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-marketplace status -sb && git -C playos-marketplace log --oneline -3,
then read the files above. Commit per repo/task. Run Go tests/vet, CLI unit tests, doc
checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **Publisher onboarding:** verified PlayOS accounts can submit a publisher application
   (web/BFF, stored/audited); an admin approves/rejects (or an approved organization flow)
   and assigns the Keycloak `publisher` role. No automatic role grant on sign-up. Admin
   actions are audited and documented; existing manually created publisher accounts remain
   valid.
2. **CLI auth:** `playos auth login [--store URL]` uses an OIDC device/authorization flow
   against the realm's public CLI client (reuse/declare `playos-cli` or documented existing
   public client; no service-account secret distributed). Token cache under
   `$XDG_CONFIG_HOME/playos/` (fallback `~/.config/playos/`) mode 0600; `playos auth
   status`/`logout` report bounded metadata without printing tokens. `playos publish`
   accepts `--token` (existing) or cached login token; refresh/logout behavior documented.
3. **Channels:** add package channels `prod`, `beta`, `dev` (names fixed; default `prod`
   for promotion). Draft/private upload remains authenticated/not in any public catalog;
   publishers can fetch their own drafts. `POST .../packages/<app>/<version>/publish`
   accepts/retains a channel (default `prod` for backwards compatibility); promotion to a
   channel is explicit and audited; demotion/unpublish removes it from that channel's
   catalog. The official `/api/v1/marketplace/catalog.json` remains **production-only and
   schema-compatible**; channel catalogs are served via an explicit opt-in query/endpoint
   (e.g. `?channel=beta`) without changing v1 catalog fields/signature format. Additive API
   fields/migrations only; no existing upload semantics removed.
4. **Release metadata:** optional publisher-supplied release notes, changelog/tags or
   categories are validated (length/charset/safe HTML/URLs) and stored per package version;
   API exposes read endpoints with role checks. Screenshots/other rich media are
   optional/out of scope unless needed for the developer API and must not bloat the device
   catalog; icon handling remains S117/S121.
5. **Device/client boundary:** Store devices continue reading the production catalog;
   no shell/store-client change. Devs can opt into beta via an explicit source/catalog
   URL in dev/test only (documented in SDK/Store docs).
6. **Security/ops:** every publisher/admin endpoint enforces JWKS/role checks; new DB
   migrations/backups/audit events documented; no secrets in logs; VPS security posture
   (S120) preserved.

---

## Design

```text
playos.dev web/BFF: verified account -> publisher application
   -> admin approval -> Keycloak role publisher
playos auth login -> CLI token cache (0600) -> playos publish --channel dev/beta/prod
marketplaced: draft/private -> channel publish (audited) -> channel catalog filter
device Store source -> official production catalog (unchanged v1 schema)
```

Channel storage is metadata/query filtering over immutable package blobs; production
catalog generation selects only active `prod` channel entries and re-signs with the store
key. Drafts/private versions are never included in signed public catalogs.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | DB migration/channel+application/metadata models, publish/promote/unpublish/channel catalog API, role checks/audit, OpenAPI/tests, docs/selfhost/compose changes. |
| `playos-cloud` | Publisher application API/BFF/UI hooks, Keycloak role/client/approval scripts, audit/backup docs, web sign-up → application navigation. |
| `playos-foundation` | Developer/publisher onboarding page/UI copy linking to live auth/BFF; no secrets; static Pages behavior remains honest. |
| `playos-tools` | `playos auth login/status/logout`, cached token + `playos publish` channel/draft options, tests/docs/checker. |
| `playos-spec` | `marketplace.md`, `store-tooling.md`, cloud/identity docs, schemas if needed (v1 compatibility), close-out Result/roadmap. |
| `playos-refdistro` | Close-out pins only. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S126-T1 | Spec channel model/onboarding/approval/token caching/API compatibility; update marketplace/store-tooling/cloud docs and OpenAPI | `playos-spec`, `playos-marketplace` | not started |
| S126-T2 | Implement marketplace channels/draft/private/channel catalog + publish/promote/unpublish/audit/migrations and Go tests | `playos-marketplace` | not started |
| S126-T3 | Implement publisher application/approval flow, Keycloak role/client wiring, BFF endpoints and web UI pages | `playos-cloud`, `playos-foundation` | not started |
| S126-T4 | Implement CLI auth login/status/logout, secure token cache, publish channel/draft flags and tests | `playos-tools` | not started |
| S126-T5 | End-to-end fixture/live VPS validation: account → approval → login → draft → beta/prod catalog, permission negatives, docs/skills/checker | `playos-marketplace`, `playos-cloud`, `playos-tools` | not started |
| S126-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, operator/VPS parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. A new verified user can submit a publisher application through the web/BFF; only an
   approved/publisher-role account can upload/publish/promote; a player token gets 403 on
   all publisher/admin actions (tests + live/fixture evidence).
2. `playos auth login` obtains/stores a token with 0600 permissions and no token is emitted
   in logs/JSON; `playos publish` works with cached auth and explicit `--channel`, while
   `--token` remains backwards compatible.
3. `marketplaced` supports channel/private/draft semantics with migrations, audit and
   tests; official `/api/v1/marketplace/catalog.json` remains valid v1 signed and
   production-only; beta/dev catalog filtering is explicit and verified.
4. Release notes/metadata validation rejects unsafe/oversized input and is readable via
   the authenticated API; existing publish/unpublish/icon/S24/S121 behavior stays green.
5. OpenAPI/docs/compose/backups updated; Go vet/test, CLI tests, doc checker, spec checks
   and mdbook pass; VPS deployment/operator steps are recorded (or precisely parked).
6. Result records evidence, credentials redaction, and parked operator checks.

---

## Test Strategy

- **Host:** Go unit/integration tests for channels/roles/migrations/catalog signing;
  CLI unittest with fake HTTP/OIDC token fixtures; OpenAPI/contract checks; existing
  marketplace tests remain green.
- **Local Docker/Postgres + Keycloak fixture:** full account → application → approval →
  login → draft → promote flow with permissions negatives; run Compose if available.
- **VPS:** apply migration/deploy and verify production catalog signature/device fetch;
  no secrets printed; operator SMTP/approval steps documented if not automatable.
---

## Risks

| Risk | Mitigation |
|---|---|
| Breaking device catalogs with channel fields | Keep catalog-v1 production contract/signature unchanged; channel catalogs additive/opt-in; regression tests against S24/S121 catalogs. |
| Privilege escalation/weak approval | Server-side role checks on every route, admin audit trail, verified-account requirement, negative tests. |
| Token leakage in CLI/CI | Device/OIDC flow, 0600 cache, redaction tests, no service secrets in SDK; document env token usage. |
| Packaging namespace/immutability conflicts | Enforce existing immutable version semantics, explicit promotion/rollback audit, migration tests. |
| VPS deployment coupling slows sprint | Local fixture proves logic; live deploy/operator items recorded and parked if blocked. |
| Legacy publisher accounts break | Backwards-compatible role/claims; migration audit; manual accounts remain valid. |
