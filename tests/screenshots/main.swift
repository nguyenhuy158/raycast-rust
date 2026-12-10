import AppKit

let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".noindex")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 650, pixelsHigh: 230, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSColor.white.setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: 650, height: 230)).fill()
("Invoice number 472" as NSString).draw(at: NSPoint(x: 30, y: 90), withAttributes: [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black])
NSGraphicsContext.restoreGraphicsState()
let data = bitmap.representation(using: .png, properties: [:])!
let names = ["Screenshot 2026-01-01.png", "Bildschirmfoto 2026-01-01.png", "flagged.png", "unrelated.png"]
for name in names { try data.write(to: directory.appendingPathComponent(name)) }
for (name, value) in [("flagged.png", true), ("unrelated.png", false)] {
    let url = directory.appendingPathComponent(name)
    let marker = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
    precondition(marker.withUnsafeBytes { setxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, marker.count, 0, 0) } == 0)
}
let store = ScreenshotStore(scopes: [directory])
let files = try store.list()
precondition(Set(files.map(\.name)) == Set(names.prefix(3)))
let text = try store.text(files[0])
precondition(text.contains("472"))
let png = try ScreenshotStore.png(files[0])
precondition(NSBitmapImageRep(data: png)?.pixelsWide == 650)
let reference = Date(timeIntervalSince1970: 1_768_435_200)
let calendar = Calendar(identifier: .gregorian)
let interval = ScreenshotStore.dates("last week", now: reference, calendar: calendar)!
precondition(interval.end <= reference)
precondition(ScreenshotStore.dates("yesterday", now: reference, calendar: calendar)!.end == calendar.startOfDay(for: reference))
precondition(ScreenshotStore.dates("2026-01-17") != nil && ScreenshotStore.dates("2026-02-31") == nil)
print("Scoped capture discovery, localization, boolean metadata, OCR, PNG and date filters passed.")
