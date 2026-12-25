# Sprint 111 — PlayOSUniverse P5 Achievements and Trophies

**Goal:** Implement the P5 achievements/trophies service in `playos-cloud` on the S109
service scaffold: signed achievement definitions imported per title, a tenant-scoped
PostgreSQL store for progress and idempotent unlocks, a ticket-authenticated
`/api/v1/achievements/*` API, plus deployment, backups, tests and self-host docs.

**Primary outcome:** a linked player's game can unlock or advance a manifest-defined
achievement with an `achievements` ticket, and read the per-title achievement list with
unlocked state/progress at `https://auth.playos.dev/api/v1/achievements/...`; unlocks
are monotonic/idempotent, unknown definitions/foreign tenants/non-ticket callers are
rejected, and the service is deployed, backed up and tested.

**Status:** ✅ Done (2026-12-25) — implemented and verified live on the VPS (`achievementd`, DB, Caddy route, real ticket flow, backup); tests green.

**Sequencing:** Requires S109 (scaffold) and S25 (tickets/JWKS); uses S103 deployment for
live proof. Gates S112 (client/SDK calls) and S113 (shell trophy UI); can run in parallel
with S110 after S109, coordinating Compose/Caddy merge order. Touches `playos-cloud`
mainly; `playos-spec`/`playos-refdistro` for close-out and pins. No image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: [Part XV-A](../cloud-services.md) §2 and §4, [Sprint-109](Sprint-109.md),
[Sprint-25](Sprint-25.md) ticket contract, `playos-cloud/internal/cloudsvc` (S109),
`internal/tickets`, `identity/docker-compose.yml`, `identity/proxy/Caddyfile`,
`identity/scripts/{backup-postgres,init-cloud-db}.sh`.

### State of the world (condensed — still authoritative)

- **S109 scaffold** provides `cloudsvc` ticket verification/JWKS caching, tenant
  context, JSON errors, rate limiter, migration runner, `init-cloud-db.sh` and backup DB
  discovery; use it rather than duplicating auth/DB logic.
- **Tickets:** Ed25519 JWTs from `accountd` (`POST /api/v1/tickets`) with `iss`, `sub`,
  `aud`, `tenant`, `title`, `iat`, `exp≤300`, `jti`; header `alg=EdDSA`, `kid`. Device
  calls `playos_account_ticket("achievements", ...)`; service audience is `achievements`.
- **Compose/Caddy:** `postgres`, `keycloak`, `accountd`, `web`, `caddy`; Caddy `/api/*`
  → `accountd`. Add `/api/v1/achievements/*` **before** `/api/*`. No host-published port.
- **Manifest** has no `achievements` array yet; S111 defines it and an admin import CLI.
  SDK manifest validation/templates come in S112.
- **No device/shell client yet:** S112 adds `libplayos` calls + local offline queue;
  S113 renders trophies in the shell. S111 is server + tests + deployment only.
- **Local-first contract:** unlocks are monotonic; repeated unlock is a successful no-op
  returning `first_time:false`. Progress is a monotonic high-water mark with no
  downgrade endpoint.

### Gotchas that will cost hours

- **Route order:** specific `/api/v1/achievements/*` before `/api/*`; test accountd
  `/api/v1/account` still works after Caddy reload.
- **Unknown achievement IDs are 404, not auto-created.** Only imported definitions are
  valid for the ticket's `(tenant, title)`.
- **Idempotency:** `INSERT ... ON CONFLICT DO NOTHING` on the unique unlock key; return
  the existing `unlocked_at` and `first_time:false`. Never delete unlocks; unlink/retry
  must not lose trophies.
- **Progress:** `progress = GREATEST(existing, value)`; reject NaN/Inf/negative/oversize
  values per definition; test repeated progress and overflow.
- **Do not leak hidden achievement names/descriptions to unlinked/public callers.** The
  list endpoint requires a ticket; hidden entries are returned masked or full only to
  authenticated callers per Part XV-A §4.3 (implement one consistent rule and test it).
- **Privacy:** no email in rows/responses; `account_id` only; metadata/icon path bounded.
- **DB ownership:** role owns `playos_achievements` only; migrations idempotent under
  advisory lock; backup script (S109) must include the new DB.
- **Game is untrusted:** unlock/progress events are honor-system v1; never gate
  entitlements/account status on them.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 111 — PlayOSUniverse P5 Achievements and Trophies.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-111.md and
playos-spec/src/cloud-services.md §2 + §4, then Sprint-109.md, playos-cloud/AGENTS.md,
internal/cloudsvc, internal/tickets, identity/docker-compose.yml, identity/proxy/Caddyfile,
and identity/scripts/{init-cloud-db,backup-postgres}.sh.

WORK ISOLATED: implement only in playos-cloud. Every other repository is read-only reference.
The close-out task S111-T8 is coordinator-owned — do NOT do it.

