import SwiftUI

/// 选区旁边的玻璃工具条：几个图标加一个主按钮，快捷键放在悬停提示里。
struct CaptureToolbar: View {
    let mode: CaptureMode
    let ocrActive: Bool
    let ocrBusy: Bool
    let onAction: (CaptureAction) -> Void

    var body: some View {
        HStack(spacing: 2) {
            switch mode {
            case .screenshot:
                if ocrBusy {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 32, height: 30)
                } else {
                    ToolButton(symbol: "text.viewfinder", help: "识别文字  ⌘E", active: ocrActive) { onAction(.ocr) }
                }
                ToolButton(symbol: "pin", help: "贴到桌面  ⌘T") { onAction(.pin) }
                ToolButton(symbol: "arrow.down.to.line", help: "保存  ⌘S") { onAction(.save) }
                ToolButton(symbol: "xmark", help: "取消  Esc") { onAction(.cancel) }
                PrimaryButton(title: ocrActive ? "复制文字" : "复制", tint: .accentColor, help: "复制  ⌘C") { onAction(.copy) }

            case .record:
                ToolButton(symbol: "xmark", help: "取消  Esc") { onAction(.cancel) }
                PrimaryButton(title: "录制", tint: .red, help: "开始录制  ↩") { onAction(.record) }
            }
        }
        .padding(5)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(4)
    }
}

/// 工具条上的图标按钮：悬停时浮出一块底色。
private struct ToolButton: View {
    let symbol: String
    let help: String
    var active = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .frame(width: 32, height: 30)
                .background(background, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(PressFeedbackStyle())
        .trackHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(help)
    }

    private var background: Color {
        if active { return Color.accentColor.opacity(hovering ? 0.26 : 0.16) }
        return Color.primary.opacity(hovering ? 0.12 : 0)
    }
}

/// 工具条右端的主按钮：悬停时变亮并稍微放大。
private struct PrimaryButton: View {
    let title: String
    let tint: Color
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(tint.gradient, in: .capsule)
                .brightness(hovering ? 0.08 : 0)
                .shadow(color: tint.opacity(hovering ? 0.45 : 0), radius: 6, y: 1)
                .contentShape(.capsule)
        }
        .buttonStyle(PressFeedbackStyle())
        .scaleEffect(hovering ? 1.03 : 1)
        .trackHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .padding(.leading, 4)
        .help(help)
    }
}
