# Sprint 172 — Multi-Platform Social Footprint, Cross-Posting Pipeline and Community Channels

**Goal:** Give PlayOS one coherent, truthful, branded presence across every relevant social and
community channel beyond the [Sprint 152](Sprint-152.md) Facebook/Instagram core: a committed
official-accounts registry and a website "Official channels" page, an owned News page + Atom
feed on `playos.dev`, a multi-platform extension of the S152 content pipeline (Bluesky,
Mastodon, X, Threads, YouTube, TikTok and Discord webhook), a clip/thumbnail renderer for
short-form video, a Discord community + GitHub Discussions/Reddit runbook, marketing pillars
that say what PlayOS is, where it stands and where it goes, and a seeded launch calendar — no
OS/image/ABI change.

**Primary outcome:** Once the operator has claimed the accounts (S172-T1), an approved calendar
entry publishes through the shared pipeline to every targeted channel — idempotent, dry-run by
default, cost- and quota-guarded — while the official channel list, news and Atom feed are
served from `playos.dev`, and `tools/check-social.sh` validates registry, calendar, adapters,
renderer, clips and feeds offline.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready.
Operator-gated on account claiming/creation and platform credentials/audits (S172-T1) and on
the first human-approved posts (S172-T10). Code tasks S172-T2..T9 can be implemented before any
credentials exist and must run fully offline/dry-run until then.

**Sequencing:** Extends [Sprint 152](Sprint-152.md) (the Facebook/Instagram core pipeline:
calendar, renderer, publisher, scheduler in `playos-foundation`). **S152-T2..T5 must land (or
land in the same wave) before S172-T3..T6**; S172 adds platforms, the owned hub and the
community layer on top of the same files. Reuses S141/S143/S144 site assets and checks, S148
media tooling, S150 i18n (`en`/`de`), S154 brand/licensing (assets are already cleared), S153
addresses (bios/contacts, when it lands) and leaves S155 trademark enforcement (impersonation)
parked. Touches `playos-foundation`, `playos-spec`, `playos-memorymap`, plus one DNS TXT record
at the domain registrar (operator). **No changes** to `playos-cloud`, `playos-marketplace`,
`playos-refdistro`, `playos-init`, `playos-runtime`, `playos-platform-api` or `playos-shell`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-foundation playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, [Sprint 152](Sprint-152.md) (the pipeline you extend),
`playos-foundation/AGENTS.md`, `playos-foundation/docs/social.md` (once S152 lands),
`playos-foundation/site/assets/tokens.css`, `tools/build-media.py`, `tools/check_site.py`,
`.github/workflows/{deploy.yml,web-verify.yml}`, and the `site/assets/screenshots/` sources.
Check `git -C playos-foundation status` for in-flight work — do not mix this sprint into it.

### State of the world (verified 2027-01-02)

- **S152 is specified, not implemented.** `social/calendar.json`, `tools/social/`,
  `site/social/media/`, `docs/social.md` do not exist yet. If S152-T2..T5 have not landed when
  you start, implement them first (the calendar/renderer/publisher/scheduler are the core this
  sprint extends); do not fork a second pipeline.
- **No official social account exists yet** for PlayOS. Manual probes on 2027-01-02 found:

  | Channel | `@playos` | Alternative | Finding |
  |---|---|---|---|
  | YouTube | **taken** — unrelated channel "Lajos" | `@playosdev`, `@playosfoundation` return 404 | claim `@playosdev` (default) |
  | TikTok | **taken** — unrelated individual profile | `@playosdev`, `@playosfoundation`, `@playos_official` not found | claim `@playosdev` (default) |
  | Bluesky | `playos.bsky.social` **taken** (created 2025-04-21, 0 posts, 16 followers) | custom domain handle `playos.dev` | claim `playos.dev` via `_atproto.playos.dev` DNS TXT — do not use a `.bsky.social` name as the primary |
  | X | resolver reported not found (not authoritative) | `@playosdev` | confirm in-app; prefer `@playos`, fallback `@playosdev` |
  | Instagram | unauthenticated probe returned "Page Not Found" | `@playosdev` | confirm in-app; likely available (also S152-T1) |
  | Threads | linked to the Instagram account | — | created after IG in the Meta apps (S152-T1) |
  | Mastodon | `mastodon.social/@playos` and `/@playosdev` both 404 | — | claim `@playos@mastodon.social` (default instance; operator may choose another) |
  | GitHub | user `playos` is an unrelated personal account | org **`PlayOS-Foundation` exists** (15 public repos) | use the org; add website/social links to the org profile; the `playos` user is not ours |
  | Discord | no server | — | create the PlayOS server + `#announcements` webhook (operator) |
  | Reddit | probes blocked (HTTP 302) | `r/playos`, `u/playos` | operator must confirm in-app; subreddit creation needs account age/karma |

- **DNS:** `playos.dev` nameservers are GoDaddy (`ns57/ns58.domaincontrol.com`). There is **no
  `_atproto` TXT**, no MX, and DMARC is `p=quarantine` with a GoDaddy `rua`. S153 will move DNS
  to Cloudflare; the `_atproto` TXT can be added at GoDaddy now (record value is `did=<DID>` of
  the created Bluesky account).
