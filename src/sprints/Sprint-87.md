# Sprint 87 — Build-Time Profile Export and Image Selection

**Goal:** Make the validated device profiles part of the image build: select one profile per
target, export it deterministically from TOML to the normalized runtime JSON artifact, install
it read-only in the image, and prove in CI that QEMU/emulator/Intel/Ally images carry the
intended profile.

**Primary outcome:** every target image contains
`/usr/share/playos/device-profile.json` matching its selected profile id/hash; builds fail on
invalid profiles; `versions.lock` and `make setup` pin the reference-devices source; CI and
image checks assert the installed profile.

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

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
| S87-T1 | Pin `playos-reference-devices` in `versions.lock`, update `verify-versions.sh`/`make setup` to clone or symlink it into `src/`, and verify fresh-clone behavior | `playos-refdistro` | not started |
| S87-T2 | Add deterministic profile validation/export tool + Buildroot package installing `/usr/share/playos/device-profile.json`; fail build on invalid/unknown profile | `playos-refdistro` | not started |
| S87-T3 | Wire profile selection into all five defconfigs, add target mapping checks and image/CI assertions (QEMU/emulator/Intel/Ally dev+prod) | `playos-refdistro` | not started |
| S87-T4 | Close-out: Result evidence (artifact paths/hashes, commands), pins, roadmap/STATUS/feature-page updates | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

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

**Closed:** _pending_ — fill at close-out with pin/sha, artifact paths and checksums,
defconfig mapping evidence, CI/check commands and any parked checks.
