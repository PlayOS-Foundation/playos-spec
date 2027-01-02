# Part XI — Cloud and Marketplace

> **Status:** v1 — host store tooling (package/store/publish) implemented in
> Sprint 93 (`playos pkg`, `playos store`, `playos publish`); P2 device client specified
> in Sprint 24; API-first hosted service implemented in Sprint 117 (`marketplaced`,
> `playos publish --store <url> --token`) and VPS deployment in Sprint 118 (official
> store `store.playos.dev`). This chapter specifies the marketplace
> *contracts* (catalog, multi-store, entitlements, publishing). Implementation
> belongs to `playos-marketplace` and the client surface in
> [`store-client.md`](store-client.md). **v1 scope: free content only — no
> payments, no billing, no DRM.**

## 1. What the marketplace is

The PlayOS Marketplace is the open platform for **publishing, discovering,
installing, and updating** PlayOS content (games, themes, developer content).
It is governed by the five golden rules in `playos-marketplace/AGENTS.md`:

1. **SDK-first** — publish without owning a device.
2. **Multiple store sources** — official, community, OEM, private, LAN.
3. **Self-hostable** — a store can be run by communities, OEMs, individuals.
4. **Spec-first** — package, signing, entitlements, catalog are specified here.
5. **Trust** — verify signatures; respect permissions and the trust model.

## 2. Trust model

The store is a *discovery and integrity* layer, not a code-execution gate.

```
publisher ──SDK──▶ .gpk (signed by platform key)
                      │
store ──▶ catalog.json (signed by store key)
                      │
device ──▶ verify catalog (store key) ──▶ verify .gpk (platform key) ──▶
           install ──▶ run inside the existing untrusted-game sandbox
```

- **Platform key** (Sprint 12 `game_key.h`) signs every `.gpk`. A mirrored,
  compromised or malicious catalog cannot inject content the platform key did
  not sign.
- **Store key** (per-store Ed25519 public key, held in the store source record)
  signs the catalog, protecting the index itself from tampering.
- **Safety does not depend on signatures.** Installed content still runs as the
  untrusted game uid with Landlock + seccomp (security model §trust zones). The
  signature establishes *provenance and integrity*; the sandbox establishes
  *safety*.

## 3. Store source model

A store source is a small record held by the client:

```json
{ "store_id": "official", "name": "PlayOS Store",
  "catalog_url": "https://store.playos.dev/api/v1/marketplace/catalog.json",
  "public_key": "iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo=" }
```

- `public_key` is a standard-base64 (or 64-hex) 32-byte Ed25519 public key; the
  canonical stored form is base64.
- Client config: `/data/config/stores.json` — a JSON **array** of such records
  (empty array is valid). The image bakes the official default seed at
  `/usr/share/playos/stores-default.json`; init seeds it into `/data/config/stores.json`
  only when that file does not exist (never overwriting user edits or a removal).
  The official record above is the exact S118 deployed value (`store.playos.dev`,
  public key fingerprint `5117d76edb50b0395a75f6dd681603e644af9a302302a5e140362adf9bf261fe`).
- Users may add community/OEM/private/LAN stores and remove the official store through
  the client API; source list/add/remove are validated (non-empty safe IDs, HTTPS
  unless the dev override, valid Ed25519 key, no duplicate `store_id`) and written
  atomically by the trusted client library.
- Store classes are policy labels (official/community/OEM/private/LAN), not
  different protocols; every store serves the same `catalog.json` contract.

## 4. Catalog format

Each store serves one signed catalog document:

```json
{
  "catalog_version": 1,
  "store_id": "official",
  "generated_at": "2026-09-27T08:00:00Z",
  "items": [
    {
      "app_id": "com.example.game",
      "type": "game",
      "version": "1.2.0",
      "size": 483001344,
      "sha256": "…sha256 of the .gpk…",
      "url": "https://cdn.example.com/com.example.game-1.2.0.gpk",
      "min_api": 1,
      "name": "Example Game",
      "description": "…",
      "icon_url": "https://cdn.example.com/com.example.game-icon.png"
    }
  ],
  "signature": "…Ed25519 over the canonical JSON with signature omitted…"
}
```

Rules:

- The document must satisfy `schemas/catalog-v1.json` (`additionalProperties:
  false`; required `catalog_version`, `store_id`, `generated_at`, `items`,
  `signature`; each item requires `app_id`, `type`, `version`, `size`, `sha256`,
  `url`, **`min_api`**, with optional `name`, `description`, `icon_url`). Items
  are sorted by `(app_id, version)`; `generated_at` is UTC
  `YYYY-MM-DDTHH:MM:SSZ` (`SOURCE_DATE_EPOCH`/`--generated-at` may pin it for
  reproducible CI catalogs).
- `signature` is the standard base64 encoding of the raw 64-byte Ed25519
  signature over the **canonical JSON** of the catalog with the `signature`
  field omitted: sorted keys (recursively), compact separators `,`/`:` no
  whitespace, UTF-8 (`ensure_ascii=False`), no trailing newline. A client
  verifies it with the source's `public_key` before showing anything. An
  initialized but unsigned store uses `signature: ""` (never accepted as valid).
- `sha256` is the hash of the **`.gpk` file**; the client re-verifies it after
  download regardless of TLS (trust = signature + hashes, not transport).
  `min_api` is the package header `api_version` the client must support.
