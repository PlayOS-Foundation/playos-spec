# Sprint 82 — Screen Transition Choreography and Motion Polish

**Goal:** Use the Sprint 81 transition framework to give PlayOS Shell navigation a consistent,
understated motion language: horizontal slides between top-level sections, depth push/reverse
for Home sub-screens, and veil fades for contextual screens, tuned for 60 fps on the ROG Ally
and safe from hidden touch/top-bar state.

**Primary outcome:** top-bar navigation slides in the correct direction; Home→Library/Store/
Game Detail pushes forward and returns in reverse, Gallery pushes from Media/System; contextual
screens use the veil fade; all transitions respect `reduce_motion`, critical screens and game
foreground; device walkthrough with mid-transition stream/screenshots and no frame-time
regression.

**Status:** ⛔ Reverted (2026-12-23) — transition choreography removed with Sprint 81 after
UX feedback; shell uses instant screen cuts (`playos-shell` `4675bef`).

**Sequencing:** Requires [Sprint 81](Sprint-81.md) transition framework complete and pinned
(done 2026-12-23). Touches `playos-shell` (transition choreography, `main.c` navigation
metadata, screen/graph helpers, docs) and close-out pins; no platform API/compositor/init
changes. No other sprint should write `src/shell_transition.c/.h` or the main draw compositor
concurrently.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-refdistro playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [`playos-shell/AGENTS.md`](../../playos-shell/AGENTS.md),
[Sprint 81](Sprint-81.md), `playos-shell/src/shell_transition.c/.h`,
`playos-shell/src/main.c` (`shell_switch_screen`, `shell_topbar_update`, touch handling),
`playos-shell/docs/stitch-screen-contract.md`, and the shell section of
[`playos-shell-spec.md`](../playos-shell-spec.md).

### State of the world (condensed — still authoritative)

- Sprint 81 is delivered (`playos-shell` `3e21ed4`): `struct playos_shell` embeds
  `struct shell_transition transition`; `main.c` owns `g_transition_snapshot` (one reused
  `RenderTexture2D`), `shell_draw_screen()`, `shell_switch_screen_now()`,
  `shell_transition_choose_kind()` (conservative mapping: top-level sibling → CROSSFADE,
  Home→Library/Store/Game Detail + Media/System→Gallery → PUSH, contextual → FADE),
  `shell_transition_capture()`/`_settle()`/`_advance()`, FADE fallback and input/touch/tone
  lockout. `render_util.c` has `render_capture_begin/end()` to suppress nested
  `BeginDrawing()` while drawing into the snapshot FBO. S82 extends the mapping/compositor; do
  not rewrite the S81 state machine or snapshot capture unless a real bug requires it.
- The top bar is shared across Home, Library, Media, Network, Profile, Settings, Store and
  System. Its focused state uses `topbar_focus`/`topbar_nav` (0 Games, 1 Media, 2 Network,
  3 User, 4 Settings; `topbar_section_for_screen` maps SCREEN_MEDIA/NETWORK/PROFILE/SETTINGS
  to 1/2/3/4, SCREEN_SYSTEM to -1, Home/other to 0); Home mirrors it with `home.focus == 2`
  and `home.nav` (same 0–4 order).
- Screen `enter()` functions reset per-screen state (`screen_network_view_enter` resets
  network view/tab cursor and sidebar, `screen_library_view_enter` resets
  sidebar/cursor/filter, `screen_settings_enter` resets hub/tab, `screen_home_enter` rebuilds
  recent list/focus and restores library/game-detail selection). Never rely on rendering a
  previous screen live after `enter()`.
- Touch handling in `main.c` currently routes the top-bar user pill (`topbar_user_*` rect)
  and the Game Library search control (`library_search_*` rect); S81 locks all of it (and
  screen/top-bar update handlers and UI tones) while a transition is active — reserved
  screenshot/system handling still runs. `shell_switch_screen` is called directly from
  touch/controller paths (`main.c`, `screen_*.c`, and the debug-screen route). Gallery is
  reached from Media tile 6 or System → Screenshots, and its back returns to Media when
  `previous_screen == SCREEN_MEDIA`, otherwise Home.
- Shell host tests are 20 suites, including `transition` and `screen_wiring` (Stitch
  contract).
