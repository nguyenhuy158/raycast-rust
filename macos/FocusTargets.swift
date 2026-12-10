import AppKit
import ApplicationServices

struct FocusTargets: Codable {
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

    func blocked(application: String, website: () -> String?) -> String? {
        let id = application.lowercased()
        if applications.contains(id) { return application }
        guard !websites.isEmpty, Self.supportedBrowsers.contains(id), let host = website()?.lowercased() else { return nil }
        return websites.first { host == $0 || host.hasSuffix("." + $0) }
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
