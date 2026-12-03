# `fcast-monitor`

Lightweight native macOS menu-bar monitor (`SwiftPM` + `Swift 6` + `SwiftUI` `MenuBarExtra`) for `fcast` Task 7's `Metronome` daemon (`com.frankenforecast.fcastd`).

## Architecture

- **`MonitorCore`** (`Sources/MonitorCore/`): Headless Swift 6 library (zero `SwiftUI`/`AppKit` imports).
  - Push-based `AF_UNIX` + `DispatchSource` NDJSON client over `daemon.sock` (zero idle polling).
  - Capped exponential reconnect backoff (`250ms -> 5s`) with `/bin/launchctl print` fallback exit-code probing when the socket is unreachable.
  - Fixed-capacity `RingBuffer`s (`60` chart samples, `200` log entries) for flat memory usage.
  - Direct `/bin/launchctl` `Foundation.Process` controls (`start`, `restart`, `stop`) without `/bin/sh -c`.
  - Built-in operator `MonitorDocs` powering inline `?` documentation bubbles throughout the UI.
- **`MonitorApp`** (`Sources/MonitorApp/`): Thin macOS menu-bar popover (`width: 340`, `.monospacedDigit()`, `.accessory` activation policy, `Charts`, `Settings` + `SMAppService.mainApp` Launch at Login).
- **`fixtures/`**: Canonical JSON wire contract fixtures verified against `fcast`'s Rust structs (`fcast-app/tests/monitor_contract_fixtures.rs`).

## Commands

```sh
# Headless unit + contract fixture verification (with Xcode or full Swift toolchain)
swift test

# On CommandLineTools-only macOS (no Xcode.app), pass CLT's TestingMacros plugin path:
swift test --enable-swift-testing --disable-xctest \
  -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing

# Build debug binary
swift build

# Run menu-bar app from CLI (Dock icon hidden automatically)
swift run MonitorApp

# Build standalone signed .app bundle (dist/FcastMonitor.app, LSUIElement=true)
./scripts/bundle.sh
```
