import AppKit
import ApplicationServices

struct V1ClipboardPreview {
    struct Item: Equatable {
        let text: String
        let pinned: Bool
    }
    struct Cursor {
        let next: Int
        let label: [String]
        let pinnedGroup: Bool?
        let version: Int
    }
    var cursor: Cursor?
    var items: [Item] = []
    var unsupported = 0
    var unverified = 0
    var limited = false

    mutating func inspect(label: String, pinned: Bool?, isText: Bool, characterCount: Int?, detail: String?, accessibleLength: Int?) {
        guard isText else { unsupported += 1; return }
        guard let pinned, let detail, !detail.isEmpty, label.utf8.elementsEqual(detail.utf8),
              detail.count == characterCount, detail.utf16.count == accessibleLength,
              detail.utf8.count <= ClipboardEntry.maxBytes else { unverified += 1; return }
        items.append(Item(text: detail, pinned: pinned))
    }

    var uniqueCount: Int { Set(items.map { Data($0.text.utf8) }).count }

    func apply(to history: ClipboardHistory, backupDirectory: URL) throws -> Int {
        guard !items.isEmpty else { return 0 }
        let plainType = NSPasteboard.PasteboardType.string.rawValue
        var existing: [Data: [ClipboardEntry]] = [:]
        var edited = [Data: [ClipboardEntry]]()
        for entry in history.entries where entry.items.count == 1 {
            if let identity = entry.editedImportIdentity {
                edited[identity.plain ?? identity.full, default: []].append(entry)
            } else if let item = entry.items.first, item.count == 1, let text = item[plainType] {
                existing[text, default: []].append(entry)
            }
        }
        let unknownDate = ""
        var inputs = [Data: Item]()
        for item in items {
            let key = Data(item.text.utf8)
            if inputs[key]?.pinned != true { inputs[key] = item }
        }
        var emitted = Set<Data>()
        var entries: [ClipboardEntry] = []
        for source in items {
            let bytes = Data(source.text.utf8)
            guard emitted.insert(bytes).inserted, let item = inputs[bytes] else { continue }
            var matches = existing[bytes] ?? []
            if !edited.isEmpty {
                matches += edited[ClipboardImportIdentity.digest([[plainType: bytes]])] ?? []
            }
            let prior = matches.first { $0.importedCreatedAt == unknownDate } ?? (matches.count == 1 ? matches.first : nil)
            if let prior, prior.importedCreatedAt != nil, !item.pinned || prior.importedPinned == true { continue }
            entries.append(try ClipboardEntry(importedTexts: [item.text], pinned: item.pinned, createdAt: prior?.importedCreatedAt ?? unknownDate))
        }
        guard !entries.isEmpty else { return 0 }
        let files = FileManager.default
        let privateDirectory: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try files.createDirectory(at: backupDirectory, withIntermediateDirectories: true, attributes: privateDirectory)
        let backup = backupDirectory.appendingPathComponent(UUID().uuidString)
        let destination: URL
        if files.fileExists(atPath: history.archive.path) {
            destination = backup.appendingPathExtension("plist")
            try files.copyItem(at: history.archive, to: destination)
        } else {
            destination = backup.appendingPathExtension("empty.plist")
            try PropertyListEncoder().encode([ClipboardEntry]()).write(to: destination, options: .atomic)
        }
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        return try history.mergeImported(entries)
    }
}

enum V1ClipboardPosition {
    static func matches(_ expected: [String], _ observed: [String]) -> Bool {
        !expected.isEmpty && expected.count == observed.count && zip(expected, observed).allSatisfy { $0.utf8.elementsEqual($1.utf8) }
    }

    static func verify(expected: [String], mustSelect: Bool, valid: () -> Bool, read: () -> (labels: [String], selected: Bool)?,
                       reveal: () -> Void, wait: () -> Bool) -> Bool {
        guard valid() else { return false }
        if mustSelect { reveal() }
        repeat {
            guard valid(), let row = read() else { return false }
            if matches(expected, row.labels), !mustSelect || row.selected { return valid() }
            reveal()
        } while wait()
        return false
    }

