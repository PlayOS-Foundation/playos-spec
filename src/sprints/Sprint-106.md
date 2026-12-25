# Sprint 106 — PlayOS–SDL3 Bridge and Framework End-to-End Validation

**Goal:** Provide the reusable `playos_sdl` framework glue (libplayos controller state → SDL virtual gamepad,
lifecycle events, fullscreen/first-frame and storage/XDG defaults) in the SDK SDL3 framework, and prove that an
SDL3 app built solely with the SDK behaves as a compliant PlayOS game in the real sandbox on the emulator and
the ROG Ally.

**Primary outcome:** `playos_sdl` header/library/pkg-config are exported under `sdk/frameworks/sdl3`; the
`sdl3-game` starter (built with the S105 toolchain) runs through `playos-init` under the unmodified games
sandbox on the Ally and emulator: fullscreen Wayland surface with a desktop-GL/GLES first frame, ALSA audio,
controller input surfaced as SDL gamepad events with reserved buttons absent, lifecycle honors
TERMINATE/BACKGROUND/SUSPEND/FOREGROUND/RESUME, per-profile storage paths are used, and no Landlock/seccomp
denials occur; smoke/validation scripts and docs are updated.

**Status:** 🟡 Specified (2026-12-25) — implementation not started.

**Sequencing:** Phase 1 of Lane O, after [S104](Sprint-104.md) (image SDL3 options incl. virtual joystick) and
[S105](Sprint-105.md) (framework export + Meson support). S106 gates [S107](Sprint-107.md) (the Taisei bundle
uses the framework; S108 uses the bridge and validated conventions). Touches `playos-tools` (committed bridge
source, SDK export wiring, starter template, smoke/validation, docs) and close-out `playos-spec` /
`playos-memorymap`; `playos-refdistro` only if an export-script hook is needed (no image/Buildroot change).
Independent of Lanes B/C/D/M/N and of S97–S100.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-tools/AGENTS.md`, `playos-tools/docs/sdk.md`,
`playos-tools/docs/graphics.md`, `playos-spec/src/game-window-contract.md`,
`playos-spec/src/security-model.md`, `playos-platform-api/include/playos/{playos_input,playos_lifecycle,playos_storage}.h`,
`playos-refdistro/scripts/export-sdk.sh`, `playos-tools/sdk/scripts/{build-device,build-emulator,build-desktop,smoke,validate-templates}.sh`,
`playos-tools/templates/sdl3-game/` (from S105), `playos-spec/src/sprints/Sprint-106.md`,
[ADR-0013](../adr/ADR-0013-input-delivery.md), [ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md),
[ADR-0024](../adr/ADR-0024-sdl3-framework.md), and `playos-memorymap/STATUS.md` + `RECIPES/` for device
deploy/run commands.

### State of the world (condensed — still authoritative)

- **SDK after S104/S105:** `sdk/frameworks/sdl3/` has SDL3 3.4.20 (Wayland video, EGL desktop GL + GLES, ALSA,
  SDL's X11/GLX/KMSDRM video drivers and PulseAudio/PipeWire/DBus/libudev disabled, HIDAPI joystick
  drivers/libusb off (HIDAPI subsystem on as the virtual-joystick CMake gate), `SDL_VIRTUAL_JOYSTICK=ON` /
  config `SDL_JOYSTICK_VIRTUAL 1`, Vulkan off; GLVND/X11 client libs for desktop GL) plus the
  dependency closure and SDK-relative `.pc`; `sdk/meson/` + Meson-aware `build-device.sh`/`build-emulator.sh`;
  `templates/sdl3-game/` is a minimal Meson SDL3 starter; generated dirs (`sdk/frameworks`, `sdk/lib`, …) are
  wiped by export — committed glue source lives outside them (e.g. `sdk/frameworks-src/playos-sdl/`).
- **Image after S104:** Ally dev/prod + QEMU + emulator + Intel images contain the shared SDL3/dependency
  libraries; the Ally dev image identity for Phase 2 is recorded in the S104 Result.
- **Game contract (authoritative):** games are launched by `playos-init` from `/data/games/<id>/` (cwd), as
  uid/gid 1001 with `PR_SET_NO_NEW_PRIVS`, Landlock allowlist + seccomp. Env: `XDG_RUNTIME_DIR=/run/playos`,
  `WAYLAND_DISPLAY=playos-0`, `PLAYOS_GAME_ID`, `PLAYOS_PROFILE_ID`, `PLAYOS_INSTALL_PATH`, `PLAYOS_SAVE_PATH`,
  `PLAYOS_CACHE_PATH`, `PLAYOS_LAUNCH_TOKEN`, `PLAYOS_LIFECYCLE_FD` (optional), `PLAYOS_METRICS` on dev images.
  `init` execs the manifest `executable` with **no arguments**; a wrapper must `exec` (same PID) so signals and
  lifecycle work.
- **Landlock allowlist (from `playos-init/src/security/landlock.c`):** game dir RO (READ_FILE|READ_DIR|EXECUTE),
  saves/cache dirs RW listable, `/tmp`, `/run/playos`, `/lib` + `/usr/lib` READ_FILE|EXECUTE, `/dev/snd` RW,
  `/dev/input` RO, `/dev/dri` RW (render node; primary denied by DAC), `/dev` enumerable, `/dev/shm` RW, `/sys`
  RO, `/etc` RO, `/usr/share/alsa`, `/dev/snd`, `/usr/share/glvnd`, `/usr/share/vulkan/icd.d`. **`/proc` is not
  allowed**; `/run/udev` is not allowed; `/dev` is enum-only (opening `/dev/null` etc. is not covered by a
  rule). Games must not open trusted sockets or bind `playos_manager_v1`/`playos_shell_v1`/`playos_overlay_v1`.
- **Input:** `playos_input_controller_connected()` + `playos_input_get_controller_state(&state)` per frame
  (`PLAYOS_BUTTON_SOUTH/EAST/WEST/NORTH/START/SELECT/DPAD_*/L1/R1/L3/R3`, axes `LEFT_X/Y`, `RIGHT_X/Y`,
  `LEFT_TRIGGER`, `RIGHT_TRIGGER`; reserved SYSTEM/QUICK_MENU/POWER never delivered). Do not open raw evdev.
- **SDL3 virtual joystick facts (3.4.20):** `SDL_AttachVirtualJoystick(const SDL_VirtualJoystickDesc*)` expects a
  descriptor initialized with `SDL_INIT_INTERFACE(&desc)` (it checks `desc->version >= sizeof(*desc)`) and returns
  an `SDL_JoystickID`. `SDL_SetJoystickVirtualAxis/Button` take an **`SDL_Joystick *`** (obtained via
  `SDL_OpenJoystick(id)`), not the instance id. Set `desc.type = SDL_JOYSTICK_TYPE_GAMEPAD`; SDL then supplies
  a **built-in gamepad mapping** (`VIRTUAL_JoystickGetGamepadMapping`), no custom mapping file is needed. That
  mapping walks a fixed order and assigns sequential targets: buttons SOUTH, EAST, WEST, NORTH, BACK, GUIDE,
  START, LEFT_STICK, RIGHT_STICK, LEFT_SHOULDER, RIGHT_SHOULDER, DPAD_UP/DOWN/LEFT/RIGHT, MISC1, paddles…;
  axes LEFTX, LEFTY, RIGHTX, RIGHTY, LEFT_TRIGGER, RIGHT_TRIGGER. `button_mask`/`axis_mask` select the subset,
  and the indices passed to `SDL_SetJoystickVirtualButton/Axis` must be the **sequential indices in that order**
  (so omit GUIDE/reserved bits and keep `nbuttons`/`naxes` consistent). Axes are `Sint16`; map sticks −1..1 to
  −32768..32767 and triggers 0..1 to 0..32767. The descriptor's optional `Update` callback (or a main-loop push
  followed by `SDL_UpdateJoysticks()`) is where libplayos state is copied in; keep all SDL calls on the main
  thread. `SDL_OpenGamepad` works against the virtual pad via the built-in mapping and is what Taisei uses.
- **SDL3 Linux joystick driver cannot be compiled out or disabled by a plain hint:** `SDL_JOYSTICK_LINUX` is
  compiled in and `SDL_INIT_JOYSTICK/GAMEPAD` runs its detection, which scans `/dev/input/event*` and opens them
  `O_RDONLY` (allowed by the Landlock allowlist). `SDL_HINT_JOYSTICK_BLACKLIST_DEVICES` only matches USB VID/PID
  pairs. The usable mechanism is **`SDL_HINT_JOYSTICK_LINUX_CLASSIC=1`** set before `SDL_Init`: the driver then
  scans only `/dev/input/js*`, and PlayOS kernels have `# CONFIG_INPUT_JOYDEV is not set` (Ally and QEMU configs;
  verified in the built Ally `.config`, no joydev module), so no physical joystick enumerates and no
  `/dev/input/event*` is opened. Also set `SDL_HINT_JOYSTICK_HIDAPI=0` and `SDL_HINT_HIDAPI_UDEV=0`
  (`SDL_LIBUDEV=OFF` build). Verify with strace; revisit if joydev is ever enabled.