- Catalog updates are whole-document; `catalog_version`/`generated_at` are for
  ordering and freshness display.
- Store tooling (`playos store add/sign-catalog/verify`, Sprint 93) writes and
  validates this exact document; see `store-tooling.md` and
  `playos-tools/docs/packaging.md`.

## 5. Discovery flow

1. User opens the Store and picks a source.
2. Client fetches `catalog_url` (HTTPS required; HTTP only with a dev override,
   as in Sprint 23).
3. Client verifies the catalog signature with the source's public key.
4. Client filters: `type` supported, `min_api` ≤ running `PLAYOS_API_VERSION`,
   `architecture` compatible.
5. Installed versions are compared against catalog versions → "Install" /
   "Update available".

## 6. Entitlements (v1 — free content)

v1 is free-content only and the device holds no platform private key, so
entitlements are **device-local, integrity-protected records** (not platform-key
signed):

```json
{ "v": 1, "app_id": "com.example.game", "grant": "free",
  "granted_at": "2026-09-27T08:00:00Z",
  "store_id": "official",
  "package_sha256": "…sha256 of the installed .gpk…",
  "mac": "…base64 HMAC-SHA256…" }
```

- `mac` = HMAC-SHA256 over the canonical JSON of the record with `mac` omitted,
  keyed by the 32-byte per-device key `/data/system/store-entitlement.key`
  (generated on first use, root-only `0600`). The key and records are root-owned;
  games cannot read or write them (Landlock + `/data/entitlements` `0700`).
- Installing a free item creates/replaces `/data/entitlements/<app_id>.json`;
  a successful update re-writes it with the new `package_sha256`/`granted_at`.
  The store worker requires a valid record for the same `app_id`/`store_id`
  before an update and returns `not_entitled` if it is missing/corrupt; installing
  fresh (or reinstalling an uninstalled app) creates the free grant again.
- Uninstall deletes only `/data/games/<app_id>/` and the entitlement record;
  saves and cache are kept.
- **Launch gating is deferred for v1 free content:** offline `/data/games/<app_id>`
  drop-in installs and store-installed games both launch through the unchanged
  init/sandbox path; entitlements are not a DRM mechanism. Paid/account-scoped
  entitlements (PlayOSUniverse P2) will add launch enforcement and server grants.
- **Revocation** in v1 = catalog removal; the client/shell may warn and offer
  uninstall, and forced remote uninstall is out of scope.

## 7. Publishing flow (SDK-first)

```
developer machine (no device required)
  playos sdk package   → app.gpk (deterministic, Part X)
  playos sdk sign      → app.gpk signed with the developer key …
  …or store-side signing: the SDK submits to the store, which re-signs with the
  platform key after review. Dev images accept the dev key directly.
```

- **v1 reference store** is a **static directory served over HTTPS**:

```
catalog.json                  (signed index)
com.example.game-1.2.0.gpk
com.example.game-icon.png
```

- This is self-hostable on GitHub Pages, nginx, or a LAN share — satisfying
  rule 3 with near-zero server code.
- `playos publish` (in `playos-tools`/SDK) regenerates and re-signs
  `catalog.json` after adding a package, or uploads to a hosted API-first store
  with `--store <https-url> --token <t>` (see §7.1).
- **API-first hosted service (Sprint 117):** `marketplaced` in
  `playos-marketplace` implements the P3 publishing/catalog API on top of the
  same `catalog-v1` contract and `catalog.json` signing key. It is deployed as
  the official store at `https://store.playos.dev` by Sprint 118; static stores
  remain fully supported for community/LAN use.

### 7.1 Hosted API-first store (Sprint 117)

`marketplaced` is a self-hostable Go service (PostgreSQL metadata + filesystem
object storage; byte delivery stays with the store/CDN, trust stays with the
signatures) with these public and publisher endpoints (full contract:
`playos-marketplace/api/marketplace-v1.yaml`):

- `GET /healthz`; `GET /api/v1/marketplace/store` (store id/name, base64 store
  public key, fingerprint, catalog URL, API base); `GET
  /api/v1/marketplace/catalog.json` (canonical, store-key-signed `catalog-v1`,
  unchanged by Sprint 132); `GET
  /api/v1/marketplace/deltas.json` (canonical, store-key-signed `deltas-v1`,
  §7.2); `GET /api/v1/marketplace/apps/{app_id}`; `GET/HEAD
  /packages/{app_id}/{version}/<app_id>-<version>.gpk|icon.png` (range/ETag);
  `GET/HEAD /deltas/{app_id}/{from_version}/{to_version}/<app_id>-<from>-to-<to>.gpd`
  (range/ETag).
- Publisher endpoints require a Keycloak OIDC access token (RS256, issuer
  `https://auth.playos.dev/realms/playos`, allowed `azp`/`aud` clients
  `playos-web`/`playos-publisher`/`playos-cli`) with realm role `publisher` or `admin`:
  `POST /api/v1/marketplace/packages` (multipart `.gpk`; the server re-verifies
  GPK1 structure, compatibility, signature against the configured allowed
  package-signer key(s), per-file SHA-256/Merkle and canonical manifest, then
  stores the package as `draft`), `POST
  /api/v1/marketplace/packages/{app_id}/{version}/publish` (owner or admin;
  status `published`, catalog regenerated/re-signed), `.../unpublish` (removed
  from catalog; blob retained), `GET /api/v1/marketplace/packages[?status=]` and
  `GET /api/v1/marketplace/packages/{app_id}/{version}` (own drafts for
  publishers, all for admin), `POST
  /api/v1/marketplace/packages/{app_id}/{version}/deltas` (multipart `.gpd`
  upload for delta updates, §7.2; owner/admin auth, target package/base package
  validation).
