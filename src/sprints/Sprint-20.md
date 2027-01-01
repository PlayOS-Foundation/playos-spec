# Sprint 20 — Native Media & Native Browser Client Strategy (Post-MVP)

**Goal:** Maintain the written feasibility assessment for **controller-first native media
and browser clients** (Spotify, YouTube, YouTube Music, and a lightweight **native
browser**) launched from `playos-shell` as PlayOS apps — and keep **a solid, code-grounded
foundation for a Native Browser** (client model, engine choice, input/text, sandbox,
packaging, verification) so a future implementation sprint can start without re-deriving
the architecture. Netflix is explicitly out of scope. No media or browser client is
implemented in this sprint.

**Primary Outcome:** A decision-ready `Sprint-20.md` record refreshed against the
2026-12-31 codebase that (a) keeps the native-client recommendation for media, (b) fixes
the earlier Chromium/CEF framing, (c) states the current facts (sandbox, compositor input,
toolchain, graphics, audio, TLS/time, kernel, Buildroot) with citations, (d) defines the
**Native Browser client model and foundation work packages (BF-1…BF-8)** with explicit
gaps, (e) states a clear feasibility verdict, and (f) scopes an optional bounded host-only
de-risking spike.

**Status:** 🟡 Post-MVP — **parked** (2027-01-01). Assessment refreshed 2026-12-31
against the current codebase (original assessment 2026-09; see "Review delta
2026-12-31"); the bounded host-only de-risking spike was executed partially 2026-12-31
(see "Spike results (2026-12-31)"). Native-browser implementation is parked — no
sprint is scheduled and no implementation work is approved; pick up BF-1…BF-8 and the
remaining spike steps (WPE musl link, embed probe on a GPU Wayland host, input probe)
when funded.

**Prerequisites (current):** game sandbox (Sprint 12, landed); Wi-Fi/DHCP/DNS (Sprint 16);
OSK/text entry and touch (Sprint 17, ADR-0013); internet TLS delivery (Sprint 23); system
time/SNTP (Sprint 47, ADR-0017); SDL3 framework (Sprint 129, ADR-0024); desktop-hosted
session profile for host development (Sprint 135, ADR-0027); musl-only constraint
(ADR-0003); ALSA-only audio (ADR-0007); no D-Bus at the app level (ADR-0012/ADR-0025).

---

## Why This Sprint Exists

PlayOS is a games-first handheld console, but a recurring product question is whether it
should also run the streaming services users expect on a portable device — Spotify,
YouTube and YouTube Music, a general browser — and, since v0.3.x, **PlayOS is also used
on PC hardware** (Intel target, desktop-hosted session), so a browser is a plausible
first-class app rather than only a handheld convenience. Netflix is the natural fourth
ask, but it has no first-party Linux client and its DRM path (Widevine) is incompatible
with PlayOS's musl-only, ALSA-only, no-Widevine constraints. This sprint therefore splits
the problem:

- **In scope (assessment only):** Spotify, YouTube, YouTube Music, and a lightweight
  **Native Browser** as **PlayOS-native apps** that respect the existing musl, ALSA, and
  PlayOS SDK/architecture.
- **Out of scope:** Netflix, Chromium/CEF/Electron, X11/Xwayland, and any Widevine/EME
  DRM. A "browser-based shell" (replacing the PlayOS UI with a web runtime) remains
  never-planned.

The recommendation is a **native-app-first** strategy, not a web-runtime platform. A
browser, if built, is a **PlayOS application** (PlayOS UI, PlayOS lifecycle, PlayOS
sandbox) that embeds a native web engine — not a foreign desktop browser and not a
system web runtime.

---

## Review delta 2026-12-31

The original Sprint 20 assessment (2026-09) was written before several foundations
landed. This refresh corrects the facts and adds the native-browser foundation:

| Original claim | Current reality (2026-12-31) |
|---|---|
| "Sandbox is not implemented" | **Landed (S12).** `no_new_privs` → Landlock default-deny allowlist → uid/gid drop to `playos-game` 1001 → seccomp-BPF deny-list; manifest signature verification is warn-only (`playos-init/src/supervisor.c` game spawn block; `playos-init/src/security/{landlock,seccomp_filter,sandbox}.c`). |
| "No `wl_seat` pointer/touch forwarding; clients only via own IPC" | **Pointer + touch are forwarded** by the compositor to the surface under the pointer (`playos-compositor/src/input.c`); **keyboard is still not forwarded** (`system_button.c`; seat keyboard capability off). OSK text entry exists as `playos_text_v1` (`playos-compositor/src/text_input.c`, `playos-runtime/protocols/playos-v1.xml`). |
| "GPU is GBM/EGL/GLES2 only" | **Mesa 26.3.2**: EGL/GLES3, desktop GL 4.6 via GLVND, Vulkan RADV (`playos_ally_defconfig` graphics block; `playos-tools/docs/graphics.md`). **Still no hardware video decode** — kernel config has no media/V4L2/VAAPI subsystem, no ffmpeg in the image. |
| "No packages in Buildroot" | Pinned Buildroot **has** `wpewebkit` 2.50.5, `cog` 0.18.5, `wpebackend-fdo` 1.16.1, `libwpe` 1.16.3, `webkitgtk` 2.52.4, `libsoup3`, `glib-networking`, `gnutls`, `bubblewrap`, `xdg-dbus-proxy`, `libseccomp`, `icu`, `harfbuzz`, `fontconfig`, `ffmpeg`, `gstreamer1`, `dejavu`/`liberation`, `mpv` — **none enabled** in any PlayOS defconfig; the image has glib2, libxml2, libcurl, OpenSSL 3, ca-certificates, freetype, libpng, webp, zstd, opus, ALSA, Mesa, SDL3 closure. |
| "No TLS/clock foundation" | **Present:** Wi-Fi/DHCP (`playos-net`), DNS (`/run/resolv.conf`, Landlock-allowed), libcurl + OpenSSL 3 + `ca-certificates` (`playos-account`, `playos-update-fetch`, `playos-store-worker`), SNTP system time + clock floor (ADR-0017, `playos-init/src/time_sync.c`). |
| "Browser must be a foreign Wayland client driven over IPC" | **Client model is open and must respect ADR-0013's confirmed direction** (every app is compiled against the PlayOS SDK; input belongs to the platform API; no foreign Wayland clients are planned). See "Native Browser — client model". |
| (not assessed) | **No physical keyboard/mouse input API** in `libplayos` (controller + touch + OSK text only); raylib PlayOS backend and SDL3 `playos_sdl` explicitly do not handle keyboard/mouse (`rcore_playos.c`, `playos_sdl.c`). This is the **single biggest browser foundation gap**. |
| (not assessed) | **Kernel 7.4** has `CONFIG_SECCOMP_FILTER=y` and `CONFIG_NAMESPACES=y` (UTS/IPC/PID/NET) but **`CONFIG_USER_NS` is not set** — WebKit's bubblewrap sandbox needs unprivileged user namespaces or a setuid helper. |
| (not assessed) | **Sprint 135** ships `playos-session` + the `session` SDK profile: the real compositor/shell/overlay run on a Linux/WSL2 host, so a browser app can be developed and tested as a session-profile app without flashing. |
| (not assessed) | Shell **Media screen** is a placeholder (`screen_media.c` tiles Plex/YouTube/Spotify/Twitch/Jellyfin show "coming soon"); there is no media-app registration path yet. |

---

## Assessment Inputs — verified state (2026-12-31)

Line numbers drift; identifiers and paths are authoritative.

### App / launch model

- **A PlayOS app is an ELF executable in `/data/games/<id>/` with `manifest.json`**
  (`game-manifest-v1.json`, `additionalProperties: true`; required `id`, `name`, `version`,
  `executable`, `api_version`, `architecture`). `playos-init` validates and launches it
  (`playos-init/src/supervisor.c`, game spawn block ~2860-3060); the shell library
  validates the same fields and executable presence (`playos-shell/src/screen_library.c`
  ~96-162).
- **Shipped apps** are seeded on first boot from `/usr/share/playos/games/<id>` into
  `/data/games/<id>` (`playos-init/src/mount.c` `playos_seed_shipped_games`); Store apps
  install the same layout as `.gpk` through `playos-store-worker`. A first-party browser
  can therefore be a **preinstalled shipped app** with no new launch mechanism.
- **Game launch contract:** working dir `/data/games/<id>`, env `PLAYOS_GAME_ID`,
  `PLAYOS_PROFILE_ID`, `PLAYOS_INSTALL_PATH`, `PLAYOS_SAVE_PATH`, `PLAYOS_CACHE_PATH`,
  `PLAYOS_LAUNCH_TOKEN`, `PLAYOS_LIFECYCLE_FD`, `WAYLAND_DISPLAY=playos-0`,
  `XDG_RUNTIME_DIR=/run/playos`; foreground lifecycle events on the lifecycle pipe
  (`game-window-contract.md` §1, §5).
- **No `type`/`url` launch target exists.** A browser as a normal PlayOS app needs none;
  a `type`/`url`/`media_uri` manifest extension would only be for "web shortcut" apps and
  is optional/non-breaking.

### Sandbox and security

- **Order at spawn:** `PR_SET_NO_NEW_PRIVS` → Landlock default-deny allowlist (while
  root) → capability drop + `setgroups` + `setgid(1001)` + `setuid(1001)` → seccomp-BPF
  deny-list (after drop) → `chdir(game_dir)` → `exec` (S12; `playos-init/src/supervisor.c`,
  `playos-init/src/security/`). Credential drop hard-fails; Landlock/seccomp failures warn.
- **Landlock allowlist** (`playos-init/src/security/landlock.c`): game dir RO; profile
  saves/cache RW; `/tmp`; `/dev/shm`; `/run/playos` RO; `/usr/lib` RO/exec; `/usr/share/alsa`;
  `/dev/snd`, `/dev/input`, `/dev/dri` (render node), `/dev` enumeration; `/sys` RO;
  `/etc` RO (includes `/etc/ssl` CA bundle and `/etc/group`); `/run/resolv.conf`;
  `/usr/share/vulkan/icd.d`, `/usr/share/glvnd`. **Not allowed today: `/usr/share/fonts`
  (no system fonts exist in the image — the shell ships its own under its assets), any
  browser engine data dirs, or a user-visible downloads dir.**
- **Seccomp** denies privileged/credential syscalls (mount, module, ptrace, setuid/gid,
  keyring, bpf, `prctl(PR_SET_SECCOMP)`); sockets/network are allowed.
- **Groups:** the game runs with supplementary `audio`, `render`, `input`; ALSA PCM and
  evdev nodes are reachable through those, DRM primary node stays denied by DAC.
- **Kernel (built Ally config `output/ally/build/linux-7.4/.config`):** `CONFIG_SECCOMP=y`,
  `CONFIG_SECCOMP_FILTER=y`, `CONFIG_SECURITY_LANDLOCK=y`, `CONFIG_NAMESPACES=y`,
  `CONFIG_UTS/ IPC/PID/NET_NS=y`, **`# CONFIG_USER_NS is not set`**. No `bubblewrap`,
  no `xdg-dbus-proxy`, no `libseccomp` in the image.
- **No per-app network filtering, captive-portal UX, or proxy configuration.**

### Compositor, presentation, input

- **wlroots 0.20** compositor: `wl_compositor` v6, `xdg_wm_base` v3, `zwlr_screencopy_manager_v1`,
  a `wl_seat` with **pointer + touch** capabilities; trusted `shell`/`overlay` roles via
  `playos_manager_v1`; the OSK text broker `playos_text_v1`
  (`playos-compositor/src/compositor.c` globals block, `src/input.c`, `src/text_input.c`,
  `playos-runtime/protocols/playos-v1.xml`).
- **Role model:** shell/overlay are trusted; any other xdg client that maps while the
  foreground state machine expects a game (`GAME_STARTING` or later) takes the **game
  role** (`compositor.c` `compositor_role_for_client`). Games are fullscreen: the
  compositor sizes every toplevel to the output; first committed buffer drives
  `GameSurfaceReady` → `GAME_FOREGROUND`; overlay/pause is a separate trusted surface;
  shell stops rendering while a game is foreground.
- **Keyboard is deliberately not forwarded** (`system_button.c`: reserved buttons consumed
  at the seat, non-reserved keys "intentionally not forwarded yet"; seat keyboard
  capability stays off). There is **no `zwp_text_input_v3`** and **no `wl_data_device`
  clipboard/primary selection**.
- **OSK text entry** (`playos_text_v1` + `playos_input_request_text`): the foreground game
  or the shell may ask the overlay for text (`prompt`, `max_len`, `masked`); live
  `CHANGED`/`COMMITTED`/`CANCELLED` events up to `PLAYOS_TEXT_MAX` (256 bytes) come back.
  It is an explicit prompt dialog, not inline per-field editing.
- **Pointer/touch** are forwarded by the compositor to the surface under the pointer
  (scene hit-testing); PlayOS apps normally consume touch through `libplayos` instead.
- **No windowing / multi-app / resize:** one fullscreen foreground app at a time. A
  browser's tabs, address bar and panels must live inside its own surface.

### Platform API (`libplayos` 0.12.0, `PLAYOS_API_VERSION 1`)

- **Input** (`include/playos/playos_input.h`): controller state/discovery, controller
  info/hotplug/haptics (S124), **touch** (`playos_input_touch_supported`,
  `playos_input_get_touch_state`), **text entry** (`playos_input_text_supported`,
  `playos_input_request_text`, `playos_input_cancel_text`, `playos_input_text_active`,
  `playos_input_poll_text`). **No keyboard or mouse API exists.**
- **Raylib PlayOS backend** (`playos-shell/external/raylib/src/platforms/rcore_playos.c`)
  states keyboard/mouse are intentionally not handled; touch + controller come from
  `libplayos`. **SDL3 PlayOS bridge** (`playos-tools/sdk/frameworks-src/playos-sdl/src/playos_sdl.c`)
  notes PlayOS does not give games Wayland keyboard focus; controller/touch come from
  `libplayos`.
- **ADR-0013 "Direction confirmed"** says every app is compiled against the PlayOS SDK,
  foreign Wayland clients are not planned, and **keyboard and mouse belong to the platform
  API** (PlayOS targets PC hardware too). That direction is accepted but the keyboard/mouse
  API is **not implemented** — a browser foundation must build it.
- **Storage** (`playos_storage.h`): install/saves/cache/profile dirs, screenshots path,
  atomic write/replace, free bytes. No downloads helper; `/data/downloads` exists as a
  system dir (used by store downloads), versioned per profile for saves/cache via env.
- **Audio** (`playos_audio.h`): system info + master volume/mute only; apps play their own
  ALSA streams. **ADR-0007 ALSA-only, no PulseAudio/PipeWire, single foreground audio
  owner** — the shell releases the playback device for the foreground game
  (`game-window-contract.md` §7). No audio capture/microphone API.
- **Lifecycle**: `playos_lifecycle_poll/wait` — `FOREGROUND`, `BACKGROUND`, `SUSPEND`,
  `RESUME`, `TERMINATE` (`game-window-contract.md` §5); `BACKGROUND` may be followed by
  `SIGSTOP`.
- **Logging** to stdout/stderr captured to `/data/log/game-<id>-stderr.log`.

### Graphics, audio, media decode

- **Mesa 26.3.2** on AMDGPU/radeonsi: EGL/GLES3, desktop GL 4.6 via GLVND, Vulkan RADV
  (`playos_ally_defconfig`, `playos-tools/docs/graphics.md`); wlroots 0.20 GLES2 renderer;
  Wayland EGL/Vulkan clients already present as SDK samples (`gl-wsi-demo`,
  `vulkan-wsi-demo`). The browser can render through the PlayOS raylib backend or raw
  WSI.
- **No hardware video decode:** the Ally kernel config has no `CONFIG_MEDIA_SUPPORT` /
  V4L2 / VCN decode path, and no ffmpeg is packaged in the image. HTML5 video is
  **software decode** (GStreamer/ffmpeg) or out of scope for v1. 4K/HDR is off the table.
- **Software decode budget is unmeasured** (1080p H.264/VP9 on the Ally's Z1 Extreme).

### Network, TLS, time

- **Wi-Fi/DHCP** via `playos-net` (wpa_supplicant + dhcpcd, no D-Bus), **DNS** via
  `/run/resolv.conf` (Landlock-allowed for games).
- **TLS stack:** libcurl + OpenSSL 3 + `ca-certificates` already in the image
  (`playos-account`, `playos-update-fetch`, `playos-store-worker` depend on them), and the
  target CA bundle is at `/etc/ssl/certs/ca-certificates.crt`. WPE's `libsoup3` path needs
  Buildroot's `BR2_PACKAGE_LIBSOUP3_SSL=y` (glib-networking + GnuTLS) — not selected by
  `WPEWEBKIT` alone.
- **Time:** SNTP sync + `/data/system/clock` floor (ADR-0017, `playos-init/src/time_sync.c`)
  — TLS certificate validity needs a plausible clock, which now exists.
- **Note:** WPE WebKit's `libsoup3` does **not** select HTTPS by default: Buildroot needs
  `BR2_PACKAGE_LIBSOUP3_SSL=y`, which selects `glib-networking` + **GnuTLS** (not OpenSSL).
  Verified 2026-12-31: with that option, GnuTLS builds with
  `--with-default-trust-store-file=/etc/ssl/certs/ca-certificates.crt` and HTTPS works
  against the image CA bundle (see spike results).

### Buildroot and image contents

- Pinned Buildroot has the full WPE/WebKit stack available but **disabled** in every
  PlayOS defconfig: `wpewebkit` 2.50.5 (WPE port), `cog` 0.18.5, `wpebackend-fdo` 1.16.1,
  `libwpe` 1.16.3, `webkitgtk` 2.52.4, `libsoup3`, `glib-networking`, `gnutls`,
  `bubblewrap`, `xdg-dbus-proxy`, `libseccomp`, `icu`, `harfbuzz`, `fontconfig`, `libjpeg`,
  `libepoxy`, `libgcrypt`, `libxslt`, `sqlite`, `ffmpeg`, `gstreamer1`, `mpv`, `dejavu`,
  `liberation`.
- `BR2_PACKAGE_WPEWEBKIT` **selects** fontconfig, freetype, harfbuzz, ICU, JPEG, libepoxy,
  libgcrypt, libpng, libsoup3, libtasn1, libxslt, wayland, wayland-protocols, webp (demux/
  mux), **wpebackend-fdo**; it has optional `MULTIMEDIA` (GStreamer base/good/bad + ALSA
  plugin + isomp4/matroska/vpx + `gst1-libaav`/ffmpeg) and `SANDBOX` (selects
  **bubblewrap**, **xdg-dbus-proxy**, libseccomp) switches. Buildroot's `wpewebkit.mk`
  builds with `-DENABLE_WEB_RTC=OFF`, `-DUSE_SKIA=OFF` (unless enabled),
  `-DENABLE_MINI_BROWSER=OFF`, `-DUSE_ATK=OFF`.
- **Image today already has:** musl toolchain, glib2, libxml2, libcurl, OpenSSL 3,
  ca-certificates, freetype, libpng, webp, zstd, opus/opusfile, libunibreak, ALSA, Mesa,
  SDL3 closure, wlroots deps. **Missing for WPE:** ICU, GStreamer (optional), libsoup3,
  GnuTLS/glib-networking, harfbuzz, fontconfig, libjpeg, libepoxy, libgcrypt, libtasn1,
  libxslt, libwpe, wpebackend-fdo, **system fonts**, libseccomp (+ bubblewrap) if sandboxed.
- **No `.ttf` in the image** (`/usr/share/fonts` absent; shell ships fonts in its own
  assets); a browser needs packaged fonts and a Landlock allow rule for them.

### Development and verification foundation

- **Sprint 135 (`desktop-session.md`, ADR-0027):** `playos session` runs the real
  compositor/shell/overlay + a session-profile app on a Linux desktop or WSL2/WSLg, with
  host glibc builds (`sdk/scripts/build-session.sh`); device/emulator profiles remain the
  musl and QEMU paths. A browser app can be developed and iterated as a session-profile app
  with the real PlayOS UI **before** a musl device build exists.
- **Sprint 129:** SDL3 framework (device + host desktop), a second SDK UI/framework option
  beside raylib.
- **Shell Media surface:** `playos-shell/src/screen_media.c` has placeholder tiles
  (All Media, Plex, YouTube, Spotify, Twitch, Jellyfin, Captures) whose A action shows a
  "coming soon" toast; there is no mapping from a media tile to an installed app yet.
- **Store web portal (S133):** `store.playos.dev` is a browser-accessible storefront
  (useful content for a PlayOS browser, but not a dependency).

---

## Native Browser — client model and foundation

"Native Browser" here means a **PlayOS-native browser application**: a first-party PlayOS
app (`com.playos.browser`), built against the PlayOS SDK, rendered fullscreen in the PlayOS
compositor, driven by the PlayOS input/lifecycle/storage APIs, sandboxed like every app,
with PlayOS-styled browser chrome (tabs, address bar, navigation, history/bookmarks,
controller shortcuts). "Native" does not mean "write a browser engine from scratch"; it
means the browser is a PlayOS app embedding a native web engine — not Chromium/CEF/
Electron, not a foreign desktop browser, not X11.

### Client model options

| Model | Shape | Input / text | Fit with ADR-0013 | Verdict |
|---|---|---|---|---|
| **A — Embedded engine in a PlayOS SDK app** | First-party PlayOS app (raylib or SDL3 PlayOS backend, fullscreen xdg game role) links WPE WebKit in the UI process; WPE's WebProcess renders offscreen, the UI process receives EGLImage/shm buffers via `wpebackend-fdo`'s exportable backend and composites them as a texture in its PlayOS render loop | Keyboard/mouse via **new `libplayos` API** (BF-1); controller + touch already exist; OSK text via `playos_input_request_text`; the app forwards key/pointer/text events into the engine (`wpe_view_backend_dispatch_*`) | **Fits**: first-party SDK app, PlayOS UI, input via platform API | **Recommended** |
| **B — Engine app as a Wayland client (Cog/WPE)** | `cog` runs as an unclaimed xdg client → game role (fullscreen); engine renders itself via Wayland EGL | Requires **enabling seat keyboard + `zwp_text_input_v3`** (or a uinput virtual keyboard) for a foreign Wayland client; no libplayos lifecycle/storage/OSK prompt integration | **Conflicts with ADR-0013's confirmed direction** ("Path 2 is not planned"); would need an ADR amendment | **Fallback** if A's EGL embedding is infeasible; spike both |
| **C — Web runtime / Chromium / Electron** | System web runtime or Chromium/CEF app | — | Contradicts musl-only, no-glibc, memory/size, no-DRM constraints | **Rejected** |

Model A is recommended because it keeps one app class (ADR-0013), gives the browser a
PlayOS controller-first UI, lets the OSK text broker and lifecycle/sandbox apply normally,
and keeps input policy in the platform API. Model B is the fallback to validate in the
spike if model A's EGL buffer sharing with the PlayOS render loop proves impractical; it
would require reopening ADR-0013's seat/input decision.

### Engine choice

| Engine | Packaging today | Verdict |
|---|---|---|
| **WPE WebKit 2.50.5** (`wpewebkit` + `wpebackend-fdo` + `libwpe`, optionally `cog`) | In pinned Buildroot; selectable via `BR2_PACKAGE_WPEWEBKIT`; WPE is the embedded WebKit port (Wayland/EGL, GStreamer media, libsoup3 networking) | **Primary.** Embedded focus, smallest WebKit harness, Buildroot-supported; musl x86_64 build must be proven by the spike. `ENABLE_WEB_RTC` is off in Buildroot — WebRTC/mic capture out of scope. |
| WebKitGTK 2.52.4 | In Buildroot, but drags GTK3/4 + X11/ATK/GDK stack and a desktop windowing model | Rejected for a PlayOS app (too heavy, desktop-oriented) |
| Servo (Rust) | No Buildroot package; Rust toolchain not in the image; embedding API less mature | Not recommended now (would be a much larger port) |
| Ladybird | No Buildroot package; early-stage engine | Not recommended |
| Chromium/CEF/Electron | glibc/Electron, huge, no Widevine path acceptable | Rejected (never-planned) |

DRM: **no Widevine/EME**. Netflix, Spotify's DRM-protected content if any, and any
EME-gated site stay out of scope. Standard YouTube HTML5 playback (where not DRM-gated)
and ordinary web pages are the target.

### How it runs (Model A architecture)

```text
playos-shell ──LaunchGame──▶ playos-init (sandbox: Landlock + seccomp + uid 1001)
                                 └─▶ com.playos.browser  [PlayOS SDK app, raylib/SDL3 PlayOS backend]
                                        ├─ UI: tabs/address bar/controller navigation (PlayOS look)
                                        ├─ input: libplayos controller/touch + BF-1 keyboard/mouse,
                                        │         OSK text via playos_input_request_text
                                        ├─ web engine: WPE WebKit (UIProcess + WebProcess[es] + NetworkProcess)
                                        │    └─ GStreamer → ALSA (foreground audio owner), software decode
                                        └─ frame: EGLImage/shm from wpebackend-fdo → composited texture
                                                    → raylib PlayOS backend → Wayland → playos-compositor
```

- **Presentation:** fullscreen xdg toplevel (game role), first-frame rule and lifecycle
  as any PlayOS app; composite the engine's exported buffer as a texture inside the
  app's PlayOS render loop (same EGL/GLES context family; no second window).
- **Lifecycle:** on `BACKGROUND`/`SUSPEND` stop audio, pause video and throttle the engine
  (respect `SIGSTOP`), resume on `FOREGROUND`/`RESUME`; `TERMINATE` exits cleanly.
- **Input & text (the main new platform work):**
  - Physical keyboard and mouse through **new `libplayos` APIs** (BF-1), exposed to the
    app and mapped into the engine's key/pointer events; reserved buttons (SYSTEM,
    QUICK_MENU, POWER) remain consumed at the seat/libplayos layer.
  - Controller: browser chrome navigation (directional + A/B + tab/back shortcuts) and
    on-page scrolling/pointer emulation; websites that need a keyboard use the OSK via
    `playos_input_request_text` (prompt dialog per field) until BF-1 keyboard exists; on
    PC hardware BF-1 makes typing direct.
  - Touch: already available (`playos_input_get_touch_state`); maps to pointer events.
  - No clipboard (`wl_data_device` absent) and no `zwp_text_input_v3` in v1; copy/paste
    and inline IME are follow-ups once the keyboard/mouse API lands.
- **Audio:** GStreamer `alsasink` (or the engine's ALSA path) as the single foreground
  audio owner; no mixing with shell sounds; no microphone capture (no capture API).
- **Media/video:** v1 may ship with **video disabled** (WPE `MULTIMEDIA` off) or with
  software-decode GStreamer plugins; the spike measures 1080p CPU cost on the Ally before
  promising HTML5 video. Audio-only web content (e.g. music web apps) is far cheaper.
- **Downloads/storage:** profile saves/cache via `playos_storage_*`; a user-visible
  downloads directory needs a decision (new `playos_storage_get_downloads_path()` under
  the profile or a writable `/data/downloads` mapping) — BF-5. No file manager exists;
  the browser's own downloads list can open/download under the profile.
- **Security:** the browser is an untrusted app (uid 1001, Landlock, seccomp) running a
  network-facing engine with untrusted HTML/JS. Web content isolation needs either
  WebKit's own multi-process sandbox (bubblewrap/user namespaces — kernel `CONFIG_USER_NS`
  is **off**, and bubblewrap is not installed) or a documented, weaker posture
  (engine's own seccomp/per-site processes + inherited PlayOS Landlock/seccomp). This is
  a **decision gate** (BF-4), not something to hand-wave; see Risks.
- **Packaging:** as a shipped app in the image (`/usr/share/playos/games/com.playos.browser`
  → seeded to `/data/games`) and/or a Store `.gpk`. Enabling WPE pulls a large dependency
  closure into the rootfs (ICU, harfbuzz, fontconfig, libsoup3, GnuTLS/glib-networking,
  libwpe, wpebackend-fdo, fonts, optional GStreamer/ffmpeg); **size and build time must be
  measured** in the spike. License review and `THIRD_PARTY_NOTICES` entries are required
  (WebKit LGPL-2.1/BSD-style, GStreamer LGPL, ICU, other deps).
- **Updates:** as part of the A/B rootfs image (system app) initially; `.gpk` Store updates
  for a browser with its own update channel are a later decision.

### Foundation work packages (gates before a browser implementation sprint)

| ID | Foundation | What it must deliver | Owning repo(s) |
|---|---|---|---|
| **BF-1** | Physical keyboard + mouse input API | Additive `playos_input.h` API (minor version bump, no ABI break): keyboard key state/events, mouse motion/buttons/scroll wheel, key name/modifier helpers, pointer visibility, focus/active semantics; evdev backend (`backend_evdev.c`) reading `/dev/input` keyboard/mouse (same group rules as gamepads, `/dev/input` already allowed by Landlock/seccomp; reserved keys still masked); stub backend; host tests; raylib `rcore_playos.c` and SDL3 `playos_sdl` wiring; `platform-api.md` + `game-window-contract.md` updates | `playos-platform-api`, `playos-refdistro` (`playos-raylib`, `playos-sdl3`), `playos-tools` (SDL3 framework), `playos-spec` |
| **BF-2** | Text entry bridge (OSK + physical keys) | Define how a PlayOS app maps a focused web text field to `playos_input_request_text` (prompt/max/masked semantics, 256-byte `PLAYOS_TEXT_MAX` limit, live CHANGED vs COMMITTED) and how physical or OSK text becomes engine key/text events; no new compositor protocol required for Model A | `playos-platform-api`, `playos-spec` (platform-api/runtime-ipc), app side |
| **BF-3** | WPE WebKit packaging on musl + size/license budget | Build probe: enable `BR2_PACKAGE_WPEWEBKIT` + `BR2_PACKAGE_LIBSOUP3_SSL=y` + fonts + minimal media in a defconfig; prove musl x86_64 build and runtime; record dependency list, rootfs delta, build time, license/`THIRD_PARTY_NOTICES`, CA trust path; choose image-shipped vs `.gpk`. Spike 2026-12-31: deps built, configure passed, 2206/8305 objects compiled cleanly; full link pending (see spike results) | `playos-refdistro` (defconfig + package), `playos-tools` (THIRD_PARTY_NOTICES), `playos-spec` |
| **BF-4** | Web-content sandbox decision | Decide `CONFIG_USER_NS` + bubblewrap/xdg-dbus-proxy (`BR2_PACKAGE_WPEWEBKIT_SANDBOX`) vs inherited Landlock/seccomp + engine-internal seccomp; if enabling user namespaces, document the security-model posture for all sandboxed games (`security-model.md` + host test) **and** extend the game seccomp filter (it denies `unshare`/`setns` but allows `clone`/`clone3`, so `clone(CLONE_NEWUSER)` would become available); add the Landlock allowlist entries the browser needs (e.g. `/usr/share/fonts`, `/etc/fonts`, engine data dirs) **with spec + host tests**. Spike 2026-12-31: `CONFIG_USER_NS` is off in the Ally kernel; recommendation is no new userns for v1 (see spike results) | `playos-spec` (`security-model.md`), `playos-refdistro` (kernel config/defconfig), `playos-init` (`security/landlock.c`, seccomp tests) |
| **BF-5** | Storage, downloads, and app metadata | Downloads location/API, browser profile data under `PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH`, font/data dirs; decide whether shell library/manifest needs optional `categories`/media metadata (not a required `type`) and how the shell Media tiles map to installed apps (replace "coming soon" targets) | `playos-platform-api` (`playos_storage.h`), `playos-shell` (Media/library), `playos-spec` |
| **BF-6** | Host development & CI harness | Extend `playos-session`/session profile to run a session-profile browser app with the real compositor/shell/overlay and the BF-1 input path; host smoke test; document `docs/session.md`/browser dev loop | `playos-tools`, `playos-refdistro`, `playos-spec` |
| **BF-7** | TLS/time/network verification | Verify WPE/libsoup3 networking works with the image's CA trust (GnuTLS/`gtls` vs OpenSSL, `ca-certificates` path), NTP-synced clock, DNS via `/run/resolv.conf`; document certificate/captive-portal behavior (no captive-portal UX in v1). **Verified 2026-12-31** with `BR2_PACKAGE_LIBSOUP3_SSL=y`: musl libsoup3 + GTlsBackendGnutls returned HTTP 200 for two HTTPS hosts using the image CA bundle (see spike results) | `playos-refdistro`, `playos-spec` |
| **BF-8** | Media/video scope measurement | Measure 1080p software-decode CPU/thermal on the Ally with GStreamer/ffmpeg (H.264/VP9/WebM), decide v1 video on/off and codec list; confirm 4K/HDR stays out of scope. Host reference measured 2026-12-31 (H.264/VP9 1080p30 ≈2–3× realtime single-thread; Ally run still parked) | `playos-refdistro`, `playos-spec` |

None of these is implemented by this sprint; they are the prerequisite plan so a future
browser sprint is not blocked on unknowns.

---

## Feasibility Assessment

### Verdict

**Viable as a post-MVP, controller-first native-app strategy.** Spotify, YouTube,
YouTube Music and a **Native Browser** can be delivered as PlayOS-native apps that speak
ALSA and attach as PlayOS games/apps, **without** reopening ADR-0003 (musl) or ADR-0007
(ALSA).

The **Native Browser** is the highest-risk item and the one with the largest platform
foundation gap, but it is now a well-understood risk rather than an open question: the
sandbox, TLS, clock, network, compositor pointer/touch, OSK text entry, session-profile
host dev loop, and a buildable WebKit package in Buildroot all exist; what is missing is
(1) physical keyboard/mouse in `libplayos` (BF-1), (2) a musl WPE packaging/size/license
proof (BF-3), (3) a web-content sandbox decision (BF-4, `CONFIG_USER_NS` is off), and
(4) measured software-decode scope (BF-8). Model A (PlayOS SDK app embedding WPE) is the
recommended shape; Model B (Cog on the Wayland seat) is the fallback and would require an
ADR-0013 amendment.

Netflix stays out of scope.

### Recommended stack

| Service | Recommended client | Audio | DRM | Notes |
|---|---|---|---|---|
| Spotify | `librespot` (preferred) / `spotifyd` | ALSA backend | None (own streaming) | Rust daemon; drive over IPC/CLI. Buildroot has no librespot/spotifyd package — packaging spike needed |
| YouTube | `mpv` + `yt-dlp` | ALSA (`--ao=alsa`) | None for standard content | `mpv` is in the Buildroot tree (not enabled); `yt-dlp` is not — packaging spike needed |
| YouTube Music | `mpv` + `yt-dlp` (or web app in the browser) | ALSA | None | PlayOS app, Option A (Raylib UI + mpv IPC) — or the browser as a second option once it exists |
| **Browser** | **PlayOS-native browser app (Model A) embedding WPE WebKit 2.50.5 (+ `wpebackend-fdo`)** | ALSA via GStreamer / engine | **No Widevine** | Controller-first PlayOS chrome; depends on BF-1…BF-8; highest risk |
| Netflix | **Out of scope** | — | Widevine (glibc, proprietary, L3 ~720p) | No native Linux client; Chromium/CEF/Widevine rejected |

### YouTube Music — PlayOS app shape

YouTube Music should be a **PlayOS app**, not a separate browser tab. Two options:

- **Option A (recommended):** a thin Raylib controller-first wrapper that drives `mpv`
  via `--input-ipc-server` JSON and performs search via `yt-dlp`/InnerTube. The wrapper
  renders a PlayOS-styled list/now-playing UI in the existing Raylib backend and maps
  controller input to IPC commands. This reuses the shell's own UI stack and is the
  smallest integration. (Once the Native Browser exists, playing YouTube Music in it is
  an alternative for users who prefer the web UI.)
- **Option B:** a dedicated headless backend (`innertube-rs` or `ytmusicapi`) exposing
  library/playlist/queue semantics, with `mpv` as the renderer. Only pursue this if
  library/playlist/offline-cache UX demands more than Option A.

### Plus / Minus

| Dimension | Plus | Minus |
|---|---|---|
| Platform reach | Spotify/YouTube/YouTube Music + a browser turn the handheld (and PC target) into a genuine entertainment device | Media is not the MVP's growth area; competes with games-first positioning |
| Architecture fit | PlayOS-native apps reuse the SDK, raylib/SDL3 backends, lifecycle, sandbox and profile storage | The browser needs new **keyboard/mouse** platform input (BF-1); the single fullscreen app role means no browser windows/tabs outside the app |
| Toolchain | WPE WebKit, Cog, wpebackend-fdo, libwpe, libsoup3, ffmpeg, gstreamer1, mpv, fonts are all in the pinned Buildroot tree | **None enabled** in PlayOS; WPE musl x86_64 build, size (~ICU/GStreamer/fonts), build time and license review are unproven |
| Audio | Direct ALSA is a first-class fit; browser media plays as the foreground audio owner | Single audio owner, no mixer, no capture/microphone API (WebRTC is off in Buildroot) |
| Security | Apps run sandboxed (Landlock + seccomp + uid 1001); Landlock inheritance covers child processes | Web-content isolation needs a decision (BF-4): kernel `CONFIG_USER_NS` is off and bubblewrap is not installed; no per-app network filtering; no Widevine |
| Performance | Mesa 26.3.2 / RADV / EGL is solid for rendering; 16 GB RAM on the Ally | **No hardware video decode** (no V4L2/VAAPI kernel config, no ffmpeg in image); software video decode unmeasured; 4K/HDR out |
| DRM | Standard web content and music streaming (non-DRM) work; no Widevine/EME | Netflix and DRM-gated content stay out of scope |
| Cost/benefit | App launch, sandbox, TLS/clock, Wi-Fi/DNS, OSK, touch, session-profile dev loop already exist; a native browser is a normal PlayOS app | BF-1 keyboard/mouse API + BF-3 WPE musl packaging + BF-4 sandbox decision + BF-8 decode measurement + app UI/engine embedding are real multi-sprint work |

### Hard blockers / decision gates

1. **No physical keyboard/mouse API (BF-1).** `libplayos` exposes controller, touch and OSK
   text only; raylib and SDL3 PlayOS backends explicitly ignore keyboard/mouse. A browser
   without address-bar typing, page keyboard input, pointer hover/click/scroll is not a
   browser. ADR-0013 already names keyboard/mouse as platform-API work; it is not built.
2. **WPE WebKit on musl is unproven and unpriced (BF-3).** Packages exist in Buildroot but
   the dependency closure (ICU, harfbuzz, fontconfig, libsoup3, GnuTLS/glib-networking,
   libwpe, wpebackend-fdo, fonts, optional GStreamer/ffmpeg) is large; rootfs growth, build
   time, runtime behavior and licenses must be measured before a browser sprint is scoped.
3. **Web-content sandbox decision (BF-4).** The kernel has seccomp and (non-user)
   namespaces but **`CONFIG_USER_NS` is off**; bubblewrap/xdg-dbus-proxy are not in the
   image. WPE's own sandbox (`BR2_PACKAGE_WPEWEBKIT_SANDBOX`) selects bubblewrap, which
   needs unprivileged user namespaces (or setuid, which PlayOS avoids). Either enable
   user namespaces with a `security-model.md` review/tests, or document that web content
   relies on the inherited PlayOS Landlock/seccomp + engine process isolation.
4. **Engine embedding / buffer sharing (Model A spike).** Exporting WPE's rendered buffers
   (`wpebackend-fdo` EGLImage/shm) into the PlayOS raylib/EGL render loop must be proven
   on host (session compositor) before committing to Model A; Model B (Cog on Wayland seat)
   is the fallback and requires ADR-0013 seat/input work.
5. **No hardware video decode (BF-8).** Software decode only; 1080p cost unmeasured; 4K/HDR
   out of scope.
6. **Netflix/DRM is a hard non-starter.** Widevine is proprietary, glibc-only,
   Google-licensed (L3 ~720p on generic Linux). Out of scope, not deferred.
7. **Single-app fullscreen model.** No window management, no multiple visible apps, no
   clipboard (`wl_data_device` absent), no inline IME/text-input protocol, no audio
   capture. These bound browser UX (tabs inside the app; copy/paste and inline IME as
   follow-ups; WebRTC/mic out of scope).

### Integration design (how a browser/media app fits the existing lifecycle)

The existing app lifecycle is reused almost unchanged; a browser is an ordinary PlayOS
app:

1. **Manifest:** no new required field. A browser is `com.playos.browser` with
   `executable` (`bin/browser`), `api_version`, `architecture`, `graphics`; shipped from
   `/usr/share/playos/games/com.playos.browser` (seeded to `/data/games`). Optional future
   metadata (`categories`/`media` for the shell Media screen, or `type`/`url` for web
   shortcuts) is additive and non-breaking (`additionalProperties: true`).
2. **Shell:** Library already lists any valid app; the Media tiles are placeholders
   (`screen_media.c`) — mapping a tile to an installed app id is a small, separate shell
   change (BF-5). No manifest-validator relaxation is needed for a normal executable app.
3. **Init:** unchanged launch path (ELF + sandbox + env + lifecycle pipe). No `type`
   exec branch is required for a native browser app; the `type`/`url`/`media_uri`
   extension is optional for future web-shortcut entries.
4. **Input:** controller/touch/OSK text through `libplayos` as today; **physical
   keyboard/mouse via BF-1**; the app converts `libplayos` events into engine events.
   No compositor keyboard forwarding or `zwp_text_input_v3` for Model A.
5. **Audio:** ALSA direct; the browser is the sole foreground PCM owner; pause on
   `BACKGROUND`/`SUSPEND`.
6. **Security:** ordinary game sandbox; web-content sandbox per BF-4.
7. **Dev/verify:** `playos session` (S135) with a session-profile build for the host loop;
   device profile (musl) for the Ally; `playos test`/`playos check`; host tests for BF-1
   and Landlock changes.

### What it would actually take (phased, after approval)

- **Phase 0 — spike (bounded, host-only/CI):** BF-3 build probe; Model A embed probe under
  `playos session`; BF-1 input prototype; BF-4 sandbox probe; BF-7 TLS/CA check; BF-8
  decode measurement. Stop after measurements.
- **Phase 1 — foundation:** BF-1 keyboard/mouse API (+ backends, tests, spec), BF-4
  sandbox decision and Landlock/kernel changes, BF-2 text bridge, BF-5 downloads/metadata,
  BF-6 session harness, BF-3 packaging merge. Each piece independently shippable.
- **Phase 2 — browser MVP:** PlayOS browser app (controller-first chrome, tabs, address
  bar, history/bookmarks, downloads list), WPE embedding, engine event mapping,
  lifecycle pause, settings, shipped-app packaging; no DRM, software video only if BF-8
  passes (otherwise audio-only/web without video in v1).
- **Phase 3 — optional:** media app integrations (Spotify/YouTube native clients),
  Store delivery/updates, clipboard/IME follow-ups, captive portal, codec coverage.

Only after Phase 1 is a browser implementation sprint a well-scoped app-plus-engine task
rather than a platform research project.

---

## Recommended De-Risking Spike (Bounded, Host-Only)

If ever funded, a single bounded spike would, in order:

1. **WPE build/packaging probe (BF-3):** enable the WPE WebKit stack in a Buildroot
   defconfig (no defconfig merge) and record musl build success/failure, dependency list,
   rootfs size delta, build time, license list, and the CA-trust path. **Stop if musl
   build fails or size is unacceptable.**
2. **Engine embed probe (Model A):** run a PlayOS session-profile app under `playos
   session` that embeds WPE (wpebackend-fdo exportable) and composites its buffer into
   the PlayOS render loop; confirm buffer sharing, first frame, input forwarding into the
   engine, and fps at 1280×720. **If infeasible, probe Model B (Cog on the Wayland seat)
   and record the ADR-0013 changes it would require.**
3. **Input probe (BF-1):** prototype libplayos keyboard/mouse evdev read + raylib
   `rcore_playos.c` mapping and drive a web text field / page scroll / click through the
   browser embed; measure reserved-button masking is preserved.
4. **Sandbox probe (BF-4):** test WPE sandboxing with the current kernel
   (`CONFIG_USER_NS` off) and with a trial `CONFIG_USER_NS=y` + bubblewrap; confirm
   Landlock/seccomp inheritance for WebProcess/NetworkProcess; record the security delta.
5. **Network/TLS/time probe (BF-7):** load an HTTPS page through WPE/libsoup3 with the
   image CA bundle, SNTP-synced clock, DNS; confirm certificate validation and document
   failure modes.
6. **Media/perf probe (BF-8):** measure 1080p software-decode CPU/thermal on the Ally
   (or host equivalent) for H.264/VP9/WebM; decide v1 video scope.
7. **Explicit stop:** no defconfig merge, no device integration, no Store publishing, no
   Netflix/DRM, no security-model change. The spike produces numbers and a go/no-go, not
   a shipped browser.

---

## Spike results (2026-12-31)

Executed on the development host (Intel i9-10900T, 10C/20T 1.9 GHz, 62 GB RAM, no GPU /
no Wayland — `/dev/dri` empty). The probe ran on an overlay copy of `output/ally` so the
existing build was untouched (restored after the probe). This is a **partial** execution:
steps 1, 4, 5, 6 produced data; steps 2 and 3 need hardware this host does not have.

### Step 1 — WPE WebKit musl Buildroot probe (BF-3): partial, no musl error seen

- Config: `playos_ally_defconfig` + `BR2_PACKAGE_WPEWEBKIT=y`, `WPEWEBKIT_MULTIMEDIA=y`,
  `BR2_PACKAGE_LIBSOUP3_SSL=y`, `dejavu`, `liberation`, `bubblewrap`, `xdg-dbus-proxy`,
  `libseccomp` (Buildroot `2026.11-518-gb13b064`, WPEWebKit 2.50.5, GCC 15.3 musl).
- **Dependency closure built cleanly for musl:** ICU 78.2, HarfBuzz 15.2.0, fontconfig
  2.17.1, libjpeg-turbo 3.2.1, libepoxy 1.5.10, libgcrypt 1.12.5, libsoup3 3.7.3,
  libtasn1 4.21.0, libxslt 1.1.45, libpsl, nghttp2, sqlite 3.55.0, libwpe 1.16.3,
  wpebackend-fdo 1.16.1, ffmpeg 9.1 + GStreamer 1.28.9 + gst1-plugins-base + gst1-libav
  (MULTIMEDIA), gnutls 3.8.14 + glib-networking 2.76.0 (via `LIBSOUP3_SSL`), host-ruby 4.0.10.
- **Two config pitfalls found:**
  1. `WPEWEBKIT` selects `webp` demux/mux sub-options, but an already-built `webp` package
     is not rebuilt by `olddefconfig` → WPE configure fails with
     `WebP (missing: _WebP_REQUIRED_LIBS_FOUND)` / `demux (required)` until
     `webp-dirclean` + `webp` rebuild (fresh CI builds are unaffected).
  2. `BR2_PACKAGE_WPEWEBKIT=y` alone gives **no HTTPS**: libsoup3 HTTPS is a separate
     `BR2_PACKAGE_LIBSOUP3_SSL=y` (selects glib-networking + GnuTLS). `olddefconfig` with
     only WPE leaves `# BR2_PACKAGE_GNUTLS is not set`. Any defconfig must set it.
- **WPEWebKit CMake configure passed** for musl x86_64 (ICU 78.2, HarfBuzz 15.2, JPEG 80,
  Epoxy 1.5.10, gcrypt, libtasn1, xkbcommon, libxml2, sqlite, WebP demux/mux all found).
- **Compile:** after 1 h 06 m of building on this host, ninja reached **4453/8305 targets
  (2206 C++ objects compiled), 0 errors** — JavaScriptCore done, WebCore unified sources in
  progress, `libWPEWebKit` not yet linked. Compilation speed was ~12 targets/min (unified
  WebCore sources ~1–2 GB RSS, 1+ min each on the 1.9 GHz T-class host); a full build is
  estimated at several hours here. **No musl-specific compile failure was observed up to
  2206 objects, but a full musl build+link is not proven — schedule a dedicated CI/stronger
  host build window (or longer background build) to finish it.**
- **Size (installed target delta before the WPEWebKit lib linked): 237 MB.** Largest:
  libavcodec 77.2 MB, libicudata 31.6 MB, libavfilter 22.2 MB, libavformat 18.1 MB,
  libswscale 6.6 MB, libicui18n 4.8 MB, libgnutls 2.3 MB, p11-kit, harfbuzz, sqlite3,
  GStreamer plugins. Baseline `rootfs.squashfs` is 81 MB; with `libWPEWebKit` (tens of MB)
  and fonts, expect **~300–350 MB uncompressed rootfs growth** unless the media stack or
  the browser is trimmed/moved to an on-demand package. `MULTIMEDIA` (ffmpeg/GStreamer) is
  the bulk; audio-only or a trimmed codec set is the lever.

### Step 5 — TLS / CA path (BF-7): verified

With `BR2_PACKAGE_LIBSOUP3_SSL=y`, GnuTLS 3.8.14 builds with Buildroot's
`--with-default-trust-store-file=/etc/ssl/certs/ca-certificates.crt` (the image already
ships the 180 KB bundle). A libsoup3 client compiled with the target musl cross-toolchain
and run in a chroot of the target rootfs returned:

```text
https://example.com/  -> HTTP 200 OK, peer-cert present (Cloudflare TLS Issuing ECC CA 3), tls_backend=GTlsBackendGnutls
https://wpewebkit.org/ -> HTTP 200, peer-cert present (Let's Encrypt YR1), tls_backend=GTlsBackendGnutls
```

**HTTPS with the image CA bundle works on musl**; no OpenSSL/GnuTLS path fix needed beyond
enabling `LIBSOUP3_SSL`.

### Step 4 — Sandbox (BF-4): analysis + host checks, decision still open

- Ally kernel (`output/ally/build/linux-7.4/.config`): `CONFIG_SECCOMP=y`,
  `CONFIG_SECCOMP_FILTER=y`, `CONFIG_NAMESPACES=y` (UTS/IPC/PID/NET),
  **`# CONFIG_USER_NS is not set`**, `CONFIG_SECURITY_LANDLOCK=y`.
- Game seccomp deny-list denies `unshare` (272) and `setns` (308) but **allows `clone` (56)
  and `clone3` (435) and does not inspect clone flags** (deny-list, default allow). With
  `CONFIG_USER_NS=y`, any sandboxed game could then create a user namespace via
  `clone(CLONE_NEWUSER|…)`; `clone3` takes a pointer so classic BPF cannot filter its
  flags (must deny `clone3` or allowlist it).
- WPE `BR2_PACKAGE_WPEWEBKIT_SANDBOX` selects `bubblewrap`, `xdg-dbus-proxy`, `libseccomp`;
  Buildroot's bubblewrap is not setuid — it needs unprivileged user namespaces.
- Host data point: Ubuntu 24.04 confines unprivileged userns via AppArmor
  (`apparmor_restrict_unprivileged_userns=1`; `unshare -Ur` fails writing uid_map even with
  `kernel.unprivileged_userns_clone=1`) — userns policy is host-specific and security-prone.
- **Recommendation:** default to **no new user namespaces for browser v1**: keep the
  inherited game Landlock + seccomp sandbox + engine process isolation; revisit WPE's
  bubblewrap sandbox only through a `security-model.md`/ADR change (kernel
  `CONFIG_USER_NS` + seccomp clone-flag filtering + tests).

### Step 6 — Decode reference (BF-8): host measurement

`ffmpeg` software decode, 1080p30 10 s test clip (testsrc2, H.264 high / VP9 realtime),
host i9-10900T (slower per-core than the Ally's Z1 Extreme):

| Codec | single-thread wall | single-thread CPU | 20-thread wall | 20-thread CPU |
|---|---|---|---|---|
| H.264 1080p30 (6 Mb/s) | 4.68 s (~2.1× realtime) | 3.81 s | 0.35 s | 3.63 s |
| VP9 1080p30 (3 Mb/s) | 3.50 s (~2.9× realtime) | 3.10 s | 0.57 s | 2.35 s |

1080p30 software decode fits with headroom on this class of CPU (1080p60 is borderline
single-thread, fine multithreaded); 4K/HDR stays out. Ally measurement remains parked
(device run, outside the host-only spike).

### Steps 2 & 3 — Engine embed (Model A) and input probe: not executed here

- **Embed probe:** blocked on this host — no GPU (`/dev/dri` empty), no Wayland desktop,
  host has no WPE WebKit packages, and the target musl build did not reach the
  `libWPEWebKit` link. Needs a GPU Wayland host (or a finished target build + device) for
  the `wpebackend-fdo` exportable-buffer → PlayOS render-loop probe.
- **Input probe (BF-1):** the host has no physical keyboard/mouse (`/proc/bus/input/devices`
  lists only power/sleep buttons and HDMI audio); `/dev/uinput` is root-only (passwordless
  sudo is available for a virtual-device test) and `/dev/input` is root:`input` with the
  developer not in the group. No new kernel/permission model is implied — the evdev read
  path is the same one the gamepad/touch backend already uses; the BF-1 sprint should build
  the API + backends + a uinput-driven host test.

### Go / No-Go

**Conditional GO** for Model A (PlayOS app embedding WPE WebKit):
dependencies, configure, TLS/CA and 2206 musl objects passed; remaining gates are cost and
hardware, not a contradiction:
1. finish the WPE musl build+link on a stronger host/CI job and record total time/size;
2. decide bundle vs on-demand delivery given ~300–350 MB uncompressed delta (multimedia is
   the bulk; audio-only/trimmed codecs is the lever);
3. decide the web-content sandbox posture (recommended: no userns in v1; extend seccomp if
   userns is ever enabled);
4. run the embed probe on a GPU Wayland host and the BF-1 input prototype (both parked);
5. Ally 1080p software-decode/thermal confirmation (device, parked).

---

## Scope

### In Scope (this sprint)

- This `Sprint-20.md` document: refreshed assessment, native-browser client model and
  foundation work packages (BF-1…BF-8), verdict, integration design, and bounded spike
  definition — **not** their execution.
- Reference updates in `post-mvp.md`, `roadmap.md` and `SUMMARY.md`.

### Explicitly Out of Scope / Not Planned

- Any `mpv`/`ffmpeg`/`librespot`/`spotifyd`/`WPE`/`Cog`/browser packaging or Buildroot
  defconfig change.
- Any `libplayos` keyboard/mouse API, Landlock/kernel change, or shell/Media-screen change.
- Netflix, Chromium/CEF/Electron, Widevine/EME, X11/Xwayland.
- Compositor keyboard forwarding, `zwp_text_input_v3`, clipboard/IME, audio service,
  hardware video decode.
- A "browser-based shell" or WebAssembly runtime replacing the PlayOS UI (never-planned).

---

## Required Repository Changes

| Repo | Required work |
|---|---|
| `playos-spec` | Refresh `Sprint-20.md` (assessment + native-browser foundation BF-1…BF-8); update `post-mvp.md`, `roadmap.md`, `SUMMARY.md` |
| *(none else)* | No implementation repositories change in this sprint |

---

## Expected Files and Directories

```text
playos-spec/src/sprints/Sprint-20.md   # UPDATE: refreshed assessment + native browser foundation
playos-spec/src/post-mvp.md            # UPDATE: Native Media & Native Browser section
playos-spec/src/sprints/roadmap.md     # UPDATE: Sprint 20 row/status
playos-spec/src/SUMMARY.md             # UPDATE: link title if renamed
```

---

## Agent Task Breakdown

### Task Status Grid

| Task ID | Task | Primary repo | Status | Notes / evidence |
|---|---|---|---|---|
| S20-T1 | Native-client feasibility (musl build, ALSA, Wayland attach, current platform facts) | `playos-spec` | done (2026-09; refreshed 2026-12-31) | ADR-0003, ADR-0007, `compositor.c`, defconfigs, Buildroot packages — refreshed facts below |
| S20-T2 | Integration design (launch/app model, sandbox, input, storage, audio, security) | `playos-spec` | done (2026-09; refreshed 2026-12-31) | `supervisor.c` game spawn, `landlock.c`, `screen_library.c`, `game-window-contract.md`, manifest schema |
| S20-T3 | YouTube Music app shape + browser risk | `playos-spec` | done (2026-09; refreshed 2026-12-31) | mpv IPC, yt-dlp/InnerTube, WPE/Cog risk, BF-1…BF-8 |
| S20-T4 | Bounded host-only de-risking spike definition | `playos-spec` | done (2026-09; refreshed 2026-12-31) | build probe, embed probe, input probe, sandbox probe, TLS/time probe, decode probe, explicit stop |
| S20-T5 | Refresh assessment against the 2026-12-31 codebase (sandbox, input, graphics, TLS/time, kernel, Buildroot, session profile) | `playos-spec` | done (2026-12-31) | "Review delta" + "Assessment Inputs" cite source files and Buildroot packages |
| S20-T6 | Native-browser client model, engine choice, foundation work packages BF-1…BF-8, spike updates | `playos-spec` | done (2026-12-31) | "Native Browser — client model and foundation" section |
| S20-T7 | Execute the bounded host-only de-risking spike (partial: steps 1, 4, 5, 6) | `playos-spec` | done (2026-12-31; steps 2/3 parked on hardware) | "Spike results (2026-12-31)": WPE deps+configure+2206 objects on musl, 237 MB target delta, HTTPS 200 via libsoup3/GnuTLS, sandbox/USER_NS findings, decode reference |

### S20-T1 — Native-client feasibility

- Confirm the recommended stack against current facts: WPE WebKit + wpebackend-fdo +
  libwpe + Cog are available in the pinned Buildroot (`BR2_PACKAGE_WPEWEBKIT` selects
  libsoup3, glib-networking/GnuTLS, ICU, harfbuzz, fontconfig, libepoxy, wpebackend-fdo …),
  `mpv`/`ffmpeg`/`gstreamer1`/fonts exist as packages, and **none** are enabled in any
  PlayOS defconfig.
- Record the current platform facts that changed since 2026-09 (sandbox landed, pointer/
  touch forwarding, OSK text broker, Mesa 26.3.2, OpenSSL/CA/time, kernel `USER_NS` off,
  no hardware decode) with citations.
- Flag WPE WebKit on musl as the highest packaging risk and point at BF-3.

**Done when:** the sprint records the recommended stack and the exact spike step that
validates musl buildability. **Done (2026-09; refreshed 2026-12-31).**

### S20-T2 — Integration design

- Confirm the launch path and manifest contract (`supervisor.c` game spawn; `screen_library.c`
  validation; `game-manifest-v1.json` `additionalProperties: true`; shipped-app seeding from
  `/usr/share/playos/games`).
- Confirm sandbox ordering/allowlist (`landlock.c`, `seccomp_filter.c`, `supervisor.c`) and
  what a browser would need beyond it (fonts, engine data, downloads — BF-4/BF-5).
- Confirm the compositor role/input/text model (`compositor.c` role classification and
  fullscreen sizing, `input.c` pointer/touch, `system_button.c` keyboard not forwarded,
  `text_input.c` playos_text_v1) and the platform API input surface (`playos_input.h`:
  controller/touch/text; no keyboard/mouse — BF-1).

**Done when:** the sprint records the non-breaking app model and the input/storage/
sandbox requirements with citations. **Done (2026-09; refreshed 2026-12-31).**

### S20-T3 — YouTube Music app shape + browser risk

- Keep Option A (thin Raylib wrapper driving `mpv` via `--input-ipc-server` + yt-dlp/
  InnerTube search) over Option B.
- Record the Native Browser as the riskiest item with the concrete blockers (keyboard/
  mouse API, WPE musl packaging/size, web-content sandbox, embedding buffer sharing,
  software decode) and mark it as an optional post-MVP spike, not a product commitment.
- Keep the browser recommendation a **PlayOS-native app embedding WPE WebKit** (Model A),
  with Cog/Wayland (Model B) as a fallback that requires amending ADR-0013.

**Done when:** the sprint states the YouTube Music recommendation, the native-browser
client model, and marks the browser as a foundation-gated item. **Done (2026-09; refreshed
2026-12-31).**

### S20-T4 — Bounded host-only de-risking spike definition

- Define the spike steps (WPE build probe → embed probe → input probe → sandbox probe →
  network/TLS/time probe → decode probe → explicit stop) and the pass/fail gates.
- Scope it strictly to **host-only / CI**, with **no** defconfig merge, **no** device
  integration, **no** security-model change, and **no** Netflix.
- State the condition under which it would *not* advance to device integration, and the
  fallback (Model B) if embedding fails.

**Done when:** the sprint records a bounded, stoppable spike definition and the default
recommendation to keep Netflix out of scope. **Done (2026-09; refreshed 2026-12-31).**

### S20-T5 — Refresh assessment against the 2026-12-31 codebase

- Verify every "Assessment Inputs" claim against the current repositories (no stale
  "sandbox not implemented" / "no input forwarding" / "GLES2 only" statements).
- Record the current image contents, Buildroot package availability, kernel sandbox
  options (`SECCOMP_FILTER`, `NAMESPACES`, `USER_NS` off), and the Sprint 135 session
  profile as the host dev loop.

**Done when:** the assessment inputs are accurate and cite current files/packages.
**Done (2026-12-31).**

### S20-T6 — Native-browser client model and foundation

- Define the native browser as a PlayOS-native app (Model A: SDK app embedding WPE WebKit)
  with Model B (Cog/Wayland) as fallback and Model C (Chromium/CEF/Electron) rejected.
- Enumerate foundation work packages BF-1…BF-8 (keyboard/mouse API, text bridge, WPE
  packaging on musl, sandbox decision, storage/downloads/metadata, session dev harness,
  TLS/time verification, decode measurement) with owners and exit criteria.
- Keep Netflix/Widevine and a browser-based shell explicitly out of scope.

**Done when:** the sprint contains the foundation table, the engine/client-model
recommendation, and an updated spike. **Done (2026-12-31).**

### S20-T7 — Execute the bounded host-only de-risking spike

- Ran steps 1, 4, 5, 6 on the development host (overlay-isolated Buildroot probe); steps 2
  and 3 are parked for a GPU/Wayland host with physical input.
- Recorded the measurements, the two Buildroot config pitfalls (`webp` demux rebuild;
  `LIBSOUP3_SSL` for HTTPS), the 237 MB deps-only target delta, the verified libsoup3/GnuTLS
  HTTPS path, the sandbox/USER_NS analysis and the decode reference.

**Done when:** the spike results and go/no-go are recorded in this sprint.
**Done 2026-12-31 (partial; embed/input probes parked).**

---

## Verification and Evidence

| Evidence | How it is produced |
|---|---|
| Assessment recorded | `Sprint-20.md` present with refreshed inputs, native-browser client model, foundation BF-1…BF-8, plus/minus, blockers, integration design, and verdict |
| Roadmap indexed | `SUMMARY.md`, `post-mvp.md`, and `roadmap.md` link the sprint with the updated title |
| Grounded analysis | Each input cites a source file, ADR, defconfig, Buildroot package, or kernel config fact verified 2026-12-31 |
| Link integrity | `mdbook build` passes; `tools/check-sprints.sh` passes |
| No implementation drift | No media/browser files, Buildroot/defconfig changes, kernel config changes, or shell/compositor/init changes are produced by this sprint |

---

## Acceptance Criteria

- [x] The assessment states a clear feasibility verdict with a plus/minus table
- [x] A recommended native-client stack (Spotify `librespot`, YouTube/YouTube Music
      `mpv`+`yt-dlp`, browser as a PlayOS-native app embedding `WPE WebKit` + `wpebackend-fdo`)
      is recorded
- [x] Netflix is explicitly documented as out of scope (Widevine + glibc + Google license)
- [x] YouTube Music is assessed as a PlayOS app with Option A recommended over Option B
- [x] The non-breaking app/launch model (normal PlayOS app, manifest, shipped seeding,
      sandbox, storage, lifecycle) is documented with current citations
- [x] The missing platform **keyboard/mouse** input API and the OSK text-entry path are
      recorded (ADR-0013 direction vs current `libplayos` surface)
- [x] The current compositor input model (pointer/touch forwarded, keyboard not forwarded,
      `playos_text_v1`, single fullscreen app role) is recorded
- [x] The Sprint 12 sandbox, TLS/time/network foundations, and missing Buildroot packages
      are recorded accurately
- [x] The Native Browser client models (A embedded SDK app recommended, B Cog/Wayland
      fallback, C rejected) and engine choice (WPE WebKit; WebKitGTK/Servo/Ladybird/
      Chromium rejected with reasons) are recorded
- [x] The foundation work packages BF-1…BF-8 (keyboard/mouse API, text bridge, WPE musl
      packaging, web-content sandbox decision incl. `CONFIG_USER_NS` off, storage/downloads,
      session dev harness, TLS/time verification, decode measurement) are defined with
      owners and gates
- [x] A bounded host-only de-risking spike is defined with an explicit stop and fallback
- [x] The bounded host-only spike executed (partial): WPE musl deps + configure + 2206 objects compiled, 237 MB target delta measured, libsoup3/GnuTLS HTTPS verified, sandbox/USER_NS and decode reference recorded; embed/input probes parked
- [x] `SUMMARY.md`, `post-mvp.md`, and `roadmap.md` are updated
- [x] `mdbook build` and `tools/check-sprints.sh` pass

---

## Handoff to Post-MVP

After this sprint:

- The "Spotify/YouTube/YouTube Music/browser?" question has a written answer and a
  recommended native-app strategy.
- A future **Native Browser** implementation has a solid foundation on paper: the
  recommended product/client model, engine choice, the exact platform gaps (BF-1 keyboard/
  mouse, BF-4 web-content sandbox, BF-3 WPE musl packaging, BF-8 decode measurement) and a
  bounded spike to settle them.
- Netflix remains fully out of scope; Chromium/CEF/Electron/X11/Xwayland and a
  browser-based shell remain never-planned.
- The locked decisions (musl-only, ALSA-only, no-D-Bus-for-apps) are preserved, not reopened.
- A future implementation sprint can pick up BF-1…BF-8 and the spike without re-deriving
  the assessment.

---

## Exit Gate

The assessment is refreshed, indexed, and link-verified; it concludes that a
controller-first native-app strategy (Spotify `librespot`, YouTube/YouTube Music
`mpv`+`yt-dlp`, and a **PlayOS-native browser app embedding WPE WebKit**) is viable as a
post-MVP direction **without** reopening the musl/ALSA ADRs, records the current platform
foundations and gaps (notably the missing keyboard/mouse API, unproven WPE-on-musl
packaging, the user-namespace sandbox decision and software decode), keeps Netflix out of
scope, and scopes an optional bounded host-only spike while leaving all device
integration unplanned.

*Previous: [Sprint 19](Sprint-19.md) | Next: [Sprint 21](Sprint-21.md)*
