# Sprint 151 — Amazon SES Email Delivery, Verification and Password Reset

**Goal:** Turn on real transactional email for PlayOSUniverse with Amazon SES and close the
remaining holes around it: the live identity stack sends Keycloak verification and
password-reset emails from `playos.dev`, the accountd on-device registration path also
triggers Keycloak's `VERIFY_EMAIL` action, the PlayOS login theme exposes the working
forgot-password flow, and there is one repeatable local Mailpit rehearsal plus one verified
live SES walkthrough — no OS/image/ABI change.

**Primary outcome:** On the live VPS `auth.playos.dev`, realm `playos` has `verifyEmail=true`,
`resetPasswordAllowed=true` and an Amazon SES `smtpServer`; a disposable registration
receives a verification email, its link sets `emailVerified=true`, a password-reset email
resets the password, and `security-audit.sh` / `check-drift.sh` / `public-smoke.sh` stay
green with the SMTP warning gone; `identity/scripts/test-smtp-local.sh` proves the same flows
against Mailpit locally; `POST /api/v1/accounts` sends verification when
`PLAYOS_ACCOUNT_VERIFY_EMAIL=1`.

**Status:** 🟡 Specified (2027-01-01) — implementation not started; implementation-ready.
Operator-gated on the owner's Amazon SES account, DNS records at GoDaddy, sandbox-exit
approval and SMTP credentials (task S151-T1). Code tasks S151-T2..T4 can be implemented
before the credentials exist; the live enablement task S151-T6 waits on T1.

**Sequencing:** Follows the identity work of [Sprint 103](Sprint-103.md) (VPS identity stack),
[Sprint 120](Sprint-120.md) (SMTP-gated `verifyEmail`/`resetPasswordAllowed`, `apply-secrets.sh`,
`security-audit.sh`, local Mailpit rehearsal) and the auth pages of
[Sprint 141](Sprint-141.md)/[Sprint 144](Sprint-144.md). Independent of Lane R (S148–S150)
and the agent-native SDK track; do not touch `playos-foundation` site pages in this sprint.
Touches `playos-cloud` (realm scripts, `internal/registration`, `internal/httpapi`,
`identity/docker-compose.yml`, `.env.example`, docs, tests), `playos-spec`,
`playos-memorymap`; no `playos-foundation`, `playos-refdistro`, `playos-init`,
`playos-runtime` or `playos-platform-api` change. If S120-era scripts changed since this spec
was written, re-read them first — the flag mechanism is the contract, not the line numbers.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-spec playos-memorymap playos-foundation; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [Sprint 120](Sprint-120.md) (SMTP-gated flags + operator steps),
this sprint, `playos-cloud/AGENTS.md`, `playos-cloud/docs/security-hardening.md`,
`playos-cloud/docs/identity-selfhost.md` §SMTP, `playos-cloud/docs/identity-vps-deploy.md`,
`playos-cloud/identity/scripts/{apply-secrets.sh,render-realm.sh,security-audit.sh,check-drift.sh,public-smoke.sh,public-preflight.sh,test-public-config.sh,test-public-local.sh}`
and `playos-cloud/internal/registration/registration.go` + its tests.

### State of the world (verified 2027-01-01)

- **Live VPS:** `ssh root@2.31.11.15` (Hetzner, `auth.playos.dev` = `2.31.11.15`), stack under
  `/opt/playos-cloud/identity`, compose project `playos-identity`, containers
  `postgres/keycloak/accountd/web/caddy` (+ marketplace and cloud services). Last observed
  realm `playos`: `verifyEmail=false`, `resetPasswordAllowed=false`, `smtpServer={}`,
  `registrationAllowed=true`; `SMTP_HOST` unset in `/opt/playos-cloud/identity/.env`.
  4 users, all `emailVerified=false`, no `VERIFY_EMAIL` required action.
- **Existing mechanism (S120):** `SMTP_HOST` + `SMTP_FROM` in `identity/.env` are the gate.
  `apply-secrets.sh` sets `verifyEmail=true`, `resetPasswordAllowed=true` and `smtpServer`
  (with password) when set, and clears them when unset. `render-realm.sh` renders the same
  flags into the realm template; `security-audit.sh` fails when realm flags differ from SMTP
  configuration and previously reported a warning while SMTP was unset. `check-drift.sh`
  compares the live realm with the rendered template. `public-preflight.sh` warns when SMTP is
  unset. `identity/.env.example` already lists `SMTP_HOST/PORT/USER/PASSWORD/FROM/
  FROM_DISPLAY_NAME/STARTTLS/SSL/AUTH`.
