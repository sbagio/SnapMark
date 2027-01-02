// SnapMark unit test runner.
// Plain Swift executable — no test framework required.
// Swift 6 top-level code runs on @MainActor, so actor-isolated types
// (AnnotationStore, HistoryStore) are directly testable here.

import Foundation
import CoreGraphics
import AppKit
import SnapMarkCore

// ─── Minimal assertion harness ────────────────────────────────────────────────

var passCount = 0
var failCount = 0

@MainActor
func check(_ name: String, _ condition: Bool, file: StaticString = #file, line: UInt = #line) {
    if condition {
        print("  ✓ \(name)")
        passCount += 1
    } else {
        print("  ✗ FAIL: \(name)  (\(file):\(line))")
        failCount += 1
    }
}

@MainActor
func section(_ name: String) { print("\n\(name)") }

// ─── DrawingTool ──────────────────────────────────────────────────────────────

section("StrokeThickness")
check("thin lineWidth == 1.5",   StrokeThickness.thin.lineWidth   == 1.5)
check("medium lineWidth == 3.0", StrokeThickness.medium.lineWidth == 3.0)
check("thick lineWidth == 5.5",  StrokeThickness.thick.lineWidth  == 5.5)
check("lineWidths strictly increasing",
      StrokeThickness.thin.lineWidth < StrokeThickness.medium.lineWidth &&
      StrokeThickness.medium.lineWidth < StrokeThickness.thick.lineWidth)
check("thin label",   StrokeThickness.thin.label   == "Thin")
check("medium label", StrokeThickness.medium.label == "Medium")
check("thick label",  StrokeThickness.thick.label  == "Thick")
for t in StrokeThickness.allCases {
    check("rawValue round-trip \(t.rawValue)", StrokeThickness(rawValue: t.rawValue) == t)
}

section("DrawingTool")
check("all 5 tools present", DrawingTool.allCases.count == 5)
check("contains .arrow",     DrawingTool.allCases.contains(.arrow))
check("contains .rectangle", DrawingTool.allCases.contains(.rectangle))
check("contains .text",      DrawingTool.allCases.contains(.text))
check("contains .highlight", DrawingTool.allCases.contains(.highlight))
check("contains .pencil",    DrawingTool.allCases.contains(.pencil))

// ─── WindowSizing ─────────────────────────────────────────────────────────────

section("WindowSizing")
let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)

let small = WindowSizing.compute(captureSize: CGSize(width: 100, height: 50), screenFrame: screen)
check("small capture: width >= minWidth",  small.width  >= WindowSizing.minWidth)
check("small capture: height >= minHeight", small.height >= WindowSizing.minHeight)

let huge = WindowSizing.compute(captureSize: CGSize(width: 5000, height: 3000), screenFrame: screen)
check("huge capture: width <= 96% screen",  huge.width  <= screen.width  * 0.96)
check("huge capture: height <= 96% screen", huge.height <= screen.height * 0.96)

let moderate = WindowSizing.compute(captureSize: CGSize(width: 800, height: 600), screenFrame: screen)
check("moderate capture: native width preserved",   moderate.width  == 800)
check("moderate capture: toolbar height included",  moderate.height == 600 + 44)

check("isCompact(709) == true",  WindowSizing.isCompact(captureWidth: 709))
check("isCompact(0) == true",    WindowSizing.isCompact(captureWidth: 0))
check("isCompact(710) == false", !WindowSizing.isCompact(captureWidth: 710))
check("isCompact(1000) == false",!WindowSizing.isCompact(captureWidth: 1000))
check("compactThreshold == 710", WindowSizing.compactThreshold == 710)

// ─── CaptureGeometry ────────────────────────────────────────────────────────────

