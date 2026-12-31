# Sprint 136 — Cloud Definitions Provisioning and Achievement Contract Alignment

**Goal:** Make the leaderboard and achievement definitions that a game declares in its
manifest reach the cloud services, so `playos_leaderboard_*` and `playos_achievement_*`
go online instead of falling back to `offline:true` (server `404 unknown_title`). Today
the only way in is the admin CLI (`leaderboardd import-def` / `achievementd import-def`)
run by hand, nothing provisions definitions when a package is published, and the server
requires fields (`leaderboards[].min`/`max`, `achievements[].points`/`target`) that the
SDK validator and the manifest JSON schema treat as optional — one already-published
catalog manifest omits `target`.

**Primary outcome:** a repeatable reconcile path imports `leaderboards`/`achievements`
definitions for every published catalog title (idempotent, `--dry-run`, `--app` filter,
per-title report, non-zero exit on failure, covered by the local-stack rehearsal); the
publish gate (SDK validator + schema) requires the fields the server requires; the
server accepts legacy achievement definitions without `points`/`target` (defaults 0/1);
the spec §3.1/§4.1 and the runbooks match; the live stack has the `com.example.cloud-demo`
definitions and the recorded 2026-12-31 Ally online round-trip.

**Status:** ✅ Done (2026-12-31). Implemented across `playos-cloud` `b41ebf3`/`1c627a2`,
`playos-tools` `1c76d1e`, `playos-platform-api` `c151656`, this spec close-out (schema
required lists + `cloud-services.md` §3.1/§4.1), `playos-refdistro` pins and
`playos-memorymap`. Prerequisite `playos-samples` `10eb7ae` (`first-run` `target: 1`).

**Sequencing:** Follow-up to S134 (cloud saves rollout). Touches `playos-cloud`
(`identity/scripts`, `docs`, `internal/achievements`, `internal/leaderboards` tests),
`playos-tools` (validator, schema copy, docs/checker/tests), `playos-platform-api` (only
the timeout alignment in T3), `playos-spec`, `playos-memorymap`; `playos-refdistro` pins
only. No shell/compositor/init/runtime change, no kernel/defconfig/image change, no
game-facing API change. The reconcile script is an operator/admin action (live VPS runs
only when authorized).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-marketplace playos-tools playos-samples \
  playos-platform-api playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read, in this order: this sprint; `playos-cloud/cmd/leaderboardd/main.go` and
`cmd/achievementd/main.go` (`import-def`), `internal/leaderboards/{model,store,server}.go`,
`internal/achievements/{model,store,server}.go`, `internal/achievements/achievements_test.go`,
`docs/cloud-services-selfhost.md` §P4/§P5, `docs/identity-vps-deploy.md` §8d,
`identity/scripts/lib.sh` (`compose`, `load_env`, `load_defaults`, `kc_probe`,
`admin_token`), `identity/scripts/test-public-local.sh` (saves round-trip ~lines 240-325,
publisher/CLI fixture ~lines 528-790), `identity/scripts/security-audit.sh` (bash -n),
`identity/scripts/test-public-config.sh`; `playos-marketplace/internal/market/market.go`
(`ListPublishedChannel`, `packages.manifest`), `migrations/0001_marketplace.sql`,
`0003_release_channels.sql`; `playos-tools/sdk/py/playos_cli/manifest.py`
(`_validate_cloud`), `manifest.py` `validate_manifest` callers (`package.py:381`,
`cli.py:607`), `playos-tools/sdk/tests/test_playos_cli.py` (`test_cloud_arrays`);
`playos-spec/schemas/game-manifest-v1.json` and its copy under
`playos-tools/sdk/py/playos_cli/schemas/` (if present); `playos-tools/docs/cloud-services.md`
§Manifest; `playos-spec/src/cloud-services.md` §3/§4 and the S134 Result.

### State of the world (verified 2026-12-31)

