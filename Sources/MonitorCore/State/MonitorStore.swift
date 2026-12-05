import Foundation
import Observation

/// @Observable @MainActor monitor state machine unifying push UDS NDJSON events, bounded ring
/// buffers, two-speed UI throttling, and direct `/bin/launchctl` controls.
@Observable
@MainActor
public final class MonitorStore {
    public private(set) var config: MonitorConfig
    public private(set) var healthState: MenuBarHealthState = .reconnecting
    public private(set) var isConnected: Bool = false
    public private(set) var connectionBanner: String = "Connecting to daemon.sock…"
    public private(set) var latestEvent: DaemonBusEvent?
    public private(set) var latestSummary: DaemonTickSummary?
    public private(set) var lastFallbackStatus: LaunchdFallbackStatus?
    public private(set) var chartSamples: [TelemetrySample] = []
    public private(set) var recentLogs: [LogEntry] = []
    public private(set) var totalFramesReceived: Int = 0
    public private(set) var totalFrameErrors: Int = 0
    public private(set) var isPopoverVisible: Bool = false
    public private(set) var isBusyControlAction: Bool = false
    public private(set) var lastControlMessage: String?
    public private(set) var budgetTelemetry: BudgetTelemetrySnapshot?
    public private(set) var doctorReport: DoctorReportSnapshot?
    public private(set) var cliStatusNote: String?
    public private(set) var isRefreshingCli: Bool = false
    public var activeDocTopic: DocTopic?

