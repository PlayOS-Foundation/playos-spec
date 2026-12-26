# Sprint 92 — Reproducible Standalone SDK Distribution and Versioning

**Goal:** Produce a self-contained, versioned, checksummed PlayOS SDK release artifact that a
third-party developer or AI agent can download and use without a PlayOS Buildroot checkout,
with an `sdk-manifest.json` tying SDK, image, `libplayos` ABI, graphics stack and CLI/templates
together.

**Primary outcome:** `scripts/export-sdk-bundle.sh` builds
`output/release/playos-sdk-<version>-linux-x86_64.tar.xz` (+ `.sha256`); extracting it and
running `playos doctor`/template validation works with `PLAYOS_SDK` pointing inside the
bundle; the manifest reports SDK/image/API/raylib/SDL3/Mesa/kernel versions and source
commits; release CI publishes the bundle alongside existing artifacts.

**Status:** 🟢 Done (2026-12-26) — standalone SDK bundle export/sanitizer, `sdk-manifest-v1`
schema/CLI/doctor support, release/dev-release integration, docs and close-out implemented;
see Result.

**Sequencing:** After [Sprint 91](Sprint-91.md) (CLI/scaffolding lives in the bundle); S93 is
done (`.gpk` packaging/store tooling is included in the SDK payload). Touches
`playos-refdistro` (bundle script, `export-sdk.sh` source fallback, `versions.lock`,
release/dev-release workflows, docs), `playos-tools` (manifest schema/CLI reading/doctor,
quickstart/docs, tests, checker/CI), `playos-spec` (`schemas/sdk-manifest-v1.json` + close-out),
`playos-samples` only for docs pointers; no OS/runtime behavior changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-refdistro/AGENTS.md`, `scripts/export-sdk.sh`, `scripts/export-sdk-headers.sh`,
`versions.lock`, `scripts/verify-versions.sh`,
`br2-external/board/common/post-build.sh`, `.github/actions/compute-pins/action.yml`,
`.github/workflows/release.yml` and `dev-release.yml`,
`playos-tools/docs/sdk.md`, `sdk/bin/playos` and `sdk/py/playos_cli/{sdk_info,doctor,cli}.py`
and `schemas/`, `playos-tools/docs/packaging.md`, `playos-spec/src/platform-api.md`, and
`playos-memorymap/STATUS.md` §Pins vs HEAD.

### State of the world (condensed — authoritative as of 2026-12-26)

- `playos-refdistro/scripts/export-sdk.sh [out] [tools-root]` populates `<tools-root>/sdk`
  from `<out>` (default `output/ally`, sibling `../playos-tools`). It needs committed
  `playos-tools` scaffolding (`sdk/perf/playos_perf.h`, `sdk/{cmake,scripts,meson,
  frameworks-src,pkgconfig/playos.pc,bin,py}`, etc.), builds desktop raylib + stub libplayos
  shim from **workspace sibling** sources (`../../playos-shell/external/raylib`,
  `../../playos-platform-api`) and leaves `sdk/desktop/.build/` behind.
- Generated SDK payload is gitignored (toolchain ~656 MB including a 305 MB sysroot copy);
  committed scaffolding (`sdk/bin`, `sdk/py`, `sdk/scripts`, `sdk/{cmake,meson,
  frameworks-src,perf,pkgconfig/playos.pc}`, `sdk/tests`, `sdk/py/playos_cli/schemas/`)
  survives export. S91 CLI (`sdk/bin/playos`, `sdk/py/playos_cli/`) and S93
  packaging/store (`package.py`, `store.py`, `ed25519.py`) are in the committed tree.
- **Real host-path leaks in the exported payload (verified):** `toolchain/bin/
  toolchain-wrapper` embeds `/home/<user>/playos/playos-refdistro/output/ally` in
  `CCACHE_BASEDIR`; `toolchain/.../ldscripts/*` contain build-host `SEARCH_DIR` paths; the
  copied sysroot (305 MB) contains target rootfs binaries/unstripped libs with DWARF build
  paths plus `.la`/`.pc` files with host paths; `sdk/desktop/.build` (11 MB) contains CMake
  build paths. A naive "no host paths" scan fails today.
- `versions.lock` has **no `PLAYOS_TOOLS_COMMIT`**; `verify-versions.sh` REQUIRED list has no
  tools pin; `compute-pins` outputs only `buildroot`/`toolchain`. `release.yml` checks out
  only `playos-refdistro`; `make setup` clones playos-shell/platform-api/samples into
  `src/`, not `playos-tools` (and `export-sdk.sh` currently looks only at workspace
  siblings, so CI bundle builds would silently skip desktop raylib/libplayos).
- Release automation: `release.yml` (tag `v*` / dry-run dispatch) builds the production Ally
  image, signs EFI, creates `.playosb`, writes/signs `playos-update.json`, builds
  `playos-<tag>-sdk-headers.tar.gz` via `export-sdk-headers.sh`, compresses the installer,
  runs `sha256sum * > SHA256SUMS.txt` in `output/release`, uploads `output/release/*` as
  workflow artifact (dry run) or GitHub Release (`files: output/release/*`). It does **not**
  publish a full SDK bundle. `dev-release.yml` has `ally-dev`, `intel-dev`, `ally-prod`
  jobs; `ally-dev` uploads workflow artifacts and publishes fixed assets to the
  `dev-latest` prerelease; a `release` job (dispatch) aggregates `*.img.xz` checksums.
- Build info (`/etc/playos/build-info`, written by `post-build.sh`): `PLAYOS_VERSION`
  (strips a leading `v`; pipeline sets `PLAYOS_RELEASE_VERSION` to the tag; local builds
  currently record `dev`), `PLAYOS_CHANNEL` (`dev`/`prod` from the defconfig),
  `PLAYOS_SPEC_COMMIT`, `PLAYOS_SHELL_COMMIT`, `PLAYOS_KERNEL`, and a non-deterministic
  `PLAYOS_BUILD_DATE`. `MESA_VERSION` in `versions.lock` is empty; the Mesa version is
  available from `output/<target>/build/mesa3d-<ver>/` (currently `mesa3d-26.3.2`).
- `sdk_info.py`/`doctor.py` currently read API/libplayos/templates from the exported SDK
  only; there is no `sdk-manifest.json` reader/schema. `resolve_templates_dir` checks
  `PLAYOS_TEMPLATES_DIR` → `$SDK/templates` → `$SDK/../templates`; `resolve_refdistro_dir`
  looks for sibling/`../..` layouts.
- `playos-tools/docs/` currently has `sdk.md`, `graphics.md`, `sdl3-porting.md`,
  `cloud-services.md`, `packaging.md`, `benchmarking.md` (no quickstart). Templates are
  `gl-wsi`, `raylib-game`, `sdl3-game`, `vulkan-wsi`. Template READMEs link
  `../../docs/graphics.md` (so `templates/` + `docs/` must share the bundle root).
  `sdk/scripts/smoke.sh` requires `PLAYOS_SAMPLES_DIR` or `$SDK/../../playos-samples`
  (samples `sdk-reference`, `gl-wsi-demo`, `vulkan-wsi-demo`; ~212 KB total) and
  `validate-templates.sh` needs host `glslangValidator`, `meson`/`ninja`,
  `wayland-scanner`, host graphics/Vulkan/Wayland/ALSA dev libs (`setup-ubuntu.sh`
  installs these including `glslang-tools`).
- License files currently available: raylib `playos-shell/external/raylib/LICENSE`
  (workspace sibling or `src/playos-shell`), cglm `sdk/frameworks-src/cglm/LICENSE`, SDL3
  `output/<target>/build/playos-sdl3-*/LICENSE.txt` (and closure source build dirs);
  exported `sdk/frameworks/sdl3/licenses/` only has cglm.
- S93 is done: `.gpk` packaging/store tooling is in `playos-tools/sdk/py/playos_cli/`
  (`package.py`, `store.py`, `ed25519.py`) and must be included in the bundle.
- Determinism tooling on the host: GNU tar 1.35, xz 5.4.5; Buildroot toolchain-wrapper
  source is available at `playos-refdistro/buildroot/toolchain/toolchain-wrapper.c`.

### Gotchas that will cost hours

- **Do not commit generated SDK/tarball.** Bundle output belongs under `output/` (ignored);
  release CI uploads it as a workflow artifact/release asset. Never include `/data`, SSH
  keys, dev signing keys, `store.key.sec`, build caches, `.git` or `__pycache__`.
- **CI needs pinned `playos-tools`:** add `PLAYOS_TOOLS_COMMIT` (full 40-hex SHA) to
  `versions.lock` and `verify-versions.sh` REQUIRED, emit it from `compute-pins`, and check
  out `PlayOS-Foundation/playos-tools` at that pin into a local path (e.g. `.playos-tools`)
  in release/dev-release jobs; pass `--tools-dir`. `export-sdk.sh` must resolve
  raylib/platform-api sources from workspace siblings **or** `$REPO_DIR/src/...` (CI clones
  via `make setup`); keep workspace behavior unchanged. Samples come from
  `--samples-dir` / sibling `playos-samples` / `src/playos-samples` (make setup clones
  the pinned commit).
- **Sanitize the exported payload before publishing** (acceptance requires no absolute host
  paths): drop `sdk/desktop/.build` (and any build/CMake dirs); prune the toolchain sysroot
  to compiler-needed headers/libs (`usr/include`, needed `lib`/`usr/lib` libraries/crt;
  drop target `/usr/bin`, `/usr/sbin`, `/usr/libexec`, `/usr/share`, `/etc`, `/var`,
  `bin`, `sbin`, `.la`/`.pc`, docs/man); strip debug info from retained target ELF libs
  (`--strip-debug`) so DWARF build paths are gone; rewrite/strip host build paths in
  `ldscripts` (replace build-host `SEARCH_DIR` with sysroot-relative/standard dirs),
  `mkheaders.conf`, `configargs.h`/`.la` etc.; neutralize or rebuild the
  `toolchain-wrapper` embedded output path (e.g. rebuild from Buildroot source without
  absolute `CCACHE_BASEDIR`, or in-place replace the path string) and verify the wrapper,
  LTO plugin and template builds still work. Ensure no absolute symlinks. The staged tree
  must contain **zero** matches for `$OUT`, `$WORKSPACE`, `$HOME`, `/home/`, `/root/`,
  `/Users/` (scan both text files and ELF strings) and no secret patterns (private key
  headers, `manifest-key.sec`, `store.key.sec`).
- **Determinism contract (locked):** stage with normalized modes (dirs `0755`, files
  `0644`/`0755` if any execute bit is set, no setuid/setgid, symlink targets relative),
  owner/group 0 and mtime 0; archive with GNU tar
  `--format=gnu --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner` over the
  single top dir `playos-sdk-<version>-linux-x86_64/`, piped to `xz -T1 -6 --check=crc64`;
  no timestamps/hostnames/usernames/build dates in manifest or archive; write
  `sha256sum` sidecar (`<hex>  <filename>`). Byte-identical output is guaranteed for
  same-input + same-tar/xz versions; document the toolchain scope and add a dual-build
  test.
- **Version identity must be truthful:** read `PLAYOS_VERSION`/`PLAYOS_CHANNEL`/
  `PLAYOS_KERNEL` from `$OUT/target/etc/playos/build-info`. A concrete version is required
  (`dev`/empty fails unless `--version V` is given; if build-info has a concrete version
  and `--version` differs, fail). `sdk_version == image_version` (normalized without
  leading `v`); do not invent a decoupled SDK version. Kernel must match
  `versions.lock` `LINUX_VERSION`. Mesa comes from `output/<target>/build/mesa3d-*`
  (fail if missing/ambiguous); raylib/SDL3/cglm versions come from the SDK framework
  `.pc` files; API/libplayos versions come from the SDK header/pc. Do **not** copy the
  non-deterministic `PLAYOS_BUILD_DATE`.
- **Manifest location is single-canonical:** `sdk-manifest.json` at the **bundle root**
  (`<bundle>/sdk-manifest.json`); no `sdk/` duplicate. CLI resolves
  `$PLAYOS_SDK/sdk-manifest.json` then `$PLAYOS_SDK/../sdk-manifest.json`. Bundle-root
  `checksums.sha256` is referenced by `inventory.checksums_file` and lists bundle-relative
  paths (every file except `checksums.sha256` itself, sorted), including
  `sdk-manifest.json`.
- **Layout must match CLI/docs resolution:** `PLAYOS_SDK=<bundle>/sdk`; `templates/` and
  `docs/` at the bundle root (`$SDK/../templates`, `$SDK/../docs`); template READMEs keep
  their `../../docs/...` links working. Include the smoke samples under `samples/` and
  add `$SDK/../samples` as a fallback in `smoke.sh` so `PLAYOS_SAMPLES_DIR` is optional
  inside a bundle.
- **Manifest schema/CLI:** add `playos-spec/schemas/sdk-manifest-v1.json` and a bundled
  copy in `sdk/py/playos_cli/schemas/sdk-manifest-v1.json` with a pinned SHA-256 +
  sibling-equality test (same pattern as S91/S93). `playos sdk info --json` adds
  `manifest`/`manifest_path`/`manifest_valid`/`manifest_errors` (workspace export with no
  manifest still returns `ok: true`, `manifest: null`); `playos doctor` validates a
  present manifest (schema + cross-check API/libplayos/platform/templates/frameworks/
  inventory), reports a missing manifest as a non-required informational check, and
  `doctor --verify-checksums` verifies `checksums.sha256` hashes/existence. Manifest
  corruption/mismatch is a required doctor failure.
- **Verification must not rely on the workspace:** in the extraction test unset
  `PLAYOS_TEMPLATES_DIR`, `PLAYOS_SAMPLES_DIR`, `PLAYOS_REFDISTRO`, `PLAYOS_DEV_KEY` and
  use a temp `HOME`; host prerequisites (glslangValidator, meson, ninja, wayland-scanner,
  host Mesa/Vulkan/Wayland/ALSA dev libs) still apply and are reported by `doctor`/docs.
  Emulator run needs a separately provided `PLAYOS_REFDISTRO` + emulator image — document
  as optional/parked.
- **Do not break existing release assets/names:** keep `playos-<tag>-sdk-headers.tar.gz`,
  `.playosb`, `playos-update.json(.sig)`, installer `.img.xz`, `BOOTX64.EFI.signed`,
  `SHA256SUMS.txt` unchanged; add the SDK bundle + `.sha256` additively (before the
  `sha256sum *` step so `SHA256SUMS.txt` includes them). `release.yml` dry-run must still
  publish nothing; dev-release `dev-latest` fixed assets stay unchanged (dev SDK bundle is
  a workflow artifact only).
- **Keep existing release asset names exact:** `BOOTX64.EFI.signed`, installer `.img.xz`,
  `.playosb`, `playos-update.json(.sig)`, `playos-<tag>-sdk-headers.tar.gz`,
  `SHA256SUMS.txt` are unchanged; the new asset is
  `playos-sdk-<version>-linux-x86_64.tar.xz` + `.sha256`.
- **License/notice audit:** include `docs/licenses/` (raylib LICENSE, cglm LICENSE, SDL3
  LICENSE, plus available closure license files discovered from build dirs where
  practical) and `docs/THIRD_PARTY_NOTICES.md`; fail the bundle build if the required
  raylib/cglm/SDL3 license sources are missing. Never silently ship binaries without
  notices.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 92 — Reproducible Standalone SDK Distribution and Versioning.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-92.md, then
playos-refdistro/AGENTS.md, scripts/export-sdk.sh, scripts/export-sdk-headers.sh,
versions.lock, scripts/verify-versions.sh, br2-external/board/common/post-build.sh,
.github/actions/compute-pins/action.yml, .github/workflows/release.yml and dev-release.yml,
playos-tools/docs/sdk.md, sdk/bin/playos and sdk/py/playos_cli/ (S91 CLI, S93 package/store),
and playos-memorymap/STATUS.md.

WORK ISOLATED: implement the bundle script, export-sdk fallback, pins/workflows in
playos-refdistro; manifest schema/CLI/doctor/tests/docs/checker in playos-tools; add
playos-spec/schemas/sdk-manifest-v1.json (S92-T1) and close-out Result (S92-T4);
playos-spec/memorymap otherwise read-only. Do not change runtime/OS behavior or device
install paths.

DELIVERABLE: deterministic standalone bundle script + sdk-manifest-v1 schema/manifest +
checksums + sanitized/relocated toolchain payload + pinned playos-tools checkout in
release/dev-release CI + CLI sdk info/doctor manifest verification + extraction smoke tests
+ standalone quickstart/compatibility docs; the archive works when extracted to a clean
directory without the PlayOS workspace.
```

