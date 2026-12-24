# Sprint 93 — Deterministic `.gpk` Packaging, Signing and Store Tooling

**Goal:** Implement the `.gpk` package format and static-store host tooling from
`package-format.md` / `store-tooling.md`: deterministic package build from an SDK project,
signature verification, inspection, and a static store init/add/sign/publish flow usable by
developers, CI and agents without a device.

**Primary outcome:** `playos pkg package|verify|inspect` and `playos store
keygen|init|add|sign-catalog|serve` plus `playos publish` work per spec; two identical
inputs produce byte-identical `.gpk`; invalid/tampered packages are rejected with spec error
names; a static store built by the tools verifies in CI.

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

**Sequencing:** After [Sprint 91](Sprint-91.md) (CLI/manifest validation); can overlap
[Sprint 92](Sprint-92.md). Touches `playos-tools` (CLI package/store modules, tests, docs),
`playos-spec` (package/store contract clarifications/status), `playos-refdistro` only for dev
key/docs pointer if needed; no device runtime install client in this sprint (S94/S24+).
S24 P2 consumes this sprint's packaging/store commands as its P1.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/package-format.md` and `playos-spec/src/store-tooling.md` (normative),
`playos-spec/schemas/game-manifest-v1.json`,
`playos-tools/sdk/bin/playos` and `sdk/py/playos_cli/` (S91 CLI/manifest validation),
`playos-tools/sdk/scripts/*`, `docs/sdk.md`, and the dev key location in
`playos-refdistro/keys/dev/` + `playos-init/src/security/game_key.h` (dev key compatibility).

### State of the world (condensed — still authoritative)

- `.gpk` is specified in `playos-spec/src/package-format.md` (container `GPK1` +
  header length/JSON + blobs + signature length/Ed25519) and `store-tooling.md` defines
  `playos pkg package/verify/inspect`, `playos store keygen/init/add/sign-catalog/serve`,
  `playos publish` (v1 static stores, v2 hosted not in scope). **No implementation exists yet**
  — the spec explicitly says so.
- S91 provides a stdlib Python CLI in `sdk/bin/playos` + `sdk/py/playos_cli/`, manifest
  validation against `game-manifest-v1`, and JSON/exit-code conventions.
- The dev Ed25519 key layout is under `playos-refdistro/keys/dev/` and matches init's embedded
  dev public key; official store/platform production keys are out of scope/secret-managed.
- Device runtime package install client is **not** implemented (existing game launch reads
  `/data/games/<id>/manifest.json`; S94 covers dev deployment). Do not claim on-device `.gpk`
  install in this sprint.
- `playos pkg`/`playos store` command names/paths are specified in `store-tooling.md`; keep
  matching them exactly (plus ergonomic aliases only if documented/tested).

### Gotchas that will cost hours

- **Determinism is per-input and canonical:** sorted files/paths, canonical JSON (sorted keys,
  no trailing newline), no timestamps/random IDs in header, no compression inside `.gpk`, fixed
  file modes, no host paths/usernames; test identical outputs from two clean temp project dirs.
- **Signature covers the exact bytes from offset 0 to the `sig_len` field**, and Ed25519
  encoding must match `playos-init/src/security`/platform rules (raw 64-byte signature; no hex
  footer inside the signed range). Verify implementation order: structure → header parse →
  signature → per-file SHA-256 → Merkle root.
- **Path safety first:** reject absolute paths, `..`, duplicate paths, separators other than
  `/`, missing `manifest.json`, mismatched `installed_manifest` vs `manifest.json` bytes,
  size/SHA mismatches, bad magic/version, wrong `sig_len`, wrong `api_version`/architecture.
- **Canonical JSON nuance:** `installed_manifest` must equal the file entry's canonical JSON
  bytes exactly; normalize only per spec, do not re-serialize one side differently. Ensure
  sorted keys and no trailing newline consistently in package and verify/inspect.
- **Do not use the production/platform key as a default in host tests:** tests use test keys
  or the dev key path; never print/commit private keys; `--key` override must work for
  pub/sec keys as spec defines.
- **Do not accidentally commit generated `.gpk`/stores/secrets**; put test artifacts in temp
  dirs and ignore patterns.
- **Store v1 is static/file-system + optional LAN HTTP only;** `playos publish --token` (v2
  hosted API) is explicitly not implemented in this sprint. Store add must run verify and
  refuse invalid packages.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 93 — Deterministic .gpk Packaging, Signing and Store Tooling.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-93.md, then
