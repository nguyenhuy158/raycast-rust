import Foundation

extension ClipboardHistory {
    func importRaycast(_ rows: [RaycastClipRow]) throws -> Int {
        let entries = try rows.map {
            try ClipboardEntry(importedTexts: $0.items.map(\.text), pinned: $0.pinned, createdAt: $0.createdAt)
        }
        return try mergeImported(entries)
    }
}
