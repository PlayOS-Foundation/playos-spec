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

**Status:** ✅ Done (2027-01-01) — implemented on top of S130/S137 (`playos-tools`
`7c6746b` + follow-ups `1e06409`/`ccd423e`, `playos-skills` `b8a5140`,
`playos-refdistro` `412fbd8` + bundle-staging prune; see Result). Review completed
2027-01-01; realigned against the implemented code 2027-01-01.

**Sequencing:** Recommended order in the agent-native track: **S130 (asset/localization
pipeline) → S137 (agent surface) → S138 (this sprint) → S131 (crash/diagnostics) → S139
(generated-game acceptance)**. S138 **depends on S130** (`playos asset`/`playos asset
check` command family and asset rules) and on S137 (`playos context`, `playos explain`,
project `AGENTS.md`, `playos mcp` — S138 extends them with recipe/asset-generate
metadata, codes and tools). Touches `playos-tools`, `playos-refdistro` (bundle
canonical-template list / verify only), `playos-spec` (schema + docs),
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
`playos-tools/sdk/py/playos_cli/{codes,context,project_agents,mcp,session,run}.py`,
`sdk/py/playos_cli/schemas/game-manifest-v1.json`, `sdk/scripts/{validate-templates.sh,
build-device.sh,build-session.sh,smoke.sh}`, `sdk/tests/test_playos_*.py`,
`playos-tools/docs/{assets,agent-api,sdk,cookbook,graphics,session}.md`,
`templates/raylib-game/`, `templates/raylib-2d-starter/`,
`playos-refdistro/scripts/export-sdk-bundle.sh` (bundle canonical templates),
`playos-tools/tools/check-sdk-docs.sh`, `playos-spec/src/{game-window-contract,
performance-metrics,testing}.md`, `playos-spec/schemas/`,
`playos-skills/skills/playos/references/{sdk,raylib}.md`, and
[`Sprint-130.md`](Sprint-130.md), [`Sprint-137.md`](Sprint-137.md),
[`Sprint-95.md`](Sprint-95.md), [`Sprint-129.md`](Sprint-129.md).

### State of the world (verified 2027-01-01)

- **Nine canonical templates** in `playos-tools/templates/` (`gl-wsi`, `raylib-game`,
  `raylib-2d-starter`, `raylib-recipe`, `cpp-game`, `sdl3-game`, `vulkan-wsi`,
  `rust-game`, `zig-game`; the readiness review started from eight and S138 registers the
  ninth), registered in `templates.py` `REGISTRY` with per-template metadata
  (build system, variants, profiles, required files). `playos templates list --json` and
  `playos new <id> <dir>` are the discovery/scaffold path; `playos new` rewrites manifest
  id/name/version + README and writes `playos.lock.json` (S128) and `AGENTS.md` (S137
  `project_agents.create_project`, which wraps `templates.new_project`). CMake/Meson
  template metadata lists `["device","desktop","emulator"]`; the `session` profile is
  supported by the build scripts for all CMake/Meson templates even though the registry
  metadata does not list it (do not change existing metadata).
- Templates are validated by many hard-coded surfaces (grep `raylib-2d-starter` and
  `eight` before editing): `templates.py` `REGISTRY`/`_required_files`,
  `tools/check-sdk-docs.sh` (required files + per-template README tokens `PLAYOS_SDK`,
  `docs/graphics.md`, `bin/playos" build`, template manifest validation loop, documented
  paths), `sdk/scripts/validate-templates.sh` (multiple hard-coded template loops +
  device/desktop/session builds + `playos asset check` loop), `export-sdk-bundle.sh`
  (`canonical_templates` list + template dir verification; it copies `templates/.`
  wholesale so per-template `recipes/` files bundle automatically),
  `.github/workflows/sdk-verify.yml` (`templates/*/` loop), tests
  (`test_playos_cli.py` `TEMPLATE_IDS`, `test_playos_check.py` list,
  `test_playos_agent.py` `len(templates)==8`, `test_playos_mcp.py` templates length 8),
  and docs saying "eight templates".
- **S130 (landed `1da1fa8`)** provides `playos asset check` (`asset.py`: `run_asset_check`,
  `write_report`, `REPORT_SCHEMA = "playos-asset-check-v1"`, `FINDING_IDS`
  `asset.manifest`/`path`/`icon`/`image`/`audio`/`shader`/`locale`/`size`, caps
  MAX_FILES=2000 / 16 MiB / icon square PNG 32..1024 px / image dims 1..8192 / locale
  flat `assets/locales/<locale>.json` + `en.json` baseline, stdlib-only) documented in
  `docs/assets.md`. `playos asset optimize` and glslang compile verification are
  **parked** (no command). `asset.py` scans `assets/`, `resources/`, `shaders/`,
  `data/`; `.json` files under `data/` are counted but not content-parsed. S138 adds a
  sibling `asset generate` subcommand (`cli.py` asset subparsers currently only `check`).
- **S137 (landed `244c8db`, skills `5e36b1b`, spec `00d690b`/`bd34e6a`)** provides
  `codes.py` (126 entries: 110 error + 8 check + 8 asset-finding, drift-tested in
  `test_playos_agent.py`), `context.py` (`playos-sdk-context-v1`: 26 commands, 8
  templates, 15 docs; template entries have `{id,title,description,build_system,variants,
  default_variant,profiles}`, `--template ID` adds `required_files`; `_template_entry`
  picks fields explicitly), `project_agents.py` (deterministic `AGENTS.md`), `mcp.py`
  (stdio JSON-RPC `2024-11-05`, **17** tools; `sdk_project_new` schema has
  `{template,dir,id?,name?,version?,description?,force?}`; strict
  `additionalProperties:false`), `session --screenshot` (verified against real headless
  Weston). `tools/check-sdk-docs.sh` is **694/0**; SDK unittest suite is **194/194**.
  S138 must extend every one of these surfaces and update hard-coded counts/tests.
- **Schema pinning pattern:** bundled schemas live in `sdk/py/playos_cli/schemas/` with a
  `SCHEMA_SHA256` constant and a byte-equality test against `playos-spec/schemas/<name>`
  when the sibling checkout exists (`manifest.py`, `test_playos_cli.py:211`).
  `manifest.py` is a hand-written validator (stdlib only, no JSON-Schema library) that
  reads required fields from the bundled schema and enforces the rest in Python.
- **Check pattern:** `check.py` has `CHECK_IDS`/`SEVERITIES`, always emits every ID in
  fixed order, sorts by `CHECK_IDS.index`, and `ok` is true iff no error-severity check
  failed; non-applicable checks use status `skip`. `docs/sdk.md` and
  `playos-spec/src/testing.md` document the fixed check-ID table; `codes.py`
  `CHECK_CODES` mirrors `check.CHECK_IDS` (drift test asserts equality).
