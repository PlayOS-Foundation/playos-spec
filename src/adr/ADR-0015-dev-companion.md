# ADR-0015 — Dev Companion Channel (Dev Images Only)

**Status:** Accepted (2026-12-04)
**Related:** [ADR-0002](ADR-0002-ipc-transport.md) (product control socket), [ADR-0013](ADR-0013-input-delivery.md) (first-party input), [ADR-0014](ADR-0014-shell-ui-media-bar.md) (Media Bar), Sprint 30, [`dev-companion-protocol.md`](../dev-companion-protocol.md)

## Context

Development on the Ally currently uses SSH plus ad-hoc shell commands: stream a tarball, bind-mount
a new shell, kill it, read `/data/log`, trigger a screenshot with `kill -USR1`, and repeat. This
works but is slow and error-prone:

- every operation re-invents staging, checksums, mounts, rollback and restart waiting;
- logs and screenshots are pulled with one-off commands;
- there is no stable interface a CLI, CI job or agent can call;
- the current shell-only hot-swap has no atomicity: a failed bind or a bad binary leaves the
  device in a half-swapped state.

The product control plane (`/run/playos/control.sock`) is deliberately minimal and trusted; adding
developer verbs there would weaken the product boundary. A separate channel is needed, scoped to
development images.

## Decision

Add a **dev-only companion service**, `playos-devd`, supervised by `playos-init` in development
images, plus a host CLI `playos-dev` and an MCP wrapper.

1. **Separate service and protocol.** `playos-devd` listens on
   `/run/playos/devd.sock` (root-only) and optionally `127.0.0.1:7788`. It does not touch
   `control.sock`, `compositor.sock`, the Wayland protocol, or the product trust model.
   The wire protocol is specified in [`dev-companion-protocol.md`](../dev-companion-protocol.md).
2. **Typed operations only.** The MVP exposes `doctor`, `status`, `push_*`, `hotswap`,
   `screenshot`, `download`, `logs`, `restart` (shell/overlay) and `bench`. There is **no generic
   exec**. A raw shell over the network is explicitly out of scope.
3. **Authentication and binding.** A per-boot token in `/run/playos/devd.token` (0600 root) is
   required in the `hello` handshake. The default TCP listener is loopback only and is reached
   through an SSH tunnel; listening on a non-loopback address requires an explicit flag and is a
   development-network decision, not a product feature.
4. **Dev images only, enforced at build time.** The `playos-devd` package is enabled only in the
   QEMU, Ally dev and Intel dev defconfigs. The production post-build check fails if the binary or
   package is present. Production images must not ship the service, the token path, or the CLI.
5. **Atomic staging.** Uploads land in `/data/devd/staging/<sha256>/`; the SHA is verified before
   use. The hot-swap operation bind-mounts verified files, restarts only the shell, waits for a new
   PID, and returns old/new PIDs and hashes. A failed check or mount leaves the previous mount in
   place.
6. **Read-only rootfs respected.** The service writes only under `/data/devd/`, `/data/shell-hotswap/`
   and the existing `/data/screenshots/` and `/data/log/`. Mount operations target only the shell
   binary and the shell asset directory.
7. **Observable by design.** Every mutating operation is audited in `/data/log/devd.log`; the
   service writes `/run/playos/devd.ready` after the listener is up. Failure to start is a warning,
   not a boot failure.

## Rationale

- **Speed with safety.** The manual loop is replaced by one verified operation with rollback,
  instead of a sequence of unsupervised shell commands.
- **One interface for humans, CI and agents.** A typed protocol can back a CLI and an MCP server
  without regex-parsing SSH output.
- **No product regression.** Dev-only packaging and a separate socket keep the production trust
  boundary and attack surface unchanged.
- **Reuses existing primitives.** Dropbear, `/data`, bind mounts, init supervision, `SIGUSR1`
  screenshots and the append-only logs already exist; the companion orchestrates them.

## Consequences

- A second root service exists in dev images; it must be supervised, audited and excluded from
  production by a build check.
- The protocol becomes a compatibility surface. Version it (`v: 1`), reject unknown versions, and
  add operations rather than changing existing ones.
- The host CLI must bootstrap a token and tunnel over SSH; that keeps credentials out of the
  protocol and avoids a new account system.
- Input injection (`uinput`) and scenario automation are **not** in the MVP; they are a follow-on
  sprint because they need a kernel config and a trusted virtual device.
- The QEMU/Ally dev images gain a package and a small `/data` footprint; production artifacts do
  not.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Extend `control.sock` | It is the product trust boundary; games and product clients must not gain dev verbs |
| SSH-only helper scripts | No atomicity, streaming, screenshots or stable machine interface; shell quoting is fragile |
| Generic remote shell/exec | A root RCE endpoint; token leakage or a bind mistake is catastrophic |
| HTTP/REST with a full server dependency | Heavier than needed for JSON-lines over an SSH tunnel; more dependency surface in a musl image |
| Build the companion into the shell | The shell must stay a renderer; a crash in dev tooling must not take the UI down |
| Production opt-in flag | A hidden production listener is still production attack surface; the binary must be absent |
