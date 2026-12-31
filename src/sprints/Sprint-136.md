# Sprint 136 — Cloud Definitions Provisioning and Achievement Contract Alignment

**Goal:** Make the leaderboard and achievement definitions that a game declares in its
manifest actually reach the cloud services, so `playos_leaderboard_*` and
`playos_achievement_*` go online instead of falling back to `offline:true` (server
`404 unknown_title`). Today the only way in is the admin CLI (`leaderboardd import-def` /
`achievementd import-def`) run by hand, nothing provisions definitions when a package is
published, and the server requires achievement fields (`points`, `target`) that the SDK
validator accepts as optional and that an already-published catalog manifest omits.

**Primary outcome:** a repeatable reconcile path imports `leaderboards`/`achievements`
definitions for every published catalog title into `leaderboard_defs`/`achievement_defs`
(idempotent, dry-run + per-title report, non-zero on failure, covered by the local-stack
rehearsal); the server accepts the achievement shorthand the SDK validator already allows
(`points` defaults to 0, `target` defaults to 1); the spec §3.1/§4.1 text matches the
implemented behavior; the live stack has the `com.example.cloud-demo` definitions and a
recorded Ally online leaderboard + achievement + save round-trip.

**Status:** 🟡 Specified (2026-12-31) — implementation not started. Prerequisite landed:
`playos-samples` `10eb7ae` adds `target: 1` to `cloud-demo`'s `first-run` achievement; the
live VPS already has `com.example.cloud-demo` definitions imported 2026-12-31 (S134
follow-up, see the Result below).

**Sequencing:** Follow-up to S134 (cloud saves rollout). Touches `playos-cloud` (identity
scripts/docs/tests, `internal/achievements` model), `playos-tools` (docs/checker if the
validator wording changes), `playos-spec`, `playos-memorymap`. No shell/compositor/init/
runtime change, no kernel/defconfig/image change, no game-facing API change. The reconcile
script is an operator/admin action (live VPS runs only when authorized).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-marketplace playos-tools playos-samples \
  playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read, in this order: this sprint; `playos-cloud/cmd/leaderboardd/main.go` and
`cmd/achievementd/main.go` (`import-def`), `internal/leaderboards/{model,store,server}.go`,
`internal/achievements/{model,store,server}.go`, `docs/cloud-services-selfhost.md` §P4/§P5,
`identity/scripts/lib.sh` (`compose`, `kc_probe`, `admin_token`),
`identity/scripts/test-public-local.sh`, `docs/identity-vps-deploy.md` §8d;
`playos-marketplace/internal/market/market.go` (`ListPublishedChannel`) and
`migrations/{0001_marketplace.sql,0003_release_channels.sql}`;
`playos-tools/sdk/py/playos_cli/manifest.py`; `playos-spec/src/cloud-services.md` §3/§4 and
the S134 Result (Ally evidence).

### State of the world (verified 2026-12-31)

- **The services already accept definitions from a manifest.** `leaderboardd import-def
  --tenant <t> --title <game-id> --manifest <manifest.json>` and the same CLI on
  `achievementd` (`cmd/*/main.go` `runImport`) parse the manifest (`ParseManifest`),
  validate, and upsert atomically (`UpsertDefinitions`). Upsert is idempotent; changing
  `score_type`/`order`/`min`/`max` on an existing board id is rejected (`conflict`).
  Definitions are keyed by `(tenant, title, board_id|achievement_id)` — per title, not
  per version. The CLI needs the manifest as a file path **inside** the container (compose
  `run --rm --no-deps -v <host-manifest>:/tmp/manifest.json:ro <service> import-def ...`).
  The service entrypoint is the daemon binary, so pass `import-def` as the first argument
  (do **not** repeat `/usr/local/bin/<service>`).
- **Nothing provisions definitions on publish.** Spec §3.1/§4.1 says "The official
  deployment imports definitions from the signed catalog/`.gpk` manifest" — that code does
  not exist. `playos-marketplace` has no leaderboard/achievement handling; `packages`
  stores the full `manifest` JSONB (`internal/market/migrations/0001_marketplace.sql`),
  `status` in `draft|published|unpublished`, channels in `package_channels` (S126).
  `ListPublishedChannel(ctx, "prod")` is the catalog query (`status='published'` + a
  `prod` channel row, `ORDER BY app_id, version`).
