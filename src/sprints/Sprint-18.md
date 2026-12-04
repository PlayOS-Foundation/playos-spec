# Sprint 18 — LVGL Shell UI (full port, themed)

**Status:** ⛔ Superseded (2026-12-04) by [Sprint 28](Sprint-28.md) and [Sprint 29](Sprint-29.md) via [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md). T1–T10 landed the LVGL port; T11/T12 are cancelled and the LVGL shell code has been removed. The history remains for reference.

**Goal:** Replace the shell's hand-drawn raylib screens with a full LVGL v9
widget-layer UI — the direction Sprint 22's go/no-go was chartered to enable —
while keeping `rcore_playos.c`, the Wayland/EGL lifecycle, the game ABI, and the
trusted control plane untouched. The port ships with a real theme subsystem and
its first two themes — **Blue** (default) and **Dark** — selectable live from
Settings and persisted across boots.

**Primary outcome:** every shell screen (Home, Library, Game Detail, Settings,
Recovery, Installer) renders through LVGL at the shell's frame budget, is fully
controller- and touch-navigable, and restyles instantly when the user switches
theme — with the raylib drawing path retired only after all screens are
converted and validated on the ROG Ally.

---

## Handover for a new agent — start here

This is a spec-first, already-started sprint. Everything in this document is
locked unless a device measurement says otherwise; do not re-litigate it.

### Where things stand

- **T1 done, T2 done, T3 done, T4 done (2026-09-27).** The spike is promoted to
  `playos-shell/src/shell_lvgl.c/.h` (ARGB8888 + `LV_DISPLAY_RENDER_MODE_PARTIAL`,
  sub-rect `flush_cb` with B,G,R,A→R,G,B,A swap, tick pump, keypad indev on
  held-level `shell_input_button_held()`, pointer indev from
  `playos_input_get_touch_state()`, `/data/config/lvgl-shell` marker gate).
  `main.c` routes update+draw through LVGL when the marker is present and keeps
  the raylib path otherwise; the LVGL full-rate hint is wired into the S14 P4
  idle `busy` expression. `lv_conf.h` enables the Sprint 18 widget set
  (tabview/dropdown/switch/roller/spinbox/spinner/msgbox/buttonmatrix) plus
  Montserrat 24/28/40.
- **T3 (`theme.c/.h`)**: `playos_theme` palette struct with Blue (default) and
  Dark instances; shared LVGL style bundle (`screen/surface/panel/text/
  text_secondary/button/focus`) that screens add **by reference**; live
  re-apply via `playos_theme_set()` = rebuild styles + persist +
  `lv_obj_report_style_change()` per style; `/data/config/theme` persistence
  (`blue`|`dark`, missing file = blue).
- **T4 (`lv_screen_home.c`)**: the Home screen is converted — themed wordmark +
  subtitle, Library/Settings menu (focusable, A activates through
  `shell_switch_screen()`, so the library scan / settings Wi-Fi scan still run),
  system-info footer and navigation hint; fraction-of-screen layout only.
  `shell_lvgl.c` dispatches `SCREEN_HOME` to the real builder; every other
  screen keeps the placeholder until its task lands.
- **T5 (`lv_screen_settings.c`)**: Settings is converted — a themed LVGL
  tabview (Display, Audio, Power, System, Network, Input, **Appearance**).
  Info tabs are label/value rows; System has the full action set (screenshot
  toggle, Power Off/Restart with an LVGL confirm overlay, update rows, install
  row) reusing the exported logic layer; Display's brightness row adjusts with
  LEFT/RIGHT; the Input tab is a simplified diagnostic (raw evdev, held-button
  chips, LT/RT bars refreshed by an LVGL timer while active); Network is a
  placeholder until T8. **Appearance** shows Blue/Dark theme cards with colour
  swatches — A applies through `playos_theme_set()` (instant restyle +
  `/data/config/theme` persistence) and the Active tag follows the switch.
- **T6 (`lv_screen_library.c`)**: the Library is converted — a scrolling,
  focusable game list (icon + name + version per row) built from the same
  game arrays `screen_library_enter()` fills. PNG icons decode through LVGL's
  bundled lodepng (`LV_USE_LODEPNG=1`, enabled in all three `lv_conf.h`
  copies); games without an icon get a themed "?" placeholder. Empty state
  has a Back row. A opens Game Detail via `shell_switch_screen()`, B returns
  Home.
