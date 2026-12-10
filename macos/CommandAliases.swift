import Foundation

struct CommandAliases {
    private static let storageKey = "launcherCommandAliases"
    private static let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789 ")
    private let defaults: UserDefaults
    private let readable: Bool
    private(set) var values: [FavoriteID: String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: Self.storageKey)
        let saved = data.flatMap { try? PropertyListDecoder().decode([FavoriteID: String].self, from: $0) }
        values = saved ?? [:]
        readable = data == nil || saved != nil
    }

    mutating func set(_ input: String, for id: FavoriteID) throws {
        guard readable else { throw Failure.unreadable }
        let alias = input.trimmingCharacters(in: CharacterSet(charactersIn: " ")).lowercased()
        guard alias.unicodeScalars.allSatisfy(Self.allowed.contains) else { throw Failure.invalid }
        guard !values.contains(where: { $0.key != id && $0.value == alias }) else { throw Failure.duplicate }
        var next = values
        next[id] = alias.isEmpty ? nil : alias
        defaults.set(try PropertyListEncoder().encode(next), forKey: Self.storageKey)
        values = next
    }

    func matching(_ input: String) -> [FavoriteID] {
        guard !input.isEmpty else { return [] }
        let prefix = input.lowercased()
        return values.filter { $0.value.hasPrefix(prefix) }.sorted { $0.value < $1.value }.map(\.key)
    }

    enum Failure: LocalizedError {
        case unreadable, invalid, duplicate
        var errorDescription: String? {
            switch self {
            case .unreadable: return "Saved command aliases could not be read."
            case .invalid: return "Use letters a–z, numbers and spaces."
            case .duplicate: return "Another command already uses this alias."
            }
        }
    }
}
