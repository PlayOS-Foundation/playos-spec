# Sprint 28 — PlayOS Media Bar (Cross-Media-Bar Shell UI)

**Goal:** Replace the shell’s ad-hoc per-screen layouts with one reusable cross-media-bar interaction model — a horizontal category rail, a vertical item column, eased focus transitions and the existing animated wave background — implemented directly on the raylib PlayOS backend, after retiring the LVGL shell path.

**Primary outcome:** the shell boots into a PlayOS Media Bar, and every existing shell function (games, settings, network, system actions, recovery, installer) is reachable through the rail with controller and touch navigation, at the existing 60 fps / 8 fps idle policy.

**Status:** 🟢 In progress (2026-12-04) — T1 (LVGL shell retirement) landed; Media Bar implementation not started.

**Sequencing:** Supersedes [Sprint 18](Sprint-18.md) T11/T12 and implements [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md). It touches `playos-shell`, `playos-spec`, `playos-refdistro` pins and `playos-memorymap`. It is parallel-safe with S21/S23/S27 because it changes presentation only; S24’s Store screen targets this UI.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md), this sprint, [Sprint 18](Sprint-18.md) (the superseded LVGL port), `playos-shell/AGENTS.md`, `playos-shell/include/shell.h`, and `playos-shell/src/main.c` (screen dispatch and idle policy).

### State of the world (condensed — still authoritative)

- **Raylib is the only shell renderer.** `external/raylib` with `rcore_playos.c` owns Wayland/EGL/GLES2 and vsync. `PLAYOS_SHELL_USE_RAYLIB=OFF` is rejected at configure time.
- **LVGL is gone from the shell** as of this sprint’s T1: no `shell_lvgl.c`, `lv_screen_*.c`, `theme.c`, `PLAYOS_SHELL_EXPERIMENTAL_LVGL` option, `/data/config/lvgl-shell` marker or `external/lvgl` tree. Do not reintroduce any of them.
- **`playos-lvgl` stays in the image** for the overlay OSK (`playos-refdistro/src/playos-overlay`). It is not a shell dependency.
- **The raylib screens still exist** with their original `screen_*_enter/update/draw` contract: home, library, game detail, settings (including the network panel), recovery and installer.
- **Logic is already separable.** `screen_network.c` exports a `net_*` view API, `screen_recovery.c` exports log/rollback helpers, `screen_installer.c` exports `installer_confirm_start()`, and `screen_library.c` owns manifest discovery. Reuse these rather than rewriting data/IPC code.
- **Idle policy is a product feature.** After 0.6 s without input the shell settles at ~8 fps (`PLAYOS_IDLE_FRAME_INTERVAL`). Any animation or transition must mark the shell busy or it stutters.
- **`R1`/`L1` are free for rail jumps**; reserved SYSTEM/QUICK_MENU are handled in the shell’s input layer and must not be consumed by the rail.

### Gotchas that will cost hours

- **Licensing.** OpenXMB is GPLv3 and uses Vulkan/SDL2. Do not copy its source, shaders, icons, sounds or strings. Build an original Media Bar; see [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md).
- **Naming.** “XMB” and “XrossMediaBar” are Sony marks. Keep them out of product strings, logs, assets and store metadata; “PlayOS Media Bar” is the product name.
- **Fractions, not pixels.** Every dimension scales from `s->output_width`/`s->output_height`. The reference constants below are starting points, not values to hardcode.
- **No per-frame allocation.** The rail, item lists, icons and wave strips are built on enter; the frame loop only samples focus, eases values and draws.
- **Clear the frame first.** Every screen still calls `render_begin_frame()`; a forgotten clear leaves the previous screen visible (see `G-` entries in the memory map).
- **Recovery must survive without acceleration.** Do not make the recovery path depend on a shader, blur or GL feature that the software fallback lacks; `playos-recovery` remains the GL-free escape hatch ([ADR-0011](../adr/ADR-0011-recovery-ui.md)).
- **The game owns the screen.** The shell stays suspended while a game is foreground; the rail must not react to input or animate then.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 28 — PlayOS Media Bar, a cross-media-bar shell UI on raylib.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-28.md and
/home/nikmes/playos/playos-spec/src/adr/ADR-0014-shell-ui-media-bar.md.
Also read playos-shell/AGENTS.md, playos-shell/include/shell.h and playos-shell/src/main.c.
Sprint 18 (the LVGL port) is superseded; its code has been removed and must not return.

WORK ISOLATED: implement only in /home/nikmes/playos/playos-shell. playos-spec and
playos-refdistro are read-only except for the close-out task.

