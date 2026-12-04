# AGENTS.md — `fcast-monitor`

Pure-SwiftPM (`Package.swift`, zero `.xcodeproj`) macOS menu-bar daemon monitor for `fcast` Task 7 (`Metronome` / `com.frankenforecast.fcastd`).

## 1. Crate / Target Topology (Strict Boundaries)

- `MonitorCore` (`Sources/MonitorCore/`): **Zero `SwiftUI` or `AppKit` imports.** Owns NDJSON UDS transport & framing, fixed-capacity ring buffers, capped exponential reconnect backoff, `launchctl` argument builders & `Process` runner, Task 7 documentation bubbles (`MonitorDocs`), and `@Observable @MainActor` state (`MonitorStore`). Every core invariant must be testable headlessly via `swift test`.
- `MonitorApp` (`Sources/MonitorApp/`): Thin SwiftUI UI (`MenuBarExtra`, Swift `Charts`, `Settings`, `DocBubbleButton`) bound to `MonitorStore`.
- `MonitorCoreTests` (`Tests/MonitorCoreTests/`): Swift Testing (`@Test`) unit, mock-transport, and golden-fixture contract tests against `fixtures/`.

## 2. Hard Invariants

1. **SwiftPM Only — No Xcode Project Files:** Never generate `.xcodeproj` or `.xcworkspace`. Always verify with `swift build` and `swift test`.
2. **Swift 6 Concurrency + Observation:** Use Swift 6 strict concurrency (`Sendable` everywhere across actor boundaries) and `@Observable` + `@MainActor` on UI state (`MonitorStore`, `SettingsDraft`) — never legacy `ObservableObject` / `@Published`. Avoid `@State` macro on CLT-only macOS 27+ SDKs (`SwiftUIMacros` requires full Xcode); back view state with `@Observable` models owned by `App`.
3. **Protocol-Mocked Transport (`DaemonTransport: Sendable`):** Never couple `MonitorStore` directly to live sockets in unit tests. Inject `DaemonTransport` and `LaunchctlExecutor` protocols so partial NDJSON frames, malformed JSON, daemon crashes, and reconnect backoff are tested deterministically offline.
4. **Golden Contract Fixtures (`fixtures/`):** Keep `fixtures/*.json` synchronized with `fcast` (`fcast-infra` `DaemonBusEvent`, `fcast-app` `DaemonTickSummary`, and `fcast daemon status --json`). Never change wire field names in Swift without verifying Rust parity first.
5. **macOS `MenuBarExtra` Anti-Glitch Rules (Mandatory):**
   - **Hide Dock Icon in `swift run`:** Call `NSApp.setActivationPolicy(.accessory)` in `NSApplicationDelegateAdaptor.applicationDidFinishLaunching`.
   - **Settings Window Focus Fix:** Always call `NSApp.activate(ignoringOtherApps: true)` immediately before `openSettings()`.
   - **No Popover Resize Jitter:** Pin a fixed `.frame(width: 340)` on `PopoverRootView`.
   - **No Numeric Horizontal Jitter:** Apply `.monospacedDigit()` on every live counter, spend figure, sequence number, PID/exit code, and timestamp.
6. **Zero-Waste Telemetry & Bounded Memory:**
   - **Push, Never Poll:** Read NDJSON push events via POSIX `AF_UNIX` + `DispatchSource.makeReadSource` wrapped in `AsyncStream`. Zero polling timers when the daemon is idle. (Skip SwiftNIO / third-party packages.)
   - **Capped Reconnect Backoff:** `250ms` -> `5s` exponential backoff on disconnect.
   - **Two-Speed Updates:** Track popover visibility via `.onAppear` / `.onDisappear`. When closed, only update `healthState` and background ring buffers; when open, publish chart/log UI snapshots at `~3 Hz` (`>= 300ms` coalesce).
   - **Bounded Ring Buffers:** `RingBuffer(capacity: 60)` for chart samples, `RingBuffer(capacity: 200)` for live event log lines.
7. **Safe `launchd` Control:**
   - Invoke `/bin/launchctl` directly via `Foundation.Process` with an explicit `arguments: [String]` array (`kickstart`, `bootout`, `bootstrap`, `print`). **Never** invoke `/bin/sh -c`.
   - Use `launchctl print gui/<uid>/<label>` strictly as a fallback health probe when the Unix socket is unreachable (e.g., to surface crash exit codes).
8. **Doc Bubbles Everywhere:** Every major monitor card keeps an inline `?` (`DocBubbleButton`) backed by `MonitorDocs` explaining Metronome concepts cleanly for operators.

## 3. Verification Loop

- Fast edit-verify loop: `swift test` (on CLT-only macOS without `Xcode.app`, pass `--enable-swift-testing --disable-xctest -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`)
- Full build + test + app bundle check: `swift build && ./scripts/bundle.sh`
- Validate `dist/FcastMonitor.app/Contents/Info.plist` (`LSUIElement = true`) and ad-hoc signature via `codesign --verify`.
- After any wire-field or fixture update in `fixtures/*.json`, also run `cd ../fcast && cargo test -p fcast-app --test monitor_contract_fixtures --offline` to confirm Rust <-> Swift parity.
