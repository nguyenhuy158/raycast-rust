import AppKit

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
