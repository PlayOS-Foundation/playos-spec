# Sprint 23.2 — Release Artifacts and the Signed Manifest

**Goal:** Every tagged release publishes exactly what a device needs to update itself: one `PBS3`
bundle, `playos-update.json`, and `playos-update.json.sig` — under fixed asset names — with the
release channel baked into the image it belongs to.

**Primary outcome:** pushing a `v*` tag produces those three assets on the GitHub release, the
manifest's bundle hash and size match the published bundle, and the signature verifies with the
update public key.

**Status:** ✅ Done (2026-12-08) — **a green GitHub dry run** produced and verified the full
release artifact set and published nothing (run `47773925266`, 1 h 01 m).

**Sequencing:** after [23.1](Sprint-23.1.md) (it produces the v3 bundle this publishes). Purely
supply-side: shell scripts and CI, no C. [23.3](Sprint-23.3.md) consumes the manifest it creates.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-spec; do git -C "$d" status -sb; done
```

Then read: umbrella [Sprint 23](Sprint-23.md) §Contract (manifest shape, decisions 3, 8, 9, 12),
`.github/workflows/release.yml`, `scripts/create-update-bundle.sh`, `scripts/sign-manifest.sh`.

### State of the world (verified 2026-12-06)

- `release.yml` builds the bundle **without a boot payload** — i.e. v1 rootfs-only — and
  publishes it as `playos-<tag>-rog-ally-update.playosb`. It publishes **no manifest**.
- **`/etc/playos/build-info` is written by the `playos-devd` package hook**, and devd is
  dev-only. So the production image has **no build-info at all**: no version, no channel. Adding
  the channel there would put it exactly where it is useless.
- Only the production defconfig sets `BR2_ROOTFS_POST_BUILD_SCRIPT` (the debug-artifact lint);
  the dev/qemu/intel/emulator defconfigs run no post-build script. A shared post-build step is
  therefore new plumbing, not an edit.
- `PLAYOS_VERSION` in build-info is the literal string `dev`; it is **display only** (the About
  screen). The version 23.3 compares against is the **active slot's**, which `update_apply()`
  writes into `boot.json` (`newactive->version = info.version`) — a separate value that a fresh
  USB install seeds separately.
- `sign-manifest.sh` exists for the game-manifest key; the update manifest needs its own key
  (23.1) and the same detached-signature pattern.

### Gotchas that will cost hours

- **`releases/latest/download/<asset>` is only stable if the asset name never changes.** The
  manifest and its signature must be published under those two exact names on *every* release.
- **The manifest must describe the final, published bundle bytes** — sign and hash after any
  zip/upload step that could alter the file, not before.
- **A tag build must not publish a v2 bundle.** Assert the format string in CI rather than
  trusting the script's default.
- GitHub rewrites nothing, but a re-used tag can leave stale assets; the workflow must upload
  with `--clobber`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 23.2 — Release Artifacts and the Signed Manifest.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-23.md and Sprint-23.2.md,
then playos-refdistro/.github/workflows/release.yml and scripts/sign-manifest.sh.

WORK ISOLATED: playos-refdistro only (scripts, workflow, defconfigs for the channel). The
close-out task S23.2-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: a tag build produces playosb-3 + playos-update.json + playos-update.json.sig under
fixed names; the manifest hash/size match the bundle; the signature verifies with update-key.pub;
build-info carries PLAYOS_CHANNEL; a human can check a downloaded release with one script.

FIRST ACTIONS: write the manifest writer and the detached signer, wire both into release.yml,
add the channel to build-info, then dry-run the whole thing locally with the dev key.
```

---

## Design

### Scripts

| Script | Purpose |
|---|---|
| `scripts/write-update-manifest.sh` | Given a bundle path, version and channel, emits the manifest JSON with the exact bytes and the bundle's SHA-256/size |
| `scripts/sign-update-manifest.sh` | Detached Ed25519 over the manifest bytes → `.sig` (raw 64 bytes) |
| `tools/playos-update-verify` (host, small C or shell) | Given a manifest + sig + bundle, verifies all three the way a device would |

The manifest is written with a fixed key order and no trailing whitespace, because the signature
covers exact bytes and CI must reproduce them.

### Workflow

`release.yml` gains, after the bundle is built:

1. assert `PBS3` magic and `"format":"playosb-3"` in the header;
2. write the manifest, sign it;
3. upload `playos-<tag>-<target>-update.playosb`, `playos-update.json`,
   `playos-update.json.sig` with `--clobber`;
