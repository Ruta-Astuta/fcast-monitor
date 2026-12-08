import MonitorCore
import Observation
import ServiceManagement
import SwiftUI

/// `@Observable` draft state replacing `@State` so CLT-only builds without `SwiftUIMacros` compile cleanly.
@Observable
@MainActor
final class SettingsDraft {
    var dataRoot: String = ""
    var socketPathOverride: String = ""
    var launchdLabel: String = ""
    var plistPath: String = ""
    var fcastBinaryPath: String = ""
    var configPath: String = ""
    var showSpendInMenuBar: Bool = true
    var notificationsEnabled: Bool = true
    var launchAtLogin: Bool = false
    var isSyncingLoginToggle: Bool = false
    var showResetConfirmation: Bool = false
    var loginStatusNote: String?
    var savedNote: String?

    func load(from config: MonitorConfig) {
        dataRoot = config.dataRoot
        let derived = MonitorConfig.derivedSocketPath(forDataRoot: config.dataRoot)
        socketPathOverride = (config.socketPath == derived) ? "" : config.socketPath
        launchdLabel = config.launchdLabel
        plistPath = config.plistPath
        fcastBinaryPath = config.fcastBinaryPath
        configPath = config.configPath ?? ""
        showSpendInMenuBar = config.showSpendInMenuBar
        notificationsEnabled = config.notificationsEnabled
    }

    var effectiveSocketPath: String {
        let ov = socketPathOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ov.isEmpty { return ov }
        let root = dataRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        return MonitorConfig.derivedSocketPath(forDataRoot: root)
    }
}

struct SettingsView: View {
    @Bindable var store: MonitorStore
    @Bindable var draft: SettingsDraft

    var body: some View {
        Form {
            Section("Metronome Daemon & CLI Paths") {
                pathField(
                    label: "fcast Binary",
                    text: $draft.fcastBinaryPath,
                    exists: FileManager.default.isExecutableFile(atPath: draft.fcastBinaryPath.trimmed)
                )
                pathField(
                    label: "Data Root",
                    text: $draft.dataRoot,
                    exists: FileManager.default.fileExists(atPath: draft.dataRoot.trimmed)
                )
                LabeledContent("Derived Socket") {
                    Text(draft.effectiveSocketPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                TextField("Socket Override (optional)", text: $draft.socketPathOverride)
                pathField(
                    label: "Config TOML (optional)",
                    text: $draft.configPath,
                    exists: draft.configPath.trimmed.isEmpty || FileManager.default.fileExists(atPath: draft.configPath.trimmed)
                )
                TextField("launchd Label", text: $draft.launchdLabel)
                pathField(
                    label: "LaunchAgent Plist",
                    text: $draft.plistPath,
                    exists: FileManager.default.fileExists(atPath: draft.plistPath.trimmed)
                )

                HStack {
                    Button("Save & Apply") {
                        applyPathsConfig()
                        draft.savedNote = "Settings saved to UserDefaults."
                        Task { await store.refreshCliTelemetry() }
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Detect from LaunchAgent") {
                        if let spec = LaunchAgentPlistReader.read(atPath: draft.plistPath.trimmed) {
                            if let r = spec.dataRoot { draft.dataRoot = r }
                            if let b = spec.binaryPath { draft.fcastBinaryPath = b }
                            if let c = spec.configPath { draft.configPath = c }
                            if let l = spec.label { draft.launchdLabel = l }
                            draft.socketPathOverride = ""
                            draft.savedNote = "Loaded paths from LaunchAgent plist."
                        } else {
                            let def = MonitorConfig.discoverDefault()
                            draft.load(from: def)
                            draft.savedNote = "Plist not found; applied default discovery."
                        }
                    }

                    Spacer()

                    Button("Reset Defaults…", role: .destructive) {
                        draft.showResetConfirmation = true
                    }
                }

                if let saved = draft.savedNote {
                    Text(saved)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Menu Bar & Alerts (Applied Immediately)") {
                Toggle("Show Coverage & Status in Menu Bar", isOn: $draft.showSpendInMenuBar)
                    .onChange(of: draft.showSpendInMenuBar) { _, _ in
                        applyPathsConfig()
                    }
                Toggle("macOS Notifications (Alerts & MAPE-K)", isOn: $draft.notificationsEnabled)
                    .onChange(of: draft.notificationsEnabled) { _, _ in
                        applyPathsConfig()
                    }
            }

            Section("Startup") {
                Toggle("Launch Monitor at Login", isOn: $draft.launchAtLogin)
                    .onChange(of: draft.launchAtLogin) { _, enabled in
                        guard !draft.isSyncingLoginToggle else { return }
                        updateLoginItem(enabled: enabled)
                    }

                if let note = draft.loginStatusNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(width: 540)
        .onAppear {
            draft.load(from: store.config)
            refreshLoginItemStatus()
        }
        .confirmationDialog(
            "Reset monitor settings to discovered defaults?",
            isPresented: $draft.showResetConfirmation
        ) {
            Button("Reset Defaults", role: .destructive) {
                let def = MonitorConfig.discoverDefault()
                draft.load(from: def)
                store.updateConfig(def)
                draft.savedNote = "Restored defaults."
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func pathField(label: String, text: Binding<String>, exists: Bool) -> some View {
        HStack {
            TextField(label, text: text)
            Image(systemName: exists ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(exists ? .green : .orange)
                .accessibilityLabel(exists ? "\(label) found" : "\(label) missing")
        }
    }

    private func applyPathsConfig() {
        let trimmedCfg = draft.configPath.trimmed
        store.updateConfig(
            MonitorConfig(
                socketPath: draft.effectiveSocketPath,
                launchdLabel: draft.launchdLabel.trimmed,
                plistPath: draft.plistPath.trimmed,
                fcastBinaryPath: draft.fcastBinaryPath.trimmed,
                dataRoot: draft.dataRoot.trimmed,
                configPath: trimmedCfg.isEmpty ? nil : trimmedCfg,
                showSpendInMenuBar: draft.showSpendInMenuBar,
                notificationsEnabled: draft.notificationsEnabled
            )
        )
    }

    private func refreshLoginItemStatus() {
        draft.isSyncingLoginToggle = true
        defer { draft.isSyncingLoginToggle = false }
        let status = SMAppService.mainApp.status
        draft.launchAtLogin = (status == .enabled)
        if Bundle.main.bundleURL.pathExtension != "app" {
            draft.loginStatusNote = "Launch FcastMonitor.app from Applications to enable Launch at Login."
        } else {
            draft.loginStatusNote = nil
        }
    }

    private func updateLoginItem(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
                draft.loginStatusNote = "Registered FcastMonitor.app for login startup."
            } else {
                try SMAppService.mainApp.unregister()
                draft.loginStatusNote = "Unregistered login startup."
            }
        } catch {
            draft.loginStatusNote = "SMAppService requires a bundled .app: \(error.localizedDescription)"
            draft.isSyncingLoginToggle = true
            draft.launchAtLogin = (SMAppService.mainApp.status == .enabled)
            draft.isSyncingLoginToggle = false
        }
    }
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
