import AppKit
import Carbon

let app = NSApplication.shared
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 750, height: 474), styleMask: .borderless, backing: .buffered, defer: false)
let host = window.contentView!
let rootSearch = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 40))
host.addSubview(rootSearch)
let items = ["Paste Entry", "Copy Text", "Copy QR Code"].map { NSMenuItem(title: $0, action: nil, keyEquivalent: "") }
items.last?.representedObject = "qr"
items.last?.keyEquivalent = "c"
items.last?.keyEquivalentModifierMask = [.control, .shift]
var chosen: NSMenuItem?
var closed = false
let panel = ActionPanel(items: items, title: "Image sample", in: host, above: 40) { item in
    chosen = item
    closed = true
    window.makeFirstResponder(rootSearch)
}

func allSubviews(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(allSubviews) }
panel.layoutSubtreeIfNeeded()
let card = panel.subviews.compactMap { $0 as? NSBox }.first!
precondition(panel.bounds.contains(card.frame) && card.frame.minY >= 40)
let filter = allSubviews(panel).compactMap { $0 as? NSTextField }.first { $0.isEditable }!
func search(_ text: String) {
    filter.stringValue = text
    panel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: filter))
}

let row = panel.tableView(NSTableView(), viewFor: nil, row: 2)!
precondition(row.accessibilityLabel() == "Copy QR Code ⌃ ⇧ C")
let labels = allSubviews(row).compactMap { ($0 as? NSTextField)?.stringValue }
precondition(labels.contains("⌃") && labels.contains("⇧") && labels.contains("C") && !labels.contains("⌘"))
let actionList = allSubviews(panel).compactMap { $0 as? NSScrollView }.first!
precondition(!actionList.hasVerticalScroller)
let fullHeight = card.frame.height
search("cqc")
panel.layoutSubtreeIfNeeded()
let filteredHeight = card.frame.height
precondition(filteredHeight < fullHeight && card.frame.minY >= 40)
precondition(panel.handle(kVK_Return, modifiers: []) && chosen === items.last && chosen?.representedObject as? String == "qr")
chosen = nil
search("no matching command")
precondition(panel.handle(kVK_Return, modifiers: []) && chosen == nil)
search("")
panel.layoutSubtreeIfNeeded()
precondition(card.frame.height > filteredHeight && panel.bounds.contains(card.frame))
precondition(panel.handle(kVK_DownArrow, modifiers: []))
precondition(panel.handle(kVK_Return, modifiers: []) && chosen === items[1])
closed = false
precondition(panel.handle(kVK_Escape, modifiers: []) && closed && chosen == nil)
precondition(rootSearch.currentEditor() === window.firstResponder)
closed = false
precondition(panel.handle(kVK_ANSI_K, modifiers: .command) && closed)
print("Action panel filtering, arrows, Return payload, Escape, Cmd-K and focus return passed")

precondition(QueryAction.localPath("relative/path") == nil)
precondition(QueryAction.localPath("https://example.com/path") == nil)
precondition(QueryAction.localPath("/a folder/test.txt") == "/a folder/test.txt")
precondition(QueryAction.localPath("~/a folder/test.txt") == NSHomeDirectory() + "/a folder/test.txt")
precondition(!QueryAction.openPath.open(query: NSTemporaryDirectory() + UUID().uuidString))
