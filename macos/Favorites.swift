import Foundation

enum FavoriteID: Hashable, Codable {
    case quicklinkTransfer(String), application(String), window(String), system(String), quicklink(String, String, URL?), savedQuicklink(UUID), snippet(UUID)
    case quickAI, settings, createNote, createDailyNote, searchNotes, sequence(String)
    case createCalendarEvent, mySchedule, searchFiles, emojiPicker, clipboardHistory, searchQuicklinks, createQuicklink, createSnippet, importSnippets, exportSnippets, searchSnippets, focus, notes
}

struct Favorites {
    static let shortcut = "f"
    static let title = "Favorites"
    static let addTitle = "Add to Favorites"
    static let removeTitle = "Remove from Favorites"
    private static let defaultsKey = "launcherFavorites"
    private let defaults: UserDefaults
    private(set) var ids: [FavoriteID]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ids = defaults.data(forKey: Self.defaultsKey).flatMap {
            try? PropertyListDecoder().decode([FavoriteID].self, from: $0)
        } ?? []
    }

    mutating func toggle(_ id: FavoriteID) throws {
        let next = ids.contains(id) ? ids.filter { $0 != id } : ids + [id]
        defaults.set(try PropertyListEncoder().encode(next), forKey: Self.defaultsKey)
        ids = next
    }

    func grouped<Result>(_ results: [Result], identity: (Result) -> FavoriteID?) -> (favorites: [Result], other: [Result]) {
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
