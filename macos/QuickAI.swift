import AppKit

final class QuickAI: NSObject, NSWindowDelegate {
    static let title = "Quick AI"
    private enum Layout {
        static let size = NSSize(width: 690, height: 410)
        static let minimum = NSSize(width: 560, height: 320)
        static let horizontalInset: CGFloat = 20
        static let verticalInset: CGFloat = 18
        static let rowSpacing: CGFloat = 12
        static let textInset = NSSize(width: 10, height: 10)
    }
    let window = NSPanel(contentRect: NSRect(origin: .zero, size: Layout.size),
                         styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    let port = NSTextField(string: String(OllamaClient.defaultPort))
    let models = NSPopUpButton()
    let question = NSTextField()
    let output = NSTextView()
    let status = NSTextField(labelWithString: "")
    private let connect = NSButton()
    private let ask = NSButton()
    private let stop = NSButton()
    private let clear = NSButton()
    private var client: OllamaClient?
    private var task: Task<Void, Never>?
    private var generation = UUID()

    override init() {
        super.init()
        window.isReleasedWhenClosed = false
        window.title = Self.title
        window.delegate = self
        window.center()
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = Layout.rowSpacing
        root.edgeInsets = NSEdgeInsets(top: Layout.verticalInset, left: Layout.horizontalInset, bottom: Layout.verticalInset, right: Layout.horizontalInset)
        window.contentView = root
        func button(_ button: NSButton, _ title: String, _ action: Selector) {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        button(connect, "Connect", #selector(toggleConnection))
        button(ask, "Ask", #selector(submit))
        button(stop, "Stop", #selector(cancel))
        button(clear, "Clear", #selector(reset))
        port.setAccessibilityLabel("Ollama port")
        models.setAccessibilityLabel("Local model")
        models.target = self
        models.action = #selector(update)
        let controls = NSStackView(views: [NSTextField(labelWithString: "Ollama · 127.0.0.1 :"), port, connect, models])
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        output.isEditable = false
        output.isRichText = false
        output.textContainerInset = Layout.textInset
        output.font = .systemFont(ofSize: NSFont.systemFontSize)
        output.isVerticallyResizable = true
        output.autoresizingMask = [.width]
        output.textContainer?.widthTracksTextView = true
        scroll.documentView = output
        question.placeholderString = "Ask a question…"
        question.target = self
        question.action = #selector(submit)
        let prompt = NSStackView(views: [question, ask])
        let footer = NSStackView(views: [stop, clear, status])
        for view in [controls, scroll, prompt, footer] { root.addArrangedSubview(view) }
        for view in [prompt, scroll] { view.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Layout.horizontalInset).isActive = true }
        status.lineBreakMode = .byTruncatingTail
        window.minSize = Layout.minimum
        disconnected()
    }

    func open(_ text: String) {
        reset()
        question.stringValue = text
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(question)
    }

    func windowWillClose(_ notification: Notification) { reset() }

    private func disconnected() {
        client = nil
        models.removeAllItems()
        models.addItem(withTitle: "Select local model")
        status.stringValue = "Connect to Ollama on this Mac."
        update()
    }

    @objc private func update() {
        ask.isEnabled = client != nil && models.indexOfSelectedItem > 0 && task == nil
        stop.isEnabled = task != nil
        models.isEnabled = client != nil && task == nil
        port.isEnabled = client == nil && task == nil
        connect.title = client == nil ? "Connect" : "Disconnect"
        connect.isEnabled = task == nil
    }

    @objc func toggleConnection() {
        if client != nil { reset(); disconnected(); return }
        guard let number = UInt16(port.stringValue), number > 0 else {
            status.stringValue = "Enter a valid TCP port."
            return
        }
        let next = OllamaClient(port: number)
        run("Finding local models…") {
            let names = try await next.discover()
            try Task.checkCancellation()
            self.client = next
            self.models.addItems(withTitles: names)
            self.status.stringValue = names.isEmpty ? "No local models installed." : "Choose a local model."
        }
    }

    @objc func submit() {
        guard ask.isEnabled, let client, let model = models.titleOfSelectedItem else { return }
        let prompt = question.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { window.makeFirstResponder(question); return }
        output.string = ""
        let id = generation
        run("Generating…") {
            try await client.answer(model: model, question: prompt) { part in
                guard id == self.generation else { return }
                self.output.textStorage?.append(NSAttributedString(string: part, attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]))
                self.output.scrollToEndOfDocument(nil)
            }
            try Task.checkCancellation()
            self.status.stringValue = "Answer complete."
        }
    }

    private func run(_ message: String, operation: @escaping @MainActor () async throws -> Void) {
        guard task == nil else { return }
        let id = generation
        status.stringValue = message
        task = Task { @MainActor in
            do { try await operation() }
            catch {
                guard generation == id else { return }
                status.stringValue = error.localizedDescription
            }
            guard generation == id else { return }
            task = nil
            update()
        }
        update()
    }

    @objc func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
        status.stringValue = "Stopped."
        update()
    }

    @objc func reset() {
        cancel()
        output.string = ""
        question.stringValue = ""
        status.stringValue = client == nil ? "Connect to Ollama on this Mac." : "Ready."
    }
}
