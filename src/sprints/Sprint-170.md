# Sprint 170 — Input Service (remapping, rear buttons, gyro, multi-controller) (optional)

**Goal:** Optional maturity feature: introduce a shared input service so controller remapping profiles, rear/macro buttons, multi-controller assignment and (where hardware supports it) gyro input work consistently across shell, overlay and games, replacing duplicated evdev readers while keeping reserved-button interception in the compositor.

**Primary outcome:** An input-service contract/ADR defines device roles, mapping profiles (`input-profiles-v1`), reserved-button ownership and trust/security; a supervised input service (or agreed shared component) matches devices via the gamepad DB, applies per-profile remaps, exposes rear/macro buttons where kernel exposes them, supports multi-controller assignment and routes input to shell/compositor/libplayos consistently; libplayos gains additive capability/mapping APIs; tests + QEMU/Ally evidence; gyro is implemented if hardware exposes it, otherwise documented/parked.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. **Optional / feature bet** (Phase 4 of Lane V). Touches `playos-init` (service supervision), `playos-compositor` (seat/reserved buttons), `playos-platform-api` (input backend/API additive; ADR/minor bump), `playos-shell` (Controller & Input settings/remap UI), `playos-refdistro` (src/playos-overlay, devd/test hooks), `playos-spec`, `playos-memorymap`. Large refactor; schedule only if prioritized.

**Sequencing:** Optional Phase 4 of Lane V; after S166 (accessibility/input feel polish) and ideally S161 (automated input harness); depends on shipped S13.6 gamepad DB, S124 input capabilities/haptics, S17/S99 input paths, S115 Controller & Input screen. Not required for S159–S168.
---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-compositor playos-platform-api playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-13.6.md`, `Sprint-17.md`, `Sprint-99.md`, `Sprint-115.md`, `Sprint-124.md`, `Sprint-166.md`; `src/platform-api.md`, `src/security-model.md`, `src/runtime-ipc.md`; `playos-platform-api/include/playos/playos_input.h` + `src/backends/backend_evdev.c`; `playos-compositor/src/input.c`; `playos-shell/src/input.c`; `playos-refdistro/src/playos-devd/` (input injection); `playos-memorymap/08-gotchas.md` (G-005, G-010, G-024, G-033).

### State of the world (condensed — still authoritative)

- **Input exists in multiple readers:** the compositor reads evdev (reserved buttons SYSTEM/QUICK_MENU intercepted at the seat, momentary pulses on the Ally; G-010), `libplayos` has evdev/stub backends (`playos_input.h` with controller/haptics/capabilities from S124), shell reads evdev directly for navigation; S13.6 embeds SDL gamepad DB; S99/S124 added hotplug/haptics/capabilities.
- **Missing maturity features:** no unified input service/remap profiles, no rear/macro button mapping (post-MVP), no multi-controller assignment UI/contract, gyro not addressed; haptics/rumble routing exists via libplayos; analog drift requires discrete-input idle policy (G-005).
- **Dev test input:** `playos-dev input` injects a virtual uinput gamepad (dev-only, serialized) and S161 builds a reusable injection harness; production images have no uinput/devd.
- **Constraint:** reserved buttons must remain intercepted at the compositor seat layer and stripped from game-facing input; input service must not bypass the security model or broaden game access to reserved/system buttons.

### Gotchas that will cost hours

- **Reserved-button trust boundary:** SYSTEM/QUICK_MENU interception stays in the compositor seat layer (compositor/libplayos), not delegated to a game-reachable service; any input-service design must preserve stripping/reserved semantics and momentary pulse behavior.
- **Analog drift/idle:** never use raw evdev traffic as an activity/idle signal (G-005); the service must preserve discrete-input counting semantics for idle/reduce-motion features.
- **Hotplug and device identity:** match devices via the SDL gamepad DB/device profiles; evdev node numbers change across boots; don't hardcode `/dev/input/eventN` or `/dev/dri/card0` style paths.
- **ABI discipline:** additive-only libplayos input APIs with ADR/minor bump + symbol tests; keep existing `playos_input` behavior and haptics/capability queries working; games remain sandboxed (input group access rules from S124).
- **Option scope honesty:** if the ADR/implementation cannot keep reserved buttons safe, or a full service is too invasive, scope to remap profiles within existing readers and park multi-controller/gyro explicitly rather than regressing input.
- **Gyro hardware:** don't assume the Ally/IMU exposes gyro via evdev/IIO; probe first and document/park honestly.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 170 — Input Service (remapping, rear buttons, gyro, multi-controller) (optional).

START HERE: read playos-spec/src/sprints/Sprint-170.md, S13.6/S124/S166, security-model/runtime-ipc and the compositor/libplayos/shell input code.

WORK ISOLATED: implement in playos-init, playos-compositor, playos-platform-api (additive), playos-shell, playos-refdistro; close-out S170-T6 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: input-service contract/ADR, supervised input service or agreed shared implementation with device matching/roles/remap profiles/rear-button mapping where available/multi-controller, preserved reserved-button interception, additive libplayos API, shell Controller & Input UI, tests/evidence, gyro probe/park, docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-platform-api status -sb && git -C playos-compositor status -sb && git -C playos-shell status -sb, then read backend_evdev.c, compositor input.c, shell input.c and G-005/G-010/G-024/G-033.
```
---

