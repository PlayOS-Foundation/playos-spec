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

**Status:** ✅ Done (2026-12-26) — implemented and validated on the ROG Ally (incl. AC/DC charger transition); production/QEMU builds parked.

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
cd ~/playos && for d in playos-init playos-runtime playos-shell playos-refdistro playos-spec playos-memorymap playos-reference-devices playos-platform-api; do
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

- **Verified on the Ally (2026-12-26, 0.3.37/S97):** `BAT0/charge_control_end_threshold`
  present (`0644 root`, reads `100`); AC `ppt_pl1_spl 7/30/30`, `ppt_pl2_sppt 15/43/43`,
  `ppt_pl3_fppt 15/53/53` (min/default/max, with `default == max` on AC); DC kernel table
  min `7/15/15`, default `15/20/25`, max `25/30/35`; `panel_overdrive` is **absent** on this
  Ally firmware (no `panel_hd_mode`/`screen_auto_brightness` either); `AC0 online=1`;
  `charge_mode` exists separately. The row for an absent attribute must stay hidden.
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
3. **TDP presets are firmware-preset-relative:** target values are read from the live
   `ppt_*_min` / `ppt_*_default` / `ppt_*_max` on the current power source: `low` = min,
   `balanced` = default, `performance` = max, `auto` = firmware default (same targets as
   `balanced`; this restores defaults when leaving an explicit preset). On AC `default ==
   max`, so Balanced and Performance write identical values (`30/43/53`); on DC they differ
   (`15/20/25` vs `25/30/35`). Skip a write when `current_value` already equals the target
   (so boot with no/`auto` file writes nothing). Write PL1/PL2/FPPT together; on any failure
   restore the previously read triple and return `write_failed`. Re-apply the persisted
   non-`auto` preset from the 1 Hz init tick when the AC/DC source changes
   (`/sys/class/power_supply` Mains `online`), logging the transition. Refuse the
   `performance` preset while thermal state is HOT/CRITICAL (`thermal_denied`), mirroring
   `SetPerfProfile`.
4. **Battery limit values:** 60, 80, 100 only (write the integer to
   `charge_control_end_threshold`); the row is hidden if no battery node exposes the file.
   Default 100 = no limiting; skip writes already matching the current value.
5. **Panel overdrive:** boolean 0/1 written only to `panel_overdrive` if present; row in
   Settings → Display, gated by `playos_device_has_capability("display.panel_overdrive")`.
   On this Ally firmware the attribute is absent, so the row is verified hidden; the
   toggle/persistence path is verified with a fake sysfs fixture (host) and will appear on
   firmware that exposes the attribute. The visual ghosting improvement is blocked on this
   firmware rather than a pending human check.
6. **UI placement and capability gating:** the existing row is labelled **Performance
   profile** (S96 platform_profile/EPP); Settings → Performance & Power gains **Battery
   limit** and **TDP preset** rows; Settings → Display gains **Panel overdrive**. Rows appear
   only when `playos_device_has_capability()` is true for `power.battery_limit`, `power.tdp`,
   `display.panel_overdrive`. This requires declaring those capabilities in
   `playos-reference-devices/rog-ally/device-profile.toml` (supported) while runtime probes
   keep absent attributes hidden. Add a dedicated Performance & Power row cursor and make
   the Display cursor/row count dynamic; existing L1/R1 cycling and host tests stay valid.
7. **Failure behaviour:** unavailable/unsupported attribute → row hidden and IPC returns
   `unsupported`; invalid input → `invalid`; write error → `write_failed` and init restores
   prior values; shell persists the plain file **only after** an `accepted` reply, reverts
   its in-memory value and shows a toast/reason on failure; init logs `hwpolicy` lines with
   the result. Malformed/absent plain files fall back to defaults and are logged.
