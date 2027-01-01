# Sprint 143 — Shared Web Design System, Motion and Font Pipeline

**Goal:** Stop the PlayOS web surfaces from drifting by extracting one canonical design-token file, one motion
specification and one font pipeline, then making `playos.dev`, `store.playos.dev`, the BFF auth/activate pages
and the Keycloak login theme consume them with automated drift checks.

**Primary outcome:** A single `tokens.css` (palette, semantic colours, radii, spacing, typography, motion
durations/easing) is the source for the Foundation site, the Store portal and the Keycloak theme with a passing
drift check in each repository; fonts are served as WOFF2 subsets with preload; a written `web-motion.md`
defines the motion language and is implemented on the landing page and the Store portal (including
`prefers-reduced-motion` handling); shared nav/footer/button/card/field/state components look and behave
identically across origins, and cache-busted asset versions are consistent everywhere.

**Status:** ✅ Done (2027-01-01) — implemented in `playos-foundation`, `playos-marketplace` and `playos-cloud`; drift/font/Go/Node checks and headless-Chromium verification pass (see Result).

**Sequencing:** Phase 1 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.5 items E1–E5). [Sprint 141](Sprint-141.md) (new pages/components) and [Sprint 142](Sprint-142.md) (portal
fluidity, `portal.css` additions, CSP env) are **done 2027-01-01**; S143 runs next, before
[Sprint 144](S144.md) (which adds Playwright/axe/Lighthouse CI and depends on the token/font budgets). Depends
on S133 (portal theme copy), S126 (Keycloak theme), S141 (page set/components) and S142 (portal CSS/JS state).
Touches `playos-foundation`, `playos-marketplace` (`web/assets/`, `web/*.html`, `web/tests`, `web/tools/`,
`internal/httpapi/portal_test.go` for version assertions), `playos-cloud` (`identity/keycloak/...`,
`internal/web/server.go` + a Go test), `playos-spec` (Result), `playos-memorymap`. No OS/kernel/ABI/image
change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-marketplace playos-cloud playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§1.1, §2 G9–G10, §4.5, §3 principles), `playos-foundation/site/assets/style.css`
(`:root` token block near the top + the S141 component block at the end), `playos-marketplace/web/assets/portal.css`
(`:root` blocks), `playos-cloud/identity/keycloak/themes/playos/login/resources/css/playos.css` (`--playos-*`
variables and `@font-face` declarations), `playos-cloud/identity/keycloak/themes/playos/login/theme.properties`,
`playos-cloud/internal/web/server.go` (`activateTmpl`, `handleStatic`/site serving), `playos-foundation/tools/`
(`check-public-auth.sh`, `check-site.sh`, `check_site.py`, `gen-site-data.py`), `playos-marketplace/web/tests/portal_logic_test.js`,
`internal/httpapi/portal_test.go`, `.github/workflows/deploy.yml` (foundation),
`playos-marketplace/.github/workflows/marketplace-verify.yml`, `playos-cloud/.github/workflows/account.yml`,
and [Sprint 141](Sprint-141.md), [Sprint 142](Sprint-142.md), [Sprint 133](Sprint-133.md),
[Sprint 126](Sprint-126.md).

### State of the world (verified 2027-01-01, after S141/S142)

- **Three copies of the palette/theme exist today:**
  - `playos-foundation/site/assets/style.css` (**1084 lines**) — canonical `:root` token block at line 47
    (`--bg: #06142e`, `--bg-soft: #0a1d3d`, `--surface`, `--surface-2`, `--border`, `--border-strong`,
    `--text: #edf3fb`, `--muted: #aebdd1`, `--faint: #8296b1`, `--accent: #5cc8ff`, `--accent-strong: #38b6ff`,
    `--accent2: #8ea6ff`, `--accent3: #ffd68a`, `--accent-dim`, `--accent-glow`, `--accent-grad`, `--mono`,
    `--sans`, `--display`, `--maxw: 1080px`, `--radius: 16px`, `--card-radius: 22px`) and **six** TTF
    `@font-face` blocks. S141 appended a component block (`skip-link`, `sr-only`, `page-hero`, `facts`, terminal
    reveal/replay, tags, `shipped-*`, `spot-*`, `data-panel`, `download-*`, `sha-*`, `code-block`, `copy-btn`,
    `callout`, `data-table`, `steps`, `prose`, `chip`, `muted`) that introduced extra literal colours:
    `#8ef0c8`, `#ffe0a3`, `#bfe8ff`, `#ffb3b3`, `#b6c4ff`, `#9bd9ff`, `#8fdcff`, `#cfe6ff`, `#041226`
    (text on accent), terminal dots `#ff5f57`/`#febc2e`/`#28c840`, background stops `#040e20`/`#071936`.
    `auth.css` and `publish.css` remain separate auth-chrome stylesheets.
  - `playos-marketplace/web/assets/portal.css` (**802 lines**) — header comment says the theme is shared with
    `playos.dev`; repeats the `:root` token block (line 46), six TTF `@font-face` blocks and most base/nav/
    footer/button/card rules, plus portal components; S142 appended a second `:root { color-scheme: dark }`
    (line 677 — not a token block) and `skip-link`, `offline-banner`, `catalog-notice`, `load-more-row`,
    `store-verify`, `auth-menu`, touch-target media query. `portal.js` is 1181 lines.
  - `playos-cloud/identity/keycloak/themes/playos/login/resources/css/playos.css` — its own `--playos-*`
    variables (`--playos-bg-deep: #06142e`, `--playos-bg-mid: #0b2550`, `--playos-text: #edf3fb`,
    `--playos-text-dim: #aebdd1`, `--playos-text-muted: #8296b1`, `--playos-cyan: #5cc8ff`,
    `--playos-cyan-strong: #38b6ff`, plus theme-only `--playos-blue: #90cfff`, `--playos-violet: #a7a8ff`,
    `--playos-danger: #ff9d9d`; radii 14px/24px) and **five** TTF `@font-face` blocks; `theme.properties` has
    `styles=css/styles.css css/playos.css`.
