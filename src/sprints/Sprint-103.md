# Sprint 103 — Public PlayOSUniverse Identity Exposure and Web Registration

**Goal:** Move the PlayOSUniverse identity stack from its LAN-only rehearsal deployment to a
public HTTPS origin on the home Docker host (router port-forward + public DNS + ACME TLS), so
the GitHub Pages site at `https://playos.dev/` can send visitors to the public registration
and sign-in flow and users can create accounts, sign in, and complete device activation over
the internet.

**Primary outcome:** a public HTTPS origin (default `https://auth.playos.dev/`) serves the
Foundation site/BFF, Keycloak (`/realms/playos/*`), `accountd` (`/api/*`) and `/activate`;
`https://playos.dev/signup.html` lands directly on the public Keycloak registration flow;
`/admin/*` and direct Keycloak/PostgreSQL ports are not publicly reachable; a user outside the
LAN can register, sign in, and complete `/activate`. Existing realm users are preserved and
backup/rollback is documented.

**Status:** 🟡 Specified (2026-12-25) — implementation not started.

**Sequencing:** After S26/S27/S25/S101/S102 (all done); independent of the SDK and ROG Ally
hardware lanes, but needs the operator's router and DNS access. Touches `playos-cloud`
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
  (`185.199.108-111.153`). Pages is static: it cannot proxy `/realms/*` or `/auth/*`, and
  `assets/auth.js` detects a live BFF via same-origin `/auth/session`; on static Pages it
  shows the honest "not live yet" state. Sign Up/Sign In links currently go to
  `signup.html`/`signin.html`.
- **Current LAN deployment:** the identity Compose project runs on this Linux Docker host
  (`playos-cloud/identity`): PostgreSQL + Keycloak 26.1 + `accountd` + `web` BFF + Caddy.
  The LAN rehearsal uses `proxy/Caddyfile.lan` (internal CA), `auth.playos.lan` /
  `playos.lan` on port `8443`, `KEYCLOAK_BIND=127.0.0.1`. `PROXY_DOMAIN`,
  `PLAYOS_WEB_DOMAIN`, `PLAYOS_WEB_ORIGIN`, `KC_HOSTNAME`, `CADDYFILE`, `ACME_EMAIL`,
  `PROXY_*_PORT`, `PLAYOS_TICKET_ISSUER`, `PLAYOS_TENANTS` and `PLAYOS_WEB_SESSION_KEY`
  are in `identity/.env` (never committed; `.env.example` documents them).
- **Public scaffolding already exists:** `identity/proxy/Caddyfile` is the ACME/public
  template (routes `/realms/*`, `/resources/*`, `/admin/*` → Keycloak; `/api/*`, `/healthz`
  → accountd; `/auth/*`, `/activate*` and static site → web). `.env.example` already
  defaults to `PROXY_DOMAIN=playosuniverse.com` / `PLAYOS_WEB_ORIGIN=https://playosuniverse.com`.
  Keycloak runs `KC_HOSTNAME_STRICT=true` and `KC_PROXY_HEADERS=xforwarded`.
- **Realm facts (`realm/playos-realm.json`):** `registrationAllowed=true`,
  `verifyEmail=false`, `smtpServer={}`, `resetPasswordAllowed=false`,
  `bruteForceProtected=false`, `passwordPolicy` unset, `sslRequired=external`.
  `playos-web` is a public PKCE S256 client with redirect
  `${PLAYOS_WEB_ORIGIN}/auth/callback` and web origins `${PLAYOS_WEB_ORIGIN}` +
  `http://localhost:3000`; `playos-device` is public with device grant + direct grant;
  `playos-accountd` is the confidential service-account client. Web BFF routes:
  `/auth/login`, `/auth/register`, `/auth/callback`, `/auth/logout`, `/auth/session`,
  `/activate`; sessions are in-memory and need `PLAYOS_WEB_SESSION_KEY` to survive restarts.
