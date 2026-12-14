import Foundation

/// 4-tier billing-cycle pacing policy matching `fcast_infra::daemon::BillingPacingTier`.
public enum BillingPacingTier: String, Codable, Sendable, CaseIterable, Equatable {
    case full = "Full"
    case economy = "Economy"
    case minimal = "Minimal"
    case stop = "Stop"

    public var badgeLabel: String {
        rawValue
    }
}

/// Exact job queue counts matching `fcast_infra::jobs::JobQueueCounts`.
public struct JobQueueCounts: Codable, Sendable, Equatable {
    public let queued: Int
    public let running: Int
    public let succeeded: Int
    public let failed: Int
    public let cancelled: Int
    public let deadLetter: Int

    public init(
        queued: Int = 0,
        running: Int = 0,
        succeeded: Int = 0,
        failed: Int = 0,
        cancelled: Int = 0,
        deadLetter: Int = 0
    ) {
        self.queued = queued
        self.running = running
        self.succeeded = succeeded
        self.failed = failed
        self.cancelled = cancelled
        self.deadLetter = deadLetter
    }

    enum CodingKeys: String, CodingKey {
        case queued
        case running
        case succeeded
        case failed
        case cancelled
        case deadLetter = "dead_letter"
    }
}

/// Deterministic cycle summary emitted by `MetronomeSupervisor::run_single_cycle`.
public struct DaemonTickSummary: Codable, Sendable, Equatable {
    public let asOfUtc: String
    public let pacingTier: BillingPacingTier
    public let activeWorkflowName: String
    public let watchdogAlerts: Int
    public let leasesReclaimed: Int
    public let jobsDeadLettered: Int
    public let totalConsumerEventsDispatched: Int
    public let eventsDispatchedByConsumer: [String: Int]
    public let jobsExecutedByLane: [String: Int]
    public let jobsDeferredByBudget: Int
    public let durabilitySkips: Int
    public let backupPath: String?
    public let udsEventsBroadcast: Int
    public let udsSubscribersEvicted: Int
    public let shadowBatchEnqueued: Bool

    public init(
        asOfUtc: String,
        pacingTier: BillingPacingTier,
        activeWorkflowName: String,
        watchdogAlerts: Int,
        leasesReclaimed: Int,
        jobsDeadLettered: Int,
        totalConsumerEventsDispatched: Int,
        eventsDispatchedByConsumer: [String: Int],
        jobsExecutedByLane: [String: Int],
        jobsDeferredByBudget: Int,
        durabilitySkips: Int,
        backupPath: String?,
        udsEventsBroadcast: Int,
        udsSubscribersEvicted: Int,
        shadowBatchEnqueued: Bool = false
    ) {
        self.asOfUtc = asOfUtc
        self.pacingTier = pacingTier
        self.activeWorkflowName = activeWorkflowName
        self.watchdogAlerts = watchdogAlerts
        self.leasesReclaimed = leasesReclaimed
        self.jobsDeadLettered = jobsDeadLettered
        self.totalConsumerEventsDispatched = totalConsumerEventsDispatched
        self.eventsDispatchedByConsumer = eventsDispatchedByConsumer
        self.jobsExecutedByLane = jobsExecutedByLane
        self.jobsDeferredByBudget = jobsDeferredByBudget
        self.durabilitySkips = durabilitySkips
        self.backupPath = backupPath
        self.udsEventsBroadcast = udsEventsBroadcast
        self.udsSubscribersEvicted = udsSubscribersEvicted
        self.shadowBatchEnqueued = shadowBatchEnqueued
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.asOfUtc = try c.decode(String.self, forKey: .asOfUtc)
        self.pacingTier = try c.decode(BillingPacingTier.self, forKey: .pacingTier)
        self.activeWorkflowName = try c.decode(String.self, forKey: .activeWorkflowName)
        self.watchdogAlerts = try c.decode(Int.self, forKey: .watchdogAlerts)
        self.leasesReclaimed = try c.decode(Int.self, forKey: .leasesReclaimed)
        self.jobsDeadLettered = try c.decode(Int.self, forKey: .jobsDeadLettered)
        self.totalConsumerEventsDispatched = try c.decode(Int.self, forKey: .totalConsumerEventsDispatched)
        self.eventsDispatchedByConsumer = try c.decode([String: Int].self, forKey: .eventsDispatchedByConsumer)
        self.jobsExecutedByLane = try c.decode([String: Int].self, forKey: .jobsExecutedByLane)
        self.jobsDeferredByBudget = try c.decode(Int.self, forKey: .jobsDeferredByBudget)
        self.durabilitySkips = try c.decode(Int.self, forKey: .durabilitySkips)
        self.backupPath = try c.decodeIfPresent(String.self, forKey: .backupPath)
        self.udsEventsBroadcast = try c.decode(Int.self, forKey: .udsEventsBroadcast)
        self.udsSubscribersEvicted = try c.decode(Int.self, forKey: .udsSubscribersEvicted)
        self.shadowBatchEnqueued = try c.decodeIfPresent(Bool.self, forKey: .shadowBatchEnqueued) ?? false
    }

