# Sprint 28 — PlayOS Media Bar Core (Cross-Media-Bar Shell UI)

**Goal:** Replace the shell’s ad-hoc layouts with the reusable cross-media-bar interaction model — a horizontal category rail, a vertical item column, eased focus transitions and the animated wave background — implemented directly on raylib, and complete the Games experience end to end.

**Primary outcome:** the shell boots into the PlayOS Media Bar, Games is fully navigable (library → detail → launch), and the other categories remain reachable through the existing screens until Sprint 29 converts them.

**Status:** 🟢 Delivered (2026-12-04) — core and Games column landed; S29 completed the remaining surfaces. Ally frame-time evidence stays parked under S29-T7.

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
- **Settings has six tabs today:** `TAB_DISPLAY`, `TAB_AUDIO`, `TAB_POWER`, `TAB_SYSTEM`, `TAB_NETWORK`, `TAB_INPUT`. Sprint 29 removes Network/System from Settings and adds Appearance.
- **Logic is already separable.** `screen_library.c` owns manifest discovery and icon loading; `screen_game_detail.c` owns the launch/quit path. Both are reused by the Games column.
- **Idle policy is a product feature.** After 0.6 s without input the shell settles at ~8 fps. Any animation or transition must mark the shell busy or it stutters.
- **The game owns the screen.** The shell stays suspended while a game is foreground; the rail must not react to input or animate then.

### Gotchas that will cost hours

- **Licensing.** OpenXMB is GPLv3 and uses Vulkan/SDL2. Do not copy its source, shaders, icons, sounds or strings. Permissive icon sets (ISC/MIT/Apache-2.0) are allowed with their license file; the category icons use Lucide (ISC). See [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md).
- **Naming.** “XMB” and “XrossMediaBar” are Sony marks. Keep them out of product strings, logs, assets and store metadata; “PlayOS Media Bar” is the product name.
- **Fractions, not pixels.** Every dimension scales from `s->output_width`/`s->output_height`. The reference constants below are starting points, not values to hardcode.
- **No per-frame allocation.** Rail geometry, item lists and icons are built on enter; the frame loop only samples focus, eases values and draws.
- **Clear the frame first.** Every screen still calls `render_begin_frame()`; a forgotten clear leaves the previous screen visible.
- **Keep the router small.** Reuse `shell_switch_screen()` and the trusted launch path; the only routing changes are the Settings tab presets and retiring `SCREEN_LIBRARY` (S29 cleanup). Do not add new screen states for categories.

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
4. **SCREEN_HOME owns the Media Bar** — the rail and columns live on `SCREEN_HOME`; changing category does not change screens. A on a game enters `SCREEN_GAME_DETAIL`.
5. **Other categories temporarily route to Settings** — A on Settings/Network/System calls `shell_switch_screen(SCREEN_SETTINGS)` with the matching tab (`TAB_NETWORK`, `TAB_SYSTEM`, or the current tab); B returns to HOME with the initiating category focused.
6. **`SCREEN_LIBRARY` is retired from navigation** — the Games column reads the same manifest data; the enum value and dead draw path are removed in Sprint 29.
7. **One global state struct** — new fields live in `struct playos_shell`; no new mutable globals.
8. **Data/IPC stays where it is** — reuse the manifest loader, the launch path and `shell_switch_screen()`.
9. **Idle policy and first-frame rule are untouched** — transitions set a busy deadline; nothing draws while a game is foreground.
10. **License-safe assets, default font** — category icons are Lucide (ISC) white PNGs with the license beside them; the procedural glyphs remain as a fallback. Raylib's default font is used in S28. No GPL assets.

---

## Design

### Interaction model

- **Rail (horizontal):** categories at a shared baseline; the focused category sits near the horizontal centre-left, neighbours scale down and fade with distance.
- **Column (vertical):** the focused category’s items fan vertically through a focus row; items scale and brighten at focus, neighbours fade by distance. Scrolling keeps the focused row in view.
- **Transitions:** ~250 ms category, ~200 ms item, eased. Input during a transition retargets rather than queues.
- **Focus movement:** d-pad/left stick L/R changes category, U/D changes item, A activates, B backs out one level (item detail → column → root). Edge-triggered presses drive discrete moves; held input repeats after ~300 ms, then every ~90 ms (tune on device).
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
| **Settings** | Switches to `SCREEN_SETTINGS` with the current tab | Unchanged until S29 |
| **Network** | Switches to `SCREEN_SETTINGS` with `TAB_NETWORK` | Unchanged until S29 |
| **System** | Switches to `SCREEN_SETTINGS` with `TAB_SYSTEM` | Unchanged until S29 |

