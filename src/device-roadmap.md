# PlayOS Device Market and Support Roadmap

> **Status:** research/roadmap — 2027-01-02 (market snapshot Jan 2027; value-based
> prioritisation added 2027-01-02). Companion to
> [Supported Hardware Matrix](hardware-matrix.md), [Device Profiles](device-profiles.md) and
> [Sprint 157](sprints/Sprint-157.md) (tiered registry + porting kit + certification).
> This document is strategy and prioritisation; the executable work packages are S157 and
> the follow-up sprints named per wave.

## 1. Purpose and scope

PlayOS supports **x86_64 gaming PCs that behave like a console**: handheld gaming PCs,
console-form-factor desktop PCs, and (later) gaming PCs with discrete GPUs. This roadmap
answers three questions:

1. **What devices exist** in the market (January 2027) that PlayOS could support.
2. **How much work** each device family is, given the existing ROG Ally bring-up, the
   device-profile contract (S86–S89) and the Linux kernel 7.4 / Mesa stack PlayOS already
   ships.
3. **In what order** PlayOS should target them, and what hardware/evidence each wave needs.

**Out of scope / not supported:** ARM/Android handhelds (Snapdragon G-series, Dimensity,
Ayaneo Pocket/KONKR, AYN Odin/Thor, Retroid, Razer Edge, Logitech G Cloud), phones,
dedicated consoles (Switch, PS5, Xbox consoles) and VR hardware (Valve Steam Frame).
PlayOS is x86_64 only and boots from its own UEFI payload. The ARM market was evaluated
on 2027-01-02 — see §2.3 for the facts, the porting cost and the re-open triggers.

---

## 2. Market snapshot (January 2027)

### 2.1 What the market looks like

- **The handheld PC market fragmented into SoC families, not one architecture.** The
  dominant x86 platforms in 2026/2027 are AMD (Z1 Extreme → Z2 Go/Z2 Extreme → Ryzen AI 9
  HX 370 → Ryzen AI Max+ 395 "Strix Halo"), Intel (Core Ultra 1st/2nd gen → Intel
  **Arc G3 / Arc G3 Extreme** in late 2026) and Valve's Steam Deck APU (AMD "Van Gogh").
- **2026 pushed upmarket.** New flagships: ROG Xbox Ally X20 (Dec 2026, OLED + TMR sticks,
  $1,299), Acer Predator Atlas 8 / Atlas 8 Extreme (Oct 2026, Intel Arc G3, £999–£1,499),
  Lenovo Legion Go 2 (up to $1,999, SteamOS version June 2026), MSI Claw 8 EX AI+
  (Computex 2026), OneXPlayer 3 (Intel Arc G3 Extreme), GPD Win Max 3 (Ryzen AI Max+ 395,
  9.06" 165 Hz), Legion Go Beam (cheaper Lenovo, Nov 2026). Entry prices are rising while
  affordable previous-gen devices (ROG Ally, Legion Go S, Legion Go, MSI Claw A8, Ayaneo
  and GPD 7840U/8840U units) stay in the channel.
- **The OS is the battleground.** Every device ships Windows 11, but Linux handhelds are
  now a real market: SteamOS runs on Steam Deck and is licensed on Legion Go S and
  Legion Go 2 (June 2026); Valve's **Steam Machine** console PC launched June 2026; the
  community distro Bazzite reported **over 100,000 weekly active devices** (Oct 2026) with
  device support often ahead of SteamOS; CachyOS and Debian (a new Debian Gaming Hardware
  Team, Nov 2026) are also targeting handhelds. Linux kernel 7.4 (Dec 2026) — the kernel
  PlayOS already ships — lands more handheld work and AMD HDMI 2.1 by default.
- **Steam Deck 2 is not out.** Valve says it is close (mid-2026), press reports point to
  a 2027/2028 window (Zen 6/RDNA 5 class). It is a watchlist device, not a 2027 target.
- **Console-like UI is proven demand, but every Linux option is Steam-first.** SteamOS,
  Bazzite, CachyOS and ChimeraOS are launchers around the Steam client. PlayOS's position
  — a **console OS with its own controller-first shell, sandboxed games, A/B rollback, a
  built-in Store and PlayOSUniverse** — is a different, complementary proposition: it is
  the only option that treats the device as a console rather than a desktop with a
  launcher. That is the pitch for both players and OEMs.

### 2.2 Strategic reads for PlayOS

1. **Amdahl's law is hardware reuse, not device count.** Kernel/Mesa work is shared per
   SoC family (`amdgpu`/RDNA2–3.5, `xe`/Arc, `i915`); per-device work is vendor EC/WMI,
   audio codec/amp quirks, input mapping, power/TDP tables and suspend — which is exactly
   what the S86–S89 device-profile contract and S157 registry already model.
2. **What PlayOS already did for the ROG Ally transfers to the whole ASUS Xbox Ally
   family** (same vendor EC/WMI, same button semantics, same codec family, same Wi-Fi
   vendor). The 2025–2026 ASUS devices are the largest new cohort and the cheapest win.
3. **SteamOS-licensed devices are the easiest ports** because Valve/Lenovo did the
   hardware enablement upstream (Legion Go S, Legion Go 2). Linux kernel/Mesa support is
   already in 7.4 + Mesa 26.x.
4. **The boutique AMD market (Ayaneo, GPD, OneXPlayer, AOKZOE, Zotac) is large but
   fragmented**: many models, varying EC/audio/Wi-Fi, small support teams. Treat it as a
   **community-tier** programme with a generic AMD image + DMI auto-detection + community
   profiles, not as individual first-party ports.
5. **Intel is the next big platform.** MSI Claw (Meteor Lake/Lunar Lake) and the 2026
   Arc G3 devices (Acer Predator Atlas 8, OneXPlayer 3, MSI Claw 8 EX AI+) need the Intel
   graphics/audio path that PlayOS's Intel PC target (S13) already starts. This is a
   platform bring-up, then per-device profiles.
6. **Discrete-GPU PCs are the second market** (PlayOS's "Intel PCs with AMD and NVIDIA
   GPUs" promise, Steam Machine-class console PCs, mini PCs). NVIDIA remains the largest
   gap: PlayOS currently binds no NVIDIA driver and has no NVIDIA acceleration path.
7. **Certification is the monetisation/brand lever** (S154/S155/S157): users install
   PlayOS on any device for free; an OEM agreement and the Verified/Certified marks are
   what official vendor support buys. Start conversations with the vendors whose hardware
   is closest to certified (ASUS, Lenovo, MSI, Acer, Valve) once S155/S157 are approved.

### 2.3 ARM handhelds and Windows-on-Arm — evaluated, not a 2027 target

**Question:** is there a substantial established ARM market PlayOS could support?
**Answer: yes in units, no in addressable terms today** — ARM handheld volume is real,
but it is an Android/embedded market with no PC boot path, and the ARM-Linux-console
segment is only emerging (driven by Valve, not by open hardware).

**What exists (Jan 2027):**

- **Android retro/emulation handhelds — large volume, low price.** Anbernic, Retroid
  (Pocket 6, Pocket Flip 3 at $289, dual-screen Pocket Duo), AYN (Odin 3, Thor dual-screen),
  Powkiddy, TrimUI, Miyoo, Ayaneo Pocket S2 and Konkr FIT, ARC X1 (Snapdragon G2 Gen 2 at
  $307) — Snapdragon G2/G3 Gen 2/3, Dimensity/Helio SoCs. Ships Android with locked
  bootloaders, vendor Android firmware and proprietary Adreno/Mali GPU blobs; no
  UEFI/ACPI PC boot path and no free OS replacement path. The segment is also under
  piracy/regulatory pressure (ESA flagged Anbernic in Oct 2026).
- **SteamOS on Arm — new in 2026, Valve-driven.** Valve's Steam Frame (VR, shipped Sep
  2026) runs **SteamOS on Arm**; within days modders booted SteamOS ARM on Snapdragon
  Android handhelds (AYANEO Pocket S2, Konkr FIT — SteamOS 3.8.28 added gamepad support,
  explicitly "not full OS compatibility"), and **Armada OS** (Dec 2026) brings a
  SteamOS-like experience to Android handhelds. Proton's ARM64 work (Wine Mono ARM64, Dec
  2026) is starting. This proves ARM Linux handhelds are coming — but as a Valve/SteamOS
  ecosystem, on locked Android hardware, not an open PC platform.
