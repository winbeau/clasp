import AppKit
import Carbon.HIToolbox
import SwiftUI

/// 盖在一块屏幕上的框选视图。底层是冻结的屏幕画面，上面依次是暗色遮罩（选区挖空）、
/// 选区边框与控制点、尺寸标签、放大镜，以及玻璃工具条和文字识别层两个子视图。
/// 坐标一律用本视图的坐标系（原点在屏幕左下，单位是点）。
final class OverlayView: NSView {
    let shot: ScreenShot
    // 强引用：识别文字、查询界面元素这些异步回调可能在会话结束之后才回来，
    // unowned 会在那时崩溃。会话结束时会清空自己的窗口数组，环就断开了。
    private let session: CaptureSession

    private enum Phase {
        case hovering   // 还没有选区，跟随鼠标高亮窗口 / 界面元素
        case drawing    // 按住拖出新选区
        case selected   // 有选区，显示工具条
        case moving, resizing
    }

    private struct Edges: OptionSet {
        let rawValue: Int
        static let left = Edges(rawValue: 1), right = Edges(rawValue: 2)
        static let bottom = Edges(rawValue: 4), top = Edges(rawValue: 8)
    }

    private var phase: Phase = .hovering
    private(set) var selection: CGRect?
    private var downPoint = CGPoint.zero
    private var originalSelection = CGRect.zero
    private var resizeEdges: Edges = []
    private var lastMouse = CGPoint.zero

    // 智能框选：候选矩形从最内层元素到整个窗口，滚轮在层级间切换。
    private var hoverCandidates: [CGRect] = []
    private var hoverLevel = 0
    private var hoverWindowFrame: CGRect?
    private var scrollAccumulator: CGFloat = 0

    private let imageLayer = CALayer()
    private let dimLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()
    private let handleLayer = CAShapeLayer()
    private let loupe = LoupeLayer()

    private var toolbarHost: NSHostingView<CaptureToolbar>?
    private struct ToolbarState: Equatable {
        let mode: CaptureMode
        let ocrActive: Bool
        let ocrBusy: Bool
    }
    private var toolbarState: ToolbarState?
    private var toolbarSize = CGSize.zero
    private var ocrView: OCRLayerView?
    private var ocrBusy = false

    init(shot: ScreenShot, session: CaptureSession) {
        self.shot = shot
        self.session = session
        super.init(frame: CGRect(origin: .zero, size: shot.screen.frame.size))
        wantsLayer = true
        setupLayers()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setupLayers() {
        guard let root = layer else { return }
        let scale = shot.screen.backingScaleFactor

        imageLayer.contents = shot.image
        imageLayer.contentsGravity = .resize
        imageLayer.frame = bounds
        root.addSublayer(imageLayer)

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.42).cgColor
        dimLayer.frame = bounds
        root.addSublayer(dimLayer)

        borderLayer.fillColor = nil
        borderLayer.strokeColor = NSColor.controlAccentColor.cgColor
        borderLayer.frame = bounds
        root.addSublayer(borderLayer)

        handleLayer.fillColor = NSColor.white.cgColor
        handleLayer.strokeColor = NSColor.controlAccentColor.cgColor
        handleLayer.lineWidth = 2
        handleLayer.frame = bounds
        root.addSublayer(handleLayer)


        loupe.contentsScaleForText = scale
        root.addSublayer(loupe)
    }

    // MARK: - 坐标与取图

    private var screenOrigin: CGPoint { shot.screen.frame.origin }

    /// Quartz 全局矩形 → 本视图坐标，并裁到屏幕范围内。
    private func viewRect(fromQuartz rect: CGRect) -> CGRect? {
        let cocoa = Geo.flip(rect)
        let local = cocoa.offsetBy(dx: -screenOrigin.x, dy: -screenOrigin.y).intersection(bounds)
        return local.isNull || local.width < 4 || local.height < 4 ? nil : local
    }

    private func quartzPoint(_ p: CGPoint) -> CGPoint {
        Geo.flip(CGPoint(x: p.x + screenOrigin.x, y: p.y + screenOrigin.y))
    }

    /// 选区在 Cocoa 全局坐标下的位置。
    var selectionOnScreen: CGRect? {
        selection.map { $0.offsetBy(dx: screenOrigin.x, dy: screenOrigin.y) }
    }

    private func pixelRect(for rect: CGRect) -> CGRect {
        let s = shot.scale
        return CGRect(x: rect.minX * s, y: (bounds.height - rect.maxY) * s,
                      width: rect.width * s, height: rect.height * s).integral
    }

