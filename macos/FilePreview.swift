import AppKit
import Carbon
import Quartz

final class FilePreview: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let title = "Quick Look"
    static func opens(key: Int, modifiers: NSEvent.ModifierFlags, listFocused: Bool) -> Bool {
        let flags = modifiers.intersection([.command, .option, .shift, .control])
        if flags == .command { return [kVK_ANSI_Y, kVK_ANSI_L].contains(key) }
        return key == kVK_Space && flags.isEmpty && listFocused
    }

    private(set) var urls: [URL] = []
    private var eventMonitor: Any?
    private var initialIndex = 0
    private weak var panel: QLPreviewPanel?
    private var didClose: ((URL?) -> Void)?

    func show(urls: [URL], selected: URL, onClose: @escaping (URL?) -> Void) {
        guard let index = urls.firstIndex(of: selected), let preview = QLPreviewPanel.shared() else { return }
        self.urls = urls
        initialIndex = index
        didClose = onClose
        preview.updateController()
        preview.makeKeyAndOrderFront(nil)
    }

    func begin(_ panel: QLPreviewPanel) {
        self.panel = panel
        removeEventMonitor()
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            guard let self, let panel, event.window === panel else { return event }
            return self.handle(event, in: panel) ? nil : event
        }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = initialIndex
    }

    func end(_ panel: QLPreviewPanel) {
        let index = panel.currentPreviewItemIndex
        panel.dataSource = nil
        panel.delegate = nil
        self.panel = nil
        finish(at: index)
    }

    func close(returnToSearch: Bool) {
        guard !urls.isEmpty else { return }
        if !returnToSearch { didClose = nil }
        guard let panel else { urls = []; didClose = nil; return }
        let index = panel.currentPreviewItemIndex
        panel.close()
        finish(at: index)
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel else { return }
        finish(at: panel.currentPreviewItemIndex)
    }

    private func finish(at index: Int) {
        removeEventMonitor()
        let selected = urls.indices.contains(index) ? urls[index] : nil
        urls = []
        let callback = didClose
        didClose = nil
        callback?(selected)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard urls.indices.contains(index) else { return nil }
        return urls[index] as NSURL
    }

    private func removeEventMonitor() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
    }

    private func handle(_ event: NSEvent, in panel: QLPreviewPanel) -> Bool {
        let key = Int(event.keyCode)
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if (flags.isEmpty && [kVK_Escape, kVK_Space].contains(key)) ||
           (flags == .command && [kVK_ANSI_Y, kVK_ANSI_L].contains(key)) {
            close(returnToSearch: true)
            return true
        }
        guard flags.isEmpty, [kVK_UpArrow, kVK_DownArrow].contains(key) else { return false }
        let index = panel.currentPreviewItemIndex + (key == kVK_DownArrow ? 1 : -1)
        if urls.indices.contains(index) { panel.currentPreviewItemIndex = index }
        return true
    }
}
