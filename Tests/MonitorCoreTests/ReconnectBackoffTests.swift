import Testing
@testable import MonitorCore

@Suite("ReconnectBackoff")
struct ReconnectBackoffTests {
    @Test("Doubles from 250ms up to 5000ms cap and resets cleanly")
    func exponentialCapAndReset() {
        var backoff = ReconnectBackoff(initialDelayMs: 250, maxDelayMs: 5_000)
        #expect(backoff.nextDelayMilliseconds() == 250)
        #expect(backoff.nextDelayMilliseconds() == 500)
        #expect(backoff.nextDelayMilliseconds() == 1_000)
        #expect(backoff.nextDelayMilliseconds() == 2_000)
        #expect(backoff.nextDelayMilliseconds() == 4_000)
        #expect(backoff.nextDelayMilliseconds() == 5_000)
        #expect(backoff.nextDelayMilliseconds() == 5_000)

        backoff.reset()
        #expect(backoff.nextDelayNanoseconds() == 250_000_000)
    }
}
