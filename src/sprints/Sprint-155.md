# Sprint 155 — Legal Entity, IP and Trademark Ownership, and Monetization Readiness

**Goal:** Stand up the legal and business spine behind PlayOS: incorporate a Cyprus limited
liability company, assign the code/brand/domains/accounts IP to it, file the PlayOS
trademark, make the entity the copyright/contracts/privacy controller across the license
stack and website, and document the Store/PlayOSUniverse monetization, tax/VAT, publisher
and commercial-license workflows — so the community project can legally earn money and sign
publishers/OEMs from a real entity. No runtime/OS behavior change.

**Primary outcome:** A registered Cyprus company owns the PlayOS code (via written IP
assignment), domains, accounts and trademark application(s); every repo's LICENSE/NOTICE/
CLA and `playos-spec/src/licensing.md` name the company + contributors; `playos.dev` terms,
privacy, brand, licenses and governance pages state the legal entity, controller, governing
law and trademark status; and `playos-foundation/docs/legal/` holds the reviewed entity,
IP/trademark register, accounts/ownership inventory, Store/publisher/VAT/commercial-license
runbooks (no payment code implementation). Operator/legal approval is required throughout.

**Status:** 🟡 Specified (2027-01-01) — implementation not started; implementation-ready.
Operator/legal-gated on S155-T1/T2 (company incorporation, bank/accountant/VAT advice,
IP assignment, trademark filing, legal review of terms/agreements). Document/site/CA
tasks depend on [S154](Sprint-154.md) (license/CLA files), [S153](Sprint-153.md)
(official contacts/mail DNS) and Lane R [S149](Sprint-149.md)/[S150](Sprint-150.md)
shared-page edits; company incorporation (T1) has a long lead time and can start
immediately in parallel.

**Sequencing:** Lane T, after S154 (license stack/CLA exists to be held by the company) and
S153 (official `playos.dev` addresses/security.txt); website legal-page edits wait for
S149/S150 to land. Touches `playos-foundation` (site legal pages + `docs/legal/`),
all 15 repos (LICENSE/NOTICE/CLA copyright holder updates after assignment),
`playos-spec` (this sprint, licensing contract update, Result),
`playos-memorymap` (STATUS/pins/recipe). No runtime code; no `versions.lock` bump except
license-text pin updates for committed repos. **Payment/checkout/payout implementation and
the eventual PlayOS Foundation incorporation are parked** (separate future sprints).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-*; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, [Sprint 154](Sprint-154.md) (license map/CLA/copyright policy),
[Sprint 153](Sprint-153.md) (official contacts/mail DNS), `playos-spec/src/licensing.md`
(once S154 writes it), `playos-foundation/site/{terms.html,privacy.html,brand.html,governance.html,licenses.html}`,
`playos-foundation/docs/` (governance/legal docs), `playos-spec/src/marketplace.md` §publisher/metadata,
`playos-cloud/docs/` (identity/store/publisher ops), `playos-memorymap/RECIPES/` (ops
recipes), and `playos-foundation/tools/{check_site.py,check-site.sh,web/links.py}`.

### State of the world (verified 2027-01-01)

- **No legal entity, IP assignment, trademark or tax registration exists in the project.**
  There is no company name/registration number/VAT number/registered address anywhere in
  the repos; `playos-foundation` is an open-source project identity, not a registered
  foundation. Copyright holder in LICENSE files is being decided in S154-T1 (default
  `PlayOS contributors` until T1 confirms an entity).
- **S154 (licensing) is specified/implementation-ready, not yet implemented**: root
  `LICENSE`/notices/CLA/DCO/SPDX, `playos-spec/src/licensing.md`, publisher license
  metadata and website `licenses.html`/terms/brand updates are S154 tasks. S155 builds on
  those files and updates the copyright holder/CLA/terms once the company exists.
- **S153 (official email/DNS) is specified/implementation-ready, not implemented**:
  official contacts (`hello@`, `support@`, `publishers@`, `privacy@`, `security@`, …) and
  `/.well-known/security.txt` come from S153; S155 legal pages use those addresses.
