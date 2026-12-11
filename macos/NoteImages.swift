import AppKit
import ImageIO
import UniformTypeIdentifiers

enum NoteImages {
    static let folder = "NoteImages"
    private static let format = UTType.png.preferredFilenameExtension!
    private static let prefix = "![Image](" + folder + "/"
    private static let suffix = ")"
    private static let marker = try! NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: prefix) + #"([A-Fa-f0-9-]{36}\.png)\)"#)
    private static let displaySize = NSSize(width: 340, height: 220)
    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff]

    static func source(_ board: NSPasteboard) -> CGImageSource? {
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let file = files.first, files.count == 1,
           let type = try? file.resourceValues(forKeys: [.contentTypeKey]).contentType, type.conforms(to: .image) {
            return CGImageSourceCreateWithURL(file as CFURL, nil)
        }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = board.data(forType: type), let source = CGImageSourceCreateWithData(data as CFData, nil) { return source }
        }
        return nil
    }

    private static func thumbnail(_ source: CGImageSource, pixels: Int) -> CGImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func assetDirectory(_ note: URL) -> URL {
        note.deletingLastPathComponent().appendingPathComponent(folder, isDirectory: true)
    }

    private static func localDirectory(_ url: URL) -> Bool {
        guard let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return info.isDirectory == true && info.isSymbolicLink == false
    }

    static func save(_ source: CGImageSource, beside note: URL) throws -> NSAttributedString {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let pixels = thumbnail(source, pixels: max(width, height)),
              let preview = thumbnail(source, pixels: Int(displaySize.width * 2)) else { throw CocoaError(.fileReadCorruptFile) }
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(output, pixels, nil)
        guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
        let directory = assetDirectory(note)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard localDirectory(directory) else { throw CocoaError(.fileWriteNoPermission) }
        let url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(format)
        try (data as Data).write(to: url, options: .withoutOverwriting)
        return attachment(preview, filename: url.lastPathComponent)
    }

    private static func attachment(_ pixels: CGImage, filename: String) -> NSAttributedString {
        let scale = min(1, displaySize.width / CGFloat(pixels.width), displaySize.height / CGFloat(pixels.height))
        let size = NSSize(width: CGFloat(pixels.width) * scale, height: CGFloat(pixels.height) * scale)
        let item = NSTextAttachment()
        item.attachmentCell = NSTextAttachmentCell(imageCell: NSImage(cgImage: pixels, size: size))
        let rich = NSMutableAttributedString(attributedString: NSAttributedString(attachment: item))
        rich.addAttribute(filenameKey, value: filename, range: NSRange(location: 0, length: rich.length))
        return rich
    }

    private static let filenameKey = NSAttributedString.Key("RaycastRustNoteImageFilename")

    static func display(_ markdown: String, beside note: URL) -> NSAttributedString {
        let rich = NSMutableAttributedString(string: markdown)
        let directory = assetDirectory(note)
        guard localDirectory(directory) else { return rich }
        let text = markdown as NSString
        for match in marker.matches(in: markdown, range: NSRange(location: 0, length: text.length)).reversed() {
            let filename = text.substring(with: match.range(at: 1))
            let url = directory.appendingPathComponent(filename)
            guard UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
                  let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]), info.isRegularFile == true, info.isSymbolicLink == false,
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let pixels = thumbnail(source, pixels: Int(displaySize.width * 2)) else { continue }
            rich.replaceCharacters(in: match.range, with: attachment(pixels, filename: filename))
        }
        return rich
    }

    static func markdown(_ rich: NSAttributedString) -> String {
        let text = NSMutableString(string: rich.string)
        let range = NSRange(location: 0, length: rich.length)
        rich.enumerateAttribute(.attachment, in: range, options: .reverse) { item, run, _ in
            if item != nil, let filename = rich.attribute(filenameKey, at: run.location, effectiveRange: nil) as? String {
                text.replaceCharacters(in: run, with: String(repeating: prefix + filename + suffix, count: run.length))
            }
        }
        return text as String
    }
}

final class NoteEditor: NSTextView {
    var insertImage: ((CGImageSource, NSRange) -> Bool)?

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { NoteImages.types + [.string] }

    override func readSelection(from board: NSPasteboard) -> Bool {
        if let source = NoteImages.source(board) { return insertImage?(source, selectedRange()) == true }
        guard let text = board.string(forType: .string) else { return false }
        insertText(text, replacementRange: selectedRange())
        return true
    }

    override func paste(_ sender: Any?) { _ = readSelection(from: .general) }

    private var imageDragSequence: Int?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        imageDragSequence = sender.draggingSourceOperationMask.contains(.copy) && NoteImages.source(sender.draggingPasteboard) != nil ? sender.draggingSequenceNumber : nil
        return imageDragSequence != nil ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        imageDragSequence == sender.draggingSequenceNumber ? .copy : super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        imageDragSequence == sender.draggingSequenceNumber || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let source = NoteImages.source(sender.draggingPasteboard) else { return super.performDragOperation(sender) }
        let point = convert(sender.draggingLocation, from: nil)
        return insertImage?(source, NSRange(location: characterIndexForInsertion(at: point), length: 0)) == true
    }
}
