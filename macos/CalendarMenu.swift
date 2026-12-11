import AppKit
import EventKit

final class CalendarMenu: NSObject, NSMenuDelegate {
    static let showTitle = "Show Agenda in Menu Bar"
    static let hideTitle = "Hide Agenda from Menu Bar"
    static let dismissTitle = "Dismiss Event"
    private static let dismissedKey = "calendarMenuDismissedOccurrences"
    private struct Occurrence: Codable {
        let id: String
        let start: Date
        let end: Date

        func matches(_ event: ScheduleEvent) -> Bool { id == event.id && start == event.start }
    }
    private var dismissed: [Occurrence]
    private static let preference = "calendarMenuEnabled"
    private static let meetingFilter = "calendarMenuOnlyMeetings"
    private static let tick: TimeInterval = 60
    private static let refreshInterval: TimeInterval = 15 * tick
    private static let limit = 10
    private static let titleLimit = 32
    private static let changeDelay = DispatchTimeInterval.milliseconds(500)
    private let schedule: Schedule
    private let defaults: UserDefaults
    private let clock: () -> Date
    private let open: (URL) -> Bool
    private let showAgenda: () -> Void
    private let menu = NSMenu()
    private var statusItem: NSStatusItem?
    private var timer: Timer?
    private var refreshAfter = Date.distantPast
    private var changedData: DispatchWorkItem?

    init(schedule: Schedule, defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init,
         open: @escaping (URL) -> Bool = NSWorkspace.shared.open, showAgenda: @escaping () -> Void) {
        self.schedule = schedule
        self.defaults = defaults
        self.dismissed = defaults.data(forKey: Self.dismissedKey).flatMap { try? JSONDecoder().decode([Occurrence].self, from: $0) } ?? []
        self.clock = clock
        self.open = open
        self.showAgenda = showAgenda
        super.init()
        menu.delegate = self
    }

    var enabled: Bool { defaults.bool(forKey: Self.preference) }
    var showing: Bool { statusItem != nil }
    private var onlyMeetings: Bool { defaults.object(forKey: Self.meetingFilter) as? Bool ?? true }

    func setEnabled(_ value: Bool) {
        guard !value || schedule.access == .available else { return }
        defaults.set(value, forKey: Self.preference)
        start()
    }

    func start() {
        update()
        if showing { reload() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        changedData?.cancel()
        changedData = nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        menu.removeAllItems()
    }

    func update() {
        guard enabled, schedule.access == .available else { if showing { stop() }; return }
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "Raycast Rust Calendar"
            item.button?.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: Schedule.title)
            item.button?.imagePosition = .imageLeading
            item.menu = menu
            statusItem = item
            timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in self?.tick() }
            NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .EKEventStoreChanged, object: nil)
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(changed), name: NSWorkspace.didWakeNotification, object: nil)
        }
        guard let button = statusItem?.button else { return }
        let current = upcoming().first
        let label = current.map { event in
            let title = String(event.title.prefix(Self.titleLimit))
            let now = clock()
            let today = Calendar.current.isDate(event.start, inSameDayAs: now)
            let detail = event.start <= now ? "Now" : DateFormatter.localizedString(from: event.start, dateStyle: today ? .none : .short, timeStyle: .short)
            return " " + title + " · " + detail
        } ?? ""
        if button.title != label { button.title = label }
        button.toolTip = current?.title ?? Schedule.title
    }

    @objc private func changed() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.showing else { return }
            self.changedData?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.reload() }
            self.changedData = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.changeDelay, execute: work)
        }
    }

    private func tick() {
        update()
        if showing, clock() >= refreshAfter { reload() }
    }

    private func reload() {
        guard showing, enabled, schedule.access == .available else { update(); return }
        refreshAfter = clock().addingTimeInterval(Self.refreshInterval)
        schedule.reload(keepingSnapshot: true)
    }

    private func upcoming() -> [ScheduleEvent] {
        guard enabled, schedule.access == .available else { return [] }
        let date = clock()
        if dismissed.contains(where: { $0.end <= date }) {
            dismissed.removeAll { $0.end <= date }
            saveDismissed()
        }
        return schedule.events.filter { event in
            event.end > date && (!onlyMeetings || ScheduleEvent.conference(event.meeting) != nil) &&
                !dismissed.contains { $0.matches(event) }
        }
    }

    private func saveDismissed() {
        if dismissed.isEmpty { defaults.removeObject(forKey: Self.dismissedKey) }
        else if let data = try? JSONEncoder().encode(dismissed) { defaults.set(data, forKey: Self.dismissedKey) }
    }

    @objc private func dismissEvent(_ sender: NSMenuItem) {
        guard let requested = sender.representedObject as? Occurrence, let event = upcoming().first,
              requested.matches(event) else { return }
        dismissed.append(Occurrence(id: event.id, start: event.start, end: event.end))
        saveDismissed()
        if showing { update() }
    }

    private func add(_ title: String, action: Selector?, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard enabled, schedule.access == .available else { return }
        let events = upcoming()
        if events.isEmpty {
            _ = add(schedule.fetching ? "Loading events…" : "No upcoming events", action: nil, to: menu)
        }
        for event in events.prefix(Self.limit) {
            let joinable = ScheduleEvent.conference(event.meeting) != nil
            let label = (joinable ? "Join " : "") + event.title + " · " + event.time
            let item = add(label, action: #selector(activateEvent(_:)), to: menu)
            item.representedObject = event
            item.image = NSImage(systemSymbolName: joinable ? "video" : "calendar", accessibilityDescription: nil)
        }
        menu.addItem(.separator())
        if let first = events.first {
            let dismiss = add(Self.dismissTitle, action: #selector(dismissEvent(_:)), to: menu)
            dismiss.representedObject = Occurrence(id: first.id, start: first.start, end: first.end)
        }
        _ = add(Schedule.title, action: #selector(openAgenda), to: menu)
        let filter = add("Only Meetings with Links", action: #selector(toggleFilter), to: menu)
        filter.state = onlyMeetings ? .on : .off
        _ = add(Self.hideTitle, action: #selector(hide), to: menu)
    }

    @objc private func activateEvent(_ sender: NSMenuItem) {
        guard let requested = sender.representedObject as? ScheduleEvent,
              let current = upcoming().first(where: { $0.id == requested.id && $0.start == requested.start }),
              let url = ScheduleEvent.conference(current.meeting) ?? current.calendarURL else { return }
        if !open(url) { showAgenda() }
    }

    @objc private func openAgenda() { showAgenda() }
    @objc private func hide() { setEnabled(false) }
    @objc private func toggleFilter() { defaults.set(!onlyMeetings, forKey: Self.meetingFilter); update() }
}
