# Sprint 32 — Shell Interaction & Feedback Polish

**Goal:** Make controller navigation feel deliberate and legible — one consistent focus treatment, one toast path for every result, optional navigation sounds, and a reduce-motion setting — without changing the Media Bar model.

**Primary outcome:** every state change gives the same visual or audible feedback everywhere in the shell; screenshots show a thumbnail toast; reduce motion removes easing and scale while preserving navigation.

**Status:** 🟡 Specified (2026-12-04) — implementation not started. UI sounds approved for inclusion (2026-12-04).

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
- The shell has **no playback path** for UI sounds: `libplayos` exposes only master volume/mute (a game-facing API gated on lifecycle state) and the shell does not link ALSA.
- `libplayos` opens an ALSA **mixer** on `PLAYOS_AUDIO_DEVICE` or `default` and reports `44100 Hz / 2 ch / S16`; games own their PCM through miniaudio. The shell may open its own PCM on the same `default` route, but must close it before a game starts.
- System volume and mute are hardware-mixer controls, so a separately opened PCM inherits them.
- Settings persist as one-file-per-option on `/data/config` (`theme`, `screenshot`, `status-bar`).
- Every screen draws the persistent status bar unless `/data/config/status-bar` is `0`.

### Gotchas that will cost hours

- **Do not call `exit()`** on audio failure; a missing PCM must degrade to silence.
- **No per-frame allocation or file I/O.** Thumbnails and tones load on transition, not in the loop.
- **Idle policy:** any new animation must extend `anim_until`, or it stutters at 8 fps.
- **The audio device is released for a game** (S8). Never hold a PCM open across a launch; close it on `GameStarted` and on suspend.
- **Do not call `playos_audio_set_master_volume()` for UI tones.** It is a game-facing, lifecycle-gated API; the hardware mixer already applies system volume/mute to our PCM.
- **ALSA format mismatch:** the shell's own PCM should use the reported native format (44100 Hz, 2 ch, S16); opening 48 kHz mono invites resampling artefacts on the Ally.
- **Click-free tones:** every tone needs a 2 ms attack and release, or it pops on the speaker.
- **No blocking writes:** `snd_pcm_writei` in non-blocking mode; drop the tone if the buffer is full rather than stalling the frame.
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

1. **One toast writer** — replace `shell_set_toast()` with `shell_toast_push(s, msg, seconds)`, update its two existing call sites, and route the screenshot result through it; delete `shell_screenshot_toast_draw()`'s duplicated timer.
2. **Screenshot thumbnail** — the screenshot toast loads the newest capture into one `Texture2D`, shows it at ~0.16 × height for 3 s, then unloads it; text-only fallback if the file is gone.
3. **Focus feedback is subtle** — active scale ≤ 1.06, a soft accent glow rectangle (no blur, no shaders), and a 120 ms ease; neighbouring rows keep their current dimming.
4. **Reduce motion** — `/data/config/reduce-motion`; when on, transitions apply immediately, easing and scale are skipped, and the glow is static.
5. **UI sounds are private, default ON and independently switchable** — `ui_sound.c` opens its own ALSA PCM (`PLAYOS_UI_SOUND_DEVICE`, else `PLAYOS_AUDIO_DEVICE`, else `default`), synthesises short tones at 44100 Hz stereo S16, and closes the PCM before a game starts or the shell suspends. No public API change; `/data/config/ui-sounds` (`1`/`0`, default `1`).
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

**Device and format**

- Device: `PLAYOS_UI_SOUND_DEVICE` if set, else `PLAYOS_AUDIO_DEVICE`, else `"default"` — the same route the mixer uses. The override exists for tests (`null`) and troubleshooting.
- Format: 44100 Hz, 2 channels, S16_LE; mono samples are duplicated to both channels.
- Parameters: period 256 frames, buffer 4 periods (~23 ms); start the stream pre-filled with one period of silence.
- Open lazily on the first tone; failure is logged once and silence is permanent until the next retry window (5 s).

