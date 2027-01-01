# Sprint 148 — Controller Navigation, Interactive Demo and Media Tour

**Goal:** Make the marketing site feel like the console it sells: wire real keyboard and gamepad navigation
into the landing page, upgrade the Ally screenshot tour into a full lightbox/media experience with responsive
images and a short silent screen recording, and add an interactive OpenXMB preview page a prospect can drive
with a controller in the browser.

**Primary outcome:** On `playos.dev` a connected gamepad (and keyboard) navigates sections, the screenshot
carousel and its lightbox, with the existing `A`/`B` hints becoming real actions and a controller-connected
indicator; the screenshot tour has per-slide captions, pause/play, lightbox with keyboard/gamepad and
thumbnails, responsive WebP derivatives (AVIF optional) and a committed 20–30 s silent tour video with poster and
transcript; a new `demo.html` renders a dependency-free interactive preview of the shell's Home/Library/Store
scenes driven by keyboard/gamepad using the shared tokens and motion timings — all verified with Playwright
(synthetic gamepad), axe and Lighthouse budgets.

**Status:** ✅ Done (2027-01-01) — controller navigation, upgraded screenshot tour, committed 25 s silent tour clip and `demo.html` interactive preview shipped and verified; see Result.

**Sequencing:** Phase 2/3 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.1 A4, A6, A7; §4.5 E3). Depends on [Sprint 141](Sprint-141.md) (pages/asset pipeline) and
[Sprint 143](Sprint-143.md) (tokens/motion) and [Sprint 144](Sprint-144.md) (Playwright/axe/Lighthouse
gates); independent of the marketplace sprints. Touches `playos-foundation` (primary), `playos-spec` (Result),
`playos-memorymap`, and `playos-cloud` only for the `/activate` `style.css?v=6` pin if the stylesheet is
bumped (plus its `theme_tokens_test.go`). Uses existing PlayOS tools read-only for capture (`playos-tools`
`playos session`, devd `playos-dev stream`) but changes no other repository. No OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the proposal doc (§3 principles, §4.1 A4/A6/A7, §4.5 E3), `playos-foundation/site/index.html`
(hero gamepad hints, `#screenshot-carousel` block and inline script), `site/assets/style.css` (carousel/reveal
rules), `site/assets/tokens.css` and `docs/web-motion.md` (S143), `site/assets/screenshots/` (12 PNGs,
1920×1080, ≈1.4 MB total), `tools/check-site.sh`/`tools/check_site.py`/`tools/web/` (S141/S144), and
[Sprint 135](Sprint-135.md) (host session), [Sprint 43](Sprint-43.md)/[Sprint 44](Sprint-44.md) (devd input
injection and screen stream), [Sprint 141](Sprint-141.md), [Sprint 143](Sprint-143.md),
[Sprint 144](Sprint-144.md).

### State of the world (condensed — still authoritative)

- `index.html` hero has decorative `.gamepad-hints` (`A For players`, `B GitHub`, `aria-hidden="true"`,
  line ~125; nav already links "For players" → `#today`, GitHub links go to
  `https://github.com/PlayOS-Foundation`) and a device-style `.statusbar` (line 60: Game Mode, controller
  icon + `P1`, live clock `#status-clock` every 30 s). Page sections in DOM order — the natural D-pad
  order — are `#what`, `#today` (heading "What players get today"), `#shipped`, `#screenshots`,
  `#spotlight`, `#coming`, `#publishers`, `#developers`. The screenshot section is a 12-slide carousel
  (`#screenshot-carousel`, line 365) with prev/next buttons, dots created by script, 5 s autoplay, pause
  on mouseenter/focusin, pointer swipe, keyboard ArrowLeft/ArrowRight (when the region, made focusable by
  `tabindex=0` at runtime, has focus), and `IntersectionObserver` start/stop; slides carry
  `role="group"`/`aria-roledescription="slide"`/`aria-label="N of 12"`. Each slide is a 1920×1080 PNG with
  `width`/`height` and alt text; there is no per-slide caption, no lightbox, no pause control, no
  responsive image variants and no video. There is already a static whole-carousel `.carousel-caption`
  (`index.html:413`, "Captured on the ASUS ROG Ally (2023) · 1920 × 1080") — do not duplicate it when
  adding per-slide captions. All 12 slide `<img>`s are currently `loading="lazy"` (including the first);
  the acceptance target "first eager, rest lazy, next preloaded" is a change to make, not the current
  behavior.
- Motion today: `.reveal` IntersectionObserver toggles (opacity/translate 0.55 s), carousel `transform`
  0.55 s `cubic-bezier(0.22,0.61,0.36,1)`, `prefers-reduced-motion` globally collapses animations. S143 adds
  `tokens.css` with motion durations/easing and `docs/web-motion.md` (note §5 currently states anchor links
  and `html { scroll-behavior: smooth }` are the only smooth scrolling — the gamepad section-scroll rule
  must be added there).
- No Gamepad API code exists anywhere in `site/`. External scripts today (all `?v=`-versioned):
  `config.js?v=4` on every page (head, line 28 on `index.html`); `auth.js?v=4` on every page except
  `signin.html`/`signup.html`; `site.js?v=2` on all 10 full pages (including `404.html`, line 768 on
  `index.html`, after the inline script — neither is `defer`); `auth-redirect.js?v=1` on
  `signin.html`/`signup.html`; `publisher.js?v=2` on `publish.html` (S147 console; `publish.css?v=2`,
  `auth.css?v=2` there). On `index.html` the bootstrap `document.documentElement.classList.add('js')`,
  GoatCounter and JSON-LD are inline in `<head>` and one inline `<script>` at line ~659 holds the clock,
  hero-terminal replay and carousel logic (no `<script defer>` today). `site.js` guards missing
  `[data-site-data]` hosts and `.reveal` (so `demo.html` can load it safely); `tools/web/serve.py`
  already serves `.webp`/`.avif`; `deploy.yml` uploads all of `site/` (no asset allowlist).
- Screenshot assets: `site/assets/screenshots/{profiles,home,library,game-detail,game,store,store-detail,
  settings,power,network,system,account}.png` — actual unedited captures from the ROG Ally running the current
  build (copy stays "no mockups, no renders"; the interactive demo must be labelled as a preview).
