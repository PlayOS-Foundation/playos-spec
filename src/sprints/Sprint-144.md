# Sprint 144 — Web Trust, Accessibility, Discoverability and CI Quality Gates

**Goal:** Give the public web surfaces the legal/trust pages a real product needs, a WCAG 2.2 AA accessibility
baseline, proper discoverability metadata (robots, sitemap, structured data, social cards), privacy-friendly
funnel analytics, and automated browser-level quality gates (links, HTML, axe, Lighthouse budgets, Playwright
smoke) in CI.

**Primary outcome:** `playos.dev` publishes privacy, terms, governance, brand and security-disclosure pages;
foundation and store pages pass automated link/HTML/accessibility/link-check gates with Lighthouse budgets in
CI; the storefront and landing pages have a Playwright smoke suite with visual baselines; and `robots.txt`,
`sitemap.xml`, JSON-LD and Twitter/social metadata are live on the Foundation site (with store app-page
crawlability decided in [Sprint 146](Sprint-146.md)).

**Status:** 🟡 Specified (2027-01-01) — implementation not started.

**Sequencing:** Phase 1 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
items A10, F1–F6). Depends on S141 (new pages to check) and S143 (tokens/motion/fonts affect budgets); parallel-safe
with S142 in content but shares `playos-marketplace/web` and `playos-cloud` workflows — coordinate or run after
S142. Touches `playos-foundation` (primary), `playos-marketplace` (workflow + web checks), `playos-cloud`
(workflow + BFF page accessibility), `playos-spec` (testing docs if needed, Result), `playos-memorymap`.
No OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-marketplace playos-cloud playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§4.1 A10, §4.6 F1–F6), `playos-foundation/.github/workflows/deploy.yml`,
`playos-foundation/site/*`, `playos-foundation/tools/check-public-auth.sh`,
`playos-marketplace/.github/workflows/marketplace-verify.yml`,
`playos-marketplace/internal/httpapi/portal_test.go`, `playos-cloud/.github/workflows/identity.yml`,
`playos-cloud/internal/web/{server.go,publisher.go}` (inline templates and `/publisher` page),
`playos-foundation/README.md`, and [Sprint 133](Sprint-133.md), [Sprint 126](Sprint-126.md),
[Sprint 143](Sprint-143.md), [Sprint 141](Sprint-141.md).

### State of the world (condensed — still authoritative)

- **Foundation site** (`playos-foundation/site/`): static, dependency-free pages; no `robots.txt`, no
  `sitemap.xml`, no JSON-LD, no Twitter card (OG tags exist on `index.html`: title/description/type/url/image);
  `index.html` and `404.html` load GoatCounter (`https://playos.goatcounter.com/count`) — no analytics events
  are sent today; no skip link in `index.html` (grep confirms `<main>` at line 109 without an id/skip link);
  `404.html` is a minimal page.
- **Checks today:** `playos-foundation/tools/check-public-auth.sh` only; deploy workflow runs it then uploads
  `site/`; `marketplace-verify.yml` runs Go tests/vet/build (portal tests: 3 in `internal/httpapi/portal_test.go`);
  `identity.yml` runs the identity scripts/tests. No link checker, HTML validator, axe, Lighthouse or Playwright
  anywhere.
- **Store portal** (`playos-marketplace/web`): accessibility patterns partially present (sr-only labels, aria-live
  on `#catalog-list`, focus-visible rings, `prefers-reduced-motion` collapse); no skip link; no automated a11y
  check; CSP as a `<meta>` tag; `node --check web/assets/portal.js` is the only JS check.
- **BFF pages** (`playos-cloud`): `/activate` is an inline Go template with its own markup;
  `/publisher` serves `playos-foundation/site/publish.html` + `publisher.js`; no page-level a11y checks.
- **Content/legal pages** do not exist: privacy, terms, governance, brand, security disclosure. The footer
  links only to site sections, Store, PlayOSUniverse sign in/up, docs, build guide and GitHub. PlayOSUniverse
  accounts exist since S25/S27/S103 (device link, email/password via Keycloak, publisher applications since
  S126) and `savesd`/leaderboards/achievements exist (S127/S134), so a privacy statement is now substantive.
- **Docs links** used by the site: `https://playos-foundation.github.io/playos-spec/` (mdBook), GitHub org
  `https://github.com/PlayOS-Foundation`, releases at `https://github.com/PlayOS-Foundation/playos-refdistro/releases`.
- CI hardware: GitHub-hosted Ubuntu runners; Playwright + Chromium via `npx playwright install --with-deps`
  (Node is available in Actions); Lighthouse CI (`@lhci/cli`) and axe (`axe-core`/`@axe-core/playwright`) are
  the intended tools (dev-only, not shipped to the browser).

