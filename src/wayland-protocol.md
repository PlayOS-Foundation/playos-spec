# PlayOS Private Wayland Protocol Specification

> **Authoritative repository:** `playos-runtime/protocols/`  
> **Protocol name:** `playos_v1`  
> **Generated with:** `wayland-scanner`  
> **Cross-references:** [architecture.md](architecture.md) §9.3, [playos-compositor-spec.md](playos-compositor-spec.md)

---

## Overview

Standard Wayland protocols are used wherever possible. The private PlayOS protocol covers **only** console presentation and lifecycle concerns that have no standard equivalent.

**In-scope for this protocol:**
- Registering the trusted shell and overlay roles
- Surface readiness signals
- Foreground/background transition notifications
- PlayOS-specific output information
- Text entry (OSK) requests from the foreground client

**Out of scope (handled by control IPC, not Wayland):**
- Game installation and management
- Save data
- Networking
- System updates
- General process control

---

## Protocol File

Located at: `playos-runtime/protocols/playos-v1.xml`

```xml
<?xml version="1.0" encoding="UTF-8"?>
<protocol name="playos_v1">

  <copyright>
    Copyright © PlayOS contributors.
    SPDX-License-Identifier: MIT
  </copyright>

  <description summary="PlayOS private console compositor protocol">
    Private protocol between playos-compositor and trusted PlayOS clients.
    Not exposed to untrusted game clients.
  </description>

  <!-- ─────────────────────────────────────────────────────── -->
  <!-- playos_manager_v1                                        -->
  <!-- Global singleton — trusted clients bind this first      -->
  <!-- ─────────────────────────────────────────────────────── -->

  <interface name="playos_manager_v1" version="1">
    <description summary="PlayOS compositor management interface">
      Trusted clients bind this global to access PlayOS-specific compositor
      capabilities. Access is enforced by UNIX credentials (PLAYOS_TRUSTED_SHELL
      or PLAYOS_TRUSTED_OVERLAY environment variable check at connection time).
    </description>

    <!-- Role registration -->
    <request name="register_shell">
      <description summary="Identify this client as the trusted shell"/>
    </request>

    <request name="register_overlay">
      <description summary="Identify this client as the trusted overlay"/>
    </request>

    <!-- Compositor state events -->
    <event name="compositor_state_changed">
      <description summary="Compositor lifecycle state changed"/>
      <arg name="state" type="uint" summary="playos_compositor_state enum value"/>
    </event>

    <!-- Enumerations -->
    <enum name="compositor_state">
      <entry name="shell_foreground"                        value="0"/>
      <entry name="game_starting"                           value="1"/>
      <entry name="game_foreground"                         value="2"/>
      <entry name="playos_ui_foreground_with_game_background" value="3"/>
      <entry name="terminating_game"                        value="4"/>
    </enum>

    <enum name="error">
      <entry name="role_already_taken"  value="0" summary="Another client already holds this role"/>
      <entry name="permission_denied"   value="1" summary="Client is not trusted"/>
    </enum>
  </interface>

  <!-- ─────────────────────────────────────────────────────── -->
  <!-- playos_shell_v1                                          -->
  <!-- Interface given to the registered trusted shell          -->
  <!-- ─────────────────────────────────────────────────────── -->

  <interface name="playos_shell_v1" version="1">
    <description summary="Interface for the trusted PlayOS shell"/>

    <!-- Shell → compositor -->
    <request name="set_surface">
      <description summary="Associate a wl_surface as the shell surface"/>
      <arg name="surface" type="object" interface="wl_surface"/>
    </request>

    <request name="surface_ready">
      <description summary="Shell has rendered its first frame and is ready to display"/>
    </request>

    <!-- Compositor → shell -->
    <event name="lifecycle_event">
      <description summary="Lifecycle event for the shell"/>
      <arg name="event" type="uint" summary="playos_lifecycle_event enum value"/>
    </event>

    <event name="game_launched">
      <description summary="A game process has been spawned"/>
      <arg name="game_id" type="string"/>
    </event>

    <event name="game_exited">
      <description summary="The active game exited or crashed"/>
      <arg name="game_id"   type="string"/>
      <arg name="exit_code" type="int"/>
      <arg name="crashed"   type="uint" summary="1 if abnormal exit"/>
    </event>

    <enum name="playos_lifecycle_event">
      <entry name="foreground" value="1"/>
      <entry name="background" value="2"/>
      <entry name="suspend"    value="3"/>
      <entry name="resume"     value="4"/>
      <entry name="terminate"  value="5"/>
    </enum>
  </interface>

  <!-- ─────────────────────────────────────────────────────── -->
  <!-- playos_overlay_v1                                        -->
  <!-- Interface given to the registered trusted overlay        -->
  <!-- ─────────────────────────────────────────────────────── -->

  <interface name="playos_overlay_v1" version="2">
    <description summary="Interface for the trusted PlayOS overlay"/>

    <!-- Overlay → compositor -->
    <request name="set_surface">
      <description summary="Associate a wl_surface as the overlay surface"/>
      <arg name="surface" type="object" interface="wl_surface"/>
    </request>

    <request name="surface_ready">
      <description summary="Overlay has rendered and is ready to display"/>
    </request>

    <request name="request_dismiss">
      <description summary="Overlay requests to be hidden (e.g. user pressed Resume)"/>
    </request>

    <!-- Compositor → overlay -->
    <event name="about_to_show">
      <description summary="Compositor is about to map the overlay; overlay should prepare its frame"/>
    </event>

    <event name="about_to_hide">
      <description summary="Compositor is about to unmap the overlay"/>
    </event>

    <event name="output_info">
      <description summary="Current output dimensions for overlay layout"/>
      <arg name="width"        type="int"/>
      <arg name="height"       type="int"/>
      <arg name="refresh_mhz" type="uint" summary="Refresh rate in mHz, e.g. 60000 = 60Hz"/>
      <arg name="scale_100"   type="uint" summary="Scale factor × 100, e.g. 100 = 1.0×"/>
    </event>

    <!-- Sprint 17 (v2): OSK edit-buffer updates. The overlay owns the buffer and
         publishes every change and the final commit; the compositor relays them
         to the requester and nowhere else. -->
    <request name="osk_changed" since="2">
      <description summary="OSK edit buffer changed"/>
      <arg name="text" type="string"/>
    </request>

    <request name="osk_commit" since="2">
      <description summary="OSK committed the text (Enter/done)"/>
      <arg name="text" type="string"/>
    </request>

    <request name="osk_cancel" since="2">
      <description summary="OSK was dismissed without committing"/>
    </request>

    <!-- Sprint 17: the compositor asks the overlay to raise its OSK (v2). This is
         how the keyboard appears above a foreground game or the shell. -->
    <event name="osk_show" since="2">
      <description summary="Raise the on-screen keyboard"/>
      <arg name="prompt"  type="string"/>
      <arg name="max_len" type="uint"/>
      <arg name="masked"  type="uint" summary="1 = render as dots, 0 = plain"/>
    </event>

    <event name="osk_hide" since="2">
      <description summary="Dismiss the on-screen keyboard"/>
    </event>
  </interface>

  <!-- ─────────────────────────────────────────────────────── -->
  <!-- playos_text_v1                                           -->
  <!-- Global for any client that needs text entry (v1)         -->
  <!-- ─────────────────────────────────────────────────────── -->

  <interface name="playos_text_v1" version="1">
    <description summary="Text-entry request interface (OSK)">
      Bound by any first-party client that needs text. The compositor accepts
      request_text only from the foreground game or the shell (matched by the
      connection's pid via wl_client_get_credentials), then raises the overlay
      OSK. Only the committed string is returned, to the requester.
    </description>

    <request name="request_text">
      <description summary="Ask the overlay to raise the OSK for this client"/>
      <arg name="prompt"  type="string"/>
      <arg name="max_len" type="uint"/>
      <arg name="masked"  type="uint" summary="1 = render as dots, 0 = plain"/>
    </request>

    <request name="dismiss">
      <description summary="Requester aborts the request (e.g. field lost focus)"/>
    </request>

    <event name="changed">
      <description summary="Edit buffer changed; the requester mirrors it"/>
      <arg name="text" type="string"/>
    </event>

    <event name="committed">
      <description summary="Text committed; the request is over"/>
      <arg name="text" type="string"/>
    </event>

    <event name="cancelled">
      <description summary="Request dismissed without a commit"/>
    </event>
  </interface>

</protocol>
```

