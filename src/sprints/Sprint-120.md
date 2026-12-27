# Sprint 120 — VPS and Keycloak Security Hardening

**Goal:** Close the gaps found by the 2026-12-27 security audit of the public
PlayOSUniverse VPS (`playos-auth-01`, `2.31.11.15`) and its Keycloak/Compose stack:
apply pending host security updates and the pending reboot, move the pinned container
images to current patched releases, harden the Keycloak master and `playos` realms
(admin MFA, brute-force and password policy, audit events, least-privilege clients),
lock down SSH/firewall and the Docker daemon, add Caddy security headers, harden the
Compose containers, add encrypted offsite backups with a tested restore drill, add
email verification/password reset when SMTP is available, and ship a read-only security
audit script that keeps the deployment honest. The live `auth.playos.dev` identity flow
and the Sprint 118 `store.playos.dev` deployment must stay healthy throughout.

**Primary outcome:** A repeatable `security-audit.sh` run on the VPS reports clean after
the hardening: host on the current kernel with no pending reboot, patched pinned images,
master-realm brute force/password policy/MFA enforced, `admin` disabled, realm audit
events on, SSH key-only with no X11/agent forwarding, Caddy security headers + HSTS on
every public response while `/admin` and `/realms/master` stay 404, hardened Compose
services healthy, encrypted offsite backups including `.env` with a verified restore
drill, and registration/device-code linking/`store.playos.dev` still working end to end.

**Status:** 🟡 Specified (2026-12-27) — implementation not started.

