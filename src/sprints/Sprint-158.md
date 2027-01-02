# Sprint 158 — Store App Display Metadata: Publisher Names, App-Level Categories and Category Vocabulary

**Goal:** Make store attribution and discovery meaningful without touching the signed
catalog: add an app-level display `publisher` name and app-level `categories` to the
unsigned app metadata (`app_metadata`), define a canonical PlayOS category vocabulary
(`game`, `demo`, `sdk-sample`, `sample`, `tool`, `theme`, … plus genres) with human labels,
and surface both in the publisher console Profile tab and the Store portal — so live apps
no longer all read `service-account-playos-publisher` and categories such as "Demo" or
"SDK Sample" have a documented, consistent representation. Demo / SDK Sample stay
categories because the GPK v1 manifest `type` is `"game"`.

**Primary outcome:** A publisher or admin can set a per-app display `publisher` name and
app-level `categories` through `PUT /api/v1/marketplace/apps/{app_id}/meta` (and the
console Profile tab); `GET /api/v1/marketplace/meta.json` and
`GET /api/v1/marketplace/apps/{app_id}` return the override (falling back to the package
`publisher_name`) and the sorted union of app-level and published-version categories; the
Store portal renders human category labels and its Publisher filter lists the distinct
display names; the signed `catalog-v1` bytes stay unchanged.

**Status:** ✅ Done (2027-01-02) — implemented and verified (see Result).

**Sequencing:** Lane R follow-up (R11). Depends on [S145](S145.md) (app metadata table,
`meta.json`, extended `apps/{id}`, `PUT /apps/{id}/meta`), [S146](S146.md) (rich detail,
category chips, `?sort=updated`), [S147](S147.md) (console Profile tab + BFF proxy),
[S149](S149.md) (store portal shelves/identity/SW pins) and the storefront publisher
filter / playos.dev account menu follow-up (2027-01-02). Run **after
[S150](Sprint-150.md)** (localization externalizes the same portal/console strings and
pins asset versions). Touches `playos-marketplace`, `playos-foundation`, `playos-cloud`
(rehearsal/tests only), `playos-spec`, `playos-memorymap`. Web/API only — no
`playos-init`/`playos-compositor`/`playos-shell`/`playos-runtime`/`playos-platform-api`/
`playos-refdistro` code or image change, and the signed `catalog-v1` stays byte-identical
(device verifiers enforce a strict catalog key allowlist).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-marketplace playos-foundation playos-cloud playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-spec/src/marketplace.md` (§7 release metadata + §12
storefront metadata/detail/publisher console), `api/marketplace-v1.yaml`
(`AppMetadata`/`AppMetadataUpdate`/`MetaIndex`), `playos-marketplace/AGENTS.md` +
`web/README.md` + `internal/httpapi/portal_test.go`, `playos-marketplace/internal/market/
{migrations/0004_app_metadata.sql,market.go}` + `internal/httpapi/server.go`
(`handleAppMetadataUpdate`, `appMetadataView`, `handleMetaJSON`), `playos-foundation/
site/assets/publisher.js` (Profile tab ~line 1020+, package metadata editor ~line 667+),
`playos-foundation/site/assets/portal.js` (`parseMetaDoc`, `availablePublishers`,
`availableCategories`, detail chips), `playos-foundation/tools/web/tests/publisher.spec.js`,
`playos-marketplace/web-test/tests/{publisher,detail}.spec.js`, and
`playos-cloud/identity/scripts/test-public-local.sh` (S147/S149 publisher block).

### State of the world (verified 2027-01-02)

- **`app_metadata` holds only presentation fields:** migration `0004_app_metadata.sql`
  creates `app_metadata(app_id, long_description, homepage, license, screenshots,
  updated_at)`; migrations `0005` (featured) and `0006` (downloads) follow. Next free
  migration number is **`0007`**.
- **`PUT /api/v1/marketplace/apps/{app_id}/meta`** (`handleAppMetadataUpdate`,
  `server.go:1725+`): owner of ≥1 version or admin; partial update; 32 KiB body;
  `DisallowUnknownFields`; only `long_description` (≤ 4000 bytes, multiline),
  `homepage` (https ≤ 200), `license` (`normalizeShortText`, ≤ 200), `screenshots`
  (≤ 8 https URLs ≤ 500); invalid → 400 `invalid_metadata`; audited as
  `app_metadata_update` (empty version/channel) only when content changes. There is no
  `publisher` or `categories` field in the update body — unknown fields are rejected.
- **Publisher and categories are computed, not stored:** `appMetadataView`
  (`server.go:1633`) and `handleMetaJSON` (`server.go:1655`) return
  `publisher = appPublisher(pkgs, latest)` (latest published package's `publisher_name`,
  else any version's) and `categories = unionCategories(pkgs)` (sorted union across
  published package versions). `publisher_name` is copied at upload from the caller's
  JWT `preferred_username` (`server.go:1321`, `internal/auth/auth.go` name claim), which
  is why all 24 seeded live apps (46 versions) read
  `publisher = service-account-playos-publisher`, `type = game`, `categories = []`, and
  `app_metadata` has 0 rows.
- **Package-level categories** (S126): per version via
  `PUT /api/v1/marketplace/packages/{app}/{ver}/metadata` or the upload form
  (`release_notes` ≤ 4000, `categories` ≤ 8 unique slugs matching
  `^[a-z0-9][a-z0-9-]{0,23}$`, sorted); `normalizeCategories` in `server.go:1899`.
  `copy` semantics: `categories` is per version; the app-level view is the union across
  published versions. The console Packages → Metadata editor edits one version at a time
  (release notes + categories); the Profile tab edits app-level metadata only.
- **Localization (S150) is done (2027-01-02):** every user-visible string lives in
  `playos-foundation/site/i18n/{en,de}.json` (660 keys) / `playos-marketplace/web/i18n/
  {en,de}.json` (93 keys) with `site/assets/i18n.js` + `web/assets/i18n.js` loaders,
  `data-i18n`/`data-i18n-attr` annotations (incl. `publisher.js`) and
  `t("key", null, "English fallback")` calls; checkers `tools/i18n-check.py` +
  `web/tools/i18n-check.py` enforce parity and scan HTML/JS for keys. `docs/web-i18n.md`
  documents the key convention and reserves `category.<slug>` for this sprint. S158 adds
  its new keys to both `en` and `de` and never hardcodes new user-visible English
  strings (the canonical English label table remains the code fallback).
- **Store portal (S142/S146/S149 + publisher filter follow-up):** `portal.js` loads
  `meta.json` before first paint, renders catalog category chips
  (`#category-chips`, `?category=<slug>`), a Publisher `<select id="publisher-filter">`
  (`?publisher=<value>`, enabled at ≥2 distinct publishers), detail category chips, and
  the "By \<publisher\>" link into the filtered catalog. Chips currently show the raw
  slug. `CATEGORY_RE = /^[a-z0-9][a-z0-9-]{0,23}$/`. Asset pins change whenever the portal
  changes (S150/S154 touch the same files): re-read `web/index.html`/`web/app.html`,
  `web/sw.js` (`VERSION` + precache), `internal/httpapi/portal_test.go`/
  `portal_ssr_test.go` and `web/README.md`/`AGENTS.md` at start and bump from the current
  values (after S150: `portal.css?v=10`, `portal.js?v=10`, SW `playos-store-v10`,
  `i18n.js?v=1`; locale files under `web/i18n/`; embed list includes `i18n`).
