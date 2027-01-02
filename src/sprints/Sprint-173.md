# Sprint 173 — Community Device Porting Programme and Contributor Pipeline

**Goal:** Turn device support from a first-party bottleneck into a contributor-driven
programme: a committed, roadmap-derived device wishlist and a public porting page; GitHub
issue templates, labels and a Discussions "Device porting" category; a low-friction
contributor quickstart (live-boot test without installing, `playos device check` offline
evidence, profile/quirks PR with DCO); recognition; and a device-loan / micro-grant process
funded from S156 — so hobbyists, modders and developers port and maintain PlayOS on
hardware they already own, and PlayOS covers far more devices than the core team can buy.

**Primary outcome:** `playos-reference-devices/device-requests.json` validates and drives a
generated "devices that need a contributor" list on `playos.dev/porting`; per-device adopt
issues and issue templates exist; the contributor quickstart and review SLA are published;
the first community contributions (≥3 profiles/evidence reports) are in review or merged at
Community tier with visible credits; and the device-loan/micro-grant process is documented
and (operator-approved) open.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready.
Operator-gated on the S156 funding route for micro-grants/loans, S155 legal wording for the
loan agreement, S172/S157 public pages and GitHub/Discord settings; code, docs and
GitHub-template tasks can start immediately.

**Sequencing:** builds on [Sprint 157](Sprint-157.md) (registry, `PORTING.md`,
`playos device check`, `playos.dev/devices`), [Sprint 172](Sprint-172.md) (Discord,
GitHub Discussions, social/News channels), [Sprint 156](Sprint-156.md) (donations/device
fund) and [Sprint 155](Sprint-155.md) (legal review of the loan agreement). Touches
`playos-reference-devices`, `playos-foundation`, `playos-spec`, `playos-memorymap`; GitHub
org settings and Discord are operator steps. **No OS/ABI/runtime/image change.**

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-reference-devices playos-foundation playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, [Sprint 157](Sprint-157.md) (registry/tiers/porting
kit you extend), [Device Market and Support Roadmap](../device-roadmap.md) (waves, value
model, device inventory), `playos-reference-devices/AGENTS.md` +
`.github/ISSUE_TEMPLATE/` + `.github/workflows/device-profiles.yml`,
`playos-foundation/AGENTS.md` + `tools/check_site.py` + `site/i18n/en.json`/`de.json`, and
`docs/social.md` / `docs/community.md` once S172 lands.

### State of the world (verified 2027-01-02)

- **S157, S156 and S172 are specified, not implemented.** There is no
  `playos-reference-devices/registry.json`, no `PORTING.md`, no `playos device check`, no
  `playos.dev/devices` page, no Discord/GitHub Discussions runbook and no funding route.
  If S157-T3/T4/T6 have not landed, implement those first (the wishlist links to the
  registry and the quickstart uses `playos device check`); S173 adds the programme layer on
  top and must not fork the registry or the devices page.
- **`playos-reference-devices` today:** three device folders (`rog-ally`, `asus-ultrabook`,
  `generic-desktop`), `tools/validate-device-profiles.py` + fixtures, `.github/workflows/
  device-profiles.yml` (validates profiles, checks out the spec schema), `.github/
  ISSUE_TEMPLATE/{config.yml,device-task.md}` (only an agent task template),
  `ROADMAP.md`, `AGENTS.md` (one device folder per device; profile contract).
- **`playos-foundation` today:** static site with FULL_PAGES/i18n `en`/`de`/sitemap/
  `check_site.py`/Playwright/visual baselines; `.github/ISSUE_TEMPLATE/{config.yml,task.md}`;
  `docs/` has web docs only (no community/porting docs). `site/install.html` is the
  install guide.
- **Contributor terms:** DCO sign-off is the default (`CONTRIBUTING.md`, S154); there is no
  heavy CLA gate for PlayOS repos (check the specific repo `CONTRIBUTING.md`).