- **Import CLI exists and works.** `leaderboardd import-def --tenant <t> --title <id>
  --manifest <file>` and `achievementd import-def …` (`cmd/*/main.go` `runImport`) parse
  the manifest (`ParseManifest`), validate, and upsert atomically (`UpsertDefinitions`).
  Upsert is idempotent; changing `score_type`/`order`/`min`/`max` on an existing board id
  is rejected (`conflict`). Definitions are keyed by `(tenant, title, board_id /
  achievement_id)` — per title, not per version. The container `ENTRYPOINT` is the daemon
  binary, so the command is `… run --rm --no-deps -T -v /abs/manifest.json:/tmp/manifest.json:ro
  leaderboardd import-def --tenant playos --title <app> --manifest /tmp/manifest.json`
  (a mounted file is required; the service is `read_only` with a `/tmp` tmpfs and runs as
  uid 65532 → host file must be 0644). `playos-cloud/docs/cloud-services-selfhost.md`
  §P4/§P5 currently documents the **wrong** form `run … leaderboardd
  /usr/local/bin/leaderboardd import-def …` — with the ENTRYPOINT that passes
  `/usr/local/bin/leaderboardd` as `argv[1]`, `main()` does not see `import-def` and
  starts the server instead. Fix the docs in T1.
- **Nothing provisions definitions on publish.** Spec §3.1/§4.1 ("the official
  deployment imports definitions from the signed catalog/`.gpk` manifest") is not
  implemented. `playos-marketplace` has no leaderboard/achievement code; the HTTP publish
  handler stores the `.gpk`'s `manifest` JSONB in `packages` (`app_id`, `version`,
  `status` draft/published/unpublished, `manifest` JSONB, `published_at`), channels in
  `package_channels`; the catalog reads `ListPublishedChannel(ctx, "prod")`
  (`status='published'` + prod channel row, `ORDER BY app_id, version`; the worker
  collapses to the latest version). The publish gate is the SDK: `playos pkg package`
  (`package.py:381`) and `playos validate` (`cli.py:607`) run
  `manifest.validate_manifest`; marketplaced itself does not inspect
  `leaderboards`/`achievements`.
- **Live state.** On 2026-12-31 the live `playos_leaderboards.leaderboard_defs` and
  `playos_achievements.achievement_defs` were **empty** (no title at all), so every
  leaderboard/achievement call returned `404 unknown_title` and libplayos fell back to
  local state (`offline:true`). After a manual `import-def` of the fixed `cloud-demo`
  manifest: `leaderboard_defs` = `high` (integer, higher, 0..1000000), `fast`
  (duration_ms, lower, 1..86400000); `achievement_defs` = `first-run` (10 pts, target 1),
  `score-100` (25 pts, target 100). Live catalog currently has `com.example.cloud-demo`
  1.0.0 and 1.0.1 published (2 boards + 2 achievements each) and no other published title
  with cloud definitions; 1.0.1's `first-run` has `points` but **no `target`** (published
  before the `10eb7ae` fix); 1.0.2 is not published.
- **Ally online evidence (2026-12-31 08:51 UTC, `cloud-demo` 1.0.2, temporary linked
  profile `u5` + temporary Keycloak user, removed afterwards):** `submit high 100` →
  `{"improved":true,"personal_best":100,"rank":1,…}`; `submit high 40` →
  `{"improved":false,"personal_best":100,…}`; `submit fast 4200ms` →
  `{"improved":true,"personal_best":4200,"rank":1,…}`; `get high` →
  `{"entries":[{"rank":1,"account_id":"…","score":100,"is_me":true,…}],"me":{…},
  "total":1}`; `achievements` → `first-run` `unlocked:true` with `unlocked_at`,
  `score-100` `progress:100`, `unlocked:false`; saves `status:"synced", version:1,
  offline:false`; no `offline:true` left in the log. The 2 s write timeout did not
  trigger.
- **Contract mismatch (both arrays).** Server `ParseManifest` requires
  `leaderboards[].min` + `max` (`leaderboard[i] requires min and max`) and
  `achievements[].points` + `target` (`achievement[i] requires points and target`).
  The SDK validator (`playos-tools/sdk/py/playos_cli/manifest.py` `_validate_cloud`) and
  the JSON schema (`playos-spec/schemas/game-manifest-v1.json`: leaderboard `required`
  = id/name/score_type/order, achievement `required` = id/name/description) treat all
  four as optional (range-checked only when present). `achievements_test.go` has explicit
  `"missing points"` / `"missing target"` invalid cases. `leaderboards` has no published
  manifest without `min`/`max`; `achievements` does (cloud-demo 1.0.1 `first-run`), and
  the sample omitted `target` until `10eb7ae`.