---

## Decisions locked

1. **Bundle layout (single canonical manifest):** archive
   `playos-sdk-<version>-linux-x86_64.tar.xz` extracts to
   `playos-sdk-<version>-linux-x86_64/`:
   - `sdk/` — generated payload (sanitized toolchain/core/frameworks/desktop) + committed
     CLI (`bin/playos`, `py/playos_cli/` incl. S93 package/store and bundled schemas),
     scripts, cmake/meson/frameworks-src, perf, `pkgconfig/playos.pc`
   - `templates/` — the four canonical templates
   - `docs/` — all `playos-tools/docs/*.md` + new `docs/quickstart.md`, `docs/licenses/`,
     `docs/THIRD_PARTY_NOTICES.md`
   - `samples/` — `sdk-reference`, `gl-wsi-demo`, `vulkan-wsi-demo` (smoke samples)
   - `sdk-manifest.json` (canonical, bundle root only)
   - `checksums.sha256` (bundle-relative sorted SHA-256 inventory; excludes itself)
   `PLAYOS_SDK` points at `.../sdk/`; `playos` is `.../sdk/bin/playos`.
2. **Archive format:** GNU tar (`--format=gnu --sort=name --mtime='@0' --owner=0
   --group=0 --numeric-owner`) over the top dir + `xz -T1 -6 --check=crc64`; sidecar
   `<archive>.sha256` with `<hex>  <filename>`. Document that byte identity is guaranteed
   for same inputs + same tar/xz versions; add a dual-build determinism test. Staging
   normalizes modes (dirs 0755; files 0644 or 0755 when any execute bit is set; no
   setuid/setgid; symlinks relative).
