import Foundation
import UserNotifications

/// High-signal daemon alerts surfaced via macOS Notification Center.
public enum MonitorAlertKind: Hashable, Sendable {
    case daemonCrashed(Int32)
    case budgetStop
    case watchdogAlert

    public var title: String {
        switch self {
        case .daemonCrashed:
            return "fcast Daemon Crashed"
        case .budgetStop:
            return "fcast Daily Budget Cap Reached"
        case .watchdogAlert:
            return "fcast Watchdog Alert"
        }
    }
}

/// Rate-limiting deduplicator preventing notification storms on flapping daemons or repeated ticks.
public struct AlertDeduplicator: Sendable {
    private let cooldownSeconds: TimeInterval
    private var lastSentByKind: [MonitorAlertKind: Date] = [:]

    public init(cooldownSeconds: TimeInterval = 300) {
        self.cooldownSeconds = max(cooldownSeconds, 1)
    }

    public mutating func shouldNotify(kind: MonitorAlertKind, now: Date = Date()) -> Bool {
        if let last = lastSentByKind[kind], now.timeIntervalSince(last) < cooldownSeconds {
            return false
        }
        lastSentByKind[kind] = now
        return true
    }

    public mutating func reset() {
        lastSentByKind.removeAll()
    }
}

/// Protocol seam for delivering native macOS notifications cleanly in production and tests.
public protocol AlertNotifier: Sendable {
    func requestAuthorizationIfNeeded() async
    func post(kind: MonitorAlertKind, body: String) async
}

/// Delivers native `UNUserNotificationCenter` banners when running inside a `.app` bundle.
public final class SystemAlertNotifier: AlertNotifier, Sendable {
    public init() {}

    private static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public func requestAuthorizationIfNeeded() async {
        guard Self.isBundledApp else { return }
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    public func post(kind: MonitorAlertKind, body: String) async {
        guard Self.isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = kind.title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "fcast-monitor-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}
