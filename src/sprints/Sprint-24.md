# Sprint 24 — Marketplace v1 P2: Device Store Client

**Goal:** Implement the on-device marketplace client on top of the already-delivered P1
tooling and the hosted API-first store: a trusted `playos-store-worker`, a shared C
verification library, `playos_store.h`, the real OpenXMB Store screen, and the default
official store record — so a Wi-Fi-connected Ally can browse a configured store, download
a `.gpk`, verify it, install it atomically, update/uninstall it, and reject tampered
content.

**Primary outcome:** on the Ally, the Store screen lists the official hosted store
(`store.playos.dev`, Sprints [117](Sprint-117.md)/[118](Sprint-118.md)) and a LAN store
(`playos store serve`), installs/updates/uninstalls a verified game byte-identically from
the catalog, rejects a tampered catalog or `.gpk` before writing outside
`/data/downloads/`, leaves saves untouched, and the installed title appears in the
existing Library.

**Status:** 🟡 Specified (2026-12-06) — readiness refresh 2026-12-27; P1 delivered by
Sprint 93; P2 not started.

**Sequencing:** P1 packaging/store tooling is done in [Sprint 93](Sprint-93.md); the
hosted official store is [Sprint 117](Sprint-117.md) (service) + [Sprint 118](Sprint-118.md)
(VPS deployment, store key, `store.playos.dev`). Identity roles come from
[Sprint 27](Sprint-27.md)/[Sprint 103](Sprint-103.md) (done). T2/T6/T7/T8 can start in
parallel with S117/S118; T9 (default store record) and T10 (official-store E2E) consume
S118's published catalog URL/store public key. Touches `playos-runtime` (shared verify
lib), `playos-marketplace` (C worker), `playos-platform-api` (`playos_store.h`),
`playos-shell` (real Store screen + library entry), `playos-init` (dirs/default store
seed, worker supervision if needed), `playos-refdistro` (worker package, default store
config), `playos-spec`, `playos-memorymap`.

---

## Handover for a new agent — start here

This sprint implements P2 only; the P1 host tooling is already shipped. The contracts
are written: [Part X — Package Format](../package-format.md),
[Part XI — Marketplace](../marketplace.md),
[Part XII — Store Client Surface](../store-client.md),
[Part XIII — Store Tooling & Publishing](../store-tooling.md), plus
`schemas/{gpk-header-v1,catalog-v1,game-manifest-v1}.json` and the S117 hosted API.

### First action (mandatory)

```sh
cd ~/playos && for d in playos-runtime playos-marketplace playos-platform-api \
  playos-shell playos-init playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the four Part chapters, `sprints/Sprint-93.md` (P1 tooling + `.gpk`/catalog
golden fixtures), `sprints/Sprint-117.md` + `sprints/Sprint-118.md` (hosted store API,
store public key/catalog URL), `playos-spec/src/playos-init-spec.md` (supervision/install
worker pattern), `playos-init/src/supervisor.c` + `src/security/{manifest_verify.c,
game_key.h}` (manifest/game launch + Ed25519), `playos-installer`/`playos-update-fetch`
(Sprint 14.5/23 worker/fetch precedents), `playos-shell/src/screen_store.c` +
`screen_home.c` + `screen_library_view.c` + `downloads.c`, `playos-platform-api/include/playos/`
and `playos-runtime/{src,include}/`, `playos-tools/sdk/py/playos_cli/{package,store}.py`
(verification semantics + canonical JSON/Merkle), `playos-tools/sdk/tests/test_playos_pkg.py`
fixtures, and `playos-refdistro/br2-external/package/` (patterns for in-repo C packages).

### State of the world (condensed — verified 2026-12-27)

- **P1 is done (S93, 2026-12-26):** `playos-tools/sdk/py/playos_cli/{package,store,ed25519,
  cli}.py` + `sdk/bin/playos` implement `pkg package|verify|inspect`,
  `store keygen|init|add|sign-catalog|verify|serve`, `publish` (v1 local + v2 hosted from
  S117), deterministic GPK1, canonical JSON (`sort_keys`, compact, UTF-8, no trailing
  newline), Merkle leaves `SHA256(path || 0x00 || blob)`, Ed25519 signatures, dev key
  defaults (`BUNDLED_DEV_PUBKEY` `ac908bc7…` == `playos-init/src/security/game_key.h`),
  `extract_package` (exe `0755`, others `0644`), tests/golden fixtures
  (`sdk/tests/test_playos_pkg.py`). Do **not** reimplement host packaging/store tooling;
  S24's scope is the C worker/client/shell. The old task rows for `pkg`/`store`/CI are
  marked done below.
- **Hosted store (S117/S118):** `marketplaced` at `https://store.playos.dev` serves
  `/api/v1/marketplace/store` (store metadata + base64 store public key + catalog URL),
  signed `/api/v1/marketplace/catalog.json`, `/api/v1/marketplace/apps/<id>`, and
  `GET/HEAD /packages/<app_id>/<version>/<app_id>-<version>.gpk` (range/ETag). Catalog
  item `url` is a stable HTTPS URL under `/packages/...`; device must follow that URL
  directly. `catalog.json`/package formats are unchanged from S93. A static store via
  `playos store serve` (LAN/HTTP dev override) uses the same `catalog.json` + package
  files.