    enum CodingKeys: String, CodingKey {
        case asOfUtc = "as_of_utc"
        case pacingTier = "pacing_tier"
        case activeWorkflowName = "active_workflow_name"
        case watchdogAlerts = "watchdog_alerts"
        case leasesReclaimed = "leases_reclaimed"
        case jobsDeadLettered = "jobs_dead_lettered"
        case totalConsumerEventsDispatched = "total_consumer_events_dispatched"
        case eventsDispatchedByConsumer = "events_dispatched_by_consumer"
        case jobsExecutedByLane = "jobs_executed_by_lane"
        case jobsDeferredByBudget = "jobs_deferred_by_budget"
        case durabilitySkips = "durability_skips"
        case backupPath = "backup_path"
        case udsEventsBroadcast = "uds_events_broadcast"
        case udsSubscribersEvicted = "uds_subscribers_evicted"
        case shadowBatchEnqueued = "shadow_batch_enqueued"
    }
}

/// NDJSON envelope pushed over `daemon.sock` matching `fcast_infra::daemon::DaemonBusEvent`.
public struct DaemonBusEvent: Codable, Sendable, Equatable, Identifiable {
    public let schemaVersion: Int?
    public let eventSeq: Int64
    public let eventKind: String
    public let questionId: String
    public let forecastId: String?
    public let asOfUtc: String
    public let payloadJson: String

    public var id: String { "\(eventSeq):\(eventKind):\(questionId)" }

    public init(
        eventSeq: Int64,
        eventKind: String,
        questionId: String,
        forecastId: String?,
        asOfUtc: String,
        payloadJson: String,
        schemaVersion: Int? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.eventSeq = eventSeq
        self.eventKind = eventKind
        self.questionId = questionId
        self.forecastId = forecastId
        self.asOfUtc = asOfUtc
        self.payloadJson = payloadJson
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case eventSeq = "event_seq"
        case eventKind = "event_kind"
        case questionId = "question_id"
        case forecastId = "forecast_id"
        case asOfUtc = "as_of_utc"
        case payloadJson = "payload_json"
    }

    public func decodeTickSummary() -> DaemonTickSummary? {
        guard eventKind == "metronome.tick_summary" else {
            return nil
        }
        guard let data = payloadJson.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(DaemonTickSummary.self, from: data)
    }

    public func decodeTournamentStatus() -> TournamentStatusSnapshot? {
        guard eventKind == "tournament_status",
              let data = payloadJson.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(TournamentStatusSnapshot.self, from: data)
    }

    public func decodeMonitorSnapshot() -> MonitorSnapshotPayload? {
        guard eventKind == "monitor.snapshot",
              let data = payloadJson.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(MonitorSnapshotPayload.self, from: data)
    }

    public func decodeMonitorHeartbeat() -> MonitorHeartbeatEventPayload? {
        guard eventKind == "monitor.heartbeat",
              let data = payloadJson.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(MonitorHeartbeatEventPayload.self, from: data)
    }
}

public struct MonitorHeartbeatEventPayload: Codable, Sendable, Equatable {
    public let heartbeat: HeartbeatSnapshot?
    public let longestPlannedSleepSec: UInt64?
    public let tickSummary: DaemonTickSummary?

    enum CodingKeys: String, CodingKey {
        case heartbeat
        case longestPlannedSleepSec = "longest_planned_sleep_sec"
        case tickSummary = "tick_summary"
    }
}

public enum TournamentHealthSeverity: String, Sendable, Equatable {
    case green
    case amber
    case red
}

public struct TournamentRowStatus: Codable, Sendable, Equatable, Identifiable {
    public let slug: String
    public let enabled: Bool
    public let autoExecute: Bool
    public let status: String
    public let eligibleOpen: Int
    public let covered: Int
    public let atRisk: Int
    public let missed: Int
    public let nextDeadlineUtc: String?
    public let lastSyncUtc: String?
    public let lastSyncOutcome: String?
    public let consecutiveFailures: Int
    public let prizePoolUsd: Double
    public let spendTodayUsd: Double
    public let reserveUsd: Double