- **T7 (`lv_screen_game_detail.c`)**: Game Detail is converted — title,
  version, icon (lodepng or "?" placeholder), wrapped description and an
  accent **Launch** CTA. A launches through `playos_trusted_launch_game()`;
  B terminates a running game and returns to the Library (the raylib screen's
  safety path, preserved).
- **T8 (Network panel)**: the Settings → Network tab is converted — link
  state (Wi-Fi/LAN/IP), OSK passphrase mirror, a scrollable AP list with
  signal bars + security, Rescan/Disconnect buttons, and the message line.
  `screen_network.c` exports its scan/status/connect/OSK logic as a view API
  (`net_*`), so the raylib and LVGL panels share one logic layer; the system
  OSK flow is unchanged (shell asks via `playos_input_request_text()`, mirrors
  text, commits on Done). A 200ms LVGL timer drives the panel only while the
  tab is active, and `shell_lvgl.c` gates both indevs while the OSK owns the
  controller.
- **T9 (`lv_screen_recovery.c`)**: Recovery is converted — the menu (Reboot /
  Shutdown / Factory Reset / Rollback / View Logs), a confirm view for Factory
  Reset, the log file list and the log tail content view. Trusted actions and
  the log readers reuse `recovery_log_load/tail` + `recovery_rollback`
  exported from `screen_recovery.c`.
- **T10 (`lv_screen_installer.c`)**: the installer front-end is converted —
  disk picker, destructive confirm (hold A for three seconds with a live
  hold bar), the worker's progress bar + step labels, the success card
  (Reboot now / Stay) and the error card (Back to picker). The trusted
  handoff is the shared `installer_confirm_start()`; progress events keep
  arriving through the main-loop IPC pump. All per-screen LVGL timers
  (Settings Input/Network, installer) now guard on `current_screen` so they
  cannot touch widgets after leaving their screen.
- **T2–T10 validated in QEMU** (dev image, marker disk): shell log shows
  `LVGL shell enabled (marker /data/config/lvgl-shell)` →
  `theme: dark (config /data/config/theme)` (with the file) or
  `theme: blue (config /data/config/theme)` (missing file) →
  `LVGL: display 1920x1080, ARGB8888, PARTIAL render` →
  `LVGL home: screen built` →
  `LVGL: 1 flush rects, avg 8100.0 KiB each`. **Recovery was exercised end to
  end** by booting with `playos.recovery` on the kernel cmdline:
  `LVGL recovery: screen built` in the log. Host builds clean with
  `PLAYOS_SHELL_EXPERIMENTAL_LVGL` ON and OFF. QEMU has no gamepad, so the
  interactive Settings/Library passes are parked below (the new binary boots
  and renders Home/Recovery end to end). On-device checks are parked (Ally not
  in session).
- **First on-device feedback (Ally, SSH):** Library → Game Detail launch/quit
  works. The raylib Settings switched tabs with the shoulder buttons, but the
  LVGL tabview only had d-pad LEFT/RIGHT + A on the tab bar — L1/R1 did
  nothing. Fixed: `shell_lvgl_frame()` forwards L1/R1 to
  `lv_screen_settings_shoulder(±1)` (wraps the strip, same side effects as the
  tab-bar path). Dev USB image rebuilt with the fix and the `/data/config/
  lvgl-shell` marker re-seeded.
- Sprint 22 recorded **GO for Path 1**; the OSK
  (`playos-refdistro/src/playos-overlay/osk.c`, Sprint 17) remains the
  production reference for the same machinery.
- The MVP is **19/19 PASS**. Do not break `rcore_playos.c`, the game ABI, the
  overlay/OSK, or the trusted IPC.

### Parked on-device verification (T2–T4)

Repro when the Ally is available (exact steps; expected evidence in brackets):

1. Flash/install the dev image built with `BR2_PACKAGE_PLAYOS_SHELL_LVGL_SPIKE=y`;
   `touch /data/config/lvgl-shell` (as root over SSH), then reboot.
   [shell log: `LVGL shell enabled (marker /data/config/lvgl-shell)` +
   `LVGL: display 1920x1080, ARGB8888, PARTIAL render` +
   `LVGL home: screen built`]
2. Screenshot Home: "PlayOS" wordmark, "Gaming Console OS" subtitle, two
   focusable menu rows (Library, Settings), the system-info footer and the
   navigation hint. Focus ring visible on the first row.
