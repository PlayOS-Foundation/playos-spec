# Sprint 23 — Internet Update Delivery (GitHub Releases)

**Goal:** Deliver the already-built A/B update engine an internet delivery path:
the device discovers a signed update manifest on GitHub Releases, downloads the
`.playosb` bundle over HTTPS, verifies it, and hands it to the existing
`ApplyUpdate` flow — all user-initiated (no background downloads), with the
offline USB staging path untouched.

**Primary outcome:** on a Wi-Fi-connected ROG Ally, Settings → Check for Update
shows the newest published version and size, the user confirms, a progress bar
tracks the download, and Restart to Apply performs the existing atomic A/B
update with automatic rollback still intact.

**Status:** Specified — implementation not started (2026-09-27). S23-T1 (spec
wiring) is done; T2–T10 are pending.

**Prerequisites:** Sprint 11 (A/B update engine, `.playosb` format, `ApplyUpdate`
IPC), Sprint 12 (Ed25519 key infrastructure), Sprint 16 (`playos-net` Wi-Fi for
on-device validation), and the tag-triggered release pipeline
(`playos-refdistro/.github/workflows/release.yml`).

---

## Handover for a new agent — start here

This sprint is specified; implementation has not started. S23-T1 (spec wiring)
is done — see the task grid. Everything below is locked by decision
(2026-09-27): **GitHub Releases as the update source, discovery + download
inside `playos-init`, manual check only.** Do not re-litigate; raise a
measurement or a contradiction if you find one.

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-init playos-refdistro playos-shell; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this doc, `sprints/Sprint-11.md` (the A/B engine + `.playosb` format),
`playos-refdistro/scripts/create-update-bundle.sh` (bundle layout),
`scripts/sign-manifest.sh` (Ed25519 dev key), `playos-init/src/ipc_handler.c`
(`ApplyUpdate` at ~line 948), and `playos-shell/src/screen_settings.c` (the
update rows + `scan_updates()`).

### What already exists (do not rebuild)

- `.playosb` bundle: `PBS1` magic + JSON header (`version`, `payload_size`,
  `payload_sha256`) + squashfs payload + HMAC-SHA256 signature (**dev key**).
- `ApplyUpdate` IPC → verify → write inactive slot → `boot.json` → reboot;
  `UpdateProgress {step, percent}`; 3-strike rollback + ShellReady marks good.
- Shell rows: Check for Update / Apply Update / Restart to Apply (check today
  only scans `/data/updates/`).
- Release pipeline publishes `.playosb` + `SHA256SUMS.txt` to GitHub Releases.
- Ed25519 dev key + init-embedded public key (Sprint 12 game manifests).

---

## Decisions Locked

1. **Source:** GitHub Releases for the first cut, via the stable
   `releases/latest/download/<asset>` URL (no API, no rate limits). The
   manifest URL is configurable (`/data/config/update-url`), so a self-hosted
   server later is a config change, not a code change.
2. **Owner:** `playos-init` performs discovery + download. It is already trusted,
   already applies updates, and already embeds the Ed25519 public key. No new
   `playos-update` daemon.
3. **Policy:** manual check only. The user opens Settings → Check for Update,
   sees version + size, and confirms the download. No timers, no background
   download, no auto-apply.
4. **Trust = signature, not server.** Manifest and bundle are Ed25519-signed.
   TLS protects privacy; any mirror/CDN may serve the bytes. HTTPS is still
   required (no plaintext HTTP except an explicit dev override).
5. **Bundle format v2 (`PBS2`)** replaces the HMAC-SHA256 dev signature with an
   Ed25519 detached signature, reusing the Sprint 12 key infrastructure.
   `create-update-bundle.sh` and init's verifier are updated together.
6. **libcurl** provides HTTPS (CA bundle, resume, progress callbacks). A
   hand-rolled TLS client is explicitly rejected for this sprint.

---

## Design

### Manifest (`update.json`)

Published as a GitHub Release asset, signed with the same Ed25519 dev key:

```json
{
  "manifest_version": 1,
  "channel": "dev",
  "version": "0.4.0",
  "bundle_url": "https://github.com/PlayOS-Foundation/playos-refdistro/releases/download/v0.4.0/playos-v0.4.0-rog-ally-update.playosb",
  "bundle_size": 373293056,
  "bundle_sha256": "…",
  "signature": "…ed25519 over the canonical JSON with signature omitted…"
}
```

- Stable latest URL: `https://github.com/PlayOS-Foundation/playos-refdistro/releases/latest/download/playos-update.json`
- Device channel (`dev`/`prod`) comes from the image; a manifest whose
  `channel` differs is rejected.
- Version compare is semantic (`0.3.0` → `0.4.0`); the manifest is ignored if
  its version is **not strictly newer** than the active slot's version.

### IPC additions (shell ⇄ init)

| Message | Direction | Purpose |
|---|---|---|
| `CheckForUpdate { url? }` | shell → init | Fetch manifest, verify signature, compare version. `url` is optional; when absent init uses `/data/config/update-url` if present, else the baked-in default |
| `UpdateCheckResult { status: up_to_date\|update_available\|error, version, size, reason? }` | init → shell | Check outcome |
| `StartDownload { url, sha256, version }` | shell → init | Download the bundle |
| `UpdateProgress { step: "download", percent }` | init → shell | Existing event, reused |
| `DownloadComplete { path: "/data/updates/<v>.playosb" }` | init → shell | Staged and verified |
| `UpdateError { step, reason }` | init → shell | Extended reasons: `manifest_fetch_failed`, `manifest_signature_invalid`, `channel_mismatch`, `same_or_older_version`, `download_failed`, `checksum_mismatch`, `insufficient_space` |

