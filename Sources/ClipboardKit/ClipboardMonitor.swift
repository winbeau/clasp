import AppKit
import ImageIO
import UniformTypeIdentifiers

/// 轮询系统剪贴板，把新出现的文本和图片写进 HistoryStore。只在主线程使用。
///
/// 定时轮询时，图片的转码（TIFF 转 PNG）和哈希放在后台线程做，主线程只负责读剪贴板和登记结果，
/// 复制一张整屏截图也不会让界面卡住。`checkNow()` 是同一套规则的同步版本。
public final class ClipboardMonitor {
    public let store: HistoryStore
    public let pasteboard: NSPasteboard
    public var interval: TimeInterval

    /// 暂停时仍然跟进 changeCount，但不记录内容。
    public var isPaused = false
    public var capturesText = true
    public var capturesImages = true
    /// 前台 app 的 bundle id 在这个集合里时不记录。
    public var ignoredBundleIDs: Set<String> = []
    public var maxTextBytes = 2_000_000
    public var maxImageBytes = 60_000_000
    /// 返回当前复制来源（默认取前台 app）；测试里可以替换。
    public var sourceAppProvider: () -> (bundleID: String?, name: String?)
    /// 每次有新项写入 store（或已有项被去重顶到最前）后调用。
    public var onCapture: ((ClipItem) -> Void)?

    private var timer: Timer?
    private var lastChangeCount: Int
    private let workQueue = DispatchQueue(label: "clasp.clipboard.image", qos: .userInitiated)

    private typealias Source = (bundleID: String?, name: String?)

    /// 从剪贴板里读出来、还没登记的一份内容。
    private enum Capture {
        case text(String)
        /// data 是 PNG（isPNG 为 true）或 TIFF。
        case image(data: Data, isPNG: Bool, width: Int, height: Int)
    }

    public init(store: HistoryStore, pasteboard: NSPasteboard = .general, interval: TimeInterval = 0.5) {
        self.store = store
        self.pasteboard = pasteboard
        self.interval = interval
        self.lastChangeCount = pasteboard.changeCount
        self.sourceAppProvider = {
            let app = NSWorkspace.shared.frontmostApplication
            return (bundleID: app?.bundleIdentifier, name: app?.localizedName)
        }
    }

    deinit {
        timer?.invalidate()
    }

