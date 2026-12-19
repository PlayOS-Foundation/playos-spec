# Sprint 78 — Stitch-to-Shell Implementation Pipeline and OpenXMB Consistency

**Goal:** Turn the manual Stitch-design translation into a repeatable, checked workflow: one
written playbook with explicit token/component/naming/asset mappings, a reusable OpenXMB screen
scaffold enforced by a wiring check, OpenXMB parity for the Stitch Settings screen, a Store
placeholder screen opened from Home, and a documented visual verification/gap register for the
remaining Stitch-only designs.

**Primary outcome:** `playos-memorymap/RECIPES/18-stitch-to-shell.md` and
`playos-shell/docs/stitch-screen-contract.md` define the canonical Stitch ↔ shell mapping and
checklist; `playos-shell/tools/check-screen-wiring.sh` fails on any unwired screen and passes on
the tree; Settings renders in the OpenXMB Kit while preserving all five tabs and behavior;
`SCREEN_STORE` is a Stitch-style placeholder opened from Home's Store tile; host tests are
18/18 with zero shell warnings and an Ally verification set exists for the implemented Stitch
screens.

**Status:** ✅ Done (2026-12-19) — T1–T5 implemented; verified on host and ROG Ally (`2f4c68b`).

**Sequencing:** Follows [Sprint 75](Sprint-75.md) (SDF primitives), [Sprint 76](Sprint-76.md)
(SVG asset cache), [Sprint 77](Sprint-77.md) (vector renderer decision) and the boot splash
(`8cc5559`). No dependency on new platform APIs. Touches `playos-shell`, `playos-spec`,
`playos-refdistro` (shell rebuild/pins at close-out) and `playos-memorymap`. No compositor,
init, runtime, platform API, SDK or vector-dependency changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-memorymap playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-shell/AGENTS.md`, `src/main.c` (screen enum, switches, debug
override, PERF scene), `src/xmb_ui.c/.h`, `src/shell_tokens.h`, `src/shell_theme.h`,
`src/screen_users.c`, `src/screen_home.c`, `src/screen_settings.c`,
`src/shell_screen_state.h`, `src/shell_svg.c`/`assets/xmb/`, `playos-memorymap/MODULES/shell/`
and `playos-memorymap/RECIPES/README.md`.

Stitch project: `projects/7127596099266794835` (“Raylib OpenGL Console Shell”). Current
screen labels: **Boot Splash, Login, Home, Game Library, Media, Store, Network, Cloud & Remote,
Wi-Fi, Downloads, Settings**, plus three alternate Login variants.

### State of the world (verified 2026-12-19, after Sprint 77 + boot splash `8cc5559`)

- Shell screens are 12 `SCREEN_*` enum values (`HOME`, `GAME_DETAIL`, `SETTINGS`, `ABOUT`,
  `TIME`, `GALLERY`, `RECOVERY`, `INSTALLER`, `USERS`, `LIBRARY`, `NETWORK`, `SYSTEM`) plus the
  boot-splash overlay (`src/screen_splash.c`, `s->splash`, not an enum). Every enum screen is
  wired in four `main.c` switch sites (enter/update/draw/PERF scene), `shell_switch_screen()`,
  debug-screen override names, and `shell_perf_scene()`. Screen state structs live in
  `include/shell_screen_state.h` with reset hooks in `src/shell_screen_state.c`.
- OpenXMB kit: `xmb_ui.c/.h` (backdrop/waves/glow, topbar, footer/hints,
  `xmb_draw_home_backdrop`), `xmb_layout.c` pure geometry, `shell_tokens.h` (`XMB_*`,
  `u = H/720`, fonts), `shell_theme` palettes/accents, `shell_icons`/`icon_registry`, S75
  SDF render primitives, S76 `shell_svg` + PlutoVG/PlutoSVG for cached SVG textures.
- Current screen implementation families:
  - **OpenXMB/PS5**: Boot Splash overlay, Login (`screen_users`), Home, Game Library, Network,
    System & Power, plus the classic Media slot currently opening `SCREEN_GALLERY`.
  - **Classic panel family** (`ui_chrome` + `shell_background` + `shell_tokens`):
    Settings, Game Detail, About, Date & Time, Gallery/Media, Recovery, Installer.
- Stitch labels now match shell names for shared screens (2026-12-19 MCP `update_project`
  label update). Stitch-only screens not implemented: **Store, Cloud & Remote, Wi-Fi,
  Downloads** (Network currently performs Wi-Fi functionality; Home Store tile shows a toast).
- `playos-shell/docs/` currently has no Stitch contract; memory-map recipes end at `17`;
  no screen wiring check exists. Host suites are 18; warning-free shell build is expected.
- Current debug-screen routes (`shell_debug_screen_override()` in `src/main.c`) cover
  `users`, `home`, `library`, `network`, `system`, `recovery`, `installer`, `about`,
  `gallery`, `detail`/`game_detail` and Settings tab aliases (`display`/`audio`/`power`/
  `input`/`appearance`), but **`SCREEN_TIME` has no explicit `time` route** (it currently
  falls into the Settings default branch), and there are no Stitch-name aliases (`login`,
  `media`, `game-library`). Fix this alongside the new `store` route.
- Stitch-only labels to keep in the gap register (not silently invented as dead screens):
  **Cloud & Remote**, **Downloads**, standalone **Wi-Fi** detail, full **Media** (current
  `Media` slot opens screenshot Gallery), and the three alternate Login designs. The Store
  tile is the one navigable placeholder added in this sprint.
- `shell_capture`/devd `screenshot` and `/data/config/shell-debug-screen` already support
  capturing any debug screen via `PLAYOS_DEBUG_SCREEN=<name>` or the file plus a shell restart.

### Gotchas that will cost hours

- **Two wiring tables can drift**: add a screen to the enum plus all four main switches,
  `shell_switch_screen()` enter case, debug override branch, and `shell_perf_scene()`. The
  new `tools/check-screen-wiring.sh` must catch a missing case; do not bypass it.
- **Debug-screen names are relied on by tests/tools**: keep existing names (`users`, `home`,
  `library`, `settings`, `system`, `network`, `gallery`, `recovery`, `installer`, `about`,
  `time`, `detail`/`game_detail`, `display`/`audio`/`power`/`input`/`appearance`) and add new
  ones (`store`, and Stitch aliases if documented) instead of renaming existing names.
- **PERF scene grammar**: `shell_perf_scene()` names are consumed by devd/profile baselines;
  `settings`/`users`/`home`/`library` are in `baselines/ally-1080p-shell-scenes.json`. Do not
  rename existing scenes; add `store` and update docs/suites only additively.
- **Stitch designs are 1280×884 while the shell renders 1920×1080**: map sizes through the
  `u = H/720` design-unit system and `shell_tokens.h` typography; do not paste CSS pixels or
  Tailwind classes. Keep `XMB_SAFE_X/Y`, `XMB_CARD_*`, `XMB_HINT_CIRCLE`, theme colours.
- **Settings is behavior-heavy**: five tabs (Display/Audio/Power/Input/Appearance), L1/R1 tab
  cycling, per-profile palette/accent settings, live input diagnostic, power/install actions
  and existing host tests (`test_settings`, `test_theme`, `test_layout_math`, etc.). Migrate
  only its presentation/chrome; do not change labels, values, persistence keys, tab order or
  modals.
- **Store tile behavior**: Home's Store tile currently toasts "PlayOS Store coming soon" in
  `screen_home.c`; replace only the activation path with a `SCREEN_STORE` transition and keep
  the tile visuals/selection behavior. Store has no backend: clearly mark placeholder content
  and keep B as back to Home.
- **Do not add NanoVG/PlutoVG primitives or new network/API contracts**: S75 SDF + S76 SVG
  remain the render path; Store is a static placeholder, not a marketplace client.
- **No hot-path allocations / no blocking I/O on render thread**: screen enters may load
  assets/state; draw/update must not add frame-time stalls. Use existing image/SVG cache
  patterns.
- **Ally verification**: hot-swap only the shell assets/binary, restore debug-screen files and
  virtual pad (`input destroy` + shell restart), leave the normal picker/physical controller
  working; do not flash or repartition.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 78 — Stitch-to-Shell Implementation Pipeline and OpenXMB Consistency.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-78.md — the complete,
agent-ready spec. Also read playos-shell/AGENTS.md, src/main.c, src/xmb_ui.c/.h,
src/shell_tokens.h, src/screen_settings.c, src/screen_home.c, src/shell_screen_state.h,
playos-memorymap/MODULES/shell/* and playos-memorymap/RECIPES/README.md.

WORK ISOLATED: implement in playos-shell; docs in playos-spec and playos-memorymap; build/pin
verification in playos-refdistro. The close-out task S78-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: the Stitch-to-shell playbook/recipe and screen contract, a screen wiring checker
that passes clean and fails on missing wiring, Settings rendered in the OpenXMB Kit with all
five tabs preserved, SCREEN_STORE placeholder opened from Home's Store tile (debug `store`,
PERF scene `store`, B back to Home), and a documented visual verification/gap register with
Ally screenshots for the Stitch-mapped screens.

FIRST ACTIONS: git status/log; read current screen wiring and docs; add the playbook and
checker; migrate Settings presentation; add Store placeholder + Home wiring; build/tests and
device screenshots; update docs/evidence; restore device and commit per task.
```