### Routing and state

| Input | Result |
|---|---|
| A on Games | focus moves into the Games column (stays on `SCREEN_HOME`) |
| A on a game row | `shell_switch_screen(SCREEN_GAME_DETAIL)` |
| B on Game Detail | returns to `SCREEN_HOME` with the Games column focused |
| A on Settings | `SCREEN_SETTINGS` with the previously selected tab |
| A on Network | `SCREEN_SETTINGS` with `TAB_NETWORK` |
| A on System | `SCREEN_SETTINGS` with `TAB_SYSTEM` |
| B on Settings | `SCREEN_HOME` with the initiating category focused |

`SCREEN_LIBRARY` is no longer reachable; `screen_library.c` is reduced to the manifest/icon
loader and the Games column builder. The tab presets are `TAB_*` in `screen_settings.c`; set
`s->settings_tab` before `shell_switch_screen()`.

### Interface contract

The implementer may rename internals, but the shell must carry this state and these four
responsibilities:

```c
struct media_bar_state {
    int    category;          /* index into the category table */
    int    item;              /* index into the active column */
    float  category_offset;   /* eased horizontal offset, pixels */
    float  item_offset;       /* eased vertical offset, pixels */
    double anim_until;        /* full-rate deadline for transitions */
};

void media_bar_enter(struct playos_shell *s, int category);
void media_bar_update(struct playos_shell *s);   /* input + easing */
void media_bar_draw(struct playos_shell *s);     /* rail + column + wave */
bool media_bar_busy(const struct playos_shell *s);
```

`main.c` calls `media_bar_update()`/`media_bar_draw()` for `SCREEN_HOME` and adds
`media_bar_busy(s)` to the `busy` expression. The wave and theme are internal to the module.

### Assets and fonts

- Category icons are Lucide (ISC) white-stroked PNGs at
  `playos-shell/assets/media_bar/icons/`, with the ISC text and pinned source commit beside
  them. They load once on first draw, never per frame; missing assets fall back to the
  procedural glyphs. Palette and layout remain PlayOS-original.
- Game icons keep using the existing manifest `assets/icon.png` loader.
- S28 uses raylib's default font. A bundled font is a polish item in S29; do not add one
  without a compatible licence.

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
| `playos-shell` | T1 removal (done); Media Bar core, wave, theme, root rail, Games column, routing, performance sanity |
| `playos-spec` | This sprint, Sprint 29, ADR-0014, roadmap/SUMMARY, Sprint 18 supersession |
| `playos-refdistro` | Bump the shell pin; shell LVGL flags already removed in T1 |
| `playos-memorymap` | STATUS: Sprint 18 superseded, S28 state and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S28-T1 | Retire the LVGL shell path: sources, CMake option, marker gate, vendored tree; keep `playos-lvgl` for the overlay | `playos-shell`, `playos-refdistro` | done |
| S28-T2 | Media Bar core: category/item model, layout fractions, focus, repeat, scrolling, eased transitions | `playos-shell` | done (host build; device checks parked) |
| S28-T3 | Wave background and theme tokens (palette, fonts, icon extents) | `playos-shell` | done (host build; device checks parked) |
| S28-T4 | Root rail with Games/Settings/Network/System; Games column; Settings/Network/System tab routing and return-to-category state | `playos-shell` | done (host build; device checks parked) |
| S28-T5 | Games experience: library rows with icons/metadata, detail panel, launch/quit path unchanged | `playos-shell` | done (host build; device checks parked) |
| S28-T6 | Close-out: result section, pins, roadmap/STATUS, frame-time evidence on the Games path | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done (Ally frame timings parked under S29-T7) |

---

## Acceptance Criteria (exit)

1. The shell binary contains no LVGL code or link dependency; `/data/config/lvgl-shell` has no effect.
2. The shell boots into the Media Bar with all four categories visible; d-pad/stick, A and B navigate without a dead end.
3. Games is native: library rows show icon/name/version, A opens the detail panel, Launch works, and B returns to the Games column. A still-running game follows the existing detail-screen safety path (terminate before leaving), not a new behaviour.
4. Settings opens `SCREEN_SETTINGS` with the current tab; Network and System open it on `TAB_NETWORK`/`TAB_SYSTEM`. B returns to HOME with the initiating category focused, and their functions are unchanged from the pre-sprint shell.
5. While busy on the Games path, median frame time is ≤ 12 ms on the ROG Ally; idle settles at ~8 fps.
6. `rcore_playos.c`, the game ABI, the overlay OSK, trusted IPC and the lifecycle transport are untouched.
7. No OpenXMB code, shader, icon or sound is present; “XMB”/“XrossMediaBar” does not appear in product strings or assets.
8. `SUMMARY.md`/`roadmap.md` are updated; the shell pin is bumped; the result section records the evidence.

