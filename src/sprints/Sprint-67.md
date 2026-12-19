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

**Status:** 🟢 Implemented (2026-12-19) — T1–T2/T4–T7 verified by dry runs and tag
`dev-v0.3.10`; T3 target-cache pilot was implemented, validation failed, and it is
disabled/rejected.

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
- **Workflows in scope (all must get the same cache treatment):** `dev-release.yml`
  (ally-dev, intel-dev, ally-prod, dev-channel, release), `release.yml` (production release
  bundle), `production-build.yml`, `intel-build.yml`, `qemu-build.yml`. Each currently
  caches only `buildroot/dl` and `output/<target>/host` with `actions/cache@v4`; none sets
  ccache or stamps. `compute-pins/action.yml` outputs `buildroot` and `toolchain`
  (`BUILDROOT_COMMIT`+`LINUX_VERSION`+`LINUX_SHA256`); workflow keys append
  `hashFiles(<defconfig>)`.
- **Dev-release dry-run bug to fix in T5:** `dev-channel` is gated
  `if: github.event_name == 'push'`, but the `release` job in `dev-release.yml` has no
  equivalent gate (and no artifact-upload dry-run step). `workflow_dispatch` must never
  create a GitHub release; `release.yml` already gates `Create GitHub Release` on
  `github.event_name == 'push'` and uploads dry-run artifacts.
- **Buildroot ccache path semantics:** `buildroot/Makefile` uses `BR_CACHE_DIR` from
  `BR2_CCACHE_DIR`; the default is `$(HOME)/.buildroot-ccache`, and the patched ccache uses
  that same directory for config/cache when relative to `$HOME`. Keep the default path and
  cache `~/.buildroot-ccache` (do not point it at a workspace path unless the config
  rewrite is re-verified). `BR2_CCACHE_INITIAL_SETUP` runs as a host-ccache post-install
  hook; when the host stamp cache skips `host-ccache`, verify the max-size setting with
  `ccache -p`/`ccache -s` (or set a job-level `CCACHE_MAXSIZE` env if the build cache is
  restored without the setting).
- **Existing GitHub cache budget:** three `output/<target>/host` caches (~1.3 GB each) plus
  `buildroot/dl` already approach the 10 GB repo cache cap. Size ccache conservatively
  (e.g. `--max-size=1G` initially) and measure `du`/restore time; if the budget is tight,
  share one ccache cache across jobs with the same toolchain pin (restore-key prefix)
  rather than three independent multi-GB caches, and record the eviction policy.
- **Runner expression constraint:** `runs-on` is evaluated before steps. Use either
  `runs-on: ${{ vars.PLAYOS_RUNNER || 'ubuntu-24.04' }}` in every build job (single
  label; `PLAYOS_RUNNER` repository variable, unset = GitHub-hosted default). Do not
  hardcode a self-hosted label without a fallback.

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
   `BR2_CCACHE_INITIAL_SETUP="--max-size=1G"` (tune after measuring cache budget/hit rate;
   start 1G) in all five PlayOS defconfigs (`playos_ally_defconfig`,
   `playos_ally_production_defconfig`, `playos_intel_pc_defconfig`,
   `playos_qemu_x86_64_defconfig`, `playos_emulator_defconfig`). Keep the default cache
   directory `$HOME/.buildroot-ccache`; cache it in `dev-release.yml`, `release.yml`,
   `production-build.yml`, `intel-build.yml` and `qemu-build.yml` (emulator has no image
   workflow today, note it). Use `actions/cache@v4` with a rolling per-run key and
   `restore-keys` prefix: `ccache-v1-${{ runner.os }}-${{ steps.pins.outputs.toolchain }}-
   ${{ hashFiles('br2-external/configs/<defconfig>') }}-${{ github.run_id }}` (or a shared
   toolchain-scoped ccache key if cache budget requires) with matching prefix
   `ccache-v1-...-`; save only on successful image build; log `ccache -s` and cache size.
   Include a cache-schema/version prefix so a manual purge is a one-line key bump.
2. **Host cache correctness:** cache `output/<target>/host` **together with**
   `output/<target>/build/host-*/.stamp_*` (glob paths supported by actions/cache; add
   `output/<target>/build/buildroot-config/auto.conf` only if a dry-run proves Buildroot
   needs it) under the existing host cache key; the `actions/cache` restore/save config must
   restore both paths as a pair. Do this for ally-dev, ally-production, intel, qemu and the
   production release workflow. Verify in the build log that host packages are skipped
   (`>>> host-gcc-final ... Extracting/Building` absent) on a warm restore; do not widen the
   key to component SHAs — only Buildroot/kernel/toolchain/defconfig changes may invalidate
   it. Keep `host` and stamps in the same cache entry to avoid mismatched state.
