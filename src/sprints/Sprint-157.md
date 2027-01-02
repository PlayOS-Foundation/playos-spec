# Sprint 157 — Device Compatibility Registry, Porting Kit and Certification Framework

**Goal:** Make “PlayOS works on this device” a verifiable, tiered claim without gating
community ports: add a committed device compatibility registry and porting kit, a
`playos device check` conformance tool producing deterministic
`playos-device-conformance-v1` evidence, a generated `playos.dev/devices` compatibility
page, and a brand/trademark-backed certification framework — **Community-supported
(no mark) / PlayOS Verified (free, evidence-based) / PlayOS Certified (OEM agreement +
logo/certification-mark license)** — so MIT/AGPL code still permits anyone to port or sell
a device, while the PlayOS name, logo, Verified and Certified marks are controlled as
trademarks under the S154/S155 brand policy.

**Primary outcome:** A registry in `playos-reference-devices` lists reference/community
devices with tiers, tested PlayOS commits, capability results and evidence hashes, validated
in CI and rendered on `playos.dev`; `playos device check` validates a device profile and
(optionally) probes a live device, emitting deterministic JSON with honest
`pass|fail|parked|not_run` results; `playos-spec` defines the tiers, requirements,
registry/evidence schemas and mark-usage rules; and the legal/brand docs state that
“PlayOS Verified/Certified” and the PlayOS logo are restricted marks requiring evidence or a
written OEM agreement, while community porting/selling remains allowed under the code
licenses without those marks.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready.
Operator/legal/brand-gated on S157-T1 (tier names/mark policy, trademark filing of
Verified/Certified marks alongside S155 word+logo filing, certification agreement/fees
approval, legal review). Code/registry/website tasks can proceed with the tiers/schemas
defined here; mark registration/brand license terms are finalized after T1.

