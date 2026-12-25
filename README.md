# Health Bar

A macOS menu bar system monitor. Shows the stats you pick as compact text in the
menu bar; clicking it opens a panel listing every stat with a live value, where
you can toggle what appears in the menu bar and drag to reorder.

Runs entirely on public macOS APIs plus unprivileged IOKit/SMC reads — **no
helper process, no sudo, no password prompt**.

## Install

Download the latest `HealthBar.zip` from
[Releases](../../releases), unzip, and move **Health Bar.app** to
`/Applications`.

macOS will refuse to open it the first time. The app is signed only ad-hoc,
not with a paid Apple Developer ID, so Gatekeeper quarantines it on download.
Clear the flag once and it opens normally from then on:

```bash
xattr -dr com.apple.quarantine "/Applications/Health Bar.app"
```

Requires macOS 13 or later, Apple silicon.

## Build and run

Two commands, one for iteration and one for daily use:

```bash
./scripts/build-app.sh
```

Debug build, assembled into `build/Health Bar.app`. This is the dev loop.

```bash
./scripts/build-app.sh release
```

Optimised build for actually leaving running.

Then launch it:

```bash
open "build/Health Bar.app"
```

Quit from the `⋯` menu at the bottom of the panel.

> **Note:** run the app from `build/Health Bar.app`, not `.build/debug/HealthBar`.
> SwiftUI's `MenuBarExtra` will not install a status item for a bare executable —
> it needs a bundle with an `Info.plist` and a bundle identifier. A plain
> `swift build` compiles fine but produces a binary that launches and does
> nothing visible.

`swift build` on its own is still useful for a fast compile check.

## Stats

| Group | Stats |
|---|---|
| Processor | CPU usage, P-core and E-core split, CPU temperature |
| Graphics | GPU usage, GPU temperature |
| Memory | Used, pressure, swap |
| Disk | Free space, read and write throughput |
| Network | Up and down throughput |
| Power | Battery level, time remaining, health, cycle count, system power draw |
| Thermal | Fan speed, thermal state |
| System | Uptime, your top process by CPU, your top process by memory |

Stats whose hardware isn't present are hidden rather than shown as a dead value —
a fanless Mac has no fan row at all, a desktop has no battery rows. A stat that
is present but fails to read shows `–`.

## Settings

Open with **⌘,**, the gear button at the bottom of the panel, or `⋯ › Settings…`.

**General**
- **Start Health Bar at login** — registers with `SMAppService`. The toggle reads
  its state live from the system rather than caching it, since you can also
  change it in System Settings › General › Login Items. Registration records the
  app's current location, so move `Health Bar.app` to `/Applications` before
  enabling it — otherwise a later rebuild invalidates the entry.
- **Appearance** — System, Light, or Dark, independent of the system setting.
- **Update speed** — Fast, Normal, or Battery saver. This scales every stat's
  base interval rather than overriding it, so cheap counters stay more frequent
  than expensive sensor reads. It also changes the polling timer itself, so
  Battery saver genuinely wakes the run loop less often. While the panel is
  closed, only the stats in the menu bar are read at all.
- **Switch to Fast on the power adapter** (off by default) and **Switch to
  Battery saver in Low Power Mode** (on by default). Both are event-driven —
  `IOPSNotification` for the adapter, `NSProcessInfoPowerStateDidChange` for
  Low Power Mode — so nothing polls to find out whether it should slow down.
  When both rules apply at once, Low Power Mode wins: an explicit request to
  conserve power outranks "it's plugged in". The panel shows which rule is in
  force when one overrides your choice.

**Menu Bar**
- **Show stat labels** — `CPU 24%` versus just `24%`.
- **Separator** — none, bullet, pipe, or slash, drawn centred between stats.
- **Stat spacing** — 2–30 pt of gap between one stat and the next.
- **Text size** — 10–18 pt, defaulting to the system menu bar size.
- **Maximum stats** — anything beyond this collapses into a `+N` marker.

**Units**
- **Temperature** — Celsius or Fahrenheit, applied everywhere including the
  expanded panel.
- **Network speed** — bytes (MB/s) or bits (Mbps).

**About** — version, chip, reset settings, reset stat layout, quit.

## How it gets the data

- **CPU, memory, network, uptime, processes** — `host_processor_info`,
  `host_statistics64`, `sysctl`, `libproc`.
- **P/E core split** — read from the IODeviceTree, where each `cpu@N` node
  publishes `cluster-type` (`P`/`E`) and `logical-cpu-id`. Exact on any Apple
  Silicon generation, with a `hw.perflevelN` sysctl fallback.
- **Disk throughput** — `IOBlockStorageDriver` byte counters, diffed over time.
- **Battery** — `IOPowerSources` and the `AppleSmartBattery` IORegistry entry.
- **GPU usage** — the `IOAccelerator` service's `PerformanceStatistics`
  dictionary (`Device Utilization %`). No public API exists for this; if a chip
  doesn't publish it, the stat is hidden.
- **Temperatures and fans** — direct SMC reads over IOKit.

### About the SMC

