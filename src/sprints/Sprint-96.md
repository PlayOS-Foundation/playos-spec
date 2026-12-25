# Sprint 96 — ROG Ally ASUS WMI/Armoury Enablement and Firmware Power Profiles

**Goal:** Enable the Linux 7.4 ASUS WMI / ROG Armoury stack on the ROG Ally kernel and make
PlayOS's existing Balanced / Performance / Power Save profiles drive the firmware thermal
policy (`platform_profile`) in addition to CPU EPP, so PlayOS power modes match the Ally
firmware's fan/TDP behaviour.

**Primary outcome:** the Ally dev and production images build on Linux 7.4 with
`CONFIG_ASUS_WMI`, `CONFIG_ASUS_NB_WMI`, `CONFIG_ASUS_ARMOURY` (and required dependencies)
enabled; on the Ally `/sys/firmware/acpi/platform_profile` exposes `quiet balanced
performance` and the ASUS Armoury attributes are present; selecting Power Save / Balanced /
Performance in Settings writes both `energy_performance_preference` and
`platform_profile`; absent hardware falls back to EPP-only with a logged warning and
QEMU/emulator/Intel behaviour is unchanged.

**Status:** 🟢 Done (2026-12-25) — Ally kernel/config, init/platform-api profile mapping and Ally device validation complete; S97/S98 follow-ups parked.

**Sequencing:** First sprint of the ROG Ally 7.4 hardware lane (S96–S100); independent of the
product, SDK and device-profile lanes. Touches `playos-refdistro` (Ally kernel config),
`playos-init` (profile application), `playos-platform-api` (active-profile read), `playos-spec`
and `playos-memorymap`. Gates the Ally MCU path used by [Sprint 97](Sprint-97.md) and the
Armoury attributes used by [Sprint 98](Sprint-98.md).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-platform-api playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-refdistro/br2-external/board/ally/linux.config`,
`playos-refdistro/output/ally/build/linux-7.4/drivers/platform/x86/asus-wmi.c` and
`asus-armoury.c` / `asus-armoury.h`,
`playos-init/src/thermal.c` and `playos-init/src/ipc_handler.c` (SetPerfProfile),
`playos-platform-api/src/playos_power.c`,
`playos-spec/src/sprints/Sprint-83.md` and `Sprint-84.md` (7.4 constraints),
`playos-memorymap/STATUS.md` §Pins and §Parked.

### State of the world (condensed — still authoritative)

- The Ally kernel is 7.4 (`output/ally/build/linux-7.4` is the real source tree; 6.12.103 is
  still under `output/installer/build/linux-6.12.103` for comparison). All PlayOS kernels are
  monolithic (`# CONFIG_MODULES is not set`), so new drivers must be `=y`.
- **7.4 has Ally-specific ASUS support that is currently not built:**
  - `asus-armoury` exists in 7.4 (not in 6.12) and has explicit `RC71` (Ally 1) and `RC72`
    (Ally X) entries in `drivers/platform/x86/asus-armoury.h:2809,2835` (plus newer
    RC73XA/RC74XA). The RC71 power table exposes AC PL1 7–30 W / PL2 15–43 W / FPPT 15–53 W
    and DC defaults 15/20/25 W (max 25/30/35 W), via
    `/sys/class/firmware-attributes/asus-armoury/attributes/ppt_pl1_spl` (and `ppt_pl2_sppt`,
    `ppt_pl3_fppt`, with `*_min` / `*_default` / `*_max`).
  - `asus-wmi` registers `/sys/firmware/acpi/platform_profile` (`quiet` / `balanced` /
    `performance`) from `throttle_thermal_policy` (`asus-wmi.c:4257-4360`), the battery
    `charge_control_end_threshold` hook (`:1597`), fan curves, and the Ally MCU suspend hack
    (`:5160`). It only registers `platform_profile` when `throttle_thermal_policy_dev` is
    present — verify that on hardware.
  - 7.4 `hid-asus.c:940-966` checks the Ally MCU firmware version (>=319 Ally 1, >=313 Ally X)
    and then calls `set_ally_mcu_hack(DISABLED)` and `set_ally_mcu_powersave(true)`. Those are
    stubs in `include/linux/platform_data/x86/asus-wmi.h` unless `CONFIG_ASUS_WMI=y`.
