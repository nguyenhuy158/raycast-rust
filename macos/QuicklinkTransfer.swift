import AppKit
import UniformTypeIdentifiers

enum QuicklinkTransfer: String, CaseIterable {
    case importLinks = "Import Quicklinks"
    case exportLinks = "Export Quicklinks"

    static let category = "Quicklinks"

    private struct Record: Codable, Equatable {
        private enum CodingKeys: String, CodingKey { case name, link, iconName, openWith, tags }

        private struct Field: CodingKey {
            let stringValue: String
            init?(stringValue: String) { self.stringValue = stringValue }
            var intValue: Int? { nil }
            init?(intValue: Int) { return nil }
        }

        let name: String
        let link: String
        let iconName: String?
        let openWith: String?
        let tags: [String]?

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Field.self)
            guard fields.allKeys.allSatisfy({ CodingKeys(rawValue: $0.stringValue) != nil }) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                    debugDescription: "Quicklink contains unsupported fields."))
            }
            let values = try decoder.container(keyedBy: CodingKeys.self)
            name = try values.decode(String.self, forKey: .name)
            link = try values.decode(String.self, forKey: .link)
            iconName = try values.decodeIfPresent(String.self, forKey: .iconName)
            openWith = try values.decodeIfPresent(String.self, forKey: .openWith)
            let clean = Quicklink.normalizedTags(try values.decodeIfPresent([String].self, forKey: .tags) ?? [])
            tags = clean.isEmpty ? nil : clean
        }

        init(_ entry: Quicklink) {
            name = entry.name
            link = entry.target.hasPrefix("/") || entry.target.hasPrefix("~/") ? entry.target
                : entry.target.replacingOccurrences(of: Quicklink.placeholder, with: QuicklinkTransfer.raycastQuery)
            tags = entry.tags
            iconName = entry.iconName
            openWith = entry.openWith ?? entry.application?.deletingPathExtension().lastPathComponent
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.name == rhs.name && lhs.link == rhs.link && lhs.iconName == rhs.iconName &&
                lhs.openWith == rhs.openWith && Set((lhs.tags ?? []).map { $0.lowercased() }) == Set((rhs.tags ?? []).map { $0.lowercased() })
        }

        var entry: Quicklink { Quicklink(name: name, target: link, application: nil, iconName: iconName, openWith: openWith, tags: tags) }
    }

    struct Merge {
        let links: [Quicklink]
        let added: Int
        let duplicates: Int
        let conflicts: Int
        var summary: String { "Added \(added) · Duplicates \(duplicates) · Name conflicts \(conflicts)" }
    }

    private static let raycastQuery = #"{argument name="query"}"#
    private static let exportFilename = "Quicklinks.json"
    private static let validationInput = "sample"

    static func decode(_ data: Data) throws -> [Quicklink] {
        let records = try JSONDecoder().decode([Record].self, from: data)
        return try records.enumerated().map { offset, row in
            guard !row.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  row.openWith?.isEmpty != true,
                  !((row.link.hasPrefix("/") || row.link.hasPrefix("~/")) && row.link.contains("{")),
                  row.entry.destination(query: validationInput) != nil else {
                throw TransferError.invalidRow(offset + 1)
            }
            return row.entry
        }
    }

    static func merge(_ imported: [Quicklink], existing: [Quicklink], builtIns: [Quicklink]) -> Merge {
        var names = Dictionary(grouping: (existing + builtIns).map(Record.init), by: \.name)
        var next = existing
        var duplicates = 0
        var conflicts = 0
        for link in imported {
            let row = Record(link)
            if let matches = names[row.name] {
                if matches.contains(row) { duplicates += 1 } else { conflicts += 1 }
            } else {
                names[row.name] = [row]
                var saved = link
                saved.identity = .unique(UUID())
                next.append(saved)
            }
        }
        return Merge(links: next, added: next.count - existing.count, duplicates: duplicates, conflicts: conflicts)
    }

    static func export(_ links: [Quicklink], to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(links.map(Record.init)).write(to: file, options: .atomic)
    }

    func selectFile(in window: NSWindow, completion: @escaping (URL?) -> Void) {
        let panel: NSSavePanel
        switch self {
        case .importLinks:
            let open = NSOpenPanel()
            open.canChooseDirectories = false
            open.allowsMultipleSelection = false
            panel = open
        case .exportLinks:
            panel = NSSavePanel()
            panel.nameFieldStringValue = Self.exportFilename
        }
        panel.allowedContentTypes = [.json]
        panel.title = rawValue
        panel.beginSheetModal(for: window) { response in completion(response == .OK ? panel.url : nil) }
    }

    private enum TransferError: LocalizedError {
        case invalidRow(Int)
        var errorDescription: String? {
            switch self {
            case .invalidRow(let number): return "Quicklink \(number) has an empty name, invalid link or unsupported template."
            }
        }
    }
}
