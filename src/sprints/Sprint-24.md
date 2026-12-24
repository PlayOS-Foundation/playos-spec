# Sprint 24 — Marketplace v1 (P1 + P2)

**Goal:** Implement the first *working* PlayOS Marketplace end-to-end: the
host-side packaging/publishing tools (P1) and the on-device store client (P2),
against the contracts in Part X–XIII, and validate on the ROG Ally from a LAN
store and the official GitHub Pages store.

**Primary outcome:** a developer can `playos pkg package` a game on any machine,
publish it to a self-hostable static store, and a Wi-Fi-connected Ally can
browse that store, download the `.gpk`, verify it, install it atomically, and
update/uninstall it — with a tampered package rejected by name.

**Status:** 🟡 Specified (2026-12-06) — implementation not started.

**Sequencing:** P2 (store worker, `playos_store.h`, shell Store screen, official store,
device E2E) starts after [Sprint 93](Sprint-93.md) (`.gpk` and static-store tooling, the
canonical P1 now) and needs the roles from [Sprint 27](Sprint-27.md). Do not reimplement the
`pkg`/`store`/`publish` CLI (S24-T3/T4/T5): consume S93's `playos` commands; keep S24-T2's C
verify lib for the on-device worker. Touches `playos-marketplace`, `playos-platform-api`,
`playos-shell`, `playos-refdistro`, and `playos-tools`.

---

## Handover for a new agent — start here

This sprint is specified but not started. The contracts are **already written**
(do not re-derive them): [Part X — Package Format](../package-format.md),
[Part XI — Cloud and Marketplace](../marketplace.md),
[Part XII — Store Client Surface](../store-client.md),
[Part XIII — Store Tooling & Publishing](../store-tooling.md), plus schemas
`gpk-header-v1.json` and `catalog-v1.json`.

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-tools playos-marketplace \
  playos-platform-api playos-runtime playos-shell playos-init \
  playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the four Part chapters, `sprints/Sprint-23.md` (the download/verify
machinery to reuse), `sprints/Sprint-14.5.md` (the worker-process pattern),
`playos-refdistro/scripts/create-update-bundle.sh` + `sign-manifest.sh` (the
container and Ed25519 precedents), and `playos-init/src/security/game_key.h`
(the embedded dev public key).

### Repo notes

- **The SDK lives in `playos-tools/sdk/`** — there is no separate `playos-sdk`
  repo. `pkg package` and `publish` go under `playos-tools/sdk/scripts/` (the
  existing SDK script home, alongside `build-device.sh` et al.), while the
  store CLI (`verify/inspect/store *`) lives in `playos-tools/tools/`.

### Implementation order (do not skip)

S24-T2 verify lib → T3 package builder → T4 verify/inspect + store CLI →
T5 CI determinism → T6 worker → T7 `playos_store.h` → T8 shell Store screen →
T9 official store v1 → T10 device E2E → T11 docs/pins. Build the Store screen
against the **Media Bar (Sprint 28)**; if 28 is not landed, a minimal raylib
list screen is acceptable and must be re-ported.

### Gotchas that will cost hours

1. **Determinism** — canonical JSON (sorted keys), byte-sorted file list, fixed
   mtimes; a non-deterministic package fails the CI byte-identity test.
2. **Verification order** — signature first, then per-file hashes, then Merkle;
   never write a blob outside `/data/downloads/` before verification.
3. **Path traversal** — reject absolute paths and `..` at *parse* time, in both
   the host tools and the worker.
4. **Two keys, two jobs** — the store key signs `catalog.json`; the platform
   key signs `.gpk`. Swapping them is the classic bug.
5. **No blocking I/O on the shell render thread** — the worker does all
   network and disk work; the shell only spawns/supervises it and renders
   progress events (Sprint 14.5 pattern).
6. **HTTP dev override** — LAN stores use plain HTTP; that requires the
   Sprint 23-style override flag, otherwise catalog fetches fail.
7. **Entitlement record** — written only after a successful install; a missing
   record blocks launch with a clear message.