- **Device building blocks that exist:**
  - `playos-runtime/src/store.c` + `include/playos-runtime/store.h` is the Sprint 102
    durable JSON store (`playos_store_*`) — **naming conflict risk**: the new verify lib
    must be a separate module with `playos_verify_*` names (`src/verify.c`,
    `include/playos-runtime/verify.h`) and must not reuse the `playos_store_` prefix.
    Existing C crypto lives in `playos-init/src/security/{ed25519.c,sha512.c,game_key.h}`
    and `playos-init/src/sha256.c`, with a warn-only manifest verifier
    (`security/manifest_verify.c`); no reusable shared verify lib exists yet.
  - `playos-platform-api/include/playos/` currently has `playos_account.h`, `playos_audio.h`,
    `playos_cloud.h`, `playos_device.h`, `playos_display.h`, `playos.h`, `playos_input.h`,
    `playos_lifecycle.h`, `playos_logging.h`, `playos_power.h`, `playos_storage.h`,
    `playos_system.h` — **no `playos_store.h`**.
  - `playos-shell/src/screen_store.c` (227 lines) is a **static placeholder** from
    Sprint 78: fictional cards ("Starlight Odyssey", "Iron Vanguard", …), A shows "Store
    catalog is coming soon", B returns Home; opened from the Home Store tile
    (`screen_home.c` Lucide `store` icon); `screen_library_view.c:597` still shows
    "Placeholder — Store download coming soon". Replace both with the real store flow;
    follow the OpenXMB/Stitch screen contract (`playos-stitch-screen` skill) and controller+
    touch conventions (B back, A select).
  - Shell already has a persisted global downloads queue/store (`screen`/`downloads.c`
    using `playos_store_*` durable store) for system updates; check whether the store
    download progress belongs in the worker/shell and reuse patterns rather than
    duplicating.
  - `playos-init` launches games from `/data/games/<id>/manifest.json`, validates
    `api_version <= PLAYOS_API_VERSION`, resolves `executable`, and verifies manifest
    signature warn-only with the embedded dev key; game dir id must equal manifest id.
    `/data/downloads/`, `/data/entitlements/`, `/data/config/stores.json` and
    `/data/log/store-worker.log` do not exist yet in images/init.
  - `playos-marketplace` is docs-only (Go service from S117 will live there; the P2 C
    worker can live under `playos-marketplace/worker/` with its own CMake target/tests).
    `playos-refdistro` image has no store worker package yet.
  - HTTPS/TLS: image includes CA certs and libcurl (platform-api 0.7.0 links it; update
    fetch in `playos-update-fetch`/S23.3 uses it); system clock is fixed (S47). Reuse the
    S23 HTTP dev-override mechanism for plain-HTTP LAN stores; HTTPS is mandatory otherwise.