- Capture options for a silent tour recording (host-available, no new device work required):
  - Hosted session (S135): `playos-tools/sdk/py/playos_cli/session.py` (`playos session <dir> --launch
    --screenshot FILE [--screenshot-timeout N]`, helper `_capture_screenshot`) runs the real
    compositor/shell/overlay under headless Weston (`/usr/bin/weston` present on this host; verified in
    S137). `--screenshot` is **single-shot per invocation**: it signals the shell with `SIGUSR1`
    (`os.kill(shell.pid, SIGUSR1)`), waits for a new `profiles/*/screenshots/playos-*.png` and exits. For a
    frame sequence, either run repeated sessions (slow, ~1 frame per boot) or keep one session alive and send
    `SIGUSR1` to the shell process from a helper loop (the same mechanism, 1–2 fps is acceptable for a shell
    tour); record the exact approach in the Result. There is no built-in frame recorder.
  - Dev device (if reachable): `playos-devd` screen stream (S44) — CLI is
    `python3 playos-tools/tools/playos-dev/playos_dev.py stream --seconds 25 --fps 10 --out DIR` (not on
    `PATH`; subcommand `stream` takes `--seconds`/`--fps`/`--out`) which saves PNG frames; navigation can be
    driven with the `input` subcommand (`attach`/`destroy`/`button`/`axis`/`key`, S43).
  - Encoding: `ffmpeg` is present with `libx264`, `libvpx-vp9`, `libvpx`, `libaom-av1`, `libwebp` encoders and
    `ffprobe`; produce WebM (VP9) and MP4 (H.264) plus a poster frame. If neither recording path is
    reproducible on the host, park the video task explicitly and ship only the poster/transcript — do not
    fabricate footage.
- **Media-derivative tooling measured on this host (2027-01-01):** Python Pillow 10.2.0 is installed and
  supports WebP (`PIL.features.check('webp') == True`) but **not AVIF** (`avif` unknown); `cwebp`, `avifenc`,
  ImageMagick and `convert` are absent; `ffmpeg` can encode WebP and AVIF (`libaom-av1`) if an AVIF path is
  wanted. The deterministic default is Pillow → WebP at 1920/1280/640 with the PNG originals kept as
  `<picture>` fallback; AVIF is optional and, if skipped, record the reason in the Result (accepted
  fallback below).
- **Lighthouse configs live at `playos-foundation/tools/web/lighthouserc.json`** (mobile, collects `/`) and
  `tools/web/lighthouserc.desktop.json` (desktop, collects `/install.html`); both are run by `web-verify.yml`
  against `python3 serve.py 8080`.
- The site deploys by uploading `site/` (Pages workflow) and is also served by the BFF at `/srv/site`; all
  pages/links use relative paths. CSP does not apply on GitHub Pages; the BFF-served pages don't set a strict
  CSP meta for the foundation site (portal pages do).

### Gotchas that will cost hours

- **Never hijack page scrolling.** Gamepad/keyboard navigation must only act when the user explicitly invokes
  it (gamepad connected + button pressed; keyboard shortcuts outside text inputs). D-pad scrolls section by
  section with `scrollIntoView({behavior: reduced ? 'auto' : 'smooth'})`, but normal wheel/touch scrolling
  must remain untouched. Ignore inputs while focus is in an input/textarea or a dialog is open except for its
  own keys.
- **Gamepad API requires a user gesture/polling loop.** `navigator.getGamepads()` returns nulls until the pad
  connects; poll only while `navigator.getGamepads` exists with a throttled `requestAnimationFrame`/interval
  (e.g. 60–100 ms), handle `gamepadconnected`/`gamepaddisconnected`, and do not run the loop at all under
  `prefers-reduced-motion`? (No — keep navigation; just make scrolling instant.) Gamepad button indices follow
  the W3C mapping (standard: 0 A/South, 1 B/East, 4 LB, 5 RB, 12–15 DPAD) — check `pad.mapping === "standard"`
  and fall back gracefully.
- **Synthetic gamepad tests:** Playwright cannot attach a physical pad; override `navigator.getGamepads` via
  `page.addInitScript` returning a fake pad object with a timestamped button state to exercise the code path.
  Keep the polling logic testable (a pure `handleGamepadState(state, actions)` helper).
- **Keyboard shortcuts must not steal typing** and must not conflict with the carousel's existing arrow keys:
  arrows drive the carousel only when it has focus; global shortcuts should be deliberate (e.g. `g`+section
  keys or numbers) and documented on-screen if used. Do not trap Tab.
- **Reduced motion**: autoplay already stops; add pause/play explicitly; the lightbox transitions and demo
  transitions must be opacity-only/instant under reduced motion; video never autoplays with sound (it is
  muted and `playsinline`, and playback should be user-initiated or muted-autoplay only if the motion spec
  allows — decision: user-initiated play + poster, plus optional muted loop when reduced-motion is off).
- **Image derivatives must be generated, not hand-made:** add a script (`tools/build-media.py` using Pillow —
  the measured host has Pillow 10.2 with WebP support and no AVIF/`cwebp`/`avifenc`/ImageMagick) that emits
  WebP at 1920/1280/640 into `site/assets/screenshots/<name>-{1920,1280,640}.webp` (AVIF is optional via
  `ffmpeg -c:v libaom-av1` if it stays deterministic and small; otherwise ship WebP + PNG and record the
  reason in the Result); commit the outputs; keep the PNG originals as `<picture>` fallback with source order
  (AVIF if present) → WebP → PNG. Document the tooling requirement and keep the script idempotent (`--check`
  re-derives to a temp dir and compares bytes/hashes). Update the HTML width/height attributes for each
  `source`.
- **Page weight:** 12 slides × multiple variants can blow the Lighthouse budgets (S144). Load only the current
  slide image eagerly (`fetchpriority="high"` for the first), the rest `loading="lazy"` + `<link rel="preload">`
  for the next slide only; test the LCP metric. **Budget math:** `resource-summary:image:size` (819200 B)
  sums every image the page fetches on load — the first eager slide, the preloaded next slide and the video
  poster (if rendered without `loading="lazy"`) must fit comfortably together; keep the poster small and
  serve slides as 1920 WebP (PNG fallback only via `<picture>`, not fetched by modern browsers). The
  `script:size` budget (81920 B) counts `site.js` + new `gamepad.js`/`tour.js`/`demo.js` + `auth.js` +
  `config.js` combined — keep the new scripts small (a few KB each).
- **Motion doc + script wiring:** update `docs/web-motion.md` §5 to allow explicit controller-driven section
  scrolling (`scrollIntoView({behavior: reduced ? 'instant' : 'smooth'})`, never wheel/touch hijack) and add
  the tour/lightbox/demo rows to its §6 implementation map. On `index.html`, `config.js?v=4` is in `<head>`,
  the single inline `<script>` (~line 659) runs the clock/carousel before `auth.js?v=4`/`site.js?v=2` at the
  end of body; add `gamepad.js`/`tour.js` with `defer` in `<head>` after `config.js` (or before the inline
  script, in order) and keep `site.js?v=2` present. `web-verify.yml`'s Lighthouse step name/comment should
  mention `/demo.html`; the CI job timeout is 25 minutes.
