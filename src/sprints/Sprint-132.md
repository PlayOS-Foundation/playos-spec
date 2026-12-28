# Sprint 132 — Delta and Patch-Based App Updates

**Goal:** Add signed delta updates (`.gpd`) for PlayOS Store apps so an installed game can be
updated by downloading only the bytes that changed, while keeping full `.gpk` downloads as
the canonical install artifact and transparent fallback. Game code, manifests, the public
`libplayos` ABI and the Shell Store UX stay unchanged; publishers keep a one-command
`playos publish` workflow that automatically produces and uploads deltas when a previous
published version exists.

**Primary outcome:** Updating an installed app whose base version and package identity match
an available signed delta downloads a verified `.gpd` instead of the full `.gpk`, reconstructs
and verifies the target tree, and atomically swaps it in with saves/cache preserved; any
missing/mismatched base, tamper or apply failure transparently falls back to the full `.gpk`.
The existing `catalog.json` stays strictly `catalog-v1` (old clients unaffected); a new
signed `deltas.json` sibling advertises deltas to updated clients. Host tooling
(`playos pkg delta`, `playos pkg verify-delta`, `playos publish --delta-from`), hosted/static
marketplace support and the C99 worker update path are covered by host tests and Ally E2E
evidence.

**Status:** ✅ Done (2026-12-28) — host/Go/C tests and local Docker/Postgres E2E verified; VPS deploy and ROG Ally E2E parked.

**Sequencing:** After S93 (`.gpk` package format/tooling, done), S117/S118 (hosted
marketplace upload/storage/deploy, done), S24/S119/S121 (device worker, Store screens,
catalog icons, done), S129 (current SDK/template matrix, done). Independent of
S125/S124/S130/S131; parallel-safe with S126/S127 except shared `playos-marketplace` /
`playos-tools` files. Touches `playos-spec`, `playos-tools`, `playos-marketplace`
(service + C worker), `playos-runtime` (`libplayos-verify`), `playos-cloud` (Caddy route +
VPS docs/smoke), `playos-skills`, `playos-memorymap`, and `playos-refdistro` at close-out.
No `playos-platform-api` ABI or `playos-shell` UI changes are required.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-marketplace playos-runtime playos-cloud \
  playos-spec playos-skills playos-refdistro playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-spec/src/package-format.md` (§2–§7, §10),
`marketplace.md` (§7–§11), `store-client.md`, `store-tooling.md`,
`schemas/{gpk-header-v1,catalog-v1}.json`, this sprint, then:
`playos-tools/sdk/py/playos_cli/{package,store,cli,ed25519}.py` and
`playos-tools/sdk/py/playos_cli/schemas/`, `playos-marketplace/AGENTS.md`,
`playos-marketplace/internal/{catalog,gpk,market,httpapi,storage}/` and
`internal/market/migrations/`, `playos-marketplace/worker/src/{main,http}.c`,
`playos-runtime/include/playos-runtime/verify.h` + `src/verify.c`,
`playos-cloud/identity/proxy/Caddyfile`, `playos-marketplace/docs/{selfhost,vps-deploy}.md`,
`playos-tools/docs/packaging.md`.

### State of the world (condensed — still authoritative)

- `.gpk` (`gpk-1`) is implemented in `playos-tools` (S93) and the device worker (S24).
  Container = `GPK1` + `u32 header_len` + canonical JSON header + concatenated blobs in
  sorted `files` order + `u32 sig_len` (64) + Ed25519 signature. No compression, modes or
  timestamps are stored; deterministic builds. Merkle is **per-file only**: leaf =
  `SHA256(path_bytes || 0x00 || blob_bytes)`, parent = `SHA256(left || right)`, odd node
  promoted; root in header. `package-format.md` §4/§7 explicitly reserves Merkle hooks for
  future delta updates; `marketplace.md` §9 lists content delta downloads as out of scope.
- Current updates are **whole-package replacement**: `playos-store-worker` is a C99 CMake
  project (`playos-marketplace/worker`) invoked one request per process (`refresh-catalog`,
  `install <store> <app>`, `update <app>`, `uninstall <app>`; options `--data-dir`,
  `--allow-http`). `update` reads the entitlement record (`/data/entitlements/<app>.json`),
  fetches/verifies the signed catalog with `libplayos-verify` (`playos_verify_catalog`),
  selects the highest catalog version per app, downloads the full `.gpk` to
  `/data/downloads/<app>-<version>.gpk`, verifies/extracts with
  `playos_verify_gpk`/`playos_verify_gpk_extract`, atomically swaps
  `/data/games/<app>{,.new,.old}`, and writes the entitlement record with `info.sha256`
  (`playos_verify_entitlement_build`). `PLAYOS_STORE_FAULT_TEST=swap` is a test seam.
- **Catalog compatibility is strict:** Go `catalog.Verify`, Python `playos_cli.store`
  (`CATALOG_KEYS`/`ITEM_ALLOWED`) and C `playos_verify_catalog`
  (`catalog_allowed_key`/`catalog_item_key`) all reject unexpected keys; existing devices
  require `catalog_version == 1`. Do **not** add fields to `catalog.json`/`catalog-v1` —
  old clients would fail refresh with `invalid_catalog`. New delta metadata must live in a
  **separate signed `deltas.json`** sibling, fetched only by updated clients.
- Hosted API-first marketplace (`playos-marketplace`): Go 1.22 `marketplaced`, Postgres
  (`internal/market/migrations/0001_marketplace.sql` `packages` table), filesystem storage
  under `/srv/marketplace` with `packages/<app>/<version>/<app>-<version>.gpk` + `icon.png`,
  Keycloak publisher/admin auth, store-key-signed `catalog.json`; `playos publish --store
  https://... --token ...` uploads a full `.gpk` (`internal/httpapi/server.go` routes
  `/api/v1/marketplace/*`, `/packages/*`; Caddy proxies `/api/v1/marketplace/*`,
  `/packages/*`, `/healthz`). Store key `iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo=`.
  Static stores v1 (`playos store init/add/sign-catalog/verify/serve`, `playos publish
  --store <dir>`) store `catalog.json` + `<app>-<ver>.gpk` in a directory; `store add`
  keeps one item per `app_id` in the catalog.
