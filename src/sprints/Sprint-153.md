# Sprint 153 — Official playos.dev Email Addresses, Mail DNS and Website Contacts

**Goal:** Give PlayOS real, working official addresses on `playos.dev` on top of the Sprint
151 SES sending path: Cloudflare Email Routing forwards `hello@`, `support@`, `publishers@`,
`press@`, `privacy@`, `security@`, `abuse@`, `postmaster@` and `dmarc@` to an
operator-controlled inbox, the operator can reply as `hello@`/`support@` through SES SMTP
("Send mail as"), `playos.dev` DNS is cleanly managed on Cloudflare with all existing site,
VPS and SES records preserved, and the website publishes the official contacts plus
`/.well-known/security.txt` — no OS/image/ABI change.

**Primary outcome:** Inbound mail to every official address arrives in the owner inbox via
Cloudflare Email Routing; outbound replies sent as `hello@playos.dev` and
`support@playos.dev` through SES SMTP pass SPF/DKIM/DMARC authentication and work from the
owner's mail client; `identity/scripts/check-mail-dns.sh` passes against live `playos.dev`
DNS (and fails on broken records); `playos.dev` footer/trust pages and
`https://playos.dev/.well-known/security.txt` list the official addresses; existing
`auth.playos.dev`/`store.playos.dev`/GitHub Pages endpoints and S151 Keycloak mail still
work after the DNS move.

**Status:** 🟡 Specified (2027-01-01) — implementation not started; implementation-ready.
Operator-gated on the owner's Cloudflare account/nameserver change, destination inbox
verification, SES SMTP send-as verification and the DNS work in S153-T1.

**Sequencing:** Builds on [Sprint 151](Sprint-151.md) (Amazon SES domain verification, DKIM,
`mail.playos.dev` MAIL FROM, DMARC, Keycloak sending) — do S151 first or at least have SES
domain/DKIM records live before moving DNS. Reuses the website trust/footer pages from
[Sprint 141](Sprint-141.md)/[Sprint 144](Sprint-144.md) and security page from S144; wait
for Lane R [S149](Sprint-149.md)/[Sprint-150](Sprint-150.md) (and any in-flight
`playos-foundation` edits) to land before touching shared site pages/footer/checkers.
Parallel-safe with [Sprint 152](Sprint-152.md) once Lane R settles (S152 adds `social/` and
`tools/social/`). Touches `playos-cloud` (DNS/mail check script + docs), `playos-foundation`
(site contacts + `security.txt` + checker/link updates), `playos-spec`,
`playos-memorymap`; no `playos-refdistro`/`playos-init`/`playos-runtime`/
`playos-platform-api`/`playos-marketplace` code change and no `versions.lock` bump.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-cloud playos-foundation playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [Sprint 151](Sprint-151.md) (SES domain/DKIM/MAIL FROM/DMARC
contract), this sprint, `playos-cloud/docs/security-hardening.md`,
`playos-cloud/docs/identity-vps-deploy.md`, `playos-cloud/identity/scripts/{lib.sh,apply-secrets.sh,security-audit.sh}`,
`playos-foundation/AGENTS.md`, `playos-foundation/site/{privacy.html,terms.html,governance.html,security.html,publishers.html,index.html}`,
`playos-foundation/tools/{check_site.py,check-site.sh,web/links.py}`, and
`playos-foundation/.github/workflows/{deploy.yml,web-verify.yml}`.

### State of the world (verified 2027-01-01)

- **Domain:** `playos.dev` DNS is at GoDaddy. Public endpoints today: `playos.dev` (GitHub
  Pages via `playos-foundation/site/`), `auth.playos.dev` and `store.playos.dev` (A →
  `2.31.11.15`, Caddy on the Hetzner VPS). Sprint 151 adds SES domain verification (three
  DKIM CNAMEs `*._domainkey.playos.dev`, optional custom MAIL FROM `mail.playos.dev` with
  MX+TXT SPF, `_dmarc.playos.dev` TXT). **No apex MX exists yet and no mailbox exists**; no
  official email addresses are published on the site (security page points to GitHub
  security advisories).
