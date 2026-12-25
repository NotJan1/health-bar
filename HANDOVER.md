# Health Bar — Engineering Handover

A complete transfer document for picking this project up cold. Written for an
AI coding agent or an engineer with no prior context.

Everything below was verified against the running app on the development
machine. Measured numbers are real measurements, not estimates — where a
figure appears (e.g. "6.9932 pt"), it was obtained by running code, and you can
re-derive it with the commands given.

---

## 1. What this is

A macOS menu bar system monitor. It shows selected system statistics as compact
text in the menu bar. Clicking the menu bar item opens a panel listing every
available stat with a live value, where each can be toggled into the menu bar
row and dragged to reorder.

**Core constraint that shaped the whole design:** it reads hardware sensors
(CPU/GPU temperature, fan RPM) through unprivileged IOKit calls. No helper
process, no `sudo`, no password prompt, ever.

| | |
|---|---|
| Language | Swift 6 toolchain, Swift 5 language mode |
| UI | SwiftUI `MenuBarExtra` (`.window` style) + hand-drawn AppKit image |
| Build | Swift Package Manager (**not** an Xcode project — deliberate) |
| Min OS | macOS 13 (Ventura) |
| Arch | Apple silicon only in practice (arm64) |
| Repo | `github.com/NotJan1/health-bar` |
| License | MIT |
| Tests | `swift test` covers `HealthBarCore`. See §9.4. |
| Size | ~3,660 lines of Swift across 32 files |

### Verified development environment

```
macOS 27.0 (build 26A5406e)
Apple M4 (Mac16,13 — MacBook Air 13", 4 P-cores + 6 E-cores, 16 GB, fanless)
Swift 6.4 / swiftlang-6.4.0.30.4
xcode-select -p → /Applications/Xcode.app/Contents/Developer
```

Originally developed with CommandLineTools only, which still shapes the code.
See §7.1.

---

## 2. Quick start

```bash
# Compile check only (fast). Does NOT produce a runnable app.
swift build

# Build the real app bundle — THIS is the dev loop.
./scripts/build-app.sh            # debug
./scripts/build-app.sh release    # optimised

# Run it
open "build/Health Bar.app"

# Headless self-check (see §7)
HEALTHBAR_DIAG=1 "./build/Health Bar.app/Contents/MacOS/HealthBar"

# Unit tests
swift test

# Inspect raw SMC sensors
swift build && ./.build/debug/smcprobe verify
```

> ### ⚠️ The single most important thing to know
>
> **`swift build && ./.build/debug/HealthBar` produces a binary that launches,
> runs, and does absolutely nothing visible.** No error, no crash, no menu bar
> item. It just sits there.
>
> SwiftUI's `MenuBarExtra` will not install a status item for a bare executable.
> It requires a real bundle with an `Info.plist` and a bundle identifier. You
> must run from `build/Health Bar.app`, which `scripts/build-app.sh` assembles.
>
> This cost a long debugging detour to discover. Do not repeat it.

Note the app bundle name contains a space (`Health Bar.app`) while the
executable inside does not (`HealthBar`). Quote paths in shell commands.

---

## 3. Repository map

