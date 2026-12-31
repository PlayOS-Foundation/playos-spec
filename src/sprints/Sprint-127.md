# Sprint 127 — Cloud Saves and PlayOSUniverse SDK Expansion

**Goal:** Bring cloud saves to games with the same local-first, credential-free contract as
leaderboards/achievements: a self-hostable PlayOSUniverse `saves` service, ticket-scoped
daemon access, additive `playos_cloud.h` save APIs, an explicit version/sha256 conflict
model, offline queueing, a sample integration and deployment/docs — so players keep
progress across devices and reinstall while games still work offline.

**Primary outcome:** a linked PlayOS player can call the SDK cloud-save API from a game to
upload/download/list/delete/sync bounded save-slot blobs; calls write local queue state
first and work offline/unlinked; the `saves` service stores quota-bounded blobs per
tenant/account/game/slot, enforces ticket auth and returns conflict metadata; a sample and
local Compose round-trip prove upload→download→conflict→offline→second-device visibility
without exposing credentials.

**Status:** ✅ Done (2026-12-31). Implemented across `playos-platform-api` `0281208`,
`playos-cloud` `ef0b6cf`, `playos-samples` `673a0c8`, `playos-tools` `7e6e825`,
`playos-skills` `f659132`, `playos-spec` (this close-out) and `playos-refdistro`
package 0.12.0 + pins. See [Result](#result-2026-12-31).

**Sequencing:** Requires S109 (Go service scaffold), S110/S111 (service auth/storage
patterns), S112 (`playos_cloud.h` local-first queue + ticket transport), S25/S101/S102/S103
(account daemon, profiles, durable store, public identity), S124 (libplayos 0.11.0/minor 11
baseline). Touches `playos-cloud` (new `saves` service + identity wiring; **no daemon C
change expected**), `playos-platform-api` (save API + local state), `playos-tools`,
`playos-samples`, `playos-spec`, `playos-refdistro` (package version/pins/image rebuild
for libplayos 0.12.0), `playos-skills` and `playos-memorymap`. No shell UI, no manifest
schema change, no compositor/shell/kernel change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-platform-api playos-cloud playos-tools playos-samples \
  playos-spec playos-refdistro playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/cloud-services.md` (§1–§5), `platform-api.md` §5.10,
`playosuniverse.md` §4 P3 row, `playos-platform-api/include/playos/playos_cloud.h`,
`src/playos_cloud.c`, `src/playos_account.c`, `src/playos_device.c` (private SHA-256
pattern), `tests/test_cloud.c`; `playos-cloud/AGENTS.md`,
`docs/cloud-services-selfhost.md`, `internal/cloudsvc/{config,verify,http,ratelimit,db}.go`,
`cmd/leaderboardd/main.go`, `internal/leaderboards/{store,server,model,leaderboards_test}.go`,
`internal/leaderboards/migrations/0001_leaderboards.sql`,
`Dockerfile.leaderboardd`, `api/leaderboards.yaml`, `identity/docker-compose.yml`,
`identity/proxy/Caddyfile`, `identity/.env.example`,
`identity/scripts/{init-cloud-db,public-smoke,test-public-config,test-public-local,security-audit}.sh`,
`identity/postgres/init/02-cloud-service-dbs.sh`, `.github/workflows/{account,identity}.yml`,
`daemon/src/{main,jwt,config}.c`, `tests/daemon/test_integration.py`; `playos-samples/cloud-demo/`;
`playos-tools/docs/cloud-services.md`, `tools/check-sdk-docs.sh`; and Sprints
109–112, 124.

### State of the world (verified against code 2026-12-31)

- **libplayos is 0.11.0 / minor 11** (`playos-platform-api` HEAD `620b44e`,
  `PLAYOS_API_VERSION 1`, SONAME `libplayos.so.0`). S127 bumps to **0.12.0 / minor 12**;
  API 1 and SONAME 0 stay. Version texts live in CMake (project+target), `playos.h`,
  `sdk/pkgconfig/playos.pc`, platform-api AGENTS, `platform-api.md` §3/§5.10,
  `playos-tools/docs/{sdk,troubleshooting,sdl3-porting,cloud-services}.md`,
  `playos-tools/README.md`, `playos-samples/{sdk-reference,cloud-demo}/README.md`,
  `playos-skills/skills/playos/references/{sdk,marketplace}.md`,
  `playos-refdistro/br2-external/package/playos-platform-api/playos-platform-api.mk`
  (`0.11.0`), and `playos-tools/tools/check-sdk-docs.sh` (token `'0.11.0'`, sample README
  date `'2026-12-30'`).
- **`playos_cloud.h` / `playos_cloud.c` (Sprint 112):** public surface is
  `playos_cloud_supported()`, `playos_leaderboard_submit/get`,
  `playos_achievement_unlock/progress/list`, trusted-shell
  `playos_cloud_service_ticket`/`playos_cloud_shell_get`. Local-first files are
  `<saves>/.playos/cloud/{leaderboards,achievements}.json` (atomic writes); game calls use
  `cloud_context(NULL, service, ...)` → `playos__account_cloud_ticket(service,...,
  require_cloud=1)`; title is the daemon `TicketReply.title` or `PLAYOS_GAME_ID`; slug
  validator accepts `[a-z0-9._-]` (1..64). Transport: `http_call()` is POST-only when a
  body is present, response cap `1 MiB` (`http_write_cb`), `CLOUD_JSON_MAX` 16 KiB, connect
  2 s / write 2 s / read 5 s, status mapping 401/403→`-EACCES`, 404→`-ENOENT`,
  429→`-EAGAIN`, ≥500→`-ENETUNREACH`, other 4xx→`-EINVAL`. There is **no SHA-256 or
  base64 helper in the cloud module** (the SHA-256 implementation in `playos_device.c` is
  static), no save API, no PUT/DELETE support, and no >1 MiB response path.
- **Account ticket transport (`playos_account.c`):** `PLAYOS_ACCOUNT_TICKET_MAX` 1024;
  game request `{"v":1,"type":"Ticket","service":"<slug>"}` has **no title/profile**; the
  daemon derives profile/account/game from the bound process. Trusted shell
  `ServiceTicket` carries explicit `profile_id`/`service`/`title`. `TicketReply` carries
  `ticket`, `expires_in`, `base_url`, `title`; `ServiceTicketReply` carries `ticket` +
  `base_url`. Error codes map `unlinked`→`-ENOENT`, `denied`→`-EACCES`, etc.
- **Daemon/accountd are already generic for a new service:**
  `daemon/src/main.c` accepts any `valid_name_token(service)` on both game `Ticket` and
  shell `ServiceTicket`, caches per `(profile, account_id, game_id, service)`, verifies
  the returned ticket with `ticket_verify()` (`aud == service`, `title == game_id`,
  `iss`/`tenant`/`exp`), and returns `base_url`/`title`. `accountd POST /api/v1/tickets`
  signs any `nameRe` (`^[a-z0-9._-]{1,64}$`) `service` + `title` with claims
  `iss/sub/aud=service/tenant/title/iat/exp(300)/jti`; tenant comes from the access token,
  title from the daemon's game binding. `internal/httpapi/server_test.go` already uses
  `"cloud-saves"` as a test service string. **No daemon or accountd code change is
  required for `service: "saves"`** — add a positive daemon integration assertion and keep
  audience isolation enforced by each service's verifier. Do not add a service allowlist
  to accountd.
- **Go service pattern (`playos-cloud`):** `internal/cloudsvc` supplies
  `LoadConfig` (`DATABASE_URL`, `PLAYOS_SERVICE_NAME`, `PLAYOS_TICKET_ISSUER`,
  `PLAYOS_TICKET_JWKS_URL`, `PLAYOS_TENANTS`, `PLAYOS_HTTP_ADDR`,
  `PLAYOS_RATE_LIMIT_PER_MINUTE`, `PLAYOS_TRUST_FORWARDED`), `Verifier`
  (EdDSA/JWKS/aud/tenant/title/TTL ≤300 s), `ServiceAuth(next, v, service, "title")`
  (401/403 JSON envelope), `WriteJSON/WriteError`, `RateLimiter` (per `tenant/account`
  after auth or IP), `OpenDB`/`RunMigrations` (embedded SQL, advisory lock, idempotent),
  `HealthHandler`. `cmd/leaderboardd/main.go` is the main template (service-name check,
  migrate before listen, verifier/limiter, HTTP server timeouts 5/10/10/60 s, `/healthz`).
  Tests: `internal/*_test.go` uses an in-memory Store + signed tickets + `httptest`;
  `TestPostgresStoreIntegration` is gated on `PLAYOS_TEST_DATABASE_URL`. `Dockerfile.*`
  is multi-stage Go 1.22 → alpine, non-root `USER 65532:65532`, no host ports.
- **Identity integration points to touch for a new service:** `identity/docker-compose.yml`
  (postgres env passthrough near lines 33–35; service block modelled on `achievementd`:
  `<<: *default-hardening`, `cap_drop: [ALL]`, `read_only`, `tmpfs: [/tmp]`,
  `mem_limit/cpus/pids_limit`, `depends_on: postgres healthy/accountd started`,
  `expose: ["8080"]`, healthcheck, `networks: [identity]`; `caddy.depends_on` adds the new
  service healthy), `identity/proxy/Caddyfile` (route **before** `handle /api/*`),
  `identity/.env.example`, `identity/scripts/init-cloud-db.sh` (generic
  `PLAYOS_<SERVICE>_DB_PASSWORD` → `playos_<service>`),
  `identity/postgres/init/02-cloud-service-dbs.sh` (auto from env),
  `identity/scripts/backup-postgres.sh` (auto-discovers `playos_%`),
  `identity/scripts/{public-smoke,test-public-config,test-public-local,security-audit}.sh`,
  `.github/workflows/{account,identity}.yml`, `docs/cloud-services-selfhost.md`,
  `docs/account-selfhost.md`, `docs/security-hardening.md` (service list),
  `api/*.yaml` OpenAPI. `security-audit.sh` currently checks ≥9 hardening services and a
  Dockerfile non-root loop (`Dockerfile`, `.web`, `.leaderboardd`, `.achievementd`) — add
  `Dockerfile.savesd` and the new service count.
- **Local full-stack test:** `identity/scripts/test-public-local.sh` boots a disposable
  Compose project (postgres+Keycloak+accountd+web+Caddy+services at `https://auth.lvh.me:18443`),
  runs contract tests and `public-smoke.sh`. `tests/identity/test_contract.py` has
  `password_grant(username, password, client_id="playos-device")`; a saves round-trip can
  mint a `playos-device` access token, call `POST /api/v1/tickets` on accountd for
  `service=saves`, then exercise `/api/v1/saves/*` through Caddy. `go version`
  1.22.2 and `docker` 29.7.2 are available on this host.
- **Sample:** `playos-samples/cloud-demo` is 1.0.1 (leaderboard + achievement demo) and is
  **not built or installed by `br2-external/package/playos-samples/playos-samples.mk`**
  (it is an SDK/deploy sample). Extend it to 1.0.2; validate via SDK builds and
  `playos deploy` to `/data/games/com.example.cloud-demo`; no new sample package entry is
  required. `playos-samples/AGENTS.md` and `playos-tools/docs/cloud-services.md` document
  it.
- **PlayOS manifest schema is unchanged** — slots are free-form runtime identifiers; no
  `saves` manifest field, validator or package-format change in S127.
- **Ally device state (2026-12-31):** dev image `dev-s124-20261230` on slot a (libplayos
  0.11.0, slot b S125 rollback). Cloud saves inside the sandbox need libplayos 0.12.0 in
  the image; the game can already write `<saves>/.playos/cloud/` (per-profile saves path)
  and use the inherited `PLAYOS_ACCOUNT_FD`; `playos deploy` installs only the game dir.

### Gotchas that will cost hours

- **Profile vs account scope:** a ticket carries `(tenant, sub=account_id, title)` — **no
  profile id**. Server keys are `(tenant, title, account_id, slot)`; the local profile is
  implicit in the per-profile account link and per-profile saves directory. Do not send or
  trust a client-supplied profile id. Two device profiles linked to the same account share
  cloud saves; different accounts are isolated. Update wording accordingly.
- **The daemon path is already generic.** Don't rewrite `playos-account` or accountd for
  `saves`; verify the existing `Ticket`/`ServiceTicket` forwarding with `service:"saves"`
  and audience/title negative tests in `tests/daemon/test_integration.py` and Go handler
  tests. Changing `http_call` must not regress leaderboard/achievement behaviour.
- **HTTP transport is POST-only and capped at 1 MiB.** Add method support (PUT/DELETE),
  a per-call response cap, and separate size budgets for saves (upload body ~5.6 MiB JSON
  base64; download/conflict response up to ~11.2 MiB with `previous_local_base64`; use a
  16 MiB save-response cap and a 6 MiB upload-body cap). Keep leaderboard/achievement
  caps unchanged. Do not use the 16 KiB `CLOUD_JSON_MAX` for saves.
- **JSON+base64 is the locked wire format for saves** (matches §2.3 JSON conventions; no
  raw octet-stream/header parsing): upload request
  `{"base_version":N,"sha256":"<64 lowercase hex>","payload_base64":"..."}`, responses
  carry `payload_base64`; server recomputes SHA-256 on decoded bytes and rejects mismatches;
  client verifies downloaded SHA/size before replacing local files. Reject non-canonical/
  invalid base64, wrong lengths and uppercase/non-hex sha.
- **Conflict handling is explicit and must never silently overwrite:** stale
  `base_version` → HTTP 409 `conflict` with `current` metadata. Local upload conflict keeps
  the local payload, sets `version=current.version` (the base for an acknowledged retry),
  `conflict=true`, clears `pending`, and returns `-EEXIST` plus a JSON `server` object. A
  later `upload` (same or merged data) then sends the new base and succeeds; `download`
  fetches the server copy, preserves the previous local payload
  (`conflicts/<slot>.local.bin` + `previous_local_base64` in the JSON), and resets local
  state to the server version. `sync` must **not** auto-retry conflict slots
  (`pending=false`).
- **Local files and crash safety:** payloads are raw bytes in
  `<saves>/.playos/cloud/saves/<slot>.bin`, metadata in `index.json`, tombstones in
  `deletes`, conflict copies in `conflicts/<slot>.local.bin`. Write every file via
  temp+fsync+rename; validate slots/prefixes before building paths; enforce ≤32 local
  slots and ≤4 MiB payload; drop index entries whose payload file is missing on load.
- **Offline/unlinked semantics differ by call:** `upload`, `delete`, `list` and `sync`
  return `0` with `"offline":true`/`pending` state when local state was recorded (matching
  existing cloud APIs); `download` offline returns the local payload+metadata with `0`, or
  `-ENOENT` when the slot has no local copy. Only validation/quota/local-I/O errors are
  negative except `upload` conflict `-EEXIST`, `download` missing `-ENOENT`, `delete`
  conflict `-EEXIST`, and server quota/size limits (`-ENOSPC`/`-EFBIG`).
- **Quotas and memory:** server slot cap 4 MiB decoded (`PLAYOS_SAVES_MAX_BYTES`), 32
  slots and 64 MiB total per `(tenant,title,account)` (`PLAYOS_SAVES_MAX_SLOTS`,
  `PLAYOS_SAVES_MAX_TOTAL_BYTES`), request body ≈ base64(max)+4 KiB; Go handler must use
  `http.MaxBytesReader` and reject before decoding unbounded memory; compose `mem_limit`
  for `savesd` 256m (base64 decode + JSON overhead). PostgreSQL `BYTEA` is bounded by the
  slot/quota checks and covered by the generic `playos_%` backup discovery; document the
  future object-store path.
- **Ticket audience isolation:** `playos-cloud` service verifier checks
  `aud=="saves"`; a leaderboards/achievements ticket must fail (401/403) on saves and a
  saves ticket must fail there — add both negative tests. Never accept a client-supplied
  tenant/title/account: use `ClaimsFromContext`, `{title}` must equal the ticket title
  (403 otherwise).
- **Identity wiring lockstep:** adding the service requires compose service + postgres
  env passthrough + caddy `depends_on` + Caddy route before `/api/*` + `.env.example` +
  `init-cloud-db.sh saves`/fresh hook/backup discovery + `public-smoke.sh` 401 check +
  `test-public-config.sh` route/env assertions + `test-public-local.sh` env +
  `identity.yml` env + `account.yml` OpenAPI/Dockerfile build + `security-audit.sh`
  service count/Dockerfile list + self-host docs. A missing Caddy route silently sends
  `/api/v1/saves/*` to accountd (404).
- **Version/checker traps (same as S124/S125):** bump 0.12.0/minor 12 across
  `playos-platform-api` CMake (project + target), `playos.h`, `playos.pc`, AGENTS, all
  version docs, `platform-api.md` §3/§5.10, refdistro package mk, `check-sdk-docs.sh`
  tokens (`'0.11.0'` → `'0.12.0'`, sample README date token if the date changes, new
  save symbols/type tokens). The symbol checker automatically requires every new
  `playos_*` function in `include/playos/*.h` to appear in `docs/api-reference.md`.
  `cloud-demo` README version/date and `sdk-reference` README libplayos version notes are
  also checked.
- **Sample is not in the image package:** `playos-samples.mk` does not build/install
  `cloud-demo`; device validation uses `make ally-build` (for libplayos 0.12.0) +
  `scripts/export-sdk.sh output/ally` + `playos deploy ../playos-samples/cloud-demo` and
  `games launch com.example.cloud-demo`. Do not claim cloud-demo ships in the image.
- **Local evidence needs real Postgres + tickets:** Go handler tests use an in-memory
  Store; `TestPostgresStoreIntegration` needs `PLAYOS_TEST_DATABASE_URL`; the Compose
  rehearsal (`test-public-local.sh`) provides accountd/Keycloak/Postgres/Caddy for the
  full ticket→save round-trip. Do not present handler tests as live-stack evidence.

---

## Locked API and rules (reviewed 2026-12-31)

### Public header additions (`include/playos/playos_cloud.h`)

```c
#define PLAYOS_CLOUD_SAVE_SLOT_MAX      64u
#define PLAYOS_CLOUD_SAVE_MAX_BYTES     (4u * 1024u * 1024u)  /* per slot, decoded */
#define PLAYOS_CLOUD_SAVE_MAX_SLOTS     32u
#define PLAYOS_CLOUD_SAVE_SERVICE       "saves"

int playos_cloud_save_list(const char *slot_prefix, char **json_out, size_t *len);
int playos_cloud_save_upload(const char *slot, const void *data, size_t len,
                             char **json_out, size_t *json_len);
int playos_cloud_save_download(const char *slot, char **json_out, size_t *json_len);
int playos_cloud_save_delete(const char *slot);
int playos_cloud_save_sync(char **json_out, size_t *json_len);
```

- Additive only: existing cloud symbols/signatures, `PLAYOS_API_VERSION 1`, SONAME
  `libplayos.so.0` unchanged; library bumps **0.11.0 → 0.12.0**, `PLAYOS_API_VERSION_MINOR`
  11 → 12. Headers stay C99 + C++11 `extern "C"`.
- `slot` and non-empty `slot_prefix` match `^[a-z0-9][a-z0-9._-]{0,63}$` (1..64 chars,
  no leading dot/slash, no path traversal); `slot_prefix` NULL/`""` means all slots.
  `len == 0` is a valid empty payload; `len > PLAYOS_CLOUD_SAVE_MAX_BYTES` → `-EFBIG`;
  `data == NULL && len > 0` → `-EINVAL`. `json_out` may be NULL (perform only); when
  non-NULL it is set to NULL on error and to a `malloc`'d JSON on success (`len` gets its
  byte length; caller frees).
- Common path/title resolution: `<saves>/.playos/cloud/saves/` from
  `playos_storage_get_saves_path()`; title from the daemon `TicketReply.title` or
  `PLAYOS_GAME_ID`; missing saves path or title → `-ENOTSUP`.

### Local state model (exact)

`<saves>/.playos/cloud/saves/index.json`:

```json
{
  "v": 1,
  "title": "com.example.game",
  "slots": {
    "autosave": {
      "version": 3, "sha256": "…64 hex…", "size": 1234, "updated_at": 1767225600,
      "pending": false, "conflict": false,
      "conflict_version": 0, "conflict_sha256": ""
    }
  },
  "deletes": { "old-slot": { "base_version": 2 } }
}
```

- `<slot>.bin` holds the local payload bytes; `version` is the last known server version
  (0 if never uploaded); `sha256`/`size`/`updated_at` (Unix seconds) describe the local
  payload; `pending` = queued upload; `conflict` = last upload hit 409 (local payload kept,
  `version` already bumped to the server version, `conflict_version`/`conflict_sha256`
  record the server copy); `deletes` holds pending delete tombstones.
- `conflicts/<slot>.local.bin` stores a previous local payload preserved by a conflicting
  `download` (fixed name per slot, overwritten by newer conflict copies).
- All payload/index writes are atomic (temp file + fsync + rename); at most 32 entries in
  `slots` (creating a 33rd → `-EFBIG`); index entries with a missing `.bin` are dropped on
  load; orphan `.bin` files without an index entry are ignored/cleaned on sync.
- Every slot transition: upload online success → `version=server.version`, server
  sha/size/updated_at, pending/conflict cleared; upload offline → pending=true;
  upload 409 → version=current.version, `conflict=true`, `conflict_version`/`conflict_sha256`
  set, pending=false, local `.bin`/sha/size unchanged; download → replace local with
  server copy after preserving dirty/conflicting payload, set server metadata, clear
  pending/conflict; delete local → remove slot + `.bin`, add tombstone with known version;
  delete server success/404 → remove tombstone; delete 409 → remove tombstone and return
  `-EEXIST` (local deletion stays; server newer copy remains); sync flushes tombstones then
  pending slots in sorted order.

### Function semantics (exact)

| Function | Rules |
|---|---|
| `playos_cloud_save_list(prefix, &json, &len)` | Local-first read. Validates prefix. If a ticket/transport is available, `GET /api/v1/saves/{title}` and merge: server slots with `local`/`pending`/`conflict` flags from the index; local pending slots absent on the server appended with `version:0, local:true, pending:true`; filter by prefix. On network/ticket failure return the local index slots with `"offline":true`. Always `0` when the local state can be read. JSON: `{"title","offline":bool,"count":N,"slots":[{"slot","version","sha256","size","updated_at","local":bool,"pending":bool,"conflict":bool}]}`. |
| `playos_cloud_save_upload(slot, data, len, &json, &len)` | Validates slot/size; checks local 32-slot cap; atomically writes `<slot>.bin` + index entry with local sha256/size/updated_at, `pending:true` (base `version` = last known server version, 0 for new). If online, `PUT /api/v1/saves/{title}/{slot}` with `{"base_version":version,"sha256":local_sha,"payload_base64":…}`. 200 → update version/sha/size/updated_at from server, pending=false, conflict cleared, return 0 with `{"slot","status":"synced","version","sha256","size","pending":false,"offline":false}`. Offline/unlinked/other network failure → return 0 with `{"slot","status":"queued","version","sha256","size","pending":true,"offline":true}`. 409 conflict → keep local payload, set `version=server.version`, `conflict=true`, `conflict_version`/`conflict_sha256`, pending=false; return `-EEXIST` with `{"slot","status":"conflict","conflict":true,"local_preserved":true,"version":<base>,"sha256":<local>,"size":<local>,"pending":false,"offline":false,"server":{"version","sha256","size","updated_at"}}`. 413 `too_large` → `-EFBIG`; 409 `quota_exceeded` → `-ENOSPC`; 400 `checksum_mismatch` → `-EIO`; local I/O → `-EIO`/`-ENOSPC`. |
| `playos_cloud_save_download(slot, &json, &len)` | Validates slot. Online `GET /api/v1/saves/{title}/{slot}`; 200 → verify decoded size ≤ max and sha256 equals response `sha256`; if a local slot exists with pending/conflict or a different sha, copy previous local payload to `conflicts/<slot>.local.bin` and set `local_preserved:true`; atomically replace local `.bin` + index metadata (server version/sha/size/updated_at, pending/conflict cleared), return 0 with `{"slot","version","sha256","size","updated_at","offline":false,"local_preserved":bool,"payload_base64":"…"}` plus `"previous_local_base64":"…"` when `local_preserved` is true. 404 → `-ENOENT` (local unchanged). Network/ticket failure → if local slot exists, return 0 with local metadata + `payload_base64` + `"offline":true`; otherwise `-ENOENT`. Integrity mismatch → `-EIO` without touching local. |
| `playos_cloud_save_delete(slot)` | Validates slot. Local slot exists: remove slot/`.bin`, write tombstone with known version; if online `DELETE /api/v1/saves/{title}/{slot}?base_version=N`: 2xx/404 → clear tombstone, 0; 409 conflict → clear tombstone, return `-EEXIST`; other network/ticket failure → keep tombstone, return 0. Local slot absent: if online send `DELETE` with `base_version=0` (204 absent → 0; 409 → `-EEXIST`); offline → 0. Local I/O error → negative errno. |
| `playos_cloud_save_sync(&json, &len)` | Flushes tombstones (sorted) then pending slots (sorted): `DELETE`/`PUT` with known base versions. Success → clear/update metadata; 409 → record conflict metadata/base (pending=false) and count `conflicts`; other failure → keep pending, set `offline:true` (continue bounded over ≤32 slots/deletes). Always returns 0 when local state is readable; JSON `{"synced":N,"conflicts":N,"pending":N,"offline":bool}` (`pending` = remaining uploads + deletes). |

### HTTP service contract (service name/audience `saves`, binary `savesd`)

All routes require `Authorization: Bearer <ticket>` with `aud=="saves"` and
`{title} == ticket.title`; tenant/account come only from verified claims
`(tenant, sub, title)`; JSON envelopes `{"error":"code","message":"..."}`; timestamps are
Unix epoch seconds integers; slot regex `^[a-z0-9][a-z0-9._-]{0,63}$`.

| Method | Path | Body / query | Response |
|---|---|---|---|
| `GET` | `/healthz` | — | `200 {"ok":true,"service":"saves"}` (503 on DB ping failure) |
| `GET` | `/api/v1/saves/{title}` | — | `200 {"title","slots":[{"slot","version","sha256","size","updated_at"}],"count":N,"total_bytes":N}` (empty list allowed) |
| `GET` | `/api/v1/saves/{title}/{slot}` | — | `200 {"slot","version","sha256","size","updated_at","payload_base64":"..."}`; `404 not_found` |
| `PUT` | `/api/v1/saves/{title}/{slot}` | `{"base_version":N,"sha256":"<64 hex>","payload_base64":"..."}` | `200 {"slot","version","sha256","size","updated_at"}`; `400 invalid_request`/`checksum_mismatch`; `413 too_large`; `409 conflict` + `{"error":"conflict","message":…,"current":{…}\|null}`; `409 quota_exceeded`; `429 rate_limited` |
| `DELETE` | `/api/v1/saves/{title}/{slot}?base_version=N` | query default `base_version=0` | `204` (also when absent); `400 invalid_request`; `409 conflict` + `current`; `429 rate_limited` |
| `GET` | `/api/v1/saves/{title}/…` | — | `401 unauthenticated` without/invalid ticket; `403 forbidden` title mismatch; `503 unavailable` JWKS/DB failure; `500 io` |

- Versioning: first successful create has `version=1`; each successful upload increments
  by 1. `base_version` must equal the current version for an existing slot, or be `0` when
  creating; otherwise `409 conflict` with `current` (or `null` when absent). A `PUT` never
  overwrites a stale base.
- Server config: `PLAYOS_SERVICE_NAME=saves`; `PLAYOS_SAVES_MAX_BYTES` default 4194304
  (validated 1..16777216), `PLAYOS_SAVES_MAX_SLOTS` default 32 (1..128),
  `PLAYOS_SAVES_MAX_TOTAL_BYTES` default 67108864 (≥ max bytes),
  `PLAYOS_SAVES_RATE_LIMIT_PER_MINUTE` default 120 (0 disables; applies to PUT/DELETE).
  Upload body limit `base64.StdEncoding.EncodedLen(max_bytes)+4096` (≈ 5.6 MiB at
  default); reject decoded payload > max (413), invalid base64/fields (400), non-hex/
  mismatch sha (400), creating beyond max slots or total quota (409 quota_exceeded).
- PostgreSQL schema (database/role `playos_saves`, migration
  `internal/saves/migrations/0001_saves.sql`):

```sql
CREATE TABLE IF NOT EXISTS save_slots (
    tenant      TEXT NOT NULL,
    title       TEXT NOT NULL,
    account_id  TEXT NOT NULL,
    slot        TEXT NOT NULL,
    version     INTEGER NOT NULL CHECK (version >= 1),
    sha256      TEXT NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    size        INTEGER NOT NULL CHECK (size >= 0 AND size <= 16777216),
    payload     BYTEA NOT NULL,
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant, title, account_id, slot)
);
CREATE INDEX IF NOT EXISTS save_slots_updated
    ON save_slots (tenant, title, account_id, updated_at DESC);