- **Entitlements gap (locked below):** Part XI §6 says a device-local entitlement record
  carries a "platform key" signature, but the device has only the public key (no platform
  private key). For v1 free content, the worker writes a local record protected by a
  device-local key collected in T2/T6 (D2 in Decisions locked); update `marketplace.md`
  §6 wording in T1. No payments/DRM/accounts in v1.

### Gotchas that will cost hours

- **One name, two things.** `playos_store_*` in `playos-runtime` is the S102 durable JSON
  store used by shell/settings/downloads; the new verification library must be
  `playos_verify_*` in separate files. Do not confuse it with the public `playos_store.h`
  C API (shell → worker) from Part XII.
- **Trust = signature + hashes, not TLS.** Verify the catalog with the store public key from
  `stores.json` before parsing/using items; verify `.gpk` with the platform public key
  (`game_key.h`) + per-file SHA-256 + Merkle + manifest canonical equality before any write
  outside `/data/downloads/`; install path rules from Part X §6 (extract to `.new`, swap
  `.old`, rollback on failure, saves/cache untouched). Missing/unknown store key or catalog
  signature → `catalog_signature_invalid`; bad package signature → `package_signature_invalid`.
- **Worker does network/disk, shell renders.** No blocking I/O on the raylib thread; use the
  installer-worker pattern (one request per process or a supervised worker; progress events
  over the trusted IPC/pipe; poll events in the screen). Trusted worker (root) spawns no
  shell; game content never touches `/run/playos`; no new privileges for games.
- **Path safety.** Reject absolute/`..`/backslashes/control paths at parse time; worker
  writes only `/data/downloads/<safe-name>.gpk` (temp + rename), extracts only under
  `/data/games/<app_id>.new/`, writes entitlements only under `/data/entitlements/`, never
  `..`-escapes or writes to `/data/saves`, `/data/profiles`, `/data/games/<other>`.
- **`catalog-v1` strictness.** `additionalProperties: false`; required fields incl.
  `min_api`; item `sha256` is the `.gpk` file digest; `url` is the package URL; verify
  `app_id`/`version`/`size`/`sha256`/`min_api`; `architecture` compatibility is checked on
  the package header/manifest (catalog has no arch field) → reject `arch_mismatch`.
- **Canonical JSON in C.** To verify catalog/catalog-signature and manifest canonical
  equality, mirror the S93 Python canonical JSON (sorted keys recursively, compact `,`/`:`,
  UTF-8, no trailing newline, no HTML escaping) — easiest: parse with cJSON and emit a
  canonical serializer for the catalog/header/manifest subset (strings/ints/arrays/objects);
  test with the S93 golden files rather than inventing a second format. Ed25519 verify uses
  the existing `playos-init/src/security/ed25519.c` code (extract into `playos_verify`);
  verify raw 64-byte signatures over the canonical bytes with `signature` omitted/`""`
  rules exactly as `store.py`.
- **Sizes/space.** Pre-check free space ≥ package size + extracted size + 64 MiB (Part X
  §6; catalog lacks extract size — compute from header file sizes after download or use a
  conservative cap), support libcurl range/resume like S23 where practical, cap downloads
  and clean partial files; handle missing `/data/downloads`/no network/TLS errors as the
  Part XII §6 error names.
- **Shell + library.** Installed games must appear in the existing Library scan after
  install; do not reseed/overwrite `/data/games`; remove the placeholder strings from
  `screen_store.c`/`screen_library_view.c`; keep controller+touch and OpenXMB tokens; no
  new hardcoded pixel dimensions (use fractions/tokens).
- **HTTP LAN dev override.** LAN stores use plain HTTP via `playos store serve`; gate HTTP
  behind the S23 dev override (not default for production), configurable store sources
  carry `catalog_url`/`public_key`; default record is HTTPS.
- **Default store record must come from S118.** The official store `public_key` and
  `catalog_url` are generated in Sprint 118; until then use a local/test store record.
  Never hardcode the store seed/private key on device; seed only the public key/URL.
