import AppKit
import Carbon

private final class CaptureTile: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("CaptureTile")
    private static let thumbnailSize = 380
    private static let previews: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 100
        return cache
    }()
    private var operation: Operation?
    private var capture: ScreenCapture?
    private let preview = NSImageView()
    private let label = NSTextField(labelWithString: "")
    override func loadView() {
        let stack = NSStackView(views: [preview, label])
        stack.orientation = .vertical
        stack.wantsLayer = true
        stack.layer?.cornerRadius = 6
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 5, bottom: 5, right: 5)
        preview.imageScaling = .scaleProportionallyUpOrDown
        label.lineBreakMode = .byTruncatingMiddle
        label.font = .preferredFont(forTextStyle: .caption1)
        view = stack
        preview.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -10).isActive = true
        label.widthAnchor.constraint(equalTo: preview.widthAnchor).isActive = true
    }
    func show(_ capture: ScreenCapture) {
        operation?.cancel()
        self.capture = capture
        label.stringValue = capture.name
        view.setAccessibilityLabel(capture.name)
        let key = (capture.url.absoluteString + "#" + String(capture.modified.timeIntervalSinceReferenceDate)) as NSString
        preview.image = Self.cache.object(forKey: key)
        guard preview.image == nil else { return }
        let work = BlockOperation()
        work.addExecutionBlock { [weak work, weak self] in
            guard work?.isCancelled == false, let image = ScreenshotStore.thumbnail(capture, size: Self.thumbnailSize) else { return }
            DispatchQueue.main.async {
                guard let self, self.capture == capture else { return }
                let icon = NSImage(cgImage: image, size: .zero)
                Self.cache.setObject(icon, forKey: key)
                self.preview.image = icon
            }
        }
        operation = work
        Self.previews.addOperation(work)
    }
    override var isSelected: Bool {
        didSet { view.layer?.backgroundColor = (isSelected ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.25) : .quaternaryLabelColor).cgColor }
    }
    override func prepareForReuse() { super.prepareForReuse(); operation?.cancel(); capture = nil; preview.image = nil }
}

final class ScreenshotPicker: NSView, NSCollectionViewDataSource, NSCollectionViewDelegate, NSSearchFieldDelegate {
    let field = NSSearchField()
    let status = NSTextField(labelWithString: "")
    let grid = NSCollectionView()
    private let flow = NSCollectionViewFlowLayout()
    private let scroll = NSScrollView()
    private let quickLook = NSButton(title: FilePreview.title, target: nil, action: nil)
    private let copy = NSButton(title: "Copy", target: nil, action: nil)
    private let paste = NSButton(title: "Paste", target: nil, action: nil)
    private let textButton = NSButton(title: "Copy Text", target: nil, action: nil)
    private static let inset: CGFloat = 16
    private static let tileRatio: CGFloat = 0.72
    private static let columns = 4
    private static let gap: CGFloat = 8
    private let store: ScreenshotStore
    private let queue = OperationQueue()
    private var search: Operation?
    private var all: [ScreenCapture] = []
    private(set) var visible: [ScreenCapture] = []
    private var index = 0
    var changed: ((ScreenCapture, Bool) -> Void)?
    var preview: (([URL], URL) -> Void)?
    var copyText: ((ScreenCapture) -> Void)?
    var selected: ScreenCapture? { visible.indices.contains(index) ? visible[index] : nil }

