# Sprint 144 — Web Trust, Accessibility, Discoverability and CI Quality Gates

**Goal:** Give the public web surfaces the legal/trust pages a real product needs, a WCAG 2.2 AA accessibility
baseline, proper discoverability metadata (robots, sitemap, structured data, social cards), privacy-friendly
funnel analytics, and automated browser-level quality gates (external links, axe, Lighthouse budgets,
Playwright smoke + visual baselines) wired into CI.

**Primary outcome:** `playos.dev` publishes privacy, terms, governance, brand and security-disclosure pages;
foundation, store and BFF auth pages pass committed Playwright smoke + axe checks and Lighthouse budgets in
CI; and `robots.txt`, `sitemap.xml`, JSON-LD, canonical/OG/Twitter metadata, `color-scheme` and GoatCounter
funnel events are live on the Foundation site (store app-page crawlability and SSR meta remain
[Sprint 146](Sprint-146.md)).

**Status:** ✅ Done (2027-01-01) — implemented and verified locally; see Result. Realigned 2027-01-01
after S141–S143 landed (page/tooling inventory, workflow wiring, budgets, cache-bust coupling and the
BFF test strategy updated to the current tree).

**Sequencing:** Phase 1 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
items A10, F1–F6). [Sprint 141](Sprint-141.md), [Sprint 142](Sprint-142.md) and [Sprint 143](Sprint-143.md)
are **done 2027-01-01**; S144 runs next, before [Sprint 145](Sprint-145.md). Touches `playos-foundation`
(primary: pages, metadata, tooling, new workflow), `playos-marketplace` (`web-test/`, workflow, possibly
portal CSS a11y tweaks), `playos-cloud` (`account.yml` new job, `tools/webtest/`, possibly
`internal/web/server.go` activate template version + test), `playos-spec` (testing note if needed, Result),
`playos-memorymap`. No OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-marketplace playos-cloud playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§4.1 A10, §4.6 F1–F6, §3 principles), `playos-foundation/site/*` (8 pages + assets
+ data), `playos-foundation/tools/` (`check-public-auth.sh`, `check-site.sh`, `check_site.py`,
`check-web-tokens.sh`, `gen-site-data.py`, `build-fonts.py`), `playos-foundation/docs/web-motion.md`,
`playos-foundation/.github/workflows/deploy.yml`, `playos-marketplace/.github/workflows/marketplace-verify.yml`,
`playos-marketplace/web/*` + `web/tests/portal_logic_test.js` + `web/tools/check-web-tokens.sh`,
`playos-cloud/.github/workflows/{account,identity}.yml`, `playos-cloud/cmd/web/main.go`,
`playos-cloud/internal/web/{server.go,publisher.go,theme_tokens_test.go}`, and [Sprint 141](Sprint-141.md),
[Sprint 142](Sprint-142.md), [Sprint 143](Sprint-143.md), [Sprint 133](Sprint-133.md),
[Sprint 126](Sprint-126.md).

### State of the world (verified 2027-01-01, after S141–S143)

- **Foundation site (`playos-foundation/site/`) — 8 pages + assets + data:**
  - Full pages with skip link, `<main id="main">`, one `h1`, tokens/style CSS, `nav-toggle`, `auth.js`, `site.js`:
    `index.html`, `install.html`, `developers.html`, `publishers.html`, `404.html`.
  - Auth chrome pages (no skip link; `auth.css`; classified as `AUTH_PAGES` in `check_site.py`):
    `signin.html`, `signup.html`, `publish.html` (publish is served at `auth.playos.dev/publisher`).
  - Assets: `assets/tokens.css` (canonical, pinned), `style.css?v=4`, `auth.css`, `publish.css`,
    `auth.js?v=4`, `site.js?v=1`, `auth-redirect.js?v=1`, `config.js?v=4`, WOFF2 fonts + TTF sources +
    OFL licenses, 12 PNG screenshots (1.4 MB, lazy-loaded carousel), `og.png` (1200×630); `data/shipped.json`,
    `data/releases.json`, `data/store-snapshot.json` (3 JSON files, 7.3 KB total).
  - **Discoverability gaps today:** no `robots.txt`, no `sitemap.xml`, no JSON-LD, no `twitter:*` tags on any
    page; `rel="canonical"` exists on `index/install/developers/publishers/publish.html` only (none on `404`,
    `signin`, `signup`); OG tags exist on the 4 content pages; `404.html`/`signin`/`signup` carry
    `robots noindex`. `<meta name="color-scheme">` exists only on the 3 portal pages (tokens.css sets
    `color-scheme: dark` in CSS for foundation pages but no meta tag).
  - **Analytics today:** GoatCounter (`https://playos.goatcounter.com/count`, cookieless) is loaded only on
    `index.html` and `404.html`; `install/developers/publishers` do not load it; no events are sent; no
    `data-*` event hooks exist.
  - **Measured asset sizes (budget baseline):** `index.html` 44.9 KB (9.7 KB gz), `install.html` 19.5 KB
    (5.4 KB gz); `tokens.css` 2.7 KB + `style.css` 35.5 KB (7.2 KB gz combined CSS); `site.js` 14.8 KB
    (4.0 KB gz) + `auth.js` 2.3 KB (1.0 KB gz); largest WOFF2 22.5 KB (six faces, only used faces load);
    screenshots are below-the-fold `loading="lazy"`; the initial viewport has no raster images.
  - **Checks/tooling today:** `tools/check-public-auth.sh` (auth wiring + `node --check` all JS),
    `tools/check-web-tokens.sh` (tokens pin, no redeclaration, shared classes), `tools/check-site.sh`
    (= `gen-site-data.py --check` + `tools/check_site.py`: HTML balance, required meta/landmarks/skip link/`h1`,
    internal links + anchors, copy targets, data refs, no build tooling under `site/`, `node --check`),
    `tools/gen-site-data.py`, `tools/build-fonts.py`. `playos-foundation/.github/workflows/deploy.yml` runs
    `check-public-auth.sh` → `check-web-tokens.sh` → best-effort `gen-site-data.py --all` → `check-site.sh`
    → Pages upload/deploy. **No axe, Lighthouse, Playwright, external-link check or PR workflow exists.**
  - `tools/check_site.py` classifies every page as `FULL_PAGES` (5 pages) or `AUTH_PAGES` (3) and fails on
    unclassified pages — new trust pages must be added to `FULL_PAGES`.