- **Docs state.** `playos-tools/docs/cloud-services.md` §Manifest shows a `first-run`
  example without `target`, states "Import the same definitions on the service side
  (`leaderboardd import-def manifest.json`, …)" (no flags/tenant/container mount) and
  "Calls are bounded (write ≤ 2 s, read ≤ 5 s)"; `check-sdk-docs.sh` tokens include
  `validate-manifest.py`, `leaderboards`, `achievements`, `cloud-demo` (no timeout token).
  `playos-platform-api/src/playos_cloud.c` has `CLOUD_HTTP_WRITE_TIMEOUT_MS 2000`,
  `CLOUD_HTTP_READ_TIMEOUT_MS 5000` (+ `CURLOPT_CONNECTTIMEOUT_MS 2000`), while the saves
  client uses 10 s (`SV_HTTP_WRITE_MS`/`SV_HTTP_READ_MS`); `test_cloud.c` asserts no
  timeout constants.
- **Test harness.** `identity.yml` CI runs `test-public-config.sh` and
  `security-audit.sh --static` (which runs `bash -n "$IDENTITY_DIR"/scripts/*.sh`, so a
  new script is syntax-checked automatically); `test-public-local.sh` is a local/manual
  disposable Compose rehearsal (project `playos-public-test`, `PLAYOS_ENV_FILE`/
  `PLAYOS_IDENTITY_COMPOSE_FILE` exported to child scripts; it already publishes a
  signed `com.example.rehearsal` 1.0.0 fixture through `playos publish` and has a
  ticket→saves round-trip python block with `s27-player`/`s27-default` password grants
  and `POST /api/v1/tickets`). `test-public-config.sh` checks `.env.example` keys,
  Caddyfile order, realm render, theme assets and script hygiene — it is the place for
  `sync-cloud-defs.sh` usage/`--help` smoke checks.

### Gotchas that will cost hours

- **Compose `run` invocation:** `docker compose --env-file versions.lock --env-file .env
  run --rm --no-deps -T -v /abs/manifest.json:/tmp/manifest.json:ro leaderboardd
  import-def --tenant playos --title <app-id> --manifest /tmp/manifest.json`. Never
  repeat the binary path after the service name (ENTRYPOINT is the daemon). Mounted file
  must be world-readable (0644); use a private temp dir + `trap` cleanup; `--no-deps`
  avoids touching running services.
- **Definitions are per `(tenant, title)`** — one import per app id, not per version;
  re-import is an upsert. Titles with no `leaderboards`/`achievements` are a skip, not an
  error; an empty title list is success. `import-def` errors if `--tenant` is not in the
  container's `PLAYOS_TENANTS` (from `identity/.env`, `playos=…`).
- **Latest version selection:** the catalog collapses multiple versions per app to the
  newest; the reconcile must pick the latest published version per `app_id` (dotted
  numeric version compare — GNU `sort -V`, mirroring the marketplace worker's compare;
  break ties with `published_at`). Use the whole `manifest` JSONB for that version so
  `ParseManifest`'s `id`-equals-title check stays real.
- **published 1.0.1 lacks `target`:** without the achievement defaults in T2 the
  reconcile fails on `com.example.cloud-demo` (its latest published version is 1.0.1).
- **Marketplace DB access from identity:** `docker compose exec -T postgres psql -U
  "$POSTGRES_USER" -d playos_marketplace` (pattern used by `backup-postgres.sh`); the
  script must use `lib.sh`'s `compose` helper so the rehearsal's
  `PLAYOS_IDENTITY_COMPOSE_FILE`/`PLAYOS_ENV_FILE` are honoured.
- **The SDK schema has two copies and a pinned hash (check before editing):**
  `playos-spec/schemas/game-manifest-v1.json` and the package copy under
  `playos-tools/sdk/py/playos_cli/schemas/game-manifest-v1.json` must stay
  byte-identical, and `manifest.py` `SCHEMA_SHA256` pins the copy's hash —
  `test_bundled_schema_hash_and_equality` asserts both the pin and the byte equality.
  Update the copy, the spec schema and the `SCHEMA_SHA256` value in the same commit.
- **Temporary accounts/rows on the live VPS:** create/delete via `lib.sh` `admin_token` +
  `kc_probe`; delete the user's `leaderboard_entries`, `achievement_progress`,
  `achievement_unlocks`, `save_slots`, `accounts` rows afterwards; never print secrets.
  `docker compose run` creates a throwaway container; `docker compose run --rm` on the
  live stack does not restart running services (use `--no-deps`).
- **`playos validate` / `playos pkg package` need the SDK env:** run via
  `playos-tools/sdk/bin/playos`; `validate-manifest.py` in `check-sdk-docs.sh` tokens is
  a literal doc token — do not rename the doc wording without updating the checker list.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 136 — Cloud Definitions Provisioning and Achievement Contract
