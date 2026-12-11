import AppKit

let marker = "--auto-quit-disposable-target"
if CommandLine.arguments.contains(marker) {
    let app = NSApplication.shared
    _ = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { _ in NSApp.terminate(nil) }
    app.run()
    exit(0)
}

let suite = UUID().uuidString
let id = "local.raycast.autoclose.fixture." + suite
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
let bundle = directory.appendingPathComponent("Disposable.app")
let contents = bundle.appendingPathComponent("Contents")
let binary = contents.appendingPathComponent("MacOS/Disposable")
try FileManager.default.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
try FileManager.default.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[0]), to: binary)
let info = ["CFBundleIdentifier": id, "CFBundleName": "Disposable", "CFBundleExecutable": "Disposable", "CFBundlePackageType": "APPL"]
try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
let config = NSWorkspace.OpenConfiguration()
config.activates = false
config.arguments = [marker]
var fixture: NSRunningApplication?
var error: Error?
NSWorkspace.shared.openApplication(at: bundle, configuration: config) { fixture = $0; error = $1 }
func wait(_ until: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(8)
    while !until() && Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    return until()
}
precondition(wait { fixture != nil || error != nil })
let target = fixture!
let prefs = UserDefaults(suiteName: suite)!
defer {
    if !target.isTerminated { _ = target.terminate() }
    prefs.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: directory)
}
precondition(target.bundleIdentifier == id && target.bundleURL?.standardizedFileURL == bundle.standardizedFileURL)
precondition(target.processIdentifier != NSWorkspace.shared.frontmostApplication?.processIdentifier)
var clock: TimeInterval = 0
let pid = target.processIdentifier
var front: pid_t? = -1
var held = true
var delayed = false
var pendingCheck: ((Bool) -> Void)?
let store = AutoQuit(defaults: prefs, clock: { clock }, frontmost: { front }, checkActivity: { candidate, receive in
    precondition(candidate == id)
    if delayed { pendingCheck = receive } else { receive(held) }
})
store.start()
precondition(store.rules.isEmpty && store.defaultMinutes == 3)
store.set("com.apple.finder", minutes: 1)
store.set("io.github.nguyenhuy158.raycast-rust", minutes: 1)
store.set("com.raycast.macos", minutes: 1)
store.set(id, minutes: 2)
precondition(store.rules.isEmpty)
store.set(id, minutes: AutoQuit.inherited)
precondition(AutoQuit(defaults: prefs).rules[id] == AutoQuit.inherited)
store.defaultMinutes = 1
clock = 59
store.runDue()
precondition(!target.isTerminated)
clock = 60
store.runDue()
precondition(!target.isTerminated)
front = pid
NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: target])
held = false
clock = 200
store.runDue()
precondition(!target.isTerminated)
front = -1
NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didDeactivateApplicationNotification, object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: target])
store.set(id, minutes: 5)
clock = 261
store.runDue()
precondition(!target.isTerminated)
store.set(id, minutes: nil)
clock = 800
store.runDue()
precondition(!target.isTerminated && store.rules[id] == nil)
store.set(id, minutes: AutoQuit.inherited)
clock = 860
delayed = true
store.runDue()
precondition(pendingCheck != nil)
store.set(id, minutes: nil)
store.set(id, minutes: AutoQuit.inherited)
pendingCheck?(false)
precondition(!target.isTerminated)
delayed = false
clock = 921
store.runDue()
precondition(wait { target.isTerminated })
print("Auto Quit protections, activity deferral, overrides, reset, removal and disposable application termination passed")
