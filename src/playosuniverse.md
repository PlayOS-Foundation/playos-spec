# Part XV — PlayOSUniverse (Online Identity & Cloud Services)

> **Status:** v1 draft — spec-first. Defines the online identity layer and the
> service contracts implemented by `playos-cloud`. **Local-first:** every
> capability here is optional; a device without an account remains fully
> functional. Contracts for the marketplace itself are Part XI; this chapter
> covers accounts, linking, and the online gaming services.

## 1. Identity model

```
local profile (device) ──0..1──▶ PlayOSUniverse account
  Sprint 21, offline                 playos-cloud, online
  PLAYOS_PROFILE_ID                  account_id (nullable in profiles.json)
```

- A local profile may be linked to **at most one** PlayOSUniverse account.
- A PlayOSUniverse account may be linked on **many devices/profiles**.
- Unlinked profiles keep all local features (saves, settings, screenshots,
  offline play, free marketplace content).
- Linking is always user-initiated; unlinking revokes the device's tokens and
  returns the profile to the local-only state.

## 2. Registration and linking

Two paths; **device-code is primary**.

### 2.1 Device-code flow (primary)

1. Shell → "Link account" → the on-device account daemon requests a device code from the identity backbone's Keycloak device endpoint (`playos-device`).
2. Device displays `ABCD-EFGH` and the deployment activation URL (`auth.playos.dev/activate` on the public PlayOS deployment).
3. The user registers or signs in on any phone/PC browser.
4. The device polls the auth endpoint; on completion it receives a
   **refresh token**, stores it per-profile, and marks the link active.

### 2.2 On-device email/password (secondary)

- Email + password typed on the device using the system OSK (Sprint 17).
- Allowed only over HTTPS; the client sends the password once and never stores
  it — it is exchanged for the same refresh-token pair as §2.1.
- `playos-cloud` enforces the same rate limits/2FA as the web flow.

### 2.3 On-device registration (Sprint 101)

A new account can be created from the device without a browser: the shell's
registration wizard collects email, username and a confirmed password on the
OSK; the account daemon calls `accountd` `POST /api/v1/accounts`, which creates
a Keycloak user through a least-privilege service account and assigns the
`player` role only (never admin/publisher). On success the daemon immediately
links the profile with the `playos-device` password grant (same sealed token
path as §2.2). Web registration through the `playos-web` hosted flow remains
available and creates the same player-only account.

### 2.4 Link state

- `profiles.json` gains `linked_account_id` (nullable) — reserved in Sprint 21,
  written here.
- Token storage: `/data/profiles/<pid>/auth/refresh_token` (0600, owned by the
  trusted layer, **outside** the game Landlock allowlist; sealed with the
  per-device key as the security model prescribes).

## 3. Token model — scoped, not shared

The platform never hands a game raw account credentials:

- **Refresh token** — long-lived, device+profile scoped, held only by the
  trusted account service (`playos-account`, part of `playos-cloud` client
  tooling running as a trusted process on-device).
- **Session tickets** — short-lived, scoped to `(account, title, service)`,
  minted by the `playos-cloud` account service, verified/cached by the
  on-device `playos-account` daemon, and handed to a game via libplayos on launch.
- Games call `playos_account_*()` (Part §5) and receive tickets/claims; they
  never see the refresh token.

Trust chain: TLS for transport privacy; tickets signed by `playos-cloud`;
account data only in the trusted layer; the game sandbox is unchanged — a
linked account does **not** make a game trusted.

## 4. Service roadmap (each with an offline path)