Alignment.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-136.md, cloud-services.md
§3/§4, the S134 Result, playos-cloud docs/cloud-services-selfhost.md §P4/§P5 and
docs/identity-vps-deploy.md §8d, playos-cloud/cmd/{leaderboardd,achievementd}/main.go,
internal/{leaderboards,achievements}/{model,store}.go, identity/scripts/{lib.sh,
test-public-local.sh,test-public-config.sh,security-audit.sh},
playos-marketplace/internal/market/market.go, playos-tools/sdk/py/playos_cli/manifest.py,
playos-tools/sdk/tests/test_playos_cli.py, playos-spec/schemas/game-manifest-v1.json and
playos-tools/docs/cloud-services.md.

WORK ISOLATED: reconcile script + docs + local-stack rehearsal; achievement definition
defaults + SDK/schema required-field alignment with tests; timeout alignment; spec
wording; close-out. No image/kernel change, no game API, no UI. Live VPS runs only when
authorized; clean up temporary test accounts/rows.

LOCKED FACTS: import-def works (verified live 2026-12-31: cloud-demo 2 boards + 2
achievements); the selfhost docs show a wrong compose-run command (binary path after
service name starts the server); nothing provisions definitions on publish; the
marketplace stores the manifest JSONB; the server requires leaderboard min/max and
achievement points/target while the SDK validator/schema make them optional; published
cloud-demo 1.0.1 omits target for first-run.

DELIVERABLE: sync-cloud-defs.sh (dry-run, --app, --tenant, per-title report, non-zero on
failure, idempotent) documented in the selfhost + VPS runbooks and exercised by
test-public-local.sh (fixture manifest with leaderboards/achievements → publish → sync →
defs rows → ticket round-trip for leaderboards/achievements plus existing saves);
achievement defaults (points→0, target→1) in Go with updated tests; SDK validator + JSON
schema require leaderboards min/max and achievements points/target with test updates;
CLOUD_HTTP_WRITE/READ timeouts aligned with saves and doc line updated; spec §3.1/§4.1
updated; Result, pins, STATUS/MODULES; exact parked notes only for operator/device-blocked
checks.

FIRST ACTIONS: repo status check, then the files above. Commit per repo/task. Run
go vet/test, test-public-config.sh, security-audit.sh --static, test-public-local.sh,
SDK tests, check-sdk-docs.sh, check-sprints.sh, mdbook, verify-versions.sh before
finishing.
```

---

## Decisions locked

1. **Reconcile is a script, not a publish hook.** `playos-cloud/identity/scripts/
   sync-cloud-defs.sh` reads the latest published version per `app_id` from
   `playos_marketplace.packages` and, for each title whose manifest has `leaderboards` or
   `achievements`, runs `leaderboardd import-def` / `achievementd import-def` in a
   throwaway container. Rationale: the services own separate DBs; a publish-time call
   would couple marketplaced to two more services and needs a service-credential story;
   a reconcile can be re-run after retries, manual imports and data fixes. Trade-off: an
   operator (or a future timer/UI action) must run it after publishing — documented in
   the runbooks and validated by the local rehearsal.
2. **Server defaults for legacy achievement definitions:** `achievements.ParseManifest`
   treats an omitted `points` as 0 and an omitted `target` as 1; explicit values are still
   validated (`points` integer ≥ 0, `target > 0` finite). Rationale: the already-published
   `cloud-demo` 1.0.1 manifest omits `target` and the "unlock-once" semantics make 1 the
   natural default; this keeps old catalog manifests importable. Leaderboards get **no**
   defaults: a board without `min`/`max` has no safe bound and no published manifest
   lacks them.
3. **The publish gate gets stricter, not looser.** The SDK validator
   (`manifest.py` `_validate_cloud`) and `game-manifest-v1.json` require
   `leaderboards[].min`/`max` and `achievements[].points`/`target` (both copies of the
   schema), so new packages fail `playos validate`/`playos pkg package` early and the
   server never needs to guess. The server remains a superset (T2 defaults) for legacy
   manifests. `cloud-demo` already conforms (`10eb7ae`) and the docs example is fixed.
4. **Timeout alignment (T3, required):** raise `CLOUD_HTTP_WRITE_TIMEOUT_MS` from 2000 to
   10000 and `CLOUD_HTTP_READ_TIMEOUT_MS` from 5000 to 10000 in `playos_cloud.c` to match
   the saves client (`SV_HTTP_WRITE_MS`/`READ_MS`), keep `CURLOPT_CONNECTTIMEOUT_MS 2000`,
   and update the `playos-tools/docs/cloud-services.md` bound sentence. Low risk, removes
   a flaky first-TLS-handshake path. No new fallback JSON field (e.g. `server_error`) in
   this sprint; record it as a future idea.

---

## Design

```text
published catalog (playos_marketplace.packages, status='published', latest version per app_id)
  └─ sync-cloud-defs.sh [--dry-run] [--app <id>] [--tenant <tenant>]
       ├─ psql: app_id, version, published_at, manifest (latest version picked with sort -V)
       ├─ skip titles without leaderboards/achievements (reported "skipped")
       ├─ temp dir (mktemp -d, trap cleanup) + manifest.json 0644
       ├─ compose run --rm --no-deps -T -v <tmp>/manifest.json:/tmp/manifest.json:ro \
       │     leaderboardd  import-def --tenant <t> --title <app> --manifest /tmp/manifest.json
       ├─ compose run --rm --no-deps -T -v … achievementd import-def --tenant <t> --title <app> …
       └─ report per title (imported N boards / M achievements, skipped, failed) + exit non-zero on any failure
