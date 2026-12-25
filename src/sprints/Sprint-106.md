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
- **Lifecycle:** single-byte events on `PLAYOS_LIFECYCLE_FD` read non-blockingly with
  `playos_lifecycle_poll()`/`playos_lifecycle_fd()`: `FOREGROUND` at spawn and when the compositor enters
  GAME_FOREGROUND, `BACKGROUND` (overlay foreground; init SIGSTOPs after ~500 ms), `RESUME`, `SUSPEND`
  (quiesce ≤500 ms), `TERMINATE` (exit 0 within 2 s; init also sends SIGTERM). Missing fd = foreground-only.
- **Wayland/first frame:** connect to `WAYLAND_DISPLAY` (`playos-0`), bind only standard globals
  (`wl_compositor` ≤v4, `xdg_wm_base` v1), create an xdg_toplevel fullscreen surface, commit the first non-null
  buffer — the compositor classifies the unclaimed toplevel as the game while `GAME_STARTING`/later and marks
  `GameSurfaceReady`. No decorations; SDL3's Wayland driver handles configure/resize.
- **Audio:** ALSA only; the foreground game is the sole PCM owner; stop/mute on BACKGROUND/SUSPEND.
- **Storage:** `PLAYOS_SAVE_PATH` / `PLAYOS_CACHE_PATH` are per-profile and created by init; `PLAYOS_INSTALL_PATH`
  is the game dir (read-only to the game).
- **Dev tooling:** `playos-devd` + `playos-dev` (CLI/MCP) provide deploy/games/logs/screenshots/perf and uinput
  virtual gamepad/keyboard input (S30/S41–S45); the emulator has `scripts/emulator-run.sh` with
  `--game-dir DIR --game-id ID` (S15) so a game can be run without image seeding; `build-emulator.sh` builds
  the device binary and boots it. Dev images allow SSH/devd; production does not.

### Gotchas that will cost hours

- **Virtual joystick flag is mandatory:** if S104's SDL3 lacks `SDL_VIRTUAL_JOYSTICK=ON` (config
  `SDL_JOYSTICK_VIRTUAL 1`), `SDL_AttachVirtualJoystick` / `SDL_SetJoystickVirtualAxis/Button` don't exist.
  Verify early (`nm -D libSDL3.so`, `SDL_build_config.h`); escalate to S104 rather than building a second SDL3
  locally.
- **Input must run on the main thread with the SDL event pump:** synthesize/update virtual joystick state from
  the same loop that pumps SDL events; don't touch SDL joystick APIs from a worker thread. Axis/button IDs follow
  `SDL_GAMEPAD_BUTTON_*`/`SDL_GAMEPAD_AXIS_*` standard mapping; feed `SDL_SetJoystickVirtualButton` and
  `SDL_SetJoystickVirtualAxis` (note SDL virtual axis range/format; verify with the SDL API of 3.4.x) and a
  standard gamepad mapping so `SDL_Gamepad` sees a normalized pad.
- **Disable SDL's real joystick/udev scanning under PlayOS:** avoid opening `/dev/input` and `/run/udev`; hint
  or build flags must keep reserved buttons out of the app (the compositor strips them at the seat, but raw
  evdev would still expose the keycodes). Verify with `strace`/logs that no `/dev/input` or `/run/udev` path is
  opened by the game process.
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
- **`SDL_HINT_VIDEO_DRIVER`/Wayland:** SDL3 built without X11/KMSDRM; set Wayland explicitly for determinism and
  check `SDL_GetCurrentVideoDriver()` is `"wayland"`. SDL's Wayland driver wants `libxkbcommon` (image has it)
  and a valid `XDG_RUNTIME_DIR=/run/playos` (init sets it).
- **Reserved buttons:** SYSTEM/QUICK_MENU are consumed by the compositor/overlay; the bridge must never map them.
  With devd input injection, confirm the overlay appears and the app sees no mapped button.
- **Emulator/QEMU rendering is software (llvmpipe):** expect low FPS; verify functional correctness and record
  the limitation instead of treating FPS as a failure. The Ally is the performance target.
- **devd virtual pad timing:** `playos-dev`/devd input injection is serialized and not representative for
  interactive feel/FPS; use it for functional evidence (screenshots/OCR/logs), park human feel.