**Sequencing:** New lane **U (Device ecosystem, compatibility and certification)**. Depends
on [S86](Sprint-86.md)–[S89](Sprint-89.md) device-profile contract/exporter/loader/quirks,
[S87](Sprint-87.md) profile CI, [S137](Sprint-137.md) CLI/agent docs/checker patterns,
[S139](Sprint-139.md) deterministic acceptance report style, [S147](Sprint-147.md)/S149
site data patterns, and [S154](Sprint-154.md)/[S155](Sprint-155.md) licensing, brand/trademark
policy and company owner (the legal basis for restricting Verified/Certified/logo marks).
Website compatibility page and brand-page edits wait for Lane R [S150](Sprint-150.md) and
[S153](Sprint-153.md)/[S156](Sprint-156.md) shared-page edits where they overlap. Touches
`playos-spec` (schemas + contract), `playos-reference-devices` (registry, porting kit,
validator), `playos-tools` (conformance CLI + tests/docs/checker), `playos-foundation`
(site compatibility page, brand/trademark/legal docs, checkers/baselines), `playos-cloud`
(certification contact/lead capture optional, no API change), `playos-memorymap`. No
`playos-init`/`playos-compositor`/`playos-shell`/`playos-runtime`/
`playos-platform-api`/`playos-refdistro` code or image change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-reference-devices playos-tools playos-foundation playos-cloud playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-spec/src/device-profiles.md` + `schemas/device-profile-v1.json`,
`playos-spec/src/sprints/Sprint-{86,87,88,89,137,139,147,154,155,156}.md`,
`playos-reference-devices/{README.md,AGENTS.md,ROADMAP.md,gen-context.md,tools/validate-device-profiles.py}`,
its `rog-ally`/`generic-desktop`/`asus-ultrabook` profiles/fixtures, `playos-refdistro/scripts/{export-device-profile.py,check-device-profile.sh,test-device-profile.sh}`,
`playos-tools/sdk/py/playos_cli/{cli.py,doctor.py,device.py,acceptance.py,codes.py,context.py,mcp.py}`,
`playos-tools/docs/{sdk.md,agent-api.md,ci.md,troubleshooting.md}` + `tools/check-sdk-docs.sh`,
`playos-foundation/site/{brand.html,licenses.html,publishers.html}`, `tools/gen-site-data.py`,
`tools/check_site.py`/`tools/web/links.py`, `playos-foundation/docs/legal/` (S155/S156),
and `playos-memorymap/STATUS.md`.

### State of the world (verified 2027-01-02)

- **Device-profile foundation exists:** `device-profile-v1.json` schema, authored
  `rog-ally`, `generic-desktop`, `asus-ultrabook` profiles, fixtures (`valid`/`invalid`),
  `playos-reference-devices/tools/validate-device-profiles.py` + `.github/workflows`
  profile CI, S87 build-time export (`export-device-profile.py`, `playos-device-profile`
  package + `/usr/share/playos/device-profile.json` + sha256), S88 runtime loader/probe
  merging/`playos_device_*` public API, S89 diagnostics/quirks/device DB (`playos-dev
  device-profile`, `playos-doctor` check, init log id/schema/hash). 18 capability IDs exist
  (input/display/audio/power/overlay/etc.).
- **No compatibility registry, porting template or conformance tool exists:** no
  `registry.json`/matrix, no public `playos.dev/devices` page, no `playos device` CLI
  command (the CLI has templates/validate/check/build/run/deploy/logs/dev/profile/bench/
  crash/test/ci/doctor/sdk/pkg/store/auth… commands; no `device`), no deterministic
  device-conformance report schema, no Verified/Certified tiers, no certification
  agreement, and no trademark/brand rules for device badges. Brand page (`brand.html`,
  S144/S154 work) has name/logo usage and third-party marks but no Verified/Certified
  marks or OEM program; `TRADEMARKS.md`/company owner come from S154/S155.
- **Device-profile docs:** `playos-spec/src/device-profiles.md` v1 is metadata-only;
  runtime probing decides effective capability; profile `id` is stable contract key;
  `[device] targetType` is `runtime-device|desktop-vm|sdk-emulator`. `playos-refdistro`
  has `check-device-profile.sh`/`test-device-profile.sh` and `generic-desktop` profile used
  by QEMU/emulator/Intel targets; Ally-specific kernel config; no universal x86_64 PC
  image/installer (Intel/generic targets are separate builds; generic-desktop is a
  profile/target baseline).
- **Legal/brand context (S154–S156):** MIT code for OS/runtime/SDK/tools/samples/
  refdistro; AGPL servers + MIT client exceptions; CC BY docs; reserved PlayOS
  name/logo/wordmark under `brand.html`/`TRADEMARKS.md`; Cyprus company/IP/trademark
  owner and legal register in S155 (specified, not yet implemented); official contacts
  `hello@playos.dev`/`publishers@` from S153; funding page S156. The code licenses do not
  grant trademark/badge rights — that is the intended lever for this sprint.
- **Website:** GitHub Pages site generated/checked by `check_site.py` (`FULL_PAGES`,
  sitemap, footer legal, JSON-LD, OG/canonical) with `gen-site-data.py` snapshots and
  Playwright/axe/Lighthouse/visual baselines; device data page must integrate with these
  checks and deploy workflow.

### Gotchas that will cost hours

- **Trademark vs code license:** MIT/AGPL lets anyone port, modify and sell a device
  running PlayOS. It does **not** grant rights to the PlayOS name/logo or to
  “PlayOS Verified”/“PlayOS Certified” marks/badges. Mark usage must require evidence
  review (Verified) or a written OEM agreement (Certified); nominative factual use
  (“community-supported PlayOS device”, “runs PlayOS”) stays allowed per brand policy.
  Never publish free reusable badge/logo assets that imply certification without terms;
  put badge usage guidelines in `TRADEMARKS.md`/`brand.html`/`device-certification.md` and
  register the marks (T1) alongside S155's word/logo filings.
- **Don't overclaim tiers in the registry.** Only the current evidence justifies a tier:
  Verified requires a recorded conformance evidence hash + reviewed PlayOS commit/version
  + reviewer; Certified requires the OEM agreement (none exists initially); community/
  experimental entries need only a valid profile. CI must reject `verified`/`certified`
  entries without the required evidence/agreement reference; reference devices start in
  their honest status (e.g. Ally can become verified after T5 evidence; generic-desktop
  emulated/verified caveats; asus-ultrabook community/experimental) and the Result records
  what changed.
- **Conformance results must be honest:** no fabricated pass; unsupported/unprobed/skipped
  checks are `parked` or `not_run` with reason (mirror S139 honesty/`--require-*` style).
  Offline static profile validation cannot prove Display/Input/Audio/Suspend/Store works
  on hardware — mark hardware checks `not_run`/`parked` in offline mode; a live device run
  via existing devd/SSH ops (`status`, `doctor`, `device-profile`, `profile`, `bench`,
  `crash`, logs) records what was actually observed. Do not add probe ops to `playos-devd`
  or change OS code in this sprint (that is future work); report `parked` for checks that
  need new device instrumentation.
- **Schema/hash discipline:** pin the new JSON schemas in `playos-spec/schemas` and
  bundle copies (`playos-tools/sdk/schemas` or existing pin pattern) with SHA checks; keep
  deterministic JSON (sorted keys, stable ordering, no generated timestamps or optional
  `--now` only where needed) and validate registry/profile cross-references (unique ids,
  profile path exists, schema_version/hash matches, device class, targetType). Match
  existing `validate-device-profiles.py`/fixture style; update CI workflow
  `.github/workflows/device-profiles.yml` (or equivalent) and docs.
- **`playos` CLI counts and agent surface:** adding a `device` command changes the
  CLI command list, `context`/`explain`/docs counts, `check-sdk-docs.sh` expectations, and
  possibly `mcp`/agent docs. Re-read the current counts (S131/S137/S139 work may have
  changed them) and update every list/doc/checker/test in the same change set; do not
  hardcode stale numbers from this spec. Add new error code only if needed and update
  `codes.py`/context/docs equivalently.
- **Porting kit must be real, not marketing:** document the actual steps (copy template
  profile, fill `[device]`/`[input]`/`[display]`/capabilities/quirks, validate with the
  reference validator + `playos device check`, build/export profile into image via S87
  flow, QEMU/emulator smoke where possible, on-device checks via devd/SSH, submit
  registry entry with raw evidence hash). Note limitations: per-device kernel configs in
  `playos-refdistro`, no universal PC image, Secure Boot/production signing post-MVP,
  vendor firmware/licensing, and that feature support is capability-probed/partial.
- **Website/data checks:** the compatibility page must be generated from the registry
  snapshot (like S141 `gen-site-data.py`), include the tier legend and restricted-mark
  notice, and be added to `FULL_PAGES`/sitemap/footer/nav/links/JSON-LD/OG; visual/axe/
  Lighthouse baselines updated intentionally; wait for Lane R/S153/S156 shared-page edits
  (footer/nav) and coordinate. Do not hardcode device tables in HTML that drift from
  `registry.json`; add a checker that fails on drift.
- **Legal/brand approval dependency:** tier names (“PlayOS Verified”, “PlayOS Certified”),
  certification fees/SLA/agreement text and mark registration are **operator/legal-gated**
  (T1 with S155 company/trademark owner). Code/registry tooling can proceed before legal
  approval, but don't publish certification terms/logo license or claim marks are
  registered until approved/recorded; use `™` until registration and record status.
- **Privacy/vendor data:** registry entries are public; don't include vendor-confidential
  schematics/firmware/contact PII without permission; certification audit materials may be
  private/under agreement (document where, no secret numbers in repo). Donor/funding and
  certification fees are separate (S155/S156) — don't mix revenue tracks.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 157 — Device Compatibility Registry, Porting Kit and Certification Framework.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-157.md — the complete,
agent-ready spec. Also read device-profiles.md + schema, S86–S89/S137/S139/S154–S156
sprints, playos-reference-devices validator/profiles, playos-tools CLI/docs/checker, and
playos-foundation site/brand/checker/legal docs.

WORK ISOLATED: implement playos-spec contract + schemas; playos-reference-devices registry,
porting kit, template, validator/fixtures/CI; playos-tools `playos device check` CLI +
report schema/tests/docs/checker/count updates; playos-foundation compatibility page,
generator/checker, brand/TRADEMARKS/certification legal docs. Operator/legal/brand tasks
(tier/mark approval, trademark filing, OEM agreement/fees, legal review) are human-owned:
do NOT file trademarks, sign agreements, publish restricted badge/logo licenses, or claim
Verified/Certified marks are registered without T1 approval/evidence. Do not change OS/
init/compositor/shell/runtime/platform-api/refdistro code or probe ops; no fabricated
conformance results.

DELIVERABLE: tiered registry + schemas + validator + porting guide; deterministic
`playos device check` (offline profile validation + optional live devd/SSH probe with
honest pass/fail/parked/not_run) and evidence hashes; `playos.dev/devices` generated
compatibility page; brand/trademark rules restricting PlayOS/Verified/Certified/logo while
leaving community porting/selling allowed; certification framework/OEM agreement template
for legal review; Result evidence.

FIRST ACTIONS: cd /home/nikmes/playos && git status -sb for the repos above, then read the
files. Commit per repo with `subsystem: imperative summary`; run reference validator,
SDK tests/check-sdk-docs.sh, check-site/web-verify where touched, and spec
tools/check-sprints.sh + mdbook build at close-out. Stop at legal/brand-gated items if T1
is missing and record the blocker instead of inventing terms.
```

