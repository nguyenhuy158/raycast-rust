import AppKit

enum CalendarForms {
    private static let pickerWidth: CGFloat = 360
    private static let pickerHeight: CGFloat = 190

    static func reminderOptions(in parent: NSWindow, schedule: Schedule) {
        guard parent.attachedSheet == nil, schedule.access == .available else { return }
        let alert = NSAlert()
        alert.messageText = Schedule.reminderOptionsTitle
        alert.informativeText = "Choose when a meeting appears in root search relative to its start."
        func picker(_ label: String, _ boundary: Schedule.ReminderBoundary) -> NSPopUpButton {
            let button = NSPopUpButton()
            button.setAccessibilityLabel(label)
            for duration in Schedule.ReminderMinutes.allCases {
                button.addItem(withTitle: "\(duration.rawValue) minutes")
                button.lastItem?.tag = duration.rawValue
            }
            button.selectItem(withTag: schedule.reminderMinutes(boundary).rawValue)
            return button
        }
        let beforeLabel = "Before start"
        let afterLabel = "After start"
        let before = picker(beforeLabel, .before)
        let after = picker(afterLabel, .after)
        let grid = NSGridView(views: [[NSTextField(labelWithString: beforeLabel), before],
                                      [NSTextField(labelWithString: afterLabel), after]])
        grid.setFrameSize(grid.fittingSize)
        alert.accessoryView = grid
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: parent) { response in
            guard response == .alertFirstButtonReturn, schedule.access == .available,
                  let lead = Schedule.ReminderMinutes(rawValue: before.selectedTag()),
                  let grace = Schedule.ReminderMinutes(rawValue: after.selectedTag()) else { return }
            schedule.setReminderMinutes(before: lead, after: grace)
        }
    }

    static func choose(in parent: NSWindow, schedule: Schedule) {
        guard parent.attachedSheet == nil, schedule.access == .available else { return }
        let alert = NSAlert()
        alert.messageText = Schedule.selectTitle
        alert.informativeText = "Show events from these calendars in My Schedule."
        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .leading
        let selected = schedule.selected
        var choices: [(String, NSButton)] = []
        for calendar in schedule.calendars {
            let check = NSButton(checkboxWithTitle: calendar.name, target: nil, action: nil)
            check.state = selected?.contains(calendar.id) == false ? .off : .on
            list.addArrangedSubview(check)
            choices.append((calendar.id, check))
        }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: pickerWidth, height: min(pickerHeight, list.fittingSize.height)))
        scroll.hasVerticalScroller = true
        list.setFrameSize(NSSize(width: pickerWidth, height: list.fittingSize.height))
        scroll.documentView = list
        alert.accessoryView = scroll
        alert.addButton(withTitle: "Save Selection")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "All Calendars")
        alert.beginSheetModal(for: parent) { response in
            if response == .alertThirdButtonReturn { schedule.select(nil) }
            else if response == .alertFirstButtonReturn { schedule.select(Set(choices.filter { $0.1.state == .on }.map(\.0))) }
        }
    }
}

final class CalendarEventEditor: NSObject {
    private static let inset: CGFloat = 20
    private static let width: CGFloat = 490
    private static let height: CGFloat = 384
    private static let fieldWidth: CGFloat = 300
    private let schedule: Schedule
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
    private let titleField = NSTextField()
    private let calendars = NSPopUpButton()
    private let start = NSDatePicker()
    private let end = NSDatePicker()
    private static let locationLabel = "Location"
    private static let notesLabel = "Notes"
    private static let notesHeight: CGFloat = 64
    private let location = NSTextField()
    private let notes = NSTextView()
    private let link = NSTextField()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let save = NSButton()
    private let cancel = NSButton()
    private var saving = false

