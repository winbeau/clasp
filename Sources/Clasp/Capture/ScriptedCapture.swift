import AppKit

/// 不出遮罩，直接按给定区域截图或录屏，给脚本和启动器用：
///
///     clasp://screenshot?rect=x,y,宽,高&do=save|copy|pin    （do 缺省为 save）
///     clasp://record?rect=x,y,宽,高&seconds=5               （不给 seconds 就一直录到手动停止）
///
/// rect 的单位是点，原点在主屏左上角，和 `screencapture -R` 一致。
enum ScriptedCapture {
    /// URL 里带 rect 时接管并返回 true；不带时返回 false，调用方走平常的框选流程。
    static func handle(_ url: URL, mode: CaptureMode) -> Bool {
        var query: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            query[item.name] = item.value
        }
        guard let text = query["rect"] else { return false }

        let n = text.split(separator: ",").compactMap { Double($0) }
        guard n.count == 4, n[2] >= 1, n[3] >= 1 else {
            Toast.show("rect 格式：x,y,宽,高", symbol: "exclamationmark.triangle.fill")
            return true
        }
        // 转成 Cocoa 全局坐标；落在哪块屏幕就用哪块，超出屏幕的部分裁掉。
        let cocoa = Geo.flip(CGRect(x: n[0], y: n[1], width: n[2], height: n[3]))
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(cocoa) }) else {
            Toast.show("区域不在屏幕内", symbol: "exclamationmark.triangle.fill")
            return true
        }
        let rect = cocoa.intersection(screen.frame).snapped
        guard CaptureSession.current == nil, !RecordController.shared.isBusy else { return true }
        guard ScreenGrabber.requestPermission() else {
            Toast.show(ScreenGrabber.permissionHint, symbol: "lock.shield")
            return true
        }

        switch mode {
        case .record:
            RecordController.shared.start(screen: screen, rect: rect)
            if let seconds = query["seconds"].flatMap(Double.init), seconds > 0 {
                stopRecording(after: seconds)
            }
        case .screenshot:
            let action = query["do"] ?? "save"
            Task { @MainActor in
                do {
                    let shots = try await ScreenGrabber.grabAll(only: screen)
                    guard let shot = shots.first(where: { $0.screen.displayID == screen.displayID }) else { return }
                    let s = shot.scale
                    let pixels = CGRect(x: (rect.minX - screen.frame.minX) * s, y: (screen.frame.maxY - rect.maxY) * s,
                                        width: rect.width * s, height: rect.height * s).integral
                    guard let image = shot.image.cropping(to: pixels) else { return }
                    switch action {
                    case "copy":
                        ImageIO.copyToPasteboard(image, scale: s)
                        Toast.show("已复制")
                    case "pin":
                        PinManager.shared.pin(image: ImageIO.detached(image), scale: s, at: rect)
                    default:
                        ImageIO.saveWithToast(image)
                    }
                } catch {
                    NSLog("Clasp: 截图失败 %@", "\(error)")
                    Toast.show("截图失败", symbol: "exclamationmark.triangle.fill")
                }
            }
        }
        return true
    }

    /// 从真正开始录制算起，录满 seconds 秒后停止。启动失败（既没在启动也没在录）就不再等。
    private static func stopRecording(after seconds: Double) {
        let recorder = RecordController.shared
        if recorder.isRecording {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { recorder.stop() }
        } else if recorder.isBusy {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { stopRecording(after: seconds) }
        }
    }
}
