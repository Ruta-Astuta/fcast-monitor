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
    public let eventSeq: Int64
    public let eventKind: String
    public let questionId: String
    public let forecastId: String?
    public let asOfUtc: String
    public let payloadJson: String

    public var id: Int64 { eventSeq }

    public init(
        eventSeq: Int64,
        eventKind: String,
        questionId: String,
        forecastId: String?,
        asOfUtc: String,
        payloadJson: String
    ) {
        self.eventSeq = eventSeq
        self.eventKind = eventKind
        self.questionId = questionId
        self.forecastId = forecastId
        self.asOfUtc = asOfUtc
        self.payloadJson = payloadJson
    }

    enum CodingKeys: String, CodingKey {
        case eventSeq = "event_seq"
        case eventKind = "event_kind"
        case questionId = "question_id"
        case forecastId = "forecast_id"
        case asOfUtc = "as_of_utc"
        case payloadJson = "payload_json"
    }

    /// Decodes an embedded `DaemonTickSummary` from `payloadJson` when present.
    public func decodeTickSummary() -> DaemonTickSummary? {
        guard let data = payloadJson.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(DaemonTickSummary.self, from: data)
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

/// Ordered canonical lane names in Task 7 `Metronome`.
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

/// Canonical 8 domain_events outbox consumers in Task 7 `Metronome`.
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

/// Bounded chart sample recorded per incoming Metronome tick.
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

/// Bounded NDJSON event log entry shown when the popover is open.
public struct LogEntry: Sendable, Equatable, Identifiable {
    public let id: Int64
    public let asOfUtc: String
    public let eventKind: String
    public let questionId: String
    public let summary: String

    public init(
        id: Int64,
        asOfUtc: String,
        eventKind: String,
        questionId: String,
        summary: String
    ) {
        self.id = id
        self.asOfUtc = asOfUtc
        self.eventKind = eventKind
        self.questionId = questionId
        self.summary = summary
    }
}

/// Overall menu-bar icon & badge health derived strictly from observed daemon state.
public enum MenuBarHealthState: Sendable, Equatable {
    case healthy
    case economy
    case minimal
    case budgetStop
    case reconnecting
    case stopped
    case crashed(exitCode: Int32)

    public var symbolName: String {
        switch self {
        case .healthy:
            return "metronome.fill"
        case .economy:
            return "gauge.with.dots.needle.50percent"
        case .minimal:
            return "exclamationmark.triangle"
        case .budgetStop:
            return "hand.raised.fill"
        case .reconnecting:
            return "arrow.triangle.2.circlepath"
        case .stopped:
            return "pause.circle"
        case .crashed:
            return "xmark.octagon.fill"
        }
    }

    public var statusLabel: String {
        switch self {
        case .healthy:
            return "Connected (Full)"
        case .economy:
            return "Connected (Economy)"
        case .minimal:
            return "Connected (Minimal)"
        case .budgetStop:
            return "Budget Stop"
        case .reconnecting:
            return "Reconnecting…"
        case .stopped:
            return "Stopped"
        case let .crashed(code):
            return "Exited (\(code))"
        }
    }
}

/// Monitor configuration matching `fcast`'s data-root resolution and `launchd` service label.
public struct MonitorConfig: Codable, Sendable, Equatable {
    public static let defaultLaunchdLabel = "com.frankenforecast.fcastd"
    public static let defaultSampleCapacity = 60
    public static let defaultLogCapacity = 200

    public var socketPath: String
    public var launchdLabel: String
    public var plistPath: String
    public var fcastBinaryPath: String
    public var dataRoot: String
    public var showSpendInMenuBar: Bool
    public var notificationsEnabled: Bool

    public init(
        socketPath: String = MonitorConfig.defaultSocketPath(),
        launchdLabel: String = MonitorConfig.defaultLaunchdLabel,
        plistPath: String = MonitorConfig.defaultPlistPath(),
        fcastBinaryPath: String = MonitorConfig.defaultFcastBinaryPath(),
        dataRoot: String = MonitorConfig.defaultDataRoot(),
        showSpendInMenuBar: Bool = true,
        notificationsEnabled: Bool = true
    ) {
        self.socketPath = socketPath
        self.launchdLabel = launchdLabel
        self.plistPath = plistPath
        self.fcastBinaryPath = fcastBinaryPath
        self.dataRoot = dataRoot
        self.showSpendInMenuBar = showSpendInMenuBar
        self.notificationsEnabled = notificationsEnabled
    }

    /// Resolves the default `fcast` data root (`FCAST_DATA_ROOT -> ~/.fcast (if present) -> XDG_DATA_HOME/fcast -> ~/.local/share/fcast`).
    public static func defaultDataRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        if let fcastRoot = environment["FCAST_DATA_ROOT"], !fcastRoot.isEmpty {
            return fcastRoot
        }
        let dotFcast = (homeDirectory as NSString).appendingPathComponent(".fcast")
        if FileManager.default.fileExists(atPath: dotFcast) {
            return dotFcast
        }
        if let xdgHome = environment["XDG_DATA_HOME"], !xdgHome.isEmpty {
            return (xdgHome as NSString).appendingPathComponent("fcast")
        }
        return (homeDirectory as NSString).appendingPathComponent(".local/share/fcast")
    }

    /// Mirrors `FcastConfig::resolve_data_root` (`FCAST_DATA_ROOT -> XDG_DATA_HOME -> ~/.local/share/fcast`).
    public static func defaultSocketPath(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        let root: String
        if let fcastRoot = environment["FCAST_DATA_ROOT"], !fcastRoot.isEmpty {
            root = fcastRoot
        } else if let xdgHome = environment["XDG_DATA_HOME"], !xdgHome.isEmpty {
            root = (xdgHome as NSString).appendingPathComponent("fcast")
        } else {
            root = (homeDirectory as NSString).appendingPathComponent(".local/share/fcast")
        }
        return (root as NSString).appendingPathComponent("daemon.sock")
    }

    /// Discovers the installed `fcast` binary across standard macOS paths.
    public static func defaultFcastBinaryPath(
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        let candidates = [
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

/// Persistent `UserDefaults` storage for `MonitorConfig`.
public enum MonitorConfigStore {
    public static let storageKey = "com.frankenforecast.fcast-monitor.config.v1"

    public static func load(defaults: UserDefaults = .standard) -> MonitorConfig {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(MonitorConfig.self, from: data)
        else {
            return MonitorConfig()
        }
        return decoded
    }

    public static func save(_ config: MonitorConfig, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
