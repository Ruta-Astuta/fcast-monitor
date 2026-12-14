/// Documentation topics attached to inline `?` doc bubbles throughout `MonitorApp`.
public enum DocTopic: String, CaseIterable, Sendable, Identifiable {
    case questionLifetime
    case metronomeOverview
    case billingPacing
    case spendSummary
    case doctorHealth
    case mapeKPlan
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
    public let operatorAction: String
    public let architectureNote: String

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

/// Operator-first documentation surfaced via inline `?` doc bubbles (Doc 9 UI review).
public enum MonitorDocs {
    public static func content(for topic: DocTopic) -> DocBubbleContent {
        switch topic {
        case .questionLifetime:
            return DocBubbleContent(
                topic: topic, title: "Question lifetime",
                summary: "Bars show time left from venue opening to scoring and scheduled resolution. A dash means the opening or deadline is unknown.",
                architectureNote: "The earlier of close and spot scoring ends the scoring window. The daemon applies a separate safety margin. Resolution dates are estimates.",
                operatorAction: "Refresh evidence before scoring ends. Afterward wait for a visible outcome. Overdue questions still have no confirmed result."
            )
        case .metronomeOverview:
            return DocBubbleContent(
                topic: .metronomeOverview,
                title: "Daemon, Tournament & Budget State",
                summary: "Separates process health, tournament deadline coverage, and daily budget pacing into three independent indicators starting at Unknown until live telemetry arrives.",
                architectureNote: "Subscribes to 0600 daemon.sock for instant monitor.snapshot + monitor.heartbeat pushes and falls back to read-only CLI snapshots when offline.",
                operatorAction: "If Daemon is red, click Restart or inspect the last error on Health. If Tournaments is amber/red, expand the tournament row to see questions at risk."
            )
        case .billingPacing:
            return DocBubbleContent(
                topic: .billingPacing,
                title: "4-Tier Billing Pacing",
                summary: "Maps today's spend against the daily cap into Normal (<70%), Economy (70–90%), Minimal (90–100%), or Stop (>=100% / invalid).",
                architectureNote: "Fail-closed arithmetic guarantees invalid or zero caps drop to Stop before expensive research or forecasting calls dispatch.",
                operatorAction: "In Stop or Minimal, check Plan -> Today's Money and either raise the cap via `fcast config set` or wait for 00:00 UTC rollover."
            )
        case .spendSummary:
            return DocBubbleContent(
                topic: .spendSummary,
                title: "Today's Spend & Prompt Cache",
                summary: "Shows live and shadow spend vs. daily caps, prompt cache hit rate, and when those figures were last updated.",
                architectureNote: "Read strictly via `fcast monitor snapshot --json` (`open_readonly`) and live `monitor.snapshot` frames without writing to FrankenSQLite.",
                operatorAction: "Click Refresh in the header if the timestamp looks stale, or inspect low cache hit rates in the Plan tab."
            )
        case .doctorHealth:
            return DocBubbleContent(
                topic: .doctorHealth,
                title: "fcast Doctor & Corpus Preflight",
                summary: "Reports store initialization, active model/effort, credential readiness, corpus counts, and individual preflight checks (failures first).",
                architectureNote: "Runs `fcast doctor --json` sequentially after `monitor snapshot --json` with bounded timeouts so subprocess calls never hang.",
                operatorAction: "If CHECK or any red/amber preflight row appears, follow the remediation hint shown beneath the failing check."
            )
        case .mapeKPlan:
            return DocBubbleContent(
                topic: .mapeKPlan,
                title: "MAPE-K Daily Maintenance & Reversible Knobs",
                summary: "Displays the daily 00:00 UTC maintenance journal, active reversible knobs with undo timers, yesterday's expectation grades, and notes for human review.",
                architectureNote: "Guardrails block high-risk changes or unapproved budget hikes automatically and trigger an alert on two consecutive fallbacks.",
                operatorAction: "Compare proposed maintenance adjustments with your day plan and review any flagged items before toggling auto-apply."
            )
        case .fourLanes:
            return DocBubbleContent(
                topic: .fourLanes,
                title: "4-Lane Concurrency Caps",
                summary: "Separates traffic into ingest_fast (4), belief_stream (2), epistemic_heavy (2), and maintenance (1).",
                architectureNote: "Kept in a 60-sample ring buffer and rendered inside Health -> Daemon internals.",
                operatorAction: "Deferred heavy-lane work alongside high utilization means budget pacing intentionally throttled costly runs."
            )
        case .outboxConsumers:
            return DocBubbleContent(
                topic: .outboxConsumers,
                title: "8 Outbox Consumers & Lag",
                summary: "Shows each transactional outbox consumer's acknowledged sequence cursor and lag behind the newest domain event.",
                architectureNote: "Every consumer advances its cursor atomically inside the operational store before cockpit_push broadcasts frames.",
                operatorAction: "Non-zero lag on one consumer isolates a stuck subsystem; inspect quarantined dead events in `fcast daemon dead-events`."
            )
        case .udsPushBus:
            return DocBubbleContent(
                topic: .udsPushBus,
                title: "Daemon Socket Event Log",
                summary: "Tails live NDJSON frames over daemon.sock, including monitor.snapshot on connect, heartbeat ticks, tournament updates, and MAPE-K journal events.",
                architectureNote: "Uses kqueue/DispatchSource wakeups with 1 MiB frame bounds and deduplicates retries by (seq, kind, question_id).",
                operatorAction: "Expand any row to inspect its JSON payload or click Copy to share an event."
            )
        case .watchdogLeases:
            return DocBubbleContent(
                topic: .watchdogLeases,
                title: "Lease Watchdog & Epoch Fencing",
                summary: "Alerts after 45m of lease inactivity and reclaims stalled jobs at 75m before dead-lettering exhausted jobs.",
                architectureNote: "Commits are fenced by lease_epoch and coordinated with SIGTERM graceful drain.",
                operatorAction: "Rising reclaimed leases or DLQ counts point to a hanging upstream connector or stuck worker."
            )
        case .launchdControl:
            return DocBubbleContent(
                topic: .launchdControl,
                title: "Native launchd Daemon Control",
                summary: "Starts (enable + bootstrap), restarts (kickstart -k), or stops (bootout) the background daemon directly via /bin/launchctl.",
                architectureNote: "Watches the data-root folder for daemon.sock via VNODE events instead of polling launchctl every 5 seconds while offline.",
                operatorAction: "Before stopping the daemon, check the confirmation warning for any tournament questions closing within 6 hours."
            )
        }
    }
}