- **No mail-routing provider exists yet:** no Cloudflare account/zone access is recorded in
  the repo; the operator will create/authorize it in S153-T1. The repo must never store
  Cloudflare API tokens or mailbox passwords.
- **Website contact surfaces today:** `site/privacy.html` says account/cloud questions go
  through the GitHub organization; `.footer-legal` on all 13 pages links Privacy/Terms/
  Governance/Brand/Security and is asserted by `tools/check_site.py`; `sitemap.xml` lists
  10 URLs; `tools/web/links.py` checks external links; `web-verify.yml` runs site/auth/
  token/font/media checks, Playwright/axe/Lighthouse; `deploy.yml` publishes `site/` to
  GitHub Pages after `check-public-auth`, `check-web-tokens`, `gen-site-data.py --all`,
  `check-site.sh`. There is no `.well-known/` directory.
- **S151 (Amazon SES) gives outbound only:** SMTP `email-smtp.eu-central-1.amazonaws.com:587`,
  `SMTP_FROM=PlayOS <no-reply@playos.dev>`, Keycloak verification/reset. It has no inbox.
  A dedicated SES SMTP user (same SES account) can be used for the operator's "Send mail
  as" client; do not reuse Keycloak's secret in a client if a separate SMTP user is easy
  to create.
- **S152 (social) may touch `playos-foundation`** (`social/`, `tools/social/`,
  `site/social/`, `docs/social.md`) and `web-verify.yml`; coordinate shared-file edits.

### Gotchas that will cost hours

- **Do not move nameservers before exporting every DNS record.** `playos.dev` has GitHub
  Pages records (apex A/AAAA or ALIAS/CNAME, `www`), VPS records (`auth`, `store` → A
  `2.31.11.15`), S151 SES DKIM CNAMEs, `mail.playos.dev` MAIL FROM MX/TXT, DMARC, and any
  verification TXT records. Export the GoDaddy zone first, verify every record in Cloudflare
  DNS (proxied status off for non-HTTP/mail records), and keep the GoDaddy zone intact as
  rollback until the new setup has been verified. A missing `auth`/`store` record breaks
  sign-in and Store; a proxied mail/DKIM/TXT record breaks mail.
- **Cloudflare proxying:** set `mail.playos.dev`/DKIM/MX/TXT records **DNS only** (cloud off,
  no orange cloud). Do not proxy `auth.playos.dev`/`store.playos.dev` (TLS is terminated by
  Caddy with its own certificates); keep them DNS-only pointing at the VPS. Apex/`www`
  GitHub Pages records can stay as they resolve today (verify after the move).
