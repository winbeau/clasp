import SwiftUI

/// 选区旁边的玻璃工具条。
struct CaptureToolbar: View {
    let mode: CaptureMode
    let ocrActive: Bool
    let ocrBusy: Bool
    let onAction: (CaptureAction) -> Void

    var body: some View {
        HStack(spacing: 4) {
            switch mode {
            case .screenshot:
                if ocrBusy {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 30, height: 28)
                } else {
                    tool("text.viewfinder", help: "文字识别  ⌘E", action: .ocr, active: ocrActive)
                }
                tool("pin", help: "贴到桌面  ⌘T", action: .pin)
                tool("square.and.arrow.down", help: "保存  ⌘S", action: .save)
                Divider().frame(height: 18).padding(.horizontal, 2)
                tool("xmark", help: "取消  Esc", action: .cancel)
                Button { onAction(.copy) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: ocrActive ? "text.badge.checkmark" : "doc.on.doc")
                        Text(ocrActive ? "复制文字" : "复制")
                        Text("⌘C").opacity(0.7)
                    }
                    .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .help("复制并结束  ⌘C 或 ↩")

            case .record:
                tool("xmark", help: "取消  Esc", action: .cancel)
                Button { onAction(.record) } label: {
                    Label("开始录制", systemImage: "record.circle")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(.red)
                .help("开始录制  ↩")
            }
        }
        .padding(6)
        .glassEffect(.regular, in: .capsule)
        .padding(4)
    }

    private func tool(_ symbol: String, help: String, action: CaptureAction, active: Bool = false) -> some View {
        Button { onAction(action) } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 28)
                .background(active ? Color.accentColor.opacity(0.3) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
