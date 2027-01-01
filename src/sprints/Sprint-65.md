# Sprint 65 — Opt-In Profiling Image and Deep Diagnostics

**Goal:** Provide root-cause profiling tools when metrics show a problem — an opt-in
profiling image with kernel perf events and `perf`/`strace`/`gdbserver`/`glmark2`/`fio`/
`iperf3`/`stress-ng`, fixed dev-only launch env presets, and a practical SSH cookbook — while
leaving the standard dev and production images untouched.

**Primary outcome:** a separate profiling dev image boots with `CONFIG_PERF_EVENTS=y` and the
profiling packages; `playos-dev env set --target shell --preset mesa-debug` applies fixed env
vars on the next spawn; `docs/profiling.md` gives verified SSH commands for perf/strace/gdb,
glmark2, fio, iperf3 and stress-ng with their limits; normal dev and production images remain
unchanged and production lint still rejects all profiling binaries.

**Status:** 🟡 Specified (2026-12-18) — implementation not started. Realigned 2027-01-01 after the platform/agent-native track landed (kernel now 7.4; S62–S64 metrics/devd/CI and S137 agent-native SDK are done; profiler packages still absent).

**Sequencing:** Depends on [Sprint 62](Sprint-62.md) (✅ done 2026-12-18; PERF metrics
format) and [Sprint 63](Sprint-63.md) (✅ done 2026-12-18; devd report/sensor helpers,
CLI/MCP patterns). Independent of [Sprint 64](Sprint-64.md) (✅ done 2026-12-23) and
[Sprint 131](Sprint-131.md) (optional crash reporting, local-only host tooling). Touches
`playos-refdistro` (defconfig, kernel fragment, packages, production lint, devd),
`playos-init` (dev-gated env presets), `playos-tools` (CLI/MCP + `docs/profiling.md`),
`playos-spec`, `playos-memorymap`.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [dev-companion-protocol.md](../dev-companion-protocol.md),
[security-model.md](../security-model.md), this sprint, the five defconfigs and kernel
configs/post-build in `playos-refdistro/br2-external/`, `playos-init/src/supervisor.c`
spawn env, `playos-devd/main.c` capability/config ops, and memory-map recipes 03/04/13.

### State of the world (re-verified 2027-01-01)

- **Kernel configs:** `board/ally/linux.config` (370 lines, Linux 7.4; shared by Ally dev and
  production) and `board/qemu-x86_64/linux.config` (157 lines, Linux 7.4; QEMU and emulator
  only — not Ally) set no
  `CONFIG_PERF_EVENTS`/`FTRACE`/`DEBUG_FS`/`PROFILING`/`DEBUG_INFO`/`KALLSYMS` (they do have
  `CONFIG_PROC_FS=y` and `CONFIG_INPUT_UINPUT=y`). Intel dev uses
  `board/intel/linux-fragment.cfg` (61 lines) via `BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES`;
  Buildroot supports fragments with custom configs. (`board/qemu-installer/linux.config` is
  still Linux 6.12 LTS, installer-only, out of scope.)
- **Defconfigs (five, all in `br2-external/configs/`):** dev =
  `playos_ally_defconfig`, `playos_qemu_x86_64_defconfig`, `playos_intel_pc_defconfig`;
  production = `playos_ally_production_defconfig`; minimal =
  `playos_emulator_defconfig`. Root `AGENTS.md` already says "five defconfigs" — update docs
  if a new defconfig is added.
- **Buildroot packages available in the pinned tree:** `BR2_PACKAGE_LINUX_TOOLS_PERF`
  (dynamic toolchain + threads; kernel must have `PERF_EVENTS`), `strace`, `gdb` +
  `BR2_PACKAGE_GDB_SERVER`, `glmark2` (C++14; Wayland/DRM flavors; libstdc++ already
  enabled), `fio`, `iperf3`, `stress-ng`, `apitrace`, `hyperfine`, `vulkan-tools`. Not
  packaged: MangoHud, vkmark, GHUL, AMD sysfs tools.
