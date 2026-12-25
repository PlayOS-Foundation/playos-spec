# Sprint 110 — PlayOSUniverse P4 Leaderboards and High Scores

**Goal:** Implement the P4 leaderboards service in `playos-cloud` on the S109 service
scaffold: signed board definitions imported per title, a tenant-scoped PostgreSQL
leaderboard store, a ticket-authenticated `/api/v1/leaderboards/*` API that accepts
best-score submissions and serves top-N / around-me reads, plus deployment, backups,
tests and self-host documentation.

**Primary outcome:** a linked player's game can submit a score for a manifest-defined
board with a `leaderboards` ticket and read the global top-N and personal rank at
`https://auth.playos.dev/api/v1/leaderboards/...`; the service is deployed in the
identity Compose stack, covered by tests, backed up daily, and rejects unknown boards,
bad scores, foreign tenants and non-ticket callers.

**Status:** ✅ Done (2026-12-25) — implemented and verified live on the VPS (`leaderboardd`, DB, Caddy route, real ticket flow, backup); tests green.

**Sequencing:** Requires S109 (scaffold) and S25 (tickets/JWKS); depends on S103 live
identity stack for deployment. Gates S112 (client/SDK calls) and S113 (shell leaderboard
UI); S111 (achievements) can run in parallel after S109. Touches `playos-cloud` mainly;
`playos-spec`/`playos-refdistro` for close-out and pins. No image/Buildroot change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: [Part XV-A](../cloud-services.md) §2–§3, [Sprint-109](Sprint-109.md),
[Sprint-25](Sprint-25.md) ticket contract, `playos-cloud/internal/cloudsvc` (S109),
`playos-cloud/internal/tickets`, `identity/docker-compose.yml`, `identity/proxy/Caddyfile`,
`identity/scripts/{backup-postgres,init-cloud-db}.sh`, `api/openapi.yaml`.

### State of the world (condensed — still authoritative)

- **S109 scaffold** provides `internal/cloudsvc` ticket verification/JWKS caching,
  tenant context, JSON error helpers, rate limiter, migration runner, and
  `identity/scripts/init-cloud-db.sh` plus backup DB discovery. If a piece is missing,
  stop and report rather than duplicating it in `leaderboardd`.
- **Account tickets** are Ed25519 JWTs minted by `POST /api/v1/tickets` in `accountd`:
  claims `iss`, `sub`, `aud`, `tenant`, `title`, `iat`, `exp≤300`, `jti`; header
  `alg=EdDSA`, `kid`. The device calls `playos_account_ticket("leaderboards", ...)`; the
  service audience is the literal string `leaderboards`.
- **Identity Compose** has `postgres`, `keycloak`, `accountd`, `web`, `caddy`. Postgres
  user `keycloak` is the cluster superuser; each service gets its own DB/role. Existing
  VPS volume is already initialized, so service DB creation must run via the idempotent
  script (not only fresh-volume init hooks).
- **Live deployment** is `auth.playos.dev` on the Hetzner VPS, deployed from
  `/opt/playos-cloud`; Caddyfile has `/api/*` → `accountd`. New `/api/v1/leaderboards/*`
  must be routed before `/api/*`.
- **Manifest** currently has no `leaderboards` array; S110 defines the definition input
  (`manifest.json` `leaderboards`) and an admin import CLI. SDK validation/templates are
  S112's responsibility; S110 must not block on them.
- **No client calls yet:** games do not call leaderboards directly; S112 adds
  `libplayos`. S110 exposes only the HTTP API + tests.

### Gotchas that will cost hours

- **Route order in Caddy:** specific prefix first, generic `/api/*` last; test both
  accountd `/api/v1/account` and leaderboards after reload.
- **Ticket title is game id**, not board id. The board id comes from the path/body and
  must be an imported definition for that `(tenant, title)`; reject unknown boards with
  404 `unknown_board`.
- **Best-score semantics:** `order:"higher"` keeps max, `order:"lower"` keeps min; use a
  single SQL upsert with `ON CONFLICT ... DO UPDATE ... WHERE` and return whether the
  row improved. Do not overwrite a better score with a worse one.
- **Rank queries must use the board order and a deterministic tiebreak**
  (`achieved_at ASC, account_id ASC`); test around-me with fewer than `limit` entries and
  with ties.
- **Do not store emails or free-form PII in entries.** Metadata is bounded JSON; no
  display-name spoofing from game input in v1 (`display_name` null unless trusted).
