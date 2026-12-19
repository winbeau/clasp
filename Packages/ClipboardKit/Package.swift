// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ClipboardKit",
    platforms: [.macOS(.v26)],
    products: [.library(name: "ClipboardKit", targets: ["ClipboardKit"])],
    targets: [
        .target(name: "ClipboardKit"),
        .testTarget(name: "ClipboardKitTests", dependencies: ["ClipboardKit"]),
    ],
    swiftLanguageModes: [.v5]
)
