# Sprint 130 — Asset, Audio and Localization Pipeline

**Goal:** Give game developers and AI agents a safe, repeatable way to validate and
prepare the content games ship with — including procedurally generated assets — covering
manifest-referenced assets, icons, images, audio files, shaders and localization strings,
exposed through a machine-readable `playos asset` command and copyable template
conventions. This is the validation layer for the agent-native content loop: every
generator in [Sprint 138](Sprint-138.md) must emit output that passes this check.

**Primary outcome:** `playos asset check <game> [--json] [--report FILE]` inspects a
project’s assets against the SDK’s documented rules (PNG/JPEG/icon format+dimensions,
audio headers, shader/SPIR-V sanity, locale JSON/parity) and reports deterministic
`playos-asset-check-v1` findings with stable IDs/severities/paths (`ok`, `summary`,
`warnings`, `parked`); a template and a sample demonstrate the asset + locale layout;
generated CI and [Sprint 139](Sprint-139.md) acceptance consume the check; no new runtime
dependency is required (stdlib-only static analysis, no external tools invoked).

**Status:** 🟢 Done (2027-01-01) — implemented and tested (host); decisions below are
locked.

**Sequencing:** Recommended order in the agent-native track: **S130 (this sprint) →
S137 (agent surface) → S138 (recipes + procedural content kit) → S131 (crash/diagnostics)
→ S139 (generated-game acceptance)**. S130 is independent and lands first so S137 can
catalogue its findings/error codes and expose `playos asset check` through `playos
context`/`playos explain`/`playos mcp`; S138 depends on this sprint’s `playos asset`
command family and rules; S139 consumes `playos asset check` as its `asset_check` step.
Independent of ABI/runtime changes. Touches `playos-tools`, `playos-samples`,
`playos-spec` (asset/localization conventions only — **no manifest schema change**),
`playos-skills`, `playos-memorymap`. No OS image or platform API change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-samples playos-spec playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-tools/docs/sdk.md`, `docs/graphics.md`, `docs/sdl3-porting.md`,
`playos-tools/templates/*/manifest.json` and assets, `playos-tools/sdk/py/playos_cli/{cli,manifest,check,package,errors,templates}.py`,
`playos-tools/sdk/py/playos_cli/schemas/game-manifest-v1.json`,
`playos-tools/sdk/scripts/PlayOSShaders.cmake`, `playos-tools/sdk/scripts/validate-templates.sh`,
`playos-tools/tools/check-sdk-docs.sh`, `playos-tools/sdk/tests/test_playos_check.py`,
`playos-tools/sdk/tests/test_playos_cli.py`, `playos-samples/sdk-reference/`,
`playos-spec/src/game-window-contract.md`, `performance-metrics.md`,
`playos-spec/schemas/game-manifest-v1.json`, and
[`Sprint-95.md`](Sprint-95.md), [`Sprint-122.md`](Sprint-122.md),
[`Sprint-137.md`](Sprint-137.md), [`Sprint-138.md`](Sprint-138.md),
[`Sprint-139.md`](Sprint-139.md).

### State of the world (verified 2027-01-01 — still authoritative)

- **CLI:** `playos` is stdlib Python 3 (`sdk/py/playos_cli/`, entry `sdk/bin/playos`),
  22 subcommands today (`templates, new, validate, check, build, run, session, deploy,
  logs, dev, profile, bench, crash, test, ci, lock, doctor, sdk, pkg, store, auth,
  publish`). Subcommands are added with `sub.add_parser(...)` in `cli.py` (see `p_check`,
  `p_lock` subparser patterns). Every command supports `--json` (exactly one JSON object
  on stdout for success and failure) and stable exit codes (`0` success, `1` failure, `2`
  usage/invalid args). User-facing failures use `CliError(message, code=..., exit_code=...,
  hint=..., extra=...)` from `errors.py`; `cmd_*` handlers live in `cli.py`.
- **No asset checks exist.** `playos check` (S122, `check.py`) has fixed check IDs
  (`manifest.valid`, `manifest.assets`, `manifest.executable`, `paths.safe`,
  `package.hygiene`, `security.secrets`, `source.forbidden_runtime`,
  `sdk.api_compatibility`) in `playos-test-report-v1` (`check.write_report` writes it
  atomically; `--report FILE`; `-` supported). `manifest.assets` only requires the
  manifest `icon` field to be a safe relative path pointing at an existing file — no
  image/audio/shader/locale parsing exists.
- **Validators/helpers to reuse:** `manifest.py` (`validate_manifest`,
  `_is_relative_safe_path`, `load_schema`, `SCHEMA_SHA256`); `check.py`
  (`_is_safe_rel`, `scan_tree` bounded walk skipping `.git`/`build*`/dot dirs and
  symlinks, `write_report`); `package.py` (`collect_project_files` — excludes dotfiles,
  rejects symlinks/non-regular files, honours `.pkgignore`, includes `assets/**` and
  `resources/**` automatically); `templates.py` `REGISTRY`/`_required_files`.
- **Manifest schema:** `game-manifest-v1.json` (bundled copy
  `sdk/py/playos_cli/schemas/game-manifest-v1.json` with pinned `SCHEMA_SHA256` +
  `playos-spec/schemas/game-manifest-v1.json`; tests assert pin + byte equality). It has
  `additionalProperties: true`; required fields `id,name,version,executable,api_version,
  architecture`; optional `icon`. **This sprint makes no manifest schema change** (no new
  field; localization is convention-only, see Decisions).
- **Existing assets:** every template/sample icon is a square RGBA PNG 64×64, 128×128 or
  256×256 (tiny, < 9 KB). `templates/raylib-2d-starter/` ships `assets/icon.png` +
  `assets/beep.wav` (WAV) and its README documents both. `playos-samples/sdk-reference/`
  ships `assets/icon.png`. **No locale files exist anywhere.**
- **Audio formats:** raylib 6.0 loads `.wav`, `.ogg`, `.mp3`, `.flac` (see
  `LoadWaveFromMemory`/`LoadMusicStreamFromMemory`); templates use `.wav`.
- **Shaders:** `templates/gl-wsi/resources/quad_gles3.vs|.fs` and
  `quad_gl46.vs|.fs` are GLSL ES/desktop sources; `templates/vulkan-wsi/shaders/tri.vert|.frag`
  are Vulkan GLSL compiled to SPIR-V by `sdk/cmake/PlayOSShaders.cmake`
  (`glslangValidator -V --target-env vulkan1.3 -o <out>.spv`, host tool
  `glslangValidator` optional). `validate-templates.sh` checks SPIR-V magic `03022307`
  for the built `vulkan-wsi` output.
- **Templates/checker coupling:** `templates.py` `REGISTRY` (8 templates) and
  `_required_files`; `sdk/scripts/validate-templates.sh` validates template dir files and
  builds device/desktop/session variants; `tools/check-sdk-docs.sh` (~594 checks) requires
  `docs/<name>.md` files listed in its required-file list, requires every
  `templates/*/README.md` to contain `PLAYOS_SDK`, `docs/graphics.md` and `bin/playos"
  build`, checks documented `sdk/...` paths exist, and lists required `sdk/...` files and
  test files; `sdk/tests` is discovered by `python3 -m unittest discover -s sdk/tests`.
- **Skills:** `playos-skills/skills/playos/references/{sdk,raylib}.md` + `SKILL.md`
  describe SDK/assets; `playos-skills/scripts/check-repo.sh` validates links/portability.
- **No external tools in the CLI:** no Pillow/numpy/ffmpeg/glslang invocation exists in
  `playos_cli`; host tools are optional and never required for basic commands.

### Gotchas that will cost hours

- **Stdlib-only, bounded, read-only.** `playos asset check` must not import third-party
  packages or spawn external tools (no Pillow, ffmpeg, glslangValidator). Parse headers
  with `struct`/`zlib` only, bounded by caps below; never decode pixel data; never write
  or modify project files in `check` mode (`--report` writes only the requested file).
- **No manifest schema change (convention only).** Do **not** add a manifest field or
  touch `game-manifest-v1.json`/`SCHEMA_SHA256`/spec schema copies. Localization is a
  convention: `assets/locales/<locale>.json`. This avoids touching the two schema copies
  and the pin/byte-equality tests.
- **Scope of the scan.** Scan only `assets/`, `resources/`, `shaders/`, `data/` plus the
  manifest `icon` path (project-relative). Skip `.git`, dotfiles/dot dirs, `build*`,
  `target`, `zig-out`, `node_modules`; never follow symlinks (a symlink under a scanned
  dir is an `asset.path` error); validate every path is relative/safe (`check._is_safe_rel`
  semantics) before opening; skip files outside the project root.
- **PNG/JPEG/WAV/Ogg/MP3/FLAC parsing with stdlib and caps.** Validate PNG signature,
  IHDR length/type, valid bit-depth/color-type combination, compression/filter 0 and
  interlace 0/1, IHDR CRC (`zlib.crc32`); JPEG: SOI + SOF0/1/2 dims within a bounded
  marker scan; WAV: `RIFF….WAVE` + `fmt ` chunk; Ogg: `OggS`; MP3: `ID3` or valid frame
  sync; FLAC: `fLaC`. Read only the first ≤ 64 KiB for headers; cap parsed image bytes
  (don’t read a whole 500 MB file into memory); on oversized files emit `asset.size` and
  skip deep parsing instead of OOMing.
- **Deterministic report.** Sort findings by `(path, id, message)`; sort key lists in
  locale details; no timestamps, no absolute paths, no host-specific values, no float
  durations. `project` carries manifest `id`/`name`/`version` only (nulls if unreadable).
  Same project bytes → byte-identical `--json` and `--report` output (golden tests).
- **JSON duplicate keys and locale parity.** Python’s `json.loads` silently keeps the last
  duplicate key: use `object_pairs_hook` to detect duplicates (`asset.locale` error NUL
  key). Locale files must be flat JSON objects with string values (no nesting/arrays/
  numbers); reject UTF-8 BOM/invalid UTF-8; key parity is relative to `en.json`; `en.json`
  is required whenever `assets/locales/` exists. Unknown locale filenames (bad locale id)
  are errors.
- **Icons are PNG and square today.** All existing icons are square RGBA PNG (64–256 px).
  Check: manifest icon declared (delegated to `manifest.assets`-style rule), safe path,
  exists, PNG, square, `32 ≤ side ≤ 1024`, ≤ 4 MiB; other PNG/JPEG images in scanned dirs
  get `asset.image` checks (dimensions ≤ 8192, valid header) — do not reject non-square
  general images or non-RGBA PNGs that existing content/tools may produce.
- **Audio: recognize, don’t decode.** Validate headers only for `.wav/.ogg/.mp3/.flac`;
  other audio-like extensions (`.aiff/.mod/.xm/.mid/.opus` etc.) are `asset.audio`
  warnings (`unsupported_extension`), never errors; corrupt/empty headers are errors;
  empty files (0 bytes) are errors; size > 64 MiB is `asset.size` warning/error per caps.
- **Shaders: static checks only.** Text extensions `.vert/.frag/.comp/.geom/.tesc/.tese/.vs/.fs/.glsl`
  must be non-empty UTF-8 text; `.spv` binaries must be size ≥ 20, multiple of 4 and
  little-endian magic `03 02 23 07` (same as `validate-templates.sh`). **Do not call
  glslangValidator** — GLSL ES/GL desktop files (`quad_gles3.vs`) are not valid Vulkan
  GLSL, and the build already compiles SPIR-V via PlayOSShaders.cmake. Compile-check is
  parked (documented), not a finding.
- **CLI/report wiring.** Add module `sdk/py/playos_cli/asset.py` with a pure
  `run_asset_check(path, *, ...)` returning the report dict and a `write_report` matching
  `check.write_report` (atomic temp+rename, `-` = stdout text). Add `asset` subparser +
  `check` subparser (`playos asset check [dir] [--json] [--report FILE]`) in `cli.py`;
  `--json` prints exactly the report object; `CliError` codes for project missing/usage
  exit 1/2; `--report` writes the same object. Do **not** add `playos asset` findings to
  `playos check`’s fixed check IDs (S122 report stays unchanged); S139 calls the new
  command/module as its `asset_check` step.
- **Templates/samples edits must keep checkers green.** `templates/*/README.md` must keep
  `PLAYOS_SDK`, `docs/graphics.md` and `bin/playos" build`; add `assets/locales/en.json`
  to `templates/raylib-2d-starter` and list it in `templates.py` `_required_files` and
  `validate-templates.sh` assertions; add `assets/locales/en.json` (+README line) to
  `playos-samples/sdk-reference`; reading README/manifest tokens must not break
  `check-sdk-docs.sh`; `sdk/tests` discover must pick up new `test_playos_asset.py`.
- **Docs/checker coupling.** Add new `docs/assets.md` to `check-sdk-docs.sh` required files
  + token checks (`playos asset`, `asset check`, `asset generate` (S138), `assets/locales`,
  `playos-asset-check-v1`), add `sdk/py/playos_cli/asset.py` and
  `sdk/tests/test_playos_asset.py` to the required-file list, add `asset` tokens to
  `docs/sdk.md`/`docs/quickstart.md` checks; update `playos-skills` references; run all
  checkers.
- **Optimize/conversion is parked for v1.** No `playos asset optimize` command is shipped
  in this sprint; document the parked scope (external tools like pngquant/ffmpeg, safety
  rules) in `docs/assets.md` and record it in the Result. `check` never modifies files.
- **Agent/S138/S139 contract.** Finding IDs, severities, JSON fields and caps are the
  published contract consumed by S137 (`playos context`/`explain`/`sdk_asset_check`), S138
  generators (must produce outputs that pass) and S139 (`asset_check` acceptance step).
  Keep `findings[].id/severity/path/message` stable; add golden tests that fail if IDs or
  ordering change.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 130 — Asset, Audio and Localization Pipeline.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-130.md,
playos-tools/docs/{sdk,graphics,sdl3-porting}.md; read playos-tools sdk/py/playos_cli/
{cli,manifest,check,package,errors,templates}.py, templates/*/manifest.json + assets,
sdk/scripts/validate-templates.sh, sdk/cmake/PlayOSShaders.cmake, tools/check-sdk-docs.sh,
playos-spec/schemas/game-manifest-v1.json and Sprint-95/122/137/138/139.

