# Sprint 175 — Marketplace Storefront Maturity: Live Metadata Rollout, App-Kind Taxonomy and Extended Metadata

**Goal:** Close the storefront gaps left by Lane R (S141–S158): land the never-deployed S149/S150/S158 changes on the live VPS with a reproducible metadata backfill for the 24 seeded apps, settle the app-kind/package-type taxonomy so the storefront can present Game/Demo/SDK Sample/Tool/Theme/… kinds cleanly without breaking the signed `catalog-v1`, and add a small bounded set of display-only metadata fields (`tags`, `age_rating`, `requirements`) that make listings and app pages genuinely useful to prospects — coordinated with S174's `runtime` package type and `runtime` metadata field.

**Primary outcome:** `https://store.playos.dev` serves the S149/S150/S158/S175 code with the 24 seeded apps carrying real publisher names and categories (and tags/age rating/requirements where set), the storefront filters/searches by app kind and tags and shows rating/requirement badges, the publisher console edits the extended metadata, `package-format`/schema/verifiers agree on the v1 package type set (`game` + S174 distribution-only `runtime`; `theme` documented as reserved/deferred), and the signed `catalog-v1` bytes are unchanged.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready (code tasks unblocked; live rollout S175-T8 is operator-gated on VPS access/authorization).

