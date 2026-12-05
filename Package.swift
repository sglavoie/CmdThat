// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CmdThat",
    platforms: [.macOS(.v15)],
    targets: [
        // Pure logic: state machines, key mapping, ordering, geometry. No AppKit.
        .target(name: "CmdThatCore"),
        // The agent app: event tap, Accessibility, ScreenCaptureKit, panels.
        .executableTarget(
            name: "CmdThat",
            dependencies: ["CmdThatCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "CmdThatCoreTests", dependencies: ["CmdThatCore"]),
    ]
)