- **Account/device contract:** `account-selfhost.md` assumes the same HTTPS origin for
  Keycloak, accountd and web (e.g. `https://playosuniverse.com`): `/realms/*` + `/api/*` +
  `/auth/*`. The device's `/data/config/universe-url` is the base for issuer
  (`<url>/realms/<realm>`) and API (`<url>/api/v1`), `universe-activate-url` is the
  friendly `/activate` URL, and `PLAYOS_TICKET_ISSUER` must equal `universe-url`.
  The Ally currently uses the LAN universe config (`https://auth.playos.lan:8443` plus a
  LAN CA), which must be replaced for public testing.
- **Operator environment:** host LAN IP `192.168.0.147`; the operator has router admin
  access. `auth.playos.dev` has no DNS record yet; `playosuniverse.com` currently has no
  public A record. Router WAN IP/public reachability and host ports 80/443 availability
  must be checked in T1/T4. `KEYCLOAK_BIND=127.0.0.1` and Docker port publishing must be
  audited so only Caddy's 80/443 are reachable from WAN.

### Gotchas that will cost hours

- **GitHub Pages cannot proxy anything.** Do not try to serve `/realms/*` or `/auth/*`
  under `playos.dev`; use a separate public identity origin (e.g. `auth.playos.dev`) and
  change the Pages links to that origin. Do not disturb the `playos.dev` apex GitHub Pages
  DNS records.
- **`/admin/*` is currently proxied by `identity/proxy/Caddyfile`.** Remove/deny it for
  the public hostname; verify from off-LAN that admin is unreachable. Keep Keycloak bound
  to `127.0.0.1`; only Caddy should bind WAN-facing ports.
- **`apply-realm.sh` is destructive on an existing realm** (`FORCE_REALM_IMPORT=1` removes
  users, sessions and signing keys). Back up PostgreSQL and use a user-preserving
  Admin-API/realm update for the existing deployment; `apply-realm.sh` is for fresh DBs/CI.
  Read the "Backup and upgrade" section of `identity-selfhost.md` first.
- **Docker-published ports bypass host `ufw`.** Check `ss -lntp` and `docker compose ps`
  / `docker port`; do not publish Keycloak/PostgreSQL/accountd to `0.0.0.0`. Bind Caddy
  explicitly and forward only TCP 80/443 from the router.
- **CGNAT check:** compare the router WAN IP with an external `curl -s https://api.ipify.org`
  / `ifconfig.me`. If the WAN address is private/CGNAT, port forwarding cannot work; use
  the documented Cloudflare Tunnel fallback instead of fighting the router.
- **ACME and hostname:** the public `Caddyfile` needs public DNS + reachable ports 80/443
  and a real `ACME_EMAIL`. `KC_HOSTNAME_STRICT=true` means every public URL must use the
  final public hostname; a stale `playos.lan` issuer or redirect causes login/callback
  failures. Caddy's `{$PROXY_DOMAIN}, {$PLAYOS_WEB_DOMAIN}` block may duplicate a single
  hostname when both are equal — validate with `caddy validate` and make the public
  single-host case clean.
- **Device/origin alignment:** `PLAYOS_TICKET_ISSUER`, `PLAYOS_TENANTS`,
  `KC_HOSTNAME`, `PLAYOS_WEB_ORIGIN`, `PLAYOS_WEB_REDIRECT_URL`, and the device's
  `universe-url`/`universe-activate-url` must all name the public origin. A mismatch shows
  up as `invalid_redirect`, issuer rejection, or ticket `iss` failure.
- **Session key / secrets:** set a persistent `PLAYOS_WEB_SESSION_KEY` in `.env` (unset =
  ephemeral key, sessions reset on every web restart); never print or commit secrets,
  rendered realms or exports. Run `identity/scripts/check-secrets.sh`.
- **Dynamic WAN IP / ports:** reserve the host's LAN IP in the router (DHCP reservation);
  if the WAN IP is dynamic, add DDNS or update the A record. Keep `playos.dev` Pages DNS
  untouched; only add the chosen identity origin A record. If IPv6 is added, forward
  IPv6 ports too or omit AAAA.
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
playos-foundation/AGENTS.md. The operator has router admin access and the Docker stack runs on
this host (LAN IP 192.168.0.147); public GitHub Pages is https://playos.dev/.

