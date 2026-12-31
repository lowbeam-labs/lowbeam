// swift-tools-version: 6.2
import PackageDescription

let settings: [SwiftSetting] = [
    .enableUpcomingFeature("MemberImportVisibility"),
    .treatAllWarnings(as: .error, .when(configuration: .release)),
]

let package = Package(
    name: "lowbeam",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "StatusLineKit", swiftSettings: settings),
        .executableTarget(name: "lowbeam", dependencies: ["StatusLineKit"], swiftSettings: settings),
        .testTarget(
            name: "StatusLineKitTests",
            dependencies: ["StatusLineKit"],
            exclude: ["Snapshots"],
            swiftSettings: settings
        ),
    ],
    swiftLanguageModes: [.v6]
)