    public var id: String { slug }

    public init(
        slug: String,
        enabled: Bool,
        autoExecute: Bool = false,
        status: String,
        eligibleOpen: Int,
        covered: Int,
        atRisk: Int,
        missed: Int,
        nextDeadlineUtc: String? = nil,
        lastSyncUtc: String? = nil,
        lastSyncOutcome: String? = nil,
        consecutiveFailures: Int = 0,
        prizePoolUsd: Double = 0,
        spendTodayUsd: Double = 0,
        reserveUsd: Double = 0
    ) {
        self.slug = slug
        self.enabled = enabled
        self.autoExecute = autoExecute
        self.status = status
        self.eligibleOpen = eligibleOpen
        self.covered = covered
        self.atRisk = atRisk
        self.missed = missed
        self.nextDeadlineUtc = nextDeadlineUtc
        self.lastSyncUtc = lastSyncUtc
        self.lastSyncOutcome = lastSyncOutcome
        self.consecutiveFailures = consecutiveFailures
        self.prizePoolUsd = prizePoolUsd
        self.spendTodayUsd = spendTodayUsd
        self.reserveUsd = reserveUsd
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slug = try c.decode(String.self, forKey: .slug)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        autoExecute = try c.decodeIfPresent(Bool.self, forKey: .autoExecute) ?? false
        status = try c.decode(String.self, forKey: .status)
        eligibleOpen = try c.decode(Int.self, forKey: .eligibleOpen)
        covered = try c.decode(Int.self, forKey: .covered)
        atRisk = try c.decode(Int.self, forKey: .atRisk)
        missed = try c.decode(Int.self, forKey: .missed)
        nextDeadlineUtc = try c.decodeIfPresent(String.self, forKey: .nextDeadlineUtc)
        lastSyncUtc = try c.decodeIfPresent(String.self, forKey: .lastSyncUtc)
        lastSyncOutcome = try c.decodeIfPresent(String.self, forKey: .lastSyncOutcome)
        consecutiveFailures = try c.decode(Int.self, forKey: .consecutiveFailures)
        prizePoolUsd = try c.decode(Double.self, forKey: .prizePoolUsd)
        spendTodayUsd = try c.decode(Double.self, forKey: .spendTodayUsd)
        reserveUsd = try c.decode(Double.self, forKey: .reserveUsd)
    }

    enum CodingKeys: String, CodingKey {
        case slug
        case enabled
        case autoExecute = "auto_execute"
        case status
        case eligibleOpen = "eligible_open"
        case covered
        case atRisk = "at_risk"
        case missed
        case nextDeadlineUtc = "next_deadline_utc"
        case lastSyncUtc = "last_sync_utc"
        case lastSyncOutcome = "last_sync_outcome"
        case consecutiveFailures = "consecutive_failures"
        case prizePoolUsd = "prize_pool_usd"
        case spendTodayUsd = "spend_today_usd"
        case reserveUsd = "reserve_usd"
    }
}

public struct TournamentStatusSnapshot: Codable, Sendable, Equatable {
    public let asOfUtc: String
    public let totalOpen: Int
    public let totalCovered: Int
    public let totalAtRisk: Int
    public let totalMissed: Int
    public let nextDeadlineUtc: String?
    public let identityOk: Bool
    public var lifetime: LifetimeQueue? = nil
    public let tournaments: [TournamentRowStatus]

    public init(
        asOfUtc: String,
        totalOpen: Int,
        totalCovered: Int,
        totalAtRisk: Int,
        totalMissed: Int,
        nextDeadlineUtc: String? = nil,
        identityOk: Bool = true,
        tournaments: [TournamentRowStatus]
    ) {
        self.asOfUtc = asOfUtc
        self.totalOpen = totalOpen
        self.totalCovered = totalCovered
        self.totalAtRisk = totalAtRisk
        self.totalMissed = totalMissed
        self.nextDeadlineUtc = nextDeadlineUtc
        self.identityOk = identityOk
        self.tournaments = tournaments
    }

    enum CodingKeys: String, CodingKey {
        case asOfUtc = "as_of_utc"
        case totalOpen = "total_open"
        case totalCovered = "total_covered"
        case totalAtRisk = "total_at_risk"
        case totalMissed = "total_missed"
        case nextDeadlineUtc = "next_deadline_utc"
        case identityOk = "identity_ok"
        case lifetime, tournaments
    }
}

