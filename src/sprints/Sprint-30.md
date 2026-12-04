# Sprint 30 — Dev Companion (`playos-devd` + `playos-dev`)

**Goal:** Replace the ad-hoc SSH hot-swap loop with a dev-image-only companion service and typed host tooling, so pushing a shell, taking a screenshot, streaming logs and checking a device become single verified operations.

**Primary outcome:** on a dev image, `playos-dev doctor`, `push`, `hotswap`, `shot` and `logs` work through an SSH tunnel against `playos-devd`; a production image contains neither the service nor the CLI.

**Status:** ✅ Done (verified on device + QEMU 2026-12-04).

**Sequencing:** Builds on the manual loop documented in the `rogallydeveloper` skill and [Sprint 28](Sprint-28.md) evidence. It touches `playos-refdistro` (service/package), `playos-tools` (CLI/MCP), `playos-init` (gated spawn) and `playos-spec`. It is parallel-safe with product sprints because it is dev-only, but it must land before further large on-device UI iterations to pay off.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-refdistro playos-tools playos-init; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [ADR-0015](../adr/ADR-0015-dev-companion.md), the
[protocol](../dev-companion-protocol.md), this sprint, `playos-refdistro/AGENTS.md`,
`playos-init/AGENTS.md` (none: use its source), and the `rogallydeveloper` skill.

### State of the world (condensed — still authoritative)

- Dev images already run Dropbear; SSH keys are seeded into `/data/ssh/authorized_keys`.
- The rootfs is read-only; `/data` is writable and survives A/B updates.
- The shell accepts **SIGUSR1** as a dev screenshot trigger (`/data/screenshots/playos-*.png`).
- The manual hot-swap is: stage under `/data`, lazy-unmount old binds, bind
  `/usr/bin/playos-shell` and `/usr/share/playos-shell/assets`, kill the shell; init restarts it.
- `playos-init` supervises helpers (compositor, shell, overlay, net, SSH); it is PID 1 and must not
  be restarted.
- The product control plane is `/run/playos/control.sock`; do **not** add dev verbs there.
- The dev image has no SFTP server; `scp` fails, `ssh 'cat > file'` works.
- Wi-Fi may be client-isolated; USB-C Ethernet is the reliable path.

### Gotchas that will cost hours

- **Dev-only means absent in production.** A build-time assertion must fail if
  `/usr/sbin/playos-devd`, the marker, the token path or the CLI is present in a production image.
- **Root RCE risk.** No generic exec. Typed operations only. Loopback + token; direct-bind is opt-in.
- **Busy bind mounts.** A running shell makes `/usr/bin/playos-shell` busy; use `umount -l` before
  re-binding. `mount --move` to a file target failed with `ENOENT` on the device; do not rely on it.
- **Token handling.** Generate per boot into `/run/playos/devd.token` (0600); never log it; fetch it
  over SSH, not in URLs.
- **Read-only rootfs.** Stage in `/data/devd/`; never write to `/usr` or `/etc`.
- **Restart only leaves.** Shell/overlay yes; compositor/init no.
- **Log size.** `/data/log/*` is append-only; cap follow buffering and never buffer unbounded.
- **QEMU screenshots.** Default stdvga can fail atomic commit; use virtio-gpu (G-037).
- **AP isolation.** The device can be online but unreachable from the host; test over USB-C Ethernet.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 30 — Dev Companion for PlayOS.

START HERE: read /home/nikmes/playos/playos-spec/src/adr/ADR-0015-dev-companion.md,
then /home/nikmes/playos/playos-spec/src/dev-companion-protocol.md, then
/home/nikmes/playos/playos-spec/src/sprints/Sprint-30.md.
Also read playos-refdistro/AGENTS.md and the playos-init source for supervision.

WORK ISOLATED: implement the service in /home/nikmes/playos/playos-refdistro (src/playos-devd/
and the Buildroot package), the CLI/MCP in /home/nikmes/playos/playos-tools, and the gated
spawn in /home/nikmes/playos/playos-init. Do not modify the product control socket, compositor,
or production defconfigs.

