import AppKit

final class ClipboardContentEditor: NSObject {
    static let title = "Edit Content"
    private static let size = NSSize(width: 420, height: 140)
    private let picker = NSPopUpButton()
    private let scroll = NSTextView.scrollableTextView()
    private var texts: [String]
    private var selected = 0

    init(_ texts: [String]) {
        self.texts = texts
        super.init()
    }

    private var textView: NSTextView { scroll.documentView as! NSTextView }

    func show(in window: NSWindow, save: @escaping ([String]) -> Void) {
        let alert = NSAlert()
        alert.messageText = Self.title
        alert.informativeText = "Changed items are saved as plain text. Edited links keep a URL format when valid."
        let stack = NSStackView()
        stack.orientation = .vertical
        if texts.count > 1 {
            picker.addItems(withTitles: texts.indices.map { "Item \($0 + 1) of \(texts.count)" })
            picker.setAccessibilityLabel("Clipboard item")
            picker.target = self
            picker.action = #selector(switchItem)
            stack.addArrangedSubview(picker)
        }
        stack.addArrangedSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: Self.size.width),
            scroll.heightAnchor.constraint(equalToConstant: Self.size.height)
        ])
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.setAccessibilityLabel("Clipboard content")
        textView.string = texts[selected]
        stack.frame.size = stack.fittingSize
        alert.accessoryView = stack
        alert.window.initialFirstResponder = textView
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            self.texts[self.selected] = self.textView.string
            save(self.texts)
        }
    }

    @objc private func switchItem() {
        texts[selected] = textView.string
        selected = picker.indexOfSelectedItem
        textView.string = texts[selected]
        textView.undoManager?.removeAllActions()
    }
}
