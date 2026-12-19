import AppKit
import ClipboardKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }

    /// 鼠标所在的屏幕。
    static var underMouse: NSScreen? {
        let p = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(p, $0.frame, false) } ?? main
    }
}

/// 两套全局坐标的互转：Cocoa（原点在主屏左下，y 向上）与 Quartz（原点在主屏左上，y 向下）。
/// CGWindowList、辅助功能 API、ScreenCaptureKit 用后者，NSWindow / NSScreen 用前者。
enum Geo {
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func flip(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    static func flip(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: primaryHeight - p.y)
    }
}

extension CGRect {
    /// 取整到整点，保证不小于 1×1。
    var snapped: CGRect {
        let x0 = minX.rounded(), y0 = minY.rounded()
        let x1 = maxX.rounded(), y1 = maxY.rounded()
        return CGRect(x: x0, y: y0, width: max(1, x1 - x0), height: max(1, y1 - y0))
    }

    func clamped(to bounds: CGRect) -> CGRect {
        var r = self
        r.size.width = min(r.width, bounds.width)
        r.size.height = min(r.height, bounds.height)
        r.origin.x = min(max(r.minX, bounds.minX), bounds.maxX - r.width)
        r.origin.y = min(max(r.minY, bounds.minY), bounds.maxY - r.height)
        return r
    }
}

enum ImageIO {
    /// 由 AppDelegate 注入：本应用复制的图片直接登记进历史，不用再从剪贴板读回来。
    static weak var monitor: ClipboardMonitor?

    private static let workQueue = DispatchQueue(label: "clasp.image.encode", qos: .userInitiated)

    /// 编码成 PNG 或 JPEG。线程安全。scale 用来写入 DPI，粘贴到别处时按点而不是按像素显示。
    static func data(_ image: CGImage, format: String, scale: CGFloat = 1) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        if format == "jpg" {
            return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])
        }
        return rep.representation(using: .png, properties: [:])
    }

    /// 把图片放进系统剪贴板并记入图片历史。立刻返回：编码在后台进行，见 PasteboardImage。
    static func copyToPasteboard(_ image: CGImage, scale: CGFloat) {
        let width = image.width, height = image.height
        let start = CFAbsoluteTimeGetCurrent()
        PasteboardImage.write(to: .general, makePNG: { data(image, format: "png", scale: scale) }, completion: { png in
            #if DEBUG
            NSLog("TIMING png %dx%d encoded in background after %.1f ms", width, height, (CFAbsoluteTimeGetCurrent() - start) * 1000)
            #endif
            guard let png else { return }
            monitor?.recordOwnImage(pngData: png, pixelWidth: width, pixelHeight: height,
                                    sourceBundleID: Bundle.main.bundleIdentifier, sourceAppName: "Clasp")
        })
        monitor?.skipCurrentChange()
    }

    static func copyToPasteboard(text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    /// 按设置里的格式存进保存文件夹。编码和写盘在后台，结束后在主线程回调。
    static func save(_ image: CGImage, completion: @escaping (Result<URL, Error>) -> Void) {
        let format = Prefs.shared.imageFormat
        let url = Prefs.shared.outputURL(ext: format)
        workQueue.async {
            let result = Result<URL, Error> {
                guard let data = data(image, format: format) else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: url, options: .atomic)
                return url
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// 存图并用提示条报告结果。
    static func saveWithToast(_ image: CGImage) {
        save(image) { result in
            switch result {
            case .success:
                Toast.show("已保存")
            case .failure(let error):
                NSLog("Clasp: 保存失败 %@", "\(error)")
                Toast.show("保存失败", symbol: "exclamationmark.triangle.fill")
            }
        }
    }

    /// 把裁出来的图复制成独立的位图。
    /// CGImage.cropping 得到的图仍然引用整张原图的像素：从整屏截图里裁一小块贴到桌面，
    /// 这一小块会让几十 MB 的整屏画面一直留在内存里。复制一份之后原图就能释放。
    static func detached(_ image: CGImage) -> CGImage {
        guard let space = image.colorSpace, space.model == .rgb,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return image }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage() ?? image
    }
}
