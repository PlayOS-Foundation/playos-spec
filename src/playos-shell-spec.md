# `playos-shell` Specification

> **Repository:** `playos-shell`  
> **Role:** Persistent controller-first console UI; trusted Wayland client  
> **Language:** C (Raylib)  
> **Cross-references:** [architecture.md](architecture.md) §7.3, [platform-api.md](platform-api.md), [sprints/Sprint-5.md](sprints/Sprint-5.md), [sprints/Sprint-6.md](sprints/Sprint-6.md)

---

## Install screen stages (S14.5-T4)

The shell owns the install experience end to end. `SCREEN_INSTALLER` is the single
owner of the flow and has four stages:

| Stage | Drawn by the shell | Input |
|---|---|---|
| picker | disk list (the target's own disk is hidden) | Up/Down, A to confirm, B to leave |
| confirm | hold-A gauge (`Hold A to erase and install`) | hold A 3 s, B to cancel |
| progress | step number, step name, percentage bar | none - the install must not be interrupted by a stray button |
| complete | "Installation complete" + **A: Reboot now**, B: stay | A reboots, B returns to the picker |
| error | the reason init gave, + "A/B: Back" | A or B returns to the picker |

Confirming first sends `PrepareInstall` (see `runtime-ipc.md`), so an unusable
target fails on the picker instead of after the destructive work has begun, and
only then `StartInstaller`, which starts the screen-less worker. Progress arrives
as `InstallProgress` / `InstallComplete` / `InstallError` events relayed by init;
the shell never talks to the worker, and no second fullscreen app appears - the
old handoff (blanking the VT, stopping the shell) remains only for installs with
no shell to draw progress.

## Responsibilities

| Owns | Does NOT own |
|---|---|
| Persistent console UI | Process supervision |
| Controller-first navigation | DRM/KMS or Wayland protocol |
| Game discovery and metadata presentation | IPC protocol definitions |
| User-facing launch, resume, quit, crash flows | Game installation |
| Settings and status screens | Save data management |
| Launch requests via restricted control IPC | Hardware driver details |
| Rendering with Raylib PlayOS backend | |
| Preserving UI state while a game runs | |

---

## Layout Conventions

- **Every screen clears the frame first** with `render_begin_frame()`: the
  renderer keeps the previous frame's pixels, so a screen that forgets leaves
  the previous screen visible underneath it (seen on hardware with the installer
  screen over Settings - see `playos-memorymap/08-gotchas.md`).
- **Content column** is `x = 0.15 * width`, so labels, values, selection bars and
  the settings tab strip all share the same left/right edges. The tab strip
  splits that column into equal segments over a single track background.
- **Row rhythm** is `8 * label_scale` for both the info block and the action
  rows (the info block used to advance at `16 * label_scale`, which read as a
  separate list).
- **Selectable rows** highlight the full column width and carry a right-aligned
  affordance: a chevron for rows that open something (confirmation, disk picker,
  update check) or the relevant value (e.g. the pending version next to
  "Restart to Apply"). Dimmed text stays at 0.5 alpha minimum, unselected rows
  at 0.7.
- **Hint lines** sit at `height - scale * 45` so they clear the status bar.

---

## Boot Splash (PS5 OpenXMB)

Normal shell boot (not recovery and not a dev debug-screen override) first shows a
full-screen splash overlay over the already-prepared User Selection screen: the
deep→mid→deep OpenXMB gradient, a centered cyan horizon glow, three animated cyan ribbons with
drifting particles, the centered PlayOS vector logo (`assets/xmb/boot/playos-logo.svg`,
rasterized once through `shell_svg`/PlutoSVG into a cached texture with a text fallback), and
a bottom-right `A Continue to Sign In` capsule. It holds for about 1.8 seconds and then
cross-fades out over 0.55 seconds to the login picker; A starts the fade early. The splash is
an overlay driven by `shell_splash_state` (not a separate screen); it owns input and marks the
shell busy/full-rate while active, then releases the picker. `PLAYOS_DEBUG_SCREEN` /
`/data/config/shell-debug-screen` runs skip it, and recovery mode does not show it.

## Screen Architecture

```
Boot Splash overlay (normal boot) → User Selection Screen (default after splash — Sprint 21)
    │  A on user / Guest / Add User → sign in (SetActiveProfile), or create then sign in
    │  X on a local user → Manage (rename, colour, delete)
    ▼
Media Bar → Games Column (SCREEN_HOME)
    │  A button → select game
    ▼
Game Detail Screen
    │  A button → launch
    │  B button → back
    ▼
Launching Screen (spinner)
    │  game becomes foreground → shell backgrounds
    │
    [game running — shell alive but rendering stopped]
    │
    [PLAYOS_LIFECYCLE_FOREGROUND → shell returns]
    ▼
Home (restored position)
    │  (optionally shows post-crash notification)
```

The **User Selection Screen** (`SCREEN_USERS`) is bypassed only for recovery and
installer boots and can be forced for capture with `PLAYOS_DEBUG_SCREEN=users`.
It shows a scrollable tile grid of local users (last-used highlighted), a fixed
Guest tile, and Add User. Add User asks for a name with the system OSK and a
colour, then creates an unlimited local profile and signs it in; no password,
PIN, age, parental, or account restriction applies. Guest is a temporary
session whose profile storage is wiped by `playos-init` when the session ends.
System → Switch User / Log Out reopens the picker (Switch User keeps the session on B; Log Out forces the picker). On the picker, START opens the console power menu (Rest Mode / Restart / Turn Off with confirmation).
See [Sprint 21](sprints/Sprint-21.md) and `runtime-ipc.md` for the IPC contract.

Additional screens:
- **Media Launcher Screen** — OpenXMB Stitch Media screen opened from Home's Media pill: Media & Entertainment strip (All Media, Plex, YouTube, Spotify, Twitch, Jellyfin, Captures with eased focus selection), hero subtitle/title for the selected app, and Resume / Watchlist / Audio & HDR quick subcards. Captures opens the screenshot Gallery (B returns to Media); app tiles are placeholders with coming-soon toasts; X search placeholder, Y opens System, B returns Home.
- **User Profile Screen** — OpenXMB account-style profile opened by tapping or controller-selecting (Home top nav: Games → Media → Network → User → Settings) the top-right user pill in the XMB top bar: identity card (avatar, name, handle, playtime/achievements, Edit Profile / Switch Profile), Account Details, and Privacy & Cloud Sync placeholder toggles. Local-only until account linking exists.
- **Appearance Font Selector** — Settings → Appearance exposes a `Font` dropdown with curated bundled families: `PlayOS Default` (Stitch mix), `Inter`, `Ubuntu`, and `IBM Plex Sans` (with IBM Plex Mono telemetry); selection applies immediately via live font-atlas reload and persists per profile; unknown ids fall back to default.
- **Settings Screen** — display brightness (live control via platform-api backlight), audio, system info, update check; the Power tab controls the performance profile (Balanced / Performance / Power Save). Per-user preferences (theme, accent, font family, text size, status bar, screenshot, reduce motion, UI sounds, favourites) live in the signed-in profile's store; system preferences (time zone, HDMI output, brightness, audio master volume) stay in `/data/config/settings.json` and are restored at startup.
- **Unified Theme Tokens** — every screen uses one active palette and accent: OpenXMB screens read `xmb_colors()` tokens, and classic screens derive their active `shell_theme_get()` values (background, text, dim, accent, focus) from those same tokens. Transient chrome (toasts) and user-modal content use the same tokens; only semantic danger/success/warning colors and profile avatar colors remain fixed.
- **System Update Screen** — current version, download/apply progress
**Durable state (Sprint 102):** shell settings (global and per-profile), the Downloads queue and the profile registry use the shared `libplayos-store`: versioned CRC32 envelope, atomic temp+fsync+rename with `.bak`/`.prev` generations, corrupt `.bad` quarantine/recovery, advisory writer lock and explicit file modes. Legacy plain JSON migrates on first save. See [ADR-0023](adr/ADR-0023-shared-durable-store.md).

- **Downloads Screen** — Network → Downloads and Store → Downloads (Sprint 119) show one chronological queue for all downloads (system updates and Store games) with a right-aligned progress bar in the top-bar user column for active/paused transfers. D-pad up/down selects a row; Right/A opens inline actions. System update items keep Pause/Resume, Stop and Remove; Store game items use the single `playos-store-worker` request slot — an active game item has no Pause/Stop (there is no cancel API), a `QUEUED` item can be removed before it starts, and paused/interrupted, failed or stopped game items offer Retry and Remove. X clears completed entries. The queue is device-global (not per-profile) and persisted in `/data/config/downloads.json` (versioned JSON, atomic temp+fsync+rename with `.bak` and corrupt-file fallback); after a reboot active transfers reload as paused/interrupted, queued items stay queued (`QUEUED` is serialized compatibly as `PAUSED` + `step:"queued"`), and completed/failed/stopped entries remain visible.
- **Store Screens (Sprint 119)** — OpenXMB Store opened from Home's Store tile: `SCREEN_STORE` (source pill + signed catalog grid/list with status badges and loading/empty/offline/error states), `SCREEN_STORE_DETAIL` (Download & Install / Update / Play / View Downloads / Retry, Uninstall confirm), `SCREEN_STORE_SOURCES` (list, select+refresh, add via OSK Store ID/Name/URL/key, remove/disable), and `SCREEN_STORE_DOWNLOADS` (shared queue). All use the S24 `playos_store_*` trusted API (`playos-store-worker`), one worker request at a time, Part XII §6 error mapping with Retry/Back, inline A/B/X labels (no footer hint rows), controller+touch parity, and no fictional/placeholder content. Refresh happens on enter when no catalog cache exists and on Sources select/Retry; cached items remain visible with a non-blocking error when a refresh fails. Store-installed titles appear in the real Library (installed `/data/games` provider) and launch through Game Detail.
- **Storage Screen (Sprint 140)** — `SCREEN_STORAGE`, opened from Settings → Storage & Saves (hub card index 7), shows internal `/data` usage (free of total) and the removable microSD card state read from `QueryStatus.removable` (1 Hz poll; an absent `removable` object renders as unavailable, as in desktop-session mode). Rows: Internal storage, Card (empty/mounted/ejected/unsupported/error), Label, Format, Capacity, Safe eject. A on Safe eject sends `EjectRemovable` and toasts the result (`no_card`/`busy`/`failed`); the row is disabled unless a card is mounted. B returns to Settings. It does not browse card contents. Debug route `storage`/`sdcard`, PERF scene `storage`.
- **Stitch screen contract** — every new Stitch screen follows `playos-shell/docs/stitch-screen-contract.md` and the memory-map `RECIPES/18-stitch-to-shell.md`, with `tools/check-screen-wiring.sh` enforcing enum → enter/update/draw/prototype/PERF-scene/debug/state-reset wiring. Stitch-only screens without backends/entry points stay in the contract's gap register.
- **Installer Screen** (S14-T10) — app-style front-end for installing PlayOS to an internal disk. Reached from Settings → System, it lists candidate disks read from `/sys/block` (model + size), skipping virtual devices, removable media and the disk the system booted from, so the running system can never be chosen by accident. A continues to a destructive confirmation that requires **holding A for 3 seconds** (a tap can never erase a disk); B goes back. On confirm the shell sends `StartInstaller` with the chosen `target_disk` and init performs a console-free handoff to the runtime installer (compositor and `/data` are kept, only the target's ESP is released, so the install reads as a screen change rather than a restart), which installs that disk directly instead of asking again. See [`runtime-ipc.md`](runtime-ipc.md).
- **Recovery Screen** (S14-T6) — reboot/shutdown/factory reset/rollback/logs, shown when the shell is launched with `PLAYOS_RECOVERY=1`

---

## Rendering Lifecycle

| Shell state | Rendering behavior |
|---|---|
| Foreground | Full render at display refresh rate |
| Game launching | Show spinner; reduce to 10 FPS |
| Game is foreground | **Stop rendering** — `SetTargetFPS(0)` or skip draw call |
| Game backgrounded (overlay visible) | Shell stays stopped; overlay renders |
| Returning to foreground | Resume rendering; restore previous screen and cursor position |

The shell surface **remains alive** (mapped as a Wayland surface) at all times. Only rendering is stopped, not the process.

**A suspended shell ignores gamepad input.** While a game is foreground (`is_suspended`) the shell must not act on UI input at all: the main loop skips the entire screen-update dispatch, so no screen handler can react to a button the game is using. This is not cosmetic — the game-detail screen's B ("back to library") calls `playos_trusted_terminate_game()`, and with the update handlers running while suspended, pressing B during gameplay killed the running game and looked like the game quitting on B. Two deliberate exceptions stay live while suspended: the reserved-button gestures (COMMAND tap → pause overlay, ARMOURY CRATE tap → screenshot) and the hardware volume keys.

---

## Controller Navigation Rules

| Input | Action |
|---|---|
| D-pad Up/Down | Move focus up/down in a list or grid |
| D-pad Left/Right | Move focus left/right in a grid (also colour palette on the user screen) |
| A button | Confirm / select focused item (sign in on the user picker) |
| B button | Back / cancel (on the boot user picker: back out of sub-menus only) |
| X button | Manage focused user on the user picker (rename, colour, delete) |
| Start | Open settings screen |
| Select | Toggle sort/filter (library screen) |
| L1 / R1 | Page left/right (future) |
| System button | Never reaches shell — intercepted by compositor |

Mouse and keyboard are not required for normal shell use. They may be used for development convenience.

---

## Game Discovery

The shell scans `playos_storage_get_games_root()` on startup and on explicit refresh:

```c
// Pseudo-code
const char *games_root = playos_storage_get_games_root();
DIR *dir = opendir(games_root);
while ((entry = readdir(dir))) {
    char manifest_path[PATH_MAX];
    snprintf(manifest_path, sizeof(manifest_path),
             "%s/%s/manifest.json", games_root, entry->d_name);
    GameManifest manifest;
    if (parse_manifest(manifest_path, &manifest) == 0) {
        game_list_add(&games, &manifest);
    } else {
        PLAYOS_LOG_W("shell", "Skipping invalid manifest: %s", manifest_path);
    }
}
sort_games_by_name(&games);
```

Game icons are loaded as Raylib `Texture2D` from `<install_path>/assets/icon.png`. A placeholder texture is used when no icon is present.

**Store icons (S121):** Store list rows and Store Detail use the worker-cached catalog icon resolved through `playos_store_icon_path()` (keyed by store/app/version, bounded texture cache, refreshed/invalidated on catalog refresh/version change/reset). Fallback order is cached Store icon → installed Library icon → Lucide `package`/`store` glyph; missing/failed icons are cached as fallback and never block UI or network. No new Store screens/routes are added.

---

## Launch Flow (Shell Side)

```
User selects "Launch" on game detail screen
    │
    ├── Shell sends LaunchGame via control IPC (playos-runtime client)
    │
    ├── Shell transitions to "Launching" screen (spinner + game name)
    │
    ├── Receives GameStarted event (async) — game PID is known
    │
    └── Receives PLAYOS_LIFECYCLE_BACKGROUND
          │
          └── Shell stops rendering; game is now foreground
```

Error handling:
- `LaunchGameError(already_running)` — show "A game is already running" notification
- `LaunchGameError(invalid_manifest)` — show "This game cannot be launched" notification
- Timeout (no `GameStarted` within 10s) — show "Launch failed, please try again"

---

## Post-Game Return Flow

When the game exits or crashes, the compositor delivers `PLAYOS_LIFECYCLE_FOREGROUND` to the shell:

```
Shell receives PLAYOS_LIFECYCLE_FOREGROUND
    │
    ├── Resume rendering
    ├── Restore previous library position and selection
    │
    └── If crashed == true:
          Show notification overlay: "Game exited unexpectedly"
          Options: "Restart" | "Back to Library"
```

---

## Status Bar

Persistent footer visible on all shell screens, laid out in three zones so the
bar reads evenly instead of clustering everything on the left:

| Zone | Content | Source |
|---|---|---|
| Left | Battery % + charging state | `playos_power_get_info()` |
| Centre | CPU/GPU temperatures, centred between the other zones (dropped when the bar is too narrow to hold all three without touching) | `playos_power_get_info()` |
| Right | Active user name + colour chip (Full mode only), performance profile, then the colour-coded thermal chip | active profile state / `playos_power_get_info().active_profile` / `.thermal_state` |

Updated every 30 seconds for battery/thermal; every 1 second for clock.

**Visibility:** Settings → Appearance → **Status bar** hides or shows the footer
(`/data/config/status-bar`, `1`/`0`; default on). Hiding skips the translucent
background and all three zones on every shell screen. Power sampling continues
because Settings → Power and System share the same cached `playos_power_info`.

---

## Screenshots

A screenshot is a PNG of the **composited output** (game, pause overlay and shell together), written to the active profile's screenshots directory `/data/profiles/<profile-id>/screenshots/playos-<epoch>.<ms>.png` on the persistent data partition (via `playos_storage_get_screenshots_path()`). The gallery scans the active profile's directory and rescans when the user switches.

**Capture path.** The shell cannot see game pixels through its own framebuffer, so it captures the output with the wlroots `zwlr_screencopy_manager_v1` protocol (`src/screencopy.c`): it binds `wl_shm`, `wl_output` and the screencopy manager on raylib's existing Wayland connection (`GetWindowHandle()`), copies the output into a shared-memory buffer, converts it to Raylib's RGBA, and writes the PNG with `ExportImage()`. The manager is bound at **protocol version 1** and every member of the generated frame listener is filled — libwayland **aborts the process** on a NULL listener slot, which once killed the shell (see `08-gotchas.md`). The pixel conversion honours the `wl_shm` format announced in the `buffer` event: the buffer is little-endian, so `XRGB8888`/`ARGB8888` arrive as `B,G,R,X` and `XBGR8888`/`ABGR8888` as `R,G,B,X` (wlroots offers the latter, so assuming `B,G,R,X` unconditionally swapped red and blue). If the manager is unavailable (nested/headless testing, compositor without screencopy) the shell falls back to `LoadImageFromScreen()`, which only covers its own surface and therefore only works while the shell is the foreground client.

**Gesture (reserved buttons).**

| Button | In game | Shell UI |
|---|---|---|
| **COMMAND** (`QUICK_MENU`) | screenshot | screenshot |
| **ARMOURY CRATE** (`SYSTEM`) | open the pause overlay | — (no game to overlay) |

Two distinct buttons rather than tap-vs-hold on one, because the hardware cannot express a hold: on the ROG Ally (hid-asus) the Command Center button emits `KEY_F16` press+release **within the same poll** and Armoury Crate emits `KEY_PROG1` the same way — a momentary pulse with no sustained down state. (The volume keys on the vendor node *do* report sustained presses — 288–321 ms measured — so the shell can see holds when a device produces them; these two buttons simply don't.) All gestures are therefore **edge triggered** via `shell_input_button_pressed()`, which explicitly catches a press+release that lands inside one poll. A 0.4 s debounce suppresses repeat captures from a bouncing button, and each trigger logs `screenshot requested (COMMAND)` / `ARMOURY CRATE tap - showing overlay` so the path is diagnosable from the log alone.

**Preference.** The System tab's "Screenshot on COMMAND" toggle persists in the active profile's settings store (`screenshot`, default `true`; S37) and gates COMMAND only.

**Feedback.** On shell screens a centred "Screenshot saved/failed" toast is shown for 1.5 s and the shell logs `screenshot -> <path> (ok=N)`. While a game or the overlay is on screen the shell surface is not visible, so the capture is silent on screen — check `/data/log/shell-stderr.log` or the file itself.

---

## Trusted Client Identity

The shell sets `PLAYOS_TRUSTED_SHELL=1` in its own environment before connecting to the Wayland display. The compositor verifies this at connection time and assigns the `playos_shell_v1` role.

The shell uses the `playos-runtime` restricted control client library to:
- Connect to `/run/playos/control.sock`
- Send `LaunchGame`, `QueryStatus`, `Shutdown`, `Reboot`, `FactoryReset`
- Receive async events: `GameStarted`, `GameExited`, `ThermalStateChanged`

---

## Raylib PlayOS Backend (`rcore_playos.c`)

Raylib 6.0 is **active** (Sprint 5.5). It is vendored into
`playos-shell/external/raylib` (pinned by `RAYLIB_COMMIT` in
`versions.lock`) and built as a static library with the custom
`PLATFORM_PLAYOS` backend (`external/raylib/src/platforms/rcore_playos.c`).

The backend implements:
- Wayland connection and `wl_compositor`/`xdg_wm_base`/`playos_manager_v1` globals
- Fullscreen `xdg_toplevel` surface — no decorations, no resize
- `wl_egl_window` + EGL/GLES2 context (`eglBindAPI(EGL_OPENGL_ES_API)`), made current before raylib's `rlgl` init
- Frame callbacks for v-sync pacing + `eglSwapBuffers` in `SwapScreenBuffer()`

Rendering is Raylib-only; Raylib is **not** the input path. Controller input
stays shell-owned direct evdev (`src/input.c`) so reserved SYSTEM/QUICK_MENU
buttons survive. `PollInputEvents()` in the backend only resets raylib's
internal input state. Lifecycle events are polled in `main.c` via
`playos_lifecycle_poll()` — suspend/background skips `BeginDrawing`/
`EndDrawing`, and TERMINATE exits cleanly (`running = false`, no bare
`exit()`).

---

## Build

```cmake
# playos-shell/CMakeLists.txt (PLAYOS_SHELL_USE_RAYLIB=ON)
add_subdirectory(external/raylib)   # vendored Raylib 6.0, PLATFORM=PlayOS
find_library(PLAYOS_LIB playos ...) # libplayos from playos-platform-api

target_sources(playos-shell PRIVATE
    src/main.c
    src/input.c
    src/screen_home.c
    src/screen_library.c
    src/screen_game_detail.c
    src/screen_settings.c
    src/render_util.c
)
target_link_libraries(playos-shell PRIVATE raylib ${PLAYOS_LIB} m)
```