- **Lightbox accessibility:** dialog role, focus trap, Escape closes, arrow keys navigate, returns focus to the
  trigger, captions used as the dialog label; gamepad buttons work inside it too.
- **The interactive demo must not pretend to be footage.** Mark it clearly "Interactive preview — not device
  footage" with the real screenshots still in the tour; it uses the same tokens (`tokens.css`) and motion
  timings (`web-motion.md`), with `aria-live`/focus handling and a no-JS fallback (screenshots).
- **Demo scope creep:** it is a mock of the shell's visual navigation, not a second UI framework — 3 scenes
  (Home rail, Library grid, Store list) with fake local data, no network calls, no build step, a few hundred
  lines of JS at most.
- **Video formats/bytes:** keep the clip small (1280×720, ~20–30 s, ≤ 3 MB WebM/MP4 combined target, checked in
  the Lighthouse/image budget), provide `poster` (the first frame) and a text transcript for accessibility;
  commit under `site/assets/media/` with a README note on how it was captured.
- **`check-site.sh` / link checks** must cover the new `demo.html`, media files and `<source>` URLs; S144's
  Playwright/axe/Lighthouse suites must include the demo and the upgraded carousel. The S144 gate details that
  decide how `demo.html` lands:
  - `tools/check_site.py` classifies pages: `FULL_PAGES` (10: index, install, developers, publishers, 404,
    privacy, terms, governance, brand, security), `INDEXABLE_PAGES = FULL_PAGES - {"404.html"}` (derived — do
    not edit separately), `AUTH_PAGES` (signin, signup, publish), `TRUST_PAGES` (privacy, terms, governance,
    brand, security). Any page not in `FULL_PAGES` or `AUTH_PAGES` fails as an "unclassified page".
  - **`demo.html` is an indexable public page (locked):** add it to `FULL_PAGES`, which pulls it into the
    derived `INDEXABLE_PAGES` and the `sitemap.xml` expected URL set — `sitemap.xml` gains
    `https://playos.dev/demo.html` (10 URLs). **`robots.txt` is not allow-all today:** it has `Allow: /`
    plus `Disallow: /signin.html`, `/signup.html`, `/publish.html` and the `Sitemap:` line — do **not** add
    `demo.html` to the Disallow list and keep the existing lines. The page must carry the full-page markers:
    exactly one `.skip-link`→`#main`, one `<main id="main" tabindex="-1">`, one `<h1>`, GoatCounter
    (`data-goatcounter="https://playos.goatcounter.com/count"` + `//gc.zgo.at/count.js`),
    **`assets/config.js?v=4` (required on every `site/*.html` by `tools/check-public-auth.sh`)**,
    `assets/site.js?v=2` (+ any new `site/assets/*.js`), the `footer-legal` row linking all 5 `TRUST_PAGES`,
    `lang="en"`, `<meta name="viewport">`, `<meta name="description">`, `<meta name="theme-color">`,
    `<meta name="color-scheme" content="dark">`, `tokens.css?v=1` + `style.css?v=6`, and
    canonical/OG/Twitter metadata (`canonical` and `og:url` = `https://playos.dev/demo.html`, `og:title`,
    `og:description`, `og:type=website`, `og:image`/`twitter:image` = `https://playos.dev/assets/og.png`,
    `twitter:card=summary_large_image`, `twitter:title`, `twitter:description`). JSON-LD Organization+WebSite
    is required only on `index.html`; `demo.html` needs none. `check_site.py` and `sitemap.xml` change in the
    same commit as `demo.html`.
  - **Asset-link coverage in `check_site.py`:** the parser collects `a@href`/`link@href`/`script@src`,
    `img@src`, `source@src`/`source@srcset` (**only the first candidate of a comma-separated srcset is
    checked** — `value.split(",")[0]…`) and `video@poster`; it does not collect `video@src`, `<source
    srcset>` candidates 2..n or `<link rel="preload" imagesrcset>`. Extend it in this sprint to validate
    every `srcset`/`imagesrcset` candidate file exists (needed for the 640/1280/1920 derivative lists), and
    author the tour `<picture>`/`<video>` markup with `<source>` elements (whose `src`/`srcset` are already
    collected) so derivatives and video files are link-checked.
  - `tools/web/tests/helpers.js` `CONTENT_PAGES` (10) drives the Playwright loop: adding `demo.html` there
    auto-includes it in the smoke (page-load), axe and visual suites. Current totals (68 tests after S147):
    smoke 22 tests, a11y 11 tests (axe `.withTags(["wcag2a","wcag2aa","wcag21a","wcag21aa","wcag22aa"])`,
    fail on serious/critical), visual 20 baselines (10 content pages × 1280×900 and 390×844, snapshots under
    `tests/visual.spec.js-snapshots/`), plus S147 `publisher.spec.js` 13 and `bff.spec.js` 2 (skipped unless
    `BFF_URL`). Adding `demo.html` makes smoke 23, a11y 12 and visual 22 baselines, regenerated with
    `npx playwright test --update-snapshots`. Both `a11y.spec.js` and `visual.spec.js` have a `settle(page,
    name)` helper that must await the new interactive/animating demo page before asserting.
  - **Lighthouse (both configs gain `demo.html` in this sprint):** add
    `http://127.0.0.1:8080/demo.html` to the `collect.url` list of `tools/web/lighthouserc.json` (mobile;
    alongside `/`) **and** `tools/web/lighthouserc.desktop.json` (desktop; alongside `/install.html`), so
    `web-verify.yml` runs four URLs with the S144 budgets (perf≥0.85 / a11y≥0.95 / best-practices≥0.90 /
    seo≥0.90, LCP≤2000 ms, CLS≤0.05, TBT≤200 ms, script≤81920 B, stylesheet≤51200 B, image≤819200 B; external
    hosts blocked via `blockedUrlPatterns`, `skipAudits: ["is-on-https"]`, `chromeFlags: ["--no-sandbox"]`).
    The tour lives on `index.html` (covered). Record the measured demo values in the Result; adjust a budget
    only with recorded evidence.