- **Roadmap source for the wishlist:** `device-roadmap.md` §4 inventory and §5/§6 waves
  (W0 ASUS ROG/Xbox Ally, W1 Lenovo Legion, W2 mainstream AMD + desktop, W3 Steam Deck,
  W4 Intel handhelds, W5 NVIDIA/desktop console, W-P boutique AMD) with the value model
  (value/sprint) — seed `device-requests.json` from it.
- **Safety asset:** PlayOS can boot live (kernel token `playos.live=1`, USB/SD live image)
  without installing; the installer repartitions the internal disk and uses A/B slots with
  rollback/recovery; `playos_ally_defconfig` dev image is the current AMD build.
- **Programme assets that do not exist yet:** no `device-requests.json`, no `/porting` page,
  no adopt-a-device issues, no labels (`device-port`, `needs-device`, `needs-evidence`,
  `good-first-issue`), no Discussions category, no `#device-porting` channel, no credits
  page, no `docs/device-loans.md`, no device fund (S156 not live).

### Gotchas that will cost hours

- **Live boot is the default volunteer test; installing wipes the disk.** A contributor
  should first try a live USB/SD boot (no internal-disk change) and run `playos device check`
  offline; installing PlayOS repartitions the device into A/B slots. Say this plainly on the
  porting page and in every template; link the install page and recovery/A/B rollback.
- **Most unsupported AMD devices cannot boot the Ally image yet.** Until the generic AMD
  image + DMI detection lands (roadmap W-P), a contributor can still validate a profile
  offline and report boot attempts, but full hardware evidence needs a bootable image or a
  device loan. Document this honestly (`needs-evidence`, `blocked`) instead of implying a
  profile proves support.
- **No proprietary material.** Accept profiles, quirks code and public logs only — no vendor
  firmware dumps, schematics, service manuals or confidential documents (S157 privacy rule).
- **Don't gate community tier with legal paperwork.** DCO sign-off + validator/evidence is
  enough for Community-supported entries; Verified requires S157 review; Certified is
  OEM-only and must never be promised to a contributor.
- **Never pay for evidence/claims.** Recognition and hardware-cost micro-grants only; a
  bounty on "Verified" corrupts the honesty of the tier. Ledger is public and receipts are
  kept; no personal addresses in the repo.
- **Loan logistics are real:** shipping cost/insurance, damage/loss, return, device wipe,
  data privacy and tax. Use a written loan agreement (S155 legal review) and a private form;
  do not publish addresses. Loaner devices are dev images with no user data.
- **Community etiquette:** subreddits/Discords have self-promotion rules (S172) — ask
  moderators first, post once per community with a genuinely useful porting guide/tool, no
  cross-post spam. The pitch is "we made porting cheap — here is how", not an advert.
- **Repo settings vs files:** issue templates/labels/docs are repo files; labels, repo
  Discussions enablement, the Discussions category and the Discord channel are operator UI
  steps. Record which were done in the Result.
- **Drift:** `device-requests.json` must stay consistent with `registry.json` — a device
  that is `supported`/`in-progress` must not still say `needs-contributor`; add a validator
  that fails on drift.
- **Concurrent shared files:** S157-T6 owns the devices page and S172 owns
  footer/i18n/Discord/Discussions; coordinate and append sections rather than rewriting.
- **Keep the programme honest on scale:** the value of this sprint is a repeatable pipeline,
  not a big number on day one. Do not fabricate volunteers, contributions or merges.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 173 — Community Device Porting Programme and Contributor Pipeline.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-173.md and
Sprint-157.md in the same directory, plus device-roadmap.md
(/home/nikmes/playos/playos-spec/src/device-roadmap.md), playos-reference-devices/AGENTS.md
and .github/, playos-foundation/AGENTS.md + tools/check_site.py + i18n files, and docs/social.md
/ docs/community.md once S172 lands.

IF S157-T3/T4/T6 HAVE NOT LANDED: implement those first (registry.json, PORTING.md,
playos device check, devices page), then continue with S173.

WORK IS ISOLATED: playos-reference-devices (device-requests.json, validator/workflow, issue
templates, porting-programme docs, credits/registry contributors field), playos-foundation
(site/porting.html + generated wishlist/contributors, docs/device-loans.md, site checks),
playos-spec (device-requests-v1 schema, this sprint/Result/roadmap/SUMMARY), playos-memorymap
(STATUS). Operator tasks (GitHub labels/Discussions category, Discord channel/roles, device
fund budget/loan wording, public launch posts) are human-owned: do NOT open loan requests,
send PMs, buy hardware or publish restricted claims without approval.

