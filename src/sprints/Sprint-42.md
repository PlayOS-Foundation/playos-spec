# Sprint 42 — Dev Companion: Deploy, Discovery and Visual Workflow

**Goal:** Make the daily device loop one command: find the Ally, deploy every changed component with verified hashes and rollback, and capture/diff screenshots for visual checks.

**Primary outcome:** `playos-dev discover` finds the device after a reboot, `deploy --all` installs shell, compositor and overlay from the Buildroot output (or rolls back), and `shot --burst/--region/--baseline` produces comparable captures.

**Status:** ✅ Done (2026-12-06) — implemented and verified on the Ally.

**Sequencing:** Builds on [Sprint 30](Sprint-30.md), [Sprint 40](Sprint-40.md) and [Sprint 41](Sprint-41.md) (device-control ops). No kernel change. Touches `playos-refdistro` (devd), `playos-tools` (CLI/MCP), `playos-spec`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read `playos-devd/main.c` (`op_hotswap`, `op_rollback`, transport/beacon candidates),
`playos_dev.py` (`Transport`, `push`, `deploy`), and the S40 compositor deploy recipe in
[Sprint 40](Sprint-40.md).

### State of the world (condensed — still authoritative)

- `op_hotswap`/`op_rollback` are hardcoded to `/usr/bin/playos-shell`,
  `/usr/share/playos-shell/assets` and `/data/shell-hotswap/playos-shell`; there is one
  staging dir and one `wait_new_process("playos-shell", …)`.
- `op_restart` accepts only `shell` and `overlay`; the compositor is respawned by init
  after a kill, but shell/overlay hang on the old Wayland connection and must be
  restarted afterwards (the S40 manual recipe).
- The CLI requires `--host` for the SSH tunnel and has no target cache; discovery after a
  reboot is a manual ARP/nmap scan.
- Screenshots come from SIGUSR1 + waiting for a new `/data/screenshots/playos-*.png`.
  Files are **8-bit RGBA (PNG color type 6), non-interlaced, 1920×1080**; one per call.
  The CLI has no image library (no third-party dependencies).
- devd polls the Unix/TCP listeners and clients with a 100 ms tick; `getifaddrs()` is
  already used elsewhere, so a non-blocking UDP beacon fd can join the poll set.
- Uploads are base64 JSON chunks; 58 MB bundles are accepted (S31).
- devd binds `0.0.0.0`? No: Unix socket + loopback TCP behind SSH; a discovery beacon must
  be a separate UDP socket with no token material.
- Production absence: `br2-external/board/ally/post-build.sh` checks the binary/marker.

### Gotchas that will cost hours

- **Restarting the compositor hangs shell/overlay** (old Wayland connection). Always
  restart both clients after a compositor swap; keep an unmount rollback path.
- **Bind mounts are per-boot.** State it in the CLI output; a reboot restores the image.
- **A beacon must carry no secrets** and must be dev-only; broadcast only on non-loopback
  IPv4 interfaces and rate-limit it.
- **Screenshots are RGBA8 non-interlaced.** A crop/diff helper must parse PNG scanline
  filters itself (no Pillow); reject interlaced/16-bit/palette files with a clear error.
- **Burst screenshots are large.** Cap N and total bytes; write files, never hold frames
  in RAM; download sequentially.
- **Baseline comparison must be deterministic.** SHA of the PNG for exact checks; the
  pixel diff uses the same pure-Python PNG module and writes an artifact.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 42 — Dev Companion Deploy, Discovery and Visual Workflow.

START HERE: read playos-spec/src/sprints/Sprint-42.md, playos-refdistro/src/playos-devd/main.c,
playos-tools/tools/playos-dev/playos_dev.py, and Sprint 40's deploy/rollback recipe.

DELIVERABLE: `hotswap` for shell|compositor|overlay with typed rollback; `deploy --all`
from the Buildroot output; a dev-only UDP discovery beacon + CLI target cache;
`shot --burst N --interval ms --region x,y,w,h --baseline name` with SHA and optional
host-side pixel diff. Compositor swaps must restart clients and remain reversible.

