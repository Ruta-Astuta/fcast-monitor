import MonitorCore
import SwiftUI

/// Label on the left, value on the right; the one row style used by every popover card.
struct MetricRow: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .monospacedDigit()
        }
    }
}

extension TournamentHealthSeverity {
    /// Shared palette for the menu-bar dot, popover header and state chips.
    var color: Color {
        switch self {
        case .green: .green
        case .amber: .orange
        case .red: .red
        }
    }
}