- **Website legal pages exist** (`privacy.html`, `terms.html`, `governance.html`,
  `brand.html`, `security.html`, S144/S149-era structure), but name no legal entity,
  registration number, registered address, VAT status, governing law or trademark
  registration; `terms.html` defers to per-repo licenses (S154 fixes); `privacy.html` names
  the project/GitHub for deletion requests. `check_site.py` enforces `FULL_PAGES`,
  footer-legal row, sitemap/links; visual/axe/Lighthouse baselines exist.
- **Monetization surfaces exist technically** (hosted Store at `store.playos.dev`,
  PlayOSUniverse identity/cloud saves, publisher console/channels, AGPL server code with
  planned commercial exception, donation/sponsorship absent) but **no payment, payout,
  commission, pricing, invoice, tax/VAT or refund implementation/terms exist**; no EU
  VAT/OSS registration; no merchant-of-record/agent decision. Store packages have
  publisher-chosen licenses/metadata (S154 adds manifest license field).
- **Accounts are owner-held personal/small-project accounts** (domains at GoDaddy — `playos.dev`
  plus defensive `playosfoundation.com` and `playosfoundation.org` registered 2027-01-02, both
  redirected to `playos.dev` —
  GitHub org `PlayOS-Foundation`, Hetzner VPS `2.31.11.15`, Cloudflare planned S153, AWS
  SES planned S151, Meta planned S152, Keycloak/VPS secrets and store signing key in
  `playos-refdistro/keys/`/identity env). No ownership transfer, 2FA/billing/ownership
  inventory or emergency-access runbook exists.
- **Legal/tax context:** owner resides in Cyprus (EU). Cyprus private limited company is
  the default vehicle; corporate tax/VAT/social insurance/annual accounts/audit advice
  must come from a Cyprus accountant/lawyer. EU digital sales/VAT OSS, consumer rights,
  GDPR controller/DPA and DSA/marketplace obligations require legal review. This sprint is
  project planning, **not legal or tax advice**.

### Gotchas that will cost hours

- **Don't invent entity details.** Legal name, registration number, registered address,
  VAT number, director/secretary, trademark application numbers and bank/payment details
  come only from S155-T1/T2 recorded evidence; if T1/T2 are not complete, stop at templates
  and record the blocker in the Result instead of putting placeholder/fake details on the
  live website. Never commit incorporation documents, tax IDs beyond what belongs on
  public legal pages, bank details or personal IDs; keep sensitive evidence outside git or
  in an operator vault with a redacted summary in docs.
- **IP assignment must be explicit and signed.** Code created before incorporation belongs
  to the author(s) personally; without a written assignment/licence the company does not
  own it. Assign existing authored code/brand/domain rights to the company, align
  CLA/DCO for future contributions (S154 policy), and remember existing MIT grants on
  files cannot be revoked — the company can own new versions/headers/brand/trademarks and
  the AGPL server copyright it receives by assignment.
- **Trademark ≠ copyright:** file the PlayOS word mark and logo (EUIPO and/or Cyprus) in
  relevant classes (e.g. 9 software/games, 35 online retail/marketplace services, 41
  entertainment/online games, 42 SaaS/software services — confirm with a trademark
  attorney); use ™ now, ® only after registration; update `TRADEMARKS.md`/`brand.html`
  with status (application number vs registered); trademark search before filing.
  Trademark filing/registration can take months — the sprint can close with a filed
  application recorded and registration marked parked, or wait for registration if the
  owner prefers.
- **VAT/OSS and marketplace tax is not trivial:** selling games/subscriptions directly as
  merchant of record has EU VAT/OSS obligations (digital services, consumer country
  rates, invoices, refunds, chargebacks); acting as an agent for publishers changes
  invoicing/reporting and requires publisher agreements; get Cyprus accountant/legal
  advice before charging money, and document the chosen model (merchant vs agent) and
  parked implementation. Do not state tax advice as fact from an AI.
