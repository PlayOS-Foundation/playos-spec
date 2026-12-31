# Sprint 124 — Gamepad Haptics, Hotplug and Input Capabilities

**Goal:** Add additive, game-facing PlayOS input capabilities that let games use controller
haptics and react to controller hotplug/identity on the ROG Ally and other profiles:
rumble/stop API, hotplug generation/controller info, capability gating and raylib/SDL3/sample
integration, without exposing raw evdev or changing reserved-button policy.

**Primary outcome:** a game built with the SDK can detect whether haptics/controller
capabilities are available, query the connected controller and a hotplug generation counter,
start/stop bounded rumble on the Ally, and receive safe no-op/unsupported behavior on
desktop/stub and unsupported devices; host tests, sample builds and a live Ally check prove
the path.

**Status:** ✅ Done (2026-12-31). Implemented across `playos-platform-api` `620b44e`,
`playos-init` `244a07e`, `playos-samples` `32fc341`, `playos-tools` `7ef179b`,
`playos-refdistro` `c6fa815` + pins, `playos-reference-devices` `c54aa3c`,
`playos-spec` `5995862` and `playos-skills` `42473b4`. See [Result](#result-2026-12-31).

**Sequencing:** Requires S57/S88 (renderer-agnostic SDK + device profile API), S106
(SDL3 bridge), S89 (device profile consumers), S125 (libplayos 0.10.0 baseline). Touches
`playos-platform-api`, `playos-init` (Landlock `/dev/input` write access + security tests),
`playos-samples`, `playos-tools` (docs/checker), `playos-refdistro` (device-profile
exporter/package version/pins + image), `playos-reference-devices` (profiles/fixtures),
`playos-spec`, `playos-skills`, `playos-memorymap`. No shell, compositor, raylib or SDL
source/ABI change; no kernel change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-platform-api playos-init playos-samples playos-tools \
  playos-refdistro playos-reference-devices playos-spec playos-skills; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/platform-api.md` (§2 ABI, §3 Versioning, §5.3 Input, §5.10/§5.11
current-version statements), `security-model.md` (§6/§7 Landlock, §8 Input Security),
`device-profiles.md` (§5 Capabilities, §9/§10), `schemas/device-profile-v1.json`;
`playos-platform-api/include/playos/playos_input.h`, `playos_device.h`,
`src/playos_input.c`, `src/playos_lifecycle.c`, `src/playos_device.c`,
`src/backends/backend_evdev.{c,h}`, `src/backends/backend_stub.{c,h}`,
`tests/{CMakeLists.txt,test_device.c,test_desktop_shim.c}`; `playos-init/src/security/
landlock.c`, `seccomp_filter.c`, `tests/host/test_security.c`, `tests/security_selftest.c`;
`playos-samples/controller-visualizer/`; `playos-refdistro/scripts/{export-device-profile.py,
test-device-profile.sh,check-device-profile.sh}`, `br2-external/package/playos-platform-api/
playos-platform-api.mk`, `br2-external/package/playos-samples/playos-samples.mk`;
`playos-reference-devices/{rog-ally,generic-desktop,asus-ultrabook}/device-profile.toml`,
`tools/validate-device-profiles.py`, `fixtures/`; `playos-tools/docs/{api-reference,
cookbook,sdk,sdl3-porting,troubleshooting}.md`, `tools/check-sdk-docs.sh`,
`sdk/frameworks-src/playos-sdl/`; `playos-shell/external/raylib/src/platforms/rcore_playos.c`;
Sprint 88/89/106/125.

### State of the world (verified against code/hardware 2026-12-30)

- `playos-platform-api` is **0.10.0 / minor 10** (S125, HEAD `c47ecc1`), `PLAYOS_API_VERSION
  1`, SONAME `libplayos.so.0`. S124 bumps to **0.11.0 / minor 11**; API 1 and SONAME 0 stay.
- `playos_input.h` exposes touch, controller connected/state, text/OSK APIs only. There is
  **no haptics/rumble, hotplug generation, controller identity or gyro API**; reserved
  buttons (`SYSTEM`, `QUICK_MENU`, `POWER`) are masked in `playos_input.c`. The public
  layer dispatches `#ifdef PLAYOS_BACKEND_EVDEV` else stub; stub controller connected/state
  return 0/-1 (the `backend_stub_controller_*` helpers exist but are not called by
  `playos_input.c` — preserve that existing behavior).
- **Evdev backend (`backend_evdev.c`)**: `node_fd()` caches `/dev/input/event0-31` handles
  opened `O_RDONLY|O_NONBLOCK|O_CLOEXEC`; `open_controller()` picks a gamepad with sticks +
  `BTN_SOUTH` (prefers Xbox/Ally names; Ally `Microsoft X-Box 360 pad`, `045e:028e`);
  `evdev_caps_t` stores name/phys/ev/abs/key bits but **not** `EVIOCGID` or `EV_FF`; absent
  rescan is throttled to 2 s; stale fds are detected via `fcntl`/`EVIOCGNAME` and
  `drain_fd()` ENODEV/EBADF/EIO; there is no generation/id API. `open_controller()` returns
  a cached O_RDONLY fd, so haptics must use a **separate `haptic_fd` opened O_RDWR** on the
  selected gamepad node path.
- **Verified Ally FF hardware (dev image `dev-s125-20261230`, slot b):** `/dev/input/event6`
  is `Microsoft X-Box 360 pad`, `crw-rw---- root:input`; `playos-game` is in `input`;
  `/sys/class/input/event6/device/capabilities/ff` reports bits `107030000 0`; a real
  `EVIOCGBIT(EV_FF)` (128-bit bitmap) returns positive length 16 and bits **80,81,88,89,90,
  96**, with **`FF_RUMBLE` = 80 present**. `EVIOCSFF` (FF_RUMBLE, strong 0x4000/weak 0x8000,
  replay 250 ms) succeeds on both O_RDONLY and O_RDWR, but `write(EV_FF, id, 1)` returns
  **EBADF on O_RDONLY** and succeeds (24 bytes) on **O_RDWR**. Haptic playback therefore
  **requires O_RDWR**. Note `EVIOCGBIT` returns the byte count on success on this kernel —
  check `< 0`, not `== 0`. Event7-9 (`N-KEY Device`) are `root:root 0600`; event0-6 are
  `root:input 0660`. `playos-input` has no `FF_GAIN`/autocenter requirement.
- **Landlock gate (`playos-init/src/security/landlock.c:305`):** `/dev/input` is currently
  granted `LL_DEV_RO_DIR` (read+list+exec). Seccomp's deny-list does not block `ioctl` or
  `write`; DAC already grants group `input` rw on the gamepad node. A sandboxed game's
  O_RDWR open for FF playback would be denied by Landlock until that rule becomes
  **`LL_DEV_RW_DIR`**; this requires updating `security-model.md` (§6/§7/§8, currently says
  `Read`) and adding/extending `playos-init` security tests. EC/N-KEY nodes remain safe via
  their `root:root 0600` DAC permissions.
- **Device profile capabilities are duplicated in 5 places** and must change in lockstep:
  1. `playos-platform-api/src/playos_device.c` (`DEVICE_CAP_COUNT 15`, `CAPABILITY_IDS`,
     and **hardcoded index `5` for `display.info`** in `parse_profile_json()` required-cap
     check, `install_fallback()`, `capability_supported_index()`);
  2. `playos-spec/schemas/device-profile-v1.json` (`capabilities` properties + required
     `input.basic`/`display.info`);
  3. `playos-spec/src/device-profiles.md` (capability table + "all 15 ids in schema property
     order"; §10 still says library/package version `0.6.0` — fix to current);
  4. `playos-refdistro/scripts/export-device-profile.py` (`CAPABILITY_KEYS`, order must
     equal schema property order; `scripts/test-device-profile.sh` enforces equality);
  5. `playos-reference-devices` profiles/fixtures validated by `tools/validate-device-profiles.py`
     (jsonschema against the spec schema; CI `device-profiles.yml`).
  Current `rog-ally` capabilities: input.basic/touch, display.info/brightness, power.battery/
  battery_limit/tdp, display.panel_overdrive, wireless.bluetooth, system.overlay;
  `generic-desktop`/`asus-ultrabook` are baseline keyboard/mouse/touchpad profiles.
  `playos-device-profile` exports `/usr/share/playos/device-profile.json` + byte hash; changing
  a profile changes that hash and image checks.
- **Samples:** `controller-visualizer` is built/installed by `playos-samples.mk` (no new
  package entry needed if extended); manifest `1.0.1`; uses raylib's gamepad API and only
  libplayos lifecycle/log; no haptics/hotplug/info UI. `sdk-reference` 1.0.3 is deployed to
  `/data/games` on the Ally.
- **Engine bridges:** `playos_sdl` (`playos-tools/sdk/frameworks-src/playos-sdl`) maps
  libplayos controller state to an SDL virtual gamepad; it has no rumble path.
  `rcore_playos.c` (`playos-shell/external/raylib/src/platforms/rcore_playos.c:773`)
  implements `SetGamepadVibration()` as a warning/no-op. S124 keeps raylib/SDL source and
  ABIs unchanged; docs must tell games to call `playos_input_set_rumble()` directly.
- **Tooling/version state:** `check-sdk-docs.sh` requires the token `'0.10.0'`, the sample
  README date `'2026-12-30'`, and every `playos_*` function in `include/playos/*.h` in
  `docs/api-reference.md` (currently 82 symbols); version texts live in
  `playos-tools/docs/{sdk,troubleshooting,sdl3-porting,cloud-services}.md`,
  `playos-tools/README.md`, `playos-samples/{sdk-reference,cloud-demo}/README.md`,
  `playos-platform-api/AGENTS.md`, `playos-spec/src/platform-api.md` (§3, §5.10/§5.11),
  `playos-skills/skills/playos/references/{sdk,marketplace}.md`, and
  `playos-refdistro/br2-external/package/playos-platform-api/playos-platform-api.mk`
  (`0.10.0`). `playos-tools/docs/sdl3-porting.md` also says Landlock allows `/dev/input`
  read-only (update with the RW change).
- **Security tests:** `playos-init/tests/host/test_security.c` `child_landlock()` sets
  game/saves/cache/tmp/snd/dri/vulkan/glvnd but **not `dev_input`**; add a temp input
  dir/file and assert O_RDWR allowed. `playos-init/tests/security_selftest.c` checks
  `open_first_matching("/dev/input","event",O_RDONLY)`; extend to verify O_RDWR for the
  gamepad/input path. Host tests may skip seccomp if the outer sandbox refuses it; Landlock
  tests run on this host.
- **Device state:** Ally is on local dev image `dev-s125-20261230` (slot b active; slot a
  `0.3.55` rollback; native `libplayos` 0.10.0; `/data/games/com.playos.sdk-reference` 1.0.3;
  SSH reachable, devd healthy). The S125 image has the old `playos-init` Landlock rule
  (`/dev/input` read-only). **Haptics inside the sandbox needs a new image/update carrying
  the updated `playos-init`, `libplayos` 0.11.0 and rebuilt samples** — `playos-init` is
  PID 1 and cannot be hot-swapped like a library; root-level FF hardware is already proven.
  A normal `playos deploy` only installs the game directory.

### Gotchas that will cost hours

- **Use O_RDWR for FF playback, but keep the read-only node cache.** `node_fd()` opens every
  `/dev/input/eventN` O_RDONLY and caches it; do not change that open mode (root-only EC
  nodes and host permissions rely on read-only success). Add a separate `haptic_fd` opened
  `O_RDWR|O_NONBLOCK|O_CLOEXEC` on the selected gamepad path (store `eventN` index/path),
  close/erase it on disconnect or identity change, and fall back with `-ENOTSUP` if O_RDWR
  is refused.
- **`EVIOCGBIT` returns a positive byte count on success on this kernel** (observed 16 for
  EV_FF, 8 for EV). Treat `< 0` as error, not `!= 0`/`== 0`. Size the FF bitmap for 128 bits
  (`FF_MAX = 0x7f`) and test bit `FF_RUMBLE` (`0x50` = 80), not bit 0; `EV_FF` is bit 21 in
  the EV bitmap.
- **O_RDONLY open + `EVIOCSFF` succeeds but `write(EV_FF)` fails EBADF.** Probe hardware FF
  support via EVIOCGBIT; require O_RDWR for `haptics_supported`/`set_rumble`.
- **Landlock blocks FF unless updated in `playos-init`.** `/dev/input` must move from
  `LL_DEV_RO_DIR` to `LL_DEV_RW_DIR`; update `security-model.md` and the Landlock security
  tests. Do not widen any other path or bypass DAC; EC/N-KEY nodes stay `root:root 0600`.
  Seccomp needs no change.
- **Capability index trap:** `playos_device.c` hardcodes index 5 for `display.info`. Adding
  `input.*` ids before it shifts the index and silently breaks the required-capability
  fallback. Append the three new ids after the existing 15 in the schema/exporter/API list
  (order: …, `system.overlay`, `input.haptics`, `input.hotplug`, `input.gyro`) and replace
  the literal `5` with a named constant/lookup in the same change.
- **Strict v1 profile validation:** schema, exporter, `test-device-profile.sh`,
  `playos-platform-api` parser and `playos-reference-devices` fixtures must be updated
  together; `playos-device-profile` output/hash changes, so rebuild the image/profile check.
- **`playos_input.c` stub dispatch:** follow the existing `#ifdef PLAYOS_BACKEND_EVDEV`
  pattern; stub values are deterministic (`haptics_supported=0`, `set/stop_rumble=-ENOTSUP`,
  `generation=0`, `get_controller_info` returns 0 with disconnected/empty fields). Do not
  change existing controller connected/state stub semantics.
- **Lifecycle cleanup must hook both `playos_lifecycle_poll()` and
  `playos_lifecycle_wait()`** (the latter is used by idle games). Add an internal
  `playos__input_on_lifecycle(ev)` call for BACKGROUND/SUSPEND/TERMINATE; sample also calls
  `playos_input_stop_rumble()` explicitly. No background thread.
- **raylib `SetGamepadVibration` is a no-op on the PlayOS backend and `playos_sdl` has no
  rumble callback.** Do not touch vendored raylib/SDL or claim those APIs work; document
  direct `playos_input_*` calls and keep the sample/bridge guidance in tools docs.
- **Version/checker traps (same as S125):** update `playos-platform-api/CMakeLists.txt`
  (project + target), `include/playos/playos.h`, `sdk/pkgconfig/playos.pc`, AGENTS, all
  version docs, `platform-api.md` §3/§5.10/§5.11, `playos-refdistro` package mk, and
  `check-sdk-docs.sh` tokens (`0.11.0`, sample README date, new API/type tokens); generated
  `sdk/{include,lib,desktop,...}` payloads and `output/` are refreshed by rebuilding
  `output/ally` + `export-sdk.sh`, never hand-edited. `platform-api.md` §5.3 input excerpt
  is stale vs `playos_input.h` (button bit positions/reserved buttons) — fix it while
  adding the new API.
- **Device validation needs a new image:** the current Ally image's `playos-init` has the
  old read-only `/dev/input` rule; `playos deploy` cannot update init/Landlock. Plan to
  rebuild `output/ally` (`make ally-build` + `scripts/build-install-kernel.sh ally`), make a
  dev-signed v3 bundle and update the Ally (slot rollback retained), after `playos-init` +
  platform-api + samples are built. Root-level FF probe already verified hardware.

---

## Locked API and rules (reviewed 2026-12-30)

### Public header additions (`include/playos/playos_input.h`)

```c
#define PLAYOS_CONTROLLER_ID_MAX      64
#define PLAYOS_CONTROLLER_NAME_MAX    128
#define PLAYOS_CONTROLLER_CAP_HAPTICS (1u << 0)
#define PLAYOS_RUMBLE_MAX_DURATION_MS 5000u

typedef struct {
    int      connected;                         /**< 1 when primary controller connected */
    char     id[PLAYOS_CONTROLLER_ID_MAX];      /**< "<bus>:<vendor>:<product>" lowercase hex, e.g. "0003:045e:028e"; "" if disconnected */
    char     name[PLAYOS_CONTROLLER_NAME_MAX];  /**< evdev EVIOCGNAME NUL-terminated; "" if disconnected */
    uint32_t capabilities;                      /**< PLAYOS_CONTROLLER_CAP_* bitmask; 0 disconnected */
    uint32_t generation;                        /**< current hotplug generation */
} PlayOSControllerInfo;

int      playos_input_haptics_supported(void);
int      playos_input_set_rumble(float low, float high, uint32_t duration_ms);
int      playos_input_stop_rumble(void);
uint32_t playos_input_controller_generation(void);
int      playos_input_get_controller_info(PlayOSControllerInfo *out);
```

- `capabilities` bit 0 (`PLAYOS_CONTROLLER_CAP_HAPTICS`) is set when the connected
  controller reports `EV_FF` and `FF_RUMBLE`; reserved/future bits are 0. `id` is derived
  from `EVIOCGID` (`%04x:%04x:%04x`: bustype:vendor:product); `name` from `EVIOCGNAME`,
  safely NUL-terminated/truncated. Disconnected info has `connected=0`, empty `id`/`name`,
  `capabilities=0`, and retains the current `generation`.
- New types/functions are additive; **no existing struct field/order/size or enum value
  changes**; `PlayOSControllerState` layout stays identical. Public headers remain C99 +
  C++11 `extern "C"` compatible.

### Semantics (exact)

| Function | Rules |
|---|---|
| `playos_input_haptics_supported()` | Returns `1` when a primary controller is connected, reports `EV_FF` + `FF_RUMBLE`, and the O_RDWR haptic handle can be opened/used; `0` otherwise and on the stub backend. Never negative. Triggers lazy controller discovery/refresh; poll at ≤1 Hz. |
| `playos_input_set_rumble(low, high, duration_ms)` | `low` = low-frequency/strong motor, `high` = high-frequency/weak motor. Non-finite `low`/`high` (NaN/±Inf) → `-EINVAL`. Finite values clamp to `0..1` and map to `strong_magnitude`/`weak_magnitude` `0..65535` (rounded). `duration_ms == 0` performs stop (same as `stop_rumble()`; intensities are still validated). Nonzero duration clamps to `1..PLAYOS_RUMBLE_MAX_DURATION_MS` (5000). Returns `0` accepted, `-EINVAL` bad intensity, `-ENOTSUP` stub/controller lacks haptics or O_RDWR unavailable, `-ENODEV` no controller connected, `-EIO` evdev `EVIOCSFF`/`write(EV_FF)` failure. A new call replaces any active effect (stop+erase old first); never blocks (no threads). |
| `playos_input_stop_rumble()` | Stops and erases the active effect; returns `0` when stopped/already idle, `-ENOTSUP` stub/controller lacks haptics, `-ENODEV` no controller connected, `-EIO` ioctl/write failure. Internal cleanup paths ignore errors. |
| `playos_input_controller_generation()` | Monotonic per-process `uint32_t`, starts at `0`, increments on primary-controller connect, disconnect, reconnect, or identity (`id`) change; never resets (compare `!=`, wrap allowed). Stub always returns `0`. Lazy probe means the change is observed on the next input/haptics/info/generation call (absent rescan is throttled 2 s). |
| `playos_input_get_controller_info(out)` | Returns `-1` only for NULL `out`; otherwise fills `out` (including disconnected state) and returns `0`. Performs the same lazy probe and updates generation. |

### Haptics implementation (evdev + stub)

- Probe: extend `evdev_caps_t`/`evdev_get_caps()` with `EVIOCGBIT(EV_FF, ...)` bit test
  `FF_RUMBLE` (and `EVIOCGID` for info; `EVIOCGBIT` success is `>= 0`). Store the selected
  gamepad `/dev/input/eventN` path/index alongside `evdev_fd`.
- Playback: separate `haptic_fd = open(eventN, O_RDWR|O_NONBLOCK|O_CLOEXEC)`; upload
  `struct ff_effect {type=FF_RUMBLE, id=-1, u.rumble={strong,weak}, replay={length=duration_ms,
  delay=0}}` via `EVIOCSFF`; play with a `struct input_event {EV_FF, id, 1}` `write(2)`;
  stop with an `EV_FF` value 0 write and `EVIOCRMFF`; close `haptic_fd`/clear effect on
  stop, error, disconnect or identity change. For O_RDONLY/unavailable FF, return
  `-ENOTSUP`.
- Bounded duration: the kernel `replay.length` stops the hardware automatically; track a
  monotonic deadline in the library and lazily stop/erase on the next input/haptics/
  lifecycle API call. No background thread.
- Lifecycle: add `playos__input_on_lifecycle(PlayOSLifecycleEvent)` (internal header) and
  call it from `playos_lifecycle_poll()` and `playos_lifecycle_wait()` after reading
  BACKGROUND/SUSPEND/TERMINATE; it clears active rumble/effect (ignore errors). `FOREGROUND`
  /`RESUME` do not clear. Sample explicitly calls `playos_input_stop_rumble()` in its
  lifecycle handler as defense.
- Hotplug/info: increment generation only on state/identity transitions; reset controller
  info/caps/haptic fd when the fd goes stale/dies; no path/fd exposure. Keep the cached
  read-only `node_fd()` table untouched.
- Stub (`backend_stub` + public dispatch): `haptics_supported→0`, `set_rumble→-ENOTSUP`,
  `stop_rumble→-ENOTSUP`, `controller_generation→0`, `get_controller_info→0` with zeroed
  disconnected fields; existing stub controller connected/state semantics unchanged.
- Host test seam: compile `PLAYOS_INPUT_TEST_HOOKS` for host stub tests (like
  `PLAYOS_STORE_TEST_HOOKS`) and expose a scriptable fake backend in
  `src/playos_input_internal.h` so `tests/test_input.c` covers validation/clamping, all
  error codes, stub parity, generation transitions, controller info fields, repeated
  set/stop, and lifecycle cleanup deterministically without evdev hardware.

### Capability and device-profile rules

- Add three documented IDs after the existing 15 (schema/exporter/API order):
  `input.haptics`, `input.hotplug`, `input.gyro`. `DEVICE_CAP_COUNT` becomes 18; replace
  the hardcoded `5` (`display.info`) index in `playos_device.c` with named indices/lookup
  so required-capability fallback remains `input.basic` + `display.info` only.
- Probes (`default_probe`): `input.haptics` → `playos_input_haptics_supported()`;
  `input.hotplug` → `any_input_event_node()` (evdev presence; 0 on headless/stub);
  `input.gyro` → `0` (documented/reserved; no gyro API in S124; declaration cannot make it
  effective).
- Profiles: `rog-ally` declares `"input.haptics" = true` and `"input.hotplug" = true`;
  `generic-desktop`/`asus-ultrabook` stay baseline; `fixtures/valid/full.toml` includes the
  new ids; `fixtures/invalid/bad-capability.toml` stays invalid. Update
  `device-profiles.md` table, "all 18 ids" property-order text, and the stale §10
  `0.6.0` version statement. Update `playos-reference-devices` profiles/fixtures and
  `rog-ally/README.md` (and its stale S88/S89 note).

### Security contract change (`playos-init`)

- `playos-init/src/security/landlock.c`: change the optional `/dev/input` rule from
  `LL_DEV_RO_DIR` to `LL_DEV_RW_DIR` (matching existing `root:input 0660` DAC). Do not
  change `/dev/snd`, `/dev/dri`, `/sys`, `/etc`, `/usr` rules; EC/N-KEY nodes remain
  `root:root 0600`; reserved buttons still masked in libplayos/seat.
- `security-model.md`: update §6 ioctl note, §7 allowed paths (`/dev/input` Read+write for
  controller input/FF), §8 input security (FF_RUMBLE/O_RDWR rationale, EC nodes protected by
  DAC); fix stale event-number examples if touched. No seccomp deny-list change.
- Tests: extend `playos-init/tests/host/test_security.c` `child_landlock()` with a temp
  `dev_input` dir/file and O_RDWR allowed check (default-deny still holds elsewhere);
  extend `tests/security_selftest.c` input check to exercise O_RDWR on the gamepad event
  node and keep reserved-node denial expectations.

### Sample and engine bridge rules

- Extend `playos-samples/controller-visualizer` (no new sample package entry; manifest
  version `1.0.2`): show controller `id`/`name`/`generation`/capabilities and haptics
  availability; on A/SOUTH press edge call
  `playos_input_set_rumble(0.4f, 0.8f, 250)` and show the result (`ok/-ENOTSUP/-ENODEV`);
  show "haptics unsupported" cleanly on desktop/stub; stop rumble on
  BACKGROUND/SUSPEND/TERMINATE; keep raylib rendering and lifecycle polling. Update
  README/API-surface list and manifest description.
- Do not modify vendored raylib (`playos-shell/external/raylib`) or `playos_sdl` source.
  Document in `docs/cookbook.md` and `docs/sdl3-porting.md` that raylib
  `SetGamepadVibration()` is a no-op on the PlayOS backend and the SDL virtual gamepad has
  no rumble callback — call `playos_input_set_rumble()/stop_rumble()` directly alongside
  either framework; update the stale "Landlock allows `/dev/input` read-only" line there.
- No SDK templates are required to add haptics; any doc snippets must stay C99/C++11.

---

## Design

```c
PlayOSControllerInfo info;
if (playos_input_get_controller_info(&info) == 0 && info.connected) {
    uint32_t gen = info.generation;
    if ((info.capabilities & PLAYOS_CONTROLLER_CAP_HAPTICS) &&
        playos_input_haptics_supported()) {
        if (playos_input_set_rumble(0.4f, 0.8f, 250) == 0) { /* bounded pulse */ }
    }
}
/* poll generation/info at <=1 Hz; re-query on change */
uint32_t gen = playos_input_controller_generation();
/* lifecycle BACKGROUND/SUSPEND/TERMINATE: stop; library hook also stops */
```

`playos_input_get_controller_info` reads the existing discovered evdev metadata (`EVIOCGID`/
`EVIOCGNAME`) and capability probe; `set_rumble` uses a dedicated O_RDWR evdev FF handle.
The existing evdev node discovery/cache stays read-only and is reused for detection, so no
new sockets/fds are exposed and no background thread is required. Desktop/stub builds report
unsupported/disconnected cleanly and compile without hardware.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 124 — Gamepad Haptics, Hotplug and Input Capabilities.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-124.md,
playos-spec/src/platform-api.md (§2/§3/§5.3/§5.10/§5.11), security-model.md (§6-§8),
device-profiles.md and schemas/device-profile-v1.json; read playos-platform-api/include/
playos/playos_input.h, playos_device.h, src/playos_input.c, src/playos_lifecycle.c,
src/playos_device.c, src/backends/backend_evdev.{c,h}, backend_stub.{c,h},
tests/{CMakeLists.txt,test_device.c,test_desktop_shim.c}; playos-init/src/security/
landlock.c + tests/host/test_security.c + tests/security_selftest.c; playos-samples/
controller-visualizer; playos-refdistro/scripts/{export-device-profile.py,
test-device-profile.sh}, br2-external/package/playos-platform-api/playos-platform-api.mk;
playos-reference-devices profiles/fixtures/tools; playos-tools/docs/api-reference.md,
cookbook.md, sdl3-porting.md, tools/check-sdk-docs.sh; playos_sdl source and raylib
rcore_playos.c; Sprint 88/89/106/125.

WORK ISOLATED: implement additive libplayos APIs/types/tests in playos-platform-api,
the Landlock write allowlist + security tests in playos-init, sample into
playos-samples/controller-visualizer, docs/checker/skills in playos-tools/playos-skills,
profile/schema/exporter/package updates in playos-refdistro/playos-reference-devices/spec.
Close-out S124-T6 is coordinator-owned; do not do it. No shell/raylib/SDL source or ABI
changes, no kernel change, no reserved-button/touch/text behavior changes.

GROUND TRUTH (verified 2026-12-30): current libplayos is 0.10.0/minor 10 -> bump
0.11.0/minor 11 (API 1, SONAME 0, update CMake project+target, playos.h,
sdk/pkgconfig/playos.pc, AGENTS, all version docs, platform-api.md §3/§5.10/§5.11,
refdistro package mk, check-sdk-docs tokens); Ally event6 Microsoft X-Box 360 pad is
root:input 0660, EVIOCGBIT(EV_FF) has FF_RUMBLE (bit 80), but write(EV_FF) playback
requires O_RDWR (O_RDONLY gives EBADF); EVIOCGBIT returns positive length on success;
Landlock currently grants /dev/input read-only -> change to LL_DEV_RW_DIR + security
model/tests; keep the cached O_RDONLY node_fd table and use a separate O_RDWR haptic_fd;
generation starts 0 and increments on connect/disconnect/identity change; stub returns
ENOTSUP/0/disconnected; profile capability list is duplicated in 5 places and
playos_device.c hardcodes display.info index 5 -> append 3 new ids and remove the literal;
update schema/exporter/reference-devices fixtures/profiles + hashes; extend
controller-visualizer and document that raylib SetGamepadVibration/playos_sdl have no
haptics path. Device sandbox validation requires a rebuilt dev image (new playos-init is
PID 1; playos deploy only installs the game).

DELIVERABLE: additive PlayOSControllerInfo/haptics/hotplug APIs with exact semantics,
evdev+stub implementations, lifecycle cleanup, deterministic host tests (validation, error
codes, clamp/duration, generation/info, cleanup), Landlock `/dev/input` RW update with
security tests/docs, 18-capability profile schema/exporter/reference-devices updates,
controller-visualizer 1.0.2 demo + raylib/SDL guidance, version/docs/checker/skills
updates, and Ally evidence (or precise parked check) after rebuilding/updating the dev
image.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-platform-api status -sb && git -C
playos-platform-api log --oneline -3, then read the files above. Commit per task. Run
platform-api host tests (stub + evdev compile), playos-init tests, device-profile tests,
sample device/desktop builds, SDK tests, check-sdk-docs.sh, check-sprints.sh and mdbook
before finishing.
```

---

## Decisions locked

1. **Exact additive API/struct in `playos_input.h`:** see "Public header additions" — five
   functions + `PlayOSControllerInfo` + four macros; existing ABI layouts/enums unchanged;
   API 1/SONAME 0; additive minor bump **0.10.0 → 0.11.0** (`PLAYOS_API_VERSION_MINOR`
   10 → 11). Return `0`/negative errno for the new APIs as specified; never return raw
   errno.
2. **Haptics semantics:** `low`/`high` are low-frequency/strong and high-frequency/weak
   motors; finite inputs clamp 0..1, non-finite → `-EINVAL`; duration 0 stops, otherwise
   clamps 1..5000 ms; replacement, bounded kernel replay + lazy deadline cleanup, no
   background thread, no busy error; exact return codes in the semantics table.
3. **Evdev implementation:** exclusive `haptic_fd` opened O_RDWR on the selected gamepad
   node; existing O_RDONLY `node_fd` cache and discovery untouched; `FF_RUMBLE` probe via
   `EVIOCGBIT(EV_FF)` with `< 0` error check; `EVIOCGID`/`EVIOCGNAME` for info; stop/erase
   on disconnect/identity change/lifecycle; stub parity deterministic.
4. **Lifecycle/security:** add internal lifecycle hook in `playos_lifecycle_poll` **and**
   `wait`; change Landlock `/dev/input` to `LL_DEV_RW_DIR` (matching DAC), update
   `security-model.md`, `security_selftest` and `test_security`; no seccomp or other
   allowlist changes; EC/N-KEY nodes remain root-only 0600 and reserved buttons stay masked.
5. **Capabilities/profiles:** append `input.haptics`, `input.hotplug`, `input.gyro` after
   the existing 15 in schema/exporter/API order; `DEVICE_CAP_COUNT 18`; probes as above
   (`input.gyro` always 0/reserved); `rog-ally` declares haptics+hotplug; generic/ultrabook
   unchanged; `full.toml` fixture covers new ids; fix index-5 hardcode and stale
   `device-profiles.md` version. No existing profile schema break.
6. **Sample/bridges/version:** extend `controller-visualizer` 1.0.2 only; no raylib/SDL
   source or ABI edits; document direct libplayos haptics calls and raylib
   `SetGamepadVibration`/playos_sdl limits; bump version across platform-api CMake/header/
   pc/AGENTS, refdistro package mk, tools/sample/cloud-demo/skills docs and
   `check-sdk-docs.sh` tokens (`0.11.0`, sample README date, new API/type tokens); refresh
   generated SDK payloads by rebuilding `output/ally` + `export-sdk.sh` (not hand-edited).
7. **Device validation:** rebuild the dev image with new `playos-init`, `libplayos` 0.11.0
   and samples (init cannot be hot-swapped); rebuild/apply the dev-signed v3 bundle or
   deploy to a fresh image, then run `controller-visualizer 1.0.2` with bounded pulse,
   hotplug/info and lifecycle-stop checks; record exact evidence/pins and park only truly
   unavailable hardware states.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | Add `PlayOSControllerInfo`, macros and 5 functions (`playos_input.h`); validation/clamp helpers + evdev/stub backends + separate O_RDWR haptic fd + generation/identity/lazy probe + lifecycle hook (`playos_input_internal.h`, `playos_input.c`, `playos_lifecycle.c`, `backend_evdev.{c,h}`, `backend_stub.{c,h}`); `PLAYOS_INPUT_TEST_HOOKS` seam; new `tests/test_input.c` full test matrix + update `test_device.c`; bump 0.11.0/minor 11 (`CMakeLists.txt` project+target, `playos.h`, `AGENTS.md`). Do not touch legacy `install/`. |
| `playos-init` | Landlock `/dev/input` rule `LL_DEV_RO_DIR` → `LL_DEV_RW_DIR` (`src/security/landlock.c`); extend `tests/host/test_security.c` child Landlock with temp `dev_input` O_RDWR allow check; update `tests/security_selftest.c` input O_RDWR check; run host tests (seccomp may skip in outer sandbox; Landlock must run). No seccomp change. |
| `playos-samples` | Extend `controller-visualizer` with controller info/generation/haptics UI, A/SOUTH bounded pulse (`set_rumble(0.4,0.8,250)`), unsupported UX, stop on BACKGROUND/SUSPEND/TERMINATE; bump manifest `1.0.2`; update README/API surface; build device+desktop. Update `sdk-reference/README.md` + `cloud-demo/README.md` libplayos version notes to 0.11.0. |
| `playos-tools` | `sdk/pkgconfig/playos.pc` 0.11.0; docs: `api-reference.md` (5 new functions + `PlayOSControllerInfo`/macros; required by symbol checker), `cookbook.md` haptics/hotplug snippet + cleanup/lifecycle, `sdk.md` minor 11/lib 0.11.0 + input capability note, `sdl3-porting.md` (raylib/SDL rumble limitation + Landlock `/dev/input` RW correction), `README.md`, `troubleshooting.md`, `cloud-services.md`; update `tools/check-sdk-docs.sh` tokens (`0.11.0`, sample README date, `playos_input_set_rumble`/info/generation symbols + `PlayOSControllerInfo`); run checker + SDK tests. |
| `playos-refdistro` | `br2-external/package/playos-platform-api/playos-platform-api.mk` `0.10.0` → `0.11.0`; `scripts/export-device-profile.py` add 3 capability ids in schema order; `scripts/test-device-profile.sh` stays green; no new sample entry (`controller-visualizer` already built/installed); local `output/ally` rebuild (platform-api, init, samples, device-profile) + `scripts/build-install-kernel.sh ally` + `export-sdk.sh output/ally` for T4/device validation; close-out pins (`PLAYOS_INIT_COMMIT`, `PLAYOS_PLATFORM_API_COMMIT`, `PLAYOS_SAMPLES_COMMIT`, `PLAYOS_TOOLS_COMMIT`, `PLAYOS_REFERENCE_DEVICES_COMMIT`, `PLAYOS_SPEC_COMMIT`); no kernel/defconfig change. |
| `playos-reference-devices` | Add `input.haptics`/`input.hotplug` capabilities to `rog-ally/device-profile.toml` (generic/ultrabook unchanged); add new ids to `fixtures/valid/full.toml`; update `rog-ally/README.md` capability summary/stale S88–S89 note and repo AGENTS profile-status note; run `tools/validate-device-profiles.py` + `--self-test`; pin update via refdistro close-out. |
| `playos-spec` | `platform-api.md` §3/§5.3/§5.10/§5.11 (fix stale input excerpt + document new API/struct/errors + minor 11/0.11.0); `device-profiles.md` capability table/all 18 ids/§10 current version; `security-model.md` `/dev/input` read-write + FF rationale + EC nodes; close-out Result/roadmap. |
| `playos-skills` | Update `references/sdk.md` current stack (minor 11, libplayos 0.11.0, haptics/hotplug API + `controller-visualizer`), `references/raylib.md`/`device-debug.md` if needed (raylib vibration no-op; Landlock input RW), `marketplace.md` libplayos version; refresh installed skill (`scripts/install-skill.sh`); run `scripts/check-repo.sh`. |
| `playos-memorymap` | Close-out STATUS/pins/parked checks (record `playos-skills` commit and `playos-reference-devices` pin). |

No change to `playos-shell`, `playos-compositor`, `playos-runtime`, `playos-marketplace`,
`playos-cloud`, `playos-foundation`, vendored raylib/SDL, `playos-input` service, kernel or
defconfigs.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S124-T1 | Lock spec: `platform-api.md` §3/§5.3/§5.10/§5.11 (sync stale button/reserved excerpt, document exact API/struct/semantics/errors/version), `device-profiles.md` (+3 capability ids, 18-id order, current version), `security-model.md` (`/dev/input` RW + FF rationale/EC nodes) | `playos-spec` | done 2026-12-31 |
| S124-T2 | Implement platform-api: header/types/macros, pure validation/clamp helper, evdev haptics/hotplug/info/generation with O_RDWR haptic fd + O_RDONLY node cache, lifecycle hook in `playos_lifecycle_poll`/`wait`, stub parity, `PLAYOS_INPUT_TEST_HOOKS` scriptable seam; bump 0.11.0/minor 11 (`CMakeLists.txt` project+target, `playos.h`, `AGENTS.md`); add `tests/test_input.c` matrix (clamp/NaN/Inf/duration/zero-stop, ENOTSUP/ENODEV/EIO via fake, generation transitions, info/id/name/caps, repeated set/stop, lifecycle cleanup) and update `test_device.c`; verify stub + evdev builds/CTest zero new warnings | `playos-platform-api` | done 2026-12-31 |
| S124-T3 | Update capabilities/profiles/security: `playos_device.c` 18 ids + named display.info index + probes (`haptics`/`hotplug`/`gyro=0`); schema + exporter + `test-device-profile.sh` lockstep; `playos-reference-devices` rog-ally TOML/README + `full.toml` + validator; `playos-init` Landlock `/dev/input` RW + `test_security`/`security_selftest`; run profile tests/self-test + init host tests | `playos-platform-api`, `playos-refdistro`, `playos-reference-devices`, `playos-init` | done 2026-12-31 |
| S124-T4 | Extend `controller-visualizer` (info/generation/haptics UI, A/SOUTH bounded pulse, unsupported UX, lifecycle stop) + manifest `1.0.2`/README/API surface; rebuild `output/ally` platform-api/init/samples/device-profile + `export-sdk.sh output/ally`; build device+desktop (zero warnings); update tools cookbook/sdl3-porting raylib/SDL haptics guidance; validate on Ally via rebuilt/updated dev image (new init+libplayos 0.11.0+sample): `haptics_supported=1`, bounded pulse+stop, info/generation, lifecycle cleanup, no reserved buttons/raw evdev in game; record HUD/log/screenshot and PERF/frame behavior | `playos-samples`, `playos-tools`, `playos-refdistro`, `playos-spec` | done 2026-12-31 |
| S124-T5 | Docs/checker/skills/tests: tools `api-reference` (new symbols/types/macros), `cookbook`, `sdk`, `README`, troubleshooting/sdl3-porting/cloud-services, `check-sdk-docs.sh` tokens (0.11.0 + README date + new API/type) + `pkgconfig`; `playos-skills` references + installed skill; run platform-api CTest (stub+evdev compile), init CTest (security), profile tests/self-test, SDK tests, sample builds, checker, skills check, `check-sprints`, mdbook | `playos-tools`, `playos-skills`, `playos-platform-api`, `playos-init`, `playos-samples` | done 2026-12-31 |
| S124-T6 | Close-out: Result with host/desktop/Ally evidence + parked checks (hardware/unavailable states), pins (init/platform-api/samples/tools/reference-devices/spec), roadmap/STATUS/MODULES; record skills commit in STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done 2026-12-31 |

---

## Acceptance Criteria (exit)

1. `PlayOSControllerInfo`, the four macros and the five functions exist in
   `playos_input.h` with exact semantics/errors; existing structs/enums (incl.
   `PlayOSControllerState`) unchanged; library version **0.11.0 / `PLAYOS_API_VERSION_MINOR 11`**
   in `CMakeLists.txt` (project+target), `playos.h`, `playos.pc`, `AGENTS.md`, docs,
   `platform-api.md` and refdistro package mk; API 1/SONAME 0 unchanged.
2. Host tests (`tests/test_input.c` + `test_device.c`, stub build and evdev compile) cover
   clamp/NaN/Inf/duration/zero-stop, error codes (`-ENOTSUP`/`-ENODEV`/`-EIO`), stub parity,
   generation increments on connect/disconnect/identity change, info id/name/caps/disconnected
   state, repeated set/stop and lifecycle stop on BACKGROUND/SUSPEND/TERMINATE; no new warnings.
3. Landlock `/dev/input` is read-write in `playos-init/src/security/landlock.c` (no other
   sandbox widening, seccomp unchanged); `security-model.md` updated; `test_security` and
   `security_selftest` cover O_RDWR input access; EC/N-KEY nodes stay root-only and reserved
   buttons stay masked.
4. Capability IDs `input.haptics`/`input.hotplug`/`input.gyro` are in schema/exporter/runtime
   (18 total, schema property order), probes behave as specified (`gyro=0`), required fallback
   is still only `input.basic`+`display.info`, `rog-ally` declares haptics+hotplug, fixtures
   validate, `test-device-profile.sh`/validator pass, and existing profiles stay compatible.
5. `controller-visualizer` 1.0.2 demonstrates capability detection, controller info/generation,
   bounded rumble pulse/stop and unsupported UX; device+desktop builds pass; raylib/SDL source
   and ABI unchanged with explicit direct-API docs.
6. On the Ally (rebuilt/updated dev image carrying new `playos-init`, `libplayos` 0.11.0 and
   sample), `haptics_supported=1`, a bounded rumble pulse occurs and stops, controller
   info/generation reflects connect/disconnect, background/terminate stops rumble, and no
   reserved button or raw evdev access is exposed to the game — or an exact parked hardware
   note if a condition cannot be exercised.
7. Version/docs/checker/skills/spec checks/mdbook pass (`check-sdk-docs.sh` tokens 0.11.0/date/
   new symbols; API reference all new functions; `docs/api-reference` symbol check;
   `platform-api.md` §5.3 aligned with header; `playos-skills` check; `check-sprints` 0
   failures; mdbook build).
8. Result records evidence, parked checks and pins (init, platform-api, samples, tools,
   reference-devices, spec; skills commit in STATUS).

---

## Test Strategy

- **Host platform-api:** `cmake -B build -DPLAYOS_BACKEND=stub -DPLAYOS_BUILD_TESTS=ON &&
  cmake --build build && ctest --test-dir build --output-on-failure` (add `test_input`;
  10/10 baseline before S124); separate `cmake -B build-evdev -DPLAYOS_BACKEND=evdev &&
  cmake --build build-evdev` compile check (zero new warnings). No hardware needed: use
  a scriptable fake backend under `PLAYOS_INPUT_TEST_HOOKS` plus pure clamp/validation tests.
- **Host init:** `cmake -B build -DBUILD_TESTS=ON && cmake --build build && ctest --test-dir
  build --output-on-failure`; `test_security` Landlock child must run (seccomp half may skip
  in outer sandbox; note it); verify `/dev/input` temp dir O_RDWR allowed and other paths
  still denied.
- **Profiles:** `playos-refdistro/scripts/test-device-profile.sh` (schema/exporter drift,
  deterministic exports, fixtures, pin mapping); `playos-reference-devices/tools/
  validate-device-profiles.py --self-test` + profiles; `scripts/check-device-profile.sh
  --profile-id rog-ally --target output/ally/target` after image build.
- **SDK/docs:** `python3 -m unittest discover -s sdk/tests` in `playos-tools`;
  `tools/check-sdk-docs.sh`; `playos-skills/scripts/check-repo.sh`; `check-sprints.sh`;
  `mdbook build`; sample device/desktop builds after `output/ally` rebuild +
  `export-sdk.sh output/ally` (or sibling platform-api for host).
- **On device (ROG Ally):** rebuild `output/ally` with updated `playos-init`, platform-api
  0.11.0 and samples; `scripts/build-install-kernel.sh ally`; create a dev-signed v3 bundle
  and apply it to the inactive slot (`dev-signed`, keep old slot rollback). Deploy/run
  `controller-visualizer` (`playos deploy`/`playos run --profile device` + logs/HUD/
  screenshot): verify `haptics_supported=1`, FF_RUMBLE pulse bound/stop, background/terminate
  cleanup, controller id/name/generation and hotplug (disconnect/reconnect via USB/controller
  if available or parked precisely); verify reserved buttons/EC nodes still inaccessible from
  the game; record frame timings/PERF. Never force unsafe thermal/electrical states.
- **Desktop/emulator:** stub build compiles, reports haptics unsupported/disconnected cleanly;
  no hardware claims; emulator optional/build-only.

---

## Risks

| Risk | Mitigation |
|---|---|
| FF playback blocked by Landlock / O_RDONLY EBADF | Dedicated O_RDWR `haptic_fd`; Landlock `/dev/input` RW + security tests; probe FF_RUMBLE via EVIOCGBIT (check `< 0`); return `-ENOTSUP` cleanly when unavailable. |
| Security widening exposes reserved/EC nodes | Keep EC/N-KEY nodes `root:root 0600`; only `/dev/input` rule changes from RO to RW (matches existing DAC); update `security-model.md` + `test_security`/`security_selftest`; reserved buttons still masked; no seccomp relaxation. |
| Rumble keeps running after background/terminate/disconnect | Bounded kernel replay length + monotonic deadline + lazy stop/erase; lifecycle hook in both poll/wait; sample stop; test fake lifecycle/disconnect paths. |
| Hotplug generation misses events or leaks fds | Lazy discovery/generation transition tracker; close haptic fd/erase effect on stale/disconnect/identity change; keep cached node table; no new sockets/paths; test fake transition matrix. |
| Capability list/index drift across 5 files | Append 3 IDs after existing 15; replace hardcoded display.info index 5 with named constant; schema/exporter/test-device-profile/reference fixtures updated in lockstep; run all profile tests + image check. |
| ABI/version/docs drift | Additive structs/functions only; no existing layout/enum change; bump 0.11.0/minor 11 across CMake/header/pc/AGENTS/refdistro mk/docs/platform-api.md/checker/skills; run all checks + fresh SDK/device builds. |
| Stub/desktop parity regression | Deterministic stub returns (0/-ENOTSUP/0/disconnected); keep existing connected/state behavior; host tests cover; sample shows unsupported cleanly. |
| Device validation blocked by stale init/image | Plan full `make ally-build` (init PID 1 cannot hot-swap) + `build-install-kernel.sh` + v3 bundle update; root-level FF already verified; park only unavailable hardware states precisely. |
| raylib/SDL APIs mislead game devs | Document `SetGamepadVibration` no-op and playos_sdl no rumble; direct libplayos haptics API in cookbook/sdl3-porting; no vendored framework changes. |


---

## Result (2026-12-31)

**Status: done.** Implemented across `playos-platform-api` `620b44e`, `playos-init`
`244a07e`, `playos-samples` `32fc341`, `playos-tools` `7ef179b`, `playos-refdistro`
`c6fa815` + pins, `playos-reference-devices` `c54aa3c`, `playos-spec` `5995862` and
`playos-skills` `42473b4`.

### Evidence

- **Host platform-api:** stub CTest **11/11** (`test_input` new: validation/clamping,
  NaN/±Inf, duration 0 stop, duration clamp, `-ENOTSUP`/`-ENODEV`/`-EIO`, stub parity,
  info id/name/caps/disconnected, generation transitions, lifecycle cleanup;
  `test_device` covers the 18 capability ids, fallback and probes); fresh
  `-DCMAKE_BUILD_TYPE=Release` stub and evdev builds compile with no new warnings;
  C++11 header compile OK; `nm -D` exports the five new symbols, SONAME
  `libplayos.so.0`, library `0.11.0`. `CMakeLists.txt` now declares
  `PLAYOS_BUILD_TESTS` before the test-hook block so Release SDK exports define
  `PLAYOS_INPUT_TEST_HOOKS` consistently.
- **Host init:** CTest **18/18**; `test_security` Landlock child allows a temp
  `/dev/input` node O_RDWR and keeps default-deny; the seccomp half stayed skipped in the
  outer sandbox (no seccomp change).
- **Profiles:** `scripts/test-device-profile.sh` PASS (schema/exporter order,
  deterministic exports, fixtures); `tools/validate-device-profiles.py` + `--self-test`
  pass (3 profiles, 2 valid/6 invalid fixtures).
- **SDK/docs/skills:** SDK unittest **153/153**; `tools/check-sdk-docs.sh` **542/0** (new
  symbols/types/version tokens); `playos-skills/scripts/check-repo.sh` 0 failures +
  installed skill refreshed; `check-sprints.sh` **147/0**; `mdbook build` OK.
- **Sample builds:** `controller-visualizer` 1.0.2 device (musl, NEEDED
  `libplayos.so.0`, references `playos_input_get_controller_info`/
  `playos_input_haptics_supported`/`playos_input_set_rumble`/
  `playos_input_stop_rumble`) and desktop builds pass with zero warnings; desktop Xvfb
  run logged `controller: gen=0 connected=0 id=- name=- caps=0x0 haptics=0` (clean
  unsupported/disconnected UX).
- **ROG Ally (dev image `dev-s124-20261230`, slot a active; slot b S125 rollback):**
  local `make ally-build` (80 MB rootfs; `libplayos.so.0.11.0` with the five symbols;
  `device-profile.json` 18 capabilities, `input.haptics=true`, `input.hotplug=true`;
  shipped `controller-visualizer` manifest 1.0.2), `scripts/build-install-kernel.sh ally`,
  dev-signed v3 bundle `output/ally/images/playos-dev-s124-20261230.playosb` (184 MB
  rootfs+boot) applied over devd (`update applied: active_slot=a
  version=dev-s124-20261230 health=pending` → booted `health=good`). `playos deploy` 1.0.2
  + devd launch logged `controller: gen=1 connected=1 id=0003:045e:028e name=Microsoft
  X-Box 360 pad caps=0x1 haptics=1`; screenshot shows `controller: Microsoft X-Box 360
  pad id=0003:045e:028e gen=1`, `capabilities: 0x1 haptics: supported`, `A: rumble test
  (250 ms)`; `playos-dev profile --seconds 3 --target game` recorded fps avg 119.82,
  p50 8 ms, p95/p99 9 ms, max 21 ms (529 frames). A temporary sandboxed probe (removed
  after the run) logged `info rc=0 connected=1 id=0003:045e:028e caps=0x1 gen=1`,
  `haptics=1`, `set_rumble(0.4,0.8,250)=0`, `stop_rumble=0`,
  `set_rumble(0,0,0)=0`, `set_rumble(-1,2,9000)=0`, `stop_after_clamped=0`,
  `bad_nan=-22`, `event7_open=-1 errno=13` (root:root EC/N-KEY node still EACCES),
  `event6_rdwr_open=24` (gamepad O_RDWR allowed); a terminate run logged
  `lifecycle event=4` (TERMINATE) then `stop_after_lifecycle=0`.
- Generated `output/` payloads, the bundle and the exported SDK are uncommitted.

### Parked checks

- **Physical rumble sensation:** **confirmed 2026-12-31** — a human on the Ally pressed A
  in `controller-visualizer` 1.0.2 (`SetGamepadVibration` path replaced by
  `playos_input_set_rumble(0.4f, 0.8f, 250)`) and the controller rumbled, matching the
  HUD `last: ok (250 ms pulse)` and log `rumble: set(0.4, 0.8, 250) -> 0`.
- **Controller disconnect/reconnect generation on hardware:** the Ally's built-in pad is
  non-removable and the devd virtual gamepad is not the primary controller; generation
  transitions (connect, disconnect, reconnect, identity change) are covered by
  `test_input` and the root-level FF probe. No physical/USB gamepad hotplug was exercised.
- **BACKGROUND/SUSPEND lifecycle delivery live:** TERMINATE was exercised on-device (shared
  `playos__input_on_lifecycle` hook in both poll and wait); BACKGROUND/SUSPEND are covered
  by host tests and the sample calls `playos_input_stop_rumble()` directly.
- **`input.gyro`:** declared/reserved only (probe returns 0; no gyro API in S124).
- **Emulator:** not re-run (build-only/no hardware claims).