3. **Manifest contract (`playos-spec/schemas/sdk-manifest-v1.json`, canonical JSON, sorted
   keys/compact/no trailing newline, no timestamps):** required fields:
   - `schema_version`: `1`
   - `sdk_version`, `image_version`: same concrete version string (no leading `v`;
     `sdk_version == image_version`; must not be `dev`)
   - `image_channel`: `"dev"` or `"prod"` (from build-info)
   - `playos_api_version` (int), `playos_api_version_minor` (int)
   - `libplayos_version` (string)
   - `platform`: `"linux-x86_64"`, `architecture`: `"x86_64"`
   - `kernel_version`, `mesa_version`, `raylib_version`, `sdl3_version`,
     `cglm_version` (strings; derived: build-info/versions.lock kernel,
     `$OUT/build/mesa3d-*`, framework `.pc` versions)
   - `frameworks`: subset/order `["raylib","sdl3"]` matching present frameworks
   - `templates`: ordered list of template ids matching `templates/`
   - `source_commits`: object with full 40-hex `buildroot`, `spec`, `platform_api`,
     `runtime`, `init`, `compositor`, `shell`, `samples`, `reference_devices`, `cloud`,
     `raylib`, `playos_tools`, `refdistro` (versions.lock pins + `PLAYOS_TOOLS_COMMIT` +
     refdistro git HEAD or `--refdistro-commit`; fail if any missing/invalid)
   - `inventory`: `{file_count, total_bytes, checksums_file: "checksums.sha256"}` covering
     every bundled regular file except `checksums.sha256` itself.
   `additionalProperties: false`; CLI bundles a copy with SHA-256 pin + sibling equality
   test. Do not include `PLAYOS_BUILD_DATE` or host paths.