---

## Decisions locked

1. **Three tiers with trademark-backed marks:**
   - **Community-supported (no mark):** anyone can publish a device profile for a device
     they support; listed as community/experimental with caveats; no PlayOS verification
     badge; code licenses allow porting/selling without any agreement.
   - **PlayOS Verified (restricted mark):** free, evidence-based listing; requires a
     machine-checkable conformance evidence hash (`playos-device-conformance-v1`), a
     pinned PlayOS commit/version and kernel/hardware summary, and maintainer/owner
     review; `™`/registered status recorded; badge usage per brand policy.
   - **PlayOS Certified (restricted mark + OEM program):** formal written OEM agreement,
     logo/certification-mark license, requirements/SLA/security/update/audit/renewal
     terms, fees/terms approved by owner/legal; initially an empty certified tier (no
     device certified at close-out unless an OEM actually signs).
2. **Trademark/brand layer (the lever):** “PlayOS”, the play-button/wordmark logo,
   “PlayOS Verified” and “PlayOS Certified” (word + badge marks) are PlayOS trademarks
   owned by the S155 company; code licenses (MIT/AGPL/CC BY) do not grant trademark or
   badge rights. Nominative factual use is allowed (“runs PlayOS”, “community-supported
   PlayOS device”); claiming Verified/Certified, using the marks/logo/badges for a
   product or implying endorsement requires program evidence or a written OEM agreement.
   Badge/logo assets are provided only under those terms; brand page/`TRADEMARKS.md`/
   `device-certification.md` state the rules; T1 files the marks alongside S155
   word/logo (`™` until registered; record application/registration numbers/status).
