import AppKit
import Carbon

struct LauncherShortcut: Codable, Equatable {
    let key: UInt32
    let modifiers: UInt32
    let label: String

    static let standard = Self(key: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), label: "Space")
    private static let modifierKeys: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]
    private static let specialKeys = [
        kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_Home: "Home", kVK_End: "End"
    ]
    private static let functions = [kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
                                    kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20]
    private static let allowedMask = UInt32(controlKey | optionKey | shiftKey | cmdKey)
    var valid: Bool {
        !label.isEmpty && key <= UInt32(kVK_UpArrow) && modifiers & ~Self.allowedMask == 0 &&
            (modifiers & UInt32(controlKey | optionKey | cmdKey) != 0 || Self.functions.contains(Int(key)))
    }
    var title: String {
        Self.modifierKeys.filter { modifiers & UInt32($0.1) != 0 }.map { $0.2 }.joined() + label
    }

    static func record(_ event: NSEvent) -> Self? {
        guard event.type == .keyDown else { return nil }
        let code = Int(event.keyCode)
        let modifiers = modifierKeys.reduce(UInt32.zero) { flags, item in
            event.modifierFlags.contains(item.0) ? flags | UInt32(item.1) : flags
        }
        let label = specialKeys[code] ?? functions.firstIndex(of: code).map { "F" + String($0 + 1) }
            ?? event.characters(byApplyingModifiers: [])?.uppercased()
        guard let label, !label.isEmpty, label.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let shortcut = Self(key: UInt32(event.keyCode), modifiers: modifiers, label: label)
        return shortcut.valid ? shortcut : nil
    }

    var reservedBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let rows = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return rows.contains { row in
            row[kHISymbolicHotKeyEnabled as String] as? Bool == true &&
            row[kHISymbolicHotKeyCode as String] as? UInt32 == key &&
            row[kHISymbolicHotKeyModifiers as String] as? UInt32 == modifiers
        }
    }
}

final class GlobalShortcut {
    static let preference = "launcherShortcut"
    static let collision = "This shortcut is already in use. Choose another."
    static let unavailable = "Shortcut unavailable. Reopen the app from Finder and choose another in Settings."
    private static let commandSignature: OSType = 0x434D444B
    private static var nextCommandID: UInt32 = 0
    private let signature: OSType
    private let defaults: UserDefaults?
    private let pressed: () -> Void
    private var handler: EventHandlerRef?
    private var registered: EventHotKeyRef?
    private var identifier: UInt32 = 0
    private(set) var shortcut: LauncherShortcut

    init(defaults: UserDefaults = .standard, pressed: @escaping () -> Void) {
        self.defaults = defaults
        self.signature = OSType(kEventClassApplication)
        self.pressed = pressed
        let saved = defaults.data(forKey: Self.preference).flatMap { try? JSONDecoder().decode(LauncherShortcut.self, from: $0) }
        if let saved, saved.valid { shortcut = saved } else { shortcut = .standard }
    }

    init(command: LauncherShortcut, pressed: @escaping () -> Void) {
        defaults = nil
        signature = Self.commandSignature
        shortcut = command
        self.pressed = pressed
    }

    func start() -> String? {
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let context, let event else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                var id = EventHotKeyID()
                let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                             nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard read == noErr, id.signature == owner.signature, id.id == owner.identifier else {
                    return OSStatus(eventNotHandledErr)
                }
                owner.pressed()
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return Self.unavailable }
        }
        return apply(shortcut)
    }

    func apply(_ candidate: LauncherShortcut) -> String? {
        guard handler != nil, candidate.valid, let saved = try? JSONEncoder().encode(candidate) else { return Self.unavailable }
        if registered != nil && candidate.key == shortcut.key && candidate.modifiers == shortcut.modifiers { return nil }
        guard !candidate.reservedBySystem else { return Self.collision }
        var next: EventHotKeyRef?
        if signature == Self.commandSignature { Self.nextCommandID &+= 1 }
        let id = EventHotKeyID(signature: signature, id: signature == Self.commandSignature ? Self.nextCommandID : identifier &+ 1)
        let status = RegisterEventHotKey(candidate.key, candidate.modifiers, id, GetApplicationEventTarget(),
                                         UInt32(kEventHotKeyExclusive), &next)
        guard status == noErr, let next else { return status == OSStatus(eventHotKeyExistsErr) ? Self.collision : Self.unavailable }
        if let registered, UnregisterEventHotKey(registered) != noErr {
            UnregisterEventHotKey(next)
            return Self.unavailable
        }
        registered = next
        identifier = id.id
        shortcut = candidate
        defaults?.set(saved, forKey: Self.preference)
        return nil
    }

    func stop() {
        if let registered { UnregisterEventHotKey(registered); self.registered = nil }
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }
}
