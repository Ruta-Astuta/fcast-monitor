import AppKit
import MonitorCore
import SwiftUI

/// Hides the Dock icon even when launched as a bare binary and wires launch + wake monitoring.
@MainActor
final class MonitorAppDelegate: NSObject, NSApplicationDelegate {
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func registerWakeHandler(onWake: @escaping @MainActor () -> Void) {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                onWake()
            }
        }
    }
}

/// Renders a tiny non-template colored status dot so MenuBarExtra shows color next to monochrome SF Symbols.
@MainActor
private enum MenuBarDotRenderer {
    static func dotImage(for severity: TournamentHealthSeverity) -> NSImage {
        let size = NSSize(width: 7, height: 7)
        let image = NSImage(size: size)
        image.lockFocus()
        let color: NSColor = switch severity {
        case .green: NSColor.systemGreen
        case .amber: NSColor.systemOrange
        case .red: NSColor.systemRed
        }
        color.setFill()
        NSBezierPath(ovalIn: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()
        image.isTemplate = false
        return image
    }
}

@main
struct FcastMonitorApp: App {
    @NSApplicationDelegateAdaptor(MonitorAppDelegate.self) private var appDelegate
    private let store = MonitorStore.live()
    private let uiState = PopoverUIState()
    private let settingsDraft = SettingsDraft()

    init() {
        let s = store
        let delegate = appDelegate
        Task { @MainActor in
            s.start()
            await s.refreshCliTelemetry()
            delegate.registerWakeHandler {
                s.noteSystemWake()
                s.evaluateHeartbeat()
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(store: store, uiState: uiState)
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: MenuBarDotRenderer.dotImage(for: store.worstSeverity))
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
