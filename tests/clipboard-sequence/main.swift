import AppKit

let board = NSPasteboard.withUniqueName()
let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer {
    board.releaseGlobally()
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: archive)
}
let history = ClipboardHistory(board: board, archive: archive, defaults: defaults, foreground: { "fixture.writer" })
var now = 1000.0
let sequence = ClipboardSequence(defaults: defaults, clock: { now })

func copy(_ items: [NSPasteboardItem]) {
    board.clearContents()
    precondition(board.writeObjects(items))
    history.capture()
}

func text(_ value: String) -> NSPasteboardItem {
    let item = NSPasteboardItem()
    item.setString(value, forType: .string)
    return item
}

var deliveries = 0
func paste() -> Bool { sequence.paste(from: history) { deliveries += 1 } }
precondition(sequence.timeout == .standard && sequence.appendNewline && !paste())
copy([text("older")])
try history.togglePin(history.entries[0].id)
let rich = text("link")
let html = "<html><body><a href='https://example.org'>link</a></body></html>"
let rtf = Data(#"{\rtf1\ansi\b link}"#.utf8)
rich.setString("https://example.org", forType: .URL)
rich.setString(html, forType: .html)
rich.setData(rtf, forType: .rtf)
copy([text("group start"), rich])
precondition(history.entries.first?.label == "older")
precondition(paste() && board.pasteboardItems?.count == 2)
let items = board.pasteboardItems!
precondition(items[0].string(forType: .string) == "group start")
precondition(items[1].string(forType: .URL) == "https://example.org")
precondition(items[1].string(forType: .string) == "link\n")
precondition(items[1].string(forType: .html) == html.replacingOccurrences(of: "</body>", with: "<br></body>"))
let styled = NSAttributedString(rtf: items[1].data(forType: .rtf)!, documentAttributes: nil)!
precondition(styled.string.hasPrefix("link") && styled.string.count == 5)
precondition(history.entries.last?.items.last?[NSPasteboard.PasteboardType.rtf.rawValue] == rtf)
precondition(paste() && board.string(forType: .string) == "older\n")
precondition(!paste() && deliveries == 2)
sequence.reset()
sequence.appendNewline = false
precondition(paste() && board.pasteboardItems?.last?.string(forType: .string) == "link")
for timeout in ClipboardSequence.Timeout.allCases {
    sequence.timeout = timeout
    now += Double(timeout.rawValue)
    precondition(paste() && board.pasteboardItems?.count == 2)
}
copy([text("new")])
precondition(paste() && board.string(forType: .string) == "new")
try history.remove(history.entries.first { $0.label == "group start" }!.id)
precondition(paste() && board.string(forType: .string) == "older")
let reopened = ClipboardSequence(defaults: defaults)
precondition(!reopened.appendNewline && reopened.timeout == .long)
let file = text("fixture")
file.setString("file:///tmp/fixture", forType: .fileURL)
sequence.appendNewline = true
copy([file])
precondition(paste() && board.string(forType: .string) == "fixture")
let markup = "<html><body>café 🚲</body></html>"
for encoding in [String.Encoding.utf8, .utf16] {
    let doc = NSPasteboardItem()
    doc.setData(markup.data(using: encoding)!, forType: .html)
    copy([doc])
    precondition(paste())
    let updated = String(data: board.data(forType: .html)!, encoding: encoding)
    precondition(updated == markup.replacingOccurrences(of: "</body>", with: "<br></body>"))
}
print("Private pasteboard sequence, grouped formats, pins, resets, timeout and persisted settings passed")
