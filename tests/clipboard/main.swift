import AppKit

let board = NSPasteboard.withUniqueName()
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let archive = directory.appendingPathComponent("pinned.plist")
defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: directory) }
let history = ClipboardHistory(board: board, archive: archive)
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
for (value, kind) in [("user@example.com", ClipboardKind.email), ("#00ffaa", .color), ("https://example.org", .link)] {
    let typed = NSPasteboardItem()
    typed.setString(value, forType: .string)
    copy(typed)
    precondition(history.entries.contains { $0.matches(value, kind: kind) })
}
try loaded.rename(firstImage.id, to: "")
precondition(loaded.entries[0].displayName == firstImage.label)
try loaded.remove(firstImage.id)
precondition(ClipboardHistory(board: board, archive: archive).entries.isEmpty)
print("Clipboard round trips, persistent pins, deletion and concealed-item exclusion passed")