3. **Registry is the single source of truth:** committed
   `playos-reference-devices/registry.json` (`device-registry-v1` schema) listing entry id,
   device name/vendor/class (`handheld`, `desktop-pc`, `mini-pc`, `vm`, `reference`),
   profile path + profile schema/hash, tier, PlayOS version/commit/kernel tested,
   capability summary, caveats/quirks, evidence path/sha256, reviewer/date/status, and
   mark/license note; registry/profile validator in `validate-device-profiles.py` (+
   fixtures/CI) enforces consistency and that `verified`/`certified` entries carry required
   evidence/agreement references (no self-declared claims).
4. **Conformance tool:** add `playos device check` to `playos-tools` CLI (offline default,
   `--profile PATH`, `--device`/existing device args for live probe, `--report FILE`,
   `--json`, `--require-live` optional), emitting deterministic `playos-device-conformance-v1`
   with schema/version, profile id/sha256/schema validity, checks
   (`profile.valid`, `profile.contract`, `capabilities.declared`, `device.profile_match`,
   `device.capabilities_effective`, `display.probe`, `input.probe`, `audio.probe`,
   `network.probe`, `power.probe`, `overlay.probe`, `gpu.probe`, `suspend.resume`,
   `update.slots`, `security.sandbox`, `store.install`, `boot.time`, `perf.bench` etc. —
   exact list defined in the schema/spec; offline static checks may pass/fail, hardware
   checks are `parked`/`not_run` with reason unless actually probed), result status
   `pass|fail|parked|not_run`, evidence metadata (no secrets/PII), and exit code
   contract (0 all required pass / no required fail-with-parked; 1 required failure;
   2 usage). Uses existing devd/SSH ops and host tools; no new device probe code in
   `refdistro`/`init` in this sprint; unautomatable checks stay parked.
5. **Schemas pinned in `playos-spec/schemas`** (`device-registry-v1.json`,
   `device-conformance-v1.json`) with deterministic canonical JSON rules and bundled
   copies/pins in `playos-tools` where needed; SHA validation tests updated like S156/S136
   schema pins. No auto timestamps required for determinism; optional `--now` where a
   field needs it; tests compare deterministic output.
6. **Portal/website:** `playos.dev/devices.html` (title “Devices — PlayOS” or “Device
   compatibility”) is generated from the registry snapshot (new generator or extension of
   `gen-site-data.py`, deterministic, checked in/CI drift check), shows the tier legend +
   restricted-mark notice, device cards/table (class, tier badge, PlayOS version/kernel,
   capabilities/caveats, evidence link/hash), links to porting guide, how to submit, and
   `mailto:hello@playos.dev`/`publishers@` for certification; `FULL_PAGES`/sitemap/footer/
   nav/JSON-LD/OG/axe/Lighthouse/visual updates; brand/TRADEMARKS/legal docs linked.
7. **Porting kit:** `playos-reference-devices/PORTING.md` + `templates/device-profile.toml`
   + `templates/registry-entry.json` + submission instructions (PR with profile, entry,
   evidence hash, fixtures/validator, CI; community tier requires no review of hardware
   claims beyond validation; Verified/Certified review). Document kernel/firmware/quirks
   requirements, supported PlayOS version window, generic-desktop/Intel limitations (no
   universal x86_64 image), Secure Boot/production signing parked post-MVP, and how
   community profiles map to build targets.
8. **Certification/OEM framework (legal):**
   `playos-foundation/docs/legal/device-certification.md` — tier definitions/requirements
   matrix (by device class), Verified evidence/review workflow (free, no pay-to-play),
   Certified OEM agreement template + logo/mark license, required hardware/firmware/
   security/update/SLA/audit/renewal/termination/misuse, secure boot/production signing
   requirement/roadmap, fee/approval (owner-approved/legal-reviewed), trademark license
   terms, verification mark usage guidelines, no code-license change (MIT/AGPL still
   allows porting/selling), contact emails; link from `brand.html`/`TRADEMARKS.md`/
   `terms.html`/`licenses.html`/`devices.html`; reviewed status recorded (T1).
9. **No OS/runtime/image change:** no C/Go behavior in platform repos; no new `playos-devd`
   ops; no `versions.lock` bump except for committed `playos-tools`/`playos-reference-devices`
   text/CLI commits if consumed (`playos-tools` is consumed by SDK bundle/CI; bump pins at
   close-out as needed, no image rebuild required beyond text). Public/private vendor
   certification material is kept per agreement, no secrets/confidential data in repo.

---

## Design

### No-agreement vs agreement boundary (clarification 2027-01-02)

- **Users install free:** downloading, building or installing PlayOS on a personal ROG
  Ally, handheld or custom PC costs nothing and needs no agreement or account (optional
  donations [S156](Sprint-156.md) or future paid cloud tiers never change free install).
- **Community ports/profiles:** free; listed as community-supported with no PlayOS marks,
  badge, official Store/cloud keys or official-support claims.
