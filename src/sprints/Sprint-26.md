# Sprint 26 — Public Website Rewrite (product-focused) + SignUp/SignIn

**Goal:** Rewrite the PlayOS Foundation website from a development-status site
into a **product site**: what PlayOS is, and what it will provide to
players/users — with **no sprint or progress content** — and add **Sign Up** and
**Sign In** pages (frontend only) that will later connect to the PlayOSUniverse
backend (Part XV / Sprint 25).

**Primary outcome:** a visitor understands PlayOS as a product in under a
minute (what it is, what it gives players today, and where it is going as a
platform), and can reach Sign Up / Sign In pages with complete, validated
forms that honestly state accounts are not live yet.

**Status:** ✅ Done (frontend implemented 2026-09-27; verified and closed out 2026-12-24; backend wiring + `/activate` BFF implemented 2026-12-24).

---

## Handover for a new agent — start here

**Isolation:** this sprint is implementable **entirely within
`playos-foundation`**. Every other repository is read-only reference material
(`playos-spec` docs for copy accuracy and the Part XV/XVI contracts). The
close-out task S26-T8 (spec result write-up + pins) is coordinator-owned —
the implementing agent does not need to commit outside `playos-foundation`.

### First action (mandatory)

```sh
cd ~/playos/playos-foundation && git status -sb && git log --oneline -3
cd ~/playos/playos-spec     && git status -sb && git log --oneline -3
```

Then read: this doc, `playos-foundation/AGENTS.md` (golden rules — especially
**accuracy over hype** and **no platform behavior here**), the current site
(`site/index.html`, `site/assets/style.css`, `site/404.html`,
`.github/workflows/deploy.yml`), and [Part XV — PlayOSUniverse](../playosuniverse.md)
for the account terminology and the endpoint contract the forms will target.

### Existing site review (what you are replacing)

`playos-foundation/site/` is a static, dependency-free site (hand-written
HTML/CSS, no build step), deployed to GitHub Pages on every push to `main`
(`.github/workflows/deploy.yml`). Live at <https://playos.dev/>. Current
sections: status bar, nav (Features / Screenshots / Architecture /
Repositories / Roadmap / Docs), feature grid, ROG Ally screenshots,
architecture, ecosystem (13 repositories), and a **Roadmap section with sprint
status, "Sprints implemented" and "Up next"** — the progress content this sprint
removes. Analytics: GoatCounter. Local preview:
`python3 -m http.server -d site`.

### Gotchas that will cost hours

1. **Foundation golden rule #4 — accuracy over hype.** Unshipped features use
   "will", never "now". No fake account success: the forms must say accounts
   are not live yet.
2. **Golden rule #1 — no platform behavior here.** The website must not invent
   API contracts; it may only mirror Part XV's endpoints.
3. **Keep it dependency-free and deployable.** No build step, no framework
   unless you re-spec it here; the GitHub Pages workflow must keep working
   unchanged.
4. **Branding** — keep the existing play-mark/teal identity; the account
   system is called **PlayOSUniverse** (Part XV), not "PlayOS Network" or any
   new name.
5. **No secrets in the frontend.** Client-side validation only; no password is
   ever stored, logged, or sent anywhere in this sprint.
6. **The roadmap must die as *progress*, not as *vision*.** Player-facing
   future capabilities are fine as a "coming to PlayOS" section with no sprint
   numbers, no percentages, no task lists.

---

## Paste-ready agent prompt

Copy the block below to start an agent on this sprint. It is **parallel-safe
with Sprint 28** (Media Bar shell): the two sprints touch disjoint repositories.

