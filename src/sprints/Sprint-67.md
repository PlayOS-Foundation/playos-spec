# Sprint 67 — Faster CI Image Builds (Caching, ccache and Dev-Channel Split)

**Goal:** Cut the wall-clock time of PlayOS image builds without changing image contents or
runtime behavior: enable and cache Buildroot ccache, make the existing host-toolchain cache
actually skip rebuilt host packages by caching Buildroot build stamps, pilot target package
stamp/staging caching, provide a supported route to a persistent self-hosted builder, and
split `dev-v*` releases so the dev OTA channel only waits for the Ally dev build.

**Primary outcome:** a dev tag publishes the signed `dev-latest` update bundle without
waiting for Intel/prod artifacts; on a warm GitHub cache a dev image build reuses ccache and
host/package stamps, skips the host toolchain rebuild, and measurably improves wall time
while all images still boot/pass the existing checks and production lint.

**Status:** 🟡 Specified (2026-12-18) — implementation not started.

**Sequencing:** Build/developer-infrastructure sprint; independent of S62–S66 and product
lanes. Touches `playos-refdistro` (defconfigs, `.github/workflows/*`, `.github/actions`,
`scripts/setup-ubuntu.sh`, docs/recipes), `playos-spec` (this sprint, build docs), and
`playos-memorymap` (close-out). Does not change `playos-init`, `playos-compositor`,
`playos-runtime`, `playos-platform-api`, `playos-shell`, `playos-samples`, or graphics.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read `.github/workflows/dev-release.yml`, `release.yml`, `production-build.yml`,
`intel-build.yml`, `.github/actions/compute-pins/action.yml`, `Makefile` (local-package
`dirclean` rule), the defconfigs under `br2-external/configs/`, `scripts/setup-ubuntu.sh`,
`buildroot/Config.in` (`BR2_CCACHE*`) and `buildroot/package/ccache/ccache.mk`.
Also read `playos-memorymap/RECIPES/12-tag-driven-release.md`.

### State of the world (verified 2026-12-18)

- **Baseline timings (`dev-v0.3.8`, run `50177664204`):** ally-dev 3h13m, ally-prod 3h28m,
  intel-dev 3h12m; all three jobs run in parallel on `ubuntu-24.04` runners (4 vCPU,
  360-min timeout). `dev-channel` publishes `dev-latest` as soon as ally-dev finishes;
  `release` waits for all three.
- **Workflow caches today:** each target caches `buildroot/dl` (keyed by Buildroot commit)
  and `output/<target>/host` (keyed by toolchain pins + defconfig hash). There is **no**
  ccache cache and no build-stamp cache.
- **Why host cache is ineffective:** Buildroot package stamps live in
  `output/<target>/build/<pkg>/.stamp_*` (for example `host-gcc-final-15.3.0/.stamp_installed`),
  not in `output/<target>/host`. Restoring only `host/` leaves every host package without a
  stamp, so Buildroot re-runs the host toolchain/package builds. A local full Ally build has
  ~1.3 GB in `host/`, ~18 GB in `build/` (host-gcc-final alone ~2.1 GB).
- **Buildroot source:** `buildroot/Config.in` supports `BR2_CCACHE`, `BR2_CCACHE_DIR`
  (default `$HOME/.buildroot-ccache`, overridden by `BR2_CCACHE_DIR` env), 
  `BR2_CCACHE_INITIAL_SETUP`, and `BR2_CCACHE_USE_BASEDIR` (default y). No PlayOS defconfig
  currently sets any of them. Buildroot builds `host-ccache` when enabled.
- **Local-package rule:** `Makefile` `ally-build`/`intel-build`/etc. explicitly run
  `<pkg>-dirclean` for every local-site package (`PLAYOS_LOCAL_PACKAGES`, 14 packages) before
  the build so source edits are picked up; this is intentional and must stay for correctness
  (or be replaced by an explicit local-package rsync/rebuild mechanism, not silently removed).
