# Sprint 24 — Marketplace v1 P2: Device Store Client

**Goal:** Implement the on-device marketplace client on top of the already-delivered P1
tooling and the live hosted API-first store: a trusted `playos-store-worker`, a shared C
verification library (`playos_verify_*`), `playos_store.h`, and the baked default official
store record — so a Wi-Fi-connected Ally can browse a configured store, download a `.gpk`,
verify it, install it atomically, update/uninstall it, and reject tampered content. The
Shell Store screens and navigation are a separate sprint
([Sprint 119](Sprint-119.md)); S24 exposes the API/worker they call.

**Primary outcome:** the `playos_store_*` API + `playos-store-worker` on the Ally list the
official hosted store (`https://store.playos.dev`, Sprints [117](Sprint-117.md)/
[118](Sprint-118.md)) and a LAN store (`playos store serve`), download/verify/install/
update/uninstall a verified game byte-identically from the catalog, reject a tampered
catalog or `.gpk` before writing outside `/data/downloads/`, leave saves untouched, and
expose installed titles through the existing Library (S119 renders the Store UI on top of
this API).

**Status:** 🟢 Done (2026-12-27) — P1 delivered by Sprint 93; P2 implemented and
validated on the ROG Ally (dev image 0.3.43).

**Readiness:** Reviewed 2026-12-27 against the live S118 store (`store.playos.dev`), the
S117 Go service in `playos-marketplace`, the S120 hardened VPS, S119's API expectations,
and the current `playos-runtime`/`playos-platform-api`/`playos-init`/`playos-refdistro`
code. Key readiness fixes: exact live store public key/catalog URL; concrete
trusted-API/worker spawn + event-fd design; `playos_store_list_items`/item/event fields
needed by S119; remove the stale "marketplace/docs-only" text; concrete entitlement model
in `marketplace.md` §6 + `store-client.md`; platform-api 0.8.0 minor bump; exact
init dirs/seed and refdistro package/defconfig changes; live-catalog package prerequisite
for T10; in-tree canonical JSON decision (no cJSON dependency); crypto source duplication
decision.

**Sequencing:** P1 is done ([Sprint 93](Sprint-93.md)); hosted service is S117 (done) and
VPS deployment S118 is **done** (`https://store.playos.dev`, store public key below).
S120 hardening is done. T2/T6/T7/T9 can start immediately; T9/T10 use the live store.
S119 shell work runs in parallel against the API/mock; its T8 E2E needs S24-T6/T7/T9.
Touches `playos-runtime` (verify lib), `playos-marketplace` (C worker), `playos-platform-api`
(`playos_store.h` + trusted implementation), `playos-init` (dirs/default seed), `playos-refdistro`
(worker package, default store seed, platform-api version), `playos-tools` (SDK pkgconfig
version only), `playos-spec`, `playos-memorymap`. Store screens/navigation/downloads UX
are [Sprint 119](Sprint-119.md) (touches `playos-shell`; not this sprint).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-runtime playos-marketplace playos-platform-api \
  playos-shell playos-init playos-refdistro playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