- **Publisher console (S147 + S149):** `playos-foundation/site/assets/publisher.js`
  Profile tab has an App selector (`#pub-profile-app`) and inputs for long description,
  homepage, license, screenshots, saved via
  `PUT /publisher/api/marketplace/apps/{app}/meta` (BFF proxies `PUT …/meta` already;
  no new route needed). Pins after S150/S154: `publisher.js?v=5`, `publish.css?v=3`,
  `style.css?v=8`, `auth.js?v=6`, `i18n.js?v=1` in `site/publish.html` (+ `site/i18n/`
  keys and `data-i18n` annotations); bump the versioned asset you change and keep the
  S154 `licenses.html` footer link/license fallback. Tests:
  `tools/web/tests/publisher.spec.js` (14 tests) with `serveAuthHost` mocked
  `auth.playos.dev`.
- **Cloud BFF:** `internal/web/marketplace.go` forwards `PUT /apps/{app}/meta` body
  unchanged with session/role/CSRF guards; `internal/web/marketplace_test.go` already
  asserts that body passes through unchanged (`/api/v1/marketplace/apps/com.example.a/meta`)
  — extend that payload with `publisher`/`categories`. `identity/scripts/
  test-public-local.sh` has a `PYMKT` publisher block (S147/S149, app
  `com.example.rehearsal`) that already PUTs app metadata (valid + invalid) and checks the
  public app view — extend it with S158 assertions (jq/envsubst available, ~4.5 min).

### Gotchas that will cost hours

- **Signed `catalog-v1` is frozen.** Device verifiers reject unknown item keys; never add
  publisher/categories to the signed catalog or `deltas.json`. Everything in this sprint
  is display-only metadata joined by `app_id` (display-only rule, `marketplace.md`).
- **`publisher_name` stays the package account name.** Do not rewrite `packages` rows or
  `publisher_id`; the display override lives only in `app_metadata.publisher` and falls
  back to `appPublisher(pkgs, latest)`. The owner/admin package DTOs keep
  `publisher_name` unchanged.
