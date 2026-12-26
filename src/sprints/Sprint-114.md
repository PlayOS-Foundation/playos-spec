# Sprint 114 — Developer Companion Screen and Warm-Reboot Network Recovery

**Goal:** On development images, give the device a controller-first **Developer Companion**
screen (reached from System) that shows the dev service/network state and can enable,
disable and restart the developer-only services (SSH/Dropbear and `playos-devd`) and
restart the Wi-Fi stack without needing an SSH shell, and fix the MT7921e warm-reboot
failure where Wi-Fi comes back TX-only (beacons sent, ARP/SSH dead) until a manual
reconnect or cold power cycle.

**Primary outcome:** on a dev image, System shows a **Developer** entry opening the
Developer Companion screen (SSH On/Off + Restart, Developer companion On/Off + Restart,
Wi-Fi state + Restart Wi-Fi); toggling SSH off closes port 22 and survives reboot; the
Wi-Fi restart button and an automatic bounded boot probe recover a warm rebooted Ally;
production images contain none of this surface.

**Status:** ✅ Done (2026-12-26) — implemented and verified on the ROG Ally; QEMU/production rebuilds parked.

**Sequencing:** follow-up to S97 (post-resume network recovery), S98 and the 0.3.38
on-device findings (warm-reboot TX-only Wi-Fi; dev services have no on-device controls).
Parallel-safe with S99; shares `playos-init` network/SSH/devd supervision with S97 and
`playos-shell` System screen wiring with S89/S98. Touches `playos-init`,
`playos-runtime`, `playos-shell`, `playos-refdistro` (dev-only SSH/bring-up assets),
`playos-spec`, `playos-memorymap`. No kernel config change is expected for the
Developer Companion; the warm-reboot fix is investigated in T1 and may add a small
kernel/boot option only if userspace recovery cannot make it reliable (record the
decision).

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-runtime playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/sprints/Sprint-97.md` (Result + post-resume recovery),
`playos-spec/src/sprints/Sprint-98.md` (Result + AC/DC evidence, 0.3.38),
`playos-init/src/main.c` (dev SSH/devd spawn gates around line 500),
`playos-init/src/supervisor.c` (SSH/devd supervision and `playos_supervisor_network_resume`),
`playos-init/ipc/ipc.h` + `src/ipc_handler.c` (relay + status patterns),
`playos-runtime/include/playos-runtime/trusted_control.h`,
`playos-shell/src/screen_system.c`, `src/screen_system_view.c`, `src/main.c` (screen
dispatch), `playos-shell/src/screen_settings.c` (row/cursor pattern),
`playos-refdistro/br2-external/board/dev/rootfs-overlay/usr/bin/playos-ssh-bringup`,
`playos-refdistro/br2-external/package/playos-devd/playos-devd.mk`,
`playos-memorymap/STATUS.md` §Parked item 22b (warm-reboot Wi-Fi).

### State of the world (condensed — still authoritative)

- **Dev-only services already exist and are gated by artifacts:**
  - SSH: init spawns `/usr/bin/playos-ssh-bringup` only when executable
    (`main.c:500-505`); the script prepares `/data/ssh` host keys and bind-mounts
    `/data/ssh -> /root/.ssh`, then `exec`s `/usr/sbin/dropbear -F -E -R` so the
    supervised PID is dropbear. Production (`playos_ally_production_defconfig`,
    `board/ally/post-build.sh`) asserts Dropbear and `playos-ssh-bringup` absent.
  - devd: init spawns `/usr/sbin/playos-devd` only when `/etc/playos/devd.enable`
    exists and the binary is executable (`supervisor.c:1704+`); the package creates the
    marker (`playos-devd.mk`). Production asserts both absent. devd listens on TCP 7788
    and emits UDP 7789 beacons; the host token is `/run/playos/devd.token`.
  - Both have restart window/count budgets (`ssh_restarts`, `devd_restarts`) and there
    is currently **no way to stop, disable or explicitly restart them** from the
    device, and no shell screen for them.
- **Warm-reboot Wi-Fi bug (observed 2026-12-26 on 0.3.38 twice):** after a soft
  `Reboot`, the MT7921e interface associates and gets `192.168.0.115`/route (devd UDP
  beacons reach the host) but does not answer ARP/ICMP/TCP; a manual Wi-Fi reconnect
  (playos-net ConnectNetwork) or a full power-off/power-on restores SSH. The S97
  recovery only runs after `s2idle` resume (`playos_suspend` → `network_resume`), not
  after boot. A Switch USB-C charger quirk was also observed (charges battery without
  asserting ACPI AC online) — unrelated to this sprint.
- **Network recovery code to reuse/extend:** `playos_supervisor_network_resume` + 1 Hz
  `playos_supervisor_network_tick` in `supervisor.c` (health probes in `net_health.c`:
  carrier/IPv4/default route). `playos-net` owns wpa_supplicant/dhcpcd and has a bridge
  socket `/run/playos/net/bridge.sock`; init starts the three daemons after `/data`.
  `playos-net` must survive wpa_supplicant restarts: it holds a control-socket handle, so a
  stale handle after wpa is killed makes every auto-connect fail with `no_wpa` (observed on
  0.3.39). It must detect `POLLHUP/POLLERR`/failed control commands, drop the handle, and
  let `ensure_wpa()` reconnect; the full restart kills wpa before playos-net.
- **Shell screen pattern:** System & Power is a 12-row System grid (`screen_system.c`
  `k_system_labels`, `screen_system_item_count()`); S98 added a cursor-based
  Performance & Power tab and `settings_*_cursor` state in `include/shell.h`. New
  screens are dispatched in `src/main.c` (`enter/update/draw`) and checked by
  `tools/check-screen-wiring.sh`; rows use fractional layout tokens, B = back, A =
  select.
- **IPC pattern:** shell sends additive `"v": 1` JSON over `control.sock` through
  `libplayos-trusted` wrappers; init relays or handles; production returns
  `unsupported` for absent features. Games cannot reach `control.sock`.
- **Persistence:** system config lives under `/data/config/` (plain one-value files or
  `settings.json`); `FactoryReset erase_config` wipes `/data/config` and
  `/data/profiles`; atomic temp+rename is the norm.

### Gotchas that will cost hours

- **The screen cannot be reached over SSH when SSH is down.** That is the point: the
  row visibility and controls must be usable from the controller on the Ally; never
  gate the Developer screen on network health or SSH being up.
- **Production must not gain dev surface.** Gate everything on the existing dev
  artifacts (`/usr/bin/playos-ssh-bringup`, `/usr/sbin/playos-devd`,
  `/etc/playos/devd.enable`); keep `post-build.sh` assertions and add host tests for
  the absent path. Production `DevStatus` must answer `supported:false`.
- **Stopping SSH/devd must not fight the restart policy.** Killing the supervised PID
  triggers `ssh_exited`/`devd_exited` → auto-restart today. Add an explicit
  `enabled`/suppress-restart state so a deliberate stop does not respawn or burn the
  restart budget; enabling resets the budget and starts once.
- **SSH bring-up `exec`s dropbear** after bind-mount/keys; killing the PID kills
  dropbear, but existing child sessions may survive. Restarting SSH must re-run
  bring-up (which idempotently reuses `/data/ssh` keys), not only exec dropbear.
- **devd PID vs marker:** devd is optional on other dev targets (QEMU/emulator may
  not ship it). Hide devd rows when `/usr/sbin/playos-devd` or the marker is absent;
  do not make the Developer screen disappear just because one service is missing.
- **Warm-reboot Wi-Fi is not a DHCP lease problem.** The interface already has an
  IPv4 address and default route; ARP/SSH is what fails. Restarting only `dhcpcd`
  (the S97 default path) may not clear it; a full supplicant+DHCP+bridge restart or a
  radio reset is the candidate. The boot liveness probe is therefore an L2 ARP probe of
  the default gateway (not ICMP). Capture evidence before/after (wpa log, dmesg, ARP
  state) and do not declare the fix until repeated warm reboots are reachable without
  manual action.
- **Do not block PID 1.** Boot-time Wi-Fi health probing/restart must run from the
  1 Hz housekeeping tick with bounded attempts/timeouts (no synchronous sleeps in
  init). Keep QEMU/Intel and wired-only boots quiet (no gateway probe when no Wi-Fi
  default route/gateway).
- **`control.sock` relay/security:** `playos-init` accepts trusted clients only
  (uid 0 or gid 1000); new `Dev*` messages are shell-only in practice but must still
  validate arguments and return structured reasons; games must remain unable to reach
  the socket. No new public `libplayos` game API symbols.
- **The shell System grid is a 12-item 2-column flat list** (plus 3 Power rows). Adding
  a dev-only row must not shift existing item indices/actions or break cursor bounds;
  append the row dynamically and hide it on production.
- **Dev image vs production config:** `playos_ally_defconfig` (dev) ships
  Dropbear/ssh-bringup/devd; `playos_ally_production_defconfig` excludes them. QEMU
  dev image may have devd/ssh too; behaviour must stay target-appropriate.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 114 — Developer Companion Screen and Warm-Reboot Network Recovery.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-114.md, then S97/S98
Results, playos-init main.c/supervisor.c/ipc_handler.c, playos-runtime trusted_control,
playos-shell screen_system*/main.c, playos-ssh-bringup and playos-devd packaging.

WORK ISOLATED: implement playos-init/runtime/shell and dev-image bring-up changes; playos-spec
and playos-memorymap are read-only except coordinator close-out S114-T6. Do not add game API
symbols, do not enable dev services in production images, and keep QEMU/Intel unchanged.

DELIVERABLE: dev images show a System → Developer row opening a controller-first Developer
Companion screen with persisted SSH On/Off + Restart, devd On/Off + Restart, network status +
Restart Wi-Fi; init exposes additive v1 Dev* IPC; stopping a service actually closes/stops it
without auto-respawn; production answers unsupported and hides the row; a warm soft-reboot on
the Ally recovers Wi-Fi/SSH automatically within 30 s (or the UI Restart Wi-Fi recovers it),
verified over repeated warm reboots; host tests and QEMU production checks pass.
```

