# Sprint 21 — Multiple Local User Profiles (implementation)

**Goal:** Implement console-style **local user profiles** on PlayOS, modeled on
PlayStation user selection: at boot the console asks **who is using it**, and a
player can **sign in to an existing user**, **add a new user with no
restrictions**, or **use Guest**. Saves, cache, screenshots, and per-user shell
settings are isolated per user using the path-scoped approach already assessed:
one `playos-game` Linux identity, a `PLAYOS_PROFILE_ID` environment, and
profile-scoped Landlock allowlists.

**Primary outcome:** the shell opens a user picker on every normal boot; A on a
user tile signs that user in (no password/PIN — local profiles are an
organization boundary, not a security boundary), "Add User" creates unlimited
local users through the OSK with a name and colour, and "Guest" starts a
temporary session whose data is erased when it ends. The game library stays
shared; a game built for the current MVP runs unchanged and writes into the
active user's storage; the pre-profile `/data/saves` + `/data/screenshots`
layout and the combined shell settings store are migrated into a `default`
profile (`Player 1`) on first boot.

**Status:** ✅ Complete (2026-12-15) — host, QEMU and ROG Ally validated; dev companion updated profile-aware.

**Sequencing:** Lane C1; gates Sprint 25 (`linked_account_id`, `/data/profiles/<id>/auth/`).
Consumes the completed Media Bar shell (S28–S29), the S37 settings store and
the S38 screenshot gallery. No compositor or game-ABI change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-init playos-platform-api \
  playos-runtime playos-shell playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, [runtime-ipc.md](../runtime-ipc.md)
(control-socket framing + the new profile messages), [Sprint-37](Sprint-37.md)
(settings store), [Sprint-38](Sprint-38.md) (screenshots/gallery), and
[security-model.md](../security-model.md) §5/§7. In code, start at:

- `playos-init/src/mount.c` (`playos_data_create_dirs`, boot ordering),
  `src/supervisor.c` (game env), `src/security/landlock.c` (path builder),
  `src/ipc_handler.c` (message dispatch), `ipc/ipc.h` (message type constants).
- `playos-platform-api/src/playos_storage.c` (path construction).
- `playos-runtime/src/trusted_control.c` (control-socket client wrappers).
- `playos-shell/include/shell.h` (`enum playos_screen`, `struct playos_shell`),
  `src/main.c` (boot sequence, screenshots, status bar), `src/media_bar.c` +
  `src/screen_system.c` (System column), `src/settings.c/.h` (settings store),
  `src/screen_gallery.c` (gallery dir), `src/screen_network.c` (system OSK
  pattern: `playos_input_request_text` / `playos_input_poll_text`).

### State of the world (2026-12-15 — authoritative)

- The shell is the **raylib Media Bar** (S28–S29). LVGL is overlay-only; do not
  use the retired Sprint-18 `theme`/`screen_home`/`screen_settings` model.
- Shell screens are `SCREEN_HOME` (Media Bar), `SCREEN_GAME_DETAIL`,
  `SCREEN_SETTINGS`, `SCREEN_ABOUT`, `SCREEN_TIME`, `SCREEN_GALLERY`,
  `SCREEN_RECOVERY`, `SCREEN_INSTALLER`. There is **no user screen yet**.
- Shell settings live in **`/data/config/settings.json`** v1 (S37): theme,
  accent, status_bar, hdmi_mode, screenshot, reduce_motion, ui_sounds,
  time_zone, favorites. It is a single combined file today.
- Screenshots are written by `main.c` (`shell_take_screenshot`) and scanned by
  `screen_gallery.c` from hardcoded **`/data/screenshots`**.
- `playos-init` already creates `/data/profiles` in
  `playos_data_create_dirs()` on every boot — directory existence is **not** a
  migration signal.
- `playos-init/src/supervisor.c` injects `PLAYOS_GAME_ID`,
  `PLAYOS_INSTALL_PATH`, `PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH`;
  `playos_storage.c` currently derives `/data/saves/<game>` and
  `/data/cache/<game>` itself from `PLAYOS_GAME_ID` (it ignores the env paths).
- `playos_security_apply_landlock(game_id)` builds `/data/saves/<game>`,
  `/data/cache/<game>`, `/data/games/<game>` via one helper
  (`ll_game_path`) and a `struct playos_landlock_paths` passed to
  `playos_landlock_apply_ruleset()`; it already documents profile scoping as a
  Sprint 21 hook.
- `screenshots`/`saves` are not profile-scoped anywhere yet; `linked_account_id`
  and `/data/profiles/<id>/auth/` are reserved by Sprint 25 and not written.
- The system OSK is reached with `playos_input_request_text()` +
  `playos_input_poll_text()` (see `screen_network.c`); the shell suspends its
  own input while the request is open.
- Media Bar System column rows today (indices 0–7): Check for Update, Apply
  Update, Restart to Apply, Install PlayOS, Screenshot toggle, About,
  Screenshots, Date & Time. Power column: Sleep, Restart, Power Off.

### Gotchas that will cost hours

1. **Migration marker, not directory check.** `/data/profiles` already exists
   on upgraded devices. Use `/data/profiles/.migrated-v1`; if the marker is
   absent, run migration even when the directory exists.
2. **The game ABI must not change.** Games keep calling
   `playos_storage_get_saves_path()` / `_cache_path()` and receive the same
   per-game directory contract; only init/libplayos derive it from the active
   profile. Never rename/remove public storage symbols.
