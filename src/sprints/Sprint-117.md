# Sprint 117 — API-First Marketplace Publishing Service

**Goal:** Implement the hosted marketplace service (`marketplaced`) and its SDK publish path so
publishers authenticated with the Keycloak `publisher` role can upload signed `.gpk` packages
over HTTPS, have them verified and stored atomically, publish them, and let clients fetch a
store-key-signed catalog and the exact package bytes from a self-hostable API-first store.

**Primary outcome:** `playos publish --store https://store.playos.dev --token <t>
my-game.gpk` uploads and publishes a signed package; `GET
https://store.playos.dev/api/v1/marketplace/catalog.json` returns a `catalog-v1` document
whose signature verifies with the store public key; each item's download URL returns the
byte-identical `.gpk`; tampered packages, wrong signatures, missing/insufficient tokens and
duplicate conflicts are rejected with stable error codes; the service runs in Compose with a
mounted data directory and Postgres metadata.

**Status:** 🟢 Done (2026-12-27) — `marketplaced` service, OpenAPI, Keycloak publisher client, `playos publish` hosted v2, tests and CI implemented; VPS deployment is Sprint 118 (see Result).

**Sequencing:** After [Sprint 93](Sprint-93.md) (`.gpk`/catalog/store tooling, done),
[Sprint 27](Sprint-27.md)/[Sprint 103](Sprint-103.md) (Keycloak realm/roles and public
identity, done) and [Sprint 109](Sprint-109.md) (Go cloud-service/Postgres pattern, done).
[Sprint 118](Sprint-118.md) provisions storage and deploys this service on the VPS
(`store.playos.dev`); [Sprint 24](Sprint-24.md) P2 (device store client) consumes its
catalog and download URLs. Touches `playos-marketplace` (new Go service, API, migrations,
Dockerfile, dev compose), `playos-tools` (`playos publish` hosted v2, tests/docs/checker/CI),
`playos-spec` (`marketplace.md`, `store-tooling.md`, this sprint), `playos-cloud` (Keycloak
`playos-publisher` client in the realm template + docs). No image/rootfs/shell change and no
on-device install in this sprint.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-tools playos-spec playos-cloud; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/marketplace.md` (§2 trust, §4 catalog, §6 entitlements, §7 publishing,
§11 hosting), `playos-spec/src/store-tooling.md` (§6–§7),
`playos-spec/src/package-format.md` (§4–§6), `playos-spec/src/store-client.md` (§5–§6),
`playos-spec/schemas/{catalog-v1,gpk-header-v1,game-manifest-v1}.json`,
`playos-tools/sdk/py/playos_cli/{store,package,ed25519,cli,errors}.py`,
`playos-tools/docs/packaging.md`, `playos-tools/tools/check-sdk-docs.sh`,
`playos-marketplace/{AGENTS.md,README.md}`, `playos-cloud/AGENTS.md`,
`playos-cloud/docs/cloud-services-selfhost.md`,
`playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,.env.example}` and
`playos-cloud/identity/scripts/init-cloud-db.sh`, `playos-cloud/identity/realm/playos-realm.json`,
`playos-spec/src/sprints/{Sprint-93,Sprint-109,Sprint-117,Sprint-118,Sprint-24}.md`.

### State of the world (condensed — verified 2026-12-27)

- `playos-marketplace` is **docs-only** (`AGENTS.md`, `README.md`, issue templates; no Go
  module, service, Dockerfile or CI). It is the owning repo for marketplace service code.
- **`.gpk` and static-store tooling (S93)** live in `playos-tools/sdk/py/playos_cli/`:
  - `package.py`: deterministic GPK1 (`GPK1` magic, u32 LE header length + canonical JSON
    header, blobs, u32 sig length + 64-byte Ed25519 signature over everything before
    `sig_len`), `package_project`, `verify_package` (structure→header→compat
    `api_version`/`architecture`→signature→per-file SHA-256→Merkle→manifest canonical
    equality), `inspect_package`, `extract_package`.
  - `canonical_json`: `json.dumps(sort_keys=True, separators=(",", ":"),
    ensure_ascii=False).encode("utf-8")` (no trailing newline) — the exact bytes signed for
    `.gpk` headers, `manifest.json` blobs and `catalog.json`.
  - `BUNDLED_DEV_PUBKEY` (`ac908bc7…`, 32 raw bytes) equals
    `playos-refdistro/keys/dev/manifest-key.pub` and `playos-init/src/security/game_key.h`.
    `pkg package` defaults to `~/.playos/dev-key.sec`; `--key` overrides both sign and
    verify. No production platform key exists yet.
  - `store.py`: `keygen` (Ed25519 store keypair: `store.key.sec` 64-hex seed, `store.key.pub`
    raw 32 bytes), `init`, `add` (refuses unverified `.gpk`, writes catalog `items` sorted),
    `sign-catalog` (base64 Ed25519 over canonical JSON with `signature` omitted),
    `verify`, `serve`; `playos publish` v1 only stages into a local store dir. Hosted
    `--store <url>` returns `unsupported_store_url` / `publish_hosted_unsupported` (exit 2).
  - Tests: `sdk/tests/test_playos_pkg.py` (24 tests; 61 total at S93, 87 at S94), golden
    package fixture, tamper matrix, loopback store serve; checker `tools/check-sdk-docs.sh`
    (315 checks at S94; requires new modules/tests/docs/tokens; compiles all
    `sdk/py/playos_cli/*.py`, `sdk/tests/*.py`, `tools/playos-dev/*.py`).
  - `catalog-v1.json`: `additionalProperties: false`; required `catalog_version`, `store_id`,
    `generated_at` (UTC `YYYY-MM-DDTHH:MM:SSZ`), `items`, `signature`; item required
    `app_id`, `type`, `version`, `size`, `sha256`, `url`, `min_api`; optional `name`,
    `description`, `icon_url`. `sha256` is the `.gpk` file digest; `url` is the package
    location.
- **Identity / cloud service patterns (S27/S103/S109–S111)** live in `playos-cloud`:
  - Go 1.22 module `github.com/PlayOS-Foundation/playos-cloud`, dependency `lib/pq` only;
    services in `cmd/<name>d` + `internal/<domain>`, embedded SQL migrations (`migrations/`),
    `api/*.yaml` OpenAPI, multi-stage `Dockerfile.<service>` (`golang:1.22-alpine` →
    `alpine:3.20`, `CGO_ENABLED=0`, `-trimpath -ldflags="-s -w"`), `/healthz` endpoint.
  - `cloudsvc` provides ticket/JWKS verification and tenant middleware for **device/player
    tickets**; marketplace publisher auth is **Keycloak OIDC access tokens** (different
    layer) — see Design.
  - `identity/docker-compose.yml` (`name: playos-identity`) runs `postgres`, `keycloak`,
    `accountd`, `leaderboardd`, `achievementd`, `web`, `caddy` on network `playos-identity`;
    Caddy serves one site block (`{$PROXY_DOMAIN}` = `auth.playos.dev`) with `/api/*` →
    `accountd`, `/api/v1/leaderboards/*` → `leaderboardd`, `/api/v1/achievements/*` →
    `achievementd`, `/realms/*` → `keycloak`, fallback `web`; TLS via ACME.
  - `identity/scripts/init-cloud-db.sh <service>` creates role/database `playos_<service>`
    from `PLAYOS_<SERVICE>_DB_PASSWORD` (idempotent); `backup-postgres.sh` discovers the
    cloud databases; `identity/realm/playos-realm.json` defines realm roles `admin`,
    `player`, **`publisher`** and clients `playos-web`, `playos-device` — **no
    `playos-publisher` client exists yet**.
  - Live VPS (`2.31.11.15`, Hetzner CAX11 aarch64, 4 GB RAM, 38 GB root) runs the identity
    stack from `/opt/playos-cloud/identity`; `/srv` is empty; no marketplace storage is
    provisioned yet (Sprint 118).
- **API-first store model:** the hosted store is still a `catalog.json` + package URLs; the
  device client (S24) only needs a signed catalog and HTTPS package URLs, so the upload
  API can be added without changing the catalog schema. The official store will run at
  `https://store.playos.dev` (S118), with catalog at
  `https://store.playos.dev/api/v1/marketplace/catalog.json` and packages under
  `https://store.playos.dev/packages/<app_id>/<version>/<app_id>-<version>.gpk`.

### Gotchas that will cost hours

- **Canonical JSON parity with Python.** Go `encoding/json` escapes `<`, `>`, `&` by default
  and struct/map ordering is not guaranteed; write a dedicated canonical encoder (sorted
  object keys recursively, compact `,`/`:`, UTF-8, no trailing newline, `SetEscapeHTML(false)`,
  integers only in catalogs) and cross-check a Go-generated catalog with
  `playos_cli.store` / `playos store verify` (and hash the exact bytes) in tests. A
  one-byte difference breaks the store signature.
- **Two keys, two jobs.** The uploaded `.gpk` must verify against the allowed package-signer
  public key(s) (`PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS`, default S93 dev platform key); the
  catalog is signed with the **store key** (`PLAYOS_MARKETPLACE_STORE_KEY`, Ed25519 seed).
  Never sign packages with the store key or accept a catalog with the package key; never
  log/return the store seed (public key may be public via `/api/v1/marketplace/store`).
- **GPK1 bounds and streaming.** Parse `GPK1` magic, `header_len` u32 LE (≤ 16 MiB), header
  JSON, blobs, trailing `sig_len == 64` + signature, no trailing bytes; stream hash blobs
  (never load a 1 GiB upload into RAM); reject absolute/`..`/backslash/control/duplicate
  paths; verify order = structure → header/schema → compat (`format`, `api_version`,
  `architecture`) → signature → per-file SHA-256 → Merkle → canonical manifest equality.
  On any failure delete the temp upload and write nothing outside the temp dir.
- **Postgres is Postgres.** Store metadata in `playos_marketplace` (`DATABASE_URL`); run
  embedded migrations at startup/`migrate` command; idempotent `INSERT`; never store emails
  or tokens — only the Keycloak `sub` as `publisher_id` (`preferred_username` optional
  display name; no email). Unit tests must not require a live Postgres: keep storage/
  metadata behind interfaces with in-memory/fake implementations; integration tests are
  opt-in via `TEST_DATABASE_URL`.
- **Keycloak token validation.** Access tokens are RS256 JWTs; fetch JWKS from
  `PLAYOS_MARKETPLACE_JWKS_URL` (default internal `http://keycloak:8080/realms/playos/protocol/openid-connect/certs`);
  issuer must equal `PLAYOS_MARKETPLACE_ISSUER` (`https://auth.playos.dev/realms/playos`);
  accept only `RS256`; `azp`/`aud` must be in `PLAYOS_MARKETPLACE_CLIENTS`
  (default `playos-web,playos-publisher`); require `realm_access.roles` to contain
  `publisher` or `admin` (Keycloak default `roles` client scope; the
  `playos-publisher` client must have it); 401 without/invalid token, 403 without role;
  never log `Authorization` headers or secrets; cap token size and clock-skew (`exp`).
- **Upload size / disk safety.** Default max upload 1 GiB (`PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES`);
  stream multipart to a temp file on the same data filesystem, compute SHA-256 while
  streaming, reject early on `Content-Length` > limit (`413 payload_too_large`); fsync then
  rename into `packages/<app_id>/<version>/<app_id>-<version>.gpk`; verify/optimistic
  checks before finalise; never overwrite a published blob in place. Check free space
  before rename; clean temp files on error and periodically.
- **State machine.** Uploading creates `draft`; `POST .../publish` moves it to `published`
  and re-signs the catalog; `POST .../unpublish` removes it from the catalog (status
  `unpublished`); same `(app_id, version)` with same `sha256` is idempotent, a different
  `sha256` is `409 package_conflict`; catalog contains only `published` rows, all versions
  sorted by `(app_id, version)`; `generated_at` changes on each catalog change; catalog is
  regenerated from DB atomically (`catalog.json` on disk or in memory) and served with
  `Cache-Control: no-cache`.
- **`playos publish` is stdlib-only.** `playos-tools` CLI must not add third-party Python
  deps: build the multipart body with stdlib `urllib`/`http.client`; keep local-store v1
  behaviour byte-identical; for URLs require `--token` (or `PLAYOS_MARKETPLACE_TOKEN`),
  normalise trailing slashes, emit one `--json` object and existing 0/1/2 exit codes;
  map API errors (`error.code`) to CLI error codes (`unauthorized`, `forbidden_publisher`,
  `invalid_package`, `package_conflict`, `payload_too_large`, `not_found`, …); never print
  the token.
- **Package URL contract.** `catalog.items[].url` must be the stable public download URL
  built from `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL` (default `http://localhost:8080` locally,
  `https://store.playos.dev` on the VPS): `<base>/packages/<app_id>/<version>/<app_id>-<version>.gpk`.
  `marketplaced` serves `GET/HEAD /packages/...` from its data directory (range support,
  `Content-Type: application/octet-stream`, `ETag` = sha256) using the DB record to
  resolve safe relative paths; reject traversal and unknown paths. Caddy (S118) proxies
  `/packages/*` and `/api/v1/marketplace/*` to `marketplaced`.
- **CI/dev without Docker.** Add `.github/workflows/marketplace-verify.yml` running
  `go test ./...` (and `go vet`), plus `playos-tools` tests/checker for the Python CLI.
  Provide `playos-marketplace/deploy/docker-compose.dev.yml` (postgres + marketplaced +
  bind-mounted data dir) for local manual smoke; do not require Docker in CI.
- **Do not couple to the VPS.** S117 delivers the service image, env contract and dev
  compose; volume provisioning, DNS, TLS, Keycloak realm apply and public deployment are
  [Sprint 118](Sprint-118.md). Do not commit secrets, `.env`, generated keys or catalogs.

---

## Readiness review (2026-12-27)

Implementation-ready after these confirmations (no design blockers):

- **Toolchain/deps:** Go 1.22 (`golang-go` local; `actions/setup-go` `go-version: 1.22`
  in CI); module `github.com/PlayOS-Foundation/playos-marketplace` with `github.com/lib/pq
  v1.12.3` as the only third-party dependency (same as `playos-cloud`, `go.sum` copied).
  RS256 JWT/JWKS verification uses stdlib `crypto/rsa`, `crypto/sha256`, `crypto/x509`,
  `encoding/json` only — no JWT library. `internal/clock`/`nowFunc` seam for deterministic
  tests; no Docker required in unit tests (Postgres repo integration tests skip unless
  `TEST_DATABASE_URL` is set; handlers use an in-memory repository fake).
- **Exact API shapes (implemented in OpenAPI `api/marketplace-v1.yaml`):**
  - `GET /healthz` → `200 {"ok":true,"service":"marketplace"}` (`503` unavailable DB).
  - `GET /api/v1/marketplace/store` → `200 {"ok":true,"store_id":"official","name":"PlayOS Store","public_key":"<base64 32-byte Ed25519>","public_key_fingerprint":"<hex sha256>","catalog_url":"<base>/api/v1/marketplace/catalog.json","api_base":"<base>/api/v1/marketplace","status":"ok"}`.
  - `GET /api/v1/marketplace/catalog.json` → `200` canonical `catalog-v1` bytes (signature included; `Cache-Control: no-cache`; ETag sha256).
  - `GET /api/v1/marketplace/apps/{app_id}` → `200 {"ok":true,"app_id":"…","versions":[{"version","type","size","sha256","url","min_api","name?" ,"description?","icon_url?","published_at"}]}` (published only, sorted version; `404 not_found` when none).
  - `POST /api/v1/marketplace/packages` (`multipart/form-data`, part `file`) → `201 {"ok":true,"app_id","version","type","sha256","size","status":"draft","duplicate":false,"filename","download_url"}`; idempotent same `(app_id,version,sha256)` → `200` existing record with `"duplicate":true` and current status; conflict → `409 {"ok":false,"error":{"code":"package_conflict",…}}`.
  - `POST /api/v1/marketplace/packages/{app_id}/{version}/publish` (publisher owner or admin) → `200 {"ok":true,"app_id","version","status":"published","catalog_url","generated_at"}`; already published → idempotent `200`; unpublished→published regenerates catalog; `404` unknown.
  - `POST /api/v1/marketplace/packages/{app_id}/{version}/unpublish` → `200 {"ok":true,"app_id","version","status":"unpublished","catalog_url"}`; idempotent; blob kept.
  - `GET /api/v1/marketplace/packages[?status=draft|published|unpublished]` (publisher/admin; publisher sees own, admin sees all) → `200 {"ok":true,"packages":[{app_id,version,type,sha256,size,api_version,architecture,min_api,name?,description?,icon_url?,status,publisher_id,publisher_name?,created_at,updated_at,published_at?}]}`.
  - `GET /api/v1/marketplace/packages/{app_id}/{version}` → published: public metadata; draft/unpublished: owner/admin only else `404 not_found`.
  - `GET/HEAD /packages/{app_id}/{version}/{filename}` → published package (`<app_id>-<version>.gpk`) or `icon.png` bytes; `200` with `Content-Type: application/octet-stream`/`image/png`, `ETag` sha256, range/HEAD via `http.ServeContent`; `404` for missing/unpublished/mismatched path.
  - Errors: `{"ok":false,"error":{"code","message"}}` with `unauthorized` 401, `forbidden_publisher` 403, `not_found` 404, `package_conflict` 409, `payload_too_large` 413, and 422 codes `invalid_package`/`invalid_signature`/`invalid_manifest`/`manifest_mismatch`/`unsupported_format`/`unsupported_type`/`api_too_new`/`arch_mismatch`/`size_mismatch`/`hash_mismatch`/`bad_merkle`/`unsafe_path`/`duplicate_path`/`manifest_missing`; `405 method_not_allowed`; `500 internal`/`store_key_unavailable`.
- **Upload validation specifics (mirror S93 `package.py`):** header required fields
  `format,app_id,type,version,api_version,architecture,installed_manifest,files,merkle_root,sig_alg`;
  `format=="gpk-1"`, `type=="game"`, `sig_alg=="ed25519"`, `merkle_root` 64 lowercase hex,
  `app_id` safe id (`^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`, no `..`), `version` safe
  filename component (`^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$`), `api_version` 1..max
  (default max 1 via `PLAYOS_MARKETPLACE_MAX_API_VERSION`), `architecture` allowed
  (`PLAYOS_MARKETPLACE_ARCHITECTURES` default `x86_64`), files non-empty, keys exactly
  `path,size,sha256`, paths sorted byte-wise, unique, safe relative (no leading `/`,
  `\`, control chars, empty/`.`/`..` segments), `manifest.json` present once; file size
  and SHA-256 checked while streaming; Merkle leaves `SHA256(path || 0x00 || blob)` paired
  left/right with odd carry; root == `merkle_root`; signature 64 bytes over
  `[0,sig_start)`; `installed_manifest.id == app_id`, manifest required fields
  `id,name,version,executable,api_version,architecture` validate (strings/non-empty,
  `api_version` int ≥1, `executable`/`icon` safe relative paths present in `files`), and
  the `manifest.json` blob bytes equal canonical JSON of `installed_manifest`; icon (if
  declared) is extracted to `<pkgdir>/icon.png` and exposed as
  `<base>/packages/<app_id>/<version>/icon.png` (`icon_url`); download URL
  `<base>/packages/<app_id>/<version>/<app_id>-<version>.gpk`.
- **Key parsing:** `PLAYOS_MARKETPLACE_STORE_KEY`/`_FILE` and
  `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS` accept 64-hex or base64 (raw 32 bytes; seed file
  may have trailing newline); default allowed pubkey is the S93 dev key
  `ac908bc7d69f3a582c2f62c54b231a9ff2b9814983af3355cffc11473e0cc05d`; store seed never
  logged; startup logs store id/name/public key fingerprint only.
- **Keycloak realm client:** `playos-publisher` is a confidential service-account client
  (`serviceAccountsEnabled:true`, `publicClient:false`, `standardFlowEnabled:false`,
  `defaultClientScopes` includes `roles`/`service_account`); its secret comes from
  `PUBLISHER_CLIENT_SECRET` in `identity/.env` (not committed) and
  `identity/scripts/apply-secrets.sh` injects it and maps the realm role `publisher` to
  the service-account user; `render-realm.sh`/`apply-realm.sh` unchanged otherwise;
  update `identity/.env.example` placeholder and `docs/identity-selfhost.md` (or a short
  publisher auth section).
- **SDK publish contract:** `playos publish --store <http(s)-url> --token <t> [--no-publish] [--json] <file.gpk>`
  (token fallback `PLAYOS_MARKETPLACE_TOKEN`); store base normalised (strip trailing `/`;
  accept either `https://host` or `https://host/api/v1/marketplace`); streams multipart
  request with stdlib `http.client` (no third-party deps), `Authorization: Bearer`;
  on response `draft` and not `--no-publish`, calls the publish endpoint; JSON result
  `{"ok":true,"store":<base>,"app_id","version","sha256","size","status","catalog_url","filename","download_url"}`;
  errors map 401→`unauthorized`, 403→`forbidden_publisher`, 409→`package_conflict`,
  413→`payload_too_large`, 404→`not_found`, 400/422→the server's validation code when in
  the stable list else `invalid_package`, network/5xx→`store_error` (exit 1; usage 2);
  token never printed; local-directory publish unchanged; `--token` with a local store is
  a usage error (`usage`); update `test_playos_pkg.py` expectations (`publish_hosted_unsupported`
  is retired) and add fake-HTTP-server tests; update `docs/packaging.md`, `docs/sdk.md`,
  `tools/check-sdk-docs.sh` tokens (`--no-publish`, `--token`, `api/v1/marketplace`) and CI
  if useful.
- **Golden fixtures/tests:** commit small `.gpk` fixture(s) under
  `playos-marketplace/internal/gpk/testdata/` generated by `playos pkg package` with a
  fixed test key (document provenance + seed in test file, not production key), plus a
  canonical catalog golden generated by Python `playos_cli.store` to cross-check
  `internal/catalog` bytes/signature; Go tests cover negative cases (tampered header/blob/
  sig/merkle/manifest, unsafe/duplicate paths, wrong arch/api, oversized upload).
  `Dockerfile` is at the repo root (not `deploy/Dockerfile`) to match Sprint 118 compose.

## Paste-ready agent prompt

```text
You are implementing Sprint 117 — API-First Marketplace Publishing Service.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-117.md (complete
contract, decisions and gotchas). Also read playos-spec/src/{marketplace,store-tooling,
package-format,store-client}.md, playos-spec/schemas/{catalog-v1,gpk-header-v1,
game-manifest-v1}.json, playos-tools/sdk/py/playos_cli/{package,store,cli,errors}.py,
playos-marketplace/AGENTS.md, playos-cloud/AGENTS.md, playos-cloud/docs/cloud-services-selfhost.md,
playos-cloud/identity/{docker-compose.yml,proxy/Caddyfile,.env.example,realm/playos-realm.json},
and Sprint-93/Sprint-109/Sprint-118/Sprint-24.

WORK ISOLATED: implement the Go service in playos-marketplace, the hosted publish path and
tests/docs in playos-tools, the spec contract updates in playos-spec, and the Keycloak
publisher client in playos-cloud/identity/realm. Do not deploy to the VPS (Sprint 118) and do
not implement the device store worker/shell screen (Sprint 24).

DELIVERABLE: marketplaced (upload authenticated with a Keycloak access token holding the
publisher/admin role; GPK1 verify + filesystem object storage + Postgres metadata; draft/
publish/unpublish; public store metadata, signed catalog-v1, package download endpoints;
stable error codes; Dockerfile; dev compose; OpenAPI; Go tests incl. Python cross-checks)
and `playos publish --store <https-url> --token T [--no-publish] [--json] <file.gpk>` with
tests. Follow the locked decisions and gotchas in the sprint. Run `go test ./...`, the
playos-tools unit tests and `tools/check-sdk-docs.sh`. Commit per task.
```

---

## Decisions locked

1. **Service home and stack:** `marketplaced` is a Go 1.22 module in `playos-marketplace`
   (`github.com/PlayOS-Foundation/playos-marketplace`), `cmd/marketplaced` +
   `internal/{gpk,catalog,storage,market,auth,httpapi}` + embedded SQL migrations +
   `api/marketplace-v1.yaml`, styled after `playos-cloud` services (`lib/pq` + stdlib;
   `github.com/lib/pq` is the only DB dependency). It listens on `:8080`, exposes
   `/healthz`, and reads config only from env/files.
2. **Storage is a pluggable interface with a filesystem driver for v1:** package bytes live
   under `PLAYOS_MARKETPLACE_DATA_DIR` (default `/srv/marketplace` on the VPS; local
   `./data` in dev) at `packages/<app_id>/<version>/<app_id>-<version>.gpk`; temp uploads
   under `<data>/tmp` on the same filesystem; atomic `fsync` + rename. Metadata lives in
   Postgres (`playos_marketplace`). An S3/R2 driver can be added later without API change;
   do not add MinIO/S3 to v1.
3. **Public URL layout (default `https://store.playos.dev`, configurable via
   `PLAYOS_MARKETPLACE_PUBLIC_BASE_URL`):**
   - `GET /api/v1/marketplace/store` → `{"store_id","name","public_key","catalog_url","api_base","status"}` (public)
   - `GET /api/v1/marketplace/catalog.json` → signed `catalog-v1` document (public)
   - `GET/HEAD /packages/<app_id>/<version>/<app_id>-<version>.gpk` → package bytes (public, range/ETag)
   - `GET /api/v1/marketplace/apps/<app_id>` → published versions/metadata (public)
   - `POST /api/v1/marketplace/packages` → multipart upload (`file`) + verify + store, status `draft` (publisher/admin)
   - `POST /api/v1/marketplace/packages/<app_id>/<version>/publish` → status `published` + re-sign catalog (owner publisher or admin)
   - `POST /api/v1/marketplace/packages/<app_id>/<version>/unpublish` → remove from catalog (owner publisher or admin)
   - `GET /api/v1/marketplace/packages` and `GET .../packages/<app_id>/<version>` → metadata; own drafts for publishers, all for admin
   - `GET /healthz` → `{"ok":true}`
   JSON error envelope `{"ok":false,"error":{"code","message"}}`; list of stable codes in
   Design/Acceptance. `store_id` default `official`, name `PlayOS Store` (env-overridable).
4. **Signing keys:** package uploads must verify against one of
   `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS` (comma-separated 64-hex or base64 raw 32-byte
   Ed25519 public keys; default S93 dev platform key `ac908bc7…` for alpha; a publisher
   key store is future work). Catalog is signed with `PLAYOS_MARKETPLACE_STORE_KEY`
   (64-hex or base64 32-byte Ed25519 seed; file path also accepted via
   `PLAYOS_MARKETPLACE_STORE_KEY_FILE`, mode 0600); public key served at `/store` and
   logged at startup without the seed. Server-side package re-signing is **not** v1.
5. **Auth:** Keycloak OIDC access tokens (RS256) validated against
   `PLAYOS_MARKETPLACE_JWKS_URL` and `PLAYOS_MARKETPLACE_ISSUER`; allowed `azp`/`aud` from
   `PLAYOS_MARKETPLACE_CLIENTS` (default `playos-web,playos-publisher`); require
   `publisher` or `admin` in `realm_access.roles`; `playos-cloud/identity/realm/playos-realm.json`
   gains a confidential service-account client `playos-publisher` with the `publisher`
   role and `roles` scope (client secret supplied via env; never committed).
6. **Publish flow / state:** upload = verify + store as `draft`; `publish` = `published`
   (catalog regenerated/signed); `unpublish` = `unpublished` (catalog regenerated; blob
   retained for now, GC/reserved delete not v1); same `(app_id, version)` + same `sha256`
   is idempotent (`200`/existing record), different `sha256` → `409 package_conflict`;
   catalog contains published rows only, sorted by `(app_id, version)`, all versions
   included; catalog `generated_at` UTC seconds (`SOURCE_DATE_EPOCH`/`--` not needed;
   deterministic tests can pin via env `PLAYOS_MARKETPLACE_CATALOG_TIME`).
7. **SDK publisher path:** `playos publish --store <https-url> --token <token> <file.gpk>
   [--no-publish] [--json]` (and `PLAYOS_MARKETPLACE_TOKEN` env fallback) uploads via
   multipart to `<store>/api/v1/marketplace/packages` and (unless `--no-publish`) calls
   `publish`; prints one JSON object `{ok, store, app_id, version, sha256, status,
   catalog_url}`; v1 local-store behaviour and exit codes (0/1/2) stay unchanged; new
   hosted-only codes: `unauthorized`, `forbidden_publisher`, `invalid_package`,
   `package_conflict`, `payload_too_large`, `not_found`, `store_error`.
8. **Out of scope:** payments, accounts for downloaders, ratings/reviews, moderation UI,
   delta downloads, publisher-owned signing keys/production platform key ceremony
   (documented as a future ADR), on-device worker/shell (S24), VPS provisioning/DNS/TLS
   (S118). No image/rootfs changes.

---

## Design

### Service layout

```text
playos-marketplace/
  go.mod / go.sum
  cmd/marketplaced/main.go          # config, migrate, serve, graceful shutdown
  internal/config/                  # env parsing, validation, redaction
  internal/gpk/                     # GPK1 parser/verifier + manifest checks (streaming)
  internal/catalog/                 # canonical JSON + Ed25519 catalog build/sign/verify
  internal/storage/                 # Store interface + filesystem driver (atomic put/open/stat/delete-temp)
  internal/market/                  # Postgres repository (packages, statuses, versions), migrations
  internal/auth/                    # Keycloak JWKS/RS256 validation, role check
  internal/httpapi/                 # handlers, multipart upload, error envelope, download/range
  internal/market/migrations/0001_marketplace.sql  # packages table, indexes, unique(app_id, version)
  api/marketplace-v1.yaml           # OpenAPI 3.0.3 (paths/auth/schemas/errors)
  deploy/docker-compose.dev.yml     # postgres + marketplaced + ./data volume (manual smoke)
  Dockerfile                        # multi-stage golang:1.22-alpine -> alpine:3.20 (matches playos-cloud style)
  docs/selfhost.md                  # local/self-host runbook (S118 links VPS guide)
  .github/workflows/marketplace-verify.yml   # go vet/test + build
```

### Data model (Postgres `playos_marketplace`)

`packages`: `id bigserial pk`, `app_id text not null`, `version text not null`,
`type text not null default 'game'`, `sha256 text not null`, `size_bytes bigint not null`,
`api_version int not null`, `architecture text not null`, `min_api int not null`,
`name text`, `description text`, `icon_url text`, `manifest jsonb not null`,
`publisher_id text not null` (Keycloak `sub`), `publisher_name text` (optional
`preferred_username`), `status text not null check in ('draft','published','unpublished')`,
`storage_path text not null`, `created_at timestamptz not null default now()`,
`updated_at timestamptz not null default now()`, `published_at timestamptz`,
`UNIQUE(app_id, version)`. No email/password/token columns. Index `(status, app_id,
version)`. Migrations embedded and applied idempotently at startup (or `-migrate` flag).

### Upload verification (must match Part X/S93 exactly)

1. `Content-Length`/stream cap ≤ `PLAYOS_MARKETPLACE_MAX_UPLOAD_BYTES` (default
   1073741824); stream multipart file to `<data>/tmp/upload-*`, hashing SHA-256; on error
   remove temp and return `payload_too_large` (413) or `invalid_package` (422).
2. Parse `GPK1` header with the same bounds as `package.py`: magic, u32 LE header length
   (≤ 16 MiB), canonical JSON header (`format == "gpk-1"`, `type == "game"` for v1,
   required fields per `gpk-header-v1.json`), `files` entries, `merkle_root`,
   `installed_manifest`, `sig_alg == "ed25519"`, exact file size matches header+blobs+sig;
   reject duplicate/absolute/`..`/backslash/control paths.
3. Compatibility: `api_version`/`min_api` ≥ 1 and ≤ configured max (default 1);
   `architecture` in allowed set (`x86_64`, default only `x86_64`).
4. Signature: verify 64-byte raw Ed25519 over `[0, sig_start)` with each allowed pubkey;
   record the matching key fingerprint; failure → `invalid_signature` (422).
5. Per-file SHA-256 + Merkle root (leaves `SHA256(path || 0x00 || blob)`, binary/deterministic
   merge per `package.py`/`package-format.md`) → `hash_mismatch`/`bad_merkle` (422).
6. `manifest.json` blob bytes == canonical JSON of `installed_manifest` and
   `installed_manifest.id == app_id`; manifest validated for required fields/types/paths
   (`invalid_manifest`/`manifest_mismatch`); `icon` in files if declared (`icon_url` for
   the catalog can be `<public_base>/packages/...` or omitted in v1; if an icon exists in
   the package expose `icon_url` = `<public_base>/packages/<app>/<ver>/<icon>`? Keep simple:
   if manifest has `icon`, copy/extract it to the same package dir as `icon.png` and set
   `icon_url`; must stay inside the storage dir and be served by `/packages/...`).
7. On success: atomic rename to final storage path, insert DB row (`draft`), respond `201
   {"ok":true,"app_id","version","sha256","size","status":"draft","store_id"}`. On any
   failure remove temp; reject if `(app_id, version)` exists with a different sha
   (`409 package_conflict`) or is already published (idempotent same sha → `200` with
   existing status? Return `200` with existing record and `"duplicate":true`; document).

### Catalog generation

Read published rows ordered `app_id, version`; build `catalog-v1` object with
`catalog_version:1`, `store_id`, `generated_at` UTC, items `{app_id,type,version,size,sha256,
url,min_api,name?,description?,icon_url?}` where `size` = `.gpk` bytes, `sha256` = `.gpk`
file digest, `url = <public_base>/packages/<app_id>/<version>/<app_id>-<version>.gpk`.
Serialize canonical JSON with `signature:""` placeholder omission rule exactly like
`store.py`: canonical bytes of the dict **without** `signature`, sign with Ed25519 store
seed, then attach base64 `signature` to the served document (the served JSON can be
pretty or canonical but signature is over the canonical object with `signature` omitted —
match `store.py`/`store verify` byte semantics). Cache the signed catalog bytes; regenerate
atomically on publish/unpublish; `ETag`/`Cache-Control: no-cache`.

### Auth

`Authorization: Bearer <access token>` — validate JWT header `alg=RS256`, signature against
JWKS (kid match, cache with refresh on unknown kid), `iss == PLAYOS_MARKETPLACE_ISSUER`,
`exp`/`nbf` with 60 s skew, `azp` or `aud` in allowed clients, `realm_access.roles`
contains `publisher` or `admin`. Publisher identity = `sub`; admin = `admin` role.
Missing/invalid token → 401 `unauthorized`; valid token without role → 403
`forbidden_publisher`; non-owner publisher trying to publish/unpublish another
publisher's item → 403 `forbidden_publisher` (admin allowed). Tests use generated RSA
keys + `httptest` JWKS.

### HTTP contract summary (full schema in `api/marketplace-v1.yaml`)

| Method | Path | Auth | Result |
|---|---|---|---|
| GET | `/healthz` | none | `{"ok":true}` |
| GET | `/api/v1/marketplace/store` | none | store metadata + base64 public key + catalog URL |
| GET | `/api/v1/marketplace/catalog.json` | none | signed `catalog-v1` |
| GET | `/api/v1/marketplace/apps/{app_id}` | none | published versions (metadata) |
| GET/HEAD | `/packages/{app_id}/{version}/{file}` | none | package/icon bytes, range + ETag |
| POST | `/api/v1/marketplace/packages` | publisher/admin | multipart `file`; verify/store draft |
| POST | `/api/v1/marketplace/packages/{app_id}/{version}/publish` | owner/admin | publish + catalog |
| POST | `/api/v1/marketplace/packages/{app_id}/{version}/unpublish` | owner/admin | unpublish + catalog |
| GET | `/api/v1/marketplace/packages` | publisher/admin | list own (admin: all), filters `status` |
| GET | `/api/v1/marketplace/packages/{app_id}/{version}` | owner/admin or public if published | metadata |

Error codes: `unauthorized` (401), `forbidden_publisher` (403), `not_found` (404),
`package_conflict` (409), `payload_too_large` (413), `invalid_package`,
`invalid_signature`, `unsupported_format`, `api_too_new`, `arch_mismatch`, `size_mismatch`,
`hash_mismatch`, `bad_merkle`, `manifest_mismatch`, `invalid_manifest`, `unsafe_path`
(422), `store_key_unavailable`/`internal` (500). JSON error body
`{"ok":false,"error":{"code","message"}}`.

### SDK `playos publish` v2

- `store.py`/`cli.py`: if `--store` is `http://` or `https://`, require token
  (`--token` > `PLAYOS_MARKETPLACE_TOKEN`; else exit 2 `usage`), POST multipart
  `file=<gpk>` to `<base>/api/v1/marketplace/packages`; unless `--no-publish`, POST
  `<base>/api/v1/marketplace/packages/<app_id>/<version>/publish` (app_id/version parsed
  from the upload response); print JSON (or text) with `catalog_url`; preserve local
  directory behaviour. HTTP errors parse the JSON `error.code` and map to CLI error
  (exit 1; usage 2). No third-party dependencies; add tests with a fake HTTP server
  (auth header, multipart body bytes/sha, success, 401/403/409/413/422 mapping, token not
  printed), and update `docs/packaging.md` (`playos publish` hosted v2) and checker tokens
  (`tools/check-sdk-docs.sh`) and maybe `.github/workflows/sdk-verify.yml` (no exported SDK).

### Spec/doc updates

- `marketplace.md`: replace "hosted service future" wording in §7/§10/§11 with the hosted
  API (endpoints, auth roles, store key, package URLs, state machine, limits) and note
  official store v1 = hosted `store.playos.dev` (S118); keep static stores supported for
  community/LAN.
- `store-tooling.md` §6: document `playos publish --store <url> --token` v2 (drop
  `publish_hosted_unsupported` for the implemented operation), auth/error mapping and
  examples.
- `store-client.md`: note catalog URL/download URLs are ordinary HTTPS URLs (no schema
  change); tags/updates unaffected.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | New Go module: `marketplaced` service (GPK1 verifier, canonical catalog + store-key signing, filesystem storage, Postgres repo/migrations, Keycloak JWT auth, HTTP API, download/range), OpenAPI YAML, Dockerfile, dev compose, self-host docs, Go tests + CI workflow. |
| `playos-tools` | `playos publish --store <url> --token` hosted v2 in `sdk/py/playos_cli/` (stdlib multipart), JSON/error mapping, fake-server tests, docs (`docs/packaging.md`, `docs/sdk.md`), `tools/check-sdk-docs.sh`, CI if needed. |
| `playos-spec` | `marketplace.md` hosted API + official-store wording, `store-tooling.md` publish v2, `store-client.md` URL note; Sprint 117 status/Result, roadmap/SUMMARY. |
| `playos-cloud` | `identity/realm/playos-realm.json` adds `playos-publisher` service-account client (role `publisher`, `roles` scope) + docs snippet; no compose/Caddy/VPS change (Sprint 118). |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S117-T1 | Spec + API contract: update `marketplace.md`/`store-tooling.md`/`store-client.md`, add `api/marketplace-v1.yaml` OpenAPI, env/config table and error codes | `playos-spec`, `playos-marketplace` | done |
| S117-T2 | Go GPK1 verifier + manifest checks and canonical catalog build/sign libraries; fixtures from `playos pkg`, cross-check catalog with `playos store verify` | `playos-marketplace` | done |
| S117-T3 | Service skeleton: config, Postgres migrations/repository, filesystem storage driver (atomic put/temp/range), Dockerfile, dev compose, `/healthz` | `playos-marketplace` | done |
| S117-T4 | HTTP API: Keycloak JWKS/RS256 auth + role checks, multipart upload/verify/store, publish/unpublish, store/catalog/apps/packages/download endpoints, error envelope; handler/unit tests | `playos-marketplace` | done |
| S117-T5 | Keycloak `playos-publisher` client/service account in realm template + apply docs/scripts; self-host docs (`docs/selfhost.md`); CI `marketplace-verify.yml` | `playos-cloud`, `playos-marketplace` | done |
| S117-T6 | SDK `playos publish` hosted v2 (`--store URL --token`, `--no-publish`, `--json`), fake-server tests, docs/checker/CI updates | `playos-tools` | done |
| S117-T7 | Close-out: result write-up, pins, roadmap/SUMMARY/STATUS, result evidence | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `marketplaced` runs locally via `deploy/docker-compose.dev.yml` (or binary +
   Postgres) and serves `/healthz`, `/api/v1/marketplace/store`, signed
   `/api/v1/marketplace/catalog.json`, `/api/v1/marketplace/apps/<id>`, and package
   downloads with range/ETag; data directory is configurable and only touched under
   `<data>/tmp`/`packages/`.
2. A valid dev-key-signed `.gpk` uploaded with a `publisher` or `admin` Keycloak token is
   verified (all Part X checks) and stored as `draft`; publish makes it appear in the
   signed catalog (signature verified independently by `playos store verify` semantics);
   unpublish removes it; `sha256`/size in the catalog match the uploaded file.
3. Rejections are stable and covered by tests: missing/invalid token 401, non-publisher
   role 403, tampered header/blob/Merkle/signature/manifest, unsafe paths, wrong
   arch/api, oversized upload 413, same app/version with a different sha 409; token and
   store seed are never logged or returned.
4. `go test ./...` (unit + handler tests with fake JWKS/Postgres interfaces and fixtures
   generated by `playos pkg`) passes; `go vet ./...` clean; CI workflow green;
   `playos-tools` tests and `tools/check-sdk-docs.sh` pass.
5. `playos publish --store <url> --token T [--no-publish] [--json] file.gpk` uploads and
   publishes against a fake/real `marketplaced`, returns one JSON object with
   `app_id/version/sha256/status/catalog_url`, maps API errors to CLI codes, and keeps
   local-store `publish` behaviour unchanged (tests cover both).
6. Spec/docs updated (`marketplace.md`, `store-tooling.md`, `store-client.md`), OpenAPI
   matches implemented routes, Keycloak realm gains `playos-publisher` with `publisher`
   role, and Result/pins/roadmap records evidence and commits.

---

## Test Strategy

- **Host/Go (`go test ./...`, `go vet`):** GPK1 parser/verify fixtures generated by
  `playos pkg` (valid, tampered header/blob/signature/merkle/manifest, path traversal,
  oversized), canonical catalog bytes/signature cross-checked against
  `playos_cli.store`/`playos store verify`, JWT auth tests with generated RSA keys/JWKS,
  handler tests for upload/publish/unpublish/catalog/download/errors with in-memory/FS
  storage and a repository fake.
- **Host/Python:** `playos-tools` unit tests (`test_playos_device`/`test_playos_pkg`/
  `test_playos_cli` + new hosted publish tests with a fake HTTP server), checker,
  `python3 -m py_compile`; no exported SDK required.
- **Integration (manual/local, not CI):** `deploy/docker-compose.dev.yml`, real Postgres
  migrations, `playos publish --store http://localhost:8080 --token <test token>` with a
  dev-signed `.gpk`; `curl` catalog/download; verify catalog with `playos store verify`/
  host script.
- **VPS/device:** none in S117 — S118 deploys on `store.playos.dev` and does public smoke;
  S24-T10 validates the device client against the hosted store.

---

## Risks

| Risk | Mitigation |
|---|---|
| Catalog canonical JSON/signature mismatch with existing Python tooling | Dedicated Go canonical encoder + cross-check tests with `playos store verify` fixtures; keep catalog values integer/string only |
| GPK1 verifier diverges from S93 | Mirror `package.py` bounds/order and reuse fixtures; reject unknown formats; stream hashing; add negative matrix |
| Store key/seed or tokens leak | Env/file-only seed (`PLAYOS_MARKETPLACE_STORE_KEY_FILE`, 0600), redacted logs, never return seed, token redaction tests; docs for custody |
| Alpha uses the shared dev package key (anyone with it can sign accepted packages) | Document explicitly in sprint/API docs; allowed-pubkey env is configurable; production publisher keys/key ceremony are a future ADR before external onboarding |
| Large uploads exhaust RAM/disk on VPS | Stream to disk with caps (1 GiB default), free-space check, temp cleanup; volume provisioning/sizing is S118 |
| Publisher auth scope drift | RS256-only JWKS validation, issuer/audience allowlist, `publisher`/`admin` role check, negative tests; `playos-publisher` client has only `publisher` role |
| Service blocks on DB/storage errors | Health/readiness checks, timeouts, clean 5xx codes; idempotent state transitions; tests for conflicts |
| Scope creep into VPS/DNS/device work | S117 stops at image/dev compose; S118 owns volume/DNS/TLS/deploy; S24 owns device client |

---

## Result

**Closed:** 2026-12-27 — API-first marketplace service implemented and verified on host/CI
and in a local Docker/Postgres smoke; VPS storage/deployment remains Sprint 118.

**Commits:** `playos-marketplace` `33dea1e` (new Go 1.22 `marketplaced` service, API,
OpenAPI, Dockerfile, dev compose, self-host docs, fixtures, CI), `playos-tools` `6cb1037`
(`playos publish --store <url> --token` hosted v2, tests/docs/checker), `playos-cloud`
`c0be5ac` (`playos-publisher` service-account client + `PUBLISHER_CLIENT_SECRET` apply
mapping + docs), `playos-spec` (this close-out + `marketplace.md`/`store-tooling.md`/
`store-client.md` hosted API contract); pins updated in `playos-refdistro/versions.lock`.

**What changed**

- `playos-marketplace` (`33dea1e`): Go module `github.com/PlayOS-Foundation/playos-marketplace`
  (`github.com/lib/pq` only, Go 1.22):
  - `internal/gpk`: GPK1 parser/verifier mirroring S93 (`package.py`) — strict header
    schema/paths/sort, streaming Ed25519 verification over the signed range
    (`internal/ed25519stream`; RFC 8032 with streaming SHA-512 for large packages), per-file
    SHA-256/Merkle/canonical manifest, API/architecture checks, icon extraction, stable
    error codes.
  - `internal/catalog` + `internal/canonical`: Python-compatible canonical JSON and
    `catalog-v1` build/sign/verify with the store key; committed Python-generated golden
    (`testdata/catalog.json`, byte-identical in Go tests; Python `store.validate_catalog` +
    signature verify pass).
  - `internal/market`: PostgreSQL repository + embedded migration `0001_marketplace.sql`
    (`packages` table, statuses draft/published/unpublished, unique `(app_id, version)`,
    indexes) and in-memory test repository; `internal/storage`: filesystem store
    (`packages/`, `tmp/`, atomic rename, regular-file/symlink checks); `internal/auth`:
    Keycloak RS256 JWT validation against JWKS (issuer, exp/nbf skew, `azp`/`aud`
    allowlist, `publisher`/`admin` roles, rotation refresh, unavailable errors);
    `internal/config`: full env contract/validation (store key hex/base64/file, allowed
    pubkeys, upload/API/architecture limits).
  - `internal/httpapi`: `/healthz`, `/api/v1/marketplace/store`, signed `/catalog.json`,
    `/apps/{app_id}`, `GET/HEAD /packages/{app_id}/{version}/{file}` (ServeContent
    range/ETag), publisher upload (`multipart file` → verify → draft → atomic store),
    publish/unpublish (owner/admin, catalog re-sign), list/detail ownership; JSON error
    envelope with stable codes (401/403/404/409/413/422/500).
  - `cmd/marketplaced` (config, migrations, catalog init, graceful HTTP), `Dockerfile`,
    `deploy/docker-compose.dev.yml` (Postgres + marketplaced + `./data`; port override via
    `PLAYOS_MARKETPLACE_PORT`), `api/marketplace-v1.yaml`, `docs/selfhost.md`,
    `.github/workflows/marketplace-verify.yml` (gofmt/vet/test/build).
- `playos-tools` (`6cb1037`): `playos publish --store <http(s)-url> --token <t>
  [--no-publish] [--json] <file.gpk>` (or `PLAYOS_MARKETPLACE_TOKEN`) with stdlib streaming
  multipart upload and publish call; error mapping (`unauthorized`, `forbidden_publisher`,
  `not_found`, `package_conflict`, `payload_too_large`, server validation codes,
  `invalid_package`, `store_error`); local-directory publish unchanged; `--token` with a
  local store and URL without token are usage errors (exit 2); new
  `sdk/tests/test_playos_publish_hosted.py` (fake HTTP server, env token, `--no-publish`,
  URL suffix, error/unreachable matrix); docs `docs/packaging.md`/`docs/sdk.md` and checker
  tokens updated.
- `playos-cloud` (`c0be5ac`): `identity/realm/playos-realm.json` adds the confidential
  `playos-publisher` service-account client (roles service_account, `publisher` realm role);
  `identity/scripts/apply-secrets.sh` injects `PUBLISHER_CLIENT_SECRET` and maps the
  `publisher` realm role; `.env.example` + `docs/identity-selfhost.md`/`identity-vps-deploy.md`
  updated; rendered realm validates with jq and contains the client (scopes
  `roles`/`service_account`).
- `playos-spec`: `marketplace.md` §7.1 hosted API contract + §11 hosting table (official
  v1 = `store.playos.dev`), `store-tooling.md` §6 hosted publish v2, `store-client.md` URL
  note; this Result/roadmap.

**Verification**

- Go: `go vet ./...`, `gofmt -l` clean, `go test ./...` passes (packages: canonical,
  keys, catalog, ed25519stream, gpk, config, auth, market, storage, httpapi); tests cover
  Python-generated `.gpk` fixture (valid + tamper/wrong-key/arch/api/oversize negatives),
  synthetic negative matrix (paths/format/type/manifest/merkle/hash/signature/duplicates),
  canonical-catalog golden equality + signature verify, JWT/JWKS valid/admin/player/
  expired/issuer/client/wrong-key/rotation/unavailable, full upload → draft → publish →
  signed catalog → download (GET/HEAD/Range/icon) → unpublish lifecycle, idempotency,
  conflict, ownership/admin matrix, validation/oversize errors, temp cleanup, catalog
  ordering, admin upload/list.
- PostgreSQL integration: `TEST_DATABASE_URL=… go test ./internal/market -run
  TestPostgresRepository` passes against `postgres:16-alpine` (idempotent migrations
  twice, insert/get/conflict/status/list/published ordering).
- Docker: `docker build -t playos-marketplaced:s117 .` succeeds; dev compose smoke
  (`PLAYOS_MARKETPLACE_PORT=18080`) returned `{"ok":true,"service":"marketplace"}`,
  `/store` metadata with store public key/fingerprint and an empty signed `catalog.json`
  accepted by Python `playos_cli.store.validate_catalog`; container/volume cleaned up.
- SDK CLI: `python3 -m unittest discover -s sdk/tests` → **94 tests OK** (7 new hosted
  publish tests + updated local publish error tests); `bash tools/check-sdk-docs.sh` →
  **320 checks, 0 failures**; `python3 -m py_compile`.
- Cross-checks: the Python-built `.gpk` fixture verifies in Go; the Go catalog output is
  byte-identical to the Python golden and verifies with `playos_cli.store` signature
  verification.
- CI: `playos-marketplace` `marketplace-verify` run **52121360505** success;
  `playos-tools` `sdk-verify` run **52121363547** success.
- **Parked:** VPS volume/DNS/TLS/Keycloak apply/deploy and live public smoke are Sprint
  118; a live `auth.playos.dev` publisher-token E2E is not run yet (handler tests use a
  generated RSA/JWKS and dev-token JWT fixtures; the realm client is template/script
  verified only); production publisher-key signing/key ceremony is future ADR work;
  moderation/payments/on-device store client (S24/S119); S3/R2 storage driver and
  multi-instance concurrency are out of v1.