```

  `PutSlot` runs in one transaction (`SELECT … FOR UPDATE` on the slot, base check, quota
  check, insert/update with `version+1`); `DeleteSlot` enforces the base check in a
  transaction; `GetSlot`/`ListSlots` scope by `(tenant, title, account_id)`.
- `api/saves.yaml` OpenAPI documents every route/status/schema; `Dockerfile.savesd`
  follows the non-root 65532 multi-stage pattern.

### Capability, service and sample rules

- No manifest/package schema change; no new sample package entry. Extend
  `playos-samples/cloud-demo` to **1.0.2** with a saves section that writes/reads a slot
  payload (upload/list/download/delete/sync result printed) and documents offline
  behaviour; update `cloud-demo/README.md`, `sdk-reference/README.md` version notes, and
  `playos-samples/AGENTS.md` row/description. Desktop profile: `XDG_DATA_HOME` +
  `PLAYOS_GAME_ID=com.example.cloud-demo`; device: `playos deploy` to `/data/games`.
- `playos-tools`: `docs/cloud-services.md` (save API, local-first files, conflict/sync
  behaviour, base64 JSON shape, service endpoints, sample instructions),
  `docs/api-reference.md` (5 functions + 4 macros + `PLAYOS_CLOUD_SAVE_*`),
  `docs/cookbook.md` (save snippet + lifecycle/conflict/sync guidance),
  `docs/sdk.md` (0.12.0/minor 12 + cloud save row), README/troubleshooting/sdl3-porting/
  cloud-services version strings, `sdk/pkgconfig/playos.pc` 0.12.0,
  `tools/check-sdk-docs.sh` tokens (`0.12.0`, README date, `playos_cloud_save_*`,
  `PLAYOS_CLOUD_SAVE_MAX_BYTES`), run SDK tests and checker.
- `playos-skills`: update `references/sdk.md` stack (0.12.0/minor 12, save API,
  cloud-demo) and `references/marketplace.md` libplayos version; refresh installed skill
  and run `scripts/check-repo.sh`.
- `playos-refdistro`: bump `playos-platform-api.mk` to 0.12.0; repo `cloud-demo` stays
  unshipped; local `output/ally` rebuild + `scripts/build-install-kernel.sh ally` +
  `scripts/export-sdk.sh output/ally` for sample/device validation; close-out pins for
  `PLAYOS_SPEC_COMMIT`, `PLAYOS_PLATFORM_API_COMMIT`, `PLAYOS_CLOUD_COMMIT`,
  `PLAYOS_TOOLS_COMMIT`, `PLAYOS_SAMPLES_COMMIT`; no kernel/defconfig change.
- `playos-spec`: `platform-api.md` §3/§5.10 (API/macros/semantics/errors/version),
  `cloud-services.md` new P3 saves section (routes/schema/offline/conflict/quotas),
  `playosuniverse.md` P3 row (replace stale "newest-wins + user choice" with the explicit
  base-version conflict model), `schemas/cloud-saves-result-v1.json` result schema, close-out
  Result/roadmap.

---

## Design

```text
game -> playos_cloud_save_{upload,download,list,delete,sync}()
  -> atomic local state: saves/.playos/cloud/saves/{index.json,<slot>.bin,conflicts/}
  -> ticket (PLAYOS_ACCOUNT_FD, service="saves", title=game binding)
  -> /api/v1/saves/{title}[/{slot}] (JSON + base64 payload, Bearer ticket)
  -> savesd -> Postgres save_slots (tenant,title,account_id,slot,version,sha256,payload)
  -> base_version mismatch -> 409 conflict{current} -> local conflict state / -EEXIST
