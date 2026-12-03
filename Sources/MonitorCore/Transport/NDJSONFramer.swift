import Foundation

/// Stateful newline-delimited JSON (NDJSON) frame parser handling arbitrary socket chunk splits
/// while enforcing `fcast-infra`'s 1 MiB per-frame size ceiling.
public struct NDJSONFramer: Sendable {
    public enum FrameResult: Sendable, Equatable {
        case event(DaemonBusEvent)
        case error(String)
    }

    public static let maxFrameBytes = 1_048_576

    private var buffer = Data()
    private var discardingOversizedLine = false
    private let decoder = JSONDecoder()

    public init() {}

    /// Appends raw socket bytes and returns every complete event or framing error decoded.
    public mutating func append(_ chunk: Data) -> [FrameResult] {
        guard !chunk.isEmpty else {
            return []
        }

        var results: [FrameResult] = []
        var scanStart = chunk.startIndex

        while scanStart < chunk.endIndex {
            if let newlineIndex = chunk[scanStart...].firstIndex(of: 0x0A) {
                let slice = chunk[scanStart..<newlineIndex]
                scanStart = chunk.index(after: newlineIndex)

                if discardingOversizedLine {
                    discardingOversizedLine = false
                    buffer.removeAll(keepingCapacity: true)
                    continue
                }

                if buffer.count + slice.count > Self.maxFrameBytes {
                    buffer.removeAll(keepingCapacity: true)
                    results.append(.error("NDJSON frame exceeded 1 MiB limit"))
                    continue
                }

                buffer.append(contentsOf: slice)
                let lineData = buffer
                buffer.removeAll(keepingCapacity: true)

                if let result = decodeLine(lineData) {
                    results.append(result)
                }
            } else {
                let remaining = chunk[scanStart...]
                scanStart = chunk.endIndex

                if discardingOversizedLine {
                    continue
                }

                if buffer.count + remaining.count > Self.maxFrameBytes {
                    buffer.removeAll(keepingCapacity: true)
                    discardingOversizedLine = true
                    results.append(.error("NDJSON frame exceeded 1 MiB limit"))
                } else {
                    buffer.append(contentsOf: remaining)
                }
            }
        }

        return results
    }

    private func decodeLine(_ raw: Data) -> FrameResult? {
        guard let line = String(data: raw, encoding: .utf8) else {
            return .error("NDJSON frame was not valid UTF-8")
        }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        guard let jsonData = trimmed.data(using: .utf8) else {
            return .error("NDJSON frame encoding error")
        }
        do {
            let event = try decoder.decode(DaemonBusEvent.self, from: jsonData)
            return .event(event)
        } catch {
            return .error("Malformed DaemonBusEvent JSON: \(error.localizedDescription)")
        }
    }
}