- **Windows-on-Arm PCs — real platform, wrong form factor.** Snapdragon X2 Elite laptops
  and Nvidia's **RTX Spark** (Oct–Dec 2026) make ARM Windows laptops credible, but x86
  compatibility gaps remain, there is no ARM handheld PC in volume, and Qualcomm has only
  said it is not ruling out a Snapdragon X2 handheld (Sep 2026).
- **ARM SBCs/mini-PCs** (Raspberry Pi 5, RK3588 boards) run Linux and UEFI/U-Boot but are
  not gaming-class console hardware.

**What PlayOS would need for an ARM64 port:** an aarch64 port of the whole stack (kernel,
static `playos-init`, compositor/wlroots, Raylib, Mesa, SDL3, `libplayos`), an ARM boot
path (arm64 UEFI/device-tree; most Android handhelds have neither), mainline GPU support
for Adreno/Mali/Qualcomm X2, per-arch Store packages and SDK toolchain (the manifest
`architecture` field already allows `aarch64`, but `package-format.md` pins `x86_64`), an
x86_64→ARM translation story for the existing PC gamer catalog (FEX/Box64/Proton-ARM, with
compatibility/perf caveats), and OEM bootloader-unlock cooperation. That is a multi-quarter
platform project larger than the entire x86 device programme (rough order 15–25+ sprints
before a credible ARM64 release), with a much thinner Store/SDK catalog.

**Decision (2027-01-02):** keep ARM out of the 2027 roadmap and spend the device budget on
x86 waves W0–W5. Re-open the question only if one of these triggers fires:

1. an **ARM handheld PC with open UEFI/ACPI boot and mainline GPU support** ships in volume;
2. the **SteamOS-on-Arm / Armada ecosystem** stabilises enough that an ARM64 PlayOS
   (shell + Store + SDK) could reuse its kernel/GPU enablement;
3. a **Store/SDK business case** for ARM emerges (e.g. PlayOS games/SDK demanded on ARMs
   by publishers or an OEM offers an ARM handheld partnership — S157 Certified).

A cheap first step, if the owner wants signal before a commitment, is a **1–2 sprint
feasibility spike** (arm64 build of the shell/SDK samples on an SBC or an ARM handheld
running an unlocked mainline kernel, no Store/translation) — not a device-support wave.

---

## 3. PlayOS support baseline (what exists today)

| Area | Today | Notes |
|---|---|---|
| Reference device | **ASUS ROG Ally (2023)** — validated since Sprints 0–12 | AMD Z1 Extreme, amdgpu, ALC294+CS35L41, ASUS EC/WMI, 7" 1080p 120 Hz |
| Second target | **ASUS ZenBook UX530** (Intel HD 620 + NVIDIA dGPU unbound) | `playos_intel_pc_defconfig` builds in CI; on-device validation pending (S13) |
| Dev/CI | QEMU x86_64 + OVMF; emulator profile | no hardware dependency |
| Kernel / graphics | **Linux kernel 7.4**, Mesa (radeonsi/iris), wlroots 0.20, Raylib 6.0 | kernel 7.4 landed Dec 2026 upstream with more handheld support |
| Device metadata | `device-profile.toml` v1 (S86), runtime loader/API (S88), consumers/quirks (S89) | capabilities: touch, brightness, battery, battery-limit, TDP, panel-overdrive, BT, haptics, hotplug, gyro(reserved), firmware_profile, suspend_s0i3 |
| Device support status | [Supported Hardware Matrix](hardware-matrix.md) last updated 2026-08-24 (Sprint 13) | needs refresh as waves land |
| Device builds | `playos_ally_defconfig`, `playos_ally_production_defconfig`, `playos_intel_pc_defconfig`, `playos_qemu_x86_64_defconfig`, `playos_emulator_defconfig` | one defconfig per family; device profiles are runtime metadata |
| Registry / tiers / conformance | **Sprint 157 specified** (Community / PlayOS Verified / PlayOS Certified; `playos device check`) | not implemented yet — the vehicle for every wave below |
| Device lab | ROG Ally (primary), ZenBook UX530, ROG Ally at `192.168.0.115` via dev MCP | additional units need buying/borrowing (see §7) |

**Support definition (what "PlayOS supports device X" means):** boots to the shell from
the PlayOS EFI payload; display, brightness, audio, Wi-Fi, Bluetooth, input (controller,
overlay/reserved buttons, touch, haptics where present), battery/TDP/charge-limit, sleep-
wake and game launch/sandbox all work; a `device-profile.toml` exists, validates and is
exported into the image; `playos device check` records conformance evidence; the device is
listed in the S157 registry at its honest tier.

