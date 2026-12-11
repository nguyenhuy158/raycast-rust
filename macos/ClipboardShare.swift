import AppKit

enum ClipboardShare {
    static let title = "Share…"
    private static let providerTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .rtf, .html, .URL, .string]
    private static let webSchemes: Set<String> = ["http", "https"]

    static func items(for entry: ClipboardEntry) -> [Any]? {
        guard !entry.items.isEmpty else { return nil }
        var result = [Any]()
        for values in entry.items {
            guard let item = shareItem(values) else { return nil }
            result.append(item)
        }
        return result
    }

    private static func shareItem(_ values: [String: Data]) -> Any? {
        if let data = values[NSPasteboard.PasteboardType.fileURL.rawValue] {
            guard let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return nil }
            return url as NSURL
        }
        if values.count == 1, let data = values[NSPasteboard.PasteboardType.string.rawValue],
           let text = String(data: data, encoding: .utf8) {
            if !text.contains(where: \.isWhitespace), let url = URL(string: text),
               let scheme = url.scheme?.lowercased(), webSchemes.contains(scheme), url.host != nil { return url as NSURL }
            return text as NSString
        }
        if values.count == 1, let data = values[NSPasteboard.PasteboardType.URL.rawValue],
           let url = URL(dataRepresentation: data, relativeTo: nil), url.scheme != nil, !url.isFileURL { return url as NSURL }
        let provider = NSItemProvider()
        for type in providerTypes {
            guard let data = values[type.rawValue] else { continue }
            provider.registerDataRepresentation(forTypeIdentifier: type.rawValue, visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
        }
        return provider.registeredTypeIdentifiers.isEmpty ? nil : provider
    }
}
