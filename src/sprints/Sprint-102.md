# Sprint 102 — Shared Durable Store for Global and Per-Profile Persistence

**Goal:** Replace the duplicated ad-hoc JSON persistence code in the shell, init and the
account daemon with one hardened C99 store primitive that provides integrity checking,
atomic multi-generation writes, quarantine/recovery, optional writer locking, safe
global/profile path helpers and typed diagnostics — without changing the existing
on-disk schemas or losing any user data on upgrade.

**Primary outcome:** `settings.json`, `downloads.json`, `profiles.json` and the account
daemon's atomic writes go through the same shared store implementation; a corrupt or
torn store is detected by checksum, quarantined as `.bad`, and recovered from the newest
valid generation (`.bak`, then `.prev`); legacy plain-JSON files migrate transparently on
first load; host fault-injection tests prove recovery for truncated writes, bad CRC,
missing backups, ENOSPC/rename failures and lock contention, and the Ally shows the
migration and recovery working across reboot.

**Status:** ✅ Done (2026-12-25) — implemented and verified on host + Ally hot-swap; full image/OTA parked.

**Sequencing:** Follow-up to Sprint 101 (done) and the global Downloads queue
persistence; independent of the device-profile and Ally hardware lanes. Touches
`playos-runtime` (canonical store module), `playos-shell` (`settings.c`, `downloads.c`),
`playos-init` (`profiles.json`), `playos-cloud` (`daemon/` sealed-token atomic writes),
`playos-spec` (ADR + docs), `playos-refdistro` (packaging/pins) and `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-runtime playos-shell playos-init playos-cloud playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-shell/src/settings.c` + `settings.h` (Sprint 37/21
versioned store), `playos-shell/src/downloads.c` + `downloads.h` (Sprint 101 global
queue persistence), `playos-init/src/` profile store code (`profiles.json` writer),
`playos-cloud/daemon/src/seal.c` (sealed token atomic write), `playos-shell/tests/
test_settings.c` and `test_downloads.c`, and this sprint.

### State of the world (condensed — still authoritative)

- **Shell settings** (`playos-shell/src/settings.c`): system store
  `/data/config/settings.json` (time zone, HDMI mode, brightness, volume) and profile
  store `/data/profiles/<id>/settings/settings.json` (theme, accent, font, text scale,
  favorites…). It uses schema `v=1`, bounded reads (`16 KiB`), `.tmp` + `fsync` +
  rename + parent `fsync`, one `.bak`, corrupt `.bad` quarantine, debounce via
  `settings_mark_dirty`/`settings_flush` and host tests (`test_settings`).
- **Downloads queue** (`playos-shell/src/downloads.c`): device-global
  `/data/config/downloads.json` (`v=1`, `next_order`, items); same atomic/backup/bad
  pattern re-implemented there in Sprint 101; active transfers load as paused
  (`step="interrupted"`); dirty flag flushed about once per second and on clean
  shutdown; host tests in `test_downloads`.
- **Init profiles:** `playos-init` owns `/data/config/profiles.json` (atomic write +
  `profiles.json.bak`); `boot.json` on the ESP/`/boot` is init/update-owned with its
  own durability rules (do not break the A/B boot contract or `boot.json` schema).
- **Account daemon:** `/data/profiles/<id>/auth/refresh_token` is a binary sealed
  `PLSA1` file written atomically by `playos-cloud/daemon/src/seal.c`; `account.key` is
  0600 in a 0700 dir. The binary sealed format must not change in this sprint — only
  its atomic-write helper is unified.
- **Shared-store location constraint:** PlayOS has no generic storage repo. The
  canonical low-level C source should live beside other shared C code in
  `playos-runtime` (built as an internal `libplayos-store`, installed for staging) and
  be compiled into `playos-init` via its relative source path (the same pattern
  `playos-platform-api` uses for `playos-init/ipc`). Do not expose it in the public
  SDK ABI.
- **Existing on-disk files are v1 plain JSON** (`{"v":1,…}`) with no envelope/checksum;
  they must migrate silently on first load, keeping a `.legacy` copy (or `.bak`) so a
  downgrade/troubleshooting path remains.
- **S101 follow-ups on the Ally:** `dev-v0.3.26` image build is in flight; the current
  Ally runs hot-swapped shell/daemon/libplayos on 0.3.25 and the default
  `Player 1` profile is unlinked (re-link on-device after any wipe/clearing test).

### Gotchas that will cost hours