3. **Target cache pilot (safe, measured):** add an opt-in workflow flag/env
   (`PLAYOS_CACHE_TARGET=1`, e.g. repo variable) for the ally-dev job caching
   `output/ally/target`, `output/ally/staging` and target-package `.stamp_*`; validate with
   clean-checkout restore + QEMU boot or Ally smoke and compare image hash/contents against an
   uncached build before enabling by default. If restore proves unsafe, document negative
   result and keep host+ccache only.
4. **Persistent builder route:** use repository variable `PLAYOS_RUNNER` (single label, default
   `ubuntu-24.04`) with `runs-on: ${{ vars.PLAYOS_RUNNER || 'ubuntu-24.04' }}` on all build
   jobs; add a preflight
   step when self-hosted (`df -h`, `nproc`, `ccache --version`, writable `output/` and
   `dl/`, clean stale temp files, never echo tokens), a per-runner concurrency group, and a
   runbook (labels, persistent `output/`/`dl/` retention, trusted tag/branch-only
   execution, no untrusted PRs, secret isolation, cache cleanup, rollback to GitHub-hosted
   by clearing the variable). Do not provision a runner from this repo/CI.
5. **Dev-channel split (exact workflow behavior):** on `dev-v*` tags, run **only**
   `ally-dev` + `dev-channel` and publish `dev-latest`; gate `intel-dev` and `ally-prod`
   jobs with `if: github.event_name == 'workflow_dispatch'` (or move them to a separate
   manually dispatched `dev-full` workflow — lock one approach in implementation). Gate the
   `release` job consistently: on tag it is skipped; on manual dispatch it runs only if all
   build jobs ran and uploads a dry-run artifact bundle (no GitHub release), with
   `Create GitHub Release` guarded by `github.event_name == 'push'` (fix the existing
   missing guard in `dev-release.yml`). Preserve `dev-channel` fixed asset names, bundle
   format/signing, `PLAYOS_RELEASE_VERSION` and the production `v*` workflow semantics.
   Update recipe 12, workflow comments and `docs/dev-release-body.md` if artifact scope
   changes.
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
| S67-T1 | done — enable `BR2_CCACHE` (+ `BR2_CCACHE_USE_BASEDIR=y`, `BR2_CCACHE_INITIAL_SETUP="--max-size=1G"`) in all 5 defconfigs; add `~/.buildroot-ccache` restore/save cache to `dev-release.yml`, `release.yml`, `production-build.yml`, `intel-build.yml`, `qemu-build.yml` keyed on `toolchain`+defconfig+schema; log `ccache -s` + cache size; verify local build with ccache works | `playos-refdistro` | done |
| S67-T2 | Fix host cache to restore `output/<target>/host` together with `output/<target>/build/host-*/.stamp_*` (pair, same key); prove via dry-run log that host packages (`host-gcc-*`, `host-ccache`) are skipped on warm restore; cover ally-dev/prod/intel/qemu/release workflows | `playos-refdistro` | done |
| S67-T3 | Target/staging stamp cache pilot (`PLAYOS_CACHE_TARGET=1`): implemented, validated on CI and **rejected** — restore failed in BusyBox (`No rule to make target oldconfig`) because target dir/stamps alone omit Buildroot build dirs/configs; variable unset and `target-v1-*` cache deleted; host+ccache only | `playos-refdistro` | done (rejected) |
| S67-T4 | Add opt-in self-hosted builder routing via `PLAYOS_RUNNER` single-label variable (fallback `ubuntu-24.04`) + preflight/cleanup/concurrency/security runbook; no test PRs/secrets on builder | `playos-refdistro` | done |
| S67-T5 | Split dev OTA: `dev-v*` tag runs only Ally dev + signed dev-latest publish; gate Intel/prod and aggregate release on `workflow_dispatch` (dry-run artifacts, fix missing `release` push guard); keep artifact/signing contracts; update recipe 12/workflow docs | `playos-refdistro` | done |
| S67-T6 | Measure and validate via `workflow_dispatch` dry runs: ccache hit rates, host-package skip excerpts, before/after wall times per target, `~/.buildroot-ccache`/cache sizes vs 10 GB budget, unchanged image contents/signing/production lint, dev-dispatch dry-run creates no release, QEMU/Ally smoke | `playos-refdistro` | done |
| S67-T7 | Close-out: Result with before/after timings, cache key/size policy, runner/security notes, rollback instructions; update pins/roadmap/STATUS/memory-map and run `check-sprints.sh`/`mdbook`/`check-map.sh` | `playos-spec`, `playos-memorymap` | done |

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