- **Staging gap (must be fixed by S138):** `session.py:_stage_game` (line ~131) and
  `run.py:stage_payload` (used by emulator and `deploy.prepare_project` for device
  deploy) copy only `manifest.json`, the executable, `assets/` and `resources/` into the
  staged game dir. `data/recipe.json` would be missing in session/emulator/device.
  S138 must stage `data/` as well (safe bounded regular-file copy, no symlinks) with
  tests. Desktop run and `pkg package` already use the project directory / all project
  files.
- The PlayOS session (S135) runs the real compositor/shell/overlay on a host Wayland
  display or headless Weston (Weston 13.0.0 is available on this host; real
  `session --launch --screenshot` was verified in S137); `playos session <dir> --launch
  --timeout S --screenshot FILE --json` stages/launches a session-profile build (host
  glibc). Device builds are musl cross (`build-device.sh`); templates must build for both.
- raylib 6.0 is available as host `PLATFORM_PLAYOS` frameworks (ES3 + GL43) and the
  device profile; SDL3 is available as a framework with Meson. **C99, `-Wall -Wextra`,
  zero warnings, musl-compatible** for C sources; game input/lifecycle/storage/saves use
  `libplayos`; games never touch `/run/playos`, DRM, or raw evdev.
- `templates/raylib-2d-starter` (C99, CMake, es3/gl43, device/desktop/emulator + session
  via build scripts) is the closest runtime reference: `InitWindow`/`SetTargetFPS`,
  `playos_lifecycle_poll`, `playos_input_get_controller_state`/`playos_input_button_down`,
  `playos_storage_get_saves_path` + `playos_storage_get_cache_path` +
  `playos_storage_atomic_write`, raylib audio guarded by `IsAudioDeviceReady()` with
  `InitAudioDevice()`/`LoadSound`, `PLAYOS_LOG_*`, fractional layout, optional
  `playos_perf.h`.

### Gotchas that will cost hours

- **New template = update every registry surface.** Adding `raylib-recipe` requires
  `templates.py` `REGISTRY` + `_required_files` (+ `recipes` metadata), `validate-templates.sh`
  entry (including the validation/asset-check/`validate-manifest.py` loops and final
  summary), `check-sdk-docs.sh` required files/tokens/template loops, `sdk-verify.yml`
  coverage, `export-sdk-bundle.sh` `canonical_templates` (+ file check), docs "template
  count" wording (eight → nine) in README/AGENTS/sdk/quickstart/graphics/skills/checker,
  and tests with hard-coded 8 (`test_playos_cli.py`, `test_playos_check.py`,
  `test_playos_agent.py`, `test_playos_mcp.py`). Grep `raylib-2d-starter` and `eight`.
- **Staging gap.** Copy `data/` in `session._stage_game` and `run.stage_payload` (and
  therefore emulator/device deploy), rejecting/skipping symlinks and non-regular files,
  bounded; add tests that a staged recipe project contains `data/recipe.json`.
- **Stay stdlib-only and deterministic.** Generators must not import Pillow/numpy or
  rely on Python's `random`/set/dict iteration order/hash seeds across versions: use the
  locked LCG PRNG below, stable ordering and explicit fixed fields. Same seed + kind ⇒
  byte-identical output (golden sha256 tests). No timestamps/absolute paths inside
  generated assets/data. PNG uses **stored (uncompressed) deflate blocks** + `zlib.crc32`/
  `zlib.adler32` so bytes are identical across zlib versions/architectures.
- **PNG/WAV by hand is fine, keep it small and correct.** Minimal valid PNG (IHDR/IDAT/
  IEND, RGBA 8-bit, filter 0, non-interlaced) and 16-bit PCM WAV headers with stdlib
  (`struct`, `zlib`); locked fixed sizes/durations so an agent cannot ask for huge output;
  validate generated files with `playos asset check`.
- **Recipes are data, not a scripting engine.** Strict schema (`additionalProperties:
  false`), no eval/JS/Lua, fixed kind×behavior matrix, fixed numeric bounds, safe
  project-relative asset refs only (no `..`/absolute/symlinks, `.png`/`.wav` only),
  bounded recipe size and runtime arrays. Reject unknown fields/behaviors/oversized
  arrays/path escapes.
- **Keep the runtime template tiny and C99.** `raylib-recipe` is a generic data-driven
  interpreter over raylib/libplayos, not a genre demo; fixed arrays (no dynamic
  allocation in hot paths), zero warnings, builds on device+session. It must follow the
  game window contract (fullscreen xdg, first frame, lifecycle pause/terminate, ALSA
  audio, `playos_storage_*` saves, `playos_input_*` controller/touch) and die with a
  clear log + non-zero exit on missing/invalid recipe. C99 has no JSON library in the
  SDK: implement a bounded strict JSON subset parser (files ≤ 64 KiB) in the template.
- **Manifest compatibility.** Recipes are settings inside a normal project (manifest
  stays `game-manifest-v1` with required fields and real `executable` `bin/game`). Do
  **not** add manifest fields or a manifest recipe pointer; the canonical recipe path is
  `data/recipe.json`. Manifest schema/pin stays unchanged.
- **Cross-sprint coupling with S130/S137/S139.** S130 and S137 are landed; extend them
  rather than forking parsers/catalogues. New codes go into `codes.py` (+ scanner drift
  test picks up every literal `CliError`), new check ID goes into `check.py` +
  `codes.py` `CHECK_CODES` + `docs/sdk.md` + `testing.md`, new MCP tool goes into
  `mcp.TOOLS` + `test_playos_mcp.py` `EXPECTED_TOOLS` + `docs/agent-api.md`, new doc goes
  into `context.DOC_INFO` + checker. S139 consumes the generated recipe projects as
  acceptance fixtures.
- **`playos new --recipe` semantics.** Keep `playos new <template> <dir>` unchanged for
  existing templates; add optional `--recipe <pack>` (see locked decision 5). Template
  metadata `recipes` is read from `templates/raylib-recipe/recipes/*.json` (sorted by
  id); `list_templates` adds `"recipes": []` to every entry and the selected template's
  entries as `[{"id","title","genre"}]`, `context` template entries include the same
  field, and `playos new` strips the template's `recipes/` directory from the scaffolded
  project after writing the chosen pack to `data/recipe.json`.
- **Bundle/CI/checker churn.** `export-sdk-bundle.sh`'s sanitizer/size checks and
  `validate-templates.sh` may run only with an exported SDK; tests must use fixtures
  without network, and park host-only/build-matrix steps honestly. Update
  `tools/check-sdk-docs.sh` tokens/paths in the same change that adds docs/files.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 138 — Game Recipes and Procedural Content Kit.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-138.md and
