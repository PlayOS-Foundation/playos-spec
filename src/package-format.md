# Part X — Package Format (`.gpk`)

> **Status:** v1 — host tooling implemented in Sprint 93 (`playos pkg
> package|verify|inspect` in `playos-tools/sdk`); on-device install/update is
> implemented by S24/S119/S121, and delta updates by Sprint 132 (§7.1). This chapter is the contract that
> `playos-tools`, `playos-sdk`, `playos-marketplace` and the on-device client
> implement against.
>
> **Canonical extension:** `.gpk` (games, themes and developer content).
> The historical `.play` references in `roadmap.md`, `post-mvp.md` and `ideas.md`
> are superseded by this chapter.

## 1. Purpose

`.gpk` is the signed, atomic, installable unit of PlayOS *content*: games,
themes, and developer content installed under `/data/games/<app-id>/` (games) or
a future `/data/themes/<theme-id>/` (themes). It is **not** for system images —
system updates use the `.playosb` bundle (Sprint 11/23). The two formats share
the same container philosophy: magic + JSON header + payload + Ed25519
signature.

Design goals:

1. **Deterministic** — the same inputs always produce byte-identical packages,
   so builds are reproducible and mirrors can be verified by hash alone.
2. **Verifiable before install** — signature + per-file hashes + a Merkle root;
   nothing is written into the games tree until the whole package checks out.
3. **Atomic** — a package installs into `<id>.new/` and is rename-swapped;
   the previous version remains as `<id>.old/` for one-version rollback.
4. **Save-safe** — package installation never touches save data. Saves are
   bind-mounted from `/data` by the existing MVP layout and are not part of the
   package.
5. **Extensible** — the header carries a `type` (game | theme | …) and unknown
   fields are ignored, so the same container serves future content kinds.

## 2. Container layout

All multi-byte integers are **little-endian**. Offsets are relative to the start
of the file.

```
[ 4B  magic "GPK1" ]
[ 4B  header_len (u32) ]
[ header_len bytes UTF-8 JSON header, no trailing NUL ]
[ concatenated file blobs, in header "files" order ]
[ 4B  sig_len (u32) ]
[ sig_len bytes Ed25519 signature, raw 64 bytes ]
```

- The signature covers **every byte from offset 0 up to (but excluding) the
  trailing 4-byte `sig_len` field** — magic, header length, header, and payload.
  This mirrors the `.playosb` rule exactly.
- `sig_len` is `64` for Ed25519. A verifier must reject any other value.

## 3. Header JSON

```json
{
  "format": "gpk-1",
  "app_id": "com.example.game",
  "type": "game",
  "name": "Example Game",
  "version": "1.2.0",
  "api_version": 1,
  "architecture": "x86_64",
  "graphics": "gles3",
  "installed_manifest": { "…the /data/games/<app-id>/manifest.json object…" },
  "files": [
    { "path": "bin/game", "size": 1834224, "sha256": "…" },
    { "path": "manifest.json", "size": 512, "sha256": "…" },
    { "path": "assets/icon.png", "size": 15822, "sha256": "…" }
  ],
  "merkle_root": "…",
  "data_version": 1,
  "sig_alg": "ed25519"
}
```

Field contract:

| Field | Required | Meaning |
|---|---|---|
| `format` | yes | Always `"gpk-1"` for this specification |
| `app_id` | yes | Reverse-DNS id; must equal the install directory name |
| `type` | yes | `"game"` in v1; `"theme"` reserved |
| `version` | yes | Semantic version |
| `api_version` | yes | Platform API the binary was built against |
| `architecture` | yes | `x86_64` |
| `graphics` | no | Hint, e.g. `gles3` |
| `installed_manifest` | yes | The complete `manifest.json` to place at `<app-id>/manifest.json`; must satisfy `schemas/game-manifest-v1.json` and its `id` must equal `app_id` |
| `files` | yes | Every file in the package, in blob order; no duplicates; no absolute paths; no `..` |
| `merkle_root` | yes | Root of the content hash tree (§4) |
| `data_version` | no | Save-data schema version; default 1 (§8) |
| `sig_alg` | yes | `"ed25519"` |