local stack: test-public-local.sh → fixture manifest with leaderboards/achievements → publish →
             sync-cloud-defs.sh → defs rows → ticket round-trip (leaderboards + achievements + saves)
```

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | **T1:** `identity/scripts/sync-cloud-defs.sh` (bash, `set -euo pipefail`, sources `lib.sh`, `load_env`/`load_defaults`, uses `compose`; reads `playos_marketplace.packages` via `compose exec -T postgres psql`; `--dry-run`, `--app`, `--tenant`; per-title verdicts; temp dir + trap; exit non-zero on failure; no secrets printed). Fix the wrong `import-def` command in `docs/cloud-services-selfhost.md` §P4/§P5 and add the reconcile usage; add `identity-vps-deploy.md` §8d (or a new §8e) reconcile subsection. Extend `test-public-config.sh` with `sync-cloud-defs.sh --help`/usage and non-destructive checks; extend `test-public-local.sh`: add `leaderboards` + `achievements` to the `com.example.rehearsal` fixture manifest, run `sync-cloud-defs.sh` after publish, assert `leaderboard_defs`/`achievement_defs` rows, then ticket round-trip (`POST /api/v1/tickets` `service=leaderboards|achievements`, `POST …/scores`, `GET …/{board}`, `POST …/unlock`, `POST …/progress`, `GET …/achievements`) with `s27-player`. **T2:** `internal/achievements/model.go` `ParseManifest` defaults (`points`→0, `target`→1 when omitted, explicit values still validated); update `achievements_test.go` (`missing points`/`missing target` become accepted-with-defaults cases; add explicit 0/negative/NaN target still rejected). |
| `playos-tools` | **T2:** `sdk/py/playos_cli/manifest.py` `_validate_cloud`: require `min`/`max` on leaderboards and `points`/`target` on achievements (`invalid_cloud` errors); update `sdk/tests/test_playos_cli.py` (`test_cloud_arrays`: valid cases carry the fields; add missing-field cases; existing `bad_points`/`bad_ach` cases still invalid); update both `game-manifest-v1.json` copies (`required` lists) and the pinned `manifest.py` `SCHEMA_SHA256` (the hash test). **T3:** `docs/cloud-services.md` §Manifest: `first-run` example gains `"target": 1`, correct `import-def` usage line (flags + compose run + tenant), timeout sentence now `write ≤ 10 s, read ≤ 10 s`; `tools/check-sdk-docs.sh` tokens if wording tokens change (keep `validate-manifest.py`, `leaderboards`, `achievements`, `cloud-demo`, `saves`, `conflict`). |
| `playos-platform-api` | **T3:** `src/playos_cloud.c` `CLOUD_HTTP_WRITE_TIMEOUT_MS` 2000→10000, `CLOUD_HTTP_READ_TIMEOUT_MS` 5000→10000 (connect stays 2000); host CTest (`test_cloud`/`test_cloud_saves` 12/12) + stub/evdev warning-free. |
| `playos-spec` | `cloud-services.md` §3.1/§4.1: publish gate requires board `min`/`max` and achievement `points`/`target`; server defaults for legacy achievements (`points` 0, `target` 1) and no leaderboard defaults; official deployment provisions via the catalog reconcile (`sync-cloud-defs.sh`); `schemas/game-manifest-v1.json` required lists; this sprint + Result/roadmap at close-out. |
| `playos-samples` | No source change (`10eb7ae` already fixed `cloud-demo`). |
| `playos-refdistro` | Pins only at close-out (`versions.lock`: cloud/tools/spec/platform-api if moved); no image/kernel change. |
| `playos-memorymap` | STATUS/MODULES + gotcha G-060 update at close-out (correct the documented compose-run form; record reconcile usage; update the `manifest.py` schema SHA `447c150b…` mention in `MODULES/sdk.md` and its `.mkdocs-docs` copy when the schema changes). |

No change to `playos-shell`, `playos-compositor`, `playos-init`, `playos-runtime`,
`playos-marketplace`, `playos-foundation`, `playos-reference-devices` or kernels.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S136-T1 | **Reconcile + docs + rehearsal:** `identity/scripts/sync-cloud-defs.sh` (`compose` helper, `--dry-run`/`--app`/`--tenant`, latest published manifest per app via `psql` + `sort -V`, skip empty, mount temp manifest 0644, per-title report, exit non-zero on failure, trap cleanup); correct `docs/cloud-services-selfhost.md` §P4/§P5 `import-def` command and add the reconcile; add `docs/identity-vps-deploy.md` reconcile subsection; `test-public-config.sh` usage checks; `test-public-local.sh` fixture manifest with leaderboards+achievements → publish → `sync-cloud-defs.sh` → DB rows → ticket round-trip for leaderboards/achievements (+ existing saves); `go test ./...`/`go vet ./...` green | `playos-cloud` | done 2026-12-31 |
| S136-T2 | **Contract alignment:** `internal/achievements` `ParseManifest` defaults (`points`→0, `target`→1 when omitted; explicit invalid values still rejected) + `achievements_test.go` updates; SDK validator `_validate_cloud` requires leaderboard `min`/`max` and achievement `points`/`target`; `game-manifest-v1.json` `required` lists updated in both copies + `manifest.py` `SCHEMA_SHA256` pin; `sdk/tests/test_playos_cli.py` cases; spec §3.1/§4.1 wording; `playos validate` on all samples/templates green | `playos-cloud`, `playos-tools`, `playos-spec` | done 2026-12-31 |
| S136-T3 | **Docs + timeout alignment:** `playos_cloud.c` `CLOUD_HTTP_WRITE_TIMEOUT_MS`/`READ` → 10 s; `playos-tools/docs/cloud-services.md` example (`target: 1`), `import-def` usage line, timeout sentence; `check-sdk-docs.sh` tokens; platform-api CTest + evdev/stub clean | `playos-platform-api`, `playos-tools` | done 2026-12-31 |
| S136-T4 | **Verification/close-out:** run `sync-cloud-defs.sh --dry-run` then real on the live VPS (idempotent over the already-imported `com.example.cloud-demo` defs, no side effects, `public-smoke.sh`/`security-audit.sh` green); optional Ally re-check only if authorized; Result with evidence; pins; roadmap/STATUS/MODULES/G-060 | `playos-cloud`, `playos-spec`, `playos-refdistro`, `playos-memorymap` | done 2026-12-31 |

---

## Acceptance Criteria (exit)

1. `sync-cloud-defs.sh` imports leaderboard and achievement definitions for every
   published title whose manifest declares them: `--dry-run` prints the plan without
   running containers, `--app` filters, per-title report, idempotent, exit code non-zero
   on any failure, temp files cleaned; the documented commands in
   `cloud-services-selfhost.md` and `identity-vps-deploy.md` are the working form; the
   disposable local stack covers publish → sync → definitions rows → ticket-scoped
   leaderboard submit/get + achievement unlock/progress/list + save round-trip in
   `test-public-local.sh`.
2. `playos validate` / `playos pkg package` reject a manifest whose leaderboard lacks
   `min`/`max` or whose achievement lacks `points`/`target`; the JSON schema (both copies)
   matches; the server accepts a legacy achievement definition without `points`/`target`
   (defaults 0/1) while still rejecting explicit `target <= 0`, negative points, bad
   slugs/icons; Go and SDK tests cover both; `cloud-demo` and all samples/templates
   validate clean.
3. Live VPS: the reconcile run over the already-imported `com.example.cloud-demo`
   definitions is a clean no-op (2 boards, 2 achievements still present, no dropped rows,
   no test residue); `public-smoke.sh https://auth.playos.dev` passes;
   `security-audit.sh` reports 0 new failures/warnings; the 2026-12-31 Ally online
   round-trip is recorded in the Result.
