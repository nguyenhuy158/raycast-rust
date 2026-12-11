import AppKit

final class FileSearchScopeSettings: NSObject {
    static let title = "File Search Folders"
    static let width: CGFloat = 400
    let search: FileSearch
    private let content = FileContentSearchSettings()
    private let ignoreFiles = NSButton(checkboxWithTitle: "Use Ignore Files", target: nil, action: nil)
    private let folders = NSPopUpButton()
    private let remove = NSButton()
    private var draft = [URL]()
    private var sheet: NSAlert?

    init(search: FileSearch) { self.search = search }

    func show(in window: NSWindow, changed: @escaping () -> Void) {
        guard sheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = Self.title
        alert.informativeText = "Search Files and Recently Used include items from these folders."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let add = NSButton(title: "Add Folder…", target: self, action: #selector(addFolders))
        remove.title = "Remove Folder"
        remove.target = self
        remove.action = #selector(removeFolder)
        let reset = NSButton(title: "Restore Defaults", target: self, action: #selector(restoreDefaults))
        folders.setAccessibilityLabel("Search folders")
        let buttons = NSStackView(views: [add, remove, reset])
        let stack = NSStackView(views: [folders, buttons, content, ignoreFiles])
        stack.orientation = .vertical
        stack.alignment = .leading
        folders.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
        content.enabled = search.contentSearchEnabled
        ignoreFiles.state = search.usesIgnoreFiles ? .on : .off
        draft = search.scopes
        update()
        stack.frame.size = stack.fittingSize
        alert.accessoryView = stack
        sheet = alert
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn {
                if self.draft == self.search.defaultScopes { self.search.resetScopes() } else { self.search.setScopes(self.draft) }
                self.search.contentSearchEnabled = self.content.enabled
                self.search.usesIgnoreFiles = self.ignoreFiles.state == .on
                changed()
            }
            self.sheet = nil
        }
    }

    private func update() {
        content.checkCoverage(draft)
        folders.removeAllItems()
        folders.addItems(withTitles: draft.map { ($0.path as NSString).abbreviatingWithTildeInPath })
        remove.isEnabled = !draft.isEmpty
        folders.isEnabled = !draft.isEmpty
        if draft.isEmpty { folders.addItem(withTitle: "No search folders") }
    }

    @objc private func addFolders() {
        guard let window = sheet?.window else { return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = true
        picker.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK else { return }
            for folder in picker.urls where !self.draft.contains(where: { $0.standardizedFileURL.path == folder.standardizedFileURL.path }) {
                self.draft.append(folder)
            }
            self.update()
            if !self.draft.isEmpty { self.folders.selectItem(at: self.draft.count - 1) }
        }
    }

    @objc private func removeFolder() {
        let index = folders.indexOfSelectedItem
        guard draft.indices.contains(index) else { return }
        draft.remove(at: index)
        update()
    }

    @objc private func restoreDefaults() {
        ignoreFiles.state = .on
        content.enabled = false
        draft = search.defaultScopes
        update()
    }
}
