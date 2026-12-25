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
  libunibreak (and their closure: libsharpyuv, libogg, libz); Ally dev image identity containing the framework
  is recorded in the S104 Result (Phase 2 runtime validation must run on it; the image on the Ally before S104
  does not have SDL3; applying the S104 image via `playos-dev update --from-squashfs` is pre-approved).
- **After S105:** `sdk/frameworks/sdl3/{include,lib,pkgconfig}` exports SDL3 3.4.20 + the closure (freetype2,
  libpng16/libpng, libwebp, libsharpyuv, libzstd, opus, opusfile, ogg, libunibreak, zlib) + cglm 0.9.7 headers and
  synthetic `cglm.pc` with SDK-relative pkg-config; `sdk/meson/` + Meson-aware `build-device.sh`/`build-emulator.sh`
  cross-build Meson projects with isolated `PKG_CONFIG_*`; `templates/sdl3-game` is a minimal Meson SDL3 starter.
  Host requirements: **Meson ≥ 1.10** (`/usr/bin/meson` 1.3.2 fails; the Buildroot host-meson 1.12.1 in
  `playos-refdistro/output/<target>/host/bin` only resolves to 1.12.1 when `output/<target>/host/bin` precedes
  `$PATH`, because its shebang is `env python3` — otherwise it loads system 1.3.2); Python ≥ 3.7 for version/
  packaging, **zstd via stdlib `compression.zstd` (Python ≥ 3.14) or `backports.zstd`** (system python3.12 has
  neither); ninja, cmake, pkg-config, gettext, git. `wayland-scanner` is not required by Taisei (SDL3 owns the
  Wayland connection). Buildroot host python3 is 3.15.3 and has stdlib zstd, so
  `PATH=playos-refdistro/output/<target>/host/bin:$PATH` gives meson 1.12.1 + python 3.15 + ninja.
- **After S106:** `libplayos_sdl.a` + header + `playos-sdl.pc` are exported (the bridge is optional; S107 only
  needs it available for S108); the starter demonstrates the contract (input/lifecycle/fullscreen/storage) and
  the S104 image has SDL3 configured with `SDL_VIRTUAL_JOYSTICK=ON` and the classic-Linux-joystick hint.
