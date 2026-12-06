# Sprint 41 — Dev Companion: Device Control Ops

**Goal:** Let `playos-dev` drive the console's state without a controller, a UI walk or an ad-hoc socket client: display policy, shell configuration, game launch/terminate, A/B slot state and filtered logs.

**Primary outcome:** `playos-dev display`, `config`, `games`, `slots` and `logs --grep/--level/--since-boot` work against the Ally; display changes apply live, config changes report `restart_required`, games launch/terminate through init, and slots report `boot.json` truthfully.

**Status:** ✅ Done (2026-12-06) — implemented, hot-swapped and exercised on the Ally; `slots rollback` parked as destructive.

**Sequencing:** Builds on [Sprint 30](Sprint-30.md) (devd/CLI), [Sprint 31](Sprint-31.md) (`update`/`reboot`, control-socket client) and [Sprint 40](Sprint-40.md) (HDMI policy). No kernel change. Touches `playos-refdistro` (devd), `playos-tools` (CLI/MCP) and `playos-spec`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read `playos-refdistro/src/playos-devd/main.c` (ops, `upload_*`, the S31 control
client), `playos-tools/tools/playos-dev/playos_dev.py` (Client/argparse) and
`playos-shell/src/settings.c` (keys/validation), plus `playos-init/ipc/ipc.h`.

### State of the world (condensed — still authoritative)

- devd ops today: `doctor`, `status`, `push_*` (`binary`/`assets_tar`/`update_bundle`),
  `hotswap`, `rollback`, `restart shell|overlay`, `screenshot`, `download`, `logs`
  tail/follow/stop, `bench`, `update`, `reboot`. Single-threaded, 2 clients, one upload.
- devd is root; the control socket is `SOCK_SEQPACKET` with native-LE magic
  `0x504C4F53`; S31 already has a working client and boot.json reader.
- Shell settings are one atomic JSON store at `/data/config/settings.json` (S37),
  owned by the shell; the shell does **not** watch it — it applies on start and flushes
  after changes. Keys: `theme`, `accent`, `status_bar`, `hdmi_mode`, `screenshot`,
  `reduce_motion`, `ui_sounds`, `favorites`.
- The compositor polls `/data/config/hdmi-mode` once per second (S40); writing that file
  is enough for the display policy to apply live.
- Games: `LaunchGame` / `TerminateGame` on `/run/playos/control.sock`; init rejects a
  second launch; manifests live at `/data/games/<id>/manifest.json`.
- `/EFI/playos/boot.json` is init-owned; read it, never write it. `RollbackSlot` exists;
  `mark-good` is only driven by shell readiness.
- devd logs are `/data/log/*.log`; `logs` returns raw lines with no filtering.

### Gotchas that will cost hours

- **Do not write `settings.json` behind the shell's back.** Write tmp+rename, then
  return `restart_required`; the shell may flush over you otherwise.
- **Do not commit display/output state from devd.** Only the policy file; the
  compositor owns commits and the output lifecycle.
- **Do not write `boot.json` or the A/B slots.** Use `RollbackSlot` if anything.
- **Game launch needs a valid manifest path and ID.** Reuse the trusted client shape
  from S31; validate `game_id` before building a path.
- **One update/launch at a time.** devd is single-threaded; the ops block the loop.
- **Config values must match settings.c's lists** (`blue/dark/high-contrast/oled/
  midnight`, `auto/blue/teal/amber/violet`, `full/compact/off`, `mirror/external`).

---

## Paste-ready agent prompt

```text
You are implementing Sprint 41 — Dev Companion Device Control Ops.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-41.md, then
playos-refdistro/src/playos-devd/main.c, playos-tools/tools/playos-dev/playos_dev.py,
playos-shell/src/settings.c and playos-init/ipc/ipc.h.