## Decisions locked

1. **Contract before daemon:** write `input-profiles-v1`/service contract in spec (device roles, profile schema, mapping keys, ownership, IPC/trust, reserved-button rules) and only implement the chosen architecture (supervised service vs shared library/helper).
2. **Reserved buttons stay compositor-enforced:** input service must not expose SYSTEM/QUICK_MENU to games; compositor seat interception and stripping remain authoritative.
3. **Per-profile remapping store:** mappings are profile-scoped (S21 profiles) with defaults per controller type (gamepad DB), reset/validate UI; unknown buttons are ignored safely; hold/edge semantics preserved.
4. **Additive API:** any new libplayos input API is additive (minor bump, symbol tests, backend stub+evdev) and keeps existing behavior; haptics routing/capabilities continue working.
5. **Hardware honesty:** rear/macro buttons and gyro are platform-specific; probe/implement where kernel exposes them, otherwise document/park with evidence; dev injection remains test-only.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Supervise input service if chosen (socket permissions, Landlock/seccomp/service unit); tests/docs. |
| `playos-compositor` | Seat/input integration with service or remap layer while keeping reserved-button interception; tests. |
| `playos-platform-api` | Input backend integration + additive mapping/capability APIs; stub+evdev backends; ADR/minor bump/tests. |
| `playos-shell` | Controller & Input settings: controller list/assignment, remap/profile editor, rear-button mapping (if available), validation/reset; strings for S166; tests. |
| `playos-refdistro` | Overlay/devd input hooks, device test scripts/evidence, docs; dev-only injection stays out of production. |
| `playos-spec` | Input service/remap contract + ADR; Sprint 170 Result. |
| `playos-memorymap` | MODULES/GOTCHAS/STATUS updates + pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S170-T1 | Input-service contract + ADR: architecture choice (supervised daemon vs shared layer), device matching/roles, remap profile schema, reserved-button ownership, IPC/trust/permissions | `playos-spec` | not started |
| S170-T2 | Implement input service/shared component: evdev ownership/virtual devices, hotplug/device identity, multi-controller assignment, supervised integration (test-only injection separated) | `playos-init, playos-refdistro` | not started |
| S170-T3 | Remap profiles + rear/macro buttons: per-profile mapping store, defaults from gamepad DB, rear-button support where kernel exposes, validation/UI in Controller & Input | `playos-platform-api, playos-shell` | not started |
| S170-T4 | Integrate compositor/libplayos/shell: keep reserved-button interception + haptics/capabilities, additive libplayos API (minor bump/ADR/tests), OSK/shell input unaffected | `playos-compositor, playos-platform-api` | not started |
| S170-T5 | Gyro probe + tests/evidence: probe hardware path, implement if feasible or document/park; QEMU/devd injection tests + Ally evidence or parked | `playos-refdistro, playos-memorymap` | not started |
| S170-T6 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. An accepted contract/ADR defines the input service/layer, device roles, `input-profiles-v1` mapping schema, multi-controller assignment, reserved-button ownership and trust/IPC rules.
2. Controller remapping works per profile and persists; multi-controller assignment works; rear/macro buttons are mapped where the platform exposes them (or explicitly parked); reserved buttons remain compositor-enforced and hidden from games.
3. Existing libplayos input/haptics/capability behavior is preserved (tests); any new API is additive with ADR/minor bump/symbol tests; sandbox/input permissions unchanged or tightened.
4. Injection-based tests (dev-only) and QEMU/Ally evidence cover mapping/multi-controller/hotplug; gyro is implemented or honestly parked; docs/spec/STATUS/MODULES/Result updated.
5. No regression to S166 accessibility/input feel or game input latency; production images remain free of dev-only test input.

## Test Strategy

- **Host:** libplayos backend tests with virtual/stub devices, mapping/profile parsing tests, shell settings tests, compositor input unit tests, symbol/ABI tests.
- **QEMU/devd:** virtual uinput gamepad injection for remap/multi-controller/hotplug flows (S161 harness); shell UI screenshots.
- **On device (ROG Ally):** physical controller remap, rear/macro buttons, multi-controller, haptics feel, gyro probe — recorded or parked; honest hardware evidence.

## Risks
| Risk | Mitigation |
|---|---|
| Refactor regresses input/latency or reserved buttons | Contract/ADR first; keep compositor interception authoritative; extensive host + injection tests; staged rollout behind service availability |
| Device/permission security mistakes | Follow trust model, socket permissions, Landlock/seccomp; no game-facing reserved/system access; security review |
| Hardware differences (rear buttons/gyro) | Probe and document; implement where exposed; park honestly otherwise |
| ABI break | Additive-only API, minor bump, symbol tests, keep stub/evdev behavior compatible |

## Result

Not yet — filled at close-out.