- Package signing: `.gpk` is signed with the platform/dev key
  (`playos-refdistro/keys/dev/manifest-key.sec` in this alpha); marketplace verifies
  against allowed platform pubkeys (`PLAYOS_MARKETPLACE_ALLOWED_PUBKEYS`) and has only the
  **store key** for signing the catalog. It does not have the platform signing private key.
- `libplayos-verify` (`playos-runtime/src/verify.c`, internal header
  `include/playos-runtime/verify.h`) already exposes `playos_verify_gpk`,
  `playos_verify_gpk_extract`, `playos_verify_catalog`, `playos_verify_entitlement_*`,
  JSON DOM/canonical helpers and streaming primitives (`playos_vc_ed25519_stream`,
  SHA-256 ctx). `playos_verify_ed25519` in the public header is in-memory only.
- Package signing key resolution in `playos-tools`: `--key` > `PLAYOS_DEV_KEY` >
  `~/.playos/dev-key.sec` (`load_signing_key`); bundled schemas live in
  `sdk/py/playos_cli/schemas/` with pinned SHA-256 constants
  (`CATALOG_SCHEMA_SHA256`) and sibling-equality tests in `sdk/tests/test_playos_pkg.py`.
- Game manifests (`game-manifest-v1`), `playos_store.h`/`PLAYOS_API_VERSION 1` (minor 9,
  libplayos 0.9.0) and Shell Store code are unchanged by this sprint.

### Gotchas that will cost hours

- **Never touch `catalog.json`/`catalog-v1` for deltas.** Old Go/Python/C catalog
  verifiers reject unknown keys, and old devices require `catalog_version == 1`. Add a
  separate `deltas.json` (`deltas-v1`) signed with the same store key and a strict new
  schema/parser; old clients never fetch it. Keep `catalog-v1.json` and its bundled SHA pin
  unchanged; add compatibility tests proving old catalog parsers still accept the unchanged
  catalog and updated worker/tooling tolerate a missing `deltas.json` (404/missing = no
  deltas, full download).
- **Do not change `gpk-1`.** Existing package bytes, hashes, signatures, golden fixtures and
  Merkle construction are frozen. Deltas use a separate container (`GPD1` / `gpd-1`); GPK1
  verification and determinism tests must remain byte-identical. Update
  `package-format.md` §4/§7 wording (reserved hooks → implemented separate delta format) in
  the spec task, not `catalog-v1`.
- **Signature trust split:** the platform key signs `.gpd` on the publisher/CI side (same as
  `.gpk`); the marketplace verifies the delta signature against allowed platform pubkeys
  but must not require or receive the platform private key. The store key signs only
  `catalog.json`/`deltas.json`. Never log or commit keys/tokens.
- **Installed package identity and base verification:** the entitlement record already
  carries `package_sha256` (`playos_verify_entitlement_check(..., out_sha256, ...)`; the
  worker currently passes NULL — capture it). Match delta `base.package_sha256` against the
  entitlement record and installed `/data/games/<app>/manifest.json` version, then verify
  every base file used against the signed base file table (path/size/SHA-256). Any
  mismatch/extra/missing/modified base file → full-package fallback. On success write the
  entitlement record with the target full-package `sha256` (catalog `item.sha256` / delta
  `target.package_sha256`) and roll back the swap if entitlement write fails, same as the
  full path.
- **Installed tree modes/canonical manifest:** `.gpk` stores no modes; extraction writes
  `manifest.executable` `0755`, other files `0644`, directories `0755`. Delta apply must
  recreate that exact file set/mode rule and canonical `manifest.json` blob. The target
  `package_sha256` cannot be recomputed from a tree; verify catalog binding (catalog item
  `version`/`sha256` == delta target version/`package_sha256`), platform signature over
  delta, target file hashes, target Merkle root and canonical manifest. Base GPK sha is
  matched via entitlement + base file hashes.
- **Streaming and bounds:** large packages exist (Taisei ≥210 MB). Host CDC generation and
  C99 apply must stream/hash chunks with bounded memory, no whole-file buffering, no VLAs;
  reject oversized headers/op counts/copy lengths/insert sizes and paths with `..`, absolute
  paths, backslashes or control chars before writing. All target files are written only
  under `<app-id>.new/`. Header includes `target.payload_size` for pre-apply free-space
  checks.
- **Fallback is mandatory and atomic:** a delta failure (index fetch/parse/signature,
  download, signature, base mismatch, hash/Merkle mismatch, invalid op, insufficient space,
  apply failure) must leave the installed app untouched, delete delta/staging, and
  transparently download/apply the full `.gpk` as today (`update full` logged). Never
  partially install or delete `.old` before the new tree verifies. Add a
  `PLAYOS_STORE_FAULT_TEST=delta` seam (parallel to `swap`) to test delta failure + fallback;
  ensure full-path state is reset after delta failure (`.new` removed, temp delta removed,
  no stale entitlement changes).
- **Marketplace/Caddy/storage:** add `deltas/` directory under `/srv/marketplace` owned by
  `65532:65532`, a new Postgres migration for delta metadata, `/deltas/*` proxy route in
  `playos-cloud/identity/proxy/Caddyfile`, and smoke/config tests; migrations run
  automatically at startup. Do not assume arbitrary filesystem scanning is enough — deltas
  need base/target version/sha metadata and retention/prune on publish/unpublish.
- **Worker is C99 musl, one request per process:** keep `-Wall -Wextra` zero warnings, no
  C11 atomics/VLAs; reuse `libplayos-verify` streaming verifier/SHA-256/Ed25519 primitives;
  keep event protocol (`install_progress`, `complete`, `error`) unchanged so Shell Store
  needs no code; log `update delta ... from=...` vs `update full ...`; add worker tests and
  README updates.
- **Schema pinning/tooling:** any new bundled schema in `playos_cli/schemas/` needs a SHA
  pin constant and sibling-equality test against `playos-spec/schemas/`; update
  `tools/check-sdk-docs.sh`, `sdk/tests/test_playos_pkg.py`, `publish_hosted` fake-server
  tests and store-tooling docs. Keep `catalog-v1.json` unchanged.