- **Lifecycle:** single-byte events on `PLAYOS_LIFECYCLE_FD` read non-blockingly with
  `playos_lifecycle_poll(PlayOSLifecycleEvent *event)` (returns 1/0/−1; enum
  `PLAYOS_LIFECYCLE_FOREGROUND/BACKGROUND/SUSPEND/RESUME/TERMINATE`; `playos_lifecycle_fd()` also exists):
  `FOREGROUND` at spawn and when the compositor enters GAME_FOREGROUND, `BACKGROUND` (overlay foreground; init
  SIGSTOPs after ~500 ms), `RESUME`, `SUSPEND` (quiesce ≤500 ms), `TERMINATE` (exit 0 within 2 s; init also sends
  SIGTERM). Missing fd = foreground-only.
- **Wayland/first frame:** connect to `WAYLAND_DISPLAY` (`playos-0`), bind only standard globals
  (`wl_compositor` ≤v4, `xdg_wm_base` v1), create an xdg_toplevel fullscreen surface, commit the first non-null
  buffer — the compositor classifies the unclaimed toplevel as the game while `GAME_STARTING`/later and marks
  `GameSurfaceReady`. No decorations; SDL3's Wayland driver handles configure/resize.
- **Audio:** ALSA only; the foreground game is the sole PCM owner; stop/mute on BACKGROUND/SUSPEND.
- **Storage:** `PLAYOS_SAVE_PATH` / `PLAYOS_CACHE_PATH` are per-profile and created by init (save/cache dirs are
  created by init before launch); `PLAYOS_INSTALL_PATH` is the game dir (read-only to the game). libplayos also
  exposes `playos_storage_get_saves_path()`, `playos_storage_get_cache_path()`,
  `playos_storage_get_install_path()`, `playos_storage_get_screenshots_path()`, `playos_storage_get_profile_id()`
  and `playos_storage_atomic_write()/atomic_replace()`; prefer these or the env vars (returns NULL when
  unavailable, e.g. desktop run). `SDL_GetBasePath()` reads `/proc/self/exe` (denied by Landlock) — don't use it.