3. **`playos_storage.c` currently ignores `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`.**
   Sprint 21 must make libplayos honour those env paths (or derive from
   `PLAYOS_PROFILE_ID`) on device — otherwise a game still reads
   `/data/saves/<id>` while init set a profile-scoped env.
4. **Same uid across profiles.** `playos-game` (1001) is shared; isolation is
   Landlock path rules + path derivation, not Unix DAC. Do not rely on
   `0700` ownership between profiles. Ensure parent dirs are traversable
   (0755) and per-game dirs are created/chowned before rules are added.
5. **Guest storage must be wiped by init, not the shell**, and only when no
   game is running: at boot, on leaving Guest, and before entering Guest (if
   the wipe fails, refuse the session). It lives at a fixed
   `/data/profiles/guest/` path.
6. **Settings store split is mandatory.** System-wide keys (`time_zone`,
   `hdmi_mode`) must not switch when a user signs in; per-user keys live in the
   profile's own settings store. Do not copy `time_zone` into profile files.
7. **Screenshots and gallery are hardcoded to `/data/screenshots`.** Both the
   capture path (`main.c`) and the gallery root (`screen_gallery.c`) must read
   the active profile's screenshots directory; migration moves the old dir to
   the default profile.
8. **ListProfiles frame budget.** Profile JSON is bounded by the 64 KiB control
   frame. With 32-byte names ~450 profiles fit; there is no product cap (no
   PIN/age/account gating). Do not add a small fixed `MAX_USERS`; parse/allocate
   on the heap (not in hot paths) or size arrays to the frame bound.
9. **Names are UTF-8 and displayed with Raylib text.** Validate bytes/control
   chars and trim whitespace; never use names as paths — ids are generated by
   init (`u<N>`) and validated against `[a-z0-9][a-z0-9._-]{0,31}`.
10. **S37 settings migration runs in the shell, not init.** Init owns the
    profile filesystem migration (saves/cache/screenshots) and the registry;
    shell owns splitting `/data/config/settings.json` into system + default
    profile stores.
11. **The boot picker must be bypassed in recovery and installer modes**
    (`PLAYOS_RECOVERY=1`, installer handoff), which never launch games. Also add
    `PLAYOS_DEBUG_SCREEN=users` so the picker can be captured without input
    injection.
12. **`playos_input_request_text()` has no prefill field** (only prompt,
    max_len, masked). Rename asks for a fresh name; Add User suggests a default
    name in the prompt (e.g. `"New user (User 2)"`).
13. **Guest is not in `profiles.json`.** Treat `"guest"` as a reserved id:
    always valid for `SetActiveProfile`, never returned in `profiles[]`,
    never create/update/delete-able.

---

## Decisions locked

1. **Path-scoped profiles** — single `playos-game` uid; isolation is
   data-path + Landlock prefix, not per-profile Unix users.
2. **Profile registry** — `/data/config/profiles.json`, owned by
   `playos-init`, atomic writes (temp + fsync + rename + dir fsync), `.bak`
   and `.bad` recovery:
   ```json
   {"v":1,"active":"default","next_id":2,
    "profiles":[
      {"id":"default","name":"Player 1","color":"blue",
       "created_at":1765800000,"linked_account_id":null}]}
   ```
   `active` is the last signed-in profile (`"guest"` allowed); `next_id`
   monotonically allocates `u<N>` ids and is never reused after deletion.
   `guest` is implicit and never stored in `profiles[]`.
3. **Ids, names, colours:** `id` is generated by init (`default` for migration;
   `u<N>` for created users) and validated by `[a-z0-9][a-z0-9._-]{0,31}`.
   `name` is 1–32 UTF-8 bytes after trimming leading/trailing whitespace, with
   no control characters; duplicate names are allowed. `color` is one of
   `blue`, `teal`, `amber`, `violet`, `red`, `green`, `pink`, `slate`.
   `created_at` is Unix seconds. `linked_account_id` is nullable and no Sprint
   21 code writes it (preserved across update/rename).
4. **No restrictions on users** — no product cap on the number of local users,
   no PIN/password, no parental/age controls, no account/network requirement,
   and no restriction on who can add or remove users. The only limits are
   validation and the 64 KiB IPC frame budget. "Login" in PlayOS v1 means
   selecting a local profile; PlayOSUniverse account linking is Sprint 25.
5. **PlayStation-style user selection at boot.** Normal boot (not recovery /
   installer) lands on a new `SCREEN_USERS` picker: title
   **"Who's using this console?"** with a scrollable tile grid of local users
   (name, colour chip/initial, last-used marker) plus two fixed tiles:
   **Guest** and **Add User**. **A** on a local user signs in (no
   credentials); **A** on Guest starts a temporary session; **A** on Add User
   opens name entry + colour choice. **X** on a local user opens Manage
   (Rename, Change Colour, Delete). B backs out of sub-menus; the picker
   itself has no back action. The previously active user is highlighted.
6. **Guest is ephemeral.** Implicit id `guest`, separate storage under
   `/data/profiles/guest/`, default settings each session, saves are erased
   when the guest session ends. Init wipes `/data/profiles/guest/` at boot
   (before the picker), when switching away from Guest, and immediately before
   entering Guest (wipe failure → `SetActiveProfile` returns `io`). Guest
   cannot be renamed, recoloured, deleted, or account-linked.
