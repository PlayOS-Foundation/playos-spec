# Sprint 25 — PlayOSUniverse P1 (accounts, registration, linking)

**Goal:** Implement phase P1 of [Part XV](../playosuniverse.md): PlayOSUniverse account registration (device-code primary, on-device email/password secondary), linking a local profile to an account, sealed token storage, and scoped session tickets that games receive through libplayos — with `playos-cloud` self-hostable and multi-tenant from day one.

**Primary outcome:** a user links their Ally profile to an account by typing a short code at `playosuniverse.com/activate` (or entering email/password on the OSK); the link survives reboot; a game receives a scoped ticket via `playos_account_ticket()` and never sees the refresh token; unlinking revokes and returns the profile to local-only.

**Status:** 🟡 Specified (2026-12-05) — implementation-ready for Phase A; S21/S23/S47 gates are satisfied, so Phase A and the daemon/init/shell pieces (T1, T2 → T5–T7) can start now. Phase B auth (T3/T4/T8) remains gated on Sprint 27 T1–T4.

**Sequencing:** See the dependency gates below. `playos-cloud` backend + daemon skeleton and the init/daemon/shell profile plumbing can start now (S21 profiled and S23/S47 links are in the image); the Keycloak-backed auth/ticket tasks wait for S27 T1–T4.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-cloud playos-init \
  playos-platform-api playos-shell playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [Part XV](../playosuniverse.md),
[Part XVI](../identity-backbone.md), this sprint, [Sprint 21](Sprint-21.md)
(profiles), [Sprint 23](Sprint-23.md) (HTTPS/CA), [Sprint 27](Sprint-27.md)
(Keycloak), `playos-cloud/AGENTS.md`, and the `playos-init` IPC framing in
`playos-init/ipc/ipc.h`.

### Dependency gates (do not start a gated task early)

| Gate | Needed by | Why |
|---|---|---|
| **S21** profile registry (`profiles.json`, `/data/profiles/<pid>/auth/` reserved) | T5, T6, T7, T8 | there is no profile id or auth directory to link to |
| **S27 T1–T4** (`playos` realm, `playos-device` client, device grant, social IdPs) | T3, T4, T8 | the daemon has no authorization server to talk to |
| **S23** libcurl + CA bundle in the image | T2 (HTTP), T3 | TLS needs the client library and roots |
| **S47** system time (`/run/playos/time/status`, `SyncClock`) | T2, T3 | JWT `exp` validation and TLS both need a plausible clock; the daemon must not run NTP itself — see decision 7 |
| **S25-T1** OpenAPI + mock | T2, T8 | contracts must exist before the daemon/backend |

Phase A = T1 + T2 + T9 tests. Phase B = T3 + T4 (after S27). Phase C = T5 + T6 + T7 (after S21). Phase D = T8 + T9 close-out.

**Definition of done per phase:** A — OpenAPI lints, mock answers all flows, daemon seals/reads tokens and serves its socket in tests; B — device and password grants succeed against a Keycloak dev container, refresh and revocation tested, tickets verify via JWKS; C — init supervises the daemon and writes `linked_account_id` atomically, the game fd rejects a wrong uid/game, the shell links/unlinks on device; D — the acceptance matrix and screenshots.

**Do not:** build a second OAuth server; log tokens or passwords; write `profiles.json` from the daemon; put the refresh token in an environment variable or argv; call the network on the game-launch path; add a Settings tab (Account is a System panel).

### State of the world (condensed — still authoritative)

