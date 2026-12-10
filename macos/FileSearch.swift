import AppKit

enum FileViewer {
    static let preferenceKey = "NSFileViewer"
    private static let fallbackName = "Finder"
    private static let revealPrefix = "Show in "
    private static let displayNameKey = "CFBundleDisplayName"

    static func revealTitle(identifier: String? = UserDefaults.standard.string(forKey: preferenceKey)) -> String {
        guard let identifier, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier),
              let bundle = Bundle(url: url) else { return revealPrefix + fallbackName }
        let name = (bundle.object(forInfoDictionaryKey: displayNameKey) as? String)
            ?? (bundle.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return revealPrefix + name
    }
}

struct FoundFile {
    let url: URL
    let kind: String
    let size: Int64?
    let modified: Date?

    var metadata: String {
        var parts = [kind]
        if let size { parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
        if let modified { parts.append(DateFormatter.localizedString(from: modified, dateStyle: .short, timeStyle: .none)) }
        return parts.joined(separator: " · ")
    }

    init?(item: NSMetadataItem) {
        guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
        url = URL(fileURLWithPath: path)
        kind = item.value(forAttribute: kMDItemKind as String) as? String ?? "File"
        size = (item.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber)?.int64Value
        modified = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
    }
}

final class FileSearch {
    private static let candidateLimit = 400
    private static let debounce: DispatchTimeInterval = .milliseconds(100)
    private let scopes: [URL]
    private var pending: DispatchWorkItem?
    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?

    init(scopes: [URL] = [FileManager.default.homeDirectoryForCurrentUser, URL(fileURLWithPath: "/Applications")]) {
        self.scopes = scopes
    }

    func cancel() {
        pending?.cancel()
        pending = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        query?.stop()
        query = nil
    }

    func find(_ text: String, completion: @escaping ([FoundFile], String?) -> Void) {
        cancel()
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { completion([], "Type a file or folder name"); return }
        let request = NSMetadataQuery()
        request.searchScopes = scopes
        request.predicate = NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, term)
        request.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSNameKey, ascending: true)]
        query = request
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: request, queue: .main) { [weak self, weak request] _ in
            guard let self, let request, self.query === request else { return }
            request.disableUpdates()
            let indices = 0..<min(request.resultCount, Self.candidateLimit)
            let candidates = indices.compactMap { index in
                (request.result(at: index) as? NSMetadataItem).flatMap(FoundFile.init)
            }
            let files = rankFilePaths(paths: candidates.map { $0.url.path }, query: term).map { candidates[Int($0)] }
            self.cancel()
            completion(files, files.isEmpty ? "No matching files in Spotlight" : nil)
        }
        let work = DispatchWorkItem { [weak self, weak request] in
            guard let self, let request, self.query === request else { return }
            if !request.start() { self.cancel(); completion([], "Spotlight search is unavailable") }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounce, execute: work)
    }

    deinit { cancel() }
}
