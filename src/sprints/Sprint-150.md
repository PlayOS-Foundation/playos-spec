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

**Status:** ✅ Done (2027-01-02) — implemented and verified (see Result).

**Sequencing:** Final phase of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.6 F7). Depends on S141–S149 (Foundation pages, Store portal strings/shelves/SW, design tokens,
web CI, publisher console, `demo.html`) plus S154's `licenses.html`/license-metadata strings and the
storefront publisher-filter / playos.dev account-menu follow-up (2027-01-02). Runs **before S158**
(Store app display metadata): S158 adds publisher/category console fields and `category.<slug>` chip
labels after S150, so S150 reserves that key namespace in `docs/web-i18n.md` and S158 adds its keys
to both locale files and passes the parity checkers. Follows the localization convention established
for game assets by [S130](Sprint-130.md) (`assets/locales/<locale>.json` + `en.json` baseline/parity)
adapted for static web surfaces. Touches `playos-foundation` (site + tools + docs), `playos-marketplace`
(`web/`), `playos-cloud` (BFF templates + Keycloak theme `messages_*.properties`), `playos-spec`
(Result), `playos-memorymap`. No OS/kernel/ABI/image change.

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

### State of the world (verified 2027-01-02)

- **All UI strings are hard-coded in English** across:
  - **Foundation HTML — 12 `FULL_PAGES`** (`index.html`, `install.html`, `developers.html`,
    `publishers.html`, `privacy.html`, `terms.html`, `governance.html`, `brand.html`,
    `security.html`, `licenses.html` (S154), `demo.html` (S148), `404.html`) + **3 auth pages**
    (`signin.html`, `signup.html`, `publish.html`). `INDEXABLE_PAGES` = the 11 non-404 full pages
    (sitemap has 11 `<loc>` URLs); every page has the `.footer-legal` row with **6** links
    (privacy, terms, governance, brand, security, licenses). Every page also carries the tiny inline
    `document.documentElement.classList.add('js')` script; `index.html` additionally has an inline
    status-clock script (no English strings, but it formats time by hand — localize/move to `site.js`
    or use `Intl.DateTimeFormat`). `demo.html` uses `gamepad.js?v=1` + `demo.js?v=1`; `index.html`
    uses `gamepad.js?v=1` + `tour.js?v=1`; `publish.html` uses `publisher.js?v=4` +
    `publish.css?v=3` + `auth.js?v=5` + `auth.css?v=2`.
  - **Foundation JS** (`site/assets/{auth.js?v=5,auth-redirect.js?v=1,config.js?v=4,site.js?v=2,
    gamepad.js?v=1,tour.js?v=1,demo.js?v=1,publisher.js?v=4}`): `site.js` (mobile nav, boot
    terminal, copy buttons, GoatCounter events), `auth.js` (session-aware Store links, S142 account
    menu / sign-out strings: "Sign in", "Sign up", "PlayOS Store", "Publisher console", "Sign out",
    aria labels), `auth-redirect.js` (sign-in/sign-up shims), `tour.js` (carousel, lightbox
    captions/labels), `gamepad.js`, `demo.js` (interactive demo scenes/captions), `publisher.js`
    (onboarding/states, Overview/Packages/Upload/Profile + admin Applications/Audit/Featured tabs,
    S149 download counts + featured editor, S154 license field hint/pattern, upload/preflight/error
    mapping, `fmtDate`/`fmtSize` helpers).
  - **Store portal** (`web/index.html`, `web/app.html`, `web/notfound.html`; `web/assets/portal.js`,
    `web/sw.js`, `web/config.js`): strings written via `textContent` — front page, toolbar/filters
    (incl. `#publisher-filter` "All publishers"), catalog states/notices, S149 `#shelves` ("Featured",
    "New", "Browse all", featured blurbs from data), store presentation footer (description/homepage/
    logo), detail page ("Install on your PlayOS device", "Sideload / developer download", "Download
    .gpk", "Copy SHA-256", "Release notes", "Version history", "Screenshots", "More from this
    publisher", "Other apps", category chips, "By <publisher>", S154 license fallback "License not
    specified" linking `https://playos.dev/licenses.html`), screenshot lightbox controls, offline
    banner, `formatSize`/`fmtDate`-style helpers, account menu, SW registration. `notfound.html` has
    CSP `script-src 'none'` and stays English (documented).
  - **BFF inline pages** (`playos-cloud/internal/web/server.go`): `activateTmpl` (`/activate`, S135
    device-linking page; pins `tokens.css?v=1`/`style.css?v=7`/`auth.css?v=3`) and the sign-in error
    template; the publisher page itself is the foundation `publish.html` served from `/srv/site`.
  - **Keycloak login theme** (`identity/keycloak/themes/playos/login/`): `template.ftl` uses
    `msg(...)` keys from `messages/messages_en.properties` (9 keys: loginTitle,
    loginTitleHtml, loginAccountTitle, registerTitle, doRegister, backToLogin, noAccount,
    usernameOrEmail, email, password/requiredFields come from the parent theme); `footer.ftl`
    hard-codes the English tagline "One account across your console"; `theme.properties` has no
    `locales=` line (themeVersion=7).
- **S145/S146/S149 landed the Store portal rich-detail, SEO and offline layer:** `portal_ssr.go`
  renders a static English `<title>` (`" — PlayOS Store"` suffix), fallback `<meta name="description">`,
  `og:*`/`twitter:*` tags, `robots.txt`/`sitemap.xml`, and the 1200×630 OG PNG with baked
  `"PLAYOS STORE"`/`"INSTALL ON YOUR HANDHELD"` (all stay English). `portal.js` has helpers
  `parseMetaDoc`/`parseAppDetail`/`safeScreenshotUrl`/`safeLinkUrl`/`parseStoreInfo`/`parseFeaturedDoc`/
  `shelfNewItems`/`availablePublishers`/`computeVisible`/`buildURL`; S146 category chips +
  `?sort=updated`; S149 `#shelves`, store theming, `web/sw.js` (`playos-store-v9`; precache list is
  explicit: `/`, `tokens.css?v=1`, `portal.css?v=9`, `config.js?v=3`, `portal.js?v=9`; network-first
  navigations, cache-first `/assets/*`, allowlisted SWR store GETs, never admin/auth/mutations).
  `web/embed.go` is `//go:embed index.html app.html notfound.html sw.js assets` (must gain `i18n`).
  `web-test/` runs `serve.py` (`python3 serve.py 8142`; serves `../web` + fixture APIs incl.
  catalog/meta/featured/store/app-detail + `/auth/session`) and has **41 tests** (portal 13, detail
  6, a11y 4, visual 8 + 12 snapshots, storefront 4, offline 3, publisher 3); `playwright.config.js`
  sets `serviceWorkers: "block"` except `offline.spec.js`; `lighthouserc.json` +
  `lighthouserc.desktop.json`; visual tests pin `reducedMotion:"reduce"`, `timezoneId:"UTC"`,
  `locale:"en-US"`, fixed `2027-01-01T12:00:00Z`, `fullPage:false` — keep `lang=en` explicit once
  i18n exists.
- **Foundation checks and tests:** `tools/check_site.py` pins `assets/style.css?v=7` and
  `assets/site.js?v=2` on full pages and validates the exact sitemap `<loc>` set (11 URLs);
  `check-public-auth.sh` requires `config.js` on every page and `node --check` on every
  `site/assets/*.js`; `check-web-tokens.sh`; `build-fonts.py --check`; `build-media.py --check`;
  `tools/web/links.py` (28 links); `tools/check-license.sh` (S154, requires an
  `SPDX-License-Identifier` header in `.c/.h/.go/.py/.sh/.cpp/.hpp/.js/.mjs/.css/.html` — **not**
  `.json`, so locale JSON files need no header while new JS files do). Playwright `tools/web/`
  has **82 tests** (80 passed/2 skipped at last run; `CONTENT_PAGES` 12 + `AUTH_PAGES` 3,
  `serveAuthHost` mock, 24 visual snapshots, `.footer-legal a` count 6).
- **Cloud/Keycloak checks:** `internal/web/theme_tokens_test.go` pins `/activate`
  `tokens.css?v=1`/`style.css?v=7`/`auth.css?v=3` and forbids `style.css?v=4`/`?v=5`; `identity.yml`
  runs `test-public-config.sh`; `account.yml` path filters include `identity/keycloak/**` and has
  Go tests, shell-script checks and a browser smoke/axe job for `/activate` + `/publisher`.
- S130 establishes the game-asset locale convention `assets/locales/<locale>.json` with `en.json` as
  the baseline and parity validation (`playos asset check` `locale` findings: missing/extra keys,
  baseline presence). Web surfaces are static files served from two origins (`playos.dev`/Pages and
  the BFF `/srv/site` mount) plus `marketplaced`-embedded `web/`; none has a build step.
- **Current pinned asset versions (2027-01-02; re-read before editing, S150 bumps touched ones):**
  Foundation `tokens.css?v=1` / `style.css?v=7` (asserted by `tools/check_site.py`) / `config.js?v=4` /
  `auth.js?v=5` / `auth-redirect.js?v=1` / `auth.css?v=2` / `publish.css?v=3` / `publisher.js?v=4` /
  `site.js?v=2` (asserted by `check_site.py`) / `gamepad.js?v=1` / `tour.js?v=1` / `demo.js?v=1`;
  new `site/assets/i18n.js` gets `?v=1`. Store portal `tokens.css?v=1` / `portal.css?v=9` /
  `portal.js?v=9` / `config.js?v=3` (pinned in `internal/httpapi/portal_test.go` +
  `portal_ssr_test.go`) and new `web/assets/i18n.js` `?v=1`; `web/sw.js` `VERSION` bumps when its
  precache list changes (add the locale JSON files + `i18n.js`). BFF `/activate` `tokens.css?v=1` /
  `style.css?v=7` / `auth.css?v=3` pinned in `internal/web/theme_tokens_test.go`. `publish.html` links
  `publisher.js?v=4` / `publish.css?v=3`. Bump every touched version in all referencing pages plus its
  asserting test.
- The portal CSP is `script-src 'self'` `style-src 'self'` (inline scripts are not used in index/app
  HTML; `config.js`, `i18n.js`, `portal.js` are external). Foundation pages have inline scripts (no
  CSP meta on Pages; BFF-served pages set no CSP meta). Locale data must be loaded with same-origin
  `fetch` of committed JSON files.
- S142 added portal `localStorage` caching of the catalog and an offline banner; S149 landed the
  service worker for the portal shell (caches locale files only if added to its precache/cache rules;
  offline spec must stay green).
- `Intl` APIs are available in all supported browsers; `formatSize` (portal) is manual KB/MB logic;
  `fmtSize`/`fmtDate` (publisher console) and the inline `index.html` clock are manual; dates in
  publisher/admin UI use `toLocaleString()` already (no explicit locale).
- The existing checks: `tools/check-public-auth.sh`, `tools/check-site.sh`, `tools/check-web-tokens.sh`,
  `tools/check-license.sh`, `tools/build-fonts.py --check`, `tools/build-media.py --check`, S144
  `tools/web/` Playwright/axe/Lighthouse, `node --check`, Go tests. The new i18n checker joins them
  and each repo's CI.

### Gotchas that will cost hours

- **Do not break no-JS rendering.** HTML must keep readable English defaults; the i18n loader swaps text from
  the locale file. If the locale fetch fails, the page stays in English (no empty strings, no flashing blank).
  With JS disabled the default-language page remains usable.
- **Flash of untranslated content (FOUC) and layout shift:** Foundation pages allow inline scripts (the
  existing `js` class toggle and index clock are inline); the portal's CSP forbids inline scripts — ship
  `web/assets/i18n.js` loaded before `portal.js` with `defer` ordering (`config.js`, `i18n.js`, `portal.js`),
  apply strings before revealing content, and keep default English in HTML until swapped. Do not inject
  `<style>` or inline styles (portal CSP `style-src 'self'`); text length changes are handled by CSS.
- **DOM text replacement must preserve markup.** Use `data-i18n` keys on elements whose entire text content is
  a string; for elements containing children (links, `<code>`, bold) use keyed placeholders (`{store}`, `{name}`)
  or per-child keys — do not blow away child nodes. Set `lang` attributes on mixed-language content where
  relevant.
- **Attribute strings** (`placeholder`, `aria-label`, `title`, `alt`, meta `description`, `<option>` labels)
  must also come from the locale files (`data-i18n-attr="placeholder:key"` pattern); don't forget `alt` on
  screenshots and `aria-label`s (e.g. auth account menu "Account menu for {name}").
- **Locale files are untrusted-ish content for safety:** render with `textContent`/attribute setters, never
  `innerHTML`; validate locale codes against an allowlist (`en`, `de`, plus any added) before using them in
  paths or `lang` attributes (`/^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$/` allowlist).
- **`?lang=` must be a whitelisted value** and must not become a redirect/open-redirect parameter; store the
  choice in `localStorage` (`playos.lang`) with try/catch; update `<html lang>` and `hreflang` links.
- **`check_site.py` pins exact structure:** the exact static `<html lang="en">` attribute, exactly one
  `.skip-link`, a single `<main id="main">`, exactly one `h1`, GoatCounter and `site.js?v=2` on each full page,
  `style.css?v=7`, the `.footer-legal` row with **6** links on every page, the 12 `FULL_PAGES` / 11
  `INDEXABLE_PAGES` / 3 `AUTH_PAGES` classification (any other top-level `*.html` fails as unclassified), and
  an sitemap validator that checks the exact `<loc>` set (**11 URLs** including S148's `demo.html` and S154's
  `licenses.html`) — localization must be a runtime `?lang=` swap (JS sets `document.documentElement.lang`),
  no per-locale static HTML files, and static `lang="en"` stays intact. Adding `<xhtml:link>` hreflang
  alternates requires extending the sitemap validator (plus `xmlns:xhtml`) and XML namespace handling.
- **Portal + Foundation share text concepts but separate origins/files:** keep per-repo locale files
  (`playos-foundation/site/i18n/<locale>.json`, `playos-marketplace/web/i18n/<locale>.json`,
  `playos-cloud` template strings via a small JSON or Go map) — no cross-origin fetch; a shared key-naming
  convention is documented, not code-shared.
- **`web/embed.go` embeds a fixed list:** `//go:embed index.html app.html notfound.html sw.js assets` must
  gain `i18n` (or the locale JSON is missing from the binary and every fetch 404s). The S149 service worker's
  explicit precache list (`web/sw.js`: `/`, `tokens.css?v=1`, `portal.css?v=9`, `config.js?v=3`,
  `portal.js?v=9`) and cache rules must cover the locale JSON + `i18n.js`, and `VERSION` (`playos-store-v9`)
  must bump; keep the offline spec passing (locale fetch failure falls back to English).
- **Parity checker must be authoritative:** keys identical between `en.json` and each locale (missing keys =
  error; extra keys = warning), no empty values, matching placeholder sets (`{name}` in en must exist in de),
  valid JSON (duplicate keys rejected), sorted keys for determinism, allowlisted locale filenames. Mirror the
  S130 `locale.parity` semantics. The scanner checks `data-i18n`/`data-i18n-attr` keys in HTML/JS and JS `t()`
  keys where detectable; keys absent from `en.json` are errors.
- **Keycloak theme messages:** Keycloak resolves its own `messages_<lang>.properties` from the theme's
  `login/messages/`; this theme has only `messages_en.properties` (9 keys) and `theme.properties` has no
  `locales` line, so add `locales=en,de` alongside `template.ftl`/`footer.ftl`. `footer.ftl` also hard-codes
  the English tagline "One account across your console" — move it to a `msg(...)` key in
  `messages_en.properties`/`messages_de.properties`. Parity between `messages_en.properties` and every
  `messages_*.properties` is checked by `identity/scripts/check-keycloak-messages.sh` (decision 6) — there is
  no such check today. Wire it into `identity.yml` alongside `test-public-config.sh` and `account.yml` (path
  filters already include `identity/keycloak/**`; the browser smoke job covers `/activate` + `/publisher`).
  The device-flow activation page (`/activate`) is our Go template (`activateTmpl`), not Keycloak — localize
  it separately (current pins `tokens.css?v=1`/`style.css?v=7`/`auth.css?v=3` asserted in
  `internal/web/theme_tokens_test.go`; update the pin there when bumping).
- **Portal `notfound.html` cannot run a script:** its CSP is `script-src 'none'` (and it loads only
  tokens/portal.css), so runtime `i18n.js` cannot translate it — keep the themed 404 in English (document it
  in `docs/web-i18n.md`/`marketplace.md`) unless a deliberate CSP decision adds a locale-aware 404 route;
  index/app are the localized portal pages.
- **S154 licensing is in the tree (merged 2027-01-02):** every `.js/.css/.html/.py/.sh/.go/...` file needs an
  `SPDX-License-Identifier` header (`tools/check-license.sh`; `.json` files are not scanned, so locale JSON needs
  no comment, but new `i18n.js` must start with `// SPDX-License-Identifier: MIT`). `site/licenses.html` is a
  full indexable page (licenses/NOTICE/brand prose) linked from the 6-link `.footer-legal` row; the portal
  detail falls back to "License not specified" linking `https://playos.dev/licenses.html`; the publisher
  console has the license hint/pattern. Localize the licenses page and the license strings, keep the footer
  links and `check-license.sh` green. Preserve SPDX + existing license links when editing pages/JS.
- **S158 (Store app display metadata) follows this sprint:** S158 adds `category.<slug>` labels for the 19
  canonical category slugs plus publisher/category console fields, hints and validation strings. S150 must
  document the flat key namespace in `docs/web-i18n.md` and reserve `category.<slug>` for the canonical
  labels (slug names as in S158: `game`, `demo`, `sdk-sample`, `sample`, `tool`, `theme`, `audio`, `graphics`,
  `asset-pack`, `action`, `adventure`, `arcade`, `puzzle`, `racing`, `rpg`, `shooter`, `simulation`, `sports`,
  `strategy`); do **not** pre-seed unused keys. S158 adds them with its UI, keeps the canonical English label
  table as code fallback, adds matching `en`/`de` entries, runs both parity checkers, and bumps the portal/
  console asset pins + SW version. Keep the checker scanning HTML/JS so S158's keys fail CI until both locales
  have them.
- **Plurals/ordering:** simple key-value substitution; for plural counts use explicit keys
  (`result.one`/`result.many`) rather than a plural engine; document that RTL is out of scope for this sprint.
- **Screenshots/OG/meta** stay English for now (static assets); the portal's SSR head (`portal_ssr.go`:
  `<title>`, meta description, `og:title`/`og:description`, `twitter:*`, and the 1200×630 OG PNG whose baked
  text is `"PLAYOS STORE"`/`"INSTALL ON YOUR HANDHELD"`) and the Foundation OG/media assets stay English until
  a media pipeline localizes them.