- **Website facts to stay truthful to:** `dev-latest` 0.3.57 (no production release yet);
  Store snapshot has 8 sample apps (`com.playos.sample-*`); shipped highlights are cloud saves,
  publisher self-service, agent-native SDK, game recipes/procedural assets; planned: Intel PCs
  with AMD/NVIDIA GPUs; in progress: microSD Ally validation; not scheduled: media apps,
  remote play, online multiplayer (`site/index.html#coming`). `site/assets/screenshots/` has 12
  real 1920×1080 shell PNGs; `tour.mp4/webm`, `demo.html`, `og.png`, brand page, i18n `en`/`de`
  and the GoatCounter event hooks already exist.
- **VPS:** `ssh root@2.31.11.15` has `/opt/playos-foundation` and `/opt/playos-cloud/identity`.
  Social secrets live in `/etc/playos-social.env` (0600), state in `/var/lib/playos-social/`
  (0700), logs `/var/log/playos-social.log` (S152 decision 8).

### Gotchas that will cost hours

- **Squatted handles are not ours.** Never buy, contact or impersonate the holders of
  `@playos` on YouTube/TikTok, `playos.bsky.social`, the GitHub user `playos` or any other
  name-similar account. Record them `squatted`/`unrelated` in `social/accounts.json`, and let
  `site/channels.html` state plainly that only listed accounts are official.
- **Bluesky custom-domain handle:** the account is created with a temporary
  `*.bsky.social` handle, then the operator adds DNS TXT `_atproto.playos.dev` = `did=did:plc:…`
  and updates the handle (`com.atproto.identity.updateHandle`); verify with
  `com.atproto.identity.resolveHandle?handle=playos.dev` after TTL. The DID comes from the
  created account — never hardcode it in the repo (the registry records the handle only).
