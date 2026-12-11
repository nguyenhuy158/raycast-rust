import AppKit
import ApplicationServices

let fixture = SwitchableWindow(title: "Résumé draft", application: "Fixture Atlas", owner: .current,
                               element: AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier))
precondition(fixture.matches("") && fixture.matches("RESUME") && fixture.matches("atlas"))
precondition(!fixture.matches("absent"))
var completed = false
WindowSwitcher.load(applications: [.current]) { windows in
    precondition(windows.isEmpty)
    completed = true
}
let deadline = Date().addingTimeInterval(2)
while !completed && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
precondition(completed)
print("Switch Windows app/title filtering and own process exclusion passed")