section("CaptureGeometry")
do {
    // Primary display, 1x (non-Retina): screen origin at AppKit (0,0).
    let frame1x = CGRect(x: 0, y: 0, width: 1000, height: 800)
    // Selection 200 wide, 100 tall, whose top edge is 50pt below the screen top.
    // In AppKit Y-up: top edge y = 800 - 50 = 750, so origin.y = 750 - 100 = 650.
    let sel = CGRect(x: 100, y: 650, width: 200, height: 100)
    let px1x = CaptureGeometry.pixelRect(for: sel, screenFrame: frame1x, backingScale: 1)
    check("1x: x maps to local x",        px1x.origin.x == 100)
    check("1x: y flips to top-down (50)", px1x.origin.y == 50)
    check("1x: width preserved",          px1x.width  == 200)
    check("1x: height preserved",         px1x.height == 100)

    // Same selection on a 2x (Retina) display → pixel rect scales by 2.
    let px2x = CaptureGeometry.pixelRect(for: sel, screenFrame: frame1x, backingScale: 2)
    check("2x: x scaled",      px2x.origin.x == 200)
    check("2x: y scaled",      px2x.origin.y == 100)
    check("2x: width scaled",  px2x.width  == 400)
    check("2x: height scaled", px2x.height == 200)

    // Non-primary display whose frame is offset in AppKit space.
    let frameOffset = CGRect(x: 1000, y: 200, width: 1000, height: 800)
    let selOffset = CGRect(x: 1100, y: 850, width: 200, height: 100)
    // local x = 1100 - 1000 = 100; local y (top-down) = frame.maxY(1000) - sel.maxY(950) = 50
    let pxOff = CaptureGeometry.pixelRect(for: selOffset, screenFrame: frameOffset, backingScale: 1)
    check("offset display: x is display-local",  pxOff.origin.x == 100)
    check("offset display: y is display-local",  pxOff.origin.y == 50)

    // localRect is the point-space (unscaled) source of pixelRect — the shared
    // flip used by both live capture and frozen cropping.
    let local = CaptureGeometry.localRect(for: sel, screenFrame: frame1x)
    check("localRect: x display-local", local.origin.x == 100)
    check("localRect: y flipped",       local.origin.y == 50)
    check("localRect: size preserved",  local.width == 200 && local.height == 100)
    check("localRect == pixelRect at 1x",
          CaptureGeometry.pixelRect(for: sel, screenFrame: frame1x, backingScale: 1) == local)

    // End-to-end crop against a real bitmap with a known pattern:
    // top-left quadrant white, rest black, in a 100x100 (1x) image.
    let cs = CGColorSpaceCreateDeviceRGB()
    let bmp = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8,
                        bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // CGContext is Y-up; fill whole black then a white square at the TOP-LEFT.
    bmp.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); bmp.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
    bmp.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); bmp.fill(CGRect(x: 0, y: 50, width: 50, height: 50)) // top-left in Y-up
    let fullImage = bmp.makeImage()!
    // Screen frame 100x100 at origin 0,0. Select the top-left 50x50 region.
    // Top-left in a top-down bitmap = AppKit rect with maxY at screen top (100),
    // so origin.y = 50, height 50; origin.x = 0.
    let cropRect = CGRect(x: 0, y: 50, width: 50, height: 50)
    let cropped = CaptureGeometry.crop(fullImage, to: cropRect,
                                       screenFrame: CGRect(x: 0, y: 0, width: 100, height: 100),
                                       backingScale: 1)
    check("crop: returns an image",    cropped != nil)
    check("crop: correct pixel size",  cropped?.width == 50 && cropped?.height == 50)
    // Sample the center pixel of the crop — it should be white (the top-left quadrant).
    if let c = cropped {
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(c, in: CGRect(x: -24, y: -24, width: 50, height: 50)) // center pixel of the 50x50 crop
        let p = ctx.data!.bindMemory(to: UInt8.self, capacity: 4)
        check("crop: extracted the white top-left region", p[0] > 200 && p[1] > 200 && p[2] > 200)
    }
}

// ─── ExportService / AnnotationRenderer ─────────────────────────────────────────

section("ExportService / AnnotationRenderer")
do {
    func solidImage(_ w: Int, _ h: Int, white: CGFloat) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                            bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: white, green: white, blue: white, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    // compositeImage must preserve the base image's NATIVE pixel dimensions even
    // when the logical canvas size is smaller (Retina), so exports stay sharp.
    let base = solidImage(200, 160, white: 1)   // 200×160 px
    let canvas = CGSize(width: 100, height: 80)  // 100×80 pt (2x)
    let composed = ExportService.compositeImage(baseImage: base, annotations: [], canvasSize: canvas)
    let rep = composed.representations.first as? NSBitmapImageRep
    check("composite: preserves native pixel width",  rep?.pixelsWide == 200)
    check("composite: preserves native pixel height", rep?.pixelsHigh == 160)

    // A filled highlight over the whole canvas must change the center pixel
    // away from the white base.
    let hl = AnnotationItem.highlight(.init(rect: CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height),
                                            color: .red))
    let drawn = ExportService.compositeImage(baseImage: base, annotations: [hl], canvasSize: canvas)
    let drawnRep = drawn.representations.first as? NSBitmapImageRep
    let center = drawnRep?.colorAt(x: 100, y: 80)
    check("composite: annotation changes pixels",
          (center?.greenComponent ?? 1.0) < 0.95)

    // A degenerate (tail == head) arrow must not crash and still produce output.
    let dot = CGPoint(x: 50, y: 40)
    let degenerate = AnnotationItem.arrow(.init(tail: dot, head: dot, color: .red, strokeWidth: 3))
    let safe = ExportService.compositeImage(baseImage: base, annotations: [degenerate], canvasSize: canvas)
    check("composite: zero-length arrow doesn't crash",
          (safe.representations.first as? NSBitmapImageRep)?.pixelsWide == 200)

    // saveToDisk writes a timestamped PNG into an injectable directory.
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnapMarkExportTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let img = NSImage(cgImage: base, size: canvas)
    if let url = try? ExportService.saveToDisk(img, directory: dir) {
        check("saveToDisk: writes into the given directory",
              url.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL)
        check("saveToDisk: PNG extension",        url.pathExtension == "png")
        check("saveToDisk: SnapMark- prefix",     url.lastPathComponent.hasPrefix("SnapMark-"))
        check("saveToDisk: file exists on disk",  FileManager.default.fileExists(atPath: url.path))
    } else {
        check("saveToDisk: succeeded", false)
    }

    // copyToClipboard offers PNG only, so pasting into Finder makes a .png file.
    // A private pasteboard keeps the tests off the user's clipboard.
    let pb = NSPasteboard.withUniqueName()
    defer { pb.releaseGlobally() }
    check("copy: succeeds", (try? ExportService.copyToClipboard(composed, to: pb)) != nil)
    check("copy: one item, PNG only", pb.pasteboardItems?.map(\.types) == [[.png]])
    let copied = pb.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) }
    check("copy: keeps native pixel size", copied?.pixelsWide == 200 && copied?.pixelsHigh == 160)
    check("copy: keeps Retina point size", copied?.size == canvas)
    check("copy: apps can read it as an image", NSImage(pasteboard: pb) != nil)

    // An image that can't be encoded must not wipe what was already there.
    check("copy: unencodable image throws",
          (try? ExportService.copyToClipboard(NSImage(), to: pb)) == nil)
    check("copy: failed copy keeps the previous contents", pb.data(forType: .png) != nil)

    // Copying a history file puts that file's own bytes on the clipboard.
    let filePb = NSPasteboard.withUniqueName()
    defer { filePb.releaseGlobally() }
    let historyFile = try? ExportService.saveToDisk(composed, directory: dir)
    if let historyFile {
        check("copy file: succeeds", (try? ExportService.copyToClipboard(pngAt: historyFile, to: filePb)) != nil)
        check("copy file: one item, PNG only", filePb.pasteboardItems?.map(\.types) == [[.png]])
        check("copy file: bytes match the file", filePb.data(forType: .png) == (try? Data(contentsOf: historyFile)))
        let before = filePb.data(forType: .png)
        let missing = dir.appendingPathComponent("gone.png")
        check("copy file: missing file throws",
              (try? ExportService.copyToClipboard(pngAt: missing, to: filePb)) == nil)
        check("copy file: failed copy keeps the previous contents",
              before != nil && filePb.data(forType: .png) == before)
    } else {
        check("copy file: test file written", false)
    }
}

