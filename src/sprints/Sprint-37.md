# Sprint 37 — Versioned Settings Store

**Goal:** Replace the growing set of one-file-per-option configs with a single versioned, atomically-written settings store, migrate existing values, and give future options one obvious place to live.

**Primary outcome:** every shell preference (theme, accent, status bar, screenshot, reduce motion, UI sounds, favourites, and future rows) loads from and saves to `/data/config/settings.json` with a documented schema; a corrupt file falls back to defaults without losing the previous good copy.

**Status:** 🟢 Implemented (2026-12-05) — host tests cover round-trip, migration, backup and limits; on-device migration/power-cut checks parked (Ally offline).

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

- Preferences are separate files: `/data/config/theme`, `accent`, `status-bar`, `screenshot`, `reduce-motion`, `ui-sounds`, `favorites`.
- Files are tiny text values written with `fopen("w")`; no atomic write today.
- Current call sites (all must move to the store):
  - load: `shell_{screenshot,status_bar,reduce_motion,ui_sounds}_setting_load()` in `main.c`; `media_bar_theme_load()` / `media_bar_accent_load()` in `screen_home_enter()`; `favorites_load()` in `screen_library_load()`.
  - save: the four `shell_*_setting_save()` functions, `media_bar_theme_set()`, `media_bar_accent_set()`, `favorites_save()`.
- **`screen_home_enter()` reloads theme and accent on every HOME entry.** After S37 it must not read legacy files, or the user's store choice is silently overwritten on the next round-trip.
- `ui_sounds` defaults to **ON** in S32; the store must keep that default, not false.
- The shell already contains a minimal hand-rolled JSON string extractor used for IPC events; a test target exists (`BUILD_TESTS`).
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
8. **Theme/accent setters stop writing files**; they update state only, and their callers mark the store dirty.
9. **Initialization order is fixed:** `settings_init()` → `settings_load()` → apply to shell state → first `shell_switch_screen()`. No other code reads a legacy file after that; `screen_home_enter()` applies the already-loaded theme/accent state.
10. **State-only setters:** `media_bar_theme_apply()` / `media_bar_accent_apply()` remain the pure selectors. Appearance calls them and then `settings_mark_dirty(s)`; the old `theme_set`/`accent_set` persistence is removed from the call path.
11. **Legacy wrappers:** `shell_*_setting_load/save` are deleted or become thin `settings_*` wrappers; no `fopen` on `/data/config/*` remains in feature code (grep check).
12. **Test seam:** `settings_init(const char *dir)` selects the config directory (production `/data/config`); `tests/test_settings` points it at a temp directory.
13. **Save order:** write `settings.json.tmp`, `fsync`, verify by re-parsing, copy the live file to `.bak`, `rename(tmp, live)`, `fsync(dir)`. A crash never leaves a truncated live file.
14. **Defaults:** `theme=blue`, `accent=auto`, `status_bar=full`, `screenshot=true`, `reduce_motion=false`, `ui_sounds=true`, `favorites=[]`.

---

## Schema (v1)

| Key | Type | Default | Owner |
|---|---|---|---|
| `v` | int | `1` | store |
| `theme` | string (`blue`/`dark`/`high-contrast`/`oled`/`midnight`) | `blue` | S36 |
| `accent` | string (`auto`/`blue`/`teal`/`amber`/`violet`) | `auto` | S36 |
| `status_bar` | string (`full`/`compact`/`off`) | `full` | S33 |
| `screenshot` | bool | `true` | S14 |
| `reduce_motion` | bool | `false` | S32 |
| `ui_sounds` | bool | `true` | S32 |
| `favorites` | array of strings | `[]` | S35 |

Example:

```json
{"v":1,"theme":"blue","accent":"auto","status_bar":"full",
 "screenshot":true,"reduce_motion":false,"ui_sounds":true,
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

void settings_init(const char *dir);              /* production: "/data/config" */
void settings_load(struct playos_shell *s);       /* migrate if needed, then apply */
void settings_apply(struct playos_shell *s);      /* push store → shell fields */
void settings_capture(struct playos_shell *s);    /* pull shell fields → store */
void settings_mark_dirty(struct playos_shell *s);
void settings_flush(struct playos_shell *s);      /* ≤ 1/s, atomic */
void settings_flush_now(struct playos_shell *s);  /* exit path */
```

- `settings_load` reads or migrates, fills the store struct, then `settings_apply()`.
- Features keep using their shell fields; every toggle calls `settings_capture()` then `settings_mark_dirty()` (or a feature-specific wrapper that does both).
- Theme/accent apply the palette immediately and mark dirty; favourites update the array and mark dirty.
- Favourites stay in the shell's existing representation; the store only serialises.

### Parser

- Reuse/extend the existing minimal extractor into `settings_json_get_*` helpers in one file.
- Strings: fixed 128-byte buffers, escape-aware for `\"` and `\\`; reject longer values.
- Arrays: only the `favorites` string array is supported; stop at 64 entries.
- Any structural error → treat as corrupt.

### Corruption and backup

- Read failure or parse error: log, rename `settings.json` → `settings.json.bad`, try `.bak`, else defaults.
- Save: write `settings.json.tmp`, `fsync` it, re-parse it for sanity, copy the live file to `.bak` (`O_TRUNC` copy, not rename), `rename(tmp, live)`, then `fsync` the directory.
- If the copy-to-`.bak` fails, still replace the live file and log; the backup is best-effort.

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

