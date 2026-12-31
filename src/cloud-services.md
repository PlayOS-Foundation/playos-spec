# Part XV-A — PlayOSUniverse Cloud Services (Service Pattern, Leaderboards, Achievements)

> Contract for the online services beyond P1 accounts: the reusable service pattern for
> P2–P6, plus concrete v1 contracts for **P4 Leaderboards / High Scores** and
> **P5 Achievements / Trophies**. Implementation lives in `playos-cloud`, SDK/Platform API
> exposure in `playos-platform-api`/`playos-tools`, and player UI in `playos-shell`.
> Every service is self-hostable and multi-tenant from day one.

## 1. Principles

1. **Tickets, not credentials.** Games never receive Keycloak access/refresh tokens. A game
   asks its trusted account daemon for a short-lived service ticket through `libplayos`
   and sends it as `Authorization: Bearer <ticket>`.
2. **Stateless verification.** A service verifies the Ed25519 ticket JWT against the
   account service JWKS; it does not call `accountd` or hold Keycloak admin credentials.
3. **Tenant from the claim.** `tenant` and `title` are taken from the verified ticket
   claims. A request body, query string or URL never selects the tenant.
4. **PostgreSQL for structured state.** Each service owns a database and role
   (`playos_leaderboards`, `playos_achievements`, …), runs its own migrations under an
   advisory lock, and never writes to the `keycloak` or `playos_account` databases.
5. **Offline first.** Local bests/unlocks are authoritative for the player's device
   experience; the cloud is a sync/aggregation layer. No cloud call blocks game launch.
6. **Self-hostable, bounded contexts.** One Go binary per service, one Compose service per
   binary, one Caddy route prefix per service, one self-host guide section.
7. **Definitions are signed.** Boards and achievements are declared in the signed game
   package and imported into the service; unknown IDs are rejected.

## 2. Service pattern (applies to S109 and every later service)

### 2.1 Binaries, databases and routes

| Service | Go binary | Database/role | Caddy route |
|---|---|---|---|
| Accounts/tickets (existing) | `cmd/accountd` | `playos_account` | `/api/v1/account*`, `/api/v1/accounts*`, `/api/v1/tickets`, `/api/v1/publisher/*`, `/api/v1/.well-known/jwks.json` |
| Leaderboards (P4) | `cmd/leaderboardd` | `playos_leaderboards` | `/api/v1/leaderboards/*` |
| Achievements (P5) | `cmd/achievementd` | `playos_achievements` | `/api/v1/achievements/*` |
| Cloud saves (P3) | `cmd/savesd` | `playos_saves` | `/api/v1/saves/*` (contract: [Sprint 127](sprints/Sprint-127.md)) |
| Future P2/P6 | `cmd/<service>d` | `playos_<service>` | `/api/v1/<service>/*` |

Each service:

- is a Go 1.22 service in `playos-cloud`, built by its own `Dockerfile.<service>`;
- embeds `migrations/` and applies them on startup under a PostgreSQL advisory lock;
- exposes `GET /healthz` and `GET /api/v1/.well-known/jwks.json` is read from the account
  issuer (the service caches account JWKS for up to 24 h);
- reads configuration from environment/Compose: `DATABASE_URL`,
  `PLAYOS_TICKET_ISSUER`, `PLAYOS_TICKET_JWKS_URL` (default
  `${PLAYOS_TICKET_ISSUER}/api/v1/.well-known/jwks.json`), `PLAYOS_TENANTS`,
  `PLAYOS_SERVICE_NAME`, `PLAYOS_HTTP_ADDR`, plus per-service limits;
- uses the shared JSON error envelope `{"error":"code","message":"text"}`.

### 2.2 Ticket validation

Required ticket claims (Sprint 25): `iss`, `sub`, `aud`, `tenant`, `title`, `iat`, `exp`
(≤ 300 s), `jti`; header `alg=EdDSA`, `kid`.

A service must:

1. Require `Authorization: Bearer <ticket>` and reject anything else with 401
   `unauthenticated`.
2. Resolve `kid` from the cached JWKS (refresh once on a miss); verify Ed25519 signature,
   `iss == PLAYOS_TICKET_ISSUER`, `aud == PLAYOS_SERVICE_NAME`, `tenant` is a configured
   tenant, non-empty `sub` and `title`, and `exp` within ±60 s.
