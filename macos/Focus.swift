import AppKit
import UniformTypeIdentifiers

final class FocusStore {
    enum SnoozeDuration: Int, CaseIterable {
        case disabled = 0, one = 1, three = 3, five = 5, ten = 10
        var title: String {
            switch self {
            case .disabled: return "No Snooze"
            case .one: return "1 minute"
            default: return "\(rawValue) minutes"
            }
        }
    }

    private struct HiddenApplication: Codable, Equatable {
        let pid: pid_t
        let bundle: String
        let startSeconds: UInt64
        let startMicroseconds: UInt64

        init?(_ app: NSRunningApplication) {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout.size(ofValue: info))
            guard let bundle = app.bundleIdentifier,
                  proc_pidinfo(app.processIdentifier, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            self.pid = app.processIdentifier
            self.bundle = bundle
            self.startSeconds = info.pbi_start_tvsec
            self.startMicroseconds = info.pbi_start_tvusec
        }
    }

    static let restoreTitle = "Restore apps hidden by Focus when the session ends"
    private static let restoreKey = "focusRestoreHiddenApps"
    private static let hiddenKey = "focusHiddenProcesses"
    private static let snoozeKey = "focusSnoozeMinutes"
    private static let exemptionsKey = "focusSnoozeDeadlines"
    private static let secondsPerMinute: Int64 = 60
    static let startTitle = "Start Focus Session"
    static let editTitle = "Edit Focus Session"
    static let activeTitle = "Show Focus Session"
    private static let key = "focusSession"
    private static let menuKey = "focusSessionInMenuBar"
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

    var inMenuBar: Bool {
        get { defaults.bool(forKey: Self.menuKey) }
        set { defaults.set(newValue, forKey: Self.menuKey) }
    }

    func edit(goal: String, minutes: UInt16?, targets: FocusTargets) -> Bool {
        guard let saved = defaults.string(forKey: Self.key),
              let edited = editFocus(saved: saved, goal: goal, minutes: minutes, now: now()),
              let data = try? JSONEncoder().encode(targets) else { return false }
        defaults.set(data, forKey: Self.targetsKey)
        defaults.set(edited, forKey: Self.key)
        return true
    }

    var targets: FocusTargets? {
        defaults.data(forKey: Self.targetsKey).flatMap { try? JSONDecoder().decode(FocusTargets.self, from: $0) }
    }

    var snoozeDuration: SnoozeDuration {
        get { (defaults.object(forKey: Self.snoozeKey) as? Int).flatMap(SnoozeDuration.init(rawValue:)) ?? .three }
        set {
            defaults.set(newValue.rawValue, forKey: Self.snoozeKey)
            if newValue == .disabled { defaults.removeObject(forKey: Self.exemptionsKey) }
        }
    }

    private var deadlines: [String: Int64] {
        defaults.dictionary(forKey: Self.exemptionsKey) as? [String: Int64] ?? [:]
    }

    func isSnoozed(_ target: FocusTargets.Rule) -> Bool {
        guard let deadline = deadlines[target.key] else { return false }
        return deadline > now()
    }

    func snooze(_ target: FocusTargets.Rule) -> Bool {
        guard current?.paused == false, snoozeDuration != .disabled, let targets else { return false }
        switch target {
        case .application(let id): guard targets.applications.contains(id.lowercased()) else { return false }
        case .website(let host): guard targets.websites.contains(host.lowercased()) else { return false }
        }
        var active = deadlines.filter { $0.value > now() }
        active[target.key] = now() + Int64(snoozeDuration.rawValue) * Self.secondsPerMinute
        defaults.set(active, forKey: Self.exemptionsKey)
        return true
    }

