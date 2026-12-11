import AppKit
import UniformTypeIdentifiers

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
    let lastUsed: Date?

    var metadata: String {
        var parts = [kind]
        if let size { parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
        if let modified { parts.append(DateFormatter.localizedString(from: modified, dateStyle: .short, timeStyle: .none)) }
        return parts.joined(separator: " · ")
    }

    init?(recentURL: URL, date: Date) {
        guard let values = try? recentURL.resourceValues(forKeys: [.isRegularFileKey, .isHiddenKey, .localizedTypeDescriptionKey, .fileSizeKey, .contentModificationDateKey]),
              values.isRegularFile == true, values.isHidden != true else { return nil }
        url = recentURL
        kind = values.localizedTypeDescription ?? "File"
        size = values.fileSize.map(Int64.init)
        modified = values.contentModificationDate
        lastUsed = date
    }

    init?(item: NSMetadataItem) {
        guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
        url = URL(fileURLWithPath: path)
        kind = item.value(forAttribute: kMDItemKind as String) as? String ?? "File"
        size = (item.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber)?.int64Value
        lastUsed = item.value(forAttribute: kMDItemLastUsedDate as String) as? Date
        modified = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
    }
}

final class FileSearch {
    static let recentTitle = "Recently Used"
    private static let contentSearchKey = "fileSearchIncludesContents"
    private static let recentKey = "openedSearchFiles"
    private static let recentLimit = 100
    private let defaults: UserDefaults
    private static let candidateLimit = 400
    private static let debounce: DispatchTimeInterval = .milliseconds(100)
    private let recentQueue = DispatchQueue(label: "io.github.nguyenhuy158.raycast-rust.recent-files", qos: .userInitiated)
    private static let scopeKey = "fileSearchFolders"
    let defaultScopes: [URL]
    var scopes: [URL] {
        defaults.stringArray(forKey: Self.scopeKey)?.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultScopes
    }

    func setScopes(_ folders: [URL]) {
        var seen = Set<String>()
        let paths = folders.filter(\.isFileURL).map { $0.standardizedFileURL.path }.filter { seen.insert($0).inserted }
        cancel()
        defaults.set(paths, forKey: Self.scopeKey)
    }

    func resetScopes() {
        cancel()
        defaults.removeObject(forKey: Self.scopeKey)
    }
    private var pending: DispatchWorkItem?
    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?

    init(scopes: [URL] = [FileManager.default.homeDirectoryForCurrentUser, URL(fileURLWithPath: "/Applications")], defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.defaultScopes = scopes
    }

    private static let ignoreFilesKey = "fileSearchUsesIgnoreFiles"

    var usesIgnoreFiles: Bool {
        get { defaults.object(forKey: Self.ignoreFilesKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.ignoreFilesKey) }
    }

    private func allowed(_ candidates: [FoundFile]) -> [FoundFile] {
        guard usesIgnoreFiles else { return candidates }
        return allowedFileIndices(paths: candidates.map { $0.url.path }, scopes: scopes.map { $0.path }).map { candidates[Int($0)] }
    }

    var contentSearchEnabled: Bool {
        get { defaults.bool(forKey: Self.contentSearchKey) }
        set { defaults.set(newValue, forKey: Self.contentSearchKey) }
    }

    static func predicate(for term: String, includeContent: Bool) -> NSPredicate {
        let contains = "%K CONTAINS[cd] %@"
        let name = NSPredicate(format: contains, NSMetadataItemFSNameKey, term)
        guard includeContent else { return name }
        let body = NSPredicate(format: contains, kMDItemTextContent as String, term)
        return NSCompoundPredicate(orPredicateWithSubpredicates: [name, body])
    }

    private var opened: [String: Date] {
        defaults.dictionary(forKey: Self.recentKey) as? [String: Date] ?? [:]
    }

    private func visible(_ url: URL, in folders: [URL]) -> Bool {
        !url.pathComponents.contains { $0.hasPrefix(".") } && folders.contains {
            url.pathComponents.starts(with: $0.standardizedFileURL.pathComponents)
        }
    }

    func recordOpen(_ url: URL, at date: Date = Date()) {
        let url = url.standardizedFileURL
        guard visible(url, in: scopes), FoundFile(recentURL: url, date: date) != nil else { return }
        var dates = opened
        dates[url.path] = date
        let latest = dates.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(Self.recentLimit)
        defaults.set(Dictionary(uniqueKeysWithValues: latest.map { ($0.key, $0.value) }), forKey: Self.recentKey)
    }