Sprint-130.md/Sprint-137.md; playos-tools docs/{recipes,assets,agent-api,sdk,cookbook,
graphics,session}.md, sdk/py/playos_cli/{cli,templates,check,manifest,package,
codes,context,project_agents,mcp,session,run}.py, templates/raylib-2d-starter/,
sdk/scripts/{validate-templates.sh,build-*.sh}, tools/check-sdk-docs.sh,
playos-refdistro/scripts/export-sdk-bundle.sh, playos-spec/schemas/, playos-skills.

WORK ISOLATED: implement in playos-tools (template, CLI, generators, validators, tests,
docs, checker), playos-spec (schema + recipe/check docs + SUMMARY/roadmap),
playos-skills; close-out is coordinator-owned. No libplayos/compositor/shell/init/image
change.

DELIVERABLE: `game-recipe-v1` schema (bundled+spec pin) + `recipe.valid` check;
`raylib-recipe` template with 3 bundled recipe packs and `playos new --recipe`;
deterministic stdlib-only `playos asset generate <kind> --seed N --out PATH`
(palette/icon/sprite/sfx/music/level) validated by S130's `playos asset check`;
staging of `data/` in session/emulator/device payloads; agent-surface updates
(codes/context/AGENTS/mcp sdk_asset_generate); generated-asset/recipe tests and golden
hashes; docs/checker/skills/bundle/validate-templates updates; device+session builds and
headless-Weston session runs for all three packs.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the files above. Commit per task. Run CLI/asset/recipe tests, template
validation, doc checker, skills checker, spec checks and mdbook before finishing.
```

---

## Implementation-readiness notes (reviewed 2027-01-01)

- Assumption check: S130 and S137 are both landed and their tests/checker are green
  (194 SDK tests, checker 694/0 at review time; 207/797 at S138 close-out, 221/841 after
  S139); no rebase needed.
- `data/recipe.json` is invisible to `session`/`emulator`/`device deploy` today because
  staging copies only `assets/` and `resources/`; fixed by S138-T3 (staging).
- `asset.py` has no generators and the CLI asset parser has only `check`; S138 adds a
  sibling `generate` subcommand and a new stdlib `assetgen.py` module (keeps `asset.py`
  focused on the S130 finding IDs; no new `asset.*` finding IDs).
- No JSON-Schema library exists in the CLI; recipe validation is hand-written like
  `manifest.py`, with a bundled schema copy + SHA-256 pin + spec byte-equality test.
- `templates list`/`context` template entries have fixed field lists; `recipes` is an
  additive field for every entry (`[]` for templates without packs).
- The checker and tests contain hard-coded template counts/lists; all are enumerated in
  T7 and must be updated in the same change set.

---

## Decisions locked

1. **Recipe schema `game-recipe-v1`** (`playos-spec/schemas/game-recipe-v1.json` +
   bundled `sdk/py/playos_cli/schemas/game-recipe-v1.json` with `SCHEMA_SHA256` pin and
   byte-equality test; hand-written `sdk/py/playos_cli/recipe.py` validator, stdlib
   only, no JSON-Schema library). Strict objects (`additionalProperties: false`) and
   explicit bounds; no scripting/eval:
   - top level: required `schema` (`"game-recipe-v1"`), `id` (slug
     `^[a-z0-9][a-z0-9-]{0,31}$`), `title` (1..80), `genre` (slug 1..24), `version`
     (`^\d+\.\d+\.\d+$`), `palette`, `player`, `entities`, `levels`, `rules`; optional
     `audio`.
   - `palette`: required `bg`, `fg`, `accent`; optional `danger`; each `^#[0-9a-fA-F]{6}$`.
   - `player`: required `sprite` (safe project-relative `.png`, file exists),
     `movement` (`"free"|"horizontal"`), `speed` (40..400), `lives` (1..9), `fire`
     (`"none"|"bullet"`); optional `fire_interval_s` (0.05..3.0, default 0.25), `size`
     (8..128, default 32).
   - `entities`: array 1..32, unique `id` slugs, each: `kind`
     (`enemy|hazard|collectible|brick|ball`), `behavior`
     (`static|patrol|drift|chase|shoot|bounce`), `sprite` (safe rel `.png`, exists),
     `size` (8..128), `speed` (0..600), optional `hits` (1..10, default 1), `score`
     (0..10000, default 0). Allowed matrix: `static`→enemy/hazard/collectible/brick;
     `patrol`→enemy/hazard; `drift`→enemy/hazard/collectible; `chase`→enemy/hazard;
     `shoot`→enemy; `bounce`→ball.
   - `levels`: array 1..8, unique `id` slugs, each `spawns` array 0..32 of
     `{entity (ref), pattern: top|sides|random|grid, count (1..64), interval_s
     (0.1..10, default 1.0), delay_s (0..300, default 0)}`; `pattern:"grid"` requires
     `cols` (1..16) + `rows` (1..8) and `count == cols*rows` (product bounded by
     `count`, ≤ 64); other patterns reject `cols`/`rows`; spawn refs must exist in
     `entities`. Asset references are case-sensitive lowercase `.png`/`.wav` in both the
     validator and the runtime parser (matching the schema patterns).
   - `rules`: `objective` (`survive|score|clear`); `duration_s` (5..600; required for
     `survive`, optional time limit otherwise); `target_score` (1..1000000; required for
     `score`, rejected otherwise).
   - `audio`: optional strict object with `shoot`/`hit`/`pickup` keys, each safe rel
     `.wav` that exists. No `cloud` fields in v1; no manifest change (canonical recipe
     path is `data/recipe.json`).
   - validator errors: list of `{code, field, message}` (like `manifest.py`); recipe
     file read capped at 64 KiB; symlinks/unsafe paths/existence checked relative to the
     project root.
2. **Check integration:** append `"recipe.valid"` to `check.CHECK_IDS` (after
   `sdk.api_compatibility`, severity `error`) so every report has 9 IDs in fixed order.
   `data/recipe.json` absent → status `skip` ("no recipe declared"); present → bounded
   read/parse/validate with `root=project`; pass/fail with structured `evidence.errors`.
   `playos-test-report-v1` shape unchanged. Update `codes.py` `CHECK_CODES`, `docs/sdk.md`
   check table, `playos-spec/src/testing.md` check table, `test_playos_check.py`; a
   project without a recipe is unaffected.