- `reduce_motion` disables easing/scale animations and must make transitions instant.

### Gotchas that will cost hours

- **Direction depends on the actual navigation graph, not enum order.** Top-level order is
  Games → Media → Network → User → Settings (`topbar_nav` / `home.nav` 0–4; User index 3 maps
  to `SCREEN_PROFILE`); use the top-bar nav move/delta and `topbar_section_for_screen`, not
  `SCREEN_*` enum numeric differences or raw wrap-around subtraction. S81's
  `shell_transition_choose_kind()` currently derives direction as `(to_section >=
  from_section) ? 1 : -1` for CROSSFADE; S82 must add a caller-supplied nav-step hint from
  `shell_topbar_update` / Home's `home.nav` handler so a wrap step (e.g. Games→Settings via
  left) animates in the actual button direction.
- **S81's slide-offset sign:** `shell_transition_slide_offset()` returns `direction *
  width * 0.16 * ease_out(p)`; positive `direction` shifts the outgoing snapshot right
  (backward/lower index), negative shifts left (forward/higher index). Keep the S82 SLIDE
  mapping consistent with that sign and cover it with pure tests.
- **Home→Gallery has no direct route.** Gallery is entered from Media tile 6 (`Captures`) or
  `System → Screenshots`; its back returns to Media if `previous_screen == SCREEN_MEDIA`,
  otherwise Home (`screen_gallery.c`). Profile back returns to `previous_screen` except
  Profile/Users collapse to Home.
- **Do not capture a stale/empty snapshot on rapid input.** Input is locked out during a
  transition; if a programmatic second switch arrives, S81's `shell_transition_settle()`
  finishes the first before the new capture, so always snapshot from the settled live screen
  (or fall back to FADE); never snapshot a half-composited frame.
- **Screen state resets are destructive.** Snapshot before `enter()`, switch state
  immediately, and keep back behavior (`previous_screen`, Home/Library restore, Gallery/Media
  return, Profile return) unchanged.
- **Touch taps and controller input share `main.c`.** Verify touch magnifier/user pill taps
  do not fire behind a transition; clear stale top-bar/library hit rects on screen switch
  as today.
- **Renderer state after composite:** restore blend/scissor and leave `render_begin_frame`
  expectations intact; verify on both `PLAYOS_BACKEND=drm` and headless/nested.
- **Critical paths:** Recovery, Installer, splash, game foreground/suspend, and unknown
  debug-screen startup must remain immediate; no transition may delay game launch/return or
  leave input locked.
- **Performance:** added slide/scale must stay within the 16 ms frame budget at 1080p on the
  Ally; no allocations during the transition frames; do not run snapshot capture on idle
  frames.
- **Virtual gamepad trap:** `playos-dev input attach` can leave a virtual pad on the Ally;
  always `input destroy` and restart the shell, then confirm the physical controller path.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 82 — Screen Transition Choreography and Motion Polish.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-82.md and Sprint-81.md,
plus playos-shell/AGENTS.md and docs/stitch-screen-contract.md.

WORK ISOLATED: implement only in playos-shell. Every other repository is read-only reference.
The close-out task S82-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: choreography on top of the Sprint 81 transition engine — directional top-level
slides, Home sub-screen push/reverse, contextual veil fades, critical-screen/reduce-motion
bypass, preserved back/touch/top-bar behavior, and Ally verification with mid-transition
capture and frame-time measurements. Do not rewrite the Sprint 81 state machine unless a
genuine bug requires it; keep screen modules untouched except necessary fixes.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-shell
log --oneline -3, then read the transition module, main.c and the screen map. Commit per task.
Run cmake --build playos-shell/build && ctest --test-dir playos-shell/build --output-on-failure
before finishing.
```

---

## Decisions locked

1. **Top-level horizontal motion** — Games, Media, Network, User and Settings use a
   horizontal **SLIDE** whose direction follows the top-bar navigation order; the outgoing and
   incoming frames crossfade over a slight offset (no vertical bounce, no overshoot).
2. **Home depth motion** — Home → Library, Store and Game Detail use **PUSH** forward;
   returning uses **PUSH** reverse. Gallery reached from Media/System uses **PUSH** forward
   from that origin and returns to Media/Home in reverse. No transition between Home tiles;
   the preview grid and tile selection stay per-screen.
