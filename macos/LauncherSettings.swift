import AppKit
import Carbon

final class LauncherSettings: NSObject, NSWindowDelegate {
    static let title = "Settings"
    private static let shortcutLabel = "Launcher Hotkey"
    private static let instructions = "Click the shortcut, then press a new key combination."
    private static let recordingHint = "Press a shortcut. Escape cancels."
    private static let invalidHint = "Include Control, Option or Command, or press a function key."
    private static let inset: CGFloat = 22
    private static let spacing: CGFloat = 12
    private static let size = NSSize(width: 475, height: 150)
    private let binding: GlobalShortcut
    private let didChange: () -> Void
    private let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let record = NSButton()
    private let reset = NSButton()
    private let hint = NSTextField(wrappingLabelWithString: instructions)
    private var monitor: Any?

    init(binding: GlobalShortcut, didChange: @escaping () -> Void) {
        self.binding = binding
        self.didChange = didChange
        super.init()
        panel.title = Self.title
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        record.bezelStyle = .rounded
        record.target = self
        record.action = #selector(toggleRecorder)
        record.setAccessibilityLabel("Record launcher hotkey")
        reset.title = "Restore Default"
        reset.bezelStyle = .rounded
        reset.target = self
        reset.action = #selector(restoreDefault)
        hint.textColor = .secondaryLabelColor
        let row = NSStackView(views: [NSTextField(labelWithString: Self.shortcutLabel), record, reset])
        row.spacing = Self.spacing
        let stack = NSStackView(views: [row, hint])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        if let content = panel.contentView {
            content.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.inset),
                stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.inset),
                stack.centerYAnchor.constraint(equalTo: content.centerYAnchor)
            ])
        }
        panel.center()
        display()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(record)
    }

    private func display(_ message: String = instructions) {
        record.title = monitor == nil ? binding.shortcut.title : "Recording…"
        hint.stringValue = message
    }

    @objc private func toggleRecorder() {
        if cancelRecording() { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            if event.isARepeat { return nil }
            if Int(event.keyCode) == kVK_Escape { _ = self.cancelRecording(); return nil }
            guard let candidate = LauncherShortcut.record(event) else { self.display(Self.invalidHint); return nil }
            self.assign(candidate)
            return nil
        }
        display(Self.recordingHint)
    }

    @discardableResult
    func cancelRecording() -> Bool {
        guard let monitor else { return false }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        display()
        return true
    }

    private func assign(_ candidate: LauncherShortcut) {
        cancelRecording()
        if let error = binding.apply(candidate) { display(error) }
        else { display(); didChange() }
    }

    @objc private func restoreDefault() { assign(.standard) }
    func windowDidResignKey(_ notification: Notification) { cancelRecording() }
    func windowWillClose(_ notification: Notification) { cancelRecording() }
}
