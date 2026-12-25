# ADR-0024 — SDL3 as a First-Class Framework (Runtime + SDK) and Third-Party SDL Ports

**Status:** Accepted (2026-12-25) — S104 runtime and S105 SDK framework/Meson support landed; S106 completes the bridge.
**Related:** [ADR-0020](ADR-0020-renderer-agnostic-sdk.md) (renderer-agnostic SDK), [ADR-0003](ADR-0003-libc-choice.md) (musl), [ADR-0007](ADR-0007-audio-stack.md) (ALSA), [ADR-0013](ADR-0013-input-delivery.md) (input delivery), [game-window-contract.md](../game-window-contract.md), Sprints [57](../sprints/Sprint-57.md), [59](../sprints/Sprint-59.md), [104](../sprints/Sprint-104.md)–[108](../sprints/Sprint-108.md).

## Context

ADR-0020 made the SDK layered: Platform Core (toolchain, `libplayos`, Wayland/EGL/GLES/GL/Vulkan/ALSA) and
optional frameworks under `sdk/frameworks/`. Raylib is the only framework so far; the porting guide in
`playos-tools/docs/graphics.md` lists SDL as an unported engine family that needs a libplayos
lifecycle/input bridge and a musl cross-build.

Third-party free games we can realistically port are overwhelmingly SDL-based:

- Taisei Project (C11, SDL3 3.4.x, OpenGL 3.3 / GLES 3.0 / SDL-GPU, MIT code + free assets) — first target;
- SRB2, SuperTuxKart, Sauerbraten, Red Eclipse, OpenSpades, many emulators (SDL2).

Today the image has none of SDL3, FreeType, libpng, libwebp, zstd, opus/opusfile or libunibreak, and
`playos-refdistro/scripts/export-sdk.sh` exports only Core (raylib is the sole framework). A port done with
static per-game copies works for one game but duplicates libraries in `/data`, cannot receive CVE fixes through
A/B rootfs updates, bypasses `versions.lock` reproducibility, and repeats the same policy glue
(input/lifecycle/fullscreen/storage) in every game.

The pinned Buildroot (`b13b064`, 2027.02-git) already carries `sdl3` 3.4.20 and the runtime dependencies, but its
recipe is desktop-flavored: `SDL_OPENGL` is gated on `XORG7`/GLX, `SDL_VULKAN=OFF`, the virtual-joystick option
is never set (Buildroot passes the unrecognised `SDL_JOYSTICK_VIRTUAL=OFF`; SDL3's option is
`SDL_VIRTUAL_JOYSTICK` and its CMake dependency on `SDL_HIDAPI` forces it off when `SDL_HIDAPI=OFF`),
`SDL_LIBUDEV=ON` whenever udev is present (the game sandbox cannot read `/run/udev`), and there is no explicit
ALSA dependency. Only Ally dev/prod currently ship
desktop GL (GLVND + Mesa GLX + X11 client libraries, no Xorg server); the other x86_64 targets are Mesa
EGL+GLES-only.

## Decision

1. **SDL3 becomes the second optional SDK framework and a shared system library in the image**, next to raylib
   and consistent with ADR-0020: one copy in the read-only rootfs, updated by A/B OS updates, linked dynamically
   by games. The shared runtime stack it needs is shipped the same way: FreeType, libpng, libwebp, zstd,
   opus/opusfile, libunibreak.
2. **PlayOS SDL3 configuration (Phase 1):** SDL3 3.4.20 with Wayland video, EGL-backed desktop GL and GLES,
   ALSA audio, virtual joystick enabled (the HIDAPI subsystem stays on only because `SDL_VIRTUAL_JOYSTICK`
   depends on it; HIDAPI joystick drivers and libusb are off); SDL's X11/GLX video drivers, KMSDRM, PulseAudio,
   PipeWire, JACK, sndio, OSS, DBus, libdecor and libudev disabled; Vulkan/SDL-GPU disabled initially
   (`gl33`/`gles30` paths are sufficient; revisit with a later sprint if needed). Desktop GL parity is extended
   to QEMU/emulator/Intel with the Ally pattern (GLVND + Mesa GLX + `XORG7`; X11 client libraries only, never an
   Xorg server or Xwayland). The Buildroot integration is a distinct `br2-external` `playos-sdl3` package
   reusing the pinned SDL3 source; the upstream Buildroot pin is not modified and no SDL source patches are
   added.