    func recents(_ indexed: [FoundFile], opened: [String: Date]) -> [FoundFile] {
        let folders = scopes
        var files = [URL: FoundFile]()
        for (path, date) in opened {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            if visible(url, in: folders) { files[url] = FoundFile(recentURL: url, date: date) }
        }
        for item in indexed {
            let url = item.url.standardizedFileURL
            guard visible(url, in: folders), let date = item.lastUsed, date > (files[url]?.lastUsed ?? .distantPast),
                  let current = FoundFile(recentURL: url, date: date) else { continue }
            files[url] = current
        }
        return Array(allowed(Array(files.values)).sorted {
            if $0.lastUsed == $1.lastUsed { return $0.url.path < $1.url.path }
            return ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast)
        }.prefix(Self.recentLimit))
    }

    private func finishRecents(_ indexed: [FoundFile], request: NSMetadataQuery, emptyMessage: String, completion: @escaping ([FoundFile], String?) -> Void) {
        let snapshot = opened
        recentQueue.async { [weak self] in
            guard let self else { return }
            let files = self.recents(indexed, opened: snapshot)
            DispatchQueue.main.async {
                guard self.query === request else { return }
                self.cancel()
                completion(files, files.isEmpty ? emptyMessage : nil)
            }
        }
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
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        gather(term, includeContent: contentSearchEnabled, supplemental: nil, completion: completion)
    }

    private func gather(_ term: String, includeContent: Bool, supplemental: [FoundFile]?, completion: @escaping ([FoundFile], String?) -> Void) {
        cancel()
        let recent = term.isEmpty
        let folders = scopes
        guard !folders.isEmpty else { completion([], "Choose a search folder in Settings."); return }
        let request = NSMetadataQuery()
        request.searchScopes = folders
        if recent {
            request.predicate = NSPredicate(format: "%K > %@ AND %K == %@", kMDItemLastUsedDate as String, Date.distantPast as NSDate, kMDItemContentTypeTree as String, UTType.data.identifier)
            request.sortDescriptors = [NSSortDescriptor(key: kMDItemLastUsedDate as String, ascending: false)]
        } else {
            request.predicate = Self.predicate(for: term, includeContent: includeContent)
            request.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSNameKey, ascending: true)]
        }
        query = request
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: request, queue: .main) { [weak self, weak request] _ in
            guard let self, let request, self.query === request else { return }
            request.disableUpdates()
            self.readCandidates(request) { candidates in
                if recent {
                    self.finishRecents(candidates, request: request, emptyMessage: "No recently used files", completion: completion)
                    return
                }
                if includeContent && request.resultCount > Self.candidateLimit {
                    self.gather(term, includeContent: false, supplemental: candidates, completion: completion)
                    return
                }
                var combined = candidates
                if let supplemental {
                    let names = Set(candidates.map(\.url))
                    combined += supplemental.filter { !names.contains($0.url) }
                }
                self.finishMatches(combined, term: term, request: request, emptyMessage: "No matching files in Spotlight", completion: completion)
            }
        }
        let work = DispatchWorkItem { [weak self, weak request] in
            guard let self, let request, self.query === request else { return }
            if !request.start() {
                if recent { self.finishRecents([], request: request, emptyMessage: "Spotlight search is unavailable", completion: completion) }
                else {
                    self.finishMatches(supplemental ?? [], term: term, request: request, emptyMessage: "Spotlight search is unavailable", completion: completion)
                }
            }
        }
        pending = work
        if supplemental == nil { DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounce, execute: work) }
        else { DispatchQueue.main.async(execute: work) }
    }

    private func readCandidates(_ request: NSMetadataQuery, offset: Int = 0, accepted: [FoundFile] = [], completion: @escaping ([FoundFile]) -> Void) {
        let end = min(request.resultCount, offset + Self.candidateLimit)
        let batch = (offset..<end).compactMap { index in
            (request.result(at: index) as? NSMetadataItem).flatMap(FoundFile.init)
        }
        recentQueue.async { [weak self] in
            guard let self else { return }
            let files = accepted + self.allowed(batch)
            DispatchQueue.main.async {
                guard self.query === request else { return }
                if end < request.resultCount && files.count < Self.candidateLimit {
                    self.readCandidates(request, offset: end, accepted: files, completion: completion)
                } else {
                    completion(Array(files.prefix(Self.candidateLimit)))
                }
            }
        }
    }

    private func finishMatches(_ candidates: [FoundFile], term: String, request: NSMetadataQuery, emptyMessage: String, completion: @escaping ([FoundFile], String?) -> Void) {
        recentQueue.async { [weak self] in
            guard let self else { return }
            let files = Self.ranked(candidates, term: term)
            DispatchQueue.main.async {
                guard self.query === request else { return }
                self.cancel()
                completion(files, files.isEmpty ? emptyMessage : nil)
            }
        }
    }

    private static func ranked(_ candidates: [FoundFile], term: String) -> [FoundFile] {
        rankFilePaths(paths: candidates.map { $0.url.path }, query: term).map { candidates[Int($0)] }
    }

    deinit { cancel() }
}