4. Cloud timeouts are 10 s write/read (`playos_cloud.c`), docs state them, and
   `test_cloud`/`test_cloud_saves` (12/12) + stub/evdev builds pass.
5. Docs (`cloud-services-selfhost.md`, `identity-vps-deploy.md`,
   `playos-tools/docs/cloud-services.md`, spec §3.1/§4.1) updated; `go vet ./...`,
   `go test ./...`, `test-public-config.sh`, `test-public-local.sh` (local),
   `security-audit.sh --static`, SDK tests, `check-sdk-docs.sh`, `check-sprints.sh`,
   `mdbook`, `verify-versions.sh` pass; Result, pins, STATUS/MODULES updated.

---

## Test Strategy

- **Go:** `go vet ./...`, `go test ./...` including new `ParseManifest` default cases
  (missing target → 1, missing points → 0, explicit 0 target rejected, explicit bounds
  kept, duplicate/over-long still rejected).
- **SDK:** `test_playos_cli.py` `test_cloud_arrays` extended (missing `min`/`max`/
  `points`/`target` → `invalid_cloud`; valid manifest was stable), `sdk/bin/playos
  validate` over `playos-samples/*` and `playos-tools/templates/*`; `check-sdk-docs.sh`
  tokens unchanged/passing.
- **Local stack (manual, Docker):** `test-public-local.sh` with the extended fixture
  manifest — publish via `playos publish`, run `sync-cloud-defs.sh`, assert
  `leaderboard_defs`/`achievement_defs` rows, mint `leaderboards`/`achievements` tickets
  for `s27-player`, exercise `POST …/scores`, `GET …/{board}`, `POST …/unlock`,
  `POST …/progress`, `GET …/achievements`, plus the existing saves/isolation checks.
