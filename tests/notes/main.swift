import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: fixture) }
let file = fixture.appendingPathComponent("sample.md")
let sample = "# Test note\n- First item\n- Second item"
func editor(for note: FloatingNote) -> (NSPanel, NSTextView) {
    note.show()
    let panel = app.windows.first { $0.title == FloatingNote.title && $0.isVisible } as! NSPanel
    let scroll = panel.contentView as! NSScrollView
    return (panel, scroll.documentView as! NSTextView)
}
let first = FloatingNote(url: file)
let (panel, text) = editor(for: first)
precondition(panel.level == .floating && !panel.hidesOnDeactivate)
text.insertText(sample, replacementRange: text.selectedRange())
let font = text.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
precondition(NSFontManager.shared.traits(of: font).contains(.boldFontMask))
let line = (sample as NSString).range(of: "- First")
let paragraph = text.textStorage!.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as! NSParagraphStyle
precondition(paragraph.headIndent > 0)
panel.performClose(nil)
let persisted = try String(contentsOf: file, encoding: .utf8)
precondition(persisted == sample)
let reopened = FloatingNote(url: file)
let (restored, newText) = editor(for: reopened)
precondition(newText.string == sample)
restored.performClose(nil)
print("Floating panel, Markdown heading/list formatting, close/save and reload passed")
