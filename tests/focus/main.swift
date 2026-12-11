import Foundation

let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
var clock: Int64 = 100
let store = FocusStore(defaults: defaults) { clock }
precondition(!store.restoresHiddenApps)
store.restoresHiddenApps = true
precondition(FocusStore(defaults: defaults).restoresHiddenApps)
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
precondition(targets.blockedRule(application: "test.focus.fixture", website: { fatalError() }) != nil)
precondition(targets.blockedRule(application: "com.apple.Safari", website: { "news.example.test" }) != nil)
precondition(targets.blockedRule(application: "com.google.Chrome", website: { "notexample.test" }) == nil)
precondition(targets.blockedRule(application: "com.apple.TextEdit", website: { fatalError() }) == nil)
precondition(!FocusTargets.validHost("https://test.example/path") && FocusTargets.validHost("news.example.test"))
print("Custom duration, paused relaunch, sleep/wake, resumed expiry, exact app and browser-domain boundaries passed")

precondition(store.start(goal: "Draft", minutes: 5))
clock += 120
store.pause(true)
store.inMenuBar = true
precondition(!store.edit(goal: " ", minutes: 10, targets: targets))
precondition(!store.edit(goal: "Too short", minutes: 1, targets: targets))
precondition(store.current?.goal == "Draft" && store.targets?.applications.isEmpty == true)
precondition(store.edit(goal: "  Revised  ", minutes: 10, targets: targets))
clock += 2000
precondition(restored.current?.goal == "Revised" && restored.current?.minutes == 10)
precondition(restored.current?.remainingSeconds == 480 && restored.current?.paused == true)
precondition(restored.inMenuBar && restored.targets?.applications == targets.applications)
restored.pause(false)
clock += 3
precondition(store.current?.remainingSeconds == 477)
precondition(store.edit(goal: "Open-ended", minutes: nil, targets: targets))
precondition(restored.current?.remainingSeconds == nil)
restored.complete()
precondition(!store.inMenuBar && !store.edit(goal: "Expired", minutes: 1, targets: targets))
print("Focus edits preserve elapsed time, pause, goal, targets and restored menu placement")

precondition(store.restart() == nil)
precondition(store.start(goal: "Restart fixture", minutes: 3, targets: targets))
store.inMenuBar = true
clock += 60
store.pause(true, sleeping: true)
let restarted = store.restart()
precondition(restarted?.goal == "Restart fixture" && restarted?.remainingSeconds == 180 && restarted?.paused == false)
clock += 10
precondition(restored.current?.remainingSeconds == 170 && restored.inMenuBar && restored.targets?.websites == targets.websites)
precondition(restored.restart()?.remainingSeconds == 180)
precondition(store.edit(goal: "Unlimited restart", minutes: nil, targets: targets))
precondition(store.restart()?.goal == "Unlimited restart" && store.current?.remainingSeconds == nil)
print("Restart resets running and paused timers and retains targets, placement and unlimited duration")

store.complete()
let overlapping = "test.example"
let snoozeTargets = FocusTargets(applications: [overlapping], websites: [overlapping, "other.example"])
precondition(store.start(goal: "Fixture snooze", minutes: 10, targets: snoozeTargets))
let applicationRule = FocusTargets.Rule.application(overlapping)
let websiteRule = FocusTargets.Rule.website(overlapping)
precondition(store.snoozeDuration == .three && store.snooze(applicationRule))
precondition(restored.isSnoozed(applicationRule) && !restored.isSnoozed(websiteRule))
clock += 179
precondition(store.isSnoozed(applicationRule) && store.current?.remainingSeconds == 421)
clock += 1
precondition(!store.isSnoozed(applicationRule))
store.snoozeDuration = .one
precondition(restored.snoozeDuration == .one && restored.snooze(websiteRule))
precondition(!store.snooze(.website("unlisted.example")))
store.snoozeDuration = .disabled
precondition(!restored.isSnoozed(websiteRule) && !store.snooze(applicationRule))
store.snoozeDuration = .five
store.pause(true)
precondition(!store.snooze(websiteRule))
store.pause(false)
precondition(store.snooze(websiteRule))
_ = store.restart()
precondition(!store.isSnoozed(websiteRule))
precondition(store.snooze(websiteRule))
store.complete()
precondition(!store.isSnoozed(websiteRule) && restored.snoozeDuration == .five)
print("Focus snooze duration, separate app and website targets, persisted deadline, expiry, timer, disable, restart and completion passed")

let browser = "com.apple.safari"
let browserRules = FocusTargets(applications: [browser], websites: [overlapping])
precondition(browserRules.blockedRule(application: browser, snoozed: { $0 == .application(browser) }, website: { overlapping }) == websiteRule)
