# Sprint 150 — Web Localization and Internationalization

**Goal:** Make the public web surfaces translatable and prove it with a second locale: externalize UI strings
into per-locale JSON files with an English baseline, add a tiny locale loader and switcher (`?lang=` +
`localStorage`, `hreflang` alternates), localize dates/sizes/numbers with `Intl`, and ship one reviewed-draft
second locale (`de`) across the Foundation site, Store portal, publisher console and BFF/Keycloak auth pages.

**Primary outcome:** Every user-visible string on `playos.dev` pages, the Store portal, `/publisher` and the
`/activate` page comes from `i18n/<locale>.json` files kept in parity by a checker; a visitor can open any
surface with `?lang=de` (or switch in the footer) and gets the German draft while missing keys fall back to
English; `hreflang`/sitemap alternates and `lang` attributes are correct; dates/sizes render via `Intl`; and
static/Playwright checks prove no missing keys, no broken layout at 360/1280 px, and a clean axe pass.

**Status:** 🟡 Specified (2027-01-01) — implementation not started; implementation-ready (starts after S148/S149). Realigned 2027-01-01 after S147 landed (and against the S148/S149 rewrites: Foundation `publish.html` now pins `publisher.js?v=2`/`publish.css?v=2`; S148 adds `demo.html` → 11 full pages, smoke 23 / a11y 12 / visual 22, sitemap 10 URLs, and may bump `style.css`→`?v=6`/`site.js`→`?v=3`; S149 adds portal `i18n` sibling `sw.js`; verified cloud `/activate` pins `tokens.css?v=1`/`style.css?v=5`/`auth.css?v=3` in `internal/web/theme_tokens_test.go` ~lines 139–148 (forbids `style.css?v=4`); Keycloak theme has only `messages_en.properties` and no `locales` line; `identity/scripts/check-keycloak-messages.sh` absent; `account.yml` path filters include `identity/keycloak/**`; `identity.yml` runs `test-public-config.sh`; `web-test` has 31 tests (portal 13, detail 6, a11y 4, visual 8); portal pins `tokens.css?v=1`/`portal.css?v=7`/`portal.js?v=6`/`config.js?v=3`).

**Sequencing:** Final phase of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.6 F7). Depends on S141 (Foundation pages), S142/S146 (Store portal strings), S143 (tokens/layout),
S144 (web CI/Playwright/axe), S147 (publisher console), and runs after S148 (`demo.html`/tour strings) and
S149 (portal service worker + shelves). Follows the localization convention established for
game assets by [S130](Sprint-130.md) (`assets/locales/<locale>.json` + `en.json` baseline/parity) adapted for
static web surfaces. Touches `playos-foundation` (site + tools + docs), `playos-marketplace` (`web/`),
`playos-cloud` (BFF templates + `publisher.js` strings live in foundation + Keycloak theme
`messages_*.properties`), `playos-spec` (Result), `playos-memorymap`. No OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-marketplace playos-cloud playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§4.6 F7, §3 principles), [S130](Sprint-130.md) + `playos-spec/src/sdk-assets-localization.md`
(the locale convention and parity rules to mirror), `playos-foundation/site/*.html` +
`site/assets/{auth.js,auth-redirect.js,config.js,publisher.js,site.js}` (all inline/external strings), `playos-foundation/docs/`
(`web-motion.md`, `web-experience-propositions.md`), `playos-marketplace/web/assets/portal.js` and
`web/*.html`, `playos-cloud/internal/web/server.go` (`activateTmpl` and error page strings),
`playos-cloud/identity/keycloak/themes/playos/login/messages/messages_en.properties` + `template.ftl`, and
[Sprints 141](Sprint-141.md), [142](Sprint-142.md), [143](Sprint-143.md), [144](Sprint-144.md),
[146](Sprint-146.md), [147](Sprint-147.md), [148](Sprint-148.md), [149](Sprint-149.md).

### State of the world (condensed — still authoritative)

