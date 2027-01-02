# Changelog

All notable changes to SnapMark are documented in this file.

## [Unreleased]

## [1.7.0] - 2027-01-02

### Added
- A pencil in the editor for drawing freely with the mouse, in the chosen color and
  thickness.

### Changed
- Editor windows for small captures are slightly wider, and captures under 710 points
  wide (was 650) use the compact toolbar, to fit the extra tool.

## [1.6.0] - 2026-12-27

### Added
- The macOS screenshot actions listed in Settings can be clicked to use them. They save
  with your macOS screenshot settings, as the shortcuts do.
- Tick a macOS action in Settings to add it to the SnapMark menu.

### Changed
- The macOS shortcut list in Settings is titled "Native macOS".

## [1.5.1] - 2026-12-27

### Fixed
- The area around a screenshot in the editor follows the system's light or dark mode. It
  was always dark.
- The shortcut list in Settings no longer shifts when the mode changes while it is open.

## [1.5.0] - 2026-12-27

### Added
- The About window shows when the version last changed, after the version number, and
  links to the GitHub repo.

### Changed
- The shortcut list in Settings separates the shortcuts that work from any app from
  those that work only in the editor.
- Clicking away from the About window closes it.

### Fixed
- Menu icons are requested explicitly. macOS 27 hides them by default.
- The README listed macOS 13 as the minimum; SnapMark needs macOS 15.

## [1.4.0] - 2026-12-27

### Added
- **About SnapMark** in the menu shows the installed version and opens the standard
  macOS About window.
- Recent screenshots in the menu show a small preview.
- **Settings…** in the menu: change the capture shortcut, choose the save folder, and
  turn the previews on or off.
- Settings also lists SnapMark's shortcuts next to the screenshot shortcuts built into
  macOS, read from System Settings.
- Every menu item has an icon.

### Changed
- The save folder moved from the menu into Settings.

## [1.3.0] - 2026-12-27

### Added
- Each recent screenshot in the menu has two icons: one copies it to the clipboard, the
  other shows it in Finder. Clicking the name still reopens it in the editor.
- Curved arrows. A freshly drawn arrow shows two handles at ⅓ and ⅔ of its length;
  drag either one to bend the shaft through it, and the arrowhead turns to follow
  the curve. Each handle drag is one undo step. The handles stay until you start
  another shape or switch tools, and never appear in a copied or saved image.

### Changed
- `make build` assembles the app in `build.noindex/SnapMark.app` instead of the repo
  root, so Spotlight lists only the installed `/Applications/SnapMark.app`.

### Fixed
- SnapMark crashed while you moved the pointer or dragged a selection on the capture
  overlay. On macOS 27, asking for a new monospaced system font on every redraw
  sometimes returns no font, and drawing the coordinate or size label without one
  aborts the app. The label font is now made once and reused.
- Pasting a copied screenshot into Finder created a TIFF file. Copy now puts a PNG on
  the clipboard: same pixels, smaller file.
- With a monitor stacked above or below the main display, capturing on it froze the
  main display instead. The display is now matched by ID rather than by comparing
  frames in two different coordinate systems.
- With two editors open, Esc or ⌘C in one could close or export the other (and Esc
  meant for a new capture overlay could close an editor). Editor shortcuts now act
  only on their own window.
- Esc while typing a label closed the whole editor and lost every annotation. It
  now drops just the label being typed.
- A label still being typed was left out of the copied or saved image. Copy and Save
  now commit it first.
- Pressing the capture hotkey twice quickly could leave an orphaned overlay on screen.
  A second press is ignored while a capture is in flight.
- Two saves in the same second overwrote each other. The second now gets a `-2`
  suffix, and saves never replace an existing file.
- A label committed in the toolbar's current color rather than the color it was
  typed in, if the color changed mid-typing.

## [1.2.1] - 2026-09-16

