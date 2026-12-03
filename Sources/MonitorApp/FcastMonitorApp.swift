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
    private let store = MonitorStore()
    private let settingsDraft = SettingsDraft()

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(store: store)
                .task {
                    store.start()
                }
        } label: {
            Label("fcast", systemImage: store.healthState.symbolName)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store, draft: settingsDraft)
        }
    }
}
