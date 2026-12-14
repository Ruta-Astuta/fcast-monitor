import Foundation
import Observation

/// @Observable @MainActor monitor state machine unifying push UDS NDJSON events, read-only CLI
/// snapshots, three orthogonal health states, wake-aware liveness checks, and direct launchd control.
@Observable
@MainActor
public final class MonitorStore {
    public private(set) var config: MonitorConfig
    public private(set) var healthState: MenuBarHealthState = .unknown
    public private(set) var daemonState: DaemonHealthState = .unknown
    public private(set) var tournamentState: TournamentHealthState = .unknown
    public private(set) var budgetState: BudgetHealthState = .unknown

    public private(set) var isConnected: Bool = false
    public private(set) var connectionBanner: String = "Checking daemon status…"
    public private(set) var latestEvent: DaemonBusEvent?
    public private(set) var latestSummary: DaemonTickSummary?
    public private(set) var lastFallbackStatus: LaunchdFallbackStatus?
    public private(set) var chartSamples: [TelemetrySample] = []
    public private(set) var recentLogs: [LogEntry] = []
    public private(set) var consumerCursors: [String: Int64] = [:]
    public private(set) var deadEventsQuarantined: Int = 0
    public private(set) var totalFramesReceived: Int = 0
    public private(set) var totalFrameErrors: Int = 0
    public private(set) var isPopoverVisible: Bool = false
    public private(set) var isBusyControlAction: Bool = false
    public private(set) var lastControlMessage: String?
    public private(set) var budgetTelemetry: BudgetTelemetrySnapshot?
    public private(set) var lastSpendUpdatedAt: Date?
    public private(set) var doctorReport: DoctorReportSnapshot?
    public private(set) var latestHeartbeat: HeartbeatSnapshot?
    public private(set) var longestPlannedSleepSec: UInt64?
    public private(set) var tournamentStatus: TournamentStatusSnapshot?
    public private(set) var maintenanceSnapshot: MonitorMaintenanceSnapshot = MonitorMaintenanceSnapshot()
    public private(set) var corpusCounts: MonitorCorpusCounts?
    public private(set) var schemaMismatchWarning: String?
    public private(set) var cliStatusNote: String?
    public private(set) var isRefreshingCli: Bool = false
    public var activeDocTopic: DocTopic?

    private static let isoFormatterWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    @ObservationIgnored private var sampleBuffer = RingBuffer<TelemetrySample>(
        capacity: MonitorConfig.defaultSampleCapacity
    )
    @ObservationIgnored private var logBuffer = RingBuffer<LogEntry>(
        capacity: MonitorConfig.defaultLogCapacity
    )
    @ObservationIgnored private var seenEventIds: Set<String> = []
    @ObservationIgnored private var seenEventOrder: [String] = []
    @ObservationIgnored private var skipNextStallCheckAfterWake = false

    @ObservationIgnored private let transport: any DaemonTransport
    @ObservationIgnored private let launchctl: any LaunchctlExecutor
    @ObservationIgnored private let cliExecutor: any FcastCliExecutor
    @ObservationIgnored private let notifier: any AlertNotifier
    @ObservationIgnored private var alertDeduplicator = AlertDeduplicator()
    @ObservationIgnored private let persistSettings: Bool
    @ObservationIgnored private let uidProvider: @Sendable () -> UInt32
    @ObservationIgnored private let uiCoalesceInterval: Duration
    @ObservationIgnored private let heartbeatReader: @Sendable (String) -> HeartbeatSnapshot?
    @ObservationIgnored private let nowProvider: @Sendable () -> Date
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var livenessTask: Task<Void, Never>?
    @ObservationIgnored private var lastUiPublishAt: ContinuousClock.Instant?
    @ObservationIgnored private var pendingUiFlushTask: Task<Void, Never>?

    public init(
        config: MonitorConfig = MonitorConfig(),
        transport: any DaemonTransport = UnixSocketTransport(),
        launchctl: any LaunchctlExecutor = ProcessLaunchctlExecutor(),
        cliExecutor: any FcastCliExecutor = ProcessFcastCliExecutor(),
        notifier: any AlertNotifier = SystemAlertNotifier(),
        persistSettings: Bool = false,
        uidProvider: @escaping @Sendable () -> UInt32 = { LaunchctlBuilder.currentUID() },
        uiCoalesceInterval: Duration = .milliseconds(300),
        heartbeatReader: @escaping @Sendable (String) -> HeartbeatSnapshot? = { readHeartbeat(dataRoot: $0) },
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.config = config
        self.transport = transport
        self.launchctl = launchctl
        self.cliExecutor = cliExecutor
        self.notifier = notifier
        self.persistSettings = persistSettings
        self.uidProvider = uidProvider
        self.uiCoalesceInterval = uiCoalesceInterval
        self.heartbeatReader = heartbeatReader
        self.nowProvider = nowProvider
    }

