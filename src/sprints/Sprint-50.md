# Sprint 50 — Galaga Arcade Polish (local-only)

**Goal:** Turn the local Galaga port from "works on the Ally" into something that feels like an
arcade cabinet: no dead boot screen, a real pause/options menu, persistent scores, genuinely
smooth 120 Hz motion, crisp pixel scaling, arcade feedback, and an optional CRT scanline shader —
without committing, shipping or distributing any of the Namco-derived content.

**Primary outcome:** on the Ally, Galaga reaches an interactive title in under ~1.5 s, motion is
interpolated on the 120 Hz panel, the high score and options survive a reboot, B opens a pause
menu instead of quitting, and a toggleable scanline shader makes the 4× image read like an
arcade CRT — all verified from logs, screenshots and the game's own counters.

**Status:** 🟢 Implemented (2026-12-08) — on-device verification in progress.

**Sequencing:** follows [Sprint 39](Sprint-39.md) (the port itself). Standalone: no product
sprint depends on it, and it must not touch `versions.lock`, the image, the shell, or any
committed sample. It uses only the SDK/raylib and the local tree.

---

## Licensing gate — unchanged from Sprint 39

- Upstream CppGalaga has **no license** and the tree carries **Namco Galaga art and audio**.
- **Do not `git add` any file from `playos-samples/galaga-psp/`**, do not add a manifest to the
  repo, do not ship it, do not publish builds.
- The only committed artifact is this sprint document (and its `SUMMARY.md`/roadmap entries).
- All game code changes stay on this machine; delete or archive them deliberately, never push.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && git -C playos-samples status -sb && git -C playos-samples log --oneline -3
ls playos-samples/galaga-psp && file playos-samples/galaga-psp/build-device/bin/game
```

Then read: `playos-samples/galaga-psp/README.md`, `src/infra/raylib_impl/Game.cpp`,
`Renderer.cpp`, `AudioPlayer.cpp`, `src/infra/Hud.cpp`, `src/scene/Initializing.cpp`,
`src/scene/Title.cpp`, `include/infra/PortConfig.hpp`, and the `rogallydeveloper` skill
(`playos-refdistro/.kimi-code/skills/rogallydeveloper/SKILL.md`).

### State of the world (verified 2026-12-08)

- Built device artifact: `build-device/bin/game` (musl x86-64 PIE, 292 384 B) and it is newer
  than every source file. Installed at `/data/games/local.galaga/` on the Ally and running.
- The raylib PlayOS backend **overrides the requested window**: `InitWindow(1280, 720)` ends up
  as `toplevel configured: 1920x1080`, display/screen/render 1920×1080. Never hardcode 1920;
  use `GetScreenWidth()/GetScreenHeight()`.
- Game loop (`Game.cpp`): fixed `step = 1.0/60.0`, `accumulator`, at most 2 catch-up steps,
  `GALAGA_TARGET_FPS 0` (uncapped), `pollInput()` **inside** the 60 Hz step, and no render
  interpolation. Compositor log: `game=120 (commits/s) present zero-copy=120` — so every
  simulation state is drawn twice.
- `Initializing.cpp` waits `> 4.0f` seconds with an empty `draw()` — a 4 s black screen on launch.
- `Hud` keeps `hiscore` in memory only (`Hud.cpp:88`); nothing under
  `playos_storage_get_saves_path()` is read or written; the port never calls the storage API.
- B quits immediately (`Game.cpp:108-111`, `GAMEPAD_BUTTON_RIGHT_FACE_RIGHT`); there is no pause.
- `Renderer::drawSprite` / `drawRectangleFilled` pass fractional destinations at
  `GALAGA_SCALE_X/Y = 1.0` on the 480×272 canvas, then the canvas is drawn at 4× with point
  filtering; destinations are not rounded to physical pixels.
- `AudioPlayer.cpp` has `updateAudio()` only: no master volume, no pause/resume. On
  `SUSPEND`/`BACKGROUND` the main loop stops calling `updateAudio`, so streams simply stop being
  refilled.
- `hudInfo.lives = 99` (`GameController.cpp:127`) and dual-ship start are hardcoded test values.
- Asset root is the working directory (`GALAGA_ASSET_ROOT ""`), so `res/` must stay in the game
  directory; Landlock allows only the game dir and `/data/saves/<id>/`.
- Device image: 2026-12-06 (`PLAYOS_SPEC_COMMIT=9dca29b5…`); the S23.3 image is not installed and
  is irrelevant to this sprint. `playos_dev.py` and the MCP tools are available; SSH host key was
  refreshed on 2026-12-08.

### Gotchas that will cost hours

- **Never `git add` the game.** Check `git -C playos-samples status --short` before every commit;
  the tree is ignored, but a stray `-f` would leak Namco assets.
- **The window is the toplevel size, not `InitWindow`.** Layout math must use
  `GetScreenWidth()/GetScreenHeight()`.
- **4× is 1088 physical rows**, so 4 px are cropped top and bottom (empty rows). Keep the existing
  `MAX_OVERSCAN` logic; do not "fix" it by stretching.
- **Interpolation needs per-entity previous positions.** A global alpha alone smears scene
  transitions; reset `prev = curr` on `changeScene()` and on teleports/respawns.
- **Pause must zero the accumulator and clamp `GetFrameTime()` on resume**, or the first frame
  fast-forwards several logic steps.
- **Input is currently sampled at 60 Hz** because `pollInput()` sits inside the step; move it to
  once per rendered frame and latch it, then apply on the next step.
- **Shader version differs by target.** The device is GLES3 (`#version 300 es`), the desktop
  build is `#version 330`. Try the ES source, fall back to the core source, and require
  `IsShaderValid()`; if neither compiles, draw unshaded rather than a black screen.