- **No secrets in logs; `playos_store_*` outputs editable.** Store worker log
  `/data/log/store-worker.log` (rotate/bound); errors are non-fatal and leave the current
  install intact; uninstall removes the game dir + entitlement, not saves unless specified.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 24 — Marketplace v1 P2: Device Store Client.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-24.md (complete,
refreshed contract), Parts X–XIII (package-format.md, marketplace.md, store-client.md,
store-tooling.md), schemas/{gpk-header-v1,catalog-v1,game-manifest-v1}.json,
Sprint-93/117/118, and the repo AGENTS.md files for playos-runtime, playos-marketplace,
playos-platform-api, playos-shell, playos-init, playos-refdistro.

P1 (pkg/store/publish host tooling) is already delivered by Sprint 93 — do NOT reimplement
it; consume its golden fixtures/semantics. Implement: shared C verify lib playos_verify_*
in playos-runtime; playos-store-worker (catalog fetch/verify, download/verify, atomic
install/rollback, entitlement, uninstall) in playos-marketplace; playos_store.h + hooks in
playos-platform-api; real Store screen + source management + library entry in playos-shell;
default official store record + worker package/dirs/persistence in playos-refdistro/init;
LAN + hosted store E2E on the Ally (Sprint 118 store.playos.dev). Keep the host tools and
the existing game launch/sandbox unchanged. Run host ctests and record device evidence.
```

---

## Readiness review (2026-12-27)

Checked against the current workspace; implementation should start from this state.

- **Done/consumed:** S93 P1 packaging/store tooling (commits in `playos-tools` `f93721a`
  and predecessors; 61 tests), S91 CLI/schema validator, S102 durable store
  (`playos_store_*`, reused for shell settings/downloads), S47 clock, S23 update/fetch
  patterns (worker + HTTPS + tamper handling), S117 hosted API contract and S118 VPS
  deployment plan.
- **Remaining scope:** C verify lib (`playos_verify_*`), C store worker, `playos_store.h`,
  shell Store UI/source management, init/refdistro wiring + default store record, device
  E2E.
- **Concrete anchors:** `playos-shell/src/screen_store.c` placeholder (Sprint 78) and
  `screen_library_view.c:597` placeholder text; Home Store tile in `screen_home.c`;
  no `playos_store.h`; `playos-marketplace` docs-only; `playos-init` dirs
  (`/data/downloads`, `/data/entitlements`, `/data/config/stores.json`) not yet created;
  S118 publishes the official store key/catalog URL for the default record.
- **Locked decisions (see below):** official store v1 = hosted `store.playos.dev`
  (S117/S118) with static `playos store serve` still supported for LAN/community; v1
  local entitlement model supersedes the "platform key signs entitlement" wording (device
  has no platform private key); worker is C99, trusted, one request per process (or
  supervised), using `libcurl` + shared `playos_verify`; default store record is baked
  read-only and seeded into `/data/config/stores.json` on first boot without overwriting
  user edits.

---

## Decisions locked

1. **Scope separation:** P1 (`.gpk`/store/publish tooling) is S93 and stays in
   `playos-tools/sdk/py/playos_cli`; this sprint is P2 only (device verify lib, worker,
   `playos_store.h`, shell, image defaults, E2E). No reimplementation of host packaging or
   a second catalog/package format.
2. **Shared verify library (`playos_verify_*`):** in `playos-runtime` (`src/verify.c`,
   `include/playos-runtime/verify.h`): Ed25519 verify (from `playos-init/src/security/
   ed25519.c`), SHA-256, Merkle, canonical JSON serializer/compare, GPK1 parser/verifier
   bounds (mirror `package.py`), catalog signature/manifest validation. Separate from the
   durable `playos_store_*` module; host CTest with S93 golden fixtures + negative matrix;
   the shell worker and any C consumers use this one implementation.
3. **Worker process:** `playos-store-worker` (C99, in `playos-marketplace/worker/`,
   packaged by `playos-refdistro`) runs trusted and performs one request per process
   (`refresh-catalog`, `install`, `update`, `uninstall`) like the installer worker; it
   fetches HTTPS via `libcurl` (HTTP only via the S23 dev override), verifies catalog with
   the store public key from `/data/config/stores.json`, downloads to `/data/downloads/`
   with size/free-space checks, verifies `.gpk` with `playos_verify` (`game_key.h` dev
   platform key for alpha), extracts atomically via `.new`/`.old` swap/rollback, writes
   entitlement, reports progress/result events via the trusted IPC/pipe pattern, logs to
   `/data/log/store-worker.log`. No network/disk in the shell thread.
4. **Entitlements (v1 free content):** after a successful install the worker writes
   `/data/entitlements/<app_id>.json` (`app_id`, `grant:"free"`, `granted_at`,
   `package_sha256`, `store_id`), protected by a per-device key generated on first use
   (`/data/system/store-entitlement.key`, 0600) / integrity envelope; launch/update checks
   its presence/validity and blocks with a clear "not entitled" error if missing, without
   changing the init/game sandbox launch path for normally installed `/data/games` titles.
   The device holds no platform private key; `marketplace.md` §6 is updated to describe
   this local model (no platform signature in v1).
5. **Official store v1:** `https://store.playos.dev` (S117/S118) is the default baked-in
   store record: `store_id: "official"`, `name: "PlayOS Store"`,
   `catalog_url: "https://store.playos.dev/api/v1/marketplace/catalog.json"`, `public_key`
   = S118 store key public half. A read-only baked default (e.g.
   `/usr/share/playos/stores-default.json`) is seeded by init into
   `/data/config/stores.json` on first boot (never overwrite user edits); static stores
   (`playos store serve` / local publish) remain supported for LAN/community sources.