- **All UI strings are hard-coded in English** across: Foundation HTML pages (10 full pages —
  `index.html`, `install.html`, `developers.html`, `publishers.html`, `privacy.html`, `terms.html`,
  `governance.html`, `brand.html`, `security.html`, `404.html`; 3 auth pages — `signin.html`, `signup.html`,
  `publish.html`; **S148 adds `demo.html` as an 11th full/indexable page** with tour/lightbox/gamepad/demo
  strings, so localize it too and expect 11 full pages + `CONTENT_PAGES` 11), external JS
  (`site/assets/{auth.js,auth-redirect.js,config.js,publisher.js,site.js}` + S148's `gamepad.js`/`tour.js`/`demo.js`)
  and inline scripts (carousel, nav, i18n-less; S148 may externalize the carousel into `tour.js`); Store
  portal HTML (`web/index.html`, `web/app.html`, `web/notfound.html`) and `web/assets/portal.js` (strings
  written via `textContent`: errors, states, labels, format helpers `formatSize`); BFF `/activate` inline Go
  template (`activateTmpl` in `playos-cloud/internal/web/server.go`) and error page; Keycloak login theme
  (`identity/keycloak/themes/playos/login/{template.ftl,footer.ftl,messages/messages_en.properties,resources/css/playos.css}`).
- S145/S146 landed the Store portal rich-detail and English SSR/SEO head: `portal_ssr.go` renders a static
  `<title>` with the `" — PlayOS Store"` suffix, a fallback `<meta name="description">`
  (`"Install from the official PlayOS Store catalog."`), `og:title`/`og:description`/`og:image` plus
  `twitter:*` tags, `robots.txt`/`sitemap.xml`, and a 1200×630 OG PNG whose baked text is `"PLAYOS STORE"` /
  `"INSTALL ON YOUR HANDHELD"`. `portal.js` carries the rich-detail strings ("Install on your PlayOS device",
  "Sideload / developer download", "Download .gpk", "Copy SHA-256", "Release notes", "Version history",
  "Screenshots", "More from this publisher", "Other apps", screenshot-viewer controls) and helpers
  `safeScreenshotUrl`/`safeLinkUrl`/`parseAppDetail`/`fetchAppDetail`. `web-test/` runs a stdlib `serve.py`
  (serves `../web` plus catalog/meta/app-detail endpoints and `/auth/session`) with `tests/support.js`
  `installRoutes`/`openCatalog` and catalog fixtures, and 31 browser tests (portal 13, detail 6, a11y 4,
  visual 8) plus mobile/desktop Lighthouse budgets (`web-test/lighthouserc*.json` collect
  `http://127.0.0.1:8142/`; CI starts `python3 serve.py 8142`); visual tests pin `reducedMotion:"reduce"`,
  `timezoneId:"UTC"`, `locale:"en-US"`, fixed `2027-01-01T12:00:00Z` and `fullPage:false` for determinism —
  keep `lang=en` explicit in baselines once i18n exists.
- S130 establishes the game-asset locale convention `assets/locales/<locale>.json` with `en.json` as the
  baseline and parity validation (`playos asset check` `locale` findings: missing/extra keys, baseline
  presence). Web surfaces are static files served from two origins (`playos.dev`/Pages and the BFF `/srv/site`
  mount) plus `marketplaced`-embedded `web/`; none has a build step.
- **Pinned asset versions (as of S147; re-read after S148/S149 land):** Foundation `tokens.css?v=1` /
  `style.css?v=5` / `site.js?v=2` are asserted by `tools/check_site.py` (S148 bumps `style.css`→`?v=6`, maybe
  `site.js`→`?v=3` — update the checker and all 13 pages); `config.js?v=4` / `auth.js?v=4` /
  `auth-redirect.js?v=1` / `publisher.js?v=2` / `publish.css?v=2` / `auth.css?v=2` are the page-linked
  versions (`check-public-auth.sh` requires `config.js` on every page and runs `node --check` on every
  `site/assets/*.js`); new S148/S150 scripts (`site/assets/i18n.js`, gamepad/tour/demo) will add `?v=1`.
  Store portal `tokens.css?v=1` / `portal.css?v=7` / `portal.js?v=6` / `config.js?v=3` are asserted in
  `internal/httpapi/portal_test.go` (S149 bumps them with its portal changes); BFF `/activate`
  `tokens.css?v=1` / `style.css?v=5` / `auth.css?v=3` are asserted in
  `playos-cloud/internal/web/theme_tokens_test.go` (~lines 139–148, which forbids `style.css?v=4`). Bump
  every touched version in all referencing pages plus its asserting test.
- The portal CSP is `script-src 'self'` (inline scripts are not used in the portal HTML; `config.js` and
  `portal.js` are external). Foundation pages have inline scripts today (no CSP meta on Pages; BFF-served pages
  don't set a CSP meta). Locale data must be loaded with same-origin `fetch` of committed JSON files (or
  embedded in a locale JS file if fetch complicates CSP/offline).
- S142 added portal `localStorage` caching of the catalog and an offline banner; S149 (queued, not yet landed)
  adds a service worker for the portal shell once S149 lands. Locale files must work with the SW cache and
  offline mode.
- `Intl` APIs are available in all supported browsers; the existing `formatSize` (portal) is manual KB/MB
  logic; dates in publisher/admin UI use `toLocaleString()` already (no explicit locale).
- The existing checks: `tools/check-public-auth.sh`, `tools/check-site.sh`, `tools/check-web-tokens.sh`,
  `tools/build-fonts.py --check`, S144 `tools/web/` Playwright/axe/Lighthouse, `node --check`, Go tests. The
  new i18n checker joins them and each repo's CI.

### Gotchas that will cost hours

- **Do not break no-JS rendering.** HTML must keep readable English defaults; the i18n loader swaps text from
  the locale file. If the locale fetch fails, the page stays in English (no empty strings, no flashing blank).
  With JS disabled the default-language page remains usable.
- **Flash of untranslated content (FOUC) and layout shift:** read `localStorage` synchronously in a tiny
  inline script before paint only if needed (Foundation pages allow inline; the portal's CSP forbids inline
  scripts — for the portal, apply strings before revealing content, or ship a small external `i18n.js` loaded
  before `portal.js` with `defer` ordering, and keep the default English in the HTML until swapped). Do not
  inject `<style>` or inline styles (portal CSP `style-src 'self'`); text length changes are handled by CSS,
  not inline styling.
- **DOM text replacement must preserve markup.** Use `data-i18n` keys on elements whose entire text content is
  a string; for elements containing children (links, `<code>`, bold) use keyed placeholders (`{store}`, `{name}`)
  or per-child keys — do not blow away child nodes. Set `lang` attributes on mixed-language content where
  relevant.
- **Attribute strings** (`placeholder`, `aria-label`, `title`, `alt`, meta `description`, `<option>` labels)
  must also come from the locale files (`data-i18n-attr="placeholder:key"` pattern); don't forget `alt` on
  screenshots and `aria-label`s.
- **Locale files are untrusted-ish content for safety:** render with `textContent`/attribute setters, never
  `innerHTML`; validate locale codes against an allowlist (`en`, `de`, plus any added) before using them in
  paths or `lang` attributes (`/^[a-z]{2}(-[A-Z]{2})?$/` allowlist).
- **`?lang=` must be a whitelisted value** and must not become a redirect/open-redirect parameter; store the
  choice in `localStorage` (`playos.lang`) with try/catch; update `<html lang>` and `hreflang` links.
- **`check_site.py` pins exact structure:** the exact static `<html lang="en">` attribute, exactly one
  `.skip-link`, a single `<main id="main">`, exactly one `h1`, GoatCounter and `site.js?v=2` on each full page,
  and treats any other top-level `*.html` as an unclassified-page failure — so localization must be a runtime
  `?lang=` swap (JS sets `document.documentElement.lang`), no per-locale static HTML files, and keep static
  `lang="en"` intact; its sitemap validator checks an exact `<loc>` set (9 URLs now, **10 after S148 adds
  `demo.html`**), so `<xhtml:link>` hreflang alternates require extending that validator (plus `xmlns:xhtml`).
- **Portal + Foundation share text concepts but separate origins/files:** keep per-repo locale files
  (`playos-foundation/site/i18n/<locale>.json`, `playos-marketplace/web/i18n/<locale>.json`,
  `playos-cloud` template strings via a small JSON or Go map) — no cross-origin fetch; a shared key-naming
  convention is documented, not code-shared.
- **`web/embed.go` embeds a fixed list:** `//go:embed index.html app.html notfound.html assets` must gain
  `i18n` (and the S149 `sw.js` once that sprint lands) or the locale JSON is missing from the binary and every
  fetch 404s; the S149 service-worker cache version must also cover the locale files.
- **Parity checker must be authoritative:** keys identical between `en.json` and each locale (missing keys =
  error; extra keys = error or warning), no empty values, matching placeholder sets (`{name}` in en must exist
  in de), valid JSON, sorted keys for determinism. Mirror the S130 `locale.parity` semantics.
- **Keycloak theme messages:** Keycloak resolves its own `messages_<lang>.properties` from the theme's
  `login/messages/`; this theme (`identity/keycloak/themes/playos/login/`) has only `messages_en.properties`
  and `theme.properties` has no `locales` line, so add `locales=en,de` alongside
  `template.ftl`/`footer.ftl`. Parity between `messages_en.properties` and every `messages_*.properties` is
  checked by `identity/scripts/check-keycloak-messages.sh` in CI (decision 6) — there is no such check today.
  Wire it into `identity.yml` (alongside the existing `test-public-config.sh` step) and `account.yml` (path
  filters already include `identity/keycloak/**`). The device-flow activation page (`/activate`) is our Go
  template, not Keycloak — localize it separately.
- **Portal `notfound.html` cannot run a script:** its CSP is `script-src 'none'` (and it loads only
  tokens/portal.css), so runtime `i18n.js` cannot translate it — keep the themed 404 in English (document it
  in `docs/web-i18n.md`/`marketplace.md`) unless a deliberate CSP decision adds a locale-aware 404 route;
  index/app are the localized portal pages.
- **Plurals/ordering:** simple key-value substitution; for plural counts use explicit keys
  (`result.one`/`result.many`) rather than a plural engine; document that RTL is out of scope for this sprint.
- **Screenshots/OG/meta** stay English for now (static assets); the portal's SSR head (`portal_ssr.go`:
  `<title>`, meta description, `og:title`/`og:description`, `twitter:*`, and the 1200×630 OG PNG whose baked
  text is `"PLAYOS STORE"`/`"INSTALL ON YOUR HANDHELD"`) and the Foundation OG/media assets stay English until
  a media pipeline localizes them.
