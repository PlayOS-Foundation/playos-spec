# Sprint 101 — PlayOSUniverse On-Device Registration and Dedicated Account Screen

**Goal:** Turn PlayOSUniverse account handling into a first-class, controller-first
experience on the ROG Ally: a dedicated OpenXMB Account screen that makes linking,
re-linking and unlinking obvious without a hidden hint bar, and an on-device
registration wizard that creates a new PlayOSUniverse account (`player` only) and links
the current profile without visiting a website.

**Primary outcome:** from the Ally alone, a player can open **System → Account** on a
full OpenXMB screen (not a modal-looking glass box), choose **Create a PlayOSUniverse
account**, complete the OSK wizard (email, username, password, confirm, review), and end
up with a Keycloak account carrying only the default `player` role, a sealed refresh
token, `linked_account_id` in `profiles.json`, and a working account ticket — while the
existing device-code, on-device password, re-auth and unlink flows remain available and
visibly labelled with their buttons.

**Status:** ✅ Done (2026-12-25) — implemented and verified on host, real Keycloak stack and ROG Ally hot-swap; full image/OTA update parked.

**Sequencing:** Continues Lane B after S27 (identity), S25 (linking/tickets) and S26
(website BFF), all done. Touches `playos-cloud` (Go `accountd` + C daemon +
`identity/` realm/compose/docs), `playos-platform-api` (`libplayos`), `playos-shell`
(Account redesign + registration screen), `playos-spec` (contracts + Result) and
`playos-refdistro` (pins/image). It is independent of the device-profile lane
(S86–S89) and the Ally hardware lane (S96–S100); coordinate only with other shell
sprints if one is in flight.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-platform-api playos-shell playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [Sprint-25](Sprint-25.md) (account daemon, `account.sock`
messages, libplayos API, shell panel), [Part XV](../playosuniverse.md),
[Part XVI](../identity-backbone.md), [Sprint-26](Sprint-26.md) (website BFF/`/activate`),
[Sprint-78](Sprint-78.md) + `playos-shell/docs/stitch-screen-contract.md` (OpenXMB
screen/token rules and the wiring checker), and
`playos-memorymap/RECIPES/18-stitch-to-shell.md`.

### State of the world (condensed — still authoritative)

- **Account daemon/link already works:** S25 (`playos-cloud` `daemon/` C99 musl
  `playos-account`) seals the refresh token in `/data/profiles/<id>/auth/refresh_token`
  (`PLSA1`, 0600 in 0700), notifies init via `AccountLinkChanged`, and exposes
  `AccountLinkStart`/`AccountLinkPoll`/`AccountLinkState`/`AccountLinkPassword`/
  `AccountUnlink`/`AccountCancel` on `/run/playos/account.sock`. The device side has
  only device-code and email/password **link** — there is **no account creation**.
- **Registration is web-only today:** the `playos` realm has
  `registrationAllowed=true`, `verifyEmail=false`, `resetPasswordAllowed=false` and the
  `playos-web` authorization-code + PKCE client. The S26 BFF (`playos-cloud`
  `internal/web`) serves `/auth/register` → Keycloak’s hosted registration form. The
  shell/daemon cannot create an account.
- **On-device password linking is verified on hardware:** 2026-12-25, Ally `0.3.25` +
  LAN stack, System → Account → **Y** (`nikmes@gmail.com`) linked `Player 1`; token,
  `linked_account_id` and a ticket were confirmed. The existing Account panel
  (`playos-shell/src/screen_account.c`) is `SCREEN_ACCOUNT` but drawn with the classic
  centered glass panel (`ui_glass_panel`) and `ui_header_draw` overlapping it; it looks
  like a popup.
- **Bottom hint bars are retired (S78):** `ui_hint_bar_draw`/`ui_hint_row_draw` are
  no-ops (`040b0ff`). Any screen that still puts actions in `struct ui_hint` is
  invisible to the player — the Account panel currently hides its A/Y/X/B keys this way.
- **Existing identity pieces to reuse:** `libplayos` `playos_account.h`
  (`5d8410a` + UAF fix `a1f2c11`, version 0.4.0), shell OSK through
  `playos_input_request_text` / `playos_input_poll_text` (classic OSK path already used
  by `screen_account.c`), `playos-cloud/internal/httpapi/server.go`
  (`writeJSON`/`writeError`), `internal/tenancy` (`PLAYOS_TENANTS`), the realm
  template/apply-secrets/drift scripts in `playos-cloud/identity/`, and the
  `playos-accountd` CI workflow (`.github/workflows/account.yml`).
