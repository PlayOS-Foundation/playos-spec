# Device Profiles

> **Status:** v1 (Sprint 86). Normative contract for per-device metadata.
> **Schema:** [`schemas/device-profile-v1.json`](schemas/device-profile-v1.json)
> **Authoring files:** `playos-reference-devices/<device>/device-profile.toml`

## 1. Purpose

A device profile is versioned metadata describing what a PlayOS device is, what
its input nodes and logical actions are, its default display mode and which
capabilities it is expected to support. Profiles are the single porting contract
between hardware notes, image targets and (from Sprint 87) build-time profile
export and (from Sprint 88) the runtime device API.

Profiles are **metadata only in v1**: the reference profiles are authored as TOML
in `playos-reference-devices`. Build-time export/install is Sprint 87; runtime
loading, probe merging and the public device API are Sprint 88; consumer
migration is Sprint 89. Nothing in this v1 contract lets a profile alone enable a
runtime behavior that the probe and implementation do not back.

## 2. Artifact identity and version

Every profile TOML starts with the top-level integer:

```toml
schema_version = 1
```

`schema_version` selects the schema (`device-profile-v1.json`). A build-time or
runtime reader MUST reject any version other than `1` for v1 consumers; a future
version is a new schema and a compatibility decision, not an additive field.

The `[device]` table:

| Field | Type | Rules |
|---|---|---|
| `id` | string | Stable lowercase id: `^[a-z0-9][a-z0-9-]{1,31}$`; unique across profiles |
| `name` | string | Human-readable name, 1–64 characters |
| `targetType` | enum | `runtime-device`, `desktop-vm`, `sdk-emulator` |

`id` is the profile's stable contract key; it is not a marketing name and must
not change once profiles are referenced by images or runtime status.

## 3. Input

`[input]` declares logical action → device-node or evdev/HID alias mappings. Keys
are optional unless marked; values are non-empty tokens matching
`^[A-Za-z0-9][A-Za-z0-9_.:-]{0,63}$` (`none` means explicitly absent).

| Field | Meaning | Required |
|---|---|---|
| `built_in_controls` | Primary controller node: `gamepad0` or `none` | no |
| `home_button` | Vendor Home/Guide button alias (e.g. `asus_armoury`) | no |
| `quick_settings_button` | Quick Settings/Command Center alias | no |
| `volume_up` / `volume_down` | Volume key aliases | no |
| `keyboard` / `mouse` / `touchpad` | Desktop input node aliases | no |
| `touchscreen` | Touch panel alias | no |
| `dpad_up` / `dpad_down` / `dpad_left` / `dpad_right` | D-pad logical aliases (e.g. `BTN_DPAD_UP`) | no |
| `button_a` / `button_b` / `button_x` / `button_y` | Face-button aliases | no |
| `left_stick_x` / `left_stick_y` | Left stick axis aliases | no |
| `right_stick_x` / `right_stick_y` | Right stick axis aliases | no |
| `left_trigger` / `right_trigger` | Trigger axis aliases | no |
| `start` / `select` | Menu/back aliases | no |

Physical aliases are data, not duplicated C constants: consumers map logical
actions (`home_button`, `dpad_up`, `button_a`, …) and read the profile for the
per-device alias. Runtime probing still determines which nodes actually exist
and which can be opened.

## 4. Display defaults

`[display]` is required with:

| Field | Type | Rules |
|---|---|---|
| `default_width` | integer | 320–7680 |
| `default_height` | integer | 240–4320 |
| `refresh_rate` | integer | 24–240 Hz |

These are **defaults only**. EDID/probed display facts win over profile defaults:
the profile is consulted when no usable EDID/mode is available, and the effective
mode is the intersection of profile-supported and probed modes (see §6).

## 5. Capabilities

`[capabilities]` is an object of boolean capability ids. `input.basic` and
`display.info` are required; every other id is optional and defaults to `false`.
Unknown capability ids are rejected at build time (v1 strict).

