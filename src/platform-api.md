# PlayOS Platform API Specification

> **Authoritative repository:** `playos-platform-api`  
> **Current ABI version:** 1  
> **SONAME:** `libplayos.so.0`  
> **Cross-references:** [architecture.md](architecture.md) §7.6, [security-model.md](security-model.md)

---

## Table of Contents

1. [Purpose and Scope](#1-purpose-and-scope)
2. [ABI Stability Policy](#2-abi-stability-policy)
3. [Versioning](#3-versioning)
4. [Header Organization](#4-header-organization)
5. [API Groups](#5-api-groups)
   - 5.1 [System](#51-playos_systemh)
   - 5.2 [Lifecycle](#52-playos_lifecycleh)
   - 5.3 [Input](#53-playos_inputh)
   - 5.4 [Display](#54-playos_displayh)
   - 5.5 [Storage](#55-playos_storageh)
   - 5.6 [Audio](#56-playos_audioh)
   - 5.7 [Power](#57-playos_powerh)
   - 5.8 [Logging](#58-playos_loggingh)
   - 5.9 [Account](#59-playos_accounth-sprint-25-sprint-101)
   - 5.10 [Cloud services](#510-playos_cloudh-sprint-112-additive--specified)
   - 5.11 [Store client](#511-playos_storeh-sprint-24-additive--implemented)
6. [Backend Architecture](#6-backend-architecture)
7. [C++ and Engine Wrappers](#7-c-and-engine-wrappers)
8. [What the API Must Never Expose](#8-what-the-api-must-never-expose)
9. [Change Process](#9-change-process)

---

## 1. Purpose and Scope

`playos-platform-api` owns the **public, engine-agnostic PlayOS application contract**. It is the only interface that games, the shell, and tools may use to interact with PlayOS capabilities.

**`libplayos` hides:**
- Linux kernel internals
- DRM/KMS device handles
- Wayland compositor internals
- `playos-runtime` private IPC endpoints
- Filesystem paths other than the safe storage API

**`libplayos` exposes:**
- Lifecycle events (foreground, background, suspend, terminate)
- Assigned storage paths (install, save, cache)
- Device and capability information
- Logical input state
- Structured logging
- Audio, display, and power queries that are safe for applications
- Narrow requests for approved system actions (performance profile)

---

## 2. ABI Stability Policy

The C ABI is the authoritative compatibility boundary.

### What is ABI-stable (safe to add in a minor version):
- New enum values at the **end** of an existing enum
- New functions with new names
- New struct types
- New header files

### What is ABI-breaking (requires a major version bump):
- Removing or renaming any public symbol
- Changing a function signature
- Changing struct field layout, size, or order
- Redefining enum values
- Changing the semantic meaning of any return value

### Language compatibility
The C ABI must be consumable from: C, C++, Rust, Zig, and any language with a C FFI. All public headers must be valid C99 and C++11.

```c
/* All public headers include this guard */
#ifdef __cplusplus
extern "C" {
#endif
/* ... declarations ... */
#ifdef __cplusplus
}
#endif
```

---

## 3. Versioning

```c
/* include/playos/playos.h — master version header */
#define PLAYOS_API_VERSION_MAJOR  0
#define PLAYOS_API_VERSION_MINOR  12
#define PLAYOS_API_VERSION_PATCH  0
#define PLAYOS_API_VERSION        1  /* integer for runtime checks */
```

**Runtime version query:**
```c
uint32_t playos_system_api_version(void);  /* returns PLAYOS_API_VERSION */
```

**SONAME policy:**
- `libplayos.so.0` — covers all v0.x.y releases
- `libplayos.so.1` — next breaking release

**Breaking changes require:**
1. RFC filed in `playos-spec`
2. ADR documenting the decision and migration path
3. Major SONAME bump
4. Migration guide published before release

---

## 4. Header Organization

```
include/playos/
    playos.h                  # master include — pulls in all groups
    playos_system.h           # device and OS information
    playos_lifecycle.h        # lifecycle events
    playos_input.h            # controller input
    playos_display.h          # display information
    playos_storage.h          # save, cache, and install paths
    playos_audio.h            # audio state and volume
    playos_power.h            # battery, thermal, performance profiles
    playos_logging.h          # structured logging
```

Convention: every symbol is prefixed `playos_` (functions and variables) or `PLAYOS_` (constants and macros).

---

## 5. API Groups

### 5.1 `playos_system.h`

Device and platform information. Read-only.

```c
/* API version this runtime implements. */
uint32_t    playos_system_api_version(void);

/* Null-terminated version string, e.g. "0.1.0". */
const char *playos_system_os_version(void);

/* Null-terminated device model string, e.g. "ROG Ally (2023)". */
const char *playos_system_device_model(void);

/* CPU and GPU description strings. */
const char *playos_system_cpu_description(void);
const char *playos_system_gpu_description(void);

/* Total and available RAM in bytes. */
uint64_t    playos_system_total_memory_bytes(void);
uint64_t    playos_system_available_memory_bytes(void);

/* BCP 47 locale string, e.g. "en-US". */
const char *playos_system_locale(void);
```

All returned `const char *` strings are valid for the lifetime of the process. Never `free()` them.

---

### 5.2 `playos_lifecycle.h`

Lifecycle events delivered by `playos-runtime` via a fd established at launch.

```c
typedef enum {
    PLAYOS_LIFECYCLE_FOREGROUND,   /* game is now the active foreground surface */
    PLAYOS_LIFECYCLE_BACKGROUND,   /* game is hidden; should pause and reduce CPU */
    PLAYOS_LIFECYCLE_SUSPEND,      /* system is suspending; save state immediately */
    PLAYOS_LIFECYCLE_RESUME,       /* system resumed from suspend */
    PLAYOS_LIFECYCLE_TERMINATE     /* ordered shutdown; clean up and exit promptly */
} PlayOSLifecycleEvent;

/* Non-blocking. Returns 1 if an event was written to *event, 0 if none pending,
   -1 on error (fd closed or invalid). */
int playos_lifecycle_poll(PlayOSLifecycleEvent *event);

/* Blocking variant — waits up to timeout_ms milliseconds (-1 = indefinite). */
int playos_lifecycle_wait(PlayOSLifecycleEvent *event, int timeout_ms);

/* Returns the underlying fd for use with poll(2) / select(2). */
int playos_lifecycle_fd(void);
```

**Expected game behavior:**

| Event | Required action |
|---|---|
| `FOREGROUND` | Resume rendering and input processing |
| `BACKGROUND` | Pause gameplay, stop normal input, lower/mute audio, reduce FPS to 0 |
| `SUSPEND` | Flush save data immediately; return within 500ms |
| `RESUME` | Restore state; resume rendering |
| `TERMINATE` | Save state, release resources, call `exit(0)` within 2 seconds |

---

### 5.3 `playos_input.h`

Logical controller state, controller identity/hotplug and haptics. Hardware-agnostic.
The excerpt below matches `include/playos/playos_input.h` (button bit positions,
reserved buttons and the S124 additive API).

```c
typedef uint32_t playos_button_mask_t;

enum {
    PLAYOS_BUTTON_SOUTH       = 1u << 0,   /* A on Xbox layout */
    PLAYOS_BUTTON_EAST        = 1u << 1,   /* B */
    PLAYOS_BUTTON_WEST        = 1u << 2,   /* X */
    PLAYOS_BUTTON_NORTH       = 1u << 3,   /* Y */
    PLAYOS_BUTTON_START       = 1u << 4,
    PLAYOS_BUTTON_SELECT      = 1u << 5,
    PLAYOS_BUTTON_SYSTEM      = 1u << 6,   /* reserved; never delivered */
    PLAYOS_BUTTON_QUICK_MENU  = 1u << 7,   /* reserved; never delivered */
    PLAYOS_BUTTON_DPAD_UP     = 1u << 8,
    PLAYOS_BUTTON_DPAD_DOWN   = 1u << 9,
    PLAYOS_BUTTON_DPAD_LEFT   = 1u << 10,
    PLAYOS_BUTTON_DPAD_RIGHT  = 1u << 11,
    PLAYOS_BUTTON_L1          = 1u << 12,
    PLAYOS_BUTTON_R1          = 1u << 13,
    PLAYOS_BUTTON_L3          = 1u << 14,  /* left stick click */
    PLAYOS_BUTTON_R3          = 1u << 15,  /* right stick click */
    PLAYOS_BUTTON_POWER       = 1u << 16,  /* reserved; never delivered */
};

typedef enum {
    PLAYOS_AXIS_LEFT_X        = 0,
    PLAYOS_AXIS_LEFT_Y        = 1,
    PLAYOS_AXIS_RIGHT_X       = 2,
    PLAYOS_AXIS_RIGHT_Y       = 3,
    PLAYOS_AXIS_LEFT_TRIGGER  = 4,
    PLAYOS_AXIS_RIGHT_TRIGGER = 5,
    PLAYOS_AXIS_COUNT         = 6
} PlayOSAxis;

typedef struct {
    playos_button_mask_t buttons;      /* bitmask of button flags */
    float                axes[PLAYOS_AXIS_COUNT]; /* sticks [-1,1]; triggers [0,1] */
    uint64_t             timestamp_us; /* microseconds since system boot */
} PlayOSControllerState;

int playos_input_controller_connected(void);
int playos_input_get_controller_state(PlayOSControllerState *state);
static inline int playos_input_button_down(const PlayOSControllerState *state,
                                           playos_button_mask_t button);

/* Sprint 124 — controller identity, hotplug and haptics (additive) */
#define PLAYOS_CONTROLLER_ID_MAX       64
#define PLAYOS_CONTROLLER_NAME_MAX     128
#define PLAYOS_CONTROLLER_CAP_HAPTICS  (1u << 0)
#define PLAYOS_RUMBLE_MAX_DURATION_MS  5000u

typedef struct {
    int      connected;                         /* 1 when primary controller connected */
    char     id[PLAYOS_CONTROLLER_ID_MAX];      /* "<bus>:<vendor>:<product>" lowercase hex; "" disconnected */
    char     name[PLAYOS_CONTROLLER_NAME_MAX];  /* controller name; "" disconnected */
    uint32_t capabilities;                      /* PLAYOS_CONTROLLER_CAP_*; 0 disconnected */
    uint32_t generation;                        /* current hotplug generation */
} PlayOSControllerInfo;

int      playos_input_haptics_supported(void);
int      playos_input_set_rumble(float low, float high, uint32_t duration_ms);
int      playos_input_stop_rumble(void);
uint32_t playos_input_controller_generation(void);
int      playos_input_get_controller_info(PlayOSControllerInfo *out);
```

**S124 semantics:**

- `PLAYOS_BUTTON_SYSTEM`, `PLAYOS_BUTTON_QUICK_MENU` and `PLAYOS_BUTTON_POWER`
  are reserved and masked from game-facing snapshots; the EC/N-KEY nodes stay
  `root:root 0600` and no raw evdev handle is exposed.
- `playos_input_haptics_supported()` returns 1 when a controller reports
  `EV_FF` + `FF_RUMBLE` and the library's `O_RDWR` haptic handle opens, else 0
  (never negative; stub backend always 0). Poll at ≤1 Hz.
- `playos_input_set_rumble(low, high, duration_ms)`: `low` is the strong/low-
  frequency motor, `high` the weak/high-frequency motor. Non-finite inputs →
  `-EINVAL`; finite values clamp to `0..1` and map to `strong_magnitude`/
  `weak_magnitude` `0..65535` rounded. `duration_ms == 0` stops any active
  rumble (intensities are still validated first); non-zero clamps to
  `1..PLAYOS_RUMBLE_MAX_DURATION_MS` (5000). Returns `0` accepted, `-EINVAL`
  bad intensity, `-ENOTSUP` stub/controller lacks haptics or `O_RDWR`
  unavailable, `-ENODEV` no controller connected, `-EIO` evdev failure. A new
  call replaces any active effect; never blocks (no threads).
- `playos_input_stop_rumble()` stops/erases the active effect: `0` stopped or
  already idle, `-ENOTSUP` stub/no haptics, `-ENODEV` no controller, `-EIO`
  evdev failure. The library also stops rumble on `BACKGROUND`, `SUSPEND` and
  `TERMINATE` lifecycle events (both `playos_lifecycle_poll()` and
  `playos_lifecycle_wait()`); `FOREGROUND`/`RESUME` do not clear it.
- `playos_input_controller_generation()` is a monotonic per-process `uint32_t`
  starting at 0, incremented on primary-controller connect, disconnect,
  reconnect or identity (`id`) change; never resets (compare `!=`). Stub
  always returns 0. Changes are observed on the next input/haptics/info/
  generation call (lazy probe; absent rescans throttle 2 s).
- `playos_input_get_controller_info(out)` returns `-1` only for NULL `out`;
  otherwise fills `out` (including disconnected state) and returns `0`.
  `capabilities` bit 0 (`PLAYOS_CONTROLLER_CAP_HAPTICS`) is set when the
  connected controller reports `EV_FF` + `FF_RUMBLE`; `id` is
  `bustype:vendor:product` lowercase hex from `EVIOCGID`; `name` from
  `EVIOCGNAME` (truncated/NUL-terminated). Disconnected info has
  `connected=0`, empty `id`/`name`, `capabilities=0`, current `generation`.
- Bounded playback: kernel `ff_effect.replay.length` stops the hardware and a
  monotonic deadline lazily stops/erases the effect on the next input/haptics/
  lifecycle call. The existing `O_RDONLY` node cache is untouched; haptics use
  a separate `O_RDWR|O_NONBLOCK|O_CLOEXEC` handle.

---

### 5.4 `playos_display.h`

Display information. Read-only; games do not configure the display.

```c
typedef struct {
    int     width;          /* native display width in pixels */
    int     height;         /* native display height in pixels */
    float   refresh_rate;   /* e.g. 60.0, 120.0 */
    float   scale;          /* logical scale factor (1.0 initially) */
    int     orientation;    /* 0 = landscape, 1 = portrait */
    int     hdr_supported;  /* 1 if HDR is available (post-MVP) */
} PlayOSDisplayInfo;

int playos_display_get_info(PlayOSDisplayInfo *info);

/* Request v-sync preference. PlayOS may or may not honor it.
   0 = disabled, 1 = enabled (default). Returns 0 if accepted. */
int playos_display_set_vsync(int enabled);
```

- Read-only: games never configure resolution, refresh policy, HDR or VRR; the
  compositor owns display policy. `hdr_supported` is 0 (post-MVP) and
  `playos_display_set_vsync()` is a no-op stub (-1).
- `playos_display_get_info()` reads the connected DRM connector's EDID preferred
  timing (`refresh_rate` is the EDID-derived rate, e.g. 60.0/120.0). It is **uncached**
  (sysfs/EDID is read on every call), zeroes `*info`, and returns **-1** when no
  connected connector/EDID is available (common on headless/desktop hosts). Callers must
  cache the result, treat `refresh_rate < 30.0f` as unusable, and fall back to 60 Hz; poll
  at ≤1 Hz rather than per frame.

---

### 5.5 `playos_storage.h`

Per-game storage paths and helpers. Paths are set from the environment at launch.

```c
/* All returned paths are valid for the process lifetime. Returns NULL if unavailable. */
const char *playos_storage_get_install_path(void);  /* /data/games/<game-id>  read-only */
const char *playos_storage_get_saves_path(void);    /* /data/profiles/<profile-id>/saves/<game-id>  read-write */
const char *playos_storage_get_cache_path(void);    /* /data/profiles/<profile-id>/cache/<game-id>  read-write */

/* Sprint 21 additions (additive; existing symbols unchanged). */
const char *playos_storage_get_profile_id(void);    /* PLAYOS_PROFILE_ID or NULL */
/* Validate profile_id and write <storage_root>/profiles/<id> into out (no trailing slash). */
int playos_storage_get_profile_dir(const char *profile_id, char *out, size_t outsz);
/* Active profile's screenshots directory (shell/capture; NULL if unavailable). */
const char *playos_storage_get_screenshots_path(void);

/* Shell-only: returns the games root path. Not available to game processes. */
const char *playos_storage_get_games_path(void);

/* Sprint 140 additions (additive; existing symbols unchanged).
   Mounted removable SD card path (/run/media/sdcard, read-only, Sprint 140);
   NULL when no card is mounted. Independent of PLAYOS_DATA_DIR. */
const char *playos_storage_get_removable_path(void);

/* Free space on the data partition in bytes. */
int64_t playos_storage_free_bytes(void);

/* Atomically replace dst_path with the content in src_path (rename-based).
   Returns 0 on success. */
int playos_storage_atomic_replace(const char *src_path, const char *dst_path);

/* Write data to a temporary file, then atomically rename it to path.
   Returns 0 on success. */
int playos_storage_atomic_write(const char *path, const void *data, size_t len);
```

`playos-init` launches each game with `PLAYOS_PROFILE_ID`, `PLAYOS_SAVE_PATH`, and `PLAYOS_CACHE_PATH`; on device `playos_storage_get_saves_path()` / `_cache_path()` return those env paths. When they are absent (stub/desktop builds), the paths are derived from `PLAYOS_GAME_ID` and `PLAYOS_PROFILE_ID` (default `default`) under the same layout. Games never receive profile management paths; `get_profile_dir()` validates `[a-z0-9][a-z0-9._-]{0,31}` before constructing a path.

**Isolation guarantee:** Each game receives paths scoped to its `game_id` and active profile. A game process cannot construct or access another game's or another profile's save path through this API; Landlock enforcement (Sprint 12, profile-scoped in Sprint 21) backs this up at the OS level.

**Removable card (Sprint 140):** `playos-init` mounts an inserted microSD card read-only at `/run/media/sdcard` (`QueryStatus.removable`, `EjectRemovable`, `RemovableStorageChanged` — see `runtime-ipc.md`). `playos_storage_get_removable_path()` returns that fixed path while it is a mount point and `NULL` otherwise. Sandboxed games get a read-only Landlock rule on it; the rule is fixed at `exec`, so a game launched before a card was inserted must be relaunched to see it. The path does not follow `PLAYOS_DATA_DIR`.

---

### 5.6 `playos_audio.h`

System audio state. Games control their own streams through Raylib; this API exposes system-level info.

```c
typedef struct {
    int     sample_rate;      /* e.g. 44100 or 48000 */
    int     channels;         /* 1 or 2 */
    int     bits_per_sample;  /* 16 */
    float   master_volume;    /* 0.0 – 1.0, system-wide */
    int     muted;            /* 1 if system is muted */
} PlayOSAudioInfo;

int playos_audio_get_info(PlayOSAudioInfo *info);

/* Request system volume change. Only honored when the game is foreground.
   Returns 0 if accepted, -1 if denied. */
int playos_audio_set_master_volume(float volume);
int playos_audio_set_muted(int muted);
```

---

### 5.7 `playos_power.h`

Battery, thermal, and performance profiles.

```c
typedef enum {
    PLAYOS_POWER_STATE_ON_BATTERY,
    PLAYOS_POWER_STATE_CHARGING,
    PLAYOS_POWER_STATE_CHARGED,
    PLAYOS_POWER_STATE_UNKNOWN
} PlayOSPowerState;

typedef enum {
    PLAYOS_THERMAL_NORMAL,    /* < 75°C */
    PLAYOS_THERMAL_WARM,      /* 75–85°C */
    PLAYOS_THERMAL_HOT,       /* 85–95°C — system may reduce performance */
    PLAYOS_THERMAL_CRITICAL   /* ≥ 95°C — system will shut down */
} PlayOSThermalState;

typedef enum {
    PLAYOS_PERF_BALANCED,     /* system-managed (default) */
    PLAYOS_PERF_POWER_SAVE,   /* low TDP, extended battery */
    PLAYOS_PERF_PERFORMANCE   /* high TDP, best GPU/CPU */
} PlayOSPerfProfile;

typedef struct {
    PlayOSPowerState   power_state;
    int                battery_percent;   /* 0–100; -1 if unknown */
    int                minutes_remaining; /* -1 if unknown or charging */
    PlayOSThermalState thermal_state;
    int                cpu_temp_c;
    int                gpu_temp_c;
    PlayOSPerfProfile  active_profile;
} PlayOSPowerInfo;

typedef enum {
    PLAYOS_QUALITY_LOW = 0,      /* reduce workload / frame cap under pressure */
    PLAYOS_QUALITY_BALANCED = 1, /* default balanced quality */
    PLAYOS_QUALITY_HIGH = 2      /* full quality for the active profile/state */
} PlayOSGameQuality;

#define PLAYOS_QUALITY_BATTERY_LOW_PERCENT    20
#define PLAYOS_QUALITY_BATTERY_MEDIUM_PERCENT 40

int playos_power_get_info(PlayOSPowerInfo *info);

/* Deterministic quality recommendation derived from the cached power snapshot.
   0 on success, -1 if out is NULL. Never changes system profile or display policy. */
int playos_power_get_quality_recommendation(PlayOSGameQuality *out);

/* Request a performance profile. PlayOS may deny or override based on thermal state.
   Returns 0 if accepted, -1 if denied. */
int playos_power_request_profile(PlayOSPerfProfile profile);
```

- `playos_power_get_info()` is best-effort with a process-wide **1 s monotonic cache**:
  it returns 0 for non-NULL `info` and fills defaults when sysfs is absent
  (`battery_percent = -1`, `power_state = UNKNOWN`, `thermal_state = NORMAL`,
  `active_profile` from platform_profile/EPP with `BALANCED` fallback). Do not add another
  cache layer; poll at ≤1 Hz.
- `playos_power_get_quality_recommendation()` (Sprint 125) derives a `PlayOSGameQuality`
  tier from `playos_power_get_info()`: tier values `LOW=0`, `BALANCED=1`, `HIGH=2`, result
  = `min(base, thermal_cap, battery_cap)`:

  | Input | Contribution |
  |---|---|
  | `active_profile == PERFORMANCE` / `BALANCED` / `POWER_SAVE` | base `HIGH` / `BALANCED` / `LOW` |
  | any other `active_profile` value | base `BALANCED` (fail-safe) |
  | `thermal_state == NORMAL` / `WARM` / `HOT` or `CRITICAL` | thermal cap `HIGH` / `BALANCED` / `LOW` |
  | any out-of-range thermal enum | thermal cap `LOW` (fail-safe) |
  | `ON_BATTERY` and `0 <= battery_percent <= 20` | battery cap `LOW` |
  | `ON_BATTERY` and `21 <= battery_percent <= 40` | battery cap `BALANCED` |
  | `ON_BATTERY` and `battery_percent > 40` or battery out of `0..100` (incl. `-1`) | battery cap `HIGH` (no cap) |
  | `power_state != ON_BATTERY` (CHARGING/CHARGED/UNKNOWN or any other value) | battery cap `HIGH` |

  The recommendation is advisory only: it never changes the system profile or display
  policy, never fails for missing hardware (defaults classify to `BALANCED`), and the
  pure classifier treats a NULL snapshot as `BALANCED` while the public API returns -1 only
  for a NULL `out`. See `performance-metrics.md` §6 for quality-aware pacing guidance.
- `playos_power_request_profile()` remains policy-gated: PlayOS may deny or override based
  on thermal state; treat denial as final and never retry in a tight loop.

---

### 5.8 `playos_logging.h`

Structured logging routed to the PlayOS log system.

```c
typedef enum {
    PLAYOS_LOG_DEBUG = 0,
    PLAYOS_LOG_INFO  = 1,
    PLAYOS_LOG_WARN  = 2,
    PLAYOS_LOG_ERROR = 3
} PlayOSLogLevel;

/* Log a structured message.
   tag: short category string, e.g. "audio", "render", "save"
   fmt: printf-style format string */
void playos_log(PlayOSLogLevel level, const char *tag, const char *fmt, ...);

/* Convenience macros */
#define PLAYOS_LOG_D(tag, ...) playos_log(PLAYOS_LOG_DEBUG, tag, __VA_ARGS__)
#define PLAYOS_LOG_I(tag, ...) playos_log(PLAYOS_LOG_INFO,  tag, __VA_ARGS__)
#define PLAYOS_LOG_W(tag, ...) playos_log(PLAYOS_LOG_WARN,  tag, __VA_ARGS__)
#define PLAYOS_LOG_E(tag, ...) playos_log(PLAYOS_LOG_ERROR, tag, __VA_ARGS__)

/* Mark a crash point before calling abort() or raising a fatal signal. */
void playos_log_crash_marker(const char *reason);
```

Log output is written to `/data/log/<game-id>/session-<timestamp>.log` and to the kernel ring buffer (for development builds).

---

### 5.9 `playos_account.h` (Sprint 25, Sprint 101)

PlayOSUniverse account linking and on-device registration (trusted/shell
surface) plus scoped game tickets. Games call only
`playos_account_supported()` and `playos_account_ticket()` over the inherited
`PLAYOS_ACCOUNT_FD`; link/registration management uses the canonical
`account.sock` client and is unavailable to games. Returns `0` on success and
negative-errno style values on failure; `playos_account_link_poll()` returns
`0` pending / `1` linked / `-1` error.

Sprint 101 adds the additive registration call:

```c
/* Create a player-only PlayOSUniverse account and link this profile. */
int playos_account_register(const char *profile_id, const char *email,
                            const char *username, const char *password);
```

It returns `0` after creating the account and linking the profile, or a
negative errno (`-EINVAL` invalid input, `-EEXIST` email/username in use,
`-EAGAIN` rate limited, `-EACCES` denied, `-ENETUNREACH`/`-ETIMEDOUT`
offline/timeout, `-ENOTSUP` backend unsupported, `-EIO` other/link failure).
Passwords are zeroed and never stored. Full signatures and semantics are in
[Sprint 25](sprints/Sprint-25.md) and [Sprint 101](sprints/Sprint-101.md);
`PLAYOS_API_VERSION` stays 1 and the library version is 0.5.0 (additive).

---

### 5.10 `playos_cloud.h` (Sprint 112 + Sprint 127, additive — implemented)

PlayOSUniverse P4/P5 cloud services for games and the trusted shell, built on the
P1 ticket transport. Games call the leaderboard/achievement functions over the
inherited `PLAYOS_ACCOUNT_FD`; the game title is always derived by the account
daemon from the game binding (never supplied by the game). The trusted shell uses
`/run/playos/account.sock` (peer-checked) to obtain a service ticket for an
explicit `(profile_id, service, title)` and to read lists. The cloud base URL
comes from the trusted daemon (`base_url` on the ticket reply), never hardcoded
and never read from `/data/config` by the sandboxed game.

```c
#include <stddef.h>

/** Returns 1 when a game/shell account transport is available, else 0. */
int playos_cloud_supported(void);

/* Game-facing: title derived from the game binding. */
int playos_leaderboard_submit(const char *board, double score,
                              char **json_out, size_t *len);
int playos_leaderboard_get(const char *board, int limit, int around_me,
                           char **json_out, size_t *len);
int playos_achievement_unlock(const char *achievement_id);
int playos_achievement_progress(const char *achievement_id, double value);
int playos_achievement_list(char **json_out, size_t *len);

/* Trusted shell only (peer-checked account.sock). */
int playos_cloud_service_ticket(const char *profile_id, const char *service,
                                const char *title, char *ticket_out, size_t n);
int playos_cloud_shell_get(const char *profile_id, const char *service,
                           const char *title, const char *path,
                           char **json_out, size_t *len);

/* Sprint 127: versioned cloud save slots (service "saves"). */
#define PLAYOS_CLOUD_SAVE_SLOT_MAX      64u
#define PLAYOS_CLOUD_SAVE_MAX_BYTES     (4u * 1024u * 1024u)
#define PLAYOS_CLOUD_SAVE_MAX_SLOTS     32u
#define PLAYOS_CLOUD_SAVE_SERVICE       "saves"
int playos_cloud_save_list(const char *slot_prefix, char **json_out, size_t *len);
int playos_cloud_save_upload(const char *slot, const void *data, size_t len,
                             char **json_out, size_t *json_len);
int playos_cloud_save_download(const char *slot, char **json_out, size_t *json_len);
int playos_cloud_save_delete(const char *slot);
int playos_cloud_save_sync(char **json_out, size_t *json_len);
```

- Local-first: `<saves_path>/.playos/cloud/{leaderboards,achievements}.json` are
  written atomically before any network call; offline/unlinked returns local
  success with `"offline":true` and pending sync flags, never blocks launch.
  Local bests use the manifest `order` (higher/lower); achievements merge
  monotonically. A successful sync clears the pending marker.
- JSON out buffers are `malloc`'d and owned by the caller (`free()`); on error
  they are left `NULL`.
- Board/achievement slugs are `[a-z0-9._-]{1,64}`; non-finite scores, bad limits
  and invalid IDs return `-EINVAL`.
- All calls are bounded (ticket/write ≤ 2 s, read ≤ 5 s); failures return
  negative errno values (`-EACCES` 401/403, `-EAGAIN` 429, `-ENOENT` 404,
  `-ENETUNREACH`/`-ETIMEDOUT`, `-EIO`, `-ENOTSUP` without transport or when an
  old daemon omits `base_url`/`title`).
- The account daemon's `TicketReply` and trusted-shell `ServiceTicketReply`
  carry the additive `base_url` (and `title` for game tickets) fields; the
  companion `ServiceTicket` request requires a trusted peer.
- **Cloud saves (Sprint 127):** slots are safe names
  `^[a-z0-9][a-z0-9._-]{0,63}$` (prefix may be `""`/NULL for all); payloads are opaque
  bytes up to `PLAYOS_CLOUD_SAVE_MAX_BYTES` (4 MiB, 0-byte allowed) with at most 32
  local slots. State is local-first under `<saves_path>/.playos/cloud/saves/`
  (`index.json`, `<slot>.bin`, `conflicts/<slot>.local.bin`, delete tombstones): upload
  writes the local payload/index before network and returns `0` with
  `{"status":"synced"|"queued",...}` (queued has `"pending":true,"offline":true` when
  offline/unlinked); a server `409 conflict` returns `-EEXIST` with server metadata while
  keeping the local payload and bumping the base version for an acknowledged retry.
  Download verifies sha256/size, replaces the local copy and preserves a dirty/conflicting
  local payload (`conflicts/` + `"previous_local_base64"`); offline returns the local
  copy (`0`, `"offline":true`) or `-ENOENT`. Delete removes local state and queues a
  tombstone; 409 conflict returns `-EEXIST` (server copy retained). Sync flushes
  tombstones then pending uploads in sorted order (`{"synced","conflicts","pending",
  "offline"}`) without auto-retrying conflicts. Validation/limits: invalid slot/prefix or
  `data==NULL && len>0` → `-EINVAL`, `len > MAX_BYTES` or >32 slots → `-EFBIG`, server
  `413 too_large` → `-EFBIG`, `409 quota_exceeded` → `-ENOSPC`, checksum/format error →
  `-EIO`, missing saves path/title → `-ENOTSUP`, local I/O → `-EIO`/`-ENOSPC`. Service
  routes are `/api/v1/saves/{title}[/{slot}]` (JSON+base64; `PUT` carries
  `base_version`/`sha256`/`payload_base64`, `DELETE` takes `?base_version=N`) with
  ticket `aud=saves`; tenant/account/title come only from verified claims, server keys
  `(tenant, title, account_id, slot)`. Service quotas: 4 MiB/slot, 32 slots, 64 MiB per
  account+title defaults; local profile isolation is via the per-profile account binding.
  JSON result shapes: `schemas/cloud-saves-result-v1.json`.
- `PLAYOS_API_VERSION` stays 1; `PLAYOS_API_VERSION_MINOR` is 13 and the library
  version is 0.13.0 (additive symbols, SONAME `libplayos.so.0` unchanged).

### 5.11 `playos_store.h` (Sprint 24, additive — implemented)

Trusted/shell marketplace client surface (Part XII). Sources and verified catalog
caches are managed atomically by libplayos; network fetches, downloads, GPK
verification and installation run in the per-request `playos-store-worker`
process, whose JSON-line events are drained with `playos_store_poll()`.

```c
#include <stddef.h>
#include <stdint.h>

#define PLAYOS_STORE_SOURCE_MAX 512
#define PLAYOS_STORE_ICON_PATH_MAX 512

typedef struct PlayOSStoreSource {
    char store_id[64];
    char name[128];
    char catalog_url[512];
    char public_key[128];        /* base64 Ed25519 public key */
} PlayOSStoreSource;

typedef struct PlayOSStoreItem {
    char app_id[128];
    char type[32];
    char name[128];
    char description[256];
    char version[32];
    char installed_version[32];
    uint64_t size;
    char sha256[65];
    char url[512];
    char icon_url[512];
    int  min_api;
    int  installed;              /* 0 none, 1 installed, 2 update available */
} PlayOSStoreItem;

typedef struct PlayOSStoreEvent {
    int  type;                   /* PLAYOS_STORE_EVENT_* */
    char store_id[64];
    char app_id[128];
    int  percent;
    char error[64];              /* Part XII §6 error name on ERROR */
    char message[256];
} PlayOSStoreEvent;

int playos_store_list_sources(PlayOSStoreSource *out, int max);
int playos_store_add_source(const PlayOSStoreSource *src);
int playos_store_remove_source(const char *store_id);
int playos_store_list_items(const char *store_id,
                            PlayOSStoreItem *out, int max);
int playos_store_icon_path(const char *store_id, const char *app_id,
                           const char *version, char *out, size_t out_size);
int playos_store_refresh_catalog(const char *store_id);
int playos_store_install(const char *store_id, const char *app_id);
int playos_store_update(const char *app_id);
int playos_store_uninstall(const char *app_id);
int playos_store_poll(PlayOSStoreEvent *ev);
```

- **Trusted only:** callers whose euid is not 0 (games run uid 1001) receive
  `-EACCES`; games cannot read the store cache/keys or spawn the worker.
- `stores.json` is a JSON array (`/data/config/stores.json`), seeded by init
  from `/usr/share/playos/stores-default.json` only when missing. `add_source`
  validates safe ids, non-empty names, HTTPS (HTTP only with the
  `/data/config/allow-http-store` dev marker) and a base64/64-hex 32-byte
  Ed25519 key (normalized to base64); duplicates return `-EEXIST`; writes are
  atomic.
- `playos_store_list_items` reads the worker-verified cache
  `/data/stores/<store_id>/catalog.json` and derives `installed` and
  `installed_version` from `/data/games/<app_id>/manifest.json`; missing cache
  returns `-ENOENT`.
- `playos_store_icon_path` (S121) returns the worker-cached icon path
  `/data/stores/<store_id>/icons/<app_id>/<version>.png` when a regular
  non-symlink file exists, `-ENOENT` when absent, `-EINVAL` for unsafe/short
  arguments or too-small output buffer, `-EACCES` non-root and `-EIO` on
  filesystem errors. It is read-only on the data root (`PLAYOS_STORE_DATA_DIR`
  for host tests); the shell never constructs `/data/stores` paths itself.
- Async calls spawn the configured worker (`/usr/bin/playos-store-worker`,
  overridable for host tests via `PLAYOS_STORE_DATA_DIR`/
  `PLAYOS_STORE_WORKER`), allow one active request (`-EBUSY` otherwise) and
  return 0 immediately. `playos_store_poll()` returns 1 with an event, 0 when
  none is pending, or negative errno; draining a worker that exits without a
  terminal event yields a synthetic ERROR (`install_failed`).
- Errors use the Part XII §6 names (`catalog_fetch_failed`,
  `catalog_signature_invalid`, `package_unsupported_format`,
  `package_signature_invalid`, `package_hash_mismatch`, `api_too_new`,
  `arch_mismatch`, `insufficient_space`, `not_entitled`, `install_failed`).
- `PLAYOS_API_VERSION` stays 1; `PLAYOS_API_VERSION_MINOR` is 13 and the library
  version is 0.13.0 (additive symbols, SONAME `libplayos.so.0` unchanged).

---

## 6. Backend Architecture

`libplayos` uses an internal backend interface to abstract platform details. The backend is selected at runtime via the `PLAYOS_BACKEND` environment variable or auto-detection.

```
playos_input_get_controller_state()
    │
    ▼
PlayOSInputBackend.get_controller_state()
    │
    ├── "evdev"    → reads from /dev/input/event* via Linux evdev
    └── "stub"     → returns zeroed state (testing/CI)
```

The backend is an internal detail. Games always call the public API; the backend is never exposed.

---

## 7. C++ and Engine Wrappers

`playos-platform-api` may provide optional C++ wrappers and engine adapters:

- `include/playos/playos.hpp` — C++ RAII wrappers and enum class aliases
- `src/backends/rcore_playos.c` — Raylib platform backend (lives in `playos-shell`, not `playos-platform-api`)
- Future: Godot, SDL2 adapter headers

These wrappers **must not replace the C ABI** as the source of truth. They are convenience layers built on top of it.

---

## 8. What the API Must Never Expose

| Forbidden | Reason |
|---|---|
| DRM file descriptors or device paths | Direct display access belongs to `playos-compositor` |
| Wayland display or socket handle | Wayland connection is managed by the Raylib backend |
| `playos-runtime` IPC socket path or fd | Internal transport is private |
| Another game's storage paths | Isolation is a security guarantee |
| `playos-init` control IPC | Process control is a trusted-only path |
| Raw Linux input event codes | Logical mapping is the stable abstraction |
| Kernel module or firmware interfaces | Not a public game concern |

---

## 9. Change Process

1. **Additive changes** (new functions, new structs, new enum values): PR to `playos-platform-api`, reviewed against this spec.
2. **Potentially breaking changes**: RFC issue in `playos-spec`, reviewed by at least two contributors, resulting in an ADR.
3. **Breaking changes**: ADR required, major SONAME bump, migration guide, minimum 1-sprint notice before adoption in dependent repos.

*See [architecture.md §7.6](architecture.md) for the component overview.*
