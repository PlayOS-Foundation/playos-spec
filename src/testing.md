# PlayOS Testing Strategy

> **Cross-references:** [architecture.md](architecture.md) §19, [dev-environment.md](dev-environment.md), Sprint docs

---

## CI Layers

Testing is organized in seven device/CI layers, each building on the previous, plus a
host session-smoke layer for the desktop-hosted PlayOS session (Sprint 135):

| Layer | Where | What |
|---|---|---|
| 1 | Host | Unit tests — logic, IPC serialization, manifest parsing |
| 2 | Host | Buildroot clean build — compilation and packaging |
| 3 | QEMU/OVMF | Boot test — UEFI boot to shell prompt |
| 4 | QEMU | Compositor + shell smoke test |
| 5 | QEMU | Game lifecycle integration test |
| 6 | ROG Ally | Physical device smoke test |
| 7 | ROG Ally | Long-running stability and update test |

**Layers 1–5 run on every PR and push to `main`.**  
**Layers 6–7 run on release candidates and scheduled nightly builds.**

**Web browser quality gates (Sprint 144):** the public web surfaces carry committed Playwright
suites whose tooling is dev/CI-only and lives outside the shipped trees —
`playos-foundation/tools/web/` (smoke, axe WCAG 2 A/AA + 2.2 AA, visual baselines, external
`links.py`, Lighthouse budgets against a local static server) run by
`playos-foundation/.github/workflows/web-verify.yml`; `playos-marketplace/web-test/` (portal smoke
against `fixtures/catalog.json`, axe, visual baselines) run by `marketplace-verify.yml`; and
`playos-cloud/tools/webtest/` (axe + smoke on `/activate` and `/publisher` signed out against a
locally started `cmd/web`) run by the `web-pages` job in `account.yml`. axe must report 0
serious/critical; Lighthouse budgets are performance ≥ 0.85, accessibility ≥ 0.95,
best-practices ≥ 0.90, SEO ≥ 0.90, LCP ≤ 2.0 s, CLS ≤ 0.05, TBT ≤ 200 ms, JS ≤ 80 KB, CSS ≤ 50 KB,
image ≤ 800 KB. Visual baselines are refreshed only with evidence recorded in the sprint Result.

**Performance regression (Sprint 64):** dev images run `bench-smoke` nightly and `bench-full`
weekly through `playos-refdistro/.github/workflows/device-bench.yml` against the checked-in
`baselines/ally-1080p.json` (tolerances 10% / 5 °C). QEMU/emulator runs validate schema and
tooling only; softpipe numbers are not a performance baseline. Workloads, baseline update rules
and the external-tool policy live in `playos-tools/docs/benchmarking.md`.

---

## Game contract checks (Sprint 122)

Before a game reaches Layer 2 or a device, the SDK CLI can check it against the game
contract with `playos check <game> --json` and record the result in
`playos test <game> --report FILE`. These checks are read-only and must not modify game
files.

**Fixed check IDs (in order):**

| Check ID | Severity | Meaning |
|---|---|---|
| `manifest.valid` | error | `game-manifest-v1` schema, safe id, fields, cloud arrays |
| `manifest.assets` | error | icon declared, safe relative path, file present |
| `manifest.executable` | error | executable missing and project has no build system; CMake/Meson source projects with unstaged `bin/game` produce the warning `executable_not_staged` |
| `paths.safe` | error | package-collection path/symlink rules |
| `package.hygiene` | warning | build directories, stray `.gpk` files, large files |
| `security.secrets` | error | `.env`, private keys, credential-like filenames |
| `source.forbidden_runtime` | error | hard markers (`/run/playos`, `control.sock`, `compositor.sock`, `/dev/dri`, `drmOpen`, `DRM_IOCTL_`, private `playos_*_v1` interfaces) in comment-stripped C/C++/Rust/Zig sources; raw `/dev/input` is a warning |
| `sdk.api_compatibility` | error | manifest `api_version` against SDK headers/bundle manifest; records `sdk.exported` |
| `recipe.valid` | error | optional `data/recipe.json` (when present) is a strict bounded `game-recipe-v1` document with safe existing `.png`/`.wav` references; absent recipes report `skip` (S138; see [`game-recipes.md`](game-recipes.md)) |