| Capability id | Meaning |
|---|---|
| `input.basic` | Basic controller/input path expected (always declared true) |
| `input.touch` | Touchscreen input |
| `input.keyboard` | Keyboard input node |
| `input.touchpad` | Touchpad input node |
| `input.mouse` | Mouse/pointer input node |
| `display.info` | Display output/EDID information available |
| `display.brightness` | Backlight/brightness control |
| `display.panel_overdrive` | Panel overdrive control (ROG Ally 7.4 lane) |
| `power.battery` | Battery/power-supply telemetry |
| `power.firmware_profile` | Firmware platform_profile/EPP control (ROG Ally 7.4 lane) |
| `power.suspend_s0i3` | Suspend/S0i3 + MCU wake path (ROG Ally 7.4 lane) |
| `power.battery_limit` | Battery charge limit control (ROG Ally 7.4 lane) |
| `power.tdp` | PPT/TDP power preset control (ROG Ally 7.4 lane) |
| `wireless.bluetooth` | Bluetooth radio/controller support |
| `system.overlay` | System overlay (in-game HUD/OSK) support |
| `input.haptics` | Controller force-feedback rumble (`EV_FF`/`FF_RUMBLE`, Sprint 124) |
| `input.hotplug` | Controller hotplug/identity detection (evdev node present, Sprint 124) |
| `input.gyro` | Gyroscope declared/reserved (no gyro API in S124; probe is always 0) |

The optional ROG Ally 7.4 hardware capabilities are declared by Sprints 96–100 as
they are implemented/probed; S98/S99 consume them through the S88/S89 capability
API. A profile declaring a capability is necessary but not sufficient: the
runtime probe and implementation must also provide it.

## 6. Merge, precedence and fallback (S87–S89 contract)

- **Effective capability** = `profile-supported AND probe-present` (for example,
  `power.battery` is effective only when the profile declares it and the runtime
  finds a battery).
- **Display:** EDID/probed modes win over profile defaults; the profile default is
  used only when probing gives no usable mode. Refresh rate is clamped to a mode
  both the profile and the display accept.
- **Input:** logical action names come from this contract; the per-device alias
  comes from the profile; the runtime probe determines which node/alias exists.
  Missing optional input fields mean the device is not expected to provide that
  input.
- **Failure:** a missing, unreadable, corrupt or schema-invalid profile falls back
  to the built-in generic profile with a warning (never a hard boot/UI failure).
  Unknown keys are rejected at build time; runtime tolerance for future additive
  fields is an S88 decision once the loader exists.

## 7. Compatibility rules

- v1 validation is **strict**: unknown top-level keys, unknown section keys,
  unknown capability ids, duplicate logical ids, invalid enum values, invalid
  types and unsupported `schema_version` values fail validation with a
  file/field-specific error.
- Additive fields require a schema-version decision; they are not silently
  accepted in v1.
- Existing v1 profiles stay compatible: adding `schema_version = 1` and aligning
  optional input/display/capability fields is not a breaking change.

## 8. Porting checklist for a new device

1. Create `<device>/device-profile.toml` with `schema_version = 1`.
2. Fill `[device]` (`id`, `name`, `targetType`), `[input]` logical aliases,
   `[display]` defaults and `[capabilities]` (`input.basic` and `display.info`
   required; declare only what the hardware actually provides).
3. Keep hardware notes and validation evidence in `<device>/README.md`; mark
   profile/runtime wiring status honestly (S87–S89).
4. Run `python3 tools/validate-device-profiles.py` in
   `playos-reference-devices` (CI runs it on every profile and on the invalid
   fixtures).
5. Do not add image-build instructions or buildroot configs here.

## 9. Build-time artifact (Sprint 87) {#build-artifact}

Every image target selects one profile in its Buildroot defconfig and enables the
`playos-device-profile` package. The authoring source is
`playos-reference-devices`, pinned by `PLAYOS_REFERENCE_DEVICES_COMMIT` in
`playos-refdistro/versions.lock` and cloned into `src/playos-reference-devices`
by `make setup`.

