import SwiftUI
import HealthBarCore

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var preferences: Preferences
    @ObservedObject var power: PowerStateMonitor

    /// Set when the view is being rendered for a screenshot rather than shown
    /// to a user. SwiftUI controls can write their resolved value back through
    /// a binding during layout, which for the login toggle would mean
    /// registering a login item as a side effect of taking a picture.
    var isCapture = false

    var body: some View {
        TabView {
            GeneralSettings(settings: settings, power: power, isCapture: isCapture)
                .tabItem { Label("General", systemImage: "gearshape") }

            MenuBarSettings(settings: settings)
                .tabItem { Label("Menu Bar", systemImage: "menubar.rectangle") }

            UnitsSettings(settings: settings)
                .tabItem { Label("Units", systemImage: "ruler") }

            AboutSettings(settings: settings, preferences: preferences)
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 460, height: 340)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @ObservedObject var settings: AppSettings
    /// Observed so the "currently …" note follows the live power state.
    @ObservedObject var power: PowerStateMonitor
    var isCapture = false

    private var state: AppState { AppState.shared }

    /// Read straight from `SMAppService` rather than mirrored into local state:
    /// the user can also flip this in System Settings, and the system can
    /// refuse the change, so the service is the only reliable source of truth.
    private var launchAtLogin: Binding<Bool> {
        guard !isCapture else { return .constant(LaunchAtLogin.isEnabled) }
        return Binding(
            get: { LaunchAtLogin.isEnabled },
            set: { settings.launchAtLoginError = LaunchAtLogin.set($0) }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle("Start Health Bar at login", isOn: launchAtLogin)

                if let error = settings.launchAtLoginError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if LaunchAtLogin.requiresApproval {
                    Label(
                        "Waiting for approval in System Settings › General › Login Items.",
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Section {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Picker("Update speed", selection: $settings.refreshRate) {
                    ForEach(RefreshRate.allCases, id: \.self) { rate in
                        Text(rate.title).tag(rate)
                    }
                }
                .pickerStyle(.segmented)

                Text(settings.refreshRate.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Switch to Fast on the power adapter", isOn: $settings.autoFastOnPower)
                Toggle("Switch to Battery saver in Low Power Mode", isOn: $settings.autoSaverInLowPower)

                if let reason = state.refreshOverrideReason {
                    Label(
                        "Currently \(state.effectiveRefreshRate.title) — \(reason).",
                        systemImage: "bolt.badge.clock"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Menu bar

private struct MenuBarSettings: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Show stat labels", isOn: $settings.showStatLabels)
                Text(settings.showStatLabels
                     ? "Shows \"CPU 24%\"."
                     : "Shows just \"24%\" — more compact, less obvious.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Separator", selection: $settings.separator) {
                    ForEach(SeparatorStyle.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }

                LabeledContent("Stat spacing") {
                    HStack {
                        Slider(value: $settings.menuBarStatSpacing, in: 2...30, step: 1)
                        Text(String(format: "%.0f pt", settings.menuBarStatSpacing))
                            .font(.caption.monospacedDigit())
                            .frame(width: 50, alignment: .trailing)
                    }
                }

                LabeledContent("Text size") {
                    HStack {
                        Slider(value: $settings.menuBarFontSize, in: 10...18, step: 0.5)
                        Text(String(format: "%.1f pt", settings.menuBarFontSize))
                            .font(.caption.monospacedDigit())
                            .frame(width: 50, alignment: .trailing)
                    }
                }

                Stepper(
                    "Show at most \(settings.maxMenuBarStats) stats",
                    value: $settings.maxMenuBarStats,
                    in: 1...10
                )
                Text("Anything past this collapses into a \"+N\" marker so the row can't crowd out other menu bar items.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Units

private struct UnitsSettings: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Picker("Temperature", selection: $settings.temperatureUnit) {
                    ForEach(TemperatureUnit.allCases, id: \.self) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .pickerStyle(.inline)
            }

            Section {
                Picker("Network speed", selection: $settings.networkUnit) {
                    ForEach(NetworkUnit.allCases, id: \.self) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .pickerStyle(.inline)

                Text("Internet plans are usually quoted in bits — 100 Mbps is 12.5 MB/s.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - About

private struct AboutSettings: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.system(size: 44))
                .foregroundStyle(.tint)

            Text("Health Bar")
                .font(.title2.bold())

            Text(settings.versionString)
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(spacing: 3) {
                Text("Running on \(SystemInfo.modelName)")
                Text("\(SystemInfo.chipBrand) · \(SystemInfo.memoryDescription) · \(SystemInfo.hardwareModel)")
                    .foregroundStyle(.tertiary)
                // The chip is detected, not required: sensor keys are read from
                // whatever chip is present, so this line describes this Mac
                // rather than a supported-hardware list.
                Text("Sensors detected automatically · works on any Apple silicon Mac")
                    .foregroundStyle(.tertiary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

            Divider().padding(.horizontal, 60)

            HStack(spacing: 12) {
                Button("Reset Settings") { settings.resetToDefaults() }
                Button("Reset Stat Layout") { preferences.resetToDefaults() }
            }

            Button("Quit Health Bar") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
