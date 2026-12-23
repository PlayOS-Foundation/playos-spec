# Sprint 81 — Shell Screen Transition Framework

**Goal:** Give every normal `playos-shell` screen change a short, skippable-by-accessibility
transition instead of an instant hard cut, behind one shared transition module and compositor
in the shell. The framework provides a veil fade fallback and a snapshot-based crossfade/slide
engine, with no per-screen code changes.

**Primary outcome:** switching between OpenXMB screens animates for 180–220 ms with the
selected transition type, input is locked out until the transition completes, `reduce_motion`
makes switching instant, and a render-texture failure falls back to the veil fade without
breaking navigation.

**Status:** ⛔ Reverted (2026-12-23) — transition wiring removed after UX feedback; shell
returns to instant screen cuts (`playos-shell` `4675bef`). The pure timing helpers remain;
do not re-enable transitions without a new UX decision.

**Sequencing:** Follows [Sprint 80](Sprint-80.md) typography/font work and the recent shell
navigation consistency changes. Touches `playos-shell` only plus close-out pins in
`playos-refdistro`/`playos-memorymap`; no compositor, init, platform API or SDK changes. It
gates [Sprint 82](Sprint-82.md) choreography.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-refdistro playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [`playos-shell/AGENTS.md`](../../playos-shell/AGENTS.md), this
sprint, `playos-shell/docs/stitch-screen-contract.md`, `playos-shell/src/shell_transition.c/.h`,
`playos-shell/tests/test_transition.c`, `playos-shell/src/main.c` (`shell_switch_screen`, the
update/draw dispatch), `playos-shell/src/render_util.c`, `playos-shell/src/screen_splash.c`,
and the shell section in [`playos-shell-spec.md`](../playos-shell-spec.md).

### State of the world (condensed — still authoritative)

- `shell_switch_screen()` in `playos-shell/src/main.c` is still an instant hard cut: it sets
  `previous_screen`/`current_screen`, `screen_change_until`, clears `topbar_user_valid`, calls
  the target's `enter()`, and returns. The transition module is not yet included in
  `include/shell.h` or wired into `main.c`; there is no snapshot/compositor in the main loop.
- **S81-T2 is already done:** `src/shell_transition.c/.h` (from `playos-shell` `eb53728`)
  provides the pure state/timing/easing helpers and constants (`SHELL_TRANSITION_*`,
  `shell_transition_reset/start/duration_for/progress/ease_out/fade_alpha/overlay_alpha/`
  `slide_offset/needs_fade_switch/done`) with `tests/test_transition.c` registered as the
  `transition` ctest. Extend this module; do not rename or duplicate it.
- `screen_change_until` only forces full-rate redraw for a short window; it is not an
  animation.
- The draw loop dispatches each screen's `screen_*_draw(s)` directly from `main.c`; every
  screen begins its draw with `render_begin_frame(...)` and paints a full opaque scene.
- `screen_splash.c` already fades a boot-only splash overlay out to reveal the login picker
  underneath; use it only as reference, not as the transition engine.
- `reduce_motion` is a per-profile preference in `struct playos_shell` and must make screen
  switches instant.
- The shell has 20 host tests (`ctest --test-dir build`), including `transition` and
  `screen_wiring`; `RenderTexture2D` / `BeginTextureMode` are not used anywhere yet.

### Gotchas that will cost hours

- **Do not re-render `previous_screen` live after switching.** `screen_*_enter()` functions
  deliberately reset shared/per-screen state (`screen_network_view_enter`, library
  sidebar/filter, settings cursors, Home focus/tile list). Capture the outgoing frame before
  calling the new screen's `enter()`, or render only the new screen live and composite the
  captured snapshot.
- **Screen draws are not pure state-wise:** some update cached geometry on draw (top-bar user
  hit rect, library search hit rect). Drawing the outgoing screen into a snapshot is safe, but
  never skip the normal draw path or leave stale touch targets.
