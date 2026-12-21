import AppKit
import SwiftUI

/// 鼠标悬停的通知。SwiftUI 自带的 onHover 在不是当前窗口的面板里不一定触发
/// （录屏控制条、贴图都是不抢焦点的面板），这里用始终有效的跟踪区域。
private struct HoverTracker: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> HoverTrackingView {
        let view = HoverTrackingView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: HoverTrackingView, context: Context) {
        view.onChange = onChange
    }
}

final class HoverTrackingView: NSView {
    var onChange: (Bool) -> Void = { _ in }
    private(set) var isInside = false
    private weak var observedClipView: NSClipView?
    #if DEBUG
    /// 自测用：假装鼠标在窗口里的这个位置。
    static var debugMouseInWindow: NSPoint?
    #endif

    private func set(_ inside: Bool) {
        guard inside != isInside else { return }
        isInside = inside
        onChange(inside)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        // 不用 .inVisibleRect：SwiftUI 里的视图不裁剪，放进滚动视图后 visibleRect 是整个可视区域，
        // 那样每一行的跟踪范围都会盖住整个列表。
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        observeScrolling()
    }

    override func mouseEntered(with event: NSEvent) { set(mouseIsInside()) }
    override func mouseExited(with event: NSEvent) { set(false) }
    // 只用来跟踪，点击交给上面的 SwiftUI 内容。
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { set(false) }
        observeScrolling()
    }

    /// 鼠标是不是真的在这个视图上：在自己的范围里，并且没有滚出所在滚动视图的可视区域。
    private func mouseIsInside() -> Bool {
        guard let window, !isHiddenOrHasHiddenAncestor, !visibleRect.isEmpty else { return false }
        var mouse = window.mouseLocationOutsideOfEventStream
        #if DEBUG
        if let override = Self.debugMouseInWindow { mouse = override }
        #endif
        guard bounds.insetBy(dx: -0.5, dy: -0.5).contains(convert(mouse, from: nil)) else { return false }
        if let clipView = observedClipView, !clipView.bounds.contains(clipView.convert(mouse, from: nil)) { return false }
        return true
    }

    /// 内容滚动时系统不会补发进出事件：行从鼠标下面滑走了，却还以为鼠标在自己上面，底色就一直留着。
    /// 所以跟着所在滚动视图的位置变化，自己重新判断一次。
    private func observeScrolling() {
        let clipView = window == nil ? nil : enclosingScrollView?.contentView
        guard clipView !== observedClipView else { return }
        if let observedClipView {
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: observedClipView)
        }
        observedClipView = clipView
        guard let clipView else { return }
        clipView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                                               name: NSView.boundsDidChangeNotification, object: clipView)
    }

    @objc private func scrolled() { set(mouseIsInside()) }

    #if DEBUG
    func debugForceInside() { set(true) }
    #endif
}

extension View {
    /// 鼠标进出这个视图时回调，窗口不是当前窗口时也有效。
    func trackHover(_ onChange: @escaping (Bool) -> Void) -> some View {
        background(HoverTracker(onChange: onChange))
    }
}

/// 按下时略微缩小、变暗，给自绘按钮一个按压反馈。
struct PressFeedbackStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