- Package URLs in the catalog are
  `<public_base>/packages/<app_id>/<version>/<app_id>-<version>.gpk`; optional
  icons are `<public_base>/packages/<app_id>/<version>/icon.png` (device workers may cache them under `/data/stores/<store_id>/icons/<app_id>/<version>.png` per S121; icon failures never fail catalog refresh). Storage layout
  under `PLAYOS_MARKETPLACE_DATA_DIR`: `packages/<app_id>/<version>/`,
  `deltas/<app_id>/<from_version>/<to_version>/` and `tmp/` staging (atomic
  same-filesystem rename). v1 is single-instance;
  default max upload 1 GiB; `api_version`/architecture limits configurable
  (`PLAYOS_MARKETPLACE_MAX_API_VERSION`, `PLAYOS_MARKETPLACE_ARCHITECTURES`).
- The catalog is signed by the store key (`PLAYOS_MARKETPLACE_STORE_KEY[_FILE]`,
  never logged); uploaded packages must verify against
  `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS` (alpha default: the S93 dev platform key;
  production publisher keys are future ADR work). Same `(app_id, version,
  sha256)` upload is idempotent; a different sha is `409 package_conflict`.
- Errors use `{"ok":false,"error":{"code","message"}}` with stable codes
  (`unauthorized`, `forbidden_publisher`, `not_found`, `package_conflict`,
  `payload_too_large`, `invalid_signature`, `invalid_manifest`,
  `manifest_mismatch`, `hash_mismatch`, `bad_merkle`, `arch_mismatch`,
  `api_too_new`, `unsafe_path`, `unsupported_format`, `store_error`).
- `playos publish --store <https-url> --token <t> [--no-publish] [--no-delta]
  [--delta-from old.gpk]... [--json] <file.gpk>` uploads and (unless
  `--no-publish`) publishes; it then auto-generates/uploads deltas when
  possible; see `store-tooling.md` §6 and §7.2.
- **Publisher onboarding (Sprint 126):** a signed-in PlayOSUniverse player
  applies for publisher access at `https://auth.playos.dev/publisher` (BFF
  page served from the `playos-foundation` site; session proxy
  `/publisher/api/*`) or directly at `accountd` `POST
  /api/v1/publisher/applications`. An `admin` lists pending applications and
  approves or rejects them (`/api/v1/publisher/applications...`). Approval
  grants the Keycloak `publisher` realm role through the `playos-accountd`
  service account and is audited in `publisher_application_events`; no manual
  Keycloak administration is required. Contract details are in
  `identity-backbone.md` §9 and `cloud-services.md` §2.
- **Release channels (Sprint 126):** packages carry channel memberships
  `dev`, `beta`, `prod` (`package_channels`). Upload creates a private draft
  with no channel; the legacy `POST .../publish|unpublish` endpoints
  publish/remove `prod`, and `POST
  .../packages/{app_id}/{version}/channels/{channel}/publish|unpublish`
  promote/demote a channel (`GET .../channels` lists memberships). A package
  is `published` iff it has at least one active channel. Channel changes
  append `marketplace_audit` rows readable by admins at
  `GET /api/v1/marketplace/admin/audit`. `GET
  /api/v1/marketplace/catalog.json` (or `?channel=prod`) stays the official
  prod-only signed `catalog-v1`; `?channel=beta|dev` returns a store-key-signed
  `catalog-v1` of that channel's active packages (same schema and signing;
  invalid channel → 400 `invalid_channel`). `deltas.json` and delta downloads
  stay prod-only. **Channel visibility is not confidentiality:** active
  `dev`/`beta` packages remain downloadable by URL; only drafts and
  unpublished packages are private (v1 free content has no DRM).
- **Release metadata (Sprint 126):** optional `release_notes` (≤ 4000 UTF-8
  bytes, no control chars except `\n`/`\t`, trimmed) and `categories` (≤ 8
  unique slugs `^[a-z0-9][a-z0-9-]{0,23}$`) are accepted as multipart fields
  on upload and via `PUT /api/v1/marketplace/packages/{app_id}/{version}/metadata`
  (owner/admin, audited as `metadata_update`); invalid input → 400
  `invalid_metadata`. They are returned on package DTOs (and public app
  detail) and are never added to `catalog-v1`.