    public static func live() -> MonitorStore {
        MonitorStore(config: MonitorConfigStore.load(), persistSettings: true)
    }

    public var isNeedsYouActive: Bool {
        if maintenanceSnapshot.pendingHumanReviews > 0 || !maintenanceSnapshot.recentNotes.isEmpty {
            return true
        }
        if maintenanceSnapshot.fallbackStreak >= 2 {
            return true
        }
        if let ts = tournamentStatus, ts.tournaments.contains(where: { !$0.enabled && $0.status == "proposed" }) {
            return true
        }
        return false
    }

    /// Compact menu-bar label text showing urgent failure reason OR `MiniBench 58/60 · 3h 12m`.
    public var menuBarTitle: String {
        guard config.showSpendInMenuBar else { return "" }
        switch daemonState {
        case let .stalled(ageSec):
            return "Stalled \(max(ageSec / 60, 1))m"
        case .crashed:
            return "Daemon down"
        case .stopped, .disabled:
            return "Stopped"
        default:
            break
        }
        if case .stop = budgetState { return "Budget stop" }
        if case let .missed(n) = tournamentState, n > 0 { return "\(n) missed" }
        if isNeedsYouActive { return "Needs you" }

        if let ts = tournamentStatus,
           let lead = Self.mostUrgentTournament(in: ts)
        {
            if let countdown = Self.countdownLabel(to: lead.nextDeadlineUtc ?? ts.nextDeadlineUtc, now: nowProvider()) {
                return "\(lead.slug) \(lead.covered)/\(lead.eligibleOpen) · \(countdown)"
            }
            return "\(lead.slug) \(lead.covered)/\(lead.eligibleOpen)"
        }
        if let bt = budgetTelemetry {
            return String(format: "$%.2f", bt.combinedSpentUsd)
        }
        return ""
    }

    public var tournamentSeverity: TournamentHealthSeverity {
        if case .crashed = healthState { return .red }
        if case .stalled = healthState { return .red }
        if case .budgetStop = healthState { return .red }
        if let ts = tournamentStatus {
            if ts.totalMissed > 0 || !ts.identityOk {
                return .red
            }
            if ts.totalAtRisk > 0 || ts.tournaments.contains(where: { $0.enabled && $0.consecutiveFailures >= 2 }) {
                return .amber
            }
        }
        return .green
    }

    public var worstSeverity: TournamentHealthSeverity {
        let all = [daemonState.severity, tournamentState.severity, budgetState.severity]
        if all.contains(.red) { return .red }
        if all.contains(.amber) { return .amber }
        return .green
    }

    private static func mostUrgentTournament(in ts: TournamentStatusSnapshot) -> TournamentRowStatus? {
        let enabled = ts.tournaments.filter(\.enabled)
        guard !enabled.isEmpty else { return nil }
        return enabled.min { a, b in
            let dA = parseDate(a.nextDeadlineUtc)?.timeIntervalSince1970 ?? Double.greatestFiniteMagnitude
            let dB = parseDate(b.nextDeadlineUtc)?.timeIntervalSince1970 ?? Double.greatestFiniteMagnitude
            if dA != dB { return dA < dB }
            return a.eligibleOpen > b.eligibleOpen
        }
    }

    public static func parseDate(_ isoUtc: String?) -> Date? {
        guard let isoUtc, !isoUtc.isEmpty else { return nil }
        return isoFormatterWithFractional.date(from: isoUtc) ?? isoFormatter.date(from: isoUtc)
    }