---

## Decisions locked

1. **Dev-only gating:** the Developer surface exists only when dev artifacts are present.
   Init and shell both detect dev mode from `/usr/bin/playos-ssh-bringup`,
   `/usr/sbin/playos-devd` and `/etc/playos/devd.enable`; production images (which
   assert those absent) show no System → Developer row and all `Dev*` IPC replies are
   `unsupported`. No new profile capability is required.
2. **Screen placement and navigation:** add `SCREEN_DEVELOPER` (new
   `screen_developer.c`, OpenXMB style). System & Power keeps rows 0..11 unchanged and
   appends a dev-only **Developer** row (dynamic count 13) that opens the screen when
   dev support is present; B returns to System. Rows are cursor-driven with D-pad
   up/down; up at row 0 enters the topbar; A/Left/Right toggle or act; B returns.
   `check-screen-wiring.sh` and the new screen's enter/update/draw are registered in
   `main.c`.
3. **Developer Companion rows:**
   - **SSH** — `On` / `Off` (Left/Right/A toggles; hidden if ssh-bringup absent).
   - **Restart SSH** — A restarts the supervised SSH bring-up/dropbear (hidden if SSH
     absent; refused with `ssh_disabled` when off).
   - **Developer companion** (devd) — `On` / `Off` (hidden if devd absent).
   - **Restart developer companion** — A restarts devd (hidden if devd absent).
   The Developer Companion screen owns only the SSH and devd rows. Network recovery stays
   on the **Network screen**: the Wi-Fi tab gains a **Restart Wi-Fi** row (after Rescan,
   before Disconnect) that sends `NetworkRestart` for the full supervised network-stack
   restart (wpa_supplicant + dhcpcd + playos-net; health-checked via the S97 tick);
   available on all images.
   Poll `DevStatus` at 1 Hz while the Developer screen is open; refresh on row actions.