### Gotchas that will cost hours

- **No build step in the shipped site.** Tooling (Playwright, axe, Lighthouse, HTML validators) belongs in
  workflow/dev tooling (e.g., `tools/web/` with a `package.json` used only in CI) and must never become a
  runtime dependency of `site/`.
- **Production vs local:** Lighthouse/axe should test the built static pages over a local HTTP server (not
  `file://`); the store portal needs a fixture catalog (`?catalog=`) or a local `marketplaced` instance.
- **Cross-origin auth fetches fail in CI**: the foundation pages and portal call `auth.playos.dev/auth/session`;
  tests must not require that origin (the code already falls back to signed-out on failure — assert that).
- **`noindex` on `app.html`:** crawlers and link/lighthouse tooling must respect the decision from S146; do not
  silently remove `noindex` here.
- **CSP:** tooling scripts run against the page, not injected into it; Lighthouse needs the page's CSP to be
  valid (no violations from new inline scripts). Any new page script must be an external `assets/*.js` file or
  covered by CSP (the portal uses `script-src 'self'`).
- **GoatCounter events** use `window.goatcounter.count({path, title})`; it must be a no-op when the script is
  blocked/absent (offline/local) and must not throw.
- **Privacy copy must be accurate:** accounts: email + password held by Keycloak (self-hosted reference);
  linked-device tokens sealed on device; optional cloud saves/leaderboards/achievements; publisher
  applications in accountd/marketplace; GoatCounter is cookieless page-view analytics (no personal data);
  the BFF session cookie is essential (no advertising cookies). Do not invent legal jurisdiction claims.
- **Accessibility automation is a floor, not proof:** axe catches ~40% of issues; record a manual keyboard pass
  and reduced-motion pass in the Result.
- **Playwright/Lighthouse timing is noisy in CI:** keep budgets realistic (see decisions), run against
  locally served static files, and pin tool versions in the workflow/tooling `package.json`.
- **`check-public-auth.sh` is a hard gate in deploy**: keep it passing after any auth-page cleanup.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 144 — Web Trust, Accessibility, Discoverability and CI Quality Gates.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-144.md — the complete, agent-ready
spec. Also read playos-foundation/docs/web-experience-propositions.md (§4.1 A10, §4.6 F1–F6),
playos-foundation/.github/workflows/deploy.yml, playos-marketplace/.github/workflows/marketplace-verify.yml,
and the portal/foundation pages.

WORK ISOLATED: implement in playos-foundation (pages, robots/sitemap/JSON-LD, trust pages, tooling + workflow),
playos-marketplace (web checks + workflow), playos-cloud (BFF page a11y + workflow). Task S144-T7
(close-out) is coordinator-owned.