**Sequencing:** Follow-up to Lane R (S141–S150, S158; complete). Coordinated with **S174 (Lane X)**: S174 owns the `runtime` package type + `runtime` header/metadata field; S175 must start after S174-T2 (spec/schema edits) and S174-T6 (marketplace gpk/metadata DTO edits) have merged, or explicitly coordinate those files with that session — do not re-edit them concurrently. Independent of Lane V/S159–S170, the operator/legal lanes and the shell maturity track. Touches `playos-spec`, `playos-marketplace`, `playos-foundation`, `playos-cloud`, `playos-tools`, `playos-runtime` (type-validator parity check only, if needed), `playos-memorymap`; **no change** to `playos-init`, `playos-compositor`, `playos-platform-api`, `playos-refdistro`, `playos-shell`, `playos-samples`, signed `catalog-v1` or the device Store client ABI.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-foundation playos-cloud playos-tools playos-runtime playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-spec/src/sprints/Sprint-145.md`, `Sprint-149.md`, `Sprint-150.md`, `Sprint-158.md`, `Sprint-174.md` (marketplace/metadata tasks), `playos-spec/src/marketplace.md` (§7 metadata, §12 storefront, S158 category vocabulary), `playos-spec/src/package-format.md` (header `type`), `playos-spec/schemas/gpk-header-v1.json`, `playos-marketplace/AGENTS.md`, `playos-marketplace/docs/vps-deploy.md`, `playos-foundation/site/assets/publisher.js`, `playos-marketplace/web/assets/portal.js`, `playos-cloud/identity/scripts/{marketplace-smoke.sh,test-public-local.sh,security-audit.sh}`.

### State of the world (verified 2027-01-02)

- **Code is ahead of live.** Lane R is complete in the working tree: `portal.css?v=10` / `portal.js?v=11` / SW `playos-store-v11`, `publisher.js?v=6` / `publish.css?v=4`, migrations through `0007_app_metadata_display.sql`. Live `store.playos.dev` still serves `portal.js?v=8`, its `meta.json` reports **24 apps, all `type: "game"`, zero categories and a single fallback publisher `service-account-playos-publisher`**; S149/S150/S158 live deploy + backfill of the 24 seeded apps are recorded as **parked operator steps** (`Sprint-158.md:394/:465/:542`, `STATUS-ARCHIVE-2.md`).
- **Metadata surface today (`playos-marketplace`):**
  - signed `catalog-v1`: `app_id`, `name`, `type` (strict enum `game|theme`), `version`, `size`, `sha256`, URL, `min_api`; `catalog-v1` stays byte-compatible (S145/S174 rule).
  - package/version metadata: `release_notes`, `categories` (≤8 slugs), `channels`; `PUT .../packages/{app}/{ver}/metadata`.
  - app-level display metadata (`app_metadata`, 0004 + 0007): `long_description` (≤4000 UTF-8 bytes), `homepage` (≤200), `license` (≤200), `screenshots` (≤8 https URLs ≤500), `publisher` (≤80), `categories` (≤8 slugs `^[a-z0-9][a-z0-9-]{0,23}$`); `PUT /api/v1/marketplace/apps/{app_id}/meta` (owner/admin, partial, 32 KiB cap, audited `app_metadata_update` on change); public `GET /api/v1/marketplace/meta.json` (ETag/304) and `GET /api/v1/marketplace/apps/{app_id}` (`metadata` + per-version `channels`/`architecture`); response DTOs `appMetadataResponse`/`metaAppEntry` in `internal/httpapi/server.go` (empty optional fields omitted); `meta.json` picks latest prod version per app; `AppMetadata` struct in `internal/market/market.go`; migrations enumerated/asserted in `internal/market/market_test.go`.
  - category vocabulary (S158): 19 canonical slugs — kind: `game`, `demo`, `sdk-sample`, `sample`, `tool`, `theme`, `audio`, `graphics`, `asset-pack`; genre: `action`…`strategy`; mirrored in `web/assets/portal.js` (`CANONICAL_CATEGORIES`) and `playos-foundation/site/assets/publisher.js`; open list for non-canonical slugs; localized via `category.<slug>` (`web/i18n/{en,de}.json`, `site/i18n/{en,de}.json`, plus publisher console keys).
- **Package/type facts today:** `internal/gpk/gpk.go:495` accepts only `type == "game"` and rejects others with `unsupported_type`; `playos-spec/schemas/gpk-header-v1.json` lists `enum: ["game","theme"]`; `package-format.md:116-117,352` says v1 is `game` and `theme` is reserved/rejected by v1 tooling. **S174** adds `type: "runtime"` (distribution-only, non-publisher, hidden from Store browse) + optional `runtime` header/metadata to `meta.json`/`apps/{id}` and puts catalog-v2 out of scope.
- **Portal/storefront today:** catalog toolbar has search `q`, `type` filter populated from distinct `item.type` (all apps are `game`, so it shows one useless value), category chips from `meta.json` categories, publisher filter, sort, shelves; detail renders chips/long description/release notes/screenshots/related/install panel; service worker precaches i18n/locales.
- **Publisher console today:** Profile tab edits `long_description`, `homepage`, `license`, `screenshots`, publisher display name and a **flat** canonical category checkbox grid (`#pub-app-categories`) plus extra slugs (`#pub-app-cat-extra`) — no kind/genre grouping, no tags/age/requirements fields.
- **Live deploy/backfill tooling today:** `playos-marketplace/docs/vps-deploy.md`; `playos-cloud/identity/scripts/{marketplace-smoke.sh,public-smoke.sh,test-public-config.sh,test-public-local.sh,security-audit.sh}`; migrations run by `marketplaced` (`internal/market/migrate.go`, advisory lock, lexical order); no bulk metadata backfill script exists; the admin `role` can `PUT /apps/{id}/meta` for any app.

### Gotchas that will cost hours

