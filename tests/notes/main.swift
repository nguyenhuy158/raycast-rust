import AppKit
import Carbon
import ImageIO

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: fixture) }
let file = fixture.appendingPathComponent("sample.md")
let sample = "# Test note\n- First item\n- Second item"
func editor(for note: FloatingNote) -> (NSPanel, NSTextView) {
    note.show()
    let panel = app.windows.first { $0.isVisible && $0.contentView is NSScrollView } as! NSPanel
    let scroll = panel.contentView as! NSScrollView
    panel.contentView?.layoutSubtreeIfNeeded()
    let editor = scroll.documentView as! NSTextView
    precondition(editor.bounds.width == scroll.contentSize.width && editor.bounds.width > 0)
    return (panel, editor)
}
let second = "# Project outline\nBody with a unique keyword"
if let savedPath = CommandLine.arguments.dropFirst().first {
    let reopened = FloatingNote(url: URL(fileURLWithPath: savedPath))
    let (panel, editor) = editor(for: reopened)
    precondition(editor.string == second && panel.title == "Project outline")
    panel.performClose(nil)
    exit(0)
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
let legacyBefore = try Data(contentsOf: file)
let firstDoc = try reopened.library.documents()
precondition(firstDoc.count == 1 && firstDoc[0].title == "Test note")
reopened.create()
let (_, secondEditor) = editor(for: reopened)
precondition(secondEditor.string.isEmpty)
secondEditor.insertText(second, replacementRange: secondEditor.selectedRange())
let secondURL = try reopened.library.lastOpened()
precondition(secondURL != file)
let switchedToLegacy = try reopened.open(file)
precondition(switchedToLegacy && secondEditor.string == sample)
let writtenSecond = try String(contentsOf: secondURL, encoding: .utf8)
precondition(writtenSecond == second)
let legacyAfter = try Data(contentsOf: file)
precondition(legacyAfter == legacyBefore)
let documents = try reopened.library.documents()
let matches = documents.filter { $0.matches("unique keyword") }
precondition(matches.count == 1 && matches[0].title == "Project outline")
func press(_ characters: String, _ code: Int, _ modifiers: NSEvent.ModifierFlags) -> Bool {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                windowNumber: restored.windowNumber, context: nil, characters: characters,
                                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
    return restored.performKeyEquivalent(with: event)
}
precondition(press("f", kVK_ANSI_F, .command))
let noteScroll = restored.contentView as! NSScrollView
precondition(noteScroll.isFindBarVisible && newText.usesFindBar)
let hideFind = NSMenuItem()
hideFind.tag = NSTextFinder.Action.hideFindInterface.rawValue
newText.performTextFinderAction(hideFind)
precondition(!noteScroll.isFindBarVisible)
precondition(press("P", kVK_ANSI_P, [.shift, .command]))
let pinned = try NoteLibrary(legacy: file).documents()
precondition(pinned.first?.url == file && pinned.first?.pinnedAt != nil)
try reopened.library.setPinned(true, for: file)
let unchangedPin = try reopened.library.pinnedAt(file)
precondition(unchangedPin == pinned.first?.pinnedAt)
_ = try reopened.open(secondURL)
precondition(press("1", kVK_ANSI_1, .command))
precondition(restored.title == "Test note")
precondition(press("P", kVK_ANSI_P, [.shift, .command]))
let unpinned = try reopened.library.documents()
precondition(unpinned.allSatisfy { $0.pinnedAt == nil })
let bytesAfterPinning = try Data(contentsOf: file)
precondition(bytesAfterPinning == legacyBefore)
let switchedToSecond = try reopened.open(secondURL)
precondition(switchedToSecond)
restored.performClose(nil)
let nextLaunch = Process()
nextLaunch.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
nextLaunch.arguments = [file.path]
try nextLaunch.run()
nextLaunch.waitUntilExit()
precondition(nextLaunch.terminationStatus == 0)
print("Floating Markdown formatting, legacy bytes, distinct documents, pending-edit flush, search, switch and last-opened restore passed.")

let date = ISO8601DateFormatter().date(from: "2026-12-31T22:00:00Z")!
let vietnam = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
let france = Locale(identifier: "fr_FR")
let daily = try reopened.library.daily(on: date, timeZone: vietnam, locale: france)
let initial = try reopened.library.read(daily.url)
precondition(daily.created && daily.url.lastPathComponent == "2027-01-01.md" && initial.hasPrefix("# ") && initial.contains("janvier") && initial.hasSuffix("\n"))
try reopened.library.save("# Edited heading\nKeep this text", to: daily.url)
let repeatDay = try reopened.library.daily(on: date, timeZone: vietnam, locale: .current)
let edited = try reopened.library.read(repeatDay.url)
precondition(!repeatDay.created && repeatDay.url == daily.url && edited.hasSuffix("Keep this text"))
let otherDay = try reopened.library.daily(on: date, timeZone: TimeZone(secondsFromGMT: 0)!)
precondition(otherDay.created && otherDay.url != daily.url)
try reopened.library.remember(daily.url)
let restoredDaily = try NoteLibrary(legacy: file).lastOpened()
precondition(restoredDaily == daily.url)
try reopened.library.setPinned(true, for: daily.url)
let firstPin = try reopened.library.pinnedURLs().first
let firstResult = try reopened.library.documents().first
precondition(firstPin?.standardizedFileURL == daily.url.standardizedFileURL && firstResult?.url.standardizedFileURL == daily.url.standardizedFileURL && firstResult?.matches("Keep this text") == true)
print("Daily note follows local midnight, uses the regional heading and preserves edits, pins, search and last selection")

let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4096, pixelsHigh: 2,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let png = bitmap.representation(using: .png, properties: [:])!
let source = CGImageSourceCreateWithData(png as CFData, nil)!
let attachment = try NoteImages.save(source, beside: file)
let adjacent = NSMutableAttributedString(attributedString: attachment)
adjacent.append(attachment)
let imageNote = fixture.appendingPathComponent("adjacent-images.md")
try NoteImages.markdown(adjacent).write(to: imageNote, atomically: true, encoding: .utf8)
let diskText = try String(contentsOf: imageNote, encoding: .utf8)
let assetPath = diskText.components(separatedBy: "(")[1].components(separatedBy: ")")[0]
let storedSource = CGImageSourceCreateWithURL(fixture.appendingPathComponent(assetPath) as CFURL, nil)!
let storedProperties = CGImageSourceCopyPropertiesAtIndex(storedSource, 0, nil)! as NSDictionary
precondition(storedProperties[kCGImagePropertyPixelWidth] as? Int == bitmap.pixelsWide)
let restoredImages = NoteImages.display(diskText, beside: imageNote)
precondition(restoredImages.length == 2)
for position in 0..<restoredImages.length {
    precondition(restoredImages.attribute(.attachment, at: position, effectiveRange: nil) is NSTextAttachment)
}
print("Two adjacent copies of an image survive a Markdown file round trip.")

let pastedFile = fixture.appendingPathComponent("paste-test/pasted.md")
let pasteNote = FloatingNote(url: pastedFile)
let (pastePanel, pasteEditor) = editor(for: pasteNote)
let privateBoard = NSPasteboard.withUniqueName()
defer { privateBoard.releaseGlobally() }
precondition(privateBoard.setData(png, forType: .png))
precondition(pasteEditor.readSelection(from: privateBoard))
precondition(pasteEditor.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)
pastePanel.performClose(nil)
let savedPaste = try String(contentsOf: pastedFile, encoding: .utf8)
precondition(savedPaste.hasPrefix("![Image]("))
let reopenedPaste = FloatingNote(url: pastedFile)
let (reopenedPanel, reopenedEditor) = editor(for: reopenedPaste)
precondition(reopenedEditor.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) is NSTextAttachment)
reopenedPanel.performClose(nil)
print("The native editor pastes a PNG from a private pasteboard and restores the attachment after closing.")