4. **Version compatibility:** the bundle is built from and compatible with its originating
   image release; `PLAYOS_API_VERSION` is the hard ABI gate. Docs (`docs/sdk.md`
   compatibility matrix + `docs/quickstart.md`) show SDK version ↔ image tag/channel ↔
   API ↔ raylib/SDL3/Mesa/kernel; `sdk info` reports the manifest; `doctor` cross-checks
   values and fails on mismatches (missing manifest is informational outside bundles).
5. **Release integration + pins:** add `PLAYOS_TOOLS_COMMIT` to `versions.lock` and
   `verify-versions.sh` REQUIRED; emit `playos_tools` from `compute-pins`; `release.yml`
   checks out `PlayOS-Foundation/playos-tools` at that pin (e.g. `.playos-tools`) and runs
   `export-sdk-bundle.sh --target ally-production --out output/release --tools-dir
   .playos-tools --samples-dir src/playos-samples` before the `SHA256SUMS.txt` step;
   release notes add a bundle bullet; existing asset names/steps remain unchanged.
   `dev-release.yml` `ally-dev` builds the dev-version bundle with the same script and
   uploads it as a workflow artifact (`ally-dev-sdk`; not added to `dev-latest`
   assets/SHA256SUMS). Dry-run `release.yml` publishes nothing.
6. **Standalone docs/templates/samples:** `playos new/validate/build/run/validate-templates`
   and `smoke.sh` work from the extracted bundle for device+desktop (desktop for CMake
   templates; `sdl3-game` desktop remains unsupported) with templates resolved at
   `$SDK/../templates` and samples at `$SDK/../samples` (update `smoke.sh` default
   candidate order: `PLAYOS_SAMPLES_DIR` → `$SDK/../samples` → `$SDK/../../playos-samples`).
   Quickstart covers extraction, `PATH`/`PLAYOS_SDK`, host prerequisites, `doctor`,
   `templates list`, `new`, `validate`, `build`, `validate-templates.sh`, `smoke.sh`, and
   the emulator limitation (`PLAYOS_REFDISTRO` + emulator image separately required).
7. **No workspace/network assumptions at runtime:** `new/validate/build --profile
   device|desktop`/`doctor`/`sdk info` need no `playos-tools`/`playos-refdistro` checkout,
   no `PLAYOS_TEMPLATES_DIR`/`PLAYOS_SAMPLES_DIR` and no network; emulator run is
   explicitly documented as requiring a local refdistro/emulator image.
8. **Payload sanitization/relocation:** the bundle staging step excludes
   `sdk/desktop/.build`, prunes the toolchain sysroot to compiler-needed
   headers/libs/crt, strips target-lib debug info, removes `.la`/`.pc`/target binaries,
   rewrites/strips absolute host paths in ldscripts/other text files, neutralizes/rebuilds
   the `toolchain-wrapper` embedded `CCACHE_BASEDIR` path, and ensures no absolute
   symlinks or secret files. Staged tree must have zero host-path/path-leak matches
   (text+ELF strings) and pass a post-extraction compile/LTO/template build. Also update
   `export-sdk.sh` to resolve raylib/platform-api sources from workspace siblings or
   `$REPO_DIR/src/...` and drop `desktop/.build` after desktop builds.