// ─── Preferences ────────────────────────────────────────────────────────────────

section("Preferences")
do {
    let suiteName = "SnapMarkTests-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: suiteName)!
    defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

    check("unset: falls back to ~/Screenshots",
          Preferences.saveFolder(defaults: d).lastPathComponent == "Screenshots")
    check("unset: reports no custom folder", !Preferences.hasCustomSaveFolder(defaults: d))

    // A real, existing directory — the getter validates before returning it.
    let custom = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnapMarkPrefs-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: custom) }

    Preferences.setSaveFolder(custom, defaults: d)
    check("set: returns the chosen folder",
          Preferences.saveFolder(defaults: d).path == custom.path)
    check("set: reports a custom folder", Preferences.hasCustomSaveFolder(defaults: d))

    // A folder that was chosen and later deleted must not break saving.
    let vanished = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnapMarkGone-\(UUID().uuidString)")
    Preferences.setSaveFolder(vanished, defaults: d)
    check("missing folder: falls back to default",
          Preferences.saveFolder(defaults: d).lastPathComponent == "Screenshots")

    // A file where a directory is expected is equally invalid.
    let file = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnapMarkFile-\(UUID().uuidString).txt")
    FileManager.default.createFile(atPath: file.path, contents: Data("x".utf8))
    defer { try? FileManager.default.removeItem(at: file) }
    Preferences.setSaveFolder(file, defaults: d)
    check("file instead of folder: falls back to default",
          Preferences.saveFolder(defaults: d).lastPathComponent == "Screenshots")

    Preferences.setSaveFolder(custom, defaults: d)
    Preferences.resetSaveFolder(defaults: d)
    check("reset: back to default",
          Preferences.saveFolder(defaults: d).lastPathComponent == "Screenshots")
    check("reset: no custom folder reported", !Preferences.hasCustomSaveFolder(defaults: d))

    // End-to-end: a save lands in whatever folder the preference resolves to.
    Preferences.setSaveFolder(custom, defaults: d)
    let img = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { r in
        NSColor.blue.setFill(); r.fill(); return true
    }
    if let saved = try? ExportService.saveToDisk(img, directory: Preferences.saveFolder(defaults: d)) {
        check("save lands in the configured folder",
              saved.deletingLastPathComponent().standardizedFileURL == custom.standardizedFileURL)
    } else {
        check("save lands in the configured folder", false)
    }
}

// ─── Menu previews ──────────────────────────────────────────────────────────────

