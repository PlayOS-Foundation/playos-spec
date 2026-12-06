# ADR-0018 — LVGL Stays for the Overlay On-Screen Keyboard

**Status:** Accepted (2026-12-06)
**Related:** [ADR-0014](ADR-0014-shell-ui-media-bar.md) (Raylib shell, LVGL shell withdrawn),
[ADR-0006](ADR-0006-ui-framework.md) (Raylib), [Sprint 17](../sprints/Sprint-17.md) (OSK),
[Sprint 48](../sprints/Sprint-48.md) (the build that surfaced this)

## Context

[ADR-0014](ADR-0014-shell-ui-media-bar.md) retired the LVGL *shell* and kept LVGL only for the
overlay's on-screen keyboard. Decision 3 listed the vendored `external/lvgl` tree among the
things to remove from `playos-shell`, and S28 deleted it.

The shell did stop using LVGL — its CMake has no reference to it. But `playos-overlay/osk.c`
still builds the keyboard from LVGL widgets, and `playos-lvgl` promotes
`playos-shell/external/lvgl` into the shared library the overlay links. Deleting the source tree
therefore left a dependency pointing at nothing.

That went unnoticed for months because Buildroot kept the package's cached build directory. The
breakage appeared the moment a build dircleaned `playos-lvgl` (Sprint 48, while fixing a stale
`playos-net`):

```
file SHA256 failed to read: playos-shell/external/lvgl/lv_conf.h
src/playos-lvgl/lv_conf.h has drifted from playos-shell/external/lvgl/lv_conf.h
```

A clean build of the image — a fresh clone, CI, or any `dirclean` — could not succeed. Only a
workspace with a pre-existing build directory could.

## Decision

1. **The overlay OSK stays on LVGL.** Porting it to Raylib is not required and is not planned;
   LVGL's keyboard/textarea widgets are the reason it was kept in ADR-0014 in the first place.

2. **The vendored tree is load-bearing and must stay.** `playos-shell/external/lvgl` is the
   source `playos-lvgl` builds from (`PLAYOS_LVGL_CONF_OPTS`). It is restored as of
   `b3a2b0a` (54 MB, the tree as of `eb0381e^`) and must not be deleted while
   `br2-external/package/playos-lvgl` exists.

3. **The shell remains Raylib-only.** No shell source may include LVGL, and no shell build option
   may reintroduce it. ADR-0014's decision stands for the shell; this ADR only scopes the
   exception.

4. **The dependency is explicit.** `playos-overlay` declares `playos-lvgl`; `playos-lvgl`
   declares the vendored path. A future attempt to remove either must remove all three
   (package, dependency, sources) in one change, not one at a time.

## Rationale

- A clean build must work. Keeping a package whose sources are absent makes the repository
  buildable only by accident, and the failure appears at the worst moment — mid-sprint, on an
  unrelated change.
- LVGL's OSK is a solved problem; rewriting it in Raylib would be a 400-line port with visual
  and input regressions to re-verify, for no user-visible gain.
- Naming the vendor tree as load-bearing is cheaper than rediscovering this every few months.

## Consequences

**Positive**

- `make ally-build` works from a fresh clone and after any `dirclean`.
- The overlay OSK keeps its widgets and behaviour.
- The rule is written down where the next deletion attempt will look.

**Negative / accepted costs**

- 54 MB of vendored sources sit in `playos-shell` for code the shell does not use.
- The shell repository carries a library it must never include — the comment in
  `playos-lvgl.mk` and this ADR are the guard.

## Alternatives considered

| Alternative | Why rejected |
|---|---|
| Port `osk.c` to Raylib and delete LVGL | ~400 lines plus visual/input re-verification, for no user-visible change; the owner chose to keep the OSK as-is |
| Move the vendor tree into `playos-refdistro` next to the package | Tidiest end state, but a 54 MB repository move touching the build's source path; worth doing only when the shell is otherwise touched |
| Leave the sources deleted and keep the cached build dir | Not reproducible; breaks CI and every clean build |

## Acceptance

1. `make ally-build` succeeds from a state where `output/ally/build/playos-lvgl-*` does not exist.
2. The built image contains `/usr/lib/liblvgl.so` and `playos-overlay` links it.
3. No file under `playos-shell/src` or its CMake references LVGL.
