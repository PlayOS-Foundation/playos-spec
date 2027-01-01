# SDK Assets, Audio, Shaders and Localization (Sprint 130)

Status: implemented 2027-01-01. Related: [Sprint 130](sprints/Sprint-130.md),
[Sprint 137](sprints/Sprint-137.md), [Sprint 138](sprints/Sprint-138.md),
[Sprint 139](sprints/Sprint-139.md), [`playos-tools/docs/assets.md`](https://github.com/PlayOS-Foundation/playos-tools/blob/main/docs/assets.md).

## Contract

`playos asset check [dir] [--json] [--report FILE]` validates the content a project ships
with, **read-only** and **stdlib-only** (no external tools, no pixel/audio decoding, no
network, no file modification):

- **Report:** deterministic `playos-asset-check-v1` object — `schema`, `ok`, `command`,
  `project {id,name,version}`, `findings[]` (`id`, `severity` `error|warning`, project-
  relative `path`, `message`, optional `detail`/`hint`), `summary {errors,warnings,
  files_scanned}`, `warnings`, `parked`. Findings sorted by `(path, id, message)`; no
  timestamps or absolute paths. `ok` is false iff any error-severity finding exists.
- **Exit codes:** `0` ok; `1` error finding(s) or missing/unreadable project/manifest;
  `2` usage/invalid arguments. `--report FILE` writes the same object atomically (`-` =
  stdout JSON document).
- **Finding IDs (stable):** `asset.manifest`, `asset.path`, `asset.icon`, `asset.image`,
  `asset.audio`, `asset.shader`, `asset.locale`, `asset.size` (severities fixed as in
  Sprint 130 / `docs/assets.md`). Any new ID is a spec change.
- **Scope/bounds:** scans `assets/`, `resources/`, `shaders/`, `data/` + the manifest icon
  path; no symlinks; skips dotfiles/dot dirs, `build*`, `dist`, `out`, `target`, `zig-out`,
  `node_modules`, `cmake-build`, `__pycache__`; `MAX_FILES=2000`, warn > 8 MiB, skip deep
  parse > 16 MiB, image dims `1..8192`, icon PNG square `32..1024` px ≤ 4 MiB, shader/
  locale ≤ 1 MiB, locale ≤ 5000 keys (key ≤ 128, value ≤ 4096), header reads ≤ 64 KiB.
- **Rules:** icon must be square PNG; PNG (IHDR/CRC/colour-type) and JPEG (SOF) headers
  validated for general images; audio headers for `.wav/.ogg/.mp3/.flac` (raylib formats),
  other audio-like extensions warn; shaders checked statically (UTF-8 text or `.spv`
  magic/size — no compiler invocation); locales per the convention below.
- **Localization convention (no manifest schema change):** files live at
  `assets/locales/<locale>.json`, `<locale>` matching `^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$`;
  flat JSON object mapping non-empty string keys to string values; UTF-8 without BOM;
  duplicate keys rejected; `en.json` is required whenever `assets/locales/` exists and is
  the key baseline; missing/extra keys in other locales are warnings. Runtime locale
  selection is out of scope (games load the files).
- **Parked scope:** `playos asset optimize`/conversion and `glslangValidator` compile
  verification are not implemented (the build compiles Vulkan SPIR-V via
  `PlayOSShaders.cmake`). No manifest field/schema change.

## Consumers

- **S137 (agent surface):** catalogues the finding/error codes in `playos explain`/
  `playos context` and exposes `sdk_asset_check` in `playos mcp`.
- **S138 (recipes + procedural kit):** `playos asset generate` output must pass
  `playos asset check` (validator/generator contract).
- **S139 (generated-game acceptance):** `asset_check` is an acceptance step
  (`playos asset check --json`; error findings fail the step).
- **Templates/samples:** `templates/raylib-2d-starter` and `playos-samples/sdk-reference`
  ship `assets/locales/en.json`; all canonical templates and samples pass the check
  (`.mod/.xm` audio in two samples produce warnings only).
