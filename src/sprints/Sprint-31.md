# Sprint 31 — Network A/B Update via Dev Companion (dev-only)

**Goal:** Let a developer deliver a newly built rootfs to an already-installed dev Ally over SSH — `playos-dev update <bundle>` — reusing init's signed A/B update engine, so rootfs-only changes no longer require burn USB → boot installer → reinstall.

**Primary outcome:** a dev-signed `.playosb` uploaded by the companion tools is written to the inactive slot by `playos-init`, `boot.json` flips to it, the device reboots into the new rootfs with `/data` intact, and a tampered bundle leaves the active slot untouched.

**Status:** 🟡 Specified (2026-12-04) — implementation deliberately deferred.

**Sequencing:** Builds on [Sprint 11](Sprint-11.md) (signed A/B engine), [Sprint 29](Sprint-29.md) (current shell surface) and [Sprint 30](Sprint-30.md) (dev companion). It touches `playos-refdistro` (`playos-devd`), `playos-tools` (`playos-dev` CLI/MCP) and `playos-spec` (this sprint + protocol doc). It does **not** replace [Sprint 23](Sprint-23.md) (production internet updates) and must never ship in a production image. Parallel-safe with product sprints.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-refdistro playos-tools playos-init; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [dev-companion-protocol.md](../dev-companion-protocol.md),
[Sprint 30](Sprint-30.md), [ADR-0015](../adr/ADR-0015-dev-companion.md), this sprint,
`playos-init/src/update.c`, `playos-refdistro/src/playos-devd/main.c`, and
`playos-tools/tools/playos-dev/playos_dev.py`.

### State of the world (condensed — still authoritative)

- **init already implements the whole update:** `ApplyUpdate` over `/run/playos/control.sock` accepts only `/data/updates/*.playosb`, verifies the `PBS1` header, payload SHA-256 and trailing HMAC-SHA256, writes the payload to the inactive `playos-a`/`playos-b` partition, then flips `boot.json`. The 3-strike rollback from S11.5 protects a bad boot.
- **The bundle is built by `make update-bundle`** → `output/images/playos-<version>.playosb` from `output/ally/images/rootfs.squashfs` via `scripts/create-update-bundle.sh` (dev HMAC key).
- **EFI updates are a stub:** `update_apply_at()` logs `write_efi (stub)`. On the Ally the kernel and initramfs live in `EFI/BOOT/BOOTX64.EFI`, *outside* the squashfs — so this sprint covers rootfs-only changes. Kernel, bootloader, initramfs and partition-layout changes still need the USB installer.
- **`playos-devd` runs as root on dev images only** (marker `/etc/playos/devd.enable`), bound to loopback behind an SSH tunnel with a per-boot token. Its upload path (`upload_begin/upload_chunk`) already verifies SHA-256 while streaming.
- **Current upload limits are wrong for bundles:** `DEVD_MAX_UPLOAD` is 64 MiB and only `binary`/`assets_tar` kinds are accepted. The current `rootfs.squashfs` is ~58 MiB, so a bundle is already within a few MiB of the cap and will exceed it as the rootfs grows.
- **The control socket is `SOCK_SEQPACKET`, 0660 `root:playos-trusted`, peer check uid 0 or gid 1000.** Frame = `"PLOS"` magic + little-endian length + JSON with `"v":1` and `"type"`. devd is root, so it may connect.
- **`ApplyUpdate` ack semantics:** init answers `ApplyUpdateAck` immediately, then runs the apply synchronously on that connection. `UpdateProgress`/`UpdateComplete`/`UpdateError` are emitted to the **shell listener**, not to the caller. The caller sees the connection close when the handler returns.
- **A game running blocks the update** (`ApplyUpdate rejected: game running`).
- **`/data` survives A/B updates**; the rootfs is read-only.
- **Devd is excluded from production** and has a build-time absence assertion.

### Gotchas that will cost hours

- **Do not raise the global 64 MiB cap blindly.** A bundle is ~58 MiB today; give the new bundle kind its own cap (e.g. 256 MiB) and keep binary/assets uploads at 64 MiB. Enforce the cap at `upload_begin` **and** while streaming.
- **Do not deliver progress through the control socket.** The apply runs on the caller's connection but emits events to the shell. Treat "connection closed after ack" as *applied*, then read `/EFI/playos/boot.json` to confirm the active slot and version.
- **Do not write `/EFI` or the slots from devd.** The only writer is init; duplicating that logic in a dev tool risks bricking and breaks the A/B accounting.
- **Path handling.** Only `/data/updates/<name>.playosb`, name sanitised to `[A-Za-z0-9._-]`, `O_NOFOLLOW`, stage-then-rename. Never accept a destination path from the client.
- **Reboot drops SSH.** The CLI must treat a closed connection as success and then poll the device (`doctor`/`status`) until it is back.
- **Wi-Fi may be client-isolated**; USB-C Ethernet is the reliable path. The update itself does not need internet — only host↔device reachability.
- **Production absence.** Extend the existing S30 assertion so the new ops/kinds are covered by the same "devd is absent in production" check.
- **Dev key only.** Never copy `keys/dev/` material into production; the bundle is dev-signed and init's dev key must keep matching it.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 31 — Network A/B Update via Dev Companion for PlayOS.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-31.md, then
playos-spec/src/dev-companion-protocol.md, Sprint-30.md, ADR-0015, and
playos-init/src/update.c. Also read playos-refdistro/src/playos-devd/main.c and
playos-tools/tools/playos-dev/playos_dev.py.

