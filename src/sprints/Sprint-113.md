# Sprint 113 — PlayOS Shell Cloud Services UI (Trophies and Leaderboards)

**Goal:** Surface the P4/P5 cloud services in the controller-first OpenXMB shell: a
dedicated Trophies screen (global and per-game), a per-game Leaderboards screen, Game
Detail summary/entry points, local-first/offline and unlinked states, and trophy-unlock
notification feedback — using the S112 trusted `libplayos` cloud API and local
`.playos/cloud` files without ever blocking the render loop.

**Primary outcome:** from the shell a player can open **Trophies** (System) or a game's
**Trophies** / **Leaderboards** from Game Detail, see unlocked/progress/points and board
top-N + personal rank when linked and online, see local/cached state with clear
offline/unlinked messaging when not, and go to the Account screen to link — with OpenXMB
tokens, controller-only navigation (A select, B back, visible inline labels), no
resurrected hint bars, and the screen wiring checker green.

**Status:** 🟢 Done (2026-12-26) — implemented and host-verified; Ally hot-swap parked.

**Sequencing:** Requires S112 (trusted shell/libplayos cloud API + local files) and
S110/S111 services; S78/S101 shell OpenXMB patterns and S102 durable-store patterns are
done. Touches `playos-shell` primarily; `playos-spec` for Result/close-out and
`playos-refdistro` for pins. No image/Buildroot change. Optional Ally hot-swap
verification; no hardware acceptance is required for host acceptance.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-platform-api playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: [Part XV-A](../cloud-services.md) §6, [Sprint-112](Sprint-112.md),
[Sprint-101](Sprint-101.md) (Account screen/OpenXMB patterns), `playos-shell/AGENTS.md`,
`playos-shell/docs/stitch-screen-contract.md`, `playos-shell/src/{screen_account,
screen_game_detail,screen_system,screen_system_view,screen_home}.c`,
`playos-shell/include/shell.h`, `playos-shell/src/shell_screen_state.c`,
`playos-shell/tools/check-screen-wiring.sh`, and the S102 durable-store contract.

### State of the world (condensed — still authoritative)

- **Screen architecture:** `playos-shell` is single-threaded Raylib 6.0 (update/draw per
  frame) with OpenXMB screens in `src/screen_*.c` and enum screens in
  `include/shell.h` (`SCREEN_ACCOUNT` index 8 under System, `SCREEN_ACCOUNT_REGISTER`,
  `SCREEN_GAME_DETAIL`, `SCREEN_SYSTEM`, `SCREEN_SYSTEM_VIEW`). Screen state/reset lives in
  `shell_screen_state.c`; `tools/check-screen-wiring.sh` + ctest `screen_wiring` require
  prototype/definition/switch/PERF/debug-route/state reset for every new screen.
- **OpenXMB rules:** use `xmb_draw_home_backdrop`, `xmb_draw_topbar`, `XMB_*` palette/
  metric tokens, `xmb_font_scale(design_px, u)` with `u = H/720`, S75 SDF primitives, and
  visible inline keycaps/actions inside focusable rows. `ui_hint_*` is a no-op from S78 —
  do not revive it. Controller-only: A select, B back, no mouse/keyboard (OSK/dev keys
  only in dev mode).
- **Page padding/UI lessons:** the shell already uses responsive fractional sizing; do not
  hardcode pixels. `shell_theme.c/.h` owns palettes; use tokens, not ad-hoc colors.
- **Game data:** Game Detail (`screen_game_detail.c`) loads the selected game from the
  library/manifest (`screen_library.c`); it currently shows a launch panel. `sdk-reference`
  and other samples have manifests; S112 adds schema fields `leaderboards` and
  `achievements` to `manifest.json` and local cloud files under each game's
  `saves/.playos/cloud/`.