- **Two kinds of categories collide in one type.** `market.AppMetadata` is both the table
  row and the API view: store app-level categories separately (new column
  `categories TEXT[] NOT NULL DEFAULT '{}'`) and compute the view as the sorted dedup
  union of app-level + published-version categories (`unionCategories`). Keep
  `UpsertAppMetadata` change-detection/audit correct (no audit row when the stored row is
  unchanged) and preserve partial-update semantics (omitted fields keep stored values;
  `""`/`[]` clear).
- **Validation parity:** publisher name uses `normalizeShortText(value, 80)` (rejects
  control characters/newlines, byte limit 80); categories use `normalizeCategories`
  (slug regex `^[a-z0-9][a-z0-9-]{0,23}$`, ≤ 8 unique, trimmed, sorted); stay within the
  32 KiB body cap; unknown JSON fields stay rejected; invalid → 400 `invalid_metadata`.
  `meta.json` ETag is sha256 of the serialized body and `updated_at` already includes the
  app-metadata row, so both change automatically.
- **Category labels live in two bundles.** `playos-marketplace/web` (portal) and
  `playos-foundation/site` (publisher console) are separate embedded/static trees; keep
  the canonical vocabulary + labels identical in both (define the list here, implement
  once in each JS file, and assert it in both test suites). The URL/filter value stays the
  slug (`?category=sdk-sample`); only the visible chip text is the label.
- **Portal pins and baselines.** Changing portal HTML/JS means bumping
  `portal.js?v=` (+ `sw.js` `VERSION` and precache list), updating Go pins in
  `portal_test.go`/`portal_ssr_test.go`, and regenerating affected visual baselines
  (catalog/detail chips label text) intentionally with `--update-snapshots` evidence.
  `web-test` runs with `serviceWorkers: "block"` except `offline.spec.js`.
- **Console pins and mocks:** bump `publisher.js?v=`/`publish.css?v=` in `publish.html`,
  keep `tools/web/tests/publisher.spec.js` mock API shapes in sync (`serveAuthHost`), and
  update `playos-spec/src/SUMMARY.md`/roadmap only for this sprint — do not sweep other
  sessions' WIP files in `playos-spec`.
- **Every new string goes through S150's i18n files.** Add keys for the publisher label
  and hint, the canonical category labels (`category.<slug>` for all 19 slugs),
  validation messages and any new portal/console text to `en.json` and the `de.json` draft
  in the surface that renders them (foundation for the console, marketplace for the
  portal), annotate console elements with `data-i18n`/`data-i18n-attr`, keep keys sorted
  and placeholder sets identical, and run both `i18n-check.py` parity checkers. S150 documents
  the key convention and reserves `category.<slug>` in `docs/web-i18n.md`. Keep the canonical
  English labels as a code fallback so offline/no-i18n rendering still works;
  the service worker caches locale JSON per S150 — verify `offline.spec.js` still passes.
- **Pin/env churn from S150/S154.** Both neighbours edit `portal.js`/`publisher.js` and
  bump asset versions; rebase onto their current state, keep the S154 license fallback /
  `licenses.html` link and SPDX headers, bump the changed versioned asset in every page
  that references it (`web/index.html`, `web/app.html`, `site/publish.html`) and update
  `sw.js` `VERSION`/precache + Go pins together.
- **`type` stays `"game"`.** GPK v1 rejects other manifest types (`unsupported_type` in
  `internal/gpk/gpk.go` and the Python tooling); Demo / SDK Sample / Tool are
  **categories** (`demo`, `sdk-sample`, `tool`), not a new type enum. A real kind/type
  would be a separate GPK/manifest/verifier/worker/CLI sprint.
- **Live data is empty.** All 24 live seeded apps share one publisher and have no
  categories. After deploy, populate display names/categories via the admin console or
  `PUT /apps/{app}/meta` (operator step; record in Result/`STATUS.md` if done) — do not
  bake a seed mapping into code.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 158 — Store App Display Metadata: Publisher Names, App-Level Categories and Category Vocabulary.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-158.md — the complete,
agent-ready spec. Also read playos-spec/src/marketplace.md (§7/§12), api/marketplace-v1.yaml
(AppMetadata/AppMetadataUpdate), playos-marketplace/AGENTS.md, playos-foundation/README.md,
and the existing S145/S147/S149 tests.

WORK ISOLATED: implement in playos-marketplace, playos-foundation and (tests/rehearsal only)
playos-cloud; commit per task. playos-spec updates are limited to the S158 contract text and
registration. The close-out task S158-T8 is coordinator-owned — do NOT do it.

