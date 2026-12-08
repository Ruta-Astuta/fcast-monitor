import AppKit
import MonitorCore
import Observation
import SwiftUI

enum PopoverTab: String, CaseIterable, Identifiable {
    case now = "Now"
    case plan = "Plan"
    case health = "Health"
    case log = "Log"

    var id: String { rawValue }
}

/// `@Observable` UI state replacing `@State` so CLT-only builds compile cleanly without Xcode macros.
@Observable
@MainActor
final class PopoverUIState {
    var selectedTab: PopoverTab = .now
    var logFilter: String = ""
    var copiedNotice: String?
    var showDaemonInternals: Bool = false
    var showStopConfirmation: Bool = false
    var expandedTournaments: Set<String> = []
    var expandedEventIds: Set<String> = []
    @ObservationIgnored private var noticeClearTask: Task<Void, Never>?

    func showCopiedNotice(_ message: String = "Copied to clipboard.") {
        copiedNotice = message
        noticeClearTask?.cancel()
        noticeClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            self.copiedNotice = nil
        }
    }

    func tournamentBinding(_ slug: String) -> Binding<Bool> {
        Binding(
            get: { self.expandedTournaments.contains(slug) },
            set: { open in
                if open {
                    self.expandedTournaments.insert(slug)
                } else {
                    self.expandedTournaments.remove(slug)
                }
            }
        )
    }

    func eventBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { self.expandedEventIds.contains(id) },
            set: { open in
                if open {
                    self.expandedEventIds.insert(id)
                } else {
                    self.expandedEventIds.remove(id)
                }
            }
        )
    }
}

struct PopoverRootView: View {
    @Bindable var store: MonitorStore
    @Bindable var uiState: PopoverUIState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar

            if let mismatch = store.schemaMismatchWarning {
                warningBanner(title: "Monitor Out of Date", detail: mismatch, showRestart: false)
            }

            if case let .crashed(code, sig) = store.daemonState {
                let reason = sig.map { "Killed by signal \($0)" } ?? "Exited with code \(code ?? -1)"
                warningBanner(title: reason, detail: store.connectionBanner, showRestart: true)
            } else if case let .stalled(ageSec) = store.daemonState {
                warningBanner(
                    title: "Daemon Stalled (\(max(ageSec / 60, 1))m)",
                    detail: store.connectionBanner,
                    showRestart: true
                )
            }

            Picker("View", selection: $uiState.selectedTab) {
                ForEach(PopoverTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch uiState.selectedTab {
            case .now:
                NowTabView(store: store, uiState: uiState, openTui: openFcastTuiInTerminal)
            case .plan:
                PlanTabView(store: store)
            case .health:
                HealthTabView(store: store, uiState: uiState, copyAction: copyToClipboard)
            case .log:
                LogTabView(store: store, uiState: uiState, copyAction: copyToClipboard)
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
        .confirmationDialog(
            stopConfirmationTitle,
            isPresented: $uiState.showStopConfirmation
        ) {
            Button("Stop Daemon", role: .destructive) {
                Task { await store.stopDaemon() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(stopConfirmationDetail)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("fcast Monitor")
                        .font(.headline)
                    DocBubbleButton(.metronomeOverview, store: store)
                }
                HStack(spacing: 4) {
                    Text(store.healthState.statusLabel)
                        .font(.caption2)
                        .foregroundStyle(.primary)
                    if let hb = store.latestHeartbeat {
                        Text("· Ticked \(RelativeTimeFormatter.relativeAge(epochSec: hb.lastTickEpochSec))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            Spacer()

            Button {
                Task { await store.refreshCliTelemetry() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(store.isRefreshingCli)
            .accessibilityLabel("Refresh telemetry")
            .help("Refresh Budget & Doctor Telemetry (⌘R)")
            .keyboardShortcut("r", modifiers: .command)

            Button {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Open Settings")
            .help("Monitor Settings")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Quit fcast-monitor")
            .help("Quit fcast-monitor")
        }
    }

    private func warningBanner(title: String, detail: String, showRestart: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            if showRestart {
                Button("Restart") {
                    Task { await store.restartDaemon() }
                }
                .controlSize(.small)
                .disabled(store.isBusyControlAction)
            }
        }
        .padding(8)
        .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var footerControlsBar: some View {
        let isStoppedOrDisabled = store.daemonState == .stopped || store.daemonState == .disabled
        return VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 6) {
                DocBubbleButton(.launchdControl, store: store)

                if isStoppedOrDisabled {
                    Button("Start Daemon") {
                        Task { await store.startDaemon() }
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isBusyControlAction)
                } else {
                    Button("Restart") {
                        Task { await store.restartDaemon() }
                    }
                    .controlSize(.small)
                    .disabled(store.isBusyControlAction)
                }

                Menu("Daemon") {
                    Button("Start / Enable") {
                        Task { await store.startDaemon() }
                    }
                    Button("Restart (kickstart)") {
                        Task { await store.restartDaemon() }
                    }
                    Divider()
                    Button("Stop Daemon…", role: .destructive) {
                        uiState.showStopConfirmation = true
                    }
                    .disabled(isStoppedOrDisabled)
                }
                .controlSize(.small)
                .disabled(store.isBusyControlAction)

                Spacer()

                Button("Open TUI") {
                    openFcastTuiInTerminal()
                }
                .controlSize(.small)

                if store.isBusyControlAction || store.isRefreshingCli {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if let notice = uiState.copiedNotice {
                Text(notice)
                    .font(.caption2)
                    .foregroundStyle(.green)
            } else if let msg = store.lastControlMessage {
                HStack {
                    Text(msg)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        store.clearControlMessage()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss message")
                }
            }
        }
    }

    private var stopConfirmationTitle: String {
        "Stop fcast background daemon?"
    }

    private var stopConfirmationDetail: String {
        if let ts = store.tournamentStatus {
            let cutoff = Date().addingTimeInterval(6 * 3600)
            let urgent = ts.tournaments.filter { row in
                guard row.enabled, let d = MonitorStore.parseDate(row.nextDeadlineUtc) else { return false }
                return d <= cutoff && row.eligibleOpen > row.covered
            }
            if !urgent.isEmpty {
                let names = urgent.map(\.slug).joined(separator: ", ")
                return "Uncovered questions in \(names) close within 6 hours."
            }
        }
        return "Forecast scheduling and submissions will pause until started again."
    }

    private func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        uiState.showCopiedNotice("Copied to clipboard.")
    }

    /// Launches `fcast tui` by writing an executable `.command` file (no osascript / Apple Events needed).
    private func openFcastTuiInTerminal() {
        let shellQuote: (String) -> String = { s in
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        var cmd = "exec \(shellQuote(store.config.fcastBinaryPath)) tui --data-root \(shellQuote(store.config.dataRoot))"
        if let cfg = store.config.configPath, !cfg.isEmpty {
            cmd += " --config \(shellQuote(cfg))"
        }
        let script = "#!/bin/sh\n\(cmd)\n"
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("fcast-open-tui.command")
        do {
            try script.write(to: tmp, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tmp.path)
            NSWorkspace.shared.open(tmp)
        } catch {
            uiState.showCopiedNotice("Failed to launch Terminal: \(error.localizedDescription)")
        }
    }

    private var statusColor: Color {
        switch store.worstSeverity {
        case .red: return .red
        case .amber: return .orange
        case .green: return .green
        }
    }
}