```

The account daemon and accountd already forward `service:"saves"` tickets with
`base_url`/`title`; the service verifies `aud=="saves"`, `tenant`, `title` and path-title
equality. Local state is authoritative for the device; the service is a versioned sync
store. No new sandbox permissions, sockets or credentials are exposed to the game.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 127 — Cloud Saves and PlayOSUniverse SDK Expansion.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-127.md,
playos-spec/src/cloud-services.md, platform-api.md §5.10, playosuniverse.md §4 P3;
read playos-platform-api/include/playos/playos_cloud.h, src/playos_cloud.c,
src/playos_account.c, tests/test_cloud.c; playos-cloud AGENTS,
docs/cloud-services-selfhost.md, internal/cloudsvc/*, cmd/leaderboardd/main.go,
internal/leaderboards/*, identity compose/Caddy/env/scripts/workflows,
daemon/src/{main,jwt,config}.c, tests/daemon/test_integration.py;
playos-samples/cloud-demo; playos-tools/docs/cloud-services.md,
tools/check-sdk-docs.sh; Sprints 109-112 and 124.

WORK ISOLATED: implement additive playos_cloud save API/local state in
playos-platform-api; the Go `saves` service + Postgres/migrations/OpenAPI/Dockerfile/tests
and identity Compose/Caddy/env/scripts/workflows/docs in playos-cloud (no daemon C change
expected); extend cloud-demo 1.0.2; update tools docs/checker, skills, spec docs/schema,
refdistro package/pins. Close-out S127-T6 is coordinator-owned.

LOCKED FACTS: libplayos is 0.11.0/minor 11 -> bump 0.12.0/minor 12; daemon/accountd
already forward any service slug and return ticket/base_url/title for "saves" (verify via
tests, don't rewrite); ticket has no profile -> server scope (tenant,title,account_id,slot),
profile is local; HTTP is JSON+base64 with PUT/DELETE support, 4 MiB slot / 32 slots /
64 MiB per account+title quotas, 6 MiB upload body, 16 MiB save response; local-first
saves/.playos/cloud/saves with exact index/pending/conflict/tombstone semantics and
409/-EEXIST conflict; no manifest schema change; cloud-demo is NOT in playos-samples.mk
(use playos deploy for device); identity wiring needs compose/caddy/env/init-cloud-db/
backup/smoke/config/local-rehearsal/CI updates; bump docs/checker/skills tokens.

DELIVERABLE: exact API/HTTP/local-state contract above, platform-api save API + tests,
saves Go service (in-memory + PLAYOS_TEST_DATABASE_URL Postgres tests), identity wiring
and local Compose ticket->saves round-trip evidence, cloud-demo 1.0.2 + docs/checker/
skills updates, version/pins, and honest parked checks for live VPS/device runs.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-platform-api status -sb,
git -C playos-cloud status -sb, then read the files above. Commit per repo/task. Run
platform-api stub CTest + evdev compile, go vet/test ./..., identity tests/smoke,
sample device/desktop builds, SDK tests, check-sdk-docs.sh, skills check,
check-sprints.sh and mdbook before finishing.
```