- **Live VPS (operator-gated):** `sync-cloud-defs.sh --dry-run` then real run; verify
  rows unchanged; `public-smoke.sh`, `security-audit.sh`, `backup-postgres.sh` not needed
  (no schema change).
- **Ally (optional, authorized):** temporary linked profile + temporary Keycloak user,
  `cloud-demo` 1.0.2 → online leaderboard/achievement/saves log, then unlink/delete and
  remove test rows (same cleanup pattern as S134).

---

## Risks

| Risk | Mitigation |
|---|---|
| Live reconcile unexpectedly changes another title's definitions | Script only upserts from published manifests; dry-run first; per-title report; definitions are idempotent and per title; conflict on `score_type`/`order`/`min`/`max` change is reported as failure, not silent. |
| Server defaults hide bad manifests | Explicit invalid values remain rejected; the SDK validator/schema now require the fields for new publishes; defaults documented and covered by tests. |
| Compose `run` leaves containers or fails on permissions | `--rm --no-deps -T`, 0644 temp file in a private temp dir, `trap` cleanup, non-zero exit + per-title failure line. |
| Rehearsal drifts from the VPS command | Script uses `lib.sh` `compose` (env-file/compose-file overrides) and is exercised by `test-public-local.sh` + run on the VPS in T4. |
| SDK schema copies/pin drift | Both `game-manifest-v1.json` copies plus `manifest.py` `SCHEMA_SHA256` are updated in the same commit; `test_bundled_schema_hash_and_equality` fails on drift. |
| Scope creep into publish-time hook / admin UI | Locked decision 1: reconcile script only; publish hook/admin UI is a later sprint. |

---

## Result (2026-12-31)

**Status: done.** Implemented across `playos-cloud` `b41ebf3` (achievement defaults) and
`1c627a2` (reconcile script/docs/rehearsal), `playos-tools` `1c76d1e` (validator/schema/
docs/timeout doc), `playos-platform-api` `c151656` (timeouts), this spec close-out
(`game-manifest-v1.json` + `cloud-services.md` §3.1/§4.1), `playos-refdistro` pins and
`playos-memorymap`.

### Evidence