3. Use only the verified `sub`/`tenant`/`title` for authorization and storage keys.
4. Reject a path `{title}` that does not equal the ticket `title` with 403 `forbidden`.
5. Never log the raw ticket, account email or request body containing secrets.

Browser/trusted-admin operations may use a Keycloak access token instead of a game
ticket; role checks use the realm `roles` claim (`admin`, `publisher`). Game tickets never
grant admin/publisher capabilities. v1 public game endpoints accept only service tickets.

`accountd` also owns publisher onboarding (Sprint 126): `GET
/api/v1/publisher/application`, `POST /api/v1/publisher/applications` (player),
`GET /api/v1/publisher/applications` and `POST
/api/v1/publisher/applications/{id}/approve|reject` (admin only). Approvals grant
the Keycloak `publisher` realm role through the `playos-accountd` service
account and append rows to `publisher_application_events`. The BFF at
`auth.playos.dev` exposes the same flows to the browser at `/publisher` and
`/publisher/api/*` using the session access token (see `identity-backbone.md`
§9).

### 2.3 Request conventions

- JSON request/response bodies, `Content-Type: application/json`.
- Slugs: `[a-z0-9._-]{1,64}` for `title`, board/achievement IDs and account IDs.
- Rate limits are per `(tenant, account_id)` and per endpoint; excess returns 429
  `rate_limited` with `Retry-After`.
- Writes that must be idempotent use natural unique keys (best-score upsert, unique
  `(tenant, title, achievement_id, account_id)`).
- Limits are conservative defaults and configurable per service; per-title overrides are
  stored with the definitions.
- Every service is called out in `identity/scripts/backup-postgres.sh` (or the script
  discovers all `playos_*` databases) and in the self-host guide
  `playos-cloud/docs/cloud-services-selfhost.md`.

## 3. P4 — Leaderboards / high scores

### 3.1 Definitions (signed with the game)

`manifest.json` gains an optional `leaderboards` array (validated by the SDK and the
package validator):

```json
{
  "leaderboards": [
    {
      "id": "campaign-time",
      "name": "Campaign best time",
      "description": "Fastest full campaign run",
      "score_type": "duration_ms",
      "order": "lower",
      "min": 1,
      "max": 86400000,
      "unit": "ms",
      "visibility": "public"
    }
  ]
}
```

- `score_type`: `integer`, `decimal`, or `duration_ms`; `order`: `higher` or `lower`;
  `min` and `max` are required (finite numbers, `min <= max`) — the SDK validator and
  `schemas/game-manifest-v1.json` reject a board without them.
- At most 32 boards per title. Definitions are immutable per title version; changing a
  board's ID/order/type requires a new ID.
- The official deployment provisions definitions from the published catalog
  (`playos_marketplace.packages` manifest of the latest published version) with
  `identity/scripts/sync-cloud-defs.sh`, which runs `leaderboardd import-def --tenant
  <tenant> --title <game-id> --manifest <file>` in a throwaway container (mount the file
  at `/tmp/…`; the service `ENTRYPOINT` is the daemon binary, so `import-def` is the
  first argument). Self-hosters and sideloaders run the same CLI. Import is an
  idempotent upsert per `(tenant, title)`; the service rejects submissions to unknown
  boards (`404 unknown_title`). The reconcile is re-run after publishing a version that
  changes definitions.

### 3.2 Storage

```sql
leaderboard_defs(tenant TEXT, title TEXT, board_id TEXT,
  name TEXT, description TEXT, score_type TEXT, "order" TEXT,
  min_value DOUBLE PRECISION, max_value DOUBLE PRECISION,
  unit TEXT, visibility TEXT, updated_at TIMESTAMPTZ,
  PRIMARY KEY (tenant, title, board_id));

leaderboard_entries(tenant TEXT, title TEXT, board_id TEXT, account_id TEXT,
  score DOUBLE PRECISION, metadata JSONB NOT NULL DEFAULT '{}',
  achieved_at TIMESTAMPTZ, updated_at TIMESTAMPTZ,
  PRIMARY KEY (tenant, title, board_id, account_id));
```

An index supports top-N and player-rank lookups for both orders
`(tenant, title, board_id, score DESC/ASC, achieved_at ASC)`. Metadata is optional,
≤ 1024 bytes, and never contains email addresses.