- **LAN staging stack (reference):** `playos-cloud/identity` Compose with Keycloak
  26.1.5 + Postgres 16 + `accountd` + `web` + Caddy; `auth.playos.lan:8443` /
  `playos.lan:8443` on the host LAN IP with Caddy’s internal CA. Useful for real-stack
  E2E; never commit `.env`, rendered realms, secrets or CA private material.
- **Ally device state:** `0.3.25`, kernel 7.4.0, slot a active. The test profile may be
  linked to the LAN Keycloak (`nikmes`) or restored; remove `/data/config/universe-*`
  and the `/etc/hosts` overlay when cleaning the test device. Shell deployment uses the
  S78 hot-swap flow (`playos-shell-rebuild` → `playos_dev.py deploy … --assets`), never
  flashing.

### Gotchas that will cost hours

- **Never let `accountd` create `admin`/`publisher` users or accept a role field.**
  On-device registration always creates a `player`; the role is assigned server-side.
- **Keycloak Admin API is not a public registration API.** Use a dedicated **service
  account client** (`playos-accountd`, confidential, no standard/direct flows) with
  least-privilege realm-management roles (`manage-users`, `view-users` only); its
  secret comes from `.env`/`apply-secrets.sh` and is masked by the drift filter. Never
  reuse the bootstrap admin credentials in `accountd`.
- **Password handling:** the password crosses `shell → account.sock → `accountd` →
  Keycloak` and must never be logged, written to disk, placed in argv/env, or left in
  reusable buffers. Zero the OSK buffer in the shell, the request buffer in libplayos
  and the daemon, and the HTTP request body in Go after use.
- **Blocking call on the shell update path:** `playos_account_register()` is a daemon
  round trip (bounded 15 s). Show the `Creating account…` state before calling and
  ignore input except cancellation-window handling until it returns; do not add a
  render-thread network call in the shell (`account.sock` only).
- **S78 removed hint bars:** do not resurrect `ui_hint_*` for this screen. Put the
  button glyph/keycap and action text **inside** the focusable rows/cards (e.g.
  `A  Link with a code`, `Y  Sign in on this device`, `X  Unlink`, `B  Back`).
- **OpenXMB screen rules:** use `xmb_draw_home_backdrop`, `xmb_draw_topbar`,
  `XMB_*` tokens, `xmb_font_scale(design_px, u)` with `u = H/720`, and S75 SDF
  primitives — no Tailwind/px, no classic `ui_chrome`/`shell_background` on the Account
  screen after the redesign. Keep `SCREEN_ACCOUNT` under System (index 8) and debug
  name `account`; B returns to `SCREEN_SYSTEM`.
- **Wiring checker is strict:** new enum screen needs prototype, definition,
  `shell_switch_screen` enter case, update/draw switch cases, PERF scene, debug route
  and state reset (`tools/check-screen-wiring.sh`, ctest `screen_wiring`). Do not weaken
  the checker.
- **Keycloak duplicate handling:** check the Admin API’s 409/`email exists`/`username
  exists` responses and query existing users (email + username) before create so the
  UI gets `email_in_use`/`username_in_use`, not a generic failure; handle the create
  race by mapping the 409 too.
- **Do not break the existing password/device-code link:** refactoring
  `screen_account.c` must preserve `AccountLinkStart/Poll/LinkState/LinkPassword/
  Unlink/Cancel`, `AccountLinkChanged` writes and token sealing; keep the debug
  `account` route and System index 8.
- **Multi-tenant:** `accountd`’s create endpoint must resolve the realm from the
  configured default tenant (`PLAYOS_DEFAULT_TENANT`, default `playos`) via the
  `PLAYOS_TENANTS` issuer map; never hard-code `playos` in Go code without a config
  default. LAN tests use the single-tenant stack.
- **Keycloak version-specific API:** verify the realm template changes against
  Keycloak 26.1.5 with `apply-realm.sh`, `check-drift.sh` and the existing identity
  contract tests; the service-account client and its role mapping must survive
  render → import → export → drift.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 101 — PlayOSUniverse On-Device Registration and Dedicated Account Screen.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-101.md — the complete,
agent-ready spec. Also read Sprint-25.md, Part XV (playosuniverse.md), Part XVI
(identity-backbone.md), playos-shell/docs/stitch-screen-contract.md, and <repo>/AGENTS.md for
playos-cloud, playos-platform-api, playos-shell and playos-refdistro.

