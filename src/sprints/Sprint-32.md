# Sprint 32 — Shell Interaction & Feedback Polish

**Goal:** Make controller navigation feel deliberate and legible — one consistent focus treatment, one toast path for every result, optional navigation sounds, and a reduce-motion setting — without changing the Media Bar model.

**Primary outcome:** every state change gives the same visual or audible feedback everywhere in the shell; screenshots show a thumbnail toast; reduce motion removes easing and scale while preserving navigation.

**Status:** 🟡 Specified (2026-12-04) — implementation not started.

**Sequencing:** Builds on [Sprint 29](Sprint-29.md) (Media Bar surfaces, theme) and the status-bar toggle. Independent of [Sprint 31](Sprint-31.md) and safe to run in parallel with it. Touches `playos-shell`, `playos-spec`, `playos-refdistro` pins.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read [Sprint 29](Sprint-29.md), [Sprint 28](Sprint-28.md), `playos-shell/AGENTS.md`,
`playos-shell/src/media_bar.c`, `playos-shell/src/main.c` (toast, status bar, main loop) and
`playos-shell/src/media_bar_theme.h`.

### State of the world (condensed — still authoritative)

- Focus is drawn per column in `media_bar.c` (`draw_rail`, `draw_games_column`, `draw_category_column`): active scale 1.0, neighbours 0.86/0.76, easing via `ease_toward()` and `anim_until`.
- Animations mark the shell busy (`media_bar_busy()`); idle settles at ~8 fps (`playos_spec` S29 evidence).
- There are two toast paths: `shell_screenshot_toast_draw()` and the generic `toast_msg`/`toast_until` drawn by `shell_toast_draw()`.
- The shell has **no playback path** for UI sounds: `libplayos` exposes only master volume/mute, and the shell does not link ALSA.
- Settings persist as one-file-per-option on `/data/config` (`theme`, `screenshot`, `status-bar`).
- Every screen draws the persistent status bar unless `/data/config/status-bar` is `0`.

### Gotchas that will cost hours

- **Do not call `exit()`** on audio failure; a missing PCM must degrade to silence.
- **No per-frame allocation or file I/O.** Thumbnails and tones load on transition, not in the loop.
- **Idle policy:** any new animation must extend `anim_until`, or it stutters at 8 fps.
- **The audio device is released for a game** (S8). Never hold a PCM open across a launch.
- **Toast overlap:** draw at most one toast; a new message replaces the old and restarts its timer.
- **Theme reads:** always `media_bar_theme_get()`; never cache colours across frames.
- **Settings files:** write with `mkdir /data/config` first, `FILE*` text, one value per file until S37.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 32 — Shell Interaction & Feedback Polish for PlayOS.

START HERE: read playos-spec/src/sprints/Sprint-32.md, then Sprint-29.md,
playos-shell/AGENTS.md, src/media_bar.c, src/main.c and src/media_bar_theme.h.

WORK ISOLATED: playos-shell only. Do not change the Media Bar model, trusted IPC,
the game ABI or the platform API.

DELIVERABLE: a single toast helper with a screenshot thumbnail, consistent focus
feedback (scale + accent glow), a persisted Reduce motion setting, and optional
UI sounds played privately through ALSA without touching libplayos. All effects
respect the idle policy and reduce motion.

