import AppKit

let board = NSPasteboard.withUniqueName()
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: directory) }
let archive = directory.appendingPathComponent("fixture.plist")
let history = ClipboardHistory(board: board, archive: archive, foreground: { "example.fixture" })
board.setString("Synthetic sentinel", forType: .string)
let version = board.changeCount
let text = NSPasteboard.PasteboardType.string.rawValue
let html = NSPasteboard.PasteboardType.html.rawValue
let url = NSPasteboard.PasteboardType.URL.rawValue
let first = [text: Data("Heading".utf8), html: Data("<b>Heading</b>".utf8)]
let second = [text: Data("Draft".utf8), html: Data("<b>Draft</b>".utf8)]
let date = "2026-01-01T00:00:00Z"
let group = try ClipboardEntry(importedItems: [first, second], pinned: true, createdAt: date)
let sibling = try ClipboardEntry(importedTexts: ["Other"], pinned: false, createdAt: date)
let imported = try history.mergeImported([group, sibling])
precondition(imported == 2)
precondition(history.results(matching: "draft", kind: nil).map(\.id) == [group.id])
try history.rename(group.id, to: "Local name")
try history.editContent(group, texts: ["Heading", "New body\nsecond line"])
precondition(history.results(matching: "draft", kind: nil).isEmpty)
let edited = history.entries.first { $0.id == group.id }!
precondition(edited.pinned && edited.displayName == "Local name" && edited.importedCreatedAt == date)
precondition(edited.items == [first,[text: Data("New body\nsecond line".utf8)]])
precondition(history.results(matching: "second line", kind: nil).map(\.id) == [group.id])
precondition(board.changeCount == version)
let reopened = ClipboardHistory(board: board, archive: archive)
let retry = try reopened.mergeImported([group, sibling])
precondition(retry == 0 && reopened.entries.count == 2 && reopened.entries.first { $0.id == group.id } == edited)
do { try history.editContent(group, texts: ["stale", "stale"]); fatalError("Stale edit accepted") } catch {}
let plain = try ClipboardEntry(importedTexts: ["Original"], pinned: false, createdAt: date)
let rich = try ClipboardEntry(importedItems: [[text: Data("Original".utf8), html: Data("<i>Original</i>".utf8)]], pinned: true, createdAt: date)
_ = try history.mergeImported([plain])
try history.editContent(plain, texts: ["Updated"])
let upgraded = try history.mergeImported([rich, plain])
precondition(upgraded == 0 && history.entries.first { $0.id == plain.id }?.editableTexts == ["Updated"])
var preview = V1ClipboardPreview()
preview.items = [.init(text: "Original", pinned: true)]
let repeated = try preview.apply(to: history, backupDirectory: directory.appendingPathComponent("backup"))
precondition(repeated == 0 && history.entries.count == 3)
let link = try ClipboardEntry(importedItems: [[url: Data("https://example.invalid/a".utf8)]], pinned: false, createdAt: date)
_ = try history.mergeImported([link])
try history.editContent(link, texts: ["https://example.invalid/b"])
let newLink = history.entries.first { $0.id == link.id }!
precondition(newLink.kind == .link && newLink.items[0][url] == Data("https://example.invalid/b".utf8))
precondition(history.results(matching: "", kind: .link).map(\.id) == [link.id])
try history.editContent(newLink, texts: ["#abcdef"])
let color = history.entries.first { $0.id == link.id }!
precondition(color.kind == .color && color.items[0][url] == nil)
precondition(history.results(matching: "", kind: .link).isEmpty)
precondition(history.results(matching: "abc", kind: .color).map(\.id) == [link.id])
let archiveBeforeRejectedEdit = try Data(contentsOf: archive)
do {
    try history.editContent(color, texts: [String(repeating: "x", count: ClipboardEntry.maxBytes + 1)])
    fatalError("Oversized edit accepted")
} catch ClipboardHistory.EditError.tooLarge {}
let archiveAfterRejectedEdit = try Data(contentsOf: archive)
precondition(archiveAfterRejectedEdit == archiveBeforeRejectedEdit)
let detail = ClipboardDetail()
detail.show(newLink)
detail.show(color)
func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
precondition(views(detail).compactMap { $0 as? NSTextField }.contains { $0.stringValue == "#abcdef" })
precondition(history.restore(edited) && ClipboardEntry(board: board)?.editableTexts == ["Heading", "New body\nsecond line"])
