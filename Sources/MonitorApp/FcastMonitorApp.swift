import AppKit
import MonitorCore
import SwiftUI

/// Hides the Dock icon even when launched as a bare binary via `swift run MonitorApp`.
@MainActor
final class MonitorAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct FcastMonitorApp: App {
    @NSApplicationDelegateAdaptor(MonitorAppDelegate.self) private var appDelegate
    private let store = MonitorStore.live()
    private let uiState = PopoverUIState()
    private let settingsDraft = SettingsDraft()

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(store: store, uiState: uiState)
                .task {
                    store.start()
                    await store.refreshCliTelemetry()
                }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: store.healthState.symbolName)
                if !store.menuBarTitle.isEmpty {
                    Text(store.menuBarTitle)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store, draft: settingsDraft)
        }
    }
}
