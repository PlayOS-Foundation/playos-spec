# Sprint 169 — Dedicated Audio Service (optional)

**Goal:** Optional maturity feature: introduce a small audio service/mixer so shell/overlay sounds can mix over game audio, expose per-application volume, and provide the decision path for Bluetooth audio (A2DP) — replacing ALSA exclusivity without breaking the public audio API.

**Primary outcome:** An ADR selects and documents the audio stack; a supervised audio service (or in-process mixer layer where the ADR chooses it) mixes shell/overlay sound effects with game audio, exposes additive per-app volume/mute controls via libplayos, keeps game audio working offline and on existing samples, and documents/parks BT A2DP status; host/QEMU (and Ally where possible) evidence plus docs/Result.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. **Optional / feature bet** (Phase 4 of Lane V). Touches `playos-refdistro` (Buildroot packages/kernel/audio configs, service supervision), `playos-init` (service supervision/socket permissions), `playos-platform-api` (`playos_audio.h` additive; ADR/minor version), `playos-shell`/`playos-refdistro/src/playos-overlay` (sound output), `playos-spec` (audio contract/ADR), `playos-memorymap`. May be scheduled only if funded/prioritized; S165's audio decision feeds its scope.

**Sequencing:** Optional Phase 4 of Lane V; after S165 (audio-mixing decision/ADR) and S166/S167; depends on shipped S8 audio (`playos_audio.h` control only), S12 sandbox/audio group, S99 Bluetooth; no dependency on S159–S164 except general maturity.
---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-platform-api playos-shell playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-8.md`, `Sprint-99.md`, `Sprint-165.md`; `src/post-mvp.md` (Dedicated Audio Service), `src/platform-api.md`, `src/security-model.md`; `playos-platform-api/include/playos/playos_audio.h`; `playos-refdistro/br2-external/` audio packages/kernel configs; `playos-init/src/audio_debug.c`, `main.c`; `playos-shell/src/` sound code; `playos-refdistro/src/playos-overlay/`; `playos-memorymap/08-gotchas.md` G-013.

### State of the world (condensed — still authoritative)

- **Audio today:** games use ALSA directly through raylib/miniaudio; shell/overlay sounds are limited and can conflict with game PCM (G-013); `playos_audio.h` is control/augmentation only (no mixing/volume model); S8 verified ALSA output and suspend/resume audio handling partially.
- **Bluetooth audio:** BlueZ minimal config (S99) has no A2DP profile/audio service; BT gamepad/input only; post-MVP notes list Dedicated Audio Service with PipeWire or a custom lightweight mixer and BT A2DP as Tier 2.
- **Constraints:** musl/Buildroot static-friendly environment; init is static; sandbox groups include `audio`; audio service would need a documented trusted IPC/permissions model and supervision by init; no D-Bus except approved private trusted buses.

### Gotchas that will cost hours

- **Do not break game audio:** existing games/harness use ALSA directly; a service that seizes the PCM must preserve working audio for all samples and document the mixer/ALSA plugin strategy (e.g., ALSA `dmix`/plugin vs PipeWire graph) with fallback to direct ALSA if the service is absent.
- **ABI discipline:** any new libplayos audio API is additive with `PLAYOS_API_VERSION_MINOR` bump + ADR + symbol tests; `playos_audio.h` semantics/error model must be specified before coding.
- **musl/Buildroot constraints:** PipeWire/WirePlumber pulls many deps (systemd/dbus libs often); evaluate alternatives in the ADR (custom ALSA mixer daemon, tiny PCM mix service) with image size/security impact before committing.
- **Sandbox/trust:** audio devices are in the `audio` group for games; the service/socket permissions must follow security-model trust zones and never let games control other apps' streams or shell volume unexpectedly.
- **No audio device in QEMU/CI:** host tests use ALSA null/dummy or mock mixer; don't gate on hardware audio quality; record human listening on the Ally as parked/device evidence.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 169 — Dedicated Audio Service (optional).

START HERE: read playos-spec/src/sprints/Sprint-169.md, Sprint-165.md (audio decision), S8/S99, platform-api audio header and refdistro audio/build configs.

WORK ISOLATED: implement in playos-refdistro, playos-init, playos-platform-api (additive only) and playos-shell/overlay; close-out S169-T5 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: ADR/stack decision, supervised audio service/mixer (or chosen layer) mixing shell/overlay sounds with game audio + per-app volume via additive libplayos API, sample/game compatibility + tests/evidence, BT A2DP assessment/parked status, docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C playos-platform-api status -sb && git -C playos-init status -sb, then read G-013, audio header and Buildroot audio configs.
```
---