DELIVERABLE: one reusable Media Bar presentation layer (category rail, item column, focus,
scrolling, eased transitions, wave background) used by Home, Library, Game Detail, Settings,
Network, System, Recovery and Installer, with all existing shell functions preserved.
Controller and touch navigation must match the existing contract; busy frames stay under the
12 ms median budget at 60 fps and idle remains ~8 fps. Do not copy code or assets from OpenXMB
(GPLv3), and do not use the XMB name in product strings.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb &&
git -C playos-shell log --oneline -3. Then follow the task order in Sprint-28.md,
committing per task. Build with cmake -B build && cmake --build build. Do not start T12.
```

---

## Decisions locked

1. **Raylib is the sole renderer** — no second backend, no widget toolkit, no texture-upload UI layer. [ADR-0006](../adr/ADR-0006-ui-framework.md) stands; [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md) withdraws its LVGL amendment.
2. **The interaction model is a cross-media bar** — horizontal categories, vertical items, focus-centred animation. Screens that are safety-critical keep a linear flow inside the model.
3. **Original implementation and assets** — OpenXMB is reference only; no GPL code, no Sony-derived icons/names.
4. **The screen state machine is unchanged** — `enum playos_screen`, `shell_switch_screen()` and the `enter/update/draw` contract stay. The Media Bar is presentation, not a new router.
5. **One global state struct** — new fields live in `struct playos_shell`; no new mutable globals.
6. **Data/IPC stays where it is** — reuse `net_*`, recovery helpers, `installer_confirm_start()`, the manifest loader and the trusted launch path.
7. **Idle policy and first-frame rule are untouched** — animations mark busy; the shell draws nothing while a game is foreground.
8. **LVGL does not return to the shell** — the overlay OSK is the only LVGL client.

---

## Design

### Interaction model

- **Rail (horizontal):** categories at a shared baseline; the focused category sits near the horizontal centre-left, neighbours scale down and fade with distance.
- **Column (vertical):** the focused category’s items fan vertically through a focus row; items scale and brighten at focus, neighbours fade by distance. Scrolling keeps the focused row in view.
- **Transitions:** ~250 ms category, ~200 ms item, eased (ease-out or critically damped). Input during a transition retargets rather than queues.
- **Focus movement:** d-pad/left stick L/R changes category, U/D changes item, A activates, B backs out one level (item detail → column → root). L1/R1 jump by page. Edge-triggered presses drive discrete moves; held input repeats after a short delay.
- **Background:** three or more sine ribbons flowing horizontally, layered with depth alpha. Precompute strip geometry per frame from a small number of segments; do not allocate.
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

### Categories and screen mapping

| Category | Items | Existing function reused |
|---|---|---|
| **Games** | Installed games, then “All games” | `screen_library.c` manifest scan, `screen_game_detail.c` launch/quit path |
| **Settings** | Display, Audio, Power, System, Network, Input, Appearance | `screen_settings.c` actions and `settings_*` helpers |
| **Network** | Wi-Fi state, AP list, Rescan, Disconnect | `net_*` view API + system OSK flow |
| **System** | Check/apply update, Install PlayOS, Restart, Power off, Recovery | update rows, `installer_confirm_start()`, trusted IPC |

- **Game Detail** is an item-detail panel in the Games column (not a separate visual world): title, version, icon, description, Launch, and B to return.
- **Settings sub-panels** keep the existing row semantics (LEFT/RIGHT adjusts values, A activates). They may remain full-screen panels styled like the Media Bar; they do not need their own rail.
- **Recovery** keeps its five-row linear menu and confirm/log views, restyled to match; it must remain usable under the software path.
- **Installer** keeps picker → hold-A confirm → progress → success/error, restyled to match; the worker and IPC are untouched.

### Reuse and file plan

| File | Role |
|---|---|
| `src/media_bar.c/.h` | category/item model, focus, repeat, scrolling, easing, draw primitives |
| `src/media_bar_background.c` | layered wave |
| `src/media_bar_theme.c/.h` | palette, font scale, icon extents |
| `src/screen_home.c` | root scene: categories + the Games column entry point |
| `src/screen_library.c` | Games column + item rows |
| `src/screen_game_detail.c` | detail panel |
| `src/screen_settings.c` | Settings category and sub-panels |
| `src/screen_network.c` | Network category over the existing `net_*` API |
| `src/screen_recovery.c`, `src/screen_installer.c` | restyle, flow unchanged |
| `src/main.c`, `include/shell.h` | Media Bar state, dispatch, busy expression; no router rewrite |
| `playos-refdistro` | pins only; the shell LVGL flags are already removed |

Removed by T1 and must stay removed: `src/lv_screen_*.c`, `src/lv_screens.h`, `src/shell_lvgl.c/.h`, `src/theme.c/.h`, `external/lvgl`, the `PLAYOS_SHELL_EXPERIMENTAL_LVGL` option, and the `lvgl-shell` marker.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | T1 removal (done); Media Bar core, wave, theme, all screen ports, input/touch polish, performance fixes |
| `playos-spec` | This sprint, ADR-0014, roadmap/SUMMARY, Sprint 18 supersession, forward references updated |
| `playos-refdistro` | Bump the shell pin; remove shell LVGL build flags (already done in T1); no partition or init changes |
| `playos-memorymap` | STATUS: Sprint 18 superseded, Sprint 28 state and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S28-T1 | Retire the LVGL shell path: sources, CMake option, marker gate, vendored tree; keep `playos-lvgl` for the overlay | `playos-shell`, `playos-refdistro` | done |
| S28-T2 | Media Bar core: category/item model, layout fractions, focus, repeat, scrolling, eased transitions | `playos-shell` | not started |
| S28-T3 | Wave background and theme tokens (palette, fonts, icon extents) | `playos-shell` | not started |
| S28-T4 | Root scene: four-category rail, Games column, status bar integration | `playos-shell` | not started |
| S28-T5 | Library as the Games column; Game Detail as an item panel | `playos-shell` | not started |
| S28-T6 | Settings category + sub-panels (Display, Audio, Power, System, Network, Input, Appearance) | `playos-shell` | not started |
| S28-T7 | Network category: link state, AP list, rescan/disconnect, OSK passphrase flow | `playos-shell` | not started |
| S28-T8 | System category: update rows, installer entry, restart/power-off, recovery entry | `playos-shell` | not started |
| S28-T9 | Recovery and Installer restyle; flow and safety paths unchanged | `playos-shell` | not started |
| S28-T10 | Touch navigation, focus/animation polish, empty/error states | `playos-shell` | not started |
| S28-T11 | Performance pass: busy-frame budget, idle policy, per-screen measurements | `playos-shell` | not started |
| S28-T12 | Close-out: result section, pins, roadmap/STATUS, on-device evidence | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. The shell binary contains no LVGL code or link dependency; a configure with the old `-DPLAYOS_SHELL_EXPERIMENTAL_LVGL=ON` fails or is ignored, and `/data/config/lvgl-shell` has no effect.
2. The shell boots into the Media Bar: four categories (Games, Settings, Network, System), a focused column, and the wave background. Controller d-pad/stick and A/B navigate without a dead end.
3. Games: library rows include icons and metadata; A opens the detail panel; Launch/resume/background/exit behave exactly as before; B returns without terminating a foreground game.
4. Settings, Network and System expose the same actions as the current screens, including brightness, theme/appearance, Wi-Fi scan/connect via the OSK, update check/apply, install, restart and power-off.
5. Recovery and Installer keep their linear safety flows; the installer still reaches success and error cards, and recovery still works under the software path.
6. While busy, median frame time is ≤ 12 ms on the ROG Ally; idle settles at ~8 fps with the existing input latency.
7. `rcore_playos.c`, the game ABI, the overlay OSK, trusted IPC and the lifecycle transport are untouched.
8. No OpenXMB code, shader, icon or sound is present; “XMB”/“XrossMediaBar” does not appear in product strings or assets.
9. `SUMMARY.md` and `roadmap.md` are updated; the shell pin is bumped; the result section records the evidence.

---

## Test Strategy

- **Host build:** `cmake -B build && cmake --build build` with warnings as before. No UI automation exists; this proves compile/link only.
- **QEMU:** boot the dev image, confirm the shell starts the Media Bar, screenshots of the root scene and at least one sub-panel, and no crash on category/item changes.
- **On device (ROG Ally):** controller and touch matrix across every category; launch/background/resume/exit; Wi-Fi scan + OSK connect; brightness and appearance; update check; install success/failure; recovery entry; frame-time log for each busy screen; idle FPS after 30 s.
- **Unverified without hardware:** touch feel, transition smoothness, and the 12 ms frame budget are Ally-only claims; QEMU has no gamepad and no real GPU.

---

## Risks

| Risk | Mitigation |
|---|---|
| Frame budget regresses with icons/wave | Precompute geometry, batch draw calls, measure per screen in T11; keep the 12 ms trigger |
| Scope balloons across seven screens | Land the core + Games vertical slice first (T2–T5), then convert one screen per commit |
| Recovery becomes GL-dependent | Keep the recovery flow free of blur/shaders; verify with the software path and `playos-recovery` |
| GPL/trademark contamination | Reference only; original icons and palette; review product strings before close-out |
| Focus/repeat feels wrong on hardware | Edge-triggered moves plus a short repeat delay; tune on the Ally, not in QEMU |
| Regressions in trusted flows | Do not touch IPC; re-run the Sprint 7/14/16/17 functional matrices in T11 |

---

## Result

**Closed:** — (filled at close-out).
