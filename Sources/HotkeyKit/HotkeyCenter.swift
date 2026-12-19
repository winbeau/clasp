import AppKit
import Carbon.HIToolbox
import Dispatch

/// 用 Carbon 的 RegisterEventHotKey 注册系统级全局快捷键。只在主线程使用。
public final class HotkeyCenter {
    public static let shared = HotkeyCenter()

    /// 置为 true 时临时注销所有已登记的快捷键（录制新快捷键时用），置回 false 时重新注册。
    public var isPaused = false {
        didSet {
            if isPaused {
                for name in Array(registrations.keys) {
                    if var registration = registrations[name], let ref = registration.ref {
                        _ = UnregisterEventHotKey(ref)
                        registration.ref = nil
                        registrations[name] = registration
                    }
                }
            } else {
                for name in Array(registrations.keys) {
                    activate(name)
                }
            }
        }
    }

    private struct Registration {
        let hotkey: Hotkey
        let handler: () -> Void
        var ref: EventHotKeyRef?
        let id: UInt32
    }

    private static let signature: OSType = 0x484B4954 // 'HKIT'

    private var registrations: [String: Registration] = [:]
    private var nextID: UInt32 = 0
    private var eventHandler: EventHandlerRef?

    private init() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        _ = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event = event, let userData = userData else { return noErr }
                let center = Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue()
                return center.handleEvent(event)
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
    }

    @discardableResult
    private func activate(_ name: String) -> Bool {
        guard var registration = registrations[name], registration.ref == nil else { return false }
        let hotkey = registration.hotkey
        var ref: EventHotKeyRef?
        let hotkeyID = EventHotKeyID(signature: Self.signature, id: registration.id)
        let status = RegisterEventHotKey(
            hotkey.keyCode,
            hotkey.carbonModifiers,
            hotkeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref = ref else { return false }
        registration.ref = ref
        registrations[name] = registration
        return true
    }

    private func handleEvent(_ event: EventRef) -> OSStatus {
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr, hotKeyID.signature == Self.signature else { return noErr }
        guard let registration = registrations.values.first(where: { $0.id == hotKeyID.id }) else {
            return noErr
        }
        let handler = registration.handler
        DispatchQueue.main.async { handler() }
        return noErr
    }

    /// 为某个名字登记快捷键和回调，回调在主线程执行。同名的旧登记先被注销。
    /// hotkey 为 nil 表示只注销。返回是否注册成功（被别的程序占用时返回 false，
    /// 此时登记仍然保留，isPaused 恢复时会再试一次）。
    @discardableResult
    public func register(_ name: String, hotkey: Hotkey?, handler: @escaping () -> Void) -> Bool {
        unregister(name)
        guard let hotkey = hotkey else { return true }
        nextID &+= 1
        registrations[name] = Registration(hotkey: hotkey, handler: handler, ref: nil, id: nextID)
        if isPaused { return false }
        return activate(name)
    }

    public func unregister(_ name: String) {
        guard let registration = registrations.removeValue(forKey: name) else { return }
        if let ref = registration.ref {
            _ = UnregisterEventHotKey(ref)
        }
    }

    public func unregisterAll() {
        for name in Array(registrations.keys) {
            unregister(name)
        }
    }

    /// 当前登记在某个名字下的快捷键。
    public func hotkey(for name: String) -> Hotkey? {
        registrations[name]?.hotkey
    }
}