WORK ISOLATED per task; do not touch unrelated repos. The close-out task S101-T8 is
coordinator-owned — do NOT do it.

DELIVERABLE: (1) `accountd` `POST /api/v1/accounts` + Keycloak service-account client that
creates a player-only account; (2) `AccountRegister` over `/run/playos/account.sock` and the
daemon create+link flow with password zeroing and typed errors; (3) `playos_account_register()`
in libplayos (version 0.5.0, SONAME 0) and tests; (4) a full OpenXMB Account screen redesign
with visible inline A/Y/X/B labels, focused action cards, code/password/linked/reauth/unlink
states; (5) a new `SCREEN_ACCOUNT_REGISTER` OSK wizard (email → username → password → confirm
→ review/terms → create → result) with debug route `account-register`; (6) host + real-stack
E2E + Ally verification evidence.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-cloud status -sb && git -C playos-cloud log --oneline -3,
then read the files listed in Sprint-101.md. Commit per task. Run `go test ./...` (in the Go 1.22
container if no host Go), daemon CTest + mock integration, platform-api CTest, shell
`tools/check-screen-wiring.sh` + CTest before finishing.
```

---

## Decisions locked

1. **Two deliverables, one sprint:** (A) dedicated Account screen redesign (shell-only,
   no backend change) and (B) on-device registration (backend + daemon + libplayos +
   shell wizard). Task order does A first so it can be hot-swapped and verified on the
   Ally before the backend lands.
2. **On-device registration is server-mediated through `accountd`.** The daemon never
   talks to Keycloak’s Admin API directly; it calls `POST {universe-url}/api/v1/accounts`
   on the account service, then links the profile with the normal `playos-device`
   password grant. `accountd` is the only holder of the Keycloak service-account secret.
3. **Self-registration creates `player` only.** No request field may set roles,
   groups, attributes, `emailVerified=true`, or admin/publisher rights. `accountd`
   assigns the realm default role and verifies the created user carries `player`.
4. **Keycloak Hosted Registration remains the web path.** This sprint adds a parallel
   on-device path with the same realm policy; it does not replace `/auth/register` or
   the S26 BFF. Keep the two consistent (email/password rules, `player` only).
5. **Username/email/password policy is enforced twice** (shell UX validation and
   `accountd` server-side): email format; username `^[a-z0-9][a-z0-9._-]{2,31}$`
   (lowercased, 3–32 chars); password ≥ 10 chars; confirm match (shell only). If a
   realm configures a stricter password policy, Keycloak rejects and `accountd` maps
   `invalid_password`.
6. **`accountd` create endpoint is public but bounded.** It mirrors public
   self-registration: strict JSON body, strict content type, no user enumeration more
   than the duplicate errors already exposed by registration, bounded request size,
   and an in-memory per-client rate limiter (default 20/hour, `PLAYOS_REGISTER_RATE_LIMIT=0`
   disables for tests; client key from `X-Forwarded-For` when
   `PLAYOS_TRUST_FORWARDED=1`, else `RemoteAddr`; compose sets the flag for Caddy).
7. **New accountd config:** `PLAYOS_DEFAULT_TENANT` (default `playos`),
   `KEYCLOAK_ADMIN_URL` (e.g. `http://keycloak:8080`), `KEYCLOAK_ADMIN_CLIENT_ID`
   (default `playos-accountd`), `KEYCLOAK_ADMIN_CLIENT_SECRET` (secret, via env/
   apply-secrets; never committed), `PLAYOS_REGISTER_RATE_LIMIT` (optional). If the
   admin client is unconfigured the endpoint returns `503 {"error":"unsupported"}` and
   the daemon maps `-ENOTSUP` so the UI can say registration is unavailable.
8. **Realm client:** add confidential service-account client `playos-accountd`
   (`serviceAccountsEnabled=true`, `standardFlowEnabled=false`,
   `directAccessGrantsEnabled=false`, `publicClient=false`) to the `playos` realm
   template with realm-management roles `manage-users` + `view-users`; secret injected
   by `apply-secrets.sh` from `ACCOUNTD_CLIENT_SECRET` (new `.env.example` secret).
   Drift normalisation already masks `secret`; add/extend the contract tests and update
   `docs/identity-selfhost.md` / `docs/account-selfhost.md`.
