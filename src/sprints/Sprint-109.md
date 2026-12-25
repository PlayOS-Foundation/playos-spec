# Sprint 109 — PlayOSUniverse Cloud Service Scaffold and Postgres Service Pattern

**Goal:** Create the reusable server-side foundation that every PlayOSUniverse cloud
service (P2–P6) uses: ticket-verifying Go middleware backed by the account JWKS,
tenant-safe request handling, the per-service PostgreSQL database/role pattern,
self-host documentation and backup integration, proven by tests and a minimal probe
handler — before writing leaderboard or achievement code.

**Primary outcome:** `playos-cloud` has a tested `internal/cloudsvc` package and service
delivery pattern (database/role init, migrations, Compose/Caddy route conventions, backup
coverage and self-host guide) that a new service can adopt in one sprint with no
re-implementation of ticket validation, tenancy or deployment plumbing.

**Status:** ✅ Done (2026-12-25) — implemented in `playos-cloud`; Go tests/vet, script checks and local DB integration verified.

**Sequencing:** Requires the live P1 stack (S25, S101) and public identity deployment
(S103) — all done. Gates S110 (leaderboards) and S111 (achievements); both can run in
parallel once S109 lands. Touches `playos-cloud` primarily; `playos-spec` for close-out
and `playos-refdistro` for pins. No `playos-platform-api`, `playos-shell` or image changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [Part XV-A](../cloud-services.md) §1–§2,
[Part XV](../playosuniverse.md) §3–§6, [`playos-cloud/AGENTS.md`](../../playos-cloud/AGENTS.md),
`playos-cloud/internal/{tickets,tenancy,httpapi}`, `playos-cloud/cmd/accountd`, and
`playos-cloud/identity/docker-compose.yml`, `identity/proxy/Caddyfile`,
`identity/scripts/lib.sh`, `scripts/backup-postgres.sh`, `scripts/test-public-config.sh`.

### State of the world (condensed — still authoritative)

- **Account service exists:** Go 1.22 `cmd/accountd` with `internal/{httpapi,accounts,
  auth,tickets,tenancy,registration}`, embedded migrations under `internal/`/migrations,
  account DB `playos_account`, and Ed25519 ticket signing. `GET
  /api/v1/.well-known/jwks.json` publishes all configured ticket keys; tickets have
  `iss`, `sub`, `aud`, `tenant`, `title`, `iat`, `exp` (≤ 300 s), `jti` and header
  `alg=EdDSA`/`kid`.
- **Compose stack:** `playos-cloud/identity/docker-compose.yml` runs `postgres`,
  `keycloak`, `accountd`, `web`, `caddy`; Caddy routes `/realms/*`, `/resources/*` →
  Keycloak, `/api/*` → `accountd`, `/auth/*` + `/activate*` + site → `web`. Routes are
  matched in order: specific `/api/v1/<service>/*` handlers must be added before the
  generic `/api/*` handler.
- **Postgres init:** `identity/postgres/init/01-account-db.sh` creates the
  `playos_account` role/database on a fresh volume. Existing deployments (including the
  live VPS) need an idempotent script to add new databases/roles without recreating the
  volume.
- **Backups:** `identity/scripts/backup-postgres.sh` currently dumps `keycloak` and
  `playos_account` only; it runs `pg_dump -U keycloak` (cluster superuser) and keeps
  `PLAYOS_BACKUP_KEEP` dumps.
- **Self-host docs:** `docs/identity-selfhost.md`, `docs/account-selfhost.md`,
  `docs/identity-vps-deploy.md`; there is no cloud-services guide yet.
- **Ticket verifier reference:** `internal/tickets` has Ed25519 sign/verify helpers and
  key parsing; reuse its JWT/EdDSA verification semantics rather than inventing a new
  token format. `internal/tenancy` maps configured issuers to tenants.
- **CI:** `.github/workflows/identity.yml` runs fresh realm apply, drift, contract tests,
  `test-public-config.sh` and secret scan; `.github/workflows/account.yml` runs Go tests.

### Gotchas that will cost hours

- **Do not trust `tenant`/`title` from the request.** They come from the verified ticket
  claims only; a path title that differs from the ticket must be rejected.
- **Do not call Keycloak or accountd on every request.** Cache account JWKS (24 h) and
  refresh once on an unknown `kid`; ticket verification must be local crypto + claims.
