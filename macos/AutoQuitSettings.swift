import AppKit
import UniformTypeIdentifiers

final class AutoQuitSettings: NSObject {
    private let store: AutoQuit
    private let defaultDuration = NSPopUpButton()
    private let apps = NSPopUpButton()
    private let duration = NSPopUpButton()
    private let remove = NSButton()
    private var sheet: NSAlert?
    private static let defaultLabel = "Use Default"

    init(_ store: AutoQuit) { self.store = store }

    func show(in window: NSWindow) {
        guard sheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = AutoQuit.title
        alert.informativeText = "Quit selected apps after they stay in the background for the chosen duration."
        let intervals = AutoQuit.durations.map { $0 == 1 ? "1 minute" : "\($0) minutes" }
        defaultDuration.removeAllItems()
        defaultDuration.addItems(withTitles: intervals)
        defaultDuration.selectItem(at: AutoQuit.durations.firstIndex(of: store.defaultMinutes)!)
        defaultDuration.target = self
        defaultDuration.action = #selector(setDefault)
        apps.target = self
        apps.action = #selector(selectApp)
        duration.removeAllItems()
        duration.addItems(withTitles: [Self.defaultLabel] + intervals)
        duration.target = self
        duration.action = #selector(setAppDuration)
        let add = NSButton(title: "Add Application…", target: self, action: #selector(addApp))
        remove.title = "Remove"
        remove.target = self
        remove.action = #selector(removeApp)
        let defaultRow = NSStackView(views: [NSTextField(labelWithString: "Default duration"), defaultDuration])
        let appRow = NSStackView(views: [apps, duration])
        let stack = NSStackView(views: [defaultRow, appRow, NSStackView(views: [add, remove])])
        stack.orientation = .vertical
        stack.alignment = .leading
        refresh()
        stack.frame.size = stack.fittingSize
        alert.accessoryView = stack
        alert.addButton(withTitle: "Done")
        sheet = alert
        alert.beginSheetModal(for: window) { [weak self] _ in self?.sheet = nil }
    }

    private func refresh(selecting selected: String? = nil) {
        apps.removeAllItems()
        for id in store.rules.keys.sorted() {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let title = url.map { FileManager.default.displayName(atPath: $0.path) } ?? id
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = id
            apps.menu?.addItem(item)
            if selected == id { apps.select(item) }
        }
        if apps.numberOfItems == 0 { apps.addItem(withTitle: "No applications selected") }
        selectApp()
    }

    @objc private func selectApp() {
        let id = apps.selectedItem?.representedObject as? String
        apps.isEnabled = id != nil
        remove.isEnabled = id != nil
        duration.isEnabled = id != nil
        let minutes = id.flatMap { store.rules[$0] } ?? AutoQuit.inherited
        duration.selectItem(at: AutoQuit.durations.firstIndex(of: minutes).map { $0 + 1 } ?? 0)
    }

    @objc private func setDefault() { store.defaultMinutes = AutoQuit.durations[defaultDuration.indexOfSelectedItem] }

    @objc private func setAppDuration() {
        guard let id = apps.selectedItem?.representedObject as? String else { return }
        let index = duration.indexOfSelectedItem
        store.set(id, minutes: index == 0 ? AutoQuit.inherited : AutoQuit.durations[index - 1])
    }

    @objc private func removeApp() {
        guard let id = apps.selectedItem?.representedObject as? String else { return }
        store.set(id, minutes: nil)
        refresh()
    }

    @objc private func addApp() {
        guard let window = sheet?.window else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        picker.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = picker.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
            guard AutoQuit.permits(id) else {
                let protected = NSAlert()
                protected.messageText = "This application is excluded from Auto Quit."
                protected.beginSheetModal(for: window)
                return
            }
            if self.store.rules[id] == nil { self.store.set(id, minutes: AutoQuit.inherited) }
            self.refresh(selecting: id)
        }
    }
}