- **Unsigned storefront metadata views (Sprint 145):** the signed `catalog-v1`
  is unchanged; presentation metadata lives on separate unsigned endpoints.
  `GET /api/v1/marketplace/meta.json` returns
  `{ok, generated_at, apps: {<app_id>: {name, type, description, publisher,
  categories[], updated_at, icon_url?}}}` for the prod-published set
  (`status=published` + active `prod` channel), picking the latest version per
  app by numeric-segment version comparison (matching the portal's
  `versionCompare`), with `categories` the sorted union across published
  versions, `updated_at` the newer of the app-metadata row and the latest
  published version, and ETag/`Cache-Control: no-cache`/304 like `catalog.json`.
  `GET /api/v1/marketplace/apps/{app_id}` keeps its existing keys and adds a
  top-level `metadata` object (`publisher`, `categories[]`, optional
  `long_description`/`homepage`/`license`/`screenshots[]`, `updated_at`) and, per
  `versions[]` entry, `channels[]` and `architecture`. App-level metadata is stored
  in the `app_metadata` table (migration `0004_app_metadata.sql`) and written via
  `PUT /api/v1/marketplace/apps/{app_id}/meta` (owner of at least one version or
  admin; partial update; audited as `app_metadata_update` with empty
  `version`/`channel` only when content changes; limits: `long_description`
  ≤ 4000 UTF-8 bytes, `homepage`/`license` ≤ 200 chars, `screenshots` ≤ 8 `https`
  URLs ≤ 500 chars, no credentials; invalid → 400 `invalid_metadata`).
  **Display-only rule:** consumers join metadata to the signed catalog by
  `app_id`/version; the signed catalog remains authoritative for the app set,
  version, size, sha256 and download URL — metadata never creates/removes apps
  and never overrides catalog hashes/URLs. The server validates URL shape only
  and never fetches screenshot/homepage URLs; render-time host
  allowlisting/CSP is the portal's job (Sprint 146).
- `playos publish` resolves credentials from `--token` >
  `PLAYOS_MARKETPLACE_TOKEN` > the `playos auth` cached token (refreshed once
  on expiry); `--channel dev|beta|prod` (repeatable, default `prod`),
  `--release-notes-file FILE` and `--category SLUG` (repeatable, ≤ 8) are
  available for hosted stores. See `store-tooling.md` §6.

### 7.2 Delta packages and the signed `deltas.json` index (Sprint 132)

Sprint 132 adds optional delta updates without changing `catalog-v1`:

- **Why separate:** existing Go/Python/C catalog parsers reject unexpected
  keys and require `catalog_version == 1`. `catalog.json`/`catalog-v1` stay
  byte/schema-compatible so older devices continue to refresh and download full
  `.gpk` packages.
- **Index:** a sibling signed document `<catalog-dir>/deltas.json`
  (`store-deltas-v1`, schema `schemas/store-deltas-v1.json`), signed with the
  same store key/canonical JSON rule as `catalog.json` (`signature` omitted from
  signing bytes):
  `{deltas_version:1, store_id, generated_at, items:[{app_id, from_version,
  from_sha256, to_version, to_sha256, format:"gpd-1", size, sha256, url}],
  signature}`. Items are strict (no unknown keys). Hosted endpoint:
  `GET /api/v1/marketplace/deltas.json`; static stores serve `<store>/deltas.json`.
  Updated workers derive the sibling URL by replacing trailing `/catalog.json`
  with `/deltas.json`; 404/missing/invalid index is non-fatal and means full
  download.
- **Upload/validation:** `POST /api/v1/marketplace/packages/{app_id}/{version}/deltas`
  accepts multipart field `file` (published/draft target owner or admin),
  verifies `.gpd` format/schema/bounds/platform signature against
  `PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS`, target version/`to_sha256` against the
  stored package, and base package existence/matching `from_sha256`; stores the
  blob under `deltas/<app_id>/<from_version>/<to_version>/<app_id>-<from>-to-<to>.gpd`
  with metadata in Postgres (`package_deltas` table, migration 0002). Same
  `(app_id, from_version, to_version, sha256)` is idempotent; different sha for
  the same triple returns `409 delta_conflict`; invalid target/base returns
  `delta_target_mismatch`/`delta_base_missing`; other validation errors reuse
  package error names (`invalid_signature`, `unsafe_path`, `invalid_header`,
  `hash_mismatch`, `bad_merkle`, `delta_too_large`).
- **Serving/retention:** `GET /deltas/...` serves deltas only when the target
  package is published, with Range/ETag; `deltas.json` lists deltas for
  published target packages whose base package is retained. Keep at most
  `PLAYOS_MARKETPLACE_DELTA_MAX_BASES` (default 3) base versions per target;
  prune oldest on upload and remove index entries for unpublished targets or
  removed bases. Unpublishing a package removes its deltas from the index (blobs
  may be retained until operator cleanup); storage lives on the marketplace
  volume under `/srv/marketplace/deltas` (owned 65532), with docs/backup/cleanup
  and Caddy `/deltas/*` proxy route.
- **Static stores:** `playos store init` may create/sign an empty `deltas.json`
  (or lazily on first delta); `store add`/`publish --delta-from` copies `.gpd`
  files under `deltas/` and updates/signs `deltas.json`; `store verify` validates
  optional `deltas.json` schema/signature and local `.gpd` sizes/hashes;
  `store serve` serves them with static HTTP. Catalog items remain unchanged.
- **Device:** worker fetches `deltas.json`, matches installed
  version/entitlement package sha to a delta, downloads/applies and verifies the
  target tree, then atomic-swaps; any delta failure transparently falls back to
  the full `.gpk` (Part X §7, Part XII). No public `libplayos`/Shell UI change.

## 8. Multi-store UX