### 3.3 API

All endpoints require a valid ticket with `aud=leaderboards`; `{title}` must match the
ticket `title`.

| Method | Path | Body / query | Response |
|---|---|---|---|
| `GET` | `/api/v1/leaderboards/{title}` | — | `{boards:[{id,name,description,score_type,order,unit,visibility}]}` |
| `GET` | `/api/v1/leaderboards/{title}/{board}` | `?limit=1..100&around=1` | `{board, entries:[{rank,account_id,display_name,score,achieved_at,is_me}], me:{rank,score,achieved_at}\|null, total}` |
| `POST` | `/api/v1/leaderboards/{title}/{board}/scores` | `{"score": 12345, "metadata": {}}` | `{improved:true, personal_best:12345, rank: 7, achieved_at}` |

- Score comparison follows the board `order`: higher keeps the maximum, lower keeps the
  minimum. A non-improving submission returns `improved:false` and the unchanged personal
  best with 200.
- Server validates finite numeric scores within `[min,max]`, rejects malformed metadata,
  and returns 404 `unknown_board` / `unknown_title`.
- `display_name` is null unless a trusted admin/import populated it; clients must render
  a privacy-safe fallback (`Player <short account id>`), never an email address.

### 3.4 Offline path

`libplayos` keeps `<saves_path>/.playos/cloud/leaderboards.json` (atomic write): local
personal bests per board and a pending-submission flag. A game always gets its local
best immediately; on the next online call `libplayos` submits the pending best and merges
the returned personal best. A sync failure never blocks the game.

### 3.5 Trust and anti-cheat

Games are untrusted, so submitted scores are client-reported. v1 enforces bounds, rate
limits and best-only semantics (honor-system boards); definitions may set
`"verification": "server"` as a future extension for titles that supply replay/proof
validation. Scores must never gate entitlements, purchases or account status.

## 4. P5 — Achievements / trophies

### 4.1 Definitions (signed with the game)

`manifest.json` gains an optional `achievements` array:

```json
{
  "achievements": [
    {
      "id": "first-boss",
      "name": "First boss defeated",
      "description": "Defeat the first boss",
      "icon": "assets/trophies/first-boss.png",
      "hidden": false,
      "points": 10,
      "target": 1
    }
  ]
}
```

At most 128 achievements per title. IDs are unique per title. `points` (integer 0..1000)
and `target` (finite > 0) are required by the SDK validator and
`schemas/game-manifest-v1.json`; the server's `import-def` accepts legacy published
manifests that omit them and defaults `points` to 0 and `target` to 1 (unlock-once).
Definitions are imported into `achievement_defs` from the published manifest by the same
catalog reconcile / `achievementd import-def` CLI as §3.1.

### 4.2 Storage

```sql
achievement_defs(tenant TEXT, title TEXT, achievement_id TEXT,
  name TEXT, description TEXT, icon TEXT, hidden BOOLEAN,
  points INTEGER, target DOUBLE PRECISION, updated_at TIMESTAMPTZ,
  PRIMARY KEY (tenant, title, achievement_id));

achievement_progress(tenant TEXT, title TEXT, achievement_id TEXT, account_id TEXT,
  progress DOUBLE PRECISION NOT NULL DEFAULT 0, updated_at TIMESTAMPTZ,
  PRIMARY KEY (tenant, title, achievement_id, account_id));

achievement_unlocks(tenant TEXT, title TEXT, achievement_id TEXT, account_id TEXT,
  unlocked_at TIMESTAMPTZ,
  PRIMARY KEY (tenant, title, achievement_id, account_id));
```

Unlocks are monotonic: once unlocked they are never removed; a repeated unlock is a
no-op returning `first_time:false`.

### 4.3 API

All endpoints require a ticket with `aud=achievements`; `{title}` must match the ticket
`title`.

| Method | Path | Body | Response |
|---|---|---|---|
| `GET` | `/api/v1/achievements/{title}` | — | `{achievements:[{id,name,description,icon,hidden,points,target,unlocked,unlocked_at,progress}]}` |
| `POST` | `/api/v1/achievements/{title}/{id}/unlock` | `{}` | `{unlocked:true, first_time:bool, unlocked_at, points, total_points}` |
| `POST` | `/api/v1/achievements/{title}/{id}/progress` | `{"value": 3}` | `{progress, target, unlocked:false}` |

