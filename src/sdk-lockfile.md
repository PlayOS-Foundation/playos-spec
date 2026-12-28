# PlayOS Project Lockfile and SDK Manager (Sprint 128)

> **Cross-references:** [Sprint 128](sprints/Sprint-128.md), [ADR-0026](adr/ADR-0026-sdk-host-support-matrix.md),
> [`sdk-desktop-shim.md`](sdk-desktop-shim.md), [`schemas/playos-lock-v1.json`](../schemas/playos-lock-v1.json),
> `playos-tools/docs/sdk.md`, `playos-tools/docs/quickstart.md`

## Lockfile (`playos.lock.json`, schema v1)

A project created by `playos new` (or refreshed explicitly with `playos lock update`) records
the SDK/image/API identity used for the project. The file is canonical JSON with no timestamps,
secrets or host paths:

| Field | Type | Rule |
|---|---|---|
| `schema_version` | int | `1` |
| `game_id` | string | safe manifest id (`[A-Za-z0-9][A-Za-z0-9._-]{0,127}`) |
| `manifest_sha256` | string | SHA-256 of canonical `manifest.json` JSON (sorted keys, compact separators, UTF-8, no trailing newline) |
| `sdk_version` | string | bundle `sdk_version`, or `"workspace"` for a workspace export without `sdk-manifest.json` |
| `image_version` | string | bundle `image_version`, or `"workspace"` |
| `playos_api_version` | int >= 1 | `PLAYOS_API_VERSION` |
| `playos_api_version_minor` | int >= 0 | `PLAYOS_API_VERSION_MINOR` |
| `libplayos_version` | string | `pkgconfig/playos.pc` Version |
| `platform` | const | `linux-x86_64` |
| `architecture` | const | `x86_64` |
| `sdk_sha256` (optional) | string | 64 hex SHA-256 of the installed bundle archive |
| `sdk_source` (optional) | enum | `workspace`, `explicit`, `cache`, `bundle` |
| `target_channel` (optional) | enum | `dev`, `prod` |

Unknown keys are ignored by validation and preserved across `playos lock update`. The schema
is shipped in `playos-spec/schemas/playos-lock-v1.json` and bundled into the CLI with a pinned
SHA-256.

## Compatibility rules

`playos validate`, `build` (also `run`/`dev` through `run_build`), `test` and `doctor --project`
compare the lockfile against the active SDK snapshot and project manifest:

| Code | Severity | Condition |
|---|---|---|
| `lock_missing` | warning | legacy project has no `playos.lock.json`; validation/build continue and suggest `playos lock update` |
| `lock_invalid` | error | malformed file, wrong schema version, missing/invalid fields |
| `lock_game_mismatch` | error | manifest `id` differs from lock `game_id` |
| `lock_manifest_mismatch` | error | canonical manifest digest differs from `manifest_sha256` |
| `lock_platform_mismatch` | error | SDK/lock platform or architecture differs |
| `lock_api_mismatch` | error | API major differs, or lock minor is newer than the SDK minor |
| `lock_sdk_mismatch` | error | concrete `sdk_version`/`image_version` or `libplayos_version` differs from the active SDK |
| `lock_sdk_newer_minor` | warning | active SDK API minor is newer than the locked minor (compatible; refreshes recommended) |
| `lock_sdk_unverified` | warning | active SDK has no `sdk-manifest.json` and the lock records a concrete version |

Workspace exports without headers/manifest use fallback API `1.0` when writing a lock; when no
SDK headers are present, API comparison is skipped. Read-only commands never rewrite the
lockfile; updating is always explicit through `playos lock update` (atomic write, unknown keys
preserved).

## SDK manager and cache

```sh
playos sdk install 0.3.52                 # default dev-latest release URL + .sha256 sidecar
playos sdk install playos-sdk-0.3.52-linux-x86_64.tar.xz --sha256 <hex>
playos sdk use 0.3.52                     # activate from cache
playos sdk list                           # installed versions/active/valid
playos sdk update                         # refresh from cwd lockfile/active (force)
```

- Cache: `$XDG_CACHE_HOME/playos/sdk` or `~/.cache/playos/sdk`; each bundle extracts to
  `<cache>/<version>/` (`sdk/`, `templates/`, `docs/`, `samples/`, `sdk-manifest.json`,
  `checksums.sha256`), metadata in `<cache>/meta/<version>.json`, active pointer in
  `<cache>/current`.
- Resolution order: `PLAYOS_SDK` env override → active cache SDK (`sdk_root_source:
  sdk_manager`) → launcher checkout.
- URL conventions: dev channel default
  `https://github.com/PlayOS-Foundation/playos-refdistro/releases/download/dev-latest/playos-sdk-<version>-linux-x86_64.tar.xz`
  (the dev channel publishes the SDK bundle + `.sha256` to `dev-latest`); prod channel
  `.../releases/download/v<version>/...`. `--url`, `PLAYOS_SDK_BASE_URL`, local archive paths
  and `file://` are supported.
- Verification: SHA-256 required (`--sha256` or sibling `.sha256`), checked before extraction;
  safe bounded extraction (2 GiB download, 4 GiB extract, 30000 members, reject absolute/`..`/
  links/special entries); bundle manifest schema/cross-check/checksums verified; `dev` and
  mismatched versions rejected; same version with a different SHA refuses unless `--force`
  (`version_conflict`); bundle scripts are never executed during install.
- Hosts: Linux x86_64 and WSL2 Ubuntu x86_64; native Windows/macOS fail with
  `unsupported_host`; see [ADR-0026](adr/ADR-0026-sdk-host-support-matrix.md).
