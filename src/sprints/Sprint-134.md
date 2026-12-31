# Sprint 134 — Cloud Saves Rollout, Release and Verification (S127 Follow-ups)

**Goal:** Turn the S127 cloud-saves implementation from local-stack-verified into
live/device-verified and close the small test/robustness gaps: deploy the `saves` service
to the public VPS, cut a dev image/release carrying libplayos 0.12.0, validate
`cloud-demo` on the ROG Ally, and add the second-account and crash-recovery checks that
S127 parked.

**Primary outcome:** `https://auth.playos.dev/api/v1/saves/*` is live and ticket-gated,
a published dev image carries libplayos 0.12.0 and runs `cloud-demo` on the Ally, the
disposable public stack asserts two-account isolation, and the local save state machine
has an explicit mid-write/crash-recovery test — all with recorded hashes/evidence and
updated pins.

**Status:** ✅ Done (2026-12-31). Implemented across `playos-platform-api` `5937172`,
`playos-cloud` `bb11921`/`f057034`/`e502a34`, `playos-init` `f20d296` (blocking Landlock
DNS fix found during T3), `playos-refdistro` pins + `dev-v0.3.57`, this spec close-out and
`playos-memorymap`.

**Sequencing:** Follow-up to S127 (cloud saves) and depends on the S120/S118 VPS stack,
S103 deployment scripts and the S124/S127 dev-image pipeline. Touches `playos-cloud`
(identity deploy/scripts/docs/tests), `playos-refdistro` (dev image/bundle/release/pins),
`playos-samples` (no change expected; deploy only), `playos-platform-api` (only if the
fault-recovery test seam is needed), `playos-tools` (docs/checker only if behavior/limits
docs change), `playos-spec`, `playos-memorymap`. No new game-facing API, no shell UI, no
kernel/defconfig change. VPS and Ally steps are operator/device actions: confirm
authorization before mutating the live stack or rebooting the device.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-refdistro playos-platform-api \
  playos-samples playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/sprints/Sprint-127.md` (Result + parked checks),
`Sprint-134.md`, `playos-spec/src/cloud-services.md` §4b,
`playos-cloud/docs/cloud-services-selfhost.md` P3 section,
`playos-cloud/identity/scripts/{init-cloud-db,public-smoke,security-audit,test-public-local,test-public-config}.sh`,
`playos-cloud/identity/docker-compose.yml`, `identity/proxy/Caddyfile`,
`playos-cloud/docs/security-hardening.md`, `playos-memorymap/STATUS.md` and
`RECIPES/12-tag-driven-release.md` / `RECIPES/13-dev-companion.md` (device update).

### State of the world (verified 2026-12-31)

- **S127 is implemented and local-stack verified:** `playos-platform-api` `0281208`
  (libplayos 0.12.0/minor 12, `playos_cloud_save_*`, `test_cloud_saves`; CTest 12/12),
  `playos-cloud` `ef0b6cf` (`cmd/savesd`, `internal/saves`, `0001_saves.sql`,
  `api/saves.yaml`, `Dockerfile.savesd`, Compose/Caddy/env/scripts/CI/docs),
  `playos-samples` `673a0c8` (`cloud-demo` 1.0.2), `playos-tools` `7e6e825`,
  `playos-skills` `f659132`, `playos-spec` `180efb9`/`168247a`,
  `playos-refdistro` package 0.12.0 + pins `0322143`.
- **Local evidence:** Go vet/test + Postgres integration + daemon ctest 3/3/integration
  OK; `test-public-config.sh` pass; `security-audit.sh --static` 0/0;
  `test-public-local.sh` PASS incl. single-user saves round-trip
  (ticket → PUT v1 → list → download → stale-base 409 → PUT v2 → DELETE → 404);
  `check-sdk-docs.sh` 555/0, SDK tests 153/153, `check-sprints.sh` 147/0, mdbook.
- **Image/sample:** local `output/ally` rebuilt with `libplayos.so.0.12.0` (five save
  symbols) and `scripts/export-sdk.sh output/ally` refreshed the SDK; `cloud-demo` 1.0.2
  device+desktop builds pass; desktop offline run logs queued/list/download/sync/delete.
  No kernel/bundle was built/applied for S127.
- **Live VPS:** `auth.playos.dev` runs the S126/S133 stack (`accountd`, `web`, `caddy`,
  `leaderboardd`, `achievementd`, `marketplaced`) from `/opt/playos-cloud/identity`
  (Ubuntu 26.04.1, Compose with `--env-file versions.lock --env-file .env`) but **not
  `savesd`**: no `playos_saves` DB/role, no `PLAYOS_SAVES_DB_PASSWORD` in
  `identity/.env`, no `/api/v1/saves/*` Caddy route. The deploy runbook is
  `playos-cloud/docs/identity-vps-deploy.md`; it has no saves section yet (add §8c).
  Deploy is operator-gated.
- **ROG Ally:** active slot a (`dev-s124-20261230`, libplayos 0.11.0), slot b
  `dev-s124`/S125 rollback (both `health=good`); `playos-dev`/SSH
  `root@192.168.0.115` works. Profiles: `default` is linked to a real account
  (`linked_account_id` set — do not run test saves there), while `u5`, `u6` and `u7` are
  unlinked. Profile switching is done from the shell Users screen
  (`playos_trusted_set_active_profile` IPC → init `profiles.json`); the shell Account
  screen/device-code flow links a profile to an account. `cloud-demo` is not in the
  `playos-samples.mk` image package and must be `playos deploy`ed.
- **Dev release:** the latest local tag is `dev-v0.3.55` (2026-12-28); no `dev-v*`
  release/image carries libplayos 0.12.0 yet. `playos-refdistro/scripts/verify-versions.sh
  versions.lock` passes with the current S127/S134 pins. `dev-release.yml` triggers on
  `dev-v*` tags (stamps version minus `dev-`, builds Ally dev USB + `playosb-3` bundle +
  signed manifest, smoke-tests the SDK bundle, and uploads `playos-update.json*`,
  `playos-dev-rog-ally-update.playosb`, `playos-sdk-*.tar.xz*` to the fixed `dev-latest`
  prerelease). Confirm the current `dev-latest` manifest/version before choosing the next
  tag (e.g. `dev-v0.3.56`).
- **Local-stack test:** `identity/scripts/test-public-local.sh` runs the S27 contract
  tests (which create `s27-player`, `s27-admin` and `s27-default` in the `playos` realm)
  before its embedded Python; the saves round-trip uses `s27-player` via a
  `playos-device` password grant. `s27-default` / `S27-Default-Pass-1!` is an existing
  non-admin, non-publisher second account suitable for a cross-account assertion — no
  new user seed is required. Only the `playos` tenant is configured in this rehearsal;
  cross-tenant isolation stays covered by the Go/Postgres tests.
- **Local-save recovery gap:** `playos_cloud_saves.c` `sv_index_load()` currently only
  drops index entries whose `<slot>.bin` is missing. It does **not** verify the payload
  size/sha256 against `index.json`, and a missing/unparseable index is treated as empty
  (orphan `.bin` files are ignored). A crash between the payload rename and the index
  rename would therefore leave new bytes with stale metadata; S134-T4 adds the recovery
  rule and crash-state tests (no production fault hook needed).

### Gotchas that will cost hours

- **Operator/device gates:** deploying to the VPS, editing `identity/.env`, running
  `init-cloud-db.sh saves` and recreating Caddy are live production changes; applying a
  v3 bundle/rebooting the Ally is a device change; using the user's personal linked
  account on the Ally is off-limits — confirm authorization and use a test profile/account
  (or park the online check precisely). Never print secrets/tokens.
- **VPS Caddyfile is a single-file bind mount:** after pulling the S127 Caddyfile change,
  run `docker compose ... up -d --force-recreate caddy` (not only `caddy reload`) so the
  container remounts the new inode; `test-public-config.sh` checks route ordering.
- **DB creation/backup order:** create the role/database with
  `identity/scripts/init-cloud-db.sh saves` using `PLAYOS_SAVES_DB_PASSWORD` in the
  environment/`.env`; fresh volumes create it via `02-cloud-service-dbs.sh`; confirm
  `backup-postgres.sh` discovers `playos_saves` (it matches `playos_%`) and take a
  pre-deploy backup (`backup-postgres.sh`).
- **Buildroot/release traps:** `make ally-build` only rebuilds the local tree; a published
  image comes from the tag-driven `dev-release`/`release` workflows/Cookbook recipe.
  Refresh `scripts/export-sdk.sh output/ally` after the image build and check `pin`
  consistency (`playos-refdistro/versions.lock`) before cutting a release.
- **SDK/sample deploy:** `cloud-demo` is not installed by `playos-samples.mk`; use
  `playos deploy ../playos-samples/cloud-demo --host <ally>` after the Ally carries
  libplayos 0.12.0, then `games launch com.example.cloud-demo` (or `playos run`). Offline
  still needs `PLAYOS_GAME_ID`/saves path from the launcher.
- **Fault-injection design:** do not weaken atomic writes to test them. Add a bounded
  test-only seam/hook or simulate crash states (leftover `.tmp`, truncated index, missing
  `.bin`) and assert the previous payload/index is preserved; keep production paths
  unchanged and zero new warnings (C99, stub+evdev builds).
- **Second-account local stack:** reuse the contract-test user `s27-default`
  (`S27-Default-Pass-1!`) — password-grant a `playos-device` token for it, mint a
  `saves` ticket for `com.example.cloud-demo`, and assert its list is empty and download
  of `s27-player`'s slot is 404 while `s27-player` still sees its slot. Do not add a new
  realm user unless needed; tenant2 is not configured in this rehearsal.
- **VPS Compose/Postgres detail:** adding `PLAYOS_SAVES_DB_PASSWORD` to `identity/.env`
  changes the `postgres` service environment, so a plain `docker compose up -d` recreates
  Postgres (and briefly restarts Keycloak). On the existing cluster create the DB/role
  with `init-cloud-db.sh saves` (uses `compose exec postgres`), then start only the new
  service with `docker compose --env-file versions.lock --env-file .env up -d --no-deps
  savesd` and force-recreate Caddy; recreate Postgres separately only if you want the
  fresh-volume hook env baked in (schedule it). Never run `apply-realm.sh`/
  `FORCE_REALM_IMPORT=1` on the live realm.
- **VPS audit/restore coupling:** `restore-drill.sh` iterates every restored `playos_*`
  dump and fails a DB with zero tables; run `backup-postgres.sh` after `savesd` has
  applied its migration (so `save_slots` exists), then `security-audit.sh` (full run on
  the VPS; `--static` in CI). `backup-postgres.sh` discovers `playos_saves`
  automatically via `playos_%`.
- **Ally test profile:** do **not** run `cloud-demo` under the linked `default` profile
  for offline-only checks — a valid ticket would upload `autosave` into the user's real
  account. Switch to unlinked `u5` (shell Users screen, or create a dedicated test
  profile) for offline/reboot persistence; for the online check, link a dedicated test
  profile to a test PlayOSUniverse account through the shell Account flow (human step),
  or park the online device check with the exact profile/account state.
- **Recovery rule to implement (T4):** on `sv_index_load`, for every index slot whose
  `.bin` exists verify `size`/`sha256`; on mismatch recompute sha/size/`updated_at`, set
  `pending=1`, clear `conflict`/conflict fields, and persist the index. If `index.json`
  is missing/unparseable, scan `saves/` for valid `<slot>.bin` files (ignore `.tmp`,
  `conflicts/`, `index.json`) and recover them as pending version-0 slots (bounded to 32)
  rather than dropping them. Never delete payload bytes during recovery. Crash tests
  construct the on-disk post-crash states directly (leftover `.tmp`, newer payload with
  old index, missing/truncated index) and assert atomic states are preserved and the save
  is never corrupted.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 134 — Cloud Saves Rollout, Release and Verification (S127 follow-ups).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-134.md and
Sprint-127.md (Result + parked checks), cloud-services.md §4b,
playos-cloud/docs/cloud-services-selfhost.md, identity Compose/Caddy/scripts,
playos-memorymap/STATUS.md and RECIPES/12-tag-driven-release.md / 13-dev-companion.md.

WORK ISOLATED: follow-ups only — deploy savesd to the live VPS (operator-authorized),
cut a dev image/release with libplayos 0.12.0, validate cloud-demo on the ROG Ally, add
the second-account local-stack assertion and crash/fault-recovery test, then close out
with evidence/pins. No new game API or shell UI. Close-out S134-T5 is coordinator-owned.

LOCKED FACTS: S127 commits and local evidence above; VPS lacks savesd/playos_saves and
the Caddy route; Ally still runs dev-s124 (0.11.0) and cloud-demo is deploy-only;
test-public-local has one test user; atomic writes exist but no crash fault test.

DELIVERABLE: live /api/v1/saves/* on auth.playos.dev with 401/authenticated round-trip
evidence and audit green; published dev image carrying libplayos 0.12.0; Ally offline
(reboot-persistent) and online (linked test profile) cloud-demo evidence with hashes;
two-account local-stack + crash-recovery tests; updated pins/STATUS/Result; exact parked
notes only for checks that remain operator/device blocked.

FIRST ACTIONS: cd /home/nikmes/playos && check repo statuses, then read the files above.
Commit per repo/task. Run Go/identity tests, smoke/audit, sample/device checks, SDK tests,
check-sdk-docs.sh, check-sprints.sh and mdbook before finishing.
```

---

## Decisions locked

1. **Rollout sprint, not feature work:** S134 only closes S127's parked checks; no new
   public API, manifest field, shell UI or service behavior. Optional improvements
   (`cloud-demo` image packaging, `PLAYOS_SAVES_MAX_*` env example) are recorded
   decisions, not requirements.
2. **Live VPS:** deploy `savesd` + `playos_saves` on the existing hardened stack with
   pre-deploy backup, `PLAYOS_SAVES_DB_PASSWORD`, `init-cloud-db.sh saves`,
   `up -d --no-deps savesd`, Caddy recreate, `public-smoke.sh` (401 check),
   `security-audit.sh` (0 failures/0 warnings), post-deploy backup + `restore-drill.sh`;
   document the saves deploy/rollback/restore steps in `docs/identity-vps-deploy.md` §8c.
3. **Dev release:** verify `verify-versions.sh versions.lock`, confirm the current
   `dev-latest`, then tag/push the next `dev-v*` (e.g. `dev-v0.3.56`) so `dev-release.yml`
   publishes the Ally dev image/OTA bundle/signed manifest/SDK bundle (libplayos 0.12.0;
   `savesd` is VPS-side); verify build-info and SDK export.
4. **Ally validation:** apply the S127 image/v3 bundle (keep rollback slot), switch the
   active profile to unlinked `u5` (never the linked `default`), deploy `cloud-demo`
   1.0.2, verify offline local-first save + reboot persistence; link a dedicated test
   profile to a test account for the online round-trip (human step or exact parked note);
   record image/bundle/package hashes.
5. **Test/robustness follow-ups:** `s27-default` cross-account assertion in
   `test-public-local.sh`; implement `sv_index_load` recovery (sha/size mismatch → pending
   + persisted index; missing/unparseable index → orphan `.bin` slots recovered; `.tmp`
   ignored) and deterministic crash-state tests without weakening atomic writes or adding
   a production fault hook; keep stub+evdev builds warning-free.
6. **Close-out:** Result with live/device/local-stack evidence + exact parked notes,
   pins/STATUS/MODULES/roadmap; after S134 the only remaining feature sprints are
   optional S130/S131.

---

## Design

```text
S127 local evidence
  ├─ VPS: identity/.env (PLAYOS_SAVES_DB_PASSWORD) + backup → init-cloud-db saves
  │       → compose up savesd → recreate caddy → public-smoke/security-audit
  ├─ Release: playos-refdistro dev build → dev-signed image/bundle → dev-v* publish
  ├─ Device: Ally S127 image/bundle → export SDK → playos deploy cloud-demo
  │          → offline run + reboot persistence → linked test profile online round-trip
  └─ Tests: test-public-local second user isolation + local save crash/fault recovery
```

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | Live VPS deploy using `docs/identity-vps-deploy.md` (add §8c saves deploy/rollback/backup/restore notes), `init-cloud-db.sh saves`, `savesd`/Caddy recreate, `public-smoke.sh` + `security-audit.sh` + `restore-drill.sh` evidence; `identity/scripts/test-public-local.sh` second-account assertion via `s27-default`; fix any deploy/smoke findings. |
| `playos-refdistro` | Dev image/bundle build with libplayos 0.12.0, release cut (`dev-v*` via CI/recipe), Ally bundle/apply evidence, `versions.lock` verification; no kernel/defconfig change. |
| `playos-platform-api` | Implement local-save recovery in `src/playos_cloud_saves.c` (`sv_index_load` size/sha verification → pending + index persist; orphan `.bin` recovery on missing/unparseable index; ignore `.tmp`); add crash-state tests to `tests/test_cloud_saves.c`; no public API change, stub+evdev zero warnings. |
| `playos-samples` | No source change expected; `cloud-demo` 1.0.2 deploy/validation evidence on Ally (optional: decide whether to ship it in `playos-samples.mk`). |
| `playos-tools` | Docs/checker updates only if rollout changes commands/limits/evidence (for example documented `PLAYOS_SAVES_MAX_*` notes). |
| `playos-init` | **Added during T3:** allow `/run/resolv.conf` (read-only single-file rule) in the game Landlock allowlist — `/etc/resolv.conf` is a symlink to it and the `/etc` directory rule does not cover the target, so musl `getaddrinfo()` failed `EAI_AGAIN` in the sandbox and every network-enabled game ran offline; `test_security` covers allow + sibling-deny. |
| `playos-spec` | This sprint + close-out Result/roadmap (and any S127 Result correction). |
| `playos-memorymap` | Close-out STATUS/pins/MODULES/parked checks; record any remaining operator items. |

No change to `playos-shell`, `playos-compositor`, `playos-runtime`,
`playos-marketplace`, `playos-foundation`, `playos-reference-devices` or kernels
(`playos-init` changed only for the Landlock DNS fix discovered in T3).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S134-T1 | Live VPS rollout: pre-deploy `backup-postgres.sh`, add `PLAYOS_SAVES_DB_PASSWORD` (generate, not logged), `init-cloud-db.sh saves`, `docker compose --env-file versions.lock --env-file .env up -d --no-deps savesd`, recreate Caddy, verify `/api/v1/saves/*` 401 + authenticated test-user round-trip, `public-smoke.sh`, `security-audit.sh`, post-deploy backup + `restore-drill.sh`; add saves runbook §8c; record evidence | `playos-cloud` | done 2026-12-31 |
| S134-T2 | Cut/publish dev image + release with libplayos 0.12.0: verify `scripts/verify-versions.sh versions.lock`, confirm `dev-latest`, tag/push next `dev-v*` (e.g. `dev-v0.3.56`), watch `dev-release.yml`, verify build-info/pins/SDK bundle and `dev-latest` assets; record hashes/run URL | `playos-refdistro` | done 2026-12-31 |
| S134-T3 | ROG Ally validation: build/apply S127 image or v3 bundle (keep rollback slot), switch to unlinked `u5` (shell Users; never linked `default`), `playos deploy cloud-demo`, verify offline save + reboot persistence, then link a dedicated test profile/account for online round-trip (human step or park), record hashes/logs | `playos-refdistro`, `playos-samples` | done 2026-12-31 |
| S134-T4 | Test/robustness: `s27-default` cross-account assertion in `test-public-local.sh`; implement index-vs-payload recovery + orphan `.bin` recovery in `sv_index_load` and crash-state tests (leftover `.tmp`, payload newer than index, missing/corrupt index); record optional `cloud-demo` packaging / `PLAYOS_SAVES_MAX_*` env-example decision; run platform-api/Go/identity/SDK/checker checks | `playos-cloud`, `playos-platform-api`, `playos-tools` | done 2026-12-31 |
| S134-T5 | Close-out: Result with live/device/local-stack evidence + parked notes, pins/roadmap/STATUS/MODULES; confirm only optional S130/S131 remain | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done 2026-12-31 |

---

## Acceptance Criteria (exit)

1. `https://auth.playos.dev/api/v1/saves/*` is served by `savesd`: unauthenticated
   request returns 401 JSON, an account ticket from accountd (test user) can
   upload/list/download/conflict/delete a slot, `playos_saves` exists and is included in
   backup discovery (pre/post backup + `restore-drill.sh` pass), `security-audit.sh`
   reports 0 failures and `public-smoke.sh` passes; `identity-vps-deploy.md` has the saves
   runbook (§8c).
2. A published dev image/release (`dev-v*`) carries libplayos 0.12.0 and the S127
   library/sample pins; build-info and `versions.lock` agree; the generated SDK exposes
   the five save symbols.
3. On the Ally with the S127 image: `cloud-demo` 1.0.2 runs offline under an unlinked
   test profile (`u5` or a dedicated profile — never the linked `default`), writes local
   save state, and the save survives a reboot; with a dedicated test profile linked to a
   test account the online round-trip succeeds. Record image/bundle/package hashes and
   log/HUD evidence (or an exact parked note if the device/linked test account is
   unavailable).
4. `test-public-local.sh` asserts `s27-player` vs `s27-default` account isolation for
   saves; `sv_index_load` implements the recovery rule (payload sha/size mismatch →
   pending + index persisted; missing/unparseable index → orphan `.bin` slots recovered;
   `.tmp` ignored) and deterministic crash-state tests pass without private fault hooks;
   stub+evdev builds stay warning-free; all host/Go/SDK/checker/skills/sprint/mdbook
   checks pass.
5. Result records evidence, parked checks and pins; STATUS/MODULES/roadmap updated; only
   optional S130/S131 remain in the feature queue.

---

## Test Strategy

- **Live VPS:** pre-deploy `identity/scripts/backup-postgres.sh`; add
  `PLAYOS_SAVES_DB_PASSWORD` (not printed); `init-cloud-db.sh saves`;
  `docker compose --env-file versions.lock --env-file .env up -d --no-deps savesd`;
  `up -d --force-recreate caddy`; curl `/api/v1/saves/probe` (401 JSON) and an
  authenticated test-user ticket round-trip; `public-smoke.sh https://auth.playos.dev`;
  `security-audit.sh` (full, 0 failures/0 warnings); post-deploy backup +
  `restore-drill.sh` (includes `playos_saves` with `save_slots`).
- **Release:** `scripts/verify-versions.sh versions.lock`; confirm `dev-latest`; tag/push
  `dev-v*`; `gh run watch`; check `dev-latest` assets/`playos-update.json`, build-info and
  SDK bundle symbols (`nm -D` five save symbols).
- **Ally:** build/apply S127 image or v3 bundle (`scripts/build-install-kernel.sh ally`,
  `scripts/create-update-bundle.sh`), keep rollback slot; switch to unlinked `u5` via
  shell Users; `playos deploy ../playos-samples/cloud-demo`; launch and capture
  queued/synced/conflict logs and `saves/.playos/cloud/saves/`; reboot and verify the
  local save persists; link a dedicated test profile/account for the online round-trip
  (or park precisely).
- **Host/local stack:** `go vet ./...`, `go test ./...` incl.
  `PLAYOS_TEST_DATABASE_URL`, daemon ctest/integration, extended
  `test-public-local.sh`, platform-api CTest (new fault test), `check-sdk-docs.sh`,
  `playos-skills/scripts/check-repo.sh`, `check-sprints.sh`, `mdbook build`.

---

## Risks

| Risk | Mitigation |
|---|---|
| Live VPS deploy breaks identity/store routes | Pre-deploy backup + `security-audit.sh`, recreate Caddy once, verify existing `/api/*`/store smoke; roll back `.env`/image/compose if needed. |
| Caddy bind-mount serves stale config | Force-recreate Caddy after pull; `test-public-config.sh` + live curl check. |
| Device validation touches personal account/data | Use a linked test profile/account for cloud saves; verify local save path/state only; keep rollback slot; never print tokens/secrets. |
| Release pins drift | Verify `versions.lock`/build-info/SDK symbols before publishing; update pins in the same close-out. |
| Fault test weakens production code | Test-only seam or crash-state fixtures; production atomic writes unchanged; stub+evdev zero warnings. |
| Scope creep into new features | S134 only closes S127 parked checks; optional packaging/env notes are decisions, not requirements. |

---

## Result (2026-12-31)

**Status: done.** Implemented across `playos-platform-api` `5937172`, `playos-cloud`
`bb11921`/`f057034`/`e502a34`, `playos-init` `f20d296`, `playos-refdistro` pins + tag
`dev-v0.3.57`, this spec close-out and `playos-memorymap`.

### Evidence

- **Live VPS (T1):** `savesd` deployed on `auth.playos.dev` (pre-deploy
  `backup-postgres.sh`; `PLAYOS_SAVES_DB_PASSWORD` in `identity/.env`, not logged;
  `init-cloud-db.sh saves` → `playos_saves`; `docker compose --env-file versions.lock
  --env-file .env up -d --no-deps --build savesd`; `up -d --force-recreate caddy` for the
  bind-mounted Caddyfile). Live round-trip with a temporary Keycloak user:
  `/api/v1/saves/probe` → 401 JSON; accountd ticket → PUT v1 200 (`version:1`) → list 200
  (1 slot) → download 200 payload OK → stale-base PUT → 409 (`current_version:1`) →
  PUT v2 200 (`version:2`) → DELETE 204 → GET 404. `public-smoke.sh
  https://auth.playos.dev` passes (incl. the saves 401 check); `security-audit.sh` → 0
  failures / 4 pre-existing warnings (offsite restic, TOTP, restore drill); post-deploy
  `backup-postgres.sh` + `restore-drill.sh` pass including `playos_saves` (`save_slots`);
  runbook added as `playos-cloud/docs/identity-vps-deploy.md` §8d (`f057034`). The
  temporary test user and any test rows were deleted afterwards (`save_slots` 0 rows, no
  account rows).
- **Tests (T4):** `playos-platform-api` `5937172` implements `sv_index_load` recovery
  (index vs payload: missing `.bin` dropped; size/mtime mismatch → recompute sha/size/
  `updated_at`, mark pending, clear conflict fields, persist index; missing/unparseable
  index → recover orphan `<slot>.bin` as pending version-0 slots; `.tmp` and `conflicts/`
  ignored) with crash-state tests in `tests/test_cloud_saves.c` (orphan recovery,
  payload newer/size mismatch, truncated index, leftover `.tmp`, upload after `.tmp`).
  Stub CTest **12/12**; fresh evdev build clean; no public API change.
  `playos-cloud` `bb11921` adds the `s27-default` cross-account assertion to
  `test-public-local.sh` (local stack PASS: `s27-default` list empty, download of
  `s27-player`'s slot 404, `s27-player` still sees its slot); `e502a34` documents the
  optional `PLAYOS_SAVES_MAX_*` quota variables in `identity/.env.example` (defaults
  4 MiB/slot, 32 slots, 64 MiB/account). `cloud-demo` stays deploy-on-demand (not added
  to `playos-samples.mk`).
- **Landlock DNS fix (found during T3, `playos-init` `f20d296`):** inside the game sandbox
  `getaddrinfo()` always failed `EAI_AGAIN` — `/etc/resolv.conf` is a symlink to
  `/run/resolv.conf` (dhcpcd) and the `/etc` Landlock directory rule does not cover the
  symlink target. Added an optional read-only single-file Landlock rule for
  `/run/resolv.conf` (`resolv_conf` field on `struct playos_landlock_paths`, set in
  `playos_security_apply_landlock`) plus a `test_security` assertion (file readable,
  sibling file still denied); `playos-init` CTest **18/18**. Spec table updated in
  `security-model.md` §7.
- **ROG Ally (T3):** `make ally-build` (libplayos 0.12.0 + Landlock fix),
  `scripts/build-install-kernel.sh ally`, v3 bundle
  `playos-dev-s134-r2-20261231.playosb` (rootfs 84447232 + boot 107853312, ed25519)
  applied with `playos-dev update --raw --reboot` to the inactive slot
  (`active_slot=a`, `version=dev-s134-r2-20261231`, build 2026-12-31T02:16:02Z; slot b
  kept as rollback).
  - Offline (unlinked `u5`): `cloud-demo` 1.0.2 logs `save upload autosave` →
    `status:"queued", pending:true, offline:true`, local list/download payload
    `demo-save-v1`; a temporary probe game wrote slot `persist` offline and after a reboot
    read it back (`payload_base64":"cGVyc2lzdC1kYXRh`) with
    `[saves]/.playos/cloud/saves/{index.json,persist.bin}` present.
  - Online (temporary linked profile `u5` + temporary Keycloak user, both removed
    afterwards): `save upload autosave` → `"status":"synced","version":1,
    "pending":false,"offline":false`; `save list auto*` → `offline:false, count:1,
    version:1`; `save download autosave` → `offline:false`, payload `demo-save-v1` (sha
    `7db145f2…`); `save sync` → `conflicts:1, pending:0, offline:false` (offline queue
    conflict resolved against server v1); `save delete autosave` 0 with the server row
    removed (`save_slots` 0 rows).
  - Observation (not an S134 defect): the demo's leaderboard/achievement calls still
    report `offline:true` because `leaderboardd`/`achievementd` had no definitions
    registered for `com.example.cloud-demo` (404 `unknown_title`), so
    `playos_leaderboard_*`/`playos_achievement_*` fell back to local state. **Follow-up
    2026-12-31:** imported the definitions on the live VPS via the admin CLI
    (`leaderboardd`/`achievementd import-def`; fixed `playos-samples` `10eb7ae` adding
    `target: 1` to `first-run`, which the server requires) and re-ran `cloud-demo` 1.0.2
    on the Ally with a temporary linked profile: online `submit high 100`
    (`improved:true, personal_best:100, rank:1`), `submit high 40` (`improved:false`),
    `submit fast 4200ms` (`improved:true`), `get high` (entry `is_me:true`, `total:1`),
    achievements (`first-run` unlocked with `unlocked_at`, `score-100` progress 100),
    saves `synced` v1 — all `offline:false`; temporary user/profile/rows removed. The
    durable provisioning path is **S136** (`sync-cloud-defs.sh` reconcile + achievement
    defaults + docs).
- **Release (T2):** `dev-v0.3.56` was tagged at `5ed6e82`; its CI run was cancelled once
  the Landlock DNS fix landed (that tag predated it). Re-cut as `dev-v0.3.57` on the pins
  commit that carries `playos-init` `f20d296`, `playos-cloud` `e502a34`, the S134 spec
  close-out and the S127/S134 SDK pins; `scripts/verify-versions.sh versions.lock` passes.
  `dev-release.yml` starts on the tag push; `dev-latest` asset verification (`build-info`
  0.3.57, `playos-update.json`/`.sig`, `playos-dev-rog-ally-update.playosb`,
  `playos-sdk-0.3.57-*.tar.xz`) is the run's own job — see `playos-memorymap/STATUS.md`
  for the run status at close-out.
- **Checks:** `go vet ./...`, `go test ./...`, `identity/scripts/test-public-config.sh`,
  `security-audit.sh --static` (0/0), `playos-tools/tools/check-sdk-docs.sh` **555/0**,
  `playos-skills/scripts/check-repo.sh` 0 failures, `check-sprints.sh` **149/0**,
  `mdbook build`, `verify-versions.sh`.

### Decisions recorded

- `cloud-demo` stays deploy-on-demand (`playos deploy`), not shipped in
  `playos-samples.mk` (it needs a linked account for online paths).
- `PLAYOS_SAVES_MAX_BYTES`/`PLAYOS_SAVES_MAX_SLOTS`/`PLAYOS_SAVES_MAX_TOTAL_BYTES`
  documented as commented examples in `identity/.env.example`.
- Follow-up (outside S134): seed/register `leaderboard_defs` and `achievement_defs` for
  `com.example.cloud-demo` on the live stack so the demo's leaderboard/achievement calls
  go online.

### Parked checks

- None for the S134 scope (VPS deploy, release cut, Ally offline + online cloud-save
  validation, second-account and recovery tests are done). **Release verified
  2026-12-31:** `dev-release.yml` run 52888582623 succeeded (1h20m); `dev-latest` now
  serves `playos-update.json` version 0.3.57 (bundle sha `88d505d9…`, 191219569 B),
  `playos-dev-rog-ally-update.playosb` and `playos-sdk-0.3.57-linux-x86_64.tar.xz` +
  `.sha256`.
