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

/// Fallback diagnostic summary parsed from `launchctl print gui/<uid>/<label>`.
public struct LaunchdFallbackStatus: Sendable, Equatable {
    public let state: String
    public let lastExitCode: Int32?
    public let pid: Int32?

    public init(state: String, lastExitCode: Int32?, pid: Int32?) {
        self.state = state
        self.lastExitCode = lastExitCode
        self.pid = pid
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

    public static func printArgs(
        uid: UInt32 = currentUID(),
        label: String = MonitorConfig.defaultLaunchdLabel
    ) -> [String] {
        ["print", domainTarget(uid: uid, label: label)]
    }

    /// Parses `state = ...`, `pid = ...`, and `last exit code = ...` from `launchctl print`.
    public static func parsePrintOutput(_ stdout: String) -> LaunchdFallbackStatus {
        var state = "unknown"
        var lastExitCode: Int32?
        var pid: Int32?

        for rawLine in stdout.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("state = ") {
                state = String(line.dropFirst("state = ".count))
            } else if line.hasPrefix("last exit code = ") {
                let rawValue = String(line.dropFirst("last exit code = ".count))
                if let parsed = Int32(rawValue) {
                    lastExitCode = parsed
                }
            } else if line.hasPrefix("pid = ") {
                let rawValue = String(line.dropFirst("pid = ".count))
                if let parsed = Int32(rawValue) {
                    pid = parsed
                }
            }
        }

        return LaunchdFallbackStatus(state: state, lastExitCode: lastExitCode, pid: pid)
    }
}

/// Protocol seam so unit tests can verify `launchctl` invocations without touching system state.
public protocol LaunchctlExecutor: Sendable {
    func run(arguments: [String]) async -> LaunchctlResult
}

/// Executes `/bin/launchctl` directly with an explicit arguments array (never `/bin/sh -c`).
public final class ProcessLaunchctlExecutor: LaunchctlExecutor, Sendable {
    public init() {}

    public func run(arguments: [String]) async -> LaunchctlResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: LaunchctlBuilder.executablePath)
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
                        returning: LaunchctlResult(
                            exitCode: process.terminationStatus,
                            stdout: String(data: outData, encoding: .utf8) ?? "",
                            stderr: String(data: errData, encoding: .utf8) ?? ""
                        )
                    )
                } catch {
                    continuation.resume(
                        returning: LaunchctlResult(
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
