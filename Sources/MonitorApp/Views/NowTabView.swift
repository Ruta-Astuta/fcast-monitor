import MonitorCore
import SwiftUI

struct NowTabView: View {
    @Bindable var store: MonitorStore
    @Bindable var uiState: PopoverUIState
    let openTui: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                threeStateStrip
                if store.isNeedsYouActive {
                    needsYouSection
                }
                if let queue = store.tournamentStatus?.lifetime {
                    LifetimeCard(store: store, queue: queue)
                }
                tournamentsCard
            }
        }
        .frame(maxHeight: 340)
    }

    private var threeStateStrip: some View {
        HStack(spacing: 6) {
            stateChip(
                title: "Daemon",
                value: store.daemonState.shortLabel,
                severity: store.daemonState.severity
            )
            stateChip(
                title: "Tournaments",
                value: store.tournamentState.shortLabel,
                severity: store.tournamentState.severity
            )
            stateChip(
                title: "Budget",
                value: store.budgetState.shortLabel,
                severity: store.budgetState.severity
            )
        }
    }

    private func stateChip(title: String, value: String, severity: TournamentHealthSeverity) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle()
                    .fill(color(for: severity))
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private var needsYouSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Needs You", systemImage: "bell.badge.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Button("Open TUI") { openTui() }
                    .controlSize(.mini)
            }

            if store.maintenanceSnapshot.fallbackStreak >= 2 {
                Text("Daily maintenance fell back \(store.maintenanceSnapshot.fallbackStreak) times in a row.")
                    .font(.caption2)
            }
            if store.maintenanceSnapshot.pendingHumanReviews > 0 {
                Text("\(store.maintenanceSnapshot.pendingHumanReviews) pending MAPE-K human review request(s).")
                    .font(.caption2)
            }
            ForEach(Array(store.maintenanceSnapshot.recentNotes.prefix(3).enumerated()), id: \.offset) { _, note in
                Text("• \(note)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if let proposed = store.tournamentStatus?.tournaments.filter({ !$0.enabled && $0.status == "proposed" }),
               !proposed.isEmpty
            {
                ForEach(proposed) { row in
                    Text("• New tournament discovered: \(row.slug) ($\(Int(row.prizePoolUsd)) prize pool) — enable via CLI/TUI")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var tournamentsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Tournaments")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let ts = store.tournamentStatus {
                    Text("\(ts.totalCovered)/\(ts.totalOpen) covered")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                }
            }

            if let ts = store.tournamentStatus {
                let enabled = ts.tournaments.filter(\.enabled)
                if enabled.isEmpty {
                    Text("No enabled tournaments yet.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(enabled) { row in
                        DisclosureGroup(isExpanded: uiState.tournamentBinding(row.slug)) {
                            VStack(alignment: .leading, spacing: 3) {
                                detailRow("Eligible / Covered", "\(row.eligibleOpen) / \(row.covered)")
                                detailRow("At Risk / Missed", "\(row.atRisk) / \(row.missed)")
                                detailRow("Spend / Reserve", String(format: "$%.2f / $%.2f", row.spendTodayUsd, row.reserveUsd))
                                detailRow("Next Deadline", RelativeTimeFormatter.countdownOrDate(row.nextDeadlineUtc))
                                detailRow("Last Sync", "\(RelativeTimeFormatter.relativeAge(row.lastSyncUtc)) (\(row.lastSyncOutcome ?? "n/a"))")
                            }
                            .padding(.top, 2)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(rowColor(row))
                                    .frame(width: 6, height: 6)
                                Text(row.slug)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                if row.missed > 0 {
                                    Text("\(row.missed) missed")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.red)
                                } else if row.atRisk > 0 {
                                    Text("\(row.atRisk) risk")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.orange)
                                }
                                Text("\(row.covered)/\(row.eligibleOpen)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            } else {
                Text(store.cliStatusNote ?? "Waiting for tournament status snapshot…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption2)
                .monospacedDigit()
        }
    }

    private func rowColor(_ row: TournamentRowStatus) -> Color {
        if row.missed > 0 || row.consecutiveFailures >= 3 { return .red }
        if row.atRisk > 0 || row.consecutiveFailures >= 1 { return .orange }
        return .green
    }

    private func color(for severity: TournamentHealthSeverity) -> Color {
        switch severity {
        case .green: return .green
        case .amber: return .orange
        case .red: return .red
        }
    }
}