    init(schedule: Schedule) {
        self.schedule = schedule
        super.init()
        panel.title = Schedule.createTitle
        panel.isReleasedWhenClosed = false
        titleField.placeholderString = "Event title"
        titleField.setAccessibilityLabel("Event title")
        link.placeholderString = "Optional HTTPS meeting link"
        link.setAccessibilityLabel("Meeting link")
        location.setAccessibilityLabel(Self.locationLabel)
        notes.setAccessibilityLabel(Self.notesLabel)
        notes.isRichText = false
        notes.font = .systemFont(ofSize: NSFont.systemFontSize)
        let notesScroll = NSScrollView()
        notesScroll.borderType = .bezelBorder
        notesScroll.hasVerticalScroller = true
        notesScroll.documentView = notes
        notes.autoresizingMask = [.width]
        notesScroll.heightAnchor.constraint(equalToConstant: Self.notesHeight).isActive = true
        calendars.setAccessibilityLabel("Destination calendar")
        for picker in [start, end] {
            picker.datePickerElements = [.yearMonthDay, .hourMinute]
            picker.datePickerStyle = .textFieldAndStepper
        }
        start.setAccessibilityLabel("Start date and time")
        end.setAccessibilityLabel("End date and time")
        save.title = Schedule.createTitle
        save.target = self
        save.action = #selector(create)
        save.keyEquivalent = "\r"
        save.keyEquivalentModifierMask = [.command]
        cancel.title = "Cancel"
        cancel.target = self
        cancel.action = #selector(close)
        cancel.keyEquivalent = "\u{1b}"
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Title"), titleField], [NSTextField(labelWithString: "Calendar"), calendars],
            [NSTextField(labelWithString: "Starts"), start], [NSTextField(labelWithString: "Ends"), end],
            [NSTextField(labelWithString: Self.locationLabel), location],
            [NSTextField(labelWithString: "Meeting link"), link],
            [NSTextField(labelWithString: Self.notesLabel), notesScroll]
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill
        let heading = NSTextField(labelWithString: Schedule.createTitle)
        heading.font = .preferredFont(forTextStyle: .headline)
        let stack = NSStackView(views: [heading, grid, message, NSStackView(views: [cancel, save])])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.translatesAutoresizingMaskIntoConstraints = false
        if let content = panel.contentView {
            content.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.inset),
                stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.inset),
                stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                heading.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
                titleField.widthAnchor.constraint(equalToConstant: Self.fieldWidth),
                grid.widthAnchor.constraint(equalTo: stack.widthAnchor)
            ])
        }
    }

    func show(in parent: NSWindow) {
        guard parent.attachedSheet == nil, schedule.access == .available else { return }
        titleField.stringValue = ""
        link.stringValue = ""
        location.stringValue = ""
        notes.string = ""
        start.dateValue = Date()
        end.dateValue = Calendar.current.date(byAdding: .hour, value: 1, to: start.dateValue) ?? start.dateValue
        calendars.removeAllItems()
        for calendar in schedule.calendars where calendar.writable {
            let item = NSMenuItem(title: calendar.name, action: nil, keyEquivalent: "")
            item.representedObject = calendar.id
            calendars.menu?.addItem(item)
            if calendar.preferred { calendars.select(item) }
        }
        message.stringValue = calendars.numberOfItems > 0 ? "" : "No writable event calendars are available."
        save.isEnabled = calendars.numberOfItems > 0
        cancel.isEnabled = true
        parent.beginSheet(panel)
        panel.makeFirstResponder(titleField)
    }

    @objc private func create() {
        guard !saving, let id = calendars.selectedItem?.representedObject as? String else { return }
        do {
            let draft = try ScheduleDraft(title: titleField.stringValue, start: start.dateValue, end: end.dateValue, calendarID: id, link: link.stringValue, location: location.stringValue, notes: notes.string)
            saving = true
            save.isEnabled = false
            cancel.isEnabled = false
            schedule.create(draft) { [weak self] error in
                guard let self else { return }
                self.saving = false
                self.save.isEnabled = true
                self.cancel.isEnabled = true
                if let error { self.message.stringValue = error.localizedDescription; return }
                self.close()
                let hidden = self.schedule.selected?.contains(draft.calendarID) == false
                self.schedule.reload(message: hidden ? "Event created in a calendar hidden from My Schedule." : "Event created.")
            }
        } catch { message.stringValue = error.localizedDescription }
    }

    @objc private func close() {
        if !saving { panel.sheetParent?.endSheet(panel) }
    }
}
