import AppKit
import CoreServices
import ImageIO
import UniformTypeIdentifiers

struct ScreenCapture: Hashable {
    let url: URL
    let date: Date
    let modified: Date
    let size: Int
    var name: String { url.lastPathComponent }
}

final class ScreenshotStore {
    static let searchTitle = "Search Screenshots"
    static let latestTitle = "Paste Latest Screenshot"
    static let maxBytes = 64 * 1024 * 1024
    private static let maxPixels = 32 * 1024 * 1024
    private static let recognizedLimit = 256
    private static let captureAttribute = "com.apple.metadata:kMDItemIsScreenCapture"
    private static let markerMaxBytes = 1024
    private static let captureFlag = "kMDItemIsScreenCapture == 1"
    private static let prefixes = ["screenshot ", "screen shot ", "bildschirmfoto ", "capture d’écran ", "capture d'écran ", "cleanshot "]
    private let scopes: [URL]
    private let recognized = NSCache<NSString, NSString>()

    static func defaultScopes() -> [URL] {
        let system = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)
        guard let system, !system.isEmpty else { return desktop }
        return Array(Set(desktop + [URL(fileURLWithPath: (system as NSString).expandingTildeInPath)]))
    }

    init(scopes: [URL] = ScreenshotStore.defaultScopes()) {
        self.scopes = scopes
        recognized.countLimit = Self.recognizedLimit
    }

    private static func hasMarker(_ url: URL) -> Bool {
        let length = getxattr(url.path, captureAttribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard length > 0, length <= markerMaxBytes else { return false }
        var data = Data(count: length)
        let count = data.withUnsafeMutableBytes { getxattr(url.path, captureAttribute, $0.baseAddress, length, 0, XATTR_NOFOLLOW) }
        guard count == length else { return false }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? Bool == true
    }

    func list() throws -> [ScreenCapture] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .creationDateKey,
            .contentModificationDateKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey]
        var urls = Set<URL>()
        var indexed = Set<URL>()
        if !scopes.isEmpty,
           let query = MDQueryCreate(nil, Self.captureFlag as CFString, [kMDItemPath!] as CFArray, nil) {
            MDQuerySetSearchScope(query, scopes.map(\.path) as CFArray, 0)
            if MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)),
               let paths = MDQueryCopyValuesOfAttribute(query, kMDItemPath) as? [String] {
                indexed = Set(paths.map { URL(fileURLWithPath: $0).standardizedFileURL })
                urls = indexed
            }
        }
        var readable = false
        var lastError: Error?
        for folder in scopes {
            do {
                let children = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
                urls.formUnion(children.map(\.standardizedFileURL))
                readable = true
            } catch { lastError = error }
        }
        if !readable && urls.isEmpty, let lastError { throw lastError }
        return urls.compactMap { url -> ScreenCapture? in
            guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
                  let resource = try? url.resourceValues(forKeys: keys), resource.isRegularFile == true,
                  resource.isSymbolicLink != true, resource.ubiquitousItemDownloadingStatus != .notDownloaded,
                  let size = resource.fileSize, size > 0,
                  let modified = resource.contentModificationDate else { return nil }
            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
            let name = url.lastPathComponent.lowercased()
            guard indexed.contains(url) || Self.prefixes.contains(where: name.hasPrefix) ||
                    Self.hasMarker(url) else { return nil }
            return ScreenCapture(url: url, date: resource.creationDate ?? modified, modified: modified, size: size)
        }.sorted { $0.date == $1.date ? $0.url.path < $1.url.path : $0.date > $1.date }
    }

    static func dates(_ value: String, now: Date = Date(), calendar: Calendar = .current) -> DateInterval? {
        let day = calendar.startOfDay(for: now)
        let unit: Calendar.Component
        let offset: Int
        switch value.lowercased() {
        case "today": unit = .day; offset = 0
        case "yesterday": unit = .day; offset = -1
        case "this week": unit = .weekOfYear; offset = 0
        case "last week": unit = .weekOfYear; offset = -1
        case "this month": unit = .month; offset = 0
        case "last month": unit = .month; offset = -1
        default:
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd"
            guard let date = formatter.date(from: value), formatter.string(from: date) == value else { return nil }
            return calendar.dateInterval(of: .day, for: date)
        }
        guard let date = calendar.date(byAdding: unit, value: offset, to: day) else { return nil }
        return calendar.dateInterval(of: unit, for: date)
    }

    private static func locallyReadable(_ capture: ScreenCapture) -> Bool {
        var info = stat()
        return lstat(capture.url.path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG &&
            info.st_flags & UInt32(SF_DATALESS) == 0 && info.st_size > 0 && info.st_size <= maxBytes
    }

    func text(_ capture: ScreenCapture) throws -> String {
        let key = (capture.url.path + String(capture.modified.timeIntervalSinceReferenceDate) + String(capture.size)) as NSString
        if let cached = recognized.object(forKey: key) { return cached as String }
        guard Self.locallyReadable(capture) else { throw CocoaError(.fileReadUnknown) }
        let data = try Data(contentsOf: capture.url, options: .mappedIfSafe)
        guard data.count <= Self.maxBytes else { throw CocoaError(.fileReadTooLarge) }
        let value = try ClipboardImageText.text.extract(from: [data])
        recognized.setObject(value as NSString, forKey: key)
        return value
    }

    static func thumbnail(_ capture: ScreenCapture, size: Int) -> CGImage? {
        guard locallyReadable(capture), let source = CGImageSourceCreateWithURL(capture.url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: size]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func png(_ capture: ScreenCapture) throws -> Data {
        guard locallyReadable(capture) else { throw CocoaError(.fileReadUnknown) }
        guard let source = CGImageSourceCreateWithURL(capture.url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= maxPixels / height,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }
}
