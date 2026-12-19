import AppKit

enum CaptureMode {
    case screenshot, record
}

enum CaptureAction {
    case copy, pin, save, ocr, record, cancel
}

/// 一次框选会话：先把所有屏幕冻结成静态画面，再在每块屏幕上盖一个遮罩窗口供框选。
final class CaptureSession {
    private(set) static var current: CaptureSession?
    private static var starting = false

    private(set) var mode: CaptureMode
    let shots: [ScreenShot]
    let detector = WindowDetector()
    private var windows: [OverlayWindow] = []
    private let previousApp: NSRunningApplication?

    /// 快捷键入口。会话进行中再按同一个键取消，按另一个键切换模式。
    static func toggle(mode: CaptureMode) {
        if mode == .record, RecordController.shared.isBusy {
            RecordController.shared.stop()
            return
        }
        if let current {
            if current.mode == mode { current.finish() } else { current.setMode(mode) }
            return
        }
        guard !starting else { return }
        guard ScreenGrabber.requestPermission() else {
            Toast.show(ScreenGrabber.permissionHint, symbol: "lock.shield")
            return
        }
        starting = true
        let previous = NSWorkspace.shared.frontmostApplication
        Task { @MainActor in
            defer { starting = false }
            do {
                let shots = try await ScreenGrabber.grabAll()
                guard !shots.isEmpty else { return }
                let session = CaptureSession(mode: mode, shots: shots, previousApp: previous)
                current = session
                session.present()
            } catch {
                Toast.show("截屏失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
            }
        }
    }

    private init(mode: CaptureMode, shots: [ScreenShot], previousApp: NSRunningApplication?) {
        self.mode = mode
        self.shots = shots
        self.previousApp = previousApp
    }

    private func present() {
        detector.snapshot()
        for shot in shots {
            let window = OverlayWindow(shot: shot, session: self)
            windows.append(window)
            window.orderFrontRegardless()
        }
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let keyWindow = windows.first { NSMouseInRect(mouse, $0.frame, false) } ?? windows.first
        keyWindow?.makeKeyAndOrderFront(nil)
        keyWindow?.makeFirstResponder(keyWindow?.overlayView)
        keyWindow?.overlayView.pointerMoved(toScreenPoint: mouse)
    }

    func setMode(_ mode: CaptureMode) {
        self.mode = mode
        windows.forEach { $0.overlayView.modeChanged() }
    }

    /// 某块屏幕开始框选时，清掉其他屏幕上的选区。
    func willSelect(in view: OverlayView) {
        for window in windows where window.overlayView !== view {
            window.overlayView.reset()
        }
        if view.window?.isKeyWindow == false {
            view.window?.makeKeyAndOrderFront(nil)
            view.window?.makeFirstResponder(view)
        }
    }

    func finish(restoreFocus: Bool = true) {
        guard CaptureSession.current === self else { return }
        CaptureSession.current = nil
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        NSCursor.arrow.set()
        if restoreFocus, let previousApp, previousApp != .current {
            previousApp.activate()
        }
    }

    /// 按设置里的格式存进保存文件夹。
    static func save(_ image: CGImage) {
        let format = Prefs.shared.imageFormat
        let url = Prefs.shared.outputURL(ext: format)
        do {
            guard let data = ImageIO.data(image, format: format) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: url, options: .atomic)
            Toast.show("已保存到 \(url.deletingLastPathComponent().lastPathComponent)", symbol: "square.and.arrow.down.fill")
        } catch {
            Toast.show("保存失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
        }
    }

    func perform(_ action: CaptureAction, in view: OverlayView) {
        switch action {
        case .cancel:
            finish()

        case .ocr:
            view.toggleOCR()

        case .copy:
            if let text = view.ocrTextForCopy {
                ImageIO.copyToPasteboard(text: text)
                finish()
                Toast.show("已复制文字")
            } else if let image = view.croppedImage() {
                ImageIO.copyToPasteboard(image, scale: view.shot.scale)
                finish()
                Toast.show("已复制截图")
            }

        case .pin:
            guard let image = view.croppedImage(), let frame = view.selectionOnScreen else { return }
            let scale = view.shot.scale
            finish(restoreFocus: false)
            PinManager.shared.pin(image: image, scale: scale, at: frame)

        case .save:
            guard let image = view.croppedImage() else { return }
            finish()
            CaptureSession.save(image)

        case .record:
            guard let frame = view.selectionOnScreen else { return }
            let screen = view.shot.screen
            finish()
            RecordController.shared.start(screen: screen, rect: frame)
        }
    }
}

#if DEBUG
extension CaptureSession {
    /// 用合成画面开始一次框选，不需要屏幕录制权限。
    static func debugBegin(mode: CaptureMode) {
        guard current == nil else { return }
        let shots = NSScreen.screens.compactMap { screen in
            DebugHarness.syntheticScreen(for: screen).map { ScreenShot(screen: screen, image: $0) }
        }
        let session = CaptureSession(mode: mode, shots: shots, previousApp: NSWorkspace.shared.frontmostApplication)
        current = session
        session.present()
    }

    var debugKeyView: OverlayView? {
        (windows.first { $0.isKeyWindow } ?? windows.first)?.overlayView
    }
}
#endif

final class OverlayWindow: NSWindow {
    let overlayView: OverlayView

    init(shot: ScreenShot, session: CaptureSession) {
        overlayView = OverlayView(shot: shot, session: session)
        super.init(contentRect: shot.screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .screenSaver
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = overlayView
        setFrame(shot.screen.frame, display: true)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