    func croppedImage() -> CGImage? {
        guard let selection else { return nil }
        return shot.image.cropping(to: pixelRect(for: selection))
    }

    // MARK: - 智能框选

    private var hoverRect: CGRect? {
        guard !hoverCandidates.isEmpty else { return nil }
        return hoverCandidates[min(hoverLevel, hoverCandidates.count - 1)]
    }

    private func updateHover(at p: CGPoint) {
        guard Prefs.shared.smartDetect else {
            hoverCandidates = []
            return
        }
        let q = quartzPoint(p)
        guard let window = session.detector.window(at: q), let windowRect = viewRect(fromQuartz: window.frame) else {
            // 鼠标在桌面上：候选就是整块屏幕。
            hoverCandidates = [bounds]
            hoverLevel = 0
            hoverWindowFrame = nil
            return
        }
        if hoverWindowFrame != window.frame {
            hoverWindowFrame = window.frame
            hoverCandidates = [windowRect]
            hoverLevel = 0
        } else if let inner = hoverCandidates.first, hoverCandidates.count > 1, !inner.contains(p) {
            // 离开了当前最内层元素，先退回还包含鼠标的那几层，等新的查询结果。
            hoverCandidates = hoverCandidates.filter { $0.contains(p) }
            if hoverCandidates.isEmpty { hoverCandidates = [windowRect] }
            hoverLevel = 0
        }
        // 即使还在同一个元素里也要再查：里面可能有更小的子元素。
        session.detector.elements(at: q, in: window) { [weak self] _, rects in
            guard let self, self.phase == .hovering, self.hoverWindowFrame == window.frame else { return }
            let mouse = self.lastMouse
            // 结果对应的是发起查询时的位置；只保留仍然包含当前鼠标位置的那几层。
            var candidates = rects.compactMap { self.viewRect(fromQuartz: $0) }.filter { $0.contains(mouse) }
            candidates.append(windowRect)
            if candidates != self.hoverCandidates {
                let keepLevel = candidates.count == self.hoverCandidates.count
                self.hoverCandidates = candidates
                if !keepLevel { self.hoverLevel = 0 }
                self.refresh()
            }
        }
    }

    // MARK: - 鼠标

    /// 会话刚开始时窗口还没收到 mouseMoved，用当前鼠标位置初始化一次。
    func pointerMoved(toScreenPoint p: CGPoint) {
        let local = CGPoint(x: p.x - screenOrigin.x, y: p.y - screenOrigin.y)
        guard bounds.contains(local) else { return }
        lastMouse = local
        updateHover(at: local)
        updateCursor(at: local)
        refresh()
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        lastMouse = p
        if phase == .hovering { updateHover(at: p) }
        updateCursor(at: p)
        refresh()
    }

    override func scrollWheel(with event: NSEvent) {
        guard phase == .hovering, hoverCandidates.count > 1 else { return }
        scrollAccumulator += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
        let threshold: CGFloat = 12
        guard abs(scrollAccumulator) >= threshold else { return }
        // 向上滚扩大到外层，向下滚收缩到内层。
        hoverLevel = max(0, min(hoverCandidates.count - 1, hoverLevel + (scrollAccumulator > 0 ? 1 : -1)))
        scrollAccumulator = 0
        refresh()
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        lastMouse = p
        downPoint = p
        session.willSelect(in: self)

        if phase == .selected, let sel = selection {
            if let edges = handleHit(at: p, in: sel) {
                phase = .resizing
                resizeEdges = edges
                originalSelection = sel
                removeOCR()
            } else if sel.contains(p) {
                if event.clickCount == 2 {
                    session.perform(session.mode == .record ? .record : .copy, in: self)
                    return
                }
                phase = .moving
                originalSelection = sel
                removeOCR()
            } else {
                selection = nil
                removeOCR()
                phase = .drawing
            }
        } else {
            phase = .drawing
        }
        toolbarHost?.isHidden = true
        refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        lastMouse = p
        let dx = p.x - downPoint.x, dy = p.y - downPoint.y

        switch phase {
        case .drawing:
            if selection != nil || hypot(dx, dy) > 3 {
                let q = CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
                selection = CGRect(x: min(downPoint.x, q.x), y: min(downPoint.y, q.y),
                                   width: abs(q.x - downPoint.x), height: abs(q.y - downPoint.y)).snapped
            }
        case .moving:
            selection = originalSelection.offsetBy(dx: dx, dy: dy).snapped.clamped(to: bounds)
        case .resizing:
            var minX = originalSelection.minX, maxX = originalSelection.maxX
            var minY = originalSelection.minY, maxY = originalSelection.maxY
            if resizeEdges.contains(.left) { minX += dx }
            if resizeEdges.contains(.right) { maxX += dx }
            if resizeEdges.contains(.bottom) { minY += dy }
            if resizeEdges.contains(.top) { maxY += dy }
            selection = CGRect(x: min(minX, maxX), y: min(minY, maxY),
                               width: abs(maxX - minX), height: abs(maxY - minY))
                .intersection(bounds).snapped
        default:
            break
        }
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        switch phase {
        case .drawing:
            // 没有拖动就松手：接受当前高亮的窗口 / 元素。
            if selection == nil { selection = hoverRect?.snapped }
        case .hovering, .selected:
            return
        default:
            break
        }
        if let sel = selection, sel.width >= 4, sel.height >= 4 {
            phase = .selected
        } else {
            selection = nil
            phase = .hovering
        }
        refresh()
        updateCursor(at: lastMouse)
    }