- **Do not change the payload schema of `settings.json`, `downloads.json` or
  `profiles.json`.** The store wraps/labels the payload; each subsystem still owns its
  own field validation, defaults and migration. Mixed old/new binaries must at least
  not silently destroy data.
- **`fsync` the parent directory after rename** (the existing settings code does this) and
  fsync the temp file before rename; a successful `write()` is not durability.
- **Never lock the path inode itself across rename**; use a separate `<path>.lock`
  (advisory `flock`) or an explicit single-writer API. A crash must not leave a stale lock
  that blocks all future loads — advisory locks release on process exit.
- **Checksum the exact bytes stored as `data`** and preserve them verbatim for the CRC
  check; re-serializing JSON before validating changes byte order/escapes and will
  create false corruptions.
- **Quarantine must not overwrite the only good copy:** keep the corrupt file as `.bad`
  (and at most one previous `.bad` as `.bad.1`), then try `.bak`, then `.prev`; never
  unlink a candidate before a newer generation has been validated.
- **Legacy detection must be narrow:** accept a file without the envelope only when
  `format` is absent and the subsystem's `v` is 1 and its schema validates; otherwise
  quarantine and fall back. Do not treat arbitrary JSON as valid.
- **Sensitive stores:** auth/token paths are `0600` in 0700 dirs and must not be
  world-readable; the store API must take an explicit mode and use `O_NOFOLLOW` on
  path components where feasible to avoid symlink tricks. Settings/downloads remain
  0644.
- **Recovery is observable:** emit one structured log line (recovered from `.bak`/`.prev`,
  quarantined, legacy-migrated) and expose a doctor counter; silent recovery hides
  real corruption.
- **Downloads/profiles are read by several modules:** keep `shell_downloads_*` semantics
  (`active`→paused only on load, `dirty`, ordering by `order`) and `settings_*` API
  unchanged; tests must keep passing with the store underneath.
- **Do not touch `boot.json` or the A/B update engine in this sprint** unless a narrow
  shared atomic-write helper is trivially safe; boot-chain writes remain
  update-manager-owned.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 102 — Shared Durable Store for Global and Per-Profile Persistence.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-102.md — the complete,
agent-ready spec. Also read playos-shell/src/settings.c, settings.h, downloads.c,
downloads.h, playos-init profiles.json writer, playos-cloud/daemon/src/seal.c, and the host
tests test_settings.c / test_downloads.c.

