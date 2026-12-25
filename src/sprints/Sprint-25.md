# Sprint 25 — PlayOSUniverse P1 (accounts, registration, linking)

**Goal:** Implement phase P1 of [Part XV](../playosuniverse.md): PlayOSUniverse account registration (device-code primary, on-device email/password secondary), linking a local profile to an account, sealed token storage, and scoped session tickets that games receive through libplayos — with `playos-cloud` self-hostable and multi-tenant from day one.

**Primary outcome:** a user links their Ally profile to an account by typing a short code at the activation page (or entering email/password on the OSK); the link survives reboot; a game receives a scoped ticket via `playos_account_ticket()` and never sees the refresh token; unlinking revokes and returns the profile to local-only.

**Status:** 🟡 Reviewed implementation-ready (2026-12-24) — gates S21/S23/S47 are satisfied and Sprint 27 T1–T8 is **done** (`playos-cloud` `identity/`), so all phases are unblocked. S25-T1 (contracts + mock) remains the first task before T2/T8.

**Sequencing:** See the dependency gates below. `playos-cloud`'s account service and daemon skeleton, the Keycloak client, and the init/API/shell plumbing can now be implemented against the committed S27 identity stack and the T1 mocks. Sprint 26 (website `/activate`) is parallel and not a blocker for P1: the device flow works against Keycloak's verification page directly.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-cloud playos-init \
  playos-platform-api playos-shell playos-refdistro playos-runtime; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [Part XV](../playosuniverse.md),
[Part XVI](../identity-backbone.md), this sprint, [Sprint 21](Sprint-21.md)
(profiles), [Sprint 23](Sprint-23.md) (HTTPS/CA), [Sprint 27](Sprint-27.md)
(Keycloak), `playos-cloud/AGENTS.md`, `playos-cloud/docs/identity-selfhost.md`,
and the `playos-init` IPC framing in `playos-init/ipc/ipc.h`.

### Dependency gates

| Gate | Needed by | Why |
|---|---|---|
| **S21** profile registry (`profiles.json`, `/data/profiles/<pid>/auth/` reserved) | T5, T6, T7, T8 | **satisfied** (implemented; `linked_account_id` parsed/written by init) |
| **S27 T1–T4** (`playos` realm, `playos-device` client, device grant, social IdPs) | T3, T4, T8 | **satisfied** (Sprint 27 done 2026-12-24; `playos-cloud/identity/`) |
| **S23** libcurl + CA bundle in the image | T2 (HTTP), T3 | **satisfied** (`playos-update-fetch` links libcurl and ships `/etc/ssl/certs/ca-certificates.crt`) |
| **S47** system time (`/run/playos/time/status`, `SyncClock`) | T2, T3 | **satisfied** (init owns the clock; shell reads `/run/playos/time/status`) |
| **S25-T1** OpenAPI + mock OIDC/cloud server | T2, T8 | **open — first task** |

Phase A = T1 + T2 (with host tests). Phase B = T3 + T4. Phase C = T5 + T6 + T7. Phase D = T8 + T9 close-out.

**Definition of done per phase:** A — OpenAPI lints, mock answers all flows, daemon seals/reads tokens and serves its socket in tests; B — device and password grants succeed against the S27 Keycloak stack, refresh rotation and revocation tested, tickets verify via JWKS; C — init supervises the daemon, binds per-game fds and writes `linked_account_id` atomically, the shell links/unlinks on device; D — the acceptance matrix and screenshots.

**Do not:** build a second OAuth server; log tokens, device codes or passwords; write `profiles.json` from the daemon; put the refresh token in an environment variable or argv; call the network on the game-launch path; add a Settings tab (Account is a System panel); disable TLS verification (use the configured CA bundle instead).

### State of the world (condensed — verified 2026-12-24)

- **S27 is implemented** in `playos-cloud/identity/`: compose stack (Keycloak 26.1.5, PostgreSQL 16, Caddy 2.8.4), realm template `identity/realm/playos-realm.json`, render/apply/secrets/drift scripts, contract tests (`tests/identity/`) and self-host guide (`docs/identity-selfhost.md`).
- **Keycloak realm `playos`** (issuer `<KC_HOSTNAME>/realms/playos`): `playos-device` is public with the device grant enabled (`oauth2DeviceCodeLifespan=600`, `oauth2DevicePollingInterval=5`) **and** direct access grants for Sprint 25's password grant; `playos-web` is the website PKCE client. Device tokens carry `sub`, `email`, `email_verified`, `preferred_username`, `roles`, `tenant`. Realm `revokeRefreshToken=true` + `refreshTokenMaxReuse=0` means refresh tokens rotate on every use.
- **`playos-cloud` has no Go account service, OpenAPI, migrations, mock server or daemon yet.** Go 1.22 is required by decision 1; the current dev host does not have `go` installed (install it or run Go builds/tests in a `golang:1.22` container).
- **Sprint 21 profiles are implemented**: `/data/config/profiles.json` (init-owned, read/write) and `/data/profiles/<pid>/{saves,cache,screenshots,settings}/`; `linked_account_id` is already modeled (`PLAYOS_PROFILE_LINKED_LEN=65`, nullable) and written by `playos-init/src/profile.c`. `/data/profiles/<pid>/auth/` does not exist yet.
- `/data/system` already exists (mode 0755; shared with updates) — the account key must live in a new `0700` subdirectory `/data/system/account/` (do not chmod `/data/system`).
- **TLS/HTTP**: the image ships shared musl `libcurl` and `ca-certificates` (`/etc/ssl/certs/ca-certificates.crt`); `playos-update-fetch` is the existing libcurl pattern. There is **no static libcurl**; the daemon must be C99 musl dynamic like `playos-devd`/`playos-update-fetch`, not statically linked.
- **IPC**: canonical framing is `playos-init/ipc/ipc.h` (`SOCK_SEQPACKET`, `"PLOS"` magic, LE length, JSON `"v":1`, `"type"`). `playos-runtime` wraps `control.sock` in `libplayos-trusted`; the shell links it. Trusted sockets are `0660 root:playos-trusted` (gid 1000); games are uid 1001 and cannot connect. `PLAYOS_LIFECYCLE_FD` is the existing inherited-fd example in `supervisor.c`.
- **Shell System screen**: `screen_system.c` (10 System + 3 Power rows) and `screen_system_view.c` (OpenXMB grid); `media_bar.c` was retired in Sprint 71. The OSK supports `PlayOSTextRequest.masked=1` (used by Network passphrases).
- **Activation page**: Sprint 26's website `/activate` is parallel work. P1 must work with Keycloak's `verification_uri`/`verification_uri_complete` directly; the optional `universe-activate-url` override lets a deployment point at the website route.

### Gotchas that will cost hours

