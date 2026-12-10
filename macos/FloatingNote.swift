import AppKit

final class FloatingNote: NSObject, NSTextViewDelegate, NSWindowDelegate {
    static let title = "Raycast Notes"
    private static let fileName = "Floating Note.md"
    private static let directoryName = "Raycast Rust"
    private static let inset: CGFloat = 16
    private static let size = NSSize(width: 420, height: 320)
    private let editor = NSTextView()
    private let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    private let url: URL
    private var loaded = false
    private var dirty = false
    private var saveTimer: Timer?
    private static let saveDelay: TimeInterval = 0.35

    init(url: URL) {
        self.url = url
        super.init()
        panel.title = Self.title
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        panel.contentView = scroll
        editor.isRichText = false
        editor.allowsUndo = true
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainerInset = NSSize(width: Self.inset, height: Self.inset)
        editor.setAccessibilityLabel("Markdown note")
        editor.delegate = self
        scroll.documentView = editor
        panel.center()
    }

    convenience override init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(url: support.appendingPathComponent(Self.directoryName).appendingPathComponent(Self.fileName))
    }

    func show() {
        if !loaded {
            do { editor.string = try String(contentsOf: url, encoding: .utf8) }
            catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError { editor.string = "" }
            catch { NSApp.presentError(error); return }
            loaded = true
            format()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(editor)
    }

    private func format() {
        guard let storage = editor.textStorage else { return }
        let source = editor.string as NSString
        storage.beginEditing()
        let body = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        storage.setAttributes([.font: body, .foregroundColor: NSColor.textColor], range: NSRange(location: 0, length: source.length))
        var offset = 0
        while offset < source.length {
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
            offset = NSMaxRange(range)
        }
        storage.endEditing()
        editor.typingAttributes = [.font: body, .foregroundColor: NSColor.textColor]
    }

    func textDidChange(_ notification: Notification) {
        dirty = true
        format()
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: Self.saveDelay, repeats: false) { [weak self] _ in _ = self?.save() }
    }

    func save() -> Bool {
        guard dirty else { return true }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try editor.string.write(to: url, atomically: true, encoding: .utf8)
            dirty = false
            return true
        } catch { NSApp.presentError(error); return false }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { save() }
}