---

## Decisions locked

1. **Two visual families are explicit, not accidental.** OpenXMB/PS5 screens use the shared
   `xmb_ui` kit and Stitch visual rules; classic panels remain allowed only for non-Stitch
   utility surfaces (Recovery, Installer, Game Detail, About, Date & Time, Gallery/Media
   until a dedicated Media implementation sprint). Every Stitch screen that is implemented
   uses the OpenXMB family; Settings migrates in this sprint.
2. **One documented mapping is authoritative.** The playbook defines the canonical table:
   Stitch label → shell screen/debug name/module/PERF scene/state reset/assets; token mapping
   (Stitch Tailwind colours/spacing/type → `shell_tokens.h`/`shell_theme`/`u` units);
   component mapping (topbar, footer/hints, cards/pills, glass modal, glow/waves, icons/SVG);
   and the screen implementation checklist. The Stitch project labels remain the shared
   names (Boot Splash, Login, Home, Game Library, Media, Store, Network, Cloud & Remote,
   Wi-Fi, Downloads, Settings, Login variants).
3. **Screen wiring is checked.** Add `playos-shell/tools/check-screen-wiring.sh` as the
   executable contract: every `SCREEN_*` enum has prototypes, enter/update/draw definitions,
   main enter/update/draw cases, a PERF scene name, and a debug-screen route (or an explicit
   documented exception); screen state structs have reset hooks. It must exit non-zero on a
   deliberately missing case and pass on the tree.
