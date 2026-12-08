# Sprint 52 — Endless Assault Mode (local-only)

**Goal:** Add a second gameplay mode to the local Galaga port: a free-roaming vertical shooter.
The ship moves on both axes in the lower half, waves of enemies enter from the top, attack and
leave instead of stacking into a formation, and the run continues until the lives are gone.

**Primary outcome:** with `GAME MODE = ENDLESS`, the ship moves up/down and left/right, endless
waves flow through the screen without forming a grid, score/lives/wave tick on the HUD, and game
over records the score and returns to the title.

**Status:** 🟢 Implemented (2026-12-08) — on-device demo verified.

**Sequencing:** after [Sprint 51](Sprint-51.md); local-only licensing gate unchanged.

---

## Licensing gate

- Namco art/audio, upstream has no license. **Do not `git add` the game tree.** Only this doc and
  its `SUMMARY.md`/`roadmap.md` rows are committed.

---

## Handover

### First action

```sh
cd ~/playos && git -C playos-samples status -sb
ls playos-samples/galaga-psp && file playos-samples/galaga-psp/build-device/bin/game
```

Read: `src/infra/raylib_impl/Game.cpp` (pollInput, pause, options), `src/infra/SceneManager.cpp`,
`src/scene/Stage.cpp`, `src/scene/Title.cpp`, `src/entity/Fighter.cpp` (movement/fire/recoil),
`include/infra/Resources.hpp` (sprites), `include/infra/SaveStore.hpp`.

### State of the world (verified 2026-12-08)

- `Scene::Id` has INITIALIZING, OL_PRESENTS, TITLE, STAGE. `SceneManager` creates and switches
  them; the HUD and starfield draw outside the scene.
- Options include lives, dual ship, fps, CRT style/intensity, shake, perf, FX glow. Mode is not
  yet an option.
- Input latches LEFT/RIGHT/FIRE in `pollInput`; there is no UP/DOWN.
- The classic `Fighter` moves on X only and fires through `GameController`; the endless mode must
  not disturb it.
- The HUD (`ol::hudInfo` + `Hud`) draws score/lives/stage symbols for whichever scene is current.
- Device capture works via `touch /data/saves/local.galaga/capture.request`.

### Gotchas

- Do not reuse `GameController` for endless: its state machine assumes formation slots and would
  stack enemies. A separate scene with simple actors is safer.
- Set `hudInfo.score`, `scoreShown`, `lives` and `stage` so the shared HUD and the score table work.
- The pause menu restarts by scene id; route it to ENDLESS when the mode is endless.
- The attract demo stays classic (`STAGE`) on purpose.
- A backgrounded game stops updating; capture only in the foreground.

---

## Decisions locked

1. **Separate `Endless` scene**, not a flag inside `GameController`; classic mode is untouched.
2. **Player envelope:** x in [10, 470], y in [122 (≈45%), 256]; speed 2.4 x / 2.0 y per step.
3. **Waves enter on classic-style curves, then descend.** Up to 7 enemies per wave follow a
   staggered cubic-bezier entry (V from the top, alternating side arcs, or column dives), then
   drop with a small 6-14 px drift; divers seek the player. Aimed shots, removed below the screen,
   never a formation slot.
4. **One hit per enemy**, 100 points; lives come from the options (3 or 99 practice).
5. **The shared HUD is used** (`hudInfo`), so hi-score, roll-up and the top-five table work.
6. **Game over** shows a 2 s banner, records the score with the wave as its stage, then returns to
   the title; `continue` is not used in endless.
7. **Mode is an option** (`mode`: 0 classic, 1 endless) and is persisted; the title, pause
   restart and the 20 s attract demo all route to the matching scene.
8. **Upright sprite frames.** The sheets begin with rotation/transition poses; the upright
   fighter and butterfly are frame 6, which classic gameplay settles on. Endless draws frame 6
   for both (frame 0 made the nose point right).
9. **A chained wave engine.** Each wave is one of four master cubic curves (sweeping arc, top
   loop/V, serpentine, wide loop); enemies follow it with a 90 ms per-slot delay, so they enter as
   a snake/arc formation rather than a row, then break downward.
10. **Enemies rotate into their flight vector** (smoothed 35% per step) using a GPU-rotated
    draw of the upright frame 6; the player stays upright.
11. **Wave director with phases (Taisei-inspired).** Every wave runs `ENTER → FORM → HOLD → BREAK →
    LEAVE`: a chained entry curve, a 0.55 s glide into authored formation slots (V / arc / diamond /
    chain end), a 1.1–1.4 s hold, a staggered release, then `MoveParams` steering (velocity +
    retention + player attraction) until off-screen. A declarative `WaveDef` table owns curve,
    count, spacing, speed, hold and formation.
12. **Enemy variety per wave.** A primary type rotates through the eight enemy sheets; every third
    slot uses a secondary type, and every fifth wave is led by the boss (`ENEMY_1`). Points are
    100 / 150 / 300 for minion / accent / boss.
13. Local-only remains in force.

---

## Design

### Player

`Endless` keeps its own player position, recoil, fire cooldown and invulnerability. Input uses the
existing latched keys plus new UP/DOWN. Firing uses the same analog interval as classic
(0.20 s → 0.06 s by R2 pressure); bullets travel up at 5 px/step. Recoil mirrors the classic hull
kick (2.2 px, cap 4, 0.82 decay).

