# Sprint 148 — Controller Navigation, Interactive Demo and Media Tour

**Goal:** Make the marketing site feel like the console it sells: wire real keyboard and gamepad navigation
into the landing page, upgrade the Ally screenshot tour into a full lightbox/media experience with responsive
images and a short silent screen recording, and add an interactive OpenXMB preview page a prospect can drive
with a controller in the browser.

**Primary outcome:** On `playos.dev` a connected gamepad (and keyboard) navigates sections, the screenshot
carousel and its lightbox, with the existing `A`/`B` hints becoming real actions and a controller-connected
indicator; the screenshot tour has per-slide captions, pause/play, lightbox with keyboard/gamepad and
thumbnails, responsive AVIF/WebP derivatives and a committed 20–30 s silent tour video with poster and
transcript; a new `demo.html` renders a dependency-free interactive preview of the shell's Home/Library/Store
scenes driven by keyboard/gamepad using the shared tokens and motion timings — all verified with Playwright
(synthetic gamepad), axe and Lighthouse budgets.

**Status:** 🟡 Specified (2027-01-01) — implementation not started. Realigned 2027-01-01 after S144 landed (page classes/`check_site.py`, `site.js` external script, sitemap/robots/metadata coupling, and the Playwright/axe/Lighthouse wiring + budgets updated to the current tree).

**Sequencing:** Phase 2/3 of the public web experience track (`playos-foundation/docs/web-experience-propositions.md`
§4.1 A4, A6, A7; §4.5 E3). Depends on [Sprint 141](Sprint-141.md) (pages/asset pipeline) and
[Sprint 143](Sprint-143.md) (tokens/motion) and [Sprint 144](Sprint-144.md) (Playwright/axe/Lighthouse
gates); independent of the marketplace sprints. Touches `playos-foundation` (primary), `playos-spec` (Result),
`playos-memorymap`. Uses existing PlayOS tools read-only for capture (`playos-tools` `playos session`,
`playos-refdistro` devd stream) but changes no other repository. No OS/kernel/ABI/image change.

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

- `index.html` hero has decorative `.gamepad-hints` (`A For players`, `B GitHub`, `aria-hidden="true"`) and a
  device-style `.statusbar` (Game Mode, controller icon + `P1`, live clock every 30 s). The screenshot section
  is a 12-slide carousel (`#screenshot-carousel`) with prev/next buttons, dots, 5 s autoplay, pause on
  mouseenter/focusin, pointer swipe, keyboard ArrowLeft/ArrowRight, and `IntersectionObserver` start/stop.
  Each slide is a 1920×1080 PNG with `width`/`height` and alt text; there is no per-slide caption, no lightbox,
  no pause control, no responsive image variants and no video. There is already a static whole-carousel
  `.carousel-caption` (`index.html:413`, "Captured on the ASUS ROG Ally (2023) · 1920 × 1080") — do not
  duplicate it when adding per-slide captions. All 12 slide `<img>`s are currently `loading="lazy"` (including
  the first); the acceptance target "first eager, rest lazy, next preloaded" is a change to make, not the
  current behavior.
- Motion today: `.reveal` IntersectionObserver toggles (opacity/translate 0.55 s), carousel `transform`
  0.55 s `cubic-bezier(0.22,0.61,0.36,1)`, `prefers-reduced-motion` globally collapses animations. S143 adds
  `tokens.css` with motion durations/easing and `docs/web-motion.md`.
- No Gamepad API code exists anywhere in `site/`. External scripts today (all `?v=`-versioned):
  `config.js?v=4` on every page; `auth.js?v=4` on every page except `signin.html`/`signup.html`; `site.js?v=2` on all 10 full pages (including `404.html`);
  `auth-redirect.js?v=1` on `signin.html`/`signup.html`; `publisher.js?v=1` on `publish.html`. The carousel,
  hero terminal and clock scripts remain inline in `index.html`.
- Screenshot assets: `site/assets/screenshots/{profiles,home,library,game-detail,game,store,store-detail,
  settings,power,network,system,account}.png` — actual unedited captures from the ROG Ally running the current
  build (copy stays "no mockups, no renders"; the interactive demo must be labelled as a preview).
