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

**Status:** ✅ Done (2026-12-25) — implemented in `playos-tools` `164cdfb` and `playos-refdistro` `2f8e499`; S107 follows.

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
[ADR-0024](../adr/ADR-0024-sdl3-framework.md), and `playos-memorymap/STATUS.md` + `RECIPES/` and
`playos-refdistro/.kimi-code/skills/rogallydeveloper/SKILL.md` for device deploy/run commands.

### State of the world (condensed — still authoritative)

- **SDK after S104/S105 (both done 2026-12-25; `playos-refdistro` `9c13063`, `playos-tools` `b78baeb`):**
  `sdk/frameworks/sdl3/` has SDL3 3.4.20 configured Wayland + EGL desktop GL/GLES + ALSA, virtual joystick
  (`SDL_JOYSTICK_VIRTUAL 1`, `SDL_JOYSTICK_LINUX 1`, no `SDL_USE_LIBUDEV`, no libdecor, X11/KMSDRM/Pulse/
  PipeWire/DBus/Vulkan off) plus the runtime closure and SDK-relative `.pc` (`sdl3`, `freetype2`,
  `libpng16`/`libpng`, `libwebp`, `libsharpyuv`, `libzstd`, `opus`, `opusfile`, `ogg`, `libunibreak`, `zlib`)
  and header-only cglm 0.9.7 (`cglm.pc`, source `sdk/frameworks-src/cglm`). Meson support:
  `sdk/meson/playos-cross.ini.in` resolved per build to `<build>/.playos-cross.ini` with absolute SDK paths
  and **no** `sys_root`; `sdk/scripts/lib-meson-device.sh` shared by `build-device.sh`/`build-emulator.sh`
  (Meson when no `CMakeLists.txt`). `templates/sdl3-game/` is the Meson SDL3 starter (id
  `com.example.template-sdl3-game`, `graphics: "gl33"`, `SDL_CreateRenderer("opengl")`, currently
  `SDL_Init(SDL_INIT_VIDEO)` only — S106 adds the bridge and the joystick/gamepad init flag). Generated dirs
  (`sdk/frameworks`, `sdk/lib`, …) are wiped by export — committed glue source lives outside them
  (`sdk/frameworks-src/playos-sdl/`; cglm is the precedent).
- **Image after S104 (done 2026-12-25, `playos-refdistro` `e720d4c`):** Ally dev/prod + QEMU + emulator +
  Intel images contain the shared SDL3/dependency libraries and desktop-GL parity; the emulator target has
  `libGL.so.1`/`libEGL.so.1`/`libGLESv2.so.2`. The Phase 2 Ally dev image is already applied (slot **b**):
  build-info `PLAYOS_VERSION=dev`, spec `05b35b2…`, shell `ef18772…`, kernel 7.4, build
  2026-12-25T16:52:32Z, bundle version `0.3.30`, squashfs sha256
  `f44c204db07b84f0902ffe69a05a1f5c54d8fbc5a325119c69311eca0dcee29c`; `/usr/lib/libSDL3.so.0.4.20` present.
  Ally built kernel config: `# CONFIG_INPUT_JOYDEV is not set`, `CONFIG_INPUT_UINPUT=y`; no `/dev/input/js*`
  nodes exist (verified on device); existing local profiles are `default`, `u5`, `u6`, `u7`; host has no
  `SDL3` dev package (`/usr/include/SDL3` absent).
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
  (so omit GUIDE/reserved bits and keep `nbuttons`/`naxes` consistent). Axes are `Sint16`: map sticks −1..1 to
  −32768..32767 and triggers 0..1 to **−32768..32767** (rest = `SDL_JOYSTICK_AXIS_MIN`; SDL's virtual gamepad
  mapping rescales the raw −32768..32767 trigger axis to gamepad 0..32767, so raw 0 at rest would read as
  half-pressed). **Initialize the joystick subsystem before attaching:** `SDL_Init(SDL_INIT_VIDEO |
  SDL_INIT_JOYSTICK)` (or `SDL_INIT_GAMEPAD`) runs `SDL_InitJoysticks()`; `SDL_UpdateJoysticks()` returns
  immediately while the subsystem is uninitialized. Set all hints **before** `SDL_Init`; the bridge should
  expose a pre-init hint call (or the starter calls it before `SDL_Init`), then `SDL_AttachVirtualJoystick`,
  `SDL_OpenJoystick(id)` (descriptor optional `Update` callback or main-loop push + `SDL_UpdateJoysticks()`).
  Keep all SDL calls on the main thread. `SDL_OpenGamepad` works against the virtual pad via the built-in
  mapping and is what Taisei uses.
- **SDL3 Linux joystick driver cannot be compiled out or disabled by a plain hint:** `SDL_JOYSTICK_LINUX` is
  compiled in and `SDL_INIT_JOYSTICK/GAMEPAD` runs its detection, which scans `/dev/input/event*` and opens them
  `O_RDONLY` (allowed by the Landlock allowlist). `SDL_HINT_JOYSTICK_BLACKLIST_DEVICES` only matches USB VID/PID
  pairs. The usable mechanism is **`SDL_HINT_JOYSTICK_LINUX_CLASSIC=1`** set before `SDL_Init`: the driver then
  scans only `/dev/input/js*`, and PlayOS kernels have `# CONFIG_INPUT_JOYDEV is not set` (Ally and QEMU configs;
  verified in the built Ally `.config`, no joydev module), so no physical joystick enumerates and no
  `/dev/input/event*` is opened. Also set `SDL_HINT_JOYSTICK_HIDAPI=0` and `SDL_HINT_HIDAPI_UDEV=0`
  (`SDL_LIBUDEV=OFF` build). Landlock's `/dev/input` rule includes READ_DIR, so SDL's `opendir("/dev/input")`
  scan succeeds; with no `js*` nodes none are opened. strace is not installed on the dev image (and there is no
  `/proc/config.gz`); verify via SDL joystick enumeration (only the virtual pad appears; log name/count), the
  built kernel config and optionally a root-side `/proc/<game-pid>/fd` check (libplayos itself holds evdev fds;
  look for extra/duplicate event opens). Revisit if joydev is ever enabled.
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
  `SDL_HINT_HIDAPI_UDEV=0`. Landlock's `/dev/input` rule includes READ_DIR, so the scan succeeds; with no
  `js*` nodes nothing opens. strace is not installed on the dev image; verify via SDL joystick enumeration
  (only the virtual pad; log count/names), the built kernel config and optionally root-side
  `/proc/<game-pid>/fd` inspection (libplayos holds its own evdev fds).
