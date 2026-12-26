# Sprint 97 — ROG Ally Suspend/S0i3 and MCU Wake

**Goal:** Enable real suspend-to-idle (s2idle/S0i3) on the ROG Ally kernel 7.4 with the AMD
PMC driver and the 7.4 ASUS Ally MCU handling, and make the existing Sleep action in the
shell/overlay and init's post-resume clock check work reliably on hardware.

**Primary outcome:** Ally dev and production images build with `CONFIG_SUSPEND`,
`CONFIG_RTC_CLASS` and `CONFIG_AMD_PMC` enabled (plus the S96 ASUS WMI/MCU path); on the
Ally, Sleep from Settings → Power and from the in-game overlay enters s2idle, the power
button wakes the device, the game resumes, the clock remains correct, and `dmesg` shows
AMD PMC S0i3 entry/resume with no hang or panic; QEMU/emulator/Intel boot unchanged.

**Status:** 🟢 Done (2026-12-26) — implemented and validated on the ROG Ally; production image rebuild parked.

**Sequencing:** Second sprint of the ROG Ally 7.4 hardware lane (S96–S100); depends on
[Sprint 96](Sprint-96.md) (ASUS WMI enabled so the Ally MCU suspend hack and
`set_ally_mcu_powersave()` are real, not stubs). Independent of S98/S99/S100 except shared
edits to `board/ally/linux.config` — rebase on the previous lane commit. Touches
`playos-refdistro`, `playos-init`, `playos-spec`, `playos-memorymap`; closes the S47 parked
suspend wake test.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-refdistro/output/ally/build/linux-7.4/drivers/platform/x86/amd/pmc/Kconfig`,
`drivers/platform/x86/amd/pmc/pmc.c` and `pmc-quirks.c`,
`playos-init/src/shutdown.c` (`playos_suspend`),
`playos-init/src/time_sync.c` / `src/thermal.c` (post-resume time contract),
`playos-spec/src/sprints/Sprint-47.md` (clock contract and parked suspend check),
`playos-refdistro/br2-external/board/ally/linux.config`,
`playos-memorymap/STATUS.md` §Parked and `08-gotchas.md` suspend entries.

### State of the world (condensed — still authoritative)

- **Ally kernel has suspend compiled out:** `br2-external/board/ally/linux.config` has
  `# CONFIG_PM is not set` / `# CONFIG_SUSPEND is not set`, `CONFIG_RTC_CLASS` is not set,
  and `CONFIG_AMD_PMC` is absent. All kernels are monolithic (`# CONFIG_MODULES is not set`),
  so `CONFIG_AMD_PMC=y` (not `m`).
- **PlayOS already tries to suspend:** `playos_suspend()` in `playos-init/src/shutdown.c:132`
  sends `SUSPEND` to the running game, opens `/sys/power/state` for write and writes `mem`;
  if the file is absent it logs `suspend unavailable (/sys/power/state)`. The comment/log
  says "S3 suspend", but the Ally is a Modern Standby / s2idle/S0i3 platform; do not force
  S3.
- **Kernel requirements (7.4):**
  - `CONFIG_SUSPEND=y` (kernel/power/Kconfig: `PM_SLEEP` is `def_bool y` when `SUSPEND`;
    `PM_SLEEP` selects `PM`; `ACPI_SLEEP` defaults y when `SUSPEND` and
    `ACPI_SYSTEM_POWER_STATES_SUPPORT`; `SUSPEND_FREEZER` defaults y). Verify in scratch
    `olddefconfig` and add explicit `CONFIG_PM=y` if it is not auto-selected.
  - `CONFIG_AMD_PMC=y` (drivers/platform/x86/amd/pmc/Kconfig) depends on `ACPI && PCI &&
    RTC_CLASS && AMD_NODE` and `SUSPEND`; `AMD_NODE=y` is already set; **`CONFIG_RTC_CLASS=y`
    must be added**.
  - Keep `HIBERNATION` off. Do not add `CONFIG_PM_DEBUG`/`PM_SLEEP_DEBUG` to production.
