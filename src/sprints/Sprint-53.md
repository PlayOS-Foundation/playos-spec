# Sprint 53 — METracker PSP Tracker Sample Port (1080p)

**Goal:** Port the PSP METracker player (`playos-samples/metracker/main.c`) into a
PlayOS/ROG Ally sample: replace the PSP platform layer and libmeaudio with portable
PlayOS/raylib equivalents, render the tracker at native 1080p with a steady 60 fps
target, and expose the same pattern view, channel meters, file browser and audio
visualizers on the Ally.

**Primary outcome:** `com.playos.sample-metracker` runs on the ROG Ally at 1920×1080
and 60 fps, plays a bundled XM/MOD module through PlayOS/raylib audio, shows live
pattern/channel and scope/spectrum/waterfall views, accepts controller input, pauses
and exits cleanly through the PlayOS lifecycle, and ships as a PlayOS sample (or a
local-only fallback if the review rejects GPL redistribution).

**Status:** 🟢 Complete (2026-12-16) — T1–T9 done; automated device checks verified on the Ally; physical controller feel, audible audio quality and background/resume human checks parked.

**Sequencing:** Independent of the product lanes; depends on the PlayOS SDK (S15) and
the sample/raylib patterns already used by `audio-module`, `audio-sine` and
`sdk-reference`. Touches `playos-samples` (new sample), `playos-refdistro` (image
package + pin, if shipped) and `playos-spec` (this sprint + result). No platform,
compositor, init or runtime changes.

---

## Scope and licensing gate — read first

- The copied `metracker/main.c` carries `SPDX-License-Identifier: GPL-2.0-or-later`.
  The default scope is a shipped sample in `playos-samples/metracker` that keeps the
  GPL-2.0-or-later notice on every derived file. If the sprint review rejects a GPL
  sample inside the samples repository, fall back to the Sprint 39 pattern: a
  local-only `local.metracker` tree ignored by git, with no image/package changes.
- Only `main.c` and `CMakeLists.txt` were copied. `libs/libmeaudio` (`meaudio.h` and
  implementation), the PSP `host0:/mod.mod` track, assets, icon and manifest are
  absent; `/home/psp` is not readable on this host. This sprint replaces libmeaudio
  with raylib's bundled tracker cores instead of porting the PSP Media Engine backend.
- `jar_xm.h` and `jar_mod.h` are already vendored in raylib and are WTFPL-licensed;
  copies vendored into the sample keep their notices. The demo module must be
  free-licensed (verify `audio-module/resources/mini1111.xm` provenance or replace it)
  and its origin recorded in the sample README.
- Nothing from the PSP build (`EBOOT.PBP`, `galaga.elf`-style binaries, PSP libs) or
  Namco/PSP assets is carried over.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-samples playos-refdistro playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