9. **CLI manifest behavior:** `playos sdk info --json` adds `manifest` (object|null),
   `manifest_path`, `manifest_valid`, `manifest_errors` and prints manifest fields in
   human mode without breaking existing fields/tests; `playos doctor` adds a
   `sdk_manifest` check (absent → `ok: false, required: false` informational; present →
   schema + API/libplayos/platform/templates/frameworks/inventory checks required) and a
   `--verify-checksums` option that verifies `checksums.sha256` (hashes, missing/extra
   files); fixture-bundle tests cover valid/missing/corrupt/mismatch/checksum cases.
10. **Script interface:** `playos-refdistro/scripts/export-sdk-bundle.sh` accepts
    `--target <output-dir-name>` (default `ally-production`; `ally` for dev),
    `--out DIR` (default `output/release`), `--version V` (only needed when build-info is
    `dev`; must match concrete build-info), `--tools-dir DIR` (default sibling
    `../playos-tools`), `--samples-dir DIR` (default sibling or `src/playos-samples`),
    `--refdistro-commit SHA` (default git HEAD), `--work-dir DIR` (default temp, cleaned
    up), `--skip-verify` (debug only; documented), `--keep-stage`. It fails fast on missing
    build-info/version/Mesa/source commits/licenses/GNU tar/xz; writes archive + `.sha256`;
    runs the extraction verification (doctor, sdk info, templates list, new/validate,
    device+desktop build for a CMake template, `validate-templates.sh`, `smoke.sh`) in a
    clean environment; prints archive path/sha256/manifest summary. No `make` target
    required (optional convenience target allowed if documented).
11. **License/notice set:** `docs/licenses/` contains raylib LICENSE (from
    `playos-shell/external/raylib/LICENSE`, sibling or `src/`),
    `docs/licenses/cglm/LICENSE` (committed `sdk/frameworks-src/cglm/LICENSE`),
    `docs/licenses/SDL3/LICENSE.txt` (from `$OUT/build/playos-sdl3-*/LICENSE.txt`), plus
    available closure license files where discoverable; `docs/THIRD_PARTY_NOTICES.md`
    lists bundled components and license pointers; missing required license sources fail
    the bundle build.
12. **Docs/checker/CI scope:** update `playos-tools/README.md`, `AGENTS.md`,
    `.github/copilot-instructions.md`, `docs/sdk.md` (distribution/compatibility section,
    manifest), add `docs/quickstart.md`, update `.gitignore` if needed, and extend
    `tools/check-sdk-docs.sh` (required `sdk_manifest.py`/bundled schema/quickstart/tests,
    documented paths, coverage tokens, schema pin tests) and
    `.github/workflows/sdk-verify.yml` (new unit tests + fixture-bundle CLI smoke, no
    exported SDK). Do not add a heavy real-bundle job to the push workflow; the release
    workflow builds + verifies the real bundle, and local/manual evidence is recorded in
    Result. Update `playos-memorymap/RECIPES/12-tag-driven-release.md` for the new asset.

---

## Design

### Bundle creation flow

```text
buildroot output (output/ally-production or output/ally)
  └─ export-sdk-bundle.sh
       ├─ validate build-info version/channel/kernel, versions.lock commits,
       │  PLAYOS_TOOLS_COMMIT, Mesa dir, license sources, GNU tar/xz
       ├─ resolve tools dir (pinned checkout) + samples dir + refdistro commit
       ├─ stage committed scaffolding from tools (allowlist; exclude tests/.git/caches)
       ├─ run export-sdk.sh <out> <stage-tools>   (sources: workspace siblings or src/)
       ├─ sanitize: drop .build dirs; prune/strip sysroot; fix ldscripts/text paths;
       │  rebuild/neutralize toolchain-wrapper path; reject absolute symlinks/secrets
       ├─ copy templates/, docs/* + quickstart + licenses/notices, samples/
       ├─ write canonical sdk-manifest.json + checksums.sha256 (bundle-relative)
       ├─ deterministic tar (GNU flags) | xz -T1 -6 --check=crc64 -> archive
       ├─ write archive.sha256
       └─ extract to temp, clean env: doctor, sdk info, templates, new/validate,
          device+desktop build, validate-templates.sh, smoke.sh (samples from bundle)
```

The script builds in a temp staging dir so the workspace tree is never mutated; it uses
`export-sdk.sh` unchanged except source-root fallback and `.build` cleanup (workspace
behavior stays compatible).

### Manifest derivation (`sdk-manifest.json`)

- `sdk_version`/`image_version`: build-info `PLAYOS_VERSION` (or `--version` when `dev`;
  mismatch → error); `image_channel`: build-info `PLAYOS_CHANNEL` (`dev`/`prod`);
  `kernel_version`: build-info `PLAYOS_KERNEL`, must equal `versions.lock` `LINUX_VERSION`.
- `playos_api_version`/`_minor` from `sdk/include/playos/playos.h`;
  `libplayos_version` from `sdk/pkgconfig/playos.pc`; `raylib_version`/`sdl3_version`/
  `cglm_version` from the corresponding SDK framework `.pc` files; `mesa_version` from
  `output/<target>/build/mesa3d-*`; `frameworks` from present `sdk/frameworks/*`;
  `templates` from staged `templates/`.
- `source_commits`: `versions.lock` pins (buildroot/spec/platform_api/runtime/init/
  compositor/shell/samples/reference_devices/cloud/raylib), `PLAYOS_TOOLS_COMMIT`, and
  refdistro `git rev-parse HEAD` (or `--refdistro-commit`); all validated 40-hex.
- No `PLAYOS_BUILD_DATE`/timestamps; `checksums.sha256` sorted bundle-relative inventory
  (every file except itself); `inventory` counts/total match that inventory.

### CLI/doctor integration

- `playos_cli/sdk_manifest.py`: schema load/validate (bundled
  `schemas/sdk-manifest-v1.json` with pinned SHA-256), locate manifest at
  `$PLAYOS_SDK/sdk-manifest.json` or `$PLAYOS_SDK/../sdk-manifest.json`, cross-check
  against SDK files/values, optional checksum verification.
