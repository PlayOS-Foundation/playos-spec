# Sprint 23 — Internet Update Delivery (umbrella)

**Goal:** A PlayOS device updates itself over the internet instead of through a USB stick: it
discovers a signed release, verifies it, downloads it, stages it, and hands it to the existing A/B
apply path — with the offline USB route untouched.

**Primary outcome:** on a Wi-Fi-connected Ally, System → Check for Update reports the newest
published version and its size, the download survives an interruption, Apply Update writes the
inactive slot, Restart to Apply reboots into it, and a deliberately broken payload still rolls
back.

**Status:** 🟢 Done (2026-12-15) — all four sub-sprints (23.1–23.4) are complete and verified
on the Ally.

**Sequencing:** S47 (clock) is done and is a hard prerequisite. This umbrella gates
[Sprint 24](Sprint-24.md) (marketplace, reuses HTTPS + signed-manifest patterns) and feeds
[Sprint 25](Sprint-25.md).

---

## Sub-sprints

| # | Sprint | Outcome | Depends on | Repos |
|---|---|---|---|---|
| 23.1 | [Bundle v3 and the update key](Sprint-23.1.md) | A `PBS3` bundle can be produced and verified on the host; init carries the update public key. No network code. | — | `refdistro`, `init` |
| 23.2 | [Release artifacts and the signed manifest](Sprint-23.2.md) | A tagged release publishes a v3 bundle, `playos-update.json` and its detached signature, with the channel baked in. | 23.1 | `refdistro` |
| 23.3 | [Fetch, preflight and staging](Sprint-23.3.md) | The device checks and downloads over HTTPS, leaves exactly one verified bundle staged, and reports progress. Nothing applies yet. | 23.1, 23.2 | `refdistro`, `init`, `runtime` |
| 23.4 | [Shell flow and end-to-end](Sprint-23.4.md) | The whole loop works from the UI, verified on QEMU and on the Ally including rollback and tamper rejection. | 23.3 | `shell`, `init`, docs |

Why this cut: 23.1 and 23.3 can each be tested without the internet, 23.2 is supply-side and
touches no C, and 23.4 is the only part that needs a running device with a real release.

---

## Decisions locked (shared by all four sub-sprints — do not re-litigate)

1. **Format is `playosb-3`, identified by the header's `format` field — the magic stays `PBS1`.**
   That is how v1 and v2 are already distinguished (`update.c` checks one magic, then the
   `format` string), and it avoids a dual-magic reader. Layout: `PBS1` magic, u32 header length,
   JSON header (`format:"playosb-3"`, `version`, `payloads:[rootfs,boot]`, `sig_alg:"ed25519"`),
   the concatenated payloads, u32 `sig_len` = 64, then the 64-byte signature.
   **The signature covers the header bytes, not the payloads.** The header carries every
   payload's size and SHA-256 in order, so a signature over it commits to the whole bundle —
   and the payloads are verified by streaming SHA-256, which `update.c` already does. Signing
   140 MB directly is not possible here: `playos_ed25519_sign`/`_verify` take the message in
   memory (`malloc(32 + msglen)`), and PID 1 must never allocate a bundle. v1/v2 remain readable;
   release/CI publishes only v3.
2. **A dedicated update key.** `keys/dev/update-key.sec` with the public key embedded in init
   (`update_key.h`). The game manifest key is untouched; production key management stays post-MVP.
3. **Manifest is signed detached.** Fixed asset names `playos-update.json` and
   `playos-update.json.sig`; the signature covers the exact manifest bytes.
4. **Network work runs outside PID 1.** `/usr/bin/playos-update-fetch` owns libcurl/TLS and
   writes bytes; init owns policy, verification, staging and apply. No libcurl in PID 1.
   The helper reports over the **trusted control socket**, exactly like
   `playos-install-worker` (`src/playos-installer/worker.c`), not over stdout: that pattern
   already exists, carries framing and peer checks, and keeps init's loop free of pipe
   bookkeeping. Its messages are internal; init maps them to the shell-facing events.
