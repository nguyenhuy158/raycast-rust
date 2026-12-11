import AppKit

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
print("Snippets: date, persistence, duplicate rejection, edit and delete passed")

let pacific = TimeZone(identifier: "America/Los_Angeles")!
let spring = ISO8601DateFormatter().date(from: "2026-03-07T20:30:00Z")!
func expanded(_ body: String) -> String {
    Snippet(id: UUID(), name: "Date fixture", keyword: "", body: body).render(at: spring, timeZone: pacific)
}
precondition(expanded(#"🗓 {day format="EEEE"} {datetime offset="+1d +30m" format="yyyy-MM-dd HH:mm Z"}"#) == "🗓 Saturday 2026-03-08 13:00 -0700")
precondition(expanded(#"{time format="HH:mm" offset=-1h} {date offset="+1M -2d" format="MM-dd"}"#) == "11:30 04-05")
for template in ["{day}", "{time}", "{datetime}"] { precondition(expanded(template) != template && !expanded(template).isEmpty) }
precondition(expanded(#"{date format="MMMM d" | uppercase | percent-encode}"#) == "MARCH%207")
precondition(expanded(#"{day locale="fr-FR" offset=+1d | uppercase}"#) == "DIMANCHE")
precondition(expanded(#"{datetime format="MMM d HH:mm" | lowercase}"#) == "mar 7 12:30")
precondition(expanded(#"{time format="HH:mm" | json-stringify}"#) == #""12:30""#)
let lowercaseIdentifier = expanded("{uuid | lowercase}")
precondition(UUID(uuidString: lowercaseIdentifier) != nil && lowercaseIdentifier == lowercaseIdentifier.lowercased())
let identifiers = expanded("{uuid} {uuid}").split(separator: " ").map(String.init)
precondition(identifiers.count == 2 && identifiers[0] != identifiers[1] && identifiers.allSatisfy { UUID(uuidString: $0) != nil })
for invalid in [#"{uuid format="x"}"#, "{time offset=+ 1h}", #"{date format="MM" format="dd"}"#, "{date offset=+999999999999y}"] {
    precondition(expanded(invalid) == invalid)
}
print("Snippet weekday, time, datetime, UUID, DST calendar offsets and invalid placeholders passed")

let json = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: json) }
let records = #"[{"name":"One","text":"first","keyword":"!one"},{"name":"Two","text":"second","keyword":"!one"},{"name":"Three","text":"third"},{"name":"One","text":"first","keyword":"!one"}]"#
try Data(records.utf8).write(to: json)
func preview() throws -> SnippetImportPlan {
    let existing = library.items.map { TransferSnippet(name: $0.name, text: $0.body, keyword: $0.keyword.isEmpty ? nil : $0.keyword) }
    return try previewSnippetFile(path: json.path, existing: existing)
}
let importPlan = try preview()
precondition(importPlan.additions.count == 3 && importPlan.occupiedKeywords == 1 && importPlan.duplicates == 1)
let original = library.items
try library.applyImport(importPlan, to: original)
let retried = try preview()
precondition(retried.additions.isEmpty && retried.duplicates == 4)
let reopened = SnippetLibrary(defaults)
precondition(reopened.items == library.items && reopened.items.first { $0.name == "Two" }?.keyword == "")
do {
    try library.applyImport(importPlan, to: original)
    fatalError("Accepted a stale preview")
} catch SnippetLibrary.Failure.changed {}
try Data(#"[{"name":"OK","text":"valid"},{"name":"Missing text"}]"#.utf8).write(to: json)
do {
    _ = try preview()
    fatalError("Accepted partial input")
} catch SnippetImportError.Format {}
precondition(library.items == reopened.items)
print("Snippet JSON import, keyword collisions, retry, relaunch, invalid file and stale preview passed")

try library.save(stamp)
let exportRows = try library.exportSnapshot()
try SnippetLibrary.export(exportRows, to: json)
let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as! [[String: String]]
precondition(raw == exportRows.map { row in
    var result = ["name": row.name, "text": row.body]
    if !row.keyword.isEmpty { result["keyword"] = row.keyword }
    return result
})
let restored = try previewSnippetFile(path: json.path, existing: [])
precondition(restored.additions == exportRows.map(\.transfer))
try SnippetLibrary.export([], to: json)
let empty = try previewSnippetFile(path: json.path, existing: [])
precondition(empty.additions.isEmpty)
print("Snippet export JSON fields, multiline content, literal placeholders and empty round trip passed")

precondition(expanded(#"{day locale="fr-FR" offset=+1d}"#) == "dimanche")
precondition(expanded(#"{time locale="en-US-u-hc-h23"}"#) == "12:30")
precondition(expanded(#"{time locale="en-US-u-hc-h23" offset=+1h}"#) == "13:30")
if #available(macOS 13, *) { precondition(expanded(#"{day locale="en-Latn-US"}"#) == "Saturday") }
let french = DateFormatter()
french.locale = Locale(identifier: "fr-FR")
french.timeZone = pacific
french.dateStyle = .medium
precondition(expanded(#"{date locale="fr-FR"}"#) == french.string(from: spring))
french.timeStyle = .short
precondition(expanded(#"{datetime locale="fr-FR"}"#) == french.string(from: spring))
for template in [#"{date locale="en_US"}"#, #"{day locale="zz-XX"}"#, #"{time locale="en-US-u-"}"#,
                 #"{date format="MMMM" locale="fr-FR"}"#, #"{date locale="fr-FR" format="MMMM"}"#,
                 #"{day locale="fr" locale="en"}"#, #"{uuid locale="en"}"#] {
    precondition(expanded(template) == template)
}
print("Snippet locale overrides, Unicode hour cycle, offsets and rejected combinations passed")

let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
let clipboardSnippet = Snippet(id: UUID(), name: "Pasteboard fixture", keyword: "", body: "Left {clipboard} / {clipboard} Right")
let copiedText = "cà phê\n{uuid}"
board.setString(copiedText, forType: .string)
var reads = 0
let rendered = clipboardSnippet.render(clipboard: {
    reads += 1
    return board.string(forType: .string)
})
precondition(reads == 1 && rendered == "Left " + copiedText + " / " + copiedText + " Right")
precondition(clipboardSnippet.copy(to: board) && board.string(forType: .string) == rendered)
board.clearContents()
precondition(clipboardSnippet.render(clipboard: { board.string(forType: .string) }) == "Left  /  Right")
board.setData(Data([1]), forType: .tiff)
precondition(clipboardSnippet.copy(to: board) && board.string(forType: .string) == "Left  /  Right")
let unsupported = "{clipboard offset=-1} {clipboard | uppercase | unknown} {date | uppercase | unknown} {future | uppercase}"
let untouched = Snippet(id: UUID(), name: "Unsupported", keyword: "", body: unsupported)
precondition(untouched.render(clipboard: { fatalError("Unexpected clipboard read") }) == unsupported)
print("Clipboard snapshot, literal text, empty/non-text removal and snapshot before copy passed")

let modifiers = Snippet(id: UUID(), name: "Format fixture", keyword: "fmt", body: "{clipboard | trim | uppercase} / {clipboard|trim|lowercase|percent-encode} / {clipboard | trim | json-stringify | raw}")
let input = "  É /\"?\n"
let expected = #"É /"? / %C3%A9%20%2F%22%3F / "É /\"?""#
board.clearContents()
board.setString(input, forType: .string)
precondition(modifiers.copy(to: board) && board.string(forType: .string) == expected)
board.clearContents()
precondition(modifiers.copy(to: board) && board.string(forType: .string) == " /  / ")
print("Clipboard text modifiers, chaining, Unicode encoding and copy invocation passed")

let historyArchive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: historyArchive) }
let history = ClipboardHistory(board: board, archive: historyArchive, defaults: defaults, foreground: { "example.fixture" })
let offsetSnippet = Snippet(id: UUID(), name: "History fixture", keyword: "!h", body: "{clipboard} / {clipboard offset=0} / {clipboard offset=1 | uppercase} / {clipboard offset=2} / {clipboard offset=3}")
history.setRecording(true)
for value in ["old pin", "previous"] {
    board.clearContents()
    board.setString(value, forType: .string)
    history.capture()
}
try history.togglePin(history.entries.last!.id)
board.clearContents()
board.setString("pending", forType: .string)
var snapshots = 0
precondition(offsetSnippet.copy(to: board, history: {
    snapshots += 1
    return history.snippetHistory()
}))
precondition(board.string(forType: .string) == "pending / pending / PREVIOUS / old pin / " && snapshots == 1)
board.clearContents()
board.setString("file:///tmp/history-fixture", forType: .fileURL)
let snapshot = history.snippetHistory()
precondition(snapshot(0) == nil && snapshot(1) == "pending")
board.clearContents()
board.setString("previous", forType: .string)
let reordered = history.snippetHistory()
precondition(reordered(0) == "previous" && reordered(1) == nil && reordered(2) == "pending")
precondition(snapshot(1) == "pending")
let concealed = NSPasteboardItem()
concealed.setString("excluded fixture", forType: .string)
concealed.setString("", forType: .init("org.nspasteboard.ConcealedType"))
board.clearContents()
board.writeObjects([concealed])
precondition(history.snippetHistory()(0) == "previous")
board.clearContents()
board.setString("previous", forType: .string)
history.setRecording(false)
precondition(offsetSnippet.copy(to: board, history: history.snippetHistory))
precondition(board.string(forType: .string) == "previous /  /  /  / ")
for invalid in ["{date offset=1}", "{clipboard offset=+1d}", "{clipboard offset=1 offset=2}", "{clipboard offset=-1}"] {
    precondition(expanded(invalid) == invalid)
}
print("Offsets use chronological captured entries across pins, non-text and recopies, with one snapshot and recording opt-in")

func referenceFixture(_ name: String, _ text: String) -> Snippet {
    Snippet(id: UUID(), name: name, keyword: "", body: text)
}
let signature = referenceFixture("Chữ ký", #"{day format="EEEE"} {clipboard}"#)
let greeting = referenceFixture("Greeting", #"Hi {snippet name="Chữ ký" | uppercase} / {clipboard}"#)
var clipboardReads = 0
let referenceOutput = greeting.render(at: spring, timeZone: pacific, references: [signature]) {
    clipboardReads += 1
    return "coffee"
}
precondition(referenceOutput == "Hi SATURDAY COFFEE / coffee" && clipboardReads == 1)
let nested = referenceFixture("Nested", #"{snippet name="Chữ ký"}"#)
let indirect = referenceFixture("Indirect", #"{snippet name="Nested"}"#)
precondition(indirect.render(references: [nested, signature]) == indirect.body)
let circular = referenceFixture("Chữ ký", #"{snippet name="Greeting"}"#)
precondition(greeting.render(references: [circular, greeting], clipboard: { "x" }) == #"Hi {snippet name="Chữ ký" | uppercase} / x"#)
for invalid in [#"{snippet name="Missing"}"#, #"{snippet name="Self"}"#, #"{snippet name="Ambiguous"}"#, #"{snippet name=Demo}"#, #"{snippet name=""}"#, #"{snippet name="Demo" | unrecognized}"#] {
    let stored = referenceFixture("Self", invalid)
    let duplicates = [referenceFixture("Ambiguous", "one"), referenceFixture("Ambiguous", "two")]
    precondition(stored.render(references: [stored, signature] + duplicates) == invalid)
}
print("One-level Snippet references, modifiers, shared clipboard snapshot and unresolved placeholders passed")

let pinSuite = UUID().uuidString
let pinDefaults = UserDefaults(suiteName: pinSuite)!
defer { pinDefaults.removePersistentDomain(forName: pinSuite) }
let pins = SnippetLibrary(pinDefaults)
let alpha = Snippet(id: UUID(), name: "Alpha", keyword: "", body: "shared")
let zulu = Snippet(id: UUID(), name: "Zulu", keyword: "", body: "shared")
try pins.save(alpha)
try pins.save(zulu)
try pins.togglePin(zulu.id)
precondition(pins.matching("shared").map(\.id) == [zulu.id, alpha.id])
precondition(pins.matching("Alpha") == [alpha])
try pins.save(Snippet(id: zulu.id, name: "Zulu updated", keyword: "", body: "shared updated"))
let relaunchedPins = SnippetLibrary(pinDefaults)
precondition(relaunchedPins.matching("").first?.isPinned == true)
try relaunchedPins.togglePin(zulu.id)
precondition(relaunchedPins.matching("").map(\.id) == [alpha.id, zulu.id])