```
Package.swift                  HealthBarCore, HealthBar, smcprobe, HealthBarCoreTests
README.md                      User-facing docs
HANDOVER.md                    This file
LICENSE                        MIT, © Jan Szalinski
.github/workflows/ci.yml       Build + test on push to main and on PRs
.github/workflows/release.yml  Tag v* → build on macOS runner → attach zip to Release
Resources/
  icon-source.png              Original 1254×1254 artwork
  AppIcon.icns                 Generated, 10 sizes, bundled by build-app.sh
scripts/
  build-app.sh                 Assembles + ad-hoc signs the .app   ← primary build
  make-icon.sh                 PNG → .icns, with optional centre crop
  notarize.sh                  Developer ID signing + notarisation (UNTESTED, §8.3)

Sources/
  HealthBarCore/               Pure logic, no SwiftUI. Reusable, testable.
    Engine/
      StatProvider.swift       Protocol every data source conforms to
      ProviderRegistry.swift   Assembles all providers — the app's stat surface
      StatsEngine.swift        Polling loop, publishes readings
    Model/
      StatID.swift             Enum of all 24 stats + display metadata
      Preferences.swift        Which stats show, in what order (UserDefaults)
      AppSettings.swift        App-wide settings + RuntimeSettings bridge
    Providers/                 One file per data domain (8 files)
    SMC/
      SMC.swift                Raw IOKit SMC access (80-byte struct protocol)
      SMCSensors.swift         Runtime key discovery + classification
    System/
      SystemInfo.swift         sysctl wrappers, model name
      CPUTopology.swift        P/E core map from IODeviceTree
      CPUUsage.swift           host_processor_info sampling
      PowerStateMonitor.swift  AC + Low Power Mode, event-driven
    Support/
      RateMeter.swift          Cumulative counters → rate (disk, network)
      Format.swift             ALL number formatting. Unit rules live here.
      LaunchAtLogin.swift      SMAppService wrapper
      Log.swift                os.Logger, warn-once semantics

  HealthBar/                   SwiftUI app target
    HealthBarApp.swift         @main, AppDelegate, ⌘, command
    AppState.swift             Shared singleton: engine + prefs + settings + power
    SettingsWindow.swift       Hand-managed NSWindow for Settings
    Diagnostics.swift          Headless self-test harness (§7)
    Views/
      MenuBarLabel.swift       Thin SwiftUI wrapper
      MenuBarRow.swift         ★ Layout + AppKit drawing of the menu bar row
      ExpandedView.swift       The click-through panel
      SettingsView.swift       4-tab settings
      WindowVisibilityReader.swift  Tells the engine whether the panel is open

  smcprobe/main.swift          CLI for SMC exploration (dump/keys/load/verify)
```

**`MenuBarRow.swift` is the most subtle file in the project.** Read §6.1 before
touching it.

---

## 4. Architecture

### 4.1 Data flow

```
ProviderRegistry.makeAll()
        │  (8 providers, each claiming one or more StatIDs)
        ▼
   StatsEngine ──── Timer (0.5s × refresh multiplier, .common run loop mode)
        │             │
        │             └─ each StatID re-read only when its own interval elapsed
        │                (StatID.refreshInterval: 1s CPU … 60s battery health)
        │
        ├─ polls providers on a background DispatchQueue (qos: .utility)
        └─ publishes to two ReadingFeeds on @MainActor, only when values change
                │
                ├─ menuBarFeed ► MenuBarLabel → MenuBarRow → NSImage → menu bar
                └─ panelFeed ──► ExpandedView (full list), only while it is open

   Preferences  → which stats are visible, and their order
   AppSettings  → units, appearance, refresh rate, menu bar layout
   RuntimeSettings → thread-safe mirror of the few settings providers need
```

**Only what is on screen is polled.** `MenuBarExtra` keeps the panel's view and
window alive while the panel is closed, so publishing to it lays out the whole
list for nobody. `WindowVisibilityReader` watches the window's occlusion state
and sets `StatsEngine.isPanelOpen`; while that is false only `menuBarStats` are
read. Measured side by side in Low Power Mode, panels closed: 1.72% of a core
before, 0.48% after. Do not observe a feed from the `App` struct: that
re-evaluates the panel on every menu bar reading.

A consequence for providers: any subset of stats may be read, at any time, after
any gap. A provider must not rely on a sibling stat being read first, and rates
must discard a stale baseline (`RateMeter.maximumInterval`) and return
`.measuring`, which the engine retries on the next tick.

### 4.2 Key types

**`StatProvider`** — the extension point. To add a stat: add a case to
`StatID`, implement or extend a provider, register it in `ProviderRegistry`.

