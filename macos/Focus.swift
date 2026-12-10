import AppKit
import UniformTypeIdentifiers

final class FocusStore {
    static let startTitle = "Start Focus Session"
    static let activeTitle = "Show Focus Session"
    private static let key = "focusSession"
    private static let targetsKey = "focusTargets"
    private static let sleepKey = "focusPausedForSleep"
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

    func start(goal: String, minutes: UInt16?, targets: FocusTargets = FocusTargets(applications: [], websites: [])) -> Bool {
        guard current == nil, let saved = startFocus(goal: goal, minutes: minutes, now: now()) else { return false }
        defaults.set(try? JSONEncoder().encode(targets), forKey: Self.targetsKey)
        defaults.set(saved, forKey: Self.key)
        return true
    }

    var targets: FocusTargets? {
        defaults.data(forKey: Self.targetsKey).flatMap { try? JSONDecoder().decode(FocusTargets.self, from: $0) }
    }

    func pause(_ paused: Bool, sleeping: Bool = false) {
        guard let session = current, session.paused != paused,
              let saved = defaults.string(forKey: Self.key),
              let changed = setFocusPaused(saved: saved, paused: paused, now: now()) else { return }
        defaults.set(changed, forKey: Self.key)
        defaults.set(sleeping, forKey: Self.sleepKey)
    }

    func wake() {
        if defaults.bool(forKey: Self.sleepKey) { pause(false) }
    }

    func complete() {
        for key in [Self.key, Self.targetsKey, Self.sleepKey] { defaults.removeObject(forKey: key) }
    }
}

final class FocusPanel: NSObject, NSWindowDelegate {
    private static let size = NSSize(width: 510, height: 330)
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
    private let applications = NSTextField()
    private let websites = NSTextField()
    private let pauseButton = NSButton()
    private let blockedTitle = NSTextField(labelWithString: "")
    private var monitor: Timer?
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
        applications.placeholderString = "Choose apps or enter bundle identifiers"
        websites.placeholderString = "example.com, news.example.org"
        applications.setAccessibilityLabel("Blocked applications")
        websites.setAccessibilityLabel("Blocked websites")
        pauseButton.target = self
        pauseButton.action = #selector(togglePause)
        blockedTitle.textColor = .secondaryLabelColor
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(enforce), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        panel.center()
        store.wake()
        watch()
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
        let chooser = NSButton(title: "Choose App…", target: self, action: #selector(chooseApp))
        let appField = NSStackView(views: [applications, chooser])
        applications.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Goal"), goal],
            [NSTextField(labelWithString: "Duration (minutes)"), duration],
            [NSTextField(labelWithString: "Block applications"), appField],
            [NSTextField(labelWithString: "Block websites"), websites]
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill
        grid.rowSpacing = Self.spacing
        stack.addArrangedSubview(grid)
        grid.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        caption.stringValue = message.isEmpty ? "Web blocking hides Safari or Chrome when the active site matches. Requires Accessibility." : message
        caption.maximumNumberOfLines = 0
        caption.lineBreakMode = .byWordWrapping
        stack.addArrangedSubview(caption)
        caption.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        submit.title = FocusStore.startTitle
        submit.action = #selector(start)
        stack.addArrangedSubview(submit)
    }

    @objc private func start() {
        let text = duration.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let minutes = UInt16(text)
        let targets = FocusTargets(applications: FocusTargets.items(applications.stringValue), websites: FocusTargets.items(websites.stringValue))
        guard targets.websites.allSatisfy(FocusTargets.validHost) else { form(message: "Enter website domains without paths or schemes."); return }
        guard !targets.applications.contains(Bundle.main.bundleIdentifier?.lowercased() ?? "") else { form(message: "Choose another application to block."); return }
        guard targets.websites.isEmpty || AXIsProcessTrusted() else {
            form(message: "Allow Accessibility for Raycast Rust in System Settings to check active websites, or clear the website list.")
            return
        }
        guard (text == Self.noLimit || minutes != nil), store.start(goal: goal.stringValue, minutes: minutes, targets: targets),
              let session = store.current else {
            form(message: "Enter a goal and a duration of 1–1440 minutes, or select No Limit.")
            return
        }
        blockedTitle.stringValue = ""
        display(session)
        watch()
    }

    @objc private func chooseApp() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.allowsMultipleSelection = true
        picker.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .OK else { return }
            let ids = picker.urls.compactMap { Bundle(url: $0)?.bundleIdentifier?.lowercased() }
            self.applications.stringValue = Array(Set(FocusTargets.items(self.applications.stringValue) + ids)).sorted().joined(separator: ", ")
        }
    }

    @objc private func togglePause() {
        guard let session = store.current else { return }
        store.pause(!session.paused)
        blockedTitle.stringValue = ""
        if let updated = store.current { display(updated) }
    }

    @objc private func sleep() { store.pause(true, sleeping: true) }

    @objc private func wake() {
        store.wake()
        if panel.isVisible, let current = store.current { display(current) }
    }

    private func watch() {
        monitor?.invalidate()
        guard store.current != nil, let targets = store.targets else { return }
        enforce()
        guard !targets.websites.isEmpty else { return }
        monitor = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in self?.enforce() }
    }

    @objc private func enforce() {
        guard let session = store.current else { monitor?.invalidate(); monitor = nil; return }
        guard !session.paused, let app = NSWorkspace.shared.frontmostApplication, app != .current,
              let id = app.bundleIdentifier, let targets = store.targets else { return }
        let target = targets.blocked(application: id) {
            let host = FocusTargets.visibleHost(process: app.processIdentifier)
            if host == nil {
                let message = AXIsProcessTrusted() ? "This window does not expose a website address." : "Website blocking needs Accessibility permission."
                if blockedTitle.stringValue != message {
                    blockedTitle.stringValue = message
                    if panel.isVisible { display(session) }
                }
            }
            return host
        }
        guard let target, NSWorkspace.shared.frontmostApplication == app, app.hide() else { return }
        blockedTitle.stringValue = "Blocked during this session: " + target
        display(session)
        panel.orderFrontRegardless()
    }

    private func display(_ session: FocusProgress) {
        reset()
        caption.stringValue = session.goal
        caption.toolTip = session.goal
        stack.addArrangedSubview(caption)
        stack.addArrangedSubview(countdown)
        submit.title = Self.completeTitle
        submit.action = #selector(complete)
        pauseButton.title = session.paused ? "Resume Session" : "Pause Session"
        stack.addArrangedSubview(NSStackView(views: [pauseButton, submit]))
        if !blockedTitle.stringValue.isEmpty { stack.addArrangedSubview(blockedTitle) }
        updateCountdown(session)
        if !session.paused, session.remainingSeconds != nil {
            timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
                guard let self else { return }
                if let session = self.store.current { self.updateCountdown(session) }
                else { self.form(message: "Focus session complete.") }
            }
        }
    }

    private func updateCountdown(_ session: FocusProgress) {
        let time = session.remainingSeconds.flatMap { formatter.string(from: TimeInterval($0)) } ?? Self.noLimit
        countdown.stringValue = session.paused ? "Paused · " + time : time
    }

    @objc private func complete() {
        store.complete()
        watch()
        form(message: "Focus session complete.")
    }

    func windowWillClose(_ notification: Notification) { reset() }
}
