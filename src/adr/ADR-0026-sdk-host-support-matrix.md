# ADR-0026 — SDK Host Support Matrix: Linux and WSL2 First; Native Windows/macOS Deferred

**Status:** Accepted (2026-12-28) — Sprint 128.
**Related:** [ADR-0020](ADR-0020-renderer-agnostic-sdk.md), [Sprint 128](../sprints/Sprint-128.md),
[`sdk-lockfile.md`](../sdk-lockfile.md), [`sdk-desktop-shim.md`](../sdk-desktop-shim.md).

## Context

The PlayOS SDK ships a Linux x86_64 musl cross toolchain, Linux host desktop shim/frameworks,
and a QEMU emulator flow. Developers also work from Windows machines; WSL2 provides a real
Linux x86_64 userspace (with WSLg for desktop windows and normal LAN SSH to a dev Ally), while
native Windows and macOS hosts would require separate toolchains, packaging, shim builds and
test infrastructure that do not exist. Sprint 128 introduces an explicit host-support
contract so tooling does not silently fail deep in a compiler invocation or imply that
native host bundles exist.

## Decision

1. **Linux x86_64 is the primary supported SDK host.** Ubuntu LTS x86_64 with the packages
   from `playos-refdistro/scripts/setup-ubuntu.sh` is the validated path.
2. **WSL2 Ubuntu x86_64 is a supported documented workflow** (not a separate bundle): use
   the Linux filesystem (`~/…`, not `/mnt/c`), WSLg for `desktop` windows, normal LAN SSH to
   the Ally for `device` deploy/profile/bench/crash, and the same `playos doctor` checks.
   WSL2 detection is informational in `doctor` (`host_platform` detail).
3. **Native Windows and macOS host builds are deferred/out of scope.** No `.zip`/`.exe`/macOS
   SDK bundle or native host tools are claimed. `playos doctor` reports a failing required
   `host_platform` check with guidance, and host-dependent actions (`build`, `sdk install`)
   return a structured `unsupported_host` error pointing at WSL2 or a Linux x86_64 VM.
4. **A future native-host port requires a new ADR** covering toolchain, desktop shim/framework
   builds, packaging, CI runners and security review. This ADR only records the assessment and
   the current boundary.
5. **Lockfile/SDK manager compatibility is platform-checked**: lockfiles record
   `platform: linux-x86_64`/`architecture: x86_64`; bundles with another platform/architecture
   are rejected rather than installed or built.

## Consequences

- WSL2 users get a working Linux workflow without unsupported native binaries; Windows/macOS
  users get an actionable error instead of cryptic build failures.
- `doctor` gains `host_platform`/`host_python` checks; host detection has pure unit-test
  fixtures for Linux, WSL2, Windows, macOS and non-x86_64 Linux.
- Native Windows/macOS remains parked and must be re-evaluated with an ADR and concrete CI
  hardware/build story before any binary is offered.