- **Scanline period is 4 physical rows** at 4×. A 2-row period aliases against the upscale and
  looks like noise.
- **Persistence path is `/data/saves/local.galaga/`** (use `playos_storage_get_saves_path()`),
  written with `playos_storage_atomic_write()`; `/data/games` is read-only to the game.
- **Audio on suspend:** pausing only the update loop leaves streams stalled. Pause/resume the
  music streams explicitly and do not call `updateAudio()` while paused.
- **The desktop build is the fast iteration loop** (`build-desktop.sh`), but it does not prove
  GLES or the 120 Hz compositor; the Ally does.
- 120 fps at 1080p costs heat and battery; measure before making it the unconditional default.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 50 — Galaga Arcade Polish. It is LOCAL-ONLY: the game tree is
untracked and must never be committed, shipped or published.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-50.md (the complete spec),
then playos-samples/galaga-psp/README.md, src/infra/raylib_impl/Game.cpp, Renderer.cpp,
AudioPlayer.cpp, src/infra/Hud.cpp, src/scene/Initializing.cpp, and the rogallydeveloper skill.

WORK ISOLATED: only playos-samples/galaga-psp (untracked) and this sprint document. No other
repository changes; no image, no pins, no shell.

DELIVERABLE: launch under ~1.5 s, 120 Hz interpolation, pause/options menu with safe quit,
persistent high score/options/continue, crisp physical-pixel scaling, volume + lifecycle audio,
feedback effects, A/B control prompts, a toggleable CRT scanline shader, attract mode and a dev
perf overlay — each verified on the Ally with logs and screenshots.