    static func locate(index: Int, count: () -> Int, reveal: (Int) -> Void, wait: () -> Bool) -> Bool {
        guard index >= 0 else { return false }
        var previousCount = 0
        while true {
            let available = count()
            if index < available { return true }
            guard available > 0, available >= previousCount else { return false }
            if available > previousCount { reveal(available - 1) }
            previousCount = available
            guard wait() else { return false }
        }
    }
}

final class RaycastV1Clipboard {
    enum Failure: LocalizedError {
        case permission, unavailable, busy, changed, restore, unsupported, lostFocus, windowClosed, clipboardChanged
        var errorDescription: String? {
            switch self {
            case .permission: return "Allow Raycast Rust in System Settings → Privacy & Security → Accessibility, then retry."
            case .unavailable: return "Install or start Raycast v1 on this Mac."
            case .busy: return "Close other Raycast windows before starting the import."
            case .lostFocus: return "Raycast was no longer the frontmost app."
            case .windowClosed: return "The original Raycast Clipboard History window closed or changed."
            case .clipboardChanged: return "The system clipboard changed during the scan."
            case .changed: return "The selected row or the source list changed during the scan."
            case .restore: return "The original selection could not be verified in Raycast Clipboard History."
            case .unsupported: return "Could not identify the English Raycast v1 Clipboard History view."
            }
        }
    }

    struct Interruption: LocalizedError {
        let cause: Failure
        let restored: Bool
        let lostFocus: Bool

        var errorDescription: String? {
            var message = cause.localizedDescription
            if lostFocus && cause != .lostFocus { message += " Raycast also lost focus." }
            if !restored && cause != .restore { message += " The original selection could not be verified." }
            return message
        }
    }

    static func finishScan(_ result: Result<V1ClipboardPreview, Error>, state: () -> Failure?,
                           restore: () -> Bool, close: () -> Void) throws -> V1ClipboardPreview {
        let scanFailure: Failure?
        switch result {
        case .success: scanFailure = nil
        case let .failure(error): scanFailure = error as? Failure ?? .changed
        }
        let initial = state()
        let canRestore = ![scanFailure, initial].contains(.lostFocus) && ![scanFailure, initial].contains(.windowClosed)
        let restored = canRestore && restore()
        let final = state()
        let lostFocus = initial == .lostFocus || final == .lostFocus
        if restored && final != .lostFocus && final != .windowClosed { close() }
        if let scanFailure {
            throw Interruption(cause: scanFailure, restored: restored, lostFocus: lostFocus || scanFailure == .lostFocus)
        }
        if let reason = initial ?? final { throw Interruption(cause: reason, restored: restored, lostFocus: lostFocus) }
        guard restored else { throw Interruption(cause: .restore, restored: false, lostFocus: lostFocus) }
        return try result.get()
    }

    private enum Key {
        static let children = kAXChildrenAttribute as String
        static let rows = kAXRowsAttribute as String
        static let selected = kAXSelectedRowsAttribute as String
        static let value = kAXValueAttribute as String
        static let role = kAXRoleAttribute as String
        static let windows = kAXWindowsAttribute as String
        static let characters = kAXNumberOfCharactersAttribute as String
    }
    private static let appID = "com.raycast.macos"
    static let actionTitle = "Import Text from Raycast v1…"
    private static let route = URL(string: "raycast://extensions/raycast/clipboard-history/clipboard-history")!
    private static let openTimeout = 4.0
    private static let settleInterval = 0.04
    private static let scanTimeout = 120.0
    private static let rowLimit = 50000
    private static let byteLimit = 64 * 1024 * 1024
    private static let treeDepth = 12
    private static let escapeKey: CGKeyCode = 53
    private static let tableRole = kAXTableRole as String
    private static let staticTextRole = kAXStaticTextRole as String
    private static let imageRole = kAXImageRole as String
    private static let detailRole = kAXTextAreaRole as String
    private static let information = "Information"
    private static let characterLabel = "Characters"
    private static let contentTypeLabel = "Content type"
    private static let textType = "Text"
    private static let pinnedLabel = "Pinned"
    private static let majorVersion = "1."
    private static let versionKey = "CFBundleShortVersionString"
    private let app: NSRunningApplication
    private let root: AXUIElement

