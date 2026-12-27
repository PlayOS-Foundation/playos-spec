# Sprint 118 — Marketplace Storage Provisioning and Public VPS Deployment

**Goal:** Give the API-first marketplace a dedicated storage volume and deploy
[Sprint 117](Sprint-117.md)'s `marketplaced` on the existing Hetzner Cloud VPS at
`https://store.playos.dev`, with Keycloak publisher auth, a Postgres metadata database,
public HTTPS catalog/package delivery, backups, quotas and a verified publish/download
smoke path from outside the VPS.

**Primary outcome:** `https://store.playos.dev` serves `/healthz`, the store metadata and
a store-key-signed `catalog.json`; a package uploaded with `playos publish --store
https://store.playos.dev --token <t>` from an external machine appears in the catalog,
downloads byte-identically via its `url` and verifies with `playos pkg verify`; package
bytes live on a dedicated mounted Hetzner volume at `/srv/marketplace`; the existing
`auth.playos.dev` and cloud services are unaffected.

**Status:** 🟡 Specified (2026-12-27) — implementation not started.

**Sequencing:** After [Sprint 117](Sprint-117.md) (`marketplaced` image, env contract,
migrations, `playos publish --store <url> --token`) and builds on
[Sprint 103](Sprint-103.md)/[Sprint 109](Sprint-109.md) (VPS identity/cloud stack, done).
Gates [Sprint 24](Sprint-24.md) T9/T10 (default official store record and device E2E).
Touches `playos-cloud` (identity compose/Caddyfile/env/cloud-init/backup/realm apply +
docs), `playos-marketplace` (VPS deployment docs + any storage/ops scripts), `playos-spec`
(Result), `playos-memorymap` (STATUS/recipe). No image/rootfs/device change; the Ally
store client is S24.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-marketplace playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/sprints/Sprint-117.md` (service API/env/config contract),
`playos-spec/src/marketplace.md` (§11 hosting), `playos-spec/src/store-tooling.md`
(§6–§7 keys), `playos-cloud/docs/identity-vps-deploy.md`,
`playos-cloud/docs/cloud-services-selfhost.md`, `playos-cloud/AGENTS.md`,
`playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,.env.example}`,
`playos-cloud/identity/scripts/{init-cloud-db.sh,backup-postgres.sh,apply-realm.sh,lib.sh}`,
`playos-cloud/identity/deploy/hetzner-cloud-init.yaml`,
`playos-marketplace/{AGENTS.md,docs/selfhost.md}` and `playos-memorymap/STATUS.md`
(Ally/VPS notes).

### State of the world (condensed — verified 2026-12-27)

- **VPS facts:** Hetzner Cloud **CAX11** (aarch64, 2 vCPU, 3.7 GiB RAM, 2 GiB swap,
  38 GB root disk with ~29 GB free) at `2.31.11.15` (Ubuntu 24.04). `/srv` is **empty**;
  no extra volume is attached yet (`lsblk`: only `sda` 38.1 GB + EFI). The VPS runs the
  `playos-identity` Compose stack from `/opt/playos-cloud/identity`: `postgres`
  (postgres:16-alpine), `keycloak` (quay 26.1), `accountd`, `leaderboardd`,
  `achievementd`, `web`, `caddy` (caddy:2.8.4-alpine, ports 80/443, ACME TLS). Caddy's
  `proxy/Caddyfile` serves one site for `{$PROXY_DOMAIN}` = `auth.playos.dev` with
  `/api/*` → accountd, `/api/v1/leaderboards/*`, `/api/v1/achievements/*`, `/realms/*`,
  fallback `web`. UFW allows 22/80/443; Hetzner firewall allows 22/80/443.
- **Cloud-init** clones only `playos-cloud` → `/opt/playos-cloud` and
  `playos-foundation` → `/opt/playos-foundation`; `/opt/playos-marketplace` is **not**
  cloned on the VPS yet. `/opt/playos-cloud/identity/.env` (mode 600) holds the stack
  secrets; never print/commit it.
- **Postgres:** cluster user `keycloak`; databases `keycloak`, `playos_account`,
  `playos_leaderboards`, `playos_achievements`; `identity/scripts/init-cloud-db.sh
  <service>` creates role/DB `playos_<service>` from `PLAYOS_<SERVICE>_DB_PASSWORD`
  (idempotent, generic); `backup-postgres.sh` discovers cloud databases; restore is
  documented in `identity-vps-deploy.md` §8.
- **Keycloak:** realm `playos` at `https://auth.playos.dev`, roles `admin`, `player`,
  `publisher`, clients `playos-web` / `playos-device`; realm template lives in
  `playos-cloud/identity/realm/playos-realm.json` rendered with `render-realm.sh` and
  applied with `apply-realm.sh`; admin console/master realm are blocked publicly by Caddy.
  Sprint 117 adds the `playos-publisher` service-account client to that template; this
  sprint applies it and stores its secret in `.env`.
- **DNS:** GoDaddy manages `playos.dev`; `auth.playos.dev A 2.31.11.15` exists. There is
  **no `store.playos.dev` record yet** (check before adding; TTL 300/minimum). The VPS
  public IPv4 is `2.31.11.15` (verify with `curl https://api.ipify.org` from the VPS).
- **Storage/volume:** Hetzner Cloud **Volumes** are block devices attached to the server
  (same location, resizable online, appear as `/dev/disk/by-id/scsi-0HC_Volume_<id>`),
  formatted/mounted by the operator; they are billed separately (~€4–5/month for 100 GB
  at list price — confirm in the Hetzner console). A dedicated volume is required so
  package blobs never fill the 29 GB free root disk that also holds Postgres logs/DB and
  Docker images. `marketplaced` v1 uses filesystem storage (`PLAYOS_MARKETPLACE_DATA_DIR`,
  default `/srv/marketplace`); no MinIO/S3 in v1 (S117 storage interface allows a later
  S3/R2 driver or CDN without API change).
- **Service contracts from S117 (must match exactly):** env vars
  `PLAYOS_MARKETPLACE_DATA_DIR`, `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL`, `PLAYOS_MARKETPLACE_STORE_ID`,
  `PLAYOS_MARKETPLACE_STORE_NAME`, `PLAYOS_MARKETPLACE_STORE_KEY` or
  `PLAYOS_MARKETPLACE_STORE_KEY_FILE`, `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS`,
  `PLAYOS_MARKETPLACE_ISSUER`, `PLAYOS_MARKETPLACE_JWKS_URL`,
  `PLAYOS_MARKETPLACE_CLIENTS`, `PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES`,
  `DATABASE_URL`; endpoints `/healthz`, `/api/v1/marketplace/{store,catalog.json,apps/*,
  packages*,...}`, `/packages/<app_id>/<version>/<file>`; default store id `official`,
  name `PlayOS Store`; catalog URL `https://store.playos.dev/api/v1/marketplace/catalog.json`.
- **Public identity/cloud smoke:** `playos-cloud/identity/scripts/public-smoke.sh` and
  `scripts/run-tests.sh` cover the identity stack; re-run after Caddy/compose changes to
  prove no regression on `auth.playos.dev`.
- **Publisher signing state:** the only accepted package key for alpha is the S93 dev
  platform key (`playos-refdistro/keys/dev/manifest-key.pub` / `ac908bc7…`); the store
  key pair is generated for `store.playos.dev` and its **public** half becomes the default
  store record for S24-T9. Production publisher keys are future work (ADR).

**Sprint 120 landed before this sprint (2026-12-27).** Base Compose/Caddyfile/cloud-init
edits on its hardened patterns:
- Pins are already Keycloak `26.8.4`, Caddy `2.11.9-alpine`, Postgres `16.16-alpine3.24`;
  Compose uses `x-logging`, `x-hardening`, `cap_drop`, read-only rootfs/tmpfs, per-service
  limits and healthchecks. Add the same to `marketplaced` (no-new-privileges, cap_drop ALL,
  read-only + tmpfs, limits, logging, healthcheck) and keep the `default-hardening` anchor.
- Add the store site block importing `(playos_security_headers)` (`import
  playos_security_headers`) in `proxy/Caddyfile`; `test-public-config.sh`/`security-audit.sh`
  expect the snippet on public sites.
- `marketplaced` now runs as uid/gid `65532`: `chown -R 65532:65532 /srv/marketplace` and
  own `identity/marketplace/store-key.sec` by 65532 (mode 600); `restore-drill.sh` and
  `backup-postgres.sh` already include the store-key seed when present.
- The `playos-publisher` client is already created live from the template with
  `PUBLISHER_CLIENT_SECRET` in `.env` (S120 applied it to make drift clean); S118 should
  reuse/rotate it idempotently rather than creating a duplicate.
- `apply-hardening.sh`, `security-audit.sh`, `restore-drill.sh` and the header/backup
  changes are live on `/opt/playos-cloud`; pull before deploying. Keep Caddy `-Server`/
  header assertions in `public-smoke.sh` passing for `store.playos.dev` too.

### Gotchas that will cost hours

- **Never store package blobs on the root disk.** 38 GB total / ~29 GB free also holds
  Postgres, Docker images and logs. Attach a Hetzner volume, mount it at `/srv/marketplace`
  by UUID with `nofail`, verify `df`/`findmnt`, and prove packages are written only there.
- **Root filesystem is ext4 on `sda1`; do not resize/partition it.** Only add the new
  block device for `/srv/marketplace`; use `lsblk`/`blkid` to identify the volume
  (`/dev/disk/by-id/scsi-0HC_Volume_<id>`), format once (`mkfs.ext4 -L playos-marketplace`),
  add `/etc/fstab` `UUID=<uuid> /srv/marketplace ext4 defaults,noatime,nofail 0 2`.
- **Two Caddy site blocks, one Caddy container.** Caddy is already listening on 80/443 for
  `auth.playos.dev`; add a second site block for `{$MARKETPLACE_DOMAIN}` (default
  `store.playos.dev`) in `proxy/Caddyfile` and pass the env to the `caddy` service
  (`MARKETPLACE_DOMAIN`); do not start another reverse proxy or bind 80/443.
- **Compose network and build context.** `marketplaced` joins network
  `playos-identity` so Caddy reaches it as `marketplaced:8080`; Postgres is
  `postgres:5432`. The build context for the image is `../../playos-marketplace`
  (sibling `/opt/playos-marketplace` clone); ensure the clone exists and is updated before
  `docker compose build marketplaced`. Keep `name: playos-identity` and service names
  unchanged; add `marketplaced` to `caddy.depends_on` with `condition: service_healthy`.
- **Do not create the DB by hand.** Run `PLAYOS_MARKETPLACE_DB_PASSWORD=… bash
  identity/scripts/init-cloud-db.sh marketplace` (creates role/DB `playos_marketplace`);
  add `PLAYOS_MARKETPLACE_DB_PASSWORD` to `identity/.env` (never commit/print); configure
  `DATABASE_URL=postgres://playos_marketplace:<pw>@postgres:5432/playos_marketplace?sslmode=disable`.
  Put the env in `.env` on the VPS manually and in `.env.example` as placeholders only.
- **Keycloak apply and secrets.** Apply the realm template with `apply-realm.sh` (or the
  documented script) after S117's `playos-publisher` client lands; set the client secret
  in `identity/.env` and never echo it; tokens use issuer
  `https://auth.playos.dev/realms/playos` while `PLAYOS_MARKETPLACE_JWKS_URL` inside
  Compose uses `http://keycloak:8080/realms/playos/protocol/openid-connect/certs`; verify
  the token has `realm_access.roles` including `publisher` (service account client scope
  `roles`). Audit Caddy admin/master blocking stays in place.
- **Store key custody.** Generate the Ed25519 store key once (e.g. on the VPS with the
  `playos store keygen` helper or Python `playos_cli.ed25519`; keep the 32-byte seed in a
  root-owned file `chmod 600` referenced by `PLAYOS_MARKETPLACE_STORE_KEY_FILE`, or in
  `.env`); back up the seed offline and record only the public key/catalog URL in the
  spec/memorymap and later the device default store record; never commit the seed or print
  it; rotate = generate new key + republish/update default store record.
- **DNS/TLS order.** Add the GoDaddy `store.playos.dev A 2.31.11.15` record (TTL 300) and
  wait until `nslookup store.playos.dev 1.1.1.1` matches the VPS before relying on
  Let's Encrypt HTTP-01; Caddy will obtain the cert automatically once DNS is correct; 80/443
  are already allowed by UFW/Hetzner firewall. Do not test TLS from inside the VPS only —
  verify from an external host.
- **Do not break the existing stack.** Restarting `caddy`/`postgres` affects
  `auth.playos.dev`, account/leaderboards/achievements; take a Postgres backup first,
  change only additive compose/Caddy entries, validate compose config (`docker compose
  config -q`), then `docker compose up -d marketplaced caddy`; re-run `public-smoke.sh`
  and verify `auth.playos.dev` login/health plus one public registration or `/healthz`.
- **Backups/restore:** apply the same discipline as `backup-postgres.sh` (include
  `playos_marketplace`; verify a dump/restore), snapshot the Hetzner volume (daily
  schedule or documented manual snapshot) and verify a restore of a package file + DB row
  hash; store the store-key seed offline. Never delete packages to "clean space" without
  an explicit unpublish/retention procedure.
- **VPS is small (4 GB RAM/2 vCPU arm64).** Stream uploads/downloads to disk; set a
  container memory limit and keep timeouts sane; avoid pushing 200 MB+ packages through
  memory; watch disk usage (`df /srv/marketplace`) and add a simple usage check/monitor.
- **No secrets in git/logs.** `.env`, client secrets, store seed, bearer tokens must never
  be committed or pasted into chat/logs; redact commands/evidence. Package uploads are
  public content; no emails/passwords stored.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 118 — Marketplace Storage Provisioning and Public VPS Deployment.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-118.md (complete
runbook/decisions/gotchas) and Sprint-117.md. Also read playos-cloud/docs/{identity-vps-deploy,
cloud-services-selfhost}.md, playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,
.env.example,scripts/init-cloud-db.sh,scripts/backup-postgres.sh,scripts/apply-realm.sh},
playos-cloud/identity/deploy/hetzner-cloud-init.yaml, playos-marketplace/AGENTS.md and docs.
The VPS is 2.31.11.15 (Hetzner CAX11 aarch64, Ubuntu 24.04, /opt/playos-cloud/identity
stack with auth.playos.dev). Verify current state before changing anything.

WORK ISOLATED: deployment/ops changes belong in playos-cloud (compose/Caddy/env/cloud-init/
backup scripts/docs) and playos-marketplace (deploy docs/scripts + any service env fixes
needed for VPS); spec/memorymap only for close-out. Do not modify the device store client or
shell (Sprint 24).

DELIVERABLE: a dedicated Hetzner volume mounted at /srv/marketplace holding package blobs;
marketplaced deployed in the playos-identity stack with the playos_marketplace Postgres DB
and Keycloak playos-publisher client; Caddy TLS site https://store.playos.dev routing
/api/v1/marketplace/*, /packages/* and /healthz; public external-host smoke proving publish
-> signed catalog -> download -> verify (and auth/tamper rejections) with playos publish and
playos pkg verify; backups/restore + rollback documented and tested. Never commit or print
secrets.
```

---

## Decisions locked

1. **Dedicated storage:** attach a **100 GB Hetzner Cloud volume** (same location as the
   VPS; resizable online) formatted ext4, mounted at `/srv/marketplace` via `/etc/fstab`
   by UUID with `nofail`. Layout: `/srv/marketplace/packages` (published blobs + icons),
   `/srv/marketplace/tmp` (staging uploads, same filesystem for atomic rename),
   `/srv/marketplace/backups` (optional local staging for backups). Default max package
   upload 1 GiB; keep at least ~20% free; alert/monitor usage. No MinIO/S3 in v1;
   `PLAYOS_MARKETPLACE_DATA_DIR=/srv/marketplace`; a future R2/Hetzner Object Storage
   driver/CDN is a config/storage change behind the S117 interface and can be adopted if
   egress/scale requires.
2. **Public hostname and routes:** `store.playos.dev` (`A 2.31.11.15` in GoDaddy, TTL
   300) served by the existing Caddy with a second site block (env
   `MARKETPLACE_DOMAIN=store.playos.dev`): `/api/v1/marketplace/*` → `marketplaced:8080`,
   `/packages/*` → `marketplaced:8080`, `/healthz` → `marketplaced:8080`; ACME TLS via
   `{$ACME_EMAIL}`; the `auth.playos.dev` site and its routes stay unchanged. Public URL
   settings: `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL=https://store.playos.dev`,
   store id `official`, name `PlayOS Store`.
3. **Deployment topology:** add a `marketplaced` service to
   `playos-cloud/identity/docker-compose.yml` (build context `../../playos-marketplace`,
   Dockerfile from S117, env from `.env`, `depends_on` postgres healthy, mount
   `/srv/marketplace:/srv/marketplace`, network `playos-identity`, healthcheck `/healthz`,
   restart `unless-stopped`, modest memory limit), add `/opt/playos-marketplace` clone to
   `hetzner-cloud-init.yaml` and the deploy runbook; no new reverse proxy, no exposed
   Postgres/8080 ports.
4. **Postgres and key management:** create `playos_marketplace` via
   `identity/scripts/init-cloud-db.sh marketplace`; set `PLAYOS_MARKETPLACE_DB_PASSWORD`
   in `identity/.env`; run S117 migrations; include the DB in `backup-postgres.sh` and
   verify restore. Generate the Ed25519 **store key** on the VPS into a root-only file
   (0600) and reference it via `PLAYOS_MARKETPLACE_STORE_KEY_FILE`; expose only the public
   key via `/api/v1/marketplace/store`; back the seed up offline. Alpha package signer
   allowlist remains the S93 dev platform key (`PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS`);
   production publisher keys are future ADR work.
5. **Keycloak:** apply S117's realm template with client `playos-publisher` (confidential
   service account, `publisher` role, `roles` scope), keep its secret in `identity/.env`
   only; a publisher can also use an existing client token carrying the `publisher` realm
   role; document how an operator grants/un-grants `publisher` and how to fetch a token
   without printing secrets; verify the public admin/master blocks remain in force.
6. **Backups/operations:** daily Postgres dump (incl. `playos_marketplace`), daily Hetzner
   volume snapshot (document console/API/cost; at minimum a documented manual snapshot
   before deploys and retention policy), offline copy of the store-key seed; documented
   unpublish/retention/GC policy; rollout/rollback = git pull + `docker compose build
   marketplaced` + `up -d marketplaced caddy` with the volume untouched; `public-smoke.sh`
   and marketplace smoke after every deploy.
7. **Verification scope:** public smoke runs from this workstation (outside the VPS) over
   HTTPS; evidence includes URLs, token scope without the token, catalog signature
   verification, SHA-256 matches for upload vs download, DF/mount proof, backup/restore
   proof and service health of `auth.playos.dev`. Device download/install E2E is
   S24-T10.

---

## Design

### Volume provisioning (operator runbook, executed in this sprint)

```sh
# 1. Hetzner: create a 100 GB volume in the same location as the CAX11 server, attach it
#    (Console: Volumes -> Create Volume -> same location -> attach to the PlayOS server;
#     or `hcloud volume create --name playos-marketplace --size 100 --location <loc>
#     && hcloud volume attach playos-marketplace --server <server>`).
# 2. On the VPS (ssh root@2.31.11.15):
lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT
ls -l /dev/disk/by-id/scsi-0HC_Volume_*         # identify the attached volume device
mkfs.ext4 -L playos-marketplace /dev/disk/by-id/scsi-0HC_Volume_<ID>
mkdir -p /srv/marketplace
UUID=$(blkid -s UUID -o value /dev/disk/by-id/scsi-0HC_Volume_<ID>)
echo "UUID=$UUID /srv/marketplace ext4 defaults,noatime,nofail 0 2" >> /etc/fstab
mount -a && findmnt /srv/marketplace
mkdir -p /srv/marketplace/{packages,tmp,backups}
chown root:root /srv/marketplace && chmod 755 /srv/marketplace
```

Record `lsblk`, `df -h /srv/marketplace`, and free-space before/after in the Result.
Resize later: Hetzner volume resize → `resize2fs /dev/disk/by-id/scsi-0HC_Volume_<ID>`
(online). Package accounting: `du -sh /srv/marketplace/packages`; keep 100 GB ≈ ~100
packages at 1 GiB max or several hundred typical 50–300 MB games; alert at 80% usage.

### Compose/Caddy/env changes (`playos-cloud/identity`)

- `docker-compose.yml` (additive):
  ```yaml
  marketplaced:
    build:
      context: ../../playos-marketplace
      dockerfile: Dockerfile
    restart: unless-stopped
    depends_on:
      postgres:
        condition: service_healthy
    environment:
      DATABASE_URL: postgres://playos_marketplace:${PLAYOS_MARKETPLACE_DB_PASSWORD:?set PLAYOS_MARKETPLACE_DB_PASSWORD in identity/.env}@postgres:5432/playos_marketplace?sslmode=disable
      PLAYOS_MARKETPLACE_DATA_DIR: /srv/marketplace
      PLAYOS_MARKETPLACE_PUBLIC_BASE_URL: ${PLAYOS_MARKETPLACE_PUBLIC_BASE_URL:-https://store.playos.dev}
      PLAYOS_MARKETPLACE_STORE_ID: ${PLAYOS_MARKETPLACE_STORE_ID:-official}
      PLAYOS_MARKETPLACE_STORE_NAME: ${PLAYOS_MARKETPLACE_STORE_NAME:-PlayOS Store}
      PLAYOS_MARKETPLACE_STORE_KEY_FILE: ${PLAYOS_MARKETPLACE_STORE_KEY_FILE:-/run/secrets/store-key.sec}
      PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS: ${PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS:-ac908bc7d69f3a582c2f62c54b231a9ff2b9814983af3355cffc11473e0cc05d}
      PLAYOS_MARKETPLACE_ISSUER: ${PLAYOS_MARKETPLACE_ISSUER:-https://auth.playos.dev/realms/playos}
      PLAYOS_MARKETPLACE_JWKS_URL: ${PLAYOS_MARKETPLACE_JWKS_URL:-http://keycloak:8080/realms/playos/protocol/openid-connect/certs}
      PLAYOS_MARKETPLACE_CLIENTS: ${PLAYOS_MARKETPLACE_CLIENTS:-playos-web,playos-publisher}
      PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES: ${PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES:-1073741824}
      PLAYOS_TRUST_FORWARDED: "1"
      PLAYOS_HTTP_ADDR: ":8080"
    volumes:
      - /srv/marketplace:/srv/marketplace
      - ${PLAYOS_MARKETPLACE_STORE_KEY_PATH:-./marketplace/store-key.sec}:/run/secrets/store-key.sec:ro
    expose: ["8080"]
    healthcheck:
      test: ["CMD-SHELL", "wget -q -O - http://127.0.0.1:8080/healthz || exit 1"]
      interval: 5s
      timeout: 3s
      retries: 20
    networks: [identity]
  ```
  Key file path/secret file mount is chosen so the seed is not in `.env`; `marketplace/`
  is root-only (`0700`) on the VPS and gitignored. Caddy `depends_on` includes
  `marketplaced: condition: service_healthy`; Caddy env gets `MARKETPLACE_DOMAIN`.
- `proxy/Caddyfile` adds:
  ```caddy
  {$MARKETPLACE_DOMAIN:store.playos.dev} {
      encode zstd gzip
      handle /api/v1/marketplace/* { reverse_proxy marketplaced:8080 }
      handle /packages/* { reverse_proxy marketplaced:8080 }
      handle /healthz { reverse_proxy marketplaced:8080 }
      handle { respond "Not Found" 404 }
      tls {$ACME_EMAIL}
  }
  ```
- `.env.example` adds placeholders/comments for `MARKETPLACE_DOMAIN`,
  `PLAYOS_MARKETPLACE_DB_PASSWORD`, `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL`,
  `PLAYOS_MARKETPLACE_STORE_KEY_FILE`/path, `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS`,
  `PLAYOS_MARKETPLACE_ISSUER/JWKS_URL/CLIENTS`; no real values. `identity/.env` on the VPS
  gets real values (mode 600), never committed.
- `deploy/hetzner-cloud-init.yaml` clones `playos-marketplace` to
  `/opt/playos-marketplace` and documents volume mount `/srv/marketplace` (the volume is
  attached separately); `docs/identity-vps-deploy.md` gains a "Marketplace" section;
  `playos-marketplace/docs/vps-deploy.md` holds the full storage/DNS/backup/rollback
  runbook including sizing and cost notes.

### Publisher token and smoke sequence (external host)

```sh
# Token (never commit/print): Keycloak service account playos-publisher client_credentials
TOKEN=$(curl -s -d grant_type=client_credentials \
  -d client_id=playos-publisher \
  --data-urlencode client_secret="$PUBLISHER_CLIENT_SECRET" \
  https://auth.playos.dev/realms/playos/protocol/openid-connect/token | jq -r .access_token)
export PLAYOS_SDK=/path/to/playos-tools/sdk
"$PLAYOS_SDK/bin/playos" pkg package /tmp/sample-game /tmp/sample-game.gpk --key <allowed-key-sec> --json
"$PLAYOS_SDK/bin/playos" publish --store https://store.playos.dev --token "$TOKEN" \
  /tmp/sample-game.gpk --json
curl -fsS https://store.playos.dev/api/v1/marketplace/catalog.json > /tmp/catalog.json
curl -fsS https://store.playos.dev/api/v1/marketplace/store
# download item url from catalog, verify sha256 + `playos pkg verify --key <pub>`
# negatives: no token -> 401; player token -> 403; tampered .gpk -> 422; oversized -> 413
```

Verify the catalog signature with the S93/Go verifier (or a small host script using
`playos_cli.store`; `playos store verify` works on a directory layout, so either mirror or
use the S117 test helper) and record the store public key, catalog `generated_at`, item
`sha256`/`size`, and a `playos pkg verify` pass on the downloaded file.

### Backups and rollback

- Postgres: ensure `backup-postgres.sh` includes `playos_marketplace`; run a dump to a
  known path, restore it into a scratch DB or verify row counts/hash, delete scratch;
  document restore commands (analogous to `identity-vps-deploy.md` §8).
- Volume: take a Hetzner volume snapshot before deploy and on a schedule/console policy;
  verify listing and (if feasible) restore to a test volume or document the restore
  procedure clearly; package blobs are also re-uploadable by publishers but not
  guaranteed, so snapshots + DB dump are both required.
- Store key: offline backup of the seed file (and permissions/ownership); never in git.
- Rollback: `git checkout <prev>` in `/opt/playos-cloud` / `/opt/playos-marketplace`,
  `docker compose build marketplaced && docker compose up -d marketplaced caddy`; volume
  and DB untouched; catalog is regenerated from DB on startup/publish; verify health and
  smoke.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `identity/docker-compose.yml` (`marketplaced` service, caddy depends/env, volume mounts), `identity/proxy/Caddyfile` (`store.playos.dev` site), `identity/.env.example`, `identity/scripts/backup-postgres.sh`/realm apply/docs, `identity/deploy/hetzner-cloud-init.yaml`, `docs/identity-vps-deploy.md` + `docs/cloud-services-selfhost.md` marketplace section. |
| `playos-marketplace` | `docs/vps-deploy.md` (volume provisioning/sizing/DNS/backups/rollback/quotas/cost), any deploy helper scripts and small service config fixes needed for VPS (no API change), ensure Dockerfile builds on arm64. |
| `playos-spec` | Sprint 118 status/Result; `marketplace.md` official-store hosting note if needed. |
| `playos-memorymap` | STATUS (VPS/marketplace state, parked), recipe/gotcha updates for volume/Caddy/marketplace deploy. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S118-T1 | Provision the dedicated Hetzner volume (100 GB), format/mount `/srv/marketplace` by UUID, create `packages/`/`tmp/`/`backups/`, verify persistence/space; document sizing/quotas/cost | `playos-marketplace` (docs + host ops) | not started |
| S118-T2 | Add `marketplaced` to identity Compose + Caddy `store.playos.dev` block + env/cloud-init/Keycloak client apply + `playos_marketplace` DB via `init-cloud-db.sh`; generate/store store key; build and start healthy | `playos-cloud`, `playos-marketplace` | not started |
| S118-T3 | DNS `store.playos.dev A 2.31.11.15`, wait propagation, verify TLS/public routes from an external host; confirm `auth.playos.dev` and cloud services unaffected (`public-smoke.sh`) | `playos-cloud` (docs + ops) | not started |
| S118-T4 | Public publish/download E2E: obtain publisher token, package/upload/publish via `playos publish --store https://store.playos.dev`, verify signed catalog (store key), download and `playos pkg verify`, negatives (401/403/422/413), unpublish; record evidence | `playos-marketplace`, `playos-tools` (ops) | not started |
| S118-T5 | Backups/operations: extend/verify Postgres backup incl. `playos_marketplace` + restore drill, volume snapshot/restore procedure + offline store-key backup, usage/quota/monitoring and rollback runbook | `playos-cloud`, `playos-marketplace` | not started |
| S118-T6 | Close-out: Result write-up, roadmap/SUMMARY/STATUS/pins, deploy runbook finalised | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. A dedicated Hetzner volume is attached to the VPS, mounted at `/srv/marketplace`
   (ext4 by UUID, `nofail`), survives a reboot/remount check, and holds all package blobs
   (`df`/`findmnt`/`du` evidence); root disk usage did not grow by package bytes; sizing,
   max upload/quotas, growth/resize and cost notes are documented.
2. `https://store.playos.dev` resolves to `2.31.11.15` from the public internet, serves
   valid TLS via Caddy, returns `200` on `/healthz`, `/api/v1/marketplace/store` (public
   store key/catalog URL) and `/api/v1/marketplace/catalog.json`; `auth.playos.dev`,
   Keycloak login/admin blocking and account/leaderboard/achievement health are unchanged.
3. `playos_marketplace` DB/role exists via `init-cloud-db.sh marketplace`; migrations ran;
   `marketplaced` runs healthy in the `playos-identity` Compose stack with the data volume
   mounted; Keycloak has the `playos-publisher` client/role workflow applied and operator
   docs describe granting `publisher`.
4. From outside the VPS: a publisher token uploads/publishes a dev-key-signed `.gpk` via
   `playos publish --store https://store.playos.dev --token …`; the catalog contains the
   item and its signature verifies with the store public key; downloading the catalog URL
   returns a file byte-identical to the upload (`sha256`/`size` match) that passes
   `playos pkg verify`; publish/unpublish state changes the catalog; no token → 401,
   non-publisher → 403, tampered package → 422, oversized → 413.
5. Postgres backup includes `playos_marketplace` and a restore drill succeeds; volume
   snapshot/restore procedure and offline store-key seed backup are documented and
   verified; rollback runbook restores a previous `marketplaced` without touching the
   volume or DB.
6. Self-host/VPS runbook (`playos-marketplace/docs/vps-deploy.md` + `playos-cloud` docs)
   is complete (exact commands/env, no secrets committed); Result records URLs, hashes,
   commands, `df`/mount/backup evidence and parked checks.

---

## Test Strategy

- **Host/static:** `go test ./...`/`go vet` (S117), `playos-tools` tests + checker,
  `bash -n` on changed scripts, `playos-cloud/identity/scripts/run-tests.sh` and
  `public-smoke.sh` after compose/Caddy changes, `docker compose config -q` on the VPS,
  YAML/JSON validation of `.env.example`/Caddyfile (Caddy container `caddy validate`).
- **VPS deployment:** volume attach/mkfs/mount/remount + `df` before/after; compose
  build/up health; Postgres DB creation/migrations; Keycloak realm apply + token scope
  check (no secret echoed); DNS/TLS from external host; publish/catalog/download/verify
  and negative matrix from an external host; unpublish; backup/restore drill; snapshot
  verification; rollback rehearsal if practical.
- **Device:** none in S118; S24-T10 (device store client) consumes the hosted store and
  proves on-Ally download/install/update/uninstall/tamper rejection.
- **Unverified/parked:** real-volume destructive restore (if only documented due to cost),
  HA/multi-node/scale and production signing keys are out of scope; record explicitly.

---

## Risks

| Risk | Mitigation |
|---|---|
| Root disk fills with packages/DB/logs | Dedicated 100 GB volume at `/srv/marketplace`, package cap, space check, usage monitor, snapshot policy |
| Volume loss or accidental deletion | Hetzner volume snapshots/backups, Postgres dumps, documented restore drill, publishers can re-upload |
| Store signing seed leak or loss | File-only 0600 secret, offline backup, never logged/committed; rotation documented (new store key + default record update) |
| DNS/TLS misconfiguration breaks auth or marketplace | Separate Caddy site block, add DNS first, validate from external host, keep auth site block untouched, re-run public smoke |
| Compose/Caddy change takes down `auth.playos.dev` | Additive changes only, backup Postgres first, `docker compose config -q`, staged `up -d marketplaced caddy`, smoke + rollback commands |
| Small CAX11 (4 GB RAM/2 vCPU) | Streaming uploads/downloads, memory limits, no MinIO overhead, disk streaming, monitor |
| Alpha package signing key shared (dev platform key) | Explicitly documented alpha limitation; allowed-pubkey env configurable; production publisher-key ADR before external onboarding |
| Secrets/tokens leaked in evidence | Redact tokens/client secrets/seed in commands/logs/Result; never commit `.env`; file permissions 600 |
| Single VPS failure takes marketplace offline | Catalog/packages remain CDN-cacheable/mirrorable via static URLs later; backups/restore; future R2/CDN option documented |

---

## Result

**Closed:** _pending_ — fill at close-out with volume/mount evidence, public URLs, store
public key and catalog/signature verification, publish/download smoke outputs (redacted),
backup/restore proof, commits/pins and parked checks.