- **Privacy/GDPR:** once a company is the controller, `privacy.html` must name the legal
  entity/contact, lawful bases, processors/sub-processors (Hetzner, GitHub, Cloudflare,
  AWS SES, Meta, mail provider), retention, and a working deletion/privacy contact
  (`privacy@playos.dev` from S153); update the controller in docs/contracts; no personal
  address if a registered office/legal contact is used (get owner approval for what is
  public).
- **Website legal pages are shared/checked:** S149/S150 (and S153) may modify
  `terms.html`/`brand.html`/footer; coordinate/rebase before editing. `check_site.py`
  enforces `FULL_PAGES`, footer links, sitemap, JSON-LD; axe/Lighthouse/visual baselines
  must stay green; adding new legal pages/sections requires `FULL_PAGES`/sitemap/check
  updates. Do not silently break footer legal links.
- **Do not turn on money/payment code in this sprint.** Store checkout/payouts,
  subscriptions, invoicing, tax engines, refunds and KYC/integration are a separate future
  sprint; S155 is entity/IP/contract/tax/ops documentation and legal pages only. It is
  fine for docs to define pricing/commission decisions and parked implementation steps.
- **API/legal names appear in multiple places:** company name/copyright holder in all
  repo LICENSE/NOTICE/README/CLA/licensing.md, website terms/privacy/legal pages,
  OpenAPI/operator docs as appropriate, and memorymap; use one consistent exact legal
  name and record it once in the legal register, then update all references in the same
  coordinated pass. Avoid partial updates that create contradictory copyright holders.
- **Personal accounts/domains:** never put passwords/2FA/recovery codes/private keys in
  git; inventory only ownership/2FA/billing/transfer status and where the secret lives.
  Move billing to the company where providers support it; keep break-glass access with
  the owner.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 155 — Legal Entity, IP and Trademark Ownership, and Monetization Readiness.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-155.md — the complete,
agent-ready spec. Also read Sprint-154.md (license stack/CLA), Sprint-153.md (contacts),
playos-spec/src/licensing.md (once S154 exists), foundation legal pages/checkers, and the
repo LICENSE/NOTICE/CLA files.

WORK ISOLATED: edit playos-foundation docs/site legal pages, the spec licensing/legal
contract, repo copyright-holder lines/CLA, and memorymap status/pins. Operator/legal tasks
(company incorporation, bank/accountant/VAT advice, IP assignment, trademark filing, legal
review, payment provider accounts) are human-owned: do NOT invent company details/tax IDs,
do not file trademarks, do not sign contracts, and do not switch payment providers. If
T1/T2 evidence (legal name, registration, IP assignment, trademark filing, approved legal
texts) is not recorded, produce templates/drafts and stop with the blocker in the Result.

DELIVERABLE: a registered-entity legal register and runbooks under
playos-foundation/docs/legal/ (entity/governance, IP/trademark, accounts/ownership
inventory, Store/publisher/VAT/monetization, commercial license exception, foundation-later
path), consistent copyright holder across LICENSE/NOTICE/CLA/licensing.md, updated
terms/privacy/brand/licenses/governance pages naming the entity/controller/governing
law/trademark, and reviewed contract/tax/ops checklists. No runtime code, no payment
implementation.