DELIVERABLE: a dev-only playos-devd that speaks protocol v1 over /run/playos/devd.sock and
optionally 127.0.0.1:7788, plus playos-dev CLI commands doctor/push/hotswap/shot/logs/restart/
bench and a stdio MCP wrapper. A production image must fail the build if the service or marker
is present. Typed ops only — no generic exec.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-refdistro status -sb &&
git -C playos-refdistro log --oneline -3. Follow the task order, commit per repo, and run
the host tests. Do not start T9.
```

---

## Decisions locked

1. **Separate dev channel** — `/run/playos/devd.sock` and optional loopback TCP; never `control.sock`.
2. **Typed ops only** — `doctor/status/push_*/hotswap/rollback/screenshot/download/logs/restart/bench`; no exec.
3. **Dev images only** — package enabled in QEMU/Ally-dev/Intel-dev defconfigs; production post-build fails if present.
4. **Token + loopback** — per-boot token, 0600, constant-time compare; SSH tunnel is the normal path.
5. **Atomic staged uploads** — SHA-256 verified in `/data/devd/staging/<sha>/` before any mount.
6. **Lazy mounts and leaf restarts** — `umount -l` for busy binds; restart shell/overlay only; init supervises.
7. **No product dependency** — the service may fail without failing boot; it writes a readiness marker and audits mutations.
8. **One protocol, two clients** — CLI and MCP both speak the same v1 protocol; no private side channels.
9. **Implementation stack** — C99/musl, single-threaded `poll()` loop, no third-party runtime dependency. Vendor cJSON or jsmn (both MIT) for the wire parser; reuse the public-domain-style SHA-256 from `playos-init/src/sha256.c` with attribution; base64 in-tree.
10. **Strict asset archives** — `assets_tar` is uncompressed ustar with regular files/dirs only. The service parses headers itself and rejects absolute paths, `..`, symlinks, hardlinks, devices, FIFOs and sparse entries before writing.
11. **Build info** — dev images install `/etc/playos/build-info` (OS version + pinned SHAs) so `doctor` can report real pins; absent means `unknown`, not a failure.
12. **Init spawn order** — after `/run` and `/data` are mounted, before the compositor; requires both `/etc/playos/devd.enable` and `/usr/sbin/playos-devd`; warn-only failure; supervised restart with backoff.

---

## Design

### Service lifecycle

```
playos-init
  ├─ mounts /run, /data
  ├─ starts playos-devd if /etc/playos/devd.enable exists (dev images only)
  │    ├─ creates /run/playos/devd.sock (0600)
  │    ├─ generates /run/playos/devd.token (0600)
  │    ├─ optional 127.0.0.1:7788 listener
  │    └─ writes /run/playos/devd.ready, /data/log/devd.log
  ├─ starts compositor
  └─ starts shell / overlay
