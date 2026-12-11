import AppKit

let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
board.setString("private fixture sentinel", forType: .string)
let initialVersion = board.changeCount
func shared(_ items: [[String: Data]]) throws -> [Any] {
    var entry = try ClipboardEntry(importedItems: items, pinned: true, createdAt: "")
    entry.customName = "Renamed entry"
    let result = ClipboardShare.items(for: entry)!
    precondition(entry.items == items && entry.pinned)
    return result
}
func item(_ text: String, _ type: NSPasteboard.PasteboardType) -> [String: Data] {
    [type.rawValue: Data(text.utf8)]
}
let text = "Original text\nwith formatting"
let email = "fixture@example.invalid"
let link = "https://example.invalid/path?q=share"
let objects = try shared([item(text, .string), item(email, .string), item(link, .URL), item(link, .string)])
precondition(objects[0] as? String == text && objects[1] as? String == email)
precondition((objects[2] as? URL)?.absoluteString == link && (objects[3] as? URL)?.absoluteString == link)
let urls = ["one file.txt", "two.png"].map { URL(fileURLWithPath: "/tmp").appendingPathComponent($0) }
let files = try shared(urls.map { item($0.absoluteString, .fileURL) })
precondition(files.compactMap { $0 as? URL } == urls)
let invalid = try ClipboardEntry(importedItems: [item(link, .fileURL)], pinned: false, createdAt: "")
precondition(ClipboardShare.items(for: invalid) == nil)
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4, bitsPerPixel: 32)!
let image = bitmap.representation(using: .png, properties: [:])!
let imageValues = [NSPasteboard.PasteboardType.png.rawValue: image, NSPasteboard.PasteboardType.tiff.rawValue: bitmap.tiffRepresentation!]
let richValues = [NSPasteboard.PasteboardType.html.rawValue: Data("<b>Example</b>".utf8), NSPasteboard.PasteboardType.string.rawValue: Data("Example".utf8)]
for values in [imageValues, richValues] {
    let providers = try shared([values])
    let provider = providers[0] as! NSItemProvider
    for (type, expected) in values {
        let loaded = DispatchSemaphore(value: 0)
        provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
            precondition(error == nil && data == expected)
            loaded.signal()
        }
        precondition(loaded.wait(timeout: .now() + 3) == .success)
    }
}
precondition(board.changeCount == initialVersion && board.string(forType: .string) == "private fixture sentinel")
print("Share payloads preserve ordered file URLs, original text, link semantics and image/rich representations")