DELIVERABLE: cmd/achievementd with embedded migrations (playos_achievements DB), signed
manifest achievement definition import CLI, ticket-authenticated GET/POST
/api/v1/achievements/* (list, idempotent unlock, monotonic progress), Dockerfile.achievementd,
Compose service, Caddy route before /api/*, backup coverage, OpenAPI api/achievements.yaml,
Go/contract tests and self-host docs update. Deploy and verify on the VPS with an
achievements ticket minted by accountd; proof recorded.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-cloud status -sb && git -C playos-cloud log --oneline -3,
then read the files above. Commit per task. Run `go test ./...`, script checks and live smoke
before finishing.
```

---

## Decisions locked

1. **Service audience is `achievements`.** `PLAYOS_SERVICE_NAME=achievements`; tickets
   carry `aud=achievements`.
2. **Definitions from signed manifest/catalog via admin CLI.** `manifest.json` may
   contain up to 128 `achievements` objects (`id`, `name`, `description`, `icon`,
   `hidden`, `points`, `target`); `achievementd import-def` validates/upserts into
   `achievement_defs`. Unknown achievement/title → 404 `unknown_achievement` /
   `unknown_title`; no auto-create.
3. **API shape fixed by Part XV-A §4.3.** `GET /api/v1/achievements/{title}`,
   `POST /api/v1/achievements/{title}/{id}/unlock`, `POST
   /api/v1/achievements/{title}/{id}/progress` with `{"value": number}`; all require a
   ticket and `{title}` must equal ticket `title`.
4. **Monotonic/idempotent storage:** unique `(tenant,title,achievement_id,account_id)`;
   unlock insert is idempotent (`first_time` false on repeat); progress is
   `GREATEST(existing, value)`; unlocks are never deleted.
5. **Privacy:** `account_id` only, no email; response fields as in Part XV-A §4.3;
   hidden-achievement masking rule tested (choice: return definitions only to
   authenticated ticket holders; client masks hidden names until unlocked).
6. **Bounds:** IDs/slugs; `points`/`target` non-negative finite; `icon` relative asset
   path bounded; reject invalid definitions at import and invalid values at submit.
7. **Deployment:** Compose service `achievementd`, internal network only, Caddy prefix
   before `/api/*`, DB/role `playos_achievements`, backup coverage, `api/achievements.yaml`
   OpenAPI, smoke check for 401 JSON unauthenticated.
8. **No client/UI in this sprint:** S112 provides `libplayos` and offline queue; S113
   renders trophies. Service responses must be stable JSON for both.

---

## Design

### Database (schema from Part XV-A §4.2)

Migrations create `achievement_defs`, `achievement_progress`, `achievement_unlocks` with
composite keys. `GET` joins definitions with progress/unlocks for the ticket account;
hidden entries are masked until unlocked (server can return `name:null`/`description:null`
for hidden+locked or full; choose one and document, consistently with Part XV-A).
`unlock` transaction: read def → insert unlock `ON CONFLICT DO NOTHING` → return
`first_time`, `unlocked_at`, `points`, `total_points` (sum of unlocked points for title).
`progress`: validate number, upsert `GREATEST`, return `{progress,target,unlocked}`.

### Import CLI and deployment

`achievementd import-def --tenant <tenant> --title <game-id> --manifest <path>` validates
and upserts definitions; prints counts/IDs only. `Dockerfile.achievementd` Go 1.22
multi-stage; Compose service with `DATABASE_URL`, `PLAYOS_SERVICE_NAME=achievements`,
issuer/JWKS/tenants; Caddy route before `/api/*`; `init-cloud-db.sh achievements`;
extend `docs/cloud-services-selfhost.md` and backup verification.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `cmd/achievementd`, `internal/achievements` (defs/store/import/API), migrations, `api/achievements.yaml`, `Dockerfile.achievementd`, Compose service, Caddy route before `/api/*`, DB/backup/docs, Go + contract tests, CI |
| `playos-spec` | Close-out Result/status; contract fixes only if implementation requires |
| `playos-refdistro` | Pin `playos-cloud` at close-out |

No `playos-platform-api`, `playos-shell`, `playos-tools` or image changes (S112/S113).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S111-T1 | Add migrations + store + manifest import CLI (definition validation, idempotent unlock, monotonic progress, total points); unit tests | `playos-cloud` | done |
| S111-T2 | Add `achievementd` HTTP API with `cloudsvc` auth middleware (list, unlock, progress), JSON errors, rate limit; OpenAPI `api/achievements.yaml`; tests for idempotence, progress, unknown IDs, hidden masking, tenant/title isolation | `playos-cloud` | done |
| S111-T3 | Add `Dockerfile.achievementd`, Compose service, Caddy route before `/api/*`, DB init script integration; docs/backup updates | `playos-cloud` | done |
| S111-T4 | Add CI job + smoke checks (unauthenticated 401 JSON) + self-host docs; verify backup includes `playos_achievements` | `playos-cloud` | done |
| S111-T5 | Deploy to VPS, create DB/role, import a test title/definitions, mint an `achievements` ticket via `accountd`, unlock/progress/list, verify idempotence/total points + Caddy/accountd routes | `playos-cloud` (VPS) | done |
| S111-T6 | Run full identity/contract/drift/secret tests and accept the negative matrix; record evidence | `playos-cloud` | done |
| S111-T7 | Tenant isolation + concurrent unlock race test (two realms/tickets / same unlock twice) | `playos-cloud` | done |
| S111-T8 | Close-out: Result write-up, pins, roadmap status, memory map notes | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `achievementd` deployed in the identity Compose stack, healthy, backed up and reachable
   only via Caddy at `/api/v1/achievements/*`; existing accountd/identity checks stay green.
2. A real `achievements` ticket can list definitions, unlock an achievement and advance
   progress; missing/invalid/expired/wrong-`aud` tickets get 401/403; path title mismatch
   gets 403; unknown achievement gets 404; bad values get 400; excess calls get 429.
3. Unlock is idempotent: repeated/concurrent unlock returns one persisted unlock with
   `first_time` true only once and stable `unlocked_at`/`unlocked_points`; progress never
   decreases; list reflects correct unlocked/progress/points for the account.
4. Import validates/upserts manifest achievements and enforces limits; submissions cannot
   create definitions; hidden entries are returned consistently per the locked rule.
5. Two tenants are isolated; tenant/title derive only from verified ticket claims; no
   email/PII stored or returned.
6. `go test ./...`, `go vet`, CI, OpenAPI/script checks, secret scan pass; self-host docs
   cover setup/import/backup/restore/tests.
7. VPS evidence (curl responses, DB rows, backup filename) recorded; Result/pins updated.

---

## Test Strategy

- **Go unit/integration:** definition validation/import, idempotent unlock + concurrent
  race, progress high-water mark, total points, hidden masking, auth negative matrix,
  tenant/title isolation, rate limiter; fake JWKS unit tests + real ticket stack test.
- **Compose/VPS:** `docker compose up -d achievementd`, DB migration, import test manifest,
  accountd ticket → unlock/progress/list, Caddy route ordering, backup includes
  `playos_achievements`.
- **Existing regression:** `run-tests.sh`, `check-drift.sh`, `check-secrets.sh`,
  `test-public-config.sh`, `public-smoke.sh`.
- **Device:** none; S112/S113 exercise from SDK/shell. No hardware acceptance claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Caddy `/api/*` swallows achievements route | Specific handler first; test both paths after reload |
| Duplicate unlock race | Unique key + `ON CONFLICT DO NOTHING`; concurrent test |
| Progress regression/overflow | `GREATEST` upsert + finite/bounds validation; unit tests |
| Unknown definitions auto-created or spoofed | Import-only definitions with admin CLI; reject unknown IDs |
| Hidden trophy leak | Consistent authenticated-list masking rule + test |
| DB/backup misses service DB | S109 backup discovery + VPS evidence in T4/T5 |
| Migration failure on live VPS | Advisory-lock runner, backup before deploy, test fresh + live |

---

## Result

**Closed:** 2026-12-25 on `playos-cloud` `9415079` (+ smoke URL fix commit).

- **Service:** `cmd/achievementd` + `internal/achievements` (definitions/store/API/import),
  migrations (`achievement_defs`, `achievement_progress`, `achievement_unlocks`),
  OpenAPI `api/achievements.yaml`, `Dockerfile.achievementd`.
- **API:** `GET /api/v1/achievements/{title}`,
  `POST /api/v1/achievements/{title}/{id}/unlock`,
  `POST /api/v1/achievements/{title}/{id}/progress`; ticket auth via `internal/cloudsvc`
  (`aud=achievements`, path-title match), rate-limited writes, JSON errors.
  Unlocks are idempotent (`first_time` true only once, stable `unlocked_at`),
  `total_points` is the account/title sum; progress is monotonic `GREATEST` bounded by
  `[0, target]`; hidden+locked entries are masked (`name/description/icon:null`) and
  unmasked after unlock.
- **Deployment:** VPS Compose has `achievementd` healthy on the internal network;
  Caddy routes `/api/v1/achievements/*` before `/api/*` (Caddy recreated to remount);
  `playos_achievements` DB/role created via `init-cloud-db.sh achievements`;
  `backup-postgres.sh` dumped `playos_achievements-20261225T234816Z.sql`.
- **Verification:** `go test ./...`/`go vet ./...` green; SQL integration test passed
  against local PostgreSQL (idempotent + concurrent unlock race, progress high-water,
  tenant isolation); live VPS proof with a real `achievements` ticket: list hidden masked,
  first-boss unlock `first_time:true` then `false` (10 pts), collector progress 50→20 stays
  50, progress 101 rejected 400, unlock collector total 35, list unmasked, unknown 404;
  temp user/rows cleaned (DB 0/0); `public-smoke.sh`, `check-drift.sh`,
  `check-secrets.sh`, `test-public-config.sh`, contract tests (15 passed / 2 skipped)
  all pass; existing accountd/leaderboards routes unchanged.
- **CI/docs:** account workflow parses `api/achievements.yaml` and builds
  `Dockerfile.achievementd`; `docs/cloud-services-selfhost.md` documents the service,
  hidden masking and CLI; smoke/config checks cover the route.
- **Pins:** `playos-refdistro` and `playos-memorymap` updated.
