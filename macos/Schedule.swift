import AppKit
import EventKit

struct ScheduleEvent {
    static let days = 7
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let meeting: URL?

    var time: String {
        let day = DateFormatter.localizedString(from: start, dateStyle: .medium, timeStyle: .none)
        let time = allDay ? "All day" : DateFormatter.localizedString(from: start, dateStyle: .none, timeStyle: .short)
        return day + " · " + time
    }

    var calendarURL: URL? {
        let timestamp = DateFormatter()
        timestamp.locale = Locale(identifier: "en_US_POSIX")
        timestamp.timeZone = TimeZone(secondsFromGMT: 0)
        timestamp.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        guard !id.isEmpty, let escaped = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        var components = URLComponents()
        components.scheme = "ical"
        components.host = "ekevent"
        components.percentEncodedPath = "/" + timestamp.string(from: start) + "/" + escaped
        components.queryItems = [URLQueryItem(name: "method", value: "show"), URLQueryItem(name: "options", value: "more")]
        return components.url
    }

    static func conference(_ candidate: URL?) -> URL? {
        guard let candidate, let parts = URLComponents(url: candidate, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", let host = parts.host, parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443, supportedMeetingRoute(host: host, path: parts.path) else { return nil }
        return candidate
    }

    static func meetingURL(url: URL?, location: String?, notes: String?) -> URL? {
        if let joined = conference(url) { return joined }
        for text in [location, notes].compactMap({ $0 }) {
            let matches = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
            if let joined = matches.lazy.compactMap({ conference($0.url) }).first { return joined }
        }
        return nil
    }
}

enum ScheduleAccess {
    case off, available, request, denied, restricted, writeOnly, unknown

    static func resolve(_ status: EKAuthorizationStatus, enabled: Bool) -> Self {
        if #available(macOS 14, *) {
            if status == .fullAccess { return enabled ? .available : .off }
            if status == .writeOnly { return .writeOnly }
        } else if status == .authorized { return enabled ? .available : .off }
        switch status {
        case .notDetermined: return .request
        case .denied: return .denied
        case .restricted: return .restricted
        default: return .unknown
        }
    }
}

struct ScheduleCalendar {
    let id: String
    let name: String
    let writable: Bool
    let preferred: Bool
}

struct ScheduleDraft {
    let title: String
    let start: Date
    let end: Date
    let calendarID: String
    let location: String?
    let notes: String?
    let meeting: URL?

    init(title: String, start: Date, end: Date, calendarID: String, link: String, location: String = "", notes: String = "") throws {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !self.title.isEmpty else { throw ScheduleError.title }
        guard end > start else { throw ScheduleError.date }
        guard !calendarID.isEmpty else { throw ScheduleError.calendar }
        self.meeting = ScheduleEvent.conference(URL(string: value))
        guard value.isEmpty || self.meeting != nil else { throw ScheduleError.link }
        self.start = start
        self.end = end
        self.calendarID = calendarID
        self.location = location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : location
        self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes
    }
}

enum ScheduleError: LocalizedError {
    case title, date, calendar, link, access
    var errorDescription: String? {
        switch self {
        case .title: return "Enter an event title."
        case .date: return "The end must be after the start."
        case .calendar: return "Choose a writable calendar."
        case .link: return "Use a supported HTTPS meeting link or leave it empty."
        case .access: return "Enable full Calendar access before creating an event."
        }
    }
}

protocol ScheduleSource {
    var status: EKAuthorizationStatus { get }
    func request(_ completion: @escaping (Bool, Error?) -> Void)
    func calendars() -> [ScheduleCalendar]
    func events(from: Date, until: Date, selected: Set<String>?) -> [ScheduleEvent]
    func create(_ draft: ScheduleDraft) throws
}

final class NativeScheduleSource: ScheduleSource {
    private lazy var store = EKEventStore()
    var status: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }

    func request(_ completion: @escaping (Bool, Error?) -> Void) {
        if #available(macOS 14, *) { store.requestFullAccessToEvents(completion: completion) }
        else { store.requestAccess(to: .event, completion: completion) }
    }

    func calendars() -> [ScheduleCalendar] {
        let preferred = store.defaultCalendarForNewEvents?.calendarIdentifier
        return store.calendars(for: .event).map { calendar in
            let name = calendar.source.map { calendar.title + " · " + $0.title } ?? calendar.title
            return ScheduleCalendar(id: calendar.calendarIdentifier, name: name,
                                    writable: calendar.allowsContentModifications, preferred: calendar.calendarIdentifier == preferred)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func events(from now: Date, until: Date, selected: Set<String>?) -> [ScheduleEvent] {
        let filtered = selected.map { ids in store.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) } }
        if filtered?.isEmpty == true { return [] }
        let predicate = store.predicateForEvents(withStart: now, end: until, calendars: filtered)
        return store.events(matching: predicate).compactMap { event -> ScheduleEvent? in
            guard let start = event.startDate, let end = event.endDate,
                  end > now, start < until, event.status != .canceled else { return nil }
            return ScheduleEvent(id: event.calendarItemIdentifier, title: event.title ?? "Untitled event", start: start, end: end,
                                 allDay: event.isAllDay, meeting: ScheduleEvent.meetingURL(url: event.url, location: event.location, notes: event.notes))
        }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    func create(_ draft: ScheduleDraft) throws {
        guard let calendar = store.calendar(withIdentifier: draft.calendarID), calendar.allowsContentModifications,
              calendar.allowedEntityTypes.contains(.event) else { throw ScheduleError.calendar }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.location = draft.location
        event.notes = draft.notes
        event.url = draft.meeting
        try store.save(event, span: .thisEvent, commit: true)
    }
}

