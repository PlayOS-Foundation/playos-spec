# Sprint 154 — Licensing, Contribution Terms and Third-Party Compliance

**Goal:** Give PlayOS a coherent, legally usable license stack instead of the current
default-all-rights-reserved/mixed-headers state: MIT for PlayOS-authored OS, runtime,
SDK, tools, samples, templates, skills and website code; AGPL-3.0-only for the hosted
server code (`playos-cloud`, `playos-marketplace`) with client-only exceptions
(`playos-cloud/daemon/`, `playos-marketplace/worker/`) under MIT; CC BY 4.0 for the
specification, memory map, device notes and website prose; a reserved brand/trademark
policy for the PlayOS name/logo; per-repo `LICENSE`/`NOTICE` files, DCO/CLA contribution
terms, third-party/SDK/image license compliance, publisher license metadata and an
accurate website licensing page — no runtime behavior change.

**Primary outcome:** Every PlayOS repository has a matching root `LICENSE` and
notices, all PlayOS-authored source files carry the right SPDX header, a written
`playos-spec/src/licensing.md` contract maps repo → license/copyright, `CONTRIBUTING`
terms exist (DCO for MIT repos, CLA for the AGPL server repos to allow commercial
exceptions), the SDK bundle and website licensing page/terms/brand policy reflect the
real setup, and CI checks fail if a repo's license files/headers drift. No behavior
change to the OS, SDK, Store or cloud services.

**Status:** 🟡 Specified (2027-01-01) — implementation not started; implementation-ready.
Operator-gated on S154-T1 (copyright holder / legal entity confirmation, approval of the
MIT + AGPL + CC BY + reserved-brand stack, DCO/CLA choice, legal review). Code/license
file tasks can start once T1 records the decision; legal advice for entity/trademark
registration stays with the owner.