DELIVERABLE: a single public HTTPS identity origin (default https://auth.playos.dev, or the
chosen Foundation-owned hostname) with public DNS + ACME TLS + router 80/443 forwarding,
serving Keycloak (/realms/*), accountd (/api/*), the web BFF (/auth/*, /activate) and the
Foundation site; GitHub Pages Sign Up/Sign In/Activate links wired to that origin; public
Caddy hardening (no /admin/*, loopback Keycloak, no DB/private port exposure); realm
hardening + user-preserving origin update; public E2E registration/login/activation evidence;
and updated docs/tests. Do not commit secrets or break the LAN rollback path. Close-out task
S103-T7 is coordinator-owned.
```

---

## Decisions locked

1. **Separate public identity origin; GitHub Pages stays static.** Use one public HTTPS
   hostname for the identity stack, distinct from the GitHub Pages hostname `playos.dev`.
   Default in this sprint: `https://auth.playos.dev/` (single-origin: Keycloak + accountd +
   web BFF + site). If the operator prefers a Foundation-owned identity domain (e.g.
   `playosuniverse.com`), substitute it consistently in DNS, `.env`, realm render, docs and
   tests. `https://playos.dev/` continues to be the GitHub Pages marketing site and links
   visitors to the public origin.
2. **Same-origin stack on one hostname.** Public Caddy serves `/realms/*`, `/resources/*` →
   Keycloak; `/api/*`, `/healthz` → accountd; `/auth/*`, `/activate*` and `/` → web BFF
   (which serves the static site); ACME TLS on ports 80/443. `KC_HOSTNAME`,
   `PLAYOS_WEB_ORIGIN`, `PLAYOS_WEB_REDIRECT_URL`, `PLAYOS_TICKET_ISSUER`,
   `PLAYOS_TENANTS`, and the device `universe-url` all use that origin.
3. **Router path is primary.** Use a router DHCP reservation for `192.168.0.147` and
   forward only WAN TCP 80 and 443 to the host; Caddy binds those host ports; Keycloak stays
   `127.0.0.1`. If the ISP uses CGNAT/no inbound, record that evidence and use a tunnel
   (e.g. Cloudflare Tunnel) to Caddy as the documented fallback; do not weaken security to
   work around CGNAT.
4. **Admin and data ports are never public.** Remove `/admin/*` from the public Caddy
   routes (return 404/403 externally); admin console access is host-local only (loopback or
   SSH tunnel). Do not publish PostgreSQL, Keycloak's HTTP port, or raw accountd ports on
   WAN; the public attack surface is Caddy 80/443 only.
5. **Preserve existing users.** Back up PostgreSQL before realm/config changes. Update the
   live realm's `playos-web` redirect URIs/web origins to the public origin with a
   user-preserving Admin API/kcadm script (and update the committed template for future
   fresh imports); do not use `FORCE_REALM_IMPORT=1` on the existing deployment unless the
   operator explicitly accepts a user reset.
6. **Public baseline hardening.** Realm template gets `bruteForceProtected=true` with
   explicit failure/wait settings and a password policy matching the website minimum
   (length ≥ 10), while keeping `sslRequired=external`. Keep `verifyEmail=false` and
   `resetPasswordAllowed=false` for the first cutover because no SMTP is configured; record
   this decision and add SMTP/email verification as a documented follow-up, not a silent
   assumption. Set a persistent `PLAYOS_WEB_SESSION_KEY` in `.env`.
7. **GitHub Pages wiring is static config + redirects.** Add a configurable public BFF/
   identity origin to `playos-foundation/site` (e.g. a small `assets/config.js` or meta tag)
   and make `auth.js` send Sign Up to `<origin>/auth/register`, Sign In to
   `<origin>/auth/login` and the device note to `<origin>/activate`; when the origin is
   empty, keep the current honest "not live" behavior. No server-side Pages code.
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
  (admin console is host-local only: http://127.0.0.1:8080/admin via SSH/local)
```

### Router and DNS checklist (operator)

1. Reserve `192.168.0.147` (host MAC) as a static DHCP lease in the router.
2. Check WAN address vs external IP (detect CGNAT). Record both.
3. Add IPv4 DNS A record `auth.playos.dev` → home public IPv4 (only the chosen identity
   hostname; do not change `playos.dev` apex GitHub Pages records). If WAN IP is dynamic,
   configure DDNS/update the A record; omit AAAA unless IPv6 forwarding is configured.
4. Port forwarding: TCP 80 → `192.168.0.147:80`; TCP 443 → `192.168.0.147:443`
   (optional UDP 443 for HTTP/3). Disable UPnP/DMZ; no forwarding for 8080/8443/5432.
5. Host: free ports 80/443 (`ss -lntp`), stop/retire the LAN 8443 Caddy mapping, ensure
   `KEYCLOAK_BIND=127.0.0.1`, `PROXY_BIND=0.0.0.0`, `PROXY_HTTP_PORT=80`,
   `PROXY_HTTPS_PORT=443`, firewall permits 80/443 only.

### Public `.env` diff (secrets redacted)

```sh
# playos-cloud/identity/.env (mode 0600; never commit)
PROXY_DOMAIN=auth.playos.dev
PLAYOS_WEB_DOMAIN=auth.playos.dev     # single-origin; Caddyfile must dedupe/serve once
PLAYOS_WEB_ORIGIN=https://auth.playos.dev
KC_HOSTNAME=https://auth.playos.dev
CADDYFILE=./proxy/Caddyfile
ACME_EMAIL=<real ACME account email>
PLAYOS_TICKET_ISSUER=https://auth.playos.dev
PLAYOS_TENANTS="playos=https://auth.playos.dev/realms/playos|http://keycloak:8080/realms/playos/protocol/openid-connect/certs"
PLAYOS_WEB_SESSION_KEY=<persistent random key>
KEYCLOAK_BIND=127.0.0.1
PROXY_BIND=0.0.0.0
PROXY_HTTP_PORT=80
PROXY_HTTPS_PORT=443
```

The web service derives `PLAYOS_WEB_REDIRECT_URL=${PLAYOS_WEB_ORIGIN}/auth/callback` and
`PLAYOS_WEB_ISSUER=${KC_HOSTNAME}/realms/${REALM_NAME}` from Compose; keep them aligned if
overriding individual variables. `PLAYOS_WEB_DEVICE_VERIFY_URL` must be the public
`${KC_HOSTNAME}/realms/playos/device`.

### Realm template and live update

- Update the committed template (`realm/playos-realm.json`) for fresh imports/CI:
  `bruteForceProtected=true` with explicit `failureFactor`/wait settings, password policy
  `length(10)` (match the website validation), and document `verifyEmail=false` /
  `resetPasswordAllowed=false` until SMTP exists.
- For the live realm, add a user-preserving update path (`scripts/update-public-origin.sh`
  using the Admin REST API/`kcadm`, or equivalent) that updates `playos-web` redirect URIs
  and web origins (and checks discovery issuer) without deleting users; run
  `check-drift.sh` / `run-tests.sh` after updating the template/scripts consistently.
- Back up first (`pg_dump ... > keycloak-backup-<date>.sql`), keep the dump out of git.

### GitHub Pages wiring

- `playos-foundation/site`: add a small configurable origin (e.g. `assets/config.js` with
  `window.PLAYOS_PUBLIC_ORIGIN = "https://auth.playos.dev"`) and use it in `auth.js` for
  `/auth/register`, `/auth/login` and `/activate` links; when empty keep the static
  not-live behavior. Sign Up must go directly to `<origin>/auth/register` (no intermediary
  form); Sign In to `<origin>/auth/login` (retain `login_hint`); `/activate` links go to
  `<origin>/activate`.
- GitHub Pages stays at `https://playos.dev/`; the BFF also serves the same static site on
  the public origin so post-callback landings work without cross-origin cookies.

### Verification commands (run from off-LAN where possible)

```sh
curl -fsS https://auth.playos.dev/realms/playos/.well-known/openid-configuration \
  | jq -r .issuer          # expect https://auth.playos.dev/realms/playos
curl -sSI https://auth.playos.dev/admin/ | head -1   # expect 404/403, not Keycloak admin
curl -fsS https://auth.playos.dev/auth/session        # {"enabled":true}
openssl s_client -connect auth.playos.dev:443 -servername auth.playos.dev </dev/null 2>/dev/null \
  | openssl x509 -noout -issuer -subject -dates         # valid public CA cert
```

Also verify from a phone hotspot / non-LAN machine: `https://playos.dev/` → Sign Up →
Keycloak registration → account created with `player` role → callback/session → sign-in;
and `/activate?user_code=…` public flow.

### Device/account alignment

For public device linking, update the Ally's `/data/config/universe-url` to the public
origin, `universe-activate-url` to `<origin>/activate`, and use the system CA bundle (remove
the LAN CA override); `PLAYOS_TICKET_ISSUER` must match `universe-url`. Keep the LAN config
snapshot for rollback.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | Harden/single-host `identity/proxy/Caddyfile` (remove `/admin/*`, ACME, single-host dedupe); public `.env.example` values; user-preserving public-origin realm update + realm hardening; public preflight/smoke scripts and tests; update `docs/identity-selfhost.md` and `docs/account-selfhost.md` |
| `playos-foundation` | Configurable public identity origin; `assets/auth.js` Sign Up/Sign In/Activate redirects; HTML/config + verification; keep `playos.dev` Pages static |
| `playos-spec` | This sprint, close-out Result, and any Part XV/XVI deployment notes discovered during cutover |
| `playos-memorymap` | Close-out: STATUS/recipe/device note updates (public URL, evidence, rollback) |
| Operator (router/DNS/device) | DHCP reservation, port forwarding 80/443, DNS A record, ACME/SMTP checks, Ally `universe-*` update |

No C application, kernel, shell, compositor, or account-daemon binary changes are required.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S103-T1 | Preflight: confirm public hostname/domain, WAN IP/CGNAT, host ports 80/443, Docker bindings, PostgreSQL backup; record rollback snapshot | `playos-cloud` (docs/scripts) + operator | not started |
| S103-T2 | Public Caddy/Compose/env hardening: single-host ACME config, remove public `/admin/*`, loopback Keycloak, public env defaults, config validation script/test | `playos-cloud` | not started |
| S103-T3 | Realm hardening + user-preserving public-origin realm update (preserve existing users; template updates; update `check-drift`/contract tests) | `playos-cloud` | not started |
| S103-T4 | Router/DNS/TLS cutover: DHCP reservation, 80/443 port forwarding, DNS A record, public ACME certificate; public smoke checks from off-LAN | `playos-cloud` (scripts/docs) + operator | not started |
| S103-T5 | GitHub Pages auth wiring: public origin config, Sign Up/Sign In/Activate redirects, static validation, deploy `playos.dev` | `playos-foundation` | not started |
| S103-T6 | Public E2E validation: registration/player role/callback/session, sign-in/logout, `/activate`, optional Ally universe config + linking, admin/ports/secrets hardening checks | `playos-cloud`, `playos-foundation`, operator | not started |
| S103-T7 | Close-out: Result evidence (DNS/TLS/router outputs, public screenshots/curl logs, device evidence), pins/roadmap/STATUS/memorymap updates, parked items | `playos-spec`, `playos-memorymap`, `playos-cloud` | not started |

---

## Acceptance Criteria (exit)

1. Public DNS resolves the chosen identity origin (default `auth.playos.dev`) to the home
   WAN IP; `https://auth.playos.dev/` serves a valid public-CA certificate (ACME) and
   redirects HTTP→HTTPS; `https://playos.dev/` GitHub Pages remains unchanged and working.
2. Router forwards only WAN TCP 80/443 to `192.168.0.147`; external scans show no
   Keycloak/PostgreSQL/accountd direct ports; Keycloak remains bound to `127.0.0.1`;
   `/admin/*` returns 403/404 from the public internet; host-only admin access is documented.
3. Public `/.well-known/openid-configuration` reports the public issuer; `playos-web` has
   the public redirect URI/web origin; existing realm users are preserved (or a documented
   explicit reset decision with backup evidence); `check-drift.sh` and `run-tests.sh` pass.
4. `https://playos.dev/signup.html` Sign Up goes directly to the public `/auth/register`
   flow with no intermediary form; Sign In goes to `/auth/login`; device link note points
   to the public `/activate`; empty-origin fallback remains not-live.
5. From a non-LAN browser: registration creates a `player`-role account, returns through
   `/auth/callback` with an enabled session (`/auth/session`), sign-in/out works, and
   duplicate-email/weak-password handling is verified.
6. `/activate?user_code=…` works publicly; a device-code flow links successfully (Ally with
   public `universe-*` config or a test client), with ticket issuer matching the public
   origin; LAN CA is not required on the device.
7. Realm hardening is active (`bruteForceProtected=true`, password policy length ≥ 10,
   `sslRequired=external`), `PLAYOS_WEB_SESSION_KEY` is persistent, secrets are not in git
   or logs (`check-secrets.sh` clean), and no `/admin`/DB/raw-port exposure exists.
8. Docs include concrete router/DNS/ACME/cutover/rollback steps; Result records commands,
   public curl/TLS evidence, screenshots/log lines, device evidence, commits/pins and any
   parked follow-ups (SMTP/email verification, bot protection, DDNS, LAN retirement).

---

## Test Strategy

- **Host/config:** `identity` contract tests (`run-tests.sh`), `check-drift.sh`, render/realm
  unit checks, `caddy validate`, new public-config/preflight/smoke script tests, and
  `playos-cloud` Go tests; `playos-foundation` static checks (JS syntax/config links).
- **Fresh install CI:** existing `.github/workflows/identity.yml` applies the realm on a
  fresh DB and checks drift/tests; extend for hardened realm fields and public origin
  rendering without breaking CI.
- **Router/DNS/TLS:** off-LAN (phone hotspot/Windows PC) DNS and TLS checks, ACME certificate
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
| Router/ISP CGNAT or no inbound 80/443 | Detect in T1; fall back to a documented Cloudflare Tunnel to Caddy; do not expose admin/DB; record the choice in Result |
| Public `/admin/*` or DB/accountd port exposed | Remove admin route from public Caddyfile; bind Keycloak 127.0.0.1; publish only Caddy 80/443; verify from off-LAN with curl/port checks |
| Existing realm wiped by forced import | Backup PostgreSQL; use user-preserving Admin API/kcadm update; never set `FORCE_REALM_IMPORT=1` without explicit operator approval |
| Wrong issuer/redirect on device or web | Centralize the public origin in `.env`/render and update realm, BFF, ticket issuer, device `universe-*` together; test discovery/callback/link |
| ACME failure or rate limit | Verify public DNS + ports first; use ACME staging during iteration; monitor Caddy logs; keep rollback plan |
| Dynamic WAN IP breaks DNS | DHCP reservation; DDNS or documented A-record update process; A-only unless IPv6 forwarding is configured |
| Open registration abuse / weak passwords | Realm brute-force protection + password policy length ≥ 10; monitor; document SMTP/email-verification and bot-protection follow-ups |
| Secrets leak or ephemeral sessions | `.env` mode 0600, `check-secrets.sh`, persistent `PLAYOS_WEB_SESSION_KEY`, no secrets in rendered/drift logs or git |
| GitHub Pages/CORS/cookie limitations | Redirects (not cross-origin session fetch) to the same-origin BFF; keep `playos.dev` static; test from Pages deployment |
| Cutover breaks LAN clients | Snapshot prior `.env`/Caddyfile and DB; document rollback; keep LAN hostname config available; update device config last |

---

## Result

**Closed:** _pending_ — fill at close-out with public origin, DNS/router/TLS evidence, realm
update/backup records, public registration/sign-in/activation outputs and screenshots,
device evidence, commits/pins and parked follow-ups.
