import AppKit
import Vision

/// 一行识别结果。box 是归一化坐标（0–1，原点在图片左下）。
struct OCRLine {
    let text: String
    let box: CGRect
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
                        return OCRLine(text: best.string, box: observation.boundingBox)
                    }
                    continuation.resume(returning: sortedForReading(lines))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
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
