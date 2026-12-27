import Carbon
import AppKit
import SnapMarkCore

/// Registers the global capture shortcut using the Carbon EventHotKey API.
/// Does NOT require Accessibility permission — works purely at the Carbon event layer.
@MainActor
final class HotkeyManager {

    enum ChangeError: Error, LocalizedError {
        case needsModifier
        case usedByMacOS
        case unavailable

        var errorDescription: String? {
            switch self {
            case .needsModifier: "Add \u{2318}, \u{2325} or \u{2303} to the shortcut."
            case .usedByMacOS:   "macOS already uses that shortcut."
            case .unavailable:   "That shortcut isn\u{2019}t available."
            }
        }
    }

    var onFire: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    // We need a way to route the C callback back to this Swift object.
    // Store a raw pointer in a static so the C callback can reach it.
    private static var shared: HotkeyManager?

    func start() {
        HotkeyManager.shared = self

        // Install event handler on the application event target
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, _, _) -> OSStatus in
                // Route to main thread; Carbon callbacks are on the main thread already
                // when using NSApplicationMain, but be explicit.
                DispatchQueue.main.async {
                    HotkeyManager.shared?.onFire?()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        guard status == noErr else {
            Log.capture.error("Failed to install hotkey event handler: \(status, privacy: .public)")
            return
        }
        resume()
    }

    func stop() {
        suspend()
        if let ref = eventHandlerRef {
            RemoveEventHandler(ref)
            eventHandlerRef = nil
        }
        HotkeyManager.shared = nil
    }

    // MARK: - Changing the shortcut

    /// Releases the shortcut while a new one is typed; otherwise pressing the current
    /// one would start a capture instead of being recorded.
    func suspend() {
        guard let ref = hotKeyRef else { return }
        UnregisterEventHotKey(ref)
        hotKeyRef = nil
    }

    /// Registers the saved shortcut, if it isn't already.
    func resume() {
        guard hotKeyRef == nil else { return }
        register(Preferences.captureHotkey())
    }

    /// Switches to `hotkey` and saves it, or throws and keeps the current one.
    func change(to hotkey: Hotkey) throws {
        guard hotkey.isAllowed else { throw ChangeError.needsModifier }
        // Registering one of these succeeds, but macOS acts on it first.
        guard !Self.isUsedByMacOS(hotkey) else { throw ChangeError.usedByMacOS }
        suspend()
        guard register(hotkey) else {
            resume()
            throw ChangeError.unavailable
        }
        Preferences.setCaptureHotkey(hotkey)
    }

    @discardableResult
    private func register(_ hotkey: Hotkey) -> Bool {
        let status = RegisterEventHotKey(
            UInt32(hotkey.keyCode),
            hotkey.carbonModifiers,
            EventHotKeyID(signature: 0x534D_4832, id: 1), // 'SMH2'
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard status == noErr else {
            hotKeyRef = nil
            Log.capture.error("Failed to register hotkey: \(status, privacy: .public)")
            return false
        }
        return true
    }

    private static func isUsedByMacOS(_ hotkey: Hotkey) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let entries = list?.takeRetainedValue() as? [[String: Any]] else {
            Log.capture.error("Could not read the macOS shortcut list")
            return false
        }
        return entries.contains { entry in
            entry[kHISymbolicHotKeyEnabled] as? Bool == true
                && entry[kHISymbolicHotKeyCode] as? Int == Int(hotkey.keyCode)
                && entry[kHISymbolicHotKeyModifiers] as? Int == Int(hotkey.carbonModifiers)
        }
    }
}

// MARK: - Hotkey, Carbon and AppKit side

extension Hotkey {

    init(event: NSEvent) {
        let pairs: [(NSEvent.ModifierFlags, Modifiers)] = [
            (.control, .control), (.option, .option), (.shift, .shift), (.command, .command),
        ]
        let held = pairs.filter { event.modifierFlags.contains($0.0) }.map(\.1)
        self.init(keyCode: event.keyCode, modifiers: Modifiers(held))
    }

    var carbonModifiers: UInt32 {
        let pairs: [(Modifiers, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        return UInt32(pairs.filter { modifiers.contains($0.0) }.reduce(0) { $0 | $1.1 })
    }

    /// For example "⇧⌘2".
    @MainActor
    var displayString: String { displayString(keyLabel: keyLabel) }

    private static let namedKeys: [Int: String] = [
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌅", kVK_Tab: "⇥", kVK_Space: "Space",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    ]

    /// Uses the Latin layout, as macOS menus do, so the label is the same while typing
    /// in Hebrew.
    @MainActor
    private var keyLabel: String {
        if let name = Self.namedKeys[Int(keyCode)] ?? Self.functionKeys[keyCode] { return name }
        let fallback = "Key \(keyCode)"
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, keyCode,
                UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeys, characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return fallback }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}
