# Sprint 138 — Game Recipes and Procedural Content Kit

**Goal:** Give humans and AI agents a declarative, validated way to generate a small
PlayOS game **procedurally**: a bounded `game-recipe-v1` data schema (no scripting), a
data-driven raylib recipe runtime template with bundled recipe packs, and seeded
deterministic stdlib-only generators for assets (palette/icon/sprite/sfx/music) and
recipe data (levels/waves). Generated content must validate with S130's `playos asset
check`/`playos check` and build/run in the real PlayOS session.

**Primary outcome:** `playos new raylib-recipe <dir> --recipe <pack>` scaffolds a
data-driven game; `playos asset generate <kind> --seed N --out PATH` produces
byte-identical PNG/WAV/JSON for a given seed (validated by `playos asset check`); recipe
data is validated by a new `recipe.valid` check; at least three small recipe packs
(`arcade-dodge`, `star-shooter`, `brick-breaker`) build for device + session and run
under `playos session`; docs (`docs/recipes.md`), schema, tests, skills and templates/
bundle checks are updated. No `libplayos`/runtime/engine/OS change.

**Status:** 🟡 Specified (2027-01-01) — implementation not started.

**Sequencing:** Recommended order in the agent-native track: **S130 (asset/localization
pipeline) → S137 (agent surface) → S138 (this sprint) → S131 (crash/diagnostics) → S139
(generated-game acceptance)**. S138 **depends on S130** (`playos asset`/`playos asset
check` command family and asset rules) and on S137 (`playos context`, `playos explain`,
project `AGENTS.md`, `playos mcp` — S138 extends them with recipe/asset-generate
metadata, codes and tools). Touches `playos-tools`, `playos-refdistro` (bundle
canonical-template list / validate-templates only), `playos-spec` (schema + docs),
`playos-skills`, `playos-memorymap`. No image/kernel/device change and no new CLI runtime
dependency.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/sdk/py/playos_cli/{cli,templates,manifest,check,asset,package,errors}.py`,
`sdk/py/playos_cli/schemas/game-manifest-v1.json`, `sdk/scripts/{validate-templates.sh,
build-device.sh,build-session.sh,smoke.sh}`, `sdk/tests/test_playos_*.py`,
`playos-tools/docs/assets.md`,
`templates/raylib-game/`, `templates/raylib-2d-starter/`,
`playos-refdistro/scripts/export-sdk-bundle.sh` (bundle canonical templates),
`playos-tools/tools/check-sdk-docs.sh`, `playos-tools/docs/{sdk,cookbook,graphics,
session}.md`, `playos-spec/src/{game-window-contract,performance-metrics}.md`,
`playos-spec/schemas/`, `playos-skills/skills/playos/references/{sdk,raylib}.md`, and
[`Sprint-130.md`](Sprint-130.md), [`Sprint-137.md`](Sprint-137.md),
[`Sprint-95.md`](Sprint-95.md), [`Sprint-129.md`](Sprint-129.md).

### State of the world (verified 2027-01-01)

- **Eight canonical templates** in `playos-tools/templates/` (`gl-wsi`, `raylib-game`,
  `raylib-2d-starter`, `cpp-game`, `sdl3-game`, `vulkan-wsi`, `rust-game`,
  `zig-game`), registered in `templates.py` `REGISTRY` with per-template metadata
  (build system, variants, profiles, required files). `playos templates list --json` and
  `playos new <id> <dir>` are the discovery/scaffold path; `playos new` rewrites manifest
  id/name/version + README and writes `playos.lock.json` (S128) and (S137) `AGENTS.md`.
- Templates are validated by many hard-coded surfaces: `templates.py` `REGISTRY`/
  `_required_files`, `tools/check-sdk-docs.sh` (required files + tokens for every
  `templates/*/README.md`: must contain `PLAYOS_SDK`, `docs/graphics.md`, `bin/playos"
  build`), `sdk/scripts/validate-templates.sh` (device/desktop/session builds per
  template), `playos-refdistro/scripts/export-sdk-bundle.sh`
  (`canonical_templates` list and bundle verification `templates list --json`), and docs
  that say "eight templates" (sdk/README/skills/checker tokens).
