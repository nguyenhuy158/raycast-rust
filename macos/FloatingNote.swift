import AppKit

private enum NoteEmphasis: String {
    case bold = "b"
    case italic = "i"

    case strikethrough = "s"

    var markers: [String] {
        switch self {
        case .bold: ["**", "__"]
        case .italic: ["_", "*"]
        case .strikethrough: ["~~"]
        }
    }

    var modifiers: NSEvent.ModifierFlags { self == .strikethrough ? [.shift, .command] : .command }

    func toggle(in editor: NSTextView) {
        guard let storage = editor.textStorage else { return }
        let source = storage.string as NSString
        let selection = editor.selectedRange()
        let end = NSMaxRange(selection)
        for marker in markers {
            let width = marker.utf16.count
            guard selection.location >= width, end + width <= source.length,
                  source.substring(with: NSRange(location: selection.location - width, length: width)) == marker,
                  source.substring(with: NSRange(location: end, length: width)) == marker else { continue }
            if width == 1, selection.location > width, end + width < source.length,
               source.substring(with: NSRange(location: selection.location - width - 1, length: 1)) == marker,
               source.substring(with: NSRange(location: end + width, length: 1)) == marker { continue }
            let inner = storage.attributedSubstring(from: selection)
            let wrapped = NSRange(location: selection.location - width, length: selection.length + width * 2)
            editor.insertText(inner, replacementRange: wrapped)
            editor.setSelectedRange(NSRange(location: wrapped.location, length: selection.length))
            return
        }
        let marker = markers[0]
        if selection.length == 0, end + marker.utf16.count <= source.length,
           source.substring(from: end).hasPrefix(marker) {
            editor.setSelectedRange(NSRange(location: end + marker.utf16.count, length: 0))
            return
        }
        let wrapped = NSMutableAttributedString(string: marker)
        wrapped.append(storage.attributedSubstring(from: selection))
        wrapped.append(NSAttributedString(string: marker))
        editor.insertText(wrapped, replacementRange: selection)
        editor.setSelectedRange(NSRange(location: selection.location + marker.utf16.count, length: selection.length))
    }

    static func render(_ line: String, in storage: NSTextStorage, at offset: Int) {
        guard line.contains("*") || line.contains("_") || line.contains("~"),
              let parsed = try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace, appliesSourcePositionAttributes: true)) else { return }
        let bytes = line.utf8
        for run in parsed.runs {
            guard let intent = run.inlinePresentationIntent, let position = run.markdownSourcePosition,
                  intent.contains(.stronglyEmphasized) || intent.contains(.emphasized) || intent.contains(.strikethrough),
                  let lower = bytes.index(bytes.startIndex, offsetBy: position.startColumn - 1, limitedBy: bytes.endIndex),
                  let upper = bytes.index(bytes.startIndex, offsetBy: position.endColumn, limitedBy: bytes.endIndex),
                  let start = String.Index(lower, within: line), let end = String.Index(upper, within: line) else { continue }
            var range = NSRange(start..<end, in: line)
            range.location += offset
            guard range.length > 0, let base = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else { continue }
            if intent.contains(.strikethrough) {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            }
            var traits = NSFontManager.shared.traits(of: base)
            if intent.contains(.stronglyEmphasized) { traits.insert(.boldFontMask) }
            if intent.contains(.emphasized) { traits.insert(.italicFontMask) }
            storage.addAttribute(.font, value: NSFontManager.shared.convert(base, toHaveTrait: traits), range: range)
        }
    }
}

private final class NotePanel: NSPanel {
    static let pinKey = "p"
    private static let findKey = "f"
    var onMouseDown: (() -> Void)?
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: onMouseDown?()
        default: break
        }
        super.sendEvent(event)
    }

    var togglePin: (() -> Void)?
    var openPinned: ((Int) -> Bool)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == Self.findKey,
           let editor = (contentView as? NSScrollView)?.documentView as? NoteEditor {
            let action = NSMenuItem()
            action.tag = NSTextFinder.Action.showFindInterface.rawValue
            editor.performTextFinderAction(action)
            return true
        }
        if let editor = firstResponder as? NoteEditor,
           let key = event.charactersIgnoringModifiers?.lowercased(), let emphasis = NoteEmphasis(rawValue: key), modifiers == emphasis.modifiers {
            emphasis.toggle(in: editor)
            return true
        }
        if modifiers == [.shift, .command], event.charactersIgnoringModifiers?.lowercased() == Self.pinKey,
           let togglePin { togglePin(); return true }
        if modifiers == .command,
           let characters = event.charactersIgnoringModifiers, characters.count == 1,
           let digit = Int(characters), openPinned?(digit == 0 ? 9 : digit - 1) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