- `sdk_info.collect_sdk_info`: add `manifest`, `manifest_path`, `manifest_valid`,
  `manifest_errors`; human output prints version/channel/API/commits summary.
- `doctor`: `sdk_manifest` check (absent informational non-required; present required
  schema/metrics/templates/frameworks checks); `--verify-checksums` option for
  `checksums.sha256`; existing checks keep working on workspace SDKs.
- `smoke.sh`: samples fallback `$SDK/../samples` before `$SDK/../../playos-samples`.

### Release/dev-release integration

- `versions.lock` + `verify-versions.sh` + `compute-pins` carry `PLAYOS_TOOLS_COMMIT`.
- `release.yml`: checkout tools at pin; build bundle after production image (before
  `sha256sum *`); update release notes bullet + artifact paths (`output/release/*`
  unchanged); keep `sdk-headers.tar.gz` step. Dry-run uploads artifact only.
- `dev-release.yml` `ally-dev`: checkout tools at pin; build dev bundle; upload
  `ally-dev-sdk` workflow artifact (not `dev-latest` assets). `intel-dev`/`ally-prod`/dev
  `release` aggregate job untouched.
- `playos-memorymap/RECIPES/12-tag-driven-release.md` documents the new non-essential SDK
  bundle asset and verification command.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Add `scripts/export-sdk-bundle.sh` (staging, sanitizer, manifest/checksums, deterministic archive, extraction verification); `export-sdk.sh` source-root fallback + `.build` cleanup; `versions.lock` + `verify-versions.sh` + `compute-pins` `PLAYOS_TOOLS_COMMIT`; `release.yml`/`dev-release.yml` tools checkout + bundle publish/artifact; release notes/docs; no runtime/image changes. |