3. **Runtime template `raylib-recipe`** (C99, raylib 6.0, CMake, PlayOS SDK, device +
   session profiles; variants `es3`/`gl43`, `PLAYOS_RAYLIB_VARIANT`; metadata profiles
   `["device","desktop","emulator"]` like other CMake starters, session supported by
   build scripts and verified): `src/main.c` + `src/recipe.c`/`src/recipe.h` implement a
   bounded strict JSON parser (recipe ≤ 64 KiB, no deps, no malloc in hot loop) and a
   generic interpreter over the locked kind×behavior matrix on a virtual 1280×720 canvas
   scaled/letterboxed to the window: controller movement (left stick/D-pad), `fire:
   bullet` spawns projectiles while SOUTH/A is held, entity patterns (top/sides/random/
   grid; `top` drift entities start above the canvas at `y = -size`, other `top`
   behaviors start visible at `y = size/2 + 60`), behaviors
   (static/patrol/drift/chase/shoot/bounce), AABB collisions, lives + 1.0 s
   invulnerability on enemy/hazard/projectile contact, collectible scoring, brick
   destruction by player projectile or ball, ball bounce off walls/player (lost below
   bottom), objectives (`survive` duration, `score` target, `clear` destroyed bricks +
   spawns exhausted), best score saved via `playos_storage_get_saves_path` +
   `playos_storage_atomic_write` (`recipe-best.txt`) immediately on win/lose and on clean
   exit, audio cues via raylib guarded by `IsAudioDeviceReady()` and paused on
   background/suspend, `playos_lifecycle_poll` (pause/WaitTime, graceful
   TERMINATE/SIGTERM exit 0), `PLAYOS_LOG_*` diagnostics (recipe load, controller
   connected/disconnected, `life lost`, `score`, `won`/`lost`, best-score saved), and
   clear error log + non-zero exit on missing/invalid recipe. Runtime caps: 256 live
   entities, 128 projectiles. No cloud calls. SDL3 recipe runtime parked.
4. **Bundled packs + template assets:** `templates/raylib-recipe/` ships a shared asset
   set `assets/{icon.png,player.png,enemy.png,collectible.png,hazard.png,brick.png,
   ball.png,sfx.wav}` (icon 128×128 square PNG 32..1024; other PNGs/JPG valid within
   asset caps; WAV valid 16-bit PCM; all pass `playos asset check`), a default
   `data/recipe.json` (= `arcade-dodge`), and `recipes/{arcade-dodge,star-shooter,
   brick-breaker}.json` — each a valid `game-recipe-v1` referencing only those assets
   and playable end-to-end (dodge = survive, shooter = score/survive with shooting
   enemies, brick-breaker = clear bricks with ball+paddle). No per-pack asset
   directories; custom assets can be regenerated with `playos asset generate` into
   `assets/`. `templates.py` registry entry: id `raylib-recipe`, title `Raylib Recipe`,
   cmake, variants `["es3","gl43"]`, default `es3`, `variant_var
   PLAYOS_RAYLIB_VARIANT`, profiles `["device","desktop","emulator"]`; required files
   include `manifest.json`, `README.md`, `src/main.c`, `src/recipe.c`, `src/recipe.h`,
   `CMakeLists.txt`, `data/recipe.json`, assets + `recipes/*.json` (template dir).
5. **`playos new --recipe` + metadata:** `templates.new_project(..., recipe=None)`;
   `list_templates`/`get_template` parse each template's `recipes/*.json` (sorted by id)
   and add `"recipes": [{"id","title","genre"}]` (`[]` for others); context template
   entries include the same field; unknown `--recipe` (or `--recipe` on a template with
   no packs) is exit 2 `unknown_recipe` with available ids in the hint. For
   `raylib-recipe`, default pack is `arcade-dodge`; after copy install the selected pack
   at `<dest>/data/recipe.json`, validate it against the destination
   (`recipe_invalid` exit 1 with `extra.errors` if a bundled pack is broken), and remove
   `<dest>/recipes/`; generated project is validated (`validate_manifest`), lockfile +
   `AGENTS.md` written as today. `--json` adds `recipe` (id) and `recipe_path` (null for
   non-recipe templates); human output prints a recipe line. `AGENTS.md` renderer gains
   an optional recipe section (`data/recipe.json`, `playos asset generate`, docs link)
   and stays deterministic. `playos mcp` `sdk_project_new` adds optional `recipe`
   string and passes it through.
6. **Procedural generators:** new stdlib module `sdk/py/playos_cli/assetgen.py` +
   `playos asset generate <kind> --seed N --out PATH [--json]` (sibling of
   `asset check`; no new `asset.*` finding IDs). `--seed` required integer
   0..4294967295; `--out` required path; parent directories created; regular file target
   replaced atomically (reject directory/symlink with `asset_write_failed` exit 1);
   exactly one output file written, no input mutation, no network. Locked PRNG: 32-bit
   LCG `state = (1664525*state + 1013904223) & 0xFFFFFFFF`, `state0 = (seed ^
   0x9E3779B9) & 0xFFFFFFFF`, output `state`; fixed consumption order; documented in
   `docs/recipes.md`. Kinds (no per-kind flags in v1; unknown kind → exit 2
   `unknown_asset_kind` with kind list):
   - `palette` → JSON `{"schema":"playos-palette-v1","seed":N,"colors":{"bg","fg",
     "accent","danger"}}` (hex strings), deterministic indent/sort/trailing newline.
   - `icon` → PNG 128×128 RGBA 8-bit non-interlaced (square, valid icon).
   - `sprite` → PNG 64×64 RGBA 8-bit single frame (no sheet; future frames need a new
     sprint).
   - `sfx` → WAV 16-bit PCM mono 44100 Hz, 0.25 s, deterministic tone/noise decay.
   - `music` → WAV 16-bit PCM mono 22050 Hz, 2.0 s loop, deterministic.
   - `level` → complete `game-recipe-v1` JSON (`id: "generated-<seed>"`, title, genre,
     palette, entities/levels/rules) referencing the canonical raylib-recipe asset set,
     bounded; validates as `recipe.valid` inside a raylib-recipe project (golden test
     writes it to `data/recipe.json` of a fresh scaffold).
   PNG encoding: IHDR/IDAT/IEND with stored (uncompressed) deflate blocks + `zlib.crc32`/
   `zlib.adler32` for cross-version determinism; WAV: RIFF/WAVE `fmt ` (PCM, 1 channel,
     16-bit) + `data`. `--json` payload: `{"schema":"playos-asset-generate-v1","ok":true,
     "command":"asset generate","kind","seed","path","bytes","sha256","format",
     "details"}` (`format`: `png`/`wav`/`json`; details include dimensions or sample
     rate/duration/keys). Human output prints a one-line summary. Error codes added to
     `codes.py`: `unknown_asset_kind` (exit 2), `asset_write_failed` (exit 1); bad
     flags/seed range use `usage` (exit 2). Golden sha256 tests per kind; repeated runs
     byte-identical; generated outputs pass `playos asset check` (and `recipe.valid` for
     `level`).
7. **Staging:** `session._stage_game` and `run.stage_payload` copy `data/` in addition
   to `assets/`/`resources/` (regular files only, reject/skip symlinks and non-regular
   entries, deterministic sorted walk, bounded size) so recipe projects work in
   session/emulator/device deploy. Tests assert `data/recipe.json` is staged in session
   and emulator/device payloads; desktop (`cwd=project`) and `pkg package` unaffected.
