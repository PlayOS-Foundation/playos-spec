# Sprint 156 — Donations, Sponsorships and Community Funding

**Goal:** Give PlayOS a legitimate, transparent way to accept community donations and
corporate sponsorships: an operator-chosen platform route (GitHub Sponsors and/or
Liberapay/Open Collective fiscal host/company payment link), an approved funding policy
and sponsorship agreement, a PlayOS-themed `playos.dev/support.html` page, repo
`.github/FUNDING.yml` links, and the accounting/receipt/recognition process behind them —
with no payment code, no perks/merch, and no false tax-deductibility claims. Consumers of
the money are the IP/company owner from [S155](Sprint-155.md); this sprint sets up the
collection path and policy.

**Primary outcome:** The owner's approved funding account is live and can receive
donations/sponsorships through the chosen route; `https://playos.dev/support.html` explains
what the money supports, links the live funding platform(s), states the no-perks /
no-tax-deductibility / refund / privacy / sponsorship-vs-commercial-license policy and
links `hello@playos.dev`; every public repo carries a valid `.github/FUNDING.yml`; and a
separate ledger/reconciliation + quarterly transparency template and sponsorship
agreement exist in `playos-foundation/docs/legal/` (no payment integration code, no
crypto).

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready.
Operator/legal-gated on S156-T1 (funding route choice, platform account/KYC/2FA,
accountant tax/VAT/social-insurance treatment in Cyprus, approved policy/sponsorship
wording, bank/ledger setup). Agent tasks need the T1 platform handle/URL and approved
wording; do not publish placeholder/unofficial links. **Task order is optimized for
fastest live donations:** T1 operator account → T2 support page + minimal policy → T3
`.github/FUNDING.yml` Sponsor buttons → T4 funding/accounting/transparency docs → T5
corporate sponsorship/fiscal-host/brand → T6 close-out (corporate sponsorship/fiscal-host
work follows the first live donation link).

**Sequencing:** Lane T, after [S155](Sprint-155.md) records the Cyprus company/IP owner and
legal register, [S153](Sprint-153.md) provides official contacts/mail DNS, and
[S154](Sprint-154.md) fixes licensing/CLA; the site page waits for Lane R
[S150](Sprint-150.md) shared-page edits. Independent of S151/S152 runtime work. Touches
`playos-foundation` (`site/support.html`, footer/nav link, checker/links/visual baselines,
`docs/legal/funding*.md`, `TRADEMARKS`/brand recognition rules), `playos-spec` (this
sprint, Result, roadmap/SUMMARY), `playos-memorymap` (STATUS/pin), and all public repos
(`.github/FUNDING.yml`, optional README Support section). No OS/image/API/runtime change;
no payment provider integration code; no `versions.lock` bump except README/FUNDING text
commits if consuming repos pin changes (bump pins at close-out).

---

## Handover for a new agent — start here

### First action (mandatory)