```swift
protocol StatProvider: AnyObject {
    var stats: [StatID] { get }
    func isAvailable(_ id: StatID) -> Bool   // false ⇒ hidden entirely
    func read(_ id: StatID) -> StatReading   // .unavailable ⇒ shows "–"
}
```

**Availability vs failure is a deliberate distinction:**
- `isAvailable == false` → the hardware doesn't exist (fanless Mac, desktop
  with no battery). The stat is hidden from the UI completely.
- `read` returns `.unavailable` → hardware exists but this read failed. Shows
  `–` and logs **once** (`StatsEngine.loggedFailures`) so a permanently broken
  sensor doesn't spam the log every tick.

**`StatReading`** carries two strings: `compact` (menu bar, e.g. `42%`) and
`detail` (panel, e.g. `42.5% · P 12% · E 60%`).

**`RuntimeSettings`** (in `AppSettings.swift`) exists for one reason:
`AppSettings` is `@MainActor`-bound because it drives SwiftUI, but providers
run on a background queue. The handful of values they need (temperature unit,
network unit, refresh multiplier) are mirrored there behind an `NSLock`.

### 4.3 Concurrency model

- `StatsEngine`, `Preferences`, `AppSettings`, `PowerStateMonitor`, `AppState`
  are all `@MainActor`.
- Provider `read()` calls happen on a background queue; providers use `NSLock`
  for their own mutable state (rate counters etc.).
- Package uses `swiftLanguageMode(.v5)` to avoid Swift 6 strict-concurrency
  churn. Migrating to v6 mode is possible but not attempted.

---

## 5. How each stat is obtained

