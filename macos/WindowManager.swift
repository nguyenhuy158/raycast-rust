import AppKit
import ApplicationServices

enum WindowCommand: String, CaseIterable {
    case left = "Left Half", right = "Right Half", top = "Top Half", bottom = "Bottom Half"
    case topLeft = "Top Left Quarter", topRight = "Top Right Quarter"
    case bottomLeft = "Bottom Left Quarter", bottomRight = "Bottom Right Quarter"
    case firstThird = "First Third"
    case centerThird = "Center Third"
    case lastThird = "Last Third"
    case firstTwoThirds = "First Two Thirds"
    case lastTwoThirds = "Last Two Thirds"
    case topLeftSixth = "Top Left Sixth"
    case topCenterSixth = "Top Center Sixth"
    case topRightSixth = "Top Right Sixth"
    case bottomLeftSixth = "Bottom Left Sixth"
    case bottomCenterSixth = "Bottom Center Sixth"
    case bottomRightSixth = "Bottom Right Sixth"
    case maximize = "Maximize", center = "Center", restore = "Restore"

    case nextDisplay = "Move to Next Display", previousDisplay = "Move to Previous Display"

    static let category = "Window Management"
    var placement: WindowPlacement? {
        switch self {
        case .left: return .leftHalf
        case .right: return .rightHalf
        case .top: return .topHalf
        case .bottom: return .bottomHalf
        case .topLeft: return .topLeftQuarter
        case .topRight: return .topRightQuarter
        case .bottomLeft: return .bottomLeftQuarter
        case .bottomRight: return .bottomRightQuarter
        case .firstThird: return .firstThird
        case .centerThird: return .centerThird
        case .lastThird: return .lastThird
        case .firstTwoThirds: return .firstTwoThirds
        case .lastTwoThirds: return .lastTwoThirds
        case .topLeftSixth: return .topLeftSixth
        case .topCenterSixth: return .topCenterSixth
        case .topRightSixth: return .topRightSixth
        case .bottomLeftSixth: return .bottomLeftSixth
        case .bottomCenterSixth: return .bottomCenterSixth
        case .bottomRightSixth: return .bottomRightSixth
        case .maximize: return .maximize
        case .center: return .center
        case .nextDisplay: return .nextDisplay
        case .previousDisplay: return .previousDisplay
        case .restore: return nil
        }
    }
}

extension WindowRect {
    init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }

    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

final class WindowManager {
    private static let frameTolerance: CGFloat = 1
    private static let historyLimit = 32
    private var history: [(window: AXUIElement, frame: CGRect)] = []
    private let position = kAXPositionAttribute as CFString
    private let size = kAXSizeAttribute as CFString

    static func display(_ frame: CGRect, visible: CGRect, primaryTop: CGFloat) -> WindowDisplay {
        func flipped(_ rect: CGRect) -> WindowRect {
            WindowRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
        }
        return WindowDisplay(frame: flipped(frame), work: flipped(visible))
    }

    func apply(_ command: WindowCommand, to target: NSRunningApplication?) -> String? {
        guard AXIsProcessTrusted() else { return "Allow Raycast Rust in System Settings → Privacy & Security → Accessibility." }
        guard let target, !target.isTerminated, target != .current else { return "Focus an app window before opening the launcher." }
        let app = AXUIElementCreateApplication(target.processIdentifier)
        guard let value = attribute(kAXFocusedWindowAttribute as CFString, of: app), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return "The app has no focused window."
        }
        let window = value as! AXUIElement
        guard let original = frame(of: window) else { return "Could not read the focused window’s frame." }
        let desired: CGRect
        if let placement = command.placement {
            let top = CGDisplayBounds(CGMainDisplayID()).height
            let displays = NSScreen.screens.map { Self.display($0.frame, visible: $0.visibleFrame, primaryTop: top) }
            if (command == .nextDisplay || command == .previousDisplay) && displays.count < 2 { return "Connect another display to move this window." }
            let gaps = WindowGapPreferences()
            guard let result = windowFrame(window: WindowRect(original), displays: displays, placement: placement, windowGap: gaps.windowGap, screenGap: gaps.screenGap) else { return "No usable display found." }
            desired = result.rect
        } else {
            guard let previous = history.last(where: { CFEqual($0.window, window) }) else { return "No previous frame for this window." }
            desired = previous.frame
        }
        if equivalent(desired, original) {
            if command == .restore { history.removeAll { CFEqual(window, $0.window) } }
            return nil
        }
        guard let focused = attribute(kAXFocusedWindowAttribute as CFString, of: app), CFEqual(window, focused) else { return "The focused window changed." }
        guard setFrame(desired, of: window, from: original) else {
            if let partial = frame(of: window), partial != original, !setFrame(original, of: window, from: partial) {
                if command != .restore { remember(original, for: window) }
                return "The app only applied part of the change. Use Restore to try again."
            }
            return "This window does not support the requested move or resize."
        }
        if command == .restore {
            if let actual = frame(of: window), equivalent(actual, desired) { history.removeAll { CFEqual(window, $0.window) } }
            else { return "The app constrained the restored window size or position." }
        } else {
            remember(original, for: window)
            if let actual = frame(of: window), !equivalent(actual, desired) { return "The app constrained the window size or position. Restore is available." }
        }
        return nil
    }

    private func equivalent(_ a: CGRect, _ b: CGRect) -> Bool {
        [a.minX - b.minX, a.minY - b.minY, a.width - b.width, a.height - b.height].allSatisfy { abs($0) <= Self.frameTolerance }
    }

    private func remember(_ frame: CGRect, for window: AXUIElement) {
        history.removeAll { CFEqual(window, $0.window) }
        history.append((window, frame))
        if history.count > Self.historyLimit { history.removeFirst() }
    }

    private func attribute(_ key: CFString, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, key, &value) == .success ? value : nil
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        guard let p = attribute(position, of: window), let s = attribute(size, of: window),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    private func setFrame(_ desired: CGRect, of window: AXUIElement, from current: CGRect) -> Bool {
        let changed = [(size, desired.size != current.size), (position, desired.origin != current.origin)]
        for (key, needed) in changed where needed {
            var settable = DarwinBoolean(false)
            guard AXUIElementIsAttributeSettable(window, key, &settable) == .success, settable.boolValue else { return false }
        }
        func resize() -> Bool {
            var extent = desired.size
            guard let value = AXValueCreate(.cgSize, &extent) else { return false }
            return AXUIElementSetAttributeValue(window, size, value) == .success
        }
        if desired.size != current.size, !resize() { return false }
        if desired.origin != current.origin {
            var origin = desired.origin
            guard let value = AXValueCreate(.cgPoint, &origin), AXUIElementSetAttributeValue(window, position, value) == .success else { return false }
            if desired.size != current.size, frame(of: window)?.size != desired.size { return resize() }
        }
        return true
    }
}