    override func rightMouseDown(with event: NSEvent) {
        if selection != nil {
            reset()
            lastMouse = convert(event.locationInWindow, from: nil)
            updateHover(at: lastMouse)
            refresh()
        } else {
            session.finish()
        }
    }

    private func handlePoints(for r: CGRect) -> [(CGPoint, Edges)] {
        [
            (CGPoint(x: r.minX, y: r.minY), [.left, .bottom]), (CGPoint(x: r.midX, y: r.minY), [.bottom]),
            (CGPoint(x: r.maxX, y: r.minY), [.right, .bottom]), (CGPoint(x: r.maxX, y: r.midY), [.right]),
            (CGPoint(x: r.maxX, y: r.maxY), [.right, .top]), (CGPoint(x: r.midX, y: r.maxY), [.top]),
            (CGPoint(x: r.minX, y: r.maxY), [.left, .top]), (CGPoint(x: r.minX, y: r.midY), [.left]),
        ]
    }

    private func handleHit(at p: CGPoint, in r: CGRect) -> Edges? {
        handlePoints(for: r).first { hypot($0.0.x - p.x, $0.0.y - p.y) <= 9 }?.1
    }

    /// 框选时用普通箭头，不用十字；只有落在文字、手柄、选区内部时才换成对应的光标。
    private func updateCursor(at p: CGPoint) {
        guard phase == .selected, let sel = selection else {
            NSCursor.arrow.set()
            return
        }
        if let ocrView, ocrView.hitTest(p) != nil {
            NSCursor.iBeam.set()
        } else if let edges = handleHit(at: p, in: sel) {
            resizeCursor(for: edges).set()
        } else if sel.contains(p) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    private func resizeCursor(for edges: Edges) -> NSCursor {
        let position: NSCursor.FrameResizePosition
        switch edges {
        case [.left]: position = .left
        case [.right]: position = .right
        case [.top]: position = .top
        case [.bottom]: position = .bottom
        case [.left, .top]: position = .topLeft
        case [.right, .top]: position = .topRight
        case [.left, .bottom]: position = .bottomLeft
        default: position = .bottomRight
        }
        return .frameResize(position: position, directions: .all)
    }

    // MARK: - 键盘

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.isKeyWindow == true else { return false }
        return handleKey(event)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let command = event.modifierFlags.contains(.command)
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch Int(event.keyCode) {
        case kVK_Escape:
            session.finish()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard selection != nil else { return true }
            session.perform(session.mode == .record ? .record : .copy, in: self)
        case kVK_ANSI_C where command:
            if session.mode == .screenshot { session.perform(.copy, in: self) }
        case kVK_ANSI_T where command:
            if session.mode == .screenshot { session.perform(.pin, in: self) }
        case kVK_ANSI_S where command:
            if session.mode == .screenshot { session.perform(.save, in: self) }
        case kVK_ANSI_E where command:
            if session.mode == .screenshot { session.perform(.ocr, in: self) }
        case kVK_ANSI_A where command:
            if let ocrView {
                ocrView.selectAll()
            } else {
                session.willSelect(in: self)
                selection = bounds
                phase = .selected
                refresh()
            }
        case kVK_ANSI_Comma where command:
            session.finish(restoreFocus: false)
            SettingsWindowController.shared.show()
        case kVK_LeftArrow: nudge(dx: -step, dy: 0)
        case kVK_RightArrow: nudge(dx: step, dy: 0)
        case kVK_UpArrow: nudge(dx: 0, dy: step)
        case kVK_DownArrow: nudge(dx: 0, dy: -step)
        default:
            return false
        }
        return true
    }

