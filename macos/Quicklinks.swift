import AppKit

struct Quicklink: Codable, Equatable {
    enum Identity: Codable, Hashable {
        case legacy(String, String, URL?)
        case unique(UUID)
    }
    private enum CodingKeys: String, CodingKey { case name, target, application, iconName, openWith, identity, tags }
    static let placeholder = "{query}"
    static let pinsKey = "quicklinkLibraryPins"
    static let pinTitle = "Pin Quicklink"
    static let unpinTitle = "Unpin Quicklink"
    static let allTags = "All Tags"
    static let tagFilterLabel = "Filter Quicklinks by tag"
    static let tagHint = "Tags (optional, separated by commas)"
    static let searchTitle = "Search Quicklinks"
    static let copyNameTitle = "Copy Name"
    static let copyLinkTitle = "Copy Link"
    static let createTitle = "Create Quicklink"
    static let templateValidationArgument = "query"
    static let defaultsKey = "savedQuicklinks"
    var name: String
    var target: String
    var application: URL?
    var iconName: String? = nil
    var openWith: String? = nil
    var tags: [String]? = nil
    var identity: Identity? = nil
    var savedIndex: Int? = nil

    var commandIdentity: Identity { identity ?? .legacy(name, target, application) }
    var openerText: String { openWith ?? application?.path ?? "" }

    static func normalizedTags(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { input in
            let tag = input.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tag.isEmpty, seen.insert(tag.lowercased()).inserted else { return nil }
            return tag
        }
    }

    static func matching(_ query: String, in links: [Self], tag: String? = nil) -> [Self] {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return links.filter { link in
            (name.isEmpty || link.name.localizedCaseInsensitiveContains(name)) &&
                (tag.map { wanted in link.tags?.contains { $0.caseInsensitiveCompare(wanted) == .orderedSame } == true } ?? true)
        }
    }

    func destination(query: String) -> URL? {
        guard let template = QuicklinkTemplate(target) else { return nil }
        return template.destination(Array(repeating: query, count: template.fields.count))
    }

    var opener: URL? {
        if let application { return application }
        guard let openWith else { return nil }
        if openWith.hasPrefix("/") {
            let url = URL(fileURLWithPath: openWith)
            return Bundle(url: url)?.executableURL == nil ? nil : url
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: openWith) { return url }
        return NSWorkspace.shared.fullPath(forApplication: openWith).map { URL(fileURLWithPath: $0) }
    }

    static func prompt(_ title: String, fields: [NSTextField], action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        let stack = NSStackView(views: fields)
        stack.orientation = .vertical
        stack.alignment = .leading
        for field in fields { field.widthAnchor.constraint(equalToConstant: 380).isActive = true }
        stack.frame.size = stack.fittingSize
        alert.accessoryView = stack
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = fields.first
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        return alert.window.makeFirstResponder(nil)
    }

    static func input(_ hint: String) -> NSTextField {
        let field = NSTextField()
        field.placeholderString = hint
        field.setAccessibilityLabel(hint)
        return field
    }
}

struct QuicklinkCache {
    private var previousData: Data?
    private var links: [Quicklink] = []
    private(set) var tags: [String] = []

    mutating func load(_ data: Data?) throws -> [Quicklink] {
        if data != previousData {
            if let data {
                links = try PropertyListDecoder().decode([Quicklink].self, from: data)
                for index in links.indices { links[index].savedIndex = index }
            } else {
                links = []
            }
            tags = Quicklink.normalizedTags(links.flatMap { $0.tags ?? [] }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            previousData = data
        }
        return links
    }
}

enum QuicklinkChange {
    case create, edit(Quicklink), duplicate(Quicklink)

    var title: String {
        switch self {
        case .create: return Quicklink.createTitle
        case .edit: return Self.editTitle
        case .duplicate: return Self.duplicateTitle
        }
    }

    static let editTitle = "Edit Quicklink"
    static let duplicateTitle = "Duplicate Quicklink"
    private static let copySuffix = " Copy"

    var source: Quicklink? {
        switch self {
        case .create: return nil
        case .edit(let link), .duplicate(let link): return link
        }
    }

    var suggestedName: String {
        guard let source else { return "" }
        if case .duplicate = self { return source.name + Self.copySuffix }
        return source.name
    }

    enum Failure: LocalizedError {
        case invalid, application, stale
        var errorDescription: String? {
            switch self {
            case .invalid: return "Enter a name and valid URL or path"
            case .application: return "Application could not be found"
            case .stale: return "The Quicklink changed. Select it again."
            }
        }
    }

    func apply(name: String, target: String, opener: String, tags: [String]? = nil, to links: inout [Quicklink]) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var next = source ?? Quicklink(name: title, target: target, application: nil)
        if let source {
            guard let index = source.savedIndex, links.indices.contains(index), links[index] == source else { throw Failure.stale }
        }
        next.name = title
        next.target = target
        if let tags {
            let clean = Quicklink.normalizedTags(tags)
            next.tags = clean.isEmpty ? nil : clean
        }
        guard !title.isEmpty, let url = next.destination(query: Quicklink.templateValidationArgument),
              !url.isFileURL || source?.target == target || FileManager.default.fileExists(atPath: url.path) else { throw Failure.invalid }
        if next.openerText != opener {
            next.application = nil
            next.openWith = opener.isEmpty ? nil : opener
            if !opener.isEmpty, next.opener == nil { throw Failure.application }
        }
        if case .edit(let original) = self, let index = original.savedIndex {
            next.identity = original.commandIdentity
            links[index] = next
        } else {
            next.identity = .unique(UUID())
            next.savedIndex = nil
            links.append(next)
        }
    }
}

