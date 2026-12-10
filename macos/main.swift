import AppKit
import Carbon

private enum Layout {
    static let size = NSSize(width: 750, height: 474)
    static let inset: CGFloat = 16
    static let row: CGFloat = 40
    static let searchHeight: CGFloat = 56
    static let footerHeight: CGFloat = 40
    static let icon = NSSize(width: 20, height: 20)
    static let cellID = NSUserInterfaceItemIdentifier("application")
}

private class LauncherPanel: NSPanel {
    var handleKey: ((Int) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handleKey?(Int(event.keyCode)) == true { return }
        super.sendEvent(event)
    }
}

private final class Launcher: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let catalog = Catalog()
    private var matches: [UInt64] = []
    private let panel = LauncherPanel(contentRect: NSRect(origin: .zero, size: Layout.size),
        styleMask: [.titled, .fullSizeContentView, .closable], backing: .buffered, defer: false)
    private let field = NSTextField()
    private let table = NSTableView()
    private let footer = NSTextField(labelWithString: "")
    private let section = NSTextField(labelWithString: "Results")
    private let actions = NSButton(title: "Actions  ⌘ K", target: nil, action: nil)
    private let openButton = NSButton(title: "Open Application  ↵", target: nil, action: nil)
    private var shortcutHint: String?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var rows: [UInt64: Application] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let appItem = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Raycast Rust", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = menu
        panel.title = "Raycast Rust"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        for button in [NSWindow.ButtonType.closeButton, .zoomButton, .miniaturizeButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.handleKey = { [weak self] in self?.handleKey($0) ?? false }
        configureContent()
        panel.center()
        registerShortcut()
        show()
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
        let scroll = NSScrollView()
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
        let controls = NSStackView(views: [openButton, actions])
        controls.spacing = Layout.inset
        footer.font = .preferredFont(forTextStyle: .caption1)
        footer.textColor = .secondaryLabelColor
        for view in [field, scroll, footer, topRule, bottomRule, section, controls] {
            content.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Layout.inset),
            field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Layout.inset),
            field.centerYAnchor.constraint(equalTo: content.topAnchor, constant: Layout.searchHeight / 2),
            topRule.topAnchor.constraint(equalTo: content.topAnchor, constant: Layout.searchHeight),
            topRule.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            topRule.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            section.topAnchor.constraint(equalTo: topRule.bottomAnchor, constant: Layout.inset / 2),
            section.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            scroll.topAnchor.constraint(equalTo: section.bottomAnchor, constant: Layout.inset / 2),
            bottomRule.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            bottomRule.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bottomRule.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            controls.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            controls.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Layout.footerHeight),
            footer.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            footer.trailingAnchor.constraint(lessThanOrEqualTo: controls.leadingAnchor),
            footer.centerYAnchor.constraint(equalTo: content.bottomAnchor, constant: -Layout.footerHeight / 2)
        ])
    }

    private func registerShortcut() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        let installed = InstallEventHandler(target, { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            Unmanaged<Launcher>.fromOpaque(context).takeUnretainedValue().toggle()
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let launcherHotKeyID = EventHotKeyID(signature: OSType(kEventClassApplication), id: 1)
        if installed != noErr || RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey),
            launcherHotKeyID, target, 0, &hotKey) != noErr {
            shortcutHint = "Shortcut unavailable. Reopen Raycast Rust from Finder."
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    private func toggle() {
        if panel.isKeyWindow { dismiss() } else { show() }
    }

    private func show() {
        field.stringValue = ""
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    private func dismiss() {
        panel.orderOut(nil)
        NSApp.hide(nil)
    }

    func controlTextDidChange(_ notification: Notification) { refresh() }

    private func refresh() {
        matches = catalog.search(query: field.stringValue)
        table.reloadData()
        if !matches.isEmpty { select(0) }
        section.stringValue = field.stringValue.isEmpty ? "Applications" : "Results"
        footer.stringValue = matches.isEmpty ? "No matching applications" : shortcutHint ?? "Raycast Rust"
        actions.isEnabled = !matches.isEmpty
        openButton.isEnabled = !matches.isEmpty
    }

    private func select(_ row: Int) {
        guard matches.indices.contains(row) else { return }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func handleKey(_ key: Int) -> Bool {
        if key == kVK_ANSI_K, NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            if actions.isEnabled { showActions() }
            return true
        }
        switch key {
        case kVK_Escape: dismiss()
        case kVK_Return, kVK_ANSI_KeypadEnter: openSelection()
        case kVK_UpArrow: select(table.selectedRow - 1)
        case kVK_DownArrow: select(table.selectedRow + 1)
        default: return false
        }
        return true
    }

    private func application(at row: Int) -> Application? {
        guard matches.indices.contains(row) else { return nil }
        let index = matches[row]
        if let app = rows[index] { return app }
        let app = catalog.application(index: index)
        rows[index] = app
        return app
    }

    @objc private func showActions() {
        guard application(at: table.selectedRow) != nil else { return }
        let menu = NSMenu()
        for (title, action) in [("Open Application", #selector(openSelection)), ("Show in Finder", #selector(revealSelection))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: actions.bounds.maxY), in: actions)
    }

    @objc private func revealSelection() {
        guard let app = application(at: table.selectedRow) else { return }
        dismiss()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
    }

    @objc private func openSelection() {
        guard let app = application(at: table.selectedRow) else { return }
        if NSWorkspace.shared.open(URL(fileURLWithPath: app.path)) { dismiss() }
        else { footer.stringValue = "Could not open " + app.name }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { matches.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let app = application(at: row) else { return nil }
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: Layout.cellID, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = Layout.cellID
            let image = NSImageView()
            let label = NSTextField(labelWithString: "")
            let kind = NSTextField(labelWithString: "Application")
            kind.textColor = .secondaryLabelColor
            for view in [image, label, kind] {
                cell.addSubview(view)
                view.translatesAutoresizingMaskIntoConstraints = false
            }
            cell.imageView = image
            cell.textField = label
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Layout.inset / 2),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: Layout.icon.width),
                image.heightAnchor.constraint(equalToConstant: Layout.icon.height),
                label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: Layout.inset / 2),
                label.trailingAnchor.constraint(lessThanOrEqualTo: kind.leadingAnchor),
                kind.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -Layout.inset / 2),
                kind.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        cell.textField?.stringValue = app.name
        cell.imageView?.image = NSWorkspace.shared.icon(forFile: app.path)
        return cell
    }
}

private let launcher = Launcher()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate = launcher
app.run()
