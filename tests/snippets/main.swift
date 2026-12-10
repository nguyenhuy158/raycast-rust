import Foundation

let fixture = "snippets-tests." + UUID().uuidString
let defaults = UserDefaults(suiteName: fixture)!
defer { defaults.removePersistentDomain(forName: fixture) }
let library = SnippetLibrary(defaults)
let stamp = Snippet(id: UUID(), name: "Date prefix", keyword: "td", body: Snippet.dateExample)
try library.save(stamp)
let when = ISO8601DateFormatter().date(from: "2026-01-20T18:00:00Z")!
let vietnam = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
precondition(stamp.render(at: when, timeZone: vietnam) == "20260121_")
precondition(stamp.render(at: when, timeZone: TimeZone(secondsFromGMT: 0)!) == "20260120_")
precondition(stamp.matchesSuffix("🚀 td") && stamp.matchesSuffix("td") && !stamp.matchesSuffix("wordtd"))
precondition(!stamp.matchesSuffix("tdx"))
precondition(stamp.matches("prefix") && stamp.matches("yyyyMMdd") && stamp.matches("td"))
precondition(SnippetLibrary(defaults).items == [stamp])
let multiline = Snippet(id: UUID(), name: "Reply", keyword: "!hi", body: "Hello\nWorld")
try library.save(multiline)
do {
    try library.save(Snippet(id: UUID(), name: "Duplicate", keyword: "td", body: "no"))
    fatalError("Duplicate keyword accepted")
} catch SnippetLibrary.Failure.duplicate {}
try library.save(Snippet(id: multiline.id, name: "Greeting", keyword: "", body: multiline.body))
precondition(library.items.count == 2)
try library.remove(stamp.id)
precondition(SnippetLibrary(defaults).items.map(\.body) == ["Hello\nWorld"])
precondition(!defaults.bool(forKey: SnippetLibrary.expansionKey))
print("Snippets: date, keyword boundaries, persistence, duplicate rejection, edit and delete passed")