- **S112 trusted API:** shell-linked `libplayos` can obtain a service ticket for an
  explicit `(service, title)` over `/run/playos/account.sock` and call bounded cloud
  reads; game writes/local files are read from the profile's game saves dir. Shell must
  not read `/data/config` secrets, hold refresh tokens or talk to Keycloak directly.
- **Account state:** `screen_account.c` knows linked/unlinked/reauth phases and can open
  `SCREEN_ACCOUNT_REGISTER`; System opens `SCREEN_ACCOUNT`. Reuse its link CTA/state
  rather than duplicating account logic.
- **No cloud screens exist yet:** no Trophies or Leaderboards screen, no manifest summary
  in Game Detail, no trophy notifications.

### Gotchas that will cost hours

- **Never block the render loop on the network.** Show local/cached state immediately on
  screen enter; perform cloud refresh off the render thread (e.g. one small worker/
  pthread with a mutex-protected request/result slot, or a non-blocking polled request
  mechanism) and apply results on a later frame. Tests must prove no network call runs in
  update/draw; shutdown must join/cancel cleanly.
- **Wiring checker is strict:** new `SCREEN_TROPHIES`/`SCREEN_LEADERBOARD` enums need
  prototypes, definitions, `shell_switch_screen` enter cases, update/draw cases, PERF
  scene, debug route and state reset; update `check-screen-wiring.sh` expectations if it
  enumerates screens. Do not weaken it.
- **Game Detail changes must preserve launch:** A still launches the game; new rows/actions
  must be focusable with controller navigation, clear inline labels, and not interfere
  with launch confirmation or existing tests. `screen_game_detail.c` has `ui_hint` legacy
  lines; do not rely on them.
- **Unlinked/offline states are first-class:** local trophies/bests must be visible without
  an account; show “Link account to sync” and navigate to `SCREEN_ACCOUNT`; never show an
  error popup or blank screen. When offline show cached/local data with an explicit
  offline label, not a spinner forever.
- **Hidden trophies:** respect the S111 masking rule in UI (mask name/description until
  unlocked; show locked silhouette/“Hidden trophy”).
- **Icons/assets:** trophy icons are manifest asset paths under the game bundle; load
  safely (missing/unsupported → generic trophy glyph), no crash, no path traversal; do not
  load arbitrary URLs.
- **Persistence:** do not mutate game cloud files from the shell; read them read-only.
  Any shell-local last-seen/sync state goes in the shell's profile/global durable store
  (`libplayos-store`) with atomic writes.
- **No dynamic allocation in hot render path:** cache screen models at screen enter or on
  refresh; never allocate per frame in draw/update loops.
- **Navigation consistency:** B returns to the opener (System/Game Detail); top-level
  screen back behavior matches existing screens (`shell_switch_screen`), debug routes are
  added to the dev debug selector; touch/controller focus order matches XMB patterns.
- **Tests:** host ctest includes screen wiring + model tests; no headless shell backend
  guarantee — use model unit tests and state-transition tests; Ally verification via
  hot-swap deploy/screenshot, not a full flash.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 113 — PlayOS Shell Cloud Services UI (Trophies and Leaderboards).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-113.md and
playos-spec/src/cloud-services.md §6, then Sprint-112.md, Sprint-101.md,
playos-shell/AGENTS.md, playos-shell/docs/stitch-screen-contract.md,
playos-shell/src/{screen_account,screen_game_detail,screen_system,screen_home}.c,
include/shell.h, shell_screen_state.c, tools/check-screen-wiring.sh.

WORK ISOLATED: implement only in playos-shell (plus playos-spec close-out docs). Every
other repository is read-only reference. The close-out task S113-T8 is coordinator-owned —
do NOT do it.