WORK ISOLATED: devd lives in playos-refdistro/src/playos-devd; the CLI in
playos-tools/tools/playos-dev. Do not change playos-init's update engine, the
public IPC protocol, the game ABI or anything production-facing.

DELIVERABLE: `playos-dev update <bundle>` uploads a dev-signed .playosb to
/data/updates/, asks devd to trigger init's ApplyUpdate, reports the resulting
active slot/version from /EFI/playos/boot.json, and (with --reboot) reboots into
it. Tampered, oversized or wrongly named bundles are rejected and change nothing.
Kernel/EFI/partition changes remain USB-only.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb &&
git -C playos-tools status -sb. Implement devd first, then CLI, then the protocol
doc. Run the devd CTest and the CLI Python tests before finishing. Commit per task.
```

---

## Decisions locked

1. **Reuse the signed `.playosb` and init's `ApplyUpdate`.** No new privileged writer, no unsigned raw-squashfs path.
2. **Scope is rootfs-only.** Kernel, `BOOTX64.EFI`, initramfs and partition layouts still require the USB installer; the doc and CLI must say so.
3. **devd gains two typed operations:** `update` (trigger an already-uploaded bundle) and `reboot` (orderly reboot). No generic exec, no arbitrary file paths.
4. **Uploads gain a `update_bundle` kind** written to `/data/updates/` after sanitisation, size and SHA-256 checks, with its own size cap.
5. **The CLI exposes `playos-dev update`**, with `--from-squashfs PATH` (build a bundle with the existing script) and `--reboot` (default off).
6. **Result reporting comes from `boot.json` plus init logs**, not from new IPC message types.
7. **Dev-only.** Production images keep no devd, marker, token path or CLI; the existing absence assertion is extended.
8. **`deploy`/`hotswap` stay** for single-binary shell iteration; `update` is for anything shipped in the rootfs.

---

## Design

### Flow

```text
host                                   Ally (dev image)
────                                   ────────────────
make update-bundle  ──▶ playos-<v>.playosb
playos-dev update ──SSH tunnel──▶ devd upload(kind=update_bundle)
                                   └─ /data/updates/playos-<v>.playosb
playos-dev ──▶ devd op update {path}
                └─ control.sock ApplyUpdate ──▶ init
                     ├─ verify PBS1 + SHA-256 + HMAC
                     ├─ write inactive slot
                     └─ flip boot.json, health=pending
playos-dev reads result ──▶ active_slot / version / health
playos-dev --reboot ──▶ devd op reboot ──▶ init Reboot
host polls doctor until the new build-info answers
```

### Protocol additions

| Item | Shape |
|---|---|
| Upload kind | `update_bundle`; name must end `.playosb`; own cap `DEVD_MAX_BUNDLE` (256 MiB); final path `/data/updates/<name>` |
| Op `update` | args `{"path": "/data/updates/x.playosb"}`; path must match the devd-owned allowlist; result `{"accepted": true, "active_slot": "b", "version": "...", "health": "pending"}` or `{"error": "invalid_bundle" \| "game_running" \| "update_in_progress" \| "not_found"}` |
| Op `reboot` | args `{}`; sends `Reboot` to init; the connection may drop before a reply — the CLI treats that as success |

Both ops require the existing handshake/token and are advertised in `capabilities`.

### devd implementation notes

- Give `upload_begin` a per-kind cap: keep 64 MiB for `binary`/`assets_tar`, allow `DEVD_MAX_BUNDLE` for `update_bundle`.
- Finalise by `fsync` + `rename()` into `/data/updates/`; reject if the target exists with a different SHA.
- Implement a minimal control-socket client in devd: `socket(AF_UNIX, SOCK_SEQPACKET)`, 4-byte `"PLOS"` + `le32` length + JSON, `SO_PEERCRED` is init's side; read the ack, then read until EOF with a bounded timeout.
- After EOF, read `/EFI/playos/boot.json` and return `active_slot`, `version`, `health`. If `boot.json` cannot be read, report `applied_unknown` rather than success.
- `reboot` sends the frame and returns without waiting for a graceful goodbye.
- Log every transition through `log_line()`; never log the token.

### CLI implementation notes

```sh
# build and deliver in one step
playos-dev update --from-squashfs ../../playos-refdistro/output/ally/images/rootfs.squashfs --reboot

# deliver an existing bundle
playos-dev update ../../playos-refdistro/output/images/playos-0.1.0.playosb

