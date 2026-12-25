# Sprint 112 — PlayOS SDK Cloud Services Integration (Leaderboards, Achievements, Offline Queue)

**Goal:** Upgrade `libplayos` and the PlayOS SDK so games can use the P4/P5 cloud services
without seeing credentials or raw endpoints: additive `playos_cloud.h` API, ticket and
cloud-base plumbing through the trusted account daemon, local-first offline queues, a
sample/starter integration, manifest schema support for board/achievement definitions,
and SDK documentation/validation.

**Primary outcome:** a PlayOS game built with the SDK can declare leaderboards and
achievements in `manifest.json`, compile against `playos_cloud.h`, submit a score,
unlock/progress a trophy and read leaderboard/trophy data through `libplayos` — returning
local-first results when offline or unlinked — and the same header supports trusted
shell reads. Host tests, sample builds, template validation and the manifest schema all
pass; no image/Buildroot change is required.

**Status:** 🟢 Done (2026-12-25) — implemented and host-verified; live-device round trip parked.

**Sequencing:** Requires S110 (leaderboards API) and S111 (achievements API) plus S25
(account ticket transport) and S102 (durable store patterns); `playos-cloud` daemon
changes are additive. Gates S113 (shell UI consumes the trusted API/local cache) and
future game integrations. Touches `playos-platform-api`, `playos-tools`, `playos-cloud`
(account daemon/accountd optional additive reply), `playos-samples`, `playos-spec`
(schema/platform-api), `playos-refdistro` pins. Independent of image/Buildroot work.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-platform-api playos-cloud playos-tools playos-samples playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: [Part XV-A](../cloud-services.md) §5, [Sprint-110](Sprint-110.md),
[Sprint-111](Sprint-111.md), [Sprint-25](Sprint-25.md), `playos-platform-api/AGENTS.md`,
`include/playos/playos_account.h`, `src/playos_account.c`, `playos-cloud/daemon/` (C99
`playos-account`), `playos-cloud/docs/account-selfhost.md`, `playos-tools/AGENTS.md`,
`playos-tools/sdk/scripts/{build-device,build-desktop,build-emulator,validate-templates}.sh`,
`playos-spec/schemas/game-manifest-v1.json`, and the shell store contract (S102).

### State of the world (condensed — still authoritative)

- **`libplayos` account API exists:** `playos_account.h` provides
  `playos_account_supported()` and `playos_account_ticket(service, ticket_out, len)` over
  the inherited `PLAYOS_ACCOUNT_FD`; link/register calls go through
  `/run/playos/account.sock`. Games are sandboxed: Landlock allows only their own
  `saves/` and `cache/` directories (no `/data/config`, no account dirs, no sockets
  except the inherited fd).
- **Ticket transport:** the trusted `playos-account` daemon (C99 musl, `playos-cloud/daemon/`)
  derives `title` and profile from the game binding, mints/verifies tickets via accountd
  JWKS, caches by `(profile, account, game, service)`, and returns `{ticket, expires_in}`
  over the fd. The daemon knows the configured universe base URL (`universe-url`).
- **Cloud stack:** `accountd` serves `/api/v1/{account,tickets,accounts,.well-known/jwks.json}`;
  S110/S111 add `/api/v1/leaderboards/*` and `/api/v1/achievements/*` behind the same
  origin (`https://auth.playos.dev` on the live VPS). Game tickets are Ed25519 JWTs with
  `aud=leaderboards` or `aud=achievements`.
- **Durable store:** `libplayos-store` (S102) provides checksummed/atomic files on host
  and device, but game processes cannot write `/data/config`; game-owned local cloud state
  must live under the game's writable `saves/` directory (e.g.
  `playos_storage_get_saves_path() + "/.playos/cloud/"`).
- **SDK generation:** `playos-tools/sdk/` generated payload is from
  `playos-refdistro/scripts/export-sdk.sh`; committed scaffolding is under `sdk/{cmake,
  pkgconfig,scripts,templates,docs?}`. `playos-tools/sdk/scripts/build-device.sh`,
  `build-desktop.sh`, `build-emulator.sh`, `validate-templates.sh` are the build/validation
  entry points. Templates include SDL3 (`templates/sdl3-game`).
