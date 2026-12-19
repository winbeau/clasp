import AppKit
import Carbon.HIToolbox

/// 一个全局快捷键：虚拟键码 + 修饰键。
public struct Hotkey: Codable, Equatable, Hashable, Sendable {
    /// Carbon 虚拟键码（kVK_*），与 NSEvent.keyCode 一致。
    public var keyCode: UInt32
    /// NSEvent.ModifierFlags 的 rawValue，只保留 command / option / control / shift 四位。
    public var modifiers: UInt

    private static let allowedModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    public init(keyCode: UInt32, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(Self.allowedModifiers).rawValue
    }

    /// 从一次 keyDown 事件构造。修饰键里 command / option / control 一个都没有时返回 nil
    /// （F1–F20 功能键例外，可以不带修饰键）。
    public init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(Self.allowedModifiers)
        let code = Int(event.keyCode)
        if flags.intersection([.command, .option, .control]).isEmpty && !Self.functionKeys.contains(code) {
            return nil
        }
        self.init(keyCode: UInt32(event.keyCode), modifiers: flags)
    }

    public var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers)
    }

    /// 转成 Carbon 的修饰键掩码（cmdKey / optionKey / controlKey / shiftKey）。
    public var carbonModifiers: UInt32 {
        let flags = modifierFlags
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    /// 显示用字符串，修饰键按 ⌃⌥⇧⌘ 的顺序，后接键名，例如 "⌘1"、"⇧⌘V"、"⌥Space"、"⌃F5"。
    /// 键名按 ANSI 美式键盘的键码表给出（字母大写、数字、标点、F 键、方向键 ←→↑↓、
    /// Space、↩、⇥、⌫、⎋ 等）；表里没有的键码显示为 "Key<键码>"。
    public var displayString: String {
        let flags = modifierFlags
        var result = ""
        if flags.contains(.control) { result += "⌃" }
        if flags.contains(.option) { result += "⌥" }
        if flags.contains(.shift) { result += "⇧" }
        if flags.contains(.command) { result += "⌘" }
        let keyName = Self.keyNames[Int(keyCode)] ?? "Key\(keyCode)"
        return result + keyName
    }

    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private static let keyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_S: "S", kVK_ANSI_D: "D", kVK_ANSI_F: "F",
        kVK_ANSI_H: "H", kVK_ANSI_G: "G", kVK_ANSI_Z: "Z", kVK_ANSI_X: "X",
        kVK_ANSI_C: "C", kVK_ANSI_V: "V", kVK_ANSI_B: "B", kVK_ANSI_Q: "Q",
        kVK_ANSI_W: "W", kVK_ANSI_E: "E", kVK_ANSI_R: "R", kVK_ANSI_Y: "Y",
        kVK_ANSI_T: "T", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_6: "6", kVK_ANSI_5: "5", kVK_ANSI_Equal: "=",
        kVK_ANSI_9: "9", kVK_ANSI_7: "7", kVK_ANSI_Minus: "-", kVK_ANSI_8: "8",
        kVK_ANSI_0: "0", kVK_ANSI_RightBracket: "]", kVK_ANSI_O: "O", kVK_ANSI_U: "U",
        kVK_ANSI_LeftBracket: "[", kVK_ANSI_I: "I", kVK_ANSI_P: "P", kVK_ANSI_L: "L",
        kVK_ANSI_J: "J", kVK_ANSI_Quote: "'", kVK_ANSI_K: "K", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Backslash: "\\", kVK_ANSI_Comma: ",", kVK_ANSI_Slash: "/", kVK_ANSI_N: "N",
        kVK_ANSI_M: "M", kVK_ANSI_Period: ".", kVK_ANSI_Grave: "`", kVK_ISO_Section: "§",
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫",
        kVK_Escape: "⎋", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_DownArrow: "↓", kVK_UpArrow: "↑", kVK_Help: "Help",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
        kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
}
