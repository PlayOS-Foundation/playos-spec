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

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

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
| S96-T1 | Enable `HOTPLUG_PCI` + `ASUS_WMI` + `ASUS_NB_WMI` + `ASUS_ARMOURY` in Ally kernel config; audit olddefconfig delta; verify QEMU/emulator/Intel configs unchanged; build Ally dev/prod rootfs | `playos-refdistro` | not started |
| S96-T2 | Implement profile → (EPP, platform_profile) mapping/writers and active-profile read with fallback in init and platform-api | `playos-init`, `playos-platform-api` | not started |
| S96-T3 | Add/extend host tests for mapping and fallback; run init/platform-api/compositor host ctests | `playos-init`, `playos-platform-api` | not started |
| S96-T4 | Boot Ally dev image: capture dmesg (asus-wmi/armoury, MCU version), platform_profile choices, Armoury/battery sysfs inventory; switch Power Save/Balanced/Performance and capture sysfs/screenshots; QEMU boot check | `playos-refdistro`, `playos-spec`, `playos-memorymap` | not started |
| S96-T5 | Close-out: Result write-up, sysfs contract notes, spec/refdistro/memorymap pins and roadmap/STATUS update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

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

**Closed:** _pending_ — fill at close-out with config delta, host ctest output, Ally sysfs/dmesg
evidence, profile-switch screenshots/logs, image sizes/boot time and parked human checks.
