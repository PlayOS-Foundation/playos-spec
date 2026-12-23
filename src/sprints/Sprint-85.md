# Sprint 85 — Agent Build, Validation and Release Skill

**Goal:** Capture the operational playbook for building the PlayOS distribution, validating
its images, updating pins, and cutting GitHub dev/production releases in one maintained agent
skill (`playos-build-release`), so a cold agent can run the build/test/release loop without
rediscovering scattered commands and traps.

**Primary outcome:** a canonical
`playos-refdistro/.kimi-code/skills/playos-build-release/SKILL.md` plus a user-level
`~/.kimi-code/skills/playos-build-release.md` shim; every command/target/script/path it
teaches exists and was dry-run verified against the current tree; it routes detailed
procedures to `playos-memorymap/RECIPES/` instead of duplicating specs; no publication,
tag push or device flash was performed during validation.

**Status:** ✅ Complete (2026-12-23) — skill authored and dry-run verified; no publishing or
flashing performed.

**Sequencing:** After [Sprint 84](Sprint-84.md) so the skill documents the current
Buildroot/7.4 build reality (S84 complete 2026-12-23: Buildroot `b13b064`, kernel 7.4,
Mesa 26.3.2, linux-firmware 20261124; examples in this sprint are from S83/S84).
Touches `playos-refdistro` (canonical skill, docs pointer), the local user-scope
`~/.kimi-code/skills/` (shim; not tracked in git), `playos-spec` (this sprint + close-out)
and `playos-memorymap` (status/pointer at close-out). No application/component changes and no
buildroot/image changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
[`playos-refdistro/AGENTS.md`](../../playos-refdistro/AGENTS.md),
`playos-memorymap/AGENTS.md`,
[`playos-memorymap/RECIPES/12-tag-driven-release.md`](../../playos-memorymap/RECIPES/12-tag-driven-release.md),
`playos-memorymap/RECIPES/01-run-host-tests.md`,
`RECIPES/03-build-qemu-image.md`, `RECIPES/04-build-and-flash-ally.md`,
`RECIPES/05-verify-on-ally.md`, `RECIPES/06-bump-versions-lock.md`,
`RECIPES/07-rebuild-stale-package.md`, `RECIPES/13-dev-companion.md`,
the existing skills under `playos-refdistro/.kimi-code/skills/` (`ally-images`,
`rogallydeveloper`, `playos-raylib`) and their user shims in `~/.kimi-code/skills/`, plus the
[Sprint 83](Sprint-83.md) and [Sprint 84](Sprint-84.md) Results.

### State of the world (condensed — still authoritative)

- Existing skill pattern: canonical procedures live under
  `playos-refdistro/.kimi-code/skills/<name>/SKILL.md`; user-scope shims live at
  `~/.kimi-code/skills/<name>.md` (frontmatter + canonical path pointer). Present:
  `ally-images`, `rogallydeveloper`, `playos-raylib`; `~/.kimi-code/skills/` also holds
  `image-inspect`, `playos-stitch-screen`, `stitch`.
- Build/release knowledge is currently spread across: root `/home/nikmes/playos/AGENTS.md`,
  `playos-memorymap/RECIPES/` (01–19), `playos-refdistro/Makefile` targets, `scripts/`,
  `.github/workflows/` (`dev-release.yml`, `release.yml`, `qemu-build.yml`,
  `intel-build.yml`, `production-build.yml`, `device-test.yml`, `device-bench.yml`) and
  `playos-refdistro/versions.lock`.