### Call-site migration

| Current | After S37 |
|---|---|
| `main.c`: four `shell_*_setting_load()` calls | `settings_init("/data/config")` + `settings_load(s)` before the first screen switch |
| `screen_home_enter()`: `media_bar_theme_load()` / `media_bar_accent_load()` | apply from the already-loaded store; no file reads |
| `screen_settings.c`: `media_bar_theme_set` / `accent_set` / `shell_*_setting_save` | `media_bar_theme_apply` / `accent_apply` + `settings_capture` + `settings_mark_dirty` |
| `screen_system.c`: `shell_screenshot_setting_save` | `settings_capture` + `settings_mark_dirty` |
| `screen_library.c`: `favorites_load/save` | read the array from the store; after a toggle `settings_capture` + mark dirty |
| `main` loop / exit | `settings_flush()` in the idle branch; `settings_flush_now()` on exit |

### File plan

| File | Work |
|---|---|
| `src/settings.c/.h` | store struct, parser/writer, atomic save, backup, migration, apply/capture |
| `src/main.c` | init/load order, flush in loop + exit; remove four load/save file helpers |
| `src/media_bar_theme.c` | state-only apply; remove persistence |
| `src/screen_home.c` | stop reloading legacy files |
| `src/screen_settings.c`, `screen_system.c`, `screen_library.c` | capture + mark dirty at each toggle |
| `tests/test_settings.c`, `CMakeLists.txt` | round-trip, corrupt, backup, migration, limits |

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
| S37-T1 | `settings.c/.h`: store struct, defaults, parser/writer, `settings_init` test seam | `playos-shell` | done |
| S37-T2 | Atomic save with `.bak`, corruption recovery, dirty/flush loop + exit flush | `playos-shell` | done — host corruption/backup tests |
| S37-T3 | Legacy migration for all seven files with validation (including status `1`/`0`) | `playos-shell` | done — migration matrix test |
| S37-T4 | Init order + call-site migration; remove legacy reads/writes (home reload, theme/accent setters, favourites) | `playos-shell` | done — call-site migration; no legacy IO |
| S37-T5 | `tests/test_settings`: round-trip, escaping, corrupt, backup, migration matrix, array limits | `playos-shell` | done — `test_settings` |
| S37-T6 | Grep/strace check: no `/data/config/{theme,accent,status-bar,screenshot,reduce-motion,ui-sounds,favorites}` writes remain | `playos-shell` | done — grep clean |
| S37-T7 | Close-out: result, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. On a device with legacy files, first boot migrates every value into `settings.json`; the UI matches the previous choices, including `ui_sounds=true` and a `midnight` theme.
2. Every setting change persists across restart and produces exactly one store write (coalesced), verified by mtime/log.
3. Killing power during a save leaves either the old or the new complete file; a corrupt `settings.json` falls back to `.bak`, then defaults, and logs.
4. `favorites` round-trips in order, deduplicated; more than 64 ids are truncated safely; invalid ids are dropped.
5. No feature writes or reads its legacy file after load (`strace`/grep check); older shells still read the untouched legacy files.
6. Schema `v` mismatches warn and fall back without crashing.
7. Startup parse stays under 5 ms; no allocation in the main loop; `screen_home_enter` never re-reads legacy files.
8. Spec result section filled; pins bumped; STATUS updated.

---

## Test Strategy

- **Host (`ctest`):** `tests/test_settings` with `settings_init(tempdir)` for round-trip, escaping, corruption, backup, migration matrix, array limits, apply/capture consistency.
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
| HOME reload overwrites the store | Explicit call-site migration; grep that `screen_home_enter` has no legacy read |
| Default drift (UI sounds) | Defaults table is normative; migration tests assert them |

---

## Result

**Closed:** 2026-12-05 on `playos-shell` (host-verified; on-device validation parked).

**Delivered**

- `src/settings.c/.h`: `settings.json` v1 (≤16 KiB) with the documented keys/defaults, atomic temp+fsync+rename save, re-parse verification, `.bak` copy, `.bad` quarantine and backup fallback.
- Migration from all seven legacy files, including `status-bar` `1`/`0` and validated/deduplicated favourites; legacy files are left untouched.
- Init order: `settings_init("/data/config")` + `settings_load()` before the first screen switch; `screen_home_enter` no longer reloads legacy files.
- Theme/accent setters are state-only; Appearance applies then marks dirty. The four `shell_*_setting_save` helpers now mark dirty; favourites do the same. No feature reads or writes a legacy file (`grep` clean).
- Save/backup order: temp → fsync → re-parse → copy live to `.bak` → rename → directory fsync.
- `tests/test_settings` (3/3 ctest): defaults, legacy migration, round-trip, corrupt→backup, favourites cap.
- `ui_sounds` default corrected to **on**; schema includes `midnight`.

**Evidence**

- `ctest`: `library_view`, `theme`, `settings` all pass.
- `grep` for legacy feature paths and old setters returns nothing.

**Parked**

- On-device migration from the installed legacy `/data/config` and restart persistence (the Ally went offline before deploy).
- Power-cut during save / `.bak` recovery on hardware.