1. **Do not build `/api/v1/device/code` or `/api/v1/token`.** Part XVI already fixes the wire contract: Keycloak's RFC 8628 endpoints for the `playos-device` client. A second implementation would fork the token schema.
2. **Never store the password.** Exchange it immediately; zero the buffer; never log it or the refresh/access token/device code.
3. **Device polling cadence** — honor the server `interval` (5 s) and `expires_in` (600 s); `slow_down` adds 5 s; stop on cancel/expiry; never spin. The daemon's own poll timer calls Keycloak; shell `AccountLinkPoll` never blocks > 2 s.
4. **Game transport uses an inherited socketpair, not peer credentials.** Init creates `socketpair(AF_UNIX, SOCK_SEQPACKET)` per game, passes one end as `PLAYOS_ACCOUNT_FD`, and hands the other end to the daemon in `AccountGameBind` via `SCM_RIGHTS`. `SO_PEERCRED` on a socketpair reports the **creator** (init, uid 0), not the game — do not claim to validate uid 1001 there. Trust is: init (uid 0 peer on `account.sock`) is the sole binder; the game fd is only inherited by that game; direct uid 1001 connections to `account.sock` are rejected by file permissions. Bind the fd to `(pid, game_id, profile_id)` in the daemon.
5. **Token sealing is required** (0600 is not enough); key in `/data/system/account/account.key` (dir 0700), outside the game Landlock allowlist; `/data/profiles/<pid>/auth/` is not game-readable.
6. **Offline never blocks launch.** Every daemon call has a hard timeout; ticket failures return `-ENOTCONN`/`offline` and the game continues. Launch does not wait for the daemon.
7. **Keycloak clock skew**: cache JWKS; accept ±60 s on `exp`; refresh 60 s before expiry. The system clock is init-owned (S47).
8. **Tenant comes from the token claim**, not from the URL; validate it against the configured tenant/realm mapping in both the daemon and account service.
9. **`profiles.json` is init-owned.** The daemon must not rewrite it; send `AccountLinkChanged` to init. If init rejects the update, the daemon deletes any newly stored token and returns an error (and retries an unlink notification on the next start if init failed).
10. **Do not log the user code as if it were a secret — but do not log device codes, tokens, or passwords at all.**
11. **Refresh tokens rotate.** With `revokeRefreshToken=true` and `refreshTokenMaxReuse=0`, each successful refresh invalidates the old refresh token and returns a new one. Serialize refresh in one worker; atomically persist the replacement token before scheduling the next refresh; never retry the old token. A crash between refresh and persist or `invalid_grant` sets `reauth_required` and keeps the local link.
12. **One account per profile.** If a profile is already linked to a different account, reject a new link with `already_linked` (unlink first). A re-auth for the same account (same `sub`) replaces the sealed tokens and clears `reauth_required`. If init rejects the link notification, delete the token.
13. **Activation URL**: daemon returns `url` = configured `universe-activate-url` if set, else Keycloak `verification_uri`; always returns `url_complete` = Keycloak `verification_uri_complete`. P1 works without the website; S26 `/activate?user_code=…` can redirect to `verification_uri_complete`.
14. **LAN/internal CA**: libcurl uses `/etc/ssl/certs/ca-certificates.crt` by default; optional `/data/config/universe-ca-bundle` overrides `CURLOPT_CAINFO` for LAN self-host/test CAs. Never disable `CURLOPT_SSL_VERIFYPEER`/`VERIFYHOST` and never allow plain HTTP for the account endpoints.
15. **SCM_RIGHTS framing**: `AccountGameBind` is a PLOS JSON message carrying one ancillary fd; use `sendmsg`/`recvmsg`; close the received fd on any validation error; the daemon never closes the shell listener or a game fd on a bad message from another client.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 25 — PlayOSUniverse P1 for PlayOS.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-25.md,
then playosuniverse.md, identity-backbone.md, Sprint-21.md, Sprint-27.md and
playos-cloud/AGENTS.md (and docs/identity-selfhost.md). Respect the phases and
gates in the sprint. S27 is already implemented in playos-cloud/identity.

WORK ISOLATED by task: T1/T2 are playos-cloud; T3/T4 extend the daemon and the
Go account service in playos-cloud; T5 is playos-init; T6 is
playos-platform-api; T7 is playos-shell; T8 is end-to-end. Do not skip T1.

DELIVERABLE: a Go 1.22 account service (accounts, /api/v1/account, /tickets,
JWKS, OpenAPI, migrations, compose integration with the S27 identity stack) and
a C99 musl playos-account daemon (libcurl + vendored Monocypher) that seals
refresh tokens, honours the Keycloak device and password grants with rotating
refresh tokens, mints/verifies scoped Ed25519 tickets via JWKS, serves the
shell and per-game fds; init supervises it, binds game fds with SCM_RIGHTS and
is the only writer of linked_account_id; the shell shows System → Account.