---

## Decisions locked

1. **Exact additive API in `playos_cloud.h`:** four macros
   (`PLAYOS_CLOUD_SAVE_SLOT_MAX 64u`, `PLAYOS_CLOUD_SAVE_MAX_BYTES 4 MiB`,
   `PLAYOS_CLOUD_SAVE_MAX_SLOTS 32u`, `PLAYOS_CLOUD_SAVE_SERVICE "saves"`) and five
   functions (`list/upload/download/delete/sync`) with the semantics table above; no
   existing symbol/layout changes; API 1/SONAME 0; library **0.12.0/minor 12**.
2. **Scoping/identity:** service name/audience `saves`; server keys
   `(tenant, title, account_id, slot)` from verified ticket claims; local profile isolation
   via per-profile account link/saves dir; no client-supplied tenant/title/account/profile;
   daemon/accountd logic unchanged, tests extended.
3. **Local-first/conflict model:** `saves/.playos/cloud/saves/{index.json,<slot>.bin,
   conflicts/}` exact states; upload/list/delete/sync local-first (`0` offline/queued);
   download local fallback; base-version 409 conflict with `-EEXIST`, local preservation,
   `previous_local_base64` + conflict copy, base bump for acknowledged retry; sync never
   auto-retries conflicts; atomic writes and recovery; 32-slot/4 MiB local caps.