- Current operational facts the skill must encode (verified during S83/S84, 2026-12-22):
  - Work from `playos-refdistro`; there is no root git repo. `versions.lock` pins Buildroot,
    kernel and PlayOS components; `scripts/verify-versions.sh` checks pin consistency.
  - `make setup` clones/updates Buildroot to `BUILDROOT_COMMIT`; an old local checkout may
    still have the retired `git.buildroot.net` remote — point `origin` at
    `https://github.com/buildroot/buildroot.git` or delete `buildroot/` and re-run setup.
  - Targets: `make qemu-build`, `make emulator-build`, `make intel-build`, `make ally-build`,
    `make ally-production-build`; USB/install images: `ally-dev-usb-image`,
    `ally-prod-usb-image`, `intel-dev-usb-image`, `ally-dev-flash`/`ally-prod-flash`
    (flashing is destructive, explicit human authorization required).
  - `ally-build`/`ally-production-build` do **not** regenerate `bzImage.install`; run
    `FORCE=1 bash scripts/build-install-kernel.sh ally [ally-production]` (the USB-image
    targets invoke it). `scripts/build-install-kernel.sh` temporarily mutates the tracked
    Ally kernel config.
  - Validation commands: `bash scripts/qemu-boot-check.sh` (add `--production` for the Ally
    production image), `make qemu-pivot-check`, `make qemu-update-e2e` (21 checks),
    `make qemu-shell-update-e2e` (26 checks; needs KVM — under TCG it hits the script's
    1200 s timeout), `bash scripts/qemu-boot-manager-check.sh`,
    `make emulator-run ARGS='--game-dir … --game-id … --timeout 300'` (payload from
    `output/ally/target/usr/share/playos/games/` after `make ally-build`, or
    `sdk/scripts/build-emulator.sh`), and on the Ally
    `scripts/gfx-capability-check.sh --build --root --sandbox --host $target` and
    `ssh root@$target 'sh -s' < scripts/boot-timeline.sh`.
  - KVM on this workspace: `/dev/kvm` may not be readable after a device reset; grant with
    `sudo setfacl -m u:$USER:rw /dev/kvm` (or `usermod -aG kvm` + relogin).
  - All PlayOS kernels embed `rootfs.cpio` (`CONFIG_INITRAMFS_SOURCE` from
    `BR2_TARGET_ROOTFS_INITRAMFS=y`); QEMU/emulator scripts must **not** also pass
    `-initrd` (double unpack panics with `write error` on large images; fixed in S84).
  - Buildroot/toolchain bumps leave stale artifacts in reused `output/<target>/`:
    host-python build dirs/scripts/man pages (S84 Python 3.14→3.15 cause
    `ModuleNotFoundError: flit_core` / `FileExistsError: host/bin/...`), and old versioned
    target files (e.g. `libgallium-26.1.6.so` beside `26.3.2`). Remove stale artifacts or
    clean the target output before rebuilding; verify versions inside the artifacts.
  - Binutils 2.46 made `objcopy --target=TARGET` strict; EFI conversion needs
    `--output-target=efi-app-x86_64` (`playos-boot.mk` and
    `scripts/qemu-boot-manager-check.sh` fixed in S84).
  - Linux/linux-headers tarball hashes live at
    `br2-external/board/patches/linux/linux.hash` and
    `.../linux-headers/linux-headers.hash`; never create a version subdirectory under
    `board/patches/linux/` (it shadows `0001-c23-bool-fix.patch`).
  - Releases: `dev-v*` tags run `dev-release.yml` (Ally dev build + dev-channel publish to
    the fixed `dev-latest` prerelease: `playos-update.json`, `.sig`,
    `playos-dev-rog-ally-update.playosb`; Intel/prod jobs skipped on tags). `v*` tags run
    `release.yml` (production images, signed bundle, GitHub Release). Ordinary image builds
    are manual-only: `gh workflow run qemu-build.yml --ref main` (likewise `intel-build`,
    `production-build`); `gh workflow run dev-release.yml --ref main` is a full dry run
    (uploads artifacts, publishes nothing). Pushing a tag is outward-facing/publishing —
    confirm the version and that `main` is pushed with the user first.
  - Latest dev tag is `dev-v0.3.22` (`dd2a88d`, S83); S84 is merged to `main`
    (`playos-refdistro` `1eef588`, `playos-spec` `5db5938`, `playos-memorymap` `43f987f`).
- Do not duplicate spec contracts or the full memorymap recipes in the skill; the skill is a
  concise operational router/checklist with command examples and safety rules.