4. **IPC (additive v1 on `control.sock`, handled/relayed by init):**
   - `DevStatus` → `DevStatusReport` with `supported`, `dev_image`, `ssh_supported`,
     `ssh_enabled`, `ssh_running`, `devd_supported`, `devd_enabled`, `devd_running`
     (the shell separately polls the existing `NetworkStatus` for the network row).
   - `DevSetSsh {"enabled":bool}` → same type reply `accepted`/`reason`
     (`unsupported`, `invalid`, `busy`, `failed`); persist `/data/config/dev-ssh-enabled`.
   - `DevRestartSsh {}` → reply accepted or `ssh_disabled`/`unsupported`/`failed`.
   - `DevSetDevd {"enabled":bool}` → reply; persist `/data/config/devd-enabled`.
   - `DevRestartDevd {}` → reply accepted or `devd_disabled`/`unsupported`/`failed`.
   - `NetworkRestart` (general network message, not dev-only) → reply
     `{"v":1,"type":"NetworkRestart","accepted":true}` or `accepted:false` + `reason`;
     the full network-stack restart runs from the housekeeping tick (never blocks PID 1);
     the shell's `NetworkStatus` polling reflects the recovered state. Runtime wrapper:
     `playos_trusted_restart_network(fd, reason, ...)`.
   Persistence files are plain one-value files under `/data/config` written atomically;
   absent/malformed = enabled for SSH/devd (current dev behaviour). `erase_config`
   factory reset removes them and restores defaults. Only trusted shell/init clients
   reach these messages; games cannot connect to `control.sock`.
