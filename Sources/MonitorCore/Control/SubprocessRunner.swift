import Foundation

/// Captured stdout, stderr, exit status, and timeout signal from a bounded subprocess invocation.
public struct SubprocessOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: String = "", stderr: String = "", timedOut: Bool = false) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}

private final class DataAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        let copy = data
        lock.unlock()
        return copy
    }
}

private final class ProcessExecutionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    func attach(_ process: Process) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled {
            return false
        }
        self.process = process
        return true
    }

    func terminateIfRunning() {
        lock.lock()
        cancelled = true
        let proc = process
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }
}

/// Runs child processes directly without `/bin/sh`, draining stdout & stderr concurrently
/// to avoid 64 KB pipe deadlocks and terminating hung children after `timeoutSeconds` or cancellation.
public enum SubprocessRunner {
    public static func run(
        executablePath: String,
        arguments: [String],
        timeoutSeconds: TimeInterval = 15.0
    ) async -> SubprocessOutput {
        let box = ProcessExecutionBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: executablePath)
                    process.arguments = arguments

                    let outPipe = Pipe()
                    let errPipe = Pipe()
                    process.standardOutput = outPipe
                    process.standardError = errPipe

                    let outAcc = DataAccumulator()
                    let errAcc = DataAccumulator()
                    let ioGroup = DispatchGroup()

                    guard box.attach(process) else {
                        continuation.resume(returning: SubprocessOutput(exitCode: -1, stderr: "Cancelled"))
                        return
                    }

                    do {
                        try process.run()
                    } catch {
                        continuation.resume(
                            returning: SubprocessOutput(exitCode: -1, stderr: error.localizedDescription)
                        )
                        return
                    }

                    ioGroup.enter()
                    DispatchQueue.global(qos: .utility).async {
                        outAcc.append(outPipe.fileHandleForReading.readDataToEndOfFile())
                        ioGroup.leave()
                    }

                    ioGroup.enter()
                    DispatchQueue.global(qos: .utility).async {
                        errAcc.append(errPipe.fileHandleForReading.readDataToEndOfFile())
                        ioGroup.leave()
                    }

                    let exitGroup = DispatchGroup()
                    exitGroup.enter()
                    DispatchQueue.global(qos: .utility).async {
                        process.waitUntilExit()
                        exitGroup.leave()
                    }

                    let timeout = max(timeoutSeconds, 0.05)
                    let waitResult = exitGroup.wait(timeout: .now() + timeout)
                    let timedOut = (waitResult == .timedOut)
                    if timedOut && process.isRunning {
                        process.terminate()
                        _ = exitGroup.wait(timeout: .now() + 1.0)
                    }

                    _ = ioGroup.wait(timeout: .now() + 2.0)

                    let stdoutStr = String(data: outAcc.snapshot(), encoding: .utf8) ?? ""
                    var stderrStr = String(data: errAcc.snapshot(), encoding: .utf8) ?? ""
                    if timedOut {
                        let note = "Timed out after \(Int(timeout.rounded()))s"
                        stderrStr = stderrStr.isEmpty ? note : "\(stderrStr)\n\(note)"
                    }
                    let code: Int32 = timedOut ? 124 : process.terminationStatus
                    continuation.resume(
                        returning: SubprocessOutput(
                            exitCode: code,
                            stdout: stdoutStr,
                            stderr: stderrStr,
                            timedOut: timedOut
                        )
                    )
                }
            }
        } onCancel: {
            box.terminateIfRunning()
        }
    }
}
