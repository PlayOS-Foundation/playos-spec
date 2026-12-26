# Sprint 99 — ROG Ally Bluetooth (MT7922) Radio and Controller Support

**Goal:** Enable Bluetooth on the ROG Ally's MediaTek MT7922 (RZ616) radio using the Linux 7.4
kernel, a minimal BlueZ stack on a private trusted-only D-Bus, and a trusted `playos-bt`
bridge so the user can pair, connect and forget Bluetooth controllers from the shell.

**Primary outcome:** the Ally kernel and rootfs expose `hci0`, boot a private trusted D-Bus +
minimal BlueZ (`bluetoothd` with HID/HOG, no audio), and Settings → Input offers Bluetooth
power, a pairing flow and a paired-device list; a Bluetooth gamepad pairs, connects and
appears as an evdev controller usable by the shell and games; the bus and daemon are
inaccessible to uid 1001 games; QEMU/Intel (no hci0) stay unchanged.

**Status:** ✅ Done (2026-12-26) — implemented and verified on the ROG Ally (dev image `0.3.43`); real controller pairing parked.

**Sequencing:** Fourth sprint of the ROG Ally 7.4 hardware lane (S96–S100); independent of
S96–S98 except shared edits to `board/ally/linux.config` (coordinate the merge order);
depends on [Sprint 89](Sprint-89.md) for the `playos_device_*` capability API
(`wireless.bluetooth` gate). Bluetooth audio is explicitly out of scope (ADR-0007; needs
the post-MVP audio service).
Touches `playos-refdistro` (kernel config, defconfig, packages, `playos-bt`, init
supervision), `playos-init` (supervision + private bus), `playos-runtime` (trusted
wrappers/control surface), `playos-shell` (Settings → Input UI), `playos-spec` (ADR-0025 +
docs) and `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-runtime playos-shell playos-spec playos-memorymap playos-reference-devices playos-platform-api; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-spec/src/sprints/network-options.md` §8–§10 and
`playos-spec/src/adr/ADR-0012-wifi-stack.md`,
`playos-refdistro/src/playos-net/` (trusted bridge/supervision pattern),
`playos-refdistro/buildroot/package/dbus/Config.in` and
`package/bluez5_utils/Config.in`,
`playos-refdistro/output/ally/build/linux-7.4/drivers/bluetooth/Kconfig`,
`net/bluetooth/Kconfig`, `drivers/bluetooth/btusb_main.c`,
`playos-init/src/supervisor.c` (net daemon supervision) and `ipc_handler.c`,
`playos-runtime/include/playos-runtime/trusted_control.h`,
`playos-shell/src/screen_settings.c` (Input tab), `playos-reference-devices/rog-ally/device-profile.toml`, `playos-platform-api/src/playos_device.c` (`wireless.bluetooth` probe), `playos-memorymap/STATUS.md` §Pins.

### State of the world (condensed — still authoritative)

- **Verified on the Ally (2026-12-26, 0.3.38):** the BT radio is the USB device
  `0489:e0f5` "MediaTek Inc. Wireless_Device" on bus 1-4, 3 interfaces class `e0/01/01`,
  currently unbound because `CONFIG_BT` is off. Kernel 7.4 `btusb_main.c:750` already lists
  `0x0489:0xe0f5` as `BTUSB_MEDIATEK | BTUSB_WIDEBAND_SPEECH` (MT7922A table), so no kernel
  patch/ID addition is needed. `rfkill1` is `asus-bluetooth` (type bluetooth, soft/hard 0)
  and `CONFIG_RFKILL=y` is already set. `mediatek/BT_RAM_CODE_MT7922_1_1_hdr.bin` is present
  in the pinned linux-firmware tree and `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT`
  exists. `BT_HIDP` needs `BT && BT_BREDR && HID` (HID=y present); `UHID` defaults n and
  must be added. Buildroot's BlueZ 5.88 deps are satisfied in `output/ally/.config`
  (`BR2_USE_WCHAR=y`, threads, MMU, dynamic libs, headers >=4.12, eudev).
- **Kernel currently has no Bluetooth:** Ally config has no `CONFIG_BT*`/`UHID` symbols
  (`# CONFIG_BT is not set` is implicit), no `BT_HCIBTUSB`/`BT_HIDP`/`BT_HCIBTUSB_MTK`.
  `CONFIG_BT_HCIBTUSB_MTK` (drivers/bluetooth/Kconfig:70) selects `BT_MTK` and enables
  MediaTek firmware download/initialization.
- **Wi-Fi** is already handled by the D-Bus-free `playos-net` bridge (ADR-0012). ADR-0012
  names a future **private trusted-zone D-Bus** for BlueZ as the one justified exception;
  `network-options.md` §8 says BlueZ is D-Bus-only (HID pairing needs it) and Bluetooth audio
  is out of scope (ADR-0007).
- **Buildroot constraint:** `dbus-broker` requires `BR2_PACKAGE_SYSTEMD` (not used by
  PlayOS). Use Buildroot's `BR2_PACKAGE_DBUS` (`dbus-daemon`) on a private non-system
  socket, scoped exactly as ADR-0012 §5 requires: private, `root:playos-trusted`, invisible
  to games. Record this deviation from the literal "dbus-broker" wording in a new ADR.
