import Foundation
import Testing
@testable import MonitorCore

@Suite("Golden Contract Fixtures")
struct GoldenFixtureTests {
    private func fixturesDirectory() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MonitorCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("fixtures", isDirectory: true)
    }

    private func loadFixtureData(_ name: String) throws -> Data {
        let url = fixturesDirectory().appendingPathComponent(name)
        return try Data(contentsOf: url)
    }

    @Test("Decodes canonical DaemonTickSummary golden JSON")
    func decodeTickSummaryFixture() throws {
        let data = try loadFixtureData("daemon_tick_summary.json")
        let summary = try JSONDecoder().decode(DaemonTickSummary.self, from: data)

        #expect(summary.asOfUtc == "2026-12-03T16:50:00Z")
        #expect(summary.pacingTier == .economy)
        #expect(summary.activeWorkflowName == "economy_single_report_reduced_panel")
        #expect(summary.watchdogAlerts == 1)
        #expect(summary.leasesReclaimed == 0)
        #expect(summary.jobsDeadLettered == 0)
        #expect(summary.totalConsumerEventsDispatched == 16)
        #expect(summary.eventsDispatchedByConsumer.count == 8)
        for consumer in OutboxConsumerID.allCases {
            #expect(summary.eventsDispatchedByConsumer[consumer.rawValue] == 2)
        }
        #expect(summary.jobsExecutedByLane[MetronomeLane.ingestFast.rawValue] == 5)
        #expect(summary.jobsExecutedByLane[MetronomeLane.beliefStream.rawValue] == 3)
        #expect(summary.jobsExecutedByLane[MetronomeLane.epistemicHeavy.rawValue] == 1)
        #expect(summary.jobsExecutedByLane[MetronomeLane.maintenance.rawValue] == 1)
        #expect(summary.jobsDeferredByBudget == 1)
        #expect(summary.durabilitySkips == 0)
        #expect(summary.backupPath == "/Users/macbookpro/.local/share/fcast/backups/ops_1796316600.fsqlite.zst")
        #expect(summary.udsEventsBroadcast == 2)
        #expect(summary.udsSubscribersEvicted == 0)
    }

    @Test("Decodes canonical DaemonBusEvent golden JSON and nested TickSummary")
    func decodeBusEventFixture() throws {
        let data = try loadFixtureData("daemon_bus_event.json")
        let event = try JSONDecoder().decode(DaemonBusEvent.self, from: data)

        #expect(event.eventSeq == 42)
        #expect(event.eventKind == "metronome.tick_summary")
        #expect(event.questionId == "q-metaculus-99104")
        #expect(event.forecastId == "fc-rev-007")
        #expect(event.asOfUtc == "2026-12-03T16:50:00Z")

        let nested = try #require(event.decodeTickSummary())
        let expectedData = try loadFixtureData("daemon_tick_summary.json")
        let expected = try JSONDecoder().decode(DaemonTickSummary.self, from: expectedData)
        #expect(nested == expected)
    }

    @Test("Decodes canonical fcast daemon status snapshot JSON")
    func decodeStatusSnapshotFixture() throws {
        let data = try loadFixtureData("daemon_status_snapshot.json")
        let snapshot = try JSONDecoder().decode(DaemonStatusSnapshot.self, from: data)

        #expect(snapshot.status == "ok")
        #expect(snapshot.subverb == "status")
        #expect(snapshot.daemonRunning == true)
        #expect(snapshot.daemonSockPresent == true)
        #expect(snapshot.storeInitialized == true)
        #expect(snapshot.spentUsd == 7.42)
        #expect(snapshot.capUsd == 10.0)
        #expect(snapshot.pacingTier == .economy)
        #expect(snapshot.jobs.queued == 4)
        #expect(snapshot.jobs.running == 2)
        #expect(snapshot.jobs.succeeded == 128)
        #expect(snapshot.jobs.failed == 1)
        #expect(snapshot.consumerCursors["maintenance_archiver"] == 41)
        #expect(snapshot.consumerCursors["cockpit_push"] == 42)
    }
}
