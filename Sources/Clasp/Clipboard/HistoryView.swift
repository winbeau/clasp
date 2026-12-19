import AppKit
import ClipboardKit
import SwiftUI

final class HistoryViewModel: ObservableObject {
    @Published var query = "" { didSet { fixSelection() } }
    @Published var kind: ClipItem.Kind? { didSet { fixSelection() } }
    @Published var selectedID: UUID?
    /// 每次打开面板加一，用来让搜索框重新获得焦点。
    @Published var focusToken = 0

    let store: HistoryStore
    var onPaste: (ClipItem) -> Void = { _ in }
    var onCopy: (ClipItem) -> Void = { _ in }
    var onPin: (ClipItem) -> Void = { _ in }
    var onClose: () -> Void = {}
    var onSettings: () -> Void = {}

    init(store: HistoryStore) {
        self.store = store
    }

    var visible: [ClipItem] { store.filtered(query: query, kind: kind) }

    var selected: ClipItem? {
        guard let selectedID else { return nil }
        return visible.first { $0.id == selectedID }
    }

    func reset() {
        query = ""
        kind = nil
        selectedID = visible.first?.id
        focusToken += 1
    }

    func move(_ delta: Int) {
        let items = visible
        guard !items.isEmpty else { return }
        let index = items.firstIndex { $0.id == selectedID } ?? -1
        selectedID = items[min(max(index + delta, 0), items.count - 1)].id
    }

    func cycleKind(forward: Bool) {
        let order: [ClipItem.Kind?] = [nil, .text, .image]
        let index = order.firstIndex(of: kind) ?? 0
        kind = order[(index + (forward ? 1 : order.count - 1)) % order.count]
    }

    func deleteSelected() {
        let items = visible
        guard let index = items.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = items.count > 1 ? items[index == items.count - 1 ? index - 1 : index + 1].id : nil
        store.remove(items[index].id)
        selectedID = next
    }

    private func fixSelection() {
        let items = visible
        if !items.contains(where: { $0.id == selectedID }) { selectedID = items.first?.id }
    }
}

struct HistoryView: View {
    @ObservedObject var model: HistoryViewModel
    @ObservedObject var store: HistoryStore
    @FocusState private var searchFocused: Bool
    @State private var confirmClear = false

    var body: some View {
        let items = model.visible
        VStack(spacing: 0) {
            header
            if items.isEmpty {
                emptyState
            } else {
                list(items)
            }
            footer(count: items.count)
        }
        .frame(width: HistoryPanelController.size.width, height: HistoryPanelController.size.height)
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { searchFocused = true }
        .confirmationDialog("清空剪贴板历史？", isPresented: $confirmClear) {
            Button("清空（保留置顶）", role: .destructive) { store.clear(keepPinned: true) }
        } message: {
            Text("置顶的条目会保留。")
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索剪贴板历史", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.07), in: .capsule)

            Picker("类型", selection: $model.kind) {
                Text("全部").tag(ClipItem.Kind?.none)
                Text("文本").tag(ClipItem.Kind?.some(.text))
                Text("图片").tag(ClipItem.Kind?.some(.image))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "paperclip")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
            Text(model.query.isEmpty ? "还没有记录" : "没有匹配的记录")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            if model.query.isEmpty {
                Text("复制的文本和图片会出现在这里")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ items: [ClipItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(items) { item in
                        HistoryRow(item: item, selected: item.id == model.selectedID,
                                   imageURL: store.imageURL(for: item))
                            .id(item.id)
                            .onTapGesture { model.onPaste(item) }
                            .contextMenu {
                                Button("粘贴") { model.onPaste(item) }
                                Button("仅复制") { model.onCopy(item) }
                                Button("贴到桌面") { model.onPin(item) }
                                Divider()
                                Button(item.isPinned ? "取消置顶" : "置顶") { store.togglePin(item.id) }
                                Button("删除", role: .destructive) { store.remove(item.id) }
                            }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.never)
            .onChange(of: model.selectedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private func footer(count: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(count) 条")
                .foregroundStyle(.secondary)
            Spacer()
            Text("↩ 粘贴   ⌘T 贴到桌面   ⌘P 置顶   ⌘⌫ 删除")
                .foregroundStyle(.tertiary)
            Spacer()
            Button { confirmClear = true } label: { Image(systemName: "trash") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("清空历史")
            Button { model.onSettings() } label: { Image(systemName: "gearshape") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("设置  ⌘,")
        }
        .font(.system(size: 10.5))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

private struct HistoryRow: View {
    let item: ClipItem
    let selected: Bool
    let imageURL: URL?
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            content
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 4) {
                    if item.isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 9))
                    }
                    AppIconView(bundleID: item.sourceBundleID)
                }
                Text(RelativeTime.string(for: item.date))
                    .font(.system(size: 10))
                    .opacity(0.65)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Color.accentColor : Color.primary.opacity(hovering ? 0.07 : 0))
        )
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .text:
            Text(preview)
                .font(.system(size: 13))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .image:
            VStack(alignment: .leading, spacing: 4) {
                ThumbnailView(url: imageURL)
                    .frame(maxWidth: min(250, max(40, CGFloat(item.pixelWidth) / 2)),
                           maxHeight: min(110, max(24, CGFloat(item.pixelHeight) / 2)), alignment: .leading)
                Text("\(item.pixelWidth) × \(item.pixelHeight)")
                    .font(.system(size: 10))
                    .opacity(0.65)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var preview: String {
        let trimmed = (item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(400))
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
                    .clipShape(.rect(cornerRadius: 6))
            } else {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary)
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
                kCGImageSourceThumbnailMaxPixelSize: 520,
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
    static func string(for date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        switch seconds {
        case ..<60: return "刚刚"
        case ..<3600: return "\(seconds / 60) 分钟前"
        case ..<86400: return "\(seconds / 3600) 小时前"
        case ..<(86400 * 30): return "\(seconds / 86400) 天前"
        default:
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: date)
        }
    }
}
