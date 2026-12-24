# Sprint 99 — ROG Ally Bluetooth (MT7922) Radio and Controller Support

**Goal:** Enable Bluetooth on the ROG Ally's MediaTek MT7922 (RZ616) radio using the Linux 7.4
kernel, a minimal BlueZ stack on a private trusted-only D-Bus, and a trusted `playos-bt`
bridge so the user can pair, connect and forget Bluetooth controllers from the shell.

**Primary outcome:** the Ally kernel and rootfs expose `hci0`, boot a private trusted D-Bus +
minimal BlueZ (`bluetoothd` with HID/HOG, no audio), and Settings → Input offers Bluetooth
power, a pairing flow and a paired-device list; a Bluetooth gamepad pairs, connects and
appears as an evdev controller usable by the shell and games; the bus and daemon are
inaccessible to uid 1001 games; QEMU/Intel (no hci0) stay unchanged.

**Status:** 🟡 Specified (2026-12-24) — implementation not started.

**Sequencing:** Fourth sprint of the ROG Ally 7.4 hardware lane (S96–S100); independent of
S96–S98 except shared edits to `board/ally/linux.config` (coordinate the merge order);
depends on [Sprint 89](Sprint-89.md) for the `playos_device_*` capability API
(`wireless.bluetooth` gate). Bluetooth audio is explicitly out of scope (ADR-0007; needs
the post-MVP audio service).
Touches `playos-refdistro` (kernel config, defconfig, packages, `playos-bt`, init
supervision), `playos-init` (supervision + private bus), `playos-runtime` (trusted
wrappers/control surface), `playos-shell` (Settings → Input UI), `playos-spec` (ADR-0023 +
docs) and `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-runtime playos-shell playos-spec playos-memorymap; do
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
`playos-shell/src/screen_settings.c` (Input tab), `playos-memorymap/STATUS.md` §Pins.

### State of the world (condensed — still authoritative)

- **Kernel currently has no Bluetooth:** Ally config has `# CONFIG_BT is not set`,
  `# CONFIG_UHID is not set`, no `BT_HCIBTUSB`/`BT_HIDP`/`BT_HCIBTUSB_MTK`. The Ally radio is
  MT7922 (PCIe Wi-Fi `mt7921e`, USB Bluetooth `0e8d:0608`); 7.4 `btusb_main.c:702-737`
  already lists MT7922 USB IDs. `CONFIG_BT_HCIBTUSB_MTK` (drivers/bluetooth/Kconfig:70)
  enables MediaTek firmware download/initialization; `CONFIG_BT_HIDP` lives in
  `net/bluetooth/hidp/Kconfig`; `CONFIG_UHID` is `drivers/hid/Kconfig:63`.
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
  uses `libplayos-trusted` wrappers, never raw control sockets; games do not link it. Keep
  the new control surface additive `"v": 1`.
- **Bluetooth persists state:** BlueZ keeps link keys in `/var/lib/bluetooth` by default,
  which is on the read-only rootfs. Storage must live on `/data` (e.g. `/data/bluetooth`,
  symlinked or configured into BlueZ), like other persistent state.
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
- **BlueZ writes to `/var/lib/bluetooth`:** point storage at `/data/bluetooth`; ensure the
  directory is created/mounted before `bluetoothd` starts and survives reboot; factory reset
  should clear it along with `/data/config` (check reset scope).
- **`BR2_USE_WCHAR`, threads, `!BR2_STATIC_LIBS`** are BlueZ dependencies; the PlayOS rootfs
  is dynamic (PID 1 is static separately) — verify the Buildroot config resolves; BlueZ
  selects `BR2_PACKAGE_DBUS` (do not duplicate).
- **MTK firmware download is a first-probe step:** without
  `CONFIG_BT_HCIBTUSB_MTK` and MT7922 BT firmware, `hci0` may probe without firmware; verify
  `dmesg | grep -i 'Bluetooth\|btusb\|hci0'` and that `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT`
  is selected. Do not assume the Wi-Fi blob covers BT.
- **No Bluetooth audio:** do not enable A2DP/AVRCP/BlueALSA; ADR-0007 forbids a second audio
  owner. Headset/audio is out of scope; controllers/keyboards only.
- **HID profile paths:** `BT_HIDP` + `UHID` are needed for classic HID and HoG (the older
  `network-options.md` comment lists RFCOMM; HID is HIDP/HoG). Pairing just-works/SSP differs
  by controller; record PIN/passkey cases as out of scope or handle the BlueZ agent prompt.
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
and shell pairing UI; playos-spec and playos-memorymap are read-only except coordinator
close-out S99-T6. Do not implement Bluetooth audio (ADR-0007), do not add a system bus or
systemd, and do not duplicate S96–S98 kernel symbols beyond the BT entries.

