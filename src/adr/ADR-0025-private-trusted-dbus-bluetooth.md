# ADR-0025 — Private Trusted-Zone D-Bus for BlueZ (Bluetooth)

**Status:** Accepted (2026-12-26) — Sprint 99 implementation.
**Related:** [ADR-0012](ADR-0012-wifi-stack.md) (Wi-Fi stack and the migration path that anticipated this bus),
[ADR-0007](ADR-0007-audio-stack.md) (single audio owner — Bluetooth audio stays out of scope),
[ADR-0013](ADR-0013-input-delivery.md) (input delivery), Sprint [99](../sprints/Sprint-99.md),
[runtime-ipc.md](../runtime-ipc.md) §Bluetooth control.

## Context

Bluetooth on the ROG Ally is the MediaTek MT7922 radio (`0489:e0f5`, USB), already matched by
kernel 7.4's `btusb` driver. HID controller pairing is the use case: Bluetooth audio is
explicitly deferred (ADR-0007 forbids a second audio owner).

BlueZ is D-Bus-only: modern HID/HoG pairing and `bluetoothd` require a bus. ADR-0012 recorded
this and set the migration path: if D-Bus becomes necessary, introduce a **private bus scoped
to the trusted zone** rather than a system bus. That ADR named `dbus-broker`, but Buildroot's
`dbus-broker` package requires systemd (`BR2_PACKAGE_SYSTEMD`), and PlayOS is a systemd-free
Buildroot image. PlayOS also never executes `/etc/init.d/*` scripts, while Buildroot's `dbus`
and `bluez5_utils` packages install SysV scripts that would start a system bus or a second
`bluetoothd`.

The root filesystem is read-only; BlueZ persists link keys in `/var/lib/bluetooth`, and the
only writable persistent location is `/data`. BlueZ's D-Bus policy file is installed at
`/usr/share/dbus-1/system.d/bluetooth.conf`.

## Decision

1. **One private `dbus-daemon` (Buildroot `dbus`, 1.16.6), never a system bus.** Init creates
   `/run/playos/dbus` (`0770 root:playos-trusted`), an empty `/run/playos/dbus/services`, and
   `/run/playos/dbus.conf` (`0600 root`) with `<type>system</type>`,
   `<listen>unix:path=/run/playos/dbus/system_bus_socket</listen>`, `<auth>EXTERNAL</auth>`,
   an include of BlueZ's `bluetooth.conf`, a root allow policy and no service activation. It
   also creates `/tmp/dbus` (the target of Buildroot's `/var/lib/dbus -> /tmp/dbus` symlink)
   and ensures a machine-id (`/etc/machine-id` or a generated one) before starting.
   `dbus-daemon --config-file=/run/playos/dbus.conf --nofork --nopidfile` runs with uid 0,
   primary gid 1000 and umask `0117`, producing a `0660 root:playos-trusted` socket. There is
   no `/run/dbus` and no system socket.
2. **Only `bluetoothd` and `playos-bt` receive `DBUS_SYSTEM_BUS_ADDRESS`** pointing at the
   private socket. Both run as root. Games (uid 1001) are not in `playos-trusted` and cannot
   open the socket (`0660` in a `0770` directory) or reach `playos-bt`.
3. **`playos-bt` is the trusted bridge** (like `playos-net`): it exposes
   `/run/playos/bt/bridge.sock` (`0660 root:playos-trusted`, dir `0770`), registers a BlueZ
   `Agent1` with `NoInputNoOutput` capability for initiated pairing (SSP/Just Works accepted
   for the requested device only; PIN/passkey rejected as `passkey_unsupported`), applies
   persisted adapter power (`/data/config/bluetooth-power`, default on), handles rfkill
   honestly and bounds discovery (10–30 s, auto-stopped). Init relays the additive `Bt*`
   requests from `control.sock`; the shell uses `libplayos-trusted` wrappers. `libplayos`
   (the game ABI) does not change; paired controllers appear through evdev as today.
4. **Bluetooth storage is redirected to `/data/bluetooth`.** A rootfs-overlay symlink
   `/var/lib/bluetooth -> /data/bluetooth` redirects BlueZ's storage; init creates
   `/data/bluetooth` (`0700 root:root`), and `FactoryReset` with `erase_config` stops the
   Bluetooth stack, removes the directory, and restarts the stack.
5. **Supervision is ordered and adapter-gated.** Init's 1 Hz tick waits (bounded) for an
   `/sys/class/bluetooth/hci*` node, then starts private `dbus-daemon` (waits for the socket)
   → `bluetoothd --nodetach` → `playos-bt`. All three are supervised with the standard
   restart window/count. QEMU/emulator/Intel images have no Bluetooth adapter and never start
   the stack. Buildroot's `S30dbus-daemon` / `S40bluetoothd` scripts are removed by the
   common post-build so no script can start a system bus.
6. **No Bluetooth audio, OBEX, networking, mesh or tooling plugins.** Buildroot's
   `bluez5_utils` is built with HID (which selects HOG) only; `PLUGINS_NETWORK`, audio,
   OBEX, client, monitor, tools and experimental are disabled.
7. **Kernel and firmware on the Ally only:** `CONFIG_BT`, `CONFIG_BT_BREDR`, `CONFIG_BT_LE`,
   `CONFIG_BT_HCIBTUSB`, `CONFIG_BT_HCIBTUSB_MTK`, `CONFIG_BT_HIDP`, `CONFIG_UHID` and the
   `MEDIATEK_MT7922_BT` firmware. Other target kernel configs are unchanged. The device
   profile declares `wireless.bluetooth`, and the `playos_device` probe requires an `hci*`
   node rather than just the class directory.

## Consequences

- The image gains `dbus`, `libglib2` (BlueZ dependency) and minimal `bluez5_utils`; the
  trusted zone gains three supervised daemons, all absent on targets without a radio.
- A private bus exists only for BlueZ. Wi-Fi remains D-Bus-free (`playos-net` + wpa_supplicant
  control socket); no general system bus is introduced and the public control plane is
  unchanged.
- `playos-bt`, not `bluetoothd`, owns persisted power and rfkill policy; BlueZ starts with
  adapter power off until `playos-bt` applies `/data/config/bluetooth-power`.
- Bluetooth audio and PIN/passkey pairing UI remain out of scope; a future audio service
  (ADR-0007) would revisit this bus with audio plugins explicitly.
- Host tests cover the bridge protocol helpers, trusted-client wrappers, profile capability
  probe fixtures, init supervision compilation and the shell UI row model. Real radio
  verification (hci0/firmware, socket permissions, uid-1001 denial, pairing) is on-device.

## References

- [Sprint 99 — ROG Ally Bluetooth (MT7922) Radio and Controller Support](../sprints/Sprint-99.md)
- [ADR-0012 — Wi-Fi Stack](ADR-0012-wifi-stack.md)
- [ADR-0007 — Audio Stack](ADR-0007-audio-stack.md)
- [runtime-ipc.md — Bluetooth control](../runtime-ipc.md)
- [network-options.md §8–§10](../sprints/network-options.md)