- **Dev/publish contract:** `dev-release.yml` on `dev-v*` builds dev-channel update bundle:
  `output/release/playos-dev-rog-ally-update.playosb` + signed `playos-update.json` +
  `.sig`, uploaded to the fixed `dev-latest` prerelease (`gh release upload --clobber`).
  `workflow_dispatch` is a dry run and publishes nothing. Production is `release.yml` on
  `v*` tags; Intel/prod jobs also produce dev release artifacts in `dev-release.yml`.
- **GitHub cache budget:** repositories get ~10 GB of Actions cache (LRU eviction). Any new
  cache must stay bounded and keyed so stale toolchains cannot be reused. Action cache keys
  are immutable per exact key; use a rolling key + `restore-keys` or explicit
  restore/save actions.
- **No workflow run should change image contents:** cache/ccache changes are build-speed only;
  versions, defconfigs' runtime behavior, release assets and signatures must remain identical.

### Gotchas that will cost hours

- **Buildroot does not invalidate ccache when the compiler changes.** Key the ccache cache on
  the toolchain pins (`compute-pins.outputs.toolchain`), kernel/buildroot pins and the
  defconfig hash; document `ccache -C`/cache-version bump (e.g. `ccache-v1-`) for manual purge.
  Enable `BR2_CCACHE_USE_BASEDIR=y` so absolute paths do not destroy hits between runners.
- **Partial path caches:** restoring `output/<target>/host` without
  `output/<target>/build/host-*/.stamp_*` does not skip Buildroot packages. When adding stamp
  patterns verify in the build log that host packages are skipped, not just that files
  exist. Never cache a `.stamp_*` without the corresponding installed files (and vice versa).
- **Target cache pilot is riskier:** caching `target/` + `staging/` + target-package stamps
  can mask a missing dependency or stale symlink; validate with a clean-tree smoke (QEMU boot
  or Ally deploy checks) and keep it behind a workflow env/repo flag until proven. Do not
  combine it with the host stamp cache in the same first test run.
- **Local packages are dirclean'ed** on every Makefile build; caching their build dirs is
  pointless unless the Makefile behavior is changed (out of scope unless explicitly proven).
- **GitHub cache mechanics:** exact keys cannot be updated; use
  `actions/cache/restore` + `actions/cache/save` with a date/run suffix and stable
  `restore-keys` prefix, or versioned keys accepted to be one run behind. Watch the 10 GB cap
  and upload/download duration (a multi-GB cache can cost minutes of wall time).
- **Self-hosted runner security:** never run untrusted PR code on a persistent builder with
  secrets/release write permissions; restrict to `dev-v*`/`v*` tag pushes or protected
  branches, clean the workspace/output between runs, and follow rollout/runbook rules.
- **Dev-channel split must keep artifact semantics:** `workflow_dispatch` stays dry-run; tag
  pushes still publish `dev-latest` with the exact fixed asset names; production `v*` flow is
  unchanged. Do not let Intel/prod failures block dev OTA publication.
- **Do not touch image content:** keep `PLAYOS_RELEASE_VERSION`, build-info, signing, manifest
  names, bundle format and production lint unchanged. Cache changes must be invisible to the
  image.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 67 — Faster CI Image Builds (Caching, ccache and Dev-Channel Split).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-67.md — the complete,