DELIVERABLE: Ally kernel enables BT + BREDR + LE + BT_HCIBTUSB + BT_HCIBTUSB_MTK + BT_HIDP
+ UHID; MT7922 BT firmware packaged; private dbus-daemon + minimal BlueZ (HID/HOG, no audio)
on a root:playos-trusted socket under /run/playos; playos-bt trusted bridge supervised by
init with /data Bluetooth storage and additive v1 IPC; Settings → Input pairing/power/
paired-device UI; a Bluetooth gamepad pairs and appears as a usable evdev controller;
uid-1001 cannot reach the bus; QEMU/Intel unchanged; evidence and parked checks recorded.
```

---

## Decisions locked

1. **Kernel:** add to `br2-external/board/ally/linux.config`:
   `CONFIG_BT=y`, `CONFIG_BT_BREDR=y`, `CONFIG_BT_LE=y`, `CONFIG_BT_HCIBTUSB=y`,
   `CONFIG_BT_HCIBTUSB_MTK=y`, `CONFIG_BT_HIDP=y`, `CONFIG_UHID=y` (all `=y`; monolithic
   kernel). Do not enable RFCOMM/OBEX/audio blobs; audit `olddefconfig` and keep other
   targets unchanged.
2. **Firmware/packages:** add `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT=y`; add
   minimal `BR2_PACKAGE_BLUEZ5_UTILS=y` with `PLUGINS_HID=y` (selects HOG), no A2DP/audio/
   OBEX/monitor/test/client unless required for a tool; BlueZ selects `BR2_PACKAGE_DBUS`.
3. **Private trusted D-Bus:** run Buildroot `dbus-daemon` with a private config/socket
   (e.g. `/run/playos/dbus/system_bus_socket`, `0660 root:playos-trusted`, directory `0750`
   or restricted traverse); only `bluetoothd` and `playos-bt` use it via
   `DBUS_SYSTEM_BUS_ADDRESS`; no system bus exists. Record this as a new ADR (private
   trusted D-Bus for Bluetooth; Buildroot `dbus-daemon` replaces the unavailable
   `dbus-broker`), extending ADR-0012's plan.
4. **Trusted bridge:** implement `playos-bt` (in `playos-refdistro/src/playos-bt/`, built
   by a new Buildroot package) using BlueZ on the private bus, exposing a trusted-only bridge
   socket following the `playos-net` pattern. Surface only additive v1 messages:
   `BtStatus`, `BtSetPowered`, `BtStartDiscovery`/`BtStopDiscovery`, `BtPair`, `BtConnect`,
   `BtForget` (wire names finalised in `ipc.h`/spec, replies `accepted`/`error`). Init
   supervises it and does not start it when no Bluetooth controller/`hci0` is present.
5. **Storage:** BlueZ state lives under `/data/bluetooth` (configure/symlink; no writes to
   the read-only rootfs); pairing survives reboot; factory reset clears it with `/data/config`
   as scoped by init's reset list.
6. **Shell UI (v1):** Settings → Input gains Bluetooth controls: adapter enabled toggle,
   `Pair controller` (discovery window, list of discovered input devices, A pairs), paired
   list with Connect/Forget and status; PIN/passkey entry shown only if BlueZ requires it,
   otherwise Just Works; no audio/headset UI. Follow existing cursor/L1-R1/tab rules and hide
   the section when `playos-bt` reports unsupported.
7. **No new game-facing API:** use `libplayos-trusted` wrappers for the shell; keep
   `libplayos` public ABI frozen. Games receive paired controllers only through evdev/libs
   as today. Bluetooth audio is explicitly deferred (ADR-0007).
8. **QEMU/Intel safety:** no hci0 → no dbus/bluez/playos-bt processes, no boot errors; image
   size and boot-time delta measured and recorded.

---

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

- Init creates/owns `/run/playos/dbus/` and starts `dbus-daemon --config-file=<private
  config> --nofork` only when a Bluetooth controller is present (or always? prefer only when
  hci exists, like net daemons; document ordering before bluetoothd/playos-bt). No system
  `/run/dbus` socket; all clients get `DBUS_SYSTEM_BUS_ADDRESS=unix:path=...`.
- `bluetoothd` runs with `--nodetach`, minimal plugins (`hid`, `hog`, maybe `input`),
  storage `/data/bluetooth`; started after dbus; restarted/reaped by init per policy; logs to
  `/data/log/bluetooth.log` (or the supervised stderr log).
- `playos-bt` connects to the private bus, exposes a `SOCK_SEQPACKET` JSON bridge at
  `/run/playos/bt/bridge.sock` (`0660 root:playos-trusted`), and is started/reaped by init;
  the shell reaches it through `playos_trusted_*` wrappers (same relay pattern as
  `playos-net`; choose relay vs direct trusted socket consistently with the existing net
  implementation and document it).
- Commands: status (adapter present/powered, discovering, paired/connected devices with
  name/address/class/battery if available), power toggle, discovery start/stop, pair(address
  or first selected device), connect/disconnect, forget. Pairing uses the BlueZ agent
  (Just Works/SSP; reject/decline unsupported requests; no PIN hardcoding).
- Error cases: no hci0, adapter off, busy, auth failure, already paired, unsupported
  profile; return structured reasons, never hang the shell.

### Shell UI

Settings → Input currently shows controller diagnostics. Add a Bluetooth panel/rows:
- `Bluetooth` On/Off (adapter power; persisted? adapter state can follow; default off until
  user enables or remember last state in a plain file),
- `Pair controller` — starts discovery for a bounded window (e.g. 20–30 s), shows discovered
  input devices, A selects/pairs, B cancels; show pairing status,
- paired devices list: A connect/disconnect, X/Y forget (with confirm), B back.
Use D-pad/L1-R1 conventions; hide the section when no `playos-bt`/hci; keep existing Input
diagnostics working. No audio UI. Provide host tests for state mapping/validation helpers
and UI cursor bounds; screenshots on Ally.

### Security / validation

- Confirm uid 1001 cannot open the private D-Bus socket, bridge socket or control socket;
  verify directory/file ownership/modes and that Landlock/sandbox for games needs no new
  allowlist entry. No new public libplayos symbols.
- Persistence test: pair, reboot, device still paired/auto-connects (or reconnects via
  Connect); `/data/bluetooth` contents prove storage moved off the rootfs.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Ally kernel BT config, MT7922 BT firmware, minimal BlueZ + dbus packages, new `playos-bt` package/source, private dbus/bluetoothd/playos-bt startup config; `/data/bluetooth` |
| `playos-init` | Supervise private dbus-daemon/bluetoothd/playos-bt (only when hci exists), relay/wrappers, structured errors; factory reset scope |
| `playos-runtime` | Trusted-control wrappers/header for Bluetooth status/power/pair/connect/forget; tests |
| `playos-shell` | Settings → Input Bluetooth controls/pairing/paired list; hidden when unsupported; host tests/screenshots |
| `playos-spec` | New ADR for private trusted D-Bus (Buildroot dbus-daemon), Bluetooth contract/Result close-out |
| `playos-memorymap` | Close-out STATUS evidence, docs/pins |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S99-T1 | Kernel BT config (`BT`, `BREDR`, `LE`, `HCIBTUSB`, `HCIBTUSB_MTK`, `HIDP`, `UHID`) + `MEDIATEK_MT7922_BT` firmware; audit olddefconfig; build Ally dev/prod rootfs; verify `hci0`/dmesg | `playos-refdistro` | not started |
| S99-T2 | Package minimal `dbus` + `bluez5_utils` (HID/HOG, no audio) and implement the private trusted D-Bus config/socket (`/run/playos/dbus`) with init supervision; verify no system bus and uid-1001 denial | `playos-refdistro`, `playos-init` | not started |
| S99-T3 | Implement `playos-bt` trusted bridge on the private bus with `/data/bluetooth` storage and additive v1 IPC (`BtStatus`, `BtSetPowered`, discovery, `BtPair`, `BtConnect`, `BtForget`); init relay/wrappers | `playos-refdistro`, `playos-init`, `playos-runtime` | not started |
| S99-T4 | Add shell Settings → Input Bluetooth UI (power, pair controller discovery list, paired connect/forget, status); hide when unsupported; cursor/tab rules | `playos-shell` | not started |
| S99-T5 | Tests + Ally E2E: pair a Bluetooth gamepad (Just Works/SSP), see evdev and libplayos/shell input, connect/disconnect/forget, reboot persistence, no-hci QEMU/Intel path, uid-1001 bus/bridge denial, screenshots/logs; add ADR-0023 private D-Bus note | `playos-init`, `playos-runtime`, `playos-shell`, `playos-refdistro`, `playos-spec`, `playos-memorymap` | not started |
| S99-T6 | Close-out: Result write-up, docs/ADR, spec/refdistro/memorymap pins and roadmap/STATUS update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. Ally kernel `.config` contains the seven BT/UHID symbols as `=y`; `olddefconfig` audit
   shows no unrelated losses; QEMU/emulator/Intel configs unchanged; Ally dev/prod images
   build and `hci0` appears in `dmesg`/sysfs with MT7922 BT firmware loaded.
2. A private D-Bus instance runs under `/run/playos/` on a `root:playos-trusted` socket;
   no system `/run/dbus` socket exists; uid 1001 cannot connect to the D-Bus socket, the
   `playos-bt` bridge, or control.sock, and games need no new Landlock entry. A new ADR
   documents the private dbus-daemon choice.
3. BlueZ (HID/HOG minimal, no audio) and `playos-bt` are supervised by init and start only
   when a Bluetooth controller exists; QEMU/Intel boot with no BT processes and no errors.
4. Settings → Input exposes Bluetooth power/pair/paired-device controls when supported and
   hides them when unsupported; pairing a Bluetooth gamepad succeeds and produces an evdev
   device recognized by `libplayos`/the shell (navigation/input works in a sample game);
   connect/disconnect/forget work; pairing persists across reboot via `/data/bluetooth`.
5. Host ctests pass (init/runtime/shell, zero new warnings), QEMU boot/pivot unchanged,
   production image builds/lints; Result records kernel config, hci0/dmesg, bus/socket
   permissions, pairing/log/screenshot evidence, image-size/boot delta and parked checks
   (audio explicitly out of scope; passkey/PIN controller variants as applicable).

---

## Test Strategy

- **Host (`ctest`):** pure state/validation mapping tests for the Bluetooth bridge/UI; IPC
  mock tests for the new trusted wrappers; existing suites green.
- **QEMU/Intel:** boot/pivot check; no hci0 → no private bus/bluetoothd/playos-bt; UI hides
  the Bluetooth section; no errors/log noise.
- **On device (ROG Ally):** `dmesg`/`ls /sys/class/bluetooth` for hci0; BlueZ/`playos-bt`
  logs; socket mode/owner checks and a uid-1001 probe; pair a real Bluetooth gamepad,
  verify evdev via `evtest`/libplayos/shell navigation and a sample game; disconnect/
  reconnect/forget; reboot persistence; factory-reset storage scope; production image
  build/lint.
- **Not claimed:** Bluetooth audio/headsets (deferred by ADR-0007); every controller vendor's
  passkey flow — record which controllers were tested and park the rest.

---

## Risks

| Risk | Mitigation |
|---|---|
| Private D-Bus accidentally becomes system-visible or games can reach it | Private config/socket under `/run/playos/dbus`, `0660 root:playos-trusted`, no `/run/dbus`; explicit uid-1001 probe and code review; ADR records the exception |
| Buildroot BlueZ dependency/static/wchar issues | Verify `BR2_USE_WCHAR`, threads, `!BR2_STATIC_LIBS`, dbus/libglib2; build early; keep plugins minimal |
| BlueZ writes to read-only `/var/lib/bluetooth` | Redirect storage to `/data/bluetooth` before starting bluetoothd; test reboot/factory reset |
| MT7922 BT firmware not loaded (missing BT firmware/pkg/config) | Select `BR2_PACKAGE_LINUX_FIRMWARE_MEDIATEK_MT7922_BT` and `BT_HCIBTUSB_MTK`; verify dmesg and hci0; check firmware files in rootfs |
| Pairing UX dead-ends (passkey/PIN, BLE vs BR/EDR, unsupported device) | Filter to input-class devices; Just Works/SSP first; show clear failures; no unbounded scan; park untested variants |
| Image size/boot regression from BlueZ+GLib+D-Bus | Measure squashfs/boot; disable unused plugins/tools; keep daemons off when no hci0 |
| Cursor/UI regressions in Settings Input | Host tests for row/cursor bounds; screenshots; hide unsupported rows |
| Shared kernel config conflicts with S96–S98/S100 | Rebase on lane order; only BT symbols here; re-audit olddefconfig after merge |
| Controller input mapping incomplete for new BT pads | Existing hid/evdev + GameControllerDB path; verify axes/buttons via libplayos; add mapping entries only per ADR-0009 if needed |

---

## Result

**Closed:** _pending_ — fill at close-out with kernel config delta, hci0/dmesg, bus/socket
permissions, pair/connect/forget and reboot-persistence evidence, image-size/boot delta,
ADR reference and parked checks.