- **Taisei facts (upstream `taisei-project/taisei`, pinned v1.4.6):** C11, Meson ≥ 1.10, SDL3 ≥ 3.2 (SDK is
  3.4.20); renderers `gl33` (default), `gles30` (needs glslang + SPIRV-Cross), `sdlgpu` (Vulkan), `null`; audio
  backends `sdl` (default) and `null`; required deps `freetype2`, `libpng`/`libpng16` (optional `use_libpng` auto),
  `libwebpdecoder`/`libwebp` (≥0.5), `zlib`, `libzstd` (≥1.4), `cglm` (≥0.7.8), `libunibreak`, **`opusfile`**
  (via `src/audio/stream/meson.build`, required; its pc Requires.private ogg+opus), optional `libcrypto` and
  `gamemode` (auto; set disabled); **no vorbis dependency in v1.4.6** (wrap leftover); subprojects
  `basis_universal` and `koishi` (symlinks into `external/` submodules) and in-tree `glad`. `allocator=auto`
  resolves to **`mimalloc`** on Linux via the pinned `mimalloc` wrap (or `libc`; choose explicitly). Config key
  `fullscreen` defaults to **1** (`src/config.h`; stored in `TAISEI_STORAGE_PATH/config` = `storage/config`;
  there is no `--fullscreen` CLI flag; `--renderer` and `--width/--height` exist; F11 toggles). `TAISEI_RES_PATH`
  is read in `src/vfs/setup_generic.c` and overrides the read-only resource root; `TAISEI_STORAGE_PATH` holds
  `storage/` (config, `log.txt`, `replays/`, `screenshots/`) and `TAISEI_CACHE_PATH` the cache. Options
  `install_relocatable`, `package_data`, `r_gl33/r_gles30/r_sdlgpu/r_default`, `developer`, `docs`, `tests`,
  `use_libcrypto`, `use_libpng`, `gamemode`, `allocator`, `shader_transpiler`. Relocatable install layout
  (`bindir='.'`, data `data`): binary `<prefix>/taisei`, resources `<prefix>/data/{00-taisei.zip,l10n zip,
  gamecontrollerdb.txt}`, license/docs at `<prefix>` root; `package_data` zips use Python's
  `compression.zstd`/`backports.zstd`. Pins: tag v1.4.6 = commit `5bfc9b842fe6d9bb8d1610f76f442ba07c72c4cf`;
  submodules `external/basis_universal` `380ef9389b38ec42506d5728dd05e94ac2f3c301`,
  `external/gamecontrollerdb` `7988b5e84c31616200ee2ffd2347386c6b3165a8`, `external/koishi`
  `f899ac2f96051ffbc6cf9aa250f52832f0dfef9b`; **no `openlibm` submodule at v1.4.6**; wraps pin `sdl3`
  taisei-3.4.12, `cglm` taisei-0.9.6, `freetype` taisei-2.14.3, `libpng` meson-1.6.58, `libunibreak` taisei-6.1,
  `libwebp` meson-1.6.0, `libzstd` meson-1.5.7, `ogg` meson-1.3.6, `opus` taisei-1.6.1, `opusfile` meson-0.12,
  `zlib` meson-1.3.2, `mimalloc` taisei-3.3.2 (plus glslang/SPIRV/taint, unused for gl33). There is **no source
  tarball release asset**; fetch the tag via git (`--recurse-submodules`) or codeload tarballs + submodule tarballs
  with sha256. `scripts/version.py` uses `git describe` and silently falls back to **v1.4.5** when `.git` is
  absent — use a git checkout or write `.VERSION`. Icons: `xdg/icons/taisei-512.png` (also 256/128/…); license:
  MIT code, soundtrack/portraits CC-BY 4.0, photos PD/CC0 (see `COPYING.txt`); Linux release tarball ~201 MB xz,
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
- **Existing deploy/run tooling:** dev images have SSH (Dropbear, root key auth) and `playos-devd`; shell library
  scans `/data/games/*/manifest.json`; `playos-dev --host <ally-ip>` provides `status`, `games list|launch|
  terminate`, `logs game:<id>`, `shot`, `input`, `profile`/`perf`. **There is no `playos-dev` command to install
  a game directory:** use the `rogallydeveloper` skill recipe — `tar -czf` the staged payload, stop the game, stream
  it over SSH into `/data/games/<id>.new`, then atomic-swap `<id>.new` → `<id>` (keep `.old`) and `chmod -R
  a+rX`. The emulator image has no devd/SSH: use `scripts/emulator-run.sh --game-dir DIR --game-id ID` (headless
  default; `--keep` retains logs; no screenshots).
- **No distribution change allowed:** no Buildroot package, defconfig, `versions.lock` component pin, or image
  change is part of this sprint; the game bundle is copied to `/data/games/…` (survives A/B updates).

### Gotchas that will cost hours

- **Do not vendor upstream assets or generated binaries in PlayOS repos.** `ports/taisei/` stores pinned fetch
  metadata + patches + packaging only: `VERSION.lock` (tag v1.4.6 + commit `5bfc9b8…`, the 3 submodule commits
  above, wrap revisions/hashes, host tool versions; no source tarball exists — record codeload/main+tarball
  sha256 if you use tarballs), `patches/`, `build.sh`, `manifest.json`, wrapper source, icon/README, attribution.
  The build fetches upstream into a cache/build dir outside git; keep the upstream `COPYING.txt` in the bundle.
  The current `playos-tools/.gitignore` does not ignore `ports/taisei/{build,cache,out}` — keep those outside
  the repo or add ignore entries; never commit generated outputs/logs.
- **Fetch the git tag, not a bare tarball:** `scripts/version.py` runs `git describe --dirty --match v[0-9]*…`
  and silently falls back to **v1.4.5** when `.git` is absent (`.VERSION` override file exists if tarball
  fetching is chosen). Submodules at v1.4.6 are `external/{basis_universal,gamecontrollerdb,koishi}` (already
  pinned above; there is no openlibm); `subprojects/basis_universal` and `subprojects/koishi` are symlinks into
  them, `subprojects/glad` is in-tree. `git clone --branch v1.4.6 --recurse-submodules --depth 1` (or codeload
  tarballs for tree + each submodule with sha256 + `.VERSION=1.4.6`) gives the right version and build inputs.