playos-spec/src/package-format.md, store-tooling.md, schemas/game-manifest-v1.json,
playos-tools/sdk/bin/playos and sdk/py/playos_cli/ from S91, and the dev key/init verification
code. WORK ISOLATED: implement package/store tooling in playos-tools; playos-spec and
playos-memorymap are read-only except coordinator close-out S93-T4. Do not change device
runtime/init behavior or implement on-device .gpk install (S94+).

DELIVERABLE: spec-conformant deterministic GPK1 package/verify/inspect + signing; static
store keygen/init/add/sign-catalog/serve + publish v1; CLI integration/tests (determinism,
tamper rejection matrix, stores refusing invalid packages); docs/quickstart/examples; live
manual/CI sample store built and verified.
```

---

## Decisions locked

1. **Implement the spec command surface exactly:** `playos pkg package <project-dir>
   <out.gpk>`, `playos pkg verify <file.gpk>`, `playos pkg inspect <file.gpk>`, `playos store
   keygen|init|add|sign-catalog|serve`, `playos publish --store <dir|git-url> <file.gpk>`
   (v1 static store only; hosted/token v2 returns an explicit unsupported/planned error).
2. **Canonical implementation in `playos-tools/sdk/py/playos_cli/`** (stdlib Python where
   practical; if Ed25519 needs a crypto implementation, document/vendor a small auditable
   implementation or use an existing host dependency consistently across CI/agents; no new
   runtime dependency). Shared package logic between SDK CLI and host tools lives in one module,
   no copy-paste.
3. **Format and signing follow `package-format.md` verbatim:** `GPK1` magic, little-endian
   lengths, canonical header JSON, blob order = sorted `files[].path`, SHA-256 leaf hashes,
   Merkle tree construction exactly as §4, raw Ed25519 signature over bytes before `sig_len`.
4. **File collection/ignore rules follow `store-tooling.md` §2:** all files under project
   excluding `*.gpk`, dotfiles, and `.pkgignore` patterns; reject unsafe paths; include
   `manifest.json` exactly once; deterministic for identical input.
5. **Key handling:** dev key default `~/.playos/dev-key.sec` created on first use; `--key`
   override for signing/verify; `--key <pub>` verify; never commit or log private keys; dev
   key/init public key compatibility tested, production/platform rotation remains a flag.
6. **Verification/rejection order and error names** match `package-format.md` §5/§10 and
   `store-tooling.md` (e.g. `unsupported_format`, `api_too_new`, `arch_mismatch`,
   `invalid_signature`, `bad_merkle`, `size_mismatch`, unsafe path) and exit codes: 0 ok,
   1 verify/runtime failure, 2 invalid manifest/usage, 3 packaging error, 4 signing error.
7. **No device runtime claim:** package output is verifiable host artifact; device `.gpk`
   install path remains future work; S94's dev deploy uses verified payload extraction or
   existing `/data/games` install, documented separately.

---

## Design

### Package builder/verifier

```text
project/ --pkg package--> deterministic GPK1 (signed)
   ├─ validate manifest.json against game-manifest-v1
   ├─ collect/validate/sort files + .pkgignore + reject dotfiles/*.gpk/unsafe
   ├─ sha256 each blob + Merkle root + canonical header (installed_manifest)
   ├─ sign hdr+sig range with Ed25519 key
   └─ write header_len/header/blobs/sig_len/sig
verify: parse structure -> header/schema/format/api/arch -> signature -> hashes -> Merkle
inspect: print pretty header + file table (--files for list only)
```

All commands support `--json` with structured result/error codes where practical; plain output
matches the spec's sample lines so humans/scripts can read either.

### Static store v1

- `store keygen <dir>`: creates `store.key.sec` + prints base64 public key.
- `store init <dir>`: static layout `catalog.json` (empty items, unsigned) + key file.
- `store add <dir> <file.gpk> [--base-url ...]`: runs full verify, updates/replaces catalog
  item (`app_id`, `type`, `version`, `size`, `sha256`, `url`), signs `catalog.json`.
- `store sign-catalog <dir>`: canonical JSON signing (signature omitted from signed bytes),
  deterministic `generated_at` handling documented; prints new timestamp.
- `store serve <dir> [--port 8080]`: static HTTP server for LAN dev, prints URL/public key.
- `playos publish --store <dir|git-url> <file.gpk>`: stage/add and (git-backed) commit/push
  only when explicitly requested/documented; v2 `--token` returns clear unsupported/planned
  error.

Add tests and docs under `playos-tools` (`docs/` package/store guide, quickstart workflow,
dev-key security note, CI snippets).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Package/store Python modules + CLI integration, manifest/.pkgignore/canonical JSON/Merkle/Ed25519 signing/verify/inspect, static store commands, tests/fixtures, docs and examples. |
| `playos-spec` | Update `package-format.md`/`store-tooling.md` status/results for implemented v1; close-out Result. |
| `playos-refdistro` | Dev key/public-key compatibility pointer/docs only if needed; no runtime/init change. |
| `playos-memorymap` | Close-out SDK feature page/STATUS updates only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S93-T1 | Implement canonical header/blob layout, deterministic file collection/.pkgignore, SHA-256/Merkle, GPK1 writer + `pkg inspect` | `playos-tools` | not started |
| S93-T2 | Implement Ed25519 dev-key signing/verification + `pkg package`/`pkg verify` with full tamper/error-name/exit-code matrix and determinism tests | `playos-tools` | not started |
| S93-T3 | Implement static store v1 (`keygen/init/add/sign-catalog/serve`) + `publish --store` with refuse-unverified and catalog signing tests | `playos-tools` | not started |
| S93-T4 | Docs/quickstart/publishing guide + sample store CI/evidence; spec status/close-out, pins, roadmap/STATUS/feature-page updates | `playos-tools`, `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos pkg package` produces byte-identical `.gpk` for identical project inputs across two
   clean temp paths/hosts (determinism test), with canonical header/installed_manifest and
   sorted Merkle matching spec.
2. `playos pkg verify` accepts valid packages and rejects the full matrix (tampered header,
   tampered blob, wrong Merkle, bad signature, `..`/absolute/duplicate paths, size mismatch,
   unsupported format, api/arch mismatch, missing/mismatched manifest) with the spec error
   names and exit codes; `inspect` works with and without `--files`.
3. `playos store keygen/init/add/sign-catalog` builds a static store whose catalog verifies;
   `store add` refuses an unverified `.gpk`; `store serve` serves catalog/assets over HTTP
   locally; `playos publish --store` stages/adds in v1 and rejects hosted `--token` clearly.
4. Dev key path/override semantics work and never print/commit private key material; host
   tests use temp keys/fixtures; existing S91 manifest/CLI tests remain green.
5. Docs cover package/store/publish v1 workflow, dev-key security, deterministic verification
   and CI usage; `store-tooling.md`/`package-format.md` reflect implemented status and any
   clarifications.
6. Result records fixtures, test counts, sample package hash, sample store verification output,
   commands and any parked device-install check.

---

## Test Strategy

- **Host unit/integration (stdlib/Python tests):** canonical JSON/determinism, ignore rules,
  path safety, Merkle vectors, signature sign/verify, full tamper matrix, store init/add/sign/
  verify, publish static store, CLI JSON/exit codes, key handling.
- **Cross-host determinism:** build same fixture project twice in different directories/hosts
  and compare SHA-256; record environment/tool versions if host-dependent.
- **CI:** sample fixture package/store round-trip in `sdk-verify` workflow; no publishing to
  public stores; optional/self-hosted only.
- **Device:** none for `.gpk` install in this sprint; no runtime behavior change.

---

## Risks

| Risk | Mitigation |
|---|---|
| Canonical JSON/Merkle implementation subtly diverges from spec | Golden vectors/tests against spec rules; verify rejects each tamper case; document/clarify spec ambiguities in same change |
| Ed25519 dependency/availability across hosts | Small auditable implementation or documented consistent dependency; test on CI; no private key leakage |
| Determinism broken by filesystem order/modes/timestamps | Explicit sort/stat normalization; temp-dir dual-build test; no timestamps in header |
| Store tooling accidentally becomes a publishing service | v1 static/HTTP dev only; explicit v2 unsupported error; tests ensure `store add` refuses invalid packages |
| Scope creep into device installer | Acceptance criterion 4/6; S94 owns dev deploy and future device package client remains separate |

---

## Result

**Closed:** _pending_ — fill at close-out with package fixture/determinism hashes, tamper
matrix results, sample static-store verify output, docs/spec updates and parked checks.
