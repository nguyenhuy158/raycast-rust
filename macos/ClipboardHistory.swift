import AppKit
import ImageIO
import Vision

enum ClipboardKind: String, CaseIterable {
    case text = "Text", image = "Images", file = "Files", link = "Links", email = "Emails", color = "Colors"
}

enum ClipboardFormat: String, CaseIterable {
    case plainText = "Paste as Plain Text"
    case png = "Paste as PNG"
    case rtf = "Paste as RTF"
    case html = "Paste as HTML"

    private static let pngPixelLimit = ClipboardEntry.maxBytes / MemoryLayout<UInt32>.size
    private static let htmlIgnored = "//script|//style|//head"

    private var sources: [NSPasteboard.PasteboardType] {
        switch self {
        case .plainText: return [.string, .URL, .rtf, .html]
        case .png: return [.png, .tiff]
        case .rtf: return [.rtf]
        case .html: return [.html]
        }
    }

    func accepts(_ item: [String: Data]) -> Bool {
        sources.contains { item[$0.rawValue] != nil }
    }

    func convert(_ values: [String: Data]) -> NSPasteboardItem? {
        let item = NSPasteboardItem()
        for source in sources {
            guard let data = values[source.rawValue] else { continue }
            switch self {
            case .plainText:
                guard let text = Self.text(data, as: source), item.setString(text, forType: .string) else { continue }
            case .png where source == .tiff:
                guard let image = CGImageSourceCreateWithData(data as CFData, nil),
                      let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
                      let width = properties[kCGImagePropertyPixelWidth] as? Int,
                      let height = properties[kCGImagePropertyPixelHeight] as? Int,
                      width > 0, height > 0, width <= Self.pngPixelLimit / height,
                      let bitmap = CGImageSourceCreateImageAtIndex(image, 0, nil),
                      let png = NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:]),
                      item.setData(png, forType: .png) else { continue }
            default:
                guard item.setData(data, forType: source) else { continue }
            }
            return item
        }
        return nil
    }

    private static func text(_ data: Data, as source: NSPasteboard.PasteboardType) -> String? {
        switch source {
        case .rtf:
            return NSAttributedString(rtf: data, documentAttributes: nil)?.string
        case .html:
            guard let document = try? XMLDocument(data: data, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]) else { return nil }
            for node in (try? document.nodes(forXPath: htmlIgnored)) ?? [] { node.detach() }
            return document.rootElement()?.stringValue?.trimmingCharacters(in: .newlines)
        default:
            let item = NSPasteboardItem()
            guard item.setData(data, forType: source) else { return nil }
            return item.string(forType: source)
        }
    }
}

enum ClipboardRecognitionMode: String, CaseIterable {
    case fast = "Fast"
    case accurate = "Accurate"
    var level: VNRequestTextRecognitionLevel { self == .fast ? .fast : .accurate }
}

enum ClipboardImageText: String, CaseIterable {
    case text = "Copy Text from Image"
    case qr = "Copy Text from QR Code"

    private static let maxDimension = 4096
    private static let lineBreak = "\n"

    var emptyMessage: String {
        switch self {
        case .text: return "No text found in the image"
        case .qr: return "No QR code found in the image"
        }
    }

    func extract(from images: [Data], mode: ClipboardRecognitionMode = .accurate) throws -> String {
        try images.flatMap { data -> [String] in
            try autoreleasepool {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: Self.maxDimension
                ]
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let handler = VNImageRequestHandler(cgImage: image)
                switch self {
                case .text:
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = mode.level
                    try handler.perform([request])
                    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                case .qr:
                    let request = VNDetectBarcodesRequest()
                    request.symbologies = [.qr]
                    try handler.perform([request])
                    return (request.results ?? []).compactMap(\.payloadStringValue)
                }
            }
        }.filter { !$0.isEmpty }.joined(separator: Self.lineBreak)
    }
}

