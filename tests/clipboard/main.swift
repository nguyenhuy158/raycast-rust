import AppKit

let board = NSPasteboard.withUniqueName()
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let archive = directory.appendingPathComponent("pinned.plist")
defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: directory) }
let history = ClipboardHistory(board: board, archive: archive, foreground: { "example.clipboard.fixture" })
func copy(_ item: NSPasteboardItem) {
    board.clearContents()
    precondition(board.writeObjects([item]))
    history.capture()
}
let text = NSPasteboardItem()
text.setString("Older sample", forType: .string)
copy(text)
let url = NSPasteboardItem()
url.setString("https://example.com", forType: .URL)
copy(url)
let file = NSPasteboardItem()
file.setString("file:///tmp/test-file", forType: .fileURL)
copy(file)
let image = NSPasteboardItem()
let representation = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4, bitsPerPixel: 32)!
let png = representation.representation(using: .png, properties: [:])!
image.setData(png, forType: .png)
copy(image)
precondition(history.entries.count == 4)
let firstImage = history.entries[0]
try history.togglePin(firstImage.id)
let loaded = ClipboardHistory(board: board, archive: archive)
precondition(loaded.entries.count == 1 && loaded.entries[0].pinned)
precondition(loaded.restore(loaded.entries[0]) && board.data(forType: .png) == png)
for entry in history.entries.dropFirst() {
    precondition(history.restore(entry))
    for (key, data) in entry.items[0] { precondition(board.data(forType: .init(key)) == data) }
}
let concealed = NSPasteboardItem()
concealed.setString("fixture", forType: .string)
concealed.setString("", forType: .init("org.nspasteboard.ConcealedType"))
copy(concealed)
precondition(history.entries.count == 4)
try loaded.rename(firstImage.id, to: "  Diagram  ")
let renamed = ClipboardHistory(board: board, archive: archive).entries[0]
precondition(renamed.matches("diagram", kind: .image) && !renamed.matches("diagram", kind: .file))
precondition(renamed.matches("image", kind: nil) && renamed.items == firstImage.items)
precondition(history.entries.map(\.kind) == [.image, .file, .link, .text])
for (value, kind) in [("user@example.com", ClipboardKind.email), ("#00ffaa", .color), ("https://example.org", .link),
                      ("https://example.org/@team/release.txt", .link), ("MAILTO:user@example.com", .email)] {
    let typed = NSPasteboardItem()
    typed.setString(value, forType: .string)
    copy(typed)
    precondition(history.entries.contains { $0.matches(value, kind: kind) })
}
let nativeURL = NSPasteboardItem()
let address = "https://example.org/path?contact=user@example.com"
nativeURL.setString(address, forType: .URL)
copy(nativeURL)
precondition(history.entries.contains { $0.matches(address, kind: .link) })
try loaded.rename(firstImage.id, to: "")
precondition(loaded.entries[0].displayName == firstImage.label)
try loaded.remove(firstImage.id)
precondition(ClipboardHistory(board: board, archive: archive).entries.isEmpty)
print("Clipboard round trips, persistent pins, deletion and concealed-item exclusion passed")