| Stat | Source | Notes |
|---|---|---|
| CPU usage | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` | Cumulative ticks, diffed |
| P/E core split | **IODeviceTree** `cluster-type` + `logical-cpu-id` | §6.2 |
| CPU/GPU temp | SMC keys `Tp*`/`Te*`/`Tg*` | §6.3 |
| Fan RPM | SMC keys `F*Ac` | Zero keys on fanless Macs |
| GPU usage | `IOAccelerator` → `PerformanceStatistics["Device Utilization %"]` | No public API exists |
| Memory | `host_statistics64(HOST_VM_INFO64)` | §6.5 for the formula |
| Swap | `sysctl vm.swapusage` | |
| Memory pressure | `sysctl kern.memorystatus_vm_pressure_level` | 1/2/4 = OK/WARN/CRIT |
| Disk free | `URLResourceValues.volumeAvailableCapacityForImportantUsage` | Matches Finder |
| Disk throughput | `IOBlockStorageDriver` statistics, diffed | |
| Network | `sysctl` `IFMIB_IFDATA` counters, diffed per interface | §6.9. Skips lo/gif/stf/bridge/utun |
| Battery | `IOPowerSources` + `AppleSmartBattery` IORegistry | §6.6 |
| Power draw | SMC key `PSTR` (system total watts) | Falls back to battery amperage×voltage |
| Thermal state | `ProcessInfo.thermalState` | |
| Uptime | `sysctl kern.boottime` | `systemUptime` excludes sleep: 5 d vs a real 38 d |
| Top processes | `proc_listallpids` + `proc_pidinfo(PROC_PIDTASKALLINFO)` | §6.4 — unit trap. Own processes only; others need root |

---

## 6. Hard-won platform findings

**This is the highest-value section of this document.** Each item below cost
real debugging time, and several are not documented by Apple. Re-deriving them
is expensive; ignoring them will silently reintroduce the bug.

### 6.1 `MenuBarExtra` discards modifiers on its label

Four separate, independently-discovered behaviours:

1. **It won't install a status item for a non-bundled executable.** (See §2.)

2. **A multi-view label is clipped to its first child.** An `HStack` of three
   `Text` views rendered only the first stat — silently, with no warning. The
   row appeared to work but showed one value.

3. **`.frame(width:)` and `.monospacedDigit()` are ignored on the label.**
   Proven by measurement: with `.monospacedDigit()` applied, the status item
   measured **233 pt** when CPU read `12%` and **231 pt** when it read `11%`.
   If digits were equal width, those would be identical. A pinned
   `.frame(width: 187)` had no effect at all — the item stayed 233.

4. **SwiftUI rebuilds `NSApp.mainMenu` after `applicationDidFinishLaunching`.**
   A hand-installed `NSMenu` is silently discarded, even when installed on the
   next run loop pass. `⌘,` must be registered via SwiftUI's own API:

   ```swift
   .commands {
       CommandGroup(replacing: .appSettings) {
           Button("Settings…") { SettingsWindow.shared.show() }
               .keyboardShortcut(",", modifiers: .command)
       }
   }
   ```

**Consequence:** the menu bar row is **not** SwiftUI text. `MenuBarRow.image()`
draws it manually into a template `NSImage`, which is the only way to control
geometry. Do not "simplify" this back to `Text` — it will reintroduce the
jitter bug.

Three drawing details that matter:

- **Use `NSImage(size:flipped:drawingHandler:)`, not `lockFocus()`.**
  `lockFocus` can bake a 1× bitmap that Retina then stretches, producing thin,
  washed-out glyphs.
- **Keep the image under `NSStatusBar.system.thickness` (22 pt).** AppKit
  scales an oversized status item image *down* to fit, shrinking the text with
  it. `MenuBarRow.contentHeight` is 18, growing to at most the bar thickness
  for large fonts, which 18 pt would clip.
- **Match `NSFont.menuBarFont(ofSize: 0).pointSize`** — 13 pt on this machine.
  Drawing at 11 pt looked visibly smaller than neighbouring menu bar items.
  `AppSettings.systemMenuBarFontSize` reads it dynamically.

### 6.2 Fixed-width columns (why the row never resizes)

The row must never change width, or every menu bar item to its left shifts when
a number gains a digit.

Each `StatID` declares `menuBarWidestValue` (e.g. `"100%"`, `"12.3 Mbps"`).
Column width = label width + widest-value width. Values are drawn **left-
aligned** immediately after the label, with the slack trailing into the gutter.

> Right-aligning was tried first and rejected: it put the slack *between the
> label and its number*, which looked disconnected and "spaced out".

**Consequence:** the gap before a separator glyph is wider than the gap after
it. Centring on the visible text would make the separator drift as values
change digits — reintroducing movement. This asymmetry is a deliberate
trade-off, not a bug.

**Also useful:** `U+2007 FIGURE SPACE` is exactly digit-width (**6.9932 pt**,
identical to `0` in the system font). An ordinary space is **3.1582 pt**. This
is why naive space-padding does not produce stable widths.
`Format.padded(_:to:)` uses figure space and is still used for diagnostic text
output.

### 6.3 SMC access

`SMC.swift` implements the classic `AppleSMC` IOKit protocol (adapted from
beltex/SMCKit and exelban/stats, both MIT — attributed in source comments).

- **`SMCParamStruct` must be exactly 80 bytes.** Swift lays out a nested
  9-byte struct differently from C's 12; the explicit `padding: UInt16` field
  forces a match. `smcprobe` asserts `MemoryLayout.stride == 80`.
- **Reading needs no privileges. Only *writing* does.** This app never writes.
  This is the entire reason it works without `sudo` where `powermetrics` cannot.
- **No hardcoded per-chip key table.** Apple silicon SMC keys are undocumented
  and vary by generation. `SMCSensors` enumerates the chip's own key list at
  startup (`#KEY` → `key(at:)`) and classifies by family prefix:
  `Tp`/`Te` = processor, `Tg` = graphics, `TB*T` = battery, `F*Ac` = fan.
  M3 is the exception (`Tf0`/`Tf4` CPU, `Tf1`/`Tf2` GPU), taken from
  exelban/stats and **never tested on an M3**.
  Keys returning values outside 10–125 °C are discarded.