8. **Agent surface extensions:** `codes.py` grows from 126 to **131** entries (114
   error: existing 110 + `unknown_recipe`, `unknown_asset_kind`, `asset_write_failed`,
   `recipe_invalid`; 9 check: + `recipe.valid`; 8 asset-finding) with docs paths
   `docs/recipes.md`/`docs/assets.md`; `playos explain recipe.valid` works.
   `context.py`: templates 9 (entries include `recipes`), docs 16 (+ `docs/recipes.md`),
   limits add recipe/canvas limits (bounded), payload stays ≤ 96 KiB deterministic.
   `mcp.py`: tools 17 → **18** with `sdk_asset_generate{kind, seed, out}` (in-process,
   same payload as CLI) and `sdk_project_new` `recipe?`; strict schemas.
   `project_agents.py`: optional recipe section. Docs `docs/agent-api.md` updated
   (18 tools, recipe args/fields). Tests updated: `test_playos_agent.py` catalogue/
   templates/docs counts, `test_playos_mcp.py` `EXPECTED_TOOLS` + templates length,
   `test_playos_cli.py` `TEMPLATE_IDS`, `test_playos_check.py` check IDs/list.
9. **No runtime/ABI/image change:** no `libplayos`, compositor, shell, init, kernel,
   image, or sandbox change; recipes/generators live in project content and host
   tooling. Games still use raylib/SDL3/ALSA/`libplayos`; `PLAYOS_API_VERSION` unchanged;
   no `versions.lock` change (playos-tools/skills/spec only).
10. **Docs/skills/bundle/checker:** new `docs/recipes.md` (schema, behavior matrix,
    runtime rules, generator kinds/PRNG/limits, authoring + `--recipe` workflow,
    examples); update `docs/assets.md` (`asset generate`), `cookbook.md`, `sdk.md` (CLI
    table `asset generate`, check-ID table `recipe.valid`, nine templates/profile
    matrix), `agent-api.md`, `quickstart.md`, `graphics.md`, `session.md` (9 templates),
    README/AGENTS/quickstart template counts (eight → nine), `playos-skills`
    `SKILL.md`/`references/{sdk,raylib}.md` recipe workflow + generator commands +
    limits. Register `raylib-recipe` in `templates.py`, `validate-templates.sh` (device
    ES3/GL43, desktop, session when payload; asset check + recipe check + manifest +
    README tokens), `export-sdk-bundle.sh` `canonical_templates` + file check,
    `check-sdk-docs.sh` required files/tokens (`docs/recipes.md`, `assetgen.py`,
    `recipe.py`, `schemas/game-recipe-v1.json`, tests, template files,
    `raylib-recipe`/`arcade-dodge`/`star-shooter`/`brick-breaker`/`game-recipe-v1`/
    `recipe.valid`/`asset generate`/`Sprint 138`, updated counts). New
    `sdk/tests/test_playos_s138.py` (validator positive/negative, schema pin,
    generators golden/format/errors, `new --recipe`, staging, MCP new/asset-generate,
    level→recipe.valid).

---

## Design

```text
playos new raylib-recipe my-game --recipe star-shooter [--json]
  -> templates/raylib-recipe (runtime C99 + shared assets + README)
  -> data/recipe.json (chosen pack; recipes/ removed), manifest.json, playos.lock.json, AGENTS.md
playos asset generate palette --seed 7 --out assets/palette.json
playos asset generate sprite  --seed 7 --out assets/player.png   -> playos asset check
playos asset generate level   --seed 7 --out data/recipe.json    -> playos check (recipe.valid)
playos build my-game --profile session && playos session my-game --launch --screenshot preview.png --json
```

`data/recipe.json` (sketch):