FIRST ACTIONS: cd ~/playos && git -C playos-cloud status -sb. Phase A only:
write the OpenAPI + TLS mock and the daemon skeleton/tests before touching
auth. Run `go test ./...` and the daemon CTest. Commit per task.
```

---

## Decisions locked

1. **Languages/build:** `playos-cloud` backend is **Go 1.22** (single binary, PostgreSQL, docker-compose; Go toolchain required — use a container if none is installed); the on-device daemon is **C99 musl, dynamically linked like `playos-devd`/`playos-update-fetch`**, using shared `libcurl` + `ca-certificates` and vendored Monocypher (no static libcurl exists in the image).
2. **Auth endpoints belong to Keycloak**, not to a custom API: issuer `${universe-url}/realms/${universe-realm}`; device `POST …/protocol/openid-connect/auth/device`; token `POST …/protocol/openid-connect/token`; revocation `POST …/protocol/openid-connect/revoke` (no ambiguity with logout). Keycloak's device verification page asks the signed-in user for consent; the account activation page (S26) and Keycloak's page both satisfy the browser step. Access tokens are validated by the account service against the realm JWKS.
3. **`playos-cloud` owns only the account layer:** `GET /api/v1/account`, `POST /api/v1/tickets`, `GET /api/v1/.well-known/jwks.json`, plus OpenAPI + migrations. **There is no `/api/v1/unlink` in v1** (a local `profile_id` is not a globally unique device binding; unlink is local-first + Keycloak revocation). The account service validates Keycloak access tokens (`iss`, signature via realm JWKS, `exp`, `tenant`, `azp` allowlist, non-empty `sub`).
4. **Daemon socket:** `playos-account` listens on `/run/playos/account.sock` (`SOCK_SEQPACKET`, `0660 root:playos-trusted`) with canonical `PLOS` framing. The shell calls the `playos_account_*` management functions in libplayos (which connect to this socket); games cannot connect to it. Init supervises the daemon and also connects as a uid-0 client only to send `AccountGameBind`.
5. **Sealing:** vendored **Monocypher** core + optional standard-Ed25519 add-on (4 files, BSD-2/CC0) with XChaCha20-Poly1305 and Ed25519 ticket verification; device key `/data/system/account/account.key` (32 random bytes from `getrandom`, 0600, directory `/data/system/account` 0700, created on first boot); file format `"PLSA1"` + 24-byte nonce + ciphertext+tag.
6. **Game transport:** init creates a `socketpair(AF_UNIX, SOCK_SEQPACKET)` per game; the child inherits the game end as fd `PLAYOS_ACCOUNT_FD`; init sends the daemon end to `/run/playos/account.sock` in an `AccountGameBind {pid, game_id, profile_id}` message via `SCM_RIGHTS`. The daemon verifies the init peer is uid 0, validates the binding, stores the fd in a per-game table, and drops it on EOF/HUP. `SO_PEERCRED` is not used for the game end (it necessarily reports init). If the daemon is unavailable or bind fails, the launch continues without `PLAYOS_ACCOUNT_FD`.
7. **Tickets are Ed25519 JWTs** signed by `playos-cloud`: header `alg=EdDSA`, `kid`; claims `iss`, `sub` (account), `aud` (service), `tenant`, `title` (game id), `iat`, `exp` (≤ 300 s), `jti`. The account service publishes all configured signing keys at `/api/v1/.well-known/jwks.json` (Ed25519 OKP JWK, `use=sig`); the daemon caches the cloud JWKS (24 h, refresh on `kid` miss) and verifies signature, `iss`, `aud`, `tenant`, `title` and `exp` (±60 s) before returning a ticket to a game. Games treat the ticket as opaque.
8. **`linked_account_id` is written only by init**, after a validated `AccountLinkChanged {profile_id, account_id}` control message from the daemon (uid 0 peer). Init validates `profile_id` exists in its registry and `account_id` matches `[A-Za-z0-9._-]{1,64}`, then writes `/data/config/profiles.json` atomically (temp + fsync + rename). On failure the daemon deletes a newly stored token (link) or retries the clear (unlink).
9. **Account UI is System → Account**, a rail-less panel like About; in `screen_system.c` it is System item index **8** (before Switch User/Log Out; System becomes 11 items, Power stays 3). Settings keeps its five tabs.
10. **Config (`/data/config/universe-*`, all optional 0644 overrides; compiled defaults apply when absent, validated on load):**
    - `universe-url` — base URL of the deployment, default `https://playosuniverse.com`; issuer = `${universe-url}/realms/${universe-realm}` and cloud API = `${universe-url}/api/v1` (https only).
    - `universe-realm` — realm name, default `playos`.
    - `universe-tenant` — expected `tenant` claim, default `playos`.
    - `universe-activate-url` — optional friendly activation URL; empty → use Keycloak `verification_uri`.
    - `universe-ca-bundle` — optional CA bundle path; default `/etc/ssl/certs/ca-certificates.crt` (used for LAN self-host CAs; never disables verification).
11. **Timeouts:** connect 5 s, request total 10 s, ticket request 2 s; no cloud call on the game-launch critical path. HTTP retries once only on 5xx; never on 4xx.
12. **v1 scope is accounts + linking only**; entitlements (P2), saves (P3), leaderboards (P4), achievements (P5), online play (P6) are later.
13. **Unlink is local-first.** The daemon reads the sealed token, deletes it durably, sends `AccountLinkChanged {account_id:""}` to init, then attempts Keycloak `POST /protocol/openid-connect/revoke` (`token=<refresh_token>&token_type_hint=refresh_token&client_id=playos-device`). If revocation is unreachable it writes a sealed `revoke_pending` file and retries on daemon start and on the next successful network call, then deletes it. `AccountUnlink` succeeds as soon as local deletion is durable; init clears `linked_account_id` on the local success notification.
14. **Access tokens are memory-only.** The daemon refreshes 60 s before expiry (`grant_type=refresh_token`); refresh tokens rotate (decision/state above) and the replacement is persisted atomically. `invalid_grant` sets `reauth_required`, keeps the local link (`linked_account_id` stays), and the shell offers "Sign in again"; the same account (`sub`) may re-link, a different account returns `already_linked`.
15. **Device key creation:** the daemon creates `/data/system/account/` (0700) and `/data/system/account/account.key` (32 bytes from `getrandom()`, 0600) on first start; the key never leaves the daemon. Do not change `/data/system`'s mode.
16. **Daemon concurrency:** one `poll()` loop owns the listening socket, the shell connections and per-game fds; a single HTTP worker thread consumes a bounded command queue; state is mutex-protected; refresh is single-flight. No HTTP call runs on the socket loop; a ticket cache miss queues work and replies within 2 s.
17. **Profile ids** are validated against `[a-z0-9._-]{1,64}` before any path is built; `account_id` against `[A-Za-z0-9._-]{1,64}`; `service`/`title` against `[a-z0-9._-]{1,64}`.
18. **Account service config (`playos-cloud`):** `DATABASE_URL` (separate `playos_account` DB/user on the identity PostgreSQL), `PLAYOS_TENANTS` (comma list `tenant=issuer`, issuer includes `/realms/<realm>`; required), `PLAYOS_ALLOWED_CLIENTS` (default `playos-device`), `PLAYOS_TICKET_ISSUER` (required for self-host; default `https://playosuniverse.com`), `PLAYOS_TICKET_KEYS` (JSON map `kid → base64url 32-byte Ed25519 seed`; private, never committed), `PLAYOS_TICKET_ACTIVE_KID`, `PLAYOS_HTTP_ADDR` (default `:8080`). `PLAYOS_TICKET_ISSUER` must equal the device's `universe-url` (the daemon verifies the ticket `iss` against it). Secrets come from `.env`/compose, never from the repo. The account service runs embedded migrations on startup under a PostgreSQL advisory lock.
19. **Account data model (P1):** PostgreSQL table `accounts(tenant TEXT, account_id TEXT, display_name TEXT, created_at TIMESTAMPTZ, updated_at TIMESTAMPTZ, PRIMARY KEY (tenant, account_id))`. `/api/v1/account` upserts from the validated token (`sub`, `preferred_username`/`email`) and returns `{account_id, display_name, avatar_url: null, tenant}`; tickets are stateless JWTs. Tenant isolation is `(tenant, account_id)` from the validated token claim, never from request input or URL.
20. **Ticket key rotation:** the service signs with `PLAYOS_TICKET_ACTIVE_KID` and publishes every key in `PLAYOS_TICKET_KEYS` in JWKS. Rotation: add a new key to the map, make it active, restart, wait > 300 s, then remove the old key. The daemon's `kid`-miss refresh must pick up the new key without restart.
21. **Compose/proxy integration:** the account service runs as a sibling of Keycloak in the existing `identity/` compose project (same PostgreSQL, separate database/user); Caddy routes `/realms/*`, `/resources/*` and `/admin/*` to Keycloak and `/api/*` to the account service (default 404; Sprint 26 adds the website). The S27 identity stack, realm template and drift checks are reused, not duplicated.