- **Live VPS before/after the 2026-12-31 follow-up:** both `leaderboard_defs` and
  `achievement_defs` were empty (no title at all), so every leaderboard/achievement call
  returned `404 unknown_title` and libplayos fell back to local state with
  `offline:true`. After a manual `import-def` of `cloud-demo`'s manifest from
  `/root/cloud-demo-manifest.json`: `leaderboard_defs` = `high` (integer, higher,
  0..1000000) and `fast` (duration_ms, lower, 1..86400000); `achievement_defs` =
  `first-run` (10 pts, target 1) and `score-100` (25 pts, target 100). The temporary
  Keycloak user `s134-test`, its leaderboard/achievement/save rows and the linked Ally
  profile were removed afterwards; definitions stay.
- **Ally online evidence (2026-12-31 08:51 UTC, `cloud-demo` 1.0.2, temporary linked
  profile `u5`):** `submit high 100` → `{"improved":true,"personal_best":100,"rank":1,
  "achieved_at":…}`; `submit high 40` → `{"improved":false,"personal_best":100,…}`;
  `submit fast 4200ms` → `{"improved":true,"personal_best":4200,"rank":1,…}`;
  `get high` → `{"entries":[{"rank":1,"account_id":"…","score":100,"is_me":true,…}],
  "me":{"rank":1,"score":100,…},"total":1}`; `achievements` → `first-run`
  `unlocked:true` with `unlocked_at`, `score-100` `progress:100`, `unlocked:false`;
  saves: `save upload autosave` `status:"synced", version:1, offline:false`,
  list/download `offline:false`, sync `conflicts:0, pending:0`, delete 0. No
  `offline:true` left in the log. The suspected 2 s cloud timeout did not trigger — the
  calls succeeded (`CLOUD_HTTP_WRITE_TIMEOUT_MS 2000` / `READ 5000` in
  `playos-platform-api/src/playos_cloud.c` vs saves' 10 s remains a hardening note, not a
  blocker).
- **Catalog state:** the live marketplace has `com.example.cloud-demo` 1.0.0 and 1.0.1
  published (each with 2 boards + 2 achievements in `manifest`), and no other published
  title declares leaderboards/achievements. 1.0.1's `first-run` achievement has `points`
  but **no `target`** (it was published before the sample fix). The locally fixed 1.0.2
  manifest is not published.
- **Contract mismatch:** `internal/achievements/model.go` `ParseManifest` rejects any
  achievement without both `points` and `target` (`achievement[i] requires points and
  target`, tested in `achievements_test.go`), while the SDK validator
  (`playos-tools/sdk/py/playos_cli/manifest.py` `validate_manifest`) treats both as
  optional (range-checked only when present). A manifest that `playos validate` accepts
  can therefore fail `achievementd import-def` — exactly what happened with the sample
  (`invalid achievement definition: achievement[0] requires points and target`).
- **SDK/tools state:** `playos publish` sends the manifest to marketplaced; the marketplace
  does not inspect `leaderboards`/`achievements` at publish. `playos validate` accepts the
  fixed sample (`manifest ok`, only the legacy `lock_missing` warning).

### Gotchas that will cost hours

- **Compose `run` invocation:** `docker compose --env-file versions.lock --env-file .env
  run --rm --no-deps -v /abs/manifest.json:/tmp/manifest.json:ro leaderboardd import-def
  --tenant playos --title <app-id> --manifest /tmp/manifest.json`. `import-def` is the
  first argument (entrypoint is the daemon binary). The service is `read_only` with a
  `/tmp` tmpfs and runs as uid 65532 — the mounted file must be world-readable (0644).
  `--no-deps` avoids touching running services; `run` creates a throwaway container.
- **Definitions are per `(tenant, title)`** — one import per app id (latest published
  version), not per version; re-import is an upsert. A manifest with no `leaderboards`/
  `achievements` is a no-op (not an error). An empty title list is a success.
- **Achievement defaults:** the published 1.0.1 manifest omits `target` for `first-run`.
  With T2's server default (`target` → 1, `points` → 0 when omitted) the catalog manifest
  imports cleanly; without it the reconcile would fail on the only title that has
  achievements.