8. **Interaction with S96:** `SetPerfProfile` controls `platform_profile` + EPP only;
   hardware policy controls battery limit, PPT tunables and panel overdrive only. Explicit
   TDP presets do not change platform_profile/EPP; `auto` restores firmware-default PPT
   values when leaving an explicit preset. `SetHardwarePolicy` carries exactly one field per
   message: `battery_limit` (number 60/80/100), `tdp_preset` (string
   `auto|low|balanced|performance`) or `panel_overdrive` (number 0/1); reply is
   `{"v":1,"type":"SetHardwarePolicy","accepted":true}` or `accepted:false` with `reason`
   in `unsupported|invalid|write_failed|thermal_denied`.

---

## Design

### Sysfs contract (probe on the Ally after S96)

| Control | Sysfs | Values |
|---|---|---|
| Battery charge limit | `/sys/class/power_supply/<BAT>/charge_control_end_threshold` | integer 0–100; we expose 60/80/100 |
| TDP PL1 / PL2 / FPPT | `/sys/class/firmware-attributes/asus-armoury/attributes/ppt_pl1_spl`, `ppt_pl2_sppt`, `ppt_pl3_fppt` (+ `_min`, `_default`, `_max`) | integers, watts; depends on AC/DC |
| Panel overdrive | `/sys/class/firmware-attributes/asus-armoury/attributes/panel_overdrive/current_value` | 0 or 1 (absent on current Ally firmware) |

`asus-wmi` battery hook (`charge_control_end_threshold`) requires the battery name to be
`BAT0`/`BAT1`/`BATC`/`BATT`; discover it instead of assuming. Armoury attributes are created
by `asus-armoury` (`DRIVER_NAME "asus-armoury"`); if an attribute is absent, hide the row.
The RC71 power table is in `drivers/platform/x86/asus-armoury.h` (AC PL1 7–30 W / PL2 15–43 W
/ FPPT 15–53 W; DC defaults 15/20/25 W, max 25/30/35 W) — use it to note expected ranges but
always read the live `_min`/`_max`; the RC71 AC table has no explicit `_def`, so the kernel's `_default_value` is the max (30/43/53) while DC defaults are 15/20/25.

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
- Add `playos_trusted_set_hardware_policy(fd, field, value, reason, reason_sz)` to
  `playos-runtime` header/source: it sends exactly one field (`battery_limit`/`panel_overdrive`
  as JSON numbers, `tdp_preset` as a JSON string) and returns 0 on `accepted` or -1 with the
  reply's `reason` copied out. Update runtime tests/mocks. No public `playos-platform-api`
  ABI change; an internal probe refinement is allowed (see T1).

### Shell UI

- Settings → Performance & Power: add a dedicated row cursor (`settings_perf_cursor`, 0..N-1)
  with rows: existing **Performance profile** (S96), **Battery limit** (cycles 100 → 80 → 60;
  shown when `power.battery_limit`), **TDP preset** (Auto → Low → Balanced → Performance;
  shown when `power.tdp`). Up at row 0 exits to the topbar; Down clamps to the last visible
  row; Left/Right/A adjust only the focused row. On change call
  `playos_trusted_set_hardware_policy`, persist the plain file only on `accepted`, and show a
  toast/reason on failure while reverting the in-memory value.
- Settings → Display: add **Panel overdrive** (On/Off) when
  `display.panel_overdrive` is supported; raise the Display cursor bound dynamically (HDMI
  row stays at 1; overdrive row at 2) and draw it only when supported.
- Add/extend host tests for value validation, preset → value mapping (fake limit triples,
  restore-on-failure), file persistence helpers, capability-gated row counts and cursor
  bounds. On-Ally screenshots for Power tab rows; Display tab evidence showing overdrive
  hidden on this firmware.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Hardware-policy module: discover/validate/clamp/write sysfs; new additive IPC message; read `/data/config/{battery-limit,tdp-preset,panel-overdrive}` at boot; AC/DC re-apply; tests |