let styled = NSPasteboardItem()
let rich = NSAttributedString(string: "Grouped sample")
let rtf = try rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
styled.setData(rtf, forType: .rtf)
styled.setData(Data("<b>Grouped sample</b>".utf8), forType: .html)
let html = NSPasteboardItem()
html.setData(Data("<html><head><title>Skip</title></head><body>Second &amp; last</body></html>".utf8), forType: .html)
board.clearContents()
precondition(board.writeObjects([styled, html]))
history.capture()
let grouped = history.entries.first { $0.items.count == 2 }!
precondition(grouped.pasteFormats == [.plainText, .html])
try history.togglePin(grouped.id)
let reloadedGroup = ClipboardHistory(board: board, archive: archive).entries.first { $0.id == grouped.id }!
precondition(history.restore(reloadedGroup))
let restoredGroup = ClipboardEntry(board: board)!
precondition(restoredGroup.items == grouped.items)
precondition(history.restore(reloadedGroup, format: .html))
precondition(board.pasteboardItems?.allSatisfy { $0.types == [.html] } == true)
precondition(history.restore(reloadedGroup, format: .plainText))
precondition(board.pasteboardItems?.map { $0.string(forType: .string) } == ["Grouped sample", "Second & last"])
precondition(board.pasteboardItems?.allSatisfy { $0.types == [.string] } == true)
let rtfItem = NSPasteboardItem()
rtfItem.setData(rtf, forType: .rtf)
copy(rtfItem)
let styledEntry = history.entries.first { $0.items.count == 1 && $0.pasteFormats.contains(.rtf) }!
precondition(history.restore(styledEntry, format: .rtf) && board.data(forType: .rtf) == rtf)
let pixel = NSPasteboardItem()
pixel.setData(representation.tiffRepresentation!, forType: .tiff)
copy(pixel)
let tiffEntry = history.entries.first { $0.items.first?[NSPasteboard.PasteboardType.tiff.rawValue] != nil }!
precondition(tiffEntry.pasteFormats == [.png])
precondition(history.restore(tiffEntry, format: .png))
let pixels = NSBitmapImageRep(data: board.data(forType: .png)!)!
precondition(pixels.pixelsWide == 1 && pixels.pixelsHigh == 1 && board.pasteboardItems?.first?.types == [.png])
let corrupt = NSPasteboardItem()
corrupt.setData(Data("Not an image".utf8), forType: .tiff)
copy(corrupt)
let corruptEntry = ClipboardEntry(board: board)!
precondition(history.restore(reloadedGroup))
let unchanged = board.changeCount
precondition(!history.restore(corruptEntry, format: .png))
precondition(board.changeCount == unchanged && ClipboardEntry(board: board)?.items == grouped.items)
board.clearContents()
board.setString("Unobserved copy", forType: .string)
precondition(!history.restore(corruptEntry, format: .png))
history.capture()
precondition(history.entries.contains { $0.label == "Unobserved copy" })
print("Grouped pin reload, original rich formats, plain text, HTML, RTF and TIFF-to-PNG passed")

let pressureArchive = directory.appendingPathComponent("many-pins.plist")
var savedPins = [ClipboardEntry]()
for index in 0..<105 {
    board.clearContents()
    board.setString("Saved pin \(index)", forType: .string)
    var entry = ClipboardEntry(board: board)!
    entry.pinned = true
    savedPins.append(entry)
}
try PropertyListEncoder().encode(savedPins).write(to: pressureArchive)
let fullHistory = ClipboardHistory(board: board, archive: pressureArchive, foreground: { "example.clipboard.fixture" })
for index in 0..<102 {
    board.clearContents()
    board.setString("Recent copy \(index)", forType: .string)
    fullHistory.capture()
}
precondition(fullHistory.entries.filter(\.pinned) == savedPins)
let recentCopies = fullHistory.entries.filter { !$0.pinned }
precondition(recentCopies.count == 100 && recentCopies.first?.label == "Recent copy 101")
try fullHistory.rename(savedPins.last!.id, to: "Last retained pin")
let persisted = ClipboardHistory(board: board, archive: pressureArchive).entries
precondition(persisted.map(\.id) == savedPins.map(\.id) && persisted.last?.displayName == "Last retained pin")
print("105 pins survived 102 new copies, rename and archive reload")

for value in UInt8(1)...5 {
    board.clearContents()
    board.setData(Data(repeating: value, count: ClipboardEntry.maxBytes), forType: .png)
    fullHistory.capture()
}
let boundedImages = fullHistory.entries.filter { $0.kind == .image }
precondition(boundedImages.count == 4 && boundedImages.first?.items.first?[NSPasteboard.PasteboardType.png.rawValue]?.first == 5)
precondition(fullHistory.entries.filter(\.pinned).map(\.id) == savedPins.map(\.id))
print("Recent images respect the 64 MiB budget while pins stay available")