6. **`playos_store.h` and shell:** add the Part XII C API (`playos_store_list_sources`,
   `add/remove_source`, `refresh_catalog`, `install`, `update`, `uninstall`,
   `playos_store_poll`, error constants) to `playos-platform-api` with weak hooks/backend
   like existing headers; replace `screen_store.c`'s static placeholder with the real
   Store screen (source list, catalog, detail, progress, errors, add/remove store with
   URL + public key via OSK/touch/controller) following OpenXMB/Stitch tokens; fix
   `screen_library_view.c` placeholder; installed titles appear in Library on refresh;
   remove the coming-soon placeholder strings.
7. **Image integration:** `playos-refdistro` packages `playos-store-worker` (C99, links
   libcurl + `playos_verify`/platform headers as needed, dev+prod images), installs the
   baked default store config, and `playos-init` creates `/data/downloads/`,
   `/data/entitlements/`, `/data/config/` defaults and supervises/spawns the worker
   exactly like the installer worker; no weakening of the game sandbox/init rules; no
   new daemon on game side.
8. **Security/limits:** HTTPS required except the S23 HTTP dev override for LAN; verify
   catalog signature before parsing items, package signature/SHA-256/Merkle/manifest
   before install; reject unsafe paths/unknown formats/arch mismatches/API too new with
   the Part XII §6 error names; pre-check free space (package + extracted + 64 MiB);
   partial downloads/installs never leave a half-installed `/data/games/<id>`; saves/cache
   untouched; uninstall removes game dir + entitlement only; no secrets/tokens logged.
9. **Out of scope:** payments/accounts/purchases, ratings/reviews/moderation, delta
   downloads, mDNS discovery, background auto-refresh, theme package type, production
   publisher-key signing (future ADR), hosted service code (S117/S118).

---

## Design

### Flow

```text
Shell Store screen (screen_store.c)
  │  PlayOSStore API (libplayos playos_store_*) → spawn worker / poll events
  ▼
playos-store-worker (one request: refresh-catalog | install | update | uninstall)
  ├─ read /data/config/stores.json (store_id, name, catalog_url, public_key)
  ├─ HTTPS fetch catalog.json → playos_verify catalog signature (store key)
  ├─ filter min_api/type; report catalog items (INSTALLED/UPDATE from /data/games)
  ├─ install/update: free-space pre-check → HTTPS download to /data/downloads/<id>.gpk
  │    → playos_verify GPK1 (signature/platform key + SHA-256 + Merkle + manifest)
  │    → extract to /data/games/<id>.new (manifest.executable 0755) → atomic swap/rollback
  │    → write /data/entitlements/<id>.json (device-local protected)
  └─ uninstall: remove /data/games/<id> + entitlement (saves kept); log events
Shell screen: sources → catalog list → detail → progress/errors; library refresh after install
```