- Capture options for a silent tour recording (host-available, no new device work required):
  - Hosted session (S135): `playos-tools/sdk/py/playos_cli/session.py` (`playos session <dir> --launch
    --screenshot FILE`) runs the real compositor/shell/overlay under headless Weston 13.0.0 (verified in S137)
    and can take screenshots via shell `SIGUSR1`; there is no built-in frame recorder, but repeated
    `--screenshot` runs or a short-lived capture loop over the session can produce frames.
  - Dev device (if reachable): `playos-devd` screen stream (S44) / `playos-dev stream` saves PNG frames; input
    can be injected with the virtual gamepad/keyboard (`dev_input`, S43).
  - Encoding: `ffmpeg` produces WebM (VP9) and MP4 (H.264) plus a poster frame; check `which ffmpeg` first. If
    neither recording path is reproducible on the host, park the video task explicitly and ship only the
    poster/transcript — do not fabricate footage.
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
- **Image derivatives must be generated, not hand-made:** add a script (`tools/build-media.py` or `.sh`, e.g.
  using `cwebp`/`avifenc`/ImageMagick or Python Pillow if available) that emits AVIF/WebP at 1920/1280/640 into
  `site/assets/screenshots/<name>-{1920,1280,640}.{avif,webp}`; commit the outputs; keep the PNG originals as
  `<picture>` fallback or move them to `<picture>` source order AVIF→WebP→PNG. Document the tooling requirement
  and keep the script idempotent. Update the HTML width/height attributes for each `source`.
- **Page weight:** 12 slides × multiple variants can blow the Lighthouse budgets (S144). Load only the current
  slide image eagerly (`fetchpriority="high"` for the first), the rest `loading="lazy"` + `<link rel="preload">`
  for the next slide only; test the LCP metric.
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
    `https://playos.dev/demo.html` (10 URLs) and `robots.txt` stays allow-all (no `Disallow`). The page must
    carry the full-page markers: exactly one `.skip-link`→`#main`, one `<main id="main" tabindex="-1">`, one
    `<h1>`, GoatCounter (`data-goatcounter="https://playos.goatcounter.com/count"` + `//gc.zgo.at/count.js`),
    `assets/site.js?v=2` (+ any new `site/assets/*.js`), the `footer-legal` row linking all 5 `TRUST_PAGES`,
    `lang="en"`, `<meta name="color-scheme" content="dark">`, `tokens.css?v=1` + `style.css?v=6`, and
    canonical/OG/Twitter metadata (`canonical` and `og:url` = `https://playos.dev/demo.html`, `og:title`,
    `og:description`, `og:type=website`, `og:image`/`twitter:image` = `https://playos.dev/assets/og.png`,
    `twitter:card=summary_large_image`, `twitter:title`, `twitter:description`). JSON-LD Organization+WebSite
    is required only on `index.html`; `demo.html` needs none. `check_site.py` and `sitemap.xml` change in the
    same commit as `demo.html`.
  - `tools/web/tests/helpers.js` `CONTENT_PAGES` (10) drives the Playwright loop: adding `demo.html` there
    auto-includes it in the smoke (page-load), axe and visual suites. Current totals: smoke 22 tests, a11y 11
    tests (axe `.withTags(["wcag2a","wcag2aa","wcag21a","wcag21aa","wcag22aa"])`, fail on serious/critical),
    visual 20 baselines (10 content pages × 1280×900 and 390×844, snapshots under
    `tests/visual.spec.js-snapshots/`). Adding `demo.html` makes visual 22 baselines, regenerated with
    `npx playwright test --update-snapshots`. Both `a11y.spec.js` and `visual.spec.js` have a `settle(page,
    name)` helper that must await the new interactive/animating demo page before asserting.
  - **Lighthouse (both configs gain `demo.html` in this sprint):** add
    `http://127.0.0.1:8080/demo.html` to the `collect.url` list of `lighthouserc.json` (mobile; alongside
    `/`) **and** `lighthouserc.desktop.json` (desktop; alongside `/install.html`), so `web-verify.yml` runs
    four URLs with the S144 budgets (perf≥0.85 / a11y≥0.95 / best-practices≥0.90 / seo≥0.90, LCP≤2000 ms,
    CLS≤0.05, TBT≤200 ms, script≤81920 B, stylesheet≤51200 B, image≤819200 B; external hosts blocked via
    `blockedUrlPatterns`, `skipAudits: ["is-on-https"]`, `chromeFlags: ["--no-sandbox"]`). The tour lives on
    `index.html` (covered). Record the measured demo values in the Result; adjust a budget only with
    recorded evidence.
