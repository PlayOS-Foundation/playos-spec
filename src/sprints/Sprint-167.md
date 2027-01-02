# Sprint 167 — Store and Library Experience Maturity

**Goal:** Finish the day-to-day content experience on the console: a real download queue (pause/resume/cancel/retry/ETA), update awareness and changelogs in the shell, install-from-SD/USB `.gpk` flow, library organization with OSK-typed search, Store offline/error resilience, and screenshot gallery export/share (recording scoped/parked).

**Primary outcome:** The shell downloads queue supports pause/resume/cancel/retry with progress/ETA and persists across reboot while the store worker resumes downloads safely; installed games show update availability with release notes/changelog and staged install; users can install a validated `.gpk` from removable storage; the Library supports sort/filter/favorites/search with working OSK text entry per profile; Store screens show clear offline/error recovery; Gallery can export/delete screenshots (with a documented recording decision).

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Touches `playos-shell`, `playos-marketplace` (worker/worker API), `playos-platform-api` (`playos_store.h` additive only — ADR/SONAME-minor check), `playos-refdistro` (scripts/docs), `playos-spec`, `playos-memorymap`. S161 input harness and S164 storage/cleanup UX are consumed here; S166 i18n keys apply to new strings.

**Sequencing:** Phase 3 of Lane V; depends on S119/S121/S149/S158 Store client & screens, S132 delta support, S35/S38 parked library/gallery checks, S161 input harness (OSK typing), S164 storage/cleanup; runs after/parallel with S165–S166; S168 independent.
---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-marketplace playos-platform-api playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-24.md`, `Sprint-119.md`, `Sprint-121.md`, `Sprint-132.md`, `Sprint-149.md`, `Sprint-158.md`, `Sprint-35.md`, `Sprint-38.md`, `src/store-client.md`, `src/package-format.md`; `playos-shell/src/{downloads.c,downloads_ui.c,screen_store*.c,screen_library_view.c,screen_game_detail.c,screen_gallery.c,input.c}`; `playos-marketplace/worker/src/{main.c,http.c,icon.c}`; `playos-platform-api/include/playos/playos_store.h`; `playos-runtime/src/verify.c`; `playos-memorymap/STATUS.md` §Parked checks (#22i S119, #13 S75, S35/S38 rows).

### State of the world (condensed — still authoritative)

- **Store client/worker shipped:** `playos-store-worker` is a C99 worker process (one request per process: `refresh-catalog`, `install`, `update`, `uninstall`) using `libplayos-verify`; shell has Store catalog/detail/sources/downloads screens plus a single-worker QUEUED download queue (`downloads.c`/`downloads_ui.c`); S132 added delta updates and `deltas.json`; S149 added download counters (server-side) and featured/shelves on web; S158 added publisher/category metadata.
- **Library/Gallery:** Library has groups/favorites/recent/filter basics (S35 partially parked for search/OSK typing); Gallery exists (S38 scan/view/delete; on-device grid/viewer/delete parked); no screenshot export/share or recording.
- **API surface:** `playos_store.h` exposes catalog/store/install/update/uninstall queries (libplayos 0.12.0, ABI frozen at PLAYOS_API_VERSION 1 with minor bumps); `playos-runtime/verify.c` verifies GPK1/catalog/entitlement; shell talks to worker via files/events.
- **Parked checks:** S119 touch/OSK completion in Store Add Source fields; S35 OSK typing, Y toggle/touch; S38 grid/viewer/delete/memory; S132 VPS delta deploy/device E2E parked; offline cache/error recovery in shell Store is thin.

### Gotchas that will cost hours

- **ABI stability:** `libplayos` public ABI is frozen (`PLAYOS_API_VERSION 1`, `libplayos.so.0`); any new store API is additive with a minor-version bump and an ADR/symbol check — never rename/remove symbols.
- **Worker is one-request-per-process and sandboxed:** pause/resume/resumable download state must be coordinated between shell and worker safely (atomic state files/locks, no concurrent writes); HTTP Range support must be verified against marketplaced (`/packages/...` ServeContent supports Range) and checksum verification after resume (GPK1/SHA-256) must never be skipped.
- **Never install unverified content:** sideload from SD/USB must run GPK1 verification (libplayos-verify) and reject unsigned/invalid packages with clear errors; no executing from `/run/media/sdcard`.
- **OSK path is shared:** shell search needs OSK broker text input; don't bypass the overlay broker or add a second keyboard; test with S161 input harness.
- **Screenshots/gallery touch DRM scanout vs shell frames:** capture is shell frames/screencopy; recording (if attempted) is a different pipeline — keep it scoped/parked rather than claiming recording support.
- **Strings and layout:** new UI strings must use S166 locale keys and respect text scale/overflow; release notes are publisher content (html-free plain text, bounded/escaped).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 167 — Store and Library Experience Maturity.

START HERE: read playos-spec/src/sprints/Sprint-167.md, S119/S132/S149/S158/S35/S38, store-client.md and package-format.md, then shell downloads/store/library/gallery and worker code.

WORK ISOLATED: implement in playos-shell, playos-marketplace worker and (additive only) playos-platform-api; close-out S167-T7 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: download queue pause/resume/cancel/retry/ETA with resumable verified downloads, update awareness + changelogs, sideload `.gpk` from removable storage, Library sort/filter/favorites/search with OSK typing, Store offline/error recovery, Gallery export/delete + recording decision, tests/evidence/docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-marketplace status -sb && git -C playos-platform-api status -sb, then read downloads/worker/store API and parked S35/S38/S119 checks.
```
---