    private func nudge(dx: CGFloat, dy: CGFloat) {
        guard phase == .selected, let sel = selection else { return }
        removeOCR()
        selection = sel.offsetBy(dx: dx, dy: dy).clamped(to: bounds)
        refresh()
    }

    #if DEBUG
    func debugSelect(_ rect: CGRect) {
        session.willSelect(in: self)
        removeOCR()
        selection = rect.clamped(to: bounds)
        phase = .selected
        refresh()
    }
    #endif

    // MARK: - 状态

    func reset() {
        selection = nil
        phase = .hovering
        hoverCandidates = []
        hoverWindowFrame = nil
        removeOCR()
        refresh()
    }

    func modeChanged() {
        if session.mode == .record { removeOCR() }
        refresh()
    }

    // MARK: - 文字识别

    /// 文字层打开时返回要复制的文字（选中的行，没选就是全部）。
    var ocrTextForCopy: String? {
        guard let ocrView, !ocrView.lines.isEmpty else { return nil }
        return ocrView.textForCopy
    }

    /// 选区一停下来就在后台开始识别，等按下 ⌘T 或 ⌘E 时结果多半已经有了。
    private var textPrefetch: (rect: CGRect, task: Task<[OCRLine], Never>)?
    private var prefetchDelay: DispatchWorkItem?
    private var prefetchRect: CGRect?

    private func schedulePrefetch() {
        guard phase == .selected, session.mode == .screenshot, let sel = selection else {
            prefetchDelay?.cancel()
            prefetchRect = nil
            return
        }
        // 这个选区已经识别过，或者已经排上了，就不用再排。
        guard textPrefetch?.rect != sel, prefetchRect != sel else { return }
        prefetchDelay?.cancel()
        prefetchRect = sel
        // 稍等一下再开始：用方向键连续微调选区时不必每一步都识别一次。
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.window?.isVisible == true, self.phase == .selected, self.selection == sel else { return }
            _ = self.textTask()
        }
        prefetchDelay = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// 当前选区的识别任务；已经在跑或者跑完的直接复用。
    func textTask() -> Task<[OCRLine], Never>? {
        guard let sel = selection else { return nil }
        if let textPrefetch, textPrefetch.rect == sel { return textPrefetch.task }
        guard let image = croppedImage() else { return nil }
        let task = Task.detached(priority: .userInitiated) { (try? await TextRecognizer.recognize(image)) ?? [] }
        textPrefetch = (sel, task)
        return task
    }

    private func removeOCR() {
        ocrView?.removeFromSuperview()
        ocrView = nil
    }

    func toggleOCR() {
        if ocrView != nil {
            removeOCR()
            refresh()
            return
        }
        guard !ocrBusy, let sel = selection, let task = textTask() else { return }
        ocrBusy = true
        refresh()
        Task { @MainActor in
            let lines = await task.value
            self.ocrBusy = false
            guard self.window?.isVisible == true, self.selection == sel, self.phase == .selected else {
                self.refresh()
                return
            }
            if lines.isEmpty {
                Toast.show("没有文字", symbol: "text.magnifyingglass")
            } else {
                let view = OCRLayerView(frame: sel)
                view.lines = lines
                if let toolbarHost = self.toolbarHost {
                    self.addSubview(view, positioned: .below, relativeTo: toolbarHost)
                } else {
                    self.addSubview(view)
                }
                self.ocrView = view
            }
            self.refresh()
        }
    }

    // MARK: - 绘制

    private func refresh() {
        schedulePrefetch()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let active = selection ?? (phase == .hovering ? hoverRect : nil)

        let dim = CGMutablePath()
        dim.addRect(bounds)
        if let active { dim.addRect(active) }
        dimLayer.path = dim

        if let active {
            borderLayer.isHidden = false
            borderLayer.lineWidth = selection == nil ? 3 : 2.5
            borderLayer.path = CGPath(rect: active, transform: nil)
        } else {
            borderLayer.isHidden = true
        }

        if let sel = selection, phase != .drawing {
            let handles = CGMutablePath()
            for (point, _) in handlePoints(for: sel) {
                handles.addEllipse(in: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9))
            }
            handleLayer.path = handles
            handleLayer.isHidden = false
        } else {
            handleLayer.isHidden = true
        }