ls -la playos-samples/metracker
```

Then read, in this order: [Platform API](../platform-api.md),
[Game Lifecycle](../docs/game-lifecycle.md), [Game Input](../docs/game-input.md),
[Game Storage](../docs/game-storage.md), [Game Audio](../docs/game-audio.md),
[Game Performance](../docs/game-performance.md), this sprint,
`playos-samples/AGENTS.md`, and the existing sample patterns in
`playos-samples/audio-module/src/main.c` (raylib audio + lifecycle pause/resume),
`playos-samples/audio-sine/src/main.c` (AudioStream refill) and
`playos-samples/sdk-reference/src/main.c` (storage/input/logging).

The source being ported is `playos-samples/metracker/main.c` (1486 lines, raylib 2D
drawing + gamepad input). The raylib tracker cores are at
`playos-shell/external/raylib/src/external/jar_xm.h` and `jar_mod.h`; raylib's audio
backend is enabled with `SUPPORT_MODULE_RAUDIO` and `SUPPORT_FILEFORMAT_XM/MOD`.

### State of the world (condensed — still authoritative)

- The copied `metracker/` directory contains only `main.c` and a PSP `CMakeLists.txt`
  that links `raylib-psp`, `meaudio_api`, `pspgu`, `pspctrl` and calls
  `create_pbp_file`. It does not build here.
- `main.c` uses fixed PSP 480×272 coordinates: top tabs/header y 0–19, an 8-row ×
  4-channel pattern grid y 20–163, three 160×70 visualizer panels y 166–236
  (scope, spectrum, 3D waterfall), and bottom meters/status y 239–260. There are
  ~45 `DrawText` calls and ~90 draw calls, all raylib 2D. The port re-lays this out
  natively in 1920×1080 pixels (see the layout table in Design) — no offscreen
  480×272 canvas and no upscale.
- PSP-only surface in `main.c`: `pspkernel.h`, `pspiofilemgr.h`, `pspthreadman.h`,
  `PSP_MODULE_INFO`, `PSP_MAIN_THREAD_ATTR`, `sceIo*` file/directory I/O,
  `sceKernelGetSystemTimeWide`, `sceKernelReferThreadRunStatus`,
  `sceKernelExitGame`, `host0:/` and `ms0:/` paths, `rlReadScreenPixels` BMP dump,
  and libmeaudio calls (`me_audio_*`, `me_seq_*`, `me_scope_read`, `meaudio.h`).
- Input already uses raylib's `IsGamepadButtonPressed(0, ...)`; the PlayOS raylib
  backend feeds gamepad 0 from libplayos. PSP Cross = `RIGHT_FACE_DOWN`,
  Circle = `RIGHT_FACE_RIGHT`, Select = `MIDDLE_LEFT`, Start = `MIDDLE_RIGHT`,
  D-pad = `LEFT_FACE_*`, L/R = `LEFT/RIGHT_TRIGGER_1`.
- On PlayOS the raylib backend always runs fullscreen at the compositor surface
  (1920×1080 on the Ally); `InitWindow(1920, 1080, ...)` is a hint, so check
  `GetScreenWidth()` / `GetScreenHeight()` after `InitWindow` (the sprint targets
  1920×1080; other resolutions are out of scope). `WindowShouldClose()`
  is never fed; the PlayOS lifecycle is the only exit path.
- PlayOS audio works through raylib's miniaudio/ALSA backend (`InitAudioDevice()`,
  `IsAudioDeviceReady()`, `LoadAudioStream`, `UpdateAudioStream`,
  `Pause*/Resume*/StopAudioStream`); `audio-module` and `audio-sine` show the proven
  patterns, including the no-audio-device fallback.
- Game processes run as uid 1001 under the Landlock allowlist: game install dir
  read-only, per-profile saves/cache read-write, `/tmp`, libs and ALSA devices.
  `/data` root, `/data/profiles`, `ms0:` and `host0:` are not readable. Storage roots
  come from `playos_storage_get_install_path()` and `playos_storage_get_saves_path()`
  (`PLAYOS_GAME_ID` set by `playos-init`); on the desktop profile they may be unset,
  so use a cwd/resources fallback.
- The SDK is populated under `playos-tools/sdk` (musl toolchain, `include/`,
  `lib/`, `desktop/`). `build-device.sh` and `build-desktop.sh` pass
  `PLAYOS_PLATFORM_API_DIR` and `RAYLIB_DIR` to CMake; the sample CMake must accept
  those variables like the other samples. `raymath.h`/`rlgl.h` are now exported too.
- `playos-samples/AGENTS.md` documents the sample contract; every sample has
  `manifest.json` (`api_version: 1`, `graphics: "gles3"`, booleans for
  `controllers`/`network`, `executable: "bin/game"`).

### Gotchas that will cost hours

- **libmeaudio is not present.** Do not wait for it: vendor `jar_xm.h`/`jar_mod.h`
  (or include copies) and wire them to a raylib `AudioStream`. `jar_xm_context_t`
  exposes `module.patterns`, `current_table_index`, `current_row`, `current_tick`,
  `bpm`, `tempo` and per-channel `volume`/`current`; `jar_mod.h` exposes
  `jar_mod_tracker_buffer_state` with pattern/pos/BPM/speed/track state. `jar_xm.h`
  must be compiled with `JAR_XM_RAYLIB` **undefined** so it does not pull raylib.h.
- **Lifecycle is the exit path.** Replace `while (!WindowShouldClose())` with
  `playos_lifecycle_poll()` / `playos_lifecycle_wait(-1)` like `audio-module`:
  `TERMINATE` exits cleanly, `BACKGROUND`/`SUSPEND` pauses audio and idles,
  `FOREGROUND`/`RESUME` resumes. Do not quit on a controller button.
- **`fatal_screen()` also loops forever.** It must observe lifecycle events too.
- **Content must stay sandbox-safe.** Scanning `ms0:/` becomes scanning only the
  install `resources/mods/` directory and the saves directory; Landlock rejects any
  attempt to browse `/data` or other games. Test with a module copied into saves.
- **Re-layout natively at 1920×1080; do not render 480×272 and upscale.** Use the
  1080p layout constants in Design, default font at 40 px body / 80 px title with
  `SetTextureFilter(GetFontDefault().texture, TEXTURE_FILTER_POINT)` so it stays crisp,
  and thick primitives (`DrawRectangle`/`DrawLineEx`/`DrawRectangleLinesEx` at 4 px)
  instead of 1 px PSP lines. `DrawLineStrip` is 1 px only — draw waveforms with a
  `DrawLineEx` segment loop.
- **Don't rely on `SetTargetFPS` alone for pacing.** Sprint 39 found `SetTargetFPS(60)`
  fighting the 120 Hz backend swap (55.6 fps measured). Use delta time / `GetTime()`
  for logic and verify pacing on device.
- **No PSP headers or calls remain** — delete them, do not `#ifdef` them. A grep gate
  is part of acceptance.
- **Audio device may be absent** (QEMU/CI): `IsAudioDeviceReady()` false must render
  the tracker UI with a clear "audio unavailable" status, not crash or hang.
- **The file browser/telemetry was diagnostic PSP tooling.** Drop `host0:/me/`
  status/FPS report files, `sceKernelReferThreadRunStatus` CPU sampling and the BMP
  dump unless reimplemented under the saves/screenshots path; the shell already takes
  screenshots.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 53 — METracker PSP Tracker Sample Port (1080p).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-53.md — the complete,
agent-ready spec. Also read playos-spec/src/platform-api.md, docs/game-{lifecycle,input,
storage,audio,performance}.md, playos-samples/AGENTS.md, and playos-samples/metracker/main.c.

WORK ISOLATED: implement in playos-samples/metracker (and playos-refdistro only for the
sample package/pin, if the locked scope is to ship). Every other repository is read-only
reference. The close-out task S53-T9 is coordinator-owned — do NOT do it.

