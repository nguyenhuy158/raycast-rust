import AppKit
import Carbon

let app = NSApplication.shared
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let modifiers = UInt32(cmdKey | controlKey | optionKey | shiftKey)
let original = LauncherShortcut(key: UInt32(kVK_F17), modifiers: modifiers, label: "F17")
let requested = LauncherShortcut(key: UInt32(kVK_F18), modifiers: modifiers, label: "F18")
let taken = LauncherShortcut(key: UInt32(kVK_F19), modifiers: modifiers, label: "F19")
precondition(GlobalShortcut(defaults: defaults) {}.shortcut == .standard)
defaults.set(try JSONEncoder().encode(original), forKey: GlobalShortcut.preference)
var invoked = 0
let binding = GlobalShortcut(defaults: defaults) { invoked += 1 }
precondition(binding.start() == nil)
defer { binding.stop() }
var competing: EventHotKeyRef?
let competitor = EventHotKeyID(signature: OSType(kEventClassApplication), id: 99)
func reserve(_ shortcut: LauncherShortcut, _ reference: inout EventHotKeyRef?) -> OSStatus {
    RegisterEventHotKey(shortcut.key, shortcut.modifiers, competitor, GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &reference)
}
precondition(reserve(taken, &competing) == noErr)
defer { if let competing { UnregisterEventHotKey(competing) } }
precondition(binding.apply(taken) == GlobalShortcut.collision)
precondition(binding.shortcut == original)
var probe: EventHotKeyRef?
precondition(reserve(original, &probe) != noErr)
precondition(binding.apply(requested) == nil)
precondition(reserve(original, &probe) == noErr)
UnregisterEventHotKey(probe!)
binding.stop()
let restored = GlobalShortcut(defaults: defaults) { invoked += 1 }
precondition(restored.shortcut == requested && restored.start() == nil)
defer { restored.stop() }
probe = nil
precondition(reserve(requested, &probe) != noErr)
let keyEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control,.option], timestamp: 0,
                                windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                                isARepeat: false, keyCode: UInt16(kVK_Space))!
precondition(LauncherShortcut.record(keyEvent) == .standard)
var event: EventRef?
var hotkey = EventHotKeyID(signature: OSType(kEventClassApplication), id: 1)
precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event) == noErr)
defer { ReleaseEvent(event) }
precondition(SetEventParameter(event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &hotkey) == noErr)
precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr && invoked == 1)
print("Shortcut default, isolated Carbon registration, collision rollback, persistence, recorder and dispatch passed.")
