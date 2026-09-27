# Sprint 25 — PlayOSUniverse P1 (accounts, registration, linking)

**Goal:** Implement phase P1 of Part XV: PlayOSUniverse account registration
(device-code primary, on-device email/password secondary), linking a local
profile to an account, sealed token storage, and scoped session tickets that
games receive through libplayos — with `playos-cloud` self-hostable and
multi-tenant from day one.

**Primary outcome:** a user links their Ally profile to a PlayOSUniverse
account by typing a short code at `playosuniverse.com/activate` (or, as a
fallback, by entering email/password on the OSK); the link survives reboot; a
game receives a scoped ticket via `playos_account_ticket()` and never sees the
refresh token; unlinking revokes and returns the profile to local-only.

**Status:** 🟡 Specified (2026-09-27) — implementation not started.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-cloud playos-init \
  playos-platform-api playos-shell playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: [Part XV — PlayOSUniverse](../playosuniverse.md) (the contract),
[Sprint 21](Sprint-21.md) (the profile this links to), [Sprint 23](Sprint-23.md)
(HTTPS/libcurl patterns), `playos-cloud/AGENTS.md` (self-hosting + tenancy
rules), and the Sprint 12 sandbox notes.

### Dependencies

- Sprint 21 local profiles (the `linked_account_id` field and per-profile
  storage this sprint fills in) — **must land first**.
- **Sprint 27 identity backbone (Part XVI)** — provides the OAuth2 device
  authorization grant (`playos-device` client) and the password grant the
  daemon exchanges against; **must land before S25-T3/T7**.
- Sprint 23's libcurl + CA bundle in the dev image for HTTPS.
- A `playos-cloud` reference backend (T2) for anything beyond unit tests.

### Gotchas that will cost hours

1. **Never store the password.** On-device login exchanges it immediately for a
   refresh token; the token is the only secret at rest (sealed, 0600, outside
   the game Landlock allowlist).
2. **Device-code polling cadence** — the OAuth2 device grant specifies an
   `interval`; honor it (default 5 s) and never spin.
3. **Tickets are scoped** `(account, title, service)` and short-lived; games
   call `playos_account_ticket()`, never see the refresh token.
4. **Offline must not block** — every account call has a timeout and a
   local-only fallback; game launch never waits on the network.
5. **Multi-tenant from day one** — account records carry a tenant id; the
   official instance is just the default tenant.
6. **The OSK is the only keyboard** — the on-device login path must go through
   `playos_input_request_text()` (Sprint 17), never a custom field.

---

## Decisions locked

1. Auth uses the **Sprint 27 identity backbone (Part XVI)**: the OAuth2 device
   authorization grant against the `playos-device` client for the primary path,
   with the on-device password grant against the same backbone as the fallback.
   `playos-cloud` P1 layers account linking, tickets, and the account profile
   API on top of that backbone — the wire contract is Part XVI §5 + Part XV §2.
2. On-device account state lives in a **trusted `playos-account` daemon**
   (source in `playos-cloud`, packaged by `playos-refdistro`), supervised by
   `playos-init`; it owns token storage, minting, and the link lifecycle.
3. `profiles.json` `linked_account_id` is written **only** by `playos-init` on
   behalf of the daemon.
4. Games receive tickets via libplayos **weak hooks** (same pattern as
   `playos_input.h`), resolved in raylib's PlayOS backend over the trusted IPC.
5. Self-hostable + multi-tenant per `playos-cloud` golden rules; the device
   connects to a configurable account endpoint (`/data/config/universe-url`,
   defaulting to the official instance).
6. v1 scope is **accounts + linking only** — entitlements (P2), cloud saves
   (P3), leaderboards (P4), achievements (P5), and online play (P6) are later
   sprints.

---

## Design

### Components

```
shell (Account screen)
  │ LinkAccount / LinkPoll / Unlink        (trusted IPC)
  ▼
playos-account daemon (trusted, supervised)
  │ device-code request / poll / token exchange over HTTPS (libcurl)
  │ stores /data/profiles/<pid>/auth/refresh_token (sealed, 0600)
  │ mints scoped session tickets on demand
  ▼
playos-cloud backend  /api/v1/device/code, /token, /account, /tickets
```

### IPC additions

