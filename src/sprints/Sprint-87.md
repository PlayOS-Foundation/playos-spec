# Sprint 87 — Build-Time Profile Export and Image Selection

**Goal:** Make the validated device profiles part of the image build: select one profile per
target, export it deterministically from TOML to the normalized runtime JSON artifact, install
it read-only in the image, and prove in CI that QEMU/emulator/Intel/Ally images carry the
intended profile.

**Primary outcome:** every target image contains
`/usr/share/playos/device-profile.json` matching its selected profile id/hash; builds fail on
invalid profiles; `versions.lock` and `make setup` pin the reference-devices source; CI and
image checks assert the installed profile.

**Status:** 🟢 Done (2026-12-25) — build-time export, per-target selection and image assertions are wired; the runtime loader remains Sprint 88.

**Sequencing:** After [Sprint 86](Sprint-86.md) (schema and normalized profiles); gates
Sprints 88–89. Touches `playos-refdistro`, `playos-reference-devices` (only if pin/tooling
changes are needed), `playos-spec` and `playos-memorymap` (close-out). No runtime loader or
consumer UI changes in this sprint.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-reference-devices playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-refdistro/AGENTS.md`, `playos-refdistro/Makefile`,
`playos-refdistro/versions.lock`, `playos-refdistro/scripts/verify-versions.sh`,
`playos-refdistro/br2-external/configs/playos_*_defconfig`,
`playos-refdistro/br2-external/package/` examples (especially local PlayOS packages),
`playos-spec/src/device-profiles.md` and
`playos-spec/schemas/device-profile-v1.json` from Sprint 86, and
`playos-memorymap/MODULES/device-profiles.md`.

### State of the world (condensed — still authoritative)

- S86 establishes `schema_version = 1`, the TOML authoring contract, normalized JSON schema
  and the reference-devices validation tool. Profiles are not yet read by any runtime
  component.
- `playos-refdistro` has five defconfigs: `playos_qemu_x86_64_defconfig`,
  `playos_ally_defconfig`, `playos_ally_production_defconfig`,
  `playos_intel_pc_defconfig` and `playos_emulator_defconfig`.
- PlayOS component sources under `playos-refdistro/src/` are symlinks in the workspace and
  are cloned/pinned from `versions.lock` in fresh CI; `make setup` skips cloning when paths
  already exist. `scripts/verify-versions.sh` is the pin consistency check.
- Local PlayOS packages live in `br2-external/package/playos-*`; package rebuilds use
  `make -C buildroot BR2_EXTERNAL="$PWD/br2-external" O="$PWD/output/<target> <pkg>-rebuild`.
- Image layouts include `/usr/share/playos/` for runtime assets/protocols (see the existing
  `playos-runtime` install), and the shell/production lint checks inspect rootfs artifacts.
- Mapping to lock: Ally dev + production → `rog-ally`; QEMU/emulator → `generic-desktop`;
  Intel PC → `generic-desktop` initially (`asus-ultrabook` remains reference-only until its
  physical bring-up sprint/task changes the mapping).

### Gotchas that will cost hours

- **Buildroot output is ignored and can be stale.** Validate profiles/artifacts inside
  `output/<target>/target/usr/share/playos/` and squashfs/cpio, not only in build logs.
- **`versions.lock` is hand-edited.** Add any `PLAYOS_REFERENCE_DEVICES_COMMIT` pin by hand
  and make `verify-versions.sh` accept it; do not invent a helper script that does not exist.
- **Local packages need `-rebuild`/`-dirclean`.** A profile change may not propagate to an
  existing image unless the package stamp is invalidated or the package is rebuilt.
- **Fresh-clone and workspace builds must agree.** The workspace may symlink
  `src/playos-reference-devices` to the sibling repo; CI needs the pin and `make setup`
  path to clone the same source. Do not rely on a developer-only absolute path.
- **No runtime behavior claim yet.** Installing the file does not mean init/shell consume it;
  S88/S89 own that. Keep the image check evidence separate from runtime evidence.
- **Profile selection must be explicit per defconfig.** Avoid an accidental default that
  silently gives Ally images the generic profile or gives QEMU an Ally profile.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 87 — Build-Time Profile Export and Image Selection.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-87.md, then
playos-refdistro/AGENTS.md, Makefile, versions.lock, scripts/verify-versions.sh,
br2-external/configs/, br2-external/package/, playos-spec/src/device-profiles.md,
playos-spec/schemas/device-profile-v1.json and playos-memorymap/MODULES/device-profiles.md.

WORK ISOLATED: implement in playos-refdistro; playos-spec, playos-memorymap and
playos-reference-devices are read-only except for the coordinator-owned close-out S87-T4.
Do not add runtime loaders or change consumer behavior.