- **Admin access from scripts:** `identity/scripts/lib.sh` `load_env`, `load_defaults`,
  `compose`, `kc_probe`, `admin_token` (prefers `KC_AUTOMATION_CLIENT_ID`/
  `KC_AUTOMATION_CLIENT_SECRET` client_credentials; falls back to `KC_ADMIN_*`). Use these
  helpers — never print tokens or secrets.
- **Keycloak login theme:** `playos-cloud/identity/keycloak/themes/playos/login/` has
  `theme.properties` (`parent=keycloak.v2`, `import=common/keycloak`), `template.ftl`,
  `footer.ftl`, `messages/messages_en.properties`, `resources/css/playos.css`. The login form
  itself comes from the parent theme, which renders the forgot-password link when
  `resetPasswordAllowed=true`; verify that in the local rehearsal and add/override message
  keys only if something is missing. No email theme exists today (Keycloak default emails).
- **Account creation paths:**
  - Website sign-up: `web` BFF `/auth/register` → Keycloak authorize with `prompt=create`
    (Keycloak self-registration; `verifyEmail=true` makes Keycloak apply `VERIFY_EMAIL` and
    send the email).
  - On-device/API sign-up: accountd `POST /api/v1/accounts` →
    `internal/registration.Service.CreateAccount` (`playos-cloud/internal/registration/
    registration.go`) creates the user via the Admin API with `emailVerified:false` and a
    permanent password. `KEYCLOAK_ADMIN_URL=http://keycloak:8080`,
    `KEYCLOAK_ADMIN_CLIENT_ID=playos-accountd`, `ACCOUNTD_CLIENT_SECRET` are already in the
    `accountd` compose block; `httpapi.handleCreateAccount` returns
    `{ok, account_id, username, email}` in `api/openapi.yaml` (`CreateAccountResponse`).
  - `CreateAccount` currently does **not** call `execute-actions-email`, so this path sends
    no verification email even when SMTP is enabled.
- **Local rehearsal:** `identity/scripts/test-public-local.sh` starts a disposable compose
  project (`name: playos-public-test`, `auth.lvh.me:18443`) and covers the public stack;
  S120 documented Mailpit (`mailpit` on the identity network, SMTP 1025, HTTP API 8025)
  but there is no committed automated SMTP/verification/reset script yet.

### Gotchas that will cost hours

- **Never print or commit secrets.** `.env` stays mode 600 on the VPS; the SES SMTP password
  exists only in `/opt/playos-cloud/identity/.env` and AWS. Scripts must not echo
  `SMTP_PASSWORD`, admin tokens or SES credentials; `apply-secrets.sh` prints host/from only.
- **`update-public-origin.sh` wipes `smtpServer`:** the docs note it deliberately does not
  preserve the injected SMTP password. Always run `apply-secrets.sh` **after** any
  `update-public-origin.sh`/realm import, then `check-drift.sh`.
- **`apply-realm.sh` with `FORCE_REALM_IMPORT=1` on a realm with users is forbidden** (it can
  destroy users). Use `apply-secrets.sh` for SMTP flags and `send-verification-emails.sh`
  for existing users.
- **SES sandbox:** before production access is granted, SES only delivers to verified
  addresses and returns `MessageRejected` for everything else. A "no email arrived" report
  is most often a sandbox or unverified-DKIM problem, not a Keycloak bug — check the SES
  sending status and Keycloak logs (`docker logs playos-identity-keycloak-1`).
- **DNS propagation matters:** DKIM CNAMEs, MAIL FROM MX/TXT and DMARC must be verified in
  SES before testing; GoDaddy DNS can take minutes to an hour. Do not weaken
  `security-audit.sh` to hide a mismatch; fix the env/realm state.
- **`accountd` `execute-actions-email` needs the service account to have manage-users.**
  It already creates users and assigns roles, so `playos-accountd` normally has it; if the
  call returns 403, inspect the client's service-account roles instead of adding broad admin
  roles. The endpoint is
  `PUT /admin/realms/{realm}/users/{id}/execute-actions-email` with a JSON array body
  `["VERIFY_EMAIL"]` (send `Content-Type: application/json` and a short lifespan such as
  `lifespan=86400` query parameter if supported; default lifespan is fine).
- **Email sending failure must not delete a created account.** If the verification action
  fails after `POST /users` succeeded, keep the account, log a warning without secrets, and
  report the failure additively (do not roll back or mark it verified).