- **Only one SPF TXT record per name.** Apex may need `v=spf1 include:amazonses.com ...`
  (plus whatever Cloudflare Email Routing setup requires if it adds an include — copy the
  provider's exact required record and merge, never add a second SPF record).
  SES custom MAIL FROM uses SPF on `mail.playos.dev`, not apex. Cloudflare Email Routing
  use MX records (`route1.mx.cloudflare.net` ... as shown by setup) on the apex; this
  **does not conflict** with SES's `mail.playos.dev` MAIL FROM MX. Verify with the check
  script.
- **Don't break S151/TLS/GitHub Pages during the NS cutover:** after changing nameservers at
  GoDaddy, wait for propagation and verify `https://playos.dev`, `https://auth.playos.dev`,
  `https://store.playos.dev`, SES DKIM records and `/api/v1/healthz` style probes; if the
  cutover goes wrong, restore the GoDaddy nameservers (zone kept untouched).
- **SES sandbox/production applies to Send-as too:** the SES SMTP user must be in a
  production-approved SES account or only send to verified addresses; DKIM must pass for
  `playos.dev`; `Reply-To`/From must be `@playos.dev` verified identity.
- **Gmail "Send mail as" with SES SMTP needs the verification email delivered**: it is sent
  to `hello@playos.dev`; ensure the Cloudflare routing rule exists *before* adding the
  send-as address, and verify the ESP/SMTP username/password entry uses the SES SMTP
  endpoint and port 587/TLS (app password field = SES SMTP password, not the IAM secret).
  `hello@`/`support@` must be verified individually; a code is sent per address.
- **No catch-all, no secrets:** explicit routing rules only (avoids spam/backscatter); never
  commit Cloudflare API tokens, mailbox passwords, or SES SMTP credentials; logs/Results
  show addresses and counts only.
- **Cloudflare Email Routing forwarding can affect DMARC alignment for forwarded mail:** it
  is inbound-only; it does not replace SES for outbound. Keep `no-reply@playos.dev`
  transactional mail on SES.
- **`mailto:` links and `security.txt`:** update `check_site.py`/links checker so they
  validate `mailto:` expectations (or explicitly allow them as is done for external links);
  `security.txt` is a static file under `site/.well-known/` — ensure GitHub Pages serves it
  (`curl -I https://playos.dev/.well-known/security.txt` → 200) and `.nojekyll`/dot-directory
  behavior is verified (GitHub Pages does publish `.well-known/`; verify, don't assume).
- **Visual baselines:** adding a footer contact link changes desktop/mobile screenshots —
  update the S148 visual baselines intentionally and rerun `web-verify`; do not mask diff.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 153 — Official playos.dev Email Addresses, Mail DNS and Website Contacts.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-153.md — the complete,
agent-ready spec. Also read Sprint-151.md (SES domain/DKIM/MAIL FROM/DMARC contract),
playos-cloud/docs/security-hardening.md and identity-vps-deploy.md,
playos-foundation/AGENTS.md, the site trust/footer pages, tools/check_site.py,
tools/check-site.sh, tools/web/links.py, and the deploy/web-verify workflows.

WORK ISOLATED: implement in playos-cloud (check-mail-dns.sh + docs), playos-foundation
(official contacts + .well-known/security.txt + checker/link updates), playos-spec and
playos-memorymap at close-out. Operator tasks (Cloudflare account/nameservers/routing,
Gmail Send-as via SES, destination inbox verification) are human-owned: do not change
nameservers, DNS, Cloudflare or SES credentials yourself unless the owner explicitly
authorizes it for a verification step; never print or store secrets/tokens.

DELIVERABLE: live Cloudflare Email Routing for the official address matrix with SES
send-as replies passing SPF/DKIM/DMARC; a committed check-mail-dns.sh script that passes on
live DNS and fails on seeded/broken records; official addresses published on the website
plus /.well-known/security.txt; updated docs and memory map evidence. See Acceptance
Criteria.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-cloud status -sb && git -C
playos-foundation status -sb, then read the files above. Commit per task. Run `bash -n`
for new scripts, `go test` not needed for docs-only changes, `bash tools/check-site.sh`
and `bash tools/check-web-tokens.sh` in playos-foundation, and `tools/check-sprints.sh`
plus `mdbook build` in playos-spec at close-out. Stop at the operator DNS/routing steps if
Cloudflare/SES credentials are not available and record the blocker in the Result.
```

---

## Decisions locked

1. **Primary address solution v1: Cloudflare Email Routing (inbound forwarding) + Amazon
   SES (outbound/Send-as).** Cloudflare provides free unlimited explicit aliases and
   forwarding to an operator-controlled destination inbox; SES (S151) stays the outbound
   SMTP for automated mail and for the owner's "Send mail as" replies (`hello@`,
   `support@`). A real mailbox provider (Zoho Mail Lite/Fastmail/Migadu) is the documented
   **parked** upgrade path if genuine mailbox storage/webmail becomes required; no paid
   mailbox is purchased in this sprint.
2. **Authoritative DNS moves to Cloudflare** (free plan) after a complete GoDaddy zone
   inventory is exported and verified; records are recreated exactly (GitHub Pages
   apex/`www`, `auth`/`store` A→VPS, S151 SES DKIM CNAMEs, `mail.playos.dev` MX/TXT, DMARC,
   any verification TXT). Cloudflare proxying is **off** for mail/DKIM/MX/TXT and for
   `auth`/`store` (Caddy TLS); GoDaddy zone remains as rollback until cutover is verified.
   Nameserver change is an operator step (S153-T1) with the agent verifying DNS after.
3. **Official address matrix (explicit routing rules only; no catch-all):**
   - `hello@playos.dev` — primary contact / human replies (send-as enabled).
   - `support@playos.dev` — Store, account and device support (send-as enabled).
   - `publishers@playos.dev` — publisher onboarding/console questions.
   - `press@playos.dev` — press/media.
   - `privacy@playos.dev` — privacy/data requests.
   - `security@playos.dev` — vulnerability reports alongside GitHub advisories.
   - `abuse@playos.dev`, `postmaster@playos.dev` — RFC 2142 domain contacts.
   - `dmarc@playos.dev` — DMARC aggregate report destination (`rua=mailto:dmarc@playos.dev`).
   - `no-reply@playos.dev` — automated SES sender only (not routed; replies are
     unmonitored and rejected/not forwarded).
   All routed addresses forward to one operator-controlled destination inbox verified in
   Cloudflare; no mailbox passwords or API tokens are committed.
4. **Outbound "Send mail as" uses SES SMTP through the owner's mail client** (Gmail or
   equivalent) for at least `hello@` and `support@`; use a dedicated SES SMTP user for client
   send-as where practical (separate from Keycloak's `SMTP_USER`, rotatable). Outbound
   messages must pass SPF, DKIM (`playos.dev`) and DMARC when received externally; the
   operator records the `Authentication-Results` evidence.
5. **Mail DNS contract is verified by a committed script**
   `identity/scripts/check-mail-dns.sh` (read-only `dig` queries, no credentials):
   expected apex/VPS/GitHub Pages records, apex MX = Cloudflare routing, `mail.playos.dev`
   SES MAIL FROM MX/TXT, SES DKIM CNAMEs, single SPF TXT per name (includes `amazonses`
   and any provider-required include), `_dmarc` TXT `v=DMARC1 ... rua=mailto:dmarc@playos.dev`,
   plus check that `no-reply`/DKIM selectors exist. Output PASS/FAIL per record with
   `--json` option; non-zero on failure; supports `--self-test` using fixture DNS text (or
   unit tests for its parser) so failures are demonstrable without live DNS changes.
6. **DMARC starts at `p=none`** with `rua=mailto:dmarc@playos.dev` and stays there until
   aggregate reports are reviewed; tightening to `quarantine`/`reject` is parked. No
   `p=reject` without recorded evidence.
7. **Official contact addresses are published on the website and in `security.txt`.**
   `playos.dev` footer/trust/legal/security/developers/publishers/governance pages show the
   relevant addresses (at minimum `hello@playos.dev` in the footer/legal row and
   `privacy@playos.dev` for privacy requests; `security@playos.dev` on the security page
   alongside GitHub advisories; `publishers@playos.dev` on publishers); add
   `site/.well-known/security.txt` with `Contact: mailto:security@playos.dev`, a
   `Canonical: https://playos.dev/.well-known/security.txt`, `Expires` (≤1 year), and
   `Preferred-Languages: en`. Update `check_site.py`/link checkers and visual baselines
   intentionally; wait for Lane R S149/S150 edits before shared-page changes.
8. **Operator-only actions:** Cloudflare account/zone/nameserver change, destination inbox
   verification, Cloudflare routing rules, Gmail/SES send-as setup, SES SMTP user creation
   and live DNS edits are performed by the owner (or explicitly authorized). The agent
   supplies exact steps, audits DNS, verifies delivery/authentication, writes scripts/docs,
   and records evidence without secrets.
9. **No OS/image/ABI change; no machine mailbox.** No `playos-refdistro`/`playos-init`/
   `playos-runtime`/`playos-platform-api` edits; no `versions.lock` bump; no device testing.

---

## Design

### DNS record inventory (export before NS change)

From GoDaddy (record current values in the Result, redact nothing sensitive except
verification secrets):

| Name | Type | Purpose |
|---|---|---|
| `playos.dev` | A/AAAA or ALIAS/CNAME (as currently configured) | GitHub Pages site |
| `www.playos.dev` | CNAME to GitHub Pages | site redirect |
| `auth.playos.dev` | A `2.31.11.15` (DNS only) | Caddy/BFF/Keycloak VPS |
| `store.playos.dev` | A `2.31.11.15` (DNS only) | Caddy/marketplace VPS |
| `*._domainkey.playos.dev` | CNAME (3 SES DKIM tokens) | SES DKIM (S151) |
| `mail.playos.dev` | MX + TXT SPF (SES custom MAIL FROM; S151) | SES envelope |
| `_dmarc.playos.dev` | TXT `v=DMARC1; p=none; rua=mailto:dmarc@playos.dev` | DMARC |
| `playos.dev` | MX (Cloudflare `route*.mx.cloudflare.net`) | Cloudflare Email Routing inbound |
| `playos.dev` | TXT SPF (single record, merged) | SPF for SES + provider include if required |
| any existing verification TXT | TXT | keep (e.g. GitHub Pages/GoDaddy) |

After Cloudflare Email Routing is enabled and routing rules added, verify each destination
receives a test message (`To: hello@…`, etc.) and that a random unrouted address is
rejected/not forwarded (no catch-all).

### Outbound Send-as via SES

1. Create a dedicated SES SMTP user (IAM user via SES SMTP settings) for the owner's mail
   client; store credentials in the mail client's "Send mail as" SMTP config (server
   `email-smtp.eu-central-1.amazonaws.com`, port `587`, STARTTLS/TLS, username/password =
   SES SMTP credentials). Do not reuse Keycloak's `SMTP_PASSWORD` in a client where a
   separate user is easy.
2. In Gmail (or equivalent) Settings → Accounts → Send mail as: add `hello@playos.dev`
   and `support@playos.dev`, SMTP as above; the verification email arrives through
   Cloudflare Email Routing for each address; complete the link/code.
3. Send a test message to an external mailbox from each address; inspect
   `Authentication-Results` (Gmail "Show original") — require `spf=pass`, `dkim=pass`
   (`d=playos.dev`/aligned), `dmarc=pass`.
4. Re-verify S151 Keycloak verification/reset still works after the DNS move (`auth.playos.dev`
   and SES records intact); run `security-audit.sh`/`check-drift.sh`/`public-smoke.sh`.

### `check-mail-dns.sh`

Read-only bash + `dig` (require `dig`; fail with a clear message if missing). Default
timeout/poll; prints one PASS/FAIL line per check and a summary; `--json` emits one object;
`--self-test` feeds fixture answers through the same validation functions (parser extracted
so it can be tested offline; `bash -n` clean). Checks at minimum:

- `playos.dev` resolves and `https://playos.dev` / `https://auth.playos.dev` /
  `https://store.playos.dev` respond (optional `--http`, default off to stay DNS-only).
- `auth`/`store` A = expected VPS IP (env `PLAYOS_VPS_IP`, default `2.31.11.15`,
  overrideable for tests).
- `playos.dev` MX includes Cloudflare routing and is not the GoDaddy default; `mail.playos.dev`
  MX/TXT for SES MAIL FROM present.
- SES DKIM: at least one/three `*._domainkey.playos.dev` CNAMEs → `*.dkim.amazonses.com`
  (expected count configurable).
- Exactly one SPF TXT at apex, contains `include:amazonses.com` (and provider include if
  required); `_dmarc.playos.dev` has `v=DMARC1` and `rua=mailto:dmarc@playos.dev`.
- Negative checks: no duplicate SPF; no apex MX pointing at an unconfigured host; proxy
  status cannot be verified by dig — note it in docs and check via Cloudflare dashboard.

### Website contacts and `security.txt`

- `site/index.html` footer-legal or adjacent footer: add `Contact`/`hello@playos.dev`
  mailto (keep `.footer-legal` links intact; `check_site.py` verifies it).
- `privacy.html`: replace "reach the project through GitHub" with
  `privacy@playos.dev` (keep GitHub organization as an alternative); `security.html`: add
  `security@playos.dev` alongside GitHub security advisories; `publishers.html`: add
  `publishers@playos.dev`; `governance.html`/`terms.html`: add `hello@playos.dev` where a
  contact is appropriate.
- `site/.well-known/security.txt`:
  ```text
  Contact: mailto:security@playos.dev
  Contact: https://github.com/PlayOS-Foundation
  Expires: 2028-01-01T00:00:00Z
  Preferred-Languages: en
  Canonical: https://playos.dev/.well-known/security.txt
  ```
  (Update `Expires` annually; add a check in `check_site.py` that it exists and parses key
  fields; verify GitHub Pages serves it with HTTP 200 and `text/plain`).
- Update `tools/check_site.py` (mailto expectations/security.txt), `tools/web/links.py` if
  needed, visual baselines (S148) after the footer change, and run all foundation checks.

### Docs

Add `playos-cloud/docs/mail.md` (address matrix, routing rules, Send-as steps, DNS map,
check script, Rotate/remove alias, emergency disable of routing, provider fallback
Zoho/Fastmail/Migadu parked) and link it from `security-hardening.md`,
`identity-vps-deploy.md` and `playos-cloud/AGENTS.md`; update the S151 docs note that
official addresses live in this sprint.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-cloud` | `identity/scripts/check-mail-dns.sh` (+ parser tests/self-test, `bash -n`), `docs/mail.md`, links in `security-hardening.md`/`identity-vps-deploy.md`/`AGENTS.md`; no container/API code change |
| `playos-foundation` | official contact addresses on footer/trust/legal/security/publishers/governance pages, `site/.well-known/security.txt`, `check_site.py`/`links.py` updates, visual baseline refresh if footer changes, docs/README pointer |
| `playos-spec` | This sprint, Result, roadmap + SUMMARY status (S153), Lane S updates |
| `playos-memorymap` | `STATUS.md` row S153 + pin; recipe/notes for mail DNS if useful |

**No other repo changes:** `playos-refdistro`, `playos-init`, `playos-runtime`,
`playos-platform-api`, `playos-marketplace`, `playos-shell` unchanged; no `versions.lock`
bump; no OS/image/device work.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S153-T1 | **Operator (human):** create/authorize Cloudflare account and add `playos.dev`; export/inventory the GoDaddy zone first; recreate all records exactly (DNS-only for mail/DKIM/TXT/auth/store), switch nameservers at GoDaddy, wait for propagation; enable Email Routing, verify the destination inbox, add explicit routing rules for the S153 address matrix; configure Gmail/SES Send-as for `hello@playos.dev` and `support@playos.dev` (dedicated SES SMTP user preferred), completing verification codes received via routing | operator (Cloudflare/GoDaddy/SES/mail client) | not started |
| S153-T2 | Implement `identity/scripts/check-mail-dns.sh` (DNS assertions, `--json`, `--self-test`, `--http` optional, VPS IP override, secret-free) + parser tests; run live after T1 DNS and record PASS; document usage | `playos-cloud` | not started |
| S153-T3 | End-to-end mail verification + docs: send inbound test to each routed address (arrives at destination; unrouted address rejected), send outbound from `hello@`/`support@` via SES and record SPF/DKIM/DMARC `Authentication-Results`; re-verify S151 Keycloak verification/reset and VPS `security-audit.sh`/`check-drift.sh`/`public-smoke.sh` after DNS move; write `docs/mail.md` + links, record results without secrets | `playos-cloud` (VPS/operator) | not started |
| S153-T4 | Website contacts + `security.txt`: add `hello@`/`support@`/`privacy@`/`security@`/`publishers@` where appropriate and footer Contact; add `site/.well-known/security.txt`; update `check_site.py`/`links.py`; refresh visual baselines; run `check-site.sh`/`check-web-tokens.sh`/web-verify and verify `/.well-known/security.txt` HTTP 200 live; wait for Lane R edits to settle | `playos-foundation` | not started |
| S153-T5 | Close-out: Result with evidence, roadmap/SUMMARY/STATUS updates, memorymap pin/notes, root AGENTS current-state line, commit/push each repo | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Cloudflare is authoritative for `playos.dev`; exported records are preserved:
   `https://playos.dev`, `https://auth.playos.dev`, `https://store.playos.dev` work;
   `auth`/`store` resolve to the VPS DNS-only; S151 SES DKIM CNAMEs, `mail.playos.dev`
   MAIL FROM MX/TXT and `_dmarc` remain intact; apex MX points at Cloudflare Email Routing;
   single apex SPF TXT valid; no broken TLS/Pages/VPS endpoints.
2. Cloudflare Email Routing destination verified; explicit routing rules exist for
   `hello@`, `support@`, `publishers@`, `press@`, `privacy@`, `security@`, `abuse@`,
   `postmaster@`, `dmarc@`; inbound test messages to each arrive in the owner inbox; an
   unrouted random address is not forwarded (no catch-all); `no-reply@` is send-only.
3. SES Send-as works for `hello@playos.dev` and `support@playos.dev` from the owner's mail
   client: outbound test messages to an external mailbox show SPF/DKIM/DMARC pass
   (`Authentication-Results` recorded without secrets); S151 Keycloak verification/reset
   mail still works after the DNS move and `security-audit.sh`/`check-drift.sh`/
   `public-smoke.sh` are green.
4. `check-mail-dns.sh` committed, `bash -n` clean, passes against live DNS, fails on
   missing/wrong records via `--self-test`/fixtures, supports `--json`, needs no
   credentials; output/evidence recorded in the Result.
5. `playos-cloud/docs/mail.md` documents the address matrix, routing, Send-as, DNS map,
   verification script, rotation/disable, and the parked real-mailbox fallback; linked from
   the identity docs/AGENTS.
6. Website publishes `hello@playos.dev` (at least footer/contact), `privacy@playos.dev` in
   privacy, `security@playos.dev` on security alongside GitHub advisories,
   `publishers@playos.dev` on publishers; `https://playos.dev/.well-known/security.txt`
   serves valid content (HTTP 200, `Contact: mailto:security@playos.dev`, `Expires`,
   `Canonical`); `check-site.sh`/`check-web-tokens.sh`/web-verify pass with refreshed
   baselines; no broken links or layout regressions.
7. No secrets/tokens/passwords in repo, logs, or Result; no OS/image/ABI changes; spec
   Result/roadmap/SUMMARY and memorymap STATUS/pins updated; `check-sprints.sh` and
   `mdbook build` pass.

---

## Test Strategy

- **DNS/record checks:** `check-mail-dns.sh` live run after T1 plus `--self-test`/fixture
  tests proving it fails on missing SPF/MX/DKIM/DMARC, wrong VPS A records, duplicate SPF.
- **Live mail E2E (operator + agent):** inbound per address to destination; unrouted
  address not forwarded; outbound Send-as from `hello@`/`support@` to an external mailbox
  with `Authentication-Results` pass evidence; S151 Keycloak verification/reset re-test;
  VPS `security-audit.sh`/`check-drift.sh`/`public-smoke.sh` after DNS cutover.
- **Website checks:** `check-site.sh`, `check-public-auth.sh`, `check-web-tokens.sh`,
  `web-verify` (Playwright/axe/visual updates), live `curl -I` of `security.txt` and pages;
  mailto links validated/scan.
- **No QEMU/device/ROG Ally testing** — no OS image change.

---

## Risks

| Risk | Mitigation |
|---|---|
| Nameserver cutover drops a record (auth/store/Pages) | Full GoDaddy zone export/inventory first; recreate and verify all records; Cloudflare proxy off for mail/auth/store; keep GoDaddy zone as rollback; check endpoints and SES after propagation |
| Mail spoofing or broken DMARC/SPF | Exactly one SPF TXT merged with SES + provider includes; SES DKIM + `mail.playos.dev` MAIL FROM preserved; DMARC `p=none` with `rua=dmarc@playos.dev`; verify external `Authentication-Results` before closing |
| Spam/backscatter via catch-all | Explicit routing rules only; verify unrouted address is rejected; publish aliases only where useful |
| Send-as verification email not received | Create routing rule before adding send-as; test inbound first; use dedicated SES SMTP user; records show no secrets |
| Secrets leaked (Cloudflare API token/mailbox/SES SMTP) | Operator-only credentials outside repo; docs show no values; scripts read-only public DNS; Results evidence redacted |
| Cloudflare Email Routing has provider-specific record quirks | Capture actual required records from setup, merge SPF, verify with script; document provider fallback (real mailbox) parked |
| Website/footer/visual regressions | Wait for Lane R S149/S150; update `check_site.py`/links/visual baselines deliberately; run full web-verify |
| SES production/sandbox or DKIM still pending | Depends on S151 T1; don't proceed to Send-as tests until SES verified; record blocker honestly |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
