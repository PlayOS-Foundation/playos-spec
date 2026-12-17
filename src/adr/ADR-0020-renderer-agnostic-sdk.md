# ADR-0020 — Renderer-Agnostic SDK and Multi-API Graphics Stacks

**Status:** Accepted (2026-12-16)
**Related:** [ADR-0006](ADR-0006-ui-framework.md) (Raylib), [ADR-0007](ADR-0007-audio-stack.md) (ALSA), [ADR-0013](ADR-0013-input-delivery.md) (input delivery), [Sprint 15](../sprints/Sprint-15.md) (SDK), [Sprint 54](../sprints/Sprint-54.md) (GLSL 330 on GLES 3.0), Sprints [55](../sprints/Sprint-55.md)–[59](../sprints/Sprint-59.md).

## Context

PlayOS boots a controller-first shell and launches untrusted games as Wayland clients. The
public platform contract is `libplayos` (`PLAYOS_API_VERSION 1`): lifecycle, input, storage,
logging, audio mixer controls, power and read-only display info. `libplayos` owns **no**
windowing or rendering API.

Today the graphics stack and SDK are narrower than the hardware:

- The image enables Mesa `radeonsi` with `OPENGL_EGL` + `OPENGL_ES` and the AMD Vulkan driver
  (`BR2_PACKAGE_MESA3D_VULKAN_DRIVER_AMD`), but not desktop GL (`OPENGL_GLX`/GLVND/libGL) and
  not the Vulkan loader (`libvulkan.so.1`). `libvulkan_radeon.so` and an ICD JSON exist in the
  rootfs but no loader can use them.
- The ROG Ally's RDNA3 GPU and Mesa 26.1.6 support desktop OpenGL 4.6, OpenGL ES 3.2 and
  Vulkan 1.3; only GLES 3.0 is currently exposed to games.
- The vendored raylib is compiled once with `OPENGL_VERSION "ES 3.0"` and its custom
  `rcore_playos.c` backend is the only worked PlayOS windowing/EGL path. Games that want
  another engine or Vulkan have no documented contract to follow.
- The SDK couples the platform API to raylib: `sdk/pkgconfig/playos.pc` has
  `Requires.private: raylib-playos`, `export-sdk.sh` copies raylib headers/libraries into the
  SDK core, and desktop/emulator scripts assume raylib. This contradicts `playos-tools/AGENTS.md`
  ("tooling must not assume Raylib or any single engine").
- Raylib selects its GL API at compile time (`rlgl.h`, `GRAPHICS_API_OPENGL_*`), so a single
  `libraylib.so.600` cannot serve both GLES and desktop GL.

## Decision

1. **Ship three client graphics APIs concurrently.** PlayOS images expose OpenGL ES 3.2
   (baseline, also used by the shell and default raylib), desktop OpenGL 4.6 through
   EGL/GLVND (`libGL`), and Vulkan 1.3 (Khronos loader + RADV). The ROG Ally is the
   authoritative target; Intel gains desktop GL parity where the defconfig supports it and
   ANV may remain deferred; QEMU/emulator targets are best-effort and do not gate the sprint.
2. **`libplayos` remains the only mandatory platform ABI.** It stays renderer-agnostic: no
   window, GL/Vulkan context or swapchain API is added to it. A normative
   `src/game-window-contract.md` specifies how any game window must integrate (fullscreen
   xdg_toplevel, lifecycle fd, first-frame, foreground/background, input via `libplayos`,
   ALSA audio, exit/crash rules).
3. **The SDK is layered.** Platform Core contains the musl toolchain, `libplayos`, the system
   graphics headers/libraries/pkg-config (Wayland, EGL, GLES, desktop GL, Vulkan, ALSA), CMake
   profiles and Wayland protocol bindings. Optional Frameworks live under
   `sdk/frameworks/<name>/`; raylib is the first framework there. `playos.pc` must not require
   raylib.