- **Marketplace DB access from identity:** the script reads
  `playos_marketplace.packages` via `docker compose exec -T postgres psql -U
  "$POSTGRES_USER" -d playos_marketplace` (the same pattern as `backup-postgres.sh`); never
  prints the manifest (it is not secret, but keep output to counts/ids). Tenants come from
  `PLAYOS_TENANT` (default `playos`) / `PLAYOS_TENANTS`.
- **Temporary accounts/rows on live VPS:** create/delete the Keycloak user through
  `identity/scripts/lib.sh` `admin_token` + `kc_probe` (admin API), and delete the
  user's `leaderboard_entries` / `achievement_progress` / `achievement_unlocks` /
  `save_slots` / `accounts` rows afterwards; never print secrets.
- **Local stack:** `test-public-local.sh` runs a disposable Compose project — the
  reconcile script must honour `lib.sh` (`load_env`, `compose` with
  `PLAYOS_IDENTITY_COMPOSE_FILE`/`PLAYOS_ENV_FILE`) so the rehearsal can call it against
  the test stack.
- **`playos validate` needs the toolkit env:** run it via `playos-tools/sdk/bin/playos`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 136 — Cloud Definitions Provisioning and Achievement Contract
Alignment.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-136.md, cloud-services.md
§3/§4, the S134 Result, playos-cloud docs/cloud-services-selfhost.md §P4/P5 and
docs/identity-vps-deploy.md §8d, playos-cloud/cmd/{leaderboardd,achievementd}/main.go,
internal/{leaderboards,achievements}/{model,store}.go, identity/scripts/lib.sh and
test-public-local.sh, playos-marketplace/internal/market/market.go, and
playos-tools/sdk/py/playos_cli/manifest.py.

WORK ISOLATED: reconcile script + docs + local-stack rehearsal; achievement-definition
defaults (points→0, target→1) with tests; spec wording; close-out. No image/kernel change,
no game API, no UI. Live VPS runs only when authorized; clean up temporary test
accounts/rows.

LOCKED FACTS: import-def works (verified on the live VPS 2026-12-31 for cloud-demo: 2
boards + 2 achievements); nothing provisions definitions on publish; the marketplace
stores the manifest JSONB; the server requires points+target while the SDK validator
treats them as optional; published cloud-demo 1.0.1 omits target for first-run.

DELIVERABLE: sync-cloud-defs.sh (dry-run, --app, per-title report, non-zero on failure,
idempotent) documented in both docs and exercised by test-public-local.sh (publish →
sync → leaderboard submit/get + achievement unlock/progress/list + saves round-trip);
achievement defaults in Go with updated tests; spec §3.1/§4.1 updated; Result, pins,
STATUS/MODULES; exact parked notes only for operator/device-blocked checks.

FIRST ACTIONS: repo status check, then the files above. Commit per repo/task. Run
go vet/test, test-public-config.sh, security-audit.sh --static, test-public-local.sh,
check-sdk-docs.sh, check-sprints.sh, mdbook, verify-versions.sh before finishing.
```

---

## Decisions locked

1. **Reconcile is a script, not a publish hook.** `playos-cloud/identity/scripts/
   sync-cloud-defs.sh` reads the latest published version per `app_id` from
   `playos_marketplace.packages`, and for each title with `leaderboards` or
   `achievements` runs `leaderboardd import-def` / `achievementd import-def` inside a
   throwaway container. Rationale: the services own separate DBs; a publish-time call
   would couple marketplaced to two more services and needs a service credential story;
   a reconcile can be re-run after retries, manual imports and data fixes. Trade-off: an
   operator (or a future timer/UI action) must run it after publishing — documented in
   the runbooks, validated by the local rehearsal.
2. **Missing achievement `points`/`target` default on the server** (`points` → 0,
   `target` → 1 when omitted; explicit `target <= 0`, negative/non-integer `points`,
   unknown fields still rejected). Rationale: the SDK validator accepts them as optional
   and the published catalog already contains such a manifest; the server must accept
   what the publish gate accepts. Trade-off: a typo missing `target` silently becomes an
   unlock-once achievement — acceptable for 0/1 semantics, documented in §4.1.
3. **`playos publish` stays as-is** (no definition import at publish, no validator
   change required by the defaults). The publisher docs gain a note that leaderboard/
   achievement definitions are provisioned on the server from the published manifest.
4. **Optional hardening, decide during T3:** align `CLOUD_HTTP_WRITE_TIMEOUT_MS`/`READ`
   with the saves client (10 s) or add `connect`/read rationale, and/or surface the
   server error code (e.g. `"server_error":"unknown_title"`) in the libplayos offline
   fallback JSON so a game dev can tell "no definitions" from "no network". Not required
   by the acceptance criteria.

---

## Design

```text
published catalog (playos_marketplace.packages, status=published, latest per app_id)
  └─ sync-cloud-defs.sh [--dry-run] [--app <id>]
       ├─ psql: app_id, version, manifest->leaderboards, manifest->achievements
       ├─ temp manifest file (0600, private temp dir, removed on exit)
       ├─ docker compose run --rm --no-deps -v …:ro leaderboardd  import-def --tenant … --title …
       ├─ docker compose run --rm --no-deps -v …:ro achievementd import-def --tenant … --title …
       └─ report: per-title imported/skipped/failed + exit non-zero on failure
