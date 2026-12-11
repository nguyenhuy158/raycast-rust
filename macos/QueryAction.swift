import AppKit

enum QueryAction: String {
    case openPath = "Open in Finder"
    case files = "Search Files"
    case google = "Search Google"
    case dictionary = "Define Word"

    var title: String { self == .openPath ? FileViewer.revealTitle() : rawValue }

    var icon: NSImage? {
        let symbol: String
        let colors: [NSColor]
        switch self {
        case .openPath: (symbol, colors) = ("folder", [.systemBlue])
        case .files: return Self.fileIcon
        case .google: (symbol, colors) = ("globe.americas.fill", [.systemBlue])
        case .dictionary: (symbol, colors) = ("book.closed.fill", [.systemBrown])
        }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: colors))
    }

    private static let fileIcon: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let radius: CGFloat = 4
        let inset: CGFloat = 3
        return NSImage(size: size, flipped: false) { bounds in
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            let glass = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [.white]))
            glass?.draw(in: bounds.insetBy(dx: inset, dy: inset))
            return true
        }
    }()

    private static let browserName: String = {
        guard let url = URL(string: "https://www.google.com"),
              let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return "Default Browser" }
        return app.deletingPathExtension().lastPathComponent
    }()

    var source: String {
        switch self {
        case .files, .openPath: return "File Search"
        case .google: return Self.browserName
        case .dictionary: return "Dictionary"
        }
    }

    static func localPath(_ query: String) -> String? {
        let separator = "/"
        let home = "~"
        if query.hasPrefix(separator) { return query }
        guard query == home || query.hasPrefix(home + separator) else { return nil }
        return (query as NSString).expandingTildeInPath
    }

    func open(query: String) -> Bool {
        switch self {
        case .openPath:
            guard let path = Self.localPath(query) else { return false }
            var directory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else { return false }
            let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
            return NSWorkspace.shared.selectFile(directory.boolValue ? nil : path, inFileViewerRootedAtPath: directory.boolValue ? path : parent)
        case .files: return NSWorkspace.shared.showSearchResults(forQueryString: query)
        case .google:
            guard let template = searchLinks().first(where: { $0.name == "Google" })?.template,
                  let url = Quicklink(name: rawValue, target: template, application: nil).destination(query: query) else { return false }
            return NSWorkspace.shared.open(url)
        case .dictionary:
            var components = URLComponents()
            components.scheme = "dict"
            components.host = ""
            components.path = "/" + query
            guard let url = components.url else { return false }
            return NSWorkspace.shared.open(url)
        }
    }
}