4. **Raylib stays supported but optional.** `libraylib.so.600` remains the default GLES 3.0
   framework with unchanged ABI. A second build of the same source,
   `libraylib-gl43.so.600`, targets a desktop OpenGL 4.3 core context and is selected through
   its own pkg-config file. Raylib's own ceiling is GL 4.3 core; GL 4.6 is a driver API for
   engines that use it directly. Sprint 54's GLSL 330 translation remains ES3-variant only.
5. **Games own their renderer and present through generic Wayland.** The compositor keeps its
   GLES2 wlroots renderer, accepts any Wayland/DMA-BUF client buffer, and exposes no new
   trusted protocol to games. Games present a fullscreen `xdg_toplevel` on
   `WAYLAND_DISPLAY=playos-0`; input, lifecycle, storage and logging stay on `libplayos`.
6. **The security model is unchanged.** Games remain uid/gid 1001 under Landlock + seccomp,
   without the DRM primary node or trusted control sockets. The Landlock allowlist gains only
   the read-only system paths required for Vulkan ICD discovery and GLVND/desktop GL (for
   example `/usr/share/vulkan/icd.d`), each covered by a host test.
7. **Implementation is sequenced as Sprints 55–59.** No breaking change to `PLAYOS_API_VERSION`
   or the existing raylib ABI; `playos-spec/src/architecture.md` §10 is updated when each
   sprint lands.

## Rationale

- **Developer choice without a second OS.** A console SDK should define the platform, not the
  engine. Exposing Mesa's existing APIs lets ports of raylib, SDL/GLFW, Godot or custom
  Vulkan engines target PlayOS without forking the image or the compositor.
- **Stable platform ABI, independently versioned frameworks.** Freezing `libplayos` while
  letting frameworks ship variants keeps the platform contract small and auditable.
- **Hardware already has the capability.** The missing pieces are image packaging (Mesa
  desktop GL, Vulkan loader) and an SDK layout, not rendering performance or new drivers.
- **The existing backend stays useful.** Keeping raylib as a first-class optional framework
  avoids breaking the shell, samples, tooling and the 15+ reference games while new engines
  gain documented access.

## Consequences

- Rootfs grows by `libGL`/GLVND (and possibly X11 client libraries if Buildroot's Mesa
  requires GLX to enable desktop GL; no X server is shipped) plus the Vulkan loader. The size
  delta is measured and recorded in Sprint 55.
- The SDK layout changes: raylib artifacts move under `sdk/frameworks/raylib/`; build scripts
  and the 15+ samples are updated. This is an SDK packaging change, not a `libplayos` or raylib
  ABI break.
- `playos-samples` gains non-raylib reference clients (GLES, desktop GL, Vulkan) and the
  package build in `playos-refdistro` must link them against the system graphics libraries.
- Test matrix grows: shell + default raylib remain ES3 regressions; each new API needs a
  sandboxed device check plus Landlock/seccomp coverage.
- `rcore_playos.c` and the raylib CMake wrapper gain a compile-time desktop-GL branch while
  the ES3 path stays byte-compatible.
- A future wlroots Vulkan renderer and Intel ANV remain independent follow-ups; neither is
  required for clients to use Vulkan or desktop GL.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Keep ES 3.0 only and rely on GLSL 330 translation (Sprint 54) | Solves shader headers only; excludes Vulkan and desktop-GL engines |
| Ship a separate X11 desktop mode or image for desktop GL | Contradicts the console OS model; an X server is unnecessary weight and attack surface |
| Force all engines through raylib with a Vulkan backend | Raylib has no Vulkan backend; building one is a new renderer project and still excludes other engines |
| Require engines to use Zink/Vulkan only | Needs engine support, gives up native GL/GLES compatibility, and does not remove the loader requirement |
| Add rendering/windowing to `libplayos` | Enlarges the frozen public ABI with display-server concerns and couples platform version to renderer features |
| Leave raylib in the SDK core and add optional libs beside it | `playos.pc` and the SDK layout would still imply raylib is mandatory; contradicts the engine-agnostic SDK rule |