let emphasisFile = fixture.appendingPathComponent("emphasis-note/emphasis.md")
let emphasisNote = FloatingNote(url: emphasisFile)
let (emphasisPanel, emphasisEditor) = editor(for: emphasisNote)
let emphasisText = "Status 🚀 ready for review"
emphasisEditor.insertText(emphasisText, replacementRange: emphasisEditor.selectedRange())
func toggleEmphasis(_ key: String, in panel: NSPanel, editor: NSTextView, modifiers: NSEvent.ModifierFlags = .command) {
    panel.makeFirstResponder(editor)
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!
    precondition(panel.performKeyEquivalent(with: event))
}
func emphasize(_ word: String, with key: String) {
    emphasisEditor.setSelectedRange((emphasisEditor.string as NSString).range(of: word))
    toggleEmphasis(key, in: emphasisPanel, editor: emphasisEditor)
}
emphasize("ready", with: "b")
emphasize("ready", with: "i")
precondition(emphasisEditor.string.contains("**_ready_**"))
emphasize("ready", with: "i")
emphasize("review", with: "i")
emphasisEditor.setSelectedRange((emphasisEditor.string as NSString).range(of: "🚀"))
toggleEmphasis("S", in: emphasisPanel, editor: emphasisEditor, modifiers: [.shift, .command])
emphasisPanel.performClose(nil)
let expectedMarkdown = "Status ~~🚀~~ **ready** for _review_"
let emphasisBytes = try String(contentsOf: emphasisFile, encoding: .utf8)
precondition(emphasisBytes == expectedMarkdown)
let restoredFormatting = FloatingNote(url: emphasisFile)
let (formatPanel, formatEditor) = editor(for: restoredFormatting)
for (word, trait, key) in [("ready", NSFontTraitMask.boldFontMask, "b"), ("review", NSFontTraitMask.italicFontMask, "i")] {
    let range = (formatEditor.string as NSString).range(of: word)
    let font = formatEditor.textStorage!.attribute(.font, at: range.location, effectiveRange: nil) as! NSFont
    precondition(NSFontManager.shared.traits(of: font).contains(trait))
    formatEditor.setSelectedRange(range)
    toggleEmphasis(key, in: formatPanel, editor: formatEditor)
}
let struck = (formatEditor.string as NSString).range(of: "🚀")
precondition(formatEditor.textStorage!.attribute(.strikethroughStyle, at: struck.location, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
formatEditor.setSelectedRange(struck)
toggleEmphasis("S", in: formatPanel, editor: formatEditor, modifiers: [.shift, .command])
precondition(formatEditor.textStorage!.attribute(.strikethroughStyle, at: formatEditor.selectedRange().location, effectiveRange: nil) == nil)
precondition(formatEditor.string == emphasisText)
formatEditor.setSelectedRange(NSRange(location: formatEditor.string.utf16.count, length: 0))
toggleEmphasis("b", in: formatPanel, editor: formatEditor)
formatEditor.insertText("now", replacementRange: formatEditor.selectedRange())
toggleEmphasis("b", in: formatPanel, editor: formatEditor)
formatEditor.insertText("!", replacementRange: formatEditor.selectedRange())
precondition(formatEditor.string == emphasisText + "**now**!")
formatPanel.performClose(nil)
print("Bold and italic shortcuts round-trip Unicode Markdown and remove existing formatting.")

let editedLinesFile = fixture.appendingPathComponent("edited-lines/notes.md")
let editedLinesNote = FloatingNote(url: editedLinesFile)
let (linesPanel, linesEditor) = editor(for: editedLinesNote)
let originalLines = "# Heading\n- List 🦊\nKeep **bold** and _italic_."
linesEditor.insertText(originalLines, replacementRange: linesEditor.selectedRange())
func lineTraits(_ text: String) -> NSFontTraitMask {
    let offset = (linesEditor.string as NSString).range(of: text).location
    let font = linesEditor.textStorage!.attribute(.font, at: offset, effectiveRange: nil) as! NSFont
    return NSFontManager.shared.traits(of: font)
}
func listIndent(_ text: String) -> CGFloat {
    let offset = (linesEditor.string as NSString).range(of: text).location
    return (linesEditor.textStorage!.attribute(.paragraphStyle, at: offset, effectiveRange: nil) as? NSParagraphStyle)?.headIndent ?? 0
}
let pasteBoard = NSPasteboard.withUniqueName()
defer { pasteBoard.releaseGlobally() }
pasteBoard.setString("intro\n# Inserted\n- Pasted", forType: .string)
linesEditor.setSelectedRange((linesEditor.string as NSString).range(of: "Heading"))
precondition(linesEditor.readSelection(from: pasteBoard))
precondition(lineTraits("Inserted").contains(.boldFontMask) && listIndent("Pasted") > 0)
precondition(lineTraits("bold").contains(.boldFontMask) && lineTraits("italic").contains(.italicFontMask))
linesEditor.breakUndoCoalescing()
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
let breakRange = (linesEditor.string as NSString).range(of: "\n- Pasted")
linesEditor.insertText("", replacementRange: NSRange(location: breakRange.location, length: 1))
precondition(lineTraits("Pasted").contains(.boldFontMask) && listIndent("Pasted") == 0)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
linesEditor.undoManager?.undo()
precondition(linesEditor.string.contains("\n- Pasted") && listIndent("Pasted") > 0 && !lineTraits("Pasted").contains(.boldFontMask))
linesEditor.undoManager?.redo()
precondition(lineTraits("Pasted").contains(.boldFontMask) && listIndent("Pasted") == 0)
linesEditor.setSelectedRange(NSRange(location: 0, length: 2))
linesEditor.insertText("", replacementRange: linesEditor.selectedRange())
precondition(!lineTraits("intro").contains(.boldFontMask) && linesPanel.title == "intro")
linesPanel.performClose(nil)
print("Incremental formatting handles multiline paste, merged lines, Undo and heading removal.")
