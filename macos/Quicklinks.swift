import AppKit

struct Quicklink: Codable {
    static let placeholder = "{query}"
    static let createTitle = "Create Quicklink"
    static let defaultsKey = "savedQuicklinks"
    private static let queryCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_~")
    let name: String
    let target: String
    let application: URL?

    func destination(query: String) -> URL? {
        if target.hasPrefix("/") { return URL(fileURLWithPath: target) }
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: Self.queryCharacters),
              let boundary = target.range(of: "://")?.upperBound,
              let authority = target[boundary...].split(whereSeparator: { "/?#".contains($0) }).first,
              !authority.contains(Self.placeholder),
              let url = URL(string: target.replacingOccurrences(of: Self.placeholder, with: encoded)),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        return url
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
        return alert.runModal() == .alertFirstButtonReturn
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

    mutating func load(_ data: Data?) throws -> [Quicklink] {
        if data != previousData {
            if let data {
                links = try PropertyListDecoder().decode([Quicklink].self, from: data)
            } else {
                links = []
            }
            previousData = data
        }
        return links
    }
}
