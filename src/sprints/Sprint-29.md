# Sprint 29 — Media Bar Completion (Settings, Network, System, Recovery, Installer)

**Goal:** Convert the remaining shell surfaces to the Media Bar introduced in Sprint 28 — Settings, Network, System, Recovery and Installer — and finish touch, polish and on-device performance acceptance.

**Primary outcome:** every shell function is native to the Media Bar, the legacy per-screen routes are gone, and the complete surface meets the 12 ms busy-frame / 8 fps idle budget on the ROG Ally.

**Status:** 🟡 Specified (2026-12-04) — implementation not started.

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

- **Sprint 28 provides the core:** `media_bar.c/.h`, the wave background, theme tokens, the root rail, and a native Games column. Settings/Network/System currently route to the legacy screens.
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
build with cmake -B build && cmake --build build. Do not start T7.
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
10. **Legacy cleanup is part of T5** — remove the unused `SCREEN_LIBRARY` route and dead raylib draw helpers.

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

### File plan

| File | Work |
|---|---|
| `src/screen_settings.c` | Settings column + panels over existing helpers |
| `src/screen_network.c` | Network column over the `net_*` API; keep the logic layer |
| `src/screen_home.c` | System category/column wiring; remove legacy routes |
| `src/screen_recovery.c` | restyle, flow unchanged |
| `src/screen_installer.c` | restyle, flow unchanged |
| `src/media_bar*` | polish, touch, empty/error states, performance fixes |
| `src/main.c`, `include/shell.h` | dispatch/busy-expression updates only |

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
| S29-T1 | Settings category + sub-panels (Display, Audio, Power, Input, Appearance); add `TAB_APPEARANCE`, remove `TAB_NETWORK`/`TAB_SYSTEM`; Appearance persists `/data/config/theme` | `playos-shell` | not started |
| S29-T2 | Network category: link state, AP list, rescan/disconnect, OSK passphrase flow | `playos-shell` | not started |
| S29-T3 | System category: update check/apply, installer entry, screenshot toggle, restart, power-off | `playos-shell` | not started |
| S29-T4 | Recovery and Installer restyle; flow and safety paths unchanged | `playos-shell` | not started |
| S29-T5 | Touch navigation, focus/animation polish, empty/error states, optional licensed font; remove the unused `SCREEN_LIBRARY` route and dead draw helpers | `playos-shell` | not started |
| S29-T6 | Performance pass and on-device acceptance: per-screen frame times, idle FPS, functional matrix | `playos-shell`, `playos-refdistro` | not started |
| S29-T7 | Close-out: result section, pins, roadmap/STATUS, evidence | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Settings, Network, System, Recovery and Installer are Media Bar views; no legacy *category* route remains. `SCREEN_SETTINGS`/`SCREEN_RECOVERY`/`SCREEN_INSTALLER` remain and are restyled.
2. Every existing action keeps parity: brightness, appearance/theme, screenshot toggle, Wi-Fi scan/connect via the OSK, update check/apply, install, restart, power-off and recovery entry.
3. The installer still reaches success and error cards; input is ignored during progress; the hold-A confirm still gates the destructive step.
4. Recovery boots with `PLAYOS_RECOVERY=1` into the restyled scene and works with the software path, showing the menu, confirms, log list and log tail.
5. Touch selects/activates rows and the rail without a dead end.
6. While busy, median frame time is ≤ 12 ms on the ROG Ally for every screen; idle settles at ~8 fps.
7. `rcore_playos.c`, the game ABI, the overlay OSK, trusted IPC and the lifecycle transport are untouched.
8. No OpenXMB code/assets and no “XMB” product strings.
9. `SUMMARY.md`/`roadmap.md` updated; shell pin bumped; result section records the evidence.
10. The unused `SCREEN_LIBRARY` route and dead draw helpers are removed; `grep SCREEN_LIBRARY` finds no live navigation.

---

## Test Strategy

- **Host build:** `cmake -B build && cmake --build build`; compile/link only.
- **QEMU:** boot the dev image and screenshot the initial rail, each panel reached by debug routing where possible, the Network no-radio path and Recovery (`playos.recovery`). QEMU has no gamepad, so the full navigation/touch matrix is an Ally check; the installer picker confirms the “no internal disk” case.
- **On device (ROG Ally):** controller and touch matrix across all categories; Wi-Fi scan + OSK connect; brightness/appearance; update check; install happy path and forced failure; recovery entry and rollback; per-screen frame-time log; idle FPS after 30 s.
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
| Network/System duplication after the split | Remove the Settings tabs in T1; route only through the root categories |

---

## Result

**Closed:** — (filled at close-out).