- **Dev tooling:** `playos-devd` + `playos-dev` (CLI/MCP) on dev images provide `status`, `logs game:<id>`
  (`logs` sources: `shell|compositor|init|devd|boot|game:<id>`), `games list|launch|terminate`, `shot`
  (`--burst/--interval/--region/--baseline/--diff`, not `screenshot`), `input attach|destroy|button|axis|key`
  (`--kind gamepad|keyboard`, `--hold-ms`), `seq <file>`, `perf`/`bench`/`profile`/`stream`. Devd input uses
  uinput; the Ally/QEMU kernels have `CONFIG_INPUT_UINPUT=y`. Production images have no devd/SSH.
- **Emulator tooling (no devd/SSH in the emulator image):** `playos_emulator_defconfig` has no `playos-devd` and
  no Dropbear; `scripts/emulator-run.sh --game-dir DIR [--game-id ID]` (also `--timeout SECS`, `--display
  none|sdl`, `--gamepad /dev/input/eventN` via QEMU `input-linux`, `--keep`) stages the payload on a `playos-data`
  disk, boots with `playos.autostart=<game-id>`, and verifies init autostart/spawn plus compositor rendering from
  the serial log and `/log/compositor-stderr.log` (read via `debugfs`); it has no screenshot capture. The game's
  stderr log is `/log/game-<id>-stderr.log` on the data disk (read with `debugfs` from a kept run). Emulator
  kernel is `board/qemu-x86_64/linux.config` (UINPUT=y); no ALSA hardware in QEMU.

### Gotchas that will cost hours

- **Virtual joystick flag is mandatory:** if S104's SDL3 lacks `SDL_VIRTUAL_JOYSTICK=ON` (config
  `SDL_JOYSTICK_VIRTUAL 1`), `SDL_AttachVirtualJoystick` / `SDL_SetJoystickVirtualAxis/Button` don't exist.
  Verify early (`nm -D libSDL3.so`, `SDL_build_config.h`); escalate to S104 rather than building a second SDL3
  locally.
- **Input must run on the main thread with the SDL event pump, and the virtual-joystick API is quirky:**
  initialize the descriptor with `SDL_INIT_INTERFACE(&desc)` (otherwise `SDL_AttachVirtualJoystick` returns 0 with
  "Invalid desc"), set `type = SDL_JOYSTICK_TYPE_GAMEPAD`, open the returned instance with `SDL_OpenJoystick(id)`
  and pass that `SDL_Joystick *` to `SDL_SetJoystickVirtualButton/Axis` (not the id). Fill
  `button_mask`/`axis_mask` with the desired subset of `SDL_GAMEPAD_BUTTON_*`/`SDL_GAMEPAD_AXIS_*` and feed the
  **sequential** indices SDL's built-in virtual mapping assigns in its fixed order (see handover; omit GUIDE and
  other reserved bits). Axes are `Sint16`. The mapping is automatic for
  `SDL_JOYSTICK_TYPE_GAMEPAD` (no mapping string needed); `SDL_OpenGamepad` then exposes a normal gamepad.
  Drive updates from the main loop (or `desc.Update` + `SDL_UpdateJoysticks()`); don't touch SDL joystick APIs
  from a worker thread.