9. **Write endpoint contract:**

   ```http
   POST /api/v1/accounts
   Content-Type: application/json

   {"email":"you@example.com","username":"nikmes","password":"…","display_name":"Nikmes"}
   ```

   - `201 Created`: `{"ok":true,"account_id":"<keycloak-sub>","username":"nikmes","email":"you@example.com"}`
   - `400`: `{"error":"invalid_request"|"invalid_email"|"invalid_username"|"weak_password","message":"…"}`
   - `409`: `{"error":"email_in_use"|"username_in_use","message":"…"}`
   - `429`: `{"error":"rate_limited","message":"…"}`
   - `503`: `{"error":"unsupported"|"offline"|"timeout","message":"…"}`
   - `display_name` optional (defaults to `username`); maps to Keycloak `firstName` with
     `lastName` set to `Player` for the required user-profile fields (Keycloak 26.1.5
     rejects password grants as `Account is not fully set up` when `lastName` is
     missing).
   - Passwords are never echoed in responses or logs; request body is zeroed after use.
10. **Daemon `account.sock` contract (canonical PLOS frame, per Sprint-25 transport):**

    ```json
    {"v":1,"type":"AccountRegister","profile_id":"default","email":"…","username":"…","password":"…","display_name":"…"}
    ```

    Reply on the same connection:
    `{"v":1,"type":"AccountRegisterReply","ok":true,"state":"linked","account_id":"…","account_name":"nikmes"}`
    or `{"v":1,"type":"AccountRegisterReply","ok":false,"error":"<code>","message":"…"}`.
    Codes: `invalid_request`, `invalid_email`, `invalid_username`, `weak_password`,
    `email_in_use`, `username_in_use`, `rate_limited`, `offline`, `timeout`, `denied`,
    `link_failed`, `unsupported`, `already_linked`. On success the daemon seals the
    refresh token exactly like `AccountLinkPassword`, notifies init with
    `AccountLinkChanged`, and sets the profile state `ACCOUNT_LINKED`. If the account is
    created but the password grant fails, return `link_failed` (the shelf message tells
    the user to use “Sign in on this device”); never duplicate-create on retry.
11. **libplayos API (additive, SONAME 0, version 0.5.0):**

    ```c
    /* Create a PlayOSUniverse account and link this profile on success. */
    int playos_account_register(const char *profile_id, const char *email,
                                const char *username, const char *password);
    ```

    Returns `0` on success; negative errno mapping — `-EINVAL` invalid input,
    `-EEXIST` email/username in use, `-EAGAIN` rate limited, `-EACCES` denied,
    `-ENETUNREACH`/`-ETIMEDOUT` offline/timeout, `-ENOTSUP` backend unsupported,
    `-EIO` other/`link_failed`. Shell zeros its password buffer immediately after call;
    libplayos/daemon zero their copies too.
12. **Account screen is a full OpenXMB screen (`SCREEN_ACCOUNT`), not a glass popup.**
    Layout: `xmb_draw_topbar(..., -1)` + backdrop + page header “PlayOSUniverse /
    Your account on this device”; left identity card (profile avatar, name, state badge,
    linked account/email/role); right focusable action list (D-pad up/down, A to select),
    every row showing its inline keycap/action text. No bottom hint bar. States:
    unlinked, code, password/OSK, linked, reauth, error, unlink-confirm.
    - Unlinked actions: **A Link with a code**, **Y Sign in on this device**,
      **X Create a PlayOSUniverse account** (the registration wizard entry).
    - Code view: large spaced monospace code, activation URL (configured
      `universe-activate-url` or Keycloak verification URI), countdown, “This screen
      updates by itself”, **B Cancel** labelled inline.
    - Linked view: account name/email, **Y Sign in again** (reauth), **X Unlink this
      account** with confirm text spelling out **A Confirm / B Cancel**, **B Back**.
    - State errors always show a typed message and the actions to recover.
13. **New registration screen `SCREEN_ACCOUNT_REGISTER`** (debug `account-register`,
    alias `register` only if it does not collide; PERF scene `account_register`; state
    reset hook). Wizard: Email → Username (prefilled from email local part, editable) →
    Password (masked, ≥10) → Confirm password → Review (email, username, “Player
    account — no admin or publisher access”, terms toggle with A) → Creating… →
    success switches to `SCREEN_ACCOUNT` (linked) / errors stay with retry. B goes back
    one step; B on the first step (or after confirmation when dirty) cancels to
    `SCREEN_ACCOUNT`. OSK requests use `playos_input_request_text` with `masked=1` for
    passwords and zeroed buffers. No network or IPC in draw; the single bounded
    `playos_account_register()` call happens in update with the busy state shown.