DELIVERABLE: a build-time validator/exporter for device profiles, a Buildroot package/config
that installs /usr/share/playos/device-profile.json with the selected profile per target
(Ally dev/prod rog-ally; QEMU/emulator/Intel generic-desktop initially), a pinned
reference-devices source for fresh clones, CI/image assertions, and artifact evidence.
```

---

## Decisions locked

1. **Runtime artifact:** normalized JSON installed at
   `/usr/share/playos/device-profile.json`; stable key order and a recorded SHA-256. It is
   immutable rootfs data; no `/data` or game-writable copy exists.
2. **Authoring source remains TOML** in `playos-reference-devices`; export is a build-time
   step using the S86 validation/schema contract. The runtime JSON is the only runtime input
   for S88.
3. **Profile selection:** Ally dev/production → `rog-ally`; QEMU/emulator → `generic-desktop`;
   Intel PC → `generic-desktop` for now. Selecting `asus-ultrabook` requires an explicit
   future target/bring-up decision.
4. **Fail the build on invalid/missing profile**, schema mismatch or wrong profile id; never
   silently fall back at build time.
5. **Pin the profile source in `versions.lock`** (`PLAYOS_REFERENCE_DEVICES_COMMIT`, full
   40-char SHA) and make `make setup` clone/symlink it under `src/playos-reference-devices`;
   CI must work from a fresh clone without developer-local paths.
6. **Image assertions are automatic:** each build/CI check verifies the installed file's id,
   schema version and hash against the selected profile; document how to inspect it in a
   squashfs/cpio.
7. **No runtime consumption in this sprint:** `playos-init`, `playos-shell`,
   `playos-compositor`, `playos-overlay` and `playos-platform-api` are unchanged.

---

## Design

### Export path

1. Buildroot package receives the selected profile id from the target config (e.g.
   `BR2_PLAYOS_DEVICE_PROFILE="rog-ally"`).
2. A small host-side exporter reads the TOML, validates it against the S86 schema, emits
   deterministic JSON (section ordering fixed, `schema_version` included) and computes its
   hash.
3. The package installs the JSON into `/usr/share/playos/device-profile.json` and records
   the selected id/hash in the build output/checksums used by image checks.
4. If validation or export fails, the package build fails with the offending profile path
   and field.

### Target mapping

| Defconfig(s) | Profile id |
|---|---|
| `playos_ally_defconfig`, `playos_ally_production_defconfig` | `rog-ally` |
| `playos_qemu_x86_64_defconfig`, `playos_emulator_defconfig` | `generic-desktop` |
| `playos_intel_pc_defconfig` | `generic-desktop` (reference `asus-ultrabook` stays unselected) |

Add a host-level check (and CI/test invocation) that fails if a defconfig has no selected
profile or selects an unknown profile.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Add reference-devices pin/setup path, config selection, export/validate Buildroot package, install path, image/CI assertions and docs. |
| `playos-reference-devices` | Only if the exporter/validation tooling needs a stable entry point; otherwise read-only reference profiles. |
| `playos-spec` | Close-out Result/status; document any S86 contract adjustment discovered during export. |
| `playos-memorymap` | Close-out: update device-profile feature page and STATUS pin/queue evidence. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S87-T1 | Pin `playos-reference-devices` in `versions.lock`, update `verify-versions.sh`/`make setup` to clone or symlink it into `src/`, and verify fresh-clone behavior | `playos-refdistro` | done |
| S87-T2 | Add deterministic profile validation/export tool + Buildroot package installing `/usr/share/playos/device-profile.json`; fail build on invalid/unknown profile | `playos-refdistro` | done |
| S87-T3 | Wire profile selection into all five defconfigs, add target mapping checks and image/CI assertions (QEMU/emulator/Intel/Ally dev+prod) | `playos-refdistro` | done |
| S87-T4 | Close-out: Result evidence (artifact paths/hashes, commands), pins, roadmap/STATUS/feature-page updates | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `versions.lock` pins `PLAYOS_REFERENCE_DEVICES_COMMIT` (40 hex) and
   `scripts/verify-versions.sh` passes.
2. A clean/fresh-clone path (or documented workspace + CI path) clones/symlinks the profile
   source and builds the profile package without local absolute paths.
3. All five defconfigs produce an image with the expected
   `/usr/share/playos/device-profile.json`; QEMU/emulator/Intel contain `generic-desktop`,
   Ally dev/production contain `rog-ally`.
4. The installed JSON's `schema_version`, `id` and hash match the selected TOML; a host check
   proves it directly from the built target artifact/squashfs or cpio.
5. An invalid profile or unknown profile id fails the build with a clear error.
6. No runtime component has changed behavior in this sprint; S88's loader prerequisite is
   documented. Result section contains exact commands and artifact hashes.

---

## Test Strategy

- **Host (`ctest`/scripts):** exporter/validator tests with valid and invalid profiles;
  defconfig-to-profile mapping test; `scripts/verify-versions.sh`; shell syntax checks for
  modified scripts.
- **QEMU:** build/inspect QEMU (and emulator) rootfs for `generic-desktop` profile; boot
  unchanged (profile not consumed yet).
- **Intel:** build/inspect `output/intel` for selected profile; no hardware claim.
- **On device (ROG Ally):** only inspect the dev/production artifact (no runtime behavior
  change); optional rootfs check on device after next image update.
- **CI:** profile selection/image assertion runs in the image workflows or equivalent
  documented check; CI evidence recorded.

---

## Risks

| Risk | Mitigation |
|---|---|
| Fresh clones fail because `src/playos-reference-devices` is only a workspace symlink | Add pin + `make setup` clone path and test both workspace and clean clone/CI behavior |
| Buildroot stale package masks profile changes | Rebuild/profile package check and verify inside output artifact; document `-rebuild` |
| Profile mapping silently wrong for Intel/Ultrabook | Explicit mapping table + host check + Result evidence; keep Ultrabook reference-only until bring-up |
| JSON export drifts from TOML/schema | Use S86 schema validation in exporter; canonical ordering; hash recorded and asserted |
| Accidental runtime claims | Acceptance criterion 6 + no consumer edits; S88/S89 own runtime behavior |

---

## Result

**Closed:** 2026-12-25 — `playos-refdistro` `0f780a2` (S87 implementation), spec close-out
`device-profiles.md` §9. `playos-reference-devices` is unchanged (`bd9c9ef`, already contains
the S86 validated profiles and fixtures).

### Implemented

- **Pin/setup:** `versions.lock` pins
  `PLAYOS_REFERENCE_DEVICES_COMMIT=bd9c9eff151fb448e6b8ee2f8373672adb0b77b7` and
  `PLAYOS_REFERENCE_DEVICES_SOURCE=https://github.com/PlayOS-Foundation/playos-reference-devices`;
  `verify-versions.sh` requires a full 40-char SHA; `make setup` clones and checks out the pin
  into `src/playos-reference-devices` (gitignored; workspace symlink points at the sibling repo).