Check status is one of `pass`, `fail`, `warn`, `parked`, `skip` (dependent checks are
`skip` when an earlier required check fails). `ok` is true iff no `error`-severity check
failed; warnings never fail the command. Static findings are lint-level; runtime
enforcement remains Landlock/seccomp and the sandbox tests — a check never relaxes them.

**Report schema `playos-test-report-v1`** (deterministic, no timestamps):

- `schema`: `"playos-test-report-v1"`, `ok`, `command`
- `project`: `{"id","name","version","root","build_system"}`
- `sdk`: `{"version","libplayos_version","api_version","api_minor","exported"}`
- `tiers`: `static`, `build`, `host`, `device` status strings
- `checks`: `[{"id","severity","status","message","evidence"?}]` in fixed check-ID order
- `profiles`: per-profile build result (`profile`, `status`, `artifact`, `abi`, `size`,
  `build_dir`), plus legacy `manifest`, `profiles_tested`, `results` fields on
  `playos test`
- `warnings`, `parked`: string lists (`"<id>: <message>"`)

`playos test` runs the static tier first (a static failure skips builds), then builds
the requested `--profile device|desktop|emulator` profiles (default device + desktop for
CMake, device for Meson). `--runtime [--runtime-timeout SECONDS]` is opt-in: a bounded
desktop startup probe under the current display or `xvfb-run -a`, where a timeout without
a crash is a pass, a nonzero exit or signal is a fail, and a missing display/`xvfb-run`
is `parked`. The `device` tier is always `parked` in automated test runs; device
lifecycle/sandbox checks require explicit `playos deploy`/`playos run --profile device`/
`playos logs` against a dev image.

### Acceptance tier (Sprint 139)

`playos test <dir> --acceptance [--acceptance-timeout S] [--screenshot FILE |
--screenshot-dir DIR] [--require-session] [--keep] [--report FILE] [--json]` runs one
deterministic verdict for a generated (or hand-written) game. In acceptance mode the
default device/desktop profile builds are skipped; an explicit `--profile P` adds them.
The result is a `playos-acceptance-v1` object nested under `acceptance`, with
`tiers.acceptance` added to `playos-test-report-v1` (existing fields unchanged).

**Fixed step order** (`id`, `required`): `validate`, `check`, `asset_check`,
`build:session`, `session_smoke`, `screenshot`, `package_verify`, `host_profile`
(optional, always `parked` in v1). Statuses are `pass`, `fail`, `warn`, `parked`, `skip`;
each step has `message` and optional `evidence`/`parked_reason`.

- `validate`/`check` derive from the static `playos check` report; `asset_check` runs
  `playos asset check` (`asset.run_asset_check`). A static/content failure marks those
  steps `fail` and `skip`s dependent build/session/package steps.
- `build:session` builds the session profile into a temporary build directory (no
  project mutation). `session_smoke` and `screenshot` come from one
  `playos session <dir> --no-build --build-dir <tmp> --launch --screenshot <file>
  --screenshot-timeout <acceptance-timeout> --json` child run; `session_smoke` requires
  `ok`/`launched`, shell ready (`entering main loop`), game start
  (`async: game started`/`GameSurfaceReady`/`GAME_FOREGROUND`) and clean exit codes
  (`0`/SIGTERM/SIGINT). `screenshot` validates PNG signature, IHDR CRC/dimensions against
  session metadata, and a 1 KiB byte floor; `--screenshot FILE`/`--screenshot-dir DIR`
  preserve the PNG, otherwise it lives in the temp acceptance dir (kept with `--keep`).
- `package_verify` stages a temp copy of the project (ignoring build dirs), copies the
  session build artifact to the manifest executable path when absent, packages and
  verifies the `.gpk` in temp using the package public key (no project mutation, no
  network).