- **`render_begin_frame()` clears the target and calls `BeginDrawing()`.** Every screen draw
  enters through it. In T1 verify whether calling `screen_*_draw` (and therefore nested
  `BeginDrawing`) inside `BeginTextureMode` is safe on the PlayOS GLES backend and headless;
  if not, add a target-aware render-begin helper in `render_util` (or suppress
  `BeginDrawing` while capturing) rather than changing every screen. Keep
  `BeginDrawing`/`EndDrawing` pairing balanced after snapshot capture and compositing. When
  rendering into a texture, begin texture mode before the screen draw; when compositing, do
  not let a screen draw clear the frame after the snapshot has been queued unless intended.
- **GLES backend state:** verify `RenderTexture2D` colour output, orientation, alpha and
  resize on the real PlayOS backend (`PLAYOS_BACKEND=drm` on the Ally and headless mode) in
  T1 before building the compositor on top of it. If the backend cannot safely use an FBO,
  ship the veil fade path and leave the snapshot path gated/disabled with a logged reason.
- **Input lockout must cover all entry paths:** normal screen updates, the shared top-bar
  focus handler (`shell_topbar_update`), touch taps, and screen-specific handlers in `main.c`.
  While a transition is active, only reserved buttons (screenshot/system) should act.
- **Rapid input must not stack transitions.** A second `shell_switch_screen()` during a
  transition replaces the pending target or completes immediately; never leave
  `current_screen` and transition target inconsistent.
- **Do not animate critical scenes:** Recovery, Installer, boot splash, unknown debug-screen
  startup, and game-foreground suspension must remain immediate/no-transition.
- **No allocation in the frame path** beyond lazy snapshot-texture creation/resize; keep
  `shell_transition.h` Raylib-free (it is compiled into the host `test_transition` binary) and
  put the `RenderTexture2D` snapshot/compositing state in `main.c` (or a caller-owned struct
  in `shell.h`) rather than in the pure transition struct.
- **`shell_switch_screen()` is called from the top-bar handler and from screen updates.**
  Preserve `previous_screen` exactly as before so back navigation (`SCREEN_PROFILE`,
  `SCREEN_GALLERY`, Home→Library tile restore) keeps working.
- **Never leave a virtual pad attached on the Ally.** After device testing run
  `playos-dev input destroy` and restart the shell if needed; physical controller must work.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 81 — Shell Screen Transition Framework.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-81.md — the complete,
agent-ready spec. Also read playos-shell/AGENTS.md, playos-shell/docs/stitch-screen-contract.md,
playos-shell/src/shell_transition.c/.h and tests/test_transition.c (S81-T2 already landed —
extend, do not rewrite), playos-shell/src/main.c (shell_switch_screen + update/draw dispatch),
src/render_util.c, and src/screen_splash.c.

WORK ISOLATED: implement only in playos-shell. Every other repository is read-only reference.
The close-out task S81-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: a shared transition state machine and compositor built into the shell — veil
fade fallback, snapshot-based crossfade/slide/push, input lockout during transitions,
reduce_motion instant switching, critical-screen bypass, and host tests for transition math
and state. No per-screen draw changes are allowed. Verify the RenderTexture path on the real
GLES backend first and fall back cleanly if unavailable.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-shell
log --oneline -3, then read the files above. Commit per task. Run
cmake --build playos-shell/build && ctest --test-dir playos-shell/build --output-on-failure
before finishing.
```

---

## Decisions locked

1. **One shell-owned transition module** — `src/shell_transition.c/.h` owns transition state,
   easing, direction/duration selection and compositing parameters; screens do not implement
   transitions.
2. **`shell_switch_screen()` is the public entry point** — it starts a transition (or calls
   the internal immediate switch for bypass cases); all existing callers keep calling it.
3. **Two rendering paths** — a veil fade through `XMB_BG_DEEP` (no snapshot; always available)
   and a snapshot path (`CROSSFADE`, `SLIDE`, `PUSH`) using one reused `RenderTexture2D` of
   the outgoing frame. Snapshot failure falls back to veil fade, never to a hard cut.
4. **Snapshot timing** — capture the outgoing frame before the target screen's `enter()`, then
   switch state and draw the incoming screen live under/over the snapshot. Do not render
   `previous_screen` live after `enter()`.
5. **Default durations** — 180–220 ms; ease-out cubic. Durations are design constants, not
   hardcoded pixels; transitions complete even if rendering stalls (wall-clock timeout).
6. **Accessibility and critical paths** — `reduce_motion`, `SCREEN_RECOVERY`,
   `SCREEN_INSTALLER`, boot/splash, and game-foreground handoff are immediate/no-transition.
7. **Input is locked out** for the transition duration (except reserved buttons); a new
   `shell_switch_screen()` during a transition replaces the pending target without stacking.
8. **Critical render state is preserved** — `previous_screen`, `topbar_focus`, screen state
   resets, touch targets and screenshot paths continue to behave as they do today.

---

## Design

### Transition state machine

The pure module already exists in `src/shell_transition.h` (S81-T2):

```c
enum shell_transition_kind {
    SHELL_TRANSITION_NONE = 0,
    SHELL_TRANSITION_FADE,       /* veil through XMB_BG_DEEP, no snapshot */
    SHELL_TRANSITION_CROSSFADE,  /* outgoing snapshot fades over live incoming */
    SHELL_TRANSITION_SLIDE,      /* directional horizontal slide + fade */
    SHELL_TRANSITION_PUSH        /* depth fade + subtle scale */
};