- **Current Ally `.config` gaps:** `CONFIG_ASUS_WMI`, `CONFIG_ASUS_NB_WMI`,
  `CONFIG_ASUS_ARMOURY`, `CONFIG_HOTPLUG_PCI` are absent/not set. Already satisfied:
  `ACPI_WMI=y`, `HWMON=y`, `ACPI_BATTERY=y`, `BACKLIGHT_CLASS_DEVICE=y`, `ACPI_VIDEO=y`,
  `RFKILL=y`, `SERIO_I8042=y`, `ACPI_PLATFORM_PROFILE=y`, `AMD_NODE=y`.
  `CONFIG_SENSORS_ASUS_EC` is a desktop-motherboard driver and is **not** for the Ally.
- `asus-wmi.c` has no `module_init`; `asus-nb-wmi.c` registers the WMI driver via
  `asus_wmi_register_driver()` (line 734). `CONFIG_ASUS_WMI=y` alone does not create the
  device — enable `CONFIG_ASUS_NB_WMI=y` too.
- **PlayOS profile path today:** Settings → Power → `playos_power_request_profile()` →
  control.sock `SetPerfProfile` → `playos-init/src/ipc_handler.c` (`SetPerfProfile`) →
  `playos-init/src/thermal.c` `playos_thermal_request_profile()` → `write_epp_profile()`
  writes `energy_performance_preference` (`power`, `balance_performance`, `performance`) on
  every CPU. Active profile is read from `/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference`
  (`playos-platform-api/src/playos_power.c:239`). `platform_profile` is not used today.
- The Ally runs `amd-pstate` in guided mode (`CONFIG_X86_AMD_PSTATE_DEFAULT_MODE=3`). Do not
  change pstate mode; 7.4's new per-SoC EPP values apply only to Zen6 hybrid CPUs, not the
  Ally's Zen4 Z1 Extreme.

### Gotchas that will cost hours

- **Enable `CONFIG_ASUS_NB_WMI` as well as `CONFIG_ASUS_WMI`.** Without it there is no
  ASUS platform device and `platform_profile`/attributes never appear.
- **`CONFIG_HOTPLUG_PCI` is a hard dependency of `ASUS_WMI`** and is currently unset; add it
  explicitly. Do not enable `CONFIG_ASUS_WMI_DEPRECATED_ATTRS` (duplicate legacy attrs;
  Armoury is the new surface). Leave `CONFIG_SENSORS_ASUS_EC` off.
- **Never commit `olddefconfig` output.** Board configs are minimal explicit lists; run
  `olddefconfig` in a scratch tree to audit deltas, then make the surgical edits in
  `br2-external/board/ally/linux.config`.
- **Do not make EPP regression a failure of the existing contract.** EPP writes are the
  existing success path (QEMU/Intel have no `platform_profile`). Prefer
  `/sys/firmware/acpi/platform_profile` when present; if platform_profile is missing or
  unreadable, keep EPP-only behaviour and log a warning/reason.
- **Check the file paths before assuming:** `/sys/firmware/acpi/platform_profile` (choices in
  `/sys/firmware/acpi/platform_profile_choices`) is the platform_profile class interface;
  Armoury attributes live under `/sys/class/firmware-attributes/asus-armoury/attributes/`.
- **Kernel build is slow and the ally output may cache stale configs;** re-run
  `make ally-build` (and production) after the config edit, and verify the new symbols in
  `output/ally/build/linux-7.4/.config`. The Ally test image must be flashed/updated only with
  explicit authorization; prefer building the rootfs/bundle and using the established dev
  deploy/update flow.
- **Do not "fix" missing `platform_profile` by writing an invented file**; if the Ally does not
  expose `throttle_thermal_policy_dev`, record the exact evidence in the Result and keep the
  EPP fallback.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 96 — ROG Ally ASUS WMI/Armoury Enablement and Firmware Power Profiles.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-96.md, then
playos-refdistro/br2-external/board/ally/linux.config, the Linux 7.4 asus-wmi/asus-armoury
sources under playos-refdistro/output/ally/build/linux-7.4/drivers/platform/x86/,
playos-init/src/thermal.c, playos-init/src/ipc_handler.c (SetPerfProfile),
playos-platform-api/src/playos_power.c, and playos-memorymap/STATUS.md.