- **Display handling:** a parent `WAYLAND_DISPLAY` is used as-is; otherwise a private
  headless Weston (`weston --backend=headless-backend.so --socket=wayland-0`, fresh 0700
  temp `XDG_RUNTIME_DIR`, temp `PLAYOS_SESSION_ROOT`) is started with bounded socket
  wait and torn down in `finally`; when `weston` is absent the two session steps are
  `parked` with `completed:false` (`parked_reason`).
- **Exit/report semantics:** `acceptance.ok` is true iff no required step `fail`ed;
  `completed` is true iff every required step is `pass`/`warn`/`skip`; `tiers.acceptance`
  is `fail` (required failure), `parked` (required step parked) or `pass`. Without
  `--require-session`, parked session/screenshot leave `ok:true`, `completed:false` and
  exit 0 only when all other required steps passed; `--require-session` converts those
  parked steps to `fail` (`ok:false`, exit 1, message suffixed `--require-session`).
- **Bounds/safety:** child CLI runs are process-group bounded
  (`--acceptance-timeout`, default 60 s; build:session uses max(timeout, 300 s)); timeouts
  kill the group and become `fail` steps with `timeout` evidence; log excerpts are capped
  (40 lines / 4 KiB); temp dirs are removed unless `--keep`. Failed steps include an
  actionable message; a `playos report <dir>` hint is emitted only when the optional
  S131 `report` command exists, otherwise `playos explain`/log guidance.
- **Fixtures:** `playos-tools/sdk/tests/fixtures/` carries a good minimal game
  (first-frame raylib + lifecycle) and broken fixtures (bad manifest, bad icon,
  forbidden runtime access, early crash, no first frame). Fake-driven unit tests cover
  the step machine/headless manager without a display; real headless-Weston acceptance is
  conditional where `weston`/`sdk/session` are unavailable. MCP `sdk_test` accepts
  `acceptance`, `acceptance_timeout`, `screenshot`, `screenshot_dir`, `require_session`
  and `keep` and returns the same payload (18 tools total).

`playos ci init` generates the portable GitHub Actions workflow
(`.github/workflows/playos-ci.yml`) implementing this contract against a standalone SDK
bundle. Exported-SDK CI in `playos-refdistro` runs the same contract against the bundle it
builds (`doctor --verify-checksums`, `sdk info`, `playos check` on a template, `smoke.sh`,
`playos test --report` on `sdk-reference`, package/verify round-trip) and records the SDK
version without requiring a device.

---

## Layer 1 — Host Unit Tests

Each repository has a native host build with unit tests:

```bash
# Build and test on the host (no cross-compilation needed)
cmake -S playos-platform-api -B build-host -DPLAYOS_BACKEND=stub
cmake --build build-host
ctest --test-dir build-host --output-on-failure
```

**What to unit test:**

| Component | Tests |
|---|---|
| `playos-runtime` | IPC message serialization/deserialization; version mismatch handling; all message types round-trip |
| `playos-platform-api` | Input state bitmask helpers; manifest parser; storage path construction; lifecycle fd read |
| `playos-init` | Boot sequence logic; game launch validation; supervisor restart counter; shutdown sequence |
| `playos-compositor` | State machine transitions (all valid and invalid transitions); GPU selection logic |
| `playos-shell` | Manifest discovery and sorting; controller navigation logic; status bar data formatting |

**CI command:**
```yaml
- name: Unit tests
  run: |
    make setup
    make host-test  # runs ctest for all repos
```

### Session smoke (Sprint 135)

The desktop-hosted session is validated on the host without hardware: a parent
Wayland display (a Linux desktop or `weston --backend=headless-backend.so`) hosts
the nested real compositor, shell and overlay started by `playos session`; a
session-profile build of a sample is launched from the shell and must reach
`GameSurfaceReady`/`GameStarted`, render, exit as `GameExited` and return to the
shell. Software GL (Mesa/llvmpipe) is acceptable. The CLI test suite
(`sdk/tests/test_playos_session.py`), `playos-session` integration test
(`playos-init/tests/host/test_session.py`), compositor/shell path-override tests and
`playos test --profile session` cover the same path in CI. Manual desktop and
WSL2/WSLg validation and the session limits are recorded in
[`desktop-session.md`](desktop-session.md).

