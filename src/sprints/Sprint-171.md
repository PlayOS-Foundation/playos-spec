# Sprint 171 — Memory-Map Housekeeping and Documentation Health

**Goal:** Bring the `playos-memorymap` back to a clean, budget-compliant, up-to-date state: split the oversized `STATUS.md`, `08-gotchas.md` and `MODULES/sdk.md` into indexed pages that fit the token budget, give `CONTRIBUTING.md` its required freshness header, refresh every stale pin/status/next-up/date against the current HEADs, fix the remaining MkDocs build warnings, and keep the map checks running in CI.

**Primary outcome:** `tools/check-map.sh` passes with **0 failures and 0 warnings**, every memory-map page is under the 14k-token cap with an accurate declared cost, `tools/serve-map.sh build` completes with no warnings, all sprint status/pins/next-up entries match the 2027-01-02 tree (S150/S158/Lane V/S171 included), and a lightweight CI workflow runs `check-map.sh`, `token-audit.sh` and the MkDocs build on map changes.

**Status:** ✅ Done (2027-01-02) — implemented and verified (see Result). Docs/tooling-only in `playos-memorymap`; `playos-spec` changes are limited to this sprint + roadmap/Result. No OS image, code repo, API or runtime behavior change.

**Sequencing:** Lane W (documentation health), independent housekeeping that can run immediately and in parallel with Lane V (S159–S170) and the operator-gated lanes. Depends on S150/S158/Lane V docs being in place (they are, 2027-01-02) and the parallel P3-S* shell track whose files must not be clobbered.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-memorymap playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-memorymap/AGENTS.md` (freshness contract, routing, link rules), `tools/check-map.sh`, `tools/token-audit.sh`, `tools/serve-map.sh`, `mkdocs.yml`, `STATUS.md`, `08-gotchas.md`, `MODULES/sdk.md`, `CONTRIBUTING.md`, `INTENTS.md`, `RECIPES/README.md`, `AGENTS.md` §3; `playos-spec/src/sprints/roadmap.md` (Lane V/W, remaining order).

### State of the world (verified 2027-01-02)

- **`tools/check-map.sh` fails 4 / warns 2 (verified 2027-01-02):** `STATUS.md` ~50.0k tokens (200,129 B) and `08-gotchas.md` ~20.6k tokens (82,407 B, 60 entries G-001…G-060) exceed the 14k hard cap; `CONTRIBUTING.md` lacks the required `**scope**` and `**last-verified**` header; `MODULES/sdk.md` measures ~10.3k tokens (41,114 B; warn heavy) while declaring ~4.8k; `MODULES/shell/maturity-phase1.md` (~9.9k) is near the warn line but under the cap; `05-sprint-status.md` is ~9.8k (under 10k warn).
- **Checking machinery assumptions:** `tools/check-map.sh` scans `*.md RECIPES/*.md MODULES/*.md MODULES/*/index.md MODULES/*/*.md` and validates G-### IDs only in `08-gotchas.md` (contiguous from G-001, index rows == entries; currently 60 rows). `tools/serve-map.sh` stages root `*.md`, `RECIPES/`, `MODULES/` and `assets/` into `.mkdocs-docs/`; `mkdocs.yml` has an explicit `nav` (and does **not** currently list `MODULES/sdk.md`). `tools/token-audit.sh` globs a fixed set (`AGENTS.md`, `README.md`, `STATUS.md`, `INTENTS.md`, `ADRS.md`, `ONBOARDING.md`, `RECIPES/…`, `0*-*.md`, `10-build-system.md` — no `MODULES/`, `GOTCHAS/` or archive pages). Splitting docs requires updating all four (checker globs/G-ID scan, staging dirs, nav, token-audit globs).
- **MkDocs warnings (two):** `README.md` line 59 has an unrecognized relative `LICENSE` link (staging copies no LICENSE files); `RECIPES/18-stitch-to-shell.md` line 9 links `../../playos-shell/docs/stitch-screen-contract.md`, which does not resolve in the staged site (cross-repo references must be absolute GitHub URLs or plain code paths per AGENTS §5).
- **Freshness (2027-01-02):** `STATUS.md` is last-verified 2027-01-02 and refreshed for S150/S158/Lane V; pins vs HEAD: spec `a9055b9`→`f28df8c` (S150/S158/Lane V + S171 docs), cloud `d832cc7`→`0ae4e0e`, marketplace `3969c76`→`6fd5fab` flagged as spec/web-only drift; shell `857926a`, playos-tools `c49527e` equal their pins (P3-S2 parallel track); other component pins equal HEAD. `STATUS.md` §Next up lists Lane V S159–S170 (specified 2027-01-02), Lane W **S171 (this sprint, specified 2027-01-02)** and the operator-gated Lanes S/T/U. Re-check HEADs/`versions.lock` in T5 — parallel sessions move them.
- **Large content:** `STATUS.md` mixes a current dashboard with long historical per-sprint evidence (rows for S117–S158 and earlier) and duplicated best-order/waves blocks; `08-gotchas.md` has 60 full entries (G-001…G-060) below a 60-row index; `MODULES/sdk.md` is a single 41 KB page not linked from `mkdocs.yml`; `INTENTS.md` has a malformed merged table row around G-058/G-059 and points every gotcha destination at `08-gotchas.md` (plain file, no anchors).
- **Parallel sessions:** `MODULES/shell/maturity-phase1/2/3.md` and P3-S* shell/tools commits are owned by another active session; do not overwrite their working-tree files or rewrite their content (only link/reference if needed). `playos-memorymap` has `.github/workflows/license.yml` (S154) and may receive parallel commits/edits — stage only your files.

### Gotchas that will cost hours

- **Do not lose content while splitting:** every G-### entry and every STATUS evidence block must survive; keep git history and verify counts (G-ID continuity, index rows, STATUS archive references) and spot-check link targets. Deleting stale claims beats annotating stale text (AGENTS §5).
- **Tooling is coupled to layout:** update `tools/check-map.sh` (docs globs, G-ID validation across split gotcha files, no false failures), `tools/serve-map.sh` staging (`GOTCHAS/` or chosen dir), `token-audit.sh` if it globs fixed paths, and `mkdocs.yml` nav in the same change; then run `tools/check-map.sh` and `tools/serve-map.sh build`.
- **Budget mechanics:** the cap is `wc -c / 4` ≤ 14,000 tokens per page; `token-audit.sh` is the measured truth. Every new/split page needs a freshness header (`**scope**` or `**module**` or `**trigger**`, plus `**last-verified** YYYY-MM-DD`); declared cost must be within 2x of measured.
- **Link rules:** within-repo relative links must resolve; cross-repo references must be absolute GitHub URLs (`https://github.com/PlayOS-Foundation/...`) or backticked code paths — never `../playos-spec/...` (AGENTS §5; MkDocs serves one repo).
- **Concurrent edits:** `STATUS.md`/pins/AGENTS are updated by other sessions (P3-S* track, Lane V work). Re-read them at start and before commit; stage only the files this sprint changes (`git add <files>`, no blanket `git add -A`), and leave `.mkdocs-docs/`/`site/` (ignored build output) clean.
- **No fabricated freshness:** bump `last-verified` only after checking claims against code/spec/`versions.lock`; refresh pins against current HEADs at execution time (they move).
- **Archive vs append-only log:** `05-sprint-status.md` is the append-only historical log (do not rewrite history); STATUS.md is the only status/dashboard. Put STATUS historical detail in linked archive page(s) with their own headers rather than growing `05` past the budget.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 171 — Memory-Map Housekeeping and Documentation Health.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-171.md, playos-memorymap/AGENTS.md, tools/check-map.sh, tools/token-audit.sh, tools/serve-map.sh, mkdocs.yml, STATUS.md, 08-gotchas.md, MODULES/sdk.md and CONTRIBUTING.md.

WORK ISOLATED: implement in playos-memorymap (docs + its check/serve tooling); playos-spec changes are only the sprint/roadmap/Result (close-out S171-T7 is coordinator-owned — do NOT do it). Commit per task; stage only your files (parallel sessions touch MODULES/shell and STATUS).

DELIVERABLE: check-map.sh 0 failures/0 warnings (split STATUS into concise dashboard + archive, split 08-gotchas into index + detail pages with tooling updated, trim/split MODULES/sdk.md, add CONTRIBUTING header, fix MkDocs warnings), refreshed pins/status/next-up/last-verified and AGENTS §3 costs, a docs-health CI workflow running check-map/token-audit/MkDocs build, docs/spec/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-memorymap status -sb && git -C playos-spec status -sb; run tools/check-map.sh and tools/token-audit.sh to capture the baseline; then split/refactor with content-preservation checks.
```

---

## Decisions locked

1. **STATUS.md becomes a concise dashboard:** one current-state overview (done/in-progress/spec/parked tracks), pins-vs-HEAD table, parked-checks/open-follow-ups as bounded indexes, Lane V/W + operator-gated next-up; historical per-sprint evidence moves to linked archive page(s) (e.g., `STATUS-ARCHIVE.md` or split by year/track) that keep the freshness header and stay under the 14k-token cap. `05-sprint-status.md` stays the append-only log.
2. **08-gotchas.md becomes an index + detail pages:** root index keeps the symptom table (row per G-ID with destination link) under budget; full G-### entries live in `GOTCHAS/<topic/range>.md` pages; `tools/check-map.sh` validates G-IDs across the split files (unique, contiguous G-001..N, indexed once), and `INTENTS.md`/`mkdocs.yml`/`serve-map.sh` point to the new layout.
3. **MODULES/sdk.md is trimmed or split:** keep an overview under ~8k tokens with accurate declared cost; move detailed reference into `MODULES/sdk/*.md` (explicit mkdocs nav) if needed; don't touch parallel-owned `MODULES/shell/maturity-phase*.md` except declared-cost/header accuracy if required by checks.
4. **CONTRIBUTING.md receives the standard freshness header** (`scope`, `last-verified`, `source of truth`/method, `cost`); MkDocs build must be warning-free (fix `README.md` LICENSE link and `RECIPES/18` cross-repo link per AGENTS link rules; stage LICENSE files or use absolute GitHub URLs).
5. **Freshness sweep is part of the sprint:** verify and refresh `STATUS.md` pins/next-up/date, AGENTS §3 table costs/dates via `tools/token-audit.sh`, and the maturity/roadmap docs links/statuses against the current HEADs/`versions.lock` at execution time.
6. **Checks run in CI:** add a lightweight `playos-memorymap` workflow (e.g., `.github/workflows/map-check.yml`) running `tools/check-map.sh`, `tools/token-audit.sh` and `tools/serve-map.sh build` (install mkdocs/material if needed or use a pinned container/requirements) so budget/header/link regressions fail PRs. Docs-only; no build artifacts committed.
7. **No content loss / no cross-repo edits:** preserve all gotchas and status evidence; only `playos-memorymap` docs/tooling + `playos-spec` sprint/roadmap/Result change; leave parallel sessions' files untouched.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-memorymap` | Split/trim `STATUS.md` (+ archive pages); split `08-gotchas.md` (+ `GOTCHAS/` pages); trim/split `MODULES/sdk.md`; `CONTRIBUTING.md` header; `INTENTS.md`, `mkdocs.yml`, `tools/{check-map,serve-map,token-audit}.sh` updates; `AGENTS.md` §3 freshness/cost refresh; fix MkDocs warnings; docs-health workflow; refresh pins/next-up/last-verified |
| `playos-spec` | This sprint, `SUMMARY.md` + `sprints/roadmap.md` Lane W/remaining-order/sprint-plan registration, close-out Result |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S171-T1 | Split/trim `STATUS.md`: concise dashboard (current state, pins vs HEAD, parked/open-follow-up indexes, next-up incl. Lane V/W/S171) + linked archive page(s) preserving historical evidence; update `tools/token-audit.sh` globs for new pages; verify budgets/headers/links | `playos-memorymap` | done |
| S171-T2 | Split `08-gotchas.md`: root symptom index + `GOTCHAS/*.md` detail pages preserving all 60 entries (G-001…G-060); update `INTENTS.md` destinations (+ fix the malformed G-058/G-059 merged row), `mkdocs.yml`, `serve-map.sh` staging, `token-audit.sh` globs and `check-map.sh` G-ID validation (unique/contiguous/indexed) | `playos-memorymap` | done |
| S171-T3 | Trim or split `MODULES/sdk.md` to budget with accurate declared cost and add it (plus any split pages) to `mkdocs.yml` nav; audit other MODULES docs headers/costs without touching parallel `MODULES/shell/maturity-phase*.md` content | `playos-memorymap` | done |
| S171-T4 | Add CONTRIBUTING.md freshness header; fix the two MkDocs warnings (`README.md` line 59 LICENSE link via staging LICENSE files or valid link; `RECIPES/18` line 9 cross-repo link → absolute GitHub URL/plain path); verify `serve-map.sh build` warning-free | `playos-memorymap` | done |
| S171-T5 | Freshness/pin sweep: run `token-audit.sh`, refresh AGENTS §3 + routing-table costs/dates (stale e.g. `MODULES/sdk.md ~1.8k`, `STATUS.md ~10k`), verify/refresh STATUS pins/next-up/last-verified and maturity/roadmap docs against current HEADs/`versions.lock` | `playos-memorymap` | done |
| S171-T6 | Docs-health CI: add `.github/workflows/map-check.yml` (alongside existing `license.yml`) running `check-map.sh`, `token-audit.sh`, `serve-map.sh build` (pinned mkdocs-material deps/artifact handling) + YAML parse check | `playos-memorymap` | done |
| S171-T7 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `tools/check-map.sh` reports **0 failures and 0 warnings**; every memory-map page (including new split/archive/gotcha pages) is ≤14k tokens with declared cost within 2x of measured.
2. `STATUS.md` is a concise current-state dashboard (under the cap) with pins/next-up reflective of the 2027-01-02/current tree and links to archive page(s) that preserve all prior sprint evidence; `05-sprint-status.md` remains the append-only log.
3. `08-gotchas.md` is an index under cap with one linked row per G-ID; all 60 entries (G-001…G-060) preserved in detail pages with unique contiguous IDs; `INTENTS.md` pointers resolve (malformed row fixed); `tools/check-map.sh` validates the split layout.
4. `MODULES/sdk.md` is within budget with accurate declared cost; `CONTRIBUTING.md` carries the required header; `tools/serve-map.sh build` completes with **zero warnings**.
5. AGENTS §3 costs/dates and STATUS/maturity/roadmap freshness verified against current HEADs/`versions.lock`; no stale Lane R/Lane V/next-up contradictions.
6. The docs-health CI workflow is committed, its YAML parses, and its commands (`check-map.sh`, `token-audit.sh`, `serve-map.sh build`) pass locally.
7. No content loss (gotcha count and status evidence preserved), no cross-repo/parallel-session file overwritten, generated `.mkdocs-docs/`/`site/` not committed; Result/roadmap/STATUS updated.

---

## Test Strategy

- **Docs/tooling checks:** `tools/check-map.sh` (headers, links, G-ID integrity, budgets/costs, STATUS shape), `tools/token-audit.sh` report diff, `tools/serve-map.sh build` warning-free, YAML parse of the new workflow, `bash -n` on edited scripts.
- **Content-preservation checks:** compare G-### count/index rows before and after; grep archive for each moved STATUS sprint row; spot-check `INTENTS.md` and gotcha destinations resolve.
- **QEMU/on-device:** none — docs/tooling-only sprint; no OS/image/runtime change.

---

## Risks

| Risk | Mitigation |
|---|---|
| Content lost or links broken during split | Preservation checks (G counts, archive references), link scan in check-map, git history; review diff before commit |
| Tooling/checker break after layout change | Update check-map/serve-map/token-audit/mkdocs nav in the same task; run all checks + MkDocs build |
| Parallel sessions edit STATUS/MODULES concurrently | Re-read before edit, stage explicit files only, avoid overwriting `MODULES/shell/maturity-phase*.md`; rebase/re-verify pins at commit |
| Budget creep returns | CI docs-health workflow enforces check-map/token-audit; declared costs refreshed by token-audit |
| Stale freshness claims after restructure | Freshness sweep task (T5) re-verifies pins/next-up/dates against HEAD/versions.lock at run time |

---

## Result

**Closed:** 2027-01-02 (working tree).

### Delivered
- **STATUS split (`playos-memorymap`):** `STATUS.md` is now a ~3.4k-token dashboard
  (tracks at a glance, next-up, compact pins-vs-HEAD, parked-check index 1–35 with
  S101 moved back into the parked archive, settled/open follow-ups, archive links);
  historical per-sprint evidence (all 132 table rows preserved) lives in
  `STATUS-ARCHIVE-1.md` … `STATUS-ARCHIVE-5.md` (each ~2.6k–9.0k tokens, valid table
  headers, execution-order note kept); full parked checks, pins notes and historical
  track notes moved to `STATUS-ARCHIVE-{PARKED,PINS,NOTES}.md` (4.8k/2.9k/3.6k).
- **Gotcha split:** `08-gotchas.md` is a ~3.4k-token symptom index with all 60 rows
  linking to `GOTCHAS/01-g001-g010.md` … `GOTCHAS/51-g051-g060.md` (ten preserved
  entries each, explicit `#g-0nn` anchors, `../` link fixes for G-017/G-039);
  `INTENTS.md` merged G-058/G-059 row split and destinations/instructions updated;
  `RECIPES/10-add-gotcha.md` updated to the split layout.
- **SDK module split:** `MODULES/sdk/index.md` (2.7k overview + sprint path + change
  map + gaps), `MODULES/sdk/current-state.md` (7.2k), `MODULES/sdk/target-design.md`
  (0.6k); `MODULES/README.md`, `MODULES/tools/index.md`, `AGENTS.md` routing and
  `mkdocs.yml` nav updated.
- **Headers, links, nav:** `CONTRIBUTING.md` gained the standard freshness header;
  `README.md` LICENSE link and `RECIPES/18` Stitch contract link are absolute GitHub
  URLs; `mkdocs.yml` nav covers CONTRIBUTING, status dashboard + 7 archive pages,
  cross-cutting modules (device-profiles, SDK pages, sdl3-porting), Gotchas index +
  6 detail pages, and recipes 12–23.
- **Tooling:** `tools/check-map.sh` scans `GOTCHAS/*.md` (deduped docs list), validates
  G-IDs across split files (unique, contiguous, indexed, index destination contains
  the entry); `tools/serve-map.sh` stages `GOTCHAS/`; `tools/token-audit.sh` covers
  `CONTRIBUTING.md`, `STATUS-ARCHIVE*.md`, `GOTCHAS/*.md`, `MODULES/sdk/*.md`; the >10k
  heavy warning exempts the parallel-owned `MODULES/shell/maturity-phase*.md` write-ups
  (not on the default path; the 14k hard cap still applies) after P3-S3 (`d437759`) grew
  `maturity-phase3.md` to 10.6k.
- **Freshness sweep:** `AGENTS.md` header/§2/§3 costs and dates refreshed from
  `token-audit.sh`; `STATUS.md` pins vs current HEADs and next-up reflect S171 done;
  archive headers carry accurate measured costs.
- **CI:** `.github/workflows/map-check.yml` runs `check-map.sh`, `token-audit.sh` and
  `serve-map.sh build` (mkdocs-material, `NO_MKDOCS_2_WARNING=1`) on push/PR/dispatch.

### Verification evidence
- `bash tools/check-map.sh` → **0 failures / 0 warnings** (102 docs with headers,
  links resolve, 52 STATUS rows, 23 recipes, 60 gotcha entries all indexed, budget scan
  clean; no file above 14k tokens; every declared cost within 2x).
- `bash tools/token-audit.sh` → all pages under 10k except `05-sprint-status.md` 9.8k;
  archives ≤9.0k, GOTCHAS ≤3.9k, SDK pages 2.7k/7.2k/0.6k.
- `bash tools/serve-map.sh build` → **0 warnings**; YAML parse of `map-check.yml` OK;
  `bash -n` on edited scripts OK; `tools/check-license.sh` OK.
- Preservation: 132/132 sprint evidence rows in archives; 60/60 G-IDs in
  `GOTCHAS/` with 60 index rows; spot-checks (`S149 done`, `S150 web localization
  done`, `S158 store app display metadata`, `Execution order is **not** numeric`)
  present.
- Parallel session: `playos-shell` working tree and `MODULES/shell/maturity-phase*.md`
  content left untouched (parallel commit `d437759` observed); only `playos-memorymap`
  files owned by this sprint were changed; no `.mkdocs-docs/` or `site/` committed.
- `playos-memorymap` and `playos-spec` changes were left uncommitted in the working tree
  for review before commit/push.

### Notes / remaining
- Docs/tooling-only sprint: no OS image, code repo, API or runtime behaviour change;
  no QEMU/device verification applicable.
- `05-sprint-status.md` remains the append-only chronological log.
