# Sprint 43 — Input Injection and Automated Test Harness

**Goal:** Give the dev companion a virtual controller/keyboard so the shell and games can be driven from the host, then use it to automate UI walks and game smoke tests on the Ally.

**Primary outcome:** `playos-dev input` injects gamepad/keyboard events and a JSON sequence can navigate HOME → Settings → Display, toggle the HDMI mode, launch a game and return; `playos-dev test` runs a suite with artifacts and a pass/fail exit code.

**Status:** ✅ Done (2026-12-06) — implemented and verified on the Ally with the one-time USB image.

**Sequencing:** Builds on [Sprint 41](Sprint-41.md) (display/config/games/slots) and [Sprint 42](Sprint-42.md) (screenshots/discovery). Touches `playos-refdistro` (devd, kernel config), `playos-shell` (virtual-pad preference), `playos-tools` (CLI/MCP/suites), `playos-spec`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
grep -n CONFIG_INPUT_UINPUT playos-refdistro/br2-external/board/ally/linux.config
```

Read `playos-refdistro/src/playos-devd/main.c`, `playos-shell/src/input.c` (evdev
backend, reserved buttons), the S30/S31 control client, and the shell screen map in
`playos-shell/AGENTS.md`.

### State of the world (condensed — still authoritative)

- The kernel config (`br2-external/board/ally/linux.config`) has `CONFIG_INPUT=y`,
  `CONFIG_INPUT_EVDEV=y`, `CONFIG_INPUT_JOYSTICK=y` but **no `CONFIG_INPUT_UINPUT`**.
  The kernel lives in `EFI/BOOT/BOOTX64.EFI`, so enabling UINPUT needs a **one-time USB
  image**; after that, rootfs updates are enough.
- devd is root; it can open `/dev/uinput` once the device exists (built-in is simplest).
- The shell reads evdev directly (`playos-shell/src/input.c`). `find_gamepad_device()`
  requires `ABS_X/Y/RX/RY` + `BTN_SOUTH`, then returns the **first** device whose name
  contains Xbox/Microsoft/ASUS/Gamepad/Sony — directory order, not a score. A virtual
  pad created later would therefore be ignored while the real Ally pad is present.
- The shell accepts a standard Xbox mapping; the Ally's real pad resolves as
  `Microsoft X-Box 360 pad` (BUS_USB `045e:028e`). A virtual pad must match that profile.
- The shell is not restarted on device hotplug once a gamepad fd exists; the harness must
  create the virtual pad and then restart the shell.
- The compositor seats input too; games get it through libplayos. The shell does not
  consume compositor gamepad events for navigation.
- Settings → Display navigation is controller-only: D-pad moves, A selects, B backs.
- Screenshots are 1920×1080 PNG via the shell SIGUSR1 path; no OCR in the stack.
- There is no `/dev/uinput` today, which is why UI checks are manual.

### Gotchas that will cost hours

- **UINPUT is a kernel-image change.** The first sprint image must be flashed by USB;
  do not promise “no USB” for this step.
- **`CONFIG_INPUT_UINPUT` is hidden behind `menuconfig INPUT_MISC`.** Set both
  `CONFIG_INPUT_MISC=y` and `CONFIG_INPUT_UINPUT=y`; otherwise `olddefconfig` silently
  drops UINPUT and the image boots without `/dev/uinput`.
- **The shell picks the first matching pad.** Without a preference change it will keep
  the real Ally pad and ignore the virtual one. Add a two-pass preference for the exact
  name `PlayOS Virtual Gamepad` (before the generic name match) to `playos-shell/src/input.c`.
- **The virtual pad must be created before the shell scans.** Create it with
  `input_attach`, then restart the shell; the suite must do this before any navigation.
- **Device profile is fixed:** name `PlayOS Virtual Gamepad`, BUS_USB `045e:028e`
  (Xbox HD mapping), keys BTN_SOUTH/EAST/NORTH/WEST, TL/TR, TL2/TR2, SELECT, START,
  MODE, DPAD_*, THUMBL/THUMBR; axes ABS_X/Y/RX/RY (-32768..32767), ABS_Z/RZ
  (0..255), ABS_HAT0X/Y (-1..1). Missing capabilities make the shell skip the device.
- **Timing.** Sequences need settle time; a screenshot immediately after a press can
  capture the previous frame. Wait for stable frame/hash or a fixed dwell.
- **Reserved buttons** must not be simulated into games; they are seat-level.
- **Do not leave a stuck button.** Release on every error path and at sequence end.
- **Touch is optional.** MT-B timestamps/slots are easy to get wrong; start with
  gamepad + keyboard, add touch only if a suite needs it.
- **One input owner.** Do not inject while a human plays; the harness should own the
  device for the suite duration and say so.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 43 — Dev Companion Input Injection and Test Harness.

START HERE: read playos-spec/src/sprints/Sprint-43.md, playos-refdistro/src/playos-devd/main.c,
playos-shell/src/input.c, and the S41/S42 ops.

DELIVERABLE: CONFIG_INPUT_UINPUT=y in the Ally kernel; a shell two-pass preference for the
exact name `PlayOS Virtual Gamepad`; devd `input_attach`/`input_destroy`, `input` and
`input_seq` (uinput gamepad/keyboard with the fixed Xbox profile, timed steps,
release-on-error); CLI `input`/`seq` and `playos-dev test` with JSON suites, screenshots,
effect assertions and a non-zero exit on failure. A suite must attach the pad, restart
the shell, navigate Settings → Display, toggle HDMI, launch/terminate a game, and leave
the device on HOME.

FIRST ACTIONS: git status in both repos; enable UINPUT; implement devd input; then the
harness; build a USB image once; run the suite on the Ally.
```

