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
    RaycastClipRow(items: texts.map { RaycastClipItem(text: $0) }, pinned: pinned, createdAt: date)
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