DELIVERABLE: app_metadata gains display `publisher` (≤80 chars, empty clears) and
`categories` (≤8 slugs, empty clears) editable via PUT /api/v1/marketplace/apps/{app}/meta;
meta.json and GET /apps/{app} return the publisher override (fallback: package publisher_name)
and the sorted union of app-level + published-version categories; the console Profile tab
edits both; portal chips show canonical labels (e.g. sdk-sample → "SDK Sample") while
`?category=<slug>` and filtering stay slug-based; the Publisher filter lists distinct display
names; canonical vocabulary documented; signed catalog-v1 byte-identical.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-marketplace status -sb && git -C
playos-marketplace log --oneline -3, then read handleAppMetadataUpdate/appMetadataView/
handleMetaJSON in internal/httpapi/server.go and the S145/S147 tests. Run gofmt/go vet/go
build/go test, node checks, Playwright suites and (if Docker is available) the Postgres
integration test before finishing.
```

---

## Decisions locked

1. **Publisher is a display-only app-metadata override** — stored in
   `app_metadata.publisher`; never changes `packages.publisher_name`/`publisher_id`;
   fallback to `appPublisher(pkgs, latest)` when empty. Owner of ≥1 version or admin may
   edit (same rule as the other app-metadata fields); the change is audited as
   `app_metadata_update`.
2. **App-level categories are additive** — stored in `app_metadata.categories`; the view
   is the sorted dedup union of app-level and published-version categories (each source
   ≤ 8 slugs). Package-level categories (S126) remain per version and unchanged.
3. **Category vocabulary is an open canonical list, not a closed enum** — the spec
   defines the canonical PlayOS vocabulary and labels (below); the server keeps accepting
   any slug matching `^[a-z0-9][a-z0-9-]{0,23}$` so self-hosted/community stores and
   existing data are not broken; the official console offers the canonical list; the
   portal labels canonical slugs and prettifies unknown slugs.
4. **Demo / SDK Sample are categories, not a manifest type** — GPK v1 `type` stays
   `"game"`; `demo`, `sdk-sample`, `sample`, `tool`, `theme`, etc. are canonical
   categories. Changing manifest `type` is out of scope.
5. **API shape stays additive** — `AppMetadata` already requires `publisher` and
   `categories`; only their sources/values and `AppMetadataUpdate`'s accepted fields
   change. Unknown update fields stay rejected; limits: `publisher` ≤ 80 chars
   (`normalizeShortText`), `categories` ≤ 8 slugs (`normalizeCategories`).
6. **`meta.json` remains unsigned, display-only, ETag/304** — no new endpoint, no BFF
   route, no token in the browser; the console keeps using
   `PUT /publisher/api/marketplace/apps/{app}/meta`.
7. **Portal and console each carry the canonical label table in their own bundle** —
   identical slugs/labels, asserted by a test in each repo; the spec table is the source
   of truth.
8. **Run after S150** — localization rewrites the same storefront/console strings and
   pins; S158 rebases on S150's i18n keys and asset versions.

### Canonical category vocabulary

| Slug | Label | Group |
|---|---|---|
| `game` | Game | kind |
| `demo` | Demo | kind |
| `sdk-sample` | SDK Sample | kind |
| `sample` | Sample | kind |
| `tool` | Tool | kind |
| `theme` | Theme | kind |
| `audio` | Audio | kind |
| `graphics` | Graphics | kind |
| `asset-pack` | Asset Pack | kind |
| `action` | Action | genre |
| `adventure` | Adventure | genre |
| `arcade` | Arcade | genre |
| `puzzle` | Puzzle | genre |
| `racing` | Racing | genre |
| `rpg` | RPG | genre |
| `shooter` | Shooter | genre |
| `simulation` | Simulation | genre |
| `sports` | Sports | genre |
| `strategy` | Strategy | genre |

Label rule for non-canonical slugs: replace `-` with spaces and capitalize the first
letter (`my-cat` → `My cat`); canonical slugs use the table (e.g. `sdk-sample` →
`SDK Sample`). `?category=<slug>` and `meta.json`/detail category values stay slugs.

---

## Design

### `app_metadata` schema (migration `0007_app_metadata_display.sql`)

```sql
ALTER TABLE app_metadata
    ADD COLUMN IF NOT EXISTS publisher  TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS categories TEXT[] NOT NULL DEFAULT '{}';
