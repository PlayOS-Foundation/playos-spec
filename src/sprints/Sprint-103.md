# Sprint 103 — Public PlayOSUniverse Identity Exposure and Web Registration

**Goal:** Move the PlayOSUniverse identity stack from its LAN-only rehearsal deployment to a
public HTTPS origin on a single Hetzner Cloud VPS (public IPv4 + DNS + ACME TLS; the home
router path was abandoned after double-NAT), so
the GitHub Pages site at `https://playos.dev/` can send visitors to the public registration
and sign-in flow and users can create accounts, sign in, and complete device activation over
the internet.

**Primary outcome:** the public HTTPS origin **`https://auth.playos.dev/`** serves the
Foundation site/BFF, Keycloak (`/realms/playos/*`), `accountd` (`/api/*`) and `/activate`;
`https://playos.dev/signup.html` lands directly on the public Keycloak registration flow;
`/admin/*` and direct Keycloak/PostgreSQL ports are not publicly reachable; a user outside the
LAN can register, sign in, and complete `/activate`. Existing realm users are preserved and
backup/rollback is documented.

**Status:** ✅ Done (2026-12-25) — T1–T8 complete; VPS `2.31.11.15` live at `auth.playos.dev` with ACME TLS, public registration/sign-in, device-code link on the Ally, admin rotation, backups, PlayOS Keycloak theme and themed `/activate` page. Optional SMTP/social-IdP follow-ups parked.

**Sequencing:** After S26/S27/S25/S101/S102 (all done); independent of the SDK and ROG Ally
hardware lanes, but needs the operator's Hetzner Cloud and DNS access. Touches `playos-cloud`
(identity Compose/Caddy/env/scripts/realm/docs), `playos-foundation` (GitHub Pages auth
links), `playos-spec` and `playos-memorymap` close-out. No kernel, shell, compositor or
account-daemon binary changes are expected.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-foundation playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
docker compose -f playos-cloud/identity/docker-compose.yml \
  --env-file playos-cloud/identity/versions.lock \
  --env-file playos-cloud/identity/.env ps 2>/dev/null || true
```

Then read, in this order: `playos-cloud/AGENTS.md`,
[`playos-cloud/docs/identity-selfhost.md`](https://github.com/PlayOS-Foundation/playos-cloud/blob/main/docs/identity-selfhost.md),
[`playos-cloud/docs/account-selfhost.md`](https://github.com/PlayOS-Foundation/playos-cloud/blob/main/docs/account-selfhost.md),
`playos-cloud/identity/docker-compose.yml`, `identity/.env.example`,
`identity/proxy/Caddyfile`, `identity/proxy/Caddyfile.lan`,
`identity/realm/playos-realm.json`, `identity/scripts/{render-realm,apply-realm,check-drift,run-tests}.sh`,
`playos-foundation/AGENTS.md`, `playos-foundation/site/assets/auth.js`,
`site/{index,signup,signin}.html`, and `playos-spec/src/identity-backbone.md` +
`playosuniverse.md` (Parts XVI/XV).

### State of the world (condensed — still authoritative)

- **GitHub Pages:** `https://playos.dev/` is live from `playos-foundation/site` via
  `.github/workflows/deploy.yml`. The apex `playos.dev` DNS points at GitHub Pages IPs
  (`185.199.108-111.153`). Pages is static: it cannot proxy `/realms/*` or `/auth/*`.
  Today `assets/auth.js` probes same-origin `/auth/session` and keeps the honest "not live"
  state on Pages; `signup.html` also has an inline `<script>` that redirects to
  `/auth/register` only when that probe succeeds; `index.html`, `signup.html`,
  `signin.html` and `404.html` hardcode `signup.html`/`signin.html` links, and the device
  note hardcodes `playosuniverse.com/activate`. All of these must be updated for
  `auth.playos.dev`.
- **Current LAN deployment:** the identity Compose project runs on this Linux Docker host
  (`playos-cloud/identity`): PostgreSQL + Keycloak 26.1 + `accountd` + `web` BFF + Caddy.
  The LAN rehearsal uses `proxy/Caddyfile.lan` (internal CA), `auth.playos.lan` /
  `playos.lan` on port `8443`, `KEYCLOAK_BIND=127.0.0.1`. The public target for this
  sprint is `auth.playos.dev` on a Hetzner VPS; `playos.dev` stays the GitHub Pages
  marketing site. The home-router path is abandoned: the inner router WAN is
  `192.168.10.40` (double NAT), so inbound 80/443 never reaches the host.
- **Public scaffolding is implemented:** `identity/proxy/Caddyfile` is the single-host
  public ACME site (`{$PROXY_DOMAIN}`) that routes `/realms/*`, `/resources/*` → Keycloak;
  `/api/*`, `/healthz` → accountd; `/auth/*`, `/activate*` and the static site → web, and
  returns 404 for `/admin`, `/admin/*`, `/realms/master`, `/realms/master/*`.
  `.env.example` defaults are `auth.playos.dev`; the VPS prep kit is
  `identity/deploy/hetzner-cloud-init.yaml`, `identity/scripts/backup-postgres.sh`, and
  `docs/identity-vps-deploy.md`. Keycloak runs `KC_HOSTNAME_STRICT=true` and
  `KC_PROXY_HEADERS=xforwarded`.
- **Realm facts (`realm/playos-realm.json`):** `registrationAllowed=true`,
  `verifyEmail=false`, `smtpServer={}`, `resetPasswordAllowed=false`,
  `bruteForceProtected=true` (`failureFactor=10`), `passwordPolicy=length(10)`,
  `sslRequired=external`. Public renders strip the dev localhost redirect.
  `playos-web` is a public PKCE S256 client with redirect
  `${PLAYOS_WEB_ORIGIN}/auth/callback` and web origins `${PLAYOS_WEB_ORIGIN}` +
  `http://localhost:3000`; `playos-device` is public with device grant + direct grant;
  `playos-accountd` is the confidential service-account client. Web BFF routes:
  `/auth/login`, `/auth/register`, `/auth/callback`, `/auth/logout`, `/auth/session`,
  `/activate`; sessions are in-memory and need `PLAYOS_WEB_SESSION_KEY` to survive restarts.
