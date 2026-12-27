import Foundation

/// The screenshot shortcuts built into macOS, as set in System Settings. Raw values are
/// their ids in the `com.apple.symbolichotkeys` preferences.
public enum SystemScreenshotShortcut: Int, CaseIterable, Sendable {
    case saveScreen = 28
    case copyScreen = 29
    case saveArea = 30
    case copyArea = 31
    case tools = 184

    public var title: String {
        switch self {
        case .saveScreen: "Save the screen"
        case .copyScreen: "Copy the screen"
        case .saveArea:   "Save an area"
        case .copyArea:   "Copy an area"
        case .tools:      "Options and recording"
        }
    }

    private var appleDefault: Hotkey {
        switch self {
        case .saveScreen: Hotkey(keyCode: 20, modifiers: [.shift, .command])
        case .copyScreen: Hotkey(keyCode: 20, modifiers: [.control, .shift, .command])
        case .saveArea:   Hotkey(keyCode: 21, modifiers: [.shift, .command])
        case .copyArea:   Hotkey(keyCode: 21, modifiers: [.control, .shift, .command])
        case .tools:      Hotkey(keyCode: 23, modifiers: [.shift, .command])
        }
    }

    /// The user's settings, or nil if they never changed any shortcut.
    public static func storedSettings() -> [String: Any]? {
        UserDefaults.standard.persistentDomain(forName: "com.apple.symbolichotkeys")?[
            "AppleSymbolicHotKeys"] as? [String: Any]
    }

    /// Nil when the shortcut is switched off. macOS stores only shortcuts that were
    /// changed, so a missing entry means Apple's default.
    public func current(in settings: [String: Any]?) -> Hotkey? {
        guard let entry = settings?[String(rawValue)] as? [String: Any] else { return appleDefault }
        guard entry["enabled"] as? Bool != false else { return nil }
        // [character, key code, modifier flags]
        guard let value = entry["value"] as? [String: Any],
              let parameters = value["parameters"] as? [Int], parameters.count == 3 else {
            return appleDefault
        }
        let noKey = Int(UInt16.max)
        guard let keyCode = UInt16(exactly: parameters[1]), Int(keyCode) != noKey else { return nil }
        // AppKit's NSEvent.ModifierFlags bits.
        let flags: [(Int, Hotkey.Modifiers)] = [
            (1 << 17, .shift), (1 << 18, .control), (1 << 19, .option), (1 << 20, .command),
        ]
        let held = flags.filter { parameters[2] & $0.0 != 0 }.map(\.1)
        return Hotkey(keyCode: keyCode, modifiers: Hotkey.Modifiers(held))
    }
}