FIRST ACTIONS: cd /home/nikmes/playos && for d in playos-*; do git -C "$d" status -sb &&
git -C "$d" log --oneline -3; done, then read the files above. Commit per repo with
`subsystem: imperative summary`; run check-site/web-verify/tests and spec
tools/check-sprints.sh + mdbook build at close-out. Record legal evidence as redacted
summaries with pointers, never sensitive documents/secrets.
```

---

## Decisions locked

1. **Vehicle: a Cyprus private limited company** (working name `PlayOS Ltd` or
   `PlayOS Technologies Ltd` — exact available name chosen by the owner/accountant in T1)
   is the legal entity that owns the IP, domains, accounts, trademarks and contracts. A
   company limited by guarantee/foundation is **not** formed now; `playos-foundation`
   stays the community project identity until a later, deliberate foundation-transfer
   step (documented with triggers in T7).
2. **The company becomes the copyright holder for PlayOS work via signed IP assignment**
   (owner/founders assign pre-incorporation code, brand assets, domains and accounts to
   the company; future contributions follow the S154 DCO/CLA). Existing third-party
   licenses and already-granted MIT files are respected; repo LICENSE/NOTICE/CLA/
   `licensing.md` copyright lines become `<Company legal name> and contributors` after
   assignment, using one exact legal name recorded in the legal register.
3. **Trademark:** file the PlayOS word mark and the play-button/wordmark logo with EUIPO
   (and/or Cyprus) in the classes advised by a trademark attorney (expected 9/35/41/42);
   record application numbers/status in `TRADEMARKS.md` and `brand.html`; ™ until
   registered, ® only after registration; brand permission rules stay separate from
   copyright licenses. Registration completion may be parked after filing.
4. **Business model documented, implementation parked:** S155 records the chosen Store
   commission/payout and PlayOSUniverse subscription model (merchant of record vs agent),
   pricing/commission/refund/consumer-rights/tax treatment (VAT/OSS, invoices, payout
   timing), publisher agreement/Store terms, and payment-provider KYC requirements. No
   checkout/payout/subscription billing code is written here; a follow-up sprint implements
   the chosen model.
5. **Legal documents are templates pending human/legal review.** Terms of service,
   privacy policy, publisher agreement, CLA, IP assignment, commercial license order form
   and acceptable-use/refund terms are drafted/tracked in `playos-foundation/docs/legal/`
   and marked `reviewed-by` only when the owner confirms lawyer review; the website shows
   only approved text. Governing law/jurisdiction = Cyprus (subject to legal review),
   consumer rights/EU rules preserved, support/privacy/security contacts from S153.
6. **Monetization streams are documented, not launched:** PlayOS Store commission/paid
   games & publisher services; PlayOSUniverse cloud/subscription tier (if chosen);
   commercial AGPL exception for OEMs/partners (order form + contact); certification/
   featured placement; hardware/OEM licensing; sponsorship/donations (optional, parked).
   The owner approves pricing/commission numbers; docs mark them pending until approved.
7. **Accounts/ownership inventory:** domains, GitHub org, Cloudflare, AWS SES, Meta,
   Hetzner VPS, Keycloak/admin, store signing keys, backups/restic password and email
   providers are inventoried with owner, billing, 2FA/recovery and planned transfer to the
   company; **no secrets/credentials in repo** (where stored only); break-glass remains
   with the owner. Email/security contacts remain functional (`hello@`, `support@`,
   `privacy@`, `security@`, `publishers@`, `dmarc@` from S153).
8. **No runtime/OS/ABI/code behavior change;** all repos get license/CLA/copyright text
   commits only (plus docs/site); `versions.lock` pins bump for consumed repos at
   close-out; no `playos-refdistro` image rebuild required beyond text pins unless license
   files are later packaged into the image/SDK.
9. **Not legal/tax advice:** implementation follows operator-approved legal/accountant
   input; the Result records what was reviewed and what remains pending/advised, without
   presenting generated text as legal advice or as a filing/registration proof.

---

## Design

### Legal register and docs (`playos-foundation/docs/legal/`)

Suggested files (all markdown, no sensitive documents/secrets):

- `README.md` — legal register index: entity status, document owners, review status,
  public-contact mapping.
- `entity.md` — Cyprus company name, registration number, registered office, directors/
  secretary (public portions), tax/VAT numbers (public portions only), accountant/auditor
  and lawyer contacts (roles, not personal data), governing law, bank/payment provider
  status; incorporation evidence references kept out of git/redacted.
- `ip-and-trademarks.md` — IP assignment status (founder → company), CLA/DCO policy,
  domain/account ownership, trademark filings (word/logo, EUIPO/Cyprus numbers, classes,
  status, renewal), brand permission summary; links to `TRADEMARKS.md`.
- `accounts-ownership.md` — inventory table: service, purpose, current owner/billing,
  2FA/recovery holder, transfer plan, secret location (name only, e.g. "owner vault"),
  break-glass; domains (GoDaddy: `playos.dev`, `playosfoundation.com`,
  `playosfoundation.org` — the latter two redirect to `playos.dev`, noting `playos.org` is
  held by an unrelated registrant), GitHub org, Cloudflare, AWS SES (eu-central-1), Meta
  Business/Pages/IG, Hetzner VPS/backups/restic, Keycloak/admin, store signing key, email
  provider (S153), payment provider (when chosen).
- `store-payouts.md` — merchant-of-record vs agent decision, commission/payout model,
  pricing, refunds/chargebacks, consumer rights, VAT/OSS/invoice treatment, payment
  provider KYC/onboarding checklist, publisher payout flow; parked code implementation
  pointers.
- `publisher-agreement.md` / `store-terms.md` — reviewed templates/notes for paid and
  free listings, content license, takedown/notice-and-action (DSA/consumer law review),
  tax reporting, payout terms, prohibited content; link from `publishers.html`/`terms.html`.
- `commercial-license.md` — AGPL commercial exception tiers/order form/quote terms for
  OEM/partners, contact (`hello@`/`publishers@`), approval path; link from `licenses.html`.
- `foundation-later.md` — when/how to form a non-profit/Foundation (triggers: grants,
  multi-steward governance, donations, community ownership) and how to transfer
  trademark/IP/CLAs by assignment/licence; explicitly not now.
- `privacy-gdpr.md` — controller entity/contact, lawful bases, processors/sub-processors
  list, retention, deletion/export request process, EU representative/DPO assessment notes
  (lawyer-reviewed), data-processing agreement checklist for vendors.

### Brand/trademark enforcement and OEM/Store agreements

`ip-and-trademarks.md` and the brand/terms pages record how the marks are enforced and
what requires an agreement (cross-linked to S157 device certification and S154 licensing):
- **Free install, no agreement:** users may install/build PlayOS on a personal ROG Ally,
  handheld or custom PC for free, with no account/agreement/charge (donations/paid cloud
  optional, never gating free install).
- **Unofficial distribution without agreement:** MIT/AGPL code allows redistributing or
  preinstalling PlayOS on hardware without a PlayOS agreement if the distributor keeps
  PlayOS/third-party notices, satisfies GPL/LGPL/Buildroot source offers, removes/rebrands
  PlayOS name/logo/boot marks, makes no “official/Verified/Certified/endorsed” claims, and
  does not use the official Store/PlayOSUniverse services or PlayOS production signing
  keys.
- **Agreement required (templates/register here):** trademark/brand license for PlayOS
  logo/name official marketing and `PlayOS on <device>` claims; OEM certification/partner
  agreement for PlayOS Certified/Verified marks, production signing/Secure Boot keys,
  support/SLA/compliance claims; official Store/PlayOSUniverse preload/cloud agreement
  (accounts, catalog/entitlements, data/tax terms); commercial AGPL exception for a closed
  hosted fork of the server code. ASUS/ROG example: ASUS can publish compatibility/profiles
  or ship an unmodified community image without an agreement under the no-marks/
  no-official-services rules, but “PlayOS Certified on ROG”, PlayOS branding, official
  Store/cloud, PlayOS signing and official support require these agreements.
- Record trademark ownership/filing status, escalation/misuse/takedown process, permitted
  nominative use, and that trademark rights need registration/licensing to be enforceable
  (legal review T2; no agreement text is binding without owner/legal review).

### Website legal page updates (`playos-foundation/site/`)

- `terms.html`: controller/entity legal name, registered address/registration/VAT where
  appropriate, governing law (Cyprus), consumer-rights statement, links to Store/publisher
  terms and licenses; remove stale "license that ships with each repository" wording
  (S154 may already fix; coordinate).
- `privacy.html`: controller legal entity, privacy contact `privacy@playos.dev`, processors/
  sub-processors list, retention/deletion process, effective date; keep GitHub alternative
  where appropriate.
- `brand.html`: legal entity ownership + trademark status (`™`/`®` when registered), usage
  permission contact, link `TRADEMARKS.md`.
- `governance.html`: entity/roles/decision-making summary, links to legal register,
  contributing/CLA/DCO, trademark/IP policy; foundation-later note if public.
- `licenses.html` (S154): PlayOS licenses + company copyright holder + commercial
  exception contact.
- Update `check_site.py`/links/sitemap/visual baselines/axe/Lighthouse as needed; wait for
  S149/S150/S153 shared-page edits.

### Repo copyright/CLA updates (after T2 assignment)

For every repo: update LICENSE/NOTICE copyright line (`Copyright (c) 2027 <Company> and
contributors` or the operator-approved form), README license section, `playos-spec/src/licensing.md`
copyright-holder section, CLA text (`CLA.md`) pointing to the company, `TRADEMARKS.md`;
keep third-party notices unchanged; add a CI/check assertion that the copyright holder
string matches the legal register (or a checked constant). Commit per repo; bump
`versions.lock` pins at close-out. If the company details are not yet available, do not
guess — leave the S154 default and record T1/T2 as blocker.

### Store/payout and tax readiness (T6)

No payment code. Produce:

- Decision record for Store commission/payout and subscription model (merchant vs agent),
  pricing examples with VAT treatment notes from the accountant, invoice/credit-note and
  refund/chargeback process, payout schedule/thresholds, publisher onboarding/KYC fields.
- Payment-provider requirements checklist (Stripe/alternatives): company registration,
  bank account, directors/beneficial owners, website terms/privacy/refund pages, tax
  details, forbidden-business restrictions; parked integration sprint handoff.
- Publisher agreement/Store terms review checklist (lawyer-reviewed), DSA/consumer-law
  obligations (trader status, notice-and-action, complaints), records of processing/DPA
  checklist, breach/incident contact, data retention.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-foundation` | `docs/legal/` register + templates (entity, IP/trademark, accounts, Store/payouts/VAT, publisher agreements, commercial license, foundation-later, privacy/GDPR), `TRADEMARKS.md` updates; `site/{terms,privacy,brand,governance,licenses,publishers}.html` entity/controller/trademark/governing-law updates; checker/sitemap/visual updates; legal links |