- **Existing users stay unverified** until they click a link. Sending `VERIFY_EMAIL` adds a
  required action; do not mark accounts verified server-side as a shortcut.
- **`test-public-local.sh` preserves any rendered realm** and restores it in cleanup; any
  new Mailpit rehearsal must do the same and must use its own compose project name, ports
  and network, never the live `playos-identity` stack.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 151 — Amazon SES Email Delivery, Verification and Password Reset.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-151.md — the complete,
agent-ready spec. Also read /home/nikmes/playos/playos-cloud/AGENTS.md,
docs/security-hardening.md, docs/identity-selfhost.md, docs/identity-vps-deploy.md,
identity/scripts/{lib.sh,apply-secrets.sh,render-realm.sh,security-audit.sh,check-drift.sh,
public-smoke.sh,test-public-config.sh,test-public-local.sh} and
internal/registration/registration.go + internal/registration/registration_test.go.

WORK ISOLATED: implement only in playos-cloud. playos-spec and playos-memorymap are updated
only at close-out (S151-T7); playos-foundation and all other repositories are read-only
reference. Operator tasks (AWS SES account/DNS/SMTP credentials, T1) are human-owned: do not
create cloud accounts, buy services, change DNS or log into AWS. Do not touch the live VPS
until T1 is complete and the live-enablement task T6 is explicitly authorized.

