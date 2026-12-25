# Sprint 108 — Taisei PlayOS Integration, Verification and SDL Porting Playbook

**Goal:** Complete the Taisei PlayOS integration — controller-only input through libplayos, lifecycle
(background/suspend/resume/terminate), fullscreen/first-frame, ALSA audio, per-profile storage and sandbox-clean
operation — verify it end to end on the Ally and emulator, and write the reusable SDL3 porting playbook with
evidence into the SDK docs and memory map.

**Primary outcome:** on the S104+Ally dev image, Taisei launches from the shell and is playable with a
PlayOS controller mapping (menus and gameplay; reserved buttons never reach the app), pauses/mutes on
background/suspend and resumes, exits cleanly ≤ 2 s on TERMINATE, keeps settings/replays/screenshots/logs
per profile under `PLAYOS_SAVE_PATH` and cache under `PLAYOS_CACHE_PATH`, produces no Landlock/seccomp denial
errors, and has recorded performance (fps, boot-to-first-frame) and persistence; `playos-tools/docs/` carries a
generic SDL3 porting playbook using Taisei as the worked example; emulator/QEMU smoke result is recorded.

**Status:** ✅ Done (2026-12-25) — implemented in `playos-tools` `4d6c49b`; Lane O (S104–S108) complete.

**Sequencing:** Phase 2 of Lane O (porting work + SDK integration), second and final sprint; requires
[S107](Sprint-107.md) (bundle) and [S106](Sprint-106.md) (bridge); completes Phase 2 (S104–S106 = Phase 1
framework; S107–S108 = Phase 2 port + SDK integration). Touches `playos-tools` (`ports/taisei/patches`,
`build.sh`, docs) and close-out `playos-spec` + `playos-memorymap`; no image/Buildroot/`versions.lock` change;
no sandbox allowlist change. Independent of Lanes B/C/D/M/N and of S97–S100; runtime verification needs the
S104 dev image.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-tools playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-tools/AGENTS.md`, `playos-tools/docs/{sdk,graphics}.md`,
`playos-tools/ports/taisei/` (S107 recipe), `playos-tools/sdk/frameworks-src/playos-sdl/` (S106 bridge),
`playos-spec/src/game-window-contract.md`, `playos-spec/src/security-model.md`,
`playos-platform-api/include/playos/{playos_input,playos_lifecycle,playos_storage}.h`,
[`Sprint-106.md`](Sprint-106.md), [`Sprint-107.md`](Sprint-107.md), [`Sprint-105.md`](Sprint-105.md),
[`Sprint-104.md`](Sprint-104.md), [ADR-0013](../adr/ADR-0013-input-delivery.md),
[ADR-0020](../adr/ADR-0020-renderer-agnostic-sdk.md), [ADR-0024](../adr/ADR-0024-sdl3-framework.md), and
`playos-memorymap/STATUS.md` + `RECIPES/` for devd/`playos-dev` deploy/log/screenshot/input/perf usage.

### State of the world (condensed — still authoritative)

- **S104–S106 (Phase 1, done before this sprint):** images (incl. Ally dev image identity recorded in S104
  Result) carry shared PlayOS-configured SDL3 3.4.20 + FreeType/libpng/libwebp/zstd/opus/opusfile/libunibreak
  (Wayland + EGL desktop GL/GLES + ALSA; SDL's X11/GLX/KMSDRM video drivers and PulseAudio/PipeWire/DBus/
  libdecor/libudev disabled, HIDAPI joystick drivers/libusb off; `SDL_VIRTUAL_JOYSTICK=ON` / config
  `SDL_JOYSTICK_VIRTUAL 1`, Vulkan off). SDK has `sdk/frameworks/sdl3` +
  Meson cross support +
  `libplayos_sdl.a`/`playos_sdl` header/`playos-sdl.pc`; the `templates/sdl3-game` starter demonstrates the
  bridge in the sandbox (input, lifecycle, fullscreen, storage) on Ally + emulator.
- **S107 (done before this sprint):** `playos-tools/ports/taisei/` pins upstream Taisei 1.4.x, patches, builds
  via SDK (`gl33` only, relocatable+package_data), and produces `org.taisei-project.taisei/` with manifest,
  static-musl `bin/game` wrapper (`TAISEI_STORAGE_PATH=$PLAYOS_SAVE_PATH`,
  `TAISEI_CACHE_PATH=$PLAYOS_CACHE_PATH`, `TAISEI_RES_PATH`, `TAISEI_RENDERER=gl33`, `exec`s the binary), icon
  and assets. The bundle is installed at `/data/games/org.taisei-project.taisei/` on the S104 Ally dev image and
  reaches the title/menu first frame at 1080p.
- **Game contract:** init launches `/data/games/<id>/<executable>` with no args, cwd = game dir, as uid/gid
  1001 with `PR_SET_NO_NEW_PRIVS` + Landlock + seccomp. Lifecycle env `PLAYOS_LIFECYCLE_FD` events:
  `FOREGROUND`, `BACKGROUND` (init SIGSTOP after ~500 ms), `RESUME`, `SUSPEND` (quiesce ≤500 ms), `TERMINATE`
  (exit 0 ≤2 s; init also sends SIGTERM). Storage env `PLAYOS_SAVE_PATH` / `PLAYOS_CACHE_PATH` per profile;
  `PLAYOS_INSTALL_PATH` game dir (RO to game). Input via `playos_input_controller_connected()` /
  `playos_input_get_controller_state()`; reserved SYSTEM/QUICK_MENU/POWER never delivered; never open raw evdev.
  Wayland: `WAYLAND_DISPLAY=playos-0`, `XDG_RUNTIME_DIR=/run/playos`, xdg_toplevel fullscreen only, no trusted
  protocols, first committed buffer = `GameSurfaceReady`. Audio: ALSA only, foreground game sole PCM owner.
- **Landlock/seccomp:** allowlist as in S106 handover; `/proc` and `/run/udev` denied; `/dev` is enum-only (test
  `/dev/null`); `/usr/share/fonts` not allowed (Taisei bundles fonts in resources); `/usr/share/{glvnd,vulkan/
  icd.d,alsa}` RO; `/dev/input` RO (but no raw usage expected); no allowlist change allowed.
- **Taisei internals relevant here:** `src/gamepad.c` uses `SDL_Gamepad` + `gamepad_game_key_pressed` (menus in
  `src/menu/mainmenu.c`/`options.c` use gamepad mappings; controller rebinding lives in options); game loop in
  `src/main.c`/`src/eventloop/`; `src/menu/gfx/menu.cpp` (F1 menu) always available; settings/replays/screenshots/
  logs under `TAISEI_STORAGE_PATH`; envs `TAISEI_RENDERER`, `TAISEI_NOASYNC`, `TAISEI_NOPRELOAD` etc.; SDL3
  initialization in `src/gfx` / `video`; audio via SDL3 (`src/audio/sdl/audio_sdl.c`); `src/platform/syspath*.c`;
  `src/runtime`? (upstream 1.4 layout — read the actual source in the cache dir before patching).
- **Dev tooling:** devd/`playos-dev` CLI/MCP on dev images — `games` list/launch, logs, screenshots (burst/region
  /OCR), virtual gamepad/keyboard input injection (uinput), perf, suites, baselines; `playos-devd` doctor/status.
  Current Ally image: check `playos-memorymap/STATUS.md` (dev-v0.3.x) and S104 Result for the SDL3-enabled dev
  image identity; if the Ally is on an older image the game cannot start (no libSDL3 in rootfs) — install the
  S104 dev image first.
- **QEMU/emulator:** `scripts/emulator-run.sh --game-dir DIR --game-id ID` runs the device build in the emulator
  image (S104, software GL); `make emulator-build`/`emulator-run`; QEMU boot check `scripts/qemu-boot-check.sh`.

### Gotchas that will cost hours

- **Verify S104's `SDL_VIRTUAL_JOYSTICK=ON` (config `SDL_JOYSTICK_VIRTUAL 1`) and S106's bridge behavior first.** If virtual joystick is missing or
  the bridge API is wrong for Taisei's event loop, fix/adapt it in `sdk/frameworks-src/playos-sdl/` (small,
  documented, non-ABI) or patch Taisei's `src/gamepad.c`/input path in `ports/taisei/patches/`.
- **Controller-only menus:** upstream Taisei menus use gamepad keys but some screens/options (keyboard binding
  entry, file paths, controller selection) may expect keyboard/mouse. Patch menu navigation for PlayOS mapping;
  keyboard remains optional. Reset/confirm/cancel must be reachable with pad only.
- **Reserved buttons:** SYSTEM/QUICK_MENU are consumed by the compositor/overlay and never delivered by libplayos;
  the bridge must not map them. With devd injection, verify overlay activation does not generate game input and
  the app does not read raw `/dev/input`.
- **No raw evdev/udev:** SDL3 built `LIBUDEV=OFF`, no X11; verify via `strace` (or LD_PRELOAD/open audit) that
  the game opens no `/dev/input/event*` or `/run/udev` path and no `/proc/self/exe` (wrapper sets
  `TAISEI_RES_PATH`; check `SDL_GetBasePath` failure is handled); avoid `/dev/null` if denied by Landlock —
  document/patch locally, never add allowlist entries.
- **Lifecycle timing/ordering:** init sends `FOREGROUND` at spawn and again on `GAME_FOREGROUND`; `BACKGROUND`
  comes before the SIGSTOP (500 ms) — pause the game loop + pause/mute SDL audio promptly; `TERMINATE` plus
  SIGTERM must break the loop, save/close storage, stop audio and exit 0 within 2 s. Don't block on an audio
  thread, SDL shutdown or a modal dialog on exit.
- **SIGSTOP/resume and ALSA:** after resume from SIGSTOP, reopen/restart or resume the SDL audio stream cleanly
  (rebuild/re-open if needed); verify no underrun loop or stuck device; human audible check is parked.
- **Window/first frame:** fullscreen xdg_toplevel at start; SDL3 Wayland configure resize handled; no
  decorations/cursor; first non-null buffer marks `GameSurfaceReady`; compositor switches to `GAME_FOREGROUND`.
  Startup preload/shaders can add latency — measure and tune (`TAISEI_NOPRELOAD`, `TAISEI_PRELOAD_SHADERS` etc.).
- **Per-profile storage:** `PLAYOS_SAVE_PATH` is per `PLAYOS_PROFILE_ID`; verify two profiles have distinct
  settings/replays/screenshots and both survive restart; `PLAYOS_CACHE_PATH` for cache; no writes into the game
  dir/global `/data`; replays/screenshots/log paths under `TAISEI_STORAGE_PATH`; log file location documented.
- **Wrapper `exec` semantics:** signals/lifecycle/exit code/pid must reach the Taisei process (wrapper execs;
  one PID). Exit code 0 on TERMINATE; non-zero/signal treated as crash by the shell.
- **Dev image availability:** runtime checks need the S104 dev image (SDL3 libs). If the Ally is offline/on the
  old image, use the emulator path for functional checks and park Ally runtime with a clear blocker; do not
  rebuild the image in this sprint.
- **devd injection limitations:** injected input is serialized/stepped; screenshots + state/log assertions are
  the evidence; fps measured under injection is not a feel benchmark. Use OCR/screenshot crops to verify menu
  state/selection; park human feel/audio.
- **Emulator/QEMU software GL is slow:** verify functional path/clean lifecycle; record FPS limitation
  honestly; Ally is the performance/feel target.
- **`/proc` diagnostics:** Taisei's sysinfo/log helpers may read `/proc/self/status` or `/proc/meminfo` — denied
  non-fatally; don't try to enable `/proc`; ensure no fatal path.
- **No image/SDK/runtime changes sneaking in:** no Buildroot/SDK runtime edits except small bridge fixes if
  required by a proven bug; any such change must be recorded in Result and shared with S106's contract. No
  `versions.lock` component pin changes.
- **Do not commit built assets/binaries or large logs:** `ports/taisei/` patches/scripts/docs only; evidence
  artifacts go to the Result/STATUS paths or attach references, not the repo.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 108 — Taisei PlayOS Integration, Verification and SDL Porting Playbook.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-108.md — the complete,
agent-ready spec. Also read game-window-contract.md, security-model.md, ADR-0013, ADR-0020,
ADR-0024, Sprint-104/105/106/107.md, playos-platform-api/include/playos/{playos_input,
playos_lifecycle,playos_storage}.h, playos-tools/ports/taisei/, playos-tools/sdk/frameworks-src/
playos-sdl/, playos-tools/docs/{sdk,graphics}.md, and memorymap RECIPES/STATUS for devd commands.

WORK ISOLATED: implement in playos-tools (ports/taisei patches + playbook docs) and close-out
docs; other repositories are read-only reference. Close-out S108-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: Taisei fully integrated under the init sandbox on the S104 Ally dev image: controller-only
menus + gameplay via libplayos -> SDL virtual gamepad (reserved buttons absent, no raw evdev/udev),
TERMINATE clean exit <=2s, BACKGROUND/SUSPEND pause+mute, FOREGROUND/RESUME, fullscreen xdg_toplevel
first frame, per-profile saves/replays/screenshots/settings, no Landlock/seccomp denials, recorded
fps/startup and persistence; emulator/QEMU smoke recorded; an SDL3 porting playbook in playos-tools/docs
with Taisei as the worked example + memorymap recipe/gotchas/STATUS. No Buildroot/image/allowlist changes.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-tools status -sb && git -C playos-tools log --oneline -3,
confirm the S104 Ally dev image and S107 bundle are in place, then implement S108-T1..T5.
Commit per task.
```

