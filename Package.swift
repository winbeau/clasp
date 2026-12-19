// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Clasp",
    platforms: [.macOS(.v26)],
    targets: [
        // 剪贴板历史：存储与监听，不依赖界面。
        .target(name: "ClipboardKit"),
        // 全局快捷键：Carbon RegisterEventHotKey 的封装。
        .target(name: "HotkeyKit"),
        // 菜单栏应用本体。
        .executableTarget(name: "Clasp", dependencies: ["ClipboardKit", "HotkeyKit"]),
        .testTarget(name: "ClipboardKitTests", dependencies: ["ClipboardKit"]),
        .testTarget(name: "HotkeyKitTests", dependencies: ["HotkeyKit"]),
    ],
    swiftLanguageModes: [.v5]
)