DELIVERABLE: roadmap-derived wishlist + validator/drift check; GitHub issue templates/labels
docs + adopt-a-device issues; playos.dev/porting page with generated wishlist + credits;
contributor quickstart (live-boot test, offline playos device check, profile/quirks PR with
DCO, review SLA); recognition (contributors field/CREDITS, Discord roles, release-note
thanks); device-loan/micro-grant policy + templates; outreach kit + first cohort; honest
metrics; close-out.

FIRST ACTIONS: cd /home/nikmes/playos && git status -sb for the repos above, then read the
files. Commit per repo with `subsystem: imperative summary`; run the reference-device
validator/tests, foundation site checks/i18n/Playwright (PORT=18099), and spec
tools/check-sprints.sh + mdbook build at close-out.
```

---

## Decisions locked

1. **Programme identity and tiers.** "PlayOS Device Porting Programme" (contributors:
   *device porters/maintainers*). Every device lands through the S157 tiers:
   **Community-supported** (no mark; profile + optional evidence), **PlayOS Verified**
   (S157 conformance evidence + review), **PlayOS Certified** (OEM agreement only — never
   promised to contributors). Contribution terms are DCO sign-off per repo `CONTRIBUTING.md`
   (no heavy CLA gate); credit is by handle or name as the contributor chooses.
2. **Committed wishlist drives the programme.**
   `playos-reference-devices/device-requests.json` (`device-requests-v1`, schema pinned in
   `playos-spec/schemas/device-requests-v1.json`) with `version`, `requests[]`: `id` (slug),
   `device`, `vendor`, `class` (`handheld|desktop-pc|mini-pc`), `wave` (`W0`–`W5`/`W-P`),
   `priority` (`high|medium|low`), `status`
   (`needs-contributor|volunteer-found|in-progress|needs-evidence|supported|blocked`),
   `owner_handle` (optional), `notes`, `reference` (roadmap wave/§). Seeded from the
   device-roadmap inventory (≈20–30 target devices, W0–W2 priority first; W3–W5 listed as
   lower priority). Validated by `tools/validate-device-requests.py` (schema + unique ids +
   enum + optional `owner_handle` format) and a **drift check** against `registry.json`
   (a `supported` device cannot remain `needs-contributor`; every `supported` registry entry
   must have a request row or be listed as reference).
3. **Public porting page.** `playos.dev/porting` (`site/porting.html`, FULL_PAGES, i18n
   `en`/`de`, sitemap, footer link, no-JS fallback, visual/axe/Lighthouse baselines) explains
   the three ways to help — **test** (live boot, offline check, report), **port** (profile +
   quirks + evidence), **maintain** (stay listed, re-check on kernel/release) — with the
   generated "devices that need a contributor" table (from `device-requests.json` via
   `gen-site-data.py` or a new generator with a drift check), a contributors section
   (from registry `contributors[]` / `CREDITS`), the live-boot safety note, links to
   `PORTING.md`, the issue templates, Discussions `#device-porting` and
   `mailto:hello@playos.dev`. `playos.dev/devices` (S157-T6) links to it.
4. **GitHub workflow.** In `playos-reference-devices/.github/ISSUE_TEMPLATE/`:
   `device-report.yml` (owner reports hardware/boot/evidence from a template),
   `device-port.yml` (contributor submits a port/profile), `device-request.yml` (request a
   device/wishlist update); `config.yml` gains links to the porting page/Discussions.
   Labels documented in `docs/porting-programme.md`: `device-port`, `needs-device`,
   `needs-evidence`, `good-first-issue`, `device-verified`. One **adopt-a-device issue per
   wishlist device/family** (checklist: profile, quirks, evidence, PR) to act as the public
   call; Discussions category **"Device porting"** (repo Discussions on
   `playos-reference-devices` + `playos-spec`; operator enables) and Discord
   `#device-porting` channel (S172 blueprint).