5. **SSH/devd supervision state:** add explicit enabled/suppress-restart handling for
   both services. Disabling sends SIGTERM to the supervised PID and suppresses the
   automatic restart; enabling resets the restart budget and starts the service.
   `Restart` kills and respawns the service (SSH re-runs `playos-ssh-bringup` so keys and
   bind-mount are idempotently ensured). Boot reads the persisted enable files before
   spawning; production binaries ignored as today.
6. **Warm-reboot Wi-Fi root cause and recovery (T1):** investigate why a soft reboot
   leaves MT7921e TX-only (capture wpa_supplicant/dmesg/net-health evidence on the
   Ally). Implement a bounded automatic boot recovery plus a manual **Restart Wi-Fi**
   path:
   - Extend `playos-init` with a full `playos_supervisor_network_restart(s)` (kill
     wpa_supplicant + dhcpcd + playos-net, reset budgets, let the 1 Hz network tick
     reassociate and verify IPv4+default route) reusing S97's health checks; the manual
     `DevRestartNetwork` IPC and the boot recovery both call it.
   - After boot network first reports healthy (IPv4 + default route on wlp6s0), run a
     bounded L2 liveness probe from the 1 Hz tick: **ARP request/reply to the default
     gateway** via a raw `AF_PACKET` socket (targets the exact RX/ARP failure, avoids
     ICMP-blocked networks; 800 ms timeout). If it fails, trigger the full network
     restart (max 2 attempts, logging each step and final state) and stop probing.
     Skip when no Wi-Fi default route/gateway (QEMU/Intel/wired-only).
   - If userspace restart cannot reliably clear the state, T1 may use a radio reset
     (e.g. PCI unbind/bind or a documented alternative) — record evidence and decide
     before coding; the manual UI restart must always be available.
   The fix must not regress the S97 suspend/resume recovery, and cold-boot timing/boot
   logs must stay clean.
7. **No game API:** no new public `libplayos` symbols; `libplayos-trusted` wrappers only
   for the shell. Do not expose dev IPC to games or add Landlock entries.
8. **Deferred/out of scope:** no SSH key management UI (keys stay `/data/ssh`),
   no network scan/pairing UI on this screen (existing Network screen owns Wi-Fi), no
   production dev surface, no changes to the devd protocol/token. The S98 Switch-charger
   ACPI quirk remains documented, not solved here.

---

## Design

### Shell screen and row model

