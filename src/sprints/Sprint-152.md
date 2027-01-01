# Sprint 152 — Facebook and Instagram Presence and Content Pipeline

**Goal:** Give PlayOS official Facebook and Instagram channels and a reproducible,
approval-gated social content pipeline in `playos-foundation`: a committed content calendar,
branded media rendered from PlayOS screenshots/tokens/fonts, a stdlib Graph API publisher
for a Facebook Page and a linked Instagram Professional account (feed image, carousel,
Reel/Story, Page video/text), a VPS scheduler with idempotent state and dry-run, and an
optional insights snapshot — no OS/image/ABI change.

**Primary outcome:** Once the operator has created the Meta Business portfolio, Facebook
Page, Instagram Professional account and long-lived token, an approved calendar entry
publishes through the Graph API to the Facebook Page and Instagram, records the returned
post/media IDs idempotently (a second run publishes nothing), while
`tools/check-social.sh` validates the calendar and runs the full publisher test suite
offline (dry-run never touches the network). The renderer produces 1080×1350,
1080×1080 and 1080×1920 PlayOS-branded cards under `site/social/media/`, publicly served
at `https://playos.dev/social/media/`.

**Status:** 🟡 Specified (2027-01-01) — implementation not started; implementation-ready.
Operator-gated on the owner's Meta Business portfolio/Pages/Instagram app, App Review and
token (task S152-T1) and on the first human-approved post (S152-T6). Code tasks
S152-T2..T5 and T7 can be implemented before the Meta credentials exist; they must run
fully offline/dry-run until then.

**Sequencing:** Reuses PlayOS brand assets from [Sprint 141](Sprint-141.md)/[Sprint 143](Sprint-143.md)
(`site/assets/tokens.css`, fonts, `site/assets/screenshots/*.png`, `og.png`), the CI and
browser-tooling patterns of [Sprint 144](Sprint-144.md), and S148's media pipeline
(`tools/build-media.py`, `capture-tour.sh`) once S148 lands. **Wait for S148 (and ideally
S149/S150) to land on `main` before editing shared files** (`check_site.py`,
`.github/workflows/web-verify.yml`); the code tasks otherwise add only new files
(`social/`, `tools/social/`, `site/social/`, `docs/social.md`) and do not change existing
site pages, `tokens.css`, fonts or existing screenshots. Independent of Lane R sprints
S149/S150 and of the SDK tracks. Touches `playos-foundation`, `playos-spec`,
`playos-memorymap`; no `playos-cloud`, `playos-marketplace`, `playos-refdistro`,
`playos-init`, `playos-runtime` or `playos-platform-api` change (the VPS scheduler is an
ops install documented in `docs/social.md`, using the existing `/opt/playos-foundation`
checkout and a dedicated env/state directory).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, `playos-foundation/AGENTS.md`,
`playos-foundation/docs/web-motion.md` + `docs/web-experience-propositions.md`,
`playos-foundation/site/assets/tokens.css`, `site/assets/fonts/` (TTF + WOFF2),
`tools/{build-media.py,check_site.py,capture-tour.sh,check-site.sh}`,
`.github/workflows/{deploy.yml,web-verify.yml}`, and the current
`site/assets/screenshots/` sources. Check `git -C playos-foundation status` — S148/S150 may
have in-flight edits in that repo; do not mix this sprint into them.

### State of the world (verified 2027-01-01)

- **No Meta presence exists yet** for PlayOS: no Facebook Page, no Instagram account, no
  Meta Developer app, no Graph API tokens. The operator step S152-T1 creates them and
  provides `META_PAGE_ID`, `META_IG_USER_ID`, a long-lived Page/system-user token and
  optionally `META_APP_SECRET`.
- **`playos-foundation` is a static site repo**: `site/` is uploaded to GitHub Pages by
  `.github/workflows/deploy.yml`; `site/assets/screenshots/` has 12 real 1920×1080 shell
  PNGs (`profiles`, `home`, `library`, `game-detail`, `game`, `store`, `store-detail`,
  `settings`, `power`, `network`, `system`, `account`) and `og.png` (1200×630);
  `site/assets/fonts/` has TTF + WOFF2 for Space Grotesk and IBM Plex Sans/Mono (licences
  included); `site/assets/tokens.css` is the canonical palette/typography token file.
  `tools/build-media.py` (Pillow) and `tools/capture-tour.sh` (Weston + ffmpeg) are the
  existing evidence for media generation; `web-verify.yml` already installs
  `fonttools brotli pillow` and runs Python checks before Playwright.