7. **Switch user / Log Out while signed in** are Media Bar System rows
   (index 8 **"Switch User"** and index 9 **"Log Out"**, value = active user
   name). Both open the same picker with the current user highlighted;
   Switch User keeps the session if B cancels, while Log Out flushes settings,
   clears the signed-in state and forces the picker (B does nothing).
   Selecting a user signs in immediately (flush old profile settings →
   `SetActiveProfile` → load new settings → return to Home/Games). The status
   bar's right zone shows the active user's name/colour in Full mode.
8. **Picker power menu (PS5-style).** Pressing **START** on the user picker
   opens a Console power overlay with **Rest Mode**, **Restart** and
   **Turn Off**. Rest Mode requests `Suspend`; Restart and Turn Off ask for
   confirmation (A Confirm / B Cancel) and send `Reboot` / `Shutdown` after
   flushing settings. The picker footer always shows `START: Power`.
9. **Manage/delete.** Rename and recolour on any local user; Delete opens a
   confirm with two choices: **Delete user and erase data** (`delete_data:true`,
   removes registry entry and `/data/profiles/<id>/`) or **Remove user only**
   (`delete_data:false`, removes registry entry, leaves the directory for
   manual recovery, logged). Deleting the active user is allowed when no game
   is running; init selects the fallback `default` if present, else the first
   remaining local user, else `guest`, and returns the new active id.
10. **Settings split (S37-compatible).**
   - **Per-user store:** `/data/profiles/<pid>/settings/settings.json`, schema
     v1 keys `v`, `theme`, `accent`, `status_bar`, `screenshot`,
     `reduce_motion`, `ui_sounds`, `favorites` (S36/S37 defaults).
   - **System store:** `/data/config/settings.json`, schema v1 keys `v`,
     `time_zone`, `hdmi_mode`, `brightness` (0–100, optional), `volume`
     (0–100, optional; default 70) (unknown keys preserved). Date & Time,
     Display → HDMI, display brightness and the hardware volume keys write
     only the system store; brightness/volume are restored at shell startup.
   - Shell owns both stores. `settings_init("/data/config")` selects the system
     store; new `settings_set_profile(const char *profile_id)` points the
     per-user store at `/data/profiles/<pid>/settings`. On sign-in/switch:
     `settings_flush_now()` → `settings_set_profile(new)` → load/apply the new
     user's keys; system keys stay applied. Guest starts from defaults and
     still writes to its own path for the session.
   - Migration: on first profile load with no profile store, copy the per-user
     keys from the existing combined `/data/config/settings.json` (or legacy
     one-value files via S37 migration) into the default profile store, then
     rewrite the system store with only system keys.
11. **Screenshots per user.** Capture writes to
    `/data/profiles/<active>/screenshots/playos-<epoch>.<ms>.png` (via a new
    `playos_storage_get_screenshots_path()` helper); the S38 gallery scans the
    active profile's directory and rescans when the profile changes. Capture
    uses the profile active at capture time (a snapshot initiated during the
    picker cannot happen because the picker is modal).
12. **Boot registry resolution.** Init resolves active = `registry.active` if
    valid (`guest` or an existing local id), else `default` if present, else
    the first local user, else `guest`; it persists the resolved value on
    first write. Init uses this active profile for game env/Landlock at launch.
    The shell still shows the picker on every normal boot; games cannot launch
    until the user selects a tile.
13. **Account link reserved** — `linked_account_id` stays null; nothing writes
    it in this sprint.
14. **Factory reset** clears `/data/profiles` and `/data/config/profiles.json`
    (and the migration marker) so the next boot re-provisions a clean default
    user.

---

## Design

### Storage layout

| Data | Path | Owner / notes |
|---|---|---|
| Profile registry | `/data/config/profiles.json` | init; atomic, 0644 root:root |
| Saves | `/data/profiles/<pid>/saves/<game-id>/` | per game dir 0700 uid 1001 |
| Cache | `/data/profiles/<pid>/cache/<game-id>/` | per game dir 0700 uid 1001 |
| Screenshots | `/data/profiles/<pid>/screenshots/` | shell |
| Per-user settings | `/data/profiles/<pid>/settings/settings.json` | shell |
| System settings | `/data/config/settings.json` | shell (`time_zone`, `hdmi_mode`) |
| Future account auth | `/data/profiles/<pid>/auth/` | reserved, empty in this sprint |
| Game installs | `/data/games/` | shared, unchanged |
| Library metadata | `/data/config/` (playtime, etc.) | unchanged |
| Wi-Fi / network config | `/data/config/network/` | system-wide, unchanged |
| Logs | `/data/log/` | system-wide |

Profile directories: `/data/profiles/<pid>` is `0755 root:root`; `saves/` and
`cache/` are `0755 root:root`; each per-game dir is `0700
playos-game:playos-game` created before the Landlock rules are added.
`/data/profiles/.migrated-v1` marks migration complete.

### Profile lifecycle

```text
normal boot
  init: migrate (marker) -> load registry -> resolve active -> wipe guest dir
  shell: start -> ListProfiles -> SCREEN_USERS ("Who's using this console?")
          ├─ A user tile      -> SetActiveProfile(id) -> load profile settings -> SCREEN_HOME
          ├─ A Guest tile     -> SetActiveProfile("guest") -> defaults -> SCREEN_HOME
          ├─ A Add User tile  -> OSK name -> colour -> CreateProfile -> SetActiveProfile -> SCREEN_HOME
          └─ X user tile      -> Manage: Rename | Change colour | Delete (confirm)
signed in
  System row "Switch User" -> SCREEN_USERS (current highlighted) -> switch / cancel (B)
game launch
  init: env + Landlock from active profile; library shared
```

