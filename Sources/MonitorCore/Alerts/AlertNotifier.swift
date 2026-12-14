import Foundation
import UserNotifications

/// High-signal daemon, tournament, and MAPE-K alerts surfaced via macOS Notification Center.
public enum MonitorAlertKind: Hashable, Sendable {
    case daemonCrashed(Int32)
    case daemonStalled
    case budgetStop
    case watchdogAlert
    case questionLifetime
    case questionAtRisk
    case questionMissed
    case submissionFailed
    case tournamentSyncFailed
    case tournamentDiscovered
    case maintenanceFallback
    case humanReviewRequested
    case emergencyReplan

    public var identifierSegment: String {
        switch self {
        case let .daemonCrashed(code): return "daemon_crashed_\(code)"
        case .daemonStalled: return "daemon_stalled"
        case .budgetStop: return "budget_stop"
        case .watchdogAlert: return "watchdog_alert"
        case .questionLifetime: return "question_lifetime"
        case .questionAtRisk: return "question_at_risk"
        case .questionMissed: return "question_missed"
        case .submissionFailed: return "submission_failed"
        case .tournamentSyncFailed: return "tournament_sync_failed"
        case .tournamentDiscovered: return "tournament_discovered"
        case .maintenanceFallback: return "maintenance_fallback"
        case .humanReviewRequested: return "human_review_requested"
        case .emergencyReplan: return "emergency_replan"
        }
    }

    public var title: String {
        switch self {
        case .daemonCrashed:
            return "fcast Daemon Crashed"
        case .daemonStalled:
            return "fcast Daemon Stalled"
        case .budgetStop:
            return "fcast Daily Budget Cap Reached"
        case .watchdogAlert:
            return "fcast Watchdog Alert"
        case .questionLifetime:
            return "fcast Question Window"
        case .questionAtRisk:
            return "fcast Question At Risk"
        case .questionMissed:
            return "fcast Question Missed"
        case .submissionFailed:
            return "fcast Submission Failed"
        case .tournamentSyncFailed:
            return "fcast Tournament Sync Failed"
        case .tournamentDiscovered:
            return "New Prize Tournament Discovered"
        case .maintenanceFallback:
            return "Daily Maintenance Fell Back"
        case .humanReviewRequested:
            return "MAPE-K Review Needed"
        case .emergencyReplan:
            return "Emergency Budget Re-Plan"
        }
    }
}

private struct AlertCooldownKey: Hashable, Sendable {
    let kind: MonitorAlertKind
    let subject: String
}

/// Rate-limiting deduplicator preventing notification storms while keeping per-subject alerts independent.
public struct AlertDeduplicator: Sendable {
    private let cooldownSeconds: TimeInterval
    private var lastSentByKey: [AlertCooldownKey: Date] = [:]

    public init(cooldownSeconds: TimeInterval = 300) {
        self.cooldownSeconds = max(cooldownSeconds, 1)
    }

    public mutating func shouldNotify(
        kind: MonitorAlertKind,
        subject: String = "_global",
        now: Date = Date()
    ) -> Bool {
        let key = AlertCooldownKey(kind: kind, subject: subject)
        if let last = lastSentByKey[key], now.timeIntervalSince(last) < cooldownSeconds {
            return false
        }
        lastSentByKey[key] = now
        return true
    }

    public mutating func reset() {
        lastSentByKey.removeAll()
    }
}

/// Protocol seam for delivering native macOS notifications cleanly in production and tests.
public protocol AlertNotifier: Sendable {
    func requestAuthorizationIfNeeded() async
    func post(kind: MonitorAlertKind, body: String) async
    func post(kind: MonitorAlertKind, subject: String, body: String) async
}

public extension AlertNotifier {
    func post(kind: MonitorAlertKind, subject: String, body: String) async {
        await post(kind: kind, body: body)
    }
}

/// Delivers native `UNUserNotificationCenter` banners keyed by `(kind, subject)` so repeated
/// updates for the same question or tournament replace instead of stacking.
public final class SystemAlertNotifier: AlertNotifier, Sendable {
    public init() {}

    private static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public static func notificationIdentifier(kind: MonitorAlertKind, subject: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let cleaned = subject.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let suffix = String(cleaned).isEmpty ? "_global" : String(cleaned)
        return "fcast-monitor.\(kind.identifierSegment).\(suffix)"
    }

    public func requestAuthorizationIfNeeded() async {
        guard Self.isBundledApp else { return }
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    public func post(kind: MonitorAlertKind, body: String) async {
        await post(kind: kind, subject: "_global", body: body)
    }

    public func post(kind: MonitorAlertKind, subject: String, body: String) async {
        guard Self.isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = kind.title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: Self.notificationIdentifier(kind: kind, subject: subject),
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}