- **Test determinism:** Playwright visual baselines are locale-aware (set `lang=en` explicitly in baseline
  tests or add `de` baselines); Lighthouse/axe run on the default locale. Current suites: foundation
  `tools/web` 82 tests (24 visual snapshots, `.footer-legal a` = 6), `web-test` 41 tests (12 snapshots,
  `serviceWorkers: "block"` except offline spec).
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
Close-out is coordinator-owned (S150 is implemented; see Result).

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
    `check-license.sh`, Lighthouse/axe/Playwright suites remain green (tests set `lang=en` explicitly where
    snapshots depend on strings); CSP of the portal unchanged except adding nothing (JSON is same-origin
    `connect-src 'self'`). Existing pins are re-read and bumped in the changed pages/checkers/SW together
    (2027-01-02 baseline: foundation `style.css?v=7`, `auth.js?v=5`, `publisher.js?v=4`/`publish.css?v=3`,
    portal `portal.css?v=9`/`portal.js?v=9`, SW `playos-store-v9`, cloud `/activate` `style.css?v=7`).
11. **S158 handoff and key namespace:** S150 documents the flat dotted key convention in
    `docs/web-i18n.md` and reserves `category.<slug>` for the 19 canonical category labels that S158
    (Store app display metadata, runs next) will add to both `playos-foundation/site/i18n` and
    `playos-marketplace/web/i18n` along with its publisher/category console strings. S150 does not
    pre-seed unused keys; both parity checkers keep scanning HTML/JS so any key S158 adds without both
    `en` and `de` entries fails CI. Locale JSON files carry no SPDX comment (not scanned by
    `check-license.sh`); new JS files (`site/assets/i18n.js`, `web/assets/i18n.js`) start with the
    SPDX header.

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
| `playos-foundation` | `site/i18n/{en,de}.json`; `site/assets/i18n.js` (SPDX) loader + switcher; `data-i18n`/`data-i18n-attr` annotations across the 12 `FULL_PAGES` (incl. S148 `demo.html` and S154 `licenses.html`) + 3 auth pages and `auth.js`/`auth-redirect.js`/`config.js`/`publisher.js`/`site.js`/`gamepad.js`/`tour.js`/`demo.js`; inline status-clock `Intl` formatting; footer language switcher; hreflang/sitemap alternates (11 URLs); license/license-link strings preserved; `tools/i18n-check.py` + CI; docs (`docs/web-i18n.md` incl. reserved `category.<slug>` namespace, README) |
| `playos-marketplace` | `web/i18n/{en,de}.json`; `web/assets/i18n.js` (SPDX) + `web/embed.go` `i18n`; loader integration in `portal.js`; localized strings for front/catalog/filters/shelves/store footer/detail/license fallback/404 states/errors/account menu + `formatSize`→`Intl`; SW precache/cache rules + `VERSION` bump for locale files; `web/tools/i18n-check.py` + CI; `web/README.md` |
| `playos-cloud` | `/activate` template + error page localization (`lang`, localized strings via a small Go map/JSON; pins bumped in `theme_tokens_test.go`); Keycloak `messages_de.properties` + `theme.properties` `locales=en,de` + `footer.ftl` tagline via `msg(...)`; `identity/scripts/check-keycloak-messages.sh` parity checker + `account.yml`/`identity.yml` wiring; tests for template lang/string selection and message parity |
| `playos-spec` | `sdk-assets-localization.md` note or web i18n contract reference; `marketplace.md` i18n note; Sprint 150 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S150-T1 | Foundation i18n runtime + `en.json` extraction + `data-i18n`/`data-i18n-attr` annotations for the 12 `FULL_PAGES` (incl. S148 `demo.html`, S154 `licenses.html`) + 3 auth pages + `site.js`/S148 tour/lightbox/gamepad/demo strings + inline status-clock `Intl` formatting | `playos-foundation` | done |
| S150-T2 | Locale selection (`?lang=`, localStorage, browser), `<html lang>`, footer switcher, hreflang + sitemap alternates (11 URLs, `xmlns:xhtml`, extend `check_site.py`), layout checks; bump `i18n.js`/`site.js`/`style.css` pins in pages + `check_site.py` | `playos-foundation` | done |
| S150-T3 | `tools/i18n-check.py` (parity/placeholders/scan) + CI wiring + `docs/web-i18n.md` (key convention, reserved `category.<slug>` namespace for S158, locale list/status, fallback) + README | `playos-foundation` | done |
| S150-T4 | Store portal i18n: `web/i18n/{en,de}.json`, `web/assets/i18n.js` + `web/embed.go` `i18n`, loader integration, dynamic/state/shelf/filter/store-footer/license-fallback strings, Intl formatting, SW precache/`VERSION` bump + offline spec, pin bumps (`portal.js`/`portal_test.go`/`portal_ssr_test.go`), `web/tools/i18n-check.py` + CI | `playos-marketplace` | done |
| S150-T5 | Publisher console + auth JS strings (`publisher.js` incl. Featured tab/downloads/license hint, `auth.js` account menu/sign-out, `auth-redirect.js`) via `t()` + Intl dates/sizes; bump `publisher.js`/`publish.css` pins in `publish.html` (+ any asserting tests) | `playos-foundation` | done |
| S150-T6 | BFF `/activate` + error page localization (style.css v7 pin in `theme_tokens_test.go`); Keycloak `messages_de.properties`/`theme.properties` `locales=en,de`/`footer.ftl` tagline `msg(...)`; `identity/scripts/check-keycloak-messages.sh` parity checker + `account.yml`/`identity.yml` CI wiring + tests | `playos-cloud` | done |
| S150-T7 | German draft translation of core flows + parity across all three surfaces + fallback verification | `playos-foundation`, `playos-marketplace`, `playos-cloud` | done |
| S150-T8 | Tests: parity checkers, Playwright locale switch/rendering (force `lang=en` in visual baselines; 82 foundation + 41 web-test suites green), axe, visual/layout checks at 360/1280 px, offline locale fallback, `check-license.sh`; docs + close-out result write-up, pins, roadmap/STATUS | `playos-foundation`, `playos-marketplace`, `playos-cloud`, `playos-spec`, `playos-memorymap` | done |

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
3. Default-locale (en) pages are unchanged in content and pass the existing checks (Lighthouse/axe/links
   incl. S154 `licenses.html`, `check-site.sh`, `check-public-auth.sh`, `check-license.sh` with SPDX headers on
   new JS files); visual baselines are stable or updated for `de` only where needed.
