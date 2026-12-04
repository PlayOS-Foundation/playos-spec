# ADR-0014 — Shell UI: Raylib Media Bar, LVGL Shell Withdrawn

**Status:** Accepted (2026-12-04)
**Supersedes:** the LVGL-shell direction added to [ADR-0006](ADR-0006-ui-framework.md) on 2026-09-26, and the “LVGL as the shell’s UI” follow-up in [ADR-0013](ADR-0013-input-delivery.md). ADR-0013’s input-delivery decisions are unchanged.
**Related:** [ADR-0006](ADR-0006-ui-framework.md) (Raylib), [ADR-0011](ADR-0011-recovery-ui.md) (recovery UI), Sprint 17 (OSK), Sprint 18 (LVGL port, superseded), Sprint 22 (LVGL spike), Sprints 28–29 (Media Bar)

## Context

Sprint 18 ported the shell’s six screens to an LVGL widget layer rendering through a raylib-managed texture (Path 1). Tasks T1–T10 landed and were exercised in QEMU, with per-screen on-device checks still parked.

The product direction has changed. The shell should keep the existing raylib rendering path and adopt a **cross-media-bar** interaction model — a horizontal category rail with a vertical item column, smooth focus transitions and an animated wave background — inspired by the XrossMediaBar (XMB) used on Sony consoles.

The maintainer pointed at [OpenXMB](https://github.com/phenom64/OpenXMB) as a reference. It was inspected and is **not reusable** here:

- C++23 modules, Vulkan through AuroreEngine, and SDL2 — no raylib and no C API;
- **GPLv3**, with portions derived from XMBShell;
- bundled Sony-style iconography and language.

Copying its code would relicense the MIT shell under GPLv3; copying its assets or naming would raise trademark/trade-dress issues. It is therefore a behavioural and visual reference only.

## Decision

1. **Raylib is the sole shell renderer.** The shell keeps `rcore_playos.c`, the Wayland/EGL/GLES2 lifecycle, vsync, the game ABI and the trusted control plane untouched.
2. **The shell adopts an original cross-media-bar UI.** Layout, focus model and transitions follow the genre; the implementation, palette and product naming are PlayOS’s own. Third-party icons and fonts are allowed only when permissively licensed and shipped with their notices; the category icons use Lucide (ISC). No OpenXMB code or assets are imported, and “XMB” is not used as a product name.
3. **LVGL is removed from the shell.** This includes `shell_lvgl.c/.h`, `lv_screen_*.c`, the theme module, the `PLAYOS_SHELL_EXPERIMENTAL_LVGL` build option, the `/data/config/lvgl-shell` marker gate, and the vendored `external/lvgl` tree.
4. **`playos-lvgl` remains in the OS.** The trusted overlay’s system OSK is an LVGL client (Sprint 17) and is out of scope; only the shell’s LVGL dependency is removed.
5. **Sprint 18 is superseded by Sprints 28–29.** Its completed LVGL tasks remain in history; T11 (“retire the raylib path”) and T12 are cancelled because the raylib path is now the destination.
6. **Input delivery does not change.** The shell continues to read evdev directly for reserved buttons, and `playos_text_v1` / the overlay OSK flow is unchanged.

## Rationale

- **One UI stack.** Maintaining a second widget tree, its theme subsystem and a runtime marker buys nothing once the interaction model is the product requirement.
- **Licensing and identity.** An original implementation keeps the MIT shell clean and avoids Sony-derived branding.
- **Existing investment is reusable.** The raylib screens, the exported network/recovery/installer logic, the manifest loader and the wave drawing already exist; the port is a presentation change, not a new backend.
- **Performance envelope is known.** Raylib already owns the GL/vsync loop at 60 fps with an 8 fps idle policy; a 2D rail and list is cheaper than the software-rasterised LVGL texture path.

## Consequences

- The shell loses LVGL’s widget conveniences (lists, focus groups, text areas). The Media Bar module must provide focus, scrolling, repeat and transitions; inventory/forms stay simple and screen-specific.
- The shell binary no longer links LVGL; the OS image still ships `liblvgl` for the overlay OSK.
- Sprints 28–29 define the implementation and acceptance: 28 is the core and Games experience, 29 completes the remaining surfaces. Sprints that referenced “the LVGL shell” (S21, S24, S26, S27, store-client) now target the Media Bar.
- A future desire for a widget toolkit requires a new ADR; it must not resurrect the removed path silently.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Keep the LVGL shell and reskin it | Maintainer decision; two UI stacks and a marker gate for no product gain |
| Port OpenXMB directly | GPLv3 contamination, C++23/Vulkan/SDL2 stack, no raylib; Sony-derived assets and naming |
| Replace raylib with Vulkan/SDL2 to match OpenXMB | Contradicts ADR-0006; discards `rcore_playos.c` and the game-facing rendering story |
| Hand-drawn screens without a rail model | The cross-media-bar interaction is the requirement, not an optional flourish |