- **No social tooling exists**: no calendar, renderer, publisher, state file, scheduler or
  insights script. `docs/` has web docs but no `social.md`.
- **VPS:** `ssh root@2.31.11.15` has `/opt/playos-foundation` checked out (cloud-init
  clone) and `/opt/playos-cloud/identity` for the identity stack; cron is available.
  Public site is `https://playos.dev` (GitHub Pages), so files committed under
  `site/social/media/` are served at `https://playos.dev/social/media/<file>` after the
  Pages deploy.
- **GitHub Actions CI:** `playos-foundation/.github/workflows/web-verify.yml` triggers on
  `site/**`, `tools/**`, `docs/**` and the workflow file. Add `social/**` when the calendar
  lands.

### Gotchas that will cost hours

- **Instagram publishing requires a public HTTPS media URL.** The Graph API does not accept
  a local file upload for IG containers: `image_url`/`video_url` must be publicly reachable
  without auth, so media lives in `site/social/media/` (served by GitHub Pages at
  `https://playos.dev/social/media/...`) and must be deployed before publishing. Verify
  `curl -I` returns 200 before `--apply`; a deploy race is the top cause of IG
  "media fetch failed".
- **IG containers are two-step and asynchronous.** Create container (`POST /{ig-user-id}/media`),
  for video/Reels poll `GET /{creation-id}?fields=status_code` until `FINISHED` (bounded
  timeout, fail on `ERROR`/`EXPIRED`), then `POST /{ig-user-id}/media_publish`. Persist the
  pending `creation_id` in state before polling so a crash/retry resumes instead of
  creating a duplicate post.
- **Instagram/Facebook API versions move.** Pin the Graph version via
  `META_GRAPH_VERSION` (default `v23.0` at spec time; confirm the current stable version in
  the Meta developer console when T1 runs) and keep all endpoints/version in one constant.
- **Permissions and tokens:** use a **Page access token** (or system-user token with Page
  access), not a personal user token; `pages_manage_posts`, `pages_read_engagement`,
  `instagram_basic`, `instagram_content_publish`, `instagram_manage_insights` must be
  granted to the app and the app must be allowed on the Page/IG. Errors 190 (expired/
  invalid token), 200/10 (permission) and 100 (param) should surface with actionable
  messages; appsecret_proof is generated from `META_APP_SECRET` when set. For the owner's
  own Page in Development Mode basic calls usually work before App Review; production
  posting needs Live mode + App Review/Business Verification — record status honestly.
- **Never print or commit tokens/secrets.** Env lives in `/etc/playos-social.env` (mode
  600, root) on the VPS; state lives in `/var/lib/playos-social/state.json` (0700 dir);
  logs `/var/log/playos-social.log`. Dry-run must make **no network requests at all** —
  tests enforce this.
- **Do not publish unapproved content.** `approved: true` is a human decision; `--due`
  only considers approved, scheduled entries; captions must be truthful to shipped state
  (no unreleased features, no third-party game screenshots without permission).
- **Copyright/media:** use only PlayOS own assets (`site/assets/screenshots/`, rendered
  cards, `og.png`) or material explicitly cleared for marketing. Do not fetch or repost
  Store publisher screenshots/icons without permission. Keep `alt_text` required for
  image/carousel entries and add captions to videos; validate caption limits (IG ≤ 2200,
  FB ≤ 63,206).
- **Repository size:** commit compressed JPEG/PNG cards (target ≤ 500 KB each) and short
  MP4s only if needed; keep source screenshots as-is; media caps in validation prevent
  bloating GitHub Pages.
- **Concurrent Lane R edits:** S148 is touching `site/assets/screenshots`, `tools/`,
  `check_site.py` and `web-verify.yml`; S149/S150 also touch site/cloud/workflow. Do not
  modify those shared files in the same change set without rebasing after they land; add
  new files and append one CI step where possible.
- **Path safety:** calendar `id`/media paths are untrusted input for file access — allowlist
  `^[a-z0-9][a-z0-9-]{2,60}$` for ids, require media paths to start with
  `site/social/media/`, reject `..`/absolute/symlinks, allow only `.jpg/.jpeg/.png/.mp4`;
  build URLs with `urllib.parse.quote` and never log secret query params.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 152 — Facebook and Instagram Presence and Content Pipeline.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-152.md — the complete,