- The template bundle is staged as sibling `templates/` next to `sdk/` (bundle stage
  copies `templates/.` and checks each canonical template dir), so **per-template data
  files** (e.g. `templates/raylib-recipe/recipes/*.json`) are bundled without a manifest
  schema change.
- S130 (landed before this sprint, `playos-tools` `1da1fa8`) provides `playos asset
  check` (`asset.py`: `run_asset_check`, `write_report`, `REPORT_SCHEMA =
  "playos-asset-check-v1"`, finding IDs `asset.manifest`/`path`/`icon`/`image`/`audio`/
  `shader`/`locale`/`size`, caps MAX_FILES=2000 / 16 MiB / icon square PNG 32..1024 px /
  image dims 1..8192 / locale flat `assets/locales/<locale>.json` + `en.json` baseline,
  stdlib-only) documented in `docs/assets.md`. `playos asset optimize` and glslang compile
  verification are **parked** (no command). S138 extends the same `asset` command family
  (`asset.py` + `asset generate` subparser; currently only `check`) with `generate`
  (palette/icon/sprite/sfx/music/level). The CLI has no image/audio generators and no
  Pillow/ffmpeg dependency; `docs/assets.md` rules/caps are the target contract.
- `playos check` has fixed check IDs (S122); adding a check ID requires updating the
  documented ID list + report docs/checker. `playos-test-report-v1` is the deterministic
  report format. `playos test` builds supported profiles and writes the report.
- The PlayOS session (S135) runs the real compositor/shell/overlay on a host Wayland
  display or headless Weston; `playos session <dir> --launch --timeout S --json` stages/
  launches a session-profile build (host glibc). Device builds are musl cross
  (`build-device.sh`); templates must build for both.
- raylib 6.0 is available as host `PLATFORM_PLAYOS` frameworks (ES3 + GL43) and the
  device profile; SDL3 is available as a framework with Meson. **C99, `-Wall -Wextra`,
  zero warnings, musl-compatible** for C sources; game input/lifecycle/storage/saves use
  `libplayos`; games never touch `/run/playos`, DRM, or raw evdev.
- `playos-tools/tools/check-sdk-docs.sh` runs **622** checks and must stay green; the
  standalone bundle has a sanitizer/size budget and verifies template dirs; skills are
  validated by `playos-skills/scripts/check-repo.sh`.

### Gotchas that will cost hours

- **New template = update every registry surface.** Adding `raylib-recipe` requires
  `templates.py` `REGISTRY` + `_required_files`, `validate-templates.sh` build/check
  entry (device + desktop/session), `check-sdk-docs.sh` required files/tokens (every
  template README needs `PLAYOS_SDK`, `docs/graphics.md` and `bin/playos" build`),
  `export-sdk-bundle.sh` `canonical_templates` + verification, docs "template count"
  wording/tokens, README/quickstart/skills, and `sdk/tests/test_playos_cli.py` template
  expectations. Grep `raylib-2d-starter`/`eight templates` before editing.
- **Stay stdlib-only and deterministic.** Generators must not import Pillow/numpy or
  rely on Python's `random`/set/dict iteration order/hash seeds across versions: use a
  documented PRNG (e.g. xorshift/LCG with fixed seeds), stable ordering and explicit
  fixed fields. Same seed + generator kind + options ⇒ byte-identical output (golden
  hash tests). No timestamps/absolute paths inside generated assets/data.
- **PNG/WAV by hand is fine, keep it small and correct.** Write minimal valid PNG (zlib
  + CRC, RGB/RGBA, no interlacing, bounded dimensions) and 16-bit PCM WAV headers with
  stdlib (`struct`, `zlib`); cap output dimensions/durations/sample counts so an agent
  cannot ask for a gigabyte; validate generated files with `playos asset check`.
- **Recipes are data, not a scripting engine.** No eval/JS/Lua; a fixed bounded behavior
  set (entity kinds/behaviors, movement, spawns, collisions, score/win/lose, audio cue
  refs). Validate every field type/range/count with the JSON schema + `playos check`;
  reject unknown behaviors/oversized arrays/path escapes; never let recipe data
  reference files outside the project or executable commands.