    /// 启动定时轮询。启动时已在剪贴板里的内容不记录。
    public func start() {
        guard timer == nil else { return }
        lastChangeCount = pasteboard.changeCount
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        // 允许系统把这个定时器和别的唤醒合并，省电。
        timer.tolerance = interval * 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 立即检查一次；changeCount 没变返回 nil，否则按规则记录并返回写入的项（被忽略时返回 nil）。
    /// 全程同步；定时轮询用的是把图片处理放到后台的 `poll()`。
    @discardableResult
    public func checkNow() -> ClipItem? {
        guard let (capture, source) = nextCapture() else { return nil }
        switch capture {
        case .text(let text):
            return recordText(text, source: source)
        case .image(let data, let isPNG, let width, let height):
            guard capturesImages, let png = isPNG ? data : Self.pngData(fromImageData: data),
                  png.count <= maxImageBytes else { return nil }
            return recordImage(png, hash: HistoryStore.contentHash(of: png), width: width, height: height, source: source)
        }
    }

    /// 定时器每次触发走这里。
    func poll() {
        guard let (capture, source) = nextCapture() else { return }
        switch capture {
        case .text(let text):
            _ = recordText(text, source: source)
        case .image(let data, let isPNG, let width, let height):
            guard capturesImages else { return }
            let limit = maxImageBytes
            workQueue.async { [weak self] in
                guard let png = isPNG ? data : Self.pngData(fromImageData: data), png.count <= limit else { return }
                let hash = HistoryStore.contentHash(of: png)
                DispatchQueue.main.async {
                    _ = self?.recordImage(png, hash: hash, width: width, height: height, source: source)
                }
            }
        }
    }

    /// 本应用自己往剪贴板写了一张图：内容已经在手里，直接登记，不再从剪贴板读回来。
    /// 在写完剪贴板之后调用；pngData 的哈希在后台算。
    public func recordOwnImage(pngData: Data, pixelWidth: Int, pixelHeight: Int, sourceBundleID: String?, sourceAppName: String?) {
        guard capturesImages, !isPaused, pngData.count <= maxImageBytes else { return }
        workQueue.async { [weak self] in
            let hash = HistoryStore.contentHash(of: pngData)
            DispatchQueue.main.async {
                _ = self?.recordImage(pngData, hash: hash, width: pixelWidth, height: pixelHeight,
                                      source: (bundleID: sourceBundleID, name: sourceAppName))
            }
        }
    }

    /// 把剪贴板当前的内容当作已经处理过（本应用自己写入之后调用）。
    public func skipCurrentChange() {
        lastChangeCount = pasteboard.changeCount
    }

    /// 读剪贴板并按规则决定这次记什么；没有变化或应当忽略时返回 nil。
    private func nextCapture() -> (Capture, Source)? {
        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return nil }
        lastChangeCount = changeCount
        if isPaused { return nil }

        let source = sourceAppProvider()
        if let bundleID = source.bundleID, ignoredBundleIDs.contains(bundleID) { return nil }

        let types = Set((pasteboard.types ?? []).map { $0.rawValue })
        if types.contains(Self.concealedType) || types.contains(Self.transientType)
            || types.contains(Self.autoGeneratedType)
            || types.contains(NSPasteboard.PasteboardType.fileURL.rawValue) {
            return nil
        }

        let string = pasteboard.string(forType: .string)
        let hasRTF = types.contains(NSPasteboard.PasteboardType.rtf.rawValue)

        // 只读图片的头部拿到尺寸，不在主线程解码整张图。
        var image: Capture?
        if types.contains(NSPasteboard.PasteboardType.png.rawValue), let data = pasteboard.data(forType: .png),
           let size = Self.pixelSize(ofImageData: data) {
            image = .image(data: data, isPNG: true, width: size.width, height: size.height)
        } else if types.contains(NSPasteboard.PasteboardType.tiff.rawValue), let data = pasteboard.data(forType: .tiff),
                  let size = Self.pixelSize(ofImageData: data) {
            image = .image(data: data, isPNG: false, width: size.width, height: size.height)
        }

        // 浏览器「复制图片」会同时附带图片地址，此时仍按图片记录；
        // Office 复制文字时附带渲染图且带有 .rtf，应按文本记录。
        let stringIsImageAddress = string.map(Self.isImageAddress) ?? false
        if let image, !hasRTF, string == nil || stringIsImageAddress {
            return (image, source)
        }
        if let string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (.text(string), source)
        }
        if let image {
            return (image, source)
        }
        return nil
    }

    /// 把一条历史写回系统剪贴板（文本写 .string；图片提供 .png 和 .tiff，TIFF 等有程序要时才生成），
    /// 不产生新的历史项，只把该项 touch 到最前。
    public func copy(_ item: ClipItem) {
        switch item.kind {
        case .text:
            pasteboard.clearContents()
            if let text = item.text {
                pasteboard.setString(text, forType: .string)
            }
        case .image:
            if let url = store.imageURL(for: item), let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                PasteboardImage.write(png: data, to: pasteboard)
            } else {
                pasteboard.clearContents()
            }
        }
        lastChangeCount = pasteboard.changeCount
        store.touch(item.id)
    }

    // MARK: - Private

    private static let concealedType = "org.nspasteboard.ConcealedType"
    private static let transientType = "org.nspasteboard.TransientType"
    private static let autoGeneratedType = "org.nspasteboard.AutoGeneratedType"

    /// 不含空白、且以 URL 协议开头的单行字符串。
    private static func isImageAddress(_ string: String) -> Bool {
        guard !string.isEmpty, !string.contains(where: { $0.isWhitespace }) else { return false }
        let lower = string.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://")
            || lower.hasPrefix("file://") || lower.hasPrefix("data:")
    }

    private func recordText(_ text: String, source: Source) -> ClipItem? {
        guard capturesText, text.utf8.count <= maxTextBytes else { return nil }
        guard let item = store.addText(text, sourceBundleID: source.bundleID, sourceAppName: source.name) else {
            return nil
        }
        onCapture?(item)
        return item
    }

    private func recordImage(_ pngData: Data, hash: String, width: Int, height: Int, source: Source) -> ClipItem? {
        guard let item = store.addImage(pngData: pngData, contentHash: hash, pixelWidth: width, pixelHeight: height,
                                        sourceBundleID: source.bundleID, sourceAppName: source.name) else {
            return nil
        }
        onCapture?(item)
        return item
    }

    /// 图片的像素尺寸，只解析文件头。不是图片时返回 nil。
    private static func pixelSize(ofImageData data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        return (width, height)
    }

    /// 把别的格式的图片（剪贴板里常见的是 TIFF）转成 PNG。线程安全。
    private static func pngData(fromImageData data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