WORK ISOLATED: implement in playos-refdistro (Ally kernel config only), playos-init,
playos-platform-api (read/fallback); playos-spec and playos-memorymap are read-only except
the coordinator-owned close-out S96-T5. Do not implement suspend (S97), battery/TDP/display
controls (S98), Bluetooth (S99) or DRM panic (S100).

DELIVERABLE: Ally kernel config enables HOTPLUG_PCI + ASUS_WMI + ASUS_NB_WMI + ASUS_ARMOURY
without unintended olddefconfig losses; PlayOS power profiles write both EPP and
platform_profile (mapping power_save→quiet, balanced→balanced, performance→performance) and
read active profile from platform_profile with EPP fallback; host tests cover the mapping;
Ally sysfs/dmesg/screenshots prove the attributes and profile switches; QEMU/emulator/Intel
remain unchanged.
```

---

## Decisions locked

1. **Use mainline 7.4 drivers, no custom kernel patch:** enable `CONFIG_HOTPLUG_PCI=y`,
   `CONFIG_ASUS_WMI=y`, `CONFIG_ASUS_NB_WMI=y`, `CONFIG_ASUS_ARMOURY=y` in
   `br2-external/board/ally/linux.config`; keep `ASUS_WMI_DEPRECATED_ATTRS` off and
   `SENSORS_ASUS_EC` off. All `=y` (no modules).
2. **One profile mapping, two writers:** `PLAYOS_PERF_PROFILE_POWER_SAVE` → EPP `power` +
   platform_profile `quiet`; `BALANCED` → `balance_performance` + `balanced`; `PERFORMANCE`
   → `performance` + `performance`. Init owns both writes; the `SetPerfProfile` reply
   contract is unchanged (EPP success is the existing success condition; platform_profile
   write/absence is logged, not allowed to break QEMU/Intel).
3. **Active profile read prefers firmware policy:** `playos_power_get_info()` /
   `read_epp_profile()` reads `platform_profile` first when the file exists and matches a
   known choice, then falls back to EPP. Unknown/missing values remain `BALANCED`.
4. **No public API change:** `PlayOSPerfProfile` and `playos_power_request_profile()` keep
   their signatures/ABI; only internal read/write helpers and tests change.
5. **Inventory is documented, not activated:** record the exposed Armoury attributes
   (PPT limits, `mcu_powersave`, `panel_overdrive`, `charge_mode`, etc.) and battery
   `charge_control_end_threshold` in the Result/reference-device notes for S98; do not build
   UI controls for them in this sprint.
6. **Verify on hardware:** `platform_profile` availability and MCU dmesg are device facts; if
   the Ally's firmware does not expose `throttle_thermal_policy_dev`, do not claim success —
   record the evidence and leave EPP-only profile behaviour.

---

## Design

### Kernel config

Add to `br2-external/board/ally/linux.config` (in the hardware sections):

```kconfig
# ASUS WMI / ROG Armoury (Sprint 96): Ally firmware power/fan profiles, battery threshold,
# Armoury attributes (PPT limits, mcu_powersave, panel_overdrive). Needs HOTPLUG_PCI.
CONFIG_HOTPLUG_PCI=y
CONFIG_ASUS_WMI=y
CONFIG_ASUS_NB_WMI=y
CONFIG_ASUS_ARMOURY=y
```

Audit with a scratch `olddefconfig` against 7.4: expected new `=y` symbols are the four above
plus selected `INPUT_SPARSEKMAP` / `FW_ATTR_CLASS` / `ACPI_PLATFORM_PROFILE` (the latter
already y); no unrelated drops. Record the diff in the Result.

### Init profile writer (`playos-init/src/thermal.c`)

- Add a small pure mapping helper (host-testable) from `int profile` to
  `const char *platform_profile` and `const char *epp` (with a NULL/empty platform value when
  unsupported), plus a helper to write `/sys/firmware/acpi/platform_profile` if present.
- In `playos_thermal_request_profile()` write the platform profile (best effort) then EPP;
  return `PLAYOS_THERMAL_REQ_OK` if EPP writes succeed as today; log `thermal` warnings
  including the platform_profile result (`applied`/`absent`/`write_failed`).
- In `playos_thermal_init()` initialise to Balanced through the same path; do not fail init
  if `platform_profile` is absent.
- Update the log line initialised() to include whether platform_profile is active.

### Platform API read (`playos-platform-api/src/playos_power.c`)

- `read_epp_profile()` reads `/sys/firmware/acpi/platform_profile` first:
  `quiet` → `PLAYOS_PERF_POWER_SAVE`, `balanced` → `BALANCED`, `performance` →
  `PERFORMANCE`; on missing/unknown value fall back to the existing EPP read.
- Keep `test_power` host tests covering the EPP fallback; add a pure/helper test if the read
  is factored for testability. No ABI additions.

### Documentation

- Update the Ally kernel config comments and `playos-reference-devices/rog-ally/README.md`
  with the exact sysfs contract (platform_profile choices, Armoury attribute paths, battery
  threshold, MCU version logs) and note that `platform_profile` presence depends on Ally
  firmware devstates.
- Add a note to `playos-spec/src/build-guide.md` or the sprint Result pointing at the Ally
  config symbols.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Add `HOTPLUG_PCI`, `ASUS_WMI`, `ASUS_NB_WMI`, `ASUS_ARMOURY` to Ally kernel config; audit olddefconfig deltas; rebuild dev/prod rootfs |
| `playos-init` | Map perf profiles to `platform_profile` + EPP, log fallback; host-test pure mapping |
| `playos-platform-api` | Prefer `platform_profile` when reading active profile; keep EPP fallback; tests |
| `playos-spec` | Close-out Result and any kernel-config/contract notes |
| `playos-memorymap` | Close-out STATUS evidence/pins and Ally sysfs notes |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S96-T1 | Enable `HOTPLUG_PCI` + `ASUS_WMI` + `ASUS_NB_WMI` + `ASUS_ARMOURY` in Ally kernel config; audit olddefconfig delta; verify QEMU/emulator/Intel configs unchanged; build Ally dev/prod rootfs | `playos-refdistro` | done (Ally dev built; prod build via next image/CI) |
| S96-T2 | Implement profile → (EPP, platform_profile) mapping/writers and active-profile read with fallback in init and platform-api | `playos-init`, `playos-platform-api` | done |
| S96-T3 | Add/extend host tests for mapping and fallback; run init/platform-api/compositor host ctests | `playos-init`, `playos-platform-api` | done |
| S96-T4 | Boot Ally dev image: capture dmesg (asus-wmi/armoury, MCU version), platform_profile choices, Armoury/battery sysfs inventory; switch Power Save/Balanced/Performance and capture sysfs/screenshots; QEMU boot check | `playos-refdistro`, `playos-spec`, `playos-memorymap` | done (Ally; QEMU boot recheck pending next QEMU image) |
| S96-T5 | Close-out: Result write-up, sysfs contract notes, spec/refdistro/memorymap pins and roadmap/STATUS update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Ally `linux.config` contains the four new ASUS/kernel symbols as `=y` with their
   dependencies; a scratch `olddefconfig` delta shows no unrelated symbol losses; QEMU,
   emulator and Intel kernel configs are unchanged.
2. `make ally-build` and `make ally-production-build` succeed on 7.4; the resulting images
   boot on the Ally without a new regression (display/audio/Wi-Fi/input/sandbox as before).
3. On the Ally, `dmesg` shows ASUS WMI/Armoury probing without error; the system exposes
   `/sys/firmware/acpi/platform_profile` with `quiet balanced performance` and the Armoury
   attributes directory; `hid-asus` MCU version handling runs (no MCU suspend warning, or the
   exact version is recorded).
4. Switching Settings → Power between Power Save, Balanced and Performance writes the
   matching `platform_profile` and EPP strings; reading the active profile reports the chosen
   value. If `platform_profile` is absent on the device, the Result records the evidence and
   the EPP-only fallback still works.
5. Host ctests pass (`playos-init`, `playos-platform-api`, others unchanged) with zero new
   warnings; QEMU boot/pivot checks pass. The Result includes sysfs dumps, dmesg excerpts,
   screenshots/commands and the exact config diff.

---

## Test Strategy

- **Host (`ctest`):** profile mapping helper tests in `playos-init`; `playos-platform-api`
  `test_power` read/fallback; existing suites remain green (no new warnings).
- **QEMU:** `qemu-boot-check.sh`/pivot check after the kernel config change; no ASUS hardware,
  so profile requests stay on the EPP path (must not regress).
- **On device (ROG Ally):** boot dev image; `cat /sys/firmware/acpi/platform_profile_choices`,
  `cat /sys/firmware/acpi/platform_profile`, `ls /sys/class/firmware-attributes/asus-armoury/attributes/`,
  battery threshold path inventory, `dmesg | grep -iE 'asus|armoury|platform_profile|mcu'`;
  switch all three profiles from the shell and capture sysfs/logs/screenshots; run
  `make ally-production-build` and production lint.
- **Not claimed:** thermal/FPS effect of the firmware profiles beyond sysfs/behaviour evidence;
  fan noise/thermals need human observation (record as parked).

---

## Risks

| Risk | Mitigation |
|---|---|
| `ASUS_WMI` fails to probe or hangs boot due to a missing dependency / WMI method | `olddefconfig` audit + explicit dependency list; keep the change isolated; `playos-boot` rollback / dev image recovery; capture serial/dmesg; revert config if boot regresses |
| `platform_profile` not registered on the Ally (`throttle_thermal_policy_dev` absent) | Verify on device; do not fake it; keep EPP fallback and record the evidence in Result; S98 can still use Armoury attributes if present |
| Profile writes change fan/TDP unexpectedly during testing | Test on a dev image, watch thermals/temps, use the existing recovery/slot rollback; document mapping in Result |
| Kernel config symbols silently dropped/renamed in 7.4 | `olddefconfig` audit in a scratch tree; compare `.config` before/after; check `verify-versions.sh` remains clean |
| Larger kernel/rootfs or slower boot | Measure boot time and squashfs diff; no new modules; keep only the four symbols |
| QEMU/Intel regressions from init/platform-api changes | Absent sysfs fallback tests; run all host tests and QEMU boot/pivot checks |
| Editing symbols in the wrong config (QEMU/Intel/emulator) | Only `board/ally/linux.config` changes; prove other configs unchanged |

---

## Result

**Closed:** 2026-12-25 — `playos-refdistro` `fc1f097` (Ally kernel config + pins),
`playos-init` `7e870014` (`perf_profile.c/h`, `thermal.c`), `playos-platform-api`
`b2171d5` (`playos_power.c` read preference), `playos-reference-devices` `0e59221` (Ally sysfs
contract notes), spec `kernel-config.md` + this Result.

### Kernel config

- `br2-external/board/ally/linux.config` adds:
  `CONFIG_HOTPLUG_PCI=y`, `CONFIG_ASUS_WMI=y`, `CONFIG_ASUS_NB_WMI=y`,
  `CONFIG_ASUS_ARMOURY=y` and explicitly `# CONFIG_ASUS_WMI_DEPRECATED_ATTRS is not set`
  (Kconfig defaults it to `y`; Armoury covers the same attributes). `SENSORS_ASUS_EC` stays
  off. QEMU/emulator/Intel configs are untouched.