- **Unofficial distribution without an agreement:** the MIT/AGPL code licenses allow anyone
  to redistribute or preinstall PlayOS on hardware without a PlayOS agreement, provided
  they (a) keep PlayOS MIT/NOTICE/third-party license notices and satisfy the GPL/LGPL/
  Buildroot source-offer obligations for Linux/OS components, (b) remove or rebrand the
  PlayOS name/logo/boot branding and do not claim “PlayOS official”, “PlayOS
  Verified/Certified” or endorsement, and (c) do not use the official PlayOS Store
  catalog/PlayOSUniverse services or PlayOS production signing keys without a separate
  Store/cloud/partner agreement.
- **Agreement required:** using the PlayOS name/logo or `PlayOS on <device>` official
  marketing, the PlayOS Verified/Certified marks/badges, preloading the official PlayOS
  Store/PlayOSUniverse accounts/cloud, using PlayOS-signed production images/Secure Boot
  keys, or claiming official support/compliance requires a trademark/brand license plus an
  OEM certification/partner/Store agreement (S155/S157 T1/T7); a closed hosted fork of
  AGPL server code requires a commercial license exception.
- **ASUS/ROG example:** ASUS may let PlayOS run on ROG hardware, publish compatibility
  profiles/drivers and even ship a device with an unmodified community PlayOS image without
  a PlayOS agreement (subject to license notices/no-marks/no-official-services rules), but
  “PlayOS Certified on ROG”, PlayOS logo/branding, the official Store/cloud, PlayOS
  signing and official support require an OEM + certification/trademark agreement. The
  registry/devices page states this boundary and the tier legend links it.

### Spec contract (`playos-spec/src/device-compatibility.md`)

Source of truth for: tiers and definitions; device classes; capability/requirement
matrix per tier/class (what Community must have vs Verified tested checks vs Certified
requirements including Secure Boot/update SLA/security); registry/evidence schema
references; review workflow and status transitions; version/support window policy
(which PlayOS/kernel releases a Verified/Certified listing covers, re-test on major
upgrade, listing expiry/sunset); mark/badge usage and trademark statement; porting kit
pointer; generic-PC/universal-image limitations; OEM agreement pointer in foundation
legal docs. Link from `device-profiles.md`, `SUMMARY.md`, `AGENTS.md`.

### Registry example (`playos-reference-devices/registry.json`)

```json
{
  "schema_version": 1,
  "devices": [
    {
      "id": "rog-ally",
      "name": "ASUS ROG Ally (2023)",
      "vendor": "ASUS",
      "class": "handheld",
      "profile": "rog-ally/device-profile.toml",
      "tier": "community",
      "tested": {
        "playos_version": "0.3.57",
        "commit": "40b687b",
        "kernel": "7.4.0"
      },
      "capabilities": {"status": "profile"},
      "caveats": ["Ally-specific kernel/firmware requirements"],
      "evidence": null,
      "reviewed_by": "reference profile",
      "reviewed_at": "2027-01-01"
    }
  ]
}
```

Exact schema in `playos-spec/schemas/device-registry-v1.json`; tiers
`community|verified|certified`; `verified` requires an existing evidence report path +
sha256 + reviewer; `certified` requires an agreement reference recorded in legal docs
(not public confidential terms); validator rejects inconsistent profile id/path/schema
or missing evidence for claimed tiers; entries without evidence must remain `community`.
At T5, record honest promotions (e.g. Ally `verified` only if a real live conformance run
passes with recorded evidence; generic-desktop `verified` only for emulated/QEMU scope
with caveat; asus-ultrabook remains community/experimental unless evidenced).

### `playos device check` report (`playos-device-conformance-v1`)

Deterministic JSON object: `schema`, `ok`, `profile{id, path, schema_version, sha256}`,
`device{name?, class?, connected, transport?}`, `playos{version?, commit?, kernel?}`,
`checks[{id, required, status: pass|fail|parked|not_run, detail, evidence?}]`,
`summary{pass, fail, parked, not_run}`, `warnings[]`, `parked[]`, `ok`/exit contract.
Offline mode: profile schema/structure/capability-declaration checks run; live-only
checks are `parked`/`not_run` with reason. Live mode (existing device args/devd): runs
`status`/`doctor`/`device_profile`/`profile`/`bench`/`crash`/`logs`-derived checks where
available and maps results; any new hardware probe not available in current devd is
`parked`, not faked. No secrets/IPs/PII beyond device id/role; secrets redacted like
S131 (report only ids/counts). Tests: fixtures for valid/invalid profiles, offline
report determinism, fake device command outputs (not a real device), failure/parked
semantics, CLI exit codes, `--report` writing, JSON schema validation.

### Porting kit & CI