```

- `market.AppMetadata` gains `Publisher string` and `Categories []string` (stored
  app-level values). Postgres `Get/Upsert/ListAppMetadata` read/write both columns
  (`categories` via `pq.StringArray` like `packages.categories`); the memory repository
  stores clones with nil/empty normalized to `[]`.
- Audit/change detection in `UpsertAppMetadata` compares the stored row including
  `publisher`/`categories`; no audit row when unchanged.
- `appMetadataView` (`GET /apps/{app}`) and `handleMetaJSON` compute:
  - `publisher = meta.Publisher` (trimmed) if non-empty, else `appPublisher(pkgs, latest)`;
  - `categories = sorted union(unionCategories(pkgs), meta.Categories)`;
  - existing fields (`long_description`, `homepage`, `license`, `screenshots`,
    `updated_at`) unchanged; ETag/304/HEAD behavior unchanged.

### API (`PUT /api/v1/marketplace/apps/{app_id}/meta`)

Request body adds two optional fields (partial update preserved):

```json
{
  "publisher": "PlayOS Team",
  "categories": ["game", "sdk-sample"]
}
```

- `publisher`: string; trimmed; ≤ 80 chars; no control characters/CR/LF; `""` clears
  (falls back to package `publisher_name`).
- `categories`: array of ≤ 8 unique slugs matching `^[a-z0-9][a-z0-9-]{0,23}$`; trimmed
  and sorted before storing; `[]` clears.
- Both still return the display view (`publisher` resolved, `categories` union). Invalid
  values or unknown fields → 400 `invalid_metadata` / `bad_request` as today; owner/admin
  rule, 32 KiB limit, CSRF via BFF and audit kind unchanged.

### OpenAPI (`api/marketplace-v1.yaml`)

- `AppMetadata`: document `publisher` as "display name: app-level override or package
  publisher_name fallback" (maxLength 80), `categories` as "sorted union of app-level and
  published-version categories", `items.pattern` for slugs.
- `AppMetadataUpdate`: add `publisher` (`maxLength: 80`, empty clears) and `categories`
  (`maxItems: 8`, pattern, empty clears). `additionalProperties: false` stays.

### Publisher console (Profile tab)

Add to the app-level metadata block (`#pub-profile-app` form):

- **Publisher display name** input (`#pub-app-publisher`, `maxlength=80`; placeholder =
  the app's package `publisher_name`, available as `versions[].publisher_name` in the same
  `GET /publisher/api/marketplace/apps/{app}` response). Prefill the value only when the
  metadata override differs from that fallback (leave it empty when the resolved
  `metadata.publisher` equals the package name, so an untouched save does not freeze the
  current account name into an override). Hint: shown on the Store app page and Publisher
  filter; empty falls back to the account's publisher name.
- **Categories** picker (`#pub-app-categories`): the 19 canonical slugs as toggle chips /
  checkboxes with localized labels (`category.<slug>`) (max 8 selected; disabled/unchecked
  state when 8 reached) plus
  an "Additional categories" text input (`#pub-app-cat-extra`, comma-separated slugs) for
  non-canonical slugs; merge + dedupe before save; show a validation message on >8 or a
  bad slug instead of sending.
- Prefill both from `metadata` (app-level view); Save sends them in the same
  `PUT /publisher/api/marketplace/apps/{app}/meta` request as the existing fields.
- Packages → Metadata editor keeps per-version `release_notes`/`categories` (unchanged),
  optionally with the same label hint; Upload form unchanged.

### Store portal

- Add `CANONICAL_CATEGORIES` (slug → label map matching the spec table) and
  `categoryLabel(slug)` (canonical label, else prettified slug) in `portal.js`; export
  both helpers for `portal_logic_test.js`.
- Labels come from the S150 i18n files (`category.<slug>` keys, en + de draft) when the
  loader is present and fall back to the embedded English canonical table; unknown slugs
  stay prettified in code. `categoryLabel(slug)` resolves the localized label with that
  fallback so logic tests cover both.
- Catalog `#category-chips` and detail `.detail-chips` show `categoryLabel(slug)` while
  `data-category`, `?category=`, and filtering remain slug-based; `availableCategories`
  and `sortItems` unchanged.
- `meta.json`/detail `publisher` now carries the override; the existing Publisher filter
  and "By \<publisher\>" link need no logic change (they list distinct display names and
  enable at ≥2).