- **Never change signed `catalog-v1`.** New metadata is display-only joined by `app_id`; do not add fields to `catalog-v1`, do not change `type` enum in the catalog schema, do not let `meta.json` create/remove apps or override `version`/`size`/`sha256`/URL (S145 display-only rule; golden test must stay byte-identical).
- **Coordinate with S174.** S174-T2/T5/T6 already edit `package-format.md`, `gpk-header-v1.json`, `internal/gpk/gpk.go`, `meta.json`/`apps/{id}` DTOs and OpenAPI to add `runtime` (distribution-only type + optional `runtime` field). Rebase on those edits; keep S174's runtime acceptance/rejection policy intact; do not implement `theme` packages or catalog-v2.
- **Snapshot backup before live migrations.** `0008` alters `app_metadata`; run `playos-cloud/identity/scripts/backup-postgres.sh` (or confirm the latest restic snapshot) before applying on the VPS; `marketplaced` applies migrations at startup — capture logs and verify `/health` after restart.
- **Caddy single-file bind mounts pin inodes (G-058).** After changing Caddy config, `docker compose restart caddy`, not just `reload`; check `store.playos.dev` portal asset pins via curl after redeploy.
- **`meta.json` ETag/304 and cache.** Deterministic bytes; after backfill the ETag changes — verify portal/caches pick up new data (`Cache-Control: no-cache`) and that `localStorage` catalog cache still joins correctly.
- **Migration test asserts the migration list** (`internal/market/market_test.go`) — add `0008` there; Postgres integration needs `TEST_DATABASE_URL` (`postgres:16-alpine` CI/local).
- **Publisher prefill/semantics.** `PUT /apps/{id}/meta` is partial: omitted fields keep stored values; empty string/array/object clears. `requirements` replaces as a whole when provided (no nested merge). `meta.json` must omit empty optional fields exactly like the existing DTO style, and `meta.json` `categories` must stay the sorted dedup union of app-level + published-version categories.
- **i18n parity is enforced in CI** (`tools/i18n-check.py`, `web/tools/i18n-check.py`): add every new key to both `en`/`de` in the right file; keep English defaults in static HTML; version-pin bumped assets in every referencing HTML/template/Go test (`theme_tokens_test.go`, `portal_test.go`, publisher pins) or checks fail.
- **Live backfill is operator-gated and destructive-ish (writes live metadata).** Default dry-run; require explicit `--apply`; never overwrite an existing non-empty publisher/categories unless `--overwrite`; record every change in the audit log (existing `app_metadata_update`).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 175 — Marketplace Storefront Maturity: Live Metadata Rollout, App-Kind Taxonomy and Extended Metadata.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-175.md (complete spec), Sprint-145/149/150/158/174, playos-spec/src/marketplace.md, package-format.md, schemas/gpk-header-v1.json, playos-marketplace/AGENTS.md and docs/vps-deploy.md.

WORK ISOLATED: implement only in playos-marketplace, playos-foundation, playos-cloud, playos-tools (and playos-runtime only for a type-validator parity fix if needed); playos-spec edits are the S175 contract/Result in close-out (coordinator-owned). Do NOT change signed catalog-v1. Coordinate S174's runtime type/field edits; do not clobber parallel sessions.

