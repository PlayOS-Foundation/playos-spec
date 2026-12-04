# Sprint 37 — Versioned Settings Store

**Goal:** Replace the growing set of one-file-per-option configs with a single versioned, atomically-written settings store, migrate existing values, and give future options one obvious place to live.

**Primary outcome:** every shell preference (theme, accent, status bar, screenshot, reduce motion, UI sounds, favourites, and future rows) loads from and saves to `/data/config/settings.json` with a documented schema; a corrupt file falls back to defaults without losing the previous good copy.

**Status:** 🟡 Specified (2026-12-04) — implementation not started.

**Sequencing:** After [Sprint 32](Sprint-32.md) (reduce motion, UI sounds), [Sprint 33](Sprint-33.md) (status bar modes), [Sprint 35](Sprint-35.md) (favourites) and [Sprint 36](Sprint-36.md) (accent), because it migrates their files. Touches `playos-shell`, `playos-spec`, `playos-refdistro` pins.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read `playos-shell/src/main.c` (screenshot/status-bar settings, hand-rolled JSON
extractor), `media_bar_theme.c` (theme persistence), `screen_settings.c` (Appearance),
and this sprint's schema.

### State of the world (condensed — still authoritative)

- Preferences are separate files: `/data/config/theme`, `screenshot`, `status-bar`; S32 adds `reduce-motion` and `ui-sounds`; S36 adds `accent`; S35 adds `favorites`.
- Files are tiny text values written with `fopen("w")`; no atomic write today.
- The shell already contains a minimal hand-rolled JSON string extractor used for IPC events.
- Theme id is validated in `media_bar_theme_set()`; it also writes the file today.
- No settings schema or version number exists.

### Gotchas that will cost hours

- **Atomic writes are mandatory:** temp file in the same directory, `fsync`, `rename`, then `fsync` the directory. A power cut must never truncate the live file.
- **Keep a `.bak`:** on parse failure, move the bad file aside and load the backup or defaults.
- **Bounded parsing:** the file is ≤ 16 KiB; no dynamic allocation, no deep recursion.
- **Migration is one-way but reversible:** write the store, keep legacy files untouched so an older shell still boots with the user's choices.
- **Do not write on every frame:** save only on a setting change, coalesced to at most one write per second.
- **Favourites are an array:** cap at 64 ids, validate each against `[a-z0-9._-]`.
- **Schema evolution:** unknown keys are ignored on read; the writer preserves the version it understands.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 37 — Versioned Settings Store for the PlayOS shell.

START HERE: read playos-spec/src/sprints/Sprint-37.md, then Sprint-32/33/35/36,
playos-shell/AGENTS.md, src/main.c and src/media_bar_theme.c.

WORK ISOLATED: playos-shell only. Do not change IPC, libplayos or the game ABI.

DELIVERABLE: /data/config/settings.json v1 with the documented keys; atomic save
with backup; migration from every legacy file; all features read/write through
the store; corrupt files fall back safely.

FIRST ACTIONS: git -C playos-shell status -sb; build with cmake -B build &&
cmake --build build. Unit-test the parser and migration with temp directories.
```

---

## Decisions locked

1. **Single file** `/data/config/settings.json`, schema `"v": 1`, compact JSON, ≤ 16 KiB.
2. **Ownership:** the shell state structs remain the runtime source of truth; the store serialises them on change and loads them at startup.
3. **Atomic save:** `settings.json.tmp` → `fsync` → `rename` → directory `fsync`; the previous file becomes `settings.json.bak` before replacement.
4. **Migration:** if the store is absent, read legacy files, apply their values, and write the store; legacy files are left in place and never written again.
5. **Defaults:** missing keys take documented defaults; unknown keys are ignored; `v` other than 1 logs a warning and falls back to migration/defaults.
6. **Coalescing:** changes mark the store dirty; the main loop flushes at most once per second and once on exit.
7. **Favourites move into the store**; `/data/config/favorites` is read during migration only.
8. **Theme/accent setters stop writing files**; they update state and mark the store dirty.

---

## Schema (v1)

| Key | Type | Default | Owner |
|---|---|---|---|
| `v` | int | `1` | store |
| `theme` | string (`blue`/`dark`/`high-contrast`/`oled`) | `blue` | S36 |
| `accent` | string (`auto`/`blue`/`teal`/`amber`/`violet`) | `auto` | S36 |
| `status_bar` | string (`full`/`compact`/`off`) | `full` | S33 |
| `screenshot` | bool | `true` | S14 |
| `reduce_motion` | bool | `false` | S32 |
| `ui_sounds` | bool | `false` | S32 |
| `favorites` | array of strings | `[]` | S35 |

Example:

```json
{"v":1,"theme":"blue","accent":"auto","status_bar":"full",
 "screenshot":true,"reduce_motion":false,"ui_sounds":false,
 "favorites":["celeste","hades"]}
