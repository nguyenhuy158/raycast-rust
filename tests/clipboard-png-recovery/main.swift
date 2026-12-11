import AppKit
import ImageIO

let app = NSApplication.shared
let files = FileManager.default
let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
let cache = root.appendingPathComponent("Synthetic Cache", isDirectory: true)
let backups = root.appendingPathComponent("History Backups", isDirectory: true)
let archive = root.appendingPathComponent("history.plist")
try files.createDirectory(at: cache, withIntermediateDirectories: true)
defer { try? files.removeItem(at: root) }
let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let history = ClipboardHistory(board: board, archive: archive, defaults: defaults)
history.recognizesImages = false

func png(_ side: Int, gray: CGFloat) -> Data {
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    context.setFillColor(gray: gray, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let oldPNG = png(12, gray: 0)
let largePNG = png(2600, gray: 1)
let pngType = NSPasteboard.PasteboardType.png.rawValue
var existing = try ClipboardEntry(importedItems: [[pngType: oldPNG]], pinned: true, createdAt: "2020-04-01T00:00:00Z")
existing.customName = "Synthetic prior pin"
let initialCount = try history.mergeImported([existing])
precondition(initialCount == 1)
let original = try Data(contentsOf: archive)
let first = cache.appendingPathComponent("First.PNG")
try oldPNG.write(to: first)
let largeFile = cache.appendingPathComponent("Large.png")
try largePNG.write(to: largeFile)
try largePNG.write(to: cache.appendingPathComponent("Duplicate.png"))
try Data("invalid".utf8).write(to: cache.appendingPathComponent("Wrong.png"))
var corrupt = largePNG
corrupt[corrupt.count / 2] ^= 1
try corrupt.write(to: cache.appendingPathComponent("Corrupt.png"))
try files.createSymbolicLink(at: cache.appendingPathComponent("Link.png"), withDestinationURL: first)
let nested = cache.appendingPathComponent("Nested", isDirectory: true)
try files.createDirectory(at: nested, withIntermediateDirectories: true)
try png(15, gray: 0.5).write(to: nested.appendingPathComponent("Nested.png"))
let batch = try ClipboardPNGRecovery(folder: cache)
let alert = batch.preview(in: history)
precondition(alert.informativeText.contains("New images: 1. Already in history: 1. Duplicate files: 1. Skipped PNG files: 3."))
let stagedArchive = try Data(contentsOf: archive)
precondition(stagedArchive == original && !files.fileExists(atPath: backups.path))
try files.removeItem(at: largeFile)
do {
    _ = try batch.apply(to: history, backupDirectory: first)
    fatalError("An unavailable backup must block recovery")
} catch {}
try Data("Broken synthetic archive".utf8).write(to: archive)
do {
    _ = try batch.apply(to: history, backupDirectory: root.appendingPathComponent("Corrupt Backup"))
    fatalError("An undecodable backup must block recovery")
} catch {}
try original.write(to: archive)
let beforeApply = try Data(contentsOf: archive)
precondition(history.entries == [existing] && beforeApply == original)
let added = try batch.apply(to: history, backupDirectory: backups)
precondition(added == 1 && history.entries.first == existing)
let recovered = history.entries.last!
precondition(recovered.images == [largePNG] && recovered.kind == .image && recovered.displayName == "Image")
precondition(!recovered.pinned && recovered.importedPinned == nil && recovered.recordedDate == nil)
let snapshots = try files.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
let restored = try Data(contentsOf: snapshots[0])
let attrs = try files.attributesOfItem(atPath: snapshots[0].path)
precondition(snapshots.count == 1 && restored == original && (attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
let retry = try batch.apply(to: history, backupDirectory: backups)
precondition(retry == 0 && batch.preview(in: history).buttons.count == 1)
let reloaded = ClipboardHistory(board: board, archive: archive, defaults: defaults)
precondition(reloaded.entries == history.entries)
print("Synthetic PNG recovery, large image, staged preview, deduplication, preserved metadata and verified private backup passed")