| `playos-runtime` | Add trusted-control wrapper/header for `SetHardwarePolicy`; tests |
| `playos-shell` | Settings → Performance & Power (Battery limit, TDP preset) and Display (Panel overdrive) rows, dynamic cursors, persistence files, IPC calls, host tests/screenshots |
| `playos-reference-devices` | Declare `power.battery_limit`, `power.tdp`, `display.panel_overdrive` in the rog-ally profile; note panel overdrive is firmware-dependent |
| `playos-platform-api` | Internal capability-probe refinement: discover the battery node (not hardcoded `BAT0`) and require all three PPT attributes for `power.tdp`; no public ABI change |
| `playos-refdistro` | Ally probe/evidence runs, reference-devices pin bump, image rebuilds (no kernel config changes expected) |
| `playos-spec` | Close-out Result and hardware-control contract notes |
| `playos-memorymap` | Close-out STATUS evidence and pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S98-T1 | Record Ally probe (done: BAT0 100, AC PPT triples, DC table, `panel_overdrive` absent); declare the three capabilities in the rog-ally device profile; refine internal probes (battery discovery, all 3 PPT attrs) | `playos-reference-devices`, `playos-platform-api`, `playos-spec` | done |
| S98-T2 | Add init hardware-policy module + additive `SetHardwarePolicy` IPC (one field per message), validation/clamping, restore-on-failure, boot apply, AC/DC tick re-apply, thermal guard, logging, host tests | `playos-init` | done |
| S98-T3 | Add `libplayos-trusted` wrapper/header + runtime tests for the new control message | `playos-runtime` | done |
| S98-T4 | Add Settings → Performance & Power Battery limit / TDP preset and Display Panel overdrive rows with capability gating, dynamic cursors, persistence files, IPC calls | `playos-shell` | done |
| S98-T5 | Host tests (mapping/validation/persistence/cursor/probe) + Ally E2E: set controls, sysfs readback, reboot persistence, AC/DC re-apply (owner-assisted unplug), panel hidden on this firmware, QEMU/no-attr hiding; capture logs/screenshots | `playos-init`, `playos-runtime`, `playos-shell`, `playos-platform-api`, `playos-refdistro` | done (Ally UI/IPC/boot-persist + AC/DC charger transition; QEMU build parked) |
| S98-T6 | Close-out: Result write-up, `runtime-ipc.md` contract, docs, spec/refdistro/memorymap pins and roadmap/STATUS update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. On the Ally dev image, Settings → Performance & Power shows Battery limit and TDP preset
   rows; Panel overdrive is hidden on the current firmware because the attribute is absent
   (capability declared true, runtime probe false). With a capability/profile fixture where
   the attribute exists the Display row appears. On QEMU/Intel (no attributes) all new rows
   are hidden and existing settings tests pass.
2. Setting Battery limit to 80 writes `80` to the discovered
   `charge_control_end_threshold`, reads back `80`, and persists across reboot (60/100
   likewise); default absent file = 100; a write error leaves the file/value unchanged.
3. Setting TDP preset Low/Balanced/Performance writes the current `ppt_*_min` /
   `_default` / `_max` triples for PL1/PL2/FPPT, reads them back, and persists across
   reboot; Auto restores `_default` triples when leaving an explicit preset and writes
   nothing when values already match; on AC Balanced and Performance are both `30/43/53`;
   `performance` returns `thermal_denied` while HOT; invalid/missing attributes return
   `unsupported`/`invalid` with a toast and leave prior values intact; AC/DC transition
   re-applies the persisted non-auto preset (owner-assisted unplug check).
4. Panel overdrive toggle/persistence is verified with a fake sysfs fixture (hidden on this
   Ally firmware); visual ghosting improvement is blocked on this firmware.
5. Host ctests pass (init/runtime/shell, zero new warnings); QEMU boot/pivot unchanged;
   no new public `libplayos` symbols or Landlock allowlist entries; `runtime-ipc.md`
   documents `SetHardwarePolicy`; Result records sysfs readback, screenshots/logs and
   parked checks.

---

## Test Strategy