- `playos-cloud` is a **scaffold only** (README + AGENTS); no server, schema or OpenAPI exists yet.
- Keycloak/S27 is **not deployed**; there is no realm, no `playos-device` client, no device endpoint running.
- Sprint 21 profiles are **implemented** (`/data/config/profiles.json` and per-profile dirs exist; `linked_account_id` is already parsed/written by `playos-init/src/profile.c`); `/data/profiles/<pid>/auth/` is still a reserved path this sprint must create/use.
- The image has **no crypto library** for token sealing; Buildroot has no libsodium/mbedtls package enabled. Vendoring a small AEAD is required (decision 5).
- Canonical IPC framing already exists in `playos-init/ipc/ipc.h`: `SOCK_SEQPACKET`, `"PLOS"` magic, LE length, JSON with `"v":1` and `"type"`. Reuse it; do not invent a second framing.
- Trusted sockets are `0660 root:playos-trusted` (gid 1000); games are uid 1001 and cannot connect to them.
- The game launch path already passes a per-game fd: `PLAYOS_LIFECYCLE_FD`. The account transport must use the same **inherited-fd** pattern.
- System is the OpenXMB System & Power screen (`screen_system_view.c`, 10 System + 3 Power rows); Account becomes an additional System row.
- The shell OSK path is `playos_input_request_text()` + `playos_input_poll_text()` (see Network passphrase).
- `playos-cloud` has no language yet; decision 1 fixes it for this sprint.

### Gotchas that will cost hours

1. **Do not build `/api/v1/device/code` or `/api/v1/token`.** Part XVI already fixes the wire contract: Keycloak's RFC 8628 endpoints for the `playos-device` client. A second implementation would fork the token schema.
2. **Never store the password.** Exchange it immediately; zero the buffer; never log it or the refresh/access token.
3. **Device polling cadence** — honor `interval` (≥ 5 s) and `expires_in`; stop on cancel/expiry; never spin.
4. **Games must not reach the trusted socket.** Use the inherited `PLAYOS_ACCOUNT_FD` socketpair created by init; the daemon validates `SO_PEERCRED` (pid + uid 1001) and the bound game id.
5. **Token sealing is required** (0600 is not enough); the key is outside the game Landlock allowlist.
6. **Offline never blocks launch.** Every daemon call has a hard timeout; ticket failures return `-ENOTCONN` and the game continues.
7. **Keycloak clock skew**: cache JWKS; accept ±60 s on `exp`; refresh 60 s before expiry.
8. **Tenant comes from the token claim**, not from the URL; validate it against the configured tenant.
9. **`profiles.json` is init-owned.** The daemon must not rewrite it; send `AccountLinkChanged` to init.
10. **Do not log the user code as if it were a secret — but do not log device codes or tokens at all.**

---

## Paste-ready agent prompt

```text
You are implementing Sprint 25 — PlayOSUniverse P1 for PlayOS.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-25.md,
then playosuniverse.md, identity-backbone.md, Sprint-21.md, Sprint-27.md and
playos-cloud/AGENTS.md. Respect the phases and gates in the sprint.

WORK ISOLATED by task: T1/T2 are playos-cloud; T3/T4 extend the daemon in
playos-cloud; T5 is playos-init; T6 is playos-platform-api; T7 is playos-shell;
T8 is end-to-end. Do not skip a gate: no device grant before S27 T1–T4, no
profile write before S21.

DELIVERABLE: a Go account service (accounts, /account, /tickets, /unlink,
OpenAPI, docker-compose) and a static C `playos-account` daemon that seals
refresh tokens, honours the Keycloak device grant, mints scoped Ed25519
tickets, and serves the shell + per-game fd; init supervises it and is the only
writer of linked_account_id; the shell shows a System → Account panel.

FIRST ACTIONS: cd ~/playos && git -C playos-cloud status -sb. Phase A only:
write the OpenAPI + mock and the daemon skeleton/tests before touching auth.
Run `go test ./...` and the daemon CTest. Commit per task.
```

---

## Decisions locked

