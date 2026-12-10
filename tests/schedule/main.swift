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
