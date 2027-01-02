# Licensing and Contribution Terms

> **Status:** v1 (Sprint 154, 2027-01-02) — normative repository license/contribution map.
> **License files:** each repository root `LICENSE`/`NOTICE`/`THIRD_PARTY_NOTICES.md`.
> **Copyright holder:** `PlayOS contributors` (default until the project owner/legal entity
> confirms a different legal holder and assigns rights; see Sprint 155).

This document is the map for licenses, third-party obligations, contribution terms, brand
rights and publisher-content licensing across the PlayOS repositories. Repository-level
`LICENSE`/`NOTICE`/`THIRD_PARTY_NOTICES.md` files are authoritative for their code/content;
this document explains how they fit together.

## 1. Repository license map

| Repositories | License | Notes |
|---|---|---|
| `playos-init`, `playos-compositor`, `playos-shell`, `playos-runtime`, `playos-platform-api`, `playos-tools`, `playos-samples`, `playos-refdistro`, `playos-skills` | **MIT** | PlayOS-authored OS, runtime, shell, platform API, SDK, samples, image build and skills. `playos-samples` has documented exceptions: `metracker/` is **GPL-2.0-or-later**, vendored headers/assets are listed in its `THIRD_PARTY_NOTICES.md`. |
| `playos-cloud` | **AGPL-3.0-only** at root; **MIT** for `daemon/` | Hosted services are AGPL; on-device account daemon is MIT (`daemon/LICENSE`). Commercial licensing exception available via agreement (CLA required for external contributions). |
| `playos-marketplace` | **AGPL-3.0-only** at root; **MIT** for `worker/` | Marketplace server/API/portal are AGPL; on-device C store worker is MIT (`worker/LICENSE`). Commercial exception via agreement. |
| `playos-spec`, `playos-memorymap`, `playos-reference-devices` | **CC BY 4.0** for prose/docs; **MIT** for JSON schemas, device profiles, fixtures, scripts and code snippets | `LICENSE` = CC BY 4.0; `LICENSE-CODE` = MIT; SPDX MIT headers on scripts/CSS. |
| `playos-foundation` | Site/tool code **MIT** (`LICENSE`); prose/docs/screenshots/og/tour media **CC BY 4.0** (`LICENSE-CONTENT`); PlayOS name/logo/wordmark/boot logo/brand assets **reserved** (`TRADEMARKS.md`) | Third-party fonts keep their OFL/Ubuntu licenses; dev npm packages are not distributed. |
| Publisher games/Store packages | Publisher-chosen license (optional SPDX `license` in manifest/app metadata) | PlayOS code license does not apply to publisher games; the Store displays the publisher's license with fallback. |

Copyright line: `Copyright (c) 2026-2027 PlayOS contributors` until Sprint 155 confirms a
legal entity holder; then update all LICENSE/NOTICE/CLA files consistently.

## 2. SPDX and third-party rules

- Every PlayOS-authored source/script file covered by MIT/AGPL carries
  `SPDX-License-Identifier: MIT` or `AGPL-3.0-only` (cloud/marketplace root AGPL, `daemon/`
  / `worker/` MIT; docs repo scripts MIT). Third-party/vendored files keep their upstream
  headers and are excluded from the project-license check.
- Root `LICENSE` does **not** override third-party licenses. `NOTICE`/`THIRD_PARTY_NOTICES.md`
  in each repo lists vendored code/assets/firmware/dependencies and points to upstream
  license texts or source.
- No third-party license text or header may be removed or changed; do not relicense
  third-party material. Supported exceptions:
  - `playos-shell`: external raylib/LVGL/PlutoVG/PlutoSVG and fonts/icons; placeholder
    library covers are original PlayOS MIT artwork; brand logo is reserved.
  - `playos-samples`: metracker GPL-2.0-or-later; raylib-example ports/assets credits;
    CC0/CC-BY-3.0 third-party assets (attributed in `THIRD_PARTY_NOTICES.md`); vendored
    `jar_mod.h` (CC0) / `jar_xm.h` (WTFPL); `rlights.h` (zlib).
  - `playos-refdistro`: cJSON (MIT), stb headers, raylib link, Cirrus firmware blobs
    (proprietary redistributable linux-firmware terms, `LICENSE.cirrus`), Buildroot/kernel/
    Mesa/toolchain components (`make legal-info`; `docs/licensing.md`).
  - `playos-tools`: cglm MIT, SDL3/raylib zlib, `ports/taisei` upstream MIT/CC-BY, SDK
    bundle `docs/licenses/` + PlayOS LICENSE/NOTICE.
  - `playos-cloud`/`playos-marketplace`: Go `lib/pq` MIT, Alpine runtime packages
    (BusyBox/musl/ca-certificates), monocypher BSD-2/CC0, jsmn MIT, Keycloak theme
    Apache-2.0 attribution, fonts OFL.
  - `playos-foundation`: fonts OFL; test tooling not distributed.
