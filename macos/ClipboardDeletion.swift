import AppKit

enum ClipboardDeletionScope: String, CaseIterable {
    case fiveMinutes = "Last 5 Minutes"
    case fifteenMinutes = "Last 15 Minutes"
    case thirtyMinutes = "Last 30 Minutes"
    case oneHour = "Last Hour"
    case oneDay = "Last 24 Hours"
    case all = "All Entries"

    private static let secondsPerMinute: TimeInterval = 60
    private static let minutesPerHour: TimeInterval = 60
    private static let hoursPerDay: TimeInterval = 24

    private var minutes: TimeInterval? {
        switch self {
        case .fiveMinutes: return 5
        case .fifteenMinutes: return 15
        case .thirtyMinutes: return 30
        case .oneHour: return Self.minutesPerHour
        case .oneDay: return Self.minutesPerHour * Self.hoursPerDay
        case .all: return nil
        }
    }

    func includes(_ date: Date?, now: Date) -> Bool {
        guard let minutes else { return true }
        guard let date else { return false }
        return (now.addingTimeInterval(-minutes * Self.secondsPerMinute)...now).contains(date)
    }
}

struct ClipboardDeletion {
    static let title = "Delete Entries…"
    struct Entry: Hashable {
        let id: UUID
        let date: Date?
        let pinned: Bool

        init(_ entry: ClipboardEntry) {
            id = entry.id
            date = entry.recordedDate
            pinned = entry.pinned
        }
    }

    let scope: ClipboardDeletionScope
    let entries: Set<Entry>
    let pinned: Int
    let undated: Int

    init(entries: [Entry], scope: ClipboardDeletionScope, includingPinned: Bool, now: Date) {
        self.scope = scope
        let targets = entries.filter { (includingPinned || !$0.pinned) && scope.includes($0.date, now: now) }
        self.entries = Set(targets)
        pinned = targets.filter(\.pinned).count
        undated = targets.filter { $0.date == nil }.count
    }

    var confirmation: NSAlert {
        let alert = NSAlert()
        alert.messageText = entries.count == 1 ? "Delete 1 clipboard entry?" : "Delete \(entries.count) clipboard entries?"
        alert.informativeText = "\(scope.rawValue) · \(pinned) pinned · \(undated) without a copy date. This cannot be undone."
        alert.addButton(withTitle: "Cancel")
        let remove = alert.addButton(withTitle: "Delete")
        if #available(macOS 11, *) { remove.hasDestructiveAction = true }
        remove.isEnabled = !entries.isEmpty
        return alert
    }
}