- **Sprint 47 kept `RTC_CLASS` off** deliberately (no `/dev/rtc0`; PlayOS uses the kernel
  persistent clock + `/data/system/clock` floor + SNTP per ADR-0017). Enabling `RTC_CLASS`
  for AMD PMC may create `/dev/rtc0`; PlayOS must continue to use the existing floor/clock
  contract and verify after resume. Do not introduce a new time source.
- **ASUS MCU path (7.4, needs S96):** `hid-asus.c:940-966` checks Ally MCU FW (>=319 Ally 1,
  >=313 Ally X), then calls `set_ally_mcu_hack(ASUS_WMI_ALLY_MCU_HACK_DISABLED)` and
  `set_ally_mcu_powersave(true)`. `asus-wmi.c:5160` enables the Ally MCU USB0 hub hack
  (`_SB.PCI0.SBRG.EC0.CSEE`) only when needed; those symbols are stubs unless
  `CONFIG_ASUS_WMI=y`. If the Ally MCU firmware is older than the minimum, the kernel warns
  and keeps the hack; record the version.
- **Thermals/time:** `playos_thermal_tick()` keeps running; time resume verification is
  `playos_time_after_resume(s)` in `shutdown.c` after `fclose` (S47 hook). No new userspace
  sleep helpers are needed.
- QEMU/emulator/Intel kernel configs are separate and must stay unchanged; QEMU cannot be
  used as proof of Ally S0i3 (it has no matching ACPI/PMC path).

### Gotchas that will cost hours

- **S0i3 is not S3.** Do not write `"disk"` or force S3; write `"mem"` and confirm
  `/sys/power/mem_sleep` shows `[s2idle]` (or record the actual default). If `mem_sleep`
  exposes only `shallow`, investigate before changing.
- **A missing wake source hangs the device until a hard power cycle.** Test on a dev image
  with rollback available; do not flash flash production first; keep a power cycle in the
  plan. The Ally power button must register as a wake source.
- **`CONFIG_RTC_CLASS` can change RTC device exposure.** Keep ADR-0017: PlayOS never reads
  `/dev/rtc0` directly; verify `playos time status`/floor behaviour after resume and that
  the boot clock check still works.
- **Do not enable `CONFIG_AMD_PMC` without `RTC_CLASS`/`SUSPEND`** — it will be silently
  dropped in `.config`; verify the final `.config` symbols after `make ally-build`.
- **`olddefconfig` output is not committed;** edit only `board/ally/linux.config` and audit in
  a scratch copy.
- **Game lifecycle:** `playos_suspend()` sends `SUSPEND` before entering sleep and `RESUME`
  after return; a game that ignores the lifecycle byte may be SIGSTOPped by supervisor policy.
  Verify a running sample game wakes and is controllable, not just the shell.
- **Suspend is blocking inside PID 1** (S47 notes): never add a second sleep loop there; the
  process must return from the write and continue supervising.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 97 — ROG Ally Suspend/S0i3 and MCU Wake.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-97.md, then
