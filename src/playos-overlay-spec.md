# `playos-overlay` Specification

> **Repository:** `playos-overlay` (or future multi-surface backend in `playos-shell`)  
> **Role:** Trusted system overlay — quick menu, notifications, power management UI  
> **Language:** C (Raylib)  
> **Cross-references:** [architecture.md](architecture.md) §7.4, §8.3, [wayland-protocol.md](wayland-protocol.md), [sprints/Sprint-7.md](sprints/Sprint-7.md)

---

## Responsibilities

| Owns | Does NOT own |
|---|---|
| Quick menu presentation | Game logic |
| Volume and brightness HUD | Shell game library |
| Power menu (shutdown, restart, sleep) | Process supervision |
| Notifications | DRM/KMS policy |
| Virtual keyboard (future) | IPC protocol definitions |
| Performance profile selector | Save management |

---

## Why a Separate Process

Standard Raylib is most comfortable with one native EGL surface per process. The overlay and shell both require independently rendered fullscreen surfaces. A separate trusted process keeps the overlay isolated from shell state and allows it to appear above any surface — including a crashed or frozen game — without depending on the shell being responsive.

The overlay may later be merged into a multi-surface `playos-shell` backend if Raylib multi-surface support improves.

---

## Overlay Lifecycle

```
playos-init spawns and supervises playos-overlay at boot
    │
    ├── Overlay creates xdg_toplevel surface (transparent background)
    ├── Registers as trusted overlay via playos_manager_v1::register_overlay
    ├── Receives about_to_show / about_to_hide events from compositor
    │
[System button pressed — compositor sends about_to_show]
    │
    ├── Overlay renders quick menu frame
    ├── Sends surface_ready to compositor
    ├── Compositor maps overlay above game (z-order 3)
    ├── Input routed to overlay
    │
[User presses Resume or game-related action]
    │
    ├── Overlay sends request_dismiss to compositor
    ├── Compositor hides overlay, returns focus to game
    └── Overlay receives about_to_hide; clears its surface
```

The overlay is **always alive** but only visible when the compositor maps it. Its rendering is stopped when hidden.

**Input ownership.** The overlay only reacts to the gamepad while it is visible. When hidden it still drains its own evdev fd but discards every decoded action, and the compositor sends `about_to_hide` whenever it clears overlay visibility — so the game keeps its buttons during play. **B never quits the game**: it always means "resume" (hide the overlay), both in-game and in the quick menu.

---

## Screens

### Quick Menu (default when overlay is shown)

```
┌────────────────────────────────────────────┐
│  PlayOS                        [80%] [Normal] │
│  Paused                                    │
│  Game: <game-id>                           │
│  ─────────────────────────────────────────  │
│   Resume Game                              │
│   Quit Game                                │
│   Performance Profile              Balanced │
│  Volume  75%                               │
│  ██████████████████░░░░░                    │
│  A Select  B Resume  Up/Down Menu ...      │
└────────────────────────────────────────────┘
```

The pause overlay is rendered in the PlayOS blue popup style: the game stays visible under a dimmed
backdrop, with a rounded deep-navy panel, bright focus border, accent-blue selected rows, status
chips (battery/thermal), and a volume bar. Navigation (implemented): the quick menu is a focus list —
**Resume Game**, **Quit Game**, **Performance Profile**. D-pad Up/Down moves focus; A activates the
focused item; B resumes (hides the overlay) and never quits; D-pad Left/Right steps the volume; SELECT
opens the power menu. **Quit Game opens a "Quit Game?" confirmation popup** asking the user to confirm
(A Quit Game / B Cancel); A sends `TerminateGame` and keeps the confirmation panel until the
compositor hides the overlay on game exit (no flash back to the pause menu), while B returns to the
quick menu. Within the power menu:
Up/Down = move cursor, A = confirm, B = back. Within the profile selector: Up/Down or Left/Right =
change, A = apply, B = back. The d-pad is decoded from both `ABS_HAT0X/ABS_HAT0Y` (xpad / hid-asus on
the ROG Ally) and `BTN_DPAD_*`. The overlay prefers the dev-companion virtual gamepad when present,
otherwise the Xbox/ASUS controller; if the open evdev node disappears it closes the
fd and re-scans so the physical controller takes over.