- **Caddy route ordering matters.** `/api/*` → accountd would swallow a later
  `/api/v1/leaderboards/*` if added after it; put specific prefixes first.
- **Existing VPS Postgres volume is already initialized.** `postgres/init/*.sh` only runs
  on a fresh volume; provide and run an idempotent DB/role creation script for existing
  hosts.
- **Docker-published ports bypass UFW.** New services should not publish ports to the
  host at all; only Caddy exposes 80/443, services expose internally on the Compose
  network.
- **Never log raw tickets or request bodies with credentials.** Use the existing
  `writeJSON`/`writeError` conventions and structured logs without secrets.
- **Migration safety:** apply migrations under `pg_advisory_lock` and make startup
  fail-fast on migration error; never touch `keycloak` or `playos_account` databases.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 109 — PlayOSUniverse Cloud Service Scaffold and Postgres Service Pattern.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-109.md and
/home/nikmes/playos/playos-spec/src/cloud-services.md (§1–§2), then playos-cloud/AGENTS.md,
internal/{tickets,tenancy,httpapi}, cmd/accountd, identity/docker-compose.yml,
identity/proxy/Caddyfile, identity/postgres/init, and identity/scripts/backup-postgres.sh.

WORK ISOLATED: implement only in playos-cloud. Every other repository is read-only reference.
The close-out task S109-T7 is coordinator-owned — do NOT do it.