WORK ISOLATED: implement in playos-tools (asset.py, CLI, docs/assets.md + sdk/quickstart
docs, checker, tests), playos-samples (sdk-reference locale), playos-spec (asset/locale
conventions docs/roadmap), playos-skills; close-out S130-T6 is coordinator-owned. No
platform ABI/runtime/image change; no manifest schema change; no new Python dependency;
no external tools invoked.

DELIVERABLE: `playos asset check [dir] [--json] [--report FILE]` with deterministic
`playos-asset-check-v1` findings for manifest assets/icons, PNG/JPEG headers, audio
headers, shader/SPIR-V static checks and `assets/locales/<locale>.json` convention
(UTF-8 flat JSON, en.json baseline, key parity); caps/bounds; template/sample asset+locale
layout; tests incl. golden/malformed/path-safe fixtures; docs/checker/skills updates;
documents parked optimize/conversion and glslang compile scope.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
then read the files above. Commit per task. Run `python3 -m unittest discover -s sdk/tests`,
`tools/check-sdk-docs.sh`, `playos-skills/scripts/check-repo.sh`, template validation/smoke
when the SDK is exported, `check-sprints.sh` and `mdbook build` before finishing.
```

---

## Decisions locked

1. **Command surface:** `playos asset check [dir] [--json] [--report FILE]` (stdlib,
   read-only) runs: manifest/asset path validation, icon/image header checks, audio header
   checks, shader/SPIR-V static checks, and locale convention checks. `--json` prints one
   object; `--report FILE` writes the same object atomically (like `check.write_report`;
   `-` writes stdout); without `--json` a concise human summary is printed. Exit codes:
   `0` no error findings; `1` error finding(s) or unreadable/missing project/manifest;
   `2` usage/invalid arguments. No external tools, no network, no file modification.
2. **Report schema `playos-asset-check-v1`** (deterministic, sorted, no timestamps or
   absolute paths):
   ```json
   {
     "schema": "playos-asset-check-v1",
     "ok": true,
     "command": "asset check",
     "project": {"id": "com.example.game", "name": "My Game", "version": "1.0.0"},
     "findings": [],
     "summary": {"errors": 0, "warnings": 0, "files_scanned": 12},
     "warnings": [],
     "parked": []
   }
   ```
   `finding = {"id": "...", "severity": "error"|"warning", "path": "<project-relative>",
   "message": "...", "detail": {...}?, "hint": "..."?}`; `ok` is false iff any finding
   has `severity == "error"`; `warnings` mirrors warning finding messages; `parked` is a
   stable list of not-run optional checks (empty in v1; documents parked
   optimize/glslang-compile at the docs level). Findings sorted by `(path, id, message)`;
   finding key order stable for golden tests.
3. **Finding IDs (stable contract):**
   - `asset.manifest` (error) — manifest missing/unreadable/not a JSON object.
   - `asset.path` (error) — unsafe/absolute/`..` path or symlink/escape under a scanned
     dir or in the manifest icon path.
   - `asset.icon` (error) — manifest icon undeclared/missing/not PNG/non-square/side
     outside `32..1024`/over size cap.
   - `asset.image` (error) — PNG/JPEG header invalid/truncated or dimensions outside
     `1..8192`; (warning) image file over the size warning threshold.
   - `asset.audio` (error) — empty file or corrupt/invalid header for a supported
     extension (`.wav/.ogg/.mp3/.flac`); (warning) unsupported audio extension.
   - `asset.shader` (error) — empty/non-UTF-8/oversized shader source, or invalid
     `.spv` (size < 20 or not multiple of 4 or bad magic); (warning) unknown file in
     `shaders/`.
   - `asset.locale` (error) — invalid locale filename, invalid UTF-8/JSON, duplicate
     key, non-object root, nested/array/non-string value, key/value size limit, missing
     `en.json` when `assets/locales/` exists; (warning) missing or extra keys versus
     `en.json`, empty locale object, empty string value.
   - `asset.size` (error) — too many scanned files (> `MAX_FILES`); (warning) file over
     the size warning threshold or skipped deep parse due to cap.
   Severities are fixed per finding kind as listed; any new ID is a spec change.
4. **Caps/bounds (documented in `docs/assets.md`, constants in `asset.py`):**
   `MAX_FILES = 2000`, `MAX_FILE_BYTES = 16 MiB` (files larger than 8 MiB emit an
   `asset.size` warning; larger than 16 MiB are skipped from deep parsing with warning),
   image header scan ≤ 64 KiB, image dimensions `1..8192`, icon side `32..1024`,
   icon ≤ 4 MiB, shader source ≤ 1 MiB, locale file ≤ 1 MiB, locale keys ≤ 5000, key ≤
   128 chars, value ≤ 4096 chars, audio header scan ≤ 64 KiB (header only, no decode).
   Paths are project-relative POSIX; symlinks are never followed; scan roots are
   `assets/`, `resources/`, `shaders/`, `data/` + manifest icon path.
5. **Icon/image rules:** manifest `icon` must be a project-relative PNG, square,
   `32..1024` px, ≤ 4 MiB (all existing template/sample icons satisfy this: 64/128/256
   square RGBA PNG). General scanned images accept PNG and JPEG headers with dimension
   bounds; PNG parse checks signature, IHDR length/type, width/height, valid
   bit-depth/color-type combination, compression/filter 0, interlace 0/1, IHDR CRC;
   JPEG parse scans bounded markers to SOF0/1/2 dimensions. Existing templates/samples
   must pass unchanged.
6. **Audio rules:** supported extensions `.wav/.ogg/.mp3/.flac` (matching raylib’s
   loader); validate non-empty, bounded header signature (RIFF/WAVE + `fmt ` chunk;
   `OggS`; `ID3` or MPEG frame sync; `fLaC`); other audio-like extensions are warnings
   with `detail.kind="unsupported_extension"`. No decoding, duration, sample-rate or
   channel assertions beyond header validity (if trivially parseable they may appear in
   `detail` but never change pass/fail).
7. **Shader rules:** extension classification only + non-empty UTF-8 for text sources
   (`.vert/.frag/.comp/.geom/.tesc/.tese/.vs/.fs/.glsl`), `.spv` magic/size checks; no
   compiler invocation (build handles SPIR-V via PlayOSShaders.cmake; glslang compile
   verification parked).
8. **Localization convention (no manifest field):** locale files live at
   `assets/locales/<locale>.json`, `<locale>` matching `^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$`;
   each file is a flat JSON object mapping non-empty string keys (≤ 128 chars) to string
   values (≤ 4096 chars); UTF-8 without BOM; duplicates rejected; `en.json` is required
   whenever `assets/locales/` exists and is the key baseline; missing/extra keys in other
   locales are warnings (sorted key lists capped to 10 in `detail`, counts included);
   locale directory absent → no locale findings. Runtime locale selection is out of scope
   (games load `assets/locales/<locale>.json` themselves).
9. **Optimize/conversion parked for v1:** no `playos asset optimize` command is shipped;
   `docs/assets.md` documents the parked scope and safety rules (deterministic,
   tool-gated, dry-run, never rewrite sources by default). No `glslangValidator` /
   ffmpeg / Pillow invocation in this sprint.
10. **No runtime/ABI/schema change:** no `libplayos`, compositor, shell, init, kernel,
    image, or manifest schema change; no new Python dependency. Games continue using
    raylib/SDL3/ALSA/`libplayos`.

---

## Design

```text
playos asset check my-game --json
  -> manifest present/parseable -> project id/name/version, icon path
  -> scan assets/ resources/ shaders/ data/ + icon (bounded, no symlink follow)
  -> PNG/JPEG headers (icon must be square PNG 32..1024; other images dims 1..8192)
  -> audio headers (.wav/.ogg/.mp3/.flac; unknown audio ext = warning)
  -> shader text / .spv magic (no compiler invocation)
  -> assets/locales/<locale>.json: flat UTF-8 JSON, en.json baseline, key parity
  -> findings[] sorted + summary {errors, warnings, files_scanned}
  -> ok = no error findings; exit 0/1; --report FILE atomic; --json single object
