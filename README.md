# fcast-monitor

A native, lightweight macOS menu-bar companion app for the [`fcast`](https://github.com/Ruta-Astuta/fcast) forecasting daemon (`Metronome`). Built with pure Swift 6, SwiftUI, Swift Charts, and POSIX Unix Domain Sockets — zero third-party dependencies, zero polling, and zero Dock clutter (`LSUIElement = true`).

## Features

- **Live Menu-Bar Status & Spend Badge:** Glanceable daemon health icon plus optional live daily spend (`$0.42`, `STOP`, `ERR`) right in the macOS menu bar.
- **Unified Live + Shadow Budget & Cache Telemetry:** Real-time progress bars for live daily spend vs. cap, shadow batch spend vs. cap, and prompt-cache hit percentages pulled from `fcast shadow status --json`.
- **Zero-Polling Push Stream (`daemon.sock`):** Pure POSIX `AF_UNIX` + `DispatchSource` NDJSON reader with 60-tick 4-lane Swift Charts throughput, 200-event searchable/copyable log buffer, and 8 Outbox Consumer counters.
- **Native macOS Alerts:** Rate-limited `UNUserNotificationCenter` alerts on daemon crash, `Budget Stop`, or watchdog alerts.
- **One-Click Actions & `launchd` Controls:** Start, Restart, and Stop `com.frankenforecast.fcastd` via direct `/bin/launchctl` calls (never `/bin/sh -c`), launch `fcast tui` in Terminal, run `Sync Bench`, `Shadow Dry-Run`, `Run Doctor`, open your data folder in Finder, or copy a scrubbed diagnostic JSON bundle.
- **Persistent Settings & Launch at Login:** All paths and preferences persist via `UserDefaults`, with native `SMAppService` Launch at Login support.

## Install (macOS 15+ Apple Silicon)

1. Download **`FcastMonitor-v1.0.0-macos-arm64.dmg`** (or `.zip`) from the [GitHub Releases](https://github.com/Ruta-Astuta/fcast-monitor/releases) page.
2. Open the `.dmg` and drag **`FcastMonitor.app`** into **`/Applications`**.
3. On first launch (ad-hoc signed), right-click `FcastMonitor.app` → **Open** (or run `xattr -dr com.apple.quarantine /Applications/FcastMonitor.app`).
4. Click the menu-bar icon → **Settings (⚙)** to confirm your `fcast` binary path and data root (`~/.fcast` or `~/.local/share/fcast`), then optionally enable **Launch Monitor at Login**.

## Build from Source

Requires macOS 15+ with Swift 6 (Xcode Command Line Tools are sufficient — full Xcode is not required):

```bash
git clone https://github.com/Ruta-Astuta/fcast-monitor.git
cd fcast-monitor

# Run full Swift Testing suite (20 tests across 8 suites)
just test

# Build release FcastMonitor.app, .dmg, .zip, and .sha256 checksums
./scripts/bundle.sh 1.0.0
```

## Architecture

- `MonitorCore`: Pure Swift 6 library with zero UI dependencies (`UnixSocketTransport`, `NDJSONFramer`, `RingBuffer`, `ReconnectBackoff`, `LaunchctlBuilder`, `FcastCliClient`, `AlertNotifier`, `MonitorStore`, `MonitorConfigStore`).
- `MonitorApp`: Thin macOS `MenuBarExtra` SwiftUI shell (`Overview`, `Stream`, `Health` tabs + `Settings` window).
- Wire contract validated against `fcast`'s golden JSON fixtures (`fixtures/`).

## License

MIT