agent-ready spec. Also read playos-refdistro/.github/workflows/{dev-release,release,
production-build,intel-build}.yml, .github/actions/compute-pins/action.yml, Makefile,
br2-external/configs/*defconfig, scripts/setup-ubuntu.sh, buildroot/Config.in ccache options,
playos-memorymap/RECIPES/12-tag-driven-release.md.

WORK ISOLATED: implement only in playos-refdistro (workflows, actions, defconfigs, setup
script, docs), plus playos-spec docs and playos-memorymap close-out. Every runtime repo
(playos-init/compositor/shell/runtime/platform-api/samples) is read-only. Close-out task
S67-T7 is coordinator-owned — do NOT do it.

DELIVERABLE: warm-cache image builds measurably faster via Buildroot ccache + host build
stamp caching (and a validated target-cache pilot); dev-v* tags publish dev-latest without
waiting for Intel/prod jobs; a documented self-hosted builder route; all images still build,
boot/smoke and pass production lint with unchanged contents/signing.

FIRST ACTIONS: verify clean repos, analyze the latest build timings/cache paths, implement
T1–T5 in small commits, run a dry-run workflow to validate caches, measure before/after and
record evidence. Do not publish tags/releases during development (workflow_dispatch is dry
run).
```

---

## Decisions locked

1. **ccache everywhere:** enable `BR2_CCACHE=y`, `BR2_CCACHE_USE_BASEDIR=y` and a bounded
   `BR2_CCACHE_INITIAL_SETUP` (max-size, e.g. `-M 5G`; pick a value that fits the repo cache
   budget) in all PlayOS defconfigs (`ally`, `ally_production`, `intel_pc`, `qemu`,
   `emulator`). Cache `BR2_CCACHE_DIR` (or `$HOME/.buildroot-ccache` if default is retained)
   in `dev-release.yml`, `release.yml`, `production-build.yml`, `intel-build.yml` (and
   qemu/emulator workflows if present). Keys include `compute-pins.outputs.toolchain` +
   `hashFiles(defconfig)` + a cache schema/version prefix; keep ccache stats (`ccache -s`)
   in the job log/summary for hit-rate evidence.
2. **Host cache correctness:** cache `output/<target>/host` **together with**
   `output/<target>/build/host-*/.stamp_*` (and any host meta/config files Buildroot needs)
   under the existing host cache key; verify Buildroot logs show host packages skipped on
   restore. Do this for ally-dev, ally-production, intel (and release workflow). Do not
   widen the key to component SHAs — only Buildroot/kernel/toolchain/defconfig changes may
   invalidate it.
3. **Target cache pilot (safe, measured):** add an opt-in workflow flag/env
   (`CACHE_TARGET=1`, e.g. repo variable) for the ally-dev job caching
   `output/ally/target`, `output/ally/staging` and target-package `.stamp_*`; validate with
   clean-checkout restore + QEMU boot or Ally smoke and compare image hash/contents against an
   uncached build before enabling by default. If restore proves unsafe, document negative
   result and keep host+ccache only.
4. **Persistent builder route:** provide a documented, opt-in `runs-on: [self-hosted, linux,
   playos-builder]` path (workflow input or repository variable) plus setup/cleanup/security
   runbook (labels, retention of `output/`/`dl/`, no untrusted PRs, rotation, rollback to
   GitHub-hosted runner). Do not provision a runner from this repo/CI; add a smoke/health
   check step when the label is selected.
5. **Dev-channel split:** on `dev-v*` tags, publish `dev-latest` from the Ally dev job
   without waiting for Intel/prod builds; move Intel/prod/USB full-artifact builds to a
   manually dispatched (or separate workflow) full dev release, preserving existing release
   assets for when it runs. Keep `workflow_dispatch` dry-run semantics. Update recipe 12 and
   any workflow docs/checks.
6. **Measurement and rollback:** record cold vs warm timings and ccache hit rates for each
   target; every workflow change must be testable with `workflow_dispatch` dry runs and
   revertible by one commit. No image/runtime behavior change; production lint/signing/
   manifest checks stay.

---

## Design

### Caching layers (ordered)

```
Layer 0  buildroot/dl                 downloads           already cached by Buildroot pin
Layer 1  host toolchain + stamps      host gcc/glibc/etc  FIX: add build/host-*/.stamp_*
Layer 2  ccache (~/.buildroot-ccache) C/C++ object cache  NEW: BR2_CCACHE + rolling cache
Layer 3  target/staging + stamps      target packages     PILOT: opt-in, verify contents
Layer 4  self-hosted persistent output/                   documented opt-in runner
```

- Keep `dl` key unchanged (Buildroot commit). Add ccache key prefix
  `ccache-v1-<os>-<toolchain>-<defconfig-hash>` with rolling run suffix and
  restore-keys prefix; upload only on successful image build; cap cache size with
  `BR2_CCACHE_INITIAL_SETUP="--max-size=5G"` (tune to budget).
- Cache save ordering: save after build completes; `actions/cache/save` with
  `if: always()` for ccache, only if workspace exists. Use `actions/cache/restore` first and
  save under `...-${{ github.run_id }}`.
- Host/stamp restore: restore pair; Buildroot re-validates configs; if toolchain defconfig
  hash changes, old stamps are not restored (key miss).
- Target pilot: isolated flag; verify by comparing `rootfs.squashfs` file list/hash and
  booting QEMU (`scripts/qemu-boot-check.sh`) with/without cache.
- Dev workflow: split jobs/workflows:
  - `dev-channel.yml` (or `dev-release.yml` on tag): `ally-dev` + `dev-channel` only.
  - `dev-full` (workflow_dispatch, or keep existing full workflow dispatch): `intel-dev`,
    `ally-prod`, release artifacts/checksums; same build scripts include caches.
  - Keep `release.yml` production path using the same ccache/host cache improvements.

### Runner / security

- Add optional `runs-on` expression driven by repository variable
  `PLAYOS_BUILDER` (default `ubuntu-24.04`; when set to `[self-hosted,linux,playos-builder]`
  selected jobs use it) or an input on `workflow_dispatch`; document that self-hosted is
  only for trusted tag/branch builds.
- Add a preflight step for self-hosted: check `df`, `nproc`, `ccache`, clean stale temp
  staging, never print tokens; keep `PLAYOS_RELEASE_VERSION` and signing keys untouched.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Enable ccache in all defconfigs; update `dev-release.yml`, `release.yml`, `production-build.yml`, `intel-build.yml` (and qemu/emulator workflows if applicable) with ccache + host-stamp + optional target caches; split dev-channel workflow; add self-hosted runner option and docs/scripts (`docs/ci-build-cache.md`, recipe 12 update); verify dry runs and image/signing invariants |
| `playos-spec` | This sprint; update build/CI docs if workflow semantics change; register SUMMARY/roadmap |
| `playos-memorymap` | Close-out: recipe 12/13 and CI/build notes, STATUS row 67 |

No changes to runtime source repos, platform API, bundles, signing keys, or image contents.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S67-T1 | Enable `BR2_CCACHE` (+ basedir/max-size) in every PlayOS defconfig; add ccache restore/save caching to dev/prod/intel image workflows keyed on toolchain/defconfig/schema; log ccache stats | `playos-refdistro` | not started |
| S67-T2 | Fix host cache to restore `output/<target>/host` together with `output/<target>/build/host-*/.stamp_*` (and required host config); prove Buildroot skips host packages on a warm restore | `playos-refdistro` | not started |
| S67-T3 | Target/staging stamp cache pilot behind `CACHE_TARGET=1` for ally-dev; validate clean restore with QEMU/boot smoke and content comparison; enable or document negative result | `playos-refdistro` | not started |
| S67-T4 | Add opt-in self-hosted builder routing (repository variable/input) + preflight/cleanup/security runbook and fallback; no test PRs/secrets on builder | `playos-refdistro` | not started |
| S67-T5 | Split dev OTA: `dev-v*` tag runs Ally dev + signed dev-latest publish without Intel/prod; full dev artifacts move to manual/dispatch workflow; keep dry-run and release contracts; update recipe 12 | `playos-refdistro` | not started |
| S67-T6 | Measure and validate: dry-run workflows, ccache hit rates, host-package skip evidence, before/after wall times per target, image contents/signing/production lint unchanged, cache budget check, QEMU/Ally smoke | `playos-refdistro` | not started |
| S67-T7 | Close-out: Result with before/after timings, cache key/size policy, runner/security notes, rollback instructions; update pins/roadmap/STATUS/memory-map and run `check-sprints.sh`/`mdbook`/`check-map.sh` | `playos-spec`, `playos-memorymap` | not started |

---

## Acceptance Criteria

1. **ccache:** `BR2_CCACHE=y` and basedir are active for Ally dev/prod, Intel, QEMU and
   emulator builds; a warm cache run reports non-zero ccache hits in job logs; cache keys
   include toolchain/defconfig/schema and are invalidated on pin changes; cache size is
   bounded and within the repo cache budget.
2. **Host stamp cache:** a warm run restores `output/<target>/host` + host stamps and the
   Buildroot log proves host toolchain/package builds are skipped; a pin change misses the
   cache cleanly.
3. **Target pilot:** opt-in target cache either passes content/smoke validation and is
   documented for enablement, or is rejected with recorded evidence and stays off; no
   stale/mismatched image can be produced by cached state.
4. **Self-hosted route:** documented, opt-in, label/variable-driven, with preflight,
   cleanup, security constraints and fallback; GitHub-hosted remains default.
5. **Dev split:** pushing `dev-v*` publishes `dev-latest` (same fixed assets + signatures)
   from the Ally dev job without waiting for Intel/prod; full dev artifacts remain available
   via dispatch; `workflow_dispatch` still publishes nothing; production `v*` flow and
   signing/manifest contents are unchanged.
6. **Evidence & docs:** before/after timings, ccache stats, host-skip excerpts, cache sizes,
   and dry-run run URLs recorded in Result; recipe 12 / build docs updated; spec/map checks
   clean.

---

## Test Strategy

- **Static/workflow validation:** `actionlint` or YAML parse/`gh workflow view`; ensure
  `compute-pins` keys and cache paths exist; `bash scripts/verify-versions.sh versions.lock`.
- **Dry-run CI (`workflow_dispatch`):** trigger ccache/host-cache-enabled dev and prod/dry
  workflows; inspect logs for ccache hits and skipped host packages; compare artifact
  contents/signing and production lint against the pre-change run.
- **Warm vs cold measurement:** record wall time for ally-dev, ally-prod, intel-dev on first
  cache-seeding run and subsequent warm run; record `ccache -s` hit/miss and cache sizes.
- **Target cache validation:** restore from a clean checkout, build, compare
  `rootfs.squashfs` contents (`unsquashfs -ll`) or image checksum against uncached build,
  run QEMU boot check or Ally smoke before enabling.
- **Dev-channel split:** on a test tag/dispatch path verify `dev-latest` update manifest
  points to the new version/bundle; verify full dev workflow still produces Intel/prod
  artifacts; check `workflow_dispatch` does not publish.
- **Docs/checks:** `tools/check-sprints.sh`, `mdbook build`, `playos-memorymap` `check-map.sh`.

---

## Risks

| Risk | Mitigation |
|---|---|
| Stale ccache across compiler/toolchain changes corrupts builds | Key ccache on toolchain/defconfig/schema; document purge and cache version bump; verify warm build/smoke |
| Restoring host stamps without matching host files (or vice versa) breaks Buildroot state | Cache host/ and stamp patterns as one pair under same key; verify skips and clean pin-miss; test in dry run |
| Target cache produces stale/mismatched image | Opt-in pilot only after content/smoke comparison; keep disabled by default until proven; clear flag to rebuild |
| GitHub cache >10 GB / slow upload dominates savings | Bound ccache max-size; rolling cache with restore keys; measure cache upload/download time; keep target cache optional |
| Self-hosted runner security/availability | Opt-in only, trusted tag/branch builds, no untrusted PRs/secrets on host, cleanup/preflight, fallback to GitHub-hosted |
| Dev-channel split removes artifacts consumers expect | Preserve full dev workflow on dispatch; document changed tag behavior; keep fixed dev-latest asset names/signatures |
| Image/release content changes accidentally | No runtime/defconfig behavior changes; diff built file lists and signatures; production lint/dry run |

---

## Result

**Closed:** TBD at close-out.