4. **Settings visual migration only.** Replace classic `render_begin_frame`/`ui_chrome`/
   `shell_background` presentation with the OpenXMB backdrop/topbar/footer/token style
   matching the Stitch **Settings** design; preserve tabs, labels, values, L1/R1 cycling,
   actions, modals, persistence keys, theme/accent behavior and existing tests. Debug name
   `settings` and PERF scene `settings` stay unchanged.
5. **Store is a marked placeholder, wired from Home.** Add `SCREEN_STORE` (`src/screen_store.c`
   or `screen_store_view.c`), debug name `store`, PERF scene `store`, Back (B) returns Home,
   and Home's existing Store tile opens it instead of the toast. Content is static Stitch
   Store placeholders (featured/rows/cards, fictional labels/values) with a clear coming-soon
   state; no network call, download, account or marketplace backend.
6. **Stitch-only screens without entry points are documented, not dead code.** Cloud &
   Remote, Downloads and a standalone Wi-Fi detail screen are recorded in the gap register with
   their Stitch designs and required product/back-end entry points; do not add non-navigable
   placeholder screens in this sprint. Media/Gallery parity is likewise recorded as a
   follow-up if the full Stitch Media design replaces the current screenshot Gallery.
7. **Verification is reproducible.** Use existing debug-screen names + `PLAYOS_DEBUG_SCREEN`/
   `/data/config/shell-debug-screen` and `playos_dev.py shot` to capture 1920×1080 screenshots
   for Boot Splash, Login, Home, Game Library, Settings, Store and any changed screen; record
   commands/results in the sprint Result or memory-map recipe. Do not commit large generated
   screenshots into the spec repo.

---

## Design

### Playbook and contract (T1)