3. **The SDK exports `sdk/frameworks/sdl3/`**: SDL3 headers/libraries, the dependency closure's headers/libraries
   and SDK-relative `pkg-config` files (including header-only `cglm`), never visible to non-SDL projects. Core
   pkg-config and the raylib framework are unchanged. The SDK gains first-class **Meson cross-build support**
   (cross file + injected build path) alongside the existing CMake flow.
4. **A reusable `playos_sdl` bridge is framework glue, not public ABI.** It feeds `libplayos` controller state
   into an SDL virtual gamepad (reserved SYSTEM/QUICK_MENU/POWER buttons never delivered; no raw evdev/udev),
   converts `PLAYOS_LIFECYCLE_FD`/SIGTERM into app-visible events (TERMINATE clean exit; BACKGROUND/SUSPEND
   pause/mute; FOREGROUND/RESUME), sets Wayland/fullscreen/app-id/ALSA-only defaults and per-profile XDG/storage
   env before `SDL_Init`. It is optional; games may implement the contract directly. `libplayos` and
   `PLAYOS_API_VERSION` do not change.
5. **SDL2 is not added in this phase.** It can be promoted later if an SDL2-only port is chosen.
6. **A third-party SDL port ships as a `/data/games/<id>` bundle built with the SDK**, not as image content.
   Port recipes keep pinned upstream source metadata, patches, wrapper and manifest; no upstream source or
   generated assets are vendored in PlayOS repositories, and no Buildroot/defconfig/`versions.lock` change is
   needed for the port itself.
7. **The security model is unchanged.** Games stay uid/gid 1001 under Landlock + seccomp; no trusted protocols,
   no DRM primary node, no `/run/udev`, no new `/proc` rule. The bridge and game patches work within the existing
   allowlist.
8. **Implementation is sequenced as Lane O:** Phase 1 = S104 (Buildroot/image runtime) → S105 (SDK framework +
   Meson cross build) → S106 (`playos_sdl` bridge + sandboxed end-to-end validation); Phase 2 = S107 (Taisei SDK
   build + game bundle) → S108 (Taisei PlayOS integration, verification and SDL porting playbook).

## Rationale

- **Reuse and updates:** one shared copy instead of per-game static duplicates, fixed by A/B updates, pinned and
  auditable with the rest of the image.
- **Consistent with the SDK's design:** `frameworks/sdl3` mirrors `frameworks/raylib`; the runtime stays small
  and renderer/engine-agnostic, and the porting guide gets a real worked example.
- **Removes repeated policy glue:** the SDL→libplayos input/lifecycle bridge is the expensive, error-prone part
  of every SDL port; doing it once as an optional helper makes the next ports cheaper.
- **Bounded cost:** SDL3 + the dependency closure adds a few MB to the 72–78 MB squashfs; Buildroot already
  ships all of them; the rootfs stays under the size budget recorded in S104.
- **Clean licensing/content boundary:** Taisei (MIT code, CC-BY/CC0 assets) is self-contained; Twin Snakes-style
  recompilations and commercial-data ports remain user-built and out of scope.

## Consequences

- Rootfs grows on all five x86_64 targets by SDL3 + the listed libraries (S104 records the delta and asserts
  no X11/GLX/udev/PulseAudio/PipeWire/libdecor dependencies).
- New SDK host prerequisites for Meson projects: Meson ≥ 1.10 (host package may be older), a matching
  `wayland-scanner`, and per-game Python/build tools (e.g. Taisei's asset packer); documented, not bundled.
- Buildroot maintenance: the SDL3 recipe delta must be rechecked on Buildroot bumps; `sdl3` remains upstream
  versioned.
- Games still need per-port patches for menus/rebinding/fullscreen and storage envs; the bridge reduces, not
  eliminates, that work.
- SDL2 and the SDL-GPU/Vulkan path remain future options; the Phase 1 decisions (no Vulkan, no SDL2) are
  revisited only when a game demands them.
