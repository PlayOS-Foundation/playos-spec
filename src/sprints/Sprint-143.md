# Sprint 143 — Shared Web Design System, Motion and Font Pipeline

**Goal:** Stop the PlayOS web surfaces from drifting by extracting one canonical design-token file, one motion
specification and one font pipeline, then making `playos.dev`, `store.playos.dev`, the BFF auth/activate pages
and the Keycloak login theme consume them with automated drift checks.

**Primary outcome:** A single `tokens.css` (palette, radii, spacing, typography, motion durations/easing) is
the source for the Foundation site, the Store portal and the Keycloak theme with a passing drift check in each
repository; fonts are served as WOFF2 subsets with preload; a written `web-motion.md` defines the motion
language and is implemented on the landing page and the Store portal (including `prefers-reduced-motion`
handling); shared nav/footer/button/card/field/state components look and behave identically across origins.

**Status:** 🟡 Specified (2027-01-01) — implementation not started.

**Sequencing:** Phase 1 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.5 items E1–E5). Independent of S141 (page content) but shares `playos-foundation/site/assets/`; it also
touches `playos-marketplace/web/assets/portal.css` and `portal.js` alongside [S142](S142.md) — run S143 after
S141/S142 or coordinate the `web/assets` merge. Depends on S133 (portal, shared theme copy) and S126 (Keycloak
theme). Touches `playos-foundation`, `playos-marketplace`, `playos-cloud`, `playos-spec` (Result),
`playos-memorymap`. No OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-marketplace playos-cloud playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§1.1, §2 G9–G10, §4.5, §3 principles), `playos-foundation/site/assets/style.css`
(the `:root` token block at the top), `playos-marketplace/web/assets/portal.css` (its `:root` block and header
comment), `playos-cloud/identity/keycloak/themes/playos/login/resources/css/playos.css` (its `--playos-*`
variables and `@font-face` declarations), `playos-cloud/internal/web/server.go` (`activateTmpl` inline HTML
linking `/assets/style.css` and `/assets/auth.css`), `playos-foundation/tools/check-public-auth.sh`, the
`@font-face` blocks and font directories in both sites, and [Sprint 133](Sprint-133.md) and
[Sprint 126](Sprint-126.md).

### State of the world (condensed — still authoritative)

- **Three copies of the palette/theme exist today:**
  - `playos-foundation/site/assets/style.css` (699 lines) — canonical `:root` tokens (`--bg: #06142e`,
    `--bg-soft`, `--surface`, `--surface-2`, `--border`, `--border-strong`, `--text: #edf3fb`, `--muted: #aebdd1`,
    `--faint: #8296b1`, `--accent: #5cc8ff`, `--accent-strong: #38b6ff`, `--accent2: #8ea6ff`,
    `--accent3: #ffd68a`, `--accent-dim`, `--accent-glow`, `--accent-grad`, `--mono`, `--sans`, `--display`,
    `--maxw: 1080px`, `--radius: 16px`, `--card-radius: 22px`) and `@font-face` TTF declarations.
  - `playos-marketplace/web/assets/portal.css` (673 lines) — header comment says "PlayOS/OpenXMB theme, shared
    with playos.dev (playos-foundation/site/assets/style.css)"; it repeats the token block, the `@font-face`
    declarations and most base/nav/footer/button/card rules, plus portal-specific grid/detail/front/skeleton
    styles.
  - `playos-cloud/identity/keycloak/themes/playos/login/resources/css/playos.css` — its own `--playos-*`
    variables (same palette, different names) and `@font-face` for the theme fonts.
- **Fonts are full TTFs, not WOFF2:** foundation `site/assets/fonts/` (Space Grotesk SemiBold/Bold, IBM Plex
  Sans Regular/Medium/SemiBold, IBM Plex Mono Regular + OFL licenses, ~948 KB); store
  `playos-marketplace/web/assets/fonts/` (~930 KB, same set + licenses); Keycloak theme
  `identity/keycloak/themes/playos/login/resources/fonts/` (same set). Fonts load via `@font-face` with
  `font-display: swap`; no preload links.