**Tone model**

| Tone | Frequency | Duration | Peak |
|---|---|---|---|
| move | 880 Hz | 18 ms | −20 dBFS |
| confirm | 1320 Hz | 40 ms | −18 dBFS |
| back | 660 Hz | 30 ms | −20 dBFS |
| error | 220 Hz | 90 ms | −16 dBFS |

- Sine with a 2 ms linear attack and 2 ms linear release; precompute each buffer once at init (16-bit stereo).
- `ui_sound_play(enum ui_tone)` writes with `snd_pcm_writei` in non-blocking mode (`SND_PCM_NONBLOCK`); on `-EAGAIN` drop the tone; on `-EPIPE`/`-ESTRPIPE` call `snd_pcm_recover()` and continue; never block longer than one frame.
- Skip playback when `playos_audio_get_info().muted` is set.

**Lifecycle**

- `ui_sound_shutdown()` runs before `shell_audio_release_for_game()` and on `GameStarted`/suspend; `ui_sound_init()` may lazily reopen after `shell_audio_reacquire()`.
- No tones while `game_running` or `is_suspended`.
- The PCM is closed on shell exit; no fd is inherited by games.

**Build and settings**

- `find_library(ALSA_LIB asound)` in `CMakeLists.txt`; link `asound`; include `<alsa/asoundlib.h>` only in `ui_sound.c`.
- `/data/config/ui-sounds`, default `1`; Appearance gains an "UI sounds: On/Off" row alongside Reduce motion.
- A `ui_sounds` field is added to the shell state and loaded at startup.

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
| S32-T5 | ALSA transport: `ui_sound.c`, device/format selection, non-blocking write, recovery, lifecycle hooks | `playos-shell` | not started |
| S32-T6 | Tone synthesis, default-on setting, Appearance row, mute handling, CMake link | `playos-shell` | not started |
| S32-T7 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Every result message goes through one toast path; at most one toast is visible; a new message replaces the previous one.
2. A successful screenshot shows a thumbnail of the captured frame for ~3 s; failure shows text only; the texture is unloaded afterwards (no growth over 20 captures).
3. Focus treatment is identical across Games, Settings, Network and System rows, and the rail; no column uses its own scale constants.
4. Reduce motion, when enabled, removes easing/scale and the interface remains fully navigable; the setting survives restart.
5. UI sounds default to **On**, play on move/confirm/back with no audible clicks, respect system mute, and stay silent while a game runs, when suspended, and when the setting is Off; with no PCM they fail silently and log once. No public API changes.
6. Idle FPS remains ~8 fps with reduce motion off and on; no per-frame allocations are introduced and no tone blocks a frame for more than ~1 ms.
7. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host build:** compile/link with ALSA; unit-test tone buffer generation/envelopes without a device, and run the transport against the ALSA `null` device via `PLAYOS_UI_SOUND_DEVICE=null`.
- **QEMU:** boot and screenshot the four columns with reduce motion on; confirm toasts.
- **On device (ROG Ally):** focus feel, sound levels, thumbnail memory over repeated captures, idle FPS. These are hardware-only claims; state them as parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| ALSA link/dependency creep | Use only `libasound` already in the image; keep the code in one file, behind a setting and a device override |
| Clicks or resampling artefacts | Native 44100/2/S16, 2 ms envelopes, short buffers |
| PCM held across a game launch | Close on `GameStarted`/suspend before releasing audio; never inherit fds |
| Audio device contention with games | Close the PCM before launch and reopen after; drop writes on `-EBUSY` |
| Thumbnail memory leak | One texture, unload on timeout/exit, verify with repeated captures |
| Reduce motion regressions | Central helpers; test both paths on every column |
| Toast stacking | Single slot, replace semantics |

---

## Result

**Closed:** — (filled at close-out).