DELIVERABLE: migration 0008 + app metadata tags/age_rating/requirements (storage, validation, meta.json/apps views, OpenAPI, Go+Postgres tests); v1 package-type alignment (game + S174 runtime; theme reserved/rejected) with docs/schema/verifier parity; portal detail badges/tags/requirements + tag search + kind-first chips + single-type filter hidden + i18n en/de + asset pins/SW; publisher console Kind/Genre pickers + tags/rating/requirements fields + i18n; reproducible backfill tool + 24-app mapping + vps-deploy runbook + extended smoke/rehearsal; operator-gated live deploy/backfill step documented; Result/roadmap/STATUS close-out.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-marketplace status -sb && git -C playos-foundation status -sb && git -C playos-cloud status -sb && git -C playos-spec status -sb; read the metadata DTO/validation code and migrations; run the existing marketplace Go tests + portal checks to capture the baseline. Commit per task; run marketplace go vet/build/test (+Postgres), portal Playwright/LHCI/i18n, foundation checks/Playwright/i18n, cloud config/local rehearsal before finishing.
```

---

## Decisions locked

1. **Taxonomy: app kinds stay categories; package `type` stays minimal.** GPK v1 app packages remain `type: "game"`; S174's `runtime` is a distribution-only package type; `theme` is **not** implemented in v1 — `gpk-header-v1.json`, `package-format.md` and every v1 validator agree (`theme` → `unsupported_type`, documented as reserved for a future GPK/catalog v2). `demo`/`sdk-sample`/`sample`/`tool`/`theme`/`audio`/`graphics`/`asset-pack` remain **kind** categories, not manifest types. First-class app types and catalog-v2 are explicitly deferred (recorded in `marketplace.md`/`package-format.md`, no implementation in S175).
2. **Vocabulary unchanged and open.** The 19 canonical slugs (9 kind + 10 genre) stay; non-canonical slugs still accepted (`^[a-z0-9][a-z0-9-]{0,23}$`, ≤8 per app/version); `meta.json`/`apps/{id}` keep the sorted dedup union of app-level + published-version categories; display labels stay `category.<slug>` with English fallback. The **kind** group drives storefront kind chips/filter and the publisher console Kind picker; the **genre** group drives the Genre picker.
3. **New display metadata is unsigned, bounded and display-only.** `tags` (≤10 unique slugs matching the category slug pattern, sorted/dedup), `age_rating` (enum `everyone | 10-plus | 13-plus | 16-plus | 18-plus`, empty clears), `requirements` (object; allowed keys `controllers` bool, `network` bool, `min_storage_mb` integer 0–1048576; empty object clears; unknown keys/negative/overflow → `invalid_metadata`). They live in `app_metadata` (migration `0008`), are written by `PUT /apps/{id}/meta` (owner/admin, partial, 32 KiB cap, audited `app_metadata_update` only on change), and are exposed on `meta.json` and `GET /apps/{id}`. `age_rating` is informational only — no enforcement/parental controls (post-MVP per `store-client.md`).
4. **Portal/storefront presentation.** Detail renders age-rating badge, tags and requirement badges when set; catalog search `q` also matches tags; category chips order kind slugs before genre slugs; the raw `type` filter is hidden while fewer than two distinct package types are present (URL `?type=` handling preserved otherwise). No new API for the portal — everything joins from existing `meta.json` + catalog.
5. **Backfill and live rollout are reproducible and idempotent.** One operator tool (`playos-marketplace/tools/backfill-store-metadata.py`) reads a committed mapping for the 24 official apps and applies `PUT /apps/{id}/meta` through the existing admin API (no new bulk endpoint): dry-run default, `--apply` explicit, no overwrite of non-empty fields without `--overwrite`, prints a per-app diff, exits non-zero on any API error. `docs/vps-deploy.md` gains the combined S149/S150/S158/S175 rollout runbook (backup → pull/redeploy `marketplaced`+`web` → migrations 0005–0008 → smoke → backfill dry-run/apply → verify 24/24 publisher+categories → portal asset/field checks → security audit/realm drift). Live execution is S175-T8 (operator-gated); if unauthorized/blocked it is recorded as parked with the exact commands.
6. **No catalog/device-contract churn.** `catalog-v1` stays byte-unchanged (golden test), no `libplayos` API change, no store-worker protocol change, no OS image change. S175 must keep S174's `runtime` type/metadata/browse-hiding behavior intact.

---

## Design

### App metadata fields after S175 (`app_metadata`, migration 0008)

| Field | Type | Limits / validation | Public views | Console/portal |
|---|---|---|---|---|
| `publisher` (S158) | text | ≤80 chars, trimmed single line, empty clears → package `publisher_name` fallback | `meta.json`, `apps/{id}` | Profile input |
| `categories` (S158) | text[] | ≤8 unique slugs, sorted, empty clears; union with published-version categories | `meta.json`, `apps/{id}` | Kind + Genre pickers (new grouping) + extra slugs |
| `long_description` (S145) | text | ≤4000 UTF-8 bytes | `apps/{id}` | Profile textarea |
| `homepage` (S145) | text | ≤200, http(s) URL without credentials | `apps/{id}` | Profile input |
| `license` (S145) | text | ≤200 | `apps/{id}` | Profile input |
| `screenshots` (145) | text[] | ≤8 https URLs ≤500, no credentials | `apps/{id}` | Profile input |
| `tags` **(S175)** | text[] | ≤10 unique slugs `^[a-z0-9][a-z0-9-]{0,23}$`, sorted, empty clears | `meta.json`, `apps/{id}` | Profile input (comma-separated) |
| `age_rating` **(S175)** | text | `everyone\|10-plus\|13-plus\|16-plus\|18-plus`, empty clears | `meta.json`, `apps/{id}` | Profile select |
| `requirements` **(S175)** | jsonb | keys `controllers` bool, `network` bool, `min_storage_mb` int 0–1048576; `{}` clears; replaced as a whole | `meta.json`, `apps/{id}` (omitted when empty) | Profile selects/number |
| `runtime` (S174) | text | owned by S174; do not duplicate/redefine | `meta.json`, `apps/{id}` | owned by S174 |

Storage columns: `tags TEXT[] NOT NULL DEFAULT '{}'`, `age_rating TEXT NOT NULL DEFAULT ''`, `requirements JSONB NOT NULL DEFAULT '{}'::jsonb`. Postgres + memory repositories update rows only when content changes; `app_metadata_update` audit row carries the changed app id (existing shape). `meta.json` app entries add `tags`, `age_rating`, `requirements` (omitted when empty); `GET /apps/{id}` `metadata` adds the same. OpenAPI `AppMetadata`/`AppMetadataUpdate`/`MetaIndex` schemas updated; golden `catalog-v1` unchanged.

### Package-type matrix after S175

| Context | Accepted `type` | Notes |
|---|---|---|
| User/app `.gpk` (publisher upload) | `game` | all app kinds are categories; `theme`/others → `unsupported_type` |
| Distribution runtime package | `runtime` | S174 only; non-publisher; hidden from Store browse; not accepted from publishers |
| Signed `catalog-v1` item | `game` (schema enum `game|theme` unchanged) | catalog stays byte-identical; runtime excluded by S174 |
| Future (`theme`, first-class `demo`/`tool`/`sample`) | deferred | documented as reserved for a future GPK/catalog v2 — no implementation here |

Validator audit: `playos-marketplace/internal/gpk/gpk.go`, `playos-tools` `playos pkg inspect/verify` + `playos validate/publish`, and the device worker/`playos-runtime` GPK parser (if it checks `type`) must agree on the v1 matrix; add parity tests and clear `unsupported_type` messages.

### Backfill flow

1. `playos-marketplace/tools/backfill-store-metadata.py` (stdlib Python 3) reads `playos-marketplace/tools/official-store-metadata.json` (mapping `app_id` → `publisher`, `categories`, optional `tags`/`age_rating`/`requirements`) derived from the 24 official catalog apps (samples/sdk-reference/cloud-demo etc.; all get `game` plus kind/genre where evident; SDK/sample entries get `sdk-sample`/`sample`/`demo` as appropriate; publisher default `PlayOS Foundation`, operator-confirmable). 2. Flags: `--origin https://store.playos.dev`, `--token`/`PLAYOS_MARKETPLACE_TOKEN` (admin), `--mapping FILE`, `--dry-run` (default), `--apply`, `--overwrite`, `--timeout`. 3. For each app it fetches `GET /api/v1/marketplace/apps/{id}` metadata + `meta.json`, computes the diff, prints plan, and on `--apply` sends `PUT /api/v1/marketplace/apps/{id}/meta` with only changed fields; idempotent second run reports no changes. 4. Local rehearsal runs against the local stack (`test-public-local.sh`/`test-public-config.sh` additions) with a disposable app; live run is S175-T8.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | S175 contract in `marketplace.md` (taxonomy decision, new metadata fields/limits, backfill/rollout policy), `package-format.md` + `schemas/gpk-header-v1.json` type alignment, `store-client.md` note (display-only ratings); SUMMARY + roadmap Lane Z + Result close-out |
| `playos-marketplace` | migration `0008_app_metadata_extended.sql`; `AppMetadata`/`AppRequirements` + Postgres/memory diff-audit; `PUT /apps/{id}/meta` validation/clear/partial; `meta.json` + `apps/{id}` DTOs; OpenAPI `api/marketplace-v1.yaml`; gpk type parity tests; portal detail tags/age/requirements, q-searches-tags, kind-first chips, single-type filter hidden, i18n en/de, pins/SW, tests; `tools/backfill-store-metadata.py` + `official-store-metadata.json`; `docs/vps-deploy.md` runbook; AGENTS/README updates |
| `playos-foundation` | Publisher console Profile tab: Kind/Genre grouped pickers, tags input, age-rating select, requirements selects/storage field, prefill + validation + error display; i18n en/de keys; `publisher.js`/`publish.css` pins; `publisher.spec.js` tests; site checks |
| `playos-cloud` | `identity/scripts/marketplace-smoke.sh` S175 assertions (meta.json fields/categories/publisher, portal asset pins, `/app/<id>` fields); `test-public-config.sh`/`test-public-local.sh` rehearsal additions (migration 0008, PUT extended metadata round-trip, backfill dry-run/apply idempotence, audit kind); docs/security-audit doc references if needed; BFF meta payload pass-through unchanged unless fields need forwarding |
| `playos-tools` | Verify `playos pkg inspect/verify`, `playos validate`/`publish` type handling matches the v1 matrix (`game` + S174 `runtime`; reject `theme` clearly) with tests/docs snippets if they diverge |
| `playos-runtime` | Only if the device worker/GPK verification path has its own `type` check: align to the v1 matrix with tests (coordinate S174) |
| `playos-memorymap` | STATUS parked/live-backfill status + sprint row; S175 Result pins; update `MODULES/sdk`/marketplace docs only where they describe metadata taxonomy; keep `check-map.sh` 0/0 |
| **No changes** | `playos-init`, `playos-compositor`, `playos-platform-api`, `playos-refdistro`, `playos-shell`, `playos-samples`, signed `catalog-v1` schema/bytes, device Store client ABI |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S175-T1 | Spec/schema taxonomy alignment: write S175 contract in `marketplace.md` (kinds = categories, type matrix, new fields/limits/clear semantics, display-only rule, backfill/rollout policy); update `package-format.md` + `gpk-header-v1.json` so v1 validators/schema/docs agree (`game` + S174 `runtime`; `theme` reserved/rejected; catalog-v2 deferred); record spec checks | `playos-spec` | not started |
| S175-T2 | Marketplace storage/API: migration `0008_app_metadata_extended.sql`; `AppMetadata`/`AppRequirements` fields; Postgres + memory read/write/diff-audit; `PUT /apps/{id}/meta` accepts/validates/clears `tags`/`age_rating`/`requirements` (partial semantics, 32 KiB cap); `meta.json` + `apps/{id}` DTOs (omit-empty) and union/fallback rules; OpenAPI; Go tests incl. validation negatives, clear/partial, audit-only-on-change, golden `catalog-v1`, migration list update; Postgres integration test | `playos-marketplace` | not started |
| S175-T3 | Type-validator parity: audit `internal/gpk`, `playos-tools` pkg/validate/publish and `playos-runtime` worker GPK parsing against the v1 type matrix; align rejections/messages (`theme` → `unsupported_type`, `game` + S174 `runtime` policy); unit tests + docs snippets | `playos-marketplace`, `playos-tools`, `playos-runtime` | not started |
| S175-T4 | Store portal: detail renders age-rating badge, tags, requirement badges (`rating.<slug>`/new `js.portal.*` i18n keys en/de); `q` search matches tags; category chips kind-first; hide single-value `type` filter while keeping URL state; meta cache/catalog join; bump `portal.js`/`portal.css` pins (S158: `portal.js?v=11`, `portal.css?v=10`) + SW `playos-store-v12` precache; update `portal_test.go`/`portal_ssr_test.go`/`portal_logic_test.js`; Playwright detail/storefront/offline tests + visual baselines; `web/tools/i18n-check.py`; LHCI mobile+desktop pass | `playos-marketplace` | not started |
| S175-T5 | Publisher console: Profile tab groups canonical picker into Kind and Genres (same checkbox values/slug storage), adds tags (comma-separated ≤10), age-rating select (Not set + localized labels), requirements controls (controllers/network unset/required/not-required selects + min storage MB), prefill from `GET apps/{id}` metadata, save payload + client validation/inline errors; i18n en/de keys; bump `publisher.js`/`publish.css` pins (S158: `publisher.js?v=6`, `publish.css?v=4`) + i18n annotations; `publisher.spec.js` tests (save/reload/clear/limits/grouping); foundation checks (site/i18n/tokens/links) + Playwright suite | `playos-foundation` | not started |
| S175-T6 | Backfill tooling + rollout verification: `tools/backfill-store-metadata.py` + `tools/official-store-metadata.json` for the 24 official apps (dry-run default, `--apply`, `--overwrite`, idempotent, diff output, admin auth); `docs/vps-deploy.md` S149/S150/S158/S175 runbook (backup → redeploy → migrations → smoke → backfill → verify → audit); extend `identity/scripts/marketplace-smoke.sh` + `test-public-config.sh` + `test-public-local.sh` (new fields/portal pins/backfill rehearsal/audit); unit tests or shell checks for the tool; local rehearsal PASS | `playos-marketplace`, `playos-cloud` | not started |
| S175-T7 | Cross-repo verification pass: marketplace `go vet/build/test` (+Postgres), portal Playwright/LHCI/i18n/token checks, foundation site checks/Playwright/i18n, cloud Go/config/local public rehearsal, worker/runtime checks, `mdbook build`/`check-sprints.sh`; fix fallout | all touched | not started |
| S175-T8 | **Operator-gated live rollout:** deploy S149/S150/S158/S175 to the VPS (backup, pull/redeploy `marketplaced`+`web`, confirm migrations 0005–0008, restart Caddy if config changed), run `marketplace-smoke.sh`, backfill dry-run then `--apply`, verify 24/24 publisher+categories (and tags/age/requirements where mapped), portal live asset pins/new fields/kind+tag search, audit rows, `security-audit.sh` 0 failures and realm drift clean; record evidence. If blocked, park with exact commands and current state | VPS (operator) | not started |
| S175-T9 | Close-out: Result (delivered, verification evidence, live/parked status), pins, roadmap/SUMMARY status, `STATUS.md` (S175 row/next-up/parked backfill status), memory-map freshness | `playos-spec`, `playos-memorymap` | not started |