playos-refdistro/br2-external/board/ally/linux.config,
playos-refdistro/output/ally/build/linux-7.4/drivers/platform/x86/amd/pmc/* and
asus-wmi.c/hid-asus.c (the Ally MCU paths from S96), playos-init/src/shutdown.c
(playos_suspend), playos-spec/src/sprints/Sprint-47.md and playos-memorymap/STATUS.md.

WORK ISOLATED: implement kernel config + init suspend/log/clock handling in
playos-refdistro and playos-init; playos-spec and playos-memorymap are read-only except
coordinator close-out S97-T4. Requires Sprint 96's ASUS_WMI/Ally MCU enablement — do not
duplicate or re-implement S96's ASUS WMI config.

DELIVERABLE: Ally kernel enables CONFIG_SUSPEND/PM/ACPI_SLEEP/RTC_CLASS/AMD_PMC=y (with
olddefconfig audit, other targets unchanged); Ally Sleep from Settings and in-game overlay
enters s2idle/S0i3, wakes via power button, game resumes, clock/floor remain correct and
dmesg shows PMC S0i3 resume with no hang/panic; QEMU boot/pivot unchanged; evidence and
parked human checks recorded.
```

---

## Decisions locked

1. **Use s2idle/S0i3 only:** enable `CONFIG_SUSPEND=y` (and resulting `PM`, `PM_SLEEP`,
   `ACPI_SLEEP`, `SUSPEND_FREEZER`), `CONFIG_RTC_CLASS=y`, `CONFIG_AMD_PMC=y`; keep
   `HIBERNATION` off and do not enable S3 fallbacks. All `=y` (monolithic kernel).
2. **ASUS WMI/MCU comes from S96:** do not duplicate the ASUS config; verify 7.4
   `hid-asus` MCU version handling runs (`set_ally_mcu_hack(DISABLED)` /
   `set_ally_mcu_powersave(true)` for FW >=319/313; otherwise the hack stays and is
   logged).
3. **Init remains the suspend owner:** `playos_suspend()` writes `"mem"` to
   `/sys/power/state`; add/keep explicit error logging (no state file, write failure) and
   correct the misleading "S3" wording to describe suspend/s2idle. Never add a second sleep
   loop or a userspace daemon.
4. **Time contract unchanged (ADR-0017):** `RTC_CLASS` is only an AMD PMC dependency; the
   kernel persistent clock + `/data/system/clock` floor + SNTP remain the time sources.
   `playos_time_after_resume()` verifies/repairs after wake; do not read `/dev/rtc0` in
   PlayOS.
5. **Validation is on-device; QEMU only proves no regression:** record `/sys/power/state`,
   `/sys/power/mem_sleep`, dmesg PMC/S0i3 lines, game lifecycle and clock status for at
   least three sleep/wake cycles; each cycle must wake via the power button.
6. **Rollback safety:** test on a dev image/slot that can roll back without USB; if a
   sleep attempt hangs, capture what is possible and restore the previous slot; never flash
   production first.

---

## Design

### Kernel config (`board/ally/linux.config`)

After S96's ASUS block (coordinate the merge order with S96):

```kconfig
# Suspend / S0i3 (Sprint 97)
CONFIG_PM=y
CONFIG_SUSPEND=y
CONFIG_RTC_CLASS=y
CONFIG_AMD_PMC=y
```

Verify `olddefconfig` adds `PM_SLEEP`, `SUSPEND_FREEZER`, `ACPI_SLEEP` and keeps
`CONFIG_AMD_PMC=y` in the final `.config`; check `CONFIG_RTC_CLASS` does not cause
unexpected RTC probe errors or change the boot clock floor path. Leave `HIBERNATION` off and
leave QEMU/emulator/Intel configs untouched.

### Init suspend path (`playos-init/src/shutdown.c`)

- Keep the lifecycle flow: send `SUSPEND` to the game, write `"mem"` to `/sys/power/state`,
  then `playos_time_after_resume()` and send `RESUME`.
- Fix the log messages to say suspend/s2idle rather than S3; include the actual
  `/sys/power/mem_sleep` state and the write result.
- If `/sys/power/state` is absent or the write fails, log the reason and still send
  `RESUME` (never leave the game stuck).
- Ensure no new blocking loop inside PID 1; a partial write is an error; restore signal/state
  handling if interrupted (behaviour as S47).

### Verification and docs

- Confirm the Ally kernel log shows AMD PMC probe and `Suspend/S0i3` activity; on the Ally
  `cat /sys/power/mem_sleep`, `cat /sys/power/state`; `dmesg | grep -iE 'pmc|s0i3|suspend|resume'`.
- Verify `hid-asus` MCU dmesg (from S96) and `mcu_powersave`/`use_ally_mcu_hack` logs.
- Test: (a) Settings → Power → Sleep from the shell; (b) in-game overlay Sleep while a
  sample game runs (SUSPEND/RESUME lifecycle, game resumes and stays controllable);
  (c) power-button wake; (d) clock status/`/run/playos/time/status` after resume and a clean
  reboot; (e) at least 3 cycles.
- Close S47's parked "suspend wake test" only if the above is green; note remaining human
  checks in the memory map §Parked.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Enable `PM`/`SUSPEND`/`RTC_CLASS`/`AMD_PMC` in Ally kernel config; audit olddefconfig; rebuild Ally dev/prod rootfs |
| `playos-init` | Correct suspend logging/error handling and verify post-resume clock path; no new sleep loop |
| `playos-spec` | Close-out Result; update S47 parked/notes if resolved; document suspend contract |
| `playos-memorymap` | Close-out STATUS evidence, S47 park note and pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S97-T1 | Add `CONFIG_PM`, `CONFIG_SUSPEND`, `CONFIG_RTC_CLASS`, `CONFIG_AMD_PMC` to Ally kernel config (after S96 ASUS block); audit scratch `olddefconfig`; verify QEMU/emulator/Intel unchanged; build Ally dev/prod rootfs | `playos-refdistro` | done (Ally dev built; prod build parked) |
| S97-T2 | Update `playos-init` suspend path/logging/error handling; confirm S47 `playos_time_after_resume` and clock contract; keep game SUSPEND/RESUME flow | `playos-init` | done (including `3e43a6e` health-driven resume recovery) |
| S97-T3 | Hold/verify the S96 ASUS MCU path on the Ally (`hid-asus` MCU version, `set_ally_mcu_hack`/`mcu_powersave`, dmesg); verify `/sys/power/state`/`mem_sleep` shows the s2idle path | `playos-refdistro`, `playos-init`, `playos-spec`, `playos-memorymap` | done (MCU FW <319 hack path recorded) |
| S97-T4 | On-Ally E2E matrix: shell Sleep, overlay/in-game Sleep (game SUSPEND/RESUME), power-button wake, 3 cycles, clock status, dmesg PMC/S0i3, no hang/panic; QEMU boot/pivot regression; capture evidence | `playos-refdistro`, `playos-spec`, `playos-memorymap` | done (0.3.35 + 0.3.37 cycles; QEMU pivot parked) |
| S97-T5 | Close-out: Result write-up, S47 parked-check update, docs, spec/refdistro/memorymap pins and roadmap/STATUS update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Ally kernel `.config` contains `CONFIG_PM=y`, `CONFIG_SUSPEND=y`, `CONFIG_PM_SLEEP=y`,
   `CONFIG_ACPI_SLEEP=y`, `CONFIG_RTC_CLASS=y`, `CONFIG_AMD_PMC=y`; a scratch `olddefconfig`
   audit shows no unintended changes; QEMU/emulator/Intel configs remain byte-unchanged.
2. Ally dev and production images build on 7.4 and boot as before (display, audio, Wi-Fi,
   input, sandbox unaffected); `make ally-build` / `make ally-production-build` pass.
3. On the Ally, `/sys/power/state` includes `mem` and `/sys/power/mem_sleep` selects
   `[s2idle]` (or the exact supported state is recorded); Settings → Power → Sleep enters
   suspend and the power button wakes the device.
4. At least three sleep/wake cycles succeed with no hang/panic: a running sample game
   receives SUSPEND/RESUME and remains controllable; the shell returns to the same state;
   dmesg shows PMC S0i3 suspend/resume; `/run/playos/time/status` and the clock floor show
   a plausible time after wake.
5. `hid-asus`/ASUS MCU suspend handling is active (MCU version logged; no stub; old-FW path
   recorded if applicable); QEMU boot/pivot checks and host ctests pass; Result records
   logs, dmesg excerpts, screenshots/commands and any parked human checks (e.g. suspend
   power draw).

---

## Test Strategy

- **Host (`ctest`):** existing init/time/thermal tests and any new pure suspend/log helper
  tests; no new warnings.
- **QEMU:** `qemu-boot-check.sh` and `qemu-pivot-check.sh` after the kernel config change
  (QEMU config itself unchanged; no S0i3 claimed).
- **On device (ROG Ally):** full matrix above on a dev image (shell Sleep, in-game overlay
  Sleep with a sample game, power-button wake, 3 cycles, clock status, dmesg, mem_sleep);
  then build production image and verify it boots. Capture serial logs if a sleep attempt
  fails; restore the prior slot.
- **Not claimed:** exact standby power draw/seconds-to-suspend; record as parked human
  check if not measured.

---

## Risks

| Risk | Mitigation |
|---|---|
| Sleep hangs with no wake (black/frozen device) | Test on dev image with rollback; power cycle plan; start with shell Sleep before in-game; keep slot A/B; record serial/dmesg when possible |
| `CONFIG_AMD_PMC` silently not built (missing RTC_CLASS/AMD_NODE/SUSPEND) | Audit final `.config` after build; `olddefconfig` scratch delta; add explicit symbols |
| `RTC_CLASS` changes time/clock behaviour | Keep ADR-0017 floor + post-resume verification; test clock/reboot; no `/dev/rtc0` use in PlayOS |
| Old Ally MCU firmware keeps the hack path; `set_ally_mcu_powersave` not active | Check MCU version in dmesg; S96's ASUS_WMI must be built; record warning and test the hack behaviour |
| Game not resumed / lifecycle broken after wake | Test `SUSPEND`→`RESUME` with sample game; keep `playos_suspend` return path sending RESUME even on errors |
| Kernel config conflict with S96/S98/S99/S100 edits | Rebase on lane order; only add this sprint's symbols; re-run `olddefconfig` audit at each lane step |
| QEMU/other targets regress | Only `board/ally/linux.config` changes; run QEMU boot/pivot; host ctests unchanged |

---

## Result

**Closed:** 2026-12-26.

- **Kernel (`playos-refdistro`)**: `br2-external/board/ally/linux.config` adds
  `CONFIG_PM=y`, `CONFIG_SUSPEND=y`, `CONFIG_RTC_CLASS=y`, `CONFIG_RTC_DRV_CMOS=y`,
  `CONFIG_AMD_PMC=y`; RTC_HCTOSYS/SYSTOHC stay off so ADR-0017 (kernel persistent clock +
  `/data/system/clock` floor + SNTP) remains the time contract; HIBERNATION and modules
  stay off. Scratch `olddefconfig` audit confirms `CONFIG_PM_SLEEP=y`,
  `CONFIG_SUSPEND_FREEZER=y`, `CONFIG_ACPI_SLEEP=y`, `CONFIG_AMD_PMC=y`,
  `CONFIG_RTC_DRV_CMOS=y`; QEMU/emulator/Intel configs unchanged.
- **Init (`playos-init` `74d9ea5`, `3e43a6e`)**: `playos_suspend()` writes `mem` with an
  unbuffered `write()`, logs the actual `/sys/power/mem_sleep` state and open/write errors
  (no misleading S3 wording), still sends `RESUME` on failure, and runs the S47 clock
  post-resume check. Post-resume network recovery is health-driven:
  `playos_supervisor_network_resume` clears the stale IPv4 address and terminates only
  dhcpcd (wpa_supplicant and playos-net keep running), while the 1 Hz
  `playos_supervisor_network_tick` waits for the station's carrier, starts a fresh dhcpcd,
  verifies IPv4 + default route through the new `net_health` module, and retries dhcpcd
  up to 5 times (12 s stall threshold); if the carrier never returns it restarts
  wpa_supplicant (max 2). The earlier one-shot full-stack restart (`a2420c9`) was replaced
  after the 0.3.36 wake log showed it racing the link: dhcpcd came back ~40 s before
  wpa_supplicant associated and never leased, while a fresh dhcpcd after carrier returned
  recovers in ~10 s. New `suspend_util` and `net_health` helpers + host tests: init CTest
  **16/16**.
- **Shell audio across resume (`playos-shell` `f469c26`)**: `shell_audio_resume_check()`
  compares `CLOCK_BOOTTIME` with `CLOCK_MONOTONIC`; a >1 s jump means the system suspended,
  so the shell tears down and reopens its ALSA device and rebuilds the UI tones. Wake logs
  on 0.3.36/0.3.37 show `system resumed after ... suspend - reinitializing audio` followed
  by `audio device ready — UI sounds enabled` on every resume.
- **Input re-open after resume (`playos-shell` `562e47d`, `playos-platform-api` `4d14d43`)**:
  s2idle resets the internal USB X-Box controller and udev recreates `/dev/input/event6`;
  the shell and libplayos held the old deleted fd (ENODEV), so virtual devd input worked
  while the physical controller was dead. Both now detect `ENODEV`/dead device, close it
  and re-open the new event node (shell inotify/retry, libplayos release+`open_controller`).
  Verified on the Ally: shell log `gamepad appeared (inotify) fd=42` with fd pointing to
  the live `event6`; physical controls confirmed working by the owner.
- **On-device evidence (Ally, local dev image built from the pins above, slot B)**:
  - `/proc/config.gz` unavailable; kernel boot/build logs and `.config` confirm the symbols;
    `/sys/power/state` = `freeze mem`, `/sys/power/mem_sleep` = `[s2idle]`,
    `/sys/bus/platform/drivers/amd_pmc/AMDI0009:00` bound (`DRIVER=amd_pmc`), `rtc0`
    registered with alarm/wake support. ASUS MCU firmware is below the kernel threshold
    (`MCU firmware version must be 319 or greater`), so the kernel's Ally MCU hack remains
    active (recorded).
  - **0.3.35 image** verified initial auto-recovery across four suspend/resume cycles:
    1) shell idle (helper IPC); 2) **in-game overlay Sleep** with
    `com.playos.sample-bunnymark` running — game log `lifecycle: suspend` → `resume` →
    `foreground`, game remained running at ~114 fps; 3) **System → Sleep** from the shell
    (controller-driven) — shell returned to the same System screen with Sleep focused;
    4) System → Sleep woken by the **physical power button** (65 s, before the 120 s RTC
    safety alarm), shell input verified afterwards (focus moved Sleep → Power Off). Each
    cycle restored IPv4 `192.168.0.115/24` + default route and
    `/run/playos/time/status` `{"synced":true,"source":"ntp"}` with no hang/panic.
  - **0.3.36 wake diagnosis and fix**: on the 0.3.36 image the full-stack restart launched
    dhcpcd at resume+0.2 s; wpa_supplicant only associated at resume+~40 s, so no lease or
    default route appeared until a manual Wi-Fi reconnect (kernel showed association
    remained up). 0.3.37 (`playos-init` `3e43a6e`) replaced that with carrier-gated DHCP.
    Five consecutive s2idle wakes on 0.3.37 — three ~22 s wakes, one 72 s wake, and one
    in-game wake with `bunnymark` running — each logged
    `post-resume: carrier up - starting dhcpcd (attempt 1)` and
    `post-resume: network recovered in 10.0–12.1s (dhcpcd attempts=1)`; SSH was reachable
    after wake every time with **no manual Wi-Fi reconnect**, `bunnymark` logged
    `lifecycle: suspend` → `resume` and stayed alive, and the shell logged audio
    reinitialization on every wake. Gateway ping after the long wake passed. Subsequent
    manual user-input checks are not part of this automated run.
- **Regression**: QEMU boot check passed on the unchanged QEMU config/kernel (init PID 1);
  `qemu-pivot-check.sh` failed in the synthetic-disk step (`FAT-fs: bogus number of reserved
  sectors`) before S97 validation, parked for a fresh QEMU build.
- **Parked**: Ally production image rebuild (`make ally-production-build`), fresh QEMU
  pivot/rollback rerun, exact standby power draw/seconds-to-suspend, human audio/fan checks
  (audible beep after resume still warrants a listener check), and a future Armoury-button
  3 s chord reboot rescue (requested by owner; separate follow-up).