### Enemies

Each enemy stores `x, y, t, speed, amplitude, phase, fireTimer`. Update: `y += speed`,
`x = baseX + amplitude*sin(t)`, and a horizontal drift toward the player for "divers". They fire
an aimed bullet every 60–120 steps. Removed at `y > SCREEN_HEIGHT + 16`. Explosions are a short
additive light plus the `ENEMY_EXPLOSION` sprite for 0.25 s.

### Collisions

Circle/AABB with radius: player 7, enemy 8, bullets 2. Player bullets kill enemies; enemy bullets
or bodies hit the player unless invulnerable. On hit: life--, invulnerable 1.5 s, clear enemy
bullets, explosion light/sound.

### HUD and flow

Set `hudInfo.lives`, `score`, `scoreShown`, `stage = wave` and `getHud().setStage(wave)` on wave
change. States: PLAYING → GAME_OVER (2 s) → `recordScore` → TITLE.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-samples` | **None committed.** Untracked `galaga-psp/` edited locally. |
| `playos-spec` | This sprint, `SUMMARY.md`, `roadmap.md`. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S52-T1 | `GAME MODE` option, persisted; title and pause restart route to the scene | local tree | done |
| S52-T2 | UP/DOWN input latch (D-pad, stick, W/S) | local tree | done |
| S52-T3 | `Endless` scene: player envelope, fire/recoil, waves, collisions, HUD, game over | local tree | done |
| S52-T4 | Device verification, result, roadmap | `playos-spec` | done |

---

## Acceptance Criteria

1. `GAME MODE` cycles CLASSIC/ENDLESS in Options and survives a reboot.
2. In ENDLESS the ship moves freely on Y in the lower half and cannot leave the screen.
3. Waves enter from the top, drift/attack, leave, and a new wave starts; no enemy takes a fixed
   formation or stacks.
4. Player and enemy fire collide correctly; lives decrement; 1.5 s invulnerability after a hit.
5. HUD shows score, lives and wave; the top-five/HI-SCORE includes endless runs.
6. Game over returns to the title after ~2 s; classic mode is unchanged.
7. 60 fps holds with the CRT preset; a device capture proves the mode.
8. `git -C playos-samples status --short` unchanged; result written.

## Test Strategy

- Desktop build for compile/logic; device for GLES and feel. Device capture via
  `capture.request`; logs for fps and flow.
- Human check: movement envelope, wave flow, difficulty.

## Risks

| Risk | Mitigation |
|---|---|
| New scene destabilises classic | separate scene; classic code untouched |
| HUD/score table inconsistency | drive the shared `hudInfo`; record via `recordScore` |
| Waves overlap/stack | cap enemies, remove below screen, start a wave only when thinned |
| Free Y makes the game trivial | lower half only; aimed shots; contact damage |

---

## Result

**Implemented:** 2026-12-08, local-only; nothing from the game tree is committed.

### What shipped

- `GAME MODE` option (CLASSIC / ENDLESS), persisted; the title, pause Restart and attract demo
  route to the selected scene.
- `UP`/`DOWN` input latch (D-pad, left stick Y, W/S) alongside the existing left/right.
- New `Endless` scene (`src/scene/Endless.cpp`): free 4-way movement in the lower half
  (y 122–256), analog R2 fire with the same 0.20 s → 0.06 s ramp and hull recoil, waves of 5–7
  enemies that enter on staggered cubic-bezier curves (V from the top, alternating side arcs,
  column dives), then descend with a small drift and seek the player, leaving below the screen
  (no formation slots, no stacking),
  aimed enemy bullets, 1.5 s invulnerability, one hit per enemy at 100 points.
- Shared HUD drives score/lives/wave, so roll-up, HI-SCORE and the top-five table include endless
  runs; game over shows a 2 s banner, records the score with the wave as stage, returns to TITLE.
- Classic mode is untouched.
- **Wave engine and rotation:** four master cubic entry curves with a 90 ms slot delay (the
  enemies follow each other as a formation), then a break into descent/seek; the enemy sprite
  rotates into its velocity vector each step (frame 6, GPU rotation, centred draw).
- **Wave director (T9):** a `WaveDef` table drives `ENTER → FORM → HOLD → BREAK → LEAVE`;
  formations are V / arc / two-row diamond / chain-end, held 1.1–1.4 s, then released with a
  0.08 s per-slot stagger into `MoveParams` steering (retention 0.97, attraction 0.012 for divers).
- **Enemy variety:** a primary type per wave cycles through the eight sheets, every third slot
  takes a secondary type, and every fifth wave leads with the boss; 100/150/300 points.

### Verification

- Desktop and device builds clean; device is the **musl PlayOS SDK** binary
  (`sha256 84c197…`, `ld-musl-x86_64.so.1`), not the glibc desktop build.
- Device: `attract demo start` with `mode=1` entered ENDLESS; a 1920x1080 capture OCRs
  `ENDLESS`; `FRAME fps=60.3` with the ARCADE CRT preset.
- Human check remains: movement envelope, wave difficulty, R2 feel.