**Total effort ≈ 5–7 days ≈ 6–9 sprints sequentially** (S175-T2/T4/T5 can run in parallel once T1 lands; T3 is small; T8 is operator time).

---

## Acceptance Criteria (exit)

1. **Taxonomy decided and consistent:** `marketplace.md`/`package-format.md`/`gpk-header-v1.json` and every v1 validator agree — app packages `type: "game"`, S174 `runtime` distribution-only, `theme` rejected as `unsupported_type` and documented as reserved/deferred, kinds (`demo`, `sdk-sample`, `sample`, `tool`, `theme`, `audio`, `graphics`, `asset-pack`) are categories; catalog-v2/first-class types explicitly deferred; golden, `catalog-v1` is byte-unchanged.
2. **Extended metadata end-to-end:** migration `0008`; `tags`/`age_rating`/`requirements` accepted, validated, cleared and partially updated via `PUT /apps/{id}/meta` with `app_metadata_update` audit only on change; returned (omitted when empty) on `meta.json` and `GET /apps/{id}`; OpenAPI updated; Go unit + Postgres integration tests pass; existing limits/display-only rules intact.
3. **Portal:** detail shows age-rating badge, tags and requirement badges when present; `q` finds apps by tag; category chips are kind-first; single-value type filter hidden while `?type=` still works when multiple types exist; en/de i18n checkers 0/0; portal/Playwright/visual/LHCI pass; SW cache and asset pins bumped consistently.
4. **Publisher console:** Profile tab edits Kind/Genre grouped categories, tags, age rating and requirements with override-vs-fallback prefill, client validation and clear errors; en/de i18n parity; foundation checks + Playwright pass.
5. **Backfill + rollout:** `backfill-store-metadata.py` + 24-app mapping committed; dry-run/apply/idempotent/overwrite behaviors verified in local rehearsal; `docs/vps-deploy.md` runbook complete; smoke scripts cover the new fields; **live execution recorded** (S175-T8: 24/24 apps have publisher + categories, live portal serves the S149/S150/S158/S175 assets/features, smoke/security-audit/realm drift green) or explicitly parked with exact blocking step and commands.
6. **No regressions:** cloud tests/config/rehearsal pass; marketplace PG integration passes; no changes to signed catalog bytes, device worker ABI or OS image; S174 `runtime` behavior untouched.
7. **Docs/close-out:** `marketplace.md` S175 + `docs/vps-deploy.md` + AGENTS/README updated; S175 Result written; roadmap/SUMMARY/STATUS/`playos-memorymap` refreshed (`check-map.sh` 0 failures/0 warnings).