---

## 4. Device inventory (x86_64)

Legend — **SoC** = APU/CPU family; **PlayOS delta** = work beyond a device profile;
**Wave / tier**: W0–W5 as in §6, **W-P** = continuous parallel community track; *C* =
community-support target, *V* = PlayOS
Verified target, *Cert* = PlayOS Certified candidate (OEM-gated). Specs are as published
by vendors/press at Jan 2027; confirm at bring-up where marked *TBC*.

### 4.1 ASUS / ROG / Xbox Ally family (AMD; Wave 0 — highest reuse)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **ASUS ROG Ally RC71L (2023)** | Ryzen Z1 Extreme / Z1 · RDNA3 12 CU (Z1: 4) | 16 GB · 7" 1080p 120 Hz IPS · 40 Wh | reference device done (EC/WMI, ALC294+CS35L41, MT7922/AX210, xpad, TDP/battery limit/suspend) | **W0 · V (evidence pending S157-T5)** |
| **ASUS ROG Ally X RC72LA (2024)** | Z1 Extreme · RDNA3 12 CU | 24 GB LPDDR5X-7500 · 7" 1080p 120 Hz · 80 Wh, M.2 2280 | DMI ID + battery/TDP tables/EC differences (same vendor stack); likely a profile-only delta with one kernel quirk pass | **W0 · V** |
| **ASUS ROG Xbox Ally (2025)** | Ryzen Z2 A (Zen2 4c/8t + RDNA2 8 CU) · entry tier | 16 GB LPDDR5 · 7" 1080p 120 Hz · 60 Wh | ASUS EC/WMI reuse; different APU (RDNA2/`amdgpu` already); Z2 A package/PMF table; Xbox button layout aliases; audio codec check | **W0 · V** |
| **ASUS ROG Xbox Ally X (2025)** | Ryzen AI Z2 Extreme (Zen5 + RDNA3.5 16 CU) | 24 GB LPDDR5X · 7" 1080p 120 Hz · 80 Wh | new APU support (kernel 7.4/Mesa ok per ecosystem), PMF/TDP tables, Xbox layout aliases, audio/Wi-Fi check | **W0 · V · Cert candidate** |
| **ASUS ROG Xbox Ally X20 (2026)** | Z2 Extreme class (same performance class as Ally X per reviews; *APU/OLED panel TBC*) | 24 GB+ · **OLED** (larger) · ~same battery · TMR sticks | OLED panel + HDR/VRR path, new DMI/EC, TMR-stick deadzones in profile, firmware | **W0 · V** |
| *ASUS ROG Flow Z13 (2025)* | Ryzen AI Max+ 395 (Strix Halo) tablet | 13" LPDDR5X | not a handheld — desktop/tablet path | W-P/watchlist · C |

### 4.2 Lenovo Legion Go family (AMD; Wave 1 — SteamOS-validated hardware)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **Lenovo Legion Go (2023)** | Z1 Extreme / Z1 · RDNA3 12 CU | 16 GB LPDDR5X · 8.8" 2560×1600 144 Hz · 49.2 Wh · detachable controllers + trackpad | Lenovo WMI/EC (TDP, fan, charge limit), detachable-controller input model (side controllers, FPS mode), trackpad, 144 Hz/1600p mode, audio codec | **W1 · V** |
| **Lenovo Legion Go S (2025)** | Z2 Go (SteamOS SKU) / Z1 Extreme (Windows SKU) | 16–32 GB · 8" 1200p 120 Hz · 55.5 Wh | SteamOS-certified hardware → upstream kernel support; Lenovo WMI/TDP, audio, Wi-Fi; Z2 Go APU table | **W1 · V · Cert candidate** |
| **Lenovo Legion Go 2 (2025/2026)** | Ryzen Z2 Extreme · RDNA3.5 16 CU | 32 GB LPDDR5X · 8.8" OLED 144 Hz VRR · 74 Wh | Z2 Extreme reuse from Ally X, Lenovo WMI + OLED/VRR panel, audio, suspend quirks; **SteamOS version Jun 2026** → upstream-friendly | **W1 · V · Cert candidate** |
| **Lenovo Legion Go Beam (2026, announced Nov 2026)** | *TBC* (simpler/cheaper Lenovo handheld) | *TBC* | expect Legion Go S-class internals; add when specs/reviews land | W2 watchlist · C/V |

### 4.3 MSI Claw family (Intel + AMD; Wave 1 AMD / Wave 4 Intel)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **MSI Claw A8 (2025/2026)** | Ryzen Z2 Extreme · RDNA3.5 16 CU | 24 GB · 8" 1200p 120 Hz · 80 Wh | Z2 Extreme reuse; MSI EC/WMI (TDP/fan/charge), audio, Wi-Fi, button aliases | **W2 · V** |
| **MSI Claw 8 AI+ (2025)** | Core Ultra 7 258V (Lunar Lake) · Arc 140V (Xe2, 8 Xe cores) | 32 GB LPDDR5X · 8" 1200p 120 Hz VRR · 80 Wh | Intel platform path: `xe` DRM, Mesa Xe2, Intel SOF audio, Intel Wi-Fi 7, MSI WMI, Thunderbolt 4 | **W4 · V** |
| **MSI Claw 7 AI+ (2025)** | Core Ultra 7 258V | 16/32 GB · 7" 1080p 120 Hz | same as Claw 8 AI+ (profile delta) | **W4 · C/V** |
| **MSI Claw A1M (2024)** | Core Ultra 5 135H / 7 155H (Meteor Lake) · Arc Alchemist 8 Xe | 16 GB LPDDR5-6400 · 7" 1080p 120 Hz · 53 Wh | older Intel path (`i915` vs `xe`), Meteor Lake graphics, SOF audio, Killer BE1750 Wi-Fi 7 | **W4 · C** (low priority) |
| **MSI Claw 8 EX AI+ (2026, Computex)** | *Intel Arc G3 Extreme TBC* / Lunar Lake refresh | 8" · *TBC* | Intel W4 platform + new WMI/EC | **W4 · V** |

