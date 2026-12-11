import AppKit
import Carbon
import Quartz
import UniformTypeIdentifiers

private enum Layout {
    static let size = NSSize(width: 750, height: 474)
    static let pinnedHeading = "Pinned"
    static let recentHeading = "Most recent"
    static let clipboardListFraction: CGFloat = 0.38
    static let inset: CGFloat = 16
    static let row: CGFloat = 40
    static let searchHeight: CGFloat = 56
    static let footerHeight: CGFloat = 40
    static let icon = NSSize(width: 20, height: 20)
    static let rootIcon = NSSize(width: 22, height: 22)
    static let rootIconGap: CGFloat = 10
    static let rootHeadingHeight: CGFloat = 34
    static let rootCellID = NSUserInterfaceItemIdentifier("rootApplication")
    static let cellID = NSUserInterfaceItemIdentifier("application")
}

private final class FooterButton: NSButton {
    private static let padding: CGFloat = 6
    private static let radius: CGFloat = 6
    private let caption = NSTextField(labelWithString: "")
    private let labels = NSStackView()

    init(_ title: String, keys: [String]) {
        super.init(frame: .zero)
        isBordered = false
        caption.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        caption.setAccessibilityElement(false)
        labels.spacing = 2
        labels.addArrangedSubview(caption)
        labels.setCustomSpacing(Self.padding, after: caption)
        for key in keys {
            let badge = ActionKeycap(labelWithString: key)
            badge.font = .preferredFont(forTextStyle: .caption1)
            badge.setAccessibilityElement(false)
            labels.addArrangedSubview(badge)
        }
        addSubview(labels)
        updateTitle(title)
    }

    required init?(coder: NSCoder) { nil }