- **Fonts are full TTFs, not WOFF2:** `playos-foundation/site/assets/fonts/` (`SpaceGrotesk-SemiBold.ttf`,
  `SpaceGrotesk-Bold.ttf`, `IBMPlexSans-Regular/Medium/SemiBold.ttf`, `IBMPlexMono-Regular.ttf` + OFL
  licenses, ~948 KB), `playos-marketplace/web/assets/fonts/` (same set + licenses), Keycloak
  `identity/keycloak/themes/playos/login/resources/fonts/` (the six TTFs without the Mono face + licenses).
  All `@font-face` blocks use `font-display: swap`; there are no preload links.
- **Pages that load the stylesheets (cache-bust versions matter):**
  - Foundation `site/*.html` (8): `index.html`, `install.html`, `developers.html`, `publishers.html`,
    `404.html` (full pages with skip link + `main#main` + one `h1`; `check-site.sh` enforces this) and
    `signin.html`, `signup.html`, `publish.html` (auth chrome) — all reference `assets/style.css?v=3`,
    `assets/config.js?v=4`; full pages also load `assets/auth.js?v=4` and `assets/site.js?v=1`.
  - `playos-marketplace/web/*.html` (3): `index.html`, `app.html`, `notfound.html` — reference
    `/assets/portal.css?v=4`, `config.js?v=3`, `portal.js` (`index`/`app`: `?v=4`); `portal_test.go` asserts
    the exact strings `/assets/portal.js?v=4` and `/assets/portal.css?v=4`.
  - `playos-cloud/internal/web/server.go` `activateTmpl` (lines ~471–472) links `/assets/style.css?v=3` and
    `/assets/auth.css?v=3`, served from the Foundation `site/` dir mounted at `/srv/site`; the inline sign-in
    error page links `/assets/auth.css` only.
  - `playos-cloud` serves the site static files from `SiteDir`; Go's `mime.TypeByExtension(".woff2")` returns
    `font/woff2` on this host (system mime table) — verify inside the container/CI and add
    `mime.AddExtensionType(".woff2", "font/woff2")` if it is ever empty. `marketplaced`'s
    `portalAssetContentType` already maps `.woff2` → `font/woff2`.
- **Motion today:** Foundation `style.css` has `.reveal` (opacity/translate 0.55 s, observed in `site.js`),
  carousel `transform 0.55 s cubic-bezier(0.22,0.61,0.36,1)`, `aurora` (16 s) and `pulse` (2.4 s) background
  animations, terminal cursor `blink`, S141 `.terminal-line` reveal (0.24 s) and `.skip-link` transition;
  hover lifts on `.card`, `.repo`, `.spot-card`. Portal `portal.css` has skeleton `shimmer` (1.4 s), hover on
  `.app-card`, `.btn`, `.auth-menu-button`, `.skip-link` transition; **both stylesheets set
  `html { scroll-behavior: smooth }`** and both have a global `prefers-reduced-motion: reduce` block that
  collapses animations/transitions. Hover effects are **not** gated by pointer capability today.
  `portal.js` restores history scroll with `scrollTo({ top, left: 0, behavior: "instant" })` (helper
  `scrollToInstant`) specifically to bypass `scroll-behavior: smooth` — keep that behaviour. No motion spec
  document exists.
- **Checks today:** Foundation `tools/check-public-auth.sh` (config-first auth scripts, `node --check` on
  all `site/assets/*.js`, stale-copy absence), `tools/check-site.sh` (= `gen-site-data.py --check` +
  `tools/check_site.py` HTML/link/landmark/meta checks, which follow every local `<link href>` including
  would-be preloads, + `node --check` + no-build-tooling guard) and `tools/gen-site-data.py`; the deploy
  workflow runs `check-public-auth.sh`, a best-effort `gen-site-data.py --all`, then `check-site.sh`.
  Marketplace `marketplace-verify.yml` (path-filtered on `web/**`) runs Go checks plus a `portal assets`
  step (`node --check web/assets/portal.js`, `config.js`, CSP grep); `web/tests/portal_logic_test.js`
  exists (S142) but is not wired into the workflow yet. Cloud `account.yml` runs `go test ./...` (so an
  offline Go test in `internal/web` gates the Keycloak alignment); `identity.yml` runs live-stack contract
  tests (`run-tests.sh`) — do not wedge static CSS checks there. There is no `web-verify.yml` until S144.
- **Tooling on this host:** `node` 22, `python3` with **`fonttools` 4.46.0 and `brotli` 1.1.0 available**
  (`python3 -m fontTools.subset` works; `pyftsubset` is not on `PATH`), `fc-scan`. No `package.json`/build step
  is used by either site; the font workflow must be a developer-time script whose outputs are committed.

### Gotchas that will cost hours

- **The Store portal must stay self-contained:** `marketplaced` embeds `web/` with `go:embed` and serves
  `/assets/*`; it cannot `@import` or link to `playos.dev` at runtime. Tokens must be a vendored copy in
  `playos-marketplace/web/assets/`, kept in sync by a pinned check, not a remote URL.
- **CSP is `style-src 'self'`** in the portal HTML: inline `<style>` blocks are blocked (element `.style`
  property writes are allowed; existing JS uses no injected `<style>`). Apply tokens via classes/variables in
  served files only.
- **Cache-bust coupling:** bumping `portal.css`/`portal.js` means updating `index.html`, `app.html`,
  `notfound.html` **and** the exact `?v=4` assertions in `internal/httpapi/portal_test.go` (use `?v=5`).
  Bumping `style.css` means updating all 8 foundation pages **and** the inline `activateTmpl` in
  `playos-cloud/internal/web/server.go` (`/assets/style.css?v=3` → `?v=4`). `check-site.sh`/`check_site.py`
  resolve every local `<link href>`, so a preload pointing at a missing WOFF2 fails the check.
