import AppKit
import ImageIO

final class ClipboardDetail: NSStackView {
    private static let padding: CGFloat = 16
    private static let previewLimit = 4096
    private static let thumbnailLimit = 640
    private static let swatchDiameter: CGFloat = 64
    private let image = NSImageView()
    private let swatch = NSView()
    private let text = NSTextField(wrappingLabelWithString: "")
    private let source = NSTextField(labelWithString: "")
    private let kind = NSTextField(labelWithString: "")
    private let copied = NSTextField(labelWithString: "")
    private let pinned = NSTextField(labelWithString: "Pinned")
    private let metadata = NSGridView()
    private let thumbnails = DispatchQueue(label: "clipboard.detail.thumbnails", qos: .userInitiated)
    private var thumbnailWork: DispatchWorkItem?
    private var selectedRevision: UUID?
    private var selectedID: UUID?

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = Self.padding
        edgeInsets = NSEdgeInsets(top: Self.padding, left: Self.padding, bottom: Self.padding, right: Self.padding)
        let heading = NSTextField(labelWithString: "Information")
        heading.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        for (label, value) in [("Application", source), ("Content type", kind), ("Last copied", copied), ("Status", pinned)] {
            let caption = NSTextField(labelWithString: label)
            caption.textColor = .secondaryLabelColor
            metadata.addRow(with: [caption, value])
        }
        metadata.column(at: 0).xPlacement = .leading
        metadata.column(at: 1).xPlacement = .trailing
        text.maximumNumberOfLines = 8
        text.lineBreakMode = .byTruncatingTail
        image.imageScaling = .scaleProportionallyUpOrDown
        swatch.wantsLayer = true
        swatch.layer?.cornerRadius = Self.swatchDiameter / 2
        let above = NSView()
        let below = NSView()
        let preview = NSStackView(views: [above, image, swatch, text, below])
        preview.orientation = .vertical
        preview.alignment = .centerX
        preview.spacing = Self.padding
        let divider = NSBox()
        divider.boxType = .separator
        for view in [preview, divider, heading, metadata] { addArrangedSubview(view) }
        NSLayoutConstraint.activate([
            above.heightAnchor.constraint(equalTo: below.heightAnchor),
            preview.widthAnchor.constraint(equalTo: widthAnchor, constant: -Self.padding * 2),
            divider.widthAnchor.constraint(equalTo: preview.widthAnchor),
            metadata.widthAnchor.constraint(equalTo: preview.widthAnchor),
            image.widthAnchor.constraint(lessThanOrEqualTo: preview.widthAnchor),
            image.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor, multiplier: 0.5),
            text.widthAnchor.constraint(lessThanOrEqualTo: preview.widthAnchor),
            swatch.widthAnchor.constraint(equalToConstant: Self.swatchDiameter),
            swatch.heightAnchor.constraint(equalTo: swatch.widthAnchor)
        ])
        setHuggingPriority(.defaultLow, for: .vertical)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ entry: ClipboardEntry?) {
        guard let entry else {
            thumbnailWork?.cancel()
            selectedID = nil
            image.image = nil
            text.stringValue = ""
            thumbnailWork = nil
            source.stringValue = ""
            kind.stringValue = ""
            copied.stringValue = ""
            isHidden = true
            return
        }
        isHidden = false
        if selectedID != entry.id || selectedRevision != entry.contentRevision {
            selectedRevision = entry.contentRevision
            selectedID = entry.id
            let value = entry.snippetText() ?? entry.displayName
            let color = entry.kind == .color ? NSColor(hexEncoded: value) : nil
            swatch.layer?.backgroundColor = color?.cgColor
            swatch.isHidden = color == nil
            thumbnailWork?.cancel()
            thumbnailWork = nil
            image.image = nil
            image.isHidden = true
            text.isHidden = false
            if let data = entry.images.first {
                let id = entry.id
                let work = DispatchWorkItem { [weak self] in
                    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailLimit]
                    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                          let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.selectedID == id else { return }
                        self.thumbnailWork = nil
                        self.image.image = NSImage(cgImage: thumbnail, size: .zero)
                        self.image.isHidden = false
                        self.text.isHidden = true
                    }
                }
                thumbnailWork = work
                thumbnails.async(execute: work)
            }
            text.stringValue = String(value.prefix(Self.previewLimit))
        }
        source.stringValue = entry.sourceApplicationName ?? ""
        metadata.row(at: 0).isHidden = source.stringValue.isEmpty
        kind.stringValue = entry.kind == .text ? entry.kind.rawValue : String(entry.kind.rawValue.dropLast())
        let date = entry.recordedDate
        copied.stringValue = date?.formatted(date: .abbreviated, time: .shortened) ?? ""
        metadata.row(at: 2).isHidden = date == nil
        metadata.row(at: 3).isHidden = !entry.pinned
    }
}

extension NSColor {
    convenience init?(hexEncoded: String) {
        let digits = hexEncoded.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst()
        let hex = digits.count <= 4 ? digits.map { String(repeating: $0, count: 2) }.joined() : String(digits)
        guard (hex.count == 6 || hex.count == 8), let value = UInt32(hex, radix: 16) else { return nil }
        let rgba = hex.count == 6 ? value << 8 | 0xff : value
        self.init(srgbRed: CGFloat(rgba >> 24) / 255, green: CGFloat(rgba >> 16 & 0xff) / 255,
                  blue: CGFloat(rgba >> 8 & 0xff) / 255, alpha: CGFloat(rgba & 0xff) / 255)
    }
}
