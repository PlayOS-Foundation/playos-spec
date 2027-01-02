# Sprint 168 — Networking and Bluetooth Maturity

**Goal:** Make connectivity reliable and diagnosable: captive-portal detection and sign-in flow, robust Wi-Fi reconnect/DNS/hidden/WPA3 handling plus diagnostics, verified Bluetooth gamepad pairing and reconnect-after-suspend, multi-controller connectivity behavior, and a polished dev SSH bringup UX.

**Primary outcome:** `net_health`/`playos-net` detect captive portals/DNS failures and the shell offers a sign-in flow (OSK) with clear status; hidden SSID/WPA3 networks and reconnect-after-update/reboot are tested and fixed; Network screen shows diagnostics (signal/RSSI, IP, gateway, DNS, captive state); Bluetooth pairing of a real gamepad works end-to-end with trust persistence and reconnect after suspend (recorded or parked), multi-controller connect works; dev SSH bringup status is visible/documented (dev images only).

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Touches `playos-refdistro` (`src/playos-net`, `src/playos-bt`, kernel/BlueZ configs, dev SSH bringup), `playos-init` (`net_health.c`), `playos-shell` (Network/Bluetooth/Developer screens), `playos-spec`, `playos-memorymap`. Hardware/Bluetooth evidence is device-gated; no production SSH/Bluetooth policy loosening.

**Sequencing:** Phase 3 of Lane V; depends on shipped S16/S114 Wi-Fi, S99/S115 Bluetooth, S19 time, S159 reconnect regression, S161 test harness; runs alongside/after S165–S167; no kernel feature additions without config review.
---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-shell playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/sprints/Sprint-16.md`, `Sprint-114.md`, `Sprint-99.md`, `Sprint-115.md`, `Sprint-159.md`, `Sprint-161.md`; `playos-refdistro/src/playos-net/` and `src/playos-bt/`; `playos-init/src/net_health.c`; `playos-shell/src/{screen_network_view.c,bt_model.c,screen_settings.c,dev_model.c}`; `playos-refdistro/scripts/` SSH bringup; `playos-memorymap/STATUS.md` §Parked checks (#22b S114, #22c S99, #22d, #22e).

### State of the world (condensed — still authoritative)

- **Wi-Fi stack:** `playos-net` (wpa_supplicant + dhcpcd, D-Bus-free) + `playos_init` net_health; S114 fixed warm-reboot association (boot ARP probe + bounded network-stack restart + stale-wpa reconnect fix) verified over 3 warm reboots; S84 noted one post-update manual reconnect observation; Network screen exists in shell (S16/S29).
- **Bluetooth:** S99 added BlueZ over private trusted D-Bus + minimal `playos-bt` bridge; S115 added dedicated Bluetooth Settings tab (On/Off/Blocked, Pair device, paired list); S99 parked real gamepad pairing E2E, trust persistence/reconnect after suspend, multi-controller; S115 parked real paired-device row screenshot.
- **Diagnostics:** Network screen shows connection status; no captive-portal detection/probe, no full RSSI/IP/gateway/DNS diagnostics panel, hidden/WPA3 coverage unverified; dev SSH bringup exists on dev images (`playos-ssh-bringup` / docs) without shell status surface.
- **No production SSH:** SSH is dev-image only; keep it out of production and do not expose new network services.

### Gotchas that will cost hours

- **Wi-Fi after reboot/update is historically fragile:** keep the S114 net_health/stale-wpa behavior; any change must re-run warm/cold reboot and post-update reconnect tests (QEMU where possible, Ally recorded).
- **No NetworkManager/iwd D-Bus stack:** `playos-net` is wpa_supplicant+dhcpcd without D-Bus; keep it small and D-Bus-free; BlueZ is the only allowed private trusted D-Bus service.
- **Captive portal sign-in must be safe:** never auto-open arbitrary URLs without showing the portal URL; use OSK text entry, handle HTTPS/DNS probes with timeouts, and never trust responses for sensitive data.
- **Bluetooth pairing can block/flap:** keep bounded discovery/auto-stop and pairing timeouts from S99; never auto-trust unknown devices; verify trust persistence across reboot/suspend.
- **Dev SSH is dev-only:** never add enabled SSH to production images; surface status/warnings only in Developer settings on dev images; avoid logging credentials.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 168 — Networking and Bluetooth Maturity.

START HERE: read playos-spec/src/sprints/Sprint-168.md, S16/S114/S99/S115, then playos-net/net_health/playos-bt and shell Network/Bluetooth screens.

WORK ISOLATED: implement in playos-refdistro, playos-init and playos-shell; close-out S168-T6 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: captive-portal/DNS detection + sign-in UI with OSK, hidden/WPA3/reconnect fixes + Network diagnostics screen, BT gamepad pairing E2E/reconnect/multi-controller (recorded or parked), dev SSH bringup UX, tests/evidence/docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb && git -C playos-init status -sb && git -C playos-shell status -sb, then read net_health.c, playos-net/playos-bt scripts and shell Network/Bluetooth models.
```
---

