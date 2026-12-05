# Sprint 32 — Shell Interaction & Feedback Polish

**Goal:** Make controller navigation feel deliberate and legible — one consistent focus treatment, one toast path for every result, optional navigation sounds, and a reduce-motion setting — without changing the Media Bar model.

**Primary outcome:** every state change gives the same visual or audible feedback everywhere in the shell; screenshots show a thumbnail toast; reduce motion removes easing and scale while preserving navigation.

**Status:** 🟢 Implemented (2026-12-04) — UI sounds, toast/thumbnail, focus helpers and reduce motion landed; audible tone feel and animation smoothness parked for a human check.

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
- **UI sounds already exist** (`src/main.c`, Sprint 8): Raylib's miniaudio backend synthesises two tones (`shell_make_tone`), plays a startup chime, and the shell **releases the playback device** before a game starts and re-acquires it afterwards (ADR-0007). This sprint polishes that path; it does not add ALSA code.
- `libplayos` opens an ALSA **mixer** on `PLAYOS_AUDIO_DEVICE` or `default` and reports `44100 Hz / 2 ch / S16`; the hardware mixer applies system volume and mute to the shell's tones.
- Settings persist as one-file-per-option on `/data/config` (`theme`, `screenshot`, `status-bar`).
- Every screen draws the persistent status bar unless `/data/config/status-bar` is `0`.

### Gotchas that will cost hours

- **Do not call `exit()`** on audio failure; a missing PCM must degrade to silence.
- **No per-frame allocation or file I/O.** Thumbnails and tones load on transition, not in the loop.
- **Idle policy:** any new animation must extend `anim_until`, or it stutters at 8 fps.
- **The audio device is released for a game** (S8). Never hold a PCM open across a launch; close it on `GameStarted` and on suspend.
- **Do not call `playos_audio_set_master_volume()` for UI tones.** It is a game-facing, lifecycle-gated API; the hardware mixer already applies system volume/mute to our PCM.
- **Never keep the audio device open for a game.** `shell_audio_release_for_game()` must still run on `GameStarted`; tones are skipped while `g_game_foreground`.
- **Click-free tones:** every tone needs a 2 ms attack and release, or it pops on the speaker.
- **Watch the peak:** the existing 11000/32767 tone is loud; use −16..−20 dBFS so navigation does not dominate.
- **Device availability is late:** the Ally codec registers seconds after boot; the existing retry bootstrap must stay.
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
UI sounds reuse the existing Raylib tone path (envelopes, low peaks, back/error
tones, default-on setting). All effects respect the idle policy and reduce motion.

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
5. **UI sounds reuse the existing Raylib/miniaudio path, default ON and independently switchable** — no new ALSA code: extend `shell_make_tone()` with envelopes and low peaks, add back/error tones, and keep the existing release/re-acquire lifecycle. `/data/config/ui-sounds` (`1`/`0`, default `1`) gates both playback and opening the device.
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

**Existing path (reuse, do not replace)**

- `shell_make_tone(freq, seconds, peak)` builds a mono 44100 Hz S16 wave, loads it as a Raylib `Sound`, and frees the wave.
- `shell_audio_bootstrap()` opens `InitAudioDevice()` on a 1 s retry until the late codec appears; `shell_audio_shutdown()` unloads sounds and closes the device.
- `shell_audio_release_for_game()` runs on `GameStarted`; `shell_audio_reacquire()` after exit. This lifecycle stays unchanged.

**Polish**

| Tone | Frequency | Duration | Peak |
|---|---|---|---|
| move | 880 Hz | 45 ms | −20 dBFS (3277) |
| confirm | 1320 Hz | 90 ms | −18 dBFS (4125) |
| back | 660 Hz | 55 ms | −20 dBFS (3277) |
| error | 220 Hz | 140 ms | −16 dBFS (5193) |

- Apply a 2 ms linear attack and release in `shell_make_tone()`; keep the sine.
- Add `g_back_sound` and `g_error_sound`; unload all four in `shell_audio_shutdown()`.
- `shell_ui_tone_play(s, tone)` returns immediately when `!s->ui_sounds || !g_audio_ready`; the central input hook maps A → confirm, B → back, d-pad/L1/R1 → move.
- When UI sounds are off, `shell_audio_bootstrap()` returns without opening the device; toggling on re-arms the retry.

**Settings and UI**