### Fixed
- ⌘C (and ⌘S / ⌘↩) did nothing immediately after a capture on macOS 27; the editor
  window appeared but never took keyboard focus, so the shortcut went to whatever
  app was still frontmost and the Copy button had to be clicked instead.
  SnapMark dropped back to `.accessory` when the selection overlay closed and only
  then opened the editor — and macOS 27 refuses an activation request from an
  `.accessory` app. Activation policy is now owned in one place and stays
  `.regular` for as long as SnapMark has a window on screen.
- `swift build` failed after the macOS 27 upgrade: SwiftPM tried to run `actool`
  over the app bundle's asset catalog. Those resources are assembled by
  `scripts/build-app.sh`, so they are now excluded from the SwiftPM target.

### Changed
- Logging moved from `NSLog` to `os.Logger` (`Log.capture` / `Log.storage`,
  subsystem `com.snapmark.app`). On macOS 27 `NSLog` reaches only stderr, which is
  nowhere for an app launched from Finder, so every error path — failed saves,
  failed crops, denied permissions — was silent in practice.
- Replaced the deprecated `activate(ignoringOtherApps:)` with `NSApp.activate()`.

## [1.2.0] - 2026-09-01

### Added
- Configurable save folder. **Default Save Folder…** in the menu-bar glyph menu opens a
  folder picker; screenshots are written there instead of `~/Screenshots`. A
  **Reset Save Folder to Default** item appears once a custom folder is set.
  The default is used when nothing is chosen, and also when a previously chosen
  folder has been moved or deleted — a save never fails because of a stale setting.
- `ROADMAP.md`: feature backlog ranked against the native macOS screenshot stack.

## [1.1.0] - 2026-07-07

### Added
- Freeze-frame capture: ⌘⇧2 now grabs the screen the instant the hotkey fires,
  before the selection overlay appears, and crops the selection from that frozen
  bitmap. Transient UI that would otherwise vanish — open dropdowns/menus, a live
  screen share mid-frame — is preserved in the capture even though the live UI
  changes once the overlay takes focus.
- `CaptureGeometry` in SnapMarkCore: unit-tested crop geometry (AppKit Y-up →
  display-local Y-down + Retina scaling) shared by the capture pipeline.

### Changed
- Permission handling no longer preflights `CGPreflightScreenCaptureAccess` — that
  flag reads stale after each re-sign and falsely prompted when rights were fine.
  Capture is attempted directly and the alert (with a Settings deep link) shows
  only on a genuine failure.

## [1.0.2] - 2026-05-11

### Fixed
- Exported/clipboard images now use full Retina resolution instead of being
  downscaled to 1x. On 2x displays, exported PNGs are now twice the resolution.
- History items opened in editor at correct logical size instead of 2x pixel
  dimensions on Retina displays.
- HistoryStore no longer silently swallows save failures — errors are logged.
- Capture and save failures now show user-facing alert dialogs instead of
  failing silently.

### Changed
- Consolidated duplicate export logic in AnnotationViewController.
- Replaced force-unwrap on application support directory with safe fallback.

## [1.0.1] - 2026-05-11

### Fixed
- Screenshot capture offset on non-primary displays. On multi-monitor setups where
  displays have different heights (e.g. MacBook 16" + external 1080p), captures were
  shifted upward due to a coordinate system mismatch between SCDisplay.frame (CG coords)
  and NSScreen.frame (AppKit coords).
- Replaced full-display capture + manual crop with SCStreamConfiguration.sourceRect
  for simpler, more reliable region capture.
- Use actual NSScreen.backingScaleFactor instead of hardcoded 2x multiplier.

## [1.0.0] - 2026-04-10

### Added
- Initial release of SnapMark.
- Global hotkey (Cmd+Shift+2) for screen region capture.
- Annotation tools: arrow, rectangle, highlight, text.
- Copy to clipboard (Cmd+C), save to disk (Cmd+S), or both (Cmd+Return).
- Capture history in the menu bar.
- Multi-display support with per-screen dimming overlay.

### Fixed
- Double-click required to start selection on external displays.
- History menu: inline items, filename display, extension-safe truncation.
- generate-icon.swift: use relative path instead of hardcoded absolute path.
