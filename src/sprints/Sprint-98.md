# Sprint 98 — ROG Ally Battery Care, TDP and Display Controls

**Goal:** Use the Linux 7.4 ASUS Armoury / ASUS WMI attributes enabled by Sprint 96 to give
the Ally user-facing firmware controls that matter on a handheld: battery charge limit,
selectable PPT/TDP presets, and panel overdrive.

**Primary outcome:** on the Ally, Settings → Power exposes Battery charge limit (60 / 80 /
100%) and TDP preset (Auto / Low / Balanced / Performance), and Settings → Display exposes
Panel overdrive when the firmware attribute exists. Each change is validated against the
kernel's `min`/`default`/`max`, applied by init through sysfs, persisted across reboot, and
rows are hidden on hardware that does not expose the attribute; QEMU/Intel/emulator stay
unchanged.

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

**Sequencing:** Third sprint of the ROG Ally 7.4 hardware lane (S96–S100); depends on
[Sprint 96](Sprint-96.md) (ASUS WMI/Armoury attributes present on the Ally) and on
[Sprint 89](Sprint-89.md) for the `playos_device_*` capability API (`power.battery_limit`,
`power.tdp`, `display.panel_overdrive` gates). Independent of [Sprint 97](Sprint-97.md)
except shared `board/ally/linux.config` edits. Touches `playos-init` (new control messages
+ boot apply), `playos-runtime` (trusted wrappers), `playos-shell` (Settings rows +
persistence), `playos-spec`, `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-runtime playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-refdistro/output/ally/build/linux-7.4/drivers/platform/x86/asus-armoury.c` and
`asus-armoury.h` (attribute names and `ppt_*` limits),
`playos-refdistro/output/ally/build/linux-7.4/Documentation/ABI/testing/sysfs-platform-asus-wmi`,
`playos-refdistro/output/ally/build/linux-7.4/Documentation/ABI/testing/sysfs-class-firmware-attributes`,
`playos-init/ipc/ipc.h` + `src/ipc_handler.c` (SetPerfProfile pattern),
`playos-runtime/include/playos-runtime/trusted_control.h` + `src/trusted_control.c`,
`playos-shell/src/screen_settings.c` (Power/Appearance/Display tabs), `src/settings.c`,
`playos-memorymap/STATUS.md` §Pins and S96/S97 results.

### State of the world (condensed — still authoritative)

- **Attributes come from S96's kernel config.** With `CONFIG_ASUS_WMI`,
  `CONFIG_ASUS_NB_WMI`, `CONFIG_ASUS_ARMOURY` enabled:
  - Battery charge limit: `/sys/class/power_supply/BAT*/charge_control_end_threshold`
    (asus-wmi `charge_control_end_threshold_store`; 0–100, writing resets/validates).
    Confirm the exact battery node name on the Ally (`BAT0` vs `BAT1`).
  - TDP: `/sys/class/firmware-attributes/asus-armoury/attributes/ppt_pl1_spl`,
    `ppt_pl2_sppt`, `ppt_pl3_fppt` with `*_min` / `*_default` / `*_max` companions. The
    7.4 RC71 table is AC PL1 7–30 W / PL2 15–43 W / FPPT 15–53 W; DC defaults 15/20/25 W
    (max 25/30/35 W). Values are selected by current AC/DC power source in the kernel
    (`power_supply_is_system_supplied()`); re-read limits rather than hardcoding.
  - Display: `panel_overdrive` (0/1; under the same Armoury attributes directory; the ABI
    says it reduces LCD ghosting). Also present but out of scope: `panel_hd_mode`,
    `boot_sound`, `screen_auto_brightness`, `mcu_powersave`, `charge_mode`.
  - `mcu_powersave` and `use_ally_mcu_hack` belong to S97 suspend; do not duplicate them.
  - If an attribute is missing/unwritable, the corresponding UI row must be hidden and the
    IPC must return a clear reason; never fake the state.
- **PlayOS IPC pattern:** `SetPerfProfile` is an additive v1 message in
  `playos-init/ipc/ipc.h`; init validates and applies in `ipc_handler.c`; the shell calls a
  `libplayos-trusted` wrapper (`playos_trusted_set_perf_profile`). Games never link
  `libplayos-trusted`, and `/sys` writes are not part of the public game API.
- **System settings pattern:** `settings.c` stores system values (`hdmi_mode`, `time_zone`)
  in `/data/config/settings.json`, and mirrors `hdmi_mode` into the plain one-value file
  `/data/config/hdmi-mode` (atomic write) so trusted components and boot can read it without
  JSON. Use the same plain-file mirror pattern for these hardware controls.
