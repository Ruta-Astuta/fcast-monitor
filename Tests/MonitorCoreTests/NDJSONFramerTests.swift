import Foundation
import Testing
@testable import MonitorCore

@Suite("NDJSONFramer")
struct NDJSONFramerTests {
    private func sampleLine(seq: Int64) throws -> Data {
        let event = DaemonBusEvent(
            eventSeq: seq,
            eventKind: "tick",
            questionId: "q-\(seq)",
            forecastId: nil,
            asOfUtc: "2026-12-03T16:50:00Z",
            payloadJson: "{}"
        )
        var data = try JSONEncoder().encode(event)
        data.append(0x0A)
        return data
    }

    @Test("Reassembles partial chunks and skips blank lines")
    func partialChunksAndMultiLine() throws {
        var framer = NDJSONFramer()
        let line1 = try sampleLine(seq: 1)
        let line2 = try sampleLine(seq: 2)

        let split = line1.count / 2
        let partA = Data(line1[..<split])
        var partB = Data(line1[split...])
        partB.append(contentsOf: Data("\n".utf8))
        partB.append(contentsOf: line2)

        #expect(framer.append(partA).isEmpty)
        let results = framer.append(partB)
        #expect(results.count == 2)
        guard case let .event(ev1) = results[0], case let .event(ev2) = results[1] else {
            Issue.record("Expected two decoded DaemonBusEvent results")
            return
        }
        #expect(ev1.eventSeq == 1)
        #expect(ev2.eventSeq == 2)
    }

    @Test("Recovers cleanly from malformed JSON frame")
    func malformedJsonRecovery() throws {
        var framer = NDJSONFramer()
        var payload = Data("{\"broken\":true}\n".utf8)
        payload.append(try sampleLine(seq: 99))

        let results = framer.append(payload)
        #expect(results.count == 2)
        if case .error = results[0] {
            // expected
        } else {
            Issue.record("Expected frame error for malformed JSON")
        }
        guard case let .event(recovered) = results[1] else {
            Issue.record("Expected subsequent frame to decode")
            return
        }
        #expect(recovered.eventSeq == 99)
    }

    @Test("Rejects frames exceeding 1 MiB ceiling and recovers on next newline")
    func oversizedFrameRejected() throws {
        var framer = NDJSONFramer()
        let bigChunk = Data(repeating: UInt8(ascii: "x"), count: NDJSONFramer.maxFrameBytes + 64)
        let errResults = framer.append(bigChunk)
        #expect(errResults.count == 1)
        if case let .error(msg) = errResults[0] {
            #expect(msg.contains("1 MiB"))
        } else {
            Issue.record("Expected 1 MiB error")
        }

        // Complete the oversized line, then send a valid line.
        var trailing = Data("\n".utf8)
        trailing.append(try sampleLine(seq: 7))
        let recovery = framer.append(trailing)
        #expect(recovery.count == 1)
        guard case let .event(ev) = recovery[0] else {
            Issue.record("Expected valid event after oversized newline termination")
            return
        }
        #expect(ev.eventSeq == 7)
    }
}