---

## Design

### Components and paths

```text
shell (System → Account panel)
  │ playos_account_*()  /run/playos/account.sock (0660 root:playos-trusted)
  ▼
playos-account daemon (C99 musl, trusted, supervised by init)
  │ HTTPS (libcurl)     Keycloak issuer: /realms/<realm>/protocol/openid-connect/{auth/device,token,revoke}
  │                     playos-cloud: /api/v1/{account,tickets,.well-known/jwks.json}
  │ sealed token        /data/profiles/<pid>/auth/refresh_token (PLSA1)
  │ device key          /data/system/account/account.key (0600)
  │ game fds            AccountGameBind (SCM_RIGHTS from init) → per-game table
  ▼
game (uid 1001)
  └─ libplayos playos_account_ticket()  → PLAYOS_ACCOUNT_FD socketpair
```

### Keycloak / cloud API contract

| # | Method + path | Auth | Request | Response |
|---|---|---|---|---|
| 1 | `POST <issuer>/protocol/openid-connect/auth/device` | client `playos-device` | `client_id`, `scope=openid profile email` | `device_code`, `user_code`, `verification_uri`, `verification_uri_complete`, `expires_in` (600), `interval` (5) |
| 2 | `POST <issuer>/protocol/openid-connect/token` | form | `grant_type=urn:ietf:params:oauth:grant-type:device_code`, `device_code`, `client_id` | `access_token`, `refresh_token`, `id_token`, `expires_in`, `refresh_expires_in`, `token_type`; errors `authorization_pending`, `slow_down`, `expired_token`, `access_denied` |
| 3 | `POST <issuer>/protocol/openid-connect/token` | form | `grant_type=password`, `username`, `password`, `client_id`, `scope=openid profile email` | same as #2; Keycloak's `invalid_grant` maps to `invalid_credentials` unless the error indicates disabled/rate-limit |
| 4 | `POST <issuer>/protocol/openid-connect/token` | form | `grant_type=refresh_token`, `refresh_token`, `client_id` | same as #2; **new refresh token replaces the old one** (rotation) |
| 5 | `GET /api/v1/account` | Bearer access | — | `{account_id, display_name, avatar_url, tenant}` (`avatar_url` null in P1) |
| 6 | `POST /api/v1/tickets` | Bearer access | `{service, title}` | `{ticket, expires_in}` (≤ 300 s) |
| 7 | `GET /api/v1/.well-known/jwks.json` | none | — | Ed25519 OKP JWKS (all configured keys) |
| 8 | `POST <issuer>/protocol/openid-connect/revoke` | form | `token`, `token_type_hint=refresh_token`, `client_id=playos-device` | 200/204 (treated as success even if already revoked) |

All cloud responses are JSON, `application/json`, with `{"error":"code","message":"text"}` on failure. The OpenAPI file is the source of truth in `playos-cloud/api/openapi.yaml` and covers **only** the `/api/v1` cloud endpoints — the Keycloak OIDC endpoints are documented by the realm export, not duplicated here. The account service does not expose an unlink endpoint (decision 3).

**Keycloak compatibility notes (verified on 26.1.5 in S27):**
- Device authorization returns `interval: 5`, `expires_in: 600`; the browser must sign in and accept the device consent screen ("Grant Access to PlayOS Device") before the token endpoint returns tokens.
- `playos-device` has `directAccessGrantsEnabled=true`, so the password grant issues tokens with `scope=openid profile email` (including `id_token`).
- Access/id tokens carry `sub`, `email`, `email_verified`, `preferred_username`, `roles`, `tenant`; access tokens include `azp=playos-device`.
- `revokeRefreshToken=true` + `refreshTokenMaxReuse=0` rotate refresh tokens.

### Account service configuration and storage

Environment (compose `.env`, never committed):

| Variable | Secret? | Notes |
|---|---|---|
| `DATABASE_URL` | yes (password) | `postgres://playos_account:***@postgres:5432/playos_account` (separate DB/user on the identity PostgreSQL) |
| `PLAYOS_TENANTS` | no | comma list `tenant=issuer`, e.g. `playos=https://playosuniverse.com/realms/playos,tenant2=https://auth.example/realms/tenant2` |
| `PLAYOS_ALLOWED_CLIENTS` | no | `azp` allowlist, default `playos-device` |
| `PLAYOS_TICKET_ISSUER` | no | ticket `iss`, default `https://playosuniverse.com` (self-hosters set their public base URL) |
| `PLAYOS_TICKET_KEYS` | **yes** | JSON object `{"kid":"<base64url 32-byte Ed25519 seed>"}`; all keys are published in JWKS |
| `PLAYOS_TICKET_ACTIVE_KID` | no | kid used to sign new tickets (must exist in `PLAYOS_TICKET_KEYS`) |
| `PLAYOS_HTTP_ADDR` | no | listen address, default `:8080` |

Behaviour:
- On startup: validate config, run embedded SQL migrations under an advisory lock, load signing keys, create the HTTP listener.
- Validate a Bearer token: resolve the configured tenant by `iss`, fetch/cache that issuer's realm JWKS (`<issuer>/protocol/openid-connect/certs`, refresh on `kid` miss, 24 h TTL), verify signature, `exp`/`iat` with ±60 s skew, require non-empty `sub`, require `azp` in `PLAYOS_ALLOWED_CLIENTS`, require `tenant` claim equals the mapped tenant; reject with 401 (`denied`).
- `GET /api/v1/account`: upsert `accounts` row for `(tenant, sub)` with `display_name = preferred_username` (fallback `email`); return the row (`avatar_url: null`).
- `POST /api/v1/tickets`: validate `service`/`title` charsets; sign a JWT with active `kid`, `iss=PLAYOS_TICKET_ISSUER`, `sub`, `aud=service`, `tenant`, `title`, `iat`, `exp=iat+300`, random `jti`; return `{ticket, expires_in}`.
- `GET /api/v1/.well-known/jwks.json`: publish all keys in `PLAYOS_TICKET_KEYS` as OKP/Ed25519 JWKs (`alg=EdDSA`, `use=sig`).
- Health: `GET /healthz` returns `{"ok":true}` for compose/runbooks.

Migration (P1): `accounts` table as in decision 19; migrations are embedded in the Go binary and idempotent.

### Compose and proxy integration (`playos-cloud/identity/`)