public struct MonitorBudgetSnapshot: Codable, Sendable, Equatable {
    public let spentUsd: Double
    public let capUsd: Double
    public let shadowSpentUsd: Double
    public let shadowCapUsd: Double
    public let pacingTier: BillingPacingTier
    public let cacheHitPct: Double
    public let asOfUtc: String

    enum CodingKeys: String, CodingKey {
        case spentUsd = "spent_usd"
        case capUsd = "cap_usd"
        case shadowSpentUsd = "shadow_spent_usd"
        case shadowCapUsd = "shadow_cap_usd"
        case pacingTier = "pacing_tier"
        case cacheHitPct = "cache_hit_pct"
        case asOfUtc = "as_of_utc"
    }
}

public struct MonitorCorpusCounts: Codable, Sendable, Equatable {
    public let questionCount: Int
    public let revisionCount: Int

    enum CodingKeys: String, CodingKey {
        case questionCount = "question_count"
        case revisionCount = "revision_count"
    }
}

public struct MaintenanceJournalSummary: Codable, Sendable, Equatable, Identifiable {
    public let entryId: String
    public let createdUtc: String
    public let loopTier: String
    public let actionKind: String
    public let knobId: String?
    public let expectedEffect: String
    public let gradeStatus: String
    public let observedEffect: String?
    public let gradedUtc: String?

    public var id: String { entryId }

    enum CodingKeys: String, CodingKey {
        case entryId = "entry_id"
        case createdUtc = "created_utc"
        case loopTier = "loop_tier"
        case actionKind = "action_kind"
        case knobId = "knob_id"
        case expectedEffect = "expected_effect"
        case gradeStatus = "grade_status"
        case observedEffect = "observed_effect"
        case gradedUtc = "graded_utc"
    }
}

public struct ActiveKnobSummary: Codable, Sendable, Equatable, Identifiable {
    public let knobId: String
    public let currentValueJson: String
    public let previousValueJson: String
    public let changedUtc: String
    public let undoAfterMs: Int64?
    public let changedBy: String
    public let rationale: String

    public var id: String { knobId }

    enum CodingKeys: String, CodingKey {
        case knobId = "knob_id"
        case currentValueJson = "current_value_json"
        case previousValueJson = "previous_value_json"
        case changedUtc = "changed_utc"
        case undoAfterMs = "undo_after_ms"
        case changedBy = "changed_by"
        case rationale
    }
}

public struct MonitorMaintenanceSnapshot: Codable, Sendable, Equatable {
    public let latestJournal: MaintenanceJournalSummary?
    public let activeKnobs: [ActiveKnobSummary]
    public let pendingHumanReviews: Int
    public let fallbackStreak: Int
    public let yesterdayExpectationsMet: Int
    public let yesterdayExpectationsTotal: Int
    public let recentNotes: [String]

    public init(
        latestJournal: MaintenanceJournalSummary? = nil,
        activeKnobs: [ActiveKnobSummary] = [],
        pendingHumanReviews: Int = 0,
        fallbackStreak: Int = 0,
        yesterdayExpectationsMet: Int = 0,
        yesterdayExpectationsTotal: Int = 0,
        recentNotes: [String] = []
    ) {
        self.latestJournal = latestJournal
        self.activeKnobs = activeKnobs
        self.pendingHumanReviews = pendingHumanReviews
        self.fallbackStreak = fallbackStreak
        self.yesterdayExpectationsMet = yesterdayExpectationsMet
        self.yesterdayExpectationsTotal = yesterdayExpectationsTotal
        self.recentNotes = recentNotes
    }

    enum CodingKeys: String, CodingKey {
        case latestJournal = "latest_journal"
        case activeKnobs = "active_knobs"
        case pendingHumanReviews = "pending_human_reviews"
        case fallbackStreak = "fallback_streak"
        case yesterdayExpectationsMet = "yesterday_expectations_met"
        case yesterdayExpectationsTotal = "yesterday_expectations_total"
        case recentNotes = "recent_notes"
    }
}

/// Unified read-only snapshot matching `fcast monitor snapshot --json` and UDS `monitor.snapshot`.
public struct MonitorSnapshotPayload: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 2

    public let schemaVersion: Int
    public let asOfUtc: String
    public let dataRoot: String
    public let daemonRunning: Bool
    public let daemonSockPresent: Bool
    public let storeInitialized: Bool
    public let heartbeat: HeartbeatSnapshot?
    public let longestPlannedSleepSec: UInt64?
    public let budget: MonitorBudgetSnapshot
    public let corpus: MonitorCorpusCounts
    public let tournaments: TournamentStatusSnapshot?
    public let maintenance: MonitorMaintenanceSnapshot
    public let recentEvents: [DaemonBusEvent]
    public let deadEventsQuarantined: Int
    public let consumerCursors: [String: Int64]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case asOfUtc = "as_of_utc"
        case dataRoot = "data_root"
        case daemonRunning = "daemon_running"
        case daemonSockPresent = "daemon_sock_present"
        case storeInitialized = "store_initialized"
        case heartbeat
        case longestPlannedSleepSec = "longest_planned_sleep_sec"
        case budget
        case corpus
        case tournaments
        case maintenance
        case recentEvents = "recent_events"
        case deadEventsQuarantined = "dead_events_quarantined"
        case consumerCursors = "consumer_cursors"
    }
}

