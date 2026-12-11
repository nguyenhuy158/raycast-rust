import Foundation

enum FavoriteID: Hashable, Codable {
    case quicklinkTransfer(String), application(String), window(String), system(String), quicklink(String, String, URL?), savedQuicklink(UUID), snippet(UUID)
    case quickAI, settings, createNote, createDailyNote, searchNotes, sequence(String)
    case createCalendarEvent, mySchedule, searchFiles, switchWindows, searchMenuItems, emojiPicker, clipboardHistory, searchQuicklinks, createQuicklink, createSnippet, importSnippets, exportSnippets, searchSnippets, focus, notes
}

struct Favorites {
    static let shortcut = "f"
    static let title = "Favorites"
    static let addTitle = "Add to Favorites"
    static let removeTitle = "Remove from Favorites"
    static let rootKey = "launcherFavorites"
    private let defaultsKey: String
    private let defaults: UserDefaults
    private(set) var ids: [FavoriteID]

    init(defaults: UserDefaults = .standard, key: String = Self.rootKey) {
        self.defaults = defaults
        defaultsKey = key
        ids = defaults.data(forKey: key).flatMap {
            try? PropertyListDecoder().decode([FavoriteID].self, from: $0)
        } ?? []
    }

    mutating func toggle(_ id: FavoriteID) throws {
        let next = ids.contains(id) ? ids.filter { $0 != id } : ids + [id]
        defaults.set(try PropertyListEncoder().encode(next), forKey: defaultsKey)
        ids = next
    }

    func grouped<Result>(_ results: [Result], identity: (Result) -> FavoriteID?) -> (favorites: [Result], other: [Result]) {
        return Self.grouped(results, ordered: ids, identity: identity)
    }

    static func grouped<Result>(_ results: [Result], ordered ids: [FavoriteID], identity: (Result) -> FavoriteID?) -> (favorites: [Result], other: [Result]) {
        guard !ids.isEmpty else { return ([], results) }
        let wanted = Set(ids)
        var selected = [FavoriteID: Result]()
        var other: [Result] = []
        for result in results {
            if let id = identity(result), wanted.contains(id) {
                selected[id] = result
            } else {
                other.append(result)
            }
        }
        return (ids.compactMap { selected[$0] }, other)
    }
}

struct RootSuggestions {
    static let title = "Suggestions"
    private static let key = "rootCommandUses"
    private static let historyLimit = 32
    private static let suggestionLimit = 5
    private static let initial: [FavoriteID] = [.clipboardHistory, .searchFiles, .emojiPicker, .createQuicklink, .searchSnippets]
    private let defaults: UserDefaults
    private var recent: [FavoriteID]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recent = defaults.data(forKey: Self.key).flatMap {
            try? PropertyListDecoder().decode([FavoriteID].self, from: $0)
        } ?? []
    }

    mutating func record(_ id: FavoriteID) {
        switch id {
        case .quicklink, .snippet: return
        default: break
        }
        recent = [id] + recent.prefix(Self.historyLimit - 1)
        if let data = try? PropertyListEncoder().encode(recent) { defaults.set(data, forKey: Self.key) }
    }

    func ranked(excluding pinned: [FavoriteID], available: (FavoriteID) -> Bool) -> [FavoriteID] {
        let counts = Dictionary(recent.map { ($0, 1) }, uniquingKeysWith: +)
        var seen = Set(pinned)
        let ranked = recent.filter { seen.insert($0).inserted }.sorted { counts[$0, default: 0] > counts[$1, default: 0] }
        let candidates = ranked + Self.initial.filter { seen.insert($0).inserted }
        return Array(candidates.filter(available).prefix(Self.suggestionLimit))
    }
}