`ApplyUpdate` and the rest of the engine are unchanged.

> **Field-name note:** the S11 `UpdateProgress` event is documented (Sprint 11,
> `runtime-ipc.md`) as `{step, percent}`, but the current emit site in
> `playos-init/src/ipc_handler.c` writes `"stage"`. S23 standardizes on **`step`**;
> T5/T6 align the emit site while adding the download step.

### Download and staging

1. Free-space pre-check: `/data` free ≥ `bundle_size` + 64 MiB, else
   `insufficient_space`.
2. Download to `/data/updates/.part` with `CURLOPT_RESUME_FROM` (resume after
   interruption) and a progress callback feeding `UpdateProgress`.
3. Verify `bundle_sha256`; delete `.part` on mismatch.
4. `fsync` + rename to `/data/updates/<version>.playosb` (atomic). Exactly one
   ready bundle — if one exists, refuse a second until applied.

### Verification chain

```
TLS (libcurl + CA bundle) → manifest Ed25519 signature → bundle Ed25519
signature (PBS2) → payload_sha256 inside the bundle header → ApplyUpdate's
existing verification → inactive slot write → boot.json → reboot → 3-strike
rollback
```

### Shell UI (Settings → System tab)

- **Check for Update** → `CheckForUpdate` → shows `v0.4.0 available (356 MB)`
  or `Up to date`.
- Confirm → `StartDownload` → progress row reuses the existing gauge.
- **Restart to Apply** becomes enabled on `DownloadComplete` (same state as
  today's staged-bundle scan).
- While a game is running, download is allowed but apply is not (existing
  `game running` rejection stays).

### Config

- `/data/config/update-url` — overrides the baked-in default
  (`https://github.com/PlayOS-Foundation/playos-refdistro/releases/latest/download/playos-update.json`).
- Channel from image (`dev` defconfig vs `prod` defconfig).
- `http://` URLs rejected unless `/data/config/allow-http-update` exists (dev
  override for local testing).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `libcurl` + `ca-certificates` in dev and prod defconfigs; `create-update-bundle.sh` → PBS2/Ed25519; `release.yml` publishes signed `playos-update.json`; update URL + channel baked in |
| `playos-init` | PBS2 verifier; `CheckForUpdate` + `StartDownload` IPC; libcurl download worker; staging/rename/free-space logic |
| `playos-shell` | Check-for-Update flow UI (version/size → confirm → progress → restart), IPC wiring |
| `playos-spec` | This doc, roadmap/post-mvp/SUMMARY updates |
| `playos-tools` | (optional) host helper to print the signed manifest for a given release for debugging |

## Explicitly Out of Scope

- Self-hosted update server (config-ready, not built)
- Background auto-check / auto-download
- Delta updates, content-addressed CDN, signed `.play` content packages
- Production signing key rotation (dev key until release engineering decides)
- The offline USB/SD staging path (unchanged, regression-tested)

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S23-T1 | This spec + roadmap/post-mvp/SUMMARY wiring | `playos-spec` | done | `4dae738`: doc authored + roadmap/post-mvp/SUMMARY wired; links verified |
| S23-T2 | Bundle v2 (`PBS2`): Ed25519 signature in `create-update-bundle.sh` + init verifier | `playos-refdistro`, `playos-init` | not started |
| S23-T3 | Manifest format + signing; `release.yml` publishes signed `playos-update.json` | `playos-refdistro` | not started |
| S23-T4 | `libcurl` + `ca-certificates` in defconfigs; update URL + channel baked in | `playos-refdistro` | not started |
| S23-T5 | `CheckForUpdate` IPC: fetch, verify, compare | `playos-init` | not started |
| S23-T6 | `StartDownload` IPC: resume-capable download, sha256, staging, free-space | `playos-init` | not started |
| S23-T7 | Shell Check-for-Update UI flow + progress | `playos-shell` | not started |
| S23-T8 | Config handling: `/data/config/update-url`, channel, http dev override | `playos-init` | not started |
| S23-T9 | End-to-end validation on the Ally + USB-path regression | all | not started |
| S23-T10 | Result write-up, pins, spec close | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. On Wi-Fi, Settings → Check for Update reports `up_to_date` or
   `update_available` with correct version + size for the published release.
2. Confirmed download shows live progress, resumes after an interruption, and
   lands exactly one verified bundle in `/data/updates/`.
3. Signature chain enforced end-to-end: a tampered manifest or bundle is
   rejected with a specific `UpdateError` reason; no partition is written.
4. Newer-only policy: equal/older versions report `up_to_date`; downgrade still
   possible via recovery rollback (unchanged).
5. Restart to Apply → existing `ApplyUpdate` → reboot into the new slot;
   3-strike rollback verified intact afterwards.
6. Offline USB/SD staging path still works (regression).
7. Prod image retains update capability while keeping its no-shell/no-debug
   hygiene (update flows through the shell UI, not a CLI).
8. Spec result section filled; roadmap/post-mvp/SUMMARY updated; pins bumped.

## Test Strategy

- Host: unit-test PBS2 verify + manifest sign/verify + version compare.
- QEMU: dev-rig with a local HTTP server + dev override URL (fast loop).
- Ally: real GitHub release → download over Wi-Fi → apply → rollback check;
  screenshot evidence per step.

## Risks

| Risk | Mitigation |
|---|---|
| `libcurl` + CA bundle inflates the image | Measured at S23-T4; dev-only override for local testing |
| GitHub rate limits / availability | Stable `releases/latest/download` URL; configurable source |
| Interrupted large download | `CURLOPT_RESUME_FROM` + `.part` staging |
| Signature/verifier mismatch | PBS2 format bumps make old/new bundles unambiguously distinct |