3. **Contextual screens** — System, About, Time, Users and other non-ranked/contextual
   switches use **FADE** (veil through `XMB_BG_DEEP`); top-level Network/Profile/Settings
   reached through the top bar use the SLIDE rule in decision 1. Recovery, Installer, splash
   and game foreground remain immediate.
4. **Durations/easing** — 180–220 ms, ease-out cubic; global constants in one place, not
   per-screen magic numbers. `reduce_motion` makes all transitions instant.
5. **No transition stacking** — S81 locks input during a transition; controller/touch
   presses during it are ignored (no queue). A programmatic second `shell_switch_screen()`
   settles the active transition first and then starts fresh from the settled live screen;
   transitions time out by wall clock and never leave input locked.
6. **Compatibility** — `previous_screen`, back paths, top-bar focus, touch targets, screenshot
   capture and the sprint 81 fallback behavior remain intact.
7. **Performance** — snapshot only the outgoing frame; no allocation or snapshot capture in
   steady state; no transition work when idle.

---

## Design

### Choreography table

| Navigation | Kind | Direction | Duration |
|---|---|---:|---:|
| Top bar Games ↔ Media ↔ Network ↔ User ↔ Settings | SLIDE | shift outgoing left when moving to a higher top-bar index, right when moving back | 200 ms |
| Home → Library / Store / Game Detail | PUSH (forward) | depth in | 220 ms |
| Library / Store / Game Detail → Home | PUSH (reverse) | depth out | 180 ms |
| Media/System → Gallery; Gallery → Media (if previous) / Home | PUSH (forward/reverse) | depth | 180–220 ms |
| Home/Media → System (NORTH), Settings → System/Network, Home → Users, Profile → Users, System → Users/About/Time, contextual back to Home | FADE | — | 180 ms |
| Profile ↔ Home / Settings ↔ Home | FADE or PUSH reverse per origin | — | 180–200 ms |
| Any → Recovery / Installer | NONE | — | 0 ms |
| Game launch / return from game foreground | NONE | — | 0 ms |

The top-bar direction is derived from the top-bar nav move (higher index = outgoing moves
left / `direction = -1` in `shell_transition_slide_offset()`; lower = outgoing moves right /
`direction = +1`; use the actual ±1 wrap step, not raw arithmetic). Home mirrors this with
`home.nav` while `home.focus == 2`; both callers must pass the step hint into
`shell_switch_screen()` before clearing their focus state. All other `shell_switch_screen()`
call sites map through the same from→to rule table.

### Visual rules

- **SLIDE:** outgoing snapshot shifts by `±0.16 * screen_width` and fades out; incoming live
  screen starts at the opposite `∓0.04 * screen_width` and settles to 0, or use the same
  offset for both with alpha crossfade; keep the shared XMB backdrop continuous so the motion
  reads as one environment. No hard edge or black flash.
- **PUSH:** using the single outgoing snapshot (S81 capture; no second texture), the live
  incoming screen is drawn normally while the outgoing snapshot fades/dims and gently scales
  (forward: 1.0→1.04; reverse: 1.04→1.0 or equivalent depth cue). Reverse changes the scale
  direction and slide sign rather than rendering the incoming screen into a texture. Keep the
  background visible under the blend so the XMB waves do not pop.
- **FADE:** Sprint 81 veil through `XMB_BG_DEEP`; no snapshot needed.
- **Restore semantics:** all animation progress is wall-clock driven; a frame hitch skips
  ahead rather than extending the transition; reduced-motion/high-contrast/OLED themes still
  render the correct background colors.

### Edge cases

- Suspend/resume or game foreground during a transition: cancel the transition immediately and
  draw the settled target screen; never leave input locked.
- Screenshot mid-transition: allowed and captures the blended frame; no special path needed.
- Resize/DPI change during transition: recreate snapshot at new output size or finish
  immediately; keep the old output dimensions safe.