- **Disable SDL's real joystick/udev scanning under PlayOS:** `SDL_JOYSTICK_LINUX` is compiled in and cannot be
  turned off through CMake or a plain hint; with default settings `SDL_INIT_JOYSTICK/GAMEPAD` scans
  `/dev/input/event*` and opens devices O_RDONLY (Landlock allows /dev/input RO), exposing the physical pad and
  its reserved keycodes. Set `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1` before `SDL_Init` (scan only `/dev/input/js*`;
  PlayOS kernels have `CONFIG_INPUT_JOYDEV` unset, so none exist), plus `SDL_HINT_JOYSTICK_HIDAPI=0` and
  `SDL_HINT_HIDAPI_UDEV=0`. Verify with strace that no `/dev/input/event*` or `/run/udev` is opened.
- **Do not weaken the sandbox:** `/proc` stays denied. SDL's `SDL_GetBasePath`/`SDL_GetPrefPath` and diagnostics
  may touch `/proc/self/exe` or os-release paths; use explicit env/paths (`XDG_*`, `HOME`, `SDL_HINT_*`,
  project envs) and verify under Landlock. Any library touching `/dev/null` may fail (the `/dev` rule is
  enum-only); test and report — patch the game/bridge, not the allowlist.
- **ALSA under SIGSTOP:** init SIGSTOPs a non-cooperative background game ~500 ms after `BACKGROUND`; pause the
  SDL audio stream on `BACKGROUND`/`SUSPEND` and re-open/restart on `FOREGROUND`/`RESUME` so resume doesn't
  underrun or hold the device.
- **Exit path:** `TERMINATE` gives 2 s; ensure the game loop breaks, audio/stream is closed, and the process
  exits without waiting on blocked audio threads. The wrapper must `exec` the game (single PID for init signals
  and exit status); don't spawn a child and wait.
- **First frame / startup:** the compositor has no game-start timeout, but the shell shows a waiting state until
  `GameSurfaceReady`; create the window/fullscreen early and commit a first frame promptly. Record
  boot-to-first-frame; don't hide it behind slow asset loading in the starter.
- **`SDL_HINT_VIDEO_DRIVER`/Wayland:** SDL3 built without X11/KMSDRM; set `SDL_HINT_VIDEO_DRIVER=wayland` (the
  hint exists in SDL3 3.4.20) and `SDL_HINT_AUDIO_DRIVER=alsa`, and check `SDL_GetCurrentVideoDriver()` is
  `"wayland"`. SDL's Wayland driver wants `libxkbcommon` (image has it) and a valid `XDG_RUNTIME_DIR=/run/playos`
  (init sets it). Use `SDL_HINT_APP_ID` for the app id. For GL, set `SDL_GL_*` attributes explicitly before
  creating the window/context (desktop GL 3.3 core or GLES3) and record which context was created.
- **Host has no SDL3 dev package:** `/usr/include/SDL3` and a host `libSDL3` are absent; host tests cannot link
  real SDL3. Keep pure logic (button/axis mapping, sequential virtual-pad index mapping, lifecycle state machine,
  env/XDG setup) in functions testable with host gcc and no SDL/libplayos link (stub inputs), and verify the
  SDL/libplayos wiring through the SDK device build + emulator/Ally. Don't add a host SDL3 dependency.
- **Reserved buttons:** SYSTEM/QUICK_MENU are consumed by the compositor/overlay; the bridge must never map them
  (omit `GUIDE`/reserved bits from the virtual descriptor and never feed a reserved PlayOS button). With devd
  input injection, confirm the overlay appears and the app sees no mapped button.
- **Emulator is headless/no-devd/software-GL:** there is no devd, SSH, screenshot tool or ALSA device in the
  emulator image; validate with `scripts/emulator-run.sh` (headless default; `--display sdl` optional;
  `--gamepad /dev/input/eventN` only if a host evdev is available; `--keep` retains the data disk and logs;
  read `/log/game-<id>-stderr.log` via debugfs). Frame rate is software-GL slow — record functionality, not
  performance. Screenshots/OCR, lifecycle/profile checks and virtual-gamepad injection are Ally-only (devd).
- **devd virtual pad timing:** `playos-dev input` uses uinput and is serialized; it is functional evidence
  (event/state/log/screenshot), not interactive feel/FPS. Use `playos-dev shot` (not `screenshot`), `logs
  game:<id>`, `games list|launch|terminate`, `status`, `seq`/`profile`/`perf`; see `playos-dev --help`.