### Launch environment (game ABI unchanged)

`playos-init/src/supervisor.c` keeps injecting `PLAYOS_GAME_ID`,
`PLAYOS_INSTALL_PATH`, `PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH` and adds
`PLAYOS_PROFILE_ID`:

```sh
PLAYOS_PROFILE_ID=<pid>
PLAYOS_SAVE_PATH=/data/profiles/<pid>/saves/<game-id>
PLAYOS_CACHE_PATH=/data/profiles/<pid>/cache/<game-id>
PLAYOS_INSTALL_PATH=/data/games/<game-id>
```

`libplayos` storage rules:

- `playos_storage_get_saves_path()` / `_cache_path()` return
  `PLAYOS_SAVE_PATH` / `PLAYOS_CACHE_PATH` when set; otherwise derive
  `<storage_root>/profiles/<PLAYOS_PROFILE_ID or "default">/{saves,cache}/<game>`
  on device (stub backend uses its XDG root with the same layout).
- Existing symbols keep names/semantics; additively add:
  ```c
  const char *playos_storage_get_profile_id(void);            /* PLAYOS_PROFILE_ID or NULL */
  int playos_storage_get_profile_dir(const char *profile_id,  /* validates id; no traversal */
                                     char *out, size_t outsz);
  const char *playos_storage_get_screenshots_path(void);      /* active profile screenshots dir */
  ```
  `playos_storage_get_profile_dir()` returns
  `<storage_root>/profiles/<id>` for a valid id and `-1` for invalid/overflow.
- Landlock: `playos_security_apply_landlock(const char *game_id, const char *profile_id)`
  builds `/data/profiles/<pid>/{saves,cache}/<game-id>` through the data-driven
  path helper, ensures the profile dirs and per-game dirs exist/chowned, and
  adds only those two directories (plus the unchanged shared allowlist:
  `/data/games/<game>`, `/tmp`, `/run/playos`, `/lib`, `/usr/lib`, device
  paths, `/etc`, ALSA). The profile root and other profiles are never added.
  Callers pass the active profile resolved by init at launch time.

### Profile registry and migration

**Registry operations** (`playos-init/src/profile.c/.h`, owned by init):

- `playos_profiles_boot()`: if `/data/profiles/.migrated-v1` is absent, run
  migration; then load/validate `profiles.json` (recover `.bak`, quarantine
  corrupt to `.bad`, otherwise synthesize a default registry), resolve active,
  ensure profile dirs exist, and wipe `/data/profiles/guest/`.
- Message handlers implement: list, create (`name`/`color` validation, allocate
  `next_id`, write registry), update (name+color, preserve id/created_at/
  linked_account_id), delete (`delete_data` choice, fallback active selection,
  reject while a game is running), set-active (validate id or `guest`, reject
  while a game is running, wipe guest on leave/enter, persist, update in-memory
  active).
- Every registry mutation writes atomically: temp file → `fsync` → `rename` →
  `fsync(dir)`; keep a `.bak`; parse bounded (file ≤ 64 KiB).

**One-time migration (idempotent, rename-only on the same filesystem):**

1. Marker `/data/profiles/.migrated-v1` exists → skip.
2. Create `/data/profiles/default/{saves,cache,screenshots,settings}`.
3. For each of `saves`, `cache`, `screenshots`: if `/data/<kind>` exists,
   move it to `/data/profiles/default/<kind>` (`rename`; if the target exists,
   merge entries individually, preserving existing targets and logging
   conflicts). If source is absent, create the empty target. On any failure,
   log, leave the marker unwritten, and abort before touching `/data/games` so
   the next boot retries; never delete data.
4. Write `profiles.json` with `default` (`name:"Player 1"`, `color:"blue"`,
   `created_at:now`, `linked_account_id:null`), `active:"default"`,
   `next_id:2`; unless a valid registry already exists (e.g. retry).
5. Write the marker last (atomic temp+rename+fsync). A second boot is a no-op.
   Fresh installs take the same path with empty sources.

Shell-side settings migration: when the shell first enters the default profile
with no `/data/profiles/default/settings/settings.json`, split the existing
combined store as described in decision 9, then write the profile store and
the slimmed system store atomically. If both are absent, use S37 defaults.

### Trusted IPC

