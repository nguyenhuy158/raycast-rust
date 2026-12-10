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

final class Schedule {
    static let title = "My Schedule"
    static let enableTitle = "Enable Calendar Access"
    static let settingsTitle = "Open Calendar Privacy Settings"
    private static let enabledKey = "calendarAgendaEnabled"
    private let queue = DispatchQueue(label: "raycast-rust.calendar")
    private lazy var store = EKEventStore()
    private let defaults: UserDefaults
    private var generation = UUID()
    private(set) var events: [ScheduleEvent] = []
    private(set) var fetching = false
    private(set) var notice: String?
    var changed: (() -> Void)?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var enabled: Bool { defaults.bool(forKey: Self.enabledKey) }
    var access: ScheduleAccess { .resolve(EKEventStore.authorizationStatus(for: .event), enabled: enabled) }

    func clear() {
        generation = UUID()
        fetching = false
        notice = nil
        events = []
    }

    func disable() {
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
                if #available(macOS 14, *) { self.store.requestFullAccessToEvents(completion: finished) }
                else { self.store.requestAccess(to: .event, completion: finished) }
            }
        default: changed?()
        }
    }

    func reload() {
        clear()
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
            let predicate = self.store.predicateForEvents(withStart: now, end: until, calendars: nil)
            let events = self.store.events(matching: predicate).compactMap { event -> ScheduleEvent? in
                guard let start = event.startDate, let end = event.endDate,
                      end > now, start < until, event.status != .canceled else { return nil }
                return ScheduleEvent(id: event.calendarItemIdentifier, title: event.title ?? "Untitled event", start: start, end: end,
                                     allDay: event.isAllDay, meeting: ScheduleEvent.meetingURL(url: event.url, location: event.location, notes: event.notes))
            }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.fetching = false
                if self.access == .available { self.events = events }
                self.changed?()
            }
        }
    }

    func matches(_ query: String) -> [ScheduleEvent] {
        guard access == .available else { return [] }
        return events.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }
}
