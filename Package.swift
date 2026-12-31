// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MenubarPlayer",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BarCore"),
        .executableTarget(name: "BarApp", dependencies: ["BarCore"]),
        .testTarget(name: "BarCoreTests", dependencies: ["BarCore"], resources: [.copy("Fixtures")]),
    ]
)