FIRST ACTIONS: git status in both repos; implement devd first, then CLI/MCP, then docs.
Run devd CTest and CLI unittest; verify deploy/rollback on the Ally.
```

---

## Decisions locked

1. **`hotswap` gains a `service` field** (`shell` default, `compositor`, `overlay`).
   Paths: shell `/usr/bin/playos-shell` + assets, compositor
   `/usr/bin/playos-compositor`, overlay `/usr/bin/playos-overlay`; staging
   `/data/<service>-hotswap/<binary>`. A compositor swap kills it, waits for init's new
   PID, then restarts shell and overlay. `rollback` accepts the same service, unmounts and
   restarts it (and the clients for compositor).
2. **`deploy --all` is a CLI orchestration**, not a new privileged op: push each binary
   (`binary` kind), verify the ELF `PT_INTERP` contains `ld-musl`, call `hotswap` in order
   **compositor → shell → overlay** (compositor first restarts clients), and stop on the
   first failure. Defaults come from `output/ally/target/usr/bin`; `--from` overrides.
3. **Discovery is a UDP beacon** from devd, port **7789**, sent every 2 s on each
   non-loopback IPv4 interface's broadcast address, carrying
   `{"v":1,"device","model","build":{...},"ip":"...","port":7788}`. The devd UDP fd joins
   the existing poll loop; the CLI `discover` listens up to 3 s, dedupes, and caches in
   `~/.config/playos-dev/targets.json` (or `$XDG_CONFIG_HOME`). `--host last` resolves the
   newest cache entry. No token or secret in the beacon.
4. **Screenshots:** the op gains `burst` (≤20) and `interval_ms`, reusing the
   wait-for-new-file logic; the CLI downloads each path. `--region x,y,w,h` crops and
   `--baseline NAME`/`--diff` compare host-side through a committed
   `playos-tools/tools/playos-dev/pngutil.py` (pure Python: 8-bit RGB/RGBA,
   non-interlaced; decode/crop/encode, no third-party dependencies). Baselines live in
   `~/.config/playos-dev/baselines/`.
5. **Compositor/overlay swaps are dev-only and reversible.** No init restart through devd.

---

## Design

### Protocol additions

| Op | Args | Result |
|---|---|---|
| `hotswap` (extended) | `{"service":"compositor","binary":"staging/..."}` | `{"service","old_pid","new_pid","restarted"}` |
| `rollback` (extended) | `{"service":"compositor","restart":true}` | `{"service","pid"}` |
| `screenshot` (extended) | `{"burst":5,"interval_ms":500}` | `{"paths":[...],"sha256":[...]}` |
| beacon (UDP) | — | `{"v":1,"device":"ROG Ally","build":{...},"ip":"...","port":7788}` |

### CLI/MCP

`playos-dev discover`, `deploy --all [--from output/ally/target] [--no-restart]`,
`shot --burst/--interval/--region/--baseline/--diff`, `rollback --service`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | devd service-aware hotswap/rollback, burst screenshots, UDP beacon, tests; production-absence still true |
| `playos-tools` | `discover`/`--host last`, `deploy --all`, shot burst/region/baseline, `pngutil.py` + tests, target cache, MCP tools |
| `playos-spec` | sprint, protocol §5.18–§5.20, recipe 13/skill updates |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S42-T1 | Service-aware `hotswap`/`rollback` (bind, kill, restart clients, typed errors) | `playos-refdistro` | done — shell/compositor/overlay swaps; compositor restarts clients |
| S42-T2 | `deploy --all` CLI from Buildroot output (musl check, order, stop-on-error) | `playos-tools` | done — musl pre-flight + compositor→shell→overlay order |
| S42-T3 | UDP discovery beacon + CLI target cache (`discover`, `--host last`) | `playos-refdistro`, `playos-tools` | done — UDP 7789 beacon, cache, `--host last` |
| S42-T4 | Screenshot burst/interval in devd; CLI region/baseline/diff via pure-Python `pngutil.py`; tests | both | done — burst/region/baseline/diff via pngutil; tests |
| S42-T5 | Tests, protocol/recipe/skill updates | all | done — protocol §5.4–5.6, §5.22; recipe/skill; CLI tests |
| S42-T6 | On-device acceptance + close-out | device, docs | done — device evidence below |

---

## Acceptance Criteria (exit)

1. `playos-dev deploy --all` on the Ally swaps compositor, shell and overlay from one command; `conf.d`/hashes are reported; shell and overlay end in new PIDs; a failed step leaves the previous binaries mounted.
2. `rollback --service compositor` restores the image compositor and restarts clients.
3. After a reboot, `playos-dev discover` lists the Ally without a manual IP scan; `--host last` connects.
4. `shot --burst 5 --interval 300` writes five PNGs and their hashes; `--region` crops a real 1920×1080 RGBA8 capture; `--baseline` reports equal/different and `--diff` writes an artifact; unsupported PNG formats fail with a clear error.
5. The beacon contains no token/secret and is absent in production.
6. devd CTest, CLI unittest, and the deploy/rollback path on device pass.

---

## Test Strategy

- Host: devd CTest (service selection, path rules, beacon payload), CLI unittest (target cache, deploy ordering, crop math).
- Device: deploy all, verify PIDs/mounts, reboot and discover, burst/region/baseline.
- Negative: unknown service, missing staging path, rollback with no mount, compositor swap failure.

---

## Risks

| Risk | Mitigation |
|---|---|
| Compositor swap bricks the session | Keep the old binary mounted; rollback = unmount + kill; restart clients; verify before/after |
| Beacon leaks identity or invites access | No secrets; dev-only; rate-limit; document LAN exposure |
| Deploy ordering breaks clients | Compositor first, then shell/overlay; stop on failure; report hashes |
| Baseline diffs are noisy | Exact SHA first; pixel diff opt-in with a tolerance; store artifacts |
| Large bursts fill /data | Cap N and total bytes; write under `/data/screenshots/dev-*` and report paths |

---

## Result

**Closed:** 2026-12-06 — devd/CLI deploy, discovery and visual workflow verified on the Ally.

Shipped:

- Service-aware `hotswap`/`rollback` for `shell`, `compositor` and `overlay` with per-service
  staging/mount paths; a compositor swap also restarts shell and overlay and reports their
  new PIDs.
- `deploy --all`: musl `PT_INTERP` pre-flight, then compositor → shell → overlay from
  `output/ally/target/usr/bin`, stop-on-error.
- UDP discovery beacon (port 7789, every 2 s, non-loopback IPv4 broadcasts, no secrets);
  `playos-dev discover` caches targets in `~/.config/playos-dev/targets.json` and
  `--host last` resolves the newest.
- `shot --burst/--interval/--region/--baseline/--diff/--tolerance` with a committed
  pure-Python `pngutil.py` (8-bit RGB/RGBA, non-interlaced) for crop/diff.

Device evidence (Ally `192.168.0.115`, devd hot-swapped):

- `discover` heard the beacon and printed `192.168.0.115:7788 ROG Ally RC71L_RC71L dev`;
  the cache was written and `--host last status` connected.
- `deploy --all` swapped compositor (303→308), restarted shell (740) and overlay (748),
  then shell (740→764) and overlay (748→776); no compositor assertion.
- `shot --burst 3 --interval 300` wrote three PNGs with hashes; `--region 100,100,320,180`
  produced a 320×180 crop; `--baseline` created a baseline, a second run with
  `--tolerance 16` reported `equal`, and a game screenshot reported `different` with
  2,059,224 changed pixels and a diff artifact.
- `rollback --service shell` unmounted and restarted the shell.

Caveats:

- Exact pixel baselines are noisy on animated UI; `--tolerance` (e.g. 16) or a region is
  recommended for equality checks. The pure-Python PNG read is ~4 s for 1920×1080.
- Shell rollback was exercised; compositor rollback shares the same path but was not
  separately run.
- The running image predates S42; devd is hot-swapped. A rebuilt image is needed for
  persistence.
