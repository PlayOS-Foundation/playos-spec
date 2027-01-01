# Sprint 130 — Asset, Audio and Localization Pipeline

**Goal:** Give game developers and AI agents a safe, repeatable way to validate and
prepare the content games ship with — including **procedurally generated** assets — covering
manifest-referenced assets, icons, audio files, shaders and localization strings, exposed
through a machine-readable `playos asset` command and copyable template conventions. This is
the validation layer for the agent-native content loop: every generator in
[Sprint 138](Sprint-138.md) must emit output that passes this check.

**Primary outcome:** `playos asset check <game> --json` inspects a project’s assets against
the SDK’s documented rules (PNG/icon format+dimensions, audio formats/headers, shader
sources/SPIR-V, font/localization coverage) and reports stable findings in a deterministic
`playos-asset-check-v1` object (schema, findings with stable IDs/severities/paths, `ok`,
`parked`); a template/sample demonstrates the recommended asset layout plus localization
strings; generated CI and [Sprint 139](Sprint-139.md) acceptance consume the check; no new
bundled runtime dependency is required for basic validation.

**Status:** 🟡 Specified (2026-12-28; updated 2027-01-01 for the agent-native track) —
implementation not started.

**Sequencing:** Recommended order in the agent-native track: **S130 (this sprint) →
S137 (agent surface) → S138 (recipes + procedural content kit) → S131 (crash/diagnostics)
→ S139 (generated-game acceptance)**. S130 is independent and lands first so S137 can
catalogue its findings/error codes and expose `playos asset check` through `playos
context`/`playos explain`/`playos mcp`; S138 depends on this sprint's `playos asset`
command family and rules; S139 consumes `playos asset check` findings. Independent of
ABI/runtime changes. Touches `playos-tools`, `playos-samples`, `playos-spec` (asset/localization
schema docs only), `playos-skills`, `playos-memorymap`. No OS image or platform API change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-samples playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/docs/sdk.md`, `docs/graphics.md`, `docs/sdl3-porting.md`,
`playos-tools/templates/*/manifest.json` and assets, `playos-tools/sdk/py/playos_cli/{cli,manifest,package}.py`,
`playos-tools/sdk/scripts/PlayOSShaders.cmake`/`PlayOSShaders.cmake`-related helpers,
`playos-spec/src/game-window-contract.md`, `performance-metrics.md`,
`playos-spec/schemas/game-manifest-v1.json`, and [`Sprint-95.md`](Sprint-95.md),
[`Sprint-122.md`](Sprint-122.md), [`Sprint-129.md`](Sprint-129.md).

### State of the world (condensed — still authoritative)

- Templates ship small `assets/icon.png` files and manifests with optional cloud arrays;
  docs explain PNG icons, raylib/SDL3 asset loading, audio via raylib/miniaudio/ALSA and
  shader variants (ES3 GLSL300/GLSL330, GL43 desktop GLSL, Vulkan host SPIR-V via the
  shader helper). No `playos asset` checks exist.
- `playos` CLI is stdlib Python with `--json`/exit-code contracts; `package.py` validates
  manifest, file hashes, icon references and `.gpk` layout; `PlayOSShaders.cmake` compiles
  Vulkan GLSL to SPIR-V using `glslangValidator` (host prerequisite).
- `playos-samples` has reference samples including audio/visual demos; `sdk-reference` is
  the canonical minimal game; no localization schema/validation exists.
- `playos-tools/tools/check-sdk-docs.sh` enforces doc paths/tokens; `playos-tools/sdk/tests`
  covers CLI and packaging; no Pillow/ffmpeg dependency is bundled in the CLI (stdlib only).
- No manifest schema change is required for basic asset validation; any localization
  schema/field is additive and must keep existing manifests valid.

### Gotchas that will cost hours

- **Keep the CLI dependency-light.** Use Python stdlib header/container parsing where
  practical; external tools (`glslangValidator`, optional `ffmpeg`/conversion tools) must be
  detected/optional and reported as `skipped`/`parked`, never silently required for a basic
  check. Do not add Pillow/numpy requirements to the CLI.
- **Do not decode untrusted assets unboundedly.** Parse headers with size limits; never
  allocate pixels for huge images in Python; cap file sizes/counts; skip symlinks/path
  escapes and validate relative paths inside the project.
- **Validate against the manifest and package rules.** Manifest `icon`/executable paths
  must resolve; `.gpk` packaging must exclude build dirs/secrets/unused junk; report
  findings without rewriting files in `check` mode.
- **Shader rules are profile-specific.** ES3 vs GL43 vs Vulkan shaders differ; do not mark
  a GLSL 330 file invalid for ES3 if the project selects the appropriate variant. Use the
  documented loader/translation rules and fail only on real errors/unknown files.
- **Localization schema is additive.** Do not break existing manifests/templates or add a
  mandatory locale field; keep fallback/default locale semantics clear and test missing/
  extra/duplicate keys.
- **Do not promise audio conversion for free.** If an optional optimize/convert command is
  implemented, it must require explicitly available tools, be deterministic, preserve
  originals unless `--in-place` is explicit, and never change game-visible formats
  unexpectedly.
- **Machine contract:** every new command supports `--json` and stable exit codes; the
  `playos check`/CI framework (S122) should be able to consume/invoke asset findings.
- **This sprint validates; S138 generates.** Do not put generators/asset creation in
  `playos asset check`; S138 adds `playos asset generate` in the same command family and
  every generated PNG/WAV/JSON must pass this sprint's rules. Keep the rules documented
  as data (formats/sizes/headers) so generators cannot drift from the validator.
- **Agent consumption:** emit one deterministic `playos-asset-check-v1` object (no
  timestamps, stable ordering, stable finding IDs/severities), expose it via CLI `--json`
  and S137 MCP/context, and make findings actionable (path + rule + hint) so an agent can
  fix or regenerate the offending asset. Report `parked` for checks needing unavailable
  optional tools; never fabricate pass results.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 130 — Asset, Audio and Localization Pipeline (optional).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-130.md,
playos-tools/docs/{sdk,graphics,sdl3-porting}.md; read templates/assets, SDK CLI/manifest/
package/shader helper code, spec schemas and Sprint-95/122/129.

WORK ISOLATED: implement in playos-tools, playos-samples and playos-spec docs; close-out
S130-T6 is coordinator-owned. No platform ABI, runtime or image change; there is no image
change and no new runtime dependency.

DELIVERABLE: `playos asset check` with stable JSON findings for manifest assets/icons,
PNG/audio headers, shader sources/SPIR-V and localization files; additive optional
localization schema/conventions; a template/sample asset+locale layout; tests and docs/
checker/skills updates; optional conversion/optimize behavior is explicitly tool-gated and
never required for validation.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the templates and SDK package/manifest code. Commit per task. Run CLI tests,
template validation/smoke, doc checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **Command surface:** `playos asset check [dir] [--json] [--report FILE]` is read-only and
   runs: manifest/asset path validation, PNG/icon signature+dimensions/alpha sanity, audio
   file format/header recognition for documented supported formats (WAV/OGG/MP3/FLAC/XM/MOD
   as applicable per docs), shader source extension/profile checks and optional host
   `glslangValidator` compile verification for Vulkan, and localization key/UTF-8 coverage.
   Findings use stable IDs/severities and integrate with the S122 report model if present.
   JSON output is a deterministic `playos-asset-check-v1` object (`schema`, `ok`, `project`,
   `findings[]`, `summary`, `warnings`, `parked`; no timestamps) consumable by S137/S138/
   S139 and CI.
2. **Optional optimize/convert:** `playos asset optimize [dir] [--dry-run]` may provide
   deterministic helper transformations only when required host tools are present and
   explicitly reported; default behavior validates/reports, never modifies source files,
   and never bundles/requires new Python packages.
3. **Localization convention:** additive optional JSON locale files (e.g.
   `assets/locales/<locale>.json` referenced by an optional manifest field or convention
   documented in the SDK); UTF-8, flat key/value or documented structure, missing/extra/
   malformed key findings; existing manifests/games unaffected. Any new manifest schema
   field is optional and validated by all manifest validators/tests.
4. **No runtime change:** no new audio playback/text-shaping API or OS dependency; games
   continue using raylib/SDL3/ALSA/their engine. This sprint improves authoring/CI checks
   and conventions only.
5. **Machine contract and bounds:** JSON output/exit codes match S91; caps on file count/
   size/header parsing; safe relative paths; no network in check. External tools are
   optional and reported.
6. **Template/sample:** at least one starter demonstrates an asset folder, a valid icon,
   a small audio file or documented absence, and a minimal locale file, passing `asset
   check` and `playos validate`/template validation.
7. **Cross-sprint contract:** the documented rules/formats are the target for S138's
   deterministic generators (`playos asset generate`), and `playos asset check` is a
   step in S139's acceptance report; add tests with generated fixture assets so validator
   and generators cannot drift. No asset generation is implemented in this sprint.

---

## Design

```text
playos asset check my-game --json
  -> manifest refs/exists
  -> PNG/JPEG icon headers (dimensions/color type)
  -> audio file headers (format/sample rate/channels where parseable)
  -> shaders: extension/profile + optional glslang compile
  -> locales: JSON/UTF-8/key parity
  -> findings[] (id/severity/status/path/message) + ok
```

Reports are deterministic and useful to both humans and agents; optional optimization
prints what would change under `--dry-run`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Add `asset check` (and optional tool-gated optimize), pure validators, JSON/report integration, tests, docs/quickstart/checker/skills references. |
| `playos-samples` | Add/refresh template/sample asset + locale layout and passing negative fixtures. |
| `playos-spec` | Document asset/localization conventions and any optional manifest schema field; close-out Result/roadmap. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S130-T1 | Define asset rules/finding IDs + `playos-asset-check-v1` schema, localization convention/schema impact and bounds in spec/docs (target for S138 generators) | `playos-spec`, `playos-tools` | not started |
| S130-T2 | Implement stdlib asset validators (manifest/image/audio/shader/locale) + `asset check` JSON/report and tests | `playos-tools` | not started |
| S130-T3 | Add optional tool-gated optimize/conversion path with dry-run/safety tests, or document parked conversion scope | `playos-tools` | not started |
| S130-T4 | Update template/sample asset+locale layout and negative fixtures; validate all templates/samples | `playos-samples`, `playos-tools` | not started |
| S130-T5 | Update SDK docs/skills/checker and template validation/CI; document generator/S139 consumption (S137/S138/S139 cross-links); record asset check evidence | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S130-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked tool-format checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos asset check <dir> --json` produces stable findings for valid and malformed
   assets (bad/missing icon, oversized/malformed PNG, unsupported/corrupt audio, bad
   shader/locale) with bounded memory/path-safe behavior and documented exit codes.
2. Template/sample with assets/locales passes `playos validate`/`asset check`; existing
   templates/samples remain valid; no mandatory localization field introduced.
3. Optional optimize/conversion, if included, is tool-gated, dry-run-safe and covered by
   tests; if not implemented, scope is explicitly documented and parked.
4. SDK docs/checker/skills, CLI tests, template validation/smoke, spec checks and mdbook pass.
5. JSON output is deterministic `playos-asset-check-v1` (stable IDs/ordering/no timestamps)
   and is usable by S137 context/MCP and S139 acceptance; S138 generator fixtures pass it.
6. Result records evidence, findings/limits and parked checks.

---

## Test Strategy

- **Host:** Python unittest with tiny valid/malformed fixtures (PNG/JPEG/audio headers,
  locale JSON, shader files), fuzz-ish bounds tests, template/sample validation.
- **CI:** SDK tests + template validation + doc checker; optional glslang compile if host
  tool available; no network.
- **Device:** none required; asset rules are host/authoring checks.
---

## Risks

| Risk | Mitigation |
|---|---|
| Asset parser crashes/DoS on malformed files | Strict size/header caps, no pixel decoding, negative fixtures, safe path handling. |
| New schema breaks existing manifests | Optional additive localization field/convention, schema/validator tests, backwards-compatible defaults. |
| External tool assumptions make CI flaky | Optional tool detection with skipped/parked reporting; tests use stdlib fixtures only. |
| Overpromising audio conversion | Scope conversion behind explicit tool-gated dry-run or park it; validate formats without rewriting. |
| Duplicate rules between `asset check` and packaging | Share validators/helpers with `package.py`/manifest validator and test consistency. |
| Validator/generator drift (S138) or unstable findings for agents | Publish rules/formats as documented data, stable IDs/order/schema, golden/fixture tests; S138 generators tested against `asset check`; no timestamps. |
