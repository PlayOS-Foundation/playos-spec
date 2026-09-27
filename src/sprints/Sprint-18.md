# Sprint 18 — LVGL Shell UI (full port, themed)

**Goal:** Replace the shell's hand-drawn raylib screens with a full LVGL v9
widget-layer UI — the direction Sprint 22's go/no-go was chartered to enable —
while keeping `rcore_playos.c`, the Wayland/EGL lifecycle, the game ABI, and the
trusted control plane untouched. The port ships with a real theme subsystem and
its first two themes, **Dark** and **Blue**, selectable live from Settings and
persisted across boots.

**Primary outcome:** every shell screen (Home, Library, Game Detail, Settings,
Recovery, Installer) renders through LVGL at the shell's frame budget, is fully
controller- and touch-navigable, and restyles instantly when the user switches
theme — with the raylib drawing path retired only after all screens are
converted and validated on the ROG Ally.

---

## Why This Sprint Exists

Sprint 22 verified **GO for Path 1** (LVGL as a widget layer over raylib):
7.3–8.0 ms/frame on-device, correct colours, controller navigation working, and
the game ABI untouched. The OSK (Sprint 17) then took the same machinery to
production. What remains is the *actual* port the spike was gating: hand-drawn
raylib screens are laborious to extend (every row, tab, pill and chevron is
custom `render_draw_*` code), and a widget toolkit buys lists, focus, scrolling,
animations and themes in exchange for one careful integration.

The theme requirement is the first consumer of that leverage: a palette-driven
LVGL style layer makes Dark/Blue a data change, not a per-screen drawing change.

---

## Start Condition Checklist

- [x] Sprint 22 GO recorded; Path 1 rendering proven on-device
- [x] `liblvgl` (v9.5.0) packaged and shipped in the image (`playos-lvgl`)
- [x] ARGB8888 + partial-upload renderer proven by the OSK (Sprint 17/22)
- [x] Controller (d-pad/A/B) and touch indev mappings proven
- [x] MVP smoke test 19/19 PASS; shell is stable and user-validated
- [x] `/data/config/*` persistence pattern exists (screenshot toggle)

---

## Decisions Locked for This Sprint

1. **Path 1 stays the renderer for the first converted screens** — LVGL renders
   into a raylib texture; raylib keeps the window, GL context and vsync.
   ADR-0006 remains in force (raylib is still the rendering framework; LVGL is a
   widget layer *inside* it). No ADR change is required for Path 1.
2. **Logic/view split** — the screen state machine, trusted IPC handlers, launch
   flows and installer worker stay exactly as they are. This sprint replaces the
   `screen_*_draw()`/`screen_*_update()` presentation and per-screen input with
   LVGL screens and groups. `main.c`'s event loop and lifecycle invariants are
   not re-architected.
3. **Hybrid rollout behind a runtime marker** — `PLAYOS_SHELL_LVGL=1` or
   `/data/config/lvgl-shell` selects the LVGL shell (same pattern as the
   spike). The raylib path remains the fallback until the final task removes it.
4. **The OSK is out of scope** — it already is LVGL and already lives in the
   overlay. This sprint does not move it, merge it, or change its protocol.
5. **Themes are palette-driven** — a single `playos_theme` struct with two
   instances (Dark, Blue). Adding a third theme later is data, not code.
6. **Path 3 (`LV_USE_WAYLAND`) is not on the table** for this sprint. If a real
   screen busts the Path 1 frame budget, the sprint switches to **Path 2**
   (LVGL GPU draw unit) and re-opens ADR-0006 with measurements.

---

## Scope

### In Scope

| Area | Work |
|---|---|
| Core module | Promote `lvgl_spike.c` into `shell_lvgl.c`: ARGB8888 display, `LV_DISPLAY_RENDER_MODE_PARTIAL`, sub-rect `flush_cb`, tick pump, marker gating |
| Input | Keypad indev (d-pad = NEXT/PREV gridnav, A = enter, B = escape) + pointer indev from libplayos touch; per-screen `lv_group` focus |
| Theme subsystem | Palette struct, Dark + Blue style sets, live re-apply, `/data/config/theme` persistence, Appearance selector in Settings |
| Screens | Home, Settings (incl. Appearance), Library, Game Detail, Network, Recovery, Installer — converted in that order |
| Idle policy | LVGL animations/timers mark the shell busy so they don't stutter at the 8 fps idle pace (Sprint 22 consequence) |
| Retirement | After all screens pass on-device, remove the raylib path and the marker |

### Explicitly Out of Scope

- `rcore_playos.c`, Wayland/EGL ownership, vsync, game ABI (`Path 3` excluded)
- The overlay, the OSK, and their protocols
- New trusted IPC, new control-plane features, or any change to `playos-init`
- More than two themes in this sprint (the subsystem must make more *cheap*)
- Rendering *games* through LVGL

