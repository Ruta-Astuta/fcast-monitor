# Changelog

## [1.0.0] - 2026-12-04

### Added
- **Unified Live + Shadow Budget & Cache Card:** Displays real daily live spend/cap, shadow spend/cap, and prompt-cache hit ratios from `fcast shadow status --json`.
- **Dynamic Menu-Bar Spend Badge:** Optional compact spend/status indicator (`$0.42`, `STOP`, `ERR`) directly in the macOS menu bar.
- **3-Tab Popover UI (`Overview`, `Stream`, `Health`):** Searchable/copyable NDJSON event stream, live `fcast doctor` corpus & credentials diagnostics, 4-lane Swift Charts throughput, and 8 Outbox Consumer counters.
- **One-Click Menu-Bar Actions:** Open `fcast tui` in Terminal, `Sync Bench`, `Shadow Dry-Run`, `Run Doctor`, `Open Data Folder` in Finder, and `Copy Diagnostics` JSON report.
- **Persistent Settings (`MonitorConfigStore`):** All paths and toggles persist across restarts via `UserDefaults`.
- **Native macOS Alerts (`AlertNotifier` + `AlertDeduplicator`):** Cooldown-deduplicated notifications on daemon crash, `Budget Stop`, and watchdog alerts.
- **Wire-Contract Update:** Full compatibility with `shadow_batch_enqueued` in `DaemonTickSummary`.
- **Production macOS Packaging:** Custom vector-rendered `AppIcon.icns`, ad-hoc signed `FcastMonitor.app`, drag-to-Applications `.dmg`, `.zip`, and `.sha256` checksums.