    private static func countdownLabel(to isoUtc: String?, now: Date) -> String? {
        guard let target = parseDate(isoUtc) else {
            return nil
        }
        let secs = Int(target.timeIntervalSince(now))
        guard secs > 0 else { return "due" }
        let hours = secs / 3600
        let mins = (secs % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(max(mins, 1))m"
    }

    public func noteSystemWake() {
        skipNextStallCheckAfterWake = true
    }

    public func updateConfig(_ newConfig: MonitorConfig) {
        let socketChanged = newConfig.socketPath != config.socketPath || newConfig.dataRoot != config.dataRoot
        self.config = newConfig
        if persistSettings {
            MonitorConfigStore.save(newConfig)
        }
        if socketChanged, streamTask != nil {
            stop()
            start()
        }
    }

    /// Starts monitoring at app launch: connects UDS push stream, starts 30s in-memory liveness check,
    /// and watches `<dataRoot>` via VNODE instead of polling `launchctl print` every 5s when offline.
    public func start() {
        guard streamTask == nil else { return }
        let transport = self.transport
        let socketPath = self.config.socketPath
        let dataRoot = self.config.dataRoot

        livenessTask?.cancel()
        livenessTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { break }
                guard let self else { return }
                self.evaluateHeartbeat()
            }
        }