**The processor/graphics split was verified empirically, not assumed.**
`smcprobe load` samples all temperature keys, applies a 20-second all-core
load, and re-samples. Result on M4: every `Tp*`/`Te*` key rose **14–17 °C**
while every `Tg*` key stayed flat. That is the evidence behind the
classification.

Measured on the M4 (Mac16,13): **2285 total keys**, 55 CPU-temperature keys,
18 GPU-temperature keys, 3 battery-temperature keys, **0 fan keys** (fanless).

### 6.4 ⚠️ `proc_taskinfo` CPU times are NOT nanoseconds

`pti_total_user` / `pti_total_system` are in **mach absolute time units**. On
Apple silicon the timebase is `125/3`, so treating them as nanoseconds
under-reports CPU by **41.67×**.

Symptom when wrong: top process showed `2%` where `ps` showed `99.5%`.

```swift
var timebase = mach_timebase_info_data_t()
mach_timebase_info(&timebase)
let secondsPerUnit = Double(timebase.numer) / Double(timebase.denom) / 1e9
```

Implemented as `ProcessSampler.machTimeToSeconds` in `SystemProvider.swift`.

### 6.5 Memory uses binary units; disk and network use decimal

- **`Format.memory()`** — powers of **1024**. RAM is quoted in binary units:
  17,179,869,184 bytes is the "16 GB" that Apple and Activity Monitor report.
  Formatting it decimally yields a baffling "17 GB".
- **`Format.bytes()`** — powers of **1000**, for disk and network, matching
  Finder and how link speeds are quoted.

Do not unify these. The bug was shipped once and reported by the user.

Memory-used formula matches Activity Monitor:

```
used = (internal_page_count − purgeable_count + wire_count + compressor_page_count) × pageSize
```

Cross-checked against `vm_stat`: 16 GB total, 8.6 GB used, 54% — matching the
app's 8.7 GB / 54%.

### 6.6 Battery health does not match System Settings, and cannot

App reports **92.8%** (`NominalChargeCapacity 5348 / DesignCapacity 5760`).
System Settings reports **96%**. `FullChargeCapacity` (5204) gives 90.3% —
also not a match.

Apple applies its own calibration on Apple silicon that is **not exposed
through IOKit**. Third-party tools (coconutBattery etc.) differ from System
Settings for the same reason. The app shows the raw design-capacity ratio and
prints the mAh figures alongside so the basis is visible. **This is not a bug
to fix.**

Note also: `NominalChargeCapacity` and `DesignCapacity` live in the **nested
`BatteryData` dictionary**, not at the top level of `AppleSmartBattery`.

### 6.7 P/E core mapping comes from the device tree

`IOPlatformDevice` entries expose `cluster-type` (`"P"`/`"E"`) and
`logical-cpu-id`. This is exact and chip-agnostic.

Measured on M4: **E-cores `[0,1,2,3,4,5]`, P-cores `[6,7,8,9]`** — efficiency
cores occupy the *low* indices. There is a `hw.perflevelN` sysctl fallback that
assumes this ordering, but the device tree read is authoritative and preferred.

### 6.8 Other traps

- **`NSApp` is `nil` during `App.init()`.** `AppState` is constructed while the
  SwiftUI `App` struct initialises, before `NSApplication` exists. Anything
  touching `NSApp` must wait for `applicationDidFinishLaunching` →
  `AppState.start()`.
- **`@Published` emits its current value on subscription.** Combine sinks in
  `AppState` need `.dropFirst()`, or they fire during init and hit the `NSApp`
  problem above.
- **`move(fromOffsets:toOffset:)` is a SwiftUI API.** `HealthBarCore` is
  deliberately UI-free, so `Preferences.move` reimplements SwiftUI's contract
  (destination is an index *before* removal).

### 6.9 Network counters are 32-bit almost everywhere

`getifaddrs` gives 32-bit counters, which wrap every 4 GB. `NET_RT_IFLIST2` looks
like the fix, since its struct is 64-bit, but macOS **truncates the values to 32
bits** for third-party processes: it returned 2,293,838,848 where `netstat`
showed 45,243,512,181. `IFMIB_IFDATA` returned the same bytes as `netstat`.