- Shell Store screen lists the configured sources; a source row shows its name
  and catalog freshness.
- **Add store**: enter `catalog_url` + paste the store public key (or a
  `store://` URI encoding both; QR later).
- **LAN stores**: any LAN HTTP server serving the same contract; mDNS/DNS-SD
  discovery is a later add — v1 is manual URL entry.

## 9. Out of scope (explicit)

- Payments, billing, subscriptions, DRM, accounts.
- Ratings, reviews, moderation tooling.
- Remote forced uninstall, usage telemetry.

## 10. Delivery phasing

| Phase | Deliverable | Repo |
|---|---|---|
| P0 | This chapter + Part X + client surface spec | `playos-spec` |
| P1 | `pkg package/verify/inspect`, `publish`, static-store layout | `playos-sdk`, `playos-tools` |
| P2 | On-device client: verify lib, worker, `playos_store.h`, shell Store screen, default store record | [Sprint 24](sprints/Sprint-24.md), `playos-marketplace`, `playos-runtime`, `playos-shell`, `playos-platform-api` |
| P3 | API-first hosted catalog/publishing service (`marketplaced`, upload/verify/store, signed catalog, `playos publish --store <url> --token`) + VPS storage/deploy (`store.playos.dev`) | [Sprint 117](sprints/Sprint-117.md), [Sprint 118](sprints/Sprint-118.md), `playos-marketplace`, `playos-cloud` |

## 11. Hosting

The marketplace is **static files over HTTPS**: a signed `catalog.json` plus
`.gpk` packages and icons. Because trust comes from signatures (§2), not from
the server, hosting is an **availability** problem, never a trust problem — any
static host, CDN, or mirror may serve the bytes, and the device still verifies
them against the store key and the platform key.

### Official store

| Stage | Catalog | Packages | Notes |
|---|---|---|---|
| **Official v1 (Sprint 117/118)** | Hosted API-first store `https://store.playos.dev` (`marketplaced`: `/api/v1/marketplace/catalog.json` signed by the store key) | Same service `/packages/...` on a dedicated VPS storage volume (Sprint 118); any CDN/R2 mirror may also serve the same signed catalog/packages | Publisher uploads via Keycloak `publisher` role + `playos publish --store https://store.playos.dev --token …`; store key on the VPS; static GitHub Pages/Releases stores remain supported for community/CI |
| **Static v1 (dev, zero-cost)** | GitHub Pages (`catalog.json` via a custom domain) | GitHub Releases assets — the same place `.playosb` system updates already land (Sprint 23) | Catalog entries carry absolute package URLs; signing happens in CI with the store key held as a secret |
| **v2 (production CDN)** | Cloudflare Pages (or any static host) | Cloudflare R2 behind the Cloudflare CDN | R2 has no egress fees, which matters once packages are hundreds of MB; the only change is the URL prefix in the catalog generator |

A catalog update is "add the item, re-sign, push" — automated by the `publish`
command (Part XIII). The catalog stays tiny and cacheable; only the packages are
large.

### Community / OEM / private / LAN stores

Any store is just the static layout (optional `deltas.json` + delta files are
used only by Sprint 132 workers; `catalog.json` stays `catalog-v1`):

```
catalog.json              (signed with that store's key)
com.example.game.gpk
com.example.game-icon.png
```

- **Community** — GitHub Pages, nginx, or any static host.
- **OEM** — the OEM's own CDN.
- **Private/LAN** — any HTTP server on the local network (PC, NAS, or a
  `playos store serve` command); v1 adds the store by URL + public key, with
  mDNS/DNS-SD discovery deferred.

### P3 hosted service

Only when accounts, moderation, and purchases exist does `playos-marketplace`
grow a real backend. **Even then the bytes stay on the CDN/bucket** — the
service handles metadata and policy, not package delivery — so a service outage
never blocks downloads from the CDN.

### Consequences

1. The device trusts store *keys*, never store *hosts* (Part X/XI).
2. A mirrored or compromised catalog cannot inject content the platform key did
   not sign.
3. The official store can move hosts (Pages → Cloudflare → anything) with no
   client change beyond the baked-in `catalog_url`.

## 12. Store web portal (Sprint 133)

The official store serves a static player storefront on `https://store.playos.dev`
embedded in `marketplaced` (same origin as the API, packages and icons).

**Routes (server):**

| Path | Meaning |
|---|---|
| `/` (alias `/index.html`) | Store catalog UI / signed-out front page; reads the signed `/api/v1/marketplace/catalog.json` and the unsigned `/api/v1/marketplace/meta.json` same-origin; all asset and back links are root-absolute |
| `/app/<app_id>` (and `/app/<app_id>/`) | Server-rendered app detail page: the embedded `app.html` body with an injected head (title/description/canonical/Open Graph/Twitter/JSON-LD, Sprint 146); unknown or invalid ids return the themed 404 page with HTTP 404 |
| `/app.html?id=<app_id>` | 302 redirect to the canonical `/app/<app_id>` for valid published ids; unknown/invalid ids return the themed 404 page |
| `/app/<app_id>/og.png` | Per-app 1200×630 Open Graph PNG (bounded stdlib composition, ETag/`Cache-Control: public, max-age=3600`, in-memory cache, monogram fallback; 404 for unknown apps; never fetches external hosts) |
| `/robots.txt`, `/sitemap.xml` | Crawl hints: allow `/app/`, disallow `/api/` and `/app.html`; sitemap of prod-published app URLs with `lastmod` from the S145 updated_at rule (ETag/304) |
| `/assets/*` | Embedded static CSS/JS/fonts (PlayOS theme); traversal rejected |
| `/api/v1/marketplace/*`, `/packages/*`, `/deltas/*`, `/healthz` | Unchanged Store API |

