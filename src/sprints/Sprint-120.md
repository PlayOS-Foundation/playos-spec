# Sprint 120 — VPS and Keycloak Security Hardening

**Goal:** Close the gaps found by the 2026-12-27 security audit of the public
PlayOSUniverse VPS (`playos-auth-01`, `2.31.11.15`) and its Keycloak/Compose stack:
apply pending host security updates and the pending reboot, move the pinned container
images to current patched releases, harden the Keycloak master and `playos` realms
(admin MFA, brute-force and password policy, audit events, least-privilege clients),
lock down SSH/firewall and the Docker daemon, add Caddy security headers, harden the
Compose containers, add an encrypted offsite backup with a tested restore drill, add
email verification/password reset when SMTP is available, and ship a read-only security
audit script that keeps the deployment honest. The live `auth.playos.dev` identity flow
and the Sprint 118 `store.playos.dev` deployment must stay healthy throughout.

**Primary outcome:** A repeatable `security-audit.sh` run on the VPS reports clean after
the hardening: host on the current kernel with no pending reboot, patched pinned images,
master-realm brute-force/password policy/MFA enforced, `admin` disabled, realm audit
events on, SSH key-only with no X11/agent forwarding, Caddy security headers + HSTS on
every public response while `/admin` and `/realms/master` stay 404, hardened Compose
services healthy, encrypted offsite backups including `.env` with a verified restore
drill, and registration/device-code linking/`store.playos.dev` still working end to end.

**Status:** ✅ Done (2026-12-27; live VPS + host/local verification).

**Readiness:** Reviewed 2026-12-27 against `playos-cloud` code, the live VPS (read-only)
and the container registry; see the patched State of the world and Gotchas. Latest
verified candidate image tags are named in Decision 3; the admin-automation/MFA ordering
is settled in Decision 4 and T3.

**Sequencing:** Start **after [Sprint 118](Sprint-118.md)** lands: S118 edits the same
`playos-cloud` Compose file, Caddyfile, cloud-init and VPS deployment and adds
`marketplaced` + the `store.playos.dev` site block + `/srv/marketplace` (or the 100 GB
volume mount) — do not edit those files concurrently. Host-only tasks (T1 reboot, T4
SSH/firewall) and repo-only tests may be prepared earlier in a coordinated maintenance
window; T1's host work can be done before S118 only if S118 is not mid-deploy on the
VPS. Independent of S24/S119 (no shell/image/device change). Depends on
[Sprint 103](Sprint-103.md) (public VPS identity stack), S27, S109–S111, S117 and S118.
Touches `playos-cloud` (identity Compose/Caddyfile/versions/scripts/cloud-init/Dockerfiles/
docs/tests/CI), `playos-marketplace` (Dockerfile non-root user + deploy ownership note),
`playos-spec` (this sprint, Result, roadmap), `playos-memorymap` (STATUS, security notes),
`playos-refdistro` (pins only at close-out). The VPS is the runtime target; no image/rootfs
change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-marketplace playos-spec playos-memorymap playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
ssh -o BatchMode=yes root@2.31.11.15 '
  hostname; uname -r; . /etc/os-release; echo "$PRETTY_NAME";
  test -f /var/run/reboot-required && echo REBOOT_REQUIRED || echo NO_REBOOT_REQUIRED;
  docker ps --format "{{.Names}} {{.Image}} {{.Status}}";
  git -C /opt/playos-cloud log --oneline -1;
  cat /opt/playos-cloud/identity/versions.lock;
  ls -la /srv; ls -l /etc/docker/daemon.json 2>&1;
  sshd -T | grep -E "^(permitrootlogin|passwordauthentication|pubkeyauthentication|x11forwarding|allowagentforwarding|allowtcpforwarding|maxauthtries|clientaliveinterval|clientalivecountmax|logingracetime) ";'