```bash
cd ~/playos && for d in playos-*; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, [S155](Sprint-155.md) (entity/IP/trademark/monetization
readiness, `playos-foundation/docs/legal/`), [S153](Sprint-153.md) (contacts/mail DNS),
[S154](Sprint-154.md) (licenses/CLA/brand), `playos-foundation/site/{terms.html,privacy.html,publishers.html,licenses.html,brand.html}`,
`playos-foundation/tools/{check_site.py,check-site.sh,web/links.py}`,
`playos-foundation/.github/workflows/{deploy.yml,web-verify.yml}`, and the memory map's
STATUS/legal notes.

### State of the world (verified 2027-01-02)

- **No donation or sponsorship route exists:** no platform account, no funding page, no
  `.github/FUNDING.yml` in any repo, no sponsorship agreement, no donation ledger or
  transparency report. S155 parks sponsorship/donations as a follow-up.
- **No payment code or checkout exists** in the Store/cloud/website; payments for games,
  subscriptions and payouts are parked S155 work. S156 is **links to external platforms
  and policy pages only** — no Stripe/PayPal API integration, no card data handling on
  playos.dev.
- **Entity/tax context:** owner is in Cyprus (EU); S155 registers a Cyprus private limited
  company and legal register (`docs/legal/entity.md`, `ip-and-trademarks.md`,
  `accounts-ownership.md`, `store-payouts.md`, `commercial-license.md`,
  `foundation-later.md`). Donations collected before the company exists are personal
  income/sole-trader treatment to confirm with the accountant; after incorporation the
  company or a fiscal host should receive them. A Cyprus Ltd is not a charity —
  donors cannot claim tax deductibility unless a registered non-profit/fiscal host
  provides it.
- **Website:** `playos.dev` is GitHub Pages (`site/`); legal/trust pages and footer exist
  (S141/S144/S149-era; `check_site.py` enforces `FULL_PAGES`/sitemap/footer/links,
  axe/Lighthouse/visual baselines run in `web-verify.yml`); no support/donate page; no
  external payment links today. Official contacts (`hello@playos.dev`, `support@`,
  `publishers@`, `privacy@`, `security@`) come from S153.
- **Public repos:** 15 repos under the `PlayOS-Foundation` GitHub organization (org name
  `PlayOS-Foundation`; check GitHub Sponsors org profile status with T1). No
  `.github/FUNDING.yml` files exist. Repos have their own `.github/workflows` in some
  cases; some directories may have a `.github/` folder.
- **Recipient options (T1 decides):**
  1. **Company route (preferred after S155):** GitHub Sponsors for the organization
     (verified org + bank/Stripe Connect) or a company payment link (Stripe/PayPal
     business) shown on `support.html`; corporate sponsors get an invoice/agreement from
     the company.
  2. **Personal route (only before the company exists):** GitHub Sponsors personal +
     Liberapay, separate bank/ledger, accountant-approved wording; move to the company
     when incorporated (don't mix with company/brand IP ownership).
  3. **Fiscal host/non-profit route:** Open Collective via a fiscal host (Open Source
     Collective/Open Collective Europe) for transparent community funding and possible
     donor tax treatment; host approval/fee (typically ~5–10%) and payout rules apply,
     funds are held by the host, and deductibility depends on the host's status.
  GitHub Sponsors requires an eligible country and Stripe Connect onboarding (Cyprus +
  W-8BEN tax form for non-US persons); platform KYC/2FA is mandatory. No crypto.

### Gotchas that will cost hours

- **“Donation” label does not make money tax-free.** Solicited payments for your work or
  the project are generally taxable income (personal or company) in Cyprus; VAT/social
  insurance/OSS can apply, especially with perks or digital goods. T1 must get the
  accountant's written treatment and the policy must not promise otherwise. Never state
  donations are tax-deductible unless the chosen fiscal host/non-profit confirms it in
  writing.
- **No perks/merch/digital goods in v1.** Early access, support priority, private builds,
  stickers/merch, paid memberships or anything in exchange for money creates a sale
  (VAT/consumer rights/refunds/consumer-protection obligations). S156 is pure
  support/donation + corporate sponsorship; perks/merch are a separate future sprint with
  tax review.
- **Platform eligibility/account setup is human:** GitHub Sponsors org requires a verified
  organization + bank/Stripe Connect; personal accounts need KYC/tax forms; Open
  Collective needs host application/approval; corporate sponsorship invoices use the
  company details from S155 (legal name/registration/VAT from T1). Do not create accounts
  or submit tax/KYC data on the owner's behalf.
- **Don't mix donation and commercial-license/sponsorship sales.** A commercial AGPL
  license exception or OEM contract is a paid contract invoiced by the company (S155
  `commercial-license.md`), not a donation; a corporate sponsorship may buy visibility
  (logo/name) under a sponsorship agreement, not a license grant. Keep three tracks
  separate in the policy: community donation, corporate sponsorship, commercial license.
- **Sponsor recognition requires permission and brand rules:** list sponsors only with
  written opt-in; no implied endorsement; logo use follows `brand.html`/`TRADEMARKS.md`;
  don't add a sponsor logo to the site without permission/expiry/removal process.
- **Website checks are unforgiving:** adding `support.html` requires `FULL_PAGES`/sitemap/
  footer-legal/links updates in `check_site.py`, `links.py`/`web-verify` (axe/Lighthouse/
  visual baselines) and JSON-LD/canonical metadata consistent with other full pages; the
  page must not load payment iframes/JS (links open externally with `rel="noopener"` and
  privacy note). Wait for S149/S150/S153 shared-page edits or coordinate.
- **`.github/FUNDING.yml` syntax/platform handle:** GitHub renders the Sponsor button from
  the default branch `.github/FUNDING.yml`; wrong handles show a broken button. Supported
  keys: `github` (list of usernames/orgs), `patreon`, `open_collective`, `ko_fi`,
  `tidelift`, `community_bridge`, `liberapay`, `issuehunt`, `lfx_crowdfunding`,
  `polar`, `buy_me_a_coffee`, `thanks_dev`, `custom` (list of URLs). Use only live,
  T1-verified values; don't point `github:` at the org unless org sponsorship is enabled.
  Keep YAML minimal (`github: [PlayOS-Foundation]` or `custom: ["https://playos.dev/support.html"]`).
- **Accounting/reconciliation is required from day one:** donations must land in a
  dedicated bank/payment account (company or personal, not commingled with personal
  spending), be reconciled monthly against platform reports (fees, gross/net), and be
  recorded as income in bookkeeping (accountant decides categories/invoices/receipts).
  Platform fees reduce net; record gross and net; keep 1099/W-8BEN/statement records.
- **Open Collective is not a bank account for you:** the fiscal host owns/controls the
  budget; spending requires approved expenses/invoices; fees/limits vary; funds cannot be
  freely withdrawn personally. Read host agreement; get accountant advice before applying.
- **Do not accept payments on personal accounts for company/brand IP after S155** without
  accounting clarity; the fund recipient should match the IP owner or the fiscal host.
- **No payment credentials/PII in repo:** platform links and policy only; no Stripe keys,
  bank details, donor lists or tax IDs in the repo; donor privacy policy (what platform
  sees: name/email/payment handled by platform, not stored by PlayOS).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 156 — Donations, Sponsorships and Community Funding.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-156.md — the complete,
agent-ready spec. Also read Sprint-155.md (legal entity/IP/monetization, docs/legal),
Sprint-153.md (official contacts), Sprint-154.md (licensing/brand),
playos-foundation/site legal/trust pages, tools/check_site.py/links.py, and the
deploy/web-verify workflows.

WORK ISOLATED: edit playos-foundation (docs/legal/funding*.md, site/support.html + footer/
nav/sitemap/checker/visual baselines), all public repos' .github/FUNDING.yml (and optional
README Support section), playos-spec (this sprint, Result/roadmap/SUMMARY), playos-memorymap
(STATUS/pin). Operator tasks (funding route decision, platform account/KYC/2FA, Cyprus
accountant tax/VAT treatment, approved policy/sponsorship wording, bank/ledger setup) are
human-owned: do NOT create platform accounts, enter KYC/tax/bank data, accept payments,
or publish placeholder platform handles/links. If T1 evidence (approved route/handles and
legal wording) is missing, draft policy/support page templates with clearly marked
placeholders (do not deploy/link them) and record the blocker in the Result.

DELIVERABLE: approved funding policy + sponsorship agreement + accounting/transparency
templates in playos-foundation/docs/legal/, site/support.html + footer link + checks,
valid .github/FUNDING.yml across public repos, quarterly use-of-funds template, and Result
evidence from the owner's live funding account. No payment integration code, no perks/merch.

FIRST ACTIONS: cd /home/nikmes/playos && for d in playos-*; do git -C "$d" status -sb &&
git -C "$d" log --oneline -3; done, then read the files above. Commit per repo with
`subsystem: imperative summary`; run check-site/web-verify/links and spec
tools/check-sprints.sh + mdbook build at close-out.
```