Package rules:

- `files` paths use `/` separators, are relative, and must not contain `..` or
  start with `/`. Entries are sorted byte-wise by UTF-8 path, have no duplicates,
  and contain only `path`, `size` and `sha256` (lowercase 64-hex). Verifiers
  reject unsorted, duplicate or unsafe paths.
- Exactly one `files` entry must be `manifest.json`; its blob bytes must equal
  the canonical JSON of `installed_manifest` (see below). `installed_manifest.id`
  must equal `app_id`; `installed_manifest.executable` (and declared `icon`) must
  exist in `files`.
- The concatenated blobs appear **in the order listed in `files`**.
- Total size is the sum of `files[].size`; a verifier must reject any mismatch
  with the actual payload (`size_mismatch`).
- **Canonical JSON** (header, `installed_manifest` and the `manifest.json` blob):
  sorted keys (recursively), compact separators `,` and `:`, UTF-8
  (`ensure_ascii=False`), no trailing newline. The header is serialized
  canonically; the project's `manifest.json` file may be pretty-printed/newline
  terminated, but the packaged `manifest.json` blob is always the canonical JSON
  of the parsed `installed_manifest`.
- Header optional fields: `name` and `graphics` are included when present in the
  manifest; `data_version` defaults to 1. `type` is `"game"` in v1 (`"theme"` is
  rejected with `unsupported_type` by v1 tooling).
- **File collection** (for the builder): every regular file under the project
  directory except `*.gpk`, any path with a segment starting with `.`
  (`.git/`, `.pkgignore`, `.DS_Store`, ...), and `.pkgignore` patterns. `.pkgignore`
  is a newline list of glob patterns (`#` comments/blank lines ignored), matched
  against the POSIX relative path with `fnmatchcase`; a trailing `/` excludes a
  directory subtree; no negation. Symlinks, non-regular files, unsafe paths,
  duplicate paths and missing `manifest.executable`/`icon` are rejected. No
  timestamps, file modes or compression are stored, so identical inputs produce
  byte-identical packages.

## 4. Content hash tree (Merkle)

The tree makes partial verification and future delta updates possible.

- Leaf hash: `SHA256(path_bytes || 0x00 || blob_bytes)` for every file, where
  `path_bytes` is the UTF-8 `files[].path`.
- Pairs are concatenated and hashed (`SHA256(left || right)`); the final odd
  node is promoted unchanged at each level.
- `merkle_root` is the lowercase hex SHA-256 of the root node. Leaves are taken
  in the sorted `files` order; implementations may stream blob bytes through the
  hashes (no whole-blob buffering required).
- v1 installs verify every leaf hash and recompute the root; Sprint 132 delta
  updates use a separate `.gpd` container with content-defined chunk recipes
  (§7.1) and do **not** change this tree construction. The host tooling locks
  the construction with a golden fixture in `playos-tools/sdk/tests/test_playos_pkg.py`.

## 5. Signature

- **Platform key** signs packages — the same Ed25519 key infrastructure as game
  manifests (Sprint 12, `playos-init/src/security/game_key.h`). Development
  images embed the dev key; production key rotation is a release-engineering
  decision recorded elsewhere.
- The signature is a raw 64-byte Ed25519 signature, stored inside the container
  as the trailing `sig_len` block.
- Verification order on-device: container structure → header parse → signature
  over the signed byte range → per-file SHA-256 → Merkle root. The signature is
  checked **first**, before any blob is written to disk.

## 6. Install model

Paths: `/data/downloads/<app-id>-<version>.gpk` (staging),
`/data/games/<app-id>/` (installed), `/data/games/<app-id>.new/` (extract),
`/data/games/<app-id>.old/` (previous version).

