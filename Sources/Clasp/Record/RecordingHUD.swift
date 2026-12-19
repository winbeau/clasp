import AppKit
import SwiftUI

/// 录屏期间显示的两个窗口：录制区域外圈的红框，和带计时与停止按钮的玻璃控制条。
/// 两个窗口都会从录制内容里排除。
final class RecordingHUD {
    private let borderWindow: NSWindow
    private let controlPanel: NSPanel
    private let model = RecordingHUDModel()

    var windowNumbers: [Int] { [borderWindow.windowNumber, controlPanel.windowNumber] }

    init(region: CGRect, screen: NSScreen, onStop: @escaping () -> Void) {
        let borderFrame = region.insetBy(dx: -4, dy: -4)
        borderWindow = NSWindow(contentRect: borderFrame, styleMask: .borderless, backing: .buffered, defer: false)
        borderWindow.isReleasedWhenClosed = false
        borderWindow.isOpaque = false
        borderWindow.backgroundColor = .clear
        borderWindow.hasShadow = false
        borderWindow.ignoresMouseEvents = true
        borderWindow.level = .statusBar
        borderWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        borderWindow.contentView = RecordingBorderView(frame: CGRect(origin: .zero, size: borderFrame.size))

        let host = NSHostingView(rootView: RecordingBar(model: model, onStop: onStop))
        let size = host.fittingSize
        let visible = screen.visibleFrame
        // 优先放在区域正下方；放不下放上方；再放不下就放进区域内部底端。
        var origin = CGPoint(x: region.midX - size.width / 2, y: region.minY - size.height - 6)
        if origin.y < visible.minY { origin.y = region.maxY + 6 }
        if origin.y + size.height > visible.maxY { origin.y = region.minY + 10 }
        origin.x = min(max(origin.x, visible.minX + 4), visible.maxX - size.width - 4)

        controlPanel = NSPanel(contentRect: CGRect(origin: origin, size: size),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        controlPanel.isReleasedWhenClosed = false
        controlPanel.isOpaque = false
        controlPanel.backgroundColor = .clear
        controlPanel.hasShadow = false
        controlPanel.level = .statusBar
        controlPanel.hidesOnDeactivate = false
        controlPanel.isMovableByWindowBackground = true
        controlPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        controlPanel.contentView = host
    }

    func show() {
        borderWindow.orderFrontRegardless()
        controlPanel.orderFrontRegardless()
    }

    func markStarted() {
        model.startDate = Date()
    }

    func close() {
        borderWindow.orderOut(nil)
        controlPanel.orderOut(nil)
    }
}

final class RecordingHUDModel: ObservableObject {
    @Published var startDate: Date?
}

private final class RecordingBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 3, yRadius: 3)
        path.lineWidth = 3
        NSColor.systemRed.setStroke()
        path.stroke()
    }
}

private struct RecordingBar: View {
    @ObservedObject var model: RecordingHUDModel
    let onStop: () -> Void
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(.red)
                .frame(width: 9, height: 9)
                .opacity(pulse ? 0.35 : 1)
                .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                .onAppear { pulse = true }

            Group {
                if let start = model.startDate {
                    Text(timerInterval: start...Date.distantFuture, countsDown: false)
                } else {
                    Text("准备中…")
                }
            }
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .frame(minWidth: 52, alignment: .leading)

            // 这个面板不会成为当前窗口，系统的按钮样式在非当前窗口里会被画成灰色，
            // 所以停止按钮自己画：红色胶囊加白色方块，任何时候都是这个样子。
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(.white)
                    .frame(width: 9, height: 9)
                Text("停止")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 13)
            .frame(height: 28)
            .background(
                Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.33, blue: 0.29), Color(red: 0.92, green: 0.2, blue: 0.18)],
                                              startPoint: .top, endPoint: .bottom))
            )
            .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.5))
            .shadow(color: Color(red: 0.92, green: 0.2, blue: 0.18).opacity(0.45), radius: 5, y: 2)
            .opacity(model.startDate == nil ? 0.5 : 1)
            .contentShape(Capsule())
            .onTapGesture { if model.startDate != nil { onStop() } }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("停止录制")
            .help("停止录制（也可以再按一次录屏快捷键）")
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: .capsule)
        .padding(6)
    }
}