- Catalog/package URLs are ordinary HTTPS URLs from S117/S118 (`store.playos.dev`) or a
  LAN `playos store serve`; no new catalog schema.
- Reuse Sprint 14.5 installer-worker IPC/progress conventions and Sprint 23 fetch/verify
  patterns; reuse `playos_runtime`/init crypto code for `playos_verify`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-runtime` | `playos_verify_*` shared verify lib (Ed25519/SHA-256/Merkle/canonical JSON/GPK1+catalog verify) + host tests/golden fixtures. |
| `playos-marketplace` | `playos-store-worker` C99 source + CMake + unit tests (worker/); P2 docs/README updates; keep S117 Go service separate. |
| `playos-platform-api` | `playos_store.h` public C API + weak hooks/transport implementation (Part XII). |
| `playos-shell` | Real Store screen (sources/catalog/detail/progress/errors/add-store), remove library placeholder, library refresh; shell tests if present. |
| `playos-init` | Create store data dirs/default `stores.json` seed, worker supervision/spawn support if required (installer-worker pattern); no sandbox/game-launch changes. |
| `playos-refdistro` | Buildroot package for `playos-store-worker`, install baked default store config, image/QA checks (dev+prod), config from S118 store key/URL. |
| `playos-spec` | `marketplace.md` §6 entitlement wording + hosted/official store note; Sprint 24 status/Result, roadmap/SUMMARY. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S24-T1 | Sprint doc + Part XIII + S117/S118 hosted API + entitlement model wording (spec refresh) | `playos-spec` | done (spec authored; refresh 2026-12-27) |
| S24-T2 | Shared verify lib `playos_verify_*` (Ed25519/SHA-256/Merkle/canonical JSON/GPK1+catalog verify) + host CTest with S93 golden fixtures | `playos-runtime` | not started |
| S24-T3 | `pkg package` deterministic `.gpk` builder | `playos-tools` | done via Sprint 93 (`sdk/py/playos_cli/package.py`, 61 tests) |
| S24-T4 | `pkg verify/inspect` + `store keygen/init/add/sign-catalog/serve` + `extract_package` | `playos-tools` | done via Sprint 93 (`store.py`/`package.py`) |
| S24-T5 | CI determinism + negative verify matrix (host tooling) | `playos-tools` | done via Sprint 93 (`sdk-verify` + `test_playos_pkg.py`) |
| S24-T6 | `playos-store-worker` (catalog fetch/verify, download, atomic install/rollback, entitlement, uninstall) + tests | `playos-marketplace` | not started |
| S24-T7 | `playos_store.h` public API + weak hooks/transport in libplayos | `playos-platform-api` | not started |
| S24-T8 | Real Shell Store screen (sources/catalog/detail/progress/errors/add-store) + library entry | `playos-shell` | not started |
| S24-T9 | Default official store record (`store.playos.dev` store key/catalog URL from S118), worker image package + dirs/seed in init/refdistro (dev+prod) | `playos-refdistro`, `playos-init` | not started |
| S24-T10 | Device E2E on the Ally: LAN store + hosted `store.playos.dev`, install/update/uninstall/rollback, tamper rejection, saves untouched, library visibility | all | not started |
| S24-T11 | Close-out: result write-up, pins, roadmap/SUMMARY/STATUS, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. P2 verify/worker unit tests pass on host CTest: a catalog signed by the store key and
   golden `.gpk` packages from S93 verify; tampered catalog, wrong store key, bad package
   signature, bad SHA-256/Merkle/manifest, `..`/absolute paths, `api_version` too new and
   arch mismatch are rejected with the Part XII §6 error names before any write outside
   `/data/downloads/`.
2. On the Ally (dev image first, then production check): the Store screen lists the official
   hosted store (`https://store.playos.dev`, S118) and a LAN store (`playos store serve`),
   browses catalog, installs a game (downloaded `.gpk` byte-identical to the catalog
   `url` + verified), updates to a new version, rolls back one version on a simulated
   failure, and uninstalls — saves untouched, no `.new`/stale half-install left behind.
