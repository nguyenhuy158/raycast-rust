import AppKit

let app = NSApplication.shared
let detail = ClipboardDetail()
func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
let fields = descendants(detail).compactMap { $0 as? NSTextField }
let metadata = descendants(detail).compactMap { $0 as? NSGridView }.first!
let image = descendants(detail).compactMap { $0 as? NSImageView }.first!
var entry = try ClipboardEntry(importedTexts: ["#FF6363"], pinned: true, createdAt: "2024-03-04T01:02:03.123Z")
detail.show(entry)
precondition(fields.contains { $0.stringValue == "#FF6363" })
precondition(!metadata.row(at: 2).isHidden && !metadata.row(at: 3).isHidden)
precondition(metadata.row(at: 0).isHidden)
entry.sourceApplicationName = "TextEdit"
entry.pinned = false
detail.show(entry)
precondition(metadata.row(at: 3).isHidden && !metadata.row(at: 0).isHidden)
let blankDate = try ClipboardEntry(importedTexts: ["Hello", "World"], pinned: false, createdAt: "")
detail.show(blankDate)
precondition(fields.contains { $0.stringValue == "Hello\nWorld" })
precondition(metadata.row(at: 2).isHidden)
let icon = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)!
let item = NSPasteboardItem()
item.setData(icon.tiffRepresentation!, forType: .tiff)
let imageEntry = ClipboardEntry(items: [item])!
detail.show(imageEntry)
let deadline = Date().addingTimeInterval(3)
while image.image == nil && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
precondition(image.image != nil && !image.isHidden)
detail.show(nil)
precondition(detail.isHidden && image.image == nil)
detail.show(entry)
precondition(!detail.isHidden && image.isHidden && fields.contains { $0.stringValue == "#FF6363" })
print("Clipboard detail color, pin, date, grouped text, image and empty selection passed")