```text
You are implementing Sprint 26 — Public Website Rewrite (product-focused) + SignUp/SignIn.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-26.md — it is the
complete, agent-ready spec (handover, decisions, tasks S26-T1..T8, acceptance criteria).
Also read /home/nikmes/playos/playos-foundation/AGENTS.md (golden rules — especially
"accuracy over hype" and "no platform behavior here"), and for the auth contract read
/home/nikmes/playos/playos-spec/src/identity-backbone.md (Part XVI) and
/home/nikmes/playos/playos-spec/src/playosuniverse.md (Part XV).

WORK ISOLATED: implement only in /home/nikmes/playos/playos-foundation. Do not modify any
other repository; all other repos are read-only reference. The close-out task S26-T8
(spec write-up + pins) is coordinator-owned — do NOT do it.

DELIVERABLE: rewrite site/index.html into a product-focused site with NO sprint/progress/
roadmap content (what PlayOS is, what players get today, and a "Coming to PlayOS" vision
section); add site/signup.html and site/signin.html with social-login buttons
(Google/GitHub; Discord/Facebook pending post-v1 per Part XVI §4) + email/password forms, client-side
validation, and an honest "accounts are not live yet" submit state (no network requests,
no stored secrets). Keep the site static and dependency-free (no build step, GitHub Pages
deploy unchanged), keep the existing dark teal branding, and use the name
"PlayOSUniverse" for accounts. Follow the spec's page map, form behaviour, and the
acceptance criteria exactly.

FIRST ACTIONS: cd /home/nikmes/playos/playos-foundation && git status -sb && git log --oneline -3,
then read the current site (site/index.html, site/assets/style.css, site/404.html,
.github/workflows/deploy.yml). Commit per task with clear messages. Validate with
python3 -m http.server -d site before finishing.
```

---

## Decisions locked

1. **Static, dependency-free, GitHub Pages** — the existing deploy pipeline is
   unchanged.
2. **Product narrative replaces progress content.** The site becomes:
   - Hero — what PlayOS is (a fast, open, controller-first console OS for
     handheld gaming PCs)
   - What players get **today** — controller-first shell, native compositor,
     immutable system, ALSA audio, engine-agnostic SDK (the existing feature
     grid, copy-tuned for players, not developers)
   - Screenshots (reuse existing ROG Ally shots)
   - **Coming to PlayOS** — player-facing platform vision: game library &
     local profiles, PlayOS Marketplace (`.gpk`), PlayOSUniverse accounts,
     cloud saves, achievements/trophies, leaderboards, online play — no sprint
     references
   - Docs + GitHub links + footer
3. **Removed entirely:** the Roadmap section, "Sprints implemented", "Up
   next", repository-count framing as progress ("Thirteen repositories" → keep
   only if presented as open platform, not status).
4. **SignUp/SignIn are frontend-only for now, and the auth contract is
   Sprint 27 / Part XVI.** Two pages (or one auth page with tabs) offering:
   **social buttons** (Google, GitHub; Discord/Facebook when enabled per
   Part XVI §4) that would redirect through the `playos-web` client of the
   identity backbone, plus **email + password** as the fallback with
   client-side validation (email format, min password length, match on
   signup), password visibility toggle, accessible labels. Submit shows the
   honest status: *"PlayOSUniverse accounts are not live yet — this will
   connect to the identity backend when it ships."* No network request is
   made in this sprint.
5. **The forms are backend-ready.** They call a single documented
   `submitAuth()` stub whose OIDC flows mirror Part XVI (authorization code +
   PKCE against the `playos-web` client; field names `email`, `password`);
   wiring the Sprint 27 backbone later is a URL change, not a page rewrite.
   Self-registration may only produce **player** accounts (Part XVI §3) —
   the website never offers Admin or Publisher sign-up.
6. **Navigation:** add **Sign in** (secondary) and **Sign up** (CTA) links; the
   auth page mentions `playosuniverse.com/activate` as the future device-link
   entry point (Part XV).

---

## Design

### Page map

| Page | Content |
|---|---|
| `index.html` | Hero, what PlayOS is, player features (today), screenshots, coming-to-PlayOS vision, docs/GitHub, footer |
| `signup.html` | Account creation: social buttons (Google/GitHub; Discord/Facebook pending post-v1) + email/password/confirm form + honest not-live notice |
| `signin.html` | Sign-in: social buttons + email/password form + not-live notice + "forgot password" as disabled hint |
| `404.html` | Existing, nav-updated |