agent-ready spec. Also read playos-foundation/AGENTS.md, docs/web-motion.md,
tools/build-media.py, tools/check_site.py, site/assets/tokens.css,
.github/workflows/web-verify.yml, and check `git -C playos-foundation status` for
in-flight S148/S149/S150 work.

WORK ISOLATED: implement in playos-foundation only (new `social/`, `tools/social/`,
`site/social/`, `docs/social.md`; minimal CI/check additions after Lane R settles).
playos-spec and playos-memorymap are updated only at close-out (S152-T8). Operator tasks
(Meta Business portfolio/Page/Instagram/developer app/App Review/token and VPS env,
T1, plus approving the first post, T6) are human-owned: do not create social accounts,
submit App Review, or publish anything until the token exists and the entry is approved.

DELIVERABLE: calendar validator + seeded draft entries; branded renderer producing
1080x1350/1080x1080/1080x1920 media under site/social/media; stdlib Graph API publisher
with dry-run, state/idempotency, container polling, retries and unit tests using a fake
Graph server; VPS scheduler wrapper + docs; optional insights tool; CI check-social; after
T1 and approval, the first live Facebook + Instagram post and idempotent rerun evidence.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C
playos-foundation log --oneline -3, then read the files above. Commit per task. Run
`bash tools/check-social.sh`, `bash tools/check-site.sh`, and `web-verify` locally where
possible; in playos-spec run tools/check-sprints.sh and mdbook build at close-out. Follow
the task order; stop at T6 until credentials/approval exist and record it as a blocker
instead of inventing tokens or using personal accounts.
```

---

## Decisions locked

1. **Pipeline lives in `playos-foundation`**, new paths `social/` (calendar),
   `tools/social/` (code + tests), `site/social/media/` (public rendering output),
   `docs/social.md`. No new repository/service; no OS/device change.
2. **Media is served from GitHub Pages** at `https://playos.dev/social/media/` with
   `META_MEDIA_BASE` overridable. Renderer writes JPEG (quality ~90, RGB) PNG/JPEG cards
   under `site/social/media/`; committed `render.json` manifest pins source/output sha256
   and dimensions for `--check` (like `build-media.py --check`). Video/Reels media may be
   referenced by calendar path if committed within size caps; external public HTTPS URLs
   may be supplied via a validated `external_media` map or `META_MEDIA_BASE` (documented).
3. **Calendar is a single committed JSON file** `social/calendar.json` (stdlib
   parse/validate; no YAML dependency) with entries carrying `id`, `scheduled_at` (RFC3339
   UTC `Z`), `platforms`, `format`, `media` paths, `caption`, optional `link`, `alt_text`,
   `approved` (default false) and optional `render` hints (`title`, `eyebrow`,
   `screenshot`). New entries start `"approved": false`; a human flips it after review.
   `social/` is schema-versioned (`"version": 1`).
4. **Supported formats v1:** `image` (FB + IG feed), `carousel` (IG only, 2–10 images),
   `reel` (IG only, one MP4 9:16), `story` (IG only, image or MP4 9:16, no caption),
   `video` (FB only, one MP4), `text` (FB only, caption + optional link). Validator rejects
   unsupported platform/format combinations; FB multi-photo carousel and IG link stickers
   are **parked**.
5. **Graph API client is stdlib Python** (`urllib.request`/`json`/`hmac`) with a pinned
   `META_GRAPH_VERSION` env (default `v23.0`, confirm current at T1). Env keys:
   `META_PAGE_ID`, `META_IG_USER_ID`, `META_PAGE_ACCESS_TOKEN`, optional
   `META_APP_SECRET`, `META_GRAPH_VERSION`, `META_MEDIA_BASE`, `SOCIAL_STATE_FILE`.
   Request signing uses `appsecret_proof` when `META_APP_SECRET` is set.
6. **Idempotent state persists outside the repo on the VPS**
   (`/var/lib/playos-social/state.json`, overridable `--state`); default local state
   `social/state/published.json` is gitignored/documented as non-production. State entries
   record per-platform `post_id`/`media_id`/`creation_id`, `status`
   (`pending`/`published`/`failed`/`uncertain`), `published_at` and returned permalink.
   Pending IG container ids are written before polling so retries resume; an ambiguous
   network failure after a FB create is marked `uncertain` and not auto-retried. Atomic
   write (tmp + `os.replace`).