- `playos-memorymap/RECIPES/18-stitch-to-shell.md` with the required recipe header
  (`**trigger**`, `**last-verified**`, `**danger**`) and six checked fields
  (`**trigger**`, `**Preconditions**`, `**Steps**`, `**Success signal**`,
  `**Known failures**`, `**Evidence**` — see `tools/check-map.sh`) covering:
  1. Find the Stitch screen via MCP (`list_projects`/`list_screens`/`get_screen`/
     `download_file`); note the project id and current canonical label.
  2. Map the design to a shell screen name/debug name/scene/module/state reset; where the
     Stitch label has no shell screen yet, record it in the gap register instead of inventing
     navigation.
  3. Translate colours/spacing/typography into `shell_tokens.h`/`shell_theme`/`u = H/720`;
     component/kit table; asset rules (SVG under `assets/xmb/...` via `shell_svg`, or icons
     via `icon_registry`).
  4. Implement the screen triad + state + pure model (if logic), wire enum/main/debug/PERF,
     and run host tests/build/wiring check.
  5. Verify on Ally via debug screen + `playos_dev.py shot`/OCR; restore device.
- `playos-shell/docs/stitch-screen-contract.md`: shorter repo-local copy of the screen
  checklist and a copy-paste `screen_<name>.c` skeleton (`enter/update/draw/busy/hud_owns`,
  state/reset, debug/scene registration, backdrop/topbar/footer usage, `B` back rule). It
  carries the canonical mapping table: Stitch label → enum/debug name/module/PERF scene/state
  reset/assets, including existing debug names plus Stitch aliases (`login` → `SCREEN_USERS`,
  `game-library` → `SCREEN_LIBRARY`, `media` → `SCREEN_GALLERY`, `store` → `SCREEN_STORE`) and
  the additive `time` route for `SCREEN_TIME`. Link both docs from shell `AGENTS.md` and
  `playos-memorymap/RECIPES/README.md`.

### Wiring checker (T2)

- Script reads `include/shell.h`, `src/main.c`, screen sources and debug/perf tables using
  simple POSIX tooling (no Python dependency in the shell build); checks all enum screens
  dynamically (so adding `SCREEN_STORE` in T4 is covered), prints a table of screen →
  enter/update/draw/scene/debug/state; allowlists documented exceptions (splash is an overlay,
  not an enum; tab aliases are documented under Settings).
- T2 also fixes the existing debug routing gap: add explicit `time` → `SCREEN_TIME` and
  `settings` → `SCREEN_SETTINGS` (with existing tab aliases retained), plus Stitch aliases
  `login`, `game-library`, `media` while preserving all existing debug names. Unknown debug
  names should be logged and fall back deterministically (keep current Settings fallback only
  for documented Settings tab values; otherwise log and leave the screen unchanged or use
  Home — lock one behavior in the contract and test it). `store` is added with T4.
- Include the check in the shell verification checklist and document it in the contract doc;
  no CMake flag suppression or generated code changes.

### Settings OpenXMB (T3)

- Reuse `xmb_draw_backdrop`/`xmb_draw_home_backdrop` (or a settings backdrop config), the
  OpenXMB top bar with Settings selected, and footer hints; render the five tab contents
  (Display/Audio/Power/Input/Appearance) using the OpenXMB card/pill/glass language and S75
  primitives. Keep L1/R1 tab behavior, action rows, slider/progress bars, input diagnostic,
  appearance palettes/accents, modal calls and settings persistence byte-for-byte.
- Keep `screen_settings_enter/update/draw` signatures and state in `s->settings`/existing
  fields; no new persistence keys; update only rendering/tab navigation scaffolding needed for
  consistency.

### Store placeholder (T4)

- Follow the Stitch **Store** design language with a top bar (Games/Media/Network/Settings
  selected as appropriate or back), a featured hero/row of placeholder store cards with
  fictional titles/prices/coming-soon badges, and footer hints (`B Back`). No fake actions
  that call non-existent backends; A on a placeholder can show a local toast/message.
- Home's Store tile activation (`screen_home.c`: both the tile `kind == 0` A path in
  `screen_home_update()` and the `kind == 0` subcard path in `home_activate_sub()`) calls
  `shell_switch_screen(s, SCREEN_STORE)` instead of the current "PlayOS Store coming soon"
  toast; `B`/EAST returns Home. Add `SCREEN_STORE` to enum, prototypes, enter/update/draw,
  `shell_switch_screen` enter case, all main switches, debug `store`, PERF `store`, and
  update `AGENTS.md` screen map and the debug-screen comment.