final class Schedule {
    static let title = "My Schedule"
    static let createTitle = "Create Event"
    static let selectTitle = "Choose Calendars"
    private static let selectionKey = "calendarAgendaSelection"
    static let enableTitle = "Enable Calendar Access"
    static let settingsTitle = "Open Calendar Privacy Settings"
    private static let enabledKey = "calendarAgendaEnabled"
    private let queue = DispatchQueue(label: "raycast-rust.calendar")
    private let source: ScheduleSource
    private let defaults: UserDefaults
    private var generation = UUID()
    private(set) var calendars: [ScheduleCalendar] = []
    private(set) var events: [ScheduleEvent] = []
    private(set) var fetching = false
    private(set) var notice: String?
    var changed: (() -> Void)?

    init(defaults: UserDefaults = .standard, source: ScheduleSource = NativeScheduleSource()) {
        self.defaults = defaults
        self.source = source
    }

    static let reminderTitle = "Upcoming Meeting"
    static let joinTitle = "Join Meeting"
    static let showReminder = "Show Upcoming Meeting in Root Search"
    static let hideReminder = "Hide Upcoming Meeting from Root Search"
    static let minute: TimeInterval = 60
    static let reminderOptionsTitle = "Root Search Reminder Timing"
    enum ReminderMinutes: Int, CaseIterable { case two = 2, five = 5, ten = 10, fifteen = 15, thirty = 30 }
    enum ReminderBoundary: String {
        case before = "calendarRootReminderMinutesBefore"
        case after = "calendarRootReminderMinutesAfter"
    }

    private static let reminderKey = "calendarRootReminderEnabled"

    var remindersEnabled: Bool {
        get { defaults.bool(forKey: Self.reminderKey) }
        set { defaults.set(newValue, forKey: Self.reminderKey) }
    }

    func reminderMinutes(_ boundary: ReminderBoundary) -> ReminderMinutes {
        ReminderMinutes(rawValue: defaults.integer(forKey: boundary.rawValue)) ?? .ten
    }

    func setReminderMinutes(before: ReminderMinutes, after: ReminderMinutes) {
        defaults.set(before.rawValue, forKey: ReminderBoundary.before.rawValue)
        defaults.set(after.rawValue, forKey: ReminderBoundary.after.rawValue)
    }

    func reminder(at now: Date = Date()) -> ScheduleEvent? {
        guard remindersEnabled, access == .available else { return nil }
        let earliestStart = now.addingTimeInterval(-Double(reminderMinutes(.after).rawValue) * Self.minute)
        let latestStart = now.addingTimeInterval(Double(reminderMinutes(.before).rawValue) * Self.minute)
        return events.first { event in
            !event.allDay && event.end > now && (earliestStart...latestStart).contains(event.start)
                && ScheduleEvent.conference(event.meeting) != nil
        }
    }

    var selected: Set<String>? { defaults.stringArray(forKey: Self.selectionKey).map(Set.init) }

    func select(_ ids: Set<String>?) {
        guard access == .available else { return }
        if let ids { defaults.set(ids.sorted(), forKey: Self.selectionKey) }
        else { defaults.removeObject(forKey: Self.selectionKey) }
        reload()
    }

    func create(_ draft: ScheduleDraft, completion: @escaping (Error?) -> Void) {
        queue.async {
            do {
                guard self.access == .available else { throw ScheduleError.access }
                try self.source.create(draft)
                DispatchQueue.main.async { completion(nil) }
            } catch { DispatchQueue.main.async { completion(error) } }
        }
    }

    var enabled: Bool { defaults.bool(forKey: Self.enabledKey) }
    var access: ScheduleAccess { .resolve(source.status, enabled: enabled) }

    func clear() {
        generation = UUID()
        fetching = false
        notice = nil
        events = []
        calendars = []
    }

    func disable() {
        remindersEnabled = false
        defaults.set(false, forKey: Self.enabledKey)
        clear()
        changed?()
    }

    func enable() {
        guard !fetching else { return }
        switch access {
        case .off, .available:
            defaults.set(true, forKey: Self.enabledKey)
            reload()
        case .request:
            fetching = true
            changed?()
            let token = generation
            queue.async {
                let finished: (Bool, Error?) -> Void = { granted, error in
                    DispatchQueue.main.async {
                        guard self.generation == token else { return }
                        self.fetching = false
                        if granted {
                            self.defaults.set(true, forKey: Self.enabledKey)
                            self.reload()
                        } else {
                            self.notice = error == nil ? nil : "Calendar access was unavailable."
                            self.changed?()
                        }
                    }
                }
                self.source.request(finished)
            }
        default: changed?()
        }
    }

    func reload(message: String? = nil, keepingSnapshot: Bool = false) {
        if keepingSnapshot && access == .available { generation = UUID() }
        else { clear() }
        notice = message
        guard access == .available else { changed?(); return }
        let token = generation
        fetching = true
        changed?()
        queue.async {
            let now = Date()
            guard self.access == .available,
                  let until = Calendar.current.date(byAdding: .day, value: ScheduleEvent.days, to: now) else {
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.fetching = false
                    self.changed?()
                }
                return
            }
            let calendars = self.source.calendars()
            let events = self.source.events(from: now, until: until, selected: self.selected)
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.fetching = false
                if self.access == .available { self.events = events; self.calendars = calendars }
                else { self.clear() }
                self.changed?()
            }
        }
    }

    func matches(_ query: String) -> [ScheduleEvent] {
        guard access == .available else { return [] }
        return events.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }
}