- `/data/config/ui-sounds` (`1`/`0`, default `1`); `shell_ui_sounds_setting_load/save`.
- `shell_ui_sounds_set_enabled(s, enabled)` updates state, shuts the device down on disable, and re-arms bootstrap on enable.
- Appearance row "UI sounds: On/Off"; switching off is immediate, switching on plays the confirm tone.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | toast helper, thumbnail, focus helpers, reduce-motion row, tone polish and UI-sound setting |
| `playos-spec` | this sprint, `playos-shell-spec.md` feedback section, Sprint 29 note |
| `playos-refdistro` | shell pin bump only |
| `playos-memorymap` | STATUS row and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S32-T1 | `shell_toast_push()`; migrate screenshot and existing toast call sites | `playos-shell` | done |
| S32-T2 | Screenshot thumbnail texture lifecycle and drawing | `playos-shell` | done — thumbnail verified on the Ally |
| S32-T3 | Shared focus scale/alpha/glow helpers across rail and columns | `playos-shell` | done — shared helpers; subjective feel parked |
| S32-T4 | Reduce-motion setting, Appearance row, and animation gating | `playos-shell` | done — state/config verified; motion feel parked |
| S32-T5 | Tone polish: envelopes, peaks, back/error tones, unload paths, central input hook | `playos-shell` | done — device opens; audibility parked |
| S32-T6 | Default-on setting, Appearance row, enable/disable teardown, bootstrap gating | `playos-shell` | done — off prevents device open, on re-enables |
| S32-T7 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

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

- **Host build:** compile/link; unit-test the envelope/peak helper without a device (QEMU/CI has no audio and must degrade silently).
- **QEMU:** boot and screenshot the four columns with reduce motion on; confirm toasts.
- **On device (ROG Ally):** focus feel, sound levels, thumbnail memory over repeated captures, idle FPS. These are hardware-only claims; state them as parked until measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| Tone races with game audio | Keep the existing release/re-acquire hooks; never open the device while `g_game_foreground` |
| Clicks or loud tones | 2 ms envelopes, −16..−20 dBFS peaks |
| PCM held across a game launch | Close on `GameStarted`/suspend before releasing audio; never inherit fds |
| Audio device contention with games | Close the PCM before launch and reopen after; drop writes on `-EBUSY` |
| Thumbnail memory leak | One texture, unload on timeout/exit, verify with repeated captures |
| Reduce motion regressions | Central helpers; test both paths on every column |
| Toast stacking | Single slot, replace semantics |

---

## Result

**Closed:** 2026-12-04 on `playos-shell` (implemented and smoke-verified on the Ally).

**Delivered**

- One toast writer (`shell_toast_push` with a duration; `shell_set_toast` delegates) and a screenshot thumbnail toast; the toast moved to the top-centre so it no longer collides with the Settings heading.
- Shared focus helpers (`focus_scale`, `focus_alpha`, `focus_glow`) used by the rail and both columns; reduce motion suppresses scale and easing.
- Reduce motion (`/data/config/reduce-motion`) and UI sounds (`/data/config/ui-sounds`, default on) in Appearance, with three toggle rows below the theme cards.
- Reused the existing Raylib/miniaudio tone path: 2 ms attack/release envelopes, −16..−20 dBFS peaks, move/confirm/back/error tones, central A/B/d-pad hook, device released for games as before.
- Turning UI sounds off does not open the playback device; turning it on re-arms the bootstrap.

**Evidence (ROG Ally, shell `f84fac79…` deployment)**

- Appearance screenshot shows Theme / Status bar On / Reduce motion Off / UI sounds On; with `reduce-motion=1` the row renders On (verified by pixel colour).
- `kill -USR1 playos-shell` produced "Screenshot saved" at the top and a bottom-right thumbnail whose crop OCRs the underlying Appearance screen.
- `ui-sounds=0` restart: zero "audio device ready" lines after `entering main loop`; `ui-sounds=1` restart: one line.
- Idle after deploy: 7.2–8.0 fps; later 30–50 fps samples coincided with real button events.

**Post-review adjustment (2026-12-05):** the rectangular glow behind the active
rail icon was removed after visual review — it read as a square around the icon.
Rail focus stays legible through size/alpha; row highlights keep the glow.

**Parked**

- Audibility of the tone levels, click-free feel, focus-glow aesthetics and reduce-motion smoothness need a human ear/eye on hardware.
- System mute and in-game silence are inherited behaviour (hardware mixer + device release) but were not exercised in this pass.