- **Do not weaken the sandbox:** `/proc` stays denied. `SDL_GetBasePath()` reads `/proc/self/exe` (avoid it);
  `SDL_GetPrefPath()` uses only `XDG_DATA_HOME` (fallback `HOME/.local/share`, mkdirs
  `<XDG_DATA_HOME>/<org>/<app>`) and does not touch `/proc`. `XDG_CONFIG_HOME`/`XDG_CACHE_HOME` are for the
  game/other libraries; set `XDG_DATA_HOME` and `HOME` explicitly. Any library touching `/dev/null` may fail
  (the `/dev` rule is enum-only); test and report — patch the game/bridge, not the allowlist.
- **ALSA under SIGSTOP:** init SIGSTOPs a non-cooperative background game ~500 ms after `BACKGROUND`; pause the
  SDL audio stream on `BACKGROUND`/`SUSPEND` and re-open/restart on `FOREGROUND`/`RESUME` so resume doesn't
  underrun or hold the device.
- **Exit path:** `TERMINATE` gives 2 s; ensure the game loop breaks, audio/stream is closed, and the process
  exits without waiting on blocked audio threads. The wrapper must `exec` the game (single PID for init signals
  and exit status); don't spawn a child and wait.
- **First frame / startup:** the compositor has no game-start timeout, but the shell shows a waiting state until
  `GameSurfaceReady`; create the window/fullscreen early and commit a first frame promptly. Record
  boot-to-first-frame; don't hide it behind slow asset loading in the starter.
- **`SDL_HINT_VIDEO_DRIVER`/Wayland:** SDL3 built without X11/KMSDRM; set `SDL_HINT_VIDEO_DRIVER` to `"wayland"`
  (hint exists in SDL3 3.4.20; env equivalent `SDL_VIDEO_DRIVER=wayland`) and `SDL_HINT_AUDIO_DRIVER` to
  `"alsa"` before `SDL_Init`, and check `SDL_GetCurrentVideoDriver()` is `"wayland"` (and
  `SDL_GetCurrentAudioDriver()` is `"alsa"`). SDL's Wayland driver wants `libxkbcommon` (image has it) and a
  valid `XDG_RUNTIME_DIR=/run/playos` (init sets it). Use `SDL_HINT_APP_ID` for the app id. For GL, set
  `SDL_GL_*` attributes explicitly before creating the window/context (desktop GL 3.3 core or GLES3) and record
  which context was created. `SDL_HINT_VIDEO_WAYLAND_ALLOW_LIBDECOR` exists but is a no-op in the PlayOS build
  (`SDL_WAYLAND_HAVE_WAYLAND_LIBDECOR=0`, no libdecor compiled); setting it to `"0"` is harmless.
- **Host has no SDL3 dev package:** `/usr/include/SDL3` and a host `libSDL3` are absent; host tests cannot link
  real SDL3. Keep pure logic (button/axis mapping, sequential virtual-pad index mapping, lifecycle state machine,
  env/XDG setup) in functions testable with host gcc and no SDL/libplayos link (stub inputs), and verify the
  SDL/libplayos wiring through the SDK device build + emulator/Ally. Don't add a host SDL3 dependency.
- **Reserved buttons:** SYSTEM/QUICK_MENU are consumed by the compositor/overlay; the bridge must never map them
  (omit `GUIDE`/reserved bits from the virtual descriptor and never feed a reserved PlayOS button). With devd
  input injection, confirm the overlay appears and the app sees no mapped button.
- **Emulator is headless/no-devd/software-GL:** there is no devd, SSH, screenshot tool or ALSA device in the
  emulator image; validate with `scripts/emulator-run.sh` (headless default; `--display sdl` optional;
  `--gamepad /dev/input/eventN` only if a host evdev is available; `--keep` prints `==> Kept: $WORK` with
  `serial.log`, `compositor-stderr.log(.txt)` and `playos-data.img`; `emulator-run.sh` itself extracts only
  `/log/compositor-stderr.log`, so read the game log with `cp --reflink=auto $WORK/playos-data.img
  /tmp/data.img && e2fsck -fy /tmp/data.img && debugfs -R "cat /log/game-<id>-stderr.log" /tmp/data.img |
  tr -d '\0'`). Frame rate is software-GL slow — record functionality, not performance. Screenshots/OCR,
  lifecycle/profile checks and virtual-gamepad injection are Ally-only (devd).
- **devd virtual pad timing:** `playos-dev input` uses uinput and is serialized; it is functional evidence
  (event/state/log/screenshot), not interactive feel/FPS. Use `shot` (not `screenshot`), `logs game:<id>`,
  `games list|launch|terminate`, `status` (includes active `profile.id`), `input` codes
  `SOUTH/EAST/NORTH/WEST/TL/TR/TL2/TR2/SELECT/START/MODE/THUMBL/THUMBR/DPAD_*`, axes `LEFT_X/LEFT_Y/RIGHT_X/
  RIGHT_Y` (−32768..32767), triggers 0..255, keys `A..Z`/`ENTER`/`ESC`/`SPACE`/`UP/DOWN/LEFT/RIGHT`; `seq
  <file>`; `perf`/`bench`/`profile` are performance profiling (not local user profiles). The host CLI is
  `playos-tools/tools/playos-dev/playos_dev.py` (no `playos-dev` on PATH here):
  `python3 playos-tools/tools/playos-dev/playos_dev.py --host <ally-ip> <cmd>` (registry `targets.json`:
  `192.168.0.115`). **There is no `playos-dev` game-install or local-profile-switch command:** deploy the game
  directory with the `rogallydeveloper` SSH-tar recipe (tar → `/data/games/<id>.new` → atomic swap keeping
  `.old` → `chmod -R a+rX`); switch local profiles via the shell Users screen (or a trusted `SetActiveProfile`
  on `/run/playos/control.sock`).
