import AppKit

/// 管理所有贴在桌面上的图片。
final class PinManager {
    static let shared = PinManager()

    private var pins: [PinController] = []
    var count: Int { pins.count }
    #if DEBUG
    var debugSummaries: [String] { pins.map(\.debugSummary) }
    var debugWindows: [NSWindow] { pins.map(\.debugWindow) }
    #endif

    /// 把图片贴到桌面。frame 是 Cocoa 全局坐标；不给时贴在鼠标位置。
    /// text：这张图已经在进行或完成的文字识别（截图时提前开始的），有的话贴图直接用它。
    func pin(image: CGImage, scale: CGFloat, at frame: CGRect? = nil, text: Task<[OCRLine], Never>? = nil) {
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        var target: CGRect
        if let frame {
            target = CGRect(origin: frame.origin, size: size)
        } else {
            let mouse = NSEvent.mouseLocation
            target = CGRect(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2,
                            width: size.width, height: size.height)
            if let visible = NSScreen.underMouse?.visibleFrame { target = target.clamped(to: visible) }
        }
        let controller = PinController(image: image, baseSize: size, frame: target, text: text)
        pins.append(controller)
        controller.show()
    }

    /// 贴出剪贴板里的图片；剪贴板里是文字时把文字渲染成一张便签。
    func pinClipboard() {
        let pasteboard = NSPasteboard.general
        if let image = NSImage(pasteboard: pasteboard) {
            var rect = CGRect(origin: .zero, size: image.size)
            if let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil), image.size.width > 0 {
                pin(image: cgImage, scale: max(1, CGFloat(cgImage.width) / image.size.width))
                return
            }
        }
        if let text = pasteboard.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let (image, scale) = PinManager.render(text: text) {
            pin(image: image, scale: scale)
            return
        }
        Toast.show("剪贴板是空的", symbol: "pin.slash")
    }

    func remove(_ controller: PinController) {
        pins.removeAll { $0 === controller }
    }

    func closeAll() {
        pins.forEach { $0.close(notifyManager: false) }
        pins.removeAll()
    }

    /// 把一段文字渲染成便签图片。
    static func render(text: String) -> (CGImage, CGFloat)? {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        var result: CGImage?
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            let attributed = NSAttributedString(string: String(text.prefix(6000)), attributes: [
                .font: NSFont.systemFont(ofSize: 14),
                .foregroundColor: NSColor.labelColor,
            ])
            let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
            let textBounds = attributed.boundingRect(with: CGSize(width: 520, height: 3000), options: options)
            let padding: CGFloat = 14
            let size = CGSize(width: ceil(textBounds.width) + padding * 2, height: ceil(textBounds.height) + padding * 2)
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else { return }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.textBackgroundColor.setFill()
            CGRect(origin: .zero, size: size).fill()
            attributed.draw(with: CGRect(x: padding, y: padding, width: ceil(textBounds.width), height: ceil(textBounds.height)),
                            options: options)
            NSGraphicsContext.restoreGraphicsState()
            result = rep.cgImage
        }
        return result.map { ($0, scale) }
    }
}