---

## Design

### Architecture

```
main.c event loop ── (unchanged) ── trusted IPC, lifecycle, idle policy
        │
        ├── marker on? ──> shell_lvgl.c: lv_tick + lv_timer_handler + draw texture
        │        (screens = lv_obj trees, groups, theme styles, indevs)
        └── marker off? ─> existing raylib screen_*_draw path (fallback)
```

- `shell_lvgl.c` owns: one display, one full-screen texture, the two indevs,
  screen construction/destruction, and the theme application.
- Each converted screen is a small `lv_screen_*.c` module with the same
  `screen_*_enter/update/draw` entry points behind a compile-time switch, so the
  state machine in `main.c` never knows which renderer is active.
- Screen data (game list, network scan results, boot slot info) is the *same*
  struct data the raylib screens read; only the presentation changes.

### Rendering path and the Path 2 trigger

- Start on **Path 1** with partial uploads (already proven by the OSK). Upload
  only dirty rects; invalidate the whole screen on screen-enter.
- **Measured trigger:** if any converted screen exceeds **12 ms/frame median**
  while busy on the Ally (60 fps budget is 16.7 ms; 12 ms leaves vsync headroom),
  stop converting new screens and re-evaluate **Path 2** (LVGL GPU draw unit)
  with before/after numbers. Path 1 may still be kept for low-density screens;
  the decision is recorded in this doc.
- Frame-time measurement reuses the Sprint 14/22 method (shell frame log lines).

### Input mapping (proven in Sprint 22, carried over)

| Physical | LVGL |
|---|---|
| D-pad up/down | `LV_KEY_PREV` / `LV_KEY_NEXT` (group gridnav) |
| D-pad left/right | `LV_KEY_LEFT` / `LV_KEY_RIGHT` (within widget, e.g. tabs) |
| A | `LV_KEY_ENTER` |
| B | `LV_KEY_ESC` |
| Touch | pointer indev from `playos_input_get_touch_state()` |

Level (held) sampling, not edge sampling — Sprint 22's finding that
`shell_input_button_pressed()` sampling drops taps.

### Widgets — LVGL's set, themed, not re-invented

The shell uses **only LVGL's built-in widget set**, composed and styled — we do
not write custom widget implementations:

- structure/layout: `lv_obj` containers, flex/grid layouts
- text: `lv_label`; images/icons: `lv_image`
- actions: `lv_button`, `lv_buttonmatrix`; rows/lists: `lv_list`/`lv_list_btn`
- forms: `lv_tabview`, `lv_dropdown`, `lv_switch`, `lv_textarea`, `lv_roll`
- feedback: `lv_bar` (progress/install), `lv_spinner`, `lv_msgbox`

"Nice and slick" is achieved entirely through the theme/style layer: palettes,
fonts, radii, spacing, focus glow and short transitions applied to those
widgets. If a widget does not exist in LVGL, we compose it from `lv_obj` +
styles — we never draw our own controls. The OSK (overlay) already follows this
rule and is the reference for how the shell should look and behave.

### Theme subsystem

```c
struct playos_theme {
    const char *id;              /* "dark" | "blue"   */
    lv_color_t  bg;              /* screen background */
    lv_color_t  surface;         /* cards, panels     */
    lv_color_t  panel;           /* list rows, inputs */
    lv_color_t  text;            /* primary           */
    lv_color_t  text_secondary;  /* hints, values     */
    lv_color_t  accent;          /* selection, CTA    */
    lv_color_t  accent_focus;    /* focus glow        */
    lv_color_t  danger;          /* errors, confirm   */
};
```