- Bump `portal.js` pin (+ `sw.js` `VERSION`/precache), update Go pins and visual
  baselines for chip label text changes.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-marketplace` | Migration `0007_app_metadata_display.sql`; `AppMetadata` fields + Postgres/memory repository read/write/diff; `PUT /apps/{id}/meta` accepts `publisher`/`categories` with validation; `appMetadataView`/`meta.json` override + union; OpenAPI schemas; portal `CANONICAL_CATEGORIES`/`categoryLabel` chip rendering + `web/i18n/{en,de}.json` `category.<slug>` keys; version pins + `sw.js`; Go/Node/Playwright tests + baselines; README/AGENTS/docs |
| `playos-foundation` | Publisher console Profile tab: publisher display name + canonical category picker + extra slugs + client validation + override-vs-fallback prefill; `site/i18n/{en,de}.json` keys (`data-i18n`/`data-i18n-attr`); `publisher.js`/`publish.css`/`publish.html` version bumps; `publisher.spec.js` tests + README |
| `playos-cloud` | No product route change; extend the `PUT …/meta` pass-through test payload with `publisher`/`categories`; extend the `identity/scripts/test-public-local.sh` `PYMKT` block (publisher sets publisher/categories via BFF → public `meta.json`/detail reflect override+union, invalid rejected, audit recorded); docs |
| `playos-spec` | `marketplace.md` S158 contract subsection (fields, validation, fallback/union rules, canonical vocabulary + labels, console/portal behavior); this Sprint 158; `SUMMARY.md` + `sprints/roadmap.md` registration |
| `playos-memorymap` | `STATUS.md` S158 done/next/parked note at close-out (optional live backfill of the 24 seeded apps recorded as operator step) |

No `playos-init`/`playos-compositor`/`playos-shell`/`playos-runtime`/
`playos-platform-api`/`playos-refdistro` change; signed `catalog-v1` unchanged.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S158-T1 | Migration `0007_app_metadata_display.sql` + `market.AppMetadata` `Publisher`/`Categories` + Postgres/memory `Get/Upsert/ListAppMetadata` read/write/diff-audit; repository tests incl. Postgres integration parity | `playos-marketplace` | done |
| S158-T2 | API: `PUT /apps/{id}/meta` accepts/validates `publisher` (≤80 short text) and `categories` (≤8 slugs); `appMetadataView`/`meta.json` publisher override + category union; clear semantics; audit only on change; OpenAPI; Go tests (limits, invalid, clear, fallback, union, ETag, golden `catalog-v1` unchanged) | `playos-marketplace` | done |
| S158-T3 | Category vocabulary contract: canonical list + label rule in `marketplace.md`, label constants + `categoryLabel` helper in `portal.js`, parity assertions in `portal_logic_test.js`; publish/console list kept identical | `playos-spec`, `playos-marketplace` | done |
| S158-T4 | Store portal: catalog/detail chips render `categoryLabel` (URL/filter stays slug) with `category.<slug>` keys in `web/i18n/{en,de}.json`; verify Publisher filter/display-name flow; bump `portal.js`/`sw.js` pins from current values; update `portal_test.go`/`portal_ssr_test.go`, `web-test` detail/publisher/offline specs and visual baselines; run `web/tools/i18n-check.py` + LHCI | `playos-marketplace` | done |
| S158-T5 | Publisher console Profile tab: publisher display name input + canonical category picker + extra slugs + client validation + override-vs-fallback prefill, save via existing BFF meta route; `site/i18n/{en,de}.json` + `data-i18n` annotations + `tools/i18n-check.py`; version bumps; `publisher.spec.js` tests (save, reload, limits, labels, prefill) | `playos-foundation` | done |
| S158-T6 | Cloud BFF pass-through payload + `test-public-local.sh` `PYMKT` S158 assertions (publisher updates publisher/categories, public `meta.json` + `/apps/{app}` show override + union, invalid metadata rejected, audit `app_metadata_update`); cloud/selfhost docs | `playos-cloud` | done |
| S158-T7 | Docs + backfill notes: `marketplace.md` §12 S158, `playos-marketplace` AGENTS/`web/README.md`, `playos-foundation/README.md`, `playos-cloud` docs; document the admin backfill for the 24 live seeded apps (no code mapping) | `playos-spec`, `playos-marketplace`, `playos-foundation`, `playos-cloud` | done |
| S158-T8 | Close-out: result write-up, pins, roadmap status, `STATUS.md` (S158 done / remaining), record optional live deploy + backfill as operator steps | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Migration `0007` applies cleanly on PostgreSQL 16 (fresh + existing data) and the
   memory repository matches; `go vet ./...`, `go build ./...`, `go test ./...` and the
   Postgres integration test pass; golden `catalog-v1` remains byte-identical.
2. `PUT /api/v1/marketplace/apps/{app}/meta` accepts `publisher` (≤80 chars, trimmed,
   rejects control characters, `""` clears) and `categories` (≤8 unique
   `^[a-z0-9][a-z0-9-]{0,23}$` slugs, sorted, `[]` clears); 81 chars, bad slug, >8,
   duplicate, control char or unknown field → 400 (`invalid_metadata`/`bad_request`);
   omitted fields keep stored values; `app_metadata_update` audit exists only on change.
3. `GET /api/v1/marketplace/meta.json` and `GET /api/v1/marketplace/apps/{app}` return
   `publisher` = app-level override when set, else the package `publisher_name`; and
   `categories` = sorted dedup union of app-level + published-version categories; ETag
   changes when metadata changes; `meta.json` keeps ETag/304/HEAD and no-cache.
4. Store portal catalog chips and detail chips display canonical labels (`sdk-sample` →
   "SDK Sample", `demo` → "Demo", `rpg` → "RPG"; unknown slug prettified) while
   `?category=<slug>`/`data-category`/filtering stay slug-based; the Publisher filter
   lists distinct display names (enables at ≥2) and the "By \<publisher\>" link still
   filters; tests + visual baselines updated and passing (`web-test` + LHCI budgets).
5. Publisher console Profile tab lets an owner/admin edit and save the publisher display
   name and app-level categories (canonical picker + extra slugs, ≤8 validation) through
   the BFF and shows the stored values after reload; the publisher input is empty with the
   package name as placeholder when no override exists and prefilled when an override is
   set; `publisher.spec.js` passes.
6. `playos-spec/src/marketplace.md` documents the fields, validation, fallback/union
   rules, canonical vocabulary + label rule and console/portal behavior; OpenAPI schemas
   match; canonical list/labels are identical in spec, portal test and console test.
7. New UI strings and all `category.<slug>` labels exist in the S150 locale files
   (`playos-foundation/site/i18n/{en,de}.json`, `playos-marketplace/web/i18n/{en,de}.json`)
   with the canonical English table as code fallback; `tools/i18n-check.py` and
   `web/tools/i18n-check.py` pass, and the portal offline spec still passes.
8. `test-public-local.sh` S158 assertions PASS (publisher updates publisher/categories via
   the BFF; public `meta.json`/`apps/{app}` show override+union; invalid rejected; audit
   recorded) and `marketplace_test.go` passes with the extended PUT-metadata payload.
9. Close-out Result filled with commits + evidence; `SUMMARY.md`/roadmap updated;
   optional live deploy/backfill noted as parked operator steps.

---

## Test Strategy

- **Host (Go):** repository unit + Postgres integration tests (`0007` migration,
  read/write/diff/audit parity), handler tests for validation limits/clear/fallback/union
  /ETag, golden `catalog-v1` byte equality. No QEMU or device layer applies (web/API only).
- **Browser (Playwright):** `web-test` publisher/detail/portal/visual/offline suites
  (labels, filter, slug URLs, baselines, offline i18n) and `playos-foundation/tools/web`
  `publisher.spec.js` (console save/reload/limits/prefill) with mocked `auth.playos.dev`;
  `node web/tests/portal_logic_test.js` for `categoryLabel`/canonical parity and
  `tools/i18n-check.py` + `web/tools/i18n-check.py` for locale key parity.
- **Local stack rehearsal:** `playos-cloud/identity/scripts/test-public-local.sh` S158
  block (BFF → marketplaced → public meta/detail, negative validation, audit) plus the
  existing marketplace smoke/LHCI checks.
- **On device (ROG Ally):** none — hardware acceptance is not claimed; the device Store
  client and signed catalog contract are untouched.

---

## Risks

| Risk | Mitigation |
|---|---|
| Signed `catalog-v1` drift breaks device verifiers | No catalog schema change; assert golden catalog byte equality in Go tests; all new data stays in unsigned metadata views |
| `AppMetadata` view vs stored row confusion causes double-counting/audit noise | Distinct stored columns; union helper in views only; repository tests cover change-detection and partial updates |
| Canonical vocabulary drifts between portal and console bundles | Spec table is the source of truth; both test suites assert the exact list/labels; unknown slugs still prettify safely |
| Publisher display-name spoofing | Display-only, owner/admin-guarded, audited (`app_metadata_update`); admin can override; operator moderates via audit/console |
| Portal/console version pins and visual baselines break S150/S154 | Run after S150; rebase on S154 licensing; re-read current pins, bump the changed asset in HTML/SW/Go tests together; regenerate baselines intentionally with evidence |
| New strings bypass S150 i18n or break locale parity/offline | Add `en`/`de` keys (`category.<slug>` included), `data-i18n` annotations, run both parity checkers and `offline.spec.js` |
| Live applications remain unattributed/uncategorized after deploy | Document the admin backfill (`PUT /apps/{app}/meta`) in docs + close-out; no hardcoded seed mapping |

---

## Result

**Closed:** 2027-01-02 (working tree).

### Delivered
- **Data/API (`playos-marketplace`):** migration `0007_app_metadata_display.sql`
  (`app_metadata.publisher TEXT NOT NULL DEFAULT ''`, `categories TEXT[] NOT NULL
  DEFAULT '{}'`); `market.AppMetadata` gains `Publisher`/`Categories`; Postgres
  (pq.StringArray scan, upsert columns + diff-audit incl. new fields) and memory
  repositories updated; `PUT /api/v1/marketplace/apps/{app_id}/meta` accepts
  `publisher` (`normalizeShortText` ≤80, empty clears) and `categories`
  (`normalizeCategories` ≤8 valid slugs, sorted, empty clears) with partial
  update/unknown-field rejection intact; `appMetadataView` and `meta.json` return
  the display override or package `publisher_name` fallback and the sorted dedup
  union of app-level + published-version categories; audit `app_metadata_update`
  only on change; OpenAPI `AppMetadata`/`AppMetadataUpdate` updated; tests
  `TestAppMetadataPublisherAndCategories`, validation negatives, `TestMetaJSONEndpoint`
  override/union, Postgres integration round-trip/diff-audit; golden `catalog-v1`
  unchanged.
- **Store portal:** `CANONICAL_CATEGORIES` (19 slugs, kind/genre) +
  `categoryLabel(slug)` in `portal.js` (labels from `category.<slug>` i18n keys
  with English table fallback; unknown slugs prettified); catalog `#category-chips`
  and detail `.detail-chips` show labels while `data-category`/`?category=` stay
  slugs; `#publisher-filter` and "By <publisher>" use display names; `web/i18n`
  en/de now 113 keys (`category.<slug>` + `js.portal.all-categories`); `portal.js?v=11`,
  SW `playos-store-v11` (precache updated); logic tests 19 groups; detail Playwright
  expectations + visual baselines green.