FIRST ACTIONS: cd ~/playos && git -C playos-samples status -sb, build with
PLAYOS_SDK=/home/nikmes/playos/playos-tools/sdk sdk/scripts/build-device.sh, deploy to
/data/games/local.galaga with the rogallydeveloper recipe, then iterate. Do not git add.
```

---

## Decisions locked

1. **Local-only stays.** No game file is committed; the sprint doc is the only repository change.
2. **Simulation stays 60 Hz; rendering interpolates.** Do not raise the logic rate (all movement
   constants are per-step). Store previous/current transforms and lerp at draw time.
3. **60 fps is the default (battery), 120 Hz is the option.** The simulation is 60 Hz either
   way; the cap targets 62 because `SetTargetFPS(60)` lands at ~55 across the 120 Hz swap.
4. **Input is polled once per rendered frame**, latched for the next logic step, so a 120 Hz
   frame never waits for the next 60 Hz tick to register a press.
5. **480×272 canvas + integer 4× remains the render architecture.** No higher-resolution canvas;
   smoothness comes from interpolation, crispness from rounding physical destinations.
6. **Pause is a state, not a scene exit.** Menu/Start toggles it; B inside gameplay opens it; only
   the menu's Quit terminates. `PLAYOS_LIFECYCLE_SUSPEND` enters the same paused state.
7. **Persistence is three small files** under `/data/saves/local.galaga/`: `hiscore`, `options`,
   `continue`; atomic writes, tolerant parsing, clamped values.
8. **Options are one file** (`options`) with `key=value` lines: `lives`, `dual_ship`, `volume`,
   `fps_cap`, `scanlines`, `scanline_intensity`, `shake`, `perf`. Missing file = defaults.
9. **Scanlines are a post-process on the final fullscreen draw**, default on at 0.35 intensity,
   4-px period, with a fallback to unshaded. They affect the whole image, HUD included.
10. **Attract mode is opt-in-safe:** 20 s idle on the title starts a demo Stage driven by the
    normal-cadence tape; any input returns to the title. If it looks bad, ship it disabled by
    default via `options`.
11. **Debug values become defaults, not constants:** 3 lives / single ship by default; practice
    mode (99 lives / dual ship) is an option, not a recompile.
12. **Evidence is on-device.** Each task closes with a log line, counter or screenshot; no claim
    from the desktop build alone. Device `TakeScreenshot` is a no-op in the PlayOS raylib
    backend, so visual evidence uses the desktop build under Xvfb.
13. **Lighting is additive, not bloom.** Laser and explosion light is a low-alpha additive radial
    gradient drawn on the 480x272 canvas before the CRT shader; no blur pass, no soft particles.
14. **The starfield gets depth, not decoration.** Three layers with distinct counts, sizes, speeds
    and a white/pale-blue/pale-yellow palette; a sine twinkle replaces the square blink; stars
    re-randomise their column on wrap.

---

## Design

### Loop and interpolation (`Game.cpp`)

```
frame:
  dt = clamp(GetFrameTime(), 0, 0.25)
  if paused: dt = 0; alpha = 0
  else: accumulator += dt
  poll_input_once()                 // latch edge/held state
  while accumulator >= step and steps < 2:
      begin_step()                  // prev = curr for every movable
      scene.update()                // applies latched input
      accumulator -= step; steps++
  alpha = accumulator / step
  draw(alpha)                       // entities draw lerp(prev, curr, alpha)
```

- `ol::renderAlpha` (float 0..1) is a frame-global set before `scene.draw()`.
- Movables (fighter, enemies, bullets, explosions, stars, scrolling scene translation) store
  `prevPosition_` and expose `Vec2 renderPosition(float a)`.
- `SceneManager::changeScene()` and every teleport/respawn set `prev = curr` so a transition does
  not streak across the screen.
- Pause zeroes the accumulator; resume clamps the first `dt`.

### Pause state machine

```
PLAYING ──Menu/B──▶ PAUSED(Menu) ──A──▶ PLAYING
   ▲                   ├─ Resume
   │                   ├─ Restart  (reset stage, keep hiscore)
   │                   └─ Quit     (return to shell: exit 0)
   └──SUSPEND────────── PAUSED(System) ──RESUME/FOREGROUND──▶ PLAYING