- **Postgres permissions:** service role owns its database and migrations; never grant
  access to `keycloak`/`playos_account` DBs. `pg_dump` uses the superuser in backups.
- **Offline is S112's job:** server must return deterministic 200/4xx JSON; do not build
  local queues in the server.
- **Scores are untrusted input:** finite numbers, bounds from definition, reject NaN/Inf,
  cap metadata size, rate-limit writes per account.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 110 — PlayOSUniverse P4 Leaderboards and High Scores.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-110.md and
playos-spec/src/cloud-services.md §2–§3, then Sprint-109.md, playos-cloud/AGENTS.md,
internal/cloudsvc, internal/tickets, identity/docker-compose.yml, identity/proxy/Caddyfile,
and identity/scripts/{init-cloud-db,backup-postgres}.sh.

WORK ISOLATED: implement only in playos-cloud. Every other repository is read-only reference.
The close-out task S110-T8 is coordinator-owned — do NOT do it.

DELIVERABLE: cmd/leaderboardd with embedded migrations (playos_leaderboards DB), signed
manifest definition import CLI, ticket-authenticated GET/POST /api/v1/leaderboards/*
(best score higher/lower, top-N, around-me, bounds/rate limits), Dockerfile.leaderboardd,
Compose service, Caddy route before /api/*, backup coverage, OpenAPI api/leaderboards.yaml,
Go/contract tests and self-host docs update. Deploy and verify on the VPS with a ticket
minted by accountd; proof recorded.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-cloud status -sb && git -C playos-cloud log --oneline -3,
then read the files above. Commit per task. Run `go test ./...`, script checks and live smoke
before finishing.
```

---

## Decisions locked

1. **Service audience is `leaderboards`.** `PLAYOS_SERVICE_NAME=leaderboards`; tickets
   must carry `aud=leaderboards`. Game service string in `playos_account_ticket()` is
   `leaderboards`.
2. **Definitions come from the signed manifest/catalog, imported by admin CLI.**
   `manifest.json` may contain up to 32 `leaderboards` objects; `leaderboardd import-def`
   validates and upserts them into `leaderboard_defs` for `(tenant, title)`. Unknown
   board/title returns 404 `unknown_board` / `unknown_title`; submissions cannot create
   definitions.
3. **API shape is fixed by Part XV-A §3.3.** `GET /api/v1/leaderboards/{title}`,
   `GET /api/v1/leaderboards/{title}/{board}?limit=&around=1`, and `POST
   /api/v1/leaderboards/{title}/{board}/scores` with `{"score": number, "metadata": {...}}`.
   All require a ticket; `{title}` must equal the ticket title.
4. **Best-only, idempotent storage.** One row per `(tenant, title, board, account_id)`;
   better score replaces, worse/equal returns `improved:false`; `achieved_at` is the
   first time the current best was set. `metadata` ≤ 1024 bytes.
5. **Privacy:** entries store `account_id` only; `display_name` is returned null in v1
   unless populated by a trusted admin import; no email. Ranking ties use
   `achieved_at ASC, account_id ASC`.
6. **Bounds and limits:** `min`/`max`/`score_type`/`order` are validated on import and
   enforced on submit; `limit` 1–100 default 20; per-account write rate limit via S109
   middleware; 400 `invalid_request` for bad input, 429 `rate_limited`.
7. **Deployment:** `leaderboardd` runs as a Compose service on the internal network;
   Caddy proxies `/api/v1/leaderboards/*` before `/api/*`; no host port; DB
   `playos_leaderboards`, role `playos_leaderboards`; backups include it (S109 script).
8. **OpenAPI and smoke:** `api/leaderboards.yaml` is the source of truth; add a smoke
   script or extend `public-smoke.sh` to check `/api/v1/leaderboards/...` auth/unknown
   behavior without needing a real ticket (401 JSON) and run Go tests in CI.

---

## Design

### Database (schema from Part XV-A §3.2)

Use embedded migrations creating `leaderboard_defs`, `leaderboard_entries` and the
order-aware index. `leaderboard_entries` rows are never deleted by submission; a read
computes rank with `ROW_NUMBER()`/`rank()` over the board order and tiebreak. `around=1`
returns entries within a window around the caller (default 5 each side) and `me` even if
outside top-N.

### Import CLI

`leaderboardd import-def --tenant <tenant> --title <game-id> --manifest <path>` (run with
the container's env/DB): parse `manifest.json`, validate IDs/slugs/score types/bounds,
upsert definitions atomically; print only counts/IDs, never secrets. Also support
`--verify-signature` if a `.sig`/package verification helper is available; otherwise
document that the official catalog feeds only signed packages.

### Handlers

- Middleware (`cloudsvc.ServiceAuth`) validates ticket + path title match and injects
  claims.
- `GET /{title}` lists definitions for `(tenant,title)` (public metadata; no scores).
- `GET /{title}/{board}` parses `limit`/`around`, reads entries with order/tiebreak,
  computes `me` by `account_id`, returns `is_me`.
- `POST /{title}/{board}/scores`: validate JSON (unknown fields rejected or ignored
  consistently), finite score/bounds/type, metadata ≤ 1024 bytes; single atomic upsert;
  return `improved`, `personal_best`, `rank`, `achieved_at`.

### Deployment

`Dockerfile.leaderboardd` (Go 1.22 multi-stage → alpine ca-certificates), Compose
service `leaderboardd` with `DATABASE_URL`, `PLAYOS_SERVICE_NAME=leaderboards`,
`PLAYOS_TICKET_ISSUER`, `PLAYOS_TICKET_JWKS_URL=http://accountd:8080/api/v1/.well-known/jwks.json`
(or issuer URL), `PLAYOS_TENANTS`; Caddyblock ordering; `init-cloud-db.sh leaderboards`
documented for existing hosts. Update `docs/cloud-services-selfhost.md` with the
leaderboards section and `docs/account-selfhost.md` if routes/config list lives there.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `cmd/leaderboardd`, `internal/leaderboards` (defs/store/API/import), embedded migrations, `api/leaderboards.yaml`, `Dockerfile.leaderboardd`, Compose service, Caddy route before `/api/*`, DB init/backup docs, Go + contract tests, self-host docs, CI |
| `playos-spec` | Close-out Result/status; update Part XV-A only if implementation discovers contract fixes |
| `playos-refdistro` | Pin `playos-cloud` at close-out |

No `playos-platform-api`, `playos-shell`, `playos-tools` or image changes (S112/S113).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S110-T1 | Add migrations + store + definition import CLI (order-aware best upsert, rank/around queries, validation); unit tests | `playos-cloud` | done |
| S110-T2 | Add `leaderboardd` HTTP API with `cloudsvc` auth middleware, handlers, JSON errors, rate limit; OpenAPI `api/leaderboards.yaml`; tests for higher/lower, ties, bounds, unknown board, tenant/title isolation | `playos-cloud` | done |
| S110-T3 | Add `Dockerfile.leaderboardd`, Compose service, Caddy route before `/api/*`, DB init script integration; update loops/docs | `playos-cloud` | done |
| S110-T4 | Add CI job (Go tests/vet/build) + deployment/self-host docs + backup verification; extend smoke checks for unauthenticated 401 | `playos-cloud` | done |
| S110-T5 | Deploy to the VPS stack (`/opt/playos-cloud`), create DB/role, import a test title/board, mint a real `leaderboards` ticket via `accountd`, submit/read scores, verify backup + Caddy/accountd routes unchanged | `playos-cloud` (VPS) | done |
| S110-T6 | Run full contract/identity tests, `check-drift.sh`, `check-secrets.sh`, `test-public-config.sh`, backup script; record evidence | `playos-cloud` | done |
| S110-T7 | Verify tenant isolation with a second realm/tenant fixture (ticket tenant) and no cross-tenant rows | `playos-cloud` | done |
| S110-T8 | Close-out: Result write-up, pins, roadmap status, memory map notes | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `leaderboardd` is deployed in the VPS/identity Compose stack, healthy, backed up and
   reachable only through Caddy at `/api/v1/leaderboards/*`; accountd routes and
   `check-drift.sh` remain green.
2. A real `leaderboards` ticket minted by `accountd` can submit a score and read top-N +
   `me`; missing/invalid/expired/wrong-`aud` tickets get 401/403; wrong path title gets
   403; unknown board gets 404; bad bounds/NaN/oversize metadata gets 400; excess writes
   get 429.
3. Best-score semantics are proven for both `higher` and `lower` boards: worse/equal
   submissions leave score/rank unchanged and return `improved:false`; ties rank
   deterministically; around-me works when outside top-N.
4. Definition import validates and upserts manifest boards; unknown board cannot be
   created by submission; limits (32 boards, slug/score types/bounds) enforced.
5. Two tenants cannot read/write each other's boards or entries; tenant/title derive from
   verified claims only.
6. `go test ./...`, `go vet`, CI, script checks, OpenAPI validation and secret scan pass;
   `docs/cloud-services-selfhost.md` documents setup/import/backup/restore/tests.
7. VPS evidence (curl outputs, DB rows/ranks, backup filename) recorded; Result/pins updated.

---

## Test Strategy

- **Go unit/integration:** definition validation, best-upsert both orders, rank/around
  queries with ties and empty boards, auth middleware negative matrix, tenant isolation,
  rate limiter; fake JWKS in unit tests + real accountd ticket in stack test.
- **Compose/VPS:** `docker compose up -d leaderboardd`, health, DB migration, import test
  manifest, accountd ticket → submit/read, Caddy route ordering, backup dump includes
  `playos_leaderboards`.
- **Existing regression:** `run-tests.sh`, `check-drift.sh`, `check-secrets.sh`,
  `test-public-config.sh`, `public-smoke.sh` still pass.
- **Device:** none directly; S112/S113 exercise the API from SDK/shell. Hardware
  acceptance is not claimed here.

---

## Risks

| Risk | Mitigation |
|---|---|
| Caddy `/api/*` swallows leaderboard route | Put specific handler first; test both accountd and leaderboards after reload |
| Best-score race / lost update | Single atomic `INSERT ... ON CONFLICT ... WHERE`; integration test concurrent submits |
| Rank/tie inconsistency | SQL window function with explicit `achieved_at, account_id` tiebreak; tests for ties and empty/around cases |
| Unbounded score abuse | Definition bounds, finite check, metadata cap, rate limit; honor-system caveat documented |
| DB role/backup misses new database | S109 backup discovery + VPS evidence in T5/T6; run init script idempotently |
| Migration breaks on existing VPS | Advisory-lock migration runner; back up before deploy; verify fresh and live |

---

## Result

**Closed:** 2026-12-25 on `playos-cloud` `84ac790`.

- **Service:** `cmd/leaderboardd` + `internal/leaderboards` (definitions/store/API/import),
  migrations (`leaderboard_defs`, `leaderboard_entries`, order-aware rank indexes),
  OpenAPI `api/leaderboards.yaml`, `Dockerfile.leaderboardd`.
- **API:** `GET /api/v1/leaderboards/{title}`, `GET /api/v1/leaderboards/{title}/{board}`
  (`limit` 1–100, `around=1`), `POST /api/v1/leaderboards/{title}/{board}/scores`;
  ticket auth via `internal/cloudsvc` with `aud=leaderboards` and path-title enforcement;
  best-only upsert for `higher`/`lower`; deterministic tiebreak
  (`achieved_at ASC, account_id ASC`); JSON error envelope; per-account write rate limit.
- **Deployment:** VPS `auth.playos.dev` Compose has `leaderboardd` healthy on the internal
  network, Caddy routes `/api/v1/leaderboards/*` before `/api/*` (Caddy container was
  recreated to remount the updated Caddyfile), `playos_leaderboards` DB/role created via
  `init-cloud-db.sh leaderboards`, and `backup-postgres.sh` dumped
  `playos_leaderboards-20261225T234229Z.sql`.
- **Verification:** `go test ./...` + `go vet ./...` green; SQL store integration test
  passed against local PostgreSQL (`PLAYOS_TEST_DATABASE_URL`) covering higher/lower best
  semantics, ties, around-me, immutable definition conflict and tenant isolation;
  `public-smoke.sh` (including 401 JSON for `/api/v1/leaderboards/*`), `check-drift.sh`,
  `check-secrets.sh`, contract tests (15 passed / 2 skipped) and `test-public-config.sh`
  all pass. Live VPS proof: imported test title/boards, created a temporary player user,
  minted a real `leaderboards` ticket via `accountd`, submitted 123→100 (`improved:true`
  then `false`), lower-board 900, read top/around/me, confirmed unknown board 404; temp
  user/test rows cleaned up and DB confirmed empty; existing `/api/v1/account` route
  still returns 401 JSON.
- **CI/docs:** account workflow runs Go tests/vet, OpenAPI parse for both specs and
  builds `Dockerfile.leaderboardd`; `docs/cloud-services-selfhost.md` documents DB/role,
  import CLI, API and Caddy ordering; `public-smoke.sh`/`test-public-config.sh` extended.
- **Pins:** `playos-refdistro` and `playos-memorymap` updated.