7. **Approval and scheduling are separate.** The publisher publishes only entries with
   `approved: true` and `scheduled_at <= now` under `--due`; `--entry ID` allows manual
   single-entry publishing of an approved entry; `--dry-run` is the default and prints the
   planned calls with no network and no state writes. `--apply` is required to publish.
8. **Scheduler runs on the VPS from the existing `/opt/playos-foundation` checkout** via
   `tools/social/run-scheduled.sh` (flock, clean-worktree check, fast-forward pull, one
   `publish.py --due --apply --json` run, log append) installed as a cron job or systemd
   timer documented in `docs/social.md`. Secrets live in `/etc/playos-social.env` (0600);
   the script refuses to run if env permissions are loose or tokens are missing. No GitHub
   Actions scheduling (persistent state and secrets are cleaner on the VPS).
9. **Content is truthful, accessible and approval-gated.** Drafts use only shipped facts
   from the site/roadmap/store and PlayOS-owned screenshots. Captions include UTM-tagged
   links (`utm_source=facebook|instagram`, `utm_medium=social`, `utm_campaign=<slug>`);
   `alt_text` is required for image and carousel entries (optional for story) and validated;
   no third-party media without permission; no unreleased feature claims. Comments/DM
   moderation stays manual in Meta Business Suite in v1 (API comment moderation parked).
10. **Insights are read-only and optional.** `tools/social/insights.py` pulls a bounded
    Page/IG metrics snapshot with explicit metric lists and reports permission errors as
    `unavailable` (never fabricates numbers). If App Review/permissions are not yet
    available, the tool ships tested against a fake server and the live pull is recorded
    as parked rather than failing the sprint.

---

## Design

### Calendar schema (`social/calendar.json`)

```json
{
  "version": 1,
  "entries": [
    {
      "id": "2027-01-store-on-ally",
      "scheduled_at": "2027-01-06T17:00:00Z",
      "platforms": ["facebook", "instagram"],
      "format": "image",
      "media": ["site/social/media/2027-01-store-on-ally-feed.jpg"],
      "alt_text": "PlayOS Store screen on the ROG Ally showing the game catalog",
      "caption": "The PlayOS Store on your handheld. Browse and install games straight from your ROG Ally.",
      "link": "https://store.playos.dev/?utm_source={platform}&utm_medium=social&utm_campaign=store-on-ally",
      "approved": false,
      "render": {
        "screenshot": "site/assets/screenshots/store.png",
        "eyebrow": "PlayOS Store",
        "title": "Games on your handheld"
      }
    }
  ]
}
```

- `{platform}` in `link` is substituted (`facebook`/`instagram`); for Instagram the link is
  appended to the caption (with a blank line) after length validation; Facebook passes it
  as `link`.
- Validation rules: unique ids matching `^[a-z0-9][a-z0-9-]{2,60}$`; `scheduled_at` RFC3339
  UTC with `Z`; platforms non-empty subset of `facebook`/`instagram`; format/platform matrix
  from decision 4; media paths relative under `site/social/media/`, no traversal/symlinks,
  allowed extensions, existing files, per-format counts (image/reel/story/video 1, carousel
  2–10), byte caps (image ≤ 8 MiB, video ≤ 100 MiB; warn above 5 MiB / 50 MiB), image
  dimensions by PNG/JPEG header (image/carousel feed 1080×1350 or 1080×1080 within IG 4:5–1.91:1
  range; story/reel 1080×1920 9:16; allow documented tolerance only if IG accepts it), caption
  required except `story` (and optional for image? require caption for image/carousel/video/
  text), caption limits per platform (IG ≤ 2200; FB ≤ 63,206), `alt_text` required for
  image/carousel, `link` https-only. Errors are specific and fail validation (exit 1).

### Renderer (`tools/social/render.py`)

- Reads `tokens.css` colour/font values (or a small parsed map), uses repo TTF fonts
  (`SpaceGrotesk-Bold.ttf`, `IBMPlexSans-*.ttf`, `IBMPlexMono-Regular.ttf`) and a source
  screenshot (`render.screenshot`, typically `site/assets/screenshots/<name>.png`).
- Templates: `feed` 1080×1350, `square` 1080×1080, `story` 1080×1920. Layout: dark PlayOS
  gradient/background (`--bg`, `--bg-soft`), framed screenshot with rounded corners/border,
  PlayOS wordmark, `eyebrow` kicker, `title` headline, optional footer `playos.dev`; keep
  text inside safe margins; no text clipping; use theme tokens rather than ad-hoc colours.