4. **HTTP service contract:** JSON+base64 endpoints under `/api/v1/saves/{title}[/{slot}]`
   with `PUT`/`GET`/`DELETE`/`GET list`, `/healthz`, version/etag/sha semantics, statuses
   `200/204/400/401/403/404/409/413/429/503/500`, quotas/config above, PostgreSQL
   `save_slots` schema, OpenAPI YAML.
5. **Service/stack implementation:** `cmd/savesd`, `internal/saves` (in-memory + Postgres
   store, migrations, handler tests), `Dockerfile.savesd` non-root, Compose service with
   256m limit/no host ports, Caddy route before `/api/*`, postgres env + DB init/backup
   discovery, `public-smoke`/`test-public-config`/`test-public-local`/`security-audit`/
   workflow env + OpenAPI validation, self-host docs; no daemon C change.
6. **Sample/docs/version coupling:** extend `cloud-demo` 1.0.2 (not packaged), update
   tools docs/checker/pkgconfig, skills, spec docs + result schema, refdistro package
   0.12.0/pins/image rebuild/export SDK; no manifest schema change; no shell UI.
7. **Validation:** host platform-api tests (stub+evdev compile), Go unit/Postgres tests,
   local Docker/Postgres full-stack ticket round-trip (upload/list/download/conflict/
   delete/offline/second-user isolation) mandatory; `cloud-demo` device/desktop builds;
   live VPS deploy and Ally cloud round-trip operator-gated — park precisely with exact
   commands/hashes if not executed.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | `playos_cloud.h` macros + five save functions; local save state/queue/conflict implementation (extend `playos_cloud.c` or new `src/playos_cloud_saves.c`, shared internal SHA-256/base64/HTTP helper with method + response-cap support), fake-ticket/HTTP tests in `tests/test_cloud.c`, bump 0.12.0/minor 12 (`CMakeLists.txt` project+target, `playos.h`, `AGENTS.md`); keep existing cloud API behavior/tests green. |
