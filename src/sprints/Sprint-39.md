# Sprint 39 — Galaga PSP Sample Port (local-only)

**Goal:** Port the PSP Galaga sample in `playos-samples/galaga-psp` to a runnable PlayOS game on the ROG Ally: portable platform layer, render-to-texture at the PSP canvas size with integer upscaling, native controller input and raylib audio.

**Primary outcome:** a locally built `local.galaga` game runs on the Ally at 60 fps, widescreen (the 224 px PSP field is widened to the full 480×272 canvas and displayed at 4×), controller and audio working, suspend/resume safe — and **nothing from this port is committed, shipped or included in an image**.

**Status:** 🟢 Complete, local-only (2026-12-05) — ported, built for desktop and device, installed on the Ally and verified; controller feel and audio playback remain a human check.

**Sequencing:** Standalone. Uses the shipped SDK/raylib and the local sample tree; no product sprint depends on it. It must not touch `versions.lock`, the image, or any committed sample.

---

## Licensing gate — read first

- Upstream CppGalaga has **no license** (GitHub API `license: None`) and the tree carries **Namco Galaga art and audio**. The sample's own README says it is local-only and must not be committed or distributed.
- Therefore: **do not `git add` any file from this port**, do not add a manifest to `playos-samples`, do not ship it in an image, and do not publish builds.
- Work stays on this machine. The only repository change allowed is a `.gitignore` entry for the working tree (no copyrighted content).
- A shippable version requires a separate sprint with written permission and/or replacement original art/audio; that is out of scope here.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && git -C playos-samples status -sb && git -C playos-samples log --oneline -3
ls playos-samples/galaga-psp
```

Read: `playos-samples/galaga-psp/README.md`, `src/infra/raylib_impl/Game.cpp`,
`Renderer.cpp`, `AudioPlayer.cpp`, `include/infra/PortConfig.hpp`,
`playos-samples/bullet-hell/src/main.c` (the render-to-texture + lifecycle pattern),
`playos-tools/docs/sdk.md`, and the SDK build scripts
(`build-device.sh`, `build-desktop.sh`, `build-emulator.sh`).

### Build contract: the PlayOS SDK only

- `PLAYOS_SDK` points at `playos-tools/sdk`. It contains the musl toolchain,
  `include/raylib.h`, `lib/libraylib.so`, `lib/libplayos.so`, the desktop profile
  under `desktop/`, and `pkgconfig/`.
- Build **only** through the SDK profiles: `scripts/build-device.sh` for the Ally
  and `scripts/build-desktop.sh` for host iteration. Never link the shell's
  vendored raylib, a system raylib, or a home-grown raylib build.
- The scripts pass `PLAYOS_PLATFORM_API_DIR` and `RAYLIB_DIR` to CMake; the
  game's CMake must accept those variables (like the shipped samples) with an
  `$PLAYOS_SDK` fallback, so the same source builds for device and desktop.

### State of the world (condensed)

- The sample is **C++14** and already uses raylib for rendering and **gamepad input**; only the platform shell is PSP-specific.
- PSP-only surface: `Game.cpp` (`pspkernel`, module macros, `pspgu*` stats, `sceKernel*` timers, `PSP_SetTextureFormat/Vsync`, `logStats`), stray `pspkernel` includes in `Actor.cpp`, `Stage.cpp`, `Enemy.cpp`, `Path.cpp`, `AudioPlayer.cpp`, and `PortConfig.hpp`’s `ms0:/host0:` asset root.
- Logical canvas is **480×272**; the 224×272 playfield is drawn at `x=128`. Nothing calls `GetScreenWidth/Height` for layout.
- Assets: `res/graphic` (PNG), `res/font` (TTF), `res/audio` and `res/audio/format44k` (WAV), ~25 MB.
- The target image already carries `libstdc++.so.6`; the SDK toolchain has `g++` 15.3 and raylib 6.0 headers/libs (`sdk/include`, `sdk/lib`, `pkgconfig/raylib-playos.pc`).
- The SDK toolchain sets `CMAKE_CXX_COMPILER` and links from `sdk/lib`, but **does not add `sdk/include` to the include path**; the game CMake must do it.
- `pollInput()` currently quits on **Select** (`GAMEPAD_BUTTON_MIDDLE_LEFT`); the PlayOS backend maps B to `GAMEPAD_BUTTON_RIGHT_FACE_RIGHT` (rcore_playos.c:672), so the port must switch the quit button.
- The manifest schema is the samples' one: `controllers` and `network` are booleans, `graphics` is `"gles3"` (see `playos-samples/bullet-hell/manifest.json`).
- The Ally is currently offline; device tasks resume when it is back.

### Gotchas that will cost hours

- **Never commit the tree.** Check `git status --short` before every commit and keep the port untracked.
- **Do not bind the game to PSP constants in the platform layer.** The game code keeps 480×272; presentation scales the finished texture.
- **Integer scaling, width-fit.** 4× gives 1920×1088; the 8 px excess is split 4 px top/bottom, and both cropped rows are empty (HUD starts at logical y=1, lives end at y=270). 3× leaves 480×264 of the panel unused.
- **Point filtering** on the render texture and on the font atlas, or pixel art blurs/shimmer.
- **Lifecycle is the exit path.** The PlayOS raylib backend never feeds `WindowShouldClose()`; `TERMINATE` exits, `BACKGROUND/SUSPEND` idles.
- **Audio ownership:** the shell releases the device before launch; do not add a second mixer or a persistent audio thread.
- **PSP timing calls** (`sceKernelGetSystemTimeWide`) exist only in diagnostics; replace with `GetTime()` or delete the blocks.
- **The 25 MB asset tree is fine on `/data`** but must not leak into the rootfs or the repo.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 39 — a LOCAL-ONLY port of the PSP Galaga sample.

START HERE: read playos-spec/src/sprints/Sprint-39.md and the licensing gate. The
sample has no upstream license and carries Namco assets: do not commit, ship or
publish anything from it.

DELIVERABLE: a locally built game (`local.galaga`) that runs on the Ally at 60 fps,
rendering the 480x272 PSP canvas into a render texture and drawing it with integer
4× fill; raylib gamepad input; raylib audio; PlayOS lifecycle.

WORK: in playos-samples/galaga-psp (keep it untracked) or a copy outside any repo.
Add only a .gitignore entry in playos-samples. Do not touch versions.lock, the
image, the SDK or committed samples.

FIRST ACTIONS: git -C playos-samples status --short; build with the SDK
(cmake -DCMAKE_TOOLCHAIN_FILE=$PLAYOS_SDK/cmake/playos-toolchain.cmake). Commit
nothing from the port; host tests are compile checks only.
```

