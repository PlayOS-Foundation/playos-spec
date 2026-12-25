# Sprint 89 — Consumer Migration, Hardware Quirks and Profile Diagnostics

**Goal:** Make the profile contract actually drive runtime behavior: compositor, shell,
overlay and libplayos consume profile input actions/quirks/capabilities, retain safe built-in
fallbacks, and expose profile/capability/mismatch diagnostics through the dev companion.

**Primary outcome:** on the Ally the installed `rog-ally` profile controls Armoury Crate /
Command Center / volume / face-swap mappings and capability gates; QEMU uses
`generic-desktop` with no Ally quirks; `playos-dev doctor` (or equivalent) shows active
profile id/hash, effective capabilities and probe/profile mismatches; existing shell/overlay/
game behavior remains green.

**Status:** 🟢 Done (2026-12-25) — compositor/shell/overlay/devd/CLI consume the profile with fallbacks and diagnostics; host + QEMU + Ally evidence recorded, physical hardware-feel checks parked.

**Sequencing:** After [Sprint 88](Sprint-88.md) (loader + public API + init status); closes the
device-profile lane. Touches `playos-compositor`, `playos-shell`, `playos-overlay` (in
`playos-refdistro/src/playos-overlay`), `playos-platform-api` (evdev backend if needed),
`playos-tools` (`playos-dev`/`devd` diagnostics), `playos-refdistro` (overlay + pins),
`playos-spec` and `playos-memorymap` close-out. Parallel-safe with Lane B; no dependency on
S27/S25/S26.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-compositor playos-shell playos-platform-api playos-tools playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/sprints/Sprint-88.md`,
`playos-spec/src/device-profiles.md` and `schemas/device-profile-v1.json`,
`playos-memorymap/MODULES/device-profiles.md`,
`playos-platform-api/include/playos/playos_device.h` (from S88),
`playos-compositor/src/system_button.c` and `src/input.c`,
`playos-shell/src/input.c` and `src/input.c` reserved-node/reserved-key paths,
`playos-refdistro/src/playos-overlay/main.c` (`find_gamepad`, `poll_input`,
`poll_volume_nodes`, `open_volume_nodes`),
`playos-refdistro/src/playos-devd/main.c`, and `playos-tools/tools/playos-dev/playos_dev.py`
(`doctor`/status/profile commands).

### State of the world (condensed — still authoritative)

- S86–S88 provide: schema/contract, selected normalized JSON at
  `/usr/share/playos/device-profile.json`, `libplayos` `playos_device_*` API with effective
  capability intersection and input/display helpers, and init profile identity/hash logging +
  QueryStatus fields.
- Current hardcoded behavior that predates the contract:
  - `playos-compositor/src/system_button.c`: reserved keycode aliases (`BTN_MODE`,
    `KEY_PROG1`, `BTN_TRIGGER_HAPPY1`, `KEY_F17`, `KEY_PROG2`, `KEY_F16`, etc.) drive overlay
    show/hide; gamepad `BTN_MODE` is not seen by compositor's keyboard listener.
  - `playos-shell/src/input.c`: keyboard/vendor `KEY_PROG1`/`KEY_F17` are intentionally
    ignored for SYSTEM (compositor owns toggle); gamepad `BTN_MODE` uses shell
    `ShowOverlay`; hardware volume keys adjust through libplayos; `gamepad_face_swap` quirk
    is detected from controller name/phys (Ally xpad).
  - `playos-refdistro/src/playos-overlay/main.c`: direct evdev gamepad/volume-node reading,
    hardware volume keys, `PlayOS Virtual Gamepad` dev preference, popup/quit flow; it links
    `libplayos` and `libplayos-trusted`.
  - `playos-platform-api/src/backends/backend_evdev.c` has Xbox/ASUS key aliases and reserved
    button stripping; `playos-shell` and overlay also read evdev directly for trusted input.
- Current known quirks to migrate (keep fallback constants): Ally Armoury Crate / Command
  Center aliases, Ally `Microsoft X-Box 360 pad` face-swap quirk, hardware volume key
  handling, default display refresh/fallback (EDID preferred mode still wins).
- Dev companion `playos-dev` already has `doctor`, `status`, `config`, `logs`, `perf` etc.;
  `playos-devd` consumes QueryStatus and exposes `doctor`. Diagnostics must remain read-only
  for production/dev use; no game-facing API dependency on profile internals beyond
  `libplayos`.

### Gotchas that will cost hours

- **Do not regress the Armoury Crate duplicate-toggle bug:** shell must not also send
  `ShowOverlay` for keyboard/vendor `KEY_PROG1`/`KEY_F17`; the compositor owns that toggle,
  while shell owns gamepad `BTN_MODE` show path (or profile mapping must keep exactly one
  owner per source). Verify first press shows, second press hides on both source paths.
- **Virtual gamepad preference is dev-only and must remain robust:** overlay/shell choose
  `PlayOS Virtual Gamepad` when present for injection; if that node disappears, both must
  fall back to the physical controller (dead-evdev rescan). Do not hardcode virtual-only.
- **Reserved button boundary is security-sensitive:** games are in the `input` group and read
  `/dev/input` directly; the compositor/libplayos boundary still must strip reserved actions.
  Profile mappings must never route reserved actions into games.
- **Do not break existing host tests/ABI:** `playos-shell` has 21 host tests, platform-api
  stub tests, init tests; overlay has no host test suite but cross-build must be warning-free;
  buildroot cross-build for all touched packages must pass. Follow `playos-platform-api/AGENTS.md`
  ABI rules.
- **Profile path is rootfs-only:** no `/data` writable profile, no dev-only override silently
  changing production behavior. If an inspection command shows a mismatch, report it; do not
  mutate the profile.
- **EDID/probed hardware still wins:** profile display defaults are fallback/policy only; do
  not override EDID preferred timing or break 1080p/120 Hz on the Ally.
- **Built-in fallback must preserve current behavior** for QEMU/emulator/recovery when the
  profile is missing/invalid: default Xbox aliases, default mappings, no optional
  capabilities claimed without probe.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 89 — Consumer Migration, Hardware Quirks and Profile Diagnostics.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-89.md, then
playos-spec/src/device-profiles.md, Sprint 88, playos-memorymap/MODULES/device-profiles.md,
playos-platform-api/include/playos/playos_device.h, playos-compositor/src/system_button.c,
playos-shell/src/input.c, playos-refdistro/src/playos-overlay/main.c,
playos-refdistro/src/playos-devd/main.c and playos-tools/tools/playos-dev/playos_dev.py.

WORK ISOLATED: implement consumer migration in playos-compositor, playos-shell,
playos-refdistro (overlay), playos-platform-api if needed and playos-tools (diagnostics).
playos-spec and playos-memorymap are read-only except coordinator-owned close-out S89-T6.
Do not silently change profile mutation/security rules.

DELIVERABLE: compositor/shell/overlay/libplayos consume the profile's input actions and
quirks (with safe built-in fallbacks); capability gates use effective profile+probe results;
playos-dev/devd expose active profile id/hash/effective capabilities and mismatches; host
tests + cross-builds + QEMU generic-desktop and Ally rog-ally validation evidence; all
existing shell/compositor/overlay behavior remains green.
```

