# Part XI — Cloud and Marketplace

> **Status:** v1 — host store tooling (package/store/publish) implemented in
> Sprint 93 (`playos pkg`, `playos store`, `playos publish`); P2 device client specified
> in Sprint 24; API-first hosted service specified in Sprint 117 and VPS deployment in
> Sprint 118 (official store `store.playos.dev`). This chapter specifies the marketplace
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
  "catalog_url": "https://store.playos.foundation/catalog.json",
  "public_key": "…base64 Ed25519 public key…" }
```

- Client config: `/data/config/stores.json` — a JSON array of such records.
- Images bake in the **official** store record as the default seed; the user may
  add community/OEM/private/LAN stores and disable the official one.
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

- Entitlements are **device-local, signed records**:

```json
{ "app_id": "com.example.game", "grant": "free",
  "granted_at": "2026-09-27T08:00:00Z", "signature": "…platform key…" }
```

- Installing a free item creates the record under `/data/entitlements/`.
- Launch and update check the record; a missing/revoked record blocks the app
  with a clear "not entitled" screen.
- **Revocation** in v1 = catalog removal; on next launch the device shows a
  warning and offers uninstall. Forced remote uninstall is out of scope.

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
  `catalog.json` after adding a package. A hosted service with accounts,
  moderation and stats is future work in `playos-marketplace`.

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
- Content delta downloads (Merkle hooks are reserved in Part X).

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
| **v1 (dev, zero-cost)** | GitHub Pages (`https://store.playos.foundation/catalog.json` via a custom domain) | GitHub Releases assets — the same place `.playosb` system updates already land (Sprint 23) | Catalog entries carry absolute package URLs; signing happens in CI with the official store key held as a secret |
| **v2 (production)** | Cloudflare Pages (or any static host) | Cloudflare R2 behind the Cloudflare CDN | R2 has no egress fees, which matters once packages are hundreds of MB; the only change is the URL prefix in the catalog generator |

A catalog update is "add the item, re-sign, push" — automated by the `publish`
command (Part XIII). The catalog stays tiny and cacheable; only the packages are
large.

### Community / OEM / private / LAN stores

Any store is just the static layout:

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