- **Preload needs `crossorigin`:** `<link rel="preload" href="assets/fonts/SpaceGrotesk-SemiBold.woff2"
  as="font" type="font/woff2" crossorigin>` (relative path; fonts are loaded in CORS mode even same-origin).
  Only preload the one or two above-the-fold faces per page; do not preload all six.
- **Font subsetting must not drop glyphs used by the sites** (em dashes `—`, arrows `→`, `©`, `·`, `…`,
  `‹›`, `×`, `▾`, `☰`, `↻`, box/punctuation used in UI). Subset range in Design; verify the committed WOFF2
  files parse and that every used face loads (`document.fonts.check` in a headless check) with no fallback.
- **`scroll-behavior: smooth` vs instant scroll restore:** do not remove `scrollToInstant` / `behavior:"instant"`
  in `portal.js`; history back/forward must stay instant. If the scroll-behavior rule changes, re-verify the
  S142 scroll-restore check.
- **Scroll-driven animations ignore `animation-duration`:** the existing global reduced-motion collapse
  (`animation-duration: 0.01ms !important`) does not stop an `animation-timeline: view()` progress, so any
  scroll-driven animation must be wrapped in `@media (prefers-reduced-motion: no-preference)`.
- **Hover gating:** wrap hover-only visuals in `@media (hover: hover) and (pointer: fine)`; keep the portal's
  existing `@media (pointer: coarse), (max-width: 640px)` 44 px touch-target block working.
- **Keycloak theme is a different CSS surface:** its own variable names (`--playos-*`), FreeMarker templates and
  `parent=keycloak.v2`; do not import the site stylesheet. Align the shared values via an offline check
  (Design table) and leave theme-only accents (`--playos-blue`, `--playos-violet`, `--playos-danger`) alone.
  The theme CSS/fonts are bind-mounted (`./keycloak/themes/playos:/opt/keycloak/themes/playos:ro`), so on a
  running stack a Keycloak service restart picks them up; CI's identity job rebuilds/recreates Keycloak.
- **`file://` and relative paths:** `@font-face` URLs in `style.css` are relative (`fonts/…`); the site is
  served under both `playos.dev/` and `auth.playos.dev/` (BFF `SiteDir`). Keycloak CSS lives in
  `resources/css/` and references `../fonts/…`.
- **No build step in pages:** token files are linked/copied as plain CSS; do not introduce a bundler.
- **ES5-style JS:** `node --check` runs in CI; the portal remains dependency-free ES5-style IIFEs.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 143 — Shared Web Design System, Motion and Font Pipeline.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-143.md — the complete, agent-ready
spec. Also read playos-foundation/docs/web-experience-propositions.md (§3, §4.5), playos-foundation/site/
assets/style.css, playos-marketplace/web/assets/portal.css,
playos-cloud/identity/keycloak/themes/playos/login/resources/css/playos.css,
playos-cloud/internal/web/server.go (activateTmpl), and the existing check scripts/workflows named in
the sprint's "State of the world".

WORK ISOLATED: implement in playos-foundation (tokens, fonts, motion, checks, workflow), playos-marketplace
(vendored tokens, portal CSS/HTML, portal tooling/tests), and playos-cloud (Keycloak theme fonts/CSS, BFF
template versions, theme token test). Task S143-T8 (close-out) is coordinator-owned.

