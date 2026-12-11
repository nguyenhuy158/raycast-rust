import AppKit

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
let archive = folder.appendingPathComponent("history.plist")
let backups = folder.appendingPathComponent("Backups")
let board = NSPasteboard.withUniqueName()
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer {
    board.releaseGlobally()
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: folder)
}
func load() -> ClipboardHistory { ClipboardHistory(board: board, archive: archive, defaults: defaults, foreground: { "local.fixture" }) }
var preview = V1ClipboardPreview()
func add(_ label: String, _ pinned: Bool?, text: Bool = true, detail: String?, characters: Int?, accessibleLength: Int?) {
    preview.inspect(label: label, pinned: pinned, isText: text, characterCount: characters, detail: detail, accessibleLength: accessibleLength)
}
add("first", false, detail: "first", characters: 5, accessibleLength: 5)
add("first", true, detail: "first", characters: 5, accessibleLength: 5)
add("ré🚲", false, detail: "ré🚲", characters: 3, accessibleLength: 4)
add("ré🚲", true, detail: "re\u{301}🚲", characters: 3, accessibleLength: 5)
add("clipped…", true, detail: "clipped and incomplete", characters: 22, accessibleLength: 22)
add("stale", false, detail: "previous value", characters: 5, accessibleLength: 14)
add("file", false, text: false, detail: "stale", characters: 5, accessibleLength: 5)
add("orphan", nil, detail: "orphan", characters: 6, accessibleLength: 6)
precondition(preview.uniqueCount == 2 && preview.unsupported == 1 && preview.unverified == 4)
let history = load()
board.clearContents()
board.setString("existing", forType: .string)
history.capture()
let version = board.changeCount
try history.togglePin(history.entries[0].id)
let original = try Data(contentsOf: archive)
let added = try preview.apply(to: history, backupDirectory: backups)
precondition(added == 2 && board.changeCount == version)
let files = try FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
precondition(files.count == 1)
let backup = try Data(contentsOf: files[0])
precondition(backup == original)
let loaded = load()
precondition(loaded.entries.count == 3 && loaded.entries.filter(\.pinned).count == 2)
precondition(loaded.entries.filter { $0.importedCreatedAt == "" }.count == 2)
let first = loaded.entries.first { $0.label == "first" }!
try loaded.togglePin(first.id)
let repeated = try preview.apply(to: loaded, backupDirectory: backups)
precondition(repeated == 0 && loaded.entries.first { $0.id == first.id }?.pinned == false)
let backupsAfterRetry = try FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
precondition(backupsAfterRetry == files)
let freshFolder = folder.appendingPathComponent("empty")
let fresh = ClipboardHistory(board: board, archive: freshFolder.appendingPathComponent("archive.plist"), defaults: defaults)
let emptyBackupDir = freshFolder.appendingPathComponent("Backups")
let initial = try preview.apply(to: fresh, backupDirectory: emptyBackupDir)
let emptyBackup = try FileManager.default.contentsOfDirectory(at: emptyBackupDir, includingPropertiesForKeys: nil).first!
let baseline = try PropertyListDecoder().decode([ClipboardEntry].self, from: Data(contentsOf: emptyBackup))
precondition(initial == 2 && baseline.isEmpty && emptyBackup.lastPathComponent.hasSuffix(".empty.plist"))
print("V1 verified text, pin merge, Unicode, stale preview exclusion, private backup, retry and relaunch passed")
var revealed: [Int] = []
var available = 3
func locateFixture(_ index: Int, growth: Int) -> Bool {
    var attempts = 2
    return V1ClipboardPosition.locate(index: index, count: { available }, reveal: { revealed.append($0) }, wait: {
        attempts -= 1
        available += growth
        return attempts >= 0
    })
}
precondition(locateFixture(2, growth: 0) && revealed.isEmpty)
precondition(locateFixture(4, growth: 2) && revealed == [2])
revealed = []
precondition(!locateFixture(6, growth: 0) && revealed == [4])
precondition(!V1ClipboardPosition.matches(["é"], ["e\u{301}"]))
precondition(!V1ClipboardPosition.matches([], []))
precondition(V1ClipboardPosition.matches(["Fixture A"], ["Fixture A"]))
var settled = false
let anchorLabels = ["Fixture anchorLabels"]
precondition(V1ClipboardPosition.verify(expected: anchorLabels, mustSelect: true, valid: { true }, read: { (anchorLabels, settled) },
                                       reveal: {}, wait: { settled = true; return true }))