```json
{
  "schema": "game-recipe-v1",
  "id": "star-shooter",
  "title": "Star Shooter",
  "genre": "shooter",
  "version": "1.0.0",
  "palette": {"bg": "#0b1a2b", "fg": "#eaf2ff", "accent": "#39c5ff"},
  "player": {"sprite": "assets/player.png", "movement": "horizontal", "speed": 220,
             "lives": 3, "fire": "bullet", "fire_interval_s": 0.25, "size": 32},
  "entities": [
    {"id": "enemy", "kind": "enemy", "behavior": "patrol", "sprite": "assets/enemy.png",
     "size": 32, "speed": 90, "hits": 1, "score": 10},
    {"id": "star", "kind": "collectible", "behavior": "drift", "sprite": "assets/collectible.png",
     "size": 24, "speed": 60, "score": 5}
  ],
  "levels": [
    {"id": "wave-1", "spawns": [
      {"entity": "enemy", "pattern": "top", "count": 6, "interval_s": 0.8, "delay_s": 0},
      {"entity": "star", "pattern": "random", "count": 2, "interval_s": 2.0, "delay_s": 1.0}
    ]}
  ],
  "rules": {"objective": "score", "target_score": 100, "duration_s": 60},
  "audio": {"shoot": "assets/sfx.wav", "hit": "assets/sfx.wav"}
}
```

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | `assetgen.py` (PRNG/PNG/WAV/JSON generators), `recipe.py` (validator + bundled schema pin), `templates/raylib-recipe` (C99 runtime + shared assets + 3 packs + default `data/recipe.json`), `templates.py` (`recipes` metadata, `--recipe`, scaffold cleanup), `cli.py` (`asset generate`, `new --recipe`), `check.py` (`recipe.valid`), `codes.py`/`context.py`/`project_agents.py`/`mcp.py` extensions, `session.py`/`run.py` `data/` staging, `validate-templates.sh`, `docs/recipes.md` + docs/README/AGENTS/checker, `test_playos_s138.py` + existing test updates |
| `playos-spec` | `schemas/game-recipe-v1.json`, `src/testing.md` check table, `src/sdk-agent-surface.md` recipe/generator additions, `SUMMARY.md`, roadmap/post-mvp |
| `playos-refdistro` | `scripts/export-sdk-bundle.sh` canonical/verify list for `raylib-recipe`; no image change/pin bump |
| `playos-skills` | `SKILL.md`/`references/{sdk,raylib}.md`: recipe workflow, generator commands, limits, `docs/recipes.md` |
| `playos-memorymap` | Close-out STATUS/pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S138-T1 | `game-recipe-v1` schema (`playos-spec/schemas/` + bundled copy + `SCHEMA_SHA256` pin test), `recipe.py` hand-written validator (bounds/matrix/refs/symlinks/strict fields), `docs/recipes.md` contract section; `testing.md` `recipe.valid` row; `codes.py`/`context` catalogue entries | `playos-spec`, `playos-tools` | done (2027-01-01) |
| S138-T2 | `templates/raylib-recipe`: C99 bounded JSON parser + generic runtime (kind×behavior matrix, objectives, lives/score/invuln, saves, audio, lifecycle, virtual canvas, error exits), CMake (es3/gl43), manifest/README, shared valid assets, default `data/recipe.json`, 3 bundled packs (`arcade-dodge`, `star-shooter`, `brick-breaker`) | `playos-tools` | done (2027-01-01) |
| S138-T3 | Stage `data/` in session `_stage_game` and `run.stage_payload` (emulator/device deploy) with safe bounded regular-file copy; tests for recipe payload staging | `playos-tools` | done (2027-01-01) |
| S138-T4 | `playos new --recipe`: `templates.py` registry + `recipes` metadata parsing/listing (every entry `recipes: []|[{id,title,genre}]`), pack install to `data/recipe.json`, strip `recipes/`, validate installed recipe, `--json` fields, `playos templates list --json`/human, `project_agents.py` recipe section, `context.py` template entry `recipes`, `mcp.py` `sdk_project_new` `recipe?` + tests | `playos-tools` | done (2027-01-01) |
| S138-T5 | `assetgen.py` + `playos asset generate` for palette/icon/sprite/sfx/music/level: locked LCG PRNG, stored-deflate PNG + CRC/Adler, 16-bit PCM WAV, JSON schemas, bounds/atomic writes/error codes, golden sha256 + `asset check`/`recipe.valid` integration tests; `mcp.py` `sdk_asset_generate` + `context`/`codes` (131 entries) + `explain` tests; `agent-api.md` update | `playos-tools` | done (2027-01-01) |
| S138-T6 | `recipe.valid` in `playos check` (append to `CHECK_IDS`, skip when no recipe, fail evidence), `docs/sdk.md` check table + `docs/assets.md` (`asset generate`), negative/positive fixtures + `playos test` report coverage | `playos-tools`, `playos-spec` | done (2027-01-01) |
| S138-T7 | Registry everywhere: `validate-templates.sh` (raylib-recipe device es3/gl43 + desktop + session when payload; asset check/recipe check/manifest/README), `export-sdk-bundle.sh` canonical list/file check, `check-sdk-docs.sh` required files/tokens/paths/global template loops, README/AGENTS/quickstart/graphics/sdk counts (eight → nine), `sdk-verify.yml` check, all hard-coded template/check/tool-count tests (`test_playos_cli/check/agent/mcp/session`) | `playos-tools`, `playos-refdistro` | done (2027-01-01) |
| S138-T8 | Docs/skills + end-to-end evidence: `docs/recipes.md` (authoring, behavior/runtime rules, generators/PRNG/limits, examples), cookbook/sdk/quickstart/graphics/session links, `playos-skills` `SKILL.md` + `sdk.md`/`raylib.md`; build/check/session runs for all 3 packs (real headless Weston `session --launch --screenshot`), device musl builds for all 3, generator demos, checker/skills/spec evidence | `playos-tools`, `playos-skills`, `playos-spec` | done (2027-01-01) |
| S138-T9 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked checks (SDL3 recipe runtime, on-Ally run, optional exported bundle sanitizer if not run) | `playos-spec`, `playos-memorymap` | done (2027-01-01) |

---

## Acceptance Criteria (exit)

1. `game-recipe-v1` schema exists in `playos-spec/schemas/` and `playos-tools` bundled
   schemas with a matching SHA-256 pin and byte-equality test; `recipe.py` validates
   positive/negative fixtures (malformed JSON, unknown field/behavior/kind, out-of-bounds
   numbers/counts, bad matrix, unsafe/missing/symlink asset refs, oversized file) with
   `{code,field,message}` errors; `playos check` reports 9 fixed IDs with `recipe.valid`
   pass on valid recipes, fail on invalid recipes and `skip` on non-recipe projects;
   documented in `testing.md`/`docs/sdk.md`/`playos explain recipe.valid`.
2. `templates/raylib-recipe` builds for device (musl, es3 and gl43) and session (host)
   with zero new warnings and launches under `playos session --launch --screenshot` (real
   headless Weston acceptable) for all three bundled packs (`arcade-dodge`,
   `star-shooter`, `brick-breaker`), reaching `GameStarted`/clean TERMINATE and producing
   non-empty 1280×720 PNGs; input/lifecycle use `libplayos`; best score uses
   `playos_storage_*`; invalid/missing recipe exits non-zero with a clear log.
3. `playos new raylib-recipe <dir> --recipe <pack>` scaffolds a valid project
   (`manifest.json`, `playos.lock.json`, `AGENTS.md`, README, `data/recipe.json`, assets;
   no `recipes/` dir), `--json` reports `recipe`/`recipe_path`; unknown/missing pack is
   exit 2 `unknown_recipe`; default `arcade-dodge` works; `playos templates list --json`
   and `playos context --json` expose 9 templates and `recipes` metadata without breaking
   existing fields.
4. `playos asset generate <kind> --seed N --out PATH` works for palette/icon/sprite/sfx/
   music/level with stdlib only; identical seed/kind gives byte-identical output (golden
   sha256 per kind); PNGs/WAVs pass `playos asset check`; `level` output passes
   `recipe.valid` in a raylib-recipe project; unknown kind/bad args return structured
   exit-2 JSON errors, write failures exit 1 `asset_write_failed`; no network/input
   mutation; `sdk_asset_generate` MCP tool (18 tools total) returns the same payload.
5. Staging copies `data/` for session/emulator/device payloads; a recipe project runs in
   `playos session` (evidence) and stages `data/recipe.json` (tests).
6. Registry/docs/bundle/checker updated: `templates.py`, `validate-templates.sh`,
   `export-sdk-bundle.sh`, `check-sdk-docs.sh`, `docs/recipes.md`, sdk/assets/cookbook/
   quickstart/graphics/session/agent-api, README/AGENTS, `playos-skills`;
   `python3 -m unittest discover -s sdk/tests`, `check-sdk-docs.sh`,
   `playos-skills/scripts/check-repo.sh`, `check-sprints.sh`, `mdbook build` all pass.
7. Result records evidence, limits and parked checks; no OS image/ABI/runtime change and
   no `versions.lock` change.

---

## Test Strategy

- **Host (Python unittest, stdlib):** new `sdk/tests/test_playos_s138.py`: recipe
  validator positive/negative fixtures + schema pin/byte equality; generators golden
  sha256 per kind, repeated-run byte identity, format/bounds/`asset check` integration,
  `level` → fresh raylib-recipe scaffold → `recipe.valid` pass; `playos new --recipe`
  structure/JSON/strip/unknown/default/`recipe_invalid`; `templates list`/context
  `recipes` metadata; staging `data/` in session + emulator/device payload helpers; MCP
  `sdk_asset_generate`/`sdk_project_new` recipe. Existing suites updated for 9 templates,
  9 check IDs, 18 MCP tools, 131 catalogue entries, 16 docs (`test_playos_cli.py`,
  `test_playos_check.py`, `test_playos_agent.py`, `test_playos_mcp.py`,
  `test_playos_session.py`, `test_playos_asset.py`).