**Sequencing:** Start **after [Sprint 118](Sprint-118.md)** lands: S118 edits the same
`playos-cloud` Compose file, Caddyfile, cloud-init and VPS deployment and adds
`marketplaced` + the `store.playos.dev` site block + `/srv/marketplace` (or the 100 GB
volume mount) — do not edit those files concurrently. The host-only tasks (reboot,
SSH, firewall) and repo-only tests may be prepared earlier but must be applied in a
coordinated maintenance window. Independent of S24/S119 (no shell/image/device change).
Depends on [Sprint 103](Sprint-103.md) (public VPS identity stack), S27, S109–S111,
S117 and S118. Touches `playos-cloud` (identity Compose/Caddyfile/versions/scripts/
cloud-init/docs/tests), `playos-spec` (this sprint, Result, roadmap), `playos-memorymap`
(STATUS, security notes), `playos-refdistro` (pins only at close-out). The VPS is the
runtime target; no image/rootfs change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-spec playos-memorymap playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
ssh -o BatchMode=yes root@2.31.11.15 'hostname && uname -r && cat /etc/os-release | head -2'
```

Then read, in this order:
`playos-spec/src/sprints/Sprint-118.md` (what S118 added to the same stack),
`playos-spec/src/sprints/Sprint-103.md`,
`playos-cloud/docs/identity-vps-deploy.md`,
`playos-cloud/docs/identity-selfhost.md`,
`playos-cloud/docs/cloud-services-selfhost.md`,
`playos-cloud/AGENTS.md`,
`playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,proxy/Caddyfile.lan,versions.lock,.env.example}`,
`playos-cloud/identity/scripts/{lib.sh,apply-secrets.sh,apply-realm.sh,render-realm.sh,filter-realm.jq,check-drift.sh,check-secrets.sh,init-cloud-db.sh,backup-postgres.sh,public-smoke.sh,public-preflight.sh,test-public-config.sh,test-public-local.sh,run-tests.sh}`,
`playos-cloud/identity/deploy/hetzner-cloud-init.yaml`,
`playos-cloud/identity/realm/playos-realm.json`,
`playos-cloud/identity/keycloak/themes/playos/login/`,
`playos-cloud/tests/identity/test_contract.py`,
`playos-memorymap/{STATUS.md,07-security.md,08-gotchas.md}`.

### State of the world (condensed — audit 2026-12-27; re-verify before applying)

- **Host:** Hetzner Cloud CAX11 (aarch64), public IPv4 `2.31.11.15`, hostname
  `playos-auth-01`, Ubuntu 26.04.1, kernel `7.0.0-48`, 38 GB root disk (~29 GB free
  before S118), 2 GB swap, chrony synced, `unattended-upgrades` active, apt reported
  0 upgradable, **reboot pending since 2026-12-26 06:48** (`/var/run/reboot-required`).
  Only `root` (password locked) + `nobody`; one `/root/.ssh/authorized_keys` (600).
  UFW active: 22/80/443 tcp + 443 udp; fail2ban `sshd` active (hundreds of failures
  banned already). Public listeners only 22/80/443; Keycloak listener is loopback
  `127.0.0.1:8080`.
- **Effective SSH config (insecure defaults still active):** `permitrootlogin
  prohibit-password`, `pubkeyauthentication yes`, **`passwordauthentication yes`**,
  `kbdinteractiveauthentication no`, `permitemptypasswords no`, **`x11forwarding yes`**,
  **`allowagentforwarding yes`**, `allowtcpforwarding yes`, `maxauthtries 6`,
  `clientaliveinterval 0`.
- **Compose stack:** project `playos-identity` from `/opt/playos-cloud/identity`;
  `postgres` (`postgres:16-alpine`), `keycloak` + `keycloak-tools`
  (`quay.io/keycloak/keycloak:26.1`), `accountd`, `leaderboardd`, `achievementd`,
  `web`, `caddy` (`caddy:2.8.4-alpine`), plus S118's `marketplaced`/volume/store site.
  Pins live in `identity/versions.lock` (`KEYCLOAK_IMAGE`, `POSTGRES_IMAGE`,
  `CADDY_IMAGE`); Compose defaults match. Containers currently have **no**
  `security_opt`, `cap_drop`, `read_only`, resource limits, or healthchecks on
  caddy/postgres/keycloak; Caddy/Postgres run default users; no `/etc/docker/daemon.json`
  (no log rotation). Docker 29.10.2 / Compose v5.8.1.
- **Keycloak realm `playos`:** `sslRequired external`, `registrationAllowed true`,
  `verifyEmail false`, `resetPasswordAllowed false`, `passwordPolicy "length(10)"`,
  `bruteForceProtected true` (failureFactor 10, waitIncrement 60, maxFailureWait 900,
  maxDelta 43200), `eventsEnabled false`, `adminEventsEnabled false`,
  `accessTokenLifespan 300`. Clients: `playos-web` public PKCE S256 redirect
  `https://auth.playos.dev/auth/callback`; `playos-device` public with
  `directAccessGrantsEnabled true` + device grant; `playos-accountd` confidential
  service account mapped to realm-management `view-users` + `manage-users`;
  `playos-publisher` confidential service account (added in S117 template, applied by
  S118); built-in `admin-cli` public with direct grants. IdPs `github`/`google`
  disabled. Existing players: at least one registered account.
- **Master realm:** `admin` disabled, `playos-admin` enabled (no MFA), **no brute-force
  protection**, **no password policy**, `eventsEnabled false`,
  `adminEventsEnabled false`, `accessTokenLifespan 60`.
- **Caddy:** one site for `{$PROXY_DOMAIN}` = `auth.playos.dev` (S118 adds a
  `store.playos.dev` site block), blocks `/admin`, `/admin/*`, `/realms/master`,
  `/realms/master/*` (encoded-bypass probes returned 404), routes `/realms/*`,
  `/resources/*`, `/api/v1/leaderboards/*`, `/api/v1/achievements/*`, `/api/*`,
  `/healthz`, `/auth/*`, `/activate*`, fallback `web`; ACME Let's Encrypt cert valid
  until 2027-03-25, SAN only `auth.playos.dev`; TLS 1.1 rejected. **No security headers
  at all**, `server: Caddy` exposed.
