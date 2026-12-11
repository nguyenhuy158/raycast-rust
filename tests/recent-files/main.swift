import AppKit

let manager = FileManager.default
let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
let scope = directory.appendingPathComponent("Scope", isDirectory: true)
try manager.createDirectory(at: scope, withIntermediateDirectories: true)
defer { try? manager.removeItem(at: directory) }
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
func create(_ parent: URL, _ name: String) throws -> URL {
    let url = parent.appendingPathComponent(name)
    try Data().write(to: url)
    return url
}
func results(_ search: FileSearch) -> [URL] {
    var found: [URL]?
    search.find("  ") { files, _ in found = files.map { $0.url.standardizedFileURL } }
    let deadline = Date().addingTimeInterval(8)
    while found == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    guard let found else { fatalError("Recent Spotlight query failed to complete") }
    return found
}
let first = try create(scope, "First.txt")
let second = try create(scope, "Second.txt")
let removed = try create(scope, "Removed.txt")
let hidden = try create(scope, ".Hidden")
let outside = try create(directory, "Outside.txt")
let search = FileSearch(scopes: [scope], defaults: defaults)
let past = Date(timeIntervalSince1970: 100)
let later = past.addingTimeInterval(1)
search.recordOpen(first, at: past)
search.recordOpen(second, at: later)
search.recordOpen(outside)
search.recordOpen(hidden)
search.recordOpen(scope)
search.recordOpen(removed)
try manager.removeItem(at: removed)
let indexOnly = try create(scope, "Indexed.txt")
let indexed = FoundFile(recentURL: indexOnly, date: later)!
let duplicate = FoundFile(recentURL: second, date: past)!
let merged = search.recents([indexed, duplicate], opened: [second.path: later.addingTimeInterval(1)])
precondition(merged.map { $0.url.lastPathComponent } == ["Second.txt", "Indexed.txt"])
try manager.removeItem(at: indexOnly)
var superseded = false
search.find("outdated") { _, _ in superseded = true }
let initial = results(search)
precondition(initial == [second.standardizedFileURL, first.standardizedFileURL] && !superseded)
search.recordOpen(first)
let fresh = FileSearch(scopes: [scope], defaults: defaults)
precondition(results(fresh) == [first.standardizedFileURL, second.standardizedFileURL])
try manager.removeItem(at: first)
try manager.removeItem(at: second)
precondition(results(fresh).isEmpty)
print("Scoped native Spotlight query, latest opens, cancellation, relaunch ordering, hidden/outside/stale exclusion and empty results passed")

let external = directory.appendingPathComponent("Extra", isDirectory: true)
try manager.createDirectory(at: external, withIntermediateDirectories: false)
let extraFile = try create(external, "Extra.txt")
search.setScopes([external, external])
precondition(search.scopes.map(\.path) == [external.path])
search.recordOpen(extraFile)
let reloadedSearch = FileSearch(scopes: [scope], defaults: defaults)
precondition(reloadedSearch.scopes.map(\.path) == [external.path])
precondition(results(reloadedSearch) == [extraFile.standardizedFileURL])
reloadedSearch.setScopes([])
precondition(results(reloadedSearch).isEmpty)
let emptyScopesReload = FileSearch(scopes: [scope], defaults: defaults)
precondition(emptyScopesReload.scopes.isEmpty)
emptyScopesReload.resetScopes()
precondition(emptyScopesReload.scopes == [scope])
precondition(!results(emptyScopesReload).contains(extraFile.standardizedFileURL))

let ignored = try create(scope, "Ignored.log")
let retained = try create(scope, "Retained.log")
let rule = scope.appendingPathComponent(".rayignore")
try "*.log\n!Retained.log".write(to: rule, atomically: true, encoding: .utf8)
let filtered = FileSearch(scopes: [scope], defaults: UserDefaults(suiteName: UUID().uuidString)!)
filtered.recordOpen(ignored)
filtered.recordOpen(retained)
precondition(filtered.usesIgnoreFiles && results(filtered) == [retained.standardizedFileURL])
filtered.usesIgnoreFiles = false
precondition(Set(results(filtered)) == Set([ignored, retained].map(\.standardizedFileURL)))
filtered.usesIgnoreFiles = true
try "Retained.log".write(to: rule, atomically: true, encoding: .utf8)
precondition(results(filtered) == [ignored.standardizedFileURL])


let project = scope.appendingPathComponent("Project", isDirectory: true)
let nested = project.appendingPathComponent("Sources", isDirectory: true)
let archive = project.appendingPathComponent("Archive", isDirectory: true)
let info = project.appendingPathComponent(".git/info", isDirectory: true)
for directory in [nested, archive, info] {
    try manager.createDirectory(at: directory, withIntermediateDirectories: true)
}
try "*.bak\nArchive/".write(to: project.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
try "ignored.txt".write(to: project.appendingPathComponent(".ignore"), atomically: true, encoding: .utf8)
try "!keep.bak".write(to: nested.appendingPathComponent(".rayignore"), atomically: true, encoding: .utf8)
try "local.txt".write(to: info.appendingPathComponent("exclude"), atomically: true, encoding: .utf8)
let inputs = try [(nested, "keep.bak"), (project, "skip.bak"), (nested, "ignored.txt"), (archive, "keep.bak"), (nested, "local.txt")].map(create)
precondition(allowedFileIndices(paths: inputs.map(\.path), scopes: [scope.path]) == [0])
