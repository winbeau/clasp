import AppKit
import ClipboardKit
import XCTest

final class ClipboardKitTests: XCTestCase {
    // MARK: - Helpers

    private func makeStore(maxItems: Int = 300) -> (store: HistoryStore, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardKitTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return (HistoryStore(directory: directory, maxItems: maxItems), directory)
    }

    private func makePasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        addTeardownBlock {
            pasteboard.releaseGlobally()
        }
        return pasteboard
    }

    private func makePNGData(width: Int = 4, height: Int = 4) -> Data {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for x in 0..<width {
            for y in 0..<height {
                let color = NSColor(calibratedRed: CGFloat(x + 1) / CGFloat(width + 1),
                                    green: CGFloat(y + 1) / CGFloat(height + 1),
                                    blue: 0.5, alpha: 1)
                bitmap.setColor(color, atX: x, y: y)
            }
        }
        return bitmap.representation(using: .png, properties: [:])!
    }

    // MARK: - HistoryStore

    func testAddTextDeduplicatesAndMovesToFront() {
        let store = makeStore().store
        let first = store.addText("alpha")
        XCTAssertNotNil(first)
        XCTAssertNotNil(store.addText("beta"))
        XCTAssertEqual(store.items.compactMap(\.text), ["beta", "alpha"])

        let again = store.addText("alpha", sourceBundleID: "com.example.app", sourceAppName: "Example")
        XCTAssertEqual(again?.id, first?.id)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.first?.id, first?.id)
        XCTAssertEqual(store.items.first?.sourceBundleID, "com.example.app")
        XCTAssertEqual(store.items.first?.sourceAppName, "Example")
        XCTAssertEqual(store.items.first?.isPinned, false)
    }

    func testBlankTextIsNotRecorded() {
        let store = makeStore().store
        XCTAssertNil(store.addText(""))
        XCTAssertNil(store.addText("   \n\t "))
        XCTAssertTrue(store.items.isEmpty)
    }

    func testAddImageWritesFileAndRemovesIt() throws {
        let store = makeStore().store
        let png = makePNGData(width: 3, height: 2)
        let item = try XCTUnwrap(store.addImage(pngData: png, pixelWidth: 3, pixelHeight: 2))
        XCTAssertEqual(item.kind, .image)
        XCTAssertEqual(item.byteSize, png.count)
        XCTAssertEqual(store.items.count, 1)

        let duplicate = store.addImage(pngData: png, pixelWidth: 3, pixelHeight: 2)
        XCTAssertEqual(duplicate?.id, item.id)
        XCTAssertEqual(store.items.count, 1)

        let url = try XCTUnwrap(store.imageURL(for: item))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        store.remove(item.id)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testPinnedItemsAreKeptWhenPruning() throws {
        let store = makeStore(maxItems: 2).store
        let pinned = try XCTUnwrap(store.addText("pinned"))
        store.togglePin(pinned.id)
        XCTAssertEqual(store.items.first?.id, pinned.id)
        XCTAssertEqual(store.items.first?.isPinned, true)

        XCTAssertNotNil(store.addText("one"))
        XCTAssertNotNil(store.addText("two"))
        XCTAssertNotNil(store.addText("three"))

        XCTAssertEqual(store.items.count, 3)
        XCTAssertEqual(store.items.first?.id, pinned.id)
        XCTAssertEqual(store.items.filter { !$0.isPinned }.compactMap(\.text), ["three", "two"])
    }

    func testReloadFromDisk() throws {
        let (store, directory) = makeStore()
        let textItem = try XCTUnwrap(store.addText("persisted", sourceBundleID: "com.example", sourceAppName: "Example"))
        let imageItem = try XCTUnwrap(store.addImage(pngData: makePNGData(), pixelWidth: 4, pixelHeight: 4))
        store.flush()

        let reloaded = HistoryStore(directory: directory)
        XCTAssertEqual(reloaded.items.count, 2)
        XCTAssertEqual(reloaded.item(id: textItem.id)?.text, "persisted")
        XCTAssertEqual(reloaded.item(id: textItem.id)?.sourceAppName, "Example")
        XCTAssertEqual(reloaded.item(id: imageItem.id)?.pixelWidth, 4)
        let imageURL = try XCTUnwrap(reloaded.item(id: imageItem.id).flatMap { reloaded.imageURL(for: $0) })
        XCTAssertTrue(FileManager.default.fileExists(atPath: imageURL.path))

        // 图片文件缺失的项在加载时被丢弃。
        try FileManager.default.removeItem(at: imageURL)
        let afterDelete = HistoryStore(directory: directory)
        XCTAssertNil(afterDelete.item(id: imageItem.id))
        XCTAssertEqual(afterDelete.items.map(\.id), [textItem.id])
    }

    func testFilteredByKindAndQuery() throws {
        let store = makeStore().store
        store.addText("Hello World")
        store.addText("swift concurrency")
        _ = try XCTUnwrap(store.addImage(pngData: makePNGData(), pixelWidth: 4, pixelHeight: 4,
                                         sourceBundleID: "com.apple.Preview", sourceAppName: "Preview"))

        XCTAssertEqual(store.filtered(query: "", kind: nil).count, 3)
        XCTAssertEqual(store.filtered(query: "  ", kind: nil).count, 3)
        XCTAssertEqual(store.filtered(query: "", kind: .text).count, 2)
        XCTAssertEqual(store.filtered(query: "", kind: .image).count, 1)
        XCTAssertEqual(store.filtered(query: "HELLO", kind: .text).compactMap(\.text), ["Hello World"])
        XCTAssertEqual(store.filtered(query: "prev", kind: .image).count, 1)
        XCTAssertTrue(store.filtered(query: "hello", kind: .image).isEmpty)
        XCTAssertTrue(store.filtered(query: "preview", kind: .text).isEmpty)
    }

    // MARK: - ClipboardMonitor

    func testMonitorCapturesText() {
        let store = makeStore().store
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard, interval: 3600)
        monitor.sourceAppProvider = { (bundleID: "com.example.Source", name: "Source App") }
        var captured: [ClipItem] = []
        monitor.onCapture = { captured.append($0) }

        pasteboard.clearContents()
        pasteboard.setString("from pasteboard", forType: .string)

        let item = monitor.checkNow()
        XCTAssertEqual(item?.kind, .text)
        XCTAssertEqual(item?.text, "from pasteboard")
        XCTAssertEqual(item?.sourceBundleID, "com.example.Source")
        XCTAssertEqual(item?.sourceAppName, "Source App")
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(captured.count, 1)
        XCTAssertNil(monitor.checkNow())
    }

    func testMonitorCapturesPNGImage() throws {
        let store = makeStore().store
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard, interval: 3600)
        monitor.sourceAppProvider = { (bundleID: nil, name: "Screenshot") }

        pasteboard.clearContents()
        pasteboard.setData(makePNGData(width: 5, height: 3), forType: .png)

        let item = monitor.checkNow()
        XCTAssertEqual(item?.kind, .image)
        XCTAssertEqual(item?.pixelWidth, 5)
        XCTAssertEqual(item?.pixelHeight, 3)
        XCTAssertEqual(item?.sourceAppName, "Screenshot")
        XCTAssertEqual(store.items.count, 1)
        let recorded = try XCTUnwrap(item)
        let url = try XCTUnwrap(store.imageURL(for: recorded))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testMonitorIgnoresConcealedAndFileURLPasteboards() {
        let store = makeStore().store
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard, interval: 3600)
        monitor.sourceAppProvider = { (bundleID: nil, name: "Test") }

        pasteboard.clearContents()
        pasteboard.setString("secret", forType: .string)
        pasteboard.setData(Data([0]), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        XCTAssertNil(monitor.checkNow())
        XCTAssertTrue(store.items.isEmpty)

        pasteboard.clearContents()
        _ = pasteboard.declareTypes([.fileURL, .string], owner: nil)
        pasteboard.setString("file:///tmp/example.txt", forType: .fileURL)
        pasteboard.setString("file:///tmp/example.txt", forType: .string)
        XCTAssertNil(monitor.checkNow())
        XCTAssertTrue(store.items.isEmpty)
    }

    func testMonitorSkipsIgnoredBundle() {
        let store = makeStore().store
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard, interval: 3600)
        monitor.sourceAppProvider = { (bundleID: "com.example.Ignored", name: "Ignored") }
        monitor.ignoredBundleIDs = ["com.example.Ignored"]

        pasteboard.clearContents()
        pasteboard.setString("ignored", forType: .string)
        XCTAssertNil(monitor.checkNow())
        XCTAssertTrue(store.items.isEmpty)
    }

    func testMonitorPrefersImageWhenBrowserCopiesImageWithURL() {
        let store = makeStore().store
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard, interval: 3600)
        monitor.sourceAppProvider = { (bundleID: nil, name: "Browser") }

        pasteboard.clearContents()
        pasteboard.setString("https://example.com/cat.png", forType: .string)
        pasteboard.setData(makePNGData(width: 2, height: 2), forType: .png)

        let item = monitor.checkNow()
        XCTAssertEqual(item?.kind, .image)
        XCTAssertEqual(store.items.count, 1)
    }

    func testMonitorTreatsRTFWithImageAsText() {
        let store = makeStore().store
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard, interval: 3600)
        monitor.sourceAppProvider = { (bundleID: nil, name: "Office") }

        pasteboard.clearContents()
        pasteboard.setString("office text", forType: .string)
        pasteboard.setData(Data([0]), forType: .rtf)
        pasteboard.setData(makePNGData(width: 2, height: 2), forType: .png)

        let item = monitor.checkNow()
        XCTAssertEqual(item?.kind, .text)
        XCTAssertEqual(item?.text, "office text")
        XCTAssertEqual(store.items.count, 1)
    }

    func testMonitorCopyDoesNotCreateDuplicate() throws {
        let store = makeStore().store
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard, interval: 3600)
        monitor.sourceAppProvider = { (bundleID: nil, name: "Test") }

        let textItem = try XCTUnwrap(store.addText("copy me"))
        let imageItem = try XCTUnwrap(store.addImage(pngData: makePNGData(), pixelWidth: 4, pixelHeight: 4))

        monitor.copy(textItem)
        XCTAssertEqual(pasteboard.string(forType: .string), "copy me")
        XCTAssertNil(monitor.checkNow())
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.first?.id, textItem.id)

        monitor.copy(imageItem)
        XCTAssertNotNil(pasteboard.data(forType: .png))
        XCTAssertNotNil(pasteboard.data(forType: .tiff))
        XCTAssertNil(monitor.checkNow())
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.first?.id, imageItem.id)
    }
}