DELIVERABLE: SCREEN_TROPHIES and SCREEN_LEADERBOARD OpenXMB screens; System entry and
Game Detail summaries/entry points; local-first/offline/unlinked states with Account CTA;
non-blocking refresh using S112 trusted APIs and read-only saves/.playos/cloud files;
trophy unlock feedback; shell model/state tests and wiring checker green; Ally hot-swap
screenshots if available (parked if not).

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-shell log --oneline -3,
then read the files above. Commit per task. Run host build/ctest, check-screen-wiring.sh
and navigation consistency tests before finishing.
```

---

## Decisions locked

1. **New OpenXMB screens:** `SCREEN_TROPHIES` (global list with per-game filter) and
   `SCREEN_LEADERBOARD` (per-game board list/read). Enum/screen wiring follows
   `check-screen-wiring.sh`; System gains a **Trophies** entry; Game Detail gains
   **Trophies** and **Leaderboards** summary/actions when the manifest defines them.
2. **Two data layers, local first:** read local `<saves>/.playos/cloud/*.json` and manifest
   definitions synchronously for immediate render; refresh cloud data asynchronously via
   S112 trusted libplayos calls (bounded timeout) and update state on a later frame.
   No cloud call in update/draw; no launch blocking.
3. **States:** linked+online (server state + local merge), linked+offline (cached/local
   with “Offline” label), unlinked (local-only with “Link account to sync” CTA →
   `SCREEN_ACCOUNT`), empty (no definitions/no games; helpful message), loading (cached
   shown, subtle refresh indicator), error (inline non-modal, retry action).
4. **Trophy UI:** per-achievement row/card with icon/glyph, name, description, points,
   progress bar (`progress/target`), locked/unlocked state, hidden masking; total
   unlocked/points summary; per-game filter tabs/selector. A selects/detail; B back.
5. **Leaderboard UI:** board selector (left/right or A list) from manifest boards; top-N
   rows with rank, player label (privacy-safe fallback `Player <shortid>`), score with
   unit, personal-best/rank highlight; local best when offline; refresh action; B back.
6. **Game Detail:** summary rows show trophy count (e.g. `3/12`) and personal best/board
   availability only when definitions exist; selecting opens the corresponding screen with
   that game preselected; existing Launch action unchanged.
7. **Trophy-unlock feedback:** in-shell notification/banner or “new” markers based on
   local unlock timestamps after returning from a game (no blocking toast during launch);
   in-game overlay toast is parked unless an existing overlay notification path makes it
   trivial (document in Result).
8. **Persistence:** shell last-seen/notification state uses the existing durable store;
   game cloud files are read-only to the shell; no secrets/tokens stored by shell.

---

## Design

### Screen map additions

```
SYSTEM ── Trophies ─────────────── SCREEN_TROPHIES (all games / per-game filter)
GAME_DETAIL ── Trophies row ───── SCREEN_TROPHIES (game preselected)
GAME_DETAIL ── Leaderboards row ─ SCREEN_LEADERBOARD (game preselected)
SCREEN_TROPHIES ── B ──────────── opener (System or Game Detail)
SCREEN_LEADERBOARD ── B ───────── GAME_DETAIL
```

Use the OpenXMB topbar/backdrop/footer kit; keep System/Account index contracts and
debug selector entries intact. Reuse `screen_account.c` state for linked/reauth CTA and
`shell_screen_state.c` reset hooks.

### Non-blocking refresh

On screen enter: build model from local files/manifest; if linked, enqueue a refresh
request for the trusted libplayos shell read (leaderboard list/top/me, achievement list)
and render cached state. A single worker/queue (mutex-protected C99/POSIX, no dynamic
allocations in render path) executes the bounded call and stores results; update/draw
polls the result slot and rebuilds the model when ready. On unlink/switch user/screen
exit cancel or ignore stale results by generation counter. Host tests cover
enter/refresh/result/stale/cancel/offline/unlinked state transitions with a fake provider.

### Models and tests

Add pure model helpers (e.g. `cloud_models.c/.h`) for:
- filtering achievements by game and locked/hidden masking;
- computing progress fractions/points totals;
- leaderboard row formatting/rank/me highlight and offline/unlinked labels;
- Game Detail summary extraction from manifest + local files.
Host ctest unit tests for these models, wiring checker, and a fake-provider state test;
no network in tests.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | New screens `screen_trophies.c`/`screen_leaderboard.c` (+ models), enum/wiring/state/PERF/debug routes, System row, Game Detail summaries/actions, async refresh worker/provider, local file reader, unlock notification/markers, tests + wiring checker + docs/AGENTS update |
| `playos-spec` | Close-out Result/status; screen-map/spec touch-ups only if needed |
| `playos-refdistro` | Pin `playos-shell` at close-out |

No `playos-cloud`, `playos-platform-api`, `playos-samples` or image changes (S110–S112 already).

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S113-T1 | Add pure cloud UI models (trophy list/masking/progress/points, leaderboard rows/units/rank, Game Detail summary, offline/unlinked labels) + host unit tests | `playos-shell` | not started |
| S113-T2 | Add read-only local cloud file/manifest reader + non-blocking refresh worker/provider using S112 trusted libplayos APIs; generation/cancel/shutdown; host state tests | `playos-shell` | not started |
| S113-T3 | Implement `SCREEN_TROPHIES` OpenXMB screen (global + per-game filter, progress, hidden/locked, offline/unlinked CTA, empty/error states) with wiring/state/PERF/debug route | `playos-shell` | not started |
| S113-T4 | Implement `SCREEN_LEADERBOARD` OpenXMB screen (board selector, top-N/me, local best, refresh, offline/unlinked) and Game Detail summaries/entry actions | `playos-shell` | not started |
| S113-T5 | Add System **Trophies** entry, in-shell unlock notification/new markers using durable store, and link CTA navigation to `SCREEN_ACCOUNT`; preserve launch/nav contracts | `playos-shell` | not started |
| S113-T6 | Update `check-screen-wiring.sh` expectations, ctest, docs/AGENTS/Stitch contract; run full shell build with zero warnings | `playos-shell` | not started |
| S113-T7 | Validate linked/online, linked/offline, unlinked and empty states with mock/local fixtures; if Ally available hot-swap shell + capture screenshots (record, or park with reason) | `playos-shell` | not started |
| S113-T8 | Close-out: Result write-up, pins, roadmap status, memory map notes | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `SCREEN_TROPHIES` and `SCREEN_LEADERBOARD` exist with full wiring (enum, enter/update/
   draw, reset, PERF scene, debug route), OpenXMB styling/tokens, controller-only A/B
   navigation, visible inline labels and no `ui_hint_*`; wiring checker and host ctest pass.
2. Trophies screen shows per-game definitions, unlocked/locked/hidden states, progress and
   points from local files immediately; when linked/online refreshes from the service and
   merges state; when offline shows cached/local with an explicit label; when unlinked
   shows local trophies with a working “Link account to sync” CTA to `SCREEN_ACCOUNT`.
3. Leaderboards screen shows manifest boards, top-N and personal rank when linked/online,
   local best when offline/unlinked, privacy-safe player labels and unit formatting; board
   selection and refresh work; no render-thread network calls or launch blocking.
4. System exposes **Trophies**; Game Detail shows trophy summary and Trophies/Leaderboards
   entries only for games with definitions; Launch remains unchanged; B returns to the
   opener and state resets cleanly across games/users.
5. Refresh worker cancels/ignores stale results across screen changes/user switches;
   bounded timeouts/offline/unlinked/empty/error states are covered by model/state tests;
   no memory leaks or dynamic allocation in render hot paths; host build zero warnings.
6. In-shell unlock notification/new marker works from local state and persists last-seen
   in the durable store; in-game overlay toast is either implemented or explicitly parked.
7. Evidence: host tests, wiring checker, and (if device available) Ally hot-swap
   screenshots for linked/offline/unlinked states recorded; Result/pins updated.

---

## Test Strategy

- **Host ctest:** pure model tests (trophy masking/progress/points, leaderboard
  formatting/rank, Game Detail summaries), refresh worker/state transition tests with a
  fake provider (online/offline/unlinked/stale/cancel), screen wiring checker, existing
  shell tests (21+ suites) and build with zero warnings.
- **Integration:** fake/local cloud provider in tests; optionally run against S110/S111
  stack with a linked test profile and fixture JSON files; verify local file read-only.
- **Device (Ally):** optional hot-swap `playos-shell` binary/assets via S78 flow, navigate
  Trophies/Leaderboards via controller/touch, capture linked/offline/unlinked states and
  frame perf; if device unavailable, explicitly park hardware evidence and say so.
- **No hardware acceptance claimed** if not run; host acceptance stands on models/tests.

---

## Risks

| Risk | Mitigation |
|---|---|
| Blocking network stalls render/launch | Local-first model + worker with generation/cancel; tests forbid network in update/draw; launch untouched |
| Wiring checker/regressions in nav | Update enum/switch/state/debug/PERF together; run checker + existing shell tests; B mapping tested |
| Sandbox/permission or file path errors | Shell reads known profile saves paths read-only; missing/corrupt files degrade to empty state + log; never write game files |
| UI clutter on Game Detail | Add rows only when manifest defines boards/achievements; preserve Launch focus; screenshots/mock tests |
| Unlinked/offline confusion | Explicit states/labels and Account CTA; deterministic tests for all four states |
| Thread/worker lifetime bugs | Single worker with mutex slot + shutdown join; generation counter; state tests; no allocations in render hot path |
| Device unavailable for visual proof | Park Ally screenshots explicitly in Result and `STATUS.md`; host evidence still complete |

---

## Result

**Closed:** 2026-12-26.

- **playos-shell** `6a60e04`: new `SCREEN_TROPHIES` (`screen_trophies.c`) and
  `SCREEN_LEADERBOARD` (`screen_leaderboard.c`) OpenXMB screens with full wiring
  (enum, enter/update/draw, state resets, PERF scenes `trophies`/`leaderboard`, debug
  routes `trophies`/`achievements` and `leaderboard`/`leaderboards`, HUD ownership).
  System gains **Trophies**; Game Detail gains focusable **Trophies** and
  **Leaderboards** rows (D-pad selects, A opens; Launch stays row 0 and A still
  launches by default) with local summary counts.
- **Models/data:** `cloud_models.c/.h` (tolerant manifest/local/online/leaderboard
  parsing, hidden masking, progress fractions, points, score/unit/duration formatting,
  privacy-safe player labels, status/offline/unlinked labels, new-unlock detection);
  `cloud_data.c/.h` read-only manifest + `saves/.playos/cloud/*.json` loader;
  `cloud_worker.c/.h` single pthread refresh worker with generation guard and bounded
  S112 `playos_cloud_shell_get`; `cloud_seen.c/.h` durable last-seen unlocks via
  `libplayos-store`; `cloud_ui.c` shared worker ownership/shutdown.
- **States:** local-first render immediately; linked+online refreshes on the worker and
  merges on a later frame; offline shows local/cached data with explicit status; unlinked
  shows local data plus **Y Link account → SCREEN_ACCOUNT**; empty/error inline states
  without blocking; unlock toast + `NEW` marker from new local unlocks.
- **Tests:** host build zero warnings; CTest **24/24** (new `cloud_models`,
  `cloud_data`, `cloud_worker`; `screen_wiring` green for 19 enum screens). Fixtures
  cover manifest parsing, local queue merge, offline/unlinked labels, hidden masking,
  online achievement/leaderboard merge, stale generation guard, worker submit/poll and
  durable last-seen reload.
- **Parked:** Ally hot-swap screenshots of linked/offline/unlinked states and visual
  review (no musl shell rebuild on this host); in-game overlay trophy toast (no existing
  overlay notification path; in-shell toast + NEW markers implemented); live VPS round
  trip from the shell (covered by host fixtures/mock worker).