## Decisions locked

1. **ADR first:** choose the smallest workable stack for musl/Buildroot (custom ALSA mixer/PCM service vs PipeWire/WirePlumber) with image-size, dependency, security and ABI analysis; only start implementation after the ADR is accepted in-spec.
2. **Compatibility rule:** default path preserves direct ALSA for games if the service is unavailable; service-backed mixing is capability-negotiated and must keep all existing samples audible.
3. **API shape:** additive per-app volume/mute + service availability/status in `playos_audio.h` (minor bump); no change to existing symbols; document default volume/mixing rules.
4. **Scope:** shell/overlay SFX mixing + per-app volume are in scope; BT A2DP is assessed and implemented only if the chosen stack supports it cleanly, otherwise documented and parked.
5. **Trust boundary:** service socket/permissions follow the trusted-zone model; games get only their own stream/volume controls, never global mixer authority.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | ADR-chosen audio package/config changes (Buildroot defconfigs/fragments), service supervision unit/init integration, overlay/shell sound wiring, tests/fixtures. |
| `playos-init` | Supervisor/service spawn + socket permissions if a daemon is chosen; logging/health; tests. |
| `playos-platform-api` | Additive audio API (per-app volume/status) + stub/device backends + tests + ADR/minor bump. |
| `playos-shell` | Route shell/overlay sounds through the audio path; respect volume/mute settings/API; tests. |
| `playos-spec` | Audio ADR/contract (mixer/service/volume/BT decision) + Sprint 169 Result. |
| `playos-memorymap` | STATUS/MODULES/GOTCHAS updates (G-013 resolution) + Result pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S169-T1 | Audio architecture ADR + spec contract: stack choice (dependencies/musl/size/security), mixer/volume/fallback semantics, BT A2DP assessment | `playos-spec` | not started |
| S169-T2 | Implement supervised audio service/mixer (or chosen in-process layer) with trusted IPC/permissions, init supervision, Buildroot integration | `playos-refdistro, playos-init` | not started |
| S169-T3 | Additive libplayos audio API + shell/overlay sound routing + per-app volume/mute settings; compatibility with direct-ALSA games/samples | `playos-platform-api, playos-shell` | not started |
| S169-T4 | Tests + evidence: host/QEMU audio fixtures (null/dummy backend), sample playback checks, Ally listening/hardware evidence or parked | `playos-refdistro, playos-memorymap` | not started |
| S169-T5 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. An accepted ADR/contract documents the audio service/mixer stack, dependency/size/security analysis, fallback rules and BT A2DP decision before implementation lands.
2. Shell/overlay sounds mix over running game audio and per-app volume/mute works via additive libplayos API; existing samples still play audio (host/QEMU + recorded device check).
3. Service supervision/permissions follow the trust model; no new D-Bus/daemon violates security-model constraints; tests cover service absent/present fallback.
4. New libplayos symbols are additive with ADR + minor version bump + symbol tests; docs/spec/STATUS/Result updated; BT A2DP implemented or explicitly parked.
5. Optional scope honesty: if ADR rejects the feature or funding blocked, the sprint reports that outcome with evidence rather than partial unshipped code.

## Test Strategy

- **Host:** platform-api stub/device build tests, mixer/volume unit tests with null/dummy ALSA, shell sound-routing tests, symbol/ABI checks, Python/C SDK tests.
- **QEMU:** boot with audio service present/absent, sample playback smoke (dummy audio), fallback behavior.
- **On device (ROG Ally):** listening/quality and BT A2DP hardware checks recorded as human evidence or parked.

## Risks
| Risk | Mitigation |
|---|---|
| Large dependency footprint for PipeWire | ADR evaluates lightweight alternatives; opt-in package/feature flag and size budget |
| Breaking existing game audio | Fallback to direct ALSA when service absent; compatibility tests with existing samples; ADR defines negotiation |
| ABI/permission mistakes | Additive API + symbol tests; trusted socket permissions and game-scoped controls; security review |
| No CI audio hardware | Dummy/null backend tests + device evidence honesty; don't claim audio quality from CI |

## Result

Not yet — filled at close-out.
