# The Desktop Shim — design (Sprint 15, T5/T6)

Status: design, agreed 2026-09-22. Implementation: S15-T5 (the shim), S15-T6 (the
profile). Related: `sprints/Sprint-15.md`, `playos-tools/docs/sdk.md`.

## The problem

A PlayOS game is a musl binary that talks to three things that only exist on the
device:

1. **`libplayos`** — the platform API (lifecycle, storage, power, system identity,
   audio, display policy, and a controller-state API).
2. **The PlayOS Raylib backend** — raylib built with `PLATFORM_PLAYOS`, a Wayland
   client that renders through the PlayOS compositor and gets its input from evdev.
3. **`playos-init`'s services** — the trusted control socket, `/data`, and the
   lifecycle events that tell a game when it is foreground, backgrounded or about to
   be suspended.

None of that exists on a developer's laptop. The goal of these tasks is that the
*same game source* builds and runs there, so a developer can iterate without
flashing hardware — and can see a window rather than reading logs.

## The two-ABI constraint

The device ABI is musl (`x86_64-buildroot-linux-musl`); a glibc binary cannot run on
the device, and the musl libraries cannot link into a glibc desktop process. So the
profiles are **separate builds of the same source**, not one binary run twice:

| Profile | Toolchain | Raylib | `libplayos` |
|---|---|---|---|
| `device` | musl (from the SDK) | `PLATFORM_PLAYOS` (from the SDK) | musl, `PLAYOS_BACKEND=evdev` |
| `desktop` | the host's `gcc` | **upstream raylib, default backend** | host build, `PLAYOS_BACKEND=stub` |
| `emulator` | musl (from the SDK) | `PLATFORM_PLAYOS` | musl, `PLAYOS_BACKEND=evdev`, run under QEMU |
| `session` (Sprint 135) | the host's `gcc` | `PLATFORM_PLAYOS` (host build, ES3/GL43) | host build, `PLAYOS_BACKEND=evdev`, runs inside the nested real compositor/shell/overlay |

The desktop profile uses **raylib's own desktop backend** (X11/Wayland on Linux,
Win32/GLFW on Windows) rather than the PlayOS one, and its `libplayos` is the stub
shim described below. The `session` profile is the high-fidelity host path: it runs
the real PlayOS compositor, shell and overlay in a nested Wayland window with
host-built `libplayos` (evdev) and the PlayOS raylib backend; see
[`desktop-session.md`](desktop-session.md) and [ADR-0027](adr/ADR-0027-desktop-session-fidelity-path.md).

## What the shim is

`libplayos` built natively with `PLAYOS_BACKEND=stub`: the same public headers, the
same API, but every PlayOS-only dependency replaced by a host-appropriate
implementation. It is *not* a new API and not a mocking framework — the game must
not need to know which profile it is in.

### Per-module contract

| Module | On the device | In the shim |
|---|---|---|
| `lifecycle` | talks to `playos-init`; foreground/background/suspend are real transitions | **Safe no-ops.** `playos_lifecycle_poll()` returns "unchanged", `wait*` returns immediately, and a game that never checks keeps running. |
| `input` | evdev, via `backend_evdev.c` + the gamepad database | **Best effort from the host's evdev** (see below); when no device is readable, it reports "no controller" and the game falls back to raylib input. |
| `storage` | `/data/...` on the device | `$XDG_DATA_HOME/playos` (or `~/.local/share/playos`), created on first use, so saves and settings persist across runs. |
| `power` | brightness/profile through `playos-init` | No-ops that report the last value they were given. |
| `system` | real device identity, firmware version | A stable synthetic identity so code that keys on it behaves consistently between runs. |
| `logging` | to the device's log files | stderr, honouring the same level filter. |
| `audio` | ALSA mixer control | No master-volume control (the host owns it); the calls succeed and report the current value. |
| `display` | the compositor owns display policy | Reports the host window's size/refresh; `set_vsync` is a no-op. |

### Input design (the interesting one)

On the desktop, **raylib is the primary input path** — it already reads gamepads and
keyboards through its own backend and the game is already written against it. The
shim's controller API exists for code that uses `libplayos` directly, so it is
best-effort:

- **Linux:** read the host's evdev devices. `backend_evdev.c` already does exactly
  this for the device, including the gamepad database, so the shim reuses it rather
  than reimplementing it. A developer in the `input` group gets their real gamepad.
- **Keyboard as a controller:** **WASD → left stick** (what games actually read),
  **arrows → d-pad** (menus), **Z/X/C/V → South/East/West/North** (A/B/X/Y),
  **Q/E → L1/R1**, **Enter/Backspace → Start/Select**. A development affordance,
  documented as such — not a device feature.
- **Not Linux (Windows via the emulator or a native build):** report "no
  controller". The game uses raylib input, which works everywhere. No fake input is
  synthesised — a shim that invents button presses is worse than one that reports
  nothing.

`backend_stub.c` today is a 20-line seed that reports "no controller" and returns
`-1`; T5 grows it into the above.

## What the shim deliberately does not do

- **No trusted IPC.** The control socket does not exist off-device; lifecycle calls
  become no-ops rather than failures, so games do not need `#ifdef`s.
- **No compositor, no overlay, no A/B slots, no real `boot.json`** in the `desktop`
  profile (the `session` profile runs the real compositor/shell/overlay; the
  emulator and device profiles run the device binaries).
