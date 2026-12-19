import AppKit
import ClipboardKit
import Combine
import SwiftUI

final class HistoryViewModel: ObservableObject {
    @Published var query = "" { didSet { recompute(items: store.items) } }
    /// 当前显示的条目。只在查询或历史变化时重新过滤一次，界面重绘、按方向键都直接用这份结果。
    @Published private(set) var visible: [ClipItem] = []
    @Published var selectedID: UUID?
    /// 每次打开面板加一，用来让搜索框重新获得焦点。
    @Published var focusToken = 0

    let store: HistoryStore
    var onPaste: (ClipItem) -> Void = { _ in }
    var onCopy: (ClipItem) -> Void = { _ in }
    var onPin: (ClipItem) -> Void = { _ in }
    var onClose: () -> Void = {}
    var onSettings: () -> Void = {}
    private var storeObserver: AnyCancellable?

    init(store: HistoryStore) {
        self.store = store
        visible = store.items
        // $items 在赋值之前发出新值，所以用收到的这份，而不是读 store.items。
        storeObserver = store.$items.sink { [weak self] items in self?.recompute(items: items) }
    }

    var selected: ClipItem? {
        guard let selectedID else { return nil }
        return visible.first { $0.id == selectedID }
    }

    func reset() {
        if query.isEmpty { recompute(items: store.items) } else { query = "" }
        selectedID = visible.first?.id
        focusToken += 1
    }

    func move(_ delta: Int) {
        guard !visible.isEmpty else { return }
        let index = visible.firstIndex { $0.id == selectedID } ?? -1
        selectedID = visible[min(max(index + delta, 0), visible.count - 1)].id
    }

    func deleteSelected() {
        let items = visible
        guard let index = items.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = items.count > 1 ? items[index == items.count - 1 ? index - 1 : index + 1].id : nil
        store.remove(items[index].id)
        selectedID = next
    }

    private func recompute(items: [ClipItem]) {
        visible = store.filter(items, query: query)
        if !visible.contains(where: { $0.id == selectedID }) { selectedID = visible.first?.id }
    }
}

struct HistoryView: View {
    @ObservedObject var model: HistoryViewModel
    /// 列表内容来自 model.visible，这里只用 store 取图片路径和执行操作，不需要订阅它。
    let store: HistoryStore
    @FocusState private var searchFocused: Bool
    @State private var confirmClear = false
    @State private var moreHovering = false

    var body: some View {
        let items = model.visible
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            if items.isEmpty {
                emptyState
            } else {
                list(items)
            }
        }
        .frame(width: HistoryPanelController.size.width, height: HistoryPanelController.size.height)
        // 滚动区域边缘的系统模糊是矩形的，会从面板的圆角外面露出来，所以关掉并按圆角裁剪。
        .clipShape(.rect(cornerRadius: HistoryPanelController.cornerRadius, style: .continuous))
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { searchFocused = true }
        .confirmationDialog("清空历史？", isPresented: $confirmClear) {
            Button("清空", role: .destructive) { store.clear(keepPinned: true) }
        } message: {
            Text("置顶的会保留")
        }
    }

    /// 一行：搜索框和「更多」。
    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("搜索", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .focused($searchFocused)
            Menu {
                Button("清空历史…") { confirmClear = true }
                Button("设置…") { model.onSettings() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Color.primary.opacity(moreHovering ? 0.1 : 0), in: .circle)
                    .contentShape(.circle)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .foregroundStyle(moreHovering ? .primary : .secondary)
            .fixedSize()
            .trackHover { moreHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: moreHovering)
        }
        .padding(.leading, 18)
        .padding(.trailing, 12)
        .frame(height: 52)
    }

    private var emptyState: some View {
        Text(model.query.isEmpty ? "还没有内容" : "没有结果")
            .font(.system(size: 13))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ items: [ClipItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(items) { item in
                        HistoryRow(item: item, selected: item.id == model.selectedID,
                                   imageURL: store.imageURL(for: item))
                            .id(item.id)
                            .onTapGesture { model.onPaste(item) }
                            .contextMenu {
                                Button("粘贴") { model.onPaste(item) }
                                Button("复制") { model.onCopy(item) }
                                Button("贴到桌面") { model.onPin(item) }
                                Divider()
                                Button(item.isPinned ? "取消置顶" : "置顶") { store.togglePin(item.id) }
                                Button("删除", role: .destructive) { store.remove(item.id) }
                            }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.never)
            .scrollEdgeEffectHidden(true, for: .all)
            .onChange(of: model.selectedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }
}

/// 文本一条占一细行；图片是一条略高的缩略图。
private struct HistoryRow: View {
    let item: ClipItem
    let selected: Bool
    let imageURL: URL?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            AppIconView(bundleID: item.sourceBundleID)
            content
            Spacer(minLength: 6)
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .opacity(0.7)
            }
            Text(RelativeTime.string(for: item.date))
                .font(.system(size: 11))
                .monospacedDigit()
                .opacity(selected ? 0.8 : 0.45)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(hovering ? 1 : 0.92) : Color.primary.opacity(hovering ? 0.08 : 0))
        )
        .contentShape(.rect)
        .trackHover { hovering = $0 }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .text:
            Text(preview)
                .font(.system(size: 13))
                .lineLimit(1)
                .truncationMode(.tail)
        case .image:
            ThumbnailView(url: imageURL)
                .frame(maxWidth: min(220, max(36, CGFloat(item.pixelWidth) / 2)),
                       maxHeight: min(46, max(22, CGFloat(item.pixelHeight) / 2)), alignment: .leading)
                .padding(.vertical, 5)
        }
    }

    /// 多行文本压成一行显示。
    private var preview: String {
        (item.text ?? "").prefix(300)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

private struct ThumbnailView: View {
    let url: URL?
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
            } else {
                RoundedRectangle(cornerRadius: 5).fill(.quaternary)
            }
        }
        .task(id: url) { image = await ThumbnailCache.shared.thumbnail(for: url) }
    }
}

private struct AppIconView: View {
    let bundleID: String?

    var body: some View {
        if let icon = AppIconCache.shared.icon(for: bundleID) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 16, height: 16)
        }
    }
}

final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSURL, NSImage>()

    func thumbnail(for url: URL?) async -> NSImage? {
        guard let url else { return nil }
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let image = await Task.detached(priority: .userInitiated) { () -> NSImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 440,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        }.value
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

final class AppIconCache {
    static let shared = AppIconCache()
    private var icons: [String: NSImage] = [:]

    func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let icon = icons[bundleID] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = icon
        return icon
    }
}

enum RelativeTime {
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    static func string(for date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        switch seconds {
        case ..<60: return "刚刚"
        case ..<3600: return "\(seconds / 60) 分钟"
        case ..<86400: return "\(seconds / 3600) 小时"
        case ..<(86400 * 30): return "\(seconds / 86400) 天"
        default:
            return dayFormatter.string(from: date)
        }
    }
}