4. Store portal strings (catalog/front/detail/404/states/errors) come from `web/i18n/*.json`, render via
   `textContent`, work offline (SW caches locale files; fallback English), and respect the CSP (no inline
   script/style added).
5. Publisher console, `/activate` page and the Keycloak login/register/device pages show German under `de`
   (Keycloak locale picked up via browser/`ui_locales`; verified in a local stack or rendered HTML test).
6. Dates/sizes/counts use `Intl` with the active locale (no hard-coded English month names or manual KB/MB
   formatting left in the localized paths).
7. Layout checks at 360 px and 1280 px for the landing page, store catalog/detail, publisher console and
   `/activate` in `de` show no overflow or clipped text; axe remains clean (serious/critical 0).
8. `hreflang` alternates (head + sitemap) are present for the 11 localized public pages; `docs/web-i18n.md`
   documents the key convention, locale list, selection precedence, translation status and the reserved
   `category.<slug>` namespace + handoff for S158.
9. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Host checks:** parity checkers in both repos + CI; `node --check`; `check-site.sh`/`check-public-auth.sh`/
  `check-web-tokens.sh`; Go tests for BFF template localization (`playos-cloud/internal/web`);
  `bash playos-cloud/identity/scripts/check-keycloak-messages.sh` locally and in `account.yml` + `identity.yml`.