5. **Contributor quickstart.** `playos-reference-devices/docs/porting-programme.md` (programme
   runbook: eligibility, live-boot test without installing, `playos device check` offline
   report, profile + quirks PR with DCO, evidence expectations, review SLA — first response
   ≤5 business days, one review round, escalation, `needs-evidence`/`blocked` statuses,
   credit/ownership) plus `PORTING.md` (S157) for the technical steps. `site/install.html`
   gains a short "try live first" note (link to porting page) without changing install
   behaviour.
6. **Recognition (no cash for claims).** Optional `contributors[]` (handles/names) on
   S157 registry entries (additive, documented in the registry schema if not already
   present), generated `CREDITS.md` / porting-page contributor list from the registry,
   Discord roles (`PlayOS Porter`, `Device Maintainer`, S172), release-note and News thanks
   (S172 draft tool, human-approved), and optional non-cash credit (Dev Discord role,
   early builds). Never pay a contributor to produce a Verified claim.
7. **Device loans and micro-grants (operator-gated).**
   `playos-foundation/docs/device-loans.md` + templates: priority list derived from
   `device-requests.json` + the roadmap value model; private loan/donation form (no
   addresses in repo); loan agreement template (shipper, insurance, damage/loss, return,
   wipe, data privacy; S155 legal review); micro-grant rules (reimbursement of
   hardware/shipping cost only, per-device and total caps set by the owner, public ledger,
   receipts, no tax advice) funded from the S156 donation/device fund; no purchase without
   owner approval; `mailto:hello@playos.dev` as the contact until S153 lands.
8. **Safety and honesty on the page.** Live boot first (no internal disk changes; kernel
   token `playos.live=1`), explicit install warning (repartitions internal disk) with A/B
   rollback/recovery links; Community tier is unverified by PlayOS; Verified requires S157
   evidence; Certified is OEM-only; `needs-evidence`/`blocked` are honest states.
9. **Outreach and recruiting (community-led, not spam).** Community list + etiquette in
   `docs/porting-programme.md`: r/ROGAlly, r/LegionGo, r/SteamDeck, r/SBCGaming,
   r/handhelds, GamingOnLinux forums, Bazzite / ChimeraOS / CachyOS / Handheld Daemon (HHD)
   communities and repos, Retro Handhelds/Retro Dodo, handheld YouTubers; invite known
   device-enablement modders (HHD, Bazzite, Steam Deck modders) as founding porters; ask
   moderators first; one useful post per community; publish the call through S172's
   human-approved calendar entries and a News item, with the porting guide linked first.
10. **Metrics and cadence.** Track in `device-requests.json`/registry: statuses per device,
    volunteers registered (issues with device/owner), profiles/evidence merged, active
    porters, time-to-first-response, time-to-merge; a monthly programme note (manual, not
    auto-published). First-90-day targets: ≥10 volunteers registered, ≥3 community profiles
    in review/merged, ≥2 wishlist devices moved to `in-progress`, ≥1 loan/micro-grant if the
    fund is live. Re-score the roadmap quarterly (value model, device-roadmap §5).

---

## Programme design

### Contributor funnel

| Stage | What the contributor does | What PlayOS provides |
|---|---|---|
| 1 Discover | finds a device they own on `playos.dev/porting` or an adopt issue | wishlist + issue template + quickstart |
| 2 Try | live-boots the dev image (USB/SD, `playos.live=1`) or runs `playos device check` offline | live-boot safety note, report template, `playos device check --report` |
| 3 Port | writes `device-profile.toml`, quirk notes/patch, evidence | `PORTING.md`, templates, #device-porting, maintainer answer ≤5 days |
| 4 Review | opens PR with DCO sign-off; CI validates profile/requests | validator + drift check + review round |
| 5 Verify | runs conformance evidence (S157) on the device | `playos device check` report, registry entry at honest tier |
| 6 Maintain | re-checks on kernel/release changes, updates quirks | registry credit + release-note thank-you |
| 7 Recognise | — | `contributors[]`, CREDITS, Discord role, News thanks |