| `playos-cloud` | `internal/saves/{model,store,server,saves_test.go,migrations/0001_saves.sql,migrations/embed.go}`, `cmd/savesd/main.go`, `Dockerfile.savesd`, `api/saves.yaml`; identity `docker-compose.yml` (savesd + postgres env + caddy depends_on), Caddyfile route, `.env.example`, `scripts/{public-smoke,test-public-config,test-public-local,security-audit}.sh` (+ `saves-smoke`/round-trip), `postgres/init` auto-env activation/backup discovery verified, workflows `account.yml`/`identity.yml`, docs (`cloud-services-selfhost.md`, `account-selfhost.md`, `security-hardening.md`, README); daemon integration test adds `service:"saves"` assertion (no C source change expected). |
| `playos-tools` | `sdk/pkgconfig/playos.pc` 0.12.0; docs `api-reference.md` (5 functions + macros), `cookbook.md`, `cloud-services.md` (save model/conflict/sample), `sdk.md` (minor 12/0.12.0), `README.md`, `troubleshooting.md`, `sdl3-porting.md`; `tools/check-sdk-docs.sh` tokens (`0.12.0`, sample date, save symbols/macros); run checker + SDK tests. |
| `playos-samples` | Extend `cloud-demo` to 1.0.2 with save demo + README/API surface + manifest description; update `sdk-reference/README.md`/`cloud-demo/README.md` libplayos 0.12.0 notes and `AGENTS.md` row; build device+desktop. |
| `playos-spec` | `platform-api.md` §3/§5.10 (exact API/semantics/errors/version), `cloud-services.md` P3 saves contract, `playosuniverse.md` P3 row fix, `schemas/cloud-saves-result-v1.json`, close-out Result/roadmap. |
| `playos-refdistro` | `playos-platform-api.mk` 0.12.0; local `output/ally` rebuild + `scripts/build-install-kernel.sh ally` + `scripts/export-sdk.sh output/ally`; pins (`PLAYOS_SPEC_COMMIT`, `PLAYOS_PLATFORM_API_COMMIT`, `PLAYOS_CLOUD_COMMIT`, `PLAYOS_TOOLS_COMMIT`, `PLAYOS_SAMPLES_COMMIT`); no kernel/defconfig change. |
| `playos-skills` | `references/sdk.md` current stack (0.12.0/minor 12, save API, cloud-demo), `references/marketplace.md` libplayos version; refresh installed skill, `scripts/check-repo.sh`. |
| `playos-memorymap` | Close-out STATUS/pins/MODULES/parked checks. |

