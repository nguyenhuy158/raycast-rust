import Foundation
import EventKit

precondition(ScheduleAccess.resolve(.restricted, enabled: true) == .restricted)
precondition(ScheduleAccess.resolve(.notDetermined, enabled: false) == .request)
precondition(ScheduleAccess.resolve(.denied, enabled: true) == .denied)
if #available(macOS 14, *) {
    precondition(ScheduleAccess.resolve(.writeOnly, enabled: true) == .writeOnly)
    precondition(ScheduleAccess.resolve(.fullAccess, enabled: false) == .off)
    precondition(ScheduleAccess.resolve(.fullAccess, enabled: true) == .available)
}
let meet = URL(string: "https://meet.google.com/abc-defg-hij")!
let jitsi = URL(string: "https://meet.jit.si/FixtureRoom#config.startWithAudioMuted=true")!
precondition(ScheduleEvent.meetingURL(url: nil, location: jitsi.absoluteString, notes: nil) == jitsi)
let zoom = URL(string: "https://sample.zoom.us/j/1234567")!
precondition(ScheduleEvent.meetingURL(url: nil, location: nil, notes: "Join the fixture at " + meet.absoluteString) == meet)
precondition(ScheduleEvent.meetingURL(url: zoom, location: meet.absoluteString, notes: nil) == zoom)
for input in ["http://sample.zoom.us/j/1122","https://user:pass@zoom.us/j/123","https://zoom.us:8080/j/123","file:///tmp/meet","https://zoom.us.attacker.example/j/demo"] {
    precondition(ScheduleEvent.conference(URL(string: input)) == nil)
}
let start = ISO8601DateFormatter().date(from:"2026-01-30T09:15:00Z")!
let event = ScheduleEvent(id:"sample/ab?token#fragment",title:"QA agenda",start:start,end:start.addingTimeInterval(3600),allDay:false,meeting:meet)
let parts = URLComponents(url:event.calendarURL!,resolvingAgainstBaseURL:false)!
precondition(parts.scheme == "ical" && parts.host == "ekevent")
precondition(parts.percentEncodedPath == "/20260130T091500Z/sample%2Fab%3Ftoken%23fragment")
precondition(parts.queryItems?.count == 2)
print("Calendar consent states, supported meeting URLs, notes extraction and encoded event occurrence passed")