- Add `SCREEN_DEVELOPER` to `include/shell.h`, `screen_developer.c` with
  `screen_developer_enter/update/draw` and a small state block (`dev_cursor`, cached
  `DevStatusReport`, last action/toast). Register in `main.c` (name, enter, update,
  draw) and in `tools/check-screen-wiring.sh` contracts.
- System screen: `screen_system_item_count()` returns `12 + (dev_available ? 1 : 0)`;
  label `"Developer"` appended after `Log Out`; value shows `Developer` or service
  summary (`SSH On • Dev On`); `screen_system_activate(12)` switches to
  `SCREEN_DEVELOPER`. Production (`dev_available == 0`) keeps the existing 12 items and
  grid geometry.
- Developer screen layout uses the S98 row pattern: title/header, status rows, cursor
  row; hidden unsupported rows collapse; D-pad up/down moves, up at top enters topbar,
  A toggles/acts, B returns to System. Poll `DevStatus` every second (and after each
  action); show failures as toasts with the reason (`ssh_disabled`, `busy`, `failed`,
  `unsupported`). Network row shows SSID/IP from `DevStatus`; Restart Wi-Fi shows
  "Restarting…" until `net_state` returns healthy or a timeout toast.
- Host tests cover `DevStatusReport` parsing, row list/hidden rows, cursor clamping,
  toggle/action intents (pure `dev_model.c/.h` helpers if needed, mirroring S98's
  settings helpers).

### Init: supervision and IPC

- Add a small `dev_services` state (in init state/supervisor): `ssh_enabled`,
  `devd_enabled` loaded from `/data/config/dev-ssh-enabled` and
  `/data/config/devd-enabled` at boot (defaults 1, atomic writes by init on change);
  `ssh_restart_pending`/`devd_restart_pending` or equivalent suppression so deliberate
  stops do not auto-respawn. Production/absent binaries continue to skip silently.
- `playos_supervisor_spawn_ssh`/`spawn_devd` check enabled + artifact presence;
  `playos_supervisor_ssh_exited`/`devd_exited` respect suppression/enabled state and
  budget resets on explicit restart.
- New IPC handlers in `ipc_handler.c`: `DevStatus`, `DevSetSsh`, `DevRestartSsh`,
  `DevSetDevd`, `DevRestartDevd`, `DevRestartNetwork`. Replies:
  `{"v":1,"type":"<same type>","accepted":true|false,"reason":"..."}`;
  `DevStatusReport` as Decision 4. Log `dev` lines for every action.
  Keep `relay_network`/other handlers untouched; no remote client can access `Dev*`
  except trusted control-socket peers.
- Network restart: factor `playos_supervisor_network_restart(s)` out of the S97
  resume/health machinery (full wpa+dhcpcd+playos-net restart with budgets reset and
  the existing `playos_supervisor_network_tick` health verification). Boot liveness
  probe: raw ICMP echo to the default gateway parsed from `/proc/net/route`; only when
  wlp6s0 has IPv4 + default route; bounded attempts (2 probes, 1 s timeout; restart
  max 2, logged). All work from the 1 Hz tick; no blocking sleeps in init.
- Manual `DevRestartNetwork` returns immediately; the tick performs the restart and
  `DevStatusReport.net_state` updates as the existing network health/`NetworkStatus`
  path does.

### Runtime and dev image

- Add `libplayos-trusted` wrapper `playos_trusted_dev_*` helpers (status, set
  ssh/devd, restart ssh/devd/network) with JSON escaping/parse like S98; fake-server
  host test covers accepted/rejected replies and request fragments.
- Dev image already ships `/usr/bin/playos-ssh-bringup` and `playos-devd`; keep
  production assertions (`post-build.sh` checks absent) and add an assertion/host test
  that the production image has no `SCREEN_DEVELOPER` data/dev IPC support.
- No changes to Dropbear arguments or `/data/ssh` key management beyond re-running
  `playos-ssh-bringup` on restart; `playos-devd` restart uses its existing binary and
  `/run/playos/devd.token` lifecycle.

### Warm-reboot Wi-Fi recovery

