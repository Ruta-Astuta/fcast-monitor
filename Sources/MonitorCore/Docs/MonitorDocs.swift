/// Documentation topics attached to inline `?` doc bubbles throughout `MonitorApp`.
public enum DocTopic: String, CaseIterable, Sendable, Identifiable {
    case metronomeOverview
    case billingPacing
    case fourLanes
    case outboxConsumers
    case udsPushBus
    case watchdogLeases
    case launchdControl

    public var id: String { rawValue }
}

/// Structured operator-facing documentation shown inside inline popover bubbles.
public struct DocBubbleContent: Sendable, Equatable {
    public let topic: DocTopic
    public let title: String
    public let summary: String
    public let architectureNote: String
    public let operatorAction: String

    public init(
        topic: DocTopic,
        title: String,
        summary: String,
        architectureNote: String,
        operatorAction: String
    ) {
        self.topic = topic
        self.title = title
        self.summary = summary
        self.architectureNote = architectureNote
        self.operatorAction = operatorAction
    }
}

/// Authoritative Task 7 `Metronome` guide surfaced via inline `?` doc bubbles.
public enum MonitorDocs {
    public static func content(for topic: DocTopic) -> DocBubbleContent {
        switch topic {
        case .metronomeOverview:
            return DocBubbleContent(
                topic: .metronomeOverview,
                title: "Metronome Daemon (fcastd)",
                summary: "Singleton 4-lane Asupersync coordinator running 8 durable outbox consumers and closing the operational loop.",
                architectureNote: "Acquires daemon.lock before binding a 0600 Unix domain socket (daemon.sock) and handles SIGTERM/SIGINT cleanly for launchd.",
                operatorAction: "Watch the header pill: green means live UDS push events; Reconnecting automatically backs off 250ms to 5s."
            )
        case .billingPacing:
            return DocBubbleContent(
                topic: .billingPacing,
                title: "4-Tier Billing Pacing",
                summary: "Continuously maps cycle spend vs. daily cap into Full (<70%), Economy (70–90%), Minimal (90–100%), or Stop (>=100% / invalid).",
                architectureNote: "Fail-closed arithmetic guarantees invalid or zero caps immediately drop to Stop so runaway LLM API loops are impossible.",
                operatorAction: "If stuck in Minimal or Stop, inspect daily cap in fcast config or wait for the next UTC billing rollover."
            )
        case .fourLanes:
            return DocBubbleContent(
                topic: .fourLanes,
                title: "4-Lane Concurrency Caps",
                summary: "Separates traffic into ingest_fast (4), belief_stream (2), epistemic_heavy (2), and maintenance (1).",
                architectureNote: "Tracks the last 60 ticks in a fixed-capacity ring buffer (~15–25 MB flat footprint) and renders charts only while this popover is open.",
                operatorAction: "Sustained deferrals alongside empty heavy lanes indicate budget pacing throttled expensive workflows."
            )
        case .outboxConsumers:
            return DocBubbleContent(
                topic: .outboxConsumers,
                title: "8 Outbox Consumers",
                summary: "Tracks durable domain_events cursors across Harvester, Notary, Loom, Crucible, Search, Memory, Cockpit, and Archiver.",
                architectureNote: "cockpit_push ACKs only after UdsEventBus broadcasts a secret-scrubbed DaemonBusEvent frame.",
                operatorAction: "Look for any consumer cursor lagging behind peers to isolate a stalled downstream stage."
            )
        case .udsPushBus:
            return DocBubbleContent(
                topic: .udsPushBus,
                title: "Push NDJSON Unix Socket",
                summary: "Streams secret-scrubbed newline-delimited JSON frames over daemon.sock using kqueue/DispatchSource wakeups.",
                architectureNote: "Zero polling when idle: logs stay capped at 200 entries and frames above 1 MiB are rejected safely.",
                operatorAction: "Use this tail to inspect exact event_seq ordering and recent tick payloads in real time."
            )
        case .watchdogLeases:
            return DocBubbleContent(
                topic: .watchdogLeases,
                title: "Lease Watchdog & Epoch Fencing",
                summary: "Raises an alert at 45 min of lease inactivity and triggers kill-and-reclaim at 75 min before dead-lettering exhausted jobs.",
                architectureNote: "Fenced by lease_epoch + SIGTERM graceful shutdown draining active workers before exit.",
                operatorAction: "Rising watchdog alerts or dead-letter counts point to a hanging upstream connector or stalled worker."
            )
        case .launchdControl:
            return DocBubbleContent(
                topic: .launchdControl,
                title: "Native launchd Control",
                summary: "Runs /bin/launchctl directly (bootstrap, kickstart -k, bootout) without spawning /bin/sh.",
                architectureNote: "Falls back to launchctl print gui/<uid>/<label> only while the UDS socket is unreachable to report the last exit code.",
                operatorAction: "Use Start, Restart, or Stop here; configure custom paths or Launch at Login in Settings."
            )
        }
    }
}
