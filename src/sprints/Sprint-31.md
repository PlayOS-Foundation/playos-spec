# Sprint 31 — Network A/B Update via Dev Companion (dev-only)

**Goal:** Let a developer deliver a newly built rootfs to an already-installed dev Ally over SSH — `playos-dev update <bundle>` — reusing init's signed A/B update engine, so rootfs-only changes no longer require burn USB → boot installer → reinstall.

**Primary outcome:** a dev-signed `.playosb` uploaded by the companion tools is written to the inactive slot by `playos-init`, `boot.json` flips to it, the device reboots into the new rootfs with `/data` intact, and a tampered bundle leaves the active slot untouched.

**Status:** ✅ Done (2026-12-06) — implemented and verified on the Ally (dev-only; the running image needs a rebuild to persist the new devd).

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
- **`ApplyUpdate` ack semantics:** init answers `ApplyUpdateAck` immediately, then runs the apply synchronously on that connection. `UpdateProgress`/`UpdateComplete`/`UpdateError` are emitted to the **shell listener**, not to the caller. `playos_ipc_server_poll()` closes every accepted fd after the handler returns — **on success and on failure**.
- **EOF does not mean success.** Only bad-path and game-running errors are synchronous frames before the ack. A post-ack failure (verify, write, boot.json) produces no frame for the caller; init only emits `UpdateError` to the shell and logs `ApplyUpdate failed: … (reason)`. devd must snapshot `/EFI/playos/boot.json` before the call and, after EOF, verify the active slot flipped, the new slot's `health` is `"pending"` and its `version` matches the bundle header (init copies both in `update.c`).
- **The control-socket magic is a 32-bit constant, not the literal string `"PLOS"`.** `PLAYOS_IPC_MAGIC` is `0x504C4F53`, written as a native little-endian `uint32_t` (wire bytes `53 4F 4C 50`). devd must copy the constant; writing the ASCII bytes would be rejected.
- **Reboot is acknowledged as `Shutdown`.** init replies with `PLAYOS_IPC_TYPE_SHUTDOWN` and then reboots; devd should treat any reply or EOF as success.
- **A game running blocks the update** (`ApplyUpdate rejected: game running`).
- **`/data` survives A/B updates**; the rootfs is read-only.
- **Devd is excluded from production** and has a build-time absence assertion.

### Gotchas that will cost hours

- **Do not raise the global 64 MiB cap blindly.** A bundle is ~58 MiB today; give the new bundle kind its own cap (e.g. 256 MiB) and keep binary/assets uploads at 64 MiB. Enforce the cap at `upload_begin` **and** while streaming.
- **Do not infer success from EOF.** init closes the fd after both success and failure. Snapshot `boot.json` first, then after EOF require the slot flip + `health == "pending"` + matching version; otherwise report `apply_failed` and read the `ApplyUpdate failed` line from `/data/log/init.log` for the reason.
- **Use the native little-endian magic constant** (`0x504C4F53`), never the ASCII string `"PLOS"`.
- **The version for `--from-squashfs` is the new rootfs version, not the device's.** The device reports the *old* build; add `--version` (default `dev-<UTC date>`) or read `etc/playos/build-info` from the squashfs. The refdistro `VERSION ?= 0.2.0` is unrelated.
- **devd is single-threaded.** The `update` op blocks the event loop while init applies; bound the control-socket wait (e.g. 300 s) and stop the CLI from issuing concurrent status calls until the op returns.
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
6. **Result reporting comes from `boot.json` before/after plus init logs**, not from new IPC message types; EOF alone is not success.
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
| Op `update` | args `{"path": "/data/updates/x.playosb"}`; path must match the devd-owned allowlist; result `{"accepted": true, "active_slot": "b", "version": "...", "health": "pending"}` or `{"error": ...}`: `not_found`/`update_in_progress` are devd-local; `invalid_bundle`/`game_running` arrive as synchronous init frames before the ack; `apply_failed` is derived from `boot.json` + init log after EOF |
| Op `reboot` | args `{}`; sends `Reboot` to init; the connection may drop before a reply — the CLI treats that as success |

Both ops require the existing handshake/token and are advertised in `capabilities`.

### devd implementation notes

- Give `upload_begin` a per-kind cap: keep 64 MiB for `binary`/`assets_tar`, allow `DEVD_MAX_BUNDLE` for `update_bundle`.
- Finalise by `fsync` + `rename()` into `/data/updates/`; reject if the target exists with a different SHA.
- Implement a minimal control-socket client in devd: `socket(AF_UNIX, SOCK_SEQPACKET)`, `uint32_t magic = 0x504C4F53` + native little-endian length + JSON. `SO_PEERCRED` is checked by init; devd is root. Read the ack, then read until EOF with a bounded timeout (300 s; the handler blocks for the whole apply).
- Snapshot `/EFI/playos/boot.json` **before** sending `ApplyUpdate`; after EOF read it again and return `active_slot`, `version`, `health`. Success requires a slot flip and `health == "pending"`; otherwise `apply_failed` (read the last `ApplyUpdate failed` line from `/data/log/init.log` for the reason). If `boot.json` cannot be read, report `applied_unknown`, never success.
- Finalise `update_bundle` uploads with `rename()` from `/data/devd/staging/<id>/<name>` to `/data/updates/<sanitized>.playosb` (same filesystem), clean the staging directory, and return the absolute path. Keep the 64 MiB cap for binary/assets and give `update_bundle` its own cap (256 MiB).
- `reboot` sends `Reboot` and treats any reply or EOF as success (`Shutdown` is the ack).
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