section("Menu previews")
do {
    let suiteName = "SnapMarkTests-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: suiteName)!
    defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
    check("setting: previews are on until turned off", Preferences.showsMenuPreviews(defaults: d))
    Preferences.setShowsMenuPreviews(false, defaults: d)
    check("setting: off is remembered", !Preferences.showsMenuPreviews(defaults: d))
    Preferences.setShowsMenuPreviews(true, defaults: d)
    check("setting: on is remembered", Preferences.showsMenuPreviews(defaults: d))
}
do {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnapMarkThumbs-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    func writePNG(_ name: String, _ w: Int, _ h: Int) -> URL {
        let url = dir.appendingPathComponent(name)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        try? NSBitmapImageRep(cgImage: ctx.makeImage()!)
            .representation(using: .png, properties: [:])?.write(to: url)
        return url
    }
    let wide = writePNG("wide.png", 1000, 500)
    let tiny = writePNG("tiny.png", 20, 10)
    let broken = dir.appendingPathComponent("broken.png")
    try? Data("not a png".utf8).write(to: broken)

    let cache = ThumbnailCache(maxPixelSize: 80)
    // Pumps the run loop rather than awaiting: one top-level await would make this
    // whole file async.
    func load(_ url: URL) -> CGImage? {
        let timeout = Date(timeIntervalSinceNow: 5)
        var finished = false
        var image: CGImage?
        Task { image = await cache.load(url); finished = true }
        while !finished, Date() < timeout {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        check("thumbnail: load of \(url.lastPathComponent) finishes", finished)
        return image
    }
    check("thumbnail: nothing cached before loading", cache.cached(wide) == nil)
    let thumb = load(wide)
    check("thumbnail: shrunk to the limit, aspect kept", thumb?.width == 80 && thumb?.height == 40)
    check("thumbnail: cached after loading", cache.cached(wide) != nil)
    let small = load(tiny)
    check("thumbnail: small images are not enlarged", small?.width == 20 && small?.height == 10)
    let bad = load(broken)
    check("thumbnail: unreadable file gives none", bad == nil && cache.cached(broken) == nil)
    let gone = load(dir.appendingPathComponent("gone.png"))
    check("thumbnail: missing file gives none", gone == nil)

    cache.prune(keeping: [tiny])
    check("prune: drops files no longer in the history", cache.cached(wide) == nil)
    check("prune: keeps the rest", cache.cached(tiny) != nil)
}

// ─── Capture shortcut ───────────────────────────────────────────────────────────

section("Capture shortcut")
do {
    let suiteName = "SnapMarkTests-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: suiteName)!
    defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

    check("unset: ⇧⌘2", Preferences.captureHotkey(defaults: d) == Hotkey(keyCode: 19, modifiers: [.command, .shift]))
    let custom = Hotkey(keyCode: 8, modifiers: [.control, .option])
    Preferences.setCaptureHotkey(custom, defaults: d)
    check("set: remembered", Preferences.captureHotkey(defaults: d) == custom)
    Preferences.setCaptureHotkey(.standard, defaults: d)
    check("set back: standard again", Preferences.captureHotkey(defaults: d) == .standard)

    // A damaged or unusable stored value must not leave the app without a shortcut.
    Preferences.setCaptureHotkey(Hotkey(keyCode: 8, modifiers: []), defaults: d)
    check("stored bare key: falls back to standard", Preferences.captureHotkey(defaults: d) == .standard)
    d.set("junk", forKey: "snapmark.captureHotkey")
    check("stored junk: falls back to standard", Preferences.captureHotkey(defaults: d) == .standard)

    // A global shortcut without ⌘, ⌥ or ⌃ would swallow ordinary typing everywhere.
    check("bare letter not allowed", !Hotkey(keyCode: 8, modifiers: []).isAllowed)
    check("shift + letter not allowed", !Hotkey(keyCode: 8, modifiers: .shift).isAllowed)
    check("control + letter allowed", Hotkey(keyCode: 8, modifiers: .control).isAllowed)
    check("bare F-key allowed", Hotkey(keyCode: 96, modifiers: []).isAllowed)

    check("modifiers in macOS order",
          Hotkey(keyCode: 8, modifiers: [.command, .shift, .option, .control]).displayString(keyLabel: "C") == "⌃⌥⇧⌘C")
}

// ─── macOS screenshot shortcuts ─────────────────────────────────────────────────

section("macOS screenshot shortcuts")
do {
    func entry(enabled: Bool, _ parameters: [Int]?) -> [String: Any] {
        var entry: [String: Any] = ["enabled": enabled]
        if let parameters { entry["value"] = ["type": "standard", "parameters": parameters] as [String: Any] }
        return entry
    }
    let area = SystemScreenshotShortcut.saveArea
    check("untouched: Apple's default", area.current(in: nil) == Hotkey(keyCode: 21, modifiers: [.shift, .command]))
    check("other entries don't matter",
          area.current(in: ["28": entry(enabled: false, nil)]) == Hotkey(keyCode: 21, modifiers: [.shift, .command]))
    // ⌃⌥K: 262144 is control and 524288 option in AppKit's modifier flags.
    check("customized: the new keys",
          area.current(in: ["30": entry(enabled: true, [107, 40, 786_432])]) == Hotkey(keyCode: 40, modifiers: [.control, .option]))
    check("switched off: none", area.current(in: ["30": entry(enabled: false, [52, 21, 1_179_648])]) == nil)
    check("no key assigned: none", area.current(in: ["30": entry(enabled: true, [65535, 65535, 0])]) == nil)
    check("enabled without keys: Apple's default",
          area.current(in: ["30": entry(enabled: true, nil)]) == Hotkey(keyCode: 21, modifiers: [.shift, .command]))

    // Saving a window is the area shortcut followed by Space, so it follows that setting.
    let window = SystemScreenshotShortcut.saveWindow
    let keys = { (shortcut: SystemScreenshotShortcut, settings: [String: Any]?) in
        shortcut.keys(in: settings) { $0.displayString(keyLabel: "4") }
    }
    check("area: just the keys", keys(area, nil) == "⇧⌘4")
    check("window: the area keys, then Space", keys(window, nil) == "⇧⌘4, then Space")
    check("window: off when the area shortcut is off",
          keys(window, ["30": entry(enabled: false, nil)]) == nil)
    check("window: unaffected by other shortcuts",
          keys(window, ["28": entry(enabled: false, nil)]) == "⇧⌘4, then Space")

    // Saving must use the user's macOS settings (-p); copying must never write a file.
    typealias Shortcut = SystemScreenshotShortcut
    let arguments = { (shortcut: Shortcut) in Set(shortcut.captureArguments ?? []) }
    check("save actions use macOS's own settings",
          [Shortcut.saveScreen, .saveArea, .saveWindow].allSatisfy {
              arguments($0).contains("-p") && !arguments($0).contains("-c") })
    check("copy actions go to the clipboard",
          [Shortcut.copyScreen, .copyArea].allSatisfy {
              arguments($0).contains("-c") && !arguments($0).contains("-p") })
    check("only area and window ask what to capture",
          Shortcut.allCases.filter { arguments($0).contains("-i") } == [.saveArea, .saveWindow, .copyArea])
    check("only the window action starts by picking a window",
          Shortcut.allCases.filter { arguments($0).contains("-W") } == [.saveWindow])
    check("options and recording is not a capture", Shortcut.tools.captureArguments == nil)
}
do {
    let suiteName = "SnapMarkTests-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: suiteName)!
    defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
    check("menu: none shown until chosen", Preferences.menuSystemShortcuts(defaults: d).isEmpty)
    Preferences.setShowsInMenu(true, .copyArea, defaults: d)
    Preferences.setShowsInMenu(true, .saveScreen, defaults: d)
    Preferences.setShowsInMenu(true, .saveScreen, defaults: d)
    check("menu: chosen ones, once each, in the usual order",
          Preferences.menuSystemShortcuts(defaults: d) == [.saveScreen, .copyArea])
    Preferences.setShowsInMenu(false, .saveScreen, defaults: d)
    check("menu: unticking removes only that one", Preferences.menuSystemShortcuts(defaults: d) == [.copyArea])
    d.set(["copyArea", "junk", 3] as [Any], forKey: "snapmark.menuSystemShortcuts")
    check("menu: unusable stored list shows none", Preferences.menuSystemShortcuts(defaults: d).isEmpty)
    d.set(["copyArea", "gone"], forKey: "snapmark.menuSystemShortcuts")
    check("menu: unknown names are ignored", Preferences.menuSystemShortcuts(defaults: d) == [.copyArea])
}

// ─── AnnotationStore ──────────────────────────────────────────────────────────

section("AnnotationStore")
do {
    let store = AnnotationStore()
    store.add(.arrow(.init(tail: .zero, head: CGPoint(x: 10, y: 10), color: .red, strokeWidth: 2)))
    check("add: appends annotation",  store.annotations.count == 1)
    check("add: registers undo",      store.undoManager.canUndo)

    store.add(.rectangle(.init(rect: .zero, color: .blue, strokeWidth: 1)))
    check("add: count is 2 after second add", store.annotations.count == 2)

    store.undo()
    check("undo: removes last annotation", store.annotations.count == 1)
    store.undo()
    check("undo: stack empties correctly",  store.annotations.count == 0)

    store.undo() // no-op on empty
    check("undo on empty: no crash", store.annotations.count == 0)

    store.add(.rectangle(.init(rect: .zero, color: .red, strokeWidth: 1)))
    store.add(.rectangle(.init(rect: .zero, color: .red, strokeWidth: 1)))
    store.clear()
    check("clear: removes all",       store.annotations.count == 0)
    check("clear: disables undo",     !store.undoManager.canUndo)
}

do {
    let store = AnnotationStore()
    var callCount = 0
    store.onAnnotationsChanged = { callCount += 1 }
    store.add(.highlight(.init(rect: .zero, color: .yellow)))
    check("onAnnotationsChanged fires on add",   callCount == 1)
    store.clear()
    check("onAnnotationsChanged fires on clear", callCount == 2)
}

do {
    let store = AnnotationStore()
    var toolChanges = 0
    store.onToolChanged = { toolChanges += 1 }
    store.currentTool = .text
    check("onToolChanged fires on tool change", toolChanges == 1)
    store.currentTool = .text  // same value still fires didSet
    check("onToolChanged fires again on reassign", toolChanges == 2)
}

// ─── HistoryStore ─────────────────────────────────────────────────────────────

section("HistoryStore")
do {
    func makeImage() -> NSImage {
        NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }
    }

    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnapMarkTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = HistoryStore(historyDir: dir)

    store.save(makeImage())
    let items = store.loadItems()
    check("save: writes PNG to disk",           items.count == 1)
    check("save: file has .png extension",      items.first?.url.pathExtension == "png")
    check("save: filename has SnapMark- prefix",
          items.first?.url.lastPathComponent.hasPrefix("SnapMark-") == true)

    // Ordering: save a second file after a deliberate delay
    Thread.sleep(forTimeInterval: 1.1)
    store.save(makeImage())
    let ordered = store.loadItems()
    check("loadItems: sorted newest first",
          ordered.count == 2 && ordered[0].date > ordered[1].date)

    // Pruning
    let dir2 = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnapMarkTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir2) }
    let store2 = HistoryStore(historyDir: dir2)
    for _ in 0..<12 {
        store2.save(makeImage())
        Thread.sleep(forTimeInterval: 1.1)
    }
    check("prune: keeps max 10 items", store2.loadItems().count == 10)

    // formattedDate
    let todayResult = store.formattedDate(Date())
    check("formattedDate: today starts with 'Today at'", todayResult.hasPrefix("Today at "))

    let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
    let ydResult = store.formattedDate(yesterday)
    check("formattedDate: yesterday starts with 'Yesterday at'", ydResult.hasPrefix("Yesterday at "))

    let older = Calendar.current.date(byAdding: .day, value: -5, to: Date())!
    let oldResult = store.formattedDate(older)
    check("formattedDate: older contains ' at '",     oldResult.contains(" at "))
    check("formattedDate: older doesn't say Today",   !oldResult.hasPrefix("Today"))
    check("formattedDate: older doesn't say Yesterday", !oldResult.hasPrefix("Yesterday"))
}