4. fail the job if any of the three is missing afterwards.

### Channel and version in build-info

A single shared post-build script owns `/etc/playos/build-info` for **all five defconfigs**, because
the current writer (the devd package hook) only exists in dev images:

| Field | Source |
|---|---|
| `PLAYOS_VERSION` | `PLAYOS_RELEASE_VERSION` from the environment when the pipeline sets it (the tag), else `dev` |
| `PLAYOS_CHANNEL` | `BR2_TARGET_PLAYOS_CHANNEL` from `.config` |
| `PLAYOS_SPEC_COMMIT` / `PLAYOS_SHELL_COMMIT` / `PLAYOS_KERNEL` | `versions.lock`, as today |
| `PLAYOS_BUILD_DATE` | `date -u` |

The script reads the channel from `$BR2_CONFIG` rather than relying on an exported symbol, so a
bare `make -C buildroot playos_ally_production_defconfig` build is labelled correctly too. The devd
hook keeps only `devd.enable`. Releases from `dev-v*` carry `channel:"dev"`; `v*` carries `prod`;
the device rejects a manifest whose channel differs.

Two versions exist and must not be confused:

| Where | What | Used by |
|---|---|---|
| `boot.json` per-slot `version` | what the slot actually contains | 23.3's newer-only rule |
| `/etc/playos/build-info` `PLAYOS_VERSION` | what was built (display, support) | About screen, release triage |

This sprint fixes the second (it must exist in production, and must say the tag rather than
`dev`), and leaves the first to 23.3, which also has to decide what "newer" means when a fresh
install's `boot.json` carries no version yet.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | manifest writer, detached signer, `playos-update-verify`, `release.yml`, `PLAYOS_CHANNEL` in defconfigs + build-info |
| `playos-spec` | This sub-sprint |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S23.2-T1 | `write-update-manifest.sh` (byte-exact JSON, hash, size) | `refdistro` | not started |
| S23.2-T2 | `sign-update-manifest.sh` (detached, raw 64 bytes) | `refdistro` | not started |
| S23.2-T3 | `release.yml`: v3 assert, manifest + sig, fixed names, `--clobber` | `refdistro` | not started |
| S23.2-T4 | One build-info writer for **every** image: `BR2_TARGET_PLAYOS_CHANNEL` (Config.in, default `dev`; `prod` in the production defconfig) and an optional `PLAYOS_RELEASE_VERSION` for the tag; a shared `board/common/post-build.sh`; **remove the build-info generation from the devd hook** so there is one writer | `refdistro` | not started |
| S23.2-T5 | `playos-update-verify` host tool + a local dry-run recipe | `refdistro` | not started |
| S23.2-T6 | Close-out: STATUS, recipe 12 (releases), result | docs | coordinator |

---

## Acceptance Criteria (exit)

1. A local dry run (`make update-bundle` + the three scripts) produces the three artifacts in one
   directory, and `playos-update-verify` accepts them.
2. The manifest's `bundle_sha256` and `bundle_size` match the bundle byte for byte.
3. Flipping one byte in the manifest makes the signature check fail; flipping one byte in the
   bundle makes the hash check fail.
4. A tag build uploads the three assets under the fixed names and fails if any is absent.
5. `/etc/playos/build-info` **exists in every image**: a dev image says `PLAYOS_CHANNEL=dev`, a
   production image says `prod` and is built without devd. `PLAYOS_VERSION` equals the tag when
   the pipeline sets `PLAYOS_RELEASE_VERSION`, and `dev` otherwise.
6. The production image contains no build-info writer other than the shared post-build script —
   the devd hook no longer writes it (one writer, no race).
6. CI asserts the bundle is `playosb-3`; a v1/v2 artifact fails the job.

---

## Test Strategy

- Local: the dry run above, run from `scripts/` with the dev key, on a tiny bundle.
- CI: a `workflow_dispatch` dry-run input that builds the artifacts without publishing, so the
  pipeline can be exercised without tagging.
- Negative: a deliberately edited manifest and a deliberately truncated bundle, both rejected by
  `playos-update-verify`.

## Risks