---

## Decisions locked

1. **`CONFIG_INPUT_UINPUT=y` in the shared Ally kernel config.** Production images gain
   the capability but have no devd to use it; document this in the security note.
2. **Virtual devices:** one Xbox-compatible gamepad, one keyboard; touch optional.
   Created lazily on the first input op and destroyed at exit.
3. **`input` op** takes a single event (`button`, `axis`, `key`, `press/release`) with a
   duration; **`input_seq`** takes an ordered step list and runs server-side for timing.
4. **Release-on-error:** every sequence ends with all buttons/keys released; a failed
   step returns `input_failed` with the step index.
5. **Harness lives in the CLI**: suites are JSON files; steps are `input`, `seq`,
   `screenshot`, `expect_hash`, `expect_log`, `launch`, `terminate`, `bench`, `wait`.
   Artifacts under `output/tests/<timestamp>/`; exit non-zero on any failure.
6. **No OCR dependency.** Assertions use effects: after navigating Settings → Display,
   toggle HDMI with Left/Right and check `display` reports the new mode; game steps use
   `games` running state; screenshots/baselines are artifacts. Log checks use `logs`.
7. **Shell preference is a product change.** `find_gamepad_device()` gains a pre-scan for
   the exact name `PlayOS Virtual Gamepad`; otherwise behaviour is unchanged. The first
   S43 image must carry it (USB), after which S31 updates it normally.
8. **`input_attach` / `input_destroy`** create/destroy the virtual devices without emitting
   events, so the suite can attach and restart the shell deterministically.

---

## Design

### Protocol additions

| Op | Args | Result |
|---|---|---|
| `input` | `{"kind":"gamepad\|keyboard","event":"button\|axis\|key","code":"SOUTH","value":1,"hold_ms":120}` | `{"injected":true}` |
| `input_seq` | `{"steps":[{"op":"button","code":"DPAD_DOWN","hold_ms":80},{"op":"wait","ms":300},…]}` | `{"steps":N,"ok":true}` |
| `input_state` | `{}` | capability/device list |

### Suites

```json
{"name":"display-toggle","steps":[
  {"op":"restart","service":"shell"},
  {"op":"seq","steps":[{"op":"button","code":"DPAD_DOWN"},{"op":"button","code":"SOUTH"}]},
  {"op":"screenshot","name":"settings-display"},
  {"op":"expect_log","source":"shell","grep":"HDMI Output"},
  {"op":"assert_exit","code":0}
]}
```

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | kernel `CONFIG_INPUT_UINPUT=y`, devd uinput devices, `input`/`input_seq`/`input_attach`/`input_destroy`, tests |
| `playos-shell` | two-pass preference for `PlayOS Virtual Gamepad` in `find_gamepad_device()` |
| `playos-tools` | CLI `input`/`seq`/`test`, suite schema, artifacts, MCP tools, tests |
| `playos-spec` | sprint, protocol §5.21–§5.22, security note, roadmap/SUMMARY |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S43-T1 | Enable `CONFIG_INPUT_UINPUT=y`; shell two-pass virtual-pad preference; build/flash one USB image; verify `/dev/uinput` and selection | `playos-refdistro`, `playos-shell` | done — INPUT_MISC+UINPUT, shell preference; image flashed |
| S43-T2 | devd uinput gamepad+keyboard (fixed profile), `input_attach`/`input_destroy`, `input`, `input_seq`, release-on-error, tests | `playos-refdistro` | done — uinput profile/ops; device verified |
| S43-T3 | CLI `input`/`seq` + MCP tools | `playos-tools` | done — CLI input/seq; device verified |
| S43-T4 | `playos-dev test` suite runner, artifacts, exit codes; first suite | `playos-tools` | done — suites run: display and game pass |
| S43-T5 | On-device suite: Settings→Display→HDMI toggle; launch/terminate Galaga; HOME return | device | done — display/game suites pass on device |
| S43-T6 | Protocol/security docs, recipes, close-out | docs | done — protocol §5.23–5.25, recipe/skill, close-out |

