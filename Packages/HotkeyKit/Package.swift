// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HotkeyKit",
    platforms: [.macOS(.v26)],
    products: [.library(name: "HotkeyKit", targets: ["HotkeyKit"])],
    targets: [
        .target(name: "HotkeyKit"),
        .testTarget(name: "HotkeyKitTests", dependencies: ["HotkeyKit"]),
    ],
    swiftLanguageModes: [.v5]
)
