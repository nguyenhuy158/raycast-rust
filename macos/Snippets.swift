import AppKit
import Carbon

struct Snippet: Codable, Equatable {
    static let pinTitle = "Pin Snippet"
    static let unpinTitle = "Unpin Snippet"
    static let pinSymbol = "pin.fill"
    static let createTitle = "Create Snippet"
    static let exportTitle = "Export Snippets"
    static let exportFileName = "Snippets.json"
    static let importTitle = "Import Snippets"
    static let searchTitle = "Search Snippets"
    static let dateExample = #"{date format="yyyyMMdd"}_"#
    static let maxKeywordUnits = 64
    private enum Token: String { case date, time, datetime, day, uuid, clipboard }
    private enum Field: String { case token, options, format, offset, locale, modifiers, name }
    typealias ClipboardHistorySnapshot = () -> (Int) -> String?
    private static let historyOffset = #"[0-9]+"#
    private static let historyPrefix = "offset="
    private static let offsetPart = #"[+-][0-9]+[mhdMy]"#
    private static let offsetValue = #"(?:\#(offsetPart)|"\#(offsetPart)(?: +\#(offsetPart))*")"#
    private static let localeAttribute = #"locale="(?<locale>[a-zA-Z0-9-]+)""#
    private static let unicodeExtension = "-u-"
    private static let languageTag = try! NSRegularExpression(pattern: #"^[a-z]{2,3}(?:-[a-z]{4})?(?:-[a-z]{2}|-[0-9]{3})?$"#)
    private static let unicodeOptions = try! NSRegularExpression(pattern: #"^(?:[a-z0-9]{3,8}(?:-|$))*(?:[a-z0-9][a-z](?:-[a-z0-9]{3,8})*(?:-|$))*$"#)
    private static let systemLocales = Set(Locale.availableIdentifiers.map { $0.replacingOccurrences(of: "_", with: "-").lowercased() })
    private static let attribute = #"format="(?<format>[^"\r\n]+)"|offset=(?<offset>\#(offsetValue)|\#(historyOffset))|\#(localeAttribute)"#
    private static let reference = #"snippet +name="(?<name>[^"\r\n]+)""#
    private static let referencePattern = try! NSRegularExpression(pattern: #"\{\#(reference)\#(PlaceholderModifier.chainPattern)\}"#)
    private static let tokenPattern = try! NSRegularExpression(pattern: #"\{(?:(?<token>date|time|datetime|day|uuid|clipboard)(?<options>(?: +(?:\#(attribute)))*)|\#(reference))(?<modifiers>\#(PlaceholderModifier.chainPattern))\}"#)
    private static let attributePattern = try! NSRegularExpression(pattern: attribute)
    private static let fixedLocale = Locale(identifier: "en_US_POSIX")
    private static let weekdayTemplate = "EEEE"
    private static let offsetComponents: [Character: Calendar.Component] = ["m": .minute, "h": .hour, "d": .day, "M": .month, "y": .year]
    let id: UUID
    let name: String
    let keyword: String
    let body: String
    private(set) var pinned: Bool?
    var isPinned: Bool { pinned == true }
    mutating func setPinned(_ value: Bool) { pinned = value ? true : nil }

    var transfer: TransferSnippet {
        TransferSnippet(name: name, text: body, keyword: keyword.isEmpty ? nil : keyword)
    }

    func render(at date: Date = Date(), timeZone: TimeZone = .current, references: [Snippet] = [], history: ClipboardHistorySnapshot = { { _ in nil } }, clipboard: () -> String? = { NSPasteboard.general.string(forType: .string) }) -> String {
        lazy var snapshot = clipboard() ?? ""
        lazy var lookup = history()
        let source = body as NSString
        let result = NSMutableString(string: body)
        for match in Self.tokenPattern.matches(in: body, range: NSRange(location: 0, length: source.length)).reversed() {
            let referenceName = match.range(withName: Field.name.rawValue)
            let modifiers = source.substring(with: match.range(withName: Field.modifiers.rawValue))
            var value: String
            if referenceName.location != NSNotFound {
                let name = source.substring(with: referenceName)
                var candidates = references.lazy.filter { $0.name == name }.makeIterator()
                guard let target = candidates.next(), candidates.next() == nil, target.id != id,
                      Self.referencePattern.firstMatch(in: target.body, range: NSRange(target.body.startIndex..., in: target.body)) == nil else { continue }
                value = target.render(at: date, timeZone: timeZone, history: { lookup }, clipboard: { snapshot })
            } else {
                guard let token = Token(rawValue: source.substring(with: match.range(withName: Field.token.rawValue))) else { continue }
                let attributes = source.substring(with: match.range(withName: Field.options.rawValue))
                guard let rendered = Self.value(token, attributes: attributes, date: date, zone: timeZone, clipboard: snapshot, history: lookup) else { continue }
                value = rendered
            }
            if !value.isEmpty {
                for name in modifiers.split(separator: PlaceholderModifier.separator) {
                    guard let modifier = PlaceholderModifier(rawValue: name.trimmingCharacters(in: .whitespaces)),
                          let transformed = modifier.apply(to: value) else { continue }
                    value = transformed
                }
            }
            result.replaceCharacters(in: match.range, with: value)
        }
        return result as String
    }

    func copy(to board: NSPasteboard, references: [Snippet] = [], history: ClipboardHistorySnapshot = { { _ in nil } }) -> Bool {
        let rendered = render(references: references, history: history) { board.string(forType: .string) }
        board.clearContents()
        return board.setString(rendered, forType: .string)
    }

    private static func supportedLocale(_ identifier: String) -> Locale? {
        let parts = identifier.lowercased().components(separatedBy: unicodeExtension)
        guard let base = parts.first else { return nil }
        if !systemLocales.contains(base) {
            guard #available(macOS 13, *),
                  languageTag.firstMatch(in: base, range: NSRange(base.startIndex..., in: base)) != nil,
                  systemLocales.contains(Locale.Language(identifier: base).minimalIdentifier.lowercased()) else { return nil }
        }
        if parts.count > 1 {
            let options = parts[1]
            let range = NSRange(options.startIndex..., in: options)
            guard parts.count == 2, !options.isEmpty, !options.hasSuffix("-"),
                  unicodeOptions.firstMatch(in: options, range: range) != nil else { return nil }
        }
        return Locale(identifier: identifier)
    }

    private static func value(_ token: Token, attributes: String, date: Date, zone: TimeZone, clipboard: @autoclosure () -> String, history: @autoclosure () -> (Int) -> String?) -> String? {
        if token == .clipboard {
            if attributes.isEmpty { return clipboard() }
            let option = attributes.trimmingCharacters(in: .whitespaces)
            guard option.hasPrefix(historyPrefix) else { return nil }
            let digits = option.dropFirst(historyPrefix.count)
            guard digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(digits).flatMap { history()($0) } ?? ""
        }
        if token == .uuid { return attributes.isEmpty ? UUID().uuidString : nil }
        var calendar = Calendar.current
        calendar.timeZone = zone
        let source = attributes as NSString
        var format: String?
        var offset: String?
        var locale: Locale?
        for part in attributePattern.matches(in: attributes, range: NSRange(location: 0, length: source.length)) {
            if part.range(withName: Field.format.rawValue).location != NSNotFound {
                guard format == nil, locale == nil else { return nil }
                format = source.substring(with: part.range(withName: Field.format.rawValue))
            } else if part.range(withName: Field.locale.rawValue).location != NSNotFound {
                guard locale == nil, format == nil,
                      let supported = supportedLocale(source.substring(with: part.range(withName: Field.locale.rawValue))) else { return nil }
                locale = supported
            } else {
                guard offset == nil else { return nil }
                offset = source.substring(with: part.range(withName: Field.offset.rawValue)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        var shifted = date
        for step in (offset ?? "").split(separator: " ") {
            guard let unit = step.last.flatMap({ offsetComponents[$0] }), let amount = Int32(step.dropLast()),
                  let next = calendar.date(byAdding: unit, value: Int(amount), to: shifted) else { return nil }
            shifted = next
        }
        let formatter = DateFormatter()
        if let format {
            formatter.locale = fixedLocale
            formatter.dateFormat = format
        } else {
            if let locale { formatter.locale = locale }
            switch token {
            case .date: formatter.dateStyle = .medium
            case .time: formatter.timeStyle = .short
            case .datetime:
                formatter.dateStyle = .medium
                formatter.timeStyle = .short
            case .day: formatter.setLocalizedDateFormatFromTemplate(weekdayTemplate)
            case .uuid, .clipboard: return nil
            }
        }
        formatter.timeZone = zone
        return formatter.string(from: shifted)
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || [name, keyword, body].contains { $0.localizedCaseInsensitiveContains(query) }
    }

}

final class SnippetLibrary {
    private static let itemsKey = "namedSnippets"
    static let expansionKey = "snippetKeywordExpansionEnabled"
    private let defaults: UserDefaults
    private(set) var items: [Snippet]
    private let unreadable: Bool

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.itemsKey) {
            let decoded = try? PropertyListDecoder().decode([Snippet].self, from: data)
            items = decoded ?? []
            unreadable = decoded == nil
        } else {
            items = []
            unreadable = false
        }
    }

    func save(_ snippet: Snippet) throws {
        guard !snippet.name.isEmpty, !snippet.body.isEmpty else { throw Failure.empty }
        guard snippet.keyword.utf16.count <= Snippet.maxKeywordUnits,
              !snippet.keyword.contains(where: { $0.isWhitespace }) else { throw Failure.invalidKeyword }
        guard snippet.keyword.isEmpty || !items.contains(where: { $0.id != snippet.id && $0.keyword == snippet.keyword }) else {
            throw Failure.duplicate
        }
        var updated = items.filter { $0.id != snippet.id }
        var replacement = snippet
        replacement.setPinned(items.first { $0.id == snippet.id }?.isPinned ?? false)
        updated.append(replacement)
        try persist(updated.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    func matching(_ query: String) -> [Snippet] {
        let found = items.filter { $0.matches(query) }
        return found.filter(\.isPinned) + found.filter { !$0.isPinned }
    }

    func togglePin(_ id: UUID) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var updated = items
        updated[index].setPinned(!items[index].isPinned)
        try persist(updated)
    }

    func exportSnapshot() throws -> [Snippet] {
        guard !unreadable else { throw Failure.unreadable }
        return items
    }

    static func export(_ snapshot: [Snippet], to url: URL) throws {
        try encodeSnippetExport(rows: snapshot.map(\.transfer)).write(to: url, options: .atomic)
    }

    func applyImport(_ plan: SnippetImportPlan, to snapshot: [Snippet]) throws {
        guard snapshot == items else { throw Failure.changed }
        guard !plan.additions.isEmpty else { return }
        let added = plan.additions.map { Snippet(id: UUID(), name: $0.name, keyword: $0.keyword ?? "", body: $0.text) }
        try persist((items + added).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    func remove(_ id: UUID) throws { try persist(items.filter { $0.id != id }) }

    private func persist(_ updated: [Snippet]) throws {
        guard !unreadable else { throw Failure.unreadable }
        defaults.set(try PropertyListEncoder().encode(updated), forKey: Self.itemsKey)
        items = updated
    }

    enum Failure: LocalizedError {
        case empty, duplicate, invalidKeyword, unreadable, changed
        var errorDescription: String? {
            switch self {
            case .changed: return "Snippets changed during preview. Open Import Snippets again."
            case .empty: return "Enter a name and snippet text."
            case .duplicate: return "Another snippet already uses that keyword."
            case .invalidKeyword: return "Use a keyword of up to 64 UTF-16 units without spaces."
            case .unreadable: return "The snippet library could not be read. Existing data was preserved."
            }
        }
    }
}

final class SnippetExpansion {
    static let accessibilitySettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    private let library: SnippetLibrary
    private let history: Snippet.ClipboardHistorySnapshot
    private var monitor: Any?
    private let selectedRange = kAXSelectedTextRangeAttribute as CFString
    private let selectedText = kAXSelectedTextAttribute as CFString
    private let ignoredFlags: NSEvent.ModifierFlags = [.control, .command, .option, .function]

    init(_ library: SnippetLibrary, history: @escaping Snippet.ClipboardHistorySnapshot) {
        self.library = library
        self.history = history
    }
    var active: Bool { monitor != nil }

    func start() -> Bool {
        if active { return true }
        guard AXIsProcessTrusted() else { return false }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyUp) { [weak self] event in self?.expand(after: event) }
        return active
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func attribute(_ key: CFString, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key, &value) == .success else { return nil }
        return value
    }

    private func selection(of element: AXUIElement) -> CFRange? {
        guard let value = attribute(selectedRange, of: element), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
    }

    private func text(in range: CFRange, of element: AXUIElement) -> String? {
        var range = range
        var value: CFTypeRef?
        guard let parameter = AXValueCreate(.cfRange, &range),
              AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &value) == .success else { return nil }
        return value as? String
    }

    private func expand(after event: NSEvent) {
        guard active, !IsSecureEventInputEnabled(), event.modifierFlags.intersection(ignoredFlags).isEmpty,
              let trigger = event.characters, trigger.count == 1 else { return }
        let candidates = library.items.filter { $0.keyword.last.map(String.init) == trigger }
        guard !candidates.isEmpty, let app = NSWorkspace.shared.frontmostApplication, app != .current else { return }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        let focus = kAXFocusedUIElementAttribute as CFString
        guard let value = attribute(focus, of: application), CFGetTypeID(value) == AXUIElementGetTypeID() else { return }
        let element = value as! AXUIElement
        guard let role = attribute(kAXRoleAttribute as CFString, of: element) as? String,
              [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role),
              attribute(kAXSubroleAttribute as CFString, of: element) as? String != kAXSecureTextFieldSubrole,
              var caret = selection(of: element), caret.length == 0, caret.location > 0 else { return }
        var editable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, selectedText, &editable) == .success, editable.boolValue else { return }
        let longest = candidates.map { $0.keyword.utf16.count }.max() ?? 0
        let prefixUnits = 2
        let length = min(caret.location, longest + prefixUnits)
        let range = CFRange(location: caret.location - length, length: length)
        guard let suffix = text(in: range, of: element), let matched = matchSnippetKeyword(suffix: suffix, keywords: candidates.map(\.keyword)),
              let snippet = candidates.first(where: { $0.keyword == matched }) else { return }
        let rendered = snippet.render(references: library.items, history: history)
        guard NSWorkspace.shared.frontmostApplication == app, let current = attribute(focus, of: application),
              CFEqual(current, element), let latest = selection(of: element),
              caret.location == latest.location, latest.length == 0 else { return }
        var keyword = CFRange(location: caret.location - snippet.keyword.utf16.count, length: snippet.keyword.utf16.count)
        guard text(in: keyword, of: element) == snippet.keyword,
              let replacement = AXValueCreate(.cfRange, &keyword),
              AXUIElementSetAttributeValue(element, selectedRange, replacement) == .success else { return }
        if attribute(selectedText, of: element) as? String == snippet.keyword,
           AXUIElementSetAttributeValue(element, selectedText, rendered as CFString) == .success { return }
        if let current = selection(of: element), current.location == keyword.location, current.length == keyword.length,
           let original = AXValueCreate(.cfRange, &caret) {
            AXUIElementSetAttributeValue(element, selectedRange, original)
        }
    }
}

final class SnippetEditor: NSView {
    private static let inset: CGFloat = 16
    private static let fieldSpacing: CGFloat = 14
    private static let headingHeight: CGFloat = 56
    private static let footerHeight: CGFloat = 40
    private static let labelWidth: CGFloat = 114
    private static let bodyHeight: CGFloat = 148
    private let name = Quicklink.input("Snippet name")
    private let keyword = Quicklink.input("Optional keyword")
    private let body = NSTextView()
    private let status = NSTextField(labelWithString: "")
    private let library: SnippetLibrary
    private let id: UUID
    private let finish: (Snippet?) -> Void

    init(existing: Snippet?, initialText: String = "", library: SnippetLibrary, in container: NSView, finish: @escaping (Snippet?) -> Void) {
        self.library = library
        self.id = existing?.id ?? UUID()
        self.finish = finish
        super.init(frame: container.bounds)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        let title = existing == nil ? Snippet.createTitle : "Edit Snippet"
        let back = NSButton(image: NSImage(systemSymbolName: "arrow.left", accessibilityDescription: "Back")!, target: self, action: #selector(cancel))
        back.bezelStyle = .accessoryBarAction
        let heading = NSBox()
        let divider = NSBox()
        for rule in [heading, divider] { rule.boxType = .separator }
        name.stringValue = existing?.name ?? ""
        keyword.stringValue = existing?.keyword ?? ""
        body.isRichText = false
        body.isAutomaticQuoteSubstitutionEnabled = false
        body.isAutomaticDashSubstitutionEnabled = false
        body.font = .systemFont(ofSize: NSFont.systemFontSize)
        body.string = existing?.body ?? initialText
        body.setAccessibilityLabel("Snippet Text")
        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        body.isVerticallyResizable = true
        body.autoresizingMask = [.width]
        scroll.documentView = body
        let hint = NSTextField(labelWithString: "Current date: " + Snippet.dateExample)
        hint.font = .preferredFont(forTextStyle: .caption1)
        hint.textColor = .secondaryLabelColor
        let form = NSGridView(views: [[NSTextField(labelWithString: "Name"), name],
                                      [NSTextField(labelWithString: "Snippet"), scroll],
                                      [NSGridCell.emptyContentView, hint],
                                      [NSTextField(labelWithString: "Keyword"), keyword]])
        form.column(at: 0).width = Self.labelWidth
        form.column(at: 0).xPlacement = .trailing
        form.column(at: 1).xPlacement = .fill
        form.row(at: 1).yPlacement = .top
        form.columnSpacing = Self.inset
        form.rowSpacing = Self.fieldSpacing
        status.stringValue = title
        status.font = hint.font
        status.textColor = hint.textColor
        let save = NSButton(title: "Save Snippet  ⌘↵", target: self, action: #selector(submit))
        save.isBordered = false
        for view in [back, heading, divider, form, status, save] {
            addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            back.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.headingHeight / 2),
            heading.topAnchor.constraint(equalTo: topAnchor, constant: Self.headingHeight),
            heading.leadingAnchor.constraint(equalTo: leadingAnchor), heading.trailingAnchor.constraint(equalTo: trailingAnchor),
            form.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: Self.inset),
            form.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            form.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset * 2),
            scroll.heightAnchor.constraint(equalToConstant: Self.bodyHeight),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.footerHeight),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor), divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            status.leadingAnchor.constraint(equalTo: back.leadingAnchor), status.centerYAnchor.constraint(equalTo: bottomAnchor, constant: -Self.footerHeight / 2),
            save.centerYAnchor.constraint(equalTo: status.centerYAnchor), save.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset)
        ])
        container.addSubview(self)
        layoutSubtreeIfNeeded()
        body.frame.size = scroll.contentSize
        window?.makeFirstResponder(name)
    }

    required init?(coder: NSCoder) { nil }

    @objc func cancel() { finish(nil) }

    @objc func submit() {
        let item = Snippet(id: id, name: name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), keyword: keyword.stringValue, body: body.string)
        do { try library.save(item); finish(item) }
        catch { status.stringValue = error.localizedDescription }
    }
}