---

## Acceptance Criteria (exit)

1. `/dev/uinput` exists on the Ally dev image; a virtual gamepad appears to the shell/input stack.
2. `playos-dev input button SOUTH` presses and releases A; with the virtual pad attached and the shell restarted, a sequence navigates from HOME to Settings → Display without a human.
3. The Display suite attaches the virtual pad, restarts the shell, navigates HOME → Settings → Display with D-pad, toggles HDMI with Left/Right, and asserts the mode via the `display` op (screenshots at each step).
4. A game suite launches `local.galaga`, waits for foreground, captures a frame, and terminates it; a second launch fails cleanly.
5. Any failed step releases all inputs and leaves the shell on HOME; the harness exits non-zero and stores artifacts.
6. Host unit tests (devd/CLI) pass; production absence is unchanged (no devd).

---

## Test Strategy

- Host: devd CTest for sequence validation/release-on-error; CLI unittest for suite parsing/artifacts.
- Device: `/dev/uinput`, shell selects `PlayOS Virtual Gamepad` over the real pad, navigation suite, game suite, failure injection (kill devd mid-sequence → inputs released), reboot recovery.
- Human check: run one suite while watching to confirm timing/settle feels right.

---

## Risks

| Risk | Mitigation |
|---|---|
| UINPUT kernel change needs USB | One-time image, stated up front; keep rootfs updates afterwards |
| Stuck inputs | Release-on-error and atexit; a sequence watchdog |
| Mapping mismatch | Emit standard Xbox codes; test every button/axis used by the shell |
| CDN of screenshots fills /data | Cap artifacts per run; report sizes; prune dev runs |
| Suites race timing | Fixed dwell + stable-hash waits; server-side sequences |

---

## Result

**Closed:** 2026-12-06 — virtual input and suite runner verified on the Ally.

Shipped:

- Kernel `CONFIG_INPUT_MISC=y` + `CONFIG_INPUT_UINPUT=y`; the first S43 image was
  flashed by USB, and `/dev/uinput` (10:223) is present on the dev image.
- Shell `find_gamepad_device()` prefers the exact name `PlayOS Virtual Gamepad`
  before the generic Xbox/ASUS scan, so the harness can drive the UI while the real
  pad stays connected.
- devd creates an Xbox-profile virtual gamepad (`045e:028e`) and a keyboard, with
  `input_attach`/`input_destroy`, `input`, and `input_seq` (release-on-error, axis
  reset) and the corresponding capabilities.
- CLI/MCP `input`, `seq`, `test --suite`; committed `display`, `game` and `smoke`
  suites; reports and screenshots under `output/tests/<timestamp>/<host>/` (ignored).

Device evidence (S43 image, Ally `192.168.0.115`):

- Shell log: `selected virtual gamepad 'PlayOS Virtual Gamepad' (fd=11)` and
  `gamepad DB entry matched … vendor=045e product=028e`.
- `test --suite suites/display.json`: attach → restart shell → DPAD_RIGHT (Settings)
  → SOUTH (enter) → DPAD_DOWN (HDMI row) → DPAD_RIGHT; `expect_display` reported
  `external`, then `mirror` after the second toggle; screenshots captured at each
  step; report `ok:true`.
- `test --suite suites/game.json`: launched `com.playos.sample-bullet-hell`, saw
  `running:true`, captured a frame, terminated it and saw `running:false`; `ok:true`.

Caveats / notes:

- Media Bar axes: left/right changes the category, up/down moves the item. The first
  display-suite draft used down/right and failed; the committed suite uses right/down.
- `input_attach` must precede `restart shell`; the shell does not rescan while a pad
  is open.
- `/dev/uinput` is root-only; production images have UINPUT but no devd/CLI.
- The one-time USB flash was required for the kernel; later shell/devd changes go over
  S31.
