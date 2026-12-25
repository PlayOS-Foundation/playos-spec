# Sprint 103 — Public PlayOSUniverse Identity Exposure and Web Registration

**Goal:** Move the PlayOSUniverse identity stack from its LAN-only rehearsal deployment to a
public HTTPS origin on the home Docker host (router port-forward + public DNS + ACME TLS), so
the GitHub Pages site at `https://playos.dev/` can send visitors to the public registration
and sign-in flow and users can create accounts, sign in, and complete device activation over
the internet.

**Primary outcome:** the public HTTPS origin **`https://auth.playos.dev/`** serves the
Foundation site/BFF, Keycloak (`/realms/playos/*`), `accountd` (`/api/*`) and `/activate`;
`https://playos.dev/signup.html` lands directly on the public Keycloak registration flow;
`/admin/*` and direct Keycloak/PostgreSQL ports are not publicly reachable; a user outside the
LAN can register, sign in, and complete `/activate`. Existing realm users are preserved and
backup/rollback is documented.

**Status:** 🟢 In progress (2026-12-25) — T1–T3 and T5 implemented (public Caddy/env/scripts, realm hardening + user-preserving update + test admin seam, GitHub Pages wiring); T4/T6 live router/DNS/ACME cutover and T7 close-out pending operator action.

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
  `playos.lan` on port `8443`, `KEYCLOAK_BIND=127.0.0.1`. `PROXY_DOMAIN`,
  `PLAYOS_WEB_DOMAIN`, `PLAYOS_WEB_ORIGIN`, `KC_HOSTNAME`, `CADDYFILE`, `ACME_EMAIL`,
  `PROXY_*_PORT`, `PLAYOS_TICKET_ISSUER`, `PLAYOS_TENANTS` and `PLAYOS_WEB_SESSION_KEY`
  are in `identity/.env` (never committed; `.env.example` documents them). The public
  single-host target for this sprint is `auth.playos.dev`; `playos.dev` is the GitHub Pages
  marketing site.
- **Public scaffolding already exists:** `identity/proxy/Caddyfile` is the ACME/public
  template (routes `/realms/*`, `/resources/*`, `/admin/*` → Keycloak; `/api/*`, `/healthz`
  → accountd; `/auth/*`, `/activate*` and static site → web). It currently has a two-host
  site address `{$PROXY_DOMAIN}, {$PLAYOS_WEB_DOMAIN}` and proxies `/admin/*`; both must be
  fixed for the single public hostname (see T2). `.env.example` defaults are reference
  values (`playosuniverse.com`) and must be updated to `auth.playos.dev`. Keycloak runs
  `KC_HOSTNAME_STRICT=true` and `KC_PROXY_HEADERS=xforwarded`.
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
- **Operator environment:** host LAN IP `192.168.0.147`; the operator has router admin
  access. The public hostname is **confirmed: `auth.playos.dev`** (the operator owns
  `playos.dev`; apex stays GitHub Pages). `auth.playos.dev` has no DNS A record yet.
  Router WAN IP/public reachability and host ports 80/443 availability must be checked in
  T1/T4. `KEYCLOAK_BIND=127.0.0.1` and Docker port publishing must be audited so only
  Caddy's 80/443 are reachable from WAN.

### Gotchas that will cost hours

- **GitHub Pages cannot proxy anything.** Do not try to serve `/realms/*` or `/auth/*`
  under `playos.dev`; use a separate public identity origin (e.g. `auth.playos.dev`) and
  change the Pages links to that origin. Do not disturb the `playos.dev` apex GitHub Pages
  DNS records.
- **`/admin/*` is currently proxied by `identity/proxy/Caddyfile`.** Remove/deny it for
  the public hostname; verify from off-LAN that admin is unreachable. Keep Keycloak bound
  to `127.0.0.1`; only Caddy should bind WAN-facing ports. Do not re-expose admin just to
  make contract tests pass — add a host-local admin base/test seam instead (T3).
  Browser admin is not public: use `kcadm.sh` inside the container or a loopback request
  with the public Host header (see Design).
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
- **Dynamic WAN IP / ports:** reserve the host's LAN IP in the router (DHCP reservation);
  if the WAN IP is dynamic, add DDNS or update the A record. Keep `playos.dev` Pages DNS
  untouched; only add the `auth.playos.dev` A record. If IPv6 is added, forward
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