final class FloatingNote: NSObject, NSTextViewDelegate, NSTextStorageDelegate, NSWindowDelegate {
    static let title = "Raycast Notes"
    static let createTitle = "Create Note"
    static let dailyTitle = "Create Daily Note"
    static let searchTitle = "Search Notes"
    private static let fileName = "Floating Note.md"
    private static let directoryName = "Raycast Rust"
    private static let inset: CGFloat = 16
    private static let size = NSSize(width: 420, height: 320)
    static let pinTitle = "Pin Note"
    static let unpinTitle = "Unpin Note"
    private let pinButton = NSButton()
    private let editor = NoteEditor()
    private let panel = NotePanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    let library: NoteLibrary
    var onMouseDown: (() -> Void)? {
        get { panel.onMouseDown }
        set { panel.onMouseDown = newValue }
    }
    var requestBrowse: (() -> Void)?
    private var opened: URL?
    private var editedCharacters: NSRange?
    private var dirty = false
    private var saveTimer: Timer?
    private static let saveDelay: TimeInterval = 0.35

    init(url: URL) {
        library = NoteLibrary(legacy: url)
        super.init()
        panel.title = Self.title
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let createButton = NSButton(image: NSImage(systemSymbolName: "plus", accessibilityDescription: Self.createTitle)!, target: self, action: #selector(create))
        let browseButton = NSButton(image: NSImage(systemSymbolName: "list.bullet", accessibilityDescription: Self.searchTitle)!, target: self, action: #selector(browse))
        for (button, title, key) in [(createButton, Self.createTitle, "n"), (browseButton, Self.searchTitle, "p")] {
            button.bezelStyle = .accessoryBarAction
            button.toolTip = title
            button.setAccessibilityLabel(title)
            button.keyEquivalent = key
            button.keyEquivalentModifierMask = [.command]
        }
        pinButton.bezelStyle = .accessoryBarAction
        pinButton.target = self
        pinButton.action = #selector(togglePin)
        panel.togglePin = { [weak self] in self?.togglePin() }
        panel.openPinned = { [weak self] index in
            guard let self else { return false }
            do {
                let pins = try self.library.pinnedURLs()
                guard pins.indices.contains(index) else { return false }
                return try self.open(pins[index])
            } catch { NSApp.presentError(error); return true }
        }
        let tools = NSTitlebarAccessoryViewController()
        let buttons = NSStackView(views: [pinButton, browseButton, createButton])
        buttons.frame.size = buttons.fittingSize
        tools.layoutAttribute = .right
        tools.view = buttons
        panel.addTitlebarAccessoryViewController(tools)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        panel.contentView = scroll
        editor.isRichText = true
        editor.importsGraphics = false
        editor.registerForDraggedTypes(NoteImages.types + [.string])
        editor.insertImage = { [weak self] source, range in
            guard let self, let opened = self.opened, let storage = self.editor.textStorage else { return false }
            do {
                let attachment = try NoteImages.save(source, beside: opened)
                guard self.editor.shouldChangeText(in: range, replacementString: attachment.string) else { return false }
                storage.replaceCharacters(in: range, with: attachment)
                self.editor.setSelectedRange(NSRange(location: range.location + attachment.length, length: 0))
                self.editor.didChangeText()
                return true
            } catch { NSApp.presentError(error); return false }
        }
        editor.usesFindBar = true
        editor.allowsUndo = true
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainerInset = NSSize(width: Self.inset, height: Self.inset)
        editor.setAccessibilityLabel("Markdown note")
        editor.delegate = self
        editor.textStorage?.delegate = self
        editor.frame = NSRect(origin: .zero, size: scroll.contentSize)
        scroll.documentView = editor
        if let manager = editor.undoManager {
            for event in [Notification.Name.NSUndoManagerDidUndoChange, Notification.Name.NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(historyEdited), name: event, object: manager)
            }
        }
        panel.center()
    }

    convenience override init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(url: support.appendingPathComponent(Self.directoryName).appendingPathComponent(Self.fileName))
    }