Canonical framing (`playos-init/ipc/ipc.h`, `SOCK_SEQPACKET`, `"PLOS"`, JSON
`"v":1`). All messages are shell → init requests with a same-connection reply;
errors use `ProfileError`. Full wire contract is in
[runtime-ipc.md](../runtime-ipc.md#local-user-profiles-sprint-21); summary:

| Message | Request | Reply |
|---|---|---|
| `ListProfiles` | `{}` | `ProfilesReport {active, profiles[]}` (guest implicit) |
| `CreateProfile` | `{name, color}` | `ProfileCreated {profile}` |
| `UpdateProfile` | `{id, name, color}` | `ProfileUpdated {profile}` |
| `DeleteProfile` | `{id, delete_data}` | `ProfileDeleted {id, active}` |
| `SetActiveProfile` | `{id}` | `ActiveProfileChanged {active}` |

`ProfileError` reasons: `not_found`, `invalid_name`, `invalid_color`,
`invalid_id`, `reserved_id`, `game_running`, `io`. `StatusReport` gains an
optional additive `"profile_id"` field. `playos-runtime` adds matching
`playos_trusted_*` wrappers (one per message) built on the existing
`send_and_recv()` helper. Trusted-socket auth (GID 1000, uid 0) is unchanged;
games cannot reach these messages.

### Shell UI

- **`SCREEN_USERS`** (new `src/screen_users.c`): rail-less boot screen, same
  visual language as the picker/recovery screens (theme applied from the
  system store while no profile is loaded; Full/Compact status bar as
  configured, or hidden on the picker — keep the theme background and a simple
  header). Tiles: colour chips/initials, name, a "last used" ring on
  `active`; scrolling/paging when the list exceeds the visible grid (supports
  unlimited users). Fixed **Guest** tile with hint "Temporary — data is erased
  when you leave", and **Add User** tile.
- **Sign in:** A on local user → `SetActiveProfile`; on success flush current
  settings and load that profile's settings, set the shell's active profile
  state, switch to `SCREEN_HOME` (Media Bar Games). A on Guest → same with
  `guest`; initialise defaults (do not load stale guest settings after a
  wipe). Failure shows a toast and stays on the picker.
- **Add User:** A opens `playos_input_request_text({prompt:"User name",
  max_len:32, masked:0})`; shell suspends own input while the OSK is open (as
  `screen_network.c` does); on commit trim/validate locally, then show a
  4×2 colour palette (D-pad to pick, A confirm, B cancel/back to name). Send
  `CreateProfile {name, color}`; on `ProfileCreated`, send `SetActiveProfile`
  and enter Home. Pre-suggest a default name in the prompt (e.g. `User N`).
  Cancel at any step returns to the picker.
- **Manage (X):** manage overlay listing Rename, Change colour, Delete.
  Rename reopens the OSK (prompt "Rename user", max_len 32) and sends
  `UpdateProfile` with the current colour; Change colour opens the palette and
  sends `UpdateProfile` with the current name; Delete opens a confirm modal
  with **Delete user and data** / **Remove user only** / Cancel and sends
  `DeleteProfile`. After delete, refresh from `ListProfiles` and update the
  highlighted tile to the returned `active`.
- **Switch User:** add Media Bar System row index 8 **"Switch User"** (value =
  active user name, colour chip); `screen_system_activate` opens
  `SCREEN_USERS` with `from_switch=1`. B returns to Home without switching.
  Selecting a different user switches settings and returns to Home.
- **Boot wiring:** normal boot keeps the existing window/input/trusted
  registration sequence, then calls `shell_switch_screen(s, SCREEN_USERS)`
  instead of Home; recovery and
  installer paths keep their current entry screens. `PLAYOS_DEBUG_SCREEN=users`
  forces the picker for capture/tests. Add `screen_users_enter/update/draw` to
  the main-loop switches and `shell_switch_screen`.
- **Settings integration:** extend `settings.c/.h` with the two-store split and
  `settings_set_profile()`; extend `settings_load()`/`settings_apply()` to
  load system + profile keys and `settings_capture()`/`settings_flush()` to
  write each to its own file. On sign-in/switch call
  `settings_flush_now(s)` before changing the profile path. Keep the S37 atomic
  write/backup/corrupt behavior and extend `test_settings.c` (temp dirs for
  both stores).
- **Screenshots/gallery:** `shell_take_screenshot()` writes to
  `playos_storage_get_screenshots_path()` (mkdir best-effort, path buffer sized
  accordingly); `screen_gallery.c` uses the active profile directory (via the
  same helper) and rescans on enter; log the path.
- **Status bar:** in Full mode add the active user name (and colour) to the
  right-zone group; omit in Compact/Off. While on `SCREEN_USERS` before sign-in
  show the active/highlighted user name or "Guest".

### Legacy compatibility

- Unmodified MVP games: same binary, same `libplayos` calls; init points the
  env at the profile, and `playos_storage_*()` returns the profile paths.
- Old `/data/saves`, `/data/cache`, `/data/screenshots` are moved once into
  `default`; nothing reads the old paths after migration.
- Old combined settings.json still parses; split happens on first profile load.
- `/data/games` and library discovery (`screen_library.c`) are untouched.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | New `src/profile.c/.h` (registry, validation, migration, guest wipe); `src/init.h` state (`active_profile`, helpers); `src/mount.c` boot hook after data dirs; `src/supervisor.c` profile env + Landlock arg; `src/security/landlock.c/.h` profile path builder + `apply_landlock(game, profile)`; `ipc/ipc.h` message types + `src/ipc_handler.c` handlers and `FactoryReset` profile wipe; `tests/host/test_profiles.c`, extend `tests/host/test_security.c`/landlock path test |
| `playos-platform-api` | `src/playos_storage.c` + `include/playos/playos_storage.h`: honour `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`, derive profile paths, add `get_profile_id`, `get_profile_dir`, `get_screenshots_path`; `tests/` storage path tests; platform-api.md §5.5 + env docs |
| `playos-runtime` | `src/trusted_control.c` + `include/playos-runtime/trusted_control.h`: `ListProfiles`/`CreateProfile`/`UpdateProfile`/`DeleteProfile`/`SetActiveProfile` wrappers; `tests/test_trusted_control.c` |
| `playos-shell` | New `src/screen_users.c/.h` (picker, Add User OSK+colour, Manage, Delete confirm); `include/shell.h` `SCREEN_USERS` + profile state; `src/main.c` boot picker, debug screen, screenshot path, status bar user; `src/settings.c/.h` profile/system store split + `settings_set_profile`; `src/media_bar.c` + `src/screen_system.c` Switch User row (index 8); `src/screen_gallery.c` active profile dir; `tests/test_settings.c` split/migration/switch tests, optional `tests/test_users.c`; CMake updates |
| `playos-refdistro` | `versions.lock` pin bumps only; image/defconfig unchanged (profiles are runtime state; init already creates `/data/profiles`) |
| `playos-spec` | This sprint; `runtime-ipc.md` profile messages; `playos-shell-spec.md` user selection/settings/screenshots; `platform-api.md` §5.5; `security-model.md` §5/§7 paths; `architecture.md` + `partition-layout.md` data layout; `post-mvp.md`/`roadmap.md`/`SUMMARY.md` status |
| `playos-memorymap` | STATUS row/next-up update at close-out; add a gotcha if the migration-marker trap bites |

## Paste-ready agent prompt

```text
You are implementing Sprint 21 — Multiple Local User Profiles on PlayOS.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-21.md,
runtime-ipc.md (Local user profiles section), Sprint-37.md, and the State of
the world section. Then read playos-init/src/mount.c, supervisor.c,
security/landlock.c, ipc_handler.c, ipc/ipc.h; playos-platform-api/src/
playos_storage.c; playos-shell/src/main.c, settings.c/.h, media_bar.c,
screen_system.c, screen_gallery.c, screen_network.c (OSK pattern).

WORK ISOLATED: playos-init, playos-platform-api, playos-runtime, playos-shell
and playos-spec/playos-refdistro pins only. Do not change the public game ABI.
Do not rewrite game storage paths outside libplayos; games stay unchanged.

DELIVERABLE: PlayStation-style boot user picker ("Who's using this console?")
with unlimited Add User (OSK name + colour), sign in to an existing user, and
ephemeral Guest; Manage (rename/recolour/delete with data choice); Switch User
in System; per-profile saves/cache/screenshots/settings; system vs profile
settings split; profile-scoped env + Landlock; one-time migration using the
.migrated-v1 marker; host tests; on-device evidence per the Acceptance Criteria.
Follow the Agent Task Breakdown and record evidence in the Result section.
```

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S21-T1 | Implementation-ready spec (this doc + runtime-ipc/shell/platform-api/security/architecture alignment) | `playos-spec` | done |
| S21-T2 | Profile registry, boot migration (`.migrated-v1`), active selection, guest wipe, IPC handlers + `ipc.h` types | `playos-init` | done — host tests |
| S21-T3 | Profile-scoped launch env + Landlock path builder + host Landlock probe test | `playos-init` | done — host Landlock probe |
| S21-T4 | Trusted-client wrapper functions for profile IPC | `playos-runtime` | done — fake-server test |
| S21-T5 | Profile-aware storage paths + additive helpers (`get_profile_id`, `get_profile_dir`, `get_screenshots_path`) | `playos-platform-api` | done — host tests |
| S21-T6 | Shell user picker/Add User (OSK + colour)/Manage/Switch User, settings store split + profile switch, screenshots/gallery path | `playos-shell` | done — host tests + build |
| S21-T7 | Host/QEMU/on-device validation matrix: boot picker, unlimited users, guest wipe, save/settings/screenshot isolation, migration idempotence, game ABI regression, Landlock probe | all | done — QEMU 38/38; Ally 49/49 |
| S21-T8 | Docs close-out + result evidence + version pins + STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. **Migration:** on first boot after upgrade, `/data/saves`, `/data/cache`,
   and `/data/screenshots` move into `/data/profiles/default/` and the combined
   settings file splits into system + default profile stores; a second boot is
   a no-op; an injected failure leaves the marker unwritten and the next boot
   completes without data loss; `/data/games` is never touched.
2. **Boot picker:** normal boot shows "Who's using this console?" with every
   local user, Guest and Add User; recovery and installer boots bypass it; the
   last-used user is highlighted.
3. **Sign in existing user:** A on a local user sets it active and enters the
   Media Bar; no password/PIN prompt; selected profile's theme/accent/status
   bar/screenshot/reduce-motion/UI-sounds/favourites are applied.
4. **Add user (no restrictions):** Add User collects a name via the OSK and a
   colour, creates `u<N>`, signs the user in; at least 40 users can be created
   (protocol budget, no product cap); duplicate names allowed; no PIN, age,
   parental, account, or network restriction; empty/overlong/control-only names
   and unknown colours are rejected with `ProfileError`; ids are never reused.
5. **Guest:** selecting Guest enters a fresh session with default settings; its
   saves/cache/screenshots/settings are wiped when leaving Guest and at the next
   boot, so a second Guest session sees none of the first; Guest cannot be
   renamed/recoloured/deleted/linked.
6. **Manage:** X on a local user supports rename, recolour, and delete with
   "erase data" vs "remove user only"; deleting the active user selects a valid
   fallback active id and returns it; guest operations are rejected; switching
   users while a game is running is rejected (`game_running`).
7. **Isolation:** launching the same game under two profiles produces disjoint
   saves, cache, screenshots, and settings; the game library is identical and
   `/data/games` is shared.
8. **Game ABI regression:** an unmodified MVP/sample game binary runs with no
   recompilation; `PLAYOS_PROFILE_ID` is in its env; its
   `playos_storage_get_saves_path()`/`_cache_path()` return the active
   profile's paths and writes land there.
9. **Landlock:** the launch ruleset allows only the active profile's
   saves/cache paths; a probe write from the game to another profile's
   `/data/profiles/<other>/...` is denied (`EACCES`) and logged; host test
   covers the same ruleset with temp dirs.
10. **Settings split:** switching users changes theme/accent/status bar/
    screenshot/reduce motion/UI sounds/favourites immediately; `time_zone` and
    `hdmi_mode` stay system-wide and unchanged across switches; S37 atomic
    save/backup/corrupt recovery still passes.
11. **Switch User:** System column shows "Switch User" with the active name;
    opening it shows the picker with the current user highlighted; B returns
    without changing user; status bar shows the active user name/colour in Full
    mode.
12. **Docs/spec:** `linked_account_id` exists as a nullable field and nothing
    writes it; runtime-ipc, shell-spec, platform-api, security-model,
    architecture, partition-layout, post-mvp, roadmap and SUMMARY are updated;
    pins bumped; STATUS updated; evidence (host test logs, QEMU/device
    screenshots of picker/Add User/Manage/Guest, save-isolation and Landlock
    probe logs) recorded in the Result section.

## Test Strategy

- **Host — `playos-init` (`tests/host/test_profiles.c`, extend
  `test_security`):** registry parse/serialize/atomic write, `.bak`/`.bad`
  corrupt recovery, validation (names/colours/ids/traversal), create/update/
  delete/active rules, `next_id` monotonicity, duplicate names, >40 profiles,
  64 KiB boundary error, linked_account_id preservation, guest wipe helper,
  migration on temp tree (fresh, existing `/data/profiles` without marker,
  rerun no-op, partial-failure resume, conflict merge, existing registry retry);
  Landlock ruleset child test: active path writable, other-profile path and
  profile root denied (skip with explicit log if kernel lacks Landlock).
- **Host — `playos-platform-api`:** env-driven save/cache paths, fallback
  derivation from `PLAYOS_PROFILE_ID`, `get_profile_id`, `get_profile_dir`
  (`../`, empty, >32, reserved chars rejected), `get_screenshots_path`, games
  ABI symbols unchanged (stub backend tests).
- **Host — `playos-runtime`:** wrapper request/reply round-trip against a fake
  control server for each profile message (including `ProfileError`).
- **Host — `playos-shell`:** extend `test_settings` for system/profile split,
  combined-file migration, profile switch flush/apply, missing/corrupt
  profile store recovery, guest defaults; optional helpers for user list/name
  validation. `ctest` must stay green.
- **QEMU:** build the QEMU image and boot with (a) a pre-seeded legacy `/data`
  layout to verify migration + picker, (b) `PLAYOS_DEBUG_SCREEN=users` for
  picker capture; create/switch/guest and launch a sample under two users,
  inspect save directories/logs.
- **On device (ROG Ally):** full acceptance matrix above with screenshots
  (picker, Add User OSK/colour, Manage/delete confirm, Guest warning),
  Landlock denial probe log, unmodified sample game launch under two users,
  and a reboot proving active/last-used + settings persistence. Record
  evidence in the Result section; do not claim device checks until observed.

## Result — 2026-12-15

**Implemented on host; device/QEMU validation (S21-T7) and close-out (S21-T8) remain.**

- `playos-init`: `profile.c/.h` registry + validation + atomic save/`.bak`/`.bad`,
  `.migrated-v1` migration (saves/cache/screenshots into `default`, conflict
  preservation, marker last, retry), guest wipe, profile dirs; profile IPC
  handlers (`ListProfiles`, `CreateProfile`, `UpdateProfile`, `DeleteProfile`,
  `SetActiveProfile`) + `ipc.h` type constants; `StatusReport.profile_id`;
  FactoryReset wipes profiles; `PLAYOS_PROFILE_ID`/profile save+cache env;
  Landlock path builder `/data/profiles/<pid>/{saves,cache}/<game>`.
  Host tests: `profiles` suite (validation, roundtrip/backup, JSON,
  migration/idempotence/conflict/failure-resume, guest wipe) and extended
  `security` Landlock probe (other-profile path denied) — 10/10 ctest.
- `playos-platform-api`: env-honoring + profile-derived save/cache paths;
  additive `get_profile_id`, `get_profile_dir`, `get_screenshots_path`.
  Host tests: 6/6 (`test_storage`, `test_storage_profile`, `test_storage_env`
  plus existing shim/power/gamepad).
- `playos-runtime`: five `playos_trusted_*profile*` wrappers + JSON escaping;
  fake-server round-trip test (2/2 ctest).
- `playos-shell`: `SCREEN_USERS` picker with local users/Guest/Add User
  (OSK + 8-colour palette, unlimited, no restrictions), Manage (rename/recolour/
  delete with data choice), System → Switch User row, status bar user chip,
  profile-scoped screenshots/gallery, settings store split
  (`/data/config/settings.json` system; `/data/profiles/<pid>/settings/settings.json`
  per-user, with combined-file migration and profile switching); shell builds
  clean and tests pass 6/6 (expanded `test_settings` split/switch/guest cases).
- Spec/docs: runtime-ipc, shell spec, platform-api, security-model,
  architecture, partition-layout, post-mvp, roadmap updated.

### Validation evidence (2026-12-15)

- **Host:** `playos-init` 10/10 (`profiles` + extended `security` Landlock
  probe), `playos-platform-api` 6/6, `playos-runtime` 2/2, `playos-shell` 6/6,
  devd `devd-util` 1/1.
- **QEMU (`output/qemu`, new components):** seeded legacy `/data` (saves, cache,
  screenshots, combined settings, debug screen `users`) and ran 38/38 checks:
  migration marker + moves + `/data/games` untouched; combined settings split
  (system `hdmi_mode`/`time_zone` vs default profile keys); picker log
  `picker: 1 local user(s), active default`; IPC `ListProfiles`,
  `CreateProfile` u2/u3 (duplicate name allowed), invalid name/colour errors,
  `UpdateProfile`, `DeleteProfile` (data erase), `SetActiveProfile`, guest wipe
  on leave/re-entry; probe game saw `PLAYOS_PROFILE_ID`,
  `/data/profiles/<pid>/saves|cache/<game>` and wrote disjoint saves under u2
  and default. QEMU's kernel logs `Landlock unsupported`, so the cross-profile
  EACCES assertions were skipped there (host Landlock test + Ally cover them).
- **ROG Ally (`dev-s21-20261215c`, slot B, `/init` + shell hashes matched the
  build; `PLAYOS_SPEC_COMMIT=b07b990`, `PLAYOS_SHELL_COMMIT=0327753`):**
  49/49 on-device checks. Pre-update saves (`com.playos.sample-background-scrolling`,
  `local.galaga`, `com.playos.sample-bunnymark`) and screenshots moved into
  `/data/profiles/default/`; `/data/saves` and `/data/screenshots` gone; old
  combined settings split preserving `theme=midnight`, `status_bar=off`,
  `ui_sounds=false`, `time_zone=Europe/Athens`; picker boot log
  `picker: 2 local user(s), active u2`; IPC create/update/delete/duplicate/
  invalid/guest-wipe all passed; probe game under u2 showed
  `profile=u2`, profile save/cache paths, **Landlock `other_profile_write=DENIED
  errno=13` and `config_read=DENIED errno=13`**, default save untouched; the
  unmodified `com.playos.sample-rotating-squares` binary ran under both u2 and
  default with disjoint save dirs; reboot preserved `active=u2` and the picker
  selected it. With virtual input, sign-in (`signed in as Alexandra (u2)`),
  Home with the status-bar user chip, Add User OSK (`User name` + keyboard),
  Manage modal (`Rename` / `Change colour` / `Delete`), and System →
  `Switch User` (`Alexandra`) were captured as 1920×1080 PNGs (`ally-01`…
  `ally-10` in `/tmp/s21`, OCR-verified).
- **Dev companion (regression fixed):** `playos-devd` screenshots/stream now
  scan `/data/profiles/*/screenshots` (plus legacy `/data/screenshots`),
  `download` resolves by filename, `config get/set` targets the active profile
  store (system `hdmi_mode` stays in `/data/config/settings.json`), `status`
  reports `profile {id,name,color,guest}`, and `doctor` includes a `profile`
  check. Verified on the Ally: `status` → `profile: u2/Alexandra/violet`;
  `doctor` → `profile ok: active Alexandra (u2)`; `config set theme dark`
  wrote `/data/profiles/u2/settings/settings.json` only; `shot` returned a
  1920×1080 PNG. `playos-dev` suites (`display` signs in after restart, `smoke`
  captures the picker) and the `rogallydeveloper` skill document the picker,
  default `Player 1` user, profile paths and virtual-pad X/Y mapping.
- **Cleanup:** test probe game/user/settings removed; device restored to
  `active=default`, profile `Player 1` (blue), picker with 1 user; input
  destroyed; shell restarted cleanly. The image rebuild for the devd/status
  follow-up is `dev-s21-20261215c`; the final spec close-out pin is recorded in
  `versions.lock` for the next build.

## Risks

| Risk | Mitigation |
|---|---|
| Migration loses saves | Rename-only on the same filesystem; marker written last; retry on failure; merge conflicts conservatively; test failure injection |
| Existing `/data/profiles` fools migration | Marker file `.migrated-v1` is the only skip condition; test explicitly |
| Game ABI break | Additive API only; init sets env; libplayos honours env paths; re-run MVP samples unchanged |
| Landlock over/under-restricts | Profile prefix passed from launch-time variables; per-game dirs created/chowned before rules; probe test allowed vs other profile |
| Settings split loses preferences | One-way split with S37 parser/atomic writer; combined file read first; system keys untouched on switch; temp-dir tests |
| Guest data leaks | Init wipes at boot, on leave, and before enter; refuse enter if wipe fails; modal picker prevents launch during switch |
| Shell UI churn / no input injection | Build on Media Bar visual language; `PLAYOS_DEBUG_SCREEN=users` capture; devd input injection where available |
| Unlimited users outgrow frame/UI | Heap-parsed registry, scrollable tile grid, explicit `ProfileError` on >64 KiB reply; tested with >40 profiles |
| OSK unavailable on a build | Same fallback pattern as network passphrase; Add User reports "On-screen keyboard unavailable" and returns to picker |
| Name encoding/rendering | Bound to 32 UTF-8 bytes, reject control chars, trim; names never used as paths (ids generated) |