struct ClipboardEntry: Codable, Equatable {
    let id: UUID
    var items: [[String: Data]]
    var copiedAt: Date?
    var lastUsedAt: Date?
    var label: String
    var contentRevision: UUID?
    var editedImportIdentity: ClipboardImportIdentity?
    var pinned: Bool
    var sourceApplicationName: String?
    var customName: String?
    var importedCreatedAt: String?
    var importedPinned: Bool?
    var isDurable: Bool { pinned || importedCreatedAt != nil }
    private static let fractionalDate: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions.insert(.withFractionalSeconds)
        return format
    }()
    private static let date = ISO8601DateFormatter()
    private static let canonicalTimestamp = try! NSRegularExpression(pattern: #"\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?<milliseconds>\.[0-9]{3})?Z\z"#)
    private static let millisecondsGroup = "milliseconds"

    var recordedDate: Date? {
        copiedAt ?? importedCreatedAt.flatMap(Self.parseTimestamp)
    }

    private static func parseTimestamp(_ value: String) -> Date? {
        guard !value.isEmpty else { return nil }
        if #available(macOS 12, *),
           let match = canonicalTimestamp.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) {
            let fractional = match.range(withName: millisecondsGroup).location != NSNotFound
            if let parsed = try? Date.ISO8601FormatStyle(includingFractionalSeconds: fractional).parse(value) { return parsed }
        }
        return fractionalDate.date(from: value) ?? date.date(from: value)
    }
    var displayName: String { customName ?? label }
    private static let emailScheme = "mailto:"
    private static let emailPattern = #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#
    private static let colorPattern = #"^#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"#

    var kind: ClipboardKind {
        let types = items.first ?? [:]
        if types[NSPasteboard.PasteboardType.fileURL.rawValue] != nil { return .file }
        if types[NSPasteboard.PasteboardType.png.rawValue] != nil || types[NSPasteboard.PasteboardType.tiff.rawValue] != nil { return .image }
        let value = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix(Self.emailScheme) { return .email }
        if types[NSPasteboard.PasteboardType.URL.rawValue] != nil || (!value.contains(where: \.isWhitespace) && URL(string: value)?.host != nil) { return .link }
        if value.range(of: Self.emailPattern, options: .regularExpression) != nil { return .email }
        if value.range(of: Self.colorPattern, options: .regularExpression) != nil { return .color }
        return .text
    }

    func matches(_ query: String, kind filter: ClipboardKind?, recognizedText: String = "") -> Bool {
        guard filter == nil || kind == filter else { return false }
        return query.isEmpty || label.localizedCaseInsensitiveContains(query)
            || customName?.localizedCaseInsensitiveContains(query) == true
            || items.dropFirst().contains { item in
                item[NSPasteboard.PasteboardType.string.rawValue].flatMap { String(data: $0, encoding: .utf8) }?.localizedCaseInsensitiveContains(query) == true
            }
            || (!recognizedText.isEmpty && recognizedText.localizedCaseInsensitiveContains(query))
    }


    static let supported: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string, .rtf, .html, .png, .tiff]
    private static let excluded = Set(["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"])
    static let maxBytes = 16 * 1024 * 1024

    init?(board: NSPasteboard) {
        guard let items = board.pasteboardItems else { return nil }
        self.init(items: items)
    }

    init?(items originals: [NSPasteboardItem]) {
        guard !originals.isEmpty, originals.allSatisfy({ Self.excluded.isDisjoint(with: $0.types.map(\.rawValue)) }) else { return nil }
        var encoded = [[String: Data]]()
        var bytes = 0
        for item in originals {
            var types = [String: Data]()
            for type in Self.supported where item.types.contains(type) {
                guard let data = item.data(forType: type), data.count <= Self.maxBytes - bytes else { return nil }
                types[type.rawValue] = data
                bytes += data.count
            }
            guard !types.isEmpty else { return nil }
            encoded.append(types)
        }
        let first = originals[0]
        if let file = first.string(forType: .fileURL).flatMap(URL.init(string:)) {
            label = originals.count == 1 ? file.lastPathComponent : "\(file.lastPathComponent) +\(originals.count - 1)"
        } else if let text = first.string(forType: .string) ?? first.string(forType: .URL) {
            label = text
        } else if first.types.contains(.rtf) || first.types.contains(.html) {
            label = "Rich Text"
        } else {
            label = "Image"
        }
        id = UUID()
        pinned = false
        items = encoded
    }

    init(importedTexts: [String], pinned: Bool, createdAt: String) throws {
        let items = importedTexts.map { [NSPasteboard.PasteboardType.string.rawValue: Data($0.utf8)] }
        try self.init(importedItems: items, pinned: pinned, createdAt: createdAt)
    }

    init(importedItems group: [[String: Data]], pinned: Bool, createdAt: String) throws {
        guard let first = group.first else { throw CocoaError(.fileReadCorruptFile) }
        var bytes = 0
        for item in group {
            guard !item.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            for data in item.values {
                guard !data.isEmpty, data.count <= Self.maxBytes - bytes else { throw CocoaError(.fileReadCorruptFile) }
                bytes += data.count
            }
        }
        id = UUID()
        items = group
        label = first[NSPasteboard.PasteboardType.string.rawValue].flatMap { String(data: $0, encoding: .utf8) } ?? "Rich Text"
        self.pinned = pinned
        importedCreatedAt = createdAt
        importedPinned = pinned
    }

    var byteCount: Int {
        items.reduce(0) { total, types in total + types.values.reduce(0) { $0 + $1.count } }
    }

    var images: [Data] {
        items.compactMap { $0[NSPasteboard.PasteboardType.png.rawValue] ?? $0[NSPasteboard.PasteboardType.tiff.rawValue] }
    }

    private static let snippetSeparator = "\n"
    static let saveAsSnippetTitle = "Save as Snippet"

    var isTextGroup: Bool {
        !items.isEmpty && items.allSatisfy { item in
            item[NSPasteboard.PasteboardType.fileURL.rawValue] == nil &&
                item[NSPasteboard.PasteboardType.png.rawValue] == nil &&
                item[NSPasteboard.PasteboardType.tiff.rawValue] == nil &&
                ClipboardFormat.plainText.accepts(item)
        }
    }

    var editableTexts: [String]? {
        guard isTextGroup else { return nil }
        let parts = items.compactMap { ClipboardFormat.plainText.convert($0)?.string(forType: .string) }
        return parts.count == items.count ? parts : nil
    }

    func snippetText(allowBlank: Bool = false) -> String? {
        guard let parts = editableTexts else { return nil }
        let text = parts.joined(separator: Self.snippetSeparator)
        return !allowBlank && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    var pasteFormats: [ClipboardFormat] {
        ClipboardFormat.allCases.filter { format in items.allSatisfy(format.accepts) }
    }

    func write(to board: NSPasteboard, format: ClipboardFormat? = nil) -> Bool {
        var restored = [NSPasteboardItem]()
        for values in items {
            if let format {
                guard let item = format.convert(values) else { return false }
                restored.append(item)
            } else {
                let item = NSPasteboardItem()
                for (type, data) in values {
                    guard item.setData(data, forType: .init(type)) else { return false }
                }
                restored.append(item)
            }
        }
        guard !restored.isEmpty else { return false }
        board.clearContents()
        return board.writeObjects(restored)
    }
}

