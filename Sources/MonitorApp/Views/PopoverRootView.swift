import AppKit
import Charts
import MonitorCore
import Observation
import SwiftUI

enum PopoverTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case stream = "Stream"
    case health = "Health"

    var id: String { rawValue }
}

/// `@Observable` UI state replacing `@State` so CLT-only builds without `SwiftUIMacros` compile cleanly.
@Observable
@MainActor
final class PopoverUIState {
    var selectedTab: PopoverTab = .overview
    var logFilter: String = ""
    var copiedNotice: String?
}

struct PopoverRootView: View {
    @Bindable var store: MonitorStore
    @Bindable var uiState: PopoverUIState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar

            if case let .crashed(code) = store.healthState {
                crashBanner(exitCode: code)
            }

            Picker("View", selection: $uiState.selectedTab) {
                ForEach(PopoverTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch uiState.selectedTab {
            case .overview:
                overviewTab
            case .stream:
                streamTab
            case .health:
                healthTab
            }

            footerControlsBar
        }
        .padding(12)
        // Fixed width eliminates dynamic resize flicker on telemetry ticks.
        .frame(width: 380)
        .onAppear {
            store.setPopoverVisible(true)
            Task { await store.refreshCliTelemetry() }
        }
        .onDisappear {
            store.setPopoverVisible(false)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: store.healthState.symbolName)
                .foregroundStyle(statusColor)
                .font(.title3)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("fcast Monitor")
                        .font(.headline)
                    DocBubbleButton(.metronomeOverview, store: store)
                }
                Text(store.healthState.statusLabel)
                    .font(.caption2)
                    .foregroundStyle(statusColor)
                    .monospacedDigit()
            }

            Spacer()

            Button {
                Task { await store.refreshCliTelemetry() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(store.isRefreshingCli)
            .help("Refresh Budget & Doctor Telemetry (⌘R)")
            .keyboardShortcut("r", modifiers: .command)

            Button {
                openFcastTuiInTerminal()
            } label: {
                Image(systemName: "terminal")
            }
            .buttonStyle(.borderless)
            .help("Open fcast TUI in Terminal")

            Button {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Monitor Settings")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Quit fcast-monitor")
        }
    }

    // MARK: - Overview Tab

    private var overviewTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            budgetAndShadowCard
            billingPacingCard
            lanesChartCard
            quickActionsRow
        }
    }

    private var budgetAndShadowCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Daily Spend & Prompt Cache")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let bt = store.budgetTelemetry {
                    Text(bt.utcDay)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if let bt = store.budgetTelemetry {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Live")
                            .font(.caption2.weight(.medium))
                        Spacer()
                        Text(String(format: "$%.3f / $%.2f · cache %.0f%%", bt.liveSpentUsd, bt.liveCapUsd, bt.liveCacheHitPct))
                            .font(.caption2)
                            .monospacedDigit()
                    }
                    ProgressView(value: bt.liveUtilization)
                        .tint(bt.liveUtilization > 0.85 ? .red : .blue)

                    HStack {
                        Text("Shadow (\(bt.shadowRevisionsToday) rev)")
                            .font(.caption2.weight(.medium))
                        Spacer()
                        Text(String(format: "$%.3f / $%.2f · cache %.0f%%", bt.shadowSpentUsd, bt.shadowCapUsd, bt.shadowCacheHitPct))
                            .font(.caption2)
                            .monospacedDigit()
                    }
                    ProgressView(value: bt.shadowUtilization)
                        .tint(.purple)
                }
            } else {
                Text(store.cliStatusNote ?? "Loading budget telemetry from fcast CLI…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var billingPacingCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Daemon Pacing & Watchdog")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DocBubbleButton(.billingPacing, store: store)
                Spacer()
                DocBubbleButton(.watchdogLeases, store: store)
            }

            if let summary = store.latestSummary {
                HStack {
                    Text(summary.pacingTier.badgeLabel)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(statusColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(statusColor)

                    Text(summary.activeWorkflowName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if summary.shadowBatchEnqueued {
                        Text("SHADOW")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.purple.opacity(0.16), in: Capsule())
                            .foregroundStyle(.purple)
                    }

                    Spacer()
                }

                HStack(spacing: 14) {
                    metricPill(label: "Events", value: summary.totalConsumerEventsDispatched)
                    metricPill(label: "Alerts", value: summary.watchdogAlerts)
                    metricPill(label: "Reclaimed", value: summary.leasesReclaimed)
                    metricPill(label: "DLQ", value: summary.jobsDeadLettered)
                    metricPill(label: "Deferred", value: summary.jobsDeferredByBudget)
                }
            } else {
                Text(store.connectionBanner)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var lanesChartCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("4-Lane Throughput (Last 60 Ticks)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DocBubbleButton(.fourLanes, store: store)
                Spacer()
                Text("\(store.chartSamples.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if store.chartSamples.isEmpty {
                Text("Waiting for push events on daemon.sock…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 10)
            } else {
                Chart(store.chartSamples) { sample in
                    BarMark(
                        x: .value("Seq", sample.id),
                        y: .value("Ingest", sample.ingestFast)
                    )
                    .foregroundStyle(.blue)

                    BarMark(
                        x: .value("Seq", sample.id),
                        y: .value("Belief", sample.beliefStream)
                    )
                    .foregroundStyle(.teal)

                    LineMark(
                        x: .value("Seq", sample.id),
                        y: .value("Total", sample.totalEventsDispatched)
                    )
                    .foregroundStyle(.green)
                }
                .chartXAxis(.hidden)
                .frame(height: 64)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var quickActionsRow: some View {
        HStack(spacing: 6) {
            Button("Sync Bench") {
                Task { await store.runQuickAction(.syncForecastBench) }
            }
            .controlSize(.small)
            .disabled(store.isBusyControlAction)

            Button("Shadow Dry-Run") {
                Task { await store.runQuickAction(.runShadowDryRun) }
            }
            .controlSize(.small)
            .disabled(store.isBusyControlAction)

            Spacer()

            Button("Open TUI") {
                openFcastTuiInTerminal()
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - Stream Tab

    private var streamTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("Filter events…", text: $uiState.logFilter)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)

                Button("Clear") {
                    store.clearLogs()
                }
                .controlSize(.small)
                .disabled(store.recentLogs.isEmpty)
            }

            recentLogsCard
            consumersGridCard
        }
    }

    private var recentLogsCard: some View {
        let query = uiState.logFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = store.recentLogs.reversed().filter { entry in
            query.isEmpty
                || entry.summary.lowercased().contains(query)
                || entry.eventKind.lowercased().contains(query)
                || entry.questionId.lowercased().contains(query)
        }

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Push NDJSON Stream")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DocBubbleButton(.udsPushBus, store: store)
                Spacer()
                Text("#\(store.totalFramesReceived) frames")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if filtered.isEmpty {
                Text(store.recentLogs.isEmpty ? "No events received yet." : "No events match filter.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(filtered.prefix(40)) { entry in
                            Button {
                                copyToClipboard("#\(entry.id) [\(entry.eventKind)] \(entry.summary)")
                            } label: {
                                HStack(spacing: 4) {
                                    Text("#\(entry.id)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                    Text(entry.summary)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .monospacedDigit()
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                            .help("Click to copy log entry")
                        }
                    }
                }
                .frame(height: 136)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var consumersGridCard: some View {
        let counts = store.latestSummary?.eventsDispatchedByConsumer ?? [:]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("8 Outbox Consumers")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DocBubbleButton(.outboxConsumers, store: store)
                Spacer()
                if let asOf = store.latestSummary?.asOfUtc {
                    Text(asOf)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                alignment: .leading,
                spacing: 4
            ) {
                ForEach(OutboxConsumerID.allCases, id: \.rawValue) { consumer in
                    HStack {
                        Text(consumer.shortLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(counts[consumer.rawValue] ?? 0)")
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Health Tab

    private var healthTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("fcast Doctor & Corpus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let dr = store.doctorReport {
                        Text(dr.healthy ? "HEALTHY" : "CHECK")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(dr.healthy ? .green : .orange)
                    }
                }

                if let dr = store.doctorReport {
                    healthRow("FrankenSQLite", dr.storeInitialized ? "Initialized" : "Not initialized")
                    healthRow("Model", "\(dr.defaultModel) (\(dr.reasoningEffort))")
                    healthRow("API Credentials", dr.apiKeyReady ? "Configured" : "Missing")
                    healthRow("Corpus", "\(dr.questionCount) questions · \(dr.revisionCount) revisions")
                    healthRow("Data Root", dr.dataRoot.isEmpty ? store.config.dataRoot : dr.dataRoot)
                } else {
                    Text(store.cliStatusNote ?? "Click Run Doctor to inspect your fcast workspace.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 6) {
                Button("Run Doctor") {
                    Task { await store.runQuickAction(.runDoctor) }
                }
                .controlSize(.small)
                .disabled(store.isBusyControlAction)

                Button("Open Data Folder") {
                    let url = URL(fileURLWithPath: store.config.dataRoot)
                    NSWorkspace.shared.open(url)
                }
                .controlSize(.small)

                Spacer()

                Button("Copy Diagnostics") {
                    copyToClipboard(store.buildDiagnosticReport())
                }
                .controlSize(.small)
            }

            if let note = uiState.copiedNotice {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.green)
            }
        }
    }

    private func healthRow(_ label: String, _ value: String) -> some View {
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

    // MARK: - Footer launchd Controls

    private var footerControlsBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 6) {
                DocBubbleButton(.launchdControl, store: store)

                Button("Start") {
                    Task { await store.startDaemon() }
                }
                .controlSize(.small)
                .disabled(store.isBusyControlAction)

                Button("Restart") {
                    Task { await store.restartDaemon() }
                }
                .controlSize(.small)
                .disabled(store.isBusyControlAction)

                Button("Stop") {
                    Task { await store.stopDaemon() }
                }
                .controlSize(.small)
                .disabled(store.isBusyControlAction)

                Spacer()

                if store.isBusyControlAction || store.isRefreshingCli {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if let msg = store.lastControlMessage {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private func crashBanner(exitCode: Int32) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("launchd fallback: exit code \(exitCode)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                Text(store.connectionBanner)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
        }
        .padding(8)
        .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private func metricPill(label: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("\(value)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
    }

    private func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        uiState.copiedNotice = "Copied to clipboard."
    }

    private func openFcastTuiInTerminal() {
        let shellQuote: (String) -> String = { s in
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        let appleScriptEscape: (String) -> String = { s in
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
        }
        let cmd = "\(shellQuote(store.config.fcastBinaryPath)) tui --data-root \(shellQuote(store.config.dataRoot))"
        let script = "tell application \"Terminal\" to do script \"\(appleScriptEscape(cmd))\"\ntell application \"Terminal\" to activate"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
    }

    private var statusColor: Color {
        switch store.healthState {
        case .healthy:
            return .green
        case .economy:
            return .yellow
        case .minimal, .reconnecting:
            return .orange
        case .budgetStop, .crashed:
            return .red
        case .stopped:
            return .secondary
        }
    }
}
