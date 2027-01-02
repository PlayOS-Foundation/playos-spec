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
   Labels documented in `PORTING-PROGRAMME.md`: `device-port`, `needs-device`,
   `needs-evidence`, `good-first-issue`, `device-verified`. One **adopt-a-device issue per
   wishlist device/family** (checklist: profile, quirks, evidence, PR) to act as the public
   call; Discussions category **"Device porting"** (repo Discussions on
   `playos-reference-devices` + `playos-spec`; operator enables) and Discord
   `#device-porting` channel (S172 blueprint).
5. **Contributor quickstart.** `playos-reference-devices/PORTING-PROGRAMME.md` (programme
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
   `PORTING-PROGRAMME.md`: r/ROGAlly, r/LegionGo, r/SteamDeck, r/SBCGaming,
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

### First cohort and seed ids

Seed `device-requests.json` with these ids (the id is shared: it becomes
`playos-reference-devices/<id>/`, the `device-profile.toml` `[device] id` and the S157
registry entry id; must match `^[a-z0-9][a-z0-9-]{1,31}$`):

| Wave | Ids (priority) |
|---|---|
| W0 | `rog-ally-x` (high), `rog-xbox-ally` (high), `rog-xbox-ally-x` (high), `rog-xbox-ally-x20` (high) |
| W1 | `legion-go-s` (high), `legion-go-2` (high), `legion-go` (medium) |
| W2 | `msi-claw-a8` (high), `acer-nitro-blaze-8` (medium), `acer-nitro-blaze-11` (low), `acer-nitro-blaze-7` (low), `amd-desktop` (medium, generic) |
| W3 | `steam-deck-oled` (high), `steam-deck-lcd` (medium) |
| W4 | `msi-claw-8-ai-plus` (medium), `msi-claw-7-ai-plus` (low), `msi-claw-8-ex-ai-plus` (medium), `acer-predator-atlas-8` (medium), `onexplayer-3` (low), `msi-claw-a1m` (low) |
| W5 | `steam-machine` (low, only after W2 desktop) |
| W-P | `ayaneo-3` (medium), `gpd-win-5` (medium), `gpd-win-mini` (low), `onexplayer-x1-pro` (low), `onexplayer-f1-pro` (low), `aokzoe-a1x` (low), `zotac-zone` (low), `gpd-win-4` (low), `ayaneo-2` (low) |

The existing `rog-ally`, `generic-desktop`, `asus-ultrabook` are reference entries and are
**not** wishlist rows (drift check exempts reference ids). W4 rows carry the
upstream-readiness caveat in `notes`; W5/W-P rows are `low` and do not block anything.

### Implementation details (schemas, page, issue, review, credits, loans, outreach, metrics)

**Wishlist schema (`device-requests-v1`)** — one example entry:

```json
{
  "version": 1,
  "requests": [
    {
      "id": "legion-go-s",
      "device": "Lenovo Legion Go S",
      "vendor": "Lenovo",
      "class": "handheld",
      "wave": "W1",
      "priority": "high",
      "status": "needs-contributor",
      "owner_handle": null,
      "owner_public": false,
      "tester_on_request": false,
      "notes": "SteamOS SKU (Z2 Go) and Z1 Extreme Windows SKU; 8\" 1200p 120 Hz; needs Lenovo WMI/EC quirk pass.",
      "reference": "device-roadmap.md §4.2 / W1"
    }
  ]
}
```

- Required fields: `id`, `device`, `vendor`, `class`, `wave`, `priority`, `status`,
  `reference`. Optional: `owner_handle` (GitHub handle, `^[A-Za-z0-9][A-Za-z0-9-]{0,38}$`),
  `owner_public` (bool, default `false` — the handle is never rendered unless `true`),
  `tester_on_request` (bool, default `false`), `notes` (≤240 chars).
- `status` transitions (any transition is a PR; `device-request.yml` issue → maintainer
  applies if the reporter cannot open a PR):
  `needs-contributor` → `volunteer-found` (owner comments/assigned) → `in-progress`
  (PR open) → `needs-evidence` (profile merged, hardware evidence pending) → `supported`
  (registry entry exists with tier community or verified); `blocked` (upstream/boot
  blocker — reason in `notes`) from any state; back to `needs-contributor` if
  `volunteer-found`/`in-progress` sees no activity for 30 days (maintainer note).
- `provided` vs `required`: `needs-evidence` cannot become `supported` without a registry
  entry (drift check); `supported` without a registry entry fails CI.
- Validator `tools/validate-device-requests.py` runs with `--requests FILE --registry FILE`
  (registry optional if S157-T3 has not landed; the workflow runs both when present) and
  `--self-test` (valid/invalid fixtures: duplicate id, unknown wave/status/class, bad
  handle, over-long notes, `supported` without registry entry, registry entry missing from
  requests, reference ids exempt).

**`/porting` page (`site/porting.html`) — outline:**

1. Hero: "Help bring PlayOS to the device you already own" + three anchors (Find your
   device / Try it without installing / How review works).
2. Three ways to help cards: **Test** (~30 min), **Port** (a weekend), **Maintain**
   (ongoing), each with the concrete deliverable and a link.
3. **"Devices that need a contributor"** — table generated from `site/data/porting.json`
   (device, wave, priority, status chip, notes, link to the adopt issue when present,
   otherwise the `device-port.yml` issue link); no-JS renders as a static table; ≤27 rows.
4. **Try it without installing** — live boot (kernel token `playos.live=1`, USB/SD), run
   `playos device check --profile <file> --json --report report.json`, what to attach
   (report + redacted subsystem lines: no serials, MAC addresses, SSIDs, hostnames, account
   emails), install warning (repartitions internal disk) + recovery/A-B rollback link.
5. **How review works** — 5 business-day first response, one review round, statuses,
   Community vs Verified vs Certified (plain words, no marks claimed).
6. **Credits** — deterministic list generated from `registry.json` `contributors[]` /
   `CREDITS.md` (nothing if empty; the section hides when empty).
7. **Help another way** — donate/loan a device (`docs/device-loans.md` contact), spread the
   word; FAQ (warranty, data safety, no proprietary firmware, "my device does not boot",
   what you get).
- `site/data/porting.json` is a committed snapshot generated by
  `playos-foundation/tools/gen-porting.py --source ../playos-reference-devices
  [--registry ../playos-reference-devices/registry.json]` (or `--source-url` from a
  local checkout in CI) and `--check` fails on drift; `check_site.py` adds `porting.html`
  to `FULL_PAGES` and the sitemap; footer link "Porting"; i18n keys `page.porting.*` in
  `en`/`de`; Playwright smoke + axe + no-JS + visual baseline (update snapshots
  intentionally).

**Adopt-a-device issues** — convention: title `Adopt: <device name> (<id>)`, labels
`device-port` + `needs-device`, body = device/wave/priority, "What we need" checklist
(live-boot report · `device-profile.toml` · quirks notes/PR · evidence report), links
(`PORTING.md`, `/porting`, `#device-porting`), and an "I have this device" comment
template (which a maintainer mirrors into `owner_handle` + `volunteer-found`). Generate
the issue list with `playos-reference-devices/tools/make-adopt-issues.sh` (prints
`gh issue create` commands or a paste-ready markdown file; never runs automatically).
The first cohort issue set is the W0–W2 ids plus `steam-deck-oled` (≈15 issues); W3–W5/W-P
rows are visible in the wishlist table and can be adopted via `device-port.yml` without an
issue.

**Definition of done for a Community port** — checklist in `PORTING-PROGRAMME.md`:
folder `playos-reference-devices/<id>/` with `device-profile.toml` (validates; id matches
folder/wishlist; capabilities honest — profile is metadata, probe is authoritative) and
`README.md` (hardware notes, quirks, what works/does not, tested image/version); registry
entry `tier: community` (S157); `device-requests.json` status `supported` (or
`needs-evidence` while hardware evidence is pending); DCO sign-off; no proprietary
material. Verified adds the S157 conformance evidence + review; nothing in S173 promises
Certified.

**Review workflow and SLA** (in `PORTING-PROGRAMME.md`): label lifecycle
`device-port` → `needs-evidence` (missing hardware evidence) → `device-verified` (S157
evidence accepted) or `blocked` (with reason); maintainer checklist: CI green (profile
validator + requests drift + site/generator check), id/folder match, honest capabilities,
quirks documented, DCO on every commit, no proprietary material, evidence attached and
hash recorded, credit added only with consent; first substantive response ≤5 business days,
one review round (approve or concrete change list), 30-day inactivity returns status to
`needs-contributor`.

**Credits mechanism** — extend S157 `device-registry-v1` schema with optional
`contributors` (array of `{ "name": "string", "handle": "string?" }`; additive, default
empty; if S157-T2 has landed, make the additive schema edit in S173-T2 with pin/hash update
and note it in the Result). `playos-reference-devices/tools/gen-credits.py` writes a
deterministic `CREDITS.md` (sorted by device id then name; header "PlayOS device porters and
contributors"; generated-from note) checked by `--check` in CI and rendered on
`/porting`. `owner_handle` in the wishlist is private unless `owner_public: true`.

**Loans and micro-grants (`playos-foundation/docs/device-loans.md`)** — concrete
contents:
- Priority list = `device-requests.json` high-priority rows without an owner (generated
  table; refresh note).
- Private intake fields (email/form, never in repo): device + wishlist id, option
  (loan / donation / micro-grant), country, shipping estimate, device condition, loan
  expected return date, contact email, consent for public credit (handle or "private").
- Loan agreement template sections: parties, device description (no serial in repo),
  purpose (dev/test images only), loan period, shipping and insurance, damage/loss
  responsibility, data wipe, return address handling (private), no resale/rebranding,
  liability limits, governing law (Cyprus once S155 lands). Mark **legal review required:
  S155**.
- Micro-grant rules: reimbursement of hardware + shipping cost only; default caps
  **≤ €500 per device and ≤ €1,500 per rolling year** unless the owner overrides in
  writing; eligibility = approved device-requests high-priority row + a named contributor
  who will produce the profile/evidence; approval = owner in writing; receipts private;
  no payment for Verified claims.
- Public ledger template (`playos-foundation/docs/device-loans.md` table): `date | kind
  (loan/donation/grant) | wishlist id | recipient (handle or "private") | amount | fund
  source (S156) | receipt ref (private) | status | return date`.
- Process steps: contributor applies → owner approves → shipping/insurance arranged →
  device received (dev image) → evidence run → device returned (loan) → ledger row
  published → Result records totals. No purchase without owner approval.

**Outreach kit (`playos-foundation/docs/porting-outreach.md`)** — deliverables:
- Three message drafts ready to send (operator approves before sending): (a) short
  Discord/GitHub Discussion post (~80 words), (b) one subreddit post (~200 words, title +
  body, links `/porting`, mentions "we cannot buy every device — here is how to port the
  one you own"), (c) a personal invite to a known device-enablement modder (~120 words,
  asks for feedback on the porting kit first, not unpaid labour).
- Community table (the 10 venues from decision 9): venue | link | rules check (self-promo
  allowed? ask mods first) | who asked | date posted | response/volunteers.
- Mod-first sequence: read rules → message mods/modmail for permission → post once →
  answer replies for 24–48 h → never repost; no scraping/unsolicited DMs; invite list of
  real handles compiled at implementation time (criteria: public device-enablement
  contributions in HHD/Bazzite/ChimeraOS/Steam Deck mods/kernel device drivers).
- S172 integration: two **unapproved** `social/calendar.json` entries (Bluesky/Mastodon/
  X/Discord) + one `social/news.json` draft (all `approved:false`); wired to
  `playos.dev/porting` with UTM.

**Metrics and report** — `playos-reference-devices/tools/porting-report.py` (offline:
reads `device-requests.json`, `registry.json`, optional `--json`/`--markdown`) prints:
`as_of`, `requests_total`, `by_status`, `by_wave`, `by_priority`, `volunteers`
(`owner_handle` non-null), `supported_community`, `supported_verified`, `needs_evidence`,
`blocked`; manual monthly additions in `PORTING-PROGRAMME.md`: open adopt issues,
median days to first response, merged this period. First-90-day targets: ≥10 volunteers
registered, ≥3 community contributions in review/merged, ≥2 devices moved to `in-progress`,
≥1 loan/micro-grant if the fund is live.

**Task effort and order** (agent-facing; rough, not a commitment):

| Order | Task | Effort | Notes |
|---:|---|---|---|
| 1 | S173-T2 wishlist schema + seed + validator | 1.5–2 days | blocks T3/T4/T6 snapshot |
| 2 | S173-T3 issue templates + adopt issue script/list | 0.5–1 day | after T2 |
| 3 | S173-T4 `/porting` page + snapshot generator + site checks | 1.5–2 days | after T2; coordinate S157-T6 |
| 4 | S173-T5 contributor docs (`PORTING-PROGRAMME.md` + quickstart) | 1 day | parallel-safe |
| 5 | S173-T6 credits (`contributors[]` + `CREDITS.md`) + role/thanks templates | 0.5–1 day | registry schema coordination |
| 6 | S173-T7 loans/micro-grants doc + templates | 1 day (+ S155 legal) | parallel-safe; operator approval |
| 7 | S173-T8 outreach kit + calendar/News drafts | 0.5 day (+ operator posting) | after T1 |
| 8 | S173-T9 close-out | 0.5–1 day | after all |

Total agent work ≈ **6–8 days**; T1 operator can start immediately and blocks only T8
posting and the loans budget/legal step.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-reference-devices` | `device-requests.json` (seeded ids, statuses) + `tools/validate-device-requests.py` (+ fixtures/`--self-test`, registry drift) + `.github/workflows/device-profiles.yml` update; `tools/make-adopt-issues.sh`, `tools/gen-credits.py`, `tools/porting-report.py` (+ tests); `.github/ISSUE_TEMPLATE/{device-report,device-port,device-request}.yml` + `config.yml` links; `PORTING-PROGRAMME.md` (funnel, quickstart, DoD, review-SLA checklist, labels, credit/ownership, metrics, FAQ, outreach etiquette); generated `CREDITS.md`; `AGENTS.md`/`README`/`ROADMAP.md` pointers |
| `playos-foundation` | `site/porting.html` (outline in Design; `FULL_PAGES`/sitemap/footer/no-JS/axe/Lighthouse/visual baseline) + committed snapshot `site/data/porting.json` and `tools/gen-porting.py` (`--source`/`--check` drift); i18n `page.porting.*` in `en`/`de`; links from `devices.html` + `install.html` live-boot note; `docs/device-loans.md` (policy, intake fields, loan agreement template, micro-grant caps/rules/ledger), `docs/porting-outreach.md` (3 drafts, community table, mod-first sequence, invite criteria), `tools/web` Playwright spec + snapshot updates |
| `playos-spec` | `schemas/device-requests-v1.json` (+ schema pin/hash tests) + additive `contributors` field in `device-registry-v1.json`, this sprint, Result, roadmap Lane U/SUMMARY status; link from `device-roadmap.md` to the programme |
| `playos-memorymap` | `STATUS.md` row/next-up for S173, notes/recipe if needed |
| **No other repo changes** | `playos-cloud`, `playos-marketplace`, `playos-refdistro`, `playos-init`, `playos-runtime`, `playos-platform-api`, `playos-shell`, `playos-tools` unchanged (S157 owns `playos device check`); GitHub labels/Discussions category and Discord channel are operator UI steps |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Effort | Status |
|---|---|---|---|---|
| S173-T1 | **Operator (human):** (a) approve the programme budget: default micro-grant caps ≤ €500/device and ≤ €1,500/rolling year (or override), loan-agreement legal review with S155, name the intake route (`hello@playos.dev` until S153); (b) in GitHub: create labels `device-port` (porting work), `needs-device` (waiting for a device owner), `needs-evidence` (profile merged, evidence pending), `good-first-issue`, `device-verified`; enable repo Discussions on `playos-reference-devices` + `playos-spec` with a "Device porting" category (description: "Help port PlayOS to a device you own"); (c) in Discord: create `#device-porting` under Developers (topic: "Porting help — wishlist at playos.dev/porting") and roles `PlayOS Porter`/`Device Maintainer`; (d) approve the launch post and the outreach messages | operator (GitHub/Discord/legal) | 0.5 day | not started |
| S173-T2 | `playos-spec/schemas/device-requests-v1.json` (fields/enums/handle regex per Design) + `playos-reference-devices/device-requests.json` seeded with the Design ids/priorities/statuses + `tools/validate-device-requests.py` (`--requests/--registry/--self-test`, drift rule, reference ids exempt) + valid/invalid fixtures + `device-profiles.yml` workflow update (requests validation + registry drift when registry exists) + additive `contributors` field in `device-registry-v1.json` (if S157-T2 landed; pin/hash update) | `playos-spec`, `playos-reference-devices` | 1.5–2 days | not started |
| S173-T3 | GitHub issue templates `device-report.yml`, `device-port.yml`, `device-request.yml` (device id/name, model, image/version, what works/fails, report attached, DCO/consent checkbox) + `config.yml` links (`/porting`, Discussions, `PORTING.md`); `tools/make-adopt-issues.sh` (prints `gh issue create` commands + paste-ready `adopt-issues.md`; adopt-issue body per Design convention; never auto-runs); first-cohort adopt-issue list (W0–W2 + `steam-deck-oled`, ≈15); label list + Discussion category text in `PORTING-PROGRAMME.md` and cross-link from S172 `docs/community.md` | `playos-reference-devices`, `playos-foundation` | 0.5–1 day | not started |
| S173-T4 | `site/porting.html` per Design outline (hero, three ways, generated wishlist table from `site/data/porting.json`, live-boot/offline-check + redaction, review/SLA, credits from `registry.json`/`CREDITS.md`, donate/loan + FAQ); `tools/gen-porting.py` (`--source ../playos-reference-devices`, `--registry`, `--check` drift, deterministic snapshot); `check_site.py` `FULL_PAGES`/sitemap, footer link, i18n `page.porting.*` `en`/`de`, no-JS fallback, Playwright smoke/axe/visual/no-JS (PORT=18099), links from `devices.html` + `install.html` live-boot note | `playos-foundation` | 1.5–2 days | not started |
| S173-T5 | `playos-reference-devices/PORTING-PROGRAMME.md`: contributor funnel, live-boot test (`playos.live=1`, USB/SD; no internal-disk change), offline `playos device check --profile ... --json --report` + what to attach + redaction list, profile/quirks PR with DCO, definition of done, review checklist/SLA/labels, 30-day stale rule, credit/ownership (`owner_public`, `contributors[]`), FAQ, no-proprietary-material rule; cross-link S157 `PORTING.md`; `install.html` live-boot note | `playos-reference-devices`, `playos-foundation` | 1 day | not started |
| S173-T6 | Credits + channels: `tools/gen-credits.py` (deterministic `CREDITS.md` from registry `contributors[]`; sorted; header; `--check`) + tests; `playos-foundation` credits section driven by snapshot (hidden when empty); S172 templates for contributor thanks (release-note line, News item) and Discord role assignment note; `tools/porting-report.py` (counts per Design) + monthly note table in `PORTING-PROGRAMME.md` | `playos-reference-devices`, `playos-foundation` | 0.5–1 day | not started |
| S173-T7 | `playos-foundation/docs/device-loans.md` per Design: priority list from `device-requests.json`, private intake fields, loan agreement template (S155 legal-review flag), insurance/damage/return/wipe/data privacy, micro-grant eligibility + default caps + approval + public ledger columns + receipts; link from `/porting`; operator approval recorded (open or parked) | `playos-foundation` | 1 day (+ legal) | not started |
| S173-T8 | Outreach + first cohort: `playos-foundation/docs/porting-outreach.md` (3 message drafts, community table for the 10 venues, mod-first sequence, invite criteria) ; compose real invite list of known device-enablement modders at implementation time; add two **unapproved** S172 `social/calendar.json` entries + one `social/news.json` draft linking `/porting` with UTM; after operator approval, post/send and record responses honestly (target ≥10 volunteers / ≥3 profiles in review or merged — report the real number) | `playos-foundation`, `playos-reference-devices` (operator posting/sending) | 0.5 day (+ operator) | not started |
| S173-T9 | Close-out: Result with evidence (requests/registry drift, `/porting` live + snapshot check, issue templates/adopt issues/labels/Discussions/Discord status, contributors/PRs with handles, loan/micro-grant status, parked items, honest metrics), roadmap/SUMMARY/STATUS updates, memorymap, `check-sprints.sh`/`mdbook`, commits + pushes per repo | `playos-spec`, `playos-memorymap` | 0.5–1 day | not started |

---

## Acceptance Criteria (exit)

1. `playos-spec/schemas/device-requests-v1.json` exists and `device-requests.json`
   validates (`--self-test` passes: duplicate id, bad wave/status/class/handle, over-long
   notes, `supported` without registry entry, registry entry missing from requests all
   fail; reference ids exempt); the file contains ≥25 rows including the Design seed ids
   with honest statuses and is in sync with `registry.json` (drift check in CI).
2. `device-registry-v1.json` accepts optional `contributors[]` (additive; schema pin/hash
   updated and tested) and `tools/gen-credits.py --check` passes producing a deterministic
   `CREDITS.md` (sorted, header, handles as consented).
3. GitHub templates: `device-report.yml`, `device-port.yml`, `device-request.yml` render
   and link to `/porting`, `PORTING.md`, Discussions and `#device-porting`; `config.yml`
   links updated; `tools/make-adopt-issues.sh` prints the adopt-issue commands/markdown
   using the `Adopt: <device> (<id>)` convention with `device-port`+`needs-device` labels
   and the "What we need" checklist; the first-cohort list (W0–W2 + `steam-deck-oled`,
   ≈15) is generated and (operator) issues created or the script output committed.
4. `playos.dev/porting` is live (HTTP 200), in `FULL_PAGES`/sitemap/footer, i18n
   `page.porting.*` in `en`/`de`, no-JS static table renders, Playwright smoke/axe/visual/
   no-JS pass, `links.py` passes; it contains the Design sections (three ways, wishlist
   from `site/data/porting.json`, live-boot/redaction, review/SLA, credits hidden-when-
   empty, donate/loan, FAQ); `tools/gen-porting.py --check` passes (snapshot in sync);
   `devices.html` and `install.html` (live-boot note) link to it; the live-boot safety note
   and install warning are present.
5. Contributor documentation `PORTING-PROGRAMME.md` covers: funnel, live-boot/offline-check
   quickstart (`playos device check --profile ... --json --report`), what-to-attach +
   redaction list, profile/quirks PR with DCO, Community-port definition of done, review
   checklist/labels/5-day SLA/30-day stale rule, honest statuses, `owner_public`/credit
   rules, no-proprietary-material rule, FAQ, outreach etiquette; S157 `PORTING.md` is
   cross-linked.
6. Loans/micro-grants: `docs/device-loans.md` has the priority list, private intake fields,
   loan agreement template sections with the S155 legal-review flag, insurance/damage/
   return/wipe/data-privacy rules, micro-grant eligibility + default caps (€500/device,
   €1,500/year unless overridden) + approval + public ledger columns + receipts; no
   addresses or personal data in repo; operator budget/legal status recorded (open/parked).
7. Outreach: `docs/porting-outreach.md` has the 3 message drafts, the 10-venue community
   table, the moderator-first sequence and invite criteria; two **unapproved** S172
   calendar entries + one News draft exist; after operator approval, posts/sends are made
   and responses recorded honestly (target ≥10 volunteers and ≥3 profiles/evidence reports
   in review or merged, or the real number with blockers).
8. Metrics: `tools/porting-report.py` runs offline and outputs the Design fields
   (`requests_total`, `by_status`, `by_wave`, `by_priority`, `volunteers`,
   `supported_community`, `supported_verified`, `needs_evidence`, `blocked`); the monthly
   note table exists in `PORTING-PROGRAMME.md` with one real row; no fabricated numbers.
9. Operator settings recorded in the Result: labels (5), Discussions + "Device porting"
   category, Discord `#device-porting` + roles, budget/caps and loan legal status; if
   blocked, the blocker is stated (not assumed).
10. No OS/ABI/runtime/image change; no proprietary material accepted; community tier not
    gated behind heavy legal paperwork; Verified/Certified remain S157-gated;
    `check-sprints.sh`/`mdbook build` pass; Result, roadmap, SUMMARY and memorymap STATUS
    updated; repo CI (`device-profiles`, site checks, i18n, Playwright) green; commits
    pushed per repo.

---

## Test Strategy

- **Unit tests (stdlib `unittest`):**
  `playos-reference-devices/tools/test_validate_device_requests.py` (valid/invalid schema
  fixtures per the list in AC1, drift fixtures with a fake `registry.json`, `--self-test`);
  `test_gen_credits.py` (deterministic output, sorting, empty registry, handle consent
  rules, `--check` drift); `test_porting_report.py` (counts from fixture requests/registry);
  `playos-foundation/tools/test_gen_porting.py` (`--check` drift, deterministic snapshot,
  empty-registry credits hiding); JSON schema pin/hash tests in `playos-spec/schemas`.
- **Static/CI checks:** `playos-reference-devices` `.github/workflows/device-profiles.yml`
  (profiles + requests validation + registry drift + credits `--check`); `playos-foundation`
  `tools/check_site.sh`, `tools/i18n-check.py`, `tools/web/links.py`, Playwright
  `porting.spec.js` (smoke, axe 0 serious/critical, no-JS table, visual baseline;
  `PORT=18099` local server); `playos-spec` `tools/check-sprints.sh` + `mdbook build`;
  shellcheck/lint on `make-adopt-issues.sh` (syntax `bash -n`).
- **Ops/manual verification:** issue templates render on GitHub (preview in UI);
  labels/Discussions category/Discord channel/roles exist (operator confirmation recorded);
  adopt issues created or the script output reviewed; `/porting` and linked pages return
  200 (`curl -I`); `gh issue list`/labels checked; loan/micro-grant doc reviewed by operator
  (legal flag noted); outreach posts only with operator approval; evidence stored as
  links/handles only (no addresses/serials).
- **Outcome evidence (honest):** run `porting-report.py`, record real volunteers/PRs and
  blockers; no QEMU/device testing required by this sprint (S157 covers conformance runs).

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
