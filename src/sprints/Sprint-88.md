# Sprint 88 — Runtime Device Profile Loader and Public Device API

**Goal:** Read the installed `/usr/share/playos/device-profile.json` in the runtime, expose a
stable libplayos device-profile/capability API, merge declared profile capabilities with
runtime hardware probing, and make the active profile identity observable to init/status and
host tests.

**Primary outcome:** `libplayos` has a tested `playos_device_*` API backed by the installed
profile with a safe generic fallback; `playos-init` logs the active profile id/schema/hash at
boot and exposes it in status; no compositor/shell behavior changes yet.

**Status:** 🟢 Done (2026-12-25) — loader/public API, init status and QEMU/Ally validation complete; consumer migration remains Sprint 89.

**Sequencing:** After [Sprint 87](Sprint-87.md) (installed artifact and selection); gates
Sprint 89 consumer migration. Touches `playos-platform-api`, `playos-init` and `playos-spec`;
`playos-memorymap` close-out only. No compositor/shell/overlay input behavior changes in this
sprint.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-platform-api playos-init playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-platform-api/AGENTS.md`, `playos-platform-api/include/playos/*.h`,
`playos-platform-api/src/playos_system.c`, `playos_system.h`, `playos_input.c`,
`playos_display.c`, `playos_power.c`, `playos-init/include/playos-init/init.h`,
`playos-init/src/ipc_handler.c`, `playos-spec/src/device-profiles.md`,
`playos-spec/schemas/device-profile-v1.json`, and
`playos-memorymap/MODULES/device-profiles.md`.

### State of the world (condensed — still authoritative)

- S86 defines the profile schema and merge/precedence semantics. S87 installs one normalized
  profile at `/usr/share/playos/device-profile.json` and pins the profile source.
- `libplayos` currently has ABI v1 / library 0.3.0 with no device-profile API; `playos.h`
  includes system/display/input/audio/power/storage/lifecycle/logging headers. Host backend
  builds with `-DPLAYOS_BACKEND=stub`; hardware backend is `evdev`.
- Runtime capability behavior is currently local probing: `playos_power.c` (battery/thermal
  sysfs), `playos_display.c` (EDID/backlight sysfs), `playos_audio.c` (ALSA mixer),
  `platform-api` input backend (evdev controller/touch/DB). There is no shared profile
  loader or effective-capability query.
- `playos-init` is static musl PID 1 and must remain free of shared-library dependencies;
  it has its own JSON/IPC helpers in `src/ipc_handler.c` (plus existing file/status code).
  QueryStatus is served on `control.sock`; `playos-shell`/`playos-dev` consume status JSON.
- Public API changes must follow `playos-platform-api/AGENTS.md`: additive ABI, `PLAYOS_API`
  visibility, Doxygen comments, bump `PLAYOS_API_VERSION` in `playos.h`, never remove or
  rename existing symbols.

### Gotchas that will cost hours

- **Do not make `libplayos` read `/run/playos/` or compositor internals.** The installed
  profile is read-only rootfs data; the loader must be safe for games and trusted clients
  alike and must not depend on IPC availability.
- **Static PID 1.** `playos-init` cannot link a shared library; keep its profile read to a
  small, dependency-free JSON/file check (or a small static helper if explicitly justified).
  Do not pull ALSA/wayland/wlroots into init.
- **Loader failure must not break boot or games.** Missing/malformed/unsupported profiles
  fall back to a built-in generic profile and log a warning once; never return uninitialized
  strings or abort.
- **Capability semantics are intersection, not replacement.** Profile says supported; probe
  says present; effective = both. A profile must not make absent hardware appear present.
- **Hot-path rule:** input polling and audio paths must not allocate or parse JSON per call.
  Parse/load once (cached/static) and return immutable const data.
- **Host tests run with the stub backend and must not require `/usr` or `/dev` hardware.**
  Provide a test seam/path override (internal or environment) for the loader; keep the default
  path production-only.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 88 — Runtime Device Profile Loader and Public Device API.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-88.md, then
playos-platform-api/AGENTS.md and headers/sources, playos-init/src/ipc_handler.c,
playos-spec/src/device-profiles.md, playos-spec/schemas/device-profile-v1.json and
playos-memorymap/MODULES/device-profiles.md.

WORK ISOLATED: implement the loader/public API in playos-platform-api and the minimal
init boot-log/status integration in playos-init. playos-spec and playos-memorymap are
read-only except the coordinator-owned close-out S88-T4. Do not change compositor, shell,
overlay or overlay input behavior (Sprint 89).

DELIVERABLE: a cached, fallback-safe profile loader reading the S87 installed JSON; public
playos_device_* API in include/playos/playos_device.h with capability merge, input action
mapping and display defaults; host tests including malformed/missing fallback; init logs
profile id/schema/hash at boot and exposes it in QueryStatus with tests.
```

---

## Decisions locked

1. **Runtime source:** `/usr/share/playos/device-profile.json` (S87 artifact), loaded once
   per process into immutable static data; default fallback is a built-in `generic` profile
   with id `generic`/name `Generic fallback` and no optional capabilities.
2. **Public API:** add `include/playos/playos_device.h` (included by `playos.h`) exposing:
   `playos_device_profile_id()`, `playos_device_profile_name()`,
   `playos_device_profile_schema_version()`, `playos_device_profile_hash()`,
   `playos_device_has_capability(const char *id)`,
   `playos_device_capability_supported(const char *id)`,
   `playos_device_capability_probed(const char *id)`,
   `playos_device_input_action(uint32_t evdev_code)` (or equivalent typed action enum),
   and display-default getters. Bump `PLAYOS_API_VERSION` and library minor per repo rules.
3. **Capability merge:** effective capability is profile-supported AND runtime-probe-present;
   display/gamepad/touch probes remain dynamic; mismatch state is queryable/observable for
   diagnostics in S89. Unknown capability strings return false, not an error that breaks UI.
4. **Input mapping resolution:** profile action/keycode mapping is consulted first; if the
   profile has no mapping, retain the current built-in defaults (Xbox/ASUS aliases) so
   existing devices and recovery paths never lose input.
5. **JSON parsing:** keep the parser small and dependency-free in `libplayos`; reject
   unsupported `schema_version` and malformed JSON; unknown future keys are tolerated at
   runtime (build-time strictness remains S86/S87). No dynamic allocations in hot paths.
6. **Init integration:** static PID 1 reads only the profile file's identity/schema/hash
   fields with its own minimal reader; logs one boot line and exposes fields in QueryStatus;
   it does not need the full public API or optional hardware hints.
7. **No behavior migration yet:** compositor/shell/overlay/backend still use their current
   hardcoded mappings; S89 consumes this API and removes duplication.

---

## Design

### Data flow

```text
TOML (reference-devices) --S87 exporter--> /usr/share/playos/device-profile.json
                                                    |
                              libplayos profile loader (cached, fallback-safe)
                                    |                         |
                        public playos_device_* API      init identity/hash log + QueryStatus
                                    |
                       S89 consumers (compositor/shell/overlay)
```

### Effective capability model

- `supported`: declared in the installed profile `[capabilities]`.
- `probed`: determined by existing runtime probes (backlight, battery, thermal, EDID, input
  device discovery/touch, etc.).
- `effective = supported && probed`.
- `has_capability(id)` returns effective; `capability_supported` and `capability_probed`
  expose both for diagnostics (and tests). Absent/malformed profile uses the built-in generic
  fallback, which does not claim battery/touch/brightness/overlay unless hardware probing
  explicitly supports a capability in a future fallback policy (keep conservative for v1).

### API/versioning

Add the new header and symbols as an additive public ABI change; update
`playos-platform-api/AGENTS.md` implementation status and `playos.h` version; add host tests
in `playos-platform-api/tests/` for valid profile, missing file, malformed JSON, invalid
schema version, capability intersection, input mapping fallback and display defaults. Expose
the profile path/loader through an internal test seam (e.g. function taking a path or a
documented test-only env var) without changing production behavior.

### Init observability

On boot, after `/data`/rootfs availability, read `/usr/share/playos/device-profile.json`,
extract/validate `schema_version`, `device.id` and hash the file (init has SHA-256 code in
`update`/`sha256.c`; reuse it), log a single structured line, and include `device_profile`,
`device_profile_schema`, `device_profile_hash` (names may follow existing QueryStatus style)
in the status response. Invalid/missing profile logs a warning and reports `generic`/invalid
state; boot continues. Add host tests for the status extraction/fallback.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | Add profile loader, `playos_device.h` public API, capability merge/probe hooks, display/input queries, ABI/version bump, host tests. |
| `playos-init` | Read profile identity/hash at boot, log once, expose in QueryStatus, tests; no shared-library dependency. |
| `playos-spec` | Close-out Result/status and any API/contract updates from S86/S88 decisions. |
| `playos-memorymap` | Close-out feature-page/STATUS updates only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S88-T1 | Implement cached profile JSON loader with schema-version check, hash, fallback and parser tests | `playos-platform-api` | done |
| S88-T2 | Add `playos_device.h` public API and capability/probe/input/display resolution; bump API/ABI version; add host tests (including stub backend) | `playos-platform-api` | done |
| S88-T3 | Read/validate profile identity + hash in init boot, log it, add QueryStatus fields and host tests | `playos-init` | done |
| S88-T4 | Close-out: Result evidence, pins, roadmap/STATUS/feature-page updates | `playos-spec`, `playos-platform-api`, `playos-init`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-platform-api` host build/tests pass (stub backend); new tests cover valid profile,
   missing/invalid/malformed profile fallback, schema-version rejection, effective capability
   intersection, input action fallback and display defaults.
2. `include/playos/playos_device.h` is public, Doxygen-documented, included by `playos.h`,
   and all symbols follow the ABI/version rules; `PLAYOS_API_VERSION` is bumped and the
   library builds for stub and evdev backends.
3. `playos-init` host tests pass; boot log contains profile id/schema/hash; QueryStatus JSON
   contains the profile fields (and a safe fallback state when missing/invalid).
4. No change in compositor/shell/overlay input behavior is introduced; existing tests and
   QEMU/device boot remain green (profile may be logged but not yet drive consumers).
5. QEMU with `generic-desktop` and Ally dev image verify the API sees the installed profile
   id/hash and effective capabilities consistent with the S87 artifact; evidence recorded.
6. Result section records commands, API symbols, schema/ABI decisions and any parked checks.

---

## Test Strategy

- **Host (`ctest`):** platform-api stub/evdev builds and new profile/API tests; init tests for
  profile status parsing/fallback/home; existing tests all green; verify no hot-path JSON
  parsing (static/cached load).
- **QEMU:** boot dev image with `generic-desktop`; confirm init log/status profile identity;
  run a host/device API probe (or small test binary) to compare id/hash/capabilities.
- **On device (ROG Ally):** boot the dev image with `rog-ally` profile; inspect init log,
  QueryStatus and a small API probe; confirm capability intersection matches hardware
  (battery/thermal/brightness/touch/input); consumer behavior intentionally unchanged.
- **Negative:** test missing/corrupt profile (or invalid schema) on QEMU/host; boot continues
  with fallback and logged warning.

---

## Risks

| Risk | Mitigation |
|---|---|
| Public ABI change breaks existing clients/SONAME policy | Additive symbols/header only, bump API version, no symbol removal/rename, host ABI/compile tests |
| Loader adds heavy dependency/binary size to libplayos | Small dependency-free parser; cached immutable struct; no allocation in hot path |
| Init static build / no-shared-lib rule violated | Use existing minimal JSON/hash code in init; do not link libplayos or add shared deps |
| Probe semantics differ across stub/evdev/device | Explicit supported/probed/effective tests with fake probe hooks; document conservative fallback |
| Profile parsing errors crash boot/games | Fail-safe fallback + one warning; invalid input never aborts; unit tests for malformed data |
| Scope creep into consumer migration | No compositor/shell/overlay behavior changes; S89 owns consumer migration |

---

## Result

**Closed:** 2026-12-25 — `playos-platform-api` `a55670b` (loader + public API + tests,
library 0.6.0), `playos-init` `3758054` (device profile identity/hash + status), refdistro
pins `0f58c8d` / package version `d3d80c4`; spec `device-profiles.md` §10; Ally/QEMU evidence
recorded below.

### Public API and behaviour

- New public header `include/playos/playos_device.h`, included by `playos.h`:
  `playos_device_profile_id/_name/_schema_version/_hash`,
  `playos_device_has_capability/_capability_supported/_capability_probed`,
  `playos_device_input_action(uint32_t evdev_code)`, `playos_device_input_alias(action)`,
  `playos_device_display_width/_height/_refresh_rate`, and `PlayOSDeviceInputAction`.
- Additive change only: integer `PLAYOS_API_VERSION` stays `1` (precedent S25/S101;
  manifests use it as the compatibility ceiling), header minor and library/package version
  bump to **0.6.0** (`libplayos.so.0.6.0`, SONAME unchanged).
- Loader (`src/playos_device.c`): stdlib-only parser, cached immutable static state loaded
  once; requires `schema_version == 1`, valid `device.id`, display fields in range and
  required capabilities, tolerates unknown future keys; computes SHA-256 of the exact file
  bytes; missing/malformed/unsupported profile installs the built-in fallback
  (`id=generic`, `name=Generic fallback`, schema 0, hash empty, 1920x1080@60, required
  `input.basic`/`display.info` only) and logs one warning. Internal test seams:
  `playos__device_reset`, `playos__device_load_path`, `playos__device_set_probe_hook`.
- Capability merge: `supported` from the profile, `probed` from hardware probes (input
  controller/evdev nodes, touch, EDID display info, backlight, battery, platform_profile,
  Armoury `ppt_pl1_spl`/`panel_overdrive`, battery charge threshold, `/sys/class/bluetooth`,
  s2idle, overlay binary); `effective = supported AND probed`; unknown ids return 0.
- Input mapping: profile alias-to-evdev mapping first, then built-in Xbox/ASUS defaults
  (`BTN_MODE`/`KEY_PROG1`/`TRIGGER_HAPPY1`→HOME, `KEY_PROG2`/`TRIGGER_HAPPY2`→QUICK_SETTINGS,
  volume keys, d-pad/face/start/select/sticks/triggers), then UNKNOWN; profile aliases remain
  available as strings via `playos_device_input_alias`.
- Init (`src/device_profile.c/h`): static PID 1 reads the JSON with a minimal parser,
  validates id/schema, computes SHA-256 via existing `sha256.c`, logs
  `[device] device profile id=<id> schema_version=1 sha256=<hash>` (or `WARN: ... using
  generic fallback`), and adds `device_profile`, `device_profile_schema`,
  `device_profile_hash` to QueryStatus (`status_json` buffer enlarged to 2048).

### Host evidence

- `playos-platform-api` stub ctest **8/8** (new `test_device`: valid profile, hash
  determinism, unknown-key tolerance, supported/probed/effective intersection, profile
  mapping override + default fallback, alias lookup, missing/malformed/wrong-schema/invalid-id/
  missing-required fallbacks); evdev backend build + tests **4/4** passed; zero warnings in new
  files.
- `playos-init` ctest **14/14** (new `device_profile` test: valid extraction + SHA-256 match,
  missing/malformed/schema-2/bad-id/missing-device fallbacks; zero new warnings).

### QEMU evidence (`generic-desktop`)

- `make qemu-build` EXIT=0 (`output/qemu/images/bzImage` + `rootfs.cpio`); profile artifact
  verified in target and rootfs.cpio: `id=generic-desktop`, sha256
  `e29e132a443e573d730e2c04205ca685492ec01276495c3bfac0d4dd1aa52694`.
- `scripts/qemu-boot-check.sh --timeout 90`: booted to shell (playos-init PID 1);
  init log `[device] device profile id=generic-desktop schema_version=1 sha256=e29e132a…`
  and `[thermal] initialized ... platform_profile=absent` (QEMU keeps the EPP-only path).
  Full log: `/tmp/tmp.tJXhnazZPY` (session artifact).

### Ally device evidence (`rog-ally`, map `rog-ally` matched S87 artifact)

- Local S87+S88+S96 dev image applied as v3 `.playosb` (rootfs + `bzImage.install`,
  `playos-dev update ... --version 0.3.29 --reboot`), kernel `7.4.0`, active slot a.
- Init log: `[device] device profile id=rog-ally schema_version=1
  sha256=1f11ba2056b949581dc445bb6ff221f82de89eda6b323402a26ee285e1a42c7c`
  (matches `/usr/share/playos/device-profile.json` from S87).
- QueryStatus (via `/tmp/s88-status-probe`): `"device_profile":"rog-ally",
  "device_profile_schema":1,"device_profile_hash":"1f11ba20…"`.
- API probe (`/tmp/s88-device-probe`, libplayos 0.6.0):
  `id=rog-ally name=ASUS ROG Ally schema=1 hash=1f11ba20…`;
  effective capabilities `input.basic=1, input.touch=1, display.info=1,
  display.brightness=1, power.battery=1, system.overlay=1`; intersection proven by
  `power.firmware_profile/battery_limit/tdp` and `input.keyboard/mouse/touchpad`
  (`supported=0 probed=1 effective=0`) and `display.panel_overdrive` `0/0`;
  display `1920x1080@120`; aliases `home=asus_armoury`, `quick=asus_command_center`,
  `dpad_up=BTN_DPAD_UP`; actions `BTN_SOUTH=BUTTON_A(9)`, `BTN_DPAD_UP=DPAD_UP(5)`,
  `KEY_PROG1=HOME(1)`, `ABS_Z=RIGHT_TRIGGER(18)` (profile override win).
- S96 regression re-verified on the same boot: platform_profile present, init
  `platform_profile=applied`; consumer behavior/UI unchanged (S89 owns migration).

### Parked

- Consumer migration, quirk cleanup and read-only profile/capability diagnostics are
  Sprint 89 (compositor/shell/overlay/tools unchanged in this sprint).
- QEMU pivot/rollback check was not rerun for this close-out (kernel config QEMU unchanged;
  boot-only evidence recorded above); production Ally build (`make ally-production-build`)
  is running/verified separately in the S96 follow-up.
- Profile probe for `panel_overdrive` stays false on this Ally firmware (attribute absent).
