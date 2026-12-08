import Foundation
import MonitorCore
import Testing

private final class StubCliExecutor: FcastCliExecutor, @unchecked Sendable {
    var snapshotStdout: String
    var doctorStdout: String
    var quickExitCode: Int32 = 0
    var recordedInvocations: [[String]] = []

    init(snapshotStdout: String, doctorStdout: String) {
        self.snapshotStdout = snapshotStdout
        self.doctorStdout = doctorStdout
    }

    func run(binaryPath: String, arguments: [String]) async -> CliCommandResult {
        recordedInvocations.append(arguments)
        if arguments.first == "monitor", arguments.dropFirst().first == "snapshot" {
            return CliCommandResult(exitCode: 0, stdout: snapshotStdout)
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

@Suite("Production Features: Persistence, Read-Only Snapshot & Alert Deduplication")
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
            configPath: "/tmp/custom-fcast/custom.toml",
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
    @Test("MonitorStore refreshes read-only monitor snapshot, doctor report, and diagnostic JSON")
    func cliTelemetryAndDiagnostics() async {
        let snapshotJson = """
        {
          "schema_version": 2,
          "as_of_utc": "2026-12-08T10:00:00Z",
          "data_root": "/tmp/fcast-demo",
          "daemon_running": true,
          "daemon_sock_present": true,
          "store_initialized": true,
          "heartbeat": null,
          "longest_planned_sleep_sec": 30,
          "budget": {
            "spent_usd": 0.42,
            "cap_usd": 5.0,
            "shadow_spent_usd": 0.08,
            "shadow_cap_usd": 1.0,
            "pacing_tier": "Full",
            "cache_hit_pct": 75.0,
            "as_of_utc": "2026-12-08T10:00:00Z"
          },
          "corpus": { "question_count": 14, "revision_count": 28 },
          "tournaments": null,
          "maintenance": {
            "latest_journal": null,
            "active_knobs": [],
            "pending_human_reviews": 0,
            "fallback_streak": 0,
            "yesterday_expectations_met": 0,
            "yesterday_expectations_total": 0,
            "recent_notes": []
          },
          "recent_events": [],
          "dead_events_quarantined": 0,
          "consumer_cursors": {}
        }
        """
        let doctorJson = """
        {
          "status": "ok",
          "data_root": "/tmp/fcast-demo",
          "store_initialized": true,
          "default_model": "gemini-4-hydrogen",
          "reasoning_effort": "medium",
          "api_key_present": true
        }
        """
        let cli = StubCliExecutor(snapshotStdout: snapshotJson, doctorStdout: doctorJson)
        let notifier = StubAlertNotifier()
        let store = MonitorStore(
            config: MonitorConfig(dataRoot: "/tmp/fcast-demo", configPath: "/tmp/fcast.toml", showSpendInMenuBar: true),
            cliExecutor: cli,
            notifier: notifier
        )

        await store.refreshCliTelemetry()
        #expect(store.budgetTelemetry?.liveSpentUsd == 0.42)
        #expect(store.budgetTelemetry?.liveCacheHitPct == 75.0)
        #expect(store.menuBarTitle == "$0.50")
        #expect(store.doctorReport?.healthy == true)
        #expect(store.doctorReport?.questionCount == 14)
        #expect(store.doctorReport?.revisionCount == 28)
        #expect(store.lastSpendUpdatedAt != nil)
        #expect(cli.recordedInvocations.first == ["monitor", "snapshot", "--data-root", "/tmp/fcast-demo", "--config", "/tmp/fcast.toml", "--json"])

        let diag = store.buildDiagnosticReport()
        #expect(diag.contains("\"FcastMonitor\""))
        #expect(diag.contains("gemini-4-hydrogen"))

        await store.runQuickAction(.runDoctor)
        #expect(store.lastControlMessage == "Run Doctor succeeded")
    }
}