- **Template/build matrix:** `validate-templates.sh` entries build `raylib-recipe` for
  device es3/gl43 + desktop + session (when payload), assert musl/host/NEEDED, asset
  check + `recipe.valid`; existing templates unaffected; all three packs build device +
  session in the evidence run.
- **Session smoke:** headless Weston (`weston --backend=headless-backend.so`, 1280×720)
  + `playos session <recipe-project> --launch --screenshot preview.png --json` for each
  of the three packs; assert `GameStarted`/clean exit/logs + PNG metadata; template
  default pack also in `validate-templates.sh`. S139 consumes these as acceptance
  fixtures.
- **Bundle/checker:** `check-sdk-docs.sh` (new files/tokens/paths/counts),
  `export-sdk-bundle.sh` canonical list + verification when an exported SDK/bundle run
  is available, skills `check-repo.sh`, `check-sprints.sh`, `mdbook build`.
- **Device:** device musl builds (`build-device.sh`) required for the template and all
  three packs; on-Ally run optional/parked (host headless-Weston session run is the
  evidence bar).

---

## Risks

| Risk | Mitigation |
|---|---|
| Recipe layer grows into an engine/scripting platform | Strict schema with `additionalProperties:false`, fixed kind×behavior matrix, explicit numeric/array/file caps, no eval/scripting; runtime stays a small interpreter; extensions require a new schema version/sprint. |
| New template breaks registry/checker/bundle surfaces | T7 enumerates every registry (templates.py, validate-templates, check-sdk-docs, sdk-verify, export-sdk-bundle, docs counts, skills, tests) and greps before editing; run all checkers. |
| Generators non-deterministic or heavy | Locked LCG PRNG, stored-deflate PNG + CRC/Adler, fixed sizes/durations, explicit ordering, golden sha256 tests, stdlib only. |
| Generated assets/recipes fail SDK rules | Generators emit only locked formats; T5/T6 tests validate every kind through `playos asset check`/`recipe.valid`; negative fixtures confirm rejection. |
| Runtime template bloat / warning / C99 parser bugs | Minimal C99 fixed-array runtime, bounded strict JSON parser, zero warnings on device musl + host, CTest/host build + session run before close-out. |
| `data/recipe.json` missing at runtime | T3 stages `data/` in session/emulator/device payloads with tests; `playos session` screenshot evidence for each pack. |
| Output/assets paths unsafe | Safe project-relative path validation for recipe refs; reject `..`/absolute/symlinks/missing files; bounded reads; atomic generator writes refusing directory/symlink targets. |
| Cross-sprint dependency drift (S130/S137) | Both are landed with green tests/checker; extend `codes.py`/`context.py`/`mcp.py`/`AGENTS.md` rather than duplicating parsers/catalogues; drift tests catch omissions. |
| Hard-coded 8-template/17-tool/8-check counts break | T4/T5/T7 enumerate every count/list in tests, checker, docs, skills and scripts; update together and run all checks. |


---

## Result (2027-01-01)

**Implemented.**

- **T1 schema/validator/docs** — `playos-spec/schemas/game-recipe-v1.json` + bundled
  `sdk/py/playos_cli/schemas/game-recipe-v1.json` with `SCHEMA_SHA256`
  `4b3767a6dc675f235c29d3bb6daa46c8378886166fd3573ab8e851cf5d02dc26` and byte-equality
  test; hand-written stdlib `recipe.py` validator (strict objects, exact bounds, kind×
  behavior matrix, grid cols/rows/count, rules, safe existing `.png`/`.wav` refs,
  64 KiB cap, duplicate-key rejection, `{code,field,message}` errors); spec contract
  `src/game-recipes.md`, `testing.md` `recipe.valid` row, `SUMMARY.md`, `AGENTS.md`,
  `post-mvp.md`.
- **T2 `raylib-recipe` template** — `templates/raylib-recipe/` (`src/main.c`,
  `src/recipe.c` bounded strict JSON parser, `src/recipe.h`, CMake es3/gl43, README,
  manifest `com.example.template-raylib-recipe`), shared valid assets
  (`icon.png` 128×128, `player/enemy/collectible/hazard/brick/ball.png` 64×64,
  `sfx.wav` 44.1 kHz 16-bit), default `data/recipe.json` and three bundled packs
  (`recipes/arcade-dodge.json`, `star-shooter.json`, `brick-breaker.json`). Runtime
  implements virtual 1280×720 canvas, fixed-capacity entities/projectiles, controller
  input, lives/invulnerability/scoring, objectives `survive`/`score`/`clear`,
  `playos_storage_*` best score (immediate save on win/lose), guarded raylib audio,
  lifecycle pause/terminate and non-zero exit on missing/invalid recipe. Follow-up
  `1e06409` fixed `top` spawn placement so non-`drift` entities (patrol/shoot) start
  visible and are reachable, added the runtime logs (controller transitions, life lost,
  score, won/lost, best-score saved) and immediate best-score save on win/lose;
  `ccd423e` untracked template build dirs and added the `build-*/` ignore rule.
  Zero C warnings on host GCC 13.3 and musl GCC 15.3.
- **T3 staging** — `session._stage_game` and `run.stage_payload` now copy `data/`
  alongside `assets/`/`resources/` through a sorted bounded regular-file copy
  (`copy_payload_tree`, symlinks skipped, 4000 files / 256 MiB cap) so recipe projects
  work in session/emulator/device deploy; tests cover `stage_payload` and
  `session._stage_game`.
- **T4 `playos new --recipe` + metadata** — `templates.py` registry entry
  `raylib-recipe` (cmake, es3/gl43, project files incl. `data/recipe.json`),
  `list_templates` adds `recipes: [{id,title,genre}]` (sorted; `[]` for other
  templates), `--recipe` installs the pack to `data/recipe.json`, validates it
  (`recipe_invalid` exit 1 on broken pack), strips the template `recipes/` dir, reports
  `recipe`/`recipe_path`; unknown pack / non-recipe template exits 2 `unknown_recipe`;
  `AGENTS.md` recipe section; `context.py` template `recipes` + `docs/recipes.md` + 10th
  limit; `mcp.py` `sdk_project_new recipe?`.