---

## Layer 2 — Buildroot Clean Build

Verifies that the entire system compiles cleanly from source.

```yaml
- name: QEMU clean build
  run: |
    make qemu-config
    make qemu-build
```

Expected: no compiler errors or warnings (warnings-as-errors enabled in CI).

For PRs touching only a single component, the CI may optionally run a partial rebuild (`make -C buildroot O=build/qemu playos-compositor-rebuild`) for speed, but a full clean build runs on merge to `main`.

---

## Layer 3 — QEMU/OVMF Boot Test

Boots the built image in QEMU and verifies the system reaches a known-good state.

```bash
# scripts/ci-boot-test.sh
qemu-system-x86_64 \
  -machine q35 -cpu qemu64 -m 2G \
  -bios /usr/share/OVMF/OVMF_CODE.fd \
  -drive file=build/qemu/images/playos-esp.img,... \
  -drive file=build/qemu/images/data.img,... \
  -display none -serial file:boot-serial.log \
  -no-reboot &

# Wait for success marker in serial log (timeout: 120s)
timeout 120 grep -q "PLAYOS_BOOT_OK" boot-serial.log
```

`playos-init` writes `PLAYOS_BOOT_OK` to the serial console when:
- All virtual FSes are mounted
- Data partition is mounted
- Control IPC socket is ready
- Compositor readiness signal received

**Checks:**
- Boot completes within 30 seconds
- `playos-init` is PID 1 (verified via `/proc/1/comm` in serial log)
- No kernel panic or OOM killer invocation
- All mounts successful

---

## Layer 4 — Compositor + Shell Smoke Test

Runs the compositor in QEMU with a headless backend and verifies the Wayland session and shell start correctly.

```bash
# In the booted QEMU image (via serial or QEMU monitor):
# Verify Wayland socket exists
ls -la /run/playos/playos-0

# Verify compositor state via IPC
playos-ctl query-status
# Expected: compositor_state=SHELL_FOREGROUND

# Verify shell is alive
ps | grep playos-shell
```

**Checks:**
- `/run/playos/playos-0` socket exists
- `QueryStatus` returns `compositor_state=SHELL_FOREGROUND`
- `playos-shell` process is running
- No segfaults in compositor or shell logs

---

## Layer 5 — Game Lifecycle Integration Test

Runs the complete launch-background-resume-exit lifecycle with a stub game.

```bash
# Stub game binary: exits with code 0 after receiving TERMINATE lifecycle event
# Installed at /data/games/com.playos.ci-stub/

playos-ctl launch com.playos.ci-stub
sleep 2  # wait for GAME_FOREGROUND state

playos-ctl query-status
# Expected: compositor_state=GAME_FOREGROUND, game_id=com.playos.ci-stub

# Simulate System button (compositor-controlled in real hardware; inject via IPC in test)
playos-ctl simulate-system-button
sleep 0.5

playos-ctl query-status
# Expected: compositor_state=PLAYOS_UI_FOREGROUND_WITH_GAME_BACKGROUND

playos-ctl send-resume
sleep 0.5
playos-ctl query-status
# Expected: compositor_state=GAME_FOREGROUND

playos-ctl terminate-game com.playos.ci-stub
sleep 1
playos-ctl query-status
# Expected: compositor_state=SHELL_FOREGROUND, game_pid=null
```

**Crash recovery test:**
```bash
playos-ctl launch com.playos.ci-stub
sleep 2
kill -9 $(playos-ctl get-game-pid)
sleep 1
playos-ctl query-status
# Expected: compositor_state=SHELL_FOREGROUND (crash recovery in ≤500ms)
```

---

## Layer 6 — Physical ROG Ally Smoke Test

Run after every release candidate build. Document results in a test report.