- **Publisher console (`playos-foundation`):** Profile tab adds Publisher display
  name (`#pub-app-publisher`, placeholder = package fallback from
  `versions[].publisher_name`, prefilled only when override differs) and canonical
  category picker (`#pub-app-categories` checkboxes with `category.<slug>` labels)
  plus `#pub-app-cat-extra` slugs, client validation (≤8, `^[a-z0-9][a-z0-9-]{0,23}$`)
  with inline error, save sends `publisher`/`categories` with the existing fields;
  `site/i18n` en/de 687 keys (`category.<slug>` + `js.publisher.*` new strings,
  German translations); `publisher.js?v=6`, `publish.css?v=4` (+ picker styles),
  `publish.html` pins; `publisher.spec.js` 15 tests (fallback prefill, override +
  categories save, >8 validation).
- **Cloud (`playos-cloud`):** BFF `PUT /publisher/api/marketplace/apps/{app}/meta`
  pass-through payload extended with `publisher`/`categories`;
  `identity/scripts/test-public-local.sh` `PYMKT` block adds S158 assertions
  (proxy override/union round-trip, public `meta.json` + `/apps/{app}`, invalid
  publisher/category 400 `invalid_metadata`, audit `app_metadata_update`).
- **Spec/docs:** `marketplace.md` S158 contract (done), this Result,
  `playos-foundation/docs/web-i18n.md` (`category.<slug>` now used by S158),
  marketplace/AGENTS/README and foundation README updated; roadmap/STATUS updated.