- `--from-squashfs` invokes `scripts/create-update-bundle.sh`; resolve the refdistro via `--refdistro`/`PLAYOS_REFDISTRO` (default sibling `../../playos-refdistro`). Take the version from `--version` (default `dev-<UTC date>`) or `etc/playos/build-info` inside the squashfs — never from the device's current build.
- Reuse the existing `push()` chunking with `kind=update_bundle`; the resulting path is `/data/updates/<name>.playosb`.
- `--reboot` waits for SSH to drop, then polls `doctor` with a bounded retry window. Do not issue status calls while the update op is in flight (devd is single-threaded).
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
| S31-T1 | devd: `update_bundle` upload kind with its own cap, sanitised name, stage-then-rename, SHA-256; unit tests | `playos-refdistro` | done — 256 MiB cap, `/data/updates/` rename, devd-util tests |
| S31-T2 | devd: control-socket client (`0x504C4F53` native-LE magic, bounded 300 s wait); `update` op (boot.json snapshot → ApplyUpdate → EOF → compare slot/health/version) and `reboot` op (`Shutdown` ack); error mapping incl. `apply_failed`; unit tests | `playos-refdistro` | done — ops + capabilities + boot.json tests |
| S31-T3 | CLI: `playos-dev update` (`--from-squashfs`, `--dry-run`, `--reboot`), post-reboot polling; MCP tools; tests | `playos-tools` | done — bundle build + dry-run + MCP; 5 unit tests pass |
| S31-T4 | Protocol doc: ops, limits, security; update the `rogallydeveloper` skill and recipe 13 | `playos-spec`, `playos-refdistro` | done — protocol §5.11/§5.12, limits, security; recipe 13 + skill updated |
| S31-T5 | On-device acceptance: apply a fresh bundle to the installed dev image, verify slot flip, reboot, `/data`, tamper rejection, game-running rejection | `playos-refdistro` | done — applied to slot b, health good, `/data` intact; tamper/oversize/name/game-running all rejected |
| S31-T6 | Close-out: result write-up, pins, roadmap/STATUS | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done — spec/roadmap/STATUS; no pin bump (no image rebuilt) |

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

**Closed:** 2026-12-06 on `playos-refdistro 17d5faf`, `playos-tools c380662` and
`playos-spec 5dad86e`.

Shipped:

- devd `update_bundle` upload kind (256 MiB cap, `.playosb` name rules, SHA-256,
  staging → `/data/updates/` rename, same-hash idempotency) and `update`/`reboot`
  ops with `update`/`reboot` capabilities.
- A minimal control-socket client in devd: `SOCK_SEQPACKET`, native little-endian
  magic `0x504C4F53`, 300 s bound. `update` snapshots `/EFI/playos/boot.json`, sends
  `ApplyUpdate`, reads to EOF, then requires a slot flip + `health:"pending"` +
  matching bundle version; otherwise `apply_failed` with the init-log reason.
- `playos-dev update` (`--from-squashfs`, `--version`, `--refdistro`, `--dry-run`,
  `--reboot` with post-reboot `doctor` polling) and MCP `dev_update`/`dev_reboot`.
- Protocol §5.11/§5.12, limits, security rules; recipe 13 and the `rogallydeveloper`
  skill.

Device evidence (Ally `192.168.0.115`, old image active slot `a`, version `0.1.0`):

1. `playos-dev update --from-squashfs --version s31-accept-20261206 --reboot`
   uploaded the 58 MB bundle and returned `accepted`, `active_slot:"b"`,
   `version:"s31-accept-20261206"`, `health:"pending"`. The CLI then polled `doctor`
   and reported the device back online.
2. After boot: `boot.json` shows active `b`, `slot_b.version` = the bundle version,
   `health:"good"` (the shell marked it good); `/data` kept all 15 games and the
   save directories; the shell now carries the S40 `External Only` row and
   `/etc/playos/build-info` shows spec `7b74623`, shell `d8fc0b5`.
3. Tampered bundle (one payload byte flipped): `apply_failed` with
   `invalid_bundle`; `boot.json` unchanged.
4. Wrong name (`bad.img`) and a 300 MiB `push_begin`: rejected with `bad_request`.
5. Update while Galaga was running: `game_running`; the game was then terminated and
   the slot state stayed unchanged.

Caveats:

- The bundle was built before S31 landed, so after the reboot the image's devd is the
  pre-S31 one. The new devd was bind-mounted over `/usr/sbin/playos-devd` for the
  rejection tests. Persisting the tooling needs a dev image rebuild; no pins or image
  were rebuilt in this sprint.
- Kernel, `BOOTX64.EFI`, initramfs and partition changes remain USB-only, as scoped.
- devd is single-threaded while init applies; the CLI's post-reboot polling uses a new
  connection, and concurrent status calls are intentionally not made during the apply.
