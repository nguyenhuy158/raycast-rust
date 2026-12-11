import AppKit

let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let archive = directory.appendingPathComponent("retention.plist")
let board = NSPasteboard.withUniqueName()
let suite = UUID().uuidString
let settings = UserDefaults(suiteName: suite)!
defer {
    board.releaseGlobally()
    settings.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: directory)
}
var clock = Date(timeIntervalSinceReferenceDate: 750_000_000)
func load() -> ClipboardHistory {
    ClipboardHistory(board: board, archive: archive, defaults: settings, now: { clock }, foreground: { "local.fixture" })
}
func add(_ value: String, to history: ClipboardHistory) {
    board.clearContents()
    board.setString(value, forType: .string)
    history.capture()
}
var history = load()
precondition(history.retention == .session)
add("Session fixture", to: history)
precondition(load().entries.isEmpty)
try history.setRetention(.day)
precondition(load().entries.count == 1)
let original = history.entries[0]
let expiration = ClipboardHistory.Retention.day.expiration(of: original)!
add("Pinned fixture", to: history)
try history.togglePin(history.entries.first!.id)
let imported = try ClipboardEntry(importedTexts: ["Unknown date fixture"], pinned: false, createdAt: "")
_ = try history.mergeImported([imported])
clock = expiration.addingTimeInterval(-0.001)
precondition(load().entries.count == 3)
clock = expiration
history = load()
precondition(history.entries.count == 2 && history.entries.contains(where: { $0.pinned }) && history.entries.contains(where: { $0.importedCreatedAt == "" }))
precondition(load().entries.count == 2)
try history.setRetention(.unlimited)
add("Keep until policy changes", to: history)
clock = Calendar.current.date(byAdding: .year, value: 2, to: clock)!
precondition(load().entries.count == 3)
try history.setRetention(.month)
precondition(load().entries.count == 2)
add("Session after change", to: history)
try history.setRetention(.session)
precondition(history.entries.count == 3 && load().entries.count == 2)
for policy in ClipboardHistory.Retention.allCases where policy != .session && policy != .unlimited {
    precondition(policy.expiration(of: original)! > original.copiedAt!)
    precondition(policy.expiration(of: imported) == nil)
}
print("Session default, persistence, exact expiry, reload, protected pins/imports and policy transitions passed")
var endOfMonth = original
endOfMonth.copiedAt = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 31, hour: 12))
let monthEnd = ClipboardHistory.Retention.month.expiration(of: endOfMonth)!
let nextMonth = Calendar.current.dateComponents([.year, .month, .day], from: monthEnd)
precondition(nextMonth.year == 2024 && nextMonth.month == 2 && nextMonth.day == 29)

let timerArchive = directory.appendingPathComponent("timer.plist")
let timerHistory = ClipboardHistory(board: board, archive: timerArchive, defaults: settings, now: { clock }, foreground: { "local.fixture" })
add("Timer sample", to: timerHistory)
let due = ClipboardHistory.Retention.day.expiration(of: timerHistory.entries[0])!
clock = due.addingTimeInterval(-0.05)
try timerHistory.setRetention(.day)
clock = due
RunLoop.main.run(until: Date().addingTimeInterval(0.25))
precondition(timerHistory.entries.isEmpty && !timerHistory.active)

let broken = directory.appendingPathComponent("broken.plist")
let corrupt = Data([0xFF, 0xFE])
try corrupt.write(to: broken)
let failed = ClipboardHistory(board: board, archive: broken, defaults: settings)
do { try failed.setRetention(.week); preconditionFailure("Corrupt archive overwritten") } catch {}
let unchanged = try Data(contentsOf: broken)
precondition(unchanged == corrupt && failed.retention == .day)
