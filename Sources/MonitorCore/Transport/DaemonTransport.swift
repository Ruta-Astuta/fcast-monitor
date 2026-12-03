import Darwin
import Dispatch
import Foundation

/// Stream events yielded by a `DaemonTransport`.
public enum TransportEvent: Sendable, Equatable {
    case connected
    case event(DaemonBusEvent)
    case frameError(String)
    case disconnected(String)
}

/// Abstract push-event stream protocol enabling deterministic headless testing of reconnects,
/// partial frames, and daemon crashes without live sockets.
public protocol DaemonTransport: Sendable {
    func stream(socketPath: String) -> AsyncStream<TransportEvent>
}

/// Pure POSIX `AF_UNIX` + `DispatchSource.makeReadSource` push transport (zero SwiftNIO, zero polling).
public final class UnixSocketTransport: DaemonTransport, Sendable {
    public static let maxSunPathBytes = 104

    public init() {}

    public func stream(socketPath: String) -> AsyncStream<TransportEvent> {
        AsyncStream { continuation in
            let queue = DispatchQueue(
                label: "com.frankenforecast.fcast-monitor.uds",
                qos: .utility
            )
            let pump = StreamPump(socketPath: socketPath, queue: queue, continuation: continuation)
            continuation.onTermination = { _ in
                queue.async {
                    pump.shutdown(emitDisconnect: nil)
                }
            }
            queue.async {
                pump.start()
            }
        }
    }

    /// Validates POSIX `sun_path` length (`1..<104` UTF-8 bytes) before `connect`.
    public static func validateSocketPath(_ path: String) -> String? {
        let byteCount = path.utf8.count
        if byteCount == 0 {
            return "Unix socket path must not be empty"
        }
        if byteCount >= maxSunPathBytes {
            return "Unix socket path exceeds 103-byte sun_path limit (\(byteCount) bytes)"
        }
        return nil
    }
}

/// Serial-queue-confined POSIX UDS reader pump; all mutable state is touched exclusively on `queue`.
private final class StreamPump: @unchecked Sendable {
    private let socketPath: String
    private let queue: DispatchQueue
    private let continuation: AsyncStream<TransportEvent>.Continuation
    private var fd: Int32 = -1
    private var readSource: DispatchSourceRead?
    private var framer = NDJSONFramer()
    private var finished = false

    init(
        socketPath: String,
        queue: DispatchQueue,
        continuation: AsyncStream<TransportEvent>.Continuation
    ) {
        self.socketPath = socketPath
        self.queue = queue
        self.continuation = continuation
    }

    func start() {
        if let validationError = UnixSocketTransport.validateSocketPath(socketPath) {
            shutdown(emitDisconnect: validationError)
            return
        }

        let sock = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard sock >= 0 else {
            shutdown(emitDisconnect: "socket() failed: \(String(cString: strerror(errno)))")
            return
        }

        var addr = sockaddr_un()
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        addr.sun_family = sa_family_t(AF_UNIX)

        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: maxLen) { dst in
                socketPath.withCString { src in
                    _ = strlcpy(dst, src, maxLen)
                }
            }
        }

        let connectStatus: Int32 = withUnsafePointer(to: &addr) { addrPtr in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(sock, saPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard connectStatus == 0 else {
            let reason = "connect(\(socketPath)) failed: \(String(cString: strerror(errno)))"
            Darwin.close(sock)
            shutdown(emitDisconnect: reason)
            return
        }

        let currentFlags = Darwin.fcntl(sock, F_GETFL, 0)
        if currentFlags >= 0 {
            _ = Darwin.fcntl(sock, F_SETFL, currentFlags | O_NONBLOCK)
        }

        self.fd = sock
        let source = DispatchSource.makeReadSource(fileDescriptor: sock, queue: queue)
        source.setEventHandler { [weak self] in
            self?.drainReadableBytes()
        }
        source.setCancelHandler { [weak self] in
            self?.closeFdIfOpen()
        }
        self.readSource = source
        source.resume()
        continuation.yield(.connected)
    }

    private func drainReadableBytes() {
        guard fd >= 0, !finished else {
            return
        }

        var scratch = [UInt8](repeating: 0, count: 16_384)
        while true {
            let bytesRead = scratch.withUnsafeMutableBytes { buf -> Int in
                guard let base = buf.baseAddress else { return -1 }
                return Darwin.read(fd, base, buf.count)
            }

            if bytesRead > 0 {
                let data = Data(scratch[..<bytesRead])
                for item in framer.append(data) {
                    switch item {
                    case let .event(ev):
                        continuation.yield(.event(ev))
                    case let .error(msg):
                        continuation.yield(.frameError(msg))
                    }
                }
            } else if bytesRead == 0 {
                shutdown(emitDisconnect: "Daemon closed daemon.sock")
                return
            } else {
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    return
                }
                if errno == EINTR {
                    continue
                }
                shutdown(emitDisconnect: "UDS read error: \(String(cString: strerror(errno)))")
                return
            }
        }
    }

    private func closeFdIfOpen() {
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }

    func shutdown(emitDisconnect reason: String?) {
        guard !finished else {
            return
        }
        finished = true
        if let source = readSource {
            readSource = nil
            source.cancel()
        } else {
            closeFdIfOpen()
        }
        if let reason {
            continuation.yield(.disconnected(reason))
        }
        continuation.finish()
    }
}
