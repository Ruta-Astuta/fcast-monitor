import Foundation
import Testing
@testable import MonitorCore

@Suite("Doc 9 Redesign & Reliability Fixes")
struct RedesignAndReliabilityTests {
    @MainActor
    @Test("Starts at Unknown (never false green on connect before snapshot or summary)")
    func startsAtUnknownNeverFalseGreen() async {
        let store = MonitorStore(
            config: MonitorConfig(dataRoot: "/tmp/nonexistent-fcast-dir"),
            heartbeatReader: { _ in nil }
        )
        #expect(store.healthState == .unknown)
        #expect(store.daemonState == .unknown)
        #expect(store.tournamentState == .unknown)
        #expect(store.budgetState == .unknown)

        await store.handleTransportEvent(.connected)
        #expect(store.healthState == .unknown)
        #expect(store.daemonState == .unknown)
    }

    @MainActor
    @Test("monitor.snapshot event sets 3 states, deduplicates stream logs, and flags schema mismatches")
    func snapshotEventThreeStatesDedupAndSchemaMismatch() throws {
        let store = MonitorStore(
            config: MonitorConfig(dataRoot: "/tmp/nonexistent-fcast-dir"),
            heartbeatReader: { _ in nil }
        )

        let snapJson = """
        {
          "schema_version": 99,
          "as_of_utc": "2026-12-08T12:00:00Z",
          "data_root": "/tmp/nonexistent-fcast-dir",
          "daemon_running": true,
          "daemon_sock_present": true,
          "store_initialized": true,
          "heartbeat": null,
          "longest_planned_sleep_sec": 30,
          "budget": {
            "spent_usd": 1.25,
            "cap_usd": 5.0,
            "shadow_spent_usd": 0.1,
            "shadow_cap_usd": 1.0,
            "pacing_tier": "Full",
            "cache_hit_pct": 80.0,
            "as_of_utc": "2026-12-08T12:00:00Z"
          },
          "corpus": { "question_count": 40, "revision_count": 120 },
          "tournaments": {
            "as_of_utc": "2026-12-08T12:00:00Z",
            "total_open": 60,
            "total_covered": 58,
            "total_at_risk": 1,
            "total_missed": 0,
            "next_deadline_utc": "2026-12-08T15:00:00Z",
            "identity_ok": true,
            "tournaments": []
          },
          "maintenance": {
            "latest_journal": {
              "entry_id": "dm1",
              "created_utc": "2026-12-08T00:00:00Z",
              "loop_tier": "daily_maintenance",
              "action_kind": "advisory",
              "knob_id": null,
              "expected_effect": "reduce tail risk",
              "grade_status": "pending",
              "observed_effect": null,
              "graded_utc": null
            },
            "active_knobs": [],
            "pending_human_reviews": 1,
            "fallback_streak": 0,
            "yesterday_expectations_met": 3,
            "yesterday_expectations_total": 4,
            "recent_notes": ["Check BLS series ID"]
          },
          "recent_events": [],
          "dead_events_quarantined": 2,
          "consumer_cursors": { "cockpit_push": 55 }
        }
        """

        let ev = DaemonBusEvent(
            eventSeq: 101,
            eventKind: "monitor.snapshot",
            questionId: "__daemon__",
            forecastId: nil,
            asOfUtc: "2026-12-08T12:00:00Z",
            payloadJson: snapJson,
            schemaVersion: 99
        )
        store.apply(ev)
        store.apply(ev) // duplicate delivery of same event must dedup log entries
        store.setPopoverVisible(true)

        #expect(store.schemaMismatchWarning != nil)
        #expect(store.corpusCounts?.questionCount == 40)
        #expect(store.maintenanceSnapshot.yesterdayExpectationsMet == 3)
        #expect(store.isNeedsYouActive == true)
        #expect(store.tournamentState == .atRisk(count: 1))
        #expect(store.budgetState == .withinPlan)
        #expect(store.recentLogs.count == 1)
        #expect(store.deadEventsQuarantined == 2)
        #expect(store.consumerCursors["cockpit_push"] == 55)
    }

