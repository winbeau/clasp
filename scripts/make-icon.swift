// 生成应用图标：浅色玻璃质感的圆角方块上一枚蓝色回形针。
// 用法：swift scripts/make-icon.swift <输出目录>   → 生成 AppIcon.iconset/ 与 icon-1024.png
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = outDir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 1024, height: 1024)   // 统一按 1024 的画布坐标作画
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // 图标主体：824×824，四周留出阴影的位置（macOS 图标网格）。
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    NSColor.white.setFill()
    shape.fill()
    ctx.restoreGState()

    NSGradient(colors: [NSColor(red: 0.99, green: 0.995, blue: 1, alpha: 1),
                        NSColor(red: 0.84, green: 0.90, blue: 0.985, alpha: 1)])!
        .draw(in: shape, angle: -90)

    // 顶部的高光，模拟玻璃边缘。
    ctx.saveGState()
    shape.addClip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.9), NSColor.white.withAlphaComponent(0)])!
        .draw(in: CGRect(x: 100, y: 620, width: 824, height: 304), angle: -90)
    ctx.restoreGState()

    NSColor.white.withAlphaComponent(0.9).setStroke()
    let rim = NSBezierPath(roundedRect: body.insetBy(dx: 3, dy: 3), xRadius: 183, yRadius: 183)
    rim.lineWidth = 6
    rim.stroke()

    // 回形针：用 SF Symbol 做蒙版，填充蓝色渐变。
    let config = NSImage.SymbolConfiguration(pointSize: 470, weight: .medium)
    let symbol = NSImage(systemSymbolName: "paperclip", accessibilityDescription: nil)!
        .withSymbolConfiguration(config)!
    let size = symbol.size
    let rect = CGRect(x: 512 - size.width / 2, y: 512 - size.height / 2, width: size.width, height: size.height)
    var proposed = rect
    let mask = symbol.cgImage(forProposedRect: &proposed, context: NSGraphicsContext.current, hints: nil)!

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 22,
                  color: NSColor(red: 0.05, green: 0.25, blue: 0.7, alpha: 0.35).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.clip(to: rect, mask: mask)
    NSGradient(colors: [NSColor(red: 0.30, green: 0.62, blue: 1.0, alpha: 1),
                        NSColor(red: 0.06, green: 0.36, blue: 0.92, alpha: 1)])!
        .draw(in: rect, angle: -90)
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    try render(points * scale).write(to: iconset.appendingPathComponent(name))
}
try render(1024).write(to: outDir.appendingPathComponent("icon-1024.png"))
print("icon written to \(outDir.path)")
