# Sprint 90 — SDK Truth, Documentation and Agent Surface

**Goal:** Make the PlayOS SDK documentation, templates, skills and validation truthful and
current before adding new CLI/distribution features: fix stale SDK paths and outdated
evidence, add a generic SDK agent skill, refresh the raylib skill, and add lightweight CI
checks so documentation/skill drift cannot recur.

**Primary outcome:** every documented SDK path/command exists or is explicitly marked
planned; the `playos-raylib` skill and generic `playos-sdk` skill work on the layered
Sprint-57+ SDK; SDK docs carry current versions, compatibility guidance and last-verified
evidence; lightweight SDK verification runs in CI.

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

**Sequencing:** First sprint of the SDK maturity lane (S90–S95); can start immediately and is
independent of the identity/product lanes. Touches `playos-tools`,
`playos-refdistro` (canonical skills + docs pointers), `playos-spec` (close-out/docs) and
`playos-memorymap` (SDK feature page/STATUS). No runtime game/OS behavior changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-tools/AGENTS.md`, `playos-tools/README.md`, `playos-tools/docs/sdk.md`,
`playos-tools/docs/graphics.md`, the three template READMEs and manifests,
`playos-tools/sdk/scripts/*.sh`, `playos-tools/sdk/cmake/*`,
`playos-refdistro/.kimi-code/skills/playos-raylib/SKILL.md` and its bundled templates,
`playos-refdistro/.kimi-code/skills/rogallydeveloper/SKILL.md`,
`playos-memorymap/MODULES/device-profiles.md` (new feature-page pattern) and
`playos-memorymap/STATUS.md` §Pins vs HEAD.

### State of the world (condensed — still authoritative)

- The SDK is layered (Sprint 57+): Platform Core under `sdk/{include,lib,pkgconfig,share}` and
  optional raylib under `sdk/frameworks/raylib/{include,lib,pkgconfig,desktop}`.
  `docs/sdk.md` and `docs/graphics.md` already document this layout.
- **Stale agent skill:** `playos-refdistro/.kimi-code/skills/playos-raylib/SKILL.md` still
  checks `$SDK/include/raylib.h`, `$SDK/lib/libraylib.so` and `$SDK/desktop/raylib/...` (the
  pre-S57 layout), and its bundled `templates/CMakeLists.txt` uses old `RAYLIB_INCLUDE_DIR` /
  `PLAYOS_SDK/include` hints. The canonical templates in `playos-tools/templates/` use the
  current `raylib-playos.pc` / `RAYLIB_DIR` layout. There is no generic `playos-sdk` skill.
- **Docs drift:** `playos-tools/README.md` is two lines; `playos-tools/AGENTS.md` and
  `.github/copilot-instructions.md` mention packaging/templates/deployment as if implemented;
  `docs/graphics.md` cites Mesa 26.1.6/S55–S58 evidence while the image is S84 (Mesa 26.3.2,
  kernel 7.4); `playos-samples/sdk-reference/README.md` records a 2026-09-22 validation table;
  `docs/sdk.md` is reference-heavy and lacks a quickstart/troubleshooting/version matrix.
- `playos-tools` has no `.github/workflows/`; `sdk/scripts/smoke.sh` and
  `validate-templates.sh` build samples/templates but have no CI job in this repo.
- `sdk/scripts/build-device.sh` and `build-emulator.sh` duplicate pkg-config/profile setup;
  `build-desktop.sh` sets host RPATH; no unified CLI yet (Sprint 91).
- `sdk/perf/test_playos_perf.c` exists but is exercised from `tools/playos-dev/tests`, not a
  dedicated SDK validation workflow.

### Gotchas that will cost hours

- **Skills live in `playos-refdistro/.kimi-code/skills/`** with user shims under
  `~/.kimi-code/skills/`; keep the canonical skill/shim pattern consistent. Do not point a
  skill at `$SDK/include/raylib.h` or `$SDK/lib/libraylib.so`; the current paths are framework
  paths (`sdk/frameworks/raylib/...`) and the `raylib-playos` pkg-config.
- **Generated SDK dirs are ignored:** `sdk/{toolchain,lib,include,desktop,frameworks,share}` and
  generated core `.pc` files are produced by `export-sdk.sh`; commit only scaffolding and
  docs/skills.
- **Do not overclaim tooling:** `.gpk` packaging and a unified `playos` CLI are planned in
  S91–S94; S90 docs must distinguish “available now” from “planned” and not copy commands that
  do not exist.
- **Check commands against the tree:** `sdk/scripts` use `PLAYOS_SDK` and `PLAYOS_REFDISTRO`;
  `smoke.sh` needs an exported SDK + samples/templates; `validate-templates.sh` needs host
  `glslangValidator` for Vulkan; docs must state prerequisites.
- **Do not edit generated `sdk/` payload or `book/`**; run `tools/check-sprints.sh` and
  `mdbook build`.
- **Do not break existing tests/builds:** `sdk/scripts/*.sh` should remain POSIX-sh compatible;
  template builds must keep passing `smoke.sh`/`validate-templates.sh`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 90 — SDK Truth, Documentation and Agent Surface.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-90.md, then
playos-tools/AGENTS.md, README.md, docs/sdk.md, docs/graphics.md, templates/,
sdk/scripts/, sdk/cmake/, playos-refdistro/.kimi-code/skills/playos-raylib/SKILL.md,
playos-memorymap/MODULES/device-profiles.md and STATUS.md.

WORK ISOLATED: implement docs/readme/skill/template fixes and lightweight validation in
playos-tools and playos-refdistro (canonical skills); playos-spec and playos-memorymap are
read-only except the coordinator-owned close-out S90-T4. Do not implement the CLI, packaging
or device deploy (S91–S94).

DELIVERABLE: corrected SDK docs/README/template READMEs with current S84 evidence and explicit
implemented-vs-planned status; a fixed playos-raylib skill aligned to the layered SDK and a
new generic playos-sdk skill; a path/command consistency check and lightweight SDK validation
CI in playos-tools; all documented paths/commands verified.
```

---

## Decisions locked

1. **Canonical SDK doc:** `playos-tools/docs/sdk.md` is the SDK guide; `docs/graphics.md` is
   the graphics capability/porting reference; `playos-tools/README.md` becomes a real entry
   point and `playos-tools/AGENTS.md` states implemented vs planned accurately.
2. **Skill layout stays consistent:** canonical skills live in
   `playos-refdistro/.kimi-code/skills/`, with user shims in
   `~/.kimi-code/skills/`. Fix `playos-raylib` in place (current layered SDK paths and
   canonical templates) and add a generic `playos-sdk` skill covering core/raw/raylib/desktop/
   emulator workflows.
3. **Docs are evidence-dated:** state the verified image stack (kernel 7.4, Mesa 26.3.2,
   wlroots 0.20.2, raylib 6.0) and date/commit context; do not present S55–S58 measurements as
   current without a refresh note.
4. **Documentation truth gate:** add a lightweight repository check that verifies documented
   command/path references exist (or are explicitly marked planned), plus a CI workflow for
   shell/Python syntax and doc checks. Heavy exported-SDK smoke remains an explicit
   documented/manual/self-hosted job until S92 bundles make it self-contained.
5. **No code feature changes in this sprint:** no new CLI commands, no packaging, no device
   deploy integration, no runtime/firmware edits.
6. **Templates remain canonical in `playos-tools/templates/`:** skill-bundled templates, if
   kept, must be refreshed from/copied to match canonical templates rather than diverging.

---

## Design

### Documentation fixes

- `playos-tools/README.md`: one-page overview (what SDK is, three profiles, current commands,
  template list, docs links, planned S91–S94 capabilities).
- `docs/sdk.md`: add a concise quickstart/command table using current script paths; clarify
  current vs planned CLI/packaging; add a version-compatibility table (SDK/export image,
  `PLAYOS_API_VERSION`, libplayos, raylib variants, kernel/Mesa); link to
  `docs/quickstart.md` if split out.
- `docs/graphics.md`: refresh capability-matrix evidence to the current S84 stack and note any
  unverified claims; ensure template references match canonical paths.
- Template READMEs and `playos-samples/sdk-reference/README.md`: update stale layout paths and
  old validation dates; point at current profile commands.
- `playos-tools/AGENTS.md` / `.github/copilot-instructions.md`: keep rules but label packaging
  and deployment as planned through Sprints 91–94, with current build/test commands as the
  implemented surface.

### Skills

- Fix `playos-raylib/SKILL.md` preconditions, build/run/device snippets and template CMake for
  the layered SDK:
  - verify framework paths under `$PLAYOS_SDK/frameworks/raylib/...` and desktop under
    `frameworks/raylib/desktop`;
  - use `raylib-playos` / `raylib-playos-gl43` pkg-config or the canonical template CMake;
  - include `validate-templates.sh` and `build-emulator.sh` prerequisites;
  - replace manual `tar | ssh` device deployment only after S94; for now keep the working
    recipe clearly marked as the current dev-only workaround.
- Add `playos-sdk/SKILL.md` routing: SDK layout, export-sdk, core vs framework, templates,
  three profiles, raw GL/Vulkan vs raylib, pkg-config isolation, smoke/validate, prerequisites,
  and references to `docs/sdk.md`/`docs/graphics.md` and Sprints 90–95.
- Keep user shims pointing at the canonical files; update `playos-refdistro/AGENTS.md`/docs
  pointer if needed.

### Validation

Add `playos-tools/tools/check-sdk-docs.sh` (or equivalent) that:
- checks key documented paths exist in the repository/SDK template tree;
- rejects stale pre-S57 raylib paths in active docs/skills (`$SDK/include/raylib.h`,
  `$SDK/lib/libraylib.so`, `$SDK/desktop/raylib`);
- verifies template/README links and required files exist;
- runs shell syntax checks for `sdk/scripts/*.sh` and Python compile checks for
  `tools/playos-dev/*.py`;
- is wired into a `playos-tools/.github/workflows/sdk-verify.yml` lightweight job (and a
  documented manual/self-hosted full smoke job if an exported SDK is available).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Refresh README/docs/template/sample references; add doc/path check script and SDK verification workflow; no new CLI/packaging yet. |
| `playos-refdistro` | Fix `playos-raylib` skill + bundled templates for layered SDK; add `playos-sdk` canonical skill and user shim; update docs pointers. |
| `playos-spec` | Close-out Result and any documentation contract notes. |
| `playos-memorymap` | Close-out SDK feature page/STATUS links/evidence. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S90-T1 | Refresh `README.md`, `docs/sdk.md`, `docs/graphics.md`, template READMEs and `sdk-reference` evidence to current S84/layered SDK reality with implemented-vs-planned clarity | `playos-tools`, `playos-samples` (docs only) | not started |
| S90-T2 | Fix `playos-raylib` skill + bundled templates for Sprint-57+ paths; add canonical `playos-sdk` skill and user shim; update refdistro docs pointer | `playos-refdistro` | not started |
| S90-T3 | Add SDK doc/path consistency checker + lightweight `sdk-verify.yml` CI; document full smoke prerequisites; verify commands/paths | `playos-tools` | not started |
| S90-T4 | Close-out: Result, spec pin/roadmap/STATUS/future SDK feature page updates | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. No active SDK doc or skill references the removed pre-S57 raylib SDK paths; documented
   paths/commands pass the new consistency check.
2. `playos-raylib` skill preconditions/build steps and bundled template work against the
   current layered SDK; `playos-sdk` skill exists with a user shim and current routing.
3. `docs/sdk.md`, `docs/graphics.md`, `playos-tools/README.md`, template docs and
   `sdk-reference/README.md` accurately describe current commands, paths, S84 stack evidence
   and explicitly label future CLI/packaging/deploy as planned (S91–S94).
4. Lightweight SDK verification workflow/check runs green locally and in CI; shell/Python
   syntax checks pass; existing `smoke.sh`/`validate-templates.sh` remain valid.
5. No runtime/firmware/CLI behavior changes are mixed into this sprint; Result records exact
   checks, docs/skills diffs and parked checks.

---

## Test Strategy

- **Host:** doc/path consistency check, `bash -n` on SDK scripts, Python compile checks,
  markdown/link checks if available; skill template path checks.
- **Exported SDK (manual/self-hosted when available):** run `sdk/scripts/validate-templates.sh`
  and `smoke.sh` after the skill/template and docs updates to prove commands are real.
- **QEMU/device:** none; no runtime behavior change.
- **CI:** `playos-tools` lightweight `sdk-verify` workflow runs on push/PR; record run URL and
  any job that remains manual/self-hosted.

---

## Risks

| Risk | Mitigation |
|---|---|
| Docs/skills are updated but still drift later | Add path/command check + CI workflow; reference canonical paths and dated evidence |
| Skill changes conflict with user-level shims | Follow existing canonical/shim pattern, document both, keep shim pointer only |
| Claiming planned features exist | Explicit implemented-vs-planned sections and acceptance criterion 3 |
| Full smoke needs heavy SDK export | Keep lightweight CI in S90; S92 makes standalone SDK bundle/self-contained smoke practical |
| Template/skill duplication diverges | Make `playos-tools/templates/` canonical and copy/refresh skill templates from it |

---

## Result

**Closed:** _pending_ — fill at close-out with docs/skills commits, check/CI evidence, current
stack/version matrix and parked checks.