| Message | Direction | Purpose |
|---|---|---|
| `AccountLinkStart` / `AccountLinkCode {code, url}` | shell ⇄ daemon | Start device-code flow |
| `AccountLinkPoll {linked, account_name}` | shell → daemon | Poll result |
| `AccountLinkState` / `AccountUnlink` | shell ⇄ daemon | Status + revoke |
| `AccountTicket {service, ticket}` | game → daemon | Scoped session ticket |

The game's request arrives over the existing libplayos transport; the daemon
validates the caller (uid/gid + game id) and scopes the ticket accordingly.

### libplayos surface

Exactly the Part XV §5 API: `playos_account_supported/link_start/link_poll/
link_state/unlink/ticket` as weak hooks; games that don't use accounts link
unchanged.

### Shell Account screen

- Link state: unlinked / `code ABCD-EFGH — playosuniverse.com/activate` /
  linked as `<name>`.
- "Link account" → device-code (primary); "Sign in on device" → OSK email +
  password (secondary).
- "Unlink" with confirm; after unlink the profile keeps local data.

### Backend contract (reference)

| Endpoint | Purpose |
|---|---|
| `POST /api/v1/device/code` | Mint a device code + verification URI + interval |
| `POST /api/v1/token` | Exchange device code or password for refresh token |
| `GET  /api/v1/account` | Account profile (name, avatar) for the token |
| `POST /api/v1/tickets` | Mint scoped session ticket for `(title, service)` |
| `POST /api/v1/unlink` | Revoke device tokens |

All tenant-scoped; OpenAPI definitions live in `playos-cloud`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | Part XV + this sprint |
| `playos-cloud` | Backend P1: accounts, device-code, tokens, tickets, tenancy, self-host deployment |
| `playos-init` | Supervise `playos-account`; relay IPC; write `linked_account_id` |
| `playos-platform-api` | `playos_account.h` weak hooks |
| `playos-shell` | Account screen (link/unlink/status; OSK for the on-device path) |
| `playos-refdistro` | Package the daemon; `universe-url` config; image wiring |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S25-T1 | This spec + Part XV | `playos-spec` | not started |
| S25-T2 | `playos-cloud` P1 backend (device-code, token exchange, tickets, tenancy, self-host docs) | `playos-cloud` | not started |
| S25-T3 | `playos-account` daemon: token storage (sealed), minting, link lifecycle | `playos-cloud` | not started |
| S25-T4 | init supervision + IPC relay + `linked_account_id` | `playos-init` | not started |
| S25-T5 | `playos_account.h` weak hooks + transport | `playos-platform-api` | not started |
| S25-T6 | Shell Account screen (device-code + on-device fallback via OSK) | `playos-shell` | not started |
| S25-T7 | E2E validation: link via code, ticket mint, reboot persistence, unlink, offline no-block, sandbox isolation | all | not started |
| S25-T8 | Docs close-out + pins | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. Device-code flow links a profile end-to-end (code shown on device, completed
   in a browser, device polls and shows the account name).
2. On-device email/password fallback links a profile using the system OSK;
   the password is not stored or logged.
3. The link survives reboot; `/data/profiles/<pid>/auth/` exists, is `0600`,
   and is outside the game Landlock allowlist (probe denied).
4. `playos_account_ticket()` returns a scoped, signed ticket; a game cannot
   read the refresh token or any other profile's auth data.
5. Unlink revokes tokens and returns the profile to local-only without
   deleting saves.
6. With no network, every account call times out and the game still launches
   (offline path).
7. `playos-cloud` P1 deploys from its self-host docs (docker-compose) and
   passes its own integration tests, multi-tenant.
8. Spec result section filled; SUMMARY/roadmap/post-mvp updated; pins bumped.

## Test Strategy

- **playos-cloud:** endpoint integration tests (device grant, token refresh,
  ticket scope, revocation, tenant isolation).
- **Host:** daemon unit tests (token sealing, minting scope, polling cadence).
- **Device:** the acceptance matrix; screenshot evidence; Landlock probe logs;
  offline timeout test.

## Risks

| Risk | Mitigation |
|---|---|
| Sprint 21 not landed | This sprint blocks on it; do not reorder |
| Auth server complexity | Reference impl may front Keycloak; wire contract is fixed regardless |
| Device-code UX confusion | Shell shows the URL + code prominently; 5 s polling with spinner |
| Secrets at rest | Seal with the per-device key (security model); daemon-only read |