- **Key/signing in `publish`:** `playos pkg package` signs with `--key`/`PLAYOS_DEV_KEY`/
  `~/.playos/dev-key.sec`; `publish` must use the same key resolution (`--key` > env >
  default) to sign deltas. If the key is unavailable or the public key is not allowed, do
  not fail full publication: report `delta_skipped` warning. Never upload a delta whose
  target `package_sha256` differs from the uploaded package/catalog item.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 132 — Delta and Patch-Based App Updates.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-132.md — the complete,
agent-ready spec. Also read package-format.md, marketplace.md, store-client.md,
store-tooling.md, schemas/, playos-tools/sdk/py/playos_cli/{package,store,cli}.py,
playos-marketplace/AGENTS.md + internal/{catalog,gpk,market,httpapi,storage}/ + worker,
playos-runtime/include/playos-runtime/verify.h + src/verify.c, and Caddyfile/vps docs.

WORK ISOLATED: implement in playos-tools, playos-marketplace (service + C worker),
playos-runtime (libplayos-verify only), playos-spec/playos-skills docs as listed,
playos-cloud (Caddy route/docs/smoke only), and playos-refdistro pins at close-out.
Do not change GPK1, catalog-v1, game manifests, PLAYOS_API_VERSION, playos_store.h or
playos-shell UI. The close-out task S132-T7 is coordinator-owned.

DELIVERABLE: signed .gpd delta format + separate store-key-signed deltas.json index, host
tooling (playos pkg delta/verify-delta + publish --delta-from/--no-delta), marketplace
upload/storage/retention/deltas.json/GET endpoints, libplayos-verify + C99 worker delta
apply with mandatory full .gpk fallback, deterministic/tamper/fallback tests, docs/checker/
CI, Docker/VPS smoke and Ally E2E evidence (delta update + forced full fallback).