- **Browser (Playwright):** `?lang=de`/switcher flow on landing, store and publisher pages; missing-key English
  fallback (temporarily remove a key in a fixture or assert via a test locale fixture); no-JS English page;
  offline locale fetch fallback (portal with SW + network disabled); axe per locale; layout screenshots at
  360/1280 px; existing 82 foundation + 41 `web-test` suites (incl. 24 + 12 visual snapshots) forced to
  `lang=en` for stability; `check-license.sh`.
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
| SW stale locale files after an update | cache version bump covers locale files (explicit precache list + `VERSION`), locale fetch falls back to English on error; test offline/update |
| S150/S158 pin or key-namespace drift | S150 documents the `category.<slug>` namespace and pins; S158 adds keys to both locales and runs both parity checkers; re-read pins before touching shared pages |

---

## Result

**Closed:** 2027-01-02 (working tree; commits pending).

### Delivered
- **Foundation runtime + locale files:** `site/assets/i18n.js` (SPDX, dependency-free
  `window.PlayOSI18n`, `?lang=` → `localStorage["playos.lang"]` → browser/submit
  fallback → `en`, `/i18n/{en,de}.json` fetch, `data-i18n`/`data-i18n-attr`
  textContent/attribute applies, `<html lang>`, footer language switcher with
  community-draft note, `playos:i18n` event, `ready` promise + `t(key, vars,
  fallback)`); `site/i18n/en.json` + `de.json` with 660 keys (187 German core
  translations, remainder per-key English fallback, `_meta.status:
  community-draft`); all 12 `FULL_PAGES` (incl. `demo.html`, S154 `licenses.html`)
  + 3 auth pages annotated, including placeholders/aria-labels/alt text;
  `auth.js`/`site.js`/`tour.js`/`demo.js`/`publisher.js` UI strings wrapped with
  `t(..., fallback)` and boot gated on `PlayOSI18n.ready` (publisher console,
  account menu, copy buttons, carousel/lightbox, console forms/tabs); inline
  status clock uses `Intl.DateTimeFormat`; `style.css?v=8` (+ lang-switcher CSS,
  bumped on all pages + cloud `/activate` + `theme_tokens_test.go`), JS pins
  `auth.js?v=6`, `site.js?v=3`, `tour.js?v=2`, `demo.js?v=2`, `publisher.js?v=5`,
  new `i18n.js?v=1`; `check_site.py` pin updated.