### Covering devices without buying them all

1. **Contributor-owned devices (majority):** the funnel above — the owner keeps the device
   and contributes the profile/evidence.
2. **Volunteer testers on call:** a list in `device-requests.json` (`owner_handle`) of
   owners who will run a check on request; core never needs the unit.
3. **Device loans/donations (S156 fund):** for high-priority wishlist devices (from the
   value model) where no owner is available — loan first (return it), donate optional.
4. **OEM seed/loan (S157 Certified talks):** ask vendors for a unit for Verified evidence;
   never make it a condition for an agreement.
5. **Micro-grants (S156 fund):** reimburse an approved contributor's hardware/shipping
   cost for a high-priority wishlist device; capped, public ledger.
6. **Offline/emulated evidence + `needs-evidence`:** when no unit is reachable, the profile
   validates offline and the status stays honest;
   a device is never called supported without evidence.

### First cohort (seed order)

From the roadmap value ranking, the first adopt issues and welcome asks: **ROG Ally X**,
**ROG Xbox Ally / Ally X**, **ROG Xbox Ally X20**, **Legion Go S**, **Legion Go 2**,
**Legion Go**, **MSI Claw A8**, **Acer Nitro Blaze 8**, **Steam Deck OLED/LCD** (community
favourite), **Ayaneo 3 / GPD Win 5** (boutique testers). W4 Intel devices list as
`needs-contributor` with the upstream-readiness caveat.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-reference-devices` | `device-requests.json` + `tools/validate-device-requests.py` + fixtures/tests + workflow update (registry drift); `.github/ISSUE_TEMPLATE/{device-report,device-port,device-request}.yml` + `config.yml` links; `docs/porting-programme.md` (funnel, quickstart, review SLA, etiquette, recognition, metrics); `CREDITS.md` generator/registry `contributors[]` support; `AGENTS.md`/`README`/`ROADMAP.md` pointers; adopt-issue seed list |
| `playos-foundation` | `site/porting.html` (FULL_PAGES/i18n en+de/sitemap/footer/no-JS/visual/axe/Lighthouse) + generated wishlist/contributors (snapshot + drift check), link from devices page + `install.html` live-boot note; `docs/device-loans.md` (policy, form fields, loan agreement template, micro-grant rules/ledger); `tools/check_site.py`, links, Playwright updates |
| `playos-spec` | `schemas/device-requests-v1.json` (+ pin), this sprint, Result, roadmap Lane U/SUMMARY status; device-roadmap §? link to the programme |
| `playos-memorymap` | `STATUS.md` row/next-up for S173, notes/recipe if needed |
| **No other repo changes** | `playos-cloud`, `playos-marketplace`, `playos-refdistro`, `playos-init`, `playos-runtime`, `playos-platform-api`, `playos-shell`, `playos-tools` unchanged (S157 owns `playos device check`); GitHub labels/Discussions category and Discord channel are operator UI steps |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S173-T1 | **Operator (human):** decide programme budget/loan wording with S155/S156 (per-device cap, total cap, loan agreement legal review), approve the public launch call; enable GitHub labels (`device-port`, `needs-device`, `needs-evidence`, `good-first-issue`, `device-verified`) and repo Discussions + "Device porting" category; create Discord `#device-porting` and `PlayOS Porter`/`Device Maintainer` roles (S172 blueprint); open/confirm the loan/donation intake route (`hello@playos.dev` until S153) | operator (GitHub/Discord/legal) | not started |
| S173-T2 | `playos-spec/schemas/device-requests-v1.json` + `playos-reference-devices/device-requests.json` seeded from the roadmap inventory (≈20–30 devices, W0–W2 first) + `tools/validate-device-requests.py` (schema, enums, unique ids, handle format) + drift check against `registry.json` + fixtures/tests + CI workflow update | `playos-spec`, `playos-reference-devices` | not started |
| S173-T3 | GitHub issue templates `device-report.yml`, `device-port.yml`, `device-request.yml` + `config.yml` links; labels/docs; adopt-a-device issue seed list/script (one per wishlist device/family with checklist linking `PORTING.md`, `playos device check`, evidence); Discussions category guidance (S172 `docs/community.md` link) | `playos-reference-devices` | not started |
| S173-T4 | `site/porting.html` programme page: three ways to help, live-boot safety note, review SLA, generated wishlist table (from `device-requests.json`) + contributors section (from registry/`CREDITS`), links to `PORTING.md`/issues/Discussions/`mailto`; footer + sitemap + `FULL_PAGES` + i18n en/de + no-JS + Playwright axe/visual/snapshot + devices-page/`install.html` link; generators/snapshot drift check | `playos-foundation` | not started |
| S173-T5 | Contributor docs: `docs/porting-programme.md` (funnel, live-boot test, offline `playos device check` report, profile + quirks PR with DCO, evidence expectations, review SLA, honest statuses, credit/ownership, FAQ); `PORTING.md` cross-links (S157); `install.html` live-boot note | `playos-reference-devices`, `playos-foundation` | not started |
| S173-T6 | Recognition and channels: optional `contributors[]` on registry entries (additive, S157 schema/docs) + deterministic `CREDITS.md` generated from registry; Discord role/release-note/News thanks templates (S172); metrics note recipe (statuses, volunteers, merges, time-to-merge) added to `docs/porting-programme.md` | `playos-reference-devices`, `playos-foundation` | not started |
| S173-T7 | Device loans and micro-grants: `playos-foundation/docs/device-loans.md` (priority list from `device-requests.json`, private intake form fields, loan agreement template — legal review flagged S155, insurance/damage/return/wipe/data privacy, micro-grant caps/eligibility, public ledger template, receipts, no addresses in repo); link from porting page; operator approval recorded | `playos-foundation` | not started |
| S173-T8 | Outreach and first cohort: community list + moderator-first etiquette + post kit (r/ROGAlly, r/LegionGo, r/SteamDeck, r/SBCGaming, r/handhelds, GamingOnLinux, Bazzite/ChimeraOS/CachyOS/HHD discords, Retro Handhelds, YouTubers); invite list of known device-enablement modders; unapproved S172 calendar entries + News draft for the call; record responses/volunteers honestly (≥10 volunteers / ≥3 profiles in review or merged, or the real number) | `playos-foundation`, `playos-reference-devices` (operator-approved posting/sending) | not started |
| S173-T9 | Close-out: Result with evidence (wishlist/registry drift check, page live, templates/issues created, first contributors/PRs, loan/micro-grant status, parked items), roadmap/SUMMARY/STATUS updates, memorymap, commit/push each repo | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `device-requests.json` validates (`device-requests-v1` schema + validator tests) and is in
   sync with `registry.json` (drift check passes in CI); seeded from the roadmap with ≥20
   target devices (W0–W2 prioritised) and honest statuses.