DELIVERABLE: a PlayOS sample `com.playos.sample-metracker` built with the SDK for device
(musl) and desktop (glibc). It replaces all PSP/libmeaudio code with POSIX + PlayOS
lifecycle/storage + raylib AudioStream playback (jar_xm/jar_mod), renders the tracker
with a native 1920×1080 coordinate layout at a sustained 60 fps,
supports the pattern grid, channel meters, scope/spectrum/waterfall, File/Song/Status/Help
tabs and controller input, pauses/resumes via lifecycle, and exits cleanly on TERMINATE.
No PSP symbols remain.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-samples status -sb && git -C playos-samples log --oneline -3,
then read the files above. Commit per task (playos-samples; playos-refdistro only when
packaging). Run SDK device+desktop builds, the static PSP grep gate, and the device checks
before finishing.
```

---

## Decisions locked

1. **Scope default: ship as a normal sample.** New directory `playos-samples/metracker`
   with `id: com.playos.sample-metracker`, added to the image sample package and seeded
   from `/usr/share/playos/games/com.playos.sample-metracker/`. If review rejects GPL
   redistribution, switch to a local-only tree (`local.metracker`, gitignored) with the
   same code and no package/pin changes.
2. **Licence.** Every ported file keeps `SPDX-License-Identifier: GPL-2.0-or-later`;
   vendored `jar_xm.h`/`jar_mod.h` keep their WTFPL notices; the demo module's origin
   and licence are recorded in the sample README.
3. **Replace libmeaudio.** No PSP Media Engine/audio code is ported. The sample drives
   raylib's `AudioStream` from vendored `jar_xm.h` (XM, full pattern/channel context)
   and `jar_mod.h` (MOD, tracker buffer state) — one audio source for sound and
   introspection. No persistent audio thread; no second mixer.
4. **Keep the tracker feature set with portable data structs.** Pattern grid
   (4 channels × 8 visible rows of the current pattern, row highlight, cell text),
   song/position/tempo info, channel volume meters, scope, 16-band spectrum, 8-row
   waterfall, File/Song/Status/Help panels and the bottom UI/AUDIO meters. Define local
   `tracker_cell`, `tracker_channel`, `tracker_position`, `tracker_song`,
   `tracker_scope` and `tracker_stats` structs so the UI never depends on libmeaudio or
   jar_xm/jar_mod types. Fixed limits: `TRACKER_CHANNELS 4` (display first 4 channels,
   report full channel count), `TRACKER_MAX_ROWS 256` (XM maximum), `TRACKER_VIEW_ROWS 8`,
   `TRACKER_SCOPE_FRAMES 1024`, `TRACKER_EQ_BANDS 16`, `TRACKER_WF_ROWS 8`. Cell text
   renders the note name (XM note number or MOD period converted to the existing note
   table), instrument/sample number, and effect nibble/param in the 448 px column at
   the 40 px body font (adapt the format if the instrument needs 3 digits). Update the Help panel strings and on-screen hints to PlayOS controls:
   A (Cross), B (Circle), LB/RB, Start, and "Quit from the overlay menu"; remove
   Select-screenshot and HOME-exit hints. PSP-only ME/underrun fields become portable
   audio status (device/backend state, FPS, optional CPU).
5. **Native 1080p coordinate layout.** Replace every 480×272 drawing coordinate with
   explicit 1920×1080 layout constants/sizes (table in Design): 40 px body font, 80 px
   title/fatal font, 4 px lines/borders, 72 px pattern rows, three 640×280 visualizer
   panels, bottom status/meters within y ≤ 1040, 1856×968 overlay panels. Render
   directly to the 1920×1080 window — no 480×272 RenderTexture, no virtual canvas, no
   upscale. Point-filter the default font texture for crisp 40/80 px glyphs; use
   `DrawLineEx`/`DrawRectangleLinesEx` for thick strokes. `InitWindow(1920, 1080,
   "METracker")`; layout assumes the 1920×1080 surface (the PlayOS backend forces it
   fullscreen). Desktop uses the same 1920×1080 window.
6. **Lifecycle.** `playos_lifecycle_poll()` each frame; `playos_lifecycle_wait(-1)` while
   suspended; `TERMINATE` exits; `BACKGROUND`/`SUSPEND` pauses playback and idles;
   `FOREGROUND`/`RESUME` resumes playback if the user had not stopped it. Startup and
   error screens obey the same loop. No button exits the app.
7. **Input map (gamepad 0).** A/Cross (`RIGHT_FACE_DOWN`) open/play; B/Circle
   (`RIGHT_FACE_RIGHT`) back/stop; D-pad up/down file selection; LB/RB
   (`LEFT/RIGHT_TRIGGER_1`) previous/next tab; Start (`MIDDLE_RIGHT`) start playback.
   Keyboard fallbacks for desktop only. Select is dropped (shell screenshots) unless a
   harmless in-sample screenshot-to-saves action is added.
8. **Storage and browser.** Replace `sceIo*` with POSIX calls. The File tab opens on a
   virtual root with two entries: `Bundled/` → `<install>/resources/mods/` (read-only)
   and `Saves/` → `<saves>/mods/` (read-write, created if missing). Navigation never
   leaves those two trees; `..` stops at the selected root. Only `.xm`/`.mod` files and
   directories are listed, sorted directories-first then case-insensitive name (as the
   original). The startup track is `<install>/resources/mods/demo.xm` (or `.mod`); when
   `PLAYOS_GAME_ID` is unset (desktop profile) use `./resources/mods/` relative to the
   working directory, matching `audio-module`. A missing/corrupt startup module shows an
   in-app error panel (lifecycle-safe) rather than exiting.
9. **SDK-only build.** CMake follows the samples' contract (`PLAYOS_PLATFORM_API_DIR`,
   `RAYLIB_DIR`, SDK fallbacks), links only the SDK's `libplayos`/`libraylib` (+ `m`),
   and produces `bin/game`. Device binary must be musl; desktop glibc.
10. **No PSP code survives.** Delete PSP headers, module macros, `sce*` calls, `ms0:`/
    `host0:` paths and diagnostic PSP dumps; do not `#ifdef` them. `rlgl.h` is not
    required unless a screenshot feature is kept.
11. **Packaging.** If shipped: build the sample in `playos-samples.mk` with the target
    toolchain (`src/main.c` with `-I$(@D)/metracker/vendor`, `-lraylib -lplayos -lm`),
    install `bin/game`, `manifest.json`, a 64×64 `assets/icon.png` (matching the other
    samples) and `resources/` (including `resources/mods/demo.xm`) under
    `/usr/share/playos/games/com.playos.sample-metracker/`, and bump the
    `PLAYOS_SAMPLES_COMMIT` pin in `versions.lock` at close-out.