14. **Documentation and pins close the loop:** update Part XV/Part XVI (on-device
    registration path + player-only rule), `platform-api.md` (new symbol + version),
    Sprint-25 account transport table pointer to this contract, shell contract/gap
    register (Account + Account Registration rows), `docs/account-selfhost.md` and
    `docs/identity-selfhost.md`, `playos-refdistro/versions.lock` and memorymap STATUS.

---

## Design

### Account screen (1920×1080 reference, `u = H/720`)

- Top bar: `xmb_draw_topbar(s, u, -1)` with the profile pill and status icons.
- Header: display text “PlayOSUniverse” (`xmb_font_scale(34, u)`, display semibold,
  `XMB_FOCUS_*`) + subtitle “Your account on this device”
  (`xmb_font_scale(17, u)`, body, `XMB_ON_SURF_VAR_*`).
- Body split (safe area `XMB_SAFE_X * u`, `XMB_SAFE_Y * u`):
  - **Left card** (`XMB_SURF_LOW` glass, radius `16u`): centered avatar disc using the
    profile colour; profile name; state chip (`Not linked` / `Linked` / `Sign in again`
    / `Offline`) with semantic accent; linked account name/email and a small `Player`
    role chip when linked; hint line “Linking is optional — offline play stays local.”
  - **Right action list:** vertical stack of focusable glass rows (`XMB_SURF_LOW`,
    focused row `XMB_SURF_CONT` + selection bloom, height `58u`, gap `10u`). Each row:
    leading keycap circle (`A`/`Y`/`X`), title (`body-medium`, `20u`), one-line
    description (`body`, `15u`, dim), trailing chevron. A activates the focused row;
    D-pad up/down moves focus. The list content swaps by state:
    - unlinked: *Link with a code* (A), *Sign in on this device* (Y), *Create a
      PlayOSUniverse account* (X);
    - code: code panel replaces the list with the code, URL, countdown;
    - password: step header `1 Email · 2 Password` plus current focus guidance;
    - linked: account summary actions *Sign in again* (only when reauth) and *Unlink
      this account*;
    - unlink-confirm: inline confirmation card “Unlink nikmes from Player 1? This
      removes the account from this profile and revokes its refresh token. **A Confirm
      · B Cancel**”.
- Status rows/messages use `XMB_ON_SURF_*`/`XMB_OUTLINE_*`; never draw a bottom hint row.

### Registration wizard screen

- Same topbar/backdrop/header pattern; header “Create a PlayOSUniverse account” and a
  four-step progress indicator (`Email · Username · Password · Review`) using capsule
  dots (filled = done/current).
- Center card (`XMB_SURF_LOW`, radius `16u`, width ~`760u`): step title, explanatory
  line, current values (email/username displayed as rows; password rows masked bullets
  only), inline field error line, and a primary action row (`A Continue` / `A Create
  account`), `B Back` shown inline in the card footer.
- Password step: requirements line (“At least 10 characters”), strength hint; confirm
  step rejects mismatch without sending anything.
- Review: summary rows, role note “This creates a Player account — no publishing or
  admin access”, terms toggle row with a visible checked state (`A` toggles), create
  button disabled until terms are accepted; while the daemon call is in flight show
  “Creating your account…” spinner/dots and no double-submit.
- Result: success transitions back to the Account screen (Linked) with a toast
  “Account created and linked”; errors keep the wizard on the relevant step with a
  typed message and retry.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | This sprint; update Part XV/Part XVI (on-device registration, player-only), `platform-api.md` (new API + 0.5.0), Sprint-25 transport table pointer; roadmap/SUMMARY/Result |