1. **Stage** — download to `/data/downloads/`; free-space pre-check ≥
   package size + extract size + 64 MiB.
2. **Verify** — signature, per-file hashes, Merkle root (§5). Any failure
   deletes the staged file and aborts.
3. **Extract** — create `<app-id>.new/`, write every `files[]` blob, `fsync`.
   Path traversal is rejected at parse time. The format stores no file modes;
   the extractor must mark `manifest.executable` executable (and may apply
   fixed permissions to the installed tree). The S94 host extractor
   (`playos_cli.package.extract_package`) verifies first, re-hashes each blob
   while writing, sets the manifest executable `0755`, other files `0644` and
   directories `0755`.
4. **Swap** — rename `<app-id>/` → `<app-id>.old/` (if present, delete the
   previous `.old`), then `<app-id>.new/` → `<app-id>/`. On any failure,
   restore the previous directory.
5. **Record** — write the installed version to the library index (same index
   the shell already scans).

Rollback: `uninstall`-time or a failed boot of the app can restore `<app-id>.old/`
for one version. Save data is never moved by install/rollback.

## 7. Update flow

When an app has an available update (catalog highest version != installed
version), the worker may use a signed delta package (`.gpd`, §7.1) from the
store's signed `deltas.json` index (Part XI §7.2) when the installed version and
package identity match a delta base and all delta/base checks pass:

1. read installed version from `/data/games/<app-id>/manifest.json` and the
   installed full-package `sha256` from its entitlement record;
2. match a `deltas.json` entry for `(app_id, from_version, from_sha256,
   to_version == catalog version, to_sha256 == catalog item sha256)`;
3. download the `.gpd` (free-space check: delta size + target `payload_size` +
   safety margin), verify structure/schema/compatibility/platform signature and
   catalog/entitlement bindings;
4. validate installed base files against the signed base file table, apply
   copy/insert recipes into `/data/games/<app-id>.new/`, verify target file
   hashes, target Merkle root and canonical manifest;
5. atomically swap `<app-id>` → `.old`, `.new` → `<app-id>`, and write the
   entitlement record with the target package `sha256` (rolling back the swap on
   entitlement failure).

**Fallback:** any missing/invalid/unusable delta (no index/entry, download/
signature/base/hash/Merkle/op/space/apply error) leaves the installed app
untouched, removes delta/staging and transparently completes via full-package
replacement: catalog version download → `.gpk` verification/extraction/swap →
entitlement. Saves/cache stay untouched. Full-package `.gpk` remains the
canonical install artifact.

### 7.1 Delta package format (`.gpd`, `gpd-1`)

Sprint 132 adds a separate signed delta container; `gpk-1` bytes/verification
are unchanged. Header schema: `schemas/gpd-header-v1.json`.

```text
[ 4B magic "GPD1" ]
[ 4B header_len u32 LE ]
[ canonical JSON header ]
[ concatenated insert blobs in recipe order ]
[ 4B sig_len u32 LE = 64 ]
[ 64B Ed25519 signature over bytes 0 .. start of sig_len ]
```

Header fields (canonical JSON; strict schema, no unknown keys):

```json
{
  "format": "gpd-1",
  "sig_alg": "ed25519",
  "app_id": "com.example.game",
  "api_version": 1,
  "architecture": "x86_64",
  "base": {
    "version": "1.2.0",
    "package_sha256": "…base .gpk sha256…",
    "merkle_root": "…base merkle_root…",
    "files": [{"path": "bin/game", "size": 1834224, "sha256": "…"}]
  },
  "target": {
    "version": "1.3.0",
    "package_sha256": "…target .gpk sha256 (matches catalog item sha256)…",
    "payload_size": 2000000,
    "merkle_root": "…target merkle_root…",
    "installed_manifest": {"…canonical target manifest…": "…"},
    "graphics": "gles3",
    "files": [{
      "path": "bin/game",
      "size": 1840000,
      "sha256": "…",
      "recipe": [
        {"op": "copy", "source": "bin/game", "offset": 0, "length": 65536},
        {"op": "insert", "size": 2048, "sha256": "…"}
      ]
    }]
  },
  "chunking": {"algorithm": "cdc-gear64", "min": 16384, "avg": 65536, "max": 262144}
}
```

