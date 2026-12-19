import Combine
import CryptoKit
import Foundation

/// 剪贴板历史的持久化存储，只在主线程使用。
///
/// 磁盘布局：`<directory>/index.json`（ClipItem 数组）与 `<directory>/images/<uuid>.png`。
///
/// 索引不是每次改动都立刻重写：改动先记在内存里，稍后合并成一次，在后台线程编码并写盘。
/// 历史很长时整份索引有好几 MB，每复制一次就同步重写会让主线程卡几十毫秒。
/// 退出前调用 `flush()` 把还没写的改动落盘。
public final class HistoryStore: ObservableObject {
    /// 排序：置顶项在前，其余在后；两组内部都按 `date` 降序。
    @Published public private(set) var items: [ClipItem] = []

    /// 非置顶项的数量上限。超出时删掉最旧的非置顶项（图片项连同文件）。赋值后立即裁剪。
    public var maxItems: Int {
        didSet {
            prune()
            save()
        }
    }

    public let directory: URL

    private let imagesDirectory: URL
    private let indexURL: URL

    /// 改动之后隔多久写盘；期间的多次改动合并成一次。
    public var saveDelay: TimeInterval = 0.5
    private let saveQueue = DispatchQueue(label: "clasp.history.save", qos: .utility)
    private var dirty = false
    private var saveScheduled = false
    private let search = SearchIndex()

    /// 创建目录（含 images/），读取已有的 index.json；读不出来就当作空历史。
    /// 加载时丢弃图片文件已不存在的图片项。
    public init(directory: URL, maxItems: Int = 300) {
        self.directory = directory
        self.imagesDirectory = directory.appendingPathComponent("images", isDirectory: true)
        self.indexURL = directory.appendingPathComponent("index.json")
        self.maxItems = maxItems
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        let loadedCount = load()
        prune()
        // 加载时丢掉了东西（图片文件没了、超出上限）才需要重写索引。
        if items.count != loadedCount { save() }
    }

    deinit {
        guard dirty else { return }
        let snapshot = items, url = indexURL
        saveQueue.sync { Self.write(snapshot, to: url) }
    }

