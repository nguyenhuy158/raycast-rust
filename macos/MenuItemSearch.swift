import AppKit

struct ApplicationMenuItem {
    let title: String
    let path: String
    let enabled: Bool
    fileprivate let element: AXUIElement

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) || path.localizedStandardContains(query)
    }

    func perform() -> Bool {
        enabled && MenuItemSearch.enabled(element) && AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }
}

enum MenuItemSearch {
    static let title = "Search Menu Items"
    static let category = "Navigation"
    static let runTitle = "Run Menu Item"
    static let settingsTitle = "Open Accessibility Settings"
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    private static let separator = " › "
    private static let messagingTimeout: Float = 0.25
    private static let queue = DispatchQueue(label: "launcher.menu-items", qos: .userInitiated)

    private static func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
        return value
    }

    fileprivate static func enabled(_ node: AXUIElement) -> Bool {
        attribute(node, kAXEnabledAttribute) as? Bool == true
    }

    static func load(pid: pid_t, completion: @escaping ([ApplicationMenuItem], String?) -> Void) {
        queue.async {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, messagingTimeout)
            var items: [ApplicationMenuItem] = []
            var visited = Set<AXUIElement>()
            func visit(_ node: AXUIElement, path: [String]) {
                guard visited.insert(node).inserted else { return }
                let title = attribute(node, kAXTitleAttribute) as? String ?? ""
                let role = attribute(node, kAXRoleAttribute) as? String
                let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
                if children.isEmpty, role == kAXMenuItemRole, !title.isEmpty {
                    items.append(ApplicationMenuItem(title: title, path: path.joined(separator: separator), enabled: enabled(node), element: node))
                } else {
                    let prefix = title.isEmpty || role == kAXMenuRole ? path : path + [title]
                    for child in children { visit(child, path: prefix) }
                }
            }
            if let bar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() {
                visit(bar as! AXUIElement, path: [])
            }
            let result = items
            DispatchQueue.main.async { completion(result, result.isEmpty ? "This application has no accessible menu items." : nil) }
        }
    }
}
