import Foundation

let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
var favorites = Favorites(defaults: defaults)
let app = FavoriteID.application("/Applications/Fixture.app")
let link = FavoriteID.quicklink("Search", "https://example.com/{query}", nil)
let sameName = FavoriteID.quicklink("Search", "https://example.org/{query}", nil)
let snippet = FavoriteID.snippet(UUID())
for id in [app, .searchFiles, link, snippet] { try favorites.toggle(id) }
var restored = Favorites(defaults: defaults)
precondition(restored.ids == [app, .searchFiles, link, snippet])
let grouped = restored.grouped([sameName, snippet, app, link, .searchFiles, app], identity: { $0 })
precondition(grouped.favorites == restored.ids && grouped.other == [sameName])
try restored.toggle(app)
precondition(Favorites(defaults: defaults).ids == [.searchFiles, link, snippet])
let missing = restored.grouped([app, sameName], identity: { $0 })
precondition(missing.favorites.isEmpty && missing.other == [app, sameName])
print("Favorites order, stable identities, reload, duplicate suppression, removal and missing items passed")