| `playos-tools` | `playos_cli/sdk_manifest.py` + bundled `sdk-manifest-v1.json` schema/pin, `sdk_info`/`doctor`/`cli` manifest support + `--verify-checksums`, `smoke.sh` samples fallback, `docs/quickstart.md` + README/AGENTS/copilot/docs/sdk updates, tests (`test_playos_bundle.py`), checker/CI extensions; bundle compatibility with S91/S93. |
| `playos-spec` | Add `schemas/sdk-manifest-v1.json`; close-out Result and any docs/contract notes (e.g. SDK distribution matrix pointer). |
| `playos-memorymap` | Recipe 12 update for the SDK bundle asset; close-out SDK feature page/STATUS/pins only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S92-T1 | Define/lock `sdk-manifest-v1` schema (`playos-spec/schemas/sdk-manifest-v1.json`), manifest field derivation (build-info/versions.lock/Mesa/framework pcs/source commits), bundle layout/sanitization/determinism contract, `PLAYOS_TOOLS_COMMIT` pin + export-sdk source-root fallback | `playos-spec`, `playos-refdistro` | done |
| S92-T2 | Implement `export-sdk-bundle.sh` (pinned tools staging, export-sdk run, sysroot/wrapper/ldscript sanitizer, licenses/notices, canonical manifest + checksums, deterministic tar.xz + `.sha256`, extraction verification, `--skip-verify`/`--keep-stage`) and validate locally | `playos-refdistro` | done |
| S92-T3 | Extend S91 CLI (`sdk_manifest.py`, bundled schema/pin, `sdk info` manifest fields, `doctor` manifest/checksum checks, `smoke.sh` samples fallback); add fixture-bundle/extraction tests; update checker/CI (`sdk-verify.yml`, tokens, required files) | `playos-tools` | done |
| S92-T4 | Integrate release/dev-release workflows + `PLAYOS_TOOLS_COMMIT`/pins + release notes/docs (`docs/quickstart.md`, compatibility matrix, Recipe 12); close-out Result/status/roadmap/STATUS/feature-page/pins | `playos-refdistro`, `playos-tools`, `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. A fresh extraction of `playos-sdk-<version>-linux-x86_64.tar.xz` to an unrelated temp
   directory with `PLAYOS_SDK=<bundle>/sdk`, `PATH` including host prerequisites and a temp
   `HOME` (no workspace env vars/sibling repos) passes `playos doctor` (manifest valid),
   `playos sdk info --json` (manifest fields), `playos templates list`, `playos new`,
   `playos validate`, `playos build` for a device and a desktop CMake template,
   `sdk/scripts/validate-templates.sh`, and `sdk/scripts/smoke.sh` (samples from
   `$SDK/../samples`); `sdl3-game` desktop remains unsupported by design; emulator run is
   documented/parked.
2. Archive layout is exactly `playos-sdk-<version>-linux-x86_64/{sdk,templates,docs,
   samples,sdk-manifest.json,checksums.sha256}`; manifest is schema-valid with accurate
   sdk/image/channel/API/libplayos/platform/kernel/Mesa/raylib/SDL3/cglm/frameworks/
   templates/source_commits/inventory fields and canonical JSON; `checksums.sha256`
   verifies every file; dual-build produces byte-identical archive within the documented
   tar/xz scope; no absolute host paths, usernames, secrets, build caches, `.build` dirs
   or absolute symlinks remain (scan + post-extraction compile/LTO proof).
3. `playos sdk info --json` reports manifest fields (null-safely for workspace exports);
   `playos doctor` detects missing/corrupt/incompatible manifests, mismatched
   API/libplayos/templates/frameworks/inventory, missing SDK files and (with
   `--verify-checksums`) checksum mismatches/missing/extra files, with actionable
   messages; existing S91/S93 tests remain green.
4. `release.yml` includes pinned-tools checkout + bundle build + `.sha256` in
   `output/release` (captured by `SHA256SUMS.txt`) and publishes it alongside unchanged
   existing assets; `dev-release.yml` builds the dev bundle artifact without altering
   `dev-latest` fixed assets; workflow evidence recorded (dry-run or release run/checklist).
5. Documentation includes standalone download/extract/quickstart (`docs/quickstart.md`),
   manifest/distribution notes and the SDK↔image/API/framework compatibility matrix; no
   supported SDK workflow requires a PlayOS workspace checkout.
6. Result records archive name/sha256, manifest values, sanitizer/path-scan output,
   extraction verification commands/output, CI/run evidence and any parked
   emulator/platform checks.

---

## Test Strategy

- **Host/script tests:** `sdk-manifest-v1` schema fixtures (valid/invalid/missing/incompatible),
  bundled-schema SHA pin + sibling equality, path/secret scan fixture, deterministic
  archive dual-build (same temp environment), staging mode normalization, extraction to
  temp with clean env; CLI `sdk info`/`doctor`/`--verify-checksums` fixtures (fake bundle
  tree with manifest/checksums); `export-sdk.sh` source-root fallback and `.build` cleanup.
- **Bundle smoke:** extracted bundle without repository checkout builds/validates all
  four templates (device; desktop for CMake templates) and the three smoke samples
  (`sdk-reference`, `gl-wsi-demo`, `vulkan-wsi-demo`), runs `validate-templates.sh` and
  `smoke.sh`; LTO plugin and provider compile/link proven post-sanitization; emulator
  check recorded if image available (parked otherwise).
- **CI/release:** workflow YAML/syntax parse; release dry-run/dispatch evidence or
  documented release checklist; artifact upload/checksum verification; no tag/release
  publication during validation unless explicitly authorized; `sdk-verify` lightweight
  unit/fixture checks run on push (no exported SDK).
- **QEMU/device:** none beyond existing emulator/device smoke workflows; no runtime
  changes.

---

## Risks

| Risk | Mitigation |
|---|---|
| Toolchain/sysroot leaks host paths, secrets or huge caches | Sanitizer/prune/strip rules above; zero-match path/secret scan; post-extraction compile/LTO/template proof; `desktop/.build` excluded |
| CI lacks playos-tools/source roots | `PLAYOS_TOOLS_COMMIT` pin + required check + compute-pins + pinned checkout/`--tools-dir`; `export-sdk.sh` sibling-or-`src/` source fallback |
| Manifest lies or is non-deterministic | Derive from build-info/versions.lock/build dirs/SDK pcs, fail on missing/mismatch; omit build date/timestamps; schema pin + tests |
| Layout/CLI/docs mismatch in bundle | Single canonical root manifest + templates/docs/samples relative layout; `sdk info`/doctor locate manifest; extraction test from unrelated dir with clean env |
| Non-deterministic archive/checksum | Locked GNU tar/xz flags, normalized modes/owner/mtime, sorted files, dual-build test; documented xz scope |
| Broken relocation after sanitization | Extract-to-temp verify compiles/LTO/templates/smoke; keep pruned sysroot compiler-needed only; wrapper rebuild/neutralize verified |
| Release workflow changes break existing artifacts | Additive pinned-tools checkout + bundle step before `sha256sum *`; preserve asset names/signing/dry-run semantics; dev-latest untouched |
| Heavy CI runtime | Bundle built once in release/ally-dev jobs; compression `-T1 -6`; no heavy bundle job in push CI; full smoke verification runs in release/script, optional `--skip-verify` for limited hosts |
| License/notice gaps | Required raylib/cglm/SDL3 license sources checked; THIRD_PARTY_NOTICES lists bundled closure |

---

## Result

**Closed:** 2026-12-26 — reproducible standalone SDK bundle export/sanitization, the
`sdk-manifest-v1` contract and CLI/doctor validation, release/dev-release integration and
documentation implemented. No OS/runtime behavior changes.

### Changes

- **`playos-spec` (this change set)**
  - `schemas/sdk-manifest-v1.json`: locked manifest schema (schema_version 1,
    sdk_version == image_version, image_channel dev/prod, API/libplayos/platform/arch,
    kernel/Mesa/raylib/SDL3/cglm versions, frameworks, templates, 13 full-SHA
    `source_commits`, `inventory{file_count,total_bytes,checksums_file}`, strict
    additionalProperties false); roadmap Lane M S92/M3 done; sprint Result/status.
- **`playos-tools` `4594486` + `c8373b0`**
  - `sdk/py/playos_cli/sdk_manifest.py` + bundled `schemas/sdk-manifest-v1.json`
    (SHA-256 pin `49862bcd…`, sibling equality test): schema validation, manifest lookup
    (`$PLAYOS_SDK/sdk-manifest.json` then `$PLAYOS_SDK/../sdk-manifest.json`),
    cross-checks (API/libplayos/frameworks/templates/file counts/checksums file),
    `checksums.sha256` parser/verifier, regular-file inventory helper.
  - `sdk_info.collect_sdk_info` adds `manifest`, `manifest_path`, `manifest_valid`,
    `manifest_errors`, `manifest_searched`; `doctor` adds `sdk_manifest` (absent →
    informational non-required; present → schema/cross-check required) and
    `sdk_manifest_checksums` behind `playos doctor --verify-checksums`; human output
    updated. `sdk/bin/playos` sets `sys.dont_write_bytecode = True` so running the CLI never
    dirties the bundle inventory/checksums.
  - `sdk/scripts/smoke.sh` samples fallback `PLAYOS_SAMPLES_DIR` → `$SDK/../samples` →
    `$SDK/../../playos-samples`.
  - `docs/quickstart.md` + `docs/THIRD_PARTY_NOTICES.md` added; README/AGENTS/
    copilot-instructions/docs/sdk.md updated (standalone bundle section, compatibility row,
    troubleshooting, planned now S94–S95); `tools/check-sdk-docs.sh` extended (required
    module/schema/test/quickstart/notices, coverage tokens, workflow tokens; 294 local
    checks); `.github/workflows/sdk-verify.yml` adds a bundle-manifest fixture CLI smoke.
  - `sdk/tests/test_playos_bundle.py`: 10 new tests (71 total) covering schema pin/fields,
    lookup/absent/corrupt manifest, `sdk info` manifest fields, doctor valid/missing/
    corrupt/mismatch (API/libplayos/templates/frameworks/inventory), checksum
    mismatch/missing/extra/malformed, CLI JSON/exit codes.
- **`playos-refdistro` `28b8fec`**
  - `scripts/export-sdk-bundle.sh` (new): options `--target/--out/--version/--tools-dir/
    --samples-dir/--refdistro-commit/--work-dir/--skip-verify/--keep-stage`; validates
    build-info version/channel/kernel (vendored concrete version, matches lock), Mesa build
    dir, lock/refdistro commits and license sources; stages pinned tools scaffolding,
    templates, docs (incl. licenses + notices), smoke samples; runs `export-sdk.sh` into a
    temporary stage; sanitizes (prunes/strips sysroot, removes `.build`/pycache, strips
    debug from 208 ELF/archives, rewrites/neutralizes 201 files incl. 70 binaries, zero
    host-path/secret scan hits, no absolute symlinks); writes canonical root
    `sdk-manifest.json` (inventory fixed point) + sorted `checksums.sha256`; normalizes
    modes; deterministic GNU tar (`--format=gnu --sort=name --mtime=@0 --owner=0 --group=0
    --numeric-owner`) | `xz -T1 -6 --check=crc64`; `.sha256` sidecar; full extraction
    verification in `env -i` (doctor --verify-checksums, sdk info, templates list,
    new/validate, device+desktop builds, validate-templates.sh, smoke.sh).
  - `scripts/export-sdk.sh`: raylib/platform-api source resolution falls back to
    `$REPO_DIR/src/...` (CI `make setup` clones), removes `desktop/.build` after builds.
  - `versions.lock` adds `PLAYOS_TOOLS_COMMIT` (`c8373b0…`); `verify-versions.sh` requires
    it (40-hex); `.github/actions/compute-pins` emits `playos_tools`.
  - `release.yml`: checkout pinned playos-tools into `.playos-tools`, build bundle to
    `output/release` before `SHA256SUMS.txt`, release notes bullet; existing
    `sdk-headers.tar.gz`/`.playosb`/EFI/installer assets unchanged.
    `dev-release.yml` `ally-dev`: pinned tools checkout + dev bundle built to
    `output/release-sdk` and uploaded as `ally-dev-sdk` artifact (only changed first job;
    `dev-latest` fixed assets untouched).
- **`playos-memorymap`**: Recipe 12 update; STATUS/MODULES sdk/pins/next steps.

### Verification

- Host tests: `python3 -m unittest discover -s sdk/tests` **71 OK**; repo-only CI copy
  **71 OK (1 skipped: repo dev-key compat)**. Checker: **294 checks / 0 failures** local;
  **264 / 0** repo-only; workflow YAML parses (PyYAML); GitHub Actions `sdk-verify` run
  `52014243956` **success**.
- Local bundle build (from `output/ally`, `--version 0.3.50`, clean env extraction):
  `playos-sdk-0.3.50-linux-x86_64.tar.xz` (~105 MB), SHA-256
  `278b925aa4dc3fba10271bca221497f2c9a0fc5618899f80d4fbc1918f972dcb`; layout
  `{sdk,templates,docs,samples,sdk-manifest.json,checksums.sha256}`; manifest:
  `schema_version 1`, `sdk_version/image_version 0.3.50`, `image_channel dev`,
  `playos_api_version 1.7`, `libplayos_version 0.7.0`, `kernel_version 7.4`,
  `mesa_version 26.3.2`, `raylib_version 6.0.0`, `sdl3_version 3.4.20`,
  `cglm_version 0.9.7`, `frameworks [raylib,sdl3]`, 4 templates, 13 source commits
  (incl. playos_tools `c8373b0…`, refdistro `28b8fec…`, spec `a776c8f…`),
  inventory 6687 files / 561,459,871 bytes, 6687 checksum lines.
- Sanitizer/path scan: `pruned sysroot; rewrote 202 files (71 binary); stripped 208
  ELF files; path/secret scan clean`; no absolute symlinks/`.build`/`__pycache__`
  or private keys; GNU tar 1.35, xz 5.4.5.
- Extraction verification inside the script (clean `env -i`, temp HOME, no workspace env):
  `doctor --verify-checksums` ok (manifest + 6687 checksums + host tools), `sdk info`
  manifest 0.3.50 (valid), `templates list`, `new/validate`, `build --profile device`
  (musl) and `--profile desktop` (glibc), `validate-templates.sh` 8/8 variants,
  `smoke.sh` ok (samples discovered from `$SDK/../samples`).
- Determinism dual-build: two clean builds from separate work directories produced
  byte-identical archives (`cmp` identical), SHA-256
  `278b925aa4dc3fba10271bca221497f2c9a0fc5618899f80d4fbc1918f972dcb` (105 MB).
  Static `.a` archives are not passed through `strip` (it rewrites member timestamps
  nondeterministically); they are scrubbed in place by the path sanitizer instead.
- `playos-tools` docs/CLI tests, `sprint check-sprints.sh` (130 docs) and `mdbook build`
  pass; `playos-memorymap/tools/check-map.sh` retains only its pre-existing token-budget
  failures (`STATUS.md`, `08-gotchas.md`).

### Parked

- Emulator runs still need a separately provided `playos-refdistro` checkout/emulator image
  (`PLAYOS_REFDISTRO`); the emulator image is not in the bundle.
- Release/dev-release workflows were syntax-validated and script-tested locally on
  `output/ally`; the real production `release.yml`/`dev-release.yml` runs (including
  `output/ally-production` bundle and GitHub artifact publication) remain CI/manual
  evidence (dry-run dispatch recommended before a tag).
- Determinism scope is same inputs + GNU tar 1.35 / xz 5.4.5; cross-host byte identity is
  documented as tool-version dependent.
- Device deploy (S94), on-device `.gpk` store client (future) and deep quickstart/cookbook
  content (S95) remain out of scope; `sdl3-game` desktop remains unsupported by design.