DELIVERABLE: privacy/terms/governance/brand/security pages with footer links; robots.txt + sitemap.xml +
JSON-LD + social cards on playos.dev; funnel events through GoatCounter; WCAG 2.2 AA baseline fixes on
foundation, store and publisher/activate pages; a web-verify CI workflow in foundation (link checker, HTML
validation, axe, Lighthouse budgets, token/data checks, node --check) and extended marketplace/cloud
workflows; Playwright smoke tests with visual baselines for the landing page and store portal, and screen
asset checks. No build step introduced into the shipped site.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C playos-marketplace
status -sb && git -C playos-cloud status -sb, then read the existing workflows and checks. Commit per task.
Run check-public-auth.sh, the new web tooling locally, node --check, and the Go tests before finishing.
```

---

## Decisions locked

1. **Trust pages are static HTML on playos.dev** under `site/`: `privacy.html`, `terms.html`,
   `governance.html`, `brand.html`, `security.html`; linked from the footer of every foundation page (and the
   404). Content is factual, short, and kept honest with what the system stores; no legal-template bloat.
2. **Discoverability metadata on playos.dev:** `robots.txt` allows all and points to `sitemap.xml`; a hand-
   maintained or script-generated `sitemap.xml` lists the public pages; `index.html`, `install.html`,
   `developers.html`, `publishers.html` (and the others as appropriate) carry canonical URLs, `og:*` and
   `twitter:card=summary_large_image` plus `twitter:title/description/image`; JSON-LD `Organization` + `WebSite`
   on the landing page and `SoftwareApplication`/`HowTo` where relevant (install/developer pages); `<meta
   name="color-scheme" content="dark">` and `<html lang="en">` on every page.
3. **Analytics stays privacy-first.** GoatCounter only; add explicit events for: Get PlayOS / install guide
   link, SDK download link, Open Store, Become a publisher, docs links — implemented as a tiny
   `trackEvent(label)` wrapper that calls `window.goatcounter && window.goatcounter.count({path: ...})`, no-op
   when unavailable. No new third-party scripts.
4. **Accessibility target is WCAG 2.2 AA** on foundation pages, the store portal, `/activate` and `/publisher`:
   skip link + `<main id>` landmark, heading order, visible focus, focus management on route/dialog changes,
   contrast fixes for small muted text, `prefers-contrast`/`forced-colors` sanity, form labels/errors programmatic
   (`aria-invalid`, `aria-describedby`), live regions limited to result counts/status messages. Manual keyboard
   and reduced-motion passes are recorded.
5. **CI tooling lives outside `site/`** in a dev-only `playos-foundation/tools/web/` package (and
   `playos-marketplace/web-test/` / `playos-cloud` equivalents) plus workflow YAML: committed
   `package-lock.json` for `npm ci`, Node 20 pinned via `actions/setup-node`, tool versions locked in the
   lockfile. The deploy workflow runs `check-public-auth.sh`, `check-site.sh` (S141), token drift (S143),
   `node --check` and the new web gates. Lighthouse CI budgets (mobile preset on the landing page,
   desktop on the store portal): performance ≥ 0.85, accessibility ≥ 0.95, best-practices ≥ 0.90, SEO ≥ 0.90;
   hard thresholds: LCP ≤ 2.0 s (mobile landing), CLS ≤ 0.05, total blocking time ≤ 200 ms, JS ≤ 80 KB gzip,
   CSS ≤ 50 KB gzip, total image transfer ≤ 800 KB for the initial landing viewport. Budgets are checked on the
   locally served static files with a stable Chromium.
6. **Playwright smoke + visual baselines** start here for: foundation landing (nav, carousel controls, store
   spotlight, install/developer/publisher/trust page loads, 404), store portal (signed-out front, guest browse,
   filter/sort/back-button, detail, 404, offline banner using a local fixture catalog + blocked fetch). Visual
   baselines are a small deterministic set (landing desktop+mobile, store catalog+detail desktop+mobile,
   publisher page desktop) stored under `playos-foundation/tools/web/baselines/` and in
   `playos-marketplace/web-test/baselines/` respectively (or a shared tooling dir per repo).
7. **Marketplace and cloud workflows are extended with the same class of gates:** `node --check` on all web JS,
   a stdlib link/asset checker, HTML well-formedness for served templates, and Go tests that assert CSP/HTML
   markers (portal tests). The cloud workflow gains an axe/Playwright pass for `/activate` and `/publisher`
   against the local BFF test server (or a dedicated Go-served fixture) with a dedicated smoke test.
8. **No new runtime dependencies, no third-party trackers, no cookie banner** (only the essential BFF session
   cookie exists; document it in `privacy.html`).
9. **The publisher-end-to-end flow remains Go-tested**; full browser console flows come with S147.

---

## Design

### `tools/web/` (foundation) and `web-test/` (marketplace)

```
tools/web/
  package.json            # dev-only: playwright, @axe-core/playwright, @lhci/cli, html-validate
  serve.py                # stdlib static server with correct mime + optional fixture routes
  smoke.spec.js           # landing/install/developers/publishers/trust/404 smoke + visual snapshots
  a11y.spec.js            # axe checks per page (serious/critical fail)
  lighthouserc.json       # budgets above
  links.py                # stdlib link checker (internal files + known external allowlist w/ HEAD)
  html_check.py           # stdlib HTML well-formedness + required meta/landmark assertions
