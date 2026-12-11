import AppKit
import CryptoKit

struct ClipboardImportIdentity: Codable, Equatable {
    let full: Data
    let plain: Data?

    init(_ items: [[String: Data]]) {
        full = Self.digest(items)
        let type = NSPasteboard.PasteboardType.string.rawValue
        let text = items.compactMap { item in item[type].map { [type: $0] } }
        plain = text.count == items.count && items.contains(where: { $0.count > 1 }) ? Self.digest(text) : nil
    }

    static func digest(_ items: [[String: Data]]) -> Data {
        var hash = SHA256()
        func length(_ count: Int) {
            withUnsafeBytes(of: UInt64(count).bigEndian) { hash.update(bufferPointer: $0) }
        }
        length(items.count)
        for item in items {
            length(item.count)
            for (type, bytes) in item.sorted(by: { $0.key < $1.key }) {
                length(type.utf8.count)
                hash.update(data: Data(type.utf8))
                length(bytes.count)
                hash.update(data: bytes)
            }
        }
        return Data(hash.finalize())
    }
}

extension ClipboardHistory {
    func importRaycast(_ rows: [RaycastClipRow]) throws -> Int {
        let entries = try rows.map { row in
            let items = row.items.map { item in
                [NSPasteboard.PasteboardType.string.rawValue: item.text,
                 NSPasteboard.PasteboardType.html.rawValue: item.html,
                 NSPasteboard.PasteboardType.rtf.rawValue: item.rtf].compactMapValues { $0.map { Data($0.utf8) } }
            }
            return try ClipboardEntry(importedItems: items, pinned: row.pinned, createdAt: row.createdAt)
        }
        return try mergeImported(entries)
    }
}