---

## Test Strategy

- **Host build:** `cmake -B build && cmake --build build`. No UI automation exists; this proves compile/link only.
- **QEMU:** boot the dev image and screenshot the initial rail. QEMU has no gamepad, so category/item navigation and the Games detail are Ally checks; the routing table is verified there.
- **On device (ROG Ally):** controller matrix on the rail and Games; launch/background/resume/exit; frame-time log while busy; idle FPS after 30 s.
- **Unverified without hardware:** transition smoothness and the 12 ms frame budget are Ally-only claims; QEMU has no gamepad and no real GPU.

---

## QEMU evidence (2026-12-04)

- `make qemu-build` succeeded with shell `3c59fc7`; the guest `usr/bin/playos-shell`
  contains the Media Bar strings.
- Boot (KVM, virtio-gpu) reached `playos-init`, the compositor and the shell; `ShellReady`
  was registered.
- Guest log: `media_bar: category 0 (Games), games 4`.
- Capture: `playos-refdistro/docs/evidence/s28-media-bar-qemu-2026-12-04.png`. OCR reads
  `PlayOS`, `GAMES SETTINGS NETWORK SYSTEM`, `NAVIGATE A: SELECT`, `ROTATING SQUARES`.
- Category icons: all four Lucide PNGs loaded from
  `/usr/share/playos-shell/assets/media_bar/icons/`; the icon capture is
  `playos-refdistro/docs/evidence/s28-media-bar-icons-qemu-2026-12-04.png`, OCR
  `GAMES SETTINGS NETWORK`.
- The default stdvga `Virtual-1` produced a black capture with
  `Atomic commit failed: Out of memory`; virtio-gpu is required for QEMU visual checks
  (G-037).
- Still parked for the Ally: controller routing, Settings-tab dispatch, launch/return,
  idle/frame-time budget and touch.

### Ally evidence (2026-12-04)

- Dev Ally hot-swapped over SSH (no reburn): target shell/assets bind-mounted, shell PID 686.
- Guest log: all four icons loaded from
  `/usr/share/playos-shell/assets/media_bar/icons/`; `media_bar: category 0 (Games), games 14`;
  idle 7.4 fps.
- Captures:
  - `docs/evidence/s28-media-bar-ally-before-2026-12-04.png` — focused icon overlapped the
    label and neighbours painted over the focus.
  - `docs/evidence/s28-media-bar-ally-2026-12-04.png` — icon centred on the rail axis, focused
    row drawn last, label aligned with the icon.
- OCR after the fixes: `AUDIO SINE 1.0.0`, `BACKGROUND SCROLLING`,
  `GAMES SETTINGS NETWORK SYSTEM`, battery/profile/thermal.
- Fix landed in shell `f62d63f`: centred item icons, focused-row z-order, label alignment,
  larger uppercase hint.
- Still parked: full controller routing matrix, Settings-tab dispatch, launch/return,
  12 ms busy-frame budget and touch.

---

## Risks

| Risk | Mitigation |
|---|---|
| Frame budget regresses with icons/wave | Precompute geometry, batch draw calls, measure in T6 |
| Scope creeps into the other categories | They route to existing screens in this sprint; S29 owns them |
| Focus/repeat feels wrong on hardware | Edge-triggered moves plus a short repeat delay; tune on the Ally |
| Regressions in launch/quit | Reuse `screen_game_detail.c` logic; re-run the Sprint 7 lifecycle matrix |
| Category routing regresses Settings tabs | Set `settings_tab` before switching; restore the category on return; verify the tab matrix on device |
| GPL/trademark contamination | Reference only; Lucide/Permissive icons with notices; PlayOS palette; review product strings before close-out |

---

## Result

**Closed:** 2026-12-04. The LVGL shell path is retired and the raylib Media Bar is the shell UI.

**Delivered:** category/item model with focus, repeat, easing and scrolling (`media_bar.c/.h`); wave background and theme tokens; the HOME rail with Games/Settings/Network/System; the Games column with icons and metadata; the Game Detail panel; legacy `SCREEN_LIBRARY` navigation removed in S29.

**Evidence:** host build plus QEMU screenshot evidence; S29 adds Ally screenshots for the completed rail. Ally per-screen frame timings remain parked under S29-T7.