8. **The shell's `screen_library` scans `/data/games` on entry** — a
   store-installed game must appear there without extra wiring (the directory
   layout is identical to today's).

---

## Decisions locked

1. `.gpk` is canonical; `.play` is dead (Part X).
2. Trust = signature + hashes + sandbox; hosting is availability-only
   (Part XI §2, §11).
3. v1 = free content only; device-local signed entitlements; no payments/DRM.
4. Downloads/installs run in a **worker process**, never the shell render
   thread (Part XII §2).
5. The official store v1 is **GitHub Pages (catalog) + GitHub Releases
   (packages)**; catalog signing happens in CI (Part XI §11).
6. Crypto/verify helpers are extracted into a **shared verify library** in
   `playos-runtime`, used by both Sprint 23's updater and this sprint's worker
   (one implementation, not two).

---

## Scope

### In scope

- `pkg package/verify/inspect`, `store keygen/init/add/sign-catalog/serve`,
  `publish` (v1 static-store staging) — Part XIII.
- Shared Ed25519 + SHA-256 + Merkle verify library.
- `playos-store-worker`: catalog fetch/verify, package download/verify,
  atomic install/rollback, entitlement write, uninstall.
- `playos_store.h` in libplayos + shell Store screen.
- Official store v1 (GitHub Pages + Releases + CI signing) + baked-in default
  store record.
- End-to-end validation on the Ally (LAN + official stores, tamper tests).

### Out of scope

- Hosted store service (P3), payments, accounts, moderation.
- Delta package downloads, mDNS store discovery, background auto-refresh.
- Theme packages (`type: "theme"` reserved, not implemented).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | This sprint + Part XIII already authored |
| `playos-runtime` | Shared verify lib (`playos_verify`): Ed25519, SHA-256, Merkle, canonical JSON |
| `playos-tools` | `pkg package` + `publish` (under `sdk/scripts/`), `pkg verify/inspect`, `store *` CLI, CI determinism tests |
| `playos-marketplace` | `playos-store-worker` source (built + packaged by `playos-refdistro`) |
| `playos-platform-api` | `playos_store.h` + weak hooks |
| `playos-shell` | Store screen (sources, catalog, detail, progress, errors) |
| `playos-refdistro` | Worker package, default store record in image, GitHub Pages store repo + CI signing job |

## Paste-ready agent prompt

```text
You are implementing Sprint 24 — Marketplace v1 (P1 + P2).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-24.md and the
already-written contracts: Parts X–XIII, package-format.md, marketplace.md,
store-client.md, store-tooling.md, schemas/gpk-header-v1.json and catalog-v1.json.

WORK ISOLATED: playos-tools (packaging/publishing), playos-marketplace (self-hostable
services), playos-shell (Store screen) and the platform-api/runtime/refdistro seams listed
in the sprint. Do not re-derive the formats.

DELIVERABLE: `playos pkg package` emits a signed `.gpk`; a self-hostable static store serves
a catalog; the Ally browses, downloads, verifies, installs atomically, updates and uninstalls;
a tampered package is rejected by name.
```

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S24-T1 | Sprint doc + Part XIII (this spec work) | `playos-spec` | not started |
| S24-T2 | Shared verify lib: Ed25519 + SHA-256 + Merkle + canonical JSON | `playos-runtime` | not started |
| S24-T3 | `pkg package` (deterministic `.gpk` builder) | `playos-tools` (under `sdk/scripts/`) | not started |
| S24-T4 | `pkg verify/inspect` + `store keygen/init/add/sign-catalog/serve` | `playos-tools` | not started |
| S24-T5 | CI: byte-identity determinism + negative verify matrix | `playos-tools` | not started |
| S24-T6 | `playos-store-worker` (catalog fetch/verify, download, install/rollback, entitlements, uninstall) | `playos-marketplace` | not started |
| S24-T7 | `playos_store.h` + transport hooks in libplayos | `playos-platform-api` | not started |
| S24-T8 | Shell Store screen (sources/catalog/detail/progress/errors) | `playos-shell` | not started |
| S24-T9 | Official store v1: GitHub Pages catalog + Releases packages + CI signing + default store record | `playos-refdistro` | not started |
| S24-T10 | Device E2E: LAN + official stores, install/update/uninstall/rollback, tamper rejection | all | not started |
| S24-T11 | Result write-up, spec close, pins | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. `pkg package` is deterministic: identical inputs → identical bytes on two
   hosts (CI test).
2. `pkg verify` rejects, with the Part XII §6 error name: tampered header,
   tampered blob, wrong Merkle root, bad signature, `..` path, size mismatch.
3. A store built by `store init/add/sign-catalog` is verifiable by the worker;
   `store add` refuses an unverified `.gpk`.
4. The Ally installs a game from a **LAN store** (HTTP dev override) and from
   the **official GitHub Pages store**, updates it, rolls back one version on
   failure, and uninstalls it — saves untouched.
5. A tampered `.gpk` or catalog is rejected **before** any write outside
   `/data/downloads/`.
6. The shell Store screen works with controller + touch, shows progress, and
   reports the error names from Part XII §6.
7. Installed games appear in the existing Library without extra wiring.
8. The offline `/data/games/<id>/` drop-in install path still works
   (regression).
9. Spec result section filled; SUMMARY/roadmap/pins updated.

## Test Strategy

- **Host/CI:** determinism, verify negative matrix, catalog round-trip, store
  CLI golden files.
- **LAN loop:** `store serve` on the workstation + device HTTP override —
  fastest iteration, no internet needed.
- **Official loop:** publish a real dev release; install/update over Wi-Fi.
- **Device evidence:** screenshots per screen; worker + shell logs for each
  error name; tamper test logs.

## Risks

| Risk | Mitigation |
|---|---|
| SDK scripts live in `playos-tools/sdk/scripts/` | `pkg package`/`publish` go there; `verify/inspect/store *` go in `playos-tools/tools/` — one repo, two homes |
| Large `.gpk` over Wi-Fi | Resume via `CURLOPT_RESUME_FROM` (Sprint 23 pattern) + free-space pre-check |
| Worker/verifier divergence from Sprint 23 | Shared verify lib (S24-T2) — one implementation |
| Store screen before Sprint 28 Media Bar lands | Minimal raylib screen, re-port after 28 |
| GitHub Pages large-file limits | Packages on Releases, only the tiny catalog on Pages |