| all 15 repos (license text pass) | Copyright-holder lines in `LICENSE`/`NOTICE`/README/CLA (per S154 layout) and `playos-spec/src/licensing.md` updated to `<Company> and contributors` after T2 IP assignment; consistency check; `versions.lock` pins at close-out |
| `playos-spec` | This sprint, `licensing.md` entity holder update, Result, roadmap + SUMMARY status (S155), Lane T updates |
| `playos-memorymap` | `STATUS.md` row S155 + pin; recipe/notes for legal/account ownership if useful |
| `playos-cloud`/`playos-marketplace` | docs/contracts links only if needed (AGPL commercial exception/publisher terms pointers); no runtime code |

**No runtime behavior change:** no `playos-init`/compositor/shell/runtime/platform-api/
tools/samples/refdistro code changes beyond LICENSE/NOTICE/CLA/README text; no Store/
cloud API behavior; no payment code.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S155-T1 | **Operator/legal:** incorporate a Cyprus private limited company (name availability, registered office, director/secretary, bank account, accountant/auditor); obtain tax/VAT/OSS and social-insurance advice; record exact legal name, registration number, public registered address, VAT status, accountant/lawyer contacts; approve company as copyright holder/trademark owner | operator (Cyprus company/accountant/lawyer) | not started |
| S155-T2 | **Operator/legal:** sign IP assignment (founders/existing contributors → company for code, brand assets, domains), transfer/assign domain/accounts ownership plan, file PlayOS word + logo trademarks (EUIPO and/or Cyprus; attorney-advised classes), obtain legal review of terms/privacy/publisher/CLA/commercial-license templates; record redacted evidence and review status | operator (lawyer/trademark attorney) | not started |
| S155-T3 | Create `playos-foundation/docs/legal/` register and runbooks: `README`, `entity`, `ip-and-trademarks`, `accounts-ownership`, `store-payouts`, `publisher-agreement`/`store-terms`, `commercial-license`, `foundation-later`, `privacy-gdpr`; include the free-install/no-agreement vs agreement boundary and trademark enforcement/OEM/Store/signing agreement plan; no secrets/sensitive docs; add `TRADEMARKS.md`/brand register entries when filings exist | `playos-foundation` | not started |
| S155-T4 | After T1/T2: update copyright holder across all repos' `LICENSE`/`NOTICE`/README/`CLA.md`/`playos-spec/src/licensing.md` to `<Company> and contributors`; add consistency check; update `versions.lock` pins at close-out (coordinate S154 layout; keep MIT grants/third-party notices intact) | all repos, `playos-spec` | not started |
| S155-T5 | Website legal pages: update `terms.html` (entity, registered details where public, Cyprus governing law, consumer rights, Store/publisher terms links), `privacy.html` (controller entity, privacy contact, processors, retention/deletion), `brand.html` (ownership/trademark status/contact), `governance.html` (entity/roles/legal register links), `licenses.html`/`publishers.html` links; update `check_site.py`/sitemap/links/visual baselines; run site/auth/token/web-verify checks (after S149/S150/S153 edits; approved legal text only) | `playos-foundation` | not started |
| S155-T6 | Store/PlayOSUniverse monetization and tax readiness docs: commission/payout and subscription model decision record (merchant vs agent), pricing/VAT/OSS/invoice/refund/chargeback/consumer-rights notes (accountant-reviewed), publisher onboarding/KYC fields, payment-provider checklist, DPA/records-of-processing/retention checklist; park payment code implementation with handoff list | `playos-foundation`, `playos-cloud` docs | not started |
| S155-T7 | Commercial license/foundation/accounts docs: AGPL commercial exception order form/process + pricing approval, OEM/partner licensing playbook, sponsorship/donations note (parked), foundation-later transfer triggers/path, accounts ownership/2FA/transfer inventory; update memorymap recipe/status pointers as needed | `playos-foundation`, `playos-memorymap` | not started |
| S155-T8 | Close-out: Result with redacted evidence (company reg/VAT, IP assignment, trademark filings, legal review status, links to docs), spec/roadmap/SUMMARY status, memorymap STATUS/pin, root AGENTS note, commit/push each repo; list parked (trademark registration completion, payment code, foundation formation) | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Cyprus legal entity exists and is recorded (exact legal name, registration number,
   registered office public portion, VAT/tax status, accountant/lawyer roles) in
   `playos-foundation/docs/legal/entity.md`; no sensitive documents or secrets in git.
