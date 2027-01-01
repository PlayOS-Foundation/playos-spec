# Sprint 141 — PlayOS.dev Truth, Get PlayOS and Developer/Publishing Pages

**Goal:** Turn the single-page `playos.dev` landing site into a truthful, complete public front door: correct
what shipped vs what is planned, explain how a player actually gets and installs PlayOS on their device, and
give developers and publishers dedicated pages with real SDK quickstart commands and the publishing pipeline.

**Primary outcome:** `playos.dev` has a working **Get PlayOS** path (device support, download links, checksum
verification, flashing/install steps, update and rollback notes), the landing page no longer lists shipped
features as "Coming", a live **store spotlight** shows real catalog apps, and new `/developers` and `/publishers`
pages give copyable SDK quickstart commands and the publish pipeline — verified by the site check script, a
link/HTML check and a local preview pass.

**Status:** ✅ Done (2027-01-01) — implemented in `playos-foundation`; static checks and a local HTTP pass are green (see Result).

**Sequencing:** Phase 1 of the public web experience track (see the proposal doc
`playos-foundation/docs/web-experience-propositions.md`, items A1, A2, A3, A5, A9, A11, A12, D1–D5). Independent
of the agent-native SDK track ([Sprint 139](Sprint-139.md)) and of [Sprint 140](Sprint-140.md). Consumes facts
already shipped by S126 (publisher self-service), S127/S134 (cloud saves), S137/S138 (agent-native SDK surface,
recipes, `playos asset generate`) and S92/S128 (SDK bundle and `playos sdk` manager). Touches `playos-foundation`
(primary), `playos-spec` (sprint result/roadmap), `playos-memorymap` (status). Parallel-safe with S142–S144
(which touch `playos-marketplace`/`playos-cloud`); no OS/kernel/ABI/image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-foundation/docs/web-experience-propositions.md` (§1 baseline, §2 gaps, §4.1
items A1–A3/A5/A9/A11/A12, §4.4 items D1–D5), `playos-foundation/site/index.html`,
`playos-foundation/site/assets/{style.css,auth.js,config.js}`, `playos-foundation/tools/check-public-auth.sh`,
`playos-foundation/README.md`, `playos-foundation/.github/workflows/deploy.yml`, the spec pages the new pages
link to (`playos-spec/src/marketplace.md`, `package-format.md`), and [Sprint 126](Sprint-126.md),
[Sprint 133](Sprint-133.md), [Sprint 137](Sprint-137.md), [Sprint 138](Sprint-138.md).

### State of the world (condensed — still authoritative)

- `playos-foundation/site/` is a hand-written, dependency-free static site deployed to GitHub Pages by
  `.github/workflows/deploy.yml` on push to `main` (steps: `bash tools/check-public-auth.sh`, upload `site/`).
  The PlayOSUniverse BFF (`playos-cloud` `web` service) mounts the same `site/` directory read-only at `/srv/site`
  and serves `index.html` at `/`, `publish.html` at `/publisher`, and the rest as static files.
- Pages today: `index.html` (664 lines, one landing page with sections `#what`, `#today`, `#screenshots`,
  `#coming`, `#publishers`, `#developers`), `signin.html`, `signup.html` (JS redirect shims to
  `auth.playos.dev/auth/login|register` with a `?next=` allowlist), `publish.html` (served at
  `auth.playos.dev/publisher`), `404.html`. Assets: `style.css` (699 lines), `auth.css`, `publish.css`, `auth.js`
  (311 lines), `publisher.js`, `config.js` (`PLAYOS_PUBLIC_ORIGIN = "https://auth.playos.dev"`), self-hosted TTF
  fonts (`Space Grotesk`, `IBM Plex Sans`, `IBM Plex Mono`), 12 ROG Ally screenshots (1920×1080 PNG) and
  `og.png` (1200×630). No `robots.txt`, no `sitemap.xml`, no skip link.
- `site/assets/config.js` sets `PLAYOS_PUBLIC_ORIGIN`; `auth.js` implements `data-store-link` (checks
  `auth.playos.dev/auth/session` with CORS and routes signed-in users to `https://store.playos.dev/`, otherwise
  to the login flow), and still contains an obsolete static "PlayOSUniverse accounts are not live yet" path.
- The landing page's *Where PlayOS is going* section lists **Cloud saves** and **Publisher onboarding** as
  "Coming" although they are live (S127/S134 cloud saves; S126 publisher self-service and
  `auth.playos.dev/publisher`); leaderboards/achievements (S110/S111) are live too. The *Today* grid has 9 cards.
