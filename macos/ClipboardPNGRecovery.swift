import AppKit
import CryptoKit
import Darwin
import ImageIO
import UniformTypeIdentifiers
import zlib

struct ClipboardPNGRecovery {
    static let actionTitle = "Recover PNG Images from Cache Backup…"
    private static let fileExtension = "png"
    private static let pngType = NSPasteboard.PasteboardType.png.rawValue
    private static let stagingLimit = 64 * 1024 * 1024
    private static let thumbnailSize = 128
    private static let pngSignatureSize = 8
    private static let chunkWordSize = MemoryLayout<UInt32>.size
    private static let chunkOverhead = 3 * chunkWordSize
    private static let pngEnd = Data([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
    private static let directoryPermissions = 0o700
    private static let backupPermissions: mode_t = 0o600
    private let images: [(digest: SHA256.Digest, bytes: Data)]
    let duplicates: Int
    let skipped: Int

    init(folder: URL) throws {
        let directory = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw CocoaError(.fileReadNoPermission) }
        defer { close(directory) }
        var staged = [(digest: SHA256.Digest, bytes: Data)]()
        var seen = Set<SHA256.Digest>()
        var bytes = 0
        var duplicates = 0
        var skipped = 0
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where
            (name as NSString).pathExtension.lowercased() == Self.fileExtension {
            let descriptor = openat(directory, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
            guard descriptor >= 0 else { skipped += 1; continue }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            defer { try? handle.close() }
            var info = stat()
            guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_size > 0, info.st_size <= ClipboardEntry.maxBytes,
                  let data = try? handle.read(upToCount: ClipboardEntry.maxBytes + 1),
                  data.count == info.st_size, Self.valid(data) else { skipped += 1; continue }
            let digest = SHA256.hash(data: data)
            guard seen.insert(digest).inserted else { duplicates += 1; continue }
            guard data.count <= Self.stagingLimit - bytes else { throw CocoaError(.fileReadTooLarge) }
            bytes += data.count
            staged.append((digest, data))
        }
        self.images = staged
        self.duplicates = duplicates
        self.skipped = skipped
    }

    private static func valid(_ data: Data) -> Bool {
        guard data.suffix(pngEnd.count) == pngEnd, intactChunks(data),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              let dimensions = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = dimensions[kCGImagePropertyPixelWidth] as? Int,
              let height = dimensions[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return false }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: thumbnailSize,
                                        kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) != nil && CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
    }

    private static func intactChunks(_ data: Data) -> Bool {
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            var offset = pngSignatureSize
            while buffer.count - offset >= chunkOverhead {
                let size = Int(UInt32(bigEndian: buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
                guard size <= buffer.count - offset - chunkOverhead else { return false }
                let payload = offset + chunkWordSize
                let checksum = payload + chunkWordSize + size
                let stored = UInt32(bigEndian: buffer.loadUnaligned(fromByteOffset: checksum, as: UInt32.self))
                let bytes = buffer.bindMemory(to: UInt8.self)
                guard let base = bytes.baseAddress, crc32(0, base + payload, UInt32(chunkWordSize + size)) == stored else { return false }
                offset = checksum + chunkWordSize
            }
            return offset == buffer.count
        }
    }

    private func missing(in history: ClipboardHistory) -> [Data] {
        let existing = Set(history.entries.flatMap { $0.items.compactMap { $0[Self.pngType].map { SHA256.hash(data: $0) } } })
        return images.compactMap { existing.contains($0.digest) ? nil : $0.bytes }
    }

    func preview(in history: ClipboardHistory) -> NSAlert {
        let count = missing(in: history).count
        let alert = NSAlert()
        alert.messageText = "Recover PNG Images?"
        alert.informativeText = """
        New images: \(count). Already in history: \(images.count - count). Duplicate files: \(duplicates). Skipped PNG files: \(skipped).
        Cache files do not identify original pins or copy dates. Recovered images start unpinned with an unknown copy date. Existing entries keep their metadata. Recovery verifies a private history backup before saving.
        """
        if count > 0 { alert.addButton(withTitle: "Recover Images") }
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    func apply(to history: ClipboardHistory, backupDirectory: URL) throws -> Int {
        let entries = try missing(in: history).map { bytes -> ClipboardEntry in
            var entry = try ClipboardEntry(importedItems: [[Self.pngType: bytes]], pinned: false, createdAt: "")
            entry.label = "Image"
            entry.importedPinned = nil
            return entry
        }
        guard !entries.isEmpty else { return 0 }
        let files = FileManager.default
        try files.createDirectory(at: backupDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: Self.directoryPermissions])
        let backup = backupDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("plist")
        let original: Data
        do { original = try Data(contentsOf: history.archive) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            original = try PropertyListEncoder().encode([ClipboardEntry]())
        }
        let descriptor = open(backup.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, Self.backupPermissions)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: original)
        try handle.synchronize()
        try handle.close()
        let readback = try Data(contentsOf: backup)
        guard readback == original else { throw CocoaError(.fileReadCorruptFile) }
        _ = try PropertyListDecoder().decode([ClipboardEntry].self, from: readback)
        return try history.mergeImported(entries)
    }
}