- Shell Settings structure: hub → five areas (Display, Appearance, Audio, Input, Power);
  Power currently shows battery/temps/Performance; Display shows brightness and HDMI. New
  rows must not break cursor bounds, L1/R1 tab cycling or existing host tests.
- No kernel config change is expected in S98 if S96 exposed the attributes; do not add
  unrelated symbols. All kernels are monolithic (`# CONFIG_MODULES is not set`).

### Gotchas that will cost hours

- **Do not hardcode AC vs DC limits.** Read `ppt_*_min`, `ppt_*_default`, `ppt_*_max` at
  apply time; the kernel selects the AC/DC table from the current power source. A preset
  applied on AC can be out of range after unplugging — decide and document the re-apply
  behaviour on AC/DC transitions.
- **`ppt_*` writes can fail on models that require an active fan curve** (`requires_fan_curve`
  in `asus-armoury`); the RC71 entry does not set it, but check the write result and surface
  the kernel error as a toast/reason, never silently accept.
- **Write order and clamping:** validate all three values before writing; if any write fails,
  restore/report the previous state as far as possible. Do not leave PL1/PL2/FPPT at a
  mismatched mix from different presets.
- **`Auto` must not write PPT attributes** — it leaves firmware/platform_profile (S96) in
  control. Only explicit Low/Balanced/Performance presets write `ppt_*`.
- **Do not use public `libplayos` for these** (games must not gain sysfs control): use a new
  trusted IPC message + `libplayos-trusted` wrappers, and keep validation/clamping in init.
- **Battery node name may vary** (`BAT0`/`BAT1`/`BATC`/`BATT`; asus-wmi hooks only those);
  discover the node with the attribute instead of assuming `BAT0`.
- **Persistence:** write the plain one-value files atomically (temp + rename like
  `settings_write_hdmi_mode`) and apply at boot in init; do not rely on the shell having run
  before the limit matters. On reinstall/Fresh boot files may be absent → defaults (100%,
  Auto, overdrive off).
- **Host tests cannot touch real sysfs;** factor validation/mapping helpers to be pure and
  test those; keep `/sys` paths injectable or guarded.
- **Do not add new public ABI symbols:** new IPC types + trusted wrappers are fine; the
  `playos-platform-api` public ABI stays frozen.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 98 — ROG Ally Battery Care, TDP and Display Controls.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-98.md, then the S96/S97
results and the Linux 7.4 asus-armoury/asus-wmi sources/ABI docs under
playos-refdistro/output/ally/build/linux-7.4/, playos-init/ipc/ipc.h + src/ipc_handler.c
(SetPerfProfile), playos-runtime trusted wrappers, playos-shell/src/screen_settings.c and
src/settings.c, and playos-memorymap/STATUS.md.

WORK ISOLATED: implement init IPC + sysfs policy, libplayos-trusted wrappers, shell UI rows
and persistence; playos-spec and playos-memorymap are read-only except coordinator close-out
S98-T6. Do not add kernel symbols (S96/S97 own the config), do not change the public
libplayos ABI, and do not implement Bluetooth (S99) or DRM panic (S100).

