import MonitorCore
import SwiftUI

struct LifetimeCard: View {
    let store: MonitorStore
    let queue: LifetimeQueue

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Question windows").font(.subheadline.weight(.semibold))
                DocBubbleButton(.questionLifetime, store: store)
                Spacer()
                Text("\(queue.activeCount) active").font(.caption)
            }
            ForEach(queue.active) { row in
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.questionId).font(.caption.weight(.medium)).lineLimit(1)
                    timeLine("Scoring", row, row.scoringMs, row.remainingPercent, .teal)
                    timeLine("Resolution", row, row.resolveMs, row.resolutionRemainingPercent, .indigo)
                    if let close = row.closeMs, close != row.scoringMs {
                        Text("Closes in \(row.countdown(to: close, at: queue.asOfMs))").font(.caption2)
                    }
                    if let end = row.eventCutoffMs {
                        Text("Event deadline · \(row.countdown(to: end, at: queue.asOfMs))").font(.caption2)
                    }
                }
            }
            Divider()
            Text("Awaiting resolution · \(queue.awaitingCount)  /  \(queue.overdueCount) overdue")
                .font(.caption.weight(.medium))
            ForEach(queue.awaiting) { row in
                HStack {
                    Text(row.questionId).lineLimit(1)
                    Spacer()
                    Text(row.overdue ? "Overdue" : row.countdown(to: row.resolveMs, at: queue.asOfMs))
                        .foregroundStyle(row.overdue ? Color.orange : Color.secondary)
                }.font(.caption)
            }
            if queue.unknownCount > 0 { Text("Missing deadline · \(queue.unknownCount)").font(.caption) }
            if queue.activeCount > queue.active.count || queue.awaitingCount > queue.awaiting.count {
                Text("Earliest deadlines shown. See fcast monitor queue for all.").font(.caption2)
            }
            Text("As of \(Date(timeIntervalSince1970: Double(queue.asOfMs) / 1000).formatted(date: .abbreviated, time: .shortened))")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .monospacedDigit().padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
    }

    private func timeLine(_ label: String, _ row: QuestionClock, _ end: Int64?, _ percent: Double?, _ color: Color) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(label)
                Spacer()
                Text(row.countdown(to: end, at: queue.asOfMs))
                Text(percent.map { String(format: "%.1f%% left", $0) } ?? "—")
                    .foregroundStyle(color)
            }.font(.caption2)
            if let percent { ProgressView(value: min(100, max(0, percent)), total: 100).tint(color) }
        }
    }
}