**Catalog consumption:** the portal is read-only against `catalog-v1`; it does not change
the schema, canonicalization or signature, and it collapses multiple versions of an
`app_id` to the highest version using the device's ordering (`ps_version_cmp`). Catalog
`name`, `description`, `icon_url`, `url` and `app_id` are untrusted publisher input: the
portal renders text via `textContent`, validates `app_id` (`^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`)
and accepts only same-store HTTP(S) URLs for icons and package downloads. A restrictive CSP
(`default-src 'self'`, `script-src 'self'`, `style-src 'self'`, `connect-src 'self'` +
the auth origin) is carried by the pages; no external fonts, CDNs or trackers. The static
HTML ships the production `connect-src` only (`'self'` + the auth origin); for local/LAN
stacks `marketplaced` injects additional validated origins from
`PLAYOS_MARKETPLACE_PORTAL_EXTRA_CONNECT_SRC` (empty in production; S142).

**Portal state (S142):** catalog search/type/sort live in the query string (`?q=&type=&sort=`),
the last catalog is cached in `localStorage` and revalidated with `If-None-Match` (offline
falls back to the cached catalog with a banner), app cards link to the canonical
`/app/<app_id>` (with `/app.html?id=` forwarding), store identity/name/key fingerprint come
from `GET /api/v1/marketplace/store`, and the signed-in header menu shows a Publisher console
link only when the session `roles` include `publisher` or `admin`.

**Rich app pages and metadata (S146):** app pages are indexable (no `noindex`): the server
injects HTML-escaped `<title>`, description, canonical, `og:*`, `twitter:*` and a
`application/ld+json` `SoftwareApplication` block into the embedded `app.html` head markers
(unknown keys untouched; CSP `script-src 'self'` permits the non-executable JSON-LD data
block) and keeps the client boot markers intact; `/app.html?id=` 302s to `/app/<app_id>`.
The detail page joins the unsigned Sprint 145 metadata (`GET /apps/{app_id}` + `meta.json`)
by `app_id`/version and renders publisher, category chips, long description, release notes,
version history, screenshots gallery + keyboard-accessible lightbox and related rows — while
the signed catalog stays authoritative for the app set, version, size, sha256 and download
URL (metadata never overrides them; catalog values win on conflict). Screenshots are
validated to `https` URLs on the store host or the page origin (matching the CSP
`img-src 'self' data: https://store.playos.dev`) with `referrerpolicy="no-referrer"`; the
install guidance is the primary action and the `.gpk` download/SHA-256/`playos pkg verify`
live in a sideload disclosure. The catalog gains metadata-driven category chips
(`?category=`) and a "Recently updated" sort (`?sort=updated`), hidden/disabled without
metadata; grid re-renders use `document.startViewTransition` and catalog↔detail uses
`@view-transition { navigation: auto; }` where supported, disabled under
`prefers-reduced-motion: reduce`.

**Publisher console and BFF proxy (S147):** `https://auth.playos.dev/publisher` is a
dependency-free tabbed console (`playos-foundation/site/assets/publisher.js`, ES5, all
server data via `textContent`) backed by a same-origin BFF namespace
`/publisher/api/marketplace/*` in `playos-cloud/internal/web/marketplace.go`. The BFF
resolves the server-side session, refreshes the access token with `accessTokenFor`,
forwards `Authorization: Bearer …` to `marketplaced` (`PLAYOS_WEB_MARKETPLACE_URL`, default
`http://marketplaced:8080`) and only returns the marketplace JSON/status — the browser never
holds a token. Routes: `GET/POST /packages` (upload is `multipart/form-data`, streamed both
ways with `http.MaxBytesReader` capped at `PLAYOS_WEB_MAX_UPLOAD_BYTES` + 2 MiB and a
15-minute upstream timeout), `GET /packages/{app}/{ver}`, `POST …/publish|unpublish`,
`GET …/channels`, `POST …/channels/{ch}/publish|unpublish`, `PUT …/metadata`,
`PUT /apps/{app}/meta`, additive `GET /apps/{app}` (Profile prefill), and the admin-only
`GET /admin/audit`. Mutations require the `sameOriginWrite` CSRF guard; package/metadata
routes require realm role `publisher` or `admin`, audit requires `admin`; path segments are
validated (app id, version charset, `dev|beta|prod` channel, audit kind). Missing
`PLAYOS_WEB_MARKETPLACE_URL` yields `503 unsupported`. Console tabs: Overview (identity,
application timeline, onboarding checklist, copyable CLI quickstart), Packages (status
filter, publish/unpublish with inline two-step confirm, channel toggles, metadata editor,
download, store link), Upload (drag-and-drop/picker with `.gpk`/size/`GPK1` preflight,
progress, mapped verification errors with code details, draft → publish CTA), Profile
(app-level metadata editor), plus admin Applications (search, pagination, details drawer,
approve/reject) and Audit (filter by app/version/kind/actor, pagination, JSON drawer). The
additive paging parameters are `offset`/`query` on accountd
`GET /api/v1/publisher/applications` and `offset`/`kind`/`actor_sub` on marketplace
`GET /api/v1/marketplace/admin/audit`; the CLI `playos publish` flow is unchanged.