- **Test determinism:** Playwright visual baselines are per-locale aware (either set `lang=en` in baseline
  tests explicitly or add `de` baselines); Lighthouse/axe run on the default locale.
- **Translation quality:** the `de` strings are a machine/AI-assisted draft flagged as "community draft,
  pending native review" in the locale file metadata; do not present them as professionally reviewed.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 150 — Web Localization and Internationalization.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-150.md — the complete, agent-ready
spec. Also read playos-spec/src/sdk-assets-localization.md (S130 locale convention), playos-foundation/
site/*.html and site/assets/*.js, playos-marketplace/web/*.html and web/assets/portal.js,
playos-cloud/internal/web/server.go (activateTmpl), and the Keycloak theme files.

WORK ISOLATED: implement in playos-foundation (site/i18n, i18n loader, tools/i18n-check.py, docs),
playos-marketplace (web/i18n + portal localization), playos-cloud (BFF templates + Keycloak messages_de).
Task S150-T7 (close-out) is coordinator-owned.

DELIVERABLE: per-locale JSON string files with an English baseline and parity checker in each surface; a tiny
dependency-free locale loader with ?lang=/localStorage selection, html lang + hreflang alternates, textContent
rendering and attribute strings; Intl-based date/size/number formatting; a German (de) draft locale across the
Foundation site, Store portal, publisher console, /activate page and Keycloak login messages; checks wired
into CI and Playwright/axe/layout verification at 360/1280 px. Default English pages stay readable with JS
disabled; portal CSP (script-src/style-src 'self') is respected.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C playos-marketplace
status -sb && git -C playos-cloud status -sb, then read the string-bearing files and the S130 locale docs.
Commit per task. Run the i18n parity checker, node --check, existing site/portal checks, Playwright/axe, and
a de-locale visual pass before finishing.
```

---

## Decisions locked

1. **Per-surface locale files with an `en` baseline**, following the S130 conventions in
   `playos-spec/src/sdk-assets-localization.md` (JSON object, locale codes matching
   `^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$`, `en.json` is the mandatory key baseline, duplicate keys rejected):
   `playos-foundation/site/i18n/{en,de}.json`, `playos-marketplace/web/i18n/{en,de}.json`, and a small map/JSON
   for BFF inline pages (`playos-cloud/internal/web/` or a JSON file served from the site dir) — plus Keycloak
   `messages_de.properties`. Keys are dotted (`nav.store`, `store.detail.download`, `publisher.upload.error`),
   flat, sorted; values are strings with `{placeholder}` substitution; a `_meta` key
   (`{"_meta":{"name":"Deutsch","status":"community-draft"}}`) is allowed and ignored by parity. Web checkers
   are deliberately stricter than S130's asset check: missing keys and placeholder-set mismatches are
   **errors**, extra keys are warnings.
2. **Locale set is allowlisted:** `en` (default/fallback) and `de` (proof locale). Selection precedence:
   `?lang=<code>` (validated + persisted) → `localStorage["playos.lang"]` → `<html lang>`/browser `navigator.language`
   prefix if allowed → `en`. Unknown codes are ignored silently.
3. **Loader is tiny and dependency-free:** `playos-foundation/site/assets/i18n.js` and
   `playos-marketplace/web/assets/i18n.js`; loads locale JSON with same-origin `fetch` (`connect-src 'self'`
   covers it; no generated JS bundles), renders default English first and updates when loaded so the portal
   CSP stays clean, applies `data-i18n` / `data-i18n-attr` attributes, `textContent`/attribute writes only,
   placeholder substitution, missing key → English fallback → key itself never shown,
   `document.documentElement.lang` updated, `hreflang` link tags and sitemap `<xhtml:link>` alternates for the
   public Foundation pages. Portal script order in `index.html`/`app.html`: `config.js`, `i18n.js`,
   `portal.js` (all `defer` — deferred scripts execute in document order).
4. **Strings stay in HTML as English defaults** (no blank templates) so the site works with JS disabled and
   the loader is an enhancement; strings inside JS (`portal.js`, `publisher.js`, `auth.js`,
   `auth-redirect.js`) resolve via the same key table (`t('key')` helper) with English fallback.
5. **Intl formatting:** sizes (`formatSize` replaced by `Intl.NumberFormat` with units KB/MB or a localized
   helper keeping the current decimal conventions), dates/times (`Intl.DateTimeFormat` with the active locale),
   counts (`Intl.NumberFormat`); no per-locale hand-written number logic.
6. **Keycloak login theme localization + message parity CI:** the theme `theme.properties` today has no
   `locales` line — add `locales=en,de` there, add `login/messages/messages_de.properties` mirroring the keys
   in the existing `messages_en.properties`, and verify the login/register/device pages render in German with
   `ui_locales=de` or a `de` browser locale on the local stack (Keycloak 26); no changes to realm/client
   config unless locale support is disabled for the realm (check). Add
   `playos-cloud/identity/scripts/check-keycloak-messages.sh` (bash/stdlib: parse every
   `login/messages/messages_*.properties` key set against `messages_en.properties`, require identical key
   sets and identical `{0}`/`{1}` placeholder sets, verify `theme.properties` `locales=` lists every locale
   with a messages file; non-zero exit on errors) and wire it into `.github/workflows/account.yml` (new step
   after the Go tests) and `identity.yml` (static step alongside `test-public-config.sh`). `account.yml`'s
   path filters now include `identity/keycloak/**`, so theme-only changes also run the Go theme tests
   (`TestKeycloakThemeTokensAlignWithPlayOSDesign` reads the theme CSS).
7. **Parity checker:** `playos-foundation/tools/i18n-check.py` and `playos-marketplace/web/tools/i18n-check.py`
   (same shape, stdlib) validate JSON (duplicate keys rejected), `en.json` presence, key parity between `en`
   and every translated locale (missing key = error, extra key = warning), placeholder-set equality (= error),
   non-empty values, sorted keys, allowlisted locale codes (`^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$`). The checker
   also scans HTML/JS for `data-i18n`/`data-i18n-attr` keys and fails on keys absent from `en.json`.
   Non-zero exit on errors. Both run in CI (Foundation web-verify workflow, marketplace-verify).
8. **The German locale is a flagged community draft** (`_meta.status: "community-draft"`, shown on a small
   footer note only in non-default locales or in the docs), covering the landing page, install/developers/
   publishers/trust pages, store portal and publisher console core flows; untranslated secondary text falls back
   to English per key.
9. **Scope exclusions:** no RTL support in this sprint; generated media/OG images, screenshot alt text baked
   into images, and the spec docs site remain English; no third-party i18n library.
10. **No regressions:** existing checks, `check-public-auth.sh`, `check-site.sh`, `check-web-tokens.sh`,
    Lighthouse/axe/Playwright suites remain green (tests set `lang=en` explicitly where snapshots depend on
    strings); CSP of the portal unchanged except adding nothing (JSON is same-origin `connect-src 'self'`).

---

## Design

### Locale file (illustrative)

```json
{
  "_meta": { "name": "Deutsch", "status": "community-draft" },
  "nav.what": "Was ist PlayOS",
  "nav.players": "Für Spieler",
  "nav.store": "Store",
  "store.front.signin": "Anmelden",
  "store.detail.install": "Auf deinem PlayOS-Gerät installieren",
  "store.detail.search": "Öffne den PlayOS Store und suche nach {name}.",
  "publisher.apply.submit": "Bewerbung absenden",
  "publisher.upload.success": "{name} {version} wurde als Entwurf gespeichert."
}
```

### Markup pattern

```html
<a href="#today" data-i18n="nav.players">For players</a>
<input data-i18n-attr="placeholder:store.search.placeholder;aria-label:store.search.label"
       placeholder="Search apps…" aria-label="Search apps">
```

### Loader flow

```
boot:
  locale = allowlisted(?lang) or stored or browser prefix or 'en'; persist if from ?lang
  fetch i18n/en.json (cache in memory; optional localStorage copy for offline)
  if locale != 'en': fetch i18n/<locale>.json → merge over en (missing → en)
  apply: [data-i18n] textContent; [data-i18n-attr] attributes; html lang; document.title/meta if keyed
  expose t(key, vars) for scripts; fire a `playos:i18n` event for re-render
```

Sitemap gets `<xhtml:link rel="alternate" hreflang="en|de|x-default" href="...">` for localized public pages;
pages link `hreflang` alternates in `<head>` when a language switcher is present.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | `site/i18n/{en,de}.json`; `site/assets/i18n.js` loader + switcher; `data-i18n` annotations across pages and `auth.js`/`auth-redirect.js`/`config.js`/`publisher.js`/`site.js`; footer language switcher; hreflang/sitemap updates; `tools/i18n-check.py` + CI; docs (`docs/web-i18n.md`, README) |
| `playos-marketplace` | `web/i18n/{en,de}.json`; loader integration in `portal.js`; localized strings for front/catalog/detail/404/meta/error states + `formatSize`→`Intl`; `web/tools/i18n-check.py` + CI; `web/README.md`; SW language-file caching note |
| `playos-cloud` | `/activate` template + error page localization (`lang`, localized strings via a small Go map/JSON); Keycloak `messages_de.properties` + `theme.properties` `locales=en,de`; `identity/scripts/check-keycloak-messages.sh` parity checker + `account.yml`/`identity.yml` wiring; tests for template lang/string selection and message parity |
| `playos-spec` | `sdk-assets-localization.md` note or web i18n contract reference; Sprint 150 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S150-T1 | Foundation i18n runtime + `en.json` extraction + `data-i18n` annotations for the 11 full pages (incl. S148 `demo.html`) + 3 auth pages + S148 tour/lightbox/gamepad strings | `playos-foundation` | not started |
| S150-T2 | Locale selection (`?lang=`, localStorage, browser), `<html lang>`, switcher, hreflang + sitemap alternates, layout checks | `playos-foundation` | not started |
| S150-T3 | `tools/i18n-check.py` (parity/placeholders/scan) + CI wiring + `docs/web-i18n.md` | `playos-foundation` | not started |
| S150-T4 | Store portal i18n: `web/i18n/{en,de}.json`, loader integration, dynamic/state strings, Intl formatting | `playos-marketplace` | not started |
| S150-T5 | Publisher console + auth JS strings (`publisher.js`/`auth.js`/`auth-redirect.js`) via `t()` + Intl dates | `playos-foundation` | not started |
| S150-T6 | BFF `/activate` + error page localization; Keycloak `messages_de.properties`/locale wiring; `identity/scripts/check-keycloak-messages.sh` parity checker + `account.yml`/`identity.yml` CI wiring + tests | `playos-cloud` | not started |
| S150-T7 | German draft translation of core flows + parity across all three surfaces + fallback verification | `playos-foundation`, `playos-marketplace`, `playos-cloud` | not started |
| S150-T8 | Tests: parity checkers, Playwright locale switch/rendering, axe, visual/layout checks at 360/1280 px; docs + close-out | `playos-foundation`, `playos-marketplace`, `playos-cloud`, `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `i18n-check.py` passes in `playos-foundation` and `playos-marketplace`: `en.json` and `de.json` have identical
   keys, identical placeholder sets, non-empty values, sorted keys, allowlisted filenames; every `data-i18n`
   key used in HTML/JS exists in `en.json`; both checkers run in CI. `identity/scripts/check-keycloak-messages.sh`
   passes (Keycloak `messages_*.properties` key and placeholder parity + `theme.properties` `locales`) and runs
   in `account.yml` and `identity.yml`.
2. Opening any public page with `?lang=de` renders the German draft, sets `<html lang="de">`, persists the
   choice, and falls back to English for any missing key; with JS disabled the English page is intact; an
   invalid `?lang=` value is ignored.
3. Default-locale (en) pages are unchanged in content and pass the existing S144 checks (Lighthouse/axe/links/
   `check-site.sh`/`check-public-auth.sh`); visual baselines are stable or updated for `de` only where needed.
4. Store portal strings (catalog/front/detail/404/states/errors) come from `web/i18n/*.json`, render via
   `textContent`, work offline (SW caches locale files; fallback English), and respect the CSP (no inline
   script/style added).
5. Publisher console, `/activate` page and the Keycloak login/register/device pages show German under `de`
   (Keycloak locale picked up via browser/`ui_locales`; verified in a local stack or rendered HTML test).
6. Dates/sizes/counts use `Intl` with the active locale (no hard-coded English month names or manual KB/MB
   formatting left in the localized paths).
7. Layout checks at 360 px and 1280 px for the landing page, store catalog/detail, publisher console and
   `/activate` in `de` show no overflow or clipped text; axe remains clean (serious/critical 0).
8. `hreflang` alternates (head + sitemap) are present for localized public pages; `docs/web-i18n.md` documents
   the key convention, locale list, selection precedence and translation status.
9. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Host checks:** parity checkers in both repos + CI; `node --check`; `check-site.sh`/`check-public-auth.sh`/
  `check-web-tokens.sh`; Go tests for BFF template localization (`playos-cloud/internal/web`);
  `bash playos-cloud/identity/scripts/check-keycloak-messages.sh` locally and in `account.yml` + `identity.yml`.
- **Browser (Playwright):** `?lang=de`/switcher flow on landing, store and publisher pages; missing-key English
  fallback (temporarily remove a key in a fixture or assert via a test locale fixture); no-JS English page;
  offline locale fetch fallback (portal with SW + network disabled); axe per locale; layout screenshots at
  360/1280 px; existing visual suites forced to `lang=en` for stability.
- **Keycloak:** local identity stack login page with `ui_locales=de` (or browser locale) rendered and captured;
  confirm no missing-message fallback to raw keys.
- **On device (ROG Ally):** none — web surfaces only; the shell and device Store are out of scope for web
  localization (game-asset localization remains S130). No hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| English page regresses for no-JS/JS-failure users | English defaults stay in HTML; loader is an enhancement; explicit no-JS check |
| Flash of untranslated content or layout shift | apply strings before reveal where possible; CSS-driven truncation/wrapping; layout checks at two widths |
| Portal CSP blocked by inline scripts/styles | external `i18n.js` loaded with the existing external scripts; attributes/textContent only; no new inline style |
| Keycloak locale support incomplete | verify `theme.properties` locale entries and `messages_de.properties` on the local stack; fall back to English via Keycloak default |
| Key/placeholder drift between repos or locales | parity checker in CI with placeholder-set equality; shared naming convention documented |
| Translation quality or cultural issues | flagged community draft; native review called out in Result; `_meta` metadata records status |
| SW stale locale files after an update | cache version bump covers locale files; locale fetch falls back to English on error; test offline/update |

---

## Result

Not yet — filled at close-out.
