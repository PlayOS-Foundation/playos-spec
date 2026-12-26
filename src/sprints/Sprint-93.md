# Sprint 93 — Deterministic `.gpk` Packaging, Signing and Store Tooling

**Goal:** Implement the `.gpk` package format and static-store host tooling from
`package-format.md` / `store-tooling.md`: deterministic package build from an SDK project,
signature verification, inspection, and a static store init/add/sign/publish flow usable by
developers, CI and agents without a device.

**Primary outcome:** `playos pkg package|verify|inspect` and `playos store
keygen|init|add|sign-catalog|verify|serve` plus `playos publish` work per spec; two identical
inputs produce byte-identical `.gpk`; invalid/tampered packages are rejected with the
canonical error names; a static store built by the tools verifies (`store verify` and
`pkg verify`) in CI.

**Status:** 🟢 Done (2026-12-26) — deterministic `.gpk` packaging/signing/verification,
static store v1 tooling, tests, docs, spec clarifications and checker/CI updates
implemented; see Result.

**Sequencing:** After [Sprint 91](Sprint-91.md) (done 2026-12-26: CLI/manifest validation);
can overlap [Sprint 92](Sprint-92.md). Touches `playos-tools` (CLI package/store modules,
tests, docs, checker/CI), `playos-spec` (package/store/marketplace/store-client
clarifications + status), `playos-refdistro` only for dev key/docs pointer if needed; no
device runtime install client in this sprint (S94/S24+). S24 P2 consumes this sprint's
packaging/store commands as its P1.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/package-format.md`, `store-tooling.md`, `marketplace.md`,
`store-client.md` §6 (normative contracts and name mappings),
`playos-spec/schemas/{game-manifest-v1,gpk-header-v1,catalog-v1}.json`,
`playos-tools/sdk/bin/playos` and `sdk/py/playos_cli/` (S91 CLI, manifest validation,
error envelope/exit codes, tests), `playos-tools/docs/sdk.md`, `playos-tools/.gitignore`,
`playos-tools/tools/check-sdk-docs.sh`, `playos-tools/.github/workflows/sdk-verify.yml`,
the dev key files in `playos-refdistro/keys/dev/` (`manifest-key.pub`/`.sec`, README) and
`playos-init/src/security/game_key.h`, and `playos-refdistro/scripts/sign-manifest.sh`.

### State of the world (condensed — still authoritative)

- `.gpk` is specified in `package-format.md` (container `GPK1` + header length/JSON +
  blobs + signature length/Ed25519) and `store-tooling.md` defines the command surface.
  Schemas already exist: `gpk-header-v1.json` (header required fields/constraints, `files`
  items `additionalProperties:false`) and `catalog-v1.json` (required catalog keys
  `catalog_version`, `store_id`, `generated_at`, `items`, `signature`; each item requires
  `app_id`, `type`, `version`, `size`, `sha256`, `url`, **`min_api`**; optional `name`,
  `description`, `icon_url`; `additionalProperties:false`). **No `.gpk` implementation
  exists yet.**
- S91 provides `sdk/bin/playos` + `sdk/py/playos_cli/` (stdlib Python 3.8+; `cli.py`,
  `manifest.py` with bundled `game-manifest-v1.json` pinned SHA-256, `errors.py`
  `CliError(exit_code/code/extra)`, JSON-on-success-and-failure envelope, `--json`
  handling with `--` extras). Existing 37 tests in `sdk/tests/test_playos_cli.py` must stay
  green; `tools/check-sdk-docs.sh` (231 local checks) and `sdk-verify.yml` gate docs/tests.
- Dev keys: `playos-refdistro/keys/dev/manifest-key.pub` is raw 32-byte Ed25519 public key
  and byte-equals `playos-init/src/security/game_key.h` (`PLAYOS_MANIFEST_PUBKEY`);
  `manifest-key.sec` is a 64-hex-character + newline seed (32 bytes) whose derived pubkey
  matches. `sign-manifest.sh` uses host `cryptography`; **GitHub `ubuntu-latest` does not
  provide `cryptography` by default and CI is stdlib-only**, so the CLI must not require it.
- `store-tooling.md` §2 default signing key is `~/.playos/dev-key.sec` (created on first
  use) while §3 says default verify key is the embedded dev public key — a freshly created
  random local key cannot verify against the embedded dev key; resolve per Decision 5.
- Spec reference inconsistencies to clarify in this sprint: Part XII §6 uses
  `package_*` client error names while `package-format.md` §10 and S93 use
  `unsupported_format`/`invalid_signature`/`bad_merkle`; `catalog-v1.json` requires
  `min_api` and `signature` even when `store init` says "unsigned"; `store-tooling.md` §3
  cites "Part XII §6 error name" for host verify; canonical JSON/catalog signature encoding
  and `store_id`/`generated_at` rules are unspecified; `package-format.md` has no file-mode
  field (on-device extraction must mark `manifest.executable` executable — future client).
- `package-format.md` §9 says `playos pkg package` lives in `playos-sdk` while
  `store-tooling.md` §1 places the tool home in `playos-tools/sdk`; implement in
  `playos-tools/sdk/py/playos_cli` (the SDK CLI is the shipped surface).
- `playos pkg`/`playos store`/`playos publish` command names/paths are specified in
  `store-tooling.md`; keep matching them exactly (the added `store verify` helper must be
  documented/tested and reflected in the spec clarification).
- `playos-tools/.gitignore` does not yet ignore `*.gpk` or store secret files; the S90
  checker requires explicit coverage of new committed modules/docs/tests and compiles
  `sdk/py/playos_cli/*.py` and `sdk/tests/*.py` in memory.

### Gotchas that will cost hours

- **Crypto: vendor a small auditable RFC 8032 Ed25519 implementation** in
  `sdk/py/playos_cli/ed25519.py` (stdlib `hashlib` only; no `cryptography`/PyNaCl/pip
  dependency) — CI cannot rely on `cryptography`. Test against RFC 8032 §7.1 vectors and
  (when importable) cross-check signatures with `cryptography`; signing is deterministic.
  Support streaming/hash-based signing and verification so large packages (the spec example
  is 483 MB) are never loaded whole into memory (Ed25519 needs `SHA512(prefix||M)` and
  `SHA512(R||A||M)`; feed the signed range through hashlib chunks; Merkle leaves hash
  `path || 0x00 || blob` in chunks). Do not leak private seeds in logs/JSON/errors.
- **Determinism is per-input and canonical:** sorted files/paths byte-wise (UTF-8), canonical
  JSON (see Decision 3: `sort_keys=True`, `separators=(",", ":")`, `ensure_ascii=False`,
  UTF-8, no trailing newline), no timestamps/random IDs in header, no compression, no modes
  or mtimes in the header; test byte-identical outputs from two clean temp project dirs at
  different paths with different mtimes.
- **Canonical manifest blob:** the project's `manifest.json` may be pretty-printed (the
  templates are). `installed_manifest` is the parsed project manifest; the `manifest.json`
  blob inside the package must be the **canonical JSON bytes of `installed_manifest`**, not
  the raw project file. Verifier: `manifest.json` blob bytes == canonical JSON of
  `installed_manifest`, JSON-equal and `installed_manifest.id == app_id`; manifest validated
  with S91's validator (all fields incl. cloud arrays preserved). Header JSON is serialized
  canonically too; signature covers exact bytes from offset 0 through the end of the last
  blob (everything before the trailing `sig_len`).
- **Signature/container bounds:** `header_len` u32 LE, bounded (reject truncated/oversized
  header, e.g. > 16 MiB guard) before JSON parse; `sig_len` must be exactly 64; no trailing
  bytes after the signature; verify order = structure → header parse/schema → compatibility
  (format/type/api/arch) → signature → per-file size/SHA-256 → Merkle. Part X says
  signature before blob verification; never write outside the output file on failure.
- **Path collection safety:** reject absolute paths, `..`, backslashes, empty/`.` segments,
  NUL/control chars, duplicates, symlinks and non-regular files (document `unsupported_file`
  / `unsafe_path`; do not follow symlinks). Dotfiles mean any path segment starting with `.`
  (excludes `.git/`, `.pkgignore`, `.playos-*`, `.DS_Store`). `.pkgignore` is excluded as a
  dotfile; define its syntax precisely in Decision 4 and test it. If the output `.gpk` is
  inside the project, write it via a temp file created outside collection or exclude it.
- **`app_id` reverse-DNS nuance:** spec text says reverse-DNS, but the manifest schema and
  S91 `playos new` default id is the target directory name (a safe slug such as `my-game`).
  Do not add a stricter regex in S93 that breaks S91-created projects; require a path-safe
  non-empty id (S91 `is_safe_id`) equal to `manifest.id`, and record the clarification (if
  strict reverse-DNS is desired, change `game-manifest-v1.json` + S91 validator first).
- **Store catalog schema:** `catalog-v1.json` requires `store_id`, `generated_at`, `items[]`
  and `signature`, and **`min_api` per item**. `store init` must emit a schema-valid
  catalog with `items: []` and `signature: ""` (unsigned marker); `store add` sets
  `min_api` from the package header `api_version`, `size`/`sha256` from the `.gpk` file,
  `url` from `--base-url` + canonical filename, and re-signs. `signature` is standard
  base64 of the raw 64-byte Ed25519 signature over canonical JSON with the `signature` key
  omitted; `generated_at` is UTC `YYYY-MM-DDTHH:MM:SSZ` (deterministic override via
  `SOURCE_DATE_EPOCH` or `--generated-at` for tests/CI; default current time). Define
  `store_id` (default: store directory basename, overridable `--store-id`).
- **Error names and exit codes must be aligned across docs:** see Decision 6. `pkg package`
  uses spec exit codes 0/2/3/4 (invalid manifest = 2), which intentionally differs from
  S91 `playos validate` (invalid manifest = 1); `pkg verify` = 0/1/2; global usage/argparse
  = 2. Update `docs/sdk.md`'s exit-code contract to document command-specific exceptions,
  and update `package-format.md` §10 / `store-tooling.md` §3 / `store-client.md` §6 with
  the canonical name table + Part XII mapping.
- **Key format/default conflict:** lock the Decision 5 resolution (secret files = 64-hex
  seed + newline, mode 0600; public key files = raw 32 bytes / hex / base64 accepted;
  default verify = bundled dev public key byte-equal to `game_key.h`/`manifest-key.pub`;
  default signing = `~/.playos/dev-key.sec` created on first use with sibling
  `~/.playos/dev-key.pub`; `pkg package` prints the public key/fingerprint, and packages
  signed with the auto-created key verify with `--key ~/.playos/dev-key.pub`; signing with
  `playos-refdistro/keys/dev/manifest-key.sec` verifies with the default key).
- **Don't depend on git/network:** `publish --store` v1 is a **local store directory**
  only; `--store` URLs are rejected with a clear error (the operator/CI clones the store
  checkout and runs publish there); `--token` (v2 hosted) is rejected as unsupported. No
  automatic `git commit/push`; no network in `pkg`/`store` except `store serve` binding a
  local HTTP port.
- **`store serve` is testable/dev-only:** default `--host 0.0.0.0 --port 8080` (allowed
  `--port 0`/`--host 127.0.0.1` for tests), prints `catalog_url` + base64 public key,
  serves only the store directory (`http.server`), no auth/TLS; tests bind loopback
  ephemeral port, fetch `catalog.json`, then terminate the process.
- **Do not accidentally commit generated `.gpk`/stores/secrets:** add `.gitignore` patterns
  (`*.gpk`, `store.key.sec`, `*.playos-store/` or similar; never ignore repo dev keys
  `playos-refdistro/keys/dev`), keep test artifacts in temp dirs; test keys generated in
  temporaries.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 93 — Deterministic .gpk Packaging, Signing and Store Tooling.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-93.md, then
playos-spec/src/package-format.md, store-tooling.md, marketplace.md, store-client.md,
playos-spec/schemas/{gpk-header-v1,catalog-v1,game-manifest-v1}.json,
playos-tools/sdk/bin/playos and sdk/py/playos_cli/ from S91, docs/sdk.md, .gitignore,
tools/check-sdk-docs.sh, .github/workflows/sdk-verify.yml, and the dev key/init verification
code (playos-refdistro/keys/dev/, playos-init/src/security/game_key.h, sign-manifest.sh).

WORK ISOLATED: implement package/store tooling, tests and docs in playos-tools; playos-spec
is read-only except S93-T4 spec clarifications/status/Result and playos-memorymap close-out.
Do not change device runtime/init behavior or implement on-device .gpk install (S94+).

DELIVERABLE: spec-conformant deterministic GPK1 package/verify/inspect with vendored
stdlib-only Ed25519 + streaming hashing, full tamper/error-name/exit-code matrix; static
store keygen/init/add/sign-catalog/verify/serve + publish v1 (local store dir); CLI
JSON/exit integration; tests (RFC 8032 vectors, golden package vector, determinism,
tamper matrix, catalog schema/signature, store refusing invalid packages); docs + sample
store workflow; spec clarifications/status; S90 checker + sdk-verify CI updated.
```

---

## Decisions locked

1. **Implement the spec command surface, plus a documented `store verify`:**
   `playos pkg package <project-dir> <out.gpk>`, `playos pkg verify <file.gpk>`,
   `playos pkg inspect <file.gpk> [--files]`,
   `playos store keygen <store-dir> [--force]`,
   `playos store init <store-dir> [--store-id ID]`,
   `playos store add <store-dir> <file.gpk> [--base-url URL]`,
   `playos store sign-catalog <store-dir> [--generated-at TS]`,
   `playos store verify <store-dir> [--key PUB]`,
   `playos store serve <store-dir> [--host H] [--port N]`,
   `playos publish --store <store-dir> <file.gpk>` (v1 local store directory only;
   hosted/token v2 and `--store <url>` return explicit unsupported errors). All commands
   accept `--json`.
2. **Crypto is stdlib-only and streaming:** vendor a small auditable RFC 8032 Ed25519
   implementation at `playos_cli/ed25519.py` (`hashlib` only; no `cryptography`/pip
   dependency), with RFC 8032 §7.1 vector tests and optional `cryptography` parity when
   importable. Sign/verify the package's signed byte range via streaming SHA-512 hashing
   (no whole-package memory load); per-file/Merkle hashing streams chunks; raw 64-byte
   signatures, deterministic Ed25519. Key generation uses `secrets.token_bytes(32)`.
3. **Format and signing follow `package-format.md` verbatim, with canonicalization rules:**
   - Container: `GPK1` + u32 LE `header_len` + header UTF-8 JSON + blobs in `files` order +
     u32 LE `sig_len` (must be 64) + raw 64-byte signature; signature covers bytes from
     offset 0 through the last blob (everything before `sig_len`); no compression/trailing
     bytes; guard header length (e.g. ≤ 16 MiB).
   - Canonical JSON: `json.dumps(obj, sort_keys=True, separators=(",", ":"),
     ensure_ascii=False)` encoded UTF-8 with no trailing newline. Header is serialized
     canonically; the `manifest.json` blob is the canonical JSON bytes of
     `installed_manifest` (the parsed project manifest, not the raw project file).
   - Header fields: `format:"gpk-1"`, `app_id` (= manifest id), `type:"game"`, `name` and
     `graphics` when present in the manifest, `version`, `api_version`, `architecture`,
     `installed_manifest`, `files`, `merkle_root`, `data_version` (1 unless manifest/tool
     provides; v1 default 1), `sig_alg:"ed25519"`. `files` sorted byte-wise by UTF-8 path;
     `files` entries only `path`/`size`/`sha256` (lowercase 64-hex); exactly one
     `manifest.json`; verifier rejects unsorted `files`, duplicates, unsafe paths, missing or
     mismatched `manifest.json`, and `installed_manifest.id != app_id`.
   - Merkle (§4): leaf = `SHA256(utf8(path) || 0x00 || blob_bytes)`; parent =
     `SHA256(left || right)`; odd node promoted unchanged; `merkle_root` = lowercase hex of
     the root; one golden package fixture/hash committed in tests to lock the construction.
4. **File collection / ignore rules (`store-tooling.md` §2, clarified):** collect every
   regular file under the project directory; exclude files matching `*.gpk`, any path with
   a segment starting with `.` (includes `.git/`, `.pkgignore`, `.DS_Store`), and patterns
   from `.pkgignore` (one pattern per line, `#` comments and blank lines ignored, matched
   against the POSIX relative path with `fnmatchcase`; a trailing `/` excludes the directory
   subtree; no negation). Reject absolute/`..`/backslash/NUL/control paths, duplicates,
   symlinks and non-regular files with structured errors. If output is inside the project,
   exclude the output path and write via a temp file + atomic replace. `manifest.json` is
   always stored canonically; all other files are raw bytes.
5. **Keys (clarifies the store-tooling §2/§3 conflict):**
   - Secret files (dev/store) are 32-byte Ed25519 seeds stored as 64 hex chars + newline,
     mode `0600` (matches `keys/dev/manifest-key.sec` and `store.key.sec`); public files are
     raw 32 bytes (`manifest-key.pub`, `store.key.pub`), with hex/base64 also accepted when
     reading; published/store-key output is standard base64 of the raw public key.
   - Default signing key: `--key` > `PLAYOS_DEV_KEY` > `~/.playos/dev-key.sec`, created on
     first use (`0700` dir, seed `0600`) with sibling `~/.playos/dev-key.pub` (raw 32 bytes)
     written; never print/log seed material. `pkg package` prints the signing public key
     base64/fingerprint and reports it in JSON.
   - Default verify key: bundled dev public key constant in the package module, byte-equal
     to `playos-init/src/security/game_key.h` and `playos-refdistro/keys/dev/manifest-key.pub`
     (test asserts equality when siblings exist); `--key` overrides with a public key file
     (raw 32 / hex / base64; verify rejects a secret-only context ambiguity). Packages
     signed with the auto-created local key verify with `--key ~/.playos/dev-key.pub`;
     compatibility test signs with `keys/dev/manifest-key.sec` and verifies with the default
     key.
   - Store keys: `store keygen` writes `store.key.sec` (0600) and `store.key.pub` (raw 32),
     refuses overwrite unless `--force`, prints base64 public key; `store init` generates
     the key pair if absent. Never use production/platform keys as test defaults.
6. **Error names and exit codes (canonical table; update spec docs to match):**
   - `pkg verify` error `code` values: `unsupported_format` (bad magic/format != gpk-1),
     `invalid_structure` (truncated/bounds/header too large/trailing bytes/sig_len != 64 →
     use `invalid_structure` or dedicated `invalid_sig_length`; pick and document),
     `invalid_header`, `invalid_manifest`, `manifest_missing`, `manifest_mismatch`,
     `unsafe_path`, `duplicate_path`, `unsupported_type`, `api_too_new`, `arch_mismatch`,
     `invalid_signature`, `size_mismatch`, `hash_mismatch`, `bad_merkle`.
   - Part XII client names map (`unsupported_format`→`package_unsupported_format`,
     `invalid_signature`→`package_signature_invalid`, size/hash/Merkle→
     `package_hash_mismatch`; `api_too_new`/`arch_mismatch` same); record the mapping in
     `store-client.md` §6 and the host error table in `package-format.md` §10 /
     `store-tooling.md` §3.
   - Exit codes: global CLI usage/argparse = 2; `pkg package`: 0 ok, 2 invalid manifest/usage,
     3 packaging error (collection/IO/path/structure while building), 4 signing error;
     `pkg verify`: 0 verified, 1 verification failure, 2 usage; `pkg inspect`: 0 ok,
     1 unreadable/invalid structure, 2 usage; `store keygen|init|add|sign-catalog|verify`:
     0 ok, 1 verification/runtime failure, 2 usage; `publish`: 0 ok, 1 runtime/verify/store
     failure, 2 usage or unsupported `--token`/store URL. `--json` emits one JSON object on
     stdout for success/failure (S91 envelope); docs update the S91 exit-code paragraph to
     note these command-specific codes (`playos validate` remains 1 on invalid manifest).
7. **No device runtime claim:** package output is a verifiable host artifact; device `.gpk`
   install remains future (S94/S24+). File modes are not in the format; note in
   `package-format.md` §6 that a future installer marks `manifest.executable` executable
   on extraction. S94 dev deploy may use verified payload extraction or existing
   `/data/games` install.
8. **Static store v1:** layout `catalog.json`, `store.key.sec`, `store.key.pub`; package
   files copied to `<store>/<app_id>-<version>.gpk` (canonical filename; URL = `--base-url`
   (default `http://127.0.0.1:8080/`, trailing slash normalized) + filename). Catalog:
   `catalog_version:1`, `store_id` (default store dir basename, `--store-id` override),
   `generated_at` UTC (`SOURCE_DATE_EPOCH`/`--generated-at` deterministic override),
   `items` sorted by `(app_id, version)`, replace item with same `app_id` on add; item
   fields exactly per `catalog-v1.json` (required `app_id`, `type`, `version`, `size`,
   `sha256` of `.gpk` file, `url`, `min_api` = header `api_version`; optional `name`,
   `description`, `icon_url` from manifest/args only when non-empty); signature = base64
   Ed25519 over canonical JSON with `signature` omitted; `store init` emits `signature: ""`
   + empty items unless a key is present and signing is requested; `store add`/`sign-catalog`
   re-sign; `store verify` validates catalog schema, signature (store.key.pub or `--key`),
   item sha256/size for local package files; `store serve` prints catalog URL + public key
   and serves only the store dir. `publish` v1 = local store-dir stage + `store add`; no
   git/network operations.
9. **`app_id` validation:** use S91 `is_safe_id` (non-empty, no `/`,`\`,`..`, whitespace or
   control chars; letters/digits/._-), `app_id == installed_manifest.id`; do not enforce a
   stricter reverse-DNS regex in S93 (record the clarification; keep S91-created projects
   packageable).
10. **Spec clarifications, docs, checker/CI are in scope:** S93-T4 updates
    `package-format.md` (status/tooling implemented, canonical JSON, file collection/
    `.pkgignore`, symlink/mode notes, Merkle ordering, error names), `store-tooling.md`
    (status, `store verify`, catalog/key/generated_at rules, error names/exit codes,
    publish v1 local, key formats), `marketplace.md` (catalog signature encoding/canonical
    JSON), `store-client.md` §6 mapping; `playos-tools` docs (new `docs/packaging.md` +
    README/AGENTS/copilot-instructions/docs/sdk.md updates, planned becomes S94–S95),
    `tools/check-sdk-docs.sh` (required modules/docs/tests, coverage tokens, `.gitignore`
    patterns), `.github/workflows/sdk-verify.yml` (package/store round-trip smoke), and
    `.gitignore` (`*.gpk`, store secret files).

---

## Design

### Package builder/verifier

```text
project/ --pkg package--> deterministic GPK1 (signed)
   ├─ validate manifest.json against game-manifest-v1 (S91 validator; app_id safe id)
   ├─ collect/validate/sort files + .pkgignore + reject dotfiles/*.gpk/symlinks/unsafe
   ├─ canonicalize manifest.json blob; stream per-file SHA-256 + leaf hashes; Merkle root;
   │  build canonical header (installed_manifest included)
   ├─ stream signed range (magic+header_len+header+blobs) through Ed25519 (hash streaming)
   └─ write temp + u32 sig_len + raw 64-byte sig, atomic rename
verify: structure/bounds -> header parse/schema -> compat (format/type/api/arch) ->
        signature over exact signed range -> per-file size/SHA-256 -> Merkle -> manifest checks
inspect: parse structure/header; pretty header + file table (--files lists files only);
         --json structured header/files; corrupt file exits 1
```

- `pkg verify` plain output prints the store-tooling sample lines (`gpk: ...`, `structure OK`,
  `signature OK (dev key)`/custom key label, `sha256×N OK`, `merkle OK`) and on failure the
  error code + message (stderr), exit 1; `--json` returns `{ok, file, header_summary,
  checks:[{name, ok, detail}], error?}`.
- Hash/sign/verify operate on file streams (chunked reads) and never load blobs/project files
  wholly; `files` ordering and blob offsets are deterministic.
- `store add`/`publish` use the same verify implementation (single module; no duplicated
  verification logic).

### Static store v1

- `store keygen <dir>`: creates dir; writes `store.key.sec` (0600) + `store.key.pub` (raw
  32 bytes, 0644); refuses overwrite unless `--force`; prints base64 public key.
- `store init <dir> [--store-id ID]`: creates dir if needed; generates keys if absent;
  writes schema-valid `catalog.json` (`catalog_version:1`, `store_id`, `generated_at`,
  `items:[]`, `signature:""`); prints store id + public key.
- `store add <dir> <file.gpk> [--base-url URL]`: verifies package (full Part X order);
  copies to `<dir>/<app_id>-<version>.gpk`; updates/replaces item (`min_api` from header);
  sorts items; re-signs catalog; prints item + catalog signature fingerprint.
- `store sign-catalog <dir> [--generated-at TS]`: updates `generated_at` (or
  `SOURCE_DATE_EPOCH`), writes canonical catalog JSON (signature added), signs with
  `store.key.sec`; prints timestamp + public key fingerprint.
- `store verify <dir> [--key PUB] [--json]`: validates catalog against `catalog-v1.json`,
  verifies store signature (default `store.key.pub`/`--key`), checks each item's local
  `.gpk` file size/sha256 when present; exit 0/1.
- `store serve <dir> [--host 0.0.0.0] [--port 8080] [--json]`: static HTTP server, prints
  catalog URL + public key (JSON startup object when `--json`), logs requests to stderr;
  dev-only; `--port 0`/`--host 127.0.0.1` supported for tests.
- `publish --store <dir> <file.gpk> [--json]`: local store dir only; stages canonical
  filename + runs `store add`/sign; `--store <url>` and `--token` return explicit
  unsupported errors; never runs git or network operations.
- `store sign-catalog`/`add` write catalogs with canonical JSON (sorted keys, no trailing
  newline) so signatures are reproducible given `generated_at`/key; schema validation of
  produced catalog is part of tests.

Add tests and docs under `playos-tools` (`docs/packaging.md` package/store/publish guide,
quickstart workflow, dev-key security note, CI snippets, error-name/exit-code tables).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Package/store Python modules (`ed25519.py`, `package.py`/`pkg.py`, `catalog.py`/`store.py`) + CLI integration, canonical JSON/Merkle/streaming Ed25519 signing/verify/inspect, `.pkgignore`/path safety, static store commands + `store verify`, `publish` v1; tests/fixtures/golden vector; docs (`docs/packaging.md`, README/AGENTS/copilot-instructions/sdk.md, template READMEs if CLI packaging lines added); `.gitignore` patterns; extend `tools/check-sdk-docs.sh` + `.github/workflows/sdk-verify.yml`. |
| `playos-spec` | T4 clarifications/status updates: `package-format.md`, `store-tooling.md`, `marketplace.md`, `store-client.md` §6 (canonical JSON, collection/ignore, error-name table/mapping, key formats/defaults, catalog/`min_api`/signature encoding, `store verify`, publish scope, file-mode note) + close-out Result. |
| `playos-refdistro` | Dev key/public-key compatibility pointer/docs only if needed; no runtime/init change. |
| `playos-memorymap` | Close-out SDK feature page/STATUS updates only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S93-T1 | Implement canonical JSON, deterministic file collection/`.pkgignore`/path-safety/symlink rules, streaming SHA-256/Merkle + golden vector, GPK1 header/writer and `pkg inspect` with `--files`/`--json` | `playos-tools` | done |
| S93-T2 | Implement vendored stdlib RFC 8032 Ed25519 (RFC vectors + optional cryptography parity) with streaming sign/verify, `pkg package`/`pkg verify`, dev-key formats/defaults/dev-key compat, full tamper/error-name/exit-code matrix and determinism tests | `playos-tools` | done |
| S93-T3 | Implement static store v1 (`keygen/init/add/sign-catalog/verify/serve`) + `publish --store` (local dir only; v2/token/URL errors) with catalog-schema/signature/refuse-unverified tests and HTTP serve test | `playos-tools` | done |
| S93-T4 | Docs/packaging guide/checker/CI/.gitignore updates; spec clarifications/status (`package-format`, `store-tooling`, `marketplace`, `store-client`); sample store CI/evidence; close-out Result, pins, roadmap/STATUS/feature-page updates | `playos-tools`, `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos pkg package` produces byte-identical `.gpk` for identical project inputs across
   two clean temp paths with different mtimes; canonical header/installed_manifest (manifest
   blob canonicalized), sorted files/Merkle, streaming hashing, no timestamps/modes/random
   ids; a committed golden fixture/vector locks header + Merkle + signature construction.
2. `playos pkg verify` accepts valid packages and rejects the full matrix (tampered header,
   tampered blob/size, wrong Merkle, bad signature, `..`/absolute/duplicate/unsafe paths,
   unsorted files, `sig_len` != 64, truncated/trailing bytes, unsupported format,
   `api_too_new`, `arch_mismatch`, `unsupported_type`, missing/mismatched manifest, and
   signature-first ordering) with the canonical error names and exit codes (0/1/2);
   `inspect` works with `--files`/`--json`.
3. `playos store keygen/init/add/sign-catalog/verify` builds a static store whose catalog
   validates against `catalog-v1.json` (incl. `min_api`, `store_id`, `generated_at`,
   signature) and verifies with the store public key; `store add` refuses an unverified
   `.gpk`; `store serve` serves catalog/assets over loopback HTTP in a test; `playos publish
   --store` stages/adds in v1 and rejects hosted `--token`/URL clearly.
4. Ed25519 is stdlib-only (vendored, RFC 8032 vectors + optional cryptography parity); key
   files use locked formats/permissions; dev signing key default/override and the
   dev-key/init compatibility test work; private key material is never printed/logged and
   tests use temp keys/fixtures; existing 37 S91 tests and 37+ CLI tests remain green.
5. Docs cover package/store/publish v1 workflow, dev-key security, determinism/streaming
   verification and CI usage; `package-format.md`/`store-tooling.md`/`marketplace.md`/
   `store-client.md` reflect implemented status, clarifications and error-name mapping;
   `tools/check-sdk-docs.sh` and `sdk-verify.yml` cover the new modules/docs/tests and pass.
6. Result records fixtures/golden hashes, test counts, sample package hash, sample static
   store verification output, commands and any parked device-install check.

---

## Test Strategy

- **Host unit/integration (stdlib only, no exported SDK, no `cryptography` requirement):**
  RFC 8032 Ed25519 vectors (sign/verify, deterministic), optional cryptography parity when
  importable; canonical JSON; golden package fixture (header/merkle/signature bytes/hash);
  determinism across temp paths/mtimes; `.pkgignore`/dotfiles/symlinks/path-safety; streaming
  hashing matches one-shot on chunked fixtures; full tamper/error-name/exit-code matrix;
  signature-first verification order; key format/default/permission/leakage checks;
  dev-key/init compatibility; manifest validation/cloud-field preservation; store
  keygen/init/add/sign-catalog/verify/catalog-schema/signature/refuse-unverified,
  `generated_at` determinism, serve loopback HTTP round-trip, publish local/v2 rejection;
  CLI `--json` envelope and command-specific exit codes.
- **Cross-host determinism:** build the same fixture project twice in different directories
  with different mtimes and compare SHA-256; record environment/tool versions; verify the
  package built with the repo dev key against the bundled dev public key.
- **CI:** `sdk-verify` runs the unit tests (including package/store round-trip using temp
  keys/fixtures) and CLI smoke; no publishing to public stores; no exported SDK required;
  `tools/check-sdk-docs.sh` includes new required files/docs/tests and Python compile.
- **Device:** none for `.gpk` install in this sprint; no runtime behavior change. File-mode
  executable note recorded for the future installer.

---

## Risks

| Risk | Mitigation |
|---|---|
| Canonical JSON/Merkle/Merkle ordering subtly diverges from spec | Explicit canonicalization rules + golden fixture/vectors; verifier rejects each tamper case; spec clarification in same change |
| Ed25519 dependency/availability across hosts | Vendored stdlib RFC 8032 implementation + RFC vectors + optional cryptography parity; streaming functions; CI stdlib-only |
| Large packages blow memory or take too long | Streaming chunked SHA-256/Merkle + streaming Ed25519 signed-range hashing; no full-package load; document sample-size behavior |
| Key/default conflict leaks private key or breaks dev compat | Locked decision: hex seed 0600, raw pub, bundled dev pub default verify, `--key` overrides, temp test keys, no logs; compatibility test with repo dev key |
| Error names/exit codes diverge from S91/Part XII/store-tooling | Single error-name table + exit-code decision; update spec docs and S91 docs in S93-T4; tests assert exact codes/exit values |
| Catalog schema/catalog signing ambiguity | `catalog-v1.json` validation in tests; lock `min_api`, `store_id`, `generated_at` determinism, base64 signature over canonical JSON omitted signature; unsigned init marker |
| Store tooling accidentally becomes a publishing service | v1 local static store + loopback HTTP only; publish local dir only; explicit v2/token/URL errors; no git/network operations |
| Determinism broken by filesystem order/modes/timestamps | Explicit sort/stat normalization; temp-dir dual-build test; no timestamps/modes in header |
| Spec/plan drift (docs/skills/tests omit new surfaces) | Extend S90 checker tokens/required files and sdk-verify workflow; S93-T4 spec/status/Result updates in same change set |
| Scope creep into device installer | Acceptance criteria 5/6; S94 owns dev deploy; file-mode note documented; no runtime/init changes |

---

## Result

**Closed:** 2026-12-26 — deterministic `.gpk` packaging/signing/verification and static
store v1 tooling implemented in `playos-tools`; spec contracts clarified, dev-key pointer
added and pins/memory-map closed out. No device runtime/`playos-init` changes; on-device
`.gpk` install remains future work.

### Changes

- **`playos-tools` `f93721a`**
  - `sdk/py/playos_cli/ed25519.py` — stdlib-only RFC 8032 Ed25519 (pure Python, streaming
    `sign_stream`/`verify_stream`); tested against RFC 8032 §7.1 vectors and optional
    `cryptography` parity; dev key derivation matches bundled/embedded key.
  - `sdk/py/playos_cli/package.py` — canonical JSON; deterministic file collection
    (`*.gpk`/dotfile segments/`.pkgignore` via `fnmatchcase` with trailing-`/` subtree;
    symlink/non-regular/unsafe-path rejection; output-inside-project exclusion);
    streaming SHA-256/Merkle (`SHA256(path || 0x00 || blob)`, odd promotion); canonical
    header with `installed_manifest` and canonical `manifest.json` blob; GPK1 writer
    (atomic temp+replace, signed range streaming) and verifier (structure/bounds → header
    schema/sorted files → compatibility → signature → per-file size/SHA-256 → Merkle →
    manifest/executable/icon consistency) with the canonical error-name table and
    `inspect`; key loading (hex/raw secret, raw/hex/base64 public; default
    `~/.playos/dev-key.sec` created `0700`/`0600` with sibling `.pub`; bundled dev public
    key; `PLAYOS_DEV_KEY`/`--key` overrides; no secret logging).
  - `sdk/py/playos_cli/store.py` — catalog schema validation (`catalog-v1`), canonical
    catalog signing (base64 Ed25519 over canonical JSON with `signature` omitted),
    `keygen`/`init`/`add`/`sign-catalog`/`verify`/`serve` and `publish` v1 (local store
    dir only; `unsupported_store_url`/`publish_hosted_unsupported`); deterministic
    `--generated-at`/`SOURCE_DATE_EPOCH`; canonical `<app_id>-<version>.gpk` staging;
    item `min_api`, URL/base-URL inference, replace-by-app_id, sorted items; loopback
    testable HTTP serve with `--json` startup object.
  - `sdk/py/playos_cli/schemas/{gpk-header-v1,catalog-v1}.json` bundled with pinned
    SHA-256 (`692ff3fe…`, `27bc34fe…`) and sibling-equality tests.
  - `sdk/py/playos_cli/cli.py` — added `playos pkg package|verify|inspect`,
    `playos store keygen|init|add|sign-catalog|verify|serve`, `playos publish` with the
    existing JSON envelope; command-specific exit codes (pkg package 0/2/3/4, verify
    0/1/2, store 0/1/2, publish 0/1/2).
  - `sdk/tests/test_playos_pkg.py` — 24 new stdlib tests: RFC 8032 vectors + streaming +
    optional parity; golden package vector; determinism across paths/mtimes; manifest
    canonicalization; output exclusion; symlink/missing-executable/invalid-manifest/key
    exit codes; default dev-key creation/permissions/no-leak; repo dev-key compat;
    container/header/path/manifest/hash/size/Merkle/signature tamper matrix with exact
    error codes; schema pins/catalog validation; keygen/init/sign-catalog/verify/add/
    replace/refuse-unverified/tamper/publish errors; loopback `store serve` HTTP fetch.
  - `.gitignore` adds `*.gpk`, `store.key.sec`, `store.key.pub`; `docs/packaging.md` added;
    `README.md`/`AGENTS.md`/`.github/copilot-instructions.md`/`docs/sdk.md` updated
    (implemented S93 vs planned S92/(S94–S95)); `tools/check-sdk-docs.sh` extended (new
    required files, coverage tokens, `.gitignore`/workflow tokens; 265 local checks);
    `.github/workflows/sdk-verify.yml` adds a temp-key package/store round-trip smoke.
- **`playos-spec` (this change set)**
  - `package-format.md`: status v1 host-implemented; canonical JSON/manifest-blob/files/
    collection/hash rules; file-mode/executable note; tooling status; canonical error-name
    table + Part XII mapping. `store-tooling.md`: status, `store verify`, key formats/
    defaults, catalog rules (`min_api`/`store_id`/`generated_at`/base64 signature/canonical
    JSON), publish v1 local-only, acceptance status. `marketplace.md`: catalog canonical
    JSON/signature encoding + schema requirements. `store-client.md` §6: host error-name
    mapping. Roadmap Lane M S93/M4 done; sprint Result/status.
- **`playos-refdistro`**: `keys/dev/README.md` notes `.gpk` dev-key usage and separate
  store keys; `versions.lock` pins the spec commit.
- **`playos-memorymap`**: STATUS/MODULES SDK/pins/next-step updates.

### Verification

- `python3 -m unittest discover -s sdk/tests`: **61 tests OK** (37 S91 + 24 S93);
  repo-only CI-like copy: **61 tests OK (1 skipped: repo dev-key compat without sibling)**.
- Golden fixture vector: `files=4`, `header_len=1188`, `size=1735`,
  `merkle_root=d957e4fd75c88a194cc3fe7794c534c2ed351b552681f82d79e8c2ef16727695`,
  header SHA-256 `7b02237d7316a77e059a07e1df03b8d7aa80b0bc58c5f0fe57645c8ab72b2132`,
  package SHA-256 `4223df38da7b8b3ad101ce0d442d7afe3a7cc5576d4d3f91f9d2d1d9e9f38c7f`;
  identical across two directories/mtimes; manifest pretty vs compact identical.
- Tamper matrix verified with exact codes: `unsupported_format`, `invalid_structure`,
  `invalid_header`, `invalid_manifest`, `manifest_missing`, `manifest_mismatch`,
  `unsafe_path`, `duplicate_path`, `unsupported_type`, `api_too_new`, `arch_mismatch`,
  `invalid_signature`, `size_mismatch`, `hash_mismatch`, `bad_merkle`; signature-first
  ordering proven (blob tamper → `invalid_signature`; compat before signature).
- Store v1: keygen/init/sign-catalog deterministic bytes, catalog `catalog-v1` valid,
  signature verifies with store key; `store add` verifies/refuses tampered packages,
  stages `com.example.golden-1.2.0.gpk`, item `min_api=1`, replaces same app_id, `store
  verify` passes with 1 item checked (HTTP serve round-trip served catalog + package over
  loopback; publish local works; `--token`/URL rejected; missing local package skipped).
- Real CLI smoke on the exported SDK: `pkg package`/`verify` with the repo dev key
  (`signature OK (dev key)`, 7 files, musl? n/a) and `store init/add/verify`/`publish`
  rc 0; `playos --json` failure envelopes valid.
- `bash tools/check-sdk-docs.sh`: **265 checks, 0 failures** local; repo-only copy
  **235 checks, 0 failures**; workflow YAML parses; GitHub Actions `sdk-verify` run
  `52000486244` **success**
  (https://github.com/PlayOS-Foundation/playos-tools/actions/runs/52000486244).
- `playos-spec/tools/check-sprints.sh` (130 docs) and `mdbook build` pass at spec
  close-out; existing S91 tests, `validate-templates.sh`/`smoke.sh` behavior unchanged.

### Parked

- On-device `.gpk` install/update client, worker, shell store UI and device-side LAN
  install (S24+/P2); `store serve` is host dev-only (HTTP, no auth/TLS).
- Hosted store API (`publish --token`, v2) and automatic git commit/push (operator/CI
  clones a store checkout and publishes into it).
- File modes/executable bit are not stored in GPK1; the future installer must mark
  `manifest.executable` executable (documented in `package-format.md` §6).
- `type: "theme"` (reserved) is rejected by v1 tooling; delta downloads stay future.
- Full exported-SDK smoke/build matrix remains manual/self-hosted in CI; package/store
  smoke and unit tests run in the lightweight `sdk-verify` workflow.
