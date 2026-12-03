import Testing
@testable import MonitorCore

@Suite("RingBuffer")
struct RingBufferTests {
    @Test("Enforces fixed capacity 60 FIFO eviction for chart samples")
    func capacitySixty() {
        var ring = RingBuffer<Int>(capacity: MonitorConfig.defaultSampleCapacity)
        for i in 1...75 {
            ring.append(i)
        }
        #expect(ring.count == 60)
        #expect(ring.elements.first == 16)
        #expect(ring.elements.last == 75)
    }

    @Test("Enforces fixed capacity 200 FIFO eviction for log entries")
    func capacityTwoHundred() {
        var ring = RingBuffer<Int>(capacity: MonitorConfig.defaultLogCapacity)
        for i in 1...250 {
            ring.append(i)
        }
        #expect(ring.count == 200)
        #expect(ring.elements.first == 51)
        #expect(ring.elements.last == 250)
    }
}