- **SDK generated dirs and bridge build order:** running `export-sdk.sh` wipes `sdk/frameworks`; keep bridge
  source committed under `sdk/frameworks-src/playos-sdl/` and have the export build `libplayos_sdl.a`/header/
  `playos-sdl.pc`. `export-sdk.sh` copies the toolchain late in the script, so build the bridge after the
  toolchain and SDL framework exist (or use `$OUT/host/.../gcc` + sysroot flags) and compile with `-fPIC -std=c99`
  against `sdk/include` + `sdk/frameworks/sdl3/include`. Export only the static archive (no `.so`); link order
  for games is `-lplayos_sdl -lSDL3 -lplayos` (the pc should declare `Requires: sdl3 playos`). Don't track
  generated outputs.
- **Starter staging/id:** `emulator-run.sh` and deploy paths use `manifest.json`'s `id` as the `/data/games/<id>`
  directory name; the starter's manifest id must be a valid reverse-DNS placeholder (e.g.
  `com.example.sdl3-game`) and the staged directory must match it. Existing `validate-templates.sh` checks
  expects `src/main.c`, `README.md`, icon and the manifest keys (see S105).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 106 — PlayOS–SDL3 Bridge and Framework End-to-End Validation.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-106.md — the complete,
agent-ready spec. Also read game-window-contract.md, security-model.md, ADR-0013, ADR-0020,
ADR-0024, Sprint-104.md, Sprint-105.md, playos-platform-api/include/playos/{playos_input,
playos_lifecycle,playos_storage}.h, playos-tools/docs/{sdk,graphics}.md, and the existing
templates/templates scripts.

