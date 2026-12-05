import MonitorCore
import Observation
import ServiceManagement
import SwiftUI

/// `@Observable` draft state replacing `@State` so CLT-only builds without `SwiftUIMacros` compile cleanly.
@Observable
@MainActor
final class SettingsDraft {
    var socketPath: String = ""
    var launchdLabel: String = ""
    var plistPath: String = ""
    var fcastBinaryPath: String = ""
    var dataRoot: String = ""
    var showSpendInMenuBar: Bool = true
    var notificationsEnabled: Bool = true
    var launchAtLogin: Bool = false
    var loginStatusNote: String?
    var savedNote: String?

    func load(from config: MonitorConfig) {
        socketPath = config.socketPath
        launchdLabel = config.launchdLabel
        plistPath = config.plistPath
        fcastBinaryPath = config.fcastBinaryPath
        dataRoot = config.dataRoot
        showSpendInMenuBar = config.showSpendInMenuBar
        notificationsEnabled = config.notificationsEnabled
    }
}

struct SettingsView: View {
    @Bindable var store: MonitorStore
    @Bindable var draft: SettingsDraft

    var body: some View {
        Form {
            Section("Metronome Daemon & CLI Paths") {
                TextField("fcast Binary", text: $draft.fcastBinaryPath)
                TextField("Data Root", text: $draft.dataRoot)
                TextField("Unix Socket Path", text: $draft.socketPath)
                TextField("launchd Label", text: $draft.launchdLabel)
                TextField("LaunchAgent Plist", text: $draft.plistPath)

                HStack {
                    Button("Save & Apply") {
                        store.updateConfig(
                            MonitorConfig(
                                socketPath: draft.socketPath.trimmingCharacters(in: .whitespacesAndNewlines),
                                launchdLabel: draft.launchdLabel.trimmingCharacters(in: .whitespacesAndNewlines),
                                plistPath: draft.plistPath.trimmingCharacters(in: .whitespacesAndNewlines),
                                fcastBinaryPath: draft.fcastBinaryPath.trimmingCharacters(in: .whitespacesAndNewlines),
                                dataRoot: draft.dataRoot.trimmingCharacters(in: .whitespacesAndNewlines),
                                showSpendInMenuBar: draft.showSpendInMenuBar,
                                notificationsEnabled: draft.notificationsEnabled
                            )
                        )
                        draft.savedNote = "Settings persisted to UserDefaults."
                        Task { await store.refreshCliTelemetry() }
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Probe launchd") {
                        Task { await store.probeLaunchdFallback() }
                    }

                    Spacer()

                    Button("Reset Defaults") {
                        let def = MonitorConfig()
                        draft.load(from: def)
                        store.updateConfig(def)
                        draft.savedNote = "Restored defaults."
                    }
                }

                if let saved = draft.savedNote {
                    Text(saved)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Menu Bar & Alerts") {
                Toggle("Show Daily Spend in Menu Bar", isOn: $draft.showSpendInMenuBar)
                Toggle("macOS Crash & Budget Stop Notifications", isOn: $draft.notificationsEnabled)
            }

            Section("Startup") {
                Toggle("Launch Monitor at Login", isOn: $draft.launchAtLogin)
                    .onChange(of: draft.launchAtLogin) { _, enabled in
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
        .frame(width: 500)
        .onAppear {
            draft.load(from: store.config)
            refreshLoginItemStatus()
        }
    }

    private func refreshLoginItemStatus() {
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
            draft.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }
}
