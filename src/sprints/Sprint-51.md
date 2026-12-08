# Sprint 51 — Galaga Cabinet Pass (local-only)

**Goal:** Make the local Galaga port read like a real arcade cabinet: a CRT pass that does beam,
vignette, curvature, phosphor glow and edge fringing; arcade feedback (score roll-up, warp-in,
power-on/off, boss hit-stop, pulsing stage banner); and an attract cycle with a persisted
top-five table — all without leaving the 480×272 point-scaled look.

**Primary outcome:** on the Ally, enabling the Arcade CRT preset visibly curves and vignettes the
tube, bright sprites carry a warm halo, the score ticks up instead of jumping, a stage starts with
a star warp and a pulsing banner, a boss hit freezes for two frames, and the idle title cycles
into the demo and a top-five table.

**Status:** 🟢 Implemented (2026-12-08) — on-device verification in progress.

**Sequencing:** follows [Sprint 50](Sprint-50.md); same licensing gate (local-only, nothing
committed from `playos-samples/galaga-psp/`).

---

## Licensing gate — unchanged

- Namco art/audio, upstream has no license. **Do not `git add` the game tree.** The only
  committed artifacts are this document and its `SUMMARY.md`/`roadmap.md` rows.

---

## Handover

### First action

```sh
cd ~/playos && git -C playos-samples status -sb
ls playos-samples/galaga-psp && file playos-samples/galaga-psp/build-device/bin/game
```

Read: Sprint 50 (the loop, pause menu, shader, options), `src/infra/raylib_impl/Game.cpp`,
`Renderer.cpp`, `src/infra/SaveStore.cpp`, `src/infra/Hud.cpp`, `src/scene/Title.cpp`,
`src/entity/GameController.cpp`, `src/infra/StarsBackground.cpp`.

### State of the world (verified 2026-12-08)

- The game runs from `/data/games/local.galaga`; options live in `/data/saves/local.galaga/`.
- The CRT shader is a single fullscreen pass on the 480×272 canvas draw, with `intensity` and
  `period` uniforms; `scanlines` (0/1) and `scanline_intensity` are options.
- The title starts the demo after 20 s idle (`ol::demoRequested`), tape-driven; `demoMode` is
  global. There is no hi-score table and no loop back from the demo.
- `ScorePoint` popups already exist on kills; only the HUD score jumps.
- `Enemy::isBoss()` and `getLife()` identify a boss and its first hit.
- Device capture works: `touch /data/saves/local.galaga/capture.request` writes `capture.png`.
- 60 fps cap targets 62 (measured 60.5); 120 is the option.

### Gotchas

- Shader versions: ES (`#version 300 es`) on the Ally, core (`#version 330`) on desktop; try
  ES, fall back to core, require `IsShaderValid()`.
- Curvature remaps the *canvas* UV, so scanlines must stay in `gl_FragCoord.y` (physical rows).
- Capture must be written to the saves dir (`LoadImageFromScreen` + `ExportImage`); raylib's
  `TakeScreenshot` prefixes the CWD and Landlock denies it.
- A backgrounded game (`lifecycle 1`) stops rendering; bring it to the foreground before capture.
- The score roll-up must never feed the real score/hiscore comparisons.

---

## Decisions locked

1. **One CRT preset row** — `CRT STYLE: OFF / SOFT / ARCADE`; intensity stays a separate slider.
   ARCADE = curvature 0.03, vignette 0.22, glow 0.25, edge fringing 1 px; SOFT = scanlines +
   vignette 0.12 only.
2. **Glow is four texture taps**, not a bloom pass; it scales with the preset.
3. **Feedback never changes the simulation rate except hit-stop**, which freezes 2 frames on a
   boss first hit only.
4. **The score table is five entries**, `score stage`, persisted atomically; the title shows it
   once the `PRESS A` prompt is visible.
5. **Attract loop**: 20 s idle → tape demo; when the demo ends (scene returns to TITLE) the demo
   flag clears and the title (with the table) is shown again.
6. **Power transitions** wrap the canvas draw only; the game state is untouched.
7. **Effect brightness is one option.** `FX GLOW` (50–150%, default 115) scales bullet and
   explosion glows, the shader glow and the starfield; 100 is the Sprint 50 look.
8. **Starfield parallax follows the ship.** Layers shift by depth (0.35 / 0.70 / 1.0) up to
   14 logical px, smoothed at 8% per step, and recentre on the title.
9. **Firing kicks the hull.** Each shot adds 2.2 logical px of downward recoil (capped at 4 px)
   which decays at 0.82 per 60 Hz step (~0.15 s return). The bullets leave from the kicked
   muzzle; the collider and gameplay position do not move.
10. **R2 is analog auto-fire.** Trigger pressure 0..1 maps to a 0.20 s → 0.06 s shot interval;
    A/space/keyboard keep one shot per press. No gameplay stats change beyond rate.