- Device state varies (Ally IP, current slot/version); the skill must not hardcode
  `192.168.0.115` or a version — discover with `playos_dev.py discover`/`targets --refresh`
  or ask, and read `/etc/playos/build-info` + `/EFI/playos/boot.json`.

### Gotchas that will cost hours

- **Skill vs docs drift.** Every command and path in the skill must be checked against the
  current `Makefile`, `scripts/` and `.github/workflows/`; link to memorymap recipes for
  detail instead of copying procedures that will rot.
- **User shim is outside git.** `~/.kimi-code/skills/<name>.md` is not versioned by a repo;
  create it with the same frontmatter (`name`, `description`, `whenToUse`, optional
  `arguments`) and canonical path pointer as the existing skills. Keep the canonical file in
  `playos-refdistro`.
- **Do not make the skill perform publishing.** Validation runs must be read-only/dry-run
  for release paths (`gh workflow view`, `--dry-run` where supported); never `git push` a tag
  or invoke `release.yml` during the sprint's verification.
- **Build/test commands need state.** QEMU outputs exist only after `make qemu-build`; Ally
  game payloads for the emulator need an Ally build or SDK build; the device may be offline
  or on an isolated network. The skill should state preconditions and fallbacks.
- **Do not hardcode secrets/keys/device paths** in the skill; dev keys live in
  `playos-refdistro/keys/dev/`, and flashing/partitioning remains human-authorized.
- **Keep it compact.** Target roughly ≤ 4k tokens for `SKILL.md`; long checklists belong in
  memorymap recipes or linked docs.
- **`make setup` and stale remotes**, host-python/man/script cleanup, `-initrd`, binutils
  2.46 `--output-target`, and `build-install-kernel.sh` are the highest-value gotchas — they
  cost multiple failed builds in S84.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 85 — Agent Build, Validation and Release Skill.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-85.md — the complete,
agent-ready spec. Also read playos-refdistro/AGENTS.md, playos-memorymap/AGENTS.md, the
existing skills under playos-refdistro/.kimi-code/skills/ and ~/.kimi-code/skills/, the
memorymap RECIPES (01, 03, 04, 05, 06, 07, 12, 13), playos-refdistro/Makefile, scripts/,
.github/workflows/, versions.lock, and Sprint 83/84 Results.

WORK ISOLATED: implement only the skill and its docs pointer in playos-refdistro plus the
user-scope shim ~/.kimi-code/skills/playos-build-release.md. playos-spec,
playos-memorymap and playos-reference-devices are read-only except for the close-out S85-T3
— do NOT do it.

DELIVERABLE: canonical
playos-refdistro/.kimi-code/skills/playos-build-release/SKILL.md plus user shim; a compact
operational playbook covering build matrix, validation matrix, pin/Buildroot/kernel updates,
tag-driven dev/prod release flow, safety rules and S83/S84 gotchas, with every command/path
verified against the current tree and no publishing/tag/flash actions executed. Include a
repo doc pointer to the skill.