    init() throws {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(prompt) else { throw Failure.permission }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.appID).first,
              let url = app.bundleURL, let bundle = Bundle(url: url),
              (bundle.object(forInfoDictionaryKey: Self.versionKey) as? String)?.hasPrefix(Self.majorVersion) == true else { throw Failure.unavailable }
        self.app = app
        root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, Float(Self.openTimeout))
    }

    private func attribute(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, key as CFString, &value) == .success else { return nil }
        return value
    }

    private func children(_ e: AXUIElement, _ key: String = Key.children) -> [AXUIElement] {
        attribute(e, key) as? [AXUIElement] ?? []
    }

    private func role(_ e: AXUIElement) -> String { attribute(e, Key.role) as? String ?? "" }

    private func elements(_ root: AXUIElement, with wanted: String, depth: Int = 0) -> [AXUIElement] {
        let current = role(root)
        if current == wanted { return [root] }
        guard depth < Self.treeDepth, current != Self.tableRole else { return [] }
        return children(root).flatMap { elements($0, with: wanted, depth: depth + 1) }
    }

    private func labels(_ e: AXUIElement) -> [String] {
        elements(e, with: Self.staticTextRole).compactMap { attribute($0, Key.value) as? String }
    }

    private func tables(_ window: AXUIElement) -> (list: AXUIElement, info: AXUIElement)? {
        let tables = elements(window, with: Self.tableRole)
        guard tables.count == 2, let list = tables.first, let info = tables.last,
              children(list, Key.selected).count == 1,
              children(info, Key.rows).contains(where: { labels($0).contains(Self.information) }) else { return nil }
        return (list, info)
    }

    private func select(_ row: AXUIElement, in table: AXUIElement) -> Bool {
        AXUIElementSetAttributeValue(table, Key.selected as CFString, [row] as CFArray) == .success
            && children(table, Key.selected).first.map { CFEqual($0, row) } == true
    }

    private func closeOpenedWindow(_ original: AXUIElement) {
        for _ in 0..<2 {
            guard NSWorkspace.shared.frontmostApplication == app, children(root, Key.windows).contains(where: { CFEqual($0, original) }) else { return }
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: Self.escapeKey, keyDown: down)
                event?.flags = []
                event?.postToPid(app.processIdentifier)
            }
            Thread.sleep(forTimeInterval: Self.settleInterval)
        }
    }

    func scan(resuming previous: V1ClipboardPreview? = nil) throws -> V1ClipboardPreview {
        let wasClosed = children(root, Key.windows).isEmpty
        if wasClosed {
            guard NSWorkspace.shared.open(Self.route) else { throw Failure.unavailable }
        } else {
            guard let window = children(root, Key.windows).first, tables(window) != nil else { throw Failure.busy }
            app.activate(options: [])
        }
        let end = Date().addingTimeInterval(Self.openTimeout)
        var source: AXUIElement?
        var wasFrontmost = false
        repeat {
            if NSWorkspace.shared.frontmostApplication == app { wasFrontmost = true }
            if NSWorkspace.shared.frontmostApplication == app, let window = children(root, Key.windows).first, tables(window) != nil { source = window; break }
            Thread.sleep(forTimeInterval: Self.settleInterval)
        } while Date() < end
        if source == nil && wasFrontmost && NSWorkspace.shared.frontmostApplication != app {
            throw Interruption(cause: .lostFocus, restored: true, lostFocus: true)
        }
        guard let window = source, let (list, info) = tables(window), let original = children(list, Key.selected).first else { throw Failure.unsupported }
        let originalRows = children(list, Key.rows)
        guard let originalIndex = originalRows.firstIndex(where: { CFEqual($0, original) }) else { throw Failure.unsupported }
        let originalLabel = labels(originalRows[originalIndex])
        guard !originalLabel.isEmpty else { throw Failure.unsupported }
        let version = NSPasteboard.general.changeCount
        func state() -> Failure? {
            guard NSWorkspace.shared.frontmostApplication == app else { return .lostFocus }
            guard children(root, Key.windows).contains(where: { CFEqual($0, window) }) else { return .windowClosed }
            return NSPasteboard.general.changeCount == version ? nil : .clipboardChanged
        }
        let result = Result { try collect(window, list: list, info: info, previous: previous, version: version, state: state) }
        return try Self.finishScan(result, state: state, restore: {
            self.verifyPosition(originalIndex, expected: originalLabel, list: list, readLabels: self.labels,
                                mustSelect: true, valid: { self.owns(window) })
        }, close: { if wasClosed { self.closeOpenedWindow(window) } })
    }

    private func owns(_ window: AXUIElement) -> Bool {
        NSWorkspace.shared.frontmostApplication == app && children(root, Key.windows).contains { CFEqual($0, window) }
    }

    private func rowLabels(_ row: AXUIElement) -> [String] {
        children(row).flatMap { children($0) }.filter { role($0) == Self.staticTextRole }.compactMap { attribute($0, Key.value) as? String }
    }

    private func verifyPosition(_ index: Int, expected: [String], list: AXUIElement, readLabels: (AXUIElement) -> [String],
                                mustSelect: Bool, valid: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(Self.openTimeout)
        func wait() -> Bool {
            guard valid(), Date() < deadline else { return false }
            Thread.sleep(forTimeInterval: Self.settleInterval)
            return valid()
        }
        func reveal(_ index: Int) {
            guard valid() else { return }
            let rows = children(list, Key.rows)
            if rows.indices.contains(index) { _ = select(rows[index], in: list) }
        }
        guard valid(), V1ClipboardPosition.locate(index: index, count: { children(list, Key.rows).count }, reveal: reveal, wait: wait) else { return false }
        return V1ClipboardPosition.verify(expected: expected, mustSelect: mustSelect, valid: valid, read: {
            let rows = self.children(list, Key.rows)
            guard rows.indices.contains(index) else { return nil }
            let row = rows[index]
            let selected = self.children(list, Key.selected)
            return (readLabels(row), selected.count == 1 && CFEqual(selected[0], row))
        }, reveal: { reveal(index) }, wait: wait)
    }

    private func collect(_ window: AXUIElement, list: AXUIElement, info: AXUIElement, previous: V1ClipboardPreview?, version: Int, state: () -> Failure?) throws -> V1ClipboardPreview {
        let cursor = previous?.cursor
        var interruption: Failure?
        func ownsSource() -> Bool {
            interruption = interruption ?? state()
            return interruption == nil
        }
        func reason() -> Failure { interruption ?? state() ?? .changed }
        if let cursor {
            guard cursor.version == version else { throw Failure.clipboardChanged }
            guard cursor.next > 0, verifyPosition(cursor.next - 1, expected: cursor.label, list: list, readLabels: rowLabels,
                    mustSelect: false, valid: ownsSource) else { throw reason() }
        }
        if let cursor, let previous, children(list, Key.rows).count == cursor.next {
            let end = Date().addingTimeInterval(Self.openTimeout)
            let rows = children(list, Key.rows)
            guard ownsSource(), rows.indices.contains(cursor.next - 1) else { throw reason() }
            _ = select(rows[cursor.next - 1], in: list)
            while children(list, Key.rows).count == cursor.next {
                guard ownsSource() else { throw reason() }
                if Date() >= end { return previous }
                Thread.sleep(forTimeInterval: Self.settleInterval)
            }
        }
        let deadline = Date().addingTimeInterval(Self.scanTimeout)
        var preview = previous ?? V1ClipboardPreview()
        preview.cursor = nil
        preview.limited = false
        var pinned = cursor?.pinnedGroup
        var start = cursor?.next ?? 0
        var bytes = preview.items.reduce(0) { $0 + $1.text.utf8.count }
        var anchorLabels = cursor?.label ?? []
        var next = start
        while true {
            let rows = children(list, Key.rows)
            if start > 0 {
                guard rows.count >= start else { throw reason() }
                let anchor = rows[start - 1]
                if !V1ClipboardPosition.matches(anchorLabels, rowLabels(anchor)) {
                    guard verifyPosition(start - 1, expected: anchorLabels, list: list, readLabels: rowLabels,
                                         mustSelect: false, valid: ownsSource) else { throw reason() }
                }
            }
            var lastLoaded: Int?
            if start == rows.count {
                guard ownsSource() else { throw reason() }
                return preview
            }
            for index in start..<rows.count {
                guard ownsSource() else { throw reason() }
                guard index < Self.rowLimit, bytes < Self.byteLimit else { preview.limited = true; return preview }
                if Date() >= deadline, next > start || next > (cursor?.next ?? 0) {
                    preview.limited = true
                    preview.cursor = .init(next: next, label: anchorLabels, pinnedGroup: pinned, version: version)
                    return preview
                }
                var row = rows[index]
                var parts = children(row).flatMap { children($0) }
                if !parts.contains(where: { role($0) == Self.staticTextRole }) {
                    _ = select(row, in: list)
                    Thread.sleep(forTimeInterval: Self.settleInterval)
                    let refreshed = children(list, Key.rows)
                    if refreshed.indices.contains(index) { row = refreshed[index]; parts = children(row).flatMap { children($0) } }
                }
                let names = parts.filter { role($0) == Self.staticTextRole }.compactMap { attribute($0, Key.value) as? String }
                if !names.isEmpty {
                    lastLoaded = index
                    next = index + 1
                    anchorLabels = names
                }
                if parts.count == 1, names.count == 1 { pinned = names[0] == Self.pinnedLabel; continue }
                guard parts.contains(where: { role($0) == Self.imageRole }), names.count == 1 else {
                    if !parts.isEmpty { preview.unverified += 1 }
                    continue
                }
                guard ownsSource() else { throw reason() }
                guard select(row, in: list) else { preview.unverified += 1; continue }
                Thread.sleep(forTimeInterval: Self.settleInterval)
                let details = children(info, Key.rows).map(labels)
                let isText = details.contains { $0 == [Self.contentTypeLabel, Self.textType] }
                let count = details.first(where: { $0.first == Self.characterLabel }).flatMap { $0.dropFirst().first }.flatMap { Int($0.filter(\.isNumber)) }
                let area = isText ? elements(window, with: Self.detailRole).first : nil
                let value = area.flatMap { attribute($0, Key.value) as? String }
                let length = area.flatMap { attribute($0, Key.characters) as? Int }
                guard ownsSource(), children(list, Key.selected).first.map({ CFEqual($0, row) }) == true else { throw reason() }
                if let value, value.utf8.count > Self.byteLimit - bytes { preview.limited = true; return preview }
                let prior = preview.items.count
                preview.inspect(label: names[0], pinned: pinned, isText: isText, characterCount: count, detail: value, accessibleLength: length)
                if preview.items.count > prior { bytes += preview.items[prior].text.utf8.count }
            }
            guard let lastLoaded else {
                preview.limited = !rows.dropFirst(start).isEmpty
                return preview
            }
            start = lastLoaded + 1

        }
    }
}