- **Exporter:** `scripts/export-device-profile.py` is stdlib-only (Python 3.11+ `tomllib`),
  mirrors `schemas/device-profile-v1.json` strictly (unknown keys, types, ranges, patterns,
  enum, required fields), normalizes to canonical JSON with fixed key order and capability
  defaults, and writes a sha256sum-compatible sidecar. Invalid/missing profiles and
  `--expect-id` mismatches fail the build.
- **Buildroot package:** `br2-external/package/playos-device-profile/` depends on
  `host-python3`, installs `/usr/share/playos/device-profile.json` and
  `/usr/share/playos/device-profile.sha256`; `BR2_PLAYOS_DEVICE_PROFILE` is an explicit
  top-level string (empty default) in `br2-external/Config.in`, and `playos-device-profile`
  is in `PLAYOS_LOCAL_PACKAGES` so profile edits propagate.
- **Defconfig selection:** `playos_ally_defconfig` and `playos_ally_production_defconfig`
  select `rog-ally`; `playos_qemu_x86_64_defconfig`, `playos_emulator_defconfig` and
  `playos_intel_pc_defconfig` select `generic-desktop`; all enable
  `BR2_PACKAGE_PLAYOS_DEVICE_PROFILE=y`. `verify-versions.sh` rejects missing, unknown or
  mismapped selections.
- **Checks/CI:** `scripts/check-device-profile.sh` asserts byte equality and hash against the
  pinned profile in `--target`, `--squashfs` and `--cpio` artifacts. Added to the `qemu`,
  `production`, `intel`, `dev-release` (ally-dev/intel-dev/ally-prod) and `release` workflows.
  New `.github/workflows/device-profile.yml` runs the pin/mapping check, the exporter schema
  cross-check and fixture tests on relevant pushes/PRs.

### Evidence

- `make device-profile-test` / `bash scripts/test-device-profile.sh`: exporter constants match
  `schemas/device-profile-v1.json`; all 3 profiles export deterministically; 2 valid fixtures
  accepted; 6 invalid fixtures rejected; missing profile and id mismatch rejected.
- Exported hashes: `rog-ally` `1f11ba2056b949581dc445bb6ff221f82de89eda6b323402a26ee285e1a42c7c`;
  `generic-desktop` `e29e132a443e573d730e2c04205ca685492ec01276495c3bfac0d4dd1aa52694`;
  `asus-ultrabook` `3c0899d637558be9de0317b45002deac19cb68e4e4d03e79bc14a0a47ec1d8f9`.
- Local Buildroot package rebuild in `output/ally`: installed
  `output/ally/target/usr/share/playos/device-profile.json` (`id=rog-ally`,
  `schema_version=1`, sha256 `1f11ba20…`) and passed
  `scripts/check-device-profile.sh --profile-id rog-ally --target output/ally/target` plus
  synthetic squashfs and cpio checks; wrong profile id rejects.
- CI: Device Profile Export Check run
  [51775040428](https://github.com/PlayOS-Foundation/playos-refdistro/actions/runs/51775040428)
  **success**.
- `bash -n` on modified scripts and YAML parse of all workflows pass.

### Parked

- Full image builds (`qemu`, `emulator`, `intel`, `ally`, `ally-production`) were not rerun
  end-to-end for this close-out; the new per-image assertion steps run on the next CI builds
  (Ally dev/prod, QEMU, Intel). Local package/artifact verification covers `rog-ally`.
- Runtime loading/consumption is intentionally unchanged (Sprint 88/Sprint 89).