2. `playos.dev/porting` is live (HTTP 200), in `FULL_PAGES`/sitemap/footer, i18n `en`/`de`,
   no-JS fallback, Playwright axe/visual/links pass; shows the generated wishlist and
   contributors; `playos.dev/devices` and `install.html` link to it; the live-boot safety
   note (no internal-disk changes) and install warning are present.
3. GitHub: the three issue templates render and link correctly; labels and a "Device
   porting" Discussions category exist (operator-confirmed); adopt-a-device issues exist
   for the first-cohort devices with checklists (or the seed script produces them); Discord
   `#device-porting` + roles exist (or are recorded as S172-dependent and documented).
4. Contributor documentation is complete: `docs/porting-programme.md` covers the funnel,
   live-boot/offline-check quickstart, profile/quirks PR with DCO, evidence/review SLA,
   honest statuses (`needs-evidence`/`blocked`), credit/ownership and FAQ; `PORTING.md`
   (S157) is cross-linked; `site/install.html` gains the live-boot note.
5. Recognition works: `CREDITS.md`/contributors is deterministically generated from the
   registry `contributors[]` (or documented fallback), shown on the porting page, and S172
   templates thank contributors in release notes/News (human-approved).
6. Device loans/micro-grants are documented: `docs/device-loans.md` has policy, priority
   list, private intake fields, loan agreement template (flagging S155 legal review),
   insurance/return/wipe rules, micro-grant caps + public ledger + receipts; no addresses or
   personal data in the repo; operator budget status recorded (open or parked).