```

The pause overlay dims the canvas (`0.55` alpha black), freezes the sim, pauses music, and draws
the menu with the existing bitmap font. No new art.

### Persistence

`playos_storage_get_saves_path()` returns the per-game directory; write each file atomically.
`hiscore` is decimal text; `options` is `key=value` with ignored unknown keys; `continue` is
`stage score lives` and is cleared on game over or explicit Restart. Read once at startup, clamp
(`lives` 1..99, `volume` 0..100, `fps_cap` ∈ {60,120}, intensities 0..1).

### Scanline shader

A GLSL fragment shader applied around the final `DrawTexturePro` of the 480×272 canvas into the
1920×1080 surface. One source string per version, tried in order; uniforms `intensity` and
`period`.

```glsl
// concept — real file ships #version 300 es and #version 330 variants
in vec2 fragTexCoord;
uniform sampler2D texture0;
uniform float intensity;      // 0..0.6
uniform float period;         // 4.0 physical rows
out vec4 finalColor;
void main() {
    vec4 c = texture(texture0, fragTexCoord);
    float line = (mod(gl_FragCoord.y, period) < 1.0) ? (1.0 - intensity) : 1.0;
    float m = mod(gl_FragCoord.x, 3.0);
    float mask = (m < 1.0) ? 1.0 : ((m < 2.0) ? 0.97 : 1.0);
    finalColor = vec4(c.rgb * line * mask, 1.0);
}
```

- The shader draws at 1:1 into 1920×1080, so `gl_FragCoord` is the physical row.
- `IsShaderValid()` false → draw without `BeginShaderMode`; log once.
- Toggle and intensity live in options; changing intensity only updates a uniform.

### Feedback

- **Shake:** on explosion/hit, `shake = max(shake, 2.0)` logical px, decays ~12 px/s; applied as a
  renderer translation offset after interpolation, never to logic positions.
- **Flash:** a hit entity draws white for 70 ms (`Color{255,255,255,255}` overlay).
- **Banner:** Stage draws `STAGE N` for 1.5 s and blinks `READY` before spawning.
- **Fade:** scene changes raise a black overlay for 150 ms in, 150 ms out.

### Attract and perf overlay

- After 20 s on the title with no input, start Stage in `demoMode` (tape 3, no hiscore write,
  `DEMO` badge); any input cancels and returns to the title.
- `perf=1` draws fps, frame ms and logic steps in the corner; toggled only through the options
  file (no accidental controller chord).
- A dev-only capture path writes a PNG of the current frame with raylib `TakeScreenshot()` into
  the game directory (also reachable from the pause menu when `perf=1`), so in-game visuals are
  verifiable without the shell.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-samples` | **None committed.** The untracked `galaga-psp/` tree is edited locally only. |
| `playos-spec` | This sprint, `SUMMARY.md`, `roadmap.md`. |
| `playos-refdistro`, `playos-init`, `playos-shell` | None. No image, no pins, no IPC. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S50-T1 | Launch: remove the 4 s blank, draw a loading/title frame immediately | local tree | done |
| S50-T2 | Persistence: `hiscore`, `options`, `continue` under `/data/saves/local.galaga` | local tree | done |
| S50-T3 | Pause/options menu, safe quit, Resume/Restart/Quit; practice settings | local tree | done |
| S50-T4 | 120 Hz interpolation: previous/current transforms, `renderAlpha`, per-frame input | local tree | done |
| S50-T5 | Frame cap 60/120 from options; pause-safe accumulator | local tree | done |
| S50-T6 | Renderer: round physical destinations; no shimmer at 4× | local tree | done |
| S50-T7 | Audio: master volume, lifecycle pause/resume, no stalled streams | local tree | done |
| S50-T8 | Feedback: shake, hit flash, stage/READY banner, scene fades | local tree | done |
| S50-T9 | Controls copy: A/B glyphs and title/pause prompts | local tree | done |
| S50-T10 | CRT scanline shader with ES/core fallback and options toggle | local tree | done |
| S50-T11 | Attract mode after 20 s idle, cancelled by input | local tree | done |
| S50-T12 | Dev perf overlay behind `options: perf=1` (device capture blocked: backend no-op) | local tree | done |
| S50-T15 | Additive laser/muzzle/explosion lighting, retro-safe | local tree | done |
| S50-T16 | Layered starfield: 3 depths, sizes, palette, sine twinkle | local tree | done |
| S50-T13 | On-device verification matrix and tuning; in-game captures + logs | local tree | not started |
| S50-T14 | Close-out: result, status, roadmap; confirm nothing was committed | `playos-spec` | not started |

