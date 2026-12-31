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

**Status:** 🟡 Specified (2026-12-31) — implementation not started; S127 is done
(2026-12-31).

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
- **Live VPS:** `auth.playos.dev` runs the S126/S133 stack (accountd/web/Caddy/services)
  but **not `savesd`** (no `playos_saves` DB/role, no `PLAYOS_SAVES_DB_PASSWORD`, no
  `/api/v1/saves/*` Caddy route). Deploy is operator-gated.
- **ROG Ally:** slot a `dev-s124-20261230` (libplayos 0.11.0), slot b S125 rollback;
  `/data/games/com.playos.sample-controller-visualizer` 1.0.2 present; `cloud-demo` is
  not in the image `playos-samples` package and must be `playos deploy`ed. SSH
  `root@192.168.0.115` works.
- **Dev release:** latest published `dev-latest` is older than libplayos 0.12.0; no
  `dev-v*` release/image includes S127 yet. CI release workflows are manual/tag-driven;
  check `playos-memorymap/STATUS.md` and `RECIPES/12-tag-driven-release.md`.
- **Local-stack test:** `identity/scripts/test-public-local.sh` seeds/uses one
  contract-test player (`s27-player`); cross-account/tenant isolation is covered only by
  Go handler + Postgres tests. Crash/power-loss injection is not implemented (atomic
  temp+fsync+rename and missing-payload recovery are unit-tested).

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
- **Second-account local stack:** the disposable Compose stack runs contract tests that
  seed `s27-player`; add a second test user through the existing realm/admin/contract
  helpers (or a direct Keycloak test-user seed) and use password grants for both to mint
  separate `playos-device` tokens; assert account B sees 0 slots and gets 404 on account
  A's slot while the same-title tenant2 ticket is also isolated.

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
   pre-deploy backup, `PLAYOS_SAVES_DB_PASSWORD`, `init-cloud-db.sh saves`, compose
   up savesd, Caddy recreate, `public-smoke.sh` (401 check) and `security-audit.sh`
   (0 failures/0 warnings); keep `/var/backups/playos-identity` retention.
3. **Dev release:** cut/publish a `dev-v*` image/release from the S127 pins (libplayos
   0.12.0, `savesd` image in the compose registry is VPS-side; the OS image carries the
   libplayos library and samples); verify `versions.lock`, build-info and SDK export.
4. **Ally validation:** bundle/apply or flash the dev image, deploy `cloud-demo` 1.0.2,
   verify offline local-first save + reboot persistence and, with a linked test profile,
   the online ticket round-trip; record image/bundle/package hashes and never use the
   user's personal account for test data.
5. **Test/robustness follow-ups:** second-user cross-account assertion in
   `test-public-local.sh`; deterministic crash/fault-recovery test for local saves
   (temp/rename/index/payload recovery) without weakening production atomic writes;
   keep stub+evdev builds warning-free.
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
| `playos-cloud` | Live VPS deploy artifacts/evidence (no source needed unless deploy/smoke reveals a fix); `identity/scripts/test-public-local.sh` second-user account/tenant isolation assertions (and any test-user seed helper); docs/self-host runbook updates if deployment reveals gaps. |
| `playos-refdistro` | Dev image/bundle build with libplayos 0.12.0, release cut (`dev-v*` via CI/recipe), Ally bundle/apply evidence, `versions.lock` verification; no kernel/defconfig change. |
| `playos-platform-api` | Only if a test-only fault-injection hook is needed for crash-recovery tests; otherwise test-only changes remain in platform-api tests without API changes. |
| `playos-samples` | No source change expected; `cloud-demo` 1.0.2 deploy/validation evidence on Ally (optional: decide whether to ship it in `playos-samples.mk`). |
| `playos-tools` | Docs/checker updates only if rollout changes commands/limits/evidence (for example documented `PLAYOS_SAVES_MAX_*` notes). |
| `playos-spec` | This sprint + close-out Result/roadmap (and any S127 Result correction). |
| `playos-memorymap` | Close-out STATUS/pins/MODULES/parked checks; record any remaining operator items. |

