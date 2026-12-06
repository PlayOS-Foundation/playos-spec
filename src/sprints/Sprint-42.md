# Sprint 42 — Dev Companion: Deploy, Discovery and Visual Workflow

**Goal:** Make the daily device loop one command: find the Ally, deploy every changed component with verified hashes and rollback, and capture/diff screenshots for visual checks.

**Primary outcome:** `playos-dev discover` finds the device after a reboot, `deploy --all` installs shell, compositor and overlay from the Buildroot output (or rolls back), and `shot --burst/--region/--baseline` produces comparable captures.

**Status:** 🟡 Specified (2026-12-06).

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

- `hotswap` today applies only shell binary/assets; the compositor needs a manual bind
  mount + kill + client restart (proved in S40).
- `rollback` unmounts shell/assets and restarts the shell.
- The CLI resolves the Ally by `--host`; discovery is manual (ARP/nmap) after reboots.
- Screenshots come from the shell's SIGUSR1 path via devd; one full 1920×1080 PNG per call.
- Uploads are base64 JSON chunks; 58 MB bundles are accepted (S31).
- devd binds `0.0.0.0`? No: Unix socket + loopback TCP behind SSH; a discovery beacon must
  be a separate UDP socket with no token material.
- Production absence: `br2-external/board/ally/post-build.sh` checks the binary/marker.

### Gotchas that will cost hours

- **Restarting the compositor hangs shell/overlay** (old Wayland connection). Always
  restart both clients after a compositor swap; keep an unmount rollback path.
- **Bind mounts are per-boot.** State it in the CLI output; a reboot restores the image.
- **A beacon must carry no secrets** and must be dev-only; bind to the LAN interface and
  rate-limit it.
- **Burst screenshots are large.** Write to a directory, cap N, and never keep them in RAM.
- **Baseline comparison must be deterministic.** Hash the PNG bytes for exact checks; a
  pixel diff is host-side and optional (no new Python dependencies).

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
   Compositor/overlay use a bind mount + kill; init respawns; result includes old/new PID.
   `rollback` accepts the same service and unmounts.
2. **`deploy --all` is a CLI orchestration**, not a new privileged op: push each binary
   (`binary` kind), call `hotswap` per service in order (compositor → shell/overlay),
   verify the musl interpreter first, and stop on the first failure.
3. **Discovery is a UDP beacon** from devd (`255.255.255.255` or the interface broadcast,
   port 7789) carrying `{device, build, ip, port}`; the CLI listens/caches in
   `~/.config/playos-dev/targets.json`. No token or secret in the beacon.
4. **Screenshots:** `burst` N frames at an interval; `region` crop is applied host-side;
   `baseline` compares the PNG SHA and, when requested, a host-side pixel diff. No new
   runtime dependency.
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
| `playos-tools` | `discover`, `deploy --all`, shot options, target cache, MCP tools, tests |
| `playos-spec` | sprint, protocol §5.18–§5.20, recipe 13/skill updates |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S42-T1 | Service-aware `hotswap`/`rollback` (bind, kill, restart clients, typed errors) | `playos-refdistro` | not started |
| S42-T2 | `deploy --all` CLI from Buildroot output (musl check, order, stop-on-error) | `playos-tools` | not started |
| S42-T3 | UDP discovery beacon + CLI target cache (`discover`, `--host last`) | `playos-refdistro`, `playos-tools` | not started |
| S42-T4 | Screenshot burst/region/baseline SHA + optional host pixel diff | both | not started |
| S42-T5 | Tests, protocol/recipe/skill updates | all | not started |
| S42-T6 | On-device acceptance + close-out | device, docs | not started |

---

## Acceptance Criteria (exit)

1. `playos-dev deploy --all` on the Ally swaps compositor, shell and overlay from one command; `conf.d`/hashes are reported; shell and overlay end in new PIDs; a failed step leaves the previous binaries mounted.
2. `rollback --service compositor` restores the image compositor and restarts clients.
3. After a reboot, `playos-dev discover` lists the Ally without a manual IP scan; `--host last` connects.
4. `shot --burst 5 --interval 300` writes five PNGs and their hashes; `--region` crops; `--baseline` reports equal/different and `--diff` produces a diff artifact.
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

**Closed:** — (filled at close-out).
