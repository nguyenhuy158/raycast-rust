import AppKit

final class FocusStore {
    static let startTitle = "Start Focus Session"
    static let activeTitle = "Show Focus Session"
    private static let key = "focusSession"
    private let defaults: UserDefaults
    private let now: () -> Int64

    init(defaults: UserDefaults = .standard, now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970) }) {
        self.defaults = defaults
        self.now = now
    }

    var current: FocusProgress? {
        guard let saved = defaults.string(forKey: Self.key) else { return nil }
        let session = restoreFocus(saved: saved, now: now())
        if session == nil { complete() }
        return session
    }

    func start(goal: String, minutes: UInt16?) -> Bool {
        guard current == nil, let saved = startFocus(goal: goal, minutes: minutes, now: now()) else { return false }
        defaults.set(saved, forKey: Self.key)
        return true
    }

    func complete() {
        defaults.removeObject(forKey: Self.key)
    }
}

final class FocusPanel: NSObject, NSWindowDelegate {
    private static let size = NSSize(width: 440, height: 220)
    private static let inset: CGFloat = 24
    private static let spacing: CGFloat = 12
    private static let noLimit = "No Limit"
    private static let presets = [5, 15, 25, 30, 45, 60, 90, 120]
    private static let initialMinutes = "25"
    private static let tick: TimeInterval = 1
    private static let completeTitle = "Complete Session"
    private let store: FocusStore
    private let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let goal = NSTextField()
    private let duration = NSComboBox()
    private let caption = NSTextField(labelWithString: "")
    private let countdown = NSTextField(labelWithString: "")
    private let submit = NSButton()
    private let stack = NSStackView()
    private var timer: Timer?
    private let formatter = DateComponentsFormatter()

    init(store: FocusStore) {
        self.store = store
        super.init()
        panel.title = "Raycast Focus"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .positional
        formatter.zeroFormattingBehavior = .pad
        goal.placeholderString = "What are you focusing on?"
        goal.setAccessibilityLabel("Goal")
        duration.addItems(withObjectValues: Self.presets.map(String.init) + [Self.noLimit])
        duration.stringValue = Self.initialMinutes
        duration.setAccessibilityLabel("Duration in minutes")
        caption.textColor = .secondaryLabelColor
        caption.lineBreakMode = .byTruncatingTail
        countdown.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize * 2, weight: .semibold)
        submit.bezelStyle = .rounded
        submit.target = self
        submit.keyEquivalent = "\r"
        submit.keyEquivalentModifierMask = [.command]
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
    }

    func show() {
        if let active = store.current { display(active) } else { form() }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if goal.window != nil { panel.makeFirstResponder(goal) }
    }

    private func reset() {
        timer?.invalidate()
        timer = nil
        for view in stack.arrangedSubviews { view.removeFromSuperview() }
    }

    private func form(message: String = "") {
        reset()
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Goal"), goal],
            [NSTextField(labelWithString: "Duration (minutes)"), duration]
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill
        grid.rowSpacing = Self.spacing
        stack.addArrangedSubview(grid)
        grid.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        caption.stringValue = message
        if !message.isEmpty { stack.addArrangedSubview(caption) }
        submit.title = FocusStore.startTitle
        submit.action = #selector(start)
        stack.addArrangedSubview(submit)
    }

    @objc private func start() {
        let text = duration.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let minutes = UInt16(text)
        guard (text == Self.noLimit || minutes != nil), store.start(goal: goal.stringValue, minutes: minutes),
              let session = store.current else {
            form(message: "Enter a goal and a duration of 1–1440 minutes, or select No Limit.")
            return
        }
        display(session)
    }

    private func display(_ session: FocusProgress) {
        reset()
        caption.stringValue = session.goal
        caption.toolTip = session.goal
        stack.addArrangedSubview(caption)
        stack.addArrangedSubview(countdown)
        submit.title = Self.completeTitle
        submit.action = #selector(complete)
        stack.addArrangedSubview(submit)
        updateCountdown(session)
        if session.remainingSeconds != nil {
            timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
                guard let self else { return }
                if let session = self.store.current { self.updateCountdown(session) }
                else { self.form(message: "Focus session complete.") }
            }
        }
    }

    private func updateCountdown(_ session: FocusProgress) {
        countdown.stringValue = session.remainingSeconds.flatMap { formatter.string(from: TimeInterval($0)) } ?? Self.noLimit
    }

    @objc private func complete() {
        store.complete()
        form(message: "Focus session complete.")
    }

    func windowWillClose(_ notification: Notification) { reset() }
}
