import AppKit
import CoreImage
import CoreText

let board = NSPasteboard.withUniqueName()
let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { board.releaseGlobally() }
let suiteName = UUID().uuidString
let defaults = UserDefaults(suiteName: suiteName)!
defer { defaults.removePersistentDomain(forName: suiteName) }
let history = ClipboardHistory(board: board, archive: archive, defaults: defaults)
precondition(history.recognizesImages && history.recognitionMode == .accurate)
history.recognitionMode = .fast
history.recognizesImages = false

func canvas() -> CGContext {
    let context = CGContext(data: nil, width: 850, height: 160, bitsPerComponent: 8, bytesPerRow: 3400,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    return context
}

func imageItem(_ image: CGImage) -> NSPasteboardItem {
    let item = NSPasteboardItem()
    item.setData(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!, forType: .png)
    return item
}

func capture(_ items: [NSPasteboardItem]) -> ClipboardEntry {
    board.clearContents()
    precondition(board.writeObjects(items))
    history.capture()
    return ClipboardEntry(board: board)!
}

func run(_ mode: ClipboardImageText, _ entry: ClipboardEntry, concurrentChange: Bool = false) -> String {
    var result: String?
    history.copyImageText(mode, from: entry) { message in
        if message != "Reading image…" { result = message }
    }
    if concurrentChange {
        board.clearContents()
        board.setString("Newer copy", forType: .string)
    }
    let deadline = Date().addingTimeInterval(40)
    while result == nil && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    return result ?? "Timed out"
}

let phrase = "SYNTHETIC SAMPLE"
let context = canvas()
let text = NSAttributedString(string: phrase, attributes: [.font: NSFont.systemFont(ofSize: 62, weight: .bold), .foregroundColor: NSColor.black])
context.textPosition = CGPoint(x: 40, y: 50)
CTLineDraw(CTLineCreateWithAttributedString(text), context)
let textEntry = capture([imageItem(context.makeImage()!)])
precondition(run(.text, textEntry) == "Copied")
precondition(board.string(forType: .string) == phrase)

let payload = "https://example.com/clipboard-fixture"
let qr = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(payload.utf8)])!.outputImage!
let scaled = qr.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
let background = CIImage(color: CIColor.white).cropped(to: scaled.extent.insetBy(dx: -40, dy: -40))
let framed = scaled.composited(over: background)
let qrImage = CIContext().createCGImage(framed, from: framed.extent)!
let qrEntry = capture([imageItem(qrImage)])
precondition(run(.qr, qrEntry) == "Copied" && board.string(forType: .string) == payload)
let mixed = capture([imageItem(context.makeImage()!), imageItem(qrImage)])
precondition(run(.qr, mixed) == "Copied" && board.string(forType: .string) == payload)
let originalChange = board.changeCount
precondition(run(.qr, textEntry) == ClipboardImageText.qr.emptyMessage && board.changeCount == originalChange)
precondition(run(.text, textEntry, concurrentChange: true).contains("Clipboard changed"))
precondition(board.string(forType: .string) == "Newer copy")
print("Local OCR and QR, grouped images, empty results and concurrent copy checks passed")

func waitForOCR(_ source: ClipboardHistory) -> ClipboardEntry {
    let deadline = Date().addingTimeInterval(40)
    while Date() < deadline {
        if let match = source.results(matching: "synthetic sample", kind: .image).first { return match }
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    fatalError("Recognized phrase did not become searchable")
}

let isolatedArchive = archive.appendingPathComponent("pins.plist")
let queue = OperationQueue()
let indexed = ClipboardHistory(board: board, archive: isolatedArchive, defaults: defaults, imageIndexQueue: queue)
precondition(!indexed.recognizesImages && indexed.recognitionMode == .fast)
let concealed = imageItem(context.makeImage()!)
concealed.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
board.clearContents()
precondition(board.writeObjects([concealed]))
indexed.capture()
precondition(indexed.entries.isEmpty)
board.clearContents()
precondition(board.writeObjects([imageItem(context.makeImage()!)]))
indexed.capture()
let indexedVersion = board.changeCount
precondition(queue.operationCount == 0 && indexed.results(matching: phrase, kind: nil).isEmpty)
indexed.recognizesImages = true
queue.waitUntilAllOperationsAreFinished()
indexed.recognizesImages = false
RunLoop.current.run(until: Date().addingTimeInterval(0.1))
precondition(indexed.results(matching: phrase, kind: nil).isEmpty)
indexed.recognizesImages = true
_ = waitForOCR(indexed)
indexed.recognitionMode = .accurate
precondition(indexed.results(matching: phrase, kind: nil).isEmpty)
queue.waitUntilAllOperationsAreFinished()
queue.isSuspended = true
indexed.recognitionMode = .fast
RunLoop.current.run(until: Date().addingTimeInterval(0.1))
precondition(indexed.results(matching: phrase, kind: nil).isEmpty)
queue.isSuspended = false
let searchable = waitForOCR(indexed)
precondition(searchable.label == "Image" && indexed.results(matching: phrase, kind: .text).isEmpty)
precondition(board.changeCount == indexedVersion)
try indexed.togglePin(searchable.id)
let reloaded = ClipboardHistory(board: board, archive: isolatedArchive, defaults: defaults)
precondition(reloaded.recognizesImages && reloaded.recognitionMode == .fast)
precondition(waitForOCR(reloaded).id == searchable.id)
try reloaded.remove(searchable.id)
precondition(reloaded.results(matching: phrase, kind: nil).isEmpty)
try FileManager.default.removeItem(at: archive)
print("Fast/Accurate OCR indexing, stale completion rejection, toggle persistence, filters, exclusions, pin reload and deletion passed")
