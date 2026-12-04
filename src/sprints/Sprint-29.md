# Sprint 29 — Media Bar Completion (Settings, Network, System, Recovery, Installer)

**Goal:** Convert the remaining shell surfaces to the Media Bar introduced in Sprint 28 — Settings, Network, System, Recovery and Installer — and finish touch, polish and on-device performance acceptance.

**Primary outcome:** every shell function is native to the Media Bar, the legacy per-screen routes are gone, and the complete surface meets the 12 ms busy-frame / 8 fps idle budget on the ROG Ally.

**Status:** 🟢 Implemented (2026-12-04) — controller/touch matrix and per-screen frame timing remain parked for on-device validation.

**Sequencing:** Depends on [Sprint 28](Sprint-28.md) T2–T5 (core, root rail, Games). It completes [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md) and gates S24’s Store screen styling. It touches `playos-shell`, `playos-spec`, `playos-refdistro` pins and `playos-memorymap`; presentation-only, so it is parallel-safe with S21/S23/S27.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [Sprint 28](Sprint-28.md), [ADR-0014](../adr/ADR-0014-shell-ui-media-bar.md), this sprint, `playos-shell/AGENTS.md`, `playos-shell/include/shell.h`, and the exported logic APIs in `screen_settings.c`, `screen_network.c`, `screen_recovery.c` and `screen_installer.c`.

### State of the world (condensed — still authoritative)

- **Implemented as specified:** HOME owns four native columns (Games, Settings, Network, System); Settings opens the five-tab panel; Recovery and Installer are rail-less scenes.
- **Theme is selectable and persisted** by `media_bar_theme.c/.h` (`blue`/`dark`, `/data/config/theme`); Appearance switches it and every view reads `media_bar_theme_get()`.
- **`screen_network.c` keeps the `net_*` view API** consumed by the Network column and the OSK flow. `screen_system.c` owns the System actions that used to live in `screen_settings.c`.
- **The screen state machine is unchanged** — `enum playos_screen`, `shell_switch_screen()` and `enter/update/draw` remain.
- **Logic is exported and reusable:** `settings_*` helpers, the `net_*` view API (scan/status/connect/OSK), `recovery_log_load/tail`, `recovery_rollback`, and `installer_confirm_start()`.
- **The OSK lives in the overlay** and is driven by `playos_input_request_text()`; the shell mirrors text and never renders the keyboard itself.
- **The installer is non-interruptible once started** — no input is accepted during progress; only the completion/error cards take A/B.
- **Recovery must work without acceleration** — `playos-recovery` remains the GL-free fallback ([ADR-0011](../adr/ADR-0011-recovery-ui.md)).
- **Idle policy is a product feature** — animations/timers must mark the shell busy or they stutter at ~8 fps.

### Gotchas that will cost hours

- **Licensing and naming.** OpenXMB is GPLv3; do not copy code, shaders, icons, sounds or strings. “XMB”/“XrossMediaBar” are Sony marks — keep them out of product strings, logs and assets.
- **Fractions, not pixels.** Scale all dimensions from `s->output_width`/`s->output_height`.
- **No per-frame allocation.** Build rows, icons and geometry on enter; the frame loop samples and draws.
- **OSK ownership.** While the OSK is open, the shell’s own d-pad/touch handling is gated; the Network panel must not double-handle input.
- **Installer progress is sacred.** Do not let a stray button cancel or restart the worker; preserve the hold-A confirm and the terminal cards.
- **Recovery and shaders.** No blur or GL-only effects on the recovery path; verify with the software compositor.
- **Do not resurrect LVGL.** It is overlay-only now; the shell has no widget toolkit.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 29 — Media Bar Completion, the second half of the
cross-media-bar shell UI on raylib.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-29.md,
then Sprint-28.md (the core it builds on) and
/home/nikmes/playos/playos-spec/src/adr/ADR-0014-shell-ui-media-bar.md.
Also read playos-shell/AGENTS.md and the exported logic APIs in
screen_settings.c, screen_network.c, screen_recovery.c and screen_installer.c.