- **Host (`ctest`):** pure validation/mapping tests (preset → values, clamping, battery
  range, file atomic write), IPC mock tests for runtime, shell Settings row/cursor tests;
  existing suites unchanged.
- **QEMU:** boot/pivot check (no ASUS attributes → rows hidden, IPC returns `unsupported`).
- **On device (ROG Ally):** probe sysfs (recorded); set Battery limit and TDP presets via
  IPC/UI, read sysfs, reboot and read again; verify Auto restores defaults and thermal guard;
  AC/DC transition re-apply with an owner-assisted charger unplug/replug; verify Panel
  overdrive hidden on this firmware; capture screenshots and init `hwpolicy` log lines;
  production image build/lint.
- **Not claimed / blocked:** thermal/FPS effect of TDP presets (human check), visual ghosting
  improvement of panel overdrive (attribute absent on this firmware).

---

## Risks

| Risk | Mitigation |
|---|---|
| Ally firmware does not expose some Armoury attributes (confirmed: `panel_overdrive`) or writes fail | Probe first; hide unsupported rows via capability gate; return clear reasons; never fake state; test write path with fake sysfs fixture; document exact evidence |
| TDP preset values exceed AC/DC limits or change after unplug | Read `_min`/`_default`/`_max` at apply time; clamp; re-apply on power-source change or record limitation |
| Writing PPT/TDP causes thermal throttling or instability | Clamp to firmware range; use safe Low/Balanced/Performance presets; validate on Ally with temperature monitoring; `Auto` is default; rollback image if needed |
| Battery threshold node name differs / write unsupported | Discover battery node with the attribute; hide row if absent; validate 0–100 |
| Init boot-order reads files before `/data` mount | Apply after `/data` is mounted/thermal init; missing/malformed files = defaults; log outcome |
| Capability rows never appear because profile lacks capability | Declare `power.battery_limit`, `power.tdp`, `display.panel_overdrive` in rog-ally profile (T1) and verify effective capability = declared AND probed |
| Auto/preset leaves stale PPT values | Define auto as `_default` targets with skip-if-equal; restore previous triple on write failure; test transitions |
| Shell settings cursor/test regressions | Extend host tests and verify row count/cursor bounds; screenshots for each new row |
| New IPC breaks existing clients | Additive v1 message + optional fields; keep reply shape consistent; runtime tests; games cannot connect |
| Conflicting edits in same config/lane files | S98 adds no kernel symbols; rebase on S96/S97; run check-sprints/ctests |

---

## Result

**Closed:** 2026-12-26.

- **Ally probe (verified on 0.3.37)**: `/sys/class/power_supply/BAT0/charge_control_end_threshold`
  present (`0644 root`, `100`); `AC0` Mains online; AC PPT `ppt_pl1_spl` min/default/max
  `7/30/30`, `ppt_pl2_sppt` `15/43/43`, `ppt_pl3_fppt` `15/53/53`; the kernel DC table is min
  `7/15/15`, default `15/20/25`, max `25/30/35`; `panel_overdrive` is absent from
  `/sys/class/firmware-attributes/asus-armoury/attributes/` on this firmware.
- **Capability declarations + probes (`playos-reference-devices` `7c13810`,
  `playos-platform-api` `5e75150`)**: rog-ally profile declares `power.battery_limit`,
  `power.tdp`, `display.panel_overdrive`; `default_probe` now discovers any battery node
  with `charge_control_end_threshold` and requires all three PPT attrs with
  `current/min/default/max`; panel overdrive checks `current_value`. Platform-api CTest
  **9/9** (new fixture-driven probe tests).