struct QuicklinkTemplate {
    private static let placeholderPattern = try! NSRegularExpression(pattern: #"[{](?:argument(?: name="(?<name>[^"{}]+)")?|(?<clipboard>clipboard)|(?<temporal>\#(TemporalPlaceholder.names))(?<options>(?: +(?:\#(TemporalPlaceholder.attribute)))*))(?<modifiers>\#(PlaceholderModifier.chainPattern))[}]|[{]query[}]"#)
    private static let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_~.")
    private static let maximumArguments = 3
    private static let schemeSeparator = "://"
    private static let fixedScheme = try! NSRegularExpression(pattern: #"\A[A-Za-z][A-Za-z0-9+.\-]*\z"#)
    private static let webSchemes: Set<String> = ["http", "https"]
    private static let excludedSchemes: Set<String> = ["file", "javascript", "vbscript", "data"]
    private static let legacyName = "query"
    private let parts: [String]
    private enum Field: String { case name, clipboard, modifiers, temporal, options }
    private enum Source { case argument(Int), clipboard, temporal(TemporalPlaceholder, String) }
    private struct Substitution {
        let source: Source
        let modifiers: [PlaceholderModifier]

        func render(_ input: String) -> String? {
            if input.isEmpty {
                switch source {
                case .clipboard: return ""
                case .argument, .temporal: return nil
                }
            }
            var value = input
            for modifier in modifiers {
                guard let result = modifier.apply(to: value) else { return nil }
                value = result
            }
            if modifiers.contains(.raw) || modifiers.last == .percentEncode { return value }
            return value.addingPercentEncoding(withAllowedCharacters: QuicklinkTemplate.safe)
        }
    }
    private let slots: [Substitution]
    private let path: String?
    let fields: [String]

    init?(_ target: String) {
        if target.hasPrefix("/") || target.hasPrefix("~/") {
            path = (target as NSString).expandingTildeInPath
            fields = []
            parts = []
            slots = []
            return
        }
        path = nil
        guard let separator = target.range(of: Self.schemeSeparator) else { return nil }
        let scheme = String(target[..<separator.lowerBound]).lowercased()
        guard Self.fixedScheme.firstMatch(in: scheme, range: NSRange(scheme.startIndex..., in: scheme)) != nil,
              !Self.excludedSchemes.contains(scheme) else { return nil }
        let authority = target[separator.upperBound...].prefix { !"/?#".contains($0) }
        guard !authority.contains("{"), !authority.contains("}") else { return nil }
        let source = target as NSString
        var pieces: [String] = []
        var positions: [Substitution] = []
        var labels: [String] = []
        var named: [String: Int] = [:]
        var cursor = 0
        for match in Self.placeholderPattern.matches(in: target, range: NSRange(location: 0, length: source.length)) {
            pieces.append(source.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            let name = match.range(withName: Field.name.rawValue).location != NSNotFound ? source.substring(with: match.range(withName: Field.name.rawValue))
                : (source.substring(with: match.range) == Quicklink.placeholder ? Self.legacyName : nil)
            let range = match.range(withName: Field.modifiers.rawValue)
            let modifiers = range.location == NSNotFound ? [] : source.substring(with: range).split(separator: PlaceholderModifier.separator).compactMap {
                PlaceholderModifier(rawValue: $0.trimmingCharacters(in: .whitespaces))
            }
            let input: Source
            if match.range(withName: Field.clipboard.rawValue).location != NSNotFound {
                input = .clipboard
            } else if match.range(withName: Field.temporal.rawValue).location != NSNotFound {
                guard let token = TemporalPlaceholder(rawValue: source.substring(with: match.range(withName: Field.temporal.rawValue))) else { return nil }
                input = .temporal(token, source.substring(with: match.range(withName: Field.options.rawValue)))
            } else if let name, let existing = named[name] {
                input = .argument(existing)
            } else {
                guard labels.count < Self.maximumArguments else { return nil }
                let slot = labels.count
                if let name { named[name] = slot }
                labels.append(name ?? "Argument " + String(slot + 1))
                input = .argument(slot)
            }
            positions.append(Substitution(source: input, modifiers: modifiers))
            cursor = NSMaxRange(match.range)
        }
        pieces.append(source.substring(from: cursor))
        guard pieces.allSatisfy({ !$0.contains("{") && !$0.contains("}") }) else { return nil }
        fields = labels
        slots = positions
        parts = pieces
    }

    func destination(_ values: [String], at date: Date = Date(), timeZone: TimeZone = .current, clipboard: () -> String? = { nil }) -> URL? {
        guard values.count == fields.count else { return nil }
        if let path { return URL(fileURLWithPath: path) }
        lazy var copiedText = clipboard() ?? ""
        var result = parts[0]
        for (index, substitution) in slots.enumerated() {
            let value: String
            switch substitution.source {
            case let .argument(slot): value = values[slot]
            case .clipboard: value = copiedText
            case let .temporal(token, options):
                guard let rendered = token.render(attributes: options, date: date, zone: timeZone) else { return nil }
                value = rendered
            }
            guard let encoded = substitution.render(value) else { return nil }
            result += encoded + parts[index + 1]
        }
        guard let url = URL(string: result), let scheme = url.scheme?.lowercased(),
              url.user == nil, url.password == nil else { return nil }
        if url.host?.isEmpty != false {
            guard !Self.webSchemes.contains(scheme), !url.path.isEmpty else { return nil }
        }
        return url
    }
}