---

## Decisions locked

1. **Controller-only is the acceptance mode:** every menu/screen required to start and play is reachable with the
   PlayOS controller mapping; keyboard/mouse stay optional and are not used by the acceptance matrix. If upstream
   cannot be driven by gamepad on a required screen, patch it in `ports/taisei/patches/`.
2. **Input path:** `libplayos` → S106 bridge → SDL virtual gamepad only; SDL real evdev/udev scanning disabled;
   SYSTEM/QUICK_MENU/POWER never reach the app; no raw `/dev/input` opens by the game (evidence via audit/strace).
3. **Lifecycle contract:** TERMINATE/SIGTERM → graceful exit 0 ≤2 s; BACKGROUND/SUSPEND → pause + audio mute
   (+persist where applicable); FOREGROUND/RESUME → resume; no dependence on running while backgrounded; missing
   fd = foreground-only. Logs/evidence from init/compositor/game.
4. **Fullscreen/first frame:** SDL3 Wayland xdg_toplevel fullscreen, app id, no decorations/cursor; first frame
   committed promptly (`GameSurfaceReady`/`GAME_FOREGROUND`); configure/resize handled per contract.
5. **Storage/isolation:** settings, replays, screenshots, logs under `PLAYOS_SAVE_PATH` (`TAISEI_STORAGE_PATH`);
   cache under `PLAYOS_CACHE_PATH`; verified across two profiles and a restart; no writes outside allowed paths;
   network/updater disabled (`network: false`).
