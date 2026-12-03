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
    var launchAtLogin: Bool = false
    var loginStatusNote: String?

    func load(from config: MonitorConfig) {
        socketPath = config.socketPath
        launchdLabel = config.launchdLabel
        plistPath = config.plistPath
    }
}

struct SettingsView: View {
    @Bindable var store: MonitorStore
    @Bindable var draft: SettingsDraft

    var body: some View {
        Form {
            Section("Metronome Daemon Connection") {
                TextField("Unix Socket Path", text: $draft.socketPath)
                TextField("launchd Label", text: $draft.launchdLabel)
                TextField("LaunchAgent Plist", text: $draft.plistPath)

                HStack {
                    Button("Apply Connection Settings") {
                        store.updateConfig(
                            MonitorConfig(
                                socketPath: draft.socketPath.trimmingCharacters(in: .whitespacesAndNewlines),
                                launchdLabel: draft.launchdLabel.trimmingCharacters(in: .whitespacesAndNewlines),
                                plistPath: draft.plistPath.trimmingCharacters(in: .whitespacesAndNewlines)
                            )
                        )
                    }
                    Spacer()
                    Button("Probe launchd") {
                        Task { await store.probeLaunchdFallback() }
                    }
                }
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
        .frame(width: 460)
        .onAppear {
            draft.load(from: store.config)
            refreshLoginItemStatus()
        }
    }

    private func refreshLoginItemStatus() {
        let status = SMAppService.mainApp.status
        draft.launchAtLogin = (status == .enabled)
        if Bundle.main.bundleURL.pathExtension != "app" {
            draft.loginStatusNote = "Run ./scripts/bundle.sh to use Launch at Login from FcastMonitor.app."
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
