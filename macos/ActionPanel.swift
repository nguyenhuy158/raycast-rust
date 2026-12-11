import AppKit
import Carbon

final class LauncherSelectionRow: NSTableRowView {
    private let horizontalInset: CGFloat

    init(horizontalInset: CGFloat = 1) {
        self.horizontalInset = horizontalInset
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    private static let radius: CGFloat = 6
    private static let selectionOpacity: CGFloat = 0.12
    private static let highContrastOpacity: CGFloat = 0.25

    override func drawSelection(in dirtyRect: NSRect) {
        let opacity = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? Self.highContrastOpacity : Self.selectionOpacity
        NSColor.labelColor.withAlphaComponent(opacity).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: horizontalInset, dy: 1), xRadius: Self.radius, yRadius: Self.radius).fill()
    }
}

final class ActionKeycap: NSTextField {
    private static let size = NSSize(width: 24, height: 21)
    private static let padding: CGFloat = 4
    private static let radius: CGFloat = 4
    private static let opacity: CGFloat = 0.09

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    override var intrinsicContentSize: NSSize {
        NSSize(width: max(Self.size.width, super.intrinsicContentSize.width + Self.padding), height: Self.size.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(Self.opacity).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius).fill()
        let text = attributedStringValue
        let origin = NSPoint(x: bounds.midX - text.size().width / 2, y: bounds.midY - text.size().height / 2)
        text.draw(at: origin)
    }
}