- **Production lint:** `board/ally/post-build.sh` checks absence of `playos-devd`, devd
  marker/token and scans `/usr/bin`/`/usr/sbin` for known debug binaries. It already lists
  `gdbserver` (and `strace`/`ltrace`/`dropbear`/`sshd`/`tcpdump`/`playos-devd`); it does
  **not** yet list `perf`, full `gdb`, `glmark2`, `fio`, `iperf3`, `stress-ng`.
- **Devd:** single-threaded typed ops, fixed argv (`playos-devd/main.c`, 6593 lines; op
  dispatch around line 5968, capability/doctor items around 1747); audit `/data/log/devd.log`.
  No generic exec and no `env` op today. Dev images already have root SSH/dropbear and
  busybox, so tools are usable directly over SSH; devd only needs the tiny env-preset op.
- **Sandbox:** games' seccomp denies `perf_event_open` (`seccomp_filter.c:116`); external
  root tracing via ptrace/perf works if kernel allows. Landlock allows `/usr/lib`, `/sys`,
  `/usr/share/{alsa,vulkan/icd.d,glvnd}`, `/etc`, DRM render nodes; no new paths needed.
- **Mesa:** `mesa3d.mk` (Mesa 26.3.2) sets `-Dgallium-extra-hud=true` whenever
  `BR2_PACKAGE_MESA3D_GALLIUM_DRIVER` is set (radeonsi Ally, softpipe QEMU/emulator), so
  `GALLIUM_HUD` is likely built in — verify on device; needs env injection; may not work on
  all GLES/Vulkan paths. No X11/Xwayland.
- **Audio:** ADR-0007 direct ALSA, single exclusive PCM; no PipeWire/JACK. `/proc/asound`
  counters are the supported audio health source.
- **Image size:** dev Ally rootfs was ~65 MB in S55 (historical, unverified against today's
  tree); kernel changes need USB/image boot update (network updates carry rootfs only). Keep
  profiling packages out of standard images.
- **No host tests for overlay;** refdistro host tests exist for devd helpers and some scripts;
  target packages are validated by building the target tree and QEMU/Ally checks.

### Gotchas that will cost hours

- **Do not touch standard dev or production images.** Kernel fragment and packages belong
  only to the opt-in profiling image/defconfig (or make target). Verify production and standard
  dev `.config`/rootfs are byte-identical in terms of these changes; record the diff.
- **Kernel config change needs a full kernel build** and a USB/boot path update for a new
  kernel. Build the profiling image fully, verify its `output/.../build/linux-*/.config`
  contains `CONFIG_PERF_EVENTS=y`, and record `/proc/sys/kernel/perf_event_paranoid` on device.
- **Buildroot perf requires dynamic libs/threads and matching kernel config;** build and
  verify the exact installed binary path before adding `post-build.sh` checks. Host libelf /
  perf build deps may be needed (check Buildroot menuconfig/log).
- **No typed wrapper ops for profiling tools.** Dev images already have root SSH/busybox;
  document commands in `docs/profiling.md` instead of adding `trace`/`gpu_bench`/`stress`
  devd ops. Do not create a generic exec endpoint or accept arbitrary argv/paths.
- **Games cannot call `perf_event_open`**; trace from root over SSH or via existing tools.
  Do not weaken seccomp/Landlock. `strace` needs ptrace (Yama/ptrace_scope) — verify, do not
  change kernel security policy silently.
- **Launch presets are dev-only, fixed values.** Init reads `/data/devd/launch-presets.json`
  only when `/etc/playos/devd.enable` exists; preset→env pairs are hard-coded (no client
  env keys, no `LD_PRELOAD`/`PATH`). Validate the file defensively; missing/malformed file
  means no extra env. Changing a preset needs a service restart or next game launch.
- **`GALLIUM_HUD` may be partial under GLES/Vulkan.** Verify on Ally; document support and
  limitations; do not claim it works everywhere.
- **glmark2 needs a Wayland (or DRM) surface.** No X11; invoke with `XDG_RUNTIME_DIR=/run/playos
  WAYLAND_DISPLAY=playos-0` over SSH (verify it doesn't permanently break foreground; stop
  it and confirm shell). If the compositor rejects an unspawned client, document the limit.