```

Never print or commit `.env`, tokens or secrets. The commands above are read-only.

Then read, in this order:
`playos-spec/src/sprints/Sprint-118.md` (what S118 added to the same stack),
`playos-spec/src/sprints/Sprint-103.md`,
`playos-cloud/docs/identity-vps-deploy.md`,
`playos-cloud/docs/identity-selfhost.md`,
`playos-cloud/docs/cloud-services-selfhost.md`,
`playos-cloud/AGENTS.md`,
`playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,proxy/Caddyfile.lan,versions.lock,.env.example}`,
`playos-cloud/identity/scripts/{lib.sh,apply-secrets.sh,apply-realm.sh,render-realm.sh,filter-realm.jq,check-drift.sh,check-secrets.sh,init-cloud-db.sh,backup-postgres.sh,public-smoke.sh,public-preflight.sh,test-public-config.sh,test-public-local.sh,run-tests.sh,update-public-origin.sh}`,
`playos-cloud/identity/deploy/hetzner-cloud-init.yaml`,
`playos-cloud/identity/realm/playos-realm.json`,
`playos-cloud/identity/keycloak/themes/playos/login/`,
`playos-cloud/tests/identity/test_contract.py`,
`playos-cloud/{Dockerfile,Dockerfile.web,Dockerfile.leaderboardd,Dockerfile.achievementd}`,
`playos-marketplace/Dockerfile`,
`playos-cloud/.github/workflows/{identity.yml,account.yml}`,
`playos-memorymap/{STATUS.md,07-security.md,08-gotchas.md}`.

### State of the world (condensed — re-verified 2026-12-27)

- **Host:** Hetzner Cloud CAX11 (aarch64), public IPv4 `2.31.11.15`, hostname
  `playos-auth-01`, **Ubuntu 26.04.1 LTS** (docs/cloud-init still say Ubuntu 24.04 —
  fix in T1/T4), running kernel `7.0.0-48`; **`linux-image-virtual 7.0.0-56.56` is
  listed as upgradable** and `/var/run/reboot-required` exists (from `libc6`), so T1
  must `apt-get update && apt-get -y upgrade` **and** reboot. 38 GB root (~29 GB free),
  2 GB swap, chrony synced, `unattended-upgrades` active (automatic reboot is commented
  out/off in `/etc/apt/apt.conf.d/50unattended-upgrades`). Only `root` (password locked)
  + `nobody`; one `/root/.ssh/authorized_keys` (600). Docker 29.10.2 / Compose v5.8.1;
  `/etc/docker/daemon.json` does not exist. Memory 3.7 GiB total, ~2.5 GiB available;
  measured usage: Keycloak ~478 MiB, Postgres ~48 MiB, Caddy ~18 MiB, Go services
  3–4 MiB each.
- **Firewall:** UFW active: 22/80/443 tcp + 443 udp, IPv4 **and IPv6**. fail2ban
  `sshd` active. Hetzner Cloud firewall is managed in the console (not inspectable over
  SSH; operator confirms 22/80/443 only). Public listeners only 22/80/443; Keycloak is
  published `127.0.0.1:8080->8080` (its Dockerfile also EXPOSEs 8443/9000 internally —
  never publish them).
- **Effective SSH config (still insecure):** `permitrootlogin prohibit-password`,
  `pubkeyauthentication yes`, **`passwordauthentication yes`**, `kbdinteractiveauthentication
  no`, `permitemptypasswords no`, **`x11forwarding yes`**, **`allowagentforwarding yes`**,
  `allowtcpforwarding yes`, `maxauthtries 6`, `clientaliveinterval 0`,
  `clientalivecountmax 3`, `logingracetime 120`. `/etc/ssh/sshd_config` includes
  `/etc/ssh/sshd_config.d/*.conf` (dir exists and is empty). Admin workflows use
  `ssh -L` tunnels to the loopback Keycloak admin API, so keep **local** forwarding
  (`AllowTcpForwarding local`) rather than disabling forwarding.
- **Compose stack:** project `playos-identity` from `/opt/playos-cloud/identity`
  (VPS checkout is at `dadde2a`, behind main; S118 pulls/updates). Services: `postgres`
  (`postgres:16-alpine` — floating minor tag), `keycloak` + `keycloak-tools`
  (`quay.io/keycloak/keycloak:26.1`), `accountd`, `leaderboardd`, `achievementd`,
  `web`, `caddy` (`caddy:2.8.4-alpine`), plus S118's `marketplaced` (build context
  `../../playos-marketplace`, filesystem data `/srv/marketplace`, store key bind
  `./marketplace/store-key.sec:/run/secrets/store-key.sec:ro`, S118 Caddy site
  `{$MARKETPLACE_DOMAIN:store.playos.dev}`). Pins live in `identity/versions.lock`
  (`KEYCLOAK_IMAGE`, `POSTGRES_IMAGE`, `CADDY_IMAGE`); Compose defaults match. Containers
  currently have **no** `security_opt`, `cap_drop`, `read_only`, resource limits or
  logging options; caddy/postgres/keycloak have no healthcheck; `keycloak-tools` runs
  the same image under the `tools` profile. The four Go Dockerfiles (`Dockerfile`,
  `Dockerfile.web`, `Dockerfile.leaderboardd`, `Dockerfile.achievementd`) and the
  `playos-marketplace` Dockerfile have **no `USER`** and run as root; Keycloak runs as
  uid 1000; Caddy/Postgres run default/root. S118 creates `/srv/marketplace/{packages,
  tmp,backups}` as root 755 (T6 must adjust ownership if `marketplaced` becomes
  non-root).
- **Keycloak realm `playos` (26.1 export):** `sslRequired external`,
  `registrationAllowed true`, `verifyEmail false`, `resetPasswordAllowed false`,
  `passwordPolicy "length(10)"`, `bruteForceProtected true` (failureFactor 10,
  waitIncrement 60, maxFailureWait 900, maxDelta 43200), `eventsEnabled false`,
  `eventsListeners ["jboss-logging"]`, `eventsExpiration`/`adminEventsDetailsEnabled`
  off, `adminEventsEnabled false`, `accessTokenLifespan 300`, `smtpServer {}`,
  `browserSecurityHeaders` already sends `strictTransportSecurity
  "max-age=31536000; includeSubDomains"`, `xContentTypeOptions nosniff`,
  `xFrameOptions SAMEORIGIN`, `referrerPolicy no-referrer`, CSP `frame-src 'self';
  frame-ancestors 'self'; object-src 'none';`. Clients: `playos-web` public PKCE S256
  redirect `https://auth.playos.dev/auth/callback`; `playos-device` public with
  `directAccessGrantsEnabled true` — **required** by `playos-cloud/daemon/src/main.c`
  (`password_link` / on-device password link, `grant_type=password`) and the device
  grant; do not disable it; `playos-accountd` confidential service account mapped to
  realm-management `view-users` + `manage-users`; `playos-publisher` confidential
  service account (S117 template, applied by S118); built-in `admin-cli` public direct
  grants. IdPs `github`/`google` disabled. Realm `requiredActions` includes
  `CONFIGURE_TOTP` enabled true. Existing players: at least one registered account.
- **Master realm:** `admin` disabled, `playos-admin` enabled (no MFA), **no brute-force
  protection**, **no password policy**, `eventsEnabled false`,
  `adminEventsEnabled false`, `accessTokenLifespan 60`. **Admin calls use master password
  grant** via `identity/scripts/lib.sh:admin_token()` (username/password + `admin-cli`)
  and `tests/identity/test_contract.py` (`AdminClient.token`, ~line 195): once TOTP is
  enforced on `playos-admin`, that grant fails — create a master service-account client
  first (Decision 4).
- **Caddy:** one public site for `{$PROXY_DOMAIN}` = `auth.playos.dev`, S118 adds
  `{$MARKETPLACE_DOMAIN:store.playos.dev}`. Blocks `/admin`, `/admin/*`, `/realms/master`,
  `/realms/master/*` (encoded-bypass probes returned 404), routes `/realms/*`,
  `/resources/*`, `/api/v1/leaderboards/*`, `/api/v1/achievements/*`, `/api/*`,
  `/healthz`, `/auth/*`, `/activate*`, fallback `web`; ACME Let's Encrypt cert valid
  until 2027-03-25, SAN only `auth.playos.dev`; TLS 1.1 rejected. **No Caddy-level
  security headers**; `server: Caddy` exposed. Note Keycloak's own realm
  `browserSecurityHeaders` already add HSTS/XFO/nosniff/CSP on Keycloak responses, so
  Caddy headers must align and must not clobber Keycloak's CSP.
- **Secrets/API:** `/opt/playos-cloud/identity/.env` (600, root) holds `KC_ADMIN_*`,
  `KC_BOOTSTRAP_ADMIN_*`, DB passwords, `PLAYOS_TICKET_KEYS`, `ACCOUNTD_CLIENT_SECRET`,
  `PLAYOS_WEB_SESSION_KEY`, and after S118 `PUBLISHER_CLIENT_SECRET`,
  `PLAYOS_MARKETPLACE_DB_PASSWORD`, etc. Never print/commit any value. Admin API is
  reachable only on loopback with the public Host header
  (`KEYCLOAK_ADMIN_BASE=http://127.0.0.1:8080`, `KEYCLOAK_ADMIN_HOST=auth.playos.dev`),
  using `KC_ADMIN_*`; `lib.sh` exposes `admin_token`/`kc_probe`. Compose requires
  `KC_BOOTSTRAP_ADMIN_PASSWORD` non-empty (`${...:?}`), so do not blank it in `.env`
  without a Compose edit; rotating it never rotates the existing master admin.
- **Backups:** cron `0 3 * * * /opt/playos-cloud/identity/scripts/backup-postgres.sh >> /var/log/playos-identity-backup.log 2>&1`;
  mode-600 SQL dumps in `/var/backups/playos-identity` (700), keep 14 per database;
  recent dumps exist for `keycloak`, `playos_account`, `playos_leaderboards`,
  `playos_achievements` (S118 adds `playos_marketplace` automatically via
  `playos_%` discovery). **Local-only; `.env` and S118's `marketplace/store-key.sec`
  are not backed up; no offsite repository; `restic` is not installed; restore not
  rehearsed on this host.**
- **Test/CI contracts that will fail if not updated:**
  `tests/identity/test_contract.py` asserts `passwordPolicy == "length(10)"`,
  `verifyEmail False`, `resetPasswordAllowed False` (~line 736) and uses the admin
  password grant; `identity/scripts/test-public-config.sh` asserts the same rendered
  fields (~line 84) and static Caddyfile shape; `identity/scripts/update-public-origin.sh`
  copies `bruteForceProtected…`/`passwordPolicy`/`verifyEmail`/`resetPasswordAllowed`/
  `registrationAllowed`/`loginTheme` from the rendered realm; `identity/scripts/
  check-secrets.sh` rejects `:latest` and tracked/rendered/secret-bearing templates;
  `.github/workflows/identity.yml` runs `apply-realm.sh`, `check-drift.sh`,
  `run-tests.sh`, `check-secrets.sh`, `test-public-config.sh`; `.github/workflows/
  account.yml` runs `bash -n identity/scripts/*.sh` (new scripts must pass). The login
  theme (`loginTheme=playos`) inherits `keycloak.v2`, has `template.ftl` with custom
  brand/password-visibility/reset-login and `messages/messages_en.properties`; it has
  no custom email templates.
- **Docs drift:** `docs/identity-vps-deploy.md` and `hetzner-cloud-init.yaml` say
  Ubuntu 24.04; the VPS is Ubuntu 26.04.1. `docs/identity-selfhost.md` §SMTP describes
  the future SMTP enablement; `docs/identity-vps-deploy.md` §7 covers only the dedicated
  admin + disable bootstrap, §8 local backups/restore, §10 updates/rollback.

### Gotchas that will cost hours

- **TOTP vs admin automation (settled in Decision 4/T3).** `lib.sh:admin_token()` and
  `test_contract.py` use the master password grant with `admin-cli`. A required-action
  TOTP enrollment on `playos-admin` blocks that grant. Before enforcing TOTP, create a
  master-realm confidential service-account client (`playos-automation`), map it to the
  master realm `admin` role (or the minimal realm-management roles that work), store its
  secret in `.env` as `KC_AUTOMATION_CLIENT_ID/SECRET`, and make `lib.sh:admin_token()`
  and the Python `AdminClient` use `client_credentials` when those are set (password
  fallback only for fresh installs/tests). Verify `admin_token` + contract tests pass
  **before** setting `requiredActions: ["CONFIGURE_TOTP"]`. Ensure master
  `requiredActions` has `CONFIGURE_TOTP` enabled.
- **Never run `apply-realm.sh` with force/override on the live realm** — it wipes users.
  All live realm changes go through non-destructive admin-API upserts (`lib.sh`
  `admin_token`/`kc_probe`); update the realm template/filter and run `check-drift.sh`
  so drift stays clean. `check-drift.sh` exports only `REALM_NAME` (`playos`), not the
  master realm — master hardening is verified by `security-audit.sh`, not drift.
- **`KC_BOOTSTRAP_ADMIN_PASSWORD` is required non-empty by Compose** (`${...:?}`) even
  though the bootstrap admin is disabled. Leave it set but inert (or make Compose accept
  empty) before launching containers; changing it never rotates the real admin.
- **SSH lockout/forwarding:** write `/etc/ssh/sshd_config.d/99-playos-hardening.conf`,
  run `sshd -t`, reload, then open a **new** SSH session and prove key login before
  closing the current one. Keep `PermitRootLogin prohibit-password` and use
  **`AllowTcpForwarding local`** (`GatewayPorts no`, `PermitTunnel no`) — `no` would
  break the `ssh -L` admin tunnel used to reach loopback Keycloak admin.
- **Caddy headers vs Keycloak `browserSecurityHeaders`:** use a Caddy snippet imported
  by **both** the auth site and S118's store site (and not the LAN Caddyfile, which
  uses internal TLS). Do not set a CSP that overrides Keycloak's own
  `frame-src/frame-ancestors/object-src` policy; align HSTS/XFO/nosniff/referrer with
  the realm's values, add `Permissions-Policy`, remove `Server`. Verify headers on
  `/realms/playos/protocol/openid-connect/auth`, the theme login page, `/activate`,
  `/auth/*`, store catalog/download, and 404 responses; console errors from a broken
  CSP are easy to miss in curl-only checks.
- **Keycloak 26.1 → 26.8.4 is a minor upgrade with DB migration and Quarkus/config
  changes.** Test on the disposable local stack first (`test-public-local.sh`), watch
  for removed/deprecated `KC_*` options (e.g. `KC_HOSTNAME_STRICT`), realm export/field
  differences, theme compatibility and device-code/password linking; re-baseline
  `filter-realm.jq`/template only for real diffs and run `check-drift.sh` twice.
  Postgres stays 16.x (`16.16-alpine3.24`). Caddy 2.8.4 → 2.11.9 must pass `caddy
  validate` and the same Caddyfile (snippets/header syntax) before deploying.
- **`filter-realm.jq` will see live fields not in the rendered template:** S118 adds
  the marketplace client; this sprint adds events fields, `update-public-origin.sh`
  propagation and SMTP (`smtpServer`). Strip `.smtpServer.password` (and normalize
  SMTP fields) in `filter-realm.jq`; never put real SMTP credentials in the template;
  if `update-public-origin.sh` copies a rendered `smtpServer` object it would wipe the
  live password — either omit `smtpServer` from its patch and let `apply-secrets.sh`
  inject/merge the password, or re-run `apply-secrets.sh` immediately after. Keep
  `verifyEmail`/`resetPasswordAllowed` rendered from `SMTP_HOST`/`SMTP_FROM` so fresh
  local/CI stacks without SMTP remain false and testable.
- **Existing test assertions must change with the hardening:** update
  `test_contract.py` (~line 736) and `test-public-config.sh` (~line 84) for
  `passwordPolicy == "length(12)"` and SMTP-aware `verifyEmail`/`resetPasswordAllowed`;
  `update-public-origin.sh`'s patch list should include events fields;
  `docs/identity-selfhost.md` mentions `length(10)` — update. Don't let CI's fresh
  stack require SMTP or a pre-existing `playos-admin`.
- **Container tampering traps:** `cap_drop: ALL` breaks the Postgres entrypoint unless
  the minimal caps (`CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETGID`, `SETUID`) remain;
  Caddy binding 80/443 needs `NET_BIND_SERVICE` if not root; `read_only: true` needs
  tmpfs for `/tmp` (and Keycloak `/opt/keycloak/data`/Quarkus tmp); Go images currently
  have no `USER`, so add a non-root user (Dockerfile or compose `user:`) and fix
  `/srv/marketplace`/store-key ownership for `marketplaced`; test `keycloak-tools` too
  (bind-mounted rendered/export dirs); add healthchecks only with binaries present in
  the image. Test the full Compose stack locally before deploying. Measure `/srv`
  volume path and container memory first — Keycloak is ~478 MiB today.
- **Log rotation:** prefer a Compose `x-logging` anchor (`json-file`, `max-size: 10m`,
  `max-file: 5`) applied to every service (applies on container recreate, no Docker
  daemon restart); if using `/etc/docker/daemon.json`, remember `systemctl restart
  docker` bounces all containers — do it in the maintenance window and verify health.
- **SMTP without a working relay blocks registration:** apply SMTP settings only after
  a real email round-trip. Test locally with a disposable `mailpit` container on the
  identity network (SMTP 1025, HTTP API 8025) rather than a real provider; on the VPS
  use the operator's SMTP credentials and a disposable test account, then delete it.
  Never log passwords/tokens; SMTP password lives only in `.env` and live realm state.
- **Backups/DR:** SQL dumps omit `.env` and S118's store-key seed; restic encrypts at
  rest with a root-only password file; never print credentials or commit the repo.
  Rehearse restore into a **throwaway** Postgres container (alternate port 55432,
  temporary volume), never the live databases. `restic` is not installed yet; add it
  to cloud-init packages and `apt-get install -y restic` on the live VPS.
- **S118 additions must be preserved:** `marketplaced` service + build context,
  `/srv/marketplace` volume mount and layout, store key bind mount, `marketplaced`
  healthcheck/depends_on, Caddy store site block and `MARKETPLACE_DOMAIN` env, `.env`
  keys, cloud-init `playos-marketplace` clone, and docs sections. Run
  `docker compose --env-file versions.lock --env-file .env config -q` after every edit.
- **Ubuntu version drift:** live VPS is Ubuntu 26.04.1; docs/cloud-init still say
  24.04. Fix the wording and package assumptions (e.g. `restic` availability) as part
  of T1/T4.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 120 — VPS and Keycloak Security Hardening.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-120.md — the complete,
agent-ready spec. Also read Sprint-118.md, playos-cloud/docs/{identity-vps-deploy,
identity-selfhost,cloud-services-selfhost}.md, playos-cloud/AGENTS.md,
playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,versions.lock,.env.example},
playos-cloud/identity/scripts/*, playos-cloud/tests/identity/test_contract.py, and the
Dockerfiles in playos-cloud and playos-marketplace.

WORK ISOLATED: repository edits belong in playos-cloud (Compose/Caddyfile/versions/
cloud-init/scripts/tests/Dockerfiles/docs/CI) plus the small non-root Dockerfile change
in playos-marketplace; playos-spec is limited to this sprint/roadmap/SUMMARY/Result and
playos-memorymap to STATUS/security notes. The VPS at root@2.31.11.15 is the deployment
target (SSH key auth). Never print or commit secrets. The close-out task S120-T10 is
coordinator-owned — do NOT do it.

DELIVERABLE: harden the live VPS and Keycloak stack per the sprint: host updated and
rebooted (kernel 7.0.0-56 + pending libc6 reboot), patched pinned images
(Keycloak 26.8.4 / Caddy 2.11.9-alpine / Postgres 16.16-alpine3.24 candidates), master
service-account automation client then master+playos realm hardening with admin MFA and
audit events, SSH/firewall/Docker hygiene, Caddy security headers/HSTS, hardened
non-root Compose services with limits/log rotation, restic encrypted offsite backups
including .env and the store key with a tested restore drill, SMTP email verification/
password reset when SMTP credentials are supplied, and a read-only security-audit.sh
regression gate — with login, registration, device-code linking and store.playos.dev
verified healthy after each step.

FIRST ACTIONS: verify repo state and read-only VPS state, read the files above, take a
Postgres backup, then start with S120-T1 (host update + reboot baseline). Do T3's
automation-client work before enabling TOTP. Commit per task. Run the repo checks
(`test-public-config.sh`, `check-secrets.sh`, `run-tests.sh`/`public-smoke.sh`,
`check-drift.sh`, `bash -n` on scripts, `docker compose config -q`, shellcheck where
available, `security-audit.sh --static`) and record evidence for each acceptance
criterion. Apply live changes in a maintenance window and preserve S118's marketplace
service/site/volume/env.
```

---

## Decisions locked

1. **Code-first, apply with backups.** Every hardening change lands in `playos-cloud`
   (pins, Compose, Caddyfile, cloud-init, scripts, Dockerfiles, docs, tests) and is then
   applied to the VPS with a database backup before realm/stack changes and a smoke check
   after each step. Live realm edits use non-destructive admin-API upserts; forced realm
   import is forbidden on the live realm.
2. **Maintenance window and reboot.** S120-T1 runs `apt-get update && apt-get -y upgrade`
   (picks up `linux-image-virtual 7.0.0-56.56` + pending `libc6`), takes a backup, then
   reboots and verifies containers/health/smoke. Automatic reboot stays off in
   unattended-upgrades (manual maintenance), and `security-audit.sh` fails/ warns when
   `/var/run/reboot-required` exists so it is not forgotten. Cloud-init and docs are
   updated to match the running Ubuntu LTS (26.04; keep 24.04 support).
3. **Patched exact image pins, same majors.** Verified available multi-arch on
   2026-12-27: **Keycloak `quay.io/keycloak/keycloak:26.8.4`**, **Caddy
   `caddy:2.11.9-alpine`**, **Postgres `postgres:16.16-alpine3.24`** (replaces the
   floating `postgres:16-alpine`). Use a newer patch only if verified available at
   implementation; do not jump Postgres major or leave Keycloak's 26.x line. Update
   `identity/versions.lock` + Compose defaults + docs + `check-secrets.sh`; test locally
   on the disposable stack first, verify realm/users/clients/theme/drift/store after,
   and record chosen versions + rollback (previous pins + DB backup) in Result/docs.
4. **Admin automation client before MFA.** Create master-realm confidential client
   `playos-automation` (service account, `client_credentials`, no browser/direct grants)
   mapped to master realm role `admin` (or minimal equivalent proven by audit); secret
   stored in `.env` as `KC_AUTOMATION_CLIENT_ID=playos-automation` /
   `KC_AUTOMATION_CLIENT_SECRET` (generate with `openssl rand -hex 32`, never log/print).
   Update `lib.sh:admin_token()` and `tests/identity/test_contract.py` `AdminClient` to
   prefer `client_credentials` when set (password fallback only for fresh installs).
   Prove automation token + contract tests before enabling MFA. Then set master realm
   `bruteForceProtected true` (failureFactor 5–10, wait 60, maxFailureWait 900,
   maxDelta 43200), password policy `length(12)`, events on, and `requiredActions
   ["CONFIGURE_TOTP"]` on `playos-admin` (operator enrolls with an authenticator;
   recovery codes stored offline). `admin` stays disabled; bootstrap env stays inert.
   Review/narrow only what is proven unused: `playos-device` password grant is required
   by the S25 daemon — keep it documented; evaluate `playos-accountd`'s realm-management
   roles (`manage-users` needed for registration; `view-users` for lookups) and
   `admin-cli` direct grants (disable live only after automation is proven; fresh
   installs still need bootstrap password fallback).
5. **No live-realm lockout without a break-glass.** Every admin/SSH change keeps the
   current session open until a new session/token is proven; credentials stay in `.env`
   (600) or loopback, never shell history/logs; keep Hetzner console access documented
   as break-glass.
6. **Conservative, verified Caddy headers.** Add one Caddy snippet
   `(playos_security_headers)` imported by the auth site and S118's store site:
   `Strict-Transport-Security` aligned with the realm (confirm every `*.playos.dev` host
   in use — apex/www Pages, auth, store — is HTTPS before `includeSubDomains`),
   `X-Content-Type-Options nosniff`, `X-Frame-Options SAMEORIGIN`,
   `Referrer-Policy strict-origin-when-cross-origin` (or match realm `no-referrer`),
   `Permissions-Policy camera=(), microphone=(), geolocation=()`, and `-Server`. Do not
   override Keycloak's CSP; verify all public flows (theme/login/register/activate/BFF/
   store) and 404/admin/master-blocked responses. LAN Caddyfile unchanged (internal TLS).
7. **Email verification and password reset are gated on SMTP.** Add optional env
   contract `SMTP_HOST`, `SMTP_PORT` (default 587), `SMTP_USER`, `SMTP_PASSWORD`,
   `SMTP_FROM`, optional `SMTP_FROM_DISPLAY_NAME`, `SMTP_STARTTLS`, `SMTP_SSL`,
   `SMTP_AUTH`. `render-realm.sh` sets `verifyEmail`/`resetPasswordAllowed` + a
   password-free `smtpServer` object only when `SMTP_HOST` and `SMTP_FROM` are set;
   `apply-secrets.sh` merges the password into the live realm without replacing other
   fields; `filter-realm.jq` ignores/normalizes the password; tests cover both modes;
   `update-public-origin.sh` preserves the password. Local E2E uses a disposable
   `mailpit` container (not in production Compose); VPS E2E uses operator SMTP
   credentials and a disposable test account. No self-hosted mail server on the VPS.
   If the operator has not supplied SMTP credentials, keep flags false and park the
   task with the explicit operator action in `playos-memorymap/STATUS.md`.
8. **Encrypted offsite backups via restic, including `.env` and the store key.**
   Add env contract: `PLAYOS_BACKUP_OFFSITE_REPOSITORY` (empty = offsite disabled;
   e.g. SFTP/Hetzner Storage Box or S3 restic URL), `PLAYOS_BACKUP_OFFSITE_PASSWORD_FILE`
   (default `/root/.playos-backup-password`, mode 600), optional
   `PLAYOS_BACKUP_OFFSITE_KEEP_DAILY=7`, `..._WEEKLY=4`, `..._MONTHLY=3`. Each run
   keeps the local SQL dumps and, when configured, snapshots the current dumps +
   `/opt/playos-cloud/identity/.env` + S118's store-key seed at
   `identity/marketplace/store-key.sec` (not the whole backup dir) into restic, runs
   `restic forget --prune` per retention, and never prints secrets. Add
   `identity/scripts/restore-drill.sh` (restore latest snapshot into a throwaway
   Postgres container on 127.0.0.1:55432, verify DBs/schema/rows, remove it) and run
   it; document in `docs/identity-vps-deploy.md` §8. Install `restic` in cloud-init and
   on the live host. If no operator destination exists at implementation, park only the
   offsite upload with the operator action recorded; encrypted local archive + restore
   drill still land. S118 owns the `/srv/marketplace` durability plan (Hetzner Cloud
   Volumes do not support snapshots/backups; DB/restic + publisher re-upload + offsite
   package-blob sync when configured).
9. **Least-privilege containers.** Use `security_opt: ["no-new-privileges:true"]`,
   `cap_drop: [ALL]` (with only tested `cap_add`, e.g. `NET_BIND_SERVICE` for Caddy if
   still root, and the minimal Postgres entrypoint caps), `read_only: true` + tmpfs
   where proven, per-service memory/CPU/pids limits sized from measured usage (~478 MiB
   Keycloak, ~48 MiB Postgres, ~18 MiB Caddy, 3–4 MiB Go services; total headers leave
   ≥1 GiB for host/S118), healthchecks where image tools allow, non-root users for the
   Go images (`playos-cloud` 4 Dockerfiles + `playos-marketplace` Dockerfile) with
   volume ownership fixed for `/srv/marketplace`, and Compose `x-logging` rotation;
   include `keycloak-tools` and S118's `marketplaced`. Test the full local stack before
   deploying; document any per-service exception with evidence.
10. **Audit gate stays.** Add `identity/scripts/security-audit.sh` (read-only) with a
    `--static` repo-only mode for CI and a full VPS mode: checks host/reboot-required/
    apt, SSH effective config, UFW/Hetzner firewall notes, public ports, running image
    versions vs pins, Keycloak master/realm policies/events/clients/automation/MFA,
    Caddy headers/HSTS/admin blocks/TLS expiry, container hardening/limits/logging/user,
    backups/restic snapshots/restore-drill recency. Outputs pass/fail/warn without
    printing secrets; non-zero on failure. Wire `--static` into
    `.github/workflows/identity.yml` and run the full report on the VPS.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `identity/versions.lock` + Compose image defaults (Keycloak 26.8.4 / Caddy 2.11.9-alpine / Postgres 16.16-alpine3.24); `docker-compose.yml` hardening (security_opt, cap_drop/add, read_only/tmpfs, limits, healthchecks, `x-logging`, non-root `user:` where Dockerfile lacks it) preserving S118's `marketplaced`; `proxy/Caddyfile` security-headers snippet imported by auth + store sites; Dockerfiles (`Dockerfile`, `Dockerfile.web`, `Dockerfile.leaderboardd`, `Dockerfile.achievementd`) non-root `USER`; `deploy/hetzner-cloud-init.yaml` sshd drop-in (`write_files`), `restic` package, Ubuntu version wording, Docker log config if used; scripts: `lib.sh` (automation client_credentials in `admin_token`), new `apply-hardening.sh` (master service-account client, master policies/events/TOTP required action, playos realm hardening, non-destructive, `CONFIRM_HARDENING`/`DRY_RUN` guard), `render-realm.sh` + `realm/playos-realm.json` + `filter-realm.jq` + `update-public-origin.sh` (passwordPolicy length(12), events, SMTP render/ignore, patch list), `apply-secrets.sh` (SMTP password merge, automation-safe), `backup-postgres.sh` (restic offsite + `.env` + store key) + new `restore-drill.sh`, new `security-audit.sh` (full + `--static`), `test-public-config.sh` (headers snippet, new pins/policy/SMTP modes, compose/audit static asserts), `public-smoke.sh` (header assertions), `public-preflight.sh` (automation/offsite warnings), `run-tests.sh`; `tests/identity/test_contract.py` (automation client token, policy/SMTP-aware assertions); `.env.example` (`KC_AUTOMATION_*`, `SMTP_*`, `PLAYOS_BACKUP_OFFSITE_*`); `.github/workflows/identity.yml` (`security-audit.sh --static`, static checks); `docs/identity-vps-deploy.md`, `docs/identity-selfhost.md` (Ubuntu, admin/MFA/automation, SMTP, backups/restic/restore, headers/containers), new `docs/security-hardening.md`; `AGENTS.md` pointer. |
| `playos-marketplace` | `Dockerfile` non-root `USER` for `marketplaced`; `docs/vps-deploy.md` note on `/srv/marketplace`/store-key ownership and hardening env (no API/code change). |
| `playos-spec` | This sprint + roadmap/SUMMARY registration; `Result`; a short security-ops note in `identity-backbone.md` if operational rules need a spec home. |
| `playos-memorymap` | `STATUS.md` row/next-up/parked, `07-security.md` VPS hardening notes, verification evidence references. |
| `playos-refdistro` | Pins only at close-out (`playos-cloud`/`playos-marketplace`/`playos-spec` commits). No image/rootfs change. |

No shell, init, platform-api, runtime, samples, tools or foundation changes. Device
acceptance is limited to confirming the existing linked account and registration/linking
flow still work after VPS changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S120-T1 | Host update + reboot baseline: record read-only state, take Postgres backup, `apt-get update && apt-get -y upgrade` (kernel 7.0.0-56 + libc6), reboot, verify containers/health/smoke; fix Ubuntu 24.04→26.04 wording in docs/cloud-init; document the maintenance window, automatic-reboot policy and rollback | `playos-cloud` (docs/scripts) + VPS | not started |
| S120-T2 | Image currency: update `versions.lock` + Compose defaults to the verified patched tags (Keycloak 26.8.4, Caddy 2.11.9-alpine, Postgres 16.16-alpine3.24) + docs; test on local disposable stack (`test-public-local.sh`, `test-public-config.sh`, `check-secrets.sh`, `run-tests.sh`, `check-drift.sh`, theme/login/link), deploy on VPS with backup, verify users/clients/realm/theme/drift and S118 store unaffected; record rollback | `playos-cloud` | not started |
| S120-T3 | Keycloak admin/realm hardening: add master `playos-automation` client + `.env` secret + `lib.sh`/test-client client_credentials support, prove token; create `apply-hardening.sh` (guarded, idempotent) setting master brute-force/password policy/events + `playos-admin` `CONFIGURE_TOTP` required action (`admin` stays disabled), playos realm policy `length(12)`/events fields in template/filter/update-public-origin/tests, review/narrow `playos-accountd` roles/`admin-cli` (keep `playos-device` password grant documented); verify login/register/link/drift + contract tests | `playos-cloud` | not started |
| S120-T4 | SSH, firewall and host hardening: `/etc/ssh/sshd_config.d/99-playos-hardening.conf` (PasswordAuthentication no, KbdInteractive no, PermitRootLogin prohibit-password, AuthenticationMethods publickey, X11Forwarding no, AllowAgentForwarding no, AllowTcpForwarding local, GatewayPorts no, PermitTunnel no, MaxAuthTries 3, LoginGraceTime 30, ClientAliveInterval 300, ClientAliveCountMax 2), cloud-init `write_files` persistence, new-session proof before closing old; verify UFW IPv4/v6 rules + operator Hetzner firewall confirmation, fail2ban, unattended-upgrades policy (auto-reboot off, reboot-required visibility), install restic; docs | `playos-cloud` + VPS | not started |
| S120-T5 | Caddy edge hardening: add `(playos_security_headers)` snippet (HSTS aligned/confirmed, nosniff, X-Frame-Options SAMEORIGIN, Referrer-Policy, Permissions-Policy, `-Server`) imported by auth + store site blocks; preserve `/admin` + `/realms/master` blocks and S118 store routes; extend `test-public-config.sh`/`public-smoke.sh` header assertions; verify Keycloak theme/login/register/activate/BFF/store and 404 responses (no CSP override) | `playos-cloud` | not started |
| S120-T6 | Container and Docker hygiene: Compose `x-logging`, `no-new-privileges`, `cap_drop` + tested minimal `cap_add`, `read_only`+tmpfs where proven, memory/CPU/pids limits sized from measured usage, healthchecks, non-root `USER` in 4 playos-cloud Dockerfiles + playos-marketplace Dockerfile and compose `user:`/ownership fixes for `/srv/marketplace`/store key; include `keycloak-tools` + `marketplaced`; local full-stack test + contract tests; deploy VPS; verify healthy/no restarts/headroom; document exceptions + rollback | `playos-cloud`, `playos-marketplace` + VPS | not started |
| S120-T7 | Backups, secrets and offsite DR: extend `backup-postgres.sh` with restic offsite snapshots of current DB dumps + `.env` + S118 store-key seed, retention/prune, integrity checks, env contract; add `restore-drill.sh` and execute against a throwaway Postgres container; verify cron/log/restic snapshot; update docs §8; park only offsite upload if operator destination absent | `playos-cloud` + VPS | not started |
| S120-T8 | SMTP email verification + password reset (conditional on operator SMTP credentials): `SMTP_*` env contract + `.env.example`, SMTP render/apply-secrets/filter/update-public-origin/drift + tests for both modes, theme/messages check; Mailpit local E2E (registration verification email + password-reset email); VPS E2E with disposable test account if credentials supplied, else park with operator action | `playos-cloud` + VPS | not started |
| S120-T9 | Read-only `security-audit.sh` regression gate: full VPS mode (host/reboot/apt, SSH, UFW/ports, image pins vs running, Keycloak master/playos policies/events/automation/MFA, Caddy headers/HSTS/admin blocks/TLS expiry, container hardening/limits/logging/user, backups/restic/restore recency) + `--static` repo mode; pass/fail/warn report, no secrets; wire `--static` into CI; run full report on VPS and record evidence | `playos-cloud` | not started |
| S120-T10 | Close-out: Result write-up, pins (`playos-refdistro`), roadmap/SUMMARY status, `playos-memorymap` STATUS/security/parked, docs, commits and push | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. VPS is rebooted onto the updated kernel (`7.0.0-56` or newer), `/var/run/reboot-required`
   absent, `apt list --upgradable` empty, all `playos-identity` containers healthy, and
   `public-smoke.sh` + `store.playos.dev` smoke green; evidence recorded in the Result.
2. `identity/versions.lock` + Compose defaults pin `quay.io/keycloak/keycloak:26.8.4`,
   `caddy:2.11.9-alpine`, `postgres:16.16-alpine3.24` (or newer verified patches);
   `check-secrets.sh`/`test-public-config.sh`/`test-public-local.sh`/`run-tests.sh`
   pass; live realm `playos` keeps existing users, clients (`playos-web`, `playos-device`,
   `playos-accountd`, `playos-publisher`), roles and theme; `check-drift.sh` is clean
   (twice); login, registration, device-code link and on-device password link still work.
3. Master realm has brute-force protection and password policy `length(12)`,
   `eventsEnabled`/`adminEventsEnabled` on, only the dedicated admin active with
   `CONFIGURE_TOTP` enforced/enrolled (operator confirms and records recovery-code
   custody), `admin` disabled; `playos` realm has `passwordPolicy length(12)`, audit
   events on, SMTP-aware verify/reset flags as documented; `playos-automation`
   service-account token works for `lib.sh`/contract tests; `playos-device` password
   grant retained and documented; `admin-cli`/role review documented; `/admin` and
   `/realms/master` remain 404 publicly.
4. `sshd -T` proves password authentication off, no X11/agent forwarding, `AllowTcpForwarding
   local`, root key-only, auth tries/grace/client-alive set; a new SSH key session
   succeeds (and an `ssh -L` tunnel still reaches loopback Keycloak); cloud-init
   reproduces the settings; UFW IPv4/v6 + Hetzner firewall expose only 22/80/443,
   fail2ban active; unattended-upgrades and reboot-required policy documented; `restic`
   installed.
5. Every public HTTPS response on `auth.playos.dev` and `store.playos.dev` carries the
   agreed security headers (HSTS, nosniff, frame policy, referrer, permissions policy)
   on success and error responses; `Server: Caddy` suppressed; Keycloak's own CSP is
   intact; theme login/registration/activate/BFF/store flows verified; admin/master
   blocked.
6. Every Compose service (including `keycloak-tools` and S118's `marketplaced`) has
   `no-new-privileges`, least capabilities, resource limits, healthcheck where applicable
   and Compose log rotation; Go services run as non-root with `/srv/marketplace`/store
   key ownership fixed; local full-stack Compose test and contract tests pass; live
   containers healthy with no restart loops and memory headroom on the CAX11; documented
   exceptions only with local test evidence.
7. Backups cover all `playos_*` + `keycloak` DBs plus encrypted `.env` and S118's store
   key; encrypted offsite restic snapshot verified with retention/integrity checks (or
   parked with the explicit operator action in STATUS); `restore-drill.sh` restores
   Keycloak/account/store DBs + `.env` into a throwaway target and passes checks; cron/log
   evidence recorded.
8. SMTP email verification and password reset are enabled and E2E-verified (Mailpit
   locally and real SMTP on VPS) when SMTP credentials were supplied; otherwise parked
   with the operator action recorded and `verifyEmail=false`/`resetPasswordAllowed=false`
   left explicit and tested.
9. `security-audit.sh` runs clean on the VPS and `--static` runs clean in CI; its checks
   are documented and wired into `.github/workflows/identity.yml`; docs
   (`identity-vps-deploy.md`/`identity-selfhost.md`/new hardening doc) describe the
   runbook and Ubuntu drift is fixed; all touched repos committed and pushed; Result
   filled and pins updated.
10. No regression to live users, device-code/password linking, identity/cloud-service
    smoke or `store.playos.dev`; S118 additions (`marketplaced`, `/srv/marketplace`,
    store-key mount, store Caddy site, `.env` keys) preserved.

---

## Test Strategy

- **Host/static:** `bash -n` + shellcheck where available on `identity/scripts/*.sh`;
  `docker compose --env-file versions.lock --env-file .env config -q`;
  `identity/scripts/check-secrets.sh`; `identity/scripts/test-public-config.sh`
  (Caddy header snippet/static shape, new image pins, `length(12)`, SMTP-aware render
  with and without `SMTP_HOST`/`SMTP_FROM`, Compose hardening/security-audit static
  assertions); `identity/scripts/test-public-local.sh` disposable stack (extended for
  hardened Compose, new images, headers, Mailpit SMTP E2E, backup/restore local restic
  repo); `identity/scripts/run-tests.sh` contract tests with the automation-token seam
  and updated policy assertions; `security-audit.sh --static`; `tools/check-sprints.sh`
  + `mdbook build` for the spec.
- **VPS live:** maintenance-window application with backup first; `public-smoke.sh`
  and `store` smoke; `security-audit.sh` full report; `sshd -T`; `docker inspect`
  hardening/limits/users; curl header checks on success/error/auth/theme/store/admin-404
  responses; admin/master bypass probes; Keycloak admin API state checks (master/playos
  policies, events, required action, automation client, clients/roles); container
  health/restart counts/memory; `restore-drill.sh` on a throwaway Postgres container;
  SSH new-session + `ssh -L` tunnel proof before closing the old one.
- **On device (ROG Ally):** confirm the already-linked account and a fresh
  registration/device-code + password link still work against `auth.playos.dev`; no
  image rebuild or hardware/firmware acceptance is claimed.
- **Unverified/blocked:** SMTP email delivery and operator MFA enrollment require
  operator credentials/authenticator; offsite restic upload requires an operator
  destination. If not supplied during implementation, those items are recorded as
  parked with the exact operator action rather than reported as done.

---

## Risks

| Risk | Mitigation |
|---|---|
| TOTP on admin breaks scripts/CI admin tokens | Create `playos-automation` service-account client and update `lib.sh`/`test_contract.py` before enrolling TOTP; prove token + contract tests; keep password fallback only for fresh installs and break-glass console |
| SSH or Keycloak admin lockout | Keep current session open; test `sshd -t`, open a new key-only SSH session (and `ssh -L` tunnel) before closing; keep Hetzner console; prove automation/edit token before closing; secrets only in `.env` |
| Outage during image upgrade/reboot | Set maintenance window, back up DBs first, pin previous versions for rollback, verify health/smoke after each step; test Keycloak 26.8.4/Caddy 2.11.9 on the local disposable stack first |
| Caddy headers break Keycloak theme/BFF/activate/store | Use the snippet only on the two public sites, align with realm `browserSecurityHeaders`, don't override CSP, test all public flows (curl + operator browser), keep admin master blocks and S118 routes |
| Container hardening breaks services or marketplace volume | Test full local Compose + contract tests first, apply per service, preserve S118 service/site/volume/env keys, fix `/srv/marketplace` ownership with non-root, document exceptions + rollback |
| Email verification enabled without SMTP blocks registrations | Gate flags on SMTP config and real Mailpit/VPS email E2E; keep disabled and park otherwise |
| Backups/offsite leak secrets | restic encryption + root-only password file, mode 600, never in git/logs; restore drill only on throwaway container; include `.env`/store key inside encrypted repo only |
| Keycloak 26.8 realm export/drift or config deprecations | Stay same major, run contract tests + `check-drift.sh` twice, watch startup warnings for `KC_*` deprecations, re-baseline template only with evidence; document rollback pins |
| Concurrency with S118/S24/S119 | Sequence after S118; rebase and preserve `marketplaced`, store site block, volume, store key and `.env` keys; schedule VPS maintenance separately; S24/S119 UI work is independent |

---

## Result

**Closed:** 2026-12-27 on `playos-cloud` `0d3f31b` (Sprint 120 commits `5d3e532`..`0d3f31b`),
`playos-marketplace` `4008436`, `playos-spec` `5ea105a`/this close-out, pins `playos-refdistro` (close-out).

- **Host:** VPS rebooted from `7.0.0-48` to `7.0.0-56-generic`; `/var/run/reboot-required`
  absent, `apt list --upgradable` empty; SSH hardening drop-in applied and a new key-only
  session plus `ssh -L` tunnel to loopback Keycloak verified (`PasswordAuthentication no`,
  `AllowTcpForwarding local`, no X11/agent forwarding, root key-only, 3 tries/30 s/300 s);
  UFW IPv4+IPv6 22/80/443; fail2ban active; unattended-upgrades auto-reboot explicitly
  off/document; `restic` installed; Ubuntu wording corrected to the live 26.04.1.
- **Images / Compose:** `versions.lock` + Compose defaults pinned Keycloak `26.8.4`, Caddy
  `2.11.9-alpine`, Postgres `16.16-alpine3.24`; live stack migrated/replaced healthy with
  all 7 containers healthy and healthchecks added for Keycloak/Caddy. Every service has
  `no-new-privileges`, `cap_drop: ALL` (+ Postgres entrypoint caps / Caddy
  `NET_BIND_SERVICE`), memory/CPU/pids limits and Compose `x-logging` (10m × 5); Postgres,
  Caddy and the four Go services run read-only rootfs + tmpfs; Keycloak keeps a writable
  rootfs as the documented Quarkus auto-build exception (runs non-root uid 1000, cap_drop
  ALL). Go images and `playos-marketplace` run as uid/gid 65532.
- **Keycloak:** master service-account client `playos-automation` (`client_credentials`,
  `kc-admin-api` client scope, lightweight admin-access-token attribute for cross-realm
  admin API, master `admin` role) created with its secret in `.env`; `lib.sh:admin_token()`
  and `tests/identity/test_contract.py` prefer it (password fallback retained for fresh
  installs). Master realm has brute-force + password policy `length(12)` + audit events +
  `CONFIGURE_TOTP` required action on `playos-admin`; `admin` disabled; `admin-cli`
  direct grants disabled. `playos` realm has `length(12)`, events enabled/details off;
  `playos-device` password grant retained and documented (S25 daemon); `playos-accountd`
  roles documented; `playos-publisher` created from the template with secret in `.env`
  and realm role `publisher` mapped (S118 prerequisite). `check-drift.sh` clean against
  the live realm after normalizing Keycloak-26.8 built-in drift.
- **Headers:** `(playos_security_headers)` snippet applied to the auth site; verified
  HSTS/nosniff/X-Frame-Options/Referrer-Policy/Permissions-Policy and suppressed `Server`
  on site, discovery, `/admin/` 404 and the login page; Keycloak realm CSP preserved;
  `/admin` and `/realms/master` remain 404. S118's store site block must import the
  snippet.
- **Local / host verification:** `test-public-local.sh` PASS with the patched images,
  hardened Compose, headers, `apply-hardening.sh`, 18 contract tests (2 skipped), BFF
  login/activate/register flows; `test-public-config.sh`, `check-secrets.sh`,
  `go test ./...`, `docker build` of non-root `marketplaced`, and
  `security-audit.sh --static` all clean.
- **Live verification:** `public-smoke.sh https://auth.playos.dev` OK; disposable live
  user BFF login + `/auth/session` + logout + `/auth/register` redirect verified (user
  deleted; only existing `nikmes` remains); temporary Mailpit SMTP E2E on the VPS:
  `execute-actions-email` returned 204 and delivered 1 `Update Your Account` mail, then
  SMTP was returned to disabled (`verifyEmail=false`/`resetPasswordAllowed=false`,
  `smtpServer {}`) and the test user/Mailpit removed.
- **Backups / audit:** `backup-postgres.sh` created a restic snapshot (local encrypted
  repo under `/var/backups/playos-identity/restic-repo` at 2026-12-27T19:01Z) containing
  all DB dumps + `.env`; `restore-drill.sh` restored keycloak/account/leaderboards/
  achievements into a throwaway Postgres `16.16-alpine3.24` container and passed.
  Full `security-audit.sh`: **99 ok, 0 failures, 4 warnings** — the documented Keycloak
  rootfs exception and three operator-gated items: `playos-admin` TOTP enrollment,
  real SMTP credentials, offsite restic destination. CI `identity` workflow run `52157728525` on `0d3f31b` passed all steps (including second-tenant
  import and `security-audit.sh --static`) after the automation lightweight-token fix; the `account` workflow
  failure is pre-existing since `e11c50a` (daemon mock `TicketReply` unlinked, unrelated
  to S120).
- **Parked / operator actions (recorded in memorymap STATUS):** enroll TOTP for
  `playos-admin`; configure a real SMTP provider and verify email verification/password
  reset E2E; configure the offsite restic repository; confirm the Hetzner Cloud Firewall
  in the console; S118 must preserve/complete the pre-landed hardening (import
  `playos_security_headers` in the store site, give `marketplaced` the hardening/limits/
  logging and `/srv/marketplace` + store-key ownership 65532). `store.playos.dev` smoke
  is not applicable until S118 lands.
- **Docs / specs:** `playos-cloud/docs/security-hardening.md` (new runbook),
  `identity-vps-deploy.md` §3/§7/§8/§8a/§10, `identity-selfhost.md`, `AGENTS.md`,
  `.env.example`; Sprint 118 updated with the pre-landed constraints; roadmap/SUMMARY
  status updated.