final class ActionPanel: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private static let width: CGFloat = 350
    private static let inset: CGFloat = 8
    private static let rowHeight: CGFloat = 40
    private static let searchHeight: CGFloat = 38
    private static let shadowRadius: CGFloat = 12
    private static let shadowOffset = NSSize(width: 0, height: -3)
    private static let shadowOpacity: CGFloat = 0.24
    private static let visibleRows = 8
    private static let keySpacing: CGFloat = 2
    private static let returnKey = "↵"
    private static let modifierKeys: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
    private let items: [NSMenuItem]
    private let finish: (NSMenuItem?) -> Void
    private let box = NSBox()
    private let search = NSTextField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private var listHeight: NSLayoutConstraint?
    private let empty = NSTextField(labelWithString: "No matching actions")
    private var results: [NSMenuItem] = []

    init(items: [NSMenuItem], title: String, in container: NSView, above footer: CGFloat, finish: @escaping (NSMenuItem?) -> Void) {
        self.items = items
        self.finish = finish
        super.init(frame: container.bounds)
        autoresizingMask = [.width, .height]
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        heading.lineBreakMode = .byTruncatingTail
        search.placeholderString = "Search for actions…"
        search.setAccessibilityLabel("Search for actions")
        search.isBezeled = false
        search.focusRingType = .none
        search.drawsBackground = false
        search.delegate = self
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = table
        let column = NSTableColumn(identifier: .init("action"))
        table.addTableColumn(column)
        column.resizingMask = .autoresizingMask
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.style = .plain
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.setAccessibilityLabel("Available actions")
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clickRow)
        let divider = NSBox()
        divider.boxType = .separator
        empty.textColor = .secondaryLabelColor
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.contentViewMargins = .zero
        box.cornerRadius = Self.inset
        box.fillColor = .windowBackgroundColor
        box.wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(Self.shadowOpacity)
        shadow.shadowBlurRadius = Self.shadowRadius
        shadow.shadowOffset = Self.shadowOffset
        box.shadow = shadow
        box.borderColor = .separatorColor
        box.borderWidth = 1
        addSubview(box)
        box.translatesAutoresizingMaskIntoConstraints = false
        guard let content = box.contentView else { return }
        for view in [heading, scroll, divider, search, empty] {
            content.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        let height = scroll.heightAnchor.constraint(equalToConstant: Self.rowHeight)
        listHeight = height
        NSLayoutConstraint.activate([
            box.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            box.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -(footer + Self.inset)),
            box.widthAnchor.constraint(equalToConstant: Self.width),
            heading.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.inset * 2),
            heading.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.inset),
            heading.topAnchor.constraint(equalTo: content.topAnchor, constant: Self.inset * 2),
            scroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: Self.inset),
            height,
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.inset), scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.inset),
            divider.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: Self.inset * 1.5),
            divider.leadingAnchor.constraint(equalTo: content.leadingAnchor), divider.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            search.leadingAnchor.constraint(equalTo: heading.leadingAnchor), search.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            search.centerYAnchor.constraint(equalTo: content.bottomAnchor, constant: -Self.searchHeight / 2),
            content.bottomAnchor.constraint(equalTo: divider.bottomAnchor, constant: Self.searchHeight),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor), empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)
        ])
        container.addSubview(self)
        filter()
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(search)
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) {
        if !box.frame.contains(convert(event.locationInWindow, from: nil)) { finish(nil) }
    }

    func controlTextDidChange(_ notification: Notification) { filter() }

    private func filter() {
        results = searchActions(titles: items.map(\.title), query: search.stringValue).map { items[Int($0)] }
        let rows = min(max(1, results.count), Self.visibleRows)
        listHeight?.constant = CGFloat(rows) * (Self.rowHeight + table.intercellSpacing.height)
        scroll.hasVerticalScroller = results.count > Self.visibleRows
        table.reloadData()
        empty.isHidden = !results.isEmpty
        if !results.isEmpty { select(0) }
    }

    private func select(_ index: Int) {
        guard results.indices.contains(index) else { return }
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    func handle(_ key: Int, modifiers: NSEvent.ModifierFlags) -> Bool {
        if key == kVK_Escape || (key == kVK_ANSI_K && modifiers == .command) { finish(nil); return true }
        if let character = NSApp.currentEvent?.charactersIgnoringModifiers?.lowercased(),
           let item = items.first(where: { !$0.keyEquivalent.isEmpty && $0.keyEquivalentModifierMask == modifiers && $0.keyEquivalent == character }) {
            finish(item)
            return true
        }
        switch key {
        case kVK_UpArrow: select(table.selectedRow - 1)
        case kVK_DownArrow: select(table.selectedRow + 1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if results.indices.contains(table.selectedRow) { finish(results[table.selectedRow]) }
        default: return false
        }
        return true
    }

    @objc private func clickRow() {
        if results.indices.contains(table.clickedRow) { finish(results[table.clickedRow]) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { LauncherSelectionRow() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = results[row]
        let label = NSTextField(labelWithString: item.title)
        label.lineBreakMode = .byTruncatingTail
        let keys: [String]
        if item.keyEquivalent.isEmpty {
            keys = item === items.first ? [Self.returnKey] : []
        } else {
            let modifiers = Self.modifierKeys.compactMap { item.keyEquivalentModifierMask.contains($0.0) ? $0.1 : nil }
            keys = modifiers + [item.keyEquivalent == "\r" ? Self.returnKey : item.keyEquivalent.uppercased()]
        }
        let hint = NSStackView(views: keys.map { key in
            let badge = ActionKeycap(labelWithString: key)
            badge.font = .preferredFont(forTextStyle: .caption1)
            badge.textColor = .labelColor
            badge.setAccessibilityElement(false)
            return badge
        })
        hint.spacing = Self.keySpacing
        hint.setContentHuggingPriority(.required, for: .horizontal)
        let cell = NSTableCellView()
        cell.setAccessibilityLabel(([item.title] + keys).joined(separator: " "))
        cell.textField = label
        let title: NSView
        if let image = item.image {
            let icon = NSImageView(image: image)
            let stack = NSStackView(views: [icon, label])
            stack.spacing = Self.inset
            title = stack
        } else { title = label }
        for view in [title, hint] { cell.addSubview(view); view.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.inset),
            title.trailingAnchor.constraint(lessThanOrEqualTo: hint.leadingAnchor, constant: -Self.inset),
            title.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            hint.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -Self.inset),
            hint.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }
}
