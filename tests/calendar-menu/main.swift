import AppKit
import EventKit

let app = NSApplication.shared
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
var now = Date()
let conference = URL(string: "https://meet.google.com/abc-defg-hij")!
let unsafe = URL(string: "https://meet.google.com.evil.test/abc-defg-hij")!
func event(_ id: String, _ begins: TimeInterval, _ ends: TimeInterval, _ link: URL?) -> ScheduleEvent {
    ScheduleEvent(id: id, title: id, start: now.addingTimeInterval(begins), end: now.addingTimeInterval(ends), allDay: false, meeting: link)
}
let fixtures = [event("Expired", -120, -60, conference), event("Ongoing", -5, 5, conference),
                event("Planning", 60, 120, conference), event("Ordinary", 180, 220, nil), event("Other link", 250, 280, unsafe)]
final class Source: ScheduleSource {
    var additional = [ScheduleEvent]()
    var reads = 0
    var status: EKAuthorizationStatus { if #available(macOS 14, *) { return .fullAccess }; return .authorized }
    func request(_ completion: @escaping (Bool, Error?) -> Void) { fatalError("Unexpected permission prompt") }
    func calendars() -> [ScheduleCalendar] { [] }
    func events(from: Date, until: Date, selected: Set<String>?) -> [ScheduleEvent] {
        reads += 1
        return selected?.isEmpty == true ? [] : fixtures + additional
    }
    func create(_ draft: ScheduleDraft) throws { fatalError("Unexpected write") }
}
let source = Source()
let schedule = Schedule(defaults: defaults, source: source)
var opened: [URL] = []
let controller = CalendarMenu(schedule: schedule, defaults: defaults, clock: { now }, open: { opened.append($0); return true }, showAgenda: {})
let menu = NSMenu()
func rows() -> [NSMenuItem] { controller.menuNeedsUpdate(menu); return menu.items.filter { $0.representedObject is ScheduleEvent } }
func click(_ item: NSMenuItem) { if let action = item.action { app.sendAction(action, to: item.target, from: item) } }
func loaded() {
    let deadline = Date().addingTimeInterval(3)
    while schedule.fetching && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    precondition(!schedule.fetching)
}
controller.start()
controller.setEnabled(true)
precondition(!controller.enabled && !controller.showing && source.reads == 0 && rows().isEmpty)
schedule.enable()
loaded()
precondition(!controller.enabled && rows().isEmpty)
defaults.set(true, forKey: "calendarMenuEnabled")
schedule.reload(keepingSnapshot: true)
precondition(schedule.fetching && !rows().isEmpty)
loaded()
let meetings = rows()
precondition(meetings.count == 2 && meetings[0].title.hasPrefix("Join Ongoing"))
click(meetings[1])
precondition(opened == [conference])
now = now.addingTimeInterval(10)
click(meetings[0])
precondition(opened.count == 1)
defaults.set(false, forKey: "calendarMenuOnlyMeetings")
let all = rows()
precondition(all.count == 3)
click(all.last!)
precondition(opened.count == 2 && opened.last?.scheme == "ical")
let firstDismiss = menu.item(withTitle: CalendarMenu.dismissTitle)!
click(firstDismiss)
precondition(rows().count == 2 && !rows().contains { $0.title.contains("Planning") })
click(firstDismiss)
precondition(rows().count == 2 && schedule.events.contains { $0.id == "Planning" })
let restored = CalendarMenu(schedule: schedule, defaults: defaults, clock: { now }, open: { _ in fatalError("Unexpected open") }, showAgenda: {})
let restoredMenu = NSMenu()
restored.menuNeedsUpdate(restoredMenu)
precondition(!restoredMenu.items.contains { $0.title.hasPrefix("Join Planning") })
click(meetings[1])
precondition(opened.count == 2)
source.additional = [event("Planning", 86400, 86500, conference)]
schedule.reload(keepingSnapshot: true)
loaded()
let recurring = rows().filter { $0.title.hasPrefix("Join Planning") }
precondition(recurring.count == 1)
click(recurring[0])
precondition(opened.count == 3 && opened.last == conference)
schedule.select([])
loaded()
precondition(rows().isEmpty)
click(meetings[1])
precondition(opened.count == 3)
controller.setEnabled(false)
precondition(!controller.enabled && !controller.showing)
print("Calendar menu opt-in, conference filtering, safe join, stale rows, selected calendars and privacy reset passed")