### Target selection

| Target defconfig(s) | Selected profile id |
|---|---|
| `playos_ally_defconfig`, `playos_ally_production_defconfig` | `rog-ally` |
| `playos_qemu_x86_64_defconfig`, `playos_emulator_defconfig` | `generic-desktop` |
| `playos_intel_pc_defconfig` | `generic-desktop` |

`asus-ultrabook` remains reference-only until a physical bring-up target selects
it. `scripts/verify-versions.sh` fails if any defconfig has no profile, selects an
unknown id, or does not match this mapping.

### Export and installed files

The Buildroot host-side exporter (`playos-refdistro/scripts/export-device-profile.py`)
is stdlib-only and mirrors `schemas/device-profile-v1.json`; it fails the build on
an invalid profile, a missing profile id or a `device.id` mismatch. It writes:

- `/usr/share/playos/device-profile.json` — canonical normalized JSON:
  - top-level key order: `schema_version`, `device`, `input`, `display`,
    `capabilities`;
  - `device` keys: `id`, `name`, `targetType`;
  - `input`: only fields present in the TOML, in schema property order;
  - `display` keys: `default_width`, `default_height`, `refresh_rate`;
  - `capabilities`: all 18 ids in schema property order; capability ids omitted
    from the TOML are normalized to `false`;
  - UTF-8, two-space indentation, trailing newline.
- `/usr/share/playos/device-profile.sha256` — sha256sum-compatible sidecar
  (`<sha256>  device-profile.json`) for the exact bytes above.

The installed artifact is read-only rootfs data; no `/data` or game-writable copy
exists. `scripts/check-device-profile.sh --profile-id <id> --target DIR
[--squashfs FILE] [--cpio FILE]` regenerates the expected JSON/hash from the
pinned source and asserts byte equality in built artifacts; image CI workflows
run this check for every target.

## 10. Runtime loader and device API (Sprint 88) {#runtime-api}

`libplayos` loads `/usr/share/playos/device-profile.json` once per process into
immutable static data and exposes `include/playos/playos_device.h`:

- identity: `playos_device_profile_id()`, `_name()`, `_schema_version()`, `_hash()`
  (SHA-256 of the exact installed file bytes);
- capabilities: `playos_device_has_capability()` (effective = supported AND probed),
  `playos_device_capability_supported()`, `playos_device_capability_probed()`;
- input: `playos_device_input_action(evdev_code)` (profile alias mapping, then built-in
  Xbox/ASUS defaults, then UNKNOWN) and `playos_device_input_alias(action)` (profile string
  or NULL);
- display defaults: `playos_device_display_width()`, `_height()`, `_refresh_rate()`.

A missing, malformed or unsupported profile installs a built-in fallback (`id=generic`,
name `Generic fallback`, schema 0, empty hash, 1920x1080@60, required `input.basic` and
`display.info` only) and logs one warning; it never aborts. Unknown keys are tolerated at
runtime; a profile can never make absent hardware effective because of the probe
intersection. The public change is additive: integer `PLAYOS_API_VERSION` stays `1`,
library/package version is `0.11.0` (SONAME `libplayos.so.0` unchanged; S124 adds the
`input.haptics`/`input.hotplug`/`input.gyro` capability ids). `playos-init`
reads the same identity/hash with a minimal static parser, logs
`[device] device profile id=... schema_version=1 sha256=...` and exposes
`device_profile`, `device_profile_schema`, `device_profile_hash` in `QueryStatus`.
Sprint 89 consumers (compositor reserved/action intercept, shell reserved/volume mapping,
overlay actions, libplayos evdev reserved buttons, devd/CLI read-only `device-profile`
diagnostics + doctor check) resolve through this API with built-in Xbox/ASUS fallbacks;
physical button/volume human checks remain parked.
