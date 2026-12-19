import AppKit
import Carbon.HIToolbox
import ClipboardKit
import SwiftUI

private final class HistoryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// 剪贴板历史的玻璃浮窗。面板是不激活应用的 NSPanel：它能拿到键盘输入，但前台应用不变，
/// 所以选中一条之后直接向前台应用发 ⌘V 就能粘贴进去。
final class HistoryPanelController: NSObject, NSWindowDelegate {
    private let store: HistoryStore
    private let monitor: ClipboardMonitor
    private let panel: HistoryPanel
    private let model: HistoryViewModel
    private var keyMonitor: Any?

    static let size = CGSize(width: 420, height: 460)
    static let cornerRadius: CGFloat = 26
    /// 玻璃面板四周留给投影的透明余量。
    static let margin: CGFloat = 40

    init(store: HistoryStore, monitor: ClipboardMonitor) {
        self.store = store
        self.monitor = monitor
        model = HistoryViewModel(store: store)
        panel = HistoryPanel(contentRect: CGRect(origin: .zero, size: HistoryPanelController.size)
                                .insetBy(dx: -HistoryPanelController.margin, dy: -HistoryPanelController.margin),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()

        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false   // 玻璃自带投影
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.delegate = self

        let glass = NSGlassEffectView()
        glass.cornerRadius = HistoryPanelController.cornerRadius
        let host = NSHostingView(rootView: HistoryView(model: model, store: store))
        glass.contentView = host
        // 玻璃自己带一圈柔和的投影。窗口和玻璃一样大的话，投影会被窗口边缘切成方角，
        // 所以窗口四周各留出一圈透明的余量。
        let margin = HistoryPanelController.margin
        let container = NSView(frame: CGRect(origin: .zero, size: HistoryPanelController.size).insetBy(dx: -margin, dy: -margin))
        glass.frame = CGRect(origin: CGPoint(x: margin, y: margin), size: HistoryPanelController.size)
        container.addSubview(glass)
        panel.contentView = container

        model.onPaste = { [weak self] item in self?.paste(item) }
        model.onCopy = { [weak self] item in
            self?.monitor.copy(item)
            self?.hide()
            Toast.show("已复制")
        }
        model.onPin = { [weak self] item in self?.pin(item) }
        model.onClose = { [weak self] in self?.hide() }
        model.onSettings = { [weak self] in
            self?.hide()
            SettingsWindowController.shared.show()
        }
    }

    var isVisible: Bool { panel.isVisible }

    /// anchor 是菜单栏图标在屏幕上的位置；为 nil 时显示在鼠标所在屏幕的中上部。
    func toggle(anchor: CGRect?) {
        if panel.isVisible { hide() } else { show(anchor: anchor) }
    }

    func show(anchor: CGRect?) {
        let size = HistoryPanelController.size
        var origin: CGPoint
        let screen: NSScreen?
        if let anchor {
            screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
            origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 8)
        } else {
            screen = NSScreen.underMouse
            let visible = screen?.visibleFrame ?? .zero
            origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + visible.height * 0.06)
        }
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 4)
        }
        model.reset()
        panel.setFrame(CGRect(origin: origin, size: size).insetBy(dx: -HistoryPanelController.margin, dy: -HistoryPanelController.margin), display: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func hide() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel.orderOut(nil)
        store.releaseSearchCache()
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    // MARK: - 动作

    private func paste(_ item: ClipItem) {
        monitor.copy(item)
        hide()
        if Prefs.shared.autoPaste, Paster.isTrusted {
            // 等面板让出键盘焦点后再发 ⌘V。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { Paster.paste() }
        } else {
            Toast.show("已复制")
        }
    }

    private func pin(_ item: ClipItem) {
        hide()
        switch item.kind {
        case .image:
            guard let url = store.imageURL(for: item),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
            PinManager.shared.pin(image: image, scale: NSScreen.underMouse?.backingScaleFactor ?? 2)
        case .text:
            guard let text = item.text, let (image, scale) = PinManager.render(text: text) else { return }
            PinManager.shared.pin(image: image, scale: scale)
        }
    }

    // MARK: - 键盘

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        // 输入法正在组字时，回车、方向键都归输入法。
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }

        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let command = flags == .command
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.move(1)
        case kVK_UpArrow: model.move(-1)
        case kVK_ANSI_N where flags == .control: model.move(1)
        case kVK_ANSI_P where flags == .control: model.move(-1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let item = model.selected { paste(item) }
        case kVK_Escape:
            if model.query.isEmpty { hide() } else { model.query = "" }
        case kVK_Tab:
            model.move(flags.contains(.shift) ? -1 : 1)
        case kVK_Delete where command:
            model.deleteSelected()
        case kVK_ANSI_T where command:
            if let item = model.selected { pin(item) }
        case kVK_ANSI_P where command:
            if let item = model.selected { store.togglePin(item.id) }
        case kVK_ANSI_Comma where command:
            model.onSettings()
        default:
            return false
        }
        return true
    }
}

/// 向前台应用模拟一次 ⌘V。需要辅助功能权限。
enum Paster {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func paste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgSessionEventTap)
        up?.post(tap: .cgSessionEventTap)
    }
}