Suggested order: T1 → T2 → T3 → T4 → T5 → T6 → T7 → T8 → T9 → T10 → T11 → T12 → T13 → T14.
T2 must precede T3/T5/T7/T10 because they add options; T4 should precede T6 and T13.

---

## Acceptance Criteria (exit)

1. Cold launch reaches an interactive title in **≤ 1.5 s**, with a visible frame within 300 ms
   (no 4 s black screen); evidence: init log timestamps + screenshot.
2. High score and options survive Quit and a reboot; a corrupt file falls back to defaults.
3. B/Menu opens the pause menu; B never exits directly; Resume, Restart and Quit all work.
4. At `fps_cap=120`, compositor logs `game=120` and motion is interpolated (no duplicated states);
   frame-time p95 ≤ 8.5 ms over 60 s.
5. At `fps_cap=60`, compositor logs `game=60`; the game behaves identically otherwise.
6. Slow pans show no sprite shimmer; sprites land on whole physical pixels at 4×.
7. Volume changes are audible and persisted; `SUSPEND` pauses music and `RESUME` continues it
   without a burst or a skipped track.
8. Shake, hit flash, stage/READY banner and scene fades are visible; `shake=0` disables motion.
9. Scanlines are visible at 1:1 with `scanline_intensity=0.35`, the toggle restores the unshaded
   image, and an invalid shader falls back instead of a black frame.
10. Attract mode starts after 20 s idle and any input returns to the title.
11. `perf=1` shows fps/frame ms; it is absent with the default options.
12. Practice mode (`lives=99`, `dual_ship=1`) is selectable at runtime; defaults are 3 lives and
    single ship.
13. Additive glows are visible on player bullets and explosions, subtle at 0.30/0.35 alpha, and
    are independent of the CRT toggle (enabling or disabling scanlines does not remove them).
14. `git -C playos-samples status --short` is unchanged; no game file is committed.
15. Sprint result written; `SUMMARY.md` and `roadmap.md` updated; no pins bumped.

---

## Test Strategy

- **Desktop build (`build-desktop.sh`):** fast iteration for menus, persistence, interpolation
  math and shader compilation on the host GL driver.
- **Device (ROG Ally) — authoritative:** launch timing, 120/60 fps and frame times from the
  compositor and the game's `FRAME` lines, pause/quit, suspend/resume, audio, scanlines, attract,
  perf overlay, persistence across reboot. Logs live in
  `/data/log/game-local.galaga-stderr.log`; pull them with `playos_dev.py logs init`/SSH.