- **X is pay-per-use:** `Post: Create` **$0.015/request**, but `Post: Create (with URL)`
  **$0.200/request** ([pricing docs](https://docs.x.com/x-api/getting-started/pricing)). Default
  X posts carry **no URL** (profile link is enough); links only with `X_ALLOW_LINK_IN_POST=1`.
  `X_ENABLED` defaults to `0`; a local monthly budget guard refuses posts that would exceed
  `X_MONTHLY_BUDGET_USD`; never enable auto-recharge.
- **YouTube quota:** `videos.insert` is its own bucket (100/day default) and every other
  endpoint shares **10,000 units/day**; `search.list` has its own 100/day bucket
  ([quota cost](https://developers.google.com/youtube/v3/determine_quota_cost)). Uploads from an
  unverified API client may be restricted — keep `YOUTUBE_PRIVACY=unlisted` until the operator
  confirms public visibility and completes any API audit; thumbnails are 1280×720 and ≤ 2 MB.
- **TikTok audit gate:** until the Content Posting API audit passes, direct posts are
  **private viewing only**; before every post call *Query Creator Info*; `PULL_FROM_URL` needs
  the media host/prefix verified on the TikTok app (`https://playos.dev/social/media/`);
  access tokens expire in 24 h and refresh tokens rotate — persist the rotated token in state
  and never log it ([TikTok docs](https://developers.tiktok.com/doc/content-posting-api-get-started)).
- **Threads is a separate Meta API host** (`https://graph.threads.net`) with its own
  permissions and two-step publish (`/{user-id}/threads` → `/{user-id}/threads_publish`); do
  not reuse the S152 Facebook Graph endpoints for it.
- **Mastodon:** send `Idempotency-Key` on `POST /api/v1/statuses`; `/api/v2/media` may answer
  `202` while processing — poll before posting; read the instance character limit from
  `/api/v1/instance` (500 on `mastodon.social`) instead of hardcoding ([Mastodon API](https://docs.joinmastodon.org/methods/statuses/)).
- **Discord webhook URL is a bearer secret** (anyone holding it can post). Store it only in
  `/etc/playos-social.env` (0600); `content` ≤ 2000 chars; webhook rate limit ≈ 5 requests/2 s
  — one post per entry, back off on 429.
- **Caption limits (validate per platform):** X 280, Bluesky 300 graphemes, Threads 500,
  Mastodon 500 (instance), Instagram 2200, Facebook 63,206, TikTok 2200, Discord 2000,
  YouTube title 100 / description 5000. Link text counts toward the limit.
- **No identical blasts.** Cross-posting the same sentence everywhere reads as spam and
  breaks platform norms (Reddit self-promotion, X link cost, hashtags). Write per-platform
  captions; the pipeline already supports `captions` overrides per platform.
- **No engagement automation.** The pipeline publishes our own content and reads metrics; it
  never auto-follows, likes, comments, DMs or replies. Comments/DMs stay manual.
- **GitHub Pages deploy race** (same as S152): pull-based platforms (Instagram, Threads,
  TikTok, YouTube thumbnail URLs) fetch `https://playos.dev/social/media/...`; confirm HTTP
  200 before `--apply`.
- **Screenshots may leak personal data.** Re-check every screenshot/clip for profile names,
  SSIDs, emails, tokens or IPs before publishing (the S141 truth pass covers the committed
  set; new ROG captures do not).
- **Reddit probes are blocked**; do not assume `r/playos` exists or is available from a probe.
- **Concurrent Lane V/other edits:** `playos-foundation` shared checkers (`check_site.py`,
  `i18n` files, `web-verify.yml`, sitemap) may be touched by other sprints; rebase before
  editing and keep new files additive.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 172 — Multi-Platform Social Footprint, Cross-Posting Pipeline and
Community Channels.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-172.md and Sprint-152.md
in the same directory (the pipeline you extend). Also read playos-foundation/AGENTS.md,
docs/social.md (if S152 landed), tools/check_site.py, site/assets/tokens.css, site/i18n/en.json
+ de.json, .github/workflows/web-verify.yml, and check `git -C playos-foundation status`.

WORK IS ISOLATED: playos-foundation only (new social/accounts.json, social/news.json,
tools/social/adapters/, tools/social/{accounts,news,clip,draft}.py, site/channels.html,
site/news.html, site/feed.xml, docs/community.md; extensions to social/calendar.json (schema
v2), tools/social/{calendar,render,publish,insights}.py, tools/check-social.sh, check_site.py,
sitemap, footer, i18n en/de; tests). playos-spec and playos-memorymap are updated at close-out
(S172-T11). Operator tasks (account claiming, DNS TXT, tokens, first approval, T1/T10) are
human-owned: never create accounts, buy handles, submit platform audits or publish anything
without the credentials and explicit approval.

IF S152-T2..T5 HAVE NOT LANDED: implement those first (calendar/renderer/publisher/scheduler
core), then continue with S172-T3 onwards.

DELIVERABLE: accounts registry + generated Official channels page; calendar schema v2 with
multi-platform limits; adapters for bluesky, mastodon, x, discord, threads (and youtube/tiktok
video) with dry-run default, idempotent state, retries, cost/quota/audit guards and fake-server
tests; renderer wide/thumb templates + clip.py storyboard→MP4; news.json → news.html +
feed.xml (Atom); community runbook (Discord/GitHub Discussions/Reddit/LinkedIn) + webhook
announcements; draft.py release/milestone drafts; insights/UTM/KPI docs; >=12 seeded unapproved
launch entries; after T1 + approval, first live posts with recorded IDs and an idempotent rerun.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-foundation status -sb && git -C
playos-foundation log --oneline -3. Commit per task. Run `bash tools/check-social.sh`,
`bash tools/check-site.sh`, `bash tools/check-web-tokens.sh`, `python3 tools/i18n-check.py`,
and foundation Playwright (PORT=18099) locally where possible; in playos-spec run
tools/check-sprints.sh and mdbook build at close-out. Stop at operator gates and record them
as blockers instead of inventing credentials or publishing unapproved content.
```

---

## Platform inventory and channel matrix (research, 2027-01-02)

| Channel | Role in the footprint | Official identity (target) | Automation | Formats | Cost / limits | Gate |
|---|---|---|---|---|---|---|
| **playos.dev** (`/news.html`, `/feed.xml`, `/channels.html`) | Owned hub — the canonical source every post links to | domain owned | static generation from repo | news posts, Atom feed, channel list | free (GitHub Pages) | code only |
| **GitHub** (`PlayOS-Foundation`) | Developer hub: source, releases, issue tracker | org exists (15 repos) | Releases/Discussions (API read), manual | release notes, discussions, issues | free | org profile social links (operator) |
| **YouTube** | Flagship video: explainers, demos, Shorts | `@playosdev` | Data API v3 (OAuth refresh token): `videos.insert`, `thumbnails.set` | 16:9 video, 9:16 Shorts, 1280×720 thumbnails | free; 100 uploads/day bucket + 10k units/day | Google Cloud project + OAuth; confirm public visibility/API audit |
| **X** | Fast updates, indie-dev/tech community | `@playos` if free, else `@playosdev` | X API v2 pay-per-use (OAuth 1.0a user context), media upload | text, image, short video, thread | **$0.015/post; $0.20/post with URL**; credits, spending limit | operator buys credits; `X_ENABLED=0` default + budget guard |
| **Bluesky** | Dev/open-web community; domain-verified identity | `playos.dev` (custom domain handle) | AT Protocol XRPC (app password): `uploadBlob`, `com.atproto.repo.createRecord` | text (300), images (4), video | free | operator creates account + `_atproto` TXT |
| **Mastodon** | Fediverse, Linux/open-source community | `@playos@mastodon.social` | REST API (user token, `Idempotency-Key`), media v2 | text (500), images (4), video, polls | free | operator creates account + token |
| **Threads** | Meta text social, linked to Instagram | `@playos` | Threads API (`graph.threads.net`) two-step publish | text (500), image, carousel, video | free | Meta app + review (shares S152-T1) |
| **Facebook Page** | Mainstream reach (S152) | Page "PlayOS" | Graph API (S152-T4) | image, video, text | free | Meta Business/App Review (S152-T1) |
| **Instagram** | Visual + Reels (S152) | `@playos` if free, else `@playosdev` | Graph API (S152-T4) | image, carousel, reel, story | free | Meta (S152-T1) |
| **TikTok** | Short-video discovery | `@playosdev` | Content Posting API direct post (`PULL_FROM_URL`), token refresh | 9:16 short video (and photo post) | free | developer app + Content Posting audit (unaudited = private only) |
| **Discord** | Primary community + support hub | "PlayOS" server, `#announcements` webhook | webhook announcements (no bot) + manual community | text/embed announcements | free | operator creates server + webhook |
| **Reddit** | Reserved community (`r/playos`) + milestone posts | `u/playos` / `r/playos` (confirm) | manual in v1 (API parked) | text/link posts | free | operator confirms/creates (age/karma rule) |
| **LinkedIn** | Publisher/B2B/OEM credibility *(optional)* | company page | manual (API partner-gated) | text/image, 1–2/month | free | operator (optional) |
| **Parked** | Matrix, Telegram, Lemmy, PeerTube, Hacker News/Lobsters launches | — | manual/opportunistic | — | — | evaluated and documented as parked; see `docs/community.md` |

**Communication channels (support/contact routing):**

| Channel | Purpose | Owner | Notes |
|---|---|---|---|
| Discord `#support` / `#feedback` | Player help, community chat | moderators | bug reports escalate to GitHub Issues |
| GitHub Discussions (`playos-spec`, `playos-foundation`, `playos-tools`) | Developer Q&A, ideas, show-and-tell | maintainers | operator enables Discussions; categories in `docs/community.md` |
| GitHub Issues | Reproducible bugs, feature requests | maintainers | existing repo templates |
| `playos.dev/news.html` + Atom feed | Announcements, changelog | foundation | generated from `social/news.json` |
| `hello@` / `publishers@` / `support@` / `security@` / `abuse@` (S153) | Contact, publisher onboarding, support, security disclosure, impersonation reports | operator | `security.txt` once S153 lands; until then `hello@playos.dev` |
| X/Instagram/TikTok/Facebook DMs | **not** a support channel | — | bio directs to `playos.dev` and `support@`; replies stay manual |

**Messaging pillars (what PlayOS is, where it stands, where it goes):**

1. **What is PlayOS** — an open-source, controller-first console operating system for handheld
   and desktop gaming PCs: boots straight into your game library, no desktop, no setup.
2. **Today (shipped — verify against `site/index.html` before drafting):** controller-first
   everything, ~3 s boot and 100% direct scanout on the ROG Ally, read-only system + A/B
   updates with 3-strike rollback, sandboxed games, local profiles/guest, built-in Store,
   PlayOSUniverse accounts, cloud saves, publisher self-service, themes/accessibility,
   screenshots/gallery, TDP/charge-limit/brightness settings.
3. **Demos and clips** — boot-to-shell, launching a game, install from the Store, controller
   navigation, OSK, quick menu, power/TDP; short vertical clips for Shorts/TikTok/Reels.
4. **Developers and the SDK** — one stable C API (`libplayos`), raylib and SDL3 starters, raw
   GL/Vulkan, desktop/emulator/build-device profiles, agent-native tooling (`playos context`,
   `playos explain`, project `AGENTS.md`, MCP server), recipes and procedural assets, samples.
5. **Store and publishers** — self-service publisher applications, signed packages, dev/beta/
   prod channels, Store catalog on-device and on the web (`store.playos.dev`).
6. **Roadmap, in the open** — spec-driven development, 15 open repositories, roadmap/ADR links;
   planned: Intel PCs with AMD/NVIDIA; in progress: microSD Ally validation; not scheduled:
   media apps, remote play, online multiplayer. Never promise dates.
7. **Community and UGC** — player screenshots/clips, showcase, polls, community games.
8. **Build in the open** — the spec-first, agent-assisted engineering story: every feature
   starts as a sprint, ADRs are append-only, `versions.lock` pins what ships.

**Cadence (starting point, adjusted after 30 days of data):** 1 YouTube video every 2 weeks
(+ Shorts from it, 2–3/week), 3–5 X/Bluesky/Mastodon posts per week (native per-platform
copy, cross-posted where appropriate), 2–3 Instagram/Facebook posts per week (S152), 2–4
TikTok clips per week once the audit passes, Discord announcements on releases/milestones
only, Reddit milestones only, LinkedIn 1–2/month optional.

**First 30-day launch series (seed entries, all `approved:false`):** "What is PlayOS" image +
short; ROG Ally boot clip; Store browse/install clip; Profiles feature card; Sandbox + A/B
rollback explainer; "How PlayOS is built (spec-driven, open)" developer post; SDK quickstart
clip; "Publish on the PlayOS Store" publisher post; PlayOSUniverse accounts/cloud saves card;
roadmap "where PlayOS is going" image (Intel PC planned, microSD in progress, media/remote
play not scheduled); Discord/community launch announcement; milestone announcement (first
release/Store addition).

---

## Decisions locked

1. **S172 extends S152; one pipeline in `playos-foundation`.** No new repo or service. New
   paths: `social/accounts.json`, `social/news.json`, `social/clips/`, `tools/social/adapters/`,
   `tools/social/{accounts,news,clip,draft}.py`, `site/channels.html`, `site/news.html`,
   `site/feed.xml`, `docs/community.md`; extensions to `social/calendar.json` (schema v2),
   `tools/social/{calendar,render,publish,insights}.py`, `tools/check-social.sh`,
   `tools/check_site.py`, `site/sitemap.xml`, footer, i18n `en`/`de`, Playwright checks.
2. **`social/accounts.json` is the single source of truth for official channels.** Schema v1:
   `channels[]` with `channel` (`youtube|x|bluesky|mastodon|threads|instagram|facebook|tiktok|
   discord|reddit|linkedin|github`), `handle`, `url` (https), `display_name`, `status`
   (`claimed|reserved|available|squatted|unrelated|pending`), `owner` (`official|third-party`),
   `automation` (`api|webhook|manual|none`), `verified_on` (YYYY-MM-DD), optional `notes`,
   optional `dns_handle` (Bluesky custom domain). `tools/social/accounts.py` validates (unique
   channel entries where status is claimed/reserved, https URLs, enum values) and generates
   `site/channels.html` (`--check` verifies generated file matches the registry). Only
   `claimed`/`reserved` official entries are rendered as official links; `squatted`/`unrelated`
   entries are recorded for reference and **never rendered as links**.
3. **Official channels page.** `site/channels.html` is a full page (footer, i18n `en`/`de`,
   canonical/OG metadata, sitemap entry, `FULL_PAGES` in `check_site.py`) listing the official
   accounts with `rel="me"` links (Mastodon/Bluesky verification), a note that accounts not
   listed are not PlayOS, and a reporting contact. Footer gets an "Official channels" link.
4. **Handle policy.** Prefer `@playos` where free (X, Instagram, Threads, Mastodon, Reddit);
   fall back to `@playosdev` (YouTube, TikTok); Bluesky uses the domain handle `playos.dev`
   verified through DNS TXT `_atproto.playos.dev` (a temporary `*.bsky.social` handle exists
   only during setup and is not recorded as primary). Facebook Page/Instagram follow S152-T1.
   Never create name-similar accounts to shadow squatters; never buy usernames.
5. **Calendar schema v2** (validator accepts v1 entries and v2; new entries use `"version": 2`):
   platforms extend S152 with `threads`, `x`, `bluesky`, `mastodon`, `youtube`, `tiktok`,
   `discord`. Formats extend S152 with `short` (9:16 video: youtube, tiktok) and extend
   `text`/`image` to the new platforms; `carousel` supports instagram + threads; `reel` and
   `story` stay instagram; `video` supports facebook + youtube. Per-platform overrides:
   `captions: {"x": "...", "bluesky": "..."}` (fallback `caption`), `links: {"x": null}` (omit
   a link for a platform), and `title`/`description` for youtube (≤100/5000). Validation
   enforces each platform's caption/format limit, media type/size/dimensions per format and
   platform, and the format/platform matrix. All existing S152 v1 entries stay valid.
6. **Adapters are stdlib Python modules** under `tools/social/adapters/<platform>.py` behind a
   common interface (`validate(entry, platform)`, `plan(entry, platform, ctx)`,
   `publish(entry, platform, ctx, state)`), using `urllib.request`, with no third-party
   dependencies. The publisher keeps S152 semantics: `--dry-run` default (zero network, zero
   writes), `--apply` required, `--due`/`--entry`, JSON output, per-`entry_id/platform` state
   (`pending`/`published`/`failed`/`uncertain`, remote ids, permalinks, pending containers/tokens),
   atomic writes, bounded retries/backoff, actionable error mapping and secret redaction.
   Adapters with missing credentials are skipped as `unconfigured` in `--due` runs (exit 0) and
   error clearly for an explicit `--entry`.
7. **Platform credentials and guards** (env in `/etc/playos-social.env`, 0600; documented in
   `docs/social.md`; never committed or logged):
   - `BLUESKY_IDENTIFIER`, `BLUESKY_APP_PASSWORD`
   - `MASTODON_BASE_URL` (default `https://mastodon.social`), `MASTODON_ACCESS_TOKEN`
   - `X_API_KEY`, `X_API_SECRET`, `X_ACCESS_TOKEN`, `X_ACCESS_SECRET`, `X_ENABLED` (default
     `0`), `X_MONTHLY_BUDGET_USD` (default `0` = disabled), `X_ALLOW_LINK_IN_POST` (default `0`)
   - `THREADS_USER_ID`, `THREADS_ACCESS_TOKEN`
   - `YOUTUBE_CLIENT_ID`, `YOUTUBE_CLIENT_SECRET`, `YOUTUBE_REFRESH_TOKEN`,
     `YOUTUBE_UPLOADS_PER_DAY` (default `1`), `YOUTUBE_PRIVACY` (default `unlisted`)
   - `TIKTOK_CLIENT_KEY`, `TIKTOK_CLIENT_SECRET`, `TIKTOK_REFRESH_TOKEN`, `TIKTOK_ACCESS_TOKEN`,
     `TIKTOK_OPEN_ID`, `TIKTOK_AUDIT_PASSED` (default `0` → `SELF_ONLY` only)
   - `DISCORD_WEBHOOK_URL`
   - existing S152 `META_*` keys
   **Guards fail closed:** X refuses when disabled/over budget or when a URL would cost
   $0.20 without `X_ALLOW_LINK_IN_POST=1`; YouTube refuses above `YOUTUBE_UPLOADS_PER_DAY` or
   when the day's upload quota bucket is spent (state records the quota day); TikTok forces
   `SELF_ONLY`/skips public posts when `TIKTOK_AUDIT_PASSED=0`.
8. **Owned hub: `social/news.json` → `site/news.html` + `site/feed.xml`.** `news.json` schema
   v1 (`version`, `items[]` with `id`, `date` RFC3339 UTC, `title`, `summary`, `link` optional
   https, optional `tags`); `tools/social/news.py` generates `news.html` (sorted newest first,
   anchors `#<id>`, JSON-LD `ItemList`/`ListItem`), `feed.xml` (Atom 1.0 with stable ids,
   `updated`, absolute `https://playos.dev/news.html#<id>` alternate links) and `--check`
   verifies generated output matches and dates/ids are valid. Sitemap gains `news.html`,
   `channels.html` and the feed; footer gains a "News" link. Social entries link to
   `https://playos.dev/news.html#<id>` so every post has an owned, permanent destination.
9. **UTM and link policy.** Links use `utm_source=<platform>`, `utm_medium=social`,
   `utm_campaign=<entry slug>`, `utm_content=<entry id>` (https only; `{platform}` substituted,
   per-platform `links` overrides). Allowed hosts: `playos.dev`, `store.playos.dev`,
   `auth.playos.dev`, `github.com/PlayOS-Foundation`, `playos-foundation.github.io` — anything
   else needs an entry in `social/link-allowlist.json` with a reason. X posts omit URLs by
   default (cost).
10. **Community plan.** Discord is the primary community/support hub (announcements via the
    `discord` webhook adapter, everything else manual; blueprint, roles, rules, moderation,
    raid settings and support routing in `docs/community.md`); GitHub Discussions on the spec/
    foundation/tools repos is the developer Q&A hub (operator enables; categories documented);
    `r/playos` is reserved and posts milestones only (manual, Reddit self-promotion etiquette);
    LinkedIn is optional manual; Matrix/Telegram/Lemmy/PeerTube/HN launches are documented as
    manual/opportunistic, not automated. Community rules map to the published governance/code
    of conduct; no piracy/ROM content; security reports go to `security@playos.dev` (S153) and
    `security.txt`; impersonation reports to `abuse@` (S153, else `hello@`).
11. **Video pipeline.** `tools/social/clip.py` (ffmpeg) builds deterministic short videos from
    committed storyboards (`social/clips/<id>.json`: ordered stills/clip segments with durations,
    title card, optional subtitle lines) to 1080×1920 (≤60 s, H.264, yuv420p) and 16:9, under
    `site/social/media/` within the S152 size caps (video ≤ 100 MiB, warn >50 MiB); the
    renderer gains `wide` (1200×675) and `thumb` (1280×720, ≤2 MB) templates. Recordings from
    the ROG Ally are committed only under the cap or referenced through `external_media`;
    `clip.py --check` verifies manifests/output hashes/dimensions.
12. **Autonomy and truth.** Publishing stays human-approved (`approved: true` by a person); no
    automated follows/likes/comments/DMs/replies; captions must be truthful to shipped state
    (S141), planned items marked as planned, no release-date promises; only PlayOS-owned media
    or cleared assets (S154); per-platform native copy; cost/quota/audit guards fail closed;
    secrets never printed or committed; insights never fabricated.
13. **Analytics and KPIs.** `tools/social/insights.py` gains read-only snapshots for Bluesky,
    Mastodon, YouTube (Analytics API if granted), X usage (usage endpoint) and Discord member
    count (bot/read token optional — otherwise `unavailable`), reporting permission errors as
    `unavailable` (never invented numbers); GoatCounter UTM report recipe; KPI list in
    `docs/social.md` (followers per channel, profile→site click-through, store opens, SDK
    downloads, GitHub stars, Discord members, YouTube views). Snapshots live in the state dir
    and are not committed.
14. **Release/milestone drafts.** `tools/social/draft.py` reads `site/data/releases.json`
    (`dev`/`production` versions), `site/data/store-snapshot.json` or an explicit `--milestone`
    and appends **unapproved** calendar entries + optional `news.json` items (never publishes,
    never edits existing entries); idempotent by derived id. Documented cadence in
    `docs/social.md`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | `social/accounts.json`; `social/news.json`; `social/clips/` storyboards; `social/link-allowlist.json`; `tools/social/accounts.py`, `news.py`, `clip.py`, `draft.py`; `tools/social/adapters/{bluesky,mastodon,x,threads,youtube,tiktok,discord}.py`; extensions to `social/calendar.json` (v2), `tools/social/{calendar,render,publish,insights}.py`, `tools/check-social.sh`; generated `site/channels.html`, `site/news.html`, `site/feed.xml`, `site/social/media/` clips/cards; `tools/check_site.py` (`FULL_PAGES`, sitemap), footer link, i18n `en`/`de`; `docs/community.md`, `docs/social.md` updates; `AGENTS.md`/`README` pointers; `web-verify.yml` (add `social/**` + check step after S152 settles); Playwright checks for the new pages |
| `playos-spec` | This sprint, Result, roadmap + SUMMARY status (S172) |
| `playos-memorymap` | `STATUS.md` row/next-up for S172, lane notes if needed |
| **No other repo changes** | `playos-cloud`, `playos-marketplace`, `playos-refdistro`, `playos-init`, `playos-runtime`, `playos-platform-api`, `playos-shell` unchanged; no `versions.lock` bump; no OS/image/device work; DNS TXT is an operator step |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S172-T1 | **Operator (human):** claim/create the official accounts per §Handle policy (YouTube `@playosdev`; X `@playos`/`@playosdev`; Bluesky account + DNS TXT `_atproto.playos.dev` → `playos.dev` handle; Mastodon `@playos@mastodon.social`; TikTok `@playosdev` + Content Posting app/audit; Discord server + `#announcements` webhook; Reddit reserve; GitHub org website/social links + rate-limited Discussions enablement; confirm Instagram/Threads availability with S152-T1); upload brand avatar/banner/bio/links from `site/assets/`+`site/brand.html`; enable 2FA and record recovery; place platform tokens in `/etc/playos-social.env` (0600) on the VPS; record handles/status/`verified_on` in `social/accounts.json` | operator (platforms/DNS/VPS) | not started |
| S172-T2 | `social/accounts.json` schema + seeded registry (probe results, `unclaimed`/`available`/`squatted`/`unrelated` statuses) + `tools/social/accounts.py` validate + generate `site/channels.html` (`--check`), `rel="me"`, footer link, sitemap, `FULL_PAGES` + i18n `en`/`de` + check-site/links/Playwright updates; tests | `playos-foundation` | not started |
| S172-T3 | Calendar schema v2: new platforms/formats matrix, per-platform caption/link/limit validation, `captions`/`links`/`title`/`description` overrides, v1 compatibility, tests; migrate seeded entries and document the v2 schema in `docs/social.md` | `playos-foundation` | not started |
| S172-T4 | Cross-post adapters `bluesky`, `mastodon`, `x`, `discord`, `threads` (stdlib HTTP, state/idempotency, retries, redaction, X budget guard, skip-unconfigured) + fake-server unit tests; dispatch wiring in `publish.py` and `check-social.sh` | `playos-foundation` | not started |
| S172-T5 | Video/media: renderer `wide` (1200×675) + `thumb` (1280×720 ≤2 MB) templates; `tools/social/clip.py` storyboard→MP4 with `--check`; `youtube` adapter (resumable upload, `thumbnails.set`, quota/day guard, privacy default unlisted) and `tiktok` adapter (creator-info, direct post `PULL_FROM_URL`, audit gate, refresh-token rotation) + fake-server tests; seed at least 2 clip storyboards and render them | `playos-foundation` | not started |
| S172-T6 | Owned hub: `social/news.json` (≥6 truthful announcements from shipped facts) + `tools/social/news.py` → `site/news.html` + `site/feed.xml` (Atom 1.0) + JSON-LD, sitemap/footer/i18n `en`/`de`, `--check`, Atom parse test, check-site + Playwright + snapshot updates | `playos-foundation` | not started |
| S172-T7 | Community runbook `docs/community.md` (Discord blueprint: categories/channels/roles/screening/automod/moderation/support routing; GitHub Discussions categories; Reddit etiquette; LinkedIn cadence; parked channels + reasons) + Discord announcement webhook wiring tested against a fake webhook; link Discord/GitHub from site + channels page | `playos-foundation` | not started |
| S172-T8 | `tools/social/draft.py` release/milestone drafts from `site/data/releases.json`, `site/data/store-snapshot.json` or `--milestone` (unapproved entries/news, idempotent derived ids) + tests; cadence and approval flow in `docs/social.md` | `playos-foundation` | not started |
| S172-T9 | Insights + UTM/KPIs: extend `tools/social/insights.py` (bluesky, mastodon, youtube, x usage, discord count) with fake-server tests and `unavailable` on permissions; UTM registry + GoatCounter report recipe + weekly snapshot cron documented; KPI list in `docs/social.md` | `playos-foundation` | not started |
| S172-T10 | Seed launch content (≥12 unapproved entries covering the 8 pillars and the channel set) + rendered media; **after T1 + human approval:** first live pipeline posts to at least 3 automated channels (e.g. Bluesky, Mastodon, Discord), record IDs/permalinks, prove idempotent rerun; record other channels as configured or honestly parked (X budget, Threads/Instagram/Facebook meta approval, TikTok audit, YouTube upload) | `playos-foundation` (VPS/operator) | not started |
| S172-T11 | Close-out: Result with evidence, roadmap/SUMMARY/STATUS updates, memorymap pin/notes, docs/AGENTS final, commit/push each repo | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `social/accounts.json` validates and `tools/social/accounts.py --check` passes; the registry
   records every probed handle with its real status (`claimed`/`reserved`/`available`/
   `squatted`/`unrelated`/`pending`) and `verified_on`; no squatted/unrelated account is shown
   as official.
2. `site/channels.html` is served at `https://playos.dev/channels.html` (HTTP 200), lists only
   official claimed/reserved channels with `rel="me"` links, appears in the footer and
   `sitemap.xml`, has i18n `en`/`de` keys, and `check-site.sh`/`check-web-tokens.sh`/
   `i18n-check.py`/`links.py`/Playwright (axe + visual baseline) pass.
3. `social/calendar.json` schema v2 validates with ≥12 seeded truthful unapproved entries
   covering the pillars and platforms; every platform/format/caption-limit/override rule is
   covered by unit tests; v1 entries remain valid.
4. Adapters for `bluesky`, `mastodon`, `x`, `discord`, `threads`, `youtube`, `tiktok` pass
   offline fake-server tests: exact requests, dry-run makes zero network calls/writes, second
   run is an idempotent no-op, pending/uncertain state handled, retries on 429/5xx, secrets
   redacted from output/logs, X budget/link guard, YouTube quota/day guard, TikTok audit gate
   and refresh-token rotation, Discord embed limits.
5. `tools/check-social.sh` passes in CI (`web-verify.yml` includes `social/**`): Python compile,
   registry/accounts check, calendar validation, adapter tests, renderer + clip `--check`, news
   and Atom feed validation. It needs no network or secrets.
6. `site/news.html` and `site/feed.xml` are live (200) with ≥6 truthful announcements, valid
   Atom (parsed in tests), JSON-LD, sitemap entries, i18n `en`/`de`, and `check-site.sh` green;
   announcements link to `news.html#<id>` with UTM for social posts.
7. `docs/community.md` documents the Discord blueprint/roles/rules/moderation/support routing,
   GitHub Discussions categories, Reddit/LinkedIn playbooks, impersonation reporting and
   parked channels; the Discord webhook announcement was exercised (fake server + one approved
   live announcement). `docs/social.md` documents handles, pillars, cadence, launch calendar,
   UTM/link policy, per-platform limits, credentials/rotation, cost/quota guards, video specs,
   analytics/KPIs, deletion/incident and parked items; `AGENTS.md` updated.
8. Operator evidence (S172-T1) recorded without secrets: accounts created/claimed with
   2FA/brand assets, Bluesky `playos.dev` handle resolves, GitHub org links set, Discord server
   + webhook live, Reddit checked, VPS env 0600 and state dir 0700.
9. Live pipeline evidence (S172-T10, operator-approved): at least 3 automated channels
   published one approved entry with recorded remote IDs/permalinks and a second run
   publishing nothing; every remaining channel recorded as configured or honestly parked with
   the blocker (no fabricated publish).
10. `check-sprints.sh`/`mdbook build` pass; spec Result, roadmap, SUMMARY and memorymap STATUS
    updated; no OS/image/ABI changes; no unrelated site/cloud/marketplace regressions
    (`check-site.sh`, `check-web-tokens.sh`, `check-public-auth.sh` remain green).

---

## Test Strategy

- **Host unit tests (`python3 -m unittest` under `tools/social/tests/`):** accounts registry
  validation + generated `channels.html` snapshot; calendar v2 validation (valid/invalid per
  platform, format matrix, caption limits, `captions`/`links` overrides, v1 compatibility);
  every adapter against a local fake HTTP server (auth/login, upload, create/publish, polling,
  retry, 429/5xx, permission errors, token refresh, idempotent skip, pending resume, uncertain
  paths); X budget/link guard; YouTube quota/day guard and privacy default; TikTok audit gate;
  Discord embed/limits; news + Atom generation/parse; clip/renderer manifests (`--check`).
- **Static/CI checks:** `tools/check-social.sh`, `tools/check-site.sh`,
  `tools/check-web-tokens.sh`, `tools/check-public-auth.sh`, `tools/i18n-check.py` (both
  foundation and marketplace where shared pins change), `tools/web/links.py`, and the
  Playwright suite (new pages: smoke, axe, visual baselines, no-JS where applicable).
- **Spec checks:** `playos-spec/tools/check-sprints.sh`, `mdbook build`.
- **Live evidence (operator-authorized only):** public media URLs HTTP 200 before pull-based
  posts; first approved publish per automated channel with remote IDs/permalinks; idempotent
  rerun; feed fetch; public visibility of news/channels pages.
- **No QEMU/device testing required.** Optional ROG Ally screen recordings for clips are a
  manual capture step, not a test dependency.

---

## Risks

| Risk | Mitigation |
|---|---|
| Squatted/unrelated `@playos` accounts confuse users or get mistaken for official | Registry marks third-party accounts; `channels.html` lists only official accounts; website/Discord/GitHub link to it; impersonation reports to `abuse@`; trademark enforcement parked in S155 |
| Platform API churn, paywalls or policy changes | Adapters isolated per platform behind a common interface; endpoints/versions centralized in constants with env overrides; dry-run default; fail-closed guards; `docs/social.md` records the pinned version |
| X pay-per-use costs surprise ($0.20 per post with URL) | `X_ENABLED=0` default, URL posts disabled by default, monthly budget guard in state, no auto-recharge, usage snapshot in insights |
| TikTok audit delay/refusal blocks public posting | `TIKTOK_AUDIT_PASSED=0` gate forces `SELF_ONLY`/skips; manual upload documented for the interim; audit requested in T1 |
| YouTube unverified-client uploads restricted or quota exhausted | Default `unlisted` privacy, 100 uploads/day bucket + 10k units/day guards, transparent error, operator confirms visibility/audit |
| Account takeover or token leak (webhook URLs, refresh tokens) | 2FA + recovery on every account (operator); tokens only in `/etc/playos-social.env` 0600; redaction tests; rotation runbook; least-privilege scopes |
| Spammy/automated feel or platform terms violations | Human approval on every post; native per-platform copy; no automated engagement/follows/DMs; Reddit self-promotion etiquette; approval-gated scheduler |
| Cross-posting duplicates or media race | Per-platform entries and overrides; media under `site/social/media/` with HTTP-200 precondition before pull-based posts; pipeline state per platform |
| Unclear brand/legal boundaries (trademarks, medical claims, partner claims) | Stay truthful (S141), use cleared assets (S154), no official/Certified claims without S157/S155, brand guidelines from `site/brand.html` |
| Burnout / abandoned channels | Realistic cadence, content bank (evergreen + drafts), `draft.py` turns releases/milestones into drafts, weekly snapshot to adjust; fewer channels done well over many ignored |
| Privacy leak in screenshots/clips | Review every new screenshot/clip; never show profiles, SSIDs, emails, tokens or IPs; only PlayOS-owned media |
| Conflicts with concurrent site/spec edits | Add new files first; rebase and append minimal checker/CI/i18n hooks; run all site checks before closing |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