### Power Menu (accessed from Quick Menu)

```
┌──────────────────────────────┐
│       Power Options          │
├──────────────────────────────┤
│   Sleep                      │
│   Restart                    │
│   Shut Down                  │
└──────────────────────────────┘
```

Opened with SELECT from the quick menu; Up/Down moves the cursor, A confirms, B returns to the quick menu.

- **Sleep** → `Suspend` IPC. `playos-init` delivers `PLAYOS_LIFECYCLE_SUSPEND` to the running game, writes `mem` to `/sys/power/state` (s2idle/S0i3 on the ROG Ally; no S3 fallback), logs the `/sys/power/mem_sleep` state and write result, then delivers `PLAYOS_LIFECYCLE_RESUME` after wake. If `/sys/power/state` is unavailable or the write fails it logs the reason and still delivers RESUME.
- **Restart** → orderly reboot (`playos_shutdown(s, 1)` → `reboot(RB_AUTOBOOT)`).
- **Shut Down** → orderly power-off (`playos_shutdown(s, 0)` → `reboot(RB_POWER_OFF)`).

Factory Reset is not offered from the overlay; it lives in the shell Settings and the recovery menu.

---

## Notification System

Notifications are short messages shown at the bottom of the screen (when not in quick menu mode).

**Types:**
- `INFO` — blue badge, auto-dismiss after 3 seconds
- `WARNING` — yellow badge, auto-dismiss after 5 seconds
- `ERROR` — red badge, requires A-button dismiss

**Sources:**
- Game crash recovery: "Game exited unexpectedly"
- Thermal state change: "Performance reduced — device is hot"
- Low battery: "Battery low: 15%"
- Update available: "System update ready"

Notifications are queued; at most one is shown at a time.

---

## Volume Control

Volume is adjusted from the quick menu:
- D-pad Left/Right: ±5% per step (one step per press edge)
- Hardware `KEY_VOLUMEUP` / `KEY_VOLUMEDOWN` vendor-node keys are decoded by the overlay while it
  is visible, step the same master volume, and refresh the bar immediately
- Calls `playos_audio_set_master_volume(new_volume)`
- Visual: a `Volume: NN%` label and bar, plus `(muted)` when muted
- Mute is not bound in the overlay (there is no L1 mute); the hardware volume keys and alsa handle system level

---

## Performance Profile Selector

Opened from the quick menu's **Performance Profile** item. Displays `PLAYOS_PERF_BALANCED`, `PLAYOS_PERF_POWER_SAVE`, `PLAYOS_PERF_PERFORMANCE`.

- D-pad Left/Right to cycle options
- A to apply → sends `SetPerfProfile` over the trusted control socket
- B returns to the quick menu
- If the profile is denied (thermal override): the system reports `PerfProfileChanged` with the effective profile

---

## Trusted Client Identity

The overlay sets `PLAYOS_TRUSTED_OVERLAY=1` in its environment. The compositor verifies this at connection time and assigns the `playos_overlay_v1` role.

The overlay may also use the `playos-runtime` restricted client to:
- Send `TerminateGame` (Quit action)
- Send `Shutdown` / `Reboot` (power menu)
- Send `FactoryReset` (with appropriate flags)
- Send `SetPerfProfile`

---

## Scene Integration

The compositor renders a dimming layer between the game and the overlay surface:

```
z-order:
  1. game surface (visible, not focused)
  2. compositor-rendered dimming layer (rgba(0,0,0,0.4))
  3. overlay surface (transparent background; UI elements are opaque)
```

The overlay's Wayland surface uses a transparent background (`EGL_ALPHA_SIZE = 8`, pre-multiplied alpha). Only drawn UI elements are opaque.

---

## Build

```cmake
# playos-overlay/CMakeLists.txt
find_package(playos-platform-api REQUIRED)
find_package(raylib REQUIRED)

target_sources(playos-overlay PRIVATE
    src/main.c
    src/screens/quick_menu.c
    src/screens/power_menu.c
    src/ui/notification.c
    src/ui/volume_bar.c
    src/ui/profile_selector.c
    src/ui/factory_reset.c
)
target_link_libraries(playos-overlay playos raylib)
```