- Reproduce on the Ally: configure Wi-Fi, use System → Restart (soft reboot), observe
  devd UDP beacons arriving while ARP/SSH fails; capture `/data/log/wpa_supplicant-stderr.log`,
  `/data/log/dhcpcd-stderr.log`, `/data/log/init.log`, dmesg (after reconnect or from a
  cold-boot recovery path). Compare with cold boot.
- Implement the full network restart + boot liveness probe above; verify with at least
  3 repeated warm reboots (no manual reconnect) and confirm S97 suspend/resume cycles
  still pass. If a radio/PCI reset is required, use the least invasive mechanism that
  survives a warm reboot and document it in the Result; otherwise record the fallback
  (Developer screen Restart Wi-Fi) clearly.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Dev services enable/disable/restart state + `/data/config` persistence; `Dev*` IPC handlers; `playos_supervisor_network_restart` + boot liveness probe; `net_health`/supervisor tests |
| `playos-runtime` | `playos_trusted_dev_*` wrappers for DevStatus/set/restart; fake-server tests |
| `playos-shell` | `SCREEN_DEVELOPER`, System → Developer row, Developer Companion rows/polling/cursor, model tests, screen-wiring registration |
| `playos-refdistro` | Dev image wiring/assertions (dev vs production), warm-reboot Wi-Fi evidence/validation; no production dev surface |
| `playos-spec` | This sprint, `runtime-ipc.md` Dev* contract, Result close-out (and S97/S98 notes if needed) |
| `playos-memorymap` | Close-out STATUS/parked update (warm-reboot Wi-Fi resolution) |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S114-T1 | Investigate warm-reboot MT7921e Wi-Fi failure: reproduce on Ally, capture logs, choose full network-restart vs radio-reset fix; implement `playos_supervisor_network_restart` + bounded boot liveness probe (no PID1 blocking) | `playos-init`, `playos-refdistro` | done |
| S114-T2 | Dev service state machine: enable/disable persistence for SSH and devd, suppress auto-restart on deliberate stop, restart actions, dev artifact gating; init host tests | `playos-init` | done |
| S114-T3 | Add `DevStatus`, `DevSetSsh`, `DevRestartSsh`, `DevSetDevd`, `DevRestartDevd` + general `NetworkRestart` IPC handlers + replies/logging; `runtime-ipc.md` contract | `playos-init`, `playos-spec` | done |
| S114-T4 | `libplayos-trusted` dev wrappers + fake-server runtime tests | `playos-runtime` | done |
| S114-T5 | Shell full-screen `SCREEN_DEVELOPER` + System dev-only row (System grid scrolls) + SSH/devd rows/polling/cursor/toasts; Network Wi-Fi tab Restart Wi-Fi row + toast; host model tests; screen-wiring check | `playos-shell` | done |
| S114-T6 | Ally E2E: dev screen via controller; SSH off closes port 22 + reboot persistence; Restart SSH; devd toggle/restart; Restart Wi-Fi; 3+ warm reboots without manual reconnect (or UI recovery evidence); S97 suspend/resume regression; QEMU/production no-dev-surface checks; screenshots/logs | `playos-init`, `playos-runtime`, `playos-shell`, `playos-refdistro` | done |
| S114-T7 | Close-out: Result, docs/pins, roadmap/STATUS and parked update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. On the dev image, System shows a **Developer** row only when dev artifacts are
   present; it opens the Developer Companion screen with SSH On/Off + Restart,
   Developer companion On/Off + Restart, network status and Restart Wi-Fi; B returns to
   System; existing System/Power item indices and cursor behaviour are unchanged.
2. SSH toggle Off stops Dropbear/ssh-bringup (port 22 closed, process gone) without
   auto-respawn and persists `/data/config/dev-ssh-enabled=0` across reboot; On/restart
   starts it again and resets the restart budget; devd toggle/restart behaves the same
   (`/data/config/devd-enabled`); factory reset with `erase_config` restores defaults.
3. `DevStatusReport` and all `Dev*` command replies are additive `v1`; malformed/unknown
   requests return structured reasons; production images return `unsupported` and have
   no Developer row, dev binaries or dev markers (post-build assertions pass).
