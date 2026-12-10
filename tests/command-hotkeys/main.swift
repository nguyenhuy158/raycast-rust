import AppKit
import Carbon

let app = NSApplication.shared
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let mask = UInt32(cmdKey | controlKey | optionKey | shiftKey)
func key(_ code: Int, _ label: String) -> LauncherShortcut {
    LauncherShortcut(key: UInt32(code), modifiers: mask, label: label)
}
let original = key(kVK_F17, "F17")
let updated = key(kVK_F18, "F18")
let launcherKey = key(kVK_F19, "F19")
let id = FavoriteID.clipboardHistory
let other = FavoriteID.searchFiles
defaults.set(try JSONEncoder().encode(launcherKey), forKey: GlobalShortcut.preference)
let launcher = GlobalShortcut(defaults: defaults) {}
precondition(launcher.start() == nil)
defer { launcher.stop() }
var invoked: [FavoriteID] = []
let commands = CommandHotkeys(defaults: defaults) { invoked.append($0) }
commands.start()
precondition(commands.assign(original, id: id, name: "Clipboard History") == nil)
precondition(commands.assign(original, id: other, name: "Search Files") == GlobalShortcut.collision)
precondition(commands.assign(launcherKey, id: id, name: "Clipboard History") == GlobalShortcut.collision)
precondition(commands.binding(id)?.shortcut == original)
precondition(commands.assign(updated, id: id, name: "Clipboard History") == nil)
precondition(commands.assign(original, id: other, name: "Search Files") == nil)
commands.stop()
let restored = CommandHotkeys(defaults: defaults) { invoked.append($0) }
let competitor = GlobalShortcut(command: original) {}
precondition(competitor.start() == nil)
restored.start()
precondition(restored.unavailable == [other] && restored.binding(id)?.shortcut == updated)
competitor.stop()
restored.start()
precondition(restored.unavailable.isEmpty)
restored.remove(id)
precondition(restored.binding(id) == nil && restored.binding(other)?.shortcut == original)
let freed = GlobalShortcut(command: updated) {}
precondition(freed.start() == nil)
freed.stop()
restored.stop()
let final = CommandHotkeys(defaults: defaults) { _ in }
precondition(final.bindings.count == 1 && final.binding(other)?.shortcut == original)
print("Command and launcher collisions, previous binding retention, change, retry, removal and persistence passed")
