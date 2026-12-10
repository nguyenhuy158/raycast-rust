import Foundation

let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
var clock: Int64 = 100
let store = FocusStore(defaults: defaults) { clock }
precondition(store.start(goal: "Write a report", minutes: 5))
precondition(!store.start(goal: "Replace report", minutes: 10))
clock += 60
let restored = FocusStore(defaults: defaults) { clock }
precondition(restored.current?.goal == "Write a report")
precondition(restored.current?.remainingSeconds == 240)
clock += 240
precondition(restored.current == nil && store.current == nil)
precondition(store.start(goal: "Read", minutes: nil))
clock += 86_400
precondition(restored.current?.goal == "Read" && restored.current?.remainingSeconds == nil)
restored.complete()
precondition(store.current == nil)
print("Focus relaunch, deadline, open-ended session and manual completion passed.")

let targets = FocusTargets(applications: ["test.focus.fixture"], websites: ["example.test"])
precondition(store.start(goal: "Review fixtures", minutes: 7, targets: targets))
clock += 7
store.pause(true)
let paused = restored.current!
precondition(paused.paused && paused.remainingSeconds == 413)
clock += 900
precondition(restored.current?.remainingSeconds == 413 && restored.targets?.websites == targets.websites)
store.pause(true, sleeping: true)
store.wake()
precondition(store.current?.paused == true)
store.pause(false)
clock += 3
precondition(restored.current?.remainingSeconds == 410)
store.pause(true, sleeping: true)
clock += 3600
store.wake()
precondition(restored.current?.paused == false && restored.current?.remainingSeconds == 410)
clock += 410
precondition(store.current == nil && restored.targets == nil)
precondition(targets.blocked(application: "test.focus.fixture", website: { fatalError() }) != nil)
precondition(targets.blocked(application: "com.apple.Safari", website: { "news.example.test" }) != nil)
precondition(targets.blocked(application: "com.google.Chrome", website: { "notexample.test" }) == nil)
precondition(targets.blocked(application: "com.apple.TextEdit", website: { fatalError() }) == nil)
precondition(!FocusTargets.validHost("https://test.example/path") && FocusTargets.validHost("news.example.test"))
print("Custom duration, paused relaunch, sleep/wake, resumed expiry, exact app and browser-domain boundaries passed")
