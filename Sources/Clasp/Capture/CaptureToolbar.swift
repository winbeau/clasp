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
                    tool("text.viewfinder", help: "识别文字  ⌘E", action: .ocr, active: ocrActive)
                }
                tool("pin", help: "贴到桌面  ⌘T", action: .pin)
                tool("arrow.down.to.line", help: "保存  ⌘S", action: .save)
                tool("xmark", help: "取消  Esc", action: .cancel)
                primary(ocrActive ? "复制文字" : "复制", tint: .accentColor, help: "复制  ⌘C", action: .copy)

            case .record:
                tool("xmark", help: "取消  Esc", action: .cancel)
                primary("录制", tint: .red, help: "开始录制  ↩", action: .record)
            }
        }
        .padding(5)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(4)
    }

    private func tool(_ symbol: String, help: String, action: CaptureAction, active: Bool = false) -> some View {
        Button { onAction(action) } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .frame(width: 32, height: 30)
                .background(active ? Color.accentColor.opacity(0.16) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func primary(_ title: String, tint: Color, help: String, action: CaptureAction) -> some View {
        Button { onAction(action) } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(tint.gradient, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .padding(.leading, 4)
        .help(help)
    }
}