Rules:

- `base.files` and `target.files` are sorted byte-wise by UTF-8 path; paths are
  safe relative paths (no absolute/`..`/backslash/control characters). Target
  `files` cover the exact target tree; `target.payload_size` is the sum of
  target file sizes; `target.merkle_root` uses the existing per-file Merkle
  construction (§4); `target.installed_manifest` is the canonical
  `manifest.json` blob and `id` equals `app_id`.
- **Recipes:** each target file has a non-empty ordered recipe of `copy` /
  `insert` ops. `copy` references a `source` path present in `base.files` plus
  `offset`/`length` (0 ≤ offset, length > 0, offset+length ≤ source size);
  `insert` references `size` bytes from the container's insert blob stream in
  recipe order with a matching `sha256`. A recipe must produce exactly
  `target.files[].size` bytes. Unchanged files are one copy op; changed files
  mix base range copies and inserts.
- **CDC:** host tooling chunks target/base files with deterministic gear-based
  content-defined chunking (`cdc-gear64`, min 16 KiB, average 64 KiB, max 256
  KiB, fixed parameter/gear table constants) and matches chunk hashes to base
  chunks; no compression is used in v1. The device applier only interprets
  copy/insert ops (no CDC/bsdiff library).
- **Limits:** header ≤ 16 MiB; ≤ 4096 base/target files; ≤ 1,000,000 total ops;
  insert blob totals ≤ 4 GiB; reject unsafe paths, unknown header/op fields,
  out-of-range ranges and size/order violations before any write.
- **Signature/identity:** the platform package key (same Ed25519 trust root as
  `.gpk`) signs the delta bytes before the trailing `sig_len`. Verification
  order: structure/bounds → header schema → compatibility (`api_version` ≤
  running `PLAYOS_API_VERSION`, `architecture` matches) → signature → bindings
  (`app_id`; `target.version`/`target.package_sha256` match the catalog item;
  `base.version`/`base.package_sha256` match installed manifest + entitlement) →
  base file table vs installed tree → streaming apply to `<app-id>.new/` →
  target file sizes/SHA-256 + target Merkle root + canonical manifest →
  atomic swap. Target package `package_sha256` is the full target `.gpk` digest
  (catalog item `sha256`); it is bound through the signed delta header and
  catalog, while the reconstructed tree is verified via per-file hashes +
  target Merkle root + canonical manifest.
- **Delta error names (canonical):** `unsupported_format`, `invalid_structure`,
  `invalid_header`, `invalid_manifest`, `manifest_mismatch`, `unsafe_path`,
  `api_too_new`, `arch_mismatch`, `invalid_signature`, `size_mismatch`,
  `hash_mismatch`, `bad_merkle`, `base_mismatch`, `catalog_mismatch`.
  `playos pkg verify-delta` reports these; the worker treats any delta failure
  as internal and falls back to the full `.gpk`.

## 8. Save-data separation and migrations

- The package must not contain any path outside its install directory; saves
  are outside the package by construction.
- `data_version` declares the save-data schema. v1 rule: an app whose
  `data_version` differs from the installed one is **rejected with a clear
  error** ("save data version mismatch") until a migration runner exists.
- Versioned migrations (ideas.md §14.2) are future work; the field reserves the
  contract now.

## 9. Tooling (implemented host-side in Sprint 93)

