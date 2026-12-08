import Charts
import MonitorCore
import SwiftUI

struct PlanTabView: View {
    @Bindable var store: MonitorStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                moneyCard
                maintenanceCard
                activeKnobsCard
            }
        }
        .frame(maxHeight: 340)
    }

    private var moneyCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Today's Money & Cache")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DocBubbleButton(.spendSummary, store: store)
                Spacer()
                if let updated = store.lastSpendUpdatedAt {
                    Text(RelativeTimeFormatter.relativeAge(updated))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if let bt = store.budgetTelemetry {
                HStack {
                    Text("Live Budget")
                        .font(.caption2.weight(.medium))
                    Spacer()
                    Text(String(format: "$%.3f / $%.2f · cache %.0f%%", bt.liveSpentUsd, bt.liveCapUsd, bt.liveCacheHitPct))
                        .font(.caption2)
                        .monospacedDigit()
                }
                ProgressView(value: bt.liveUtilization)
                    .tint(bt.liveUtilization > 0.85 ? .red : .blue)

                HStack {
                    Text("Shadow Budget")
                        .font(.caption2.weight(.medium))
                    Spacer()
                    Text(String(format: "$%.3f / $%.2f", bt.shadowSpentUsd, bt.shadowCapUsd))
                        .font(.caption2)
                        .monospacedDigit()
                }
                ProgressView(value: bt.shadowUtilization)
                    .tint(.purple)

                if let rows = store.tournamentStatus?.tournaments.filter(\.enabled), !rows.isEmpty {
                    Divider()
                    ForEach(rows) { r in
                        HStack {
                            Text(r.slug)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "spent $%.2f · reserve $%.2f", r.spendTodayUsd, r.reserveUsd))
                                .font(.caption2)
                                .monospacedDigit()
                        }
                    }
                }
            } else {
                Text(store.cliStatusNote ?? "Waiting for read-only budget snapshot…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var maintenanceCard: some View {
        let mk = store.maintenanceSnapshot
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("MAPE-K Daily Maintenance")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DocBubbleButton(.mapeKPlan, store: store)
                Spacer()
                if mk.yesterdayExpectationsTotal > 0 {
                    Text("\(mk.yesterdayExpectationsMet)/\(mk.yesterdayExpectationsTotal) met")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if let j = mk.latestJournal {
                HStack {
                    Text(j.actionKind)
                        .font(.caption2.weight(.semibold))
                    Spacer()
                    Text(j.gradeStatus.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(j.gradeStatus == "confirmed" ? .green : .secondary)
                }
                Text(j.expectedEffect)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text("Logged \(RelativeTimeFormatter.relativeAge(j.createdUtc))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                Text("No maintenance journal entries recorded yet.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var activeKnobsCard: some View {
        let knobs = store.maintenanceSnapshot.activeKnobs
        return VStack(alignment: .leading, spacing: 6) {
            Text("Reversible Knobs (\(knobs.count))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()

            if knobs.isEmpty {
                Text("No temporary knob overrides active.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(knobs) { knob in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(knob.knobId)
                                .font(.caption2.weight(.semibold))
                            Spacer()
                            Text("\(knob.previousValueJson) -> \(knob.currentValueJson)")
                                .font(.caption2)
                                .monospacedDigit()
                        }
                        if let undoMs = knob.undoAfterMs {
                            Text("Reverts \(RelativeTimeFormatter.countdownOrDate(epochSec: undoMs / 1000))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct HealthTabView: View {
    @Bindable var store: MonitorStore
    @Bindable var uiState: PopoverUIState
    let copyAction: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                doctorCard
                daemonDetailsCard
                internalsDisclosureCard
            }
        }
        .frame(maxHeight: 340)
    }

    private var doctorCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("fcast Doctor & Corpus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DocBubbleButton(.doctorHealth, store: store)
                Spacer()
                if let dr = store.doctorReport {
                    Text(dr.healthy ? "HEALTHY" : "CHECK")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(dr.healthy ? .green : .orange)
                }
            }

            if let dr = store.doctorReport {
                let orderedChecks = dr.checks.sorted { a, b in
                    checkRank(a.status) < checkRank(b.status)
                }
                ForEach(orderedChecks.prefix(6), id: \.name) { check in
                    if check.status != "pass" {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack {
                                Text("\(check.name): \(check.status.uppercased())")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(check.status == "fail" ? .red : .orange)
                                Spacer()
                            }
                            Text(check.remediation ?? check.message)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
                row("Preflight", dr.preflightStatus?.uppercased() ?? (dr.healthy ? "PASS" : "CHECK"))
                row("FrankenSQLite", dr.storeInitialized ? "Initialized" : "Not initialized")
                row("Model", "\(dr.defaultModel) (\(dr.reasoningEffort))")
                row("API Credentials", dr.apiKeyReady ? "Configured" : "Missing")
                row("Corpus", "\(dr.questionCount) questions · \(dr.revisionCount) revisions")
                row("Data Root", dr.dataRoot.isEmpty ? store.config.dataRoot : dr.dataRoot)
            } else {
                Text(store.cliStatusNote ?? "Click Run Doctor to inspect workspace.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                Button("Run Doctor") {
                    Task { await store.runQuickAction(.runDoctor) }
                }
                .controlSize(.small)
                .disabled(store.isBusyControlAction)

                Button("Open Data Folder") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: store.config.dataRoot))
                }
                .controlSize(.small)

                Spacer()

                Button("Copy Diagnostics") {
                    copyAction(store.buildDiagnosticReport())
                }
                .controlSize(.small)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var daemonDetailsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Daemon & Host Health")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if let hb = store.latestHeartbeat {
                row("Last Tick", "\(RelativeTimeFormatter.relativeAge(epochSec: hb.lastTickEpochSec)) (#\(hb.tickCount))")
                row("Consecutive Errors", "\(hb.consecutiveErrors)")
                if let err = hb.lastError, !err.isEmpty {
                    Text("Last Error: \(err)")
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
                row("Safe Mode", hb.safeMode ? "ACTIVE" : "Off")
                row("Disk Pressure", hb.diskTier.badgeLabel)
                let powerLabel = [
                    hb.onAcPower.map { $0 ? "AC" : "Battery" },
                    hb.lowPowerMode == true ? "Low Power" : nil,
                ].compactMap { $0 }.joined(separator: " · ")
                if !powerLabel.isEmpty {
                    row("Power", powerLabel)
                }
                row("Latest Backup", RelativeTimeFormatter.relativeAge(epochSec: hb.lastBackupEpochSec))
                row("Restore Drill", RelativeTimeFormatter.relativeAge(hb.lastBackupDrillUtc))
            } else {
                Text("No heartbeat.json observed yet.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var internalsDisclosureCard: some View {
        let cursors = store.consumerCursors
        let maxSeq = max(cursors.values.max() ?? 0, store.latestEvent?.eventSeq ?? 0)
        return DisclosureGroup(isExpanded: $uiState.showDaemonInternals) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("4-Lane Activity (Last \(store.chartSamples.count) Ticks)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    DocBubbleButton(.fourLanes, store: store)
                }
                if store.chartSamples.isEmpty {
                    Text("Waiting for push events on daemon.sock…")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Chart(store.chartSamples) { s in
                        BarMark(x: .value("Seq", s.id), y: .value("Ingest", s.ingestFast))
                            .foregroundStyle(.blue)
                        BarMark(x: .value("Seq", s.id), y: .value("Belief", s.beliefStream))
                            .foregroundStyle(.teal)
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 52)
                }

                Divider()
                HStack {
                    Text("8 Outbox Consumers (Lag vs #\(maxSeq))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    DocBubbleButton(.outboxConsumers, store: store)
                    Spacer()
                    Text("DLQ \(store.deadEventsQuarantined)")
                        .font(.caption2)
                        .foregroundStyle(store.deadEventsQuarantined > 0 ? .red : .secondary)
                        .monospacedDigit()
                }
                ForEach(OutboxConsumerID.allCases, id: \.rawValue) { c in
                    let cur = cursors[c.rawValue] ?? 0
                    let lag = max(0, maxSeq - cur)
                    row(c.shortLabel, "#\(cur) (lag \(lag))")
                }
            }
            .padding(.top, 4)
        } label: {
            Text("Daemon Internals")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func checkRank(_ status: String) -> Int {
        switch status {
        case "fail": return 0
        case "warn": return 1
        default: return 2
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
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

struct LogTabView: View {
    @Bindable var store: MonitorStore
    @Bindable var uiState: PopoverUIState
    let copyAction: (String) -> Void

    var body: some View {
        let query = uiState.logFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = store.recentLogs.reversed().filter { entry in
            query.isEmpty
                || entry.summary.lowercased().contains(query)
                || entry.eventKind.lowercased().contains(query)
                || entry.questionId.lowercased().contains(query)
        }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("Filter events…", text: $uiState.logFilter)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                DocBubbleButton(.udsPushBus, store: store)
                Button("Clear") {
                    store.clearLogs()
                }
                .controlSize(.small)
                .disabled(store.recentLogs.isEmpty)
            }

            if filtered.isEmpty {
                Text(store.recentLogs.isEmpty ? "No events received yet." : "No events match filter.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(8)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(filtered.prefix(50)) { entry in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Text(RelativeTimeFormatter.shortTime(entry.asOfUtc))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                    Text(entry.eventKind)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(kindColor(entry.eventKind).opacity(0.15), in: Capsule())
                                    Spacer()
                                    Button("Copy") {
                                        copyAction("#\(entry.eventSeq) [\(entry.eventKind)] \(entry.summary)")
                                    }
                                    .controlSize(.mini)
                                }
                                DisclosureGroup(isExpanded: uiState.eventBinding(entry.id)) {
                                    Text(entry.payloadJson.isEmpty ? entry.summary : entry.payloadJson)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                } label: {
                                    Text("\(entry.questionId) · \(entry.summary)")
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                            }
                            .padding(6)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
                .frame(height: 290)
            }
        }
    }

    private func kindColor(_ kind: String) -> Color {
        if kind.contains("Missed") || kind.contains("Failed") || kind.contains("Stall") { return .red }
        if kind.contains("Risk") || kind.contains("Fallback") || kind.contains("Human") { return .orange }
        return .blue
    }
}

@MainActor
enum RelativeTimeFormatter {
    static func relativeAge(_ isoUtc: String?) -> String {
        guard let date = MonitorStore.parseDate(isoUtc) else { return "not recorded" }
        return relativeAge(date)
    }

    static func relativeAge(epochSec: Int64?) -> String {
        guard let epochSec else { return "none" }
        return relativeAge(Date(timeIntervalSince1970: TimeInterval(epochSec)))
    }

    static func relativeAge(_ date: Date) -> String {
        let secs = max(0, Int(Date().timeIntervalSince(date)))
        if secs < 60 { return "\(secs)s ago" }
        if secs < 3600 { return "\(secs / 60)m ago" }
        if secs < 86400 { return "\(secs / 3600)h ago" }
        return "\(secs / 86400)d ago"
    }

    static func countdownOrDate(_ isoUtc: String?) -> String {
        guard let date = MonitorStore.parseDate(isoUtc) else { return "none" }
        let secs = Int(date.timeIntervalSinceNow)
        if secs <= 0 { return relativeAge(date) }
        if secs < 3600 { return "in \(max(secs / 60, 1))m" }
        return "in \(secs / 3600)h \((secs % 3600) / 60)m"
    }

    static func countdownOrDate(epochSec: Int64) -> String {
        countdownOrDate(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(epochSec))))
    }

    static func shortTime(_ isoUtc: String) -> String {
        if let tIdx = isoUtc.firstIndex(of: "T") {
            let afterT = isoUtc[isoUtc.index(after: tIdx)...]
            return String(afterT.prefix(5))
        }
        return isoUtc
    }
}