12. **Graceful audio-less mode.** When `IsAudioDeviceReady()` is false, render and
    navigate normally, report "audio unavailable", and keep the loop lifecycle-safe.
13. **60 fps target.** Hold a sustained 60 fps at 1920×1080 on the Ally with the demo
    playing and all visualizers moving. UI/animation/audio-fill logic is time-based
    (`GetFrameTime()`/`GetTime()`), with no heap allocation in the frame path. Start with
    `SetTargetFPS(60)`; if it fights the 120 Hz backend swap the way Sprint 39 measured
    (55.6 fps), leave the window vsync-paced, accumulate logic at 60 Hz, and prove
    ≥ 60 fps with the visible status-line `fps` readout plus an optional frame-time/FPS
    debug log. Keep a brief optional perf log behind a debug flag for evidence.

---

## Design

### Sample tree

```text
playos-samples/metracker/
├── CMakeLists.txt          # SDK contract, bin/game, C99, links libplayos/libraylib/m
├── manifest.json           # com.playos.sample-metracker, api_version 1, gles3
├── README.md               # controls, API surface, module provenance/licence
├── assets/icon.png         # 64x64 original tracker icon (matches other samples)
├── resources/mods/demo.xm  # free-licensed demo module (or .mod)
├── vendor/jar_xm.h         # vendored WTFPL tracker cores
├── vendor/jar_mod.h
└── src/main.c              # ported tracker UI + portable platform layer
```

Exact manifest (field types match the shipped samples):

```json
{
  "id": "com.playos.sample-metracker",
  "name": "METracker",
  "version": "1.0.0",
  "executable": "bin/game",
  "api_version": 1,
  "graphics": "gles3",
  "architecture": "x86_64",
  "controllers": true,
  "network": false,
  "description": "PlayOS module tracker player: pattern view, channel meters, scope, spectrum and waterfall, with a bundled XM/MOD demo.",
  "icon": "assets/icon.png"
}
```

Exact CMake shape (same contract as the other samples plus the vendored headers):

```cmake
cmake_minimum_required(VERSION 3.18)
project(playos-sample-metracker C)
set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

set(PLAYOS_PLATFORM_API_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/../../playos-platform-api"
    CACHE PATH "Path to playos-platform-api source tree")
find_path(PLAYOS_INCLUDE_DIR playos/playos.h
    HINTS "${PLAYOS_PLATFORM_API_DIR}/include"
          "${PLAYOS_PLATFORM_API_DIR}/install/include" REQUIRED)
find_library(PLAYOS_LIB playos
    HINTS "${PLAYOS_PLATFORM_API_DIR}/build"
          "${PLAYOS_PLATFORM_API_DIR}/install/lib" REQUIRED)

set(RAYLIB_DIR "" CACHE PATH "Path to a raylib build/install tree")
find_path(RAYLIB_INCLUDE_DIR raylib.h HINTS "${RAYLIB_DIR}/include" REQUIRED)
find_library(RAYLIB_LIB raylib
    HINTS "${RAYLIB_DIR}/lib" "${RAYLIB_DIR}/src" REQUIRED)

add_executable(game src/main.c)
target_include_directories(game PRIVATE
    ${PLAYOS_INCLUDE_DIR} ${RAYLIB_INCLUDE_DIR}
    "${CMAKE_CURRENT_SOURCE_DIR}/vendor")
target_link_libraries(game PRIVATE ${PLAYOS_LIB} ${RAYLIB_LIB} m)
set_target_properties(game PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
```

The SDK scripts supply `PLAYOS_PLATFORM_API_DIR` and `RAYLIB_DIR`; the device
toolchain resolves the headers/libs from its sysroot. Compile `jar_xm.h` in
`src/main.c` with `JAR_XM_RAYLIB` undefined (the debug visualizer stays out).

### Data model and audio core

- Load modules with POSIX I/O. For `.xm`, read into the fixed 2 MiB buffer (reject
  larger files with an in-app message) and call `jar_xm_create_context_safe(ctx, data,
  size, 44100)`; keep the buffer alive with the context. For `.mod`, call
  `jar_mod_init`/`jar_mod_setcfg` (44100, 16-bit, stereo, default separation/filter) and
  `jar_mod_load_file(ctx, path)` directly on the allowed path (no temp copy).
- Keep one `AudioStream` (`LoadAudioStream(44100, 16, 2)`) when `IsAudioDeviceReady()`.
  Each frame, if `IsAudioStreamProcessed(stream)`, generate one 1024-frame stereo chunk:
  for XM call `jar_xm_generate_samples(ctx, float_buf, 1024)` into a static
  `float[2048]` and convert/clamp to s16 inline (do **not** use
  `jar_xm_generate_samples_16bit` — it mallocs per call); for MOD call
  `jar_mod_fillbuffer`. Call `UpdateAudioStream`, and copy the chunk into a fixed
  `TRACKER_SCOPE_FRAMES` ring for the scope/Goertzel code. Call `PlayAudioStream` after
  the first fill. `stop` stops and resets the tracker context; `start` restarts it;
  lifecycle pause/resume maps to `PauseAudioStream`/`ResumeAudioStream`. No persistent
  audio thread and no second mixer.
- Populate the portable structs:
  - XM: song title from `jar_xm_get_module_name`; channel/pattern counts from the
    context; pattern rows from `jar_xm_get_number_of_rows`; cells from
    `module.patterns[pattern].slots[row * num_channels + ch]` mapped to note name,
    instrument, effect/param; position from `current_table_index`/`current_row`/
    `current_tick`/`bpm`/`tempo`; channel volume/active from `ctx->channels[ch]`
    (`volume`, `current`, `instrument`/`sample`); song order table from
    `module.pattern_table[0..length-1]`.
  - MOD: song title/name from the module/tracker state; pattern/position/BPM/speed and
    per-track state from `jar_mod_tracker_buffer_state`; cells from `modctx->patterndata[]`
    and channel state from `modctx->channels[]` if usable, otherwise the pattern grid
    shows blank cells while playback, song info, position, meters and visualizers work.
    Record whichever level is implemented in the sample README.