- Add `accountd` service to `identity/docker-compose.yml` (build context `../` with `Dockerfile`, depends on PostgreSQL health, `DATABASE_URL`, ticket/tenant envs); add `account-db` initialization SQL/role for the separate database (the S27 `keycloak` DB/user remains Keycloak-only).
- Caddy (`proxy/Caddyfile`, `proxy/Caddyfile.lan`): `handle /realms/*`, `/resources/*` and `/admin/*` → `keycloak:8080`; `handle /api/*` → `accountd:8080`; no default catch-all reverse proxy (Sprint 26 adds the website). Keep `X-Forwarded-Proto` and internal-CA LAN mode working for both routes.
- Extend `identity/.env.example` and `docs/identity-selfhost.md` (or `docs/account-selfhost.md`) with the account variables and deployment/backup notes; S27 drift checks keep covering the realm only.

### Shell ↔ daemon IPC (`account.sock`)

Framing: canonical `PLOS` + LE length + JSON `{"v":1,"type":...}`. Every reply carries `"ok":true|false` and `"error"` on failure. Requests are per-connection; one in-flight shell link flow at a time.

| Type | Request | Reply |
|---|---|---|
| `AccountLinkStart` | `{"profile_id":"..."}` | `{"ok":true,"code":"ABCD-EFGH","url":"...","url_complete":"...","expires_in":600,"interval":5}` — `url` is `universe-activate-url` or Keycloak `verification_uri`; `url_complete` is Keycloak `verification_uri_complete` |
| `AccountLinkPoll` | `{}` | `{"ok":true,"state":"pending|linked|expired|error","account_name":"...","error":"..."}` — never blocks > 2 s |
| `AccountLinkPassword` | `{"profile_id","email","password"}` | `{"ok":true,"state":"linked","account_name":"..."}` or error (`invalid_credentials`, `network`, `rate_limited`, `already_linked`) |
| `AccountLinkState` | `{"profile_id"}` | `{"ok":true,"state":"unlinked|linked|reauth_required","linked":bool,"account_name":"..."}` |
| `AccountUnlink` | `{"profile_id"}` | `{"ok":true,"state":"unlinked"}` |
| `AccountCancel` | `{}` | `{"ok":true}` |

Rules: the daemon enforces the server `interval` internally and maps `slow_down` to `pending` (+5 s); the shell polls state no faster than 1 s. `AccountLinkStart` returns `already_linked` when the profile is linked to a different account (unlink first); a re-auth flow for the same `sub` replaces tokens and clears `reauth_required`. Passwords are zeroed after the request; they are never logged or written to disk.

### Daemon ↔ init IPC (`control.sock` and `account.sock`)

| Type | Direction | Request | Reply |
|---|---|---|---|
| `AccountLinkChanged` | daemon → init (`control.sock`) | `{"profile_id":"…","account_id":"…"}` (empty = unlinked) | `{"ok":true}` or `{"ok":false,"error":"bad_profile|bad_account|io"}` |
| `AccountGameBind` | init → daemon (`account.sock`) | `{"v":1,"type":"AccountGameBind","pid":1234,"game_id":"…","profile_id":"…"}` + one fd via `SCM_RIGHTS` (daemon end of socketpair) | `{"ok":true}` or error; daemon closes the received fd on any error |

Init validates the profile id against the registry and the account id charset, then rewrites `/data/config/profiles.json` atomically (temp + fsync + rename). The daemon never writes `profiles.json`. If init rejects a link notification, the daemon deletes the newly stored token; if init rejects an unlink notification, the daemon retries on next start. On profile deletion, init removes the profile tree (including `auth/`); the daemon drops any in-memory state and on unlink handles missing directories as already unlinked.

### Game ↔ daemon IPC (per-game fd)

| Type | Request | Reply |
|---|---|---|
| `Ticket` | `{"v":1,"type":"Ticket","service":"cloud-saves"}` | `{"v":1,"type":"TicketReply","ok":true,"ticket":"…","expires_in":280}` |
| errors | — | `{"v":1,"type":"TicketReply","ok":false,"error":"unlinked|reauth_required|offline|timeout|denied|unsupported"}` |

The daemon derives `title` and profile from the fd's `AccountGameBind` record, never from the request. Ticket cache key = `(profile_id, account_id, game_id, service)`; clear the cache on link/unlink/reauth; refresh 60 s before expiry; a cache hit returns in < 1 ms. The daemon verifies every freshly fetched ticket against the cloud JWKS (decision 7) before caching/returning it. If the network fails and a cached ticket still has > 5 s remaining, it may be served (stale-while-offline); otherwise return `offline` within 2 s. `playos_account_ticket` returns `-ENOTCONN`/`-ENOTSUP` when no account transport is available.

### Sealed token file

```text
path: /data/profiles/<pid>/auth/refresh_token   (dir 0700, file 0600, root)
offset 0   5 bytes  "PLSA1"
offset 5  24 bytes  XChaCha20 nonce
offset 29  n bytes  AEAD ciphertext + 16-byte tag
plaintext: {"refresh_token":"…","account_id":"…","display_name":"…","tenant":"playos"}
```

Written atomically (temp + `fsync` + `rename`, 0600, dir 0700). A corrupt file is renamed `.bad` and treated as unlinked. `revoke_pending` is a separate sealed file in the same directory (same format, contains `refresh_token` and `account_id`) deleted after a successful revocation. The device key is `/data/system/account/account.key` (0600, dir 0700).

### Shell Account panel

States: `Checking` → `Unlinked` → `Code {ABCD-EFGH, url}` (with countdown from `expires_in`) → `Linked {name}`; `ReauthRequired {name}` (link kept, tokens unusable until sign-in); errors `Offline`, `Expired`, `Failed {reason}`, `AlreadyLinked`. Actions: A start (or re-auth), B cancel/back, X unlink with confirm, Y sign in on device (OSK email then password, `PlayOSTextRequest.masked=1`; password buffer zeroed and sent over the socket, never stored). The panel is rail-less, over the shared XMB background, follows the status-bar mode, and is reached from System → Account (System item index 8; System rows become 11, Power unchanged at 3). Errors from the daemon map to the canonical codes below; B is always back.

### Timeouts, offline and caching

- HTTP: connect 5 s / total 10 s; one retry only on 5xx; no retry on 4xx.
- Ticket: 2 s total; on failure return `offline` and let the game continue (cached ticket > 5 s remaining may be served).
- Link state cached in the daemon; `AccountLinkState` answers locally in < 50 ms.
- JWKS (cloud ticket keys and Keycloak realm keys): cached 24 h; refresh on `kid` miss; single-flight refresh.
- Refresh: single-flight, serialized; persist rotated refresh token atomically before using it for the next refresh.

### Error codes (canonical)