---

## Client Trust Model

The compositor enforces trust per request, not through Wayland protocol negotiation:

| Client type | Trust check | Interfaces available |
|---|---|---|
| Trusted shell | claims `register_shell` (first client wins) | `playos_manager_v1`, `playos_shell_v1`, `playos_text_v1`, standard Wayland |
| Trusted overlay | claims `register_overlay` (first client wins) | `playos_manager_v1`, `playos_overlay_v1`, standard Wayland |
| First-party client (game/app) | none at bind time | `playos_text_v1`, standard Wayland (`wl_compositor`, `wl_seat`, `xdg_wm_base`) |

- `register_shell` / `register_overlay` accept only the first client to claim each role; a
  second claim is rejected with `role_already_taken`.

Game windows use standard Wayland (`wl_compositor` + `xdg_wm_base`), not this private
protocol; see the normative [game-window-contract.md](game-window-contract.md) for the
surface, first-frame, lifecycle and input rules a game must follow.
- Every `playos_overlay_v1` request checks the calling client against the registered overlay.
- `playos_text_v1` is deliberately bindable by any client (a game needs it), but
  `request_text` is accepted only when the connection's pid matches the **foreground game**
  or the **shell** (`wl_client_get_credentials`), so a background client cannot steal the
  keyboard or the focus. Only the committed string is returned, to the requester.

---

## Standard Protocols Exposed to All Clients

```
wl_compositor          surface creation
wl_shm                 shared memory buffers
wl_seat                keyboard, pointer, touch input
xdg_wm_base            toplevel and popup surfaces
wp_presentation        presentation timing (optional, for frame pacing)
```

---

## Standard Protocols Withheld from Games

```
zwp_linux_dmabuf_v1    (games use EGL/Wayland via Raylib, not raw dmabuf)
wlr_output_management  (display configuration is compositor-only)
wlr_layer_shell        (layer surfaces are compositor-policy territory)
wlr_screencopy         (no screen capture by games)
wp_drm_lease           (no DRM access by games)
```

---

## Build Integration

```makefile
# In playos-runtime/Makefile or CMakeLists.txt:
wayland-scanner client-header protocols/playos-v1.xml > gen/playos-v1-client.h
wayland-scanner server-header protocols/playos-v1.xml > gen/playos-v1-server.h
wayland-scanner private-code  protocols/playos-v1.xml > gen/playos-v1.c
```

Both `playos-compositor` (server-side) and trusted client libraries (client-side) link against the generated code.

---

## Versioning

Protocol interfaces are versioned with the `version` attribute in the XML. Bumping a version requires:
1. Adding a new `<event>` or `<request>` (never removing existing ones)
2. Incrementing `version` in the `<interface>` element
3. Updating the version bind check in compositor and client code
4. Adding a CHANGELOG entry to `playos-runtime`