- **T5 generators + agent surface** — new `assetgen.py` and
  `playos asset generate <kind> --seed N --out PATH [--json]` for palette/icon/sprite/
  sfx/music/level with locked LCG PRNG, stored-deflate PNG + CRC/Adler, 16-bit PCM WAV,
  atomic writes and `playos-asset-generate-v1` payload. Golden SHA-256 (seed 7):
  palette `1afa9028…`, icon `758b20bd…`, sprite `713bafa3…`, sfx `843074ad…`, music
  `4cfa40c7…`, level `8f5f56fd…`; repeated runs byte-identical; generated PNG/WAV pass
  `playos asset check`; generated `level` passes `recipe.valid` inside a `raylib-recipe`
  project. Catalogue grows to **131** entries (114 error + 9 check + 8 asset-finding:
  + `unknown_recipe`, `recipe_invalid`, `unknown_asset_kind`, `asset_write_failed`,
  `recipe.valid`); MCP tool count 17 → **18** (`sdk_asset_generate`).
- **T6 `recipe.valid`** — appended as the 9th `check.CHECK_IDS` entry after
  `sdk.api_compatibility` (severity error); `data/recipe.json` absent → `skip`, present →
  bounded parse/validate with `evidence.errors`, symlink → fail; `codes.py`
  `CHECK_CODES`, `docs/sdk.md` check table, `testing.md` row, `playos explain
  recipe.valid` updated.
- **T7 registry/docs/tests/churn** — `validate-templates.sh` passes for all templates
  including `raylib-recipe` device es3/gl43, desktop and session (plus asset check,
  `recipe.valid`, manifest/README); fixed pre-existing `build-session.sh` executable
  mode (`100644` → `100755`) exposed by the session validation loop;
  `export-sdk-bundle.sh` canonical list + manifest file check; `sdk-verify.yml` recipe
  check + generator smoke; `check-sdk-docs.sh` **797 checks / 0 failures** (was 694);
  full SDK unittest suite **207/207** (was 194; +13 `test_playos_s138.py`); updated
  `test_playos_cli/check/agent/mcp/lock_sdk/bundle.py` counts/lists (9 templates,
  9 checks, 18 tools, 131 codes, 16 docs); `docs/recipes.md` (11.6 KB), `sdk`/`assets`/
  `agent-api`/`quickstart`/`cookbook`/`graphics`/`session`/`troubleshooting`/README/
  AGENTS and template READMEs (eight → nine); `playos-skills` `SKILL.md` +
  `references/{sdk,raylib}.md` §6c; installed skill refreshed; `check-repo.sh` 0 failures.
- **T8 end-to-end evidence** — each pack scaffolded with `playos new raylib-recipe
  --recipe <pack>`, validated (`validate`/`check`/`asset check`), built for device (musl,
  `ld-musl-x86_64.so.1`) and session, and run under real headless Weston 13.0.0
  (`playos session --no-build --launch --screenshot --json`): `arcade-dodge` PNG 1280×720
  / 37,818 B / sha256 `4909c200828e…`, `star-shooter` PNG 37,840 B / `8d3943926b43…`,
  `brick-breaker` PNG 39,790 B / `2da908d1cc2a…` (visually verified: HUD/player for all
  packs, brick grid for brick-breaker); all `launched:true`, pids/session/compositor/
  shell exit codes `0`. Invalid recipe copy run directly exits `1` with
  `[recipe] rules.duration_s is required for survive`. `validate-templates.sh` passes all
  template builds including session.
- **T9 close-out** — roadmap/post-mvp/STATUS/MODULES/root `AGENTS.md` updated; no
  `versions.lock` change (playos-tools/skills/spec/refdistro script only; no image/runtime
  change).

**Post-close-out verification (2027-01-01; parked items closed):**

- **ROG Ally device run** (`192.168.0.115`, dev image spec `671d461`, shell `0b98444`,
  kernel 7.4.0; AMD Radeon Graphics GLES 3.2 Mesa 26.3.2, ALSA audio): deployed recipe
  projects via `playos deploy` and launched them through devd. Verified:
  - lose path: `lost: score=0 lives=0 elapsed=0.4` with `life lost: lives=0` and
    auto-restart;
  - win/best-score path: `score=10`/`score=20`, `won: score=20 best=20 elapsed=0.0`,
    immediate `best score saved: 20`, `/data/profiles/default/saves/com.example.rog-win/
    recipe-best.txt` = `20`;
  - controller input path: devd virtual pad primary (physical X-Box pad temporarily
    unbound, rebound afterwards) → libplayos `found gamepad: PlayOS Virtual Gamepad
    (/dev/input/event14)`, `controller connected`, SOUTH fire scored `score=10`, LEFT_X
    moved the player (1920×1080 screenshot `/tmp/rog-recipe/shots/star-moved.png`, HUD
    `score 10 best 10 lives 3`). Physical pad detection (`Microsoft X-Box 360 pad`) was
    also observed; real physical button presses were not manually exercised.
  - Test games/saves removed and virtual pad destroyed; physical pad restored to
    `/dev/input/event6`.
- **Exported SDK bundle verification** — `export-sdk-bundle.sh --target ally --version
  0.3.50` produced `/tmp/s138-bundle/playos-sdk-0.3.50-linux-x86_64.tar.xz`
  (`sha256 c5c44ff0f4abef3acf0a907c21d8e0acf11eeb1027e0a0d4d7bd845110fdff5c`); clean
  extraction verification passed `doctor`, `sdk info`, `new/validate/build device+desktop`,
  `templates` (including `raylib-recipe` es3/gl43/desktop and session), `smoke.sh` and
  `validate-templates.sh`. The bundle script now excludes template `build-*`
  directories from staging (local untracked build dirs had been present in the first
  archive).

**Commits:** `playos-tools` `7c6746b` (`tools: game recipes, recipe runtime template and
procedural asset generators (S138)`), follow-ups `1e06409` (`tools: recipe runtime
top-spawn visibility, objective logs and immediate best-score save (S138)`) and
`ccd423e` (`tools: untrack recipe template build dirs and ignore build-* directories`);
`playos-skills` `b8a5140` (`skills: document S138 recipes and procedural content`);
`playos-refdistro` `412fbd8` (`refdistro: include raylib-recipe in SDK bundle templates
(S138)`) plus the bundle-staging prune commit; this spec realignment commit;
`playos-memorymap` STATUS/Pins commits.

**Parked / not verified (still open):**

- SDL3 recipe runtime, multi-frame `sprite` sheets, per-kind generator flags and recipe
  cloud fields are out of v1 scope (documented in `docs/recipes.md`/`game-recipes.md`).
- Real physical gamepad button presses were not manually exercised on the Ally; the devd
  virtual gamepad was attached as the primary controller and exercised the same libplayos
  evdev/input path (movement/fire/scoring), and the physical X-Box pad was detected as
  connected and restored afterward.
- Golden SHA-256 generator tests ran on Linux x86_64; PNG/WAV encoders were designed for
  cross-version determinism (stored deflate, integer waveforms) but other platforms were
  not executed.
- Real on-device long play to a natural `survive`/`clear` win (beyond the deterministic
  test recipes) and Store/entitlement flows for recipe projects remain out of scope.
