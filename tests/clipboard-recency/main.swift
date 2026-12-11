import AppKit

let board = NSPasteboard.withUniqueName()
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer {
    board.releaseGlobally()
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: directory)
}
let archive = directory.appendingPathComponent("history.plist")
let history = ClipboardHistory(board: board, archive: archive, defaults: defaults, foreground: { "example.fixture" })
let pin = try ClipboardEntry(importedTexts: ["Earlier pin"], pinned: true, createdAt: "2001-01-01T00:00:00Z")
let nextPin = try ClipboardEntry(importedTexts: ["Later pin"], pinned: true, createdAt: "2002-01-01T00:00:00Z")
let older = try ClipboardEntry(importedTexts: ["Earlier", "member"], pinned: false, createdAt: "2003-01-01T00:00:00Z")
let newer = try ClipboardEntry(importedTexts: ["Later"], pinned: false, createdAt: "2099-01-01T00:00:00Z")
_ = try history.mergeImported([pin, nextPin, older, newer])
func order(_ source: ClipboardHistory) -> [UUID] { source.results(matching: "", kind: nil).map(\.id) }
let before = [nextPin.id, pin.id, newer.id, older.id]
precondition(!history.updatesHistoryAfterAction)
try history.recordAction(on: older.id)
precondition(order(history) == before)
history.updatesHistoryAfterAction = true
precondition(history.restore(older, for: .copy))
try history.recordAction(on: older.id)
precondition(order(history) == [nextPin.id, pin.id, older.id, newer.id])
try history.recordAction(on: pin.id)
let after = [pin.id, nextPin.id, older.id, newer.id]
precondition(order(history) == after)
let used = history.entries.first { $0.id == older.id }!
precondition(used.items == older.items && used.importedCreatedAt == older.importedCreatedAt && used.copiedAt == nil)
let reopened = ClipboardHistory(board: board, archive: archive, defaults: defaults, foreground: { "example.fixture" })
precondition(reopened.updatesHistoryAfterAction && order(reopened) == after)
history.setRecording(true)
let lookup = history.snippetHistory()
precondition(lookup(0) == "Later")
let sequence = ClipboardSequence(defaults: defaults)
sequence.appendNewline = false
precondition(sequence.paste(from: history) {} && board.string(forType: .string) == "Later")
precondition(order(history) == after)
history.setRecording(false)
history.updatesHistoryAfterAction = false
try history.recordAction(on: newer.id)
precondition(order(history) == after)

history.setRecording(true)
board.clearContents()
board.setString("Fresh copy", forType: .string)
history.capture()
precondition(history.results(matching: "", kind: nil).filter { !$0.pinned }.first?.label == "Fresh copy")
history.setRecording(false)
