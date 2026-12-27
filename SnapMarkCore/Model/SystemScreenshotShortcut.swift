import Foundation

/// The screenshot shortcuts built into macOS, as set in System Settings. Raw values are
/// stored in SnapMark's preferences, so they must not change.
public enum SystemScreenshotShortcut: String, CaseIterable, Sendable {
    case saveScreen
    case copyScreen
    case saveArea
    case saveWindow
    case copyArea
    case tools

    /// The shortcut's id in the `com.apple.symbolichotkeys` preferences. A window has none
    /// of its own: it is the area shortcut, then Space.
    private var settingsID: Int {
        switch self {
        case .saveScreen:            28
        case .copyScreen:            29
        case .saveArea, .saveWindow: 30
        case .copyArea:              31
        case .tools:                 184
        }
    }

    public var title: String {
        switch self {
        case .saveScreen: "Save the screen"
        case .copyScreen: "Copy the screen"
        case .saveArea:   "Save an area"
        case .saveWindow: "Save a window"
        case .copyArea:   "Copy an area"
        case .tools:      "Options and recording"
        }
    }

    public var symbolName: String {
        switch self {
        case .saveScreen, .copyScreen: "display"
        case .saveArea, .copyArea:     "rectangle.dashed"
        case .saveWindow:              "macwindow"
        case .tools:                   "slider.horizontal.3"
        }
    }

    /// What `/usr/sbin/screencapture` needs to do the same as the shortcut. Nil for the
    /// tools, which are an app of their own.
    public var captureArguments: [String]? {
        // -p saves with the user's macOS screenshot settings: folder, format, thumbnail.
        // -c copies, -i lets the user pick, -W starts by picking a window.
        switch self {
        case .saveScreen: ["-p"]
        case .copyScreen: ["-c"]
        case .saveArea:   ["-i", "-p"]
        case .saveWindow: ["-i", "-W", "-p"]
        case .copyArea:   ["-i", "-c"]
        case .tools:      nil
        }
    }

    private var appleDefault: Hotkey {
        switch self {
        case .saveScreen: Hotkey(keyCode: 20, modifiers: [.shift, .command])
        case .copyScreen: Hotkey(keyCode: 20, modifiers: [.control, .shift, .command])
        case .saveArea, .saveWindow: Hotkey(keyCode: 21, modifiers: [.shift, .command])
        case .copyArea:   Hotkey(keyCode: 21, modifiers: [.control, .shift, .command])
        case .tools:      Hotkey(keyCode: 23, modifiers: [.shift, .command])
        }
    }

    /// The user's settings, or nil if they never changed any shortcut.
    public static func storedSettings() -> [String: Any]? {
        UserDefaults.standard.persistentDomain(forName: "com.apple.symbolichotkeys")?[
            "AppleSymbolicHotKeys"] as? [String: Any]
    }

    /// The keys to press, for display. Nil when the shortcut is switched off.
    public func keys(in settings: [String: Any]?, display: (Hotkey) -> String) -> String? {
        guard let keys = current(in: settings).map(display) else { return nil }
        return self == .saveWindow ? "\(keys), then Space" : keys
    }

    /// Nil when the shortcut is switched off. macOS stores only shortcuts that were
    /// changed, so a missing entry means Apple's default.
    public func current(in settings: [String: Any]?) -> Hotkey? {
        guard let entry = settings?[String(settingsID)] as? [String: Any] else { return appleDefault }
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