- **Asset version bumps:** the stylesheet/script tags are versioned and pinned, and `check_site.py` hard-codes
  the exact strings `assets/tokens.css?v=1` (line 229), `assets/style.css?v=5` (line 231) and
  `assets/site.js?v=2` (line 244). The tour/lightbox/demo styles change `style.css`, so bump `style.css?v=5`
  → `?v=6` across all 13 Foundation `site/*.html` pages and update `check_site.py` line 231 in the same
  commit. **`style.css?v=5` is also asserted by `playos-cloud`**: the inline `/activate` template
  (`internal/web/server.go` ~line 506, `/assets/style.css?v=5`) and `internal/web/theme_tokens_test.go`
  (~lines 140 and 147, which currently forbids `style.css?v=4`) must be updated with the bump (or keep the
  cloud page on the served Foundation file and assert `?v=6`) and `go test ./internal/web/...` re-run. If the
  shared input helper goes into `site.js` rather than the new `gamepad.js`/`tour.js`/`demo.js` files, bump
  `site.js?v=2` → `?v=3` and update `check_site.py` line 244. Keep `tokens.css?v=1` unless tokens change
  (then also update `tools/check-web-tokens.sh`'s SHA-256 pin). New `site/assets/*.js` files are versioned
  (`?v=1`) per the existing convention; both `check-site.sh` and `check-public-auth.sh` already run
  `node --check` on every `site/assets/*.js` and `check_site.py` verifies that referenced assets exist — bump
  their version when a file changes.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 148 — Controller Navigation, Interactive Demo and Media Tour.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-148.md — the complete, agent-ready
spec. Also read playos-foundation/site/index.html (hero hints, carousel + script),
playos-foundation/site/assets/{style.css,tokens.css}, playos-foundation/docs/web-motion.md, and
playos-foundation/docs/web-experience-propositions.md (§4.1 A4/A6/A7).

WORK ISOLATED: implement in playos-foundation (site pages/scripts/styles/assets, tools, docs);
playos-cloud only if style.css is bumped (update /activate + theme_tokens_test.go). Task S148-T7
(close-out) is coordinator-owned.

DELIVERABLE: real Gamepad API navigation on the landing page (DOM-order section jumps, carousel and
lightbox control, A/B actions wired to the existing hints → #today / GitHub, controller-connected status;
no global keyboard hijack — keyboard parity via real focusable controls and demo keys); upgraded screenshot
tour (captions, pause/play, lightbox with thumbnails and keyboard/gamepad/focus trap, responsive WebP+PNG
picture sources — AVIF optional — first eager/next preloaded, content-visibility, check_site.py all-srcset
validation); a committed 20–30 s silent tour video with poster and transcript captured from the real PlayOS
session (or parked honestly if capture is not reproducible); and demo.html — a dependency-free interactive
OpenXMB preview (Home/Library/Store) driven by keyboard/gamepad using shared tokens and motion timings,
labelled as a preview, carrying config.js?v=4 + site.js?v=2 + the full-page metadata. Playwright (synthetic
gamepad + keyboard), axe and Lighthouse budgets stay green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C playos-foundation
log --oneline -3, then read index.html's carousel/hero code and the S141/S143/S144 additions. Commit per
task. Run the site checks, node --check, Playwright/axe and the media/image budget checks before finishing.
```

---

## Decisions locked

1. **Gamepad + keyboard navigation is progressive enhancement.** Poll `navigator.getGamepads()` at a bounded
   interval only when the API exists; on `standard` mapping use A(0)=activate, B(1)=top/back, LB/RB(4/5)=
   carousel previous/next, D-pad(12–15)=section up/down in DOM order (`#what` → `#today` → `#shipped` →
   `#screenshots` → `#spotlight` → `#coming` → `#publishers` → `#developers`) and carousel left/right inside
   the lightbox; hide the controller indicator when no pad is connected.
   **Keyboard contract (locked):** the landing page adds **no global keyboard shortcuts** (no scroll
   hijacking, typing untouched); keyboard parity comes from real focusable controls — the hero action
   buttons/links (`Tab` + `Enter`), the carousel prev/next/pause buttons and dots (existing `ArrowLeft`/
   `ArrowRight` when the carousel region has focus, plus `Escape` to close the lightbox and arrows inside
   it), and the skip-to-content link (S144). The `demo.html` preview is a game surface and has a full
   keyboard model: Arrow keys (and `H`/`J`/`K`/`L` optional) move focus, `Enter`/`Space` = A (accept),
   `Escape`/`Backspace` = B (back), `Tab` still leaves the surface. Gamepad `A`/`B` map to the same actions
   as the focused keyboard controls on the landing page.