No change to `playos-shell`, `playos-compositor`, `playos-runtime`, `playos-init`,
`playos-marketplace`, `playos-foundation`, `playos-reference-devices`, kernel or
defconfigs. `playos-cloud/daemon` C source is expected unchanged.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S127-T1 | Lock spec: `platform-api.md` §3/§5.10 (exact API/macros/JSON/local state/errors/version 0.12.0/minor 12), `cloud-services.md` P3 section (routes/schema/quotas/offline/conflict), `playosuniverse.md` P3 conflict wording, `schemas/cloud-saves-result-v1.json`; add result-shape assertions in host tests | `playos-spec`, `playos-platform-api` | done 2026-12-31 |
| S127-T2 | Implement `saves` Go service: `internal/saves` model/store/server/migrations, in-memory + `PLAYOS_TEST_DATABASE_URL` Postgres tests (auth/audience/tenant/title negatives, version conflict, checksum/base64/validation, quota/rate limits), `cmd/savesd`, `Dockerfile.savesd`, `api/saves.yaml`; `go vet ./... && go test ./...` | `playos-cloud` | done 2026-12-31 |
| S127-T3 | Identity stack wiring: Compose savesd/service hardening/mem 256m/postgres env/caddy depends_on, Caddy `/api/v1/saves/*` before `/api/*`, `.env.example`, `init-cloud-db.sh saves`/fresh hook/backup verification, `public-smoke`/`test-public-config`/`test-public-local` updates, `security-audit` count/Dockerfile, workflow env/OpenAPI/Dockerfile builds, self-host docs; daemon integration `service:"saves"` assertion | `playos-cloud` | done 2026-12-31 |
| S127-T4 | Implement `playos_cloud_save_*` + local state/queue/conflict/sync + SHA-256/base64/HTTP PUT/DELETE/response-cap helpers; bump 0.12.0/minor 12 (CMake project+target, `playos.h`, `playos.pc`, AGENTS); extend `tests/test_cloud.c` matrix (validation, limits, offline/unlinked, sync, conflict/preserve, list merge, download online/offline/conflict, delete tombstone/409, error mapping); stub CTest + evdev compile zero warnings | `playos-platform-api`, `playos-tools` | done 2026-12-31 |
| S127-T5 | Extend `cloud-demo` 1.0.2 (save upload/list/download/delete/sync, offline output) + READMEs/AGENTS; rebuild `output/ally`/export SDK; build device+desktop; local Compose full-stack round-trip (ticket→upload→list→download→conflict→v2→delete, second user isolation, offline persistence); tools docs/checker/skills updates; run all host checks | `playos-samples`, `playos-tools`, `playos-cloud`, `playos-refdistro`, `playos-skills` | done 2026-12-31 |
| S127-T6 | Close-out: Result with host/Go/Postgres/Compose/sample/device or parked evidence, version/pins, roadmap/STATUS/MODULES, parked live VPS/device checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done 2026-12-31 |

---

## Acceptance Criteria (exit)

1. `playos_cloud.h` exposes the four `PLAYOS_CLOUD_SAVE_*` macros and five
   `playos_cloud_save_*` functions with the exact semantics/errors; existing
   cloud/leaderboard/achievement APIs and tests stay green; ABI v1/SONAME unchanged;
   library **0.12.0 / `PLAYOS_API_VERSION_MINOR 12`** in CMake (project+target),
   `playos.h`, `playos.pc`, AGENTS, docs, `platform-api.md` and refdistro package mk.
2. Host platform-api tests (stub build + evdev compile, zero new warnings, C++11 header
   compile) cover slot/prefix validation, 4 MiB/32-slot limits, base64/sha integrity,
   local-first upload offline/unlinked queue, sync flushing, conflict `-EEXIST` with local
   preservation/base bump, list online merge/offline, download online/offline/conflict
   `previous_local_base64`, delete tombstone/409, and error mapping; JSON result shapes
   match `schemas/cloud-saves-result-v1.json`.
3. `go vet ./...` and `go test ./...` pass: in-memory handlers cover routes, missing/wrong
   audience/tenant/title tickets, path-title mismatch, version conflict `current`,
   checksum/base64/slot validation, size/slot/total quotas, rate limits; Postgres
   integration (`PLAYOS_TEST_DATABASE_URL`) covers migrations/idempotency/transactions and
   tenant/account isolation; `api/saves.yaml` validates; Dockerfile builds non-root.
4. Identity wiring: Compose `savesd` service (hardening anchor, 256m, no host ports,
   postgres healthy/accountd started, caddy depends_on), postgres env/DB creation, Caddy
   `/api/v1/saves/*` before `/api/*`, `.env.example`, `init-cloud-db.sh saves` + fresh
   volume hook + backup discovery, `security-audit.sh --static` 0 failures,
   `test-public-config.sh` route/env checks, `public-smoke.sh` 401 check, workflow
   env/OpenAPI/Dockerfile builds, self-host docs updated; daemon integration asserts
   `service:"saves"` tickets and audience negatives.
5. Local Docker/Postgres full-stack round-trip (disposable `test-public-local.sh` stack or
   dedicated script): mint `playos-device` access token → accountd ticket `service:"saves"`
   → upload v1 → list → download payload/sha → stale-base upload 409 → upload v2 →
   conflicting download preserves local/`previous_local_base64` → delete → 404; second
   user/account isolation and offline local-first queued state verified; DB rows/backup
   discovery checked.
6. `cloud-demo` 1.0.2 demonstrates save upload/list/download/delete/sync with offline
   behavior; device+desktop builds pass; README/API surface/AGENTS updated; no manifest
   schema change; no credentials in game-visible files/logs.
7. Docs/checker/skills/spec checks pass (`check-sdk-docs.sh` tokens 0.12.0/date/symbols;
   `api-reference` all new symbols; `cloud-services.md` save contract; `playos-skills`
   check; `check-sprints.sh` 0 failures; mdbook build; SDK tests).
8. Result records host/Go/Postgres/Compose/sample evidence, parked checks (live VPS deploy
   and Ally cloud round-trip if operator-gated with exact commands/hashes) and pins
   (platform-api, cloud, samples, tools, spec; skills commit in STATUS).

---

## Test Strategy

- **Host platform-api:** `cmake -B build -DPLAYOS_BACKEND=stub -DPLAYOS_BUILD_TESTS=ON &&
  cmake --build build && ctest --test-dir build --output-on-failure` (extend `test_cloud`;
  11 suites baseline before S127); separate `cmake -B build-evdev -DPLAYOS_BACKEND=evdev
  && cmake --build build-evdev` compile; C++11 header compile; `nm -D` new symbols/SONAME;
  verify version 0.12.0.
- **Go service:** `go vet ./...`, `go test ./...`; Postgres integration via
  `PLAYOS_TEST_DATABASE_URL` (Compose postgres or disposable container); OpenAPI YAML
  parse; `docker build -f Dockerfile.savesd .`; `gofmt` clean.
- **Identity/local stack:** `identity/scripts/test-public-config.sh`; `init-cloud-db.sh
  saves` against the disposable stack; `identity/scripts/test-public-local.sh` extended
  with saves env/route/round-trip checks; `public-smoke.sh`; `security-audit.sh --static`;
  backup discovery for `playos_saves`; workflow env/OpenAPI/Dockerfile builds.
- **Daemon:** `playos-cloud/daemon` CMake build + ctest; `tests/daemon/test_integration.py`
  with Go TLS mock asserts `Ticket`/`ServiceTicket` for `service:"saves"` and rejects
  wrong-audience ticket verification.
- **Sample/docs:** `cloud-demo` device+desktop builds zero warnings, desktop run
  local-first output; `playos-tools` SDK tests and `check-sdk-docs.sh`;
  `playos-skills/scripts/check-repo.sh`; `check-sprints.sh`; `mdbook build`.
- **Local full stack:** disposable Compose (Postgres+Keycloak+accountd+web+Caddy+savesd):
  password-grant test user token → accountd ticket → saves upload/list/download/conflict/
  delete/offline/two-user isolation; inspect `playos_saves.save_slots` rows and backup
  dump discovery.
