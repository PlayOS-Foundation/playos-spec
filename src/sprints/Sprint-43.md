# Sprint 43 — Input Injection and Automated Test Harness

**Goal:** Give the dev companion a virtual controller/keyboard so the shell and games can be driven from the host, then use it to automate UI walks and game smoke tests on the Ally.

**Primary outcome:** `playos-dev input` injects gamepad/keyboard events and a JSON sequence can navigate HOME → Settings → Display, toggle the HDMI mode, launch a game and return; `playos-dev test` runs a suite with artifacts and a pass/fail exit code.

**Status:** 🟡 Specified (2026-12-06) — needs one USB image with `CONFIG_INPUT_UINPUT=y`.

**Sequencing:** Builds on [Sprint 41](Sprint-41.md) (display/config/games/slots) and [Sprint 42](Sprint-42.md) (screenshots/discovery). Touches `playos-refdistro` (devd, kernel fragment), `playos-tools` (CLI/MCP/suites), `playos-spec`.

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

- The kernel config (`br2-external/board/ally/linux.config`) has `CONFIG_INPUT_EVDEV=y`
  but **no `CONFIG_INPUT_UINPUT`**. The kernel lives in `EFI/BOOT/BOOTX64.EFI`, so
  enabling UINPUT needs a **one-time USB image**; after that, rootfs updates are enough.
- devd is root; it can open `/dev/uinput` once the module/device exists (built-in is
  simplest; a module needs the matching kernel).
- The shell reads evdev directly (`playos-shell/src/input.c`); it expects a standard
  gamepad (Xbox-style mapping) plus reserved SYSTEM/QUICK_MENU. The compositor seats
  pointer/touch.
- Settings → Display navigation is controller-only: D-pad moves, A selects, B backs.
- Screenshots are 1920×1080 PNG via the shell SIGUSR1 path; no OCR in the stack.
- There is no `/dev/uinput` today, which is why UI checks are manual.

### Gotchas that will cost hours

- **UINPUT is a kernel-image change.** The first sprint image must be flashed by USB;
  do not promise “no USB” for this step.
- **Gamepad mapping matters.** Emit a virtual Xbox-compatible pad with the same
  button/axis codes the shell/games expect; test A/B/X/Y, D-pad, sticks, triggers.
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

DELIVERABLE: CONFIG_INPUT_UINPUT=y in the Ally kernel; devd `input` and `input_seq`
(uinput gamepad/keyboard, timed steps, release-on-error); CLI `input`/`seq` and
`playos-dev test` with JSON suites, screenshots/hashes, log assertions and a non-zero
exit on failure. A suite must navigate Settings → Display, toggle HDMI, launch and
terminate Galaga, and leave the device on HOME.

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
6. **No OCR dependency.** Visual assertions use PNG SHA/pixel probes; text checks use
   logs.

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
| `playos-refdistro` | kernel `UINPUT`, devd uinput devices + `input`/`input_seq`, tests |
| `playos-tools` | CLI `input`/`seq`/`test`, suite schema, artifacts, MCP tools, tests |
| `playos-spec` | sprint, protocol §5.21–§5.22, security note, roadmap/SUMMARY |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S43-T1 | Enable `CONFIG_INPUT_UINPUT=y`; build/flash one USB image; verify `/dev/uinput` | `playos-refdistro` | not started |
| S43-T2 | devd virtual gamepad+keyboard, `input`, `input_seq`, release-on-error, tests | `playos-refdistro` | not started |
| S43-T3 | CLI `input`/`seq` + MCP tools | `playos-tools` | not started |
| S43-T4 | `playos-dev test` suite runner, artifacts, exit codes; first suite | `playos-tools` | not started |
| S43-T5 | On-device suite: Settings→Display→HDMI toggle; launch/terminate Galaga; HOME return | device | not started |
| S43-T6 | Protocol/security docs, recipes, close-out | docs | not started |

---

## Acceptance Criteria (exit)

1. `/dev/uinput` exists on the Ally dev image; a virtual gamepad appears to the shell/input stack.
2. `playos-dev input button SOUTH` presses and releases A; a sequence navigates from HOME to Settings → Display without a human.
3. The Display suite toggles HDMI Mirror/External and back, with screenshots at each step.
4. A game suite launches `local.galaga`, waits for foreground, captures a frame, and terminates it; a second launch fails cleanly.
5. Any failed step releases all inputs and leaves the shell on HOME; the harness exits non-zero and stores artifacts.
6. Host unit tests (devd/CLI) pass; production absence is unchanged (no devd).

---

## Test Strategy

- Host: devd CTest for sequence validation/release-on-error; CLI unittest for suite parsing/artifacts.
- Device: UINPUT presence, navigation suite, game suite, failure injection (kill devd mid-sequence → inputs released).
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

**Closed:** — (filled at close-out).
