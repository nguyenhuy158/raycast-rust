import AppKit
import Carbon
import UniformTypeIdentifiers

final class LauncherSettings: NSObject, NSWindowDelegate {
    static let title = "Settings"
    private static let shortcutLabel = "Launcher Hotkey"
    private static let instructions = "Click the shortcut, then press a new key combination."
    private static let recordingHint = "Press a shortcut. Escape cancels."
    private static let invalidHint = "Include Control, Option or Command, or press a function key."
    private static let inset: CGFloat = 22
    private static let spacing: CGFloat = 12
    private static let size = NSSize(width: 490, height: 696)
    private static let rootFilesPreference = "includeFilesInRootSearch"
    private static let rootFilesTitle = "Include Files in Root Search"
    static var includesRootFiles: Bool { UserDefaults.standard.object(forKey: rootFilesPreference) as? Bool ?? true }
    private let includeRootFiles = NSButton(checkboxWithTitle: LauncherSettings.rootFilesTitle, target: nil, action: nil)
    private let autoQuitSettings: AutoQuitSettings
    private let focusStore: FocusStore
    private let focusSnooze = NSPopUpButton()
    private let restoreHiddenApps = NSButton(checkboxWithTitle: FocusStore.restoreTitle, target: nil, action: nil)
    private let scopeSettings: FileSearchScopeSettings
    private let history: ClipboardHistory
    private let clipboardRecording = NSButton(checkboxWithTitle: "Record clipboard history", target: nil, action: nil)
    private let clipboardStatus = NSTextField(labelWithString: "")
    static let updateHistoryLabel = "Update history after action"
    private let updateHistory = NSButton(checkboxWithTitle: LauncherSettings.updateHistoryLabel, target: nil, action: nil)
    static let plainTextLabel = "Prefer pasting as plain text"
    private let plainText = NSButton(checkboxWithTitle: LauncherSettings.plainTextLabel, target: nil, action: nil)
    private static let recognitionTitle = "Text Recognition"
    private static let recognitionModeTitle = "Recognition Mode"
    private let recognition = NSButton(checkboxWithTitle: LauncherSettings.recognitionTitle, target: nil, action: nil)
    private let recognitionMode = NSPopUpButton()
    private let retention = NSPopUpButton()
    private let primaryAction = NSPopUpButton()
    private let emojiPrimaryAction = NSPopUpButton()
    private let emojiDefaults: UserDefaults
    private let exclusions = NSPopUpButton()
    private let removeExclusion = NSButton(title: "Remove", target: nil, action: nil)
    private let sequence: ClipboardSequence
    private let timeout = NSPopUpButton()
    private let newline = NSButton(checkboxWithTitle: "Add a new line after pasting text", target: nil, action: nil)
    private let commandKeys: CommandHotkeys
    private let assigned = NSPopUpButton()
    private let edit = NSButton(title: "Edit…", target: nil, action: nil)
    private let binding: GlobalShortcut
    private let didChange: () -> Void
    private let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let record = NSButton()
    private let reset = NSButton()
    private let hint = NSTextField(wrappingLabelWithString: instructions)
    private var monitor: Any?

