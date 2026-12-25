# ADR-0023 — Shared Durable Store for Global and Per-Profile Persistence

- **Status:** Accepted
- **Date:** 2026-12-25
- **Sprint:** [Sprint 102](sprints/Sprint-102.md)

## Context

PlayOS persists several small, independent state files on `/data`:

- shell settings (`/data/config/settings.json`, `/data/profiles/<id>/settings/settings.json`)
- the global Downloads queue (`/data/config/downloads.json`)
- local profiles (`/data/config/profiles.json`)
- the account daemon's sealed tokens (`/data/profiles/<id>/auth/*`, binary `PLSA1`)

Each subsystem had its own atomic-write/backup/corrupt-recovery code. The copies
already diverged (one backup generation, no integrity check, no writer lock, no
common diagnostics), and each new store re-implemented the same error-prone path.

## Decision

1. One internal C99 library, **`libplayos-store`**, lives in `playos-runtime`
   (`src/store.c`, `include/playos-runtime/store.h`). It is not part of the public
   SDK ABI. `playos-shell` links it; `playos-init` and the `playos-account` daemon
   compile the same source via their CMake source path (the same reuse pattern as
   `playos-init/ipc`).
2. JSON stores use a versioned envelope:

   ```json
   {"format":"playos-store","v":1,"crc32":"1a2b3c4d","data":{...}}
   ```

   `crc32` is IEEE CRC-32 over the exact stored `data` bytes. Subsystem payloads
   keep their own schema and `v` field inside `data`.
3. Writes are atomic and durable: `<path>.tmp` written with the target mode,
   `fsync`, backup rotation (`main → .bak`, old `.bak → .prev`), `rename`,
   then `fsync` of the parent directory. Saves take an advisory `flock` on
   `<path>.lock` with a bounded timeout.
4. Loads validate the envelope and CRC, quarantine corrupt files as `.bad`
   (previous `.bad` preserved as `.bad.1`), and try `.bak` then `.prev`, returning
   typed results (`OK`, `MISSING`, `RECOVERED_BAK`, `RECOVERED_PREV`, `CORRUPT`,
   `VERSION`, `IO`, `ENOSPC`, `LOCKED`, `TOO_LARGE`, `INVALID`).
5. Files without the envelope are accepted only as legacy plain JSON (`{...}`);
   they are copied once to `<path>.legacy` and rewritten as envelopes on the next
   save. Existing schemas and subsystem APIs (`settings_*`, `shell_downloads_*`,
   `playos_profiles_*`) stay unchanged.
6. Modes are explicit (`0600` for sensitive/sealed writes, `0644` for config);
   path helpers validate profile ids and reject traversal/nested names. The
   account daemon keeps its `PLSA1` sealed binary format and uses only the
   library's atomic binary-write helper.
7. Recovery/quarantine/legacy events emit structured `store:` log lines;
   `playos-devd doctor` reports `.bad` artifacts and store presence. No secret
   contents are logged.

## Consequences

- New persistent state must use `libplayos-store`, not ad-hoc temp/backup code.
- `boot.json` and A/B update durability remain owned by the update engine.
- Fault-injection tests (`PLAYOS_STORE_FAULT_*`) are part of the host suite;
  production builds leave `faults = 0`.