- **Asset version bumps:** the stylesheet/script tags are versioned and pinned, and `check_site.py` hard-codes
  the exact strings `assets/tokens.css?v=1` (line 229), `assets/style.css?v=5` (line 231) and
  `assets/site.js?v=2` (line 244). The tour/lightbox/demo styles change `style.css`, so bump `style.css?v=5`
  → `?v=6` and update `check_site.py` line 231 in the same commit. If the shared input helper goes into
  `site.js` rather than the new `gamepad.js`/`tour.js`/`demo.js` files, bump `site.js?v=2` → `?v=3` and update
  `check_site.py` line 244. Keep `tokens.css?v=1` unless tokens change (then also update
  `tools/check-web-tokens.sh`'s SHA-256 pin). New `site/assets/*.js` files need no `?v` and need no explicit
  registration for syntax checks — both `check-site.sh` and `check-public-auth.sh` already run `node --check`
  on every `site/assets/*.js`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 148 — Controller Navigation, Interactive Demo and Media Tour.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-148.md — the complete, agent-ready
spec. Also read playos-foundation/site/index.html (hero hints, carousel + script),
playos-foundation/site/assets/{style.css,tokens.css}, playos-foundation/docs/web-motion.md, and
playos-foundation/docs/web-experience-propositions.md (§4.1 A4/A6/A7).

WORK ISOLATED: implement in playos-foundation (site pages/scripts/styles/assets, tools, docs). Task
S148-T6 (close-out) is coordinator-owned.

DELIVERABLE: real keyboard + Gamepad API navigation on the landing page (section jumps, carousel and
lightbox control, A/B actions wired to the existing hints, controller-connected status); upgraded screenshot
tour (captions, pause/play, lightbox with thumbnails and keyboard/gamepad/focus trap, responsive AVIF/WebP
picture sources, next-slide preload, content-visibility); a committed 20–30 s silent tour video with poster
and transcript captured from the real PlayOS session (or parked honestly if capture is not reproducible);
and demo.html — a dependency-free interactive OpenXMB preview (Home/Library/Store) driven by
keyboard/gamepad using shared tokens and motion timings, labelled as a preview. Playwright (synthetic
gamepad + keyboard), axe and Lighthouse budgets stay green.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C playos-foundation
log --oneline -3, then read index.html's carousel/hero code and the S141/S143/S144 additions. Commit per
task. Run the site checks, node --check, Playwright/axe and the media/image budget checks before finishing.
```

---

## Decisions locked

1. **Gamepad + keyboard navigation is progressive enhancement.** Poll `navigator.getGamepads()` at a bounded
   interval only when the API exists; on `standard` mapping use A(0)=activate, B(1)=top/back, LB/RB(4/5)=
   carousel previous/next, D-pad(12–15)=section up/down and carousel left/right in the lightbox; hide the
   controller indicator when no pad is connected. Keyboard: carousel arrows when focused (existing), plus
   documented keys on the lightbox (arrows/Escape) and a skip-to-content link (S144). No pointer/keyboard
   scroll hijacking.
2. **The hero hints become real:** `A` jumps to *What players get today* (the "For players" action) and `B`
   opens GitHub, updating the hint labels to match; a small "controller connected" state appears in the
   decorative status bar while a pad is present. Hints remain visible as instructions with `aria-hidden`
   decorative elements and proper visible button/keyboard equivalents for accessibility.
3. **Tour upgrade:** every slide gets a specific caption (from its alt/short description) and a visible
   counter; explicit pause/play button; autoplay remains 5 s and disabled under reduced motion or when the
   user paused; lightbox overlay with previous/next, thumbnails, caption, Escape/arrow keys, focus trap and
   focus return; `<picture>` with AVIF + WebP + PNG fallback at 1920/1280/640; lazy loading for non-first
   slides, preload for the next slide, explicit aspect-ratio boxes (zero CLS); `content-visibility: auto` on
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
| `playos-foundation` | `site/index.html` (hero hints/statusbar, tour markup), new external `site/assets/gamepad.js` (shared input helper), `site/assets/tour.js` (tour/lightbox), `site/assets/demo.js` + `site/demo.html`; `site/assets/style.css` (tour/lightbox/demo styles via tokens); `site/assets/screenshots/*` derivatives; `site/assets/media/*` video+poster+transcript; `tools/build-media.py` (+`--check`), `tools/capture-tour.sh` + `site/assets/media/README.md`; `tools/web/` Playwright gamepad/keyboard tests + axe/Lighthouse updates; `docs/web-motion.md` note for demo timings; README/AGENTS |
| `playos-spec` | Sprint 148 Result; roadmap row |
| `playos-memorymap` | `STATUS.md` update at close-out |

Read-only used: `playos-tools` (`playos session` for capture), `playos-refdistro` (devd stream, optional).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S148-T1 | Shared gamepad/keyboard input helper + landing page wiring (sections, carousel, hero A/B hints, connected indicator) (A7) | `playos-foundation` | not started |
| S148-T2 | Tour upgrade: captions, counter, pause/play, lightbox with thumbnails/focus trap, `<picture>` AVIF/WebP sources, next preload, content-visibility (A4) | `playos-foundation` | not started |
| S148-T3 | Media generator script + committed AVIF/WebP derivatives (A4) | `playos-foundation` | not started |
| S148-T4 | Silent tour video capture + encode + poster + transcript (park honestly if capture unavailable) (A4) | `playos-foundation` | not started |
| S148-T5 | `demo.html` interactive OpenXMB preview (Home/Library/Store) driven by keyboard/gamepad with tokens/motion, labelled as preview (A6); indexable page metadata, `check_site.py` `FULL_PAGES` + `sitemap.xml` entry, GoatCounter, footer-legal and skip link | `playos-foundation` | not started |
| S148-T6 | Playwright (synthetic gamepad/keyboard, `CONTENT_PAGES` +1, 22 visual baselines) + axe + Lighthouse (`lighthouserc.json` + `lighthouserc.desktop.json` both include `/demo.html`, measured values recorded) for tour/demo (A4/A6/A7) | `playos-foundation` | not started |
| S148-T7 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. With a synthetic standard-mapped gamepad (Playwright init script) and with a keyboard: D-pad navigates
   sections/carousel, A/B perform the documented actions, LB/RB move the carousel, Escape/B closes the
   lightbox; a connected indicator shows while a pad is present and disappears on disconnect; no input is
   captured while typing in a field; normal scrolling is unaffected.
2. The screenshot tour has per-slide captions/alt, a counter, pause/play control, lightbox with thumbnails,
   keyboard/gamepad navigation, focus trap and focus restore; `<picture>` serves AVIF/WebP/PNG at
   640/1280/1920; first slide is eager, others lazy, next slide preloaded; zero layout shift boxes.
3. A silent tour video (WebM+MP4, 1280×720, 20–30 s, poster, transcript, ≤ 3 MB combined target) is present
   and playable with `controls`/`poster`, no autoplay with sound; or the task is parked in the Result with
   poster+transcript and an explicit reason (capture tooling unavailable).
4. `site/demo.html` loads with no network calls, is labelled "Interactive preview", is operable with
   keyboard and gamepad across Home/Library/Store, uses `tokens.css` values and motion timings, shows a no-JS
   fallback, and is linked from the landing page.
5. Reduced-motion emulation: no autoplay, instant scrolling/navigation, no non-essential transitions in tour
   or demo.
6. axe serious/critical = 0 on landing + demo; both Lighthouse configs include `/demo.html` and every
   budget from S144 stays green (measured values recorded in the Result; any budget change needs recorded
   evidence); `tools/build-media.py` is idempotent and documented; `check-site.sh` (including the new
   `demo.html` page-class/sitemap/metadata checks), `node --check` and Playwright suites pass in CI.
7. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Playwright (host):** synthetic Gamepad API stub + keyboard navigation for landing page, lightbox and demo;
  axe per page; visual baselines for tour (slide/lightbox) and demo scenes; reduced-motion emulation.
- **Static checks:** `node --check`, link/asset checks for `<picture>` sources and video/poster files,
  Lighthouse budgets — `npx lhci autorun --config=lighthouserc.json` (mobile `/` + `/demo.html`) and
  `--config=lighthouserc.desktop.json` (desktop `/install.html` + `/demo.html`) against
  `python3 serve.py 8080` with `CHROME_PATH` from Playwright.
- **Media pipeline:** run `tools/build-media.py --check` (verify committed derivatives match sources/hash) and
  confirm the video poster/transcript present.
- **Capture verification:** the recording script (or documented steps) runs against `playos session` under
  headless Weston; record the tool versions and command in the Result (or the parked reason).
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

## Result

Not yet — filled at close-out.