**Store identity, shelves, offline worker and stats (Sprint 149):** `GET /api/v1/marketplace/store`
appends optional presentation fields (`description`, `homepage`, `accent` `#rrggbb`, `logo_url` —
same-origin path or https on the store host) only when configured via
`PLAYOS_MARKETPLACE_STORE_{DESCRIPTION,HOMEPAGE,ACCENT,LOGO_URL}` (validated at startup); the
portal validates again client-side, applies accent through the `--accent` custom property and
never injects styles. Admins curate an ordered featured list (≤ 20 published apps, optional
blurb ≤ 200) via `GET/PUT /api/v1/marketplace/admin/featured` (audited as `featured_update` only
on change); `GET /api/v1/marketplace/featured.json` returns it filtered to apps with ≥1
published version (ETag/304, display-only — the signed catalog stays authoritative). The portal
renders **Featured** and **New** (top 6 by `meta.json` `updated_at`) shelves above the grid,
hidden when empty or filtered. A conservative versioned service worker (`/sw.js`, served with
`Content-Type: text/javascript`, `Cache-Control: no-cache`, `Service-Worker-Allowed: /`) caches
the shell, versioned assets and allowlisted storefront GETs for offline use and never caches
mutations, auth, admin endpoints, previews or redirects; it is registered from `portal.js`
after load on secure origins. Successful full `.gpk` downloads increment an aggregate
`package_downloads` counter (privacy-preserving: no per-player data; approximate, not unique
players); `GET /api/v1/marketplace/packages/{app}/{ver}/stats` and the owner/admin package
responses expose `downloads`, while the public published-detail response does not. The device
Store client and the signed `catalog-v1` are unchanged.

**Catalog publisher filter and site account menu:** the store portal's catalog toolbar adds a
Publisher filter (`?publisher=`) populated from the display-only `meta.json` publisher values
(distinct, sorted, enabled with ≥2 publishers; unknown URL values fall back to all; shelves
hide while active), and the detail page "By <publisher>" line links into that filtered view.
On `playos.dev`, `auth.js` replaces the nav Sign in / Sign up links with an account menu when
`GET /auth/session` reports an authenticated session (username, PlayOS Store, Publisher
console for `publisher`/`admin` roles, Sign out). Sign out uses
`/auth/logout?next=<allowlisted origin>` (`PLAYOS_WEB_ALLOWED_NEXT_ORIGINS` includes
`https://playos.dev`; the `playos-web` client's post-logout redirect URIs are rendered from
`PLAYOS_WEB_ORIGIN` and `PLAYOS_SITE_ORIGIN`), so signing out returns to the site signed out.

**App display metadata: publisher names, app-level categories and vocabulary (Sprint 158, done 2027-01-02):**
app-level metadata gains a display `publisher` (≤ 80 characters, trimmed single line, no
control characters; empty clears and falls back to the latest published package
`publisher_name`) and app-level `categories` (≤ 8 unique slugs matching
`^[a-z0-9][a-z0-9-]{0,23}$`, trimmed and sorted; empty clears), stored in migration
`0007_app_metadata_display.sql` (`app_metadata.publisher`, `app_metadata.categories`) and
written through the existing partial-update `PUT /api/v1/marketplace/apps/{app_id}/meta`
(owner of at least one version or admin; other limits and the 32 KiB cap unchanged;
`app_metadata_update` audited only when the stored row changes). `GET
/api/v1/marketplace/meta.json` and `GET /api/v1/marketplace/apps/{app_id}` return the
display name override when set (else the package `publisher_name` fallback) and the sorted
deduplicated union of app-level and published-version categories. `GET /apps/{app_id}`
metadata stays display-only joined by `app_id`; the signed `catalog-v1` stays unchanged.
The canonical PlayOS **category vocabulary** is an open list — the server keeps accepting
any slug matching the pattern above so self-hosted and community stores can extend it —
while the official console offers the canonical slugs and the portal renders human labels
(URLs, `meta.json` values and category matching stay slug-based):

| Slug | Label | Group |
|---|---|---|
| `game` | Game | kind |
| `demo` | Demo | kind |
| `sdk-sample` | SDK Sample | kind |
| `sample` | Sample | kind |
| `tool` | Tool | kind |
| `theme` | Theme | kind |
| `audio` | Audio | kind |
| `graphics` | Graphics | kind |
| `asset-pack` | Asset Pack | kind |
| `action` | Action | genre |
| `adventure` | Adventure | genre |
| `arcade` | Arcade | genre |
| `puzzle` | Puzzle | genre |
| `racing` | Racing | genre |
| `rpg` | RPG | genre |
| `shooter` | Shooter | genre |
| `simulation` | Simulation | genre |
| `sports` | Sports | genre |
| `strategy` | Strategy | genre |

