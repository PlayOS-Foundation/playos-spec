# ADR-0027 — Desktop-Hosted Session Is the Non-Device Fidelity Path; No Native Windows Port

**Status:** Accepted (2026-12-31) — Sprint 135.
**Related:** [ADR-0020](ADR-0020-renderer-agnostic-sdk.md),
[ADR-0026](ADR-0026-sdk-host-support-matrix.md), [Sprint 135](../sprints/Sprint-135.md),
[`desktop-session.md`](../desktop-session.md), [`sdk-desktop-shim.md`](../sdk-desktop-shim.md).

## Context

The SDK had three build profiles: `device` (musl, Ally/QEMU), `desktop` (host glibc
with a stub `libplayos` and upstream raylib) and `emulator` (musl in QEMU). The
desktop profile iterates fast but does not run the PlayOS compositor, shell, overlay,
playos-v1 protocol, foreground state machine or trusted control socket — layout,
lifecycle and UI bugs only appeared in QEMU or on hardware. QEMU is slow and needs a
disk image; native Windows/macOS hosts are explicitly deferred (ADR-0026).

## Decision

1. **A fourth SDK profile, `session`, is the high-fidelity non-device path.** It
   builds a host glibc binary from the same game source and runs it inside the real
   PlayOS userspace — host builds of `playos-compositor` (Wayland backend, nested
   window), `playos-shell` (raylib PlayOS backend), `playos-overlay` (Raylib+LVGL)
   and `playos-session` (a host service from `playos-init` that owns
   `control.sock`/`compositor.sock`, the game lifecycle and the overlay).
2. **One path-root contract makes the device userspace hostable without forks.**
   `PLAYOS_RUNTIME_DIR` (default `/run/playos`) and `PLAYOS_DATA_DIR` (default
   `/data`) are honored by compositor, shell, `libplayos-trusted`, `libplayos` and
   the session host; defaults are unchanged on device. No component is compiled
   differently to know it is in a session.
3. **The session is explicitly not a sandbox and not a device emulator.** Landlock/
   seccomp/uid drop, DRM/KMS, A/B updates, recovery/installer, Wi-Fi/Bluetooth
   stacks, Store/account daemons and power/thermal policy are not simulated; the
   session host answers those control requests with typed `unsupported` errors and
   the shell renders honest unavailable states. The emulator profile and Ally deploy
   remain the device-binary fidelity paths.
4. **WSL2/WSLg is the supported Windows path; a native Windows port stays out of
   scope.** A new native host port would require a new ADR (toolchain, packaging,
   host builds of compositor/overlay/shell).
5. **The session runtime payload is opt-in in SDK exports.** `export-sdk.sh` builds
   `sdk/session/` only when host deps (`/opt/playos-deps`) are present or
   `PLAYOS_EXPORT_SESSION=1`; otherwise it warns and skips, keeping device/emulator
   exports and release CI independent of host graphics dependencies.

## Consequences

- Developers get the real PlayOS UI, foreground lifecycle and control protocol in a
  resizable-free nested desktop window without flashing or QEMU; the emulator/
  device lanes keep proving musl/sandbox/DRM behavior.
- Components gain small environment-overridable path helpers with defaults that are
  bit-for-bit the device behavior; host tests cover the overrides.
- `playos-session` duplicates a subset of `playos-init`'s protocol handling for the
  host; it must stay in sync with the control protocol (`ipc/ipc.h`) and the
  compositor message set.
- The session payload pulls host wlroots/Mesa-linked binaries into the SDK; the
  `ldd` closure and `$ORIGIN` rpaths must stay free of absolute host paths.