- **No device identity spoofing beyond a stable synthetic value.** Code that gates
  on "am I on a PlayOS device" should see something consistent, not a lie that
  changes between runs.
- **No performance or thermal fidelity.** A laptop does not have the Ally's
  power/thermal profile, and pretending otherwise would mislead.

## Verification plan

What each check can actually prove, and where:

| Check | Needs a display? | What it proves |
|---|---|---|
| `cmake -DPLAYOS_BACKEND=stub` builds natively | no | the shim compiles with the host toolchain (done: builds on the workstation) |
| a sample links against the shim and starts | no | the API is complete enough to link and reach `main` |
| lifecycle calls return promptly and do not block | no | the no-op contract — this is what would otherwise hang a desktop game |
| a window opens, keyboard and gamepad control the game | **yes** | the desktop profile end to end (T6) |

A headless CI host can therefore prove the first three; the window check is the one
that needs a machine with a display — and it is the check a developer performs on
their own laptop anyway.

## Layered SDK layout (Sprint 57)

The SDK is split into a Platform Core and optional frameworks. The desktop profile only
provides the host-native pieces behind that boundary:

- `sdk/desktop/install/{include,lib,pkgconfig}/` — the host `libplayos` stub shim built
  with `PLAYOS_BACKEND=stub` and, since Sprint 129, the desktop `playos.pc` so CMake and
  Meson desktop builds resolve `playos` through pkg-config (the only thing a desktop
  non-raylib project needs from the desktop directory).
- `sdk/include/`, `sdk/lib/`, `sdk/pkgconfig/` — Platform Core: musl toolchain,
  `libplayos`, and system graphics/audio headers, link inputs and pkg-config (Wayland,
  EGL, GLES, desktop GL/GLVND, Vulkan, ALSA). These are musl artifacts and are never
  exposed to desktop link commands.
- `sdk/frameworks/raylib/` — device raylib ES3 framework (`include/`, `lib/`,
  `pkgconfig/raylib-playos.pc`).
- `sdk/frameworks/raylib/desktop/{include,lib}/` — host-built raylib used by desktop
  builds that opt into the framework.
- `sdk/frameworks/sdl3/desktop/{include,lib,pkgconfig}/` — host-built SDL3 3.4.20
  framework plus the host static `playos_sdl` bridge and `sdl3.pc`/`playos-sdl.pc`
  (Sprint 129). `build-desktop.sh` builds Meson projects (`templates/sdl3-game`) against
  it with host pkg-config when present, falling back to a host `sdl3` + `playos-sdl`
  installation; `playos doctor` reports `sdl3_desktop`.

Desktop builds of raw graphics projects (e.g. the Sprint 56 `gl-wsi-demo`) link the host
system's EGL/GLES/GL/Vulkan/Wayland development libraries and the host shim, with no SDK
raylib/device SDL3 and no musl SDK libs. `build-desktop.sh` therefore requires only the desktop shim,
passes `RAYLIB_DIR` pointing at the desktop raylib framework when that framework exists
(non-raylib projects ignore the cache variable), and passes `WAYLAND_PROTOCOLS_DIR`
pointing at the SDK XML so protocol generation stays
self-contained. Host `wayland-scanner` (`libwayland-bin`) remains a documented
prerequisite, along with the host graphics development packages installed by
`playos-refdistro/scripts/setup-ubuntu.sh`.

Migration table and profile details: `playos-tools/docs/sdk.md`.


## Host support and SDK lockfile (Sprint 128)

Linux x86_64 is the primary SDK host; WSL2 Ubuntu x86_64 is the documented Windows workflow
(WSLg for desktop windows, LAN SSH to a dev Ally). Native Windows/macOS host builds are out of
scope and recorded in [ADR-0026](adr/ADR-0026-sdk-host-support-matrix.md); `playos doctor`
reports `host_platform`, and host-dependent actions fail with `unsupported_host` guidance.
Projects record their SDK/image/API identity in `playos.lock.json`; see
[`sdk-lockfile.md`](sdk-lockfile.md).

## Decisions

- **raylib for the desktop profile: the SDK builds it from the vendored source.**
  Decided 2026-09-22, and measured rather than assumed: the raylib already in the
  tree (`playos-shell/external/raylib`, the same source the device builds with
  `PLATFORM_PLAYOS`) configures and builds against the host's default desktop backend
  in **31 seconds** (`-DBUILD_EXAMPLES=OFF -DBUILD_SHARED_LIBS=ON`, no system raylib
  present or needed). So the SDK ships both raylib builds - the device one and the
  desktop one - from one source of truth, and a developer needs no raylib package at
  all. A system raylib would have been faster to start but unreproducible, and it
  would have quietly diverged from the version games run on.

## Open questions

- **Where the shim's storage root lives on Windows** when the emulator profile is
  used from WSL - inside WSL, or on the Windows side so saves move between the two?
- **Audio:** do we drive the host's mixer, or leave it entirely to the host? The
  current design leaves it to the host.
- **Where the shim's storage root lives on Windows** when the emulator profile is
  used from WSL — inside WSL, or on the Windows side so saves move between the two?
- **Audio:** do we drive the host's mixer, or leave it entirely to the host? The
  current design leaves it to the host.