2. **The hero hints become real:** `A` jumps to *What players get today* (`#today`, the existing "For
   players" action) and `B` opens `https://github.com/PlayOS-Foundation` in a new tab with
   `rel="noopener"` (the existing GitHub link target), updating the hint labels to match; a small
   "controller connected" state appears in the decorative status bar while a pad is present. Hints remain
   visible as instructions with `aria-hidden` decorative elements and proper visible button/keyboard
   equivalents for accessibility.
3. **Tour upgrade:** every slide gets a specific caption (from its alt/short description) and a visible
   counter; explicit pause/play button; autoplay remains 5 s and disabled under reduced motion or when the
   user paused; lightbox overlay with previous/next, thumbnails, caption, Escape/arrow keys, focus trap and
   focus return; `<picture>` with WebP + PNG fallback at 1920/1280/640 (AVIF optional if the derivative script
   can produce it deterministically — measured host has no AVIF encoder in Pillow; see decision 4) — use
   `<source type="image/webp" srcset=…>` + `<img src="…-1920.png">`; lazy loading for non-first slides,
   preload for the next slide, explicit aspect-ratio boxes (zero CLS); `content-visibility: auto` on
   below-the-fold sections.
4. **Media derivatives are generated and committed** by a documented script in `playos-foundation/tools/`
   (tool availability checked; fall back to WebP-only or PNG-only with the reason recorded in the Result);
   outputs live in `site/assets/screenshots/` alongside the PNG originals.
5. **Tour video:** one 20–30 s silent loop (boot/shell → Home → launch a game → overlay/return) at 1280×720
   with a poster frame, a WebM (VP9) and an MP4 (H.264) asset and a text transcript; `muted playsinline
   preload="none"` with a play button (no autoplay with sound, no autoplay under reduced motion); committed
   under `site/assets/media/` with a capture note. Capture method, in order: (a) a reachable dev Ally with
   `playos-dev stream --seconds 25 --fps 10 --out DIR` (S44; `playos-dev input` drives navigation, S43); (b)
   the host `playos session` under headless Weston (S135/S137) with periodic `SIGUSR1` screenshots (1–2 fps
   is acceptable for the shell tour); (c) if neither can be reproduced on the host, park this task explicitly
   with the poster + transcript only and record the reason in the Result. Encode with `ffmpeg` (check
   availability; document the exact commands).
6. **Interactive demo page `site/demo.html`:** a dependency-free JS mock of the shell's Home rail, Library grid
   and Store list, navigable with arrows/Enter/Esc and a gamepad (same input helper as the landing page),
   using `tokens.css` variables and the motion timings from `web-motion.md`; labelled "Interactive preview —
   not device footage"; no network calls; a no-JS fallback showing screenshots and a link to the tour; linked
   from the hero ("Try the interface") and the screenshots section. `demo.html` is an **indexable** public
   page (FULL/INDEXABLE page class, sitemap entry, canonical/OG/Twitter metadata, GoatCounter, footer-legal
   row, skip link) and is measured by Lighthouse at mobile and desktop via both S144 configs.
7. **No visual redesign of existing sections** beyond the tour/demo additions; all new assets count against
   the S144 Lighthouse/image budgets (adjust only with recorded evidence).
8. **Accessibility:** carousel/lightbox/demo are keyboard operable, have landmarks and labels, respect
   reduced motion, and keep axe at 0 serious/critical.

---

## Design

### Input helper (shared by landing page + demo)

```js
// Pure state handling: poll gamepads; emit discrete actions on edge transitions.
// actions: up/down/left/right/accept/back/prev/next
function readGamepad() { /* navigator.getGamepads(), standard mapping, debounce repeat */ }
function onGamepadAction(cb) { /* interval poll + edge detection + disconnect handling */ }
```

- Poll interval 80 ms; edge detection (press transition only, no auto-repeat except held D-pad with 300 ms
  initial + 120 ms repeat in the demo grid).
- Ignore input when `document.activeElement` is a text field or an open dialog consumes it.
- Feature-detect `navigator.getGamepads`; expose actions via event listeners so Playwright can test with a
  stub.
- Expose the pure mapping helper (`handleGamepadState(state, actions)` / `readGamepad(state)`) so tests and
  both pages share the same edge detection; connection state drives the `.statusbar` indicator
  (`gamepadconnected`/`gamepaddisconnected` + periodic poll when `getGamepads()` is non-empty).

### Input model (locked)

| Action | Gamepad (`mapping === "standard"`) | Landing page (keyboard) | Demo (keyboard) |
|---|---|---|---|
| accept / activate | A (button 0) | `Enter`/`Space` on the focused real control | `Enter`/`Space` |
| back / close | B (button 1) | `Escape` closes lightbox | `Escape`/`Backspace` |
| next / prev section | D-pad down (13) / up (12) | normal page scroll / focus (no global keys) | n/a |
| next / prev slide | LB (4) / RB (5); D-pad right (15) / left (14) in the lightbox | `ArrowRight`/`ArrowLeft` when carousel or lightbox has focus | n/a |
| focus move | D-pad (12–15) | `Tab` | Arrow keys + optional `H`/`J`/`K`/`L` |
| pause/play carousel | n/a (use the focusable button with A) | focus the pause/play button | n/a |

No action fires while focus is in an `input`/`textarea`/`select`; `Tab` is never trapped on the landing
page; the lightbox traps focus only while open and restores it to its trigger on close.

### Tour DOM sketch

```html
<figure class="tour-slide">
  <picture>
    <source type="image/avif" srcset="…-640.avif 640w, …-1280.avif 1280w, …-1920.avif 1920w" sizes="(max-width:820px) 100vw, 960px">
    <source type="image/webp" srcset="…">
    <img src="…-1920.png" alt="…" width="1920" height="1080" loading="lazy" decoding="async">
  </picture>
  <figcaption>Slide 2 · PlayOS Home — Store, games and Game Library on one controller-first shelf</figcaption>
</figure>
```

Controls: prev/next, pause/play, dots, counter; lightbox dialog with thumbnails and caption.

### Demo scenes

- **Home**: vertical category rail (Games, Store, Media, Settings…) + horizontal shelves; focus ring + selected
  card scaling per motion spec; A opens the highlighted card, B returns to the rail.
- **Library**: grid of sample titles with cover tiles; grid navigation with D-pad; Enter/A selects; Esc/B back.
- **Store**: list rows with icon/name/size/status; select shows a side detail panel.
- A persistent status bar mirrors the real shell (time from the page clock, profile badge) and a caption
  strip tells the user what input did ("D-pad ←/→: switch category · A: select · B: back").

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | `site/index.html` (hero hints/statusbar, tour markup), new external `site/assets/gamepad.js` (shared input helper), `site/assets/tour.js` (tour/lightbox), `site/assets/demo.js` + `site/demo.html`; `site/assets/style.css` (tour/lightbox/demo styles via tokens; bump `?v=5`→`?v=6` in all 13 pages); `site/assets/screenshots/*` WebP derivatives (`-{1920,1280,640}.webp`); `site/assets/media/*` video+poster+transcript; `tools/build-media.py` (+`--check`), `tools/capture-tour.sh` + `site/assets/media/README.md`; `tools/check_site.py` (`demo.html` in `FULL_PAGES`, all-`srcset` validation, `style.css?v=6` pin) + `site/sitemap.xml`; `tools/web/` Playwright gamepad/keyboard tests (`CONTENT_PAGES`+1, new spec) + axe/Lighthouse configs/updates; `docs/web-motion.md` (§5 controller scroll rule, §6 rows); `README.md` checks list; `.github/workflows/web-verify.yml` Lighthouse step name |
| `playos-cloud` | only if `style.css` is bumped: `/activate` template `internal/web/server.go` (~line 506) and `theme_tokens_test.go` (~lines 139–148) moved to `style.css?v=6` (run `go test ./internal/web/...`) |
| `playos-spec` | Sprint 148 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

Read-only used: `playos-tools` (`playos session` for capture), `playos-refdistro` (devd stream, optional).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S148-T1 | Shared gamepad/keyboard input helper (`gamepad.js`, pure edge-detection helper) + landing page wiring (DOM-order section jumps, carousel/lightbox actions, hero A/B hints → `#today`/GitHub, connected indicator) (A7) | `playos-foundation` | done |
| S148-T2 | Tour upgrade: captions, counter, pause/play, lightbox with thumbnails/focus trap/focus restore, `<picture>` WebP+PNG sources (AVIF optional), first eager/next preloaded, `content-visibility`, `check_site.py` all-`srcset` validation, `docs/web-motion.md` §5/§6 (A4) | `playos-foundation` | done |
| S148-T3 | Media generator script (`tools/build-media.py` + `--check`) + committed WebP derivatives at 1920/1280/640 (A4) | `playos-foundation` | done |
| S148-T4 | Silent tour video capture + `ffmpeg` encode (WebM VP9 + MP4 H.264, 1280×720, 20–30 s) + poster + transcript + capture note (park honestly if capture unavailable) (A4) | `playos-foundation` | done |
| S148-T5 | `demo.html` interactive OpenXMB preview (Home/Library/Store) driven by keyboard/gamepad with tokens/motion, labelled as preview (A6); indexable page metadata incl. `config.js?v=4`/`site.js?v=2`, `check_site.py` `FULL_PAGES` + `sitemap.xml` entry (10 URLs), GoatCounter, footer-legal and skip link, linked from hero/screenshots | `playos-foundation` | done |
| S148-T6 | Playwright (synthetic gamepad/keyboard, `CONTENT_PAGES` +1 → smoke 23 / a11y 12 / visual 22 baselines, reduced motion) + axe + Lighthouse (`lighthouserc.json` + `lighthouserc.desktop.json` both include `/demo.html`, 4 URLs, measured values recorded) for tour/demo (A4/A6/A7) | `playos-foundation` | done |
| S148-T7 | Close-out: Result write-up (`style.css?v=6` + cloud pin if bumped), roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Gamepad (synthetic standard-mapped pad via Playwright `addInitScript`): D-pad steps through the sections
   in DOM order, A activates the focused control, B opens the GitHub URL (or closes the lightbox), LB/RB and
   D-pad left/right drive the carousel/lightbox, the connected indicator appears while a pad is present and
   disappears on disconnect. Keyboard: landing page has no global key capture and normal scrolling/typing
   is untouched; hero/tour controls work via focus + `Enter`/`Space`, the carousel responds to
   `ArrowLeft`/`ArrowRight` when focused, the lightbox closes on `Escape`/B with focus returning to its
   trigger. No input is captured while focus is in an input/textarea.
2. The screenshot tour has per-slide captions/alt, a counter, pause/play control, lightbox with thumbnails,
   keyboard/gamepad navigation, focus trap and focus restore; `<picture>` serves WebP + PNG fallback at
   640/1280/1920 (AVIF optional); first slide is eager/`fetchpriority="high"`, others lazy, next slide
   preloaded; zero layout shift boxes.
3. A silent tour video (WebM+MP4, 1280×720, 20–30 s, poster, transcript, ≤ 3 MB combined target) is present
   and playable with `controls`/`poster`, no autoplay with sound; or the task is parked in the Result with
   poster+transcript and an explicit reason (capture tooling unavailable).
4. `site/demo.html` loads with no network calls, is labelled "Interactive preview — not device footage", is
   operable with keyboard (arrows/Enter/Esc) and gamepad across Home/Library/Store, uses `tokens.css` values
   and motion timings from `web-motion.md`, shows a no-JS fallback, and is linked from the landing page.
5. Reduced-motion emulation: no autoplay, instant scrolling/navigation (`scrollIntoView` `auto`), no
   non-essential transitions in tour or demo.
6. axe serious/critical = 0 on landing + demo; both Lighthouse configs include `/demo.html` (4 URLs total)
   and every budget from S144 stays green (measured values recorded in the Result; any budget change needs
   recorded evidence); `tools/build-media.py --check` is idempotent and documented; `check_site.py`
   validates every `srcset` candidate and the new `demo.html` page-class/sitemap/metadata/GitHub-URL checks;
   `check-site.sh`, `check-public-auth.sh` (incl. `demo.html` loading `config.js` and `node --check` of the
   new scripts), `links.py` and the Playwright suites pass in CI.
7. Result section filled (`style.css?v=6` and cloud `/activate` pin if bumped); roadmap/STATUS updated.

---

## Test Strategy

- **Playwright (host):** from `playos-foundation/tools/web`, `PORT=8080 npx playwright test` (locally use a
  free port like `PORT=8090` if 8080 is busy — the webServer honours `PORT`; LHCI configs pin 8080 so run
  those on a free 8080). Suite: synthetic Gamepad API stub (`page.addInitScript`) + keyboard for landing
  page/lightbox/demo; `CONTENT_PAGES` +1 (auto smoke/axe/visual); visual baselines for tour (slide/lightbox)
  and demo scenes via `npx playwright test tests/visual.spec.js --update-snapshots`; reduced-motion
  emulation; existing S147 `publisher.spec.js` stays green.
- **Static checks:** `bash tools/check-site.sh` (runs `gen-site-data.py --check`, `check_site.py` incl. the
  all-`srcset` validation and `demo.html` class/sitemap/meta, `node --check` on every `site/assets/*.js`),
  `bash tools/check-public-auth.sh` (pages loop now includes `demo.html`), `bash tools/check-web-tokens.sh`,
  `python3 tools/build-fonts.py --check`, `python3 tools/web/links.py` (globs `site/*.html`, includes
  `demo.html`), `python3 tools/build-media.py --check`.
- **Lighthouse budgets:** from `tools/web` with `python3 serve.py 8080 &` and
  `export CHROME_PATH="$(node -e 'console.log(require("playwright").chromium.executablePath())')"`:
  `npx lhci autorun --config=lighthouserc.json` (mobile `/` + `/demo.html`) and
  `npx lhci autorun --config=lighthouserc.desktop.json` (desktop `/install.html` + `/demo.html`); mirrors
  `.github/workflows/web-verify.yml`. Record measured scores/metrics in the Result.
- **Media pipeline:** run `tools/build-media.py --check` (verify committed derivatives match sources/hash) and
  confirm the video poster/transcript present.
- **Capture verification:** the recording script (or documented steps) runs against `playos session` under
  headless Weston (or `playos-dev stream` when a dev device is reachable); record the tool versions and
  exact command in the Result (or the parked reason).
- **On device (ROG Ally):** none required; if the device stream is used for capture, note it, but the sprint's
  acceptance does not depend on hardware.

---

## Risks

| Risk | Mitigation |
|---|---|
| Input loop interferes with normal browsing/scrolling | edge-triggered actions only, ignore inputs while typing/dialog, no scroll prevention outside explicit actions; tests for scroll untouched |
| Media size blows the performance budget | generated variants + lazy loading + preload-next only; budgets enforced in CI; measure LCP/weight |
| Video capture not reproducible on the host | documented capture path via `playos session`; explicit honest park with poster/transcript if it fails |
| Demo grows into a maintenance burden/duplicate UI | strict 3-scene scope, no network, tokens/motion shared, small JS, clear "preview" label |
| Gamepad API support matrix (Firefox/Safari differ) | feature detection, `pad.mapping === "standard"` check, keyboard parity for every action |
| Accessibility regressions in the carousel/lightbox | axe + focus-trap tests + manual keyboard/reduced-motion passes recorded |

---

## Result (2027-01-01)

All seven tasks are implemented; no OS/kernel/ABI/image change, the signed `catalog-v1` is untouched.

### Delivered

- **Input helper + landing wiring (T1):** new `site/assets/gamepad.js` exposes
  `window.PlayOSGamepad` (`create`, `available`, `isEditable`, `readButtons`, `diffActions`): 80 ms
  poll of `navigator.getGamepads()` (feature-detected; no loop without the API), W3C `standard`
  mapping only (accept 0, back 1, LB 4, RB 5, D-pad 12–15), press-edge detection with optional
  held-repeat (300 ms initial + 120 ms interval), connection/disconnect callbacks (+
  `html.gamepad-connected`) and an editable-field guard (`input`/`textarea`/`select`/
  `contenteditable`). `site/assets/tour.js` wires the landing page: D-pad steps DOM-order sections
  (`#what → #today → #shipped → #screenshots → #spotlight → #coming → #publishers →
  #developers`) via `scrollIntoView({behavior: reduced ? "auto" : "smooth", block: "start"})`;
  A activates the focused control or falls back to the hero action (`#today`); B opens
  `https://github.com/PlayOS-Foundation` (`window.open(..., "_blank", "noopener")`) or closes the
  lightbox; LB/RB and D-pad left/right drive the carousel (and the lightbox while open); the
  statusbar gains a hidden `[data-gamepad-status]` "Controller" indicator toggled on connection.
  Keyboard contract: no global key capture on the landing page — keyboard parity comes from real
  focusable controls, carousel arrows when focused, and lightbox `ArrowLeft`/`ArrowRight`/`Escape`
  (focus restored to the trigger).
- **Tour upgrade (T2):** all 12 slides are `<picture>` with a WebP `source` at 640/1280/1920 w +
  the PNG fallback, `sizes`, `data-name`/`data-caption`; first slide `loading="eager"
  fetchpriority="high"`, others `loading="lazy" decoding="async"`. Controls: pause/play toggle
  (`aria-pressed`, disabled under reduced motion with an explanatory label), counter, "Full size"
  trigger, per-slide caption, dots, existing device caption. `tour.js` moves the carousel out of
  the inline script (clock IIFE stays), preserves 5 s autoplay with hover/focus pause + reduced-
  motion off, user pause, swipe, `IntersectionObserver`, and adds a `#tour-preload` `<link
  rel="preload" as="image">` (`imagesrcset`/`imagesizes`) for the next slide. Lightbox
  `#tour-lightbox` (`role="dialog"`, `aria-modal`, `aria-labelledby`): current picture/caption/
  counter, previous/next, 12 lazily-built 640 w thumbnails (`aria-current`), focus trap (Tab and
  Shift+Tab wrap, verified by Playwright), `Escape`/arrows, body scroll lock (`.lightbox-open`),
  focus restore to the opener. `content-visibility: auto` + `contain-intrinsic-size` on
  `#spotlight`/`#coming`/`#publishers`/`#developers`. `style.css?v=6` (all 14 pages,
  `check_site.py` pin, `playos-cloud` `/activate` template + `theme_tokens_test.go` updated to
  expect v6 and reject v4/v5); `tools/check_site.py` now validates **every** `srcset`/
  `imagesrcset` candidate and `video@src`; `docs/web-motion.md` §5 (explicit controller section
  scroll allowed, reduced motion instant) and §6 rows updated.
- **Media derivatives (T3):** `tools/build-media.py` (Pillow; `--all` regenerates, `--check`
  validates the manifest without re-encoding) emits 36 WebP files (`-640/-1280/-1920`, quality 82,
  method 6) + `site/assets/screenshots/derivatives.json` (source/derivative sha256, bytes,
  dimensions). Total 966,728 B; largest 1920 variant 118,522 B; first slide 20,948 B. **AVIF
  skipped** — Pillow 10.2 has no AVIF encoder and `cwebp`/`avifenc`/ImageMagick are absent on the
  host; WebP + PNG fallback shipped per the accepted fallback.
- **Tour video (T4):** `tools/capture-tour.sh` captures from the real PlayOS host session under
  headless Weston (Sprint 135/137) using the shell `SIGUSR1` screencopy path at ~1.7 fps, encodes
  at 2 fps with `ffmpeg` and wipes `run/` between sessions (a stale `run/compositor-ready` marker
  makes the session launch the shell before the compositor socket exists). **Capture resolution
  bug found and fixed:** the nested Wayland session output was never configured (it stayed at
  wlroots' 1280×720 default while the shell draws a fixed 1920×1080 surface), so the first clips
  were a top-left crop with the shell UI off-centre. `playos-compositor` now configures the nested
  `wayland` output to at least the shell's 1920×1080 logical surface (`WLR_WL_OUTPUTS=name:WxH`
  from `playos session --size` is honoured above that, clamped at 1920×1080; refresh 0 for the
  nested backend; logical size recorded so games also fill the output). The clip is captured at
  1920×1080 and downscaled to 1280×720. Committed `site/assets/media/tour.webm` (VP9, 234,103 B),
  `tour.mp4` (H.264, 466,615 B), `tour-poster.webp` (46,442 B), `tour-captions.vtt`,
  `tour-transcript.txt`, `README.md`: **21.0 s** (1.5 s boot splash → 1.5 s profile picker → 18 s
  SDK Reference 1.0.3 gameplay), 1280×720, silent, combined video 700,718 B (≤ 3 MB). Landing page
  gains a `<video controls muted playsinline preload="none" poster=…>` block with WebM + MP4
  `<source>` and a default captions `<track>` inside the `#screenshots` section + transcript link.
  Capture limits recorded in `README.md`: the host session has no controller/keyboard forwarding
  and `/dev/uinput` is root-only, so interactive navigation and the in-game overlay cannot be
  scripted; `/dev/input` has no gamepad (the sample readout shows `controller: none`).
- **Interactive preview (T5):** new `site/demo.html` (indexable `FULL_PAGES` page: canonical/OG/
  Twitter, `viewport`/`description`/`theme-color`/`color-scheme`, GoatCounter, `config.js?v=4`,
  `gamepad.js?v=1` + `demo.js?v=1` defer, `site.js?v=2`, `auth.js?v=4`, skip link, `footer-legal`,
  both font preloads, `h1`, "Interactive preview — not device footage" label, controls help, no-JS
  fallback with a screenshot + tour link) + `site/assets/demo.js` (Home rail + shelves / Library
  grid / Store list + detail, data-in-DOM buttons with roving tabindex and `.is-focused`, arrows +
  `H/J/K/L`, `Enter`/`Space`, `Escape`/`Backspace`, gamepad with repeat, statusbar clock + pad
  indicator, `role="status"` caption; exposes `window.PlayOSDemo.getState/setState`; no network).
  `site/sitemap.xml` gains `https://playos.dev/demo.html` (10 URLs); `robots.txt` unchanged.
  Linked from the hero CTA ("Try the interface") and the screenshots section.
- **Tests + tooling (T6):** `tools/web/tests/helpers.js` `CONTENT_PAGES` + `demo.html`;
  `a11y.spec.js`/`visual.spec.js` `settle` handles `demo.html`; new
  `tools/web/tests/interaction.spec.js` (7 tests: synthetic Gamepad API via `addInitScript` —
  connect/disconnect indicator, D-pad section jump, hero A/B, LB/RB carousel, editable-field
  guard; carousel controls/captions/picture sources/preload/lightbox thumbnails/focus trap/focus
  restore/Escape/gamepad-in-lightbox; demo links; demo keyboard scenes + no-network check + axe on
  the store scene; demo gamepad; no-JS fallback; reduced motion no autoplay + disabled toggle).
  Visual baselines refreshed (22: index desktop/mobile updated for the new hero/tour, demo
  desktop/mobile added). LHCI configs include `/demo.html` in both mobile and desktop;
  `web-verify.yml` installs Pillow, runs `tools/build-media.py --check`, and renames the Lighthouse
  step. README updated. Heading-order audit fixed by adding an `h3` in the "Next" section and the
  body font preload added to `demo.html` (mobile CLS 0.068 → 0.038).
- **Close-out (T7):** this Result, `roadmap.md`, `playos-memorymap/STATUS.md`.

### Verification evidence

| Check | Result |
|---|---|
| `bash tools/check-site.sh` | 14 pages OK (incl. `demo.html` class/metadata/sitemap/srcset; all `site/assets/*.js` syntax) |
| `bash tools/check-public-auth.sh`, `bash tools/check-web-tokens.sh`, `python3 tools/build-fonts.py --check` | pass |
| `python3 tools/build-media.py --check` | `media derivatives OK: 12 sources, 36 files, 966728 bytes` |
| `python3 tools/web/links.py` | `external links OK (27 checked)` |
| Playwright (`PORT=8090 npx playwright test`) | **77 passed, 2 skipped (79)** = smoke 23 + a11y 12 (axe 0 serious/critical incl. demo) + visual 22 baselines + interaction 7 + publisher 13 + bff 2 skipped |
| LHCI mobile (`lighthouserc.json`, temp copy on :8090) | `/` perf 1.00 a11y 1.00 bp 1.00 seo 1.00, LCP 1502 ms, CLS 0.0010, TBT 0 ms, script 43,422 B, css 48,320 B, img 53,914 B; `/demo.html` 1.00/1.00/1.00/1.00, LCP 1202 ms, CLS 0.0378, TBT 0 ms, script 40,994 B, css 48,320 B, img 13,674 B |
| LHCI desktop (`lighthouserc.desktop.json`, temp copy on :8090) | `/install.html` 1.00/0.98/1.00/1.00, LCP 365 ms, CLS 0.0029, TBT 0 ms, script 19,224 B; `/demo.html` 1.00/1.00/1.00/1.00, LCP 325 ms, CLS 0.0029, TBT 0 ms, script 40,994 B |
| `playos-cloud`: `go test ./internal/web/...` | pass (activate template asserts `style.css?v=6`, rejects v4/v5) |
| `ffprobe` tour files | duration 21.0 s both; WebM 234,103 B, MP4 466,615 B, poster 46,442 B |
| `playos-compositor` host build + `ctest` | builds; 3/3 pass (`gpu-select`, `perf-stats`, `paths`) |
| `playos-spec`: `bash tools/check-sprints.sh`, `mdbook build` | 164/0; builds (2 pre-existing warnings) |

### Decisions taken

- **AVIF skipped** (measured host: Pillow 10.2 WebP only, no `cwebp`/`avifenc`/ImageMagick);
  WebP + PNG fallback shipped per decision 4, reason recorded.
- **Tour clip scope:** boot splash → profile picker → SDK Reference gameplay, because the host
  session has no input forwarding (`desktop-session.md`) and `/dev/uinput` is root-only; the clip
  is silent (no session audio device) and captured at ~1.7 fps / encoded at 2 fps. No frames were
  fabricated; transcript, captions and README state the limits.
- **Nested session output fix (playos-compositor):** nested `wayland` outputs were left at the
  wlroots default 1280×720 while the shell renders a fixed 1920×1080 surface → the shell UI was
  cropped/off-centre in every nested session screenshot. The compositor now configures the nested
  output to ≥1920×1080 (honouring `WLR_WL_OUTPUTS=name:WxH` above that, refresh 0, logical size
  recorded for client sizing); host compositor tests 3/3 and the recaptured clip shows the shell
  centred and the game full-screen.
- **Input mapping:** landing A = activate focused control else `#today`; B = GitHub (or close
  lightbox); LB/RB and D-pad left/right = carousel/lightbox prev/next; D-pad up/down = sections;
  lightbox A = activate focused control. No global keyboard shortcuts on the landing page; `demo.html`
  has the full keyboard model (arrows + HJKL, Enter/Space, Escape/Backspace).
- **CAPTURE SCRIPT BUG fixed in tooling:** wipe `$PLAYOS_SESSION_ROOT/run` before each session run
  (stale `compositor-ready` races shell startup); process matching uses full paths because Linux
  `comm` truncates at 15 chars (`playos-compositor` never matches `pgrep -x`).
- **`style.css?v=6`** bumped across all 14 Foundation pages, `check_site.py`, and the `playos-cloud`
  `/activate` template + `theme_tokens_test.go`; new scripts versioned `gamepad.js?v=1`,
  `tour.js?v=1`, `demo.js?v=1`.
- **`demo.html` loads `config.js?v=4`** (required by `check-public-auth.sh` for every page) and both
  font preloads; `check_site.py` validates every `srcset`/`imagesrcset` candidate and `video@src`.

### Remaining / parked

- Full interactive tour capture (controller-driven navigation + in-game overlay) needs a device
  with `playos-dev stream` + `playos-dev input` or a controller in `/dev/input` on the host; the
  committed clip covers boot → picker → launched sample.
- AVIF derivatives remain optional (would need an AVIF encoder in the build image).
- Local LHCI used temp config copies on port 8090 because this host's port 8080 is occupied by the
  local `playos-web` service; the committed configs still pin 8080 for CI.
- Live GitHub Pages deployment happens from the Pages workflow on push (not executed in this
  sprint session).
- S149 (community store identity/featured/offline/stats) is the next Lane R sprint.
