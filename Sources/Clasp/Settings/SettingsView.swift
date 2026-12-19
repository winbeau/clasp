import AppKit
import Combine
import HotkeyKit
import ServiceManagement
import SwiftUI

final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    /// 「清空历史」按钮的实现，由 AppDelegate 注入。
    var onClearHistory: () -> Void = {}
    private var window: NSWindow?

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(onClearHistory: { [weak self] in self?.onClearHistory() }))
            let window = NSWindow(contentViewController: host)
            window.title = "Clasp 设置"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // 录制快捷键时关窗，确保全局快捷键恢复。
        HotkeyCenter.shared.isPaused = false
    }
}

struct SettingsView: View {
    @ObservedObject private var prefs = Prefs.shared
    let onClearHistory: () -> Void

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var screenGranted = CGPreflightScreenCaptureAccess()
    @State private var accessibilityGranted = AXIsProcessTrusted()
    @State private var confirmClear = false
    private let tick = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("通用") {
                Toggle("登录时自动启动", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
            }

            Section("剪贴板") {
                Toggle("记录文本", isOn: $prefs.capturesText)
                Toggle("记录图片", isOn: $prefs.capturesImages)
                Picker("保留条数", selection: $prefs.maxHistory) {
                    ForEach([100, 300, 500, 1000], id: \.self) { Text("\($0) 条").tag($0) }
                }
                Toggle("选中后自动粘贴到当前应用", isOn: $prefs.autoPaste)
                LabeledContent("历史记录") {
                    Button("清空…", role: .destructive) { confirmClear = true }
                }
            }

            Section("截图与贴图") {
                Toggle("智能框选窗口和界面元素", isOn: $prefs.smartDetect)
                Picker("保存格式", selection: $prefs.imageFormat) {
                    Text("PNG").tag("png")
                    Text("JPEG").tag("jpg")
                }
                LabeledContent("保存位置") {
                    HStack {
                        Text((prefs.saveDirectory as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("选择…", action: chooseDirectory)
                    }
                }
            }

            Section("录屏") {
                Picker("帧率", selection: $prefs.recordFPS) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                Toggle("录制系统声音", isOn: $prefs.recordSystemAudio)
                Toggle("显示鼠标指针", isOn: $prefs.recordShowCursor)
                Toggle("结束后在访达中显示", isOn: $prefs.revealAfterRecord)
            }

            Section {
                ForEach(HotkeyAction.allCases) { action in
                    LabeledContent(action.title) { HotkeyRecorder(action: action) }
                }
            } header: {
                Text("快捷键")
            } footer: {
                Text("框选之后：↩ 复制，⌘T 贴到桌面，⌘E 识别文字，⌘S 保存，Esc 取消；滚轮切换智能框选的层级。")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("权限") {
                permissionRow("屏幕录制", detail: "截图和录屏需要", granted: screenGranted) {
                    CGRequestScreenCaptureAccess()
                    openPrivacyPane("Privacy_ScreenCapture")
                }
                permissionRow("辅助功能", detail: "自动粘贴、识别界面元素需要", granted: accessibilityGranted) {
                    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                    AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                    openPrivacyPane("Privacy_Accessibility")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 660)
        .onReceive(tick) { _ in
            screenGranted = CGPreflightScreenCaptureAccess()
            accessibilityGranted = AXIsProcessTrusted()
        }
        .confirmationDialog("清空剪贴板历史？", isPresented: $confirmClear) {
            Button("清空（保留置顶）", role: .destructive, action: onClearHistory)
        } message: {
            Text("置顶的条目会保留。")
        }
    }

    private func permissionRow(_ title: String, detail: String, granted: Bool, request: @escaping () -> Void) -> some View {
        LabeledContent {
            if granted {
                Label("已授权", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button("去授权…", action: request)
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }

    private func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "选择"
        panel.directoryURL = URL(fileURLWithPath: prefs.saveDirectory)
        if panel.runModal() == .OK, let url = panel.url {
            prefs.saveDirectory = url.path
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Toast.show("设置登录启动失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// 点击后按下新的组合键来录制快捷键。
private struct HotkeyRecorder: View {
    let action: HotkeyAction
    @ObservedObject private var prefs = Prefs.shared
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            if prefs.hotkeyConflicts.contains(action), !recording {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("这个快捷键注册失败，可能被其他程序占用")
            }
            Button {
                if recording { stop() } else { start() }
            } label: {
                Text(recording ? "按下快捷键…" : (prefs.hotkeys[action]?.displayString ?? "未设置"))
                    .frame(minWidth: 88)
            }
            if prefs.hotkeys[action] != nil, !recording {
                Button { prefs.setHotkey(nil, for: action) } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
                .help("清除")
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        // 先停掉全局快捷键，否则按下已注册的组合键会直接触发功能。
        HotkeyCenter.shared.isPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
            } else if let hotkey = Hotkey(event: event) {
                stop()
                prefs.setHotkey(hotkey, for: action)
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            HotkeyCenter.shared.isPaused = false
        }
    }
}