---

## Decisions locked

1. **Local-only.** No commit of code or assets, no image/SDK changes; the port lives in a local game directory and a `.gitignore` protects the tree.
2. **Game code stays PSP-shaped.** Keep the 480×272 constants and the 224×272 playfield; only the platform/presentation layer changes.
3. **Render-to-texture:** `LoadRenderTexture(480, 272)`, draw the scene into it, then `DrawTexturePro` to the real surface at **integer scale 4** (1920×1088) centered, with 4 px overscan top and bottom.
4. **Point filtering** for the render texture and fonts.
5. **Portable platform layer:** replace `Game.cpp`’s PSP main with a PlayOS loop; strip `pspkernel/pspgu` includes and `sceKernel` timers from the other files; no `PSP_*` calls.
6. **Assets are game-dir relative:** `GALAGA_ASSET_ROOT ""` and `res/...`; audio uses `res/audio/format44k/`.
7. **Input:** keep the existing raylib gamepad polling; **B/Back** exits; lifecycle `TERMINATE` exits, `BACKGROUND/SUSPEND` idles.
8. **Build:** CMake C++14 + the PlayOS toolchain; link raylib/libplayos; if the runtime is missing, link `libstdc++` statically rather than changing the image.
9. **Install as a local game:** `/data/games/local.galaga/` with `bin/game`, `res/`, `assets/icon.png` and a local-only manifest; never added to `playos-samples`.
10. **Remove PSP code; do not `#ifdef` it.** Delete the `pspkernel/pspgu/pspthreadman` includes and the `sceKernel*` timing blocks outright; wrap any diagnostic timing with `GetTime()` under `GALAGA_DIAG=0`.
11. **Lifecycle follows `bullet-hell/src/main.c`:** poll `playos_lifecycle_*`, `TERMINATE` exits, `BACKGROUND/SUSPEND` waits, `FOREGROUND/RESUME` continues.
12. **SDK-only build:** the CMake follows the samples' contract —
    `PLAYOS_PLATFORM_API_DIR` + `RAYLIB_DIR` (desktop) and `$PLAYOS_SDK`
    (device), finding `libplayos`/`libraylib` and their headers from those trees.
    No system/vendored raylib. `-static-libstdc++ -static-libgcc` only if the
    target runtime is missing (it is present today).
