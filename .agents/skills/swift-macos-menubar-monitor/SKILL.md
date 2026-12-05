---
name: swift-macos-menubar-monitor
description: >-
  Builds and verifies lightweight SwiftPM macOS menu-bar monitor apps that observe
  launchd daemons over newline-delimited JSON (NDJSON) Unix domain sockets without
  Xcode, FFI, or SwiftNIO. Enforces MonitorCore/MonitorApp separation, Swift 6
  @Observable + @MainActor state, golden Rust/Swift fixtures, and MenuBarExtra guards.
---

# SwiftPM macOS MenuBarExtra Daemon Monitor

## Core Rules

1. **Pure SwiftPM Layout (`Package.swift`, no `.xcodeproj`)**
   - `MonitorCore`: headless library with **zero** `SwiftUI` or `AppKit` imports.
   - `MonitorApp`: thin `MenuBarExtra` (`.window`) + Swift `Charts` + `Settings` executable.
   - `MonitorCoreTests`: `@Test` (Swift Testing) suite using `MockDaemonTransport` & `MockLaunchctlExecutor`.

2. **Mandatory macOS `MenuBarExtra` Guards**
   - `NSApp.setActivationPolicy(.accessory)` inside `NSApplicationDelegateAdaptor.applicationDidFinishLaunching` so `swift run` hides the Dock icon.
   - `NSApp.activate(ignoringOtherApps: true)` right before `openSettings()`.
   - Fixed `.frame(width: 340)` on popover root view to eliminate dynamic resize flicker.
   - `.monospacedDigit()` on every live number, counter, sequence ID, and timestamp.
   - Avoid `@State` macro on CLT-only macOS 27+ SDKs (`SwiftUIMacros` requires full Xcode); back view state with `@Observable` models owned by `App` (`ObservationMacros` works under CLT).

3. **Zero-Waste Push UDS & Bounded Memory**
   - Validate `< 104`-byte `sun_path`, connect `AF_UNIX` non-blocking, and attach `DispatchSource.makeReadSource` feeding `NDJSONFramer` (`1 MiB` frame ceiling) into `AsyncStream`.
   - Capped exponential reconnect backoff (`250ms` -> `5s`).
   - `.onAppear` / `.onDisappear` toggles two-speed updates (`~3 Hz` UI snapshot coalescing only when open).
   - Fixed-capacity `RingBuffer`: `60` telemetry samples, `200` log entries.

4. **Safe Direct `/bin/launchctl` Control**
   - Always pass explicit `arguments` to `Foundation.Process` (`/bin/launchctl`); never `/bin/sh -c`.
   - Restrict `launchctl print` fallback strictly to socket-unreachable diagnostics.

5. **Persistence, Native Alerts & CLI Bridge**
   - Persist `MonitorConfig` via `UserDefaults` (`MonitorConfigStore`) so paths/preferences survive restarts.
   - Gate `UNUserNotificationCenter` behind `Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil` (prevents crashes under bare `swift run`) and rate-limit via a cooldown `AlertDeduplicator`.
   - Escape shell single-quotes AND AppleScript double-quotes/backslashes before passing user paths to `/usr/bin/osascript`.

6. **Golden Fixtures, Custom Icon & Release Packaging**
   - Keep `fixtures/*.json` synced against Rust serialization tests (use `decodeIfPresent(...) ?? false` for additive optional fields).
   - Generate `AppIcon.icns` headlessly with `CoreGraphics` (`CGColorSpace.sRGB`) + `ImageIO` (`CGImageDestination`) + `iconutil` (avoid `NSBitmapImageRep` `.deviceRGB`, which `iconutil` rejects as `Invalid Iconset`).
   - Package & ad-hoc sign `.app`, drag-to-Applications `.dmg` (`hdiutil`), `.zip` (`ditto`), and `.sha256` checksums via `./scripts/bundle.sh <version>`.

## Verification Commands

- Sandboxed CLT-only macOS `swift test`:
  `CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache SWIFT_MODULECACHE_PATH=/tmp/swift-module-cache swift test --disable-sandbox --enable-swift-testing --disable-xctest -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`
- `./scripts/bundle.sh 1.0.0`
- `plutil -lint dist/FcastMonitor.app/Contents/Info.plist && codesign --verify --deep --strict dist/FcastMonitor.app`