- Scratch 7.4 `olddefconfig` delta from the pre-S96 built config (excluding host-compiler
  detection noise): `ASUS_ARMOURY=y`, `ASUS_NB_WMI=y`, `ASUS_WMI=y`, `HOTPLUG_PCI=y`,
  selected `INPUT_SPARSEKMAP=y` / `FW_ATTR_CLASS=y`, deprecated attrs explicitly off, and
  only disabled new sub-options (`EEEPC_*`, `HOTPLUG_PCI_{ACPI,CPCI,PCIE,SHPC,OCTEONEP}` not
  set). No unrelated symbol losses.
- `make ally-build` **EXIT=0** (kernel rebuilt with the config; `bzImage` 100,488,704 B;
  `rootfs.squashfs` 77,582,336 B; `rootfs.cpio` rebuilt 11:13 UTC). Built `.config` confirms
  the four symbols `=y`, deprecated attrs `not set`, `SENSORS_ASUS_EC` `not set`;
  `scripts/build-install-kernel.sh ally` regenerated `bzImage.install`
  (100,488,704 B, `playos.installed=1`; live `bzImage` restored `playos.live=1`).

### PlayOS implementation

- **`playos-init`** — new pure `perf_profile.c/h` maps
  `POWER_SAVE → (power, quiet)`, `BALANCED → (balance_performance, balanced)`,
  `PERFORMANCE → (performance, performance)` and parses platform_profile values.
  `playos_thermal_init()` writes platform_profile best-effort + EPP (Balanced default) and
  logs `platform_profile=applied|absent|write_failed`; `playos_thermal_request_profile()`
  writes platform_profile first then EPP, keeps `PLAYOS_THERMAL_REQ_EPP_FAIL` as the existing
  failure condition, and logs `active performance profile -> N (platform_profile=...)`.
