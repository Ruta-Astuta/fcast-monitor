import MonitorCore
import SwiftUI

/// Compact inline `?` documentation bubble button powered by `MonitorDocs`.
/// Uses `MonitorStore.activeDocTopic` rather than `@State` so CLT-only builds compile cleanly.
struct DocBubbleButton: View {
    let topic: DocTopic
    @Bindable var store: MonitorStore

    init(_ topic: DocTopic, store: MonitorStore) {
        self.topic = topic
        self.store = store
    }

    private var isPresentedBinding: Binding<Bool> {
        Binding(
            get: { store.activeDocTopic == topic },
            set: { presented in
                if presented {
                    store.activeDocTopic = topic
                } else if store.activeDocTopic == topic {
                    store.activeDocTopic = nil
                }
            }
        )
    }

    var body: some View {
        let doc = MonitorDocs.content(for: topic)
        Button {
            store.activeDocTopic = (store.activeDocTopic == topic) ? nil : topic
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Help: \(doc.title)")
        .help(doc.title)
        .popover(isPresented: isPresentedBinding, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 8) {
                Label(doc.title, systemImage: "book.closed.fill")
                    .font(.headline)

                Text(doc.summary)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("Operator Tip")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(doc.operatorAction)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Architecture")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(doc.architectureNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(width: 280)
        }
    }
}