**Sequencing:** Cross-cutting; touches all repositories (mostly text/config). Do it as one
coordinated pass, ideally after [S149](Sprint-149.md)/[S150](Sprint-150.md) /
[S153](Sprint-153.md) settle shared website pages (`terms.html`, `brand.html`, footer,
`check_site.py`, visual baselines) — license files in code repos can land earlier. T8
(publisher license metadata) touches `playos-tools` + `playos-marketplace`; coordinate with
S152 if `web-verify.yml`/`check_site.py` change. Do **not** relicense third-party/vendored
files or existing MIT-granted files away from MIT without confirming copyright ownership;
see Decisions. No OS/ABI/image behavior change; `playos-refdistro` only adds license
docs/targets and `versions.lock` pin bumps for the committed component repos at close-out.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-*; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-spec/src/sprints/Sprint-144.md` (website trust/legal pages),
`playos-foundation/site/{terms.html,brand.html,governance.html}`,
`playos-foundation/tools/{check_site.py,check-site.sh,web/links.py}`,
`playos-foundation/site/assets/screenshots` and fonts license files,
`playos-tools/docs/THIRD_PARTY_NOTICES.md`, `playos-spec/src/package-format.md` +
`marketplace.md`, `playos-tools/sdk/py/playos_cli/{manifest.py,publish.py}`,
`playos-cloud/daemon/vendor/monocypher/`, `playos-shell/external/*/LICENSE`,
`playos-refdistro/buildroot` (ignored clone; not PlayOS code), and every repo's current
`LICENSE`/SPDX headers (`git -C <repo> grep -n "SPDX-License-Identifier"`).

### State of the world (verified 2027-01-01)

- **No repository has a `LICENSE` or `COPYING` file.** Without one, the default is all
  rights reserved. A repository-level license is missing in all 15 repos.
- **Existing inline SPDX headers are partial and mixed.** Authored source files with
  `SPDX-License-Identifier: MIT` roughly: `playos-shell` 151/180, `playos-platform-api`
  47/66, `playos-refdistro` 27/94, `playos-samples` 16/23, `playos-tools` 17/278,
  `playos-runtime` 7/18, `playos-init` 7/97, `playos-marketplace` 6/42,
  `playos-compositor` 2/35, `playos-cloud` 0/85); `playos-foundation`, `playos-spec`,
  `playos-skills`, `playos-memorymap`, `playos-reference-devices` have 0. Some tracked
  Apache-2.0/other headers are third-party (LVGL/glad etc.) or tests; `playos-spec` has
  two non-code docs with SPDX mentions (`Sprint-53.md`, `wayland-protocol.md`).
- **Third-party licenses exist in place:** vendored fonts (shell + foundation OFL/Ubuntu/
  Space Mono license files), `playos-shell/external/{raylib,plutovg,plutosvg}/LICENSE`,
  `playos-cloud/daemon/vendor/monocypher` (BSD/CC0-style), `playos-marketplace/worker`
  vendored JSON, `playos-tools/docs/THIRD_PARTY_NOTICES.md` (raylib/SDL3/cglm + Buildroot
  note), SDK bundle `licenses/` for raylib/SDL3/cglm, Buildroot itself GPL-2.0 (ignored
  tooling clone, not PlayOS code). `playos-tools/docs/THIRD_PARTY_NOTICES.md` says
  "PlayOS itself is licensed by the PlayOS Foundation" — currently unsupported.
- **Website claims:** `terms.html` §"Open source and licenses" says code/spec/site are
  under "the license that ships with each repository" — no repo ships one;
  `terms.html`/`brand.html` mention trademarks (Linux/ASUS/ROG) but there is no PlayOS
  copyright/trademark license statement or `licenses.html`; `site/assets/fonts` has
  Space Grotesk/IBM Plex license files; `site/assets/screenshots` and `og.png` have no
  license statement.
- **Marketplace/package metadata** has an app-level `license` field for publishers
  (`marketplace.md` metadata; portal detail may display it), while `game-manifest-v1.json`
  / `manifest.py` has no `license` field. Store package licenses are publisher-chosen and
  unrelated to PlayOS code.
- **No CONTRIBUTING/CLA/DCO policy or license CI checks exist**; `playos-foundation/site/governance.html`
  is the governance page (no license/contribution section).
- **Copyright holder is not formally recorded** (no `Copyright (c)` lines in PlayOS
  license files; the Foundation may or may not be an incorporated legal entity).

### Gotchas that will cost hours

- **MIT grants already made cannot be revoked for existing versions.** Files that already
  carry `SPDX-License-Identifier: MIT` stay MIT (and make the MIT choice lowest-friction).
  You may add a repo-root MIT `LICENSE` covering all PlayOS-authored files; do not try to
  move those files to AGPL without confirming copyright ownership/consent. For AGPL server
  repos, classify server directories AGPL-3.0-only and client-only dirs MIT; leave
  third-party file headers untouched and document mixed-license precedence in `NOTICE`.
- **Never relicense third-party/vendored code:** raylib/zlib, SDL3/zlib, cglm/MIT,
  LVGL/MIT, PlutoVG/SVG/MIT, monocypher/BSD-CC0, fonts/OFL-Ubuntu, Buildroot/GPL-2.0,
  JSON/stb-style vendored files and kernel/toolchain components keep their own license
  texts; your license applies only to PlayOS-authored files. Audit `git grep SPDX` and
  vendor directories per repo before editing headers.
- **AGPL-3.0 full text is long (~34 KB)** — commit the complete license text in each AGPL
  repo root; don't paste a URL only (GitHub license detection needs the text). Keep
  `daemon/` (`playos-cloud`) and `worker/` (`playos-marketplace`) MIT via a clear
  directory `LICENSE`/`NOTICE` override and SPDX headers; explain in the repo README that
  server code is AGPL and client/device code is MIT.
- **Commercial license exception requires copyright ownership or a CLA.** External
  contributions to AGPL server repos need a CLA (or an explicit relicensing grant) or you
  cannot offer a proprietary commercial exception/dual license later. MIT repos can use
  DCO sign-off. Write the CLA terms carefully (get owner/legal review, T1) and don't claim
  "PlayOS Foundation" owns copyright unless the entity exists — default to "PlayOS
  contributors" until confirmed.
- **Trademark is separate from copyright:** MIT/AGPL/CC BY do not grant rights to the
  PlayOS name/logo or official Store marks. Keep logo/wordmark/brand assets out of the
  MIT/CC-CONTENT grants; put explicit brand permission in `brand.html`/`TRADEMARKS.md`;
  code forks may not call themselves official PlayOS builds/Store.
- **CC BY 4.0 is for prose/spec, not code:** `playos-spec` prose/markdown CC BY 4.0,
  JSON schemas and code snippets MIT (state in `LICENSE`/`NOTICE`); `playos-memorymap`
  and `playos-reference-devices` docs CC BY 4.0; `playos-foundation` splits code (MIT),
  site prose (CC BY 4.0), and brand assets (reserved policy). Include full CC BY 4.0 text
  or a `LICENSES/` file and a clear README pointer.
- **GitHub license detection:** GitHub reads root `LICENSE`; for AGPL repos with an MIT
  client subdirectory and CC BY docs, put the primary `LICENSE` at root and the override
  files inside the directories (e.g. `daemon/LICENSE`, `worker/LICENSE`); mention in
  `NOTICE` which overrides apply. `README` badge/license section should match.
- **Website claim must become true:** updating `terms.html` to link actual per-repo
  licenses/`licenses.html`; don't leave "license that ships with each repository" until it
  does. `check_site.py` classifies `FULL_PAGES`/sitemap and asserts footer legal links;
  adding `licenses.html` needs `FULL_PAGES`/sitemap/tests/visual baselines updated
  intentionally.
- **SDK bundle and OS source offer:** adding PlayOS `LICENSE`/`NOTICE` to the exported SDK
  requires updating `export-sdk.sh`/`export-sdk-bundle.sh` staging + `check-sdk-docs.sh`
  expectations and an SDK bundle rebuild/check; Buildroot `make legal-info` (source offer
  for GPL/LGPL components) can be heavy — document the target, record what was/wasn't run
  honestly; do not claim legal-info complete without evidence.
- **Publisher license field touches an ABI/schema contract:** `game-manifest-v1.json` is
  SHA-pinned in `playos-tools` (`SCHEMA_SHA256`), samples/manifest validation, golden
  package vectors and `S136` cloud validation; add `license` as an optional/additive
  string (SPDX identifier, ≤200 chars) with schema/pin/golden updates rather than making
  it required for existing games. Store display must handle missing license.
- **One coordinated pass:** touching all 15 repos + spec + memorymap creates many
  independent commits and `versions.lock` pins; use `subsystem: imperative summary`
  commit messages per repo, update `versions.lock` for consumed repos at close-out, and
  do not mix unrelated feature edits into license commits. Preserve any in-flight Lane R /
  S151–S153 working-tree changes.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 154 — Licensing, Contribution Terms and Third-Party Compliance.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-154.md — the complete,
agent-ready spec. Also read the current terms.html/brand.html/governance.html,
playos-tools/docs/THIRD_PARTY_NOTICES.md, package-format.md/marketplace.md, manifest.py,
and inspect each repo's tracked SPDX headers and vendor directories.

WORK ISOLATED: edit each repo's license/notice/README/CONTRIBUTING/CI files, the spec
licensing doc, the foundation licensing page/terms/brand, and the memorymap status/pins.
This is a legal/contract change: do NOT invent a copyright holder/legal entity, alter
third-party licenses, or remove existing MIT grants. Operator task S154-T1 records the
approved holder/stack/CLA-DCO decision; if it is not recorded, stop after drafting the
proposal documents and record T1 as the blocker.

DELIVERABLE: root LICENSE + NOTICE/THIRD_PARTY_NOTICES in all repos per the map (MIT
client/OS/SDK/tools/samples/skills; AGPL-3.0-only servers with MIT daemon/worker
exceptions; CC BY 4.0 docs; reserved brand); SPDX audit/normalization for PlayOS-authored
files; CONTRIBUTING + DCO/CLA; CI license checks; SDK/image third-party notices/legal-info
docs; optional SPDX license in game manifest and Store display; corrected website
licenses/terms/brand + licenses.html; spec licensing contract + Result; pins/STATUS.

FIRST ACTIONS: cd /home/nikmes/playos && for d in playos-*; do git -C "$d" status -sb &&
git -C "$d" log --oneline -3; done, then read the files above. Commit per repo with
`subsystem: imperative summary`, run each repo's checks (go test/ctest/check-site/web-verify
where touched), `tools/check-sprints.sh` + `mdbook build` in playos-spec at close-out.
```

---

## Decisions locked

1. **License map (defaults unless T1 records a different approved holder):**

   | Repos | License | Notes |
   |---|---|---|
   | `playos-init`, `playos-compositor`, `playos-shell`, `playos-runtime`, `playos-platform-api`, `playos-tools`, `playos-samples`, `playos-refdistro` (PlayOS-authored source; Buildroot clone ignored), `playos-skills` | **MIT** | Matches existing SPDX MIT headers; maximum developer/OEM/publisher adoption; template/generated game assets remain the developer's. |
   | `playos-cloud` | **AGPL-3.0-only** at root, **MIT** for `daemon/` (on-device account daemon) | Hosted services stay open; AGPL blocks closed hosted forks; daemon stays device-friendly. |
   | `playos-marketplace` | **AGPL-3.0-only** at root (server, migrations, API, `web/` portal), **MIT** for `worker/` (on-device C store worker) | Same rationale; worker runs on device and links no server code. |
   | `playos-spec`, `playos-memorymap`, `playos-reference-devices` | **CC BY 4.0** for prose/docs; JSON schemas/code snippets **MIT** | Spec remains open and reusable with attribution; implementation is unencumbered. |
   | `playos-foundation` | Site/tool code **MIT**; site prose/docs **CC BY 4.0**; PlayOS name/logo/brand assets **trademark/brand policy only (all rights reserved, permission per `brand.html`/`TRADEMARKS.md`)**; third-party fonts keep OFL/Ubuntu/Space Mono licenses; screenshots/marketing images **CC BY 4.0** unless they contain brand marks (then brand policy) | `LICENSE-NOTICE` explains the split. |
   | Publisher games/Store packages | Publisher-chosen (SPDX `license` metadata) | PlayOS code license does not apply; Store displays the publisher's license. |

   Commercial license exception for AGPL server code is available to OEMs/partners via a
   commercial agreement (requires CLA on AGPL repos, decision 5).
2. **Copyright holder:** default `PlayOS contributors` until T1 confirms whether the PlayOS
   Foundation is a legal entity that owns/holds the copyright; if confirmed, use
   `PlayOS Foundation and contributors` consistently in all LICENSE/NOTICE files. Do not
   invent an entity or registration.
3. **SPDX headers:** every PlayOS-authored source file covered by MIT/AGPL gets
   `SPDX-License-Identifier` with the correct identifier (`MIT` or
   `AGPL-3.0-only`); docs/directories no SPDX. Third-party/vendored files keep their
   existing license headers and are listed in notices; audit and document exceptions
   (`playos-spec` non-code notes, tests with Apache-2.0, etc.) rather than silently
   changing them. New source files in future must carry SPDX (CI check).
4. **DCO for MIT repos; CLA for AGPL server repos.** MIT repos use `Signed-off-by`
   Developer Certificate of Origin; AGPL repos (`playos-cloud`, `playos-marketplace`)
   need a lightweight CLA (contributor grants copyright/relicensing permission so the
   commercial exception remains possible) — CLA text in `CLA.md`/CONTRIBUTING, owner/legal
   review in T1, contribution CI check (DCO sign-off; CLA label/checkbox accepted for
   AGPL repos). No copyright assignment required.
5. **Trademark/brand policy:** PlayOS name, wordmark, play-button mark and official Store
   identity are not licensed by MIT/AGPL/CC BY; `playos-foundation/site/brand.html` +
   `TRADEMARKS.md` define allowed nominative/factual use and brand/asset permission;
   forks must not imply official PlayOS/Store status. Registration is parked (operator,
   legal).
6. **Third-party/SDK/image compliance is in scope:** all PlayOS repos carry a
   `THIRD_PARTY_NOTICES.md`/`NOTICE` listing bundled components with their licenses (or a
   pointer to it); SDK export stages the PlayOS LICENSE/NOTICE + third-party license files
   and verifies them; `playos-refdistro` documents Buildroot `make legal-info`/source
   offer (full run/archival parked if build artifacts unavailable); no third-party
   license is changed or omitted.
7. **Publisher license metadata is additive:** add an optional SPDX `license` string to
   `game-manifest-v1.json` + validator + docs + sample manifests (existing games remain
   valid); publish carries it to app metadata; Store detail shows it when present (with a
   "not specified" fallback). Schema SHA pin/golden vectors updated, tests green.
8. **No behavior change:** no runtime source logic changes; only license/notice/CI/docs/
   metadata/tests and schema additions. `versions.lock` pins are bumped at close-out for
   the repos whose commits changed; an image/SDK rebuild is needed only to carry the new
   license files into artifacts (record whether done/parked honestly).

---

## Design

### Per-repo file layout

- **MIT repos:** `LICENSE` (MIT full text with copyright line), `NOTICE` (copyright +
  third-party pointer + optional `THIRD_PARTY_NOTICES.md`), README "License" section,
  SPDX headers on PlayOS-authored source; `playos-refdistro` notes Buildroot/toolchain
  components are upstream-licensed (not covered by MIT) and points to
  `THIRD_PARTY_NOTICES.md`.
- **AGPL server repos:** root `LICENSE` (AGPL-3.0-only full text), `NOTICE` explaining
  root AGPL vs directory overrides, `daemon/LICENSE` / `worker/LICENSE` (MIT) + SPDX
  headers, `THIRD_PARTY_NOTICES.md` (monocypher/vendored JSON/etc.), README/AGENTS license
  note; `CLA.md`/CONTRIBUTING CLA section.
- **Docs repos:** `playos-spec` `LICENSE`/`LICENSE-CC-BY-4.0` + `NOTICE` (prose CC BY 4.0,
  schemas/snippets MIT, third-party references); `playos-memorymap` and
  `playos-reference-devices` CC BY 4.0 `LICENSE`; README links.
- **Foundation:** `LICENSE` (MIT code) + `LICENSE-CONTENT` (CC BY 4.0 prose/screenshots)
  + `TRADEMARKS.md`/brand policy + `NOTICE` (third-party fonts/screenshots, brand
  reserved); `site/{licenses.html,terms.html,brand.html,governance.html}` updated;
  `check_site.py` `FULL_PAGES`/sitemap/links/visual baseline updates; `licenses.html`
  lists the stack, links to repo LICENSEs, source offer/third-party notices, trademark
  policy, and the AGPL commercial-exception contact.

### Brand, distribution and agreement boundary

The license files/`licensing.md`/brand policy must state the boundary explicitly:
- **Users install/build PlayOS free** (no agreement/charge for personal devices).
- **Code licenses (MIT/AGPL) do not grant trademark/brand/Store rights, and do not stop
  anyone from porting, redistributing or preinstalling PlayOS on hardware** — subject to
  keeping PlayOS MIT/NOTICE/third-party notices, satisfying GPL/LGPL/Buildroot source-offer
  obligations, removing/rebranding PlayOS name/logo/boot marks, not claiming “PlayOS
  official/Verified/Certified/endorsed”, and not using the official PlayOS Store/
  PlayOSUniverse services or PlayOS production signing keys without a separate agreement.
- **Agreements are required for** PlayOS logo/name official marketing, PlayOS Verified/
  Certified marks/badges, official Store/cloud preload/integration, PlayOS production
  signing/Secure Boot keys, official support/compliance claims, or a closed hosted fork of
  AGPL server code (commercial license exception). Detail/templates live in S155 legal docs
  and S157 `device-certification.md`; `licensing.md`/`brand.html`/`TRADEMARKS.md`/`terms.html`
  link the boundary and the contact (`hello@playos.dev`/`publishers@playos.dev`).

### Contribution and CI checks

- Shared template (`playos-foundation/docs/contributing.md` or per-repo `CONTRIBUTING.md`
  generated/pointed): DCO sign-off requirement (`git commit -s`), commit/PR rules, CLA for
  AGPL repos, where to report security issues, license header rule for new files.
- CI checks per repo (existing workflows/scripts where present): root `LICENSE` exists and
  matches the policy map; `THIRD_PARTY_NOTICES.md`/`NOTICE` exist; PlayOS-authored
  `*.c/h/go/py/sh` changed/new files include SPDX; DCO sign-off on PR commits (`git log
  --format=%B` `Signed-off-by` check) for MIT repos; CLA required label/check for AGPL
  repos (document if manual). A small reusable `scripts/check-license.sh` can be copied or
  invoked per repo; document in `licensing.md`.
- GitHub license detection sanity: README badge/section names the license and links
  `LICENSE`.

### Third-party, SDK and image

- Expand `playos-tools/docs/THIRD_PARTY_NOTICES.md` (remove the unsupported "licensed by
  the PlayOS Foundation" claim; state PlayOS's license + third-party notices).
- `export-sdk.sh`/`export-sdk-bundle.sh` copy PlayOS LICENSE/NOTICE + existing
  `licenses/` into the SDK bundle (`sdk/`); `check-sdk-docs.sh`/manifest verify license
  files present; run a local SDK export/check if feasible (CI run may be parked).
- `playos-refdistro`: document `make legal-info` (Buildroot) + source-offer URL/process
  in README/docs/recipe; add `scripts/check-legal-info.sh` (or doc check) validating
  legal-info outputs/manifest when available; full legal-info archive/source tarball is
  parked if image outputs are absent.
- `playos-marketplace`/`playos-cloud` README/AGENTS/deploy docs mention AGPL boundary and
  commercial exception contact.

### Publisher license metadata (T8)

- `game-manifest-v1.json` (`playos-tools/sdk/schemas` + `playos-spec/schemas` mirror) adds
  optional `"license"` (string, SPDX expression, ≤200 chars); validator/`manifest.py`
  accepts/validates; bundled schema SHA pin + golden package vectors updated deliberately;
  `playos-samples`/templates add `"license": "MIT"` (or appropriate) where they are
  MIT-licensed; `playos publish`/marketplace metadata maps manifest license into app
  metadata when the publisher did not set one; Store portal detail displays
  `license` (fallback "License not specified") with tests; docs updated.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | `src/licensing.md` contract (map, copyright, SPDX, DCO/CLA, brand, publisher metadata, third-party/source offer), SUMMARY/AGENTS, this sprint + Result/roadmap/STATUS |
| `playos-foundation` | `LICENSE`/`LICENSE-CONTENT`/`TRADEMARKS.md`/`NOTICE`, `site/licenses.html` + `terms.html`/`brand.html`/`governance.html`, checker/sitemap/footer/visual baselines, CONTRIBUTING/docs |
| `playos-init`, `playos-compositor`, `playos-shell`, `playos-runtime`, `playos-platform-api`, `playos-tools`, `playos-samples`, `playos-refdistro`, `playos-skills` | MIT `LICENSE`/`NOTICE`, README/AGENTS license section, SPDX audit/headers, third-party notices, CI license check where workflow exists |
| `playos-cloud`, `playos-marketplace` | root AGPL-3.0-only `LICENSE` + `NOTICE` + MIT `daemon/`/`worker/LICENSE` + SPDX/CLA/README, third-party notices, CI license/CLA checks; marketplace metadata display (T8) |
| `playos-memorymap`, `playos-reference-devices` | CC BY 4.0 `LICENSE` + README note + new-file rule (memorymap recipe/STATUS at close-out) |
| `playos-tools` (schema/publish) | publisher `license` manifest field/schema pin/golden vectors/docs (with `playos-samples`/`playos-marketplace`); SDK export license staging + check |

All 15 repos get a coordinated commit; no behavior code changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S154-T1 | **Operator (human/legal):** confirm copyright holder/legal entity (`PlayOS contributors` vs `PlayOS Foundation and contributors`), approve the MIT + AGPL-3.0-only (servers) + MIT client exceptions + CC BY 4.0 docs + reserved brand stack, approve DCO-for-MIT / CLA-for-AGPL policy, trademark wording/registration decision and legal review; record decisions in the sprint Result/licensing doc | operator (legal/owner) | not started |
| S154-T2 | Write `playos-spec/src/licensing.md` contract (repo map, copyright, SPDX rule, DCO/CLA, brand/trademark, publisher metadata, third-party + source offer, CI checks), add SUMMARY link/AGENTS pointers; update `terms.html` policy wording plan; `check-sprints`/mdbook | `playos-spec` | not started |
| S154-T3 | MIT repos pass: add `LICENSE`/`NOTICE`/`THIRD_PARTY_NOTICES.md` + README/AGENTS license sections, audit SPDX headers and add them to PlayOS-authored files in `playos-init`, `playos-compositor`, `playos-shell`, `playos-runtime`, `playos-platform-api`, `playos-tools`, `playos-samples`, `playos-refdistro`, `playos-skills`; add CI license check where workflows exist | those 9 repos | not started |
| S154-T4 | AGPL server repos + client exceptions: `playos-cloud` and `playos-marketplace` root `LICENSE` (AGPL-3.0-only), `NOTICE`, MIT `daemon/LICENSE`/`worker/LICENSE`, SPDX audit/headers, `THIRD_PARTY_NOTICES.md`, `CLA.md`/README/AGENTS, CI license/CLA check; verify `go test`/ctest unchanged | `playos-cloud`, `playos-marketplace` | not started |
| S154-T5 | Docs/foundation licensing: CC BY 4.0 + LICENSE/NOTICE for `playos-spec`, `playos-memorymap`, `playos-reference-devices`; `playos-foundation` code/content/brand split (`LICENSE`, `LICENSE-CONTENT`, `TRADEMARKS.md`, `NOTICE`), `site/licenses.html`, `terms.html`/`brand.html`/`governance.html` updates, `check_site.py`/sitemap/footer/links/visual baselines; run site/web checks | `playos-spec`, `playos-memorymap`, `playos-reference-devices`, `playos-foundation` | not started |
| S154-T6 | Governance/contributor terms: CONTRIBUTING/DCO instructions for MIT repos, CLA terms/process for AGPL repos, security/contribution links, DCO/CLA/license CI checks; update governance.html; `playos-skills`/`playos-foundation` templates if applicable | `playos-foundation`, code repos | not started |
| S154-T7 | Third-party/SDK/image compliance: expand `THIRD_PARTY_NOTICES.md`; SDK export copies PlayOS LICENSE/NOTICE + third-party license files + check; `playos-refdistro` `make legal-info`/source-offer docs + check; verify notices against vendored dirs (`raylib`, `plutovg`, `plutovsg`, `lvgl`, `monocypher`, fonts, vendored JSON) | `playos-tools`, `playos-refdistro` | not started |
| S154-T8 | Publisher/game license metadata: additive optional SPDX `license` in manifest schema (both schema copies + SHA pin + golden vectors) + validator/tests/docs + sample/template manifests; publish → marketplace app metadata; Store detail display + tests (fallback when absent) | `playos-tools`, `playos-samples`, `playos-marketplace`, `playos-foundation` | not started |
| S154-T9 | Close-out: Result evidence, repo/license checks summary, spec/roadmap/SUMMARY status, `versions.lock` pin bumps for committed component repos, memorymap STATUS/pins/new-file policy note, root AGENTS license note; commit/push each repo | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Every one of the 15 PlayOS repositories has a root `LICENSE` matching the policy map
   (MIT; AGPL-3.0-only for `playos-cloud`/`playos-marketplace` with MIT `daemon/`/`worker/`
   override; CC BY 4.0 + MIT-schema split for `playos-spec`; CC BY 4.0 for
   `playos-memorymap`/`playos-reference-devices`; foundation code/content/brand split),
   a `NOTICE`/`THIRD_PARTY_NOTICES.md` where applicable, and a README/AGENTS license
   section; `licensing.md` maps every repo consistently.
2. PlayOS-authored source files across the code repos carry correct SPDX headers (`MIT` or
   `AGPL-3.0-only` / directory override); third-party/vendored files keep their original
   headers; every exception is documented; no existing MIT grant is removed without owner
   confirmation.
3. `CONTRIBUTING` terms exist for every repo (DCO sign-off in MIT repos; CLA required for
   AGPL repos with CLA text/process and commercial-exception contact); CI/check scripts
   fail when root LICENSE/NOTICE/SPDX/DCO/CLA requirements are missing, and pass on the
   licensed tree.
4. Third-party compliance: `THIRD_PARTY_NOTICES.md` accurately covers raylib/SDL3/cglm/
   LVGL/PlutoVG/SVG/monocypher/fonts/Buildroot with no unsupported PlayOS-license claims;
   SDK export bundle includes PlayOS LICENSE/NOTICE + third-party license files and its
   check passes; `playos-refdistro` documents `make legal-info`/source offer (run/parked
   recorded honestly).
5. `playos-spec/src/licensing.md` is the source of truth (map, copyright, SPDX rule,
   DCO/CLA, brand/trademark, publisher metadata, source offer) and is linked from
   SUMMARY/site; `terms.html` now links real licenses and no longer claims a non-existent
   per-repo license; `brand.html`/`TRADEMARKS.md` state brand/trademark is not granted by
   the code/doc licenses and publish the distribution/agreement boundary (free user
   install; unofficial redistribution permitted under MIT/AGPL with notices/no marks/no
   official services; agreements for logo/Verified/Certified/official Store/cloud/PlayOS
   signing/support); `licenses.html` live on `playos.dev` with the stack/links and
   check-site/web-verify/visual baselines green.
6. Publisher license metadata: optional SPDX `license` accepted/validated in the game
   manifest (both schema copies + pin/golden vectors + tests green), sample/template
   manifests updated, publish carries it into app metadata, Store detail shows it with a
   fallback; existing manifests remain valid.
7. No runtime behavior change: repo test suites (`go test`, `ctest`, SDK tests,
   `check-site.sh`, `check-web-tokens.sh`, checker) pass as before; `versions.lock` pins
   updated for the committed component repos; `check-sprints.sh`/`mdbook build` pass; spec
   Result/roadmap/SUMMARY and memorymap STATUS/pins updated.
8. No secrets/personal data; no false copyright holder; no third-party relicense; legal
   review/registration tasks are recorded (T1) rather than silently assumed.

---

## Test Strategy

- **License/notice static checks:** per-repo CI/script checks for `LICENSE`/`NOTICE` presence
  and identifiers, SPDX header coverage for PlayOS-authored source, third-party notice
  coverage, DCO/CLA policy files; run across all 15 repos and record a summary matrix in the
  Result.
- **Existing test suites:** run `go test ./...` (`playos-cloud`, `playos-marketplace`),
  relevant `ctest` (init/shell/runtime/platform-api; no C source behavior changed),
  `playos-tools` SDK tests/`check-sdk-docs.sh`, `playos-foundation` `check-site.sh`,
  `check-web-tokens.sh`, `web-verify`, `playos-spec` `check-sprints.sh`/`mdbook build`.
- **SDK bundle check:** local export/bundle check confirms PlayOS LICENSE/NOTICE + third-party
  licenses staged; CI bundle run may be parked honestly.
- **Metadata/schema:** JSON schema validation, validator tests, golden package vectors,
  publish→metadata→portal display tests.
- **No QEMU/device/ROG Ally testing** — no runtime/OS code path changes; `legal-info`
  run/archive is documented/parked per build availability.

---

## Risks

| Risk | Mitigation |
|---|---|
| Wrong copyright holder / entity claim | T1 owner/legal confirmation; default "PlayOS contributors" until confirmed; no invented entity |
| Relicensing existing MIT files or third-party code | Audit existing SPDX before edits; keep MIT grants; never touch vendor headers; document overrides/exceptions |
| AGPL commercial exception unenforceable without CLA | CLA for AGPL repos + contribution gate; record in licensing.md; legal review |
| Trademark ambiguity for forks/OEMs | Separate `TRADEMARKS.md`/brand policy; code licenses explicitly exclude marks; official Store/certification distinctions documented |
| CI license checks break existing pipelines | Add checks to repo CI with clear messages; run all suites; document exceptions; avoid runtime/build-tool changes |
| Website legal claims/check breaks (FULL_PAGES/sitemap/visual) | Update `check_site.py`/sitemap/links/baselines deliberately; wait for S149/S150/S153 page changes; verify live once deployed |
| SDK/image compliance incomplete (Buildroot `legal-info` heavy) | Document target/source offer; run where artifacts exist; record parked honestly; never claim completion without output |
| Publisher schema change breaks games/CI | Optional additive field, schema pin/golden vector updates, backwards-compatible validation/tests; publish fallback |
| Cross-repo coordination/pins drift | Single coordinated pass; per-repo commits with consistent message; bump `versions.lock` at close-out; verify no unrelated changes |
| Legal advice not provided | State clearly that implementation follows owner-approved policy and recommend qualified legal review for entity/trademark/CLA texts |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