    func updateTitle(_ text: String) {
        title = text
        caption.stringValue = text
        isHidden = text.isEmpty
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override var intrinsicContentSize: NSSize {
        let fit = labels.fittingSize
        return NSSize(width: fit.width + Self.padding * 2, height: fit.height + Self.padding)
    }

    override var isEnabled: Bool {
        didSet { labels.alphaValue = isEnabled ? 1 : NSColor.disabledControlTextColor.alphaComponent }
    }

    override func layout() {
        super.layout()
        let fit = labels.fittingSize
        labels.frame = NSRect(x: Self.padding, y: (bounds.height - fit.height) / 2, width: fit.width, height: fit.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func draw(_ dirtyRect: NSRect) {
        if state == .on || isHighlighted {
            NSColor.quaternaryLabelColor.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius).fill()
        }
    }
}

private enum PackageAction {
    static let title = "Show Package Contents"
    static let directory = "Contents"
    static let key = "i"
    static let modifiers: NSEvent.ModifierFlags = [.option, .command]
}

private enum ApplicationCopy: String, CaseIterable {
    case name = "Copy Name"
    case path = "Copy Path"
    case identifier = "Copy Bundle Identifier"

    var menuKey: String { self == .identifier ? "c" : "." }
    var menuModifiers: NSEvent.ModifierFlags { self == .name ? .command : [.shift, .command] }

    static func matching(key: Int, modifiers: NSEvent.ModifierFlags?) -> Self? {
        switch (key, modifiers) {
        case (kVK_ANSI_C, [.option, .command]), (kVK_ANSI_Period, [.shift, .command]): return .path
        case (kVK_ANSI_C, [.control, .command]), (kVK_ANSI_Period, .command): return .name
        case (kVK_ANSI_C, [.shift, .command]): return .identifier
        default: return nil
        }
    }

    func value(for app: Application) -> String? {
        switch self {
        case .path: return app.path
        case .name: return app.name
        case .identifier: return Bundle(path: app.path)?.bundleIdentifier
        }
    }
}

private final class ResultScrollView: NSScrollView {
    private static let visibilityPreference = "AppleShowScrollBars"
    private static let alwaysVisible = "Always"

    override var scrollerStyle: NSScroller.Style {
        get { super.scrollerStyle }
        set {
            let always = UserDefaults.standard.string(forKey: Self.visibilityPreference) == Self.alwaysVisible
            super.scrollerStyle = always ? .legacy : .overlay
        }
    }
}

private class LauncherPanel: NSPanel {
    let filePreview = FilePreview()
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { !filePreview.urls.isEmpty }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { filePreview.begin(panel) }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { filePreview.end(panel) }
    var handleKey: ((Int) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handleKey?(Int(event.keyCode)) == true { return }
        super.sendEvent(event)
    }
}

private enum SearchResult {
    case systemCommand(SystemCommand)
    case windowCommand(WindowCommand)
    case scheduleCommand, createCalendarEvent, calendarEnable, calendarSettings, calendarEvent(ScheduleEvent), meetingReminder(ScheduleEvent)
    case screenshotSearch, screenshotLatest
    case fileCommand, file(FoundFile)
    case calculation(CalculatorAnswer)
    case queryHeading(String)
    case switchWindows, switchWindow(SwitchableWindow)
    case menuSearch(String)
    case menuItem(ApplicationMenuItem)
    case menuSettings
    case queryAction(QueryAction)
    case application(UInt64)
    case createSnippet, importSnippets, exportSnippets, searchSnippets(String)
    case snippet(Snippet)
    case sequence(SequenceCommand)
    case clipboardCommand
    case searchQuicklinks, createQuicklink, quicklinkTransfer(QuicklinkTransfer)
    case quicklink(Quicklink)
    case emoji(EmojiMatch)
    case emojiCommand
    case focusCommand, editFocusCommand, quickAICommand
    case settingsCommand
    case createNote, createDailyNote, searchNotes, noteDocument(NoteDocument)
    case notesCommand
    case clip(ClipboardEntry)
}

private final class RootResultCell: NSTableCellView {
    private static let dotSize: CGFloat = 3
    private static let gap: CGFloat = 2
    var isRunning = false {
        didSet { if oldValue != isRunning { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isRunning, let frame = imageView?.frame else { return }
        let y = isFlipped ? frame.maxY + Self.gap : frame.minY - Self.gap - Self.dotSize
        let dot = NSRect(x: frame.midX - Self.dotSize / 2, y: y, width: Self.dotSize, height: Self.dotSize)
        NSColor.secondaryLabelColor.setFill()
        NSBezierPath(ovalIn: dot).fill()
    }
}

private final class Launcher: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let builtInLinks = searchLinks().map { Quicklink(name: $0.name, target: $0.template, application: nil) }
    private var favorites = Favorites()
    private var quicklinkPins = Favorites(key: Quicklink.pinsKey)
    private var suggestions = RootSuggestions()
    private var aliases = CommandAliases()
    private var quicklinkCache = QuicklinkCache()
    private var savedLinks: [Quicklink] {
        get throws {
            try quicklinkCache.load(UserDefaults.standard.data(forKey: Quicklink.defaultsKey))
        }
    }
    private let currency = CurrencyCalculator()
    private let catalog = Catalog()
    private lazy var quickAI = QuickAI()
    private let focusStore = FocusStore()
    private lazy var focus = FocusPanel(store: focusStore)
    private lazy var note: FloatingNote = {
        let note = FloatingNote()
        note.onMouseDown = { [weak self] in self?.hideForOutsideClick() }
        note.requestBrowse = { [weak self] in self?.searchNotes() }
        return note
    }()
    private var noteSearchID: UUID?
    private var noteDocuments: [NoteDocument] = []
    private var noteSearchStatus: String?
    private var matches: [SearchResult] = []
    private static let emojiTitle = "Emoji Picker"
    private static let clipboardTitle = "Clipboard History"
    private let history = ClipboardHistory(archive: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Raycast Rust/PinnedClipboard.plist"))
    private var sequenceHUD: NSPanel?
    private static let sequenceHUDInset: CGFloat = 16
    private static let sequenceHUDDuration = DispatchTimeInterval.milliseconds(1200)
    private let sequence = ClipboardSequence()
    private static let pasteActivationDelay = DispatchTimeInterval.milliseconds(150)
    private var importingClipboard = false
    private var pendingV1Failure: (Error, V1ClipboardPreview?)?
    private var actionPanel: ActionPanel?
    private var snippetEditor: SnippetEditor?
    private let snippetLibrary = SnippetLibrary()
    private lazy var snippetExpansion = SnippetExpansion(snippetLibrary, history: history.snippetHistory)
    private var automaticFallbackRow: Int?
    private static let inlineFileLimit = 5
    private let autoQuit = AutoQuit()
    private let fileSearch = FileSearch()
    private lazy var screenshotStore = ScreenshotStore()
    private var screenshotPicker: ScreenshotPicker?
    private var screenshotRequest: UUID?
    private let schedule = Schedule()
    private lazy var calendarMenu = CalendarMenu(schedule: schedule) { [weak self] in
        self?.show()
        self?.openSchedule(create: false)
    }
    private lazy var eventEditor = CalendarEventEditor(schedule: schedule)
    private var wantsCalendarEditor = false
    private var reminderTimer: Timer?
    private var browsingSchedule = false
    private var windowRequest: UUID?
    private var switchableWindows = [SwitchableWindow]()
    private var loadingWindows = false
    private var menuRequest: UUID?
    private var menuItems: [ApplicationMenuItem] = []
    private var menuStatus: String?
    private var browsingFiles = false
    private var browsingQuicklinks = false
    private var browsingSnippets = false
    private var emojiSearchWidth: NSLayoutConstraint?
    private let emojiGrid = EmojiGrid()
    private var browsingEmoji = false
    private var browsingHistory = false
    private let quicklinkTags = NSPopUpButton()
    private var quicklinkSearchWidth: NSLayoutConstraint?
    private let clipboardTypes = NSPopUpButton()
    private let clipboardDetail = ClipboardDetail()
    private let clipboardDivider = NSBox()
    private var clipboardListWidth: NSLayoutConstraint?
    private var clipboardSearchWidth: NSLayoutConstraint?
    private static let systemQueue = DispatchQueue(label: "raycast.system-commands", qos: .userInitiated)
    private var runningSystemCommand = false
    private let windowManager = WindowManager()
    private var pasteTarget: NSRunningApplication?
    private let panel = LauncherPanel(contentRect: NSRect(origin: .zero, size: Layout.size),
        styleMask: [.titled, .fullSizeContentView, .closable], backing: .buffered, defer: false)
    private let field = NSTextField()
    private let table = NSTableView()
    private let footer = NSTextField(labelWithString: "")
    private let section = NSTextField(labelWithString: "Results")
    private let actions = FooterButton("Actions", keys: ["⌘", "K"])
    private let openButton = FooterButton("Open Application", keys: ["↵"])
    private var shortcutHint: String?
    private var settings: LauncherSettings?
    private lazy var commandKeys = CommandHotkeys { [weak self] in self?.runCommandShortcut($0) }
    private lazy var launcherShortcut = GlobalShortcut { [weak self] in self?.launcherShortcutPressed() }

    private var runningAppsObservation: NSKeyValueObservation?
    private var runningAppPaths = Set<String>()
    private var outsideClickMonitor: Any?
    private var historyRefreshPending = false
    private var resumeAfterOutsideClick = false

    private func launcherShortcutPressed() {
        if let recording = commandKeys.recording { recording(launcherShortcut.shortcut); return }
        guard settings?.cancelRecording() != true else { return }
        toggle()
    }
    private var rows: [UInt64: Application] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let appItem = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: LauncherSettings.title + "…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Raycast Rust", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = menu
        runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial, .new]) { [weak self] workspace, _ in
            let paths = Set(workspace.runningApplications.compactMap { $0.bundleURL?.path })
            DispatchQueue.main.async {
                guard let self, paths != self.runningAppPaths else { return }
                self.runningAppPaths = paths
                guard self.panel.isVisible, self.isRoot else { return }
                let visible = self.table.rows(in: self.table.visibleRect)
                guard visible.location != NSNotFound else { return }
                for row in visible.location..<NSMaxRange(visible) {
                    if let cell = self.table.view(atColumn: 0, row: row, makeIfNecessary: false) as? RootResultCell {
                        cell.isRunning = self.application(at: row).map { paths.contains($0.path) } ?? false
                    }
                }
            }
        }
        panel.title = "Raycast Rust"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.hideForOutsideClick()
        }
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        for button in [NSWindow.ButtonType.closeButton, .zoomButton, .miniaturizeButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.handleKey = { [weak self] in self?.handleKey($0) ?? false }
        history.changed = { [weak self] in
            guard let self, self.browsingHistory else { return }
            self.historyRefreshPending = true
            self.refreshHistoryIfReady()
        }
        if history.recordingEnabled { history.start() }
        if UserDefaults.standard.bool(forKey: SnippetLibrary.expansionKey), !snippetExpansion.start() {
            UserDefaults.standard.set(false, forKey: SnippetLibrary.expansionKey)
        }
        schedule.changed = { [weak self] in
            guard let self else { return }
            self.calendarMenu.update()
            guard self.browsingSchedule else { self.updateRootReminder(); return }
            self.refresh()
            if self.wantsCalendarEditor, !self.schedule.fetching, self.schedule.access == .available {
                self.wantsCalendarEditor = false
                self.eventEditor.show(in: self.panel)
            }
        }
        configureContent()
        autoQuit.start()
        calendarMenu.start()
        panel.center()
        shortcutHint = launcherShortcut.start()
        commandKeys.start()
        if !commandKeys.unavailable.isEmpty, shortcutHint == nil { shortcutHint = "Some command hotkeys are unavailable. Open Settings to update them." }
        if focusStore.current != nil { focus.restorePresentation() } else { show() }
    }

    private func configureContent() {
        guard let content = panel.contentView else { return }
        field.placeholderString = "Search applications…"
        field.font = .systemFont(ofSize: 17)
        field.isBezeled = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.focusRingType = .none
        field.delegate = self
        field.setAccessibilityLabel("Search applications")
        let column = NSTableColumn(identifier: Layout.cellID)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.rowHeight = Layout.row
        table.style = .inset
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        table.setAccessibilityLabel("Applications")
        let scroll = ResultScrollView()
        scroll.scrollerStyle = NSScroller.preferredScrollerStyle
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        scroll.drawsBackground = false
        section.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        section.textColor = .secondaryLabelColor
        let topRule = NSBox()
        let bottomRule = NSBox()
        for rule in [topRule, bottomRule] { rule.boxType = .separator }
        for button in [openButton, actions] {
            button.isBordered = false
            button.target = self
        }
        openButton.action = #selector(openSelection)
        actions.action = #selector(showActions)
        quicklinkTags.addItem(withTitle: Quicklink.allTags)
        quicklinkTags.setAccessibilityLabel(Quicklink.tagFilterLabel)
        quicklinkTags.target = self
        quicklinkTags.action = #selector(filterQuicklinks)
        clipboardTypes.addItems(withTitles: ["All Types"] + ClipboardKind.allCases.map(\.rawValue))
        clipboardTypes.setAccessibilityLabel("Filter clipboard by type")
        clipboardTypes.target = self
        clipboardTypes.action = #selector(filterClipboard)
        let badge = NSImageView(image: NSApp.applicationIconImage)
        badge.imageScaling = .scaleProportionallyUpOrDown
        badge.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(badge)
        emojiGrid.isHidden = true
        emojiGrid.groups.isHidden = true
        emojiGrid.groups.target = self
        emojiGrid.groups.action = #selector(filterEmoji)
        emojiGrid.changed = { [weak self] in self?.updatePrimaryAction() }
        emojiGrid.activated = { [weak self] in self?.openSelection() }
        let separator = NSBox()
        separator.boxType = .separator
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        separator.heightAnchor.constraint(equalToConstant: Layout.inset).isActive = true
        clipboardDivider.boxType = .separator
        let controls = NSStackView(views: [openButton, separator, actions])
        controls.spacing = Layout.inset / 4
        footer.font = .preferredFont(forTextStyle: .caption1)
        footer.textColor = .secondaryLabelColor
        for view in [field, emojiGrid.groups, scroll, emojiGrid, footer, topRule, bottomRule, section, controls, clipboardDetail, clipboardDivider, clipboardTypes, quicklinkTags] {
            content.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        let fullWidth = field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Layout.inset)
        fullWidth.priority = .defaultHigh
        fullWidth.isActive = true
        emojiSearchWidth = field.trailingAnchor.constraint(equalTo: emojiGrid.groups.leadingAnchor, constant: -Layout.inset)
        let listTrailing = scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor)
        listTrailing.priority = .defaultHigh
        listTrailing.isActive = true
        clipboardListWidth = scroll.widthAnchor.constraint(equalTo: content.widthAnchor, multiplier: Layout.clipboardListFraction)
        quicklinkSearchWidth = field.trailingAnchor.constraint(equalTo: quicklinkTags.leadingAnchor, constant: -Layout.inset)
        clipboardSearchWidth = field.trailingAnchor.constraint(equalTo: clipboardTypes.leadingAnchor, constant: -Layout.inset)
        let listTop = scroll.topAnchor.constraint(equalTo: section.bottomAnchor)
        resultsTop = listTop
        scrollingResultsTop = scroll.topAnchor.constraint(equalTo: topRule.bottomAnchor)
        NSLayoutConstraint.activate([
            quicklinkTags.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Layout.inset),
            quicklinkTags.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            quicklinkTags.widthAnchor.constraint(equalToConstant: Layout.size.width / 4),
            clipboardTypes.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Layout.inset),
            clipboardTypes.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            clipboardDetail.topAnchor.constraint(equalTo: topRule.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: Layout.size.width),
            clipboardDetail.widthAnchor.constraint(equalTo: content.widthAnchor, multiplier: 1 - Layout.clipboardListFraction),
            clipboardDivider.leadingAnchor.constraint(equalTo: clipboardDetail.leadingAnchor),
            clipboardDivider.topAnchor.constraint(equalTo: topRule.bottomAnchor),
            clipboardDivider.bottomAnchor.constraint(equalTo: bottomRule.topAnchor),
            clipboardDivider.widthAnchor.constraint(equalToConstant: 1),
            clipboardDetail.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            clipboardDetail.bottomAnchor.constraint(equalTo: bottomRule.topAnchor),
            field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Layout.inset),
            field.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -Layout.inset),
            emojiGrid.groups.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Layout.inset),
            emojiGrid.groups.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            field.centerYAnchor.constraint(equalTo: content.topAnchor, constant: Layout.searchHeight / 2),
            topRule.topAnchor.constraint(equalTo: content.topAnchor, constant: Layout.searchHeight),
            topRule.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            topRule.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            section.topAnchor.constraint(equalTo: topRule.bottomAnchor, constant: Layout.inset / 2),
            section.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            emojiGrid.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            emojiGrid.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            emojiGrid.topAnchor.constraint(equalTo: scroll.topAnchor),
            emojiGrid.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            listTop,
            bottomRule.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            bottomRule.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bottomRule.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            controls.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Layout.inset / 2),
            controls.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Layout.footerHeight),
            badge.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            badge.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: Layout.icon.width),
            badge.heightAnchor.constraint(equalToConstant: Layout.icon.height),
            footer.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: Layout.inset / 2),
            footer.trailingAnchor.constraint(lessThanOrEqualTo: controls.leadingAnchor),
            footer.centerYAnchor.constraint(equalTo: content.bottomAnchor, constant: -Layout.footerHeight / 2)
        ])
    }

    @objc private func showSettings() {
        if settings == nil {
            settings = LauncherSettings(binding: launcherShortcut, commandKeys: commandKeys, history: history, sequence: sequence, focusStore: focusStore, fileSearch: fileSearch, autoQuit: autoQuit) { [weak self] in
                self?.focus.refreshSnooze()
                self?.shortcutHint = nil
                self?.refresh()
            }
        }
        panel.orderOut(nil)
        settings?.show()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { note.save() ? .terminateNow : .terminateCancel }

    func applicationWillTerminate(_ notification: Notification) {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        snippetExpansion.stop()
        calendarMenu.stop()
        commandKeys.stop()
        launcherShortcut.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reopenLauncher()
        return true
    }

    private func hideForOutsideClick() {
        guard panel.isVisible, panel.attachedSheet == nil, panel.filePreview.urls.isEmpty else { return }
        resumeAfterOutsideClick = true
        panel.orderOut(nil)
    }

    private func reopenLauncher() {
        guard resumeAfterOutsideClick, pendingV1Failure == nil else { show(); return }
        resumeAfterOutsideClick = false
        let priorTarget = pasteTarget
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { pasteTarget = front }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        refreshHistoryIfReady()
        if windowRequest != nil { showWindows(field.stringValue) }
        if menuRequest != nil, priorTarget != pasteTarget { showMenuItems(field.stringValue) }
    }

    private func toggle() {
        if panel.isKeyWindow { dismiss() } else { reopenLauncher() }
    }

    private func show() {
        resumeAfterOutsideClick = false
        closeScreenshotSearch()
        panel.filePreview.close(returnToSearch: false)
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { pasteTarget = front }
        snippetEditor?.removeFromSuperview()
        snippetEditor = nil
        fileSearch.cancel()
        wantsCalendarEditor = false
        browsingSchedule = false
        if !calendarMenu.showing { schedule.clear() }
        clearNoteSearch()
        windowRequest = nil
        switchableWindows = []
        menuRequest = nil
        menuItems = []
        browsingFiles = false
        browsingQuicklinks = false
        browsingSnippets = false
        browsingEmoji = false
        browsingHistory = false
        field.placeholderString = "Search for apps and commands…"
        field.stringValue = ""
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        if let (error, prior) = pendingV1Failure {
            pendingV1Failure = nil
            showV1ScanFailure(error, prior: prior)
        }
        reminderTimer?.invalidate()
        if schedule.remindersEnabled, schedule.access == .available {
            schedule.reload(keepingSnapshot: calendarMenu.showing)
            reminderTimer = Timer.scheduledTimer(withTimeInterval: Schedule.minute, repeats: true) { [weak self] _ in
                guard let self, self.canUpdateRootReminder, !self.schedule.fetching else { return }
                self.schedule.reload(keepingSnapshot: true)
            }
        }
    }

    private var resultsTop: NSLayoutConstraint?
    private var scrollingResultsTop: NSLayoutConstraint?

    private var isRoot: Bool {
        windowRequest == nil && menuRequest == nil && !browsingSchedule && !browsingFiles && !browsingQuicklinks && !browsingSnippets && !browsingEmoji && !browsingHistory && noteSearchID == nil
    }

    private var canUpdateRootReminder: Bool {
        panel.isVisible && panel.attachedSheet == nil && actionPanel == nil && snippetEditor == nil
            && field.stringValue.isEmpty && isRoot
    }

    private func updateRootReminder() {
        guard canUpdateRootReminder else { return }
        let previous: ScheduleEvent?
        if case let .meetingReminder(event) = matches.dropFirst().first { previous = event } else { previous = nil }
        let next = schedule.reminder()
        guard previous?.id != next?.id || previous?.start != next?.start || previous?.title != next?.title else { return }
        let row = table.selectedRow
        let previousCount = matches.count
        refresh()
        let adjusted = row + matches.count - previousCount
        if row > 0, matches.indices.contains(adjusted) { select(adjusted) }
    }

    private func dismiss() {
        reminderTimer?.invalidate()
        reminderTimer = nil
        closeScreenshotSearch()
        panel.filePreview.close(returnToSearch: false)
        wantsCalendarEditor = false
        browsingSchedule = false
        if !calendarMenu.showing { schedule.clear() }
        closeActions()
        clearNoteSearch()
        fileSearch.cancel()
        panel.orderOut(nil)
        NSApp.hide(nil)
    }

    func controlTextDidChange(_ notification: Notification) { screenshotRequest = nil; refresh() }

    private func refreshHistoryIfReady() {
        guard historyRefreshPending, browsingHistory, panel.isVisible, actionPanel == nil else { return }
        let selectedID = selectedClip?.id
        let visible = table.visibleRect
        let visibleRows = table.rows(in: visible)
        var anchor: (id: UUID, offset: CGFloat)?
        if visible.minY > table.bounds.minY, visibleRows.location != NSNotFound {
            for row in visibleRows.location..<NSMaxRange(visibleRows) where matches.indices.contains(row) {
                if case let .clip(entry) = matches[row] {
                    anchor = (entry.id, table.rect(ofRow: row).minY - visible.minY)
                    break
                }
            }
        }
        refresh()
        var origin = visible.origin
        for (row, match) in matches.enumerated() {
            guard case let .clip(entry) = match else { continue }
            if entry.id == selectedID { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
            if let anchor, entry.id == anchor.id { origin.y = table.rect(ofRow: row).minY - anchor.offset }
        }
        table.scroll(origin)
    }

    private func addInlineFiles(for query: String, at index: Int) {
        guard LauncherSettings.includesRootFiles else { return }
        fileSearch.find(query) { [weak self] files, _ in
            guard let self, self.isRoot, self.field.stringValue == query, LauncherSettings.includesRootFiles,
                  !files.isEmpty else { return }
            let applications = Set(self.matches.indices.compactMap { self.application(at: $0)?.path })
            let results = files.lazy.filter { !applications.contains($0.url.path) }.prefix(Self.inlineFileLimit).map(SearchResult.file)
            guard !results.isEmpty else { return }
            let selected = self.table.selectedRow
            let preferFile = self.automaticFallbackRow == selected && self.actionPanel == nil
            let visible = self.table.visibleRect
            let firstVisible = self.table.rows(in: visible).location
            self.matches.insert(contentsOf: results, at: index)
            self.table.insertRows(at: IndexSet(integersIn: index..<(index + results.count)), withAnimation: [])
            if preferFile {
                self.select(index)
            } else if selected >= index {
                self.table.selectRowIndexes(IndexSet(integer: selected + results.count), byExtendingSelection: false)
            }
            if firstVisible != NSNotFound, firstVisible >= index {
                self.table.scroll(NSPoint(x: visible.minX, y: visible.minY + self.table.rect(ofRow: index + results.count).minY - self.table.rect(ofRow: index).minY))
            }
        }
    }

    private func refresh() {
        fileSearch.cancel()
        automaticFallbackRow = nil
        var inlineFileRow: Int?
        panel.filePreview.close(returnToSearch: false)
        closeActions()
        let query = field.stringValue
        let style: NSTableView.Style = isRoot ? .plain : .inset
        if table.style != style { table.style = style }
        let scrollingHeader = isRoot || browsingHistory
        section.isHidden = scrollingHeader
        if scrollingHeader { resultsTop?.isActive = false } else { scrollingResultsTop?.isActive = false }
        scrollingResultsTop?.isActive = scrollingHeader
        resultsTop?.constant = Layout.inset / 4
        resultsTop?.isActive = !scrollingHeader
        table.enclosingScrollView?.isHidden = browsingEmoji
        clipboardDivider.isHidden = !browsingHistory
        clipboardListWidth?.isActive = browsingHistory
        quicklinkTags.isHidden = !browsingQuicklinks
        quicklinkSearchWidth?.isActive = browsingQuicklinks
        clipboardSearchWidth?.isActive = browsingHistory
        if !browsingHistory { clipboardDetail.show(nil) }
        emojiSearchWidth?.isActive = browsingEmoji
        emojiGrid.isHidden = !browsingEmoji
        emojiGrid.groups.isHidden = !browsingEmoji
        if browsingSchedule {
            clipboardTypes.isHidden = true
            section.stringValue = Schedule.title
            let status: String
            switch schedule.access {
            case .off, .request:
                matches = schedule.fetching ? [] : [.calendarEnable]
                status = schedule.fetching ? "Waiting for calendar permission…" : "Enable access to see your upcoming events."
            case .denied, .writeOnly:
                matches = [.calendarSettings]
                status = schedule.access == .denied ? "Calendar access is denied." : "Full access is needed to read your schedule."
            case .restricted, .unknown:
                matches = []
                status = "Calendar access is restricted or unavailable."
            case .available:
                matches = schedule.matches(query).map(SearchResult.calendarEvent)
                status = schedule.fetching ? "Loading events…" : matches.isEmpty ? (query.isEmpty ? "No events in the next seven days" : "No matching events") : "Next seven days"
            }
            table.reloadData()
            if !matches.isEmpty { select(0) }
            footer.stringValue = schedule.notice ?? status
            actions.isEnabled = !schedule.fetching
            openButton.isEnabled = !matches.isEmpty
            updatePrimaryAction()
            return
        }
        if windowRequest != nil {
            clipboardTypes.isHidden = true
            section.stringValue = WindowSwitcher.title
            let trusted = AXIsProcessTrusted()
            matches = trusted ? switchableWindows.filter { $0.matches(query) }.map(SearchResult.switchWindow) : [.menuSettings]
            table.reloadData()
            if !matches.isEmpty { select(0) }
            openButton.isEnabled = !matches.isEmpty
            actions.isEnabled = trusted && !matches.isEmpty
            footer.stringValue = !trusted ? "Allow Accessibility access to switch windows." : loadingWindows ? "Reading windows…" : matches.isEmpty ? "No matching windows" : ""
            updatePrimaryAction()
            return
        }
        if menuRequest != nil {
            clipboardTypes.isHidden = true
            section.stringValue = MenuItemSearch.title
            matches = AXIsProcessTrusted() ? menuItems.filter { $0.matches(query) }.map(SearchResult.menuItem) : [.menuSettings]
            table.reloadData()
            if !matches.isEmpty { select(0) }
            actions.isEnabled = false
            footer.stringValue = menuStatus ?? (matches.isEmpty ? "No matching menu items" : "")
            updatePrimaryAction()
            return
        }
        if browsingFiles {
            matches = []
            table.reloadData()
            clipboardTypes.isHidden = true
            section.stringValue = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? FileSearch.recentTitle : QueryAction.files.rawValue
            footer.stringValue = "Searching…"
            actions.isEnabled = false
            openButton.isEnabled = false
            updatePrimaryAction()
            fileSearch.find(query) { [weak self] files, status in
                guard let self, self.browsingFiles, self.field.stringValue == query else { return }
                self.matches = files.map(SearchResult.file)
                self.table.reloadData()
                if !files.isEmpty { self.select(0) }
                if let status { self.footer.stringValue = status }
                self.actions.isEnabled = !files.isEmpty
                self.openButton.isEnabled = !files.isEmpty
                self.updatePrimaryAction()
            }
            return
        }
        var rootSection = "Results"
        var calculatorStatus: String?
        var quicklinkError: String?
        clipboardTypes.isHidden = !browsingHistory
        if noteSearchID != nil {
            matches = noteDocuments.filter { $0.matches(query) }.map(SearchResult.noteDocument)
        } else if browsingQuicklinks {
            do {
                let links = try builtInLinks + savedLinks
                updateQuicklinkTags(quicklinkCache.tags)
                let tag = quicklinkTags.selectedItem?.representedObject as? String
                let found = Quicklink.matching(query, in: links, tag: tag).map(SearchResult.quicklink)
                let grouped = quicklinkPins.grouped(found, identity: favoriteID)
                matches = grouped.favorites + grouped.other
            }
            catch { matches = []; quicklinkError = "Could not read saved Quicklinks" }
        } else if browsingSnippets {
            matches = snippetLibrary.matching(query).map(SearchResult.snippet)
        } else if browsingEmoji {
            matches = emojiGrid.load(query).map(SearchResult.emoji)
        } else if browsingHistory {
            historyRefreshPending = false
            let kind = clipboardTypes.titleOfSelectedItem.flatMap(ClipboardKind.init(rawValue:))
            let entries = history.results(matching: query, kind: kind)
            rootSection = entries.first.map { $0.pinned ? Layout.pinnedHeading : Layout.recentHeading } ?? Self.clipboardTitle
            matches = entries.map(SearchResult.clip)
            if entries.first?.pinned == true, let firstRecent = entries.firstIndex(where: { !$0.pinned }) {
                matches.insert(.queryHeading(Layout.recentHeading), at: firstRecent)
            }
        } else {
            matches = catalog.search(query: query).map(SearchResult.application)
            let links = builtInLinks + ((try? savedLinks) ?? [])
            let found = Quicklink.matching(query, in: links).map(SearchResult.quicklink)
            if query.isEmpty || WindowSwitcher.title.localizedStandardContains(query) { matches.append(.switchWindows) }
            if query.isEmpty || MenuItemSearch.title.localizedStandardContains(query) { matches.append(.menuSearch("")) }
            if query.isEmpty {
                matches.append(contentsOf: found)
                matches.append(.searchQuicklinks)
                matches.append(.createQuicklink)
            } else {
                matches.insert(contentsOf: found, at: 0)
                if Quicklink.searchTitle.localizedCaseInsensitiveContains(query) { matches.insert(.searchQuicklinks, at: 0) }
                if Quicklink.createTitle.localizedCaseInsensitiveContains(query) { matches.insert(.createQuicklink, at: 0) }
            }
            let transfers = QuicklinkTransfer.allCases.filter {
                query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query)
            }.map(SearchResult.quicklinkTransfer)
            if query.isEmpty { matches.append(contentsOf: transfers) } else { matches.insert(contentsOf: transfers, at: 0) }
            let system = SystemCommand.allCases.filter {
                query.isEmpty || ($0.rawValue + " " + SystemCommand.category).localizedCaseInsensitiveContains(query)
            }.map(SearchResult.systemCommand)
            if query.isEmpty { matches.append(contentsOf: system) } else { matches.insert(contentsOf: system, at: 0) }
            let windows = WindowCommand.allCases.filter {
                query.isEmpty || ($0.rawValue + " " + WindowCommand.category).localizedCaseInsensitiveContains(query)
            }.map(SearchResult.windowCommand)
            if query.isEmpty { matches.append(contentsOf: windows) } else { matches.insert(contentsOf: windows, at: 0) }
            if query.isEmpty { matches.append(.createCalendarEvent) }
            else if Schedule.createTitle.localizedCaseInsensitiveContains(query) { matches.insert(.createCalendarEvent, at: 0) }
            if query.isEmpty { matches.append(.scheduleCommand) }
            else if (Schedule.title + " Calendar").localizedCaseInsensitiveContains(query) { matches.insert(.scheduleCommand, at: 0) }
            for (title, result) in [(ScreenshotStore.searchTitle, SearchResult.screenshotSearch), (ScreenshotStore.latestTitle, .screenshotLatest)]
                where query.isEmpty || title.localizedCaseInsensitiveContains(query) {
                if query.isEmpty { matches.append(result) } else { matches.insert(result, at: 0) }
            }
            if query.isEmpty { matches.append(.fileCommand) }
            else if QueryAction.files.rawValue.localizedCaseInsensitiveContains(query) { matches.insert(.fileCommand, at: 0) }
            if query.isEmpty { matches.append(.emojiCommand) }
            else if Self.emojiTitle.localizedCaseInsensitiveContains(query) || "Search Emoji & Symbols".localizedCaseInsensitiveContains(query) { matches.insert(.emojiCommand, at: 0) }
            for (title, result) in [(Snippet.createTitle, SearchResult.createSnippet), (Snippet.searchTitle, .searchSnippets("")), (Snippet.importTitle, .importSnippets), (Snippet.exportTitle, .exportSnippets)] {
                if query.isEmpty { matches.append(result) }
                else if title.localizedCaseInsensitiveContains(query) { matches.insert(result, at: 0) }
            }
            if query.isEmpty { matches.append(.settingsCommand) }
            else if LauncherSettings.title.localizedCaseInsensitiveContains(query) { matches.insert(.settingsCommand, at: 0) }
            let focusTitle = focusStore.current == nil ? FocusStore.startTitle : FocusStore.activeTitle
            if focusStore.current != nil, query.isEmpty || FocusStore.editTitle.localizedCaseInsensitiveContains(query) { matches.insert(.editFocusCommand, at: 0) }
            if query.isEmpty { matches.append(.focusCommand) }
            else if focusTitle.localizedCaseInsensitiveContains(query) { matches.insert(.focusCommand, at: 0) }
            if query.isEmpty { matches.append(.quickAICommand) }
            else if QuickAI.title.localizedCaseInsensitiveContains(query) { matches.insert(.quickAICommand, at: 0) }
            let noteCommands: [(String, SearchResult)] = [(FloatingNote.title, .notesCommand), (FloatingNote.createTitle, .createNote), (FloatingNote.dailyTitle, .createDailyNote), (FloatingNote.searchTitle, .searchNotes)]
            let matchingNotes = noteCommands.filter { query.isEmpty || $0.0.localizedCaseInsensitiveContains(query) }.map { $0.1 }
            if query.isEmpty { matches.append(contentsOf: matchingNotes) } else { matches.insert(contentsOf: matchingNotes, at: 0) }
            for command in SequenceCommand.allCases where query.isEmpty || command.rawValue.localizedCaseInsensitiveContains(query) {
                matches.append(.sequence(command))
            }
            if query.isEmpty { matches.append(.clipboardCommand) }
            else if Self.clipboardTitle.localizedCaseInsensitiveContains(query) { matches.insert(.clipboardCommand, at: 0) }
            let favoriteSnippets = Set(favorites.ids.compactMap { id -> UUID? in
                if case let .snippet(uuid) = id { return uuid }
                return nil
            })
            if !favoriteSnippets.isEmpty {
                matches.append(contentsOf: snippetLibrary.items.filter {
                    favoriteSnippets.contains($0.id) && $0.matches(query)
                }.map(SearchResult.snippet))
            }
            if query.isEmpty {
                let grouped = favorites.grouped(matches, identity: favoriteID)
                let available = Set(grouped.other.compactMap(favoriteID))
                let ranked = suggestions.ranked(excluding: favorites.ids, available: available.contains)
                let suggested = Favorites.grouped(grouped.other, ordered: ranked, identity: favoriteID)
                matches = suggested.other
                if !suggested.favorites.isEmpty {
                    if !matches.isEmpty { matches.insert(.queryHeading(rootSection), at: 0) }
                    matches.insert(contentsOf: suggested.favorites, at: 0)
                    rootSection = RootSuggestions.title
                }
                if !grouped.favorites.isEmpty {
                    if !matches.isEmpty { matches.insert(.queryHeading(rootSection), at: 0) }
                    matches.insert(contentsOf: grouped.favorites, at: 0)
                    rootSection = Favorites.title
                }
            }
            if query.isEmpty, let event = schedule.reminder() {
                matches.insert(contentsOf: [.meetingReminder(event), .queryHeading(rootSection)], at: 0)
                rootSection = Schedule.reminderTitle
            }
            if let answer = CalculatorAnswer.calendarDays(query) ?? CalculatorAnswer.timeZone(query) ?? CalculatorAnswer.units(query) {
                matches.insert(.calculation(answer), at: 0)
            } else if let conversion = parseCurrency(input: query) {
                let evaluated = currency.evaluate(conversion) { [weak self] in
                    guard let self, self.panel.isVisible, !self.browsingHistory, !self.browsingEmoji,
                          parseCurrency(input: self.field.stringValue) != nil else { return }
                    self.refresh()
                }
                if let answer = evaluated.answer { matches.insert(.calculation(answer), at: 0) }
                calculatorStatus = evaluated.status
            } else if let answer = CalculatorAnswer.arithmetic(query) {
                matches.insert(.calculation(answer), at: 0)
            }

            let ranked = aliases.matching(query).compactMap(resolveCommand)
            if !ranked.isEmpty {
                let ids = Set(ranked.compactMap(favoriteID))
                let apps = Set(ranked.compactMap { result -> UInt64? in
                    if case let .application(index) = result { return index }
                    return nil
                })
                matches.removeAll { result in
                    if case let .application(index) = result { return apps.contains(index) }
                    return favoriteID(result).map(ids.contains) ?? false
                }
                matches.insert(contentsOf: ranked, at: 0)
            }
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if QueryAction.localPath(query) != nil { matches.insert(.queryAction(.openPath), at: 0) }
                inlineFileRow = matches.count + 1
                matches.append(.queryHeading("Use “" + query + "” with…"))
                if !QueryAction.files.rawValue.localizedCaseInsensitiveContains(query) { matches.append(.queryAction(.files)) }
                matches.append(.queryAction(.google))
                if !Snippet.searchTitle.localizedCaseInsensitiveContains(query) { matches.append(.searchSnippets(query)) }
                matches.append(.queryAction(.dictionary))
                if !MenuItemSearch.title.localizedStandardContains(query) { matches.append(.menuSearch(query)) }
            }
        }
        if case .calculation = matches.first { rootSection = CalculatorAnswer.title }
        let hasResults = !matches.isEmpty
        if scrollingHeader { matches.insert(.queryHeading(rootSection), at: 0) }
        if !browsingEmoji {
            table.reloadData()
            if let first = matches.indices.first(where: { self.tableView(table, shouldSelectRow: $0) }) { select(first) }
        }
        section.stringValue = rootSection
        footer.stringValue = browsingHistory ? (history.active ? "Recording · esc to return" : "Recording paused") : shortcutHint ?? ""
        if !hasResults && !browsingHistory { footer.stringValue = "No matching applications or commands" }
        if let calculatorStatus { footer.stringValue = calculatorStatus }
        if browsingEmoji {
            section.stringValue = "Results  " + String(matches.count)
            footer.stringValue = matches.isEmpty ? "No matching emoji or symbols" : (emojiAction == .paste ? "Return to insert · Esc to go back" : "Return to copy · Esc to go back")
        }
        if browsingSnippets {
            section.stringValue = Snippet.searchTitle
            footer.stringValue = matches.isEmpty ? "Create a snippet from Actions" : "Esc to return"
        }
        if noteSearchID != nil {
            section.stringValue = FloatingNote.searchTitle
            footer.stringValue = noteSearchStatus ?? (matches.isEmpty ? "No matching notes" : "Return to open note")
        }
        if browsingQuicklinks {
            section.stringValue = Quicklink.searchTitle
            footer.stringValue = quicklinkError ?? (matches.isEmpty ? "No matching Quicklinks" : "Return to open · Esc to return")
        }
        if let inlineFileRow {
            if inlineFileRow == 1 { automaticFallbackRow = table.selectedRow }
            addInlineFiles(for: query, at: inlineFileRow)
        }
        actions.isEnabled = browsingQuicklinks || browsingSnippets || browsingHistory || hasResults
        openButton.isEnabled = hasResults || (browsingHistory && !history.active)
        updatePrimaryAction()
    }

    private var selectedResult: SearchResult? {
        let index = browsingEmoji ? emojiGrid.selected : table.selectedRow
        return matches.indices.contains(index) ? matches[index] : nil
    }

    private var selectedSnippet: Snippet? {
        if case let .snippet(item) = selectedResult { return item }
        return nil
    }

    private var selectedClip: ClipboardEntry? {
        if case let .clip(entry) = selectedResult { return entry }
        return nil
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        automaticFallbackRow = nil
        updatePrimaryAction()
    }

    private func updatePrimaryAction() {
        if isRoot, footer.toolTip != nil { footer.stringValue = shortcutHint ?? "" }
        footer.toolTip = nil
        if browsingHistory { clipboardDetail.show(selectedClip) }
        let title: String
        switch selectedResult {
        case .calculation: title = CalculatorAnswer.copyTitle
        case .systemCommand, .windowCommand: title = "Run Command"
        case .meetingReminder: title = Schedule.joinTitle
        case .calendarEvent: title = "Open Event"
        case .calendarEnable: title = "Enable Access"
        case .calendarSettings: title = "Open Settings"
        case .scheduleCommand, .createCalendarEvent: title = "Open Command"
        case .noteDocument: title = "Open Note"
        case .screenshotSearch, .screenshotLatest, .fileCommand: title = "Open Command"
        case let .file(file):
            title = "Open"
            footer.stringValue = (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
            footer.lineBreakMode = .byTruncatingMiddle
            footer.toolTip = file.url.path
        case .switchWindow: title = WindowSwitcher.action
        case .switchWindows, .menuSearch: title = "Open Command"
        case .menuSettings: title = MenuItemSearch.settingsTitle
        case .menuItem: title = MenuItemSearch.runTitle
        case .queryHeading: title = ""
        case .queryAction(let action): title = action.title
        case .snippet: title = canInsert ? "Paste Snippet" : "Copy Snippet"
        case .exportSnippets, .importSnippets, .createSnippet, .searchSnippets: title = "Open Command"
        case let .emoji(item):
            title = emojiAction.rawValue
            footer.stringValue = (emojiGrid.pinned(item) ? "Pinned · " : "") + item.name
        case .application: title = "Open Application"
        case .quicklink: title = "Open Quicklink"
        case .quickAICommand, .emojiCommand, .searchQuicklinks, .createQuicklink, .quicklinkTransfer, .notesCommand, .createNote, .createDailyNote, .searchNotes, .focusCommand, .editFocusCommand, .settingsCommand, .sequence, .clipboardCommand: title = "Open Command"
        case .clip: title = history.primaryAction.rawValue
        case nil: title = browsingHistory && !history.active ? "Start Recording" : "Open"
        }
        if menuRequest != nil {
            switch selectedResult {
            case .menuSettings: openButton.isEnabled = true
            case let .menuItem(item): openButton.isEnabled = item.enabled
            default: openButton.isEnabled = false
            }
        }
        openButton.updateTitle(title)
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .queryHeading = matches[row] { return false }
        return true
    }

    private func select(_ row: Int) {
        guard matches.indices.contains(row) else { return }
        if case .queryHeading = matches[row] {
            select(row + (row < table.selectedRow ? -1 : 1))
            return
        }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        if row == 1, case .queryHeading = matches.first {
            table.scrollRowToVisible(0)
        } else {
            table.scrollRowToVisible(row)
        }
    }

    private static let numberedResultKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    private func navigateResults(_ direction: Int, modifiers: NSEvent.ModifierFlags) {
        let row = table.selectedRow
        guard matches.indices.contains(row) else { return }
        if modifiers == .command {
            let sectionStarts = matches.indices.filter { index in
                guard tableView(table, shouldSelectRow: index) else { return false }
                return index == 0 || !tableView(table, shouldSelectRow: index - 1)
            }
            let current = sectionStarts.last { $0 <= row } ?? row
            let next = direction > 0 ? sectionStarts.first { $0 > current } : sectionStarts.last { $0 < current } ?? sectionStarts.first
            if let next { select(next) }
            return
        }
        guard modifiers == .option else { select(row + direction); return }
        let y = table.rect(ofRow: row).midY + CGFloat(direction) * table.visibleRect.height
        var next = table.row(at: NSPoint(x: table.bounds.midX, y: y))
        if next < 0 { next = direction > 0 ? matches.count - 1 : 0 }
        if !tableView(table, shouldSelectRow: next) {
            let following = next + direction
            next = matches.indices.contains(following) ? following : next - direction
        }
        select(next)
    }

    private func handleKey(_ key: Int) -> Bool {
        if let picker = screenshotPicker {
            if key == kVK_Escape { show(); return true }
            return picker.handle(key, modifiers: NSApp.currentEvent?.modifierFlags ?? [])
        }
        if key == kVK_ANSI_Comma, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            showSettings()
            return true
        }
        if case .application = selectedResult,
           let field = ApplicationCopy.matching(key: key, modifiers: NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask)) {
            closeActions()
            copyApplication(field)
            return true
        }
        if let actionPanel {
            return actionPanel.handle(key, modifiers: NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? [])
        }
        if case let .switchWindow(window) = selectedResult, let event = NSApp.currentEvent,
           let action = SwitchableWindow.Action.matching(event) {
            if !event.isARepeat { performWindowAction(action, on: window) }
            return true
        }
        if key == kVK_ANSI_Period, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           case .noteDocument = selectedResult { toggleSelectedNotePin(); return true }
        if let editor = snippetEditor {
            if key == kVK_Escape { editor.cancel(); return true }
            if [kVK_Return, kVK_ANSI_KeypadEnter].contains(key), NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                editor.submit()
                return true
            }
            return false
        }
        if isRoot, panel.attachedSheet == nil, let event = NSApp.currentEvent,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let offset = Self.numberedResultKeys.firstIndex(of: key) {
            let rows = matches.indices.lazy.filter { self.tableView(self.table, shouldSelectRow: $0) }
            if !event.isARepeat, let row = rows.dropFirst(offset).first {
                select(row)
                openSelection()
            }
            return true
        }
        if case .file = selectedResult {
            let modifiers = NSApp.currentEvent?.modifierFlags ?? []
            if FilePreview.opens(key: key, modifiers: modifiers, listFocused: panel.firstResponder === table) {
                quickLookFile()
                return true
            }
        }
        if key == kVK_Tab, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty == true,
           isRoot {
            panel.orderOut(nil)
            quickAI.open(field.stringValue)
            return true
        }
        if key == kVK_ANSI_F, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift],
           selectedResult.flatMap(favoriteID) != nil {
            toggleFavorite()
            return true
        }
        if case .application = selectedResult {
            let modifiers = NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if key == kVK_ANSI_I, modifiers == PackageAction.modifiers { showPackageContents(); return true }
            if [kVK_Return, kVK_ANSI_KeypadEnter].contains(key), modifiers == .command { revealSelection(); return true }
        }
        if browsingSchedule, [kVK_Return, kVK_ANSI_KeypadEnter].contains(key), NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            joinSelectedEvent()
            return true
        }
        if browsingQuicklinks, key == kVK_ANSI_P, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            quicklinkTags.performClick(nil)
            return true
        }
        if browsingHistory, key == kVK_ANSI_P, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            clipboardTypes.performClick(nil)
            return true
        }
        if browsingHistory, key == kVK_ANSI_X,
           NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift] {
            chooseClipboardDeletion()
            return true
        }
        if browsingHistory, selectedClip != nil, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch key {
            case kVK_Return, kVK_ANSI_KeypadEnter: alternateClipboardAction()
            case kVK_ANSI_E: renameEntry()
            case kVK_ANSI_Period: pinEntry()
            case kVK_ANSI_X: deleteEntry()
            default: break
            }
            if [kVK_Return, kVK_ANSI_KeypadEnter, kVK_ANSI_E, kVK_ANSI_Period, kVK_ANSI_X].contains(key) { return true }
        }
        if browsingEmoji, case let .emoji(item) = selectedResult {
            let flags = NSApp.currentEvent?.modifierFlags.intersection([.command, .option, .shift, .control]) ?? []
            if flags == .command && key == kVK_ANSI_E { editEmojiKeywords(); return true }
            if flags == .command && key == kVK_ANSI_Minus { emojiGrid.adjustColumns(1); return true }
            if (flags == .command || flags == [.command, .shift]) && key == kVK_ANSI_Equal { emojiGrid.adjustColumns(-1); return true }
            if flags == .command && key == kVK_ANSI_0 { emojiGrid.adjustColumns(nil); return true }
            if flags == .command && key == kVK_ANSI_Period { pinEmoji(); return true }
            if flags == [.command, .shift] && key == kVK_Return, canInsert { keepEmojiOpen(); return true }
            if flags == .command && key == kVK_Return { copyEmoji(); return true }
            if flags == [.command, .option, .shift] && key == kVK_ANSI_C { copyEmojiUnicode(); return true }
            if flags == [.command, .option], !emojiTones(glyph: item.glyph).isEmpty {
                if key == kVK_ANSI_C { copyTone(); return true }
                if key == kVK_ANSI_V, canInsert { insertTone(); return true }
            }
            if flags.isEmpty {
                let steps = [kVK_UpArrow: -emojiGrid.columns, kVK_DownArrow: emojiGrid.columns, kVK_LeftArrow: -1, kVK_RightArrow: 1]
                if let step = steps[key] { emojiGrid.select(emojiGrid.selected + step); return true }
            }
        }
        if key == kVK_ANSI_K, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            if actions.isEnabled { showActions() }
            return true
        }
        switch key {
        case kVK_Escape:
            if windowRequest != nil || menuRequest != nil || browsingHistory || browsingEmoji || browsingSnippets || browsingQuicklinks || browsingFiles || browsingSchedule || noteSearchID != nil { show() } else { dismiss() }
        case kVK_Return, kVK_ANSI_KeypadEnter: openSelection()
        case kVK_UpArrow, kVK_DownArrow:
            let direction = key == kVK_DownArrow ? 1 : -1
            let modifiers = NSApp.currentEvent?.modifierFlags.intersection([.command, .option, .shift, .control]) ?? []
            navigateResults(direction, modifiers: modifiers)
        default: return false
        }
        return true
    }

    private func application(at row: Int) -> Application? {
        guard matches.indices.contains(row) else { return nil }
        guard case let .application(index) = matches[row] else { return nil }
        return application(index: index)
    }

    private func application(index: UInt64) -> Application? {
        if let app = rows[index] { return app }
        let app = catalog.application(index: index)
        rows[index] = app
        return app
    }

    private func favoriteID(_ result: SearchResult) -> FavoriteID? {
        switch result {
        case let .application(index): return application(index: index).map { .application($0.path) }
        case let .quicklink(link):
            switch link.commandIdentity {
            case let .legacy(name, target, app): return .quicklink(name, target, app)
            case let .unique(id): return .savedQuicklink(id)
            }
        case let .snippet(item): return .snippet(item.id)
        case let .systemCommand(command): return .system(command.rawValue)
        case let .windowCommand(command): return .window(command.rawValue)
        case .createCalendarEvent: return .createCalendarEvent
        case .scheduleCommand: return .mySchedule
        case .switchWindows: return .switchWindows
        case .menuSearch(""): return .searchMenuItems
        case .fileCommand: return .searchFiles
        case .emojiCommand: return .emojiPicker
        case .clipboardCommand: return .clipboardHistory
        case let .quicklinkTransfer(command): return .quicklinkTransfer(command.rawValue)
        case .searchQuicklinks: return .searchQuicklinks
        case .createQuicklink: return .createQuicklink
        case .exportSnippets: return .exportSnippets
        case .importSnippets: return .importSnippets
        case .createSnippet: return .createSnippet
        case .searchSnippets(""): return .searchSnippets
        case .focusCommand: return .focus
        case .settingsCommand: return .settings
        case .quickAICommand: return .quickAI
        case .createDailyNote: return .createDailyNote
        case .createNote: return .createNote
        case .searchNotes: return .searchNotes
        case let .sequence(command): return .sequence(command.rawValue)
        case .notesCommand: return .notes
        default: return nil
        }
    }

    private func resolveCommand(_ id: FavoriteID) -> SearchResult? {
        switch id {
        case let .application(path): return catalog.applicationIndex(path: path).map(SearchResult.application)
        case let .window(name): return WindowCommand(rawValue: name).map(SearchResult.windowCommand)
        case let .system(name): return SystemCommand(rawValue: name).map(SearchResult.systemCommand)
        case let .sequence(name): return SequenceCommand(rawValue: name).map(SearchResult.sequence)
        case let .quicklinkTransfer(name): return QuicklinkTransfer(rawValue: name).map(SearchResult.quicklinkTransfer)
        case let .quicklink(name, target, app):
            let links = builtInLinks + ((try? savedLinks) ?? [])
            return links.first { $0.commandIdentity == .legacy(name, target, app) }.map(SearchResult.quicklink)
        case let .savedQuicklink(id):
            return (try? savedLinks)?.first { $0.commandIdentity == .unique(id) }.map(SearchResult.quicklink)
        case let .snippet(id): return snippetLibrary.items.first { $0.id == id }.map(SearchResult.snippet)
        case .settings: return .settingsCommand
        case .quickAI: return .quickAICommand
        case .createCalendarEvent: return .createCalendarEvent
        case .mySchedule: return .scheduleCommand
        case .switchWindows: return .switchWindows
        case .searchMenuItems: return .menuSearch("")
        case .searchFiles: return .fileCommand
        case .emojiPicker: return .emojiCommand
        case .clipboardHistory: return .clipboardCommand
        case .searchQuicklinks: return .searchQuicklinks
        case .createQuicklink: return .createQuicklink
        case .createSnippet: return .createSnippet
        case .exportSnippets: return .exportSnippets
        case .importSnippets: return .importSnippets
        case .searchSnippets: return .searchSnippets("")
        case .focus: return .focusCommand
        case .notes: return .notesCommand
        case .createDailyNote: return .createDailyNote
        case .createNote: return .createNote
        case .searchNotes: return .searchNotes
        }
    }

    private func runSystemCommand(_ command: SystemCommand, percentage: String? = nil) {
        runningSystemCommand = true
        Self.systemQueue.async {
            let result = Result { try command.run(percentage: percentage) }
            DispatchQueue.main.async {
                self.runningSystemCommand = false
                guard case .systemCommand(command) = self.selectedResult else { return }
                switch result {
                case .success: self.dismiss()
                case let .failure(error): self.footer.stringValue = error.localizedDescription; self.footer.toolTip = error.localizedDescription
                }
            }
        }
    }

    @objc private func editAlias() {
        guard let id = selectedResult.flatMap(favoriteID) else { return }
        let alert = NSAlert()
        alert.messageText = "Set Alias"
        alert.informativeText = "Use this keyword in root search. Clear it to remove the alias."
        let input = NSTextField(string: aliases.values[id] ?? "")
        input.frame.size.width = Layout.size.width / 2
        input.placeholderString = "Add Alias"
        alert.accessoryView = input
        alert.window.initialFirstResponder = input
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            do {
                try self.aliases.set(input.stringValue, for: id)
                self.refresh()
                if let row = self.matches.firstIndex(where: { self.favoriteID($0) == id }) { self.select(row) }
            } catch { self.footer.stringValue = error.localizedDescription }
        }
    }

    @objc private func setCommandShortcut() {
        guard let id = selectedResult.flatMap(favoriteID), table.selectedRow >= 0,
              let cell = table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true) as? NSTableCellView,
              let name = cell.accessibilityLabel() else { return }
        commandKeys.record(id: id, name: name, in: panel) { [weak self] in
            guard let self else { return }
            self.table.reloadData()
            self.panel.makeFirstResponder(self.field)
        }
    }

    private func runCommandShortcut(_ id: FavoriteID) {
        if let key = commandKeys.binding(id)?.shortcut, settings?.recordRegistered(key) == true { return }
        guard let result = resolveCommand(id) else { showSequenceHUD("This command is no longer available."); return }
        if case let .sequence(command) = result {
            switch command {
            case .reset: resetSequence()
            case .paste:
                let front = NSWorkspace.shared.frontmostApplication
                if front != .current { pasteTarget = front }
                else if !panel.isKeyWindow { pasteTarget = nil }
                if history.active { history.capture() }
                guard canInsert else { showSequenceHUD("Allow Accessibility to paste in the active application."); return }
                guard !history.entries.isEmpty else { showSequenceHUD("Clipboard history is empty"); return }
                pasteSequentially()
            }
            return
        }
        show()
        matches = [result]
        table.reloadData()
        select(0)
        openSelection()
    }

    @objc private func toggleFavorite() { toggleSelectedPin(inLibrary: false) }
    @objc private func toggleQuicklinkPin() { toggleSelectedPin(inLibrary: true) }

    private func toggleSelectedPin(inLibrary: Bool) {
        guard let id = selectedResult.flatMap(favoriteID) else { return }
        do {
            if inLibrary { try quicklinkPins.toggle(id) } else { try favorites.toggle(id) }
            refresh()
            if let index = matches.firstIndex(where: { favoriteID($0) == id }) { select(index) }
        } catch { footer.stringValue = error.localizedDescription }
    }

    private func closeActions() {
        guard let actionPanel else { return }
        actionPanel.removeFromSuperview()
        self.actionPanel = nil
        actions.state = .off
        panel.makeFirstResponder(field)
        if historyRefreshPending { DispatchQueue.main.async { [weak self] in self?.refreshHistoryIfReady() } }
    }

    @objc private func showActions() {
        if actionPanel != nil { closeActions(); return }
        guard let container = panel.contentView else { return }
        let menu = NSMenu()
        let choices: [(String, Selector)]
        if browsingSchedule {
            var items: [(String, Selector)] = []
            if case let .calendarEvent(event) = selectedResult {
                items.append(("Open Event in Calendar", #selector(openSelection)))
                if event.meeting != nil { items.append(("Join Meeting", #selector(joinSelectedEvent))) }
            } else if case .calendarEnable = selectedResult {
                items.append((Schedule.enableTitle, #selector(openSelection)))
            } else if case .calendarSettings = selectedResult {
                items.append((Schedule.settingsTitle, #selector(openSelection)))
            }
            if schedule.access == .available {
                items.append((Schedule.createTitle, #selector(showCalendarEditor)))
                items.append((Schedule.selectTitle, #selector(chooseCalendars)))
                items.append((schedule.remindersEnabled ? Schedule.hideReminder : Schedule.showReminder, #selector(toggleRootReminder)))
                items.append((Schedule.reminderOptionsTitle, #selector(configureRootReminder)))
                items.append((calendarMenu.enabled ? CalendarMenu.hideTitle : CalendarMenu.showTitle, #selector(toggleCalendarMenu)))
            }
            items.append(("Refresh Schedule", #selector(refreshSchedule)))
            if schedule.enabled { items.append(("Disable Calendar Access", #selector(disableSchedule))) }
            choices = items
        } else if case .meetingReminder = selectedResult {
            choices = [(Schedule.joinTitle, #selector(openSelection))]
        } else if noteSearchID != nil {
            if case let .noteDocument(document) = selectedResult {
                choices = [("Open Note", #selector(openSelection)), (document.pinnedAt == nil ? FloatingNote.pinTitle : FloatingNote.unpinTitle, #selector(toggleSelectedNotePin))]
            } else { choices = [] }
        } else if case .file = selectedResult {
            choices = [("Open", #selector(openSelection)), (FilePreview.title, #selector(quickLookFile)), (FileViewer.revealTitle(), #selector(revealFile))]
        } else if browsingSnippets || selectedSnippet != nil {
            var items: [(String, Selector)] = []
            if case let .snippet(item) = selectedResult {
                if canInsert { items.append(("Paste Snippet", #selector(openSelection))) }
                items += [("Copy Snippet", #selector(copySnippet)),
                          (item.isPinned ? Snippet.unpinTitle : Snippet.pinTitle, #selector(toggleSnippetPin)),
                          ("Edit Snippet…", #selector(editSnippet)), ("Delete Snippet…", #selector(deleteSnippet))]
            }
            if browsingSnippets {
                items.append((Snippet.importTitle, #selector(importSnippets)))
                items.append((Snippet.exportTitle, #selector(exportSnippets)))
                items.append((Snippet.createTitle, #selector(createSnippet)))
                items.append((snippetExpansion.active ? "Disable Keyword Expansion" : "Enable Keyword Expansion", #selector(toggleSnippetExpansion)))
            }
            choices = items
        } else if browsingHistory {
            var items: [(String, Selector)] = []
            if let entry = selectedClip {
                menu.addItem(withTitle: history.primaryAction.rawValue, action: #selector(openSelection), keyEquivalent: "").target = self
                for format in entry.pasteFormats {
                    let item = menu.addItem(withTitle: format.rawValue, action: #selector(pasteFormatted(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = format.rawValue
                }
                if !entry.images.isEmpty {
                    for mode in ClipboardImageText.allCases {
                        let item = menu.addItem(withTitle: mode.rawValue, action: #selector(copyImageText(_:)), keyEquivalent: "")
                        item.target = self
                        item.representedObject = mode.rawValue
                    }
                }
                items = [(history.primaryAction.alternate.rawValue, #selector(alternateClipboardAction)), ("Rename Entry…", #selector(renameEntry)),
                         (entry.pinned ? "Unpin" : "Pin", #selector(pinEntry)), ("Delete Entry", #selector(deleteEntry))]
                if entry.isTextGroup {
                    let edit = menu.addItem(withTitle: ClipboardContentEditor.title, action: #selector(editClipboardContent(_:)), keyEquivalent: "")
                    edit.target = self
                    edit.representedObject = entry.id
                }
                let share = menu.addItem(withTitle: ClipboardShare.title, action: #selector(shareClipboardEntry(_:)), keyEquivalent: "")
                share.target = self
                share.representedObject = entry.id
                if entry.isTextGroup { items.append((ClipboardEntry.saveAsSnippetTitle, #selector(saveClipAsSnippet))) }
            }
            if !history.entries.isEmpty { items.append((ClipboardDeletion.title, #selector(chooseClipboardDeletion))) }
            items.append((SequenceCommand.paste.rawValue, #selector(pasteSequentially)))
            items.append((SequenceCommand.reset.rawValue, #selector(resetSequence)))
            items.append((history.active ? "Pause Recording" : "Start Recording", #selector(toggleCapture)))
            if !importingClipboard {
                items.append(("Import Raycast Clipboard History…", #selector(importClipboard)))
                items.append((RaycastV1Clipboard.actionTitle, #selector(importV1Clipboard)))
                items.append((ClipboardPNGRecovery.actionTitle, #selector(recoverCachedPNGs)))
            }
            choices = items
        } else if case let .systemCommand(command) = selectedResult {
            choices = [(command.rawValue, #selector(openSelection))]
        } else if case let .windowCommand(command) = selectedResult {
            choices = [(command.rawValue, #selector(openSelection))]
        } else if case .calculation = selectedResult {
            choices = [(CalculatorAnswer.copyTitle, #selector(openSelection))]
        } else if case let .switchWindow(window) = selectedResult {
            menu.addItem(withTitle: WindowSwitcher.action, action: #selector(openSelection), keyEquivalent: "").target = self
            for action in SwitchableWindow.Action.allCases {
                let item = menu.addItem(withTitle: window.label(for: action), action: #selector(selectedWindowAction(_:)), keyEquivalent: action.key)
                item.target = self
                item.keyEquivalentModifierMask = action.modifiers
                item.representedObject = action
            }
            choices = []
        } else if case .switchWindows = selectedResult {
            choices = [(WindowSwitcher.title, #selector(openSelection))]
        } else if case .menuSearch = selectedResult {
            choices = [(MenuItemSearch.title, #selector(openSelection))]
        } else if case let .queryAction(action) = selectedResult {
            choices = [(action.title, #selector(openSelection))]
        } else if browsingEmoji, case let .emoji(item) = selectedResult {
            let paste = (EmojiPrimaryAction.paste.rawValue, #selector(insertSelectedEmoji))
            let copy = (EmojiPrimaryAction.copy.rawValue, #selector(copyEmoji))
            var list: [(String, Selector)] = canInsert ? (emojiAction == .paste ? [paste, copy] : [copy, paste]) : [copy]
            if canInsert { list.append(("Paste and Keep Window Open", #selector(keepEmojiOpen))) }
            list.append(("Copy Unicode", #selector(copyEmojiUnicode)))
            list.append((emojiGrid.pinned(item) ? "Unpin Emoji" : "Pin Emoji", #selector(pinEmoji)))
            list.append(("Assign Custom Keywords…", #selector(editEmojiKeywords)))
            if !emojiTones(glyph: item.glyph).isEmpty {
                list.append(("Copy with Skin Tone…", #selector(copyTone)))
                if canInsert { list.append(("Paste with Skin Tone…", #selector(insertTone))) }
            }
            choices = list
        } else if browsingQuicklinks {
            var items: [(String, Selector)] = []
            if case let .quicklink(link) = selectedResult {
                items = [("Open Quicklink", #selector(openSelection)), (Quicklink.copyNameTitle, #selector(copyQuicklink(_:))),
                         (Quicklink.copyLinkTitle, #selector(copyQuicklink(_:)))]
                if let id = favoriteID(.quicklink(link)) {
                    items.append((quicklinkPins.ids.contains(id) ? Quicklink.unpinTitle : Quicklink.pinTitle, #selector(toggleQuicklinkPin)))
                }
                if link.savedIndex != nil {
                    items.append((QuicklinkChange.editTitle, #selector(editQuicklink)))
                    items.append((QuicklinkChange.duplicateTitle, #selector(duplicateQuicklink)))
                }
            }
            items.append((Quicklink.createTitle, #selector(createQuicklink)))
            choices = items
        } else if case .quicklink = selectedResult {
            choices = [("Open Quicklink", #selector(openSelection))]
        } else if application(at: table.selectedRow) == nil {
            choices = [("Open Command", #selector(openSelection))]
        } else {
            choices = [("Open Application", #selector(openSelection)), (FileViewer.revealTitle(), #selector(revealSelection)),
                       (PackageAction.title, #selector(showPackageContents))]
        }
        for (title, action) in choices {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            if action == #selector(revealSelection) { item.keyEquivalent = "\r" }
            if action == #selector(showPackageContents) {
                item.keyEquivalent = PackageAction.key
                item.keyEquivalentModifierMask = PackageAction.modifiers
            }
        }
        if case .application = selectedResult {
            if let selected = application(at: table.selectedRow),
               let id = Bundle(url: URL(fileURLWithPath: selected.path))?.bundleIdentifier, AutoQuit.permits(id) {
                let title = autoQuit.rules[id] == nil ? AutoQuit.enable : AutoQuit.disable
                let option = menu.addItem(withTitle: title, action: #selector(toggleAutoQuit(_:)), keyEquivalent: "")
                option.target = self
                option.representedObject = id
            }
            for field in ApplicationCopy.allCases {
                let item = menu.addItem(withTitle: field.rawValue, action: #selector(copyApplicationItem(_:)), keyEquivalent: field.menuKey)
                item.target = self
                item.representedObject = field
                item.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)
                item.keyEquivalentModifierMask = field.menuModifiers
            }
        }
        if let id = selectedResult.flatMap(favoriteID) {
            menu.addItem(withTitle: aliases.values[id] == nil ? "Set Alias…" : "Edit Alias…", action: #selector(editAlias), keyEquivalent: "").target = self
            let hotkeyTitle = commandKeys.binding(id) == nil ? CommandHotkeys.setTitle : CommandHotkeys.editTitle
            menu.addItem(withTitle: hotkeyTitle, action: #selector(setCommandShortcut), keyEquivalent: "").target = self
            let title = favorites.ids.contains(id) ? Favorites.removeTitle : Favorites.addTitle
            let item = menu.addItem(withTitle: title, action: #selector(toggleFavorite), keyEquivalent: Favorites.shortcut)
            item.keyEquivalentModifierMask = [.command, .shift]
            item.target = self
        }
        if noteSearchID != nil { menu.items.first { $0.action == #selector(toggleSelectedNotePin) }?.keyEquivalent = "." }
        if case .file = selectedResult { menu.items.first { $0.action == #selector(quickLookFile) }?.keyEquivalent = "y" }
        if browsingSchedule { menu.items.first { $0.action == #selector(joinSelectedEvent) }?.keyEquivalent = "\r" }
        if browsingHistory {
            let keys: [Selector: String] = [#selector(alternateClipboardAction): "\r", #selector(renameEntry): "e", #selector(pinEntry): ".", #selector(deleteEntry): "x"]
            for item in menu.items { if let action = item.action, let key = keys[action] { item.keyEquivalent = key } }
        }
        let cell = table.selectedRow >= 0 ? table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true) as? NSTableCellView : nil
        let context = cell?.textField?.stringValue ?? section.stringValue
        actions.state = .on
        actionPanel = ActionPanel(items: menu.items, title: context, in: container, above: Layout.footerHeight) { [weak self] item in
            guard let self else { return }
            self.closeActions()
            if let item, let action = item.action { NSApp.sendAction(action, to: self, from: item) }
        }
    }

    @objc private func copyApplicationItem(_ sender: NSMenuItem) {
        if let field = sender.representedObject as? ApplicationCopy { copyApplication(field) }
    }

    private func copyApplication(_ field: ApplicationCopy) {
        guard let app = application(at: table.selectedRow) else { return }
        guard let value = field.value(for: app), !value.isEmpty else {
            footer.stringValue = "Bundle identifier unavailable"
            return
        }
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(value, forType: .string) { dismiss() }
        else { footer.stringValue = "Copy failed" }
    }

    @objc private func toggleAutoQuit(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        autoQuit.set(id, minutes: autoQuit.rules[id] == nil ? AutoQuit.inherited : nil)
    }

    @objc private func showPackageContents() {
        guard let app = application(at: table.selectedRow) else { return }
        let contents = URL(fileURLWithPath: app.path).appendingPathComponent(PackageAction.directory, isDirectory: true)
        guard (try? contents.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
              NSWorkspace.shared.open(contents) else {
            footer.stringValue = "Could not open the package contents of " + app.name
            return
        }
        dismiss()
    }

    @objc private func revealSelection() {
        guard let app = application(at: table.selectedRow) else { return }
        dismiss()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
    }

    @objc private func importV1Clipboard() {
        guard !importingClipboard else { return }
        let alert = NSAlert()
        alert.messageText = "Preview Raycast v1 clipboard text?"
        alert.informativeText = "Raycast Rust will open the English Clipboard History view in Raycast v1 and select entries to verify their text and pins. Keep Raycast in front while it scans. If another app takes focus, reopen Raycast Rust to review the interruption and retry. Press Escape to cancel. Your system clipboard stays untouched."
        alert.addButton(withTitle: "Preview")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            self.scanV1Clipboard()
        }
    }

    private func scanV1Clipboard(resuming prior: V1ClipboardPreview? = nil) {
        importingClipboard = true
        panel.orderOut(nil)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try RaycastV1Clipboard().scan(resuming: prior) }
            DispatchQueue.main.async {
                self.importingClipboard = false
                if case let .failure(error) = result,
                   let interruption = error as? RaycastV1Clipboard.Interruption, interruption.lostFocus,
                   !self.panel.isKeyWindow {
                    self.pendingV1Failure = (error, prior)
                    return
                }
                NSApp.activate(ignoringOtherApps: true)
                self.panel.makeKeyAndOrderFront(nil)
                switch result {
                case let .success(batch): self.previewV1Clipboard(batch)
                case let .failure(error):
                    self.showV1ScanFailure(error, prior: prior)
                }
            }
        }
    }

    private func showV1ScanFailure(_ error: Error, prior: V1ClipboardPreview?) {
        let alert = NSAlert()
        alert.messageText = "Clipboard preview stopped"
        alert.informativeText = error.localizedDescription + " Nothing was imported. Retry starts a new scan. Leave Raycast Clipboard History in front and avoid copying until the preview is ready."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Retry from Start")
        if prior != nil { alert.addButton(withTitle: "Review Earlier Preview") }
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self else { return }
            if response == .alertSecondButtonReturn { self.scanV1Clipboard() }
            if response == .alertThirdButtonReturn, var verified = prior {
                verified.cursor = nil
                self.previewV1Clipboard(verified)
            }
        }
    }

    private func previewV1Clipboard(_ batch: V1ClipboardPreview) {
        let alert = NSAlert()
        alert.messageText = "Import verified Raycast v1 text?"
        let count = batch.uniqueCount
        alert.informativeText = """
        Verified text entries: \(batch.items.count), including \(batch.items.filter(\.pinned).count) pinned. Identical texts combined: \(batch.items.count - count).
        Non-text entries skipped: \(batch.unsupported). Unverified entries skipped: \(batch.unverified).\(batch.limited ? " Scan limit reached." : "")
        Imports plain text and pins. Original formatting, groups and copy dates are unavailable. A private backup is saved before existing history changes.
        """
        if batch.cursor != nil { alert.addButton(withTitle: "Continue Scan") }
        if count > 0 { alert.addButton(withTitle: "Import") }
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self else { return }
            if batch.cursor != nil, response == .alertFirstButtonReturn { self.scanV1Clipboard(resuming: batch); return }
            let importResponse = batch.cursor == nil ? NSApplication.ModalResponse.alertFirstButtonReturn : .alertSecondButtonReturn
            guard count > 0, response == importResponse else { return }
            do {
                let directory = self.history.archive.deletingLastPathComponent().appendingPathComponent("Clipboard Migration Backups", isDirectory: true)
                let added = try batch.apply(to: self.history, backupDirectory: directory)
                self.refresh()
                self.footer.stringValue = "Imported \(added) new entries"
            } catch { self.footer.stringValue = error.localizedDescription }
        }
    }

    @objc private func recoverCachedPNGs() {
        guard !importingClipboard else { return }
        let picker = NSOpenPanel()
        picker.title = "Choose a Clipboard Cache Backup Folder"
        picker.message = "Choose the folder containing the PNG files. Only files directly inside this folder are checked."
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.beginSheetModal(for: panel) { [weak self] response in
            guard response == .OK, let self, let folder = picker.url else { return }
            self.importingClipboard = true
            self.footer.stringValue = "Checking PNG files…"
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try ClipboardPNGRecovery(folder: folder) }
                DispatchQueue.main.async {
                    switch result {
                    case let .failure(error):
                        self.importingClipboard = false
                        self.footer.stringValue = error.localizedDescription
                    case let .success(batch):
                        let alert = batch.preview(in: self.history)
                        let canRecover = alert.buttons.count > 1
                        alert.beginSheetModal(for: self.panel) { response in
                            defer { self.importingClipboard = false }
                            guard canRecover, response == .alertFirstButtonReturn else { self.refresh(); return }
                            do {
                                let folder = self.history.archive.deletingLastPathComponent().appendingPathComponent("Clipboard Migration Backups", isDirectory: true)
                                let added = try batch.apply(to: self.history, backupDirectory: folder)
                                self.refresh()
                                self.footer.stringValue = "Recovered \(added) new images"
                            } catch { self.footer.stringValue = error.localizedDescription }
                        }
                    }
                }
            }
        }
    }

    @objc private func importClipboard() {
        guard !importingClipboard else { return }
        let picker = NSOpenPanel()
        picker.title = "Choose a Raycast v2 Export"
        if let type = UTType(filenameExtension: "rayconfig") { picker.allowedContentTypes = [type] }
        picker.beginSheetModal(for: panel) { [weak self] response in
            guard response == .OK, let self, let url = picker.url else { return }
            self.unlockClipboardExport(url)
        }
    }

    private func unlockClipboardExport(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = "Unlock Clipboard History"
        alert.informativeText = "Enter the export passphrase to preview the clipboard entries on this Mac."
        let password = NSSecureTextField()
        password.sizeToFit()
        password.frame.size.width = Layout.size.width / 2
        alert.accessoryView = password
        alert.window.initialFirstResponder = password
        alert.addButton(withTitle: "Preview")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] response in
            defer { password.stringValue = "" }
            guard response == .alertFirstButtonReturn, let self else { return }
            self.importingClipboard = true
            let passphrase = password.stringValue
            self.footer.stringValue = "Reading clipboard export…"
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try readRaycastClipboardExport(path: url.path, passphrase: passphrase) }
                DispatchQueue.main.async {
                    self.importingClipboard = false
                    switch result {
                    case .success(let batch):
                        self.refresh()
                        self.previewClipboardImport(batch)
                    case .failure(let error):
                        let alert = NSAlert()
                        alert.messageText = "Could not read Clipboard History"
                        switch error as? RaycastExportError {
                        case .Authentication: alert.informativeText = "Check the passphrase and try again. A modified export also fails to unlock."
                        case .Format: alert.informativeText = "Choose an encrypted Raycast v2 export."
                        case .TooLarge: alert.informativeText = "This export exceeds the import size limit."
                        case .NoClipboard: alert.informativeText = "Clipboard History was not included in this export."
                        default: alert.informativeText = "The export is unreadable, corrupt or unsupported."
                        }
                        alert.beginSheetModal(for: self.panel)
                        self.refresh()
                    }
                }
            }
        }
    }

    private func previewClipboardImport(_ batch: RaycastClipBatch) {
        let alert = NSAlert()
        alert.messageText = "Import Clipboard History?"
        let pinned = batch.rows.filter(\.pinned).count
        alert.informativeText = "\(batch.rows.count) text entries, including \(pinned) pinned. Entries with omitted formats: \(batch.partial). Unsupported entries skipped: \(batch.skipped), including \(batch.skippedPins) pinned."
        if !batch.rows.isEmpty { alert.addButton(withTitle: "Import") }
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self else { return }
            self.refresh()
            guard !batch.rows.isEmpty, response == .alertFirstButtonReturn else { return }
            do {
                let count = try self.history.importRaycast(batch.rows)
                self.refresh()
                self.footer.stringValue = "Imported \(count) new entries"
            } catch { self.footer.stringValue = error.localizedDescription }
        }
    }

    @objc private func toggleCapture() {
        history.setRecording(!history.active)
        settings?.refreshClipboard()
        refresh()
    }

    @objc private func copyImageText(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let mode = ClipboardImageText(rawValue: value),
              let entry = selectedClip else { return }
        history.copyImageText(mode, from: entry) { [weak self] message in
            guard let self, self.browsingHistory, self.selectedClip?.id == entry.id else { return }
            self.footer.stringValue = message
        }
    }

    @objc private func pasteFormatted(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let format = ClipboardFormat(rawValue: name),
              let entry = selectedClip else { return }
        guard history.restore(entry, format: format) else {
            footer.stringValue = "Could not convert this entry"
            return
        }
        finishClipboardAction(.paste, entry: entry)
    }

    @objc private func filterClipboard() { refresh() }

    @objc private func editClipboardContent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let entry = history.entries.first(where: { $0.id == id }),
              let texts = entry.editableTexts else { footer.stringValue = "Entry unavailable for editing"; return }
        ClipboardContentEditor(texts).show(in: panel) { [weak self] values in
            guard let self else { return }
            do { try history.editContent(entry, texts: values) }
            catch { footer.stringValue = "Could not save clipboard edit: " + error.localizedDescription }
        }
    }

    @objc private func renameEntry() {
        guard let entry = selectedClip else { return }
        let alert = NSAlert()
        alert.messageText = "Rename Clipboard Entry"
        let name = NSTextField(string: entry.customName ?? "")
        name.placeholderString = "Name"
        name.frame.size.width = Layout.size.width / 2
        alert.accessoryView = name
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = name
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            do { try self.history.rename(entry.id, to: name.stringValue) }
            catch { self.footer.stringValue = error.localizedDescription }
        }
    }

    @objc private func pinEntry() {
        guard let entry = selectedClip else { return }
        do { try history.togglePin(entry.id) } catch { footer.stringValue = error.localizedDescription }
    }

    @objc private func chooseClipboardDeletion() {
        guard browsingHistory, !history.entries.isEmpty, panel.attachedSheet == nil else { return }
        let snapshot = history.entries.map(ClipboardDeletion.Entry.init)
        let now = Date()
        let alert = NSAlert()
        alert.messageText = ClipboardDeletion.title
        alert.informativeText = "Choose entries by their copy date across all search results. Entries without a date are included only in All Entries."
        let scopes = NSPopUpButton()
        scopes.addItems(withTitles: ClipboardDeletionScope.allCases.map(\.rawValue))
        let pins = NSButton(checkboxWithTitle: "Include pinned entries", target: nil, action: nil)
        let controls = NSStackView(views: [scopes, pins])
        controls.orientation = .vertical
        controls.alignment = .leading
        controls.setFrameSize(controls.fittingSize)
        alert.accessoryView = controls
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn,
                  let name = scopes.selectedItem?.title, let scope = ClipboardDeletionScope(rawValue: name) else { return }
            let selection = ClipboardDeletion(entries: snapshot, scope: scope, includingPinned: pins.state == .on, now: now)
            selection.confirmation.beginSheetModal(for: self.panel) { response in
                guard response == .alertSecondButtonReturn else { return }
                do { try self.history.remove(selection) }
                catch { self.footer.stringValue = error.localizedDescription }
            }
        }
    }

    @objc private func deleteEntry() {
        guard let entry = selectedClip else { return }
        do { try history.remove(entry.id) } catch { footer.stringValue = error.localizedDescription }
    }

    @objc private func alternateClipboardAction() {
        performClipboardAction(history.primaryAction.alternate)
    }

    private func performClipboardAction(_ action: ClipboardHistory.PrimaryAction) {
        guard let entry = selectedClip else { return }
        guard history.restore(entry, for: action) else { footer.stringValue = "Copy failed"; return }
        finishClipboardAction(action, entry: entry)
    }

    private func finishClipboardAction(_ action: ClipboardHistory.PrimaryAction, entry: ClipboardEntry) {
        let failedToUpdate: Bool
        do { try history.recordAction(on: entry.id); failedToUpdate = false }
        catch { failedToUpdate = true }
        switch action {
        case .copy: footer.stringValue = "Copied"
        case .paste: pasteIntoTarget()
        }
        if failedToUpdate { footer.stringValue += " · Could not save history order" }
    }

    @objc private func quickLookFile() {
        if !panel.filePreview.urls.isEmpty {
            panel.filePreview.close(returnToSearch: true)
            return
        }
        guard case let .file(file) = selectedResult else { return }
        let urls = matches.compactMap { result -> URL? in if case let .file(item) = result { return item.url }; return nil }
        panel.filePreview.show(urls: urls, selected: file.url) { [weak self] selected in
            guard let self, (self.browsingFiles || self.isRoot), self.panel.isVisible, NSApp.isActive else { return }
            if let selected, let row = self.matches.firstIndex(where: { result in
                if case let .file(item) = result { return item.url == selected }
                return false
            }) { self.select(row) }
            self.panel.makeKeyAndOrderFront(nil)
            self.panel.makeFirstResponder(self.field)
        }
    }

    @objc private func revealFile() {
        guard case let .file(file) = selectedResult else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
        dismiss()
    }

    private func closeScreenshotSearch() {
        screenshotRequest = nil
        screenshotPicker?.stop()
        screenshotPicker = nil
    }

    private func openScreenshotSearch() {
        guard let parent = panel.contentView else { return }
        closeScreenshotSearch()
        let picker = ScreenshotPicker(store: screenshotStore, in: parent, canPaste: canInsert)
        screenshotPicker = picker
        picker.changed = { [weak self] capture, paste in self?.transferScreenshot(capture, paste: paste) }
        picker.copyText = { [weak self, weak picker] capture in
            guard let self else { return }
            let store = self.screenshotStore
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try store.text(capture) }
                DispatchQueue.main.async {
                    guard let picker, self.screenshotPicker === picker, picker.selected == capture else { return }
                    do {
                        let text = try result.get()
                        guard !text.isEmpty else { picker.status.stringValue = "No text recognized"; return }
                        NSPasteboard.general.clearContents()
                        picker.status.stringValue = NSPasteboard.general.setString(text, forType: .string) ? "Text copied" : "Copy failed"
                    } catch { picker.status.stringValue = error.localizedDescription }
                }
            }
        }
        picker.preview = { [weak self, weak picker] urls, selected in
            self?.panel.filePreview.show(urls: urls, selected: selected) { chosen in
                guard let picker else { return }
                if let chosen, let index = picker.visible.firstIndex(where: { $0.url == chosen }) { picker.select(index) }
                self?.panel.makeKeyAndOrderFront(nil)
                self?.panel.makeFirstResponder(picker.grid)
            }
        }
        panel.makeFirstResponder(picker.field)
    }

    private func pasteLatestScreenshot() {
        let id = UUID()
        screenshotRequest = id
        let store = screenshotStore
        footer.stringValue = "Finding latest screenshot…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try store.list().first }
            DispatchQueue.main.async {
                guard self.screenshotRequest == id, self.panel.isVisible, case .screenshotLatest = self.selectedResult else { return }
                do {
                    guard let capture = try result.get() else { self.footer.stringValue = "No screenshots found"; return }
                    self.transferScreenshot(capture, paste: true)
                } catch { self.footer.stringValue = error.localizedDescription }
            }
        }
    }

    private func transferScreenshot(_ capture: ScreenCapture, paste: Bool) {
        let id = UUID()
        screenshotRequest = id
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try ScreenshotStore.png(capture) }
            DispatchQueue.main.async {
                guard self.screenshotRequest == id, self.panel.isVisible else { return }
                let status = self.screenshotPicker?.status ?? self.footer
                do {
                    let data = try result.get()
                    let item = NSPasteboardItem()
                    guard item.setData(data, forType: .png) else { status.stringValue = "Copy failed"; return }
                    NSPasteboard.general.clearContents()
                    guard NSPasteboard.general.writeObjects([item]) else { status.stringValue = "Copy failed"; return }
                    if paste && self.canInsert { self.pasteIntoTarget() } else { status.stringValue = "Screenshot copied" }
                } catch { status.stringValue = error.localizedDescription }
            }
        }
    }

    @objc private func selectedWindowAction(_ sender: NSMenuItem) {
        guard case let .switchWindow(window) = selectedResult, let action = sender.representedObject as? SwitchableWindow.Action else { return }
        performWindowAction(action, on: window)
    }

    private func performWindowAction(_ action: SwitchableWindow.Action, on window: SwitchableWindow) {
        guard window.perform(action) else { footer.stringValue = "This window action is unavailable."; return }
        showWindows(field.stringValue)
    }

    private func showWindows(_ query: String = "") {
        let request = UUID()
        windowRequest = request
        switchableWindows = []
        loadingWindows = AXIsProcessTrusted()
        field.stringValue = query
        field.placeholderString = WindowSwitcher.placeholder
        panel.makeFirstResponder(field)
        refresh()
        guard loadingWindows else { return }
        WindowSwitcher.load(applications: NSWorkspace.shared.runningApplications) { [weak self] windows in
            guard let self, self.windowRequest == request else { return }
            self.switchableWindows = windows
            self.loadingWindows = false
            self.refresh()
        }
    }

    private func showMenuItems(_ term: String) {
        let request = UUID()
        menuRequest = request
        menuItems = []
        field.stringValue = term
        field.placeholderString = "Search menu items…"
        panel.makeFirstResponder(field)
        guard AXIsProcessTrusted() else {
            menuStatus = "Allow Accessibility access to search application menus."
            refresh()
            return
        }
        guard let app = pasteTarget, !app.isTerminated else {
            menuStatus = "Open the launcher from the application whose menu you want to search."
            refresh()
            return
        }
        menuStatus = "Reading application menu…"
        refresh()
        MenuItemSearch.load(pid: app.processIdentifier) { [weak self] entries, status in
            guard let self, self.menuRequest == request else { return }
            self.menuItems = entries
            self.menuStatus = status
            self.refresh()
        }
    }

    private func showFiles(_ term: String) {
        browsingFiles = true
        field.placeholderString = "Search files and folders…"
        field.stringValue = term
        refresh()
        panel.makeFirstResponder(field)
    }

    @objc private func showCalendarEditor() { eventEditor.show(in: panel) }
    @objc private func chooseCalendars() { CalendarForms.choose(in: panel, schedule: schedule) }
    @objc private func refreshSchedule() { schedule.reload() }
    @objc private func disableSchedule() {
        wantsCalendarEditor = false
        calendarMenu.setEnabled(false)
        schedule.disable()
    }
    @objc private func configureRootReminder() { CalendarForms.reminderOptions(in: panel, schedule: schedule) }
    @objc private func toggleRootReminder() { schedule.remindersEnabled.toggle() }
    @objc private func toggleCalendarMenu() { calendarMenu.setEnabled(!calendarMenu.enabled) }

    @objc private func joinSelectedEvent() {
        guard schedule.access == .available, case let .calendarEvent(event) = selectedResult,
              let url = ScheduleEvent.conference(event.meeting) else { return }
        if NSWorkspace.shared.open(url) { dismiss() } else { footer.stringValue = "Could not open this meeting link." }
    }

    private func openSchedule(create: Bool) {
        wantsCalendarEditor = create
        browsingSchedule = true
        field.placeholderString = "Filter events by title…"
        field.stringValue = ""
        schedule.reload()
        panel.makeFirstResponder(field)
    }

    @objc private func openSelection() {
        if let id = selectedResult.flatMap(favoriteID) { suggestions.record(id) }
        if case let .meetingReminder(selected) = selectedResult {
            guard let event = schedule.reminder(), event.id == selected.id, event.start == selected.start,
                  let url = ScheduleEvent.conference(event.meeting) else { refresh(); return }
            if NSWorkspace.shared.open(url) { dismiss() } else { footer.stringValue = "Could not open this meeting link." }
            return
        }
        if case .createCalendarEvent = selectedResult { openSchedule(create: true); return }
        if case .scheduleCommand = selectedResult { openSchedule(create: false); return }
        if case .calendarEnable = selectedResult { schedule.enable(); return }
        if case .calendarSettings = selectedResult {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"), NSWorkspace.shared.open(url) { dismiss() }
            else { footer.stringValue = "Open Privacy & Security → Calendars in System Settings." }
            return
        }
        if case let .calendarEvent(event) = selectedResult {
            guard schedule.access == .available else { schedule.reload(); return }
            if let url = event.calendarURL, NSWorkspace.shared.open(url) { dismiss() }
            else { footer.stringValue = "Could not open the event in Calendar." }
            return
        }
        if case let .systemCommand(command) = selectedResult {
            guard !runningSystemCommand else {
                footer.stringValue = "A system command is running…"
                return
            }
            if command == .setVolume {
                let (alert, input) = SystemCommand.volumePrompt()
                input.frame.size.width = Layout.size.width / 2
                alert.beginSheetModal(for: panel) { [weak self] response in
                    if response == .alertFirstButtonReturn {
                        self?.runSystemCommand(command, percentage: input.stringValue)
                    }
                }
            } else { runSystemCommand(command) }
            return
        }
        if case let .windowCommand(command) = selectedResult {
            if let error = windowManager.apply(command, to: pasteTarget) { footer.stringValue = error; footer.toolTip = error }
            else { dismiss() }
            return
        }
        if case .screenshotSearch = selectedResult { openScreenshotSearch(); return }
        if case .screenshotLatest = selectedResult { pasteLatestScreenshot(); return }
        if case .switchWindows = selectedResult { showWindows(); return }
        if case let .switchWindow(window) = selectedResult {
            if window.activate() { dismiss() } else { footer.stringValue = "This window is no longer available." }
            return
        }
        if case let .menuSearch(term) = selectedResult { showMenuItems(term); return }
        if case .menuSettings = selectedResult {
            if NSWorkspace.shared.open(MenuItemSearch.settingsURL) { dismiss() }
            else { footer.stringValue = "Open Privacy & Security → Accessibility in System Settings." }
            return
        }
        if case let .menuItem(item) = selectedResult {
            guard item.enabled else { return }
            if item.perform() { dismiss() }
            else { footer.stringValue = "This menu item is no longer available." }
            return
        }
        if case .fileCommand = selectedResult { showFiles(""); return }
        if case let .file(file) = selectedResult {
            if NSWorkspace.shared.open(file.url) { fileSearch.recordOpen(file.url); dismiss() } else { footer.stringValue = "Could not open this file" }
            return
        }
        if case let .calculation(result) = selectedResult {
            if result.copy() { dismiss() }
            else { footer.stringValue = "Could not copy answer" }
            return
        }
        if case let .queryAction(action) = selectedResult {
            if action == .files { showFiles(field.stringValue); return }
            if action.open(query: field.stringValue) { dismiss() }
            else { footer.stringValue = "Could not open " + action.title }
            return
        }
        if case let .searchSnippets(query) = selectedResult {
            showSnippets(query)
            return
        }
        if case .exportSnippets = selectedResult { exportSnippets(); return }
        if case .importSnippets = selectedResult { importSnippets(); return }
        if case .createSnippet = selectedResult { createSnippet(); return }
        if case .snippet = selectedResult {
            if copySnippetValue(), canInsert { pasteIntoTarget() }
            return
        }
        if case let .quicklinkTransfer(command) = selectedResult {
            command.selectFile(in: panel) { [weak self] file in
                if let file { self?.transferQuicklinks(command, file: file) }
            }
            return
        }
        if case .searchQuicklinks = selectedResult {
            quicklinkTags.selectItem(at: 0)
            browsingQuicklinks = true
            field.stringValue = ""
            field.placeholderString = "Search Quicklinks by name…"
            refresh()
            panel.makeFirstResponder(field)
            return
        }
        if case .createQuicklink = selectedResult { createQuicklink(); return }
        if case let .quicklink(link) = selectedResult {
            guard let template = QuicklinkTemplate(link.target) else { footer.stringValue = "Unsupported Quicklink"; return }
            let fields = template.fields.map(Quicklink.input)
            if !fields.isEmpty, !Quicklink.prompt(link.name, fields: fields, action: "Open") { return }
            guard let url = template.destination(fields.map(\.stringValue), clipboard: { NSPasteboard.general.string(forType: .string) }) else { footer.stringValue = "Enter all Quicklink arguments"; return }
            let opener = link.opener
            if link.openWith != nil, opener == nil { footer.stringValue = "Quicklink application is unavailable"; return }
            if let application = opener {
                NSWorkspace.shared.open([url], withApplicationAt: application, configuration: .init()) { _, error in
                    DispatchQueue.main.async {
                        if let error { self.footer.stringValue = error.localizedDescription } else { self.dismiss() }
                    }
                }
            } else if NSWorkspace.shared.open(url) { dismiss() }
            else { footer.stringValue = "Could not open quicklink" }
            return
        }
        if case .emojiCommand = selectedResult {
            browsingEmoji = true
            field.stringValue = ""
            field.placeholderString = "Search emoji or symbols…"
            refresh()
            return
        }
        if case .emoji = selectedResult {
            if emojiAction == .paste { insertSelectedEmoji() } else { copyEmoji() }
            return
        }
        if case .settingsCommand = selectedResult { showSettings(); return }
        if case .quickAICommand = selectedResult { panel.orderOut(nil); quickAI.open(""); return }
        if case .editFocusCommand = selectedResult { panel.orderOut(nil); focus.edit(); return }
        if case .focusCommand = selectedResult { panel.orderOut(nil); focus.show(); return }
        if case .createDailyNote = selectedResult { panel.orderOut(nil); note.daily(); return }
        if case .createNote = selectedResult { panel.orderOut(nil); note.create(); return }
        if case .searchNotes = selectedResult { searchNotes(); return }
        if case let .noteDocument(document) = selectedResult {
            do {
                guard try note.open(document.url) else { return }
                panel.orderOut(nil)
                clearNoteSearch()
            } catch { footer.stringValue = error.localizedDescription }
            return
        }
        if case .notesCommand = selectedResult { panel.orderOut(nil); note.show(); return }
        if case let .sequence(command) = selectedResult {
            switch command {
            case .paste: pasteSequentially()
            case .reset: resetSequence()
            }
            return
        }
        if case .clipboardCommand = selectedResult {
            clipboardTypes.selectItem(at: 0)
            browsingHistory = true
            field.stringValue = ""
            field.placeholderString = "Search clipboard history…"
            refresh()
            return
        }
        if browsingHistory {
            guard selectedClip != nil else { if !history.active { toggleCapture() }; return }
            performClipboardAction(history.primaryAction)
            return
        }
        guard let app = application(at: table.selectedRow) else { return }
        if NSWorkspace.shared.open(URL(fileURLWithPath: app.path)) { dismiss() }
        else { footer.stringValue = "Could not open " + app.name }
    }

    @objc private func toggleSelectedNotePin() {
        guard case let .noteDocument(document) = selectedResult else { return }
        do {
            try note.library.setPinned(document.pinnedAt == nil, for: document.url)
            loadNoteDocuments(selecting: document.url)
        } catch { footer.stringValue = error.localizedDescription }
    }

    private func clearNoteSearch() {
        guard noteSearchID != nil else { return }
        noteSearchID = nil
        noteDocuments = []
        matches = []
        table.reloadData()
    }

    private func searchNotes() {
        guard note.save() else { return }
        note.hide()
        show()
        field.placeholderString = "Search notes by title or content…"
        loadNoteDocuments()
    }

    private func loadNoteDocuments(selecting url: URL? = nil) {
        let request = UUID()
        noteSearchID = request
        noteSearchStatus = "Loading notes…"
        refresh()
        let library = note.library
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try library.documents() }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.noteSearchID == request else { return }
                do {
                    self.noteDocuments = try result.get()
                    self.noteSearchStatus = nil
                } catch { self.noteSearchStatus = error.localizedDescription }
                self.refresh()
                if let url, let index = self.matches.firstIndex(where: {
                    if case let .noteDocument(document) = $0 { return document.url == url }
                    return false
                }) { self.select(index) }
            }
        }
    }

    private func showSnippets(_ query: String) {
        browsingSnippets = true
        field.stringValue = query
        field.placeholderString = "Search snippets by name, keyword or text…"
        refresh()
        panel.makeFirstResponder(field)
    }

    @objc private func exportSnippets() {
        let snapshot: [Snippet]
        do { snapshot = try snippetLibrary.exportSnapshot() }
        catch { footer.stringValue = error.localizedDescription; return }
        let picker = NSSavePanel()
        picker.title = Snippet.exportTitle
        picker.allowedContentTypes = [.json]
        picker.nameFieldStringValue = Snippet.exportFileName
        picker.beginSheetModal(for: panel) { [weak self] response in
            guard response == .OK, let url = picker.url else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try SnippetLibrary.export(snapshot, to: url) }
                DispatchQueue.main.async {
                    switch result {
                    case .success: self?.footer.stringValue = "Exported \(snapshot.count) snippets"
                    case .failure(let error): self?.footer.stringValue = error.localizedDescription
                    }
                }
            }
        }
    }

    @objc private func importSnippets() {
        let picker = NSOpenPanel()
        picker.title = Snippet.importTitle
        picker.allowedContentTypes = [.json]
        picker.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .OK, let file = picker.url else { return }
            self.previewSnippets(file)
        }
    }

    private func previewSnippets(_ file: URL) {
        let snapshot = snippetLibrary.items
        let existing = snapshot.map(\.transfer)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try previewSnippetFile(path: file.path, existing: existing) }
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = Snippet.importTitle
                switch result {
                case .failure(let error):
                    switch error as? SnippetImportError {
                    case .Read: alert.informativeText = "Could not read the selected file."
                    case .Size: alert.informativeText = "Choose a JSON file of up to 16 MiB."
                    default: alert.informativeText = "Choose a JSON list with a valid name, text and optional keyword for each snippet."
                    }
                    alert.beginSheetModal(for: self.panel)
                case .success(let plan):
                    let summary = "Ready to import: \(plan.additions.count). Duplicates skipped: \(plan.duplicates). Keywords omitted because they are already in use: \(plan.occupiedKeywords)."
                    alert.informativeText = summary
                    if !plan.additions.isEmpty { alert.addButton(withTitle: "Import") }
                    alert.addButton(withTitle: plan.additions.isEmpty ? "Done" : "Cancel")
                    alert.beginSheetModal(for: self.panel) { response in
                        guard !plan.additions.isEmpty, response == .alertFirstButtonReturn else { return }
                        do {
                            try self.snippetLibrary.applyImport(plan, to: snapshot)
                            self.showSnippets("")
                            self.footer.stringValue = "Imported \(plan.additions.count) · Skipped \(plan.duplicates) · Keywords omitted \(plan.occupiedKeywords)"
                        } catch { self.footer.stringValue = error.localizedDescription }
                    }
                }
            }
        }
    }

    @objc private func shareClipboardEntry(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let entry = history.entries.first(where: { $0.id == id }),
              let items = ClipboardShare.items(for: entry) else {
            footer.stringValue = "Entry unavailable for sharing"
            return
        }
        let picker = NSSharingServicePicker(items: items)
        picker.show(relativeTo: actions.bounds, of: actions, preferredEdge: .minY)
    }

    @objc private func saveClipAsSnippet() {
        guard let entry = selectedClip else { return }
        guard let text = entry.snippetText() else {
            footer.stringValue = "This entry has no readable snippet text."
            return
        }
        showSnippetEditor(nil, initialText: text)
    }

    @objc private func createSnippet() { showSnippetEditor(nil) }

    @objc private func toggleSnippetPin() {
        guard let item = selectedSnippet else { return }
        do {
            try snippetLibrary.togglePin(item.id)
            refresh()
            if let index = matches.firstIndex(where: { favoriteID($0) == .snippet(item.id) }) { select(index) }
        } catch { footer.stringValue = error.localizedDescription }
    }

    @objc private func editSnippet() {
        if case let .snippet(item) = selectedResult { showSnippetEditor(item) }
    }

    private func showSnippetEditor(_ item: Snippet?, initialText: String = "") {
        guard let container = panel.contentView else { return }
        snippetEditor = SnippetEditor(existing: item, initialText: initialText, library: snippetLibrary, in: container) { [weak self] saved in
            guard let self else { return }
            self.snippetEditor?.removeFromSuperview()
            self.snippetEditor = nil
            if let saved {
                self.browsingHistory = false
                self.showSnippets(saved.name)
            } else { self.panel.makeFirstResponder(self.field) }
        }
    }

    @objc private func deleteSnippet() {
        guard case let .snippet(item) = selectedResult else { return }
        let confirm = NSAlert()
        confirm.messageText = "Delete “" + item.name + "”?"
        confirm.addButton(withTitle: "Cancel")
        confirm.addButton(withTitle: "Delete")
        guard confirm.runModal() == .alertSecondButtonReturn else { return }
        do { try snippetLibrary.remove(item.id); refresh() } catch { footer.stringValue = error.localizedDescription }
    }

    @objc private func copySnippet() { _ = copySnippetValue() }

    private func copySnippetValue() -> Bool {
        guard case let .snippet(item) = selectedResult else { return false }
        let copied = item.copy(to: .general, references: snippetLibrary.items, history: history.snippetHistory)
        footer.stringValue = copied ? "Snippet copied" : "Copy failed"
        return copied
    }

    @objc private func toggleSnippetExpansion() {
        if snippetExpansion.active { snippetExpansion.stop() }
        else if !snippetExpansion.start() {
            UserDefaults.standard.set(false, forKey: SnippetLibrary.expansionKey)
            guard !AXIsProcessTrusted() else {
                footer.stringValue = "Could not start keyword expansion. Try enabling it again."
                return
            }
            let alert = NSAlert()
            alert.messageText = "Allow keyword expansion"
            alert.informativeText = "In System Settings, turn on Raycast Rust under Privacy & Security → Accessibility. Then choose Enable Keyword Expansion again."
            alert.addButton(withTitle: "Open Accessibility Settings")
            alert.addButton(withTitle: "Cancel")
            footer.stringValue = "Keyword expansion is off"
            alert.beginSheetModal(for: panel) { [weak self] response in
                guard let self, response == .alertFirstButtonReturn else { return }
                if !NSWorkspace.shared.open(SnippetExpansion.accessibilitySettings) {
                    self.footer.stringValue = "Open System Settings → Privacy & Security → Accessibility."
                }
            }
            return
        }
        UserDefaults.standard.set(snippetExpansion.active, forKey: SnippetLibrary.expansionKey)
        footer.stringValue = snippetExpansion.active ? "Keyword expansion enabled" : "Keyword expansion disabled"
    }

    private var canInsert: Bool { pasteTarget?.isTerminated == false && AXIsProcessTrusted() }

    @objc private func filterEmoji() { refresh() }

    @objc private func pinEmoji() {
        guard case let .emoji(emoji) = selectedResult else { return }
        emojiGrid.toggle(emoji)
        refresh()
        if let index = matches.firstIndex(where: { if case let .emoji(item) = $0 { return item.glyph == emoji.glyph }; return false }) {
            emojiGrid.select(index)
        }
    }

    @objc private func editEmojiKeywords() {
        guard case let .emoji(emoji) = selectedResult else { return }
        let alert = NSAlert()
        alert.messageText = "Assign Custom Keywords"
        alert.informativeText = emoji.glyph + "  " + emoji.name
        let keywords = NSTextField(string: emojiGrid.customKeywords(emoji))
        keywords.placeholderString = "Custom keywords"
        keywords.frame.size.width = Layout.size.width / 2
        alert.accessoryView = keywords
        alert.window.initialFirstResponder = keywords
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] result in
            guard let self, result == .alertFirstButtonReturn else { return }
            self.emojiGrid.setKeywords(keywords.stringValue, for: emoji)
            self.refresh()
        }
    }

    @objc private func resetSequence() {
        sequence.reset()
        dismiss()
        showSequenceHUD("Paste sequence reset")
    }

    private func showSequenceHUD(_ message: String) {
        sequenceHUD?.orderOut(nil)
        let label = NSTextField(labelWithString: message)
        label.sizeToFit()
        let inset = Self.sequenceHUDInset
        let frame = NSRect(origin: .zero, size: NSSize(width: label.frame.width + inset * 2, height: label.frame.height + inset))
        let hud = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hud.isOpaque = false
        hud.backgroundColor = .clear
        hud.hasShadow = true
        hud.ignoresMouseEvents = true
        hud.level = .floating
        let background = NSVisualEffectView(frame: frame)
        background.wantsLayer = true
        background.layer?.cornerRadius = inset / 2
        background.layer?.masksToBounds = true
        background.material = .hudWindow
        background.state = .active
        label.setFrameOrigin(NSPoint(x: inset, y: inset / 2))
        background.addSubview(label)
        hud.contentView = background
        hud.center()
        hud.orderFrontRegardless()
        sequenceHUD = hud
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.sequenceHUDDuration) { [weak self] in
            hud.orderOut(nil)
            if self?.sequenceHUD === hud { self?.sequenceHUD = nil }
        }
    }

    @objc private func pasteSequentially() {
        guard canInsert, let target = pasteTarget else {
            footer.stringValue = "Allow Accessibility and open the launcher from the destination app."
            return
        }
        if history.active { history.capture() }
        guard !history.entries.isEmpty else { footer.stringValue = "Clipboard history is empty"; return }
        dismiss()
        target.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pasteActivationDelay) {
            guard NSWorkspace.shared.frontmostApplication == target, AXIsProcessTrusted(),
                  let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return }
            if !self.sequence.paste(from: self.history, send: {
                for event in [down, up] {
                    event.flags = .maskCommand
                    event.postToPid(target.processIdentifier)
                }
            }) { self.showSequenceHUD("End of paste sequence") }
        }
    }

    @objc private func copyEmojiUnicode() {
        guard case let .emoji(emoji) = selectedResult else { return }
        copyEmojiText(emojiGrid.glyph(emoji).unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " "))
    }

    @objc private func copyTone() { chooseTone(insert: false) }
    @objc private func insertTone() { chooseTone(insert: true) }

    private func chooseTone(insert: Bool) {
        guard case let .emoji(emoji) = selectedResult else { return }
        let variants = emojiTones(glyph: emoji.glyph)
        guard !variants.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = insert ? "Paste with Skin Tone" : "Copy with Skin Tone"
        let tones = NSPopUpButton()
        let labels = ["Default", "Light", "Medium Light", "Medium", "Medium Dark", "Dark"]
        for (glyph, name) in zip(variants, labels) { tones.addItem(withTitle: glyph + "  " + name) }
        if let index = variants.firstIndex(of: emojiGrid.glyph(emoji)) { tones.selectItem(at: index) }
        let remember = NSButton(checkboxWithTitle: "Use as default skin tone", target: nil, action: nil)
        let stack = NSStackView(views: [tones, remember])
        stack.orientation = .vertical
        stack.frame.size = stack.fittingSize
        alert.accessoryView = stack
        alert.addButton(withTitle: insert ? "Paste" : "Copy")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] result in
            let index = tones.indexOfSelectedItem
            guard let self, result == .alertFirstButtonReturn, variants.indices.contains(index) else { return }
            if remember.state == .on { self.emojiGrid.setDefaultTone(index) }
            if insert { self.pasteIntoTarget(text: variants[index]) } else { self.copyEmojiText(variants[index]) }
        }
    }

    private func copyEmojiText(_ text: String) {
        NSPasteboard.general.clearContents()
        let copied = NSPasteboard.general.setString(text, forType: .string)
        footer.stringValue = copied ? "Emoji copied" : "Copy failed"
    }

    private var emojiAction: EmojiPrimaryAction { EmojiPrimaryAction.read().available(canInsert: canInsert) }

    @objc private func insertSelectedEmoji() {
        guard case let .emoji(emoji) = selectedResult else { return }
        pasteIntoTarget(text: emojiGrid.glyph(emoji))
    }

    @objc private func copyEmoji() {
        guard case let .emoji(emoji) = selectedResult else { return }
        copyEmojiText(emojiGrid.glyph(emoji))
    }

    @objc private func keepEmojiOpen() {
        guard case let .emoji(item) = selectedResult else { return }
        pasteIntoTarget(text: emojiGrid.glyph(item), keepOpen: true)
    }

    private func pasteIntoTarget(text: String? = nil, keepOpen: Bool = false) {
        guard let target = pasteTarget, !target.isTerminated, AXIsProcessTrusted() else {
            footer.stringValue = text == nil ? "Copied. Press ⌘V in the destination app." : "Choose Actions → Copy to Clipboard, or allow Accessibility to insert."
            return
        }
        if keepOpen { panel.orderOut(nil) } else { dismiss() }
        target.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) {
            guard NSWorkspace.shared.frontmostApplication == target else { return }
            for down in [true, false] {
                let key = text == nil ? kVK_ANSI_V : kVK_ANSI_A
                let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: down)
                if let text {
                    let units = Array(text.utf16)
                    event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                } else {
                    event?.flags = .maskCommand
                }
                event?.postToPid(target.processIdentifier)
            }
            if keepOpen {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) {
                    guard NSWorkspace.shared.frontmostApplication == target else { return }
                    NSApp.activate(ignoringOtherApps: true)
                    self.panel.makeKeyAndOrderFront(nil)
                    self.panel.makeFirstResponder(self.field)
                }
            }
        }
    }

    private func transferQuicklinks(_ command: QuicklinkTransfer, file: URL) {
        do {
            switch command {
            case .exportLinks:
                let snapshot = try savedLinks
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result { try QuicklinkTransfer.export(snapshot, to: file) }
                    DispatchQueue.main.async {
                        do { try result.get(); self.footer.stringValue = "Exported " + String(snapshot.count) + " Quicklinks" }
                        catch { self.footer.stringValue = error.localizedDescription }
                    }
                }
            case .importLinks:
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result { try QuicklinkTransfer.decode(Data(contentsOf: file)) }
                    DispatchQueue.main.async {
                        do {
                            let merge = try QuicklinkTransfer.merge(result.get(), existing: self.savedLinks, builtIns: self.builtInLinks)
                            if merge.added > 0 {
                                UserDefaults.standard.set(try PropertyListEncoder().encode(merge.links), forKey: Quicklink.defaultsKey)
                                self.refresh()
                            }
                            self.footer.stringValue = merge.summary
                            self.footer.toolTip = merge.summary
                        } catch { self.footer.stringValue = error.localizedDescription }
                    }
                }
            }
        } catch { footer.stringValue = error.localizedDescription }
    }

    @objc private func copyQuicklink(_ sender: NSMenuItem) {
        guard case let .quicklink(link) = selectedResult else { return }
        let value = sender.title == Quicklink.copyNameTitle ? link.name : link.target
        NSPasteboard.general.clearContents()
        footer.stringValue = NSPasteboard.general.setString(value, forType: .string) ? "Copied" : "Copy failed"
    }

    @objc private func filterQuicklinks() { refresh() }

    private func updateQuicklinkTags(_ tags: [String]) {
        let current = quicklinkTags.itemArray.compactMap { $0.representedObject as? String }
        guard current != tags else { return }
        let selected = quicklinkTags.selectedItem?.representedObject as? String
        quicklinkTags.removeAllItems()
        quicklinkTags.addItem(withTitle: Quicklink.allTags)
        for tag in tags {
            let item = NSMenuItem(title: tag, action: nil, keyEquivalent: "")
            item.representedObject = tag
            quicklinkTags.menu?.addItem(item)
            if selected?.caseInsensitiveCompare(tag) == .orderedSame { quicklinkTags.select(item) }
        }
    }

    @objc private func createQuicklink() { changeQuicklink(.create) }

    @objc private func editQuicklink() {
        if case let .quicklink(link) = selectedResult { changeQuicklink(.edit(link)) }
    }

    @objc private func duplicateQuicklink() {
        if case let .quicklink(link) = selectedResult { changeQuicklink(.duplicate(link)) }
    }

    private func changeQuicklink(_ change: QuicklinkChange) {
        let name = Quicklink.input("Name")
        let target = Quicklink.input("Website URL, search template with {query}, or absolute folder path")
        let opener = Quicklink.input("Optional application name, e.g. Visual Studio Code")
        let tags = NSTokenField()
        tags.placeholderString = Quicklink.tagHint
        tags.setAccessibilityLabel(Quicklink.tagHint)
        tags.objectValue = change.source?.tags ?? []
        name.stringValue = change.suggestedName
        target.stringValue = change.source?.target ?? ""
        opener.stringValue = change.source?.openerText ?? ""
        guard Quicklink.prompt(change.title, fields: [name, target, opener, tags], action: "Save") else { return }
        do {
            var links = try savedLinks
            try change.apply(name: name.stringValue, target: target.stringValue, opener: opener.stringValue, tags: tags.objectValue as? [String] ?? [], to: &links)
            UserDefaults.standard.set(try PropertyListEncoder().encode(links), forKey: Quicklink.defaultsKey)
            quicklinkTags.selectItem(at: 0)
            field.stringValue = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            refresh()
        } catch { footer.stringValue = error.localizedDescription }
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if row == 0, case .queryHeading = matches.first { return isRoot ? Layout.rootHeadingHeight : Layout.searchHeight - Layout.inset }
        if matches.indices.contains(row), case .calculation = matches[row] { return CalculatorAnswer.rowHeight }
        return Layout.row
    }

    func numberOfRows(in tableView: NSTableView) -> Int { matches.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        isRoot ? LauncherSelectionRow(horizontalInset: Layout.inset / 2) : nil
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard matches.indices.contains(row) else { return nil }
        let title: String
        let type: String
        let icon: NSImage?
        var running = false
        switch matches[row] {
        case let .systemCommand(command):
            title = command.rawValue
            type = "Command"
            icon = NSImage(systemSymbolName: command.symbol, accessibilityDescription: nil)
        case let .windowCommand(command):
            title = command.rawValue
            type = WindowCommand.category
            icon = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        case .scheduleCommand, .createCalendarEvent, .calendarEnable, .calendarSettings:
            switch matches[row] {
            case .createCalendarEvent: title = Schedule.createTitle
            case .calendarEnable: title = Schedule.enableTitle
            case .calendarSettings: title = Schedule.settingsTitle
            default: title = Schedule.title
            }
            type = "Calendar"
            icon = NSImage(systemSymbolName: "calendar", accessibilityDescription: nil)
        case let .meetingReminder(event):
            title = event.title
            type = DateFormatter.localizedString(from: event.start, dateStyle: .none, timeStyle: .short)
            icon = NSImage(systemSymbolName: "video", accessibilityDescription: Schedule.joinTitle)
        case let .calendarEvent(event):
            title = event.title
            type = event.time
            icon = NSImage(systemSymbolName: event.meeting == nil ? "calendar" : "video", accessibilityDescription: nil)
        case .screenshotSearch, .screenshotLatest:
            if case .screenshotSearch = matches[row] { title = ScreenshotStore.searchTitle } else { title = ScreenshotStore.latestTitle }
            type = "Command"
            icon = NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: nil)
        case .fileCommand:
            title = QueryAction.files.rawValue
            type = "Command"
            icon = QueryAction.files.icon
        case let .file(file):
            title = file.url.lastPathComponent
            type = file.metadata
            icon = NSWorkspace.shared.icon(forFile: file.url.path)
        case let .calculation(result): return result.card
        case let .queryHeading(text):
            let label = NSTextField(labelWithString: text)
            label.font = section.font
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            let container = NSView()
            container.addSubview(label)
            label.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: isRoot ? Layout.inset : Layout.inset / 2),
                label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
                label.centerYAnchor.constraint(equalTo: container.centerYAnchor)
            ])
            return container
        case .switchWindows:
            title = WindowSwitcher.title
            type = "Command"
            icon = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: nil)
        case let .switchWindow(window):
            title = window.title
            type = window.application
            icon = window.owner.icon
        case .menuSearch:
            title = MenuItemSearch.title
            type = "Command"
            icon = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: nil)
        case .menuSettings:
            title = MenuItemSearch.settingsTitle
            type = ""
            icon = NSImage(systemSymbolName: "accessibility", accessibilityDescription: nil)
        case let .menuItem(item):
            title = item.title
            type = item.enabled ? item.path : item.path + " · Disabled"
            icon = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: nil)
        case let .queryAction(action):
            title = action.title
            type = action == .google ? "Quicklink" : "Command"
            icon = action.icon
        case .application:
            guard let app = application(at: row) else { return nil }
            title = app.name
            type = "Application"
            icon = NSWorkspace.shared.icon(forFile: app.path)
            running = runningAppPaths.contains(app.path)
        case let .quicklinkTransfer(command):
            title = command.rawValue
            type = "Command"
            icon = NSImage(systemSymbolName: command == .importLinks ? "square.and.arrow.down" : "square.and.arrow.up", accessibilityDescription: nil)
        case .searchQuicklinks:
            title = Quicklink.searchTitle
            type = "Command"
            icon = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
        case .createQuicklink:
            title = Quicklink.createTitle
            type = "Command"
            icon = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        case let .quicklink(link):
            title = link.name
            type = "Quicklink"
            icon = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
        case let .emoji(item):
            title = item.glyph + "  " + item.name
            type = "Emoji"
            icon = nil
        case .exportSnippets, .importSnippets:
            if case .exportSnippets = matches[row] { title = Snippet.exportTitle } else { title = Snippet.importTitle }
            icon = NSImage(systemSymbolName: "list.bullet.rectangle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.white, .systemRed]))
            type = "Command"
        case .createSnippet, .searchSnippets:
            if case .createSnippet = matches[row] { title = Snippet.createTitle } else { title = Snippet.searchTitle }
            icon = NSImage(systemSymbolName: "list.bullet.rectangle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.white, .systemRed]))
            type = "Command"
        case let .snippet(item):
            title = item.name
            icon = NSImage(systemSymbolName: item.isPinned ? Snippet.pinSymbol : "text.quote", accessibilityDescription: item.isPinned ? "Pinned" : nil)
            type = item.keyword.isEmpty ? "Snippet" : item.keyword
        case .emojiCommand:
            title = Self.emojiTitle
            type = "Command"
            icon = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: nil)
        case .quickAICommand:
            title = QuickAI.title
            type = "Command"
            icon = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        case .settingsCommand:
            title = LauncherSettings.title
            icon = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
            type = "Command"
        case .editFocusCommand, .focusCommand:
            if case .editFocusCommand = matches[row] { title = FocusStore.editTitle }
            else { title = focusStore.current == nil ? FocusStore.startTitle : FocusStore.activeTitle }
            icon = NSImage(systemSymbolName: "scope", accessibilityDescription: nil)
            type = "Command"
        case let .noteDocument(document):
            title = document.title
            type = document.pinnedAt == nil ? "Note" : "Pinned Note"
            icon = NSImage(systemSymbolName: document.pinnedAt == nil ? "doc.text" : "pin.fill", accessibilityDescription: nil)
        case .createDailyNote:
            title = FloatingNote.dailyTitle
            type = "Command"
            icon = NSImage(systemSymbolName: "calendar", accessibilityDescription: nil)
        case .createNote, .searchNotes:
            if case .createNote = matches[row] { title = FloatingNote.createTitle } else { title = FloatingNote.searchTitle }
            type = "Command"
            icon = NSImage(systemSymbolName: "note.text", accessibilityDescription: nil)
        case .notesCommand:
            title = FloatingNote.title
            type = "Command"
            icon = NSImage(systemSymbolName: "note.text", accessibilityDescription: nil)
        case let .sequence(command):
            title = command.rawValue
            type = "Command"
            icon = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: nil)
        case .clipboardCommand:
            title = Self.clipboardTitle
            type = "Command"
            icon = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)
        case let .clip(entry):
            title = entry.displayName
            type = ""
            if let image = entry.items.first?[NSPasteboard.PasteboardType.png.rawValue] ?? entry.items.first?[NSPasteboard.PasteboardType.tiff.rawValue] {
                icon = NSImage(data: image)
            } else if entry.kind == .color, let color = NSColor(hexEncoded: entry.label) {
                icon = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(paletteColors: [color]))
            } else {
                icon = NSImage(systemSymbolName: entry.kind == .link ? "link" : "doc.on.clipboard", accessibilityDescription: nil)
            }
        }
        let cell: NSTableCellView
        let identifier = isRoot ? Layout.rootCellID : Layout.cellID
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = isRoot ? RootResultCell() : NSTableCellView()
            cell.identifier = identifier
            let edge = isRoot ? Layout.inset : Layout.inset / 2
            let image = NSImageView()
            let iconSize = isRoot ? Layout.rootIcon : Layout.icon
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let kind = NSTextField(labelWithString: type)
            kind.identifier = Layout.cellID
            kind.textColor = .secondaryLabelColor
            for view in [image, label, kind] {
                cell.addSubview(view)
                view.translatesAutoresizingMaskIntoConstraints = false
            }
            cell.imageView = image
            cell.textField = label
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: edge),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: iconSize.width),
                image.heightAnchor.constraint(equalToConstant: iconSize.height),
                label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: isRoot ? Layout.rootIconGap : Layout.inset / 2),
                label.trailingAnchor.constraint(lessThanOrEqualTo: kind.leadingAnchor, constant: -Layout.inset / 4),
                kind.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -edge),
                kind.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        let source: String?
        switch matches[row] {
        case .switchWindows: source = WindowSwitcher.category
        case .menuSearch: source = MenuItemSearch.category
        case let .queryAction(action): source = action.source
        case .createSnippet, .searchSnippets, .exportSnippets, .importSnippets: source = "Snippets"
        case .searchQuicklinks, .quicklinkTransfer: source = QuicklinkTransfer.category
        case .systemCommand: source = SystemCommand.category
        default: source = nil
        }
        if let source {
            let display = NSMutableAttributedString(string: title + "   ")
            display.append(NSAttributedString(string: source, attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
            cell.textField?.attributedStringValue = display
        } else {
            cell.textField?.stringValue = title
        }
        if !aliases.values.isEmpty, let alias = favoriteID(matches[row]).flatMap({ aliases.values[$0] }), let label = cell.textField {
            let display = NSMutableAttributedString(attributedString: label.attributedStringValue)
            display.append(NSAttributedString(string: "  "))
            display.append(NSAttributedString(string: alias.replacingOccurrences(of: " ", with: "␣"),
                attributes: [.backgroundColor: NSColor.quaternaryLabelColor, .foregroundColor: NSColor.labelColor]))
            label.attributedStringValue = display
        }
        cell.setAccessibilityLabel(title)
        var detail = type
        if !commandKeys.bindings.isEmpty, let id = favoriteID(matches[row]), let assigned = commandKeys.binding(id) {
            detail = assigned.shortcut.title + "   " + type
        }
        (cell.subviews.first { $0.identifier == Layout.cellID } as? NSTextField)?.stringValue = detail
        if let root = cell as? RootResultCell { root.isRunning = running }
        cell.imageView?.image = icon
        return cell
    }
}

private let launcher = Launcher()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate = launcher
app.run()