- Commands: `--all` renders every calendar entry (or `--entry id`), writes
  `site/social/media/<id>-{feed,square,story}.jpg` (or per entry media references) and
  updates `social/render.json` manifest (`source` screenshot sha256, output file/bytes/sha256/
  width/height, template version); `--check` verifies manifest/files/hash/dimensions without
  rewriting (CI-safe). Requires Pillow (CI already installs it); fail clearly if Pillow is
  missing. Renderer is a developer tool — no runtime dependency for publisher/validator.
- Seed at least 5 draft entries (all `approved: false`) grounded in shipped facts and real
  shell screenshots (e.g. Home/ROG Ally, Store, Account/PlayOSUniverse, Library/Game
  Detail, Settings/Power), each with rendered feed media committed and reviewed visually
  once (optional square/story variants for at least 2 entries).

### Publisher (`tools/social/publish.py`)

- CLI: `--calendar FILE` (default `social/calendar.json`), `--state FILE` (default
  `social/state/published.json`), `--dry-run` (default), `--apply`, `--due`, `--entry ID`,
  `--platform facebook|instagram`, `--now ISO8601` (tests), `--graph-base URL` (tests/fake
  server; default `https://graph.facebook.com`), `--media-base URL`, `--timeout SECONDS`,
  `--poll-interval`, `--max-polls`, `--json`, `--check-auth` (read-only Page/IG discovery).
- Output: one JSON object (`ok`, `dry_run`, `published[]`, `skipped[]`, `errors[]`,
  `planned[]` in dry-run) and human summary on stderr; exit 0 on success/no-op, 1 on any
  error, 2 on usage/validation failure.
- Graph calls per format as decided: Page feed/photos/videos; IG media container + poll +
  media_publish; carousel child containers + parent; story/reel `media_type`; `alt_text`
  where supported; `appsecret_proof` if secret set; bounded retries on 429/5xx with backoff
  and Retry-After cap; actionable errors for 190/200/100.
- Tests (`tools/social/tests/`, stdlib `unittest`) run a local fake Graph HTTP server via
  `--graph-base`: assert exact paths/methods/forms for every format, container polling
  (pending → finished, timeout, ERROR), idempotent skip on second run, pending-container
  resume, uncertain FB handling, dry-run zero network/writes, validation failures,
  `appsecret_proof` computation, caption/link composition, secret never printed.

### Scheduler and VPS runbook

`tools/social/run-scheduled.sh`:

- Requires `/etc/playos-social.env` (root, 0600) exporting the `META_*` + state/log vars;
  refuses loose permissions or missing token/IDs; uses `flock` on
  `/var/lock/playos-social.lock`; `cd /opt/playos-foundation` (env override `SOCIAL_REPO`),
  refuses a dirty worktree, `git fetch --quiet && git pull --ff-only --quiet` (bounded),
  runs `python3 tools/social/publish.py --calendar social/calendar.json --state
  "$SOCIAL_STATE_FILE" --due --apply --json`; appends one bounded log line/summary to
  `/var/log/playos-social.log`; supports `SOCIAL_DRY_RUN=1` for rehearsal.
- `docs/social.md` documents installation: create `/etc/playos-social.env` (0600) and
  `/var/lib/playos-social` (0700), install cron `*/10 * * * * root /opt/playos-foundation/
  tools/social/run-scheduled.sh >> /var/log/playos-social.log 2>&1` (or equivalent systemd
  timer), rotation/manual `tail`, rotation of tokens, emergency disable (comment cron),
  deleting/replacing posts via Meta Business Suite/Graph Explorer.

### Insights (`tools/social/insights.py`)

`--since/--until` (YYYY-MM-DD), `--json`, fake-server tests; pulls bounded Page insights
(`page_impressions_unique`, `page_post_engagements` etc.) and IG user insights
(`reach`, `follower_count`, `total_interactions` — confirm metric availability at T1 time),
writes/prints a snapshot with `unavailable` per metric on permission errors; optional
weekly cron documented; no fabrication.

### Content plan and docs

