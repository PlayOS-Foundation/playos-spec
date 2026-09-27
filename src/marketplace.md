# Part XI — Cloud and Marketplace

> **Status:** v1 draft — spec-first. This chapter specifies the marketplace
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

- `signature` is computed over the canonical form (sorted keys) with the
  `signature` field omitted; a client verifies it with the source's
  `public_key` before showing anything.
- `sha256` is the hash of the **`.gpk` file**; the client re-verifies it after
  download regardless of TLS (trust = signature + hashes, not transport).
- Catalog updates are whole-document; `catalog_version`/`generated_at` are for
  ordering and freshness display.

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
| P2 | On-device client: worker, `playos_store.h`, shell Store screen | `playos-marketplace`, `playos-shell`, `playos-platform-api` |
| P3 | Hosted catalog service (accounts, moderation) | `playos-marketplace` |
