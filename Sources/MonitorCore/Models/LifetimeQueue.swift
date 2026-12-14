import Foundation

/// Optional v2 extension shared by monitor.snapshot and tournament_status.
public struct LifetimeQueue: Codable, Sendable, Equatable {
    public let asOfMs: Int64
    public let activeCount: Int
    public let awaitingCount: Int
    public let overdueCount: Int
    public let unknownCount: Int
    public let active: [QuestionClock]
    public let awaiting: [QuestionClock]

    enum CodingKeys: String, CodingKey {
        case asOfMs = "as_of_ms"
        case activeCount = "active_count"
        case awaitingCount = "awaiting_count"
        case overdueCount = "overdue_count"
        case unknownCount = "unknown_count"
        case active, awaiting
    }
}

public struct QuestionClock: Codable, Sendable, Equatable, Identifiable {
    public let questionId: String
    public let version: String
    public let observedMs: Int64
    public let openMs: Int64?
    public let closeMs: Int64?
    public let scoringMs: Int64?
    public let eventCutoffMs: Int64?
    public let resolveMs: Int64?
    public let remainingPercent: Double?
    public let resolutionRemainingPercent: Double?
    public let overdue: Bool
    public var id: String { questionId }

    enum CodingKeys: String, CodingKey {
        case questionId = "question_id"
        case version, overdue
        case observedMs = "observed_ms"
        case openMs = "open_ms"
        case closeMs = "close_ms"
        case scoringMs = "scoring_ms"
        case eventCutoffMs = "event_cutoff_ms"
        case resolveMs = "resolve_ms"
        case remainingPercent = "remaining_percent"
        case resolutionRemainingPercent = "resolution_remaining_percent"
    }

    public func countdown(to end: Int64?, at now: Int64) -> String {
        guard let end else { return "unknown" }
        let (ms, overflow) = end.subtractingReportingOverflow(now)
        guard !overflow else { return "unknown" }
        guard ms > 0 else { return "due" }
        let minutes = ms / 60_000
        if minutes < 1 { return "<1m" }
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 1440 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes / 1440)d \((minutes / 60) % 24)h"
    }
}

public struct LifetimeAlert: Decodable, Sendable {
    public let threshold: String
    public let version: String
    public var message: String? {
        switch threshold {
        case "25", "10", "2": return "At most \(threshold)% of the scoring window remains."
        case "24h": return "The scoring cutoff is within 24 hours."
        case "overdue": return "Scheduled resolution passed. Check for a published outcome."
        default: return nil
        }
    }
}