| Token | Dark (default, today's look) | Blue |
|---|---|---|
| `bg` | `#0B0B0F` | `#0A0E1A` |
| `surface` | `#14141B` | `#111729` |
| `panel` | `#1B1B24` | `#182035` |
| `text` | `#F2F2F5` | `#EDF2FF` |
| `text_secondary` | `#9BA0AC` | `#8FA0C0` |
| `accent` | `#E8B45A` (amber, current) | `#4C9AFF` |
| `accent_focus` | `#F2A93B` | `#3B82F6` |
| `danger` | `#E5484D` | `#E5484D` |

- Applied as LVGL styles on the active screen's objects plus a base style on
  `lv_obj`, so theme switch = write styles + `lv_obj_report_style_change()` on
  the active screen; future screens pick the active theme at construction.
- **Slickness rules:** Montserrat (already shipped), 40 px headers / 24–28 px
  body at 1080p, rounded `surface`/`panel` corners, subtle `LV_OPA_90` focus
  glow, list rows with press feedback, screen transitions limited to a short
  fade/slide *and* the busy flag (no animation while idle).

### Settings → Appearance

- New **Appearance** tab in Settings (alongside System/Input/Network): two
  selectable cards, **Dark** and **Blue**, each with a live colour swatch; A
  selects, applies instantly, writes `/data/config/theme` (single line
  `dark` or `blue`), and marks the shell busy for the restyle.
- Boot: shell reads `/data/config/theme` at startup; missing file = `dark`.

---

## Screen Conversion Order

| Step | Screen | Why this order |
|---|---|---|
| 1 | **Home** | Simplest screen; proves the core module, input and theme end-to-end |
| 2 | **Settings + Appearance** | Delivers the theme selector (the visible ask) and exercises tabs/rows |
| 3 | **Library** | Lists/scroll + PNG icon decoding; first data-heavy screen |
| 4 | **Game Detail** | Rows + launch CTA; reuses the launch IPC unchanged |
| 5 | **Network** | List + scan + the Wi-Fi OSK flow (`playos_input_request_text`, unchanged) |
| 6 | **Recovery** | Small and low-risk, but must stay usable without GL (kept in raylib path if needed) |
| 7 | **Installer** | Highest-risk flow; converted last, behind the same marker |

After each step: device validation on the Ally (marker on = LVGL, marker off =
raylib regression check for the *not yet converted* screens).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S18-T1 | Sprint doc + roadmap/post-mvp wiring; record Path 1 port decision (ADR-0006 note) | `playos-spec` | not started |
| S18-T2 | `shell_lvgl.c` core module: ARGB8888 + PARTIAL display, flush_cb, tick pump, indevs, marker gate | `playos-shell` | not started |
| S18-T3 | Theme subsystem: palette struct, Dark + Blue style sets, live re-apply, `/data/config/theme` persistence | `playos-shell` | not started |
| S18-T4 | Convert Home screen | `playos-shell` | not started |
| S18-T5 | Convert Settings + add Appearance tab with theme selector | `playos-shell` | not started |
| S18-T6 | Convert Library (list/scroll + game icons) | `playos-shell` | not started |
| S18-T7 | Convert Game Detail | `playos-shell` | not started |
| S18-T8 | Convert Network (AP list + OSK passphrase flow) | `playos-shell` | not started |
| S18-T9 | Convert Recovery | `playos-shell` | not started |
| S18-T10 | Convert Installer (progress/errors) | `playos-shell` | not started |
| S18-T11 | Retire the raylib shell path + marker; final on-device acceptance | `playos-shell` | not started |
| S18-T12 | Frame-budget measurement + Path 1/2 decision recorded; spec/pins updated | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. **Marker on** boots the LVGL shell; **marker off** still boots the raylib
   shell for every screen not yet converted (until S18-T11 removes it).
2. All six screens render and are fully navigable by controller (d-pad + A/B)
   and touch.
3. **Themes:** Dark (default) and Blue are selectable in Settings → Appearance;
   the switch restyles the current screen instantly and every other screen on
   entry; the choice survives reboot via `/data/config/theme`.
4. **Frame budget:** while busy, median frame time ≤ 12 ms on the Ally; any
   screen above that stops the port and triggers the recorded Path 2 decision
   (S18-T12).
5. **Idle policy intact:** 8 fps idle preserved; LVGL animations/timers mark the
   shell busy and run at full rate.
6. **Trusted flows unchanged and re-verified on the Ally:** game launch/resume/
   background/exit, installer start → progress → success/error, recovery entry,
   Wi-Fi connect via the OSK.
7. `rcore_playos.c`, the game ABI, the overlay and the OSK are untouched.
8. Spec updated: this doc's result section filled in, `roadmap.md` + `post-mvp.md`
   reflect Sprint 18, component pins bumped.

---

## Test Strategy

- **Per-step device pass** (Ally, marker on/off): navigation, theme switch, the
  flow's trusted IPC behaviour, and a screenshot pair for evidence.
- **Frame-time log** (shell FPS lines, busy state) after each step; S18-T12
  tabulates per-screen medians.
- **Theme matrix:** each screen × each theme, plus boot-persistence and
  missing-file default.
- **Regression:** MVP smoke checklist (Sprint 14) re-run before S18-T11
  retirement.

## Risks

| Risk | Mitigation |
|---|---|
| Software rasterization too slow on a full 1080p screen | 12 ms trigger → Path 2 (GPU draw unit); measured, not assumed |
| Regression on a stable, user-validated shell | Hybrid marker + screen-by-screen + fallback until T11 |
| Icons/PNG decoding in LVGL | Verify LVGL image decoder early (S18-T6); fall back to pre-decoded raylib textures fed to `lv_image` |
| Idle-policy stutter | LVGL animations mark shell busy (Sprint 22 consequence) |
| Installer screen regression | Converted last; run the installer flow on-device before retirement |
