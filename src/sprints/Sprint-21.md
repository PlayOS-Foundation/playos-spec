# Sprint 21 — Multiple Local User Profiles (implementation)

**Goal:** Implement console-style **local user profiles** on PlayOS: multiple
on-device users whose saves, cache, settings, and screenshots are isolated from
each other, exactly like PlayStation local profiles — using the path-scoped
approach already assessed: one `playos-game` Linux identity, a
`PLAYOS_PROFILE_ID` environment, and profile-scoped Landlock allowlists.

**Primary outcome:** at boot the shell shows a profile picker; selecting a
profile (or Guest) gives that user their own saves/screenshots/settings while
the game library stays shared; a game built for the current MVP runs unchanged
and writes into the active profile's storage; and the pre-profile `/data/saves`
layout is migrated to a `default` profile on first boot.

**Status:** 🟡 Specified (2026-09-27) — implementation not started.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-init playos-platform-api \
  playos-shell playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the prior assessment below, `playos-platform-api/src/playos_storage.c`
(path construction), `playos-init/src/supervisor.c` (game env + Landlock
construction), `playos-shell/src/main.c` (screen state machine) and
`screen_home.c`/`screen_settings.c` (where picker/settings live), and the
Sprint 12 sandbox notes in `security-model.md`.

### Prior assessment (2026-09-26, condensed — still authoritative)

- **Verdict:** feasible; moderate effort; low risk. One uid + profile-scoped
  paths, layered on Sprint 12's data-driven sandbox.
- **Approach A (path-scoped) chosen over Approach B (uid-per-profile).**
- **Data isolation:** saves/cache/settings/screenshots per profile; game
  installs (`/data/games`) shared; Wi-Fi/logs system-wide.
- **Disambiguation:** "multiple local users" = console profiles, **not**
  multiple interactive Linux users (`ideas.md:104-105` stays never-planned).
- **Overload warning:** top-level `/data/profiles/` (PlayOS users) is distinct
  from a game's internal save-slot `profiles/` directory.

### Gotchas that will cost hours

1. **The game ABI must not change.** Games receive the same
   `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH` contract; only init derives them from
   the active profile. Do not rename the public storage functions.
2. **Landlock is data-driven per launch** (Sprint 12): the profile prefix is
   just another variable in the ruleset, never hard-coded.
3. **`/data/games` stays shared** — discovery (`screen_library.c`) is
   unchanged; only storage paths are profile-scoped.
4. **Migration must be atomic and idempotent** — a failed move must not
   orphan saves, and a second boot must not re-migrate into `default/` twice.
5. **Guest profile** is ephemeral-by-design v1: a fixed `guest` id whose saves
   persist or are wiped on logout — decide with the UX section below; do not
   invent a second code path.
6. **The linked-account field is reserved, not implemented** — see Part XV /
   Sprint 25; keep it nullable and empty.

---

## Decisions locked

1. **Path-scoped profiles** — single `playos-game` uid; isolation is data-path +
   Landlock prefix, not per-profile Unix users.
2. **Profile registry** — `/data/config/profiles.json` (array of
   `{id, name, color, created_at}`), owned by `playos-init`; `id` is a short
   slug (`default`, `guest`, `p1`, …).
3. **Active profile** — `playos-init` selects it at boot (last-used pointer in
   `/data/config/profiles.json`, falling back to `default`, then `guest`); the
   shell can switch via a new trusted IPC message.
4. **No PIN/password in v1** — local profiles are an organization boundary,
   not a security boundary (same uid; the security boundary remains the game
   sandbox). PIN/parental controls deferred.
5. **Per-profile settings include the Sprint 18 theme** — `settings/theme`
   (`blue`|`dark`), so each profile restyles the shell on selection.
6. **Account link reserved** — `profiles.json` carries a nullable
   `linked_account_id`; nothing writes it in this sprint.
7. **Migration** — on first boot after the upgrade, move `/data/saves/*` and
   `/data/screenshots/*` into `/data/profiles/default/`; never touch
   `/data/games`.

---

## Design

### Storage layout

| Data | Path |
|---|---|
| Profile registry | `/data/config/profiles.json` |
| Saves | `/data/profiles/<pid>/saves/<game-id>/` |
| Cache | `/data/profiles/<pid>/cache/<game-id>/` |
| Screenshots | `/data/profiles/<pid>/screenshots/` |
| Settings | `/data/profiles/<pid>/settings/` (theme, etc.) |
| Future account auth | `/data/profiles/<pid>/auth/` — reserved, empty in this sprint |
| Game installs | `/data/games/` — shared, unchanged |
| Wi-Fi / network config | system-wide, unchanged |
| Logs | `/data/logs/` system-wide |

### Launch environment (game ABI unchanged)

`playos-init` already injects game env at `supervisor.c` (the
`PLAYOS_GAME_ID`/`PLAYOS_INSTALL_PATH`/`PLAYOS_SAVE_PATH` block). This sprint:

- adds `PLAYOS_PROFILE_ID` to the env;
- derives `PLAYOS_SAVE_PATH` / `PLAYOS_CACHE_PATH` from the **active profile**
  prefix; games keep calling `playos_storage_*()` exactly as today;
- builds the Landlock allowlist with the same profile prefix (data-driven, per
  the Sprint 12 alignment).