| Risk | Mitigation |
|---|---|
| Signing before a byte-changing upload step | sign and hash the file that gets uploaded; verify the published asset afterwards |
| Two channels sharing one release | separate tag prefixes and a channel field checked on the device (23.3) |
| A stale asset from an earlier run | `--clobber` upload and an explicit post-upload presence check |
| A production image labelled `dev` because nobody set the channel | the post-build script reads `BR2_TARGET_PLAYOS_CHANNEL` from `$BR2_CONFIG`, so a bare Buildroot build is still labelled correctly; default is `dev` and only the production defconfig overrides it |
| Two writers for build-info | the devd hook stops writing it in T4; the post-build script is the only writer |
| Signing a manifest whose bundle URL will change | the URL is built from the final tag name before upload; `playos-update-verify` re-reads the published asset |

---

## Result

**Shipped**

| Repo | Commit | Content |
|---|---|---|
| `playos-refdistro` | `e76e3df` | `write-update-manifest.sh`, `sign-update-manifest.sh`, `playos-update-verify`, `board/common/post-build.sh`, `BR2_TARGET_PLAYOS_CHANNEL`, post-build wiring in all five defconfigs, devd hook trimmed, `release.yml` (v3 + manifest + verification + dry run), header version normalised |

**Verified locally**

- End to end on a script-built bundle: manifest written, signed, then checked by
  `playos-update-verify` — `VERIFIED` with all six checks (`manifest signature`, `manifest …`,
  `bundle size`, `bundle sha256`, `bundle header`, `bundle header signature`, `payload hashes`).
- Negative: a tampered manifest fails `manifest signature`; one flipped bundle byte fails
  `bundle sha256`; `channel: beta` is refused by the writer.
- `build-info` produced by the shared post-build for `channel=prod` and `channel=dev`, with
  `PLAYOS_VERSION` following `PLAYOS_RELEASE_VERSION` (`v0.4.0` → `0.4.0`).

**Two defects found while implementing**

- The bundle header carried the tag **with** its leading `v` while the manifest normalised it,
  so a correct release failed verification on the version. The writer now normalises, and the
  verifier compares normalised for older bundles.
- `post-build.sh` first resolved `versions.lock` one directory too shallow; caught by running the
  script against a temp target before wiring it into Buildroot.

**Findings from the first real CI runs (2026-12-06/07)**

The dry run could not get past `make setup` before this sprint; each fix uncovered the next
layer. All four are pre-existing except the last:

1. **`git.buildroot.net` no longer serves the repository** — `make setup` failed for everyone, so
   *no* CI run could build anything. `BUILDROOT_SOURCE` now points at the official GitHub mirror
   and the Makefile honours it instead of a hardcoded URL.
2. **Production, Intel and emulator images could not build from clean**: `playos-overlay` lists
   `playos-lvgl` as a dependency, but those defconfigs never selected it, so Buildroot aborted
   the dependency check. Selected in all three.
3. **`ally-prod-usb-image` never built the installed-path kernel** — the installer logged
   `installed systems will use the live kernel` and staged no `BOOTX64-INSTALL.EFI`, so a
   production install would boot `playos.live=1` from internal storage. The target now builds it
   (and `build-install-kernel.sh` takes the output directory, because the production tree is
   `output/ally-production`, not `output/ally`).
4. **Mine:** the workflow invoked the Python verifier as `bash scripts/playos-update-verify`, which
   bypasses the shebang and makes bash parse the docstring. The local rehearsal ran it by path,
   so the difference was invisible until CI. Now `python3 …`.

With those fixed, the run reached and passed the bundle, the manifest and the signature; the only
remaining failure was item 4.

**Green run (2026-12-08, `47773925266`)**

All 18 steps succeeded; `Create GitHub Release` was **skipped** because a manual run never
publishes.

```
post-build: build-info version=main channel=prod
==> v3 rootfs=56295424 boot=76678144 header_len=290 sig=ed25519
==> manifest: output/release/playos-update.json
ok   manifest signature
ok   manifest main channel=prod
ok   bundle size
ok   bundle sha256
ok   bundle header playosb-3 main
ok   bundle header signature
ok   payload hashes
VERIFIED
```

Artifact set (checksums from the run's own `SHA256SUMS.txt`):

| Asset | Notes |
|---|---|
| `playos-main-rog-ally-update.playosb` | v3, 56295424 B rootfs + 76678144 B boot |
| `playos-update.json` + `.sig` | `channel: prod`, the device's entry point |
| `playos-main-rog-ally-installer.img.xz` | production installer/live image |
| `playos-main-sdk-headers.tar.gz`, `BOOTX64.EFI.signed` | unchanged from before |

The whole set uploads as the `playos-release-dry-run` artifact (470 MB, 7-day retention).