- Keep the existing placeholder-toast path only for Store sub-features/items that remain
  unavailable inside the Store screen; do not change Home tile visuals/selection/focus.

### Verification / gap register (T5)

- Capture and inspect 1920×1080 screenshots via `PLAYOS_DEBUG_SCREEN`/shell-debug-screen:
  Login (`login`/`users`), Home, Game Library (`game-library`/`library`), Media
  (`media`/`gallery`), Settings (all tabs), Store (`store`), Network. Boot Splash is an
  overlay skipped by debug overrides: verify it separately by removing the debug file,
  restarting the shell, waiting for "entering main loop" + ~0.25 s, triggering SIGUSR1/
  `playos_dev.py shot`, and confirming the splash before the picker appears. OCR/visual check
  for truncation/overlap; run `shell-scenes`/perf check to ensure no idle regression.
- Update `playos-shell/docs/stitch-screen-contract.md` (or a parity section) with the final
  matrix: implemented Stitch screens, merged/partial mappings (Media→Gallery, Wi-Fi→Network),
  and future-only screens (Store backend, Cloud & Remote, Downloads, Media full, login
  variants).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Playbook/contract docs, wiring checker, Settings OpenXMB migration, `SCREEN_STORE` placeholder + Home wiring, tests/screenshots, AGENTS updates |
