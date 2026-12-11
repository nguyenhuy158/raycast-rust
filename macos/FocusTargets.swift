import AppKit
import ApplicationServices

struct FocusTargets: Codable {
    enum Rule: Hashable {
        case application(String), website(String)
        var label: String {
            switch self {
            case .application(let id), .website(let id): return id
            }
        }

        var key: String {
            switch self {
            case .application(let id): return "app:" + id.lowercased()
            case .website(let domain): return "site:" + domain.lowercased()
            }
        }
    }

    static let responseTimeout: Float = 0.2
    static let separator = ","
    static let supportedBrowsers: Set<String> = ["com.apple.safari", "com.google.chrome"]
    let applications: [String]
    let websites: [String]

    static func items(_ text: String) -> [String] {
        text.components(separatedBy: separator).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
    }

    static func validHost(_ text: String) -> Bool {
        let labels = text.components(separatedBy: ".")
        return labels.count > 1 && labels.allSatisfy { label in
            !label.isEmpty && label.first != "-" && label.last != "-" &&
            label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    func blockedRule(application: String, snoozed: (Rule) -> Bool = { _ in false }, website: () -> String?) -> Rule? {
        let id = application.lowercased()
        let app = Rule.application(id)
        if applications.contains(id), !snoozed(app) { return app }
        guard !websites.isEmpty, Self.supportedBrowsers.contains(id), let host = website()?.lowercased() else { return nil }
        return websites.first { (host == $0 || host.hasSuffix("." + $0)) && !snoozed(.website($0)) }.map(Rule.website)
    }

    static func visibleHost(process: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let application = AXUIElementCreateApplication(process)
        AXUIElementSetMessagingTimeout(application, responseTimeout)
        var window: CFTypeRef?
        var document: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(window as! AXUIElement, kAXDocumentAttribute as CFString, &document) == .success,
              let uri = document as? String, let url = URL(string: uri),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
        return url.host
    }
}