- **fio writes to `/data`** (the SSD): use a file under `/data/devd/tmp`, `direct=1`, small
  size/duration, delete after; never a block device. `iperf3` needs a host server; `stress-ng`
  can overheat the handheld — keep short and watch thermal/power.
- **Production lint:** add `perf`, `gdb`/`gdbserver`, `glmark2`, `fio`, `iperf3`, `stress-ng`
  to the absent list/blacklist at their verified paths and prove it fails if injected. Even
  with opt-in images, the gate is the safety net.
- **Ally may be offline / new kernel needs USB.** Validate the profiling image in QEMU +
  build-tree inspection; park Ally checks explicitly if unavailable rather than faking them.
- **Docs/metadata:** update root `AGENTS.md`/refdistro docs if the defconfig count/list
  changes; memory-map recipe fields stay six; `08-gotchas.md` under the token cap.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 65 — Opt-In Profiling Image and Deep Diagnostics.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-65.md,
dev-companion-protocol.md, security-model.md, all defconfigs/kernel configs/post-build.sh,
supervisor.c game/shell spawn env, and playos-devd ops/capabilities.

WORK ISOLATED: implement in playos-refdistro (profiling defconfig/target, dev kernel fragment,
profiling packages, production lint, devd `env` op + audit/helpers), playos-init
(dev-marker-gated preset parser/env application), playos-tools (CLI/MCP `env`, docs/profiling.md,
tests), playos-spec (protocol/sprint/Result), playos-memorymap (close-out). Close-out task
S65-T5 is coordinator-owned — do NOT do it.

DELIVERABLE: an opt-in profiling dev image (separate defconfig/make target) with
CONFIG_PERF_EVENTS and perf/strace/gdb/gdbserver/glmark2/fio/iperf3/stress-ng; standard dev
and production images unchanged; production lint rejects all new binaries; fixed dev-only
launch presets via `/data/devd/launch-presets.json` + devd `env` + CLI/MCP + init application;
docs/profiling.md with verified SSH recipes and limits; host tests and QEMU/Ally evidence.

FIRST ACTIONS: git status in each repo; inspect Buildroot symbols and kernel configs; add
profiling defconfig/fragment/packages; build and inspect target tree; implement env presets;
update lint; write docs; run evidence.
```

---

## Decisions locked

1. **Opt-in image only.** Add a profiling dev build target/defconfig (e.g.
   `playos_ally_profiling_defconfig` + `make ally-profiling-build`, and optionally QEMU
   profiling) that starts from the dev config and adds a dev-only kernel fragment
   (`CONFIG_PERF_EVENTS=y` and required support symbols) and packages. Standard dev and
   production defconfigs/kernel configs are not changed. Update "five defconfigs" docs.
2. **Packages in the profiling image:** `perf` (`BR2_PACKAGE_LINUX_TOOLS_PERF`), `strace`,
   `gdb` + `gdbserver` (`BR2_PACKAGE_GDB`, `BR2_PACKAGE_GDB_SERVER`; full target debugger
   optional if size permits), `glmark2` (Wayland flavor), `fio`, `iperf3`, `stress-ng`.
   Record the image size delta.
3. **No new profiling devd ops.** Root SSH/busybox on dev images is the interface; document
   exact commands in `playos-tools/docs/profiling.md`. Devd adds only `env` (plus capability)
   for fixed launch presets.
4. **Launch presets:** devd op `env` `{action:"list"|"set"|"clear", target?:
   "shell"|"game"|"compositor"|"overlay"|"all", preset?}` manages
   `/data/devd/launch-presets.json` (0600 root, atomic). Init reads it only when
   `/etc/playos/devd.enable` exists and applies hard-coded pairs at shell/compositor/overlay/
   game spawn. Presets: `mesa-debug` → `MESA_DEBUG=1`, `MESA_LOG_LEVEL=debug`;
   `gallium-hud` → `GALLIUM_HUD=fps,GPU-load`; `radv-debug` → `RADV_DEBUG=info`;
   `vk-loader-debug` → `VK_LOADER_DEBUG=error,warn`. No arbitrary keys/values, no `LD_PRELOAD`/
   `PATH`, no file paths. CLI `playos-dev env list|set|clear`; MCP `dev_env`.
5. **Production lint:** add `check_absent` + blacklist entries for every installed profiling
   binary (paths verified in target tree) in `board/ally/post-build.sh`; test the lint fails
   on injected fixtures. No Landlock/seccomp changes.
6. **Docs:** `playos-tools/docs/profiling.md` covers SSH invocation and limits for perf
   (`perf stat`, `perf record`), strace, gdb/gdbserver, glmark2 under Wayland, fio (file under
   `/data/devd/tmp`, `direct=1`, cleanup), iperf3 (host server), stress-ng (short + thermal
   watch), Mesa/VK/LD env presets, and the known limits (no game self perf_event_open, no X11,
   ALSA only, no coredumps, QEMU softpipe caveat, perf_event_paranoid/Yama).

---

## Design

### Profiling build

- New defconfig/target inherits dev image behavior (devd/SSH/uinput/GL stack) and adds the
  kernel fragment + packages above; `make help` documents the target.
- Kernel fragment applied via `BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES`; verify merged
  `.config` (`CONFIG_PERF_EVENTS=y`, `CONFIG_PROC_FS=y`; add `CONFIG_KALLSYMS=y`/debug
  symbols only if verified needed for perf output; no ftrace scope unless required).
- Production post-build extension:

```sh
check_absent "perf"      /usr/bin/perf
check_absent "strace"    /usr/bin/strace
check_absent "gdbserver" /usr/bin/gdbserver
check_absent "glmark2"   /usr/bin/glmark2
check_absent "fio"       /usr/bin/fio
check_absent "iperf3"    /usr/bin/iperf3
check_absent "stress-ng" /usr/bin/stress-ng
```

(paths verified before committing; add to basename blacklist too.)

### Launch preset flow

```
devd env set --target shell --preset mesa-debug
  → validates enum, atomically writes /data/devd/launch-presets.json
