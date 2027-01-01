# PlayOS Runtime IPC Specification

> **Authoritative repository:** `playos-runtime`  
> **Protocol version:** 1  
> **Cross-references:** [architecture.md](architecture.md) §7.7, [security-model.md](security-model.md)

This document specifies the **internal** PlayOS IPC protocol. It is **not** a public application interface. Games and non-trusted clients must never connect to these endpoints.

---

## Table of Contents

1. [Overview](#1-overview)
2. [Transport](#2-transport)
3. [Access Control](#3-access-control)
4. [Message Format](#4-message-format)
5. [Control IPC — `control.sock`](#5-control-ipc--controlsock)
6. [Lifecycle Transport — per-game fd](#6-lifecycle-transport--per-game-fd)
7. [Compositor Control Channel](#7-compositor-control-channel)
8. [Protocol Versioning](#8-protocol-versioning)
9. [Error Handling](#9-error-handling)

---

## 1. Overview

`playos-runtime` owns the private integration layer between trusted PlayOS system components. It defines three distinct communication channels:

| Channel | Transport | Direction | Purpose |
|---|---|---|---|
| Control IPC | Unix socket | Shell/overlay → `playos-init` | Game launch, shutdown, factory reset, system commands |
| Lifecycle transport | Pipe fd per game | `playos-init` → game | Lifecycle events (foreground, background, terminate) |
| Compositor control | Unix socket | `playos-init`/runtime → compositor | Set expected game, show/hide overlay, force game exit |

Normal games never use these channels directly. They receive lifecycle events through `playos_lifecycle_poll()` from `playos-platform-api`, which reads from the lifecycle fd.

---

## 2. Transport

### Control IPC socket
```
/run/playos/control.sock
Type: SOCK_SEQPACKET (message-boundaries preserved, reliable, ordered)
Owner: root:playos-trusted
Mode: 0660
```

### Compositor control socket
```
/run/playos/compositor.sock
Type: SOCK_SEQPACKET
Owner: root:playos-trusted
Mode: 0660
```

### Lifecycle fd
A write end of a `pipe(2)` passed to the game process as `PLAYOS_LIFECYCLE_FD` in its environment. The game process owns the read end; `playos-init` writes events to the write end.

---

## 3. Access Control

Only processes in the `playos-trusted` UNIX group may connect to control sockets.

| Component | Group membership |
|---|---|
| `playos-init` | root (owns sockets) |
| `playos-compositor` | `playos-trusted` |
| `playos-shell` | `playos-trusted` |
| `playos-overlay` | `playos-trusted` |
| Active game | **Not in `playos-trusted`** — no socket access |

The lifecycle fd is a one-directional pipe: the game can only read from it, never write to it or connect to any IPC socket.

---

## 4. Message Format

All messages use a simple length-prefixed binary frame:

```
+--------+--------+---...---+
| magic  | length |  body   |
| 4 bytes| 4 bytes| N bytes |
+--------+--------+---...---+
```

- **magic**: `0x504C4F53` (`PLOS` in ASCII) — validates frame start
- **length**: little-endian uint32, byte count of body only
- **body**: JSON-encoded message (UTF-8, no trailing null)

Using JSON for the body makes messages human-readable for debugging while keeping the framing simple and versioned.

**Maximum message size:** 65536 bytes (64 KB)

**Example message:**
```json
{
  "v": 1,
  "type": "LaunchGame",
  "game_id": "com.example.game",
  "manifest_path": "/data/games/com.example.game/manifest.json"
}
```

All messages include `"v"` (protocol version) and `"type"` fields.

---

## 5. Control IPC — `control.sock`

Trusted clients (shell, overlay) send requests; `playos-init` sends responses and async events.

### Request → Response messages

#### `LaunchGame`
```json
{
  "v": 1,
  "type": "LaunchGame",
  "game_id": "com.example.game",
  "manifest_path": "/data/games/com.example.game/manifest.json"
}
```
**Response:**
```json
{ "v": 1, "type": "LaunchGameAck", "game_id": "com.example.game", "launch_token": "<uuid>" }
{ "v": 1, "type": "LaunchGameError", "game_id": "com.example.game", "reason": "already_running" }
```
**Error reasons:** `already_running`, `invalid_manifest`, `executable_not_found`, `unsupported_api_version`, `permission_denied`

---

#### `TerminateGame`
```json
{ "v": 1, "type": "TerminateGame", "game_id": "com.example.game", "force": false }
```
`force: true` — skip cooperative SIGTERM and go straight to SIGKILL after 500ms.

**Response:**
```json
{ "v": 1, "type": "TerminateGameAck", "game_id": "com.example.game" }
```

---

#### `QueryStatus`
```json
{ "v": 1, "type": "QueryStatus" }
```
**Response:**
```json
{
  "v": 1,
  "type": "StatusReport",
  "compositor_pid": 42,
  "compositor_state": "GAME_FOREGROUND",
  "game_pid": 123,
  "game_id": "com.example.game",
  "uptime_s": 3600
}
```
`game_pid` and `game_id` are `null` when no game is running.

---

#### `Shutdown`
```json
{ "v": 1, "type": "Shutdown" }
```
`playos-init` delivers `PLAYOS_LIFECYCLE_TERMINATE` to the game, waits up to 2 seconds, then kills all processes, syncs filesystems, and calls `reboot(RB_POWER_OFF)`.

---

#### `Reboot`
```json
{ "v": 1, "type": "Reboot" }
```
Same as `Shutdown` but calls `reboot(RB_AUTOBOOT)`.

---

#### `FactoryReset`
```json
{
  "v": 1,
  "type": "FactoryReset",
  "erase_games": false,
  "erase_saves": false,
  "erase_cache": true,
  "erase_config": true,
  "erase_logs": false
}
```
Requires no active game. Erases selected `/data/` subdirectories and recreates them.

**Response:**
```json
{ "v": 1, "type": "FactoryResetComplete" }
{ "v": 1, "type": "FactoryResetError", "reason": "game_running" }
```

---

#### `RollbackSlot`
```json
{ "v": 1, "type": "RollbackSlot" }
```
Recovery-menu action (S14). `playos-init` owns the A/B boot metadata and applies the full rollback to `/EFI/playos/boot.json` — the current slot is marked `bad`, the target slot becomes `pending`, and the target slot's boot count is reset — then reboots. No response is sent: on error `playos-init` logs the reason and leaves `boot.json` untouched so the running session can report the failure. Clients (the shell recovery menu) must not rewrite `boot.json` directly.

---

#### `StartInstaller`
```json
{ "v": 1, "type": "StartInstaller", "target_disk": "/dev/nvme0n1" }
{ "v": 1, "type": "StartInstallerAck" }
{ "v": 1, "type": "StartInstallerError", "reason": "umount_failed" }
```
Hand the session over to the runtime installer (S13.7; extended by S14-T10 and the S14 installer-UX pass). The shell's installer front-end picks the target disk and sends it here; `playos-init` then performs a **seamless handoff**: the kernel console is suppressed and the VT blanked, the shell and overlay are stopped (the installer becomes the foreground client) and waited for, and the dev SSH key is copied to `/tmp`. The **compositor keeps running** and **`/data` stays mounted** — stopping the compositor only served to unmount `/data`, which cost a DRM modeset blink and left the installer with no log; `/data` holds the boot medium, never the target, because the picker refuses the disk the system booted from. Only the target is released: `/EFI` is unmounted **only when it sits on the target disk** (`playos_mount_is_on_target()`), so nothing has to be restored when installing to a different disk. `playos-installer` is spawned with `PLAYOS_INSTALL_TARGET=<target_disk>`, which makes it skip its own picker and confirmation and start the destructive phase directly. `target_disk` is optional — when omitted, or when it matches no enumerated disk, the installer falls back to its interactive picker. On success the installer reboots; on failure init respawns shell/overlay against the still-running compositor, restores `/EFI`, and the installer's log survives in `/data/log/installer.log`. `StartInstallerAck`/`StartInstallerError` report only whether the handoff itself could be set up.

---

#### `PrepareInstall`
```json
{ "v": 1, "type": "PrepareInstall", "target_disk": "/dev/nvme0n1" }
{ "v": 1, "type": "PrepareInstallAck" }
{ "v": 1, "type": "PrepareInstallError" }
```
Added by Sprint 14.5-T2. Validate an install target and release its mounts **before** the shell commits to a progress screen, so a target that cannot be installed fails while the user is still on the picker. `playos-init` rejects the request when the target is not present, or when it holds the running root (`/`) or `/data` — installing then would erase the system in use — and otherwise unmounts the target's own `/EFI` when the ESP sits on it (`playos_mount_is_on_target()`), because a mounted ESP makes `mkfs` refuse the target. The install engine repeats the release in step 0: this is the early answer, not a replacement. `PrepareInstallAck`/`PrepareInstallError` report only the check.

---

#### `InstallProgress`, `InstallComplete`, `InstallError`
```json
{ "v": 1, "type": "InstallProgress", "step": 3, "step_name": "Reserve system B", "percent": 37 }
{ "v": 1, "type": "InstallComplete" }
{ "v": 1, "type": "InstallError", "step": 3, "reason": "..." }
```
Added by Sprint 14.5-T2. These are **events, not requests**: the screen-less `playos-install-worker` (S14.5-T3) reports them like any other client and `playos-init` relays them to the registered shell listener — the same path `UpdateProgress` takes, and the only available one, because the shell's listener is a connection *to* init rather than a server the worker could dial. The shell therefore never talks to the worker. Init forwards only the fields that follow the message's `type` and re-adds `v`/`type` itself, so a worker's payload goes after the type.

---

#### `SetPerfProfile`
```json
{ "v": 1, "type": "SetPerfProfile", "profile": "balanced" }
```
`profile` values: `"balanced"`, `"power_save"`, `"performance"`

**Response:**
```json
{ "v": 1, "type": "SetPerfProfile", "accepted": true }
{ "v": 1, "type": "SetPerfProfile", "accepted": false, "reason": "thermal_denied" }
```
`reason` values: `thermal_denied`, `invalid_profile`, `epp_write_failed`

---

#### `SetHardwarePolicy` (Sprint 98)
```json
{ "v": 1, "type": "SetHardwarePolicy", "battery_limit": 80 }
{ "v": 1, "type": "SetHardwarePolicy", "tdp_preset": "low" }
{ "v": 1, "type": "SetHardwarePolicy", "panel_overdrive": 1 }
```
Exactly one field per request: `battery_limit` (integer `60`/`80`/`100`),
`tdp_preset` (string `auto`/`low`/`balanced`/`performance`) or `panel_overdrive`
(integer `0`/`1`). `playos-init` validates the value, discovers the sysfs target
(`/sys/class/power_supply/*/charge_control_end_threshold`,
`/sys/class/firmware-attributes/asus-armoury/attributes/ppt_*`,
`.../panel_overdrive/current_value`) and applies it. TDP presets map to the live
`ppt_*_min`/`_default`/`_max` triples on the current power source (`auto` restores the
firmware default); all three PPT limits are written together and restored if any write
fails. `performance` is refused while thermal state is HOT/CRITICAL. After a source
change, init's 1 Hz tick re-applies the persisted non-`auto` TDP preset.

**Response:**
```json
{ "v": 1, "type": "SetHardwarePolicy", "accepted": true }
{ "v": 1, "type": "SetHardwarePolicy", "accepted": false, "reason": "unsupported" }
```
`reason` values: `unsupported` (attribute absent on this hardware/firmware), `invalid`,
`write_failed`, `thermal_denied`. The shell persists its plain `/data/config` mirror
(`battery-limit`, `tdp-preset`, `panel-overdrive`) only after an `accepted` reply; init
re-applies those files at boot.

---

#### `DevStatus` / `Dev*` — Developer Companion (Sprint 114, dev images only)
```json
{ "v": 1, "type": "DevStatus" }
{ "v": 1, "type": "DevSetSsh", "enabled": true }
{ "v": 1, "type": "DevRestartSsh" }
{ "v": 1, "type": "DevSetDevd", "enabled": false }
{ "v": 1, "type": "DevRestartDevd" }
{ "v": 1, "type": "NetworkRestart" }
```
`DevStatus` replies `DevStatusReport` with `supported`, `dev_image`, `ssh_supported`,
`ssh_enabled`, `ssh_running`, `devd_supported`, `devd_enabled`, `devd_running`.
The command messages reply with their own type and `accepted: true` or
`accepted: false` plus a `reason` (`unsupported`, `invalid`, `ssh_disabled`,
`devd_disabled`, `failed`). `DevSetSsh`/`DevSetDevd` persist
`/data/config/dev-ssh-enabled` and `/data/config/devd-enabled` atomically and
start/stop the supervised dev service without auto-respawn; `DevRestartSsh`/`DevRestartDevd`
restart it. `NetworkRestart` is a general network message (available on all images, sent
from the Network screen's Wi-Fi tab Restart Wi-Fi row): it replies
`{"v":1,"type":"NetworkRestart","accepted":true|false,"reason":"..."}` and performs the
full supervised network-stack restart (`wpa_supplicant` + `dhcpcd` + `playos-net`,
health-checked by the S97 tick) for the warm-reboot TX-only Wi-Fi recovery. Production
images (no dev artifacts) answer `unsupported` for the `Dev*` messages; only trusted
`control.sock` clients can send these messages.

---

#### `Suspend`
```json
{ "v": 1, "type": "Suspend" }
```
Fire-and-forget. `playos-init` delivers `PLAYOS_LIFECYCLE_SUSPEND` to the active game, attempts s2idle suspend (`mem` to `/sys/power/state`, logging `/sys/power/mem_sleep` and any failure), then delivers `PLAYOS_LIFECYCLE_RESUME` after resume (or immediately on failure). On the ROG Ally the AMD PMC driver drives S0i3; S3/hibernation are not used. No response is sent.

---

#### `PauseDownload` / `StopDownload`
```json
{ "v": 1, "type": "PauseDownload" }
{ "v": 1, "type": "StopDownload" }
```
Fire-and-forget controls for the active internet update download. `PauseDownload` stops the fetch helper while keeping the `.part` file and cached manifest fields so a later `StartDownload` for the same version resumes the transfer. `StopDownload` stops the helper and discards the `.part` file. No response is sent.

---

#### `ApplyUpdate`
```json
{ "v": 1, "type": "ApplyUpdate", "path": "/data/updates/0.2.0.playosb" }
```
Requests that `playos-init` apply a system update bundle at `path` to the inactive slot. `path` must reside under `/data/updates/` and carry the `.playosb` suffix. Exactly one update may be in flight at a time.

**Response:**
```json
{ "v": 1, "type": "ApplyUpdateAck", "accepted": true }
{ "v": 1, "type": "ApplyUpdateError", "reason": "..." }
```
**Error reasons:** `not_found`, `invalid_bundle`, `signature_invalid`, `update_in_progress`, `game_running`, `internal_error`

Progress is reported via the async `UpdateProgress` / `UpdateComplete` / `UpdateError` events below.

---

### Async events (init → client, unsolicited)

#### `GameStarted`
```json
{
  "v": 1,
  "type": "GameStarted",
  "game_id": "com.example.game",
  "pid": 456,
  "launch_token": "<uuid>"
}
```

#### `GameExited`
```json
{
  "v": 1,
  "type": "GameExited",
  "game_id": "com.example.game",
  "exit_code": 0
}
```

#### `GameCrashed`
```json
{
  "v": 1,
  "type": "GameCrashed",
  "game_id": "com.example.game",
  "exit_code": 134,
  "signal": 6
}
```

#### `ThermalStateChanged`
```json
{ "v": 1, "type": "ThermalStateChanged", "state": 2 }
```
`state` values (integer): `0` normal, `1` warm, `2` hot, `3` critical

#### `PerfProfileChanged`
```json
{ "v": 1, "type": "PerfProfileChanged", "profile": 1 }
```
`profile` values (integer): `0` balanced, `1` power_save, `2` performance

#### `UpdateProgress`
```json
{ "v": 1, "type": "UpdateProgress", "step": "verify", "percent": 25 }
```
`step` values: `verify`, `write_inactive_slot`, `write_efi`, `update_boot_json`, `sync`. `percent` is 0–100.

#### `UpdateComplete`
```json
{ "v": 1, "type": "UpdateComplete", "active_slot": "b", "version": "0.2.0" }
```
Emitted after the inactive slot is written and `boot.json` is switched. The system requires a reboot to boot the new slot.

#### `UpdateError`
```json
{ "v": 1, "type": "UpdateError", "step": "verify", "reason": "signature_invalid" }
```
Emitted when an update fails after being accepted. `reason` matches the `ApplyUpdateError` reason set.

---

## 6. Lifecycle Transport — per-game fd

`playos-init` passes `PLAYOS_LIFECYCLE_FD=<n>` in the game's environment. The fd is the read end of a pipe.

Each event is a **single byte**:

| Byte value | Event |
|---|---|
| `0x00` | `PLAYOS_LIFECYCLE_FOREGROUND` |
| `0x01` | `PLAYOS_LIFECYCLE_BACKGROUND` |
| `0x02` | `PLAYOS_LIFECYCLE_SUSPEND` |
| `0x03` | `PLAYOS_LIFECYCLE_RESUME` |
| `0x04` | `PLAYOS_LIFECYCLE_TERMINATE` |

On `EOF` (pipe write end closed): the lifecycle stream ends; `playos_lifecycle_poll()` returns `0` (it does not synthesize a `TERMINATE` event), so clients should treat a dead pipe as shutdown.

`playos_lifecycle_poll()` in `libplayos` reads from this fd (non-blocking: 1 event, 0 none, -1 absent/error).

---

## 7. Compositor Control Channel

`playos-init` (and `playos-runtime` client library) communicates with `playos-compositor` via `/run/playos/compositor.sock`.

This channel uses the same framing as control IPC.

### `SetExpectedGame`
```json
{ "v": 1, "type": "SetExpectedGame", "launch_token": "<uuid>", "game_id": "com.example.game" }
```
Tells the compositor that a game launch is expected (`GAME_STARTING`). The current compositor uses this foreground state to classify an unclaimed `xdg_toplevel` as the game; it stores the launch token but does not yet compare it with the client's `PLAYOS_LAUNCH_TOKEN` (known gap, see `playos-compositor-spec.md` and `game-window-contract.md`).

### `ClearExpectedGame`
```json
{ "v": 1, "type": "ClearExpectedGame" }
```

### `ForceTerminateGame`
```json
{ "v": 1, "type": "ForceTerminateGame" }
```
Compositor destroys the game surface immediately (for crash recovery). `playos-init` handles the actual process kill.

### `ShowOverlay`
```json
{ "v": 1, "type": "ShowOverlay" }
```

### `HideOverlay`
```json
{ "v": 1, "type": "HideOverlay" }
```

### Compositor → init events

#### `GameSurfaceReady`
```json
{ "v": 1, "type": "GameSurfaceReady", "launch_token": "<uuid>" }
```
Emitted when the game commits its first valid buffer. `playos-init` records this as a successful launch.

#### `CompositorStateChanged`
```json
{ "v": 1, "type": "CompositorStateChanged", "state": "GAME_FOREGROUND" }
```
`state` values: `SHELL_FOREGROUND`, `GAME_STARTING`, `GAME_FOREGROUND`, `PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND`, `TERMINATING_GAME`

---

## Removable storage (Sprint 140)

`playos-init` scans removable media on its 1 Hz tick (no uevent dependency), probes
the filesystem by magic bytes and mounts a supported card **read-only** at
`/run/media/sdcard`. `mmcblk*` disks are candidates whenever the block node exists
(MMC never sets `GENHD_FL_REMOVABLE`, so `/sys/block/mmcblk0/removable` reads `0`);
`sd*` disks require `/sys/block/<disk>/removable` = `1`. The disks backing `/`, `/data`
or `/efi` and any disk carrying a `playos-data` partition are never treated as cards.

`QueryStatus` adds a `removable` object to `StatusReport`:

```json
{
  "v": 1,
  "type": "StatusReport",
  "removable": {
    "state": "mounted",
    "device": "/dev/mmcblk0p1",
    "fs": "vfat",
    "label": "GAMES",
    "mount_path": "/run/media/sdcard",
    "total_bytes": 31914983424,
    "free_bytes": 12000000000
  }
}
```

`state` is one of `empty`, `mounted`, `ejected` (unmounted by request; latched until
the card is removed), `unsupported` (card present, filesystem not FAT32/exFAT/ext4) or
`error` (probe/mount failed). When `state` is not `mounted`, `device`, `fs`, `label`
and `mount_path` are `null` and the sizes are `0`. An **absent** `removable` object
(desktop session `playos-session`, older init) means unavailable.

#### `EjectRemovable`
```json
{ "v": 1, "type": "EjectRemovable" }
```
Unmounts the card and sets the eject latch until the card is removed or the device
reboots. **Response:**
```json
{ "v": 1, "type": "EjectRemovable", "accepted": true }
{ "v": 1, "type": "EjectRemovable", "accepted": false, "reason": "busy" }
```
`reason` values: `no_card` (nothing mounted), `busy` (`umount` EBUSY), `failed`.

#### `RemovableStorageChanged` (init → shell, async)
Emitted on every state/size transition with the same `removable` object as
`StatusReport`:
```json
{ "v": 1, "type": "RemovableStorageChanged", "removable": { "state": "empty", "device": null, "fs": null, "label": null, "mount_path": null, "total_bytes": 0, "free_bytes": 0 } }
```
Polling `QueryStatus` remains sufficient; the event is an accelerator.

---

## 8. Protocol Versioning

All messages include `"v": <version_integer>`. The current version is `1`.

**On version mismatch:**
```json
{ "v": 1, "type": "ProtocolError", "reason": "version_mismatch", "supported": [1] }
```
The receiver closes the connection after sending this error.

**Backward compatibility:** A server implementing version N must also accept messages with `"v": M` where M < N, treating unknown fields as ignored. It must not accept `"v": M` where M > N.

---

## 9. Error Handling

All request messages may receive a generic error response:

```json
{ "v": 1, "type": "Error", "reason": "internal_error", "message": "..." }
```

`reason` values: `version_mismatch`, `invalid_message`, `permission_denied`, `internal_error`, `not_implemented`

**Connection loss:** If `playos-init` loses a trusted client connection unexpectedly, it logs the event. This does not affect system operation. Clients should reconnect with exponential backoff.

**Rate limiting:** `playos-init` may reject rapid repeated requests (e.g., rapid `LaunchGame` calls) with `reason: "rate_limited"`.

---

## Network control (Sprint 16)

Wi-Fi rides the same control plane as everything else: the shell sends a request
to `control.sock`, `playos-init` relays it to the trusted **`playos-net`** bridge
(`/run/playos/net/bridge.sock`, `root:playos-trusted` 0660), and the bridge
answers on the same connection. The shell never talks to wpa_supplicant, and
games are not in `playos-trusted`, so they cannot reach either socket.

`playos-net` is the only process that speaks wpa_supplicant's control protocol.
It discovers the wireless interface from `/sys/class/net/*/wireless` — the Ally's
is **`wlp6s0`** (predictable naming), not `wlan0` — and wpa_supplicant's own
control socket is `/run/playos/net/<ifname>`.

| Direction | Message | Fields |
|---|---|---|
| shell → init → net | `ScanNetworks` | — |
| net → shell | `ScanResults` | `networks[]` of `{ssid, security, signal_dbm}` |
| shell → init → net | `ConnectNetwork` | `ssid`, `psk`, `security` (`open`\|`wpa2`\|`wpa3`) |
| net → shell | `ConnectNetworkAck` | `ssid` |
| net → shell | `ConnectNetworkError` | `ssid`, `reason` (`auth_failed`, `no_wpa`, `no_credentials`, …). An empty `psk` means "use the stored profile for this SSID" — S48 |
| shell → init → net | `DisconnectNetwork` | — (keeps the stored profile; S48) |
| shell → init → net | `ForgetNetwork` | `ssid` (deletes the stored profile; S48) |
| net → shell | `ForgetNetworkAck` \| `ForgetNetworkError` | `ssid` (error adds `reason`) |
| shell → init → net | `NetworkStatus` | — |
| net → shell | `NetworkStatusReport` | `state`, `ssid`, `ip`, `signal_dbm` |
| net → shell (async) | `NetworkStateChanged` | `state` (`connecting`\|`connected`\|`disconnected`) |

`state` is derived from wpa_supplicant's `wpa_state` (`COMPLETED` → connected;
`SCANNING`/`ASSOCIATING`/`4WAY_HANDSHAKE`/… → connecting; otherwise
disconnected). Known networks persist as `/data/config/network/<slug>.json`
(0600 — the PSK is never logged) with a `last` pointer that `playos-net` uses to
auto-connect on boot.

Verified on the ROG Ally against the real radio:

    → {"v":1,"type":"ScanNetworks"}
    ← {"v":1,"type":"ScanResults","networks":[
         {"ssid":"messaritisnikhouse","security":"wpa2","signal_dbm":-25},
         {"ssid":"ARRIS-2468_EXT","security":"wpa2","signal_dbm":-77}, … ]}

---

## Bluetooth control (Sprint 99, ADR-0025)

Bluetooth follows the same relay pattern as Wi-Fi: the shell sends a request to
`control.sock`, `playos-init` relays it verbatim to the trusted **`playos-bt`** bridge
(`/run/playos/bt/bridge.sock`, `root:playos-trusted` 0660), and the bridge replies on the
same connection. The bridge talks to BlueZ over the **private** trusted-zone D-Bus
(`/run/playos/dbus/system_bus_socket`); neither the bus nor the bridge is reachable by
games (uid 1001 is not in `playos-trusted`). The message set stays at `"v": 1`.

Commands are synchronous on the wire: the bridge validates and replies `accepted:true` (or
`accepted:false` with a `reason`). Discovery runs for a bounded window and stops itself;
pairing and connect results are reported asynchronously in the next `BtStatusReport`
(`pairing`, `pair_result`, `pair_reason`, `last_*`), so the shell polls `BtStatus` at 1 Hz
while the Input tab or pairing view is open and never blocks on a pairing prompt.

| Direction | Message | Fields |
|---|---|---|
| shell → init → bt | `BtStatus` | — |
| bt → shell | `BtStatusReport` | `supported`, `present`, `adapter`, `powered`, `discovering`, `rfkill_blocked`, `pairing`, `pair_address`, `pair_result` (`""`\|`paired`\|`failed`), `pair_reason`, `last_address`, `last_result` (`""`\|`ok`\|`failed`), `last_reason`, `devices[]` of `{address, name, paired, connected, input, rssi}` |
| shell → init → bt | `BtSetPowered` | `enabled` (bool) → `accepted` + `reason` on failure |
| shell → init → bt | `BtStartDiscovery` | `seconds` (10–30; default 25) → `accepted`; sets `Pairable` for the window and auto-stops |
| shell → init → bt | `BtStopDiscovery` | — → `accepted` |
| shell → init → bt | `BtPair` | `address` → `accepted`; BlueZ `Pair()` runs in the background; result in `BtStatusReport` |
| shell → init → bt | `BtConnect` | `address` → `accepted`; `Device1.Connect()` runs in the background; result in `BtStatusReport` `last_*` |
| shell → init → bt | `BtDisconnect` | `address` → `accepted`/`reason` |
| shell → init → bt | `BtForget` | `address` → `accepted`/`reason` (BlueZ `Adapter1.RemoveDevice`) |

Error `reason` values: `unsupported`, `invalid`, `not_ready`, `rfkill_blocked`, `busy`,
`not_found`, `auth_failed`, `passkey_unsupported`, `pair_failed`, `connect_failed`,
`forget_failed`; `no_bridge` (from init) while the Bluetooth stack is not running (no
adapter, QEMU/Intel, or during startup).

`BtStatusReport.devices[]` lists paired input devices plus discovered input-class/HID
devices (Peripheral/Keypad/Pointing class, HID `0x1124` / HOG `0x1812` UUIDs, or `input-*`
icon). During discovery a device whose class is not resolved yet (`Class=0`) is still listed
when its advertising UUIDs indicate HID/HoG, so BLE controllers are visible before pairing.

`playos-bt` registers a BlueZ `Agent1` with `NoInputNoOutput` for an initiated pairing:
`RequestConfirmation`/`RequestAuthorization`/`AuthorizeService` are accepted only for the
requested device; `RequestPinCode`/`RequestPasskey` are rejected and reported as
`passkey_unsupported` (PIN/passkey UI is parked). After pairing succeeds BlueZ `Trusted` is
set and `Pairable` is cleared. Adapter power persists in `/data/config/bluetooth-power`
(default `1`, applied once `bluetoothd` is ready); a soft rfkill block is cleared when
power-on is persisted, a hard block reports `rfkill_blocked` and never a fake powered state.
Link keys live only under `/data/bluetooth` (`0700 root:root`); factory reset with
`erase_config` stops the stack, clears the directory and restarts it.

---

## Text entry / OSK (designed 2026-09-26)

The OSK is a system service, not a shell widget: any **foreground** client can ask for text, and the
keyboard itself is rendered by `playos-overlay`, so an untrusted game cannot present a fake one
(ADR-0013). This replaces the earlier plan of `zwp_text_input_v3` and compositor-driven visibility,
which assumed Wayland surfaces that first-party clients do not have.

**Flow.** requester → compositor (broker) → overlay renders the keyboard and owns the edit buffer →
compositor → requester.

**Transport (corrected twice).** The first draft said games would request over their lifecycle fd.
They cannot: that fd is a one-byte, init-to-game channel
(`FOREGROUND/BACKGROUND/SUSPEND/RESUME/TERMINATE`) with no way back. The second draft routed
*trusted* clients (the shell) through `control.sock` -> `playos-init` -> compositor while games used
`playos-v1`. Both are wrong for the same reason, and the 2026-09-27 review settled it: **every
first-party client is an SDK-built raylib app.** The shell and games each already own a Wayland
connection and link `libplayos`, so they take the same path, and the compositor — which owns the
overlay and is the only component that knows the foreground client — brokers all of it:

- **requester → compositor** over the `playos_text_v1` global on the client's existing Wayland
  connection (`request_text`).
- **compositor → overlay** over `playos_overlay_v1` (`osk_show` / `osk_hide`); the compositor raises
  the overlay, which is how the OSK appears above a running game *or* the shell.
- **text back**: overlay → compositor (`osk_changed` / `osk_commit` / `osk_cancel`) → the requester,
  and nowhere else.

`playos-init` is **not** in this path at all. Two reasons, not one:

1. **Text entry is focus-routed.** Only the compositor authoritatively knows the foreground client,
   so an init relay would make init hold a second, mirrored copy of focus state to keep in sync.
2. **Text entry carries no system privilege.** `control.sock` brokers capabilities an untrusted
   client must not have (install, A/B update, power, networking). Typing into a field is not one of
   them, and the shell already holds a compositor role — the relay would add no trust boundary, only
   latency and a second implementation of the same feature.

**Who may request.** Any client may bind `playos_text_v1`; the compositor accepts `request_text`
only when the requester's **pid matches the foreground game's pid, or the shell's pid**. The pid
comes from the Wayland connection (`wl_client_get_credentials`), so it is unforgeable. `libplayos`
uses its own Wayland connection for this (not raylib's), which is exactly why the match is by pid
rather than by `wl_client` pointer.

| message | direction | body |
|---|---|---|
| `RequestText` | requester → compositor | `{prompt, max_len, masked}` |
| `TextRequestState` | compositor → requester | `{state: "open" \| "closed"}` |
| `TextChanged` | compositor → requester | `{text}` — the requester mirrors what is typed |
| `TextCommitted` | compositor → requester | `{text}` |
| `TextCancelled` | compositor → requester | `{}` |
| `ShowKeyboard` | compositor → overlay | `{prompt, max_len, masked}` — raises the overlay OSK |

**Rules**

- **Only the foreground client may hold a request.** The compositor checks the requester's pid
  against the foreground game / the shell, so a background game cannot steal the keyboard or focus.
- **The text goes to the requester and nowhere else.** With `masked` set the requester still receives
  the characters — it is the one who asked — but the overlay renders them masked and no other client
  sees them. That is what makes the Wi-Fi passphrase field safe to serve with the same mechanism.
- **The overlay owns the edit buffer**; the requester sees updates and the final commit, so its own
  field shows characters as they are typed.
- **Input suppression is cooperative.** Games read evdev directly (ADR-0013), so a game keeps seeing
  the d-pad while the OSK is up. The SDK reports text-entry-active and gameplay input is expected to
  be suspended; a game that ignores this only sabotages its own input handling, and nothing else
  depends on its restraint.
- **The OSK must keep the shell/overlay marked busy while visible**, since idle redraw is ~8 fps.

**`libplayos` surface (to implement):** `playos_input_request_text(const PlayOSTextRequest *)` and
`playos_input_poll_text(PlayOSTextEvent *)`, following the existing poll-based lifecycle pattern.
The transport lives in the raylib PlayOS backend (`rcore_playos.c`), which already owns the client's
Wayland connection and the generated `playos-v1` bindings; `libplayos` keeps the public API and a
poll queue and calls the backend through a weak hook, so the SDK gains no new Wayland dependency and
one process keeps one Wayland connection.


## Local user profiles (Sprint 21)

Local user profiles ride `control.sock` like every other trusted request. The shell
sends each message with the standard framing (`"v":1`, `"type"`) and receives a
reply on the same connection; `playos-init` owns `/data/config/profiles.json` and
all filesystem profile directories. Full behaviour and acceptance criteria are in
[Sprint 21](sprints/Sprint-21.md).

The implicit profile id `"guest"` is always valid as the target of
`SetActiveProfile`; it never appears in `profiles[]` and cannot be created,
updated, or deleted.

| Message | Request fields | Reply type | Reply fields |
|---|---|---|---|
| `ListProfiles` | — | `ProfilesReport` | `active`, `profiles[]` (`id`, `name`, `color`, `created_at`, `last_active_at`, `linked_account_id`) |
| `CreateProfile` | `name`, `color` | `ProfileCreated` | `profile` |
| `UpdateProfile` | `id`, `name`, `color` | `ProfileUpdated` | `profile` |
| `DeleteProfile` | `id`, `delete_data` (bool) | `ProfileDeleted` | `id`, `active` |
| `SetActiveProfile` | `id` | `ActiveProfileChanged` | `active` |

Examples:

```json
{ "v": 1, "type": "ListProfiles" }
```
```json
{
  "v": 1,
  "type": "ProfilesReport",
  "active": "default",
  "profiles": [
    { "id": "default", "name": "Player 1", "color": "blue",
      "created_at": 1765800000, "last_active_at": 1765800500, "linked_account_id": null },
    { "id": "u1", "name": "Alex", "color": "teal",
      "created_at": 1765800100, "last_active_at": 1765800600, "linked_account_id": null }
  ]
}
```

```json
{ "v": 1, "type": "CreateProfile", "name": "Alex", "color": "teal" }
```
```json
{ "v": 1, "type": "ProfileCreated",
  "profile": { "id": "u1", "name": "Alex", "color": "teal",
               "created_at": 1765800100, "last_active_at": 0, "linked_account_id": null } }
```

```json
{ "v": 1, "type": "UpdateProfile", "id": "u1", "name": "Alexandra", "color": "violet" }
```
```json
{ "v": 1, "type": "ProfileUpdated",
  "profile": { "id": "u1", "name": "Alexandra", "color": "violet",
               "created_at": 1765800100, "last_active_at": 1765800600, "linked_account_id": null } }
```

```json
{ "v": 1, "type": "DeleteProfile", "id": "u1", "delete_data": true }
```
```json
{ "v": 1, "type": "ProfileDeleted", "id": "u1", "active": "default" }
```

```json
{ "v": 1, "type": "SetActiveProfile", "id": "guest" }
```
```json
{ "v": 1, "type": "ActiveProfileChanged", "active": "guest" }
```

Errors:

```json
{ "v": 1, "type": "ProfileError", "reason": "invalid_name" }
```
`reason` values: `not_found`, `invalid_name`, `invalid_color`, `invalid_id`,
`reserved_id`, `game_running`, `io`. A `ListProfiles` reply that would exceed the 64 KiB frame budget returns
`ProfileError` with `reason: "io"` (logged).

Rules:

- `name` is 1–32 UTF-8 bytes after trimming, with no control characters;
  duplicate names are allowed. `color` is one of `blue`, `teal`, `amber`,
  `violet`, `red`, `green`, `pink`, `slate`. Ids are generated by init
  (`default`, `u<N>`) and validated against `[a-z0-9][a-z0-9._-]{0,31}`.
- `CreateProfile` allocates the next `u<N>` from `next_id` and never reuses an
  id. `UpdateProfile` preserves `id`, `created_at`, `last_active_at` and
  `linked_account_id`. `last_active_at` is Unix seconds, `0` when never active;
  `SetActiveProfile` records the current time on the leaving and entering local
  profiles (guest is not stored). Registries lacking the field fall back to
  `created_at` on load.
- `DeleteProfile` rejects `"guest"` (`reserved_id`) and any request while a game
  is running (`game_running`). When the deleted profile is active, init selects
  a fallback (`default` if present, else the first remaining local user, else
  `guest`) and returns it as `active`. `delete_data:true` removes
  `/data/profiles/<id>/` as well; `delete_data:false` leaves the directory for
  manual recovery and logs it.
- `SetActiveProfile` rejects while a game is running. Switching away from
  `guest` or into `guest` makes init wipe `/data/profiles/guest/` first; a wipe
  failure returns `io`. Success persists `active` atomically to `profiles.json`
  before replying.
- `StatusReport` (from `QueryStatus`) includes an optional additive
  `"profile_id"` field with the active profile id.
- The shell opens the user picker before any launch request; no profile message
  is available to games (trusted socket auth unchanged).

---

## PlayOSUniverse account (Sprint 25)

Two channels are added for the on-device `playos-account` daemon; both reuse
the canonical PLOS framing (§4).

### `account.sock` (daemon ↔ shell / init)

`/run/playos/account.sock` is `SOCK_SEQPACKET`, mode `0660`, owner
`root:playos-trusted`. Games run as uid 1001 and cannot connect. The daemon
accepts one request per connection for shell/tooling clients and closes it
after the reply; every reply carries `"v":1`, `"ok"` and `"error"` on failure.

| Type | Request | Reply |
|---|---|---|
| `AccountLinkStart` | `{"profile_id":"default"}` | `{"ok":true,"code":"ABCD-EFGH","url":"…","url_complete":"…","expires_in":600,"interval":5}` or `busy`/`already_linked`/`offline`/`timeout`/`denied`/`io` |
| `AccountLinkPoll` | `{}` | `{"ok":true,"state":"pending|linked|expired|error","account_name":"…","error":"…"}` (never blocks > 2 s) |
| `AccountLinkPassword` | `{"profile_id","email","password"}` | `{"ok":true,"state":"linked","account_name":"…"}` or `invalid_credentials`/`rate_limited`/`already_linked`/`offline`/`bad_profile`/`io` |
| `AccountLinkState` | `{"profile_id":"default"}` | `{"ok":true,"state":"unlinked|linked|reauth_required","linked":bool,"account_name":"…"}` |
| `AccountUnlink` | `{"profile_id":"default"}` | `{"ok":true,"state":"unlinked"}` (local-first; revocation is retried asynchronously) |
| `AccountCancel` | `{}` | `{"ok":true}` |

`AccountGameBind` is an init-only request on the same socket carrying one file
descriptor via `SCM_RIGHTS` (the daemon end of the per-game socketpair):

```json
{ "v": 1, "type": "AccountGameBind", "pid": 1234, "game_id": "bunnymark", "profile_id": "default" }
```

The daemon verifies the peer is root/uid 0, validates `game_id`/`profile_id`,
stores the received fd bound to `(pid, game_id, profile_id)` and replies
`{"ok":true}` (closing the fd on any error). On EOF/HUP the binding is dropped.

### `control.sock` — `AccountLinkChanged`

Sent by the root `playos-account` daemon to init after a local link/unlink:

```json
{ "v": 1, "type": "AccountLinkChanged", "profile_id": "default", "account_id": "<sub or empty>" }
```

Init validates the profile exists and the account id (`[A-Za-z0-9._-]{1,64}`
when non-empty), rewrites `/data/config/profiles.json` atomically (init is the
only writer of `linked_account_id`), and replies
`{"v":1,"type":"AccountLinkChanged","ok":true}` or
`{"v":1,"type":"AccountLinkChanged","ok":false,"error":"bad_profile|bad_account|io"}`.
Deleting a profile also removes its `/data/profiles/<id>/auth/` credentials.

### Per-game `PLAYOS_ACCOUNT_FD`

At launch init creates a `socketpair(AF_UNIX, SOCK_SEQPACKET)`, passes the game
end as `PLAYOS_ACCOUNT_FD`, and binds the daemon end with `AccountGameBind`.
The game's libplayos sends only:

```json
{ "v": 1, "type": "Ticket", "service": "cloud-saves" }
```

and receives:

```json
{ "v": 1, "type": "TicketReply", "ok": true, "ticket": "<opaque JWT>", "expires_in": 280 }
```

or `{"ok":false,"error":"unlinked|reauth_required|offline|timeout|denied"}`.
The daemon derives the game id and profile from the bind record, never from the
request; tickets are verified against the cloud JWKS and cached per
`(profile, account, game, service)`. A game that never receives a ticket keeps
running; the account layer never blocks launch.