5. **TLS with a clock S47 vouches for.** `ca-certificates` is packaged; init asks the time
   contract before any HTTPS request and requests a sync when needed. `no_network`,
   proceed, and `clock_invalid` are kept distinct. No NTP client is added here. `http://` only
   with `/data/config/allow-http-update` (dev/local tests).
6. **Manual, user-initiated flow.** Check on request; download after confirm; no timers, no
   background checks, no auto-apply. Download during a game is allowed; Apply is refused.
7. **One staged bundle.** `/data/updates/<version>.playosb` via `.part` + fsync + rename. A
   verified bundle makes Check report `staged`; a second download is `bundle_staged`.
8. **Newer-only.** Strictly greater than the running image's version
   (`/etc/playos/build-info` `PLAYOS_VERSION`; boot.json as fallback); equal/older is
   `up_to_date`; downgrade stays a recovery/USB operation.
9. **Channel is baked in.** `PLAYOS_CHANNEL=dev|prod` in `/etc/playos/build-info`; a manifest
   whose channel differs is `channel_mismatch`.
10. **UI semantics.** Check → available version/size; Confirm → download and stage; **Apply
    Update** writes the inactive slot (existing `ApplyUpdate`); **Restart to Apply** reboots.
11. **`UpdateProgress` uses `step`** (`manifest`, `verify`, `download`, `apply`); the existing
    `"stage":"verify"` emit site is corrected in 23.3.
12. **GitHub Releases is the first source.** An empty `CheckForUpdate` URL resolves in init:
    the first line of `/data/config/update-url`, else the channel default —
    prod `https://github.com/PlayOS-Foundation/playos-refdistro/releases/latest/download/playos-update.json`,
    dev `https://github.com/PlayOS-Foundation/playos-refdistro/releases/download/dev-latest/playos-update.json`.

---

## Contract shared by the sub-sprints

### Bundle `playosb-3`

```
[4B "PBS1"][u32 header_len][JSON header][rootfs payload][boot payload]
[u32 sig_len=64][64B Ed25519 signature over the header bytes]
```

The signature input is exactly the `header_len` bytes that follow the length field — the same
bytes the verifier parses, never a re-serialisation. `file_size == 8 + header_len + Σ sizes + 4 + 64`
is required, so truncation and trailing junk both fail.

```json
{"format":"playosb-3","version":"0.4.0","sig_alg":"ed25519",
 "payloads":[{"kind":"rootfs","size":…,"sha256":"…"},
             {"kind":"boot","size":…,"sha256":"…"}]}
```

The signature is verified before any payload is read; per-payload SHA-256 checks (streamed) are
what tie the payload bytes to the signed header.

### Manifest

```json
{"manifest_version":1,"channel":"dev","version":"0.4.0",
 "bundle_url":"https://…/download/v0.4.0/playos-v0.4.0-rog-ally-update.playosb",
 "bundle_size":138000000,"bundle_sha256":"…"}
```

`playos-update.json.sig` is the raw 64-byte Ed25519 signature over the manifest bytes. Versions
are compared as `MAJOR.MINOR.PATCH` after stripping a leading `v`.

### IPC additions

| Message | Direction | Body |
|---|---|---|
| `CheckForUpdate` | shell → init | `{"url": optional}` |
| `UpdateCheckResult` | init → shell | `{"status":"up_to_date\|update_available\|staged\|error","version","size","reason"}` |
| `StartDownload` | shell → init | `{"url","sha256","size","version"}` |
| `UpdateProgress` | init → shell | `{"step":"manifest\|verify\|download\|apply","percent"}` |
| `DownloadComplete` | init → shell | `{"path","version","size"}` |
| `UpdateError` | init → shell | `{"step","reason"}` |

Reasons: `no_network`, `manifest_fetch_failed`, `manifest_signature_invalid`,
`channel_mismatch`, `same_or_older_version`, `clock_invalid`, `tls_failed`, `download_failed`,
`checksum_mismatch`, `insufficient_space`, `bundle_staged`, `busy`, `invalid_bundle`.
`ApplyUpdate` is unchanged.

