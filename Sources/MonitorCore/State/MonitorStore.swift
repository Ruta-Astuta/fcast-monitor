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
    public var activeDocTopic: DocTopic?

    @ObservationIgnored private var sampleBuffer = RingBuffer<TelemetrySample>(
        capacity: MonitorConfig.defaultSampleCapacity
    )
    @ObservationIgnored private var logBuffer = RingBuffer<LogEntry>(
        capacity: MonitorConfig.defaultLogCapacity
    )
    @ObservationIgnored private let transport: any DaemonTransport
    @ObservationIgnored private let launchctl: any LaunchctlExecutor
    @ObservationIgnored private let uidProvider: @Sendable () -> UInt32
    @ObservationIgnored private let uiCoalesceInterval: Duration
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var lastUiPublishAt: ContinuousClock.Instant?
    @ObservationIgnored private var pendingUiFlushTask: Task<Void, Never>?

    public init(
        config: MonitorConfig = MonitorConfig(),
        transport: any DaemonTransport = UnixSocketTransport(),
        launchctl: any LaunchctlExecutor = ProcessLaunchctlExecutor(),
        uidProvider: @escaping @Sendable () -> UInt32 = { LaunchctlBuilder.currentUID() },
        uiCoalesceInterval: Duration = .milliseconds(300)
    ) {
        self.config = config
        self.transport = transport
        self.launchctl = launchctl
        self.uidProvider = uidProvider
        self.uiCoalesceInterval = uiCoalesceInterval
    }

    public func updateConfig(_ newConfig: MonitorConfig) {
        let socketChanged = newConfig.socketPath != config.socketPath
        self.config = newConfig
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
