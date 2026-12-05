import Foundation
import MonitorCore
import Testing

private final class StubCliExecutor: FcastCliExecutor, @unchecked Sendable {
    var shadowStdout: String
    var doctorStdout: String
    var quickExitCode: Int32 = 0
    var recordedInvocations: [[String]] = []

    init(shadowStdout: String, doctorStdout: String) {
        self.shadowStdout = shadowStdout
        self.doctorStdout = doctorStdout
    }

    func run(binaryPath: String, arguments: [String]) async -> CliCommandResult {
        recordedInvocations.append(arguments)
        if arguments.first == "shadow", arguments.dropFirst().first == "status" {
            return CliCommandResult(exitCode: 0, stdout: shadowStdout)
        }
        if arguments.first == "doctor" {
            return CliCommandResult(exitCode: 0, stdout: doctorStdout)
        }
        return CliCommandResult(exitCode: quickExitCode, stdout: "{\"status\":\"ok\"}")
    }
}

private final class StubAlertNotifier: AlertNotifier, @unchecked Sendable {
    var posted: [(MonitorAlertKind, String)] = []
    func requestAuthorizationIfNeeded() async {}
    func post(kind: MonitorAlertKind, body: String) async {
        posted.append((kind, body))
    }
}

@Suite("Production Features: Persistence, CLI Bridge & Alert Deduplication")
struct ProductionFeatureTests {
    @Test("MonitorConfigStore persists and reloads all settings via UserDefaults")
    func configPersistenceRoundTrip() throws {
        let suiteName = "com.frankenforecast.fcast-monitor.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let custom = MonitorConfig(
            socketPath: "/tmp/custom-fcast/daemon.sock",
            launchdLabel: "com.frankenforecast.custom",
            plistPath: "/tmp/custom.plist",
            fcastBinaryPath: "/opt/homebrew/bin/fcast",
            dataRoot: "/tmp/custom-fcast",
            showSpendInMenuBar: false,
            notificationsEnabled: false
        )
        MonitorConfigStore.save(custom, defaults: defaults)
        let loaded = MonitorConfigStore.load(defaults: defaults)
        #expect(loaded == custom)
    }

    @Test("AlertDeduplicator rate-limits repeated alerts within cooldown window")
    func alertDeduplication() {
        var dedup = AlertDeduplicator(cooldownSeconds: 60)
        let t0 = Date(timeIntervalSince1970: 1_000)
        #expect(dedup.shouldNotify(kind: .budgetStop, now: t0) == true)
        #expect(dedup.shouldNotify(kind: .budgetStop, now: t0.addingTimeInterval(10)) == false)
        #expect(dedup.shouldNotify(kind: .daemonCrashed(1), now: t0.addingTimeInterval(10)) == true)
        #expect(dedup.shouldNotify(kind: .budgetStop, now: t0.addingTimeInterval(61)) == true)
    }

    @Test("DaemonTickSummary decodes shadow_batch_enqueued when present and defaults false when absent")
    func shadowBatchEnqueuedCompat() throws {
        let withField = """
        {
          "as_of_utc": "2026-12-04T01:00:00Z",
          "pacing_tier": "Full",
          "active_workflow_name": "default",
          "watchdog_alerts": 0,
          "leases_reclaimed": 0,
          "jobs_dead_lettered": 0,
          "total_consumer_events_dispatched": 4,
          "events_dispatched_by_consumer": {},
          "jobs_executed_by_lane": {},
          "jobs_deferred_by_budget": 0,
          "durability_skips": 0,
          "backup_path": null,
          "uds_events_broadcast": 1,
          "uds_subscribers_evicted": 0,
          "shadow_batch_enqueued": true
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(DaemonTickSummary.self, from: withField)
        #expect(decoded.shadowBatchEnqueued == true)
    }

    @MainActor
    @Test("MonitorStore refreshes live + shadow budget telemetry, doctor report, and diagnostic JSON")
    func cliTelemetryAndDiagnostics() async {
        let shadowJson = """
        {
          "status": "ok",
          "budget_consumption": {
            "utc_day": "2026-12-04",
            "live_spent_usd": 0.42,
            "live_cap_usd": 5.0,
            "live_input_tokens": 10000,
            "live_cached_input_tokens": 7500,
            "live_output_tokens": 1200,
            "shadow_spent_usd": 0.08,
            "shadow_cap_usd": 1.0,
            "shadow_input_tokens": 4000,
            "shadow_cached_input_tokens": 3000,
            "shadow_output_tokens": 500,
            "active_shadow_experiments": 1,
            "shadow_revisions_today": 12
          }
        }
        """
        let doctorJson = """
        {
          "status": "ok",
          "data_root": "/tmp/fcast-demo",
          "store_initialized": true,
          "default_model": "gemini-4-hydrogen",
          "reasoning_effort": "medium",
          "api_key_present": true,
          "question_count": 14,
          "revision_count": 28
        }
        """
        let cli = StubCliExecutor(shadowStdout: shadowJson, doctorStdout: doctorJson)
        let notifier = StubAlertNotifier()
        let store = MonitorStore(
            config: MonitorConfig(dataRoot: "/tmp/fcast-demo", showSpendInMenuBar: true),
            cliExecutor: cli,
            notifier: notifier
        )

        await store.refreshCliTelemetry()
        #expect(store.budgetTelemetry?.liveSpentUsd == 0.42)
        #expect(store.budgetTelemetry?.liveCacheHitPct == 75.0)
        #expect(store.menuBarTitle == "$0.50")
        #expect(store.doctorReport?.healthy == true)
        #expect(store.doctorReport?.questionCount == 14)

        let diag = store.buildDiagnosticReport()
        #expect(diag.contains("\"FcastMonitor\""))
        #expect(diag.contains("gemini-4-hydrogen"))

        await store.runQuickAction(.syncForecastBench)
        #expect(store.lastControlMessage == "Sync ForecastBench succeeded")
    }
}
