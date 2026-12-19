import AppKit
@testable import ClipboardKit
import XCTest

/// 手动跑的耗时测量：`CLASP_BENCH=1 swift test --filter BenchmarkTests`。平时跳过。
final class BenchmarkTests: XCTestCase {
    private func makeStore(maxItems: Int = 1000) -> HistoryStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("clasp-bench-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return HistoryStore(directory: directory, maxItems: maxItems)
    }

    private func time(_ label: String, _ body: () -> Void) {
        let start = DispatchTime.now().uptimeNanoseconds
        body()
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        print(String(format: "BENCH %@: %.1f ms", label, ms))
    }

    /// 接近屏幕截图的内容：大块纯色加一些细节，PNG 压缩后几 MB。
    private func makeScreenBitmap(width: Int = 3456, height: Int = 2234) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        var seed: UInt64 = 42
        for _ in 0..<4000 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let x = CGFloat(seed >> 33 % UInt64(width)), y = CGFloat(seed >> 13 % UInt64(height))
            NSColor(calibratedHue: CGFloat(seed % 360) / 360, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
            NSRect(x: x, y: y, width: CGFloat(20 + seed % 300), height: CGFloat(4 + seed % 30)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        // 上半部分加噪声，模拟照片、渐变这类压不动的内容。
        if let pixels = rep.bitmapData {
            for i in stride(from: 0, to: rep.bytesPerRow * height / 2, by: 1) where i % 4 != 3 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                pixels[i] = pixels[i] &+ UInt8(truncatingIfNeeded: seed >> 56) / 16
            }
        }
        return rep
    }

    func testBench() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLASP_BENCH"] == "1")

        // 1. 存储：历史里已有 1000 条（其中一些很长）时，再连续记 50 条。
        let store = makeStore()
        let long = String(repeating: "The quick brown fox jumps over the lazy dog. 剪贴板历史。", count: 4000)   // ~250 KB
        for i in 0..<1000 { store.addText(i % 20 == 0 ? "\(i) \(long)" : "item \(i) " + String(repeating: "x", count: 200)) }
        store.flush()
        time("store: 50 adds into 1000 items") {
            for i in 0..<50 { store.addText("new item \(i)") }
        }
        time("store: flush") { store.flush() }

        // 2. 搜索：1000 条里搜一个不存在的词，重复 20 次（相当于打 20 个字）。
        time("search: 20 queries over 1000 items") {
            for i in 0..<20 { _ = store.filtered(query: "nomatch\(i)", kind: nil) }
        }

        // 3. 监听：剪贴板里出现一张整屏截图（TIFF 和 PNG 两种情况）。
        let bitmap = makeScreenBitmap()
        let tiff = bitmap.tiffRepresentation!
        let png = bitmap.representation(using: .png, properties: [:])!
        print("BENCH image sizes: tiff \(tiff.count / 1_000_000) MB, png \(png.count / 1000) KB")
        for (label, type, data) in [("tiff", NSPasteboard.PasteboardType.tiff, tiff), ("png", .png, png)] {
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            let monitor = ClipboardMonitor(store: makeStore(), pasteboard: pasteboard)
            pasteboard.clearContents()
            pasteboard.setData(data, forType: type)
            let done = expectation(description: "recorded")
            monitor.onCapture = { _ in done.fulfill() }
            time("monitor: main-thread time for a full-screen \(label)") { monitor.poll() }
            time("monitor: \(label) background work until recorded") { wait(for: [done], timeout: 30) }
        }
    }
}