- **Account/device contract:** `account-selfhost.md` assumes the same HTTPS origin for
  Keycloak, accountd and web (`https://auth.playos.dev` for this sprint): `/realms/*` +
  `/api/*` + `/auth/*`. The device's `/data/config/universe-url` is the base for issuer
  (`<url>/realms/<realm>`) and API (`<url>/api/v1`), `universe-activate-url` is the
  friendly `/activate` URL, and `PLAYOS_TICKET_ISSUER` must equal `universe-url`.
  The Ally currently uses the LAN universe config (`https://auth.playos.lan:8443` plus a
  LAN CA), which must be replaced for public testing.
- **Contract tests today:** `tests/identity/test_contract.py` uses one `KEYCLOAK_BASE` for
  discovery/OIDC and `/admin/realms/*` admin calls, and `run-tests.sh` defaults to
  `http://localhost:${KEYCLOAK_PORT}`. Once `/admin/*` is removed from public Caddy, the
  suite needs a separate host-local admin base (or public Host-header loopback proxy) while
  keeping discovery/browser flows on `https://auth.playos.dev`; see T3.
- **Operator environment:** the public hostname is **confirmed: `auth.playos.dev`**
  (operator owns `playos.dev`; apex stays GitHub Pages). The GoDaddy A record currently
  points at the home public IP (`31.153.7.38`, behind double NAT) and must be updated to
  the VPS IPv4 when the Hetzner server is created. The operator has Hetzner Cloud access
  and will create a CX22 Ubuntu 24.04 server using the cloud-init; only Caddy's host
  80/443 are public there, Keycloak stays `127.0.0.1`.

### Gotchas that will cost hours

- **GitHub Pages cannot proxy anything.** Do not try to serve `/realms/*` or `/auth/*`
  under `playos.dev`; use a separate public identity origin (e.g. `auth.playos.dev`) and
  change the Pages links to that origin. Do not disturb the `playos.dev` apex GitHub Pages
  DNS records.
- **`/admin/*` stays blocked by `identity/proxy/Caddyfile`.** The public Caddyfile
  returns 404 for `/admin`, `/admin/*`, `/realms/master`, `/realms/master/*`; verify from
  outside the VPS that admin is unreachable. Keep Keycloak bound to `127.0.0.1`; only
  Caddy binds public ports. Do not re-expose admin to make contract tests pass — the
  suite uses `KEYCLOAK_ADMIN_BASE`/`KEYCLOAK_ADMIN_HOST` for host-local admin access.
  Browser admin is not public: use `kcadm.sh` inside the container or a loopback request
  with the public Host header (see Design).
- **`apply-realm.sh` is destructive on an existing realm** (`FORCE_REALM_IMPORT=1` removes
  users, sessions and signing keys). Back up PostgreSQL and use a user-preserving
  Admin-API/realm update for the existing deployment; `apply-realm.sh` is for fresh DBs/CI.
  Read the "Backup and upgrade" section of `identity-selfhost.md` first.
- **Docker-published ports bypass host `ufw`.** The Hetzner Cloud firewall is a separate
  layer too: allow only 22/80/443 inbound there, keep `KEYCLOAK_BIND=127.0.0.1`, and
  never publish Keycloak/PostgreSQL/accountd to `0.0.0.0`. Check `ss -lntp` and
  `docker compose ps` / `docker port` on the VPS.
- **Double-NAT is confirmed on the home connection.** The inner router WAN IP is
  `192.168.10.40` while the public IP is `31.153.7.38`; port forwarding cannot work.
  Use the Hetzner VPS (cloud-init in `identity/deploy/hetzner-cloud-init.yaml`); a tunnel
  to Caddy is only a fallback if no VPS is available.
- **ACME and hostname:** the public `Caddyfile` needs public DNS + reachable ports 80/443
  and a real `ACME_EMAIL`. `KC_HOSTNAME_STRICT=true` means every public URL must use the
  final public hostname; a stale `playos.lan` issuer or redirect causes login/callback
  failures. Caddy's `{$PROXY_DOMAIN}, {$PLAYOS_WEB_DOMAIN}` block may duplicate a single
  hostname when both are equal; the public `proxy/Caddyfile` must be changed to a single
  `{$PROXY_DOMAIN}` site address (keep `Caddyfile.lan` unchanged for the two-host LAN
  rehearsal), validated with `caddy validate`.
- **Device/origin alignment:** `PLAYOS_TICKET_ISSUER`, `PLAYOS_TENANTS`,
  `KC_HOSTNAME`, `PLAYOS_WEB_ORIGIN`, `PLAYOS_WEB_REDIRECT_URL`, and the device's
  `universe-url`/`universe-activate-url` must all name the public origin. A mismatch shows
  up as `invalid_redirect`, issuer rejection, or ticket `iss` failure.
- **Session key / secrets:** set a persistent `PLAYOS_WEB_SESSION_KEY` in `.env` (unset =
  ephemeral key, sessions reset on every web restart); never print or commit secrets,
  rendered realms or exports. Run `identity/scripts/check-secrets.sh`. Rotate the
  bootstrap admin / use dedicated `KC_ADMIN_*` before public exposure; the bootstrap env
  vars do not rotate an existing admin.
- **GitHub Pages is a separate origin:** the static `signup.html` inline script and
  `auth.js` must not rely on same-origin `/auth/session`; load a small config before
  `auth.js` and redirect Sign Up/Sign In/Activate to `https://auth.playos.dev/...`.
  Remove/update the hardcoded `playosuniverse.com/activate` note. After OIDC registration
  the browser lands on `https://auth.playos.dev/` (the BFF also serves the site); the
  Pages origin does not receive a cross-origin session cookie.
- **VPS IPv4 / DNS:** keep `playos.dev` Pages DNS untouched; only point the
  `auth.playos.dev` A record at the VPS IPv4 (update it if the VPS is rebuilt/resized,
  or attach a Hetzner floating IP). Omit AAAA unless IPv6 is intentional.
- **ACME rate limits while iterating:** use a real email, avoid repeated forced cert
  issuance, and use Caddy's staging ACME CA during bring-up if needed; switch back to
  production ACME and verify the cert issuer before closing.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 103 — Public PlayOSUniverse Identity Exposure and Web Registration.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-103.md, then
