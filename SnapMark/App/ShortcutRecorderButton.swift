import AppKit
import SnapMarkCore

/// Shows the current shortcut; click it, then press a new one. Esc or a second click
/// cancels.
@MainActor
final class ShortcutRecorderButton: NSButton {

    var onBegin: (() -> Void)?
    /// Called once per recording, with nil if it was cancelled.
    var onEnd: ((Hotkey?) -> Void)?

    var hotkey: Hotkey {
        didSet { updateTitle() }
    }

    private var monitor: Any?

    init(hotkey: Hotkey) {
        self.hotkey = hotkey
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(toggleRecording)
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func cancelRecording() {
        finish(with: nil)
    }

    @objc private func toggleRecording() {
        guard monitor == nil else { return cancelRecording() }
        // A monitor sees the keys before the window does, so Esc cancels the recording
        // rather than closing Settings, and ⌘-combinations are not run as commands.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let hotkey = event.keyCode == EditorKeys.escape ? nil : Hotkey(event: event)
            MainActor.assumeIsolated { self?.finish(with: hotkey) }
            return nil
        }
        updateTitle()
        onBegin?()
    }

    private func finish(with hotkey: Hotkey?) {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        updateTitle()
        onEnd?(hotkey)
    }

    private func updateTitle() {
        title = monitor == nil ? hotkey.displayString : "Type shortcut\u{2026}"
    }
}
