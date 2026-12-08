import Darwin
import Dispatch
import Foundation

/// Opaque cancellation token for an active directory `DispatchSource`.
public protocol SocketDirectoryWatchHandle: AnyObject, Sendable {
    func cancel()
}

private final class VnodeWatchHandle: SocketDirectoryWatchHandle, @unchecked Sendable {
    private let source: DispatchSourceFileSystemObject
    private let queue: DispatchQueue
    private var cancelled = false

    init(source: DispatchSourceFileSystemObject, queue: DispatchQueue) {
        self.source = source
        self.queue = queue
    }

    func cancel() {
        queue.async { [weak self] in
            guard let self, !self.cancelled else { return }
            self.cancelled = true
            self.source.cancel()
        }
    }
}

/// Zero-polling kernel `EVFILT_VNODE` watcher on `<dataRoot>` that fires when `daemon.sock`
/// appears or changes, replacing periodic `launchctl print` polling while offline.
public enum SocketDirectoryWatcher {
    public static func watch(
        directoryPath: String,
        onChange: @escaping @Sendable () -> Void
    ) -> (any SocketDirectoryWatchHandle)? {
        let fd = Darwin.open(directoryPath, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let queue = DispatchQueue(
            label: "com.frankenforecast.fcast-monitor.vnode",
            qos: .utility
        )
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .link, .attrib],
            queue: queue
        )
        source.setEventHandler {
            onChange()
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        let handle = VnodeWatchHandle(source: source, queue: queue)
        source.resume()
        return handle
    }
}
