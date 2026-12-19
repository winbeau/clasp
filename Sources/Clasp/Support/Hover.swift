import AppKit
import SwiftUI

/// 鼠标悬停的通知。SwiftUI 自带的 onHover 在不是当前窗口的面板里不一定触发
/// （录屏控制条、贴图都是不抢焦点的面板），这里用始终有效的跟踪区域。
private struct HoverTracker: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onChange = onChange
    }

    final class TrackingView: NSView {
        var onChange: (Bool) -> Void = { _ in }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                           owner: self))
        }

        override func mouseEntered(with event: NSEvent) { onChange(true) }
        override func mouseExited(with event: NSEvent) { onChange(false) }
        // 只用来跟踪，点击交给上面的 SwiftUI 内容。
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { onChange(false) }
        }
    }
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