| `playos-cloud` | `identity/`: `playos-accountd` service-account client + `manage-users`/`view-users` roles, `ACCOUNTD_CLIENT_SECRET` render/apply/drift/tests/docs; `accountd`: `POST /api/v1/accounts` (Keycloak Admin client, tenant default, validation, rate limit, player role, OpenAPI, tests, compose env); C `daemon/`: `AccountRegister` handler + accountd client + create-then-link + error mapping + zeroing + CTest/mock integration; docs |
| `playos-platform-api` | `playos_account_register()` API header/source, error mapping, stub backend, version 0.5.0 (SONAME 0), `test_account` extensions, docs |
| `playos-shell` | Redesign `screen_account.c` as a full OpenXMB screen with inline keycaps and focus list; new `screen_account_register.c` wizard + enum/state/main/debug/PERF wiring; update `screen_system` entry only if needed; `docs/stitch-screen-contract.md` rows; host tests/check-screen-wiring |
| `playos-refdistro` | Bump pins (`playos-cloud`, `playos-platform-api`, `playos-shell`, spec) and build a dev image/OTA update for Ally verification |
| `playos-memorymap` | STATUS S101 row, pins, parked notes; recipe/contract references if needed |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S101-T1 | Contract lock: wire types/codes in Part XV/Part XVI/Sprint-25 pointer, `platform-api.md` `playos_account_register` signature and 0.5.0 bump, acceptance fixtures | `playos-spec` | done |
| S101-T2 | `accountd` `POST /api/v1/accounts`: Keycloak Admin client (`client_credentials`), tenant→realm resolution, validation, duplicate checks, `player` role, rate limiter, OpenAPI + Go tests against a mock Admin API | `playos-cloud` | done |
| S101-T3 | Identity stack: `playos-accountd` service-account client + least-privilege roles in realm template, `ACCOUNTD_CLIENT_SECRET` in render/apply-secrets/compose/.env.example, drift/contract tests, self-host docs | `playos-cloud` | done |
| S101-T4 | Daemon `AccountRegister`: account.sock handler, accountd HTTP client, create-then-password-grant link, token sealing + `AccountLinkChanged`, typed errors, zeroing, CTest + mock integration | `playos-cloud` | done |
| S101-T5 | `libplayos` `playos_account_register()` + stub + `test_account` errno mapping; library version 0.5.0 | `playos-platform-api` | done |
| S101-T6 | Shell Account screen redesign (OpenXMB full screen, identity card + focused action list, inline A/Y/X/B keycaps, code/password/linked/reauth/unlink-confirm/error states) + contract rows + wiring/tests | `playos-shell` | done |
| S101-T7 | Shell `SCREEN_ACCOUNT_REGISTER` wizard (OSK steps, validation, review/terms, busy/result/error states, debug route, PERF scene, state reset) + wiring/tests | `playos-shell` | done |
| S101-T8 | E2E + docs + close-out: real-stack LAN registration/link E2E (player-only, duplicate/weak/offline errors), Ally OSK walkthrough + screenshots, pins/image update, Result write-up, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `POST /api/v1/accounts` creates a Keycloak user in the configured realm with only the
   default `player` realm role (no admin/publisher), returns `201` with `account_id`,
   and maps invalid input, duplicates, rate limits and unavailable backend to the
   documented status codes/bodies; duplicate email and duplicate username are
   distinguishable; Go unit/integration tests cover each path.
2. The realm template contains the confidential `playos-accountd` service-account
   client with only `manage-users` + `view-users` realm-management roles; its secret is
   injected only from environment, never committed; `apply-realm.sh`, `check-drift.sh`
   and `check-secrets.sh` pass; `.env.example` and docs list the new config.
3. The daemon handles `AccountRegister` over `/run/playos/account.sock`, creates the
   account via `accountd`, then links the profile with the password grant; on success
   the sealed token exists (`0600` in `0700`, begins `PLSA1`), `profiles.json` has the
   new `linked_account_id`, and init receives `AccountLinkChanged`; errors are returned
   as the documented codes; no password appears in logs, `/data`, env or argv.
4. `libplayos` exposes `playos_account_register()` (version 0.5.0, SONAME 0) with
   documented errno mapping and a `-ENOTSUP` stub; host tests pass.
5. On the Ally, **System → Account** is a full OpenXMB screen (not a centered glass
   popup, no invisible hint bar): visible inline action labels/keys, focused action
   list navigation, code view with large code/URL/countdown, password step flow,
   linked/reauth states, and an unlink confirmation that spells out A Confirm / B
   Cancel; screenshots/OCR for unlinked, code, linked and confirm states are recorded.
6. On the Ally, **Create a PlayOSUniverse account** opens the wizard: OSK collects
   email, username, password and confirm (masked, buffers zeroed); review shows the
   Player-only notice and requires the terms toggle; submitting shows a busy state and
   creates + links the account end-to-end against the LAN Keycloak stack; a duplicate
   email/username, weak password or offline state shows a typed message with retry;
   success lands on the Account screen `Linked` with the new account name and a ticket
   succeeds via the bind probe.
7. Existing flows still work: device-code link/`/activate`, on-device password link,
   reauth, unlink/revoke, reboot persistence, `AccountLinkChanged`; `screen_account`
   debug route and `SCREEN_SYSTEM` index 8 unchanged; `tools/check-screen-wiring.sh`
   passes and host shell ctest is green (plus any new state tests).