`docs/social.md` covers: channels/handles, audience and pillars (Store releases and new
games, PlayOS features/OS clips, developer/SDK path, community/roadmap), cadence (start
2–3 posts/week), caption/alt-text style, UTM convention, approval flow (draft in calendar →
human flips `approved` → scheduler publishes), media specs and limits, token rotation,
copyright rules, comments moderation (manual), incident/deletion runbook, VPS scheduler
install, insights, and parked items. Update `playos-foundation/AGENTS.md` with where
social lives and the no-secrets rule.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | `social/calendar.json` (+ schema/examples), `tools/social/{calendar,publish,render,insights}.py` + tests + `tools/check-social.sh`, `site/social/media/` rendered cards + `social/render.json` manifest, `docs/social.md`, AGENTS/README pointers, `web-verify.yml` + deploy check hookup (after S148/S149/S150 settle), `.gitignore` for `social/state/` |
| `playos-spec` | This sprint, Result, roadmap + SUMMARY status (S152) |
| `playos-memorymap` | `STATUS.md` row for S152 + pin, recipe/notes if needed |

**No other repo changes:** `playos-cloud`, `playos-marketplace`, `playos-refdistro`,
`playos-init`, `playos-runtime`, `playos-platform-api`, `playos-shell` unchanged. No
`versions.lock` bump; no OS/image/device work. VPS scheduler installation is an operations
step (documented) using the existing `/opt/playos-foundation` checkout.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S152-T1 | **Operator (human):** create Meta Business portfolio + PlayOS Facebook Page + Instagram Professional account linked to it; Meta Developer Business app with Pages API/Instagram Graph API, privacy `https://playos.dev/privacy.html`, terms `https://playos.dev/terms.html`, data-deletion URL; app roles for owner; Business Verification/App Review as needed; system-user/long-lived Page token + `META_PAGE_ID`/`META_IG_USER_ID`(/`META_APP_SECRET`); place in `/etc/playos-social.env` (0600) on VPS; confirm `publish.py --check-auth` once available | operator (Meta/VPS) | not started |
| S152-T2 | Add calendar schema, loader/validator + unit tests; create `social/calendar.json` with seeded truthful draft entries (`approved:false`) and schema doc in `docs/social.md`; `tools/check-social.sh` skeleton + CI path filter (`social/**`) | `playos-foundation` | not started |
| S152-T3 | Implement `tools/social/render.py` (tokens/fonts/screenshots → feed/square/story JPEGs + `social/render.json` manifest; `--all/--entry/--check`); render and commit media for ≥5 seeded entries under `site/social/media/`; visual review + `--check` pass | `playos-foundation` | not started |
| S152-T4 | Implement `tools/social/publish.py` (formats, Graph client, appsecret_proof, container polling, retries, pending/state idempotency, dry-run default, `--check-auth`, JSON output) + fake Graph server tests; integrate validation + tests + renderer check into `tools/check-social.sh`; wire web-verify (after Lane R settles) | `playos-foundation` | not started |
| S152-T5 | Add `tools/social/run-scheduled.sh` scheduler wrapper + `docs/social.md` VPS runbook (env 0600, state dir, flock, cron/systemd, token rotation, emergency disable); install on VPS and verify a dry-run scheduled execution with lock/log/state paths | `playos-foundation` (VPS ops) | not started |
| S152-T6 | **First live publish (operator-approved):** confirm media URLs return 200 on `playos.dev`, human flips `approved:true` on one entry, run `--dry-run` then `--apply` (or scheduled run); record FB post id/permalink + IG media id/permalink; rerun to prove idempotent no-op; optionally remove/reschedule test post if requested | `playos-foundation` (VPS/operator) | not started |
| S152-T7 | Implement `tools/social/insights.py` (bounded Page/IG metrics, fake-server tests, permission-error `unavailable`) + docs/optional cron; if live permissions unavailable, record parked honestly | `playos-foundation` | not started |
| S152-T8 | Close-out: Result with evidence, roadmap/SUMMARY/STATUS updates, memorymap pin/recipe, docs/AGENTS final, commit/push each repo | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Meta assets exist and are recorded (Page ID, IG Business ID, Page/IG linked, app/Live-or-
   Development status, App Review/Business Verification state) and `publish.py --check-auth`
   returns the Page and linked `instagram_business_account` id using the VPS env (no token
   printed).
2. `social/calendar.json` validates (≥5 seeded truthful draft entries, all unapproved by
   default); `tools/social/render.py --all` produces feed 1080×1350, square 1080×1080 and
   story 1080×1920 cards for seeded entries, committed under `site/social/media/` with
   `social/render.json` manifest; images are publicly reachable (HTTP 200) at
   `https://playos.dev/social/media/<file>` after Pages deploy.