6. **Sandbox unchanged:** no Landlock/seccomp allowlist edits; any denied `/proc`/`/dev/*` access is avoided in
   the port or documented non-fatal; `/proc` remains denied.
7. **Evidence and honesty:** devd/`playos-dev` logs, screenshots/OCR, virtual gamepad input, perf/bench records;
   emulator/QEMU smoke accepted with software-GL limitations noted; human-only checks (audio feel, full
   playthrough, physical-controller feel) parked explicitly.
8. **Playbook is generic with Taisei as example:** `playos-tools/docs/` SDL3 porting guide (build via SDK
   framework/Meson, bridge input/lifecycle, fullscreen/first-frame, storage mapping, sandbox gotchas, packaging/
   deploy, verification matrix) + `ports/taisei/README.md` + memorymap recipe/gotcha/feature/STATUS; no new
   public API, no `PLAYOS_API_VERSION` change.
9. **Scope of changes:** S108 edits `playos-tools` (port patches/scripts/docs + only small, documented bridge fixes
   if S106 gaps prove), `playos-spec`, `playos-memorymap`; no `playos-refdistro` image/SDK-runtime change.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-tools` | `ports/taisei/patches/` + build integration for input/lifecycle/fullscreen/storage; `ports/taisei/README.md`; new SDL3 porting playbook in `docs/` (`sdk.md`/`graphics.md` updates); optional small `sdk/frameworks-src/playos-sdl/` fixes if S106 gaps are proven |
| `playos-spec` | Sprint Result; roadmap/SUMMARY status; close Lane O |
| `playos-memorymap` | Recipe (SDL3 porting), gotchas, feature page, STATUS/parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S108-T1 | Input integration: bridge/patches for controller mapping (menus + gameplay), disable raw evdev/udev scanning, controller-only reachability of required screens, rebinding defaults; verify with devd virtual gamepad injection | `playos-tools` | done |
| S108-T2 | Lifecycle + fullscreen/first-frame: TERMINATE/SIGTERM graceful exit ≤2 s, BACKGROUND/SUSPEND pause+mute+persist, FOREGROUND/RESUME; fullscreen xdg_toplevel/app-id/first-frame defaults; wrapper env/exec check; verify init/compositor logs | `playos-tools` | done |
| S108-T3 | Storage/per-profile/sandbox audit: per-profile isolation (two profiles), restart persistence, no writes outside allowed dirs; audit Landlock/seccomp denials and `/dev/input`/`/run/udev` opens; disable network/updater paths; patch or document non-fatal findings | `playos-tools` | done |
| S108-T4 | Verification & performance on the Ally (S104 dev image): controller-only launch from shell, gameplay session (menu → start → move/shoot/bomb/pause → overlay/system background → resume → terminate), screenshots/logs, save/replay persistence, fps/startup measurements; QEMU/emulator smoke with software GL recorded | `playos-tools` | done |
| S108-T5 | SDK porting playbook + docs: generic SDL3 port guide with Taisei worked example, `ports/taisei/README.md`, `docs/{sdk,graphics}.md` updates/links; memorymap recipe + gotchas + feature page | `playos-tools`, `playos-memorymap` | done |
| S108-T6 | Close-out: Result, pins (port patch commits/bridge fixes), roadmap/SUMMARY/memorymap STATUS, parked human checks, explicit "no distribution changes" statement | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. **Controller-only:** on the S104 Ally dev image, Taisei launches from the shell library and its required
   menus/screens and gameplay are driven by PlayOS controller mapping via the libplayos→SDL virtual gamepad;
   reserved SYSTEM/QUICK_MENU never reach the app; no raw `/dev/input`/`/run/udev` opens by the game;
   keyboard/mouse are not used by the acceptance run.
2. **Lifecycle:** overlay/SYSTEM background pauses gameplay and mutes audio; foreground/resume continues;
   TERMINATE (and SIGTERM path) exits 0 within 2 s; init/compositor logs show the lifecycle events and
   `GameSurfaceReady`/`GAME_FOREGROUND`; no crash/hang.
3. **Display:** 1080p fullscreen xdg_toplevel via the compositor, `gl33` renderer, no decorations/cursor,
   configure/resize handled; screenshots/OCR of menu and gameplay captured.
4. **Storage/isolation:** settings, replays, screenshots, logs under `PLAYOS_SAVE_PATH`; cache under
   `PLAYOS_CACHE_PATH`; two profiles have distinct data; persistence across restart verified; no writes outside
   the sandbox; no Landlock/seccomp denial errors in audit/logs.
5. **Performance/evidence:** fps p50/p95 (or equivalent) and boot-to-first-frame recorded on Ally; gameplay
   session evidence (screenshots/logs) recorded; QEMU/emulator smoke pass or documented limitation; parked
   human-only checks listed.
6. **Playbook/docs:** SDL3 porting playbook + Taisei worked example published in `playos-tools/docs/`,
   `ports/taisei/README.md` updated, memorymap recipe/gotchas/feature/STATUS updated; Result filled; no
   Buildroot/image/`versions.lock`/allowlist changes.

---

## Test Strategy

- **Host:** port patch applicability/build through the S107 script; manifest/bundle static checks unchanged;
  docs/shell script checks.
- **SDK build:** rebuild the patched Taisei bundle via the SDK; musl/NEEDED assertions remain green.
- **Emulator/QEMU (layer 4):** functional smoke — launch, input response (devd/emulator input if available), clean
  exit, storage; software GL accepted; record limitations.
- **On device (ROG Ally, layer 6):** controller-only launch from shell, gameplay session with devd virtual
  gamepad, overlay/SYSTEM background→resume, terminate timing, profiles/persistence, sandbox audit, fps/startup,
  screenshots/logs/OCR.
- **Not claimed:** human audio feel/quality, full playthrough completion, physical-controller ergonomics,
  long soak, production image run; park these explicitly in the Result/STATUS.

---

## Risks

| Risk | Mitigation |
|---|---|
| Upstream menus/options not fully gamepad-navigable | Survey all required screens early; patch navigation in `ports/taisei/patches/`; keyboard remains optional |
| Bridge API gaps found late (event timing, axis mapping) | Small documented fixes in `sdk/frameworks-src/playos-sdl/` or game patches; record in Result and share with S106 contract |
| Exit hangs >2 s on audio/SDL shutdown or modal dialogs | Break loop early, close audio/stream, no blocking threads/modals on quit; measure; patch locally |
| Background/SIGSTOP breaks audio or input after resume | Pause/mute before SIGSTOP; re-open/resume stream; test lifecycle matrix; human audio check parked |
| `/proc`/`/dev/*`/udev accesses denied at runtime | Audit with strace/logs; avoid via env/hints/wrapper; patch locally or document non-fatal; never edit allowlist |
| First frame/startup slow or black (preload/shaders/audio init) | Measure; tune env (`TAISEI_NOPRELOAD` etc.); verify logs/screenshot; avoid delaying window creation |
| Per-profile storage leaks/mixes | Use wrapper env + bridge XDG defaults; test two profiles + restart; verify paths in logs/filesystem |
| S104 dev image not installed/offline on Ally | Use recorded S104 image/OTA path; fall back to emulator evidence and park Ally runtime explicitly |
| devd input injection limitations hide menu/feel issues | Use screenshots/OCR + state/log assertions; park human feel; don't overclaim from injected FPS |
| Scope creep into image/SDK/runtime changes | Keep patches in `ports/taisei/` + small bridge fixes; no `playos-refdistro`/`versions.lock`/allowlist edits; Result states it explicitly |

---

## Result

**Closed:** 2026-12-25 (S108-T1..T6) — implementation `playos-tools` `4d6c49b`; no `playos-refdistro`, image,
Buildroot, `versions.lock` or sandbox-allowlist change.

### Implementation

- **Bridge integration (`ports/taisei/patches/0002-playos-sdl-bridge-and-lifecycle.patch`):** adds
  `dependency('playos-sdl', required: true)`; calls `playos_sdl_preinit("org.taisei-project.taisei")` before
  `init_sdl`, `playos_sdl_init()` after `gamepad_init()` (SDL `SDL_INIT_GAMEPAD` already done),
  `playos_sdl_set_lifecycle_callback`, `playos_sdl_update()` at the top of `eventloop_run` (background pause,
  TERMINATE path) and `playos_sdl_shutdown()` before `gamepad_shutdown()`. Adds `audio_set_suspended()` to the
  audio API/backends (`SDL_PauseAudioDevice`/`SDL_ResumeAudioDevice`; null no-op) and lifecycle logging.
- **Build validation:** `ports/taisei/build.sh` now allows and asserts `libplayos.so.0` (in addition to exactly one
  `libSDL3.so.0`); `VERSION.lock`, `README.md` and `patches/README.md` updated. Patch 0001 (PlayOS fullscreen
  detection) is retained.
- **Input/lifecycle:** controller-only via libplayos → bridge virtual gamepad; reserved SYSTEM/QUICK_MENU never
  reach the app; BACKGROUND/SUSPEND pauses audio and game logic; FOREGROUND/RESUME restores; TERMINATE/SIGTERM exit
  clean; wrapper storage mapping unchanged.
- **Playbook/docs:** `playos-tools/docs/sdl3-porting.md` (generic SDK-only SDL3 porting guide with Taisei as the
  worked example), links from `docs/sdk.md`/`graphics.md`, updated `ports/taisei/README.md`; memorymap feature page
  `MODULES/sdl3-porting.md`, Recipe 22, G-051, STATUS/parked updates.

### Evidence

- **Host/SDK:** `ports/taisei/build.sh` rc=0 with patches 0001+0002; configure found `playos-sdl 0.1.0`; two clean
  builds' file lists and NEEDED sets identical; bundle 201 MiB (`taisei` 3,302,696 B, `bin/game` 14,224 B,
  `data/00-taisei.zip` 206,463,634 B, `10-l10n.zip`, `gamecontrollerdb.txt`, `COPYING.txt`, `assets/icon.png`,
  `manifest.json`). NEEDED `taisei`: `libSDL3.so.0`, `libplayos.so.0`, `libc.so`, `libfreetype.so.6`,
  `libgcc_s.so.1`, `libopusfile.so.0`, `libpng16.so.16`, `libstdc++.so.6`, `libunibreak.so.8`, `libwebp.so.7`,
  `libz.so.1`, `libzstd.so.1`; `bin/game`: `libc.so`. Both ELFs musl; manifest `org.taisei-project.taisei` 1.4.6
  gl33 valid.
- **Ally (S104 dev image, slot b, 0.3.30, spec `05b35b2…`, shell `ef18772…`):** deployed via SSH-tar (`.old`
  kept through verification, removed afterwards); built-in xpad unbound for injection and rebound afterwards; a
  clean-layout uinput pad (`PlayOS Test Gamepad`, no DB entry → Xbox fallback) and a uinput `KEY_PROG1` keyboard
  used for tests.
  - **Controller-only:** main menu → `SOUTH` (Start Story) → Select Difficulty → `SOUTH` → Select Character →
    `SOUTH` → stage gameplay; screenshots `/tmp/taisei-nav1.png` (difficulty), `/tmp/taisei-char2.png` (character),
    `/tmp/taisei-gameplay-clean.png` (gameplay), `/tmp/taisei-pause-clean3.png` (Game Paused),
    `/tmp/taisei-game-overlay.png` (PlayOS overlay). Gameplay inputs logged by the bridge: `LEFT_X=1.00`,
    `SOUTH` (shot), `LEFT_TRIGGER=1.00`; `START` opened the Game Paused menu; `MODE` produced no bridge input
    change (input log count unchanged 77); `KEY_PROG1` toggled the overlay without game input.
  - **Lifecycle:** `KEY_PROG1` → compositor `reserved button 0x94 action=1`,
    `GAME_FOREGROUND -> PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND`, game `PlayOS lifecycle: BACKGROUND`,
    `Audio suspended`, process `T (stopped)`; second press → `PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND ->
    GAME_FOREGROUND`, `FOREGROUND`, `Audio resumed`, process `R/S`. `games terminate`: init `terminating` at
    8937.235 → `exited: code=0 signal=0` at 8937.655 (~0.42 s); SIGTERM at 8955.93 → exited at 8956.333 (~0.4 s)
    `code=0 signal=0`; shutdown logged `Saved config` and `Saved progress`.
  - **Startup/perf:** init spawn 9061.271 → `GameSurfaceReady` 9062.275 (1.004 s) → `GAME_FOREGROUND` 9063.279
    (2.008 s); `playos-dev perf` game entry `fps_avg 59.98`, `frame_ms_p50/p95/p99 = 17 ms`, 300 frames/5 s;
    compositor `PERF role=game` matches (59.98 fps, p50/p95 17 ms).
  - **Storage/profiles:** trusted IPC `SetActiveProfile` switched `default` ↔ `u5`; game logs show
    `Storage path: /data/profiles/{default,u5}/saves/org.taisei-project.taisei` and
    `Cache path: /data/profiles/{default,u5}/cache/org.taisei-project.taisei`. Each profile has config (1,817 B),
    log.txt, progress.zst (default 98 B sha256 `8966ffa0…`; u5 73 B `b90600e6…`), `replays/`, `screenshots/`,
    `resources/`, `xkb/`, and its own `cache/<id>/textures`; u5 and default restarts logged
    `Progress file from Taisei v1.4.6`; active profile restored to `default`.
  - **Sandbox:** process uid/gid 1001, groups `29 102 108`, `NoNewPrivs: 1`, `Seccomp: 2`; fds include
    `/dev/snd/pcmC1D0p`, `/dev/snd/controlC1`, `/dev/snd/timer`, `/dev/dri/renderD128`, Wayland/storage and
    libplayos `/dev/input/event*` handles (expected design; no `js*`, no `/run/udev`); no app-level
    Landlock/seccomp denial errors beyond the known non-fatal `amdgpu.ids: Permission denied`; no writes outside
    game/profile paths. In-game replay/screenshot files were not generated in the scripted session (directories
    verified; replay save is stage-end/menu, screenshot hotkey is keyboard-only).
- **Emulator/QEMU:** not re-run for S108; S107's `emulator-run.sh` recorded PASS with the 1 GiB VM OOM at ~34 s
  (5120x2160 output) and no devd/SSH/input/ALSA. Input/lifecycle verification is Ally-only; emulator input is a
  documented limitation.
- **Parked (human/hardware):** audible audio feel/quality, physical-controller feel, full playthrough/long soak,
  hardware SUSPEND/S0i3 (S97 not implemented), in-game replay/screenshot artifact generation, production-image
  run, emulator input.