2. Signed IP assignment (founders/existing contributors → company) and domain/brand/account
   ownership transfer plan are recorded in `ip-and-trademarks.md`/`accounts-ownership.md`;
   trademark applications for PlayOS word + logo are filed and recorded (application
   numbers/classes/status; registration completion explicitly parked if pending) in
   `TRADEMARKS.md`/`brand.html`.
3. `playos-spec/src/licensing.md` and every repo's `LICENSE`/`NOTICE`/README/CLA name the
   company as copyright holder with contributors consistently, with a CI/check assertion;
   existing MIT grants and third-party notices are preserved; `versions.lock` pins updated.
4. `playos.dev` legal pages reflect the entity: `terms.html` (entity, public registration
   details, Cyprus governing law, consumer rights, Store/publisher terms links),
   `privacy.html` (controller entity, `privacy@playos.dev`, processors, retention/deletion),
   `brand.html` (ownership, ™/® status, permission contact), `governance.html` (entity/
   roles/legal register links), `licenses.html` (copyright holder/commercial exception
   contact); publish/link the free-install vs agreement boundary (unofficial redistribution
   under MIT/AGPL with notices/no marks/no official services; agreements for PlayOS
   logo/name, Verified/Certified, official Store/cloud, PlayOS signing, official support);
   approved legal text only; `check-site.sh`, `check-web-tokens.sh`, links and
   web-verify/visual/axe/Lighthouse pass; pages live if deploy authorized.
