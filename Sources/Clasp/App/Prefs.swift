import AppKit
import Carbon.HIToolbox
import Combine
import HotkeyKit

/// 可以绑定全局快捷键的动作。
enum HotkeyAction: String, CaseIterable, Identifiable {
    case screenshot, record, history, pinClipboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screenshot: "框选截图"
        case .record: "框选录屏"
        case .history: "剪贴板历史"
        case .pinClipboard: "贴出剪贴板内容"
        }
    }

    var defaultHotkey: Hotkey? {
        switch self {
        case .screenshot: Hotkey(keyCode: UInt32(kVK_ANSI_1), modifiers: .command)
        case .record: Hotkey(keyCode: UInt32(kVK_ANSI_2), modifiers: .command)
        case .history: Hotkey(keyCode: UInt32(kVK_ANSI_V), modifiers: [.command, .shift])
        case .pinClipboard: nil
        }
    }
}

/// 用户设置，存在 UserDefaults 里。
final class Prefs: ObservableObject {
    static let shared = Prefs()

    private let d = UserDefaults.standard

    @Published var maxHistory: Int { didSet { d.set(maxHistory, forKey: "maxHistory") } }
    @Published var capturesText: Bool { didSet { d.set(capturesText, forKey: "capturesText") } }
    @Published var capturesImages: Bool { didSet { d.set(capturesImages, forKey: "capturesImages") } }
    @Published var autoPaste: Bool { didSet { d.set(autoPaste, forKey: "autoPaste") } }
    @Published var smartDetect: Bool { didSet { d.set(smartDetect, forKey: "smartDetect") } }
    @Published var imageFormat: String { didSet { d.set(imageFormat, forKey: "imageFormat") } }
    @Published var saveDirectory: String { didSet { d.set(saveDirectory, forKey: "saveDirectory") } }
    @Published var recordFPS: Int { didSet { d.set(recordFPS, forKey: "recordFPS") } }
    @Published var recordSystemAudio: Bool { didSet { d.set(recordSystemAudio, forKey: "recordSystemAudio") } }
    @Published var recordShowCursor: Bool { didSet { d.set(recordShowCursor, forKey: "recordShowCursor") } }
    @Published var revealAfterRecord: Bool { didSet { d.set(revealAfterRecord, forKey: "revealAfterRecord") } }

    /// 每个动作当前生效的快捷键；没有条目表示未绑定。
    @Published private(set) var hotkeys: [HotkeyAction: Hotkey] = [:]
    /// 注册失败（被别的程序占用）的动作。
    @Published var hotkeyConflicts: Set<HotkeyAction> = []

    private init() {
        d.register(defaults: [
            "maxHistory": 300,
            "capturesText": true,
            "capturesImages": true,
            "autoPaste": true,
            "smartDetect": true,
            "imageFormat": "png",
            "recordFPS": 30,
            "recordSystemAudio": false,
            "recordShowCursor": true,
            "revealAfterRecord": true,
        ])
        maxHistory = d.integer(forKey: "maxHistory")
        capturesText = d.bool(forKey: "capturesText")
        capturesImages = d.bool(forKey: "capturesImages")
        autoPaste = d.bool(forKey: "autoPaste")
        smartDetect = d.bool(forKey: "smartDetect")
        imageFormat = d.string(forKey: "imageFormat") ?? "png"
        saveDirectory = d.string(forKey: "saveDirectory") ?? Prefs.defaultSaveDirectory
        recordFPS = d.integer(forKey: "recordFPS")
        recordSystemAudio = d.bool(forKey: "recordSystemAudio")
        recordShowCursor = d.bool(forKey: "recordShowCursor")
        revealAfterRecord = d.bool(forKey: "revealAfterRecord")

        for action in HotkeyAction.allCases {
            let key = "hotkey.\(action.rawValue)"
            if let data = d.data(forKey: key) {
                // 空数据表示用户主动清除了这个快捷键。
                if let hk = try? JSONDecoder().decode(Hotkey.self, from: data) { hotkeys[action] = hk }
            } else if let hk = action.defaultHotkey {
                hotkeys[action] = hk
            }
        }
    }

    static var defaultSaveDirectory: String {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return pictures.appendingPathComponent("Clasp").path
    }

    func setHotkey(_ hotkey: Hotkey?, for action: HotkeyAction) {
        let key = "hotkey.\(action.rawValue)"
        if let hotkey, let data = try? JSONEncoder().encode(hotkey) {
            d.set(data, forKey: key)
            hotkeys[action] = hotkey
        } else {
            d.set(Data(), forKey: key)
            hotkeys[action] = nil
        }
    }

    /// 保存目录的 URL，不存在时创建。
    func saveDirectoryURL() -> URL {
        let url = URL(fileURLWithPath: (saveDirectory as NSString).expandingTildeInPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 生成形如 “Clasp 2026-12-19 11.03.22.png” 的输出路径。
    func outputURL(ext: String) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return saveDirectoryURL().appendingPathComponent("Clasp \(f.string(from: Date())).\(ext)")
    }
}