### Automated smoke (dev images)
On a dev image the `playos-dev` suite runner covers the non-interactive checks
below. The same suite runs nightly from `playos-refdistro`'s
`.github/workflows/device-test.yml` on a self-hosted runner labelled
`playos-ally`; `device-bench.yml` shares the same runner and
`playos-device-ally` concurrency group for the benchmark suites:

```sh
cd playos-tools/tools/playos-dev
python3 playos_dev.py targets --refresh          # stable ids, labels, caps
python3 playos_dev.py --host <ally> test --suite smoke
```

A suite holds a per-device `flock` for its whole run, so a second run against the
same device fails with `device_busy` (or waits with `--wait-lock`). CI uploads
only the JSON report and screenshots; `scripts/scan-artifacts.sh` rejects token
files and PEM private keys before upload. Input-timing, audio and visual checks
still need a human.

### Boot tests
- [ ] Cold boot from power-off to shell: ≤ 5 seconds
- [ ] Repeated boot (×5): consistent boot time, no regressions
- [ ] Boot after unclean shutdown (simulated): filesystem check passes

### Display tests
- [ ] Shell renders at native resolution and refresh rate (1920×1080 @ 120Hz)
- [ ] No tearing or flickering visible during shell navigation
- [ ] Hardware-accelerated rendering confirmed (Mesa driver string in log)

### Controller input tests
- [ ] All D-pad directions navigate the shell grid
- [ ] A button selects; B button goes back
- [ ] Both analog sticks report correct axis values in `sample-input`
- [ ] Both triggers report correct values
- [ ] System button (ROG button / Armory Crate button) triggers overlay — not delivered to shell
- [ ] `evtest` on Ally controller shows expected event codes

### Game lifecycle tests
- [ ] `sample-triangle` launches and renders a colored triangle
- [ ] System button shows overlay above game; game is paused or background-throttled
- [ ] Resume returns to running game (no restart)
- [ ] Quit from overlay returns to shell
- [ ] `kill -9` on game PID: display returns to shell in ≤ 500ms
- [ ] Second launch attempt while game runs: rejected with error

### Audio tests
- [ ] `sample-audio` plays sine tone through speakers
- [ ] Plugging in headphones routes audio correctly
- [ ] Volume slider in overlay changes audible volume
- [ ] Game audio stops when overlay appears; resumes when dismissed

### Storage tests
- [ ] File written to save path survives reboot
- [ ] Game list updates when new game directory is added
- [ ] Cache clear via factory reset removes cache; system remains bootable
- [ ] Removable microSD card mounts read-only at `/run/media/sdcard` (`QueryStatus.removable` = `mounted`, label/fs/sizes); `EjectRemovable` unmounts and latches, removal/reinsert remounts (Sprint 140)
- [ ] `qemu-boot-check.sh --sdcard <fat32.img>` asserts `[storage] removable state=mounted` with an emulated `sdhci-pci` + `sd-card` device

### Power tests
- [ ] Battery percentage shown and updates
- [ ] CPU and GPU temperatures shown in overlay
- [ ] Running CPU stress: thermal state changes to WARM; composite confirms in log
- [ ] Shutdown from overlay: clean poweroff

---

## Layer 7 — Long-Running Stability Test

Run on release candidates and nightly builds.

| Test | Duration | Pass criterion |
|---|---|---|
| Continuous shell idle | 4 hours | No crash, memory growth < 10 MB |
| Rapid launch/exit cycles | 100 iterations | All succeed; no compositor restart |
| System button cycles | 200 iterations | All transitions correct; no input loss |
| A/B update apply + rollback | Full cycle | New slot boots; rollback recovers correctly |
| Sustained GPU load (`sample-triangle`) | 30 minutes | No GPU hang, no thermal shutdown, stable FPS |

---

## Test Utilities

### `playos-ctl` — IPC test client

A development-only CLI tool (in `playos-tools`) that wraps the control IPC:

```
playos-ctl launch <game-id>
playos-ctl terminate <game-id> [--force]
playos-ctl query-status
playos-ctl get-game-pid
playos-ctl simulate-system-button    # inject system action via compositor debug socket
playos-ctl send-resume
playos-ctl shutdown
playos-ctl reboot
```

