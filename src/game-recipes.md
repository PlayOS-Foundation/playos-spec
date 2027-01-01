# Game Recipes and Procedural Content Kit (Sprint 138)

Status: implemented 2027-01-01. Related: [Sprint 138](sprints/Sprint-138.md),
[Sprint 130](sprints/Sprint-130.md), [Sprint 137](sprints/Sprint-137.md),
[Sprint 139](sprints/Sprint-139.md),
[`playos-spec/schemas/game-recipe-v1.json`](../schemas/game-recipe-v1.json),
[`playos-tools/docs/recipes.md`](https://github.com/PlayOS-Foundation/playos-tools/blob/main/docs/recipes.md).

## Contract

A PlayOS recipe is a bounded declarative JSON document (`game-recipe-v1`) interpreted by
the `templates/raylib-recipe` C99 runtime. Recipes are data only: strict objects
(`additionalProperties: false`), explicit numeric/array bounds, safe project-relative
`.png`/`.wav` references, no scripting/eval and no executable references.

- **Canonical location:** `data/recipe.json` (no manifest change; manifest stays
  `game-manifest-v1`). File cap 64 KiB; duplicate JSON keys rejected.
- **Top-level:** `schema: "game-recipe-v1"`, `id` (slug `[a-z0-9][a-z0-9-]{0,31}`),
  `title` (1..80), `genre` (slug 1..24), `version` (`N.N.N`), `palette`
  (`bg`/`fg`/`accent` required, optional `danger`, `#RRGGBB`), `player` (`sprite` .png,
  `movement: free|horizontal`, `speed` 40..400, `lives` 1..9, `fire: none|bullet`,
  optional `fire_interval_s` 0.05..3.0 default 0.25, `size` 8..128 default 32),
  `entities` (1..32), `levels` (1..8), `rules`, optional `audio`
  (`shoot`/`hit`/`pickup` .wav).
- **Entities:** unique `id`, `kind` (`enemy|hazard|collectible|brick|ball`), `behavior`
  (`static|patrol|drift|chase|shoot|bounce`), `sprite` (.png), `size` 8..128, `speed`
  0..600, optional `hits` 1..10 default 1, `score` 0..10000 default 0. Behavior matrix:
  `static`→enemy/hazard/collectible/brick; `patrol`→enemy/hazard; `drift`→enemy/hazard/
  collectible; `chase`→enemy/hazard; `shoot`→enemy; `bounce`→ball.
- **Levels:** unique `id`, `spawns` 0..32 entries `{entity ref, pattern:
  top|sides|random|grid, count 1..64, interval_s 0.1..10 default 1.0, delay_s 0..300
  default 0}`; `grid` requires `cols` 1..16 + `rows` 1..8 with `count == cols*rows`
  (product bounded by `count`, ≤ 64); other patterns reject `cols`/`rows`.
- **Rules:** `objective` (`survive|score|clear`); `duration_s` 5..600 (required for
  `survive`, optional time limit otherwise); `target_score` 1..1000000 (required for
  `score`, rejected otherwise).
- **Validation:** hand-written stdlib `sdk/py/playos_cli/recipe.py` (no JSON-Schema
  library); bundled schema copy `sdk/py/playos_cli/schemas/game-recipe-v1.json` with a
  `SCHEMA_SHA256` pin and byte-equality test against this repository. Errors are
  `{code, field, message}` lists.

## Checks and agent surface

- **`playos check`:** ninth fixed check ID `recipe.valid` (after `sdk.api_compatibility`,
  severity `error`). Absent `data/recipe.json` → status `skip`; present → strict bounded
  read/parse/validation with `evidence.errors`; symlinked recipe path fails. Report shape
  `playos-test-report-v1` is unchanged; `testing.md` and `docs/sdk.md` list the ID.
- **Catalogue:** `codes.py` grows to 131 entries (114 error incl. `unknown_recipe`,
  `recipe_invalid`, `unknown_asset_kind`, `asset_write_failed`; 9 check incl.
  `recipe.valid`; 8 asset-finding). `playos explain recipe.valid` works.
- **Context/MCP:** `playos context --json` has 9 templates (each with `recipes`
  `[{id,title,genre}]`), 16 docs, 10 limits; `playos mcp` has 18 tools
  (`sdk_asset_generate{kind,seed,out}`, `sdk_project_new{...,recipe?}`).
- **Scaffolding:** `playos new raylib-recipe <dir> [--recipe PACK]` installs the selected
  pack (default `arcade-dodge`) to `data/recipe.json`, validates it, removes the template
  `recipes/` dir, writes lockfile + `AGENTS.md` (recipe section); unknown pack → exit 2
  `unknown_recipe`; broken bundled pack → exit 1 `recipe_invalid`. Bundled packs:
  `arcade-dodge`, `star-shooter`, `brick-breaker` under
  `templates/raylib-recipe/recipes/` sharing the template asset set.

## Runtime template and generators

- **`templates/raylib-recipe`** (C99, CMake es3/gl43, device/desktop/emulator + session
  build): fixed-buffer strict JSON parser and generic interpreter on a virtual 1280×720
  canvas; caps 256 live entities / 128 projectiles; controller input (`libplayos`),
  lives/invulnerability/scoring, objectives (`survive`/`score`/`clear`), best score via
  `playos_storage_*` (saved immediately on win/lose and on clean exit), guarded raylib
  audio, lifecycle pause/terminate, clear error log + non-zero exit on missing/invalid
  recipe. `top`-spawned `drift` entities start above the canvas (`y = -size`); other
  behaviors start visible (`y = size/2 + 60`). Runtime logs recipe load, controller
  connect/disconnect, life lost, score, won/lost, and best-score saves. No cloud calls;
  SDL3 runtime parked.
- **`playos asset generate <kind> --seed N --out PATH [--json]`** (stdlib-only
  `assetgen.py`): kinds `palette` (JSON), `icon` (128×128 PNG), `sprite` (64×64 PNG),
  `sfx` (44.1 kHz mono 16-bit WAV 250 ms), `music` (22.05 kHz mono 16-bit WAV 2 s loop),
  `level` (complete `game-recipe-v1` JSON referencing the canonical template assets).
  Locked PRNG: 32-bit LCG `state = (1664525*state + 1013904223) & 0xFFFFFFFF`,
  `state0 = (seed ^ 0x9E3779B9) & 0xFFFFFFFF`; PNG uses stored (uncompressed) deflate
  blocks + CRC/Adler for cross-version determinism; WAV uses integer waveforms. Same
  kind+seed = byte-identical output (golden SHA-256 tests); `--json` returns
  `playos-asset-generate-v1`; outputs pass `playos asset check`; `level` passes
  `recipe.valid` inside a `raylib-recipe` project. Unknown kind exits 2
  `unknown_asset_kind`; bad seed/args exit 2 `usage`; write failure exits 1
  `asset_write_failed`. `asset generate` adds no new `asset.*` finding IDs.
- **Staging:** `session._stage_game` and `run.stage_payload` (emulator/device deploy)
  copy `data/` alongside `assets/`/`resources/` with a sorted bounded regular-file copy
  (symlinks skipped).

## Consumers

- **S139 (generated-game acceptance):** recipe packs and generated projects are
  acceptance fixtures; `level` output + `recipe.valid` are acceptance steps.
- **Templates/agents:** `raylib-recipe` is the ninth canonical template
  (`templates.py` registry, `validate-templates.sh`, `export-sdk-bundle.sh`,
  `check-sdk-docs.sh`, bundle, docs and skills); bundled recipe packs are exposed by
  `playos templates list --json` and `playos context --json`.

## Limits and parked scope

- No scripting/eval, no recipe cloud fields, no per-kind generator flags in v1,
  single-frame `sprite` (multi-frame sheets need a new schema/generator sprint), no SDL3
  recipe runtime. On-Ally runs remain optional/parked; host headless-Weston
  `playos session --launch --screenshot` is the evidence bar.
- No `libplayos`/compositor/shell/init/image/ABI change and no `versions.lock` change.