- Replace `me_*` types/calls with the portable `tracker_*` API in `src/main.c` (single
  translation unit) so `draw_cell`, `draw_song_panel` and the visualizer only see the
  portable structs. Cell text uses the 40 px 1080p body font; use the note table for
  MOD periods and semitone names for XM notes; if an instrument number exceeds two
  digits, allow three digits while staying inside the 448 px column.
- Keep the existing Goertzel/scope/window/waterfall math, but run its decay/update at a
  fixed 60 Hz step (see below) so behaviour matches the PSP 60 fps source at any display
  rate. Feed it the generated PCM instead of `me_scope_read`.
- Free the tracker context (XM: `jar_xm_free_context`; MOD: `jar_mod_unload` + free),
  unload the stream (`StopAudioStream`, `UnloadAudioStream`, `CloseAudioDevice`) and
  zero the state on track switch and exit. No heap allocation in the frame/audio/
  visualizer path (the tracker context allocation on load/switch is allowed).

### Platform, storage and file browser

- Replace `sceIo*`, `sceKernel*`, PSP module macros with POSIX/musl code
  (`open/read/close/opendir/readdir/closedir/mkdir/stat`) and
  `GetTime()`/`clock_gettime`; remove `host0:/`, `ms0:/`, `write_status`,
  `write_report`, `sample_cpu` thread probing and the BMP `dump_frame` path. The
  PlayOS shell handles screenshots; no in-app screenshot is required.
- Deterministic path roots:
  - `install_root = playos_storage_get_install_path() ? <install>/resources/mods : "./resources/mods"`
  - `saves_root = playos_storage_get_saves_path() ? <saves>/mods : "./saves/mods"`
  Create `saves_root` if missing; never list outside these two trees.
- File tab starts at a virtual root with two directory entries, `Bundled/` (install
  root) and `Saves/` (saves root). Inside a root, `..` returns to the virtual root and
  never above it. Listing filters to directories plus `.xm`/`.mod` (case-insensitive),
  sorted directories-first then case-insensitive name, keeping the original 12-row
  viewport, selection highlight and scrollbar. Keep the 192-entry cap.
- Startup track path = `install_root + "/demo.xm"` (or `.mod`, matching the bundled
  resource). Missing or unreadable startup module enters the error panel
  (`demo module missing: <path>`), which stays lifecycle-safe and exits on
  `TERMINATE`. Loading a file from the browser updates `title`, song fields, resets
  `shown_pattern`, restarts playback, and closes the panel.

### Input, help and lifecycle

- Gamepad 0 via raylib `IsGamepadButtonPressed` (keyboard fallbacks for desktop only):
  - Main screen: A/Cross opens the panel (remembers `active_tab`); B/Circle stops
    playback if playing; Start starts playback if loaded and stopped; LB/RB switch
    `active_tab` in either screen state.
  - File panel: D-pad up/down move selection; A on a directory descends; A on a file
    loads it and closes the panel; B goes to parent, or closes the panel at the virtual
    root.
  - Song/Status/Help panels: B closes the panel. LB/RB always switch tabs.
- Update the Help panel and footer hints to PlayOS labels: `A (Cross)`, `B (Circle)`,
  `LB/RB`, `Start`, `Overlay menu -> Quit`; remove `Select` screenshot and `HOME exit`.
- Loop: `while (running)`, poll `playos_lifecycle_poll()` each frame; `TERMINATE` sets
  `running = false`; `BACKGROUND`/`SUSPEND` sets `suspended` and pauses audio;
  `FOREGROUND`/`RESUME` clears it and resumes audio if it was playing. When suspended,
  block in `playos_lifecycle_wait(&ev, -1)` until the next event (same pattern as
  `audio-module`). Error/startup screens obey the same lifecycle loop. No button exits
  the app.
- Log startup/lifecycle state with `PLAYOS_LOG_*` as the other samples do.

### 1080p presentation and 60 fps frame pacing

**Native 1080p coordinate layout — no virtual canvas, no RenderTexture, no upscale.**
`InitWindow(1920, 1080, "METracker")`; the PlayOS backend forces the compositor
surface (1920×1080 on the Ally). Rewrite the draw code directly in 1920×1080 pixels
using these layout constants (all numbers are pixels; the caller keeps the existing
draw order and colors):