precondition(!V1ClipboardPosition.verify(expected: anchorLabels, mustSelect: true, valid: { true }, read: { (anchorLabels, false) },
                                        reveal: {}, wait: { false }))
precondition(!V1ClipboardPosition.verify(expected: anchorLabels, mustSelect: true, valid: { true }, read: { (["Moved"], true) },
                                        reveal: {}, wait: { false }))
precondition(!V1ClipboardPosition.verify(expected: anchorLabels, mustSelect: false, valid: { false }, read: { (anchorLabels, true) },
                                        reveal: { preconditionFailure() }, wait: { preconditionFailure() }))

typealias Scan = RaycastV1Clipboard
func interrupted(_ result: Result<V1ClipboardPreview, Error>, _ states: [Scan.Failure?], restore: Bool, expectedRestore: Bool, expectedClose: Bool) -> Scan.Interruption {
    var sequence = states
    var attempted = false
    var closed = false
    do {
        _ = try Scan.finishScan(result, state: { sequence.removeFirst() }, restore: { attempted = true; return restore }, close: { closed = true })
        preconditionFailure("Interrupted scan returned a preview")
    } catch let failure as Scan.Interruption {
        precondition(attempted == expectedRestore && closed == expectedClose)
        return failure
    } catch { preconditionFailure("Unexpected scan error") }
}
let archiveBeforeFailure = try Data(contentsOf: archive)
let boardBeforeFailure = board.changeCount
let lost = interrupted(.failure(Scan.Failure.lostFocus), [.lostFocus, .lostFocus], restore: false, expectedRestore: false, expectedClose: false)
precondition(lost.cause == .lostFocus && lost.lostFocus && !lost.restored)
let regained = interrupted(.failure(Scan.Failure.lostFocus), [nil, nil], restore: true, expectedRestore: false, expectedClose: false)
precondition(regained.cause == .lostFocus && regained.lostFocus)
let closed = interrupted(.failure(Scan.Failure.windowClosed), [.windowClosed, .windowClosed], restore: false, expectedRestore: false, expectedClose: false)
precondition(closed.cause == .windowClosed)
let masked = interrupted(.failure(Scan.Failure.clipboardChanged), [nil, .lostFocus], restore: false, expectedRestore: true, expectedClose: false)
precondition(masked.cause == .clipboardChanged && masked.lostFocus && !masked.restored)
precondition(masked.localizedDescription.contains("clipboard changed") && masked.localizedDescription.contains("lost focus"))
let lastMoment = interrupted(.success(preview), [nil, .clipboardChanged], restore: true, expectedRestore: true, expectedClose: true)
precondition(lastMoment.cause == .clipboardChanged && lastMoment.restored)
let unstable = interrupted(.success(preview), [nil, nil], restore: false, expectedRestore: true, expectedClose: false)
precondition(unstable.cause == .restore && !unstable.lostFocus)
var verifiedCleanup = false
let recovered = try Scan.finishScan(.success(preview), state: { nil }, restore: { true }, close: { verifiedCleanup = true })
precondition(verifiedCleanup && recovered.uniqueCount == preview.uniqueCount)
let finalArchive = try Data(contentsOf: archive)
precondition(finalArchive == archiveBeforeFailure && board.changeCount == boardBeforeFailure)
print("Scan interruptions preserve their cause, refuse unverified previews and preserve archive and clipboard")