DELIVERABLE: devd/CLI/MCP ops `display`, `config`, `games`, `slots`, and log filters.
Display reads DRM sysfs and writes /data/config/hdmi-mode atomically; config validates
the S37 keys and writes settings.json tmp+rename (restart_required); games wrap
LaunchGame/TerminateGame and list manifests; slots read boot.json and expose rollback;
logs filter by level/grep/since-boot. No writes to boot.json or A/B slots.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb &&
git -C playos-tools status -sb. Commit per task; run devd CTest and CLI unittest.
```

---

## Decisions locked

1. **Display = sysfs + policy file.** `display` reads `/sys/class/drm/card*/status` and
   the mode file; `display set mirror|external` writes `/data/config/hdmi-mode` atomically.
   No compositor IPC.
2. **Config = validated store writes.** Allow `theme`, `accent`, `hdmi_mode`,
   `status_bar`, `screenshot`, `reduce_motion`, `ui_sounds`; validate against the same
   value lists as `settings.c`; write tmp+rename; return `restart_required` except for
   `hdmi_mode`, which the compositor polls live.
3. **Games = init IPC.** `games list` reads manifests; `games launch <id>` sends
   `LaunchGame`; `games terminate` sends `TerminateGame`; never kill PIDs.
4. **Slots = read + init rollback.** `slots` returns active slot, per-slot version/
   health/count; `slots rollback` uses `RollbackSlot`. No mark-good.
5. **Logs filter server-side** for tail and follow: `level`, `grep` (literal), `since_boot`
   (lines after the last "entering main loop" when present), merged sources optional.
6. **Dev-only, same limits.** Keep the S30/S31 security model; add the new ops to
   `hello` capabilities and the production-absence expectations.

---

## Design

### Protocol additions

| Op | Args | Result |
|---|---|---|
| `display` | `{}` | `{"outputs":[{"name":"eDP-1","status":"connected","internal":true}],"mode":"mirror"}` |
| `display_set` | `{"mode":"mirror"\|"external"}` | `{"mode":"external","restart_required":false}` |
| `config` | `{}` | current validated settings (no favorites by default) |
| `config_set` | `{"key":"theme","value":"midnight"}` | `{"key":...,"value":...,"restart_required":true}` |
| `games` | `{}` | `{"games":[{"id","name","version","running":bool}]}` |
| `games_launch` | `{"id":"local.galaga"}` | LaunchGameAck passthrough |
| `games_terminate` | `{}` | TerminateGameAck passthrough |
| `slots` | `{}` | boot.json projection |
| `slots_rollback` | `{}` | `{"active_slot":"a"}` |
| `logs` | `{"source","mode","level","grep","since_boot","lines"}` | lines |

### CLI/MCP

`playos-dev display [set mirror|external]`, `config [get|set key value]`,
`games [list|launch ID|terminate]`, `slots [rollback]`, `logs --level --grep --since-boot`.
MCP tools: `dev_display`, `dev_config`, `dev_games`, `dev_slots`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | devd ops/capabilities, sysfs+policy file, settings writer/validators, game IPC, boot.json reader, log filters, tests |
| `playos-tools` | CLI commands + MCP tools, JSON/text output, tests |
| `playos-spec` | this sprint, protocol doc §5.13–§5.17, roadmap/SUMMARY |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S41-T1 | `display` / `display_set`: DRM sysfs + atomic `/data/config/hdmi-mode` | `playos-refdistro` | done — sysfs outputs + atomic policy; `display`/`config set hdmi_mode` verified live |
| S41-T2 | `config` / `config_set`: validators, tmp+rename, `restart_required` | `playos-refdistro` | done — validators, tmp+rename, `restart_required`; invalid value → `bad_request` |
| S41-T3 | `games` list/launch/terminate via control.sock; manifest scan | `playos-refdistro` | done — list/launch/terminate verified with a shipped sample |
| S41-T4 | `slots` read + `RollbackSlot`; never write boot.json | `playos-refdistro` | done — `slots` read verified; `slots_rollback` parked (reboots/flips slot) |
| S41-T5 | Log filters (`level`, `grep`, `since_boot`, merged) for tail/follow | `playos-refdistro` | done — `grep`/`level`/`since_boot` verified for tail |
| S41-T6 | CLI/MCP commands, capabilities, protocol doc, tests | `playos-tools`, `playos-spec` | done — CLI/MCP, capabilities, protocol §5.13–5.21; tests pass |
| S41-T7 | On-device acceptance + close-out | device, docs | done — device evidence below; rollback parked |

---

## Acceptance Criteria (exit)

1. `playos-dev display` lists eDP-1 and any external connector with status and internal/external role; `display external` writes the policy (compositor applies within ~1 s when a monitor is attached) and `mirror` restores it.
2. `config set theme midnight` writes the store, returns `restart_required`, and the theme is active after `restart shell`; `config set hdmi_mode external` applies without a restart.
3. Invalid keys/values return `bad_request` and leave the store untouched.
4. `games list` shows `local.galaga` (and the samples) with running state; `games launch local.galaga` starts it, `games terminate` stops it; a second launch reports `game_running`.
5. `slots` matches `/EFI/playos/boot.json`; `slots rollback` flips the active slot through init without devd writing boot.json.
6. `logs shell --grep playtime --level WARN --since-boot` filters correctly for tail and follow; no unbounded buffering.
7. devd CTest and CLI unit tests pass; the new ops appear in `hello` capabilities and the production-absence check still passes.

---

## Test Strategy

- **Host:** devd CTest (validators, path rules, filter parser), CLI unittest.
- **Device:** apply the S31 image, run each op; capture display/screenshot evidence for mirror/external; launch/terminate Galaga.
- **Negative:** invalid config key/value, launch while running, rollback with no other slot.

---

## Risks

| Risk | Mitigation |
|---|---|
| settings.json race with the shell | tmp+rename + `restart_required`; document; test a flush during write |
| Display mode file misused | Validate enum, atomic write; compositor remains the only committer |
| Game launch path injection | Validate ID/name chars; fixed `/data/games/<id>/manifest.json` |
| Log filter cost on huge files | Bounded tail window; reject oversized grep; cap follow line rate |
| New ops leak to production | Capabilities only on devd; absence check unchanged |

---

## Result

**Closed:** 2026-12-06 — devd/CLI/MCP ops verified on the Ally.

Shipped:

- `display` / `display_set` (DRM sysfs + atomic `/data/config/hdmi-mode`).
- `config` / `config_set` with the S37 value lists, tmp+rename store write and
  `restart_required` (except `hdmi_mode`, which is projected live).
- `games` / `games_launch` / `games_terminate` over the trusted control socket.
- `slots` (boot.json projection) and `slots_rollback` (init `RollbackSlot`).
- Server-side `logs` filters: `level`, `grep`, `since_boot` for tail and follow.
- CLI commands + MCP tools + protocol §5.13–§5.21.

Device evidence (Ally `192.168.0.115`, devd hot-swapped, image pre-S41):

- `display` listed eDP-1 (connected/internal) and the DP connectors, `mode:"mirror"`;
  `config set hdmi_mode external` made `display` report `mode:"external"` immediately,
  and `mirror` restored it.
- `config` returned the live store (theme midnight, status_bar off, hdmi_mode mirror);
  `theme dark`/`blue` returned `restart_required:true`; `theme pink` returned
  `bad_request` without touching the store.
- `games` listed the shipped samples; `games launch com.playos.sample-bullet-hell`
  returned the PID, `running:true`; a second launch returned `game_running`;
  `games terminate` returned `terminated:true`; an idle terminate returned `not_running`.
- `slots` showed active `a`, slot a `0.1.0/good`, slot b `empty` (fresh install).
- `logs shell --grep playtime`, `--level info` and `--since-boot` filtered correctly.
- devd host tests pass (upload/control/boot-state validators); CLI unittest pass.

Parked / notes:

- `slots rollback` was not exercised: it flips the boot slot and reboots. Verify on a
  disposable device or with a USB recovery prepared.
- `enabled`/`scale` are not exposed by sysfs, so `display` omits them; the policy mode
  and connector status are the observable truth.
- The running image predates S41; devd was deployed via bind mount. A rebuilt dev image
  is needed for persistence.
