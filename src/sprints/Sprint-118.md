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

**Status:** ✅ Done (2026-12-27; live VPS + external publish/download smoke verified).

**Readiness:** Reviewed and patched 2026-12-27 against the post-Sprint-120 `playos-cloud`
stack, the live VPS (read-only) and the `playos-marketplace` S117 code. S120 landed
before this sprint; its hardening/headers/restic/publisher-client work is already on
`main` and live, and this sprint must build on it (see the pre-landed notes below).

**Sequencing:** After [Sprint 117](Sprint-117.md) (`marketplaced` image, env contract,
migrations, `playos publish --store <url> --token`), [Sprint 103](Sprint-103.md)/
[Sprint 109](Sprint-109.md) (VPS identity/cloud stack, done) and [Sprint 120](Sprint-120.md)
(VPS/Keycloak hardening, done). Gates [Sprint 24](Sprint-24.md) T9/T10 (default official
store record and device E2E). Touches `playos-cloud` (identity compose/Caddyfile/env/
cloud-init/backup/scripts/tests/CI/docs), `playos-marketplace` (VPS deployment docs),
`playos-tools` (docs status only), `playos-spec` (Result), `playos-memorymap` (STATUS/
recipe/gotcha). No image/rootfs/device change; the Ally store client is S24.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-marketplace playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
ssh -o BatchMode=yes root@2.31.11.15 '
  hostname; uname -r; . /etc/os-release; echo "$PRETTY_NAME";
  lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT; findmnt /srv/marketplace || true; ls -la /srv;
  git -C /opt/playos-cloud log --oneline -1; test -d /opt/playos-marketplace && echo marketplace-cloned || echo no-marketplace-clone;
  grep -oE "^(PLAYOS_MARKETPLACE|MARKETPLACE|PUBLISHER)[A-Z0-9_]*=" /opt/playos-cloud/identity/.env | sort;
  docker ps --format "{{.Names}} {{.Image}} {{.Status}}"'
getent hosts store.playos.dev || echo no-store-dns
```

Read-only: never print `.env` values, tokens or seeds.

Then read, in this order:
`playos-spec/src/sprints/Sprint-117.md` (service API/env/config contract),
`playos-spec/src/sprints/Sprint-120.md` (pre-landed hardening/headers/backups/automation),
`playos-spec/src/marketplace.md` (§11 hosting), `playos-spec/src/store-tooling.md`
(§6–§7 keys), `playos-spec/src/store-client.md` (S24 consumer),
`playos-cloud/docs/{security-hardening,identity-vps-deploy,cloud-services-selfhost}.md`,
`playos-cloud/AGENTS.md`,
`playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,.env.example,versions.lock}`,
`playos-cloud/identity/scripts/{init-cloud-db.sh,backup-postgres.sh,restore-drill.sh,security-audit.sh,test-public-config.sh,test-public-local.sh,apply-secrets.sh,lib.sh}`,
`playos-cloud/identity/deploy/hetzner-cloud-init.yaml`,
`playos-cloud/identity/postgres/init/02-cloud-service-dbs.sh`,
`playos-cloud/.github/workflows/identity.yml`,
`playos-marketplace/{AGENTS.md,Dockerfile,docs/selfhost.md,internal/config/config.go,internal/storage/storage.go}`,
`playos-tools/docs/{packaging,sdk}.md`,
`playos-memorymap/STATUS.md` (VPS/backup/hardening notes).

### State of the world (condensed — re-verified 2026-12-27 after Sprint 120)

- **VPS:** Hetzner Cloud **CAX11** (aarch64, 2 vCPU, 3.7 GiB RAM, 2 GiB swap, 38 GB
  root disk ~29 GB free) at `2.31.11.15`, hostname `playos-auth-01`, **Ubuntu 26.04.1**,
  kernel **`7.0.0-56-generic`** (rebooted/no pending reboot). `/srv` is **empty** and
  `lsblk` shows only `sda` (38.1G root + EFI) — **no marketplace volume is attached yet**
  and there is **no `store.playos.dev` DNS record yet** (both confirmed 2026-12-27).
  `/opt/playos-marketplace` is **not cloned on the VPS yet**.
- **Live stack (`/opt/playos-cloud` at `0d3f31b`, S120):** `playos-identity` Compose
  with **Keycloak `26.8.4`**, **Caddy `2.11.9-alpine`**, **Postgres `16.16-alpine3.24`**,
  `accountd`, `leaderboardd`, `achievementd`, `web`, `caddy`, plus `keycloak-tools`
  profile; all hardened (S120): `x-logging`/`x-hardening` anchors,
  `no-new-privileges`, `cap_drop: ALL` (+ Postgres entrypoint caps / Caddy
  `NET_BIND_SERVICE`), read-only rootfs+tmpfs (Keycloak writable-rootfs exception),
  limits, healthchecks. Go images run uid/gid **65532**; `playos-marketplace/Dockerfile`
  is already non-root `USER 65532:65532`. Caddy serves `{$PROXY_DOMAIN}` =
  `auth.playos.dev` using the `(playos_security_headers)` snippet (HSTS/nosniff/XFO/
  no-referrer/Permissions-Policy, `-Server`); `/admin` + `/realms/master` are 404;
  Keycloak is loopback-only; SSH is key-only; UFW v4+v6 22/80/443.
- **Keycloak:** realm `playos` at `https://auth.playos.dev`, drift clean, `playos-web`,
  `playos-device`, `playos-accountd`, and **`playos-publisher` already exist** — S120
  created `playos-publisher` from the template and mapped realm role `publisher`;
  **`PUBLISHER_CLIENT_SECRET` is already in `/opt/playos-cloud/identity/.env`**
  (mode 600). Automation admin uses `playos-automation` (`KC_AUTOMATION_*`); scripts
  must not run `apply-realm.sh`/`FORCE_REALM_IMPORT` on the live realm. `apply-secrets.sh`
  is idempotent and creates/updates `playos-publisher` from the template if missing.
  Master admin has `CONFIGURE_TOTP` pending operator enrollment.
- **Postgres/backups:** cluster user `keycloak`; databases `keycloak`, `playos_account`,
  `playos_leaderboards`, `playos_achievements` (no `playos_marketplace` yet).
  `identity/scripts/init-cloud-db.sh <service>` creates role/DB `playos_<service>` from
  `PLAYOS_<SERVICE>_DB_PASSWORD` (generic, idempotent); the fresh-volume hook
  `postgres/init/02-cloud-service-dbs.sh` also discovers any `PLAYOS_*_DB_PASSWORD`
  passed to the `postgres` service (so `marketplaced`'s password must be added to the
  postgres service env for new clusters). `backup-postgres.sh` (S120) writes local SQL
  dumps for all `playos_%` DBs (so `playos_marketplace` is included automatically once it
  exists) and records an encrypted restic snapshot of those dumps + `identity/.env` +
  **`identity/marketplace/store-key.sec` if present** (local encrypted repo by default;
  offsite repository unset). `restore-drill.sh` restores the latest snapshot into a
  throwaway Postgres container and verifies every dump; the restore marker is fresh.
  `security-audit.sh` full run: 99 ok / 0 failures / 4 warnings (TOTP/SMTP/offsite/
  Keycloak rootfs exception).