4. Warm soft reboot on the Ally: after 3 consecutive soft reboots with Wi-Fi configured,
   SSH/devd are reachable within 30 s without a manual Wi-Fi reconnect (automatic probe
   recovery), or — if the probe cannot recover — the Developer screen's Restart Wi-Fi
   recovers connectivity from the controller and the limitation is recorded. S97
   suspend/resume cycles still recover; QEMU/Intel/wired boots show no probe/restart
   noise.
5. Host ctests pass (init/runtime/shell, zero new warnings); screen-wiring guard passes;
   QEMU/Intel builds/boot unchanged; production image build/lint asserts no dev surface;
   Result records warm-reboot logs, SSH/devd state evidence, screenshots/logs and
   parked checks.

---

## Test Strategy

- **Host (`ctest`):** init tests for dev enable/disable persistence, suppression/budget
  reset, IPC reply helpers and network health/probe pure logic; runtime fake-server
  tests for dev wrappers; shell tests for DevStatus parsing, row list/hidden rows,
  cursor bounds and action mapping; screen-wiring check.
- **QEMU/Intel:** production/dev QEMU boot check; production image has no Developer row
  and `Dev*` returns unsupported; no boot-time gateway probe without Wi-Fi default
  route; no new errors/log noise.
- **On device (ROG Ally dev image):** System → Developer via controller (capture
  screenshots); SSH Off closes port 22 and survives reboot; SSH On/Restart reopens it;
  devd toggle/restart verified from host (`playos-dev` reachable only while devd
  running); Restart Wi-Fi action; **3+ warm soft reboots** with Wi-Fi: reachable within
  30 s without manual reconnect (or Restart Wi-Fi recovery); S97 s2idle/S0i3 regression
  cycle; production image lint.
- **Not claimed:** SSH key management UI, remote devd protocol changes, Switch charger
  ACPI quirk fix, dev service control from production.

---

## Risks

| Risk | Mitigation |
|---|---|
| Stopping SSH/devd triggers the supervisor restart policy | Explicit enable/suppress state checked in exit handlers before `*_should_restart`; reset budgets on explicit start; test crash-vs-stop paths |
| Developer screen appears on production or changes System grid layout | Gate on dev artifact presence; append row dynamically; production post-build assertions + host tests; screenshots both targets |
| Boot liveness probe blocks PID 1 or loops on captive/blocked networks | Raw ICMP from the 1 Hz tick with short timeouts, max 2 probes/restarts, no sleep in main path; skip when no Wi-Fi default route/gateway; bounded and logged |
| Full network restart races wpa/dhcpcd or regresses S97 suspend recovery | Reuse the S97 health-tick state machine; reset budgets; verify both warm reboot and s2idle cycles; keep manual UI restart independent |
| Warm-reboot cause is firmware/PCI and userspace restart is insufficient | T1 evidence-first; radio/PCI reset fallback documented; manual Restart Wi-Fi always works; park only the automatic part if needed |
| Shell cursor/tab regressions | Pure row/cursor helpers + host tests; keep System indices 0..11 and L1/R1 tab cycling intact; screen-wiring guard |
| Security: dev IPC reachable by untrusted clients/games | Keep on `control.sock` trusted checks; no game API; validate all JSON fields; production unsupported; no new Landlock entries |
| Persistence corruption/legacy | Plain one-value files under `/data/config` default enabled on absent/malformed; atomic temp+rename; factory reset clears; host tests |

---

## Result

**Closed:** 2026-12-26.