Non-canonical slugs are labelled by replacing `-` with spaces and capitalizing the first
letter. The Store publisher filter (`?publisher=`) and the detail "By <publisher>" link
use the display name, and the publisher console Profile tab edits the publisher display
name, app-level categories (canonical picker plus extra slugs) and the existing app-level
fields. Category labels (`category.<slug>`) and the new UI strings are localized through
the S150 locale files (`playos-foundation/site/i18n`, `playos-marketplace/web/i18n`) with
the canonical English table as fallback. Demo / SDK Sample are categories, not a manifest
`type`: GPK v1 `type` stays `"game"`.

**Web localization (Sprint 150):** the public web surfaces (playos.dev, the Store
portal, `/publisher`, BFF `/activate`/error pages and the Keycloak login theme) are
localized at runtime from committed per-locale JSON files with an English baseline
(`playos-foundation/site/i18n/{en,de}.json`, `playos-marketplace/web/i18n/{en,de}.json`;
BFF maps in `playos-cloud/internal/web/i18n.go`; Keycloak `messages_{en,de}.properties`
with `locales=en,de`). Selection precedence is `?lang=` (allowlisted + persisted to
`localStorage["playos.lang"]`) → stored value → browser language prefix → `<html lang>`
→ `en`; the dependency-free loaders (`site/assets/i18n.js`, `web/assets/i18n.js`)
expose `window.PlayOSI18n` (`t(key, vars, fallback)`, `ready`, `setLocale`), apply
`data-i18n`/`data-i18n-attr` with textContent/attribute writes only, set `<html lang>`,
inject the footer language switcher and fire `playos:i18n`. Missing keys fall back to
English and then to the caller's fallback text; static HTML keeps English defaults so
pages work without JavaScript and `notfound.html` (CSP `script-src 'none'`) stays
English. Parity checkers (`tools/i18n-check.py`, `web/tools/i18n-check.py`) enforce
identical key sets/placeholder sets, sorted non-empty values and scan HTML/JS for
`data-i18n`/`data-i18n-attr`/`t()` keys; `identity/scripts/check-keycloak-messages.sh`
enforces Keycloak message parity in CI. Indexable pages and `sitemap.xml` carry
`hreflang` alternates (`en`/`de`/`x-default`); sizes/dates/counts use `Intl`; the
`de` locale is a flagged community draft. The portal service worker precaches the
locale files for offline use. The `category.<slug>` key namespace is reserved for
Sprint 158. The signed `catalog-v1` and device Store client are unchanged.

**Signed-out front page:** a visitor without an authenticated PlayOSUniverse session sees a
PlayOS-themed front page with Sign in / Create account calls to action (routed to the
PlayOS-themed Keycloak login/register page via
`https://auth.playos.dev/auth/login|register?next=<portal URL>`: no email-only
intermediate form) and a "Browse the catalog without signing in" option. An authenticated
visitor (`GET /auth/session` true) lands directly in the catalog with their username and
Log out. The Foundation site links to the Store through a session-aware `Store` link:
signed-in visitors go straight to `https://store.playos.dev/`, everyone else to the hosted
PlayOS sign-in page with `next=https://store.playos.dev/`; the Foundation
`signin.html`/`signup.html?next=` pages redirect authenticated sessions to `next` and
otherwise forward immediately to the hosted login/register flow.

**Auth contract (PlayOSUniverse BFF at `auth.playos.dev`):**

- `/auth/login` and `/auth/register` accept `?next=` as a relative path (existing) or an
  absolute `https://` URL whose origin is in `PLAYOS_WEB_ALLOWED_NEXT_ORIGINS`
  (official value `https://store.playos.dev`); anything else falls back to `/`.
- `/auth/session` returns `{enabled, authenticated, sub, email, username, roles}` for an
  authenticated session; `roles` is the caller's own realm-role list (e.g. `["player"]`,
  `["player","publisher"]`) and is omitted when signed out (S142, additive).
- `/auth/session` and `/auth/logout` (and `OPTIONS` preflight) emit
  `Access-Control-Allow-Origin: <exact origin>` + `Access-Control-Allow-Credentials: true`
  + `Vary: Origin` only when the request `Origin` is in `PLAYOS_WEB_CORS_ORIGINS`
  (official value `https://store.playos.dev,https://playos.dev`); never a wildcard, and no
  CORS on other endpoints. Both env lists default to empty (same-origin only).
- No new Keycloak client, token, cookie domain or session store: the existing host-only
  `SameSite=Lax` `playos_session` cookie at `auth.playos.dev` is read cross-origin
  (same-site `playos.dev`) with `credentials: 'include'`. Sessions remain in-memory; a BFF
  restart signs players out.

**Out of scope:** payments, moderation/ratings, entitlement/library UI, device install
flows (the in-device Store remains canonical), and any catalog/format or worker/device
change. `deltas.json` availability on the VPS stays governed by Sprint 132. Publisher
self-service, channels and release metadata are Sprint 126 (§7.1).

## Publisher license metadata (Sprint 154)

App-level metadata `license` (≤200 chars, optional; empty string clears) is chosen by the
publisher and displayed on the public Store app detail page with a “License not specified”
fallback/link to the Licenses page. The optional `license` field in `manifest.json`
(`game-manifest-v1.json`) is propagated by `playos publish` into app metadata when the
metadata license is unset; the catalog remains authoritative for package data and the
PlayOS code license never applies to publisher packages. See `licensing.md`.
