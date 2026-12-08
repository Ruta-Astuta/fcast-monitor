import Darwin
import Foundation

/// Output captured from invoking `/bin/launchctl` directly via `Foundation.Process`.
public struct LaunchctlResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Fallback diagnostic summary parsed from `launchctl print gui/<uid>/<label>` & `print-disabled`.
public struct LaunchdFallbackStatus: Sendable, Equatable {
    public let state: String
    public let lastExitCode: Int32?
    public let pid: Int32?
    public let lastTerminatingSignal: String?
    public let explicitlyDisabled: Bool?

    public var isDisabled: Bool {
        explicitlyDisabled == true || state.lowercased().contains("disabled")
    }

    public init(
        state: String,
        lastExitCode: Int32?,
        pid: Int32?,
        lastTerminatingSignal: String? = nil,
        explicitlyDisabled: Bool? = nil
    ) {
        self.state = state
        self.lastExitCode = lastExitCode
        self.pid = pid
        self.lastTerminatingSignal = lastTerminatingSignal
        self.explicitlyDisabled = explicitlyDisabled
    }

    public func withExplicitlyDisabled(_ disabled: Bool?) -> LaunchdFallbackStatus {
        LaunchdFallbackStatus(
            state: state,
            lastExitCode: lastExitCode,
            pid: pid,
            lastTerminatingSignal: lastTerminatingSignal,
            explicitlyDisabled: disabled
        )
    }
}

/// Pure argument builders and output parsers for safe direct `/bin/launchctl` invocations.
public enum LaunchctlBuilder {
    public static let executablePath = "/bin/launchctl"

    public static func currentUID() -> UInt32 {
        Darwin.getuid()
    }

    public static func domainTarget(uid: UInt32 = currentUID(), label: String) -> String {
        "gui/\(uid)/\(label)"
    }

    public static func domainRoot(uid: UInt32 = currentUID()) -> String {
        "gui/\(uid)"
    }

    public static func kickstartArgs(
        uid: UInt32 = currentUID(),
        label: String = MonitorConfig.defaultLaunchdLabel
    ) -> [String] {
        ["kickstart", "-k", domainTarget(uid: uid, label: label)]
    }

    public static func bootoutArgs(
        uid: UInt32 = currentUID(),
        label: String = MonitorConfig.defaultLaunchdLabel
    ) -> [String] {
        ["bootout", domainTarget(uid: uid, label: label)]
    }

    public static func bootstrapArgs(
        uid: UInt32 = currentUID(),
        plistPath: String = MonitorConfig.defaultPlistPath()
    ) -> [String] {
        ["bootstrap", domainRoot(uid: uid), plistPath]
    }

    public static func enableArgs(
        uid: UInt32 = currentUID(),
        label: String = MonitorConfig.defaultLaunchdLabel
    ) -> [String] {
        ["enable", domainTarget(uid: uid, label: label)]
    }

    public static func printArgs(
        uid: UInt32 = currentUID(),
        label: String = MonitorConfig.defaultLaunchdLabel
    ) -> [String] {
        ["print", domainTarget(uid: uid, label: label)]
    }

    public static func printDisabledArgs(
        uid: UInt32 = currentUID()
    ) -> [String] {
        ["print-disabled", domainRoot(uid: uid)]
    }

    public static func isDisabledErrorOutput(_ stderr: String) -> Bool {
        let lower = stderr.lowercased()
        return lower.contains("service is disabled") || lower.contains("disabled")
    }

    /// Parses `launchctl print-disabled gui/<uid>` for `<label>`.
    public static func parsePrintDisabledOutput(_ stdout: String, label: String) -> Bool? {
        for rawLine in stdout.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.contains("\"\(label)\"") else { continue }
            let lower = line.lowercased()
            if lower.contains("=> disabled") || lower.contains("=> true") {
                return true
            }
            if lower.contains("=> enabled") || lower.contains("=> false") {
                return false
            }
        }
        return nil
    }

    /// Parses `state = ...`, `pid = ...`, `last exit code = ...`, and `last terminating signal = ...`.
    public static func parsePrintOutput(_ stdout: String) -> LaunchdFallbackStatus {
        var state = "unknown"
        var lastExitCode: Int32?
        var pid: Int32?
        var lastTerminatingSignal: String?

        for rawLine in stdout.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("state = ") {
                state = String(line.dropFirst("state = ".count))
            } else if line.hasPrefix("last exit code = ") {
                let rawValue = String(line.dropFirst("last exit code = ".count))
                if let parsed = Int32(rawValue) {
                    lastExitCode = parsed
                }
            } else if line.hasPrefix("last terminating signal = ") {
                let rawValue = String(line.dropFirst("last terminating signal = ".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = rawValue.lowercased()
                if !rawValue.isEmpty && lower != "(null)" && lower != "none" && lower != "0" {
                    lastTerminatingSignal = rawValue
                }
            } else if line.hasPrefix("pid = ") {
                let rawValue = String(line.dropFirst("pid = ".count))
                if let parsed = Int32(rawValue) {
                    pid = parsed
                }
            }
        }

        return LaunchdFallbackStatus(
            state: state,
            lastExitCode: lastExitCode,
            pid: pid,
            lastTerminatingSignal: lastTerminatingSignal
        )
    }
}

/// Protocol seam so unit tests can verify `launchctl` invocations without touching system state.
public protocol LaunchctlExecutor: Sendable {
    func run(arguments: [String]) async -> LaunchctlResult
}

/// Executes `/bin/launchctl` directly with bounded timeouts and concurrent pipe draining.
public final class ProcessLaunchctlExecutor: LaunchctlExecutor, Sendable {
    public init() {}

    public func run(arguments: [String]) async -> LaunchctlResult {
        let out = await SubprocessRunner.run(
            executablePath: LaunchctlBuilder.executablePath,
            arguments: arguments,
            timeoutSeconds: 10.0
        )
        return LaunchctlResult(exitCode: out.exitCode, stdout: out.stdout, stderr: out.stderr)
    }
}