DELIVERABLE: the public HTTPS origin https://auth.playos.dev with public DNS + ACME TLS +
router 80/443 forwarding, serving Keycloak (/realms/*), accountd (/api/*), the web BFF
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
3. **Router path is primary.** Use a router DHCP reservation for `192.168.0.147` and
   forward only WAN TCP 80 and 443 to the host; Caddy binds those host ports; Keycloak stays
   `127.0.0.1`. If the ISP uses CGNAT/no inbound, record that evidence and use a tunnel
   (e.g. Cloudflare Tunnel) to Caddy as the documented fallback; do not weaken security to
   work around CGNAT.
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

### Router and DNS checklist (operator)

1. Reserve `192.168.0.147` (host MAC) as a static DHCP lease in the router.
2. Check WAN address vs external IP (detect CGNAT; e.g. `curl -s https://api.ipify.org`
   vs the router WAN status page). Record both.
3. Add IPv4 DNS A record `auth.playos.dev` → home public IPv4. Do not change the
   `playos.dev` apex GitHub Pages records; no `playosuniverse.com` record is needed. If
   WAN IP is dynamic, configure DDNS/update the A record; omit AAAA unless IPv6 forwarding
   is configured. Set a modest TTL (e.g. 300s) while validating.
4. Port forwarding: WAN TCP 80 → `192.168.0.147:${PROXY_HTTP_PORT}` (8088 on this host
   because nginx owns :80); WAN TCP 443 → `192.168.0.147:${PROXY_HTTPS_PORT}` (8443 on this
   host; use 80/443 when free); optional UDP 443 for HTTP/3. Disable UPnP/DMZ; no forwarding
   for other ports or 5432.
5. Host preflight: `ss -lntp '( sport = :80 or sport = :443 or sport = :8088 or sport = :8443 )'`.
   On this host **nginx owns TCP 80**; keep the identity Caddy host mappings
   `PROXY_HTTP_PORT=8088` / `PROXY_HTTPS_PORT=8443` (Caddy still listens 80/443 inside the
   container) and map router **WAN 80 → `192.168.0.147:8088`**, **WAN 443 →
   `192.168.0.147:8443`**. Use 80/443 only if those host ports are free; do not stop nginx.
   Ensure `KEYCLOAK_BIND=127.0.0.1`, `PROXY_BIND=0.0.0.0`, only Caddy publishes these host
   ports. Note router NAT hairpin may make `auth.playos.dev` resolve differently from the
   host; use a temporary `127.0.0.1 auth.playos.dev` hosts entry for host-side tests (Caddy
   serves the public cert; TLS validates) and always validate with an off-LAN client (phone
   hotspot/Windows PC).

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
PROXY_HTTP_PORT=8088   # host port; this host's nginx owns :80, so WAN 80 -> 8088
PROXY_HTTPS_PORT=8443  # WAN 443 -> 8443 (use 80/443 if those host ports are free)
```

`PLAYOS_WEB_DOMAIN` is not needed by the single-host public Caddyfile (leave it equal to
`auth.playos.dev` or remove it from the public `.env`); `Caddyfile.lan` keeps its two-host
form for the LAN rehearsal. Add `PLAYOS_WEB_REDIRECT_URL` only if you override the derived
`${PLAYOS_WEB_ORIGIN}/auth/callback`. Caddy listens on 80/443 inside the container for
ACME/HTTPS; the router translates WAN 80/443 to the host ports above.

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

### Verification commands (run from off-LAN where possible)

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
| Operator (router/DNS/device) | DHCP reservation, port forwarding 80/443, DNS A record, ACME/SMTP checks, Ally `universe-*` update |

No C application, kernel, shell, compositor, or account-daemon binary changes are required.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S103-T1 | Preflight for confirmed `auth.playos.dev`: WAN IP/CGNAT, host ports 80/443, Docker bindings, PostgreSQL backup, rollback snapshot; write public preflight checklist/script | `playos-cloud` (docs/scripts) + operator | done (preflight script/docs; live operator backup pending) |
| S103-T2 | Public Caddy/Compose/env hardening: single `{$PROXY_DOMAIN}` ACME Caddyfile, remove public `/admin/*`, loopback Keycloak, `auth.playos.dev` env defaults, `caddy validate` + config validation test | `playos-cloud` | done |
| S103-T3 | Realm hardening + user-preserving public-origin update + contract-test `KEYCLOAK_ADMIN_BASE` seam (preserve users; template fields; admin bootstrap rotation; drift/tests) | `playos-cloud` | done |
| S103-T4 | Router/DNS/TLS cutover: DHCP reservation for `192.168.0.147`, 80/443 port forwarding, `auth.playos.dev` A record, ACME cert; public smoke checks from off-LAN | `playos-cloud` (scripts/docs) + operator | parked (operator router 80/443→8088/8443 + auth.playos.dev A record + ACME) |
| S103-T5 | GitHub Pages auth wiring: `assets/config.js`, `auth.js` + inline signup redirect, Sign Up/Sign In/Activate links and device note, static validation, deploy `playos.dev` | `playos-foundation` | done |
| S103-T6 | Public E2E validation: registration/player role/callback/session, sign-in/logout, `/activate`, contract tests with admin seam, Ally public `universe-*` + linking, admin/ports/secrets hardening checks | `playos-cloud`, `playos-foundation`, operator | parked (needs T4 live cutover) |
| S103-T7 | Close-out: Result evidence (DNS/TLS/router outputs, public screenshots/curl logs, device evidence), pins/roadmap/STATUS/memorymap updates, parked items | `playos-spec`, `playos-memorymap`, `playos-cloud` | not started |

---

## Acceptance Criteria (exit)

1. Public DNS resolves `auth.playos.dev` to the home WAN IP; `https://auth.playos.dev/`
   serves a valid public-CA certificate (ACME) and redirects HTTP→HTTPS;
   `https://playos.dev/` GitHub Pages remains unchanged and working. Only
   `auth.playos.dev` is added; apex `playos.dev` Pages DNS is untouched.
2. Router forwards only WAN TCP 80/443 to the host Caddy ports (`192.168.0.147:8088` /
   `192.168.0.147:8443` on this host, or 80/443 when free); external scans show no
   Keycloak/PostgreSQL/accountd direct ports; Keycloak remains bound to `127.0.0.1`;
   `/admin/*` and `/realms/master/*` return 403/404 from the public internet; host-only
   admin access is documented.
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
8. Docs include concrete router/DNS/ACME/cutover/rollback steps; Result records commands,
   public curl/TLS evidence, screenshots/log lines, device evidence, commits/pins and any
   parked follow-ups (SMTP/email verification, bot protection, DDNS, LAN retirement).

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
| Router/ISP CGNAT or no inbound 80/443 | Detect in T1; fall back to a documented Cloudflare Tunnel to Caddy (origin must still serve the public Host/TLS correctly); do not expose admin/DB; record the choice in Result |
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

## Result (in progress — 2026-12-25)

**State:** implementation for T1–T3 and T5 landed; live T4/T6 cutover is parked on the
operator's router port-forward + DNS A record, and T7 close-out waits for that evidence.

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
  values, rendered public `playos-web` origin-only, hardening fields).
- `public-preflight.sh` with explicit non-secret env: passed (host ports 8088/8443 mapping
  warning as expected); `update-public-origin.sh DRY_RUN=1`: passed; live update path
  exercised against a mock Keycloak Admin API (realm hardening + client update + issuer
  verification); contract-test admin seam verified against a mock (Host/X-Forwarded headers,
  public redirect capture); `caddy validate` on the new public Caddyfile: **Valid
  configuration**; `playos-foundation/tools/check-public-auth.sh`: passed (including
  `node --check` syntax).

### Parked (operator cutover — T4/T6)

- Host router: DHCP reservation for `192.168.0.147`; forward WAN TCP 80 →
  `192.168.0.147:8088` and WAN TCP 443 → `192.168.0.147:8443` (this host's nginx owns :80);
  create `auth.playos.dev` A record → public IPv4 (`31.153.7.38` observed at review time;
  confirm/DDNS if dynamic; no `playos.dev` apex changes).
- Update the live `playos-cloud/identity/.env` (secret file; operator applies the public
  values from the sprint/docs, including persistent `PLAYOS_WEB_SESSION_KEY`, real
  `ACME_EMAIL`, `PLAYOS_WEB_ORIGIN`/`KC_HOSTNAME`/ticket issuer = `auth.playos.dev`).
- Back up PostgreSQL, restart the stack, run `CONFIRM_PUBLIC_UPDATE=1
  ./scripts/update-public-origin.sh`, public smoke from off-LAN, browser registration/
  sign-in/`/activate`, and Ally `universe-*` public verification; then fill T7 close-out
  evidence and update STATUS/pins.