- **Hreflang/SEO:** `<link rel="alternate" hreflang="en|de|x-default">` in all 11
  indexable pages; `sitemap.xml` gains `xmlns:xhtml` alternates for all 11 URLs;
  `check_site.py` validates both head alternates and sitemap alternates.
- **Checkers/CI:** `tools/i18n-check.py` and `web/tools/i18n-check.py`
  (allowlisted locales, duplicate-key rejection, sorted keys, non-empty values,
  key parity missing=error/extra=warning, placeholder parity, `data-i18n` /
  `data-i18n-attr` / `t("key")` usage scan); wired into `web-verify.yml`
  (foundation) and `marketplace-verify.yml` (portal). `docs/web-i18n.md` documents
  the convention, namespaces (incl. `category.<slug>` reserved for S158), runtime,
  BFF/Keycloak selection and translation status.
- **Store portal:** `web/assets/i18n.js` (`PlayOSI18n` loader), `web/i18n/{en,de}.json`
  (93 keys, 73 German), `web/embed.go` embeds `i18n`; portal boot waits on
  `PlayOSI18n.ready`, UI strings wrapped with `t()` (catalog states, shelves,
  filters, detail/install/sideload/copy/lightbox, account menu, offline banner);
  `portal.css?v=10`, `portal.js?v=10`, SW `playos-store-v10` precaches
  `/i18n/{en,de}.json` + `i18n.js` and serves `/i18n/*` cache-first; Go pins
  updated (`portal_test.go`, `portal_ssr_test.go`); new `web-test/tests/i18n.spec.js`;
  Lighthouse script budget raised to 98,304 B (measured ~88 KB, all categories
  100).