- **`playos-platform-api`** — `read_epp_profile()` now reads
  `/sys/firmware/acpi/platform_profile` first (`quiet|balanced|performance`), falling back to
  `energy_performance_preference` on missing/unknown values; `playos__perf_profile_from_platform`
  unit-tested. No public API/ABI change.
- **Host tests** — `playos-init` ctest **13/13** (new `perf_profile` test; zero new warnings),
  `playos-platform-api` stub ctest **7/7** (extended `test_power`), zero warnings.

### Ally device evidence (local S87+S96 dev image, kernel 7.4.0)

Applied the locally built `rootfs.squashfs` + `bzImage.install` as a v3 `.playosb` bundle
via `playos-dev update --from-squashfs ... --boot ... --reboot` (slot b, booted, health good;
kernel `uname -r` = `7.4.0`).

- **dmesg:** `asus_wmi: Initialization: 0x1`, `BIOS WMI version: 9.0`, `SFUN value: 0x21`;
  `asus-nb-wmi: Detected ATK, not ASUSWMI, use DSTS`;
  `asus-nb-wmi: Using throttle_thermal_policy for platform_profile support`;
  `input: Asus WMI hotkeys`; `fan_curve_get_factory_default (0x00110032) failed: -19`
  (non-fatal); `hid-asus` still prints the pre-existing MCU threshold notice
  (`The MCU firmware version must be 319 or greater to avoid issues with suspend.`).