| `playos-spec` | this sprint; Result at close-out; link the Stitch contract/recipe if needed |
| `playos-memorymap` | `RECIPES/18-stitch-to-shell.md`, shell module status/parity notes, close-out |
| `playos-refdistro` | shell package rebuild verification and pins at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S78-T1 | Write the Stitch-to-shell playbook/recipe and screen contract/template docs; update links and naming/token/component mapping | `playos-memorymap`, `playos-shell` | done |
| S78-T2 | Add `tools/check-screen-wiring.sh` and enforce/check the screen wiring contract; document exceptions | `playos-shell` | done |
| S78-T3 | Migrate Settings to OpenXMB/Stitch visual system preserving all five tabs, actions, L1/R1 and persistence; verify host/device | `playos-shell` | done |
| S78-T4 | Add `SCREEN_STORE` placeholder screen, Home Store-tile transition, debug `store`, PERF scene `store`, tests/device check | `playos-shell` | done |
| S78-T5 | Visual verification set for implemented Stitch screens + final gap/parity register; document evidence | `playos-shell`, `playos-memorymap` | done |
| S78-T6 | Close-out: Result write-up, roadmap/SUMMARY/memory-map status, shell/spec pins | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-memorymap/RECIPES/18-stitch-to-shell.md` and `playos-shell/docs/stitch-screen-contract.md`
   exist with the six-field recipe conventions, canonical Stitch↔shell name/debug/scene/module
   table, token/component/asset mapping, checklist and verification commands; links resolve and
   `check-map.sh`/`mdbook build` pass.
2. `playos-shell/tools/check-screen-wiring.sh` passes on the finished tree, reports every
   enum screen's enter/update/draw/scene/debug/state status, and fails on a deliberately
   missing wiring case (verified/tested and documented); no production behavior change from the
   script.
3. Settings uses the OpenXMB backdrop/topbar/footer/token presentation with all five tabs,
   labels, values, L1/R1 cycling, appearance palette/accent, input diagnostic, modals and
   persistence behavior preserved; host `test_settings`/`test_theme`/`test_layout_math` and
   full 18-suite ctest pass; Ally screenshots verify every tab at 1920×1080.
4. `SCREEN_STORE` is registered in the enum/prototypes/main switches/debug/perf maps, Home's
   Store tile opens it, B returns Home, placeholder content is clearly marked and performs no
   backend/network action; device screenshot/OCR verifies layout and navigation.
5. Host clean build has zero warnings from shell sources; full ctest 18/18 (or 19 if a new
   contract test is added); `check-sprints.sh`/`mdbook`/`check-map.sh` clean.
6. Ally verification set exists for Boot Splash/Login/Home/Game Library/Settings/Store/Network
   with no clipping/regression; `shell-scenes` idle performance check passes; device is
   restored to the normal picker/physical controller with debug files removed.
7. Debug override explicitly routes `time`, `settings`, `store`, and Stitch aliases
   `login`/`game-library`/`media`; all pre-existing debug names still work. The wiring checker
   covers every enum screen, including new `SCREEN_STORE`, and the contract documents the
   deterministic unknown-name behavior.
8. Final gap register states clearly which Stitch screens are implemented, mapped/merged, or
   future-only (Cloud & Remote, Downloads, standalone Wi-Fi, full Media, login variants), with
   no dead/non-navigable screens added. Spec Result and pins updated.

---

## Test Strategy

- **Host:** clean CMake build `-DBUILD_TESTS=ON`; zero shell-source warnings; ctest 18/18
  (plus any new wiring/contract test); run `tools/check-screen-wiring.sh` clean and inject a
  temporary missing case to prove it fails (then restore); existing Settings/theme/layout
  tests remain green.
- **QEMU:** optional shell-only boot smoke if the shell package is rebuilt; no hardware
  acceptance claimed from QEMU. Splash/login debug override behavior remains usable.
- **On device (ROG Ally):** Buildroot `playos-shell-rebuild` → deploy binary+assets → capture
  1920×1080 screenshots via debug screens for Login/Home/Game Library/Settings (all tabs)/Store
  and any changed screens; verify Store navigation Back; run `shell-scenes` or perf check;
  restore physical controller/picker and remove debug overrides.
- **Docs:** `check-sprints.sh`, `mdbook build`, memory-map `check-map.sh`; recipe link/README
  registration.

---

## Risks

| Risk | Mitigation |
|---|---|
| Settings migration changes behavior or breaks tabs/tests | Separate presentation changes from logic; keep labels/keys/actions; run existing tests + full tab screenshots |
| Wiring checker becomes brittle/noisy | Simple deterministic source checks with explicit documented exceptions; test both clean and missing-case behavior |
| Store placeholder drifts into backend scope | Mark all content fictional/static; no network/IPC calls; single debug/scene/nav wiring |
| Home Store tile regression | Change only activation path; preserve tile layout, navigation focus and back behavior |
| New screen bypasses conventions | Use the contract/template and run the checker before close-out |
| Visual parity unverifiable on host | Require Ally screenshots/OCR at 1920×1080 and record evidence; QEMU only boot smoke |

---

## Result

**Closed:** 2026-12-19 on `playos-shell` `2f4c68b`, plus the spec/refdistro-pin/memory-map
close-out commits.

- **Shipped:** `playos-shell/docs/stitch-screen-contract.md` (canonical Stitch ↔ shell
  screen/debug/PERF/state/assets map, token/component mapping, screen skeleton, gap register)
  and `playos-memorymap/RECIPES/18-stitch-to-shell.md` (six-field procedure, listed in
  `RECIPES/README.md`); `tools/check-screen-wiring.sh` registered as ctest `screen_wiring`
  (13 enum screens; fails on a deliberately missing case, verified); debug routing fixed with
  explicit `time`, `settings`, `store` and aliases `login`, `game-library`, `media` (unknown
  names log and leave the initial screen); Settings migrated from classic chrome to the
  OpenXMB Kit (backdrop/topbar/footer/tokens, SDF cards/rows, all five tabs/behavior kept);
  `SCREEN_STORE` OpenXMB placeholder added and wired from both Home Store paths, with debug
  `store`, PERF scene `store`, B → Home and A local coming-soon toast; no backend/IPC calls.
- **Evidence:** clean host build has zero shell-source warnings (raylib `jar_mod.h` only),
  ctest **19/19** including `screen_wiring`; wiring check prints `OK: 13 enum screens wired
  and state resets present`; Buildroot `playos-shell-rebuild` succeeded; Ally hot-swap
  `dad70f6b…` displayed all five Settings tabs (display/audio/power/input/appearance) with
  OpenXMB styling and L1/R1 `TR` tab cycling, Store header/cards/hint at 1920×1080, Home
  Store tile → Store (`A`) and Store → Home (`B`) navigation verified; `shell-scenes` suite
  passed; device restored to normal picker with no debug file/virtual pad.
- **Parked/future:** Stitch-only Cloud & Remote, Downloads, standalone Wi-Fi detail, full
  Media experience and alternate Login variants remain future-only per the gap register
  (no dead screens added); Store has placeholder content only (no marketplace/download
  backend); QEMU/full-image rebuild was not run for this shell-only change.
- **Spec impact:** playos-shell-spec notes Store/contract; Lane I status updated; no platform
  API/ABI/protocol changes. `versions.lock` pins updated at close-out.
