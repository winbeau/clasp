import AppKit
import AVFoundation
import ScreenCaptureKit

/// 框选区域录屏：ScreenCaptureKit 采集 + SCRecordingOutput 直接写 MP4。
final class RecordController: NSObject, SCStreamDelegate, SCStreamOutput, SCRecordingOutputDelegate {
    static let shared = RecordController()

    private(set) var isRecording = false
    private var isStarting = false
    /// 正在录制或正在启动。
    var isBusy: Bool { isRecording || isStarting }
    /// 录制状态变化时调用（用来切换菜单栏图标）。
    var onStateChange: (() -> Void)?

    private var stream: SCStream?
    private var recordingOutput: SCRecordingOutput?
    private var outputURL: URL?
    private var hud: RecordingHUD?
    private let sampleQueue = DispatchQueue(label: "clasp.record.samples")

    /// rect 是 Cocoa 全局坐标，必须落在 screen 内。
    func start(screen: NSScreen, rect: CGRect) {
        guard !isBusy else { return }
        isStarting = true
        onStateChange?()
        let hud = RecordingHUD(region: rect, screen: screen) { [weak self] in self?.stop() }
        hud.show()
        self.hud = hud

        Task { @MainActor in
            do {
                try await self.begin(screen: screen, rect: rect, hud: hud)
                self.isRecording = true
                hud.markStarted()
            } catch {
                hud.close()
                self.hud = nil
                self.stream = nil
                self.recordingOutput = nil
                NSLog("Clasp: 录屏失败 %@", "\(error)")
                Toast.show("录屏失败", symbol: "exclamationmark.triangle.fill")
            }
            self.isStarting = false
            self.onStateChange?()
        }
    }

    private func begin(screen: NSScreen, rect: CGRect, hud: RecordingHUD) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else {
            throw CocoaError(.featureUnsupported)
        }
        // 红框和控制条不能录进去。
        let hudIDs = Set(hud.windowNumbers.map { CGWindowID($0) })
        let excluded = content.windows.filter { hudIDs.contains($0.windowID) }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)

        let prefs = Prefs.shared
        let scale = screen.backingScaleFactor
        let config = SCStreamConfiguration()
        // sourceRect 用屏幕自己的坐标系：单位是点，原点在这块屏幕的左上角。
        config.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                   width: rect.width, height: rect.height)
        // H.264 要求宽高是偶数。
        config.width = max(2, Int(rect.width * scale) / 2 * 2)
        config.height = max(2, Int(rect.height * scale) / 2 * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, prefs.recordFPS)))
        config.showsCursor = prefs.recordShowCursor
        config.capturesAudio = prefs.recordSystemAudio
        config.excludesCurrentProcessAudio = true
        config.queueDepth = 6

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        if prefs.recordSystemAudio {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
        }

        let url = prefs.outputURL(ext: "mp4")
        let recordingConfig = SCRecordingOutputConfiguration()
        recordingConfig.outputURL = url
        recordingConfig.videoCodecType = .h264
        recordingConfig.outputFileType = .mp4
        let output = SCRecordingOutput(configuration: recordingConfig, delegate: self)
        try stream.addRecordingOutput(output)

        self.stream = stream
        self.recordingOutput = output
        self.outputURL = url
        try await stream.startCapture()
    }

    func stop() {
        guard isRecording, let stream else { return }
        isRecording = false
        hud?.close()
        hud = nil
        onStateChange?()
        Task { @MainActor in
            try? await stream.stopCapture()
            // 正常情况下写完文件会走 recordingOutputDidFinishRecording；这里兜底，避免回调没来时没有任何提示。
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            self.finalize(error: nil)
        }
    }

    /// 收尾只做一次：提示保存结果并在访达里显示。
    private func finalize(error: Error?) {
        guard let url = outputURL else { return }
        outputURL = nil
        stream = nil
        recordingOutput = nil
        if isRecording {
            // 采集被系统中断（例如用户在菜单栏里点了停止共享）。
            isRecording = false
            hud?.close()
            hud = nil
            onStateChange?()
        }
        if let error {
            NSLog("Clasp: 录屏失败 %@", "\(error)")
            Toast.show("录屏失败", symbol: "exclamationmark.triangle.fill")
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            NSLog("Clasp: 录屏失败 %@", "没有生成文件")
            Toast.show("录屏失败", symbol: "exclamationmark.triangle.fill")
            return
        }
        Toast.show("已保存")
        if Prefs.shared.revealAfterRecord {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: - ScreenCaptureKit 回调（不在主线程）

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // 画面由 SCRecordingOutput 直接写文件，这里不需要处理。
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            guard self.isRecording else { return }
            self.finalize(error: error)
        }
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        DispatchQueue.main.async { self.finalize(error: nil) }
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        DispatchQueue.main.async { self.finalize(error: error) }
    }
}