## Decisions locked

1. **Queue semantics:** finite queue with explicit states (queued/downloading/paused/verifying/installing/done/failed), max concurrency 1 (existing worker model), persistent across reboot; pause/resume uses HTTP Range + full SHA/GPK verification after resume; cancel/retry are explicit user actions.
2. **Progress/ETA:** progress is byte-based with a rolling speed estimate (no fabricated ETA when unknown); show queued/active/done/failed and failures with mapped error codes.
3. **Updates:** check catalog/deltas (existing worker/catalog flow) for installed apps and surface update availability + release notes/changelog from approved metadata; install staged via existing worker update path (deltas fallback to full `.gpk`).
4. **Sideload:** import/verify `.gpk` from removable storage via `libplayos-verify` GPK1 + signature rules; install through the same worker path (no side-channel extraction); document developer sideload policy.
5. **Library organization:** sort/filter/favorites/search are profile-scoped and persisted; search input goes through the OSK broker; no new input stack.
6. **Gallery:** export/copy screenshots to removable storage and delete with confirmation; short-clip recording is assessed in an ADR/note and explicitly parked or implemented only if a bounded path exists (no half-shipped recorder).

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Downloads queue state machine/UI (pause/resume/cancel/retry/ETA), Store error/offline states, update-aware Game Detail/changelog, Library sort/filter/favorites/search + OSK typing, Gallery export/delete; tests/strings. |
| `playos-marketplace` | Worker support for resumable downloads (Range/partial/temp state) + pause/cancel safety, update checks/notes payload, sideload-verified install handoff if needed; Go/worker tests. |
| `playos-platform-api` | Additive `playos_store`/worker interface fields/functions only if required (ADR + minor version + backends + tests). |
| `playos-refdistro` | Scripts/docs for sideload/SD fixtures, local store tests, release/update notes; no kernel change. |
| `playos-spec` | Store client/download queue/sideload/gallery contract notes + Sprint 167 Result. |
| `playos-memorymap` | STATUS parked checks (S35/S38/S119/S132) + Result pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S167-T1 | Download queue: persistent state machine + worker Range/resume/cancel safety + shell pause/resume/retry/cancel/ETA/progress UI + checksum-after-resume tests | `playos-shell, playos-marketplace` | not started |
| S167-T2 | Update awareness: check installed apps vs catalog/deltas, surface update badge + release notes/changelog in Game Detail, staged install via worker; tests | `playos-shell, playos-marketplace` | not started |
| S167-T3 | Sideload `.gpk` from removable storage: pick/validate/verify via libplayos-verify, install via worker, clear errors + docs/tests | `playos-shell, playos-refdistro` | not started |
| S167-T4 | Library organization: sort/filter/favorites/search (OSK broker input), persisted per profile, empty states; tests + input-harness coverage | `playos-shell` | not started |
| S167-T5 | Store resilience + Gallery: offline/error/cache recovery + retry UX; screenshot export/delete + recording decision/ADR; tests | `playos-shell, playos-spec` | not started |
| S167-T6 | API additions if any (additive libplayos), docs/spec, evidence | `playos-platform-api, playos-spec` | not started |
| S167-T7 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. Download queue supports pause/resume/cancel/retry with persistent state across reboot, progress/ETA display, and post-resume SHA/GPK verification; worker tests + shell host tests pass; interrupted/failed downloads never install invalid content.
2. Update availability + release notes/changelog appear in the shell for installed apps and staged update install works via the worker (delta or full), with clear errors offline.
3. Sideload from removable storage verifies a `.gpk` (GPK1/signature rules) before installing through the worker; invalid packages show mapped errors and install nothing.
4. Library supports sort/filter/favorites/search with working OSK typing, persisted per profile; Store shows clear offline/error/recovery states; existing store/library flows stay green.
5. Gallery exports/deletes screenshots safely; recording decision documented/parked; any additive libplayos API has ADR/minor bump/tests; docs/spec/STATUS/Result updated.

## Test Strategy

- **Host:** worker Go/C tests (Range/resume/temp cleanup/cancel), shell state-model tests (queue/library/gallery), API stub tests; `node`/Python not applicable.
- **QEMU/session:** Store flows with local/fixture store; sideload fixture `.gpk` from loopback/SD image; OSK typing via S161 input harness; screenshots for UI.
- **On device:** touch/OSK download/sideload walkthrough recorded when device available; parked otherwise.

## Risks
| Risk | Mitigation |
|---|---|
| Resume corrupts packages | Always verify full GPK1/SHA after resume; discard partials on mismatch; tests with truncated/modified fixtures |
| Queue state broken across reboot | Persist atomically and recover unknown states as failed/retryable; tests |
| ABI drift | Additive-only API + ADR + minor version + symbol tests; avoid touching frozen symbols |
| OSK integration regressions | Use broker path and input harness; test touch/controller parity |

## Result

Not yet — filled at close-out.
