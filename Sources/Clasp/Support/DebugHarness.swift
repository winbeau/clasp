#if DEBUG
import AppKit

/// 只在 debug 构建里存在的自检入口，用来在没有屏幕录制权限、也无法注入鼠标事件的环境里
/// 检查界面渲染和截图 → 选区 → 识别 / 贴图这条链路。
/// 启动时带上环境变量 CLASP_SNAPSHOT_DIR 才生效，之后通过 clasp://debug-* 触发。
enum DebugHarness {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["CLASP_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private static var debugHUD: RecordingHUD?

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
            if let action = actions[query["name"] ?? ""] {
                let start = CFAbsoluteTimeGetCurrent()
                session.perform(action, in: view)
                NSLog("TIMING action %@ blocked main for %.1f ms", query["name"] ?? "", (CFAbsoluteTimeGetCurrent() - start) * 1000)
            }
        case "debug-hover":
            // 让当前所有窗口里第 index 个悬停跟踪视图进入「鼠标在上面」的状态，检查悬停样式。
            let found = hoverTrackers()
            if let index = query["index"].flatMap({ Int($0) }), found.indices.contains(index) {
                if query["real"] == "1" {
                    // 走真实的进入事件：先假定鼠标在这个视图中心，再假定在窗口外，两次都应判断正确。
                    let tracker = found[index]
                    let frame = tracker.convert(tracker.bounds, to: nil)
                    HoverTrackingView.debugMouseInWindow = NSPoint(x: frame.midX, y: frame.midY)
                    tracker.mouseEntered(with: NSEvent())
                    let atCenter = tracker.isInside
                    tracker.mouseExited(with: NSEvent())
                    HoverTrackingView.debugMouseInWindow = NSPoint(x: -500, y: -500)
                    tracker.mouseEntered(with: NSEvent())
                    NSLog("HOVER real atCenter=%d away=%d", atCenter ? 1 : 0, tracker.isInside ? 1 : 0)
                    HoverTrackingView.debugMouseInWindow = nil
                } else {
                    found[index].debugForceInside()
                }
            }
            NSLog("HOVER trackers=%d inside=%d", found.count, found.filter(\.isInside).count)
        case "debug-scroll":
            // 把可见窗口里的第一个滚动视图滚动 dy 点，再报告还有几个跟踪视图认为鼠标在自己上面。
            func firstScrollView(in view: NSView) -> NSScrollView? {
                if let scroll = view as? NSScrollView { return scroll }
                for sub in view.subviews { if let hit = firstScrollView(in: sub) { return hit } }
                return nil
            }
            // mouse=x,y：假装鼠标在窗口坐标的这个位置（左下角为原点）。
            let fake = (query["mouse"] ?? "").split(separator: ",").compactMap { Double($0) }
            HoverTrackingView.debugMouseInWindow = fake.count == 2 ? NSPoint(x: fake[0], y: fake[1]) : nil
            let scroll = NSApp.windows.lazy.filter(\.isVisible).compactMap { $0.contentView.flatMap(firstScrollView) }.first
            if let scroll {
                var origin = scroll.contentView.bounds.origin
                origin.y += CGFloat(Double(query["dy"] ?? "") ?? 120)
                scroll.contentView.scroll(to: origin)
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            let found = hoverTrackers()
            for tracker in found where tracker.isInside {
                NSLog("HOVERIN inWindow=%@", NSStringFromRect(tracker.convert(tracker.bounds, to: nil)))
            }
            NSLog("HOVER scrolled=%@ trackers=%d inside=%d inScrollView=%d", scroll == nil ? "no" : "yes", found.count,
                  found.filter(\.isInside).count, found.filter { $0.enclosingScrollView != nil }.count)
        case "debug-hud":
            // 不真的录屏，只把录屏控制条摆出来看样子。
            guard let screen = NSScreen.main else { break }
            let hud = RecordingHUD(region: CGRect(x: 300, y: 300, width: 480, height: 270), screen: screen) {
                debugHUD?.close()
                debugHUD = nil
            }
            hud.show()
            if query["started"] != "0" { hud.markStarted() }
            debugHUD = hud
        case "debug-drag":
            // 在当前窗口里合成一次拖动：path=x0,y0,x1,y1（窗口坐标，原点在左下）。
            let n = (query["path"] ?? "").split(separator: ",").compactMap { Double($0) }
            guard n.count == 4, let window = NSApp.keyWindow else { break }
            func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) {
                if let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil,
                                                  eventNumber: 0, clickCount: 1, pressure: 1) {
                    window.sendEvent(event)
                }
            }
            mouse(.leftMouseDown, n[0], n[1])
            mouse(.leftMouseDragged, (n[0] + n[2]) / 2, (n[1] + n[3]) / 2)
            mouse(.leftMouseDragged, n[2], n[3])
            mouse(.leftMouseUp, n[2], n[3])
        case "debug-pins":
            for line in PinManager.shared.debugSummaries { NSLog("PININFO %@", line) }
            // drag=x1,y1,x2,y2（窗口坐标）：在最后一张贴图上按下并拖动，走窗口的完整事件分发。
            let n = (query["drag"] ?? "").split(separator: ",").compactMap { Double($0) }
            if n.count == 4, let window = PinManager.shared.debugWindows.last {
                func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) {
                    if let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [],
                                                      timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil,
                                                      eventNumber: 0, clickCount: 1, pressure: 1) {
                        NSApp.sendEvent(event)
                    }
                }
                mouse(.leftMouseDown, n[0], n[1])
                mouse(.leftMouseDragged, (n[0] + n[2]) / 2, (n[1] + n[3]) / 2)
                mouse(.leftMouseDragged, n[2], n[3])
                mouse(.leftMouseUp, n[2], n[3])
                for line in PinManager.shared.debugSummaries { NSLog("PININFO after drag: %@", line) }
            }
        case "debug-key":
            // 合成一次按键，走 NSApp.sendEvent 的完整分发（包括主菜单的快捷键匹配），检查按键最终落到哪里。
            guard let code = query["code"].flatMap({ UInt16($0) }), let window = NSApp.keyWindow else { break }
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
                                            modifierFlags: query["cmd"] == "1" ? .command : [],
                                            timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil,
                                            characters: query["chars"] ?? "", charactersIgnoringModifiers: query["chars"] ?? "",
                                            isARepeat: false, keyCode: code) {
                NSApp.sendEvent(event)
            }
        default:
            return false
        }
        return true
    }

    private static func hoverTrackers() -> [HoverTrackingView] {
        func collect(_ view: NSView, into found: inout [HoverTrackingView]) {
            if let tracker = view as? HoverTrackingView { found.append(tracker) }
            view.subviews.forEach { collect($0, into: &found) }
        }
        var found: [HoverTrackingView] = []
        for window in NSApp.windows where window.isVisible {
            if let content = window.contentView { collect(content, into: &found) }
        }
        return found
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
        active=\(NSApp.isActive) keyWindow=\(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "nil") session=\(CaptureSession.current != nil)
        statusItem=\((NSApp.delegate as? AppDelegate)?.statusItemFrame.map { "\($0)" } ?? "nil") screen=\(NSScreen.main?.frame.size ?? .zero)
        saveDirectory=\(Prefs.shared.saveDirectory)
        pasteboardTypes=\(NSPasteboard.general.types?.map(\.rawValue).prefix(4) ?? [])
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