- **Store portal (`playos-marketplace/web/`) — 3 pages:**
  - `index.html`, `app.html`, `notfound.html` load `/assets/tokens.css?v=1` + `/assets/portal.css?v=5`
    (+ `portal.js?v=4`) with production CSP meta (no dev origins), `color-scheme: dark` meta, skip link,
    `main#main`, result-count-only `aria-live`, focus-visible rings, pointer-gated hover, 44 px coarse-pointer
    targets, reduced-motion collapse, an accessible account menu (Escape/outside-click/focus) and the
    verified/offline states from S142.
  - Tests: 5 Go tests in `internal/httpapi/portal_test.go` (shell/assets, app/404, API isolation, CSP/shell
    markers, configured dev-origin injection); `node web/tests/portal_logic_test.js` (10 groups);
    `web/tools/check-web-tokens.sh`. `marketplace-verify.yml` (path-filtered on `cmd/** internal/** api/**
    deploy/** worker/** web/** Dockerfile go.mod go.sum .github/**`) runs Go checks + `worker-verify` +
    `portal assets` step (`node --check portal.js config.js`, `node web/tests/portal_logic_test.js`,
    `bash web/tools/check-web-tokens.sh`, HTML presence + CSP grep). **No axe/Playwright/Lighthouse/external
    link check.**
  - S142/S143 verification ran an ad-hoc headless-Chromium smoke (22 checks: pagination, notice, store
    identity, URL state/reload/back/scroll, handoff, ETag/304, offline banner, no-match clear,
    role-gated account menu, signed-out guest, deep link, canonical redirect) and a 9-check fonts/motion pass
    from `/tmp` scripts — **not committed**. S144 turns these into committed Playwright tests with fixtures.
- **BFF pages (`playos-cloud`):**
  - `/activate` is an inline Go template in `internal/web/server.go` (loads `/assets/tokens.css?v=1`,
    `/assets/style.css?v=4`, `/assets/auth.css?v=3`); `/publisher` serves the Foundation `site/publish.html` +
    `publisher.js` from `SiteDir`; error page links `/assets/auth.css`.
  - `cmd/web/main.go` is standalone: `PLAYOS_WEB_ISSUER` and `PLAYOS_WEB_REDIRECT_URL` (or `PLAYOS_WEB_ORIGIN`)
    are required; `PLAYOS_WEB_SITE_DIR`, `PLAYOS_WEB_ADDR`, `PLAYOS_WEB_SESSION_KEY` are optional; it starts
    **without connecting to Keycloak** and serves `/activate` (signed-out form) and `/publisher` (static page)
    without OIDC. Go tests: 16 in `internal/web` (publisher/auth proxy, session roles, activate, static index,
    origins, CORS, theme tokens, WOFF2 MIME, `/activate` asset versions).
  - Workflows: `account.yml` (Go tests/vet, shell checks, OpenAPI YAML, mock/daemon builds, Docker images;
    path filters `cmd/** internal/** api/** migrations/** daemon/** tests/** identity/scripts/**
    identity/postgres/init/** docs/cloud-services-selfhost.md go.mod go.sum Dockerfile* .dockerignore
    .github/workflows/account.yml`) and `identity.yml` (live Compose stack contract tests; paths
    `identity/** tests/identity/**`). Neither runs a browser.
- **CI/tooling availability:** GitHub-hosted Ubuntu runners with Node available (`actions/setup-node@v4`,
  use **node-version 22**). On this host: Node 22.23, npm 12, Playwright **1.66.1** with Chromium 1260 cached
  (usable for writing/running the tests locally). No `package.json` exists in any of the three repos yet;
  `site/` must stay free of build tooling (`check-site.sh` enforces).
- **Docs/external hosts linked from the site:** `playos-foundation.github.io/playos-spec/…` (mdBook),
  `auth.playos.dev`, `store.playos.dev`, `playos.dev`, `github.com/PlayOS-Foundation`,
  `github.com/PlayOS-Foundation/playos-refdistro/releases…`, `gc.zgo.at/count.js`, `playos.goatcounter.com`.

### Gotchas that will cost hours

- **No build step in the shipped site.** Browser tooling lives in `playos-foundation/tools/web/`,
  `playos-marketplace/web-test/` and `playos-cloud/tools/webtest/` (own `package.json` + committed
  `package-lock.json`, `node_modules/` gitignored) and never under `site/` or the embedded `web/` tree.
  `check-site.sh` fails if `site/` grows `package.json`/`node_modules`.
- **New pages must be classified in `check_site.py`.** Add `privacy.html`, `terms.html`, `governance.html`,
  `brand.html`, `security.html` to `FULL_PAGES` (else `site checks FAIL … unclassified page`), give them the
  full chrome (skip link, `main#main`, one `h1`, required meta) and footer links.
- **Cache-bust coupling when editing assets:** modifying `style.css` (e.g. `.footer-legal`) requires bumping
  `style.css?v=4 → ?v=5` in **all 8 foundation pages and the inline `activateTmpl` in
  `playos-cloud/internal/web/server.go`**, plus updating `TestActivatePageLoadsTokensAndBumpedStyleAsset`
  (expects `style.css?v=4`). Modifying `site.js` (analytics event handler) requires `site.js?v=1 → ?v=2` in
  the 5 pages that load it. Modifying `portal.css` (a11y tweaks) requires `portal.css?v=5 → ?v=6` in all 3
  portal pages **and** `internal/httpapi/portal_test.go` (asserts the exact version strings). `portal.js`
  stays `?v=4` unless edited. `check-site.sh` resolves every local `<link href>`, so mismatched versions are
  caught only where the version is asserted in Go tests — bump deliberately.
- **No inline scripts/styles in the portal (CSP `script-src 'self'`, `style-src 'self'`).** Event hooks on
  portal HTML/JS must stay in external files; foundation pages have no CSP meta but keep new JS in
  `site/assets/*.js` anyway (and every `site/assets/*.js` is `node --check`ed by both `check-public-auth.sh`
  and `check-site.sh`).
