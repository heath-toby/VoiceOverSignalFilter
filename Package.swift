// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VoiceOverSignalFilter",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "SignalFilterCommon",
            path: "Sources/SignalFilterCommon"
        ),
        .executableTarget(
            name: "SignalFilterWatcher",
            dependencies: ["SignalFilterCommon"],
            path: "Sources/SignalFilterWatcher"
        ),
        .executableTarget(
            name: "SignalFilterHelper",
            dependencies: ["SignalFilterCommon"],
            path: "Sources/SignalFilterHelper"
        ),
    ]
)