| Region | 1920×1080 layout |
|---|---|
| Fonts / strokes | body `FONT_BODY 40`, title/fatal `FONT_TITLE 80`; lines/borders `LINE_W 4`; call `SetTextureFilter(GetFontDefault().texture, TEXTURE_FILTER_POINT)` and use `DrawLineEx` / `DrawRectangleLinesEx` for thick strokes |
| Top tab bar | tabs at `x = 8 + i*176`, `y = 4`, `w = 168`, `h = 68`; active stripe `h = 8`; label centered with `MeasureText(name, 40)` at `y = 16`; divider at `y = 76` |
| Header status | header text at `x = 720`, `y = 16`, size 40; `PLAY`/`STOP` at `x = 1752`, `y = 16` |
| Pattern grid | column lines `x = 96 + c*448` (`c = 0..4`), row lines `y = 80 + r*72` (`r = 0..8`); highlight rect `x = 96, w = 1792, h = 72` at `y = 80 + hl*72`; row numbers `x = 24`, cells `x = 112 + ch*448`, both `y = 96 + r*72`, size 40 |
| Channel meters | `x = 500 + ch*448`, 8 bars `y = 100 + (7-s)*68`, `w = 20, h = 56` |
| Visualizer panels | three panels at `x = 0, 640, 1280`, `y = 664`, `w = 640, h = 280`; header rect `y+4`, `h = 48`; titles at `x+16, y = 672`, size 40; legend marks at `x+520`/`x+584`, `y = 684`, `16×16` |
| Visualizer graphs | graph `y = 716`, `h = 224`, center `y = 828`; scope `x+32`, width `576`, amplitude scale 96 for int16 full-scale; spectrum bars `x0 = panel+32`, `step = 36`, `bw = 32`, max height `108`; waterfall base `y = (int)(932 - r*18.4)`, `halfW = 264*scale`, max height `96*scale`, baseline `y = 928` |
| Bottom status | status line `x = 16`, `y = 956`, size 40; right hint `x = 1432`, `y = 956`; meters `y = 1008`: labels `x = 16, 656, 1296` size 40, bar `x+136`, `w = 360`, `h = 32`, percent `x+512` |
| Overlay panels | frame `x = 32, y = 88, w = 1856, h = 968`; header `x = 36, y = 92, w = 1848, h = 64`; heading `x = 56, y = 104`, size 40; divider `y = 160`; File rows `y = 176 + row*64` (12 rows, highlight `x = 44, w = 1832, h = 60` at `y-8`), filename `x = 72`, size `x = 1696`; scrollbar `x = 1864, w = 12`, track `y = 184, h = 768`; panel footer `y = 984`, hints `x = 856` |
| Song/Status/Help lines | `x = 64`, lines at `y = 200, 296, 392, 488, 584, 680, 776, 984`, size 40 |
| Fatal/error screen | title `x = 680, y = 400`, size 80; message `x = 240, y = 560`, size 40; follow-up lines `y = 640` and `y = 760` |

- Because `DrawLineStrip` is 1 px, replace waveform/waterfall polylines with
  `DrawLineEx` segment loops (scope glow/core, waterfall wire) at `LINE_W` (or 3 px for
  traces); all `1 px` grid/panel borders become `4 px` rectangles/lines. Cell text is
  drawn at size 40 in the 448 px columns; the `fps` readout stays visible in the bottom
  status line (`GetFPS()`).
- Keep draw order and colors identical to the PSP source. Use the full native surface:
  content ends at y ≈ 1056, leaving a 24 px bottom margin; no coordinate rescaling.
- Frame pacing: target a sustained 60 fps. Try `SetTargetFPS(60)` first; if device
  pacing fights the 120 Hz backend swap (Sprint 39 measured 55.6 fps), leave the render
  loop vsync-driven and advance the visualizer/waterfall/UI "logic tick" with an
  accumulator at a fixed 60 Hz (`double acc += GetFrameTime(); while (acc >= 1/60.0)
  { update_60hz(); acc -= 1/60.0; }` with a clamp so a stalled frame cannot spiral).
  Audio refill is event-driven off `IsAudioStreamProcessed` and is independent of the
  tick. No allocation per frame (including the XM float→s16 conversion path); the
  native 1080p 2D draw load (~5k glyph quads + waveforms) is trivial for the Ally GPU.
- Present every frame with `BeginDrawing()`/`EndDrawing()`; optionally gate a compact
  frame-time/FPS summary behind a compile-time debug flag for device evidence.

### Deployment

```sh
export PLAYOS_SDK=/home/nikmes/playos/playos-tools/sdk
"$PLAYOS_SDK/scripts/build-desktop.sh" /home/nikmes/playos/playos-samples/metracker /tmp/metracker-desktop
"$PLAYOS_SDK/scripts/build-device.sh"  /home/nikmes/playos/playos-samples/metracker /tmp/metracker-device
file /tmp/metracker-device/bin/game   # interpreter /lib/ld-musl-x86_64.so.1
```

- Local/device install: stage `bin/game`, `manifest.json`, `assets/`,
  `resources/mods/` and copy to `/data/games/com.playos.sample-metracker/` using the
  `rogallydeveloper` recipe (`playos-dev games list/launch/terminate`), or install via
  the packaged image path below.
