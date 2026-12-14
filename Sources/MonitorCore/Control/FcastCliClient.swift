import Foundation

/// Unified live + shadow daily budget telemetry decoded from `fcast monitor snapshot --json`.
public struct BudgetTelemetrySnapshot: Sendable, Equatable {
    public let utcDay: String
    public let liveSpentUsd: Double
    public let liveCapUsd: Double
    public let liveCacheHitPct: Double
    public let shadowSpentUsd: Double
    public let shadowCapUsd: Double

    public init(
        utcDay: String,
        liveSpentUsd: Double,
        liveCapUsd: Double,
        liveCacheHitPct: Double,
        shadowSpentUsd: Double = 0,
        shadowCapUsd: Double = 1.0
    ) {
        self.utcDay = utcDay
        self.liveSpentUsd = liveSpentUsd
        self.liveCapUsd = liveCapUsd
        self.liveCacheHitPct = liveCacheHitPct
        self.shadowSpentUsd = shadowSpentUsd
        self.shadowCapUsd = shadowCapUsd
    }

    public var combinedSpentUsd: Double { liveSpentUsd + shadowSpentUsd }

    public var liveUtilization: Double {
        guard liveCapUsd > 0 else { return 0 }
        return min(max(liveSpentUsd / liveCapUsd, 0), 1)
    }

    public var shadowUtilization: Double {
        guard shadowCapUsd > 0 else { return 0 }
        return min(max(shadowSpentUsd / shadowCapUsd, 0), 1)
    }
}

/// Single preflight diagnostic check emitted by `fcast doctor --json`.
public struct DoctorCheckSummary: Codable, Sendable, Equatable {
    public let name: String
    public let status: String
    public let message: String
    public let remediation: String?

    public init(name: String, status: String, message: String, remediation: String? = nil) {
        self.name = name
        self.status = status
        self.message = message
        self.remediation = remediation
    }
}

/// Parsed subset of `fcast doctor --json` for the Corpus & Health tab.
public struct DoctorReportSnapshot: Sendable, Equatable {
    public let healthy: Bool
    public let preflightStatus: String?
    public let checks: [DoctorCheckSummary]
    public let dataRoot: String
    public let storeInitialized: Bool
    public let defaultModel: String
    public let reasoningEffort: String
    public let apiKeyReady: Bool
    public var questionCount: Int
    public var revisionCount: Int

    public init(
        healthy: Bool,
        preflightStatus: String? = nil,
        checks: [DoctorCheckSummary] = [],
        dataRoot: String,
        storeInitialized: Bool,
        defaultModel: String,
        reasoningEffort: String,
        apiKeyReady: Bool,
        questionCount: Int,
        revisionCount: Int
    ) {
        self.healthy = healthy
        self.preflightStatus = preflightStatus
        self.checks = checks
        self.dataRoot = dataRoot
        self.storeInitialized = storeInitialized
        self.defaultModel = defaultModel
        self.reasoningEffort = reasoningEffort
        self.apiKeyReady = apiKeyReady
        self.questionCount = questionCount
        self.revisionCount = revisionCount
    }

    /// Flexibly extracts fields from `fcast doctor --json` output.
    public static func parse(from jsonData: Data) -> DoctorReportSnapshot? {
        guard let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }
        let statusStr = (obj["status"] as? String) ?? "unknown"
        let preflight = obj["preflight_status"] as? String
        let healthy = (statusStr == "ok" || statusStr == "healthy") && preflight != "fail"
        var parsedChecks: [DoctorCheckSummary] = []
        if let rawChecks = obj["checks"] as? [[String: Any]] {
            for item in rawChecks {
                if let name = item["name"] as? String,
                   let cStatus = item["status"] as? String,
                   let msg = item["message"] as? String
                {
                    parsedChecks.append(DoctorCheckSummary(
                        name: name,
                        status: cStatus,
                        message: msg,
                        remediation: item["remediation"] as? String
                    ))
                }
            }
        }
        let dataRoot = (obj["data_root"] as? String)
            ?? (obj["resolved_data_root"] as? String)
            ?? ""
        let storeInit = (obj["store_present"] as? Bool)
            ?? (obj["store_initialized"] as? Bool)
            ?? false
        let model = (obj["default_model"] as? String) ?? "unconfigured"
        let effort = (obj["reasoning_effort"] as? String) ?? "medium"
        let whoamiAuth = (obj["gemini_whoami"] as? [String: Any])?["authenticated"] as? Bool
        let apiReady = (obj["api_key_present"] as? Bool)
            ?? (obj["gemini_api_key_present"] as? Bool)
            ?? whoamiAuth
            ?? false
        let qCount = (obj["question_count"] as? Int) ?? 0
        let rCount = (obj["revision_count"] as? Int) ?? 0
        return DoctorReportSnapshot(
            healthy: healthy,
            preflightStatus: preflight,
            checks: parsedChecks,
            dataRoot: dataRoot,
            storeInitialized: storeInit,
            defaultModel: model,
            reasoningEffort: effort,
            apiKeyReady: apiReady,
            questionCount: qCount,
            revisionCount: rCount
        )
    }
}

/// Quick action commands invocable from the menu bar (read-only snapshot, dry-run, doctor, legacy bench).
public enum MonitorQuickAction: String, CaseIterable, Sendable {
    case syncForecastBench = "Sync ForecastBench"
    case runShadowDryRun = "Shadow Dry-Run"
    case runDoctor = "Run Doctor"

    public func arguments(dataRoot: String, configPath: String? = nil) -> [String] {
        var base: [String]
        switch self {
        case .syncForecastBench:
            base = ["bench", "sync", "--data-root", dataRoot]
        case .runShadowDryRun:
            base = ["shadow", "run-daily", "--dry-run", "--data-root", dataRoot]
        case .runDoctor:
            base = ["doctor", "--data-root", dataRoot]
        }
        if let configPath, !configPath.isEmpty {
            base.append(contentsOf: ["--config", configPath])
        }
        base.append("--json")
        return base
    }
}

/// Protocol seam for invoking `fcast` CLI commands cleanly in production and unit tests.
public protocol FcastCliExecutor: Sendable {
    func run(binaryPath: String, arguments: [String]) async -> SubprocessOutput
}

/// Executes `fcast` directly with bounded timeouts and concurrent pipe draining (never `/bin/sh -c`).
public final class ProcessFcastCliExecutor: FcastCliExecutor, Sendable {
    public init() {}

    public func run(binaryPath: String, arguments: [String]) async -> SubprocessOutput {
        guard FileManager.default.isExecutableFile(atPath: binaryPath) else {
            return SubprocessOutput(
                exitCode: -1,
                stderr: "fcast binary not executable at \(binaryPath)"
            )
        }
        return await SubprocessRunner.run(
            executablePath: binaryPath,
            arguments: arguments,
            timeoutSeconds: 15.0
        )
    }
}