- **GoatCounter event API:** call `window.goatcounter.count({ path: "/event/<name>", title: <name> })` only
  when `window.goatcounter && typeof window.goatcounter.count === "function"` (the script is `async` and
  absent/offline in CI/tests). Wrap in try/catch and never let analytics block navigation. Use one delegated
  `click` listener in `site.js` for `[data-gc-event]` so dynamically rendered links (SDK bundle link, store
  spotlight cards, download rows) are covered too.
- **Deterministic browser tests:** block all non-localhost requests with `context.route` (stub
  `https://auth.playos.dev/auth/session` and `https://store.playos.dev/**` as needed), use
  `reducedMotion: "reduce"` for visual/reveal tests, and freeze the status-bar clock
  (`page.clock.setFixedTime`) in screenshot tests — otherwise the live clock minute makes snapshots flaky.
  The store portal needs `?catalog=fixture-catalog.json` + routed store/session endpoints (the S142 ad-hoc
  script is the reference behaviour).
- **Lighthouse runs against a locally served static site** (`python3 tools/web/serve.py 8080` started in the
  workflow); external hosts are blocked with `settings.blockedUrlPatterns` (`*goatcounter*`,
  `https://store.playos.dev/*`) so budgets are deterministic. LHCI's `staticDistDir` is unsuitable (it would
  scan auth shims/404); use an explicit `collect.url` list.
- **`noindex` on `app.html`:** leave it; crawlability of store app pages and SSR meta are
  [Sprint 146](Sprint-146.md).
- **Cross-origin auth fetches fail in CI by design**: foundation pages and the portal must keep falling back
  to the signed-out UI; tests assert that (no test may require `auth.playos.dev`).
- **Cloud BFF page test strategy (verified):** `go run ./cmd/web` starts with a dummy issuer/redirect and
  `PLAYOS_WEB_SITE_DIR` pointing at a checked-out `playos-foundation/site`; `/activate` and `/publisher`
  render signed-out without Keycloak. Do **not** try to drive login/OIDC in this test.
- **Check `actions/setup-node` version:** pin `actions/setup-node@v4` with `node-version: 22`; older Node-20
  actions emit deprecation warnings on current runners.
- **Privacy copy must be accurate:** accounts — email + password held by the self-hosted reference Keycloak
  (social IdPs are not live); device-link tokens sealed on device; optional cloud saves / leaderboards /
  achievements; publisher applications in accountd + marketplace; GoatCounter is cookieless page-view
  analytics (no personal data, no cookies); the BFF `playos_session` cookie is essential (no advertising
  cookies). Do not invent jurisdiction/legal-entity claims.
- **Accessibility automation is a floor, not proof:** axe catches only part of WCAG; record a manual
  keyboard-only pass (Tab/Enter/Escape, skip link, account menu, lightbox/carousel controls) and a
  reduced-motion pass in the Result. Existing anchors: contrast was measured AA in S142 (`--muted`
  7.7–9.6:1, `--faint` 4.8–6.1:1); `aria-live` is result-count only.
- **`check-public-auth.sh` and `check-site.sh` are hard gates in deploy**: any page/meta/footer change must
  keep them green (run all three foundation checks before pushing).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 144 — Web Trust, Accessibility, Discoverability and CI Quality Gates.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-144.md — the complete, agent-ready