// ─── Curved arrows ───────────────────────────────────────────────────────────

@MainActor
func near(_ a: CGPoint, _ b: CGPoint, _ tolerance: CGFloat = 0.01) -> Bool {
    abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
}

@MainActor
func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    hypot(b.x - a.x, b.y - a.y)
}

section("Curved arrows: model")
do {
    let a = AnnotationItem.ArrowAnnotation(
        tail: .zero, head: CGPoint(x: 90, y: 30), color: .red, strokeWidth: 3)
    check("default bend1 sits at ⅓ of the line", near(a.bend1, CGPoint(x: 30, y: 10)))
    check("default bend2 sits at ⅔ of the line", near(a.bend2, CGPoint(x: 60, y: 20)))
    check("a fresh arrow is straight", !a.isCurved)

    var bent = a
    bent.bend1 = CGPoint(x: 30, y: -40)
    check("moving a bend makes it curved", bent.isCurved)
}

section("Curved arrows: the curve passes through both handles")
do {
    let tail = CGPoint(x: 10, y: 100)
    let head = CGPoint(x: 250, y: 80)
    let bend1 = CGPoint(x: 60, y: 10)
    let bend2 = CGPoint(x: 190, y: 160)
    let (c1, c2) = ArrowGeometry.bezierControls(tail: tail, bend1: bend1, bend2: bend2, head: head)
    let at13 = ArrowGeometry.pointOnCubic(tail, c1, c2, head, t: 1.0 / 3.0)
    let at23 = ArrowGeometry.pointOnCubic(tail, c1, c2, head, t: 2.0 / 3.0)
    check("curve passes through bend1", near(at13, bend1, 1e-6))
    check("curve passes through bend2", near(at23, bend2, 1e-6))
    check("curve starts at the tail", near(ArrowGeometry.pointOnCubic(tail, c1, c2, head, t: 0), tail, 1e-9))
    check("curve ends at the head",   near(ArrowGeometry.pointOnCubic(tail, c1, c2, head, t: 1), head, 1e-9))
}