---

## Required Repository Changes

| Repo | Work | Sub-sprint |
|---|---|---|
| `playos-refdistro` | v3 writer, update key, manifest writer/signer, `release.yml`, libcurl + CA, fetch helper, QEMU harness | 23.1, 23.2, 23.3 |
| `playos-init` | v3 verifier + embedded update key, preconditions, `CheckForUpdate`/`StartDownload`, staging | 23.1, 23.3 |
| `playos-runtime` | trusted-client helpers for the new messages | 23.3 |
| `playos-shell` | update states, reason text, busy marking during download/apply | 23.4 |
| `playos-spec` | umbrella + four sub-sprints, reason table | all |
| `playos-memorymap` | STATUS rows, release-update recipe | 23.2, 23.4 |

## Agent Task Breakdown

The umbrella's "tasks" are its sub-sprints; each has its own breakdown and close-out.

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S23-T1 | [23.1](Sprint-23.1.md) — bundle v3 + update key + verifier + host tests | `refdistro`, `init` | 🟢 done |
| S23-T2 | [23.2](Sprint-23.2.md) — release artifacts, manifest, signature, channel | `refdistro` | 🟢 done |
| S23-T3 | [23.3](Sprint-23.3.md) — fetch helper, preconditions, staging, QEMU harness | `refdistro`, `init`, `runtime` | 🟢 done |
| S23-T4 | [23.4](Sprint-23.4.md) — shell flow, QEMU + Ally end-to-end, rollback | `shell`, docs | 🟢 done |
| S23-T5 | Umbrella close-out: result, STATUS, versions.lock, README pointers | docs | 🟢 done |

## Acceptance Criteria (exit)

1. 23.1–23.4 all ✅, with their acceptance criteria met.
2. A device with Wi-Fi and a valid clock updates itself from a real GitHub release: check,
   download, apply, reboot, and the new version is running.
3. A deliberately corrupted payload is rejected before any write; a deliberately broken boot
   payload rolls back through the 3-strike mechanism.
4. The offline USB staging path still works.
5. `versions.lock`, `STATUS.md`, the release recipe and the four sub-sprint results are updated.

---

## Risks that span the sub-sprints

| Risk | Where it is handled |
|---|---|
| Signature-over-what ambiguity | 23.1 fixes the byte range and tests a single flipped bit in each region |
| Release pipeline drift (v2 published by mistake) | 23.2 asserts the artifact set and the format string |
| PID 1 blocking on the network | 23.3 keeps the helper separate and reaps it |
| Clock/TLS failure confusing the user | 23.3 maps S47 states to distinct reasons; 23.4 shows them |
| Image size from libcurl + CA | 23.3 measures the delta and records it |
| Testing an updater twice (the updater can brick a slot) | 23.4 does QEMU first, then the Ally, and keeps the USB recovery path in reach |

---

## Result (2026-12-15)

All four sub-sprints shipped: v3 bundles signed over the header with Ed25519, release and
dev-channel manifests, the `playos-update-fetch` helper with init policy/staging, and the shell
Check → Download → Apply → Restart flow. `dev-latest` is the fixed dev update channel
(`releases/download/dev-latest/playos-update.json`); production uses
`releases/latest/download/playos-update.json`; `/data/config/update-url` overrides both.

Verified on the Ally: 0.3.2 → 0.3.4 apply and reboot; a tampered bundle rejected with
`checksum_mismatch` and nothing staged; a broken rootfs rolling back through the 3-strike path
without USB recovery. QEMU shell-driven E2E 26/26. Two device findings from the first installs
were fixed in 0.3.4: the clean-install `boot.json` version (init `30e5b68`) and the missing
`/EFI` rootfs mountpoint plus uninitialized apply state (init `91e9752`, post-build `/EFI`).

Acceptance 1–5 are met; the offline `/data/updates` scan/Apply path is unchanged.
