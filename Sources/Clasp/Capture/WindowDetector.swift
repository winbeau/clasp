import AppKit
import ApplicationServices

/// 智能框选的数据来源：窗口矩形来自 CGWindowList，窗口内的界面元素矩形来自辅助功能 API。
/// 所有矩形都是 Quartz 全局坐标（原点在主屏左上）。
final class WindowDetector {
    struct Window {
        let frame: CGRect
        let pid: pid_t
        let layer: Int
    }

    /// 从前到后排列。
    private(set) var windows: [Window] = []
    private let axQueue = DispatchQueue(label: "clasp.ax", qos: .userInteractive)
    private var inFlight = false
    private var pending: (CGPoint, Window, (CGPoint, [CGRect]) -> Void)?

    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    /// 在显示遮罩之前调用，记录此刻屏幕上的窗口。
    func snapshot() {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            windows = []
            return
        }
        let me = getpid()
        let screenFrames = NSScreen.screens.map { Geo.flip($0.frame) }
        windows = list.compactMap { info in
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsDict),
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            else { return nil }
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            guard pid != me, alpha > 0.01, layer >= 0, layer < 1000,
                  frame.width >= 16, frame.height >= 16 else { return nil }
            // 浮在普通窗口之上、又几乎盖满整屏的窗口多半是别的程序的透明遮罩，选中它没有意义。
            if layer > 0, screenFrames.contains(where: { covers(frame, $0) }) { return nil }
            return Window(frame: frame, pid: pid, layer: layer)
        }
    }

    private func covers(_ a: CGRect, _ screen: CGRect) -> Bool {
        let i = a.intersection(screen)
        return !i.isNull && i.width * i.height >= screen.width * screen.height * 0.95
    }

    func window(at point: CGPoint) -> Window? {
        windows.first { $0.frame.contains(point) }
    }

    /// 异步查询某点下的界面元素层级，结果从最内层到最外层（不含窗口本身）。
    /// 同一时刻只有一个查询在跑：查询期间到来的新请求只保留最后一个，等当前查询结束后再发，
    /// 这样对响应慢的 app 也不会堆积请求。
    func elements(at point: CGPoint, in window: Window, completion: @escaping (CGPoint, [CGRect]) -> Void) {
        guard WindowDetector.accessibilityGranted else {
            completion(point, [])
            return
        }
        if inFlight {
            pending = (point, window, completion)
            return
        }
        inFlight = true
        axQueue.async { [weak self] in
            let rects = WindowDetector.elementChain(at: point, in: window)
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                completion(point, rects)
                if let next = self.pending {
                    self.pending = nil
                    self.elements(at: next.0, in: next.1, completion: next.2)
                }
            }
        }
    }

    private static func elementChain(at point: CGPoint, in window: Window) -> [CGRect] {
        // 向目标 app 自己做命中测试，而不是系统级查询：系统级查询会命中盖在最上面的截图遮罩。
        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
              var current = hit else { return [] }

        let limit = window.frame.insetBy(dx: -2, dy: -2)
        var rects: [CGRect] = []
        for _ in 0..<16 {
            if let role = attribute(current, kAXRoleAttribute) as? String,
               role == kAXWindowRole as String || role == kAXApplicationRole as String {
                break
            }
            if let frame = frame(of: current), frame.width >= 12, frame.height >= 12,
               limit.contains(frame), frame.contains(point),
               // 和窗口几乎一样大的元素没有额外信息。
               frame.width < window.frame.width - 4 || frame.height < window.frame.height - 4,
               rects.last.map({ abs($0.width - frame.width) > 2 || abs($0.height - frame.height) > 2 }) ?? true {
                rects.append(frame)
            }
            guard let parent = attribute(current, kAXParentAttribute) else { break }
            // swiftlint:disable:next force_cast
            current = parent as! AXUIElement
        }
        return rects
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let posValue = attribute(element, kAXPositionAttribute),
              let sizeValue = attribute(element, kAXSizeAttribute),
              CFGetTypeID(posValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        // swiftlint:disable force_cast
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        // swiftlint:enable force_cast
        return CGRect(origin: origin, size: size)
    }
}