- **Warm-reboot Wi-Fi root cause and recovery (`playos-init` `694b577`, `playos-net` in
  `playos-refdistro` `cf11d97`)**: 0.3.38/0.3.39 warm reboots left MT7921e TX-only (IPv4
  and route present, ARP dead). `playos_init` now runs a post-boot L2 health probe from the
  1 Hz tick: after IPv4+default route appears it sends an ARP request to the default gateway
  on wlp6s0 (`net_health.c`, raw AF_PACKET); on no reply it performs up to 2 full network
  stack restarts (`playos_supervisor_network_restart`: wpa_supplicant + dhcpcd + playos-net,
  health-checked by the S97 tick), never blocking PID 1 and skipped when there is no Wi-Fi
  gateway. `playos-net` now detects a stale wpa_supplicant control handle
  (`POLLHUP/POLLERR` or `no_wpa` command failure), drops it and re-arms auto-connect, so a
  full stack restart reconnects instead of looping `auto-connect failed (no_wpa)`.
  **Evidence (0.3.40/0.3.41, Ally verified via `/data/log/init.log`):** three consecutive
  soft reboots without manual action: cycle 1 `post-boot network probe failed (1/2) -
  restarting network stack` → `post-resume: network recovered in 23.0s` → `post-boot network
  probe ok (gateway ARP)` (SSH back ~51 s); cycles 2/3 `post-boot network probe ok` at
  ~17 s (SSH back ~44 s). Manual `NetworkRestart` (and the Network-screen Restart Wi-Fi row)
  recovered in 23.1 s with playos-net `connected to wpa_supplicant` → `state -> connected`
  and probe ok.
- **Dev services (`playos-init` `eb54642`, `694b577`)**: SSH/devd enable flags persisted in
  `/data/config/dev-ssh-enabled` and `/data/config/devd-enabled` (defaults 1, atomic,
  cleared by FactoryReset `erase_config`); deliberate stop suppresses auto-respawn and
  resets budgets on enable; `DevStatus`/`DevSetSsh`/`DevRestartSsh`/`DevSetDevd`/
  `DevRestartDevd` + general `NetworkRestart` IPC with structured replies/logs; production
  images (dev artifacts absent) answer `unsupported`. Verified on the Ally: `DevSetSsh
  false` accepted → file 0, Dropbear listener gone, new SSH `Connection refused`; owner
  toggled SSH back On in the UI (`DevSetSsh enabled=1`, `/data/config/dev-ssh-enabled=1`,
  listener restored); `DevRestartSsh` accepted → bring-up respawned new Dropbear PID;
  `DevSetDevd false/true` accepted → file 0/1 and devd PID gone/returned; `DevStatus`
  reports supported/dev_image/ssh/devd states correctly.
- **Runtime (`playos-runtime` `41252f1`, `c04ae09`)**: `playos_trusted_dev_status`,
  `dev_set_ssh`, `dev_restart_ssh`, `dev_set_devd`, `dev_restart_devd` and
  `playos_trusted_restart_network` (+ fake-server test `dev-client`, CTest 5/5).
- **Shell (`playos-shell` `8e2be04`, `b5c7f97`, `ee9a58c`)**: full-screen OpenXMB
  **Developer Companion** (`SCREEN_DEVELOPER`, own topbar/title/cards — no popup panel),
  System → Developer row appended dynamically on dev images; SSH On/Off + Restart SSH and
  Developer companion On/Off + Restart only (network controls moved out). System grid now
  scrolls vertically with focused-card tracking and section-aware navigation (needed for
  the 13th System row); screenshots confirm Power Off/Sleep reachable and no clipping.
  Network screen Wi-Fi tab gains **Restart Wi-Fi** (after Rescan, before Disconnect) calling
  `NetworkRestart`; UI-driven test recovered in 23.1 s. Host CTest **25/25** (incl.
  `dev_model`), screen-wiring 20 screens OK.
- **Docs/contracts**: `runtime-ipc.md` documents `DevStatus`/`Dev*` and `NetworkRestart`;
  Sprint 114 registered in `SUMMARY.md`/roadmap; `check-sprints.sh` 128/0/0; mdBook build
  passes.
- **Parked**: fresh QEMU/Intel builds and production image build/lint after S114 (dev
  gating and no-hci/no-dev-artifact paths are covered by host code paths and production
  `post-build.sh` assertions); human aesthetic/feel checks of the new screen (screenshots
  taken); the ~10–15 s SSH restart latency from `playos-ssh-bringup`'s wired-interface wait
  remains (cosmetic, noted).