---

## Decisions locked

1. **One owner per reserved action:** compositor owns keyboard/vendor Armoury Crate toggle;
   shell owns gamepad `BTN_MODE` show path; profile action mapping may move key aliases into
   data, but the show/hide ownership rule and no-duplicate race remain invariant.
2. **Profile mapping resolution order:** active profile mapping → built-in default mapping
   (Xbox/ASUS aliases + Ally face-swap fallback) → no action. Unknown/lookup-miss never
   disables input.
3. **Quirks are profile-declared with safe fallback:** Ally xpad face-swap, Armoury Crate,
   Command Center and hardware volume aliases come from profile input/quirk data; the
   built-in fallback remains for recovery/missing profile. Quirk application/mismatch is
   logged once at startup or on first input-device discovery.
4. **Capability gates use S88 effective capability:** UI/features may query
   `playos_device_has_capability`; profile-supported + probe-present intersection is the
   contract. No consumer may treat profile-declared capability as presence without the
   probe/effective result. Existing feature behavior stays unchanged where probe confirms it.
   The ROG Ally 7.4 hardware features from S96–S100 (`power.firmware_profile`,
   `power.suspend_s0i3`, `power.battery_limit`, `power.tdp`, `display.panel_overdrive`,
   `wireless.bluetooth`) use these same profile ids/API gates; S98/S99 consume them for
   Settings row visibility instead of hardcoding sysfs checks in the shell.
