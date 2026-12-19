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
    static let permissionHint = "需要屏幕录制权限，在设置里开启"

    /// 没有权限时触发系统授权弹窗，返回当前是否已授权。
    @discardableResult
    static func requestPermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        return CGRequestScreenCaptureAccess()
    }

    /// 上一次查到的显示器对象。每次截图都重新向系统查询一遍所有窗口和显示器要几十到上百毫秒，
    /// 而显示器很少变，所以查到后留着用，屏幕配置变化时作废。只在主线程读写。
    private static var displays: [CGDirectDisplayID: SCDisplay] = [:]
    private static var observer: NSObjectProtocol?

    /// 启动时调用：提前查好显示器，也顺带让系统的截屏服务完成初始化，第一次按快捷键不用等。
    static func prewarm() {
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                              object: nil, queue: .main) { _ in
                displays = [:]
                Task { @MainActor in _ = try? await currentDisplays() }
            }
        }
        guard hasPermission else { return }
        Task { @MainActor in _ = try? await currentDisplays() }
    }

    @MainActor
    private static func currentDisplays(refresh: Bool = false) async throws -> [CGDirectDisplayID: SCDisplay] {
        let wanted = Set(NSScreen.screens.map(\.displayID))
        if !refresh, wanted.isSubset(of: displays.keys) { return displays }
        let start = CFAbsoluteTimeGetCurrent()
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        #if DEBUG
        NSLog("TIMING display query took %.1f ms", (CFAbsoluteTimeGetCurrent() - start) * 1000)
        #endif
        displays = Dictionary(content.displays.map { ($0.displayID, $0) }, uniquingKeysWith: { first, _ in first })
        return displays
    }

    /// 并行抓取屏幕的整屏画面（不含鼠标指针）。only 不为 nil 时只抓那一块屏幕。
    @MainActor
    static func grabAll(only: NSScreen? = nil) async throws -> [ScreenShot] {
        do {
            let start = CFAbsoluteTimeGetCurrent()
            let shots = try await grab(only: only, displays: try await currentDisplays())
            #if DEBUG
            NSLog("TIMING screen grab took %.1f ms", (CFAbsoluteTimeGetCurrent() - start) * 1000)
            #endif
            return shots
        } catch {
            // 留着的显示器对象可能已经失效（比如刚睡眠唤醒），重新查一次再试。
            return try await grab(only: only, displays: try await currentDisplays(refresh: true))
        }
    }

    @MainActor
    private static func grab(only: NSScreen?, displays: [CGDirectDisplayID: SCDisplay]) async throws -> [ScreenShot] {
        let screens = only.map { [$0] } ?? NSScreen.screens
        return try await withThrowingTaskGroup(of: (Int, CGImage)?.self) { group in
            for (index, screen) in screens.enumerated() {
                guard let display = displays[screen.displayID] else { continue }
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