### 4.4 Acer handhelds (AMD Wave 1 / Intel Wave 4)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **Acer Nitro Blaze 7 (2024)** | Ryzen 7 8840HS · RDNA3 12 CU | 16 GB · 7" 1080p 144 Hz | 8840U-class + Acer WMI/EC + audio/Wi-Fi quirks | **W2 · C** |
| **Acer Nitro Blaze 8 / Blaze 11 (2025)** | Ryzen Z2 Extreme (Blaze 8) / 8840HS-or-Z2E (Blaze 11, *TBC*) | 8.8" 1600p 144 Hz / 10.95" 2560×1600 120 Hz | Acer WMI + big-display scaling (shell uses fractions), audio, input | **W2 · V (8), C (11)** |
| **Acer Predator Atlas 8 / Atlas 8 Extreme (Oct 2026)** | **Intel Arc G3 / Arc G3 Extreme** | 16–32 GB · 8" · 60/80 Wh · TMR sticks · dual-mode triggers | new Intel handheld platform: `xe` (Arc G3), Mesa 26.x, Intel audio/Wi-Fi, Acer WMI, TMR stick profile, dual-mode trigger mapping | **W4 · V** |

### 4.5 Valve (Wave 5 — community-first, distinct OS baseline)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **Steam Deck LCD (2022)** | "Aerith" Zen2 4c/8t + RDNA2 8 CU | 16 GB LPDDR5 · 7" 1280×800 60 Hz · 40 Wh | amdgpu RDNA2, `hid-steam` controller, panel/backlight, fan/thermal, Wi-Fi; no SteamOS stack | **W3 · C** |
| **Steam Deck OLED (2023)** | "Sephiroth" 6 nm | 16 GB LPDDR5X · 7.4" 1280×800 90 Hz HDR OLED · 50 Wh · Wi-Fi 6E | OLED/HDR + 90 Hz mode, Wi-Fi 6E, `hid-steam` | **W3 · C** |
| **Steam Machine (Valve, Jun 2026)** | AMD Zen 4 6c + RDNA3 dGPU, SteamOS | console desktop form factor | discrete-AMD desktop path (see W5/§4.7), no handheld battery/TDP/EC | W5 · C/V |
| *Steam Deck 2* (not released; rumoured Zen 6/RDNA 5, 2027–2028) | — | — | watchlist; add when shipping | watchlist |
| *Steam Frame (VR, Dec 2026)* | — | — | out of scope (VR) | out |

### 4.6 Boutique AMD handhelds (Wave 2 — community programme)

Many models, one shared platform (AMD 6800U/7840U/8840U/8840HS → HX 370 → AI Max+ 395),
varying EC/audio/Wi-Fi and mostly unvalidated by PlayOS. The **generic AMD handheld image
+ DMI detection + community device profiles** is the strategy; each device below is a
profile + quirk entry, not a bespoke port. Representative models (not exhaustive — the S157
registry is the canonical list):