5. **Display policy:** EDID/probed display facts remain authoritative; profile display
   defaults are used only when the probe has no preferred mode/default. Ally 1080p/120 Hz
   behavior must not regress.
6. **Diagnostics are read-only:** `playos-dev doctor`/new profile command (and `devd`) report
   profile id/schema/hash, effective capability table, probe/profile mismatches and fallback
   status. No runtime profile write/mutation API; production images never get a dev override
   path that silently changes behavior.
7. **Validation owns both platforms:** QEMU/emulator use `generic-desktop` with no Ally
   quirks; Ally dev uses `rog-ally` with the migrated behavior. Existing host tests and
   cross-builds must remain warning-free.

---

## Design

### Consumer matrix

| Consumer | Profile data consumed | Fallback / invariant |
|---|---|---|
| `playos-compositor` (`system_button.c`) | Home/system reserved action key aliases and action mapping; report/use profile id in diagnostics | Existing keyboard aliases still work when profile missing; compositor remains sole owner of keyboard toggle |
| `playos-shell` (`input.c`, UI gates) | Gamepad/face-swap/volume/home/quick action mapping and capability gates for features; keep gamepad `BTN_MODE` show path | Built-in Xbox/ASUS aliases and Ally face-swap fallback; existing input tests/screens stay green |
| `playos-overlay` (in refdistro) | Gamepad button/axis mapping, volume keys, quirk/device selection; capability-aware status if applicable | Prefer virtual dev gamepad when present; dead-fd rescan to physical; keep popup/quit/volume behavior |
| `libplayos` evdev backend | Reserved-button stripping and controller alias mapping driven by shared profile/action data | Built-in aliases remain; games never receive reserved actions |
| `playos-dev` / `playos-devd` | Profile id/schema/hash, effective capabilities, profile-vs-probe mismatch report in `doctor`/profile command | Read-only; no profile edits; QEMU/host stub still works |

### Diagnostics contract

Add/extend a read-only dev companion command (names may follow existing CLI style; document
in `playos-tools` docs and `RECIPES/13-dev-companion.md` if changed) that reports at least:

```text
Profile: rog-ally (schema 1, sha256 <first16>…)
Profile file: /usr/share/playos/device-profile.json
Capabilities:
  input.touch=on (profile=yes probe=yes)
  display.brightness=on (profile=yes probe=yes)
  power.battery=on (profile=yes probe=yes)
  ... mismatch/failure reason lines
```

`doctor` should fail or warn clearly on profile missing/invalid/mismatch, matching existing
doctor output style. Do not expose profile mutation; document how to inspect the image
artifact in S87.

### Validation

- Host: `playos-shell` ctest (21+), platform-api stub/evdev tests, init tests, new profile
  mapping/merge tests; overlay cross-build warning-free; `python3 -m py_compile` for
  playos-devd/CLI changed Python; `bash tools/check-screen-wiring.sh` if shell files changed.
- QEMU/emulator: boot `generic-desktop` image; verify init log/status profile id/hash,
  input/reserved behavior unchanged, no Ally quirks applied; diagnostics report generic
  profile.
