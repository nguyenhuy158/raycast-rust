import Foundation

let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
var aliases = CommandAliases(defaults: defaults)
let app = FavoriteID.application("/fixture.app")
try aliases.set(" CB ", for: .clipboardHistory)
try aliases.set("cb log", for: app)
precondition(aliases.matching("C") == [.clipboardHistory, app])
precondition(aliases.matching("cB") == [.clipboardHistory, app])
precondition(aliases.matching("cbl").isEmpty && aliases.matching("").isEmpty)
precondition(CommandAliases(defaults: defaults).values[.clipboardHistory] == "cb")
do { try aliases.set("cb", for: .notes); fatalError("Duplicate accepted") } catch CommandAliases.Failure.duplicate {}
do { try aliases.set("cb!", for: app); fatalError("Invalid alias accepted") } catch CommandAliases.Failure.invalid {}
try aliases.set("c2", for: app)
try aliases.set("", for: .clipboardHistory)
precondition(CommandAliases(defaults: defaults).matching("c") == [app])
let invalid = Data("invalid fixture".utf8)
defaults.set(invalid, forKey: "launcherCommandAliases")
var damaged = CommandAliases(defaults: defaults)
do { try damaged.set("x", for: app); fatalError("Unreadable store overwritten") } catch CommandAliases.Failure.unreadable {}
precondition(defaults.data(forKey:"launcherCommandAliases") == invalid)
print("Alias prefix and exact ranking, no fuzzy matching, edit, removal, reload and protected failures passed")
