import AppKit
import Carbon

struct CommandHotkey: Codable {
    let id: FavoriteID
    let name: String
    let shortcut: LauncherShortcut
}

final class CommandHotkeys {
    private static let preference = "commandHotkeys"
    private let defaults: UserDefaults
    private let run: (FavoriteID) -> Void
    private var active: [FavoriteID: GlobalShortcut] = [:]
    private(set) var bindings: [CommandHotkey]
    private(set) var unavailable: Set<FavoriteID> = []
    var recording: ((LauncherShortcut) -> Void)?

    init(defaults: UserDefaults = .standard, run: @escaping (FavoriteID) -> Void) {
        self.defaults = defaults
        self.run = run
        bindings = defaults.data(forKey: Self.preference).flatMap { try? PropertyListDecoder().decode([CommandHotkey].self, from: $0) } ?? []
    }

    func binding(_ id: FavoriteID) -> CommandHotkey? { bindings.first { $0.id == id } }

    func start() {
        for model in bindings where active[model.id] == nil {
            if register(model.id, model.shortcut) != nil { unavailable.insert(model.id) }
        }
    }

    func stop() {
        for handler in active.values { handler.stop() }
        active.removeAll()
        recording = nil
    }

    func assign(_ shortcut: LauncherShortcut, id: FavoriteID, name: String) -> String? {
        var next = bindings.filter { $0.id != id }
        guard !next.contains(where: { $0.shortcut.key == shortcut.key && $0.shortcut.modifiers == shortcut.modifiers }) else {
            return GlobalShortcut.collision
        }
        next.append(CommandHotkey(id: id, name: name, shortcut: shortcut))
        guard let data = try? PropertyListEncoder().encode(next) else { return GlobalShortcut.unavailable }
        if let error = register(id, shortcut) { return error }
        bindings = next
        defaults.set(data, forKey: Self.preference)
        return nil
    }

    func remove(_ id: FavoriteID) {
        let next = bindings.filter { $0.id != id }
        guard let data = try? PropertyListEncoder().encode(next) else { return }
        active.removeValue(forKey: id)?.stop()
        unavailable.remove(id)
        bindings = next
        defaults.set(data, forKey: Self.preference)
    }

    private func register(_ id: FavoriteID, _ shortcut: LauncherShortcut) -> String? {
        if let existing = active[id] { return existing.apply(shortcut) }
        let binding = GlobalShortcut(command: shortcut) { [weak self] in
            guard let self else { return }
            if let recording = self.recording, let shortcut = self.active[id]?.shortcut { recording(shortcut) }
            else { self.run(id) }
        }
        if let error = binding.start() { binding.stop(); return error }
        active[id] = binding
        unavailable.remove(id)
        return nil
    }
}

extension CommandHotkeys {
    static let setTitle = "Set Hotkey…"
    static let editTitle = "Edit Hotkey…"

    func record(id: FavoriteID, name: String, in parent: NSWindow, changed: @escaping () -> Void) {
        guard parent.attachedSheet == nil, recording == nil else { return }
        let alert = NSAlert()
        let current = binding(id)
        alert.messageText = current == nil ? "Set Hotkey" : "Edit Hotkey"
        alert.informativeText = "Press a key combination for " + name + "."
        let status = NSTextField(wrappingLabelWithString: current?.shortcut.title ?? "Include Control, Option or Command, or press a function key.")
        status.frame.size = NSSize(width: 320, height: 42)
        alert.accessoryView = status
        alert.addButton(withTitle: "Cancel")
        if current != nil { alert.addButton(withTitle: "Remove Hotkey") }
        let sheet = alert.window
        recording = { [weak self, weak parent, weak sheet] candidate in
            guard let self, let parent, let sheet, sheet.isKeyWindow, NSApp.isActive else { return }
            if let error = self.assign(candidate, id: id, name: name) { status.stringValue = error }
            else { parent.endSheet(sheet, returnCode: .OK) }
        }
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.window === sheet else { return event }
            if Int(event.keyCode) == kVK_Escape { parent.endSheet(sheet, returnCode: .cancel); return nil }
            guard !event.isARepeat else { return nil }
            if let key = LauncherShortcut.record(event) { self?.recording?(key) }
            else { status.stringValue = "Include Control, Option or Command, or press a function key." }
            return nil
        }
        alert.beginSheetModal(for: parent) { [weak self] response in
            if let monitor { NSEvent.removeMonitor(monitor) }
            self?.recording = nil
            if response == .alertSecondButtonReturn { self?.remove(id) }
            changed()
        }
    }
}
