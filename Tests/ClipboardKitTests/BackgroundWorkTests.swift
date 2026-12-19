import AppKit
@testable import ClipboardKit
import XCTest

/// 后台路径：定时轮询里的图片处理、延迟写盘、搜索缓存。
final class BackgroundWorkTests: XCTestCase {
    private func makeDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardKitTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func makePasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        addTeardownBlock { pasteboard.releaseGlobally() }
        return pasteboard
    }

    private func makeBitmap(width: Int = 6, height: Int = 4) -> NSBitmapImageRep {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for x in 0..<width {
            for y in 0..<height {
                bitmap.setColor(NSColor(calibratedRed: CGFloat(x) / CGFloat(width), green: CGFloat(y) / CGFloat(height),
                                        blue: 0.4, alpha: 1), atX: x, y: y)
            }
        }
        return bitmap
    }

    func testPollRecordsTIFFImageInBackground() throws {
        let store = HistoryStore(directory: makeDirectory())
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard)
        let captured = expectation(description: "image recorded")
        monitor.onCapture = { _ in captured.fulfill() }

        pasteboard.clearContents()
        pasteboard.setData(try XCTUnwrap(makeBitmap().tiffRepresentation), forType: .tiff)
        monitor.poll()
        XCTAssertTrue(store.items.isEmpty, "转码在后台做，poll 返回时还没登记")
        wait(for: [captured], timeout: 5)

        let item = try XCTUnwrap(store.items.first)
        XCTAssertEqual(item.kind, .image)
        XCTAssertEqual(item.pixelWidth, 6)
        XCTAssertEqual(item.pixelHeight, 4)
        let url = try XCTUnwrap(store.imageURL(for: item))
        let data = try Data(contentsOf: url)
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47], "落盘的是 PNG")
    }

    func testPollAndCheckNowAgreeOnHash() throws {
        let tiff = try XCTUnwrap(makeBitmap().tiffRepresentation)
        // 同一张图走同步和后台两条路径，应当被认成同一条。
        let store = HistoryStore(directory: makeDirectory())
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard)
        pasteboard.clearContents()
        pasteboard.setData(tiff, forType: .tiff)
        let first = try XCTUnwrap(monitor.checkNow())

        let captured = expectation(description: "recorded again")
        monitor.onCapture = { _ in captured.fulfill() }
        pasteboard.clearContents()
        pasteboard.setData(tiff, forType: .tiff)
        monitor.poll()
        wait(for: [captured], timeout: 5)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.id, first.id)
    }

    func testRecordOwnImageSkipsPasteboardRead() throws {
        let store = HistoryStore(directory: makeDirectory())
        let pasteboard = makePasteboard()
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard)
        let png = try XCTUnwrap(makeBitmap().representation(using: .png, properties: [:]))
        let captured = expectation(description: "own image recorded")
        monitor.onCapture = { _ in captured.fulfill() }

        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        monitor.skipCurrentChange()
        monitor.recordOwnImage(pngData: png, pixelWidth: 6, pixelHeight: 4, sourceBundleID: "dev.clasp.app", sourceAppName: "Clasp")
        wait(for: [captured], timeout: 5)
        XCTAssertNil(monitor.checkNow(), "自己写入的那次变化不再读一遍")
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.sourceAppName, "Clasp")
    }

    func testChangesReachDiskWithoutFlush() throws {
        let directory = makeDirectory()
        let store = HistoryStore(directory: directory)
        store.saveDelay = 0.05
        store.addText("one")
        store.addText("two")
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("index.json").path),
                       "改动先攒着，不立刻写盘")

        let written = expectation(description: "index written")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { written.fulfill() }
        wait(for: [written], timeout: 5)
        XCTAssertEqual(HistoryStore(directory: directory).items.map(\.text), ["two", "one"])
    }

    func testPendingChangesAreWrittenWhenStoreGoesAway() {
        let directory = makeDirectory()
        do {
            let store = HistoryStore(directory: directory)
            store.addText("kept")
        }
        XCTAssertEqual(HistoryStore(directory: directory).items.map(\.text), ["kept"])
    }

    func testSearchIsCaseInsensitiveAndFollowsRemovals() throws {
        let store = HistoryStore(directory: makeDirectory())
        let hello = try XCTUnwrap(store.addText("Hello Wörld 剪贴板"))
        store.addText("something else")
        XCTAssertEqual(store.filtered(query: "hello", kind: nil).map(\.id), [hello.id])
        XCTAssertEqual(store.filtered(query: "WÖRLD", kind: nil).map(\.id), [hello.id])
        XCTAssertEqual(store.filtered(query: " 剪贴 ", kind: nil).map(\.id), [hello.id])
        XCTAssertEqual(store.filtered(query: "", kind: nil).count, 2)
        XCTAssertTrue(store.filtered(query: "absent", kind: nil).isEmpty)

        store.remove(hello.id)
        XCTAssertTrue(store.filtered(query: "hello", kind: nil).isEmpty)
        store.releaseSearchCache()
        XCTAssertEqual(store.filtered(query: "ELSE", kind: nil).count, 1)
    }
}
