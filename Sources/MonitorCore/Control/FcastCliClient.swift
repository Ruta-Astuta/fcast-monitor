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

/// Unified live + shadow daily budget and cache telemetry decoded from `fcast shadow status --json`.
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

/// Envelope decoded from `fcast shadow status --json`.
public struct ShadowStatusEnvelope: Codable, Sendable, Equatable {
    public let status: String
    public let budgetConsumption: BudgetTelemetrySnapshot?

    enum CodingKeys: String, CodingKey {
        case status
        case budgetConsumption = "budget_consumption"
    }
}

/// Parsed subset of `fcast doctor --json` for the Corpus & Health tab.
public struct DoctorReportSnapshot: Sendable, Equatable {
    public let healthy: Bool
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
        self.dataRoot = dataRoot
        self.storeInitialized = storeInitialized
        self.defaultModel = defaultModel
        self.reasoningEffort = reasoningEffort
        self.apiKeyReady = apiKeyReady
        self.questionCount = questionCount
        self.revisionCount = revisionCount
        self.rawSummary = rawSummary
    }

    /// Flexibly extracts fields from `fcast doctor --json` output.
    public static func parse(from jsonData: Data) -> DoctorReportSnapshot? {
        guard let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }
        let statusStr = (obj["status"] as? String) ?? "unknown"
        let healthy = (statusStr == "ok" || statusStr == "healthy")
        let dataRoot = (obj["data_root"] as? String)
            ?? (obj["resolved_data_root"] as? String)
            ?? ""
        let storeInit = (obj["store_present"] as? Bool)
            ?? (obj["store_initialized"] as? Bool)
            ?? false
        let model = (obj["default_model"] as? String) ?? "gemini-4-hydrogen"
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

/// Quick action commands invocable directly from the macOS menu bar.
public enum MonitorQuickAction: String, CaseIterable, Sendable {
    case syncForecastBench = "Sync ForecastBench"
    case runShadowDryRun = "Shadow Dry-Run"
    case runDoctor = "Run Doctor"

    public func arguments(dataRoot: String) -> [String] {
        switch self {
        case .syncForecastBench:
            return ["bench", "sync", "--data-root", dataRoot, "--json"]
        case .runShadowDryRun:
            return ["shadow", "run-daily", "--dry-run", "--data-root", dataRoot, "--json"]
        case .runDoctor:
            return ["doctor", "--data-root", dataRoot, "--json"]
        }
    }
}

/// Protocol seam for invoking `fcast` CLI commands cleanly in production and unit tests.
public protocol FcastCliExecutor: Sendable {
    func run(binaryPath: String, arguments: [String]) async -> CliCommandResult
}

/// Executes `fcast` directly via `Foundation.Process` (never `/bin/sh -c`).
public final class ProcessFcastCliExecutor: FcastCliExecutor, Sendable {
    public init() {}

    public func run(binaryPath: String, arguments: [String]) async -> CliCommandResult {
        guard FileManager.default.isExecutableFile(atPath: binaryPath) else {
            return CliCommandResult(
                exitCode: -1,
                stdout: "",
                stderr: "fcast binary not found at \(binaryPath)"
            )
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: binaryPath)
                process.arguments = arguments

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                do {
                    try process.run()
                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    continuation.resume(
                        returning: CliCommandResult(
                            exitCode: process.terminationStatus,
                            stdout: String(data: outData, encoding: .utf8) ?? "",
                            stderr: String(data: errData, encoding: .utf8) ?? ""
                        )
                    )
                } catch {
                    continuation.resume(
                        returning: CliCommandResult(
                            exitCode: -1,
                            stdout: "",
                            stderr: error.localizedDescription
                        )
                    )
                }
            }
        }
    }
}
