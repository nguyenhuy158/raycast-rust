import AppKit

let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let archive = directory.appendingPathComponent("history.plist")
let board = NSPasteboard.withUniqueName()
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer {
    defaults.removePersistentDomain(forName: suite)
    board.releaseGlobally()
    try? FileManager.default.removeItem(at: directory)
}
func load() -> ClipboardHistory {
    ClipboardHistory(board: board, archive: archive, defaults: defaults, foreground: { "example.fixture" })
}
func copy(_ text: String, to history: ClipboardHistory) {
    board.clearContents()
    precondition(board.setString(text, forType: .string))
    history.capture()
}
func row(_ texts: [String], pinned: Bool = false, date: String = "2001-01-01T00:00:00.123Z") -> RaycastClipRow {
    RaycastClipRow(items: texts.map { RaycastClipItem(text: $0, html: nil, rtf: nil) }, pinned: pinned, createdAt: date)
}
let seed = load()
copy("Legacy pin", to: seed)
let legacyID = seed.entries[0].id
try seed.togglePin(legacyID)
try seed.rename(legacyID, to: "Legacy name")
let history = load()
copy("Local recent", to: history)
let localID = history.entries[0].id == legacyID ? history.entries[1].id : history.entries[0].id
let grouped = row(["Clipboard fixture", "Second item"], pinned: true)
let alternate = row(["Clipboard fixture", "Second item"], date: "2001-01-02T00:00:00Z")
let rows = [grouped, grouped, row(["Local recent"]), alternate] + (0..<110).map { row(["Imported \($0)"]) }
let initialVersion = board.changeCount
let added = try history.importRaycast(rows)
precondition(added == 112 && board.changeCount == initialVersion)
let first = history.entries.first { $0.importedCreatedAt == grouped.createdAt && $0.label == "Clipboard fixture" }!
precondition(first.pinned && first.items.count == 2)
precondition(history.entries.contains { $0.id == localID && $0.isDurable })
precondition(history.entries.contains { $0.id == legacyID && $0.customName == "Legacy name" })
let secondLoad = load()
let repeated = try secondLoad.importRaycast(rows)
precondition(repeated == 0 && secondLoad.entries.count == history.entries.count)
precondition(secondLoad.restore(first))
precondition(board.pasteboardItems!.map { $0.string(forType: .string)! } == ["Clipboard fixture", "Second item"])
try secondLoad.togglePin(first.id)
try secondLoad.rename(first.id, to: "Renamed grouped fixture")
let afterUnpin = try secondLoad.importRaycast(rows)
precondition(afterUnpin == 0 && !secondLoad.entries.first { $0.id == first.id }!.pinned)
for index in 0..<105 { copy("Temporary \(index)", to: secondLoad) }
copy("Imported 0", to: secondLoad)
let retained = load()
precondition(retained.entries.count == history.entries.count)
precondition(retained.entries.contains { $0.id == first.id && $0.customName == "Renamed grouped fixture" })
precondition(!retained.entries.contains { $0.label.hasPrefix("Temporary ") })
precondition(secondLoad.entries.filter { !$0.isDurable }.count == 100)
let before = try Data(contentsOf: archive)
do {
    _ = try retained.importRaycast([row(["First valid"]), row([""])])
    fatalError("Accepted incomplete batch")
} catch {}
let unchanged = try Data(contentsOf: archive)
precondition(before == unchanged)
try retained.remove(first.id)
precondition(!load().entries.contains { $0.id == first.id })
let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("clipboard/raycast-v2-fixture.rayconfig")
let batch = try readRaycastClipboardExport(path: fixture.path, passphrase: "fixture-clipboard")
let fromExport = try retained.importRaycast(batch.rows)
precondition(fromExport == 2 && batch.skippedPins == 1)
let imported = load()
let importedGroup = imported.entries.first { $0.label == "Fixture first" }!
precondition(importedGroup.pinned && imported.restore(importedGroup))
precondition(board.pasteboardItems!.map { $0.string(forType: .string)! } == ["Fixture first", "Fixture second"])
let sameExport = try imported.importRaycast(batch.rows)
precondition(sameExport == 0)
let richRow = RaycastClipRow(items: [
    RaycastClipItem(text: "Fixture first", html: "<b>Fixture first</b>", rtf: nil),
    RaycastClipItem(text: "Fixture second", html: nil, rtf: #"{\rtf1 Fixture second}"#)
], pinned: true, createdAt: batch.rows[0].createdAt)
try imported.rename(importedGroup.id, to: "My saved title")
let enriched = try imported.importRaycast([richRow])
precondition(enriched == 0)
let rich = load().entries.first { $0.id == importedGroup.id }!
precondition(rich.pinned && rich.customName == "My saved title" && imported.restore(rich))
precondition(board.pasteboardItems![0].string(forType: .html) == "<b>Fixture first</b>")
precondition(board.pasteboardItems![1].data(forType: .rtf) == Data(#"{\rtf1 Fixture second}"#.utf8))
let richOnly = RaycastClipRow(items: [RaycastClipItem(text: nil, html: "<i>Fixture</i>", rtf: nil)], pinned: false, createdAt: "")
let plainRepeat = try imported.importRaycast(batch.rows)
precondition(plainRepeat == 0 && load().entries.first { $0.id == rich.id }!.items == rich.items)
let addedRich = try imported.importRaycast([richOnly])
precondition(addedRich == 1 && load().entries.contains { $0.label == "Rich Text" && $0.pasteFormats.contains(.html) })
let richExport = try readRaycastClipboardExport(path: fixture.deletingLastPathComponent()
    .appendingPathComponent("raycast-v2-rich.rayconfig").path, passphrase: "fixture-clipboard")
precondition(richExport.rows.count == 2 && richExport.skippedPins == 1 && richExport.partial == 1)
let accepted = try imported.importRaycast(richExport.rows)
precondition(accepted == 2)
let mixed = load().entries.first { $0.label == "Group fixture" }!
precondition(imported.restore(mixed))
precondition(board.pasteboardItems![0].string(forType: .html) == "<i>Group fixture</i>")
precondition(board.pasteboardItems![1].data(forType: .rtf) == Data(#"{\rtf1 Group two}"#.utf8))
let broken = Data("corrupt fixture".utf8)
try broken.write(to: archive)
let invalidStore = load()
do {
    _ = try invalidStore.importRaycast([row(["Fixture"])])
    fatalError("Overwrote unreadable archive")
} catch {}
let preserved = try Data(contentsOf: archive)
precondition(preserved == broken)
print("Durable imported groups, pin/rename/recopy/delete, source timestamps, retries, legacy and rolling limits, atomic rejection passed")
