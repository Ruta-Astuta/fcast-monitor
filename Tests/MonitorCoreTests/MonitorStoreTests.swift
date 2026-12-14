import Foundation
import Testing
@testable import MonitorCore

private final class MockDaemonTransport: DaemonTransport, Sendable {
    private let script: @Sendable () -> [TransportEvent]

    init(script: @escaping @Sendable () -> [TransportEvent]) {
        self.script = script
    }

    func stream(socketPath: String) -> AsyncStream<TransportEvent> {
        let events = script()
        return AsyncStream { continuation in
            for item in events {
                continuation.yield(item)
            }
            continuation.finish()
        }
    }
}

private actor RecordedCommands {
    var calls: [[String]] = []

    func record(_ args: [String]) {
        calls.append(args)
    }
}

private final class MockLaunchctlExecutor: LaunchctlExecutor, Sendable {
    private let recorder = RecordedCommands()
    private let responder: @Sendable ([String]) -> SubprocessOutput

    init(responder: @escaping @Sendable ([String]) -> SubprocessOutput) {
        self.responder = responder
    }

    func run(arguments: [String]) async -> SubprocessOutput {
        await recorder.record(arguments)
        return responder(arguments)
    }

    func recordedCalls() async -> [[String]] {
        await recorder.calls
    }
}

@Suite("MonitorStore")
@MainActor
struct MonitorStoreTests {
    private func makeBusEvent(seq: Int64, tier: BillingPacingTier) throws -> DaemonBusEvent {
        let summary = DaemonTickSummary(
            asOfUtc: "2026-12-03T16:50:00Z",
            pacingTier: tier,
            activeWorkflowName: "wf-\(tier.rawValue)",
            watchdogAlerts: 0,
            leasesReclaimed: 0,
            jobsDeadLettered: 0,
            totalConsumerEventsDispatched: Int(seq) * 2,
            eventsDispatchedByConsumer: ["cockpit_push": 1],
            jobsExecutedByLane: ["ingest_fast": 3],
            jobsDeferredByBudget: 0,
            durabilitySkips: 0,
            backupPath: nil,
            udsEventsBroadcast: 1,
            udsSubscribersEvicted: 0
        )
        let payload = String(decoding: try JSONEncoder().encode(summary), as: UTF8.self)
        return DaemonBusEvent(
            eventSeq: seq,
            eventKind: "metronome.tick_summary",
            questionId: "q-1",
            forecastId: nil,
            asOfUtc: "2026-12-03T16:50:00Z",
            payloadJson: payload,
            schemaVersion: 2
        )
    }

    @Test("Two-speed updates hold chart/log UI churn until popover opens")
    func twoSpeedPopoverGating() throws {
        let store = MonitorStore(
            transport: MockDaemonTransport { [] },
            launchctl: MockLaunchctlExecutor { _ in SubprocessOutput(exitCode: 0) },
            uidProvider: { 501 }
        )

        #expect(store.healthState == .unknown)
        #expect(store.daemonState == .unknown)

        let ev = try makeBusEvent(seq: 1, tier: .economy)
        store.apply(ev)

        // While popover is closed: healthState & totals update, UI chartSamples/recentLogs stay idle.
        #expect(store.healthState == .economy)
        #expect(store.daemonState == .running(workflow: "wf-Economy"))
        #expect(store.totalFramesReceived == 1)
        #expect(store.chartSamples.isEmpty)
        #expect(store.recentLogs.isEmpty)

        // Opening popover flushes buffered ring snapshots immediately.
        store.setPopoverVisible(true)
        #expect(store.chartSamples.count == 1)
        #expect(store.recentLogs.count == 1)
    }

    @Test("Surfaces crash exit code from launchctl print + print-disabled fallback when unreachable")
    func launchctlFallbackCrashExitCode() async {
        let executor = MockLaunchctlExecutor { args in
            if args.first == "print" {
                return SubprocessOutput(
                    exitCode: 0,
                    stdout: "state = waiting\nlast exit code = 42\n"
                )
            }
            if args.first == "print-disabled" {
                return SubprocessOutput(
                    exitCode: 0,
                    stdout: "\"com.frankenforecast.fcastd\" => enabled\n"
                )
            }
            return SubprocessOutput(exitCode: 0)
        }
        let store = MonitorStore(
            transport: MockDaemonTransport { [.disconnected("No such file")] },
            launchctl: executor,
            uidProvider: { 501 }
        )

        await store.handleTransportEvent(.disconnected("No such file"))
        #expect(store.healthState == .reconnecting)

        await store.probeLaunchdFallback()
        #expect(store.healthState == .crashed(exitCode: 42))
        #expect(store.daemonState == .crashed(exitCode: 42, signal: nil))
        let calls = await executor.recordedCalls()
        #expect(calls == [
            ["print", "gui/501/com.frankenforecast.fcastd"],
            ["print-disabled", "gui/501"],
        ])
    }

    @Test("Dispatches launchctl enable before bootstrap, plus kickstart and bootout")
    func launchctlControlActions() async {
        let executor = MockLaunchctlExecutor { _ in SubprocessOutput(exitCode: 0) }
        let config = MonitorConfig(
            socketPath: "/tmp/test.sock",
            launchdLabel: "com.frankenforecast.fcastd",
            plistPath: "/Users/test/Library/LaunchAgents/com.frankenforecast.fcastd.plist"
        )
        let store = MonitorStore(
            config: config,
            transport: MockDaemonTransport { [] },
            launchctl: executor,
            uidProvider: { 501 }
        )

        await store.startDaemon()
        await store.restartDaemon()
        await store.stopDaemon()

        let calls = await executor.recordedCalls()
        #expect(calls == [
            ["enable", "gui/501/com.frankenforecast.fcastd"],
            ["bootstrap", "gui/501", "/Users/test/Library/LaunchAgents/com.frankenforecast.fcastd.plist"],
            ["kickstart", "-k", "gui/501/com.frankenforecast.fcastd"],
            ["bootout", "gui/501/com.frankenforecast.fcastd"],
        ])
    }
}