DELIVERABLE: local Mailpit E2E script proving verification + password-reset flows; accountd
on-device registration triggering VERIFY_EMAIL when PLAYOS_ACCOUNT_VERIFY_EMAIL=1 (additive,
failure-safe, tested); a safe existing-user verification email script; docs/env plumbing;
and after T1, live SES enablement with realm flags, drift/smoke/audit green and recorded
evidence. See Acceptance Criteria in the sprint.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-cloud status -sb && git -C playos-cloud
log --oneline -3, then read the files above. Commit per task. Run `go test ./...` in
playos-cloud, `bash -n` on new scripts, and `tools/check-sprints.sh`/`mdbook build` in
playos-spec at close-out. Follow the task order and stop at T6 if the operator credentials
are not yet in place; record T1 as the blocker instead of inventing an SMTP provider.
```

---

## Decisions locked

1. **Amazon SES (EU region `eu-central-1`), SMTP interface.** Use
   `email-smtp.eu-central-1.amazonaws.com` port `587` STARTTLS with SES SMTP credentials
   (`SMTP_USER`/`SMTP_PASSWORD` generated by the SES console, not IAM access keys). Verify
   `playos.dev` with DKIM CNAMEs and a custom MAIL FROM subdomain (`mail.playos.dev`,
   SPF + MX) plus `_dmarc.playos.dev` (`p=none` initially). From address is
   `PlayOS <no-reply@playos.dev>`. The live region/provider is recorded in the Result; a
   different SES region is acceptable only if recorded and reflected in `SMTP_HOST`.
2. **The S120 `SMTP_HOST`/`SMTP_FROM` gate remains the single source of truth** for realm
   `verifyEmail`/`resetPasswordAllowed` and `smtpServer`. No second env switch for the flags;
   `apply-secrets.sh` stays idempotent and clears SMTP when the vars are removed.
3. **Accountd on-device registration sends verification via an explicit env gate.**
   `PLAYOS_ACCOUNT_VERIFY_EMAIL=1` enables a best-effort `execute-actions-email` call with
   `["VERIFY_EMAIL"]` after a successful `CreateAccount`. Default `0` keeps local/CI stacks
   and existing clients unchanged. Compose passes `${PLAYOS_ACCOUNT_VERIFY_EMAIL:-0}` to
   `accountd`; `.env.example` documents it; the live `.env` sets `1` when SMTP is enabled.
4. **Additive result/logging only for registration.** `CreateAccount`'s existing fields and
   HTTP response stay; add an optional field (e.g. `verification_email`:
   `"sent"|"failed"|"disabled"` or a boolean `verification_email_sent`) to the result/JSON and
   OpenAPI, and log failures without changing the 201 outcome. Do not delete the created user
   when email delivery fails.
5. **Existing unverified users get one audited backfill script, not bulk auto-verification.**
   `identity/scripts/send-verification-emails.sh` lists users with `emailVerified=false`
   (paged) and sends `VERIFY_EMAIL` with `--apply` (dry-run default; `--user <username>`
   supported; prints counts/username, never secrets). The operator chooses whether/when to
   run it against the live realm; the Result records the count sent. No `emailVerified=true`
   without the user's click; no login lockout for existing accounts in this sprint.
6. **PlayOS login theme uses Keycloak's built-in forgot-password link.** Verify the rendered
   "Forgot password?" link and reset screens with `resetPasswordAllowed=true` in the local
   rehearsal; only add message keys/theme overrides if something is missing or visually
   broken. PlayOS-branded email templates are **parked** (Keycloak default emails are
   acceptable for v1); record that as parked.
7. **No live stack mutation without explicit authorization.** Local rehearsal uses a
   disposable compose project + Mailpit; live VPS steps (T6) run only after the owner
   supplies SES credentials and confirms in the task. Back up before changing the realm
   (`backup-postgres.sh`), and verify with `check-drift.sh`/`public-smoke.sh`/
   `security-audit.sh`.
8. **Evidence requires human-controlled mailboxes.** Automated proof lives in Mailpit; live
   proof uses a disposable account with an owner-controlled address (or SES mailbox
   simulator only if explicitly documented as non-delivery proof); the disposable Keycloak
   user is deleted after verification/reset. Record the exact commands/results, not secrets.
9. **No OS/image/ABI change.** No `playos-refdistro`/`playos-init`/`playos-platform-api`
   edits; no device testing is needed. `playos-cloud` Go tests + scripts + live VPS evidence
   are the acceptance layers.

---

## Design

### Live SMTP configuration (operator, T1)

In `/opt/playos-cloud/identity/.env` (root, mode 600; never committed):

```sh
SMTP_HOST=email-smtp.eu-central-1.amazonaws.com
SMTP_PORT=587
SMTP_USER=<SES SMTP username>
SMTP_PASSWORD=<SES SMTP password>
SMTP_FROM=PlayOS <no-reply@playos.dev>
SMTP_FROM_DISPLAY_NAME=PlayOS
SMTP_STARTTLS=true
SMTP_SSL=false
SMTP_AUTH=true
PLAYOS_ACCOUNT_VERIFY_EMAIL=1
```

Enablement sequence on the VPS (after T1 credentials exist):

```sh
cd /opt/playos-cloud/identity
./scripts/backup-postgres.sh
./scripts/apply-secrets.sh     # enables verifyEmail/resetPasswordAllowed + smtpServer
./scripts/check-drift.sh
./scripts/public-smoke.sh https://auth.playos.dev
./scripts/security-audit.sh
```

`apply-secrets.sh` must keep printing only host/port/from and the flags. The expected
security-audit result after enablement is **0 failures** with the SMTP warning gone.

### Accountd registration verification flow

`internal/registration.Service.CreateAccount` (after creating the user and resolving its
ID, before returning):

1. If `verifyEmail` gate is disabled (`PLAYOS_ACCOUNT_VERIFY_EMAIL` unset/`0`): behave exactly
   as today.
2. If enabled: obtain the admin service-account token (existing token cache) and
   `PUT /admin/realms/{realm}/users/{id}/execute-actions-email` with JSON body
   `["VERIFY_EMAIL"]` and `Content-Type: application/json`.
3. On 2xx, record `verification_email: "sent"` in the result; on non-2xx/transport error, log
   a bounded warning (user id + status only, never credentials) and record `"failed"`; the
   account remains created and the call returns success (`201`).
4. `httpapi.handleCreateAccount` includes the additive field only when enabled (or always as
   `"disabled"` — choose one stable shape and document it in `api/openapi.yaml` and tests).

Tests (mock `httptest` Keycloak as the existing `mockKeycloak` does) assert: no call when
disabled; correct path/method/body when enabled; account still returned when the action
endpoint returns 500; no token/password values appear in logs/errors.

### Existing-user verification emails

`identity/scripts/send-verification-emails.sh` uses `lib.sh` helpers:

- `--help`; default **dry-run** printing `would send: <username>` lines and a count;
- `--apply` sends `execute-actions-email` for each `emailVerified=false` user (paged via
  `first`/`max`, bounded); `--user NAME` limits to one; `--limit N` caps; skips verified
  accounts; reports `sent/failed` counts; exits non-zero on any failure; never prints
  tokens/passwords/emails (usernames okay).
- `bash -n` checked; no live run unless the operator requests it in T6.

### Local Mailpit rehearsal (automated)

`identity/scripts/test-smtp-local.sh` mirrors `test-public-local.sh`'s disposable-compile
setup (unique project name/network/ports, dummy secrets, `auth.lvh.me`), adds a `mailpit`
service on the identity network (`axllent/mailpit`, SMTP 1025, HTTP API 8025, no host port
or a local port only), renders the realm with `SMTP_HOST=mailpit SMTP_PORT=1025` and
`SMTP_FROM=PlayOS <no-reply@auth.lvh.me>` with `SMTP_AUTH=false`/`SMTP_STARTTLS=false` as
appropriate for Mailpit, starts the stack, then:

1. **Registration path (Keycloak self-registration):** create a disposable user through the
   BFF/Keycloak registration flow (or the local admin API equivalent if the UI path is
   proven in `test-public-local.sh`), assert `verifyEmail=true` is rendered, wait for the
   Mailpit message, extract the verification link, open it, assert the user becomes
   `emailVerified=true`, and sign in.
2. **Password reset path:** request a reset via the login page/BFF, capture the Mailpit
   link, set a new password, sign in with the new password.
3. **Accountd path:** with `PLAYOS_ACCOUNT_VERIFY_EMAIL=1`, call `POST /api/v1/accounts`
   through the local BFF/`accountd` route, assert a verification email arrives in Mailpit
   and the response reports the additive field; clean up the user.
4. Tear down the stack and restore any preserved rendered realm; exit non-zero on any
   failure; print a concise PASS/FAIL summary with counts only.

If a step is impossible against the current BFF surfaces, document the exact surface and
test the equivalent Keycloak Admin API/flow directly — the invariant is that both the
web-registration and accountd paths produce a working verification email and reset works
with Mailpit.

### Login theme / forgot password

The theme inherits `keycloak.v2`. In the local rehearsal take a screenshot of the login
page with `resetPasswordAllowed=true` and confirm the forgot-password link appears and
leads to Keycloak's reset form; add `messages_en.properties` keys only if the label is
missing/awkward. Keep the PlayOS theme palette/styles untouched unless a fix is needed.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `identity/scripts/{send-verification-emails.sh,test-smtp-local.sh}`; `internal/registration` (`PLAYOS_ACCOUNT_VERIFY_EMAIL`, `execute-actions-email`, additive result/OpenAPI), tests; `identity/docker-compose.yml`/`.env.example`; login theme verification/fixes; docs (`security-hardening.md`, `identity-selfhost.md`, `identity-vps-deploy.md`, `AGENTS.md`); live enablement evidence |
| `playos-spec` | This sprint, Result, roadmap + SUMMARY status (S151) |
| `playos-memorymap` | `STATUS.md` SMTP operator warning/parked row → done/live evidence; `MODULES`/pins as needed |

**No platform repos change:** `playos-refdistro`, `playos-init`, `playos-compositor`,
`playos-runtime`, `playos-platform-api`, `playos-shell`, `playos-foundation` site code,
`playos-marketplace`. No `versions.lock` bump.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S151-T1 | **Operator (human):** create AWS account/MFA/billing alarm, choose `eu-central-1`, verify `playos.dev` in SES (DKIM CNAMEs, custom MAIL FROM `mail.playos.dev`, DMARC at GoDaddy), request production access (record approval), create SES SMTP credentials, add `SMTP_*` + `PLAYOS_ACCOUNT_VERIFY_EMAIL=1` to `/opt/playos-cloud/identity/.env` (mode 600) | operator (AWS/GoDaddy/VPS) | not started |
| S151-T2 | Add `PLAYOS_ACCOUNT_VERIFY_EMAIL` to `internal/registration` + accountd compose/env example; call `execute-actions-email` best-effort after `CreateAccount`, additive result + OpenAPI; unit tests for enabled/disabled/failure and mock request body; update docs | `playos-cloud` | not started |
| S151-T3 | Add `identity/scripts/send-verification-emails.sh` (dry-run default, `--apply`, `--user`, paging, no secrets) + `bash -n`/dry-run check; document operator run in docs | `playos-cloud` | not started |
| S151-T4 | Add `identity/scripts/test-smtp-local.sh` disposable Mailpit rehearsal covering verification (web + accountd) and password reset, cleanup/rendered-realm preservation; run it locally and record output | `playos-cloud` | not started |
| S151-T5 | Verify the login theme renders forgot-password + reset pages with `resetPasswordAllowed=true` (screenshot/evidence), add missing `messages_en.properties` keys if needed; extend `test-public-config.sh` if flag assertions are missing | `playos-cloud` | not started |
| S151-T6 | **Live enablement (operator-authorized):** on the VPS run backup → `apply-secrets.sh` → `check-drift.sh` → `public-smoke.sh` → `security-audit.sh`; test disposable registration verification + password reset with an owner-controlled mailbox (delete test user); optionally run `send-verification-emails.sh --apply` for current unverified users; capture evidence (no secrets) | `playos-cloud` (VPS) | not started |
| S151-T7 | Close-out: Result with evidence, README/AGENTS/docs status, roadmap/SUMMARY updates, memorymap STATUS `pin`/SMTP rows, commit/push each repo | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Live VPS realm `playos` reports `verifyEmail=true` and `resetPasswordAllowed=true` with an
   Amazon SES `smtpServer` (host/port/from recorded; password never printed);
   `security-audit.sh` is 0 failures with the SMTP warning gone; `check-drift.sh` and
   `public-smoke.sh https://auth.playos.dev` pass.