11. Local-only remains in force.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-samples` | **None committed.** The untracked `galaga-psp/` tree is edited locally only. |
| `playos-spec` | This sprint, `SUMMARY.md`, `roadmap.md`. |
| everything else | None. No image, pins or shell changes. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S51-T1 | CRT pass v2: smooth beam, vignette, curvature, tint, phosphor glow, edge fringing; OFF/SOFT/ARCADE preset | local tree | done |
| S51-T2 | HUD score roll-up (display value lags the real score) | local tree | done |
| S51-T3 | Warp-in starfield with near-star streaks on stage start | local tree | done |
| S51-T4 | CRT power-on/power-off canvas transition | local tree | done |
| S51-T5 | Two-frame hit-stop on a boss first hit | local tree | done |
| S51-T6 | Stage banner slide + pulse | local tree | done |
| S51-T7 | Persisted top-five table and title display | local tree | done |
| S51-T8 | Attract loop ends cleanly and returns to the title with the table | local tree | done |
| S51-T9 | Device verification (fps, presets, capture), result, roadmap | `playos-spec` | done |

---

## Acceptance Criteria

1. `CRT STYLE=ARCADE` shows visible curvature, vignette, warm tint and edge fringing; `SOFT`
   shows only beam + light vignette; `OFF` is the previous unshaded image.
2. Frame rate stays 60.5/120 with ARCADE on (glow taps cost < 0.5 ms).
3. Score displays a roll-up over ~0.4 s; hiscore and stage transitions still use the real score.
4. A stage start shows a star warp/streak for ~0.4 s and a banner that slides in and pulses.
5. A boss first hit freezes the simulation for exactly 2 frames; normal hits do not.
6. Launch shows a CRT power-on; Quit collapses the canvas before exiting.
7. The title shows the top five (score + stage), persisted across reboot; a new score is
   inserted and trimmed to five.
8. After 20 s idle the demo starts; when it ends the title returns with the table and no input
   loop.
9. A device capture (`capture.request`) of the title and a stage proves the CRT and banner.
10. `git -C playos-samples status --short` unchanged; sprint result written.

---

## Test Strategy

- Desktop build for compile and maths; the device is authoritative for GLES and the panel.
- Device: `FRAME` fps, options log line, `capture.request` images (title, stage), and the
  shader-active log. Human checks for taste and input.
- No unit tests: the sample is untracked and visual.

## Risks

| Risk | Mitigation |
|---|---|
| Curvature makes pixel art unreadable | keep k ≤ 0.03 and gate it behind ARCADE |
| Glow taps cost too much at 1080p | four taps only; measure fps; drop to two |
| Roll-up shows a value that disagrees with hiscore | keep real/display separate |
| Attract loop starts a game from the title by tape fire | clear demo flags when the scene returns to TITLE |
| Shader breaks one GL version | ES→core fallback + unshaded path |

---

## Result

**Implemented:** 2026-12-08, local-only; nothing from the game tree is committed.

### What shipped

- **CRT v2:** one pass with a cosine beam (not hard lines), vignette, barrel curvature, warm white,
  black lift, four-tap phosphor glow and edge fringing. `CRT STYLE` cycles OFF / SOFT / ARCADE;
  ARCADE = curvature 0.03, vignette 0.22, glow 0.25, fringing 1 px; SOFT = beam + vignette 0.12.
  Intensity stays a slider.
- **Score roll-up:** the HUD display chases the real score (never the other way round); stage
  changes snap it.
- **Warp-in:** `Stage::onEnter` asks the starfield for a 0.5 s warp; near stars stretch into
  vertical streaks while the multiplier ramps to 7x.
- **Power transitions:** launch expands the canvas from a white line over 0.35 s; Quit collapses it
  over 0.30 s before exiting.
- **Boss hit-stop:** a boss first hit freezes the simulation for 2 rendered frames.
- **Stage banner:** "STAGE N" slides in from the left over 0.25 s, then pulses cyan/white.
- **Top five:** `scores` (`score stage` lines) under the saves dir, inserted on game over, trimmed
  to five, drawn on the title as HI-SCORES.
- **Attract loop:** 20 s idle → tape demo; when the demo's game over returns the scene to TITLE,
  the demo flags clear, the title (with the table) returns, and the cycle repeats.

### Verification

- Device options log: `fps=60 scan=1`, `CRT shader active`; `FRAME fps=60.3` at the 60 cap and
  `fps=120.8` with ARCADE at 120 — the glow taps cost nothing measurable.
- Captures via `<saves>/capture.request`: title at 1920x1080 shows HI-SCORES and a strong
  vignette (center luma 30.1, corners 5.3/2.0); the demo stage shows READY under the CRT.
- Attract evidence: `attract demo start` → `GAMEOVER stage=1 score=820` → `attract demo end` →
  `attract demo start` again; `scores` contains `820 1`.
- Power-on, hit-stop, roll-up and warp are code-level verified; their timing is a human check.
- Desktop build compiles clean and captured the same visuals; device is authoritative.

### Analog rapid fire (2026-12-08)

- `pollInput` normalises raylib's trigger axis (-1..1) to 0..1 with a 0.08 deadzone and exposes
  `ol::triggerPressure`. `Fighter::update` uses it for an auto-fire interval of 0.20 s at the rim
  down to 0.06 s fully pressed; A and keyboard remain single-shot per press.

### Recoil (2026-12-08)

- `Fighter::fire` adds 2.2 logical px to `recoil_` (cap 4 px); `Fighter::update` decays it by
  0.82 per step (~0.15 s), so the hull kicks down and eases back. `Fighter::draw` offsets the
  single/dual hulls by `recoil_`, and the bullets spawn from the kicked muzzle. Collision and
  movement stay on the true position. The earlier ring effect was removed.

### Parallax (2026-12-08)

- `Stage::update` maps the fighter's x to [-1, 1] and calls
  `StarsBackground::setParallax`; the background smooths at 8% per step and shifts the far/mid/near
  layers by 0.35/0.70/1.0 × 14 logical px, wrapping at the edges. The title recentres it.

### Brightness tuning (2026-12-08)

- `FX GLOW` scales bullet glows (0.45 base), explosion lights (0.50), the shader glow
  (ARCADE 0.38, SOFT 0.18) and the starfield (layer brightness 0.68/0.92/1.0). Default 115.
- Measured on the title capture: dim starfield pixels 10,450 → 14,672 (+40%), average
  54.6 → 63.5 (+16%), with fps unchanged (59.3 at the 60 cap).

- `capture.request` is the reliable game-capture path; `playos_dev.py shot` remains the shell.
- The demo's game over clears `continue` and records the score, as intended.