WORK ISOLATED: implement the bridge + export hook + starter integration + validation scripts in
playos-tools (and export-sdk.sh in playos-refdistro only if needed). Other repositories are
read-only reference. Close-out S106-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: committed sdk/frameworks-src/playos-sdl bridge (libplayos input -> SDL virtual
gamepad via SDL_INIT_INTERFACE/type GAMEPAD/sequential indices; lifecycle events/SIGTERM;
Wayland/fullscreen/app-id/ALSA/storage hints; classic-Linux-driver hint so no /dev/input/event*
opens) exported as libplayos_sdl.a + header + playos-sdl.pc (Requires sdl3 playos); starter
template uses it and builds via the SDK; pure-logic host tests (no host SDL3); emulator
validation with scripts/emulator-run.sh (no devd on emulator) and Ally validation with
playos-dev (shot/logs/input/games/status) under the init sandbox; docs + memorymap updates.
No image/Buildroot change; no Landlock/seccomp allowlist edits.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
check the S104 SDL3 build has SDL_VIRTUAL_JOYSTICK=ON (SDL_JOYSTICK_VIRTUAL 1) and the Ally dev image identity from S104,
confirm /dev/input/js* absence/JOYDEV unset on the Ally kernel, then implement S106-T1..T5. Commit per task.
```

---

## Decisions locked

1. **`playos_sdl` is optional framework glue, not public ABI:** C99 static library + header, exported under
   `sdk/frameworks/sdl3` as `libplayos_sdl.a`, `playos_sdl/playos_sdl.h`, `playos-sdl.pc` (`Requires: sdl3
   playos`, `Libs: -lplayos_sdl`); built with `-fPIC -std=c99` by `export-sdk.sh` from committed source
   `sdk/frameworks-src/playos-sdl/` after the SDK toolchain/framework are in place. It does not change
   `libplayos` or `PLAYOS_API_VERSION`; games may ignore it and implement the contract directly.
2. **Input path:** the bridge polls `playos_input_controller_connected()`/`playos_input_get_controller_state()`
   and drives an SDL virtual joystick: descriptor via `SDL_INIT_INTERFACE(&desc)`, `type =
   SDL_JOYSTICK_TYPE_GAMEPAD`, button/axis masks covering the PlayOS buttons/axes (GUIDE/reserved omitted),
   `SDL_AttachVirtualJoystick` → `SDL_OpenJoystick` handle → `SDL_SetJoystickVirtualButton/Axis` with the
   sequential indices SDL's built-in virtual gamepad mapping assigns (fixed order listed in the handover);
   sticks −1..1 → −32768..32767, triggers 0..1 → 0..32767; main-thread updates (`Update` callback or push +
   `SDL_UpdateJoysticks()`). Set `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1`, `SDL_HINT_JOYSTICK_HIDAPI=0`,
   `SDL_HINT_HIDAPI_UDEV=0` before `SDL_Init` so SDL's Linux driver scans only `/dev/input/js*` (none on PlayOS;
   `CONFIG_INPUT_JOYDEV` unset) and never opens `/dev/input/event*`; SDL mapping/rebinding remains authoritative.
3. **Lifecycle path:** the bridge polls `playos_lifecycle_poll(&event)` (enum
   `PLAYOS_LIFECYCLE_FOREGROUND/BACKGROUND/SUSPEND/RESUME/TERMINATE`, return 1/0/−1) and installs
   SIGTERM/SIGINT handlers (flag only in the handler); it surfaces events to the game (callback and/or
   SDL-visible state; TERMINATE → SDL quit/app exit path) with contract semantics: TERMINATE exit 0 ≤ 2 s,
   BACKGROUND/SUSPEND pause+mute, FOREGROUND/RESUME resume, missing fd = foreground-only no-op. The game owns
   the actual pause/mute/render decision.
4. **Video/audio defaults:** before `SDL_Init` the bridge sets `SDL_HINT_VIDEO_DRIVER=wayland`,
   `SDL_HINT_AUDIO_DRIVER=alsa`, `SDL_HINT_APP_ID`, `SDL_HINT_VIDEO_WAYLAND_ALLOW_LIBDECOR=0`; creates a
   fullscreen xdg_toplevel at start (no decorations), hides the cursor, and documents explicit `SDL_GL_*`
   attributes for desktop GL 3.3 core or GLES3. No PlayOS trusted protocols, no compositor changes; first frame
   committed promptly per the game-window contract.
5. **Storage defaults:** before `SDL_Init`, prefer `playos_storage_get_saves_path()`/`playos_storage_get_cache_path()`
   (fallback `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`) and set `XDG_DATA_HOME`/`XDG_CONFIG_HOME`/`XDG_CACHE_HOME`
   and a `HOME` fallback so SDL pref paths are per-profile; directories are created by init. Per-game envs
   (e.g. Taisei's `TAISEI_STORAGE_PATH`) remain the game wrapper's job in S107.
6. **Validation target:** the `templates/sdl3-game` starter is extended to use the bridge and serves as the
   validation game; no new sample repository change. Its manifest id must match the staged `/data/games/<id>`
   directory (emulator-run.sh derives the game id from the manifest). Emulator validation uses
   `scripts/emulator-run.sh --game-dir … --game-id …` (headless default; no devd/SSH/screenshots in the emulator
   image); Ally validation uses the S104 dev image and devd/`playos-dev`; no image seeding and no image rebuild.
7. **Evidence:** Ally: `playos-dev status`, `shot` (burst/region/OCR), `logs game:<id>`, `input` (uinput
   gamepad), `games list|launch|terminate`, `seq`/`profile` for functional checks; emulator: `emulator-run.sh`
   output + `--keep` serial/data disk (debugfs-read `/log/compositor-stderr.log` and
   `/log/game-<id>-stderr.log`), optional `--gamepad /dev/input/eventN` if a host evdev exists, `--display sdl`
   optional. Performance is sanity-only on emulator (software GL) and p50/p95 recorded on Ally; human feel
   parked.
8. **No sandbox change:** Landlock/seccomp allowlist and game-window contract stay as-is; any denied `/proc` or
   `/dev/*` access is avoided in the bridge/starter (no `SDL_GetBasePath()`; `/proc` stays denied) or documented
   as non-fatal.
9. **Host tests cover pure logic only:** the host has no SDL3/libplayos dev stack for this target; keep button/
   axis/sequential-index mapping, lifecycle state machine and env/XDG path setup in plain-C functions testable
   with host gcc and injected/stubbed inputs. The SDL/libplayos wiring is validated by the SDK cross-build,
   emulator run and Ally run.
10. **Vulkan/SDL-GPU and SDL2 remain out of scope** (S104 decision); the starter/bridge explicitly select
    desktop GL 3.3 core (`gl33`) or GLES3 and record which context was created on each target (prefer GL 3.3 on
    Ally; emulator softpipe GL/GLES as available; fallback documented).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | Committed `sdk/frameworks-src/playos-sdl/` bridge source/header/tests + `playos-sdl.pc` build; starter template bridge integration; smoke/validation scripts; docs (`sdk.md`, `graphics.md` porting + sandbox notes) |
| `playos-refdistro` | `scripts/export-sdk.sh` builds/exports `libplayos_sdl.a` + header + `playos-sdl.pc` (only if not done in a tools script invoked by export); no image change |
| `playos-spec` | Sprint Result; roadmap/SUMMARY status |
| `playos-memorymap` | Gotchas (SDL virtual joystick, sandbox paths, lifecycle/ALSA), recipe/STATUS |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S106-T1 | Implement `playos_sdl` bridge library + header + pure-logic host tests (virtual-gamepad descriptor via `SDL_INIT_INTERFACE`/`GAMEPAD` type, sequential indices, `SDL_OpenJoystick` handle, `SDL_SetJoystickVirtual*`; lifecycle poll/SIGTERM state machine; hints incl. `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1`, video/audio/app-id, XDG/storage env) and export (`libplayos_sdl.a`, header, `playos-sdl.pc` Requires sdl3 playos) built with `-fPIC` after toolchain/framework in `export-sdk.sh` | `playos-tools`, `playos-refdistro` | not started |
| S106-T2 | Wire the bridge into `templates/sdl3-game` (gamepad mapping, lifecycle events/SIGTERM, storage, fullscreen + explicit GL attributes, manifest id matches staged dir); extend `validate-templates.sh`/`smoke.sh` to build/assert the bridged starter (musl ABI, NEEDED `libSDL3.so.0`/`libplayos_sdl`, no raylib/X11/Pulse/PipeWire/libudev) | `playos-tools` | not started |
| S106-T3 | Emulator validation with `scripts/emulator-run.sh` (headless default, `--game-dir`/`--game-id`, `--keep`): verify init autostart/spawn, Wayland fullscreen + first frame, which GL/GLES context was created, lifecycle/clean exit and storage from serial/data-disk logs (`/log/compositor-stderr.log`, `/log/game-<id>-stderr.log`); record that devd/screenshots/audible audio are unavailable in the emulator image; `--gamepad` only if a host evdev exists | `playos-tools` | not started |
| S106-T4 | Ally validation on the S104 dev image (apply via pre-approved `playos-dev update --from-squashfs` if needed): `playos-dev` deploy to `/data/games/<id>`, status/logs, `input` uinput gamepad, `shot` screenshots/OCR, `games` launch/terminate; verify fullscreen 1080p, ALSA open, virtual-pad input incl. reserved buttons absent, lifecycle transitions/timing, per-profile storage across two profiles, no Landlock/seccomp denials, fps/startup sanity | `playos-tools` | not started |
| S106-T5 | Update SDK docs (`sdk.md`, `graphics.md` bridge API, SDL virtual-joystick/classic-driver/sandbox gotchas, pure-logic host test note) and memorymap gotchas/recipe/STATUS; record validation evidence and exact commands | `playos-tools`, `playos-memorymap` | not started |
| S106-T6 | Close-out: Result, command/evidence log, pins, roadmap/SUMMARY/memorymap updates | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `export-sdk.sh` exports `sdk/frameworks/sdl3/lib/libplayos_sdl.a` (`-fPIC`), `.../include/playos_sdl/playos_sdl.h`
   and `playos-sdl.pc` (`Requires: sdl3 playos`, `Libs: -lplayos_sdl`); isolated `pkg-config playos-sdl`
   resolves; pure-logic host tests pass; the bridged `sdl3-game` starter builds via the SDK to a musl `bin/game`
   with only allowed NEEDED libraries (`libSDL3.so.0`, `libplayos`/`libplayos_sdl` as applicable, no raylib/X11/
   PulseAudio/PipeWire/libudev); `validate-templates.sh`/`smoke.sh` cover the bridge/starter.
2. **Ally (S104 dev image, init sandbox):** the starter launches from `/data/games/<id>` via `playos-dev`,
   presents a fullscreen 1080p Wayland surface (`GameSurfaceReady`/`GAME_FOREGROUND` in logs), audio output opens
   (ALSA), controller input (buttons, d-pad, sticks, triggers) reaches the app via libplayos→SDL virtual gamepad
   and `SDL_Gamepad` (built-in mapping), reserved SYSTEM/QUICK_MENU are not delivered as game input, TERMINATE
   exits 0 within 2 s, BACKGROUND/SUSPEND pauses and mutes and FOREGROUND/RESUME continues, per-profile storage
   paths are used (two profiles differ), and no Landlock/seccomp denial errors appear in logs/strace.
3. **Emulator (`scripts/emulator-run.sh`):** the bridged starter runs through `playos.autostart`, init spawns it
   under the sandbox and the compositor renders its surface (emulator-run PASSED); logs from the kept data disk
   show the chosen GL/GLES context, lifecycle/clean-exit behavior and per-profile storage; devd/screenshots/
   audible audio are explicitly not available there and the software-GL performance/input/audio limitations are
   recorded honestly (`--gamepad` only if a host evdev exists).
4. Negative/edge checks recorded: missing lifecycle fd behaves foreground-only; strace shows no
   `/dev/input/event*`, `/dev/hidraw*` or `/run/udev` opens and no `/proc` reliance; `SDL_JOYSTICK_VIRTUAL 1` and
   virtual-joystick symbols present; wrapper `exec` PID semantics observed (for Taisei in S107).
5. Docs updated with bridge usage, virtual-joystick/classic-hint/sandbox gotchas, emulator vs Ally validation
   matrix; starter + smoke green; no image or Landlock/seccomp change in this sprint.
6. Result filled with commands, screenshots/log paths (Ally) and kept-run log paths (emulator), perf sanity
   numbers, pinned commits and parked items.

---

## Test Strategy

- **Host:** pure-logic unit tests compiled with host gcc and **no SDL3/libplayos link** (button/axis mapping,
  sequential virtual-pad index mapping, lifecycle state machine/SIGTERM flag, env/XDG path setup) using injected
  state; compile/link checks for the exported `libplayos_sdl.a`/pc; `smoke.sh`/`validate-templates.sh`.
- **SDK build:** device build of the bridged starter via Meson; musl ABI + NEEDED allowlist; symbol check
  `SDL_AttachVirtualJoystick` present.
- **Emulator (layer 4):** `build-emulator.sh`/`emulator-run.sh` (headless default; `--keep`; optional
  `--display sdl`/`--gamepad`) verifies autostart, sandbox spawn, surface render; read guest logs from kept data
  disk via debugfs. Record software-GL/audio/input limitations; no screenshots/devd claim.
- **On device (ROG Ally, layer 6):** S104 dev image + devd; `playos-dev` deploy, `shot`/`logs`/`input`/`games`/
  `status`, two profiles, lifecycle timing and fps/startup sanity.
- **Not claimed:** human audio/visual feel; production image run; long soak; 3D game content; emulator
  screenshots/devd.

---

## Risks

| Risk | Mitigation |
|---|---|
| S104 SDL3 lacks `SDL_VIRTUAL_JOYSTICK` (build flag missing) | Verify at sprint start (`SDL_build_config.h`, `nm -D`); escalate to S104/rebuild the package; do not fork SDL locally |
| SDL's Linux joystick driver scans `/dev/input/event*` (reserved buttons/raw evdev leak) | Set `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1` (js* only; kernel has no JOYDEV), `SDL_HINT_JOYSTICK_HIDAPI=0`, `SDL_HINT_HIDAPI_UDEV=0`; verify with strace; if JOYDEV ever enabled revisit |
| Virtual joystick API misuse (desc version, ids vs joystick handle, sparse mask/sequential indices, axis ranges) | Use `SDL_INIT_INTERFACE`, `type = GAMEPAD`, `SDL_OpenJoystick` handle, masks/indices in SDL's fixed order, sticks/triggers ranges; test via starter and unit-test mapping |
| No host SDL3 dev package makes naive unit tests unbuildable | Keep pure mapping/lifecycle/env logic in SDL-free functions with injected state; verify SDL wiring via SDK device build + emulator/Ally |
| Virtual-pad mapping/axis range mistakes (deadzone/drift/trigger mismatch) | Follow SDL 3.4 source order/ranges; test d-pad/stick/triggers with devd injection; document deadzone/min-range handling; update gotchas |
| Input/SDL calls from non-main thread | Bridge poll is main-thread only in documented API; starter demonstrates; tests cover |
| Lifecycle exit hangs (>2 s) on audio/Wayland teardown | Early break, close audio/stream/signals, don't wait on blocked threads; measure and record exit time; patch starter/bridge |
| ALSA underrun/ownership after SIGSTOP | Pause/mute on BACKGROUND/SUSPEND; resume/reopen; sanity check with devd/lifecycle; human audio feel parked |
| `/proc` or `/dev/*` accesses denied under Landlock | Avoid via env/paths/hints (no `SDL_GetBasePath`); test under sandbox; patch locally or document as non-fatal; never edit allowlist |
| Emulator image has no devd/SSH/screenshots/ALSA | Use `emulator-run.sh` assertions + kept-run debugfs logs; record limitations; Ally is authoritative for input/audio/screenshots/lifecycle UX |
| S104 dev image not applied/online for Ally run | Apply via pre-approved `playos-dev update --from-squashfs`; track S104 Result image identity; if blocked, record emulator evidence and park Ally run explicitly |
| Static bridge lib PIC/link-order/export-order issues | Compile `-fPIC`; export after SDK toolchain/framework are present; `playos-sdl.pc` `Requires: sdl3 playos`; link order `playos_sdl SDL3 playos`; idempotency test |
| Generated export wipes bridge source/lib | Source under `sdk/frameworks-src/playos-sdl/`; export builds into `sdk/frameworks/sdl3`; idempotency test |
| Starter manifest id/dir mismatch breaks emulator/deploy | Use valid placeholder id and stage directory named after it; validate with existing manifest checks |

---

## Result

**Closed:** _pending_ — fill at close-out with bridge API summary, export/pkg-config evidence, starter build,
Ally + emulator validation matrix (logs/screenshots/lifecycle/storage/perf), denied-path audit and parked human
checks.
