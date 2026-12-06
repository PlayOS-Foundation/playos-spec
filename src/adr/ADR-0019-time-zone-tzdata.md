# ADR-0019 — Time Zones by IANA Name, Backed by tzdata

**Status:** Accepted (2026-12-06)
**Related:** [ADR-0017](ADR-0017-system-time.md) (system time; decision 5 is superseded in part),
[Sprint 47](../sprints/Sprint-47.md), [Sprint 49](../sprints/Sprint-49.md)

## Context

[ADR-0017](ADR-0017-system-time.md) kept the wall clock in UTC and applied a **fixed display
offset** (`time_offset_min`) rather than a time zone. Decision 5 rejected `tzdata` and `TZ`
strings for three reasons, all sound at the time:

1. POSIX `TZ` offset syntax is inverted (`UTC-2` is +2 hours) and a classic source of bugs.
2. DST was declared out of scope.
3. The only consumer was the status-bar clock.

Sprint 47 implemented exactly that: a ±15 minute stepper in Date & Time.

In use, the limitation is immediate. A device in Greece needs `UTC+02:00` in winter and
`UTC+03:00` in summer; a fixed offset is wrong for roughly half the year, and the user has no way
to correct it without editing the setting twice a year. The sprint-47 owner asked for zone
selection specifically because the stepper cannot express this.

The original objections do not apply to IANA identifiers:

- `Europe/Athens` is unambiguous and has no inverted-sign trap. The reason to avoid `TZ` was
  *offset syntax*, not zone names.
- DST is the reason to adopt zones, not a reason to defer them.
- The consumer list has grown: the status bar, the Date & Time scene, and manual time entry.

## Decision

1. **Time zones are IANA identifiers.** The shell stores `config.time_zone`
   (`Europe/Athens`, `UTC`, …) in the versioned settings store. No offset arithmetic remains.

2. **The image ships tzdata.** `BR2_PACKAGE_TZDATA=y` with Buildroot's default zonelist (~2.1 MB
   on the host, compressed inside the squashfs). A curated zone list in the UI, not a directory
   browser.

3. **The system clock stays UTC.** `playos-init` and the IPC are untouched: `SetClock` takes an
   epoch. The zone exists only inside the shell, via `setenv("TZ", …)` + `tzset()`.

4. **DST comes from the zone.** The shell never computes an offset; `localtime_r` yields the
   broken-down time and `tm_gmtoff` the label. Manual entry converts local fields with
   `mktime()`.

5. **`time_offset_min` is retired.** Keeping both a zone and an offset would let the display drift
   from the system clock with no single source of truth. Existing stores migrate to `UTC`.

6. **ADR-0017 decision 5 is superseded to the extent it forbade `tzdata` and `TZ`.** Its rule
   against *computing* offsets by hand stands, and is enforced by this ADR's decision 4.

## Rationale

- **A fixed offset cannot be right.** The alternative is not "simpler", it is "wrong for six
  months a year", and the correction requires the user to know their DST rule.
- **2 MB is affordable.** The dev rootfs is ~77 MB; the compressed delta will be measured in
  Sprint 49 T5. Precision about civil time is worth more than one percent of an image.
- **IANA ids cost nothing at runtime.** musl reads `/usr/share/zoneinfo/<name>`; a device that
  never leaves one zone never pays more than the file lookup.
- **One clock, one owner.** Keeping UTC in init preserves the property that every component can
  compare timestamps without agreeing on a zone.

## Consequences

**Positive**

- Local time is correct all year, including across DST transitions.
- The UI can offer zones by name, which is how people identify where they are.
- The shell's clock code gets simpler: `localtime_r` instead of manual offset addition.

**Negative / accepted costs**

- The image carries the time-zone database (~2 MB uncompressed), and every defconfig must select
  it or the shell silently renders UTC.
- `TZ` is process-global in the shell: setting it affects Raylib and every `localtime_r`. It must
  be set only on load/change, never mid-frame.
- Existing `time_offset_min` values are discarded. Only a 00:00 offset existed in practice, so the
  visible effect is nil, but the migration must be stated rather than assumed.

## Alternatives considered

| Alternative | Why rejected |
|---|---|
| Keep the offset stepper, add a "DST +1h" toggle | Two knobs that must agree; the user still has to know the rule and when to flip it |
| A hard-coded table of zones with fixed offsets | Same DST problem with better labels |
| Ship tzdata but browse `/usr/share/zoneinfo` in the UI | Needs a directory UI plus filtering of `posix/`, `right/` and symlink duplicates, for a list that fits on one screen |
| Read the zone from the ISP or a geolocation service | Network dependency for a setting that must work offline, and a privacy question for no benefit |

## Acceptance

1. A store with no `time_zone` loads `UTC`; an unknown id is rejected rather than silently
   becoming UTC.
2. With `Europe/Athens`, the shell displays +03:00 in July and +02:00 in January, from the same
   stored id.
3. Manual entry at 18:00 local produces an epoch that `date -u` shows as 15:00 (winter) or 16:00
   (summer).
4. The image contains `/usr/share/zoneinfo/Europe/Athens`.
5. `grep -rn "time_offset_min" playos-shell/src` finds only the migration read.
