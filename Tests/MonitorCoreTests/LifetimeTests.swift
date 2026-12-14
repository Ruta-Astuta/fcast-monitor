import Foundation
import Testing
@testable import MonitorCore

@Suite("Schedule-aware windows")
struct LifetimeTests {
    @Test func snapshotAndBackwardCompatibility() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/question_lifetime.json")
        let data = try Data(contentsOf: file)
        let snapshot = try JSONDecoder().decode(TournamentStatusSnapshot.self, from: data)
        let queue = try #require(snapshot.lifetime)
        let row = try #require(queue.active.first)
        #expect(row.countdown(to: row.scoringMs, at: queue.asOfMs) == "18d 3h")
        #expect(row.countdown(to: row.resolveMs, at: queue.asOfMs) == "49d 3h")
        #expect(row.countdown(to: nil, at: queue.asOfMs) == "unknown")
        #expect(queue.awaiting.first?.overdue == true)
        #expect(queue.awaiting.first?.remainingPercent == nil)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "lifetime")
        let original = try JSONDecoder().decode(TournamentStatusSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(original.lifetime == nil)
    }

    @Test func thresholdMessagesAreClosedVocabulary() {
        for t in ["25","10","2","24h","overdue"] {
            #expect(LifetimeAlert(threshold: t, version: "a").message != nil)
        }
        #expect(LifetimeAlert(threshold: "other", version: "a").message == nil)
    }
}