section("Curved arrows: straight arrows render exactly as before")
do {
    // The pre-curve renderer's formula, kept here as the regression reference.
    let tail = CGPoint(x: 20, y: 30)
    let head = CGPoint(x: 220, y: 130)
    let width: CGFloat = 3
    let wingLength = max(14, width * 5)
    let wingAngle = CGFloat.pi * 25 / 180
    let angle = atan2(head.y - tail.y, head.x - tail.x)
    let setback = wingLength * cos(wingAngle)
    let oldShaftEnd = CGPoint(x: head.x - setback * cos(angle), y: head.y - setback * sin(angle))
    let oldWing1 = CGPoint(x: head.x - wingLength * cos(angle - wingAngle),
                           y: head.y - wingLength * sin(angle - wingAngle))
    let oldWing2 = CGPoint(x: head.x - wingLength * cos(angle + wingAngle),
                           y: head.y - wingLength * sin(angle + wingAngle))

    let arrow = AnnotationItem.ArrowAnnotation(tail: tail, head: head, color: .red, strokeWidth: width)
    if let g = ArrowGeometry(arrow) {
        check("straight: shaft starts at the tail", near(g.shaftStart, tail))
        check("straight: shaft ends where it used to", near(g.shaftEnd, oldShaftEnd))
        check("straight: tip is the head",            near(g.tip, head))
        check("straight: wing1 unchanged",            near(g.wing1, oldWing1))
        check("straight: wing2 unchanged",            near(g.wing2, oldWing2))
        check("straight: has a shaft",                g.hasShaft)
    } else {
        check("straight: geometry exists", false)
    }
}

section("Curved arrows: the head follows the bend")
do {
    // Bends pulled upward (negative y): the shaft arrives at the head from above.
    let tail = CGPoint(x: 0, y: 100)
    let head = CGPoint(x: 300, y: 100)
    var arrow = AnnotationItem.ArrowAnnotation(tail: tail, head: head, color: .red, strokeWidth: 3)
    arrow.bend1 = CGPoint(x: 100, y: 20)
    arrow.bend2 = CGPoint(x: 200, y: 20)
    let wingLength = ArrowGeometry.wingLength(strokeWidth: 3)
    let setback = wingLength * cos(ArrowGeometry.wingAngle)

    if let g = ArrowGeometry(arrow) {
        check("curved: tip is the head", near(g.tip, head))
        check("curved: shaft ends one head-length back from the tip",
              abs(distance(g.shaftEnd, head) - setback) < 0.05)
        check("curved: shaft end lies above the straight line (follows the bend)",
              g.shaftEnd.y < head.y - 1)
        check("curved: wings are one wing-length from the tip",
              abs(distance(g.wing1, head) - wingLength) < 0.01 &&
              abs(distance(g.wing2, head) - wingLength) < 0.01)
        // Head axis runs from shaftEnd to tip; the wings sit symmetrically on it.
        let axis = CGPoint(x: head.x - g.shaftEnd.x, y: head.y - g.shaftEnd.y)
        let cross1 = axis.x * (g.wing1.y - head.y) - axis.y * (g.wing1.x - head.x)
        let cross2 = axis.x * (g.wing2.y - head.y) - axis.y * (g.wing2.x - head.x)
        check("curved: wings are mirrored across the head axis", abs(cross1 + cross2) < 0.01)
    } else {
        check("curved: geometry exists", false)
    }
}