DELIVERABLE: one internal C99 `libplayos-store` (in playos-runtime) with a versioned
checksummed envelope, bounded reads, atomic temp+fsync+rename+dir-fsync, two backup
generations (.bak/.prev), corrupt .bad quarantine, optional advisory lock, explicit modes,
safe global/profile path helpers, typed results and recovery log; adopt it in shell
settings + downloads (legacy v1 migration, schemas unchanged), init profiles.json and the
account daemon atomic-write helper; add fault-injection tests (torn/truncated/bad-CRC,
missing backup, ENOSPC/rename failure, lock contention) and doctor diagnostics; verify on
the Ally; update spec/ADR/docs/pins.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-runtime status -sb && git -C playos-runtime log --oneline -3,
then read the files above. Commit per task. Run host tests (shell CTest, init CTest, daemon
CTest + mock integration), `playos-dev` doctor checks and the Ally hot-swap verification.
```

---

## Decisions locked

1. **Canonical implementation:** `playos-runtime/src/store.c` + `store.h`, built as an
   internal `libplayos-store` (no public SDK ABI change); `playos-shell` links it,
   `playos-init` compiles the same sources via relative path (like
   `playos-init/ipc`), `playos-cloud/daemon` compiles it for its atomic-write helper.
   An ADR (`ADR-0023 — Shared Durable Store`) records location, envelope and failure
   semantics.
2. **Envelope format (v1):**

   ```json
   {"format":"playos-store","v":1,"crc32":"1a2b3c4d","data":{...}}
   ```

   `crc32` is the IEEE CRC-32 of the exact bytes of the `data` value as written
   (including its JSON token bytes). Subsystem payloads keep their own `v`/schema inside
   `data`. Reads are bounded (per-store max, default 64 KiB; settings stays ≤16 KiB),
   reject unknown envelope versions, and never allocate unbounded memory.
3. **Write protocol:** create `<path>.tmp` with the target mode (`fchmod`), write,
   `fsync(fd)`, close, validate the freshly serialized envelope, rotate backups
   (`main`→`.bak`→`.prev`, copying or atomic-renaming with fsync), `rename(tmp, path)`,
   `fsync(parent dir)`. On any failure unlink `.tmp` and return a typed error; never
   leave a half-written `path`.
4. **Backups and recovery:** keep two generations (`<path>.bak` newest previous good,
   `<path>.prev` older). Load order: main → `.bak` → `.prev`. Corrupt/invalid candidates
   are quarantined as `<path>.bad` (existing `.bad` moved to `.bad.1`) with a log line
   naming the reason; the first valid generation wins and is returned with
   `STORE_RECOVERED_BAK` / `STORE_RECOVERED_PREV`.
5. **Locking:** writers acquire an advisory `flock` on `<path>.lock` (created 0600) for
   the save transaction; loads may skip locking or take shared lock. Lock contention
   returns `STORE_LOCKED` after a short bounded timeout; advisory locks release on crash.
   Single-writer shell loops remain lock-free per frame (lock only during flush).
6. **Modes and paths:** store API takes an explicit file mode (`0600` for auth/secret
   stores, `0644` for settings/downloads/profiles); `settings`/`downloads` keep their
   paths. Path helpers validate profile ids (`[a-z0-9][a-z0-9._-]{0,31}`), reject `..`
   and absolute components, and use `O_NOFOLLOW` where the platform supports it.
7. **Legacy compatibility:** on load, a plain file without `format` is accepted only
   when the subsystem's own `v` is 1 and its schema parses; it is migrated to the
   envelope on the next save and the old file is kept once as `<path>.legacy` (or `.bak`
   when the primary is replaced). `settings.json` (system and profile) and
   `downloads.json` must round-trip through migration with no user-visible change.
8. **Download queue semantics unchanged:** device-global store; active entries still
   become paused/interrupted on load; completed/failed/stopped entries remain; dirty
   debounce (~1 s) and clean-shutdown flush stay in the shell; `downloads.json` stays the
   path.
9. **Init and account daemon:** `profiles.json` uses the shared atomic+integrity writer
   with its schema unchanged (existing `profiles.json.bak` name honoured as `.bak`); the
   account daemon keeps the `PLSA1` sealed binary format and 0600/0700 permissions and
   uses the shared atomic temp/fsync/rename helper (no envelope around the binary token).
10. **Diagnostics:** every recovery/quarantine/migration emits a structured log line
    (`store: ...`); `playos-devd` doctor/status reports store files with `.bad`/`.bad.1`
    presence and last recovery count; no secret path contents are logged.
11. **Typed API:** `store_load`/`store_save` return a result code
    (`STORE_OK`, `STORE_MISSING`, `STORE_RECOVERED_BAK`, `STORE_RECOVERED_PREV`,
    `STORE_CORRUPT`, `STORE_VERSION`, `STORE_IO`, `STORE_ENOSPC`, `STORE_LOCKED`,
    `STORE_TOO_LARGE`, `STORE_INVALID`) plus an out-parameter detail string; callers keep
    their existing public APIs (`settings_*`, `shell_downloads_*`) unchanged.
12. **No schema-breaking change:** existing host tests `test_settings` and
    `test_downloads` must stay green; new store + fault tests are added and wired into
    the standard CTest suites.

---

## Design

### Store module API (sketch, C99)

```c
enum playos_store_result {
    STORE_OK = 0, STORE_MISSING, STORE_RECOVERED_BAK, STORE_RECOVERED_PREV,
    STORE_CORRUPT, STORE_VERSION, STORE_IO, STORE_ENOSPC, STORE_LOCKED,
    STORE_TOO_LARGE, STORE_INVALID
};

struct playos_store {
    char path[512];
    size_t max_bytes;        /* payload + envelope bound, 0 = 64 KiB */
    unsigned mode;           /* 0644 settings/downloads, 0600 secrets */
    int lock_timeout_ms;     /* 0 = no lock; default 250 ms */
};

int  playos_store_load(struct playos_store *st, char *payload, size_t payload_sz,
                       size_t *out_len, char *detail, size_t detail_sz);
int  playos_store_save(struct playos_store *st, const char *payload, size_t len);
int  playos_store_path_global(const char *root, const char *name, char *out, size_t out_sz);
int  playos_store_path_profile(const char *profiles_root, const char *profile_id,
                               const char *subdir, const char *name,
                               char *out, size_t out_sz);