5. `docs/legal/` contains reviewed entity/IP/trademark/accounts/Store-payouts-VAT/publisher
   agreement/commercial-license/foundation-later/privacy-GDPR runbooks; every document
   records its review status (draft vs lawyer-reviewed) and owner contact; no generated
   text is presented as legal/tax advice or filing proof.
6. Store/subscription monetization and tax readiness is documented: merchant-vs-agent
   decision, commission/pricing (owner-approved or marked pending), VAT/OSS/invoice/refund/
   chargeback/consumer-rights checklist, publisher onboarding/KYC, payment-provider
   requirements, DPA/records-of-processing checklist; payment/checkout implementation is
   explicitly parked with a handoff list.
7. Commercial AGPL exception and OEM/partner licensing order form/process (with pricing
   approval) and the Foundation-later path are documented; accounts/ownership inventory
   lists every critical service with owner/2FA/billing/transfer/secret-location (no
   secrets).
8. No runtime/OS/API behavior change; existing tests/checkers pass; no secrets/personal
   IDs committed; spec Result/roadmap/SUMMARY and memorymap STATUS/pins/root AGENTS updated;
   `check-sprints.sh` and `mdbook build` pass.

---

## Test Strategy

- **Document/legal consistency checks:** license copyright-holder string check across all
  repos; `licensing.md`/`TRADEMARKS.md`/`docs/legal` links; no secret/ID scanning
  (`check-secrets.sh`, static scans); markdown link checks.