- **Manifest schema:** `playos-spec/schemas/game-manifest-v1.json` validates
  `manifest.json`; it has no `leaderboards`/`achievements` arrays yet. `playos-samples`
  has 15 samples including `sdk-reference`.
- **No cloud client exists yet:** games cannot call S110/S111; S112 implements it.

### Gotchas that will cost hours

- **Never accept `title` from game input.** Game-facing functions derive `title` from the
  daemon's game binding; only trusted shell functions (peer-checked account.sock) accept
  an explicit title.
- **A game cannot read `/data/config/universe-url`.** The daemon must supply the trusted
  cloud base URL to `libplayos` (additive field on the ticket reply or a small info
  request); do not read config files from the sandbox or hardcode `auth.playos.dev`.
- **No `malloc`/blocking in launch hot path.** All cloud calls are explicit game/shell
  calls with bounded timeouts (ticket/write ≤ 2 s, read ≤ 5 s); local state is written
  first and returned immediately when offline/unlinked. Never make launch wait for cloud.
- **Local files live in the game's saves directory** (`.playos/cloud/leaderboards.json`,
  `.playos/cloud/achievements.json`) and must use atomic writes (temp+fsync+rename);
  Landlock denies `/data/config` and other games' saves. Shell reads the same files as
  trusted root for offline trophy/leaderboard display.
- **Ticket caching / offline semantics are in the daemon:** do not mint tickets or cache
  refresh tokens in `libplayos`; a ticket failure must leave the local queue intact and
  return a typed negative errno (e.g. `-ENOTCONN`/`-EAGAIN`) without crashing.
- **A missing manifest definition is a local error**, not a crash; games can still run
  and local bests/unlocks still record. Unknown server definitions return 404 and are
  surfaced as `-ENOENT` or JSON error, never retried in a loop.
- **ABI:** all new libplayos symbols are additive (new header, minor version bump); do
  not change existing `playos_account_*` signatures or remove symbols.
- **Generated SDK files are gitignored:** edit committed scaffolding in
  `playos-tools/sdk/` and local package sources, not generated payload directories.
- **Keep stubs working:** `playos-platform-api` is built with `PLAYOS_BACKEND=stub` in
  CI/host; all new functions need stub behavior (local-only/`-ENOTSUP`) and tests.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 112 — PlayOS SDK Cloud Services Integration.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-112.md and
playos-spec/src/cloud-services.md §5, then Sprint-110.md, Sprint-111.md, Sprint-25.md,
playos-platform-api/AGENTS.md, include/playos/playos_account.h, src/playos_account.c,
playos-cloud/daemon/, playos-cloud/docs/account-selfhost.md, playos-tools/AGENTS.md,
sdk/scripts, schemas/game-manifest-v1.json and the S102 store contract.

WORK ISOLATED: implement in playos-platform-api, playos-tools, playos-samples and the
account daemon in playos-cloud; playos-spec schema/platform-api docs as specified. The
close-out task S112-T8 is coordinator-owned — do NOT do it.