---

## Test Strategy

- **Spec/schema:** `tools/check-sprints.sh`, `mdbook build`, schema JSON parse, parity tests/assertions for type enum vs validators; grep checks for deferred `theme` wording.
- **Go/Postgres (`playos-marketplace`):** `go vet ./...`, `go build ./...`, `go test ./...`; new handler tests (accept/reject/limits/clear/partial/audit-only-on-change/omit-empty/union/ETag/golden catalog); `TEST_DATABASE_URL=... go test ./internal/market -run TestPostgres`; migration list/assertion updated.
- **Portal:** `node --check`, `portal_logic_test.js`, `portal_test.go`/`portal_ssr_test.go`, `web-test` Playwright (detail/storefront/offline + new badges/tag search/kind chips/type filter), visual baselines, `web/tools/i18n-check.py`, LHCI mobile+desktop, `check-web-tokens.sh`.
- **Foundation:** `check-site.sh`, `check-public-auth.sh`, `check-web-tokens.sh`, `tools/i18n-check.py`, `links.py`, Playwright `tools/web` (publisher tests extended), `publisher.js` ES5/no-dependency check.
- **Cloud/rehearsal:** `go vet/test ./...`, `test-public-config.sh`, `test-public-local.sh` (new S175 assertions incl. backfill dry-run/apply idempotence), `marketplace-smoke.sh` against local stack; live smoke + `security-audit.sh` + realm drift check in S175-T8.
- **Backfill tool:** unit tests for diff/plan, `--dry-run` no writes, `--apply` writes only changed fields, second run no-op, `--overwrite` guard, bad token/API error exits non-zero; local stack run against disposable fixture.
- **QEMU/on-device:** none — storefront/web/metadata-only sprint; no OS/image/runtime change.

---

## Risks

| Risk | Mitigation |
|---|---|
| Live rollout writes wrong metadata or breaks live store | Dry-run default, diff printed, `--overwrite` guard, backup pre-migration, smoke/audit after, revert via `PUT` with previous values/audit trail |
| Concurrent S174 edits to gpk/schema/metadata DTOs | Start after S174-T2/T6 merged or coordinate; keep runtime behavior untouched; rebase before edits |
| Catalog-v1 accidentally changed | Golden test stays mandatory; display-only rule written in spec; no DTO changes to catalog output |
| Taxonomy decision creates churn later | Lock kinds-as-categories + deferred catalog-v2 in spec now; add clear error message for unsupported types so future v2 is additive |
| Metadata abuse/invalid input | Bounded limits + slug regex + enum + integer range + HTTPS URL rules + 32 KiB cap; server validates shape only, portal host-allowlists URLs |
| i18n/asset-pin drift breaks checks | Update `en`/`de` together, bump pins in all HTML/Go tests, run i18n checkers + full test suites |
| Live deploy stays blocked by operator access | Tasks T1–T7/T9 still land; T8 documented as parked with exact commands/current evidence, reported honestly |

---

## Result

Not yet — filled at close-out.