- **SDK generated dirs and bridge build order:** running `export-sdk.sh` wipes `sdk/frameworks`; keep bridge
  source committed under `sdk/frameworks-src/playos-sdl/` (header `include/playos_sdl/playos_sdl.h`, tests) and
  have the export build `libplayos_sdl.a` + header + `playos-sdl.pc` into `sdk/frameworks/sdl3/`. The S105 SDL
  framework block runs before the toolchain copy in `export-sdk.sh`; build the bridge **after** the toolchain
  copy (`cp -a "$TOOLCHAIN_SRC/bin/$PREFIX"-* …` near the end) using
  `$SDK/toolchain/bin/x86_64-buildroot-linux-musl-gcc -fPIC -std=c99 -I$SDK/include
  -I$SDK/frameworks/sdl3/include` (the wrapper carries the sysroot; no sysroot flag needed) and
  `$SDK/toolchain/bin/x86_64-buildroot-linux-musl-ar rcs`. Emit `playos-sdl.pc` (prefix `${pcfiledir}/..`,
  `Requires: sdl3 playos`, `Libs: -L${libdir} -lplayos_sdl`; verified `pkg-config --libs` order:
  `-lplayos_sdl -lSDL3 -lplayos`) and assert isolated resolution (`PKG_CONFIG_LIBDIR=$SDK/pkgconfig
  PKG_CONFIG_PATH=$SDK/frameworks/sdl3/pkgconfig PKG_CONFIG_SYSROOT_DIR=`). Export only the static archive
  (no `.so`); `libplayos_sdl` will not appear in NEEDED — check `playos_sdl_*` symbols in the game binary.
  Don't track generated outputs.
