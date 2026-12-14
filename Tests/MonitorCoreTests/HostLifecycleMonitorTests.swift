import Foundation
import MonitorCore
import Testing

private final class StubDisabledLaunchctlExecutor: LaunchctlExecutor, @unchecked Sendable {
    let result: SubprocessOutput
    init(result: SubprocessOutput) { self.result = result }
    func run(arguments: [String]) async -> SubprocessOutput { result }
}

private final class RecordingAlertNotifier: AlertNotifier, @unchecked Sendable {
    var posted: [(MonitorAlertKind, String)] = []
    func requestAuthorizationIfNeeded() async {}
    func post(kind: MonitorAlertKind, body: String) async {
        posted.append((kind, body))
    }
}

@Suite("Host Lifecycle: Heartbeat Stall, Disabled Service & Doctor Preflight")
struct HostLifecycleMonitorTests {
    @Test("HeartbeatSnapshot decodes Rust snake_case JSON accurately")
    func heartbeatDecodeRoundTrip() throws {
        let json = """
        {
          "pid": 4242,
          "started_at_utc": "2026-12-08T01:00:00Z",
          "last_tick_utc": "2026-12-08T01:05:00Z",
          "last_tick_epoch_sec": 1796691900,
          "tick_count": 20,
          "consecutive_errors": 0,
          "safe_mode": false,
          "disk_tier": "warn",
          "disk_avail_bytes": 3221225472,
          "on_ac_power": true,
          "low_power_mode": false,
          "last_backup_epoch_sec": 1796691000,
          "last_backup_drill_utc": "2026-12-08T00:00:00Z",
          "last_error": null
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(HeartbeatSnapshot.self, from: json)
        #expect(decoded.pid == 4242)
        #expect(decoded.diskTier == .warn)
        #expect(decoded.lastBackupDrillUtc == "2026-12-08T00:00:00Z")
        #expect(decoded.tickCount == 20)
    }

    @MainActor
    @Test("MonitorStore flags stalled daemon when heartbeat exceeds 10m and deduplicates alerts")
    func stalledHeartbeatAlert() async {
        let staleHb = HeartbeatSnapshot(
            pid: 99,
            startedAtUtc: "2026-12-08T00:00:00Z",
            lastTickUtc: "2026-12-08T00:00:00Z",
            lastTickEpochSec: 1_000,
            tickCount: 3,
            diskTier: .low
        )
        let notifier = RecordingAlertNotifier()
        let store = MonitorStore(
            config: MonitorConfig(dataRoot: "/tmp/unused", notificationsEnabled: true),
            notifier: notifier,
            heartbeatReader: { _ in staleHb },
            nowProvider: { Date(timeIntervalSince1970: 1_700) }
        )

        await store.handleTransportEvent(.connected)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(store.healthState == .stalled)
        #expect(notifier.posted.count == 1)
        #expect(notifier.posted.first?.0 == .daemonStalled)

        store.evaluateHeartbeat()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(notifier.posted.count == 1)
    }

    @MainActor
    @Test("MonitorStore maps launchctl disabled state to .disabled")
    func disabledLaunchdMapping() async {
        let exec = StubDisabledLaunchctlExecutor(
            result: SubprocessOutput(exitCode: 113, stdout: "", stderr: "Service is disabled")
        )
        let store = MonitorStore(
            launchctl: exec,
            heartbeatReader: { _ in nil }
        )
        await store.probeLaunchdFallback()
        #expect(store.healthState == .disabled)
    }

    @Test("DoctorReportSnapshot decodes preflight_status and checks while keeping defaults optional")
    func doctorPreflightDecode() throws {
        let json = """
        {
          "status": "ok",
          "preflight_status": "warn",
          "checks": [
            { "name": "disk_space", "status": "pass", "message": "42.00 GiB available" },
            { "name": "protected_folder", "status": "warn", "message": "in Documents", "remediation": "move" }
          ],
          "data_root": "/tmp/fc",
          "store_initialized": true,
          "default_model": "gemini-4-hydrogen",
          "reasoning_effort": "medium",
          "api_key_present": true
        }
        """.data(using: .utf8)!
        let parsed = try #require(DoctorReportSnapshot.parse(from: json))
        #expect(parsed.healthy == true)
        #expect(parsed.preflightStatus == "warn")
        #expect(parsed.checks.count == 2)
        #expect(parsed.checks[1].remediation == "move")
    }
}