- **Meson wrap vs SDK dependency:** Taisei's `sdl3.wrap` points at `taisei-3.4.12`; with `sdk/frameworks/sdl3` on
  pkg-config it must resolve `sdl3 >= 3.2.0` to the SDK's 3.4.20 — assert the configure log
  (`Dependency sdl3 found: YES 3.4.20` / path) and `readelf -d` (one `libSDL3.so.0`, from the image). Required
  deps are `freetype2`, `libpng`/`libpng16`, `libwebpdecoder`/`libwebp` (found as SDK `libwebp`; WebPDecode
  symbols present), `zlib`, `libzstd`, `cglm` (SDK 0.9.7 vs wrap taisei-0.9.6), `libunibreak` and **`opusfile`**
  (via `src/audio/stream/meson.build`); **no vorbis** in v1.4.6. Optional `use_libcrypto`/`gamemode` are auto
  and won't find SDK pcs — pass `-Duse_libcrypto=disabled -Dgamemode=disabled` for determinism. Remaining
  subprojects/wraps are `basis_universal` + `koishi` (submodules), `glad` (in-tree) and — because
  `allocator=auto` resolves to **mimalloc** on Linux — `mimalloc` (`taisei-3.3.2` wrap, static) unless you pass
  `-Dallocator=libc`. Use `--wrap-mode` deliberately (`default` lets SDK pcs win; `nofallback` makes auto
  allocator silently fall back to libc and errors if a required wrap is needed). Never pull host libraries or a
  second SDL3.
- **Host build prerequisites:** Meson ≥ 1.10 is hard-required; `/usr/bin/meson` 1.3.2 fails immediately. The
  Buildroot host-meson 1.12.1 in `playos-refdistro/output/<target>/host/bin` only reports 1.12.1 when
  `output/<target>/host/bin` precedes `$PATH` (its shebang is `env python3`); the same PATH gives Buildroot host
  python3.15.3, which has stdlib `compression.zstd`. A clean invocation is
  `PATH=/home/nikmes/playos/playos-refdistro/output/ally/host/bin:$PATH tools/build...`; otherwise install
  Meson ≥1.10 via `pipx`/venv and `backports.zstd` for system Python 3.12. Also present: ninja, cmake,
  pkg-config, gettext tools, git. `wayland-scanner` is **not** needed by Taisei (SDL owns Wayland); don't make
  it a prerequisite for this port. `build.sh` should check meson/python-zstd/pins up front with clear errors.
- **Python asset packing:** `package_data` imports `compression.zstd` (Python ≥3.14) or `backports.zstd` (older)
  and packs `00-taisei.zip` + the l10n zip into `<prefix>/data`; system Python 3.12 has neither. Verify early
  (`python3 -c 'from compression.zstd import ZstdCompressor'` or `import backports.zstd`), record interpreter
  versions in `VERSION.lock`/Result. If the build fails late here, check which `python3` Meson found in PATH.
- **Relocatable install layout and resource lookup:** `-Dinstall_relocatable=enabled --prefix=<stage>` puts the
  binary at `<stage>/taisei` (`bindir='.'`) and resources at `<stage>/data/` (`00-taisei.zip`, l10n zip,
  `gamecontrollerdb.txt`), with the license/doc at `<stage>` root; it does **not** use `share/taisei`. Taisei's
  default resource root calls `SDL_GetBasePath()` (reads `/proc/self/exe`, denied by Landlock), but
  `TAISEI_RES_PATH` (read in `src/vfs/setup_generic.c`) overrides it — set it in the wrapper to the absolute
  `<game>/data` path and verify the startup log line `Resource path: <game>/data`. `TAISEI_STORAGE_PATH` and
  `TAISEI_CACHE_PATH` override storage/cache and are logged too (`Storage path:`, `Cache path:`); `TAISEI_*`
  paths are validated as directories and mounted with MKDIR/readonly as appropriate.
- **Wrapper must `exec`:** `bin/game` is a tiny static musl C binary built with the SDK toolchain; resolve the
  game dir from `PLAYOS_INSTALL_PATH` (fallback `getcwd`), set `TAISEI_STORAGE_PATH=$PLAYOS_SAVE_PATH`,
  `TAISEI_CACHE_PATH=$PLAYOS_CACHE_PATH`, `TAISEI_RES_PATH=<game>/data`, `TAISEI_RENDERER=gl33`, and the SDL hint
  env equivalents (`SDL_VIDEO_DRIVER=wayland`, `SDL_AUDIO_DRIVER=alsa`, `SDL_JOYSTICK_LINUX_CLASSIC=1`,
  `SDL_JOYSTICK_HIDAPI=0`, `SDL_HIDAPI_UDEV=0`, `SDL_APP_ID=org.taisei-project.taisei`) plus `HOME`/`XDG_*`
  fallbacks; then `execv("<game>/taisei", argv)` so init sees one PID (signals/lifecycle/exit status). No
  fork/wait, no shell in production images. Init passes no arguments; don't rely on CLI args.