No change to `playos-shell`, `playos-compositor`, `playos-init`, `playos-runtime`,
`playos-marketplace`, `playos-foundation`, `playos-reference-devices` or kernels.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S134-T1 | Live VPS rollout: pre-deploy backup, `PLAYOS_SAVES_DB_PASSWORD`/`.env`, `init-cloud-db.sh saves`, `docker compose up -d savesd`, recreate Caddy, verify `/api/v1/saves/*` 401 + authenticated round-trip, `public-smoke.sh`, `security-audit.sh`; record evidence and any fixes | `playos-cloud` | not started |
| S134-T2 | Cut/publish dev image + release with libplayos 0.12.0 (`dev-v*` workflow/recipe), verify build-info/pins/SDK export, record artifact hashes | `playos-refdistro` | not started |
| S134-T3 | ROG Ally validation: apply S127 image/bundle (keep rollback slot), `playos deploy cloud-demo`, offline save + reboot persistence, linked test-profile online round-trip, log/HUD evidence and hashes | `playos-refdistro`, `playos-samples` | not started |
| S134-T4 | Test/robustness: second-user cross-account/tenant assertion in `test-public-local.sh`; deterministic local-save crash/fault recovery test; optional `cloud-demo` packaging / `PLAYOS_SAVES_MAX_*` env-example decision; run platform-api/Go/identity/SDK/checker checks | `playos-cloud`, `playos-platform-api`, `playos-tools` | not started |
| S134-T5 | Close-out: Result with live/device/local-stack evidence + parked notes, pins/roadmap/STATUS/MODULES; confirm only optional S130/S131 remain | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `https://auth.playos.dev/api/v1/saves/*` is served by `savesd`: unauthenticated
   request returns 401 JSON, an account ticket from accountd (test user) can
   upload/list/download/conflict/delete a slot, `playos_saves` exists and is included in
   backup discovery, `security-audit.sh` reports 0 failures and `public-smoke.sh` passes.
2. A published dev image/release (`dev-v*`) carries libplayos 0.12.0 and the S127
   library/sample pins; build-info and `versions.lock` agree; the generated SDK exposes
   the five save symbols.
3. On the Ally with the S127 image: `cloud-demo` 1.0.2 runs offline, writes local save
   state, and the save survives a reboot; with a linked test profile the online
   round-trip succeeds. Record image/bundle/package hashes and log/HUD evidence (or an
   exact parked note if the device/linked test account is unavailable).
4. `test-public-local.sh` asserts two-account/tenant isolation for saves; the local save
   state machine has a deterministic crash/fault recovery test that preserves the
   previous payload/index and never corrupts the slot; stub+evdev builds stay
   warning-free; all host/Go/SDK/checker/skills/sprint/mdbook checks pass.
5. Result records evidence, parked checks and pins; STATUS/MODULES/roadmap updated; only
   optional S130/S131 remain in the feature queue.

---

## Test Strategy

- **Live VPS:** pre/post `security-audit.sh` (expect 0 failures/0 warnings), `public-smoke.sh`
  on `auth.playos.dev`, curl probes `/api/v1/saves/probe` (401 JSON), authenticated
  test-user ticket round-trip against the live origin, `psql` check of `playos_saves` and
  backup discovery.
- **Release:** `make ally-build`/bundle/dev-release workflow, `versions.lock` check,
  build-info on the published image, `scripts/export-sdk.sh` and `nm -D` save symbols.
- **Ally:** `playos-dev`/`playos deploy` cloud-demo, launch, log capture for
  queued/synced/conflict paths, reboot persistence check of
  `/data/profiles/.../saves/.../.playos/cloud/saves/`, online linked-test-profile
  round-trip, rollback slot preserved.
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
