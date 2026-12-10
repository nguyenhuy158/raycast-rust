import Foundation

struct NoteDocument {
    static let untitled = "Untitled Note"
    let url: URL
    let title: String
    let text: String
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
    private static let selection = "Current"
    private static let fileExtension = "md"
    private static let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
    let legacy: URL
    private var directory: URL { legacy.deletingLastPathComponent().appendingPathComponent(Self.folder, isDirectory: true) }
    private var marker: URL { directory.appendingPathComponent(Self.selection) }
    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString).appendingPathExtension(Self.fileExtension) }

    func lastOpened() throws -> URL {
        do {
            let value = try String(contentsOf: marker, encoding: .utf8)
            if let id = UUID(uuidString: value), FileManager.default.fileExists(atPath: file(id).path) { return file(id) }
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
        let url = file(UUID())
        try Data().write(to: url, options: .withoutOverwriting)
        return url
    }

    func documents() throws -> [NoteDocument] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        var files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
                .filter { $0.pathExtension == Self.fileExtension && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { files = [] }
        if FileManager.default.fileExists(atPath: legacy.path) { files.append(legacy) }
        return try files.compactMap { url in
            let attributes = try url.resourceValues(forKeys: Set(keys))
            guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else { return nil }
            let text = try read(url)
            return NoteDocument(url: url, title: NoteDocument.title(for: text), text: text, modified: attributes.contentModificationDate ?? .distantPast)
        }.sorted { $0.modified == $1.modified ? $0.url.path < $1.url.path : $0.modified > $1.modified }
    }
}
