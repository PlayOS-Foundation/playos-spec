# Part X — Package Format (`.gpk`)

> **Status:** v1 — host tooling implemented in Sprint 93 (`playos pkg
> package|verify|inspect` in `playos-tools/sdk`); the on-device install client is
> not implemented yet (S24+/future). This chapter is the contract that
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
- v1 installs verify every leaf hash and recompute the root; delta updates are
  future work but must not change the tree construction. The host tooling locks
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

Whole-package replacement in v1: the client compares the installed version with
the catalog's version and downloads the new `.gpk`. The Merkle root is the
future hook for block-level deltas (unchanged assets are re-downloaded today).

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