DELIVERABLE: a tested internal/cloudsvc package with Ed25519 ticket verification/JWKS caching,
tenant claim enforcement, JSON error/response helpers, rate-limiter hook and migration pattern;
an idempotent identity/scripts/init-cloud-db.sh; backup-postgres.sh dumping all playos_* service
databases; a minimal probe test service/handler proving the middleware; and
docs/cloud-services-selfhost.md documenting the pattern. Go tests and CI are green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-cloud status -sb && git -C playos-cloud log --oneline -3,
then read the files above. Commit per task. Run `go test ./...`, `bash -n identity/scripts/*.sh`,
and identity script tests before finishing.
```

---

## Decisions locked

1. **One Go service per bounded context.** Each service is a separate `cmd/<service>d`
   binary with its own Dockerfile, DB/role and Caddy prefix. Shared code lives in
   `internal/cloudsvc` (ticket/tenant/HTTP/middleware) and existing `internal/tickets`;
   services do not import each other's business packages.
2. **Ticket verification is the only game auth.** `cloudsvc` verifies `Authorization:
   Bearer <EdDSA ticket>` against the account JWKS, strictly checks `iss`, `aud ==
   service`, `tenant`, `title`, `sub`, `exp` (±60 s), `kid` and `alg`; the JWKS is cached
   up to 24 h and refreshed on `kid` miss (single-flight). Keycloak access tokens are
   accepted only for explicit admin/publisher read/import endpoints with `roles` claim.
3. **Route convention:** `/api/v1/<service>/*` specific Caddy handlers precede `/api/*`;
   services listen on `PLAYOS_HTTP_ADDR` inside the Compose network and are never
   published to the host.
4. **Database ownership:** one database and least-privilege role per service
   (`playos_<service>`); migrations are embedded, idempotent and run under
   `pg_advisory_lock`. `keycloak` and `playos_account` are read/write only by their own
   services.
5. **Service config:** `DATABASE_URL`, `PLAYOS_SERVICE_NAME`, `PLAYOS_TICKET_ISSUER`,
   `PLAYOS_TICKET_JWKS_URL` (default `${PLAYOS_TICKET_ISSUER}/api/v1/.well-known/jwks.json`),
   `PLAYOS_TENANTS`, `PLAYOS_HTTP_ADDR`, `PLAYOS_RATE_LIMIT_*`; config validation fails
   fast on missing required values.
6. **Backups discover service DBs.** `backup-postgres.sh` dumps `keycloak`,
   `playos_account` and every `playos_*` database present, keeping existing retention and
   mode-600 behavior; restore docs cover each database.
7. **Health and errors:** every service exposes `GET /healthz` (DB ping + readiness) and
   uses `{"error":"code","message":"..."}`; no raw ticket/secrets in logs or errors.

---

## Design

### `internal/cloudsvc` surface

```go
type Config struct {
    ServiceName string
    Issuer      string
    JWKSURL     string
    Tenants     map[string]string // tenant -> issuer
    Addr        string
}
type TicketClaims struct {
    Sub, Tenant, Title, Audience, ID string
    ExpiresAt time.Time
}
func LoadConfig() (Config, error)
func NewVerifier(ctx context.Context, cfg Config) (*Verifier, error)
func (v *Verifier) VerifyTicket(raw string) (TicketClaims, error)
func ServiceAuth(next http.Handler, v *Verifier, service string, requireTitle string) http.Handler
func WriteJSON(w http.ResponseWriter, status int, v any)
func WriteError(w http.ResponseWriter, status int, code, msg string)
func LimitRequests(next http.Handler, perMinute int) http.Handler
func RunMigrations(ctx context.Context, db *sql.DB, fsys fs.FS) error // advisory lock + ordered .sql
```

- `Verifier` parses compact JWS, resolves `kid` from JWKS (OKP/Ed25519), verifies
  signature, checks `alg=EdDSA`, `typ`, `iss`, `aud`, `tenant` is in config, `sub`/`title`
  slugs, `exp` and clock skew. Refresh JWKS once on unknown `kid` with single-flight.
- `ServiceAuth` injects verified claims into context and rejects mismatch between path
  `{title}` and ticket `title`. Handlers read claims from context only.
- A minimal probe handler `/api/v1/probe/whoami` (built only in tests or behind a
  `cmd/cloudprobe` test binary) proves the middleware end-to-end in Go tests.
- Unit tests generate Ed25519 keys, run a local `httptest` JWKS server, sign valid/expired/
  wrong-aud/wrong-tenant/wrong-title tickets and assert status codes and JSON errors.

### Database/role bootstrap

`identity/scripts/init-cloud-db.sh <service>` reads `PLAYOS_<SERVICE>_DB_PASSWORD` (or a
provided env var) and idempotently creates role/database `playos_<service>` via the
Postgres superuser in the container (`psql -U keycloak`); safe to re-run on the live VPS
and usable from `postgres/init/` wrappers for fresh volumes. No secret is printed.

### Docs and CI

`docs/cloud-services-selfhost.md`: architecture, env table, DB/role creation, migrations,
Compose/Caddy snippet, backup/restore, health checks, test commands, self-host steps.
Extend `.github/workflows/account.yml` or add `cloud-services.yml` to run `go test ./...`
plus `go vet`/build on the new package and scripts shell syntax; keep `identity.yml`
green.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `internal/cloudsvc` (ticket verifier/JWKS cache, tenant context, middleware, rate limit, migration runner), tests; `cmd/cloudprobe` or test handler; `identity/scripts/init-cloud-db.sh`; update `backup-postgres.sh` to dump all `playos_*` DBs; `docs/cloud-services-selfhost.md`; Caddy/Compose snippet docs; CI |
| `playos-spec` | Close-out: Result, Task statuses, links to the guide; no contract change unless discovered |
| `playos-refdistro` | Pin `playos-cloud` at close-out |

No `playos-platform-api`, `playos-shell`, `playos-samples` or image/Buildroot changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S109-T1 | Add `internal/cloudsvc` config, ticket verifier + JWKS cache/refresh, tenant checks, JSON helpers, rate limiter, auth middleware; unit tests with `httptest` JWKS and negative tickets | `playos-cloud` | done |
| S109-T2 | Add migration runner with advisory lock + a probe service/handler proving auth/migrations; `go test`/`go vet`/Docker build | `playos-cloud` | done |
| S109-T3 | Add idempotent `init-cloud-db.sh` and fresh-volume hook pattern; update `backup-postgres.sh` to discover/dump `playos_*` DBs, test script with temp databases | `playos-cloud` | done |
| S109-T4 | Write `docs/cloud-services-selfhost.md` (pattern, config, DB, routes, backup/restore, test/CI); update `AGENTS.md`; add CI job | `playos-cloud` | done |
| S109-T5 | Prove the pattern against the real identity stack: mint a ticket with `accountd` (or mock JWKS), call the probe through loopback/Caddy path ordering; record evidence | `playos-cloud` | done |
| S109-T6 | Secret/pin/config scans; `bash -n` all scripts; `test-public-config.sh`; full `go test ./...`; no secrets committed | `playos-cloud` | done |
| S109-T7 | Close-out: Result write-up, pins, roadmap status, memory map notes | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `internal/cloudsvc` verifies valid EdDSA tickets and rejects missing/malformed/expired/
   wrong-`aud`/wrong-`iss`/wrong-`tenant`/wrong-`title`/unknown-`kid` tickets with 401/403
   `unauthenticated`/`forbidden`; JWKS rotation is covered by a test (kid-miss refresh).
2. Tenant/title come solely from verified claims; a path/body tenant override is ignored;
   tests prove two tenants cannot read/write each other.
3. `init-cloud-db.sh` is idempotent, creates a database/role with the requested password
   without printing secrets, and works on an existing cluster.
4. `backup-postgres.sh` dumps `keycloak`, `playos_account` and any `playos_*` service
   databases, preserves mode-600/retention behavior, and passes a two-service test.
5. `docs/cloud-services-selfhost.md` documents env, DB, Compose/Caddy, migrations,
   backup/restore, health checks and tests; `AGENTS.md` points to it.
6. Go tests/vet/build and CI are green; all scripts pass `bash -n`; secret scan clean;
   probe call through the real stack/path ordering recorded.
7. Spec Result and pins updated by close-out.

---

## Test Strategy

- **Go unit/integration (`go test ./...`):** signer/verifier positive and negative
  tickets, JWKS cache/rotation, tenant isolation, path/title mismatch, rate limiter,
  migration runner with a disposable Postgres container/`testcontainers`-free CI service
  if available (fallback: SQLite-free migration unit test + integration in Compose).
- **Script tests:** `bash -n`, `init-cloud-db.sh` idempotence against the local Compose
  Postgres, backup script dumps multiple DBs and prunes to retention.
- **Real stack / VPS:** optional loopback probe with a ticket minted by `accountd`;
  confirm Caddy route ordering does not shadow `/api/*`.
- **Device:** none; no hardware acceptance claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| JWKS/ticket verifier diverges from accountd | Reuse `internal/tickets` primitives; contract tests with real minted tickets; shared vectors |
| New service DB breaks fresh/volume init or backups | Idempotent init script + fresh init hooks; backup discovery tests; document manual command |
| Caddy route shadowing breaks existing `/api/*` | Route-specific handlers before generic `/api/*`; smoke test both paths |
| Secret leakage in logs/errors | Never log tickets/bodies; secret scan; error envelope only |
| Shared scaffold over-scoped | Deliver only auth/tenancy/DB/migration/rate-limit hooks; business endpoints belong to S110/S111 |

---

## Result

**Closed:** 2026-12-25 on `playos-cloud` (S109 scaffold commit).

- **`internal/cloudsvc`:** config loader/validation, Ed25519 ticket verifier with
  account-JWKS cache (24 h, forced refresh on `kid` miss, single-flight), `ServiceAuth`
  with claims context and path-title enforcement, JSON error envelope, per-minute rate
  limiter (tenant/account keys, IP fallback, 429 + `Retry-After`), PostgreSQL open/migration
  runner with advisory lock, health handler and a probe handler.
- **Database pattern:** `identity/scripts/init-cloud-db.sh` (idempotent role/database
  creation, least-privilege, PUBLIC connect revoked, no secret printing),
  `identity/postgres/init/02-cloud-service-dbs.sh` fresh-volume hook and
  `backup-postgres.sh` discovering/dumping every `playos_*` database.
- **Tests/evidence:** `go test ./...` + `go vet ./...` green in Go 1.22 container;
  `internal/cloudsvc` covers config validation, valid/expired/wrong-iss/aud/tenant/title/
  subject/lifetime tickets, JWKS rotation refresh, middleware 401/403/health, rate limit
  and migration-name ordering; migration runner integration passed against local
  PostgreSQL (`PLAYOS_TEST_DATABASE_URL`); `init-cloud-db.sh` was run twice idempotently
  and backup discovery dumped `keycloak`, `playos_account`, `playos_probe`; scripts pass
  `bash -n`/`sh -n`; CI `account.yml` now runs `go vet`, script checks and includes the
  new paths.
- **Docs:** `docs/cloud-services-selfhost.md` documents config, DB/role, Compose/Caddy
  ordering, backup/restore, tests and security; `AGENTS.md` points to the scaffold.
- **Pins:** `playos-refdistro` and `playos-memorymap` updated.

**S110/S111 are now unblocked** (both depend only on this scaffold).
