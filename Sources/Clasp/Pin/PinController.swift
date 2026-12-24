import AppKit
import Carbon.HIToolbox

private final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// 一张贴在桌面上的图片：无边框浮动窗口，可拖动、滚轮缩放、识别文字。
final class PinController: NSObject, NSWindowDelegate {
    let image: CGImage
    private let baseSize: CGSize
    private var zoom: CGFloat = 1
    private let panel: PinPanel
    private let view: PinView
    private var ocrView: OCRLayerView?
    private var ocrBusy = false
    /// 截图时已经开始的识别；没有就自己识别。
    private var pendingText: Task<[OCRLine], Never>?
    /// 是否把识别出的每一行都标出来（⌘E 切换）。不标出来时文字照样可以选。
    private var textBoxesShown = false

    init(image: CGImage, baseSize: CGSize, frame: CGRect, text: Task<[OCRLine], Never>? = nil) {
        self.image = image
        self.baseSize = baseSize
        pendingText = text
        panel = PinPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        view = PinView(frame: CGRect(origin: .zero, size: frame.size), image: image)
        super.init()
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        view.controller = self
        view.autoresizingMask = [.width, .height]
        panel.contentView = view
    }

    func show() {
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(view)
        recognizeText()
    }

    func close(notifyManager: Bool = true) {
        panel.orderOut(nil)
        if notifyManager { PinManager.shared.remove(self) }
    }

    func windowDidBecomeKey(_ notification: Notification) { view.setFocused(true) }
    func windowDidResignKey(_ notification: Notification) { view.setFocused(false) }

    // MARK: - 操作

    /// 以 anchor（屏幕坐标，默认窗口中心）为不动点缩放。
    func zoom(by factor: CGFloat, anchor: CGPoint? = nil) {
        let newZoom = min(max(zoom * factor, 0.1), 8)
        guard newZoom != zoom else { return }
        let old = panel.frame
        let size = CGSize(width: max(16, baseSize.width * newZoom), height: max(16, baseSize.height * newZoom))
        let a = anchor ?? CGPoint(x: old.midX, y: old.midY)
        let fx = (a.x - old.minX) / old.width, fy = (a.y - old.minY) / old.height
        zoom = newZoom
        panel.setFrame(CGRect(x: a.x - size.width * fx, y: a.y - size.height * fy,
                              width: size.width, height: size.height), display: true)
        view.flashBadge("\(Int((zoom * 100).rounded()))%")
    }

    func nudge(dx: CGFloat, dy: CGFloat) {
        panel.setFrameOrigin(CGPoint(x: panel.frame.minX + dx, y: panel.frame.minY + dy))
    }

    @objc func resetZoom() { zoom(by: 1 / zoom) }

    @objc func copyContent() {
        if let ocrView, ocrView.hasSelection {
            ImageIO.copyToPasteboard(text: ocrView.textForCopy)
            Toast.show("已复制")
        } else {
            ImageIO.copyToPasteboard(image, scale: CGFloat(image.width) / baseSize.width)
            Toast.show("已复制")
        }
    }

    @objc func copyAllText() {
        guard let ocrView else { return }
        ImageIO.copyToPasteboard(text: ocrView.allText)
        Toast.show("已复制")
    }

    @objc func save() {
        ImageIO.saveWithToast(image)
    }