- **On device (ROG Ally, optional/operator-gated):** rebuild `output/ally` with libplayos
  0.12.0 (`make ally-build`, `build-install-kernel.sh ally`), export SDK, `playos deploy
  ../playos-samples/cloud-demo` and launch; require a linked test profile for online
  round-trip (or run offline + local-state persistence). Record exact image/bundle hashes;
  park live account/VPS steps when operator access or linked test account is unavailable.
- **Live VPS:** deploy is operator-gated; record exact commands (rebuild images, add
  `PLAYOS_SAVES_DB_PASSWORD`, `init-cloud-db.sh saves`, compose up savesd/caddy recreate,
  smoke/audit) if not executed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Silent data loss on sync conflicts | Version/sha256/base checks, 409 `conflict`/`current`, local preserved + `previous_local_base64` + `conflicts/` copy, explicit `-EEXIST`, no auto-retry in sync; tests for stale/large/corrupt uploads and conflicting downloads. |
| Unauthorized cross-profile/game/tenant access | Ticket audience `saves` verified per service; server keys only from verified `(tenant, sub, title)`; path-title equality; negative tests wrong audience/tenant/title and two-account isolation; no client profile/account/tenant fields. |
| Local-first queue/download state corruption | Atomic temp+fsync+rename writes, validate slots/prefixes, strict base64/sha checks, preserve old payload on conflicting download, recovery on missing `.bin`, bounded index/slots; tests for offline/sync/crash-style state. |
| 4 MiB payloads blow memory/HTTP caps | 6 MiB upload-body cap, 16 MiB response cap, 4 MiB decoded check, 256m compose limit, bounded slot/total quotas; document future object-store path; avoid per-frame API calls. |
| Identity stack wiring missed | Lockstep list (compose/postgres env/Caddy route before `/api/*`/caddy depends/env/init-cloud-db/fresh hook/backup/smoke/config/local rehearsal/CI/audit/docs) with config tests. |
| Daemon/accountd regression | Keep generic ticket path; add `saves` integration assertion; do not change audience verification or existing leaderboard/achievement behavior. |
| Version/docs/checker drift | Bump 0.12.0/minor 12 across CMake/header/pc/AGENTS/docs/platform-api/refdistro mk/checker/skills; run all checks + fresh SDK/sample builds. |
| Sample not packaged / device evidence overstated | `cloud-demo` validated via SDK deploy on rebuilt image; record hashes and park live account/VPS checks precisely. |

---

## Result (2026-12-31)

**Status: done.** Implemented across `playos-platform-api` `0281208`, `playos-cloud`
`ef0b6cf`, `playos-samples` `673a0c8`, `playos-tools` `7e6e825`, `playos-skills`
`f659132`, `playos-spec` close-out and `playos-refdistro` package/pins.

### Evidence

- **Host platform-api:** stub CTest **12/12** incl. new `test_cloud_saves` (validation of
  slot/prefix/size, offline local-first queue, list merge/offline, download online/offline,
  conflict `-EEXIST` with local preservation and base bump, acknowledged retry,
  conflicting-download `previous_local_base64` + `conflicts/<slot>.local.bin`, delete
  tombstone/409/idempotent, sync offline/online flushing tombstones+uploads, HTTP
  413/409-quota/400/500 mapping, corrupt-download `-EIO`, NULL out forms); fresh
  evdev build compiles clean; library **0.12.0 / minor 12**, SONAME `libplayos.so.0`.
- **Go service:** `go vet ./...` and `go test ./...` pass; `internal/saves` handler tests
  cover routes, missing/wrong-audience/unknown-tenant tickets, path-title mismatch,
  version conflict `current`, checksum/base64/slot validation, size/slot quota, rate
  limit and tenant/account isolation; `TestPostgresStoreIntegration` passed against a
  disposable `postgres:16.16-alpine3.24` (`PLAYOS_TEST_DATABASE_URL`, migrations,
  transactions, conflict/quota/delete); `api/saves.yaml` parses.
- **Daemon/identity wiring:** daemon CTest **3/3**; `tests/daemon/test_integration.py`
  **OK** (adds `ServiceTicket` `service:"saves"`); `test-public-config.sh` passes
  (Caddy `/api/v1/saves/*` before `/api/*`, `.env.example` saves password);
  `security-audit.sh --static` **0 failures/0 warnings** (10 services, `Dockerfile.savesd`
  non-root); `test-public-local.sh` **PASS** on the disposable Compose stack incl. the
  new saves round-trip (`playos-device` password grant → accountd ticket `service=saves`
  → PUT v1 → list → download → stale-base 409 conflict → PUT v2 → DELETE → 404) over
  Caddy HTTPS, plus existing realm/BFF/marketplace checks.
- **Docs/skills/sample:** `check-sdk-docs.sh` **555/0** (13 headers, 92 symbols); SDK
  tests **153/153**; `playos-skills/scripts/check-repo.sh` 0 failures + installed skill;
  `check-sprints.sh` **147/0**; `mdbook build` OK; `schemas/cloud-saves-result-v1.json`
  valid JSON.
- **Image/sample:** local `make ally-build` produced `output/ally` with
  `libplayos.so.0.12.0` exporting the five `playos_cloud_save_*` symbols and
  `scripts/export-sdk.sh output/ally` refreshed the SDK; `cloud-demo` 1.0.2 built for
  device (musl, undefined five save symbols) and desktop with zero warnings; desktop
  offline run logged `save upload autosave: {"status":"queued",...,"pending":true,
  "offline":true}`, local list/download payload `demo-save-v1`, `save sync` pending 1
  and `save delete autosave: 0` alongside the leaderboard/achievement demo.
- Generated `output/` payloads, the bundle and the exported SDK are uncommitted.

### Parked checks

- **Live VPS deployment:** operator-gated. Steps when authorized: rebuild/deploy the
  `savesd` image, add `PLAYOS_SAVES_DB_PASSWORD` to `identity/.env`, run
  `identity/scripts/init-cloud-db.sh saves`, `docker compose up -d savesd` and recreate
  Caddy (bind-mounted Caddyfile), then `public-smoke.sh` + `security-audit.sh`.
- **ROG Ally device run:** the Ally still runs `dev-s124-20261230` (libplayos 0.11.0);
  `output/ally` was rebuilt with 0.12.0 but not bundled/applied. Plan:
  `scripts/build-install-kernel.sh ally`, create a dev-signed v3 bundle and apply it to
  the inactive slot, `scripts/export-sdk.sh output/ally`, then
  `playos deploy ../playos-samples/cloud-demo` and launch `com.example.cloud-demo`. Online
  round-trip needs a linked test profile; offline local-state persistence can be checked
  without an account. Record image/bundle hashes.
- **Multi-account local-stack E2E:** isolation is covered by Go handler/Postgres tests
  (tenant and account subjects); the Compose rehearsal exercised one user's full
  round-trip and conflict.
- **Crash/disk-failure recovery:** atomic temp+fsync+rename and missing-payload index
  recovery are implemented and unit-exercised; no power-loss injection was attempted.
