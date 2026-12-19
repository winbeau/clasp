import AppKit
import ClipboardKit
import Combine
import HotkeyKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Prefs.shared
    private var store: HistoryStore!
    private var monitor: ClipboardMonitor!
    private var historyPanel: HistoryPanelController!
    private var statusItem: NSStatusItem!
    #if DEBUG
    /// 菜单栏图标所在窗口的位置，自检用。
    var statusItemFrame: CGRect? { statusItem?.button?.window?.frame }
    #endif
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = HistoryStore(directory: support.appendingPathComponent("Clasp/History", isDirectory: true),
                             maxItems: prefs.maxHistory)
        monitor = ClipboardMonitor(store: store)
        monitor.capturesText = prefs.capturesText
        monitor.capturesImages = prefs.capturesImages
        monitor.start()
        ImageIO.monitor = monitor

        historyPanel = HistoryPanelController(store: store, monitor: monitor)
        SettingsWindowController.shared.onClearHistory = { [weak self] in self?.store.clear(keepPinned: true) }
        RecordController.shared.onStateChange = { [weak self] in self?.updateStatusIcon() }

        setupMainMenu()
        setupStatusItem()
        TextRecognizer.prewarm()
        ScreenGrabber.prewarm()
        BackgroundCursor.enable()
        bindPrefs()
        applyHotkeys()
    }

    func applicationWillTerminate(_ notification: Notification) {
        PasteboardImage.resolvePending()
        store.flush()
    }

    /// 应用已在运行时再次从访达 / 启动台打开它：显示设置窗口。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return false
    }

    /// URL Scheme：`open clasp://screenshot`、`record`、`history`、`pin`、`settings`，
    /// 方便从终端、快捷指令或 Raycast 触发。
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "clasp" {
            #if DEBUG
            if DebugHarness.handle(url) { continue }
            #endif
            switch url.host {
            case "screenshot":
                if !ScriptedCapture.handle(url, mode: .screenshot) { run(.screenshot) }
            case "record":
                if !ScriptedCapture.handle(url, mode: .record) { run(.record) }
            case "history": historyPanel.show(anchor: nil)
            case "pin": run(.pinClipboard)
            case "settings": SettingsWindowController.shared.show()
            case "permissions": requestPermissions()
            default: break
            }
        }
    }

    /// 向系统申请还没拿到的权限。申请之后 Clasp 才会出现在「系统设置」对应的列表里，打开开关即可。
    private func requestPermissions() {
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        if !AXIsProcessTrusted() {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
    }

    // MARK: - 设置联动

    private func bindPrefs() {
        prefs.$maxHistory.dropFirst().sink { [weak self] in self?.store.maxItems = $0 }.store(in: &cancellables)
        prefs.$capturesText.dropFirst().sink { [weak self] in self?.monitor.capturesText = $0 }.store(in: &cancellables)
        prefs.$capturesImages.dropFirst().sink { [weak self] in self?.monitor.capturesImages = $0 }.store(in: &cancellables)
        // @Published 在赋值之前发通知，延后一拍再读取新值。
        prefs.$hotkeys.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.applyHotkeys() }
            .store(in: &cancellables)
    }

    private func applyHotkeys() {
        var conflicts = Set<HotkeyAction>()
        for action in HotkeyAction.allCases {
            let registered = HotkeyCenter.shared.register(action.rawValue, hotkey: prefs.hotkeys[action]) { [weak self] in
                self?.run(action)
            }
            if !registered { conflicts.insert(action) }
        }
        prefs.hotkeyConflicts = conflicts
    }

    private func run(_ action: HotkeyAction) {
        switch action {
        case .screenshot:
            historyPanel.hide()
            CaptureSession.toggle(mode: .screenshot)
        case .record:
            historyPanel.hide()
            CaptureSession.toggle(mode: .record)
        case .history:
            guard CaptureSession.current == nil else { return }
            historyPanel.toggle(anchor: nil)
        case .pinClipboard:
            PinManager.shared.pinClipboard()
        }
    }

    // MARK: - 菜单栏

    private func setupStatusItem() {
        // 新图标默认排在菜单栏最左边，图标多的时候会被刘海或折叠工具挡住。
        // 第一次启动时把位置定在电池图标左侧（数值是到屏幕右边缘的距离），之后用户拖到哪就记在哪。
        let autosaveName = "ClaspStatusItem"
        let positionKey = "NSStatusItem Preferred Position \(autosaveName)"
        if UserDefaults.standard.object(forKey: positionKey) == nil {
            UserDefaults.standard.set(260.0, forKey: positionKey)
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = autosaveName
        statusItem.isVisible = true
        updateStatusIcon()
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Clasp"
        }
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        if RecordController.shared.isBusy {
            let config = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            button.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "停止录屏")?
                .withSymbolConfiguration(config)
            button.toolTip = "点击停止录屏"
        } else {
            let image = NSImage(systemSymbolName: "paperclip", accessibilityDescription: "Clasp")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Clasp"
        }
    }

    @objc private func statusItemClicked() {
        if RecordController.shared.isRecording {
            RecordController.shared.stop()
            return
        }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            statusItem.menu = makeStatusMenu()
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            let anchor = statusItem.button?.window?.frame
            historyPanel.toggle(anchor: anchor)
        }
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ selector: Selector, hotkey: HotkeyAction? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            item.target = self
            if let hotkey, let key = prefs.hotkeys[hotkey] {
                // 只有单字符键名能作为菜单的快捷键提示显示。
                let name = key.displayString.trimmingCharacters(in: CharacterSet(charactersIn: "⌃⌥⇧⌘"))
                if name.count == 1 {
                    item.keyEquivalent = name.lowercased()
                    item.keyEquivalentModifierMask = key.modifierFlags
                }
            }
            menu.addItem(item)
            return item
        }
        _ = add("截图", #selector(menuScreenshot), hotkey: .screenshot)
        _ = add("录屏", #selector(menuRecord), hotkey: .record)
        _ = add("贴出剪贴板", #selector(menuPinClipboard), hotkey: .pinClipboard)
        _ = add("剪贴板历史", #selector(menuHistory), hotkey: .history)
        menu.addItem(.separator())
        let pause = add(monitor.isPaused ? "继续记录" : "暂停记录", #selector(menuTogglePause))
        pause.state = monitor.isPaused ? .on : .off
        if PinManager.shared.count > 0 {
            _ = add("关闭全部贴图", #selector(menuCloseAllPins))
        }
        menu.addItem(.separator())
        let settings = add("设置…", #selector(menuSettings))
        settings.keyEquivalent = ","
        let quit = add("退出 Clasp", #selector(menuQuit))
        quit.keyEquivalent = "q"
        return menu
    }

    @objc private func menuScreenshot() {
        // 等菜单收起再截，否则菜单会被截进画面。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.run(.screenshot) }
    }

    @objc private func menuRecord() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.run(.record) }
    }

    @objc private func menuPinClipboard() { run(.pinClipboard) }
    @objc private func menuHistory() { historyPanel.show(anchor: statusItem.button?.window?.frame) }
    @objc private func menuTogglePause() { monitor.isPaused.toggle() }
    @objc private func menuCloseAllPins() { PinManager.shared.closeAll() }
    @objc private func menuSettings() { SettingsWindowController.shared.show() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    /// 菜单栏应用没有可见的主菜单，但设置窗口里的 ⌘, ⌘Q ⌘W 和文本框的 ⌘C ⌘V ⌘A 都靠它分发。
    private func setupMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settings = NSMenuItem(title: "设置…", action: #selector(menuSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "退出 Clasp", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(NSMenuItem(title: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}