`playos-reference-devices/PORTING.md`: what a device profile is; copy template; fill
tables (id/name/targetType/input/display/capabilities/quirks); validate locally
(`python3 tools/validate-device-profiles.py`, `playos device check --profile ...`);
build target/export profile (S87 flow and docs); QEMU/emulator generic smoke; on-device
verification via devd/SSH (`playos device check --device ...`, existing `playos-dev`
ops; suspend/boot/update/sandbox/store caveats); submit registry entry + evidence PR;
community/verified/certified path and mark rules. `validate-device-profiles.py` extended
to validate registry + profiles + optional evidence path/sha + schema pins; fixtures
`valid`/`invalid` extended; CI workflow `device-profiles.yml` (plus docs checker) runs
registry validation; `playos-spec` schema JSON fixtures validated in `playos-tools` tests
if bundled.

### Website compatibility page & brand

`tools/gen-site-data.py` (or a new `tools/gen-device-data.py` wired into deploy/web-verify)
serializes `playos-reference-devices/registry.json` into `site/data/devices.json` (or
embedded snapshot) deterministically with a check mode; `site/devices.html` (PlayOS style,
FULL_PAGES, canonical/OG/Twitter/JSON-LD `ItemList`/`WebPage`, skip link/landmarks)
renders the table/cards: tier legend with restricted-mark notice (Verified/Certified marks
require program; code licenses do not grant marks; “community-supported” unbadged),
device table (name/class/tier/tested version/kernel/caveats/evidence), links to
porting guide/registry submission and `mailto:hello@playos.dev` for OEM certification;
footer/nav “Devices” link; `check_site.py` checks snapshot drift when live registry file is
available in workspace or snapshot schema/required fields/links; sitemap/visual/axe/
Lighthouse; update `brand.html`/`TRADEMARKS.md` with restricted Verified/Certified marks
and badge-usage link to `docs/legal/device-certification.md`, and `licenses.html`/
`publishers.html` pointers as appropriate.

### Certification legal/brand docs

`playos-foundation/docs/legal/device-certification.md` + templates: tier/requirement
matrix (profile valid, capabilities/caveats, boot/install, GPU GL/Vulkan, display,
input/controller, audio, network Wi-Fi/BT, power/thermal/TDP/battery, suspend/resume,
A/B update/slots, sandbox/security, Store install/entitlements, performance/boot-time
evidence, logging/support bundle, privacy/telemetry), Verified evidence review process
(hash/pinned commit/reviewer/expiry/renewal on PlayOS major changes, free), Certified OEM
agreement (mark/logo license scope/territory/term/termination/quality control, required
preload/official Store/update/SLA/security, secure boot/signing requirement/roadmap,
manufacturing keys, audit/evidence, fees/approval, no code-license change, porting/selling
without marks allowed under MIT/AGPL), mark usage guide (colors/sizing/clearspace from
brand page, prohibition on modifying/misusing badges, removal on expiry/termination,
community nominative use), contact emails (`publishers@`/`hello@`), registration status
from T1 (`™`, application/registration numbers), review checklist/status, and legal
reviewer sign-off fields.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | `src/device-compatibility.md` contract, `schemas/device-registry-v1.json`, `schemas/device-conformance-v1.json`, schema fixtures/tests notes, links in `device-profiles.md`/SUMMARY/AGENTS, this sprint + Result/roadmap |
| `playos-reference-devices` | `registry.json` + `templates/device-profile.toml` + `templates/registry-entry.json` + `PORTING.md` + submission docs, extended `tools/validate-device-profiles.py` (registry/evidence/schema validation) + fixtures/tests, CI `device-profiles.yml`, README/AGENTS/ROADMAP updates, honest initial tiers/evidence |
| `playos-tools` | `playos device check` CLI (offline/live/fake-test), `device_conformance` module + report schema handling + fixtures, `codes.py`/`context.py`/MCP/agent-doc/checker/CLI counts updates, `docs/{sdk,agent-api,ci,troubleshooting}.md`, `sdk/tests/` additions, `check-sdk-docs.sh` updates |
| `playos-foundation` | `site/devices.html`, registry snapshot generator/check (`gen-site-data.py` or `gen-device-data.py`, deploy/web-verify hook), footer/nav/sitemap/JSON-LD/OG/visual/axe/Lighthouse/checker updates, `brand.html`/`TRADEMARKS.md` restricted Verified/Certified mark rules, `docs/legal/device-certification.md` + OEM agreement/requirements templates, `licenses.html`/`publishers.html` links, legal docs index |
| `playos-cloud` | Optional: certification enquiry contact/lead note in docs only (no API change); AGENTS/docs pointer to legal program |
| `playos-memorymap` | `STATUS.md` row S157 + pin, recipe/notes (device conformance/certification) at close-out |