2. A disposable live registration receives a verification email from `playos.dev` (SES
   accepted), clicking the link sets `emailVerified=true`, and the disposable user is then
   removed; evidence recorded without credentials.
3. A disposable live password-reset request delivers the email and the reset link changes
   the password and allows sign-in; the disposable user is removed.
4. Local `identity/scripts/test-smtp-local.sh` passes end-to-end against Mailpit:
   Keycloak self-registration verification, accountd `POST /api/v1/accounts` verification
   with `PLAYOS_ACCOUNT_VERIFY_EMAIL=1`, and password reset; stack and rendered-realm state
   are cleaned up.
5. `PLAYOS_ACCOUNT_VERIFY_EMAIL` is documented in `.env.example`/docs and plumbed in
   compose; `go test ./...` in `playos-cloud` passes with tests for the registration
   verification call (disabled path unchanged, failure keeps the account, no secret leaks);
   OpenAPI response updated additively.
6. `send-verification-emails.sh` dry-run lists unverified users safely and `--apply` sends
   only when requested; the Result records whether it was run and the count.
7. Login page with `resetPasswordAllowed=true` shows the working forgot-password link and
   reset form in the local rehearsal; missing message keys, if any, are fixed and evidenced.
8. No secret/token/password appears in git, logs, or the Result; no OS/image/ABI changes;
   `check-sprints.sh`/`mdbook build` pass and the spec Result/roadmap/SUMMARY and memorymap
   STATUS are updated.

