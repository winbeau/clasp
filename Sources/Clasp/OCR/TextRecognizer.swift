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
                continuation.resume(with: Result { try recognizeRecovering(image) })
            }
        }
    }

    /// 在当前进程里识别一次，同步执行。
    static func recognizeInProcess(_ image: CGImage) throws -> [OCRLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        #if DEBUG
        let start = CFAbsoluteTimeGetCurrent()
        defer { NSLog("TIMING ocr %dx%d took %.0f ms", image.width, image.height, (CFAbsoluteTimeGetCurrent() - start) * 1000) }
        #endif
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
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
        return sortedForReading(lines)
    }

    // MARK: - 失败后的恢复

    /// 系统把编译好的识别模型放在本应用的缓存目录里（见 ModelCache）。这个目录被清掉之后，
    /// 已经加载过模型的进程每次识别都会立刻报错，而且不会自己重新编译；文件回到原处就立刻恢复。
    /// 所以平时留一份备份，失败时先拷回去重试（几十毫秒）。备份也用不上时（比如系统升级后模型变了），
    /// 再启动自己的可执行文件作为辅助进程：新进程会重新编译，要十几秒。
    private static let recoveryLock = NSLock()

    private static func recognizeRecovering(_ image: CGImage) throws -> [OCRLine] {
        do {
            let lines = try recognizeInProcess(image)
            ModelCache.save()
            return lines
        } catch {
            // 同时失败的几次识别排队，前一次修好之后，后面的直接在进程内完成。
            recoveryLock.lock()
            defer { recoveryLock.unlock() }
            let restored = ModelCache.restore()
            NSLog("Clasp: 文字识别失败（%@），%@", "\(error)", restored ? "已从备份恢复模型缓存" : "没有可用的备份")
            if let lines = try? recognizeInProcess(image) { return lines }
            let lines = try recognizeInHelper(image)
            ModelCache.save()
            return lines
        }
    }

    private struct WireLine: Codable {
        var text: String
        var box: [Double]
        /// 每个字符 [x, y, 宽, 高]；取不到位置的字符是空数组。
        var chars: [[Double]]
    }

    private static func numbers(_ r: CGRect) -> [Double] {
        r.isNull ? [] : [r.minX, r.minY, r.width, r.height].map { Double($0) }
    }

    private static func rect(_ n: [Double]) -> CGRect {
        n.count == 4 ? CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) : .null
    }

    private static func recognizeInHelper(_ image: CGImage) throws -> [OCRLine] {
        guard let executable = Bundle.main.executableURL, let png = ImageIO.data(image, format: "png") else {
            throw CocoaError(.fileWriteUnknown)
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("clasp-ocr-\(UUID().uuidString).png")
        try png.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let process = Process()
        process.executableURL = executable
        process.arguments = [helperFlag, file.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        // 模型要重新编译时可能要十几秒；超过两分钟就放弃。
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 120, execute: watchdog)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
        return try JSONDecoder().decode([WireLine].self, from: data).map {
            OCRLine(text: $0.text, box: rect($0.box), charBoxes: $0.chars.map(rect))
        }
    }

    static let helperFlag = "--recognize-text"

    /// 辅助进程的入口：识别参数里给的图片文件，把结果以 JSON 写到标准输出。返回值是进程的退出码。
    static func runHelper(imagePath: String) -> Int32 {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: imagePath) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let lines = try? recognizeInProcess(image),
              let data = try? JSONEncoder().encode(lines.map {
                  WireLine(text: $0.text, box: numbers($0.box), chars: $0.charBoxes.map(numbers))
              }) else { return 1 }
        FileHandle.standardOutput.write(data)
        return 0
    }

    /// 在后台跑一次小图识别。有两个用处：
    /// 启动后先加载识别模型（冷启动可能要十几秒，不预热的话会落在用户第一次识别的时候）；
    /// 开始截图时顺便确认识别还能用，坏了就趁用户还在框选先开始恢复。
    static func prewarm(after delay: TimeInterval = 2) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) {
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
            _ = try? recognizeRecovering(image)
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

/// 识别模型编译结果的备份。
/// 系统的位置是 ~/Library/Caches/<bundle id>/com.apple.e5rt.e5bundlecache/<系统版本>/<模型>/<配置>.bundle，
/// 每个只有几十 KB。缓存目录随时可能被系统或清理工具清空，所以在 Application Support 里留一份。
private enum ModelCache {
    private static let lock = NSLock()
    private static let files = FileManager.default

    private static let live: URL? = Bundle.main.bundleIdentifier.map {
        files.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent($0, isDirectory: true)
            .appendingPathComponent("com.apple.e5rt.e5bundlecache", isDirectory: true)
    }

    private static let backup = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Clasp/ModelCache", isDirectory: true)

    /// 目录里已经编译完成的模型包，相对路径。正在写入的临时目录不算。
    private static func bundles(in root: URL) -> Set<String> {
        var found = Set<String>()
        for build in (try? files.contentsOfDirectory(atPath: root.path)) ?? [] {
            for model in (try? files.contentsOfDirectory(atPath: root.appendingPathComponent(build).path)) ?? [] {
                let names = (try? files.contentsOfDirectory(atPath: root.appendingPathComponent("\(build)/\(model)").path)) ?? []
                for name in names where name.hasSuffix(".bundle") && !name.contains(".tmp.") {
                    found.insert("\(build)/\(model)/\(name)")
                }
            }
        }
        return found
    }

    /// 把 from 里有、to 里没有的模型包拷过去，返回拷了几个。先拷成临时名字再改名，不会留下半个包。
    private static func copyMissing(from: URL, to: URL) -> Int {
        var copied = 0
        for path in bundles(in: from).subtracting(bundles(in: to)) {
            let target = to.appendingPathComponent(path)
            let partial = target.appendingPathExtension("partial")
            do {
                try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? files.removeItem(at: partial)
                try files.copyItem(at: from.appendingPathComponent(path), to: partial)
                try files.moveItem(at: partial, to: target)
                copied += 1
            } catch {
                try? files.removeItem(at: partial)
            }
        }
        return copied
    }

    /// 识别成功之后调用：让备份和系统缓存保持一致。没有变化时只是列三层目录。
    static func save() {
        guard let live else { return }
        lock.lock()
        defer { lock.unlock() }
        let current = bundles(in: live)
        guard !current.isEmpty else { return }
        for stale in bundles(in: backup).subtracting(current) {
            try? files.removeItem(at: backup.appendingPathComponent(stale))
        }
        _ = copyMissing(from: live, to: backup)
    }

    /// 把备份里有、系统缓存里没有的模型包放回去。有东西放回去时返回 true。
    static func restore() -> Bool {
        guard let live else { return false }
        lock.lock()
        defer { lock.unlock() }
        return copyMissing(from: backup, to: live) > 0
    }
}