local stack: test-public-local.sh → publish fixture package + manifest → sync → defs rows
             → ticket-scoped leaderboard/achievement/save round-trip
```

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | Add `identity/scripts/sync-cloud-defs.sh` (bash 4, `set -euo pipefail`, sources `lib.sh`, `--dry-run`, `--app`, `--tenant`, per-title verdicts, no secrets, exit non-zero on any failure); extend `test-public-config.sh` (`bash -n`, usage/flag checks, no hard-coded secrets); extend `test-public-local.sh` with the publish→sync→definitions→leaderboard/achievement round-trip assertion; `internal/achievements/model.go` default `points` 0 / `target` 1 when omitted + tests (`ParseManifest`, `ValidateDefinition`); `docs/cloud-services-selfhost.md` §P4/§P5 reconcile notes; `docs/identity-vps-deploy.md` runbook subsection. |
| `playos-tools` | Docs/checker only: `docs/cloud-services.md` publisher note (definitions provisioned from the published manifest; until the reconcile runs, leaderboard/achievement calls fall back offline); `check-sdk-docs.sh` tokens if wording changes. No validator change required by locked decision 2; if the docs state the defaults, keep `manifest.py` range checks and tests green. |
| `playos-spec` | This sprint; `cloud-services.md` §3.1/§4.1 (official deployment provisions via the catalog reconcile; `points` default 0, `target` default 1, explicit `target > 0`, points integer 0..1000); Result/roadmap at close-out. |
| `playos-platform-api` | Only if T3 hardening is chosen (timeout alignment and/or `server_error` in the offline fallback JSON) with host tests; otherwise no change. |
| `playos-samples` | No change (the `first-run` `target: 1` fix landed in `10eb7ae`). |
| `playos-refdistro` | Pins only (`versions.lock`) at close-out if `playos-cloud`/`platform-api` moved; no image/kernel change. |
| `playos-memorymap` | STATUS/MODULES + gotcha update if a new trap is found (e.g. definition defaults / reconcile usage). |

No change to `playos-shell`, `playos-compositor`, `playos-init`, `playos-runtime`,
`playos-marketplace`, `playos-foundation`, `playos-reference-devices` or kernels.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S136-T1 | Add `identity/scripts/sync-cloud-defs.sh` (source = latest published manifest per app in `playos_marketplace.packages`, `leaderboardd|achievementd import-def` via compose run + mounted temp manifest, `--dry-run`/`--app`/`--tenant`, per-title report, idempotent, exit non-zero on failure, cleanup temp); `test-public-config.sh` checks; documentation in `cloud-services-selfhost.md` and `identity-vps-deploy.md`; local-stack rehearsal in `test-public-local.sh` (publish fixture → sync → defs rows → ticket round-trip for leaderboards/achievements/saves) | `playos-cloud` | not started |
| S136-T2 | Achievement definition defaults in `internal/achievements`: missing `points` → 0, missing `target` → 1, explicit `target > 0`/`points` bounds still enforced; update `ParseManifest`/`ValidateDefinition` + unit tests (missing target accepted with 1, explicit 0 still rejected, conflicting update rules unchanged); spec §4.1 wording; keep the SDK validator and `playos validate` samples green | `playos-cloud`, `playos-spec`, `playos-tools` | not started |
| S136-T3 | Docs + optional hardening: publisher note in `playos-tools/docs/cloud-services.md`; decide and (if chosen) implement `CLOUD_HTTP_WRITE_TIMEOUT_MS`/`READ` alignment and/or `server_error` in the libplayos offline fallback JSON with host tests; keep `check-sdk-docs.sh`/SDK tests green | `playos-tools`, `playos-platform-api`, `playos-cloud` | not started |
| S136-T4 | Verification/close-out: run the reconcile against the live VPS (idempotent; `com.example.cloud-demo` already imported 2026-12-31; no changes, no side effects, `public-smoke.sh`/`security-audit.sh` green), optional Ally re-check if authorized (cloud-demo online leaderboard/achievement/saves), Result with evidence, pins, roadmap/STATUS/MODULES | `playos-cloud`, `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `sync-cloud-defs.sh` imports leaderboard and achievement definitions for every
   published title whose manifest declares them (idempotent; `--dry-run` prints the plan
   without running containers; `--app` filters; report is per title; exit code non-zero if
   any title fails), and `test-public-local.sh` covers publish → sync → definitions rows
   → ticket-scoped leaderboard submit/get + achievement unlock/progress/list + save
   round-trip on the disposable stack.