- `playos-cloud` serves the Foundation site directory read-only at `/srv/site` (compose) and renders the
  `/activate` page from an inline Go template that links `/assets/style.css` and `/assets/auth.css`; the
  Keycloak login theme is mounted into Keycloak (`/opt/keycloak/themes/playos:ro`) and uses its own
  `template.ftl`/`footer.ftl`.
- **Motion today:** landing page has `IntersectionObserver` reveals (`.reveal` → `.is-visible`, opacity/translate
  0.55 s, staggered only by DOM order), carousel slide `transform 0.55 s cubic-bezier(0.22,0.61,0.36,1)`, a
  blinking terminal cursor and an `aurora` background animation; `prefers-reduced-motion` collapses animations
  globally in both `style.css` and `portal.css`. Portal has skeleton shimmer (1.4 s) and `app-card:hover`
  translateY(-3px) with 0.15 s transitions — no motion spec document, no scroll-driven animation, hover is not
  gated by pointer capability.
- **Checks today:** `playos-foundation/tools/check-public-auth.sh` (origin/script order/`node --check`);
  `node --check web/assets/portal.js`; no token/font/motion checks.
- Tooling availability: `node` and `python3` are on the host; no `package.json`/build step is used by either
  site. Any font conversion must be a developer-time script whose outputs are committed (no runtime dependency).

### Gotchas that will cost hours

- **The Store portal must stay self-contained:** `marketplaced` embeds `web/` with `go:embed` and serves
  `/assets/*`; it cannot `@import` or link to `playos.dev` at runtime. Tokens must be a vendored copy in
  `playos-marketplace/web/assets/`, kept in sync by a pinned check, not a remote URL.
- **CSP is `style-src 'self'`** in the portal HTML: inline `style=` attributes and injected `<style>` blocks are
  blocked. Any token/theme application must use CSS classes/variables in served files, not inline styles.
  (Some existing JS sets `element.style.transform` in the carousel — `style-src` does not block element.style
  property writes, but avoid new inline `<style>` injection.)
- **`file://` and relative paths:** `@font-face` URLs in `style.css` are relative (`fonts/…`); the site is
  served under both `playos.dev/` and `auth.playos.dev/` (BFF `SiteDir`). Keep relative paths.
- **The Keycloak theme is a different CSS surface:** it has its own variable names (`--playos-cyan`, etc.) and
  is rendered by Keycloak's FreeMarker templates; do not import the site stylesheet wholesale (it would break
  the Keycloak base template). Align values via a check, not by sharing the file.
- **Font subsetting must not drop glyphs used by the sites** (em dashes, arrows `→`, `©`, `·`, `…`, box-drawing
  in 404/demo?). Keep a Latin (+ punctuation/symbols) subset and include a `tools/check-font-glyphs` check or
  visually verify the full page text renders without fallback.
- **`prefers-reduced-motion` is already globally collapsed** in both stylesheets; new transitions/animations
  must remain covered by that rule and be tested with the media query emulated.
- **No build step in pages**: the token file is linked/copied as plain CSS; do not introduce a bundler.
- **`node --check` is run by deploy CI**; keep JS valid in older syntax (ES5-style IIFEs are used today; stay
  compatible with the existing code style or update deliberately).
- **Keycloak theme CSS is baked into the image** (`identity/keycloak/...` mounted into the container); changing
  it requires the identity stack to pick it up (mount is a directory bind, so restart of the Keycloak service is
  enough on a running stack; note it in the task).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 143 — Shared Web Design System, Motion and Font Pipeline.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-143.md — the complete, agent-ready
spec. Also read playos-foundation/docs/web-experience-propositions.md (§3, §4.5), playos-foundation/site/
assets/style.css, playos-marketplace/web/assets/portal.css,
playos-cloud/identity/keycloak/themes/playos/login/resources/css/playos.css, and
playos-cloud/internal/web/server.go (activateTmpl).