---

## Decisions locked

1. **Funding routes allowed in v1:** (a) **company route** (preferred once S155 company
   exists): GitHub Sponsors for the GitHub organization if enabled, and/or a company
   payment link (Stripe Payment Link/PayPal business) linked from `support.html`, with
   corporate sponsors invoiced by the company; (b) **personal route** only if the owner is
   pre-incorporation: personal GitHub Sponsors + optionally Liberapay, separate bank/ledger;
   (c) **fiscal host** (Open Collective via an approved host) if the owner chooses
   transparent community funding / possible donor tax treatment. Exactly one primary route
   is chosen by T1 and recorded in `docs/legal/funding.md`; secondary links optional.
   **Fastest live path before S155:** personal GitHub Sponsors (one simple no-perk tier,
   separate bank/ledger, personal-income accounting) with explicit disclosure, then
   transition future donations to the company/org/fiscal host after incorporation; wait
   for the company route if the goal is corporate sponsors/OEM funding or official brand
   alignment from day one.
   No crypto; no Ko-fi/Patreon-style paid memberships/perks in v1 (parked).
2. **No perks, merch, early access, private builds or paid membership tiers in v1.**
   Support is pure community donation/sponsorship; corporate sponsorship may include
   opt-in name/logo recognition under a sponsorship agreement (not a license, not
   endorsement). Perks/merch/digital goods need a separate sprint with VAT/consumer-law
   review.
