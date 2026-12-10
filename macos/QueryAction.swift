import AppKit

enum QueryAction: String, CaseIterable {
    case files = "Search Files"
    case google = "Search Google"
    case dictionary = "Define Word"

    var symbol: String {
        switch self {
        case .files: return "doc.text.magnifyingglass"
        case .google: return "magnifyingglass"
        case .dictionary: return "book.closed"
        }
    }

    var source: String {
        switch self {
        case .files: return "File Search"
        case .google: return "Default Browser"
        case .dictionary: return "Dictionary"
        }
    }

    func open(query: String) -> Bool {
        switch self {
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