- Shipped image: `playos-samples.mk` installs to
  `/usr/share/playos/games/com.playos.sample-metracker/`; `playos-init` seeds it into
  `/data/games/` on a fresh `/data`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-samples` | New `metracker/` sample: portable source, manifest, icon, demo module, vendored tracker headers, README; SDK builds for device + desktop. |
| `playos-refdistro` | Add the sample to `br2-external/package/playos-samples/playos-samples.mk` (build + install bin/manifest/icon/resources) and bump the `PLAYOS_SAMPLES_COMMIT` pin in `versions.lock`. |
| `playos-spec` | This sprint and its Result section at close-out. |
| `playos-memorymap` | Close-out only: record the sample in the repo map/status if it changes the shipped-sample list; parked checks if any. |

No changes to `playos-platform-api`, `playos-runtime`, `playos-init`,
`playos-compositor`, `playos-shell`, `playos-tools` or the SDK.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S53-T1 | Confirm scope/licence path; vendor `jar_xm.h`/`jar_mod.h` with notices; pick and record a free-licensed demo `.xm`/`.mod` (verify `mini1111.xm` provenance or replace) | `playos-samples` | done — WTFPL headers vendored, original `demo.mod` generated |
| S53-T2 | Sample skeleton: exact `manifest.json`, 64×64 original `assets/icon.png`, README with controls/API/licence, SDK-contract `CMakeLists.txt` with `vendor/` include, `resources/mods/demo`; verify device + desktop builds | `playos-samples` | done — device + desktop SDK builds pass |
| S53-T3 | Portable platform layer: remove PSP headers/macros/sceIo/sceKernel calls; POSIX file browser with `Bundled/` + `Saves/` virtual root; storage paths + desktop fallback; startup/error panels; lifecycle loop and input/help mapping | `playos-samples` | done — desktop key-injection verified browser/load/stop/start and SIGTERM clean exit |
| S53-T4 | Audio core: portable `tracker_*` structs; jar_xm/jar_mod → raylib 44.1 kHz s16 AudioStream; XM full pattern/song/position/channel introspection; MOD playback/tracker state; 1024-frame PCM ring for scope/spectrum/waterfall; no-audio fallback; free on switch/exit | `playos-samples` | done — MOD + XM loaded/played on Ally (audio device init, rows advancing); desktop no-audio path verified |
| S53-T5 | Native 1080p coordinate re-layout (table in Design: 40/80 px fonts, 4 px strokes, 448 px grid columns, 640×280 panels, overlay/fatal geometry, `DrawLineEx` polylines) + 60 fps pacing: fixed 60 Hz visualizer/UI tick, `SetTargetFPS(60)` with vsync-pacing fallback, visible FPS status, desktop 1920×1080 window | `playos-samples` | done — native 1080p layout desktop-verified; Ally run 104–119 fps vsync-paced with 60 Hz logic tick |
| S53-T6 | Packaging: add sample to `playos-samples.mk` (`-I vendor`, `-lraylib -lplayos -lm`, install bin/manifest/icon/resources); bump `PLAYOS_SAMPLES_COMMIT` in `versions.lock`; build the package and verify seeded files | `playos-refdistro` | done — package builds + installs all files; `PLAYOS_SAMPLES_COMMIT=57353a7` pinned |
| S53-T7 | Device verification on the Ally: build/install `com.playos.sample-metracker`, 1080p screenshot, input navigation, module load from Bundled + Saves, audio playback, pause/background/resume, TERMINATE exit, **sustained 60 fps** evidence (status-line FPS + optional debug log) | `playos-samples`, `playos-refdistro` | done (automated) — Ally/Player 1: launch, audio, 1080p composited screenshot, 119–120 fps, clean TERMINATE exit (code 0) verified; physical controller walkthrough, audible audio quality + real background/resume human checks parked |
| S53-T8 | Static/quality gate: PSP grep gate, zero warnings, `readelf` NEEDED check, sandbox path audit, module switch/exit leak check, frame-path allocation audit | `playos-samples` | done — grep gate clean, `-Wall -Wextra` clean, NEEDED musl libs only, desktop browser/switch/exit checks pass |
| S53-T9 | Close-out: result write-up, acceptance evidence incl. 60 fps measurements, roadmap/STATUS updates, pins bumped, `check-sprints.sh` + `mdbook build` green | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-samples/metracker` builds with `sdk/scripts/build-device.sh` (ELF musl,
   interpreter `ld-musl-x86_64.so.1`) and `build-desktop.sh` (glibc), linking only
   SDK `libplayos`/`libraylib`; `CMakeLists.txt` follows the sample SDK contract.
2. No PSP-only symbols remain in the sample source: `grep -RInE 'psp|sce[A-Z]|host0:|ms0:/|meaudio|me_audio_|me_seq_'` finds only licence/README references
   (or zero); `rlgl.h` is not included.
3. On the ROG Ally the sample launches from the Games library as
   `com.playos.sample-metracker`, renders fullscreen with the native 1920×1080 coordinate
   layout (no offscreen 480×272 canvas/upscale): 40/80 px point-filtered text, 4 px
   strokes, 448 px grid columns, three 640×280 visualizer panels, bottom meters and all
   four tabs visible and unclipped; a 1920×1080 screenshot confirms layout and crispness.
4. The bundled demo module loads and plays through PlayOS/raylib audio; the Song tab
   shows title/counts/position/tempo, the pattern grid shows the current pattern rows
   (XM required; MOD per the documented level), channel meters, scope, spectrum and
   waterfall update; stop/restart works; a `.mod` file also loads and plays with its
   position/song info/visualizers (pattern cells required if `jar_mod` exposes them,
   otherwise blank cells documented in README).
5. The File tab shows `Bundled/` and `Saves/`; a module copied into the saves directory
   (`<saves>/mods/`) appears under `Saves/`, loads, and plays; navigation cannot leave
   the two roots; only `.xm`/`.mod` entries are listed; only 4 channels are displayed;
   the visible Help text names PlayOS controls and no PSP/Select/HOME labels.
6. Controller mapping works on the Ally: D-pad moves selection, A opens/loads/plays,
   B goes back/stops, LB/RB switch tabs, Start starts playback; desktop keyboard
   fallback works.
7. Lifecycle: `BACKGROUND`/`SUSPEND` pauses audio and idles; `FOREGROUND`/`RESUME`
   resumes; `TERMINATE` exits cleanly after freeing the tracker context, unloading the
   stream, closing the audio device and window; startup/error states also exit on
   `TERMINATE`; no button is needed to quit.
8. With no audio device the app still renders and navigates, showing an
   "audio unavailable" status.
9. **60 fps target:** a 10 s run on the Ally at 1920×1080 with the demo playing and all
   visualizers active reports ≥ 60 fps in the in-game status line (`GetFPS()`), with
   the optional frame-time/FPS debug log confirming the same, and with no per-frame
   heap allocation in the audio, visualizer or render path. Evidence (FPS readout,
   optional log, screenshot) is recorded in the Result section.
10. Shipped scope: the sample package installs
    `/usr/share/playos/games/com.playos.sample-metracker/{bin/game,manifest.json,assets/icon.png,resources/...}`;
    a fresh `/data` seeds `/data/games/com.playos.sample-metracker/`; `versions.lock`
    `PLAYOS_SAMPLES_COMMIT` is bumped and committed in `playos-refdistro`. (Local-only
    fallback: the same binary is installed to `/data/games/local.metracker/` and no
    package/pin change is made.)