FIRST ACTIONS: cd /home/nikmes/playos && check status/log for all touched repos, read the
contracts above, commit per task. Run Python SDK tests, Go tests, C worker/verify tests,
doc checker, check-sprints.sh and mdbook before finishing.
```

---

## Decisions locked

1. **Separate `.gpd` format (`GPD1`, `"format":"gpd-1"`), no GPK1/catalog-v1 changes.**
   GPK1 bytes, Merkle construction, verification error names and golden fixtures stay
   unchanged. Delta container mirrors GPK1: magic `"GPD1"` + `u32 header_len` + canonical
   JSON header + concatenated insert blobs in recipe order + `u32 sig_len` (64) + Ed25519
   signature over all bytes before the trailing `sig_len`. Delta signing uses the **platform
   package key**, verified against the same allowed public keys as `.gpk`; marketplace only
   verifies/serves deltas and never holds the platform private key. `catalog-v1.json` stays
   unchanged.
2. **Content-defined chunking (CDC) with copy/insert recipes.** Host tooling chunks target
   files and matches content-defined chunks against base files (fixed deterministic
   parameters: min 16 KiB, average 64 KiB, max 256 KiB, documented algorithm in
   `package-format.md`/`gpd-header-v1`); unchanged files use one copy op; changed files mix
   base byte-range copies and inserted byte blobs. No compression in v1. Device apply only
   interprets copy/insert operations (no CDC or bsdiff/xdelta dependency in C99).
   `playos pkg delta` always builds the requested delta and reports size/savings; automatic
   publish skips deltas when `delta.size > 90%` of target `.gpk` size; worker prefers a
   listed delta only when `delta.size < item.size`.
3. **Delta header binds base and target identities.** Header carries `format`, `sig_alg`,
   `app_id`, `api_version`, `architecture`,
   `base {version, package_sha256, merkle_root, files[{path,size,sha256}]}` and
   `target {version, package_sha256, payload_size, merkle_root, installed_manifest,
   graphics, files[{path,size,sha256,recipe[]}]}`, `chunking` metadata. Target
   `package_sha256`/`version` must match the signed catalog item (`sha256`, `version`);
   target file hashes/Merkle root and canonical manifest are checked after reconstruction.
   Copy ops reference `source` relative base path + `offset`/`length` (+ optional source
   chunk hash); insert ops reference ordered blob bytes and carry size/sha256. Recipes must
   cover exactly the target file size; paths/ops are bounded (header ≤16 MiB, ≤4096 files,
   ≤1,000,000 ops total, copy/insert ranges within limits, no unsafe paths) and validated
   before writing. `base.package_sha256` must match the installed entitlement package sha;
   `base.files[]` validates the installed tree before copies.
4. **Device update is delta-first with mandatory full fallback.** For an `update` request,
   the worker reads the installed version and package sha from the entitlement record and
   `/data/games/<app-id>/manifest.json`, fetches the signed `deltas.json` index, selects an
   entry matching `app_id`, installed `from_version`/`from_sha256`, and catalog target
   `version`/`sha256`. It checks free space (delta + `target.payload_size` + margin),
   downloads the `.gpd` to `/data/downloads/`, verifies delta header/signature/catalog
   bindings and base files, applies into `/data/games/<app-id>.new/`, verifies target
   file/Merkle/manifest, then performs the existing atomic swap and entitlement write with
   target package sha (rollback retained). On any error/mismatch/tamper/space issue it
   deletes delta + `.new`, logs/emit appropriate detail, and downloads the full `.gpk` via
   the existing path. Shell UI, event names (`install_progress`/`complete`/`error`), saves
   and cache are unchanged; worker logs `update delta ...` vs `update full ...`.
5. **Separate signed `deltas.json` (`store-deltas-v1`) index, sibling to `catalog.json`.**
   Old clients never request it; old catalog parsing/signing remains byte-compatible.
   Format:
   ```json
   {
     "deltas_version": 1,
     "store_id": "official",
     "generated_at": "2026-12-28T00:00:00Z",
     "items": [{
       "app_id": "...",
       "from_version": "1.0.0", "from_sha256": "…64hex…",
       "to_version": "1.0.1", "to_sha256": "…64hex…",
       "format": "gpd-1", "size": 1234, "sha256": "…64hex…",
       "url": "https://store.playos.dev/deltas/..."
     }],
     "signature": "base64 Ed25519 over canonical JSON without signature"
   }
   ```
   Signed with the store key; strict schema/parser (unknown keys rejected); old catalog
   `catalog-v1` and its bundled SHA pin stay untouched. Hosted endpoint
   `GET /api/v1/marketplace/deltas.json`; static store file `<store>/deltas.json`; new worker
   derives sibling URL by replacing trailing `/catalog.json` with `/deltas.json`; missing/
   404/invalid index is non-fatal (full update). Marketplace delta upload:
   `POST /api/v1/marketplace/packages/<app_id>/<version>/deltas` (multipart `file`, bearer
   publisher/admin token, same ownership rules as package publish), validates `.gpd`
   signature/schema/target match against stored package and base package existence,
   stores under `deltas/<app_id>/<from_version>/<to_version>/<app_id>-<from>-to-<to>.gpd`,
   serves at `/deltas/<app_id>/<from>/<to>/<filename>` with Range/ETag, and rebuilds the
   signed `deltas.json` index. Keep at most
   `PLAYOS_MARKETPLACE_DELTA_MAX_BASES` (default 3) base versions per target (prune oldest
   on upload/unpublish; remove index entries when target is unpublished or base package is
   removed). Static stores support deltas via `store add`/`publish` (`deltas.json` + `.gpd`
   files copied; `store verify` validates index signature/schema/local hashes when present;
   `store serve` serves them with existing static handler). Caddy adds `/deltas/*` proxy.
6. **Publishing stays one command and transparent.** `playos pkg package` is unchanged; add
   `playos pkg delta --from old.gpk --to new.gpk -o app-<from>-to-<to>.gpd [--key KEY]` and
   `playos pkg verify-delta <file.gpd> [--key PUB] [--base-dir DIR]` (deterministic,
   streaming, signed with `--key` > `PLAYOS_DEV_KEY` > `~/.playos/dev-key.sec`).
   `playos publish --store <url|dir> new.gpk` auto-selects previous version(s) (hosted:
   fetch previous published `.gpk` from catalog; static: local prior `.gpk` files), generates
   deltas when the signing key is available, uploads the full package first, then uploads
   deltas; `--delta-from <old.gpk>` (repeatable) supports offline/CI bases; `--no-delta`
   disables deltas; `--no-publish` hosted drafts skip delta upload (`delta_skipped`).
   Delta generation/upload failure never blocks full-package publishing: report
   `delta_skipped`/warnings and keep full publish `ok: true`. Local static `publish`/`store
   add` accept the same delta flags; local store keeps `.gpd` files and signed `deltas.json`.
7. **No public ABI/API or UI change.** `PLAYOS_API_VERSION`, `playos_store.h`, game manifest
   schema, Shell Store screens/actions/status labels and existing catalog/cache paths stay
   unchanged. `catalog.json` stays `catalog-v1` with identical schema/signature. Worker logs
   distinguish delta/full; optional delta metadata in worker events is additive. No
   `playos-platform-api` or `playos-shell` code change is required; compatibility tests
   cover existing callers/old catalog parsers.
8. **Economics/limits/errors:** `playos pkg delta` writes requested deltas; auto-publish
   uploads only when `delta.size <= 90%` of target `.gpk` size (explicit `--delta-from` also
   obeys the skip unless `--force-delta`? no: explicit `--delta-from` uploads requested
   deltas if valid; auto mode applies 90% threshold). Bound `.gpd` header 16 MiB / 4096 files
   / 1,000,000 ops; max delta upload uses marketplace upload limit; server validates target
   `to_sha256` matches stored package, base `from_sha256` exists in stored packages, format
   `gpd-1`, strict schema; duplicate same triple+sha is idempotent, different sha returns
   `delta_conflict`; error codes include existing `invalid_signature`/`unsafe_path`/
   `invalid_header`/`hash_mismatch`/`bad_merkle` plus `delta_target_mismatch`,
   `delta_base_missing`, `delta_conflict`, `delta_too_large`. Worker treats all delta
   errors as fallback triggers; public `playos pkg verify-delta` reports canonical
   `.gpd` error names.

---

## Design

### `.gpd` container and header (`gpd-1`)

```text
[ 4B magic "GPD1" ]
[ 4B header_len u32 LE ]
[ canonical JSON header ]
[ concatenated insert blobs in recipe order ]
[ 4B sig_len u32 LE = 64 ]
[ 64B Ed25519 signature over bytes 0 .. start of sig_len ]
```

Illustrative header:

```json
{
  "format": "gpd-1",
  "sig_alg": "ed25519",
  "app_id": "com.playos.sdk-reference",
  "api_version": 1,
  "architecture": "x86_64",
  "base": {
    "version": "1.0.1",
    "package_sha256": "…full-gpk-sha256…",
    "merkle_root": "…",
    "files": [{"path": "bin/game", "size": 26032, "sha256": "…"}]
  },
  "target": {
    "version": "1.0.2",
    "package_sha256": "…full-gpk-sha256…",
    "payload_size": 30000,
    "merkle_root": "…",
    "installed_manifest": {"id": "com.playos.sdk-reference", "version": "1.0.2", "…": "…"},
    "graphics": "gles3",
    "files": [
      {
        "path": "bin/game",
        "size": 26100,
        "sha256": "…",
        "recipe": [
          {"op": "copy", "source": "bin/game", "offset": 0, "length": 24576},
          {"op": "insert", "size": 1524, "sha256": "…"}
        ]
      },
      {
        "path": "assets/icon.png",
        "size": 697,
        "sha256": "…",
        "recipe": [{"op": "copy", "source": "assets/icon.png", "offset": 0, "length": 697}]
      }
    ]
  },
  "chunking": {"algorithm": "cdc-gear64", "min": 16384, "avg": 65536, "max": 262144}
}
```

Rules:

- `files` in `base`/`target` are sorted byte-wise; paths use `/`, no `..`, absolute/backslash/
  control characters; target files cover the exact tree; recipes concatenate to exact
  `target.files[].size`; insert blobs are consumed in recipe order and totals match header
  `files[].sha256`/`size`; copy sources must exist in `base.files` and ranges fit; target
  Merkle uses existing per-file leaf construction. `target.installed_manifest` equals
  canonical `manifest.json` blob; target payload total matches `target.payload_size`.
- Verification order: structure/bounds → header parse/schema → compatibility
  (`app_id/api/arch` match running/image and expected catalog/item) → delta signature →
  catalog/entitlement bindings (`version`, `package_sha256`, base identity) → base files
  vs installed tree → apply to staging → target file size/SHA-256 + Merkle root + canonical
  manifest → atomic swap. On any failure before swap, delete staging/delta and fall back to
  full `.gpk`. Canonical delta error names (in `package-format.md` §10 extension):
  `unsupported_format`, `invalid_structure`, `invalid_header`, `invalid_manifest`,
  `manifest_mismatch`, `unsafe_path`, `api_too_new`, `arch_mismatch`, `invalid_signature`,
  `size_mismatch`, `hash_mismatch`, `bad_merkle`, `base_mismatch`, `catalog_mismatch`.
- C API in `libplayos-verify` (concrete target):
  - `struct playos_verify_delta` with app/version/base+target sha256/payload counts/
    merkle/api/arch fields; `playos_verify_delta_free`.
  - `int playos_verify_delta(const char *delta_path, const unsigned char platform_key[32],
    int max_api_version, const char *expected_arch, struct playos_verify_delta *info,
    char *error, size_t error_size, char *detail, size_t detail_size);`
  - `int playos_verify_delta_apply(const char *delta_path, const char *base_dir,
    const char *dest_dir, const unsigned char platform_key[32], int max_api_version,
    const char *expected_arch, const char *expect_app_id, const char *expect_from_version,
    const char *expect_to_version, const char *expect_target_pkg_sha256,
    const char *expect_base_pkg_sha256, struct playos_verify_delta *info,
    char *error, size_t error_size, char *detail, size_t detail_size);`
  Verify/apply streams signature and hashes; apply writes manifest executable 0755, other
  files 0644, dirs 0755 and cleans `dest_dir` on failure.

### CDC generator/apply

- Host generator (`playos-tools` stdlib Python, streaming) computes CDC chunks over each
  base file and target file, builds a hash index of base chunks/ranges, and emits copy/insert
  recipes; unchanged files emit a single copy; deterministic ordering/bytes for identical
  inputs (golden fixtures). It verifies both input `.gpk` packs and checks base/target
  app_id/graphics/arch compatibility and target/base package SHA-256/merkle/files match the
  input packages.
- Device applier (`playos-marketplace/worker` + `playos-runtime` verifier helpers) streams
  copy ops from installed base files and insert blobs from the delta into target files,
  hashes while writing, then verifies all target files/Merkle/manifest; no CDC/bsdiff in C.
- `playos publish` auto mode skips deltas >90% of full package; server/CLI report delta size
  and savings; worker prefers listed deltas only when `delta.size < item.size`.

### Marketplace/deltas index and publisher flow

- Hosted backend:
  - migration `0002_package_deltas.sql`: `package_deltas` table
    (`app_id`, `from_version`, `from_sha256`, `to_version`, `to_sha256`, `format`,
    `size_bytes`, `sha256`, `storage_path`, `created_at`, unique
    `(app_id, from_version, to_version)`), indexes; repository methods
    `InsertDelta/ListPublishedDeltas/DeleteDelta/PruneDeltas` (or equivalent) and tests.
  - upload handler validates multipart `file`, max upload, `.gpd` header/signature using a
    new Go `internal/delta` verifier mirroring `gpd-1`; requires stored target package with
    matching version/sha256 and stored base package (any retained status) with matching
    `from_sha256`; stores blob under `deltas/<app>/<from>/<to>/<app>-<from>-to-<to>.gpd`;
    returns JSON `app_id/from_version/to_version/sha256/size/download_url`; conflict/idempotent
    rules as Decision 8; ownership/auth same as package publish.
  - `GET /api/v1/marketplace/deltas.json` returns cached store-key-signed `deltas-v1`
    document rebuilt on delta upload/prune/publish/unpublish; `GET /deltas/...` serves
    published target deltas only with Range/ETag; unpublish removes target deltas from index
    (blob may stay until prune). `handleStore` may include `deltas_url` only if additive/
    tested (old clients ignore extra JSON fields on `/store`; verify tests); worker derives
    sibling URL regardless.
- Static store: `store init` creates empty `deltas.json` (signed when store key exists) or
  lazily on first delta; `store add/publish --delta-from` copies `.gpd` under
  `deltas/<app_id>/<from>-to-<to>.gpd` (or canonical flat filename) and updates/signs
  `deltas.json`; `store verify` checks optional `deltas.json` schema/signature + local
  `.gpd` size/sha; `store serve` static handler serves both; no change to catalog items.
- `playos publish`:
  1. upload/publish full `.gpk` as today;
  2. determine bases: `--delta-from` files, or hosted catalog previous versions (same
     `app_id`, version < target, fetch `.gpk` URL into temp; cap to 3 most recent bases),
     or local prior `.gpk` files for static stores;
  3. generate signed `.gpd` with key resolution `--key` > `PLAYOS_DEV_KEY` >
     `~/.playos/dev-key.sec`; verify target package signature/key compatibility; skip if
     `delta.size > 90%` of target in auto mode;
  4. upload delta via hosted endpoint or write local store delta; `--no-delta` skips all;
     missing previous version/key/unavailable delta failure emits `delta_skipped` warning
     but keeps full publish success. JSON response adds `deltas` list (`from_version`,
     `to_version`, `sha256`, `size`, `status`/`url`) and optional `delta_skipped` reason.
- VPS (`playos-cloud`): Caddy `/deltas/*` route; `vps-deploy.md` creates
  `/srv/marketplace/{packages,deltas,tmp,backups}` 65532 ownership, documents migration/
  retention/cleanup/backup/restore; `marketplace-smoke.sh`/`security-audit.sh` add signed
  `deltas.json` and (if present) delta download checks; `.env.example` adds
  `PLAYOS_MARKETPLACE_DELTA_MAX_BASES=3`; local Docker/Postgres compose smoke covers
  upload → publish → deltas index → download → worker apply.

### Developer/player transparency

Game source/build/manifest flow does not change. The developer bumps `manifest.json`
version, builds/packages, and runs `playos publish`; delta creation is automatic when a
previous version exists and the signing key is available. Existing Store Update UX/events
are unchanged; players see lower downloads; fallback keeps every update working.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | Add `.gpd`/`gpd-1` container/header/CDC/verification and update flow to `package-format.md` (§4/§7/§10); add `deltas-v1` index + delta upload/storage/GET/retention/validation to `marketplace.md`; worker delta-first/fallback/entitlement/catalog-bindings to `store-client.md`; `pkg delta`/`verify-delta`/publish flags/store delta flow to `store-tooling.md`; add `schemas/{gpd-header-v1,store-deltas-v1}.json` and **leave `catalog-v1.json`/`gpk-header-v1.json` unchanged**; update `SUMMARY.md`/roadmap/close-out Result. |
| `playos-tools` | New `playos_cli/delta.py` streaming deterministic CDC generator/verifier + `.gpd` parser/signer; CLI `pkg delta`, `pkg verify-delta`; `store add`/`publish` `--delta-from`/`--no-delta`/`--key` and local `deltas.json`; `publish_hosted` auto previous-version download, delta upload, `deltas`/`delta_skipped` JSON; bundled schemas + SHA pins + sibling-equality tests; tests (golden, determinism, chunk reuse, thresholds, tamper matrix, local store/fake server); docs `packaging.md`/`sdk.md`/`quickstart.md`; checker/CI tokens. |
| `playos-marketplace` | Go service: `0002_package_deltas.sql` migration + repo methods; `internal/delta` `.gpd`/`deltas.json` verifier + builder; `POST .../packages/<app>/<ver>/deltas` upload (auth/ownership/validation/idempotence/conflict/limits), storage `/srv/marketplace/deltas/...`, `GET /api/v1/marketplace/deltas.json`, `GET /deltas/...` Range/ETag/ETag/unpublish/prune; API OpenAPI/selfhost/vps docs; Go tests + compose smoke; C99 worker: `deltas.json` fetch/verify/matching, installed version/entitlement sha, delta apply via `libplayos-verify`, target verification/swap/entitlement write, `update delta`/`update full` logging, fallback + `PLAYOS_STORE_FAULT_TEST=delta`, tests/README. |
| `playos-runtime` | Extend `libplayos-verify` with streaming `.gpd` verification + `playos_verify_delta_apply` (new `struct playos_verify_delta`/error names, base file validation, buffered target writes/modes, cleanup) and `deltas-v1` parsing helper for worker; host CTest for valid/tampered/bounds/legacy-catalog compatibility; no public `libplayos` ABI change. |
| `playos-cloud` | Add `/deltas/*` to `identity/proxy/Caddyfile` (and LAN file if marketplace route exists), update `vps-deploy.md`/`selfhost` docs for `/srv/marketplace/deltas` ownership/backup/retention/migration, `.env.example` `PLAYOS_MARKETPLACE_DELTA_MAX_BASES`, `marketplace-smoke.sh`/`security-audit.sh` optional deltas-index/download checks; no new container. |
| `playos-skills` | Update `references/marketplace.md`/`build-release.md`/`sdk.md` for `playos pkg delta`/`verify-delta`, `publish --delta-from/--no-delta`, `deltas.json`, delta retention/fallback behavior. |
| `playos-refdistro` | Close-out pins for tools/runtime/marketplace/spec/skills as consumed; rebuild dev image carrying updated worker/verify lib for Ally E2E; no rootfs platform API change. |
| `playos-memorymap` | Close-out `STATUS.md`/`MODULES` pins, parked checks, SDK/Store notes; add gotcha if a new trap is discovered. |
| `playos-platform-api` / `playos-shell` | No changes expected; compatibility tests assert `catalog-v1` parsing unchanged and `playos_store.h`/Store UI unchanged. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S132-T1 | Spec `.gpd`/`gpd-1` container/header/CDC/verification, separate signed `deltas.json` (`store-deltas-v1`) + endpoints/storage/retention, worker delta-first/entitlement/fallback, store-tooling commands/flags and error names; add `schemas/{gpd-header-v1,store-deltas-v1}.json`; keep `catalog-v1` unchanged; update docs/SUMMARY/roadmap | `playos-spec` | done |
| S132-T2 | Implement `playos_cli/delta.py` streaming deterministic CDC `.gpd` generator/verifier/signer, `playos pkg delta`, `playos pkg verify-delta`; golden/determinism/chunk-reuse/threshold/tamper tests; keep GPK1 golden bytes unchanged; bundled schemas + SHA pins | `playos-tools` | done |
| S132-T3 | Implement marketplace Go delta support: `0002` migration/repo, `internal/delta` parser/builder, upload/verify/storage, `GET deltas.json` + `/deltas/...`, retention/prune/unpublish cleanup, API/OpenAPI/docs/tests + local compose smoke (old catalog parser compatibility tests) | `playos-marketplace` | done |
| S132-T4 | Extend `libplayos-verify` (`playos_verify_delta`/`playos_verify_delta_apply`, `deltas-v1` parser) and C99 worker delta selection/apply/catalog+entitlement bindings/atomic swap/fallback + `PLAYOS_STORE_FAULT_TEST=delta`; C tests/tamper/fallback/worker README | `playos-runtime`, `playos-marketplace` | done |
| S132-T5 | Implement hosted/static `playos publish` auto/`--delta-from`/`--no-delta`/`--key` flow, previous-version fetch, delta upload/`deltas.json`, `delta_skipped` warnings, fake-server/local-store tests; update docs/quickstart/packaging/checker/CI and `playos-skills` | `playos-tools`, `playos-skills` | done |
| S132-T6 | Local Docker/Postgres marketplace + real worker E2E: publish real base→target delta, verify signed `deltas.json`, worker `update delta`, force base mismatch full fallback, logs/downloads cleanup; VPS deploy + Ally image E2E documented/parked | `playos-marketplace`, `playos-cloud`, `playos-refdistro` | parked (local Docker E2E done; VPS deploy and Ally image update pending) |
| S132-T7 | Close-out: Result with command/test/hash/local Docker evidence, pins, roadmap/STATUS/MODULES updates, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `package-format.md`/`marketplace.md`/`store-client.md`/`store-tooling.md` specify the
   `.gpd`/`gpd-1` container/recipes/verification, separate signed `deltas.json`
   (`store-deltas-v1`) with upload/GET/storage/retention/fallback, and publisher commands/
   flags; `schemas/{gpd-header-v1,store-deltas-v1}.json` validate; `catalog-v1.json` and
   `gpk-header-v1.json` remain unchanged; `tools/check-sprints.sh` and `mdbook build` pass.
2. `playos pkg delta --from old.gpk --to new.gpk -o x.gpd` produces byte-identical output for
   identical inputs, reuses unchanged files/chunks (smaller delta for test/asset-heavy
   fixtures), and `playos pkg verify-delta` rejects tampered header/signature/blobs/ops/
   paths/base/target hashes/Merkle with documented canonical error names; existing GPK1
   package/verify tests and golden hashes are unchanged.
3. Marketplace accepts/uploads/verifies/stores `.gpd` only when target package matches
   stored version/sha and base package exists/retained; serves `/deltas/...` with
   Range/ETag and a signed `/api/v1/marketplace/deltas.json`; old catalog parsers still
   accept unchanged `catalog.json`; missing/404/invalid `deltas.json` is non-fatal; retention
   (default 3 bases), prune and unpublish cleanup are tested; static store `verify`/`serve`
   and `store add/publish --delta-from` support deltas.
4. On a device worker `update` with matching installed version + entitlement package sha +
   base files, the worker downloads the delta (not the full package), verifies signature/
   catalog+entitlement bindings/base files, reconstructs into `.new`, verifies target
   hashes/Merkle/manifest, atomically swaps and writes target entitlement; saves/cache stay
   intact; `update delta` is logged; Shell UI/events unchanged. Missing/modified base,
   bad signature, tampered blob, invalid op, insufficient space, `PLAYOS_STORE_FAULT_TEST=
   delta` or apply failure leaves the installed app untouched and transparently completes
   via full `.gpk` with `update full` logged.
5. `playos publish --store <https-url> --token … new.gpk` with a previous published version
   (or `--delta-from old.gpk`) uploads the full package and automatically generates/signs/
   uploads delta(s), reports `deltas`; `--no-delta`/`--no-publish` skip deltas; missing
   previous version/key/smaller-than-90%/delta failure still publishes full with
   `delta_skipped` warning; local static `publish`/`store add` works equivalently.
6. Local Docker/Postgres marketplace smoke and VPS docs/config cover `/srv/marketplace/
   deltas` (ownership/migration/retention/cleanup/backup/restore) and Caddy `/deltas/*`;
   deploy/operator steps are recorded or explicitly parked.
7. Ally E2E evidence: update a real published app from base version to target using its
   delta with observed lower downloaded bytes than the full `.gpk`, verified version/manifest
   in `/data/games/<id>`, save-data preservation (or documented fixture), healthy
   `.old`/rollback slot, and worker log line; force base modification/delta tamper and prove
   automatic full-package fallback succeeds; QEMU/production checks parked honestly if not
   run.
8. No changes to `PLAYOS_API_VERSION`, game manifest schema, `catalog-v1`/GPK1 schemas,
   `playos_store.h` signatures or Shell Store UX; SDK/Go/C tests, doc checker,
   `check-sprints.sh`, mdbook, pins and `STATUS.md`/`MODULES` updates recorded in Sprint
   Result.

---

## Test Strategy

- **Host (`ctest` / unittest / go test):** Python tests for CDC determinism, golden `.gpd`
  bytes, chunk reuse, size-skip threshold, header/op/path bounds, signature/hash/Merkle
  tamper matrix, `deltas.json` schema/signature, static-store `add/verify/serve`, fake
  hosted-server publish flow with/without deltas/`delta_skipped` and previous-version fetch;
  Go tests for delta verification/upload validation, `deltas.json` schema/signature/old
  catalog compatibility, retention/prune/GET range/ETag, migration/repo/Postgres compose
  smoke; `libplayos-verify` CTest plus worker tests for `deltas.json` fetch/parse, base/
  entitlement validation, streaming apply, target verification, atomic swap, fault seam and
  full fallback; old GPK1/GPK golden tests unchanged.
- **Local Docker/Postgres:** marketplace + test auth fixture or Keycloak; publish
  full+delta, fetch `catalog.json`/`deltas.json`, download delta Range/HEAD, prune/unpublish,
  restart persistence; rebuild and serve static store variant.
- **VPS (if authorized):** deploy migration/updated `marketplaced`/Caddy/storage `deltas`
  dir, publish a real delta, verify signed `deltas.json` + `/deltas/...` + cleanup/backup
  docs; otherwise park with exact operator steps.
- **QEMU:** optional worker delta update smoke in emulator image; park if no emulator image
  is built.
- **On device (ROG Ally):** required for acceptance criteria 4/7 — install/publish a real
  base/target pair, verify delta download bytes/logs and preserved saves/rollback; force base
  modification or tampered delta to prove full fallback; record exact image/commit, hashes
  and log lines. Performance/size measurements for a sample and an asset-heavy app (e.g.
  Taisei) recorded; hardware checks unavailable without the Ally stay parked.

---

## Risks

| Risk | Mitigation |
|---|---|
| New catalog field breaks old clients/verifiers | Keep `catalog-v1.json`/`catalog.json` unchanged; put deltas in separate store-signed `deltas.json`; tests with old Go/Python/C catalog parsers; old clients never fetch it. |
| Base installed tree modified/tampered or different files | Match installed entitlement `package_sha256` + manifest version, validate base files against signed base file table; any mismatch deletes staging/delta and falls back to full `.gpk`; saves/cache untouched. |
| Large packages (Taisei) blow memory/CPU or update timeout | Streaming CDC/verify/apply with chunk bounds, no whole-file buffering, bounded op counts, payload/free-space checks and fallback; skip auto deltas when not smaller (>=90%). |
| Delta signing/trust confusion | Platform key signs `.gpd`; marketplace verifies against allowed pubkeys only; store key signs `catalog.json`/`deltas.json` only; never expose platform private key on server; tests for wrong key/bad signature/old catalog compatibility. |
| Partial/inconsistent install or broken rollback/entitlement | Keep existing `.new`/`.old` atomic swap and fault-test seams; verify all target files/Merkle before swap; write entitlement with target package sha and roll back on failure; fallback full on any delta failure. |
| Storage/retention growth in marketplace | Cap retained base deltas (default 3), prune on upload/unpublish, bounded delta size, `/srv/marketplace/deltas` docs + cleanup/backup/restore; smoke checks. |
| Tooling/service complexity leaks into game developers | Keep `pkg package`/manifest/game code unchanged; `publish` auto-generates delta with `--no-delta` opt-out and full fallback; docs/checker updated. |
| Duplicate/ambiguous delta metadata or malformed ops | Strict schemas/parsers with bounded limits, exact file size/hash coverage, canonical JSON, negative fixtures; reject unknown keys/formats/oversized headers/ops before writes; canonical error codes. |

---

## Result

**Closed:** 2026-12-28 on `playos-tools` `23468e0`, `playos-runtime` `53fc9e1`,
`playos-marketplace` `dff3d52`, `playos-cloud` `22a84ee`, `playos-skills` `abe9d4b`
(spec close-out commit and refdistro pins in the close-out commits).

**Implemented**

- **Spec/schemas:** `package-format.md` §7.1/§10 (`gpd-1` container, CDC copy/insert
  recipes, limits, verification/error names, update/fallback flow), `marketplace.md`
  §7.2 (separate store-signed `deltas.json`, upload/GET/storage/retention, Caddy/VPS
  notes), `store-client.md`, `store-tooling.md`; new schemas `schemas/gpd-header-v1.json`
  and `schemas/store-deltas-v1.json`; `catalog-v1`/`gpk-1` unchanged.
- **playos-tools:** `sdk/py/playos_cli/delta.py` streaming deterministic CDC generator and
  `.gpd` verify/apply plus `deltas-v1` index sign/verify; `playos pkg delta` /
  `verify-delta`; `playos publish` automatic/`--delta-from`/`--no-delta`/`--delta-key`
  hosted+static flow; `store add/verify` delta support; bundled schemas/SHA pins; docs/
  checker/CI tests (`test_playos_s132.py`).
- **playos-runtime:** streaming `playos_verify_delta` / `playos_verify_delta_apply`
  (base tree validation, copy/insert apply, target hashes/Merkle/manifest, modes/cleanup)
  and `playos_verify_deltas_index` with host tests/fixtures.
- **playos-marketplace:** Go `internal/delta` verifier/index builder; migration
  `0002_package_deltas.sql` + `package_deltas` repository methods; delta upload/verify/
  storage/catalog index/retention/unpublish pruning; `GET /api/v1/marketplace/deltas.json`
  and `/deltas/...` Range/ETag; OpenAPI/selfhost/vps docs; C99 worker `deltas.json`
  fetch/match, entitlement package-sha binding, delta apply, atomic swap/entitlement,
  `update delta`/`update full` logging, transparent fallback and `PLAYOS_STORE_FAULT_TEST=
  delta`; delta fixtures/host tests.
- **playos-cloud/playos-skills:** Caddy `/deltas/*` proxy route, `.env.example`
  `PLAYOS_MARKETPLACE_DELTA_MAX_BASES=3`; skill references updated for delta publishing,
  `deltas.json`, and worker fallback.

**Evidence**

- `python3 -m unittest discover -s sdk/tests` → **145/145 OK** (new `test_playos_s132.py`
  + updated publish/store/schema tests).
- `go test ./...` in `playos-marketplace` → all packages **ok** (new `internal/delta` and
  `internal/httpapi` delta tests).
- `ctest --test-dir build` in `playos-runtime` → **7/7 pass** (delta verify/apply/base
  mismatch/tamper/index tests in `test_verify`); worker `ctest` → **1/1 pass** (delta
  update, base mismatch fallback, forced `PLAYOS_STORE_FAULT_TEST=delta` fallback, existing
  update/rollback/uninstall tests).
- Local Docker/Postgres real E2E (`playos-mkt-s132` compose on `127.0.0.1:18080`, then
  torn down): built `marketplaced`, published `com.playos.s24-delta` 1.0.0, installed via
  real worker, published 1.1.0 with `--delta-from`/`--delta-key` (auto delta upload, size
  2396 vs 201298 B package), verified signed `deltas.json`, updated via worker log
  `update delta app=com.playos.s24-delta store=official from=1.0.0 version=1.1.0`,
  verified manifest 1.1.0; modified base `bin/game` and proved `delta skip ... reason=
  apply_failed (base_mismatch)` + `update full ... version=1.1.0`; downloads cleaned.
- `tools/check-sdk-docs.sh` → **527 checks, 0 failures**; `check-sprints.sh` → **146
  documents, 0 failures/0 warnings**; `mdbook build` pass; `playos-skills` check **0
  failures**; `playos-cloud` `test-public-config.sh` **OK**.

**Parked checks**

- **VPS deployment:** updated `marketplaced` (migration 0002 + delta endpoints) and
  `/srv/marketplace/deltas` + Caddy `/deltas/*` are documented/configured in-repo but were
  not deployed to `2.31.11.15`; operator deploy/refresh remains pending (local Docker/
  Postgres E2E covered the service behavior). Live store catalog/deltas unchanged.
- **ROG Ally E2E:** the Ally runs dev `0.3.54`, whose image contains the pre-S132 worker;
  on-device delta update/fallback and save/rollback checks require a new dev image build/
  install (or worker hot-swap). Host worker CTest and local Docker E2E cover the behavior;
  QEMU/emulator delta runs were not performed.
- No new release/dev image build or `versions.lock` image pin bump beyond the component
  pins in the close-out commit; no operator secrets or bundle keys were committed.
