import Testing
@testable import MonitorCore

@Suite("MonitorDocs")
struct MonitorDocsTests {
    @Test("Every DocTopic provides non-empty title, summary, architectureNote, and operatorAction")
    func allTopicsPopulated() {
        for topic in DocTopic.allCases {
            let content = MonitorDocs.content(for: topic)
            #expect(content.topic == topic)
            #expect(!content.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!content.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!content.architectureNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!content.operatorAction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}