/// Canonical CLI status payload matching `fcast daemon status --json`.
public struct DaemonStatusSnapshot: Codable, Sendable, Equatable {
    public let status: String
    public let subverb: String
    public let asOfUtc: String
    public let dataRoot: String
    public let warmArchiveRoot: String
    public let daemonRunning: Bool
    public let daemonLockPath: String
    public let daemonSockPresent: Bool
    public let storeInitialized: Bool
    public let spentUsd: Double
    public let capUsd: Double
    public let pacingTier: BillingPacingTier
    public let jobs: JobQueueCounts
    public let consumerCursors: [String: Int64]

    enum CodingKeys: String, CodingKey {
        case status
        case subverb
        case asOfUtc = "as_of_utc"
        case dataRoot = "data_root"
        case warmArchiveRoot = "warm_archive_root"
        case daemonRunning = "daemon_running"
        case daemonLockPath = "daemon_lock_path"
        case daemonSockPresent = "daemon_sock_present"
        case storeInitialized = "store_initialized"
        case spentUsd = "spent_usd"
        case capUsd = "cap_usd"
        case pacingTier = "pacing_tier"
        case jobs
        case consumerCursors = "consumer_cursors"
    }
}

public enum MetronomeLane: String, CaseIterable, Sendable {
    case ingestFast = "ingest_fast"
    case beliefStream = "belief_stream"
    case epistemicHeavy = "epistemic_heavy"
    case maintenance = "maintenance"

    public var shortLabel: String {
        switch self {
        case .ingestFast: return "Ingest"
        case .beliefStream: return "Belief"
        case .epistemicHeavy: return "Epistemic"
        case .maintenance: return "Maint"
        }
    }
}

public enum OutboxConsumerID: String, CaseIterable, Sendable {
    case harvesterIntake = "harvester_intake"
    case notaryRationale = "notary_rationale"
    case loomBelief = "loom_belief"
    case crucibleEval = "crucible_eval"
    case searchIndex = "search_index"
    case memoryOverlay = "memory_overlay"
    case cockpitPush = "cockpit_push"
    case maintenanceArchiver = "maintenance_archiver"

    public var shortLabel: String {
        switch self {
        case .harvesterIntake: return "Harvester"
        case .notaryRationale: return "Notary"
        case .loomBelief: return "Loom"
        case .crucibleEval: return "Crucible"
        case .searchIndex: return "Search"
        case .memoryOverlay: return "Memory"
        case .cockpitPush: return "Cockpit"
        case .maintenanceArchiver: return "Archiver"
        }
    }
}

public struct TelemetrySample: Sendable, Equatable, Identifiable {
    public let id: Int64
    public let asOfUtc: String
    public let totalEventsDispatched: Int
    public let ingestFast: Int
    public let beliefStream: Int
    public let epistemicHeavy: Int
    public let maintenance: Int
    public let watchdogAlerts: Int
    public let pacingTier: BillingPacingTier

    public init(
        id: Int64,
        asOfUtc: String,
        totalEventsDispatched: Int,
        ingestFast: Int,
        beliefStream: Int,
        epistemicHeavy: Int,
        maintenance: Int,
        watchdogAlerts: Int,
        pacingTier: BillingPacingTier
    ) {
        self.id = id
        self.asOfUtc = asOfUtc
        self.totalEventsDispatched = totalEventsDispatched
        self.ingestFast = ingestFast
        self.beliefStream = beliefStream
        self.epistemicHeavy = epistemicHeavy
        self.maintenance = maintenance
        self.watchdogAlerts = watchdogAlerts
        self.pacingTier = pacingTier
    }
}