SMC keys on Apple Silicon are undocumented and differ per chip generation, so
Health Bar does not ship a per-chip key table. It enumerates the keys the SMC
itself reports at startup and classifies them by family prefix (`Tp`/`Te`
processor, `Tg` graphics, `TB*T` battery, `F*Ac` fan), keeping only keys that
return a plausible reading. The one exception is the M3 generation, which reports
its performance cores and graphics under `Tf`.

Reading SMC keys needs no elevated privileges. Only *writing* them (fan control)
does, and Health Bar never writes.

`Sources/smcprobe` is a small CLI for inspecting this directly:

```bash
swift build && ./.build/debug/smcprobe verify
```

`smcprobe dump` lists every key by family, `smcprobe keys Tp` dumps one family,
and `smcprobe load` correlates temperature sensors against a synthetic CPU load
— which is how the processor/graphics sensor split was confirmed rather than
assumed.

## App icon

The current icon is generated from `Resources/icon-source.png`:

```bash
./scripts/make-icon.sh Resources/icon-source.png 80
```

The second argument is an optional crop, as a percentage kept from the centre —
`80` trims the artwork's empty margin so it reads better at small sizes. The
script writes `Resources/AppIcon.icns` at all ten sizes macOS wants, and
`build-app.sh` bundles it automatically. Without it the app still builds and
just gets a generic icon.

Note the artwork is a square illustration rather than the rounded-square shape
Apple uses for Mac app icons, so it will look slightly unlike its neighbours in
the Dock. Masking it to the standard shape would be a small change if wanted.

## Signing for distribution

`build-app.sh` applies an ad-hoc signature, which is only valid on the machine
that produced it. Anyone downloading that build has to clear the quarantine
flag by hand (see Install).

With a paid Apple Developer Program membership the app can be signed and
notarised properly, and then it opens on any Mac with no warning at all:

```bash
./scripts/notarize.sh
```

The script's header documents the one-time setup — creating the Developer ID
Application certificate, generating an app-specific password, and storing the
notary credentials with `notarytool store-credentials`. In outline it:

1. Re-signs the bundle with the Developer ID and the **hardened runtime**
   (`--options runtime`), which notarisation requires. Health Bar needs no
   entitlements: it neither JITs nor loads unsigned libraries, and the
   hardened runtime does not restrict IOKit reads.
2. Submits the zip to Apple and waits for the result.
3. Staples the ticket to the `.app` — a zip cannot be stapled — so first
   launch works even offline.
4. Re-zips *after* stapling, so the distributed archive carries the ticket.

To do this in CI instead, export the certificate as a `.p12`, base64-encode it,
and store it alongside your Apple ID, team ID and app-specific password as
repository secrets; the release workflow then imports it into a temporary
keychain before signing.

## Tests

```bash
swift test
```

Covers `HealthBarCore`: formatting, preferences, rates, sensor classification,
polling and menu bar column widths. CI runs it on every pull request.

## Verifying a build

The menu bar can't be screenshotted without Screen Recording permission, so the
app can report on itself:

```bash
HEALTHBAR_DIAG=1 "./build/Health Bar.app/Contents/MacOS/HealthBar"
```

This prints whether the status item installed, then every stat's live value for
a few cycles, and exits. Useful env vars:

- `HEALTHBAR_DIAG_CYCLES=n` — number of sample rounds.
- `HEALTHBAR_DIAG_CAPTURE=/path/prefix` — writes PNGs of the menu bar item and
  the expanded panel as actually rendered.
- `HEALTHBAR_DIAG_MUTATE=1` — toggles and reorders a stat, to check that
  preferences persist across a relaunch.
- `HEALTHBAR_DIAG_SETTINGS=1` — opens the Settings window and reports its size
  and key state.
- `HEALTHBAR_DIAG_LOGIN=off` — unregisters the login item. Deliberately
  one-way: the diagnostics can turn start-at-login off, never on, so a test run
  can't quietly add a login item.

## Known limitations

- **Top process covers your own processes only.** macOS doesn't let an
  unprivileged app read CPU or memory for processes owned by the system, so
  WindowServer or `kernel_task` never appear even when they are the busiest.
- **Battery health** reads 92.8% where System Settings says 96%. Both are
  computed from `NominalChargeCapacity / DesignCapacity`-style figures, but
  Apple applies its own calibration on Apple Silicon that isn't exposed through
  IOKit. Health Bar shows the raw design-capacity ratio and prints the mAh
  figures alongside it so the basis is visible.
- **Not sandboxed.** The App Sandbox grants IOKit access only to specific device
  classes, and no entitlement exists for the SMC service, so Mac App Store
  distribution isn't possible for an app that reads sensors this way.
- **Ad-hoc signed only.** Fine on the machine that built it. Sharing it with
  someone else would need a Developer ID signature and notarisation.
- **Verified on an Apple M4 only.** Sensor keys are enumerated from whatever SMC
  is present and the P/E core split comes from the device tree, so other Apple
  silicon should work. The M3 generation names its sensors differently; its
  mapping follows the published [exelban/stats](https://github.com/exelban/stats)
  key list and has not been checked on an M3.

## Attribution

The SMC struct layout and read protocol follow the long-standing open-source
reverse engineering published in [beltex/SMCKit](https://github.com/beltex/SMCKit)
and [exelban/stats](https://github.com/exelban/stats), both MIT licensed.