- **Keep the runtime template tiny and C99.** `raylib-recipe` is a generic data-driven
  interpreter over raylib/libplayos, not a genre demo; no dynamic allocations in hot
  paths if avoidable, zero warnings, build on device+session. It must follow the game
  window contract (fullscreen xdg, first frame, lifecycle pause/terminate, ALSA audio,
  `playos_storage_*` saves, `playos_input_*` controller/touch, `playos_text_*` if text).
  Assets load from project-relative `data/`/`assets/` paths; handle missing assets with a
  clear error/log, never crash silently.
- **Manifest compatibility.** Recipes are settings inside a normal project (manifest
  stays `game-manifest-v1` with required fields and real `executable` `bin/game`); any
  recipe metadata in the manifest is optional and validated with `additionalProperties`
  tolerance. Do not add mandatory manifest fields or break existing templates/samples.
- **Cross-sprint coupling with S130/S137/S139.** S130 (`playos asset check` family) and
  S137 (`playos context`/`playos explain`/`playos mcp`/project `AGENTS.md`) **must already
  be landed** in this order — if either is missing, stop and coordinate/rebase rather
  than inventing a parallel asset parser or catalogue. S138 must extend S137's surfaces: add `recipe.valid`
  /`asset.generate` codes to the error catalogue, recipe/asset-generator entries to
  `playos context`, `sdk_asset_generate` + `--recipe`/recipe metadata to `playos mcp`, and
  keep project `AGENTS.md` generation working with `--recipe`. S139 consumes the
  generated projects as acceptance fixtures. Do not claim S130/S137 features exist if
  they are not in the branch.
- **`playos new --recipe` semantics.** Keep `playos new <template> <dir>` working
  unchanged; add an optional `--recipe <pack>` (validated against the template's
  `recipes/` listing), copying the chosen recipe JSON into the project `data/recipe.json`
  and reporting it in `--json`; unknown pack is a structured exit-2 error. Bundled packs
  must be listed by `playos templates list --json` (recipe ids/metadata) without breaking
  existing fields.
- **Bundle/CI/checker churn.** `export-sdk-bundle.sh`'s sanitizer/size checks and
  `validate-templates.sh` may run only with an exported SDK; tests must use fixtures
  without network, and park host-only/build-matrix steps honestly. Update
  `tools/check-sdk-docs.sh` tokens/paths in the same change that adds docs/files.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 138 — Game Recipes and Procedural Content Kit.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-138.md and
Sprint-130.md/Sprint-137.md; playos-tools docs/{sdk,cookbook,graphics,session}.md,
sdk/py/playos_cli/{cli,templates,check,manifest,package}.py, templates/raylib-2d-starter/,
sdk/scripts/{validate-templates.sh,build-*.sh}, tools/check-sdk-docs.sh,
playos-refdistro/scripts/export-sdk-bundle.sh, playos-spec/schemas/, playos-skills.

WORK ISOLATED: implement in playos-tools (template, CLI, generators, validators, tests,
docs, checker), playos-spec (schema + recipe/check docs + SUMMARY/roadmap), playos-skills;
close-out is coordinator-owned. No libplayos/compositor/shell/init/image change.