section("Curved arrows: edge cases")
do {
    let p = CGPoint(x: 40, y: 40)
    let dot = AnnotationItem.ArrowAnnotation(tail: p, head: p, color: .red, strokeWidth: 3)
    check("zero-length straight arrow has no geometry", ArrowGeometry(dot) == nil)

    // Shorter than the arrowhead: draw the head only, never a shaft poking out behind the tail.
    let stub = AnnotationItem.ArrowAnnotation(
        tail: CGPoint(x: 0, y: 0), head: CGPoint(x: 6, y: 0), color: .red, strokeWidth: 3)
    if let g = ArrowGeometry(stub) {
        check("stub: no shaft", !g.hasShaft)
        check("stub: head points along tail→head", g.wing1.x < 6 && g.wing2.x < 6)
    } else {
        check("stub: geometry exists", false)
    }
}

section("Curved arrows: export draws the bend")
do {
    let size = 200
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    let base = ctx.makeImage()!
    let canvas = CGSize(width: size, height: size)

    let tail = CGPoint(x: 20, y: 150)
    let head = CGPoint(x: 180, y: 150)
    let straight = AnnotationItem.ArrowAnnotation(tail: tail, head: head, color: .red, strokeWidth: 6)
    var curved = straight
    curved.bend1 = CGPoint(x: 73, y: 50)
    curved.bend2 = CGPoint(x: 127, y: 50)

    func isRed(_ image: NSImage, at p: CGPoint) -> Bool {
        guard let rep = image.representations.first as? NSBitmapImageRep,
              let c = rep.colorAt(x: Int(p.x), y: Int(p.y)) else { return false }
        return c.redComponent > 0.8 && c.greenComponent < 0.3
    }

    let curvedImage = ExportService.compositeImage(baseImage: base, annotations: [.arrow(curved)], canvasSize: canvas)
    let straightImage = ExportService.compositeImage(baseImage: base, annotations: [.arrow(straight)], canvasSize: canvas)
    check("export: curved arrow paints through bend1", isRed(curvedImage, at: curved.bend1))
    check("export: curved arrow paints through bend2", isRed(curvedImage, at: curved.bend2))
    check("export: curved arrow leaves the straight path empty",
          !isRed(curvedImage, at: CGPoint(x: 100, y: 150)))
    // Negative control: the same probe points must be empty for a straight arrow,
    // otherwise the checks above would pass without any bending.
    check("control: straight arrow does not paint bend1", !isRed(straightImage, at: curved.bend1))
    check("control: straight arrow paints its own line",  isRed(straightImage, at: CGPoint(x: 100, y: 150)))
}

section("Curved arrows: bending is one undo step")
do {
    let store = AnnotationStore()
    var changes = 0
    store.onAnnotationsChanged = { changes += 1 }
    let straight = AnnotationItem.ArrowAnnotation(
        tail: .zero, head: CGPoint(x: 90, y: 0), color: .red, strokeWidth: 3)
    store.add(.arrow(straight))

    var bent = straight
    bent.bend1 = CGPoint(x: 30, y: 40)
    store.replace(at: 0, with: .arrow(bent))
    if case .arrow(let a) = store.annotations[0] {
        check("replace: stores the bent arrow", a.isCurved && near(a.bend1, bent.bend1))
    } else {
        check("replace: stores the bent arrow", false)
    }
    check("replace: count unchanged", store.annotations.count == 1)
    check("replace: notifies", changes == 2)

    store.undo()
    if case .arrow(let a) = store.annotations.first {
        check("undo: restores the straight arrow", !a.isCurved)
    } else {
        check("undo: restores the straight arrow", false)
    }
    check("undo of replace: notifies", changes == 3)

    store.undo()
    check("second undo: removes the arrow", store.annotations.isEmpty)

    store.replace(at: 5, with: .arrow(bent))
    check("replace out of range: ignored", store.annotations.isEmpty && !store.undoManager.canUndo)
}

// ─── Screenshot filenames ─────────────────────────────────────────────────────

