import AppKit

/// 往剪贴板写图片，但不在写入的那一刻把所有格式都准备好。
///
/// 一张整屏截图编码成 PNG 要几百毫秒，再转一份 TIFF 又是几十 MB。这里只向剪贴板登记
/// 「有 PNG 和 TIFF 两种格式」，数据等真的有程序来要时才给：PNG 在后台线程提前编码，
/// TIFF 只有老程序才要，要的时候再从 PNG 转。只在主线程调用。
public enum PasteboardImage {
    /// PNG 数据已经在手里（比如历史里的图片）。
    public static func write(png: Data, to pasteboard: NSPasteboard) {
        write(DataProvider(png: png), to: pasteboard)
    }

    /// PNG 还没编码：makePNG 立刻在后台线程开始执行，结束后在主线程回调 completion。
    /// 编码完成之前就有程序来粘贴的话，那次粘贴会等到编码结束。
    public static func write(to pasteboard: NSPasteboard, makePNG: @escaping () -> Data?,
                             completion: @escaping (Data?) -> Void = { _ in }) {
        let provider = DataProvider(makePNG: makePNG)
        write(provider, to: pasteboard)
        DispatchQueue.global(qos: .userInitiated).async {
            let png = provider.pngData()
            DispatchQueue.main.async { completion(png) }
        }
    }

    /// 退出前调用：如果剪贴板上还是本应用登记的图片，把数据真正写进去。
    /// 应用退出后就没人能按需提供数据了。
    public static func resolvePending() {
        guard let (provider, pasteboard, changeCount) = latest, pasteboard.changeCount == changeCount,
              let png = provider.pngData() else { return }
        latest = nil
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        if let tiff = DataProvider.tiff(from: png) { pasteboard.setData(tiff, forType: .tiff) }
    }

    private static var latest: (DataProvider, NSPasteboard, Int)?
    /// 剪贴板用完之前要保证提供者还活着。
    private static var alive = Set<DataProvider>()

    private static func write(_ provider: DataProvider, to pasteboard: NSPasteboard) {
        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.png, .tiff])
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        alive.insert(provider)
        latest = (provider, pasteboard, pasteboard.changeCount)
    }

    fileprivate static func finished(_ provider: DataProvider) {
        alive.remove(provider)
        if latest?.0 === provider { latest = nil }
    }
}

private final class DataProvider: NSObject, NSPasteboardItemDataProvider {
    private let lock = NSLock()
    private var png: Data?
    private var makePNG: (() -> Data?)?

    init(png: Data) {
        self.png = png
    }

    init(makePNG: @escaping () -> Data?) {
        self.makePNG = makePNG
    }

    /// 线程安全；同一时刻只编码一次，后来的调用等前一次的结果。
    func pngData() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if png == nil, let makePNG {
            png = makePNG()
            self.makePNG = nil
        }
        return png
    }

    static func tiff(from png: Data) -> Data? {
        NSBitmapImageRep(data: png)?.tiffRepresentation
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                    provideDataForType type: NSPasteboard.PasteboardType) {
        guard let png = pngData() else { return }
        if type == .png {
            item.setData(png, forType: .png)
        } else if type == .tiff, let tiff = Self.tiff(from: png) {
            item.setData(tiff, forType: .tiff)
        }
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
        if Thread.isMainThread {
            PasteboardImage.finished(self)
        } else {
            DispatchQueue.main.async { PasteboardImage.finished(self) }
        }
    }
}