- **SDK generated dirs:** running `export-sdk.sh` wipes `sdk/frameworks`; keep bridge source committed under
  `sdk/frameworks-src/playos-sdl/` and have the export build `libplayos_sdl.a`/header/`playos-sdl.pc` (needs
  the SDK musl compiler + libplayos + SDL3 headers + framework pcs). Don't leave generated artifacts tracked.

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
gamepad, lifecycle events/SIGTERM, fullscreen/app-id/ALSA/storage hints) exported as
libplayos_sdl.a + header + playos-sdl.pc; starter template uses it and builds via the SDK;
emulator/QEMU and Ally sandboxed runtime validation with devd input injection/screenshots/logs;
docs + memorymap updates. No image/Buildroot change; no Landlock/seccomp allowlist edits.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
check the S104 SDL3 build has SDL_VIRTUAL_JOYSTICK=ON (SDL_JOYSTICK_VIRTUAL 1) and the Ally dev image identity from S104,
then implement S106-T1..T5. Commit per task.
```

---

## Decisions locked

1. **`playos_sdl` is optional framework glue, not public ABI:** C99 static library + header, exported under
   `sdk/frameworks/sdl3` as `libplayos_sdl.a`, `playos_sdl/playos_sdl.h`, `playos-sdl.pc`; built by
   `export-sdk.sh` from committed source `sdk/frameworks-src/playos-sdl/`. It does not change `libplayos` or
   `PLAYOS_API_VERSION`; games may ignore it and implement the contract directly.
2. **Input path:** the bridge polls `playos_input_controller_connected()`/`playos_input_get_controller_state()`
   from the game loop and drives an SDL virtual joystick (`SDL_AttachVirtualJoystick`/`SDL_SetJoystickVirtual*`)
   with a standard gamepad mapping; SDL's real evdev/udev joystick enumeration is disabled for PlayOS so
   reserved buttons never enter the app and no raw `/dev/input`/`/run/udev` traffic occurs. SDL mapping/rebinding
   remains authoritative for the game.
3. **Lifecycle path:** the bridge reads `PLAYOS_LIFECYCLE_FD` non-blockingly and installs SIGTERM/SIGINT
   handling; it surfaces events to the game (callback and/or SDL-visible state; TERMINATE → SDL quit / app exit
   path) with contract semantics: TERMINATE exit 0 ≤ 2 s, BACKGROUND/SUSPEND pause+mute, FOREGROUND/RESUME
   resume, missing fd = foreground-only no-op. The game owns the actual pause/mute/render decision.
4. **Video/audio defaults:** the bridge sets Wayland-only usage, `SDL_HINT_APP_ID`, fullscreen xdg_toplevel at
   start, cursor hidden, and ALSA-only audio; no PlayOS trusted protocols, no compositor changes; first frame is
   committed promptly and the app follows the game-window contract.
5. **Storage defaults:** before `SDL_Init`, the bridge sets `XDG_DATA_HOME`/`XDG_CONFIG_HOME`/`XDG_CACHE_HOME`
   and `HOME` fallbacks from `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH` (when set) so SDL's pref paths are
   per-profile; per-game envs (e.g. Taisei's `TAISEI_STORAGE_PATH`) remain the game wrapper's job in S107.
6. **Validation target:** the `templates/sdl3-game` starter is extended to use the bridge and serves as the
   validation game; no new sample repository change. Emulator/QEMU validation uses the existing emulator
   `--game-dir/--game-id` path or devd deploy; no image seeding and no image rebuild.
7. **Evidence:** functional evidence via devd/`playos-dev` (screenshots/OCR, logs, virtual gamepad injection,
   lifecycle counters) on the Ally and emulator; performance numbers are sanity-only on emulator (software GL)
   and p50/p95 recorded on the Ally; human-only feel/perception checks are parked, not claimed.
8. **No sandbox change:** Landlock/seccomp allowlist and game-window contract stay as-is; any denied `/proc` or
   `/dev/*` access is removed/avoided in the bridge/starter or documented as non-fatal.
9. **Vulkan/SDL-GPU and SDL2 remain out of scope** (S104 decision); the validation uses `gl33` or `gles30`
   (select by the SDL3 build and `SDL_GL_*`/renderer config; document which path ran).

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
| S106-T1 | Implement `playos_sdl` bridge library + header + tests (input mapping libplayos→SDL virtual gamepad, lifecycle state machine/events/SIGTERM, init hints/fullscreen/storage env) and export it (`libplayos_sdl.a`, header, `playos-sdl.pc`) via the SDK export path | `playos-tools`, `playos-refdistro` | not started |
| S106-T2 | Wire the bridge into `templates/sdl3-game` (gamepad, lifecycle, storage, fullscreen); extend `validate-templates.sh`/`smoke.sh` to build and assert the bridged starter | `playos-tools` | not started |
| S106-T3 | Emulator/QEMU end-to-end validation: run the bridged starter in the sandbox; verify Wayland fullscreen + first frame, GL path, ALSA audio, controller via devd uinput → libplayos → SDL virtual gamepad, reserved buttons absent, lifecycle events/clean exit, per-profile storage, no Landlock/seccomp denials; record logs/screenshots | `playos-tools` | not started |
| S106-T4 | Ally end-to-end validation on the S104 dev image: deploy starter to `/data/games` via existing dev tooling; same functional checks + two profiles; fps/startup sanity; capture screenshots/logs and no-denial evidence | `playos-tools` | not started |
| S106-T5 | Update SDK docs (`sdk.md`, `graphics.md` bridge API + SDL/sandbox gotchas) and memorymap gotchas/recipe/STATUS; record validation evidence | `playos-tools`, `playos-memorymap` | not started |
| S106-T6 | Close-out: Result, command/evidence log, pins, roadmap/SUMMARY/memorymap updates | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `export-sdk.sh` exports `sdk/frameworks/sdl3/lib/libplayos_sdl.a`, `.../include/playos_sdl/playos_sdl.h` and
   `playos-sdl.pc`; isolated `pkg-config playos-sdl` resolves; the bridged `sdl3-game` starter builds via the SDK
   to a musl `bin/game` with only allowed NEEDED libraries.
2. **Ally (S104 dev image, init sandbox):** the starter launches from `/data/games/<id>`, presents a fullscreen
   1080p Wayland surface (`GameSurfaceReady`/`GAME_FOREGROUND` in logs), audio output opens (ALSA), controller
   input (buttons, d-pad, sticks, triggers) reaches the app via libplayos→SDL virtual gamepad, reserved
   SYSTEM/QUICK_MENU are not delivered as game input, TERMINATE exits 0 within 2 s, BACKGROUND/SUSPEND pauses
   and mutes and FOREGROUND/RESUME continues, per-profile storage paths are used (two profiles differ), and no
   Landlock/seccomp denial errors appear in logs/strace.
3. **Emulator/QEMU:** the same functional path runs (renderer/audio may be software/limited — record honestly);
   screenshots/logs capture menu, input response, lifecycle transitions and clean exit.
4. Negative/edge checks recorded: missing lifecycle fd behaves foreground-only; no raw `/dev/input` or
   `/run/udev` access by the game; wrapper `exec` PID semantics observed.
5. Docs updated with bridge usage, sandbox gotchas, SDL validation evidence; starter + smoke green; no image or
   Landlock/seccomp change in this sprint.
6. Result filled with commands, screenshots/log paths, perf sanity numbers, pinned commits and parked items.

---

## Test Strategy

- **Host:** unit tests for bridge logic using the libplayos stub backend where possible (input button/axis
  mapping, virtual-pad state transitions, lifecycle event decoding, env path setup); compile/link checks for the
  exported library; `smoke.sh`/`validate-templates.sh`.
- **SDK build:** device build of the bridged starter; musl ABI + NEEDED allowlist.
- **Emulator/QEMU (layer 4):** run the starter in the emulator under the sandbox via the existing game-dir
  injection path; software GL accepted; collect logs/screenshots.
- **On device (ROG Ally, layer 6):** dev image from S104, devd/SSH deploy, devd virtual gamepad injection,
  screenshots (OCR where needed), logs, lifecycle and profile checks; fps/startup sanity.
- **Not claimed:** human audio/visual feel; production image run; long soak; 3D game content.

---

## Risks

| Risk | Mitigation |
|---|---|
| S104 SDL3 lacks `SDL_VIRTUAL_JOYSTICK` (build flag missing) | Verify at sprint start (`SDL_build_config.h`, `nm -D`); escalate to S104/rebuild the package; do not fork SDL locally |
| SDL real joystick/udev still scanned (reserved buttons/raw evdev leak) | Disable scanning in bridge/build; verify no `/dev/input`/`/run/udev` opens; document any hint needed |
| Virtual-pad mapping/axis range mistakes (deadzone/drift/trigger mismatch) | Use SDL 3.4 standard mapping API; test dpad/stick/triggers with devd injection; document deadzone/min-range handling; update gotchas |
| Input/SDL calls from non-main thread | Bridge poll is main-thread only in documented API; starter demonstrates; tests cover |
| Lifecycle exit hangs (>2 s) on audio/Wayland teardown | Early break, close audio/stream, don't wait on blocked threads; measure and record exit time; patch starter/bridge |
| ALSA underrun/ownership after SIGSTOP | Pause/mute on BACKGROUND/SUSPEND; resume/reopen; sanity check with devd/lifecycle; human audio feel parked |
| `/proc` or `/dev/*` accesses denied under Landlock | Avoid via env/paths/hints; test under sandbox; patch locally or document as non-fatal; never edit allowlist |
| Emulator software GL/audio limitations mask failures | Functional assertions; record QEMU limitation; Ally is authoritative for runtime |
| S104 dev image not available/online for Ally run | Track S104 Result for image identity/OTA; if blocked, use emulator evidence and park Ally run explicitly (Phase 2 needs the image) |
| Generated export wipes bridge source/lib | Source under `sdk/frameworks-src/playos-sdl/`; export builds into `sdk/frameworks/sdl3`; idempotency test |

---

## Result

**Closed:** _pending_ — fill at close-out with bridge API summary, export/pkg-config evidence, starter build,
Ally + emulator validation matrix (logs/screenshots/lifecycle/storage/perf), denied-path audit and parked human
checks.