1. **Languages:** `playos-cloud` backend is **Go 1.22** (single static binary, PostgreSQL, docker-compose); the on-device daemon is **C99 static musl** like `playos-devd` (small, reuses the canonical IPC framing, supervised by init).
2. **Auth endpoints belong to Keycloak** (Part XVI), not to a custom API: device grant `POST /realms/<realm>/protocol/openid-connect/auth/device`, token `POST /realms/<realm>/protocol/openid-connect/token`, logout/revoke `/realms/<realm>/protocol/openid-connect/logout` + revocation endpoint; `<realm>` is the configured tenant realm (default `playos`; realm-per-tenant per Part XVI §6).
3. **`playos-cloud` owns only the account layer:** `GET /api/v1/account`, `POST /api/v1/tickets`, `POST /api/v1/unlink`, `GET /api/v1/.well-known/jwks.json`, plus OpenAPI + migrations. It validates Keycloak access tokens via JWKS.
4. **Daemon socket:** `playos-account` listens on `/run/playos/account.sock` (`SOCK_SEQPACKET`, `0660 root:playos-trusted`) using the canonical `PLOS` framing. The shell connects directly; init supervises.
5. **Sealing:** vendored **Monocypher** (2 files, BSD-2) with XChaCha20-Poly1305; device key `/data/system/account.key` (32 random bytes from `getrandom`, 0600, created on first boot); file format `"PLSA1"` + 24-byte nonce + ciphertext+tag.
6. **Game transport:** init creates a `socketpair(AF_UNIX, SOCK_SEQPACKET)` per game, passes one end as fd `PLAYOS_ACCOUNT_FD`, and tells the daemon the game id/profile over its control connection. The daemon validates `SO_PEERCRED` uid 1001 and the bound game id; requests use the same `PLOS` JSON framing.
7. **Tickets are Ed25519 JWTs** signed by `playos-cloud`: claims `iss`, `sub` (account), `aud` (service), `tenant`, `title` (game id), `iat`, `exp` (≤ 300 s), `jti`. Public JWKS is cached by the daemon; games treat the ticket as opaque.
8. **`linked_account_id` is written only by init**, after a validated `AccountLinkChanged {profile_id, account_id}` control message from the daemon (uid 0 peer).
9. **Account UI is System → Account (ninth row)**, a rail-less panel like About; Settings keeps its five tabs.
10. **Config:** `/data/config/universe-url` (default official instance), `/data/config/universe-realm` (default `playos`; per-tenant realm name) and `/data/config/universe-tenant` (default `playos`); all 0644, validated on load.
11. **Timeouts:** connect 5 s, request total 10 s, ticket request 2 s; no cloud call on the game-launch critical path.
12. **v1 scope is accounts + linking only**; entitlements (P2), saves (P3), leaderboards (P4), achievements (P5), online play (P6) are later.
13. **Unlink is local-first.** The daemon reads the sealed token, attempts Keycloak revocation, deletes the live token, and writes the sealed `revoke_pending` file if the server was unreachable; `AccountUnlink` succeeds as soon as the local deletion is durable. The pending revocation is retried on daemon start and on the next successful network call, then the file is deleted. Init clears `linked_account_id` only after the daemon reports local success.
14. **Access tokens are memory-only.** The daemon refreshes 60 s before expiry (`grant_type=refresh_token`). `invalid_grant` sets state `reauth_required` and keeps the local link (no silent unlink); the shell offers "Sign in again".
15. **Device key creation:** the daemon creates `/data/system/account.key` on first start with 32 bytes from `getrandom()`, mode 0600 in a 0700 dir; it never leaves the daemon.
16. **Daemon concurrency:** one `poll()` loop owns the sockets (shell + per-game fds) and a single HTTP worker thread consumes a bounded command queue; state is mutex-protected. No HTTP call runs on the socket loop.
17. **Profile ids** are validated against `[a-z0-9._-]{1,64}` before any path is built.

---

## Design

### Components and paths

```text
shell (System → Account panel)
  │ Account*            /run/playos/account.sock (0660 root:playos-trusted)
  ▼
playos-account daemon (C99, trusted, supervised by init)
  │ HTTPS (libcurl)     Keycloak: /auth/device, /token, /logout, /revoke
  │                     playos-cloud: /api/v1/account, /tickets, /unlink, JWKS
  │ sealed token        /data/profiles/<pid>/auth/refresh_token (PLSA1)
  │ device key          /data/system/account.key (0600)
  ▼
game (uid 1001)
  └─ libplayos playos_account_ticket()  → PLAYOS_ACCOUNT_FD socketpair
```

