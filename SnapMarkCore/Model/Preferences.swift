import Foundation

/// User-configurable settings, stored in `UserDefaults`.
///
/// SnapMark is not sandboxed, so a plain path round-trips fine — no security-scoped
/// bookmark is needed to keep access to a folder the user picked.
///
/// The `defaults` parameter exists so tests can use a throwaway suite instead of
/// writing to the real domain.
public enum Preferences {

    private static let saveFolderKey = "snapmark.saveFolder"
    private static let captureHotkeyKey = "snapmark.captureHotkey"
    private static let showsMenuPreviewsKey = "snapmark.showsMenuPreviews"
    private static let menuSystemShortcutsKey = "snapmark.menuSystemShortcuts"

    /// Where screenshots are written. Falls back to `~/Screenshots` when the user
    /// has never chosen a folder, or when the one they chose no longer exists —
    /// a save should not fail because a folder was moved after it was picked.
    public static func saveFolder(defaults: UserDefaults = .standard) -> URL {
        guard let path = defaults.string(forKey: saveFolderKey) else {
            return ExportService.defaultDirectory()
        }
        let url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return ExportService.defaultDirectory()
        }
        return url
    }

    public static func setSaveFolder(_ url: URL, defaults: UserDefaults = .standard) {
        defaults.set(url.path, forKey: saveFolderKey)
    }

    /// Clears the choice, restoring the `~/Screenshots` default.
    public static func resetSaveFolder(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: saveFolderKey)
    }

    /// True when the user has picked a folder that is still valid — Settings uses
    /// this to decide whether Reset is worth offering.
    public static func hasCustomSaveFolder(defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: saveFolderKey) != nil
    }

    /// Whether recent screenshots in the menu show a thumbnail. On until turned off;
    /// `bool(forKey:)` alone would read a never-set key as off.
    public static func showsMenuPreviews(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: showsMenuPreviewsKey) == nil
            || defaults.bool(forKey: showsMenuPreviewsKey)
    }

    public static func setShowsMenuPreviews(_ shows: Bool, defaults: UserDefaults = .standard) {
        defaults.set(shows, forKey: showsMenuPreviewsKey)
    }

    /// The macOS screenshot actions the user added to SnapMark's menu.
    public static func menuSystemShortcuts(
        defaults: UserDefaults = .standard
    ) -> [SystemScreenshotShortcut] {
        let stored = defaults.stringArray(forKey: menuSystemShortcutsKey) ?? []
        return SystemScreenshotShortcut.allCases.filter { stored.contains($0.rawValue) }
    }

    public static func setShowsInMenu(
        _ shows: Bool, _ shortcut: SystemScreenshotShortcut, defaults: UserDefaults = .standard
    ) {
        var shown = menuSystemShortcuts(defaults: defaults).filter { $0 != shortcut }
        if shows { shown.append(shortcut) }
        defaults.set(shown.map(\.rawValue), forKey: menuSystemShortcutsKey)
    }

    /// Falls back to the standard shortcut when none was chosen or the stored one is
    /// unusable, so capturing is never left without a shortcut.
    public static func captureHotkey(defaults: UserDefaults = .standard) -> Hotkey {
        guard let stored = defaults.array(forKey: captureHotkeyKey) as? [Int], stored.count == 2,
              let keyCode = UInt16(exactly: stored[0]) else { return .standard }
        let hotkey = Hotkey(keyCode: keyCode, modifiers: Hotkey.Modifiers(rawValue: stored[1]))
        return hotkey.isAllowed ? hotkey : .standard
    }

    public static func setCaptureHotkey(_ hotkey: Hotkey, defaults: UserDefaults = .standard) {
        defaults.set([Int(hotkey.keyCode), hotkey.modifiers.rawValue], forKey: captureHotkeyKey)
    }
}
