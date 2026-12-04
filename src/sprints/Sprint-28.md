# Sprint 28 — PlayOS Media Bar Core (Cross-Media-Bar Shell UI)

**Goal:** Replace the shell’s ad-hoc layouts with the reusable cross-media-bar interaction model — a horizontal category rail, a vertical item column, eased focus transitions and the animated wave background — implemented directly on raylib, and complete the Games experience end to end.

**Primary outcome:** the shell boots into the PlayOS Media Bar, Games is fully navigable (library → detail → launch), and the other categories remain reachable through the existing screens until Sprint 29 converts them.

**Status:** 🟢 In progress (2026-12-04) — T1 (LVGL shell retirement) landed; core and Games not started.

**Sequencing:** Supersedes [Sprint 18](Sprint-18.md) T11/T12 and implements [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md). [Sprint 29](Sprint-29.md) completes the remaining categories on top of this core. It touches `playos-shell`, `playos-spec`, `playos-refdistro` pins and `playos-memorymap`. Presentation-only, so it is parallel-safe with S21/S23/S27; S24’s Store screen builds on this UI.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md), this sprint, [Sprint 29](Sprint-29.md) (what follows), [Sprint 18](Sprint-18.md) (the superseded LVGL port), `playos-shell/AGENTS.md`, `playos-shell/include/shell.h`, and `playos-shell/src/main.c` (screen dispatch and idle policy).

### State of the world (condensed — still authoritative)

- **Raylib is the only shell renderer.** `external/raylib` with `rcore_playos.c` owns Wayland/EGL/GLES2 and vsync. `PLAYOS_SHELL_USE_RAYLIB=OFF` is rejected at configure time.
- **LVGL is gone from the shell** (T1): no `shell_lvgl.c`, `lv_screen_*.c`, `theme.c`, `PLAYOS_SHELL_EXPERIMENTAL_LVGL` option, `/data/config/lvgl-shell` marker or `external/lvgl` tree. Do not reintroduce any of them.
- **`playos-lvgl` stays in the image** for the overlay OSK. It is not a shell dependency.
- **The existing raylib screens remain** with the `screen_*_enter/update/draw` contract: home, library, game detail, settings (including the network panel), recovery and installer.
- **Logic is already separable.** `screen_library.c` owns manifest discovery and icon loading; `screen_game_detail.c` owns the launch/quit path. Both are reused by the Games column.
- **Idle policy is a product feature.** After 0.6 s without input the shell settles at ~8 fps. Any animation or transition must mark the shell busy or it stutters.
- **The game owns the screen.** The shell stays suspended while a game is foreground; the rail must not react to input or animate then.

### Gotchas that will cost hours

- **Licensing.** OpenXMB is GPLv3 and uses Vulkan/SDL2. Do not copy its source, shaders, icons, sounds or strings. Build an original Media Bar; see [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md).
- **Naming.** “XMB” and “XrossMediaBar” are Sony marks. Keep them out of product strings, logs, assets and store metadata; “PlayOS Media Bar” is the product name.
- **Fractions, not pixels.** Every dimension scales from `s->output_width`/`s->output_height`. The reference constants below are starting points, not values to hardcode.
- **No per-frame allocation.** Rail geometry, item lists and icons are built on enter; the frame loop only samples focus, eases values and draws.
- **Clear the frame first.** Every screen still calls `render_begin_frame()`; a forgotten clear leaves the previous screen visible.
- **Do not change the router.** `enum playos_screen`, `shell_switch_screen()` and the trusted launch path stay as they are. The Media Bar is presentation.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 28 — PlayOS Media Bar Core, the first half of a
cross-media-bar shell UI on raylib.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-28.md,
then /home/nikmes/playos/playos-spec/src/adr/ADR-0014-shell-ui-media-bar.md,
then Sprint-29.md (the continuation). Also read playos-shell/AGENTS.md,
playos-shell/include/shell.h and playos-shell/src/main.c.
Sprint 18 (the LVGL port) is superseded; its code has been removed and must not return.