- Progress is a monotonic high-water mark (max of stored and submitted value); it has no
  downgrade endpoint.
- `hidden` achievements are still returned in the authenticated list with
  `name`/`description` masked by the client until unlocked; the server may return the
  full definition to the shell for local rendering.
- Reject unknown achievement IDs with 404 `unknown_achievement`; reject non-finite values
  with 400 `invalid_request`.

### 4.4 Offline path and sync

`libplayos` keeps `<saves_path>/.playos/cloud/achievements.json` containing the local
definition cache, unlocked IDs, progress and a pending event queue. An unlock writes
locally first (so the shell can show it immediately and the game can keep running), then
syncs when online. The service unique keys make repeated sync idempotent; a sync conflict
resolves toward unlocked/wider progress. Local trophies remain visible when the account
is unlinked and are not deleted on unlink.

## 4b. P3 — Cloud saves (Sprint 127)

Slot-oriented, versioned save storage. A game's local saves remain authoritative on the
device; the service is a conflict-safe sync store keyed by verified ticket claims
`(tenant, title, account_id, slot)`. There is **no manifest field** for saves and no
profile id in tickets (the local profile is implicit in its account link and saves path).

### 4b.1 Storage

```sql
save_slots(tenant TEXT, title TEXT, account_id TEXT, slot TEXT,
  version INTEGER NOT NULL CHECK (version >= 1),
  sha256 TEXT NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
  size INTEGER NOT NULL CHECK (size >= 0 AND size <= 16777216),
  payload BYTEA NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant, title, account_id, slot));
```

Defaults: 4 MiB per slot (`PLAYOS_SAVES_MAX_BYTES`), 32 slots
(`PLAYOS_SAVES_MAX_SLOTS`), 64 MiB total per account+title
(`PLAYOS_SAVES_MAX_TOTAL_BYTES`); writes rate-limited
(`PLAYOS_SAVES_RATE_LIMIT_PER_MINUTE`, default 120). Slots are
`^[a-z0-9][a-z0-9._-]{0,63}$`.

### 4b.2 API

All endpoints require a ticket with `aud=saves`; `{title}` must equal the ticket title;
JSON+base64 bodies, timestamps are Unix seconds.

| Method | Path | Body / query | Response |
|---|---|---|---|
| `GET` | `/api/v1/saves/{title}` | — | `{title, slots:[{slot,version,sha256,size,updated_at}], count, total_bytes}` |
| `GET` | `/api/v1/saves/{title}/{slot}` | — | metadata + `payload_base64`; 404 `not_found` |
| `PUT` | `/api/v1/saves/{title}/{slot}` | `{base_version,sha256,payload_base64}` | metadata (version incremented); 409 `conflict` + `current`; 409 `quota_exceeded`; 413 `too_large`; 400 `invalid_request`/`checksum_mismatch` |
| `DELETE` | `/api/v1/saves/{title}/{slot}?base_version=N` | — | 204 (also when absent); 409 `conflict` + `current` |

Version starts at 1; `base_version` must equal the current version (`0` on create) or the
server returns `409 conflict` with `current` metadata (null when absent) and never
overwrites a stale slot. Canonical base64 is required; sha256 is recomputed over the
decoded payload. OpenAPI: `api/saves.yaml`.

### 4b.3 Offline/local-first path

`libplayos` keeps `<saves_path>/.playos/cloud/saves/` (`index.json` with `version`,
`sha256`, `size`, `updated_at`, `pending`, `conflict`, `conflict_version`,
`conflict_sha256`, plus delete tombstones; `<slot>.bin` payloads;
`conflicts/<slot>.local.bin` preserved copies). Upload/list/delete/sync write local state
first and return `0` with offline/pending JSON when offline or unlinked; download falls
back to the local copy. Upload conflict returns `-EEXIST` (local payload preserved, base
bumped to the server version) with a `conflict` result; a later upload after
acknowledgement or a download+merge resolves it. `sync` flushes tombstones then pending
uploads and never auto-retries conflicts. Result JSON shapes are in
`schemas/cloud-saves-result-v1.json`.

