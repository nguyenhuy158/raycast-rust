import AppKit

enum SequenceCommand: String, CaseIterable {
    case paste = "Paste Sequentially"
    case reset = "Reset Paste Sequence"
}

final class ClipboardSequence {
    enum Timeout: Int, CaseIterable {
        case short = 30, standard = 60, long = 180
        var title: String {
            switch self {
            case .short: return "30 seconds"
            case .standard: return "1 minute"
            case .long: return "3 minutes"
            }
        }
    }

    private static let timeoutKey = "clipboardPasteSequenceTimeout"
    private static let newlineKey = "clipboardPasteSequenceNewline"
    private static let fractionalDate: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions.insert(.withFractionalSeconds)
        return format
    }()
    private static let date = ISO8601DateFormatter()
    private let defaults: UserDefaults
    private let clock: () -> TimeInterval
    private var remaining = ArraySlice<UUID>()
    private var lastPaste: TimeInterval?
    private var version: Int?

    init(defaults: UserDefaults = .standard, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.defaults = defaults
        self.clock = clock
    }

    var timeout: Timeout {
        get { Timeout(rawValue: defaults.integer(forKey: Self.timeoutKey)) ?? .standard }
        set { defaults.set(newValue.rawValue, forKey: Self.timeoutKey) }
    }

    var appendNewline: Bool {
        get { defaults.object(forKey: Self.newlineKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.newlineKey) }
    }

    func reset() {
        remaining = []
        lastPaste = nil
        version = nil
    }

    func paste(from history: ClipboardHistory, send: () -> Void) -> Bool {
        if history.active { history.capture() }
        let now = clock()
        if version != history.pasteboardVersion || lastPaste.map({ now - $0 >= TimeInterval(timeout.rawValue) }) != false {
            let dates = history.entries.map { entry in
                let date = entry.copiedAt ?? entry.importedCreatedAt.flatMap { Self.fractionalDate.date(from: $0) ?? Self.date.date(from: $0) }
                return (entry.id, date ?? .distantPast)
            }
            remaining = dates.sorted { $0.1 > $1.1 }.map { $0.0 }[...]
        }
        while let id = remaining.first {
            guard var entry = history.entries.first(where: { $0.id == id }) else {
                remaining = remaining.dropFirst()
                continue
            }
            if appendNewline { Self.addNewline(to: &entry) }
            guard history.restore(entry) else { return false }
            send()
            remaining = remaining.dropFirst()
            lastPaste = now
            version = history.pasteboardVersion
            return true
        }
        return false
    }

    private static let newline = Data("\n".utf8)
    private static let rtfLine = Data(#"\line "#.utf8)
    private static let rtfEnd = UInt8(ascii: "}")
    private static let htmlLine = "<br>"
    private static let closingTags = ["</body>", "</html>"]

    private static let utf16LE = Data([0xff, 0xfe])
    private static let utf16BE = Data([0xfe, 0xff])

    private static func htmlWithNewline(_ data: Data) -> Data? {
        let encoding: String.Encoding
        if data.starts(with: utf16LE) { encoding = .utf16LittleEndian }
        else if data.starts(with: utf16BE) { encoding = .utf16BigEndian }
        else { encoding = .isoLatin1 }
        guard var string = String(data: data, encoding: encoding) else { return nil }
        let end = closingTags.lazy.compactMap { string.range(of: $0, options: [.caseInsensitive, .backwards])?.lowerBound }.first ?? string.endIndex
        string.insert(contentsOf: htmlLine, at: end)
        return string.data(using: encoding)
    }

    private static func addNewline(to entry: inout ClipboardEntry) {
        guard let index = entry.items.indices.last else { return }
        var item = entry.items[index]
        let type = NSPasteboard.PasteboardType.self
        guard item[type.fileURL.rawValue] == nil, item[type.png.rawValue] == nil, item[type.tiff.rawValue] == nil else { return }
        item[type.string.rawValue]?.append(newline)
        if var rtf = item[type.rtf.rawValue], let end = rtf.lastIndex(of: rtfEnd) {
            rtf.insert(contentsOf: rtfLine, at: end)
            item[type.rtf.rawValue] = rtf
        }
        if let html = item[type.html.rawValue], let updated = htmlWithNewline(html) {
            item[type.html.rawValue] = updated
        }
        entry.items[index] = item
    }
}