FIRST ACTIONS: cd /home/nikmes/playos && for d in playos-refdistro playos-spec
playos-memorymap; do git -C "$d" status -sb && git -C "$d" log --oneline -3; done, then read
the existing skills and the Makefile/scripts/workflows the skill will cite. Commit per task.
Run the dry-run verification in the sprint before finishing.
```

---

## Decisions locked

1. **Skill name `playos-build-release`**, canonical at
   `playos-refdistro/.kimi-code/skills/playos-build-release/SKILL.md`, user shim at
   `~/.kimi-code/skills/playos-build-release.md` mirroring the existing skill pattern.
2. **Operational router/checklist, not a spec copy.** Link to `playos-memorymap/RECIPES/`,
   root/repo `AGENTS.md`, `versions.lock`, workflows and existing skills; do not restate
   architecture or security contracts.
3. **Cover the full loop:** preflight/pins → build matrix → validation matrix → device
   update/tamper checks → tag/release flow → evidence/close-out, with safety/authorization
   rules (tags publish; flashing destructive; device updates write slots).
4. **Encode verified S83/S84 traps:** embedded initramfs/no `-initrd`, KVM for shell E2E,
   binutils 2.46 `--output-target`, stale host-python/target artifacts, old Buildroot remote,
   `build-install-kernel.sh`, kernel/Buildroot hash files and the version-subdir trap.
5. **No publishing/flashing during the sprint:** verification uses read-only/dry-run checks
   and existing build outputs; no tags, no release workflow dispatch that publishes, no
   device flash.
6. **Keep it current and concise:** include a `last-verified` note/date in the skill body;
   keep commands minimal; re-check at each Buildroot/kernel bump or release cycle.
7. **Documentation pointer:** add a short pointer to the new skill in
   `playos-refdistro/AGENTS.md` (or README) and at close-out in the memory map.

---

## Design

### Skill outline

`playos-build-release/SKILL.md` frontmatter: `name`, `description`, `type: prompt` (match
existing style), `whenToUse` covering image builds, QEMU/emulator/device validation, pin and
Buildroot/kernel bumps, tags/releases and CI troubleshooting; `arguments:` none or optional
`target` (device IP, or discover/ask).

Body sections:

1. **First actions / preflight** — workspace layout (no root git), `versions.lock`,
   `scripts/verify-versions.sh`, `make setup`, disk/time expectations, KVM access, device
   discovery/authorization.
2. **Pin updates** — kernel (`LINUX_VERSION`/source/SHA + five defconfigs + headers series +
   hash files), Buildroot (`BUILDROOT_COMMIT`, `make setup`, stale-output cleanup), PlayOS
   component pins; run `verify-versions.sh`; commit per repo; keep `playos-spec` pin aligned
   at close-out.
3. **Build matrix** — QEMU, emulator, Intel, Ally dev/prod; artifact locations; typical
   durations; installed-path kernel (`build-install-kernel.sh`); USB images and the flash
   authorization rule; stale-output/cleanup guidance.
4. **Validation matrix** — host/QEMU/emulator/Intel and Ally checks with exact commands and
   expected signals (boot check, pivot, update E2E 21, shell E2E 26 with KVM, boot-manager,
   emulator bunnymark, `gfx-capability-check.sh`, boot timeline, bundle apply/tamper).
5. **Tag/release flow** — manual-only image workflows (`qemu-build`, `intel-build`,
   `production-build`), `workflow_dispatch` dry-run of `dev-release.yml`, tag prefixes
   (`dev-v*` vs `v*`), what gets published to `dev-latest` or the GitHub Release, watch/verify
   with `gh run list/view` and `playos-update-verify`; confirm before pushing a tag.
6. **Gotchas** — the S83/S84 traps listed above, plus memorymap `G-###` references where
   relevant.
7. **Evidence and close-out** — record commands/logs/versions hashes/run URLs; update
   memorymap STATUS/recipes; do not commit `output/`, `build/`, `book/`; no root git.
8. **Pointers** — canonical docs and recipes; how to update the skill; `last-verified`.

### User shim

```markdown
---
name: playos-build-release
description: Build, validate, pin and release the PlayOS distribution — QEMU/emulator/Intel/ROG Ally images, Buildroot/kernel/pin bumps, tag-driven GitHub dev/prod releases
whenToUse: When asked to build or test PlayOS images, bump versions.lock/Buildroot/kernel, cut or debug a dev-v*/v* release, or follow the distribution build/release loop
---

The canonical, maintained procedure is:
`/home/nikmes/playos/playos-refdistro/.kimi-code/skills/playos-build-release/SKILL.md`

Read that file and follow it. Work from `/home/nikmes/playos/playos-refdistro`.
```

### Verification workflow (non-publishing)