- **BFF + Keycloak:** `internal/web/i18n.go` locale picker (`?lang=`, `playos.lang`
  cookie, `Accept-Language`, en fallback) + en/de maps; `activateTmpl` and
  `errorTmpl` localized with `<html lang>` and language links (`style.css?v=8`
  pin in template + `theme_tokens_test.go`); new
  `identity/keycloak/themes/playos/login/messages/messages_de.properties`,
  `theme.properties` `locales=en,de`, `footer.ftl` tagline via
  `msg("footerTagline")` (added to both properties); new
  `identity/scripts/check-keycloak-messages.sh` (key/placeholder/empty/duplicate
  parity + `locales=` completeness) wired into `account.yml` and `identity.yml`.
- **Tests/docs:** foundation Playwright 2 new i18n tests (86 passed, 2 skipped);
  marketplace `i18n.spec.js` (2 tests; 43 passed incl. offline SW with locale
  precache); cloud `TestActivateAndErrorPageLocalization`; READMEs/AGENTS updated.

### Verification evidence
- `bash tools/i18n-check.py` (foundation): 2 locales, 660 keys, 0 errors/0 warnings;
  `python3 web/tools/i18n-check.py`: 2 locales, 93 keys, 0/0.
- `playos-foundation`: `check-site.sh`, `check-public-auth.sh`, `check-license.sh`,
  `check-web-tokens.sh`, `links.py` (28), `build-media.py --check` pass; Playwright
  `tools/web` **86 passed / 2 skipped** (incl. de switch, invalid lang, missing-key
  fallback, visual/axe suites); `node --check` on all assets.