section("Pencil")
do {
    let size = 200
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    let base = ctx.makeImage()!

    func drawn(_ points: [CGPoint], _ color: NSColor = .red, width: CGFloat = 4) -> NSBitmapImageRep {
        var stroke = AnnotationItem.PencilAnnotation(start: points[0], color: color, strokeWidth: width)
        points.dropFirst().forEach { stroke.extend(to: $0) }
        let image = ExportService.compositeImage(
            baseImage: base, annotations: [.pencil(stroke)], canvasSize: CGSize(width: size, height: size))
        return image.representations.first as! NSBitmapImageRep
    }
    func isMarked(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool {
        (rep.colorAt(x: x, y: y)?.blueComponent ?? 1) < 0.5
    }
    func markedPixels(_ rep: NSBitmapImageRep) -> Int {
        (0..<size).reduce(0) { sum, y in sum + (0..<size).filter { isMarked(rep, $0, y) }.count }
    }

    // A "V": down to the bottom middle, then up again.
    let down = (0...14).map { CGPoint(x: 30 + $0 * 5, y: 30 + $0 * 10) }
    let up = (1...14).map { CGPoint(x: 100 + $0 * 5, y: 170 - $0 * 10) }
    let v = drawn(down + up)
    check("starts where the mouse went down", isMarked(v, 30, 30))
    check("ends where the mouse was released", isMarked(v, 170, 30))
    check("follows the path on the way", isMarked(v, 65, 100) && isMarked(v, 135, 100))
    check("the sharp turn isn't cut off", isMarked(v, 100, 166))
    check("no line between the two ends", !isMarked(v, 100, 30))
    check("open shapes aren't filled", !isMarked(v, 100, 80))

    let green = drawn(down, NSColor(red: 0, green: 1, blue: 0, alpha: 1)).colorAt(x: 65, y: 100)!
    check("uses its own color", green.greenComponent > 0.9 && green.redComponent < 0.2)
    check("thicker strokes cover more", markedPixels(drawn(down, width: 8)) > markedPixels(drawn(down, width: 3)) * 2)

    let dot = drawn([CGPoint(x: 50, y: 50)], width: 6)
    check("a click leaves a dot", isMarked(dot, 50, 50))
    check("the dot is as wide as the stroke", (20...45).contains(markedPixels(dot)))

    var still = AnnotationItem.PencilAnnotation(start: .zero, color: .red, strokeWidth: 3)
    still.extend(to: .zero)
    still.extend(to: CGPoint(x: 5, y: 0))
    still.extend(to: CGPoint(x: 5, y: 0))
    check("repeated positions are stored once", still.points == [.zero, CGPoint(x: 5, y: 0)])

    let store = AnnotationStore()
    store.add(.rectangle(.init(rect: .zero, color: .red, strokeWidth: 1)))
    store.add(.pencil(still))
    store.undo()
    check("a whole stroke is one undo step", store.annotations.count == 1)
}

section("Screenshot filenames never overwrite")
do {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("SnapMarkNames-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let instant = Date(timeIntervalSince1970: 1_800_000_000)

    let first = ScreenshotFilename.uniqueURL(in: dir, date: instant)
    check("first name is the plain timestamp",
          first.lastPathComponent == ScreenshotFilename.timestamped(date: instant))
    FileManager.default.createFile(atPath: first.path, contents: Data("a".utf8))

    let second = ScreenshotFilename.uniqueURL(in: dir, date: instant)
    check("same-second name differs from the existing file", second != first)
    check("same-second name keeps the PNG extension", second.pathExtension == "png")
    FileManager.default.createFile(atPath: second.path, contents: Data("b".utf8))

    let third = ScreenshotFilename.uniqueURL(in: dir, date: instant)
    check("third same-second name is distinct too", third != first && third != second)

    // End-to-end: two saves back to back keep both files, whatever the clock does.
    let img = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { r in
        NSColor.green.setFill(); r.fill(); return true
    }
    let saveDir = dir.appendingPathComponent("saves")
    let a = try? ExportService.saveToDisk(img, directory: saveDir)
    let b = try? ExportService.saveToDisk(img, directory: saveDir)
    check("two quick saves produce two files", a != nil && b != nil && a != b)
    let count = (try? FileManager.default.contentsOfDirectory(atPath: saveDir.path).count) ?? 0
    check("both saved files exist on disk", count == 2)
}

// ─── Capture overlay labels ───────────────────────────────────────────────────

section("Capture overlay labels")
do {
    // The overlay redraws on every mouse move. Asking for a fresh monospaced
    // system font each time sometimes returns nil on macOS 27, which aborts the
    // app, so the label font is made once and reused.
    let a = OverlayLabel.text("12, 34")
    let b = OverlayLabel.text("1280 × 720")
    let fontA = a.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    let fontB = b.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    check("label has a font", fontA != nil)
    check("every label reuses the same font object", fontA != nil && fontA === fontB)
    check("label font is monospaced", fontA?.isFixedPitch == true)
    check("label font is 11 pt", fontA?.pointSize == 11)
    check("label text is white",
          (a.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor) == .white)
    check("label keeps its text", b.string == "1280 × 720")
    check("label measures to a real size", a.size().width > 0 && a.size().height > 0)
}

// ─── Editor key routing ───────────────────────────────────────────────────────

section("Editor key routing")
do {
    func route(_ key: UInt16, cmd: Bool = false, own: Bool = true, editing: Bool = false) -> EditorKeyCommand? {
        EditorKeys.command(keyCode: key, command: cmd, isOwnWindow: own, isEditingText: editing)
    }
    check("Esc cancels the editor", route(EditorKeys.escape) == .closeEditor)
    check("⌘C copies", route(EditorKeys.c, cmd: true) == .copy)
    check("⌘S saves", route(EditorKeys.s, cmd: true) == .save)
    check("⌘↩ copies and saves", route(EditorKeys.returnKey, cmd: true) == .copyAndSave)
    check("plain C is not a shortcut", route(EditorKeys.c) == nil)

    // Another editor's (or the overlay's) keystrokes are not ours to consume.
    check("Esc in another window passes through", route(EditorKeys.escape, own: false) == nil)
    check("⌘C in another window passes through", route(EditorKeys.c, cmd: true, own: false) == nil)

    // Esc while typing a label drops only the label, never the whole editor.
    check("Esc while typing cancels the label", route(EditorKeys.escape, editing: true) == .cancelTextEditing)
    check("⌘C while typing still copies", route(EditorKeys.c, cmd: true, editing: true) == .copy)
}

// ─── Results ──────────────────────────────────────────────────────────────────

print("\n────────────────────────────────")
if failCount == 0 {
    print("✓ All \(passCount) tests passed.")
} else {
    print("✗ \(failCount) test(s) failed, \(passCount) passed.")
    exit(1)
}
