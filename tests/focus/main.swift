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