DELIVERABLE: `game-recipe-v1` schema + `recipe.valid` check; `raylib-recipe` template
with 3 bundled recipe packs and `playos new --recipe`; deterministic stdlib-only
`playos asset generate <kind> --seed N --out PATH` (palette/icon/sprite/sfx/music/level)
validated by S130's `playos asset check`; generated-asset/recipe tests and golden hashes;
docs/checker/skills/bundle/validate-templates updates; device+session builds for the new
template.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the files above. Commit per task. Run CLI/asset tests, template validation,
doc checker, skills checker, spec checks and mdbook before finishing.
```

---

## Decisions locked

1. **Recipe schema `game-recipe-v1`** (`playos-spec/schemas/game-recipe-v1.json` +
   `playos-tools` validator): a small JSON document with metadata (`id`, `title`,
   `genre`, `version`), `palette` (colors), `player`/`entities` (sprite/asset refs,
   kind/behavior from a fixed set such as `patrol`, `chase`, `shoot`, `collectible`,
   `hazard`, `brick`, `spawner`; speed/hitbox/score/count bounds), `levels`/`waves`
   (spawn tables/rows/sizes), `rules` (objective, win/lose, lives/time), `audio` (asset
   refs), optional `cloud` (achievement/leaderboard ids). All references are
   project-relative paths; every array/number/string has bounds; no scripting/eval.
2. **Check integration:** new `recipe.valid` check ID in `playos check` (documented in
   the fixed check-ID list and `playos-test-report-v1` docs): validates presence/parse/
   schema/bounds/asset refs when `data/recipe.json` (or manifest-declared recipe) exists;
   a project without a recipe stays unaffected. Generated recipe data from the `level`
   generator must pass the same validator.
3. **Runtime template `raylib-recipe`** (C99, raylib 6.0, CMake, PlayOS SDK, device +
   session profiles): interprets `data/recipe.json` with the fixed behavior set; renders
   entities/HUD/palette, controller/touch input via `libplayos`, ALSA audio via the
   engine, lifecycle pause/terminate, saves/score via `playos_storage_*`; logs useful
   errors and exits non-zero on invalid/missing recipe. Templates stay small and
   replaceable; SDL3 recipe runtime is optional/parked unless cheaply achievable.
4. **Bundled recipe packs** under `templates/raylib-recipe/recipes/` — at least three:
   `arcade-dodge`, `star-shooter`, `brick-breaker` — each a valid `game-recipe-v1`
   document with palette/sizes/entities/waves that the runtime plays end-to-end and
   passes `recipe.valid`/`asset check`. `playos new raylib-recipe <dir> [--recipe ID]`
   installs the chosen pack (default `arcade-dodge`) to `data/recipe.json`;
   `playos templates list --json` exposes the template and its recipe ids additively.
5. **Procedural generators — `playos asset generate <kind> --seed N --out PATH [--json]`**
   (same `playos asset` family as S130; stdlib only, no external tools): v1 kinds
   `palette` (JSON), `icon` (PNG, square, bounded sizes), `sprite` (PNG, small
   procedural sheet/frames), `sfx` (WAV 16-bit PCM, bounded duration), `music` (WAV
   short loop, bounded), `level` (JSON wave/spawn table matching recipe entities).
   Documented deterministic PRNG (own algorithm, not Python `random`), explicit seed,
   fixed schema/format per kind; output must pass `playos asset check` (and `level` must
   pass `recipe.valid`). `--json` returns `{schema, kind, seed, path, bytes, sha256,
   format, details}`; same seed/options produce identical bytes; unknown kind/bad
   args are structured exit-2 errors. No network, no input mutation.
6. **No runtime/ABI/image change:** no `libplayos`, compositor, shell, init, kernel,
   image, or sandbox change; recipes/generators live in project content and host
   tooling. Games still use raylib/SDL3/ALSA/`libplayos`; `PLAYOS_API_VERSION` unchanged.
7. **Docs/skills/bundle:** `docs/recipes.md` (schema, behavior set, authoring, seeds,
   limits, example), cookbook entry, `sdk.md`/templates list, `playos-skills` sdk/raylib
   notes; register new template in `templates.py`, `validate-templates.sh`
   (device+desktop/session), `check-sdk-docs.sh` (files/tokens/counts),
   `export-sdk-bundle.sh` `canonical_templates` + verify, README/quickstart wording.
   Keep "eight templates" statements accurate (new count) everywhere.

---

## Design

```text
playos new raylib-recipe my-game --recipe star-shooter [--json]
  -> templates/raylib-recipe (runtime C99 + data/recipe.json + README + AGENTS.md)
  -> manifest.json (standard game-manifest-v1), playos.lock.json