- **Config/fullscreen defaults:** `CONFIG_FULLSCREEN` defaults to 1 in `src/config.h` (stored in
  `TAISEI_STORAGE_PATH/config` = `<save>/config`; no `--fullscreen` CLI flag; F11 toggles). First run should
  create a 1080p fullscreen window; the startup log prints `Created a new window: WxH (fullscreen)`. If SDL
  reports no fullscreen modes, `video.c` warns and clears fullscreen — record and treat as a blocker (minimal
  local patch/pre-seeded config allowed in S107 if needed).
- **Storage layout:** `TAISEI_STORAGE_PATH` holds `config`, `log.txt`, `replays/` and `screenshots/` (Taisei
  mkdirs them), plus optional `resources/` overrides; `TAISEI_CACHE_PATH` holds translated shaders/textures.
  `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH` are per-profile and created by init
  (`/data/profiles/<profile>/saves|/cache/<game-id>`). Don't write into the read-only game dir or global
  `/data`; full per-profile isolation checks are S108.
- **Landlock discovery:** `/proc` denied (avoid `SDL_GetBasePath()`; `SYSTEM` info/sysinfo reads fail
  non-fatally); `/run/udev` denied (SDL built `LIBUDEV=OFF`); `/dev` rule is enum-only (test `/dev/null` opens);
  `/usr/share/fonts` is **not** allowed (Taisei bundles its fonts in the zips; don't rely on system fonts);
  Vulkan ICD is allowed but unused for `gl33`. The SDL hint env vars above (classic Linux joystick driver,
  HIDAPI off) keep SDL from opening `/dev/input/event*`; verify with strace/logs on the first launch.
- **Renderer selection and build options:** build `gl33` only (`-Dr_gl33=enabled -Dr_gles30=disabled
  -Dr_sdlgpu=disabled -Dr_default=gl33 -Dr_null=disabled`), avoiding glslang/SPIRV-Cross/Vulkan; pass
  `-Ddeveloper=false -Ddocs=disabled -Dtests=disabled -Dgamemode=disabled -Duse_libcrypto=disabled
  -Dshader_transpiler=disabled -Dinstall_relocatable=enabled -Dpackage_data=enabled -Dbuildtype=release
  -Dstrip=true -Dallocator=mimalloc` (or `-Dallocator=libc` if the mimalloc wrap fails on musl). `gl33` uses
  SDL3 Wayland + EGL desktop GL (Mesa radeonsi, GL 4.6 verified; emulator softpipe as available).
- **Startup/first frame:** `package_data`, preload and shader work can delay the first frame; compositor has no
  game-start timeout but the shell waits for `GameSurfaceReady`. Record boot-to-first-frame; use
  `TAISEI_NOPRELOAD`/env tuning if start is slow, and keep the window/first frame early. Taisei's own startup
  lines (`Resource path:`, `Storage path:`, `Cache path:`, `Created a new window: …, (fullscreen)`) are good
  evidence in `/data/log/game-<id>-stderr.log` or `<save>/log.txt`.
- **Manifest pitfalls:** id must equal the directory name (`org.taisei-project.taisei`); `api_version: 1`;
  `architecture: x86_64`; `executable: bin/game`; `graphics: "gl33"`; `version: "1.4.6"`; `icon` path exists
  under the game dir (`assets/icon.png` from upstream `xdg/icons/taisei-512.png`); shell skips the game
  silently-ish (logs a warning) on any mismatch — validate with `python3 -c`/schema before deploying.
- **Binary/NEEDED check:** the Taisei binary and wrapper must be musl (`ld-musl-x86_64.so.1`); NEEDED must only
  contain allowed image/SDK libs (musl libc/libm/libpthread/dl, libSDL3, libfreetype, libpng16, libwebp +
  libsharpyuv, libzstd, libopus, libopusfile, libogg, libunibreak, libz, and system wayland/EGL/GL/GLES/ALSA/
  xkbcommon as applicable; libGL only if desktop GL is linked directly). No glibc, no host paths, no second
  SDL3, no raylib. `libwebp` provides WebPDecode (verified).
- **Build reproducibility/network:** first build fetches upstream (git tag + submodules), wraps (mimalloc if
  used; others only if SDK resolution fails) and compiles long C++/Meson assets; cache them in a documented
  cache dir outside git so rebuilds are offline-capable; pin commit/submodule commits/wrap revisions+hashes;
  record two clean builds' file lists/NEEDED sets and the version shown (`v1.4.6`, not fallback v1.4.5).
- **Deploy is not a `playos-dev` command:** there is no game-install CLI; follow the `rogallydeveloper` skill
  recipe (stop game; `tar -czf` staged payload; SSH-stream into `/data/games/<id>.new`; atomic swap `.new` →
  `<id>` keeping `.old`; `chmod -R a+rX`; `playos-dev --host <ally-ip> games list|launch <id>`,
  `logs game:<id>`, `shot`; game stderr `/data/log/game-<id>-stderr.log`). Dev image SSH is Dropbear root
  key-auth. `$target` is the Ally IP. Keep `.old` until verified; removing the dir is uninstall.
- **Ally dev image:** S104's dev image (with SDL3 libs) must be on the Ally before runtime steps; applying the
  S104 image via `playos-dev update --from-squashfs output/ally/images/rootfs.squashfs --version <ver>` is
  pre-approved. Check `STATUS.md`/S104 Result for the image identity; do not modify the image to make the game
  run. The emulator image has no devd/SSH/screenshots: any emulator smoke uses `scripts/emulator-run.sh`
  (`--game-dir`, `--game-id`, `--keep`; software GL slow) and is optional for S107.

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
to /data/games on the S104 Ally dev image via the rogallydeveloper SSH-tar recipe (no playos-dev game-
install command); first-frame/title-screen + audio + storage evidence under the init sandbox. Pin
tag v1.4.6 (commit 5bfc9b8...) and its three submodules; no source tarball exists, so fetch the git tag
with --recurse-submodules (or codeload tarballs + sha256 + .VERSION=1.4.6). The relocatable layout is
<game>/taisei + <game>/data/*.zip + license at <game> root. Set TAISEI_STORAGE_PATH/TAISEI_CACHE_PATH/
TAISEI_RES_PATH/TAISEI_RENDERER=gl33 and SDL env hints (SDL_VIDEO_DRIVER=wayland, SDL_AUDIO_DRIVER=alsa,
SDL_JOYSTICK_LINUX_CLASSIC=1, SDL_JOYSTICK_HIDAPI=0, SDL_HIDAPI_UDEV=0) in the wrapper; remember fullscreen
defaults to 1 in storage/config and there is no --fullscreen flag. Optional emulator smoke is via
scripts/emulator-run.sh (the emulator image has no devd/SSH/screenshots). No Buildroot/defconfig/
versions.lock/distribution change. Input/lifecycle/fullscreen gates and the playbook are S108.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
confirm the S104 Ally dev image identity (applying it via playos-dev update --from-squashfs is pre-approved)
and S105/S106 SDK outputs, check host Meson >=1.10 and Python+zstd prerequisites (PATH must put
playos-refdistro/output/<target>/host/bin first for Buildroot meson 1.12.1 + python 3.15), then implement
S107-T1..T5. Commit per task.
```

---

## Decisions locked

1. **No distribution/image/SDK runtime change:** the game is a `/data/games/<id>` bundle built with the SDK;
   missing deps are either in the S104/S105 SDK framework or statically linked from Taisei's pinned wraps. No
   Buildroot package/defconfig, no `versions.lock` component change, no image rebuild.
2. **Upstream not vendored:** `playos-tools/ports/taisei/` contains `VERSION.lock` (tag v1.4.6 = commit
   `5bfc9b842fe6d9bb8d1610f76f442ba07c72c4cf`, the three submodule commits in "State of the world", wrap
   revisions/hashes, host tool versions; no source tarball exists — record codeload sha256 if tarballs are
   used), `patches/`, `build.sh`, `manifest.json`, wrapper source, icon and README. Builds fetch upstream into
   a cache; generated/binary/assets outputs stay out of git.
3. **Renderer and flags:** `gl33` only (OpenGL 3.3 core via SDL3 Wayland+EGL). Build with
   `-Dr_gl33=enabled -Dr_gles30=disabled -Dr_sdlgpu=disabled -Dr_default=gl33 -Dr_null=disabled -Ddeveloper=false
   -Ddocs=disabled -Dtests=disabled -Dgamemode=disabled -Duse_libcrypto=disabled -Dshader_transpiler=disabled
   -Dinstall_relocatable=enabled -Dpackage_data=enabled -Dbuildtype=release -Dstrip=true -Dallocator=mimalloc`
   (`-Dallocator=libc` if the mimalloc wrap fails on musl). `gl33` is the default and only shipped renderer.
4. **Dependency policy:** SDL3 + deps from the SDK framework (`pkg-config`), not Taisei's `sdl3.wrap`; assert
   SDK `sdl3` 3.4.20 / `cglm` 0.9.7 / `opusfile` resolve. Required deps are freetype2, libpng/libpng16,
   libwebpdecoder/libwebp, zlib, libzstd, cglm, libunibreak and opusfile (no vorbis in v1.4.6); remaining
   Taisei subprojects/wraps are `basis_universal`, `koishi`, `glad` and `mimalloc` (if used), pinned and static;
   no host libraries, no second SDL3, no glslang/SPIRV-Cross/Vulkan.
5. **Game identity and layout:** id/dir `org.taisei-project.taisei`; manifest per `game-manifest-v1.json` (name
   "Taisei Project", version `1.4.6`, `bin/game`, `api_version: 1`, `architecture: x86_64`, `graphics: "gl33"`,
   `controllers: true`, `network: false`, description, icon `assets/icon.png`). Bundle root contains the
   relocatable install (`taisei`, `data/00-taisei.zip`, l10n zip, `data/gamecontrollerdb.txt`, `COPYING.txt`)
   plus `bin/game`, `manifest.json`, `assets/icon.png`. `id` must equal the directory name.
6. **`bin/game` wrapper:** tiny static-musl C binary built with the SDK toolchain; resolves the game dir from
   `PLAYOS_INSTALL_PATH` (fallback `getcwd`), sets `TAISEI_STORAGE_PATH=$PLAYOS_SAVE_PATH`,
   `TAISEI_CACHE_PATH=$PLAYOS_CACHE_PATH`, `TAISEI_RES_PATH=<game>/data`, `TAISEI_RENDERER=gl33`, SDL env
   hints (`SDL_VIDEO_DRIVER=wayland`, `SDL_AUDIO_DRIVER=alsa`, `SDL_JOYSTICK_LINUX_CLASSIC=1`,
   `SDL_JOYSTICK_HIDAPI=0`, `SDL_HIDAPI_UDEV=0`, `SDL_APP_ID=org.taisei-project.taisei`) and `HOME`/`XDG_*`
   fallbacks; then `execv("<game>/taisei", argv)` (same PID). Init passes no arguments; cwd is the game dir.
7. **Reproducibility/evidence:** pinned upstream tag + the three submodule commits + wrap revisions/hashes;
   `-Dbuildtype=release -Dstrip=true`; relocatable + package_data; two clean builds compared on file list and
   NEEDED set; build prerequisites (Meson ≥ 1.10 — Buildroot host 1.12.1 via
   `PATH=playos-refdistro/output/<target>/host/bin:$PATH`, where python 3.15.3 provides stdlib
   `compression.zstd`; or system Meson ≥1.10 + Python 3.12 with `backports.zstd`) checked by the script and
   recorded. `wayland-scanner` is not required. Version must be v1.4.6, not the v1.4.5 git-less fallback.
8. **S107 scope stops at a launched title/menu first frame + storage/audio sanity:** controller input, lifecycle
   semantics, fullscreen polish, per-profile isolation verification through two profiles and the porting
   playbook are S108. Verify the default fullscreen configuration on first launch; only if SDL reports no
   fullscreen modes, apply a minimal recorded patch/pre-seeded config.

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
| S107-T1 | Pin upstream Taisei (tag v1.4.6 + commit `5bfc9b8…`, the three submodule commits, wrap revisions/hashes; no tarball exists) and scaffold `ports/taisei/` (fetch/build script skeleton, manifest, wrapper source, icon from `xdg/icons/taisei-512.png`, README, attribution, patches dir, `COPYING.txt` handling) | `playos-tools` | not started |
| S107-T2 | Implement the SDK-only Meson cross build (gl33 only, flags in Decision 3, SDL3/opusfile/cglm et al. from SDK framework, remaining subprojects/wraps pinned/static, relocatable + package_data, musl) with host-prerequisite checks (Meson ≥1.10, Python+zstd, version v1.4.6 not v1.4.5 fallback); document flags and cache/offline behavior | `playos-tools` | not started |
| S107-T3 | Implement the static-musl `bin/game` wrapper and bundle assembler producing `org.taisei-project.taisei/` (`taisei`, `data/{00-taisei.zip,l10n zip,gamecontrollerdb.txt}`, `COPYING.txt`, `bin/game`, `manifest.json`, `assets/icon.png`; env mapping per Decision 6, exec) and verify default fullscreen config (`storage/config`) | `playos-tools` | not started |
| S107-T4 | Static bundle validation: manifest schema/fields, musl interpreter, NEEDED allowlist (incl. single libSDL3, no host paths), permissions, size, two-build comparison; record results | `playos-tools` | not started |
| S107-T5 | Deploy to the Ally dev image via the `rogallydeveloper` SSH-tar recipe (no `playos-dev` game-install command; apply the S104 image via `playos-dev update --from-squashfs` if not already on the Ally) to `/data/games/org.taisei-project.taisei`; verify shell library listing and launch under the init sandbox: first frame/title/menu at 1080p with gl33 (`Created a new window: … (fullscreen)`, `GameSurfaceReady`/`GAME_FOREGROUND`), audio opens, storage under `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`, no writes outside sandbox; capture `playos-dev shot`/logs and record startup/perf and parked items | `playos-tools` | not started |
| S107-T6 | Close-out: Result, pins (upstream/submodules/wraps/tool versions), roadmap/SUMMARY/memorymap updates; note no distribution changes | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. A clean build via `playos-tools/ports/taisei/build.sh` with `PLAYOS_SDK` (and the documented host tool
   versions) fetches the pinned tag v1.4.6 (commit `5bfc9b8…`) + submodules, applies committed patches, and
   emits `org.taisei-project.taisei/{manifest.json,bin/game,taisei,data/{00-taisei.zip,<l10n zip>,
   gamecontrollerdb.txt},COPYING.txt,assets/icon.png,…}`; no Buildroot/defconfig/image/`versions.lock`
   change is required or made.
2. Build log/evidence shows the SDK musl toolchain, the SDK `sdl3` 3.4.20 / `cglm` 0.9.7 / `opusfile`
   framework dependencies (not a second SDL3, no vorbis), `gl33` as the only/default renderer, relocatable
   install and packaged assets, version v1.4.6 (not the v1.4.5 fallback), and the host prerequisites used; a
   rebuild from cache is repeatable and its file list/NEEDED set matches.
3. `bin/game` and the Taisei binary are musl (`ld-musl-x86_64.so.1`); NEEDED contains only allowed image/SDK
   libraries; no host paths/glibc; manifest validates against the schema and `id` equals the dir name; the
   wrapper `exec`s the game and sets the env from Decision 6.
4. On the S104 Ally dev image (applied via `playos-dev update --from-squashfs` if needed) under the init
   sandbox, `/data/games/org.taisei-project.taisei` is listed by the shell library; launching reaches the
   title/menu first frame at 1080p with `gl33` (Taisei log `Resource path:`/`Storage path:`/`Cache path:`/
   `Created a new window: WxH (fullscreen)`; init `GameSurfaceReady`/`GAME_FOREGROUND`), audio output opens,
   `TAISEI_STORAGE_PATH`/`TAISEI_CACHE_PATH` are created per profile (`config`, `log.txt`, `replays/`,
   `screenshots/`, `cache/`), no Landlock/seccomp denial errors occur, SDL does not open `/dev/input/event*`
   (classic joystick hint), and the game can be stopped by init without corrupting storage. Screenshot/log
   paths recorded.
5. Remaining input/lifecycle/fullscreen work is listed explicitly for S108; optional emulator smoke via
   `scripts/emulator-run.sh --game-dir DIR --game-id ID --keep` result (or limitation: no devd/SSH/screenshots,
   software GL slow) recorded.
6. Result filled; upstream/submodule/wrap pins recorded; memorymap recipe/gotchas/STATUS updated.

---

## Test Strategy

- **Host:** static bundle checks (manifest schema/fields, `file`/`readelf` musl + NEEDED allowlist, no absolute
  host paths in strings/symlinks, permissions, size); build-script prerequisite checks (Meson ≥1.10, Python +
  `compression.zstd`/`backports.zstd`, pins/version); two-build comparison.
- **SDK build matrix (layer 1/2 equivalent):** device build of Taisei through the SDK with
  `PATH=playos-refdistro/output/ally/host/bin:$PATH` (or system Meson ≥1.10 + backports.zstd); `smoke.sh`
  unaffected.
- **Emulator/QEMU (optional):** `scripts/emulator-run.sh --game-dir <bundle> --game-id org.taisei-project.taisei
  --keep` (headless default; no devd/SSH/screenshots, no ALSA, software GL slow) — record result or intended
  limitation, do not gate on FPS.
- **On device (ROG Ally):** S104 dev image (apply via `playos-dev update --from-squashfs` if not present),
  deploy via the `rogallydeveloper` SSH-tar recipe, launch from shell library, first-frame/title screenshot
  (`playos-dev shot`) + `playos-dev logs game:<id>` + storage checks; no input/lifecycle claims beyond
  launch/stop.
- **Not claimed:** controller input, pause/background/suspend semantics, per-profile isolation across two
  profiles, gameplay session, porting playbook — S108.

---

## Risks

| Risk | Mitigation |
|---|---|
| Upstream build needs Meson ≥ 1.10 and Python with `compression.zstd`/`backports.zstd` | Script checks prerequisites up front (Meson version, python zstd, pins); document exact PATH (`playos-refdistro/output/<target>/host/bin` first) or pipx/venv + backports.zstd; record in Result |
| Git-less checkout silently builds v1.4.5 | Fetch the git tag (`--recurse-submodules`) or write `.VERSION=1.4.6` for tarballs; assert `v1.4.6` in the build log and log file |
| Taisei's wrap pulls its own SDL3/cglm/opusfile instead of SDK framework | Verify Meson dependency resolution (`sdl3` 3.4.20 path, `cglm` 0.9.7, `opusfile`), use `--wrap-mode` deliberately, assert single `libSDL3.so.0` and NEEDED allowlist |
| `allocator=auto` pulls the mimalloc wrap and fails on musl | Pin/check the `mimalloc` wrap revision, or build with `-Dallocator=libc` and record the choice; the change is bundle-local |
| Musl/GCC portability issues vs upstream clang+glibc | Keep local patches small/committed under `ports/taisei/patches/`; record any needed source changes; no distro side effects |
| Python asset packer / large asset tree build time or disk | Cache upstream/wraps/assets; run packaging once (system python 3.12 fails late here); record build time and final size; keep outputs out of git |
| Default fullscreen clears because SDL reports no fullscreen modes | Check startup log `Created a new window: WxH (fullscreen)`; `video.c` warns on clear; minimal recorded patch or pre-seeded `storage/config` allowed in S107 |
| Landlock `/proc`, `/run/udev`, `/dev/null` or font-path access | Set `TAISEI_RES_PATH`/`TAISEI_STORAGE_PATH`/`TAISEI_CACHE_PATH`/SDL hints in wrapper; avoid `SDL_GetBasePath()`; test under the sandbox; never edit the allowlist |
| First frame slow or black (preload/shaders/audio init) | Measure boot-to-first-frame; tune preload/env; verify with compositor/init logs and screenshot; keep the window/first frame early |
| Manifest mismatch / shell skips game | Validate against schema and shell rules (id==dir, architecture, api_version, executable X_OK, icon); check shell/devd logs before declaring done |
| S104 dev image not on the Ally / offline | Apply the pre-approved S104 image via `playos-dev update --from-squashfs output/ally/images/rootfs.squashfs --version <ver>`; if offline/blocked, record the blocker and park Ally runtime (Phase 2 requires the image) |
| Deploy tooling mismatch (no `playos-dev` game install) | Use the `rogallydeveloper` skill SSH-tar recipe: stream to `/data/games/<id>.new`, atomic swap keeping `.old`, `chmod -R a+rX`; verify via `playos-dev --host <ally-ip> games list` |
| Game appears but audio/storage wrong | Check `TAISEI_STORAGE_PATH`/`CACHE_PATH`/`RES_PATH` mapping, wrapper env, ALSA open logs, per-profile dirs; verify no writes outside allowlist |

---

## Result

**Closed:** _pending_ — fill at close-out with upstream/submodule/wrap pins, host tool versions, build/NEEDED
evidence, bundle file list/size, two-build comparison, Ally screenshot/log/storage evidence and parked items.