# inspect only
playos-dev update --dry-run playos-0.1.0.playosb
```

- `--from-squashfs` invokes `scripts/create-update-bundle.sh` with the version from `doctor` build-info.
- Reuse the existing `push()` chunking; the value is `kind=update_bundle`.
- `--reboot` waits for SSH to drop, then polls `doctor` with a bounded retry window.
- Add `dev_update`/`dev_reboot` tools to the MCP server for symmetry with the other ops.

### File plan

| File | Work |
|---|---|
| `playos-refdistro/src/playos-devd/main.c` | bundle kind/cap, `update` and `reboot` ops, control-socket client |
| `playos-refdistro/src/playos-devd/tests/test_devd.c` | name/size/hash validation, path allowlist, error mapping |
| `playos-tools/tools/playos-dev/playos_dev.py` | `update`/`reboot` commands, bundle build, post-reboot polling |
| `playos-tools/tools/playos-dev/playos_dev_mcp.py` | `dev_update`, `dev_reboot` |
| `playos-tools/tools/playos-dev/tests/` | CLI argument/path tests |
| `playos-spec/src/dev-companion-protocol.md` | §5.x ops, §7 limits, §8 security |
| `playos-spec/src/sprints/roadmap.md`, `SUMMARY.md` | registration |

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | devd bundle upload, `update`/`reboot` ops, tests; extend the production-absence assertion |
| `playos-tools` | CLI/MCP `update`/`reboot`, bundle build helper, tests |
| `playos-spec` | this sprint, protocol doc updates, roadmap/SUMMARY |
| `playos-init` | none — the update engine and IPC are reused unchanged |
| `playos-memorymap` | STATUS: S31 state and the USB-vs-network boundary |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S31-T1 | devd: `update_bundle` upload kind with its own cap, sanitised name, stage-then-rename, SHA-256; unit tests | `playos-refdistro` | not started |
| S31-T2 | devd: control-socket client; `update` op (ApplyUpdate + boot.json read-back) and `reboot` op; error mapping; unit tests | `playos-refdistro` | not started |
| S31-T3 | CLI: `playos-dev update` (`--from-squashfs`, `--dry-run`, `--reboot`), post-reboot polling; MCP tools; tests | `playos-tools` | not started |
| S31-T4 | Protocol doc: ops, limits, security; update the `rogallydeveloper` skill and recipe 13 | `playos-spec`, `playos-refdistro` | not started |
| S31-T5 | On-device acceptance: apply a fresh bundle to the installed dev image, verify slot flip, reboot, `/data`, tamper rejection, game-running rejection | `playos-refdistro` | not started |
| S31-T6 | Close-out: result write-up, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. `playos-dev update <bundle>` delivers a dev-signed bundle and reports the new active slot; after `--reboot` the device runs the new rootfs (`doctor` build-info matches the new commit) with `/data` intact.
2. A bundle whose payload or signature is modified is rejected; `boot.json` still names the old active slot and the device boots the old rootfs.
3. An upload over `DEVD_MAX_BUNDLE`, a non-`.playosb` name, a path with traversal, or a SHA-256 mismatch is rejected before anything is written to `/data/updates/`.
4. `ApplyUpdate` while a game runs is surfaced as `game_running`, not a generic failure, and changes nothing.
5. `reboot` is only reachable through an authenticated devd session; no new public IPC type exists.
6. Production image absence assertion still passes and covers the new ops/kinds.
7. The protocol doc, skill and recipe describe the rootfs-only boundary and the USB path for kernel/EFI changes.
8. Spec result section filled; `SUMMARY.md`/roadmap updated; pins bumped.

---

## Test Strategy

- **Host (`ctest`):** devd unit tests for kind/size/name validation, path allowlist, hash mismatch, staging cleanup and boot.json result mapping; CLI Python tests for argument handling and bundle naming.
- **QEMU:** reuse `qemu-pivot-check.sh` to prove the A/B apply path with a bundle built from a QEMU rootfs; no SSH-reboot claim in QEMU.
- **On device (ROG Ally):** the full T5 matrix — happy path, tamper, oversize, game-running, reboot and `/data` survival. This is the only place the SSH-tunnel + devd + init chain is exercised end to end.
- **Explicitly out of scope:** kernel/EFI/initramfs updates; full-disk reinstall; production update delivery (Sprint 23).

---

## Risks

| Risk | Mitigation |
|---|---|
| Bundle grows past the upload cap | Separate `DEVD_MAX_BUNDLE`; enforce at begin and during streaming; clear error to the CLI |
| Parallel writes from two clients | devd's single-upload guard plus init's `update_in_progress`; both return a typed busy error |
| Reporting success before the slot is durable | Treat EOF as "apply returned", then read `boot.json`; require `health=pending` and the expected slot |
| Bricking by writing the wrong partition | devd never writes slots; init's S11.5 logic and 3-strike rollback remain the only writer |
| Dev-only tooling leaks into a production image | Extend the existing build-time absence assertion to the new ops/kinds |
| Users expect kernel updates over the network | State the boundary in the sprint, protocol doc, CLI help and skill |
| Wi-Fi client isolation | CLI reports unreachable distinctly from update failure; document USB-C Ethernet |

---

## Result

**Closed:** — (filled at close-out).