- **In-game captures:** `playos_dev.py shot` sends `SIGUSR1` to the shell, so it captures the
  shell's frame, not a foreground game. The game has its own hook: `touch
  /data/saves/<id>/capture.request` writes `capture.png` next to it via `LoadImageFromScreen` +
  `ExportImage` (raylib's `TakeScreenshot` prefixes the CWD, which Landlock denies). Verified on
  the Ally: a 1920x1080 capture of the title with `PRESS A TO CONTINUE`, plus the scanline
  signature (1 of every 4 rows ~35% darker). The game must be in the foreground; a backgrounded
  game blocks in `playos_lifecycle_wait` and never reaches the capture check.
- **No host unit tests and no QEMU:** the game is untracked and QEMU cannot prove the 120 Hz
  panel, GPU or controller feel. Hardware acceptance is claimed, not implied.
- **Human checks:** input feel, audio mix and scanline taste remain owner-observed.

---

## Risks

| Risk | Mitigation |
|---|---|
| Interpolation smears across scene changes or respawns | reset `prev = curr` on every transition/teleport; verify the title→stage slide |
| Shader fails on one GL version | try ES then core; require `IsShaderValid()`; unshaded fallback |
| 120 fps heats the handheld | default is 60; 120 is opt-in and one toggle away |
| Persistence path not writable under Landlock | write only `playos_storage_get_saves_path()`; test a fresh `/data` |
| Pause leaves audio or the accumulator in a bad state | pause streams explicitly and zero the accumulator; resume test in T13 |
| Scope creep from fifteen tasks | each task lands buildable and is verified on device before the next |
| A game file gets committed | run `git -C playos-samples status --short` before every commit; sprint close-out re-checks |

---

## Result

**Implemented:** 2026-12-08, local-only; nothing from the game tree is committed.

### What shipped

- **Launch:** the `Initializing` scene is no longer the start scene; a LOADING frame is drawn
  before audio loads and the title is reached directly. The title slide is 6 px/step (~0.75 s).
- **Persistence (`src/infra/SaveStore.cpp`):** `hiscore`, `options` and `continue` under
  `playos_storage_get_saves_path()`, atomic writes, clamped values. High score is saved on stage
  exit and process exit; Continue is offered by the title and cleared on game over.
- **Pause/options:** Start or B opens Resume / Options / Screenshot / Restart / Quit. Options
  cover volume, lives (3/99 practice), dual ship, frame cap, scanlines, intensity, shake and the
  perf HUD; every change is persisted. B never exits directly.
- **Motion:** simulation stays 60 Hz; entities store the previous position and the renderer
  interpolates with `renderAlpha`. Input is polled once per rendered frame. The 60 fps caps at
  62 → measured 60.5; the 120 option leaves the swap to pace (120).
- **Rendering:** destinations snap to physical pixels; 480x272 at integer 4x is unchanged.
- **Audio:** master volume option, music paused/resumed on lifecycle suspend/background.
- **Feedback:** additive lights on bullets and explosions, screen shake on explosions, per-scene
  fade-in, and a three-layer starfield (96 far / 44 mid / 20 near, 1–2 px, white/pale-blue/
  pale-yellow, sine twinkle, random x on wrap).
- **CRT:** GLSL ES/core scanline shader with a 4-row period and an unshaded fallback, toggled in
  options. Alerted as `CRT shader active` in the log.
- **Attract and prompts:** 20 s idle starts the tape-driven demo with a DEMO badge; any input
  returns to the title. Title and pause copy use A/B.
- **Perf HUD:** `perf=1` draws fps/frame/stage/score; `<saves>/capture.request` writes a clean
  capture with or without the HUD.

### Verification

- `playos-init`-style host suite does not apply; the game has no unit tests.
- Desktop build (`build-desktop.sh`) compiles clean; the Xvfb run reached stage 1 with the perf
  HUD (`stage 1 score 0`), proving the loop, HUD and shader path.
- Device: `options lives=3 dual=0 vol=80 fps=60 scan=1`, `CRT shader active`, `FRAME ... fps=60.6`
  at the 60 cap and `fps=119.8-120.0` at 120 before the default changed. A 1920x1080 capture from
  `/data/saves/local.galaga/capture.png` shows the title, prompts and scanlines.
- Interactive checks (pause menu, scanline taste, lighting feel, audio mix) are owner-observed
  on the Ally; automated pad injection does not reach games on this image (the input backend
  binds the physical pad and never rescans the virtual one).

### Notes

- Device screenshots work through the game's `capture.request` hook. `playos_dev.py shot` is
  still the shell path; adding a game-capture op to `playos-devd` is dev-tooling work, not a
  sample change.