spec. Also read playos-foundation/docs/web-experience-propositions.md (§4.1 A10, §4.6 F1–F6),
playos-foundation/site/* and tools/*, playos-marketplace/web/*, playos-cloud/cmd/web/main.go and
internal/web/server.go.

WORK ISOLATED: implement in playos-foundation (trust pages, metadata, analytics hooks, tooling, new
web-verify workflow), playos-marketplace (web-test browser suite + workflow, minimal portal a11y fixes),
playos-cloud (account.yml web-pages job + tools/webtest, activate template version bump + test).
Task S144-T7 (close-out) is coordinator-owned.

DELIVERABLE: privacy/terms/governance/brand/security pages (classified FULL_PAGES, footer legal links on
every foundation page); robots.txt + sitemap.xml + canonical/OG/Twitter/color-scheme on all indexable pages
+ JSON-LD on index; GoatCounter loaded on all full pages with [data-gc-event] funnel events via site.js
(site.js?v=2; style.css?v=5 if edited incl. activateTmpl + Go test); axe-clean (0 serious/critical) pages;
committed Playwright smoke + visual baselines + axe suites for foundation (tools/web), store portal
(web-test with catalog fixture) and BFF auth pages (tools/webtest against a locally started cmd/web);
external link checker; Lighthouse CI budgets; web-verify.yml + marketplace-verify/account workflow wiring;
all existing checks/tests green (check-public-auth, check-web-tokens, check-site, gen-site-data --check,
build-fonts --check, go test in marketplace/cloud, node --check, portal logic tests).

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C playos-marketplace
status -sb && git -C playos-cloud status -sb, then read the pages, tools, workflows and tests named above.
Commit per repo (foundation/marketplace/bff prefixes). Run the full local check matrix and Playwright/axe/
Lighthouse locally before finishing.
```

---

## Decisions locked

1. **Trust pages are static HTML on playos.dev.** Add `privacy.html`, `terms.html`, `governance.html`,
   `brand.html`, `security.html` under `site/` with the full chrome (tokens + `style.css`, skip link,
   `main#main`, one `h1`, required meta, footer). Add a `footer-legal` links row (Privacy · Terms · Governance ·
   Brand · Security) to **all 8 existing pages** (full + auth shims) plus the new pages; style it in
   `style.css` (`.footer-legal`). Register the five new pages in `FULL_PAGES` in `tools/check_site.py`.
   Content is factual and short (see gotcha for the copy checklist); `security.html` directs reports to
   GitHub security advisories on the affected `PlayOS-Foundation` repository.
2. **Discoverability metadata:**
   - `site/robots.txt`: `User-agent: * / Allow: / / Disallow: /signin.html /signup.html /publish.html` +
     `Sitemap: https://playos.dev/sitemap.xml`.
   - `site/sitemap.xml`: the 9 public URLs (`https://playos.dev/`, `/install.html`, `/developers.html`,
     `/publishers.html`, `/privacy.html`, `/terms.html`, `/governance.html`, `/brand.html`,
     `/security.html`).
   - Every **indexable** page (`index/install/developers/publishers` + the 5 trust pages) carries:
     `rel="canonical"`, `og:title`, `og:description`, `og:type`, `og:url`, `og:image`
     (`https://playos.dev/assets/og.png`), `twitter:card=summary_large_image`, `twitter:title`,
     `twitter:description`, `twitter:image`, `<meta name="color-scheme" content="dark">`, `lang="en"`.
     `404.html` and the auth shims stay `noindex` and are exempt (no canonical/OG/Twitter requirement).
   - `index.html` additionally carries JSON-LD `Organization` + `WebSite` (`application/ld+json`).
   - `tools/check_site.py` gains an `INDEXABLE_PAGES` check (canonical + OG + Twitter + color-scheme), the
     `application/ld+json` check on `index.html`, and `robots.txt`/`sitemap.xml` validation (files exist and
     every sitemap `<loc>` maps to an existing page). Update `deploy.yml`/docs only if the script interface
     changes; `check-site.sh` already calls it.
3. **Analytics stays privacy-first (GoatCounter only).** Load the existing GoatCounter script
   (`<script data-goatcounter="https://playos.goatcounter.com/count" async src="//gc.zgo.at/count.js"></script>`)
   on all full pages (currently `index` + `404` only). Add a delegated click handler in `site.js` for
   `[data-gc-event]` calling `trackEvent(name)` (no-op without `window.goatcounter`, try/catch). Event names:
   `get-playos` (nav/hero/footer install links), `install-download` (download table links rendered by
   `site.js`), `sdk-download` (developers SDK block + download links), `open-store` (Store links incl. the
   spotlight open button and spotlight cards), `become-publisher` (publisher CTAs), `docs-link` (Docs links).
   Add events to dynamic renderers in `site.js` (`data-gc-event` on generated anchors). Bump
   `site.js?v=2` in the 5 pages that load it. No new third-party scripts or trackers; document GoatCounter in
   `privacy.html`.
4. **Accessibility target is WCAG 2.2 AA** on the 8 foundation pages + 5 trust pages, the 3 portal pages, and
   the BFF `/activate` and `/publisher` pages: run axe via the committed Playwright suites (fail on
   serious/critical), fix findings (labels, roles, heading order, focus visibility/management, contrast,
   ARIA on dynamic states), keep `aria-live` limited to result counts/status messages, keep 44 px touch
   targets and reduced-motion support. Record a manual keyboard + reduced-motion + screen-reader spot check
   in the Result.
5. **CI tooling layout (dev-only, pinned, no runtime dependency):**
   - `playos-foundation/tools/web/`: `package.json` + `package-lock.json` (devDependencies
     `@playwright/test` pinned **1.66.1**, `@axe-core/playwright`, `@lhci/cli`), stdlib `serve.py` (static
     server for `site/` with MIME incl. `.woff2`), `playwright.config.js` (webServer `serve.py`),
     `tests/{smoke,a11y,visual}.spec.js`, `tests/bff.spec.js` (optional, only when `BFF_URL` is set),
     `lighthouserc.json`, `links.py` (external-link checker over the HTML; bounded timeouts, one retry,
     small allowlist for known bot-blocked hosts), and committed screenshot baselines.
   - `playos-marketplace/web-test/`: `package.json` + lock (`@playwright/test` 1.66.1,
     `@axe-core/playwright`), `playwright.config.js` (static `web/` server on 127.0.0.1:8142),
     `fixtures/catalog.json` (multi-version + malformed entries fixture), `tests/portal.spec.js` (committed
     version of the S142 22-check smoke), `tests/a11y.spec.js`, `tests/visual.spec.js` + baselines.
     Add `'web-test/**'` to both path filters in `marketplace-verify.yml` and a `portal browser tests` step
     (setup-node 22, `npm ci`, `npx playwright install --with-deps chromium`, `npx playwright test`).
   - `playos-cloud/tools/webtest/`: `package.json` + lock (`@playwright/test` 1.66.1, `@axe-core/playwright`),
     `tests/auth.spec.js` (axe + smoke on `/activate` and `/publisher` signed-out against `BFF_URL`).
     Add `tools/webtest/**` to `account.yml` filters and a new `web-pages` job: checkout `playos-cloud` +
     `PlayOS-Foundation/playos-foundation` (path `playos-foundation`), `go build -o /tmp/playos-web ./cmd/web`,
     start it with `PLAYOS_WEB_ISSUER=https://auth.example.test/realms/playos`,
     `PLAYOS_WEB_REDIRECT_URL=http://127.0.0.1:18080/auth/callback`,
     `PLAYOS_WEB_SITE_DIR=$GITHUB_WORKSPACE/playos-foundation/site`, `PLAYOS_WEB_ADDR=127.0.0.1:18080`,
     `PLAYOS_WEB_SESSION_KEY=webtest`, wait for `GET /activate` 200, then run Playwright with
     `BFF_URL=http://127.0.0.1:18080`. `identity.yml` stays live-stack contract tests only.
   - New `playos-foundation/.github/workflows/web-verify.yml` (push + pull_request, paths `site/**`,
     `tools/**`, `docs/**`, `.github/workflows/web-verify.yml`): setup-node 22 (npm cache on
     `tools/web/package-lock.json`), `bash tools/check-public-auth.sh`, `bash tools/check-web-tokens.sh`,
     `bash tools/check-site.sh`, `python3 tools/web/links.py`, `npm ci` in `tools/web`,
     `npx playwright install --with-deps chromium`, `npx playwright test`, then start
     `python3 tools/web/serve.py 8080` and run `npx lhci autorun`.
6. **Playwright smoke + visual baselines (deterministic):** foundation suite covers every page load, nav +
   mobile menu, boot terminal/replay, carousel controls, copy buttons, store spotlight (data JSON from the
   committed snapshot; stub `auth.playos.dev` session signed-out), reduced-motion reveal visibility, hosted/
   signin redirect shims; visual snapshots at 1280×900 and 390×844 in `reducedMotion: "reduce"` with the
   clock frozen. Portal suite reproduces the S142 behaviour (24/page + Load more, malformed notice, store
   identity, search/type/size URL writes with `catalog` preserved, reload + back/forward + scroll restore,
   handoff without a second catalog request, `If-None-Match`/304, offline cached banner, no-match clear,
   role-gated account menu + Escape, signed-out guest browse, deep link, `/app.html?id=` → `/app/<id>`
   redirect) with fixture catalog and routed `/api/v1/marketplace/store` + `/auth/session`, plus axe on
   catalog/detail/404 and visual snapshots. Cloud suite covers axe + smoke on `/activate` and `/publisher`
   (signed-out). Baselines are committed next to their specs and refreshed intentionally only with evidence
   recorded in the Result.
7. **Lighthouse CI budgets (foundation only):** `lighthouserc.json` runs against `http://127.0.0.1:8080/`
   (mobile preset) and `http://127.0.0.1:8080/install.html` (desktop preset), one run, with
   `settings.blockedUrlPatterns` for `*goatcounter*` and `https://store.playos.dev/*`. Assertions: performance
   ≥ 0.85, accessibility ≥ 0.95, best-practices ≥ 0.90, SEO ≥ 0.90; LCP ≤ 2.0 s (mobile landing), CLS ≤ 0.05,
   total blocking time ≤ 200 ms, `resource-summary:script:size` ≤ 80 KB gzip, `resource-summary:stylesheet:size`
   ≤ 50 KB gzip (current: ~38 KB raw CSS incl. tokens), `resource-summary:image:size` ≤ 800 KB for the initial
   landing viewport (screenshots are lazy/below the fold; measure and record the actual value). Store portal
   budgets are not added in this sprint (the marketplace suite is smoke/axe/visual only).
8. **External link checker:** `tools/web/links.py` collects external `https://` links from `site/*.html`,
   performs bounded `HEAD`/`GET` checks with one retry and a small allowlist for known bot-blocked hosts,
   and exits non-zero on broken links; it runs in `web-verify.yml`.
9. **Asset version bumps are part of the change set:** `site.js?v=1 → ?v=2` (5 pages) when analytics hooks
   change it; `style.css?v=4 → ?v=5` in **all 8 foundation pages + `activateTmpl`** and update
   `TestActivatePageLoadsTokensAndBumpedStyleAsset` when footer styles are added; `portal.css?v=5 → ?v=6` in
   the 3 portal pages + `portal_test.go` only if portal CSS is edited. `config.js?v=4` unchanged.
10. **No runtime dependencies, no third-party trackers, no cookie banner:** only the essential BFF session
    cookie exists (documented in `privacy.html`). The site stays dependency-free; Python/Node tooling is
    dev/CI-only. Store app-page crawlability/SSR meta stays S146.
11. **Existing behaviour preserved:** `check-public-auth.sh`, `check-web-tokens.sh`, `check-site.sh`,
    `gen-site-data.py --check`, `build-fonts.py --check`, `go test ./...` (marketplace), `go test
    ./internal/web/...` (cloud), `node --check`, `node web/tests/portal_logic_test.js`, S143
    reduced-motion/pointer-gating behaviour and the S142 portal fallbacks all stay green.

---

## Design

### Page classes (after S144)

| Class | Pages | Requirements |
|---|---|---|
| `FULL_PAGES` (append to existing 5) | + `privacy.html`, `terms.html`, `governance.html`, `brand.html`, `security.html` | skip link, `main#main`, one `h1`, viewport/description/theme-color, tokens + `style.css`, nav/footer legal |
| `INDEXABLE_PAGES` (`FULL_PAGES` minus `404.html`) | index, install, developers, publishers + 5 trust pages | + canonical, OG, Twitter card, `color-scheme`, sitemap entry |
| `AUTH_PAGES` | signin, signup, publish | `noindex`, minimal chrome, `auth.css` (trimmed footer must still pass `check-public-auth.sh`) |

### Footer legal row

```html
<div class="footer-legal">
  <a href="privacy.html">Privacy</a>
  <a href="terms.html">Terms</a>
  <a href="governance.html">Governance</a>
  <a href="brand.html">Brand</a>
  <a href="security.html">Security</a>
</div>
```

### Tooling tree (foundation)

```
playos-foundation/tools/web/
  package.json, package-lock.json
  serve.py
  playwright.config.js
  links.py
  lighthouserc.json
  tests/smoke.spec.js
  tests/a11y.spec.js
  tests/visual.spec.js
  tests/bff.spec.js
  tests/*.spec.js-snapshots/       # committed visual baselines
```

### Analytics hook (site.js)

```js
function trackEvent(name) {
  try {
    if (window.goatcounter && typeof window.goatcounter.count === "function") {
      window.goatcounter.count({ path: "/event/" + name, title: name });
    }
  } catch (err) { /* analytics must never break navigation */ }
}
document.addEventListener("click", function (ev) {
  var node = ev.target && ev.target.closest ? ev.target.closest("[data-gc-event]") : null;
  if (node) trackEvent(node.getAttribute("data-gc-event"));
});
```

### Workflow wiring summary

| Workflow | Adds |
|---|---|
| `playos-foundation/.github/workflows/web-verify.yml` (new) | check scripts (PR + main), `links.py`, Playwright smoke/a11y/visual, Lighthouse budgets |
| `playos-foundation/.github/workflows/deploy.yml` | unchanged (already runs the three checks + snapshots + deploy) |
| `playos-marketplace/.github/workflows/marketplace-verify.yml` | path filter `web-test/**`; new `portal browser tests` step (Playwright smoke/a11y/visual) |
| `playos-cloud/.github/workflows/account.yml` | path filter `tools/webtest/**`; new `web-pages` job (build+run `cmd/web` with foundation site checkout, Playwright axe/smoke on `/activate` + `/publisher`) |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | 5 trust pages + `robots.txt` + `sitemap.xml`; canonical/OG/Twitter/color-scheme/JSON-LD across the 8 pages; footer legal row in `style.css` (`.footer-legal`, bump `style.css?v=5` in 8 pages) + footer markup on all pages; GoatCounter script on all full pages; `site.js` event delegation + `data-gc-event` hooks (bump `site.js?v=2`); `check_site.py` (`FULL_PAGES`, `INDEXABLE_PAGES`, JSON-LD, robots/sitemap checks); new `tools/web/` package (Playwright + axe + LHCI + `links.py` + baselines); new `.github/workflows/web-verify.yml`; `.gitignore` for `tools/web/node_modules`; README (checks/tooling) |
| `playos-marketplace` | new `web-test/` package (fixture catalog, Playwright smoke/a11y/visual + baselines, `.gitignore`); `marketplace-verify.yml` path filter + `portal browser tests` step; minimal portal a11y fixes (and `portal.css?v=6` + `portal_test.go` only if CSS changes); `web/README.md` test notes |
| `playos-cloud` | new `tools/webtest/` package (Playwright axe/smoke for `/activate`, `/publisher`, baselines if used, `.gitignore`); `account.yml` `web-pages` job + path filter; `internal/web/server.go` `activateTmpl` `style.css?v=5` + update `TestActivatePageLoadsTokensAndBumpedStyleAsset` |
| `playos-spec` | `testing.md` note if the new browser gate is described; Sprint 144 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S144-T1 | Trust pages (privacy, terms, governance, brand, security) with full chrome + footer legal links on all 8 pages + `check_site.py` `FULL_PAGES` (A10, F3) | `playos-foundation` | done |
| S144-T2 | Discoverability: robots.txt, sitemap.xml, canonical/OG/Twitter/color-scheme on indexable pages, JSON-LD on index, `check_site.py` `INDEXABLE_PAGES`/JSON-LD/sitemap checks (F2) | `playos-foundation` | done |
| S144-T3 | GoatCounter on all full pages + `[data-gc-event]` delegation in `site.js` + event hooks + `site.js?v=2` (F4) | `playos-foundation` | done |
| S144-T4 | Accessibility baseline fixes across foundation, trust pages, store portal, `/activate`, `/publisher` (F1) | `playos-foundation`, `playos-marketplace` | done |
| S144-T5 | CI quality gates: `tools/web/` (Playwright config, `links.py`, lighthouserc) + `web-verify.yml`; marketplace workflow `web-test` step; cloud `account.yml` `web-pages` job + `tools/webtest/`; version bumps (`style.css?v=5` incl. `activateTmpl` + Go test; `portal.css?v=6` only if changed) (F5) | `playos-foundation`, `playos-marketplace`, `playos-cloud` | done |
| S144-T6 | Browser suites + visual baselines: foundation smoke/a11y/visual (all pages, reduced motion, frozen clock), portal smoke (S142 behaviour)/a11y/visual with fixture, BFF axe/smoke; run locally and commit baselines (F6) | `playos-foundation`, `playos-marketplace`, `playos-cloud` | done |
| S144-T7 | Close-out: Result write-up (incl. manual keyboard/reduced-motion/screen-reader pass and measured Lighthouse/axe values), roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `privacy.html`, `terms.html`, `governance.html`, `brand.html`, `security.html` exist, pass
   `check-site.sh` (classified `FULL_PAGES`, landmarks/skip link/`h1`), and are linked from the footer-legal
   row of all 8 existing pages + the new pages; their claims match the system (Keycloak accounts, device
   link, optional cloud services, publisher applications, GoatCounter cookieless analytics, essential
   session cookie).
2. `robots.txt` and `sitemap.xml` exist and validate (sitemap has the 9 public URLs, each mapping to an
   existing page); every indexable page carries canonical, `og:title/description/type/url/image`,
   `twitter:card=summary_large_image`, `twitter:title/description/image`, `color-scheme: dark`;
   `index.html` carries JSON-LD `Organization` + `WebSite`; `check_site.py` enforces these and passes.
3. GoatCounter is loaded on every full page; `[data-gc-event]` hooks exist on the Get PlayOS, download, SDK,
   Store, publisher-apply and Docs CTAs (including rendered rows/cards); `trackEvent` is a no-op without
   `window.goatcounter` (covered by a browser test); `site.js?v=2` is referenced on its 5 pages.
4. axe reports **0 serious/critical** violations on all foundation pages (8 + 5 trust), the portal
   catalog/detail/404, `/activate` and `/publisher`; manual keyboard-only, reduced-motion and screen-reader
   spot checks are recorded in the Result.
5. New `web-verify.yml` runs and passes: the three foundation check scripts, `python3 tools/web/links.py`,
   Playwright smoke/a11y/visual (baselines reproducible), and Lighthouse budgets from decision 7 (LCP ≤ 2.0 s
   mobile, CLS ≤ 0.05, TBT ≤ 200 ms, JS ≤ 80 KB, CSS ≤ 50 KB, image ≤ 800 KB initial viewport, category
   scores); measured values recorded in the Result.
6. `marketplace-verify.yml` runs the committed portal Playwright smoke (S142 behaviour, 100% of the checks
   from the ad-hoc script), axe and visual baselines green, with `web-test/**` in the path filters.
7. `account.yml` `web-pages` job builds/starts `cmd/web` with the foundation checkout and passes
   axe/smoke on `/activate` and `/publisher`; `identity.yml` unchanged and still passing.
8. Version bumps consistent: `style.css?v=5` on all 8 foundation pages + `activateTmpl` and the cloud Go test
   updated; `site.js?v=2` on 5 pages; `portal.css` unchanged at `?v=5` (or `?v=6` everywhere including
   `portal_test.go` if edited); `portal.js?v=4`; all existing checks stay green:
   `check-public-auth.sh`, `check-web-tokens.sh`, `check-site.sh`, `gen-site-data.py --check`,
   `build-fonts.py --check`, `go test ./...` (marketplace), `go test ./internal/web/...` (cloud),
   `go vet`, `node --check`, `node web/tests/portal_logic_test.js`.
9. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Host checks:** foundation `check-public-auth.sh` / `check-web-tokens.sh` / `check-site.sh` /
  `gen-site-data.py --check` / `build-fonts.py --check`; marketplace `go test ./...`, `go vet`,
  `node --check`, `node web/tests/portal_logic_test.js`, `web/tools/check-web-tokens.sh`; cloud
  `go test ./internal/web/...`, `go vet`; workflow YAML parse.
- **Browser (Playwright, committed):** foundation smoke/a11y/visual (`tools/web/`), portal
  smoke/a11y/visual (`web-test/` with fixture catalog + routed store/session), BFF axe/smoke
  (`tools/webtest/` against a locally started `cmd/web`); deterministic contexts (blocked external
  requests, reduced motion for reveals, frozen clock for screenshots).
- **Lighthouse CI:** foundation `index.html` (mobile) + `install.html` (desktop) against the local static
  server with external hosts blocked; budgets from decision 7.
- **Manual:** keyboard-only pass, reduced-motion pass, screen-reader spot check, link sample check —
  recorded in the Result.
- **On device (ROG Ally):** none — web surfaces only. No hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Lighthouse budgets flake on shared CI or external hosts | local static server + `blockedUrlPatterns`; 1 run; realistic thresholds from measured sizes; record run artifact/link |
| Playwright visual baselines noisy (clock, fonts, lazy icons) | frozen clock, reducedMotion, blocked external requests, stub routes/fixture catalog; small baseline set; pin Chromium + fonts |
| Cache-bust version drift breaks Go tests or BFF pages | bump `style.css`/`site.js`/`portal.css` in the same commit as edits, update `activateTmpl` + the exact-version Go tests; run all checks |
| New trust pages fail `check-site.sh` classification/meta | add to `FULL_PAGES`, copy meta/landmarks from an existing full page, run `check-site.sh` early |
| Cloud `web-pages` job is slow/flaky | start only `cmd/web` (no Keycloak/Postgres), dummy OIDC env, wait loop for `/activate`, small axe/smoke suite; keep in `account.yml` with a timeout |
| Playwright download/time in CI | cache `~/.cache/ms-playwright` keyed on lockfile; `--with-deps chromium` only; Node 22 |
| Internet checks (`links.py`, LHCI external) flake | bounded timeouts, retry, allowlist for known bot-blocked hosts, blocked external URLs for Lighthouse |
| Privacy/trust copy promises something untrue | derive each statement from `security-model.md`/cloud docs; review list in Result |
| Tooling leaks into shipped assets | `check-site.sh` no-build-tooling guard; `tools/web`, `web-test`, `tools/webtest` are outside `site/` and `web/` embedded tree |

---

## Result (2027-01-01)

All seven tasks are implemented; host checks, Go/Node suites, browser suites, axe, external links
and Lighthouse budgets pass locally. Nothing in this sprint changes the OS image, kernel, ABI or
the signed `catalog-v1`.

### Delivered

- **Trust pages (T1):** `playos-foundation/site/privacy.html`, `terms.html`, `governance.html`,
  `brand.html`, `security.html` — full chrome (`tokens.css?v=1`, `style.css?v=5`, skip link,
  `<main id="main" tabindex="-1">`, one `h1`, GoatCounter, `site.js?v=2`), factual copy (Keycloak
  email/password accounts, social IdPs not offered, sealed device-link tokens, optional cloud
  saves/leaderboards/achievements, publisher applications, cookieless GoatCounter, essential
  `playos_session` cookie, GitHub security advisories as the only reporting channel). A
  `.footer-legal` row (Privacy · Terms · Governance · Brand · Security) is on all 13 pages; styled
  in `style.css` (bumped `style.css?v=4 → ?v=5` in the 8 existing pages, the 5 trust pages, cloud
  `activateTmpl` and `TestActivatePageLoadsTokensAndBumpedStyleAsset`).
- **Discoverability (T2):** `site/robots.txt` (disallows `/signin.html`, `/signup.html`,
  `/publish.html`; links the sitemap) and `site/sitemap.xml` (9 public URLs). Every indexable page
  (index, install, developers, publishers + 5 trust pages) carries canonical,
  `og:title/description/type/url/image`, `twitter:card=summary_large_image`,
  `twitter:title/description/image` and `<meta name="color-scheme" content="dark">`;
  `index.html` adds JSON-LD `Organization` + `WebSite`. `tools/check_site.py` now enforces
  `FULL_PAGES` (10), `INDEXABLE_PAGES` (9), the metadata set, JSON-LD parsing + types, the
  footer-legal row on every page, `tokens.css?v=1` / `style.css?v=5` / `site.js?v=2`, GoatCounter
  on full pages, and robots/sitemap validity.
- **Analytics (T3):** GoatCounter (`playos.goatcounter.com`, cookieless) on all full pages;
  `site.js` gains `trackEvent(name)` (a no-op without `window.goatcounter`, try/catch) and one
  delegated click listener for `[data-gc-event]`. Static hooks (`get-playos`, `open-store`,
  `become-publisher`, `docs-link`, `install-download`) plus generated hooks in the `site.js`
  renderers (download rows `install-download`, SDK bundle + checksum sidecar `sdk-download`,
  spotlight cards `open-store`, shipped links `docs-link`/`become-publisher`, production release
  `install-download`). `site.js?v=1 → ?v=2` on the 5 pages (+ the trust pages).
- **Accessibility (T4):** axe (WCAG 2 A/AA, 2.1 A/AA, 2.2 AA) reports **0 violations at any impact
  level** on 11 foundation page states (10 content pages + `/publisher` signed out), 4 portal states
  (catalog, signed-out front, detail, 404) and 2 BFF pages (`/activate`, `/publisher`). Fixes made:
  removed the mismatched `aria-label="PlayOS home"` from the `.brand` home link on 11 foundation
  pages (visible text is now the accessible name); converted the screenshot carousel `<ul>/<li>` to
  `<div>`s so the `role="group"` slides no longer break the list rule; added `tabindex="-1"` to
  `<main id="main">` on all 10 full pages (the skip link now moves focus to main); and in the portal
  replaced the visible avatar initial and caret glyph in the account button with CSS
  (`data-initial` + `::before`, CSS-triangle caret) so the visible text matches the accessible name
  (`portal.css?v=5 → ?v=6`, `portal.js?v=4 → ?v=5`, all three portal pages + `portal_test.go`).
- **CI quality gates (T5):** new `playos-foundation/tools/web/` (`package.json` +
  `package-lock.json`: `@playwright/test 1.66.1`, `@axe-core/playwright 4.14.1`, `@lhci/cli 0.18.0`;
  `serve.py`, `playwright.config.js`, `links.py`, `lighthouserc.json`, `lighthouserc.desktop.json`,
  committed baselines) and `.github/workflows/web-verify.yml` (push + PR on `site/**`, `tools/**`,
  `docs/**`: the three check scripts + `build-fonts.py --check` + `links.py` + Playwright
  smoke/axe/visual + both Lighthouse runs). Marketplace: `web-test/` (fixture catalog with 30 apps,
  a duplicate higher version and 2 malformed entries; Playwright config serving `web/` on
  127.0.0.1:8142), `'web-test/**'` in both path filters and a `portal browser tests` step. Cloud:
  `tools/webtest/`, `'tools/webtest/**'` in both path filters and a `web-pages` job that
  builds/starts `cmd/web` with the `playos-foundation` checkout. `.gitignore` adds `test-results/`,
  `playwright-report/` and `.lighthouseci/` in all three repos. README notes updated (foundation
  README, `playos-marketplace/web/README.md`, cloud README).
- **Browser suites + baselines (T6):** foundation 22 smoke + 11 axe + 20 visual baselines
  (10 pages × 1280×900 / 390×844) + 2 optional BFF specs; portal 13 smoke (all S142 behaviour) +
  4 axe + 8 visual baselines; cloud 2 BFF tests.
- **Close-out (T7):** this Result, `roadmap.md`, `playos-memorymap/STATUS.md`,
  `playos-spec/src/testing.md` browser-gate note.

### Verification evidence (run 2027-01-01 on the workspace host)

| Check | Result |
|---|---|
| Foundation `tools/check-public-auth.sh`, `check-web-tokens.sh`, `check-site.sh`, `gen-site-data.py --check`, `build-fonts.py --check` | all OK — `site checks OK (13 pages)`, `ok robots.txt and sitemap.xml` |
| `python3 tools/web/links.py` | 27 external links checked, all OK (no allowlist entries needed) |
| Foundation Playwright (`tools/web`, `PORT=8090`; default 8080 busy on the host) | 53 passed, 2 skipped (BFF specs skip without `BFF_URL`; with `BFF_URL` 2 passed); visual baselines reproduced on a second run |
| Marketplace `web-test` | 25 passed (13 smoke + 4 axe + 8 visual); baselines reproduced |
| Cloud `tools/webtest` against local `cmd/web` (127.0.0.1:18080, dummy issuer) | 2 passed (`/activate`, `/publisher`) |
| Marketplace Go/Node (`gofmt -l`, `go vet ./...`, `go test ./...`, `node --check`, `node web/tests/portal_logic_test.js`, `web/tools/check-web-tokens.sh`) | all green (portal logic 10 groups) |
| Cloud Go (`go vet ./...`, `go test ./internal/web/...`) | green |
| Workflow YAML parse (`web-verify.yml`, `deploy.yml`, `marketplace-verify.yml`, `account.yml`) | valid |

**axe:** 0 serious/critical and 0 total violations on all 17 audited page states; `aria-live` stays
limited to the portal result count.

**Lighthouse CI** (local static server, external hosts blocked, `is-on-https` skipped because the
suite runs over local HTTP, `chromeFlags: ["--no-sandbox"]` for container/CI runners; the
`resource-summary:*:size` assertions were confirmed enforced with a negative test — a
`maxNumericValue: 1` run failed with `found: 19224`):

| Run | Perf | A11y | Best-pract. | SEO | LCP | CLS | TBT | script | stylesheet | image |
|---|---|---|---|---|---|---|---|---|---|---|
| mobile `index.html` | 0.99 | 1.00 | 1.00 | 1.00 | 1551 ms | 0.001 | 0 ms | 19,224 B | 38,914 B | 0 B |
| desktop `install.html` | 1.00 | 0.98 | 1.00 | 1.00 | 365 ms | 0.003 | 0 ms | 19,224 B | 38,914 B | 0 B |

(Transfer sizes are uncompressed — `serve.py` sends no gzip; totals were 194,479 B and 188,743 B.
Budgets: perf ≥ 0.85, a11y ≥ 0.95, best-practices ≥ 0.90, SEO ≥ 0.90, LCP ≤ 2000 ms, CLS ≤ 0.05,
TBT ≤ 200 ms, script ≤ 81,920 B, stylesheet ≤ 51,200 B, image ≤ 819,200 B.)

### Manual keyboard / reduced-motion / accessibility-tree spot check

- **Keyboard-only (Chromium):** first Tab on `privacy.html`/`index.html` focuses the skip link with
  a visible focus ring (`box-shadow 0 0 0 2px bg, 0 0 0 4px accent-strong`); Enter moves focus to
  `<main id="main">`. Portal catalog: Tab from search walks `search-input → type-filter →
  sort-select → app cards`; the account button opens its menu with Enter (focus on "Publisher
  console", `aria-expanded=true`), Escape closes it (`aria-expanded=false`) and returns focus to the
  button. The committed smoke suite covers the carousel arrow keys and the BFF signed-out cards.
- **Reduced motion:** with `prefers-reduced-motion: reduce` the landing `#coming.reveal` computes
  `opacity: 1; transform: none`, the boot terminal shows all 7 lines immediately and the carousel
  does not autoplay; visual baselines run in this mode.
- **Accessibility tree spot check (Chromium aria snapshot, not a live screen reader):** the `nav`
  landmark exposes "PlayOS Foundation" as the home link and named links ("For players",
  "Get PlayOS", "Store", "Docs", ...); the footer-legal row exposes five named links. A live
  screen-reader pass (NVDA/Orca) was not available in this environment and remains pending.

### Decisions taken during implementation (deltas from the locked decisions)

- `portal.css?v=6` and `portal.js?v=5` (not `portal.css?v=5` / `portal.js?v=4`): the axe fix for the
  account button touched both files; versions bumped in `index.html`, `app.html`, `notfound.html`
  and `portal_test.go`.
- Lighthouse configs add `"skipAudits": ["is-on-https"]` (local HTTP server) and
  `"chromeFlags": ["--no-sandbox"]` (containerised runners) alongside `blockedUrlPatterns`
  (`*goatcounter*`, `*gc.zgo.at*`, `https://store.playos.dev/*`).
- Local ports: the suites default to 8080 (foundation) and 8142 (portal) with a `PORT=` override
  for hosts where those ports are busy; the Lighthouse configs pin 8080 (copy to a temp file for a
  custom port).
- The BFF page suites (cloud `tools/webtest` and foundation `tests/bff.spec.js`) stub
  `/assets/config.js` to the local BFF origin so `publish.html`'s cross-host forward guard does not
  redirect the locally served `/publisher` page to `auth.playos.dev`.
- `playos-foundation/.github/workflows/web-verify.yml` also runs `python3 tools/build-fonts.py
  --check`.

