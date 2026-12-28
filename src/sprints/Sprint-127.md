# Sprint 127 — Cloud Saves and PlayOSUniverse SDK Expansion

**Goal:** Bring cloud saves to games with the same local-first, credential-free contract as
leaderboards/achievements: a self-hostable PlayOSUniverse save service, ticket-scoped
daemon access, additive `playos_cloud.h` save APIs, offline conflict-safe queueing, a
sample integration and deployment/docs — so players keep progress across devices and
reinstalls while games still work offline.

**Primary outcome:** a linked PlayOS player can call the SDK cloud-save API from a game to
upload/download/list/delete saved blobs under a game+profile scope; calls write local queue
state first and work offline/unlinked; the cloud service stores quota-bounded blobs per
account/tenant/game, enforces ticket auth and exposes conflict metadata; a sample and live
(or local Compose) round-trip prove upload→download→conflict/offline→second-device
visibility without exposing credentials.

**Status:** 🟡 Specified (2026-12-28) — implementation not started.

**Sequencing:** Requires S109 (Go service scaffold), S110/S111 (service auth pattern),
S112 (`playos_cloud.h` local-first queue), S25/S101/S102/S103 (account daemon, profiles,
durable store, public identity), S119/S121 only for docs; touches `playos-cloud`
(new service + daemon), `playos-platform-api`, `playos-tools`, `playos-samples`,
`playos-spec`, `playos-refdistro` (package/pins/image rebuild for daemon/libplayos),
`playos-memorymap`. No shell UI required.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-platform-api playos-cloud playos-tools playos-samples playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/cloud-services.md`, `platform-api.md` §5.10 `playos_cloud.h`,
`security-model.md`, `playos-platform-api/include/playos/playos_cloud.h`, `src/playos_cloud.c`,
`playos-cloud/AGENTS.md`, `playos-cloud/docs/cloud-services-selfhost.md`,
`playos-cloud/cmd/leaderboardd` + `internal/` pattern, `playos-cloud/daemon/` (C99
`playos-account`), `playos-cloud/identity/` compose/Caddy/realm/scripts,
`playos-samples/cloud-demo/`, `playos-tools/docs/cloud-services.md`, and
`playos-spec/src/sprints/Sprint-109.md`, `Sprint-110.md`, `Sprint-111.md`, `Sprint-112.md`.

### State of the world (condensed — still authoritative)

- `playos_cloud.h` currently exposes `playos_cloud_supported`,
  `playos_leaderboard_submit/get`, `playos_achievement_unlock/progress/list`, plus trusted
  shell `playos_cloud_service_ticket`/`playos_cloud_shell_get`. Game calls are local-first
  and derive `title` from the account daemon's game binding; no credentials/`/data/config`
  access in games.
- `playos-account` daemon (`playos-cloud/daemon/`) inherits `PLAYOS_ACCOUNT_FD`, obtains
  tickets via `accountd` for `(profile, account, game, service)` and returns tickets over
  the fd; `playos-cloud` runs Go services (`accountd`, `leaderboardd`, `achievementd`)
  with shared `cloudsvc` JWKS/ticket/tenant/Postgres/schema patterns and Caddy routes on
  `auth.playos.dev`. Games are sandboxed: writable only under their per-profile saves/cache
  paths; no `/data/config`, no direct sockets besides inherited fd.
- Cloud local-first state currently lives under `saves/.playos/cloud/` for leaderboards/
  achievements and uses atomic writes; `playos_storage_atomic_write`/S102 patterns exist.
  No game-facing cloud-save API/service exists yet.
- Identity/account stack: profiles are scoped by `profile_id`; tenant issuer config exists;
  account linking issues tickets; live stack on `auth.playos.dev` and self-host docs.
- `PLAYOS_API_VERSION` 1 / library 0.9.0/minor 9; additive symbols allowed under minor
  bump. `playos-cloud` daemon ships in the image via `playos-account`/refdistro packaging;
  changing daemon/libplayos requires pins and an image update, not a kernel change.

### Gotchas that will cost hours

- **Local-first and offline-safe:** every save call writes local durable state/queue
  before network; offline or unlinked must return a clear typed result and preserve the
  game’s data. Never block startup/render or lose a save because a ticket/network failed.
- **Never expose credentials or raw endpoints:** only `libplayos`/daemon ticket transport;
  games cannot read `/data/config`, token files or universe URLs. Derive tenant/profile/
  game identity server-side from the ticket binding; do not trust client-supplied IDs.
- **Conflict semantics must be explicit:** include version/etag/sha256 metadata; never
  silently overwrite a newer server blob. Define a deterministic conflict result/local
  copy strategy and test it; partial/corrupt uploads must not replace a good slot.
- **Size/quota/DoS bounds:** cap blob size, slot count, names, and request timeouts;
  validate paths/slot names; store metadata/quota per tenant/account/game; avoid unbounded
  Postgres bytea memory/backups (document retention/quotas and future object-store path).
- **Ticket audience/scopes:** mint tickets with a dedicated `cloudsaves` audience/service;
  a leaderboard/achievement ticket must not authorize save access and vice versa. Verify
  issuer/audience/tenant/account/game scoping; add negative tests.
- **Backup/restore and self-hosting:** new DB must integrate with `init-cloud-db.sh`,
  backup discovery and docs; migrations embedded/idempotent; Caddy route/security headers
  covered. Do not leak DB credentials in logs.
- **Image/package coupling:** `playos_cloud.h` addition needs platform-api library/image
  rebuild and pins; daemon changes need `playos-account` packaging/rebuild. Do not claim
  on-device cloud saves from host tests alone; record live/local-stack evidence and
  parked device checks accurately.
- **Generated SDK payloads** remain ignored; update committed scaffolding/docs/checker.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 127 — Cloud Saves and PlayOSUniverse SDK Expansion.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-127.md,
playos-spec/src/cloud-services.md and platform-api.md §5.10; read playos-platform-api
playos_cloud.h/src, playos-cloud AGENTS/docs, Go leaderboardd/internal patterns, daemon/
playos-account, identity compose/Caddy/realm, cloud-demo sample and Sprint-109/110/111/112.

WORK ISOLATED: implement in playos-platform-api, playos-cloud (new save service + daemon),
playos-tools, playos-samples, spec docs, refdistro packages/pins; close-out S127-T6 is
coordinator-owned. Do not change shell UI or add generic game networking.

DELIVERABLE: additive playos_cloud save API with local-first queue/conflict rules, daemon
ticket/transport support, self-hostable Go save service + Postgres schema/quotas/tests,
Compose/Caddy/docs/backups integration, sample + SDK docs/checker, local/live round-trip
evidence, and an image rebuild/pins plan; no credentials in game-visible paths.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-platform-api status -sb && git -C playos-platform-api log --oneline -3,
then read the files above. Commit per repo/task. Run Go vet/test, platform-api stub tests,
sample builds, doc checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **New additive save API in `playos_cloud.h` (names finalized in T1 with platform-api
   style):** slot-oriented game saves:
   - `int playos_cloud_save_list(const char *slot_prefix, char **json_out, size_t *len);`
   - `int playos_cloud_save_upload(const char *slot, const void *data, size_t len, char **json_out, size_t *json_len);`
   - `int playos_cloud_save_download(const char *slot, char **json_out, size_t *json_len);`
   - `int playos_cloud_save_delete(const char *slot);`
   Slot names are safe identifiers/length-bounded; payload is opaque bytes capped by a
   documented max (e.g. 4 MiB per slot, 32 slots/game/profile or explicit quota).
   Final signatures/shape documented in `platform-api.md` and a JSON result schema.
2. **Local-first/conflict model:** local state under the game saves dir
   (`saves/.playos/cloud/saves/…` + queue metadata) is authoritative for the game and is
   atomically written before network. Upload includes client version/sha256/base version;
   server returns conflict (`409`/typed code) when base is stale rather than overwriting;
   download returns metadata+payload; local conflict policy is explicit (keep local copy,
   expose conflict metadata, no silent data loss). Offline/unlinked returns local success/
   typed offline status and retries later.
3. **Service:** add a self-hostable Go `cloudsaves`/`saved` service using the S109 service
   pattern, Postgres tables for metadata/blobs or bounded storage, per-tenant/account/game/
   profile keys, quotas/rate/size limits, JWKS ticket auth with ecosystem `cloudsaves`
   audience, health endpoint, migrations, OpenAPI, Dockerfile, Compose/Caddy/backup/selfhost
   docs. Tenant isolation and negative auth tests mandatory.
4. **Daemon path:** `playos-account` returns/forwards tickets for the `cloudsaves` service
   for both game-bound and trusted-shell requests per existing pattern; no credentials in
   `libplayos`; reuse `PLAYOS_ACCOUNT_FD`/account.sock and offline queue semantics. No new
   game networking API; generic game HTTP remains out of scope.
5. **Manifest/API versioning:** no manifest schema requirement is needed for basic saves;
   any optional manifest field for save metadata is additive and validated. Keep
   `PLAYOS_API_VERSION` 1, bump library minor/pkg-config/docs additively; backward-compatible
   behavior for existing cloud-demo/leaderboards/achievements.
6. **No shell UI in this sprint:** cloud save visibility in shell is future work; cloud-demo
   and a small save sample prove the SDK path. Device/local-stack evidence recorded; any
   production deploy step explicitly parked if operator access is unavailable.

---

## Design

```text
game -> libplayos cloud save API
  -> atomic local state/queue in saves/.playos/cloud/
  -> ticket (PLAYOS_ACCOUNT_FD, game binding) -> cloudsaves service
  -> POST/GET/DELETE /api/v1/saves/<slot> with version/sha256 + bearer ticket
  -> Postgres metadata/blob (tenant/account/profile/game/slot)
  -> conflict -> 409 typed result -> local resolution