```

Failure to start is a warning; boot continues. A crash is restarted with backoff. The production
image has no binary and no marker, so init takes the same path as today.

### Implementation contract

- Source: `playos-refdistro/src/playos-devd/` — C99 sources, `CMakeLists.txt` with a host-test
  option, and a Buildroot `cmake-package`. No third-party runtime dependency.
- One `poll()` loop, one connection state machine, bounded line/upload buffers; no threads and no
  per-frame heap allocation.
- JSON: vendored cJSON (MIT, with licence) or jsmn; reject non-object frames and malformed input. SHA-256: copy `playos-init/src/sha256.c` (public-domain-style)
  with attribution and a known-vector test. Base64 in-tree.
- One upload and one mutating operation at a time. All file paths go through one canonicalisation
  helper; no `strcat` path construction.
- Host tests: `cmake -B build -DBUILD_TESTS=ON` and `ctest`. Cover framing (split/partial/oversized),
  `hello`/token, op dispatch, path escapes, base64, SHA-256 vectors, upload offsets, strict ustar
  rejection, and hot-swap state transitions behind a mock mount/exec layer.

### Init and packaging contract

- `playos-devd` installs `/usr/sbin/playos-devd` and `/etc/playos/devd.enable`. Only the QEMU,
  Ally dev and Intel dev defconfigs select `BR2_PACKAGE_PLAYOS_DEVD`; Ally production and the
  emulator image do not.
- `playos-init` adds a `devd` supervised role: after `/run` and `/data` mount, before the
  compositor, if both marker and executable exist. Spawn failure is a warning; crash restarts with
  backoff (1 s, 2 s, 5 s, 10 s, cap 30 s; give up after 5 attempts in 5 minutes and log).
  Production takes the old path because both are absent.
- `br2-external/board/ally/post-build.sh` gains `check_absent` entries for
  `/usr/sbin/playos-devd`, `/etc/playos/devd.enable`, `/usr/bin/playos-dev` and
  `/run/playos/devd.token`.
- The image installs `/etc/playos/build-info` from `versions.lock` for `doctor`/`status`, as
  `KEY=VALUE` lines: `PLAYOS_VERSION`, `PLAYOS_SPEC_COMMIT`, `PLAYOS_SHELL_COMMIT`,
  `PLAYOS_KERNEL`, `PLAYOS_BUILD_DATE`. A missing file is reported as `unknown`.

### Protocol

The normative wire format, operations, limits, errors and path allowlists are in
[`dev-companion-protocol.md`](../dev-companion-protocol.md). Do not duplicate the tables in code
comments; link here.

### Host tooling

`playos-dev` on the host:

```text
playos-dev --host <ip> doctor
playos-dev --host <ip> push output/ally/target/usr/bin/playos-shell --kind binary
playos-dev --host <ip> hotswap --binary <sha> [--assets <sha>] [--restart]
playos-dev --host <ip> shot --out /tmp/ally.png
playos-dev --host <ip> logs shell -f
playos-dev --host <ip> restart shell
playos-dev --host <ip> bench 10s
playos-dev mcp            # stdio MCP wrapper over the same client
```

The CLI bootstraps the token and tunnel over SSH by default:

- `ssh root@<host> cat /run/playos/devd.token`
- `ssh -N -L 7788:127.0.0.1:7788 root@<host>`

The token stays in memory (never argv/env/files); the tunnel process is cleaned up on exit.
`--direct` skips the tunnel for an explicitly configured direct link; it still requires the token.
`--json` emits machine-readable results; exit codes are `0` success, `1` protocol/device error,
`2` usage, `3` authentication/transport.

MCP tools map 1:1 to protocol ops (`dev_doctor`, `dev_status`, `dev_push`, `dev_hotswap`,
`dev_screenshot`, `dev_logs`, `dev_restart`, `dev_bench`) with JSON schemas matching the args in
the protocol page. The stdio server calls the same client; no hidden shell execution.

### Security and packaging

- `playos-devd` is a C99/musl root service with no new third-party dependency.
- Buildroot package `playos-devd`; `BR2_PACKAGE_PLAYOS_DEVD` enabled only in dev defconfigs.
- Dev rootfs overlay adds `/etc/playos/devd.enable`.
- `playos-init` spawns it only when the marker and binary exist; production lacks both.
- Production post-build script asserts absence of the binary, marker, token path and host CLI.
- Audit JSON lines in `/data/log/devd.log`; readiness in `/run/playos/devd.ready`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `src/playos-devd/` C99 service + host tests, Buildroot package, dev defconfigs, dev marker, `/etc/playos/build-info`, production exclusion assertions, QEMU E2E |
| `playos-tools` | Python 3 stdlib `tools/playos-dev` CLI + `playos-dev mcp`; unit tests |
| `playos-init` | `devd` supervised role/spawn after `/data`, before compositor, marker+binary gated; warn-only failure; no production behavior change |
| `playos-spec` | ADR-0015, protocol page, this sprint, roadmap/SUMMARY |
| `playos-memorymap` | Recipe 13 (dev companion), STATUS/pins, gotcha updates if new traps appear |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S30-T1 | ADR-0015, protocol v1, Sprint 30 wiring | `playos-spec` | done |
| S30-T2 | `playos-devd` core: JSONL framing, hello/token, limits, op registry, audit, vendored cJSON + SHA-256 + base64, host tests | `playos-refdistro` | done |
| S30-T3 | `doctor`, `status` and `logs` (tail/follow events, stream lifecycle) | `playos-refdistro` | done (device: doctor/status/log tail) |
| S30-T4 | Uploads: `push_begin/chunk/end/abort`, SHA verify, strict ustar parse/extract, path allowlist | `playos-refdistro` | done (device: deploy) |
| S30-T5 | `hotswap`, `rollback`, `restart` with lazy unmount and new-PID wait | `playos-refdistro` | done (device: deploy/rollback) |
| S30-T6 | `screenshot`, `download`, `bench` | `playos-refdistro` | done (device: shot/bench) |
| S30-T7 | Python 3 stdlib `playos-dev` CLI (doctor/push/hotswap/shot/logs/restart/bench) + `playos-dev mcp`; unit tests | `playos-tools` | done (device: doctor/status/deploy/shot/bench/logs; MCP tools/list) |
| S30-T8 | Buildroot package/marker, dev defconfigs, `/etc/playos/build-info`, init gated spawn, production assertion, QEMU E2E and failure tests | `playos-refdistro`, `playos-init` | done (QEMU auto-spawn, production lint, failure matrix) |
| S30-T9 | Close-out: Ally E2E evidence, result, pins, roadmap/STATUS, recipe | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. A QEMU dev image starts `playos-devd`, writes `/run/playos/devd.ready`, and accepts an authenticated `hello` on the Unix socket and loopback TCP.
2. A production image build fails if `/usr/sbin/playos-devd`, `/etc/playos/devd.enable`, the token path or the host CLI is present.
3. `doctor` reports pins, shell hash, bind mounts, icon files, network and log health; `status` reports services/PIDs and free space.
4. `push` verifies size and SHA-256; a corrupt upload returns `verify_failed` and leaves no mount change.
5. `hotswap` mounts the verified binary/assets, restarts the shell, returns old/new PIDs and hashes, and leaves the previous mount intact on failure.
6. `screenshot` produces a PNG with dimensions and SHA; `download` can fetch it and log files within the allowlist.
7. `logs` tail returns lines and follow mode emits ordered events; closing the connection ends the stream.
8. The CLI performs `doctor`, `push`, `hotswap`, `shot`, `logs`, `restart` and `bench` through an SSH tunnel; the MCP server exposes the same ops.
9. Unauthorized calls, unknown ops, oversized frames, path escapes and concurrent mutating ops return the documented errors.
10. Product `control.sock`/compositor/Wayland behavior is unchanged; host unit tests and the QEMU E2E pass.
11. `assets_tar` rejects symlinks/hardlinks/devices/absolute paths/`..` before writing; a corrupt upload leaves no mount change.
12. Malformed, split and oversized frames, missing `hello`, bad token, duplicate `hello`, unknown ops and concurrent mutations return the documented errors without killing the service.
13. `doctor` reports `build_info` from `/etc/playos/build-info` and `unknown` when the file is absent; no operation shells out.
14. Docs, pins, recipe and STATUS updated.

---

## Test Strategy

- **Host unit tests:** JSONL parser/framing, message validation, token comparison, path canonicalisation/allowlist, upload offsets/SHA, op dispatch, error mapping. CLI parser and tunnel/token bootstrap.
- **QEMU dev image:** boot to devd ready; handshake over the tunnel; doctor; push a small binary; hotswap a no-op shell build; screenshot; logs follow; kill/restart service and reconnect.
- **Production assertion:** build (or run the post-build check) and confirm it fails when the package/marker is injected, passes when absent.
- **Ally E2E:** over USB-C Ethernet, CLI doctor/push/hotswap/shot/logs against the real device; verify the shell PID/hash and screenshot OCR. Wi-Fi isolation is not a blocker; document it.
- **Limits/failures:** oversized frame, split/partial frame, bad token, duplicate `hello`, missing upload, offset mismatch, path traversal/symlink, malicious ustar (symlink/hardlink/device/absolute/`..`), two uploads at once, two mutating ops at once, shell restart timeout, slow reader disconnect.
- **Host test harness:** mock mount/exec layer so hot-swap/rollback/restart state transitions are tested without root or hardware.
- **Unverified without hardware:** the Ally E2E only; QEMU covers protocol and packaging.

---

## Risks

| Risk | Mitigation |
|---|---|
| Service ships in production | Defconfig separation + post-build assertion; test the assertion |
| Root RCE / token leak | Loopback default, per-boot token, no exec, audit, explicit direct-bind flag |
| Bad binary leaves device unusable | SHA verify before mount; bind only after staging; lazy unmount; rollback op |
| Init spawn regresses production | Marker-gated spawn; production lacks marker; QEMU + production boot checks |
| Race with init supervision | Restart leaf services only; wait for new PID; audit old/new |
| Protocol churn | v1 envelope + capabilities; additive changes; ADR for breaking ones |
| Log/flash growth | Bounded follow buffers, explicit download, no rotation by devd |
| QEMU/Ally network traps | Test over loopback in QEMU and USB-C Ethernet on the Ally (G-037, AP isolation) |
| Vendored parser/SHA licence or bug | Vendor only MIT/public-domain code with notice; known-vector tests; fuzz the parser |
| Build-info missing in older images | `doctor` reports `unknown`; it is not a hard failure |

---

## Evidence (2026-12-04)

- **QEMU dev image:** init logs `spawning dev companion: /usr/sbin/playos-devd` and
  `dev companion launched (PID 73)`; `/data/log/devd.log` shows `playos-devd starting`.
- **Ally (manual devd, old init):** CLI `doctor` reports shell hash, 2/2 bind mounts, 4 icons,
  logs, network and free space; `status` reports shell/compositor/overlay PIDs; `logs` tail works.
- **Push + hot-swap:** `playos-dev deploy` uploaded binary + ustar assets, mounted both, restarted
  the shell 686 → 875; `status` hash matched.
- **Rollback:** removed both binds, restarted to the image shell (`3f58f972…`), then redeployed
  (`db3dae12…`).
- **Screenshot/download:** returned a new `screenshots/playos-….png`, 1920×1080, downloaded intact.
- **Bench:** `8 fps`, ~5.1 ms/frame.
- **MCP:** `initialize` and `tools/list` return the nine tools.
- **Protocol errors:** a bad token returns `unauthorized`, a valid `hello` advertises 10
  capabilities, and an unknown op returns `unsupported`.
- **Failure matrix:** concurrent `push_begin` returns `busy`; a corrupt upload returns
  `verify_failed` and leaves no mount change; a >1 MiB frame closes the connection.
- **Production lint:** injecting `/usr/sbin/playos-devd` fails the post-build check; a clean target
  passes.
- **Host tests:** devd unit tests, init ctest 6/6, CLI unittest 3/3.
- **Final QEMU rebuild:** the rebuilt image still logs `spawning dev companion` and
  `dev companion launched (PID 73)`.
- **Still parked:** init auto-spawn on the Ally was not booted with the new image; QEMU covers the
  spawn path, and the Ally ran devd manually for the protocol/deploy tests.

---

## Result

**Closed:** 2026-12-04.

- Shipped `playos-devd` (C99, cJSON/SHA-256/base64, typed v1 protocol), the Python 3
  `playos-dev` CLI + MCP wrapper, marker-gated init supervision, the Buildroot package,
  dev defconfigs and the production exclusion assertion.
- Verified on the Ally over SSH: doctor/status/logs, push+hotswap/rollback, screenshot,
  bench, MCP; `doctor` shows the expected hashes/binds/icons.
- Verified in QEMU: init logs `spawning dev companion` and `dev companion launched`; production
  lint rejects the devd binary.
- Protocol failures verified: bad token → `unauthorized`, unknown op → `unsupported`,
  concurrent upload → `busy`, corrupt upload → `verify_failed`, >1 MiB frame → closed.
- Host tests: devd unit suite, init 6/6 ctest, CLI 3/3 unittest.
- Parked: the final Ally image includes the auto-spawn path but was not booted with it; QEMU
  covers the spawn path and the Ally ran devd manually for the full protocol/deploy loop.
- Specs: [ADR-0015](../adr/ADR-0015-dev-companion.md) and
  [protocol v1](../dev-companion-protocol.md) are the contracts; recipe 13 documents the loop.

### Post-close fix (2026-12-04)

A fresh-install auto-spawn exposed a zero-initialization bug: empty client slots had fd `0`,
which init points at `/dev/console`, so devd blocked reading the console instead of serving
the socket. Manual launches with stdin `/dev/null` had masked it.

- Client slots now initialize to fd `-1` (and upload fd to `-1`).
- The TCP listener retries until loopback is up, instead of failing once at boot.
- `doctor.bind_mounts` accepts `0/2` for a clean image and `2/2` for a hot-swap.
- Fixed in `playos-refdistro` `779c472`; the image is rebuilt for persistence.