/// Bounded NDJSON event log entry keyed uniquely across retries/duplicates.
public struct LogEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let eventSeq: Int64
    public let asOfUtc: String
    public let eventKind: String
    public let questionId: String
    public let summary: String
    public let payloadJson: String

    public init(
        id: String? = nil,
        eventSeq: Int64,
        asOfUtc: String,
        eventKind: String,
        questionId: String,
        summary: String,
        payloadJson: String = ""
    ) {
        self.id = id ?? "\(eventSeq):\(eventKind):\(questionId)"
        self.eventSeq = eventSeq
        self.asOfUtc = asOfUtc
        self.eventKind = eventKind
        self.questionId = questionId
        self.summary = summary
        self.payloadJson = payloadJson
    }
}

/// Three orthogonal states replacing monolithic health enum (Doc 9).
public enum DaemonHealthState: Sendable, Equatable {
    case unknown
    case running(workflow: String?)
    case backingOff(errors: UInt32, lastError: String?)
    case safeMode
    case stalled(ageSec: Int)
    case reconnecting
    case stopped
    case disabled
    case crashed(exitCode: Int32?, signal: String?)

    public var shortLabel: String {
        switch self {
        case .unknown: return "Checking…"
        case .running: return "Running"
        case let .backingOff(errors, _): return "Retrying (\(errors))"
        case .safeMode: return "Safe mode"
        case let .stalled(ageSec):
            let mins = max(ageSec / 60, 1)
            return "Stalled \(mins)m"
        case .reconnecting: return "Reconnecting"
        case .stopped: return "Stopped"
        case .disabled: return "Disabled"
        case let .crashed(code, sig):
            if let sig { return "Signal \(sig)" }
            if let code { return "Exited \(code)" }
            return "Crashed"
        }
    }

    public var severity: TournamentHealthSeverity {
        switch self {
        case .running: return .green
        case .unknown, .reconnecting, .backingOff, .stopped, .disabled, .safeMode: return .amber
        case .stalled, .crashed: return .red
        }
    }
}

public enum TournamentHealthState: Sendable, Equatable {
    case unknown
    case nothingOpen
    case onTrack(covered: Int, total: Int)
    case atRisk(count: Int)
    case missed(count: Int)

    public var shortLabel: String {
        switch self {
        case .unknown: return "Unknown"
        case .nothingOpen: return "Nothing open"
        case let .onTrack(covered, total): return "\(covered)/\(total) on track"
        case let .atRisk(count): return "\(count) at risk"
        case let .missed(count): return "\(count) missed"
        }
    }

    public var severity: TournamentHealthSeverity {
        switch self {
        case .onTrack, .nothingOpen: return .green
        case .unknown, .atRisk: return .amber
        case .missed: return .red
        }
    }
}

public enum BudgetHealthState: Sendable, Equatable {
    case unknown
    case withinPlan
    case tight(BillingPacingTier)
    case reserveEmpty
    case stop

    public var shortLabel: String {
        switch self {
        case .unknown: return "Unknown"
        case .withinPlan: return "Budget normal"
        case let .tight(tier): return "Budget \(tier.rawValue)"
        case .reserveEmpty: return "Reserve empty"
        case .stop: return "Budget stop"
        }
    }

    public var severity: TournamentHealthSeverity {
        switch self {
        case .withinPlan: return .green
        case .unknown, .tight: return .amber
        case .reserveEmpty, .stop: return .red
        }
    }
}

/// Overall menu-bar health derived strictly from observed daemon state (defaults `.unknown`, never false green).
public enum MenuBarHealthState: Sendable, Equatable {
    case unknown
    case healthy
    case economy
    case minimal
    case budgetStop
    case reconnecting
    case stalled
    case disabled
    case stopped
    case crashed(exitCode: Int32)

    public var symbolName: String {
        switch self {
        case .unknown:
            return "questionmark.circle"
        case .healthy:
            return "checkmark.circle.fill"
        case .economy:
            return "gauge.with.dots.needle.50percent"
        case .minimal:
            return "exclamationmark.triangle"
        case .budgetStop:
            return "hand.raised.fill"
        case .reconnecting:
            return "arrow.triangle.2.circlepath"
        case .stalled:
            return "exclamationmark.triangle.fill"
        case .disabled:
            return "slash.circle"
        case .stopped:
            return "pause.circle"
        case .crashed:
            return "xmark.octagon.fill"
        }
    }

    public var statusLabel: String {
        switch self {
        case .unknown:
            return "Checking status…"
        case .healthy:
            return "Running · budget normal"
        case .economy:
            return "Running · budget economy"
        case .minimal:
            return "Running · budget minimal"
        case .budgetStop:
            return "Budget stop"
        case .reconnecting:
            return "Reconnecting…"
        case .stalled:
            return "Daemon stalled"
        case .disabled:
            return "Disabled in launchd"
        case .stopped:
            return "Daemon stopped"
        case let .crashed(code):
            return "Crashed (exit \(code))"
        }
    }
}