`libplayos` storage functions are made profile-aware **additively**: existing
functions keep their names and semantics (active-profile paths), and new
`_for_profile()` variants are added for the shell's profile management. No
breaking ABI change.

### Profile lifecycle

- **Boot:** init reads `profiles.json` + last-used pointer → sets active
  profile → shell renders the profile picker on first boot or after a switch.
- **Picker (shell):** list of profiles with name + color chip + "Guest" and
  "Add profile". A = select (sends `SetActiveProfile` to init; init re-derives
  env/Landlock for the *next* game launch and tells the shell to restyle).
- **Manage:** rename, change color, delete (with "delete saves?" confirm).
- **Guest:** fixed `guest` id; v1 keeps its saves persistent (simplest, no
  data loss surprises) — revisit wipe-on-logout later.
- **Theme:** selecting a profile applies its stored theme instantly
  (`/data/profiles/<pid>/settings/theme`), the same file the Sprint 18 theme
  subsystem persists to.

### New trusted IPC

| Message | Direction | Purpose |
|---|---|---|
| `ListProfiles` / `ProfilesReport` | shell ⇄ init | Picker data |
| `CreateProfile {name, color}` / `RenameProfile` / `DeleteProfile` | shell → init | Manage |
| `SetActiveProfile {id}` | shell → init | Switch (re-derives env, restyles) |

Profiles remain a data boundary: trusted-component IPC auth (GID 1000) is
unchanged.

### Migration (one-time, idempotent)

1. If `/data/profiles/` exists → skip (marker file
   `/data/profiles/.migrated-v1`).
2. Create `default` profile; move `/data/saves` → `/data/profiles/default/saves`
   and `/data/screenshots` → `/data/profiles/default/screenshots` (rename on the
   same filesystem; no copy).
3. Write the marker; write `profiles.json`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Profile registry + boot selection, env/Landlock profile prefix, `ListProfiles`/`Create`/`SetActive` IPC, migration |
| `playos-platform-api` | Profile-aware storage paths (additive `_for_profile()` variants), `PLAYOS_PROFILE_ID` documented |
| `playos-shell` | Profile picker/switcher/manage UI, per-profile theme application |
| `playos-refdistro` | Image unchanged (profiles are runtime state) |
| `playos-spec` | This doc + post-mvp/roadmap/SUMMARY updates |

## Paste-ready agent prompt

```text
You are implementing Sprint 21 — Multiple Local User Profiles.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-21.md, then
playos-platform-api/src/playos_storage.c (path construction),
playos-init/src/supervisor.c (game env + Landlock) and the shell's screen state.

WORK ISOLATED: playos-init, playos-platform-api, playos-shell and playos-refdistro only.
Do not change the public game ABI; an MVP-built game must run unchanged.

DELIVERABLE: a boot profile picker (or Guest); per-profile saves/cache/settings/screenshots;
a shared game library; and a one-time migration of the pre-profile /data/saves layout into a
`default` profile. Follow the Agent Task Breakdown and record evidence in the Result section.
```

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S21-T1 | This spec (promote assessment → implementation) | `playos-spec` | not started |
| S21-T2 | Profile registry, boot selection, migration | `playos-init` | not started |
| S21-T3 | Profile-scoped launch env + Landlock prefix | `playos-init` | not started |
| S21-T4 | Profile IPC (`ListProfiles`, `CreateProfile`, `SetActiveProfile`, …) | `playos-init`, `playos-runtime` | not started |
| S21-T5 | Profile-aware storage paths (additive ABI) | `playos-platform-api` | not started |
| S21-T6 | Shell profile picker/switcher/manage + per-profile theme | `playos-shell` | not started |
| S21-T7 | Device validation: create/switch/delete, save isolation, game ABI regression, migration | all | not started |
| S21-T8 | Docs close-out + pins | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. First boot after the upgrade migrates existing saves/screenshots into a
   `default` profile exactly once; a second boot is a no-op.
2. The shell shows a profile picker at boot; A selects, Guest works, profiles
   can be created/renamed/deleted (with saves kept or deleted on confirm).
3. Launching the same game under two profiles produces **disjoint saves**
   (verified on-device by launching, saving, switching, and checking the other
   profile sees none of it).
4. An unmodified MVP game runs with **no recompilation** and writes into the
   active profile's paths; `PLAYOS_PROFILE_ID` is present in its env.
5. The game's Landlock allowlist contains only its active profile's paths; a
   probe write to another profile's path is denied.
6. Theme selection is per-profile: switching profiles restyles the shell to
   that profile's Blue/Dark choice.
7. `/data/games` remains shared; the library is unchanged.
8. `linked_account_id` exists as a nullable field and nothing writes it.
9. Spec result section filled; SUMMARY/roadmap/post-mvp updated; pins bumped.

## Test Strategy

- **Host:** profile registry + migration unit tests (idempotence, failure
  injection), path-derivation tests in `playos-platform-api`.
- **Device:** the acceptance matrix above; screenshot evidence per screen;
  Landlock denial probe logged.

## Risks

| Risk | Mitigation |
|---|---|
| Migration loses saves | Rename-only, same filesystem, marker file, dry-run log |
| Game ABI break | Additive API only; MVP samples re-run unchanged |
| Landlock over-restricts after switch | Ruleset rebuilt from launch-time variables; probe test |
| Shell UI churn (Media Bar, Sprint 28) | Simple list screen now; re-port when Sprint 28 lands |
