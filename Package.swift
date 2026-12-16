// swift-tools-version: 6.0
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "WindowSwitcher",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SwitcherCore", swiftSettings: v5),
        .executableTarget(name: "WindowSwitcher", dependencies: ["SwitcherCore"], swiftSettings: v5),
        .testTarget(name: "SwitcherCoreTests", dependencies: ["SwitcherCore"], swiftSettings: v5),
    ]
)
