import AppKit
import CoreServices

final class FileContentSearchSettings: NSStackView {
    static let title = "Content Search"
    private static let guidance = "One or more folders returned no indexed items. Check Spotlight Privacy or wait for indexing, then reopen settings."
    private static let indexedItemPredicate = "kMDItemContentTypeTree == 'public.item'"
    private static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Spotlight")!
    private let toggle = NSButton(checkboxWithTitle: FileContentSearchSettings.title, target: nil, action: nil)
    private let status = NSTextField(wrappingLabelWithString: "")
    private let settings = NSButton(title: "Open Spotlight Settings", target: nil, action: nil)
    private var request = UUID()
    private var covered = false

    var enabled: Bool {
        get { toggle.state == .on }
        set { toggle.state = newValue ? .on : .off }
    }

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        toggle.target = self
        toggle.action = #selector(change)
        settings.target = self
        settings.action = #selector(openSettings)
        status.textColor = .secondaryLabelColor
        status.preferredMaxLayoutWidth = FileSearchScopeSettings.width
        [toggle, status, settings].forEach(addArrangedSubview)
    }

    required init?(coder: NSCoder) { nil }

    func checkCoverage(_ urls: [URL]) {
        let token = UUID()
        request = token
        toggle.isEnabled = false
        status.stringValue = "Checking Spotlight coverage…"
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let covered = !urls.isEmpty && urls.allSatisfy { url in
                guard let query = MDQueryCreate(nil, Self.indexedItemPredicate as CFString, nil, nil) else { return false }
                MDQuerySetSearchScope(query, [url.path] as CFArray, 0)
                MDQuerySetMaxCount(query, 1)
                return MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) && MDQueryGetResultCount(query) > 0
            }
            DispatchQueue.main.async {
                guard let self, self.request == token else { return }
                self.toggle.isEnabled = covered || self.enabled
                self.covered = covered
                self.status.stringValue = covered ? "Also match text indexed inside files." : Self.guidance
            }
        }
    }

    @objc private func change() { toggle.isEnabled = covered || enabled }

    @objc private func openSettings() {
        NSWorkspace.shared.open(Self.settingsURL)
    }
}