- **Starter staging/id:** `emulator-run.sh` and deploy paths use `manifest.json`'s `id` as the `/data/games/<id>`
  directory name; the S105 starter manifest id is `com.example.template-sdl3-game` (graphics `gl33`) and the
  staged directory must match it exactly — `validate-templates.sh` checks that id/graphics plus
  `meson.build`/`src/main.c`/`README.md`/icon and the manifest keys. Keep the id unchanged in S106.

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
gamepad via SDL_INIT_INTERFACE/type GAMEPAD/sequential indices; triggers 0..1 -> -32768..32767,
sticks -1..1 -> -32768..32767; hints before SDL_Init incl. SDL_HINT_JOYSTICK_LINUX_CLASSIC=1;
SDL_Init must include SDL_INIT_JOYSTICK/GAMEPAD; lifecycle events/SIGTERM; Wayland/fullscreen/
app-id/ALSA/storage hints) exported as static libplayos_sdl.a + header + playos-sdl.pc
(Requires sdl3 playos; libs order -lplayos_sdl -lSDL3 -lplayos; not a NEEDED entry); starter
template uses it and builds via the SDK; pure-logic host tests (no host SDL3); emulator
validation with scripts/emulator-run.sh + kept debugfs logs (no devd on emulator) and Ally
validation via the SSH-tar deploy recipe + playos-dev (shot/logs/input/games/status) under the
init sandbox; docs + memorymap updates. No image/Buildroot change; no Landlock/seccomp
allowlist edits.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
confirm the SDK libSDL3.so.0 exports SDL_AttachVirtualJoystick (S104 SDL_JOYSTICK_VIRTUAL 1), the Ally
dev image is active slot b (bundle 0.3.30), and no /dev/input/js* nodes exist (built kernel
CONFIG_INPUT_JOYDEV unset; Ally kernel config verified). Remember the host CLI is
python3 playos-tools/tools/playos-dev/playos_dev.py (not on PATH), strace is absent on the dev image,
and deploy games with the rogallydeveloper SSH-tar recipe. Then implement S106-T1..T5. Commit per task.
```

---

## Decisions locked

1. **`playos_sdl` is optional framework glue, not public ABI:** C99 static library + header, exported under
   `sdk/frameworks/sdl3` as `lib/libplayos_sdl.a`, `include/playos_sdl/playos_sdl.h`,
   `pkgconfig/playos-sdl.pc` (`prefix=${pcfiledir}/..`, `Requires: sdl3 playos`, `Libs: -L${libdir}
   -lplayos_sdl`; verified `pkg-config --libs` order `-lplayos_sdl -lSDL3 -lplayos`); built with `-fPIC
   -std=c99` by `export-sdk.sh` from committed source `sdk/frameworks-src/playos-sdl/` after the SDK toolchain
   and SDL framework exist (the toolchain copy runs after the S105 SDL framework block; build after it). Because
   it is static it is not a NEEDED entry — assert `playos_sdl_*` symbols in the game binary instead. It does
   not change `libplayos` or `PLAYOS_API_VERSION`; games may ignore it and implement the contract directly.
2. **Input path:** the bridge polls `playos_input_controller_connected()`/`playos_input_get_controller_state()`
   and drives an SDL virtual joystick: descriptor via `SDL_INIT_INTERFACE(&desc)`, `type =
   SDL_JOYSTICK_TYPE_GAMEPAD`, button/axis masks covering the PlayOS buttons/axes (GUIDE/reserved omitted),
   `SDL_AttachVirtualJoystick` → `SDL_OpenJoystick` handle → `SDL_SetJoystickVirtualButton/Axis` with the
   sequential indices SDL's built-in virtual gamepad mapping assigns (fixed order listed in the handover);
   sticks −1..1 → −32768..32767, triggers 0..1 → **−32768..32767** (rest = `SDL_JOYSTICK_AXIS_MIN`, matching
   SDL's raw trigger axis; the gamepad mapping scales it to 0..32767); main-thread updates (`Update` callback
   or push + `SDL_UpdateJoysticks()`). Hints are set **before `SDL_Init`**: `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1`,
   `SDL_HINT_JOYSTICK_HIDAPI=0`, `SDL_HINT_HIDAPI_UDEV=0`, `SDL_HINT_VIDEO_DRIVER=wayland`,
   `SDL_HINT_AUDIO_DRIVER=alsa`, `SDL_HINT_APP_ID`; the app then calls `SDL_Init` with **`SDL_INIT_JOYSTICK`
   (or `SDL_INIT_GAMEPAD`)** plus video/audio (without it `SDL_UpdateJoysticks()` is a no-op and the virtual
   pad never feeds gamepad events). SDL's Linux driver scans only `/dev/input/js*` (none on PlayOS;
   `CONFIG_INPUT_JOYDEV` unset) and never opens `/dev/input/event*`; SDL mapping/rebinding remains authoritative.
3. **Lifecycle path:** the bridge polls `playos_lifecycle_poll(&event)` (enum
   `PLAYOS_LIFECYCLE_FOREGROUND/BACKGROUND/SUSPEND/RESUME/TERMINATE`, return 1/0/−1) and installs
   SIGTERM/SIGINT handlers (flag only in the handler); it surfaces events to the game (callback and/or
   SDL-visible state; TERMINATE → SDL quit/app exit path) with contract semantics: TERMINATE exit 0 ≤ 2 s,
   BACKGROUND/SUSPEND pause+mute, FOREGROUND/RESUME resume, missing fd = foreground-only no-op. The game owns
   the actual pause/mute/render decision.
4. **Video/audio defaults:** before `SDL_Init` the bridge sets `SDL_HINT_VIDEO_DRIVER=wayland`,
   `SDL_HINT_AUDIO_DRIVER=alsa`, `SDL_HINT_APP_ID`, `SDL_HINT_VIDEO_WAYLAND_ALLOW_LIBDECOR=0` (the hint is
   harmless; libdecor is not compiled in the S104 SDL); creates a fullscreen xdg_toplevel at start (no
   decorations), hides the cursor (`SDL_HideCursor()`), and documents explicit `SDL_GL_*` attributes for
   desktop GL 3.3 core or GLES3. No PlayOS trusted protocols, no compositor changes; first frame committed
   promptly per the game-window contract.
5. **Storage defaults:** before `SDL_Init`, prefer `playos_storage_get_saves_path()`/`playos_storage_get_cache_path()`
   (fallback `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`) and set `XDG_DATA_HOME` (used by `SDL_GetPrefPath()` to
   create `<XDG_DATA_HOME>/<org>/<app>`), `XDG_CONFIG_HOME`, `XDG_CACHE_HOME` (for the game/other libraries)
   and a `HOME` fallback so SDL pref paths are per-profile; `SDL_GetPrefPath` uses only XDG_DATA_HOME/HOME and
   does not touch `/proc`. Directories are created by init. Per-game envs (e.g. Taisei's `TAISEI_STORAGE_PATH`)
   remain the game wrapper's job in S107.
6. **Validation target:** the `templates/sdl3-game` starter is extended to use the bridge and serves as the
   validation game; no new sample repository change. Its manifest id `com.example.template-sdl3-game` must
   match the staged `/data/games/<id>` directory (emulator-run.sh derives the game id from the manifest;
   `validate-templates.sh` enforces id/graphics). Emulator validation uses `scripts/emulator-run.sh --game-dir …
   --game-id …` (headless default; no devd/SSH/screenshots in the emulator image); Ally validation uses the
   S104 dev image already applied (slot b, bundle 0.3.30). Deploy the game directory with the `rogallydeveloper`
   SSH-tar recipe (there is no `playos-dev` game-install command), then use `playos-dev games/shots/logs/input`;
   switch local profiles via the shell Users screen or trusted IPC (`SetActiveProfile`) — `playos-dev` has no
   profile-switch command. No image seeding and no image rebuild.
7. **Evidence:** Ally: `playos-dev status` (active `profile.id`), `shot --out …` (burst/region/diff), `logs
   game:<id>`, `input` (uinput gamepad; codes `SOUTH`…`MODE`/`DPAD_*`/`LEFT_X`…), `games list|launch|terminate`,
   `seq <file>`; `perf`/`bench`/`profile` are performance measurements, not profile switching. Emulator:
   `emulator-run.sh` output + `--keep` work dir (read compositor log; game log via debugfs
   `/log/game-<id>-stderr.log` on a copied/e2fsck'd data image — the script extracts only the compositor log),
   optional `--gamepad /dev/input/eventN` if a host evdev exists, `--display sdl` optional. Performance is
   sanity-only on emulator (software GL) and p50/p95 recorded on Ally; human feel parked.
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
| S106-T1 | Implement `playos_sdl` bridge library + header + pure-logic host tests (virtual-gamepad descriptor via `SDL_INIT_INTERFACE`/`GAMEPAD` type, sequential indices, `SDL_OpenJoystick` handle, `SDL_SetJoystickVirtual*`; triggers 0..1 → −32768..32767, sticks −1..1 → −32768..32767; pre-init hints incl. `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1`, `SDL_HINT_JOYSTICK_HIDAPI=0`, `SDL_HINT_HIDAPI_UDEV=0`, video/audio/app-id, XDG/storage env; document that the app must `SDL_Init` with `SDL_INIT_JOYSTICK`/`SDL_INIT_GAMEPAD`; lifecycle poll/SIGTERM state machine) and export (`lib/libplayos_sdl.a` static, header, `playos-sdl.pc` Requires sdl3 playos) built with `-fPIC` after the toolchain copy + SDL framework in `export-sdk.sh`; no `/usr` paths; idempotent | `playos-tools`, `playos-refdistro` | done |
| S106-T2 | Wire the bridge into `templates/sdl3-game` (pre-init hints, `SDL_Init(SDL_INIT_VIDEO | SDL_INIT_JOYSTICK)`, gamepad mapping incl. trigger range, lifecycle events/SIGTERM, storage/XDG, fullscreen + explicit GL attributes, manifest id `com.example.template-sdl3-game` matches staged dir); extend `validate-templates.sh`/`smoke.sh` to build/assert the bridged starter (musl ABI, `playos_sdl_*` symbols present, NEEDED `libSDL3.so.0`/`libplayos.so.0`, no libplayos_sdl NEEDED, no raylib/X11/Pulse/PipeWire/libudev) | `playos-tools` | done |
| S106-T3 | Emulator validation with `scripts/emulator-run.sh` (headless default, `--game-dir`/`--game-id`, `--keep`): verify init autostart/spawn, Wayland fullscreen + first frame, which GL/GLES context was created, lifecycle/clean exit and storage from serial + kept data disk (`debugfs` on an e2fsck'd copy for `/log/compositor-stderr.log` and `/log/game-<id>-stderr.log`; the script extracts only the compositor log); record that devd/screenshots/audible audio/strace are unavailable in the emulator image; `--gamepad` only if a host evdev exists | `playos-tools` | done |
| S106-T4 | Ally validation on the S104 dev image already applied (slot b, 0.3.30): deploy the bundle via the `rogallydeveloper` SSH-tar recipe (`/data/games/<id>.new` → atomic swap, `chmod -R a+rX`); use `python3 playos-tools/tools/playos-dev/playos_dev.py --host <ally-ip>` `status`, `logs game:<id>`, `input` (attach/buttons/axes incl. `MODE` reserved check), `shot --out …`, `games list|launch|terminate`; verify fullscreen 1080p, ALSA open, SDL joystick enumeration only virtual pad, virtual-pad input incl. triggers/d-pad/sticks, reserved SYSTEM/QUICK_MENU absent, lifecycle transitions/timing, per-profile storage across two profiles switched via shell Users/trusted IPC, no Landlock/seccomp denials, fps/startup sanity; no strace on image (use enumeration/logs/`/proc/<pid>/fd` as needed) | `playos-tools` | done |
| S106-T5 | Update SDK docs (`sdk.md`, `graphics.md` bridge API, SDL virtual-joystick/classic-driver/sandbox gotchas, pure-logic host test note) and memorymap gotchas/recipe/STATUS; record validation evidence and exact commands | `playos-tools`, `playos-memorymap` | done |
| S106-T6 | Close-out: Result, command/evidence log, pins, roadmap/SUMMARY/memorymap updates | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `export-sdk.sh` exports `sdk/frameworks/sdl3/lib/libplayos_sdl.a` (`-fPIC`, static; not in NEEDED),
   `.../include/playos_sdl/playos_sdl.h` and `playos-sdl.pc` (`prefix=${pcfiledir}/..`, `Requires: sdl3 playos`,
   `Libs: -lplayos_sdl`; `pkg-config --libs` yields `-lplayos_sdl -lSDL3 -lplayos`); isolated `pkg-config
   playos-sdl` resolves; pure-logic host tests pass; the bridged `sdl3-game` starter builds via the SDK to a musl
   `bin/game` with `playos_sdl_*` symbols present and only allowed NEEDED libraries (`libSDL3.so.0`,
   `libplayos.so.0`, libc; no libplayos_sdl NEEDED, no raylib/X11/PulseAudio/PipeWire/libudev);
   `validate-templates.sh`/`smoke.sh` cover the bridge/starter.
2. **Ally (S104 dev image already active, init sandbox):** the starter is deployed to `/data/games/<id>` with the
   SSH-tar recipe and launched via `playos-dev games launch`, presents a fullscreen 1080p Wayland surface
   (`GameSurfaceReady`/`GAME_FOREGROUND` in logs), audio output opens (ALSA), controller input (buttons, d-pad,
   sticks, triggers — triggers rest at 0 and press to 32767 via `SDL_Gamepad`) reaches the app via libplayos→SDL
   virtual gamepad and `SDL_Gamepad` (built-in mapping), reserved SYSTEM/QUICK_MENU are not delivered as game
   input, TERMINATE exits 0 within 2 s, BACKGROUND/SUSPEND pauses and mutes and FOREGROUND/RESUME continues,
   per-profile storage paths are used and differ across two local profiles (switch via shell Users screen or
   trusted `SetActiveProfile`; verify `playos-dev status` profile.id), and no Landlock/seccomp denial errors
   appear in logs.
3. **Emulator (`scripts/emulator-run.sh --keep`):** the bridged starter runs through `playos.autostart`, init
   spawns it under the sandbox and the compositor renders its surface (emulator-run PASSED); the kept work dir
   (`==> Kept: $WORK`) plus `debugfs` on a copied/e2fsck'd `playos-data.img` shows the chosen GL/GLES context,
   lifecycle/clean-exit behavior and per-profile storage in `/log/game-<id>-stderr.log`; note the script extracts
   only `/log/compositor-stderr.log`; devd/screenshots/audible audio/strace are explicitly not available there
   and the software-GL performance/input/audio limitations are recorded honestly (`--gamepad` only if a host
   evdev exists).
4. Negative/edge checks recorded: missing lifecycle fd behaves foreground-only; SDL joystick enumeration shows
   only the virtual pad (no physical evdev/hidraw joystick; SDL does not open `/dev/input/event*` and no
   `/run/udev`); no `/proc` reliance; `SDL_JOYSTICK_VIRTUAL 1` + `SDL_JOYSTICK_LINUX 1` + no `SDL_USE_LIBUDEV` and
   virtual-joystick symbols present; `SDL_Init` includes `SDL_INIT_JOYSTICK`/`GAMEPAD`; trigger rest/press ranges
   verified; wrapper `exec` PID semantics observed (for Taisei in S107). strace is not installed on the dev
   image — record the alternative evidence (joystick count/names/log, kernel config, optional root-side
   `/proc/<game-pid>/fd`).
5. Docs updated with bridge usage, virtual-joystick/classic-hint/sandbox gotchas, emulator vs Ally validation
   matrix; starter + smoke green; no image or Landlock/seccomp change in this sprint.
6. Result filled with commands, screenshots/log paths (Ally) and kept-run log paths (emulator), perf sanity
   numbers, pinned commits and parked items.

---

## Test Strategy

- **Host:** pure-logic unit tests compiled with host gcc and **no SDL3/libplayos link** (button/axis mapping
  incl. trigger −32768..32767, sequential virtual-pad index mapping, lifecycle state machine/SIGTERM flag,
  env/XDG path setup) using injected state; compile/link checks for the exported static `libplayos_sdl.a`
  (symbols, no libplayos_sdl NEEDED) / pc libs order; `smoke.sh`/`validate-templates.sh`.
- **SDK build:** device build of the bridged starter via Meson; musl ABI + NEEDED allowlist; symbol checks
  `SDL_AttachVirtualJoystick` (SDL3) and `playos_sdl_*` (static bridge) present; verify `SDL_Init` flags.
- **Emulator (layer 4):** `build-emulator.sh`/`emulator-run.sh` (headless default; `--keep`; optional
  `--display sdl`/`--gamepad`) verifies autostart, sandbox spawn, surface render; read guest logs from the kept
  work dir + kept data image via debugfs (`/log/compositor-stderr.log`, `/log/game-<id>-stderr.log`). Record
  software-GL/audio/input/strace limitations; no screenshots/devd claim.
- **On device (ROG Ally, layer 6):** S104 dev image (slot b, 0.3.30) + devd; deploy via the rogallydeveloper
  SSH-tar recipe, then `playos-dev` (`python3 playos-tools/tools/playos-dev/playos_dev.py --host <ally-ip>`)
  `shot`/`logs`/`input`/`games`/`status`, two local profiles (shell Users/trusted IPC switch), lifecycle timing
  and fps/startup sanity; no strace on the image (enumeration/logs/`/proc` evidence).
- **Not claimed:** human audio/visual feel; production image run; long soak; 3D game content; emulator
  screenshots/devd.

---

## Risks

| Risk | Mitigation |
|---|---|
| S104 SDL3 lacks `SDL_VIRTUAL_JOYSTICK` (build flag missing) | Verify at sprint start (`SDL_build_config.h`, `nm -D`); escalate to S104/rebuild the package; do not fork SDL locally |
| SDL's Linux joystick driver scans `/dev/input/event*` (reserved buttons/raw evdev leak) | Set `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1` (js* only; kernel has no JOYDEV), `SDL_HINT_JOYSTICK_HIDAPI=0`, `SDL_HINT_HIDAPI_UDEV=0`; verify via SDL joystick enumeration/logs, kernel config and optional root `/proc/<pid>/fd` (strace absent); if JOYDEV ever enabled revisit |
| Virtual joystick API misuse (desc version, ids vs joystick handle, sparse mask/sequential indices, axis ranges) | Use `SDL_INIT_INTERFACE`, `type = GAMEPAD`, `SDL_OpenJoystick` handle, masks/indices in SDL's fixed order; sticks −1..1 and triggers 0..1 both → −32768..32767 (rest `SDL_JOYSTICK_AXIS_MIN`; raw 0 = half-pressed gamepad trigger); test via starter and unit-test mapping |
| Virtual joystick never feeds events because SDL's joystick subsystem was not initialized | Call `SDL_Init(SDL_INIT_VIDEO | SDL_INIT_JOYSTICK)` (or `SDL_INIT_GAMEPAD`) after the bridge's pre-init hints; `SDL_UpdateJoysticks()` is a no-op while uninitialized; assert on device/emulator |
| No host SDL3 dev package makes naive unit tests unbuildable | Keep pure mapping/lifecycle/env logic in SDL-free functions with injected state; verify SDL wiring via SDK device build + emulator/Ally |
| Virtual-pad mapping/axis range mistakes (deadzone/drift/trigger mismatch) | Follow SDL 3.4 source order/ranges (triggers raw −32768..32767, gamepad 0..32767); test d-pad/stick/triggers with `playos-dev input` (`LEFT_X`, `LEFT_TRIGGER` 0..255); document deadzone/min-range handling; update gotchas |
| Input/SDL calls from non-main thread | Bridge poll is main-thread only in documented API; starter demonstrates; tests cover |
| Lifecycle exit hangs (>2 s) on audio/Wayland teardown | Early break, close audio/stream/signals, don't wait on blocked threads; measure and record exit time; patch starter/bridge |
| ALSA underrun/ownership after SIGSTOP | Pause/mute on BACKGROUND/SUSPEND; resume/reopen; sanity check with devd/lifecycle; human audio feel parked |
| `/proc` or `/dev/*` accesses denied under Landlock | Avoid via env/paths/hints (no `SDL_GetBasePath`; `SDL_GetPrefPath` uses XDG_DATA_HOME/HOME); Landlock `/dev/input` allows READ_DIR so the classic-joystick scan succeeds with no `js*` nodes; test under sandbox; patch locally or document as non-fatal; never edit allowlist |
| Emulator image has no devd/SSH/screenshots/ALSA | Use `emulator-run.sh` assertions + kept-run debugfs logs; record limitations; Ally is authoritative for input/audio/screenshots/lifecycle UX |
| S104 dev image not applied/online for Ally run | Apply via pre-approved `playos-dev update --from-squashfs`; track S104 Result image identity; if blocked, record emulator evidence and park Ally run explicitly |
| Static bridge lib PIC/link-order/export-order issues | Compile `-fPIC`; export after SDK toolchain/framework are present; `playos-sdl.pc` `Requires: sdl3 playos`; link order `playos_sdl SDL3 playos`; idempotency test |
| Generated export wipes bridge source/lib | Source under `sdk/frameworks-src/playos-sdl/`; export builds into `sdk/frameworks/sdl3`; idempotency test |
| Starter manifest id/dir mismatch breaks emulator/deploy | Keep `com.example.template-sdl3-game` (also enforced by `validate-templates.sh`) and stage `/data/games/com.example.template-sdl3-game`; deploy via the SSH-tar recipe |
| No `playos-dev` game deploy/profile switch; no strace on dev image | Use the rogallydeveloper SSH-tar recipe for `/data/games/<id>`; switch local profiles via shell Users screen/trusted `SetActiveProfile`; verify no SDL event-device scans via joystick enumeration/logs/kernel config/root `/proc/<pid>/fd` |

---

## Result

**Closed:** 2026-12-25 (S106-T1..T6) — implementation `playos-tools` `164cdfb`, `playos-refdistro` `2f8e499`
(plus S104 follow-up `d4bee26`); no image/Buildroot/Landlock change for S106 itself.

### Implementation

- **Bridge (`sdk/frameworks-src/playos-sdl/`):** C99 header `include/playos_sdl/playos_sdl.h` and implementation
  (`src/playos_sdl.c`, SDL-free `src/playos_sdl_logic.c`). API: `playos_sdl_preinit(app_id)` (before `SDL_Init`:
  Wayland/ALSA/app-id hints, `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1`, HIDAPI/HIDAPI_UDEV off,
  `SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS=1`, XDG/HOME from the per-profile paths, creates
  `<XDG_CONFIG_HOME>/xkb`), `playos_sdl_init` (attaches the 14-button/6-axis `SDL_JOYSTICK_TYPE_GAMEPAD`
  virtual pad, omits GUIDE/reserved, installs SIGTERM/SIGINT), `playos_sdl_update` (polls lifecycle, pushes
  libplayos state, updates SDL joysticks), `playos_sdl_lifecycle_poll`, `playos_sdl_terminate_requested`,
  `playos_sdl_is_backgrounded`, `playos_sdl_set_lifecycle_callback`, `playos_sdl_app_id`, `playos_sdl_shutdown`.
  Sticks −1..1 and triggers 0..1 both map to −32768..32767 (rest `SDL_JOYSTICK_AXIS_MIN`; gamepad triggers report
  0..32767); sequential indices derived from SDL's fixed virtual-mapping order; `SDL_EVENT_QUIT` pushed on
  TERMINATE; missing lifecycle fd is a no-op.
- **Host tests:** `sdk/scripts/test-playos-sdl.sh` + `tests/test_playos_sdl.c` compile the pure logic with host
  `cc -std=c99 -Wall -Wextra -Werror` and no SDL3/libplayos link (axis/trigger ranges, sequential index with
  GUIDE skipped, lifecycle state machine, XDG path planning).
- **Export (`export-sdk.sh`):** builds the static `libplayos_sdl.a` (deterministic `ar rcsD`) with the SDK musl
  compiler after the toolchain copy + SDL framework (`-fPIC -std=c99 -Wall -Wextra -Werror`), installs
  `include/playos_sdl/playos_sdl.h`, writes `pkgconfig/playos-sdl.pc` (`prefix=${pcfiledir}/..`,
  `Requires: sdl3 playos`, `Libs: -lplayos_sdl`), asserts isolated resolution, no `/usr`/build paths, and
  `-lplayos_sdl -lSDL3 -lplayos` ordering; no `.so`.
- **Starter (`templates/sdl3-game/`):** preinit before `SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMEPAD)`,
  `playos_sdl_init/update/shutdown`, lifecycle callback (audio pause/resume, quit), ALSA 48 kHz stream opened
  (paused on BACKGROUND/SUSPEND, resumed on FOREGROUND/RESUME), real SDL GL 3.3 core context via
  `SDL_GL_CreateContext` (no GL renderer window recreation), `SDL_Gamepad` open/event logging, A toggles accent,
  B/TERMINATE/SIGTERM exit. Manifest keeps `com.example.template-sdl3-game`, `graphics: gl33`.
- **Validation:** `validate-templates.sh` asserts bridge symbols (`playos_sdl_init/update` in the binary, no
  `libplayos_sdl` NEEDED), `playos_sdl_preinit` and `SDL_INIT_GAMEPAD` in the starter; `smoke.sh` runs the host
  tests and checks `playos-sdl.pc`, static archive/header, no `.so`, libs order.
- **Docs:** `docs/sdk.md` (PlayOS-SDL3 bridge API/contract, XKB dir, hints, trigger range, SDL_INIT_GAMEPAD,
  GL-context caveat), `docs/graphics.md` (SDL3 porting notes/starter row), template README; memorymap G-049,
  Recipe 20, module/STATUS updates. `sdk/meson/playos-cross.ini.in` switched `pkgconfig` → `pkg-config` key
  (Meson deprecation warning).

### Evidence

- **Host/SDK:** `sdk/scripts/test-playos-sdl.sh`: `playos_sdl tests: ok`; `smoke.sh`: rc=0 (`playos_sdl tests` +
  SDL pc/compile smoke + 8 templates); `validate-templates.sh`: rc=0 (all 8 variants incl. `sdl3-game device
  (Meson)`); starter NEEDED `libSDL3.so.0`, `libplayos.so.0`, `libc.so`, no `libplayos_sdl` NEEDED; export run
  twice produces an identical `frameworks/sdl3` tree (snapshot `fb5f7bb3…`; `libplayos_sdl.a`
  `a483224f…`, `playos-sdl.pc` `cdee40d4…`; 19,498 B archive).
- **Emulator (final starter/bridge; kept `/tmp/playos-emulator.XnExHe`):** `build-emulator.sh ... --keep
  --timeout 90` → `emulator run PASSED` (`init honoured playos.autostart`, `device artifact passed
  manifest/exec/sandbox checks`, `compositor rendered the game (2 commits/s)`); kept game log shows
  `preinit app_id=com.example.template-sdl3-game`, `virtual gamepad attached id=3 buttons=14 axes=6 SDL
  joysticks=1`, `drivers video=wayland audio=alsa`, `window 1920x1080 gl=3.3 version=3.3 (Core Profile) Mesa
  26.3.2 renderer=softpipe`, `joystick id=3 name=PlayOS Virtual Gamepad virtual=1 gamepad=1`, `virtual gamepad
  opened via SDL_OpenGamepad`, `lifecycle event: FOREGROUND`; audio stream open fails there as expected (no ALSA
  device) and the emulator image has no devd/SSH/screenshots/strace; `emulator-run.sh` extracts the compositor
  log only, the game log was read via `debugfs -R "cat /log/game-...-stderr.log"` on an `e2fsck`'d copy.
- **Ally (S104 dev image, slot b, bundle 0.3.30; deployed via the rogallydeveloper SSH-tar recipe):** game listed
  by the shell; launch log: `[sdl] preinit ... xdg_data=/data/profiles/default/saves/com.example.template-sdl3-game`,
  controller (`PlayOS Virtual Gamepad` when physical unbound; physical X-Box 360 pad otherwise), `[sdl] virtual
  gamepad attached id=3 buttons=14 axes=6 SDL joysticks=1`, `[audio] stream open (48000 Hz, 2 ch, S16)`,
  `[boot] drivers video=wayland audio=alsa`, `[boot] window 1920x1080 gl=3.3 version=4.6 (Core Profile) Mesa
  26.3.2 renderer=AMD Radeon Graphics (radeonsi, phoenix, ACO, DRM 3.65, 7.4.0)`, `[input] joystick id=3
  name=PlayOS Virtual Gamepad virtual=1 gamepad=1`, `virtual gamepad opened via SDL_OpenGamepad`, `[lifecycle]
  event: FOREGROUND`; compositor `foreground GAME_STARTING -> GAME_FOREGROUND` and `fps ... game=120
  (commits/s)` (PERF: fps_avg 119.78, p50 8 ms, p95 9 ms).
- **Ally input (custom exact-layout uinput pad, physical controller temporarily unbound; libplayos → bridge →
  SDL_Gamepad):** `gamepad button=0 down/up` (SOUTH; A toggled the accent — screenshot sha changed
  `2e0d4a3d…` → `e6897af8…`), `gamepad button=11 down/up` (DPAD_UP via `ABS_HAT0Y`), `gamepad axis=0
  value=32767/0` (LEFT_X), `gamepad axis=4 value=32767/0` (LEFT_TRIGGER), `gamepad axis=5 value=32767/0`
  (RIGHT_TRIGGER), `gamepad button=1 down` (EAST) → clean exit after 1042 frames (init `exited: code=0
  signal=0`).
- **Reserved/lifecycle/terminate:** injecting `BTN_MODE` on the clean uinput pad produced no bridge `buttons=`
  change and no SDL gamepad event (SYSTEM stripped; bridge omits GUIDE). Injecting `KEY_PROG1` from a uinput
  keyboard toggled the overlay: compositor `reserved button 0x94 action=1` → `GAME_FOREGROUND ->
  PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND`, game `[lifecycle] event: BACKGROUND`; second press → back to
  `GAME_FOREGROUND`, game `event: FOREGROUND`; overlay screenshot sha `33e33239…`. `playos-dev games terminate`
  → game `TERMINATE` then exit in ~150 ms, init `exited: code=0 signal=0`; manual run with SIGTERM (timeout)
  handled by the bridge → `TERMINATE` + clean exit.
- **Per-profile storage:** switching with trusted `SetActiveProfile` (`rc=0`, `ActiveProfileChanged`) to `u5`
  and back to `default` created `/data/profiles/u5/{saves,cache}/com.example.template-sdl3-game` and
  `/data/profiles/default/...`, each with `<save>/xkb`; game ran and exited code 0 under both (profile
  `active profile: u5` / `default` in init log).
- **No SDL event-device scan:** SDL joystick enumeration is only `id=3 PlayOS Virtual Gamepad virtual=1
  gamepad=1` (`SDL joysticks=1`); build config has `SDL_JOYSTICK_LINUX 1`, `SDL_JOYSTICK_VIRTUAL 1`, no
  `SDL_USE_LIBUDEV`; Ally/emulator built kernels have `CONFIG_INPUT_JOYDEV` unset and no `/dev/input/js*`;
  `strace` is not installed on the dev image (kernel config + enumeration + `SDL_HINT_JOYSTICK_LINUX_CLASSIC=1`
  used instead); no `/proc` reliance in the bridge; `/usr/share/libdrm/amdgpu.ids: Permission denied` is
  non-fatal.
- **S104 follow-up:** emulator/QEMU/Intel `mesa3d` clean (`mesa3d-dirclean`) rebuilt with `glvnd=enabled`/
  `glx=dri`, restoring EGL (`libEGL_mesa`/`libGLX_mesa`/`50_mesa.json`); image checks pass on all five and
  `qemu-boot-check.sh` passes; updated sizes: Intel squashfs 79,134,720, QEMU cpio 96,777,216, emulator cpio
  86,151,168.

### Parked / known gaps

- **SUSPEND/RESUME** system suspend path not exercised on hardware (the callback/state machine handles
  SUSPEND/RESUME and is covered by pure-logic tests); BACKGROUND/FOREGROUND was exercised via the overlay.
- **Human checks:** audio/video feel, input latency, gameplay session (S108); production image run; long soak.
- **`playos-dev input` gamepad DB-index quirk:** devd's uinput registers `BTN_TL2`/`BTN_TR2`, shifting SDL's
  DB button indices so `MODE` becomes `R3`; reserved/DPAD tests used a clean Xbox-layout uinput device. Fixing
  devd's uinput layout is a dev-tooling follow-up (image change), documented in G-049.
- `/usr/share/libdrm/amdgpu.ids` Landlock denial is non-fatal and stays out of the allowlist.
- Emulator has no devd/SSH/screenshots/ALSA/strace; its runtime evidence is the kept serial/compositor/game
  logs (software GL, 2 commits/s). SDL keyboard text input is not exercised (no keyboard focus by design).
- Starter debug logs include `[sdl] input ...` state changes at DEBUG (useful evidence; no UI impact).