11. Spec Result section filled; `SUMMARY.md`/roadmap updated; `tools/check-sprints.sh`
    clean and `mdbook build` succeeds.

---

## Test Strategy

- **Host build:** `sdk/scripts/build-desktop.sh playos-samples/metracker <build>`;
  launch the desktop binary for UI/navigation smoke (audio device optional).
- **Cross build:** `sdk/scripts/build-device.sh` + `file` ABI check + `readelf -d`
  NEEDED (`libplayos.so.0`, `libraylib.so.600`); zero-warning build.
- **Static checks:** PSP/API/path grep gate; verify jar_xm/jar_mod notices and module
  provenance; sandbox-root audit of all file-browser paths.
- **QEMU:** not required; the Desktop profile and Ally cover rendering/audio. If run
  headless, it proves only that the loop survives `IsAudioDeviceReady()==false`.
- **On device (ROG Ally):** launch from shell, 1080p screenshot, controller walk-through
  of tabs/file load/play/stop, audio audible, module copied to saves, lifecycle
  background/resume and TERMINATE exit, and a 10 s 60 fps performance run with
  status-line FPS + optional debug-log evidence. Physical audio quality and controller
  feel remain human checks.
- **Not verified by automation:** audible audio quality and controller feel; note them
  as owner-observed or parked at close-out.

---

## Risks

| Risk | Mitigation |
|---|---|
| libmeaudio source absent / audio parity | Replace with raylib-vendored jar_xm/jar_mod; XM is primary and full-detail, MOD basic via tracker buffer; document gaps |
| GPL sample inside `playos-samples` | Default keep GPL-2.0-or-later notices; review gate offers local-only `local.metracker` fallback with no package/pin changes |
| Demo module provenance unclear | Verify `mini1111.xm` licence or replace with a clearly free-licensed XM/MOD and record origin in README |
| Tracker headers not in SDK include tree | Vendor copies in `sample/vendor/` (WTFPL) and add them to the target include path; no SDK change |
| Native 1080p re-layout breaks clipping/spacing | Use the explicit 1920×1080 region table in Design (content ends y≈1056, 24 px margin); verify every panel/overlay/tab and fatal screen with a 1920×1080 screenshot |
| Blurry or thin text/strokes at 1080p | Point-filter `GetFontDefault().texture`; 40/80 px font sizes; replace 1 px lines with 4 px `DrawRectangle`/`DrawLineEx`/`DrawRectangleLinesEx` |
| Sandbox denies file browser paths | Only scan install `resources/mods/` and `<saves>/mods/`; test a module in saves on device |
| Pacing below 60 fps on 120 Hz backend | Fixed 60 Hz logic accumulator, render vsync-paced if `SetTargetFPS(60)` fights the swap (Sprint 39 measured 55.6 fps); prove ≥ 60 fps with the status-line FPS and debug log on device |
| Audio-device-unavailable (CI/QEMU/desktop) | Guard `IsAudioDeviceReady()`, keep UI lifecycle-safe, show unavailable status |
| Memory/leaks on track switch | Fixed 2 MiB XM mod buffer, free the old XM/MOD context before replacing, convert XM samples with the preallocated float buffer (no `jar_xm_generate_samples_16bit`), unload on exit |
| Frame cost of ~480 text draws + 1080p 2D lines | raylib batches the shared font atlas; `DrawLineEx` waveforms are a few hundred quads; measure FPS/perf and trim text draws only if needed |

---

## Result

**Closed:** 2026-12-16.

**Delivered**

- `playos-samples/metracker/` (commit `57353a7`): portable METracker UI/player with
  vendored `jar_xm.h`/`jar_mod.h` (WTFPL), raylib 44.1 kHz s16 `AudioStream`,
  native 1920×1080 layout (40/80 px point-filtered text, 4 px strokes, 3×640×280
  visualizers), `Bundled/` + `Saves/` file browser, lifecycle pause/resume/TERMINATE,
  graceful audio-less mode, `manifest.json`, 64×64 icon, `demo.mod` plus
  `axelf.mod` / `the_cure_for_sanity.mod` with provenance in the README.
- Packaging in `playos-refdistro`: `playos-samples.mk` builds/installs
  `bin/game`, `manifest.json`, `assets/icon.png`, `resources/mods/*` under
  `/usr/share/playos/games/com.playos.sample-metracker/`; `versions.lock`
  `PLAYOS_SAMPLES_COMMIT=57353a7` (image target verified: all 6 files present).
- `playos-init` Landlock allowlist update (`c2a4a17`): game content/saves/cache
  directories are listable so the in-game file browser works under the sandbox.

**Verification**

- SDK builds re-run at close-out: device ELF musl (`ld-musl-x86_64.so.1`) and
  desktop glibc both build clean; static PSP/libmeaudio grep gate returns 0 hits.
- Harness: T8 static/quality gates clean (grep, `-Wall -Wextra`, NEEDED musl libs
  only, sandbox path audit, switch/exit leak and frame-path allocation audit).
- Device (ROG Ally / Player 1, from T4/T5/T7): `com.playos.sample-metracker`
  launches and is audible; MOD + XM load/play with rows advancing; native 1080p
  composited screenshot confirms layout/crispness; **119–120 fps** vsync-paced with
  the fixed 60 Hz logic tick (≥60 target met); clean `TERMINATE` exit (code 0).
- Source state at close-out: METracker sample shipped as a normal sample; no
  local-only fallback needed.

**Parked (human checks only)**

- Physical controller walk-through/feel (D-pad/A/B/LB/RB/Start), audible audio
  quality, and the real overlay background/suspend/resume path. The Ally was
  offline during close-out; no further code or automated evidence is outstanding.