| Family / vendor | Representative devices (year) | SoC / GPU | Wave / tier |
|---|---|---|---|
| **Ayaneo** | Ayaneo 2/2S (2022–23, 6800U/7840U), Geek/Geek 1S (2023), Air/Air Plus/Air 1S (2022–23, 5560U–7840U), Slide (2023, 7840U), Flip DS/Flip KB (2024, 7840U dual-screen/clamshell), Kun (2023–24, 7840U/HX 370), Next Lite (2024, 4500U budget), **Ayaneo 3 (2024–25, Ryzen AI 9 HX 370, modular controllers, HDR OLED)**, Next 2 (*TBC*) | RDNA2/RDNA3/RDNA3.5 | **W-P · C** (Ayaneo 3: W-P · V candidate) |
| **GPD** | Win 4 (2023, 6800U/7840U), Win Mini (2023–24, 7840U/8840U clamshell), Win Max 2 (2024, 8840U 10.1"), **Win 5 (2025–26, Ryzen AI Max+ 395)**, **Win Max 3 (Jul 2026, Ryzen AI Max+ 395/388, 9.06" 165 Hz)** | RDNA2/RDNA3/RDNA3.5/Strix Halo | **W-P · C** (Win 5/Max 3: W-P · C/V) |
| **OneXPlayer / One-Netbook** | OneXPlayer 2/2 Pro (2023, 6800U/7840U 8.4"), X1 (2024, 8840U/155H 10.95"), X1 Mini (2024, 8840U), F1 / F1 Pro (2024–25, 8840U/HX 370 OLED), X1 Pro (2025, HX 370), G1 (2025, mini laptop), **OneXFly Apex (2026, high-power Strix Halo-class)**, **OneXPlayer 3 (Jun–Jul 2026, Intel Arc G3 Extreme, 3-in-1)**, OneXPlayer X2 Mini Pro (2026) | AMD + Intel | **W-P · C** (HX 370/Strix Halo), **W4 · V (OneXPlayer 3, Intel)** |
| **AOKZOE** | A1/A1 Pro (2022–23, 6800U/7840U), A2 (2024, 8840U), **A1X (2025, HX 370)** | RDNA3/RDNA3.5 | **W-P · C** |
| **Zotac** | Zone (2024, Ryzen 7 8840U, 7" AMOLED 120 Hz, dual trackpads) | RDNA3 | W2 · C |
| **Tecno** | Pocket Go (2024, 8840U) | RDNA3 | **W-P · C** |
| **Legacy/budget** | Anbernic Win600 (2022, Athlon/3020e), Ayaneo Next Lite (4500U) | old Vega | **W-P · C** only if demand; low priority |

**Cross-family notes:** these devices usually differ only in EC namespace/WMI, audio
codec/amp, Wi-Fi/BT part, panel (some OLED, some portrait/rotated) and button aliases —
all of which the v1 device profile and S89 quirk layer can describe. Community profiles
are accepted first (S157 Community tier, no badge); PlayOS Verified needs conformance
evidence from an owned/borrowed unit. Strix Halo (AI Max+ 395/388) is a distinct APU
(Mesa/kernel support landed in 2026, TDP controls exist in Bazzite — verify on 7.4).

### 4.7 Gaming PCs, laptops and mini PCs (Wave 3+ / PC track)

| Class | Examples | Status | Wave / tier |
|---|---|---|---|
| **Intel PC (iGPU)** | ASUS ZenBook UX530 (S13 target), other Intel iGPU laptops/mini PCs | target builds in CI; on-device validation pending | **W2 · C** |
| **AMD desktop/mini PC (amdgpu)** | Ryzen APUs, AMD dGPUs (RDNA2–4) | generic AMD desktop image path (`amdgpu` only; no handheld EC) | **W2 · C** |
| **NVIDIA dGPU** | Any laptop/desktop with RTX 30/40/50 series | **not supported** — PlayOS binds no NVIDIA driver today (S13 disables nouveau/NVIDIA on Intel config); open kernel module + userspace path is a platform decision (ADR needed) | **W5 · decision** |
| **Console-form-factor PC** | Valve Steam Machine (Jun 2026), mini-PCs | see W5; desktop console experience is a PlayOS fit (controller-first boot) | W5 · C/V |

---

## 5. Value-added prioritisation model

Engineering reuse alone is necessary but not sufficient: PlayOS should spend limited
device-lab time where support creates the most value — owner reach, Store/SDK growth, OEM
credibility and fulfilled public promises — per sprint of effort. Every device family is
scored 1–5 on six weighted criteria; the scores are relative estimates for ordering and are
revisited quarterly (next review 2027-04).

| Criterion | Weight | What a 5 looks like |
|---|---:|---|
| Player reach / installed base | 25% | large, growing owner cohort with retail presence and an active install base |
| Effort efficiency / reuse | 25% | near-zero new bring-up — same vendor stack/APU, profile-only delta (the inverse of effort; 1 = multi-sprint platform work) |
| Store & SDK value | 15% | owners buy/install games, publishers care, developers target the device |
| OEM / strategic value | 15% | vendor open to a Certified relationship, flagship or console brand, retail volume |
| Upstream readiness & risk | 10% | kernel 7.4 / Mesa / SteamOS / community support already lands; hardware-access risk low |
| Momentum / community visibility | 10% | recent launch, press/community buzz, word-of-mouth reach |

- **Value** = weighted score (0–5).
- **Value/sprint** = Value ÷ estimated sprints (ROI) — the **primary ordering key**; ties go
  to the higher absolute Value, with a floor that keeps low-reach devices behind mainstream
  ones of comparable value.
- **Effort** estimates are the same ones used in §7 (one agent + unit + on-device time).

### 5.1 Scoring table (2027-01-02)

| Rank | Device / family | Reach | Reuse | Store/SDK | OEM | Ready | Momentum | **Value** | Sprints | **Value/sprint** | Wave |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 1 | **ROG Xbox Ally / Ally X** (2025) | 5 | 4 | 4 | 5 | 4 | 5 | **4.50** | 2.5 | 1.80 | W0 |
| 2 | **ROG Xbox Ally X20** (2026) | 3 | 4 | 4 | 5 | 4 | 5 | **4.00** | 2 | 2.00 | W0 |
| 2 | **Lenovo Legion Go S** (2025) | 4 | 4 | 3 | 5 | 5 | 3 | **4.00** | 2.5 | 1.60 | W1 |
| 2 | **Lenovo Legion Go 2** (2025/26) | 4 | 3 | 4 | 5 | 5 | 4 | **4.00** | 3 | 1.33 | W1 |
| 5 | **ROG Ally X** (2024) | 3 | 5 | 3 | 4 | 5 | 2 | **3.75** | 1 | **3.75** | W0 |
| 6 | **Valve Steam Deck LCD/OLED** | 5 | 3 | 2 | 2 | 5 | 5 | **3.60** | 3 | 1.20 | W3 |
| 7 | **MSI Claw A8** (AMD Z2 Extreme) | 3 | 4 | 3 | 4 | 4 | 3 | **3.50** | 2.5 | 1.40 | W2 |
| 8 | **Intel PC + generic AMD desktop** (S13 finish) | 4 | 4 | 4 | 1 | 3 | 2 | **3.25** | 3 | 1.08 | W2 |
| 9 | **Lenovo Legion Go** (2023) | 3 | 3 | 3 | 4 | 4 | 2 | **3.15** | 3 | 1.05 | W1 |
| 9 | **Acer Predator Atlas 8 / Extreme** (Intel Arc G3) | 3 | 2 | 4 | 4 | 2 | 5 | **3.15** | 6 | 0.53 | W4 |
| 11 | **MSI Claw 8 AI+ / 7 AI+ / 8 EX AI+** (Intel) | 3 | 2 | 4 | 4 | 2 | 4 | **3.05** | 6 | 0.51 | W4 |
| 11 | **Steam Machine** (Valve, 2026) | 3 | 3 | 3 | 2 | 4 | 4 | **3.05** | 3 | 1.02 | W5 |
| 13 | **NVIDIA dGPU PCs** | 5 | 1 | 5 | 2 | 1 | 3 | **2.95** | 5+ | 0.59 | W5 |
| 14 | **Acer Nitro Blaze 8 / 11 / 7** | 2 | 3 | 3 | 4 | 3 | 2 | **2.80** | 3 | 0.93 | W2 |
| 15 | **Boutique AMD** (Ayaneo/GPD/OneXPlayer/AOKZOE/Zotac) | 2 | 4 | 2 | 1 | 4 | 3 | **2.65** | 0.5–1 each | 2.65–5.30/profile | W-P |
| 16 | **OneXPlayer 3** (Intel Arc G3 Extreme) | 2 | 2 | 2 | 2 | 2 | 3 | **2.10** | 6 | 0.35 | W4 |

### 5.2 What the value lens changes versus the engineering-first order

1. **ASUS family stays first, reordered by ROI:** ROG Ally X (3.75/sprint for 1 sprint) is
   the cheapest high-value win, then ROG Xbox Ally / Ally X (highest absolute value, 4.50),
   then Ally X20 (4.00, newest momentum).
2. **Lenovo Legion family becomes W1** (Go S → Go 2 → Go): 4.00/4.00/3.15 absolute value
   with SteamOS-proven upstream support and the strongest OEM/Certified relationship path.
3. **Steam Deck moves up from the engineering-first tail (was W5) to W3:** it has the single
   largest reach of any device (5) and is cheap (3 sprints) — high value, with the
   documented product gap (no Steam client) and third-party trademark rules.
4. **The desktop promise joins W2:** finishing Intel PC validation (S13) + a generic AMD
   desktop image (3.25 value, 3 sprints) delivers the public "Intel PCs with AMD and NVIDIA
   GPUs" claim for AMD/Intel without waiting for NVIDIA.
5. **Intel handhelds remain W4, gated:** Atlas 8 (3.15) and Claw 8 AI+ (3.05) are valuable,
   but the ~6-sprint Intel platform bring-up halves their ROI and Arc G3 is a brand-new
   2026 SoC — wait for upstream readiness before committing.
6. **NVIDIA stays W5 (decision):** the biggest reach (5) and Store/SDK value (5) but the
   worst readiness (1) and reuse (1) — an ADR and platform decision first.
7. **Boutique AMD becomes a continuous parallel community track (W-P), not a serial wave:**
   per-profile ROI is the highest in the table (0.5–1 sprint for value ~2.65) but absolute
   value is low (OEM 1). A generic AMD image + DMI detection + community profiles keeps it
   cheap alongside the waves.

### 5.3 Value-added levers (make each supported device worth more)

- **First-boot account + Store attach:** a verified device profile unlocks Store catalog
  recommendations and PlayOSUniverse onboarding for that hardware (S24/S101/S127).
- **Device-aware Store/SDK:** `playos device check` and registry capability data let the
  Store and SDK surface "PlayOS Verified" hardware and let publishers state compatibility —
  value returned to OEMs and players.
- **Per-device install guide + `playos.dev/devices`:** generated page per verified device
  (spec, install steps, known quirks) lowers the barrier for non-technical owners and turns
  reach into installs.
- **OEM co-marketing and the Certified badge (S157/S155):** the only lever that creates
  partner revenue and retail/preload interest; needs Verified evidence first.
- **Launch-week awareness (S172):** an approved device wave gets a News entry and social
  posts (human-approved, no auto-publish) — turns device support into an audience moment
  (Xbox Ally X, Legion Go 2 SteamOS, Steam Deck community port).
- **Hardware-lab ROI:** buy/borrow/donate each unit once; community profiles substitute for
  units where evidence is solid (S157 Community tier), keeping cost per supported device low.

---

## 6. Value-ordered phased roadmap

Ordering follows §5 (value/sprint, then absolute value, with mainstream floor). Each wave
ends with S157 registry entries at honest tiers and a refreshed
[Supported Hardware Matrix](hardware-matrix.md) / `playos.dev/devices`.

### Wave 0 — Complete the ASUS ROG / Xbox Ally family (now → 2027 Q1; 4–5 sprints)

Targets, in order: **ROG Ally X** (1 sprint, ROI 3.75), **ROG Xbox Ally** + **ROG Xbox Ally
X** (2–3 sprints, value 4.50), **ROG Xbox Ally X20** (2 sprints, value 4.00). ROG Ally
(2023) is already validated.

- **Reuse:** ASUS EC/WMI (`asus-armoury`), ALC294/CS35L41 audio, MediaTek/Intel Wi-Fi,
  `xpad`, existing Ally quirks. Work is DMI identification, per-SKU battery/TDP/charge-limit
  and fan tables, Xbox button aliases, new-APU PMF tables (Z2 A, Z2 Extreme) and the X20
  OLED/HDR panel mode.
- **Deliverables:** profiles (`rog-ally-x`, `rog-xbox-ally`, `rog-xbox-ally-x`,
  `rog-xbox-ally-x20`), image variant mapping, S157 registry entries + `playos device
  check` evidence on owned units, Verified tiers where evidence exists; X20 needs a unit or
  a community contributor.
- **Value:** highest absolute value (console-branded 2025/2026 cohort) at the lowest cost;
  the fastest route to an ASUS OEM conversation once Verified evidence exists (S157/S155).

### Wave 1 — Lenovo Legion family (2027 Q1–Q2; 5–6 sprints)

Targets, in order: **Legion Go S** (value 4.00, SteamOS SKU → upstream-clean), **Legion Go
2** (4.00, SteamOS version June 2026), **Legion Go** (3.15, detachable controllers/trackpad
/8.8" 144 Hz).

- **Why:** SteamOS licensing proves Valve/Lenovo enabled these in Linux; the new work is
  Lenovo WMI/EC (TDP/fan/charge), detachable-controller input + trackpad, OLED/VRR panels,
  audio and suspend quirks; Z2 Extreme reuse from Wave 0.
- **Deliverables:** vendor quirk modules + profiles; Verified evidence for at least Legion
  Go S and Go 2; registry + `playos.dev/devices`; OEM relationship opening (Lenovo already
  ships a non-Windows OS).
- **Value:** 4.00 across two flagship devices plus the #1 PC-vendor relationship path.

### Wave 2 — Mainstream AMD cross-vendor + desktop promise (2027 Q2; 5–6 sprints)

Targets: **MSI Claw A8** (3.50), **Acer Nitro Blaze 8** (2.80; Blaze 11/7 as profiles),
**finish Intel PC validation** (S13, ZenBook UX530) and a **generic AMD desktop/mini-PC
image** (3.25 combined).

- **Why:** broadens the AMD platform beyond ASUS/Lenovo at low cost (Z2 Extreme reuse,
  MSI/Acer WMI quirks) and pays the public "Intel PCs with AMD GPUs" promise before the
  NVIDIA decision. This is the cheapest way to turn PlayOS from "Ally OS" into a platform
  OS.
- **Deliverables:** MSI/Acer quirk modules + profiles, refreshed hardware matrix, validated
  Intel PC target, AMD desktop target + install note, Verified evidence for Claw A8 and
  Nitro Blaze 8.

### Wave 3 — Valve Steam Deck (community-first; 2027 Q2–Q3; 2–3 sprints)

Targets: **Steam Deck OLED** and **LCD** (community tier; highest reach of any single
device, value 3.60).

- **Why now (moved up from the engineering-first tail):** the hardware is upstream-clean
  (`amdgpu` Van Gogh, `hid-steam`, standard panel/Wi-Fi/fan quirks) and the owner community
  is the largest and most technical in the market — a cheap, visible "PlayOS is
  hardware-agnostic" showcase.
- **Caveats (documented):** SteamOS is the competing console OS; PlayOS does not run the
  Steam client, so Deck owners lose Steam library access (product gap, not a legal one);
  use only nominative third-party mark usage ("Steam Deck (community-supported PlayOS
  device)") with the attribution line; no Valve endorsement, no Certified claim without a
  Valve agreement (S154/S157).
- **Deliverables:** community profile + quirks + evidence checklist, registry entry
  (Community tier), install guide note.

### Wave 4 — Intel handhelds (2027 Q3–Q4; 6–9 sprints; gated)

Targets: **MSI Claw 8 AI+ / Claw 7 AI+** (Lunar Lake, Arc 140V), **MSI Claw 8 EX AI+**,
**Acer Predator Atlas 8 / Extreme** (Intel Arc G3/G3 Extreme, Oct 2026), **OneXPlayer 3**
(Arc G3 Extreme); **MSI Claw A1M** (Meteor Lake) community.

- **Gate:** kernel 7.4 + Mesa 26.x readiness for Arc G3 must be confirmed before
  committing; if upstream is late, mark `community`/`parked` and re-evaluate in Q4 2027.
- **Prerequisites:** `xe` DRM + Mesa, Intel SOF audio, Intel Wi-Fi/BT firmware, Intel
  PMF/TDP via MSI/Acer WMI, TMR-stick and dual-mode trigger profiles.
- **Value:** Atlas 8 (3.15) and Claw 8 AI+ (3.05) are valuable, but the shared ~6-sprint
  platform bring-up halves their ROI — hence after W0–W3.

### Wave 5 — NVIDIA dGPU decision + desktop console (2027 Q4+; decision, then 3–5+ sprints)

Targets: **NVIDIA dGPU ADR** (open kernel module + userspace path, or an explicit
"unsupported" statement on `playos.dev`), then **Steam Machine** and console-form-factor
PCs after the W2 desktop track.

- **Why the decision gate:** NVIDIA has the largest reach (5) and Store/SDK value (5) but
  the worst readiness (1) and reuse (1) — 2.95 value for 5+ sprints and a platform
  investment; decide with the ADR before scheduling.
- **Steam Machine** (3.05, 3 sprints) exercises the discrete-AMD desktop path and the
  controller-first console-PC experience once Wave 2's desktop image exists.

### Continuous parallel track W-P — Boutique AMD community programme (all waves)

Targets: **Ayaneo 3** (HX 370), **GPD Win 5 / Win Mini / Win Max** (Win 5/Max 3 Strix
Halo), **OneXPlayer X1 Pro / F1 Pro / OneXFly Apex**, **AOKZOE A1X/A2**, **Zotac Zone**,
**Acer Nitro Blaze 7**, Ayaneo legacy (2/Geek/Air/Slide/Flip), GPD Win 4.

- **Strategy:** ship a **generic AMD handheld image** with DMI detection + profile
  auto-selection + S89 quirk layer; accept community profiles (S157 Community tier) and
  spend Verified effort only on devices with real demand or donated units. Strix Halo
  (Win 5, Win Max 3, OneXFly Apex) gets one dedicated APU validation pass.
- **Value:** highest per-profile ROI in the table (0.5–1 sprint each) at low absolute value
  — run it in parallel, never as a blocking wave.

### Watchlist (2027–2028)

- **Steam Deck 2** (not released; rumoured Zen 6/RDNA 5, 2027–2028) — add when shipping.
- **Lenovo Legion Go Beam** (announced Nov 2026; specs TBC) — likely Legion Go S-class.
- **ASUS ROG Flow Z13 / Strix Halo tablets and premium handhelds** — desktop/tablet path.
- **New 2027 Intel Arc and AMD Z-series refreshes** — re-score with the quarterly review.
- **Steam Frame (VR)** — out of scope.
- **ARM/Android handhelds and Windows-on-Arm** — evaluated §2.3; re-open only on the
  triggers listed there (open-boot ARM handheld PC, mature SteamOS-on-Arm enablement, or
  an OEM/Store case).

## 7. What each device bring-up costs (checklist)

Use the S157 porting kit; every device needs:

1. **Identity & profile:** DMI match (vendor/product/board), `device-profile.toml`
   (`[device]`, `[input]`, `[display]`, `[capabilities]`), schema validation
   (`tools/validate-device-profiles.py`), runtime export (S87–S89).
2. **Image mapping:** defconfig/variant or generic-image detection; kernel config
   (DRM driver, sound, MMC, USB-C/DP, VRR if used), firmware packages in
   `playos-refdistro`, Mesa driver selection.
3. **Subsystem validation:** display (mode/refresh/VRR/brightness/rotation), audio
   (speaker amp firmware + routing), Wi-Fi/BT, controllers/touch/haptics/gyro(if present),
   power (battery, charge limit, TDP/platform_profile, thermal/fan), suspend/resume,
   fingerprint (optional), microSD (S140), overlay/OSK, game launch + sandbox.
4. **Quirks:** document every workaround (kernel cmdline, module option, WMI quirk,
   suspend wake source, audio amp init, panel rotation) in the device README and S89 quirk
   layer — not in ad-hoc scripts.
5. **Evidence:** `playos device check` deterministic report (`playos-device-conformance-v1`),
   boot timeline, perf sample; S157 registry entry at the honest tier; refresh
   `hardware-matrix.md` and the generated devices page.

**Rough effort scale (one agent + one unit + a few days of on-device time):**

| Work type | Estimate |
|---|---|
| Same-vendor/same-APU sibling (Ally X; Claw 7 AI+ vs Claw 8 AI+) | 0.5–1.5 sprints (profile + tables + one quirk pass) |
| Same-vendor new APU/displays (Xbox Ally/X, X20, Legion Go 2) | 1.5–2.5 sprints each (APU/panel + WMI + suspend pass) |
| New vendor/platform AMD (Legion Go, Claw A8, Nitro Blaze 8) | 2–3 sprints each |
| Boutique AMD device (community profile + quirks) | 0.5–1 sprint with a unit/contributor; profile-only may be hours |
| Intel platform bring-up (shared across devices) | 4–6 sprints once + 1–2 per device |
| Steam Deck (community tier) | 2–3 sprints |
| NVIDIA dGPU support decision | separate ADR + 3–5+ sprints if approved |

**Hardware lab priority (buy/borrow):**
1. ROG Ally — owned (reference).
2. **ROG Ally X** or **ROG Xbox Ally X** — ASUS 2025 family coverage.
3. **Lenovo Legion Go S (SteamOS SKU)** or Legion Go 2 — Lenovo coverage.
4. **MSI Claw 8 AI+** (Intel Lunar Lake) and/or **Acer Predator Atlas 8** (Intel Arc G3)
   — Intel coverage.
5. **MSI Claw A8** or Acer Nitro Blaze 8 — AMD Z2 Extreme cross-vendor check.
6. **Ayaneo 3 or GPD Win 5** — boutique/Strix-Halo validation (community donations can
   substitute).
Budget roughly 5–7 devices (≈€5,000–€8,000 list, less if borrowed/donated); re-check at
each wave since 2026 flagships stay expensive ($1,000–$2,000).

---

## 8. Verification and claims (ties to S157)

- **No device is "supported" without evidence.** Community profile → Community tier
  (honest caveats). Owned unit + conformance report + review → PlayOS Verified. Written
  OEM agreement + requirements/SLA/security/update/audit → PlayOS Certified (S157, operator/
  legal-gated, trademark-backed marks S154/S155).
- **Tier honesty:** ROG Ally starts as Verified once `playos device check` evidence is
  recorded; SDK/emulator/QEMU stay `reference`/`vm`; community profiles never carry a
  PlayOS badge.
- **Public page:** `playos.dev/devices` (S157-T6) renders the registry; this roadmap's
  waves are the planning input, not a public promise of dates. Planned devices are
  labelled planned on the website (S141 truth rules and Sprint 172 content rules).

## 9. OEM and market-development targets

| Vendor | Devices | PlayOS angle | First move |
|---|---|---|---|
| **ASUS / Microsoft (Xbox)** | ROG Ally, Ally X, ROG Xbox Ally/X/X20 | Console-branded handhelds; closest to Verified; existing Ally work | Verify Wave 0; later OEM conversation (S157 Certified) |
| **Lenovo** | Legion Go, Go S, Go 2, Go Beam | Already ships SteamOS SKUs (open to non-Windows OS) | Verify Wave 1; SteamOS device is the best proof |
| **MSI** | Claw A1M/A8/AI+/8 EX AI+ | Intel+AMD line-up; Linux handheld interest | Wave 1 (A8) + Wave 4 (Intel) |
| **Acer** | Nitro Blaze 7/8/11, Predator Atlas 8 | New Intel Arc G3 flagship; big screens | Wave 1/2 (Nitro) + Wave 4 (Atlas) |
| **Valve** | Steam Deck, Steam Machine | PlayOS is complementary console OS; hardware is upstream-clean | Community tier first (Wave 5) |
| **OneXPlayer, GPD, Ayaneo, AOKZOE, Zotac** | Boutique AMD/Intel models | Community profiles + SDK/Store distribution; small teams welcome a free console OS | Community programme (Wave 2), individual Verified with units |

**Partnership reality check:** OEMs require Secure Boot/production signing (S154/S155/S163
security & release operations), firmware/update story and support commitments before any
Certified agreement — those gaps are tracked in Lane V (S159–S163), S155 and S157. Free
user installation and community porting stay free regardless (S154/S157).

## 10. Risks and open questions

| Risk | Mitigation |
|---|---|
| New 2026 hardware (Intel Arc G3, Z2 Extreme refresh, X20 OLED) not upstream-ready on kernel 7.4/Mesa | verify upstream support before committing a wave; keep the generic platform path; mark honest `community`/`parked` status |
| Device fragmentation across boutique vendors (dozens of models) | generic AMD image + DMI detection + community profiles; Verified only where a unit exists |
| No access to a device (buy/borrow/donation) | wave gates on a unit or a trusted community contributor with evidence; device lab budget prioritised per wave |
| NVIDIA dGPU path is a big platform investment | explicit ADR; "Intel PCs with AMD GPUs first" (matches the public roadmap wording), NVIDIA decision deferred |
| Steam Deck/SteamOS competition and Valve's own OS | community tier, not a flagship; emphasise PlayOS console UX/Store/sandbox differences |
| Testing time and hardware cost | shared quirk modules and reusable APU/vendor stacks; reuse the dev MCP/device-farm (S41–S45, S161) for regression |
| Over-promising device support publicly | roadmap waves are planning input; only S157 registry tiers are public claims; `playos.dev/devices` generated from evidence |

## 11. Open questions for the owner

1. **Which wave next after Wave 0?** Recommendation: Wave 1 (Legion Go S/Go 2 + Claw A8)
   because SteamOS already proves upstream support and Lenovo ships a SteamOS device.
2. **Device lab budget:** approve ~5–7 units (or borrow) — priority list in §7.
3. **Intel commitment:** Wave 4 (Claw 8 AI+/Predator Atlas 8/OneXPlayer 3) needs an Intel
   machine and 5–8 sprints; approve after Wave 1/2 or start platform bring-up in parallel?
4. **NVIDIA:** confirm "AMD GPUs first, NVIDIA decision later" as the public line.
5. **OEM outreach:** when should the first OEM conversations start (after Verified
   evidence for Wave 0/1, and S155 entity + S157 agreement terms)?

## 12. Sources (verified 2027-01-02 unless marked)

- PlayOS: [hardware-matrix.md](hardware-matrix.md), [device-profiles.md](device-profiles.md),
  [Sprint 157](sprints/Sprint-157.md), `playos-reference-devices/*/device-profile.toml`.
- Wikipedia device specs: [ROG Ally](https://en.wikipedia.org/wiki/Asus_ROG_Ally),
  [ROG Xbox Ally](https://en.wikipedia.org/wiki/ROG_Xbox_Ally),
  [Lenovo Legion Go](https://en.wikipedia.org/wiki/Lenovo_Legion_Go),
  [MSI Claw A1M](https://en.wikipedia.org/wiki/MSI_Claw_A1M),
  [MSI Claw A8](https://en.wikipedia.org/wiki/MSI_Claw_A8),
  [Steam Deck](https://en.wikipedia.org/wiki/Steam_Deck),
  [Ayaneo](https://en.wikipedia.org/wiki/Ayaneo), [GPD Win](https://en.wikipedia.org/wiki/GPD_Win).
- GamingOnLinux 2025–2026 coverage: Bazzite device support (Ayaneo 3/AOKZOE A1X/MSI Claw
  A8/Legion Go 2, Aug 2025); GPD Win 5/Bazzite claim (Jan 2026); Legion Go 2 SteamOS (Jan
  2026); Acer Predator Atlas 8 Intel Arc G3 pricing (Jul 2026); Bazzite ROG Xbox Ally X20 /
  Predator Atlas support in testing (Oct 2026); Bazzite >100k weekly active devices (Oct
  2026); Linux kernel 7.4 (Dec 2026).
- Google News index (Dec 2026–Jan 2027 headlines): ROG Xbox Ally X20 reviews (OLED/TMR,
  $1,299), Acer Predator Atlas 8 reviews (Intel Arc G3 Extreme), Steam Machine launch
  (Jun 2026), Steam Deck 2 status (2027–2028 window), MSI Claw 8 EX AI+ (Computex 2026),
  OneXPlayer 3 (Intel Arc G3 Extreme), GPD Win Max 3 (Ryzen AI Max+ 395/388), Legion Go
  Beam (Nov 2026), Legion Go 2 (up to $1,999).
