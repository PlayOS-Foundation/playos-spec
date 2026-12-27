# Part XIII — Store Tooling & Publishing

> **Status:** v1 — host-side tooling implemented in Sprint 93 (`playos pkg`,
> `playos store`, `playos publish` in `playos-tools/sdk`; guide
> `playos-tools/docs/packaging.md`). Defines the host-side command surface that
> implements Part X (packaging) and Part XI (catalog + publishing) for P1. The
> on-device client (P2) is specified in Sprint 24; the hosted API (v2) is implemented in
> Sprint 117 (`marketplaced`, `playos publish --store <http(s)-url> --token`), with VPS
> deployment in Sprint 118; this
> chapter is the contract for `playos-tools` — the SDK lives at
> `playos-tools/sdk/`, the standalone tools at `playos-tools/tools/`.

## 1. Tool split

| Tool | Home | Audience | Purpose |
|---|---|---|---|
| `playos pkg package` | `playos-tools/sdk` | Developers (SDK-first, no device) | Build a `.gpk` |
| `playos pkg verify` | `playos-tools` | CI, stores, developers | Verify a `.gpk` end-to-end |
| `playos pkg inspect` | `playos-tools` | Developers, support | Print header + file list |
| `playos store keygen` | `playos-tools` | Store operators | Generate a store Ed25519 keypair |
| `playos store init` | `playos-tools` | Store operators | Create a store skeleton |
| `playos store add` | `playos-tools` | Store operators | Add a `.gpk` to the catalog and re-sign |
| `playos store sign-catalog` | `playos-tools` | Store operators / CI | Re-sign `catalog.json` |
| `playos store verify` | `playos-tools` | Store operators / CI | Validate catalog schema, signature and local package hashes/sizes |
| `playos store serve` | `playos-tools` | Developers | Serve a store over HTTP on the LAN |
| `playos publish` | `playos-tools/sdk` | Developers | Publish a `.gpk` to a store (v1: stage local; later: hosted API) |

All commands accept `--json` and emit one JSON object on stdout for success and
failure (diagnostics on stderr).

## 2. `playos pkg package <project-dir> <out.gpk>`

Deterministic packaging per Part X:

- Reads the project's `manifest.json` (validates against
  `schemas/game-manifest-v1.json`); `manifest.executable` (and a declared `icon`)
  must be present among the collected files.
- Collects `files[]` as every regular file under the project directory
  **excluding** `*.gpk`, dotfiles (any path segment starting with `.`), and a
  `.pkgignore` pattern list (one glob per line, `#` comments/blank lines ignored,
  `fnmatchcase` against the POSIX relative path, trailing `/` excludes a subtree,
  no negation); paths sorted byte-wise (stable blob order). Symlinks,
  non-regular files, unsafe paths and duplicate paths are rejected.
- Serialises the header with **canonical JSON** (sorted keys, compact separators,
  UTF-8, no trailing newline), sets `installed_manifest` from the parsed project
  manifest (the packaged `manifest.json` blob is the canonical JSON of it),
  computes per-file SHA-256 and the Merkle root.
- Emits `GPK1 | u32 header_len | header | blobs | u32 sig_len | sig`.
- Signs with the developer key: `--key <seed-file>` > `PLAYOS_DEV_KEY` >
  `~/.playos/dev-key.sec` (created on first use, 0600 hex seed, with sibling
  `~/.playos/dev-key.pub` raw 32 bytes). Seed files are 64 hex chars + newline
  (matching `playos-refdistro/keys/dev/manifest-key.sec`); public files are raw
  32 bytes (hex/base64 accepted when reading). Ed25519 is stdlib-only and
  streaming (no whole-package buffering). Store-side re-signing with the platform
  key is the P3 hosted flow.

Exit codes: 0 ok; 2 invalid manifest/usage; 3 packaging error; 4 signing error.

## 3. `playos pkg verify <file.gpk>`

Performs the full Part X §5 verification order and prints one line per check:

```
gpk: com.example.game 1.2.0  format=gpk-1  files=42  size=483001344
  structure  OK
  signature  OK (dev key)
  sha256×42  OK
  merkle     OK
```

Exit: 0 verified; 1 any failure (with the canonical `package-format.md` §10
host error name; Part XII §6 client names map to them there); 2 usage.
`--key <pub>` verifies against a specific public key (raw 32 / hex / base64);
default is the embedded dev public key (byte-equal to
`playos-init/src/security/game_key.h` and `keys/dev/manifest-key.pub`).
Packages signed with the auto-created `~/.playos/dev-key.sec` verify with
`--key ~/.playos/dev-key.pub`; verification is streaming and checks the
signature before per-file hashes/Merkle.

## 4. `playos pkg inspect <file.gpk>`

Prints the JSON header (pretty) plus a table of `files[]` (path, size, sha256)
without extracting. `--files` prints only the file list. Used by support and by
store operators before `store add`.

## 5. Store CLI

### `playos store keygen <store-dir> [--force]`

Creates `store-dir/store.key.sec` (Ed25519 seed, 64 hex + newline, mode 0600)
and `store-dir/store.key.pub` (raw 32 bytes), prints the public key as standard
base64 — the value users paste into the device's add-store dialog. Refuses to
overwrite without `--force`.

### `playos store init <store-dir> [--store-id ID]`

Creates the Part XI §11 static layout:

```
store-dir/catalog.json        (catalog_version 1, store_id, generated_at,
                               items: [], signature: "" — unsigned)
store-dir/store.key.sec
store-dir/store.key.pub
```

Generates the key pair if absent; `store_id` defaults to the store directory
name (safe id) unless `--store-id` is given. Refuses to overwrite an existing
catalog.

