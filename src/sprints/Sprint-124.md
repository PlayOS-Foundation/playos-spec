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

**Status:** 🟡 Specified (2026-12-28) — implementation not started.

**Sequencing:** Requires S57/S88 (renderer-agnostic SDK + device profile API), S106
(SDL3 bridge), S89 (device profile consumers); touches `playos-platform-api`,
`playos-samples`, `playos-tools` (docs/bridge), `playos-refdistro` (reference device
profiles/capabilities if needed), `playos-spec`, `playos-memorymap`. Additive libplayos
minor bump; no SONAME break.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-platform-api playos-samples playos-tools playos-spec playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: `playos-spec/src/platform-api.md` (§2 ABI, §5.3 Input), `playos-spec/src/security-model.md`,
`playos-spec/src/device-profiles.md`, `playos-platform-api/include/playos/playos_input.h`,
`include/playos/playos_device.h`, `src/playos_input.c`, `src/backends/backend_evdev.c`,
`src/backends/backend_stub.c`, `playos-samples/controller-visualizer/`,
`playos-spec/src/sprints/Sprint-88.md`, `Sprint-89.md`, and
`playos-refdistro/br2-external/board/common/rootfs-overlay/usr/share/playos/`.

### State of the world (condensed — still authoritative)

- `playos_input.h` exposes only `touch_supported`, `get_touch_state`,
  `controller_connected`, `get_controller_state` (`PlayOSControllerState` + button/axis
  enums), plus OSK text APIs. There is **no haptics/rumble, hotplug generation, controller
  identity or gyro API**; reserved buttons (`SYSTEM`, `QUICK_MENU`, `POWER`) are never
  delivered to games.
- `playos_device.h` exposes profile id/name/hash, capability probing
  (`playos_device_has_capability/supported/probed`), input action/alias lookup and display
  defaults. Device profiles are JSON under `/usr/share/playos/device-profile.json`; the
  built-in fallback only declares `input.basic` and `display.info`.
- Backends: evdev on device (opens gamepad evdev devices; games have supplementary group
  `input`), stub on host/desktop. Landlock/seccomp rules live in
  `playos-init/src/security/`; games are uid/gid 1001; never add raw device paths casually.
- `playos-samples/controller-visualizer` draws controller state; SDK templates link raylib/
  SDL3 and use `playos_sdl` bridge; no haptics test exists.
- `PLAYOS_API_VERSION` is 1; library is 0.9.0/minor 9. New public functions/structs/types
  are additive minor changes; existing enum values may only be appended and existing struct
  layouts must not change.

### Gotchas that will cost hours

- **Do not deliver reserved buttons or expose raw evdev.** Any haptics implementation must
  stay behind `libplayos`; games must not read `/dev/input` or `/sys` directly for this.
- **Haptics are best-effort and must be bounded.** Clamp intensities 0..1 and duration to a
  bounded max; stop on foreground loss/suspend/terminate; unsupported devices return a typed
  negative error, not a crash. Do not block the render loop.
- **Check the security allowlist.** If force-feedback requires opening a device/ioctl not
  already allowed by the game sandbox, update `landlock.c`/seccomp data-driven rules **only**
  with a matching spec and security test; never broaden paths just for a demo.
- **Hotplug is observed without new private sockets.** Use the existing evdev discovery /
  capability machinery; expose a monotonic generation/info snapshot rather than leaking
  path/fd ownership. Keep `PlayOSControllerState` layout unchanged.
- **Stub/desktop parity matters.** `PLAYOS_BACKEND=stub` builds and host tests must compile
  and return unsupported/no-op values; device-only hardware checks belong in Ally evidence,
  not host CI.
- **ABI:** follow `platform-api.md` additive rules, bump `PLAYOS_API_VERSION_MINOR` and
  library/pkg-config version, update `platform-api` docs and SDK docs; no renames/removals.
- **Device profile capability IDs** must be documented and validated by the profile
  exporter/tests; unknown IDs return 0 via the existing API.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 124 — Gamepad Haptics, Hotplug and Input Capabilities.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-124.md,
playos-spec/src/platform-api.md, security-model.md and device-profiles.md; read
playos-platform-api/include/playos/playos_input.h, playos_device.h, src/playos_input.c,
src/backends/, playos-samples/controller-visualizer and Sprint-88/89.

WORK ISOLATED: implement the additive API in playos-platform-api, sample/docs in
playos-samples/playos-tools, profile/package support in playos-refdistro and spec docs.
Close-out S124-T6 is coordinator-owned; do not do it. Do not change reserved-button policy,
touch/text APIs or existing struct layouts.