- **S117 marketplace code/config:** `marketplaced` config defaults:
  `PLAYOS_MARKETPLACE_DATA_DIR=/srv/marketplace`, `_PUBLIC_BASE_URL=http://localhost:8080`
  (set to `https://store.playos.dev`), `_STORE_ID=official`,
  `_STORE_NAME=PlayOS Store`, `_STORE_KEY` or `_STORE_KEY_FILE` (64-hex/base64 32-byte
  Ed25519 seed; file mode 0600), `_ALLOWED_PUBKEYS` default S93 dev key
  `ac908bc7d69f3a582c2f62c54b231a9ff2b9814983af3355cffc11473e0cc05d`,
  `_ISSUER=https://auth.playos.dev/realms/playos`,
  `_JWKS_URL=http://keycloak:8080/realms/playos/protocol/openid-connect/certs`,
  `_CLIENTS=playos-web,playos-publisher`, `_MAX_UPLOAD_BYTES=1073741824` (1 GiB),
  `_MAX_API_VERSION=1`, `_ARCHITECTURES=x86_64` (PlayOS devices are x86_64 even though
  the VPS is arm64 — keep `x86_64`). Storage writes only under `<data>/tmp/` and
  `<data>/packages/<app_id>/<version>/` (`internal/storage`), so read-only rootfs +
  tmpfs `/tmp` is safe. Healthcheck uses busybox `wget` (present in the Alpine image).
  APIs: `GET /healthz`, `/api/v1/marketplace/store`, `/api/v1/marketplace/catalog.json`,
  `/api/v1/marketplace/apps/{id}`, `/api/v1/marketplace/packages*`,
  `/packages/<app_id>/<version>/<file>` (GET/HEAD/Range/ETag), publisher upload
  `POST /api/v1/marketplace/packages` (multipart `file`), `.../publish`, `.../unpublish`.
  `cmd/marketplaced` runs embedded migrations on start (`-migrate` runs them and exits).
  `playos-marketplace/docs/vps-deploy.md` does not exist yet — this sprint creates it.
- **Store key generation:** `playos-tools` has `sdk/bin/playos` and
  `playos_cli.store.store_keygen` (`playos store keygen <dir> --json` writes
  `store.key.sec` (0600 hex seed) + `store.key.pub` raw 32 bytes and prints
  `public_key_b64`/`public_key_fingerprint`). The seed is a 32-byte hex value accepted by
  `marketplaced` `keys.LoadSeedFile`. The VPS does not clone `playos-tools`; generate on
  the workstation and transfer only the seed file via stdin/scp (never print it). The S93
  dev package-signing key is `playos-refdistro/keys/dev/manifest-key.sec` (public key
  matches the allowlist above). Store public key must be recorded for S24-T9.
- **Pre-landed S120 integration requirements (do these in this sprint):**
  - Add `marketplaced` to `identity/docker-compose.yml` with
    `<<: *default-hardening`, `cap_drop: [ALL]`, `read_only: true`, `tmpfs: [/tmp]`,
    `mem_limit: 512m`, `cpus: 0.5`, `pids_limit: 256`, `depends_on postgres healthy`,
    `expose: ["8080"]`, healthcheck, `networks: [identity]`. The image's `USER
    65532:65532` provides non-root; do not run as root.
  - Add `PLAYOS_MARKETPLACE_DB_PASSWORD: ${PLAYOS_MARKETPLACE_DB_PASSWORD:-}` to the
    **postgres** service environment too (fresh-volume hook creates `playos_marketplace`).
  - Add `marketplaced: condition: service_healthy` to `caddy.depends_on` and
    `MARKETPLACE_DOMAIN: ${MARKETPLACE_DOMAIN:-store.playos.dev}` to caddy env.
  - Add the store Caddy site block `{$MARKETPLACE_DOMAIN:store.playos.dev}` with
    **`import playos_security_headers`**; preserve the auth site and `/admin` +
    `/realms/master` blocking. Update `test-public-config.sh` (two public site blocks,
    both importing the snippet) and `security-audit.sh` static/full (store headers/health
    checks when configured; mount/space checks).
  - The `PLAYOS_MARKETPLACE_DB_PASSWORD` required interpolation means every Compose
    consumer must get it before adding the service: add a placeholder to
    `.env.example`, to `.github/workflows/identity.yml`'s test env, and to
    `identity/scripts/test-public-local.sh`'s `$TMP/env`; also replace
    `context: ../../playos-marketplace` with the sibling repo path in
    `test-public-local.sh` compose copy (and keep `test-public-local.sh` passing).
  - `marketplaced` writes `/srv/marketplace`; `chown -R 65532:65532 /srv/marketplace`
    (dirs 755) and own `identity/marketplace/store-key.sec` by `65532:65532` mode `600`
    (directory `identity/marketplace` root `700`). `backup-postgres.sh` already picks up
    `identity/marketplace/store-key.sec` (or `PLAYOS_MARKETPLACE_STORE_KEY_PATH`).
  - Do not recreate `playos-publisher` or run `apply-realm.sh`; reuse the existing
    client/secret and verify/deploy idempotently via `apply-secrets.sh`.
- **Existing public smoke:** `identity/scripts/public-smoke.sh` now asserts the S120
  headers, suppressed `Server`, Keycloak CSP and `/admin` + `/realms/master` 404s; keep it
  green for `auth.playos.dev` and add equivalent checks for `store.playos.dev`
  (new `identity/scripts/marketplace-smoke.sh` or `security-audit.sh` store section).
- **Docs to update:** `playos-cloud/docs/identity-vps-deploy.md` (Marketplace section,
  SMTP-off note, volume/DNS/backup commands), `docs/cloud-services-selfhost.md`,
  `docs/security-hardening.md` (store site snippet/ownership note), `AGENTS.md`,
  `playos-marketplace/docs/vps-deploy.md` (new) and `docs/selfhost.md` (link/runbook),
  `playos-tools/docs/sdk.md` line ~206 (VPS deploy status after S118),
  `.env.example` marketplace placeholders.

### Gotchas that will cost hours

- **Never store package blobs on the root disk.** 38 GB total / ~29 GB free also holds
  Postgres, Docker images and logs. Attach a Hetzner volume, mount it at `/srv/marketplace`
  by UUID with `nofail`, verify `df`/`findmnt`, prove packages are written only there.
  **`nofail` trap:** if the volume fails to mount, `/srv/marketplace` already exists on the
  root filesystem and Docker's bind mount would silently write packages to the root disk.
  Add a mountpoint guard (`findmnt` check in deploy runbook + `security-audit.sh`, and an
  operator preflight before starting `marketplaced`); the audit must fail if
  `/srv/marketplace` is not a separate mount or usage is >80%.
- **Root filesystem is ext4 on `sda1`; do not resize/partition it.** Only add the new
  block device for `/srv/marketplace`; use `lsblk`/`blkid` to identify the volume
  (`/dev/disk/by-id/scsi-0HC_Volume_<id>`), format once (`mkfs.ext4 -L playos-marketplace`),
  add `/etc/fstab` `UUID=<uuid> /srv/marketplace ext4 defaults,noatime,nofail 0 2`.
  Create dirs and **`chown -R 65532:65532 /srv/marketplace`** (the service is non-root).
- **Two Caddy site blocks, one Caddy container.** Caddy is already listening on 80/443 for
  `auth.playos.dev`; add a second site block for `{$MARKETPLACE_DOMAIN}` (default
  `store.playos.dev`) in `proxy/Caddyfile`, import `(playos_security_headers)`, and pass
  `MARKETPLACE_DOMAIN` to caddy; do not start another proxy or bind 80/443. Keep the
  `auth.playos.dev` block untouched and keep `/admin` + `/realms/master` blocked.
- **Compose network and build context.** `marketplaced` joins network `playos-identity` so
  Caddy reaches it as `marketplaced:8080`; Postgres is `postgres:5432`. Build context is
  `../../playos-marketplace` (sibling `/opt/playos-marketplace` clone); existing VPS needs
  a manual `git clone https://github.com/PlayOS-Foundation/playos-marketplace.git
  /opt/playos-marketplace` plus the cloud-init clone entry. Keep `name: playos-identity`
  and service names unchanged.
- **Required env interpolation breaks every Compose command if missing.** Adding
  `DATABASE_URL: …${PLAYOS_MARKETPLACE_DB_PASSWORD:?…}` makes `docker compose config/ps/exec`
  fail until `.env`, CI's test env and `test-public-local.sh` provide the password. Set
  the VPS `.env` BEFORE pulling/starting the new compose (`printf 'PLAYOS_MARKETPLACE_DB_PASSWORD=%s\n' ...`
  appended silently; never print it), and add `PLAYOS_MARKETPLACE_DB_PASSWORD` to
  `.github/workflows/identity.yml` and `test-public-local.sh` env. Add the same variable to
  the `postgres` service env for fresh-volume init.
- **Do not create the DB by hand.** On the live VPS run `PLAYOS_MARKETPLACE_DB_PASSWORD=…`
  from `.env` via `./scripts/init-cloud-db.sh marketplace` (creates role/DB
  `playos_marketplace`, idempotent); on fresh clusters `02-cloud-service-dbs.sh` creates it
  from the passed env. Configure
  `DATABASE_URL=postgres://playos_marketplace:<pw>@postgres:5432/playos_marketplace?sslmode=disable`.
  Never commit/print the password; `.env.example` has placeholders only.