## Decisions locked

1. **Capture portal detection is a bounded probe:** net_health/playos-net performs an explicit connectivity/DNS/captive check with timeouts; the shell displays the portal state and opens a documented sign-in step using the OSK — no hidden auto-navigation.
2. **Wi-Fi scope:** support hidden SSID and WPA3/SAE where wpa_supplicant/kernel config permits; expose clear errors for unsupported/invalid credentials and retry/backoff; keep D-Bus-free stack.
3. **Diagnostics screen:** show connection state, SSID/security type, RSSI/signal, IPv4/IPv6 addresses, gateway, DNS and captive status (read from existing tools/files; no new daemon unless required by spec/ADR).
4. **Bluetooth policy:** trust persistence/reconnect-after-suspend for explicitly paired devices; bounded discovery; no automatic trust/authorization; multi-controller connects supported by existing BlueZ/bt bridge and verified.
5. **SSH:** strictly dev images; Developer settings shows status and guidance (runbook) without exposing secrets; production unchanged.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `playos-net`/net scripts: captive/DNS probe support, hidden/WPA3 handling/retry, diagnostics data; `playos-bt`/BlueZ config if needed; dev SSH bringup status/runbook; QEMU/scripts. |
| `playos-init` | `net_health.c`: captive/DNS state, reconnect regressions, unit tests; integration with shell status source. |
| `playos-shell` | Network screen diagnostics + captive sign-in flow (OSK), Bluetooth pairing/reconnect/multi-controller UX/errors, Developer SSH status; strings for S166; tests. |
| `playos-spec` | Networking/Bluetooth contract notes + Sprint 168 Result. |
| `playos-memorymap` | STATUS parked checks (#22b–e) + Result pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S168-T1 | Captive-portal + DNS failure detection in net_health/playos-net with bounded probes and shell sign-in flow (OSK); tests/QEMU fixtures | `playos-init, playos-refdistro, playos-shell` | not started |
| S168-T2 | Wi-Fi robustness: hidden SSID, WPA3/SAE support/error handling, retry/backoff, reconnect-after-update/reboot regression tests | `playos-refdistro, playos-init` | not started |
| S168-T3 | Network diagnostics screen: SSID/security, RSSI, IPs, gateway, DNS, captive status, reconnect action; shell + data source + tests | `playos-shell, playos-refdistro` | not started |
| S168-T4 | Bluetooth maturity: real gamepad pairing E2E, trust persistence, reconnect after suspend/reboot, multi-controller; UX/error polish + recorded or parked evidence | `playos-shell, playos-refdistro` | not started |
| S168-T5 | Dev SSH bringup UX/status (dev-only) + docs; verify production images have no SSH | `playos-refdistro, playos-shell` | not started |
| S168-T6 | Close-out: result write-up, pins, roadmap/STATUS updates | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. net_health/playos-net detect captive-portal and DNS failure states; shell shows the state and offers a bounded sign-in flow using OSK; QEMU/fixture tests cover states.
2. Hidden-SSID and WPA3 handling is implemented/tested where supported (clear errors otherwise); reconnect after reboot/update passes QEMU/rehearsal and recorded/noted for hardware.
3. Network screen displays diagnostics (SSID/security, RSSI, addresses, gateway, DNS, captive) and reconnect action from real sources; no fabricated values.
4. Bluetooth gamepad pairing/trust persistence/reconnect-after-suspend/multi-controller behavior is verified end-to-end on hardware (recorded) or explicitly parked with steps; pairing UX/errors improved.
5. Dev-image SSH bringup status exists and production images contain no SSH; docs/spec/STATUS/Result updated; existing network/BT tests stay green.

## Test Strategy

- **Host:** init net_health tests, shell Network/Bluetooth model tests with fixture data, script `bash -n`/logic checks.
- **QEMU/local:** scripted Wi-Fi/captive/DNS fixtures; dev-image SSH bringup check; shell screenshots/diagnostics with fixture data.
- **On device (ROG Ally):** real Wi-Fi reboot/update reconnect, Bluetooth gamepad pair/suspend/resume/multi-controller, user-facing captive flow — recorded or parked.

## Risks
| Risk | Mitigation |
|---|---|
| Captive portal false positives / insecure flows | Use explicit probe endpoints with timeouts, show URL/user action, never auto-submit credentials; tests for offline/DNS-failure states |
| Wi-Fi regression after net_health changes | Keep S114 protections, add regression tests and QEMU/local scripts; verify post-update reconnect |
| Bluetooth flakes/hangs | Bounded discovery/pairing timeouts, trusted-only auto-reconnect, manual retry path, device evidence honesty |
| Dev SSH leaking into production | Keep image/profile separation, add artifact checks/docs; no production changes |

## Result

Not yet — filled at close-out.