DELIVERABLE: additive haptics/hotplug/controller-info APIs with evdev + stub backends,
validation and bounded duration/foreground cleanup, capability/profile gating and tests,
a sample demonstrating rumble/hotplug/capability detection, docs and a live Ally evidence
path (or explicit parked hardware check if unavailable).

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-platform-api status -sb && git -C playos-platform-api log --oneline -3,
then read the headers/backends/security allowlist. Commit per task. Run platform-api host
tests (stub/evdev), sample device builds, doc checks and spec checks before finishing.
```

---

## Decisions locked

1. **Additive API draft (final names/signatures documented in `platform-api.md` in T1):**
   - `int playos_input_haptics_supported(void);`
   - `int playos_input_set_rumble(float low, float high, uint32_t duration_ms);`
   - `int playos_input_stop_rumble(void);`
   - `uint32_t playos_input_controller_generation(void);`
   - `int playos_input_get_controller_info(PlayOSControllerInfo *out);`
   `PlayOSControllerInfo` is a new fixed-size struct (connected flag, id/name strings,
   capability bitmask/generation) with no changes to existing structs/enums; all new
   symbols are additive.
2. **Semantics:** rumble returns `0` accepted, `-ENOTSUP` unsupported, `-EINVAL` bad
   values, `-EAGAIN`/negative errno if busy; intensities clamp to 0..1, duration clamps to
   a documented maximum (e.g. 5 s) and zero stops; foreground-only or documented policy;
   background/suspend/terminate stops active rumble. Stub backend returns `-ENOTSUP` and
   generation 0/1 deterministically.
3. **Capabilities:** add documented IDs `input.haptics`, `input.hotplug`, `input.gyro`
   (declared/probed via the existing profile API); the Ally profile declares supported
   values where hardware/probe allows, generic fallback remains baseline. No schema break
   for existing profiles; update validator/docs/reference device profiles.
4. **Input scope:** hotplug generation covers primary controller connect/disconnect and
   identity changes; full multi-controller assignment/remapping/gyro input API is out of
   scope (future `playos-input` service as noted in `ideas.md`). Reserved buttons remain
   hidden.
5. **Bridge/sample:** raylib/SDL3 integration is a documented bridge/sample path, not a
   change to framework ABIs; `controller-visualizer` or a new `haptics-demo` sample shows
   capability check, rumble pulse, hotplug state and cleanup.
6. **Security:** reuse existing input permissions; any new Landlock/seccomp rule requires
   an explicit spec update + `test_security`/host test and remains default-deny.

---

## Design

```c
PlayOSControllerInfo info;
if (playos_input_get_controller_info(&info) == 0 && info.connected)
    playos_input_set_rumble(0.4f, 0.8f, 250);
/* called once per frame or on generation change */
uint32_t gen = playos_input_controller_generation();
```

`playos_input_get_controller_info` reads the existing discovered evdev device metadata and
capability probe; `set_rumble` uses evdev force-feedback where available and always stops
after the bounded duration or on lifecycle loss. Game-side calls are explicit and bounded;
no background thread is required.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-platform-api` | Additive header/symbols/struct, evdev/stub implementations, validation, capability tests, version bump/docs; keep ABI v1. |
| `playos-samples` | Add/update haptics/hotplug demo or extend controller-visualizer; manifest/icon/docs; device evidence. |
| `playos-tools` | Update SDK docs (`sdk.md`, graphics/raylib notes), checker/tests, optional C++ header compile check. |
| `playos-refdistro` | Device profile capability declarations/validator updates if needed; package pins/image assertion only if profiles/daemon change; no kernel change expected. |
| `playos-spec` | `platform-api.md` §5.3, `device-profiles.md` capabilities, `security-model.md` if allowlist changes, close-out Result/roadmap. |
| `playos-memorymap` | Close-out STATUS/MODULES/pins. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S124-T1 | Specify exact additive APIs/structs/semantics, capability IDs and ABI/version changes in `platform-api.md`/`device-profiles.md`; add compile/ABI tests | `playos-spec`, `playos-platform-api` | not started |
| S124-T2 | Implement evdev haptics/hotplug/controller-info with bounded cleanup and stub parity; host tests and validation | `playos-platform-api` | not started |
| S124-T3 | Update device profile capability declarations/validation and reference-device profiles; ensure Generic fallback semantics | `playos-refdistro` | not started |
| S124-T4 | Add/update sample + raylib/SDL3 bridge guidance and cleanup/background behavior; build all profiles | `playos-samples`, `playos-tools` | not started |
| S124-T5 | Add SDK/docs/tests/checker updates and skill references; verify security/Landlock tests | `playos-tools`, `playos-skills`, `playos-spec` | not started |
| S124-T6 | Close-out: Result with host/Ally evidence or parked hardware check, pins, roadmap/STATUS/MODULES | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos-platform-api` builds on host with stub and device backends; new APIs have host
   tests for validation, clamping, unsupported/error paths, generation changes and
   foreground/cleanup semantics; `PLAYOS_API_VERSION` stays 1 and existing struct layouts
   are unchanged.
2. On-device Ally (or explicit parked note) shows `haptics_supported=1` where hardware
   allows, a sample triggers a bounded rumble pulse and stops it, and hotplug/controller
   info reflects connected/disconnected state without touching reserved buttons or raw
   evdev from the game.
3. Device profile/validator tests pass; generic/desktop profiles report unsupported/no-op
   cleanly; no sandbox weakening unless documented/security-tested.
4. SDK templates/samples device builds, doc checker, spec checks and mdbook pass.
5. Result records evidence, any parked hardware check (e.g. Ally FF support) and pins.

---

## Test Strategy

- **Host:** platform-api CTest (validation, clamp, stub, capability/profile tests); sample
  compile; optional fake evdev unit test for generation/cleanup.
- **On device (ROG Ally):** run sample with haptics pulse/hotplug; confirm no lifecycle
  hang, no reserved-button delivery regression and clean stop on background/terminate.
  If no hardware force-feedback path exists, record exact parked check rather than claim.
- **Desktop:** stub build shows unsupported UX and compiles; no hardware claim.
---

## Risks

| Risk | Mitigation |
|---|---|
| Force-feedback ioctl/device access blocked by Landlock/seccomp | Probe early; add only a minimal documented rule with security tests, otherwise document unsupported and fallback. |
| Rumble continues after game backgrounds/terminates | Always stop on lifecycle changes and bounded duration; test cleanup in evdev/stub paths. |
| ABI/version churn breaks SDK consumers | Additive symbols/structs only, no existing layout/enum change; bump minor and run all SDK/sample builds. |
| Hotplug polling misses events or leaks fds | Use existing discovery lifecycle, expose snapshot/generation, close fds and test reconnect paths. |
| Device-specific behavior overclaimed on desktop | Capability API gates; sample shows unsupported UI; hardware evidence recorded separately. |