3. **Policy wording:** "Support PlayOS development" — funds cover hosting/domains/mail
   (S151/S153), cloud/Store infrastructure, hardware/test devices, and maintainer time;
   it is **not** a purchase, not equity/investment, **not tax-deductible** unless the
   chosen fiscal host/non-profit states it in writing, no goods/services are exchanged in
   v1, refunds/chargebacks handled per platform policy/owner approval, donor data is
   handled by the platform (PlayOS stores no card data); contact `hello@playos.dev`
   (sponsorship/commercial) and `privacy@playos.dev` (donor privacy). Owner/accountant
   approves final wording before publication.
4. **Accounting/receipts:** a dedicated bank/payment account and ledger; monthly
   reconciliation of platform gross/fees/net to bookkeeping; Cyprus accountant confirms
   income/tax/VAT/social-insurance treatment and whether receipts/invoices are required;
   company-route donations are recorded as company income; fiscal-host funds recorded per
   host statements; no commingling; transparency report template quarterly (totals/use
   categories, no donor PII unless opt-in recognition).
5. **Website page:** `https://playos.dev/support.html` (PlayOS-themed full page,
   `FULL_PAGES`/sitemap/canonical/OG metadata; footer/nav Support link; no inline payment
   forms/scripts; external platform links `rel="noopener"`), linking the live chosen
   route(s), what funds, policy/FAQ, corporate sponsorship contact, and privacy note.
   Update `check_site.py`, `tools/web/links.py`, axe/Lighthouse/visual baselines; wait for
   Lane R/S153 shared-page edits.
6. **Repos:** add `.github/FUNDING.yml` to every public PlayOS repo with only T1-verified
   live values (`github: [PlayOS-Foundation]` if org sponsors enabled and/or
   `custom: ["https://playos.dev/support.html"]`; optional `liberapay`/`open_collective`
   if chosen); optional short `Support PlayOS` README section; no license/behavior change;
   document the config in `docs/legal/funding.md`. If the org Sponsors profile is not
   enabled, use only the `custom` URL until it is.
7. **Corporate sponsorship vs commercial license:** sponsorship buys acknowledgement
   under a sponsorship agreement/template (term, fee, tax invoice from the company,
   opt-in name/logo use, no endorsement, removal on expiry); commercial AGPL license
   exception/OEM licensing lives in S155 `commercial-license.md` and is separate. No
   sponsor gets code/license rights implicitly.
8. **Foundation/fiscal-host path:** S155 `foundation-later.md`; if T1 selects Open
   Collective/fiscal host, document host name/fees/rules/donor deductibility and link the
   host budget page; if later a registered non-profit/foundation is formed, donations can
   move there with a clear announcement. Don't claim non-profit/tax-deductible status
   before it exists.