Shared: `assets/style.css` (extend, keep the dark teal theme), new
`assets/auth.css` + `assets/auth.js` if needed (dependency-free vanilla JS).

### SignUp/SignIn behaviour

- Social buttons render per Part XVI §4 (Google, GitHub; Discord/Facebook
  pending post-v1) and are wired to the `playos-web` client redirect URLs as stubs —
  clicking shows the same honest "not live yet" state.
- Email/password validation on submit + inline errors (email regex,
  password ≥ 10 chars, confirm matches for signup).
- Submit → client-side "not live yet" message (no request, no storage).
- Success/failure styling is prepared but never faked.
- The stub keeps the exact Part XVI field names (`email`, `password`) and the
  OIDC client id `playos-web` so the Sprint 27 wiring needs no form changes.

### Copy rules

- Present tense only for shipped capabilities; "coming" for everything else.
- No sprint numbers, no dates on the product page, no repo progress counters.
- "PlayOSUniverse" is the account brand; Marketplace is "PlayOS Marketplace".

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | Rewritten `site/index.html`, new `signup.html`/`signin.html`, styles, nav/404/OG updates |
| `playos-spec` | This sprint doc + roadmap/SUMMARY wiring |

No other repos change. No backend is built.

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S26-T1 | This spec + wiring | `playos-spec` | done |
| S26-T2 | Product copy draft (hero, today, coming-to-PlayOS) — reviewed against accuracy rule | `playos-foundation` | done |
| S26-T3 | Rewrite `index.html`: remove roadmap/progress sections, add player vision | `playos-foundation` | done |
| S26-T4 | `signup.html` + `signin.html` with validation and the honest not-live state | `playos-foundation` | done |
| S26-T5 | Nav, footer, 404, OG/title/description updates; keep GoatCounter + deploy workflow | `playos-foundation` | done |
| S26-T6 | Responsive + accessibility pass (keyboard, labels, contrast); local preview | `playos-foundation` | done |
| S26-T7 | Accuracy review vs spec (Part XV naming, no overclaims) + deploy to GitHub Pages | `playos-foundation`, `playos-spec` | done |
| S26-T8 | Result write-up, pins (coordinator-owned — the implementing agent stays in `playos-foundation`) | `playos-spec`, `playos-refdistro` | done |

---

## Acceptance Criteria (exit)

1. The live site contains **no sprint, progress, or "up next" content**.
2. A visitor can state what PlayOS is and what players get from it; the
   "coming to PlayOS" section lists the platform vision (marketplace,
   PlayOSUniverse accounts, cloud saves, achievements, leaderboards, online
   play) with no development-status framing.
3. Sign Up and Sign In pages exist, are reachable from the nav, validate input
   client-side, and show an honest "accounts are not live yet" message on
   submit — no fake success, no network request, no stored secrets.
4. The forms mirror Part XV field names and endpoint paths so backend wiring
   later is a URL change.
5. Branding is consistent (existing play-mark/teal, "PlayOSUniverse" naming).
6. The site remains static and dependency-free; the existing GitHub Pages
   deploy passes; `python3 -m http.server -d site` previews cleanly.
7. Accessibility: labels on all inputs, keyboard-navigable, contrast-checked.
8. Spec result section filled; SUMMARY/roadmap updated; pins bumped.

## Test Strategy

- **Content:** accuracy checklist vs `playos-spec` (shipped vs coming).
- **Forms:** validation matrix (bad email, short password, mismatch, empty),
  keyboard-only pass, screen-reader labels.
- **Deploy:** push a preview branch, verify GitHub Pages preview, then `main`.
- **Regression:** all old nav anchors removed or updated; no 404s from the
  old `#roadmap` link (add a redirect-less anchor removal check).

## Risks