### Keycloak / cloud API contract

| # | Method + path | Auth | Request | Response |
|---|---|---|---|---|
| 1 | `POST /realms/<realm>/protocol/openid-connect/auth/device` | client `playos-device` | `client_id`, `scope=openid profile email` | `device_code`, `user_code`, `verification_uri`, `verification_uri_complete`, `expires_in`, `interval` |
| 2 | `POST /realms/<realm>/protocol/openid-connect/token` | form | `grant_type=urn:ietf:params:oauth:grant-type:device_code`, `device_code`, `client_id` | `access_token`, `refresh_token`, `expires_in`, `token_type`; errors `authorization_pending`, `slow_down`, `expired_token`, `access_denied` |
| 3 | `POST .../token` | form | `grant_type=password`, `username`, `password`, `client_id` | same as #2 |
| 4 | `POST .../token` | form | `grant_type=refresh_token`, `refresh_token`, `client_id` | same as #2 |
| 5 | `GET /api/v1/account` | Bearer access | — | `{account_id, display_name, avatar_url, tenant}` |
| 6 | `POST /api/v1/tickets` | Bearer access | `{service, title}` | `{ticket, expires_in}` |
| 7 | `POST /api/v1/unlink` | Bearer access | `{profile_id}` | `{unbound: true}` — removes the server-side device/profile binding; the token revocation itself is #8 |
| 8 | `POST /realms/<realm>/protocol/openid-connect/revoke` (or `logout`) | form | `token`, `token_type_hint=refresh_token`, `client_id` | 200/204 |
| 9 | `GET /api/v1/.well-known/jwks.json` | none | — | Ed25519 JWKS |

All cloud responses are JSON, `application/json`, with `{"error":"code","message":"text"}` on failure. The OpenAPI file is the source of truth in `playos-cloud/api/openapi.yaml` and covers **only** the `/api/v1` cloud endpoints — the Keycloak OIDC endpoints are documented by the realm export, not duplicated here.

### Shell ↔ daemon IPC (`account.sock`)

Framing: canonical `PLOS` + LE length + JSON `{"v":1,"type":...}`. Every reply carries `"ok":true|false` and `"error"` on failure.

| Type | Request | Reply |
|---|---|---|
| `AccountLinkStart` | `{"profile_id":"..."}` | `{"ok":true,"code":"ABCD-EFGH","url":"https://.../activate","expires_in":900}` |
| `AccountLinkPoll` | `{}` | `{"ok":true,"state":"pending|linked|expired|error","account_name":"...","error":"..."}` |
| `AccountLinkPassword` | `{"profile_id","email","password"}` | `{"ok":true}` or error (`invalid_credentials`, `network`, `rate_limited`) |
| `AccountLinkState` | `{"profile_id"}` | `{"ok":true,"linked":bool,"account_name":"..."}` |
| `AccountUnlink` | `{"profile_id"}` | `{"ok":true}` |
| `AccountCancel` | `{}` | `{"ok":true}` |

Rules: one device-code flow at a time; `AccountLinkPoll` never blocks > 2 s; the daemon enforces the server `interval` internally and returns `slow_down` errors as `pending` (the shell must not poll faster than 1 s).

### Daemon → init IPC (`control.sock`)

| Type | Request | Reply |
|---|---|---|
| `AccountLinkChanged` | `{"profile_id":"…","account_id":"…"}` (account id empty = unlinked) | `{"ok":true}` or `{"ok":false,"error":"bad_profile|bad_account|io"}` |

init validates the profile id against the registry and the account id charset, then rewrites `/data/config/profiles.json` atomically (temp + rename). The daemon never writes `profiles.json`.

### Game ↔ daemon IPC (per-game fd)

| Type | Request | Reply |
|---|---|---|
| `Ticket` | `{"v":1,"type":"Ticket","service":"cloud-saves"}` | `{"v":1,"type":"TicketReply","ok":true,"ticket":"…","expires_in":280}` |
| errors | — | `{"type":"TicketReply","ok":false,"error":"unlinked|offline|timeout|denied"}` |