uint32_t playos_store_crc32(const void *data, size_t len);
```

- Envelope parsing extracts the `data` byte slice verbatim; CRC check runs on that exact
  slice. Envelope fields are validated before touching subsystem data.
- Recovery/quarantine logging goes through a small callback or `PLAYOS_LOG_*` wrapper so
  host tests can capture it without a real logger.
- Fault injection seam: compile-time wrappers (or a `PLAYOS_STORE_FAULT` env for dev
  builds) around open/write/fsync/rename/close so host tests can simulate `ENOSPC`,
  partial write, rename failure and crash points (after tmp write, after backup rotation)
  without root or FUSE.

### Backup rotation

```text
save N:  tmp -> fsync -> (main -> .bak -> .prev) -> rename(tmp, main) -> fsync(dir)
load:    main -> crc -> OK
         main bad -> rename main .bad (+ .bad -> .bad.1) -> try .bak -> try .prev
```

### Adoption map

| Store | Path | Mode | Envelope payload |
|---|---|---|---|
| Settings (global) | `/data/config/settings.json` | 0644 | existing `settings` schema |
| Settings (profile) | `/data/profiles/<id>/settings/settings.json` | 0644 | existing profile schema |
| Downloads (global) | `/data/config/downloads.json` | 0644 | existing `downloads` schema |
| Profiles | `/data/config/profiles.json` | 0644 | existing `profiles` schema |
| Account tokens | `/data/profiles/<id>/auth/refresh_token` | 0600 | `PLSA1` binary (atomic-write helper only, no envelope) |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | This sprint; ADR-0023 (shared durable store); `playos-shell-spec.md` persistence note; roadmap/SUMMARY/Result |
| `playos-runtime` | `src/store.c/.h` canonical store (envelope, CRC32, atomic generations, quarantine, lock, path helpers, typed results, logging hook); CMake internal lib + install; unit/fault-injection tests |
| `playos-shell` | Adopt store in `settings.c` (system/profile, legacy migration) and `downloads.c` (global queue, legacy migration); keep `settings_*`/`shell_downloads_*` APIs and tests; add recovery/fault tests to CTest; link store |
| `playos-init` | `profiles.json` atomic/integrity writer via shared source; keep schema and `.bak`; host tests; no boot.json rewrite |
| `playos-cloud` | Daemon sealed-token atomic write via shared helper (binary format/permissions unchanged); CTest + mock integration stay green |
| `playos-refdistro` | Package/build wiring for `libplayos-store` and pins; Ally image verification |
| `playos-memorymap` | STATUS S102 row/pins; persistence gotchas/recipe note |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S102-T1 | Lock contract + ADR-0023: envelope, CRC slice rule, generation names, result codes, mode/path/lock semantics, legacy migration, adoption map | `playos-spec` | done |
| S102-T2 | Implement `libplayos-store` in `playos-runtime`: CRC32, bounded envelope parse/build, atomic save with `.tmp`/fsync/rename/dir-fsync, `.bak`/`.prev` rotation, `.bad` quarantine + recovery, advisory lock, path helpers, logging hook, fault-injection seam; CTest suite | `playos-runtime` | done |
| S102-T3 | Shell adoption: `settings.c` system/profile + `downloads.c` global through the store with legacy v1 migration and unchanged APIs/schemas; extend `test_settings`/`test_downloads`; CTest green; zero warnings | `playos-shell` | done |
| S102-T4 | Init `profiles.json` and account daemon sealed-token atomic writes through the shared helper; permissions and existing tests preserved; daemon CTest + mock integration green | `playos-init`, `playos-cloud` | done |
| S102-T5 | Diagnostics: structured recovery/quarantine/migration logs + `playos-devd` doctor/status report (`.bad` presence, last recovery); document paths; no secret content logged | `playos-cloud`, `playos-tools`/`playos-devd` | done |
| S102-T6 | Fault-injection + soak suite: torn/truncated store, bad CRC, missing/ corrupt backup, ENOSPC/partial write, rename failure, lock contention, migration round-trip, rapid save/load cycles; deterministic host tests | `playos-runtime`, `playos-shell` | done |
| S102-T7 | E2E + Ally: build image (or hot-swap) with new store; verify legacy settings/downloads migrate, corrupt store recovers from `.bak`/`.prev` on reboot, profile isolation and downloads global queue remain; screenshots/log evidence | `playos-refdistro`, `playos-memorymap` | done |
| S102-T8 | Close-out: Result, pins, roadmap/STATUS, park notes | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `libplayos-store` is the single implementation used by shell settings (global +
   profile), shell downloads, init `profiles.json` and the account daemon atomic-write
   path; no subsystem still maintains an independent temp/fsync/backup implementation for
   its JSON store (the sealed binary format remains `PLSA1`).
2. Every store write is atomic and durable: `.tmp` + `fsync` + backup rotation + rename +
   parent `fsync`; after a simulated crash between any two steps, loading yields either
   the old or new complete payload, never a truncated JSON or mixed generation.
3. Envelope CRC32 validates the exact `data` bytes; a single-byte corruption or
   truncation is detected, quarantined as `.bad` (previous `.bad` preserved as `.bad.1`),
   and recovery returns the newest valid generation (`.bak`, then `.prev`) with a typed
   `RECOVERED_*` result and log line.
4. Existing v1 plain-JSON `settings.json` (system and profile) and `downloads.json` load
   and migrate without user-visible change; a `.legacy`/backup copy is retained; a
   downgrade/rollback read still sees valid data or a documented fallback.
5. `settings_*` and `shell_downloads_*` APIs/semantics are unchanged: downloads remain
   device-global, active entries reload as paused/interrupted, dirty debounce (~1 s) and
   clean flush work, profile settings remain isolated per profile; `test_settings` and
   `test_downloads` pass plus the new fault-injection suite.
6. Init `profiles.json` keeps its schema and an atomic/integrity-protected write path;
   account tokens stay 0600 in 0700 dirs with `PLSA1` unchanged; daemon CTest + mock
   integration pass; `playos-init` host tests pass.
7. Locking is advisory and crash-safe: concurrent writers get `STORE_LOCKED` within the
   bounded timeout; a killed writer leaves no stale lock blocking later loads; no lock
   file is world-readable.
8. Diagnostics are visible without secrets: recovery/quarantine/migration log lines and
   `playos-devd` doctor/status report store `.bad` artifacts and last recovery; no
   token/password content is logged.
9. Host checks pass (`go test ./...` where touched, daemon CTest + mock integration,
   shell/platform API/init CTest, `tools/check-screen-wiring.sh`, `check-sprints.sh`,
   `mdbook build`); `playos-refdistro` pins are updated and the Ally demonstrates
   migration + recovery across a reboot (image/OTA or documented hot-swap evidence).
10. Spec Result filled; ADR-0023 accepted; `SUMMARY.md`/roadmap/STATUS updated; pins
    bumped.

---

## Test Strategy

- **Host unit (`ctest` in `playos-runtime`):** CRC32 vectors, envelope build/parse,
  bounded/oversized/malformed inputs, legacy detection, path helpers (profile id
  traversal/symlink rejection), modes, backup rotation, recovery order and quarantine
  naming.
- **Fault injection (`ctest`):** deterministic hooks for partial write, `ENOSPC`,
  `fsync` failure, `rename` failure, crash points (after tmp, after backup, before
  rename), corrupt primary/backup/prev, lock contention/killed holder, and rapid
  save/load soak. Tests must assert no `.tmp` leftover and old-or-new payload integrity.
- **Shell CTest:** existing `test_settings`/`test_downloads` extended with migrated
  legacy files and recovery-mid-test; zero-warning build.
- **Init / daemon CTest:** `playos-init` host tests (profiles store) and
  `playos-account` CTest + mock integration; permissions checks (0600/0700).
- **Real stack / Ally:** settings + downloads from 0.3.26-style plain files migrate to
  envelopes on first boot; corrupt a file on the Ally and reboot to observe `.bad` +
  recovery from `.bak`/`.prev` with logs; profile switch keeps settings isolated and
  downloads global; devd doctor reports recovery.
- **QEMU:** boot smoke to confirm no shell/init startup regression; no hardware-only
  mechanism is required for the store itself.

---

## Risks

| Risk | Mitigation |
|---|---|
| Data loss during migration/upgrade | Never replace a legacy file before a validated envelope is durable; keep `.legacy`/backup; migrate on save, not read; test with real settings/downloads fixtures |
| Torn write or crash between backup/rename | Temp+fsync+rename+dir-fsync and two generations; fault-injection crash points; load always validates CRC before use |
| Checksum false positives from reserialization | CRC over exact stored `data` bytes; parser slices bytes without re-encoding; golden tests with escapes/unicode |
| Locking deadlock or stale lock file | Advisory `flock` on `<path>.lock` with bounded timeout; release on process exit; test killed writer; never lock the renamed inode |
| Schema break or behavior change | Subsystem payloads and `settings_*`/`shell_downloads_*` APIs stay identical; existing tests retained; no boot.json rewrite |
| Secret exposure | Explicit 0600 mode for sensitive stores, 0700 dirs, no secret content in logs/doctor; permissions tests |
| Build coupling (init/shell/daemon sharing source) | Canonical source in playos-runtime with the same relative-path compile pattern as `playos-init/ipc`; Buildroot packaging/pin tests; no public SDK ABI change |
| Performance/disk wear in shell | Writes stay debounced (~1 s) and atomic; only on dirty state; measure no regression in shell frame cadence |

---

## Result (2026-12-25)

**Closed:** 2026-12-25 on `playos-runtime` `5172cb5`, `playos-init` `b58997f`,
`playos-cloud` `b2c4adb`, `playos-shell` `35f9c49`, `playos-refdistro` `f5c1eef`
(+ pins), `playos-spec` (ADR-0023 + this Result).

### Delivered

| Repo | Commit | Scope |
|---|---|---|
| `playos-runtime` | `5172cb5` | `libplayos-store` (`include/playos-runtime/store.h`, `src/store.c`): envelope `format/v/crc32/data` with IEEE CRC-32 over exact data bytes, bounded parse, atomic temp+fsync+backup rotation (`main → .bak → .prev`)+rename+dir-fsync, `.bad`/`.bad.1` quarantine + recovery order, advisory `flock` (`<path>.lock`) with timeout, explicit modes, safe global/profile path helpers, legacy plain-JSON accept + `.legacy` copy, typed results, logger hook, test fault injection; `test_store` covers CRC vector, round-trip, legacy, generations/quarantine, version rejection, too-large, all fault bits, lock contention, binary helper; `playos-runtime` CTest 3/3 |
| `playos-init` | `b58997f` | `profiles.json` load/save through the shared store (schema unchanged, `.bak` compatible, 64 KiB bound); CTest 12/12 |
| `playos-cloud` | `b2c4adb` | Account daemon `seal.c` uses `playos_store_write_atomic` for account key + sealed `PLSA1` tokens (0600, format unchanged); CTest 3/3 + daemon↔mock integration `OK` |
| `playos-shell` | `35f9c49` | `settings.c` (system + profile) and `downloads.c` (global queue) load/save via store with legacy migration; removed duplicated atomic/backup code; `test_downloads` extended (legacy downloads.json → `.legacy` + envelope, recovery/backup, bad version `.bad`); shell 21/21 CTest, zero new warnings |
| `playos-refdistro` | `f5c1eef` | Buildroot wiring (`playos-runtime` package staging copies `store.h`/`libplayos-store.a`; init/account `PLAYOS_STORE_*` opts; package rebuilds green), `playos-devd doctor` `stores` check (presence + `.bad`/`.bad.1` count) |
| `playos-spec` | ADR-0023 + Result | Shared durable store decision, shell spec note, roadmap/SUMMARY |

### Evidence

- `test_store`: 100% pass (including fault injection for ENOSPC/partial/fsync/rename/crash-after-tmp/crash-after-backup, lock contention, `.bak`→`.prev` recovery, `.bad`/`.bad.1` rotation, legacy, permissions 0600).
- `playos-init` 12/12; `playos-account` 3/3 + mock integration OK; `playos-shell` 21/21 (settings + downloads legacy migration tests); zero shell source warnings.
- Buildroot rebuild of `playos-runtime`, `playos-shell`, `playos-init`, `playos-account` succeeded; target binaries rebuilt; `playos-devd` host build green.
- **Ally hot-swap (0.3.25):** seeded legacy `downloads.json` with completed + paused entries; new shell loaded them (`.legacy` copy created), X clear-completed wrote a `playos-store` envelope (CRC + data), then after corrupting the primary and restarting, shell quarantined it to `.bad` and recovered the queue from `.bak` (`store: quarantined` / `store: recovered` in log; Downloads screen showed the remaining paused item); legacy `settings.json` / profile settings were copied to `.legacy`. Device restored to picker/physical controller; test download files/debug route removed.

### Parked

- Full Buildroot image/OTA containing S102 components (init + shell + account + runtime) is parked on the dev image build; Ally verification used hot-swapped shell/daemon on 0.3.25 (init PID 1 cannot be hot-swapped).
- `playos-devd doctor` `stores` check is host-build verified; on-device doctor output will be exercised with the next image.
- Legacy settings files remain plain JSON until the next settings save rewrites them as envelopes (by design); `.legacy` copies are kept.
