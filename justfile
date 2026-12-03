set shell := ["bash", "-euo", "pipefail", "-c"]

default:
    @just --list

# Build debug targets (MonitorCore + MonitorApp)
build:
    swift build

# Run Swift Testing suite headlessly without launching GUI
test *ARGS:
    if [ -d "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing" ]; then \
        swift test --enable-swift-testing --disable-xctest -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing {{ARGS}}; \
    else \
        swift test {{ARGS}}; \
    fi

# Run the accessory menu-bar app directly via SwiftPM
run:
    swift run MonitorApp

# Package release .app bundle with LSUIElement=true and ad-hoc codesign
bundle:
    ./scripts/bundle.sh

# Full verification gate
verify: build test bundle
