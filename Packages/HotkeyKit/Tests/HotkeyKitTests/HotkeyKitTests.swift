import XCTest
import AppKit
import Carbon.HIToolbox
import HotkeyKit

final class HotkeyKitTests: XCTestCase {
    func testDisplayString() {
        XCTAssertEqual(
            Hotkey(keyCode: UInt32(kVK_ANSI_1), modifiers: [.command]).displayString,
            "⌘1"
        )
        XCTAssertEqual(
            Hotkey(keyCode: UInt32(kVK_ANSI_V), modifiers: [.shift, .command]).displayString,
            "⇧⌘V"
        )
        XCTAssertEqual(
            Hotkey(keyCode: UInt32(kVK_Space), modifiers: [.option]).displayString,
            "⌥Space"
        )
        XCTAssertEqual(
            Hotkey(keyCode: UInt32(kVK_F5), modifiers: [.control]).displayString,
            "⌃F5"
        )
        XCTAssertEqual(
            Hotkey(
                keyCode: UInt32(kVK_ANSI_A),
                modifiers: [.command, .option, .control, .shift]
            ).displayString,
            "⌃⌥⇧⌘A"
        )
        XCTAssertEqual(
            Hotkey(keyCode: 0x7F, modifiers: [.command]).displayString,
            "⌘Key127"
        )
    }

    func testModifiersMaskedToFourFlags() {
        let flags: NSEvent.ModifierFlags = [
            .command, .option, .control, .shift, .function, .capsLock,
        ]
        let hotkey = Hotkey(keyCode: UInt32(kVK_ANSI_A), modifiers: flags)
        let expected: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        XCTAssertEqual(hotkey.modifiers, expected.rawValue)
        XCTAssertEqual(hotkey.modifierFlags, expected)
    }

    func testCarbonModifiers() {
        let hotkey = Hotkey(
            keyCode: UInt32(kVK_ANSI_A),
            modifiers: [.command, .option, .control, .shift]
        )
        XCTAssertEqual(
            hotkey.carbonModifiers,
            UInt32(cmdKey | optionKey | controlKey | shiftKey)
        )
    }

    func testCodableRoundTrip() throws {
        let hotkey = Hotkey(keyCode: UInt32(kVK_ANSI_V), modifiers: [.shift, .command])
        let data = try JSONEncoder().encode(hotkey)
        let decoded = try JSONDecoder().decode(Hotkey.self, from: data)
        XCTAssertEqual(decoded, hotkey)
    }

    func testHotkeyCenterRegisterAndUnregister() {
        let center = HotkeyCenter.shared
        let name = "HotkeyKitTests.register"
        let hotkey = Hotkey(
            keyCode: UInt32(kVK_ANSI_1),
            modifiers: [.command, .option, .control, .shift]
        )
        center.register(name, hotkey: hotkey) {}
        XCTAssertEqual(center.hotkey(for: name), hotkey)
        center.unregister(name)
        XCTAssertNil(center.hotkey(for: name))
    }
}