3. Theme matrix: with no `/data/config/theme` the shell logs `theme: blue`
   and the Home focus ring is blue `#3B82F6`; write `dark` to
   `/data/config/theme` and reboot → `theme: dark`, focus ring amber
   `#F2A93B`, background `#0B0B0F`. Screenshot each.
4. Byte-order proof: red/blue swatches render in the right order (same check
   the spike used; if a third theme ever adds a red swatch, verify it then).
5. Input on Home: d-pad moves focus between Library and Settings; A on
   Library logs `LVGL home: Library selected` and shows the Library
   placeholder; A on Settings logs `LVGL home: Settings selected` and shows
   the Settings placeholder. B does nothing on Home. Touch taps activate the
   row under the finger.
6. Live re-apply (API-level, until the Settings → Appearance selector lands in
   T5): `playos_theme_set("blue")` then `playos_theme_set("dark")` restyles
   the visible Home in one frame and persists `dark` to `/data/config/theme`
   (verify by rebooting).
7. Marker off (`rm /data/config/lvgl-shell` + reboot): the raylib shell boots
   unchanged (regression check for the not-yet-converted screens).

### Parked on-device verification (T5 — Settings + Appearance)

QEMU cannot exercise this (no gamepad/touch), so the interactive pass is the
Ally check:

1. Home → Settings (A on "Settings"): `LVGL settings: screen built` in the
   log; screenshot the tab bar (7 tabs) and the Display tab.
2. Tab bar: d-pad LEFT/RIGHT moves along the tabs, A activates the selected
   tab; d-pad UP/DOWN moves focus between the tab bar and the content rows;
   B returns to Home.
3. Display tab: focus the Brightness row, LEFT/RIGHT steps by 5% and the row
   label updates; the backlight changes on device.
4. System tab: screenshot toggle row flips ON/OFF and persists; Power Off and
   Restart open the confirm overlay (A confirms, B cancels); Check/Apply/
   Restart-to-apply rows behave as in the raylib Settings.
5. **Appearance tab**: screenshot both theme cards with their swatches; A on
   Dark restyles the whole screen instantly, the Active tag moves to Dark,
   `theme: switched to dark` is logged, `/data/config/theme` contains `dark`,
   and the choice survives reboot. A on Blue reverts.
6. Input tab: chips light while buttons are held; LT/RT bars follow the
   triggers; the tab runs at full rate while active and the shell settles
   back to ~8 fps idle after leaving it.
7. Network tab: now the real panel (see the T8 checklist below).

### Parked on-device verification (T6 — Library)

QEMU cannot enter the Library (no gamepad), so the list pass is the Ally check:

1. Home → Library (A on "Library"): `LVGL library: screen built (N games)` in
   the log; screenshot the list with the first row focused.
2. Scroll: d-pad UP/DOWN moves focus through the rows and the list scrolls the
   focused row into view; long lists stay reachable (scroll-on-focus).
3. Icons: games with `assets/icon.png` show their PNG icon (lodepng path);
   games without one show the themed "?" placeholder; no decoder errors in the
   log.
4. A on a row logs `LVGL library: <name> selected` and opens Game Detail
   (which is still the placeholder until T7); B returns Home.
5. Touch: tapping a row focuses and activates it (pointer indev).
6. Empty state (delete `/data/games/*` and reboot): "No games installed." +
   the hint line, a focusable Back row, B returns Home.

### Parked on-device verification (T7 — Game Detail)

QEMU cannot navigate into Game Detail (no gamepad), so the Ally check is:

1. Library → A on a game: `LVGL game detail: screen built (<name>)` in the
   log; screenshot the title, version, icon/placeholder, description and the
   Launch CTA.
2. A on Launch: `game_detail: launching '<id>' via IPC` + `launch accepted`;
   the game runs foreground; on exit the shell returns to Game Detail.
3. B returns to the Library; if B is pressed while the game is still
   foreground-adjacent, the running game is terminated first (same safety
   path as the raylib screen).
4. Touch: tapping Launch activates it; tapping anywhere else does nothing.

### Parked on-device verification (T8 — Network panel)

QEMU boots the panel's binary but has no Wi-Fi radio or gamepad, so the Ally
check is:

1. Settings → Network: link-state row shows "Not connected"/"Connecting..."/
   "Connected - `<ssid>`"; LAN and IP rows appear only when they have values.
2. Scan: the list shows "Scanning..." then the AP rows (SSID, 1–4 signal
   bars, security right-aligned); "No networks found" when empty. The panel
   rescans every ~20s while the tab is active and is paused off-tab.
3. d-pad UP/DOWN moves focus through the rows (list scrolls into view); A on
   an open network connects immediately; A on a secured network opens the
   system OSK.
4. OSK flow: while the OSK is up the shell's own controls are gated (d-pad
   and touch act only on the OSK); the panel mirrors the masked passphrase
   with a trailing cursor; Done commits and connects; B cancels ("Cancelled"
   in the message line).
5. Rescan and Disconnect rows trigger their actions; the message line shows
   "N network(s)", connect failures, or the passphrase prompt.
6. Touch: tapping a row focuses and activates it; the list scrolls by drag.

### Parked on-device verification (T9 — Recovery)

The recovery menu itself is QEMU-verified (`playos.recovery` cmdline →
`LVGL recovery: screen built`); the interactive passes are the Ally check:

1. Boot into recovery (hold the recovery button, or `playos.recovery`):
   screenshot the five-row menu with the first row focused.
2. A on Reboot and Shutdown act immediately; A on Rollback calls the same
   `recovery_rollback()` logic and toasts "Rolling back — rebooting".
3. A on Factory Reset opens the confirm view; A confirms (factory reset
   IPC), B cancels back to the menu.
4. A on View Logs lists `/data/log` files (or "No logs available"); d-pad
   moves focus; A opens a file showing its tail (last ~16 lines, wrapped);
   B returns to the list; B again returns to the menu.
5. Touch: tapping rows/buttons works everywhere.

### Parked on-device verification (T10 — Installer)

QEMU has no internal disk (only the live medium), so the picker will show
"No suitable internal disk found" headlessly; the full flow is the Ally check:

1. Settings → System → Install PlayOS: `LVGL installer: screen built` in the
   log; screenshot the picker with candidate disks (path + model + GB) and
   the warning.
2. d-pad moves focus through the disks; A opens "Install to /dev/…?" with
   the warning and a 0% hold bar; B cancels back to the picker.
3. Hold A on Confirm: the bar fills over three seconds, then the trusted
   handoff runs (prepare + start worker) and the progress view appears
   ("Installing PlayOS", step X of 8, step name, percentage) with no input
   accepted mid-install.
4. Completion: "Installation complete" card with "Remove the USB stick…",
   A reboots, B returns to the picker; the card ignores input for the first
   second (hold-off).
5. Failure path: a rejected target shows the error card with the reason and
   "Back to the disk picker".
6. Leaving the installer (B) returns to Settings; the installer timer goes
   dormant (current_screen guard) — no stale-widget touches.

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-shell playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this doc, `sprints/Sprint-22.md` (the Result §), the OSK reference
(`playos-refdistro/src/playos-overlay/osk.c`), and the spike
(`playos-shell/src/lvgl_spike.c` + its marker logic).

### Key files

| What | Where |
|---|---|
| Spike to promote | `playos-shell/src/lvgl_spike.c` / `.h` → new `src/shell_lvgl.c` / `.h` |
| Shell state machine | `playos-shell/src/main.c` (screens, idle policy, IPC) — do not re-architect |
| Screens to convert | `playos-shell/src/screen_{home,settings,library,game_detail,network,recovery,installer}.c` |
| LVGL config | `playos-shell/external/lvgl/lv_conf.h` — mirror in `playos-refdistro/src/playos-lvgl/lv_conf.h`, keep byte-identical |
| Renderer reference | `playos-refdistro/src/playos-overlay/osk.c` |

### Implementation order (do not skip, do not reorder)

T2 core module → T3 theme subsystem → T4 Home → **device check** → T5 Settings
+ Appearance → T6 Library → T7 Game Detail → T8 Network → T9 Recovery →
T10 Installer → T11 retire the raylib path. Validate on the Ally after each
step (marker on = LVGL, marker off = raylib fallback).

### Rules that will cost you hours if ignored

1. **LVGL built-in widgets only** — compose and theme; never draw custom controls.
2. **The marker is a file** (`/data/config/lvgl-shell`), not an env var — init
   spawns the shell, and a file survives reboots.
