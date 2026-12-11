import AppKit

let board = NSPasteboard.withUniqueName()
let suite = UUID().uuidString
let prefs = UserDefaults(suiteName: suite)!
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
defer {
    board.releaseGlobally()
    prefs.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: dir)
}
let archive = dir.appendingPathComponent("history.plist")
let history = ClipboardHistory(board: board, archive: archive, defaults: prefs)
let now = ISO8601DateFormatter().date(from: "2026-03-15T12:00:00Z")!
let scopedMinutes: [TimeInterval] = [5, 15, 30, 60, 1440]
for (scope, minutes) in zip(ClipboardDeletionScope.allCases, scopedMinutes) {
    let start = now.addingTimeInterval(-minutes * 60)
    precondition(scope.includes(start, now: now) && scope.includes(now, now: now))
    precondition(!scope.includes(start.addingTimeInterval(-1), now: now))
    precondition(!scope.includes(now.addingTimeInterval(1), now: now) && !scope.includes(nil, now: now))
}
let pin = try ClipboardEntry(importedTexts: ["Pinned"], pinned: true, createdAt: "2026-03-15T11:59:00Z")
let recent = try ClipboardEntry(importedTexts: ["One", "Two"], pinned: false, createdAt: "2026-03-15T11:55:00Z")
var unknown = try ClipboardEntry(importedTexts: ["Unknown"], pinned: false, createdAt: "")
unknown.copiedAt = nil
_ = try history.mergeImported([pin, recent, unknown])
let snapshot = history.entries.map(ClipboardDeletion.Entry.init)
let selection = ClipboardDeletion(entries: snapshot, scope: .fiveMinutes, includingPinned: false, now: now)
precondition(selection.entries.map(\.id) == [recent.id] && selection.undated == 0 && selection.pinned == 0)
let all = ClipboardDeletion(entries: snapshot, scope: .all, includingPinned: true, now: now)
precondition(all.entries.count == 3 && all.pinned == 1 && all.undated == 1)
_ = NSApplication.shared
precondition(all.confirmation.buttons.first?.title == "Cancel")
let later = try ClipboardEntry(importedTexts: ["Later"], pinned: false, createdAt: "2026-03-15T12:00:01Z")
_ = try history.mergeImported([later])
try history.remove(selection)
precondition(Set(history.entries.map(\.id)) == [pin.id, unknown.id, later.id])
board.clearContents()
board.setString("Pinned", forType: .string)
history.capture()
let recaptured = history.entries.first { $0.id == pin.id }!
precondition(recaptured.copiedAt != pin.copiedAt)
let afterCopy = board.changeCount
try history.remove(all)
let reopened = ClipboardHistory(board: board, archive: archive, defaults: prefs)
precondition(Set(reopened.entries.map(\.id)) == [pin.id, later.id] && board.changeCount == afterCopy)
print("Bulk deletion scope, snapshot, pins, unknown dates, confirmation and persistence passed")

let originalArchive = try Data(contentsOf: archive)
let originalAttributes = try FileManager.default.attributesOfItem(atPath: archive.path)
board.clearContents()
board.setString("Temporary session entry", forType: .string)
history.capture()
let transient = history.entries.first { !$0.isDurable }!
try history.remove(transient.id)
precondition(!history.entries.contains { $0.id == transient.id })
let savedArchive = try Data(contentsOf: archive)
let savedAttributes = try FileManager.default.attributesOfItem(atPath: archive.path)
precondition(savedArchive == originalArchive)
precondition(originalAttributes[.systemFileNumber] as! NSNumber == savedAttributes[.systemFileNumber] as! NSNumber)