struct shell_transition {
    bool   active;
    int    kind;
    int    direction;       /* -1 left/back, +1 right/forward */
    double started_ms;
    double duration_ms;
    int    from_screen;
    int    to_screen;
    bool   switched;        /* enter() for to_screen has run */
    bool   snapshot_ready;  /* outgoing snapshot captured successfully */
};

#define SHELL_TRANSITION_FADE_MS       180.0
#define SHELL_TRANSITION_CROSSFADE_MS  200.0
#define SHELL_TRANSITION_SLIDE_MS      200.0
#define SHELL_TRANSITION_PUSH_MS       220.0
#define SHELL_TRANSITION_FADE_MAX_ALPHA 0.55f
#define SHELL_TRANSITION_SLIDE_FRAC     0.16f
```

The existing pure API (`shell_transition_reset`, `_start`, `_duration_for`, `_progress`,
`_ease_out`, `_fade_alpha`, `_overlay_alpha`, `_slide_offset`, `_needs_fade_switch`, `_done`)
is compiled into the host `transition` test. Extend it with pure helpers (kind/direction
choice, pending-target/rapid-replace state, fallback decision) and keep it Raylib-free.

`struct playos_shell` gets a `struct shell_transition transition` field and `main.c` owns the
renderer-side snapshot state (a lazily created/reused `RenderTexture2D`, its dimensions and
validity). Any fields needed for the FADE midpoint swap (`switched`) or rapid-input target
replacement are added to the struct without renaming the existing fields.

### Main-loop integration

- `shell_switch_screen(s, target)` computes the transition kind/direction and either starts
  a transition or calls an internal `shell_switch_screen_now(s, target)` immediately for
  bypass cases. Snapshot capture happens before `now()` calls the target's `enter()`.
- While `transition.active`:
  - skip screen update handlers and the shared top-bar handler;
  - keep drawing at full rate (`busy` true) and drive progress from `s->elapsed_time` with
    `shell_transition_progress`/`_done`;
  - render the outgoing snapshot/veil and the incoming live screen according to kind;
  - ignore normal input; reserved screenshot/system paths still operate.
- At completion, clear transition state, release/retain the snapshot texture for reuse, and
  resume normal update/draw.
- Refactor the main draw switch into `shell_draw_screen(s, enum playos_screen)` so the
  compositor and snapshot capture can call the current screen draw without duplicating the
  switch.

### Rendering rules

- **FADE:** draw current screen, overlay `XMB_BG_DEEP` scrim alpha `0 → 0.55` for the first
  half; at midpoint switch immediately; fade scrim `0.55 → 0` over the new screen.
- **CROSSFADE/SLIDE/PUSH:** at transition start draw outgoing screen into the reused
  `RenderTexture2D`; switch to target; draw target live; composite snapshot with alpha and
  horizontal offset/scale. Restore scissor/blend/depth state after compositing.
- **Fallback:** if snapshot creation/resize fails, use FADE and log once; never block input
  indefinitely.
- **No steady-state cost:** no transition work when `transition.active == false`.

### Initial transition mapping for Sprint 81

Sprint 81 implements the engine with a conservative default mapping (refined in Sprint 82):

| Navigation | Kind |
|---|---|
| Top-bar/top-level sibling screens | CROSSFADE (or FADE fallback) initially; SLIDE in Sprint 82 |
| Home → Library / Store / Game Detail; Media/System → Gallery | PUSH |
| Back from sub-screen | PUSH reverse |
| System/Network/Profile/Settings transitions | FADE |
| Recovery / Installer / splash / game handoff | none (immediate) |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | New `shell_transition.c/.h` + tests; `main.c` transition state/update/draw/compositing and `shell_switch_screen` hook; `shell.h` fields/prototypes; `screen_*` untouched (except any compatibility fixes found in T1); docs update |
| `playos-spec` | This sprint; close-out result |
| `playos-refdistro` | Pin shell commit at close-out |
| `playos-memorymap` | Record result/parked items at close-out |

No platform API, compositor, init, runtime or SDK changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S81-T1 | Verify `RenderTexture2D`/`BeginTextureMode` and screen draw-to-texture (including `screen_*_draw` → `render_begin_frame`/`BeginDrawing` inside texture mode, orientation/alpha) on the PlayOS GLES backend and headless; measure 1080p snapshot cost; record fallback decision | `playos-shell` | done |
| S81-T2 | Add pure `shell_transition.c/.h` state machine/easing/duration/kind/direction helpers with host tests (`test_transition`) | `playos-shell` | done (`eb53728`; timing/easing/state helpers + `transition` ctest; extend for renderer-adjacent state) |
| S81-T3 | Add transition fields/API to `struct playos_shell`; refactor draw dispatch into `shell_draw_screen`; hook `shell_switch_screen` with immediate bypass rules | `playos-shell` | done |
| S81-T4 | Implement FADE veil path (midpoint swap, scrim overlay, timeout, input lockout, full-rate redraw) | `playos-shell` | done |
| S81-T5 | Implement snapshot capture/compositor for CROSSFADE/SLIDE/PUSH, reuse/resize texture, fallback to FADE; wire default mapping; verify build/host tests | `playos-shell` | done |
| S81-T6 | Close-out: result write-up, pins, roadmap status, memory-map entry | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Every normal screen switch through `shell_switch_screen()` animates for 180–220 ms (FADE
   or snapshot kind) with no instant hard cut; `reduce_motion` makes it instant.
2. While a transition is active, screen input and top-bar input are not processed; reserved
   screenshot/system handling remains; no stacked transitions are possible under rapid input.
3. The outgoing frame is visually preserved during crossfade/slide/push and the incoming
   screen is live; no screen-specific draw function was changed for transition purposes.
4. Recovery, Installer, boot splash and game-foreground handoff remain immediate; all screen
   back-navigation and `previous_screen` behavior is unchanged.
5. If snapshot texture creation fails, the shell logs once and falls back to FADE; it never
   hangs or leaves stale transition state.
6. `ctest` passes (including the existing `transition` suite), `tools/check-screen-wiring.sh`
   passes,
   and device/QEMU verification records transition timing and frame time on the Ally.

---

## Test Strategy

- **Host (`ctest`):** pure transition timing/easing/kind/direction tests, bypass cases,
  rapid-request replacement, reduce_motion, snapshot-failure fallback state; extend the
  existing `transition` suite and keep all 20 suites green.
- **QEMU:** smoke boot to shell, navigate top bar and Home→Library/System; verify no crash and
  transitions complete under software rendering.
- **On device (ROG Ally):** hot-swap shell, run through Games/Media/Network/Profile/Settings,
  Home→Library/Store/System and back, rapid D-pad presses, screenshot during transition,
  measure p95 frame time and confirm no stuck transition; run `playos-dev input destroy` and
  verify physical controller remains usable. Hardware acceptance is required for S81-T1 and
  final exit.

---

## Risks

| Risk | Mitigation |
|---|---|
| RenderTexture/Gles backend produces flipped/black/incorrect snapshot | Verify in S81-T1 first; if unsupported debug-capture first, gate snapshot path and ship FADE veil |
| Drawing outgoing screen into texture changes cached touch/geometry state | Snapshot before `enter()`; re-run normal draw path for the live frame; validate touch targets after transition |
| Input feels dropped or stuck during transitions | Explicit input lockout with wall-clock timeout; rapid-input replacement rule; test both controller and touch paths |
| Game/suspend or critical screen gets animated/blocked | Hard bypass list in `shell_switch_screen`; test RECOVERY/INSTALLER/game foreground explicitly |
| Transition costs frame time or memory | Reuse one snapshot texture; lazy allocate/resize only; measure snapshot and frame times on Ally; no work when idle |
| Two transitions overlap or pending screen leaks | Single state machine; `pending` cleared on completion; host tests for repeated calls |
| Screenshot captures a blended frame | Allow mid-transition captures; document behavior; no change to screenshot path during transition |

---

## Result

Completed 2026-12-23 (`playos-shell` `3e21ed4`), then **reverted** on the same day
(`playos-shell` `4675bef`) because the UX preference is instant screen switches with no
transitions. The implementation below is historical; the shell tree matches the pre-S81
instant-cut behavior (`eb53728`) again.

Original implementation notes (historical):

- **Implementation:** `shell_transition.c/.h` remains the Raylib-free pure state/timing
  module (extended with `shell_transition_uses_snapshot()` / `_fallback_kind()` and host
  tests for fallback/flags). `struct playos_shell` now embeds `struct shell_transition` and
  `rendered_once`; `main.c` owns one lazily created/reused/resized `RenderTexture2D`
  (`g_transition_snapshot`), `shell_draw_screen()`, `shell_switch_screen_now()`, and the
  transition driver (`shell_transition_settle/advance`). `render_util` adds
  `render_capture_begin/end()` so `screen_*_draw` → `render_begin_frame()` skips
  `BeginDrawing()` while rendering into the snapshot FBO. S81 default mapping: top-level
  sibling screens CROSSFADE, Home→Library/Store/Game Detail + Media/System→Gallery PUSH
  (reverse on return), other contextual switches FADE, Recovery/Installer/splash/game
  handoff/reduce-motion/no-rendered-frame immediate. Input lockout skips touch/topbar/screen
  updates and UI tones during a transition; reserved screenshot/system handling still runs;
  suspend/game-start settles immediately; a second switch settles the first before starting;
  snapshot failure logs once and falls back to FADE.
- **Host verification:** `cmake --build build` produces zero warnings; `ctest --test-dir
  build --output-on-failure` passes **20/20** (including extended `transition` and
  `screen_wiring`); `tools/check-screen-wiring.sh` passes.
- **Ally verification:** device shell deployed (sha256
  `045942312bc010479a14366d48c5ecbb0f953abde8c87413af01a345a391efcd`, build `3e21ed4`);
  `shell-stderr.log` recorded: `transition kind=2 dir=1 0->14 snapshot=1` (Home→Media
  CROSSFADE), `kind=2 dir=-1 14->0 snapshot=1` (back), `kind=4 dir=1 0->12 snapshot=1`
  (Home→Store PUSH), `kind=4 dir=-1 12->0 snapshot=1` (reverse), `kind=1 dir=1 0->11
  snapshot=0` / `kind=1 11->0 snapshot=0` (Home↔System FADE), and `kind=1 8->0 snapshot=0`
  (login FADE). Slow-duration capture on the real GLES backend confirmed the outgoing
  snapshot is upright, alpha-blended and scaled correctly for CROSSFADE and PUSH, and the
  FADE scrim dims the live/new screen without black frames. `reduce_motion=true` (config +
  shell restart) produced no transition records and switched instantly. No
  `transition snapshot unavailable`, `ERROR`, segfault or assertion lines. Shell frame logs
  around transitions showed p50 16 ms / p95 20 ms (max 152–158 ms only during the test's
  screenshot capture); transitions run full-rate for 180–220 ms.
- **Parked:** QEMU/software-renderer smoke and headless-shell snapshot verification were not
  run (the shell has no headless backend; the GLES snapshot path was verified on the Ally).
  `render_capture_begin/end` is a small renderer-util addition beyond the original design's
  "main.c only" wording, needed to avoid nested `BeginDrawing()` inside `BeginTextureMode`.