final class ClipboardHistory {
    private static let updateHistoryPreference = "clipboardUpdateHistoryAfterAction"
    private static let plainTextPreference = "clipboardPreferPlainText"
    private static let recordingKey = "clipboardCaptureEnabled"
    private static let exclusionsKey = "clipboardExcludedApplications"
    private static let initialExclusions = ["com.apple.Passwords", "com.apple.keychainaccess"]
    private static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")
    private let defaults: UserDefaults
    private let foreground: () -> String?
    private var activationObserver: NSObjectProtocol?
    private var previousForeground: String?
    private(set) var excludedApplications: [String]
    private var excludedIDs: Set<String>
    enum Retention: String, CaseIterable {
        case session = "Current Session"
        case day = "1 Day"
        case week = "1 Week"
        case month = "1 Month"
        case quarter = "3 Months"
        case halfYear = "6 Months"
        case year = "1 Year"
        case unlimited = "Unlimited"

        static let title = "Keep history for"
        fileprivate static let key = "clipboardCaptureRetention"

        func expiration(of entry: ClipboardEntry) -> Date? {
            guard !entry.isDurable, let copied = entry.copiedAt else { return nil }
            let span: DateComponents
            switch self {
            case .day: span = DateComponents(day: 1)
            case .week: span = DateComponents(day: 7)
            case .month: span = DateComponents(month: 1)
            case .quarter: span = DateComponents(month: 3)
            case .halfYear: span = DateComponents(month: 6)
            case .year: span = DateComponents(year: 1)
            case .session, .unlimited: return nil
            }
            return Calendar.current.date(byAdding: span, to: copied)
        }
    }

