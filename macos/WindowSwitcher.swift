import AppKit
import ApplicationServices

struct SwitchableWindow {
    let title: String
    let application: String
    let owner: NSRunningApplication
    let element: AXUIElement

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) || application.localizedStandardContains(query)
    }

    enum Action: CaseIterable {
        case minimize, close, fullscreen, hide

        var key: String {
            switch self {
            case .minimize: return "m"
            case .close: return "w"
            case .fullscreen: return "f"
            case .hide: return "h"
            }
        }
        static func matching(_ event: NSEvent) -> Self? {
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            return allCases.first { $0.key == event.charactersIgnoringModifiers?.lowercased() && $0.modifiers == flags }
        }
        var modifiers: NSEvent.ModifierFlags { self == .close ? [.command, .shift] : .command }
    }

    private static let fullscreenKey = "AXFullScreen"
    func label(for action: Action) -> String {
        switch action {
        case .minimize: return "Minimize Window"
        case .close: return "Close Window"
        case .fullscreen: return WindowSwitcher.attribute(element, Self.fullscreenKey) as? Bool == true ? "Exit Fullscreen" : "Enter Fullscreen"
        case .hide: return "Hide Application"
        }
    }

    func perform(_ action: Action) -> Bool {
        guard AXIsProcessTrusted(), !owner.isTerminated,
              WindowSwitcher.attribute(element, kAXRoleAttribute) as? String == kAXWindowRole else { return false }
        switch action {
        case .minimize:
            return AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
        case .close:
            guard let button = WindowSwitcher.attribute(element, kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
            return AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
        case .fullscreen:
            guard let current = WindowSwitcher.attribute(element, Self.fullscreenKey) as? Bool else { return false }
            return AXUIElementSetAttributeValue(element, Self.fullscreenKey as CFString, current ? kCFBooleanFalse : kCFBooleanTrue) == .success
        case .hide:
            let application = AXUIElementCreateApplication(owner.processIdentifier)
            return AXUIElementSetAttributeValue(application, kAXHiddenAttribute as CFString, kCFBooleanTrue) == .success
        }
    }

    func activate() -> Bool {
        guard !owner.isTerminated, AXIsProcessTrusted() else { return false }
        if WindowSwitcher.attribute(element, kAXMinimizedAttribute) as? Bool == true {
            guard AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success else { return false }
        }
        guard owner.activate(options: []) else { return false }
        _ = AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        return AXUIElementPerformAction(element, kAXRaiseAction as CFString) == .success
    }
}

enum WindowSwitcher {
    static let title = "Switch Windows"
    static let action = "Switch to Window"
    static let category = "Navigation"
    static let placeholder = "Search by window or application…"
    private static let queue = DispatchQueue(label: "launcher.switch-windows", qos: .userInitiated)
    private static let timeout: Float = 0.25

    fileprivate static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    static func load(applications: [NSRunningApplication], completion: @escaping ([SwitchableWindow]) -> Void) {
        queue.async {
            var result = [SwitchableWindow]()
            for owner in applications where owner.activationPolicy == .regular && owner != .current && !owner.isTerminated {
                guard let name = owner.localizedName else { continue }
                let root = AXUIElementCreateApplication(owner.processIdentifier)
                AXUIElementSetMessagingTimeout(root, timeout)
                for element in attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
                    guard attribute(element, kAXRoleAttribute) as? String == kAXWindowRole,
                          let title = attribute(element, kAXTitleAttribute) as? String, !title.isEmpty else { continue }
                    result.append(SwitchableWindow(title: title, application: name, owner: owner, element: element))
                }
            }
            let windows = result
            DispatchQueue.main.async { completion(windows) }
        }
    }
}