8. `go test ./...`, daemon CTest + mock integration, platform-api CTest, shell CTest,
   `tools/check-screen-wiring.sh`, `tools/check-sprints.sh` and `mdbook build` pass;
   `playos-refdistro` pins are updated and the Ally runs an image containing the new
   shell/libplayos/daemon (hash-matched, evidence recorded).
9. Spec Result filled with commits/evidence; `SUMMARY.md`/roadmap/STATUS updated; pins
   bumped.

---

## Test Strategy

- **Host (Go):** mock Keycloak Admin API + token endpoint; create success (201),
  validation matrix, duplicate email/username, Keycloak 409 race, role assignment
  verification, rate limiter, unsupported when admin client unset, body zeroing/no
  password in response/logs; OpenAPI parses.
- **Host daemon (`ctest` + mock integration):** `AccountRegister` framing, create→link
  sequencing, link-failure `link_failed`, error mapping, password zeroing, socket peer
  checks; existing S25 daemon suite must stay green.
- **Host platform-api (`ctest`):** `playos_account_register` request JSON, errno
  mapping, stub `-ENOTSUP`, zeroing behavior.
- **Identity stack (real Keycloak 26.1.5 + Postgres):** `apply-realm.sh` fresh export →
  `check-drift.sh` twice; service-account creates a user via Admin API; new user has
  `default-roles-playos`/`player` and no admin/publisher; hosted registration still
  yields the same role.
- **Shell host:** clean build (zero warnings), `tools/check-screen-wiring.sh`,
  CTest including `screen_wiring`; state-reset tests for the new wizard state if
  extracted.
- **Real-stack LAN E2E:** daemon ↔ LAN accountd/Keycloak: successful registration +
  link, duplicate/weak/offline errors, unlink/revoke, reboot persistence, ticket
  verification.
- **On device (ROG Ally):** deploy via S78 hot-swap (never flash), walk the OSK wizard
  and Account screen with controller; capture screenshots/OCR for all states; verify
  token/linked_account_id/ticket; restore normal picker/physical controller and remove
  debug/test config. Hardware acceptance is claimed only for what is exercised on the
  Ally; anything not walked (e.g. cancel/dirty-discard edge) is recorded in STATUS
  §Parked.

---

## Risks

| Risk | Mitigation |
|---|---|
| Service-account secret or bootstrap admin misuse in `accountd` | Dedicated least-privilege client (`manage-users` + `view-users`), secret only via env/apply-secrets, drift/secret scans, tests assert no password/token logging |
| Public create endpoint abuse / spam | Bounded body, strict validation, per-client in-memory rate limit, duplicate responses only for registration fields; Caddy TLS; no role/attribute injection |
| Duplicate race between check and create | Map Keycloak 409 to `email_in_use`/`username_in_use`; tests cover both; never retry create blindly |
| Account created but link fails | Daemon returns `link_failed` without duplicating account; UI directs to “Sign in on this device”; E2E simulates token-endpoint failure |
| Password leakage in shell/daemon/Go | Zero buffers in shell OSK, libplayos, daemon and Go request body; never log password/request body; test log scan |
| Shell UI regression / invisible controls | S78 OpenXMB rules, inline keycaps in rows, wiring checker, screenshot/OCR verification on Ally; preserve S25 flows and debug routes |
| Blocking daemon call while drawing | Busy state shown before bounded (15 s) call; no draw-path I/O; input ignored until result; timeout mapped to retryable error |
| Keycloak 26.1.5 user-profile requirements (`firstName`/`lastName`) break create | T2 verifies against the real realm; update realm user profile/template if needed; `display_name` mapped consistently; drift tests |
| Scope creep into roles/social/cloud services | Registration is player-only; social buttons remain removed; no cloud saves/entitlements in this sprint |

---

## Result (2026-12-25)

**Closed:** 2026-12-25 on `playos-cloud` `834f69e`, `playos-platform-api` `b6e2ee7`,
`playos-shell` `606bca8`, `playos-spec` (this commit), `playos-refdistro` pins.

### Delivered