3. **Input is held-level, not edge** — sample `shell_input_button_held()`;
   edge sampling drops d-pad taps (Sprint 22 finding).
4. **Byte order** — LVGL ARGB8888 is B,G,R,A in memory; swap bytes 0↔2 in
   `flush_cb` and keep alpha. Prove it with red/blue swatches on device.
5. **Idle policy** — LVGL animations/timers must mark the shell busy or they
   stutter at the 8 fps idle pace.
6. **Blue is the default theme**; `/data/config/theme` values are `blue` and
   `dark`; a missing file means `blue`.
7. **Path 2 trigger** — any screen over 12 ms/frame median while busy stops the
   port; record the decision here, do not silently ship Path 1.
8. **The OSK stays in the overlay** — the shell's Network screen calls
   `playos_input_request_text()` exactly like today.

### How to validate each step

Cross-build: `make -C buildroot BR2_EXTERNAL=… O=output/ally playos-shell` in
`playos-refdistro`; hot-swap by bind-mounting the new `playos-shell` over
`/usr/bin/playos-shell` and restarting it (init supervises). On the Ally:
screenshot each theme × screen, verify d-pad/A/B + touch, and read the shell
frame-time log lines. Commit per task; keep `versions.lock` pins honest.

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
   instances (Blue primary, Dark secondary). Adding a third theme later is
   data, not code.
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

| Token | Blue (primary, default) | Dark (secondary, today's look) |
|---|---|---|
| `bg` | `#0A0E1A` | `#0B0B0F` |
| `surface` | `#111729` | `#14141B` |
| `panel` | `#182035` | `#1B1B24` |
| `text` | `#EDF2FF` | `#F2F2F5` |
| `text_secondary` | `#8FA0C0` | `#9BA0AC` |
| `accent` | `#4C9AFF` | `#E8B45A` (amber, current) |
| `accent_focus` | `#3B82F6` | `#F2A93B` |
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
  selectable cards, **Blue** (default) and **Dark**, each with a live colour
  swatch; A selects, applies instantly, writes `/data/config/theme` (single
  line `blue` or `dark`), and marks the shell busy for the restyle.
- Boot: shell reads `/data/config/theme` at startup; missing file = `blue`.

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

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | LVGL widget layer, themes, and the conversion of every screen (T2–T10); retirement of the raylib path behind the marker (T11) |
| `playos-spec` | This sprint, roadmap/post-mvp wiring, Path 1 port decision (T1) and the frame-budget result (T12) |
| `playos-refdistro` | `playos-lvgl` package, defconfig wiring for the LVGL shell, and pins (T11/T12) |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S18-T1 | Sprint doc + roadmap/post-mvp wiring; record Path 1 port decision (ADR-0006 note) | `playos-spec` | done |
| S18-T2 | `shell_lvgl.c` core module: ARGB8888 + PARTIAL display, flush_cb, tick pump, indevs, marker gate | `playos-shell` | done |
| S18-T3 | Theme subsystem: palette struct, Dark + Blue style sets, live re-apply, `/data/config/theme` persistence | `playos-shell` | done |
| S18-T4 | Convert Home screen | `playos-shell` | done |
| S18-T5 | Convert Settings + add Appearance tab with theme selector | `playos-shell` | done |
| S18-T6 | Convert Library (list/scroll + game icons) | `playos-shell` | done |
| S18-T7 | Convert Game Detail | `playos-shell` | done |
| S18-T8 | Convert Network (AP list + OSK passphrase flow) | `playos-shell` | done |
| S18-T9 | Convert Recovery | `playos-shell` | done |
| S18-T10 | Convert Installer (progress/errors) | `playos-shell` | done |
| S18-T11 | Retire the raylib shell path + marker; final on-device acceptance | `playos-shell` | cancelled (superseded by S28) |
| S18-T12 | Frame-budget measurement + Path 1/2 decision recorded; spec/pins updated | `playos-spec`, `playos-refdistro` | cancelled (superseded by S28) |

---

## Acceptance Criteria (exit)

1. **Marker on** boots the LVGL shell; **marker off** still boots the raylib
   shell for every screen not yet converted (until S18-T11 removes it).
2. All six screens render and are fully navigable by controller (d-pad + A/B)
   and touch.
3. **Themes:** Blue (default) and Dark are selectable in Settings → Appearance;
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