The daemon derives `title` from the bound game id, never from the request. Ticket cache key = `(game_id, service)` with a 60 s refresh margin; a cache hit returns in < 1 ms.

### Sealed token file

```text
offset 0   5 bytes  "PLSA1"
offset 5  24 bytes  XChaCha20 nonce
offset 29  n bytes  AEAD ciphertext + 16-byte tag
plaintext: {"refresh_token":"…","account_id":"…","tenant":"playos"}
```

Written atomically (temp + `fsync` + `rename`, 0600, dir 0700). A corrupt file is renamed `.bad` and treated as unlinked.

### Shell Account panel

States: `Checking` → `Unlinked` → `Code {ABCD-EFGH, url}` (with countdown) → `Linked {name}`; errors `Offline`, `Expired`, `Failed {reason}`. Actions: A start, B cancel/back, X unlink with confirm, Y sign in on device (OSK email then password; password is sent over the socket, never stored). The panel is rail-less, over the Media Bar background, and follows the status-bar mode.

### Timeouts, offline and caching

- HTTP: connect 5 s / total 10 s; one retry only on `5xx`; no retry on 4xx.
- Ticket: 2 s total; on failure return `offline` and let the game continue.
- Link state cached in the daemon; `AccountLinkState` answers locally in < 50 ms.
- JWKS cached 24 h; refresh on `kid` miss.

### Error codes (canonical)

| Code | Meaning |
|---|---|
| `unlinked` | no account linked for this profile |
| `reauth_required` | refresh failed; the user must sign in again |
| `invalid_credentials` | password grant rejected |
| `rate_limited` | server asked the client to slow down |
| `expired` | device code or access token expired |
| `offline` | DNS/connect/TLS failure or timeout |
| `timeout` | server accepted the connection but did not answer in time |
| `denied` | peer/game id, tenant or scope rejected |
| `busy` | another link flow is already running |
| `io` | local storage failure |

### File plan

| Repo | Files |
|---|---|
| `playos-cloud` | `api/openapi.yaml`, `cmd/accountd/main.go`, `internal/{auth,accounts,tickets,tenancy}`, `migrations/`, `deploy/docker-compose.yml`, `realm/` (S27 export), `daemon/` (C99: `main.c`, `ipc.c`, `http.c`, `seal.c`, `monocypher/`) |
| `playos-init` | `src/supervisor.c` (spawn), `src/ipc_handler.c` (`AccountLinkChanged`), `src/profiles.c` (write `linked_account_id`), `ipc/ipc.h` (new type) |
| `playos-platform-api` | `include/playos/playos_account.h`, `src/playos_account.c`, `src/backends/backend_{evdev,stub}.c` |
| `playos-shell` | `src/screen_account.c`, `include/shell.h`, `src/media_bar.c` (9th System row), `src/main.c` (dispatch) |
| `playos-refdistro` | `br2-external/package/playos-account/` (depends on `libcurl`, `ca-certificates`), `src/playos-account/` symlink, config seeds, init supervision wiring |

