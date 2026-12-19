// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Clasp",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: "Packages/ClipboardKit"),
        .package(path: "Packages/HotkeyKit"),
    ],
    targets: [
        .executableTarget(
            name: "Clasp",
            dependencies: ["ClipboardKit", "HotkeyKit"],
            path: "Sources/Clasp"
        ),
    ],
    swiftLanguageModes: [.v5]
)