**No other repo code changes:** no `playos-init`, `playos-compositor`, `playos-shell`,
`playos-runtime`, `playos-platform-api`, `playos-refdistro` code or image changes;
`versions.lock` pins bumped only for committed consumed repos (tools/reference-devices)
at close-out; no OS rebuild.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S157-T1 | **Operator/legal/brand:** approve tier names/definitions (“PlayOS Verified”, “PlayOS Certified”), trademark/brand policy and badge usage (file Verified/Certified word/badge marks alongside S155 PlayOS word+logo; record `™`/application status), approve/lawyer-review device certification agreement, requirements/SLA/fees/renewal and vendor/certified mark license; confirm company/trademark owner from S155; record T1 evidence/status | operator/legal/brand | not started |
| S157-T2 | Write `playos-spec/src/device-compatibility.md` contract (tiers, device classes, requirement matrix, registry/evidence schema refs, review/transition workflow, support/version window, mark/trademark rules, generic-PC limitations, porting/certification pointers) + JSON schemas `device-registry-v1.json`/`device-conformance-v1.json` + schema fixtures/tests/SUMMARY/device-profiles link | `playos-spec` | not started |
| S157-T3 | Build `playos-reference-devices/registry.json` with honest initial entries for rog-ally/generic-desktop/asus-ultrabook, `templates/device-profile.toml` + `templates/registry-entry.json`, `PORTING.md` + submission guide, extend validator to registry/evidence/schema consistency + fixtures/tests/CI, README/AGENTS/ROADMAP | `playos-reference-devices` | not started |
| S157-T4 | Implement `playos device check` in `playos-tools` (offline profile validation + optional live devd/SSH probe using existing ops, deterministic `playos-device-conformance-v1`, `--report`/`--json`/`--require-live`, honest pass/fail/parked/not_run, exit codes), module/tests/fixtures, docs/`codes.py`/`context`/MCP/checker/CLI count audits, `docs/{sdk,agent-api,ci,troubleshooting}.md`; run SDK tests + `check-sdk-docs.sh` | `playos-tools` | not started |
| S157-T5 | Run conformance evidence: offline checks for all reference profiles, live Ally run if authorized/available, generic-desktop/QEMU-emulated scope run, record evidence files/hashes in `playos-reference-devices` and promote tiers only with real evidence (Ally `verified` if passed; generic-desktop emulated caveat; asus-ultrabook community unless evidenced); record what is parked (hardware/checks without probes) | `playos-reference-devices` | not started |
| S157-T6 | Website compatibility page: registry snapshot generator + drift check, `site/devices.html` (tier legend/restricted-mark notice, table/cards, porting/certification links, contacts), footer/nav/sitemap/FULL_PAGES/JSON-LD/OG/visual/axe/Lighthouse/checker/link updates; run check-site/check-public-auth/check-web-tokens/web-verify | `playos-foundation` | not started |
| S157-T7 | Certification legal/brand docs: `docs/legal/device-certification.md` (tiers/requirement matrix, Verified review workflow, Certified OEM agreement/logo-mark license/SLA/security/secure-boot roadmap/audit/renewal/termination/fees, no code-license change, badge usage guide, contact emails, `™`/registration status, legal review fields, and the Design “No-agreement vs agreement boundary”: free user install, unofficial redistribution allowed with notices/no marks/no official services, agreements for logo/Verified/Certified/official Store/cloud/signing/support) + agreement/requirements templates; update `brand.html`/`TRADEMARKS.md`/`licenses.html`/`publishers.html`/terms/legal index and the devices page legend; ensure website mark notice matches (coordinate S154/S155/S156 shared legal pages) | `playos-foundation` | not started |
| S157-T8 | Close-out: Result with evidence (registry/tier changes, conformance report hashes/runs, website/live checks, T1 mark/legal status, parked items: secure boot/production signing, universal x86_64 image, automated hardware probes, certified devices), spec/roadmap/SUMMARY status, `versions.lock` pins for tools/reference-devices, memorymap STATUS/pin, root AGENTS; commit/push each repo | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos-spec/src/device-compatibility.md` + schemas/contract define tiers
   (Community/Verified/Certified), device classes, requirement matrix, registry/evidence
   schema refs, review/transition workflow, support window, and trademark/mark rules;
   linked from `device-profiles.md`/SUMMARY/AGENTS; schema pin/fixture tests pass.
2. `playos-reference-devices/registry.json` validates in CI against the schema and
   profiles (unique ids, profile path/schema/hash, device class, tier/evidence rules);
   existing reference devices have honest initial entries (no unearned `verified`/`certified`);
   `PORTING.md`, device-profile template, registry-entry template and submission guide exist;
   extended validator + fixtures/tests cover valid/invalid registry/evidence cases.
3. `playos device check` exists (offline default; optional `--device` live probe via existing
   devd/SSH ops; `--report`/`--json`/`--require-live`), emits deterministic
   `playos-device-conformance-v1` JSON validated by schema with honest
   `pass|fail|parked|not_run` statuses and exit codes; unit/fixture/fake-device tests pass
   (including failure/parked/no-fabrication); CLI docs/checker/agent counts updated and
   `check-sdk-docs.sh`/SDK tests green.
4. Real evidence run recorded: offline conformance for all reference profiles plus live
   Ally run if available/authorized and generic-desktop/QEMU scope run; evidence
   files/hashes referenced by registry; tier promotions only where evidence exists;
   unautomatable/without-hardware checks explicitly parked in the Result.
5. `https://playos.dev/devices.html` (local checks + live if deployed) renders generated
   registry data with tier legend/restricted-mark notice, device list with versions/
   caveats/evidence, porting/submission links and certification contact; snapshot drift
   check passes; footer/nav/sitemap/FULL_PAGES/JSON-LD/OG/links/axe/Lighthouse/visual
   baselines pass; check-site/check-public-auth/check-web-tokens/web-verify green.