init spawn (marker present):
  → parse JSON defensively, map preset names to fixed env pairs, setenv before exec
  → missing/malformed file or absent marker = no extra env
```

### SSH recipes (documented, not wrapped)

```sh
ssh root@<ally> 'perf stat -p $(pidof playos-shell) -- sleep 5'
ssh root@<ally> 'perf record -p $(pidof playos-shell) -o /data/devd/traces/rec.data -- sleep 5'
ssh root@<ally> 'strace -c -p $(pidof playos-shell)'
ssh root@<ally> 'XDG_RUNTIME_DIR=/run/playos WAYLAND_DISPLAY=playos-0 glmark2 --fullscreen'
ssh root@<ally> 'fio --name=t --filename=/data/devd/tmp/fio.dat --direct=1 --size=32m --time_based --runtime=10 --rw=seqread --output-format=json'
ssh root@<ally> 'iperf3 -c <host> -t 10 -J'
ssh root@<ally> 'stress-ng --cpu 4 --timeout 10 --metrics-brief'
```

`playos-dev env` output lists presets; restarting the target service or relaunching the game
applies them.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | profiling defconfig/make target; dev kernel fragment; profiling packages; production lint entries + verification; devd `env` op/capability/audit + helper tests; QEMU/Ally build/inspect |
| `playos-init` | dev-marker-gated `/data/devd/launch-presets.json` parser + fixed preset env application at spawn; host-testable helper |
| `playos-tools` | CLI `env` + MCP `dev_env` + tests; `docs/profiling.md` |
| `playos-spec` | protocol `env` op/capability + security notes; sprint/Result/roadmap |
| `playos-memorymap` | recipes 13/17 update, root AGENTS defconfig note if docs changed, STATUS at close-out |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S65-T1 | Add opt-in profiling defconfig/make target, dev-only kernel fragment and profiling packages; verify `.config`, target tree and size delta | `playos-refdistro` | not started |
| S65-T2 | Extend production `post-build.sh` checks/blacklist for profiling binaries; prove lint failure on injected fixtures and green production build | `playos-refdistro` | not started |
| S65-T3 | Implement devd `env` op + capability/audit, dev-gated init preset application, CLI `env` + MCP `dev_env`, helper tests | `playos-refdistro`, `playos-init`, `playos-tools` | not started |
| S65-T4 | Write `docs/profiling.md` (SSH recipes + limits + preset docs); update protocol/security docs; validate QEMU profiling image and Ally evidence (or park) | `playos-tools`, `playos-spec` | not started |
| S65-T5 | Close-out: Result, pins, roadmap/SUMMARY, memory-map updates, parked checks | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

1. Standard Ally dev and production images are unchanged (kernel `.config`/package sets for
   the new entries identical to before); the opt-in profiling image builds with
   `CONFIG_PERF_EVENTS=y` and contains `perf`, `strace`, `gdb`/`gdbserver`, `glmark2`, `fio`,
   `iperf3`, `stress-ng` at verified paths; size delta recorded.
2. Production `post-build.sh` fails when any profiling binary is injected and passes on a
   clean production build; no Landlock/seccomp changes; existing security tests pass.
3. `playos-dev env set --target shell --preset mesa-debug` persists; after shell restart the
   process environment contains `MESA_DEBUG=1`/`MESA_LOG_LEVEL=debug`; clearing removes it;
   malformed/missing presets file is ignored; production never reads the file; unknown
   preset/target → `bad_request`.
4. On the profiling image (QEMU schema/build-inspect; Ally if reachable): kernel config/perf
   attachment verified (record `/proc/sys/kernel/perf_event_paranoid`), SSH recipes for
   perf/strace/gdb/glmark2/fio/iperf3/stress-ng are documented and at least smoke-tested;
   limits (games' seccomp, GALLIUM_HUD support, glmark2 Wayland behavior) recorded.
5. Host tests pass (devd env helper, init preset parser/apply, CLI/MCP schema); protocol doc
   updated (`env` op/capability); `docs/profiling.md` published; root/refdistro doc counts
   updated if a defconfig was added.
6. Spec Result filled; `SUMMARY.md`/roadmap updated; pins bumped; hardware checks that could
   not run are parked in `STATUS.md`.

---

## Test Strategy

- **Host (`ctest`/Python):** devd `env` validation and preset JSON handling; init preset
  parser/apply helper (malformed, unknown keys, missing marker); CLI/MCP schema tests; prod
  lint fixture test (inject each binary → script fails); build config assertions scripted
  (grep `.config`/target tree).
- **QEMU:** build/boot the profiling image (`qemu-boot-check`); verify target binaries and
  kernel `.config`; run short SSH smoke checks where feasible (softpipe/kludge caveats);
  verify standard dev/prod trees unchanged.
- **On device (ROG Ally):** `perf stat`/`perf record` on shell, `strace` attach, `gdbserver`
  smoke, `glmark2` under Wayland or documented limitation, short `fio`/`iperf3`/`stress-ng`
  runs with thermal awareness; env preset effect on shell/game. Record image build-info and
  parked checks.

---

## Risks

| Risk | Mitigation |
|---|---|
| Profiling changes leak into standard/prod images | Separate defconfig/target + lint gate + explicit build-tree diff checks in acceptance |
| Kernel rebuild/USB cycle required | Opt-in image only; document new-kernel boot requirement; QEMU verification |
| Tracers/sandbox boundary | Root SSH only on dev/profiling images, no new devd exec ops, no Landlock/seccomp weakening, bounded docs guidance |
| glmark2/compositor foreground conflict | SSH invocation + stop, verify shell returns; document limitation if compositor rejects client |
| fio/stress wear or thermal stress | File-based under `/data/devd/tmp`, `direct=1`, small size/short time, cleanup, thermal watch documented |
| Launch presets become an env injection hole | Fixed preset table, marker gate, root-owned file, defensive init parse, no LD_PRELOAD/PATH |
| Ally offline / USB unavailable | QEMU + target-tree evidence; park hardware checks explicitly |

---

## Result

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (build config diff, target file list, lint
  run, preset logs, Ally/QEMU evidence).
- What was parked and why (`playos-memorymap/STATUS.md` must carry it too).
- What this changed in the specs.