Builds: Go module `github.com/PlayOS-Foundation/playos-cloud` (`go test ./...`); daemon CMake target `playos-account` (static musl, C99, vendored Monocypher); refdistro package installs `/usr/sbin/playos-account` and the empty `/data/config/universe-*.example` seeds.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | this sprint, Part XV/Part XVI cross-links, roadmap |
| `playos-cloud` | Go account service + OpenAPI + migrations + docker-compose; C99 daemon + Monocypher + tests |
| `playos-init` | supervision, `AccountLinkChanged`, profile write |
| `playos-platform-api` | `playos_account.h` weak hooks + transport |
| `playos-shell` | System → Account panel |
| `playos-refdistro` | package + config + CA/libcurl, pins |
| `playos-memorymap` | STATUS + gotchas |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Gate | Status |
|---|---|---|---|---|
| S25-T1 | OpenAPI, JSON examples, mock OIDC/cloud server, contract tests | `playos-cloud` | — | not started |
| S25-T2 | Daemon skeleton: poll loop + HTTP worker, `account.sock`, framing, config, sealing (Monocypher), storage tests | `playos-cloud` | T1 | not started |
| S25-T3 | Keycloak client: device/password/refresh grants, polling cadence, `revoke_pending` retry, unlink | `playos-cloud` | S27 T1–T4 | not started |
| S25-T4 | Ticket minting, cache, JWKS verification/cache, per-service scoping | `playos-cloud` | T3 | not started |
| S25-T5 | Init: supervise daemon, per-game fd, `AccountLinkChanged`, write `linked_account_id` | `playos-init` | S21 | not started |
| S25-T6 | libplayos weak hooks + `PLAYOS_ACCOUNT_FD` transport + stub backend | `playos-platform-api` | T5 | not started |
| S25-T7 | Shell System → Account panel, OSK password flow, unlink confirm | `playos-shell` | T5 | not started |
| S25-T8 | E2E: code link, reboot, ticket, unlink, offline, Landlock probe, screenshots | `playos-cloud` / all | T4,T5,T6,T7 | not started |
| S25-T9 | Close-out: result, pins, roadmap/STATUS, post-MVP updates | `playos-spec`, `playos-refdistro`, `playos-memorymap` | T8 | not started |

---

## Acceptance Criteria (exit)

1. Device-code flow links a profile end-to-end: code shown on device, completed in a browser, device shows the account name after polling; the code expires and can be cancelled.
2. On-device email/password links via the OSK; the password never reaches disk or logs (probe the log and `/data`).
3. The link survives reboot; `/data/profiles/<pid>/auth/` exists, is 0700/0600, and the sealed file starts with `PLSA1`; a game Landlock probe is denied.
4. `playos_account_ticket()` returns an Ed25519 JWT with `aud`, `tenant`, `title`, `exp ≤ 300`; a game cannot read the refresh token or another profile's auth directory.
5. Unlink deletes the sealed token immediately, attempts Keycloak revocation, clears `linked_account_id` and leaves saves/settings intact; offline, it writes `revoke_pending` and revokes on the next online start (verified by log).
6. With the network down, link/poll/ticket return a typed offline error within 10 s / 2 s and the game still launches.
7. `playos-cloud` deploys from `deploy/docker-compose.yml` behind the documented proxy, passes `go test ./...` and the contract tests, and isolates two tenants (two per-tenant realm/token fixtures per Part XVI §6).
8. Spec result filled; SUMMARY/roadmap/post-MVP updated; pins bumped.

---

## Test Strategy

- **Contracts (Phase A):** OpenAPI lint + mock server; daemon contract tests against the mock (framing, sealing, error mapping, timeouts).
- **`playos-cloud` unit/integration:** device/password/refresh flows against a Keycloak dev container; ticket scope and tenant isolation; JWKS rotation.
- **Host CTest:** daemon sealing round-trip, corrupt file, socket peer checks, ticket cache, 5/10/2 s timeouts (fake clock).
- **Device (ROG Ally):** the acceptance matrix; OSK flow; reboot; Landlock probe; offline (Wi-Fi off) including `revoke_pending` retry; screenshot evidence.
- **QEMU:** not required for P1 beyond the existing boot checks; the daemon is packaged and supervised.

---

## Risks

| Risk | Mitigation |
|---|---|
| S21/S27 not landed | Phases and gates above; Phase A is testable against mocks |
| Endpoint drift between Keycloak and the spec | Use the RFC 8628 endpoints only; contract tests assert field names |
| Secrets at rest | Vendored AEAD, 0600, key outside Landlock; no logging |
| Game transport abuse | Inherited fd + `SO_PEERCRED` + bound game id; no trusted socket access for uid 1001 |
| Offline regressions | Hard timeouts and typed errors; game launch never waits |
| Multi-tenant shortcuts | Tenant from the token claim; two-tenant isolation test |
| Go/C two-language repo | Clear directory split (`cmd/`, `daemon/`) and separate build files |

---

## Result

**Closed:** — (filled at close-out).