let snippetBoard = NSPasteboard.withUniqueName()
defer { snippetBoard.releaseGlobally() }
let snippetRich = NSPasteboardItem()
snippetRich.setData(Data(#"{\rtf1\ansi\b Bold}"#.utf8), forType: .rtf)
let snippetURL = NSPasteboardItem()
snippetURL.setString("https://example.org", forType: .URL)
let snippetPlain = NSPasteboardItem()
snippetPlain.setString("  Keep whitespace  ", forType: .string)
snippetBoard.clearContents()
precondition(snippetBoard.writeObjects([snippetPlain, snippetRich, snippetURL]))
let snippetGeneration = snippetBoard.changeCount
let snippetGroup = ClipboardEntry(board: snippetBoard)!
precondition(snippetGroup.snippetText() == "  Keep whitespace  \nBold\nhttps://example.org")
precondition(snippetBoard.changeCount == snippetGeneration)
let snippetFile = NSPasteboardItem()
snippetFile.setString("file:///tmp/fixture", forType: .fileURL)
snippetFile.setString("/tmp/fixture", forType: .string)
precondition(ClipboardEntry(items: [snippetPlain, snippetFile])?.isTextGroup == false)
let blank = NSPasteboardItem()
blank.setString(" \n ", forType: .string)
precondition(ClipboardEntry(items: [blank])?.snippetText() == nil)
print("Snippet drafts preserve grouped text, links and whitespace, reject file groups, and leave the private pasteboard unchanged")

let sectionHistory = ClipboardHistory(board: board, archive: directory.appendingPathComponent("groups.plist"))
let older = try ClipboardEntry(importedTexts: ["Group old"], pinned: false, createdAt: "2020-01-01T00:00:00Z")
let newer = try ClipboardEntry(importedTexts: ["Group new"], pinned: false, createdAt: "2024-01-01T00:00:00.123Z")
let undated = try ClipboardEntry(importedTexts: ["Group unknown"], pinned: true, createdAt: "")
let secondUndated = try ClipboardEntry(importedTexts: ["Group unknown 2"], pinned: false, createdAt: "")
_ = try sectionHistory.mergeImported([undated, older, secondUndated, newer])
precondition(sectionHistory.results(matching: "group", kind: .text).map(\.id) == [undated.id, newer.id, older.id, secondUndated.id])
try sectionHistory.togglePin(undated.id)
precondition(sectionHistory.results(matching: "group", kind: .text).map(\.id) == [newer.id, older.id, undated.id, secondUndated.id])
precondition(sectionHistory.results(matching: "unknown", kind: .text).map(\.id) == [undated.id, secondUndated.id])

let fractionalDate = ISO8601DateFormatter()
fractionalDate.formatOptions.insert(.withFractionalSeconds)
let plainDate = ISO8601DateFormatter()
for timestamp in ["2024-01-02T03:04:05Z", "2024-01-02T03:04:05.001Z", "2024-01-02T03:04:05.999Z",
                  "2024-01-02T03:04:05.123456Z", "2024-01-02T03:04:05.987654321Z", "2024-01-02T03:04:05.25-08:00",
                  "2024-01-02T03:04:05+07:00", "2024-02-30T12:00:00Z", "unknown", ""] {
    let entry = try ClipboardEntry(importedTexts: ["Fixture"], pinned: false, createdAt: timestamp)
    precondition(entry.recordedDate == (fractionalDate.date(from: timestamp) ?? plainDate.date(from: timestamp)))
    precondition(entry.importedCreatedAt == timestamp)
}
print("Canonical and legacy timestamps preserve recorded dates and raw import keys")


let preferenceSuite = UUID().uuidString
let preferences = UserDefaults(suiteName: preferenceSuite)!
defer { preferences.removePersistentDomain(forName: preferenceSuite) }
let preferencesHistory = ClipboardHistory(board: board, archive: archive, defaults: preferences)
precondition(preferencesHistory.primaryAction == .paste && preferencesHistory.primaryAction.alternate == .copy)
preferencesHistory.primaryAction = .copy
let reopened = ClipboardHistory(board: board, archive: archive, defaults: preferences)
precondition(reopened.primaryAction == .copy && reopened.primaryAction.alternate == .paste)
precondition(!reopened.prefersPlainText)
precondition(reopened.restore(reloadedGroup, for: .paste) && ClipboardEntry(board: board)?.items == grouped.items)
preferencesHistory.prefersPlainText = true
precondition(reopened.prefersPlainText && reopened.restore(reloadedGroup, for: reopened.primaryAction.alternate))
precondition(board.pasteboardItems?.allSatisfy { $0.types == [.string] } == true)
precondition(board.pasteboardItems?.map { $0.string(forType: .string) } == ["Grouped sample", "Second & last"])
precondition(reopened.restore(reloadedGroup, for: reopened.primaryAction) && ClipboardEntry(board: board)?.items == grouped.items)
precondition(reopened.restore(styledEntry, format: .rtf) && board.data(forType: .rtf) == rtf)
for extra in [[NSPasteboard.PasteboardType.fileURL.rawValue: Data("file:///tmp/preference-fixture".utf8)], tiffEntry.items[0]] {
    var item = extra
    item[NSPasteboard.PasteboardType.string.rawValue] = Data("Alternate text".utf8)
    let mixed = try ClipboardEntry(importedItems: grouped.items + [item], pinned: false, createdAt: "")
    precondition(reopened.restore(mixed, for: .paste) && ClipboardEntry(board: board)?.items == mixed.items)
}
let invalidRTF = Data([0xff])
let damagedText = try ClipboardEntry(importedItems: [[NSPasteboard.PasteboardType.rtf.rawValue: invalidRTF]], pinned: false, createdAt: "")
precondition(reopened.restore(damagedText, for: .paste) && board.data(forType: .rtf) == invalidRTF)