---

## 7. Verification harness

`swift test` covers the logic in `HealthBarCore`. The app itself is checked
through a built-in headless self-check, because **the menu bar cannot be screenshotted without Screen
Recording permission** (`screencapture` fails with "could not create image from
display"), and `CGWindowListCopyWindowInfo` does not reliably report status
item windows.

The app therefore reports on itself from inside its own process.

```bash
APP="./build/Health Bar.app/Contents/MacOS/HealthBar"

HEALTHBAR_DIAG=1 "$APP"                          # full report, 3 cycles, then exits
HEALTHBAR_DIAG=1 HEALTHBAR_DIAG_CYCLES=8 "$APP"  # more sample rounds
HEALTHBAR_DIAG=1 HEALTHBAR_DIAG_CAPTURE=/tmp/x "$APP"   # PNGs of what actually renders
HEALTHBAR_DIAG=1 HEALTHBAR_DIAG_SETTINGS=1 "$APP"       # open + measure Settings window
HEALTHBAR_DIAG=1 HEALTHBAR_DIAG_MUTATE=1 "$APP"         # toggle + reorder, check persistence
HEALTHBAR_DIAG_LOGIN=off "$APP"                         # unregister login item (one-way)
```

It reports: status item presence/width/level, the VoiceOver label, activation policy, key
equivalents, all settings, power state, the auto-switch truth table, row-width
stability across synthetic values, and every stat's live reading per cycle.

`HEALTHBAR_DIAG_LOGIN` is deliberately **one-way** — it can disable
start-at-login but never enable it, so a test run cannot quietly add a login
item to the developer's machine.

Opening the panel can't be scripted from inside the process: the status item's
button has no action, and synthetic mouse events are ignored. Click it for real
and watch the engine follow:

```bash
log stream --info --predicate 'subsystem == "com.healthbar"'
```

### 7.1 `@State` is a macro and needs full Xcode

This was written on a machine with **CommandLineTools, not full Xcode**. There `@State` resolves to
`SwiftUIMacros.StateMacro`, whose plugin ships only with Xcode:

```
error: external macro implementation type 'SwiftUIMacros.StateMacro' could not
be found for macro 'State()'
```

The codebase therefore **avoids `@State` entirely**. `SettingsView` uses a
computed `Binding` that reads `SMAppService` directly — which is more correct
anyway, since the user can change login-item state in System Settings.

The dev machine now has full Xcode, so `@State` would compile, but using it
breaks the build for anyone with CommandLineTools only.

### 7.2 ⚠️ Rendering SwiftUI views offscreen mutates real state

**A trap that caused actual damage during development.** The diagnostics
capture renders `SettingsView` into an `NSHostingView` to screenshot it.
SwiftUI **writes a control's resolved value back through its binding during
layout**. Rendering against the live settings object silently:

- rewrote the user's appearance to `dark`, separator to `slash`, font size to 15
- very likely registered a login item that nobody asked for

The fix, in `Diagnostics.captureSettings`: render against a **throwaway
`UserDefaults` suite** (`com.healthbar.capture-scratch`, deleted afterwards),
and pass `isCapture: true` so the login toggle becomes `.constant(...)` —
system state no suite can contain.

**If you add another offscreen render of a view containing controls, apply the
same isolation.**

### 7.3 Testing discipline

Do **not** generate real system load to test display logic. During development
ten busy loops were spawned to make a CPU percentage change digits; this pegged
all cores for ~6 minutes and drove the fanless M4 Air to **113 °C** — to test a
*string formatting* change.

`MenuBarRow` is deliberately separated from the view so width behaviour can be
exercised with **synthetic values**:

```
=== row width (drawn image) ===
  every value = 1%        -> 192.0 pt
  every value = 100%      -> 192.0 pt
  every value = –         -> 192.0 pt
  every value = 8.3 Kbps  -> 192.0 pt
  ✓ constant across all probes
```

### 7.4 Cross-checks performed

| Stat | App | System tool | Match |
|---|---|---|---|
| CPU usage | 22.1% | `top` 21.9% | ✅ |
| Memory | 8.7 GB / 54% | `vm_stat` 8.6 GB / 54% | ✅ |
| Top process | 99% | `ps` 97.6% | ✅ |
| Battery cycles | 105 | `system_profiler` 105 | ✅ |
| Battery health | 92.8% | System Settings 96% | ❌ by design (§6.6) |

---

## 8. Distribution

### 8.1 Release pipeline

`.github/workflows/release.yml` — pushing a `v*` tag builds on a `macos-15`
runner and attaches `HealthBar.zip` to a GitHub Release.

```bash
git tag v1.0.2 && git push origin v1.0.2
```

Packaging uses `ditto -c -k --keepParent`, **not `zip`** — plain `zip` mangles
`.app` bundle structure and breaks the code signature. Verified: signature
survives the round trip.

Version is derived from the git tag (`GITHUB_REF_NAME` with `v` stripped →
`VERSION=` → `build-app.sh`). Previously hardcoded to `1.0`, which meant every
release reported the same version.

### 8.2 Gatekeeper — the unsolved UX problem

The app is **ad-hoc signed only**. That signature is valid solely on the machine
that produced it. On any other Mac, Gatekeeper quarantines the download and
refuses to launch it — with the harsh *"app is damaged"* message, not the
friendlier "unidentified developer". Right-click → Open does **not** clear it.

Users must run:

```bash
xattr -dr com.apple.quarantine "/Applications/Health Bar.app"
```

Documented in the README and in generated release notes. It is a genuine
adoption barrier.

### 8.3 Notarisation (the real fix, not yet done)

`scripts/notarize.sh` is written and documented but **has never been executed**
— there is no Developer ID certificate on the machine
(`security find-identity -v -p codesigning` → 0 valid identities). Expect to
iterate on first run.

Requires Apple Developer Program ($99/yr). Four details the script handles that
commonly trip people up:

1. **Hardened runtime (`--options runtime`) is mandatory** or notarisation is
   rejected. Health Bar needs no entitlements alongside it — it doesn't JIT or
   load unsigned libraries, and the hardened runtime does not restrict IOKit.
2. **You staple the `.app`, not the zip.** Zips cannot hold a ticket.
3. **Re-zip *after* stapling**, or you ship an archive with no ticket.
4. **Notarisation ≠ signing.** Signing alone still trips Gatekeeper.

`notarytool` and `stapler` are present in CommandLineTools; full Xcode is not
required.

### 8.4 Routes that were evaluated and rejected

- **Mac App Store — impossible.** MAS mandates the App Sandbox, and **no
  sandbox entitlement exists for the SMC service**. `IOServiceOpen` on
  `AppleSMC` would fail, killing temperature and fan stats. Top-processes would
  also break (`proc_listallpids` on other processes is restricted). Not a
  limitation to engineer around — the app's core feature is incompatible with
  the sandbox.
- **Homebrew cask — built, then removed at user request.** A working cask and a
  tap repo existed and were deleted. If revisited: official `homebrew-cask`
  requires notability (~75+ stars) and would reject a new repo; a personal tap
  (`homebrew-<name>` repo) works instantly. Note **Homebrew 6 removed
  `--no-quarantine`**, so an unsigned cask still needs the manual `xattr` step.
- **Auto-update — not implemented.** Users must download and replace manually.
  Settings survive (they key off the bundle ID, which doesn't change).
  Sparkle is the obvious choice but genuinely wants a notarised app first.

---

## 9. Known issues and open items

### 9.1 Bugs

- **`mach_host_self()` leaks a port reference per call** (CPU and memory reads).
  Measured at one per CPU read. No visible effect seen, but it should be cached.

### 9.2 Cosmetic / by design

- Gap before a separator glyph is wider than after it (§6.2) — deliberate.
- App icon is a **square** illustration; macOS icons are rounded squares with a
  standard inset, so it sits slightly proud of neighbours in the Dock. Masking
  to Apple's shape is a small change if wanted.
- `actions/checkout@v4` logs a Node 20 deprecation warning. Bump to `@v5`.

### 9.3 Published release is behind

`v1.0.1` points at `4a05dd9`. The menu bar font fix, separator drawing and
spacing slider are on `main` but unreleased, and so are the fixes on
`fix/audit-findings` (uptime, network, polling, column widths and others).
**Cut `v1.0.2` once that branch is merged.**

### 9.4 Test coverage

`swift test` covers formatting, preferences, the refresh rules, rates, sensor
classification, engine polling and column widths. Not covered: anything in the
`HealthBar` app target, which relies on the diagnostics harness (§7).

### 9.5 Deferred feature work

- **Auto-update** (§8.4). Recommended order: notarise first, then Sparkle.
- **Intel support** — untested. No arm64-specific assumptions beyond SMC key
  families, but the mach timebase and P/E logic would need checking.
- **Menu bar "hide/show" behaviour** — the user reported unspecified "weird
  behaviour" and was going to send a video. Never diagnosed. Unknown scope.

---

## 10. Conventions

- **Comments explain *why*, not *what*.** Many comments in this codebase record
  a measurement or a rejected alternative (e.g. why the row is drawn, not laid
  out). Preserve them — they are the reason the bugs stay fixed.
- **British spelling** in prose and comments.
- **`HealthBarCore` must not import SwiftUI.** It is deliberately UI-free.
- **All formatting goes through `Format`.** Don't inline `String(format:)` for
  user-visible numbers; the unit rules in §6.5 must stay in one place.
- Commit messages: imperative subject, body explaining *why*, and where a fix
  was measurement-driven, the measurement is recorded in the message.
- Naming: `Health Bar` (with space) in anything a person reads; `HealthBar`
  (closed up) for identifiers, the executable, and modules.

---

## 11. Quick reference — things that will waste your time

| Symptom | Cause |
|---|---|
| App runs, nothing in menu bar | Ran the bare binary, not the `.app` (§2) |
| Menu bar shows only the first stat | `HStack` label clipped by `MenuBarExtra` (§6.1) |
| Row width changes as values change | Reverted to `Text`; must draw the image (§6.1) |
| Text looks thin/blurry | `lockFocus` instead of `drawingHandler` (§6.1) |
| Text looks too small | Image taller than 22 pt gets scaled down (§6.1) |
| `⌘,` does nothing | Hand-rolled `NSMenu`; use `CommandGroup` (§6.1) |
| Top process CPU ~41× too low | mach time units ≠ nanoseconds (§6.4) |
| RAM shows "17 GB" on a 16 GB Mac | Decimal formatter on memory (§6.5) |
| `@State` won't compile | CommandLineTools lacks the macro plugin (§7.1) |
| CPU use climbs while the panel is closed | Something publishes to the hidden panel (§4.1) |
| Crash on launch, `NSApp` nil | Touched `NSApp` during `App.init()` (§6.8) |
| Settings silently change themselves | Offscreen SwiftUI render writing bindings (§7.2) |
| Battery health ≠ System Settings | Apple calibration not exposed (§6.6) — not a bug |
| `.app` won't open on another Mac | Ad-hoc signature + quarantine (§8.2) |

---

## 12. Suggested first steps for a new agent

1. `./scripts/build-app.sh && open "build/Health Bar.app"` — see it working.
2. `HEALTHBAR_DIAG=1 "./build/Health Bar.app/Contents/MacOS/HealthBar"` — read
   the full self-report; it is the fastest way to understand the stat surface.
3. `./.build/debug/smcprobe verify` — see the sensor layer directly.
4. Read `MenuBarRow.swift` alongside §6.1 and §6.2.
5. Run `swift test`.
6. Merge `fix/audit-findings`, then cut `v1.0.2` (§9.3).