final class FixtureSource: ScheduleSource {
    var status: EKAuthorizationStatus { if #available(macOS 14, *) { return .fullAccess }; return .authorized }
    var reads = 0
    var drafts: [ScheduleDraft] = []
    func request(_ completion: @escaping (Bool, Error?) -> Void) { fatalError("No permission prompt in fixtures") }
    func calendars() -> [ScheduleCalendar] {
        [ScheduleCalendar(id: "team", name: "Team fixture", writable: true, preferred: true),
         ScheduleCalendar(id: "holidays", name: "Holiday fixture", writable: false, preferred: false)]
    }
    func events(from: Date, until: Date, selected: Set<String>?) -> [ScheduleEvent] {
        reads += 1
        return drafts.filter { selected?.contains($0.calendarID) != false }.map {
            ScheduleEvent(id: "fixture", title: $0.title, start: $0.start, end: $0.end, allDay: false, meeting: $0.meeting)
        }
    }
    func create(_ draft: ScheduleDraft) throws {
        guard calendars().contains(where: { $0.id == draft.calendarID && $0.writable }) else { throw ScheduleError.calendar }
        drafts.append(draft)
    }
}

func waitUntil(_ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(3)
    while !condition() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    precondition(condition())
}
let suite = UUID().uuidString
let settings = UserDefaults(suiteName: suite)!
defer { settings.removePersistentDomain(forName: suite) }
let backend = FixtureSource()
let agenda = Schedule(defaults: settings, source: backend)
let draft = try ScheduleDraft(title: "  Trial  ", start: start, end: start.addingTimeInterval(900), calendarID: "team", link: meet.absoluteString, location: "Studio", notes: "Agenda\nReview")
precondition(draft.title == "Trial" && draft.meeting == meet)
precondition((try? ScheduleDraft(title: " ", start: start, end: start, calendarID: "team", link: "")) == nil)
precondition((try? ScheduleDraft(title: "Title", start: start, end: start, calendarID: "team", link: "")) == nil)
precondition((try? ScheduleDraft(title: "Title", start: start, end: start.addingTimeInterval(20), calendarID: "team", link: "https://other.test")) == nil)
var finished = false
agenda.reload()
agenda.create(draft) { error in precondition(error != nil); finished = true }
waitUntil { finished }
precondition(backend.drafts.isEmpty && backend.reads == 0)
agenda.enable()
waitUntil { !agenda.fetching }
precondition(agenda.calendars.filter(\.writable).map(\.id) == ["team"])
finished = false
agenda.create(draft) { error in precondition(error == nil); finished = true }
waitUntil { finished }
agenda.reload()
waitUntil { !agenda.fetching }
precondition(agenda.matches("Trial").count == 1 && backend.drafts.count == 1)
precondition(backend.drafts.first?.location == "Studio" && backend.drafts.first?.notes == "Agenda\nReview")
agenda.select([])
waitUntil { !agenda.fetching }
precondition(agenda.matches("").isEmpty && Schedule(defaults: settings, source: backend).selected == [])
agenda.select(["team"])
waitUntil { !agenda.fetching }
precondition(agenda.matches("").count == 1)
agenda.select(nil)
waitUntil { !agenda.fetching }
precondition(agenda.selected == nil)
let readOnly = try ScheduleDraft(title: "Rejected", start: start, end: start.addingTimeInterval(900), calendarID: "holidays", link: "")
finished = false
agenda.create(readOnly) { error in precondition(error != nil); finished = true }
waitUntil { finished }
precondition(backend.drafts.count == 1)
print("Calendar opt-in, writable targets, draft validation, synthetic save and persisted subset/all/none passed")

precondition(agenda.reminder(at: start) == nil)
agenda.remindersEnabled = true
precondition(agenda.reminder(at: start.addingTimeInterval(-601)) == nil)
precondition(agenda.reminder(at: start.addingTimeInterval(-600))?.id == "fixture")
precondition(agenda.reminder(at: start.addingTimeInterval(600))?.id == "fixture")
precondition(agenda.reminder(at: start.addingTimeInterval(601)) == nil)
agenda.select([])
waitUntil { !agenda.fetching }
precondition(agenda.reminder(at: start) == nil)
agenda.select(nil)
waitUntil { !agenda.fetching }
precondition(Schedule(defaults: settings, source: backend).remindersEnabled)
precondition(agenda.reminderMinutes(.before) == .ten && agenda.reminderMinutes(.after) == .ten)
agenda.setReminderMinutes(before: .thirty, after: .two)
precondition(agenda.reminder(at: start.addingTimeInterval(-1800)) != nil && agenda.reminder(at: start.addingTimeInterval(-1801)) == nil)
precondition(agenda.reminder(at: start.addingTimeInterval(120)) != nil && agenda.reminder(at: start.addingTimeInterval(121)) == nil)
let persisted = Schedule(defaults: settings, source: backend)
precondition(persisted.reminderMinutes(.before) == .thirty && persisted.reminderMinutes(.after) == .two)
agenda.setReminderMinutes(before: .five, after: .thirty)
precondition(agenda.reminder(at: draft.end) == nil)
settings.set(-1, forKey: Schedule.ReminderBoundary.after.rawValue)
precondition(agenda.reminderMinutes(.after) == .ten)
agenda.disable()
precondition(!agenda.remindersEnabled && agenda.reminder(at: start) == nil)
print("Root reminder consent, ten-minute lead and grace boundaries, selection and privacy reset passed")