        streamTask = Task { [weak self] in
            var backoff = ReconnectBackoff()
            var probedSinceDisconnect = false
            while !Task.isCancelled {
                for await item in transport.stream(socketPath: socketPath) {
                    if Task.isCancelled { break }
                    guard let self else { return }
                    await self.handleTransportEvent(item)
                    if case .connected = item {
                        backoff.reset()
                        probedSinceDisconnect = false
                    } else if case .event = item {
                        backoff.reset()
                        probedSinceDisconnect = false
                    }
                }
                if Task.isCancelled { break }
                guard let self else { return }
                if !probedSinceDisconnect {
                    probedSinceDisconnect = true
                    await self.probeLaunchdFallback()
                }
                await Self.waitForSocketOrBackoff(dataRoot: dataRoot, fallbackNanoseconds: backoff.nextDelayNanoseconds())
            }
        }
    }

    private static func waitForSocketOrBackoff(dataRoot: String, fallbackNanoseconds: UInt64) async {
        let socketPath = MonitorConfig.derivedSocketPath(forDataRoot: dataRoot)
        if FileManager.default.fileExists(atPath: socketPath) {
            try? await Task.sleep(nanoseconds: fallbackNanoseconds)
            return
        }
        let dirExists = FileManager.default.fileExists(atPath: dataRoot)
        if !dirExists {
            try? await Task.sleep(nanoseconds: max(fallbackNanoseconds, 5_000_000_000))
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            final class ResumeOnce: @unchecked Sendable {
                private let lock = NSLock()
                private var resumed = false
                private var handle: (any SocketDirectoryWatchHandle)?
                private var timeoutTask: Task<Void, Never>?

                func arm(
                    handle: (any SocketDirectoryWatchHandle)?,
                    timeoutTask: Task<Void, Never>
                ) {
                    lock.lock()
                    self.handle = handle
                    self.timeoutTask = timeoutTask
                    lock.unlock()
                }

                func fire(_ cont: CheckedContinuation<Void, Never>) {
                    lock.lock()
                    guard !resumed else {
                        lock.unlock()
                        return
                    }
                    resumed = true
                    let h = handle
                    let t = timeoutTask
                    handle = nil
                    timeoutTask = nil
                    lock.unlock()
                    h?.cancel()
                    t?.cancel()
                    cont.resume()
                }
            }
            let gate = ResumeOnce()
            let handle = SocketDirectoryWatcher.watch(directoryPath: dataRoot) {
                if FileManager.default.fileExists(atPath: socketPath) {
                    gate.fire(continuation)
                }
            }
            let timeout = Task {
                try? await Task.sleep(for: .seconds(30))
                gate.fire(continuation)
            }
            gate.arm(handle: handle, timeoutTask: timeout)
        }
    }

    public func stop() {
        streamTask?.cancel()
        streamTask = nil
        livenessTask?.cancel()
        livenessTask = nil
        pendingUiFlushTask?.cancel()
        pendingUiFlushTask = nil
    }

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        if visible {
            pendingUiFlushTask?.cancel()
            pendingUiFlushTask = nil
            flushUiSnapshots()
        }
    }

    public func handleTransportEvent(_ event: TransportEvent) async {
        switch event {
        case .connected:
            isConnected = true
            lastFallbackStatus = nil
            connectionBanner = "Connected · awaiting snapshot…"
            if let summary = latestSummary {
                healthState = healthState(for: summary.pacingTier)
                daemonState = .running(workflow: summary.activeWorkflowName)
            } else {
                healthState = .unknown
                daemonState = .unknown
            }
            evaluateHeartbeat()

        case let .event(busEvent):
            apply(busEvent)

        case let .frameError(message):
            totalFrameErrors += 1
            connectionBanner = message

        case let .disconnected(reason):
            isConnected = false
            connectionBanner = reason
            healthState = .reconnecting
            daemonState = .reconnecting
        }
    }

    public func apply(_ busEvent: DaemonBusEvent) {
        isConnected = true
        totalFramesReceived += 1
        latestEvent = busEvent
        checkSchemaVersion(busEvent.schemaVersion)

        if let snap = busEvent.decodeMonitorSnapshot() {
            applySnapshot(snap, fromUds: true)
            appendLogIfNew(
                busEvent,
                summaryLine: "snapshot · v\(snap.schemaVersion) · \(snap.corpus.questionCount)q/\(snap.corpus.revisionCount)r"
            )
            publishUiIfNeeded()
            return
        }

        if let hbEvent = busEvent.decodeMonitorHeartbeat() {
            if let sleepSec = hbEvent.longestPlannedSleepSec {
                longestPlannedSleepSec = sleepSec
            }
            if let hb = hbEvent.heartbeat {
                latestHeartbeat = hb
                evaluateHeartbeatSnapshot(hb)
            }
            if let summary = hbEvent.tickSummary {
                applyTickSummary(summary, seq: busEvent.eventSeq)
            }
            appendLogIfNew(busEvent, summaryLine: "heartbeat · sleep \(hbEvent.longestPlannedSleepSec ?? 0)s")
            publishUiIfNeeded()
            return
        }

        let summary = busEvent.decodeTickSummary()
        if let summary {
            applyTickSummary(summary, seq: busEvent.eventSeq)
            if summary.pacingTier == .stop {
                dispatchAlert(.budgetStop, body: "Metronome entered Budget Stop (\(summary.activeWorkflowName)).")
            }
            if summary.watchdogAlerts > 0 {
                dispatchAlert(.watchdogAlert, body: "\(summary.watchdogAlerts) watchdog alert(s), \(summary.leasesReclaimed) lease(s) reclaimed.")
            }
        } else if let ts = busEvent.decodeTournamentStatus() {
            updateTournamentStatus(ts)
        }

        switch busEvent.eventKind {
        case "QuestionLifetime":
            if let alert = try? JSONDecoder().decode(LifetimeAlert.self, from: Data(busEvent.payloadJson.utf8)),
               let message = alert.message {
                let key = [busEvent.questionId, alert.version, alert.threshold].joined(separator: "/")
                dispatchAlert(.questionLifetime, subject: key, body: busEvent.questionId + " · " + message)
            }
        case "QuestionAtRisk":
            dispatchAlert(.questionAtRisk, subject: busEvent.questionId, body: "Question \(busEvent.questionId) entered its final window uncovered.")
        case "QuestionMissed":
            dispatchAlert(.questionMissed, subject: busEvent.questionId, body: "Question \(busEvent.questionId) missed its deadline uncovered.")
        case "SubmissionFailed":
            dispatchAlert(.submissionFailed, subject: busEvent.questionId, body: "Submission failed for \(busEvent.questionId).")
        case "TournamentSyncFailed":
            dispatchAlert(.tournamentSyncFailed, subject: busEvent.questionId, body: "Tournament sync failed for \(busEvent.questionId).")
        case "TournamentDiscovered":
            dispatchAlert(.tournamentDiscovered, subject: busEvent.questionId, body: "Discovered prize tournament \(busEvent.questionId) (proposed).")
        case "DailyMaintenanceFallback":
            dispatchAlert(.maintenanceFallback, subject: busEvent.asOfUtc.prefix(10).description, body: "Daily maintenance fell back to draft plan.")
        case "HumanReviewRequested":
            dispatchAlert(.humanReviewRequested, subject: busEvent.id, body: "Daily maintenance requested human review.")
        case "EmergencyReplanTriggered":
            dispatchAlert(.emergencyReplan, subject: busEvent.id, body: "Emergency budget re-plan triggered.")
        default:
            break
        }

        let summaryLine: String
        if let summary {
            summaryLine = "\(summary.pacingTier.rawValue) · \(summary.totalConsumerEventsDispatched) ev · wf=\(summary.activeWorkflowName)"
        } else {
            summaryLine = busEvent.payloadJson
        }
        appendLogIfNew(busEvent, summaryLine: summaryLine)
        publishUiIfNeeded()
    }

    private func applyTickSummary(_ summary: DaemonTickSummary, seq: Int64) {
        latestSummary = summary
        healthState = healthState(for: summary.pacingTier)
        daemonState = .running(workflow: summary.activeWorkflowName)
        connectionBanner = "Running · \(summary.activeWorkflowName)"
        updateBudgetState(tier: summary.pacingTier)
        lastSpendUpdatedAt = nowProvider()

        if seenEventIds.insert("tick:\(seq):\(summary.asOfUtc)").inserted {
            sampleBuffer.append(
                TelemetrySample(
                    id: seq,
                    asOfUtc: summary.asOfUtc,
                    totalEventsDispatched: summary.totalConsumerEventsDispatched,
                    ingestFast: summary.jobsExecutedByLane[MetronomeLane.ingestFast.rawValue] ?? 0,
                    beliefStream: summary.jobsExecutedByLane[MetronomeLane.beliefStream.rawValue] ?? 0,
                    epistemicHeavy: summary.jobsExecutedByLane[MetronomeLane.epistemicHeavy.rawValue] ?? 0,
                    maintenance: summary.jobsExecutedByLane[MetronomeLane.maintenance.rawValue] ?? 0,
                    watchdogAlerts: summary.watchdogAlerts,
                    pacingTier: summary.pacingTier
                )
            )
        }
    }

    private func appendLogIfNew(_ busEvent: DaemonBusEvent, summaryLine: String) {
        let dedupKey = busEvent.id
        guard seenEventIds.insert(dedupKey).inserted else { return }
        seenEventOrder.append(dedupKey)
        if seenEventOrder.count > 1000 {
            let removed = seenEventOrder.removeFirst()
            seenEventIds.remove(removed)
        }
        logBuffer.append(
            LogEntry(
                id: dedupKey,
                eventSeq: busEvent.eventSeq,
                asOfUtc: busEvent.asOfUtc,
                eventKind: busEvent.eventKind,
                questionId: busEvent.questionId,
                summary: summaryLine,
                payloadJson: busEvent.payloadJson
            )
        )
    }

    private func publishUiIfNeeded() {
        if isPopoverVisible {
            scheduleThrottledUiPublish()
        }
    }

    private func checkSchemaVersion(_ version: Int?) {
        guard let version, version > MonitorSnapshotPayload.currentSchemaVersion else {
            schemaMismatchWarning = nil
            return
        }
        schemaMismatchWarning = "fcast schema v\(version) is newer than monitor v\(MonitorSnapshotPayload.currentSchemaVersion) — update fcast-monitor."
    }

    private func applySnapshot(_ snap: MonitorSnapshotPayload, fromUds: Bool) {
        checkSchemaVersion(snap.schemaVersion)
        longestPlannedSleepSec = snap.longestPlannedSleepSec ?? snap.heartbeat?.longestPlannedSleepSec ?? longestPlannedSleepSec
        if let hb = snap.heartbeat {
            latestHeartbeat = hb
        }
        corpusCounts = snap.corpus
        if let dr = doctorReport {
            doctorReport = dr.withCorpusCounts(
                questionCount: snap.corpus.questionCount,
                revisionCount: snap.corpus.revisionCount
            )
        }
        maintenanceSnapshot = snap.maintenance
        consumerCursors = snap.consumerCursors
        deadEventsQuarantined = snap.deadEventsQuarantined

        budgetTelemetry = BudgetTelemetrySnapshot(
            utcDay: String(snap.budget.asOfUtc.prefix(10)),
            liveSpentUsd: snap.budget.spentUsd,
            liveCapUsd: snap.budget.capUsd,
            liveInputTokens: snap.budget.cacheHitPct > 0 ? 100 : 0,
            liveCachedInputTokens: Int64(snap.budget.cacheHitPct.rounded()),
            shadowSpentUsd: snap.budget.shadowSpentUsd,
            shadowCapUsd: snap.budget.shadowCapUsd
        )
        lastSpendUpdatedAt = nowProvider()
        updateBudgetState(tier: snap.budget.pacingTier)

        if fromUds || snap.daemonRunning {
            healthState = healthState(for: snap.budget.pacingTier)
            if case .unknown = daemonState {
                daemonState = .running(workflow: latestSummary?.activeWorkflowName)
                connectionBanner = "Connected · snapshot loaded"
            }
        }
        if let ts = snap.tournaments {
            updateTournamentStatus(ts)
        }
        for ev in snap.recentEvents {
            let line = ev.decodeTickSummary().map {
                "\($0.pacingTier.rawValue) · \($0.totalConsumerEventsDispatched) ev"
            } ?? ev.payloadJson
            appendLogIfNew(ev, summaryLine: line)
        }
        if let hb = snap.heartbeat {
            evaluateHeartbeatSnapshot(hb)
        }
    }

    private func updateTournamentStatus(_ ts: TournamentStatusSnapshot) {
        tournamentStatus = ts
        if ts.totalMissed > 0 {
            tournamentState = .missed(count: ts.totalMissed)
        } else if ts.totalAtRisk > 0 {
            tournamentState = .atRisk(count: ts.totalAtRisk)
        } else if ts.totalOpen == 0 {
            tournamentState = .nothingOpen
        } else {
            tournamentState = .onTrack(covered: ts.totalCovered, total: ts.totalOpen)
        }
        if let reserveEmpty = ts.tournaments.first(where: { $0.enabled && $0.reserveUsd <= 0.0 && $0.eligibleOpen > $0.covered }) {
            _ = reserveEmpty
            budgetState = .reserveEmpty
        }
    }

    private func updateBudgetState(tier: BillingPacingTier) {
        switch tier {
        case .full: budgetState = .withinPlan
        case .economy, .minimal: budgetState = .tight(tier)
        case .stop: budgetState = .stop
        }
    }

    /// Fallback probe invoked only on socket disconnect transitions or manual Probe.
    public func probeLaunchdFallback() async {
        guard !isConnected else { return }
        let uid = uidProvider()
        let label = config.launchdLabel
        let result = await launchctl.run(arguments: LaunchctlBuilder.printArgs(uid: uid, label: label))
        guard result.exitCode == 0 else {
            let disabledRes = await launchctl.run(arguments: LaunchctlBuilder.printDisabledArgs(uid: uid))
            let explicitlyDisabled = LaunchctlBuilder.parsePrintDisabledOutput(disabledRes.stdout, label: label)
            lastFallbackStatus = nil
            if explicitlyDisabled == true || LaunchctlBuilder.isDisabledErrorOutput(result.stderr) {
                healthState = .disabled
                daemonState = .disabled
                connectionBanner = "Service disabled in launchd"
            } else {
                healthState = .stopped
                daemonState = .stopped
                connectionBanner = "Service stopped in launchd"
            }
            return
        }
        var parsed = LaunchctlBuilder.parsePrintOutput(result.stdout)
        if parsed.state != "running" {
            let disabledRes = await launchctl.run(arguments: LaunchctlBuilder.printDisabledArgs(uid: uid))
            if let explicit = LaunchctlBuilder.parsePrintDisabledOutput(disabledRes.stdout, label: label) {
                parsed = parsed.withExplicitlyDisabled(explicit)
            }
        }
        lastFallbackStatus = parsed
        if parsed.isDisabled {
            healthState = .disabled
            daemonState = .disabled
            connectionBanner = "Service disabled in launchd"
        } else if let sig = parsed.lastTerminatingSignal, parsed.state != "running" {
            let code = parsed.lastExitCode ?? -1
            healthState = .crashed(exitCode: code)
            daemonState = .crashed(exitCode: parsed.lastExitCode, signal: sig)
            connectionBanner = "Daemon killed by signal \(sig)"
            dispatchAlert(.daemonCrashed(code), body: "\(label) terminated by signal \(sig).")
        } else if let code = parsed.lastExitCode, code != 0, parsed.state != "running" {
            healthState = .crashed(exitCode: code)
            daemonState = .crashed(exitCode: code, signal: nil)
            connectionBanner = "Daemon exited with code \(code)"
            dispatchAlert(.daemonCrashed(code), body: "\(label) exited with code \(code).")
        } else if parsed.state == "running" {
            healthState = .reconnecting
            daemonState = .reconnecting
            connectionBanner = "Daemon running (pid \(parsed.pid.map(String.init) ?? "?")), waiting for socket…"
            evaluateHeartbeat()
        } else {
            healthState = .stopped
            daemonState = .stopped
            connectionBanner = "launchd state: \(parsed.state)"
        }
    }

    public func restartDaemon() async {
        await runControlAction(
            label: "Restart",
            arguments: LaunchctlBuilder.kickstartArgs(uid: uidProvider(), label: config.launchdLabel)
        )
    }

    public func stopDaemon() async {
        await runControlAction(
            label: "Stop",
            arguments: LaunchctlBuilder.bootoutArgs(uid: uidProvider(), label: config.launchdLabel)
        )
        if !isConnected {
            healthState = .stopped
            daemonState = .stopped
        }
    }

    public func startDaemon() async {
        let uid = uidProvider()
        let label = config.launchdLabel
        _ = await launchctl.run(arguments: LaunchctlBuilder.enableArgs(uid: uid, label: label))
        await runControlAction(
            label: "Start",
            arguments: LaunchctlBuilder.bootstrapArgs(uid: uid, plistPath: config.plistPath)
        )
    }

    /// Runs read-only `fcast monitor snapshot --json` and `fcast doctor --json` sequentially (zero store writes).
    public func refreshCliTelemetry() async {
        guard !isRefreshingCli else { return }
        isRefreshingCli = true
        defer { isRefreshingCli = false }

        if config.notificationsEnabled {
            await notifier.requestAuthorizationIfNeeded()
        }

        let bin = config.fcastBinaryPath
        let root = config.dataRoot
        let cfgArgs = (config.configPath.flatMap { $0.isEmpty ? nil : ["--config", $0] }) ?? []

        let snapRes = await cliExecutor.run(
            binaryPath: bin,
            arguments: ["monitor", "snapshot", "--data-root", root] + cfgArgs + ["--json"]
        )
        if snapRes.exitCode == 0,
           let data = snapRes.stdout.data(using: .utf8),
           let snap = try? JSONDecoder().decode(MonitorSnapshotPayload.self, from: data)
        {
            applySnapshot(snap, fromUds: false)
            cliStatusNote = nil
        } else if snapRes.exitCode != 0 {
            let err = snapRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            cliStatusNote = err.isEmpty ? "fcast CLI unavailable (exit \(snapRes.exitCode))" : err
        }

        let docRes = await cliExecutor.run(
            binaryPath: bin,
            arguments: ["doctor", "--data-root", root] + cfgArgs + ["--json"]
        )
        if docRes.exitCode == 0,
           let data = docRes.stdout.data(using: .utf8),
           var report = DoctorReportSnapshot.parse(from: data)
        {
            if let counts = corpusCounts {
                report = report.withCorpusCounts(
                    questionCount: counts.questionCount,
                    revisionCount: counts.revisionCount
                )
            }
            doctorReport = report
        }
        evaluateHeartbeat()
    }

    public func evaluateHeartbeat() {
        latestHeartbeat = heartbeatReader(config.dataRoot)
        guard let hb = latestHeartbeat else { return }
        evaluateHeartbeatSnapshot(hb)
    }

    private func evaluateHeartbeatSnapshot(_ hb: HeartbeatSnapshot) {
        let active = isConnected || lastFallbackStatus?.state == "running"
        guard active else { return }

        if skipNextStallCheckAfterWake {
            skipNextStallCheckAfterWake = false
            return
        }

        let sleepWindow = hb.longestPlannedSleepSec ?? longestPlannedSleepSec
        let thresholdSec: Double = sleepWindow.map { Double(max($0 * 2, 120)) } ?? 600.0
        let ageSec = max(0, Int(nowProvider().timeIntervalSince1970 - Double(hb.lastTickEpochSec)))

        if Double(ageSec) >= thresholdSec {
            healthState = .stalled
            daemonState = .stalled(ageSec: ageSec)
            connectionBanner = "Daemon heartbeat stalled (\(ageSec)s since last tick)"
            dispatchAlert(
                .daemonStalled,
                body: "\(config.launchdLabel) heartbeat stale for \(max(ageSec / 60, 1))m (last tick \(hb.lastTickUtc))."
            )
            return
        }

        if hb.safeMode {
            daemonState = .safeMode
        } else if hb.consecutiveErrors > 0 {
            daemonState = .backingOff(errors: hb.consecutiveErrors, lastError: hb.lastError)
        } else if let summary = latestSummary {
            daemonState = .running(workflow: summary.activeWorkflowName)
            healthState = healthState(for: summary.pacingTier)
        } else {
            daemonState = .running(workflow: nil)
            if case .stalled = healthState {
                healthState = .healthy
            }
        }
    }

    public func runQuickAction(_ action: MonitorQuickAction) async {
        isBusyControlAction = true
        defer { isBusyControlAction = false }

        let result = await cliExecutor.run(
            binaryPath: config.fcastBinaryPath,
            arguments: action.arguments(dataRoot: config.dataRoot, configPath: config.configPath)
        )
        if result.exitCode == 0 {
            lastControlMessage = "\(action.rawValue) succeeded"
            await refreshCliTelemetry()
        } else {
            let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            lastControlMessage = detail.isEmpty
                ? "\(action.rawValue) failed (exit \(result.exitCode))"
                : "\(action.rawValue) failed: \(detail)"
        }
    }

    public func clearLogs() {
        logBuffer = RingBuffer<LogEntry>(capacity: MonitorConfig.defaultLogCapacity)
        seenEventIds.removeAll()
        seenEventOrder.removeAll()
        recentLogs = []
    }

    public func clearControlMessage() {
        lastControlMessage = nil
    }

    public func buildDiagnosticReport() -> String {
        let appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"
        var dict: [String: Any] = [
            "app": "FcastMonitor",
            "version": appVersion,
            "health_state": healthState.statusLabel,
            "daemon_state": daemonState.shortLabel,
            "tournament_state": tournamentState.shortLabel,
            "budget_state": budgetState.shortLabel,
            "is_connected": isConnected,
            "frames_received": totalFramesReceived,
            "frame_errors": totalFrameErrors,
            "socket_path": config.socketPath,
            "data_root": config.dataRoot,
            "launchd_label": config.launchdLabel,
        ]
        if let bt = budgetTelemetry {
            dict["budget"] = [
                "utc_day": bt.utcDay,
                "live_spent_usd": bt.liveSpentUsd,
                "live_cap_usd": bt.liveCapUsd,
                "live_cache_hit_pct": bt.liveCacheHitPct,
                "shadow_spent_usd": bt.shadowSpentUsd,
                "shadow_cap_usd": bt.shadowCapUsd,
                "shadow_cache_hit_pct": bt.shadowCacheHitPct,
            ]
        }
        if let dr = doctorReport {
            dict["doctor"] = [
                "healthy": dr.healthy,
                "preflight_status": dr.preflightStatus ?? "unknown",
                "store_initialized": dr.storeInitialized,
                "default_model": dr.defaultModel,
                "reasoning_effort": dr.reasoningEffort,
                "api_key_ready": dr.apiKeyReady,
                "question_count": dr.questionCount,
                "revision_count": dr.revisionCount,
            ]
        }
        if let hb = latestHeartbeat {
            dict["heartbeat"] = [
                "pid": hb.pid,
                "last_tick_utc": hb.lastTickUtc,
                "tick_count": hb.tickCount,
                "consecutive_errors": hb.consecutiveErrors,
                "safe_mode": hb.safeMode,
                "disk_tier": hb.diskTier.rawValue,
                "last_backup_drill_utc": hb.lastBackupDrillUtc ?? "none",
            ]
        }
        dict["recent_logs"] = recentLogs.suffix(20).map { "#\($0.eventSeq) [\($0.eventKind)] \($0.summary)" }
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8)
        {
            return text
        }
        return "{\"error\":\"failed to serialize diagnostic report\"}"
    }

    private func dispatchAlert(_ kind: MonitorAlertKind, subject: String = "_global", body: String) {
        guard config.notificationsEnabled else { return }
        guard alertDeduplicator.shouldNotify(kind: kind, subject: subject, now: nowProvider()) else { return }
        let notifier = self.notifier
        Task {
            await notifier.post(kind: kind, subject: subject, body: body)
        }
    }

    private func runControlAction(label: String, arguments: [String]) async {
        isBusyControlAction = true
        defer { isBusyControlAction = false }

        let result = await launchctl.run(arguments: arguments)
        if result.exitCode == 0 {
            lastControlMessage = "\(label) succeeded"
        } else {
            let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            lastControlMessage = detail.isEmpty
                ? "\(label) failed (exit \(result.exitCode))"
                : "\(label) failed: \(detail)"
        }
    }

    private func scheduleThrottledUiPublish() {
        let now = ContinuousClock.now
        if let last = lastUiPublishAt, now - last < uiCoalesceInterval {
            if pendingUiFlushTask == nil {
                let remaining = uiCoalesceInterval - (now - last)
                pendingUiFlushTask = Task { [weak self] in
                    try? await Task.sleep(for: remaining)
                    guard let self, !Task.isCancelled else { return }
                    self.pendingUiFlushTask = nil
                    if self.isPopoverVisible {
                        self.flushUiSnapshots()
                    }
                }
            }
            return
        }
        flushUiSnapshots()
    }

    private func flushUiSnapshots() {
        lastUiPublishAt = ContinuousClock.now
        chartSamples = sampleBuffer.elements
        recentLogs = logBuffer.elements
    }

    private func healthState(for tier: BillingPacingTier) -> MenuBarHealthState {
        switch tier {
        case .full: return .healthy
        case .economy: return .economy
        case .minimal: return .minimal
        case .stop: return .budgetStop
        }
    }
}