| Code | Meaning |
|---|---|
| `unlinked` | no account linked for this profile |
| `reauth_required` | refresh failed; the user must sign in again (link kept) |
| `invalid_credentials` | password grant rejected |
| `rate_limited` | server asked the client to slow down |
| `expired` | device code or access token expired |
| `offline` | DNS/connect/TLS failure or timeout |
| `timeout` | server accepted the connection but did not answer in time |
| `denied` | peer/game id, tenant or scope rejected |
| `busy` | another link flow is already running |
| `already_linked` | profile is linked to a different account; unlink first |
| `bad_profile` | unknown or invalid profile id |
| `io` | local storage failure |
| `unsupported` | account transport unavailable (stub/desktop or missing fd) |

### Platform API surface (libplayos, P1)

```c
/* playos_account.h — P1 account linking + scoped tickets */
#define PLAYOS_ACCOUNT_TICKET_MAX 1024

typedef enum {
    PLAYOS_ACCOUNT_STATE_UNLINKED       = 0,
    PLAYOS_ACCOUNT_STATE_LINKED         = 1,
    PLAYOS_ACCOUNT_STATE_REAUTH_REQUIRED = 2,
} PlayOSAccountState;

int playos_account_supported(void);
/* Trusted callers (shell) only; games get -ENOTSUP because account.sock is 0660 root:playos-trusted. */
int playos_account_link_start(const char *profile_id,
                              char *code_out, size_t code_len,
                              char *url_out, size_t url_len);
int playos_account_link_poll(int *linked); /* 0 pending, 1 linked, -1 error */
int playos_account_link_password(const char *profile_id,
                                 const char *email, const char *password);
int playos_account_link_state(const char *profile_id, int *state,
                              char *account_name, size_t account_name_len);
int playos_account_unlink(const char *profile_id);
int playos_account_cancel(void);
/* Games: reads PLAYOS_ACCOUNT_FD, returns 0 on success with NUL-terminated ticket. */
int playos_account_ticket(const char *service, char *ticket_out, size_t ticket_len);
```

- All functions return `0` on success and negative errno style errors on failure; `link_poll` returns 0/1 status separately and -1 on transport error. `account_name` may be empty when unlinked/offline.
- Link management uses the canonical PLOS client over `/run/playos/account.sock`; `playos_account_ticket` uses only the inherited `PLAYOS_ACCOUNT_FD`.
- Weak-hook/stub builds (`PLAYOS_BACKEND=stub`, desktop, host tests) return `unsupported`/`-ENOTSUP`; no game ever sees tokens or account credentials.
- This reconciles Part XV §5 (Part XV is updated with these exact signatures).

### File plan

| Repo | Files |
|---|---|
| `playos-cloud` | `go.mod`, `api/openapi.yaml`, `cmd/accountd/main.go`, `internal/{auth,accounts,tickets,tenancy}/`, `migrations/`, `Dockerfile`, `tests/account/`, `tests/mock/` (TLS mock OIDC + cloud), `daemon/` (`CMakeLists.txt`, `main.c`, `ipc.c`, `http.c`, `seal.c`, `monocypher/`, `tests/`), `identity/{docker-compose.yml,proxy/Caddyfile*,postgres/,scripts/,docs}`, `docs/account-selfhost.md` |
| `playos-init` | `ipc/ipc.h` (`AccountLinkChanged`, `AccountGameBind`), `src/ipc_handler.c` (handle `AccountLinkChanged`, atomic profile write), `src/supervisor.c` (spawn daemon; socketpair + `AccountGameBind` SCM_RIGHTS + `PLAYOS_ACCOUNT_FD`), `src/profile.c`, tests |
| `playos-platform-api` | `include/playos/playos_account.h`, `src/playos_account.c` (canonical IPC client + `PLAYOS_ACCOUNT_FD` transport), `src/backends/backend_stub.c` (unsupported), tests; CMake `PLAYOS_IPC_DIR` from `playos-init/ipc` |
| `playos-shell` | `include/shell.h` (`SCREEN_ACCOUNT`), `include/shell_screen_state.h` + `src/shell_screen_state.c`, `src/screen_account.c`, `src/screen_system.c` (11 rows, Account index 8), `src/main.c` (dispatch/update/draw), `tools/check-screen-wiring` integration, tests |
| `playos-refdistro` | `br2-external/package/playos-account/{Config.in,playos-account.mk}` (`select BR2_PACKAGE_LIBCURL`, `select BR2_PACKAGE_CA_CERTIFICATES`; `SITE=$(BR2_EXTERNAL_PlayOS_PATH)/../src/playos-cloud/daemon`), tracked `src/playos-cloud -> ../../playos-cloud` symlink, `versions.lock` (`PLAYOS_CLOUD_COMMIT` + component pins), `Makefile` (`PLAYOS_LOCAL_PACKAGES` + setup clone/checkout of playos-cloud), defconfigs `BR2_PACKAGE_PLAYOS_ACCOUNT=y`, `/usr/sbin/playos-account` install, init supervision wiring |
| `playos-spec` | this sprint, Part XV API reconciliation, roadmap |
| `playos-memorymap` | STATUS + gotchas |

Builds: Go module `github.com/PlayOS-Foundation/playos-cloud` (`go test ./...`); daemon CMake target `playos-account` (C99 musl, `libcurl`, vendored Monocypher; host tests via CTest with a mock server and fake clock); `playos-account` installs `/usr/sbin/playos-account`; optional `/data/config/universe-*` files are user overrides with compiled defaults (no seed files required).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | this sprint, Part XV API/links, roadmap |
| `playos-cloud` | Go account service + OpenAPI + migrations + TLS mock + compose/Caddy integration; C99 daemon + Monocypher + libcurl + tests |
| `playos-init` | daemon supervision, `AccountLinkChanged`, `AccountGameBind`/SCM_RIGHTS + `PLAYOS_ACCOUNT_FD`, atomic profile write, profile-delete auth cleanup, `ipc.h`, `runtime-ipc.md` updates |
| `playos-platform-api` | `playos_account.h` + account client/ticket transport + stub; CMake IPC include; ABI additive |
| `playos-shell` | `SCREEN_ACCOUNT` panel, System row 11/index 8, OSK password, reauth/unlink confirm, tests |
| `playos-refdistro` | `src/playos-cloud` symlink + package + `PLAYOS_LOCAL_PACKAGES` + setup clone/checkout + `PLAYOS_CLOUD_COMMIT` pin + libcurl/ca-certificates selection + defconfigs + image wiring |
| `playos-memorymap` | STATUS + gotchas |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Gate | Status |
|---|---|---|---|---|
| S25-T1 | OpenAPI 3.1 `/api/v1` + JSON examples/examples, TLS mock OIDC/cloud server (device/password/refresh/revoke/JWKS), contract tests | `playos-cloud` | — | done |
| S25-T2 | Daemon skeleton: CMake/musl/libcurl/Monocypher, config validation, sealing, `account.sock` PLOS server, poll loop + HTTP worker queue, state machine, host tests | `playos-cloud` | T1 | done |
| S25-T3 | Keycloak client: device/password grants, polling cadence/`slow_down`, rotating refresh (single-flight + atomic persist), revocation + `revoke_pending` retry, unlink, error mapping | `playos-cloud` | S27 done (satisfied), T2 | done |
| S25-T4 | Go account service (accounts/account, tickets, JWKS, tenant issuer map + Keycloak JWKS validation, Ed25519 signing/rotation, migrations) + daemon ticket cache/verify + per-service scoping + tenancy tests | `playos-cloud` | T3 | done |
| S25-T5 | Init: supervise daemon, `AccountLinkChanged`, `AccountGameBind`/SCM_RIGHTS + `PLAYOS_ACCOUNT_FD`, atomic `linked_account_id` write, profile-delete auth cleanup, IPC/tests | `playos-init` | S21 (satisfied) | done |
| S25-T6 | libplayos `playos_account.h` API + `PLAYOS_ACCOUNT_FD` ticket transport + `account.sock` client + stub + tests | `playos-platform-api` | T5 | done |
| S25-T7 | Shell `SCREEN_ACCOUNT`, System row index 8 (11 rows), state machine/re-auth, masked OSK password, unlink confirm, wiring/tests | `playos-shell` | T5 | done |
| S25-T8 | E2E: code link, password, reboot, re-auth, ticket verify/JWKS rotation, unlink/revoke offline, two tenants, Landlock probe, LAN CA, screenshots | `playos-cloud` / all | T4,T5,T6,T7 | done (host + real-stack E2E + Ally LAN device E2E; OSK/Landlock/offline residuals parked) |
| S25-T9 | Close-out: result, pins, roadmap/STATUS, post-MVP updates | `playos-spec`, `playos-refdistro`, `playos-memorymap` | T8 | done |