WORK ISOLATED: implement only in /home/nikmes/playos/playos-shell. The spec,
refdistro and memory map are read-only except for the close-out task.

DELIVERABLE: convert Settings, Network, System, Recovery and Installer to the
Media Bar; remove the legacy screen routes; finish touch and focus polish; prove
parity for every action (brightness, appearance, Wi-Fi/OSK, update, install,
restart, power-off, recovery) and the 12 ms busy / 8 fps idle budget on the Ally.
Do not touch trusted IPC, the game ABI or the overlay OSK. Do not copy OpenXMB
(GPLv3) code or assets and do not use the XMB name in product strings.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb &&
git -C playos-shell log --oneline -3. Follow the task order, commit per task,
build with cmake -B build && cmake --build build. Do not start T8.
```

---

## Decisions locked

1. **All shell surfaces become Media Bar views**; the legacy *category* routes are removed. `SCREEN_SETTINGS`, `SCREEN_RECOVERY` and `SCREEN_INSTALLER` remain as screens, restyled.
2. **The interaction model is unchanged from S28** — categories, columns, focus, easing; Settings sub-panels remain full-screen panels inside the model.
3. **Logic does not move** — reuse the exported helpers and the trusted IPC; this is a presentation conversion.
4. **Recovery and Installer keep their linear safety flows** — restyled, not re-architected.
5. **The OSK stays in the overlay** — the shell requests text, mirrors it and commits; it never renders a keyboard.
6. **Original implementation and assets** — no OpenXMB code, no Sony-derived branding.
7. **Idle policy and first-frame rule are untouched** — animations mark busy; nothing draws while a game is foreground.
8. **Network and System are root categories.** Settings keeps Display, Audio, Power, Input and Appearance; the Network and System tabs are removed from Settings.
9. **Recovery is a boot mode, not a rail category.** With `PLAYOS_RECOVERY=1` the Media Bar root is replaced by the recovery scene (five-row menu, no rail). Installer is launched from System and hides the rail during the flow.
10. **Legacy cleanup is part of T6** — remove the unused `SCREEN_LIBRARY` route and dead raylib draw helpers.
11. **Category columns live on `SCREEN_HOME`.** `media_bar` owns one item model per category. Settings/Network/System do not add screen states; only `SCREEN_SETTINGS` remains as a panel screen reached from the Settings column.
12. **Theme is a shell subsystem.** The existing `media_bar_theme.c/.h` owns the active palette, load/save and live re-apply; Appearance calls it, and every Media Bar view reads it. `/data/config/theme` is the persistence contract.
13. **Settings shrinks to five tabs.** Display, Audio, Power, Input, Appearance; `TAB_NETWORK` and `TAB_SYSTEM` are removed. Network and System logic moves to their category modules.
14. **Recovery and Installer are panels, not categories.** Recovery (`PLAYOS_RECOVERY=1`) replaces the root with a rail-less scene; Installer is launched from System and hides the rail.

---

## Design

### Screen conversion

| Category / screen | Conversion | Reused logic |
|---|---|---|
| **Settings** | Own Media Bar column: Display, Audio, Power, Input, Appearance; each opens a themed panel | `settings_adjust_brightness()`, update helpers, theme persistence |
| **Network** | Own Media Bar column: link state, AP list, Rescan, Disconnect | `net_*` view API + `playos_input_request_text()` OSK flow |
| **System** | Own Media Bar column: update check/apply, Install PlayOS, screenshot toggle, Restart, Power off | update rows, `installer_confirm_start()`, trusted IPC |
| **Recovery** | Boot-mode scene replacing the root (`PLAYOS_RECOVERY=1`): five-row menu, confirms, log views; no rail | `recovery_log_load/tail`, `recovery_rollback()` |
| **Installer** | Full-screen flow launched from System; rail hidden: picker → hold-A confirm → progress → success/error | `installer_confirm_start()`, IPC progress pump |

### Interaction details

- Settings rows keep LEFT/RIGHT value adjustment and A activation; B returns to the rail.
- Network rows open the OSK for secured APs; while the OSK is up, the shell’s controls are gated.
- System actions that are destructive use the existing confirm overlays (power, restart, install).
- Recovery ignores the wave animation when the software path is active; the menu and log views remain legible without GL effects.
- Network and System exist only as root categories; Settings no longer has those tabs.
- Touch uses `playos_input_get_touch_state()` (currently unused by the shell). A tap focuses then activates the hit row/category; a drag scrolls the item column. The rail responds to taps with a hit margin of at least `0.04 * height`.

### Category columns and routing

| Category | Column items | A | B |
|---|---|---|---|
| Games | installed games | open Game Detail panel | home |
| Settings | Display, Audio, Power, Input, Appearance | `shell_switch_screen(SCREEN_SETTINGS)` with `settings_tab` set; panel has no tab strip | HOME, Settings column focused |
| Network | link state, AP rows, Rescan, Disconnect | open/connect AP (OSK for secured); run row action | HOME, Network column focused |
| System | Check update, Apply update, Restart to Apply, Install PlayOS, Screenshot toggle, Restart, Power off | run action / existing confirm modal / installer | HOME, System column focused |

- `media_bar` gains a per-category item provider and action dispatch; it must not hardcode only Games.
- `SCREEN_SETTINGS` is a **panel**, not a tabbed app: it renders the selected tab content over the Media Bar background and hides the rail. No L1/R1 tab switching.
- Network and System are live columns on HOME; they do not route through Settings.
- Power/update/install confirm overlays and their state move out of `screen_settings.c` into
  `screen_system.c`; Settings no longer owns or draws them.
- Recovery/Installer keep their existing screen enum values and enter/draw paths, restyled.
  They draw the Media Bar background/theme but **no rail**.

### Theme subsystem

- `media_bar_theme.c/.h` replaces the static palette access with:
  - `theme_load()`, `theme_save()`, `theme_set(id)`, `theme_get()`;
  - ids `blue` (default) and `dark`; missing `/data/config/theme` = blue.
- Appearance items call `theme_set()`; the active palette is read by the rail, columns, panels, recovery and installer.
- Live re-apply: rebuild cached colors on the next draw; no full screen-state reset.
- Theme changes mark the shell busy for one transition; idle remains ~8 fps.

### Touch

- Poll `playos_input_get_touch_state()` in the shell loop (currently unused).
- Map normalized `0..1` points to output pixels; a tap focuses then activates the hit row/category.
- A drag over the item column scrolls; the rail needs a hit margin of at least `0.04 * height`.
- While the OSK is open (`net_kb_open()`), shell controls and touch are gated to the OSK.

### File plan

| File | Work |
|---|---|
| `src/media_bar.c/.h` | per-category item model, action dispatch, touch hit-testing, columns |
| `src/media_bar_theme.c/.h` | active palette, load/save, live re-apply |
| `src/screen_settings.c` | Settings panel (five tabs), no tab strip; remove Network/System code |
| `src/screen_network.c` | Network category column over `net_*`; keep OSK logic |
| `src/screen_system.c` | System category column + update/install/power/screenshot actions |
| `src/screen_home.c` | wire four category columns and return-to-category state |
| `src/screen_recovery.c` | restyle, flow unchanged |
| `src/screen_installer.c` | restyle, flow unchanged |
| `src/main.c`, `include/shell.h` | dispatch/busy-expression, touch poll; remove `TAB_NETWORK`/`TAB_SYSTEM` and dead `SCREEN_LIBRARY` |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Convert Settings/Network/System/Recovery/Installer; touch and polish; performance fixes |
| `playos-spec` | This sprint, S28 result, roadmap/SUMMARY; ADR-0014 references |
| `playos-refdistro` | Bump the shell pin only |
| `playos-memorymap` | STATUS: S28 done, S29 state and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S29-T1 | Theme subsystem: extend `media_bar_theme.c/.h`, blue/dark palettes, `/data/config/theme` load/save, live re-apply | `playos-shell` | done — blue/dark verified on Ally; persistence survives restart |
| S29-T2 | Settings category + panel: Display, Audio, Power, Input, Appearance; remove `TAB_NETWORK`/`TAB_SYSTEM`; no tab strip; Settings no longer owns power/update confirms | `playos-shell` | done — all five panels rendered on Ally |
| S29-T3 | Network category: link state, AP list, rescan/disconnect, OSK passphrase flow | `playos-shell` | done — link state and AP list verified on Ally; OSK connect not exercised |
| S29-T4 | System category: update check/apply, installer entry, screenshot toggle, restart, power-off; move power/update/install confirm overlays out of Settings | `playos-shell` | done — column and actions wired; destructive actions not exercised |
| S29-T5 | Recovery and Installer restyle; flow and safety paths unchanged; rail hidden | `playos-shell` | done — rail-less scenes verified; installer no-disk case verified |
| S29-T6 | Touch navigation, focus/animation polish, empty/error states; remove `SCREEN_LIBRARY` and dead draw helpers | `playos-shell` | done — dead library screen removed; touch implemented but not exercised |
| S29-T7 | Performance pass and on-device acceptance: per-screen frame times, idle FPS, functional matrix | `playos-shell`, `playos-refdistro` | partial — idle 8.2 fps measured; per-screen timings and input matrix parked |
| S29-T8 | Close-out: result section, pins, roadmap/STATUS, evidence | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. HOME owns four native category columns (Games, Settings, Network, System); no legacy *category* route remains. `SCREEN_SETTINGS`/`SCREEN_RECOVERY`/`SCREEN_INSTALLER` remain as panel/screens and are restyled.
2. Settings items are Display, Audio, Power, Input, Appearance; A opens the panel at that tab, B returns to the Settings column. Appearance switches blue/dark instantly, writes `/data/config/theme`, and the choice survives reboot.
3. Network column shows live link state and APs; A connects or opens the OSK, Rescan/Disconnect act in place, and the OSK gates shell input.
4. System column preserves update check/apply, Install PlayOS, screenshot toggle, Restart, Power off and the existing confirm modals.
5. Every existing action keeps parity: brightness, appearance/theme, screenshot, Wi-Fi/OSK, update, install, restart, power-off and recovery entry.
6. The installer still reaches success and error cards; input is ignored during progress; the hold-A confirm still gates the destructive step.
7. Recovery boots with `PLAYOS_RECOVERY=1` into the restyled scene and works with the software path, showing the menu, confirms, log list and log tail.
8. Touch selects/activates rows and the rail without a dead end.
9. While busy, median frame time is ≤ 12 ms on the ROG Ally for every screen; idle settles at ~8 fps.
10. `rcore_playos.c`, the game ABI, the overlay OSK, trusted IPC and the lifecycle transport are untouched.
11. No `TAB_NETWORK`/`TAB_SYSTEM` references or legacy Network/System Settings routes remain; `grep SCREEN_LIBRARY` finds no live navigation.
12. No OpenXMB code/assets and no “XMB” product strings.
13. `SUMMARY.md`/`roadmap.md` updated; shell pin bumped; result section records the evidence.

---

## Test Strategy

- **Host build:** `cmake -B build && cmake --build build`; compile/link only.
- **QEMU:** boot the dev image and screenshot the initial rail, each panel reached by debug routing where possible, the Network no-radio path and Recovery (`playos.recovery`). QEMU has no gamepad, so the full navigation/touch matrix is an Ally check; the installer picker confirms the “no internal disk” case.
- **On device (ROG Ally):** controller and touch matrix across all categories; Settings tab matrix; theme switch × both themes × all screens; theme persistence across reboot; Wi-Fi scan + OSK connect; brightness/appearance; update check; install happy path and forced failure; recovery entry and rollback; per-screen frame-time log; idle FPS after 30 s.
- **Unverified without hardware:** frame budget, touch feel and transition smoothness are Ally-only claims.

---

## Risks

| Risk | Mitigation |
|---|---|
| Settings/Network logic and view drift apart | Keep the exported helpers as the single logic layer; the panel only renders and routes |
| OSK input double-handling | Explicitly gate shell controls while `net_kb_open()`; test on device |
| Installer regression | Do not change the worker or IPC; re-run success and failure paths |
| Recovery becomes GL-dependent | No blur/shaders on that path; verify with the software compositor and `playos-recovery` |
| Frame budget across more screens | Measure per screen in T6; keep the 12 ms trigger and simplify effects |
| Licensing/trademark contamination | Reference only; permissive icons with notices; PlayOS palette; review product strings before close-out |
| Network/System duplication after the split | Remove the Settings tabs in T2; route only through the root categories |
| Theme subsystem regressions | Keep palette reads behind `media_bar_theme_get()`; test missing/unknown `/data/config/theme` defaults to blue |
| Settings/System action logic lost in the split | Extract System actions into `screen_system.c` before removing the tab; compare every row against the current System tab |

---

## Result

**Closed:** 2026-12-04 (implementation and host/device smoke). All shell surfaces are Media Bar views and the legacy category routes are gone.

**Delivered**

- Four native HOME columns (Games, Settings, Network, System) driven by one per-category item model and action dispatch in `media_bar.c`.
- Settings panel reduced to five tabs (Display, Audio, Power, Input, Appearance), no tab strip; the Network and System tabs are gone.
- Network column: live link state, scanned AP list, Rescan and Disconnect via the existing `net_*` API.
- `screen_system.c`: update check/apply, restart-to-apply, Install PlayOS, screenshot toggle, Restart and Power off; power/update/install confirms moved out of Settings.
- Theme subsystem: `blue` (default) and `dark` palettes, `/data/config/theme` persistence, live re-apply across rail, columns, panels, recovery and installer.
- Recovery and Installer restyled as rail-less scenes drawing the Media Bar background.
- Legacy `SCREEN_LIBRARY` route and its dead draw helpers removed; `screen_library.c` is the manifest loader and icon accessor only.
- Dev-only debug screen selector (`PLAYOS_DEBUG_SCREEN` / `/data/config/shell-debug-screen`) used to capture every panel without controller input; absent in production.

**Evidence (ROG Ally, dev image, shell `3d5bb89`)**

- Screens captured and OCR-checked: Display, Audio, Power, Input, Appearance, Network, System, Recovery, Installer, HOME.
- Power panel now renders `CPU --` when the sensor is unavailable (was `-1C`) and shows the profile name.
- Idle after 20 s: 8.2 fps over a 5 s sample (`playos-dev bench`), within the ~8 fps budget.
- Theme: blue and dark both rendered; `/data/config/theme` restored to `blue`.

**Post-close addition (2026-12-04):** Appearance gained a persisted **Status bar**
On/Off row (`/data/config/status-bar`, default on) so the footer can be hidden for
clean captures and gameplay. It is documented in `playos-shell-spec.md` §Status Bar
and was not part of the original acceptance matrix.

**Parked (needs human input on hardware)**

- Controller and touch matrix across categories/panels; OSK passphrase connect; destructive System actions (restart, power-off, update apply, installer start).
- Per-screen busy-frame timings; touch feel and transition smoothness.
- The Ally has no `/dev/uinput`, so input could not be injected remotely; the debug selector covers rendering only.