- Rapid double-switch: controller/touch input is locked out during a transition (S81), so
  presses are ignored. A programmatic `shell_switch_screen()` during a transition settles the
  active transition first (S81 `shell_transition_settle`) and captures a fresh outgoing
  snapshot from the settled current screen (or falls back to FADE); no stale frame remains.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Choreography mapping/direction helpers in `shell_transition.c/.h` and `main.c` (`shell_transition_choose_kind()` + top-bar/Home step hint); SLIDE/PUSH compositor visual tuning; touch/back compatibility; docs update; host tests for direction mapping/durations |
| `playos-spec` | This sprint; close-out result and any shell-spec notes |
| `playos-refdistro` | Pin shell commit at close-out |
| `playos-memorymap` | Record result/parked items at close-out |

No platform API, compositor, init, runtime or SDK changes.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S82-T1 | Navigation graph → transition rule/direction table with pure host tests; replace S81's conservative top-level CROSSFADE mapping, pass a top-bar/Home nav-step hint into `shell_switch_screen` callers | `playos-shell` | done |
| S82-T2 | Tune and implement SLIDE horizontal top-level choreography with continuous XMB backdrop and proper reverse direction | `playos-shell` | done |
| S82-T3 | Implement PUSH forward/reverse for Home→Library/Store/Game Detail and Media/System→Gallery, wire FADE for contextual screens; verify rapid input and back state | `playos-shell` | done |
| S82-T4 | Harden edge cases: reduce_motion, suspend/game foreground cancellation, touch/top-bar lockout (S81), mid-transition resize/screenshot, fresh snapshot after a programmatic settle/switch | `playos-shell` | done |
| S82-T5 | Device verification: controller walkthrough all OpenXMB screens, rapid inputs, touch user pill/library search, mid-transition stream/screenshots, p95 frame timing; update docs/contract | `playos-shell`, `playos-refdistro` | done |
| S82-T6 | Close-out: result write-up, pins, roadmap status, memory-map entry | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Top-level navigation consistently slides in the correct horizontal direction for both
   forward and backward movement, including wrap-around (Games↔Media↔Network↔User↔Settings).
2. Home→Library/Store/Game Detail push forward and return reverse; Gallery push/reverse from
   Media/System; contextual screens fade; Recovery, Installer, splash and game foreground
   remain immediate.
3. `reduce_motion` makes every switch instant; transitions cannot outlive a wall-clock timeout
   or leave input locked; suspend/game foreground cancels cleanly to the settled target.
4. Rapid D-pad requests never leave a stale snapshot, stacked transition or inconsistent
   `current_screen`/`previous_screen`; touch taps and top-bar state behave unchanged after a
   transition.
5. On the ROG Ally, all screens are exercised with mid-transition screenshots/stream and p95
   frame time stays within the 60 fps budget (documented in the result).
6. Host `ctest` passes (including direction/duration tests), `tools/check-screen-wiring.sh`
   passes, docs/Stitch contract updated, and no shell compile warnings are added.

---

## Test Strategy

- **Host (`ctest`):** pure direction/kind/duration/rapid-switch/bypass tests; existing 20
  suites (including `transition` and `screen_wiring`) remain green; wiring guard.
- **QEMU:** boot smoke and top-bar/Home navigation with software renderer; verify no crash
  and all transitions settle under TCG timing.
- **On device (ROG Ally):** controller walkthrough of every top-level switch, Home sub-screen
  push/back, contextual System/Network/Profile/Settings fades, top-bar slides, rapid presses,
  touch user pill and Game
  Library magnifier, mid-transition screenshot/stream, frame timing via existing PERF logs;
  remove any virtual pad and restore normal picker after testing. Hardware acceptance is
  required for visual direction and frame budget.

---

## Risks

| Risk | Mitigation |
|---|---|
| Slide direction feels wrong at wrap-around or from Home vs sub-screens | Derive direction from top-bar nav index delta; test both directions from Home, Media, Settings and wrap to Games |
| Snapshot captures a partially composed frame on a programmatic rapid switch | Settle the active transition first, capture fresh (or fall back to FADE); wall-clock timeout and host tests for repeated switches |
| Push/reverse breaks back-stack or Home tile restore | Keep `previous_screen` and screen `enter()` behavior untouched; verify Home→Library→Home, Home→System→Home, Profile/Gallery returns |
| Touch/topbar events fire behind transition | One input lockout covering `main.c` touch routing and `shell_topbar_update`; clear/restore hit rects after settle |
| Motion causes frame drops or GPU flashes on Ally | Measure snapshot/composite cost at 1080p, reuse texture, keep durations short, restore GL state; fallback to FADE if budget exceeded |
| Reduce-motion or critical screen regressions | Explicit bypass table + tests for reduce_motion, Recovery, Installer, game foreground/suspend |

