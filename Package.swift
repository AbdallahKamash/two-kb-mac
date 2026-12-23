// swift-tools-version: 6.2
// Runs the Core tests with `swift test`. The app itself builds from the Xcode project.
import PackageDescription

let package = Package(
    name: "TwoKeyboardsCore",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "TwoKeyboardsCore", path: "two-keyboards-mac/Core"),
        .testTarget(name: "CoreTests", dependencies: ["TwoKeyboardsCore"], path: "Tests/CoreTests"),
    ]
)