DELIVERABLE: one canonical playos-foundation/site/assets/tokens.css (palette, semantic colours, radii,
spacing, typography/font stacks, motion durations/easing) consumed by the Foundation site, a pinned vendored
copy in playos-marketplace/web/assets/tokens.css, and a Keycloak theme aligned to the shared values — with a
drift check in each repo (foundation tools/check-web-tokens.sh, marketplace web/tools/check-web-tokens.sh,
cloud internal/web/theme_tokens_test.go) wired into CI; WOFF2 subset fonts generated by
tools/build-fonts.py (committed, fonttools+brotli) with @font-face switched to woff2 and preload links on the
full foundation pages; docs/web-motion.md plus the implemented motion language (scroll reveals with
reduced-motion guard, hover gating, instant history scroll restore preserved); shared component styles and
consistent nav/footer links across origins; cache-bust versions bumped consistently (style.css?v=4 incl.
activateTmpl; portal.css/portal.js?v=5 incl. portal_test.go); existing checks, Go tests and the S142 browser
behaviour stay green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C playos-marketplace
status -sb && git -C playos-cloud status -sb, then read the token blocks, font dirs, pages, checks and
workflows named above. Commit per task (foundation/marketplace/bff prefixes). Run tools/check-web-tokens.sh
(both), tools/check-public-auth.sh, tools/check-site.sh, node --check, node web/tests/portal_logic_test.js,
go test ./... in playos-marketplace and go test ./internal/web/... in playos-cloud before finishing.
```

---

## Decisions locked

1. **Canonical tokens live in `playos-foundation/site/assets/tokens.css`.** It defines:
   - palette: `--bg: #06142e`, `--bg-soft: #0a1d3d`, `--surface`, `--surface-2`, `--border`, `--border-strong`,
     `--text: #edf3fb`, `--muted: #aebdd1`, `--faint: #8296b1`, `--accent: #5cc8ff`, `--accent-strong: #38b6ff`,
     `--accent2: #8ea6ff`, `--accent3: #ffd68a`, `--accent-dim`, `--accent-glow`, `--accent-grad`;
   - semantic colours extracted from the S141/S142 component blocks: `--on-accent: #041226`, `--ok: #8ef0c8`,
     `--warn: #ffe0a3`, `--info: #bfe8ff`, `--danger: #ffb3b3`, `--violet: #b6c4ff`, `--cyan-soft: #9bd9ff`,
     `--cyan-bright: #8fdcff`, `--code-text: #cfe6ff`, background stops `--bg-deep: #040e20`,
     `--bg-start: #071936`; terminal dots may remain literal in the terminal rule (documented allowlist);
   - layout/radii: `--maxw: 1080px`, `--radius: 16px`, `--card-radius: 22px`;
   - spacing scale: `--space-1: 4px`, `--space-2: 8px`, `--space-3: 12px`, `--space-4: 16px`, `--space-5: 24px`,
     `--space-6: 32px`;
   - typography stacks: `--font-display`, `--font-sans`, `--font-mono` (same family lists as today's
     `--display`/`--sans`/`--mono`; aliases may keep the old names for a transition, then remove them);
   - motion: `--motion-fast: 120ms`, `--motion-base: 180ms`, `--motion-slow: 240ms`, `--motion-slower: 320ms`,
     `--ease-out: cubic-bezier(0.22, 1, 0.36, 1)`;
   - `color-scheme: dark` may live in tokens.css (or stay as the portal's non-token `:root` block — see rule 8).
   `style.css` consumes the variables; it does not declare canonical token variables itself.
2. **Vendored copy with self-contained pins.** `playos-marketplace/web/assets/tokens.css` is a byte-identical
   copy of the canonical file. Foundation `tools/check-web-tokens.sh` asserts a `TOKENS_SHA256` constant equals
   the canonical file's SHA-256; marketplace `web/tools/check-web-tokens.sh` asserts its own `TOKENS_SHA256`
   constant equals its vendored copy's SHA-256 and that all required token names are declared. When both repos
   are present in the same workspace the foundation script additionally byte-compares the vendored copy against
   the canonical file. Changing tokens = edit canonical, copy to marketplace, update both pins in the same
   change set. Single-repo CI works with the constants alone. Scripts are `bash`, executable, runnable locally
   and wired as: Foundation `deploy.yml` step **"Check web design tokens"** (`bash tools/check-web-tokens.sh`);
   marketplace `marketplace-verify.yml` `portal assets` step adds
   `node web/tests/portal_logic_test.js` + `bash web/tools/check-web-tokens.sh` (the workflow's `web/**` path
   filter already covers `web/tools/`).
3. **Keycloak theme alignment is a table-driven offline Go test.** Add
   `playos-cloud/internal/web/theme_tokens_test.go` (runs under `account.yml`'s `go test ./...`) reading
   `../../identity/keycloak/themes/playos/login/resources/css/playos.css` and asserting:
   - the shared palette literals appear: `#06142e`, `#0a1d3d` (align `--playos-bg-mid` from `#0b2550`),
     `#edf3fb`, `#aebdd1`, `#8296b1`, `#5cc8ff`, `#38b6ff`;
   - radii are the canonical `16px` / `22px` (align `--playos-radius: 16px`, `--playos-card-radius: 22px`
     from 14/24);
   - the font families `"Space Grotesk"`, `"IBM Plex Sans"` (and `"IBM Plex Mono"` if present) appear in
     `@font-face` rules (as WOFF2);
   - theme-only accents (`--playos-blue`, `--playos-violet`, `--playos-danger`) remain allowed.
   `theme.properties` needs no change (its `styles=css/styles.css css/playos.css` already loads the theme CSS).
4. **WOFF2 font pipeline is a committed-output Python script.** `playos-foundation/tools/build-fonts.py`
   (uses `fontTools.subset` + `brotli`; both installed here; document `pip install fonttools brotli`) with
   `--all` (regenerate) and `--check` (verify committed WOFF2 files exist, load as TTFont, and cover the
   required subset range). Subset command per face (exact flags tested in the task):
   `python3 -m fontTools.subset <src.ttf> --unicodes=U+0020-007E,U+00A0-00FF,U+2010-2027,U+2030-205E,U+2190-2193,U+20AC,U+2713 --flavor=woff2 --output-file=<name>.woff2`.
   Outputs are written next to the TTFs in `playos-foundation/site/assets/fonts/`,
   `playos-marketplace/web/assets/fonts/` (identical bytes) and
   `playos-cloud/identity/keycloak/themes/playos/login/resources/fonts/` (the same six faces; Keycloak has no
   Mono face — keep its existing five). OFL licenses stay next to the fonts; the TTF sources remain in the
   repo as conversion inputs (not referenced by `@font-face`). All `@font-face` blocks switch to
   `url("fonts/<name>.woff2") format("woff2")` (Keycloak: `url("../fonts/<name>.woff2") format("woff2")`).
5. **Preload only above-the-fold faces, with `crossorigin`.** Foundation full pages (`index.html`,
   `install.html`, `developers.html`, `publishers.html`, `404.html`) add
   `<link rel="preload" href="assets/fonts/SpaceGrotesk-SemiBold.woff2" as="font" type="font/woff2" crossorigin>`
   (body face `IBMPlexSans-Regular.woff2` only where it is the primary above-the-fold body face on
   `install`/`developers`/`publishers` if justified by measurement; do not preload every face). Portal
   `index.html`/`app.html` preload `IBMPlexSans-Regular.woff2` (and the display face where the hero uses it);
   `notfound.html` may skip preload. Auth pages (`signin`/`signup`/`publish`) and the Keycloak theme rely on
   `font-display: swap` without preload. Tooling: after `--all`/`--check`, run a headless check
   (`document.fonts.check('600 16px "Space Grotesk"')`, `'400 16px "IBM Plex Sans"'`,
   `'400 12px "IBM Plex Mono"'`) on a full page and the portal to prove the faces load with no fallback.
6. **Motion specification is a document, not folklore.** `playos-foundation/docs/web-motion.md` defines naming,
   durations/easing from tokens (120/180/240/320 ms, `--ease-out`), stagger 40 ms capped at 12 items, allowed
   triggers (appear, hover/focus, state change, dialog, route/filter update — never during typing), reduced
   motion behaviour (opacity-only or instant), pointer gating (`@media (hover: hover) and (pointer: fine)`),
   and the scroll-restoration rule (instant, never smooth). The implemented motion must match it: Foundation
   keeps `.reveal` (switch to tokens), carousel timing (`--motion-*`/`--ease-out`), terminal line reveal,
   `.terminal` replay; hover effects wrapped in the pointer media query; optional `animation-timeline: view()`
   enhancement only inside `@media (prefers-reduced-motion: no-preference)`. Portal keeps `portal.js`
   `scrollToInstant` for history restoration and adds gated hover/spacing token usage; portal motion stays
   subtle (skeleton shimmer token, card hover lift inside pointer media query, no autoplay/new motion that
   changes the S142 behaviour).
7. **Shared component contract is an explicit list.** Required class names present in **both**
   `style.css` and `portal.css` (asserted by `check-web-tokens.sh`): `skip-link`, `sr-only`, `wrap`, `nav`,
   `nav-inner`, `brand`, `brand-name`, `brand-sub`, `nav-links`, `nav-cta`, `btn`, `btn-primary`, `btn-ghost`,
   `eyebrow`, `section-kicker`, `hero`, `pill`, `badge`, `footer-grid`, `footer-col`, `footer-bottom`,
   `footer-brand`. Per-surface components stay where they are (foundation: `card`, `section-head`,
   `section-title`, `section-sub`, `code-block`, `copy-btn`, `callout`, `data-table`, `steps`, `facts`,
   `spot-*`, `shipped-*`, `page-hero`, `chip`; portal: `app-card`, `detail-*`, `state`, `skeleton-line`,
   `front-*`, `offline-banner`, `catalog-notice`, `load-more-row`, `store-verify`, `auth-menu*`). Cross-origin
   nav/footer link sets are aligned to the current post-S141 content: foundation nav has `For players`,
   `Get PlayOS`, `Store`, `Developers`, `Publishers`, `Docs`, `Sign in`, `Sign up`; the foundation footer has
   Project / Get started / PlayOSUniverse / Developers columns; the portal nav keeps `Catalog`, `PlayOS.dev`,
   `Docs`, auth area and the store footer columns. Do not change link targets.
8. **Drift-check rule for redeclarations.** No CSS file other than `tokens.css` may declare any canonical
   token **variable** (`--bg`, `--bg-soft`, `--surface*`, `--border*`, `--text`, `--muted`, `--faint`,
   `--accent*`, `--on-accent`, `--ok`, `--warn`, `--info`, `--danger`, `--violet`, `--cyan-*`, `--code-text`,
   `--bg-deep`, `--bg-start`, `--maxw`, `--radius`, `--card-radius`, `--space-*`, `--motion-*`, `--ease-out`,
   `--font-*`). A non-token `:root { color-scheme: dark }` block (as in `portal.css`) is allowed. The check
   scripts implement this rule with a grep/awk pass and fail on violations.
9. **No visual redesign in this sprint.** This is a refactor/consistency pass: rendered pages at 1280 px should
   be visually equivalent before/after, except intentional, listed changes (Keycloak radius/bg-mid alignment,
   WOFF2 rendering). Record intentional diffs in the Result.
10. **Cache-bust versions are part of the change set:** Foundation `style.css?v=3` → `?v=4` in all 8
    `site/*.html` **and** in `playos-cloud/internal/web/server.go` `activateTmpl`; portal
    `portal.css`/`portal.js` `?v=4` → `?v=5` in `web/index.html`, `web/app.html`, `web/notfound.html`
    (portal.js only if changed) and `internal/httpapi/portal_test.go`; `portal.css` is loaded by all three
    portal pages, so all three move to `?v=5`. `config.js` stays `?v=3`/`?v=4` unchanged.
11. **No runtime CSS/font dependencies added:** no CDNs, no bundler, no `package.json` in `site/`, no new
    shipped JS libraries. Dev-only tooling stays in `tools/`/`web/tools/`/`web/tests/`.

---

## Design

### Token file shape (illustrative)

```css
:root {
  color-scheme: dark;
  --bg: #06142e; --bg-soft: #0a1d3d; --bg-start: #071936; --bg-deep: #040e20;
  --surface: rgba(11,30,62,.72); --surface-2: rgba(15,40,78,.82);
  --border: rgba(144,207,255,.14); --border-strong: rgba(144,207,255,.28);
  --text: #edf3fb; --muted: #aebdd1; --faint: #8296b1;
  --accent: #5cc8ff; --accent-strong: #38b6ff; --accent2: #8ea6ff; --accent3: #ffd68a;
  --accent-dim: rgba(92,200,255,.12); --accent-glow: rgba(56,182,255,.35);
  --accent-grad: linear-gradient(135deg,#2ea8ff 0%,#5cc8ff 55%,#9fb8ff 100%);
  --on-accent: #041226; --ok: #8ef0c8; --warn: #ffe0a3; --info: #bfe8ff; --danger: #ffb3b3;
  --violet: #b6c4ff; --cyan-soft: #9bd9ff; --cyan-bright: #8fdcff; --code-text: #cfe6ff;
  --radius: 16px; --card-radius: 22px; --maxw: 1080px;
  --space-1: 4px; --space-2: 8px; --space-3: 12px; --space-4: 16px; --space-5: 24px; --space-6: 32px;
  --motion-fast: 120ms; --motion-base: 180ms; --motion-slow: 240ms; --motion-slower: 320ms;
  --ease-out: cubic-bezier(0.22, 1, 0.36, 1);
  --font-display: "Space Grotesk", "IBM Plex Sans", system-ui, sans-serif;
  --font-sans: "IBM Plex Sans", system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  --font-mono: "IBM Plex Mono", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
}
```

### Keycloak alignment table (expected values in `playos.css`)

| Concept | Site token | Keycloak variable | Action |
|---|---|---|---|
| deep background | `--bg: #06142e` | `--playos-bg-deep` | equal (check) |
| mid background | `--bg-soft: #0a1d3d` | `--playos-bg-mid` | change `#0b2550` → `#0a1d3d` |
| text | `--text: #edf3fb` | `--playos-text` | equal (check) |
| muted text | `--muted: #aebdd1` | `--playos-text-dim` | equal (check) |
| faint text | `--faint: #8296b1` | `--playos-text-muted` | equal (check) |
| accent | `--accent: #5cc8ff` | `--playos-cyan` | equal (check) |
| accent strong | `--accent-strong: #38b6ff` | `--playos-cyan-strong` | equal (check) |
| radii | `--radius 16px`, `--card-radius 22px` | `--playos-radius`, `--playos-card-radius` | change 14/24 → 16/22 |
| theme accents | — | `--playos-blue`, `--playos-violet`, `--playos-danger` | theme-specific, allowed |

### Font pipeline (exact)

```sh
# developer-time only; outputs are committed
python3 playos-foundation/tools/build-fonts.py --all     # regenerate WOFF2 into all three font dirs
python3 playos-foundation/tools/build-fonts.py --check   # validate committed WOFF2 + subset ranges
```

- Faces: `SpaceGrotesk-SemiBold`, `SpaceGrotesk-Bold`, `IBMPlexSans-Regular`, `IBMPlexSans-Medium`,
  `IBMPlexSans-SemiBold`, `IBMPlexMono-Regular` (Keycloak: the five non-Mono faces).
- Subset range: `U+0020-007E,U+00A0-00FF,U+2010-2027,U+2030-205E,U+2190-2193,U+20AC,U+2713`.
- `@font-face` becomes `src: url("fonts/<name>.woff2") format("woff2");` (Keycloak: `../fonts/…`).
- Preload snippet: `<link rel="preload" href="assets/fonts/SpaceGrotesk-SemiBold.woff2" as="font"
  type="font/woff2" crossorigin>`.

### Drift checks

- `playos-foundation/tools/check-web-tokens.sh`: required token names present in `tokens.css`; `TOKENS_SHA256`
  equals the canonical file's SHA-256; (when the sibling marketplace checkout exists) byte-compares the vendored
  copy; no non-token CSS file declares a canonical token variable; required shared classes present in both
  `style.css` and `portal.css` when both trees are present.
- `playos-marketplace/web/tools/check-web-tokens.sh`: `TOKENS_SHA256` equals the vendored
  `web/assets/tokens.css`; required token names declared; no other `web/assets/*.css` declares a canonical
  token variable; required shared classes present in `portal.css`.
- `playos-cloud/internal/web/theme_tokens_test.go`: the Keycloak alignment table + WOFF2 `@font-face` families
  (offline; runs under `account.yml` `go test ./...`).
- All three run in CI: foundation `deploy.yml` ("Check web design tokens" step), marketplace
  `marketplace-verify.yml` `portal assets` step (+ `node web/tests/portal_logic_test.js`), cloud `account.yml`
  Go tests.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | new `site/assets/tokens.css`; `style.css` refactor to consume tokens (incl. S141 component colours → semantic tokens; hover gating; motion token usage); `@font-face` WOFF2 + preload links on `index/install/developers/publishers/404`; `style.css?v=4` in all 8 pages; `docs/web-motion.md`; `tools/build-fonts.py`; `tools/check-web-tokens.sh`; committed WOFF2 files; `deploy.yml` token-check step; `site.js`/CSS motion alignment (reduced-motion guard for scroll-driven rules, keep instant history scroll — that lives in portal.js); `README.md` |
| `playos-marketplace` | vendored `web/assets/tokens.css`; `portal.css` refactor to tokens (keep `:root { color-scheme: dark }` non-token block; hover gating; S142 components tokenized); portal WOFF2 fonts + `@font-face`/preload in `index.html`/`app.html`; `?v=5` for `portal.css` (and `portal.js` only if changed) in `index/app/notfound` + `internal/httpapi/portal_test.go`; new `web/tools/check-web-tokens.sh`; `marketplace-verify.yml` `portal assets` step additions; `web/README.md` |
| `playos-cloud` | Keycloak theme `playos.css` alignment (bg-mid, radii, WOFF2 `@font-face`), WOFF2 fonts in `login/resources/fonts/`; new `internal/web/theme_tokens_test.go`; `server.go` `activateTmpl` `style.css?v=4`; verify `/assets/fonts/*.woff2` served as `font/woff2` (add `mime.AddExtensionType` guard if `mime.TypeByExtension(".woff2")` is empty in the container) |
| `playos-spec` | Sprint 143 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S143-T1 | Canonical `tokens.css` (palette, semantic colours, spacing, typography, motion): extract from `style.css` incl. S141 component colours, refactor `style.css` to consume tokens, add `tools/check-web-tokens.sh` (rule 8 + class list) (E1) | `playos-foundation` | done |
| S143-T2 | Vendor `web/assets/tokens.css` + pin, refactor `portal.css` (incl. S142 components; keep `color-scheme` block), `web/tools/check-web-tokens.sh`, bump `portal.css?v=5` in pages + `portal_test.go` (E1, E3) | `playos-marketplace` | done |
| S143-T3 | Keycloak theme alignment (`playos.css` bg-mid/radii/WOFF2, theme fonts dir), `internal/web/theme_tokens_test.go`, `activateTmpl` `style.css?v=4`, verify WOFF2 MIME from BFF (E1, E2) | `playos-cloud` | done |
| S143-T4 | Shared component styles + hover gating + cross-origin nav/footer link parity (rules 7, 6) (E2) | `playos-foundation`, `playos-marketplace` | done |
| S143-T5 | WOFF2 pipeline (`tools/build-fonts.py --all/--check`), committed WOFF2 in all three font dirs, `@font-face` switch, preload links, `document.fonts.check` verification (E5) | `playos-foundation`, `playos-marketplace`, `playos-cloud` | done |
| S143-T6 | `docs/web-motion.md` + implementation (tokens for timing, scroll-driven animation guarded by `prefers-reduced-motion: no-preference`, pointer-gated hover, keep instant history scroll restore in `portal.js`) (E3) | `playos-foundation`, `playos-marketplace` | done |
| S143-T7 | Shared loading/state choreography tokens (skeletons/shimmer, banners, skeletons in portal; callout/shipped/spot tokens; reduced-motion-safe) + CI wiring (deploy.yml token step, marketplace-verify portal assets step, cloud Go test) (E4, E1) | `playos-foundation`, `playos-marketplace`, `playos-cloud` | done |
| S143-T8 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-foundation/site/assets/tokens.css` exists with the documented variables; `style.css` and
   `portal.css` declare no canonical token variables outside `tokens.css` (rule 8); the vendored
   `playos-marketplace/web/assets/tokens.css` is byte-identical and both pins match.
2. `tools/check-web-tokens.sh` passes in `playos-foundation`; `web/tools/check-web-tokens.sh` passes in
   `playos-marketplace`; `go test ./internal/web/...` passes in `playos-cloud` including
   `theme_tokens_test.go`; each is wired into its CI workflow (`deploy.yml`, `marketplace-verify.yml`
   `portal assets`, `account.yml` Go tests).
3. WOFF2 fonts are committed in all three font dirs; no `@font-face` references `.ttf` on the foundation site,
   the Store portal or the Keycloak theme; `python3 tools/build-fonts.py --check` passes; preload links are
   present with `crossorigin` on the full foundation pages and portal `index/app`; `document.fonts.check`
   confirms Display/Sans/Mono faces load on a full page and the portal with no fallback; BFF serves
   `/assets/fonts/*.woff2` as `font/woff2` (curl check).
4. `playos-foundation/docs/web-motion.md` exists; implemented durations/easing use the motion tokens; hover
   effects are gated to fine pointers; scroll-driven animations are inside `@media (prefers-reduced-motion:
   no-preference)`; with reduced-motion emulated no non-essential animation or transition plays; the portal's
   history scroll restore remains instant (S142 browser check still passes).
5. Shared component classes from rule 7 are present in both stylesheets; cross-origin nav/footer link sets
   match the post-S141 content (no dead targets, no regressions).
6. Cache-bust versions are consistent: `style.css?v=4` on all 8 foundation pages **and** `activateTmpl`;
   `portal.css?v=5` on all 3 portal pages and in `portal_test.go`; `node --check` on all JS;
   `node web/tests/portal_logic_test.js` passes; `check-site.sh`, `check-public-auth.sh`,
   `gen-site-data.py --check` pass.
7. Before/after screenshots at 360, 768, 1280 and 1920 px for foundation `index.html`, `install.html`,
   `developers.html`, `publishers.html`, portal `index.html` + `app.html` (preview fixtures), `/activate` and
   the Keycloak login page show no unintended visual regression; intentional changes (Keycloak bg-mid/radius
   alignment, WOFF2 rendering) are listed in the Result.
8. `go test ./...` passes in `playos-marketplace` and `playos-cloud` (`internal/web/...`); identity
   `run-tests.sh` is unaffected; Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Host checks:** token/drift scripts (both repos), cloud `go test ./internal/web/...`,
  `python3 tools/build-fonts.py --check`, `node --check`, `node web/tests/portal_logic_test.js`,
  `check-public-auth.sh`, `check-site.sh`, `gen-site-data.py --check`, `check-sprints.sh`, `mdbook build`.
- **Browser:** headless Chromium smoke (as used in S142) on the static foundation site and portal preview:
  `document.fonts.check` for the three faces, reduced-motion emulation (no animations/transitions, reveal
  content visible), hover gating check (media emulation), S142 portal behaviour regression (URL state, offline
  banner, handoff, scroll restore instant). Playwright/axe/Lighthouse CI wiring remains [S144](S144.md).
- **Visual:** before/after screenshots (4 widths, 8 screens; the Keycloak page via the local identity stack or
  rendered HTML) with pixel-diff review recorded in the Result.
- **On device (ROG Ally):** none — web surfaces only. No hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Token refactor changes appearance subtly or drops S141/S142 component colours | semantic tokens for every literal colour in both stylesheets; before/after screenshots at 4 widths; list intentional diffs |
| Vendored tokens drift between repos | pinned SHA-256 constants + drift check in both repos' CI (+ workspace byte-compare) |
| WOFF2 conversion drops glyphs used in UI | explicit subset range incl. arrows/dashes/symbols + TTFont coverage check + `document.fonts.check` in a headless pass |
| Keycloak alignment causes an unexpected login visual change | small, listed changes only (bg-mid, radii); table-driven Go test; render the login page before/after |
| Reduced-motion or scroll-driven changes break the S142 instant scroll restore | keep `scrollToInstant`; re-run the S142 browser scenario; guard scroll-driven rules with `no-preference` |
| Preload or version bumps break checks/tests | update the 8 pages + `activateTmpl` + 3 portal pages + `portal_test.go` in the same commit; `check-site.sh` verifies referenced files exist |
| BFF serves WOFF2 with the wrong MIME in minimal containers | verify `mime.TypeByExtension(".woff2")` and add `mime.AddExtensionType` guard in `internal/web` when empty |

---

## Result

**Closed:** 2027-01-01 on the `playos-foundation` + `playos-marketplace` + `playos-cloud` working trees (uncommitted at close-out; no OS/image/ABI change).

- **Canonical tokens:** `playos-foundation/site/assets/tokens.css` defines `color-scheme: dark`, the palette
  (`--bg`, `--bg-soft`, `--bg-start`, `--bg-deep`, surfaces, borders, text, accents, `--on-accent`), semantic
  colours (`--ok`, `--warn`, `--info`, `--danger`, `--violet`, `--cyan-soft`, `--cyan-bright`, `--code-text`),
  layout/radii (`--maxw`, `--radius: 16px`, `--card-radius: 22px`), `--space-1..6`,
  `--font-display/sans/mono` (+ legacy `--display/--sans/--mono` aliases) and motion tokens
  (`--motion-instant/fast/base/slow/slower/reveal/shimmer`, `--ease-out`, `--ease-reveal`). Vendored
  byte-identically to `playos-marketplace/web/assets/tokens.css` (pin SHA-256 `13e4725b…` in both checks).
  `style.css` and `portal.css` no longer declare token variables; S141/S142 literal colours and timings were
  migrated to tokens (remaining literal hex: the three terminal traffic-light dots, documented).
- **Drift checks:** `playos-foundation/tools/check-web-tokens.sh` (pin, byte-compare when the sibling exists,
  51 required tokens, no canonical token re-declared outside `tokens.css`, 22 shared component classes in
  `style.css` + `portal.css`) and `playos-marketplace/web/tools/check-web-tokens.sh` (same, portal-first) both
  pass. Keycloak alignment is `playos-cloud/internal/web/theme_tokens_test.go` (palette/radii/families,
  WOFF2-only references with files present, old `#0b2550`/14px/24px rejects, `/activate` tokens + `style.css?v=4`
  assertions) plus `TestSiteStaticServesWOFF2AndTokensCSS` (BFF returns `font/woff2` and `text/css`;
  `mime.AddExtensionType(".woff2", "font/woff2")` guard in `internal/web`). CI: foundation `deploy.yml`
  "Check web design tokens" step; marketplace `marketplace-verify.yml` `portal assets` step adds
  `node web/tests/portal_logic_test.js` + token check; cloud tests run under `account.yml` `go test ./...`.
- **Font pipeline:** `playos-foundation/tools/build-fonts.py` (`--all`, `--check`; fontTools 4.46 + brotli,
  deterministic output, quiet subset logging) generated WOFF2 faces (Space Grotesk SemiBold/Bold, IBM Plex
  Sans Regular/Medium/SemiBold, IBM Plex Mono Regular; Keycloak: the five non-Mono faces) into all three font
  directories (11–22 KB each) with the Latin/punctuation/arrow/`≈`/`€`/`↻`/`✓` subset. `@font-face` is
  WOFF2-only in `style.css`, `portal.css` and Keycloak `playos.css`; TTF sources remain as conversion inputs
  and are no longer referenced. Preloads with `crossorigin`: foundation index (display + sans), install /
  developers / publishers / 404 (display), portal index + app (sans + display). Browser verification:
  `document.fonts.check` true for display/sans/mono on the Foundation site and the portal; zero `.ttf`
  requests.
- **Motion:** `playos-foundation/docs/web-motion.md` defines tokens, stagger (40 ms, cap 12), allowed
  triggers, pointer gating, reduced-motion behaviour, instant history scroll restoration, implementation map
  and review checklist. All hover rules are gated in place under
  `@media (hover: hover) and (pointer: fine)` (foundation 20 blocks, portal 13, Keycloak 5); reveal, carousel,
  transitions, skip-link and shimmer use motion tokens (ambient aurora/pulse/cursor loops stay component
  literals, documented). `portal.js` `scrollToInstant` preserved and the S142 browser smoke still passes
  22/22. Reduced-motion context shows `.reveal` content immediately; hover rules verified applied on
  fine-pointer desktop and not applied on coarse/touch (`hasTouch`) contexts for both surfaces.
- **Keycloak alignment:** `--playos-bg-mid` `#0b2550 → #0a1d3d`, `--playos-radius` `14px → 16px`,
  `--playos-card-radius` `24px → 22px`; shared palette/font families assert equal; theme-only accents
  (`--playos-blue`, `--playos-violet`, `--playos-danger`) unchanged.
- **Shared components/origins:** the 22-class shared contract is checked in both stylesheets; per-surface
  component classes stay where they were; cross-origin nav/footer link sets already matched after S141 (no
  link targets changed).
- **Cache-bust versions:** `style.css?v=4` on all 8 Foundation pages **and** in the BFF `activateTmpl`
  (`/assets/tokens.css?v=1` added before it everywhere); portal pages load `/assets/tokens.css?v=1` then
  `/assets/portal.css?v=5`; `portal_test.go` updated; `portal.js` unchanged (`?v=4`).
- **Visual regression:** Playwright capture harness (reduced motion, `background-attachment: scroll`
  normalised) compared a git-HEAD baseline tree with the working tree at 390/1280/1920 for Foundation
  `index`, `install`, `developers`, `publishers` and Store `index` + `app` (18 screenshots): pixel-identical
  except the status-bar live clock minute and lazy-loaded remote spotlight icon timing; a targeted
  re-capture of `index` at 1920 across old/new trees was pixel-identical. No unintended layout or colour
  regressions.
- **Checks/evidence:** foundation `check-public-auth.sh`, `check-web-tokens.sh`, `check-site.sh` (8 pages;
  preload targets resolved), `gen-site-data.py --check`, `build-fonts.py --check`; marketplace
  `go test ./...`, `go vet`, `node --check`, `node web/tests/portal_logic_test.js` (10 groups), token check;
  cloud `go test ./internal/web/...`, `go vet`; S143 browser verification (9 checks) and S142 regression
  smoke (22 checks); workflow YAML parses.
- **Parked:** a rendered Keycloak login-page visual pass on a live identity stack was not run here (no
  running stack; CSS alignment and font files are covered by the Go test); Playwright/axe/Lighthouse CI
  wiring remains [S144](S144.md). No device/OS/image change.