### Verification evidence
- `playos-marketplace`: `go vet ./...`, `go build ./...`, `go test ./...` pass;
  `TEST_DATABASE_URL=… go test ./internal/market -run TestPostgres` PASS; golden
  `catalog-v1` unchanged in tests; `node --check web/assets/portal.js`;
  `portal_logic_test.js` 19 groups; `web/tools/i18n-check.py` 113 keys 0/0;
  `check-license.sh` + `check-web-tokens.sh` pass; `web-test` Playwright
  **43 passed**; LHCI mobile + desktop assertions pass (exit 0).
- `playos-foundation`: `check-site.sh`, `check-public-auth.sh`, `check-license.sh`,
  `check-web-tokens.sh`, `tools/i18n-check.py` (687 keys 0/0), `links.py` pass;
  Playwright `tools/web` **87 passed / 2 skipped** (incl. 15 publisher tests).
- `playos-cloud`: `go test ./internal/web/...` pass (extended PUT meta payload);
  `bash -n identity/scripts/test-public-local.sh` OK; local public-stack rehearsal
  **PASS** (S158 assertions included; see Rehearsal below).

### Decisions taken
- Vocabulary is an open canonical list: server accepts any valid slug; portal and
  console label canonical slugs via `category.<slug>` i18n keys, prettify unknown
  slugs, and fall back to the canonical English table without i18n.
- `publisher` is display-only in `app_metadata`; package `publisher_name` and the
  signed catalog stay unchanged. Console leaves the input empty (placeholder =
  package name) when no override exists so an untouched save cannot freeze the
  account name.
- `category.<slug>` and the new console keys are added to both surfaces' `en`/`de`
  files (duplicated per-surface by design); `de` draft flags remain community-draft.

### Remaining / parked
- Live VPS deploy (migration `0007` runs automatically on `marketplaced` start) and
  the admin backfill of display names/categories for the 24 seeded live apps remain
  operator steps.
- `type` stays `"game"` in GPK v1 (Demo / SDK Sample are categories).

### Rehearsal
- `bash identity/scripts/test-public-local.sh` **PASS** (exit 0, 4m39s): the S158
  `PYMKT` assertions pass — display publisher + app-level categories round-trip
  through the proxy and public `meta.json`/`apps/{id}` (package category `arcade`
  unioned with app-level `game`/`sdk-sample`), invalid publisher (81 chars) and
  bad category slug return `400 invalid_metadata`, and the change is audited as
  `app_metadata_update`; all pre-existing S147/S149/S150 blocks stay green.