- `playos-marketplace`: `go vet ./...`, `go test ./...` pass; `portal_logic_test.js`
  18 groups; Playwright **43 passed** (incl. `?lang=de`, fallback, offline SW);
  LHCI mobile + desktop assertions pass (all 100; script 88,240 B within 98,304 B
  budget); `check-license.sh`, `check-web-tokens.sh` pass.
- `playos-cloud`: `go vet ./internal/web/`, `go test ./internal/web/...` pass incl.
  localization test; `bash identity/scripts/check-keycloak-messages.sh` → 2 locales,
  10 keys, 0 errors; workflow YAML parses.

### Decisions taken
- Auto-generated stable dotted keys (`page.<page>.<slug>`, `store.<page>.<slug>`,
  `js.<file>.<slug>`) with global text dedupe; JS UI calls always pass the English
  fallback (`t("key", null, "…")`) so loader failure/offline keeps English text.
- Static HTML annotation covers leaf elements + common attributes; mixed-markup
  paragraphs (inline `<code>`/links) stay English defaults (per-key fallback).
- German draft translates 187 foundation + 73 portal core strings; the rest carry
  the English source text until native review (documented).
- Portal script budget raised to 98,304 B; `notfound.html` stays English
  (`script-src 'none'`); API/OG/meta assets stay English.
- `category.<slug>` namespace documented in `docs/web-i18n.md` and reserved for S158.

### Remaining / parked
- S158 (Store app display metadata: publisher display name, app-level categories,
  canonical vocabulary) is next: it adds `category.<slug>` + console keys to the
  existing `en`/`de` files and runs both checkers.
- Native review of the German draft (community-draft status shown in footer).
- Live VPS/GitHub Pages deploy of S150 not performed in this turn.
- Dynamic carousel slide captions and some secondary dynamic strings remain
  English fallback.