- **Website checks:** `playos-foundation` `check-site.sh`, `check-public-auth.sh`,
  `check-web-tokens.sh`, `tools/web/links.py`, axe/Lighthouse/visual baselines and
  `web-verify`; live page checks once deployed (operator-authorized).
- **Existing repo suites:** unchanged code paths still pass (`go test`, `ctest` where
  touched, SDK tests/checker; no runtime code changed).
- **Spec book:** `tools/check-sprints.sh`, `mdbook build`.
- **Operator evidence:** redacted incorporation/VAT/IP-assignment/trademark-filing/legal-
  review records referenced in the Result (kept out of git; IDs shared only as approved).
- **No QEMU/device/ROG Ally testing** — no OS image change.

---

## Risks

| Risk | Mitigation |
|---|---|
| Legal/tax decisions wrong or incomplete | T1/T2 accountant/lawyer review; mark drafts vs reviewed; no AI text presented as legal/tax advice; regulations (EU VAT/OSS, DSA, consumer rights, GDPR) reviewed before charging money |
| Company name unavailable or fees/obligations unexpected | Accountant checks name availability/incorporation requirements; document annual filings/audit/office costs before committing |
| IP assignment incomplete (code created pre-company/contributors) | Written assignment from all authors; CLA/DCO for future; list assigned repos/assets/domains explicitly; preserve third-party/MIT grants |
| Trademark refused/opposed or conflicts | Attorney search before filing; file word+logo; record application status; ™ only until registered; budget for response/refiling |
| Website legal text wrong or exposes personal info | Use company registered office/approved contacts; legal review before publish; no personal IDs; coordinate S149/S150/S153 page edits; keep check-site/web-verify green |
| VAT/tax/payment complexity for Store/payouts | Document merchant-vs-agent choice with accountant; park payment code until model/terms ready; payment provider KYC checklist; do not launch paid features prematurely |
| Secrets/personal data in repo/Result | Redacted summaries only; secret locations named not copied; static secret scans; owner vault for evidence |
| Partial copyright-holder updates create conflict | One exact legal name recorded once; coordinated cross-repo pass; CI consistency check; update `versions.lock` at close-out |
| Foundation/community expectations | `foundation-later.md` explains current Ltd ownership and future transfer path; governance page states it clearly; no false nonprofit/foundation claims |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