| Tool | Where | Purpose |
|---|---|---|
| `playos pkg package` | `playos-tools/sdk` | Build a `.gpk` from a project directory on any machine (SDK-first, no device) |
| `playos pkg verify` | `playos-tools/sdk` | Verify signature + hashes + Merkle root; used by CI and stores |
| `playos pkg inspect` | `playos-tools/sdk` | Print the header + file list without extracting |
| `playos pkg delta` | `playos-tools/sdk` | Build a deterministic signed `.gpd` delta between two `.gpk` packages (Sprint 132) |
| `playos pkg verify-delta` | `playos-tools/sdk` | Verify `.gpd` structure/signature/ops; with `--base-dir`, validate base files and reconstruct/verify target |

The package builder must be deterministic: canonical JSON (sorted keys), stable
blob order (files sorted by path), fixed mtimes, no compression. The host
implementation is stdlib-only (vendored RFC 8032 Ed25519, streaming hashes) and
uses the dev key by default (`~/.playos/dev-key.sec` for signing, the embedded
dev public key for verification; `--key` overrides). The device install client
remains future work.

## 10. Compatibility rules

- `format != "gpk-1"` → reject with `unsupported_format`.
- `api_version >` running `PLAYOS_API_VERSION` → reject with `api_too_new`.
- `architecture !=` running architecture → reject with `arch_mismatch`.
- Any structural violation → reject **before** any write outside `/data/downloads/`.

### Host verification error names (canonical)

`playos pkg verify` reports one of these `code` values (exit 1) after the check
order **structure/bounds → header schema → compatibility → signature → per-file
size/SHA-256 → Merkle → manifest consistency**:

| Code | Meaning |
|---|---|
| `unsupported_format` | Bad magic or `format != "gpk-1"` |
| `invalid_structure` | Truncated/oversized header, `sig_len != 64`, truncated/trailing bytes |
| `invalid_header` | Header JSON/schema/type/sort violation |
| `invalid_manifest` | `installed_manifest` fails manifest validation or references a missing executable/icon |
| `manifest_missing` | No `manifest.json` file entry |
| `manifest_mismatch` | `manifest.json` blob ≠ canonical `installed_manifest`, or `installed_manifest.id != app_id` |
| `unsafe_path` | Absolute/`..`/backslash/empty/control path |
| `duplicate_path` | Duplicate `files[].path` |
| `unsupported_type` | `type != "game"` in v1 |
| `api_too_new` | `api_version` above supported `PLAYOS_API_VERSION` |
| `arch_mismatch` | `architecture` mismatch |
| `invalid_signature` | Signature verification failed |
| `size_mismatch` | Declared file sizes ≠ payload bytes |
| `hash_mismatch` | Per-file SHA-256 mismatch |
| `bad_merkle` | Recomputed Merkle root ≠ `merkle_root` |

Part XII §6 client error names map to these: `package_unsupported_format` ←
`unsupported_format`; `package_signature_invalid` ← `invalid_signature`;
`package_hash_mismatch` ← `size_mismatch`/`hash_mismatch`/`bad_merkle`;
`api_too_new` and `arch_mismatch` are unchanged. The store catalog errors use
`invalid_catalog`, `invalid_catalog_signature`.

Delta packages use the same structure/header/signature/size/hash/Merkle error
names where applicable, plus `base_mismatch` (installed base tree/identity
differs from `base.files`/`base.package_sha256`) and `catalog_mismatch` (target
version/package_sha256 differs from the catalog item). The worker maps all delta
failures to full-download fallback rather than surfacing a new Shell error.

## Manifest license metadata (Sprint 154)

`manifest.json` may include an optional `license` string (SPDX identifier or short
expression, 1–200 characters, no control characters/surrounding whitespace). It is
additive metadata; existing manifests without it remain valid. `playos publish` carries a
manifest license into the Store app-level metadata when the publisher has not set one;
the Store app page displays the publisher's license (or “License not specified”) and links
to the Licenses page. Publisher games keep their chosen license — the PlayOS code license
does not apply to game packages. See `licensing.md`.
