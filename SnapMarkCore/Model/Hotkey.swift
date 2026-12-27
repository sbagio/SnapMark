/// A global keyboard shortcut. Stores the physical key rather than its character, so it
/// keeps working when the keyboard layout changes.
public struct Hotkey: Equatable, Sendable {

    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option  = Modifiers(rawValue: 1 << 1)
        public static let shift   = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    public let keyCode: UInt16
    public let modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// ⇧⌘2. Key code 19 is kVK_ANSI_2.
    public static let standard = Hotkey(keyCode: 19, modifiers: [.shift, .command])

    /// F1 to F20, by virtual key code (Carbon `kVK_F*`).
    public static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14",
        113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    /// A global shortcut is taken from every app, so an ordinary key needs ⌘, ⌥ or ⌃:
    /// on its own, or with only ⇧, it could no longer be typed anywhere.
    public var isAllowed: Bool {
        !modifiers.isDisjoint(with: [.command, .option, .control])
            || Self.functionKeys[keyCode] != nil
    }

    public func displayString(keyLabel: String) -> String {
        let symbols: [(Modifiers, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + keyLabel
    }
}