playos-cloud/docs/identity-selfhost.md, identity/docker-compose.yml, identity/.env.example,
identity/proxy/Caddyfile(.lan), identity/realm/playos-realm.json, identity/scripts/*,
playos-foundation/site/assets/auth.js and the public site HTML, and playos-cloud/AGENTS.md /
playos-foundation/AGENTS.md. The public deployment target is a single Hetzner Cloud VPS
(cloud-init + runbook in playos-cloud); the home router path was abandoned after double-NAT.
Public GitHub Pages is https://playos.dev/.

DELIVERABLE: the public HTTPS origin https://auth.playos.dev on a Hetzner VPS with public
DNS + ACME TLS, serving Keycloak (/realms/*), accountd (/api/*), the web BFF
(/auth/*, /activate) and the Foundation site; GitHub Pages https://playos.dev Sign
Up/Sign In/Activate links wired to that origin (including the inline signup script and
hardcoded activate note); public Caddy hardening (single-host Caddyfile, no /admin/*,
loopback Keycloak, no DB/private port exposure); realm hardening + user-preserving origin
update + public contract-test admin-base seam; public E2E registration/login/activation
evidence; and updated docs/tests. Do not commit secrets or break the LAN rollback path.
Close-out task S103-T7 is coordinator-owned.
```

---

## Decisions locked

1. **Public identity origin is `https://auth.playos.dev/`; GitHub Pages stays static.**
   `auth.playos.dev` is the single public hostname for Keycloak + accountd + web BFF + site
   (confirmed by the operator). `https://playos.dev/` continues to be the GitHub Pages
   marketing site and links visitors to `https://auth.playos.dev/`; it must not carry its
   own BFF/session. Any later hostname change is a coordinated DNS/env/realm/device change,
   not an implementation option in this sprint.
2. **Same-origin stack on one hostname.** Public Caddy serves `/realms/*`, `/resources/*` →
   Keycloak; `/api/*`, `/healthz` → accountd; `/auth/*`, `/activate*` and `/` → web BFF
   (which serves the static site); ACME TLS on ports 80/443. `KC_HOSTNAME`,
   `PLAYOS_WEB_ORIGIN`, `PLAYOS_WEB_REDIRECT_URL`, `PLAYOS_TICKET_ISSUER`,
   `PLAYOS_TENANTS`, and the device `universe-url` all use that origin.
3. **Single Hetzner Cloud VPS is the primary public entry point.** The original home-router
   path (DHCP reservation for `192.168.0.147`, WAN 80/443 port forwarding) was abandoned
   after the home connection turned out to be double-NATed (`192.168.10.40` inner WAN), so
   inbound ports never reached the host. A CAX11-class Arm64 Ubuntu 24.04 VPS (or x86 CPX22) runs the full identity
   Compose stack; only Caddy binds public 80/443 (ACME), Keycloak stays `127.0.0.1`, and the
   `auth.playos.dev` A record points to the VPS IPv4. Bootstrap/runbook live in
   `playos-cloud/identity/deploy/hetzner-cloud-init.yaml`,
   `playos-cloud/identity/scripts/backup-postgres.sh`, and
   `playos-cloud/docs/identity-vps-deploy.md`. Do not weaken security to work around
   double-NAT; a tunnel remains a documented fallback only if a VPS is unavailable.
4. **Admin and data ports are never public.** Remove `/admin/*` from the public Caddy
   routes (return 404/403 externally); admin operations use `kcadm.sh` inside the Keycloak
   container or a loopback request carrying the public Host header. Do not publish
   PostgreSQL, Keycloak's HTTP port, or raw accountd ports on WAN; the public attack surface
   is Caddy 80/443 only. Contract tests gain a separate host-local admin base rather than a
   public admin route.
5. **Preserve existing users.** Back up PostgreSQL before realm/config changes. Update the
   live realm's `playos-web` redirect URIs/web origins to the public origin with a
   user-preserving Admin API/kcadm script (and update the committed template for future
   fresh imports); do not use `FORCE_REALM_IMPORT=1` on the existing deployment unless the
   operator explicitly accepts a user reset.
6. **Public baseline hardening.** Realm template gets `bruteForceProtected=true` with
   explicit `failureFactor: 10`, `waitIncrementSeconds: 60`, `quickLoginCheckMilliSeconds:
   1000`, `maxFailureWaitSeconds: 900`, `maxDeltaTimeSeconds: 43200`, and password policy
   `length(10)` (matching the website minimum), while keeping `sslRequired=external`.
   Keep `verifyEmail=false` and `resetPasswordAllowed=false` for the first cutover because
   no SMTP is configured; record this decision and add SMTP/email verification as a
   documented follow-up, not a silent assumption. Set a persistent
   `PLAYOS_WEB_SESSION_KEY` in `.env`; rotate/disable the bootstrap admin before public
   exposure and use dedicated `KC_ADMIN_*`.
7. **GitHub Pages wiring is static config + redirects.** Add `assets/config.js`
   (`window.PLAYOS_PUBLIC_ORIGIN = "https://auth.playos.dev"`) loaded before `auth.js` in
   `index.html`, `signup.html`, `signin.html` and `404.html`; make `auth.js` and the inline
   `signup.html` head redirect send Sign Up to `https://auth.playos.dev/auth/register`,
   Sign In to `https://auth.playos.dev/auth/login` and the device note to
   `https://auth.playos.dev/activate`; rewrite the hardcoded `playosuniverse.com/activate`
   note. When the origin is empty, keep the current honest "not live" behavior. After
   registration/sign-in the browser stays on `https://auth.playos.dev/` (the BFF serves the
   same site); no cross-origin Pages session is expected. No server-side Pages code.
8. **Rollback is explicit.** Keep a copy of the previous LAN `.env`/Caddyfile and a
   PostgreSQL dump before cutover; document how to revert env/Caddy, router port-forward,
   DNS and device `/data/config/universe-*`.

---

## Design

### Public origin and routes

```text
Internet browser
  ├─ https://playos.dev/            → GitHub Pages (static marketing; Sign Up/In links)
  └─ https://auth.playos.dev/       → router :80/:443 → host 192.168.0.147:80/:443 → Caddy (ACME)
        ├─ /realms/*, /resources/*  → keycloak:8080 (bound loopback on host)
        ├─ /api/*, /healthz         → accountd:8080
        ├─ /auth/*, /activate*      → web:8080 (BFF + site)
        └─ /                        → web:8080 static site
  (admin console/admin API is host-local only; no public /admin/* route)
```

### VPS, DNS, and TLS checklist (operator)

The home-router variant was dropped: the inner router WAN is `192.168.10.40` (double NAT),
so WAN 80/443 never reaches the host, and nginx owns host port 80 there. Proceed on a
Hetzner Cloud VPS instead (full runbook: `playos-cloud/docs/identity-vps-deploy.md`).

1. Create a CAX11 (2 Arm64/Ampere vCPU / 4 GB / 40 GB NVMe; €6.49/month incl. IPv4 excl.
   VAT) Ubuntu 24.04 server with public IPv4, Hetzner firewall allowing inbound TCP 22/80/443
   (UDP 443 optional), and the cloud-init from
   `playos-cloud/identity/deploy/hetzner-cloud-init.yaml` (installs Docker, UFW, fail2ban,
   2 GB swap, clones both repos under `/opt`). All pinned images publish `linux/arm64`
   manifests; `accountd`/`web` Go builds run natively on the server.
2. Add IPv4 DNS A record `auth.playos.dev` → VPS public IPv4 at GoDaddy (TTL 300 while
   validating). Do not change the `playos.dev` apex/`www` GitHub Pages records; no
   `playosuniverse.com` record is needed; omit AAAA unless IPv6 is intentional. Wait for
   resolution before starting Caddy (ACME HTTP-01 needs it).
3. On the VPS: `git pull` both repos, `cp .env.example .env`, `chmod 600 .env`, fill the
   public values and secrets (`KC_DB_PASSWORD`, `ACCOUNT_DB_PASSWORD`,
   `ACCOUNTD_CLIENT_SECRET`, `PLAYOS_WEB_SESSION_KEY`, `PLAYOS_TICKET_KEYS`,
   `KC_BOOTSTRAP_ADMIN_*`, `ACME_EMAIL`), set `PROXY_HTTP_PORT=80`/`PROXY_HTTPS_PORT=443`
   (VPS ports are free), `KEYCLOAK_BIND=127.0.0.1`, and
   `PLAYOS_FOUNDATION_SITE_DIR=/opt/playos-foundation/site`.
4. Run `./scripts/public-preflight.sh` and `caddy validate`; on a fresh database run
   `./scripts/apply-realm.sh`, then `docker compose ... up -d --build`; verify with
   `check-drift.sh`, `check-secrets.sh`, and `public-smoke.sh https://auth.playos.dev` from
   outside the VPS. Create a dedicated `KC_ADMIN_*` admin, then disable/remove the bootstrap
   admin.
5. Only Caddy publishes host ports 80/443; Keycloak remains `127.0.0.1`; `/admin/*` and
   `/realms/master/*` return 404 publicly. Schedule `backup-postgres.sh` daily and enable
   Hetzner backups/snapshots. Never forward or publish 5432/8080.

### Public `.env` diff (secrets redacted)

```sh
# playos-cloud/identity/.env (mode 0600; never commit)
PROXY_DOMAIN=auth.playos.dev
PLAYOS_WEB_ORIGIN=https://auth.playos.dev
KC_HOSTNAME=https://auth.playos.dev
CADDYFILE=./proxy/Caddyfile
ACME_EMAIL=<real ACME account email>
PLAYOS_TICKET_ISSUER=https://auth.playos.dev
PLAYOS_TENANTS="playos=https://auth.playos.dev/realms/playos|http://keycloak:8080/realms/playos/protocol/openid-connect/certs"
PLAYOS_WEB_SESSION_KEY=<persistent random key>
PLAYOS_REGISTER_RATE_LIMIT=20
KEYCLOAK_BIND=127.0.0.1
PROXY_BIND=0.0.0.0
PROXY_HTTP_PORT=80     # VPS host ports are free; Caddy serves public ACME
PROXY_HTTPS_PORT=443
PLAYOS_FOUNDATION_SITE_DIR=/opt/playos-foundation/site
```

`PLAYOS_WEB_DOMAIN` is not needed by the single-host public Caddyfile (leave it equal to
`auth.playos.dev` or remove it from the public `.env`); `Caddyfile.lan` keeps its two-host
form for the LAN rehearsal. Add `PLAYOS_WEB_REDIRECT_URL` only if you override the derived
`${PLAYOS_WEB_ORIGIN}/auth/callback`. On the VPS Caddy publishes host 80/443 directly
(there is no host nginx); `KEYCLOAK_BIND=127.0.0.1` keeps Keycloak off the public
interface.

The web service derives `PLAYOS_WEB_REDIRECT_URL=${PLAYOS_WEB_ORIGIN}/auth/callback` and
`PLAYOS_WEB_ISSUER=${KC_HOSTNAME}/realms/${REALM_NAME}` from Compose; keep them aligned if
overriding individual variables. `PLAYOS_WEB_DEVICE_VERIFY_URL` must be the public
`${KC_HOSTNAME}/realms/playos/device`.

### Realm template and live update

- Update the committed template (`realm/playos-realm.json`) for fresh imports/CI:
  `bruteForceProtected=true`, `failureFactor: 10`, `waitIncrementSeconds: 60`,
  `quickLoginCheckMilliSeconds: 1000`, `maxFailureWaitSeconds: 900`,
  `maxDeltaTimeSeconds: 43200`, password policy `length(10)` (match the website
  validation), and document `verifyEmail=false` / `resetPasswordAllowed=false` until SMTP
  exists. Keep `registrationAllowed=true`, `loginWithEmailAllowed=true`,
  `sslRequired=external`.
- For the live realm, add a user-preserving update path (`scripts/update-public-origin.sh`
  using the existing `kc_probe`/`admin_token` Admin REST helpers or `kcadm`, or equivalent)
  that updates `playos-web` redirect URIs/web origins, realm brute-force/password-policy
  settings, and checks discovery issuer without deleting users; update the committed
  template to match and run `check-drift.sh` / `run-tests.sh` consistently.
- **Contract-test admin seam:** update `tests/identity/test_contract.py` and
  `run-tests.sh` so public-mode tests use `KEYCLOAK_BASE=https://auth.playos.dev` for
  discovery/browser/device/token flows while admin API calls use a host-local
  `KEYCLOAK_ADMIN_BASE` (e.g. `http://127.0.0.1:${KEYCLOAK_PORT}`) with the public Host
  header (add `KEYCLOAK_ADMIN_HOST=auth.playos.dev`/`X-Forwarded-*` support), or an
  equivalent loopback helper. Default behavior stays compatible with localhost/CI. Add
  tests/assertions for the hardened realm fields and public `playos-web` redirect/web
  origin. Do not route `/admin/*` through public Caddy.
- Admin access procedure (no public browser admin): use
  `docker compose ... exec keycloak /opt/keycloak/bin/kcadm.sh ...` or loopback
  `curl -H 'Host: auth.playos.dev' -H 'X-Forwarded-Proto: https' http://127.0.0.1:8080/admin/...`;
  create dedicated `KC_ADMIN_*`, then disable/remove the temporary bootstrap admin in the
  master realm (env change alone does not rotate an existing admin).
- Back up first (`pg_dump ... > keycloak-backup-<date>.sql`), keep the dump out of git,
  and verify a restore before cutover.

### GitHub Pages wiring

- `playos-foundation/site`: add `assets/config.js` with
  `window.PLAYOS_PUBLIC_ORIGIN = "https://auth.playos.dev"` and load it in `<head>` before
  the inline auth script on `signup.html` and before `auth.js` on all four pages
  (`index.html`, `signup.html`, `signin.html`, `404.html`). Update `auth.js`:
  - when the origin is set, Sign Up goes directly to
    `https://auth.playos.dev/auth/register` (no intermediary form/email-password page),
    Sign In to `https://auth.playos.dev/auth/login` (retain `login_hint` when present),
    and nav/CTA `signup.html`/`signin.html` links are rewritten to the public paths;
  - skip the same-origin `/auth/session` probe/redirect when the origin is set (remove or
    update the inline `<script>` in `signup.html` so it redirects directly to the public
    origin instead of fetching `/auth/session`; the inline script runs in `<head>`, so
    `config.js` must load before it);
  - update the device note on `signup.html` and `signin.html` from
    `playosuniverse.com/activate` to `https://auth.playos.dev/activate`;
  - when the origin is empty, keep the current honest not-live behavior.
- Keep `canonical`/OG URLs at `https://playos.dev/`; GitHub Pages stays the static
  marketing site. After OIDC registration/sign-in the browser lands on
  `https://auth.playos.dev/` (the BFF serves the same Foundation site on that origin);
  cross-origin cookie sharing with `playos.dev` is not expected or required.

### Verification commands (run from outside the VPS where possible)

```sh
curl -fsS https://auth.playos.dev/realms/playos/.well-known/openid-configuration \
  | jq -r .issuer          # expect https://auth.playos.dev/realms/playos
curl -sSI https://auth.playos.dev/admin/ | head -1   # expect 404/403, not Keycloak admin
curl -fsS https://auth.playos.dev/auth/session        # {"enabled":true}
openssl s_client -connect auth.playos.dev:443 -servername auth.playos.dev </dev/null 2>/dev/null \
  | openssl x509 -noout -issuer -subject -dates         # valid public CA cert

# Caddy validation in the container (public single-host config)
docker compose -f playos-cloud/identity/docker-compose.yml \
  --env-file playos-cloud/identity/versions.lock \
  --env-file playos-cloud/identity/.env \
  run --rm --no-deps caddy caddy validate --config /etc/caddy/Caddyfile

# Contract tests: public discovery flows + host-local admin API
cd playos-cloud/identity
KEYCLOAK_BASE=https://auth.playos.dev \
KEYCLOAK_ADMIN_BASE=http://127.0.0.1:8080 \
KEYCLOAK_ADMIN_HOST=auth.playos.dev \
  ./scripts/run-tests.sh
./scripts/check-drift.sh
./scripts/check-secrets.sh
```

If the host cannot hairpin to its own public IP for `KEYCLOAK_BASE`, add a temporary
`127.0.0.1 auth.playos.dev` entry on the host for tests only (the public CA cert still
validates) and repeat the checks from an off-LAN client.

Also verify from a phone hotspot / non-LAN machine: `https://playos.dev/` → Sign Up →
Keycloak registration → account created with `player` role → callback/session → sign-in;
and `/activate?user_code=…` public flow.

### Device/account alignment

For public device linking, update the Ally's `/data/config/universe-url` to
`https://auth.playos.dev`, `universe-activate-url` to `https://auth.playos.dev/activate`,
keep `universe-realm=playos` and `universe-tenant=playos`, and remove or rename the LAN
overrides `universe-ca-bundle` / `universe-ca.crt` so the daemon uses the system CA bundle
(`/etc/ssl/certs/ca-certificates.crt`). Restart `playos-account` (or reboot) after the
change; `PLAYOS_TICKET_ISSUER` must match `universe-url`. Keep the LAN config snapshot for
rollback.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | Harden/single-host `identity/proxy/Caddyfile` (remove `/admin/*`, ACME, single `{$PROXY_DOMAIN}` host); public `.env.example` values; user-preserving public-origin realm update + realm hardening; contract-test admin-base seam; public preflight/smoke scripts and tests; update `docs/identity-selfhost.md` and `docs/account-selfhost.md` (public section, admin access, rollback) |
| `playos-foundation` | `assets/config.js` public origin (loaded in `<head>` before the inline signup redirect and `auth.js`); `assets/auth.js` + inline signup redirect; Sign Up/Sign In/Activate links and device note; update `index.html`/`signup.html`/`signin.html`/`404.html`; static verification; keep `playos.dev` Pages static |
| `playos-spec` | This sprint, close-out Result, and any Part XV/XVI deployment notes discovered during cutover |
| `playos-memorymap` | Close-out: STATUS/recipe/device note updates (public URL, evidence, rollback) |
| Operator (VPS/DNS/device) | Create Hetzner CX22 with cloud-init, DNS A `auth.playos.dev` → VPS, `.env` secrets, ACME/SMTP checks, Ally `universe-*` update |

No C application, kernel, shell, compositor, or account-daemon binary changes are required.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S103-T1 | Preflight for confirmed `auth.playos.dev`: WAN IP/CGNAT, host ports 80/443, Docker bindings, PostgreSQL backup, rollback snapshot; write public preflight checklist/script | `playos-cloud` (docs/scripts) + operator | done (preflight script/docs; live operator backup pending) |
| S103-T2 | Public Caddy/Compose/env hardening: single `{$PROXY_DOMAIN}` ACME Caddyfile, remove public `/admin/*`, loopback Keycloak, `auth.playos.dev` env defaults, `caddy validate` + config validation test | `playos-cloud` | done |
| S103-T3 | Realm hardening + user-preserving public-origin update + contract-test `KEYCLOAK_ADMIN_BASE` seam (preserve users; template fields; admin bootstrap rotation; drift/tests) | `playos-cloud` | done |
| S103-T4 | VPS/DNS/TLS cutover: create Hetzner CAX11 with cloud-init, `auth.playos.dev` A record → VPS, `.env`, ACME cert; public smoke checks from outside the VPS | `playos-cloud` (scripts/docs) + operator | done (VPS 2.31.11.15 live, DNS/ACME TLS, public smoke OK) |
| S103-T8 | VPS prep kit: cloud-init bootstrap (Docker/UFW/swap/repos), `backup-postgres.sh` (both DBs + retention), `docs/identity-vps-deploy.md` runbook | `playos-cloud` | done |
| S103-T5 | GitHub Pages auth wiring: `assets/config.js`, `auth.js` + inline signup redirect, Sign Up/Sign In/Activate links and device note, static validation, deploy `playos.dev` | `playos-foundation` | done |
| S103-T6 | Public E2E validation: registration/player role/callback/session, sign-in/logout, `/activate`, contract tests with admin seam, Ally public `universe-*` + linking, admin/ports/secrets hardening checks | `playos-cloud`, `playos-foundation`, operator | done (public registration/player role/session, contract tests 15/2 skipped, smoke, admin rotation, Ally device-code link verified: `default` profile linked to `nikmes` `a6e97625…`, sealed token, public config) |
| S103-T7 | Close-out: Result evidence (DNS/TLS/router outputs, public screenshots/curl logs, device evidence), pins/roadmap/STATUS/memorymap updates, parked items | `playos-spec`, `playos-memorymap`, `playos-cloud` | done |

---

## Acceptance Criteria (exit)

1. Public DNS resolves `auth.playos.dev` to the VPS public IPv4; `https://auth.playos.dev/`
   serves a valid public-CA certificate (ACME) and redirects HTTP→HTTPS;
   `https://playos.dev/` GitHub Pages remains unchanged and working. Only
   `auth.playos.dev` is added; apex `playos.dev` Pages DNS is untouched.
2. Only Caddy publishes host TCP 80/443 on the VPS (Hetzner firewall allows 22/80/443);
   external scans show no Keycloak/PostgreSQL/accountd direct ports; Keycloak remains bound
   to `127.0.0.1`; `/admin/*` and `/realms/master/*` return 404 from the public internet;
   loopback/VPS-local admin access is documented.
3. Public `/.well-known/openid-configuration` reports the public issuer; `playos-web` has
   the public redirect URI/web origin; existing realm users are preserved (or a documented
   explicit reset decision with backup evidence); `check-drift.sh` and `run-tests.sh` pass
   (public `KEYCLOAK_BASE` + host-local `KEYCLOAK_ADMIN_BASE` seam); template and live realm
   match for the hardened fields.
4. `https://playos.dev/signup.html` Sign Up (including its inline redirect and nav CTA)
   goes directly to `https://auth.playos.dev/auth/register` with no intermediary form;
   Sign In goes to `https://auth.playos.dev/auth/login`; the device link note on both
   auth pages points to `https://auth.playos.dev/activate`; empty-origin fallback remains
   not-live. Post-registration/sign-in lands on `https://auth.playos.dev/`.
5. From a non-LAN browser: registration creates a `player`-role account, returns through
   `/auth/callback` with an enabled session (`/auth/session`), sign-in/out works, and
   duplicate-email/weak-password handling is verified.
6. `/activate?user_code=…` works publicly; a device-code flow links successfully (Ally with
   public `universe-*` config or a test client), with ticket issuer matching the public
   origin; LAN CA is not required on the device.
7. Realm hardening is active (`bruteForceProtected=true`, password policy length ≥ 10,
   `sslRequired=external`), `PLAYOS_WEB_SESSION_KEY` is persistent, secrets are not in git
   or logs (`check-secrets.sh` clean), and no `/admin`/DB/raw-port exposure exists.
8. Docs include concrete VPS/DNS/ACME/cutover/rollback steps; Result records commands,
   public curl/TLS evidence, screenshots/log lines, device evidence, commits/pins and any
   parked follow-ups (SMTP/email verification, bot protection, LAN retirement).

---

## Test Strategy

- **Host/config:** `identity` contract tests (`run-tests.sh` with public base + host-local
  admin base seam), `check-drift.sh`, render/realm unit checks, `caddy validate` in the
  Caddy container, new public-config/preflight/smoke script tests, and `playos-cloud` Go
  tests; `playos-foundation` static checks (config present, no same-origin `/auth/session`
  redirect when public origin is set, links point to `auth.playos.dev`, JS syntax).
- **Fresh install CI:** existing `.github/workflows/identity.yml` applies the realm on a
  fresh DB and checks drift/tests; extend for hardened realm fields and public origin
  rendering without breaking CI.
- **VPS/DNS/TLS:** external (phone hotspot/Windows PC) DNS and TLS checks, ACME certificate
  issuer/validity, HTTP→HTTPS redirect, port/route checks (`curl` admin/DB/raw ports), and
  `scripts/public-smoke.sh`.
- **Public browser E2E:** `https://playos.dev/` → Sign Up → Keycloak registration → callback
  → session; Sign In/out; `/activate` flow; screenshot/log capture.
- **Device:** Ally `/data/config/universe-*` public values, account daemon restart, device
  code link / ticket validation and reboot persistence; verify LAN rollback config restores
  the prior stack.
- **Negative:** wrong redirect URI rejected, public admin route denied, direct Keycloak/DB
  port refused, bad/expired ACME config handled, missing persistent session key documented;
  secrets scan clean.

---

## Risks

| Risk | Mitigation |
|---|---|
| VPS outage, loss, or rebuild | Hetzner automatic backups/snapshots plus daily `backup-postgres.sh` dumps copied offhost; rebuild from cloud-init + `.env` backup + restore procedure; keep `auth.playos.dev` TTL low during cutover |
| Double-NAT/no inbound 80/443 on the home connection (observed) | Home-router path abandoned after T1 evidence (`192.168.10.40` inner WAN); deploy on the Hetzner VPS. A tunnel to Caddy remains a fallback only if a VPS is unavailable; never expose admin/DB |
| Public `/admin/*` or DB/accountd port exposed | Remove admin route from public Caddyfile; bind Keycloak 127.0.0.1; publish only Caddy 80/443; verify from off-LAN with curl/port checks |
| Existing realm wiped by forced import | Backup PostgreSQL; use user-preserving Admin API/kcadm update; never set `FORCE_REALM_IMPORT=1` without explicit operator approval |
| Wrong issuer/redirect on device or web | Centralize the public origin in `.env`/render and update realm, BFF, ticket issuer, device `universe-*` together; test discovery/callback/link |
| ACME failure or rate limit | Verify public DNS + ports first; use ACME staging during iteration; monitor Caddy logs; keep rollback plan |
| VPS IPv4 changes after rebuild/resize | Update the GoDaddy A record to the new VPS IPv4; alternate is a Hetzner floating IP; A-only unless IPv6 is intentional |
| Open registration abuse / weak passwords | Realm brute-force protection + password policy length ≥ 10; monitor; document SMTP/email-verification and bot-protection follow-ups |
| Secrets leak or ephemeral sessions | `.env` mode 0600, `check-secrets.sh`, persistent `PLAYOS_WEB_SESSION_KEY`, no secrets in rendered/drift logs or git |
| GitHub Pages/CORS/cookie limitations | Redirects (not cross-origin session fetch) to the same-origin BFF; keep `playos.dev` static; test from Pages deployment |
| Cutover breaks LAN clients | Snapshot prior `.env`/Caddyfile and DB; document rollback; keep LAN hostname config available; update device config last |

---

## Result (in progress — 2026-12-25)

**Closed:** 2026-12-25 — public PlayOSUniverse identity is live at `https://auth.playos.dev/`
on the Hetzner CAX11 VPS `2.31.11.15`. Public registration/sign-in, contract tests,
admin rotation, backups, the PlayOS Keycloak login/registration theme and the Ally
device-code link are verified; S103 is complete. Optional SMTP/email-verification,
social-IdP and password-reset follow-ups remain parked (not exit criteria).

### Delivered (code/config/docs/tests)

- **`playos-cloud` identity:**
  - `identity/proxy/Caddyfile` is now the single-host public ACME site (`{$PROXY_DOMAIN}`)
    and returns 404 for `/admin`, `/admin/*`, `/realms/master`, `/realms/master/*`
    (Keycloak/accountd/web routes unchanged; forward headers include `X-Forwarded-Host`).
  - `identity/.env.example` is aligned to `auth.playos.dev` (public origin/issuer/ticket
    issuer, internal JWKS URL, persistent session-key guidance, host-port/router notes).
  - `realm/playos-realm.json` hardening: `bruteForceProtected=true`,
    `failureFactor=10`, `passwordPolicy=length(10)`, registration/email settings documented;
    `render-realm.sh` strips development localhost redirect URIs for public origins
    (`PLAYOS_ALLOW_LOCALHOST_REDIRECT=1` overrides for local dev).
  - New scripts: `public-preflight.sh` (env/ports/secret-placeholder/DNS/WAN-CGNAT checks,
    no secrets printed; supports 8088/8443 host-port mapping), `update-public-origin.sh`
    (user-preserving Admin API update of realm hardening + `playos-web` redirect/web origins,
    `DRY_RUN=1` supported, requires `CONFIRM_PUBLIC_UPDATE=1`), `public-smoke.sh` (public
    issuer/TLS/HTTP-redirect/admin-master denial/session checks), and
    `test-public-config.sh` (host-only Caddy/env/rendered-realm checks; added to
    `.github/workflows/identity.yml`).
  - Contract test seam: `KEYCLOAK_ADMIN_BASE`/`KEYCLOAK_ADMIN_HOST` (Host +
    X-Forwarded-Proto/Host) for public discovery/browser flows + host-local admin API;
    `WEB_REDIRECT_URI` follows `PLAYOS_WEB_ORIGIN`; same-origin callback capture for public
    host; new `RealmHardeningTests` for hardening fields and origin-only `playos-web`
    configuration; `run-tests.sh` exports the seam.
  - `docs/identity-selfhost.md` has the public deployment section (backup, env, router/DNS,
    Caddy validate, realm update, admin access, verification, device config, rollback);
    `docs/account-selfhost.md` uses the single `auth.playos.dev` public origin.
  - **PlayOS login/registration theme (post-cutover follow-up):** custom Keycloak theme
    `playos` in `identity/keycloak/themes/playos` (inherits `keycloak.v2`) restyles the
    registration/sign-in pages with the OpenXMB shell palette (deep-blue glass card, cyan
    focus accent), Space Grotesk + IBM Plex Sans fonts, the PlayOS mark and
    PlayOSUniverse copy; mounted read-only in Compose and selected via realm
    `loginTheme: playos` (template + live user-preserving update + config checks).
  - **VPS prep kit (T8):** `identity/deploy/hetzner-cloud-init.yaml` (Ubuntu 24.04
    bootstrap: packages, 2 GB swap, UFW 22/80/443, fail2ban, Docker, clones both repos to
    `/opt`, backup dir), `identity/scripts/backup-postgres.sh` (dumps `keycloak` +
    `playos_account` with mode-600 files and `PLAYOS_BACKUP_KEEP` retention), and
    `docs/identity-vps-deploy.md` (Hetzner server creation, DNS, `.env` secrets, fresh
    deploy, admin hardening, backup/restore, Ally wiring, updates/rollback, troubleshooting).
    `AGENTS.md` and `identity-selfhost.md` link the VPS runbook as the primary path.
- **Foundation website retheme (`playos-foundation` `bb296b6`):** `playos.dev` now uses the
  OpenXMB palette (deep-blue `#06142e` background, cyan `#5cc8ff` accent), Space Grotesk
  display + IBM Plex Sans/Mono fonts (bundled with licenses), glass cards/nav/terminal,
  updated PlayOS brand mark/favicon/theme-color and matching auth pages/cards.
- **`playos-foundation` GitHub Pages:**
  - New `site/assets/config.js` sets `window.PLAYOS_PUBLIC_ORIGIN = "https://auth.playos.dev"`.
  - `index.html`, `signup.html`, `signin.html`, `404.html` load config before the inline
    redirect/`auth.js`; `auth.js` redirects Sign Up → `https://auth.playos.dev/auth/register`,
    Sign In → `/auth/login`, rewrites auth links and the device note, and keeps the
    not-live fallback when the origin is empty; `signup.html` inline head redirect uses the
    configured origin; legacy `playosuniverse.com/activate` text removed from auth pages.
  - New `tools/check-public-auth.sh` static check wired into the Pages deploy workflow.

### Verification already run

- **Local public-stack rehearsal (`playos-cloud/identity/scripts/test-public-local.sh`)**
  **passed** on 2026-12-25: disposable `playos-public-test` Compose project (separate
  network/volumes, ports 18080/18443/18081, dummy secrets, Caddy internal CA,
  `https://auth.lvh.me:18443`) — realm import, `update-public-origin.sh`, `check-drift.sh`,
  `/admin*` + `/realms/master*` 404, public issuer, contract tests 15 run / 2 skipped
  (broker fixture needs trusted CA; optional second tenant), `public-smoke.sh` ok (issuer,
  endpoints, admin/master denial, `/auth/session`, site, TLS), BFF login →
  `/auth/session authenticated`, `/activate` → Keycloak device verification, and
  `/auth/register` → Keycloak `prompt=create`; the disposable stack is removed afterwards
  and the live LAN stack is untouched.
- **CI:** `playos-cloud` identity workflow run `51796204059` **success** (fresh apply,
  drift checks, second tenant, contract tests including new hardening tests, public config
  checks, secret scan); `playos-foundation` Pages deploy run `51796209718` **success**
  (`playos.dev` now serves the `auth.playos.dev` auth wiring).
- `test-public-config.sh`: passed (Caddy single-host/admin/master blocking, `.env.example`
  values, rendered public `playos-web` origin-only, hardening fields); all
  `identity/scripts/*.sh` pass `bash -n`; `hetzner-cloud-init.yaml` parses as valid YAML.
- `public-preflight.sh` with explicit non-secret env: passed (host ports 8088/8443 mapping
  warning as expected); `update-public-origin.sh DRY_RUN=1`: passed; live update path
  exercised against a mock Keycloak Admin API (realm hardening + client update + issuer
  verification); contract-test admin seam verified against a mock (Host/X-Forwarded headers,
  public redirect capture); `caddy validate` on the new public Caddyfile: **Valid
  configuration**; `playos-foundation/tools/check-public-auth.sh`: passed (including
  `node --check` syntax).

### Live VPS cutover evidence (2026-12-25)

- **Server:** Hetzner CAX11 `2.31.11.15` (hostname `playos-auth-01`), Ubuntu 26.04.1,
  2 GB swap, UFW 22/80/443, fail2ban; Docker stack healthy (`postgres`, `keycloak`,
  `accountd`, `web`, `caddy`); `auth.playos.dev` A → `2.31.11.15`.
- **TLS/ACME:** Let's Encrypt certificate issued for `auth.playos.dev` (valid 2026-12-25 →
  2027-03-25); `public-smoke.sh` **all OK** (issuer, discovery, `/admin` + `/realms/master`
  404, `/auth/session`, site 200, TLS, HTTP→HTTPS 308).
- **Realm/apply:** fresh realm imported, `check-drift.sh` clean, `check-secrets.sh` clean;
  public origin/hardening fields applied; contract tests **15 passed, 2 skipped**
  (second tenant + broker fixture).
- **Registration:** `nikmes` (`nikmes@gmail.com`) registered with the public page, enabled,
  effective `player` role, 1 active session; `s27-*` test users cleaned from the live realm.
- **Admin rotation:** dedicated master admin `playos-admin` created, password stored only
  in the VPS `.env` (`KC_ADMIN_*`, mode 600), bootstrap `admin` disabled; scripts
  (`check-drift`, `check-secrets`, `update-public-origin` DRY_RUN) verified with the new
  admin.
- **Backups:** `backup-postgres.sh` dumps both databases and is scheduled daily at 03:00
  UTC; first dump verified (keycloak + playos_account).
- **Ally config:** `/data/config/universe-url=https://auth.playos.dev`,
  `universe-realm=playos`, `universe-tenant=playos`,
  `universe-activate-url=https://auth.playos.dev/activate`; LAN CA bundle/cert moved to
  `/data/config/universe-lan-backup/`; account daemon restarted and listening on
  `https://auth.playos.dev/realms/playos`.

### Device-code link and /activate (T6)

- Ally on `0.3.30` (shell `ef18772`): `/data/config/universe-url=https://auth.playos.dev`,
  `universe-realm=playos`, `universe-tenant=playos`,
  `universe-activate-url=https://auth.playos.dev/activate`; LAN CA files backed up under
  `universe-lan-backup/` and removed; `playos-account` listening on
  `https://auth.playos.dev/realms/playos`.
- Device-code link completed on the Ally against the public activation page: `default`
  profile `linked_account_id = a6e97625-124b-49bb-ab6a-7fe170c2512b` (`nikmes`),
  `/data/profiles/default/auth/refresh_token` sealed (`PLSA1`, 0600), account daemon
  configured with the public origin; no LAN CA required.
- `/activate` page was rethemed to match the PlayOS Keycloak pages (PlayOS brand pill,
  glass card, Space Grotesk/IBM Plex Sans, footer); the VPS `/opt/playos-foundation`
  clone was updated so the BFF serves the rethemed `style.css`/`auth.css` (the stale clone
  was the original reason `/activate` looked unthemed). Verified live `200` with
  `auth.css?v=3`.

### Parked follow-ups (not S103 blockers)

- SMTP/email verification and password reset (needs SMTP provider credentials).
- Google/GitHub social IdP live smoke (needs client IDs/secrets + public callback).
- Fresh-device default URL (`auth.playos.dev` instead of the old placeholder) is committed
  in `playos-cloud` `6df3813`; baking it into a new dev image is a separate build.