- **Init (`playos-init` `1aa4772`)**: new `hwpolicy` module (pure validation, battery
  discovery, PPT triple map/restore-on-failure, panel overdrive, power-source scan, boot
  apply from `/data/config/{battery-limit,tdp-preset,panel-overdrive}`, 1 Hz AC/DC
  re-apply tick with HOT guard), additive `SetHardwarePolicy` IPC (exactly one field;
  `accepted`/`reason` in `unsupported|invalid|write_failed|thermal_denied`), `hwpolicy`
  boot/tick logs. `Auto` and `Balanced` target firmware `_default`; writes are skipped when
  values already match; `performance` is refused when thermal state is HOT/CRITICAL.
  Init CTest **17/17** including `test_hwpolicy` (validation, AC/DC-limited triples,
  restore-on-write-failure, missing attrs, power source).
- **Runtime (`playos-runtime` `05004cd`)**: `playos_trusted_set_hardware_policy(fd, field,
  value, reason, ...)` wrapper + fake-server test (`hwpolicy-client`); runtime CTest 4/4.
- **Shell (`playos-shell` `cc595a8`)**: Performance & Power tab labelled rows Performance
  profile / Battery limit / TDP preset with dedicated cursor and capability gating;
  Display tab Panel overdrive row (hidden when unsupported) with dynamic cursor bound;
  plain-file persistence written only after `accepted`, failure toast/reason, fallback for
  malformed files; pure helpers tested in `test_settings`; shell CTest **24/24**.
- **Ally evidence (local dev image 0.3.38, active slot a)**: profile ships the three
  capabilities; boot log `hwpolicy: battery-limit=100 applied` + `boot apply done (power
  source=AC)`; screenshots show Performance & Power with Battery limit **100%** and TDP
  preset **Auto**, and Display with only Brightness/HDMI (**Panel overdrive hidden**).
  Virtual-gamepad UI drive: Battery limit right → sysfs `80`, `/data/config/battery-limit`
  `80`, init `SetHardwarePolicy battery_limit=80 accepted`; TDP right → Low with PPT
  `7/15/15`, `/data/config/tdp-preset` `low`; restored via UI to `100`/`auto` with PPT
  `30/43/53`. Direct root IPC: `panel_overdrive=1` → `unsupported`; `battery_limit=55` →
  `invalid`; balanced/performance/auto all accepted on AC (Balanced == Performance
  `30/43/53`). Boot persistence: wrote `battery-limit=80`, `tdp-preset=low`,
  `panel-overdrive=1`, rebooted; boot log applied `80` and `low` (`7/15/15` sysfs) and
  logged `panel-overdrive=1 failed (unsupported)`; files then restored to `100`/`auto` and
  the unsupported overdrive file removed.
- **AC/DC tick re-apply (verified on the Ally, 0.3.38, owner-assisted)**: cold boot on
  battery applied DC Performance at boot (`hwpolicy: tdp-preset=performance applied`,
  `boot apply done (power source=DC)`; sysfs DC `25/30/35`). Plugging a Dell USB-C PD
  charger into the running Ally flipped `AC0/online` to `1` (`BAT0 = Charging`); init logged
  `hwpolicy: power source DC -> AC` → `tdp-preset=performance applied` and sysfs returned to
  AC `30/43/53`. Unplugging logged `power source AC -> DC` → `tdp-preset=performance
  applied` with sysfs back to `25/30/35`. Restored `tdp-preset=auto` (DC firmware default
  `15/20/25`) and battery limit `100`. **Note:** a Nintendo Switch USB-C charger charges the
  battery but the Ally EC does not assert ACPI `AC0/online` (and keeps `BAT0` Discharging),
  so the kernel and PlayOS stay on the DC table — a charger/firmware quirk, not a tick bug;
  use a standard USB-C PD charger.
- **Device restore**: physical X-Box controller rebound (`xpad` bind) and shell reattached
  `event6` via inotify after the virtual pad was destroyed; test helper removed and
  `/data/config` restored to `battery-limit=100`, `tdp-preset=auto`.
- **Parked**: fresh QEMU/Intel image build + boot/pivot (capability probing on absent
  attrs is covered by fake-fixture tests), Ally production image rebuild, thermal/FPS
  effect of TDP presets (human), panel-overdrive ghosting (attribute absent on this
  firmware).