| Phase | Service | Contract sketch | Offline path |
|---|---|---|---|
| P1 | Accounts + linking | register, device-code, token exchange, link/unlink | none needed (linking is online by definition) |
| P2 | Account entitlements | entitlements service: list grants for account; bridges Part XI marketplace items | device-local free entitlements (Part XI §6) |
| P3 | Cloud saves | versioned save-slot upload/download/list/delete/sync with explicit base-version conflict (409) and local-first queue; ticket `aud=saves` — [Sprint 127](sprints/Sprint-127.md) | local saves + `saves/.playos/cloud/saves/` state (Sprint 21/127) |
| P4 | Leaderboards / high scores | submit best score per board; read top-N around player; signed manifest board definitions; ticket `aud=leaderboards` — [Sprint 110](sprints/Sprint-110.md) | local best times |
| P5 | Achievements / trophies | signed manifest/catalog definitions; idempotent unlock events; monotonic progress; ticket `aud=achievements` — [Sprint 111](sprints/Sprint-111.md) | local unlock list |
| P6 | Friends / presence / matchmaking / online play | roster, presence, invites, match tickets | local multiplayer only |

P1 is specified in Sprint 25. The shared service pattern and the v1 P4/P5
contracts (ticket verification, PostgreSQL data models, HTTP APIs, offline queues
and manifest definitions) are specified in
[Part XV-A — Cloud Services](cloud-services.md) and delivered by
[Sprint 109](sprints/Sprint-109.md) (scaffold),
[Sprint 110](sprints/Sprint-110.md) (P4 leaderboards),
[Sprint 111](sprints/Sprint-111.md) (P5 achievements),
[Sprint 112](sprints/Sprint-112.md) (SDK/platform API) and
[Sprint 113](sprints/Sprint-113.md) (shell UI). P2/P3/P6 are future sprints using
the same pattern. `playos-cloud` remains the implementing repo; every service must
document a self-hosted deployment (its own golden rule) and must be multi-tenant
from the start.

## 5. Platform API surface (to be added with P1)

```c
/* libplayos — playos_account.h (added with Sprint 25; weak hooks like playos_input.h) */
#define PLAYOS_ACCOUNT_TICKET_MAX 1024

typedef enum {
    PLAYOS_ACCOUNT_STATE_UNLINKED        = 0,
    PLAYOS_ACCOUNT_STATE_LINKED          = 1,
    PLAYOS_ACCOUNT_STATE_REAUTH_REQUIRED = 2,
} PlayOSAccountState;

int  playos_account_supported(void);

/* Shell/trusted callers (account.sock, 0660 root:playos-trusted). */
int  playos_account_link_start(const char *profile_id,
                               char *code_out, size_t code_len,
                               char *url_out, size_t url_len);
int  playos_account_link_poll(int *linked);          /* 0 pending, 1 linked, -1 error */
int  playos_account_link_password(const char *profile_id,
                                  const char *email, const char *password);
int  playos_account_link_state(const char *profile_id, int *state,
                               char *account_name, size_t n);
int  playos_account_unlink(const char *profile_id);
int  playos_account_cancel(void);

/* Games: inherited PLAYOS_ACCOUNT_FD socketpair; returns a scoped ticket. */
int  playos_account_ticket(const char *service, char *ticket_out, size_t n);
```

Games call only `playos_account_supported()`/`playos_account_ticket()` (over
`PLAYOS_ACCOUNT_FD`) and treat the ticket as opaque; everything else is
shell/trusted-layer surface over `/run/playos/account.sock` and is unavailable to
games (uid 1001 cannot connect). Full task details are in
[Sprint 25](sprints/Sprint-25.md).

## 6. Self-hosting and tenancy

- Every endpoint under `/api/v1/...` with an OpenAPI definition in
  `playos-cloud`; a documented single-binary/docker-compose deployment.
- Tenancy: a tenant is an org/OEM/community; account data is tenant-scoped;
  the official PlayOSUniverse instance is just the default tenant.

## 7. Privacy and security rules

1. Passwords are never logged, cached, or written to disk (exchange-only).
2. Refresh tokens are sealed with the per-device key and never leave the
   trusted layer.
3. Games receive only scoped, short-lived tickets; revocation propagates by
   ticket expiry + unlink.
4. Account data (email, profile name) is shown only in trusted shell UI.
5. Offline always works: no cloud call may block game launch (timeout +
   local fallback).

## 8. Out of scope (v1)

- Payments/billing (marketplace commerce stays out until entitlements P2+).
- Real-time voice, anti-cheat, cross-play federations.
- Parental controls on account content (follows local-profile PIN work).