```

Findings are deterministic and actionable for agents (path + rule + hint); `detail`
carries stable per-kind data (e.g. `{"width": 128, "height": 128}`,
`{"missing_keys": [...], "missing_count": 12}`, `{"format": "wav"}`).

---

## Expected Files and Directories

```text
playos-tools/
  sdk/py/playos_cli/asset.py             # NEW: validators, run_asset_check, write_report
  sdk/py/playos_cli/cli.py               # asset check subparser + cmd_asset_check
  sdk/tests/test_playos_asset.py         # NEW: positive/negative/golden/bounds/path tests
  docs/assets.md                         # NEW: rules, caps, locale convention, parked optimize
  docs/{sdk,quickstart,cookbook}.md      # asset check + locale convention references
  tools/check-sdk-docs.sh                # required files/tokens/paths
  templates/raylib-2d-starter/assets/locales/en.json  # NEW sample locale
  templates/raylib-2d-starter/README.md  # locale mention (keep required tokens)
  sdk/scripts/validate-templates.sh      # assert locale fixture + asset check if runnable
  sdk/py/playos_cli/templates.py         # _required_files locale entry (raylib-2d-starter)
playos-samples/
  sdk-reference/assets/locales/en.json   # NEW minimal locale
  sdk-reference/README.md                # locale mention