DELIVERABLE: Settings → Power has Battery charge limit (60/80/100%) and TDP preset
(Auto/Low/Balanced/Performance); Settings → Display has Panel overdrive when supported;
changes are clamped/validated in init, written through sysfs, mirrored to
/data/config/{battery-limit,tdp-preset,panel-overdrive}, applied at boot, persist across
reboot, hide rows when unsupported, and return clear reasons on failure; host tests and Ally
screenshots/sysfs evidence prove it; QEMU/Intel unchanged.
```

---

## Decisions locked

1. **System-level policy, plain files:** persist `/data/config/battery-limit` (one of
   `60`, `80`, `100`; default `100`), `/data/config/tdp-preset` (`auto`, `low`, `balanced`,
   `performance`; default `auto`), `/data/config/panel-overdrive` (`0`/`1`; default `0`).
   Atomic temp+rename writes like `/data/config/hdmi-mode`; shell writes and sends IPC,
   init reads at boot and applies after `/data` is mounted / thermal init.
2. **Init owns sysfs writes and validation:** add additive v1 IPC type(s)
   `SetHardwarePolicy` (JSON with optional `battery_limit`, `tdp_preset`,
   `panel_overdrive`; reply `accepted`/`reason` like `SetPerfProfile`). Init discovers the
   battery node with `charge_control_end_threshold`; validates range; applies and logs;
   rejects invalid values. No new public `libplayos` symbol.
3. **TDP presets are firmware-preset-relative:** `auto` writes nothing (platform_profile/EPP
   from S96 stay in control); `low` = each `ppt_*_min`, `balanced` = each `ppt_*_default`,
   `performance` = each `ppt_*_max`, all three written together and clamped to the current
   sysfs min/max. Re-apply on AC/DC power-source change (or document it as a parked
   limitation if the source-change hook is not implemented).
4. **Battery limit values:** 60, 80, 100 only (write the integer to
   `charge_control_end_threshold`); the row is hidden if no battery node exposes the file.
   Default 100 = no limiting.
5. **Panel overdrive:** boolean 0/1 written only to `panel_overdrive` if present; row in
   Settings → Display; the visual ghosting improvement is a human check (parked), sysfs
   readback is the automated proof.
6. **UI placement:** Settings → Power gains Battery limit and TDP preset rows; Settings →
   Display gains Panel overdrive. Only supported rows appear; existing cursor bounds, L1/R1
   cycling and host tests stay valid. No changes to the public game API or Landlock allowlist.
7. **Failure behaviour:** unavailable/unsupported attribute → row hidden and IPC returns
   `unsupported`; write error → toast/reason, previous valid value kept in the file; init
   logs `hwpolicy` lines with the result. `Auto` never writes PPT attributes.

---

## Design

### Sysfs contract (probe on the Ally after S96)

| Control | Sysfs | Values |
|---|---|---|
| Battery charge limit | `/sys/class/power_supply/<BAT>/charge_control_end_threshold` | integer 0–100; we expose 60/80/100 |
| TDP PL1 / PL2 / FPPT | `/sys/class/firmware-attributes/asus-armoury/attributes/ppt_pl1_spl`, `ppt_pl2_sppt`, `ppt_pl3_fppt` (+ `_min`, `_default`, `_max`) | integers, watts; depends on AC/DC |
| Panel overdrive | `/sys/class/firmware-attributes/asus-armoury/attributes/panel_overdrive` | 0 or 1 |

`asus-wmi` battery hook (`charge_control_end_threshold`) requires the battery name to be
`BAT0`/`BAT1`/`BATC`/`BATT`; discover it instead of assuming. Armoury attributes are created
by `asus-armoury` (`DRIVER_NAME "asus-armoury"`); if an attribute is absent, hide the row.
The RC71 power table is in `drivers/platform/x86/asus-armoury.h` (AC PL1 7–30 W / PL2 15–43 W
/ FPPT 15–53 W; DC defaults 15/20/25 W, max 25/30/35 W) — use it to note expected ranges but
always read the live `_min`/`_max`.

### IPC and trusted wrappers

- Add `PLAYOS_IPC_TYPE_SET_HARDWARE_POLICY` (and reply, additive v1; keep `"v": 1`) in
  `playos-init/ipc/ipc.h`; implement in `playos-init/src/ipc_handler.c` with a small
  hardware-policy module in init (shared with `thermal.c` or new `hwpolicy.c`) that:
  discovers supported attributes once, validates/clamps values, writes all requested fields
  atomically as far as possible, returns `accepted`/`reason` (`unsupported`, `invalid`,
  `write_failed`), and logs `hwpolicy: ...`.
- Apply persisted files at boot after `/data` mount/thermal init (battery limit, TDP preset,
  panel overdrive; absent files → defaults). The shell sends the same message on each UI
  change; UI reads the plain files at settings load.
- Add `playos_trusted_set_hardware_policy(fd, battery_limit, tdp_preset, panel_overdrive, reply_buf, ...)`
  (or a small struct/JSON helper) to `playos-runtime` header/source; update its tests/mocks
  as needed. No `playos-platform-api` changes.

### Shell UI

- Settings → Power: add rows after the existing Performance row:
  - `Battery limit`: cycles 100 → 80 → 60 (or 60/80/100); hidden when unsupported.
  - `TDP preset`: cycles Auto → Low → Balanced → Performance; hidden when `ppt_*` absent.
  Use existing D-pad Left/Right/A change semantics; update the row count and cursor
  clamping; persist via plain files + IPC; show toast on failure (`reason`).
- Settings → Display: add `Panel overdrive` toggle (On/Off) when the attribute exists;
  persist + IPC.
- Add/extend host tests for value validation, preset → value mapping (using fake limit
  triples), file persistence helpers and Settings row counts/cursor bounds. Screenshots on
  Ally for each new row.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Hardware-policy module: discover/validate/clamp/write sysfs; new additive IPC message; read `/data/config/{battery-limit,tdp-preset,panel-overdrive}` at boot; AC/DC re-apply; tests |
| `playos-runtime` | Add trusted-control wrapper/header for `SetHardwarePolicy`; tests |
| `playos-shell` | Settings → Power (Battery limit, TDP preset) and Display (Panel overdrive) rows, persistence files, IPC calls, host tests/screenshots |
| `playos-refdistro` | Ally probe/evidence runs and image rebuilds (no kernel config changes expected) |
| `playos-spec` | Close-out Result and hardware-control contract notes |
| `playos-memorymap` | Close-out STATUS evidence and pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S98-T1 | Probe Ally sysfs after S96: battery node/path, `ppt_*` attrs and min/default/max (AC + DC), `panel_overdrive`; document the zero-hardware test matrix | `playos-refdistro`, `playos-spec` | not started |
| S98-T2 | Add init hardware-policy module + additive `SetHardwarePolicy` IPC, validation/clamping, persistence-file boot apply, AC/DC re-apply, logging | `playos-init` | not started |
| S98-T3 | Add `libplayos-trusted` wrapper/header + runtime tests for the new control message | `playos-runtime` | not started |
| S98-T4 | Add Settings → Power Battery limit / TDP preset and Display Panel overdrive rows, persistence files, IPC calls, cursor handling | `playos-shell` | not started |
| S98-T5 | Host tests (mapping/validation/persistence/cursor) + Ally E2E: set each control, verify sysfs readback, reboot persistence, unsupported-row hiding on QEMU/no-attr; capture screenshots/logs | `playos-init`, `playos-runtime`, `playos-shell`, `playos-refdistro` | not started |
| S98-T6 | Close-out: Result write-up, docs, spec/refdistro/memorymap pins and roadmap/STATUS update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. On the Ally dev image, Settings → Power shows supported Battery limit and TDP preset
   rows and Settings → Display shows Panel overdrive; on a target without the attributes
   (QEMU/Intel) those rows are hidden and existing settings tests pass.
2. Setting Battery limit to 80 writes `80` to the discovered
   `charge_control_end_threshold`, reads back `80`, and persists across reboot (60/100
   likewise); default absent file = 100.
3. Setting TDP preset Low/Balanced/Performance writes the current `ppt_*_min` /
   `_default` / `_max` triples for PL1/PL2/FPPT, reads them back, and persists across
   reboot; `Auto` writes nothing; invalid/missing attributes return `unsupported`/`invalid`
   with a toast and leave the prior values intact.
4. Panel overdrive toggles `panel_overdrive` 0/1, persists across reboot, and is hidden
   when absent; visual ghosting change is recorded as a parked human check.
5. Host ctests pass (init/runtime/shell, zero new warnings); QEMU boot/pivot unchanged;
   no new public `libplayos` symbols or Landlock allowlist entries; Result records sysfs
   readback, screenshots/logs and parked checks.

---

## Test Strategy

- **Host (`ctest`):** pure validation/mapping tests (preset → values, clamping, battery
  range, file atomic write), IPC mock tests for runtime, shell Settings row/cursor tests;
  existing suites unchanged.
- **QEMU:** boot/pivot check (no ASUS attributes → rows hidden, IPC returns `unsupported`).
- **On device (ROG Ally):** probe sysfs; for each control set via UI, read sysfs, reboot,
  read sysfs/UI again; test AC/DC transition re-apply for TDP; test unsupported attribute
  hiding by building/running on QEMU or temporarily naming a missing attr; capture
  screenshots and init `hwpolicy` log lines; production image build/lint.
- **Not claimed:** thermal/FPS effect of TDP presets, visual ghosting improvement of panel
  overdrive (parked human checks).

---

## Risks

| Risk | Mitigation |
|---|---|
| Ally firmware does not expose some Armoury attributes or writes fail | Probe first; hide unsupported rows; return clear reasons; never fake state; document exact evidence |
| TDP preset values exceed AC/DC limits or change after unplug | Read `_min`/`_default`/`_max` at apply time; clamp; re-apply on power-source change or record limitation |
| Writing PPT/TDP causes thermal throttling or instability | Clamp to firmware range; use safe Low/Balanced/Performance presets; validate on Ally with temperature monitoring; `Auto` is default; rollback image if needed |
| Battery threshold node name differs / write unsupported | Discover battery node with the attribute; hide row if absent; validate 0–100 |
| Init boot-order reads files before `/data` mount | Apply after `/data` is mounted/thermal init; missing files = defaults; log outcome |
| Shell settings cursor/test regressions | Extend host tests and verify row count/cursor bounds; screenshots for each new row |
| New IPC breaks existing clients | Additive v1 message + optional fields; keep reply shape consistent; runtime tests; games cannot connect |
| Conflicting edits in same config/lane files | S98 adds no kernel symbols; rebase on S96/S97; run check-sprints/ctests |

---

## Result

**Closed:** _pending_ — fill at close-out with sysfs before/after/reboot readbacks, screenshots,
init/runtime/shell test output, QEMU unsupported-row evidence and parked human checks.