---

## Acceptance Criteria (exit)

1. Device-code flow links a profile end-to-end: code shown on device, completed in a browser (Keycloak verification page or S26 `/activate`), device shows the account name after polling; the code expires, can be cancelled, and a second flow is rejected as `busy`.
2. On-device email/password links via the OSK with masked input; the password never reaches disk, logs, or the `profiles.json`/`auth/` tree (probe `/data`, logs and shell output).
3. The link survives reboot; `/data/profiles/<pid>/auth/` exists 0700, the sealed file is 0600 and starts with `PLSA1`, the device key is 0600 in a 0700 `/data/system/account/`; a game Landlock probe is denied access to both auth and key paths.
4. `playos_account_ticket()` returns an Ed25519 JWT verified against the cloud JWKS (`iss`, `aud`, `tenant`, `title`, `exp ≤ 300`, `kid`), the daemon verifies it before returning, tickets are cached per `(profile, account, game, service)` and cleared on relink/unlink; JWKS rotation works after the daemon's `kid` refresh; a game cannot read the refresh token or another profile's auth directory.
5. Unlink deletes the sealed token immediately, clears `linked_account_id` (local-first) and leaves saves/settings intact; it revokes the refresh token at Keycloak; offline, it writes `revoke_pending` and revokes on the next online start (verified by log); a profile linked to a different account rejects relinking with `already_linked`.
6. With the network down, link/poll/ticket return typed offline errors within 10 s / 2 s, a cached ticket with > 5 s left may still be served, and the game still launches when no ticket is available.
7. `playos-cloud` account service deploys via the existing `identity/` compose (separate DB/user, Caddy `/api/*` + `/realms/*` + `/resources/*` routes), passes `go test ./...`, OpenAPI lint and contract tests, validates Keycloak tokens against realm JWKS, and isolates two tenants via `PLAYOS_TENANTS` (two realm/token fixtures per Part XVI §6).
8. Refresh rotation: a successful refresh persists the new refresh token atomically; `invalid_grant` sets `reauth_required` while keeping the local link; the shell offers "Sign in again"; same-account re-auth clears the state; the old refresh token is never retried.
9. Spec result filled; Part XV/SUMMARY/roadmap/post-MVP updated; `PLAYOS_CLOUD_COMMIT` and component pins bumped.

---

## Test Strategy

- **Contracts (Phase A):** OpenAPI lint + TLS mock server (OIDC device/password/refresh/revoke + cloud `/api/v1/account`, `/tickets`, JWKS); daemon contract tests against the mock (framing, sealing, error mapping, timeouts, rotation, slow_down).
- **`playos-cloud` unit/integration:** account service against the S27 Keycloak dev stack (`identity/`), device/password/refresh/revoke flows, token validation (issuer/tenant/azp/exp/signature), ticket scope/tenant isolation, JWKS rotation; mock and Keycloak suites.
- **Host CTest:** daemon sealing round-trip, corrupt file, config validation, socket peer checks, SCM_RIGHTS bind, ticket cache/verify, 5/10/2 s timeouts (fake clock), refresh single-flight, `revoke_pending`.
- **Device (ROG Ally):** the acceptance matrix; OSK flow; reboot; re-auth; Landlock probe; offline (Wi-Fi off) including `revoke_pending` retry; LAN identity stack with internal CA (`universe-ca-bundle`); screenshot evidence.
- **QEMU:** daemon packaged and supervised; not required for P1 beyond existing boot checks.

---

## Risks

| Risk | Mitigation |
|---|---|
| Refresh-token rotation lost on crash | Atomic persist of the replacement token, single-flight refresh, `invalid_grant` → `reauth_required` (no silent unlink); test crash between refresh and persist |
| Socketpair `SO_PEERCRED` mis-assumption | Trust init uid-0 peer + SCM_RIGHTS binding; reject direct uid-1001 connections by file mode; test forged/bad bind messages |
| SCM_RIGHTS/fd leaks | Close received fd on any error; clear CLOEXEC only in the game child; daemon drops fd on EOF/HUP; init closes its copies after fork |
| Account service endpoint/tenant drift | `PLAYOS_TENANTS` issuer→tenant map, Keycloak realm JWKS validation, two-tenant fixtures; OpenAPI as source of truth |
| Secrets at rest | Vendored AEAD, 0600/0700, key outside Landlock, `revoke_pending` sealed; no logging of tokens/passwords/device codes |
| Game transport abuse | Inherited per-game fd bound by init; games cannot open `account.sock`; daemon derives title/profile from binding |
| Offline regressions | Hard timeouts, typed errors, stale-valid ticket rule, launch never waits; fake-clock CTest |
| LAN/internal CA trust | `universe-ca-bundle` CURLOPT_CAINFO option; never disable verification; S27 LAN stack + guide use the same CA |
| Go/C two-language repo | Clear directory split (`cmd/`, `internal/`, `daemon/`), separate Go/Docker and CMake builds; Go 1.22 container fallback |
| Multi-tenant shortcuts | Tenant from validated token claim; `(tenant, account_id)` key; two-tenant isolation tests |

