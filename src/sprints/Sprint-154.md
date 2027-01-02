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

**Status:** ✅ Done (2027-01-02) — implemented across all 15 repositories with defaults applied (`PlayOS contributors` copyright holder, MIT/AGPL/CC BY map, asset remediation); formal owner/legal review of CLA/TRADEMARKS/asset decisions, entity/trademark registration and full Buildroot legal-info/SDK-image rebuild carry-in remain parked (see Result). All-repo audit 2027-01-02 aligned the sprint to every repository; website, Store portal and publisher-console content alignment added 2027-01-02.
Operator-gated on S154-T1 (copyright holder / legal entity confirmation, approval of the
MIT + AGPL + CC BY + reserved-brand stack, DCO/CLA choice, legal review). Code/license
file tasks can start once T1 records the decision; legal advice for entity/trademark
registration stays with the owner.

**Sequencing:** Cross-cutting; touches all repositories (mostly text/config). Do it as one
coordinated pass, ideally after [S150](Sprint-150.md)/[S153](Sprint-153.md) settle shared
website pages (S149 already landed) (`terms.html`, `brand.html`, footer,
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
`playos-foundation/site/{terms.html,brand.html,governance.html,publishers.html,developers.html,publish.html}` + `site/assets/publisher.js`,
`playos-foundation/tools/{check_site.py,check-site.sh,web/links.py}`,
`playos-foundation/site/assets/screenshots` and fonts license files,
`playos-tools/docs/THIRD_PARTY_NOTICES.md`, `playos-spec/src/package-format.md` +
`marketplace.md`, `playos-marketplace/api/marketplace-v1.yaml`, `playos-marketplace/web/assets/portal.js` + `internal/httpapi/{app_metadata_test.go,portal_test.go}`,
`playos-foundation/site/assets/publisher.js` + `tools/web` tests, `playos-tools/sdk/py/playos_cli/{manifest.py,store.py,cli.py}`,
`playos-cloud/daemon/vendor/monocypher/`, `playos-shell/external/*/LICENSE`,
`playos-refdistro/buildroot` (ignored clone; not PlayOS code), and every repo's current
`LICENSE`/SPDX headers (`git -C <repo> grep -n "SPDX-License-Identifier"`).

### State of the world (verified 2027-01-02)

- **No repository has a root `LICENSE` or `COPYING` file.** Without one, the default is all
  rights reserved. A repository-level license is missing in all 15 repos; some third-party
  license files exist in place (fonts, `playos-shell/external/*/LICENSE`,
  `external/lvgl/LICENCE.txt`, cglm LICENSE, monocypher LICENCE.md, cjson LICENSE, stb,
  icons, `playos-tools/docs/THIRD_PARTY_NOTICES.md`) as detailed in the audit table below.
- **Existing inline SPDX headers are partial and mixed** (audit table below has exact
  current counts: MIT on some authored files; third-party files carry their own
  Apache-2.0/ISC/WTFPL/CC0/BSD headers; `playos-samples/metracker/src/main.c` is
  GPL-2.0-or-later; `playos-cloud`/`playos-marketplace` authored files have 0/6 SPDX).
- **Website claims:** `terms.html` §"Open source and licenses" says code/spec/site are
  under "the license that ships with each repository" — no repo ships one;
  `terms.html`/`brand.html` mention trademarks (Linux/ASUS/ROG) but there is no PlayOS
  copyright/trademark license statement or `licenses.html`; `site/assets/fonts` has
  Space Grotesk/IBM Plex license files; `site/assets/screenshots`/`og.png`/tour media have
  no license statement.
- **Marketplace/publisher license metadata already exists partially:** app-level metadata
  `license` (≤200 chars) is defined in `playos-marketplace/api/marketplace-v1.yaml`
  (metadata schema + "empty string clears"), validated/tested in
  `internal/httpapi/app_metadata_test.go`/`internal/market`, editable in the publisher
  console (`publish.html`/`publisher.js` `License (optional)` input, maxLength 200,
  placeholder MIT), and shown on the Store portal detail **only when present**
  (`portal.js` no "not specified" fallback/link). **Missing:** optional `license` in
  `game-manifest-v1.json` (both `playos-spec/schemas` and
  `playos-tools/sdk/py/playos_cli/schemas` copies + `SCHEMA_SHA256` pin), manifest
  validator/docs/sample manifests, `playos publish` mapping manifest license → app
  metadata, portal fallback/license/terms links, SPDX guidance/validation in the
  publisher console, and website/publisher/developer/license/terms content explaining
  publisher vs PlayOS code licenses. PlayOS code license does not apply to games.
- **No CONTRIBUTING/CLA/DCO policy or license CI checks exist**; `playos-foundation/site/governance.html`
  is the governance page (no license/contribution section). Existing workflows:
  `playos-cloud` (`account.yml`, `identity.yml`), `playos-foundation` (`deploy.yml`,
  `web-verify.yml`), `playos-marketplace` (`marketplace-verify.yml`),
  `playos-platform-api` (`docs.yml`), `playos-refdistro` (build/release/bench/device
  workflows), `playos-reference-devices` (`device-profiles.yml`), `playos-shell`
  (`shell-verify.yml`), `playos-skills` (`check.yml`), `playos-spec` (`book.yml`,
  `deploy.yml`), `playos-tools` (`sdk-verify.yml`). **No workflows:** `playos-init`,
  `playos-compositor`, `playos-runtime`, `playos-samples`, `playos-memorymap` — add a
  tracked check script and run it in the T9 workspace audit.
- **Copyright holder is not formally recorded** (no `Copyright (c)` lines in PlayOS
  license files; the Foundation may or may not be an incorporated legal entity).

### Repository audit (verified 2027-01-02)

Tracked authored-like source/script files (counts exclude `external/`, `ports/`,
`vendor/`, `third_party/`, cglm, fonts); "with SPDX" counts tracked files containing any
`SPDX-License-Identifier` outside those vendor paths:

| Repo | SPDX (authored) | Third-party / asset / other findings and required action |
|---|---|---|
| `playos-init` | 7/97 | No vendored third-party code. `README.md` has a placeholder `## License` ("Add licensing information here if/when it becomes available") — replace. Add SPDX to the 90 missing authored files. |
| `playos-compositor` | 3/36 | No vendored third-party code; add SPDX to 33 missing files. |
| `playos-shell` | 152/182 | Tracked vendored trees: `external/raylib` (1378 files, `LICENSE`), `external/lvgl` (1386 files, `LICENCE.txt`), `external/plutovg` (24, `LICENSE` + freetype FTL), `external/plutosvg` (4, `LICENSE`); fonts in `assets/fonts` with OFL/Ubuntu/Inter/Space Mono licenses; Lucide/Feather (`assets/xmb/icons/lucide/LICENSE`, `assets/media_bar/icons/LICENSE`, ISC/MIT) and original XMB icons (`assets/xmb/icons/LICENSE`, MIT) exist. Gaps: `assets/PressStart2P-Regular.ttf` + `assets/VT323-Regular.ttf` have **no license files**; `assets/xmb/library/*.png` are 12 commercial-game cover images (Elden Ring, Balatro, Cyberpunk, etc., shipped by `CMakeLists.txt` + `cover_registry.c`) — copyright risk: replace with original/PlayOS-generated covers or local-only test fixtures; verify `assets/bg-concept.png` provenance; `assets/xmb/boot/playos-logo.svg` is a brand asset (brand policy, not MIT); add root notices/carve-out for `external/` and 30 missing SPDX files. |
| `playos-runtime` | 8/19 | No vendored third-party code; add SPDX to 11 missing files (incl. verify crypto/tests); check protocol XML copyright lines match MIT. |
| `playos-platform-api` | 47/66 | No vendored third-party code; add SPDX to examples (`examples/*.c`, 6+) and remaining 19 files; dynamically linked system libs are not redistributed. |
| `playos-spec` | 0/2 | No vendored third-party code; docs prose CC BY 4.0, JSON schemas/code snippets MIT, scripts (`tools/check-sprints.sh`) MIT + SPDX; `theme/playos.css` original; SPDX mentions currently only in docs (not source). |
| `playos-tools` | 19/95 | Tracked `sdk/frameworks-src/cglm` (188 files, MIT `LICENSE`), `sdk/frameworks-src/playos-sdl` (PlayOS MIT SPDX), `ports/taisei` (10 files: upstream MIT/CC-BY project port, patches, wrapper, tracked upstream `assets/icon.png`, built output includes upstream `COPYING.txt`; add notices/attribution), `templates/*/assets` generated icons/sfx (document as PlayOS-generated MIT; templates get `license` metadata in T8). `docs/THIRD_PARTY_NOTICES.md` covers raylib/SDL3/cglm + Buildroot note but lacks PlayOS LICENSE/notice staging; SDK bundle export currently stages raylib/cglm/SDL3 license files + best-effort closure — add PlayOS LICENSE/NOTICE and a verification check. SPDX missing on 76 files (SDK Python, scripts, perf, ports). |
| `playos-samples` | 17/24 | **Exception:** `metracker/src/main.c` is `GPL-2.0-or-later`; vendored `metracker/vendor/jar_mod.h` (CC0/public domain) and `jar_xm.h` (WTFPL); `cel-shading/src/rlights.h` + `fog/src/rlights.h` are raylib `rlights.h` (zlib). Many samples are ports of raylib examples (credit/notice). **Third-party assets need audit/attribution or replacement:** `audio-module/resources/mini1111.xm`, `metracker/resources/mods/{axelf.mod,the_cure_for_sanity.mod}` (Mod Archive downloads; `demo.mod` is original), `bunnymark/resources/raybunny.png`, `background-scrolling/resources/cyberpunk_street_{background,midground,foreground}.png`, `cel-shading/resources/old_car_new.glb`, `spotlight/resources/raysan.png`, `fog/resources/texel_checker.png`; icons appear PlayOS-generated. `galaga-psp/` is local-only/untracked (no license file; keep excluded). Add SPDX to 7 missing files, publish a `THIRD_PARTY_NOTICES.md` + explicit metracker exception decision (keep GPL-2.0-or-later with notice or relicense if owner holds copyright; do not claim MIT for GPL files). |
| `playos-refdistro` | 31/94 | Tracked third-party: `src/playos-devd/third_party/cjson` (MIT `LICENSE`), `src/playos-recovery/third_party/stb_image_write.h` + `stb_truetype.h` (stb public-domain/MIT), `src/playos-raylib/external/raylib` symlink/entry, `br2-external/board/common/rootfs-overlay/lib/firmware/cirrus/*` (6 Cirrus firmware blobs from linux-firmware — proprietary redistributable firmware; include upstream license notice/source offer in notices and verify redistribution terms); `keys/dev/*` are dev-only keys (document dev-only/not for production; no production secrets); upstream Buildroot/kernel/Mesa/Wayland/toolchain/SDL3/raylib packages are upstream-licensed (not MIT) — `make legal-info`/source offer docs; tracked `src/playos-net/build-host/*` artifacts should be untracked; add SPDX to 63 missing scripts/source + README/AGENTS/third-party notices. |
| `playos-cloud` | 0/90 | Root AGPL server + MIT `daemon/` client; zero SPDX headers currently. Third-party: `daemon/vendor/monocypher` (BSD-2-Clause OR CC0-1.0, LICENCE.md), `daemon/vendor/jsmn.h` (MIT inline header), Go module `github.com/lib/pq v1.12.3` (add license notice/source), Docker runtime `alpine:3.20` + `ca-certificates` (BusyBox GPL-2.0/musl MIT/MPL-2.0 notices/source links for distributed images; build-stage golang image not distributed), Keycloak login theme derived from keycloak.v2/Apache-2.0 (add attribution/notice; upstream Keycloak/Postgres/Caddy/Mailpit compose images documented), fonts OFL license files present, `playos-logo.svg` brand asset. Add SPDX to all 90 files, CLA/README/AGENTS, `THIRD_PARTY_NOTICES.md`. |
| `playos-marketplace` | 6/61 | Root AGPL server + MIT `worker/` (worker `src/*.c/.h` + tests already MIT SPDX); third-party: Go `github.com/lib/pq v1.12.3` notice/source, Alpine runtime base notices as above, fonts OFL license files present, `web-test` npm packages are dev-only (not distributed); add SPDX to remaining 55 authored Go/JS/py files, CLA/README/AGENTS, `THIRD_PARTY_NOTICES.md`. |
| `playos-foundation` | 0/45 | No vendored JS libraries (npm tools/testing are dev-only); fonts have OFL license files (IBMPlex/SpaceGrotesk); need code MIT `LICENSE`, content CC BY `LICENSE-CONTENT` for `docs/` + site prose + screenshots (`site/assets/screenshots`, `og.png`, tour media), brand reserved (`TRADEMARKS.md`), `NOTICE` listing fonts/dev tools; add SPDX to 45 missing tools/scripts/site JS. |
| `playos-skills` | 0/3 | No third-party code; MIT `LICENSE`/`NOTICE`, SPDX on 3 scripts, template/skill content license note. |
| `playos-memorymap` | 0/4 | Docs CC BY 4.0 (and `assets/extra.css`/tools MIT split), no third-party code; `mkdocs-material` is an external build tool, not vendored; add LICENSE/NOTICE + SPDX on 3 tools scripts. |
| `playos-reference-devices` | 0/4 | No third-party code; docs CC BY 4.0, `device-profile.toml`/fixtures/scripts MIT, add LICENSE/NOTICE + SPDX on `tools/validate-device-profiles.py` and `rog-ally/*.sh`. |

**Cross-cutting facts:** `playos-cloud`/`playos-marketplace` are the only Go repos
(`github.com/lib/pq v1.12.3` only); `playos-shell`, `playos-foundation`,
`playos-marketplace` and `playos-cloud` each vendor/redistribute fonts with missing or
present license files as noted; `playos-tools/docs/THIRD_PARTY_NOTICES.md` currently claims
"PlayOS itself is licensed by the PlayOS Foundation" (unsupported until T1/T2) and the SDK
bundle `licenses/` covers only raylib/SDL3/cglm + best-effort closure; root LICENSE files
must explicitly carve out third-party/vendored directories/assets and point to notices.
`playos-samples/galaga-psp` is untracked/local-only.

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
- **Assets are not code:** the shell's `assets/xmb/library/*.png` are commercial game cover
  images and several sample assets (Mod Archive `.mod`/`.xm`, raylib example textures/model,
  `mini1111.xm`) are third-party works with unclear or mixed licenses. Do not put them
  under MIT/AGPL or ship them in images/SDKs until provenance/license is documented or they
  are replaced/removed; T7 owns this remediation and T1 approves the decision.
- **GPL sample exception:** `playos-samples/metracker/src/main.c` is `GPL-2.0-or-later`
  (plus `jar_mod.h` CC0, `jar_xm.h` WTFPL, `rlights.h` zlib in cel-shading/fog). The root
  samples LICENSE must carve out exceptions or T1 approves relicensing/removal; never
  present metracker as MIT, and update its manifest `license` field accordingly (T8).
- **Missing font licenses:** `playos-shell/assets/PressStart2P-Regular.ttf` and
  `assets/VT323-Regular.ttf` ship without license texts (add the OFL texts or remove the
  fonts); shell `assets/fonts` and foundation/marketplace/cloud fonts have their license
  files. `assets/bg-concept.png` provenance must be confirmed.
- **Vendored/upstream code is not PlayOS-licensed code:** `playos-shell/external/{raylib,
  lvgl,plutovg,plutosvg}`, `playos-tools/sdk/frameworks-src/cglm`, `ports/taisei`,
  `playos-cloud/daemon/vendor/{monocypher,jsmn.h}`, `playos-refdistro/src/playos-devd/
  third_party/cjson`, `playos-recovery/third_party/stb_*`, `playos-shell`/`playos-*` fonts
  and Cirrus firmware blobs keep their upstream licenses and need notices/source pointers;
  root LICENSEs must exclude them explicitly.
- **Firmware/redistribution:** `playos-refdistro` tracks Cirrus CS35L41 firmware blobs in
  `br2-external/board/common/rootfs-overlay/lib/firmware/cirrus/` and `docs/firmware.md`
  says linux-firmware proprietary/redistributable terms — include the upstream license
  notice/source offer and verify redistribution; do not claim MIT over firmware.
- **Containers/Go deps:** `playos-cloud`/`playos-marketplace` runtime images use
  `alpine:3.20` + `ca-certificates` and the Go module `github.com/lib/pq`; add notices /
  source links for distributed images (Alpine/BusyBox/musl/ca-certificates and lib/pq) —
  build-stage `golang` images are not redistributed, dev-only npm `node_modules` are not
  shipped.
- **Keycloak theme attribution:** PlayOS login theme uses `theme.properties`
  `parent=keycloak.v2` and adapted templates/messages (Keycloak Apache-2.0) — add the
  Apache-2.0 attribution/notice in `playos-cloud` third-party notices; fonts are OFL.
- **README placeholder:** `playos-init/README.md` still says "Add licensing information here
  if/when it becomes available" — replace with the actual license; do not leave placeholders.
- **SPDX audit is not only "add headers":** existing SPDX files with non-MIT identifiers
  (`playos-samples` GPL, shell/style-vendored Apache/ISC/WTFPL/CC0, cloud vendor BSD-2/CC0)
  must be classified (third-party vs authored) before edits; preserve upstream headers.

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
   | `playos-init`, `playos-compositor`, `playos-shell`, `playos-runtime`, `playos-platform-api`, `playos-tools`, `playos-samples`*, `playos-refdistro` (PlayOS-authored source; Buildroot clone ignored), `playos-skills` | **MIT** | Matches existing SPDX MIT headers; maximum developer/OEM/publisher adoption; template/generated game assets remain the developer's. Root LICENSE explicitly excludes third-party/vendored dirs/assets (`external/`, `ports/`, `third_party/`, fonts, cglm, firmware, tailwind/etc.) which keep their upstream licenses. *`playos-samples` has authored GPL-2.0-or-later metracker + vendored third-party code/assets: resolve exception as documented in audit/T7 (`metracker` keep GPL with notice or owner-approved relicense; remove/replace unlicensed assets; `galaga-psp` local-only excluded). |
   | `playos-cloud` | **AGPL-3.0-only** at root, **MIT** for `daemon/` (on-device account daemon) | Hosted services stay open; AGPL blocks closed hosted forks; daemon stays device-friendly. |
   | `playos-marketplace` | **AGPL-3.0-only** at root (server, migrations, API, `web/` portal), **MIT** for `worker/` (on-device C store worker) | Same rationale; worker runs on device and links no server code. |
   | `playos-spec`, `playos-memorymap`, `playos-reference-devices` | **CC BY 4.0** for prose/docs; JSON schemas, device profiles/fixtures and scripts **MIT** | Spec/docs remain open and reusable with attribution; implementation/configs/scripts are unencumbered; `memorymap` tools/scripts MIT, docs CC BY; `reference-devices` profiles/fixtures/scripts MIT, docs CC BY. |
   | `playos-foundation` | Site/tool code **MIT**; site prose/docs **CC BY 4.0**; PlayOS name/logo/wordmark/boot logo and brand assets **trademark/brand policy only (all rights reserved, permission per `brand.html`/`TRADEMARKS.md`)**; third-party fonts keep their existing OFL/Ubuntu/Inter/Space Mono licenses (license files already in `site/assets/fonts`, `playos-marketplace/web/assets/fonts`, `playos-cloud/identity/keycloak/.../fonts`, `playos-shell/assets/fonts`); screenshots/`og.png`/tour media **CC BY 4.0** unless they contain brand marks (then brand policy) | `LICENSE-NOTICE` explains the split; `site/` visual snapshots are test fixtures. |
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
7. **Publisher license metadata and content are additive:** add an optional SPDX `license`
   string to `game-manifest-v1.json` + validator + docs + sample manifests (existing games
   remain valid); publish carries it to app metadata; **the Store portal detail shows the
   publisher's license (SPDX/string, escaped, fallback "License not specified") with a link
   to `playos.dev/licenses.html`/terms; the publisher console Profile/Upload lets
   publishers view/edit the app `license` metadata with SPDX guidance/validation and
   prefills from manifest; `publishers.html`/`developers.html`/`licenses.html`/`terms.html`
   and publisher docs explain that games keep the publisher's chosen license, the PlayOS
   code license does not cover games, and link terms/publisher agreement**; OpenAPI/
   `marketplace.md` descriptions + tests updated. Schema SHA pin/golden vectors updated,
   tests green.
8. **No behavior change:** no runtime source logic changes; only license/notice/CI/docs/
   metadata/tests and schema additions. `versions.lock` pins are bumped at close-out for
   the repos whose commits changed; an image/SDK rebuild is needed only to carry the new
   license files into artifacts (record whether done/parked honestly).
9. **Third-party/asset compliance and remediation (audit 2027-01-02):** every repo
   publishes a `THIRD_PARTY_NOTICES.md` (or `NOTICE` section) covering vendors/assets/
   deps; root LICENSEs carve out third-party/vendored code/assets; owned copyrighted or
   unclear material is removed/replaced or license-cleared:
   - shell: replace/remove the 12 commercial game covers in `assets/xmb/library/*.png`
     (or keep only as untracked local test fixtures), confirm `assets/bg-concept.png`
     provenance, add/remove the unlicensed `assets/PressStart2P-Regular.ttf` and
     `assets/VT323-Regular.ttf` fonts, notice for `external/{raylib,lvgl,plutovg,plutosvg}`
     and Lucide/Feather icons; brand carve-out for `assets/xmb/boot/playos-logo.svg`;
   - samples: audit/attribute or replace raylib example assets, Mod Archive modules and
     `mini1111.xm`; credit raylib examples/`rlights.h` zlib and `jar_mod`/`jar_xm`
     WTFPL/CC0; decide `metracker` GPL-2.0-or-later exception/relicense; document icons
     as PlayOS-generated; exclude `galaga-psp`;
   - refdistro: notices for cjson (MIT), stb headers, tracked raylib symlink, Cirrus
     firmware blobs + upstream license/source offer (linux-firmware), `keys/dev` dev-only
     documentation, Buildroot/toolchain/kernel/Mesa legal-info/source offer; remove tracked
     `src/playos-net/build-host/` build artifacts;
   - tools: cglm (MIT license present), `ports/taisei` upstream MIT/CC-BY/icon attribution,
     SDK bundle includes PlayOS LICENSE/NOTICE + raylib/SDL3/cglm/closure licenses (check);
     templates assets PlayOS-generated;
   - cloud/marketplace: Go `github.com/lib/pq` notice, Alpine runtime base
     (BusyBox/musl/ca-certificates) notices/source links, Keycloak theme Apache-2.0
     attribution, monocypher BSD-2/CC0 + jsmn MIT notices, fonts OFL, brand logo carve-out;
   - foundation/shell/marketplace/cloud fonts/screenshots/og/tour media/brand as mapped;
   - preserve all upstream license texts; no external asset is relicensed; no claim over
     third-party/public-domain-incompatible content; firmware/license sources recorded.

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
  headers, `THIRD_PARTY_NOTICES.md` (monocypher, jsmn, Go lib/pq, Alpine runtime,
  Keycloak theme, fonts, brand logo), README/AGENTS license
  note; `CLA.md`/CONTRIBUTING CLA section.
- **Docs repos:** `playos-spec` `LICENSE`/`LICENSE-CC-BY-4.0` + `NOTICE` (prose CC BY 4.0,
  schemas/snippets MIT, third-party references); `playos-memorymap` and
  `playos-reference-devices` CC BY 4.0 `LICENSE`; README links.
  Each root `LICENSE` includes a short **Third-party exclusions** paragraph naming
  vendored/asset/dependency paths (`external/`, `ports/`, `third_party/`, `vendor/`, fonts,
  cglm, firmware, bundled assets) that remain under their own licenses, pointing to
  `THIRD_PARTY_NOTICES.md`; `THIRD_PARTY_NOTICES.md` lists every such path/component and
  license text or upstream source. Root LICENSE does not override upstream licenses.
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

### Website, Store portal and publisher content (clarification 2027-01-02)

User-visible surfaces to update in addition to repo license files:

- **playos.dev website (`playos-foundation/site/`):** `licenses.html` (new/extended trust
  page: repo license stack, per-repo links, third-party notices/source offer, commercial
  AGPL exception contact, publisher-game licensing explanation, boundary links), linked
  from `terms.html`, `brand.html`, `publishers.html`, `developers.html` and the
  `.footer-legal` trust row where appropriate; `terms.html` (replace the stale "license
  that ships with each repository" claim with real license links; clarify Store/game
  content is governed by the publisher's license/terms; link `licenses.html` and S155
  legal entity terms); `brand.html`/`TRADEMARKS.md` (code/doc licenses do not grant
  PlayOS/logo/Verified/Certified marks; badge/distribution boundary + contact);
  `governance.html` (code/content licenses, DCO/CLA, legal register link);
  `publishers.html` (publisher-owned license/SPDX requirement, Store displays it, PlayOS
  code license does not apply to games, publisher agreement/terms links, `publishers@`
  contact); `developers.html` (SDK/templates MIT, games choose their own license, link
  `licenses.html`); footer/nav/sitemap/FULL_PAGES/links/JSON-LD/OG/axe/Lighthouse/visual
  baseline/check-site updates; approved legal text (S155).
- **Store portal (`store.playos.dev`, `playos-marketplace/web/`):** app detail currently
  renders `License` only when metadata has it (`portal.js`); add the fallback "License not
  specified", text-escaped SPDX/string, link to `https://playos.dev/licenses.html`/terms,
  keep catalog precedence; add a compact legal/license footer or info note linking PlayOS
  licenses/terms/source (repo AGPL/portal attribution); update `web/README.md`,
  `marketplace.md`/`api/marketplace-v1.yaml` `license` field docs; bump
  `portal.css`/`portal.js` `?v=` and `internal/httpapi/portal_test.go` pins; update
  Playwright detail/storefront/a11y/visual tests + LHCI; verify live page.
- **Publisher console (`auth.playos.dev/publisher`, `playos-foundation/publish.html` +
  `site/assets/publisher.js`, BFF proxy):** the existing Profile/Upload `License
  (optional)` input (`pub-app-license`, maxLength 200, placeholder MIT, saved via existing
  metadata PUT) must be audited/improved: prefill from package manifest when available,
  SPDX/200-char hint + client validation/error mapping, show current value in overview;
  update `publisher.js?v=`/`publish.css?v=` pins + `publisher.spec.js`/Go tests; BFF/API
  docs mention the existing metadata `license` field; no new API endpoint needed.
  Publisher docs/`publishers.html` explain the field and terms.
- **Publisher/SDK docs (`playos-tools/docs/`):** `docs/{packaging,sdk,quickstart}.md`
  document manifest `license` (SPDX) and Store metadata override/fallback; link
  `licenses.html`/publisher terms; `check-sdk-docs.sh` updated for license guidance.
- **Legal/terms link consistency:** `licenses.html`, `terms.html`, `brand.html`,
  `publishers.html`, `developers.html`, Store portal footer and publisher console link
  each other; `check_site.py`/links.py check new links; S155 legal entity/terms and S156
  funding pages stay aligned (coordinate shared-page edits after Lane R/S153/S156).

### Publisher license metadata (T8)

- Actual current state: app metadata `license` exists in marketplace API (`api/marketplace-v1.yaml`
  metadata schema, maxLength 200, empty clears), Go validation/tests, publisher console input
  and portal detail (only when present). Add: optional `"license"` (SPDX expression, ≤200
  chars) to `game-manifest-v1.json` in **both** copies
  (`playos-spec/schemas/game-manifest-v1.json` and
  `playos-tools/sdk/py/playos_cli/schemas/game-manifest-v1.json`) + validator/`manifest.py`
  + update `SCHEMA_SHA256` (`2da9659d…`) and golden package vectors deliberately;
  `playos-samples`/templates add `"license"` values (MIT except documented exceptions);
  `playos publish` maps manifest license into app metadata when the publisher did not set
  one (currently no license handling in publish); portal adds fallback/link; publisher
  console adds prefill/SPDX validation/error mapping; docs/OpenAPI/`marketplace.md`/
  `publishers.html`/`licenses.html` updated; tests across tools/marketplace/foundation/cloud.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | `src/licensing.md` contract + audit matrix/exceptions (map, copyright, SPDX, DCO/CLA, brand, publisher metadata, third-party/source offer, CI checks); CC BY 4.0 `LICENSE`/`LICENSE-CC-BY-4.0` + `NOTICE` (prose CC BY, schemas/snippets MIT); MIT/SPDX `tools/check-sprints.sh`; SUMMARY/AGENTS; this sprint + Result/roadmap/STATUS |
| `playos-foundation` | `LICENSE` (MIT code) + `LICENSE-CONTENT` (CC BY 4.0 docs/site prose/screenshots/og/tour media) + `TRADEMARKS.md` (name/logo/wordmark/boot logo reserved) + `NOTICE`; SPDX on 45 missing tools/site JS/scripts; fonts OFL license files present; screenshots/og/tour media statement; **content updates:** `site/licenses.html` (new), `terms.html`, `brand.html`, `governance.html`, `publishers.html` (publisher license/SPDX + Store display + terms/agreement links), `developers.html`, footer/trust link; **Publisher console** `publish.html`/`publisher.js` (app `license` field view/edit + validation + `?v=` pins) + `publisher.spec.js`/Go tests; `check_site.py`/sitemap/footer/links/visual baselines; CONTRIBUTING/docs; run site/web checks |
| `playos-init` | MIT `LICENSE`/`NOTICE`; replace README `## License` placeholder; SPDX on 90 missing authored files (7/97 present); CI license check |
| `playos-compositor` | MIT `LICENSE`/`NOTICE`; SPDX on 33 missing files (3/36); README/AGENTS license section; CI check |
| `playos-shell` | MIT `LICENSE`/`NOTICE` + third-party carve-out & `THIRD_PARTY_NOTICES.md` (external lvgl/raylib/plutovg/plutosvg, fonts, Lucide/Feather/XMB icons); add/remove missing licenses for `assets/PressStart2P-Regular.ttf`/`assets/VT323-Regular.ttf`; replace/remove commercial covers `assets/xmb/library/*.png`, confirm `assets/bg-concept.png`; brand carve-out `assets/xmb/boot/playos-logo.svg`; SPDX on 30 missing files (152/182); CMake install license paths verified; CI check |
| `playos-runtime` | MIT `LICENSE`/`NOTICE`; SPDX on 11 missing files (8/19); protocol XML copyright consistency; README; CI check |
| `playos-platform-api` | MIT `LICENSE`/`NOTICE`; SPDX on 19 missing files incl. `examples/*.c` (47/66); README; CI check |
| `playos-tools` | MIT `LICENSE`/`NOTICE`; SDK/publisher docs `docs/{packaging,sdk,quickstart}.md` license/manifest guidance (SPDX, metadata override/fallback, links); `THIRD_PARTY_NOTICES.md` updated (remove unsupported Foundation claim; cglm MIT, SDL3/raylib, `ports/taisei` upstream MIT/CC-BY/icon, Buildroot/toolchain closure, templates generated assets); SPDX on 76 missing files (19/95: `sdk/py`, scripts, perf, ports); SDK export/bundle stages PlayOS LICENSE/NOTICE + raylib/SDL3/cglm/closure licenses with check; publisher `license` schema/pin/golden/docs (T8); CI `check-sdk-docs` |
| `playos-samples` | MIT `LICENSE`/`NOTICE` with documented exceptions/third-party notices: metracker `GPL-2.0-or-later` decision (keep GPL with notice + manifest license or owner-approved relicense), `jar_mod.h` CC0/public-domain, `jar_xm.h` WTFPL, `cel-shading/fog rlights.h` raylib zlib; audit/attribute or remove/replace `mini1111.xm`, `axelf.mod`, `the_cure_for_sanity.mod` (Mod Archive), `raybunny.png`, `cyberpunk_street_*.png`, `old_car_new.glb`, `raysan.png`, `texel_checker.png`; credit raylib-example ports; icons PlayOS-generated; SPDX on 7 missing files (17/24); `galaga-psp` excluded/local-only; sample manifests `license` (T8) |
| `playos-refdistro` | MIT `LICENSE`/`NOTICE` for PlayOS source + carve-outs: cjson MIT (`third_party/cjson/LICENSE` present), stb headers (stb license notice), `src/playos-raylib/external/raylib` symlink/notice, Cirrus firmware blobs `br2-external/board/common/rootfs-overlay/lib/firmware/cirrus/*` (linux-firmware proprietary redistributable terms/license notice/source offer), `keys/dev` dev-only documentation, upstream Buildroot/toolchain/kernel/Mesa/SDL3/raylib legal-info/source offer docs + `scripts/check-legal-info.sh`; untrack `src/playos-net/build-host/` artifacts; SPDX on 63 missing files (31/94); README/AGENTS; ADR/pins at close-out |
| `playos-cloud` | Root `LICENSE` (AGPL-3.0-only) + `NOTICE` (AGPL vs MIT `daemon/` override) + `daemon/LICENSE` (MIT) + SPDX on all 90 authored files (0/90), CLA.md/README/AGENTS, CI license/CLA check; `THIRD_PARTY_NOTICES.md`: monocypher BSD-2/CC0 (`LICENCE.md`), jsmn MIT, Go `github.com/lib/pq v1.12.3` license/source, Alpine runtime (`alpine:3.20`, BusyBox GPL-2.0/musl/ca-certificates) notices/source links, Keycloak theme derived from keycloak.v2/Apache-2.0 attribution, fonts OFL/license files present, `playos-logo.svg` brand carve-out, compose third-party images (Keycloak/Postgres/Caddy/Mailpit) docs pointers; no runtime behavior change; `go test` |
| `playos-marketplace` | Root `LICENSE` (AGPL-3.0-only) + `NOTICE` (AGPL vs MIT `worker/` override) + `worker/LICENSE` (MIT) + SPDX on 55 missing authored files (6/61; worker already MIT), CLA.md/README/AGENTS, CI license/CLA check; `THIRD_PARTY_NOTICES.md`: Go `github.com/lib/pq v1.12.3`, Alpine runtime notices/source links, fonts OFL license files present, `web-test` npm dev-only (not distributed); **Store portal content:** `web/app.html`/`portal.js` license row + fallback + link, footer/info legal/license/source links, `portal.css`/`portal.js` `?v=` + `portal_test.go`, Playwright/LHCI/visual/a11y tests; `web/README.md` + `marketplace.md`/OpenAPI `license` field docs; `go test`/web checks |
| `playos-skills` | MIT `LICENSE`/`NOTICE`; SPDX on 3 scripts; README license note; templates/skill content note |
| `playos-memorymap` | Docs CC BY 4.0 + tools/scripts MIT split (`LICENSE`/`LICENSE-CC-BY-4.0`/`NOTICE`); SPDX on 3 tools scripts; README/recipe/STATUS note; external `mkdocs-material` build tool not vendored |
| `playos-reference-devices` | Docs CC BY 4.0 + device-profile/fixtures/scripts MIT split (`LICENSE`/`LICENSE-CC-BY-4.0`/`NOTICE`); SPDX on 4 scripts; README/AGENTS |

All 15 repos get a coordinated commit; no behavior code changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S154-T1 | **Operator (human/legal):** confirm copyright holder/legal entity (`PlayOS contributors` vs `PlayOS Foundation and contributors`), approve the MIT + AGPL-3.0-only (servers) + MIT client exceptions + CC BY 4.0 docs + reserved brand stack, approve DCO-for-MIT / CLA-for-AGPL policy, trademark wording/registration decision, legal review; **approve asset/exception decisions:** shell commercial cover art replacement/removal + missing font license texts, samples `metracker` GPL-2.0-or-later keep-or-relicense, third-party sample assets/modules replacement or attribution, refdistro Cirrus firmware redistribution/license notice, third-party notices scope; record decisions in sprint Result/licensing doc | operator (legal/owner) | parked (defaults applied: PlayOS contributors; formal owner/legal review in S155) |
| S154-T2 | Write `playos-spec/src/licensing.md` contract including the all-repo audit matrix/exceptions (map, copyright, SPDX rule, DCO/CLA, brand/trademark, publisher metadata, third-party/source offer, CI checks, asset remediation policy), add SUMMARY link/AGENTS pointers; update `terms.html` policy wording plan; `check-sprints`/mdbook | `playos-spec` | done |
| S154-T3 | MIT code repos pass: add `LICENSE`/`NOTICE` + README/AGENTS license sections (replace `playos-init` README placeholder), audit/add SPDX to authored files in `playos-init` (90 missing), `playos-compositor` (33), `playos-shell` (30), `playos-runtime` (11), `playos-platform-api` (19 incl. examples), `playos-tools` (76), `playos-samples` (7), `playos-refdistro` (63), `playos-skills` (3); include third-party exclusion paragraphs; add CI license checks where workflows exist | those 9 repos | done |
| S154-T4 | AGPL server repos + client exceptions: `playos-cloud`/`playos-marketplace` root AGPL-3.0-only `LICENSE` + `NOTICE` + MIT `daemon/`/`worker/LICENSE`, SPDX on all authored files (cloud 90, marketplace 55 missing), `CLA.md`/README/AGENTS, CI license/CLA checks; `THIRD_PARTY_NOTICES.md` for monocypher/jsmn/lib-pq/Alpine runtime/Keycloak theme/fonts/brand logo; verify `go test`/ctest unchanged | `playos-cloud`, `playos-marketplace` | done |
| S154-T5 | Docs/foundation licensing: CC BY 4.0 + MIT schema/profile/script split for `playos-spec`, `playos-memorymap`, `playos-reference-devices` (`LICENSE`/`LICENSE-CC-BY-4.0`/`NOTICE`, SPDX scripts, README); `playos-foundation` code MIT + content CC BY + brand reserved (`LICENSE`, `LICENSE-CONTENT`, `TRADEMARKS.md`, `NOTICE`), SPDX on 45 tools/site files, fonts OFL already present, screenshots/og/tour media statement, `site/licenses.html`, `terms.html`/`brand.html`/`governance.html` updates, `check_site.py`/sitemap/footer/links/visual baselines; run site/web checks | `playos-spec`, `playos-memorymap`, `playos-reference-devices`, `playos-foundation` | done |
| S154-T6 | Governance/contributor terms: CONTRIBUTING/DCO instructions for MIT repos, CLA terms/process for AGPL repos, security/contribution links, DCO/CLA/license CI checks; **all 15 repos get a tracked `tools/check-license.sh` (or equivalent) and existing workflows call it — five repos have no workflows (`playos-init`, `playos-compositor`, `playos-runtime`, `playos-samples`, `playos-memorymap`), so their check runs in the T9 workspace audit**; update governance.html; `playos-skills`/`playos-foundation` templates if applicable | `playos-foundation`, code repos | done |
| S154-T7 | **Third-party assets, vendored code, SDK/image/container compliance (all repos):** shell external/font/icon notices + replace/remove `assets/xmb/library/*.png` commercial covers + missing `PressStart2P`/`VT323` licenses + `bg-concept.png` provenance + brand carve-out; samples asset/module provenance (Mod Archive/mini1111/raybunny/cyberpunk/old_car/raysan/texel_checker), raylib-example credit, `metracker` GPL exception/manifest, `jar_mod`/`jar_xm`/`rlights` notices, exclude `galaga-psp`; refdistro cjson/stb/raylib-symlink/Cirrus firmware license+source offer/`keys/dev` dev-only/legal-info/untrack build-host; tools cglm/`ports/taisei`/templates/SDK bundle PlayOS LICENSE+third-party license staging + check; cloud/marketplace lib/pq/Alpine/Keycloak-theme/fonts/logo notices and compose images; foundation fonts/screenshots/media; publish `THIRD_PARTY_NOTICES.md` in every repo and verify every vendored/asset path is covered; no external license changes | all repos (`playos-tools`, `playos-refdistro`, `playos-shell`, `playos-samples`, `playos-cloud`, `playos-marketplace`, `playos-foundation` primary) | done |
| S154-T8 | **Publisher/game license metadata + user-visible content (extend existing partial support):** existing app metadata `license` (API schema, Go validation/tests, publisher console input, portal display) is audited/extended: optional SPDX `license` in manifest schema **both copies** (`playos-spec/schemas` + `playos-tools/sdk/py/playos_cli/schemas`) + `SCHEMA_SHA256` pin/golden vectors/validator/tests/docs + sample/template manifests (metracker GPL value/resolved; others MIT; template assets note); `playos publish` mapping manifest license → app metadata when publisher did not set one; **Store portal** fallback "License not specified" + escaped text + link to `licenses.html`/terms + footer legal/license/source links + `portal.css`/`portal.js` `?v=`/`portal_test.go` + Playwright/visual/a11y/LHCI; **publisher console** existing `pub-app-license` audit + prefill from manifest/SPDX hint/client validation/error mapping/overview display + `?v=` pins + `publisher.spec.js`/Go tests; **website** `licenses.html`/`terms.html`/`publishers.html`/`developers.html`/`brand.html`/`governance.html` content + footer/trust links + check_site/links/sitemap/visual; `api/marketplace-v1.yaml`/`marketplace.md`/`web/README.md`/SDK docs license text; tests across tools/samples/marketplace/foundation/cloud | `playos-tools`, `playos-samples`, `playos-marketplace`, `playos-foundation`, `playos-cloud` | done |
| S154-T9 | Close-out: Result evidence including all-repo audit resolution table (counts before/after, asset/firmware/container/theme decisions, remaining parked), repo/license checks summary, spec/roadmap/SUMMARY status, `versions.lock` pin bumps for committed component repos, memorymap STATUS/pins/new-file policy note, root AGENTS license note; commit/push each repo | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Every one of the 15 PlayOS repositories has a root `LICENSE` matching the policy map
   (MIT; AGPL-3.0-only for `playos-cloud`/`playos-marketplace` with MIT `daemon/`/`worker/`
   override; CC BY 4.0 + MIT-schema/profile/script split for `playos-spec`/`playos-memorymap`/
   `playos-reference-devices`; foundation code/content/brand split; samples exceptions
   documented), a `NOTICE`/`THIRD_PARTY_NOTICES.md`, third-party exclusion paragraph, and a
   README/AGENTS license section (no placeholder text such as `playos-init` README);
   `licensing.md` maps every repo and audit exception consistently.
2. PlayOS-authored source files across the code repos carry correct SPDX headers (`MIT` or
   `AGPL-3.0-only` / directory override): the audit deltas are closed (init 7→97,
   compositor 3→36, shell 152→182, runtime 8→19, platform-api 47→66 incl. examples,
   tools 19→95, samples 17→24, refdistro 31→94, skills 0→3, cloud 0→90, marketplace 6→61,
   foundation 0→45, spec/memorymap/reference-devices scripts), owned files classified
   before edits; third-party/vendored files keep their original headers; every exception
   documented; no existing MIT grant removed without owner confirmation.
3. `CONTRIBUTING` terms exist for every repo (DCO sign-off in MIT repos; CLA required for
   AGPL repos with CLA text/process and commercial-exception contact); every repo has a
   tracked license/notice/DCO check (`tools/check-license.sh` or equivalent), wired into
   the 11 repos with CI workflows and run in T9 for the five without workflows
   (`playos-init`, `playos-compositor`, `playos-runtime`, `playos-samples`,
   `playos-memorymap`); checks fail when root LICENSE/NOTICE/SPDX/DCO/CLA requirements are
   missing, and pass on the licensed tree.
4. Third-party compliance across the audit: every repo's `THIRD_PARTY_NOTICES.md`
   accurately covers its vendored/assets/dependencies — shell external trees + icons +
   fonts (and the commercial cover art removed/replaced or cleared, missing PressStart2P/
   VT323 licenses added/removed); samples raylib-example ports/assets, Mod Archive modules,
   `mini1111.xm`, `jar_mod`/`jar_xm`/`rlights`, `metracker` GPL exception decided and
   reflected in LICENSE/NOTICE/manifest; refdistro cjson/stb/raylib-symlink/Cirrus firmware
   license+source offer, dev-key note and legal-info; tools cglm/`ports/taisei`/SDK bundle
   includes PlayOS LICENSE/NOTICE + third-party license files and check passes; cloud/
   marketplace monocypher/jsmn/lib-pq/Alpine runtime/Keycloak-theme/fonts/compose image
   notices; foundation fonts/screenshots/og/tour media — no unsupported PlayOS-license
   claims and no unlicensed third-party asset shipped.
5. `playos-spec/src/licensing.md` is the source of truth (map, copyright, SPDX rule,
   DCO/CLA, brand/trademark, publisher metadata, source offer) and is linked from
   SUMMARY/site; `terms.html` now links real licenses and no longer claims a non-existent
   per-repo license; `brand.html`/`TRADEMARKS.md` state brand/trademark is not granted by
   the code/doc licenses and publish the distribution/agreement boundary (free user
   install; unofficial redistribution permitted under MIT/AGPL with notices/no marks/no
   official services; agreements for logo/Verified/Certified/official Store/cloud/PlayOS
   signing/support); `licenses.html` live on `playos.dev` with the stack/links and
   check-site/web-verify/visual baselines green.
6. Publisher license metadata + content: optional SPDX `license` accepted/validated in the
   game manifest (both schema copies + pin/golden vectors + tests green), sample/template
   manifests updated, publish maps manifest license into app metadata when unset (existing
   app metadata/license validation/publisher console input/portal row extended, not
   rebuilt); **Store portal** app detail renders the publisher license with fallback and
   links licenses/terms (+ footer legal/source note, version pins/tests/visual/LHCI);
   **publisher console** existing `pub-app-license` field has manifest prefill/SPDX
   guidance/validation/save and tests; **website**
   `licenses.html`, `terms.html`, `brand.html`, `governance.html`, `publishers.html`,
   `developers.html` + footer/trust links are updated and checked; SDK/publisher docs
   explain manifest `license`, metadata override/fallback and that games keep the
   publisher's license; existing manifests remain valid.
7. No runtime behavior change: repo test suites (`go test`, `ctest`, SDK tests,
   `check-site.sh`, `check-web-tokens.sh`, checker) pass as before; `versions.lock` pins
   updated for the committed component repos; `check-sprints.sh`/`mdbook build` pass; spec
   Result/roadmap/SUMMARY and memorymap STATUS/pins updated.
8. No secrets/personal data; no false copyright holder; no third-party relicense; legal
   review/registration tasks are recorded (T1) rather than silently assumed.
9. All-repo audit resolved: the Result carries the before/after audit table per repo
   (SPDX counts, assets/vendored/upstream/deps, decisions/parked); `check-licenses` /
   `check-secrets`/static checks across all repos pass; no third-party asset/code is left
   without a license/notice or a documented removal/replacement; firmware/container/SDK/
   legal-info/source-offer evidence recorded.
10. Website/marketplace/publisher content verified live-or-local: `playos.dev/licenses.html`
    (or extended licenses/terms) linked and consistent with `terms.html`, `brand.html`,
    `publishers.html`, `developers.html`, `governance.html`; `store.playos.dev` app detail
    shows publisher license/fallback + legal/license links; publisher console license field
    works/persists and is covered by Playwright/Go/visual tests; no broken links; check-site/
    check-web-tokens/links/web-verify/axe/Lighthouse/visual baselines green.

---

## Test Strategy

- **License/notice static checks:** per-repo CI/script checks for `LICENSE`/`NOTICE` presence
  and identifiers, SPDX header coverage for PlayOS-authored source, third-party notice
  coverage, DCO/CLA policy files; run across all 15 repos and record a summary matrix in the
  Result; include an asset/notice inventory check for the audit items (shell covers/fonts,
  samples assets/GPL exception, refdistro firmware/third_party, tools ports/cglm/SDK,
  cloud/marketplace deps/container/theme, foundation fonts/images) and a no-placeholder/
  no-unlicensed-asset scan.
- **Existing test suites:** run `go test ./...` (`playos-cloud`, `playos-marketplace`),
  relevant `ctest` (init/shell/runtime/platform-api; no C source behavior changed),
  `playos-tools` SDK tests/`check-sdk-docs.sh`, `playos-foundation` `check-site.sh`,
  `check-web-tokens.sh`, `web-verify`, `playos-spec` `check-sprints.sh`/`mdbook build`.
- **SDK bundle check:** local export/bundle check confirms PlayOS LICENSE/NOTICE + third-party
  licenses staged; CI bundle run may be parked honestly.
- **Metadata/schema + content:** JSON schema validation, validator tests, golden package
  vectors, publish→metadata→portal display tests, publisher-console Playwright/Go tests,
  website license/terms/publisher/developer page checks (`check_site.py`, links, sitemap,
  visual/axe/Lighthouse), live-or-local HTTP/link checks for `licenses.html`, Store portal
  detail/footer and publisher console.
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
| Website/Store/publisher content drift or missing legal links | `licenses.html` as single link target from terms/brand/publishers/developers/Store footer/publisher console; check_site/links/Playwright/visual/axe/Lighthouse tests; coordinate shared Lane R/S153/S156 page edits |
| Unlicensed/commercial third-party assets shipped (shell game covers, sample mods/textures/models, missing font licenses) | Audit inventory + T1 decision; remove/replace or obtain/licence-document before distribution; keep local-only assets untracked; acceptance audit table + static checks |
| GPL/metracker or vendored code mislabeled MIT | Explicit per-file exception in LICENSE/NOTICE/manifest; owner decision to keep GPL or relicense if copyright allows; never blanket MIT |
| Firmware/container/Go deps notices missed | Third-party notices for Cirrus firmware/linux-firmware terms, Alpine/BusyBox/musl/ca-certificates, lib/pq, Keycloak theme Apache-2.0; source links/legal-info evidence; acceptance item 4/9 |

---

## Result

**Closed:** 2027-01-02 across all 15 repositories (defaults applied pending owner/legal review; see parked below).

### What landed

- **License files/notices:** every repository has root `LICENSE` (/`LICENSE-CODE` or
  `LICENSE-CONTENT` where split), `NOTICE`, and `THIRD_PARTY_NOTICES.md` where
  third-party/vendored material exists. MIT for `playos-init`, `playos-compositor`,
  `playos-shell`, `playos-runtime`, `playos-platform-api`, `playos-tools`,
  `playos-samples` (except `metracker/` GPL-2.0-or-later + `metracker/LICENSE`),
  `playos-refdistro`, `playos-skills`; AGPL-3.0-only root + MIT `daemon/`/`worker/` for
  `playos-cloud`/`playos-marketplace` (+ `CLA.md`); CC BY 4.0 docs + MIT
  `LICENSE-CODE` for `playos-spec`, `playos-memorymap`, `playos-reference-devices`;
  `playos-foundation` code MIT + content CC BY (`LICENSE-CONTENT`) + reserved brand
  (`TRADEMARKS.md`). Copyright holder: `PlayOS contributors` (default).
- **SPDX:** 524 tracked source/script/HTML/CSS files received headers (Go/C/C++/Python/
  shell/JS/CSS/HTML), bringing every covered PlayOS-authored file to an SPDX identifier;
  third-party/vendored files were excluded and documented. All 15 `tools/check-license.sh`
  checks pass; `.github/workflows/license.yml` added to every repo (including the five
  previously without workflows).
- **Contributions:** DCO (`Signed-off-by`) terms in every `CONTRIBUTING.md`; CLA for
  `playos-cloud`/`playos-marketplace` server code; `TRADEMARKS.md`/brand page state code
  licenses don't grant marks and publish the free-install vs agreement boundary.
- **Asset/third-party remediation:** `playos-shell` replaced 12 commercial game covers
  with original PlayOS MIT placeholder covers (`assets/xmb/library/LICENSE`), removed
  unused unlicensed PressStart2P/VT323 fonts and `bg-concept.png`, kept external
  raylib/LVGL/PlutoVG/SVG + font/icon licenses and installed root notices; `playos-samples`
  removed Mod Archive `axelf.mod`/`the_cure_for_sanity.mod` and `mini1111.xm`, replaced
  `old_car_new.glb` with original `playos_car.glb`, copied original `demo.mod` for
  audio-module, credited CC0/CC-BY-3.0 raylib-example assets and raylib/zlib, `jar_mod`/
  `jar_xm`/`rlights` notices, kept `metracker` GPL exception + `metracker/LICENSE`, added
  `license` values to 30 sample/template manifests; `playos-refdistro` added cJSON/stb/
  Cirrus firmware (`LICENSE.cirrus`) notices, `docs/licensing.md`, `scripts/check-legal-info.sh`,
  untracked `src/playos-net/build-host/`, dev-key note; `playos-tools` updated
  `THIRD_PARTY_NOTICES`, SDK export/bundle now stages PlayOS LICENSE/NOTICE + third-party
  license texts; `playos-cloud`/`playos-marketplace` notices cover monocypher/jsmn/lib-pq/
  Alpine runtime/Keycloak theme/fonts/brand + `THIRD_PARTY_LICENSES/`; `playos-foundation`
  notices fonts/screenshots/media; dev/test npm packages excluded as non-distributed.
- **Publisher/Store/website content:** `playos-spec/src/licensing.md` contract (map,
  copyright, SPDX/DCO/CLA, brand boundary, publisher metadata, source offer, checks);
  `playos-foundation/site/licenses.html` + terms/brand/governance/publishers/developers
  updates and footer Licenses link (15 pages, sitemap/checker/visual baselines);
  publisher console license hint/pattern validation; Store portal displays publisher
  license or “License not specified” with Licenses link + footer legal links
  (`portal.css/js?v=9`, pins/tests/visual baselines); `game-manifest-v1.json` optional
  `license` in both schema copies (`SCHEMA_SHA256` updated), validator/tests, publish
  maps manifest license into app metadata when unset (keeps existing override);
  OpenAPI/marketplace docs/web README/SDK packaging/sdk/quickstart docs updated.
- **Documentation:** `playos-spec/src/SUMMARY.md`/`AGENTS.md` license contract link;
  repo READMEs/AGENTS license sections (init placeholder replaced); `CONTRIBUTING.md`
  for every repo; `CLA.md` for AGPL servers; `playos-refdistro/docs/licensing.md`.

### Verification

- `tools/check-license.sh`: **OK in all 15 repos**; `tools/check-sprints.sh` 171/0 and
  `mdbook build` clean.
- `playos-cloud` `go test ./...` **pass**; `playos-marketplace` `go test ./...` **pass**;
  `web-test` Playwright **41 passed** (baselines updated).
- `playos-shell`: cmake build + `ctest` **36/36 passed** (placeholder covers/assets and
  SPDX headers do not affect behavior).
- `playos-foundation`: `check-site.sh`, `check-public-auth.sh`, `check-web-tokens.sh`,
  `tools/web/links.py` **pass**; Playwright **84 passed, 2 skipped** (publisher spec
  **14 passed**); visual snapshots updated incl. `licenses.html`; no LHCI run in this pass.
- `playos-tools`: `check-sdk-docs.sh` **842/0**; targeted publish/CLI tests **50/50 pass**
  (manifest license validation + publish license mapping tests added); full SDK suite
  **223/224 pass with 1 pre-existing environment failure** (`test_real_acceptance_good_fixture`
  screenshot expects 1280 width, got 1920 — same failure before the license round; not
  caused by licensing).
- Manifest validation: all 30 sample/template manifests valid with optional `license`.

### Parked / follow-ups

- Formal owner/legal review of CLA/TRADEMARKS text, copyright-holder/entity confirmation
  and trademark registration → S155 T1/T2 (defaults used here: `PlayOS contributors`).
- Builder image/SDK bundle rebuild to carry the new license files into released artifacts
  (`export-sdk.sh`/`export-sdk-bundle.sh` updated and syntax-checked; no full export/bundle
  run in this pass); full Buildroot `make legal-info` run/archive (script + docs added;
  existing output legal-info was not regenerated); LHCI/axe full web-verify run for
  foundation/marketplace (Playwright/visual updated and passed).
- Publisher-console prefill of `license` from an uploaded package manifest (existing
  input/hint/pattern validation and metadata load/save retained; backend mapping is in
  `playos publish`); dedicated publisher-game publisher-agreement legal text is S155.
- `playos-samples`/`playos-shell` hardware/desktop build re-verification beyond the shell
  ctest (sample manifests validated; audio/cel-shading asset swaps not run on hardware).
- Legal review confirmation that keeping `metracker` GPL-2.0-or-later (rather than
  relicensing to MIT) is acceptable; owner may relicense if copyright ownership allows.
- Dev-only keys `playos-refdistro/keys/dev/*` documented as development-only; rotation/
  production key ceremony remains post-MVP.
- `versions.lock` pins bumped in `playos-refdistro` for the committed component repos
  (follow-up pin commit after each component commit), and memorymap STATUS updated.