- Ally: dev/rootfs or hot-swapped binaries with `rog-ally` profile; verify Armoury Crate
  first press shows overlay / second hides, Command Center screenshot path, gamepad A/B and
  D-pad mapping, volume rocker updates overlay bar, gamepad face-swap behavior, game quit /
  overlay flow; inspect `playos-dev doctor`/profile report. Record image/binary hashes and
  commands; hardware checks that cannot be automated are parked explicitly.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-compositor` | Consume profile input action/alias mapping in `system_button.c` (and any display/input capability use); preserve fallback/probe behavior; tests where host-buildable. |
| `playos-shell` | Consume profile input mappings/quirks/capability gates in `src/input.c` (and UI capability checks if required); preserve gamepad `BTN_MODE` / no-duplicate invariant; update tests. |
| `playos-refdistro` | Migrate `src/playos-overlay/main.c` input/volume/device mapping to profile/API with fallback; rebuild overlay; update pins/docs as needed. |
| `playos-platform-api` | If needed, align evdev backend reserved/alias mapping with shared profile/action data and add tests; no breaking ABI changes. |
| `playos-tools` | Add read-only profile/capability/mismatch diagnostics to `playos-dev`/`playos-devd`; docs; no profile mutation. |
| `playos-spec` | Close-out Result/roadmap/status and any contract deltas. |
| `playos-memorymap` | Close-out feature-page/STATUS updates and evidence. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S89-T1 | Migrate compositor reserved/system action mapping to the profile input contract with fallback; add/update tests | `playos-compositor` | done |
| S89-T2 | Migrate shell input/quirk/capability usage to the profile API; preserve no-duplicate system toggle and existing tests | `playos-shell` | done |
| S89-T3 | Migrate overlay (and libplayos evdev backend if needed) gamepad/volume/face-swap/quirk mapping with fallback; cross-build warning-free | `playos-refdistro`, `playos-platform-api` | done (cross-build; volume-node hardware injection parked) |
| S89-T4 | Add read-only profile id/hash/effective capability/mismatch diagnostics to `playos-dev`/`playos-devd` and dev docs | `playos-tools` | done |
| S89-T5 | Run validation matrix (host tests, cross-builds, QEMU generic-desktop, Ally rog-ally), record commands/results/screenshots/log lines | all touched repos | done (host/QEMU/Ally; physical button/volume/quit human checks parked) |
| S89-T6 | Close-out: Result write-up, pins/versions.lock, roadmap/STATUS/feature-page updates and parked-check list | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Compositor, shell, overlay and libplayos input/reserved behavior resolves through the
   profile/API where applicable, with built-in fallback; existing host tests and cross-builds
   are green and warning-free.
2. On QEMU/emulator `generic-desktop`: boot/status/diagnostics show the generic profile,
   no Ally quirks are applied, and existing shell/game/overlay behavior works.
3. On Ally `rog-ally`: Armoury Crate toggles overlay on/off cleanly (first press show, second
   press hide; no duplicate ShowOverlay race), Command Center/screenshot and hardware volume
   keys work, gamepad D-pad/buttons/face-swap mappings match current behavior, and overlay
   quit confirm exits without menu flash.
4. `playos-dev`/`devd` diagnostics report active profile id/schema/hash, effective
   capability states (profile/probe) and probe/profile mismatches without mutating the
   profile; output is documented.
5. Profile-capability gates use S88 effective intersection; a profile cannot make absent
   hardware appear present; missing/invalid profile falls back to generic behavior with a
   warning and no boot/game failure.
6. Evidence recorded in Result: test counts, build targets, image/binary hashes, QEMU/Ally
   log lines and any parked hardware checks; pins/STATUS/feature page updated.

---

## Test Strategy

- **Host (`ctest`):** compositor host tests (where registered), shell tests (`ctest`, 21+),
  platform-api stub/evdev tests, init tests; profile mapping/fallback/merge tests; Python
  syntax check for playos-devd/CLI; `check-screen-wiring.sh` if shell screen/input wiring
  changes; warning-free host/cross builds.
- **QEMU:** boot dev image with `generic-desktop`; verify init boot log/QueryStatus, profile
  diagnostics, no Ally quirks; existing boot check remains green.
- **Emulator:** build/run emulator target to ensure generic profile/first-frame path unchanged
  (or record if existing emulator run is parked).
- **On device (ROG Ally):** flash/update or hot-swap only binaries where allowed; verify
  Armoury Crate show/hide toggle, Command Center screenshot, gamepad/controller mappings,
  face-swap quirk, hardware volume bar, quit flow; capture logs/screenshots and record
  profile id/hash. Hardware human-feel checks stay explicitly parked if not automated.
- **Negative:** missing/corrupt profile on QEMU/host; verify fallback and diagnostics warning.

---

## Risks

| Risk | Mitigation |
|---|---|
| Duplicate reserved-button paths regress overlay toggle | Keep owner matrix explicit; test first/second press on both keyboard and virtual/gamepad paths |
| Profile data disables input on unexpected controllers | Mapping resolution always falls back to built-in Xbox/ASUS aliases; unit tests cover missing/mismatched entries |
| Overlay/shell dev virtual device handling causes stuck input | Preserve virtual preference + dead-fd rescan to physical; validate on hot-swap |
| Compositor/shell capability gates hide UI features unexpectedly | Effective capability must match existing probe behavior; add tests and verify QEMU/Ally before/after |
| Dev diagnostics accidentally mutate profile or expose writable path | Read-only commands; no `/data` profile; document inspection only |
| Hardware validation incomplete/parked | Record exact automated evidence and list human/device checks in Result + STATUS Parked |

---

## Result

**Closed:** 2026-12-25 — `playos-platform-api` `66ff051`, `playos-compositor` `1d8ea05`,
`playos-shell` `ef18772`, `playos-tools` `de654a6`, `playos-refdistro` `e5fd077` + pins
`2ee37a0`; spec close-out; memorymap updated.

### Consumer migration (profile first, built-in fallback preserved)

- **`playos-platform-api`**: default action map adds `KEY_F16` → QUICK_SETTINGS and
  `KEY_F17` → HOME (ROG Ally hid-asus aliases); `backend_evdev.c` reserved-button handling
  resolves `playos_device_input_action()` first (HOME→SYSTEM, QUICK_SETTINGS→QUICK_MENU) with
  the existing `BUTTON_MAP` fallback so games still never receive reserved buttons; `test_device`
  extended. Note the v1 `home_button`/`quick_settings_button` profile aliases are vendor tokens
  (`asus_armoury`/`asus_command_center`), so numeric reserved-key resolution uses the API's
  built-in Xbox/ASUS alias fallback for this profile.
- **`playos-compositor`**: `system_button.c` resolves reserved keys through
  `reserved_action()` (profile/API first, built-in switch fallback); HOME toggles the overlay,
  QUICK_SETTINGS is consumed; logs the active profile id/schema at init; links libplayos and
  the Buildroot package depends on `playos-platform-api`. Host build + ctest 2/2 (`gpu-select`,
  `perf-stats`) pass; no new warnings.
- **`playos-shell`**: `input.c` resolves HOME/QUICK_SETTINGS/VOLUME_UP/VOLUME_DOWN through
  `playos_device_input_action()` before the legacy switch, preserving the owner invariant
  (keyboard/vendor HOME is swallowed for the compositor; gamepad `BTN_MODE` drives shell
  `ShowOverlay`; `KEY_F18` release handling and meta fallback stay in the legacy switch).
  Standard face buttons/d-pad remain on the per-device DB + Ally face-swap path (profile
  overrides are available through the API for S98+ gates). Logs profile id/schema and effective
  `input.basic`/`input.touch` at init and includes `profile=` in the face-swap line. Host ctest
  **21/21** pass; no new warnings.
- **`playos-overlay` (refdistro)**: `poll_input` and `poll_volume_nodes` use
  `playos_device_input_action()` (A/B/dpad/select/volume); ABS_HAT handling, virtual-gamepad
  preference, dead-fd rescan and popup/quit flow are unchanged; logs profile id/schema at
  startup. Cross-built in the Ally dev image (build EXIT=0).
- **`playos-devd` / `playos-dev`**: new read-only `device_profile` devd op (id/name/schema/hash,
  profile file, display defaults, 15 capabilities with supported/probed/effective and
  `probe_without_profile`/`profile_without_probe` mismatches); `doctor` adds a `device_profile`
  check that fails on generic fallback; CLI adds `device-profile` (human report or global
  `--json`); docs updated in memorymap RECIPES/13. `python3 -m py_compile` and devd host test
  **1/1** pass.

### Evidence

- **Host:** platform-api ctest 8/8 (`test_device` extended), shell ctest 21/21, compositor
  ctest 2/2, devd host 1/1; host builds of all touched components clean of new warnings.
- **QEMU (`generic-desktop`):** `make qemu-build` EXIT=0; profile artifact verified
  `generic-desktop` sha256 `e29e132a…`; `qemu-boot-check.sh --timeout 90` rc=0 with
  `[device] device profile id=generic-desktop schema_version=1 sha256=e29e132a…` and
  `platform_profile=absent` (EPP path unchanged).
- **Ally (`rog-ally`, local S88+S89+S96 image, slot b, kernel 7.4.0):**
  - logs: init id/hash line; shell
    `device profile rog-ally (schema 1) active (effective input.basic=1 touch=1)` and
    `face-swap quirk ON ... profile=rog-ally`; compositor
    `device profile 'rog-ally' (schema 1) reserved-button mapping active`; overlay
    `device profile rog-ally (schema 1) active`.
  - diagnostics: `playos-dev device-profile` prints the profile table (matching S88 hash and
    supported/probed/effective values; mismatches listed for `/dev/input` keyboard/mouse/touchpad
    and S96 `power.*` probes not declared by rog-ally); `doctor` `device_profile ok` detail
    `id=rog-ally schema=1 sha256=1f11ba20…`.
  - reserved-action injection (uinput keyboard, game `com.playos.sdk-reference` foreground):
    `KEY_F17` (0xbb) logged `reserved button 0xbb action=1 (fg_state=2)` and toggled
    `GAME_FOREGROUND → PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND`; a second press
    (`fg_state=3`) returned to `GAME_FOREGROUND`; `KEY_F16` (0xba) logged `action=2` and was
    consumed with no state change. Game launch/terminate and return to `SHELL_FOREGROUND`
    worked; overlay screenshot `/tmp/s89-overlay.png`.
- **Pins:** `PLAYOS_PLATFORM_API_COMMIT=66ff051`, `PLAYOS_COMPOSITOR_COMMIT=1d8ea05`,
  `PLAYOS_SHELL_COMMIT=ef18772`; `playos-tools` and `playos-refdistro` commits above.

### Parked

- Physical Armoury Crate / Command Center button presses, hardware volume-rocker operation
  through the shell's reserved-node path (a runtime uinput test device was classified as a
  skipped gamepad by the shell, so volume-key injection was not captured), face-swap feel,
  overlay quit-confirm human check, and emulator run remain human/device checks. The reserved
  node discovery/volume path itself is unchanged; only the action mapping is routed through the
  API.
- Standard face buttons/d-pad in shell/overlay still resolve through the per-device
  controller DB + Ally face-swap with API defaults; profile data does not replace those
  mappings in this sprint (reserved/volume actions are profile-driven).
- Dev image CI build (`dev-v0.3.29`) with this close-out is triggered by the tag; the Ally was
  validated on the local S88+S89 build.
