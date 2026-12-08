import Foundation

/// Output captured from invoking the `fcast` CLI directly via `Foundation.Process`.
public struct CliCommandResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Unified live + shadow daily budget and cache telemetry decoded from `fcast monitor snapshot --json`
/// (or legacy `fcast shadow status --json`).
public struct BudgetTelemetrySnapshot: Codable, Sendable, Equatable {
    public let utcDay: String
    public let liveSpentUsd: Double
    public let liveCapUsd: Double
    public let liveInputTokens: Int64
    public let liveCachedInputTokens: Int64
    public let liveOutputTokens: Int64
    public let shadowSpentUsd: Double
    public let shadowCapUsd: Double
    public let shadowInputTokens: Int64
    public let shadowCachedInputTokens: Int64
    public let shadowOutputTokens: Int64
    public let activeShadowExperiments: Int
    public let shadowRevisionsToday: Int

    public init(
        utcDay: String,
        liveSpentUsd: Double,
        liveCapUsd: Double,
        liveInputTokens: Int64 = 0,
        liveCachedInputTokens: Int64 = 0,
        liveOutputTokens: Int64 = 0,
        shadowSpentUsd: Double = 0,
        shadowCapUsd: Double = 1.0,
        shadowInputTokens: Int64 = 0,
        shadowCachedInputTokens: Int64 = 0,
        shadowOutputTokens: Int64 = 0,
        activeShadowExperiments: Int = 0,
        shadowRevisionsToday: Int = 0
    ) {
        self.utcDay = utcDay
        self.liveSpentUsd = liveSpentUsd
        self.liveCapUsd = liveCapUsd
        self.liveInputTokens = liveInputTokens
        self.liveCachedInputTokens = liveCachedInputTokens
        self.liveOutputTokens = liveOutputTokens
        self.shadowSpentUsd = shadowSpentUsd
        self.shadowCapUsd = shadowCapUsd
        self.shadowInputTokens = shadowInputTokens
        self.shadowCachedInputTokens = shadowCachedInputTokens
        self.shadowOutputTokens = shadowOutputTokens
        self.activeShadowExperiments = activeShadowExperiments
        self.shadowRevisionsToday = shadowRevisionsToday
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

    public var liveCacheHitPct: Double {
        guard liveInputTokens > 0 else { return 0 }
        return (Double(liveCachedInputTokens) / Double(liveInputTokens)) * 100.0
    }

    public var shadowCacheHitPct: Double {
        guard shadowInputTokens > 0 else { return 0 }
        return (Double(shadowCachedInputTokens) / Double(shadowInputTokens)) * 100.0
    }

    enum CodingKeys: String, CodingKey {
        case utcDay = "utc_day"
        case liveSpentUsd = "live_spent_usd"
        case liveCapUsd = "live_cap_usd"
        case liveInputTokens = "live_input_tokens"
        case liveCachedInputTokens = "live_cached_input_tokens"
        case liveOutputTokens = "live_output_tokens"
        case shadowSpentUsd = "shadow_spent_usd"
        case shadowCapUsd = "shadow_cap_usd"
        case shadowInputTokens = "shadow_input_tokens"
        case shadowCachedInputTokens = "shadow_cached_input_tokens"
        case shadowOutputTokens = "shadow_output_tokens"
        case activeShadowExperiments = "active_shadow_experiments"
        case shadowRevisionsToday = "shadow_revisions_today"
    }
}

/// Envelope decoded from `fcast shadow status --json` (kept for backward fixture compatibility).
public struct ShadowStatusEnvelope: Codable, Sendable, Equatable {
    public let status: String
    public let budgetConsumption: BudgetTelemetrySnapshot?

    enum CodingKeys: String, CodingKey {
        case status
        case budgetConsumption = "budget_consumption"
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
    public let questionCount: Int
    public let revisionCount: Int
    public let rawSummary: String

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
        revisionCount: Int,
        rawSummary: String = ""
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
        self.rawSummary = rawSummary
    }

    public func withCorpusCounts(questionCount: Int, revisionCount: Int) -> DoctorReportSnapshot {
        DoctorReportSnapshot(
            healthy: healthy,
            preflightStatus: preflightStatus,
            checks: checks,
            dataRoot: dataRoot,
            storeInitialized: storeInitialized,
            defaultModel: defaultModel,
            reasoningEffort: reasoningEffort,
            apiKeyReady: apiKeyReady,
            questionCount: questionCount,
            revisionCount: revisionCount,
            rawSummary: rawSummary
        )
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
            revisionCount: rCount,
            rawSummary: statusStr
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
    func run(binaryPath: String, arguments: [String]) async -> CliCommandResult
}

/// Executes `fcast` directly with bounded timeouts and concurrent pipe draining (never `/bin/sh -c`).
public final class ProcessFcastCliExecutor: FcastCliExecutor, Sendable {
    public init() {}

    public func run(binaryPath: String, arguments: [String]) async -> CliCommandResult {
        guard FileManager.default.isExecutableFile(atPath: binaryPath) else {
            return CliCommandResult(
                exitCode: -1,
                stdout: "",
                stderr: "fcast binary not executable at \(binaryPath)"
            )
        }
        let out = await SubprocessRunner.run(
            executablePath: binaryPath,
            arguments: arguments,
            timeoutSeconds: 15.0
        )
        return CliCommandResult(exitCode: out.exitCode, stdout: out.stdout, stderr: out.stderr)
    }
}
