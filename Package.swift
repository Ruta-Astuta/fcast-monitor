// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "fcast-monitor",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "MonitorCore",
            targets: ["MonitorCore"]
        ),
        .executable(
            name: "MonitorApp",
            targets: ["MonitorApp"]
        ),
    ],
    targets: [
        .target(
            name: "MonitorCore",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .executableTarget(
            name: "MonitorApp",
            dependencies: ["MonitorCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "MonitorCoreTests",
            dependencies: ["MonitorCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