- **Secrets:** `/opt/playos-cloud/identity/.env` (mode 600, root) holds `KC_ADMIN_*`,
  `KC_BOOTSTRAP_ADMIN_*`, DB passwords, `PLAYOS_TICKET_KEYS`, `ACCOUNTD_CLIENT_SECRET`,
  `PLAYOS_WEB_SESSION_KEY` and (after S118) `PUBLISHER_CLIENT_SECRET` /
  `PLAYOS_MARKETPLACE_*`. Never print or commit any value. Admin API is reachable only
  on loopback with the public Host header (`KEYCLOAK_ADMIN_BASE=http://127.0.0.1:8080`,
  `KEYCLOAK_ADMIN_HOST=auth.playos.dev`), using `KC_ADMIN_*`; `scripts/lib.sh` has
  `admin_token` / `kc_probe`.
- **Backups:** cron `0 3 * * * /opt/playos-cloud/identity/scripts/backup-postgres.sh >> /var/log/playos-identity-backup.log 2>&1`;
  mode-600 SQL dumps in `/var/backups/playos-identity` (700), keep 14 per database;
  recent dumps exist for `keycloak`, `playos_account`, `playos_leaderboards`,
  `playos_achievements` (S118 adds `playos_marketplace`). **Local-only, no offsite
  copy, `.env` not backed up, restore not rehearsed on this host.**
- **Existing repo hardening:** `docs/identity-vps-deploy.md` §7 (dedicated master admin,
  disable bootstrap admin), §8 (backups/restore), §10 (updates/rollback); cloud-init
  installs ufw/fail2ban/unattended-upgrades; `test-public-config.sh` checks the public
  Caddyfile; `public-smoke.sh` checks discovery, admin blocked, BFF session, site and
  cloud-service 401s; `identity/scripts/run-tests.sh` runs the contract tests.

### Gotchas that will cost hours

- **Never run `apply-realm.sh` with force/override on the live realm** — it wipes users.
  All live realm changes go through non-destructive admin-API upserts (`lib.sh`
  `admin_token`/`kc_probe`); update the realm template/filter and run `check-drift.sh`
  so drift stays clean.
- Rotating `KC_BOOTSTRAP_ADMIN_*` does not rotate an existing master admin. Scripts
  prefer `KC_ADMIN_*`; keep the sole admin working and never log in with credentials on
  the command line (use env/loopback). Keep a break-glass path (open SSH session,
  Hetzner console) until a new SSH session and admin token are proven.
- Changing SSH config can lock you out: write a drop-in, run `sshd -t`, reload, then
  open a **new** SSH session and prove key login before closing the current one. Keep
  `PermitRootLogin prohibit-password`.
- Caddy security headers/CSP must not break the Keycloak login theme, `/activate`,
  `/auth/*` BFF flows or the store site block. Keycloak pages use local CSS/fonts/img
  and inline styles/scripts; test registration/login/activate/store (curl + browser),
  keep CSP conservative or start without CSP if any flow breaks, and never break the
  S118 `/api/v1/marketplace/*` and `/packages/*` routes (Range/HEAD downloads).
- `read_only` / `cap_drop` can break Postgres init, Keycloak tmp/cache (`/tmp`,
  `/opt/keycloak/data`), Caddy binding 80/443 and `marketplaced` temp uploads; test the
  full stack with a local Compose run and `run-tests.sh` before deploying.
- Keycloak major/minor upgrades can change realm export fields and defaults: re-run
  contract tests, `check-drift.sh`, theme/login and device-code linking; stay on the
  current major (26.x) unless a tested step-up is explicitly chosen. Postgres stays on
  16.x (no major dump/restore jump).
- Do not enable HSTS `includeSubDomains` until every `*.playos.dev` hostname (main site,
  `auth`, `store`, any future host) is confirmed HTTPS; `max-age` alone is safe now.
- Backups and `.env` contain password hashes/secrets: encrypted at rest, mode 600,
  never in git or logs; rehearse restore in a throwaway Postgres/container, not on the
  live databases.
