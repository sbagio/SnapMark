/// What an editor keystroke means. Kept pure so the routing rules are testable
/// without an NSEvent or a window.
public enum EditorKeyCommand: Equatable, Sendable {
    case closeEditor
    case cancelTextEditing
    case copy
    case save
    case copyAndSave
}

public enum EditorKeys {
    /// Virtual key codes (Carbon `kVK_*`), repeated here because Core has no Carbon dependency.
    public static let escape: UInt16 = 53     // kVK_Escape
    public static let c: UInt16 = 8           // kVK_ANSI_C
    public static let s: UInt16 = 1           // kVK_ANSI_S
    public static let returnKey: UInt16 = 36  // kVK_Return
    public static let keypadEnter: UInt16 = 76  // kVK_ANSI_KeypadEnter

    /// The command a keyDown maps to, or nil when the editor must leave the event alone.
    ///
    /// The editor watches keys through an app-wide local monitor, so it sees keystrokes
    /// meant for other editors and for the capture overlay; those must pass through.
    /// While a text label is being typed, Esc drops just that label rather than closing
    /// the editor and losing every annotation.
    public static func command(
        keyCode: UInt16, command: Bool, isOwnWindow: Bool, isEditingText: Bool
    ) -> EditorKeyCommand? {
        guard isOwnWindow else { return nil }
        if keyCode == escape {
            return isEditingText ? .cancelTextEditing : .closeEditor
        }
        guard command else { return nil }
        switch keyCode {
        case c:         return .copy
        case s:         return .save
        case returnKey: return .copyAndSave
        default:        return nil
        }
    }
}