---

## Test Strategy

- **Go unit/integration (`go test ./...` in `playos-cloud`):** registration verification
  request shape, env gate, additive result, failure-safe path, OpenAPI drift; existing
  accountd/httpapi tests stay green.
- **Script checks:** `bash -n` for new/changed scripts; `check-secrets.sh` static scan;
  `send-verification-emails.sh` dry-run against a mock/local realm or a stopped stack
  (no live side effects).
- **Local Docker/Mailpit (`test-smtp-local.sh`):** the automated proof for verification
  and password reset on both registration paths; no live stack touched.
- **Live VPS (manual/operator-authorized):** SES domain + DKIM verification, realm flags,
  drift/smoke/security audit, disposable real-mailbox verification and reset, cleanup.
- **No QEMU/device/ROG Ally testing** — this sprint has no OS image change.

---

## Risks

| Risk | Mitigation |
|---|---|
| AWS SES production access delayed or rejected | Start the request in T1 while code tasks land; keep the sandbox test with verified addresses; record status honestly; never fake delivery |
| DKIM/MAIL FROM/DMARC DNS misconfigured | Add exact records from SES, wait for verification, test with Mailpit first; check SES console diagnostics before blaming Keycloak |
| SMTP password/token leaks | `.env` 600 on VPS only; scripts never echo; no secrets in git/logs/Result; use SES SMTP credentials, not IAM keys |
| `apply-secrets.sh`/`update-public-origin.sh` state drift | Always run `apply-secrets.sh` after origin/realm updates; `check-drift.sh` + `security-audit.sh` after every change |
| Existing users forced out or wrongly verified | Never bulk-mark verified; `VERIFY_EMAIL` required action only via user click; existing-user backfill script is opt-in and audited; no login lockout |
| accountd verification call breaks registration | Best-effort call after create; failure keeps account and returns success with `"failed"`/warning; unit tests cover failure path |
| Local rehearsal touches live stack | Unique disposable compose project/network/ports + rendered-realm backup/restore; explicit cleanup trap |
| Email deliverability/spam in tests | Send from verified `playos.dev`, DMARC `p=none` initially; test with real mailbox via operator; record bounces/SES status |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
