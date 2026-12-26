# Sprint 90 — SDK Truth, Documentation and Agent Surface

**Goal:** Make the PlayOS SDK documentation, templates, skills and validation truthful and
current before adding new CLI/distribution features: fix stale SDK paths and outdated
evidence, document the current layered/raylib/SDL3/Meson/cloud surfaces, add a generic SDK
agent skill, refresh the raylib skill, and add lightweight CI checks so documentation/skill
drift cannot recur.

**Primary outcome:** every active SDK path/command exists or is explicitly marked planned;
the `playos-raylib` skill and generic `playos-sdk` skill work on the layered Sprint-57+ SDK
(including SDL3/Meson and current templates); SDK docs carry current versions, compatibility
guidance and last-verified evidence; lightweight SDK verification runs in CI.

**Status:** 🟢 Done (2026-12-26) — docs/skills truth pass and lightweight SDK verification
implemented; see Result.

**Sequencing:** First sprint of the SDK maturity lane (S90–S95); can start immediately and is
independent of the identity/product lanes. Touches `playos-tools`, `playos-refdistro`
(canonical skills + docs pointers), `playos-samples` (documentation only), `playos-spec`
(close-out/docs) and `playos-memorymap` (SDK feature page/STATUS). No runtime game/OS behavior
changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-samples playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-tools/AGENTS.md`, `playos-tools/README.md`, `playos-tools/docs/sdk.md`,
`playos-tools/docs/graphics.md`, `playos-tools/docs/sdl3-porting.md`,
`playos-tools/docs/cloud-services.md`, all four template READMEs/manifests
(`gl-wsi`, `raylib-game`, `sdl3-game`, `vulkan-wsi`), `playos-tools/sdk/scripts/*`
(including `validate-manifest.py`, `test-playos-sdl.sh`, `lib-meson-device.sh`, `smoke.sh`,
`validate-templates.sh`), `playos-tools/sdk/cmake/*`, `playos-tools/sdk/meson/*`,
`playos-refdistro/.kimi-code/skills/playos-raylib/SKILL.md` and its bundled templates,
`playos-refdistro/.kimi-code/skills/rogallydeveloper/SKILL.md`,
`playos-memorymap/MODULES/device-profiles.md` and `MODULES/sdk.md` (feature-page pattern),
and `playos-memorymap/STATUS.md` §Pins vs HEAD.

### State of the world (condensed — still authoritative)

- The SDK is layered (Sprint 57+): Platform Core (`sdk/{include,lib,pkgconfig,share}`) plus
  optional frameworks:
  - **raylib 6.0**: ES3 (`raylib-playos.pc`) and desktop GL 4.3 (`raylib-playos-gl43.pc`)
    under `sdk/frameworks/raylib/`;
  - **SDL3 3.4.20** (S105/S106) under `sdk/frameworks/sdl3/` with its runtime closure
    (FreeType, libpng, libwebp/sharpyuv, zstd, opus/opusfile/ogg, unibreak, zlib), header-only
    cglm 0.9.7, and the static `playos_sdl` bridge (`sdk/frameworks-src/playos-sdl`,
    `playos-sdl.pc`, `libplayos_sdl.a`).
- Device builds support **CMake or Meson**: `sdk/meson/playos-cross.ini.in`,
  `sdk/scripts/lib-meson-device.sh`, and `build-device.sh` choose Meson when there is no
  `CMakeLists.txt`. `build-emulator.sh` shares the Meson path. `sdl3-game` is the Meson
  starter.
- There are **four canonical templates** in `playos-tools/templates/`:
  `gl-wsi`, `raylib-game`, `sdl3-game`, `vulkan-wsi` (not three).
- Current docs already include `docs/sdk.md` (SDL3/Meson/cloud/shader/perf/migration),
  `docs/graphics.md` (SDL3 row added), `docs/sdl3-porting.md` (Taisei worked example) and
  `docs/cloud-services.md` (S112). `docs/sdk.md` is reference-heavy and lacks a concise
  quickstart/command table, troubleshooting and an explicit SDK/image/API/version matrix.
- `docs/graphics.md` still contains stale capability-matrix rows citing **Mesa 26.1.6 /
  S55–S58** evidence while the current image stack is S84 (**Mesa 26.3.2, kernel 7.4,
  wlroots 0.20.2**), plus SDL3 3.4.20/cglm 0.9.7; its Raylib ES3 row also says “17 samples”
  while `playos-samples/` now has 16 raylib apps (20 sample dirs incl. raw WSI and
  `cloud-demo`); current `libplayos` is library **0.7.0** (`PLAYOS_API_VERSION 1`). Do not
  pin a specific dev image track in docs; the current local dev track is 0.3.49 (S116).
- **Stale agent skill:** `playos-refdistro/.kimi-code/skills/playos-raylib/SKILL.md` still
  checks `$SDK/include/raylib.h`, `$SDK/lib/libraylib.so` and `$SDK/desktop/raylib/...` (the
  pre-S57 layout), and its bundled `templates/CMakeLists.txt` uses old `RAYLIB_INCLUDE_DIR` /
  `PLAYOS_SDK/include` hints. The bundled `templates/` directory is also incomplete (only
  `CMakeLists.txt` and `manifest.json`, no `src/main.c`), so copying it scaffolds a project
  that cannot build. The canonical templates in `playos-tools/templates/` use the current
  `raylib-playos.pc` / `RAYLIB_DIR` layout. There is no generic `playos-sdk` skill.
- **Docs/tooling drift:** `playos-tools/README.md` is two lines; `playos-tools/AGENTS.md` and
  `.github/copilot-instructions.md` mention packaging/templates/deployment as if implemented
  and do not yet accurately describe SDL3/Meson/cloud surfaces; `playos-samples/sdk-reference/README.md`
  records a 2026-09-22 validation table and old `sdk/scripts/...` command style.
- `playos-tools` has no `.github/workflows/`; `sdk/scripts/smoke.sh` and
  `validate-templates.sh` validate samples/templates incl. SDL3/Meson/`validate-manifest.py`/
  `test-playos-sdl.sh`, but no CI job runs them here.
- `sdk/scripts/build-device.sh` / `build-emulator.sh` share the new Meson helper but still
  duplicate pkg-config/profile setup; `build-desktop.sh` sets host RPATH; no unified CLI yet
  (Sprint 91).
- `sdk/perf/test_playos_perf.c` and `sdk/scripts/test-playos-sdl.sh` exist but are not in a
  dedicated SDK CI workflow. The local generated `sdk/lib` may contain stale multiple
  `libplayos.so.0.x` versions (0.3.0–0.7.0); treat generated payload as untrusted/rebuild
  with `export-sdk.sh` rather than trusting or hand-editing it.

### Gotchas that will cost hours

- **Skills live in `playos-refdistro/.kimi-code/skills/`** with user shims under
  `~/.kimi-code/skills/`; keep the canonical skill/shim pattern consistent. Do not point a
  skill at `$SDK/include/raylib.h` or `$SDK/lib/libraylib.so`; current paths are framework
  paths (`sdk/frameworks/raylib/...`) and the `raylib-playos` pkg-config. For SDL3 use
  `frameworks/sdl3` + `sdl3.pc` + `playos-sdl.pc` and Meson for `sdl3-game`.
- **Historical migration table exemption:** `docs/sdk.md` intentionally lists removed pre-S57
  paths in its “Migration from the pre-Sprint-57 SDK layout” table (currently lines 368–381).
  The doc checker must scope to **active instructions/examples** and explicitly exempt that
  historical migration section by heading (`## Migration from the pre-Sprint-57 SDK layout`
  to the next `## `), not by line number, so the exemption survives edits; do not fail on
  intended history. Add a positive (exempted historical table) and negative (active stale
  path) test case for it.
- **SDK scripts are `#!/bin/sh`:** all `sdk/scripts/*.sh` are POSIX-sh; `lib-meson-device.sh`
  is a sourced helper with no shebang. The checker must run `sh -n` on all of them (not only
  `bash -n`) and must not treat the sourced helper as an executable entry point. Python
  checks must compile in-memory / to a temp file so the checker itself never writes
  `__pycache__` (untracked `__pycache__` exists today in `sdk/scripts/` and
  `tools/playos-dev/`; only tracked/staged copies are a failure).
- **Command-path convention:** active docs should use `"$PLAYOS_SDK/scripts/<script>"`
  (works from any cwd once `PLAYOS_SDK` is exported); `sdk.md` currently mixes that with
  `sdk/scripts/<script>` (repo-relative). Normalize active commands to `$PLAYOS_SDK/...` and
  have the checker accept both forms, resolving referenced scripts/templates/docs against
  the repo tree.
- **Four templates, not three:** `sdl3-game` is Meson/no-`CMakeLists.txt`; update template
  list/README/docs/checks and `playos-sdk` skill routing for all four. `validate-templates.sh`
  expects all four; do not drop SDL3 when touching templates.
- **Current SDK surfaces are not optional docs:** SDL3 framework/closure, `playos_sdl`,
  Meson cross-build, `validate-manifest.py`, cloud services (`playos_cloud.h`/
  `docs/cloud-services.md`), and `docs/sdl3-porting.md` must be covered by the truth pass and
  checker. Do not “simplify” docs by removing them.
- **Generated SDK dirs are ignored:** `sdk/{toolchain,lib,include,desktop,frameworks,share}` and
  generated core `.pc` files are produced by `export-sdk.sh`; commit only scaffolding and
  docs/skills. The local generated tree may be stale; validate paths/commands against a fresh
  export where possible and do not hand-edit generated payload.
- **Do not overclaim tooling:** `.gpk` packaging and a unified `playos` CLI are planned in
  S91–S94; S90 docs must distinguish “available now” from “planned” and not copy commands that
  do not exist. S95 owns deep quickstart/cookbook/API content; S90 adds only a minimal current
  command table/quickstart pointer.
- **Check commands against the tree:** `sdk/scripts` use `PLAYOS_SDK` and `PLAYOS_REFDISTRO`;
  `smoke.sh` needs an exported SDK + samples/templates + Meson/host tools; `validate-templates.sh`
  needs host `glslangValidator`, Meson/ninja, and host graphics packages; docs must state
  prerequisites. `sdk/scripts/__pycache__` must not be committed.
- **Do not edit generated `sdk/` payload or `book/`**; run `tools/check-sprints.sh` and
  `mdbook build`.
- **Do not break existing tests/builds:** `sdk/scripts/*.sh` should remain POSIX-sh
  compatible; template builds (including `sdl3-game` Meson, `raylib-game` ES3/GL43, raw
  `gl-wsi`/`vulkan-wsi`) must keep passing `smoke.sh`/`validate-templates.sh`; do not weaken
  manifest validation or SDL3 checks.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 90 — SDK Truth, Documentation and Agent Surface.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-90.md, then
playos-tools/AGENTS.md, README.md, docs/sdk.md, docs/graphics.md, docs/sdl3-porting.md,
docs/cloud-services.md, templates/ (all four), sdk/scripts/ (including validate-manifest.py,
test-playos-sdl.sh, lib-meson-device.sh), sdk/cmake/, sdk/meson/, sdk/frameworks-src/,
playos-refdistro/.kimi-code/skills/playos-raylib/SKILL.md + bundled templates,
playos-memorymap/MODULES/sdk.md and STATUS.md.

WORK ISOLATED: implement docs/readme/skill/template fixes and lightweight validation in
playos-tools, playos-refdistro (canonical skills), and playos-samples (docs only); playos-spec
and playos-memorymap are read-only except the coordinator-owned close-out S90-T4. Do not
implement the CLI, packaging or device deploy (S91–S94), and do not write the deep cookbook
(that is S95).

DELIVERABLE: corrected SDK docs/README/template READMEs with current S84+SDL3/Meson/cloud
evidence, version compatibility table and explicit implemented-vs-planned status; a fixed
playos-raylib skill aligned to the layered SDK (canonical template synced/removed duplicate)
and a new generic playos-sdk skill covering raylib, SDL3/Meson, raw GL/Vulkan, cloud services
and profiles; a path/command/script consistency checker (with historical migration-table
exemption) and lightweight SDK validation CI in playos-tools; all documented active paths/
commands verified.
```

---

## Decisions locked

1. **Canonical SDK docs:** `playos-tools/docs/sdk.md` is the SDK guide; `docs/graphics.md`
   is the graphics capability/porting reference; `docs/sdl3-porting.md` and
   `docs/cloud-services.md` are current first-class SDK docs; `playos-tools/README.md` becomes
   a real entry point and `playos-tools/AGENTS.md` / `.github/copilot-instructions.md` state
   the implemented surface (core, raylib, SDL3, Meson, cloud, templates/macros) vs planned
   S91–S94 tooling accurately.
2. **Skill layout stays consistent:** canonical skills live in
   `playos-refdistro/.kimi-code/skills/`, with user shims in
   `~/.kimi-code/skills/`. Fix `playos-raylib` in place (current layered SDK paths, SDL3/Meson
   notes as relevant) and **remove its bundled `templates/` directory** (incomplete and
   divergent) so the skill scaffolds from canonical `playos-tools/templates/raylib-game`; add
   a generic `playos-sdk` skill covering core/raw/raylib/SDL3+Meson/cloud/profiles/desktop/
   emulator workflows. Add `playos-sdk` to `playos-refdistro/AGENTS.md`'s skills pointer.
3. **Docs are evidence-dated and current:** state the verified stack (kernel 7.4, Mesa 26.3.2,
   wlroots 0.20.2, raylib 6.0, SDL3 3.4.20/cglm 0.9.7, `PLAYOS_API_VERSION 1`, `libplayos`
   0.7.0) and date/commit context; do not present S55–S58 Mesa 26.1.6 measurements as current
   without a refresh note or updated evidence. Include a concise SDK/image/API/framework
   compatibility table; S95 expands deeper content.
4. **Documentation truth gate:** add a lightweight repository check that verifies documented
   active command/path references exist (or are explicitly marked planned), plus a CI workflow
   for shell/Python syntax and doc/path checks. The checker explicitly exempts the historical
   migration section in `docs/sdk.md`; it covers SDK scripts (`sdk/scripts/*.sh`,
   `validate-manifest.py`, `test-playos-sdl.sh`), templates (all four), CMake/Meson scaffolding
   and canonical skills. Heavy exported-SDK smoke remains an explicit documented/manual/
   self-hosted job until S92 bundles make it self-contained.
5. **S90 vs S95 handoff:** S90 makes existing docs/skills truthful and adds a minimal current
   command table/quickstart pointer; S95 writes the full quickstart/cookbook/API reference/
   porting/CI/agent tutorial content. Avoid duplicating full tutorials in S90.
6. **No code feature changes in this sprint:** no new CLI commands, no packaging, no device
   deploy integration, no runtime/firmware edits; no changes to `libplayos` ABI/header behavior.
7. **Templates remain canonical in `playos-tools/templates/`:** `gl-wsi`, `raylib-game`,
   `sdl3-game`, `vulkan-wsi`; any skill-bundled templates must be synced from canonical or
   replaced by a pointer, never allowed to diverge. Preserve current `sdl3-game` Meson checks
   and `validate-manifest.py` usage.

---

## Design

### Documentation fixes

- `playos-tools/README.md`: one-page overview (what SDK is, Platform Core + raylib ES3/GL43 +
   SDL3/Meson/playos_sdl + cloud services, three profiles, current scripts/commands, four
   templates, docs links, planned S91–S95 capabilities).
- `docs/sdk.md`: add/refresh concise quickstart/command table using current script paths;
   clarify current vs planned CLI/packaging; add version-compatibility table (SDK/export image,
   `PLAYOS_API_VERSION`, `libplayos` version, raylib/SDL3 variants, kernel/Mesa); ensure
   SDL3/Meson/cloud sections and links to `sdl3-porting.md`/`cloud-services.md` are accurate;
   keep historical migration paths clearly marked as historical for the checker.
- `docs/graphics.md`: refresh capability-matrix evidence to the current S84 + SDL3 stack and
   remove/replace stale Mesa 26.1.6/S55–S58 claims (Mesa 26.3.2, Vulkan loader 1.4.317 /
   RADV 1.4.363, kernel 7.4, wlroots 0.20.2); re-count the raylib samples (16, not 17) and
   re-date the evidence note; retain SDL3/Taisei/porting references and ensure template
   references match all four canonical templates.
- `docs/sdl3-porting.md` and `docs/cloud-services.md`: audit paths/versions/commands against
   the current scripts/templates/headers (fix the missing `$`/quotes in `cloud-services.md`
   build commands `PLAYOS_SDK/scripts/...`); add last-verified/version context where
   appropriate and link them from README/sdk index (do not rewrite normative contracts).
- Template READMEs (all four) and `playos-samples/sdk-reference/README.md` (plus
   `cloud-demo` docs if touched by S112): update stale layout paths, old validation dates
   (sdk-reference still says 2026-09-22, uses `sdk/scripts/build-device.sh sdk-reference`,
   and names `libraylib.so.6`) and command style; point at current profile commands and
   `$PLAYOS_SDK/scripts/...` usage; re-run the device/desktop builds before recording fresh
   evidence (emulator may stay as previously recorded if not re-run).
- `playos-tools/AGENTS.md` / `.github/copilot-instructions.md`: keep rules but accurately
   describe implemented build/template/cloud/validation surface and label packaging/deployment
   as planned through Sprints 91–94; remove stale “three templates” assumptions.

### Skills

- Fix `playos-raylib/SKILL.md` preconditions, build/run/device snippets and template CMake for
  the layered SDK (remove the incomplete bundled `templates/` dir; scaffold from
  `playos-tools/templates/raylib-game`):
  - verify framework paths under `$PLAYOS_SDK/frameworks/raylib/...` and desktop under
    `frameworks/raylib/desktop`;
  - use `raylib-playos` / `raylib-playos-gl43` pkg-config or the canonical template CMake;
  - include `validate-templates.sh`, `build-emulator.sh`, Meson/SDL3 notes and cloud services
    where applicable;
  - replace manual `tar | ssh` device deployment only after S94; for now keep the working
    recipe clearly marked as the current dev-only workaround.
- Add `playos-sdk/SKILL.md` routing: SDK layout, export-sdk, core vs frameworks, all four
  templates, three profiles, raw GL/Vulkan vs raylib vs SDL3/Meson, `playos_sdl` bridge,
  cloud services/manifest validation, pkg-config isolation, smoke/validate, prerequisites,
  and references to `docs/sdk.md`/`docs/graphics.md`/`docs/sdl3-porting.md`/
  `docs/cloud-services.md` and Sprints 90–95.
- Keep user shims pointing at the canonical files; update `playos-refdistro/AGENTS.md`/docs
  pointer if needed. Sync or remove the stale raylib template copy against canonical
  `playos-tools/templates/raylib-game` and add a check that no divergence remains.

### Validation

Add `playos-tools/tools/check-sdk-docs.sh` (or equivalent) that:
- checks key documented active paths exist in the repository/SDK template tree, covering all
  four templates, `docs/sdk.md`/`graphics.md`/`sdl3-porting.md`/`cloud-services.md`, SDK
  scripts (including `validate-manifest.py`, `test-playos-sdl.sh`, `lib-meson-device.sh`),
  `sdk/meson`, `sdk/frameworks-src` and canonical skills;
- rejects stale pre-S57 raylib paths in active docs/skills (`$SDK/include/raylib.h`,
  `$SDK/lib/libraylib.so`, `$SDK/desktop/raylib`) while explicitly exempting the historical
  migration section in `docs/sdk.md`;
- verifies template/README links and required files exist and that skill-bundled templates are
  absent or synchronized with canonical templates;
- runs shell syntax checks (`bash -n`/`sh -n`) for `sdk/scripts/*.sh` and Python compile checks
  for `sdk/scripts/validate-manifest.py` and `tools/playos-dev/*.py`; checks no `__pycache__`/
  generated artifacts are staged;
- is wired into a `playos-tools/.github/workflows/sdk-verify.yml` lightweight job (doc/path/
  syntax checks) and documents a manual/self-hosted full smoke job (`smoke.sh`,
  `validate-templates.sh`, `test_playos_perf`, SDL3 tests, cloud manifest validation) for
  exported-SDK environments.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Refresh README/docs (`sdk`, `graphics`, `sdl3-porting`, `cloud-services`), template/sample references; add doc/path/script checker and lightweight SDK verification workflow; no new CLI/packaging yet. |
| `playos-refdistro` | Fix `playos-raylib` skill + bundled templates for layered SDK; add `playos-sdk` canonical skill and user shim; update docs pointers. |
| `playos-samples` | Docs-only refresh of `sdk-reference` (and any S112 sample) README validation evidence/paths; no code changes. |
| `playos-spec` | Close-out Result and any documentation contract notes. |
| `playos-memorymap` | Close-out SDK feature page/STATUS links/evidence. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S90-T1 | Refresh `README.md`, `docs/sdk.md`, `docs/graphics.md`, `docs/sdl3-porting.md`, `docs/cloud-services.md`, all four template READMEs and `sdk-reference` evidence to current S84+SDL3/Meson/cloud/layered SDK reality with version matrix and implemented-vs-planned clarity (minimal command table only) | `playos-tools`, `playos-samples` | done |
| S90-T2 | Fix `playos-raylib` skill + bundled templates for Sprint-57+ paths and sync/remove duplicate against canonical `templates/raylib-game`; add canonical `playos-sdk` skill (raylib/SDL3+Meson/raw/cloud/profiles) and user shim; update refdistro docs pointer | `playos-refdistro` | done |
| S90-T3 | Add SDK doc/path/script consistency checker (with historical migration exemption and four-template/SDL3/Meson/cloud coverage) + lightweight `sdk-verify.yml` CI; document full smoke prerequisites; verify active paths/commands | `playos-tools` | done |
| S90-T4 | Close-out: Result, spec pin/roadmap/STATUS/future SDK feature page updates | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. No active SDK doc or skill references the removed pre-S57 raylib SDK paths; the historical
   migration table in `docs/sdk.md` is explicitly exempted; active documented paths/commands
   pass the new consistency check.
2. `playos-raylib` skill preconditions/build steps and bundled template (or canonical pointer)
   work against the current layered SDK; `playos-sdk` skill exists with a user shim and
   current routing covering raylib, SDL3/Meson, raw GL/Vulkan and cloud services.
3. `docs/sdk.md`, `docs/graphics.md`, `docs/sdl3-porting.md`, `docs/cloud-services.md`,
   `playos-tools/README.md`, all four template READMEs and `sdk-reference/README.md`
   accurately describe current commands, paths, S84+SDL3/Meson/cloud stack evidence, version
   compatibility and explicitly label future CLI/packaging/deploy as planned (S91–S94).
4. Lightweight SDK verification workflow/check runs green locally and in CI; shell/Python
   syntax checks pass; all four templates and existing `smoke.sh`/`validate-templates.sh`
   paths remain valid; no generated SDK/build output or `__pycache__` is committed.
5. S90/S95 handoff is explicit: S90 contains only current truth + minimal command table, with
   deep cookbook/tutorial/API content reserved for S95.
6. No runtime/firmware/CLI or `libplayos` ABI behavior changes are mixed into this sprint; Result records
   exact checks, docs/skills diffs, migration-exemption behavior and parked checks.

---

## Test Strategy

- **Host:** doc/path consistency check (including migration-exempt negative/positive cases),
  `sh -n` on all `sdk/scripts/*.sh` (all `#!/bin/sh`; `lib-meson-device.sh` is sourced),
  Python in-memory compile checks for `validate-manifest.py` and `tools/playos-dev/*.py`
  without writing `__pycache__`, skill template absence/sync checks, markdown/link checks if
  available.
- **Exported SDK (manual/self-hosted when available):** run `sdk/scripts/validate-templates.sh`
  (all four templates incl. SDL3/Meson) and `smoke.sh` after the skill/template and docs
  updates to prove commands/paths are real; run `sdk/scripts/test-playos-sdl.sh` and
  `sdk/perf/test_playos_perf.c` as documented.
- **QEMU/device:** none; no runtime behavior change.
- **CI:** `playos-tools` lightweight `sdk-verify` workflow runs on push/PR; record run URL and
  any job that remains manual/self-hosted.

---

## Risks

| Risk | Mitigation |
|---|---|
| Docs/skills are updated but omit current SDL3/Meson/cloud surfaces | Explicit scope checklist in S90-T1/T2; checker includes docs/scripts/templates from those surfaces |
| Checker false-positives on the historical migration table | Explicit migration-section exemption with positive/negative test cases |
| Skill-bundled template diverges again | Sync from canonical or remove duplicate; add divergence check in S90-T3 |
| Stale generated SDK payload causes misleading validation | Use a fresh `export-sdk.sh` output for full checks; do not edit/commit generated dirs; note workspace drift |
| S90/S95 duplicate document work | Locked handoff: S90 truth + minimal command table; S95 deep cookbook/API/tutorial |
| Claiming planned features exist | Explicit implemented-vs-planned sections and acceptance criterion 3 |
| Full smoke needs heavy SDK export | Keep lightweight CI in S90; S92 makes standalone SDK bundle/self-contained smoke practical |

---

## Result

**Closed:** 2026-12-26 — docs/skills truth pass and lightweight SDK verification
implemented across `playos-tools`, `playos-refdistro` (skills/AGENTS), `playos-samples`
(docs), `playos-spec` and `playos-memorymap`; no runtime, CLI, packaging or `libplayos`
ABI/behavior changes.

### Changes

- **`playos-tools` `7e63045`**
  - `README.md` rewritten as the SDK entry point (layered SDK, four templates, quick start,
    implemented-vs-planned S91–S95); `AGENTS.md` and `.github/copilot-instructions.md`
    updated to the implemented surface and planned tooling.
  - `docs/sdk.md`: Quick reference command table, SDK/image compatibility matrix
    (`PLAYOS_API_VERSION 1` minor 7, `libplayos` 0.7.0, raylib 6.0 ES3/GL43, SDL3 3.4.20 /
    cglm 0.9.7, S84 stack), troubleshooting table, normalized `$PLAYOS_SDK/scripts/...`
    commands, four-template list and skill routing.
  - `docs/graphics.md`: re-dated to the S84 stack (Mesa 26.3.2, kernel 7.4, wlroots 0.20.2,
    Vulkan loader 1.4.317 / RADV 1.4.363), raylib sample count corrected to 16, evidence
    references updated.
  - `docs/sdl3-porting.md`: last-verified/version note and `templates/sdl3-game` pointer.
  - `docs/cloud-services.md`: last-verified/version note; fixed build commands that were
    missing `$`/quotes (`PLAYOS_SDK/scripts/...`).
  - Template READMEs (all four): cross-links to `docs/graphics.md`/`docs/sdk.md`
    (`sdl3-game` also `docs/cloud-services.md`).
  - `tools/check-sdk-docs.sh`: doc/path/skill/syntax/manifest checker — required files
    (four templates, SDK scripts, cmake/meson/frameworks-src/perf), heading-scoped
    exemption for `docs/sdk.md` § Migration from the pre-Sprint-57 SDK layout with
    positive/negative self-tests, markdown link resolution, coverage markers, active
    script/scaffolding path resolution, canonical skill + template absence/sync checks
    (skipped when siblings absent), `sh -n` / `bash -n`, in-memory Python compile (no
    `__pycache__`), git hygiene (no tracked/staged pycache or generated SDK payload),
    template manifest validation.
  - `.github/workflows/sdk-verify.yml`: runs the checker and template manifest validation
    on push/PR/workflow_dispatch.
- **`playos-refdistro` `7c3e784`**
  - `playos-raylib` skill fixed to the layered SDK: preconditions use
    `sdk/frameworks/raylib/...` + `sdk/desktop/install/...`; scaffolds from canonical
    `playos-tools/templates/raylib-game`; incomplete/divergent bundled `templates/`
    removed; GL43 variant, `playos_sdl`/SDL3 routing, cloud manifest validation and planned
    S94 deploy note added.
  - New canonical `playos-sdk` skill (layout, export, three profiles, raw/raylib/SDL3+Meson,
    `playos_sdl`, cloud, validation, prereqs, implemented-vs-planned, pitfalls).
  - `AGENTS.md` skills pointer updated. User shims updated locally
    (`~/.kimi-code/skills/playos-sdk.md`, `playos-raylib.md`; out of git, recorded here).
- **`playos-samples` `f90da92`**
  - `sdk-reference/README.md`: current `$PLAYOS_SDK/scripts/...` commands; validation table
    refreshed 2026-12-26 (device musl + desktop glibc builds; `libraylib.so.600` +
    `libplayos.so.0` NEEDED); emulator evidence explicitly marked last-run 2026-09-22.
  - `cloud-demo/README.md`: libplayos 0.7.0 / verified-date note.

### Verification

- `bash tools/check-sdk-docs.sh`: **188 checks, 0 failures** locally (skills/samples/git
  checks active); repo-only copy simulating CI: **159 checks, 0 failures** (sibling checks
  skipped as designed). Migration exemption: historical section still matches the stale-path
  regex (exemption needed) while active `docs/sdk.md` lines do not; synthetic stale line is
  detected.
- `playos-spec/tools/check-sprints.sh`: 130 sprint documents, 0 failures, 0 warnings.
- Fresh `playos-refdistro/scripts/export-sdk.sh output/ally`: rc=0.
- `"$PLAYOS_SDK/scripts/validate-templates.sh"`: rc=0, 8/8 variants (gl-wsi gles3/gl46/
  desktop, vulkan-wsi + SPIR-V, raylib-game es3/gl43/desktop, sdl3-game Meson).
- `"$PLAYOS_SDK/scripts/smoke.sh"` (fresh export, samples/templates from the workspace):
  rc=0 — host `playos_sdl` tests, pkg-config isolation, LTO plugin, SDL3 closure
  compile/link, sdk-reference device+desktop, raw GL/Vulkan WSI device+desktop, all
  templates.
- `sdk-reference` device/desktop builds: rc=0 on 2026-12-26 (musl / glibc, `libraylib.so.600`,
  `libplayos.so.0`).
- `.github/workflows/sdk-verify.yml` YAML parses (PyYAML); GitHub Actions `sdk-verify` run
  `51995536198` **success**
  (https://github.com/PlayOS-Foundation/playos-tools/actions/runs/51995536198) — lightweight
  doc/path/syntax check only, no exported SDK required.
- `playos-memorymap/tools/check-map.sh`: headers, links, STATUS shape, recipes and gotchas
  pass; pre-existing token-budget failures remain (`STATUS.md` ~21.7k vs 14k,
  `08-gotchas.md` ~16.9k vs 14k) — not introduced by S90.

### Parked

- Full exported-SDK `smoke.sh` / `validate-templates.sh` remain manual/self-hosted; the
  GitHub workflow runs only the lightweight checker until the standalone SDK bundle (S92).
- `sdk-reference` desktop windowed run not performed (no display in this session); emulator
  run not re-run in S90 (last recorded PASS 2026-09-22).
- Device/QEMU validation: none required (docs/skills/CI only).
- Deep quickstart/cookbook/API content remains S95; unified CLI/scaffolding remains S91+.
- `playos-tools` still generates untracked `sdk/scripts/__pycache__` and
  `tools/playos-dev/__pycache__` on disk when run; they are ignored and the checker rejects
  tracked/staged copies.