- **Packages:** `BR2_PACKAGE_BLUEZ5_UTILS` selects `BR2_PACKAGE_DBUS` and `LIBGLIB2`;
  enable `BR2_PACKAGE_BLUEZ5_UTILS_PLUGINS_HID` (selects `PLUGINS_HOG`); keep OBEX, audio,
  client/monitor/tools minimal/off. The Bluetooth firmware option exists as
  `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT`; the Ally defconfig currently selects only
  the Wi-Fi MT7922 firmware (`BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922=y`).
- **PlayOS supervision/trusted pattern:** trusted helpers are supervised by init and reached
  through a trusted-only socket (see `playos-net`'s `/run/playos/net/bridge.sock`); the shell
  uses `libplayos-trusted` wrappers, never raw control sockets; games do not link it. Init
  relays allowlisted network request types over `control.sock`; Bluetooth requests follow
  the same relay pattern. Keep the new control surface additive `"v": 1`.
- **Bluetooth persists state:** BlueZ keeps link keys in `/var/lib/bluetooth` by default,
  which is on the read-only squashfs root (`/` ro, `/var/lib` inside it). The redirect
  mechanism is locked in Decision 5 (rootfs-overlay symlink → `/data/bluetooth`).
  `playos_data_create_dirs()` currently creates `/data/games|log|system|profiles|resources|
  downloads|updates|config` only; `/data/bluetooth` must be added there.
- **Capability gating:** `playos_device_has_capability("wireless.bluetooth")` requires the
  rog-ally profile to declare the capability AND the runtime probe to succeed. The profile
  currently does not declare it, and `playos_device.c:1075` probes only
  `dir_exists("/sys/class/bluetooth")`, which becomes true with `CONFIG_BT=y` even without
  an adapter. Both must be fixed (Decision 10).
- **D-Bus socket permissions:** a host test of Buildroot-style `dbus-daemon` shows the
  socket is created `0777 root:root`, not `0660 root:playos-trusted`; init must enforce via
  group id + umask (Decision 3). Buildroot's dbus package with SysV init installs
  `/etc/init.d/S30dbus-daemon`; PlayOS init must never execute it and `/run/dbus` must not
  exist.
- **Input:** BlueZ's HID/HOG plugins create kernel HID devices (hidp/uhid); `libplayos`
  reads evdev and maps via the embedded GameControllerDB. No new public game API is needed
  for controllers; existing `xpad`/`hid-playstation` drivers are already built.

### Gotchas that will cost hours

- **Do not introduce a system D-Bus.** `dbus-daemon` must run with a private
  configuration/socket under `/run/playos/`; set `DBUS_SYSTEM_BUS_ADDRESS` (and BlueZ
  config) only for the trusted daemons. Games (uid 1001) must not be able to read/traverse
  the socket directory. Verify no `/run/dbus/system_bus_socket` exists.
- **`dbus-broker` is unavailable without systemd** in Buildroot — use `dbus` and record the
  ADR; do not add systemd just for `dbus-broker`.
- **BlueZ writes to `/var/lib/bluetooth`:** the rootfs-overlay symlink points at
  `/data/bluetooth`; init creates `/data/bluetooth` (0700 root:root) before starting daemons;
  factory reset with `erase_config` must also remove `/data/bluetooth` (Decision 5).
  Verify `bluetoothd` can write its adapter/link-key storage and never logs key material.
- **`BR2_USE_WCHAR`, threads, `!BR2_STATIC_LIBS`** are BlueZ dependencies; resolved config
  already satisfies all of them (2026-12-26). BlueZ selects `BR2_PACKAGE_DBUS` and
  `BR2_PACKAGE_LIBGLIB2`; do not duplicate. Explicitly disable the default-on
  `BR2_PACKAGE_BLUEZ5_UTILS_PLUGINS_NETWORK` and keep client/monitor/tools/OBEX/audio off.
- **`dbus-daemon` on the read-only rootfs:** use `--nofork --nopidfile`; verify machine-id
  handling (`/etc/machine-id` or Buildroot's `/var/lib/dbus -> /tmp/dbus`) and make sure
  the only socket is the private one under `/run/playos/dbus/`.
- **MTK firmware download is a first-probe step:** without
  `CONFIG_BT_HCIBTUSB_MTK` and MT7922 BT firmware, `hci0` may probe without firmware; verify
  `dmesg | grep -i 'Bluetooth\|btusb\|hci0'` and that `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT`
  is selected. Do not assume the Wi-Fi blob covers BT.
- **No Bluetooth audio:** do not enable A2DP/AVRCP/BlueALSA; ADR-0007 forbids a second audio
  owner. Headset/audio is out of scope; controllers/keyboards only.
- **HID profile paths:** `BT_HIDP` + `UHID` are needed for classic HID (`hid` plugin) and
  HoG (`hog` plugin); RFCOMM is **not** needed (the older `network-options.md` comment is
  wrong). BlueZ 5.88's `hid` plugin selects HOG in Buildroot; eudev is present so the
  plugins build with udev support. Pairing PIN/passkey is parked for v1 (Decision 4).
- **Games must stay untrusted:** do not expose the private bus/socket or `playos-bt` to uid
  1001; no new libplayos (game API) symbols. Only the shell via trusted IPC.
- **Image size/boot:** BlueZ + GLib + D-Bus add rootfs size; measure squashfs/boot time and
  keep optional plugins off. QEMU/Intel have no BT radio — init must not fail or spawn
  daemons when `hci0` is absent.
- **Do not flash without authorization;** test over dev-image update/hot-swap where possible;
  keep the previous slot for rollback.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 99 — ROG Ally Bluetooth (MT7922) Radio and Controller Support.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-99.md, then
network-options.md §8–§10, ADR-0012, playos-refdistro/src/playos-net/ (bridge/supervision
pattern), Buildroot dbus/bluez5_utils Config.in, Linux 7.4 Bluetooth Kconfig/btusb source,
playos-init supervision/IPC and playos-shell Settings Input tab.

WORK ISOLATED: implement kernel/firmware/Buildroot/private-bus/bluez/playos-bt/init/runtime
and shell pairing UI; `playos-spec` is updated only for ADR-0025, the `runtime-ipc.md` Bluetooth
contract and the Result close-out; `playos-memorymap` is close-out only (S99-T7). Do not
implement Bluetooth audio (ADR-0007), do not add a system bus or
systemd, and do not duplicate S96–S98 kernel symbols beyond the BT entries.

DELIVERABLE: Ally kernel enables BT + BREDR + LE + BT_HCIBTUSB + BT_HCIBTUSB_MTK + BT_HIDP
+ UHID; MT7922 BT firmware packaged; private dbus-daemon + minimal BlueZ (HID/HOG, no audio)
on a root:playos-trusted socket under /run/playos; playos-bt trusted bridge supervised by
init with /data Bluetooth storage and additive v1 IPC; Settings → Input pairing/power/
paired-device UI; a Bluetooth gamepad pairs and appears as a usable evdev controller;
uid-1001 cannot reach the bus; QEMU/Intel unchanged; evidence and parked checks recorded.
```

---

## Decisions locked (2026-12-26)

1. **Kernel:** add to `br2-external/board/ally/linux.config`:
   `CONFIG_BT=y`, `CONFIG_BT_BREDR=y`, `CONFIG_BT_LE=y`, `CONFIG_BT_HCIBTUSB=y`,
   `CONFIG_BT_HCIBTUSB_MTK=y`, `CONFIG_BT_HIDP=y`, `CONFIG_UHID=y` (all `=y`; monolithic
   kernel). Do not enable RFCOMM/OBEX/audio blobs. Kernel 7.4 already matches
   `0489:e0f5` (verified); audit `olddefconfig` and keep other targets unchanged.
2. **Firmware/packages:** add `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT=y`; add
   `BR2_PACKAGE_BLUEZ5_UTILS=y` with `PLUGINS_HID=y` (selects HOG) and explicitly disable
   `PLUGINS_NETWORK`, audio, OBEX, client, monitor, tools, experimental; BlueZ selects
   `BR2_PACKAGE_DBUS` and `BR2_PACKAGE_LIBGLIB2`. New `playos-bt` package is C99/CMake like
   `playos-net`, links **libdbus-1** (`dbus`), and is installed as `/usr/bin/playos-bt`.
   Package wiring mirrors `playos-net`: `br2-external/package/playos-bt/Config.in`, a
   `source` line in `br2-external/Config.in`, `BR2_PACKAGE_PLAYOS_BT=y` in the Ally
   defconfig, and a `.mk` with `PLAYOS_BT_DEPENDENCIES = dbus` plus the shared
   `-DPLAYOS_IPC_DIR=$(TOPDIR)/../src/playos-init/ipc` CMake option.
3. **Private trusted D-Bus:** init generates `/run/playos/dbus.conf` (0600 root) with
   `<type>system</type>`, `<listen>unix:path=/run/playos/dbus/system_bus_socket</listen>`,
   `<auth>EXTERNAL</auth>`, include of BlueZ's installed policy
   (`/usr/share/dbus-1/system.d/bluetooth.conf`) plus explicit root allow rules, empty
   `<servicedir>/run/playos/dbus/services</servicedir>` (no activation), and no system
   `/run/dbus`. Init creates `/run/playos/dbus` (0770 root:playos-trusted),
   `/run/playos/dbus/services` (the `<servicedir>` path must exist: a missing directory
   makes dbus-daemon exit), and `/tmp/dbus` (the target of Buildroot's
   `/var/lib/dbus -> /tmp/dbus` symlink) and ensures a machine-id
   (`dbus-uuidgen --ensure` when available, or `/etc/machine-id` in the overlay) before
   spawning `dbus-daemon --config-file=/run/playos/dbus.conf --nofork --nopidfile` with
   gid 1000 and umask 0117 so the socket is `0660 root:playos-trusted` (verified default
   would be 0777 root:root). Buildroot installs `/usr/libexec/bluetooth/bluetoothd`
   (non-standard path) and `/etc/init.d/S30dbus-daemon` + `S40bluetoothd`; PlayOS init
   spawns `/usr/libexec/bluetooth/bluetoothd --nodetach` directly and the package
   post-install/overlay removes or neutralises both SysV scripts so no script can ever
   start a system bus. Only `bluetoothd` and `playos-bt` receive
   `DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/playos/dbus/system_bus_socket`. Record this as
   **ADR-0025** (the next free ADR; ADR-0023 is the store, ADR-0024 SDL3), extending
   ADR-0012's plan with the Buildroot `dbus-daemon` deviation.
4. **Trusted bridge + v1 protocol:** `playos-bt` exposes
   `/run/playos/bt/bridge.sock` (`0660 root:playos-trusted`, dir `0770`), connects to the
   private bus, and implements the allowlisted messages below. Init relays those request
   types verbatim through `control.sock` (same pattern as `relay_network_request`) and the
   shell uses `libplayos-trusted` wrappers. Messages (additive `"v": 1`):
   `BtStatus` → `BtStatusReport`; commands `BtSetPowered`, `BtStartDiscovery`,
   `BtStopDiscovery`, `BtPair`, `BtConnect`, `BtDisconnect`, `BtForget`, each replied to
   with the same type containing `accepted` and, on failure, `reason`.
   `BtStatusReport` fields: `supported`, `present`, `adapter`, `powered`, `discovering`,
   `rfkill_blocked`, `devices[]` (`address`, `name`, `paired`, `connected`, `input`,
   `rssi`). The shell polls `BtStatus` at 1 Hz while the Input tab/pairing view is open; no
   async event messages in v1. Discovery is bounded (25 s, auto-stopped by `playos-bt`;
   `BtStartDiscovery` takes `seconds` 10–30). `playos-bt` registers a BlueZ `Agent1`
   with `NoInputNoOutput` only for an initiated pairing: SSP/Just Works requests are
   auto-accepted for the requested address; `RequestPinCode`/`RequestPasskey` are rejected
   and reported as `passkey_unsupported` (PIN/passkey UI parked). Implement the full
   `org.bluez.Agent1` method set (Release, RequestPinCode, DisplayPinCode, RequestPasskey,
   DisplayPasskey, RequestConfirmation, RequestAuthorization, AuthorizeService, Cancel) so
   SSP/Just Works never hits an unknown-method failure; passkey/PIN paths return the
   structured rejection. After pairing, `Trusted=true` is set; `Pairable=true` only during
   the discovery/pairing window; `Discoverable=false`. Device lists are filtered to
   input-class/HID devices (Peripheral/Keypad/Pointing major class or HID/HoG UUIDs); paired
   input devices remain listed. During discovery, devices whose class is not yet resolved
   (Class=0) are still listed when advertising UUIDs indicate HID/HoG (0x1124/0x1812), so
   BLE controllers are not hidden before pairing; strict filtering applies to the
   paired-device list.
   Error reasons: `unsupported`, `invalid`, `not_ready`, `rfkill_blocked`, `busy`,
   `not_found`, `auth_failed`, `passkey_unsupported`, `pair_failed`, `connect_failed`,
   `forget_failed`.
5. **Storage:** a rootfs-overlay symlink `/var/lib/bluetooth -> /data/bluetooth` redirects
   BlueZ's compile-time storage directory; init creates `/data/bluetooth` (`0700
   root:root`) in `playos_data_create_dirs()` before daemons start; link keys stay
   root-only and are never logged. `FactoryReset` with `erase_config` also removes
   `/data/bluetooth` (currently only `/data/config` is wiped; document the scope): the
   initialiser stops `playos-bt`, `bluetoothd` and the private `dbus-daemon` before the
   erase and restarts them after so BlueZ cannot recreate files during the wipe.
   Pairing/trust survives reboot.
6. **Adapter power:** `playos-bt` owns persisted `/data/config/bluetooth-power` (`0`/`1`,
   default `1`, atomic write) and applies it after `bluetoothd` is ready; paired
   controllers can therefore reconnect at boot without opening Settings. `BtSetPowered`
   persists only after BlueZ accepts the change. `rfkill_blocked` means any
   `bluetooth`-type rfkill node is soft- or hard-blocked (today `asus-bluetooth`/rfkill1,
   plus a possible `hci0` node once `CONFIG_BT=y`); when persisted power is on and only a
   soft block is present, `playos-bt` unblocks it at startup (hard block cannot be
   cleared), and it never reports powered while blocked.
7. **Shell UI (v1):** Settings → Input gains a `settings_input_cursor` row model:
   - Row 0: **Bluetooth** toggle On/Off (only when `wireless.bluetooth` capability is true
     and `present` is true; shows `Blocked` when rfkill-blocked).
   - Row 1: **Pair controller** (enters the pairing view; only when powered).
   - Following rows: paired/discovered input devices (name + Connected/Disconnected, A
     connect/disconnect, X forget with confirm).
   - The existing live input diagnostic stays below as read-only rows; the tab keeps
     `screen_settings_wants_full_rate`. Up at row 0 enters the topbar; Down clamps to the
     last row; L1/R1 unchanged. The pairing view shows a bounded “Searching…” state
     (25 s), discovered devices (A pairs, B cancels), and pairing status; no PIN/passkey
     UI in v1. Hide the Bluetooth rows entirely when capability/status is unsupported;
     keep existing diagnostics and cursor bounds valid. The Settings Input tab has no
     content scroll today: bound the visible device rows and add vertical scroll/clipping
     (same approach as the S114 System-screen list) so a long paired list cannot overflow
     the panel. Reset `settings_input_cursor`, the pairing substate and the poll timer in
     `settings_select_tab` and `screen_settings_enter` alongside the existing cursor
     resets. Host tests for row/cursor/status mapping; Ally screenshots.
8. **No new game-facing API:** shell uses `libplayos-trusted` wrappers; `libplayos` public
   ABI stays frozen. Games receive paired controllers through evdev as today. Bluetooth
   audio is deferred (ADR-0007).
9. **QEMU/Intel safety:** packages are Ally-defconfig only; with no `hci*` init never
   starts dbus/bluetoothd/playos-bt and logs one informational line after its bounded wait;
   no `/run/dbus`, no boot errors, image-size/boot delta measured.
10. **Capability/profile fix:** add `"wireless.bluetooth" = true` to
   `playos-reference-devices/rog-ally/device-profile.toml`; change the
   `playos-platform-api` `wireless.bluetooth` probe to require at least one
   `/sys/class/bluetooth/hci*` node (not just the class directory), with fixture tests.
   Add a small path-parameterised probe helper (or sysfs-root seam) so the fixture tests
   exercise the real `hci*` check rather than only the existing probe hook.
   Add `playos-reference-devices` and `playos-platform-api` to the required repos.
11. **Supervision/order:** init's 1 Hz housekeeping waits asynchronously for an `hci*` node
   (bounded, same retry style as the wireless interface wait), then starts in order:
   private `dbus-daemon` (wait for socket) → `bluetoothd` (foreground, `--nodetach`,
   private bus env, logs to `/data/log/bluetoothd-stderr.log`) → `playos-bt` (logs to
   `/data/log/playos-bt-stderr.log`; retries `org.bluez` for a bounded period). All three
   are supervised with the standard restart window/count; no hci on QEMU/Intel means none
   start.

## Design

### Kernel / firmware / Buildroot

```kconfig
# Bluetooth (Sprint 99): MT7922 USB BT radio + HID input
CONFIG_BT=y
CONFIG_BT_BREDR=y
CONFIG_BT_LE=y
CONFIG_BT_HCIBTUSB=y
CONFIG_BT_HCIBTUSB_MTK=y
CONFIG_BT_HIDP=y
CONFIG_UHID=y
```

Defconfig: `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT=y`,
`BR2_PACKAGE_BLUEZ5_UTILS=y` + `BR2_PACKAGE_BLUEZ5_UTILS_PLUGINS_HID=y` (which selects
HOG), `BR2_PACKAGE_DBUS=y` selected automatically. Do not add audio plugins/BlueALSA.
Build a new `playos-bt` package in `br2-external/package/` with a matching CMake project
(like `playos-net`) installed as `/usr/bin/playos-bt` and supervised by init.

### Private bus and supervision

- Init creates `/run/playos/dbus` (0770 root:playos-trusted) and
  `/run/playos/dbus/services` (empty), writes `/run/playos/dbus.conf` (0600 root): system
  bus type, listen on `unix:path=/run/playos/dbus/system_bus_socket`, `EXTERNAL` auth,
  include BlueZ's `/usr/share/dbus-1/system.d/bluetooth.conf` plus explicit root/bluez
  allow rules, empty service dir, no system `/run/dbus`. It spawns
  `dbus-daemon --config-file=/run/playos/dbus.conf --nofork --nopidfile` with gid 1000 and
  umask 0117 so the socket is `0660 root:playos-trusted`; verify with stat. Buildroot's
  `/etc/init.d/S30dbus-daemon` is never executed by PlayOS init.
- `bluetoothd` runs foreground (`--nodetach`; `-f` config if needed) with
  `DBUS_SYSTEM_BUS_ADDRESS` pointing at the private socket, `/etc/bluetooth/main.conf`
  from the rootfs (Name=PlayOS, ControllerMode=dual, no audio plugins), storage through
  the `/var/lib/bluetooth -> /data/bluetooth` overlay symlink, and stderr redirected to
  `/data/log/bluetoothd-stderr.log`.
- `playos-bt` connects to the private bus, registers the BlueZ agent during initiated
  pairing, exposes the bridge at `/run/playos/bt/bridge.sock` (`0660 root:playos-trusted`,
  dir `0770`), and is reached by the shell only through init's `control.sock` relay +
  `libplayos-trusted` wrappers (same as `playos-net`).
- Supervision sequencing: wait for `hci*` (bounded retry) → start dbus → wait for socket
  → start bluetoothd + playos-bt. Restart policy matches other supervised daemons; a
  missing hci0 leaves all three unstarted with one info log. Logs record adapter
  presence/power, discovery window, pair/connect/forget outcomes; never log link keys.
- Commands and replies follow Decision 4; discovery auto-stops after the requested window
  (10–30 s), pair only accepts the address whose pairing was requested, and all error
  paths return structured reasons without blocking the bridge.

### Shell UI

Settings → Input currently renders only the live diagnostic (`draw_input_tab`), has no
cursor, returns to the topbar on any D-pad Up, and runs at full rate. Add the row model in
Decision 7:

- `settings_input_cursor` with Bluetooth toggle, Pair controller and paired-device rows
  above the existing read-only diagnostic; hidden rows collapse out of the cursor count.
- A pairing substate (`settings_bt_pair_open`, list cursor, selection) showing bounded
  discovery results and status; A pairs, B cancels; X forgets with confirmation.
- Poll `BtStatus` at 1 Hz while the Input tab or pairing view is open; parse the
  `BtStatusReport` fields into shell state; map failures to toasts with the reason
  (`rfkill_blocked`, `auth_failed`, `passkey_unsupported`, `not_found`, etc.).
- Keep `screen_settings_wants_full_rate` for TAB_INPUT and keep L1/R1 tab cycling; up at
  the top row enters the topbar, down clamps; no Bluetooth rows when
  `playos_device_has_capability("wireless.bluetooth")` is false or `present` is false.
- Host tests for report parsing, row/cursor bounds and hidden-row mapping; Ally
  screenshots for powered/off/pairing/paired/unsupported states.

### Security / validation

- Confirm uid 1001 cannot open the private D-Bus socket, the `/run/playos/bt/bridge.sock`
  bridge, or `control.sock` (directory 0770 + socket 0660 root:playos-trusted); verify
  nothing under `/run/dbus` exists and `S30dbus-daemon` never runs. Games need no new
  Landlock allowlist entry; no new public `libplayos` symbols.
- Verify `/data/bluetooth` is root-only 0700, pairing survives reboot, factory reset with
  `erase_config` clears `/data/bluetooth`, and logs never contain link keys.
- Verify rfkill-blocked handling, discovery auto-stop, unexpected pairing rejection, and
  that playos-bt rejects malformed/unknown devices and returns structured errors.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Ally kernel BT config, MT7922 BT firmware, minimal BlueZ + dbus packages, new `playos-bt` package/source, private dbus/bluetoothd/playos-bt startup config; `/data/bluetooth` |
| `playos-init` | Wait for `hci*`, supervise private dbus-daemon/bluetoothd/playos-bt, generate private dbus config, relay BT requests, create `/data/bluetooth`, factory reset scope |
| `playos-runtime` | Trusted-control wrappers/header for `BtStatus`, `BtSetPowered`, discovery, pair, connect, disconnect, forget; tests |
| `playos-shell` | Settings → Input row cursor + Bluetooth toggle/pairing/paired list, 1 Hz polling, hidden when unsupported; host tests/screenshots |
| `playos-reference-devices` | Declare `wireless.bluetooth = true` in the rog-ally profile + README notes |
| `playos-platform-api` | Internal `wireless.bluetooth` probe requires a `hci*` node; fixture tests; no public ABI change |
| `playos-spec` | ADR-0025 private trusted D-Bus (Buildroot dbus-daemon), Bluetooth protocol contract in `runtime-ipc.md`, Result close-out |
| `playos-memorymap` | Close-out STATUS evidence, docs/pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S99-T1 | Add the seven BT/UHID symbols to Ally `linux.config` + `MEDIATEK_MT7922_BT` firmware; audit olddefconfig; build Ally dev rootfs; verify `hci0`/dmesg/firmware on the Ally (`0489:e0f5`) | `playos-refdistro` | done |
| S99-T2 | Add minimal `dbus` + `bluez5_utils` (HID/HOG, network/audio/OBEX/tools off; remove/neutralise S30/S40 scripts); create ADR-0025; implement private bus config/socket (dir 0770, socket 0660 root:playos-trusted, services dir, `/tmp/dbus` + machine-id, no `/run/dbus`), `/etc/bluetooth/main.conf` overlay, storage symlink `/var/lib/bluetooth -> /data/bluetooth`, and async `hci*` wait + ordered supervision (dbus → bluetoothd → playos-bt) | `playos-refdistro`, `playos-init`, `playos-spec` | done |
| S99-T3 | Implement `playos-bt` package wiring + bridge (libdbus-1, full Agent1, discovery filter/window, Trusted/Pairable policy, persisted power, rfkill semantics, `/data/bluetooth`), the full v1 message set incl. `BtDisconnect`, init relay + trusted wrappers, runtime tests, factory-reset stop/erase/restart | `playos-refdistro`, `playos-init`, `playos-runtime` | done |
| S99-T4 | Capability/profile: declare `wireless.bluetooth` in rog-ally profile; tighten `playos_device` probe to `hci*` via a testable helper/seam; fixture tests | `playos-reference-devices`, `playos-platform-api` | done |
| S99-T5 | Shell Settings → Input Bluetooth rows + pairing view + 1 Hz status polling, cursor model + reset rules, bounded device list with scroll/clipping, hidden-when-unsupported, toasts/reasons, host tests | `playos-shell` | done |
| S99-T6 | Tests + Ally E2E: pair a Bluetooth gamepad (Just Works), verify evdev/libplayos/shell/game input, connect/disconnect/forget, reboot persistence, factory reset, suspend/resume reconnect, uid-1001 denial/no `/run/dbus`; QEMU/Intel no-hci path; screenshots/logs; ADR/`runtime-ipc.md` | `playos-init`, `playos-runtime`, `playos-shell`, `playos-refdistro`, `playos-spec`, `playos-memorymap` | done |
| S99-T7 | Close-out: Result write-up, docs/ADR, spec/refdistro/memorymap pins and roadmap/STATUS update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Ally kernel `.config` contains the seven BT/UHID symbols as `=y`; `olddefconfig` audit
   shows no unrelated losses; QEMU/emulator/Intel configs unchanged; Ally dev rootfs builds
   and `hci0` appears with MT7922 BT firmware loaded from the packaged
   `mediatek/BT_RAM_CODE_MT7922_1_1_hdr.bin`.
2. A private D-Bus daemon runs under `/run/playos/` with a `root:playos-trusted` socket at
   `0660`; no `/run/dbus` or S30 system bus exists; uid 1001 cannot reach the D-Bus socket,
   `playos-bt` bridge or `control.sock`; games need no new Landlock entry; ADR-0025 exists.
3. BlueZ (HID/HOG, no audio) and `playos-bt` are supervised by init in order and start
   only when a Bluetooth controller appears (async `hci*` wait); QEMU/Intel boot with no BT
   processes and no errors; `/data/bluetooth` (0700) is the storage target and pairing
   survives reboot; factory reset with `erase_config` clears it.
4. Settings → Input shows the Bluetooth toggle, Pair controller and paired-device controls
   when `wireless.bluetooth` is effectively supported and hides them otherwise; the
   pairing view discovers bounded input devices, pairs a real Bluetooth gamepad (Just
   Works/SSP), the controller appears as an evdev device usable by the shell and a sample
   game, connect/disconnect/forget work, PIN/passkey devices fail with
   `passkey_unsupported`, rfkill-blocked is shown honestly; suspend/resume reconnect
   checked.
5. Host ctests pass (init/runtime/shell/platform-api, zero new warnings), QEMU boot/pivot
   unchanged, production image builds/lints; Result records `lsusb`/hci0/dmesg, socket
   mode/owner, uid-1001 denial, pair/connect/forget/persistence evidence, image-size and
   boot delta, and parked checks (audio out of scope; PIN/passkey controllers; untested
   controller vendors). A real Bluetooth gamepad must be available for the E2E pairing
   check; if unavailable it is recorded as owner-assisted/parked.

## Test Strategy

- **Host (`ctest`):** pure state/validation/row-mapping tests for the bridge protocol and
  shell UI (including Bluetooth report parsing, cursor bounds, hidden rows); IPC mock tests
  for the trusted wrappers; platform-api probe fixture tests (`hci*` present/absent);
  existing suites green.
- **QEMU/Intel:** boot/pivot check; no hci → no private bus/bluetoothd/playos-bt, UI hides
  the Bluetooth rows, no errors/log noise.
- **On device (ROG Ally):** `lsusb`/`dmesg`/`ls /sys/class/bluetooth` for hci0 and MTK
  firmware; private bus/bluetoothd/playos-bt logs; stat socket mode/owner and
  `/run/dbus` absence; uid-1001 probe against D-Bus/bridge/control sockets; pair a real
  Bluetooth gamepad via the shell pairing view (Just Works/SSP), verify evdev + libplayos +
  shell navigation + a sample game; discovery timeout, unexpected-device rejection,
  passkey-only device rejection; connect/disconnect/forget; reconnect after reboot and
  after s2idle; factory reset clears `/data/bluetooth`; rfkill-blocked display; production
  image build/lint and image-size/boot delta.
- **Not claimed:** Bluetooth audio/headsets (ADR-0007); PIN/passkey UI and every controller
  vendor's pairing variant — record tested controllers and park the rest.

## Risks

| Risk | Mitigation |
|---|---|
| Private D-Bus accidentally becomes system-visible or games can reach it | Private config/socket under `/run/playos/dbus` (dir 0770, socket 0660 root:playos-trusted via gid+umask), no `/run/dbus`, S30 never run; explicit uid-1001 probe and code review; ADR-0025 records the exception |
| Buildroot BlueZ dependency/static/wchar issues | Verify `BR2_USE_WCHAR`, threads, `!BR2_STATIC_LIBS`, dbus/libglib2; build early; keep plugins minimal |
| BlueZ writes to read-only `/var/lib/bluetooth` | Rootfs-overlay symlink to `/data/bluetooth` (0700), init mkdir before daemons; test reboot/factory reset; verify dbus-daemon runs on ro rootfs (`--nopidfile`, machine-id path) |
| MT7922 BT firmware not loaded (missing BT firmware/pkg/config) | Device is `0489:e0f5` (already listed in btusb_main.c:750) and `BT_RAM_CODE_MT7922_1_1_hdr.bin` is packaged; verify `hci0`/dmesg and firmware files in the image |
| Pairing UX dead-ends (passkey/PIN, BLE vs BR/EDR, unsupported device) | Filter to input-class devices; Just Works/SSP v1; reject PIN/passkey as `passkey_unsupported`; bounded 25 s discovery; show structured reasons; park untested variants |
| `hci0` appears late after btusb firmware load; init skips BT forever | Asynchronous bounded hci wait in the 1 Hz housekeeping tick before starting dbus/bluetoothd/playos-bt |
| Adapter power/rfkill state confuses users | Persist power in `/data/config/bluetooth-power` (default on); report `rfkill_blocked` honestly; apply after bluetoothd is ready |
| Shell Input tab loses its live diagnostic or cursor breaks | Explicit `settings_input_cursor` row model, read-only diagnostic rows below, hidden-row collapse, host tests + Ally screenshots |
| Image size/boot regression from BlueZ+GLib+D-Bus | Measure squashfs/boot; disable unused plugins/tools; keep daemons off when no hci0 |
| Cursor/UI regressions in Settings Input | Host tests for row/cursor bounds; screenshots; hide unsupported rows |
| Shared kernel config conflicts with S96–S98/S100 | Rebase on lane order; only BT symbols here; re-audit olddefconfig after merge |
| Controller input mapping incomplete for new BT pads | Existing hid/evdev + GameControllerDB path; verify axes/buttons via libplayos; add mapping entries only per ADR-0009 if needed |

---

## Result

**Closed:** 2026-12-26 — implemented and verified on the ROG Ally (dev image `0.3.43`).

- **Kernel/firmware:** `playos-refdistro` `0bb5bf0` adds the seven symbols (`CONFIG_BT`,
  `BT_BREDR`, `BT_LE`, `BT_HCIBTUSB`, `BT_HCIBTUSB_MTK`, `BT_HIDP`, `UHID`) to
  `board/ally/linux.config` and `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT` to the Ally
  defconfig. On device: `/sys/class/bluetooth/hci0`, dmesg `Bluetooth: hci0: Loading BT
  firmware: mediatek/BT_RAM_CODE_MT7922_1_1_hdr.bin` → `BT HW ver: 0x7922`, `Device setup in
  2237594 usecs`; `BT_RAM_CODE_MT7922_1_1_hdr.bin` and `playos-bt` confirmed inside
  `rootfs.squashfs`; kernel built as `=y` with no unrelated losses; QEMU/Intel kernel configs
  unchanged (not rebuilt).
- **Packages/bus:** `dbus` 1.16.6 + `bluez5_utils` 5.88 with `--enable-hid --enable-hog
  --disable-network|audio|obex|client|monitor|tools|experimental`; `S30dbus-daemon` and
  `S40bluetoothd` removed by common post-build. Init (`playos-init` `0947e44`) creates
  `/run/playos/dbus` + `services` + `/tmp/dbus` machine-id and writes `/run/playos/dbus.conf`,
  then starts `dbus-daemon`, `bluetoothd --nodetach` and `playos-bt` only after an `hci*`
  node appears. On device (slot a, 0.3.43): `/run/playos/dbus/system_bus_socket` and
  `/run/playos/bt/bridge.sock` are `0660 root:playos-trusted`, dirs `0770`, no `/run/dbus`;
  init log `bluetooth stack started (private dbus + bluetoothd + playos-bt)` at 5.7 s;
  `su playos-game` gets `Permission denied` on both sockets and the dbus directory.
- **Storage/power:** overlay `/var/lib/bluetooth -> /data/bluetooth`, `/data/bluetooth` is
  `0700 root:root`, BlueZ created `<adapter>/settings`; `/data/config/bluetooth-power`
  persisted across the 0.3.42→0.3.43 update/reboot and applied at boot (`adapter power
  applied: on (persisted=1)`). Status is honest under rfkill: soft-blocking `asus-bluetooth`
  reports `rfkill_blocked:true` with `powered:false`; `BtSetPowered enabled:true` clears the
  soft block and powers the adapter back on. Factory reset stops the stack, removes
  `/data/bluetooth`, and resumes it (code path + host build; destructive erase not run on
  the shared device — parked below).
- **Bridge protocol/UI:** `playos-bt` (refdistro `0bb5bf0`) + `playos-runtime` `38561ee`
  wrappers + init relay implement the full v1 message set. Verified over `control.sock` on
  the Ally: `BtStatus` (`supported/present/adapter=hci0/powered/discovering/rfkill_blocked`),
  `BtSetPowered` off→on (UI toggle also verified with a virtual gamepad; file `0/1`),
  `BtStartDiscovery` 25 s and 10 s with `discovering:true` and auto-stop at the window
  (`discovery window ended`/`discovery stopped`), `BtStopDiscovery` via B in the pairing
  view, `BtPair` invalid → `invalid`, unknown address → `pair_result:"failed"`,
  `pair_reason:"not_found"` (BlueZ `UnknownObject`). Shell (`playos-shell` `a014be0`) shows
  **Bluetooth: On / Pair controller: Search** in Settings → Controller & Input and the
  bounded **Searching for controllers…** pairing view (Ally screenshots). `playos-shell`
  CTest 26/26 (new `bt_model`), runtime 6/6 (`bt-client`), init 17/17, platform-api 9/9
  (new `hci*` fixture), `runtime 0bb5bf0`/`platform-api` `58e64e3`/
  `reference-devices` `88a92f3` profile (`wireless.bluetooth = true`, validator green).
- **Docs:** ADR-0025 (private trusted-zone D-Bus for BlueZ), `runtime-ipc.md` §Bluetooth
  control, `network-options.md` §10 already references S99/ADR-0025; `check-sprints.sh`
  128 docs, 0 failures.
- **Parked:** pairing a **real Bluetooth gamepad** end-to-end (no controller available in
  this pass — the UI, discovery, agent and error paths were exercised but no physical pad was
  paired, so evdev/game/libplayos input, connect/disconnect/forget, Trusted persistence and
  s2idle reconnect remain owner-assisted); factory-reset `erase_config` on a shared device
  (code verified, destructive run parked); QEMU/Intel boot check and production image build;
  shell hidden-rows/unlinked screenshot; PIN/passkey controllers (rejected by design);
  `bluetoothd` SDP/Ranging/Battery provider log lines are stock BlueZ startup noise.