    func restart() -> FocusProgress? {
        guard let session = current, let saved = startFocus(goal: session.goal, minutes: session.minutes, now: now()) else { return nil }
        defaults.set(saved, forKey: Self.key)
        defaults.removeObject(forKey: Self.sleepKey)
        defaults.removeObject(forKey: Self.exemptionsKey)
        return current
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

    var restoresHiddenApps: Bool {
        get { defaults.bool(forKey: Self.restoreKey) }
        set { defaults.set(newValue, forKey: Self.restoreKey) }
    }

    private var hiddenApplications: [HiddenApplication] {
        guard let data = defaults.data(forKey: Self.hiddenKey) else { return [] }
        return (try? PropertyListDecoder().decode([HiddenApplication].self, from: data)) ?? []
    }

    func didHide(_ app: NSRunningApplication) {
        guard let process = HiddenApplication(app) else { return }
        var hidden = hiddenApplications
        guard !hidden.contains(process) else { return }
        hidden.append(process)
        if let data = try? PropertyListEncoder().encode(hidden) { defaults.set(data, forKey: Self.hiddenKey) }
    }

    func didUnhide(_ app: NSRunningApplication) {
        guard !app.isHidden, defaults.object(forKey: Self.hiddenKey) != nil,
              let process = HiddenApplication(app) else { return }
        var hidden = hiddenApplications
        guard let index = hidden.firstIndex(of: process) else { return }
        hidden.remove(at: index)
        if let data = try? PropertyListEncoder().encode(hidden) { defaults.set(data, forKey: Self.hiddenKey) }
    }

    func complete() {
        let hidden = restoresHiddenApps ? hiddenApplications : []
        for key in [Self.hiddenKey, Self.key, Self.targetsKey, Self.sleepKey, Self.menuKey, Self.exemptionsKey] { defaults.removeObject(forKey: key) }
        for process in hidden {
            guard let app = NSRunningApplication(processIdentifier: process.pid), app.isHidden,
                  HiddenApplication(app) == process else { continue }
            app.unhide()
        }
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
    private static let restartTitle = "Restart Session"
    private static let completeTitle = "Complete Session"
    private let store: FocusStore
    private let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let goal = NSTextField()
    private let duration = NSComboBox()
    private let applications = NSTextField()
    private let websites = NSTextField()
    private let pauseButton = NSButton()
    private var requestedHides: [NSRunningApplication: (id: UUID, target: FocusTargets.Rule)] = [:]
    private var lastBlocked: (target: FocusTargets.Rule, application: NSRunningApplication?)?
    private let blockedTitle = NSTextField(labelWithString: "")
    private var monitor: Timer?
    private let caption = NSTextField(labelWithString: "")
    private let countdown = NSTextField(labelWithString: "")
    private let submit = NSButton()
    private let stack = NSStackView()
    private static let moveTitle = "Move to Menu Bar"
    private static let detachTitle = "Detach from Menu Bar"
    private static let saveTitle = "Save Changes"
    private var editing = false
    private var status: NSStatusItem?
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
        center.addObserver(self, selector: #selector(didHide), name: NSWorkspace.didHideApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(didUnhide), name: NSWorkspace.didUnhideApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(enforce), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        panel.center()
        store.wake()
        watch()
    }

    func restorePresentation() {
        if store.inMenuBar, let current = store.current { display(current) } else { show() }
    }

    @objc func edit() {
        guard let current = store.current else { show(); return }
        editing = true
        goal.stringValue = current.goal
        duration.stringValue = current.minutes.map(String.init) ?? Self.noLimit
        applications.stringValue = store.targets?.applications.joined(separator: ", ") ?? ""
        websites.stringValue = store.targets?.websites.joined(separator: ", ") ?? ""
        form()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(goal)
    }

    @objc func show() {
        editing = false
        if let active = store.current { display(active) } else { form() }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if goal.window != nil { panel.makeFirstResponder(goal) }
    }

    private func reset() {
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
        if editing && message.isEmpty { caption.stringValue = "Duration is the total session length, including time already focused." }
        submit.title = editing ? Self.saveTitle : FocusStore.startTitle
        submit.action = #selector(start)
        if editing {
            let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelEditing))
            stack.addArrangedSubview(NSStackView(views: [submit, cancel]))
        } else { stack.addArrangedSubview(submit) }
    }

    @objc private func cancelEditing() {
        show()
        if store.inMenuBar { panel.orderOut(nil) }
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
        let valid = text == Self.noLimit || minutes != nil
        guard valid && (editing ? store.edit(goal: goal.stringValue, minutes: minutes, targets: targets)
                                  : store.start(goal: goal.stringValue, minutes: minutes, targets: targets)),
              let session = store.current else {
            form(message: editing ? "Enter a goal and a total duration longer than elapsed time (up to 1440 minutes), or No Limit." : "Enter a goal and a duration of 1–1440 minutes, or select No Limit.")
            return
        }
        lastBlocked = nil
        blockedTitle.stringValue = ""
        editing = false
        display(session)
        watch()
        if store.inMenuBar { panel.orderOut(nil) }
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
        lastBlocked = nil
        blockedTitle.stringValue = ""
        if let updated = store.current { display(updated); watch() }
    }

    @objc private func sleep() { store.pause(true, sleeping: true); watch() }

    @objc private func wake() {
        store.wake()
        watch()
        if !editing, let current = store.current { display(current) }
    }

