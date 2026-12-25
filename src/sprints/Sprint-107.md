# Sprint 107 — Taisei SDK Build and PlayOS Game Bundle

**Goal:** Deliver a reproducible, SDK-only cross-build of upstream Taisei Project (pinned 1.4.x) as a
self-contained PlayOS game bundle under `/data/games/org.taisei-project.taisei/`, using the Phase-1 SDL3
framework and Meson support — with no Buildroot, image or distribution change.

**Primary outcome:** `playos-tools/ports/taisei/build.sh` fetches the pinned upstream source, applies committed
patches, cross-builds with the SDK for musl (`gl33` renderer, relocatable install, packaged assets) and emits an
`org.taisei-project.taisei/` game directory containing `manifest.json`, the `bin/game` wrapper, the binary and
assets; `readelf` confirms it links only allowed image/SDK libraries; the bundle installs and launches on the
Ally via existing dev tooling, reaches the title/menu first frame at 1080p under the init sandbox, creates its
storage under `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`, and the shell library lists it.

**Status:** 🟡 Specified (2026-12-25) — implementation not started.

**Sequencing:** Phase 2 of Lane O (porting work), first sprint. Requires S104–S106 (image SDL3 runtime, SDK
`frameworks/sdl3` + Meson cross build, bridge available for tail work). Gates [S108](Sprint-108.md) (input,
lifecycle, fullscreen, verification and playbook). Touches `playos-tools` (`ports/taisei/`, docs) and close-out
`playos-spec` + `playos-memorymap`; **no `playos-refdistro` image/Buildroot change** (the port lives entirely in
`/data`). Independent of Lanes B/C/D/M/N and of S97–S100; runtime verification needs the S104 dev image identity.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-tools/AGENTS.md`, `playos-tools/docs/{sdk,graphics}.md`, the S105 Meson
support and `sdk/frameworks/sdl3` layout, `playos-tools/templates/sdl3-game/`,
`playos-tools/sdk/scripts/{build-device,build-emulator,smoke,validate-templates}.sh`,
[`Sprint-104.md`](Sprint-104.md), [`Sprint-105.md`](Sprint-105.md), [`Sprint-106.md`](Sprint-106.md),
`playos-spec/src/game-window-contract.md`,
`playos-spec/schemas/game-manifest-v1.json`, `playos-spec/src/sprints/Sprint-53.md` (third-party/sample
packaging precedent), [ADR-0024](../adr/ADR-0024-sdl3-framework.md), and `playos-memorymap/STATUS.md` +
`RECIPES/` for deploy/run tooling.

### State of the world (condensed — still authoritative)

- **After S104:** all five images carry shared `libSDL3.so.0` + FreeType/libpng/libwebp/zstd/opus/opusfile/
  libunibreak; Ally dev image identity containing the framework is recorded in the S104 Result (Phase 2 runtime
  validation must run on it; the image currently on the Ally before S104 does not have SDL3).
- **After S105:** `sdk/frameworks/sdl3/{include,lib,pkgconfig}` exports SDL3 3.4.20 + the dependency closure +
  header-only cglm with SDK-relative pkg-config; `sdk/meson/` + Meson-aware `build-device.sh`/`build-emulator.sh`
  cross-build Meson projects with isolated `PKG_CONFIG_*`; `templates/sdl3-game` is a minimal Meson SDL3 starter.
  Host requirements: Meson ≥ 1.10 (host `/usr/bin/meson` 1.3.2 is too old — use pipx/venv or
  `playos-refdistro/output/<target>/host/bin/meson` 1.12.1), matching `wayland-scanner` 1.24.0 (Buildroot host
  or built), python3 + `backports.zstd` for Python < 3.14 (host is 3.12), ninja, cmake, pkg-config, gettext.
- **After S106:** `libplayos_sdl.a` + header + `playos-sdl.pc` are exported (the bridge is optional; S107 only
  needs it available for S108); the starter demonstrates the contract (input/lifecycle/fullscreen/storage).
- **Taisei facts (upstream `taisei-project/taisei`, latest release v1.4.6):** C11, Meson ≥ 1.10, SDL3 ≥ 3.2
  (image/SDK is 3.4.20), renderers `gl33` (default), `gles30` (needs glslang + SPIRV-Cross), `sdlgpu` (Vulkan),
  `null`; runtime deps FreeType2, libpng (optional, PNG via SDL fallback otherwise), libwebp(libwebpdecoder),
  libzstd, opusfile (+opus), libunibreak, zlib, cglm ≥ 0.7.8, optional libcrypto; audio via SDL3; storage envs
  `TAISEI_STORAGE_PATH`, `TAISEI_CACHE_PATH`, `TAISEI_RES_PATH`; options `install_relocatable`, `package_data`,
  `r_gl33/r_gles30/r_sdlgpu/r_default`, `developer`, `docs`, `wrap-mode`; meson defaults all wraps to
  `default_library=static` with LTO/strip; submodules `external/{gamecontrollerdb,koishi,basis_universal,openlibm}`;
  wraps for `sdl3` (Taisei fork `taisei-3.4.12`), `cglm`, `freetype`, `libpng`, `libunibreak`, `libwebp`,
  `libzstd`, `ogg`, `opus`, `opusfile`, `zlib`, `glslang`, `SPIRV-Cross`, `SPIRV-Headers`, `SPIRV-Tools`,
  `shaderc`, `taint`, `mimalloc`. Subproject `glad` is committed in-tree. License: MIT code; soundtrack and
  portraits CC-BY 4.0; photos PD/CC0 (see upstream `COPYING.txt`). Linux x86_64 release tarball ~201 MB xz;
  installed assets ~300 MB.
- **Game contract (see `game-window-contract.md`):** init runs `/data/games/<id>/<executable>` with **no
  arguments**, cwd = game dir, env `PLAYOS_GAME_ID`, `PLAYOS_PROFILE_ID`, `PLAYOS_INSTALL_PATH`,
  `PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH`, `PLAYOS_LIFECYCLE_FD`, `WAYLAND_DISPLAY=playos-0`,
  `XDG_RUNTIME_DIR=/run/playos`, `PLAYOS_LAUNCH_TOKEN`, `PLAYOS_METRICS` on dev images; no `HOME`. Landlock
  allowlist: game dir RO (READ_FILE|READ_DIR|EXECUTE), saves/cache RW listable, `/tmp`, `/run/playos`, `/lib` +
  `/usr/lib` READ|EXEC, `/dev/snd` RW, `/dev/input` RO, `/dev/dri` RW, `/dev` enumerable, `/dev/shm` RW,
  `/sys` RO, `/etc` RO, `/usr/share/{alsa,glvnd,vulkan/icd.d}` RO. `/proc` and `/run/udev` are denied.
- **Manifest (`schemas/game-manifest-v1.json`):** required `id` (reverse-DNS, must equal dir name), `name`,
  `version`, `executable` (relative), `api_version` (1), `architecture` (`x86_64`); optional `graphics`,
  `controllers`, `network`, `description`, `icon`. Shell library validates id == dirname, api_version ≤
  `PLAYOS_API_VERSION`, architecture match; `init` checks executable is `X_OK` under the game dir.
- **Existing deploy/run tooling:** devd/`playos-dev` (CLI/MCP) + SSH/scp on dev images; shell library scans
  `/data/games/*/manifest.json`; `playos-devd` can list/launch games, capture logs/screenshots, inject input,
  run suites; `scripts/emulator-run.sh --game-dir DIR --game-id ID` runs without image seeding.
- **No distribution change allowed:** no Buildroot package, defconfig, `versions.lock` component pin, or image
  change is part of this sprint; the game bundle is copied to `/data/games/…` (survives A/B updates).

### Gotchas that will cost hours

- **Do not vendor upstream assets or generated binaries in PlayOS repos.** `ports/taisei/` stores pinned fetch
  metadata + patches + packaging only (`VERSION.lock` with commit/tarball sha256 + submodule commits + wrap
  hashes, `patches/`, `build.sh`, `manifest.json`, wrapper source, icon/README); the build fetches upstream into
  a cache dir and produces the bundle outside the repo (ignored build dir). Keep the upstream license/attribution
  in the bundle.
- **Meson wrap vs SDK dependency:** Taisei's `sdl3.wrap` would fetch its own SDL3 fork if the system dependency is
  not found. With `sdk/frameworks/sdl3` on pkg-config it must resolve `sdl3 >= 3.2.0` to the SDK's 3.4.20 —
  assert in the configure log and `readelf -d` that there is one `libSDL3.so.0`, linked from the image. Other
  deps: use SDK pkg-config where exported (freetype2, libpng, libwebp, libzstd, opus, opusfile, libunibreak,
  zlib if exported) and pinned static wraps only for what the SDK does not export (e.g. ogg/vorbis if pulled,
  glad, koishi, basis_universal, openlibm, gamecontrollerdb). Use `--wrap-mode` deliberately; never silently pull
  host libraries or a second SDL3.
- **Host build prerequisites:** newer Meson (`/usr/bin/meson` 1.3.2 fails the `>=1.10` requirement); python
  `backports.zstd` for the asset packer under Python < 3.14; matching `wayland-scanner` (host 1.22 may not parse
  wayland-protocols 1.50; use `playos-refdistro/output/ally/host/bin/wayland-scanner` 1.24.0 or build wayland
  1.24); gettext tools. Make `build.sh` check versions and fail with precise messages rather than mid-build.
- **Python asset packing:** `package_data` uses zstd via Python; if `backports.zstd` is missing the build fails
  late. Verify early (`python3 -c 'import backports.zstd'` or Python ≥ 3.14). Record the exact host versions in
  `VERSION.lock`/Result.
- **Relocatable install and resource lookup:** `-Dinstall_relocatable=enabled --prefix=<stage>` puts the binary
  and `share/taisei` resources under one dir with no hardcoded absolute paths; SDL's `SDL_GetBasePath` reads
  `/proc/self/exe` and Landlock denies `/proc` — set `TAISEI_RES_PATH` in the wrapper to the installed resource
  dir (and verify no `/proc` read is required; `TAISEI_STORAGE_PATH`/`TAISEI_CACHE_PATH` for per-profile data).
- **Wrapper must `exec`:** `bin/game` is a tiny static musl C binary built with the SDK toolchain; it sets
  `TAISEI_STORAGE_PATH=$PLAYOS_SAVE_PATH`, `TAISEI_CACHE_PATH=$PLAYOS_CACHE_PATH`, `TAISEI_RES_PATH=<game
  dir>/<resource dir>`, `TAISEI_RENDERER=gl33` (or `--renderer gl33`), optional `SDL_*` hints, then `exec`s the
  real binary so init sees one PID (signals/lifecycle/exit status). Do not fork/wait; no shell in production
  images.
- **No args from init:** don't rely on CLI args for disc/paths; the wrapper/executable discovers its own dir via
  `PLAYOS_INSTALL_PATH`/cwd/env.
- **Storage layout:** `TAISEI_STORAGE_PATH` holds settings, replays, screenshots and logs; `PLAYOS_SAVE_PATH`
  is per-profile and created by init (`/data/profiles/<profile>/saves/<game-id>`); `PLAYOS_CACHE_PATH` is cache.
  Don't write into the read-only game dir or global `/data`; test two profiles in S108.
- **Landlock discovery:** `/proc` denied (`SYSTEM` info/sysinfo file reads fail non-fatally); `/run/udev` denied
  (SDL built `LIBUDEV=OFF`); `/dev` rule is enum-only (test `/dev/null` opens); `/usr/share/fonts` is **not**
  allowed (Taisei bundles its own fonts in resources; don't rely on system fonts); Vulkan ICD is allowed but
  unused for `gl33`.
- **Renderer selection:** build `gl33` only (`-Dr_gl33=enabled -Dr_gles30=disabled -Dr_sdlgpu=disabled
  -Dr_default=gl33`), avoiding glslang/SPIRV-Cross/Vulkan. `gl33` uses SDL3 Wayland + EGL desktop GL (Mesa
  radeonsi, GL 4.6 verified). Do not ship the `null` renderer or `developer` mode.
- **Startup/first frame:** `package_data`, preload and shader work can delay the first frame; compositor has no
  game-start timeout but the shell waits for `GameSurfaceReady`. Record boot-to-first-frame; use
  `TAISEI_NOPRELOAD`/env tuning if start is slow, and keep the window/first frame early.
- **Manifest pitfalls:** id must equal the directory name (`org.taisei-project.taisei`); `api_version: 1`;
  `architecture: x86_64`; `executable: bin/game`; `icon` path exists under the game dir; shell skips the game
  silently-ish (logs a warning) on any mismatch — validate with `python3 -c`/schema before deploying.
- **Binary/NEEDED check:** the Taisei binary and wrapper must be musl (`ld-musl-x86_64.so.1`) and NEEDED must
  only contain allowed libs (libc/musl, libm, libpthread/dl if any, libSDL3 + exported deps, libplayos if the
  bridge is linked, system wayland/EGL/GL/GLES/ALSA/xkbcommon/zlib as applicable). No glibc, no host paths.
- **Build reproducibility/network:** first build fetches upstream + wraps + submodules; cache them
  (`ports/taisei/cache/` or XDG cache, documented) so rebuilds are offline-capable; pin tarball sha256, commit,
  submodule commits and wrap hashes; record two clean builds' file lists/NEEDED set.
- **Ally dev image:** S104's dev image (with SDL3 libs) must be installed on the Ally before runtime steps;
  check `STATUS.md`/S104 Result for the image identity. Do not modify the image to make the game run.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 107 — Taisei SDK Build and PlayOS Game Bundle.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-107.md — the complete,
agent-ready spec. Also read ADR-0024, Sprint-104/105/106.md, game-window-contract.md,
schemas/game-manifest-v1.json, playos-tools/docs/{sdk,graphics}.md, the S105 Meson/SDK scripts,
playos-tools/templates/sdl3-game/, and playos-tools/AGENTS.md.

WORK ISOLATED: implement in playos-tools (new ports/taisei/ recipe + docs) only. Every other
repository is read-only reference. Close-out S107-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: playos-tools/ports/taisei/ with pinned upstream metadata + patches + build.sh + bundle
packaging (manifest, static-musl bin/game wrapper, icon, README, license/attribution) producing
org.taisei-project.taisei/ via the PlayOS SDK (SDL3 framework + Meson cross build, gl33, relocatable,
package_data); static validation (musl ABI, NEEDED allowlist, manifest schema, no host paths); deploy
to /data/games on the S104 Ally dev image via existing tooling; first-frame/title-screen + audio +
storage evidence under the init sandbox. No Buildroot/defconfig/versions.lock/distribution change.
Input/lifecycle/fullscreen gates and the playbook are S108.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
confirm the S104 Ally dev image identity and S105/S106 SDK outputs, check host Meson/wayland-scanner/Python
prerequisites, then implement S107-T1..T5. Commit per task.
```

---

## Decisions locked

1. **No distribution/image/SDK runtime change:** the game is a `/data/games/<id>` bundle built with the SDK;
   missing deps are either in the S104/S105 SDK framework or statically linked from Taisei's pinned wraps. No
   Buildroot package/defconfig, no `versions.lock` component change, no image rebuild.
2. **Upstream not vendored:** `playos-tools/ports/taisei/` contains `VERSION.lock` (upstream tag/commit + source
   sha256 + submodule commits + wrap hashes), `patches/`, `build.sh`, `manifest.json`, wrapper source, icon and
   README. Builds fetch upstream into a cache; generated/binary/assets outputs stay out of git.
3. **Renderer:** `gl33` only (OpenGL 3.3 core via SDL3 Wayland+EGL). `gles30`/`sdlgpu` disabled; `developer=false`,
   `docs=disabled`, `install_relocatable=enabled`, `package_data=enabled`; `gl33` is the default and only shipped
   renderer.
4. **Dependency policy:** SDL3 + dependencies from the SDK framework (`pkg-config`), not Taisei's `sdl3.wrap`;
   remaining Taisei wraps/submodules pinned and static; no host libraries, no second SDL3, no glslang/
   SPIRV-Cross/Vulkan.
5. **Game identity and layout:** id/dir `org.taisei-project.taisei`; manifest per `game-manifest-v1.json` (name
   "Taisei Project", upstream version, `bin/game`, `api_version: 1`, `architecture: x86_64`, `graphics: "gl33"`,
   `controllers: true`, `network: false`, description, icon `assets/icon.png`).
6. **`bin/game` wrapper:** tiny static-musl C binary built with the SDK toolchain; sets
   `TAISEI_STORAGE_PATH=$PLAYOS_SAVE_PATH`, `TAISEI_CACHE_PATH=$PLAYOS_CACHE_PATH`,
   `TAISEI_RES_PATH` to the installed resource dir, `TAISEI_RENDERER=gl33` (and any needed SDL hints); `exec`s
   the Taisei binary (same PID). Init passes no arguments; cwd is the game dir.
7. **Reproducibility/evidence:** pinned upstream + wrap hashes; `-Dbuildtype=release -Dstrip=true`; relocatable;
   two clean builds compared on file list and NEEDED set; build prerequisites (Meson ≥ 1.10, `wayland-scanner`
   1.24, Python + `backports.zstd` or ≥ 3.14) checked by the script and recorded.
8. **S107 scope stops at a launched title/menu first frame + storage/audio sanity:** controller input, lifecycle
   semantics, fullscreen polish, per-profile isolation verification and the porting playbook are S108.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | New `ports/taisei/` recipe (VERSION.lock, patches, `build.sh`, manifest/wrapper/icon/README, attribution) + docs pointer; no SDK runtime change beyond bugfixes if required |
| `playos-spec` | Sprint Result; roadmap/SUMMARY status |
| `playos-memorymap` | Recipe/gotcha entry, STATUS; record no distribution pin changes |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S107-T1 | Pin upstream Taisei (release/commit + tarball sha256 + submodule commits + wrap hashes) and scaffold `ports/taisei/` (fetch/build script skeleton, manifest, wrapper source, icon/README, attribution, patches dir) | `playos-tools` | not started |
| S107-T2 | Implement the SDK-only Meson cross build (gl33 only, SDL3/deps from SDK framework, remaining wraps pinned/static, relocatable + package_data, musl) with host-prerequisite checks; document flags and cache/offline behavior | `playos-tools` | not started |
| S107-T3 | Implement the static-musl `bin/game` wrapper and bundle assembler producing `org.taisei-project.taisei/` (env mapping, exec, manifest, icon, README, license/attribution) | `playos-tools` | not started |
| S107-T4 | Static bundle validation: manifest schema/fields, musl interpreter, NEEDED allowlist, no host paths, permissions, size, two-build comparison; record results | `playos-tools` | not started |
| S107-T5 | Deploy to the Ally dev image via existing dev tooling to `/data/games/org.taisei-project.taisei`; verify shell library listing and launch under the init sandbox: first frame/title/menu at 1080p with gl33, audio opens, storage under `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`, no writes outside sandbox; capture screenshot/logs and record startup/perf and parked items | `playos-tools` | not started |
| S107-T6 | Close-out: Result, pins (upstream/submodules/wraps/tool versions), roadmap/SUMMARY/memorymap updates; note no distribution changes | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. A clean build via `playos-tools/ports/taisei/build.sh` with `PLAYOS_SDK` (and the documented host tool
   versions) fetches the pinned upstream, applies committed patches, and emits
   `org.taisei-project.taisei/{manifest.json,bin/game,<taisei binary>,<resources>,assets/icon.png,…}`; no
   Buildroot/defconfig/image/`versions.lock` change is required or made.
2. Build log/evidence shows the SDK musl toolchain, the SDK `sdl3` framework dependency (not a second SDL3),
   `gl33` as the only/default renderer, relocatable install and packaged assets; a rebuild from cache is
   repeatable and its file list/NEEDED set matches.
3. `bin/game` and the Taisei binary are musl (`ld-musl-x86_64.so.1`); NEEDED contains only allowed image/SDK
   libraries; no host paths/glibc; manifest validates against the schema; the wrapper `exec`s the game.
4. On the S104 Ally dev image under the init sandbox, `/data/games/org.taisei-project.taisei` is listed by the
   shell library; launching reaches the title/menu first frame at 1080p with `gl33` (`GameSurfaceReady`/
   `GAME_FOREGROUND` log lines), audio output opens, `TAISEI_STORAGE_PATH`/`TAISEI_CACHE_PATH` are created per
   profile, no Landlock/seccomp denial errors occur, and the game can be stopped by init without corrupting
   storage. Screenshot/log paths recorded.
5. Remaining input/lifecycle/fullscreen work is listed explicitly for S108; emulator/QEMU smoke result (or
   limitation) recorded.
6. Result filled; upstream/submodule/wrap pins recorded; memorymap recipe/gotchas/STATUS updated.

---

## Test Strategy

- **Host:** static bundle checks (manifest schema/fields, `file`/`readelf` musl + NEEDED allowlist, no absolute
  host paths in strings/symlinks, permissions, size); build-script prerequisite checks; two-build comparison.
- **SDK build matrix (layer 1/2 equivalent):** device build of Taisei through the SDK; `smoke.sh` unaffected.
- **Emulator/QEMU:** optional smoke if the emulator image (S104) runs Taisei via `emulator-run.sh --game-dir`;
  software GL is slow — record result or intended limitation, do not gate on FPS.
- **On device (ROG Ally):** S104 dev image, deploy via existing devd/SSH tooling, launch from shell library,
  first-frame/title screenshot + logs + storage checks; no input/lifecycle claims beyond launch/stop.
- **Not claimed:** controller input, pause/background/suspend semantics, per-profile isolation across two
  profiles, gameplay session, porting playbook — S108.

---

## Risks

| Risk | Mitigation |
|---|---|
| Upstream build needs newer Meson / `backports.zstd` / matching `wayland-scanner` | Script checks host prerequisites up front with clear errors; document exact versions/install paths; record in Result |
| Taisei's wrap pulls its own SDL3/other deps instead of SDK framework | Verify Meson dependency resolution (`sdl3` path), use `--wrap-mode`/local wrap controls deliberately, assert single `libSDL3.so.0` and NEEDED allowlist |
| Musl/GCC portability issues vs upstream clang+glibc | Keep local patches small/committed under `ports/taisei/patches/`; record any needed source changes; no distro side effects |
| Python asset packer / large asset tree build time or disk | Cache upstream/wraps/assets; run packaging once; record build time and final size; keep outputs out of git |
| Landlock `/proc`, `/run/udev`, `/dev/null` or font-path access | Set `TAISEI_RES_PATH`/envs in wrapper; disable udev/raw input; test under the sandbox; patch locally or document non-fatal; never edit the allowlist |
| First frame slow or black (preload/shaders/audio init) | Measure boot-to-first-frame; tune preload/env; verify with compositor/init logs and screenshot; keep the window/first frame early |
| Manifest mismatch / shell skips game | Validate against schema and shell rules (id==dir, architecture, api_version, executable X_OK, icon); check shell/devd logs before declaring done |
| S104 dev image not on the Ally / offline | Use the recorded image identity/OTA path; if blocked, record the blocker and park Ally runtime (Phase 2 requires the image) |
| Game appears but audio/storage wrong | Check `TAISEI_STORAGE_PATH`/`CACHE_PATH`/`RES_PATH` mapping, wrapper env, ALSA open logs, per-profile dirs; verify no writes outside allowlist |

---

## Result

**Closed:** _pending_ — fill at close-out with upstream/submodule/wrap pins, host tool versions, build/NEEDED
evidence, bundle file list/size, two-build comparison, Ally screenshot/log/storage evidence and parked items.