### `playos store add <store-dir> <file.gpk> [--base-url URL] [--key PUB]`

1. Runs `pkg verify` (refuses unverified packages; `--key` selects the package
   verification public key, default dev key).
2. Copies the package to `<store-dir>/<app_id>-<version>.gpk` (canonical
   filename; version must be a safe filename component).
3. Adds/replaces the catalog item for `app_id`: required `app_id`, `type`,
   `version`, `size` (`.gpk` file size), `sha256` (`.gpk` file digest), `url`
   (`--base-url`, trailing `/` normalized, default inferred from an existing
   item URL or `http://127.0.0.1:8080/`, + canonical filename), `min_api` (header
   `api_version`); optional `name`/`description` from the manifest. Items are
   sorted by `(app_id, version)`; one item per `app_id`.
4. Re-signs `catalog.json` with `store.key.sec` (`store sign-catalog`).

### `playos store sign-catalog <store-dir> [--generated-at TS]`

Re-signs `catalog.json` (canonical JSON — sorted keys, compact separators, UTF-8,
no trailing newline — with the `signature` key omitted) with the store key;
updates `generated_at` to the current UTC time (`YYYY-MM-DDTHH:MM:SSZ`) unless
`--generated-at` or `SOURCE_DATE_EPOCH` provides a deterministic value. The
`signature` field is standard base64 of the raw 64-byte Ed25519 signature.

### `playos store verify <store-dir> [--key PUB]`

Validates `catalog.json` against `schemas/catalog-v1.json`, verifies the store
signature (default `store.key.pub`, `--key` override), and checks item
`size`/`sha256` against local package files when present (missing local packages
are reported as skipped). Exit 0/1/2.

### `playos store serve <store-dir> [--host 0.0.0.0] [--port 8080]`

Serves the directory over plain HTTP for LAN development (the device-side HTTP
dev override from Sprint 23 applies). Prints the catalog URL to enter on the
device (`http://<lan-ip>:8080/catalog.json`) + the base64 public key; `--json`
prints one startup object and logs requests to stderr; `--port 0`/`--host
127.0.0.1` are supported for tests. Dev-only (no auth/TLS).

## 6. `playos publish`

SDK-side publisher (SDK-first: no device required):

- **v1 (static stores):** `playos publish --store <store-dir> <file.gpk>
  [--base-url URL] [--key PUB]` stages the package into a local store checkout,
  runs `store add` and re-signs the catalog. It performs no git or network
  operations; for a git-backed store such as GitHub Pages, clone the checkout
  and commit/push separately (CI or operator). `--store <url>` returns
  `unsupported_store_url`; no automatic commit/push.
- **v2 (hosted API, Sprint 117):** `playos publish --store <http(s)-url>
  --token <t> [--no-publish] [--json] <file.gpk>` streams the package as a
  multipart upload to `<base>/api/v1/marketplace/packages` (`Authorization:
  Bearer <t>`; `PLAYOS_MARKETPLACE_TOKEN` is the env fallback; token is never
  printed) and, unless `--no-publish`, calls the `/publish` endpoint. The store
  verifies the package signature/hashes against its allowed package-signer
  keys (no server-side re-signing in v1) and signs `catalog.json` with its store
  key. JSON result: `{ok, store, app_id, version, sha256, size, status,
  catalog_url, filename, download_url}`. HTTP error codes map to CLI codes:
  401→`unauthorized`, 403→`forbidden_publisher`, 404→`not_found`,
  409→`package_conflict`, 413→`payload_too_large`, 400/422→the store's
  validation code when in the stable list else `invalid_package`,
  network/5xx→`store_error` (exit 1; usage 2). `--token` with a local store
  directory is a usage error. Server contract:
  `playos-marketplace/api/marketplace-v1.yaml` and `docs/selfhost.md`.

## 7. Key management

- **Development:** keys live under `playos-refdistro/keys/dev/` (existing
  Sprint 12 layout). The `.gpk` dev key is the same Ed25519 key as the game
  manifest dev key: `pkg verify` defaults to the embedded dev public key
  (`playos-init/src/security/game_key.h`, raw `manifest-key.pub`), and signing
  with `--key playos-refdistro/keys/dev/manifest-key.sec` verifies by default.
  `pkg package` defaults to `~/.playos/dev-key.sec` (created on first use, with
  sibling `~/.playos/dev-key.pub`); packages signed with it verify with
  `--key ~/.playos/dev-key.pub`.
- **Official store:** the store key is a CI secret in the release/publish
  pipeline; the public half is baked into the device's default store record.
  Store keys (`store.key.sec`/`store.key.pub`) are separate from the platform
  key.
- **Production platform key:** rotation is release-engineering work; the tool
  surfaces must accept `--key` everywhere so rotation is a flag, not a rewrite.
- Never print or commit private seeds; generated `.gpk` files and store secret
  files are ignored by `playos-tools/.gitignore`.

## 8. Acceptance criteria (P1)

- [x] `pkg package` output is byte-identical for identical inputs across paths
      and mtimes (determinism + golden fixture in `test_playos_pkg.py`; CI unit
      tests).
- [x] `pkg verify` rejects: tampered header, tampered blob, wrong Merkle root,
      bad signature, `..` paths, and size mismatches — each with the canonical
      `package-format.md` §10 error name (Part XII §6 mapping recorded there).
- [x] `store add` refuses an unverified `.gpk`.
- [ ] A store created by `store init/add/sign-catalog` verifies in CI (host
      `store verify`, **done**) and on a device client (P2, future).
- [ ] `store serve` + the device HTTP dev override installs a package over the
      LAN end-to-end (P2 client, future).