    /// 贴图一出现就在后台识别文字，之后鼠标移到文字上就能直接拖选。
    private func recognizeText() {
        guard ocrView == nil, !ocrBusy else { return }
        ocrBusy = true
        // 平时零点几秒就识别完；要重新编译模型时可能十几秒，这时给个提示，免得以为文字选不了。
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.ocrBusy, self.panel.isVisible else { return }
            self.view.showBadge("识别文字…")
        }
        Task { @MainActor in
            #if DEBUG
            let start = CFAbsoluteTimeGetCurrent()
            let prefetched = self.pendingText != nil
            defer { NSLog("TIMING pin text ready %.0f ms after pinning (prefetched=%d)", (CFAbsoluteTimeGetCurrent() - start) * 1000, prefetched ? 1 : 0) }
            #endif
            let lines: [OCRLine]
            if let pending = self.pendingText {
                lines = await pending.value
                self.pendingText = nil
            } else {
                lines = (try? await TextRecognizer.recognize(self.image)) ?? []
            }
            self.ocrBusy = false
            self.view.hideBadge()
            guard self.panel.isVisible, !lines.isEmpty else {
                self.textBoxesShown = false
                return
            }
            let layer = OCRLayerView(frame: self.view.bounds)
            layer.autoresizingMask = [.width, .height]
            layer.showsLineBoxes = self.textBoxesShown
            layer.managesCursor = true
            layer.lines = lines
            self.view.addSubview(layer)
            self.ocrView = layer
        }
    }

    /// ⌘E：把识别出的文字区域标出来 / 收起。
    @objc func toggleOCR() {
        if let ocrView {
            textBoxesShown.toggle()
            ocrView.showsLineBoxes = textBoxesShown
        } else if ocrBusy {
            textBoxesShown = true   // 还在识别，识别完直接标出来
        } else {
            Toast.show("没有文字", symbol: "text.magnifyingglass")
        }
    }

    /// Esc：有选中的文字时先取消选择，返回 true。
    func clearTextSelection() -> Bool {
        guard let ocrView, ocrView.hasSelection else { return false }
        ocrView.clearSelection()
        return true
    }

    @objc func selectAllText() { ocrView?.selectAll() }

    @objc private func setOpacity(_ sender: NSMenuItem) {
        panel.alphaValue = CGFloat(sender.tag) / 100
    }

    @objc private func closeFromMenu() { close() }
    @objc private func closeAllFromMenu() { PinManager.shared.closeAll() }

    #if DEBUG
    /// 自测用：识别出了几行、第一行文字在窗口坐标里的位置、选中了什么。
    var debugSummary: String {
        guard let ocrView else { return "ocr=none busy=\(ocrBusy) frame=\(NSStringFromRect(panel.frame))" }
        return "ocr=\(ocrView.lines.count) lines, key=\(panel.isKeyWindow), frame=\(NSStringFromRect(panel.frame)), "
            + "selected=[\(ocrView.hasSelection ? ocrView.textForCopy : "")], " + ocrView.debugLineRects
    }
    var debugWindow: NSWindow { panel }
    #endif

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, key: String = "") {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            menu.addItem(item)
        }
        add("复制", #selector(copyContent), key: "c")
        add("保存", #selector(save), key: "s")
        menu.addItem(.separator())
        add(textBoxesShown ? "隐藏文字区域" : "显示文字区域", #selector(toggleOCR), key: "e")
        if ocrView != nil { add("复制全部文字", #selector(copyAllText)) }
        menu.addItem(.separator())
        let opacity = NSMenuItem(title: "不透明度", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for value in [100, 80, 60, 40] {
            let item = NSMenuItem(title: "\(value)%", action: #selector(setOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = Int((panel.alphaValue * 100).rounded()) == value ? .on : .off
            sub.addItem(item)
        }
        opacity.submenu = sub
        menu.addItem(opacity)
        add("恢复原始大小", #selector(resetZoom), key: "0")
        menu.addItem(.separator())
        add("关闭", #selector(closeFromMenu), key: "w")
        add("关闭全部贴图", #selector(closeAllFromMenu))
        return menu
    }
}

final class PinView: NSView {
    weak var controller: PinController?
    private let image: CGImage
    private let badge = CATextLayer()
    private var badgeHide: DispatchWorkItem?

    init(frame: CGRect, image: CGImage) {
        self.image = image
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.contentsGravity = .resize
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor

        badge.fontSize = 11
        badge.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        badge.foregroundColor = NSColor.white.cgColor
        badge.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        badge.cornerRadius = 5
        badge.alignmentMode = .center
        badge.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        badge.isHidden = true
        layer?.addSublayer(badge)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.contents = image }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setFocused(_ focused: Bool) {
        layer?.borderWidth = focused ? 1.5 : 1
        layer?.borderColor = (focused ? NSColor.controlAccentColor : NSColor.white.withAlphaComponent(0.25)).cgColor
    }

    /// 左下角的小标签，一直显示到 hideBadge。
    func showBadge(_ text: String) {
        badgeHide?.cancel()
        let width = ceil((text as NSString).size(withAttributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
        ]).width) + 14
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        badge.string = text
        badge.frame = CGRect(x: 8, y: 8, width: max(46, width), height: 16)
        badge.isHidden = false
        CATransaction.commit()
    }

    func hideBadge() {
        badgeHide?.cancel()
        badge.isHidden = true
    }

    /// 标签显示一下就消失（缩放比例）。
    func flashBadge(_ text: String) {
        showBadge(text)
        let work = DispatchWorkItem { [weak self] in self?.badge.isHidden = true }
        badgeHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        if event.clickCount == 2 {
            controller?.close()
        } else {
            window?.performDrag(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = controller?.makeMenu() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        guard delta != 0 else { return }
        controller?.zoom(by: exp((event.hasPreciseScrollingDeltas ? 0.004 : 0.04) * delta), anchor: NSEvent.mouseLocation)
    }

    override func magnify(with event: NSEvent) {
        controller?.zoom(by: 1 + event.magnification, anchor: NSEvent.mouseLocation)
    }

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.isKeyWindow == true else { return false }
        return handleKey(event)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let controller else { return false }
        let command = event.modifierFlags.contains(.command)
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch Int(event.keyCode) {
        case kVK_Escape:
            if !controller.clearTextSelection() { controller.close() }
        case kVK_ANSI_W where command: controller.close()
        case kVK_ANSI_C where command: controller.copyContent()
        case kVK_ANSI_S where command: controller.save()
        case kVK_ANSI_E where command: controller.toggleOCR()
        case kVK_ANSI_A where command: controller.selectAllText()
        case kVK_ANSI_0 where command: controller.resetZoom()
        case kVK_ANSI_Equal where command: controller.zoom(by: 1.1)
        case kVK_ANSI_Minus where command: controller.zoom(by: 1 / 1.1)
        case kVK_LeftArrow: controller.nudge(dx: -step, dy: 0)
        case kVK_RightArrow: controller.nudge(dx: step, dy: 0)
        case kVK_UpArrow: controller.nudge(dx: 0, dy: step)
        case kVK_DownArrow: controller.nudge(dx: 0, dy: -step)
        default: return false
        }
        return true
    }
}