```

---

## Design

### API

```c
struct shell_settings {
    char theme[16];
    char accent[16];
    char status_bar[8];
    bool screenshot;
    bool reduce_motion;
    bool ui_sounds;
    int  favorite_count;
    char favorites[64][128];
};

void settings_load(struct playos_shell *s);      /* migrate if needed */
void settings_mark_dirty(struct playos_shell *s);
void settings_flush(struct playos_shell *s);     /* ≤ 1/s, atomic */
void settings_flush_now(struct playos_shell *s); /* exit path */
```

- `settings_load` fills the store struct, then applies values into the existing shell fields.
- Features keep using their fields; toggles call `settings_mark_dirty()`.
- Favourites stay in the shell's existing list representation; the store only serialises.

### Parser

- Reuse/extend the existing minimal extractor into `settings_json_get_*` helpers in one file.
- Strings: fixed 128-byte buffers, escape-aware for `\"` and `\\`; reject longer values.
- Arrays: only the `favorites` string array is supported; stop at 64 entries.
- Any structural error → treat as corrupt.

### Corruption and backup

- Read failure or parse error: log, rename `settings.json` → `settings.json.bad`, try `.bak`, else defaults.
- Save: write temp, verify by re-reading length/parse, then rotate `.bak` and rename.

### Migration

| Legacy file | Maps to | Notes |
|---|---|---|
| `theme` | `theme` | validate id; unknown → default |
| `accent` | `accent` | validate |
| `status-bar` | `status_bar` | `1`→`full`, `0`→`off` |
| `screenshot` | `screenshot` | `1`/`0` |
| `reduce-motion` | `reduce_motion` | `1`/`0` |
| `ui-sounds` | `ui_sounds` | `1`/`0` |
| `favorites` | `favorites` | line-per-id, validate, dedup |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | `settings.c/.h`, parser, atomic save, migration, all features wired |
| `playos-spec` | this sprint, shell spec settings section + schema |
| `playos-refdistro` | shell pin bump only |
| `playos-memorymap` | STATUS row and parked checks |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S37-T1 | `settings.c/.h`, schema struct, defaults, JSON read/write helpers | `playos-shell` | not started |
| S37-T2 | Atomic save, `.bak` rotation, corruption recovery, dirty/flush loop | `playos-shell` | not started |
| S37-T3 | Legacy migration for all seven files with validation | `playos-shell` | not started |
| S37-T4 | Remove direct file writes from theme/screenshot/status-bar/accent/favourites; wire features to the store | `playos-shell` | not started |
| S37-T5 | Unit tests: round-trip, corrupt file, migration matrix, favourites limits | `playos-shell` | not started |
| S37-T6 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. On a device with legacy files, first boot migrates every value into `settings.json`; the UI matches the previous choices.
2. Every setting change persists across restart and produces exactly one store write (coalesced), verified by mtime/log.
3. Killing power during a save leaves either the old or the new complete file; a corrupt `settings.json` falls back to `.bak`, then defaults, and logs.
4. `favorites` round-trips in order, deduplicated; more than 64 ids are truncated safely; invalid ids are dropped.
5. No feature writes its legacy file any more (`strace`/grep check); older shells still read the untouched legacy files.
6. Schema `v` mismatches warn and fall back without crashing.
7. Startup parse stays under 5 ms; no allocation in the main loop.
8. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host (`ctest`):** new `test_settings` for round-trip, escaping, corruption, backup, migration matrix, array limits.
- **QEMU:** migration from a prepared legacy `/data/config`; restart persistence.
- **On device (ROG Ally):** power-cut during save (hard reset) and verification of `.bak` recovery; not claimed until done.

---

## Risks

| Risk | Mitigation |
|---|---|
| Power cut during save | Temp + fsync + rename + directory fsync; `.bak` |
| Migration loses a value | Table-driven migration with per-key validation and tests |
| Parser bugs on real files | Fuzz-ish unit cases: truncated, huge string, bad escapes |
| Features keep writing old files | Grep exit check and code review per feature |
| Future schema churn | Version key and unknown-key tolerance |

---

## Result

**Closed:** — (filled at close-out).