        updateLoupe()
        updateToolbar()
    }

    private func updateLoupe() {
        let precise = phase == .hovering || phase == .drawing || phase == .resizing
        guard precise, bounds.contains(lastMouse), window?.isKeyWindow == true else {
            loupe.isHidden = true
            return
        }
        let s = shot.scale
        let px = Int(lastMouse.x * s), py = Int((bounds.height - lastMouse.y) * s)
        loupe.update(image: shot.image, pixelX: px, pixelY: py)
        var origin = CGPoint(x: lastMouse.x + 20, y: lastMouse.y - 20 - loupe.bounds.height)
        if origin.x + loupe.bounds.width > bounds.maxX - 4 { origin.x = lastMouse.x - 20 - loupe.bounds.width }
        if origin.y < 4 { origin.y = lastMouse.y + 20 }
        loupe.frame.origin = origin
        loupe.isHidden = false
    }

    private func updateToolbar() {
        guard phase == .selected, let sel = selection else {
            toolbarHost?.isHidden = true
            return
        }
        // 工具条的内容只取决于这三个值。它们没变时不重建 SwiftUI 视图、不重新量尺寸，
        // 鼠标每动一下只挪一下位置。
        let state = ToolbarState(mode: session.mode, ocrActive: ocrView != nil, ocrBusy: ocrBusy)
        let host: NSHostingView<CaptureToolbar>
        if let toolbarHost, state == toolbarState {
            host = toolbarHost
        } else {
            let root = CaptureToolbar(mode: state.mode, ocrActive: state.ocrActive, ocrBusy: state.ocrBusy) { [weak self] action in
                guard let self else { return }
                self.session.perform(action, in: self)
            }
            if let toolbarHost {
                host = toolbarHost
                host.rootView = root
            } else {
                host = NSHostingView(rootView: root)
                addSubview(host)
                toolbarHost = host
            }
            toolbarState = state
            toolbarSize = host.fittingSize
        }
        let size = toolbarSize
        // 优先放在选区右下角的外侧；放不下就放上方；再放不下就放进选区内部。
        var origin = CGPoint(x: sel.maxX - size.width + 4, y: sel.minY - size.height - 4)
        if origin.y < 4 { origin.y = sel.maxY + 4 }
        if origin.y + size.height > bounds.maxY - 4 { origin.y = sel.minY + 6 }
        origin.x = min(max(origin.x, 4), bounds.maxX - size.width - 4)
        host.frame = CGRect(origin: origin, size: size)
        host.isHidden = false
    }
}

/// 跟随鼠标的放大镜：放大显示鼠标周围的像素，下方显示像素坐标和颜色值。
/// 跟着鼠标的圆形放大镜，方便对准像素。
private final class LoupeLayer: CALayer {
    private let zoomLayer = CALayer()
    private let crossLayer = CAShapeLayer()
    private let span = 15          // 放大区域的边长（像素，奇数）
    private let side: CGFloat = 104

    /// 保留给调用方设置，放大镜里现在没有文字。
    var contentsScaleForText: CGFloat = 2

    override init() {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: side, height: side)
        anchorPoint = .zero
        shadowColor = NSColor.black.cgColor
        shadowOpacity = 0.3
        shadowRadius = 8
        shadowOffset = CGSize(width: 0, height: -2)

        zoomLayer.frame = bounds
        zoomLayer.magnificationFilter = .nearest
        zoomLayer.contentsGravity = .resize
        zoomLayer.cornerRadius = side / 2
        zoomLayer.masksToBounds = true
        zoomLayer.borderWidth = 2
        zoomLayer.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        addSublayer(zoomLayer)

        let cell = side / CGFloat(span)
        crossLayer.path = CGPath(rect: CGRect(x: (side - cell) / 2, y: (side - cell) / 2, width: cell, height: cell), transform: nil)
        crossLayer.fillColor = nil
        crossLayer.strokeColor = NSColor.white.cgColor
        crossLayer.lineWidth = 1
        crossLayer.shadowColor = NSColor.black.cgColor
        crossLayer.shadowOpacity = 0.9
        crossLayer.shadowRadius = 0.5
        crossLayer.shadowOffset = .zero
        addSublayer(crossLayer)
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(image: CGImage, pixelX: Int, pixelY: Int) {
        let half = span / 2
        let x = min(max(pixelX, half), image.width - half - 1)
        let y = min(max(pixelY, half), image.height - half - 1)
        zoomLayer.contents = image.cropping(to: CGRect(x: x - half, y: y - half, width: span, height: span))
    }
}