## 5. SDK and Platform API exposure (Sprint 112)

`playos-platform-api` adds the additive header `playos_cloud.h` (implemented in Sprint
112, library 0.7.0, `PLAYOS_API_VERSION 1`); the exact surface is:

- **Game-facing calls** (inside the game sandbox, using the inherited
  `PLAYOS_ACCOUNT_FD` ticket transport; the game title is derived by the daemon from the
  game binding, never supplied by the game):
  - `playos_cloud_supported()`
  - `playos_leaderboard_submit(board, score, json_out, len)`
  - `playos_leaderboard_get(board, limit, around_me, json_out, len)`
  - `playos_achievement_unlock(achievement_id)`
  - `playos_achievement_progress(achievement_id, value)`
  - `playos_achievement_list(json_out, len)`
  - `playos_cloud_save_list(slot_prefix, json_out, len)` (Sprint 127)
  - `playos_cloud_save_upload(slot, data, len, json_out, json_len)` (Sprint 127)
  - `playos_cloud_save_download(slot, json_out, json_len)` (Sprint 127)
  - `playos_cloud_save_delete(slot)` (Sprint 127)
  - `playos_cloud_save_sync(json_out, json_len)` (Sprint 127)
- **Trusted shell calls** (over `/run/playos/account.sock`, peer-checked trusted gid):
  `playos_cloud_service_ticket(profile_id, service, title, ticket_out, n)` and
  `playos_cloud_shell_get(profile_id, service, title, path, &json, &len)` obtain a
  service ticket for an explicit `(profile, service, title)` plus bounded GET reads; the
  shell never reads `/data/config` secrets or talks to Keycloak.
- **Cloud base URL:** the game sandbox cannot read `/data/config/universe-url`; the
  account daemon supplies the trusted base URL (or a `playos_account_info`/ticket-reply
  field) to `libplayos`. No hardcoded `auth.playos.dev` in games or SDK samples.
- **Offline queue files:** under `<saves_path>/.playos/cloud/` using atomic writes, plus
  the shared durable store where an always-writable trusted location is needed.
- All calls have bounded timeouts (≤ 2 s ticket/connect, ≤ 10 s write/read for cloud
  saves; leaderboards/achievements ≤ 2 s write/≤ 5 s read); offline or unlinked returns
  typed `offline`/pending results and leaves local state intact.
- Games never call raw HTTP helpers to bypass ticket handling; SDK samples demonstrate
  the API and manifest definitions.
- SDK docs/templates: `playos-tools/docs` cloud-services cookbook + updated starter
  manifest schema/validator; `playos-platform-api` version bumps in a minor release
  (Sprint 127: library 0.12.0 / minor 12).

## 6. Shell integration (Sprint 113)

- **Trophies screen** (`SCREEN_TROPHIES`, OpenXMB family): global/per-game list, progress
  bars, unlocked icons, points total, hidden entries masked, offline/linked state and a
  “Link account to sync” CTA when unlinked. Open from System and Game Detail; B returns to
  the opener.
- **Leaderboards screen** (`SCREEN_LEADERBOARD`, OpenXMB family): board selector for the
  selected game, top-N + personal rank, local best when offline/cached, refresh action;
  opened from Game Detail. No cloud call blocks launch or screen entry (show cached/local
  state first, then refresh asynchronously/polled).
- **Game Detail:** show per-game trophy summary (e.g. `3/12`) and a leaderboard entry
  point when the manifest defines them; games without definitions show neither.
- **Notifications:** a trophy-unlock toast inside the shell when the shell is visible;
  in-game overlay toast is a follow-up unless the overlay notification path is already
  available.
- **Data:** local JSON from the S112 queue/store is shown immediately; trusted S112
  libplayos calls refresh online state. No direct HTTP/Keycloak calls from shell screens.
- **Navigation/UI rules:** OpenXMB tokens, controller-only A select/B back, visible inline
  button labels, no resurrected `ui_hint_*`, wiring checker updated and green.

## 7. Out of scope (v1 of P4/P5)

- Payments/rewards tied to scores or trophies.
- Replay/proof verification servers (per-title extension, design later).
- Friends-only visibility, seasons/resets, guild/clan boards.
- Cross-title global rankings.
- In-game overlay achievement toasts if not available in S113 (documented follow-up).