Not present in production builds.

> **Status 2026-12-28:** `playos-ctl` is still not implemented; on-device lifecycle
> testing uses `playos-dev` (`dev_games`/`games` actions) on dev images and remains
> device-only. Tracked as gap P7 below.

### Useful third-party tools (development image)

> **Status 2026-09-12:** none of these are present in the current dev image —
> the tools set was never wired into the `ally` defconfig. Verifying GPU/input
> paths on device currently means reading `/data/log/*` and `/sys`. Gap P6.

| Tool | Purpose |
|---|---|
| `evtest` | Verify input device events |
| `modetest` | Verify DRM connectors and modes |
| `weston-info` | Inspect Wayland compositor |
| `aplay -l` | List ALSA devices |
| `speaker-test -t sine` | Test audio output |
| `stress-ng` | CPU/GPU stress for thermal testing |
| `perf stat` | CPU performance metrics |
| `apitrace` | Trace OpenGL calls (debugging) |
| `piglit` | OpenGL conformance tests |

---

## Performance baseline and known gaps (S14-T7)

Measured on the ROG Ally on 2026-09-12. Full report:
`playos-refdistro/docs/perf-baseline-report-2026-09-12.md`; raw collector output
in `playos-refdistro/docs/evidence/perf-baseline-2026-09-12.md`. Latencies come
from `init.log`, whose line prefix is **system uptime in seconds**.

| Target | Measured | Verdict |
|---|---|---|
| Cold boot → shell < 5 s | 7.16 s (`/init` first log at 4.57 s, `ShellReady` 7.16 s) | miss, 1.43× — **P1** |
| Shell → game first frame < 3 s | 1.00 s to `GameSurfaceReady`, 2.01 s to `GAME_FOREGROUND` | pass |
| System button → overlay < 100 ms | 4–5 ms shell→init→compositor, plus ≤1 overlay frame | pass |
| Game exit → shell < 500 ms | 28 ms | pass |
| `sample-triangle` 60 FPS at native resolution | not measurable — no FPS counter, no `sample-triangle` in the image; the shell renders 55.5 fps | unverified — **P2** |
| Direct scanout confirmed in the compositor log | no log evidence at the default wlroots log level | unverified — **P3** |
| Idle shell CPU < 2 % | shell 6 %, compositor 4 %, overlay 0 % of one core | miss if per-core — **P4** |

**Gaps, in priority order.**

- **P1 — boot time.** ~4.6 s elapses before `playos-init` logs anything
  (firmware + kernel + initramfs), then 2.6 s for init → udev → compositor →
  shell. Attack the pre-init time first (defer module loading, trim udev
  coldplug, silence the console), then the compositor/shell handshake.
- **P2 — in-game frame rate is not instrumented.** Add a lightweight FPS
  counter to the supervised game path (or ship `sample-triangle`) so the 60 FPS
  target can be measured on demand.
- **P3 — direct scanout is not observable.** Add a compositor-side counter or
  log line when a game surface is scanned out directly.
- **P4 — the shell renders continuously at 55 fps with a static UI** (6 % of a
  core). Make rendering damage-driven (skip `BeginDrawing`/`EndDrawing` when
  nothing changed and no animation is running) and define whether the < 2 %
  target is per-core or system-wide.
- **P5 — identity:** `uname -n` reports `(none)` despite `/etc/hostname`, and
  the image carries no PlayOS version marker (`/etc/os-release` is stock
  Buildroot), so build identity has to come from binary hashes.
- **P6 — dev-image tools missing** (`evtest`, `modetest`, `weston-info`,
  `speaker-test`, `stress-ng`, `perf`, `apitrace`, `piglit`).
- **P7 — `playos-ctl` is specified but not implemented**, so on-device
  lifecycle testing needs a human at the device. Implementing it (launch /
  terminate / query-status / simulate-system-button) would let T5 and T7 run
  unattended.
