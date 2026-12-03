/// Capped exponential backoff schedule (`250ms -> 5s`) for UDS reconnection attempts.
public struct ReconnectBackoff: Sendable, Equatable {
    public let initialDelayMs: UInt64
    public let maxDelayMs: UInt64
    private var currentDelayMs: UInt64

    public init(initialDelayMs: UInt64 = 250, maxDelayMs: UInt64 = 5_000) {
        let clampedInitial = max(1, initialDelayMs)
        self.initialDelayMs = clampedInitial
        self.maxDelayMs = max(clampedInitial, maxDelayMs)
        self.currentDelayMs = clampedInitial
    }

    public mutating func nextDelayMilliseconds() -> UInt64 {
        let delay = currentDelayMs
        let doubled = delay.saturatingMultiplied(by: 2)
        currentDelayMs = min(maxDelayMs, doubled)
        return delay
    }

    public mutating func nextDelayNanoseconds() -> UInt64 {
        nextDelayMilliseconds() * 1_000_000
    }

    public mutating func reset() {
        currentDelayMs = initialDelayMs
    }
}

private extension UInt64 {
    func saturatingMultiplied(by rhs: UInt64) -> UInt64 {
        let (value, overflow) = multipliedReportingOverflow(by: rhs)
        return overflow ? UInt64.max : value
    }
}
