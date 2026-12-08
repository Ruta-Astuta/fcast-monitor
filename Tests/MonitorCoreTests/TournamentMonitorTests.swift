import Foundation
import Testing
@testable import MonitorCore

@Suite("Tournament Monitor & Subject-Keyed Alerts")
struct TournamentMonitorTests {
    @Test("Decodes TournamentStatusSnapshot JSON with exact snake_case fields")
    func decodesTournamentStatusSnapshot() throws {
        let json = """
        {
          "as_of_utc": "2026-12-08T10:00:00Z",
          "total_open": 60,
          "total_covered": 58,
          "total_at_risk": 1,
          "total_missed": 0,
          "next_deadline_utc": "2026-12-08T13:12:00Z",
          "identity_ok": true,
          "tournaments": [
            {
              "slug": "minibench",
              "enabled": true,
              "status": "active",
              "eligible_open": 60,
              "covered": 58,
              "at_risk": 1,
              "missed": 0,
              "next_deadline_utc": "2026-12-08T13:12:00Z",
              "last_sync_utc": "2026-12-08T09:50:00Z",
              "last_sync_outcome": "ok",
              "consecutive_failures": 0,
              "prize_pool_usd": 1000.0,
              "spend_today_usd": 1.25,
              "reserve_usd": 5.0
            }
          ]
        }
        """
        let snap = try JSONDecoder().decode(TournamentStatusSnapshot.self, from: Data(json.utf8))
        #expect(snap.totalOpen == 60)
        #expect(snap.totalCovered == 58)
        #expect(snap.tournaments.first?.slug == "minibench")
        #expect(snap.tournaments.first?.prizePoolUsd == 1000.0)
    }

    @Test("Subject-keyed AlertDeduplicator does not silence distinct questions within cooldown")
    func subjectKeyedAlertDeduplication() {
        var dedup = AlertDeduplicator(cooldownSeconds: 300)
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)
        let r1 = dedup.shouldNotify(kind: .questionAtRisk, subject: "q1", now: t0)
        #expect(r1)
        let r2 = dedup.shouldNotify(kind: .questionAtRisk, subject: "q1", now: t0.addingTimeInterval(30))
        #expect(!r2)
        let r3 = dedup.shouldNotify(kind: .questionAtRisk, subject: "q2", now: t0.addingTimeInterval(30))
        #expect(r3)
        let r4 = dedup.shouldNotify(kind: .questionAtRisk, subject: "q1", now: t0.addingTimeInterval(301))
        #expect(r4)
    }

    @Test("MonitorStore handles tournament_status UDS events, title formatting, severity, and CLI fallback")
    @MainActor
    func storeUpdatesCoverageTitleAndSeverity() async {
        let fixedNow = Date(timeIntervalSince1970: 1_765_000_000)
        let deadline = ISO8601DateFormatter().string(from: fixedNow.addingTimeInterval(3 * 3600 + 12 * 60))
        let payload = """
        {"as_of_utc":"2026-12-08T10:00:00Z","total_open":60,"total_covered":58,"total_at_risk":1,"total_missed":0,"next_deadline_utc":"\(deadline)","identity_ok":true,"tournaments":[{"slug":"minibench","enabled":true,"status":"active","eligible_open":60,"covered":58,"at_risk":1,"missed":0,"next_deadline_utc":"\(deadline)","last_sync_utc":"2026-12-08T09:50:00Z","last_sync_outcome":"ok","consecutive_failures":0,"prize_pool_usd":1000.0,"spend_today_usd":0.5,"reserve_usd":5.0}]}
        """
        let cli = MockTourCliExecutor(tournamentsJson: payload)
        let alerts = MockTourAlertNotifier()
        let store = MonitorStore(
            config: MonitorConfig(dataRoot: "/tmp/fcast-test-tour"),
            cliExecutor: cli,
            notifier: alerts,
            nowProvider: { fixedNow }
        )

        store.apply(DaemonBusEvent(
            eventSeq: 10,
            eventKind: "tournament_status",
            questionId: "__tournaments__",
            forecastId: nil,
            asOfUtc: "2026-12-08T10:00:00Z",
            payloadJson: payload
        ))

        #expect(store.tournamentStatus?.totalCovered == 58)
        #expect(store.menuBarTitle.contains("58/60"))
        #expect(store.tournamentSeverity == .amber)

        store.apply(DaemonBusEvent(
            eventSeq: 11,
            eventKind: "QuestionAtRisk",
            questionId: "q_risk_1",
            forecastId: nil,
            asOfUtc: "2026-12-08T10:00:00Z",
            payloadJson: #"{"tournament_slug":"minibench"}"#
        ))
        store.apply(DaemonBusEvent(
            eventSeq: 12,
            eventKind: "QuestionAtRisk",
            questionId: "q_risk_2",
            forecastId: nil,
            asOfUtc: "2026-12-08T10:00:00Z",
            payloadJson: #"{"tournament_slug":"minibench"}"#
        ))
        try? await Task.sleep(for: .milliseconds(30))
        let sentCount = await alerts.sent.count
        #expect(sentCount == 2)

        await store.refreshCliTelemetry()
        #expect(store.tournamentStatus?.tournaments.first?.slug == "minibench")
    }
}

private final class MockTourCliExecutor: FcastCliExecutor, @unchecked Sendable {
    let tournamentsJson: String
    init(tournamentsJson: String) {
        self.tournamentsJson = tournamentsJson
    }

    func run(binaryPath: String, arguments: [String]) async -> CliCommandResult {
        if arguments.first == "monitor", arguments.dropFirst().first == "snapshot" {
            let snap = """
            {"schema_version":2,"as_of_utc":"2026-12-08T10:00:00Z","data_root":"/tmp/fcast-test-tour","daemon_running":true,"daemon_sock_present":true,"store_initialized":true,"heartbeat":null,"longest_planned_sleep_sec":null,"budget":{"spent_usd":0.5,"cap_usd":5.0,"shadow_spent_usd":0.0,"shadow_cap_usd":1.0,"pacing_tier":"Full","cache_hit_pct":0.0,"as_of_utc":"2026-12-08T10:00:00Z"},"corpus":{"question_count":1,"revision_count":1},"tournaments":\(tournamentsJson),"maintenance":{"latest_journal":null,"active_knobs":[],"pending_human_reviews":0,"fallback_streak":0,"yesterday_expectations_met":0,"yesterday_expectations_total":0,"recent_notes":[]},"recent_events":[],"dead_events_quarantined":0,"consumer_cursors":{}}
            """
            return CliCommandResult(exitCode: 0, stdout: snap, stderr: "")
        }
        return CliCommandResult(exitCode: 0, stdout: "{}", stderr: "")
    }
}

private actor MockTourAlertNotifier: AlertNotifier {
    var sent: [(MonitorAlertKind, String)] = []
    func requestAuthorizationIfNeeded() async {}
    func post(kind: MonitorAlertKind, body: String) async {
        sent.append((kind, body))
    }
}