7. Outreach and first cohort: community list/etiquette/post kit exists, first-cohort adopt
   issues exist, S172 calendar/News drafts are unapproved pending human approval, and actual
   responses are recorded honestly (≥10 volunteers registered and ≥3 community
   profiles/evidence reports in review or merged, or the real number with blockers).
8. Metrics defined and measured once: statuses per device, volunteers, profiles/evidence
   merged, time-to-first-response/time-to-merge; targets for the first 90 days recorded; no
   fabricated numbers.
9. No OS/ABI/runtime/image change; no proprietary material accepted; community tier never
   gated behind heavy legal paperwork; Verified/Certified claims remain S157-gated.
10. `check-sprints.sh`/`mdbook build` pass; Result, roadmap, SUMMARY and memorymap STATUS
    updated; repo CI (`device-profiles`, site checks, i18n, Playwright) green; commits
    pushed per repo.

---

## Test Strategy

- **Unit tests:** `validate-device-requests.py` (valid/invalid schema, enums, unique ids,
  handle format, drift vs `registry.json` fixtures); site generator determinism
  (`device-requests.json` → wishlist snapshot/HTML, `registry.json` → CREDITS, drift
  checks); JSON schema pin tests in `playos-spec/schemas`.
- **Static/CI checks:** `playos-reference-devices` workflow (profiles + requests/registry
  drift), `playos-foundation` `tools/check_site.sh`, `tools/i18n-check.py`,
  `tools/web/links.py`, Playwright smoke/axe/visual/no-JS (use `PORT=18099` for the local
  server); `playos-spec` `tools/check-sprints.sh` + `mdbook build`.
- **Ops/manual verification:** issue templates render on GitHub; labels/Discussions category
  and Discord channel/roles exist; adopt issues created; porting page links live
  (`curl -I` 200); loan/micro-grant policy reviewed; outreach posts made only with operator
  approval; recorded evidence (links/handles, no addresses).
- **Outcome evidence (honest):** count real volunteers/profiles/PRs and record blockers if
  low; no QEMU/device testing required by this sprint (S157 covers conformance runs).

---

## Risks

| Risk | Mitigation |
|---|---|
| Few contributors respond | Seed with the highest-energy communities (Steam Deck, ROG Ally, Legion), lead with a genuinely useful porting guide/live-boot flow, invite known enablement modders directly, keep first step ≤30 minutes (live boot + report), publish the wishlist as concrete adopt issues |
| Issue tracker becomes noisy / triage stalls | Templates + labels + one adopt issue per device, review SLA (≤5 business days), a single maintainer triage routine, `needs-evidence`/`blocked` statuses instead of open-ended threads |
| Low-quality or dishonest claims | Validator + S157 conformance evidence + review; Community vs Verified vs Certified tiers; never pay for evidence; public registry is the source of truth |
| Devices cannot boot without a generic AMD image | Live-boot/offline profile validation first; `needs-evidence` honest status; loans/micro-grants for priority devices; W-P generic image in the roadmap |
| Loan loss, damage, privacy or legal exposure | Written loan agreement (S155 review), insurance/shipping rules, device wipe, private intake (no addresses in repo), no purchases without owner approval |
| Community backlash / spam perception | Moderator-first etiquette, one value-first post per community, no cross-post spam, transparent "we can't buy every device" framing |
| Contributor burnout / abandoned maintainers | Co-maintainers, realistic SLAs, credit/recognition, grace periods, registry status can return to `needs-contributor` |
| Scope creep into S157/S172/S156 | Programme layer only: reuse registry/PORTING/device check/devices page/Discord/fund; record unresolved dependencies instead of forking them |
| Repo/shared-file conflicts | Coordinate with S157-T6 (devices page), S172 (footer/i18n/Discord), S156 (funding pages); append sections, rebase, run all checkers |
| Over-promising to contributors or OEMs | Verified is evidence-gated, Certified is OEM-only; the porting page states that community listings are unverified by PlayOS |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