FIRST ACTIONS: git -C playos-shell status -sb; build with cmake -B build &&
cmake --build build. Commit per task. Verify idle FPS with playos-dev bench when
the Ally is available.
```

---

## Decisions locked

1. **One toast writer** — `shell_toast_push(s, msg, seconds)` replaces ad-hoc timers; all call sites (screenshot, theme, status bar, update, install) use it.
2. **Screenshot thumbnail** — the screenshot toast loads the newest capture into one `Texture2D`, shows it at ~0.16 × height for 3 s, then unloads it; text-only fallback if the file is gone.
3. **Focus feedback is subtle** — active scale ≤ 1.06, a soft accent glow rectangle (no blur, no shaders), and a 120 ms ease; neighbouring rows keep their current dimming.
4. **Reduce motion** — `/data/config/reduce-motion`; when on, transitions apply immediately, easing and scale are skipped, and the glow is static.
5. **UI sounds are private and off by default** — `ui_sound.c` opens ALSA `default` only while the shell owns audio (no game running), synthesises short tones, and closes on launch; no public API change. Enable/disable under Appearance later (S37 migrates it).
6. **Settings stay per-file until S37**; this sprint follows the existing `mkdir/open/write` pattern.

---

## Design

### Toast helper

```c
void shell_toast_push(struct playos_shell *s, const char *msg, double seconds);
```

- Truncate to `sizeof(s->toast_msg)`, reset `toast_until`, log at debug level.
- `shell_toast_draw()` keeps its current position (above the status bar) and fade.
- The screenshot path sets `screenshot_ok`, then pushes either the thumbnail toast or text.

### Thumbnail

- Store `Texture2D shot_thumb` plus `bool shot_thumb_loaded` in `struct playos_shell`.
- Load in `shell_screenshot_capture()` on success; unload in the toast timeout and on exit.
- Draw at the right edge above the status bar with a 1 px accent border.

### Focus polish

- Add `media_bar_focus_scale(dist, reduce_motion)` and `media_bar_focus_alpha(dist, reduce_motion)` helpers so every column uses the same curve.
- Add `media_bar_focus_glow(x, y, w, h, alpha)` drawing two nested translucent rectangles.
- Apply on the rail icons, game rows and category rows.

### Reduce motion

- Read once at startup; `bool reduce_motion` in shell state.
- `ease_toward()` callers pass `dt = 1.0` on the first frame after a change when reduce motion is on.
- Appearance gains a third row: Theme / Status bar / Reduce motion, using the same cursor pattern added for the status bar.

### UI sounds

- `ui_sound_init()` — open `snd_pcm_open("default", SND_PCM_STREAM_PLAYBACK, SND_PCM_NONBLOCK)`, 48 kHz S16 mono; failure is silent.
- Tone table: move (880 Hz, 18 ms), confirm (1320 Hz, 40 ms), back (660 Hz, 30 ms), error (220 Hz, 90 ms).
- `ui_sound_play(enum ui_tone)` — write a pre-computed buffer; never block > 5 ms; drop if the PCM is not ready.
- `ui_sound_shutdown()` before `shell_audio_release_for_game()` and re-open after `shell_audio_reacquire()`.
- Setting `/data/config/ui-sounds`, default off until validated on the Ally speaker/headphones.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | toast helper, thumbnail, focus helpers, reduce-motion row, `ui_sound.c`, CMake ALSA link |
| `playos-spec` | this sprint, `playos-shell-spec.md` feedback section, Sprint 29 note |
| `playos-refdistro` | shell pin bump only |
| `playos-memorymap` | STATUS row and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S32-T1 | `shell_toast_push()`; migrate screenshot and existing toast call sites | `playos-shell` | not started |
| S32-T2 | Screenshot thumbnail texture lifecycle and drawing | `playos-shell` | not started |
| S32-T3 | Shared focus scale/alpha/glow helpers across rail and columns | `playos-shell` | not started |
| S32-T4 | Reduce-motion setting, Appearance row, and animation gating | `playos-shell` | not started |
| S32-T5 | Private ALSA `ui_sound.c`, tone table, lifecycle hooks, setting | `playos-shell` | not started |
| S32-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Every result message goes through one toast path; at most one toast is visible; a new message replaces the previous one.
2. A successful screenshot shows a thumbnail of the captured frame for ~3 s; failure shows text only; the texture is unloaded afterwards (no growth over 20 captures).
3. Focus treatment is identical across Games, Settings, Network and System rows, and the rail; no column uses its own scale constants.
4. Reduce motion, when enabled, removes easing/scale and the interface remains fully navigable; the setting survives restart.
5. UI sounds, when enabled, play on move/confirm/back and stay silent while a game runs; with no PCM they fail silently. No public API changes.
6. Idle FPS remains ~8 fps with reduce motion off and on; no per-frame allocations are introduced.
7. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host build:** compile/link with ALSA; a tiny `ui_sound` unit test stubs the PCM and checks tone lookup and silent failure.
- **QEMU:** boot and screenshot the four columns with reduce motion on; confirm toasts.
- **On device (ROG Ally):** focus feel, sound levels, thumbnail memory over repeated captures, idle FPS. These are hardware-only claims; state them as parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| ALSA link/dependency creep | Use only `libasound` already in the image; keep the code in one file and behind a setting |
| Audio device contention with games | Close the PCM before launch and reopen after; drop writes on `-EBUSY` |
| Thumbnail memory leak | One texture, unload on timeout/exit, verify with repeated captures |
| Reduce motion regressions | Central helpers; test both paths on every column |
| Toast stacking | Single slot, replace semantics |

---

## Result

**Closed:** — (filled at close-out).