| Risk | Mitigation |
|---|---|
| Hype creep (overclaiming unshipped features) | Copy review gate (S26-T7) against the accuracy rule |
| Inventing API contracts | Forms mirror Part XV only; no endpoint invented |
| Breaking the deploy | No build step added; workflow untouched |
| Losing the dev-audience value | Docs/GitHub links stay prominent; repo list kept as "open platform", not progress |


---

## Result (2026-12-24)

**Status: done (frontend, S26-T1–T8).** Implemented in `playos-foundation` commits
`8fadb5a` (product rewrite), `afb2bb4` (Sign up / Sign in pages), `6959e8f`
(404 nav), `6446997` (Intel positioning), `72dc579` (For publishers section);
verified and closed out in this pass.

- `site/index.html` is product-focused with no sprint, progress, roadmap or
  "up next" framing; "Coming to PlayOS" covers the platform vision (including
  PlayOSUniverse accounts, Marketplace, cloud saves, achievements, leaderboards,
  online play).
- `site/signup.html` and `site/signin.html` provide Google/GitHub social stubs
  (Discord/Facebook documented post-v1), email/password with client-side
  validation (email format, ≥10-character password, confirm match), password
  visibility toggles, labelled inputs, and an honest "accounts are not live yet"
  submit state via `submitAuth()`; no network requests and no storage.
- `assets/auth.js` keeps the Part XVI `playos-web` client id and `email`/
  `password` field names; `assets/auth.css` extends the dark teal branding;
  nav/footer/404 updated; GoatCounter and the dependency-free GitHub Pages
  deploy workflow are unchanged. (On the static deployment the pages stay
  not-live; with the BFF present they redirect to `/auth/*` — see below.)
- Verification: no sprint/roadmap strings in the site DOM; all pages and assets
  return 200 from `python3 -m http.server -d site`; signup/signin inputs are
  labelled; deploy workflow remains static-only.

**Backend wiring + `/activate` (follow-up done 2026-12-24):**

- `playos-cloud` `f20bcb9`: Go website BFF (`cmd/web`, `internal/web`) for the
  public `playos-web` client — `/auth/login` (authorization code + PKCE S256),
  `/auth/register` (`prompt=create`), `/auth/callback` (server-side code exchange, RS256 ID-token
  verification against realm JWKS with `iss`/`aud`/`nonce`/`exp`, in-memory
  session + HttpOnly cookie), `/auth/session`, `/auth/logout`, `/activate`
  (requires a BFF session, validates `user_code`, redirects to Keycloak's
  device verification page) and static serving of the Foundation site;
  `Dockerfile.web`, Compose `web` service, Caddy routes for `/auth/*`,
  `/activate*` and the static site on `PROXY_DOMAIN` + `PLAYOS_WEB_DOMAIN`,
  docs + CI. Go tests in `internal/web` cover login/callback/session, PKCE,
  `/activate` auth + code validation, open-redirect rejection and static
  serving; `go test ./...` green.
- `playos-foundation` `1c7bedc`: `assets/auth.js` detects a live BFF via
  `/auth/session` and redirects valid sign-in/sign-up actions to
  `/auth/login` and `/auth/register`; the static GitHub Pages deployment keeps
  the honest not-live state. Social login buttons (Google/GitHub/Discord/
  Facebook) were removed until the providers are actually implemented
  (`playos-foundation` `ce315f7`; BFF route removed in `playos-cloud`
  `14d9f2c`). When the BFF is live, sign-up links and `signup.html` go
  straight to Keycloak's hosted registration (`/auth/register`) with no
  intermediary page; sign-in keeps the email field as `login_hint` and hides
  the local password field (Keycloak asks for the password once).
- Live LAN verification (2026-12-24): `https://playos.lan:8443` served the site
  and BFF; `/auth/login` → Keycloak login (`allytest`) → callback/ID-token
  verification → session; `/activate?user_code=<code>` redirected through
  Keycloak device consent to `Device Login Successful` and the Ally linked a
  profile end-to-end through `/activate`. Live social login still needs an
  internet-visible HTTPS callback/tunnel.