3. A tampered `.gpk` or tampered catalog is rejected by name before modifying the
   installed game; `/data/games/<id>` is unchanged and no files outside
   `/data/downloads/` were written.
4. The shell Store screen works with controller + touch, shows progress/errors, supports
   source management (add/remove store URL/public key, HTTP LAN dev override), and
   installed games appear in the existing Library without extra wiring; the old
   `screen_store.c` placeholder strings are gone.
5. Default official store record is baked/seeded into `/data/config/stores.json` without
   overwriting user edits; `playos-init`/refdistro create the store dirs and package the
   worker in the image; offline `/data/games/<id>/` drop-in install path still works
   (regression).
6. Result records commands, commits/pins, device evidence (screenshots/logs), hosted
   store catalog/store-key verification and parked checks; SUMMARY/roadmap/STATUS updated.

---

## Test Strategy

- **Host/C (`ctest`):** `playos-runtime` verify-lib tests (Ed25519/SHA-256/Merkle/canonical
  JSON/GPK1/catalog fixtures from `sdk/tests/test_playos_pkg.py`), negative matrix;
  `playos-shell`/worker unit tests if present; build `playos-store-worker` host target.
- **Host/CLI:** existing playos-tools tests/checker unchanged; use `playos pkg`/`store
  serve` to create LAN fixtures for worker tests; `playos store verify` cross-checks
  catalogs/packages.
- **LAN loop:** `playos store serve` on workstation + device HTTP dev override — fastest
  worker/shell iteration without internet.
- **Official hosted loop (S118):** `https://store.playos.dev` catalog/store public key,
  publish a test/real package via `playos publish`, install/update over Wi-Fi on the Ally.
- **Device evidence (ROG Ally):** screenshots per Store screen/source/detail/progress/error,
  worker + shell logs for each error name, tamper test logs, update/rollback/uninstall
  proof, library visibility, saves untouched; production image check for worker/default
  config.

---

## Risks

| Risk | Mitigation |
|---|---|
| Verify lib/worker diverges from S93 host verifier | One C implementation (`playos_verify`), golden fixtures + negative matrix cross-checked with `playos pkg`/`store verify` tests |
| Entitlement spec vs device key reality | Locked decision 4 (device-local protected record) + update `marketplace.md` §6; tests for missing/corrupt/revoked entitlement |
| Blocking I/O in shell | Worker process + polling/IPC events (installer-worker pattern); no network/disk on render thread |
| Large downloads/disk pressure on Ally | `libcurl` streaming/resume, free-space pre-check, clean partial files, bounds; test insufficient space |
| Path traversal / malicious package | Reject paths at parse time; extraction confined to `.new`; atomic swap/rollback; sandbox unchanged |
| Hosted store availability/key rotation affects default record | HTTPS catalog + offline/retry path; default record holds only public key/URL; store key rotation documented in S118; LAN store fallback; no hardcoded key |
| `playos_store_*` name collision with S102 durable store | Separate `playos_verify_*` module/files; explicit header/link checks in T2 |
| Placeholder screen assumptions | Replace `screen_store.c` mock data fully; verify with controller/touch on Ally; keep OpenXMB screen contract |
| No hosted store yet / S118 delayed | T2/T6/T7/T8 use LAN `playos store serve` fixtures; T9/T10 wait for S118's store key/URL; record the gate |

---

## Result

**Closed:** _pending_ — fill at close-out with verify/worker/shell commits, test counts,
LAN + hosted store evidence on the Ally, tamper/update/rollback/uninstall results, pins and
parked checks.