- **Reconcile (T1):** `playos-cloud/identity/scripts/sync-cloud-defs.sh` — latest
  published version per `app_id` from `playos_marketplace.packages` (`sort -V`, full
  manifest JSON), skips titles without `leaderboards`/`achievements`, mounts a 0644 temp
  manifest into `leaderboardd`/`achievementd import-def` (`compose run --rm --no-deps -T`,
  `compose` helper honours `PLAYOS_ENV_FILE`/`PLAYOS_IDENTITY_COMPOSE_FILE`), `--dry-run`
  / `--app` / `--tenant`, per-title `plan`/`ok`/`skip`/`FAIL` lines, non-zero exit on
  failure, temp cleanup.
  - Docs: `docs/cloud-services-selfhost.md` §P4/§P5 corrected to `… run … -T -v … leaderboardd
    import-def …` (the old form repeated the binary path and started the server) plus the
    reconcile; `docs/identity-selfhost.md` script list; `docs/identity-vps-deploy.md` §8e
    reconcile runbook.
  - `test-public-config.sh` checks (script `bash -n`, `--help` flags, unknown arg/tenant
    rc=2, `import-def` for both services, runbook mentions) pass;
    `security-audit.sh --static` **0 failures/0 warnings**.
  - Local stack `identity/scripts/test-public-local.sh` **PASS** (disposable Compose
    project, rebuilt images): `plan com.example.rehearsal 1.0.0: leaderboards=1
    achievements=1` → `ok com.example.rehearsal 1.0.0: leaderboards=1 achievements=1` →
    second run idempotent (`titles=1`) → `leaderboard_defs`/`achievement_defs` rows →
    `leaderboards: ticket -> definitions -> best-only submit -> leaderboard view` →
    `achievements: ticket -> unlock idempotent -> list shows unlocked`, alongside the
    existing saves/isolation/marketplace/publisher checks.
- **Contract alignment (T2):** `internal/achievements` `ParseManifest` defaults omitted
  `points` to 0 and omitted `target` to 1 (explicit invalid values still rejected);
  `achievements_test.go` covers the defaults and the remaining negatives.
  `playos-tools/sdk/py/playos_cli/manifest.py` `_validate_cloud` requires
  `leaderboards[].min`/`max` and `achievements[].points`/`target`; both
  `game-manifest-v1.json` copies carry the `required` lists and the pinned
  `SCHEMA_SHA256` moved to `2da9659d…` (sibling equality test).
  Evidence: SDK tests **153/153** (`test_cloud_arrays` + missing-field cases; golden pkg
  vector updated for the fixture manifest), `playos validate` over all samples OK,
  `validate-templates.sh` OK; `cloud-services.md` §3.1/§4.1 updated.
- **Timeout alignment (T3):** `CLOUD_HTTP_WRITE_TIMEOUT_MS`/`CLOUD_HTTP_READ_TIMEOUT_MS`
  → 10 s/10 s (connect 2 s) in `playos_cloud.c`; CTest **12/12**, fresh evdev build clean;
  `playos-tools/docs/cloud-services.md` example (`target: 1`), import/reconcile note and
  `write ≤ 10 s, read ≤ 10 s` line; `check-sdk-docs.sh` **555/0**.
- **Live VPS (T4):** `/opt/playos-cloud` pulled to `1c627a2`; `achievementd` image
  rebuilt/recreated (healthy) so the CLI has the defaults;
  `./scripts/sync-cloud-defs.sh --dry-run` → `plan com.example.cloud-demo 1.0.1:
  leaderboards=2 achievements=2` + `summary: dry-run titles=1 skipped=23 (tenant=playos)`;
  real run → `ok com.example.cloud-demo 1.0.1: leaderboards=2 achievements=2` +
  `summary: titles=1 skipped=23 failed=0`. Definitions unchanged afterwards:
  `leaderboard_defs` `high`/`fast`, `achievement_defs` `first-run` (10 pts, target 1 via
  the default on the published 1.0.1 manifest) and `score-100` (25/100); 0 entries, 0
  progress, 0 unlocks. `public-smoke.sh https://auth.playos.dev` **OK**;
  `security-audit.sh` **0 failures / 3 pre-existing warnings** (Keycloak rootfs
  documented exception, SMTP not configured, offsite restic not configured).
- **Repo checks:** `go vet ./...`, `go test ./...` (all packages), `test-public-config.sh`,
  `security-audit.sh --static`, `test-public-local.sh` PASS, SDK tests 153/153,
  `check-sdk-docs.sh` 555/0, `check-sprints.sh` 150/0, `mdbook build`,
  `verify-versions.sh versions.lock`.

### Decisions recorded

- Reconcile is the admin script (no publish hook); the server defaults legacy achievement
  definitions (`points` 0, `target` 1); the SDK validator/schema require
  `leaderboards[].min`/`max` and `achievements[].points`/`target`; leaderboard/achievement
  HTTP timeouts are 10 s/10 s. No `server_error` field in the libplayos offline fallback
  (future idea).

### Parked checks

- None for the S136 scope. The 2026-12-31 Ally online cloud-demo run predates the timeout
  relaxation only; an optional Ally re-run after the next dev image is not required.