playos-spec/
  src/sprints/Sprint-130.md              # this doc/close-out
  src/sdk-assets-localization.md (or docs reference in sdk docs) # conventions (optional; docs/assets.md is canonical for tools)
playos-skills/
  skills/playos/references/{sdk,raylib}.md # asset check + locale convention
```

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | `asset.py` validators/report/CLI wiring, `docs/assets.md` + sdk/quickstart/cookbook references, template locale fixture + `templates.py`/`validate-templates.sh`, `check-sdk-docs.sh` required files/tokens, `sdk/tests/test_playos_asset.py` |
| `playos-samples` | `sdk-reference` minimal `assets/locales/en.json` + README mention (passes asset check) |
| `playos-spec` | Record asset/locale conventions (link from `sdk` docs or a short `src/sdk-assets-localization.md`), no schema change; SUMMARY/roadmap; close-out Result |
| `playos-skills` | `references/sdk.md`/`raylib.md`: `playos asset check`, locale convention, caps/parked scope |
| `playos-memorymap` | Close-out STATUS/pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S130-T1 | Lock contract in docs: `playos-asset-check-v1` schema, finding IDs/severities, caps/bounds, locale convention, icon/audio/shader rules; create `docs/assets.md` + spec cross-ref; no manifest schema change | `playos-tools`, `playos-spec` | done (2027-01-01) |
| S130-T2 | Implement stdlib `asset.py`: manifest/path checks, PNG/JPEG header parse, audio headers, shader/SPIR-V static checks, locale JSON/parity, caps, deterministic sorting, `write_report` + `run_asset_check` | `playos-tools` | done (2027-01-01) |
| S130-T3 | Wire `playos asset check [dir] [--json] [--report FILE]` in `cli.py` (`asset` subparser, human/JSON output, exit 0/1/2, `CliError` codes); keep `playos check` IDs unchanged; document parked optimize/glslang scope (no optimize command) | `playos-tools` | done (2027-01-01) |
| S130-T4 | Template/sample asset+locale fixtures: `templates/raylib-2d-starter/assets/locales/en.json` (+README, `templates.py` `_required_files`, `validate-templates.sh`), `playos-samples/sdk-reference/assets/locales/en.json` (+README); ensure all existing templates/samples pass | `playos-tools`, `playos-samples` | done (2027-01-01) |
| S130-T5 | Tests + docs/skills/checker: `test_playos_asset.py` (valid/malformed PNG/JPEG/audio/shader/locale, duplicates, parity, caps, symlink/path-escape, deterministic golden, exit codes, `--report`/`-`), `docs/{sdk,quickstart,cookbook}.md`, `check-sdk-docs.sh` files/tokens, `playos-skills`; run full suites/evidence | `playos-tools`, `playos-skills`, `playos-spec` | done (2027-01-01) |
| S130-T6 | Close-out: Result/evidence, pins, roadmap/STATUS/MODULES, parked optimize/glslang/sample/Ally checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done (2027-01-01) |

---

## Acceptance Criteria (exit)

1. `playos asset check <good-fixture> --json` returns `schema: "playos-asset-check-v1"`
   with `ok: true`, `findings: []`, `summary`, `warnings`, `parked`, `project` and exit 0;
   repeated runs are byte-identical; no absolute paths/timestamps; `--report FILE` writes
   the same object atomically (`-` writes stdout).
2. Negative fixtures produce stable finding IDs/severities/paths with exit 1: missing/
   corrupt/oversized/non-square icon (`asset.icon`), corrupt PNG/JPEG (`asset.image`),
   corrupt/empty/unsupported audio (`asset.audio`), bad shader/`.spv` (`asset.shader`),
   bad UTF-8/duplicate key/non-string value/missing `en.json`/missing-extra keys
   (`asset.locale` error vs warning), unsafe path/symlink (`asset.path`), over-cap file
   count/size (`asset.size`); malformed/missing project returns exit 1 with a structured
   error; usage errors return exit 2.
3. Existing templates and samples pass `playos asset check` (including the new
   `assets/locales/en.json` in `templates/raylib-2d-starter` and
   `playos-samples/sdk-reference`); `templates.py` `_required_files`, template validation
   and README tokens remain green; no manifest schema/SHA change.
4. `docs/assets.md` documents the exact schema, finding IDs, caps, locale convention,
   icon/audio/shader rules and parked optimize/glslang scope; `docs/sdk.md`/
   `docs/quickstart.md`/`docs/cookbook.md` reference `playos asset check`; `playos-skills`
   updated; `tools/check-sdk-docs.sh` passes with its new required files/tokens/paths.
5. `python3 -m unittest discover -s sdk/tests` (incl. new `test_playos_asset.py`),
   `playos-skills/scripts/check-repo.sh`, `check-sprints.sh`, `mdbook build`, and
   template validation/smoke (when SDK exported) pass; Result records evidence, limits
   and parked checks (optimize, glslang compile, device/Ally).
6. No runtime, ABI, manifest schema, or OS image change; no third-party Python dependency
   and no external tool invocation in the check path.

---

## Test Strategy

- **Host (Python unittest, stdlib):** `sdk/tests/test_playos_asset.py` builds tiny fixtures
  in temp dirs (`tempfile`): valid project with square icon + WAV + locale; malformed
  PNG (bad signature/truncated/bad IHDR CRC/bad color type/non-square/too small/too
  large), JPEG SOF dims, WAV/Ogg/MP3/FLAC headers + corrupt/empty/unknown ext, GLSL
  text + `.spv` magic/size negatives, locale valid/duplicate/non-string/nested/invalid
  UTF-8/missing `en.json`/missing+extra keys/bad filename, symlink + `..`/absolute path
  escape, caps (file count, big file, long key/value), deterministic golden JSON/ordering,
  exit codes 0/1/2, `--json` single object, `--report` atomic/`-`.
- **Templates/samples:** run `playos asset check` over all `templates/*` and
  `playos-samples/*` (must pass); `validate-templates.sh` template-file assertions;
  `sdk/tests/test_playos_cli.py` required-files/template registry tests updated.
- **Docs/checker:** `tools/check-sdk-docs.sh` (new required files/tokens/paths),
  `playos-skills/scripts/check-repo.sh`, `check-sprints.sh`, `mdbook build`.
- **CI:** existing `sdk-verify.yml` unittest discovery runs the new tests; no network;
  no host tool dependency.
- **Device:** none required; asset checks are host/authoring checks.

---

## Risks

| Risk | Mitigation |
|---|---|
| Malformed/hostile assets crash or exhaust the checker | Header-only parsing, strict byte/dimension/key caps, no pixel decode, bounded walks, symlink/path checks, negative fixtures. |
| Validator/generator drift (S138) or unstable findings for agents | Rules/IDs/caps locked here and in `docs/assets.md`; golden/ordering tests; S138 generators tested against `asset check`; any new ID is a spec change. |
| False failures on existing content or legitimate shaders | Icon rule accepts all existing square PNGs (64–256); general images may be non-square; no glslang invocation (GLSL ES/GL files valid); audio unknown extensions warn not fail; run check over all templates/samples. |
| Manifest/schema churn breaks pin tests | Convention-only localization; no manifest field/schema copy/`SCHEMA_SHA256` changes; tests assert schema untouched. |
| Agent report non-determinism or path leaks | Project-relative paths only, sorted findings, no timestamps/host paths, `project` metadata only, golden byte tests. |
| Docs/checker/template coupling breaks CI | Enumerate every surface in T4/T5 (`templates.py`, `validate-templates.sh`, `check-sdk-docs.sh` required files/tokens, README tokens, skills, tests) and run all checkers before close-out. |
| Scope creep into optimization/tooling | Optimize/glslang compile explicitly parked and documented (no command/tool invocation); external-tool helpers are follow-ups. |

---

## Result (2027-01-01)

**Implemented.**

- `playos-tools` `1da1fa8` — new `sdk/py/playos_cli/asset.py` (`run_asset_check`,
  `write_report`, caps `MAX_FILES=2000`, `MAX_FILE_BYTES=16 MiB`, `HEADER_SCAN_BYTES=64 KiB`,
  icon square PNG 32..1024 px ≤ 4 MiB, image dims 1..8192, audio `.wav/.ogg/.mp3/.flac`
  headers, static shader/`.spv` checks, flat locale JSON with `en.json` baseline/parity);
  `playos asset check [dir] [--json] [--report FILE]` wired in `cli.py` (exit 0/1/2,
  deterministic sorted `playos-asset-check-v1`, `--report -` single JSON document);
  `docs/assets.md` + `docs/sdk.md`/`docs/quickstart.md`/`docs/cookbook.md`/`README.md`/
  `AGENTS.md` updates; `templates/raylib-2d-starter/assets/locales/en.json` (+README,
  `templates.py` `_required_files`, `validate-templates.sh` locale + asset-check assertions);
  `tools/check-sdk-docs.sh` required files/tokens (**622 checks, 0 failures**);
  `sdk/tests/test_playos_asset.py` (12 tests: good CLI JSON/report/human/read-only,
  manifest/missing/usage errors, icon/image/audio/shader/locale/size/path/symlink rules,
  deterministic ordering/no absolute path, existing templates/samples pass); full SDK
  unittest suite **174/174**.
- `playos-samples` `f703fd3` — `sdk-reference/assets/locales/en.json` + README section;
  all 21 sample projects pass `playos asset check` (`audio-module`/`metracker` emit the
  documented `asset.audio` unsupported-extension warnings for `.mod`/`.xm` modules;
  `ok=true`).
- `playos-skills` `1c07d46` — `references/sdk.md` (S130 done bullet + asset-check command/
  rules/caps/parked scope) and `references/raylib.md` (icon rule + checklist asset check);
  `scripts/check-repo.sh` **0 failures**.
- `playos-spec` — this Result, `src/sdk-assets-localization.md` contract, `SUMMARY.md`,
  `roadmap.md`; no manifest schema change (`game-manifest-v1.json` and `SCHEMA_SHA256`
  untouched).
- `playos-refdistro` — `versions.lock` `PLAYOS_SAMPLES_COMMIT` bumped to `f703fd3`
  (`verify-versions.sh` OK); no image/kernel/defconfig change.

**Evidence:** `playos asset check` on all 8 canonical templates → `ok: true` (8/8);
`playos-samples/*` → all ok; deterministic `--json`/`--report` output and read-only tree
hash in tests; checker 622/0; skills check-repo 0 failures; `check-sprints.sh` 153/0;
`mdbook build` passes; no third-party Python dependency or external tool invocation.

**Parked:** `playos asset optimize`/conversion (documented parked scope in
`docs/assets.md`), `glslangValidator` compile verification (build compiles SPIR-V via
`PlayOSShaders.cmake`), full `validate-templates.sh`/`smoke.sh` matrix with an exported
SDK (assertions added; asset check loop tested via CLI on templates, full build matrix
not run here), device/Ally runs (host-only authoring checks), and S137/S138/S139
consumers (context/explain/MCP, generators, acceptance step) which are later sprints.