- **Keycloak is already hardened/applied.** Do NOT run `apply-realm.sh` or
  `FORCE_REALM_IMPORT=1` on the live realm (destroys users). `playos-publisher` +
  `PUBLISHER_CLIENT_SECRET` already exist from S120; verify `playos-publisher` and
  `publisher` role via automation token; if missing/rotated run `apply-secrets.sh`
  (non-destructive, creates from template if needed). Tokens use issuer
  `https://auth.playos.dev/realms/playos` while `PLAYOS_MARKETPLACE_JWKS_URL` inside
  Compose is `http://keycloak:8080/realms/playos/protocol/openid-connect/certs`; verify
  token `azp=playos-publisher`/realm role `publisher` without printing the token.
- **Store key custody and ownership.** Generate with the S117 tooling on a trusted
  workstation (`playos store keygen <dir> --json`), transfer only the seed file to
  `/opt/playos-cloud/identity/marketplace/store-key.sec` via stdin/scp (never `cat` it),
  `chmod 600`, `chown 65532:65532` (directory root 700). The S120 restic backup snapshot
  picks this path up automatically; run `backup-postgres.sh` after creating it and verify
  `restore-drill.sh`. Never commit/print the seed; record only the public key
  (`public_key_b64`/fingerprint) and catalog URL; rotate = new key + republish + update
  S24 default store record.
- **DNS/TLS order.** Add GoDaddy `store.playos.dev A 2.31.11.15` (TTL 300) and wait until
  public DNS (`dig/nslookup @1.1.1.1` and `getent hosts`) matches before relying on
  Let's Encrypt HTTP-01; Caddy obtains the cert automatically; 80/443 are already allowed
  by UFW/Hetzner firewall. Verify TLS/headers from an external host, not from inside the
  VPS only.
- **Do not break the existing stack.** Restarting `caddy`/`postgres` affects
  `auth.playos.dev`, account/leaderboards/achievements; take a Postgres backup first,
  change only additive compose/Caddy entries, validate `docker compose --env-file
  versions.lock --env-file .env config -q` and `caddy validate`, then stage
  `docker compose up -d marketplaced caddy`; re-run `public-smoke.sh` plus a
  `auth.playos.dev` login/health check and the full `security-audit.sh`.
- **Tests/CI need the new service config.** `identity.yml` runs `apply-realm`,
  `check-drift`, contract tests and `security-audit.sh --static`; `test-public-local.sh`
  copies the Compose file and replaces contexts. Update both for the new
  `PLAYOS_MARKETPLACE_*` env/context and Caddy store block before pushing; verify
  `test-public-config.sh` still passes with two site blocks and `test-public-local.sh`
  still passes end-to-end.
- **Backups/restore already partly built.** `backup-postgres.sh` discovers
  `playos_marketplace` once created and snapshots the store key; `restore-drill.sh` loops
  every restored SQL dump, so it covers `playos_marketplace` automatically. Verify the
  snapshot contains `playos_marketplace-*.sql` + `store-key.sec`, and the drill restores
  it; note Hetzner Volumes have no snapshots/backups, so protection is DB/restic +
  publisher re-upload + offsite package-blob sync when configured, and prove a package
  can be re-downloaded/re-published. Never delete packages without unpublish/retention.
- **VPS is small (4 GB RAM/2 vCPU arm64).** Stream uploads/downloads to disk; keep the
  memory limit (512m) and timeouts sane; avoid pushing 200 MB+ packages through memory;
  watch `df /srv/marketplace`; add usage monitoring/audit. Default architectures are
  `x86_64` (PlayOS targets x86_64) even though the VPS is arm64.
- **413 test practicality:** uploading >1 GiB to prove 413 is impractical; either
  temporarily lower `PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES` (e.g. 1024) for a controlled
  negative test and restore it, or rely on the S117 handler test and document the method.
  Test 401/403/422 with small fixtures.
- **No secrets in git/logs.** `.env`, `PUBLISHER_CLIENT_SECRET`, DB password, store seed,
  bearer tokens must never be committed or pasted into chat/logs; redact commands/evidence.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 118 — Marketplace Storage Provisioning and Public VPS Deployment.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-118.md (complete
runbook/decisions/gotchas), Sprint-117.md and Sprint-120.md. Also read
playos-cloud/docs/{security-hardening,identity-vps-deploy,cloud-services-selfhost}.md,
playos-cloud/AGENTS.md, playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,
.env.example,versions.lock}, playos-cloud/identity/scripts/{init-cloud-db.sh,backup-postgres.sh,
restore-drill.sh,security-audit.sh,test-public-config.sh,test-public-local.sh,apply-secrets.sh,lib.sh},
playos-cloud/identity/deploy/hetzner-cloud-init.yaml,
playos-cloud/identity/postgres/init/02-cloud-service-dbs.sh,
playos-cloud/.github/workflows/identity.yml, playos-marketplace/{AGENTS.md,Dockerfile,
docs/selfhost.md,internal/config/config.go,internal/storage/storage.go}, and
playos-tools/docs/{packaging,sdk}.md. The VPS is root@2.31.11.15 (CAX11 aarch64,
Ubuntu 26.04.1, kernel 7.0.0-56, /opt/playos-cloud at the S120 commit). Verify current
state read-only before changing anything; never print/commit secrets.