curl -fsS https://store.playos.dev/api/v1/marketplace/store | jq .
curl -fsS https://store.playos.dev/api/v1/marketplace/catalog.json | jq '{store_id,items,signature:(.signature|length)}'
```

Then read: `playos-spec/src/{package-format,marketplace,store-client,store-tooling}.md`
(Parts X–XIII; note the 2026-12-27 contract refresh in §3/§6 of marketplace.md and
store-client.md), `schemas/{gpk-header-v1,catalog-v1,game-manifest-v1}.json`,
`Sprint-93.md` (P1 tooling/fixtures), `Sprint-117.md` + `Sprint-118.md` (hosted API,
VPS, store key), `Sprint-119.md` (shell expectations for the API/events), `Sprint-102.md`
(durable store), `Sprint-113.md` (shell worker/poll pattern), `Sprint-23.3.md`
(`playos-update-fetch` + control-socket progress pattern), `Sprint-14.5` (installer worker),
`playos-cloud/docs/identity-vps-deploy.md` §8b and `playos-marketplace/docs/vps-deploy.md`
(store key/publish smoke), `playos-platform-api/AGENTS.md` + `include/playos/playos.h` +
`src/{playos_account.c,playos_cloud.c}`, `playos-runtime/AGENTS.md` + `CMakeLists.txt` +
`src/store.c`, `playos-init/src/{mount.c,ipc_handler.c,supervisor.c}` +
`src/security/{ed25519.c,sha512.c,game_key.h}` + `src/sha256.c`, `playos-shell/src/{main.c,
downloads.c,cloud_worker.c,screen_store.c}`, `playos-marketplace/AGENTS.md` +
`cmd/marketplaced`/`internal/`, `playos-refdistro/br2-external/package/{playos-account,
playos-update-fetch,playos-runtime,playos-platform-api,playos-init}/*`, `br2-external/Config.in`
and all five defconfigs, and `playos-tools/sdk/py/playos_cli/{package,store,ed25519}.py` +
`sdk/tests/test_playos_pkg.py`.

### State of the world (condensed — verified 2026-12-27)

- **P1 is done (S93):** `playos-tools/sdk/py/playos_cli/{package,store,ed25519,cli}.py` +
  `sdk/bin/playos` implement `pkg package|verify|inspect`, `store keygen|init|add|
  sign-catalog|verify|serve`, `publish` (v1 local + v2 hosted). GPK1 is deterministic;
  canonical JSON is sorted keys/compact/UTF-8/no trailing newline; Merkle leaves
  `SHA256(path || 0x00 || blob)`; Ed25519 raw signatures; dev platform key
  `ac908bc7d69f3a582c2f62c54b231a9ff2b9814983af3355cffc11473e0cc05d` matches
  `playos-init/src/security/game_key.h`; `extract_package` sets exe `0755`, others `0644`.
  Do **not** reimplement host packaging/store tooling in S24.
- **Hosted store is LIVE (S117/S118, 2026-12-27):**
  - Catalog URL: `https://store.playos.dev/api/v1/marketplace/catalog.json`
    (signed `catalog-v1`; item `url`s under
    `https://store.playos.dev/packages/<app_id>/<version>/<app_id>-<version>.gpk`).
  - Default store record values (exact):
    `store_id: "official"`, `name: "PlayOS Store"`,
    `catalog_url: "https://store.playos.dev/api/v1/marketplace/catalog.json"`,
    `public_key: "iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo="`
    (fingerprint `5117d76edb50b0395a75f6dd681603e644af9a302302a5e140362adf9bf261fe`;
    raw 32-byte key from `/api/v1/marketplace/store`).
  - `/api/v1/marketplace/store` returns `store_id`, `name`, `public_key`,
    `public_key_fingerprint`, `catalog_url`, `api_base`. `/packages/...` supports
    GET/HEAD/Range/ETag; publisher auth uses the existing `playos-publisher` client
    (`PUBLISHER_CLIENT_SECRET` in the VPS `.env`; `vps-deploy.md` §6 has the smoke
    matrix). alpha package allowlist is the S93 dev platform key above.
  - **The live catalog currently has 0 items** (S118's `com.playos.smoke-s118` v1.0.0 is
    unpublished). Before T10, publish a device-test package to `store.playos.dev` via the
    publisher token (republish the smoke package or publish a new dev-key-signed `.gpk`)
    and record its app_id/version/sha256; T10 must not depend on a hidden/removed fixture.
- **Repository state:**
  - `playos-marketplace` is **no longer docs-only**: it hosts the S117 Go service
    (`cmd/marketplaced`, `internal/{config,auth,keys,canonical,catalog,gpk,storage,market,
    httpapi,ed25519stream}`, `Dockerfile`, `api/marketplace-v1.yaml`, `docs/selfhost.md`,
    `docs/vps-deploy.md`, CI `.github/workflows/marketplace-verify.yml` which triggers on
    `cmd/** internal/** api/** deploy/** Dockerfile go.mod go.sum .github/**`). Add the C99
    worker under **`worker/`** with its own `CMakeLists.txt` + tests; do not disturb Go
    tests; extend CI paths/jobs for `worker/**` (C host tests).
  - `playos-runtime` builds static `libplayos-trusted` (`trusted_control.h`) and
    `libplayos-store` (`store.h`, S102 durable JSON envelope) from `src/`; CMake has
    `PLAYOS_IPC_DIR`; `playos-runtime.mk` installs headers + `libplayos-trusted.a`/
    `libplayos-store.a` into staging. There is **no `verify.h`/`libplayos-verify`** yet.
  - `playos-platform-api` is **0.7.0 / `PLAYOS_API_VERSION_MINOR 7`**; headers are
    `playos.h`, `playos_account.h`, `playos_audio.h`, `playos_cloud.h`, `playos_device.h`,
    `playos_display.h`, `playos_input.h`, `playos_lifecycle.h`, `playos_logging.h`,
    `playos_power.h`, `playos_storage.h`, `playos_system.h` — **no `playos_store.h`**.
    `src/playos_account.c` shows trusted control-socket/flat-JSON/atomic patterns;
    `src/playos_cloud.c` shows libcurl/local-first patterns; CMake links ALSA + libcurl
    and compiles `src/playos_account.c`, `src/playos_cloud.c`; `tests/CMakeLists.txt`
    registers host tests. Adding `playos_store.h` is an additive public ABI change:
    bump `PLAYOS_API_VERSION_MINOR` to **8**, project/lib version to **0.8.0** (SONAME
    `libplayos.so.0` unchanged), update `playos.pc` Version to `0.8.0`,
    `playos-refdistro/br2-external/package/playos-platform-api/playos-platform-api.mk`
    `PLAYOS_PLATFORM_API_VERSION = 0.8.0`, and `platform-api.md` (add 5.11 / version note).
  - `playos-init`: `playos_data_create_dirs()` (`src/mount.c:1883`) already creates
    `/data/games`, `/data/log`, `/data/system`, `/data/profiles`, `/data/resources`,
    **`/data/downloads`**, `/data/updates`, `/data/config`, `/data/bluetooth`;
    `/data/entitlements` and `/data/stores` **do not exist**; `/data/config/stores.json`
    is not seeded. `playos_seed_shipped_games()` (`src/mount.c:1847`) is the existing
    seed pattern. Game launch is `playos_supervisor_spawn_game()` (`src/supervisor.c:2837`)
    / `playos_supervisor_launch_game()` (`2727`) — manifest `api_version` check, executable
    resolution, warn-only manifest signature (`security/manifest_verify.c`), Landlock/
    seccomp sandbox. No store worker supervision exists; S24 does not add launch gating
    or change the launch/sandbox path.
  - `playos-platform-api`/shell: `playos-shell/src/screen_store.c` is still the S78
    placeholder (S119 replaces it); `downloads.c` is the global persisted queue
    (`/data/config/downloads.json`), `cloud_worker.c` is the shell's background-fetch
    pattern. S119 will call `playos_store_*` and drain `playos_store_poll()` every frame;
    it needs `playos_store_list_items` (description/icon/installed version) and the error
    code in events (see API below), so keep the contract in sync with S119.
  - `playos-refdistro`: packages live under `br2-external/package/playos-*`; `br2-external/
    Config.in` sources each package's `Config.in`; all five defconfigs select the
    platform-api/runtime/shell (+ installer/update-fetch/account on some targets). No
    `playos-store-worker` package; no `/usr/share/playos/stores-default.json`. Buildroot
    has a `cjson` package, but S24 **does not** take that dependency (see Decisions 2).
  - Crypto: `playos-init/src/security/{ed25519.c,sha512.c}` (Ed25519 sign/verify + SHA-512),
    `playos-init/src/sha256.c` (SHA-256 + HMAC-SHA256) are self-contained C99; include
    header `playos-init/security.h` (`playos_ed25519_verify(sig64,msg,len,pk32)`).
    `playos-spec/src/store-client.md` was refreshed 2026-12-27 with worker/API/storage
    details; `marketplace.md` §3/§6 now define the array `stores.json`, exact official
    record, device-local HMAC entitlement, and v1 launch-gating deferral.
- **Entitlements (v1 free content, locked):** device-local HMAC-SHA256-protected JSON
  record at `/data/entitlements/<app_id>.json` (`v`, `app_id`, `grant:"free"`,
  `granted_at`, `store_id`, `package_sha256`, `mac`), key `/data/system/store-entitlement.key`
  (32 random bytes, 0600 root, generated first use); worker checks a valid record for
  update (`not_entitled` if missing/corrupt), writes/replaces on install/update, deletes
  on uninstall; launch gating is **not** enforced for free v1 (drop-in and store games
  keep the unchanged init launch path). `marketplace.md` §6/store-client.md carry this.

### Gotchas that will cost hours

- **One name, two things.** `playos_store_*` in `playos-runtime` is the S102 durable JSON
  store; the new verification library must be `playos_verify_*` in separate files. The
  public `playos_store_*` API in `playos-platform-api` (shell → worker) shares the prefix
  but lives in `include/playos/playos_store.h`/`src/playos_store.c`; its symbols must not
  collide with the runtime internal functions (`playos_store_init/load/save/...`). Link/
  compile checks in T2/T7.
- **Trusted-only store API.** `playos_store_*` is a trusted/shell surface: reject callers
  whose `geteuid() != 0` (games run uid 1001) with `-EACCES` and never spawn the worker;
  the worker binary is root-executed by libplayos only. Never expose store mutations to
  games; never open `/run/playos` from the shell for the store.
- **Worker transport is concrete:** libplayos spawns `/usr/bin/playos-store-worker` per
  request with `--data-dir` and an inherited event pipe (`PLAYOS_STORE_EVENT_FD`); the
  worker writes line-delimited JSON events and always a terminal `complete`/`error` event
  before exit; `playos_store_poll()` drains non-blocking; one active request (`-EBUSY`).
  No init supervision/control-socket message types; init only creates dirs and seeds the
  default store record.
- **`stores.json` is a JSON array, not an object.** Record = `PlayOSStoreSource` fields
  (`store_id`, `name`, `catalog_url`, `public_key` base64). Seed `/data/config/stores.json`
  from `/usr/share/playos/stores-default.json` only if the file is absent; never overwrite
  edits/removals. Exact official record is in State of the world above. Validate safe IDs,
  non-empty names, HTTPS (HTTP only with dev override), 32-byte Ed25519 public key
  (base64/64-hex normalized to base64), duplicate store_id rejection.
- **`playos_store_list_items` is required.** The catalog-ready event only names the store;
  the shell/model needs the verified items (type, description, icon_url, installed version)
  through this sync API reading `/data/stores/<store_id>/catalog.json`. Keep item/event
  struct fields exactly as in `store-client.md` (S119 depends on them).
- **Verify semantics must mirror `playos_cli` exactly.** Catalog signature = standard
  base64 of 64-byte Ed25519 over canonical JSON with `signature` **omitted** (not `""`);
  unsigned `signature:""` catalog rejected. GPK verify order = structure → header/
  schema/compat (`api_version` ≤ runtime API, architecture) → signature (raw 64 bytes over
  bytes before trailing `sig_len`) → per-file size/SHA-256 → Merkle → `manifest.json` blob
  equals canonical JSON of `installed_manifest` and `id == app_id`; reject unsafe/absolute/
  `..`/backslash/control/duplicate paths before any write; extract only under
  `/data/games/<app_id>.new/`, executable `0755`; `.new` → rename-swap `.old` → rollback.
  Map host errors to Part XII §6 names exactly (`package_signature_invalid` etc).
- **Canonical JSON in C (no cJSON dependency):** implement a bounded self-contained JSON
  parser + canonical serializer in `playos_verify` (sorted keys recursively, compact
  `,`/`:`, UTF-8, no trailing newline, no HTML escaping; integers/strings/bools/null/
  arrays/objects; reject duplicate keys/invalid UTF-8/oversize) and test against Python
  `playos_cli.package.canonical_json` golden vectors. Header max 16 MiB (S93), catalog cap
  e.g. 4 MiB, manifest cap 64 KiB; reject malformed/extra fields per schema.
- **Crypto source duplication is explicit:** copy Ed25519 verify + SHA-512 + SHA-256/HMAC
  into `playos-runtime` (`src/verify_crypto.c` + internal header, renamed symbols) because
  `playos-init` keeps its manifest-warning crypto unchanged; tests must assert known
  vectors + the embedded dev pubkey equals `game_key.h`; a future ADR can unify them.
  Do not link init's object files or change `playos-init/src/security/*` in S24.
- **`/data` paths and host tests.** `playos-init` currently hardcodes `/data`. The worker
  and trusted libplayos API accept `--data-dir`/`PLAYOS_STORE_DATA_DIR` (default `/data`)
  and `PLAYOS_STORE_WORKER` (default `/usr/bin/playos-store-worker`) for host tests;
  production leaves them unset. Tests must not write `/data` (use `mkdtemp`).
  `playos-init` seed/dirs code can be unit-tested via a small helper or root-mocked path.
- **Live store currently has 0 items.** T10 must first publish a device-test package on
  `store.playos.dev` (publisher token from existing `playos-publisher`/VPS `.env`; dev
  signing key `playos-refdistro/keys/dev/manifest-key.sec`; `vps-deploy.md` §6). Never
  invent catalog items in production paths; LAN tests use `playos store serve` + local
  fixture store and the dev HTTP override marker (`/data/config/allow-http-store` or
  worker `--allow-http` for tests).
- **S119 API compatibility.** S119's `store_model` expects item name/description/icon/
  version/status and maps Part XII §6 error names from poll events; keep
  `PlayOSStoreItem`/`PlayOSStoreEvent` fields (`type`, `description`, `icon_url`,
  `installed_version`, `error`, `message`) and `playos_store_list_items` exactly as in
  `store-client.md`. Do not require the shell to parse catalog JSON or write `/data`.
- **Free-space/limits and cleanup.** Pre-check free space on `/data` ≥ package size +
  extracted size (header sums) + 64 MiB; stream HTTP to `/data/downloads/<safe>.gpk.tmp`
  then rename; clean partials on error/cancel; TLS verify on, CA bundle `/etc/ssl/certs/
  ca-certificates.crt`; connect/timeout/low-speed bounds; catalog/package size caps; no
  secrets/tokens logged; log `/data/log/store-worker.log` bounded/rotated.
- **Entitlement path/permissions.** `/data/entitlements` root `0700`, records `0600`,
  key `/data/system/store-entitlement.key` `0600`; HMAC over canonical JSON without `mac`;
  on update validate app_id/store_id/grant and rewrite `package_sha256`; missing/corrupt →
  `not_entitled`; uninstall deletes game + entitlement, never saves/cache; launch is not
  gated in v1 free.
- **Packaging/image work is bigger than a hot-swap.** S24 changes `playos-init`,
  `playos-platform-api`, `playos-runtime`, and adds a new binary/package, so T10 needs a
  rebuilt dev image (or dev-v* OTA) on the Ally; S94 hot-swap only covers shell/games.
  Add `playos-store-worker` Config.in + `.mk`, `BR2_PACKAGE_PLAYOS_STORE_WORKER=y` to all
  five defconfigs, stage `libplayos-verify.a`/`verify.h` in `playos-runtime.mk`, and bake
  `/usr/share/playos/stores-default.json`; verify `playos-platform-api.mk` version 0.8.0.
  Keep `worker/` CMake building on host (no Buildroot paths required for host CTest) and
  cross-build for aarch64? (targets are x86_64; Buildroot toolchain). Update CI to build
  the C worker and run its tests (marketplace-verify paths/job or account workflow).
- **Default store seed semantics.** `init` creates `/data/entitlements` (`0700`) and
  `/data/stores` (`0700`) and copies `/usr/share/playos/stores-default.json` →
  `/data/config/stores.json` (`0644`, atomic) only if `stores.json` is missing; missing
  seed is non-fatal; never overwrite user edits/removal. Do not change launch/sandbox or
  add launch entitlement gating.
- **No secrets in logs.** Store seed stays on VPS only; public store key is not secret;
  publisher token/client secret never enters the device or logs. Catalog/package contents
  are public; no account/payment data in v1.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 24 — Marketplace v1 P2: Device Store Client.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-24.md (complete
refreshed contract), store-client.md, marketplace.md (§3/§6 refreshed), package-format.md,
sprints/Sprint-93/117/118/119.md, Sprint-102.md and the repo AGENTS.md files for
playos-runtime, playos-marketplace, playos-platform-api, playos-init, playos-refdistro,
playos-tools, playos-shell (read-only reference).

P1 host tooling is done (Sprint 93) — do NOT reimplement it. Implement P2 per the locked
decisions: (1) playos-runtime `playos-verify` static lib (`include/playos-runtime/verify.h`,
`src/verify.c`, in-tree crypto/JSON, golden fixtures + negative matrix, staged in
playos-runtime.mk); (2) playos-marketplace `worker/` C99 `playos-store-worker`
(CLI/event-fd protocol, catalog fetch/verify/cache, download, verify, atomic install/
rollback, HMAC entitlement, uninstall, tests + CI); (3) playos-platform-api
`playos_store.h`/`src/playos_store.c` trusted-only implementation (list/add/remove sources,
list_items, async spawn/poll, event fields), `playos.h` include, version 0.8.0 / API minor 8,
SDK pkgconfig 0.8.0, tests; (4) playos-init dirs `/data/entitlements` + `/data/stores` and
seed `/data/config/stores.json` from `/usr/share/playos/stores-default.json` when missing
(no launch/sandbox changes, no launch gating); (5) playos-refdistro
`playos-store-worker` package + Config.in + all five defconfigs + baked default store
(`official` / `PlayOS Store` / https://store.playos.dev/api/v1/marketplace/catalog.json /
iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo=) + platform-api version; (6) before T10
publish a device-test package on store.playos.dev; T10 device E2E on the Ally with the
rebuilt dev image (hosted + LAN store, install/update/rollback/uninstall, tamper/offline/
space errors, saves untouched, library visibility; S119 owns UI screenshots). Run host
CTests for runtime/platform-api/worker/init helpers, keep Go/SDK checks green, record
evidence and update Result/pins/memorymap at close-out (T11 is coordinator-owned).
```

---

## Decisions locked

1. **Scope separation:** P1 (`.gpk`/store/publish tooling) is S93 in `playos-tools/sdk/py/
   playos_cli`; this sprint is P2 only (verify lib, worker, `playos_store.h`/trusted
   implementation, init dirs/seed, refdistro packaging/default store, device E2E). No
   shell screens/navigation/downloads UX (S119), no host tooling reimplementation, no
   changes to `playos-shell` except none in S24.
2. **Shared verify library (`playos_verify_*`):** in `playos-runtime` as a new static
   library `playos-verify` (`include/playos-runtime/verify.h`, `src/verify.c`,
   `src/verify_crypto.c` copying Ed25519/SHA-512/SHA-256/HMAC from init with renamed
   symbols; in-tree bounded JSON parser/canonical serializer, no cJSON dependency). It
   implements catalog signature/schema verification, GPK1 structure/header/schema/
   manifest/canonical/Merkle/per-file hash/Ed25519 verification, path safety and error
   mapping to Part XII §6 names, plus HMAC entitlement helpers. Separate from the S102
   `playos_store_*` durable store. Tests use committed S24 fixtures (generated by the
   documented `playos pkg package`/`store` commands with a test/dev key) + negative
   matrix and cross-check Python canonical vectors/dev pubkey.
3. **Worker process (`playos-store-worker`, C99 in `playos-marketplace/worker/`):**
   one request per process, spawned by the trusted libplayos store client in the shell
   (not init); CLI `playos-store-worker [--data-dir DIR] [--allow-http] <command> [args]`
   for `refresh-catalog <store_id>`, `install <store_id> <app_id>`, `update <app_id>`,
   `uninstall <app_id>`. Reads `/data/config/stores.json`; fetches HTTPS via libcurl
   (HTTP only with `/data/config/allow-http-store` or `--allow-http` for LAN/tests);
   verifies catalog with the store public key and writes the verified cache
   `/data/stores/<store_id>/catalog.json` (atomic, root-only dir); downloads to
   `/data/downloads/` with size/free-space checks/TLS; verifies `.gpk` with
   `playos_verify` (dev platform key for alpha) ; extracts to `.new`, swap `.old`,
   rollback on failure; writes HMAC entitlement; logs to `/data/log/store-worker.log`;
   emits line-delimited JSON events on `PLAYOS_STORE_EVENT_FD` (`catalog_ready`,
   `download_progress`, `install_progress`, `complete`, `error` with `store_id`, `app_id`,
   `percent`, `error` code, `message`) and always a terminal event before exit.
4. **Entitlements (v1 free content):** device-local HMAC-SHA256-protected record at
   `/data/entitlements/<app_id>.json` (`v`, `app_id`, `grant:"free"`, `granted_at`,
   `store_id`, `package_sha256`, `mac` over canonical JSON without `mac`) with a 32-byte
   per-device key `/data/system/store-entitlement.key` (0600 root, first-use generation).
   Install/update writes it; update requires a valid record for the app/store and returns
   `not_entitled` otherwise; uninstall deletes game dir + record (saves/cache untouched).
   No platform-key signature (device has no private key). Launch gating is deferred for
   v1 free content — init/game launch path stays unchanged; paid/account entitlements will
   add launch enforcement later. `marketplace.md` §6/store-client.md are updated.
5. **Official store v1:** live `https://store.playos.dev` record baked as
   `/usr/share/playos/stores-default.json` (JSON array):
   `[{"store_id":"official","name":"PlayOS Store","catalog_url":"https://store.playos.dev/api/v1/marketplace/catalog.json","public_key":"iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo="}]`.
   init seeds it into `/data/config/stores.json` only when missing (never overwrite user
   edits/removal). Static stores (`playos store serve` / local publish) and other sources
   remain supported via the API; `stores.json` is a JSON array.
6. **`playos_store.h` (platform-api; shell UI in S119):** implement the Part XII C API
   with the refreshed structs (`PlayOSStoreSource`, `PlayOSStoreItem` incl. type/
   description/icon_url/installed_version, `PlayOSStoreEvent` incl. error code), add
   `playos_store_list_items`, and a concrete trusted-only implementation in
   `src/playos_store.c`: source list/add/remove + list_items read/write `/data/config/
   stores.json`/`/data/stores/<id>/catalog.json` atomically; async commands spawn the
   worker with an event pipe and `playos_store_poll()` drains events (one active request,
   `-EBUSY`). Reject non-root/game callers with `-EACCES`. Include in `playos.h`, bump
   `PLAYOS_API_VERSION_MINOR` to 8 / library `0.8.0` (SONAME unchanged), update
   `playos.pc`, `platform-api.md`, and refdistro version. Host tests use temp
   `PLAYOS_STORE_DATA_DIR` + fake worker `PLAYOS_STORE_WORKER`. S119 consumes this API
   only; no shell changes in S24.
7. **Image/init integration:** `playos-init` adds `/data/entitlements` (`0700`) and
   `/data/stores` (`0700`) dirs and seeds `/data/config/stores.json` from
   `/usr/share/playos/stores-default.json` when missing (atomic; missing seed non-fatal;
   no launch/sandbox changes, no launch entitlement gating, no worker supervision).
   `playos-refdistro` adds `playos-store-worker` (Config.in + `.mk`, local site
   `playos-marketplace/worker`, deps libcurl ca-certificates playos-runtime, install
   `/usr/bin/playos-store-worker`), bakes `/usr/share/playos/stores-default.json`,
   stages `verify.h`/`libplayos-verify.a` in `playos-runtime.mk`, sets
   `PLAYOS_PLATFORM_API_VERSION = 0.8.0`, adds `playos-store-worker` to
   `br2-external/Config.in` and all five defconfigs; dev+prod images; no weakening of
   init/sandbox rules; no new game-side daemon.
8. **Security/limits:** trusted API only; HTTPS required except dev marker/flag; verify
   catalog/signature before using items, verify package signature/hashes/Merkle/manifest
   before install; reject unsafe paths/unknown formats/arch mismatch/api too new/duplicate
   store IDs with Part XII §6 error names; pre-check free space (package + extracted +
   64 MiB); partial downloads/installs never leave `/data/games/<id>` half-installed;
   saves/cache untouched; uninstall removes game dir + entitlement only; no secrets/tokens
   logged; cache/stores/entitlements root-owned with bounded sizes and atomic writes.
9. **Out of scope:** payments/accounts/purchases, ratings/reviews/moderation, delta
   downloads, mDNS discovery, background auto-refresh, theme package type, production
   publisher keys (ADR), hosted service code (S117/S118), shell Store screens (S119),
   launch entitlement enforcement (future paid/account phase).

---

## Design

### Flow and process boundary

```text
Shell Store UI (S119) / test harness (S24)
  │  playos_store_list/add/remove_source, list_items  (sync, root/trusted only)
  │  playos_store_refresh_catalog / install / update / uninstall (async)
  ▼
libplayos platform-api playos_store.c  (rejects non-root/games -EACCES)
  ├─ sources/items: /data/config/stores.json + /data/stores/<id>/catalog.json
  ├─ async: spawn /usr/bin/playos-store-worker --data-dir <dir> <cmd> <args>
  │         pass event pipe fd; track one request; poll() drains JSON lines
  ▼
playos-store-worker (one request per process)
  ├─ read stores.json → HTTPS fetch catalog → playos_verify catalog (store key)
  │    → cache /data/stores/<store_id>/catalog.json → CATALOG_READY
  ├─ install/update: free-space pre-check → HTTPS download to /data/downloads/<id>.gpk
  │    → playos_verify GPK1 (platform key/hashes/Merkle/manifest/paths)
  │    → extract .new → swap .old → rollback on error → entitlement record
  └─ uninstall: remove /data/games/<id> + entitlement (saves kept) → COMPLETE
```

- Catalog/package URLs are ordinary HTTPS URLs from S117/S118 or LAN
  `playos store serve` (`--allow-http`/marker). Worker events are line-delimited JSON on
  `PLAYOS_STORE_EVENT_FD`:
  `{"event":"download_progress","store_id":...,"app_id":...,"percent":42,"error":"","message":""}`
  (events `catalog_ready`, `download_progress`, `install_progress`, `complete`, `error`;
  terminal `complete`/`error` always). libplayos maps them to `PlayOSStoreEvent`.
- Worker writes `/data/stores/<store_id>/catalog.json` and entitlement/cache files
  atomically; errors leave the existing game install untouched.

### Storage and records

| Path | Owner/mode | Purpose |
|---|---|---|
| `/usr/share/playos/stores-default.json` | root 0644 | baked official source array |
| `/data/config/stores.json` | root 0600/0644 | sources array; seeded if missing |
| `/data/stores/<store_id>/catalog.json` | root 0600 (dir 0700) | verified catalog cache |
| `/data/downloads/` | root | staged `.gpk` (temp+rename; already created by init) |
| `/data/games/<app_id>/` | existing | installed content (`playos-init` launch unchanged) |
| `/data/entitlements/<app_id>.json` | root 0600 (dir 0700) | HMAC entitlement record |
| `/data/system/store-entitlement.key` | root 0600 | per-device 32-byte HMAC key |
| `/data/log/store-worker.log` | root | bounded worker log |

- `stores.json` is a JSON array of `{"store_id","name","catalog_url","public_key"}`;
  default seed is the exact official record from Decision 5; invalid/duplicate entries
  are rejected on add/list; add/remove writes atomically and preserves user edits.
- Entitlement record/HMAC/key format is Decision 4 and `marketplace.md` §6.

### Verify/worker details (implementation notes)

- Mirror `playos-tools/sdk/py/playos_cli/{package,store}.py` behavior exactly: GPK1 layout
  (magic `GPK1`, canonical header JSON, file blobs sorted by path, per-file SHA-256,
  Merkle leaves `SHA256(path || 0x00 || blob)`, raw Ed25519 signature over bytes before
  trailing `sig_len`), header schema bounds (`HEADER_MAX 16 MiB`), catalog canonical JSON
  signature (omit `signature` key, standard base64 64-byte sig), `signature:""` invalid,
  manifest canonical blob equality + id checks, unsafe path rejection, `min_api` check
  against `PLAYOS_API_VERSION` (1), architecture check against compile-time x86_64 (or
  device profile target) -> `arch_mismatch`, `type` filter `game` v1 (unknown types
  hidden/unsupported), installed version derived from `/data/games/<id>/manifest.json`.
- Worker errors map to `store-client.md` §6 names: host `unsupported_format` →
  `package_unsupported_format`, `invalid_signature` → `package_signature_invalid`,
  `size_mismatch`/`hash_mismatch`/`bad_merkle` → `package_hash_mismatch`, `api_too_new`,
  `arch_mismatch`, catalog fetch/TLS → `catalog_fetch_failed`, catalog signature/schema →
  `catalog_signature_invalid`, space → `insufficient_space`, entitlement → `not_entitled`,
  extract/swap → `install_failed`.
- Free-space check: package size (catalog) + sum of header file sizes + 64 MiB; skip/
  clean partial files on error; clean `.new`/temp; rollback `.old` on swap failure; do
  not delete `.old` until success; do not touch saves/cache; preserve existing game dir on
  failure.
- `playos_store_list_items` returns verified cache items (catalog fields + description/
  icon) and installed status/version; missing cache → `-ENOENT`/empty; parse bounded.
- Host test seams: `PLAYOS_STORE_DATA_DIR` (default `/data`), `PLAYOS_STORE_WORKER`
  (default `/usr/bin/playos-store-worker`), worker `--data-dir`/`--allow-http`, plus
  fake worker/tests; production defaults unaffected.
- C99/musl; no C11 atomics/VLAs; `-Wall -Wextra`; no new warnings; no secrets logged;
  no new dependencies beyond libcurl/ca-certificates already in images; keep
  `playos-marketplace` Go tests/CI green and add C worker host tests/CI.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-runtime` | New `playos-verify` static lib: `include/playos-runtime/verify.h`, `src/verify.c`, `src/verify_crypto.c` (Ed25519/SHA-512/SHA-256/HMAC copied/renamed from init; in-tree bounded canonical JSON parser/serializer), GPK1/catalog/entitlement/error mapping, bounds/path safety; CMake target/install; `playos-runtime.mk` stages `verify.h` + `libplayos-verify.a`; host CTest golden fixtures + negative matrix; AGENTS update. |
| `playos-marketplace` | `worker/` C99 `playos-store-worker` (CMake, CLI/event-fd protocol, catalog fetch/verify/cache, download, verify, atomic install/rollback, HMAC entitlement, uninstall, tests with fake HTTP/store fixtures); `AGENTS.md`/README; CI workflow paths/job for `worker/**`; keep S117 Go service untouched. |
| `playos-platform-api` | `include/playos/playos_store.h` (refreshed structs + `playos_store_list_items`), `src/playos_store.c` trusted-only implementation (sources/list/items, worker spawn/event poll, test seams, `-EACCES` non-root), include in `playos.h`, CMake source, version **0.8.0** / `PLAYOS_API_VERSION_MINOR 8`, `tests/test_store.c` + CMake, AGENTS/README. |
| `playos-init` | `mount.c`: add `/data/entitlements` (0700) + `/data/stores` (0700) dirs and seed `/data/config/stores.json` from `/usr/share/playos/stores-default.json` when missing (atomic, non-fatal if absent, never overwrite); host test for seed helper if feasible; **no** launch/sandbox/supervision changes. |
| `playos-refdistro` | New `br2-external/package/playos-store-worker/{Config.in,playos-store-worker.mk}` (local site `playos-marketplace/worker`, deps libcurl ca-certificates playos-runtime, install `/usr/bin/playos-store-worker`, bake `/usr/share/playos/stores-default.json`), source in `br2-external/Config.in`, add `BR2_PACKAGE_PLAYOS_STORE_WORKER=y` to all five defconfigs, `playos-runtime.mk` verify staging, `playos-platform-api.mk` `VERSION=0.8.0`; image checks in CI/tests. |
| `playos-tools` | `sdk/pkgconfig/playos.pc` Version `0.8.0`; doc note in `docs/sdk.md`/`AGENTS.md` if needed (no CLI behavior change). |
| `playos-spec` | Already refreshed 2026-12-27: `marketplace.md` §3/§6, `store-client.md` §2/§3/§5/§6, `post-mvp.md`; T7/T9 update `platform-api.md` (5.11 + minor 8/0.8.0), `playos-init-spec.md`/store dirs, `Result`, sprint status/roadmap. |
| `playos-memorymap` | Close-out: STATUS/MODULES/pins, parked checks, device evidence references. |
| `playos-shell` | **No change in S24** — S119 owns Store screens/navigation/downloads UX and calls this API. |

No changes to `playos-compositor`, `playos-samples`, `playos-cloud`, or the game sandbox.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S24-T1 | Contract refresh: `store-client.md` (worker spawn/event protocol, API fields/list_items, stores.json array, entitlement/HMAC, storage), `marketplace.md` §3/§6, `post-mvp.md`; S118 store key/URL recorded | `playos-spec` | done (spec refresh 2026-12-27) |
| S24-T2 | Shared verify lib `playos_verify_*` (`playos-verify` static lib): crypto copy/renamed symbols, in-tree canonical JSON parser/serializer, GPK1 structure/header/schema/manifest/Merkle/hash/signature verifier, catalog verify, path safety, HMAC entitlement helper, Part XII error mapping; host CTest with generated/committed fixtures + negative matrix; CMake/install/AGENTS | `playos-runtime` | done (2026-12-27, `ecd53c77`: `verify.h`/`verify.c` + crypto copy + JSON DOM/canonical + fixtures + `test-verify`; CTest 7/7) |
| S24-T3 | `pkg package` deterministic `.gpk` builder | `playos-tools` | done via Sprint 93 (`sdk/py/playos_cli/package.py`, tests) |
| S24-T4 | `pkg verify/inspect` + `store keygen/init/add/sign-catalog/serve` + `extract_package` | `playos-tools` | done via Sprint 93 (`store.py`/`package.py`) |
| S24-T5 | CI determinism + negative verify matrix (host tooling) | `playos-tools` | done via Sprint 93 (`sdk-verify` + `test_playos_pkg.py`) |
| S24-T6 | `playos-store-worker` (`marketplace/worker/`): CLI/event-fd protocol, catalog fetch/verify/cache, HTTPS download/free-space/limits, GPK verify/extract/swap/rollback, HMAC entitlement, uninstall, log/error mapping; unit/host tests with fake store/HTTP + fixtures; CI job; AGENTS | `playos-marketplace` | done (2026-12-27, `16bf22cf`: `worker/` C99 CMake worker, `test-worker` HTTP fake store, CI `worker-verify` job; CTest 1/1) |
| S24-T7 | `playos_store.h` public API + trusted implementation (`playos_store.c`): source list/add/remove atomic JSON, `list_items` from cache/installed manifests, async worker spawn + event-fd poll, `-EACCES` non-root, test seams; include in `playos.h`, CMake; version 0.8.0 / `PLAYOS_API_VERSION_MINOR 8`; `tests/test_store.c`; update `playos.pc`/`platform-api.md`/refdistro platform-api version (0.8.0) | `playos-platform-api`, `playos-tools`, `playos-refdistro`, `playos-spec` | done (2026-12-27, `a997d57d`: `playos_store.h`/`playos_store.c` + `playos_store_json.c`, 0.8.0/minor 8, `test_store`; tools `4b7a5150`; CTest 10/10) |
| S24-T8 | Shell Store screens/navigation/downloads UX + library entry | `playos-shell` | moved to Sprint 119 (separate shell sprint) |
| S24-T9 | Default official store record + image integration: baked `/usr/share/playos/stores-default.json` (exact official record), `playos-init` `/data/entitlements` + `/data/stores` dirs + seed `stores.json` only when missing (no launch changes), `playos-store-worker` package + Config.in + all five defconfigs, `playos-runtime.mk` verify staging, CI/image assertions; build host + dev image | `playos-refdistro`, `playos-init` | done (2026-12-27, `playos-init` `258fbfce` + refdistro pin/build commits: dirs/seed, `playos-store-worker` package + Config.in + all 5 defconfigs, baked default store, runtime verify staging; init CTest 18/18; dev 0.3.43 + prod image built) |
| S24-T10 | Device E2E on the Ally: **first publish a device-test package to `store.playos.dev`** (`playos publish` with publisher token; record app/version/sha256), rebuild/OTA a dev image (init/worker/API changes), then via API/test harness (or S119 UI if landed) list official + LAN store, install/update/rollback/uninstall, tamper catalog/package rejection by error name, offline/space errors, saves untouched, library visibility, entitlement update check; record evidence/hashes | all (Ally) | done (2026-12-27: official `store.playos.dev` + LAN E2E on 0.3.42/0.3.43; published `com.playos.s24-devtest` 1.0.0/1.1.0/1.2.0; see Result) |
| S24-T11 | Close-out: Result write-up (verify/worker/API commits, tests, LAN + hosted evidence, tamper/update/rollback/uninstall, store public key/URL, parked checks), pins, roadmap/SUMMARY/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done (2026-12-27; Result below, pins updated) |

---

## Acceptance Criteria (exit)

1. P2 verify/worker unit tests pass on host CTest: a catalog signed by the store key and
   `.gpk` fixtures from S93/S24 verify; tampered catalog/signature, wrong store key, bad
   package signature, bad SHA-256/Merkle/manifest/canonical bytes, `..`/absolute/duplicate
   paths, `api_version` too new, arch mismatch and malformed/oversize JSON are rejected
   with the Part XII §6 error names before any write outside `/data/downloads/`; Python
   `playos pkg verify`/`store verify` cross-checks agree; no cJSON/extra runtime deps.
2. `playos_store.h` builds/links in libplayos 0.8.0 (`PLAYOS_API_VERSION_MINOR 8`):
   source list/add/remove + `playos_store_list_items` operate on the array
   `/data/config/stores.json`/verified cache atomically, validate inputs, reject
   non-root/game callers with `-EACCES`, and async requests spawn the worker with events
   delivered through `playos_store_poll()` (one active request, `-EBUSY`); host API tests
   with temp data dir/fake worker pass; S119 can consume the refreshed fields/events.
3. On the Ally (rebuilt dev image; API/test harness or S119 UI if landed):
   the official hosted store (`https://store.playos.dev`, S118 live key) and a LAN store
   (`playos store serve`) expose catalog items; installing a device-test package downloads
   a byte-identical `.gpk` + verifies it, updates to a new version, rolls back on a
   simulated failure, and uninstalls — saves/cache untouched, no `.new`/stale half-install
   left behind; tampered `.gpk`/catalog rejected by name with `/data/games/<id>` unchanged
   and no writes outside `/data/downloads/`; offline/insufficient-space errors mapped.
4. The default official store record is baked and seeded into `/data/config/stores.json`
   only when missing (no overwrite of user edits/removal); `playos-init` creates
   `/data/entitlements` + `/data/stores`; worker package is present on dev+prod images
   (all target defconfigs), `/usr/share/playos/stores-default.json` matches the live key/
   URL; offline `/data/games/<id>` drop-in launch path is unchanged (regression).
5. Entitlements: install writes a valid HMAC record; update rejects missing/corrupt
   entitlement with `not_entitled`; uninstall removes game dir + record only; key/records
   are root 0600/0700; no launch gating change for v1 free content; no secrets/tokens in
   logs/state; worker log bounded.
6. Result records commands, commits/pins, test counts, device evidence (worker/API logs/
   JSON; S119 carries UI screenshots), hosted + LAN catalog/store-key/hash verification,
   the published device-test package sha256/version, and parked checks; SUMMARY/roadmap/
   STATUS and `platform-api.md`/`playos-init-spec.md` updated.

---

## Test Strategy

- **Host/C (`ctest`):** `playos-runtime` `playos-verify` tests (Ed25519/SHA/Merkle/
  canonical JSON/GPK1/catalog/entitlement fixtures from S93/Python cross-checks, full
  negative matrix, bounds/path traversal, duplicate keys, oversize headers); worker C
  tests with fake HTTP store (`--allow-http`, local server/fixtures) for catalog/download/
  verify/extract/swap/rollback/entitlement/uninstall/error mapping; `playos-platform-api`
  `test_store` with temp data dir/fake worker (source CRUD/atomicity, list_items, spawn/
  poll events, busy/EACCES); `playos-init` seed helper test if feasible; build worker host
  target; zero warnings, C99/musl.
- **Host/CLI/CI:** existing `playos-tools` tests/checker unchanged; use `playos pkg`/
  `store` to generate fixtures and cross-check catalogs/packages; `go test ./...` in
  `playos-marketplace` remains green; add C worker CI job/paths; `playos-refdistro`
  package build/rootfs assertions (dev/prod: `/usr/bin/playos-store-worker`,
  `/usr/share/playos/stores-default.json`, platform-api 0.8.0).
- **LAN loop:** `playos store serve` on workstation + device HTTP dev override — fastest
  worker/API iteration without internet.
- **Official hosted loop (S118 live):** publish a device-test package to
  `https://store.playos.dev` via the publisher token first (record app/version/sha256);
  fetch store metadata/catalog, install/update over Wi-Fi on the Ally using the real
  store public key `iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo=`.
- **Device evidence (ROG Ally):** rebuilt dev image (or dev-v* OTA); worker/API logs/JSON
  for each Part XII §6 error name, tamper/offline/space tests, update/rollback/uninstall,
  saves untouched, library visibility, entitlement update check, default seed
  persistence/user-edit preservation; production image check for worker/default
  config/dirs; UI screenshots belong to Sprint 119.
- **Unverified/parked:** real paid/account launch gating (future), hardware destructive
  tests, S119 visual E2E (its T8), production signing keys, multi-store discovery;
  record explicitly if any device check cannot run.

---

## Risks

| Risk | Mitigation |
|---|---|
| Verify lib/worker diverges from S93 host verifier | Mirror `package.py`/`store.py` semantics; shared `playos_verify`; golden fixtures + negative matrix cross-checked with `playos pkg`/`store verify`; in-tree canonical JSON tested against Python |
| Worker/API lifecycle bugs (zombies, lost events, blocking shell) | One active request, event-fd JSON lines + terminal event, `waitpid`/nonblocking poll, timeouts, host tests with fake worker/store; no shell network/disk |
| Trusted API privilege boundary | `geteuid()==0` gate (`-EACCES` for games), root-only dirs/key, no worker spawn from games, no `/run/playos` in shell; tests |
| Name/symbol collision with S102 `playos_store_*` durable store | Separate `playos-verify` module/files; public API in platform-api only; link/symbol checks |
| Hosted store has 0 items / no test package | T10 first publishes a device-test package via publisher token and records sha256/app/version; LAN store fixtures cover local testing |
| Path traversal / malicious package/catalog | Parse/verify before any write; reject unsafe paths/duplicates/failed manifest canonical; extract confined to `.new`, atomic swap/rollback; sandbox unchanged |
| Large downloads/disk pressure on Ally | libcurl streaming/timeouts/low-speed bounds, free-space pre-check, clean partials, package/catalog caps; test insufficient space |
| Entitlement spec mismatch | Updated marketplace.md §6/store-client.md: HMAC device-local, update check only, launch gating deferred; tests for missing/corrupt/update/uninstall |
| API/version drift breaks S119/SDK/refdistro | Lock refreshed structs/events + `list_items` in store-client.md; bump platform-api 0.8.0/minor 8 and update `playos.pc`/refdistro mk/docs/tests |
| Image changes larger than hot-swap / Ally offline | T9 builds dev image and asserts rootfs contents; T10 uses rebuilt dev image or dev-v* OTA; S119 UI E2E gated on same image; record parked if device unavailable |
| Buildroot staging/worker link failures | Explicit `playos-runtime.mk` staging of `verify.h`/`libplayos-verify.a`; worker `.mk` deps; host + cross build checks; follow update-fetch/account package patterns |
| Host test env leaks into production | `PLAYOS_STORE_DATA_DIR`/`PLAYOS_STORE_WORKER`/`--allow-http` only test/dev overrides; production defaults `/data` + `/usr/bin/playos-store-worker`; no secrets logged |

---

## Result

**Closed:** 2026-12-27.

### Commits / pins

- `playos-runtime` `ecd53c77` — `libplayos-verify` (`verify.h`, `verify.c`, `verify_crypto.h`,
  `verify_sha256.c`/`verify_sha512.c`/`verify_ed25519.c`, fixtures, `test-verify`).
- `playos-marketplace` `16bf22cf` — C99 `worker/` (`playos-store-worker`, HTTP transport,
  fixtures, `test-worker`, CI `worker-verify`, README/AGENTS; highest-version item
  selection for hosted multi-version catalogs).
- `playos-platform-api` `a997d57d` — `playos_store.h` + `playos_store.c` +
  `playos_store_json.c`, version **0.8.0 / `PLAYOS_API_VERSION_MINOR 8`**, `test_store`,
  trusted-only `-EACCES` gate, atomic `stores.json`/catalog reads, async worker spawn/poll,
  multi-version catalog collapse in `list_items`.
- `playos-tools` `4b7a5150` — `playos.pc` 0.8.0.
- `playos-init` `258fbfce` — `/data/entitlements` + `/data/stores` (0700), create-only
  default store seed helper (`store_seed.c`, `/usr/share/playos/stores-default.json` →
  `/data/config/stores.json` only when missing), `test_store_seed`.
- `playos-refdistro` — `playos-store-worker` package (`.mk`/`Config.in`, deps libcurl +
  ca-certificates + playos-runtime), baked `/usr/share/playos/stores-default.json`,
  `BR2_PACKAGE_PLAYOS_STORE_WORKER=y` in all five defconfigs, runtime verify staging,
  platform-api 0.8.0, marketplace pin + `make setup` clone, `PLAYOS_LOCAL_PACKAGES`
  include; spec pin updated in the close-out commit.
- `playos-spec` — S24 contract refresh `1c5a042` (readiness), `2d68b36` (platform-api §5.11
  + init `/data` dirs) and this close-out (`platform-api.md`, sprint Result/roadmap).

### Host test evidence

- `playos-runtime`: CTest **7/7** (new `verify`: 4 canonical vectors, invalid JSON matrix,
  valid fixture, 14 negative GPK fixtures + runtime tamper/key cases, extraction modes,
  catalog valid + 5 negatives + wrong key/store-id, entitlement vectors/HMAC/tamper,
  base64/path/timestamp). Zero warnings.
- `playos-marketplace/worker`: CTest **1/1** (`test-worker` with a local HTTP server:
  refresh, HTTP enforcement + marker, install/update/rollback via `PLAYOS_STORE_FAULT_TEST`,
  uninstall/saves, tampered package, bad-hash package, insufficient space, catalog bad
  signature, offline fetch, update `not_entitled`, unknown store, multi-version selects
  highest). Go service untouched; CI adds `worker-verify`.
- `playos-platform-api` (stub): CTest **10/10** (new `test_store`: non-root `-EACCES`
  gate, source CRUD/validation/atomic JSON/public-key normalization, `list_items` with
  installed/update states, duplicate-version collapse, fake-worker spawn/poll events,
  busy `-EBUSY`, terminal error synthesis). Zero warnings.
- `playos-init`: CTest **18/18** (new `store_seed`: create/never-overwrite/missing-seed).
- Buildroot: `output/ally` packages (`playos-runtime`, `playos-platform-api`, `playos-init`,
  `playos-store-worker`) built and staged; dev image `0.3.42`/`0.3.43` and production
  image built with `/usr/bin/playos-store-worker`, `/usr/share/playos/stores-default.json`
  and `libplayos.so.0.8.0`.

### Device evidence (ROG Ally, dev 0.3.42 → 0.3.43)

- OTA: v3 rootfs+boot bundles applied to slot a (`0.3.42` spec `2d68b36`, `0.3.43` with
  multi-version fix); init created `/data/entitlements` + `/data/stores` (`0700`), seeded
  `/data/config/stores.json` with the exact official record; `/usr/bin/playos-store-worker`
  and `/usr/share/playos/stores-default.json` present; shell remained healthy.
- Official hosted store (`https://store.playos.dev`, key
  `iowa/PpxkcHy9mxvqGNwrDw4ca5Wix7wTx24vnLsyqo=`): `refresh-catalog` verified the live
  catalog over TLS and cached it; `list-items` visible via the API probe.
  Published device-test packages: `com.playos.s24-devtest` **1.0.0** sha256
  `44d3404a503a0530e75f4ca97c0cefd7bb6ebd9a4599a1a44c44e9d34df5299b` (1395 B),
  **1.1.0** sha256 `feeaa20adb032ad441eda2c0c15365cbb1629e39a9da7a9c012edb12eda9d363`
  (1405 B), **1.2.0** (static musl ELF) sha256
  `75549664efcc5ce55a315498cc2fa61abc72e596284ba1df90bef86a9a476a27` (14660 B).
  Install 1.0.0 → catalog/download/install events → manifest 1.0.0, `bin/game` 0755,
  entitlement record 0600 with sha `44d3404a…`, key 32 B 0600, downloads empty.
  After 1.1.0/1.2.0 were published, `list-items` collapsed the multi-version catalog to
  the highest version with `installed=2`/`installed_version=1.0.0`; `update` selected
  1.1.0 then 1.2.0, kept `.old` (1.0.0/1.1.0), rewrote the entitlement sha, preserved
  saves; the 1.2.0 ELF launched via init (`spawned PID 674`, exit code 0, log line
  `PlayOS S24 store test v1.2`). `update` on a game without an entitlement returned
  `not_entitled`; `uninstall` removed game + entitlement, kept saves.
- LAN store (`playos store serve`-style fixture server at `http://192.168.0.147:18080`,
  dev `allow-http-store` marker): `add-source`/`list-sources` OK; refresh/install
  `com.playos.s24-lan` 1.0.0 OK; bad-signature catalog rejected `catalog_signature_invalid`
  with cache/install intact; tampered `.gpk` rejected `package_signature_invalid` with
  `/data/games/<id>` unchanged and `/data/downloads` clean; `PLAYOS_STORE_FAULT_TEST=swap`
  rejected `install_failed` and left 1.0.0/no `.new`/entitlement unchanged; clean update
  to 1.1.0 + `.old` kept + entitlement sha updated; huge-size item rejected
  `insufficient_space`; missing catalog rejected `catalog_fetch_failed`; uninstall kept
  saves; `remove-source` removed the LAN source; marker removed.
- Worker log `/data/log/store-worker.log` bounded and free of secrets/tokens.

### Parked / not verified

- Device non-root `-EACCES` probe was not run (host `test_store` runs the non-root
  assertions); EACCES/uid-1001 sandbox enforcement remains covered by host tests.
- QEMU, Intel and emulator image builds were not run for this sprint (all five defconfigs
  enable `BR2_PACKAGE_PLAYOS_STORE_WORKER=y`; Ally dev + production images built).
- Real rollback of an app at boot / forced-remote uninstall and paid/account launch gating
  are future phases (v1 free-content launch gating deferred as specified); rollback was
  exercised via the test-only swap-failure seam.
- S119 Store UI screens/E2E remain Sprint 119 (API/worker are ready).
- SMTP/password-reset/social IdP items remain unrelated operator-gated backlog.