    func show() {
        do { try open(opened ?? library.lastOpened()) } catch { NSApp.presentError(error) }
    }

    @objc func create() {
        guard save() else { return }
        do { try open(library.create()) } catch { NSApp.presentError(error) }
    }

    func daily(on day: Date = Date()) {
        guard save() else { return }
        do {
            let result = try library.daily(on: day)
            if try open(result.url), result.created {
                editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
            }
        } catch { NSApp.presentError(error) }
    }

    @objc private func togglePin() {
        guard let opened, save() else { return }
        do {
            if opened == library.legacy, !FileManager.default.fileExists(atPath: opened.path) {
                try FileManager.default.createDirectory(at: opened.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(editor.string.utf8).write(to: opened, options: .withoutOverwriting)
            }
            let pin = try library.pinnedAt(opened) == nil
            try library.setPinned(pin, for: opened)
            displayPin(pin)
        } catch { NSApp.presentError(error) }
    }

    private func displayPin(_ pinned: Bool) {
        let title = pinned ? Self.unpinTitle : Self.pinTitle
        pinButton.image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: title)
        pinButton.setAccessibilityLabel(title)
        pinButton.toolTip = title
    }

    @objc private func browse() { requestBrowse?() }

    func hide() { panel.orderOut(nil) }

    @discardableResult
    func open(_ url: URL) throws -> Bool {
        if opened != url {
            guard save() else { return false }
            let text = try library.read(url)
            try library.remember(url)
            saveTimer?.invalidate()
            editor.undoManager?.removeAllActions()
            editor.textStorage?.setAttributedString(NoteImages.display(text, beside: url))
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            opened = url
            format()
            editedCharacters = nil
        }
        displayPin(try library.pinnedAt(url) != nil)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(editor)
        return true
    }

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        editedCharacters = editedCharacters == nil ? editedRange : NSRange(location: 0, length: textStorage.length)
    }

    private func format(_ edit: NSRange? = nil) {
        guard let storage = editor.textStorage else { return }
        let source = storage.mutableString
        let region: NSRange
        if let edit {
            let lower = max(0, edit.location - 1)
            let upper = min(source.length, NSMaxRange(edit) + 1)
            region = source.lineRange(for: NSRange(location: lower, length: upper - lower))
        } else {
            region = NSRange(location: 0, length: source.length)
        }
        if region.location == 0 { panel.title = NoteDocument.title(for: editor.string) }
        storage.beginEditing()
        let body = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        storage.removeAttribute(.strikethroughStyle, range: region)
        storage.removeAttribute(.paragraphStyle, range: region)
        storage.addAttributes([.font: body, .foregroundColor: NSColor.textColor], range: region)
        var offset = region.location
        while offset < NSMaxRange(region) {
            let range = source.lineRange(for: NSRange(location: offset, length: 0))
            let line = source.substring(with: range)
            let depth = line.prefix { $0 == "#" }.count
            if (1...6).contains(depth), line.dropFirst(depth).first == " " {
                let size = body.pointSize + CGFloat(7 - depth)
                storage.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: size), range: range)
            } else if ["- ", "* ", "+ "].contains(where: line.hasPrefix) {
                let paragraph = NSMutableParagraphStyle()
                paragraph.headIndent = Self.inset
                storage.addAttribute(.paragraphStyle, value: paragraph, range: range)
            }
            NoteEmphasis.render(line, in: storage, at: offset)
            offset = NSMaxRange(range)
        }
        storage.endEditing()
        editor.typingAttributes = [.font: body, .foregroundColor: NSColor.textColor]
    }

    @objc private func historyEdited() {
        if editedCharacters != nil { finishEditing() }
    }

    func textDidChange(_ notification: Notification) { finishEditing() }

    private func finishEditing() {
        dirty = true
        format(editedCharacters)
        editedCharacters = nil
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: Self.saveDelay, repeats: false) { [weak self] _ in _ = self?.save() }
    }

    func save() -> Bool {
        guard dirty, let opened else { return true }
        do {
            try library.save(NoteImages.markdown(editor.attributedString()), to: opened)
            dirty = false
            return true
        } catch { NSApp.presentError(error); return false }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { save() }
}