| Repo | Commit | Scope |
|---|---|---|
| `playos-cloud` | `834f69e` | `internal/registration` Keycloak Admin client + validation (email/username/password policy, duplicate checks, `player` verification, body zeroing); `POST /api/v1/accounts` on `accountd` with per-client rate limiting and `PLAYOS_DEFAULT_TENANT`/`KEYCLOAK_ADMIN_*` config; `playos-accountd` service-account client in the realm template + `ACCOUNTD_CLIENT_SECRET` in `apply-secrets.sh` (secret + `manage-users` + `view-users` roles) + compose/CI/docs; C daemon `AccountRegister` (create via accountd then password-grant link, typed errors, password zeroing, `link_failed`) |
| `playos-platform-api` | `b6e2ee7` | `playos_account_register(profile_id, email, username, password)` with errno mapping, zeroing, version 0.5.0 (SONAME 0); `test_account` register cases |
| `playos-shell` | `606bca8` | Dedicated OpenXMB Account screen (`SCREEN_ACCOUNT`): backdrop/topbar, identity card, focusable action rows with visible inline A/Y/X/B labels, code view with large code/URL/countdown, password step view, linked/re-auth states, unlink confirm; new `SCREEN_ACCOUNT_REGISTER` wizard (`screen_account_register.c`, debug `account-register`, PERF `account_register`, state reset): email → username (suggested from email, Y to change) → password → confirm → review rows (edit email/username/password, terms toggle, create) → submitting/result; host build zero warnings, 21/21 CTest, wiring checker 17 screens, contract/gap-register rows |
| `playos-refdistro` | pin commit | `versions.lock` pins for cloud/platform-api/shell/spec; platform-api package version 0.5.0; components cross-built and hot-swapped on the Ally |

### Evidence

- `go test ./...` green (registration validation/keycloak mock/duplicate/role cleanup/transport; httpapi handler/rate limit; existing suites); OpenAPI parses.
- Daemon: host CTest 3/3, daemon↔mock integration `OK`; cross-built musl `playos-account`.
- `playos-platform-api`: 7/7 CTest including `test_account` register success/error mapping.
- Shell: zero-warning build, 21/21 CTest including `screen_wiring`, `tools/check-screen-wiring.sh` 17 screens.
- Real Keycloak 26.1.5 stack (`auth.playos.lan:8443`): `POST /api/v1/accounts` 201 with `account_id`; duplicate email 409 `email_in_use`; weak password 400; created user carries `default-roles-playos` + `player`; service account token works with only `manage-users`/`view-users`.
- ROG Ally (0.3.25 + bind-mounted S101 libplayos/daemon/shell): Account screen screenshots for Linked, unlink confirmation, Not linked (inline A/Y/X rows and B Back); registration wizard Email step and OSK overlay prompt; daemon `AccountRegister` on profile `u5` returned `{"ok":true,"state":"linked","account_name":"s101dev2"}` with sealed token `PLSA1` (0600/0700) and `linked_account_id`; test account/user removed and profile unlinked afterwards; device restored to the picker with the physical controller.

### Deviations / parked

- Keycloak 26.1.5 requires non-empty `lastName` for the password grant (`Account is not fully set up` when empty), so `accountd` sets `firstName=display_name` and `lastName="Player"`; the effective `player` role is verified through `role-mappings/realm/composite` (avoids granting `view-realm` just to read `/roles/player`).
- Full automated typing through the OSK is not available via devd input; the wizard was verified visually step-by-step and the daemon registration/link path was exercised end-to-end on device via `account.sock`. A human OSK typing walkthrough of every wizard step remains a parked manual check.
- Full Buildroot image/OTA update containing S101 (libplayos 0.5.0, new daemon/shell) is parked on the dev image build; the Ally verification above used bind-mounted hot-swap components on 0.3.25.
- Navigation follow-up (`playos-shell` `0f92378`): **B on Home no longer opens the user picker/login screen** — it only clears an active library search; switching users remains an explicit action (System → Switch User / Profile → switch). Verified on the Ally hot-swap (Home scene stayed after B; no picker).
- Download-queue persistence follow-up: the Downloads queue is now a **device-global** persisted store in `/data/config/downloads.json` (versioned JSON, atomic temp+fsync+rename, `.bak`, corrupt fallback; active transfers reload as paused/interrupted). Verified on host (`test_downloads`) and on the Ally: seeded store loaded into Network → Downloads across a shell restart (paused 45% + completed), X clear-completed rewrote the store and produced `.bak`.


### QR follow-up (2026-12-28)

The device-code link state now renders a scannable QR code (with a 4-module quiet
zone) encoding the activation URL with `user_code` appended (`url[?&]user_code=CODE`),
so a phone camera opens the link with the code already filled in and no manual typing
is needed; the short code and URL remain visible as a fallback. QR encoding is done
once on `AccountLinkStart` via a vendored Nayuki MIT QR generator (`qr_codegen.c`,
`account_qr.c`); no platform API or daemon change is required because the daemon's
configured activation URL plus `code` reconstructs the complete link. Host test:
`account_qr` (URL composition, QR size/finder checks, long URL).