6. Brand/trademark restrictions are documented and enforced in policy: `brand.html`/
   `TRADEMARKS.md`/`docs/legal/device-certification.md` state PlayOS/logo/Verified/
   Certified marks are restricted, MIT/AGPL does not grant them, nominative community use
   is allowed, badges require Verified evidence or a Certified OEM agreement, `™`/
   registration status recorded after T1; certification framework (requirements matrix,
   Verified review, Certified agreement/logo license/SLA/security/secure-boot roadmap/
   audit/renewal/termination/fees, legal review fields) is drafted/reviewed as recorded;
   no restricted badge/logo assets are published for unrestricted use; docs/brand/terms/
   licenses/publishers/devices publish the no-agreement vs agreement boundary (free user
   install, unofficial redistribution allowed under MIT/AGPL with notices/no marks/no
   official services, agreements required for logo/Verified/Certified/official Store/
   cloud/PlayOS signing/support claims).
7. Legal/operator T1 evidence is recorded (tier/mark approval, trademark filing/status,
   agreement/fee/SLA approval, reviewer status) or explicitly marked blocker/parked; no
   invented registration numbers/terms.
8. No OS/ABI/image/runtime code changes in platform repos; existing suites pass; no
   secrets/vendor-confidential data/PII in repo or Results; spec Result/roadmap/SUMMARY,
   `versions.lock` pins (tools/reference-devices as consumed), memorymap STATUS/pins and
   root AGENTS updated; `check-sprints.sh`/`mdbook build` pass.

---

## Test Strategy

- **Schema/registry tests:** `playos-reference-devices` validator + fixtures/CI for registry
  schema/profile/hash/tier-evidence rules; schema SHA pin/fixture tests in `playos-spec`/
  `playos-tools`.
- **CLI/report tests:** `playos-tools` unit/fixture tests for `playos device check`
  (offline profile checks, deterministic JSON, schema validation, fake devd/SSH responses,
  pass/fail/parked/not_run, exit codes, `--report`, redaction/no-secrets), SDK test suite,
  `check-sdk-docs.sh`, CLI/context/MCP doc checks.
- **Live/device evidence:** offline validation of all reference profiles; live Ally
  conformance via existing `playos-dev`/devd ops if device + authorization available;
  generic-desktop/QEMU-emulated scope evidence; record what remains parked (hardware
  probes absent, secure boot, real OEM device).
- **Website checks:** registry generator `--check`/drift, `check-site.sh`,
  `check-public-auth.sh`, `check-web-tokens.sh`, `tools/web/links.py`, Playwright/axe/
  Lighthouse/visual `web-verify`, live `devices.html` HTTP 200/link check if deploy
  authorized.
- **Spec book:** `tools/check-sprints.sh`, `mdbook build`.
- **No QEMU/OS image rebuild required** — this sprint is host tooling/registry/docs/site;
  hardware evidence uses existing dev images/devd only.

---

## Risks

| Risk | Mitigation |
|---|---|
| Tier/mark claims overstate reality or pay-to-play perception | Verified is free + evidence-hash/pinned commit/reviewer required, validator rejects unearned tiers; Certified requires signed OEM agreement; initial certified tier empty; Result records honest evidence/parked |
| Trademark/badge misuse or implied endorsement | Restricted marks/logo/badge rules in brand/TRADEMARKS/legal docs; badge assets not free; nominative community use allowed; `™`/registration status tracked; T1 legal/trademark filing |
| People assume certification gates porting/selling | Clearly state MIT/AGPL permits porting/selling without agreement/marks; certification is optional trust/logo program; community tier free |
| Conformance tool fakes hardware results | Offline checks only pass what is statically verifiable; hardware checks `parked`/`not_run` unless actually probed via existing ops; tests assert no-fabrication; `--require-live` fails if offline |
| Registry/website drift or stale tiers | Registry is source of truth; generated snapshot + drift check in CI; support window/re-test rule; review/expiry fields |
| CLI/agent doc count drift (S137/S131/S139) | Audit current counts before editing; update codes/context/MCP/checker/docs/tests together; avoid hardcoded stale numbers |
| Legal/brand work stalls (S155 company/trademark not done) | Code/registry/porting/website can proceed with honest community tiers and drafted mark rules; block only mark registration/OEM agreement publication and record T1 blocker |
| Vendor confidentiality/PII in public registry | Public entries only approved fields; audit/confidential materials private under agreement; secret/PII scans; no vendor schematics/contacts without permission |
| Site/page conflicts with Lane R/S153–S156 edits | Coordinate/rebase footer/nav/legal pages after those land; update checkers/baselines intentionally; run full web-verify |
| Generic-PC expectations (universal image/Secure Boot) | Document limitations and parked work explicitly (generic-desktop/Intel targets vs universal image, secure boot/post-MVP signing), don't claim certified PCs before agreement/tests |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