---

## Result (2026-12-24)

**Implemented** (T1–T9), verified on host, against the real S27 Keycloak /
PostgreSQL stack, and end-to-end on the ROG Ally (dev image `0.3.24`, kernel
`7.4.0`, LAN HTTPS identity stack `auth.playos.lan:8443`).

### Delivered

| Repo | Commit | Scope |
|---|---|---|
| `playos-cloud` | `45f7655` | Go 1.22 account service (`cmd/accountd`, `internal/{tenancy,auth,tickets,accounts,httpapi}`, embedded `migrations/`), OpenAPI `api/openapi.yaml`, TLS mock `cmd/mock` + `internal/mock`, C99 musl daemon `daemon/` (libcurl + Monocypher core/Ed25519 + canonical IPC framing; sealing, device/password/refresh/rotation/revoke, ticket JWKS verification/cache, unlink/`revoke_pending`, SCM_RIGHTS game bind), daemon CTest (3/3) + mock integration test, compose/Caddy account integration, `docs/account-selfhost.md` |
| `playos-init` | `c346cf9` | `AccountLinkChanged` handler (atomic `linked_account_id` write, validation), account daemon supervision/restart, `AccountGameBind` SCM_RIGHTS + `PLAYOS_ACCOUNT_FD` socketpair at game launch, auth dir cleanup on profile delete, `ipc.h` types; 12/12 host tests |
| `playos-platform-api` | `5d8410a` + `a1f2c11` | `playos_account.h` + `playos_account.c` (canonical `account.sock` client, `PLAYOS_ACCOUNT_FD` ticket transport, JSON escaping, password zeroing, negative-errno mapping), version 0.4.0; 7/7 host tests incl. `test_account`; `a1f2c11` fixes a use-after-free in `frame_recv_json` (returned `frame->length` after `free(frame)`; on musl the 64 KiB buffer is unmapped and entering System → Account crashed the shell) |
| `playos-shell` | `0a9b58c` | `SCREEN_ACCOUNT` panel (checking/unlinked/code/linked/re-auth/error, masked OSK email+password, link/start/cancel, unlink confirm), System row 11 with Account at index 8, screen wiring/debug scene; 21/21 host tests + screen-wiring guard |
| `playos-refdistro` | pin commit | `playos-account` Buildroot package (`libcurl` + `ca-certificates` selection), `src/playos-cloud` symlink, `PLAYOS_CLOUD_COMMIT` pin, `PLAYOS_LOCAL_PACKAGES`, ally/ally-production/qemu defconfigs; musl cross-compile of the daemon succeeded with the Ally Buildroot toolchain |

### Deviations recorded

- Monocypher is vendored as 4 files (core + optional standard-Ed25519 add-on)
  because JWT EdDSA verification needs standard Ed25519 while sealing uses
  XChaCha20-Poly1305.
- `PLAYOS_TICKET_ISSUER` is set equal to the device `universe-url`; the account
  service validates Keycloak access tokens via a tenant→issuer map with an
  optional `|jwks_url` override for internal Compose DNS.
- The daemon is dynamically linked musl (shared `libcurl`), matching the image
  (no static libcurl exists); `playos-devd` is likewise dynamic.
- `account.sock` link management is implemented in libplayos; the shell and
  trusted callers use it over the `0660 root:playos-trusted` socket.

### Evidence

- `go test ./...` green (account validation/tenancy/tickets/JWKS key rotation/
  HTTP handlers); OpenAPI YAML parses.
- Daemon CTest 3/3 (`account_seal`, `account_config`, `account_jwt`); mock
  integration (`tests/daemon/test_integration.py`) passes device-code flow,
  password flow, busy/already_linked, ticket cache, persistence + refresh
  rotation, unlink/revoke, cancel.
- Real-stack E2E: musl/host daemon ↔ TLS proxy ↔ real Keycloak 26.1.5 +
  accountd + PostgreSQL 16: password link (`s27-player`), real ticket minted by
  the Go service and verified by the daemon (iss/aud/tenant/title/JWKS),
  `AccountLinkChanged` link/clear notifications, unlink + Keycloak revocation.
- Host tests: `playos-init` 12/12, `playos-platform-api` 7/7, `playos-shell`
  21/21 + `check-screen-wiring.sh`.
- Cross-compile: `cmake` with the Ally Buildroot toolchain produced a musl
  `playos-account` (`/lib/ld-musl-x86_64.so.1`) linking the image's libcurl.

### On-device LAN E2E (2026-12-24)

Verified on the ROG Ally running the `dev-v0.3.24` image (kernel `7.4.0`),
against the S27 LAN identity stack (`https://auth.playos.lan:8443`, internal CA
mounted as `/data/config/universe-ca.crt`, `universe-url`/`realm`/`tenant`/
`ca-bundle` config in `/data/config`):

- System → Account opened as a signed-in local profile (`Player 1`): `State Not
  linked`, A started the device code (`PAYE-CLLY`), `Activate at
  https://auth.playos.lan:8443/realms/playos/device`; the browser signed in as
  `allytest`, accepted device consent, and the panel switched to `State Linked /
  Account allytest`.
- `/data/profiles/default/auth/refresh_token` is 0600 in a 0700 directory and
  starts with `PLSA1`; init wrote `default.linked_account_id` in
  `profiles.json`.
- The bind probe returned a daemon-verified EdDSA ticket (`iss
  https://auth.playos.lan:8443`, `aud cloud-saves`, `tenant playos`, `sub` =
  linked account id, `title` = bound game id, `expires_in 300`).
- After reboot the link persisted (sealed token and `linked_account_id`), the
  daemon loaded the configured issuer, and a ticket succeeded through the
  refresh-token flow (first attempt immediately after Wi-Fi came up returned
  `offline`; retry succeeded).
- Unlink via X → confirm A showed `Not linked` / `Account unlinked`, removed the
  sealed token and cleared `linked_account_id`; the auth directory ended empty
  (revocation succeeded, no `revoke_pending`).
- Shell crash found and fixed while testing: `playos-platform-api` `a1f2c11`
  (use-after-free in `frame_recv_json`). The 0.3.24 image still contains
  `5d8410a`; the fix is verified on-device via a bind-mounted musl build and is
  included in the next dev image (`dev-v0.3.25`).

### Parked / not run

- On-device residual checks (2026-12-25: masked-OSK email/password link verified
  on 0.3.25 + LAN stack → Linked `nikmes`, sealed token, `linked_account_id`
  and ticket confirmed): game Landlock denial probe for
  `/data/profiles/<id>/auth` and `/data/system/account`, offline
  `revoke_pending` retry, and two-tenant/relink on device.
- Device social live smoke remains pending from S27 (needs internet-visible
  HTTPS callback/tunnel).