public enum DiskPressureTier: String, Codable, Sendable, Equatable {
    case normal
    case warn
    case low
    case critical

    public var badgeLabel: String {
        rawValue.uppercased()
    }
}

/// Atomic daemon heartbeat persisted by `fcastd` at `<data_root>/heartbeat.json`.
public struct HeartbeatSnapshot: Codable, Sendable, Equatable {
    public let pid: UInt32
    public let startedAtUtc: String
    public let lastTickUtc: String
    public let lastTickEpochSec: Int64
    public let tickCount: UInt64
    public let consecutiveErrors: UInt32
    public let safeMode: Bool
    public let diskTier: DiskPressureTier
    public let diskAvailBytes: UInt64?
    public let onAcPower: Bool?
    public let lowPowerMode: Bool?
    public let lastBackupEpochSec: Int64?
    public let lastBackupDrillUtc: String?
    public let lastError: String?
    public let longestPlannedSleepSec: UInt64?

    public init(
        pid: UInt32,
        startedAtUtc: String,
        lastTickUtc: String,
        lastTickEpochSec: Int64,
        tickCount: UInt64,
        consecutiveErrors: UInt32 = 0,
        safeMode: Bool = false,
        diskTier: DiskPressureTier = .normal,
        diskAvailBytes: UInt64? = nil,
        onAcPower: Bool? = nil,
        lowPowerMode: Bool? = nil,
        lastBackupEpochSec: Int64? = nil,
        lastBackupDrillUtc: String? = nil,
        lastError: String? = nil,
        longestPlannedSleepSec: UInt64? = nil
    ) {
        self.pid = pid
        self.startedAtUtc = startedAtUtc
        self.lastTickUtc = lastTickUtc
        self.lastTickEpochSec = lastTickEpochSec
        self.tickCount = tickCount
        self.consecutiveErrors = consecutiveErrors
        self.safeMode = safeMode
        self.diskTier = diskTier
        self.diskAvailBytes = diskAvailBytes
        self.onAcPower = onAcPower
        self.lowPowerMode = lowPowerMode
        self.lastBackupEpochSec = lastBackupEpochSec
        self.lastBackupDrillUtc = lastBackupDrillUtc
        self.lastError = lastError
        self.longestPlannedSleepSec = longestPlannedSleepSec
    }

    enum CodingKeys: String, CodingKey {
        case pid
        case startedAtUtc = "started_at_utc"
        case lastTickUtc = "last_tick_utc"
        case lastTickEpochSec = "last_tick_epoch_sec"
        case tickCount = "tick_count"
        case consecutiveErrors = "consecutive_errors"
        case safeMode = "safe_mode"
        case diskTier = "disk_tier"
        case diskAvailBytes = "disk_avail_bytes"
        case onAcPower = "on_ac_power"
        case lowPowerMode = "low_power_mode"
        case lastBackupEpochSec = "last_backup_epoch_sec"
        case lastBackupDrillUtc = "last_backup_drill_utc"
        case lastError = "last_error"
        case longestPlannedSleepSec = "longest_planned_sleep_sec"
    }
}

public func readHeartbeat(dataRoot: String) -> HeartbeatSnapshot? {
    let url = URL(fileURLWithPath: dataRoot).appendingPathComponent("heartbeat.json")
    guard let data = try? Data(contentsOf: url) else {
        return nil
    }
    return try? JSONDecoder().decode(HeartbeatSnapshot.self, from: data)
}

/// Monitor configuration matching `fcast`'s data-root resolution & LaunchAgent plist discovery.
public struct MonitorConfig: Codable, Sendable, Equatable {
    public static let defaultLaunchdLabel = "com.frankenforecast.fcastd"
    public static let defaultSampleCapacity = 60
    public static let defaultLogCapacity = 200

    public var socketPath: String
    public var launchdLabel: String
    public var plistPath: String
    public var fcastBinaryPath: String
    public var dataRoot: String
    public var configPath: String?
    public var showSpendInMenuBar: Bool
    public var notificationsEnabled: Bool