- There is **no install/download page** and no link to the GitHub Releases images or the SDK bundle. The hero
  primary CTA is *Open the Store*; the decorative `A`/`B` gamepad hints do nothing; the boot-log terminal is
  static text.
- Store catalog (public, CORS **not** enabled for cross-origin reads): `https://store.playos.dev/api/v1/marketplace/catalog.json`
  (signed `catalog-v1`, items with `app_id, type (game|theme), version, size, sha256, url, min_api, name,
  description, icon_url`). Public app pages live at `https://store.playos.dev/app/<app_id>`.
- SDK facts the developer page must state accurately (verified in `playos-tools` / `playos-refdistro`):
  `playos new|validate|build|run|test|deploy|session|logs|doctor|pkg|publish|asset generate|context|explain|mcp|auth|sdk`
  exist; `playos test --acceptance` is the S139 acceptance tier (221 SDK tests, `check-sdk-docs.sh` 841 checks
  at S139 close); the SDK distribution is `playos-sdk-<version>-linux-x86_64.tar.xz` + `.sha256` (release assets;
  `dev-latest` carries the dev SDK bundle, verified `playos-sdk-0.3.57-linux-x86_64.tar.xz` in S134); templates
  are `raylib-2d-starter`, `raylib-recipe`, `raylib-game`, `gl-wsi`, `vulkan-wsi`, `sdl3-game`, `cpp-game`,
  `rust-game`, `zig-game` (9 templates, 18 MCP tools, 131 explain codes at S138); samples include
  `sdk-reference`, `cloud-demo`, `controller-visualizer`, `gl-wsi-demo`, `vulkan-wsi-demo`, `osk-demo`, `touch-demo`.
- `playos-foundation/tools/check-public-auth.sh` is the only site check; it greps `config.js` origin, script
  order (`config.js` before `auth.js`), legacy domain absence, and runs `node --check` on `auth.js`/`config.js`.
- Live site: `https://playos.dev/` (GitHub Pages); docs: `https://playos-foundation.github.io/playos-spec/`.

### Gotchas that will cost hours

- **Accuracy over hype is a rule** (`playos-foundation/AGENTS.md` rule 4): never list a shipped feature under
  "Coming" and never claim hardware support that is unverified. Current honest device status: ASUS ROG Ally
  (2023) is the reference device; Intel graphics brought up on an ASUS ZenBook; Intel PCs with AMD/NVIDIA GPUs
  are *planned* (no support claim); media apps and remote play are parked/unscheduled.
- **Paths on both hosts.** The site is served from `playos.dev/` (GitHub Pages) and from `auth.playos.dev/` (BFF
  `SiteDir`). Use relative asset/link paths (as today) so pages work under both; do not hard-code a leading `/`
  for in-site pages.
- **`?next=` allowlist is shared.** `signin.html`/`signup.html`/`auth.js` only accept a relative path or
  `https://store.playos.dev`; new pages that redirect to auth must respect the same `sanitizeNext` rules.
- **No build step.** Keep HTML/CSS/JS hand-written and dependency-free; any generated data (`data/*.json`) is
  produced by a stdlib-only script and committed as a fallback.
- **`check-public-auth.sh` runs in deploy CI** and will fail the Pages deploy on a missing/moved `config.js` or
  a script-order change; update the script when the shims change.
- **Cross-repo links in the spec doc use backticks**, not relative links (mdBook renders one repo).
- **Raw JSON catalogs must be treated as untrusted** when rendered into the spotlight: use `textContent`, validate
  `app_id` with the same rule (`^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`), only allow `https://store.playos.dev` URLs.
- **No network in the browser test path.** A local `python3 -m http.server -d site` preview will not fetch the
  live catalog reliably offline; the spotlight must render from the committed `site/data/store-snapshot.json`
  and only refresh from the network when available.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 141 — PlayOS.dev Truth, Get PlayOS and Developer/Publishing Pages.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-141.md — the complete, agent-ready