2. A manifest accepted by `playos validate` with an achievement omitting `target`/`points`
   imports successfully (`target` defaults to 1, `points` to 0); explicit invalid values
   are still rejected; Go tests cover both; spec §3.1/§4.1 states the rule and the
   official-deployment reconcile.
3. Live VPS: the reconcile run is a no-op/clean over the already-imported
   `com.example.cloud-demo` definitions (`high`/`fast`, `first-run`/`score-100`),
   `public-smoke.sh` passes and `security-audit.sh` reports no new failures; the
   2026-12-31 Ally online round-trip is recorded in the Result (no test residue).
4. Docs updated (`cloud-services-selfhost.md`, `identity-vps-deploy.md`,
   `playos-tools/docs/cloud-services.md`); `go vet ./...`, `go test ./...`,
   `test-public-config.sh`, `test-public-local.sh`, `security-audit.sh --static`,
   `check-sdk-docs.sh`, `check-sprints.sh`, `mdbook`, `verify-versions.sh` pass; Result,
   pins, STATUS/MODULES updated.

---

## Test Strategy

- **Host/Go:** `go vet ./...`, `go test ./...` incl. new `ParseManifest` default cases
  (missing target → 1, missing points → 0, explicit 0 target rejected, explicit bounds
  kept), `bash -n` on new script, `shellcheck`-style hygiene where the repo already does
  it.
- **Local stack:** `test-public-local.sh` (disposable Compose) publishes/inserts a fixture
  package with leaderboards+achievements, runs `sync-cloud-defs.sh` against it, asserts
  `leaderboard_defs`/`achievement_defs` rows and runs a ticket-scoped round-trip
  (`POST …/scores`, `GET …/{board}`, `POST …/unlock`, `POST …/progress`,
  `GET …/achievements`) plus the existing saves/account checks.
- **Live VPS (operator-gated):** run the script with `--dry-run` then for real; verify
  rows and that nothing was dropped; `public-smoke.sh https://auth.playos.dev`;
  `security-audit.sh`; no new failures/warnings.
- **Ally (optional, authorized):** temporary linked profile + temporary Keycloak user,
  `cloud-demo` 1.0.2 → online leaderboard/achievement/saves log, then unlink/delete and
  remove test rows (same cleanup pattern as S134).

---

## Risks

| Risk | Mitigation |
|---|---|
| Live VPS reconcile touches definitions of other titles unexpectedly | Script only upserts from published manifests; dry-run first; report per title; definitions are idempotent and per title. |
| Server default hides bad manifests | Explicit invalid values still rejected; defaults limited to 0/1 semantics; spec and validator range checks stay. |
| Compose `run` leaves containers or fails on mounted file perms | `--rm --no-deps`, 0644 temp file in a private temp dir, cleanup trap; script reports failures and exits non-zero. |
| Local-stack rehearsal drifts from VPS | Script uses `lib.sh` compose/env helpers; tested in `test-public-local.sh` and run on the VPS in T4. |
| Scope creep into a publish-time hook or admin UI | Locked decision 1: reconcile script only; a publish-time hook/admin UI is a later sprint. |