---

## Result

Completed 2026-12-23 (`playos-shell` `d36365a`), then **reverted** on the same day
(`playos-shell` `4675bef`) with Sprint 81 — transitions are disabled and navigation is
instant again.

Original implementation notes (historical):

- **T1/T2 — mapping + directional SLIDE:** added `shell_transition_slide_direction_for_step()`
  (right/higher nav step → outgoing shifts left `-1`; left/lower → right `+1`; wrap uses the
  actual ±1 step) with host tests; `shell_switch_screen_dir()` carries a top-bar/Home nav-step
  hint; `topbar_nav_step` and `home.nav_step` record the last D-pad move in
  `shell_topbar_update` / `screen_home_update` (including wrap), and touch user-pill taps
  pass a section-delta hint. Top-level pairs with a hint map to SLIDE; top-level contextual
  entries without a hint (e.g. Settings→Network, Media→Home via back) stay FADE. S81's
  conservative top-level CROSSFADE mapping is replaced.
- **T3/T4 — PUSH/FADE + edge cases:** Home→Library/Store/Game Detail and Media/System→Gallery
  remain PUSH forward with reverse on return; PUSH compositor now uses direction-aware scale
  (forward outgoing 1.0→1.04, reverse 1.04→1.0) while fading over the live incoming screen.
  Contextual switches stay FADE. `shell_transition_advance()` now also settles immediately on
  `reduce_motion` or an output resize while a snapshot is active; S81 input/touch/tone lockout
  and `shell_transition_settle()` remain in force. Host `test_transition` covers the new
  direction helper; `ctest --test-dir build` passes **20/20**; host build zero warnings.
- **T5 — device verification:** shell deployed to the Ally (sha256
  `7ff7c0b736ad3ca09d6d44e01f8452f1eb265e079256916981e85ea0e91a8a9c`). Slow-duration
  captures confirmed forward SLIDE (outgoing Home shifts left under incoming Media, `kind=3
  dir=-1 0->14 snapshot=1`), backward SLIDE (`kind=3 dir=1 14->0`) and wrap (`0->2` Settings
  via left, `kind=3 dir=1 snapshot=1`); logs also confirm PUSH `0->12 dir=1` / `12->0 dir=-1`,
  contextual FADE `0->11` / `11->0` / `14->0`, and login FADE `8->0`. Final fast build logs show
  16 ms p50 / 20 ms p95 with max 20.4–21.1 ms during transitions; no snapshot-unavailable,
  ERROR, segfault or assertion lines. Virtual pad was destroyed and the shell restarted after
  testing.
- **Follow-up polish (`playos-shell` `2f0eb5c`):** outgoing snapshots preserve the
  top-bar/Home focus highlight (focus is cleared in `shell_switch_screen_now()` after capture,
  not before); host 20/20, device shell sha
  `430ebf447fee66d3576cfdd57f6c924c77c3f00d39f31951669c22c33fe3d182`.
- **PS5-style motion pass (`playos-shell` `cf4c7c9`):** persistent top-bar/status chrome is
  clipped out of the composited snapshot so it never ghosts; SLIDE is now an opaque
  full-width horizontal exit of the outgoing content under the fixed top bar
  (`shell_transition_slide_offset_full()`, host-tested), and PUSH fades the outgoing content
  below fixed chrome rather than scaling/duplicating the whole frame. Incoming-frame
  translation was removed. Host 20/20, device shell sha
  `7724077f7ff87acbecb0f0568d54d250a285291cdede7a144b2a9bb65c25d585`.
- **Parked:** direct touch user-pill/library-search injection was not available through
  `playos-dev input` (touch path preserves S81 lockout and passes the slide hint); QEMU
  software smoke not run; `reduce_motion` was verified in S81 and the same bypass is retained.