```

Service routes are behind Caddy at the existing universe origin; tickets use a dedicated
audience; every query is scoped by verified claims, never client IDs alone.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | Additive `playos_cloud` save symbols/implementation/stub/tests, local queue/conflict/error semantics, minor version/docs. |
| `playos-cloud` | New Go save service + Postgres/migrations/OpenAPI/Dockerfile/tests, daemon ticket/audience path, identity Compose/Caddy/init-db/backup/selfhost docs. |
| `playos-tools` | SDK docs/checker/version docs; cloud sample build/validation; package docs references. |
| `playos-samples` | Extend `cloud-demo` or add save sample with offline/conflict demonstration and docs. |
| `playos-spec` | `cloud-services.md`, `platform-api.md` §5.10, `security-model.md` if needed, close-out Result/roadmap. |
| `playos-refdistro` | Package/pin updates and image rebuild for daemon/libplayos; no kernel/defconfig change expected. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S127-T1 | Specify save API, slot/quota/conflict/offline semantics and service/ticket audience in spec/OpenAPI; add contract tests | `playos-spec`, `playos-platform-api` | not started |
| S127-T2 | Implement `cloudsaves` Go service, Postgres migrations/quotas/auth, Dockerfile/tests; add Compose/Caddy/init-db/backup docs | `playos-cloud` | not started |
| S127-T3 | Extend account daemon ticket routing/audience for cloudsaves and preserve offline/trusted-shell behavior | `playos-platform-api`, `playos-cloud` | not started |
| S127-T4 | Implement `playos_cloud` save API/local queue/conflict handling + stub/evdev tests | `playos-platform-api` | not started |
| S127-T5 | Extend cloud sample/docs/skills; run local/live-stack round-trip (upload/download/list/conflict/offline/auth negatives) | `playos-samples`, `playos-tools`, `playos-cloud` | not started |
| S127-T6 | Close-out: Result/evidence, image rebuild/pins, roadmap/STATUS/MODULES, parked device/deploy checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Additive `playos_cloud` save API compiles in stub and device builds; host tests cover
   slot validation, size limits, local-first writes, offline/unlinked queueing, conflict
   responses and delete; existing cloud APIs/tests remain green; ABI v1 unchanged.
2. Go service tests/vet pass with migrations, tenant/profile/account/game isolation,
   audience/role negatives, quota/size limits, backup/health docs; Compose/local stack
   smoke proves upload/list/download/delete and conflict semantics.
3. A linked account (live or documented local identity stack) round-trips a save from a
   game sample, syncs across two profile/device simulations, and preserves local progress
   offline; no credentials appear in game-writable paths/logs.
4. SDK docs/checker, sample builds, spec checks and mdbook pass; image package/pins
   updated for daemon/libplayos changes or explicitly parked with a rebuild plan.
5. Result records evidence, operator/deploy/device parked checks and pins.

---

## Test Strategy

- **Host:** platform-api CTest (stub/local queue/conflict/offline/auth-required errors);
  Go unit/integration tests with Postgres (or existing service fixture); Python CLI tests
  for any sample/helper; doc checker.
- **Local Docker/Postgres + Keycloak/account stack:** full ticket→save service round-trip
  with two profiles and conflict/offline cases; verify backup/restore discovery.
- **On device (ROG Ally):** optional dev-image deployment with updated daemon/libplayos;
  run save sample online/offline, verify local state survives reboot; park if image
  rebuild/deploy is unavailable and record exact hashes.
---

## Risks

| Risk | Mitigation |
|---|---|
| Silent data loss on sync conflicts | Version/sha256 base checks, explicit 409/conflict result, local copy preserved, atomic writes; tests for stale/large/corrupt uploads. |
| Unauthorized cross-profile/game/tenant access | Ticket audience + server-side claim scoping; negative auth tests; never accept client profile/game IDs unchecked. |
| Storage growth/backups bloat | Per-account/game/slot quotas and size caps, retention docs; bounded Postgres storage/object-store future note; backup discovery updated. |
| Offline/network failures hurt gameplay | Local-first queue before network, bounded timeouts, no launch/render blocking; tests for unlinked/offline states. |
| Image/package coupling overlooked | Plan/pin refdistro `playos-account`/platform-api rebuilds in close-out; device evidence explicitly tied to image hash. |
| Service scope creep into general networking | Keep only save APIs in this sprint; generic game HTTP remains future/ADR. |
