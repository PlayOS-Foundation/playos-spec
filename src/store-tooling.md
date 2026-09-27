# Part XIII — Store Tooling & Publishing

> **Status:** v1 draft — spec-first. Defines the host-side command surface that
> implements Part X (packaging) and Part XI (catalog + publishing) for P1.
> No tool exists yet; this chapter is the contract for `playos-tools` — the SDK
> lives at `playos-tools/sdk/`, the standalone tools at `playos-tools/tools/`.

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
| `playos store serve` | `playos-tools` | Developers | Serve a store over HTTP on the LAN |
| `playos publish` | `playos-tools/sdk` | Developers | Publish a `.gpk` to a store (v1: stage; later: hosted API) |

## 2. `playos pkg package <project-dir> <out.gpk>`

Deterministic packaging per Part X:

- Reads the project's `manifest.json` (validates against
  `schemas/game-manifest-v1.json`).
- Collects `files[]` as every file under the project directory **excluding**
  `*.gpk`, dotfiles, and a `.pkgignore` pattern list; paths sorted byte-wise
  (stable blob order).
- Serialises the header with **canonical JSON** (sorted keys, no trailing
  newline), sets `installed_manifest` from the project manifest, computes
  per-file SHA-256 and the Merkle root.
- Emits `GPK1 | u32 header_len | header | blobs | u32 sig_len | sig`.
- Signs with the developer/platform key: default `~/.playos/dev-key.sec`
  (created on first use); `--key <path>` overrides. Store-side re-signing with
  the platform key is the P3 hosted flow.

Exit codes: 0 ok; 2 invalid manifest; 3 packaging error; 4 signing error.

## 3. `playos pkg verify <file.gpk>`

Performs the full Part X §5 verification order and prints one line per check:

```
gpk: com.example.game 1.2.0  format=gpk-1  files=42  size=483001344
  structure  OK
  signature  OK (dev key)
  sha256×42  OK
  merkle     OK
```

Exit: 0 verified; 1 any failure (with the specific Part XII §6 error name).
`--key <pub>` verifies against a specific public key; default is the embedded
dev public key.

## 4. `playos pkg inspect <file.gpk>`

Prints the JSON header (pretty) plus a table of `files[]` (path, size, sha256)
without extracting. `--files` prints only the file list. Used by support and by
store operators before `store add`.

## 5. Store CLI

### `playos store keygen <store-dir>`

Creates `store-dir/store.key.sec` (Ed25519 seed) and prints the public key as
base64 — the value users paste into the device's add-store dialog.

### `playos store init <store-dir>`

Creates the Part XI §11 static layout:

```
store-dir/catalog.json        (empty items[], unsigned)
store-dir/store.key.sec
```

### `playos store add <store-dir> <file.gpk>`

1. Runs `pkg verify` (refuses unverified packages).
2. Adds/replaces the catalog item: `app_id`, `type`, `version`, `size`,
   `sha256`, and `url` = `store-dir`'s configured base URL + filename
   (`--base-url https://…/`).
3. Re-signs `catalog.json` with `store.key.sec` (`store sign-catalog`).

### `playos store sign-catalog <store-dir>`

Re-signs `catalog.json` (canonical JSON, `signature` omitted) with the store
key; prints the new `generated_at`.

### `playos store serve <store-dir> [--port 8080]`

Serves the directory over plain HTTP for LAN development (the device-side HTTP
dev override from Sprint 23 applies). Prints the `store://`-style URL to enter
on the device: `http://<lan-ip>:8080/catalog.json` + the base64 public key.

## 6. `playos publish`

SDK-side publisher (SDK-first: no device required):

- **v1 (static stores):** `playos publish --store <store-dir|git-url> <file.gpk>`
  stages the package into the store, runs `store add`, and (for a git-backed
  store such as GitHub Pages) commits/pushes — the CI or the operator then
  serves the updated directory.
- **v2 (hosted API):** `playos publish --token <t> <file.gpk>` uploads to the
  store service and requests platform-key re-signing; not implemented in P1.

## 7. Key management

- **Development:** keys live under `playos-refdistro/keys/dev/` (existing
  Sprint 12 layout). The `.gpk` dev key matches the embedded dev public key in
  `playos-init` (`src/security/game_key.h`).
- **Official store:** the store key is a CI secret in the release/publish
  pipeline; the public half is baked into the device's default store record.
- **Production platform key:** rotation is release-engineering work; the tool
  surfaces must accept `--key` everywhere so rotation is a flag, not a rewrite.

## 8. Acceptance criteria (P1)

- [ ] `pkg package` output is byte-identical for identical inputs on two hosts
      (determinism test in CI).
- [ ] `pkg verify` rejects: tampered header, tampered blob, wrong Merkle root,
      bad signature, `..` paths, and size mismatches — each with the Part XII
      §6 error name.
- [ ] `store add` refuses an unverified `.gpk`.
- [ ] A store created by `store init/add/sign-catalog` verifies on a device
      client (P2) and in CI.
- [ ] `store serve` + the device HTTP dev override installs a package over the
      LAN end-to-end.