    @ObservationIgnored private var sampleBuffer = RingBuffer<TelemetrySample>(
        capacity: MonitorConfig.defaultSampleCapacity
    )
    @ObservationIgnored private var logBuffer = RingBuffer<LogEntry>(
        capacity: MonitorConfig.defaultLogCapacity
    )
    @ObservationIgnored private let transport: any DaemonTransport
    @ObservationIgnored private let launchctl: any LaunchctlExecutor
    @ObservationIgnored private let cliExecutor: any FcastCliExecutor
    @ObservationIgnored private let notifier: any AlertNotifier
    @ObservationIgnored private var alertDeduplicator = AlertDeduplicator()
    @ObservationIgnored private let persistSettings: Bool
    @ObservationIgnored private let uidProvider: @Sendable () -> UInt32
    @ObservationIgnored private let uiCoalesceInterval: Duration
    @ObservationIgnored private var streamTask: Task<Void, Never>?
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
        uiCoalesceInterval: Duration = .milliseconds(300)
    ) {
        self.config = config
        self.transport = transport
        self.launchctl = launchctl
        self.cliExecutor = cliExecutor
        self.notifier = notifier
        self.persistSettings = persistSettings
        self.uidProvider = uidProvider
        self.uiCoalesceInterval = uiCoalesceInterval
    }

    /// Factory for the live macOS menu-bar app, loading persisted `UserDefaults` settings.
    public static func live() -> MonitorStore {
        MonitorStore(config: MonitorConfigStore.load(), persistSettings: true)
    }

    /// Compact menu-bar label text (e.g. `$0.42` or `STOP`) when `showSpendInMenuBar` is enabled.
    public var menuBarTitle: String {
        guard config.showSpendInMenuBar else { return "" }
        if case .budgetStop = healthState { return "STOP" }
        if case .crashed = healthState { return "ERR" }
        if let bt = budgetTelemetry {
            return String(format: "$%.2f", bt.combinedSpentUsd)
        }
        return ""
    }

    public func updateConfig(_ newConfig: MonitorConfig) {
        let socketChanged = newConfig.socketPath != config.socketPath
        self.config = newConfig
        if persistSettings {
            MonitorConfigStore.save(newConfig)
        }
        if socketChanged, streamTask != nil {
            stop()
            start()
        }
    }

    /// Starts the resilient UDS listener loop with capped exponential backoff (`250ms -> 5s`).
    public func start() {
        guard streamTask == nil else { return }
        let transport = self.transport
        let socketPath = self.config.socketPath

        streamTask = Task { [weak self] in
            var backoff = ReconnectBackoff()
            while !Task.isCancelled {
                for await item in transport.stream(socketPath: socketPath) {
                    if Task.isCancelled { break }
                    guard let self else { return }
                    await self.handleTransportEvent(item)
                    if case .connected = item {
                        backoff.reset()
                    } else if case .event = item {
                        backoff.reset()
                    }
                }
                if Task.isCancelled { break }
                guard let self else { return }
                await self.probeLaunchdFallback()
                let sleepNs = backoff.nextDelayNanoseconds()
                do {
                    try await Task.sleep(nanoseconds: sleepNs)
                } catch {
                    break
                }
            }
        }
    }

    public func stop() {
        streamTask?.cancel()
        streamTask = nil
        pendingUiFlushTask?.cancel()
        pendingUiFlushTask = nil
    }

    /// Two-speed UI update toggle driven by `MenuBarExtra` `.onAppear` / `.onDisappear`.
    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        if visible {
            pendingUiFlushTask?.cancel()
            pendingUiFlushTask = nil
            flushUiSnapshots()
        }
    }

    /// Processes a single transport event cleanly (exposed internally for unit tests).
    public func handleTransportEvent(_ event: TransportEvent) async {
        switch event {
        case .connected:
            isConnected = true
            lastFallbackStatus = nil
            connectionBanner = "Connected to daemon.sock"
            healthState = healthState(for: latestSummary?.pacingTier ?? .full)

        case let .event(busEvent):
            apply(busEvent)

        case let .frameError(message):
            totalFrameErrors += 1
            connectionBanner = message

        case let .disconnected(reason):
            isConnected = false
            connectionBanner = reason
            healthState = .reconnecting
        }
    }

    /// Applies one decoded `DaemonBusEvent` into ring buffers and health status.
    public func apply(_ busEvent: DaemonBusEvent) {
        isConnected = true
        totalFramesReceived += 1
        latestEvent = busEvent

        let summary = busEvent.decodeTickSummary()
        if let summary {
            latestSummary = summary
            healthState = healthState(for: summary.pacingTier)
            if summary.pacingTier == .stop {
                dispatchAlert(.budgetStop, body: "Metronome entered Budget Stop (\(summary.activeWorkflowName)).")
            }
            if summary.watchdogAlerts > 0 {
                dispatchAlert(.watchdogAlert, body: "\(summary.watchdogAlerts) watchdog alert(s), \(summary.leasesReclaimed) lease(s) reclaimed.")
            }
            sampleBuffer.append(
                TelemetrySample(
                    id: busEvent.eventSeq,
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

        let summaryLine: String
        if let summary {
            summaryLine = "\(summary.pacingTier.rawValue) · \(summary.totalConsumerEventsDispatched) ev · wf=\(summary.activeWorkflowName)"
        } else {
            summaryLine = busEvent.payloadJson
        }
        logBuffer.append(
            LogEntry(
                id: busEvent.eventSeq,
                asOfUtc: busEvent.asOfUtc,
                eventKind: busEvent.eventKind,
                questionId: busEvent.questionId,
                summary: summaryLine
            )
        )

        if isPopoverVisible {
            scheduleThrottledUiPublish()
        }
    }

    /// Fallback probe strictly invoked when the Unix socket is unreachable.
    public func probeLaunchdFallback() async {
        guard !isConnected else { return }
        let args = LaunchctlBuilder.printArgs(uid: uidProvider(), label: config.launchdLabel)
        let result = await launchctl.run(arguments: args)
        guard result.exitCode == 0 else {
            lastFallbackStatus = nil
            healthState = .stopped
            connectionBanner = "Service not loaded in launchd"
            return
        }
        let parsed = LaunchctlBuilder.parsePrintOutput(result.stdout)
        lastFallbackStatus = parsed
        if let code = parsed.lastExitCode, code != 0, parsed.state != "running" {
            healthState = .crashed(exitCode: code)
            connectionBanner = "Daemon exited with code \(code)"
            dispatchAlert(.daemonCrashed(code), body: "\(config.launchdLabel) exited with code \(code).")
        } else if parsed.state == "running" {
            healthState = .reconnecting
            connectionBanner = "Daemon running (pid \(parsed.pid.map(String.init) ?? "?")), waiting for socket…"
        } else {
            healthState = .stopped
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
        }
    }

    public func startDaemon() async {
        await runControlAction(
            label: "Start",
            arguments: LaunchctlBuilder.bootstrapArgs(uid: uidProvider(), plistPath: config.plistPath)
        )
    }

    /// Requests macOS notification permission (when bundled) and pulls fresh CLI budget + doctor snapshots.
    public func refreshCliTelemetry() async {
        guard !isRefreshingCli else { return }
        isRefreshingCli = true
        defer { isRefreshingCli = false }

        if config.notificationsEnabled {
            await notifier.requestAuthorizationIfNeeded()
        }

        let bin = config.fcastBinaryPath
        let root = config.dataRoot

        async let shadowRes = cliExecutor.run(
            binaryPath: bin,
            arguments: ["shadow", "status", "--data-root", root, "--json"]
        )
        async let doctorRes = cliExecutor.run(
            binaryPath: bin,
            arguments: ["doctor", "--data-root", root, "--json"]
        )

        let (sRes, dRes) = await (shadowRes, doctorRes)
        if sRes.exitCode == 0,
           let data = sRes.stdout.data(using: .utf8),
           let env = try? JSONDecoder().decode(ShadowStatusEnvelope.self, from: data),
           let bc = env.budgetConsumption
        {
            budgetTelemetry = bc
            cliStatusNote = nil
        } else if sRes.exitCode != 0 {
            let err = sRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            cliStatusNote = err.isEmpty ? "fcast CLI unavailable (exit \(sRes.exitCode))" : err
        }

        if dRes.exitCode == 0,
           let data = dRes.stdout.data(using: .utf8),
           let report = DoctorReportSnapshot.parse(from: data)
        {
            doctorReport = report
        }
    }

    /// Executes a one-click `fcast` maintenance or sync action from the menu bar.
    public func runQuickAction(_ action: MonitorQuickAction) async {
        isBusyControlAction = true
        defer { isBusyControlAction = false }

        let result = await cliExecutor.run(
            binaryPath: config.fcastBinaryPath,
            arguments: action.arguments(dataRoot: config.dataRoot)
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

    /// Clears the in-memory NDJSON log ring buffer.
    public func clearLogs() {
        logBuffer = RingBuffer<LogEntry>(capacity: MonitorConfig.defaultLogCapacity)
        recentLogs = []
    }

    /// Builds a scrubbed, copyable diagnostic JSON report for bug reports and support.
    public func buildDiagnosticReport() -> String {
        var dict: [String: Any] = [
            "app": "FcastMonitor",
            "version": "1.0.0",
            "health_state": healthState.statusLabel,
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
                "store_initialized": dr.storeInitialized,
                "default_model": dr.defaultModel,
                "reasoning_effort": dr.reasoningEffort,
                "api_key_ready": dr.apiKeyReady,
                "question_count": dr.questionCount,
                "revision_count": dr.revisionCount,
            ]
        }
        dict["recent_logs"] = recentLogs.suffix(20).map { "#\($0.id) [\($0.eventKind)] \($0.summary)" }
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8)
        {
            return text
        }
        return "{\"error\":\"failed to serialize diagnostic report\"}"
    }

    private func dispatchAlert(_ kind: MonitorAlertKind, body: String) {
        guard config.notificationsEnabled else { return }
        guard alertDeduplicator.shouldNotify(kind: kind) else { return }
        let notifier = self.notifier
        Task {
            await notifier.post(kind: kind, body: body)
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