WORK ISOLATED: deployment/ops changes belong in playos-cloud (compose/Caddy/env/cloud-init/
scripts/tests/CI/docs) and playos-marketplace (docs/vps-deploy.md + selfhost link); docs-only
status update in playos-tools; spec/memorymap only for close-out. Do not modify the device
store client or shell (Sprint 24).

DELIVERABLE: a dedicated Hetzner volume (operator creates/attaches it) mounted at
/srv/marketplace owned by uid 65532; marketplaced deployed in the hardened playos-identity
Stack with the playos_marketplace Postgres DB (created via init-cloud-db.sh, migrations
auto-run) and the existing playos-publisher Keycloak client/secret; Caddy TLS site
https://store.playos.dev (imports playos_security_headers) routing
/api/v1/marketplace/*, /packages/* and /healthz; mount guard + ownership + backups
(Postgres + restic store-key snapshot + restore drill; no Hetzner volume snapshots); external-host
smoke proving publish -> signed catalog -> download -> verify (and auth/tamper/oversize
rejections) with playos publish and playos pkg verify; auth.playos.dev and cloud services
unaffected; CI static/local rehearsal updated and green.
```

---

## Decisions locked

1. **Dedicated storage:** attach a **100 GB Hetzner Cloud volume** (same location as the
   VPS; resizable online; operator console action) formatted ext4, mounted at
   `/srv/marketplace` via `/etc/fstab` by UUID with `nofail`. Layout
   `/srv/marketplace/{packages,tmp,backups}`, **owned by `65532:65532`** (mode 755;
   `marketplaced` runs non-root from S120), and a mountpoint guard so a missing volume
   does not silently write to the root disk (audit + deploy preflight fail if
   `/srv/marketplace` is not a separate mount). Default max upload 1 GiB; keep ≥20% free;
   monitor/audit usage. No MinIO/S3 in v1; `PLAYOS_MARKETPLACE_DATA_DIR=/srv/marketplace`.
   `PLAYOS_MARKETPLACE_ARCHITECTURES=x86_64` (PlayOS targets x86_64; VPS is arm64).
2. **Public hostname and routes:** `store.playos.dev` (`A 2.31.11.15` GoDaddy TTL 300)
   served by the existing Caddy with a second site block (env
   `MARKETPLACE_DOMAIN=store.playos.dev`) that imports `(playos_security_headers)`:
   `/api/v1/marketplace/*` → `marketplaced:8080`, `/packages/*` → `marketplaced:8080`,
   `/healthz` → `marketplaced:8080`, fallback 404, `tls {$ACME_EMAIL}`. Auth site/routes
   stay unchanged; public settings `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL=https://store.playos.dev`,
   store id `official`, name `PlayOS Store`. Verify headers/CSP-less JSON responses and
   `Server` suppression on the store site as well as auth.
3. **Deployment topology:** add a hardened `marketplaced` service to
   `playos-cloud/identity/docker-compose.yml`: `build.context: ../../playos-marketplace`,
   image `USER 65532:65532` (already), `<<: *default-hardening`, `cap_drop: [ALL]`,
   `read_only: true`, `tmpfs: [/tmp]`, `mem_limit: 512m`, `cpus: 0.5`, `pids_limit: 256`,
   `restart: unless-stopped`, `depends_on postgres healthy`, env from `.env` with
   defaults, mounts `/srv/marketplace:/srv/marketplace` and
   `${PLAYOS_MARKETPLACE_STORE_KEY_PATH:-./marketplace/store-key.sec}:/run/secrets/store-key.sec:ro`,
   network `playos-identity`, healthcheck `/healthz` (`wget`). Add
   `PLAYOS_MARKETPLACE_DB_PASSWORD` passthrough to `postgres` env and caddy
   `depends_on marketplaced: service_healthy` + `MARKETPLACE_DOMAIN`. Add
   `/opt/playos-marketplace` clone to `hetzner-cloud-init.yaml` and manually on the
   existing VPS. No new reverse proxy, no exposed Postgres/8080.
4. **Postgres and key management:** create `playos_marketplace` with
   `identity/scripts/init-cloud-db.sh marketplace` using a generated
   `PLAYOS_MARKETPLACE_DB_PASSWORD` appended silently to `.env` (fresh clusters use the
   postgres init hook). Add the env placeholders to `.env.example`,
   `.github/workflows/identity.yml`, and `test-public-local.sh`; keep migrations
   automatic on start (optionally verify `marketplaced -migrate`). Generate the store key
   with the S117 tooling on a trusted workstation (`playos store keygen <dir> --json`),
   transfer **only** `store.key.sec` to
   `/opt/playos-cloud/identity/marketplace/store-key.sec` (chown 65532, chmod 600, dir
   root 700; never print/commit), record the public key/fingerprint, run a backup to
   include the seed in restic, and keep an offline copy. Alpha package signer allowlist
   stays the S93 dev key (`PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS=ac908bc7…`); dev signing key
   is `playos-refdistro/keys/dev/manifest-key.sec`.
5. **Keycloak:** S120 already created `playos-publisher` (confidential service account,
   `publisher` realm role, `roles` scope) and stored `PUBLISHER_CLIENT_SECRET` in
   `identity/.env`; drift is clean. Do NOT recreate/overwrite or run `apply-realm.sh` on
   the live realm. Verify the client/role with the automation admin path and
   `apply-secrets.sh` idempotently if needed; a publisher operator can grant/un-grant the
   `publisher` realm role and fetch a `client_credentials` token
   (`client_id=playos-publisher`) without printing secrets; admin/master blocks stay 404.
6. **Backups/operations:** reuse S120 `backup-postgres.sh` (dumps all `playos_%` including
   `playos_marketplace`, restic snapshot includes `.env` + `store-key.sec`; verify snapshot
   contents) and `restore-drill.sh` (confirm it now restores `playos_marketplace` too);
   note Hetzner Volumes have no snapshots/backups (use offsite restic/Storage Box sync of
   `/srv/marketplace/packages` when configured + publisher re-upload), offline store-key
   seed custody, usage monitor/audit, and unpublish/retention/GC policy. Rollback = previous commits + `docker compose build
   marketplaced && up -d marketplaced caddy` with volume/DB untouched; smoke after deploy.
   Offsite restic destination remains the S120 operator action.
7. **Verification scope:** public smoke runs from this workstation (outside the VPS) over
   HTTPS; evidence includes DNS/TLS, headers/Server/CSP, store metadata/catalog signature,
   publisher token scope (no token printed), SHA-256 matches, `playos pkg verify` pass,
   negative matrix (401/403/422/413 with documented method), volume mount/ownership/space,
   backup/restore proof and `auth.playos.dev` regression. Device download/install E2E is
   S24-T10.

---

## Design

### Volume provisioning (operator runbook, executed in this sprint)

```sh
# 1. OPERATOR ACTION (Hetzner console/CLI): create a 100 GB volume in the same location
#    as the CAX11 server, attach it to the PlayOS server (record name/location/size).
# 2. On the VPS (ssh root@2.31.11.15):
lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT
ls -l /dev/disk/by-id/scsi-0HC_Volume_*         # identify the attached volume device
mkfs.ext4 -L playos-marketplace /dev/disk/by-id/scsi-0HC_Volume_<ID>
mkdir -p /srv/marketplace
UUID=$(blkid -s UUID -o value /dev/disk/by-id/scsi-0HC_Volume_<ID>)
echo "UUID=$UUID /srv/marketplace ext4 defaults,noatime,nofail 0 2" >> /etc/fstab
mount -a && findmnt /srv/marketplace
mkdir -p /srv/marketplace/{packages,tmp,backups}
chown -R 65532:65532 /srv/marketplace && chmod 755 /srv/marketplace
# mount guard: /srv/marketplace must be a distinct filesystem before starting marketplaced
findmnt -n -o FSTYPE,SOURCE,TARGET /srv/marketplace
```

Record `lsblk`, `df -h /srv/marketplace`, ownership and free space before/after in
Result. Resize later: Hetzner volume resize → `resize2fs /dev/disk/by-id/scsi-0HC_Volume_<ID>`
(online). Keep 100 GB ≈ ~100 packages at 1 GiB max or several hundred 50–300 MB games;
alert at 80% usage. Test remount (`umount /srv/marketplace && mount -a`) before deploying.

### Compose/Caddy/env changes (`playos-cloud/identity`)

- `docker-compose.yml` (additive; reuse S120 anchors):
  ```yaml
  postgres:
    environment:
      # existing entries...
      PLAYOS_MARKETPLACE_DB_PASSWORD: ${PLAYOS_MARKETPLACE_DB_PASSWORD:-}

  marketplaced:
    build:
      context: ../../playos-marketplace
      dockerfile: Dockerfile
    restart: unless-stopped
    <<: *default-hardening
    cap_drop: [ALL]
    read_only: true
    tmpfs:
      - /tmp
    mem_limit: 512m
    cpus: 0.5
    pids_limit: 256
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
      PLAYOS_MARKETPLACE_ARCHITECTURES: ${PLAYOS_MARKETPLACE_ARCHITECTURES:-x86_64}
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
  Key file path/secret file mount is chosen so the seed is not in `.env`;
  `identity/marketplace/` is root-only (`0700`), `store-key.sec` owned `65532:65532` mode
  `600`, `marketplace/` is gitignored. Caddy `depends_on` includes
  `marketplaced: condition: service_healthy`; caddy env gets
  `MARKETPLACE_DOMAIN: ${MARKETPLACE_DOMAIN:-store.playos.dev}`.
- `proxy/Caddyfile` adds (must import the S120 snippet):
  ```caddy
  {$MARKETPLACE_DOMAIN:store.playos.dev} {
      encode zstd gzip
      import playos_security_headers
      handle /api/v1/marketplace/* { reverse_proxy marketplaced:8080 }
      handle /packages/* { reverse_proxy marketplaced:8080 }
      handle /healthz { reverse_proxy marketplaced:8080 }
      handle { respond "Not Found" 404 }
      tls {$ACME_EMAIL}
  }
  ```
  Validate with the Caddy 2.11.9 image (`caddy validate --config /etc/caddy/Caddyfile`);
  update `test-public-config.sh` to assert two site blocks and the snippet import in both.
- `.env.example` adds placeholders/comments for `MARKETPLACE_DOMAIN`,
  `PLAYOS_MARKETPLACE_DB_PASSWORD`, `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL`,
  `PLAYOS_MARKETPLACE_STORE_KEY_FILE`/`_PATH`, `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS`,
  `PLAYOS_MARKETPLACE_ISSUER/JWKS_URL/CLIENTS/ARCHITECTURES/MAX_UPLOAD_BYTES`; no real
  values. `identity/.env` on the VPS gets the real DB password (mode 600); never commit.
- `deploy/hetzner-cloud-init.yaml` clones `playos-marketplace` to
  `/opt/playos-marketplace` (and adds a `/srv/marketplace` note; the volume is attached
  separately). On the existing VPS clone manually before building.
- `.github/workflows/identity.yml` test env and `identity/scripts/test-public-local.sh`
  `$TMP/env` gain `PLAYOS_MARKETPLACE_DB_PASSWORD` (dummy values) and the local copy
  replaces `context: ../../playos-marketplace` with the sibling repo path; run
  `test-public-config.sh`, `security-audit.sh --static`, `test-public-local.sh` after.
- `playos-cloud/docs/identity-vps-deploy.md` gains a "Marketplace" section;
  `playos-marketplace/docs/vps-deploy.md` holds the full storage/DNS/backup/rollback
  runbook including sizing/cost/ownership/guards; `docs/selfhost.md` links it;
  `playos-cloud/docs/security-hardening.md` notes the store site headers/ownership/mount
  audit; `playos-tools/docs/sdk.md` updates the "VPS deploy is Sprint 118" line.

### Store key install and publish smoke (external host)

```sh
# Workstation: generate once (never print/cat the seed)
export PLAYOS_SDK=/path/to/playos-tools/sdk
"$PLAYOS_SDK/bin/playos" store keygen /tmp/playos-store-key --json > /tmp/store-keygen.json
# record public_key_b64/public_key_fingerprint from /tmp/store-keygen.json for Result/S24
# install seed on VPS without printing it:
ssh -o BatchMode=yes root@2.31.11.15 'umask 077; mkdir -p /opt/playos-cloud/identity/marketplace; chmod 700 /opt/playos-cloud/identity/marketplace; cat > /opt/playos-cloud/identity/marketplace/store-key.sec' < /tmp/playos-store-key/store.key.sec
ssh -o BatchMode=yes root@2.31.11.15 'chown 65532:65532 /opt/playos-cloud/identity/marketplace/store-key.sec; chmod 600 /opt/playos-cloud/identity/marketplace/store-key.sec; rm -rf /tmp/playos-store-key'
# keep an offline copy of store-key.sec; never commit it

# VPS: DB + backup after startup
cd /opt/playos-cloud/identity
./scripts/init-cloud-db.sh marketplace
./scripts/backup-postgres.sh && ./scripts/restore-drill.sh

# External workstation: publisher token (never print it)
TOKEN=$(curl -s -d grant_type=client_credentials -d client_id=playos-publisher \
  --data-urlencode client_secret="$PUBLISHER_CLIENT_SECRET" \
  https://auth.playos.dev/realms/playos/protocol/openid-connect/token | jq -r .access_token)
export PLAYOS_SDK=/home/nikmes/playos/playos-tools/sdk
"$PLAYOS_SDK/bin/playos" pkg package /tmp/sample-game /tmp/sample-game.gpk \
  --key /home/nikmes/playos/playos-refdistro/keys/dev/manifest-key.sec --json
"$PLAYOS_SDK/bin/playos" publish --store https://store.playos.dev --token "$TOKEN" \
  /tmp/sample-game.gpk --json
curl -fsS https://store.playos.dev/api/v1/marketplace/catalog.json > /tmp/catalog.json
curl -fsS https://store.playos.dev/api/v1/marketplace/store
# download item url from catalog, verify sha256 + `playos pkg verify --key <pub>`
# negatives: no token -> 401; player token -> 403; tampered .gpk -> 422; oversized -> 413
# (for 413 either temporarily lower PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES and restore, or
# rely on the S117 handler test and document the method); unpublish removes item/404s.
```

Verify the catalog signature with the S93/Go verifier (or a small host script using
`playos_cli.store`; `playos store verify` works on a directory layout, so either mirror or
use the S117 test helper) and record the store public key, catalog `generated_at`, item
`sha256`/`size`, and a `playos pkg verify` pass on the downloaded file. Also check
`https://store.playos.dev/healthz`, `/api/v1/marketplace/store`, headers (`HSTS`,
`nosniff`, `X-Frame-Options`, `Referrer-Policy`, `Permissions-Policy`, no `Server:
Caddy`), TLS, and `/admin`/`/realms/master` 404; re-run `public-smoke.sh` for
`auth.playos.dev`.

### Backups and rollback

- Postgres: S120 `backup-postgres.sh` already discovers `playos_marketplace` and
  snapshots `identity/.env` + `identity/marketplace/store-key.sec` into restic; after the
  first deploy run it, verify the restic snapshot contains `playos_marketplace-*.sql`,
  `env` and `store-key.sec`, and run `restore-drill.sh` (it restores every SQL dump,
  including `playos_marketplace`); record output. Offsite destination remains the S120
  operator action.
- Volume: Hetzner Volumes have no snapshots/backups; protection is DB/restic +
  publisher re-upload + offsite package-blob sync when configured; prove re-download.
- Store key: offline backup of the seed file (and permissions/ownership); never in git.
- Rollback: previous commits in `/opt/playos-cloud` / `/opt/playos-marketplace`,
  `docker compose build marketplaced && docker compose up -d marketplaced caddy`;
  volume and DB untouched; catalog regenerated from DB on startup/publish; verify health
  and smoke.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `identity/docker-compose.yml` (hardened `marketplaced` service using S120 anchors/cap_drop/read_only+tmpfs/limits/healthcheck, postgres `PLAYOS_MARKETPLACE_DB_PASSWORD` passthrough, caddy depends_on + `MARKETPLACE_DOMAIN`), `identity/proxy/Caddyfile` (`store.playos.dev` block importing `playos_security_headers`), `identity/.env.example`, `identity/deploy/hetzner-cloud-init.yaml` (marketplace clone/volume note), `identity/postgres/init/02-cloud-service-dbs.sh` already generic (verify), `identity/scripts/test-public-config.sh` (two site blocks + snippet import), `identity/scripts/test-public-local.sh` (marketplace env + context replacement), `identity/scripts/security-audit.sh` (store health/headers, mountpoint/ownership/space, store-key snapshot checks; static site-block import), new `identity/scripts/marketplace-smoke.sh` (or equivalent in audit), `.github/workflows/identity.yml` (marketplace test env + static checks), `docs/{identity-vps-deploy,security-hardening,cloud-services-selfhost}.md`, `AGENTS.md`. |
| `playos-marketplace` | New `docs/vps-deploy.md` (volume provisioning/ownership/mount guard, env, DB, key install/custody, DNS/TLS, backup/restore/rollback, sizing/cost/quotas, smoke matrix, 413 method), update `docs/selfhost.md` link/status, `AGENTS.md`/`Dockerfile` already non-root. No API/code change unless a VPS config fix is proven necessary. |
| `playos-tools` | `docs/sdk.md` VPS deploy status line (S118 done) only; no code change. |
| `playos-spec` | Sprint 118 status/Result, `marketplace.md` official-store hosting note if needed. |
| `playos-memorymap` | STATUS (VPS/marketplace/store-key public key/parked), recipe/gotcha updates for volume/Caddy/marketplace deploy, pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S118-T1 | **Operator**: create/attach the 100 GB Hetzner volume; on VPS format ext4, mount `/srv/marketplace` by UUID `nofail`, create `packages/tmp/backups` owned `65532:65532` (dirs 755), record `lsblk`/`findmnt`/`df`, mount guard + remount test; document sizing/quotas/cost | `playos-marketplace` (docs + host ops) | not started |
| S118-T2 | Add hardened `marketplaced` to identity Compose (anchor, cap_drop, read_only+tmpfs, limits, healthcheck, postgres DB password passthrough, caddy depends_on/env), Caddy store site block with `import playos_security_headers`, `.env.example`/CI/test-local env+context updates, cloud-init clone, manual `/opt/playos-marketplace` clone; append `PLAYOS_MARKETPLACE_DB_PASSWORD` to VPS `.env`, run `init-cloud-db.sh marketplace`, verify migrations/health; generate store key on workstation, install seed as 65532 600, record public key; verify/reuse live `playos-publisher` client/secret (no apply-realm); test config/static/local | `playos-cloud`, `playos-marketplace` | not started |
| S118-T3 | **Operator** add GoDaddy `store.playos.dev A 2.31.11.15` (TTL 300), wait for public DNS; Caddy ACME TLS; external verify `/healthz`, `/api/v1/marketplace/store`, catalog, headers (`-Server`, HSTS/nosniff/XFO/referrer/permissions), `/admin`+`/realms/master` 404; confirm `auth.playos.dev` + cloud-service smoke unaffected; update `security-audit.sh`/`marketplace-smoke.sh` | `playos-cloud` (docs/scripts + ops) | not started |
| S118-T4 | External publish/download E2E: publisher client-credentials token (no printing), package a dev-key-signed fixture with `playos pkg package --key playos-refdistro/keys/dev/manifest-key.sec`, `playos publish --store https://store.playos.dev`, verify store-key-signed catalog, download + `playos pkg verify`, negatives (401/403/422/413 with documented method), unpublish; record hashes/evidence | `playos-marketplace`, `playos-tools` (ops) | not started |
| S118-T5 | Backups/operations: run `backup-postgres.sh` and verify restic snapshot contains `playos_marketplace` + `.env` + `store-key.sec`; run `restore-drill.sh` and confirm `playos_marketplace` restored; note Hetzner volumes have no snapshots (offsite package-blob sync when configured; see Correction in Result); mount guard/usage audit; unpublish/retention/rollback runbook; offline store-key custody | `playos-cloud`, `playos-marketplace` + VPS | not started |
| S118-T6 | Close-out: Result write-up (volume/mount, URLs, store public key/fingerprint, catalog/publish/download evidence, backup/restore, headers/audit), roadmap/SUMMARY/STATUS/pins, docs finalised, parked/operator notes | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. A dedicated Hetzner volume is attached, mounted at `/srv/marketplace` (ext4 by UUID,
   `nofail`, separate filesystem verified by `findmnt`), owned by `65532:65532` with
   `packages/tmp/backups`, survives a remount/reboot check, and holds all package blobs
   (`df`/`findmnt`/`du` evidence); root disk usage did not grow by package bytes; sizing,
   max upload/quotas, growth/resize/cost and mount-guard notes are documented.
2. From the public internet `store.playos.dev` resolves to `2.31.11.15`, serves valid
   ACME TLS via Caddy and returns 200 on `/healthz`, `/api/v1/marketplace/store` (public
   store key/catalog URL) and `/api/v1/marketplace/catalog.json`; the store site carries
   the S120 security headers with `Server` suppressed; `/admin` + `/realms/master` remain
   404; `auth.playos.dev` and account/leaderboard/achievement health/smoke are unchanged.
3. `playos_marketplace` DB/role exists via `init-cloud-db.sh marketplace` (and fresh-cluster
   postgres passthrough works), migrations ran, and the hardened non-root `marketplaced`
   runs healthy in `playos-identity` (cap_drop/read-only/tmpfs/limits/healthcheck/ownership)
   with the data volume and store-key mounts; `playos-publisher` client/role verified
   (reused from S120; no destructive realm apply) and operator docs describe granting
   `publisher` and fetching a token without printing secrets.
4. From outside the VPS: a publisher token uploads/publishes a dev-key-signed `.gpk` via
   `playos publish --store https://store.playos.dev --token …`; the catalog contains the
   item and its signature verifies with the recorded store public key; downloading the
   catalog URL returns a file byte-identical to the upload (`sha256`/`size` match) that
   passes `playos pkg verify`; publish/unpublish state changes the catalog; no token →
   401, non-publisher → 403, tampered package → 422, oversized → 413 (method documented).
5. Backups: S120 restic snapshot contains `playos_marketplace` dump + `.env` +
   `store-key.sec`; `restore-drill.sh` restores `playos_marketplace` plus the other DBs;
   Hetzner volume snapshot limitation (none offered) + offsite package-blob sync plan +
   offline store-key seed backup are documented and verified; rollback runbook restores a previous `marketplaced` without
   touching volume/DB; mutating code/tests:
   - `test-public-config.sh` asserts both public Caddy site blocks import
     `(playos_security_headers)`; `test-public-local.sh` and
     `.github/workflows/identity.yml` include marketplace env/context and pass;
   - `security-audit.sh --static` is updated/green and the full VPS audit includes store
     health/headers and `/srv/marketplace` mount/ownership/usage checks (0 failures;
     operator-gated warnings recorded).
6. Self-host/VPS runbooks (`playos-marketplace/docs/vps-deploy.md` + `playos-cloud` docs,
   `playos-tools/docs/sdk.md` status) are complete with exact commands/env, no secrets
   committed; Result records URLs, store public key/fingerprint, hashes, commands,
   `df`/mount/backup evidence and parked operator checks. S120's hardening, headers,
   drift cleanliness and auth smoke remain intact.

---

## Test Strategy

- **Host/static:** `go test ./...`/`go vet` (S117), `playos-tools` tests + checker,
  `bash -n` on changed scripts, `check-secrets.sh`, `test-public-config.sh` (two site
  blocks + snippet import + updated `.env.example`), `security-audit.sh --static`
  (updated service/mount/store checks), `test-public-local.sh` disposable stack with
  marketplace env/context replacement, `docker compose config -q` on the VPS, Caddy
  `caddy validate`, YAML/JSON validation.
- **VPS deployment:** operator volume attach + verify separate mount/ownership/space/
  remount; `.env` DB password + `init-cloud-db.sh marketplace`; compose build/up healthy
  (non-root/limits/read-only); migrations/table check; publisher client/role verification
  via automation path; restic snapshot/restore drill incl. `playos_marketplace` +
  `store-key.sec`; volume backup limitation/offsite package sync plan; rollback rehearsal if practical.
- **External workstation:** DNS/TLS, headers/Server/CSP, `/healthz`/store/catalog,
  publisher token (no print), `playos pkg package` with dev key, `playos publish --store
  https://store.playos.dev`, signed catalog verification, download byte identity +
  `playos pkg verify`, negative matrix (401/403/422/413 documented), unpublish;
  `public-smoke.sh` for auth regression; `security-audit.sh` full.
- **Device:** none in S118; S24-T10 (device store client) consumes the hosted store and
  proves on-Ally download/install/update/uninstall/tamper rejection.
- **Unverified/parked:** real-volume destructive restore if only documented due to cost,
  HA/multi-node/scale, production signing keys, offsite restic destination (S120 operator
  action), S24 device E2E — record explicitly.

---

## Risks

| Risk | Mitigation |
|---|---|
| Root disk fills with packages/DB/logs or `nofail` volume missing writes to root disk | 100 GB volume at `/srv/marketplace`, ownership 65532, package cap, mountpoint guard/audit (`findmnt` + usage), offsite package-blob sync (Hetzner volumes have no snapshots) |
| Missing `PLAYOS_MARKETPLACE_DB_PASSWORD` breaks Compose/CI/test-local | Add placeholder to `.env`/CI/test-local before pulling compose; `${...:?}` fails fast; verify `docker compose config -q` and both test scripts |
| Non-root container can't write volume or read store key | `chown -R 65532:65532 /srv/marketplace`; seed `store-key.sec` owned 65532 mode 600 in root 700 `marketplace/`; verify `/healthz` and first publish |
| Store signing seed leak or loss | Workstation keygen, stdin/scp transfer without printing, file mode 600, offline backup, never logged/committed; rotation documented (new + republish + S24 record) |
| DNS/TLS misconfiguration or missing headers breaks auth/store | Add DNS first, separate Caddy site block importing `playos_security_headers`, external validation, keep auth block untouched, re-run auth smoke + full audit |
| Compose/Caddy change takes down `auth.playos.dev` | Additive changes on S120 anchors, backup Postgres first, `docker compose config -q`/`caddy validate`, staged `up -d marketplaced caddy`, smoke + rollback; reuse existing `playos-publisher` (no apply-realm) |
| Existing Keycloak/S120 operator gates conflict | Do not touch TOTP/SMTP/offsite settings; verify publisher/drift read-only; keep `check-drift.sh` clean |
| Small CAX11 (4 GB RAM/2 vCPU) + 1 GiB uploads | Streaming to disk, 512m memory limit, timeouts, disk-space audit/usage alert, no MinIO; test with modest fixtures |
| 413 negative test impractical with 1 GiB max | Temporarily lower `PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES` for controlled test and restore, or rely on S117 handler test and document method |
| Secrets/tokens leaked in evidence | Redact tokens/client secrets/seed in commands/logs/Result; never commit `.env`; file permissions 600 |
| Single VPS failure takes marketplace offline | DB/restic backups + offsite package-blob sync/re-upload (Hetzner volumes have no snapshots); catalog/packages remain CDN/mirror-friendly via static URLs; future R2/CDN option documented |

---

## Result

**Closed:** 2026-12-27 on `playos-cloud` `554c614` (S118 service/Caddy/scripts/docs/tests),
`playos-marketplace` `6fd46d5` (`docs/vps-deploy.md` + selfhost link), `playos-tools`
`78c45c9` (SDK docs status), `playos-spec` this close-out, pins `playos-refdistro` (close-out).

- **Volume:** operator created/attached the 100 GB Hetzner volume in Nuremberg
  (`scsi-0HC_Volume_108021194` → `/dev/sdb`); formatted ext4 (label truncated
  `playos-marketpla`), mounted at `/srv/marketplace` with
  `UUID=598488b2-69f1-4a50-8177-6c698e36a28a /srv/marketplace ext4 defaults,noatime,nofail 0 2`;
  `packages/tmp/backups` owned `65532:65532` (755), 93G free; `umount/mount -a` remount
  verified; root disk untouched. `security-audit.sh` asserts the separate ext4 mount,
  owner 65532 and <80% usage.
- **Deployment:** `/opt/playos-marketplace` cloned; `playos_marketplace` DB created via
  `init-cloud-db.sh marketplace`; `PLAYOS_MARKETPLACE_DB_PASSWORD` appended to VPS `.env`
  (mode 600, never printed), and the helper was added to `.env.example`,
  `.github/workflows/identity.yml` and `test-public-local.sh` plus `postgres` env for
  fresh-cluster init. `marketplaced` runs in `playos-identity` on the S120 hardened
  patterns (non-root 65532, cap_drop ALL, read-only+tmpfs, 512m/0.5CPU/256 pids, logging,
  healthcheck) with `/srv/marketplace` and read-only `identity/marketplace/store-key.sec`
  (owned 65532, mode 600, parent 700); migrations ran on startup; all 8 services healthy.
  Caddy serves `https://store.playos.dev` via the `{$MARKETPLACE_DOMAIN:store.playos.dev}`
  site block importing `(playos_security_headers)` and routing `/api/v1/marketplace/*`,
  `/packages/*`, `/healthz` to `marketplaced:8080`; `/admin` + `/realms/master` 404;
  `auth.playos.dev` `public-smoke.sh` remains OK. `playos-publisher`/secret were already
  live from S120 and reused (no destructive realm apply; drift clean).
- **Store key:** generated on the workstation with `playos store keygen --json`; seed
  installed via stdin to `/opt/playos-cloud/identity/marketplace/store-key.sec` (65532,
  600; never printed/committed; local temp removed). Store public key
  `iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo=` (fingerprint
  `5117d76edb50b0395a75f6dd681603e644af9a302302a5e140362adf9bf261fe`); served at
  `/api/v1/marketplace/store` and recorded for S24-T9.
- **DNS/TLS/public:** GoDaddy `store.playos.dev A 2.31.11.15` resolves; Caddy ACME cert
  valid (`store.playos.dev`); `marketplace-smoke.sh` passes (health/store metadata/signed
  catalog, security headers + `Server` suppression on `/healthz` and `/`, 404 fallbacks,
  TLS). `/healthz` 200, `/api/v1/marketplace/store` reports `store_id=official`,
  `catalog_url=https://store.playos.dev/api/v1/marketplace/catalog.json`.
- **Publish/download E2E (external workstation):** packaged a dev-key-signed fixture
  `com.playos.smoke-s118` v1.0.0 (size 1465, sha256
  `ebba39847f912214bdd1e0f0b834c2c4304938b4a242c2eab3f228741ace7938`) with
  `playos pkg package --key playos-refdistro/keys/dev/manifest-key.sec`; a
  `playos-publisher` client-credentials token published it via
  `playos publish --store https://store.playos.dev`; catalog contained the item; download
  was byte-identical (matching sha256/size) and `playos pkg verify` passed;
  `playos store verify --key <public-key-file>` verified the catalog signature and item
  size/sha256. Negatives verified: no token → 401 `unauthorized`; player (`playos-web`
  disposable user, deleted) → 403 `forbidden_publisher`; tampered `.gpk` → 422
  `invalid_signature`; oversized → 413 `payload_too_large` (temporarily set 1024-byte
  limit, tested, restored and recreated; current limit back to 1 GiB). Unpublish verified:
  status `unpublished`, catalog items 0, download URL 404; smoke package remains
  unpublished (no delete API).
- **Backups/restore:** `backup-postgres.sh` snapshot `20261227T210332Z` contains dumps for
  keycloak/playos_account/playos_leaderboards/playos_achievements/**playos_marketplace**,
  `env` and `store-key.sec`; `restore-drill.sh` restored all five DBs (keycloak 101
  tables, playos_marketplace 1 table) and passed. **Correction (2026-12-27):** Hetzner
  Cloud Volumes do not provide snapshots/backups (and server snapshots exclude attached
  volumes); the planned volume-snapshot operator action was removed from the runbook.
  Package-blob protection = Hetzner 3-way replication + publisher re-upload + offsite
  restic/Storage Box sync of `/srv/marketplace/packages` once the offsite restic
  destination (S120 operator action) is configured; DB metadata + `.env` + store key are
  already in restic backups.
- **Audit/CI/tests:** full `security-audit.sh`: **0 failures, 4 warnings** (documented
  Keycloak rootfs exception + TOTP enrollment/SMTP/offsite operator actions), including
  marketplace routes/headers/TLS, volume mount/owner/usage and store-key snapshot checks.
  Local `test-public-local.sh` PASS including the marketplace service + store site smoke
  (18 contract tests, 2 skipped; auth/BFF flows green); `test-public-config.sh`,
  `check-secrets.sh`, `security-audit.sh --static`, Caddy 2.11.9 `caddy validate` clean;
  CI `identity` workflow run `52170851631` on `554c614` passed and the pre-existing
  `account` workflow failure since `e11c50a` is fixed in `playos-cloud` `0234e89`
  (account CI green).
- **Parked/operator actions (memorymap STATUS):** offsite restic destination (also
  enables package-blob backup; Hetzner volumes have no snapshots), SMTP credentials
  (`playos-admin` TOTP enrollment and Hetzner Cloud Firewall confirmation were completed
  by the operator 2026-12-27); smoke package `com.playos.smoke-s118` left unpublished; S24-T9/T10
  now unblocked and must record the default official store record (`official`, `PlayOS
  Store`, `https://store.playos.dev/api/v1/marketplace/catalog.json`, store public key
  `iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo=`).
- **Docs:** `playos-marketplace/docs/vps-deploy.md` (volume/DNS/key/publish/backups/
  rollback/413 method), selfhost link/AGENTS; `playos-cloud/docs/{identity-vps-deploy,
  security-hardening,cloud-services-selfhost}.md`, `AGENTS.md`, `.env.example`,
  `hetzner-cloud-init.yaml`; `playos-tools/docs/sdk.md` status; `marketplace-smoke.sh`
  and updated `security-audit.sh`/`test-public-config.sh`/`test-public-local.sh`/CI env.