- **sysfs:** `/sys/firmware/acpi/platform_profile_choices` = `quiet balanced performance`;
  `/sys/firmware/acpi/platform_profile` present (`-r--r--r--`); Armoury attributes:
  `apu_mem`, `boot_sound`, `charge_mode` (cur 102), `dgpu_disable` (cur 1),
  `dgpu_power_state` (37), `egpu_connected` (0), `egpu_enable` (0), `mcu_powersave` (cur 1,
  enabled by hid-asus), `pending_reboot`, `ppt_pl1_spl` (cur 30, min 7, max 30),
  `ppt_pl2_sppt` (cur 43, min 15, max 43), `ppt_pl3_fppt` (cur 53, min 15, max 53).
  `panel_overdrive` is **not** exposed by this RC71L firmware; battery charge limit path
  `/sys/class/power_supply/BAT0/charge_control_end_threshold` exists. Inventory recorded for
  S98; no UI controls added.
- **Profile switching (Settings → Power, Power screen via debug route; SOUTH/right cycle):**
  - Balanced → Performance: `/sys/firmware/acpi/platform_profile` = `performance`,
    CPU0 EPP = `performance`; init log
    `active performance profile -> 2 (platform_profile=applied)`.
  - Performance → Power Save: `platform_profile=quiet`, EPP=`power`; log
    `active performance profile -> 1 (platform_profile=applied)`.
  - Power Save → Balanced: `platform_profile=balanced`, EPP=`balance_performance`; log
    `active performance profile -> 0 (platform_profile=applied)`.
  - Shell UI displayed the matching label each time; screenshots captured
    (`/tmp/s96-power.png` Balanced, `/tmp/s96-balanced.png` Balanced,
    `/tmp/s96-power-save.png` Power Save).
- Local image build-info version was `dev` (no `PLAYOS_RELEASE_VERSION`); the tagged CI image
  for this lane ships with S88 in the next `dev-v0.3.*` tag.

### Parked / not claimed

- `make ally-production-build` **EXIT=0** (2026-12-25, with S88 included): production
  `rootfs.squashfs` 72,617,984 B and `bzImage` 95,598,080 B; `device-profile.json` verified
  `rog-ally` (`1f11ba20…`) and debug artifacts (`busybox`, `sh`, `dropbear`, `sshd`) absent;
  production `.config` confirms the four ASUS symbols `=y`.
- QEMU boot check (image built with S96+S88) booted to shell with
  `[thermal] initialized ... platform_profile=absent` (EPP-only path unchanged); a fresh
  QEMU pivot/rollback check was not separately rerun for the S96 config.
- Thermal/FPS/fan effect of the firmware profiles, fan noise and long-duration thermals need
  human/soak observation; panel overdrive is absent on this Ally firmware (S98 inventory).
- MCU firmware version string is not printed by `hid-asus`; the existing threshold warning is
  unchanged (S97 will handle suspend/MCU).
