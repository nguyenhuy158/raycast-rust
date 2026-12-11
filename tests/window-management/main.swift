import AppKit

let top: CGFloat = 900
let above = WindowManager.display(CGRect(x: -1400, y: 900, width: 1400, height: 800),
                                  visible: CGRect(x: -1390, y: 945, width: 1390, height: 720), primaryTop: top)
precondition(above.frame == WindowRect(x: -1400, y: -800, width: 1400, height: 800))
precondition(above.work == WindowRect(x: -1390, y: -765, width: 1390, height: 720))
let below = WindowManager.display(CGRect(x: 100, y: -800, width: 1400, height: 800),
                                  visible: CGRect(x: 100, y: -760, width: 1400, height: 720), primaryTop: top)
precondition(below.work == WindowRect(x: 100, y: 940, width: 1400, height: 720))
print("AppKit to Accessibility work areas above and below the primary display passed")

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer {defaults.removePersistentDomain(forName: suite)}
let prefs = WindowGapPreferences(defaults: defaults)
precondition(prefs.windowGap == 0 && prefs.screenGap == 0)
let parent = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 340), styleMask: [.titled], backing: .buffered, defer: false)
func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
func edit(_ save: Bool) {
    prefs.show(in: parent)
    let view = parent.attachedSheet!.contentView!
    let fields = all(view).compactMap { $0 as? NSTextField }.filter { $0.isEditable }
    precondition(fields.count == 2)
    fields[0].stringValue = save ? "12" : "45"
    fields[1].stringValue = save ? "20" : "48"
    all(view).compactMap { $0 as? NSButton }.first { $0.title == (save ? "Save" : "Cancel") }!.performClick(nil)
    for _ in 0..<10 { RunLoop.current.run(until: Date().addingTimeInterval(0.04)) }
}
edit(true)
edit(false)
let persisted = WindowGapPreferences(defaults: UserDefaults(suiteName: suite)!)
precondition(persisted.windowGap == 12 && persisted.screenGap == 20)
print("Native Settings Save, Cancel and reload passed with 12pt Window Gap and 20pt Screen Gap.")