playos asset generate palette --seed 7 --out assets/palette.json
playos asset generate sprite  --seed 7 --out assets/player.png   -> playos asset check
playos asset generate level   --seed 7 --out data/recipe.json    -> playos check (recipe.valid)
playos build my-game --profile session && playos session my-game --launch --timeout 10
```

`data/recipe.json` (sketch):

```json
{
  "schema": "game-recipe-v1",
  "id": "star-shooter",
  "title": "Star Shooter",
  "genre": "shooter",
  "palette": {"bg": "#0b1a2b", "fg": "#eaf2ff", "accent": "#39c5ff"},
  "player": {"sprite": "assets/player.png", "speed": 220, "lives": 3, "fire": "bullet"},
  "entities": [
    {"kind": "enemy", "behavior": "patrol", "sprite": "assets/enemy.png", "hits": 1, "score": 10},
    {"kind": "collectible", "behavior": "drift", "sprite": "assets/star.png", "score": 5}
  ],
  "waves": [{"count": 6, "interval": 0.8, "speed": 90}, {"count": 10, "interval": 0.5, "speed": 120}],
  "rules": {"objective": "survive", "duration_s": 60},
  "audio": {"shoot": "assets/sfx.wav"}
}
```

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | `raylib-recipe` template + 3 recipe packs; `game-recipe-v1` validator + `recipe.valid` check; `playos new --recipe` + template metadata; `playos asset generate` kinds + deterministic PRNG/golden tests; docs (`docs/recipes.md`, sdk/cookbook/graphics/session/quickstart), `check-sdk-docs.sh`, tests |
| `playos-spec` | `schemas/game-recipe-v1.json`, recipe/check docs (check ID list, `sdk-agent-surface`/`testing` cross-refs), SUMMARY/roadmap |
| `playos-refdistro` | `export-sdk-bundle.sh` canonical templates list/verify for `raylib-recipe`; no image change/pin bump unless a component changes |
| `playos-skills` | sdk/raylib references: recipe workflow, generator commands, limits |
| `playos-memorymap` | Close-out STATUS/pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S138-T1 | Specify `game-recipe-v1` schema, fixed behavior set, bounds, `recipe.valid` check ID and docs plan; add schema | `playos-spec` | not started |
| S138-T2 | Implement `raylib-recipe` C99 raylib template runtime (data loader, fixed behaviors, input/lifecycle/saves/audio, errors) + 3 bundled recipe packs | `playos-tools` | not started |
| S138-T3 | `playos new --recipe` + template metadata (`profiles` incl. session)/recipe listing (`templates list --json`), manifest/README/lockfile/AGENTS handling, S137 MCP `sdk_project_new`/`sdk_templates_list` + context/catalogue updates + tests | `playos-tools` | not started |
| S138-T4 | Implement stdlib deterministic `playos asset generate` in `asset.py` (`asset generate` subparser alongside S130 `check`; palette/icon/sprite/sfx/music/level) with documented PRNG, bounds, golden-hash and validation tests; extend `FINDING_IDS`/codes, `sdk_asset_generate` MCP tool + explain/context entries | `playos-tools` | not started |
| S138-T5 | `game-recipe-v1` validator + `playos check` `recipe.valid` check ID (report/docs/list) + negative fixtures/tests | `playos-tools`, `playos-spec` | not started |
| S138-T6 | Integrate template everywhere: `templates.py` registry, `validate-templates.sh` (device/desktop/session + S130 asset-check loop), `export-sdk-bundle.sh` canonical list/verify, `check-sdk-docs.sh` files/tokens (`docs/recipes.md`, new template), README/quickstart counts (8→9), skills | `playos-tools`, `playos-refdistro` | not started |
| S138-T7 | Docs/skills + end-to-end evidence: `docs/recipes.md`, cookbook/sdk updates, `playos-skills`, generated asset+recipe build/run/check/session smoke evidence | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S138-T8 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked checks (SDL3 recipe runtime, device/Ally run, bundle sanitizer if unavailable) | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `game-recipe-v1` schema exists and is documented; `playos check` reports a stable
   `recipe.valid` check ID (pass on valid recipes, fail on malformed/out-of-bounds/
   unknown-behavior/unsafe-path recipes, skip/absent for non-recipe projects) documented
   in the fixed check-ID list.
2. `templates/raylib-recipe` builds for device (musl) and session (host) profiles with zero
   new warnings and launches under `playos session --launch --timeout` (real shell/
   compositor; headless Weston acceptable) for all three bundled recipe packs
   (`arcade-dodge`, `star-shooter`, `brick-breaker`), reaching `GameStarted` and exiting
   cleanly on timeout/TERMINATE; input/lifecycle use `libplayos`; saves/score use
   `playos_storage_*`.
3. `playos new raylib-recipe <dir> --recipe <pack>` scaffolds a valid project (manifest/
   lockfile/README/AGENTS/data/recipe.json) and reports the recipe in `--json`; unknown
   pack is exit 2; default recipe works; `playos templates list --json` exposes the
   template and recipe ids without breaking existing fields.
4. `playos asset generate <kind> --seed N --out PATH` works for palette/icon/sprite/sfx/
   music/level with stdlib only, bounded sizes, documented deterministic PRNG; identical
   seed/options give byte-identical output (golden hashes); outputs pass `playos asset
   check` (and `level` output passes `recipe.valid`); unknown kind/bad flags return
   structured exit-2 JSON errors; no network/input mutation.
5. Registry/docs/bundle/checker updated: `templates.py`, `validate-templates.sh`,
   `export-sdk-bundle.sh` canonical list/verify, `check-sdk-docs.sh` (new counts/tokens),
   `docs/recipes.md`, sdk/cookbook/quickstart/graphics/session wording, `playos-skills`;
   `python3 -m unittest discover -s sdk/tests`, checker, skills checker, `check-sprints.sh`
   and `mdbook build` pass.
6. Result records evidence, limits and parked checks; no OS image/ABI/runtime change.

---

## Test Strategy

- **Host (Python unittest, stdlib):** schema/validator positive+negative fixtures
  (bounds/unknown behavior/path escape/counts); generator determinism (golden sha256 per
  kind across repeated runs), bounds/format checks, `asset check`/`recipe.valid`
  integration; `playos new --recipe` project structure/JSON/exit codes; templates
  registry/list; CLI `--json` contract.
- **Template/build matrix:** `validate-templates.sh` entries build `raylib-recipe` for
  device + desktop/session and assert ABI/NEEDED; existing templates unaffected; `smoke.sh`
  (if run with exported SDK) covers the new template.
- **Session smoke:** headless Weston + `playos session <recipe-project> --launch
  --timeout` (reuse S135 CI harness/fake bins where no Weston; real run documented) —
  assert `GameStarted`/clean exit/logs; S139 consumes these as acceptance fixtures.
- **Bundle/checker:** `check-sdk-docs.sh`, `export-sdk-bundle.sh` verification when
  exported SDK present, skills `check-repo.sh`, `check-sprints.sh`, `mdbook build`.
- **Device:** device build (`build-device.sh`) is required; on-Ally run is optional/
  parked (host session run is the evidence bar).

---

## Risks

| Risk | Mitigation |
|---|---|
| Recipe layer grows into an engine/scripting platform | Fixed bounded behavior set + schema caps; no eval/scripting; runtime template stays small; extensions require a new schema/sprint. |
| New template breaks registry/checker/bundle surfaces | Task T6 enumerates every registry (templates.py, validate-templates, check-sdk-docs, export-sdk-bundle, docs counts, skills, tests) and greps before editing; run all checkers. |
| Generators non-deterministic or heavy | Own PRNG, no `random`/dict-order/hash reliance, bounded dimensions/durations, golden sha256 tests, stdlib only. |
| Generated assets/recipes fail SDK rules | Generators emit only schema-valid formats; T4/T5 tests validate every kind through `playos asset check`/`recipe.valid`; negative fixtures confirm rejection. |
| Template bloat / warning regressions | Keep runtime minimal C99, zero new warnings on device GCC 15.3 musl and host; size review against existing `raylib-2d-starter`. |
| Output/assets paths unsafe | Manifest-relative safe path validation (existing `paths.safe`), reject `..`/absolute/symlinks; bounded reads. |
| Cross-sprint dependency drift (S130/S137) | Stop and coordinate if S130 `playos asset` family or S137 surface is absent; rebase rather than duplicate parsers/catalogues. |
