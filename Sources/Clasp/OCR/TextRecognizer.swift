import AppKit
import Vision

/// 一行识别结果。box 是归一化坐标（0–1，原点在图片左下）。
struct OCRLine {
    let text: String
    let box: CGRect
    /// 每个字符的范围，和 box 同一坐标系，按字符顺序排列；某个字符取不到时是 .null。
    var charBoxes: [CGRect] = []
}

enum TextRecognizer {
    /// 用系统的 Vision 框架离线识别，中英文混排优先。
    static func recognize(_ image: CGImage) async throws -> [OCRLine] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap { observation -> OCRLine? in
                        guard let best = observation.topCandidates(1).first else { return nil }
                        let text = best.string
                        var boxes: [CGRect] = []
                        var index = text.startIndex
                        while index < text.endIndex {
                            let next = text.index(after: index)
                            boxes.append((try? best.boundingBox(for: index..<next))?.boundingBox ?? .null)
                            index = next
                        }
                        return OCRLine(text: text, box: observation.boundingBox, charBoxes: boxes)
                    }
                    continuation.resume(returning: sortedForReading(lines))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// 启动后在后台先跑一次识别。系统的识别模型冷启动可能要十几秒，之后每次只要零点几秒；
    /// 不预热的话，这十几秒会落在用户第一次按 ⌘E 的时候。
    static func prewarm() {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
            let size = CGSize(width: 240, height: 64)
            guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.setFillColor(.white)
            context.fill(CGRect(origin: .zero, size: size))
            // 要真的有字，识别模型才会被加载；只有空白图的话只会跑文字检测。
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: "Clasp 文字",
                attributes: [.font: NSFont.systemFont(ofSize: 28), .foregroundColor: NSColor.black]))
            context.textPosition = CGPoint(x: 16, y: 20)
            CTLineDraw(line, context)
            guard let image = context.makeImage() else { return }
            Task { _ = try? await recognize(image) }
        }
    }

    /// 按阅读顺序排序：先从上到下分行，同一行内从左到右。
    private static func sortedForReading(_ lines: [OCRLine]) -> [OCRLine] {
        let byTop = lines.sorted { $0.box.midY > $1.box.midY }
        var rows: [[OCRLine]] = []
        for line in byTop {
            if let last = rows.last, let anchor = last.first,
               abs(anchor.box.midY - line.box.midY) < min(anchor.box.height, line.box.height) * 0.5 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.flatMap { $0.sorted { $0.box.minX < $1.box.minX } }
    }
}