    init(store: ScreenshotStore, in parent: NSView, canPaste: Bool) {
        self.store = store
        super.init(frame: parent.bounds)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        field.placeholderString = "Search screenshots by name:, text: or date:…"
        field.delegate = self
        field.setAccessibilityLabel(ScreenshotStore.searchTitle)
        flow.minimumInteritemSpacing = Self.gap
        flow.minimumLineSpacing = Self.gap
        grid.collectionViewLayout = flow
        grid.backgroundColors = [.clear]
        grid.register(CaptureTile.self, forItemWithIdentifier: CaptureTile.identifier)
        grid.dataSource = self
        grid.delegate = self
        grid.isSelectable = true
        grid.setAccessibilityLabel("Screenshot results")
        scroll.hasVerticalScroller = true
        scroll.documentView = grid
        scroll.drawsBackground = false
        let header = NSTextField(labelWithString: ScreenshotStore.searchTitle)
        header.font = .preferredFont(forTextStyle: .headline)
        let buttons = NSStackView(views: [status, textButton, quickLook, copy, paste])
        paste.isHidden = !canPaste
        for (button, selector) in [(quickLook, #selector(showPreview)), (copy, #selector(copyItem)), (paste, #selector(pasteItem)), (textButton, #selector(copyRecognized))] {
            button.target = self
            button.action = selector
        }
        status.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [header, field, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.gap
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 14), stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10)])
        for child in [field, scroll, buttons] { child.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        parent.addSubview(self)
        update([])
        status.stringValue = "Finding screenshots…"
        queue.addOperation { [weak self] in
            let result = Result { try store.list() }
            DispatchQueue.main.async {
                guard let self, self.superview != nil else { return }
                do { self.all = try result.get(); self.filter() } catch { self.status.stringValue = error.localizedDescription }
            }
        }
    }
    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        let available = bounds.width - Self.inset * 2 - max(0, scroll.frame.width - scroll.contentSize.width)
        let width = max(1, floor((available - Self.gap * CGFloat(Self.columns)) / CGFloat(Self.columns)))
        let size = NSSize(width: width, height: width * Self.tileRatio)
        if size != flow.itemSize { flow.itemSize = size }
    }
    func stop() { queue.cancelAllOperations(); removeFromSuperview() }
    func controlTextDidChange(_ notification: Notification) { filter() }
    func filter() {
        search?.cancel()
        let filter = screenshotFilter(query: field.stringValue)
        let dates = ScreenshotStore.dates(filter.date)
        guard filter.date.isEmpty || dates != nil else { update([]); status.stringValue = "Use today, yesterday, last week or YYYY-MM-DD."; return }
        let candidates = all.filter { capture in
            (filter.term.isEmpty || capture.name.localizedCaseInsensitiveContains(filter.term)) &&
            (filter.name.isEmpty || capture.name.localizedCaseInsensitiveContains(filter.name)) &&
            (dates.map { $0.start <= capture.date && capture.date < $0.end } ?? true)
        }
        guard !filter.text.isEmpty else { update(candidates); return }
        update([])
        status.stringValue = "Searching text on this Mac…"
        let work = BlockOperation()
        let store = self.store
        work.addExecutionBlock { [weak self, weak work] in
            var matches: [ScreenCapture] = []
            for capture in candidates {
                guard work?.isCancelled == false else { return }
                if (try? store.text(capture))?.localizedCaseInsensitiveContains(filter.text) == true { matches.append(capture) }
            }
            let results = matches
            DispatchQueue.main.async {
                guard work?.isCancelled == false else { return }
                self?.update(results)
            }
        }
        search = work
        queue.addOperation(work)
    }
    private func update(_ values: [ScreenCapture]) {
        visible = values
        index = 0
        grid.reloadData()
        for button in [quickLook, paste, copy, textButton] { button.isEnabled = !values.isEmpty }
        status.stringValue = values.isEmpty ? "No screenshots found" : (values.count == 1 ? "1 screenshot" : String(values.count) + " screenshots")
        if !values.isEmpty { select(0) }
    }
    func select(_ next: Int) {
        guard visible.indices.contains(next) else { return }
        index = next
        grid.selectItems(at: [IndexPath(item: next, section: 0)], scrollPosition: .nearestVerticalEdge)
    }
    @objc func showPreview() { if let selected { preview?(visible.map(\.url), selected.url) } }
    @objc func copyItem() { if let selected { changed?(selected, false) } }
    @objc func pasteItem() { if let selected { changed?(selected, !paste.isHidden) } }
    @objc func copyRecognized() { if let selected { copyText?(selected) } }
    func handle(_ key: Int, modifiers: NSEvent.ModifierFlags) -> Bool {
        if FilePreview.opens(key: key, modifiers: modifiers, listFocused: window?.firstResponder === grid) { showPreview(); return true }
        if modifiers.contains(.command), key == kVK_ANSI_C { copyItem(); return true }
        if [kVK_Return, kVK_ANSI_KeypadEnter].contains(key) { pasteItem(); return true }
        if key == kVK_UpArrow || key == kVK_DownArrow { select(index + (key == kVK_UpArrow ? -Self.columns : Self.columns)); return true }
        if window?.firstResponder === grid && (key == kVK_LeftArrow || key == kVK_RightArrow) { select(index + (key == kVK_LeftArrow ? -1 : 1)); return true }
        return false
    }
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { visible.count }
    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let tile = collectionView.makeItem(withIdentifier: CaptureTile.identifier, for: indexPath) as! CaptureTile
        tile.show(visible[indexPath.item])
        return tile
    }
    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        if let next = indexPaths.first?.item { index = next }
    }
}