3. `tools/check-social.sh` passes in CI (or locally if CI not yet updated): Python compile,
   calendar validation, fake-Graph publisher tests, renderer `--check`; it needs no network
   or secrets; dry-run mode makes zero network calls and writes no state (test-enforced).
4. Publisher unit tests cover image/carousel/reel/story/video/text payloads, IG container
   polling + timeout/ERROR, idempotent second-run no-op, pending-container resume, FB
   `uncertain` path, retries on 429/5xx, `appsecret_proof`, validation rejections, caption
   limits and link/UTM composition.
5. One human-approved entry is published live to the Facebook Page and Instagram and the
   returned post/media IDs + permalinks are recorded in state; a second `--due --apply` run
   publishes nothing (`skipped: already_published`); the published post is publicly visible.
6. VPS scheduler installed and verified with a dry-run and one scheduled/live run: env file
   mode 600, state dir 0700, lock/log paths, dirty-worktree refusal; no secrets in repo, logs
   or Results.
7. `docs/social.md` documents channels/pillars/cadence, approval, media specs/limits,
   UTM/copy/alt-text/copyright rules, token rotation, deletion/incident runbook, scheduler
   install and parked items; `AGENTS.md` updated.
8. `tools/social/insights.py` tested against the fake server; live snapshot recorded or
   parked honestly if permissions are not yet granted.
9. `check-sprints.sh`/`mdbook build` pass; spec Result/roadmap/SUMMARY and memorymap STATUS
   updated; no OS/image/ABI changes; no unrelated site/repo regressions (`check-site.sh`,
   `check-web-tokens.sh` remain green).

---

## Test Strategy

- **Host unit tests (`python3 -m unittest` in `tools/social/tests/`):** calendar validation
  (valid/invalid cases), renderer manifest check (with Pillow), publisher against a local
  fake Graph HTTP server for every format, container polling, idempotency/resume, retries,
  dry-run no-network, insights parsing/permission errors.
- **Static/CI checks:** `tools/check-social.sh` (compile, validate, tests, render check) run
  by `web-verify.yml` alongside `check-site.sh`/`check-web-tokens.sh`/`check-public-auth.sh`;
  `tools/check-site.sh` remains green with the new `site/social/media/` files.
- **VPS ops verification:** env/state permissions, `run-scheduled.sh` dry-run, lock, log,
  dirty-worktree refusal, cron/systemd installation documented and observed.
- **Live Meta evidence (operator-authorized):** `--check-auth` read, media URL HTTP 200,
  first approved FB + IG publish with returned IDs/permalinks, idempotent rerun.
- **No QEMU/device/ROG Ally testing** — this sprint is marketing web tooling with no OS
  image change.

---

## Risks

| Risk | Mitigation |
|---|---|
| Meta App Review/Business Verification delays posting | Start the app/verification in T1 while code lands; operate own Page in Development Mode with owner roles for initial tests; record status honestly; no personal-account workarounds |
| Token expiry/rotation breaks scheduled posts | System-user/long-lived Page token; document 60-day rotation; actionable 190 error; scheduler refuses missing env; clear log line |
| Duplicate or partial posts on retry | Persistent state with pending container ids, atomic writes, resume before recreate; FB ambiguous transport failure marked `uncertain` and not auto-retried |
| IG media fetch fails | Media committed under `site/social/media/`, public HTTPS check before publish, deploy ordering documented, validated URLs/dimensions/sizes |
| Wrong or unapproved content published | `approved:false` default, `--due`/`--dry-run` defaults, validation of claims/links/captions; human approval step is explicit |
| Secrets leaked to git/logs | Env only on VPS `/etc/playos-social.env` 0600, state/log outside repo, no token printing, tests assert redaction, `.gitignore` for local state |
| Repo bloat / site checks fail | JPEG cards ≤500 KB target with validation caps, Pillow render manifest, run `check-site.sh`/CI after adding media |
| Conflicts with S148–S150 Lane R edits | New files only until Lane R settles; rebase/append minimal CI and checker hooks after; do not edit tokens/screenshots/pages |
| Copyright/third-party media misuse | Only PlayOS-owned screenshots/renders or cleared media; no Store publisher assets without permission; documented rules |
| Insights permissions unavailable | Tool ships tested against fake server; live pull reports `unavailable`/parked rather than failing |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