DELIVERABLE: additive playos_cloud.h + implementation/stub + tests; account daemon trusted
base-URL and trusted shell ticket path; local-first offline queue files in the game saves
directory; manifest schema/validators for leaderboards+achievements; a cloud-demo sample
and SDK template/docs updates; host/CTest, stub builds, SDK sample builds and
validate-templates green; live API test against S110/S111 recorded.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-platform-api status -sb && git -C playos-platform-api log --oneline -3,
then read the files above. Commit per repo/task. Run platform-api tests (stub), daemon
CTest, SDK sample builds and manifest validation before finishing.
```

---

## Decisions locked

1. **New header `playos_cloud.h` (additive):** game-facing calls derive title from the
   game binding: `playos_cloud_supported()`, `playos_leaderboard_submit(board, score,
   json_out, len)`, `playos_leaderboard_get(board, limit, around_me, json_out, len)`,
   `playos_achievement_unlock(id)`, `playos_achievement_progress(id, value)`,
   `playos_achievement_list(json_out, len)`. Exact naming follows platform-api style;
   signatures documented in `platform-api.md` in the same change.
2. **Trusted shell surface:** over `/run/playos/account.sock` (peer gid/root checked),
   `libplayos` can request a service ticket for an explicit `(service, title)` and perform
   bounded cloud reads; shell never receives refresh tokens or Keycloak credentials.
3. **Cloud base URL from daemon:** the account daemon supplies the trusted universe base
   URL to `libplayos` (ticket reply additive field or info request) derived from
   `universe-url`; no hardcoded origin in games/SDK samples; tests use a mock/local origin.
4. **Local-first files under saves:** `<saves_path>/.playos/cloud/leaderboards.json` and
   `achievements.json` store local bests, unlock/progress state and pending events using
   atomic writes. Local success returns 0 even offline/unlinked; sync happens on the next
   online call, merging server results with monotonic rules.
5. **Bounded calls & errors:** ticket/write timeouts ≤ 2 s, read ≤ 5 s; negative errno
   style (`-ENOTCONN`, `-EAGAIN`, `-ENOENT`, `-EINVAL`, `-ENOTSUP`); `-ENOTSUP` in stub
   backend; cloud failures never panic or block game launch; JSON out buffers are
   caller-owned/freeable or documented, no leaks.
6. **Manifest extension:** `game-manifest-v1.json` adds optional `leaderboards` and
   `achievements` arrays (limits/fields per Part XV-A §3.1/§4.1); SDK manifest
   validation rejects invalid IDs/duplicates and `validate-templates.sh` covers examples.
7. **Sample and docs:** add `playos-samples/cloud-demo` (leaderboard + achievement demo
   with manifest definitions and local fallback) and SDK docs/cookbook + starter
   manifest examples; update `playos-tools/docs/sdk.md`; templates remain buildable.
8. **Daemon changes are additive:** extend `playos-account` ticket reply / trusted socket
   commands without breaking S25/S101 flows; update docs and daemon tests; no secrets in
   logs/files; ABI minor version bump in `playos-platform-api`.

---

## Design

### API behavior (Part XV-A §5)

- `playos_leaderboard_submit`: validates board slug/finite score, writes/updates local
  best using the game's manifest definition (order higher/lower if available; else
  submits as-is to server), marks pending, attempts online submit with a `leaderboards`
  ticket; success returns server JSON and clears pending; failure leaves local best and
  returns JSON/local status with a non-fatal result.
- `playos_leaderboard_get`: merges local best with server top-N/me when online; offline
  returns cached/local JSON with a `cached/offline` marker; never fails hard.
- `playos_achievement_unlock` / `progress`: update local `achievements.json` monotonically
  first, queue pending events, attempt online sync with `achievements` ticket; repeated
  unlock is local no-op; server idempotence makes retries safe.
- `playos_achievement_list`: merges cached definitions + local unlocks/progress + online
  list; works offline/unlinked from the manifest definition cache/local file.
- Trusted shell calls use the same HTTP/JSON shapes and ticket verification; timeouts and
  error mapping identical.

### Offline queue files (JSON, versioned)

```json
{
  "v": 1,
  "title": "com.example.cloud-demo",
  "boards": {
    "campaign-time": { "local_best": 12345, "pending": true, "updated_at": 1790000000 }
  }
}
```

Achievement file holds `defs` cache, `unlocks`/`progress` and `pending` events with
monotonic merge; include atomic write/rename and corruption fallback to empty state
(log, never delete a valid backup). Shell reads these files read-only for local UI.

### Daemon / base URL

Extend account daemon ticket reply (additive `"base_url"` and optional `"title"` echo) or
add a small `CloudInfo` request; `libplayos` caches it per process. Trusted socket adds
`ServiceTicket`/`CloudRequest`-style messages only for trusted peer gids; document in
`playos-cloud/docs/account-selfhost.md` and `playos-spec/src/runtime-ipc.md` if the
account socket protocol is described there. Tests cover daemon reply, old-daemon
fallback (no `base_url` → `-ENOTSUP`/clear error), and peer rejection.

### SDK, schema, sample

- Update `playos-spec/schemas/game-manifest-v1.json` (+ SDK validation helper) for
  `leaderboards`/`achievements`; add schema tests/fixtures.
- Convert `playos-samples/cloud-demo` via `build-device.sh` + desktop + emulator; run
  against local mock/real stack with a linked test profile; document commands.
- Add SDK cloud cookbook to `playos-tools/docs` and template/sample README.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | `include/playos/playos_cloud.h`, `src/playos_cloud.c`, stubs/backends, ticket/socket/base-URL transport, local files/queue, tests; minor version bump; `platform-api.md` section |
| `playos-cloud` | Account daemon additive base-URL/ticket-reply and trusted shell ticket path; daemon CTest; docs; optional no-op server change if needed |
| `playos-tools` | SDK export/pc-config/header install for `playos_cloud.h`, manifest validation, cloud cookbook/docs, template/sample metadata, `validate-templates.sh` coverage |
| `playos-samples` | `cloud-demo` sample (manifest definitions, leaderboard submit/read, achievement unlock/progress, offline fallback) |
| `playos-spec` | `game-manifest-v1.json` extension, `platform-api.md` §5.10, Result/close-out |
| `playos-refdistro` | Pins; no image/Buildroot change (SDK export uses existing payload) |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S112-T1 | Add account daemon additive cloud base URL/ticket-reply + trusted shell service-ticket path; daemon CTest; docs; old-daemon fallback tests | `playos-cloud` | not started |
| S112-T2 | Add `playos_cloud.h`/`.c` game APIs + stub backend + ticket/HTTP transport + local atomic queue files (`saves/.playos/cloud/`), timeouts/error mapping; platform-api tests (CTest) | `playos-platform-api` | not started |
| S112-T3 | Add trusted shell ticket/read APIs with peer checks + tests; update `platform-api.md` §5.10 and minor version; ensure stub build/tests | `playos-platform-api` | not started |
| S112-T4 | Extend manifest schema (`game-manifest-v1.json`) + SDK manifest validation/helpers + fixtures for leaderboards/achievements | `playos-spec`, `playos-tools` | not started |
| S112-T5 | Update SDK export/install for new header; add cloud cookbook docs; template/sample metadata; `validate-templates.sh` | `playos-tools` | not started |
| S112-T6 | Add `playos-samples/cloud-demo` and run device/desktop/emulator builds; verify local offline queue + online calls against mock/real stack with linked profile | `playos-samples`, `playos-tools` | not started |
| S112-T7 | End-to-end host/live test: build game with SDK, linked profile ticket, submit leaderboard, unlock achievement, go offline and queue, reconnect and sync; record evidence | `playos-platform-api`, `playos-cloud`, `playos-samples` | not started |
| S112-T8 | Close-out: Result, pins, roadmap status, memory map notes | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. A game built with the SDK can declare `leaderboards`/`achievements` in `manifest.json`
   (schema/validation reject malformed/duplicate definitions) and link `playos_cloud.h`;
   desktop/device/emulator sample builds succeed; stub backend tests pass.
2. Game-facing calls submit leaderboard scores and unlock/progress achievements through
   `libplayos` using tickets derived from the game binding (`aud=leaderboards` /
   `aud=achievements`); games never receive tokens/credentials/refresh secrets or read
   `/data/config`; no `title` override from game input is accepted.
3. Local-first behavior is proven: offline/unlinked calls return local success, write
   atomic files under the game's `saves/.playos/cloud/`, and the next online call syncs
   best-score/monotonic achievements without losing local state; timeouts bounded and no
   cloud call blocks launch.
4. Cloud base URL comes from the trusted daemon (not hardcoded); old-daemon/unsupported
   paths return a clear typed error; daemon peer checks reject untrusted callers.
5. Trusted shell APIs can request a service ticket for an explicit title and read lists;
   they use the same verification/error semantics and do not expose refresh tokens.
6. `cloud-demo` runs a full offline→online round trip against the S110/S111 services on
   the stack with a linked profile; evidence (JSON/curl/log) recorded; SDK docs/templates
   and `platform-api.md` updated; ABI minor version bumped; all tests/CI green.
7. Result/pins/roadmap updated by close-out.

---

## Test Strategy

- **CTest/host:** `playos-platform-api` stub + mock HTTP server for leaderboard/achievement
  calls, local queue atomic writes/corruption recovery, offline→online sync, timeout/error
  mapping, ticket/socket peer checks; `playos-cloud` daemon CTest for reply/base-URL and
  trusted ticket messages.
- **SDK builds:** `build-device.sh`, `build-desktop.sh`, `build-emulator.sh` on
  `cloud-demo`; `validate-templates.sh`; manifest schema fixtures.
- **Stack/VPS:** run S110/S111 endpoints with a real accountd ticket; linked test profile
  (LAN or VPS) submits/unlocks/syncs; verify DB rows and local queue files.
- **Device/Ally:** optional hot-swap sample run with linked profile; full image/OTA not
  required. Any unverified hardware check is stated in Result.

---

## Risks

| Risk | Mitigation |
|---|---|
| Game sandbox cannot access config/network assumptions | Daemon supplies base URL/ticket; local files only in saves dir; Landlock paths tested |
| Blocking network call stalls game/shell | Explicit bounded calls only; launch untouched; tests with offline/slow mock |
| ABI break or stub mismatch | Additive header + minor bump; stub backend implemented/tested; existing header tests kept |
| Queue corruption/lost state | Atomic writes + recovery/corruption tests; local state never deleted by sync failure |
| Daemon protocol change breaks S25/S101 | Additive replies/messages; old-daemon fallback; S25/S101 regression tests |
| SDK generated payload drift | Edit committed scaffolding/sources; regenerate via export-sdk; validate templates/tests |

---

## Result

**Closed:** 2026-12-25.

- **playos-platform-api** `d924b29` (0.7.0, `PLAYOS_API_VERSION_MINOR 7`, SONAME unchanged):
  `include/playos/playos_cloud.h` + `src/playos_cloud.c` — local-first
  `saves/.playos/cloud/{leaderboards,achievements}.json` (atomic tmp+fsync+rename;
  manifest `order` higher/lower local bests; monotonic achievements; pending queue),
  bounded libcurl transport (2000/5000 ms; 401/403→`-EACCES`, 429→`-EAGAIN`,
  404→`-ENOENT`, network→`-ENETUNREACH`/`-ETIMEDOUT`), daemon `base_url`/`title`
  ticket context, trusted-shell `ServiceTicket` + `playos_cloud_shell_get`;
  `tests/test_cloud.c` covers offline local-first, pending clear on sync, legacy
  daemon fallback, unlinked fallback, shell tickets, HTTP status mapping.
  Host CTest **9/9** (`test_cloud` new); device musl build clean (libcurl NEEDED via
  libplayos).
- **playos-cloud** `e11c50a`: daemon ticket replies add `base_url` + `title`; new
  peer-checked `ServiceTicket` shell message; `docs/account-selfhost.md` documents the
  wire shape; daemon CTest **3/3**; `tests/daemon/test_integration.py` asserts
  `base_url`/`title` and `ServiceTicket` success/denial (updated; live mock-binary
  run not repeated here).
- **playos-tools** `062c782`: `sdk/scripts/validate-manifest.py` + `validate-templates.sh`
  cloud validation; `docs/cloud-services.md` cookbook, `docs/sdk.md` link; `playos.pc`
  0.7.0 + `-lcurl`. `validate-templates.sh` **8/8** variants green; all four template
  manifests validate.
- **playos-samples** `3e4bb76`: `cloud-demo` (`playos_cloud.h`, manifest with 2 boards
  + 2 achievements, offline fallback, README); desktop and device musl builds succeed
  (NEEDED `libplayos.so.0`, `ld-musl`), emulator build staged successfully from the
  same device binary; offline run recorded JSON/local queue files. Emulator boot was
  not used as a pass gate: the sample is a headless non-graphics reference, so the
  compositor reports no game surface (`compositor reported no game surface`).
- **playos-spec** `a529aea` (+close-out): `game-manifest-v1.json` optional
  `leaderboards` (≤32) / `achievements` (≤128) schemas with slug/order/score limits;
  `platform-api.md` §5.10 exact signatures/errors; `cloud-services.md` §5 updated.
- **playos-refdistro**: `playos-platform-api.mk` 0.7.0 + `libcurl` dependency;
  pins updated to the commits above.
- **Parked (not verified here):** live `cloud-demo` round trip against the VPS
  `leaderboardd`/`achievementd` with a linked profile and device/Ally hot-swap
  (host tests use a mock account socket + mock HTTP server; the Ally image/OTA is
  unchanged by S112); daemon Python integration with rebuilt Go mock binary; full
  Buildroot rebuild of the image with 0.7.0/`libcurl` dependency.