13. **Exact manifest:** booleans for `controllers`/`network`, `"graphics":"gles3"`, `id` = `local.galaga`; icon is an original placeholder, never Namco art.
14. **Quit:** **B** (`GAMEPAD_BUTTON_RIGHT_FACE_RIGHT`) exits; Select may remain as a secondary quit; lifecycle `TERMINATE` is the guaranteed path.
15. **Cleanup:** unload the render texture, font and sounds and close the audio device before exit.
10. **No performance tuning beyond the port** — no atlas redesign, no PSP VRAM work; the render-to-texture path makes the PSP instrumentation obsolete.

---

## Design

### Platform layer

Create `src/platform_playos.cpp` (or `#if !defined(__PSP__)` branches in `Game.cpp`) containing:

- `main()`: `InitWindow(1920, 1080, "Galaga")`, `SetTargetFPS(60)`, render texture, `Renderer`/`SceneManager` init, loop.
- Loop: poll lifecycle, poll input (existing `pollInput`), fixed 1/60 update with the existing accumulator, draw the scene into the FBO, then present.
- Remove: `PSP_MODULE_INFO`, `PSP_MAIN_THREAD_ATTR`, `PSP_HEAP_SIZE_KB`, `pspguVramStats/Residency`, `pspguVramReport`, `PSP_SetTextureFormat`, `PSP_SetVsync`, `sceKernelDelayThread`, heap/vram fields in `logStats`.
- Diagnostics (`GALAGA_DIAG`) stay off; if needed, replace timers with `GetTime()`.

```
BeginTextureMode(rt);
ClearBackground(BLACK);
sceneManager.draw(renderer);
EndTextureMode();

BeginDrawing();
ClearBackground(BLACK);
float s = min(GetScreenWidth()/480, GetScreenHeight()/272);  /* floor to integer */
DrawTexturePro(rt.texture, src, {centered, 480*s, 272*s}, {0,0}, 0, WHITE);
EndDrawing();
```

- `SetTextureFilter(rt.texture, TEXTURE_FILTER_POINT)`.
- `int scale = min(GetScreenWidth()/480, GetScreenHeight()/272); scale = max(scale, 1);` → 3 at 1920×1080; center `(sw-480s)/2`, `(sh-272s)/2`.
- The status bar/compositor chrome is outside the game surface; the game is fullscreen.
- Quit: change `pollInput()` from `GAMEPAD_BUTTON_MIDDLE_LEFT` to `GAMEPAD_BUTTON_RIGHT_FACE_RIGHT` (B); keep the Select check as a secondary exit if desired.
- Cleanup on exit: `UnloadRenderTexture`, `ol::shutdownAudio()`/`CloseAudioDevice`, and `CloseWindow`.

### Asset and build changes

- `PortConfig.hpp`: `#define GALAGA_ASSET_ROOT ""` (no `ms0:`/`host0:` probe); keep the 480/272 constants.
- `AudioPlayer.cpp`: drop `pspkernel.h`; keep raylib sounds/music and the `format44k` path.
- `Renderer.cpp`: no changes beyond compiling without PSP headers; it already point-filters and uses raylib.
- `CMakeLists.txt`: `CXX_STANDARD 14`, sources glob minus `.o`/binaries, and the
  same lookup contract as the samples:

```cmake
set(SDK "$ENV{PLAYOS_SDK}")
find_path(PLAYOS_INCLUDE_DIR playos/playos.h
    HINTS ${PLAYOS_PLATFORM_API_DIR}/include
          ${PLAYOS_PLATFORM_API_DIR}/install/include
          ${SDK}/include REQUIRED)
find_library(PLAYOS_LIB playos
    HINTS ${PLAYOS_PLATFORM_API_DIR}/build
          ${PLAYOS_PLATFORM_API_DIR}/install/lib
          ${SDK}/lib REQUIRED)
find_path(RAYLIB_INCLUDE_DIR raylib.h
    HINTS ${RAYLIB_DIR}/include ${SDK}/include REQUIRED)
find_library(RAYLIB_LIB raylib
    HINTS ${RAYLIB_DIR}/lib ${RAYLIB_DIR}/src ${SDK}/lib REQUIRED)
target_include_directories(game PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/include ${PLAYOS_INCLUDE_DIR}
    ${RAYLIB_INCLUDE_DIR})
target_link_libraries(game PRIVATE ${PLAYOS_LIB} ${RAYLIB_LIB} m)
# add only if the runtime is absent on the target:
# target_link_options(game PRIVATE -static-libstdc++ -static-libgcc)
```

- Device: `PLAYOS_SDK=~/playos/playos-tools/sdk sdk/scripts/build-device.sh <src> build-device`.
- Desktop: the same source with `build-desktop.sh <src> build-desktop` (uses the SDK's desktop raylib/shim).

- Local manifest (schema matches the shipped samples):

```json
{"id":"local.galaga","name":"Galaga (local)","version":"psp-port",
 "executable":"bin/game","api_version":1,"graphics":"gles3",
 "architecture":"x86_64","controllers":true,"network":false,
 "description":"Local-only PSP Galaga port; not distributed.",
 "icon":"assets/icon.png"}
```

Use an original placeholder icon; do not copy Namco art into the manifest assets.

### Deployment

```sh
export PLAYOS_SDK=~/playos/playos-tools/sdk
"$PLAYOS_SDK/scripts/build-desktop.sh" ~/playos/playos-samples/galaga-psp build-desktop
"$PLAYOS_SDK/scripts/build-device.sh"  ~/playos/playos-samples/galaga-psp build-device
# copy build-device/bin/game + res/ + assets/icon.png + manifest.json to the Ally:
#   /data/games/local.galaga/
```

The shell rescans `/data/games` on HOME entry; launch from the Games column. No image rebuild.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-samples` | **only** a `.gitignore` entry for `galaga-psp/` (no code/assets) |
| `playos-spec` | this sprint |
| everything else | none — local build/install only |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S39-T1 | Add the `.gitignore` guard; verify `git status` stays clean; choose the local build dir | `playos-samples` | done — `galaga-psp/` ignored (`a9cbd87`); `git status` clean |
| S39-T2 | Platform layer: portable main + bullet-hell lifecycle, remove PSP module/stats/vsync/format calls | local tree | done — `Game.cpp` rewritten; B/Esc quit, TERMINATE exits |
| S39-T3 | Strip `pspkernel`/`sceKernel` usage from Actor/Stage/Enemy/Path/AudioPlayer | local tree | done — `TimeCompat.hpp` replaces the diagnostic timer only |
| S39-T4 | Render texture 480×272 + integer 4× fill + point filters; widen the world from 224 to 480 px; 20-column formation | local tree | done — 1920×1088 centered; 80 enemies over 20 columns, UI re-centred |
| S39-T5 | Asset root, font/audio paths (`format44k`), SDK-profile CMake (`PLAYOS_PLATFORM_API_DIR`/`RAYLIB_DIR`), desktop+device builds | local tree | done — both profiles build from the SDK |
| S39-T6 | SDK build; exact local manifest + original icon; install `bin/game`, `res/`, `assets/` to `/data/games/local.galaga` | local tree | done — 9.3 MB installed, shell scans 15 games |
| S39-T7 | On-device validation: controls, audio, 60 fps, fill, suspend/resume, exit | local tree | done (automated) — launch, render, 4× fill, ≥60 fps, clean `DONE`; physical controls/audio/suspend parked |
| S39-T8 | Close-out: result note; STATUS/local-only caveat; **no pins, no port commit** | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `git -C playos-samples status --short` shows only the `.gitignore` change; no game code or asset is tracked.
2. `build-device.sh` produces an x86_64 musl `bin/game` (`file` reports `ld-musl-x86_64.so.1`), linked only against the SDK's `libraylib`/`libplayos`; `build-desktop.sh` builds the same source against the SDK desktop profile.
3. The game launches from the Games column as `local.galaga`, fills the width at integer 4× (1920×1088, 4 px overscan top and bottom over empty rows), with gameplay layout using the widened 480 px field.
4. D-pad/stick move, A fires, **B exits** (`GAMEPAD_BUTTON_RIGHT_FACE_RIGHT`); no PSP-only inputs are required.
5. Audio plays (SFX + music); the shell releases the device as usual; no crackle/underrun at boot.
6. 60 fps sustained in gameplay; the FBO costs are negligible versus the PSP path.
7. Suspend/background idles the loop; resume continues; `TERMINATE` exits cleanly.
8. No `pspkernel`/`pspgu`/`pspthreadman`/`PSP_*`/`sceKernel*` references remain in the ported sources (deleted, not `#ifdef`-ed).
9. Nothing is added to `versions.lock`, the image, the SDK or `playos-samples` beyond `.gitignore`; no build is published.

---

## Test Strategy

- **Build:** SDK device build + `file` ABI check; host compile check optional.
- **Static:** `grep` for PSP headers/calls in the ported sources.
- **Device (ROG Ally):** launch, input, audio, 60 fps, 4× fill, suspend/resume, exit; screenshots for evidence.
- **Git:** `git status`/`ls-files` prove the port is untracked.

---

## Risks

| Risk | Mitigation |
|---|---|
| Licensing / accidental commit | `.gitignore`, `git status` gate, no manifest in the repo, no image/SDK changes |
| C++ runtime mismatch | Target has `libstdc++.so.6`; fall back to static `libstdc++` in the game build only |
| PSP code compiled by accident | Remove headers/calls; grep gate |
| Pixel-art shimmer | Integer 4× + point filters |
| Audio device contention | Keep raylib audio; shell releases the device before launch |
| Upstream code defects | Fix only in the local copy; do not upstream |
| Accidental host/vendored raylib | CMake only looks in `RAYLIB_DIR`/`$PLAYOS_SDK`; verify with `readelf -d` |
| Wrong manifest schema | Copy the field types from `bullet-hell/manifest.json` |
| Device offline | The Ally is online; T7 runs now |

---

## Result

**Closed 2026-12-05 — local-only; nothing committed, shipped, pinned or imaged.**

Implementation:

- `Game.cpp` no longer references PSP headers or APIs. The main loop mirrors
  `bullet-hell`: `playos_lifecycle_poll()` each frame, `playos_lifecycle_wait()`
  while suspended, `TERMINATE` exits, `BACKGROUND`/`SUSPEND` idle.
- The 480×272 scene renders into a `RenderTexture2D` with point filtering and is
  drawn with `DrawTexturePro` at an integer width-fit scale (4× on 1920×1080),
  centered. The 8 px vertical excess is allowed as overscan; on 1080p that crops
  logical rows 0 and 271, both empty. The source rectangle uses a negative
  height, matching the shipped samples.
- Widescreen field: `SCREEN_WIDTH` is 480 (the canvas width) and the renderer
  offset is 0, so the former 224 px playfield uses the whole width. The formation
  uses 20 columns at 23 px spacing with 13 px margins (span 13–466) and rows
  20 px apart. Each authored enemy cell becomes two adjacent columns, so a stage
  fields 80 enemies, the guard table is widened to 20 entries, and entry streams
  queue every enemy 20 px apart on a straight off-screen runway behind each
  path, so the wave flies in one by one with a visible gap. Spawn logging
  confirmed every queue slot starts off-screen (top y≈−117…−272, side
  x≈−283…−621 / 763…1101). The breathing animation is reduced to ±2% so edge columns
  stay on screen, and the 224-space entry paths are mapped onto the widened
  field around x=240. A temporary hold-formation build confirmed the settled
  20-column grid spans the panel.
- HUD: 1UP/score and lives sit at the left edge, HI-SCORE is centred, stage
  symbols are right-aligned with a 16 px margin. Title art, intro letters and
  gameplay labels are centred for the 480 px field.
- `pollInput()` reads the raylib gamepad (D-pad + left stick, A fires, B quits)
  with keyboard fallbacks (arrows, Space/X) for desktop iteration.
- Fire control: the 2-bullet (4 in dual mode) on-screen cap and the 0.15 s
  cooldown are removed. Every fire-button press spawns a shot, so the player can
  keep up with the doubled 20-column waves.
- Movement: the fighter uses velocity with 0.5 px/frame² acceleration,
  1 px/frame² braking and a 4 px/frame speed cap (the old code stepped a fixed
  2 px/update), crossing the widened field in about 2 s.
- Fighter bullets get a draw-only ±0.5 px sinusoidal shimmer and a three-segment
  fading exhaust trail; both are visual-only, so collision boxes stay on the
  true flight path. Missiles launch at 2 px/frame, accelerate 0.15 px/frame² and
  cap at 3.6 px/frame (the old fixed speed was 3).
- Starting loadout: 99 lives and a dual fighter (two ships, two bullets per
  press) on every life, for the denser waves.
- `PortConfig.hpp` uses relative asset paths; the init supervisor sets the game
  directory as cwd, so `res/...` resolves. `CMakeLists.txt` accepts
  `PLAYOS_PLATFORM_API_DIR` and `RAYLIB_DIR` with the SDK scripts' defaults.
- The only diagnostic timer left is behind `GALAGA_DIAG` and uses
  `infra/TimeCompat.hpp`.

Build evidence:

- `build-desktop.sh`: glibc binary against the SDK desktop raylib/libplayos.
- `build-device.sh`: `ELF 64-bit … interpreter /lib/ld-musl-x86_64.so.1`.
- Both builds link the SDK libraries only; no vendored/system raylib.

Device evidence (Ally `192.168.0.115`, S38 image `shell c3e87c5`):

- `/data/games/local.galaga` installed; shell log: `library: found 15 games`,
  `local.galaga/assets/icon.png` loaded.
- Launched over the trusted control socket (`LaunchGame` → `LaunchGameAck`,
  pid returned); the title and `STAGE 01` render at 4× fill.
- Screen geometry from screenshots: the 480×272 canvas covers 1920×1088 at 4×;
  the title screen spans x 8–1902 on the 1920 panel and the HUD red text sits at
  the left edge and centre (x≈80–160 and ≈800–1120). HUD rows reach screen y=0
  and the lives text ends above the last overscan row. The settled 20-column
  formation spans x 13–466 logical (52–1864 device) with 80 enemies, leaving clear horizontal and vertical gaps; a full
  formation is transient in normal play, so a temporary hold-formation build was
  used for the geometry screenshot.
- Frame pacing: `GALAGA_TARGET_FPS` defaults to 0 because `SetTargetFPS(60)` fights
  the 120 Hz backend swap and measured a steady 55.6 fps. The loop measures
  **119.9 fps render / 60 Hz logic**; the accumulator still advances at exactly
  60 updates/s.
- A scripted build (`GALAGA_START_SCENE=2`, `GALAGA_AUTOPLAY=3`,
  `GALAGA_RUN_SECONDS=25`) played to `DONE frames=1391 … stage=1 score=50
  lives=2` and exited cleanly. Audio initialized (`17 sounds + 6 tracks`) with
  no errors.

Parked (needs a human):

- Physical controller feel (D-pad/stick/A/B) and B-to-quit.
- Actual audio output (SFX + music quality).
- Suspend/resume over the real overlay/shell path and the lifecycle `TERMINATE`
  event (the terminate client uses SIGTERM, so only the code path matches the
  verified sample pattern).

Notes:

- `SetTargetFPS(60)` misbehaves with the 120 Hz backend swap; leave it at 0
  unless the compositor's pacing changes.
- The port remains an untracked local tree; the only repository change is the
  `.gitignore` entry.

**Closed:** 2026-12-05 (local-only; no shipped artifact).
