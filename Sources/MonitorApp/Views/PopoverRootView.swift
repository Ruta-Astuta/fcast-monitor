import AppKit
import Charts
import MonitorCore
import SwiftUI

struct PopoverRootView: View {
    @Bindable var store: MonitorStore
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar

            if case let .crashed(code) = store.healthState {
                crashBanner(exitCode: code)
            }

            billingPacingCard
            lanesChartCard
            consumersGridCard
            recentLogsCard
            launchdControlsBar
        }
        .padding(12)
        // Fixed width eliminates dynamic resize flicker on telemetry ticks.
        .frame(width: 340)
        .onAppear {
            store.setPopoverVisible(true)
        }
        .onDisappear {
            store.setPopoverVisible(false)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: store.healthState.symbolName)
                .foregroundStyle(statusColor)
                .font(.title3)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("Metronome")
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
                // Prevent Settings window from opening behind the currently focused app.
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

    private var billingPacingCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Billing Pacing & Watchdog")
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

                    Spacer()
                }

                HStack(spacing: 12) {
                    metricPill(label: "Events", value: summary.totalConsumerEventsDispatched)
                    metricPill(label: "Alerts", value: summary.watchdogAlerts)
                    metricPill(label: "Reclaimed", value: summary.leasesReclaimed)
                    metricPill(label: "DLQ", value: summary.jobsDeadLettered)
                }
            } else {
                Text(store.connectionBanner)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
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
                    .padding(.vertical, 12)
            } else {
                Chart(store.chartSamples) { sample in
                    BarMark(
                        x: .value("Seq", sample.id),
                        y: .value("Ingest", sample.ingestFast)
                    )
                    .foregroundStyle(.blue)

                    LineMark(
                        x: .value("Seq", sample.id),
                        y: .value("Total", sample.totalEventsDispatched)
                    )
                    .foregroundStyle(.green)
                }
                .chartXAxis(.hidden)
                .frame(height: 68)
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

    private var recentLogsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Push NDJSON Stream")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DocBubbleButton(.udsPushBus, store: store)
                Spacer()
                Text("#\(store.totalFramesReceived)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if store.recentLogs.isEmpty {
                Text("No events received yet.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(store.recentLogs.suffix(8).reversed()) { entry in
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
                            }
                        }
                    }
                }
                .frame(maxHeight: 84)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var launchdControlsBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                DocBubbleButton(.launchdControl, store: store)

                Button("Start") {
                    Task { await store.startDaemon() }
                }
                .disabled(store.isBusyControlAction)

                Button("Restart") {
                    Task { await store.restartDaemon() }
                }
                .disabled(store.isBusyControlAction)

                Button("Stop") {
                    Task { await store.stopDaemon() }
                }
                .disabled(store.isBusyControlAction)

                Spacer()

                if store.isBusyControlAction {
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
