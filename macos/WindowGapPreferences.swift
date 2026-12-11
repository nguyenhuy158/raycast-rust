import AppKit

struct WindowGapPreferences {
    static let title = "Window Management Gaps"
    private static let windowKey = "windowManagementWindowGap"
    private static let screenKey = "windowManagementScreenGap"
    private static let fieldWidth: CGFloat = 78
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var windowGap: UInt32 { UInt32(clamping: defaults.integer(forKey: Self.windowKey)) }
    var screenGap: UInt32 { UInt32(clamping: defaults.integer(forKey: Self.screenKey)) }

    func show(in parent: NSWindow) {
        let alert = NSAlert()
        alert.messageText = Self.title
        alert.informativeText = "Set spacing in points for tiled windows."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        func field(_ value: UInt32, label: String) -> NSTextField {
            let text = NSTextField(string: String(value))
            let formatter = NumberFormatter()
            formatter.numberStyle = .decimal
            formatter.allowsFloats = false
            formatter.minimum = 0
            formatter.maximum = NSNumber(value: UInt32.max)
            formatter.usesGroupingSeparator = false
            text.formatter = formatter
            text.setAccessibilityLabel(label)
            text.widthAnchor.constraint(equalToConstant: Self.fieldWidth).isActive = true
            return text
        }
        let windowLabel = "Window Gap"
        let screenLabel = "Screen Gap"
        let window = field(windowGap, label: windowLabel)
        let screen = field(screenGap, label: screenLabel)
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: windowLabel), window],
            [NSTextField(labelWithString: screenLabel), screen]
        ])
        grid.frame.size = grid.fittingSize
        alert.accessoryView = grid
        alert.beginSheetModal(for: parent) { response in
            guard response == .alertFirstButtonReturn,
                  let windowValue = UInt32(window.stringValue),
                  let screenValue = UInt32(screen.stringValue) else { return }
            defaults.set(Int(windowValue), forKey: Self.windowKey)
            defaults.set(Int(screenValue), forKey: Self.screenKey)
        }
    }
}