```sh
cd ~/playos/playos-refdistro
bash scripts/verify-versions.sh
make help                       # make help hides digit targets (qemu-update-e2e*);
                                # confirm every cited target exists in the Makefile
bash -n scripts/qemu-boot-check.sh scripts/qemu-pivot-check.sh \
        scripts/qemu-update-e2e.sh scripts/qemu-install-check.sh \
        scripts/qemu-recovery-check.sh scripts/qemu-boot-manager-check.sh \
        scripts/emulator-run.sh scripts/build-install-kernel.sh \
        scripts/gfx-capability-check.sh scripts/boot-timeline.sh \
        scripts/create-update-bundle.sh scripts/verify-versions.sh
for w in dev-release.yml release.yml qemu-build.yml intel-build.yml \
         production-build.yml device-test.yml device-bench.yml; do
  gh workflow view "$w" >/dev/null   # read-only; proves workflow files exist (use filenames)
done
# Non-publishing smoke when S84 artifacts exist:
bash scripts/qemu-boot-check.sh     # optional; no tag/release/flash
# Verify the user shim exists and points at the canonical path; confirm every path/command
# cited in SKILL.md exists (grep-based checklist).
```

Do **not** run `git tag`, `git push`, `gh workflow run` that publishes, or any flash/USB
script during verification.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Add canonical `.kimi-code/skills/playos-build-release/SKILL.md`; add a short pointer in `AGENTS.md`/`README.md`; verify commands/paths |
| `~/.kimi-code/skills/` (local user scope, not git) | Add `playos-build-release.md` shim pointing to the canonical skill |
| `playos-spec` | This sprint, close-out Result and roadmap status |
| `playos-memorymap` | Close-out status entry and skill pointer in the map/recipe index |
| `playos-reference-devices` | Optional: no change expected |

