import AppKit
import ScreenCaptureKit

/// 某块屏幕在按下快捷键那一刻的静态画面。
struct ScreenShot {
    let screen: NSScreen
    let image: CGImage
    /// 像素 / 点。
    var scale: CGFloat { CGFloat(image.width) / screen.frame.width }
}

enum ScreenGrabber {
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    static let permissionHint = "请先在「系统设置 › 隐私与安全性 › 屏幕录制」里允许 Clasp，然后重新打开它"

    /// 没有权限时触发系统授权弹窗，返回当前是否已授权。
    @discardableResult
    static func requestPermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        return CGRequestScreenCaptureAccess()
    }

    /// 并行抓取所有屏幕的整屏画面（不含鼠标指针）。
    static func grabAll() async throws -> [ScreenShot] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screens = NSScreen.screens
        return try await withThrowingTaskGroup(of: (Int, CGImage)?.self) { group in
            for (index, screen) in screens.enumerated() {
                guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { continue }
                let scale = screen.backingScaleFactor
                group.addTask {
                    let filter = SCContentFilter(display: display, excludingWindows: [])
                    let config = SCStreamConfiguration()
                    config.width = Int(CGFloat(display.width) * scale)
                    config.height = Int(CGFloat(display.height) * scale)
                    config.showsCursor = false
                    config.captureResolution = .best
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    return (index, image)
                }
            }
            var shots: [(Int, CGImage)] = []
            for try await result in group {
                if let result { shots.append(result) }
            }
            return shots.sorted { $0.0 < $1.0 }.map { ScreenShot(screen: screens[$0.0], image: $0.1) }
        }
    }
}