- Enabling `verifyEmail` without a working SMTP server blocks registration. Apply
  SMTP + verification only after a successful email E2E test; otherwise keep it off and
  park the operator action.
- S118 may have added `marketplaced`, `/srv/marketplace`, a store Caddy site block and
  new `.env` keys; rebase and preserve them in every Compose/Caddyfile/cloud-init edit.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 120 — VPS and Keycloak Security Hardening.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-120.md — the complete,
agent-ready spec. Also read Sprint-118.md, playos-cloud/docs/identity-vps-deploy.md,
playos-cloud/AGENTS.md, playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,
versions.lock,.env.example}, playos-cloud/identity/scripts/*, and
playos-cloud/tests/identity/test_contract.py.

WORK ISOLATED: repository edits belong in playos-cloud; playos-spec is limited to this
sprint/roadmap/SUMMARY/Result and playos-memorymap to STATUS/security notes. The VPS at
root@2.31.11.15 is the deployment target (SSH key auth). Never print or commit secrets.
The close-out task S120-T10 is coordinator-owned — do NOT do it.

DELIVERABLE: harden the live VPS and Keycloak stack per the sprint: host updated and
rebooted, patched pinned image versions, master+playos realm hardening with admin MFA and
events, SSH/firewall/Docker-daemon hardening, Caddy security headers/HSTS, hardened
Compose services, encrypted offsite backups including .env with a tested restore drill,
SMTP email verification/password reset when SMTP credentials are supplied, and a
read-only security-audit.sh regression gate — with login, registration, device-code
linking and store.playos.dev verified healthy after each step.

FIRST ACTIONS: verify repo state and SSH access, read the files above, take a backup,
then start with S120-T1 (host reboot/update baseline). Commit per task. Run the repo
checks (`test-public-config.sh`, `run-tests.sh`/`public-smoke.sh` against the stack,
`check-drift.sh`, `bash -n` on scripts, `docker compose config`, shellcheck where
available) and record evidence for each acceptance criterion.
```

---

## Decisions locked

1. **Code-first, apply with backups.** Every hardening change lands in `playos-cloud`
   (pins, Compose, Caddyfile, cloud-init, scripts, docs, tests) and is then applied to
   the VPS with a database backup before realm/stack changes and a smoke check after
   each step. Live realm edits use non-destructive admin-API upserts; forced realm
   import is forbidden on the live realm.
2. **Maintenance window and reboot.** S120-T1 schedules the pending reboot to activate
   the already-installed kernel/security updates, after backing up and confirming
   health; expected downtime is under a few minutes. The live user/device flow is
   verified after reboot before proceeding. Ansible-style repeatability is not required;
   the cloud-init file and docs must reproduce the SSH/Docker/firewall settings.
3. **Patched images, same majors.** At implementation time pick the newest stable
   patched tags for Keycloak (26.x), Postgres (16.x) and Caddy (2.8.x or current tested
   minor), record them in `identity/versions.lock` + Compose defaults + docs, verify
   locally and on the VPS. Do not jump a major version in this sprint; record the
   chosen versions in the Result.
4. **MFA for the master admin.** The sole master-realm admin (`playos-admin`, or its
   replacement) gets TOTP enforced (required action `CONFIGURE_TOTP` or equivalent) with
   recovery codes kept offline by the operator; `admin` stays disabled; master realm
   gets brute-force protection and a password policy. If operator enrollment is not
   possible in the session, leave the required action set and record the operator step
   explicitly — never leave MFA silently unplanned.
5. **No live-realm lockout without a break-glass.** Every admin/SSH change keeps the
   current session open until a new session/token is proven; credentials stay in `.env`
   (600) or loopback, never shell history/logs.
6. **Headers are conservative and verified.** Add HSTS (`max-age`, `includeSubDomains`
   only after confirming every subdomain is HTTPS), `X-Content-Type-Options: nosniff`,
   `X-Frame-Options`/`frame-ancestors`, `Referrer-Policy`, `Permissions-Policy`, and
   suppress `Server` where feasible; verify theme login/register/activate and store
   routes. CSP ships only if it is proven not to break Keycloak/BFF/store.
7. **Email verification and password reset are gated on SMTP.** No self-hosted mail
   server on the VPS. Add the optional `SMTP_*` env contract and non-destructive apply;
   enable `verifyEmail`/`resetPasswordAllowed` only after a real email E2E test. If the
   operator has not supplied SMTP credentials, park that task with the explicit operator
   action in `playos-memorymap/STATUS.md`; do not enable it half-working.
8. **Offsite backups include `.env` and a restore drill.** Dumps are copied off the VPS
   to an operator-provided encrypted destination (Hetzner Storage Box/S3/second host)
   via env contract, with retention and integrity checks; `.env` is archived encrypted
   in the same backup path. A restore drill restores Keycloak, account and store DBs +
   `.env` into a throwaway target and passes smoke. If no offsite destination exists at
   implementation time, that part is parked with the operator action recorded — the
   encrypted local archive and restore drill still land.
9. **Least-privilege clients/roles.** Review `playos-device` (is password/Ropc grant
   still required by the current Ally/S101/S25 flow?), `playos-accountd`'s
   realm-management `manage-users` scope, and `admin-cli`; remove or narrow what code
   and device flows do not need, and document what remains and why.
10. **Audit gate stays.** A read-only `identity/scripts/security-audit.sh` (host, SSH,
    firewall, ports, image pins, Keycloak policies/events/clients, Caddy headers/admin
    blocks, backups, container hardening) runs on the VPS and must report clean; it is
    the regression gate for future deploys.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `identity/versions.lock` + `docker-compose.yml` image defaults; `docker-compose.yml` container hardening/limits/log rotation; `proxy/Caddyfile` (+ `.lan` if shared) security headers; `deploy/hetzner-cloud-init.yaml` SSH drop-in, Docker daemon.json, unattended-upgrades/reboot policy; `scripts/` new harden/audit/apply-hardening + `backup-postgres.sh` (env/offsite) + `apply-secrets.sh` (SMTP/roles) + `public-smoke.sh`/`test-public-config.sh`/`test-public-local.sh`/`public-preflight.sh`/`run-tests.sh` updates; `realm/playos-realm.json` + `render-realm.sh`/`filter-realm.jq`/`apply-realm.sh`/`check-drift.sh` policy updates; `tests/identity/test_contract.py`; `docs/identity-vps-deploy.md` + new `docs/security-hardening.md` (or §security section) + `AGENTS.md`; `.env.example` new `SMTP_*`/offsite key names. |
| `playos-spec` | This sprint + roadmap/SUMMARY registration; `Result`; a short security-ops note in `identity-backbone.md` if operational rules need a spec home. |
| `playos-memorymap` | `STATUS.md` row/next-up/parked, `07-security.md` VPS hardening notes, verification evidence references. |
| `playos-refdistro` | Pins only at close-out (`playos-cloud`/`playos-spec` commits). No image/rootfs change. |

No shell, init, platform-api, runtime, marketplace service code, samples, tools or
foundation changes. Device acceptance is limited to confirming the existing linked
account and registration/linking flow still work after VPS changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S120-T1 | Host update + reboot baseline: record audit state, backup, apt update/upgrade, schedule/perform the pending reboot, verify kernel/containers/auth smoke, document the maintenance window and rollback | `playos-cloud` (docs/scripts) + VPS | not started |
| S120-T2 | Image currency: choose current stable patched tags for Keycloak/Postgres/Caddy, update `versions.lock` + Compose defaults + docs, run local/contract/public-config tests, deploy on VPS, verify users/clients/realm/theme/drift and store unaffected; record rollback | `playos-cloud` | not started |
| S120-T3 | Keycloak admin/realm hardening: master brute-force + password policy + events, admin TOTP required action, keep `admin` disabled; `playos` realm password policy/brute-force/events/adminEvents; review/narrow `playos-device`, `playos-accountd`, `admin-cli`; non-destructive apply script + template/filter/drift + tests + docs | `playos-cloud` | not started |
| S120-T4 | SSH, firewall and host hardening: sshd drop-in (`PasswordAuthentication no`, no X11/agent forwarding, auth tries/grace/client-alive, root key-only), cloud-init persistence, UFW IPv6 + Hetzner firewall check, fail2ban, unattended-upgrades/reboot-required policy, Docker daemon log rotation; prove new SSH session before closing old; docs | `playos-cloud` + VPS | not started |
| S120-T5 | Caddy edge hardening: HSTS + security headers (nosniff, frame options/frame-ancestors, referrer, permissions policy), suppress `Server`, preserve `/admin` + `/realms/master` blocks and S118 store site; extend `test-public-config.sh`/`public-smoke.sh` header assertions; verify login/register/activate/store theme | `playos-cloud` | not started |
| S120-T6 | Container and Docker hygiene: `no-new-privileges`, `cap_drop`/`cap_add` least privilege, `read_only`+tmpfs where supported, memory/CPU/pids limits, healthchecks, log rotation; local Compose full-stack test + contract tests; deploy VPS; verify healthy/no restarts/headroom; rollback path | `playos-cloud` | not started |
| S120-T7 | Backups, secrets and offsite DR: encrypted archive of `.env` + all DB dumps, optional offsite upload env contract + retention + integrity check, restore drill into throwaway target (keycloak/account/store DBs + `.env`), cron/log evidence, docs §8; park offsite only if operator destination absent | `playos-cloud` + VPS | not started |
| S120-T8 | SMTP email verification + password reset (conditional on operator SMTP credentials): `SMTP_*` env contract, non-destructive realm SMTP/verifyEmail/resetPasswordAllowed apply, theme/messages, template/filter/drift, tests; E2E registration email + reset; else park with operator action | `playos-cloud` + VPS | not started |
| S120-T9 | Read-only `security-audit.sh` regression gate: host/SSH/UFW/ports, image pins, Keycloak master/realm policies/events/clients, Caddy headers/admin blocks, backups/restore recency, container hardening, TLS; pass/fail report; add static checks to CI/tests and docs; run on VPS and record report | `playos-cloud` | not started |
| S120-T10 | Close-out: Result write-up, pins (`playos-refdistro`), roadmap/SUMMARY status, `playos-memorymap` STATUS/security/parked, docs, commits and push | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. VPS is rebooted onto the updated kernel with `/var/run/reboot-required` absent,
   `apt list --upgradable` empty, all `playos-identity` containers healthy, and
   `public-smoke.sh` + `store.playos.dev` smoke green; evidence recorded in the Result.
2. `identity/versions.lock` + Compose defaults pin the chosen patched Keycloak/Postgres/
   Caddy versions; `test-public-config.sh`/local tests pass; live realm `playos` keeps
   existing users, clients (`playos-web`, `playos-device`, `playos-accountd`,
   `playos-publisher`), roles and theme; `check-drift.sh` is clean; login, registration
   and device-code linking still work.
3. Master realm has brute-force protection and a password policy, `eventsEnabled`/
   `adminEventsEnabled` on, only the dedicated admin active with TOTP enforced (or the
   required action set and operator enrollment recorded), `admin` disabled; `playos`
   realm audit events on and password policy/brute-force as documented; clients/roles
   reviewed and documented; `/admin` and `/realms/master` remain 404 publicly.
4. `sshd -T` proves password authentication off, no X11/agent forwarding, root key-only,
   auth tries/grace/client-alive set; a new SSH key session succeeds; cloud-init
   reproduces the settings; UFW/Hetzner firewall expose only 22/80/443, fail2ban active;
   unattended-upgrades and reboot-required handling documented; Docker log rotation
   configured.
5. Every public HTTP response on `auth.playos.dev` (and `store.playos.dev` after
   S118) carries the agreed security headers (HSTS, nosniff, frame policy, referrer,
   permissions policy) on success and error responses; `Server: Caddy` suppressed;
   theme login/registration/activate/store flows verified; admin/master blocked.
6. Every Compose service has `no-new-privileges`, least capabilities, resource limits,
   healthcheck and log rotation where applicable; local full-stack Compose test and
   contract tests pass; live containers healthy with no restart loops and memory
   headroom on the CAX11.
7. Backups cover all `playos_*` + `keycloak` databases plus encrypted `.env`; encrypted
   offsite copy verified with retention/integrity checks (or parked with the explicit
   operator action in STATUS); restore drill restores Keycloak/account/store DBs +
   `.env` into a throwaway target and passes smoke; cron/log evidence recorded.
8. SMTP email verification and password reset are enabled and E2E-verified when SMTP
   credentials were supplied; otherwise parked with the operator action recorded and
   `verifyEmail=false`/`resetPasswordAllowed=false` left explicit.
9. `security-audit.sh` runs clean on the VPS, its checks are documented and wired into
   tests/CI where applicable; `docs/identity-vps-deploy.md`/new hardening doc describe
   the runbook; all touched repos committed and pushed; Result filled and pins updated.
10. No regression to live users, device-code linking, identity/cloud-service smoke or
    `store.playos.dev`; S118 additions preserved.

---

## Test Strategy

- **Host/static:** shell syntax (`bash -n`) and shellcheck where available; `docker
  compose config`; `identity/scripts/test-public-config.sh` (including new header/admin
  block assertions); `identity/scripts/test-public-local.sh` disposable stack where
  applicable; `identity/scripts/run-tests.sh` against the local stack with the contract-
  test admin seam; Python `tests/identity/test_contract.py`; `check-sprints.sh` and
  `mdbook build` for the spec.
- **VPS live:** maintenance-window application with backup first; `public-smoke.sh` and
  `store` smoke; `security-audit.sh` report; `sshd -T`; `docker inspect` hardening/limits;
  curl header checks on success/error responses; admin/master bypass probes; Keycloak
  admin API state checks; container health/restart counts and memory; restore drill on a
  throwaway Postgres/container; SSH new-session proof before closing the old one.
- **On device (ROG Ally):** confirm the already-linked account and a fresh
  registration/device-code link still work against `auth.playos.dev`; no image rebuild
  or hardware/firmware acceptance is claimed.
- **Unverified/blocked:** SMTP email delivery and MFA enrollment require operator
  credentials/authenticator; offsite upload requires an operator destination. If not
  supplied during implementation, those items are recorded as parked with the exact
  operator action rather than reported as done.

---

## Risks

| Risk | Mitigation |
|---|---|
| SSH or Keycloak admin lockout | Keep current session open; test `sshd -t`, open a new key-only SSH session before closing; keep break-glass console; prove admin token before closing; keep `KC_ADMIN_*` in `.env` only |
| Outage during image upgrade/reboot | Set maintenance window, back up DBs first, pin previous versions for rollback, verify health/smoke after each step; store rollback notes in docs |
| Caddy headers break Keycloak theme/BFF/activate/store | Apply conservative headers first, test all public flows (curl + operator browser), ship CSP only if proven safe; keep S118 store routes intact |
| Container hardening breaks services | Test full local Compose + contract tests before VPS; apply per service; rollback the commit/pins on failure |
| Email verification enabled without SMTP blocks registrations | Gate on real email E2E; keep disabled and park otherwise |
| Backups/offsite leak secrets | Encrypted archive, mode 600, never in git/logs; restore drill only on throwaway target |
| Keycloak upgrade changes realm export/drift | Stay same major, run contract tests + `check-drift.sh`, verify theme/login/linking; re-baseline template only with evidence |
| Conflicts with S118/S24/S119 | Sequence after S118; rebase and preserve `marketplaced`, store site block, volume and `.env` keys; schedule VPS maintenance separately |

---

## Result

**Closed:** _(filled at close-out)_
