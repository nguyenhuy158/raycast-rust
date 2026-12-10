import Foundation

struct NoteDocument {
    static let untitled = "Untitled Note"
    let url: URL
    let title: String
    let text: String
    let pinnedAt: Date?
    let modified: Date

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) || text.localizedStandardContains(query)
    }

    static func title(for text: String) -> String {
        let first = text.prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
        let heading = first.prefix { $0 == "#" }
        if (1...6).contains(heading.count), first.dropFirst(heading.count).first == " " {
            let title = first.dropFirst(heading.count).trimmingCharacters(in: .whitespaces)
            if !title.isEmpty { return title }
        }
        return first.isEmpty ? untitled : first
    }
}

struct NoteLibrary {
    private static let folder = "Notes"
    private static let pinExtension = "pin"
    private static let selection = "Current"
    private static let fileExtension = "md"
    private static let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
    let legacy: URL
    private var directory: URL { legacy.deletingLastPathComponent().appendingPathComponent(Self.folder, isDirectory: true) }
    private var marker: URL { directory.appendingPathComponent(Self.selection) }
    private static let dailyIdentifier = #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#
    private func validID(_ id: String) -> Bool {
        UUID(uuidString: id) != nil || id.range(of: Self.dailyIdentifier, options: .regularExpression) == id.startIndex..<id.endIndex
    }
    private func file(_ id: String) -> URL { directory.appendingPathComponent(id).appendingPathExtension(Self.fileExtension) }

    func lastOpened() throws -> URL {
        do {
            let value = try String(contentsOf: marker, encoding: .utf8)
            if validID(value), FileManager.default.fileExists(atPath: file(value).path) { return file(value) }
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { }
        return legacy
    }

    func remember(_ url: URL) throws {
        if url == legacy {
            do { try FileManager.default.removeItem(at: marker) }
            catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError { }
        } else {
            try url.deletingPathExtension().lastPathComponent.write(to: marker, atomically: true, encoding: .utf8)
        }
    }

    func read(_ url: URL) throws -> String {
        do { return try String(contentsOf: url, encoding: .utf8) }
        catch let error as NSError where url == legacy && error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return "" }
    }

    func save(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: Self.permissions)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func create() throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: Self.permissions)
        let url = file(UUID().uuidString)
        try Data().write(to: url, options: .withoutOverwriting)
        return url
    }

    func daily(on day: Date, timeZone: TimeZone = .current, locale: Locale = .current) throws -> (url: URL, created: Bool) {
        let key = ISO8601DateFormatter()
        key.formatOptions = [.withFullDate]
        key.timeZone = timeZone
        let url = file(key.string(from: day))
        let manager = FileManager.default
        func existing() throws -> (url: URL, created: Bool) {
            let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true else { throw CocoaError(.fileReadInvalidFileName) }
            return (url, false)
        }
        if manager.fileExists(atPath: url.path) { return try existing() }
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: Self.permissions)
        let heading = DateFormatter()
        heading.locale = locale
        heading.timeZone = timeZone
        heading.dateStyle = .long
        let text = "# " + heading.string(from: day) + "\n"
        let staging = directory.appendingPathComponent(UUID().uuidString)
        try Data(text.utf8).write(to: staging, options: .withoutOverwriting)
        defer { try? manager.removeItem(at: staging) }
        do { try manager.linkItem(at: staging, to: url) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError { return try existing() }
        return (url, true)
    }

    private func pinMarker(_ url: URL) -> URL {
        directory.appendingPathComponent(url.lastPathComponent).appendingPathExtension(Self.pinExtension)
    }

    func pinnedAt(_ url: URL) throws -> Date? {
        do { return try pinMarker(url).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return nil }
    }

    func setPinned(_ pinned: Bool, for url: URL) throws {
        if pinned {
            guard try pinnedAt(url) == nil else { return }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: Self.permissions)
            try Data().write(to: pinMarker(url), options: .withoutOverwriting)
        } else {
            do { try FileManager.default.removeItem(at: pinMarker(url)) }
            catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError { }
        }
    }

    private func pinDates(in entries: [URL]) throws -> [URL: Date] {
        var dates: [URL: Date] = [:]
        for marker in entries where marker.pathExtension == Self.pinExtension {
            let name = marker.deletingPathExtension()
            let url: URL
            if name.lastPathComponent == legacy.lastPathComponent { url = legacy }
            else if name.pathExtension == Self.fileExtension, validID(name.deletingPathExtension().lastPathComponent) { url = name }
            else { continue }
            dates[url] = try marker.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }
        return dates
    }

    private func entries() throws -> [URL] {
        do { return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { return [] }
    }

    func pinnedURLs() throws -> [URL] {
        try pinDates(in: entries()).filter {
            let info = try? $0.key.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return info?.isRegularFile == true && info?.isSymbolicLink != true
        }
            .sorted { $0.value == $1.value ? $0.key.path < $1.key.path : $0.value < $1.value }.map(\.key)
    }

    func documents() throws -> [NoteDocument] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        let entries = try entries()
        let pins = try pinDates(in: entries)
        var files = entries.filter { $0.pathExtension == Self.fileExtension && validID($0.deletingPathExtension().lastPathComponent) }
        if FileManager.default.fileExists(atPath: legacy.path) { files.append(legacy) }
        return try files.compactMap { url in
            let attributes = try url.resourceValues(forKeys: Set(keys))
            guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else { return nil }
            let text = try read(url)
            return NoteDocument(url: url, title: NoteDocument.title(for: text), text: text, pinnedAt: pins[url], modified: attributes.contentModificationDate ?? .distantPast)
        }.sorted {
            switch ($0.pinnedAt, $1.pinnedAt) {
            case let (a?, b?): return a == b ? $0.url.path < $1.url.path : a < b
            case (.some, nil): return true
            case (nil, .some): return false
            default: return $0.modified == $1.modified ? $0.url.path < $1.url.path : $0.modified > $1.modified
            }
        }
    }
}