WORK ISOLATED: implement in playos-foundation (tokens, fonts, motion, checks), playos-marketplace (vendored
tokens, portal CSS), and playos-cloud (Keycloak theme/BFF template alignment). Task S143-T8 (close-out) is
coordinator-owned.

DELIVERABLE: one canonical tokens.css (palette/radius/spacing/typography/motion) consumed by the Foundation
site, the Store portal (vendored copy) and aligned with the Keycloak theme; a drift check passing in each
repo; WOFF2-subset fonts with preload replacing full TTFs on the sites; a written web-motion.md implementing
a small motion language on both sites (scroll/motion with IntersectionObserver fallback, hover gated to
fine pointers, reduced-motion respected); shared nav/footer/button/card/field/state components consistent
across origins. No visual regressions at 360/768/1280/1920 px; existing check-public-auth.sh and node --check
stay green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C playos-marketplace
status -sb && git -C playos-cloud status -sb, then read the three CSS files' token blocks and font
directories. Commit per task. Run tools/check-web-tokens.sh (new), bash tools/check-public-auth.sh, node
--check on all JS, and capture before/after screenshots at 4 widths per page.
```

---

## Decisions locked

1. **Canonical tokens live in `playos-foundation/site/assets/tokens.css`.** It defines palette, radii, spacing
   scale, typography stacks, layout widths, motion durations (`--motion-fast: 120ms`, `--motion-base: 180ms`,
   `--motion-slow: 240ms`, `--motion-slower: 320ms`) and easing (`--ease-out: cubic-bezier(0.22, 1, 0.36, 1)`),
   plus z-index/focus-ring tokens. `style.css` consumes the variables; it does not redeclare the palette.
2. **Vendored copy with a pinned hash.** `playos-marketplace/web/assets/tokens.css` is a byte-identical copy
   of the canonical file. Each repo carries its own self-contained pin as a `TOKENS_SHA256` constant in its
   check script: `playos-foundation/tools/check-web-tokens.sh` asserts the constant equals the canonical
   file's SHA-256; `playos-marketplace/tools/check-web-tokens.sh` asserts the constant equals its vendored
   copy's SHA-256 (and that the required token names are declared). When both repos are present in the same
   workspace the foundation script additionally byte-compares the vendored copy against the canonical file.
   A developer changes the canonical file, copies it to the marketplace, and updates both pins in the same
   change set (pattern of `playos-tools/tools/sync-playos-protocol.sh --check`). Single-repo CI works with
   the constants alone.
3. **Keycloak theme stays self-contained but aligned.** The theme keeps its own `playos.css` variable names and
   `@font-face` rules; a check script (`playos-cloud/identity/scripts/check-theme-tokens.sh` or a test in
   `run-tests.sh`) asserts the canonical palette hex values and radius/motion values appear in the theme CSS
   (a small explicit table of expected literals). No cross-repo import.
4. **WOFF2 font pipeline is committed-output.** `playos-foundation/tools/build-fonts.py` (developer-time;
   uses `fonttools`/`brotli` — install command documented in the script header/README; not a runtime
   dependency) produces Latin-subset WOFF2 files into each site's `assets/fonts/` and the Keycloak theme's
   `resources/fonts/`, kept alongside the OFL licenses. `@font-face` switches to `woff2` only (TTF `@font-face`
   entries are dropped; TTF sources may stay in the repo as conversion inputs). One face is preloaded per site
   (display SemiBold for headings; body Regular where above-the-fold text needs it). The script is idempotent
   and `--check` verifies committed WOFF2 files match the current sources/subset.
5. **Motion specification is a document, not folklore.** `playos-foundation/docs/web-motion.md` defines: naming,
   durations/easing (above), stagger 40 ms capped at 12 items, allowed triggers (appear, hover/focus, state
   change, dialog, route/filter update — never during typing), `prefers-reduced-motion` behavior (opacity-only
   or instant), and pointer gating (`@media (hover: hover) and (pointer: fine)`).
6. **Shared component contract.** Nav, footer, buttons, cards, form fields, status banners, skeletons and the
   modal/dialog use the same class names and tokens in `style.css` and `portal.css`; a small
   `tools/check-web-tokens.sh` in the Foundation repo also checks the required class/token presence in both
   copies when the marketplace tree is present. Cross-origin nav/footer link sets are made consistent (Store,
   PlayOS.dev, Docs, Get PlayOS once S141 lands, Sign in/Sign up).
7. **No inline style injection against CSP; no runtime CDN; no JS frameworks.** Scroll-driven animation uses
   `animation-timeline: view()` with the existing `IntersectionObserver` class toggle as the fallback; all
   motion is expressed with CSS variables from `tokens.css`.
8. **Loading/state choreography shared.** Skeletons use the same shimmer tokens; shimmer is disabled under
   reduced motion; content fades in on data arrival; the empty/error/offline/no-match components share markup
   and classes across the landing page, store and publisher pages.
9. **No visual redesign in this sprint.** This is a refactor and consistency pass: the rendered appearance at
   1280 px should be visually equivalent before/after (fonts may sharpen with WOFF2; the pixel diff is
   reviewed and any intentional change is listed in the Result).

---

## Design

### Token file shape (illustrative)

```css
:root {
  color-scheme: dark;
  --bg: #06142e; --bg-soft: #0a1d3d; --surface: rgba(11,30,62,.72); /* … palette … */
  --border: rgba(144,207,255,.14); --border-strong: rgba(144,207,255,.28);
  --text: #edf3fb; --muted: #aebdd1; --faint: #8296b1;
  --accent: #5cc8ff; --accent-strong: #38b6ff; --accent2: #8ea6ff; --accent3: #ffd68a;
  --accent-dim: rgba(92,200,255,.12); --accent-glow: rgba(56,182,255,.35);
  --accent-grad: linear-gradient(135deg,#2ea8ff 0%,#5cc8ff 55%,#9fb8ff 100%);
  --radius: 16px; --card-radius: 22px; --maxw: 1080px;
  --space-1: 4px; --space-2: 8px; --space-3: 12px; --space-4: 16px; --space-5: 24px; --space-6: 32px;
  --motion-fast: 120ms; --motion-base: 180ms; --motion-slow: 240ms; --motion-slower: 320ms;
  --ease-out: cubic-bezier(0.22, 1, 0.36, 1);
  --font-display: "Space Grotesk", "IBM Plex Sans", system-ui, sans-serif;
  --font-sans: "IBM Plex Sans", system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  --font-mono: "IBM Plex Mono", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
}
```

### Drift checks

- `playos-foundation/tools/check-web-tokens.sh`: validates tokens syntax (balanced, required variables present),
  checks the canonical file's SHA-256 against the pin used by the marketplace copy, and (when the sibling
  checkout exists) byte-compares the vendored copy and checks the shared component classes exist in both
  stylesheets.
- `playos-cloud/identity/scripts/check-theme-tokens.sh` (or a Go test in `internal/web`): asserts the theme CSS
  contains the canonical palette literals and the motion/radius values recorded in its small table; run from
  the identity test script.
- Both checks run in their repository CI workflows (Foundation deploy workflow, marketplace-verify, identity).

### Font pipeline

1. Generate WOFF2 subsets (`SpaceGrotesk-SemiBold`, `SpaceGrotesk-Bold`, `IBMPlexSans-Regular/Medium/SemiBold`,
   `IBMPlexMono-Regular`), latin + punctuation (`U+0020-007E`, `00A0-00FF`, `2010-2027`, `2030-205E`, arrows used
   in UI `2190-2193`, `2022`, `00A9`, `00B7`, `2026`).
2. Replace `@font-face` `src` with `url("fonts/<name>.woff2") format("woff2")`; add `<link rel="preload"
   as="font" type="font/woff2" crossorigin>` for the display face on the landing page and the primary body face
   on the store.
3. Keep licenses next to the fonts; record the generator invocation in the README/tools comment.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | `site/assets/tokens.css` (new canonical), `style.css` refactor, `docs/web-motion.md`, WOFF2 fonts + `tools/build-fonts.py`, `tools/check-web-tokens.sh`, `README.md`; landing/carousel motion per spec |
| `playos-marketplace` | vendored `web/assets/tokens.css` + pin, `portal.css` refactor, WOFF2 fonts, motion/state updates in `portal.css`/`portal.js`, `web/README.md` |
| `playos-cloud` | Keycloak theme `playos.css` value alignment + check script, `/activate` inline template aligned to shared components, tests if touched |
| `playos-spec` | Sprint 143 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S143-T1 | Canonical `tokens.css`: extract tokens from `style.css`, refactor `style.css` to consume them, document (E1) | `playos-foundation` | not started |
| S143-T2 | Vendor tokens into the Store portal, refactor `portal.css`, add pin + `check-web-tokens.sh` (E1) | `playos-marketplace`, `playos-foundation` | not started |
| S143-T3 | Align Keycloak theme and `/activate` template to canonical values/components + theme check (E1, E2) | `playos-cloud` | not started |
| S143-T4 | Shared component styles + cross-origin nav/footer consistency (E2) | `playos-foundation`, `playos-marketplace` | not started |
| S143-T5 | WOFF2 font pipeline, committed fonts, `@font-face`/preload updates, glyph coverage check (E5) | `playos-foundation`, `playos-marketplace`, `playos-cloud` | not started |
| S143-T6 | `docs/web-motion.md` + implement motion language (scroll reveals, hover gating, reduced-motion, transitions) (E3) | `playos-foundation`, `playos-marketplace` | not started |
| S143-T7 | Shared loading/state choreography (skeletons, content fade, empty/error components) (E4) | `playos-foundation`, `playos-marketplace` | not started |
| S143-T8 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos-foundation/site/assets/tokens.css` exists with the documented variables; `style.css` and
   `portal.css` no longer re-declare the canonical palette literals (only consume variables) — verified by grep
   in the drift check.
2. `tools/check-web-tokens.sh` passes in `playos-foundation`; the marketplace pin check and the Keycloak theme
   check pass in their repos; all are run by CI workflows.
3. WOFF2 fonts are served by the landing page and Store portal (no TTF `@font-face` references on those pages),
   preloaded appropriately, with OFL licenses present and glyph coverage verified against the page text.
4. `playos-foundation/docs/web-motion.md` exists and the implemented durations/easing match it; hover effects
   are gated to fine pointers; with `prefers-reduced-motion: reduce` no non-essential animation or transition
   plays (verified with media emulation).
5. Before/after screenshots at 360, 768, 1280 and 1920 px for `index.html`, `app.html`, `index.html?catalog=…`
   (store) show no unintended visual regression; intentional changes are listed.
6. `bash tools/check-public-auth.sh`, `node --check` on all JS, `go test ./...` in `playos-marketplace`, and
   `go test ./internal/web/...` in `playos-cloud` pass.
7. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Host checks:** token/drift scripts, `node --check`, existing Go tests, `check-public-auth.sh`, identity
  `run-tests.sh`/theme check.
- **Visual:** headless browser screenshots (Playwright or a documented `chromium --headless --screenshot`
  pass) at the four widths before/after; reduced-motion emulation pass; pixel-diff review recorded in Result.
- **Fonts:** check every page's rendered text has no fallback-font mismatch (font check via browser
  `document.fonts.check` in a small script, or visual review of distinctive glyphs).
- **On device (ROG Ally):** none — web surfaces only. No hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Token refactor changes appearance subtly | before/after screenshot matrix at four widths; list intentional diffs in Result |
| Vendored tokens drift between repos | pinned SHA-256 + drift check in both repos' CI |
| WOFF2 conversion drops glyphs used in UI | explicit subset range + `document.fonts.check`/visual pass on every page |
| Keycloak theme check becomes brittle | assert a small explicit table of literals, not full-file equality |
| Motion changes hurt accessibility or performance | motion spec + reduced-motion tests + Lighthouse budget (S144 adds CI budgets) |

---

## Result

Not yet — filled at close-out.