9. **No runtime/API/Store/cloud code changes and no payment integration.** S156 is
   docs/site/repo metadata + operator account setup/evidence. Payment/checkout/payouts
   remain parked; no `versions.lock` bump except README/FUNDING metadata commit pins at
   close-out.

---

## Design

### Personal vs corporate recipient (clarification 2027-01-02)

The practical difference is **who legally receives the money and carries the tax,
liability and brand obligations** — not which button is clicked on GitHub.

| Aspect | Personal (you / sole trader) | Corporate (Cyprus Ltd, company Sponsors/Stripe, or fiscal host) |
|---|---|---|
| Recipient | You personally | The legal company (bank/tax details from S155) or the fiscal host |
| Tax | Personal income (Cyprus income tax, self-employed/social-insurance rules, VAT if turnover/perks trigger it; accountant confirms); typically not tax-deductible for donors | Company income (Cyprus corporate rate ~12.5% — accountant confirms; VAT on sponsorship/advertising/rewards; annual accounts/audit); not tax-deductible for donors unless a registered non-profit/fiscal host states so |
| Liability | Unlimited personal liability | Limited to the company |
| Contracts/invoices | Sole-trader invoicing possible but weaker for OEM/publisher/commercial-license deals | Company invoices with legal name/registration/VAT; signs publisher/OEM/certification/commercial-AGPL/sponsorship agreements |
| IP/brand fit | Mismatch after S155 (IP/trademarks held by the company; you'd collect for company-brand work personally unless agreed) | Matches the IP/trademark/brand owner and legal register |
| Donor perception | Fine for small community tips; ad-hoc for larger sponsors | More official/credible for sponsors; invoices/receipts, sponsor recognition, VAT where applicable |
| GitHub Sponsors | Personal Sponsors — Stripe Connect/bank/W-8BEN, fastest; `github: [username]` | Organization Sponsors (`github.com/sponsors/PlayOS-Foundation`) — requires verified GitHub org + org bank/Stripe Connect/tax info. **A GitHub org is not a legal company:** the income/tax belongs to the entity/person behind onboarding; use the company's bank/tax details to be truly corporate |
| Setup effort | ~15–30 minutes if bank/Stripe ready | Days/weeks: S155 incorporation, company bank account, KYC, org verification |
| Accounting | Separate account + ledger; personal income; transition later | Company bookkeeping/accounting/audit, invoices, sponsor agreements |
| Best use | Quick community tips before incorporation | Corporate sponsorships, OEM/partner funding, official brand/Store funding, larger/ongoing donations |

**Transition (personal → company after S155):** keep personal-route donations in a
separate bank/ledger and report them as personal income (historical donations stay
personal); after the company/IP assignment, create the company Sponsors/payment link
(company bank/tax details) or fiscal-host budget, update `support.html`, `.github/FUNDING.yml`
and policy/transparency docs to the company route, announce the change, and route all new
corporate sponsorships/commercial-license money to the company or host — never mix
company/brand IP income into a personal account. Tax-deductibility: neither personal nor a
Cyprus Ltd gives donors a deduction; only a registered non-profit/fiscal host that says so
in writing.

### Funding policy and docs (`playos-foundation/docs/legal/`)

- `funding.md` — chosen route(s), live platform URLs/handles, owner/accountant/lawyer
  review status, recipient (company/personal/fiscal host), bank/ledger location (no
  sensitive numbers), tax/VAT treatment notes, fees/reconciliation, refunds/chargebacks,
  contact/privacy, no-perks/no-tax-deductibility statement, change/disable process.
- `funding-sponsorship.md` + sponsor agreement template — corporate sponsorship tiers
  (amount ranges, duration, recognition: name/logo permission, no endorsement, no license,
  invoice from company with VAT/tax details from S155, termination/removal, governing law).
- `funding-transparency.md` + `funding-ledger.csv` template (dates, platform, gross, fees,
  net, category, note; no donor PII unless opt-in recognition) and quarterly
  `support.html`/docs summary template (totals/use of funds).
- Update S155 docs links (`README.md` legal index, `accounts-ownership.md`,
  `foundation-later.md`, `brand.html` recognitions) and memorymap recipe/notes.

### Website page (`playos-foundation/site/support.html`)

- PlayOS-theme full page (`FULL_PAGES`, indexable, canonical/OG/Twitter meta + JSON-LD if
  consistent with other pages), skip link/landmarks/heading order; sections:
  *Support PlayOS* hero; *What your support funds* (hosting, domains/mail, cloud/Store
  infrastructure, test hardware, development time); *Ways to support* cards linking
  GitHub Sponsors / chosen platform / corporate sponsorship `mailto:hello@playos.dev`;
  *What it is not* (not a purchase/equity, not tax-deductible unless stated by the
  host/non-profit, no goods/services/perks); *Corporate sponsors* (agreement/invoice,
  recognition policy); *Transparency* (quarterly totals template/updates); *Privacy &
  refunds* (platform handles payment/PII, refund/chargeback per platform/owner,
  `privacy@playos.dev`); FAQ. No payment iframes/JS/trackers beyond existing GoatCounter.
- Add Support link to footer (`.footer-legal` or adjacent) and/or nav; update
  `check_site.py` (`FULL_PAGES`, sitemap URL, footer/trust checks as appropriate),
  `tools/web/links.py` external link handling, visual baselines, axe/Lighthouse budgets;
  run `check-site.sh`/`check-public-auth.sh`/`check-web-tokens.sh`/`web-verify`; verify
  live `https://playos.dev/support.html` (200, links) once deploy authorized.

### Repo funding metadata

For each public repo: create `.github/FUNDING.yml` (keep existing `.github/` contents/
workflows intact), e.g.:

```yaml
github: [PlayOS-Foundation]
custom: ["https://playos.dev/support.html"]
```

Use only live T1-verified values; if org Sponsors is not active, omit `github` and keep
`custom`. Optionally add a short `## Support PlayOS` README link; no behavior/license
changes. Validate YAML syntax with a stdlib check or Python/PyYAML if available in CI;
record which repos got the file (all public repos).

### Operator setup (T1)

1. Decide route (company vs personal vs fiscal host) with accountant/legal; record in
   `funding.md`.
2. Create/enable platform: GitHub Sponsors (org profile: verify organization, bank/Stripe
   Connect, tax profile; or personal account) and/or Liberapay/Open Collective host
   application; complete KYC/2FA; note fees/payout schedule; if company route, business
   bank account/payment processor (Stripe payment link) with company details from S155.
3. Approve final `support.html`/policy/sponsorship wording with accountant/lawyer; set up
   dedicated bank/ledger and monthly reconciliation; record platform handles/URLs in
   `funding.md`; optionally do a small live self-donation/refund test if platform allows
   (record evidence without amounts/donor PII).
4. Add corporate sponsorship invoice/agreement terms (company name/registration/VAT from
   S155) and recognition opt-in; approve transparency reporting cadence.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | `docs/legal/funding*.md` (policy, sponsorship agreement, ledger/transparency templates), `site/support.html`, footer/nav link, `check_site.py`/`links.py`/sitemap/visual updates; link from `docs/legal/README.md`/`brand.html`/`publishers.html`/`licenses.html` as appropriate; run web checks |
| all public PlayOS repos | `.github/FUNDING.yml` with live T1-verified links; optional README Support section; no license/code change |
| `playos-spec` | This sprint, Result, roadmap + SUMMARY status (S156), Lane T updates |
| `playos-memorymap` | `STATUS.md` row S156 + pin/recipe notes (funding/accounts) |

**No runtime code changes:** no Store/cloud/payment integration, no OS/ABI/image changes,
no `playos-init`/shell/runtime/platform-api/tools/samples/refdistro code changes; no
`versions.lock` bump except metadata/README commit pins at close-out.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S156-T1 | **Operator/accountant/legal — fastest live account:** decide the fastest route (default personal GitHub Sponsors if S155 company is not ready; company Sponsors/payment link or fiscal host only if ready/chosen); get Cyprus accountant's basic written treatment for donations (income/tax/VAT/social insurance, no tax-deductible unless host/non-profit confirms) and approve minimal wording; complete GitHub Sponsors onboarding (Stripe Connect/bank, KYC/2FA, W-8BEN as applicable), one simple no-perk Support tier (monthly/one-time), dedicated bank/ledger; record live sponsor URL/handle + review status | operator (platform/accountant/legal) | not started |
| S156-T2 | **Fastest public donation surface:** author minimal approved `docs/legal/funding.md` (chosen route, live T1 link, policy/no-perks/no-tax-deductible/refunds/privacy/contacts, fees/reconciliation, change/disable) and build `site/support.html` (PlayOS theme, full page meta/canonical/sitemap/FULL_PAGES, what funds/ways to support/corporate sponsors/what it is not/transparency/privacy+refunds/FAQ, live T1 link, `hello@`/`privacy@` contacts, no payment JS), footer/nav Support link, update `check_site.py`/`links.py`/visual baselines, run check-site/check-web-tokens/web-verify; verify live URL if deploy authorized | `playos-foundation` | not started |
| S156-T3 | **Sponsor buttons in repos:** add `.github/FUNDING.yml` to every public repo using only T1-verified live values (`github: [<handle/org>]` only when that Sponsors profile is active, `custom: ["https://playos.dev/support.html"]`, optional `liberapay`/`open_collective`), optional README `Support PlayOS` section; validate YAML/syntax + record repo list; no license/code changes | all public repos | not started |
| S156-T4 | **Funding/accounting/transparency docs:** complete `funding.md` (ledger/reconciliation, platform fees, statements, refunds/chargebacks, change/disable, transition personal→company), `funding-ledger.csv` + quarterly transparency report template, legal index/accounts/ownership links; mark review status; ensure accounting process confirmed with T1 owner/accountant | `playos-foundation` | not started |
| S156-T5 | **Corporate sponsorship / fiscal host / brand (follows first donation link):** author `funding-sponsorship.md` + sponsor agreement template (company invoice/VAT details from S155, opt-in name/logo recognition, no endorsement/no license, term/removal, governing law), recognition rules (`brand.html`/`TRADEMARKS` opt-in/logo expiry-removal), fiscal host/non-profit options/donor deductibility (host name/fees/rules/budget link if chosen), commercial-license separation note, quarterly transparency process; update docs/legal index/links | `playos-foundation`, `playos-spec` docs | not started |
| S156-T6 | Close-out: Result with redacted evidence (chosen route, live platform URLs/handles, accountant/legal review status, platform onboarding test, ledger setup, no amounts/donor PII), spec/roadmap/SUMMARY status, memorymap STATUS/pin, root AGENTS note, commit/push each repo; list parked (perks/merch, crypto, payment integration, fiscal host/nonprofit if not chosen) | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Chosen funding route is recorded in `playos-foundation/docs/legal/funding.md` with the
   live platform link(s)/handle(s), recipient (company/personal/fiscal host), accountant/
   legal review status, fees/payout, bank/ledger location (no sensitive numbers), and the
   platform account is live/verified with 2FA/KYC completed (or fiscal-host application
   status recorded).
2. Approved funding policy covers what support funds, no-perks/no-equity/no-goods wording,
   no tax-deductible claim unless host/non-profit confirms in writing, refunds/
   chargebacks, donor privacy (platform handles PII), contacts (`hello@`, `privacy@`),
   and the company-vs-donation-vs-commercial-license distinction; sponsor agreement
   template (company invoice/VAT details from S155, opt-in recognition, no endorsement/
   license, term/removal, governing law) and ledger/quarterly transparency templates exist.
3. `https://playos.dev/support.html` (deployed or verified in local/static checks) renders
   a PlayOS-themed, accessible full page with live funding link(s), corporate sponsorship
   contact, policy/FAQ, no payment forms/scripts; footer/nav link present; `check-site.sh`,
   `check-public-auth.sh`, `check-web-tokens.sh`, links and web-verify/axe/Lighthouse/
   visual baselines pass; live HTTP 200/link check recorded if deployed.
4. Every public repo has a valid `.github/FUNDING.yml` using only T1-verified live values
   (omit `github:` if org Sponsors is not active), or a documented exception; YAML/syntax
   check passes; optional README Support sections link `support.html`; no license/code
   change.
5. Corporate sponsorship and fiscal-host/non-profit paths are documented with recognition
   rules/brand compliance, donor deductibility caveats, and separation from commercial
   license/OEM agreements; quarterly transparency reporting cadence/template exists.
6. A dedicated bank/payment account and ledger/reconciliation process is set up
   (owner-confirmed; no sensitive details in repo); platform onboarding/KYC/2FA done;
   no amounts/donor PII or credentials in repo/Result.
7. No runtime/OS/API/Store/cloud changes; existing tests/checkers pass; no secrets; spec
   Result/roadmap/SUMMARY and memorymap STATUS/pins/root AGENTS updated; `check-sprints.sh`
   and `mdbook build` pass.

---

## Test Strategy

- **Document/policy checks:** markdown links, legal index/README links, no secret/PII scan
  (`check-secrets.sh`/static scans), FUNDING.yml YAML syntax/schema check across repos.
- **Website checks:** `playos-foundation` `check-site.sh`, `check-public-auth.sh`,
  `check-web-tokens.sh`, `tools/web/links.py`, visual/axe/Lighthouse `web-verify`; local
  static/HTTP check of `support.html` and outbound platform links; live URL/HTTP 200 if
  deploy authorized.
- **Platform evidence (operator):** account verification/KYC/2FA status, live funding
  URL/button visible, optional small self-donation/refund test recorded without amounts/
  donor PII; ledger/bank setup confirmation.
- **Existing repo suites:** no runtime changes; run standard checks only where touched
  (README/FUNDING files).
- **Spec book:** `tools/check-sprints.sh`, `mdbook build`.
- **No QEMU/device/ROG Ally testing** — no OS image change.

---

## Risks

| Risk | Mitigation |
|---|---|
| Donations labelled tax-free/VAT-free incorrectly | Accountant confirmed treatment in T1; policy explicitly not tax advice/no deductibility unless host states it; separate ledger/receipts; get advice before accepting first payment |
| Personal vs company recipient mismatch/IP owner | T1 chooses route aligned with S155 entity/IP owner; fiscal host or company preferred post-incorporation; document transition/announcement |
| Perks/merch create VAT/consumer obligations | v1 explicitly no perks/goods/memberships; separate future sprint with tax review; policy states no goods/services |
| Platform ineligibility/KYC delay (GitHub Sponsors Stripe Connect/W-8BEN, Open Collective host) | Verify eligibility in T1 before committing; have company payment link/Liberapay fallback; don't publish placeholder links |
| Broken FUNDING.yml/Sponsor button | Only live T1-verified handles; omit `github:` until org Sponsors active; YAML syntax check; use `custom` support URL fallback |
| Sponsor recognition/brand misuse or implied endorsement | Opt-in written permission; brand rules; no endorsement; term/expiry/removal; sponsorship ≠ license |
| Open Collective/fiscal host fees/deductibility misunderstood | Document host name/fees/rules/deductibility in `funding.md`; read host agreement; accountant review; don't withdraw funds personally |
| Website/checker regressions | Full `FULL_PAGES`/sitemap/footer/links/visual/axe/Lighthouse updates after S150/S153; run web-verify; coordinate shared edits |
| Sensitive payment/bank/PII in git | Docs only store non-sensitive pointers; secret scan; no platform credentials/donor data in repo/Result |
| Donations become unsolicited advice/expectations | Clear policy on no perks/no influence/no roadmap promises; sponsorship separate agreement; transparency report keeps trust |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