- SDK exports must include PlayOS `LICENSE`/`NOTICE` under `docs/licenses/PlayOS/` and the
  third-party license texts for raylib/SDL3/cglm (+ closure). `playos-refdistro` documents
  `make legal-info` source offer and `scripts/check-legal-info.sh`.

## 3. Contribution terms (DCO and CLA)

- **MIT/docs/foundation/skills/refdistro repos:** all contributions require a
  `Signed-off-by` line (`git commit -s`) certifying the Developer Certificate of Origin
  (DCO). No CLA is required.
- **AGPL server repos (`playos-cloud`, `playos-marketplace`):** contributions to the AGPL
  server code require the Contributor License Agreement (`CLA.md`) so the project can
  maintain AGPL-3.0-only and offer commercial licensing exceptions; commits also carry
  `Signed-off-by`. Client subdirectories (`daemon/`, `worker/`) are MIT.
- New source files must include the correct SPDX header; every repo has
  `tools/check-license.sh` and a `license-check` CI workflow verifying license files,
  NOTICE/third-party files, CLA/TRADEMARKS where applicable and SPDX headers.
- Do not contribute code/assets you cannot license under these terms; third-party
  additions must be documented in `THIRD_PARTY_NOTICES.md` with license evidence.

## 4. Brand, distribution and agreement boundary

- **Free user install:** downloading/building/installing PlayOS on a personal device costs
  nothing and needs no agreement or account.
- **Unofficial distribution without a PlayOS agreement:** the MIT/AGPL code licenses allow
  redistributing/preinstalling PlayOS on hardware if the distributor keeps PlayOS/
  third-party notices, complies with GPL/LGPL/Buildroot source-offer obligations, removes
  or rebrands PlayOS name/logo/boot branding, makes no “official/Verified/Certified/
  endorsed” claims, and does not use the official Store/PlayOSUniverse services or PlayOS
  production signing keys.
- **Agreement required:** PlayOS logo/name official marketing or “PlayOS on <device>”
  claims; PlayOS Verified/Certified marks; preloading official Store/PlayOSUniverse
  services; PlayOS production signing/Secure Boot keys; official support/compliance/SLA;
  or a closed hosted fork of AGPL server code (commercial license exception). Contact
  `hello@playos.dev` / `publishers@playos.dev`.
- The PlayOS name, wordmark, play-button mark, boot logo, PlayOS Verified and PlayOS
  Certified marks are reserved trademarks/brand assets (`playos-foundation/TRADEMARKS.md`,
  `site/brand.html`); code/doc licenses do not grant trademark rights. Nominative/factual
  use is allowed; use of logo/marks on products/packaging/marketing or endorsement claims
  needs written permission.

## 5. Publisher and Store content licensing

- Publisher games/packages keep the publisher's chosen license; PlayOS does not relicense
  them. The `game-manifest-v1.json` optional `license` field (SPDX identifier/expression,
  ≤200 chars) is additive; `playos publish` carries it into app metadata when the
  publisher has not set a metadata license; the Store portal displays it with a
  “License not specified” fallback and links to the Licenses page. The publisher console
  can view/edit the app-level `license` metadata (`max 200`, SPDX hint/validation), and
  `marketplace.md`/`api/marketplace-v1.yaml` document the field.
- Store terms/publisher agreement (Sprint 155 legal docs) cover publisher warranties,
  content rights, takedown/consumer rules and payments when paid content is enabled; free
  v1 listings remain free content.

## 6. Source offer and legal register

- Public source lives in the PlayOS-Foundation repositories; `playos-refdistro/versions.lock`
  pins component commits and Buildroot/kernel package versions. `playos-refdistro/docs/licensing.md`
  describes Buildroot `make legal-info` and the source offer for GPL/LGPL components.
- Legal entity/trademark/contracts live in `playos-foundation/docs/legal/` (Sprint 155).
- Changing this map requires updating the affected repository `LICENSE`/`NOTICE` files,
  `THIRD_PARTY_NOTICES.md`, tests/checks and this document in the same change set.

## 7. Verification

Run each repository's `tools/check-license.sh` (also in `license-check` CI). All 15 repos
must pass; the workspace audit (Sprint 154 Result) records before/after SPDX counts and
third-party/asset decisions.