    private func watch() {
        monitor?.invalidate()
        guard let current = store.current, !current.paused else { return }
        let monitorsWebsites = !(store.targets?.websites.isEmpty ?? true)
        enforce()
        guard current.remainingSeconds != nil || monitorsWebsites else { return }
        monitor = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard let session = self.store.current else { self.complete(); return }
            if !self.editing { self.updateCountdown(session) }
            if monitorsWebsites { self.enforce() }
        }
    }

    @objc private func didUnhide(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { store.didUnhide(app) }
    }

    @objc private func enforce() {
        guard let session = store.current else { return }
        guard !session.paused, let app = NSWorkspace.shared.frontmostApplication, app != .current,
              let id = app.bundleIdentifier, let targets = store.targets else { return }
        let target = targets.blockedRule(application: id, snoozed: store.isSnoozed) {
            let host = FocusTargets.visibleHost(process: app.processIdentifier)
            if host == nil {
                let message = AXIsProcessTrusted() ? "This window does not expose a website address." : "Website blocking needs Accessibility permission."
                if blockedTitle.stringValue != message {
                    lastBlocked = nil
                    blockedTitle.stringValue = message
                    if store.inMenuBar { syncMenu(session) }
                    if panel.isVisible && !editing { display(session) }
                }
            }
            return host
        }
        guard let target else { return }
        guard NSWorkspace.shared.frontmostApplication == app, !app.isHidden, requestedHides[app] == nil else { return }
        let request = UUID()
        requestedHides[app] = (request, target)
        _ = app.hide()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.tick) { [weak self] in
            guard let self, self.requestedHides[app]?.id == request else { return }
            self.finishHide(app)
            self.requestedHides.removeValue(forKey: app)
        }
    }

    @objc private func didHide(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { finishHide(app) }
    }

    private func finishHide(_ app: NSRunningApplication) {
        guard !app.isTerminated, app.isHidden, let target = requestedHides.removeValue(forKey: app)?.target else { return }
        guard let session = store.current else {
            if store.restoresHiddenApps { app.unhide() }
            return
        }
        store.didHide(app)
        lastBlocked = (target, app)
        blockedTitle.stringValue = "Blocked during this session: " + target.label
        if store.inMenuBar { syncMenu(session) }
        if !editing && !store.inMenuBar { display(session); panel.orderFrontRegardless() }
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
        let restart = NSButton(title: Self.restartTitle, target: self, action: #selector(restart))
        stack.addArrangedSubview(NSStackView(views: [pauseButton, restart, submit]))
        let editButton = NSButton(title: FocusStore.editTitle, target: self, action: #selector(edit))
        let moveButton = NSButton(title: store.inMenuBar ? Self.detachTitle : Self.moveTitle, target: self, action: #selector(togglePlacement))
        stack.addArrangedSubview(NSStackView(views: [editButton, moveButton]))
        syncMenu(session)
        if !blockedTitle.stringValue.isEmpty { stack.addArrangedSubview(blockedTitle) }
        if let snoozeTitle { stack.addArrangedSubview(NSButton(title: snoozeTitle, target: self, action: #selector(snooze))) }
        updateCountdown(session)
    }

    @objc private func togglePlacement() {
        guard let current = store.current else { complete(); return }
        store.inMenuBar.toggle()
        if store.inMenuBar { display(current); panel.orderOut(nil) } else { show() }
    }

    private func removeMenu() {
        if let status { NSStatusBar.system.removeStatusItem(status) }
        status = nil
    }

    private func syncMenu(_ session: FocusProgress) {
        guard store.inMenuBar else { removeMenu(); return }
        let item = status ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status = item
        item.button?.toolTip = session.goal
        item.button?.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "Focus")
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.addItem(withTitle: session.goal, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        let actions: [(String, Selector)] = [(FocusStore.editTitle, #selector(edit)), (pauseButton.title, #selector(togglePause)),
            (Self.restartTitle, #selector(restart)), (Self.detachTitle, #selector(togglePlacement)), (Self.completeTitle, #selector(complete))]
        for (title, selector) in actions {
            menu.addItem(withTitle: title, action: selector, keyEquivalent: "").target = self
        }
        if let snoozeTitle {
            menu.addItem(.separator())
            menu.addItem(withTitle: blockedTitle.stringValue, action: nil, keyEquivalent: "")
            menu.addItem(withTitle: snoozeTitle, action: #selector(snooze), keyEquivalent: "").target = self
        }
        item.menu = menu
    }

    private func updateCountdown(_ session: FocusProgress) {
        let time = session.remainingSeconds.flatMap { formatter.string(from: TimeInterval($0)) } ?? Self.noLimit
        countdown.stringValue = session.paused ? "Paused · " + time : time
        status?.button?.title = countdown.stringValue
    }

    private var snoozeTitle: String? {
        guard lastBlocked != nil, store.snoozeDuration != .disabled, store.current?.paused == false else { return nil }
        return "Snooze for " + store.snoozeDuration.title
    }

    func refreshSnooze() {
        if !editing, let session = store.current { display(session) }
    }

    @objc private func snooze() {
        guard let lastBlocked, store.snooze(lastBlocked.target) else { refreshSnooze(); return }
        self.lastBlocked = nil
        blockedTitle.stringValue = ""
        refreshSnooze()
        if let app = lastBlocked.application, !app.isTerminated {
            app.unhide()
            app.activate(options: [])
        }
    }

    @objc private func restart() {
        guard let session = store.restart() else { complete(); return }
        editing = false
        lastBlocked = nil
        blockedTitle.stringValue = ""
        display(session)
        watch()
    }

    @objc private func complete() {
        store.complete()
        lastBlocked = nil
        blockedTitle.stringValue = ""
        editing = false
        removeMenu()
        watch()
        form(message: "Focus session complete.")
    }

    func windowWillClose(_ notification: Notification) { editing = false; reset() }
}