    @MainActor
    @Test("Liveness threshold scales by 2 * longestPlannedSleepSec, respects backingOff & wake grace, and clears Stall on recovery")
    func adaptiveLivenessRecoveryAndWakeGrace() async {
        final class TestClockAndHb: @unchecked Sendable {
            var nowEpoch: TimeInterval = 2_000
            var hb = HeartbeatSnapshot(
                pid: 1,
                startedAtUtc: "2026-12-08T00:00:00Z",
                lastTickUtc: "2026-12-08T00:10:00Z",
                lastTickEpochSec: 1_900,
                tickCount: 5,
                consecutiveErrors: 4,
                longestPlannedSleepSec: 120
            )
        }
        let state = TestClockAndHb()
        let store = MonitorStore(
            config: MonitorConfig(dataRoot: "/tmp/unused", notificationsEnabled: false),
            heartbeatReader: { _ in state.hb },
            nowProvider: { Date(timeIntervalSince1970: state.nowEpoch) }
        )

        await store.handleTransportEvent(.connected)
        // 100s < 240s, consecutiveErrors=4 -> BackingOff, NOT false Stalled!
        #expect(store.daemonState == .backingOff(errors: 4, lastError: nil))

        // Wake grace skips the immediate next check even if wall clock jumped
        state.nowEpoch = 2_600 // age = 700s > 240s
        store.noteSystemWake()
        store.evaluateHeartbeat()
        #expect(store.daemonState == .backingOff(errors: 4, lastError: nil))

        // Next check triggers Stalled
        store.evaluateHeartbeat()
        #expect(store.daemonState == .stalled(ageSec: 700))

        // Recovery clears Stalled cleanly
        state.hb = HeartbeatSnapshot(
            pid: 1,
            startedAtUtc: "2026-12-08T00:00:00Z",
            lastTickUtc: "2026-12-08T00:43:00Z",
            lastTickEpochSec: 2_590,
            tickCount: 6,
            consecutiveErrors: 0,
            longestPlannedSleepSec: 15
        )
        store.evaluateHeartbeat()
        #expect(store.daemonState == .running(workflow: nil))
        #expect(store.healthState == .healthy)
    }

    @Test("LaunchAgentPlistReader extracts data-root, config, label, and derives daemon.sock")
    func plistReaderExtractsFlags() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>com.frankenforecast.fcastd</string>
            <key>ProgramArguments</key>
            <array>
                <string>/Users/test/.local/bin/fcast</string>
                <string>daemon</string>
                <string>start</string>
                <string>--data-root</string>
                <string>/Users/test/.local/share/fcast</string>
                <string>--config=/Users/test/custom/fcast.toml</string>
            </array>
        </dict>
        </plist>
        """.data(using: .utf8)!

        let spec = LaunchAgentPlistReader.parse(plistData: xml)
        #expect(spec?.label == "com.frankenforecast.fcastd")
        #expect(spec?.binaryPath == "/Users/test/.local/bin/fcast")
        #expect(spec?.dataRoot == "/Users/test/.local/share/fcast")
        #expect(spec?.configPath == "/Users/test/custom/fcast.toml")
        #expect(spec?.derivedSocketPath == "/Users/test/.local/share/fcast/daemon.sock")
    }

    @Test("LaunchctlBuilder parses print-disabled and terminating signals and defaultDataRoot matches fcast")
    func launchctlSignalAndDataRootParity() {
        let disabledOut = """
        disabled services = {
            "com.apple.foo" => enabled
            "com.frankenforecast.fcastd" => disabled
        }
        """
        #expect(LaunchctlBuilder.parsePrintDisabledOutput(disabledOut, label: "com.frankenforecast.fcastd") == true)

        let printOut = """
        state = waiting
        last terminating signal = 9
        """
        let parsed = LaunchctlBuilder.parsePrintOutput(printOut)
        #expect(parsed.lastTerminatingSignal == "9")

        let root = MonitorConfig.defaultDataRoot(environment: [:], homeDirectory: "/tmp/no-such-home")
        #expect(root == "/tmp/no-such-home/.local/share/fcast")
        #expect(MonitorConfig.defaultSocketPath(environment: [:], homeDirectory: "/tmp/no-such-home") == "/tmp/no-such-home/.local/share/fcast/daemon.sock")
    }

    @Test("SubprocessRunner enforces timeout and concurrent pipe draining without hanging")
    func subprocessRunnerTimeout() async {
        let res = await SubprocessRunner.run(
            executablePath: "/bin/sleep",
            arguments: ["5"],
            timeoutSeconds: 0.15
        )
        #expect(res.timedOut == true)
        #expect(res.exitCode == 124)
    }

    @Test("SystemAlertNotifier builds deterministic subject-keyed notification IDs")
    func subjectNotificationIdentifier() {
        let id1 = SystemAlertNotifier.notificationIdentifier(kind: .questionAtRisk, subject: "q/macro:123")
        let id2 = SystemAlertNotifier.notificationIdentifier(kind: .questionAtRisk, subject: "q/macro:123")
        let id3 = SystemAlertNotifier.notificationIdentifier(kind: .questionAtRisk, subject: "q/macro:999")
        #expect(id1 == id2)
        #expect(id1 != id3)
    }
}