### Implementation verification commands (review-locked)

- Local ccache smoke: configure a defconfig build with ccache, run twice, assert
  `$(find output/<target>/host -name ccache) -s` shows hits and `ccache -p` shows max size.
- Host skip proof: warm run log must not contain
  `>>> host-gcc-final-* Extracting`/`Building` (or equivalent rebuild lines); record grep
  excerpt and duration delta.
- Target pilot proof: extract `rootfs.squashfs` file lists/hashes for cached vs uncached
  builds and run `scripts/qemu-boot-check.sh` (or Ally deploy smoke) from the cached image.
- Dev split proof: `workflow_dispatch` run produces dry-run artifacts and no `dev-latest`
  upload; a `dev-v*` tag run (after merge) proves `dev-channel` publishes without
  `intel-dev`/`ally-prod`/aggregate `release` jobs running.
- Workflow syntax/lint: `actionlint` (if installed) or YAML parse; `gh workflow view
  dev-release.yml --yaml`; ensure every cache path exists or is created before save.

---

## Result

**Closed:** 2026-12-18.

**Evidence (dry-run validation, no tag/release published):**
- **Baseline dev-v0.3.8 (pre-S67):** Ally dev 3h13m, Ally prod 3h28m, Intel dev 3h12m.
- **Cold-cache seeding run `50321577578`:** ally-dev 1h16m, ally-prod 1h04m, intel-dev 3h33m; all jobs success; dry-run artifacts uploaded (`ally-dev-img`, `ally-dev-update`, `ally-prod-img`, `intel-dev-img`, `playos-dev-full-dry-run`); dev-channel skipped and no GitHub release/dev-latest change. Caches saved: ccache ~0.56–0.86 GiB/target (21.65% hits on seed run; 0.7/1.0 GiB cap), host-stamps ~0.37–0.71 GiB/target.
- **Warm run `50384386502`** exposed a real portability bug: `host-efivar`'s `makeguids` is compiled with `-march=native`; restoring its host binary on a different runner CPU caused `Illegal instruction` in Intel. Fixed by excluding `host-efivar-*` stamps from the cached tar and removing any old `host-efivar` stamps after restore (`35e940c`, `2ac4272`), so it rebuilds locally in seconds.
- **Warm validation run `50401190479`:** all jobs success; **Ally dev 15m05s**, **Ally prod 13m36s**, **Intel dev 18m27s** (total ~18m35s). ccache hit rates: Ally dev 60.6% (0.7/1.0 GiB), Ally prod 57.6% (0.7/1.0 GiB), Intel 37.3% (1.0/1.0 GiB, at cap). Warm logs show no `host-gcc-final` rebuild (`>>> host-gcc-final ... Building` count 0); the only host rebuild lines are `host-efivar` (5 lines). Dry-run behavior verified: `dev-channel` skipped, `dev-latest` unchanged at `0.3.9`, aggregate dry-run artifact uploaded, no release created.
- **Cache budget:** peak before cleanup was 9.82 GB / 10 GB; deleted obsolete legacy `Linux-host-*` caches and older ccache duplicates → **4.47 GB** before the final run, **6.42 GB** after warm validation.
- **Tag validation (2026-12-19):** `dev-v0.3.10` tag push (`50471898125`) exercised the fast tag path: only **Ally dev + dev-channel** ran (Intel/prod/aggregate skipped); Ally dev finished in **15m40s**, `dev-latest` published `playos-update.json` for `0.3.10` (154.3 MB bundle) at 09:56 UTC, no Intel/prod delay. Cache usage after the tag run: 6.98 GB / 10 GB.
- **Target-cache pilot rejected (2026-12-19):** seed run `50481404006` succeeded and saved `target-v1-*` (69 MB); restore run `50484558910` failed in Ally dev at BusyBox (`No rule to make target 'oldconfig'`) because target directory + stamps without Buildroot build dirs/configs is not a valid restore. `PLAYOS_CACHE_TARGET` was unset, the `target-v1-*` cache deleted, and docs updated (`3db638c`); host+ccache caching remains the supported path. (Ally prod remained green in that run; Intel was still running.)
- **Still optional/parked:** self-hosted runner route is documented/opt-in (not provisioned).
