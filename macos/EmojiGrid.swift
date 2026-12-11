import AppKit

enum EmojiPrimaryAction: String, CaseIterable {
    case paste = "Paste to Active App"
    case copy = "Copy to Clipboard"
    static let label = "Emoji Primary Action"
    private static let key = "emoji.primaryAction"

    static func read(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .paste
    }

    func save(to defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: Self.key) }

    func available(canInsert: Bool) -> Self { canInsert ? self : .copy }
}

private final class EmojiTile: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("EmojiTile")
    private static let cornerRadius: CGFloat = 8
    private static let glyphSize: CGFloat = 29
    private static let highlightAlpha: CGFloat = 0.24
    private let glyph = NSTextField(labelWithString: "")
    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = Self.cornerRadius
        glyph.font = .systemFont(ofSize: Self.glyphSize)
        glyph.alignment = .center
        glyph.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(glyph)
        NSLayoutConstraint.activate([glyph.centerXAnchor.constraint(equalTo: view.centerXAnchor), glyph.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
    }
    func display(_ emoji: EmojiMatch, glyph displayGlyph: String, pinned: Bool) {
        glyph.stringValue = displayGlyph
        view.toolTip = emoji.name
        view.setAccessibilityLabel(emoji.name + (pinned ? ", pinned" : ""))
        paint()
    }
    override var isSelected: Bool { didSet { paint() } }
    private func paint() { view.layer?.backgroundColor = (isSelected ? NSColor.selectedContentBackgroundColor.withAlphaComponent(Self.highlightAlpha) : .quaternaryLabelColor).cgColor }
}

final class EmojiGrid: NSScrollView, NSCollectionViewDataSource, NSCollectionViewDelegate {
    private static let minimumColumns = 6
    private static let maximumColumns = 10
    private static let defaultColumns = 8
    private static let columnKey = "emoji.columns"
    private static let keywordKey = "emoji.keywords"
    private(set) var columns: Int = {
        let saved = UserDefaults.standard.integer(forKey: EmojiGrid.columnKey)
        return (EmojiGrid.minimumColumns...EmojiGrid.maximumColumns).contains(saved) ? saved : EmojiGrid.defaultColumns
    }()
    private var keywords = UserDefaults.standard.dictionary(forKey: EmojiGrid.keywordKey) as? [String: String] ?? [:]
    private lazy var catalog = searchEmoji(query: "")
    private static let inset: CGFloat = 10
    private static let gap: CGFloat = 4
    private static let pinsKey = "emoji.pinned"
    private static let toneKey = "emoji.skinTone"
    private var tone = UserDefaults.standard.integer(forKey: EmojiGrid.toneKey)
    private let grid = NSCollectionView()
    private let flow = NSCollectionViewFlowLayout()
    let groups = NSPopUpButton()
    private var values: [EmojiMatch] = []
    private(set) var selected = 0
    private var pins = Set(UserDefaults.standard.stringArray(forKey: EmojiGrid.pinsKey) ?? [])
    var changed: (() -> Void)?
    var activated: (() -> Void)?

    init() {
        super.init(frame: .zero)
        hasVerticalScroller = true
        autohidesScrollers = true
        drawsBackground = false
        flow.sectionInset = NSEdgeInsets(top: Self.gap, left: Self.inset, bottom: Self.gap, right: Self.inset)
        flow.minimumInteritemSpacing = Self.gap
        flow.minimumLineSpacing = Self.gap
        grid.collectionViewLayout = flow
        grid.dataSource = self
        grid.delegate = self
        grid.isSelectable = true
        grid.backgroundColors = [.clear]
        grid.register(EmojiTile.self, forItemWithIdentifier: EmojiTile.id)
        grid.setAccessibilityLabel("Emoji results")
        let doubleClick = NSClickGestureRecognizer(target: self, action: #selector(open))
        doubleClick.numberOfClicksRequired = 2
        grid.addGestureRecognizer(doubleClick)
        documentView = grid
        groups.addItem(withTitle: "All Categories")
        groups.addItems(withTitles: emojiGroups())
        groups.setAccessibilityLabel("Emoji category")
    }
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let columns = CGFloat(self.columns)
        let available = contentSize.width - Self.inset * 2 - Self.gap * (columns - 1)
        let side = max(1, floor(available / columns))
        let size = NSSize(width: side, height: side)
        if size != flow.itemSize { flow.itemSize = size }
    }
    @objc private func open() { if !grid.selectionIndexPaths.isEmpty { activated?() } }
    func glyph(_ emoji: EmojiMatch) -> String {
        guard tone > 0 else { return emoji.glyph }
        let variants = emojiTones(glyph: emoji.glyph)
        return variants.indices.contains(tone) ? variants[tone] : emoji.glyph
    }
    func setDefaultTone(_ index: Int) {
        tone = index
        UserDefaults.standard.set(index, forKey: Self.toneKey)
        grid.reloadData()
        select(selected)
    }
    func pinned(_ emoji: EmojiMatch) -> Bool { pins.contains(emoji.glyph) }
    func toggle(_ emoji: EmojiMatch) {
        if pinned(emoji) { pins.remove(emoji.glyph) } else { pins.insert(emoji.glyph) }
        UserDefaults.standard.set(pins.sorted(), forKey: Self.pinsKey)
    }
    func adjustColumns(_ delta: Int?) {
        columns = delta.map { min(Self.maximumColumns, max(Self.minimumColumns, columns + $0)) } ?? Self.defaultColumns
        UserDefaults.standard.set(columns, forKey: Self.columnKey)
        needsLayout = true
    }
    func customKeywords(_ emoji: EmojiMatch) -> String { keywords[emoji.glyph] ?? "" }
    func setKeywords(_ text: String, for emoji: EmojiMatch) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        keywords[emoji.glyph] = value.isEmpty ? nil : value
        UserDefaults.standard.set(keywords, forKey: Self.keywordKey)
    }
    func load(_ query: String) -> [EmojiMatch] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var results = term.isEmpty ? catalog : searchEmoji(query: term)
        if !term.isEmpty && !keywords.isEmpty {
            let found = Set(results.map(\.glyph))
            results += catalog.filter { !found.contains($0.glyph) && customKeywords($0).localizedCaseInsensitiveContains(term) }
        }
        let found = results.filter { groups.indexOfSelectedItem == 0 || $0.group == groups.titleOfSelectedItem }
        values = found.filter(pinned) + found.filter { !pinned($0) }
        selected = 0
        grid.reloadData()
        select(0)
        return values
    }
    func select(_ index: Int) {
        guard values.indices.contains(index) else { return }
        selected = index
        grid.selectItems(at: [IndexPath(item: index, section: 0)], scrollPosition: .nearestVerticalEdge)
        changed?()
    }
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { values.count }
    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let tile = collectionView.makeItem(withIdentifier: EmojiTile.id, for: indexPath) as! EmojiTile
        let value = values[indexPath.item]
        tile.display(value, glyph: glyph(value), pinned: pinned(value))
        return tile
    }
    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard let index = indexPaths.first?.item else { return }
        selected = index
        changed?()
    }
}