    init(binding: GlobalShortcut, commandKeys: CommandHotkeys, history: ClipboardHistory, sequence: ClipboardSequence, focusStore: FocusStore, fileSearch: FileSearch = FileSearch(), emojiDefaults: UserDefaults = .standard, autoQuit: AutoQuit = AutoQuit(), didChange: @escaping () -> Void) {
        self.emojiDefaults = emojiDefaults
        scopeSettings = FileSearchScopeSettings(search: fileSearch)
        self.autoQuitSettings = AutoQuitSettings(autoQuit)
        self.focusStore = focusStore
        self.commandKeys = commandKeys
        self.sequence = sequence
        self.history = history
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
        clipboardRecording.target = self
        clipboardRecording.action = #selector(changeRecording)
        clipboardStatus.textColor = .secondaryLabelColor
        let recordingRow = NSStackView(views: [clipboardRecording, clipboardStatus])
        let excludedLabel = NSTextField(labelWithString: "Excluded applications")
        exclusions.setAccessibilityLabel("Excluded applications")
        let add = NSButton(title: "Add App…", target: self, action: #selector(addExclusion))
        removeExclusion.target = self
        removeExclusion.action = #selector(removeSelectedExclusion)
        let excludeRow = NSStackView(views: [exclusions, add, removeExclusion])
        let sourceHint = NSTextField(wrappingLabelWithString: "Checks the source app when supplied and the frontmost app at capture. Background copies can have no source.")
        sourceHint.textColor = .secondaryLabelColor
        sourceHint.preferredMaxLayoutWidth = Self.size.width - Self.inset * 2
        updateHistory.state = history.updatesHistoryAfterAction ? .on : .off
        updateHistory.target = self
        updateHistory.action = #selector(changeUpdateHistory)
        plainText.state = history.prefersPlainText ? .on : .off
        plainText.target = self
        plainText.action = #selector(changePlainText)
        recognition.target = self
        recognition.action = #selector(changeRecognition)
        recognitionMode.addItems(withTitles: ClipboardRecognitionMode.allCases.map(\.rawValue))
        recognitionMode.setAccessibilityLabel(Self.recognitionModeTitle)
        recognitionMode.target = self
        recognitionMode.action = #selector(changeRecognitionMode)
        let recognitionRow = NSStackView(views: [recognition, NSTextField(labelWithString: Self.recognitionModeTitle), recognitionMode])
        let retentionLabel = ClipboardHistory.Retention.title
        retention.addItems(withTitles: ClipboardHistory.Retention.allCases.map(\.rawValue))
        retention.selectItem(withTitle: history.retention.rawValue)
        retention.setAccessibilityLabel(retentionLabel)
        retention.target = self
        retention.action = #selector(changeRetention)
        let retentionRow = NSStackView(views: [NSTextField(labelWithString: retentionLabel), retention])
        let primaryLabel = ClipboardHistory.PrimaryAction.label
        primaryAction.addItems(withTitles: ClipboardHistory.PrimaryAction.allCases.map(\.rawValue))
        primaryAction.selectItem(withTitle: history.primaryAction.rawValue)
        primaryAction.setAccessibilityLabel(primaryLabel)
        primaryAction.target = self
        primaryAction.action = #selector(changePrimaryAction)
        let primaryRow = NSStackView(views: [NSTextField(labelWithString: primaryLabel), primaryAction])
        for value in ClipboardSequence.Timeout.allCases {
            timeout.addItem(withTitle: value.title)
            timeout.lastItem?.tag = value.rawValue
        }
        timeout.selectItem(withTag: sequence.timeout.rawValue)
        timeout.target = self
        timeout.action = #selector(changeTimeout)
        let timeoutRow = NSStackView(views: [NSTextField(labelWithString: "Paste sequence timeout"), timeout])
        newline.state = sequence.appendNewline ? .on : .off
        newline.target = self
        newline.action = #selector(changeNewline)
        assigned.setAccessibilityLabel("Assigned command hotkeys")
        edit.target = self
        edit.action = #selector(editCommand)
        let commandRow = NSStackView(views: [NSTextField(labelWithString: "Command Hotkeys"), assigned, edit])
        for choice in FocusStore.SnoozeDuration.allCases {
            focusSnooze.addItem(withTitle: choice.title)
            focusSnooze.lastItem?.tag = choice.rawValue
        }
        focusSnooze.selectItem(withTag: focusStore.snoozeDuration.rawValue)
        focusSnooze.target = self
        focusSnooze.action = #selector(changeFocusSnooze)
        let snoozeLabel = "Focus snooze duration"
        focusSnooze.setAccessibilityLabel(snoozeLabel)
        let snoozeRow = NSStackView(views: [NSTextField(labelWithString: snoozeLabel), focusSnooze])
        restoreHiddenApps.state = focusStore.restoresHiddenApps ? .on : .off
        restoreHiddenApps.target = self
        restoreHiddenApps.action = #selector(changeRestoreHiddenApps)
        let folders = NSButton(title: FileSearchScopeSettings.title, target: self, action: #selector(showFileScopes))
        includeRootFiles.state = Self.includesRootFiles ? .on : .off
        includeRootFiles.target = self
        includeRootFiles.action = #selector(changeRootFiles)
        let fileOptions = NSStackView(views: [includeRootFiles, folders])
        emojiPrimaryAction.addItems(withTitles: EmojiPrimaryAction.allCases.map(\.rawValue))
        emojiPrimaryAction.selectItem(withTitle: EmojiPrimaryAction.read(from: emojiDefaults).rawValue)
        emojiPrimaryAction.setAccessibilityLabel(EmojiPrimaryAction.label)
        emojiPrimaryAction.target = self
        emojiPrimaryAction.action = #selector(changeEmojiPrimaryAction)
        let autoQuitButton = NSButton(title: AutoQuit.title + "…", target: self, action: #selector(manageAutoQuit))
        let emojiRow = NSStackView(views: [NSTextField(labelWithString: EmojiPrimaryAction.label), emojiPrimaryAction, autoQuitButton])
        let gaps = NSButton(title: WindowGapPreferences.title, target: self, action: #selector(showWindowGaps))
        let stack = NSStackView(views: [row, hint, commandRow, recordingRow, recognitionRow, excludedLabel, excludeRow, sourceHint, retentionRow, primaryRow, plainText, updateHistory, timeoutRow, newline, snoozeRow, restoreHiddenApps, fileOptions, emojiRow, gaps])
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
        refreshClipboard()
        panel.center()
        display()
    }

    @objc private func changeEmojiPrimaryAction() {
        guard let title = emojiPrimaryAction.titleOfSelectedItem, let choice = EmojiPrimaryAction(rawValue: title) else { return }
        choice.save(to: emojiDefaults)
        didChange()
    }

    @objc private func changeRootFiles() {
        UserDefaults.standard.set(includeRootFiles.state == .on, forKey: Self.rootFilesPreference)
        didChange()
    }

    @objc private func changeRestoreHiddenApps() { focusStore.restoresHiddenApps = restoreHiddenApps.state == .on }

    @objc private func changeFocusSnooze() {
        guard let duration = FocusStore.SnoozeDuration(rawValue: focusSnooze.selectedTag()) else { return }
        focusStore.snoozeDuration = duration
        didChange()
    }

    @objc private func showWindowGaps() { WindowGapPreferences().show(in: panel) }

    @objc private func manageAutoQuit() { autoQuitSettings.show(in: panel) }

    @objc private func showFileScopes() {
        scopeSettings.show(in: panel, changed: didChange)
    }

    @objc private func changeRetention() {
        guard let title = retention.titleOfSelectedItem, let policy = ClipboardHistory.Retention(rawValue: title) else { return }
        do { try history.setRetention(policy) }
        catch {
            retention.selectItem(withTitle: history.retention.rawValue)
            clipboardStatus.stringValue = error.localizedDescription
        }
    }

    @objc private func changePrimaryAction() {
        guard let title = primaryAction.titleOfSelectedItem, let choice = ClipboardHistory.PrimaryAction(rawValue: title) else { return }
        history.primaryAction = choice
        didChange()
    }

    @objc private func changeRecognition() {
        history.recognizesImages = recognition.state == .on
        refreshClipboard()
    }

    @objc private func changeRecognitionMode() {
        guard let title = recognitionMode.titleOfSelectedItem, let mode = ClipboardRecognitionMode(rawValue: title) else { return }
        history.recognitionMode = mode
    }

    @objc private func changeUpdateHistory() { history.updatesHistoryAfterAction = updateHistory.state == .on }

    @objc private func changePlainText() { history.prefersPlainText = plainText.state == .on }

    @objc private func changeTimeout() {
        if let value = ClipboardSequence.Timeout(rawValue: timeout.selectedTag()) { sequence.timeout = value }
    }

    @objc private func changeNewline() { sequence.appendNewline = newline.state == .on }

    func refreshClipboard() {
        recognition.state = history.recognizesImages ? .on : .off
        recognitionMode.selectItem(withTitle: history.recognitionMode.rawValue)
        recognitionMode.isEnabled = history.recognizesImages
        clipboardRecording.state = history.active ? .on : .off
        clipboardStatus.stringValue = history.active ? "Recording" : "Paused"
        let selected = exclusions.titleOfSelectedItem
        exclusions.removeAllItems()
        exclusions.addItems(withTitles: history.excludedApplications)
        if let selected { exclusions.selectItem(withTitle: selected) }
        removeExclusion.isEnabled = !history.excludedApplications.isEmpty
        exclusions.isEnabled = removeExclusion.isEnabled
        if !exclusions.isEnabled { exclusions.addItem(withTitle: "No excluded applications") }
    }

    @objc private func changeRecording() {
        history.setRecording(clipboardRecording.state == .on)
        refreshClipboard()
    }

    @objc private func addExclusion() {
        let chooser = NSOpenPanel()
        chooser.title = "Exclude Application"
        chooser.allowedContentTypes = [.applicationBundle]
        chooser.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        chooser.canChooseDirectories = false
        chooser.canChooseFiles = true
        chooser.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .OK, let url = chooser.url else { return }
            guard let id = Bundle(url: url)?.bundleIdentifier else {
                self.clipboardStatus.stringValue = "This app has no bundle identifier."
                return
            }
            self.history.setExcluded(id, excluded: true)
            self.refreshClipboard()
            self.exclusions.selectItem(withTitle: id)
        }
    }

    @objc private func removeSelectedExclusion() {
        guard let id = exclusions.titleOfSelectedItem else { return }
        history.setExcluded(id, excluded: false)
        refreshClipboard()
    }

    private func refreshCommands() {
        let selection = assigned.selectedItem?.representedObject as? CommandHotkey
        assigned.removeAllItems()
        for model in commandKeys.bindings.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            let hint = commandKeys.unavailable.contains(model.id) ? " (in use)" : ""
            assigned.addItem(withTitle: model.name + "  " + model.shortcut.title + hint)
            assigned.lastItem?.representedObject = model
            if selection?.id == model.id { assigned.select(assigned.lastItem) }
        }
        edit.isEnabled = assigned.numberOfItems > 0
        assigned.isEnabled = edit.isEnabled
        if !edit.isEnabled { assigned.addItem(withTitle: "Assign in command Actions") }
    }

    @objc private func editCommand() {
        guard let model = assigned.selectedItem?.representedObject as? CommandHotkey else { return }
        commandKeys.record(id: model.id, name: model.name, in: panel) { [weak self] in self?.refreshCommands() }
    }

    func show() {
        refreshCommands()
        refreshClipboard()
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

    func recordRegistered(_ value: LauncherShortcut) -> Bool {
        guard monitor != nil, panel.isKeyWindow else { return false }
        assign(value)
        return true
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