    /// 新增一条文本。内容哈希与已有项相同时不新建，而是把已有项的 date 更新为现在并重新排序，返回该项。
    /// 去掉首尾空白后为空的文本不记录，返回 nil。
    @discardableResult
    public func addText(_ text: String, sourceBundleID: String? = nil, sourceAppName: String? = nil) -> ClipItem? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let data = Data(text.utf8)
        let hash = Self.sha256Hex(data)
        if let existing = touchExisting(hash: hash, sourceBundleID: sourceBundleID, sourceAppName: sourceAppName) {
            return existing
        }
        let item = ClipItem(kind: .text, text: text, byteSize: data.count, contentHash: hash,
                            sourceBundleID: sourceBundleID, sourceAppName: sourceAppName)
        return insertNew(item)
    }

    /// 新增一张图片（PNG 数据）。去重规则同 addText。写文件失败返回 nil。
    @discardableResult
    public func addImage(pngData: Data, pixelWidth: Int, pixelHeight: Int,
                         sourceBundleID: String? = nil, sourceAppName: String? = nil) -> ClipItem? {
        let hash = Self.sha256Hex(pngData)
        return addImage(pngData: pngData, contentHash: hash, pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                        sourceBundleID: sourceBundleID, sourceAppName: sourceAppName)
    }

    /// 同上，但内容哈希由调用方算好（可以在后台线程用 `HistoryStore.contentHash(of:)` 算）。
    @discardableResult
    public func addImage(pngData: Data, contentHash hash: String, pixelWidth: Int, pixelHeight: Int,
                         sourceBundleID: String? = nil, sourceAppName: String? = nil) -> ClipItem? {
        if let existing = touchExisting(hash: hash, sourceBundleID: sourceBundleID, sourceAppName: sourceAppName) {
            return existing
        }
        let id = UUID()
        let fileName = "\(id.uuidString).png"
        do {
            try pngData.write(to: imagesDirectory.appendingPathComponent(fileName), options: .atomic)
        } catch {
            return nil
        }
        let item = ClipItem(id: id, kind: .image, imageFile: fileName,
                            pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                            byteSize: pngData.count, contentHash: hash,
                            sourceBundleID: sourceBundleID, sourceAppName: sourceAppName)
        return insertNew(item)
    }

    /// 图片项对应的文件 URL；文本项返回 nil。
    public func imageURL(for item: ClipItem) -> URL? {
        guard item.kind == .image, let file = item.imageFile else { return nil }
        return imagesDirectory.appendingPathComponent(file)
    }

    public func item(id: UUID) -> ClipItem? {
        items.first { $0.id == id }
    }

    /// 把某项的 date 更新为现在（表示刚被再次使用）并重新排序。
    public func touch(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].date = Date()
        sortItems()
        save()
    }

    public func togglePin(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isPinned.toggle()
        sortItems()
        prune()
        save()
    }

    /// 删除一项；图片项连同文件一起删。
    public func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: index)
        deleteImageFile(for: item)
        save()
    }

    /// 清空历史。keepPinned 为 true 时保留置顶项。
    public func clear(keepPinned: Bool = true) {
        let removed = keepPinned ? items.filter { !$0.isPinned } : items
        for item in removed {
            deleteImageFile(for: item)
        }
        items = keepPinned ? items.filter { $0.isPinned } : []
        save()
    }

    /// 按类型和关键词过滤，保持 items 的顺序。kind 为 nil 表示全部类型。
    /// query 去掉首尾空白后为空表示不按关键词过滤；否则对文本项做不区分大小写的子串匹配，
    /// 图片项只匹配来源 app 名称。
    public func filtered(query: String, kind: ClipItem.Kind?) -> [ClipItem] {
        filter(items, query: query, kind: kind)
    }

    /// 对给定的一组条目做同样的过滤（`items` 即将变化、还没赋值时用）。
    public func filter(_ items: [ClipItem], query: String, kind: ClipItem.Kind? = nil) -> [ClipItem] {
        search.filter(items, query: query, kind: kind)
    }

    /// 搜索时缓存的小写文本占内存，面板关掉后可以丢掉。
    public func releaseSearchCache() {
        search.removeAll()
    }

    /// 把还没写的改动同步写入磁盘，并等后台正在进行的写入结束（退出前调用）。
    public func flush() {
        let pending = dirty
        dirty = false
        let snapshot = items, url = indexURL
        saveQueue.sync {
            if pending { Self.write(snapshot, to: url) }
        }
    }

    /// 内容哈希，线程安全。
    public static func contentHash(of data: Data) -> String {
        sha256Hex(data)
    }

    // MARK: - Private

    private static func sha256Hex(_ data: Data) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var hex = [UInt8]()
        hex.reserveCapacity(64)
        for byte in SHA256.hash(data: data) {
            hex.append(digits[Int(byte >> 4)])
            hex.append(digits[Int(byte & 15)])
        }
        return String(decoding: hex, as: UTF8.self)
    }

    private static func sorted(_ items: [ClipItem]) -> [ClipItem] {
        items.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.date > b.date
        }
    }

    private func sortItems() {
        items = Self.sorted(items)
    }

    /// 同哈希项已存在时更新其 date（保留原 id 和 isPinned）并重新排序。
    private func touchExisting(hash: String, sourceBundleID: String?, sourceAppName: String?) -> ClipItem? {
        guard let index = items.firstIndex(where: { $0.contentHash == hash }) else { return nil }
        var item = items[index]
        item.date = Date()
        if let sourceBundleID { item.sourceBundleID = sourceBundleID }
        if let sourceAppName { item.sourceAppName = sourceAppName }
        items[index] = item
        sortItems()
        save()
        return item
    }

    /// 追加新项并排序、裁剪、落盘；若新项立刻被裁掉或被丢弃则返回 nil。
    private func insertNew(_ item: ClipItem) -> ClipItem? {
        items.append(item)
        sortItems()
        prune()
        save()
        return items.contains { $0.id == item.id } ? item : nil
    }

    /// 只裁剪非置顶项，删掉超出 maxItems 的最旧项；不落盘。
    private func prune() {
        let nonPinned = items.filter { !$0.isPinned }.sorted { $0.date < $1.date }
        let overflow = nonPinned.count - maxItems
        guard overflow > 0 else { return }
        let removedIDs = Set(nonPinned.prefix(overflow).map(\.id))
        for item in items where removedIDs.contains(item.id) {
            deleteImageFile(for: item)
        }
        items.removeAll { removedIDs.contains($0.id) }
    }

    private func deleteImageFile(for item: ClipItem) {
        guard item.kind == .image, let file = item.imageFile else { return }
        try? FileManager.default.removeItem(at: imagesDirectory.appendingPathComponent(file))
    }

    /// 返回索引文件里的条目数（包含随后被丢弃的）。
    private func load() -> Int {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([ClipItem].self, from: data) else {
            items = []
            return 0
        }
        let fileManager = FileManager.default
        let valid = decoded.filter { item in
            guard item.kind == .image else { return true }
            guard let file = item.imageFile else { return false }
            return fileManager.fileExists(atPath: imagesDirectory.appendingPathComponent(file).path)
        }
        items = Self.sorted(valid)
        return decoded.count
    }

    /// 记下有改动，稍后合并成一次在后台写盘。
    private func save() {
        dirty = true
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + saveDelay) { [weak self] in
            guard let self else { return }
            self.saveScheduled = false
            guard self.dirty else { return }
            self.dirty = false
            let snapshot = self.items, url = self.indexURL
            self.saveQueue.async { Self.write(snapshot, to: url) }
        }
    }

    private static func write(_ items: [ClipItem], to url: URL) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
