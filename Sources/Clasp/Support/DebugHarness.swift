#if DEBUG
import AppKit

/// 只在 debug 构建里存在的自检入口，用来在没有屏幕录制权限、也无法注入鼠标事件的环境里
/// 检查界面渲染和截图 → 选区 → 识别 / 贴图这条链路。
/// 启动时带上环境变量 CLASP_SNAPSHOT_DIR 才生效，之后通过 clasp://debug-* 触发。
enum DebugHarness {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["CLASP_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func handle(_ url: URL) -> Bool {
        guard let directory, let host = url.host, host.hasPrefix("debug-") else { return false }
        var query: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            query[item.name] = item.value
        }
        switch host {
        case "debug-snapshot":
            snapshotWindows(to: directory, tag: query["tag"] ?? "snap")
        case "debug-overlay":
            CaptureSession.debugBegin(mode: query["mode"] == "record" ? .record : .screenshot)
        case "debug-select":
            let n = (query["rect"] ?? "").split(separator: ",").compactMap { Double($0) }
            if n.count == 4 {
                CaptureSession.current?.debugKeyView?.debugSelect(CGRect(x: n[0], y: n[1], width: n[2], height: n[3]))
            }
        case "debug-action":
            guard let session = CaptureSession.current, let view = session.debugKeyView else { break }
            let actions: [String: CaptureAction] = ["copy": .copy, "pin": .pin, "save": .save, "ocr": .ocr,
                                                    "record": .record, "cancel": .cancel]
            if let action = actions[query["name"] ?? ""] { session.perform(action, in: view) }
        default:
            return false
        }
        return true
    }

    /// 把本应用每个可见窗口的内容渲染成 PNG（不经过屏幕捕获，所以玻璃的背景折射不会出现在图里）。
    private static func snapshotWindows(to directory: URL, tag: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let status = """
        screenRecording=\(CGPreflightScreenCaptureAccess())
        accessibility=\(AXIsProcessTrusted())
        hotkeys=\(Prefs.shared.hotkeys.map { "\($0.key.rawValue):\($0.value.displayString)" }.sorted())
        hotkeyConflicts=\(Prefs.shared.hotkeyConflicts.map(\.rawValue).sorted())
        pins=\(PinManager.shared.count)
        """
        try? status.write(to: directory.appendingPathComponent("\(tag)-status.txt"), atomically: true, encoding: .utf8)
        var index = 0
        for window in NSApp.windows where window.isVisible {
            guard let view = window.contentView, view.bounds.width > 40,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            if window is OverlayWindow, let layer = view.layer {
                // 遮罩的内容画在手工添加的 CALayer 上，离屏渲染拿不到画面，这里只导出图层结构供核对。
                var dump = "root \(layer.frame) window=\(window.frame) key=\(window.isKeyWindow)\n"
                for sub in layer.sublayers ?? [] {
                    let owner = sub.delegate.map { String(describing: type(of: $0)) } ?? "-"
                    dump += "  \(type(of: sub)) frame=\(sub.frame) hidden=\(sub.isHidden) contents=\(sub.contents != nil) view=\(owner)\n"
                }
                try? dump.write(to: directory.appendingPathComponent("\(tag)-\(index)-overlay-layers.txt"),
                                atomically: true, encoding: .utf8)
                index += 1
                continue
            } else {
                view.cacheDisplay(in: view.bounds, to: rep)
            }
            let name = "\(tag)-\(index)-\(type(of: window))-\(Int(view.bounds.width))x\(Int(view.bounds.height)).png"
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(name))
            index += 1
        }
    }

    /// 生成一张带窗口样式色块和中英文文字的假屏幕画面。
    static func syntheticScreen(for screen: NSScreen) -> CGImage? {
        let scale = screen.backingScaleFactor
        let size = screen.frame.size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGradient(colors: [NSColor(red: 0.16, green: 0.32, blue: 0.62, alpha: 1),
                            NSColor(red: 0.62, green: 0.36, blue: 0.66, alpha: 1)])?
            .draw(in: CGRect(origin: .zero, size: size), angle: 60)
        let card = CGRect(x: 200, y: 260, width: 640, height: 360)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: card, xRadius: 14, yRadius: 14).fill()
        let lines = ["Clasp 文字识别测试", "The quick brown fox jumps over 13 lazy dogs.", "剪贴板 · 截图 · 贴图 · 录屏", "Version 0.1.0 — 2026"]
        for (i, line) in lines.enumerated() {
            (line as NSString).draw(at: CGPoint(x: card.minX + 36, y: card.maxY - 80 - CGFloat(i) * 62), withAttributes: [
                .font: NSFont.systemFont(ofSize: i == 0 ? 34 : 24, weight: i == 0 ? .bold : .regular),
                .foregroundColor: NSColor.black,
            ])
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }
}
#endif