WORK ISOLATED: implement only in /home/nikmes/playos/playos-shell. playos-spec and
playos-refdistro are read-only except for the close-out task.

DELIVERABLE: one reusable Media Bar module (category rail, item column, focus,
scrolling, eased transitions, wave background) plus the Games experience:
library rows, detail panel, launch/quit unchanged. The root rail shows Games,
Settings, Network and System; only Games is native in this sprint — the others
open their existing screens until Sprint 29 converts them. Controller navigation
must work; busy frames stay under the 12 ms median budget at 60 fps and idle
remains ~8 fps. Do not copy code or assets from OpenXMB (GPLv3), and do not use
the XMB name in product strings.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb &&
git -C playos-shell log --oneline -3. Then follow the task order below, committing
per task. Build with cmake -B build && cmake --build build. Do not start T6.
```

---

## Decisions locked

1. **Raylib is the sole renderer** — no second backend and no widget toolkit. [ADR-0006](../adr/ADR-0006-ui-framework.md) stands; [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md) withdraws its LVGL amendment.
2. **The interaction model is a cross-media bar** — horizontal categories, vertical items, focus-centred animation.
3. **Original implementation and assets** — OpenXMB is reference only; no GPL code, no Sony-derived icons/names.
4. **The screen state machine is unchanged** — the Media Bar is presentation, not a new router.
5. **One global state struct** — new fields live in `struct playos_shell`; no new mutable globals.
6. **Data/IPC stays where it is** — reuse the manifest loader, the launch path and `shell_switch_screen()`.
7. **Idle policy and first-frame rule are untouched** — animations mark busy; nothing draws while a game is foreground.
8. **Other categories keep working** — until Sprint 29 converts them, Settings/Network/System route to their existing screens.

---

## Design

### Interaction model

- **Rail (horizontal):** categories at a shared baseline; the focused category sits near the horizontal centre-left, neighbours scale down and fade with distance.
- **Column (vertical):** the focused category’s items fan vertically through a focus row; items scale and brighten at focus, neighbours fade by distance. Scrolling keeps the focused row in view.
- **Transitions:** ~250 ms category, ~200 ms item, eased. Input during a transition retargets rather than queues.
- **Focus movement:** d-pad/left stick L/R changes category, U/D changes item, A activates, B backs out one level (item detail → column → root). Edge-triggered presses drive discrete moves; held input repeats after a short delay.
- **Background:** three or more sine ribbons flowing horizontally, layered with depth alpha. Precompute strip geometry from a small number of segments; do not allocate.
- **Status bar and toasts** remain exactly as they are, drawn above the Media Bar.

### Layout starting points (fractions of the output)

| Element | Fraction |
|---|---|
| Category baseline | `0.40 * height` |
| Active category centre | `0.44 * width` |
| Category pitch | `0.16 * width` |
| Active / inactive category icon | `0.25 * height` / `0.16 * height` |
| Item focus row | `0.71 * height` |
| Item pitch | `0.11 * height` |
| Item label x | `0.53 * width` |
| Active / inactive item icon | `0.25 * height` / `0.11 * height` |
| Transition | 250 ms category / 200 ms item |

Tune on device; the values exist to make the first build recognisably the genre, not to be copied verbatim.

### Categories in this sprint

| Category | Behaviour in S28 | Function |
|---|---|---|
| **Games** | Native Media Bar column | Library rows → detail panel → Launch/quit |
| **Settings** | Routes to the existing screen | Unchanged until S29 |
| **Network** | Routes to the existing screen | Unchanged until S29 |
| **System** | Routes to the existing screen | Unchanged until S29 |

### Reuse and file plan

| File | Role |
|---|---|
| `src/media_bar.c/.h` | category/item model, focus, repeat, scrolling, easing, draw primitives |
| `src/media_bar_background.c` | layered wave |
| `src/media_bar_theme.c/.h` | palette, font scale, icon extents |
| `src/screen_home.c` | root scene: categories + Games column entry point |
| `src/screen_library.c` | Games column + item rows over the existing manifest data |
| `src/screen_game_detail.c` | detail panel |
| `src/main.c`, `include/shell.h` | Media Bar state, dispatch, busy expression; no router rewrite |
| `playos-refdistro` | pins only |

Removed by T1 and must stay removed: `src/lv_screen_*.c`, `src/lv_screens.h`, `src/shell_lvgl.c/.h`, `src/theme.c/.h`, `external/lvgl`, the `PLAYOS_SHELL_EXPERIMENTAL_LVGL` option, and the `lvgl-shell` marker.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | T1 removal (done); Media Bar core, wave, theme, root rail, Games column, virtual face buttons, performance sanity |
| `playos-spec` | This sprint, Sprint 29, ADR-0014, roadmap/SUMMARY, Sprint 18 supersession |
| `playos-refdistro` | Bump the shell pin; shell LVGL flags already removed in T1 |
| `playos-memorymap` | STATUS: Sprint 18 superseded, S28 state and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S28-T1 | Retire the LVGL shell path: sources, CMake option, marker gate, vendored tree; keep `playos-lvgl` for the overlay | `playos-shell`, `playos-refdistro` | done |
| S28-T2 | Media Bar core: category/item model, layout fractions, focus, repeat, scrolling, eased transitions | `playos-shell` | not started |
| S28-T3 | Wave background and theme tokens (palette, fonts, icon extents) | `playos-shell` | not started |
| S28-T4 | Root rail with Games/Settings/Network/System; Games column; existing-screen routing for the other three | `playos-shell` | not started |
| S28-T5 | Games experience: library rows with icons/metadata, detail panel, launch/quit path unchanged | `playos-shell` | not started |
| S28-T6 | Close-out: result section, pins, roadmap/STATUS, frame-time evidence on the Games path | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. The shell binary contains no LVGL code or link dependency; `/data/config/lvgl-shell` has no effect.
2. The shell boots into the Media Bar with all four categories visible; d-pad/stick, A and B navigate without a dead end.
3. Games is native: library rows show icon/name/version, A opens the detail panel, Launch works, and B returns without terminating a foreground game.
4. Settings, Network and System still open their existing screens and their functions are unchanged from the pre-sprint shell.
5. While busy on the Games path, median frame time is ≤ 12 ms on the ROG Ally; idle settles at ~8 fps.
6. `rcore_playos.c`, the game ABI, the overlay OSK, trusted IPC and the lifecycle transport are untouched.
7. No OpenXMB code, shader, icon or sound is present; “XMB”/“XrossMediaBar” does not appear in product strings or assets.
8. `SUMMARY.md`/`roadmap.md` are updated; the shell pin is bumped; the result section records the evidence.

---

## Test Strategy

- **Host build:** `cmake -B build && cmake --build build`. No UI automation exists; this proves compile/link only.
- **QEMU:** boot the dev image, screenshot the root rail and the Games column/detail, confirm the non-Games categories still reach their existing screens.
- **On device (ROG Ally):** controller matrix on the rail and Games; launch/background/resume/exit; frame-time log while busy; idle FPS after 30 s.
- **Unverified without hardware:** transition smoothness and the 12 ms frame budget are Ally-only claims; QEMU has no gamepad and no real GPU.

---

## Risks

| Risk | Mitigation |
|---|---|
| Frame budget regresses with icons/wave | Precompute geometry, batch draw calls, measure in T6 |
| Scope creeps into the other categories | They route to existing screens in this sprint; S29 owns them |
| Focus/repeat feels wrong on hardware | Edge-triggered moves plus a short repeat delay; tune on the Ally |
| Regressions in launch/quit | Reuse `screen_game_detail.c` logic; re-run the Sprint 7 lifecycle matrix |
| GPL/trademark contamination | Reference only; original icons and palette; review product strings before close-out |

---

## Result

**Closed:** — (filled at close-out).