```

`web-verify.yml` (foundation): checkout → `check-public-auth.sh` → `check-site.sh` → `check-web-tokens.sh` →
`node --check` on every JS → `python3 tools/web/links.py` → `python3 tools/web/html_check.py` →
`npm ci && npx playwright test` → `npx lhci autorun`.

`marketplace-verify.yml` additions: `node --check web/assets/*.js`, `python3` link/asset checker for `web/`,
existing `go test ./...`/`vet`/`build`.

`identity.yml` additions: publisher/activate a11y + smoke against the Go test server (or Playwright start via
a small Go binary/test harness) and the theme token check from S143.

### robots / sitemap (illustrative)

```text
User-agent: *
Allow: /
Sitemap: https://playos.dev/sitemap.xml
```

`sitemap.xml` lists `https://playos.dev/`, `install.html`, `developers.html`, `publishers.html`,
`privacy.html`, `terms.html`, `governance.html`, `brand.html`, `security.html` (excluded: auth shims, 404,
`publish.html`).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | trust/legal pages + footer links; `robots.txt`, `sitemap.xml`, JSON-LD/social/canonical/color-scheme; GoatCounter event helper + hooks; a11y fixes on all pages; `tools/web/` (Playwright/axe/Lighthouse/link/HTML) + `web-verify.yml` step; `check-public-auth.sh` untouched/updated if pages move |
| `playos-marketplace` | web static checks + workflow additions; link/asset check; portal a11y marker tests; Playwright smoke + baselines under `web-test/`; `web/README.md` |
| `playos-cloud` | `/activate`/`/publisher` a11y fixes; workflow additions (axe/Playwright smoke for BFF pages, theme token check hook) |
| `playos-spec` | `testing.md` note if a new test layer is described; Sprint 144 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S144-T1 | Trust/legal pages (privacy, terms, governance, brand, security) + footer links (A10, F3) | `playos-foundation` | not started |
| S144-T2 | Foundation SEO/social: robots, sitemap, JSON-LD, Twitter card, canonical, color-scheme/lang (F2) | `playos-foundation` | not started |
| S144-T3 | GoatCounter funnel events helper + CTA hooks + privacy copy check (F4) | `playos-foundation` | not started |
| S144-T4 | Accessibility baseline fixes across foundation, store portal, `/activate`, `/publisher` (F1) | `playos-foundation`, `playos-marketplace`, `playos-cloud` | not started |
| S144-T5 | Web quality CI: link/HTML/axe/Lighthouse/token checks + workflows (foundation, marketplace, cloud) (F5) | `playos-foundation`, `playos-marketplace`, `playos-cloud` | not started |
| S144-T6 | Playwright smoke + visual baselines for landing and store portal; BFF page smoke (F6) | `playos-foundation`, `playos-marketplace`, `playos-cloud` | not started |
| S144-T7 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `privacy.html`, `terms.html`, `governance.html`, `brand.html`, `security.html` exist, are linked from every
   foundation footer, and their claims match the system (Keycloak accounts, device link, optional cloud
   services, publisher applications, GoatCounter cookieless analytics, essential session cookie).
2. `robots.txt` and `sitemap.xml` are present and valid; landing and new pages carry canonical,
   `og:title/description/image/url`, `twitter:card=summary_large_image` and JSON-LD; every page sets
   `lang="en"` and `color-scheme: dark`.
3. GoatCounter events are wired for Get PlayOS, SDK download, Open Store, publisher apply and docs links and are
   no-ops when the script is absent (verified in a Playwright test).
4. axe (serious/critical = 0) passes on all foundation pages, the store portal (catalog + detail + 404),
   `/activate` and `/publisher`; manual keyboard + reduced-motion passes recorded; contrast fixes verified.
5. `web-verify.yml` runs `check-public-auth.sh`, `check-site.sh`, `check-web-tokens.sh`, `links.py`,
   `html_check.py`, `node --check`, Playwright smoke/visual and Lighthouse budgets green on the served static
   site; marketplace and cloud workflows run their added checks green.
6. Playwright smoke covers: landing sections/nav, store spotlight, install/developers/publishers loads, 404;
   store signed-out front → guest browse → filter/sort/back → detail → 404 → offline banner; visual baselines
   committed and reproducible.
7. Lighthouse thresholds in Decisions §5 met on the CI run; the report artifact link/run id is recorded in the
   Result.
8. Existing checks (`check-public-auth.sh`, `go test ./...`, `node --check`, identity tests) still pass.
9. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Static/web checks:** link checker, HTML well-formedness, `node --check`, token/data checks — all in CI and
  runnable locally.
- **Browser (Playwright + axe + Lighthouse):** served static site; fixture catalog for the store; BFF test
  server paths for `/activate` and `/publisher`.
- **Go tests:** portal marker assertions (CSP, skip link, meta tags), BFF session/publisher tests unchanged.
- **Manual:** keyboard-only walkthrough, screen-reader spot check (VoiceOver/Orca), reduced-motion emulation.
- **On device (ROG Ally):** none. No hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Lighthouse budgets flake on shared CI | use mobile/desktop presets with realistic thresholds; run on local server; record run artifacts; adjust only with evidence |
| Playwright visual baselines become noisy (fonts/anti-aliasing) | pin Chromium + font rendering; mask dynamic regions (clock); use a small baseline set |
| Trust/legal copy promises something untrue | derive each statement from the architecture/security docs; review list in the sprint Result |
| a11y fixes regress layout | screenshot matrix from S143 + axe in CI |
| Tooling grows into the shipped assets | dev-only `tools/web/`/`web-test/`, separate from `site/` and `web/`; assert `site/` contains no `node_modules`/`package.json` |

---

## Result

Not yet — filled at close-out.