spec. Also read playos-foundation/docs/web-experience-propositions.md (§1, §2, §4.1, §4.4), the current
playos-foundation/site/*, playos-foundation/tools/check-public-auth.sh, and playos-foundation/AGENTS.md.

WORK ISOLATED: implement only in playos-foundation (site/, tools/, docs/ if needed) plus the sprint Result
in playos-spec. Every other repository is read-only reference. Task S141-T8 (close-out) is coordinator-owned.

DELIVERABLE: playos.dev tells the truth about shipped vs planned features, adds a Get PlayOS install page
(device support, real release links, checksum verification, flash/install/update/rollback steps), a live
store spotlight fed by a committed catalog snapshot, new /developers and /publishers pages with real
copyable SDK/publish commands, an upgraded 404, and cleaned-up auth redirect shims — all dependency-free,
accessible, passing check-public-auth.sh, node --check, link/HTML checks and a local preview.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C playos-foundation
log --oneline -3, then read site/index.html, site/assets/style.css, site/assets/auth.js,
tools/check-public-auth.sh and .github/workflows/deploy.yml. Commit per task with
`foundation: imperative summary`. Run `bash tools/check-public-auth.sh`, `node --check` on every JS file,
the link/HTML checks you add, and `python3 -m http.server -d site` for a local pass before finishing.
```

---

## Decisions locked

1. **Multi-page static site stays dependency-free.** New pages are hand-written HTML/CSS/JS in
   `playos-foundation/site/`, sharing `assets/style.css` (no framework, no bundler, no build step in pages).
2. **Nav and hero primary CTA become "Get PlayOS"** linking to `install.html`; Store stays a strong secondary
   CTA (`data-store-link` behavior unchanged); Docs/GitHub remain.
3. **Release data is a committed snapshot, refreshed at deploy.** `site/data/releases.json` (version, channel,
   file names, sizes, sha256, URLs) and `site/data/store-snapshot.json` (catalog subset for the spotlight) are
   generated by a stdlib-only `tools/gen-site-data.py` and committed; the Pages workflow runs the generator
   before upload and fails if the committed files are absent or invalid. The spotlight renders the snapshot,
   never blocks on the live catalog.
4. **Download links point at official GitHub Releases** (`https://github.com/PlayOS-Foundation/playos-refdistro/releases`),
   including `dev-latest` and release tags; the page shows the current version from `releases.json` and the
   checksum verification command. No direct binary hosting on playos.dev.
5. **Content source of truth.** Shipped/planned copy is derived from `playos-memorymap/STATUS.md` and the spec
   roadmap at the time of the task; the page carries a maintainable `site/data/shipped.json` (3–4 recent items)
   and no speculative promises (media apps / remote play marked unscheduled).
6. **Developer page is documentation, not a second docs site.** It embeds the quickstart commands, capability
   matrix summary, samples gallery and agent-native section, and links to the hosted spec/quickstart docs for
   depth. Every command shown is copy-pasteable from a real S137/S138/S139 build.
7. **Publishers page explains the live flow** (apply at `auth.playos.dev/publisher` → admin review → role
   grant → `playos auth login` → `playos publish`; free content first; channels dev/beta/prod; self-hostable
   store) and links to the console (S147) and CLI docs.
8. **Auth shim cleanup:** `signin.html`/`signup.html` share one small inline redirect (same allowlist); the
   obsolete "not live yet" branch in `auth.js` is removed or gated behind an explicit development flag, and
   `tools/check-public-auth.sh` is updated to assert the new behavior.
9. **Accessibility and no-visual-jump:** new pages meet the same baseline as the landing page (skip link,
   landmarks, focus-visible, `prefers-reduced-motion` honored for the hero terminal and reveals).
10. **No device/image/ABI change.** The inventory of download artifacts is read from release metadata; the
    sprint does not add release lanes, sign anything, or modify `playos-refdistro`.

---

## Design

### New page map

| Path | Purpose | Key content |
|---|---|---|
| `site/install.html` | Get PlayOS | device support matrix, what you need, download table (dev/prod, version, size, sha256 + verify command), live-USB/install steps, first boot, A/B rollback, updates, known limitations, recovery/build links |
| `site/developers.html` | Developer hub | SDK download (`playos-sdk-<ver>-linux-x86_64.tar.xz` + `.sha256` / `playos sdk install`), 60-second quickstart, capability matrix, templates/samples, agent-native (`playos context`/`explain`/`mcp`, recipes, `playos asset generate`), publishing pipeline, CI (`playos check`, `playos ci init`, `playos test --acceptance`) |
| `site/publishers.html` | Publishers | pipeline diagram, copyable publish commands, free-content policy, channels, self-hosted store (`playos store serve`), FAQ, Apply CTA |
| `site/data/releases.json` | generated | release snapshot for `install.html` |
| `site/data/store-snapshot.json` | generated | catalog subset for the spotlight |
| `site/data/shipped.json` | curated | 3–4 recently shipped items for the landing page |

### Landing-page changes

- *Today*: move Cloud saves and Publisher onboarding in; keep the 9 existing cards and adjust copy to match live
  behavior (S127/S134, S126, S110/S111).
- *Coming next*: Intel PCs with AMD/NVIDIA GPUs; MicroSD/removable storage (S140); crash diagnostics/support
  bundles (S131, optional); media apps and remote play explicitly marked unscheduled/parked. Add a link to the
  spec roadmap.
- *Recently shipped* strip reads `site/data/shipped.json`.
- *Store spotlight* section (between *Today* and *Screenshots* or after *Screenshots*): 6–8 cards from
  `site/data/store-snapshot.json`, each linking to `https://store.playos.dev/app/<app_id>`; hidden when the
  snapshot is empty.
- Hero: primary CTA *Get PlayOS* (new), secondary *Open the Store*, ghost *View on GitHub*; terminal lines
  revealed progressively (respect `prefers-reduced-motion`, replay affordance); `A`/`B` hints remain decorative
  until S148 wires them.
- 404: links to Get PlayOS, Store, Docs, Publishers, Developers, and the main landing anchors.

### `tools/gen-site-data.py`

- stdlib only (`urllib.request`, `json`, `hashlib`, `pathlib`).
- `--store-snapshot`: GET `https://store.playos.dev/api/v1/marketplace/catalog.json` (bounded timeout/size),
  collapse latest version per `app_id`, validate item fields, write a deterministic (sorted) subset of at most
  8 items with `app_id, name, version, description, type, size, icon_url` plus `generated_at`.
- `--releases`: fetch the `dev-latest` release asset list from
  `https://api.github.com/repos/PlayOS-Foundation/playos-refdistro/releases/tags/dev-latest` (plus the
  release-tag list for production tags; honour `GITHUB_TOKEN` when present) and read `playos-update.json` /
  asset names+sha256; write version, channel, assets. On network failure, exit non-zero in CI but provide
  `--check` (validate committed files) for offline/unit use.
- `--check`: validate both committed files against the schema rules and the `app_id`/URL validators; non-zero on
  malformed data. Wired into the deploy workflow and `tools/check-site.sh`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | new `install.html`, `developers.html`, `publishers.html`, `data/*.json`; index truth pass + spotlight + hero terminal + 404; `tools/gen-site-data.py`; new `tools/check-site.sh` (internal links, HTML well-formedness, `data/*.json` validation, required meta/landmarks); `tools/check-public-auth.sh` updates; `deploy.yml` generator + `check-site.sh` steps; README notes |
| `playos-spec` | Sprint 141 Result at close-out; roadmap status row update |
| `playos-memorymap` | `STATUS.md` row/notes at close-out |

No changes to `playos-marketplace`, `playos-cloud`, `playos-refdistro`, `playos-init`,
`playos-platform-api`, `playos-shell`, `playos-runtime`.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S141-T1 | Truth pass on `index.html` (move shipped features to Today, rewrite Coming next, add Recently shipped strip + `data/shipped.json`) | `playos-foundation` | done |
| S141-T2 | Get PlayOS page `install.html` + nav/hero CTA switch + 404 links (A2, A11) | `playos-foundation` | done |
| S141-T3 | Hero living terminal + verified device facts (A3) | `playos-foundation` | done |
| S141-T4 | Store spotlight strip + `tools/gen-site-data.py` + committed snapshots + deploy workflow step (A5) | `playos-foundation` | done |
| S141-T5 | Publishers page `publishers.html` (A9) | `playos-foundation` | done |
| S141-T6 | Developer hub page `developers.html` with quickstart, capability matrix, samples, agent-native section (D1–D5) | `playos-foundation` | done |
| S141-T7 | Auth shims cleanup + `check-public-auth.sh` updates + new `tools/check-site.sh` (A12) | `playos-foundation` | done |
| S141-T8 | Close-out: Result write-up, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos.dev` (local `python3 -m http.server -d site`) has working `index.html`, `install.html`,
   `developers.html`, `publishers.html`, `404.html`, `signin.html`, `signup.html`, `publish.html`, with no
   broken internal links or missing assets.
2. The landing page lists no shipped feature under "Coming next"; Cloud saves, Publisher onboarding and
   leaderboards/achievements appear as shipped; the roadmap link resolves.
3. `install.html` renders from `site/data/releases.json`: current version, asset names/sizes/sha256, a
   copyable `sha256sum -c` instruction, device support matrix listing the ROG Ally as the reference device,
   and the flash/install/update/rollback sequence; no stale or unfounded hardware claim.
4. `index.html` shows a store spotlight with 6–8 real apps from `site/data/store-snapshot.json` (or hides the
   section when empty), with links to `https://store.playos.dev/app/<id>` and escaped text.
5. `developers.html` shows copyable, accurate commands (`playos new`, `validate`, `run --profile desktop`,
   `build --profile device`, `deploy`, `session`, `test --acceptance`, `pkg package`, `publish`, `asset
   generate`, `mcp`) and the SDK download/`playos sdk install` path; every command exists in current `playos`.
6. `publishers.html` matches the live S126 flow and links to `auth.playos.dev/publisher` and the console.
7. `bash tools/check-public-auth.sh` passes; `node --check` passes for every JS file; `tools/check-site.sh`
   validates internal links, HTML well-formedness, `data/*.json` presence and schema rules, and required
   meta/landmarks; both scripts run in `.github/workflows/deploy.yml`.
8. Hero terminal/reveals respect `prefers-reduced-motion` and keyboard focus; no horizontal scroll at 360 px
   and 1920 px widths; skip link on new pages.
9. Result section filled; roadmap/STATUS updated.

---

## Test Strategy

- **Host static checks:** `bash tools/check-public-auth.sh`, `node --check site/assets/*.js`,
  `python3 tools/gen-site-data.py --check`, new link/HTML checks; run the checks in `.github/workflows/deploy.yml`
  and capture the log.
- **Local preview:** `python3 -m http.server -d site` + manual/scripted fetch of every page (HTTP 200, expected
  markers) at desktop and mobile viewport widths; light accessibility pass (skip link, focus order, contrast).
- **Data:** generator unit behavior with fixture JSON (valid/invalid items, URL/host validation, `app_id` rule,
  deterministic output) in a stdlib script test or `--self-test`.
- **On device (ROG Ally):** none — content and static pages only. Live-site check after merge is a manual
  follow-up; no hardware acceptance is claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Illustrative install instructions drift from the real release layout | derive the asset table from `data/releases.json` generated from the release manifest; add the generator to CI; link the authoritative build guide |
| Spotlight shows stale or unsafe catalog data | committed snapshot validated by `--check`; `textContent` rendering; host allowlist; hide section when empty |
| Promising unsupported hardware/features | copy derived from STATUS/roadmap with explicit "planned, not promised"; reviewers check against the spec |
| `auth.js` cleanup breaks the Store link / auth redirect | keep `data-store-link` behavior and `?next=` allowlist; extend `check-public-auth.sh` assertions |
| Deploy workflow fails on network-flaky generator | `--check` validates committed files; generator step retries/fails loudly with the committed snapshot as fallback allowed (decision: keep last good snapshot and log a warning) |

---

## Result

**Closed:** 2027-01-01 on the `playos-foundation` working tree (uncommitted at close-out; no OS/image/ABI
change).

- **Truth pass (`site/index.html`):** *Today* gains Cloud saves and Publisher self-service; the *Recently
  shipped* strip renders from `site/data/shipped.json` (cloud saves, publisher self-service, agent-native SDK,
  recipes/procedural assets); *Where PlayOS is going* is rewritten with honest tags — **Planned** (Intel PCs
  with AMD/NVIDIA GPUs, crash diagnostics/support bundles), **In progress** (MicroSD card support —
  QEMU-verified, Ally validation pending), **Not scheduled** (media apps, remote play, online multiplayer) —
  plus a roadmap link; the PlayOSUniverse band matches live cloud saves/leaderboards/achievements.
- **Get PlayOS (`site/install.html`):** device support matrix (ROG Ally 2023 reference; ZenBook/Intel
  bring-up; Intel PC development target; AMD/NVIDIA planned; QEMU/emulator for developers), requirements and
  development warning, downloads from `site/data/releases.json` (tagged install images `dev-v0.3.9` with sizes,
  SHA-256 and links; dev-channel bundle `playos-dev-rog-ally-update.playosb` for PlayOS 0.3.57 + manifest;
  production status), checksum verification commands, `xz`/`dd` flash steps with a destructive-action warning,
  Volume Down + Power boot sequence, `System → Install PlayOS` install steps, A/B update/recovery notes,
  build-it-yourself links.
- **Store spotlight (`#spotlight`):** 8 apps from `site/data/store-snapshot.json` (Audio Sine, Background
  Scrolling, Bullet Hell, Bunnymark, C++ Raylib Demo, Cel Shading, Cloud Demo, Colors Palette) rendered with
  `textContent` and host-validated URLs, linking to `https://store.playos.dev/app/<app_id>`, hidden when empty.
- **Developer hub (`site/developers.html`):** SDK block from `releases.json` + `playos sdk install 0.3.57`,
  copyable quickstart (new/validate/check/run desktop/build device+session/session screenshot/deploy/logs/
  `test --acceptance`/pkg package|verify/publish), libplayos capability grid (0.13.0, ABI 1), nine-template
  table, 20-sample gallery (`galaga-psp` excluded as local-only), agent-native section (`context`, `explain`,
  project `AGENTS.md`, `mcp` config snippet, recipes, `asset generate`), CI block (`check`, `test --report`,
  `ci init`) and publishing commands.
- **Publishers page (`site/publishers.html`):** apply → admin review → `playos auth login` → package/verify →
  publish (+ channels, notes, categories, delta commands), channel table (prod/beta/dev), requirements
  (signed packages, compatibility, 1 GiB upload limit, free content first, metadata, updates), self-hosted
  store tooling, FAQ linking the publisher console and specs.
- **Hero + shell (`index.html`, `assets/style.css`, new `assets/site.js`):** living boot terminal (line
  reveal, replay button, reduced-motion instant), verified device facts (≈3 s boot, 100 % direct scanout,
  3-strike A/B rollback), skip link + `main#main` landmarks, shared mobile-nav/reveal/copy/data-rendering
  script, shared five-column footer; `404.html` rewritten with skip link, consistent nav and quick links.
- **Auth cleanup:** `signin.html`/`signup.html` share `assets/auth-redirect.js` (`data-mode`), `assets/auth.js`
  reduced to `[data-store-link]` session handling with a login fallback, obsolete "not live yet" code removed;
  `publish.html` cache-bust versions bumped only.
- **Data tooling:** `tools/gen-site-data.py` (stdlib; `--all`, `--store-snapshot`, `--releases`, `--check`,
  `--self-test`; deterministic output, host/URL/SHA-256 allowlists, version-aware asset selection) wrote
  `site/data/store-snapshot.json` (catalog `2026-12-30T22:48:52Z`) and `site/data/releases.json` (dev 0.3.57;
  SDK `playos-sdk-0.3.57-linux-x86_64.tar.xz` sha256 `e62b61e1…`; install tag `dev-v0.3.9`); curated
  `site/data/shipped.json`.
- **Checks and CI:** `tools/check-site.sh` runs `gen-site-data.py --check`, `tools/check_site.py` (HTML
  balance, required meta/landmarks/skip link/h1, internal links and anchors, copy targets, data references)
  and `node --check` on every `site/assets/*.js`; `tools/check-public-auth.sh` updated for the shared redirect
  shim, config-first ordering and stale-copy absence; `deploy.yml` runs `check-public-auth.sh`, a best-effort
  `gen-site-data.py --all` (warning + committed snapshot on network failure) and `check-site.sh`.
- **Evidence:** `bash tools/check-public-auth.sh` OK; `bash tools/check-site.sh` — 3 data snapshots OK, 8
  pages OK, 5 JS files syntax OK, no build tooling under `site/`; `python3 tools/gen-site-data.py --self-test`
  OK; a temp-copy negative fixture (broken link + unclosed tag) fails as expected; `python3 -m http.server -d
  site` serves all 8 pages, 3 data files and assets with HTTP 200.
- **Parked:** no browser visual/axe/Lighthouse pass in this environment (S144 introduces Playwright/axe/
  Lighthouse CI); controller/keyboard navigation and the media tour stay in [S148](S148.md); no production
  release exists yet, which `install.html` states honestly; live GitHub Pages deploy is confirmed on the next
  push to `main`.
- **Follow-ups:** robots/sitemap/JSON-LD and trust pages (S144); tokens/motion/WOFF2 (S143); portal fluidity
  (S142). The store spotlight uses the committed snapshot (no CORS change needed).