    private(set) var retention: Retention
    private let now: () -> Date
    private var expirationTimer: Timer?
    private static let expirationRetryDelay: TimeInterval = 60

    func setRetention(_ policy: Retention) throws {
        guard policy != retention else { return }
        let kept = retaining(entries, policy: policy)
        try storeDurable(kept, policy: policy)
        defaults.set(policy.rawValue, forKey: Retention.key)
        retention = policy
        entries = kept
        changed?()
    }

    private func retaining(_ items: [ClipboardEntry], policy: Retention) -> [ClipboardEntry] {
        let date = now()
        return items.filter { policy.expiration(of: $0).map { $0 > date } ?? true }
    }

    private func scheduleExpiration(after interval: TimeInterval) {
        expirationTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in self?.expireCaptures() }
    }

    private func scheduleExpiration() {
        expirationTimer?.invalidate()
        expirationTimer = nil
        guard retention != .session, retention != .unlimited,
              let next = entries.compactMap(retention.expiration).min() else { return }
        scheduleExpiration(after: max(0, next.timeIntervalSince(now())))
    }

    func expireCaptures() {
        let kept = retaining(entries, policy: retention)
        guard kept.count != entries.count else { scheduleExpiration(); return }
        do { try storeDurable(kept) }
        catch {
            expirationTimer?.invalidate()
            scheduleExpiration(after: Self.expirationRetryDelay)
            return
        }
        entries = kept
        changed?()
    }

    enum PrimaryAction: String, CaseIterable {
        case paste = "Paste to Active App"
        case copy = "Copy to Clipboard"
        static let label = "Clipboard Primary Action"
        fileprivate static let preference = "clipboardPrimaryAction"
        var alternate: Self { self == .paste ? .copy : .paste }
    }
    var primaryAction: PrimaryAction {
        get { defaults.string(forKey: PrimaryAction.preference).flatMap(PrimaryAction.init(rawValue:)) ?? .paste }
        set { defaults.set(newValue.rawValue, forKey: PrimaryAction.preference) }
    }
    var updatesHistoryAfterAction: Bool {
        get { defaults.bool(forKey: Self.updateHistoryPreference) }
        set { defaults.set(newValue, forKey: Self.updateHistoryPreference) }
    }
    var prefersPlainText: Bool {
        get { defaults.bool(forKey: Self.plainTextPreference) }
        set { defaults.set(newValue, forKey: Self.plainTextPreference) }
    }
    private static let recognitionPreference = "clipboardTextRecognition"
    private static let recognitionModePreference = "clipboardRecognitionMode"
    var recognizesImages: Bool {
        get { defaults.object(forKey: Self.recognitionPreference) as? Bool ?? true }
        set {
            guard newValue != recognizesImages else { return }
            defaults.set(newValue, forKey: Self.recognitionPreference)
            resetImageIndex()
        }
    }
    var recognitionMode: ClipboardRecognitionMode {
        get { defaults.string(forKey: Self.recognitionModePreference).flatMap(ClipboardRecognitionMode.init(rawValue:)) ?? .accurate }
        set {
            guard newValue != recognitionMode else { return }
            defaults.set(newValue.rawValue, forKey: Self.recognitionModePreference)
            resetImageIndex()
        }
    }
    var recordingEnabled: Bool { defaults.bool(forKey: Self.recordingKey) }
    private static let entryLimit = 100
    private static let byteLimit = 64 * 1024 * 1024
    private static let interval: TimeInterval = 0.5
    private let board: NSPasteboard
    let archive: URL
    private var archiveReadError: Error?
    var pasteboardVersion: Int { board.changeCount }
    private var observed: Int
    private var timer: Timer?
    private var recognizing = false
    private static let indexedCharacterLimit = 32 * 1024
    private var indexedText = [UUID: String]()
    private var pendingImages = [ClipboardEntry]()
    private var indexingID: UUID?
    private var indexingTask: BlockOperation?
    private let imageIndexQueue: OperationQueue
    private var latestDisplayDate = Date.distantPast
    private var chronologicalOrder = [Int]()
    private var displayOrder = [Int]()
    private var filterKinds: [ClipboardKind]?
    private(set) var entries: [ClipboardEntry] {
        didSet {
            filterKinds = nil
            updateDisplayOrder()
            updateImageIndex()
            scheduleExpiration()
        }
    }
    var changed: (() -> Void)?
    var active: Bool { timer != nil }

    init(board: NSPasteboard = .general, archive: URL, defaults: UserDefaults = .standard, imageIndexQueue: OperationQueue = OperationQueue(),
         now: @escaping () -> Date = Date.init, foreground: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }) {
        self.defaults = defaults
        self.now = now
        retention = defaults.string(forKey: Retention.key).flatMap(Retention.init(rawValue:)) ?? .session
        self.foreground = foreground
        self.imageIndexQueue = imageIndexQueue
        imageIndexQueue.qualityOfService = .utility
        imageIndexQueue.maxConcurrentOperationCount = 1
        excludedApplications = defaults.stringArray(forKey: Self.exclusionsKey) ?? Self.initialExclusions
        excludedIDs = Set(excludedApplications.map { $0.lowercased() })
        self.board = board
        self.archive = archive
        observed = board.changeCount
        do {
            let saved = try PropertyListDecoder().decode([ClipboardEntry].self, from: Data(contentsOf: archive))
            entries = retention == .session ? saved.filter(\.isDurable) : saved
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            entries = []
        } catch {
            archiveReadError = error
            entries = []
        }
        updateDisplayOrder()
        updateImageIndex()
        if retention != .session && retention != .unlimited { expireCaptures() }
    }

    private func updateDisplayOrder() {
        let dated = entries.enumerated().map { index, entry in
            let copied = entry.recordedDate ?? .distantPast
            return (index: index, copied: copied, activity: max(copied, entry.lastUsedAt ?? copied))
        }
        chronologicalOrder = dated.sorted { left, right in
            if left.copied == right.copied { return left.index < right.index }
            return left.copied > right.copied
        }.map(\.index)
        let recentOrder: [Int]
        if dated.contains(where: { $0.activity != $0.copied }) {
            recentOrder = dated.sorted { left, right in
                if left.activity == right.activity { return left.index < right.index }
                return left.activity > right.activity
            }.map(\.index)
        } else {
            recentOrder = chronologicalOrder
        }
        latestDisplayDate = recentOrder.first.map { dated[$0].activity } ?? .distantPast
        displayOrder = recentOrder.filter { entries[$0].pinned } + recentOrder.filter { !entries[$0].pinned }
    }

    func snippetHistory() -> (Int) -> String? {
        guard recordingEnabled, active else { return { _ in nil } }
        capture()
        return { [entries, chronologicalOrder] offset in
            guard chronologicalOrder.indices.contains(offset) else { return nil }
            return entries[chronologicalOrder[offset]].snippetText(allowBlank: true)
        }
    }

    func results(matching query: String, kind: ClipboardKind?) -> [ClipboardEntry] {
        if kind != nil && filterKinds == nil { filterKinds = entries.map(\.kind) }
        return displayOrder.compactMap { index in
            if let kind, filterKinds?[index] != kind { return nil }
            let entry = entries[index]
            return entry.matches(query, kind: nil, recognizedText: indexedText[entry.id] ?? "") ? entry : nil
        }
    }

    private func resetImageIndex() {
        indexingTask?.cancel()
        indexingTask = nil
        indexingID = nil
        indexedText.removeAll()
        pendingImages.removeAll()
        updateImageIndex()
        changed?()
    }

    private func updateImageIndex() {
        guard recognizesImages else { return }
        let liveIDs = Set(entries.map(\.id))
        indexedText = indexedText.filter { liveIDs.contains($0.key) }
        pendingImages = entries.reversed().filter {
            $0.id != indexingID && indexedText[$0.id] == nil && !$0.images.isEmpty
        }
        indexNextImage()
    }

    private func indexNextImage() {
        guard indexingID == nil, let entry = pendingImages.popLast() else { return }
        let id = entry.id
        let images = entry.images
        let mode = recognitionMode
        let operation = BlockOperation()
        indexingID = id
        indexingTask = operation
        operation.addExecutionBlock { [weak self, weak operation] in
            guard let operation else { return }
            var text = ""
            for image in images {
                guard !operation.isCancelled, text.count < Self.indexedCharacterLimit else { break }
                guard let recognized = try? ClipboardImageText.text.extract(from: [image], mode: mode), !recognized.isEmpty else { continue }
                if !text.isEmpty { text.append(" ") }
                text += recognized.prefix(Self.indexedCharacterLimit - text.count)
            }
            let recognized = text
            DispatchQueue.main.async { [weak self] in
                guard let self, self.indexingTask === operation, !operation.isCancelled else { return }
                self.indexingTask = nil
                self.indexingID = nil
                if self.entries.contains(where: { $0.id == id }) {
                    self.indexedText[id] = recognized
                    if !recognized.isEmpty { self.changed?() }
                }
                self.indexNextImage()
            }
        }
        imageIndexQueue.addOperation(operation)
    }

    func setRecording(_ enabled: Bool) {
        if enabled { start() } else { stop() }
        defaults.set(active, forKey: Self.recordingKey)
        changed?()
    }

    func setExcluded(_ id: String, excluded: Bool) {
        let key = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, excludedIDs.contains(key.lowercased()) != excluded else { return }
        if excluded { excludedApplications.append(key) }
        else { excludedApplications.removeAll { $0.caseInsensitiveCompare(key) == .orderedSame } }
        excludedApplications.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        excludedIDs = Set(excludedApplications.map { $0.lowercased() })
        defaults.set(excludedApplications, forKey: Self.exclusionsKey)
        observed = board.changeCount
    }

    private func excluded(_ id: String?) -> Bool {
        id.map { excludedIDs.contains($0.lowercased()) } ?? false
    }

    func foregroundChanged(to id: String?) {
        if excluded(previousForeground) || excluded(id) { observed = board.changeCount }
        previousForeground = id
    }

    private func permitsCapture(_ items: [NSPasteboardItem]) -> Bool {
        guard !excludedIDs.isEmpty else { return true }
        let current = foreground()
        guard !excluded(current) else { return false }
        return items.allSatisfy { item in
            guard item.types.contains(Self.sourceType) else { return current != nil }
            guard let source = item.string(forType: Self.sourceType), !source.isEmpty else { return false }
            return !excluded(source)
        }
    }

    private func sourceApplication(_ items: [NSPasteboardItem]) -> String? {
        guard let first = items.first?.string(forType: Self.sourceType), !first.isEmpty,
              items.dropFirst().allSatisfy({ $0.string(forType: Self.sourceType) == first }),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: first),
              let app = Bundle(url: url), app.bundleIdentifier?.caseInsensitiveCompare(first) == .orderedSame else { return nil }
        return app.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
            app.object(forInfoDictionaryKey: "CFBundleName") as? String ?? url.deletingPathExtension().lastPathComponent
    }

    func start() {
        guard !active else { return }
        observed = board.changeCount
        previousForeground = foreground()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.foregroundChanged(to: app?.bundleIdentifier)
        }
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in self?.capture() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        previousForeground = nil
    }

    deinit { expirationTimer?.invalidate(); stop() }

    func capture() {
        let version = board.changeCount
        guard version != observed else { return }
        observed = version
        guard let items = board.pasteboardItems, permitsCapture(items), board.changeCount == version,
              let entry = ClipboardEntry(items: items), board.changeCount == version else { return }
        let source = sourceApplication(items)
        guard board.changeCount == version else { return }
        var next = entries
        var newest = entry
        if let index = next.firstIndex(where: { $0.items == entry.items }) {
            newest = next.remove(at: index)
        }
        newest.sourceApplicationName = source
        let copied = now()
        newest.copiedAt = copied
        let followsPromotion = latestDisplayDate >= copied && entries.contains { $0.lastUsedAt != nil }
        newest.lastUsedAt = followsPromotion ? nextDisplayDate(copied) : nil
        next.insert(newest, at: 0)
        var size = 0
        var recentCount = 0
        let retained = next.filter { item in
            if item.pinned { return false }
            if item.isDurable { return true }
            guard recentCount < Self.entryLimit else { return false }
            recentCount += 1
            let bytes = item.byteCount
            guard size + bytes <= Self.byteLimit else { return false }
            size += bytes
            return true
        }
        let result = next.filter(\.pinned) + retained
        if newest.isDurable || retention != .session {
            do { try storeDurable(result) } catch { return }
        }
        entries = result
        changed?()
    }

    func togglePin(_ id: UUID) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        var next = entries
        next[index].pinned.toggle()
        try storeDurable(next)
        entries = next
        changed?()
    }

    func rename(_ id: UUID, to name: String) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        var next = entries
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        next[index].customName = trimmed.isEmpty ? nil : trimmed
        if next[index].isDurable || retention != .session { try storeDurable(next) }
        entries = next
        changed?()
    }

    enum EditError: LocalizedError {
        case stale, tooLarge
        var errorDescription: String? {
            switch self {
            case .stale: return "The entry changed. Reopen the editor to try again."
            case .tooLarge: return "The edit exceeds the clipboard size limit."
            }
        }
    }

    func editContent(_ original: ClipboardEntry, texts: [String]) throws {
        guard let index = entries.firstIndex(where: { $0.id == original.id }),
              entries[index].items == original.items, let prior = original.editableTexts,
              prior.count == texts.count else { throw EditError.stale }
        var edited = entries[index]
        var size = 0
        for offset in texts.indices {
            let text = texts[offset]
            if !text.utf8.elementsEqual(prior[offset].utf8) {
                guard text.utf8.count <= ClipboardEntry.maxBytes - size else { throw EditError.tooLarge }
                let data = Data(text.utf8)
                var representations = [NSPasteboard.PasteboardType.string.rawValue: data]
                let urlType = NSPasteboard.PasteboardType.URL.rawValue
                if edited.items[offset][urlType] != nil, !text.contains(where: \.isWhitespace),
                   let url = URL(string: text), url.scheme != nil {
                    representations[urlType] = data
                }
                edited.items[offset] = representations
            }
            for bytes in edited.items[offset].values {
                guard bytes.count <= ClipboardEntry.maxBytes - size else { throw EditError.tooLarge }
                size += bytes.count
            }
        }
        guard original.items != edited.items else { return }
        if edited.importedCreatedAt != nil, edited.editedImportIdentity == nil {
            edited.editedImportIdentity = ClipboardImportIdentity(original.items)
        }
        edited.contentRevision = UUID()
        edited.label = texts[0]
        var next = entries
        next[index] = edited
        if !edited.isDurable && next.lazy.filter({ !$0.isDurable }).reduce(0, { $0 + $1.byteCount }) > Self.byteLimit {
            throw EditError.tooLarge
        }
        if edited.isDurable || retention != .session { try storeDurable(next) }
        entries = next
        changed?()
    }

    func remove(_ id: UUID) throws {
        try remove([id])
    }

    func remove(_ selection: ClipboardDeletion) throws {
        let matching = entries.filter { selection.entries.contains(ClipboardDeletion.Entry($0)) }
        try remove(Set(matching.map(\.id)))
    }

    private func remove(_ ids: Set<UUID>) throws {
        guard !ids.isEmpty else { return }
        let next = entries.filter { !ids.contains($0.id) }
        guard next.count != entries.count else { return }
        if retention != .session || entries.contains(where: { ids.contains($0.id) && $0.isDurable }) {
            try storeDurable(next)
        }
        entries = next
        changed?()
    }

    func mergeImported(_ incoming: [ClipboardEntry]) throws -> Int {
        struct SourceKey: Hashable {
            let createdAt: String
            let digest: Data
        }
        func keys(_ entry: ClipboardEntry, date: String) -> (SourceKey, SourceKey?) {
            let identity = entry.editedImportIdentity ?? ClipboardImportIdentity(entry.items)
            return (SourceKey(createdAt: date, digest: identity.full), identity.plain.map { SourceKey(createdAt: date, digest: $0) })
        }
        var enrichedSources: [SourceKey: Int] = [:]
        var next = entries
        var sources: [SourceKey: Int] = [:]
        var local: [[[String: Data]]: Int] = [:]
        for (index, entry) in next.enumerated() {
            if let date = entry.importedCreatedAt {
                let (key, plain) = keys(entry, date: date)
                sources[key] = index
                if let plain { enrichedSources[plain] = index }
            } else {
                local[entry.items] = index
            }
        }
        var updated = false
        var added = 0
        for entry in incoming {
            guard let date = entry.importedCreatedAt else { throw CocoaError(.fileReadCorruptFile) }
            let (key, plain) = keys(entry, date: date)
            let upgrade = plain.flatMap { sources[$0] }
            if let index = sources[key] ?? upgrade ?? enrichedSources[key] {
                if let plain, upgrade == index, sources[key] == nil {
                    if next[index].editedImportIdentity == nil {
                        next[index].items = entry.items
                    } else {
                        next[index].editedImportIdentity = ClipboardImportIdentity(entry.items)
                    }
                    sources.removeValue(forKey: plain)
                    sources[key] = index
                    enrichedSources[plain] = index
                    updated = true
                }
                if entry.pinned && next[index].importedPinned != true {
                    next[index].pinned = true
                    next[index].importedPinned = true
                    updated = true
                }
                continue
            }
            if let index = local.removeValue(forKey: entry.items) {
                next[index].pinned = next[index].pinned || entry.pinned
                next[index].importedPinned = entry.pinned
                next[index].importedCreatedAt = date
                sources[key] = index
            } else {
                sources[key] = next.count
                next.append(entry)
                added += 1
            }
            if let plain { enrichedSources[plain] = sources[key] }
            updated = true
        }
        if updated {
            let retained = next.filter(\.pinned) + next.filter { !$0.pinned }
            try storeDurable(retained)
            entries = retained
            changed?()
        }
        return added
    }

    private func storeDurable(_ list: [ClipboardEntry], policy: Retention? = nil) throws {
        if let archiveReadError { throw archiveReadError }
        let directory = archive.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode((policy ?? retention) == .session ? list.filter(\.isDurable) : list).write(to: archive, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archive.path)
    }

    func copyImageText(_ mode: ClipboardImageText, from entry: ClipboardEntry, report: @escaping (String) -> Void) {
        guard !recognizing else { report("Image recognition in progress…"); return }
        let initialChange = board.changeCount
        let images = entry.images
        let preference = recognitionMode
        recognizing = true
        report("Reading image…")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try mode.extract(from: images, mode: preference) }
            DispatchQueue.main.async {
                self.recognizing = false
                switch result {
                case .success(let text):
                    guard !text.isEmpty else { report(mode.emptyMessage); return }
                    guard self.board.changeCount == initialChange else {
                        report("Clipboard changed. Run the action again to copy.")
                        return
                    }
                    self.board.clearContents()
                    let written = self.board.setString(text, forType: .string)
                    self.observed = self.board.changeCount
                    report(written ? "Copied" : "Copy failed")
                case .failure(let error): report(error.localizedDescription)
                }
            }
        }
    }

    private func nextDisplayDate(_ now: Date) -> Date {
        max(now, Date(timeIntervalSinceReferenceDate: latestDisplayDate.timeIntervalSinceReferenceDate.nextUp))
    }

    func recordAction(on id: UUID) throws {
        guard updatesHistoryAfterAction, let index = entries.firstIndex(where: { $0.id == id }) else { return }
        var next = entries
        next[index].lastUsedAt = nextDisplayDate(Date())
        let durable = next[index].isDurable
        if !durable {
            let used = next.remove(at: index)
            next.insert(used, at: next.firstIndex(where: { !$0.pinned }) ?? next.endIndex)
        }
        if durable || retention != .session { try storeDurable(next) }
        entries = next
        changed?()
    }

    func restore(_ entry: ClipboardEntry, for action: PrimaryAction) -> Bool {
        if action == .paste, prefersPlainText, entry.isTextGroup, restore(entry, format: .plainText) { return true }
        return restore(entry)
    }

    func restore(_ entry: ClipboardEntry, format: ClipboardFormat? = nil) -> Bool {
        guard entry.write(to: board, format: format) else { return false }
        observed = board.changeCount
        return true
    }
}