    public init(
        socketPath: String? = nil,
        launchdLabel: String = MonitorConfig.defaultLaunchdLabel,
        plistPath: String = MonitorConfig.defaultPlistPath(),
        fcastBinaryPath: String = MonitorConfig.defaultFcastBinaryPath(),
        dataRoot: String = MonitorConfig.defaultDataRoot(),
        configPath: String? = nil,
        showSpendInMenuBar: Bool = true,
        notificationsEnabled: Bool = true
    ) {
        self.dataRoot = dataRoot
        self.socketPath = socketPath ?? MonitorConfig.derivedSocketPath(forDataRoot: dataRoot)
        self.launchdLabel = launchdLabel
        self.plistPath = plistPath
        self.fcastBinaryPath = fcastBinaryPath
        self.configPath = configPath
        self.showSpendInMenuBar = showSpendInMenuBar
        self.notificationsEnabled = notificationsEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let dataRoot = try c.decodeIfPresent(String.self, forKey: .dataRoot)
            ?? MonitorConfig.defaultDataRoot()
        self.dataRoot = dataRoot
        self.socketPath = try c.decodeIfPresent(String.self, forKey: .socketPath)
            ?? MonitorConfig.derivedSocketPath(forDataRoot: dataRoot)
        self.launchdLabel = try c.decodeIfPresent(String.self, forKey: .launchdLabel)
            ?? MonitorConfig.defaultLaunchdLabel
        self.plistPath = try c.decodeIfPresent(String.self, forKey: .plistPath)
            ?? MonitorConfig.defaultPlistPath()
        self.fcastBinaryPath = try c.decodeIfPresent(String.self, forKey: .fcastBinaryPath)
            ?? MonitorConfig.defaultFcastBinaryPath()
        self.configPath = try c.decodeIfPresent(String.self, forKey: .configPath)
        self.showSpendInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showSpendInMenuBar) ?? true
        self.notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
    }

    public static func derivedSocketPath(forDataRoot dataRoot: String) -> String {
        (dataRoot as NSString).appendingPathComponent("daemon.sock")
    }

    /// Mirrors `FcastConfig::resolve_data_root`: `FCAST_DATA_ROOT -> XDG_DATA_HOME/fcast -> ~/.local/share/fcast`.
    public static func defaultDataRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        if let fcastRoot = environment["FCAST_DATA_ROOT"], !fcastRoot.isEmpty {
            return fcastRoot
        }
        if let xdgHome = environment["XDG_DATA_HOME"], !xdgHome.isEmpty {
            return (xdgHome as NSString).appendingPathComponent("fcast")
        }
        return (homeDirectory as NSString).appendingPathComponent(".local/share/fcast")
    }

    public static func defaultSocketPath(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        derivedSocketPath(forDataRoot: defaultDataRoot(environment: environment, homeDirectory: homeDirectory))
    }

    /// Discovers defaults, preferring installed LaunchAgent plist arguments when present.
    public static func discoverDefault(
        homeDirectory: String = NSHomeDirectory()
    ) -> MonitorConfig {
        let plist = defaultPlistPath(homeDirectory: homeDirectory)
        if let spec = LaunchAgentPlistReader.read(atPath: plist) {
            let root = spec.dataRoot ?? defaultDataRoot(homeDirectory: homeDirectory)
            return MonitorConfig(
                socketPath: spec.derivedSocketPath ?? derivedSocketPath(forDataRoot: root),
                launchdLabel: spec.label ?? defaultLaunchdLabel,
                plistPath: plist,
                fcastBinaryPath: spec.binaryPath ?? defaultFcastBinaryPath(homeDirectory: homeDirectory),
                dataRoot: root,
                configPath: spec.configPath
            )
        }
        return MonitorConfig()
    }

    public static func defaultFcastBinaryPath(
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        let candidates = [
            (homeDirectory as NSString).appendingPathComponent(".local/bin/fcast"),
            "/opt/homebrew/bin/fcast",
            "/usr/local/bin/fcast",
            (homeDirectory as NSString).appendingPathComponent(".cargo/bin/fcast"),
            (homeDirectory as NSString).appendingPathComponent("Documents/proye/fcast/target/release/fcast"),
            (homeDirectory as NSString).appendingPathComponent("Documents/proye/fcast/target/debug/fcast"),
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return "/opt/homebrew/bin/fcast"
    }

    public static func defaultPlistPath(
        label: String = defaultLaunchdLabel,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        let launchAgents = (homeDirectory as NSString).appendingPathComponent("Library/LaunchAgents")
        return (launchAgents as NSString).appendingPathComponent("\(label).plist")
    }
}

public enum MonitorConfigStore {
    public static let storageKey = "com.frankenforecast.fcast-monitor.config.v1"

    public static func load(defaults: UserDefaults = .standard) -> MonitorConfig {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(MonitorConfig.self, from: data)
        else {
            return MonitorConfig.discoverDefault()
        }
        return decoded
    }

    public static func save(_ config: MonitorConfig, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