No application code, build files, workflows or spec contracts change.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S85-T1 | Author the canonical `playos-build-release` skill (build/validation/pin/release/gotchas/pointers) using S83/S84 verified facts and existing recipe/skill patterns; add the user shim and refdistro doc pointer | `playos-refdistro` | done |
| S85-T2 | Dry-run verification: check every cited `make` target/script/path/workflow exists and behaves as documented (read-only, no publishing/flash/tag); run `verify-versions.sh` and an optional QEMU boot smoke; fix any discrepancies and record the checklist evidence | `playos-refdistro` | done |
| S85-T3 | Close-out: result write-up, spec/roadmap status, memory-map entry and skill pointer, pins | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-refdistro/.kimi-code/skills/playos-build-release/SKILL.md` exists with valid
   frontmatter (`name`, `description`, `whenToUse`) and a concise body covering build matrix,
   validation matrix, pin/Buildroot/kernel updates, tag/release flow, safety rules, S83/S84
   gotchas and doc pointers; `~/.kimi-code/skills/playos-build-release.md` shim exists and
   points to it.
2. Every `make` target, script, workflow, path and command named in the skill exists and was
   checked against the current tree; `scripts/verify-versions.sh` passes; no publication,
   tag push or flash was executed.
3. The skill routes detail to `playos-memorymap/RECIPES/` and existing skills rather than
   duplicating spec contracts; its references are consistent with `RECIPES/12` (tags,
   `dev-v*`/`v*`, dry-run) and current workflows; `last-verified` date is recorded.
4. `playos-refdistro/AGENTS.md`/README (or equivalent) has a short pointer to the skill; the
   memory map records the skill and the sprint close-out.
5. Close-out fills the Result with the verification checklist/evidence, updates roadmap and
   `playos-memorymap/STATUS.md`, and leaves all edits committed per repo.

---

## Test Strategy

- **Static/structural:** YAML frontmatter parse; every cited path exists; every `make` target
  appears in `make help`; `bash -n` on cited scripts; `gh workflow view` read-only check for
  cited workflows.
- **Operational dry run:** from a cold session, follow the skill's preflight and validation
  sections to run `verify-versions.sh`, inspect `versions.lock`/workflow/tag rules, and (when
  S84 outputs exist) one non-publishing QEMU boot check; confirm the skill needs no
  corrections beyond what is recorded.
- **Host/spec:** `tools/check-sprints.sh` and `mdbook build` (spec registration); no new
  ctest expected.
- **Not run:** tag push, release workflow dispatch, Ally flashing, device update; hardware
  acceptance for this sprint is documentation-only.

---

## Risks

| Risk | Mitigation |
|---|---|
| Skill duplicates recipes/specs and goes stale | Keep it a router/checklist; link canonical recipes/docs; record `last-verified` and review on Buildroot/kernel bumps |
| Commands drift from Makefile/scripts/workflows | T2 dry-run verifies every cited target/script/workflow/path; fix in the same change |
| User shim not versioned/discoverable | Keep shim content minimal and documented in the sprint; verify its path/frontmatter; canonical file stays in git |
| Skill tempts an agent to publish/flash without consent | Include explicit human-authorization rules for tags/releases/flashing; validation phase is dry-run only |
| Over-broad scope (all of PlayOS) | Focus on build/validation/pins/release; link `rogallydeveloper`/`ally-images`/`playos-raylib` for device and game workflows |
| Hardcoded device IP/version/state | Use discovery (`playos-dev discover/targets --refresh`) and read `/etc/playos/build-info`; avoid fixed IPs/versions except as examples |

---

## Result

Completed 2026-12-23.

- **Deliverables (S85-T1):** canonical
  `playos-refdistro/.kimi-code/skills/playos-build-release/SKILL.md` (14,415 bytes, ~3.6k
  tokens; frontmatter `name`/`description`/`type: prompt`/`whenToUse`); user-scope shim
  `~/.kimi-code/skills/playos-build-release.md` (frontmatter + canonical path pointer); a
  short "Agent skills" pointer in `playos-refdistro/AGENTS.md`. The skill is a compact router:
  preflight/discovery, pin and stack updates (kernel, Buildroot, components), build matrix,
  validation matrix (QEMU/emulator/Intel/Ally/A-B/tamper), tag/release flow, S83/S84 gotchas,
  evidence/close-out, and pointers to `playos-memorymap/RECIPES/`, `08-gotchas.md` and the
  existing device/game skills. Committed in `playos-refdistro` as `220add3`.
- **Dry-run verification (S85-T2):** `scripts/verify-versions.sh` passed; `bash -n` passed on
  the 15 cited scripts (`qemu-boot-check.sh`, `qemu-pivot-check.sh`, `qemu-update-e2e.sh`,
  `qemu-install-check.sh`, `qemu-recovery-check.sh`, `qemu-boot-manager-check.sh`,
  `emulator-run.sh`, `build-install-kernel.sh`, `gfx-capability-check.sh`,
  `boot-timeline.sh`, `create-update-bundle.sh`, `verify-versions.sh`,
  `qemu-update-check.sh`, `flash-usb.sh`, `setup-ubuntu.sh`); `gh workflow view` resolved all
  seven `.yml` workflows (`dev-release`, `release`, `qemu-build`, `intel-build`,
  `production-build`, `device-test`, `device-bench`); every cited `make` target exists in the
  `Makefile` (`setup`, `verify-pins`, `qemu-build`, `emulator-build`, `emulator-run`,
  `intel-build`, `intel-dev-usb-image`, `ally-build`, `ally-production-build`,
  `ally-dev-usb-image`, `ally-prod-usb-image`, `update-bundle`, `qemu-pivot-check`,
  `qemu-update-e2e`, `qemu-shell-update-e2e`). Note: `make help` omits the two
  `qemu-*-update-e2e` targets because its grep class is `[a-zA-Z_-]+` (no digits); this was
  recorded as a skill gotcha. All cited paths exist (five defconfigs, board kernel configs,
  linux/linux-headers hash files, C23 patch, RECIPES 01/03/04/05/06/07/12/13/19, PlayOS map
  docs, `playos_dev.py`, user shim, canonical skill). Non-publishing smoke
  `bash scripts/qemu-boot-check.sh` passed on the S84 QEMU artifacts (`playos-init started as
  PID 1`, dev mode); the device discovery command returned the Ally address. No tag, release
  workflow dispatch, publishing action, device update or flash was run. The skill catalog
  picked up the user shim. `tools/check-map.sh` and `verify-versions.sh` are clean; the spec
  `check-sprints.sh` shows only the pre-existing Sprint-80 missing-section failures.
- **Close-out (S85-T3):** roadmap D20 marked done; `playos-memorymap/STATUS.md` records this
  sprint and the skill pointer, `RECIPES/README.md` points to the skill, and the spec commit
  is pinned in `playos-refdistro/versions.lock`.
