import AppKit
import CoreServices

let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let search = FileSearch(scopes: [], defaults: defaults)
precondition(!search.contentSearchEnabled)
let name = [NSMetadataItemFSNameKey: "Release Brief.txt", kMDItemTextContent as String: "project"]
let body = [NSMetadataItemFSNameKey: "Notes.txt", kMDItemTextContent as String: "The release brief is attached"]
let other = [NSMetadataItemFSNameKey: "Data.bin"]
let term = "release brief"
let names = FileSearch.predicate(for: term, includeContent: search.contentSearchEnabled)
precondition(names.evaluate(with: name) && !names.evaluate(with: body))
search.contentSearchEnabled = true
let enabled = FileSearch(scopes: [], defaults: defaults)
let contents = FileSearch.predicate(for: term, includeContent: enabled.contentSearchEnabled)
precondition(contents.evaluate(with: name) && contents.evaluate(with: body) && !contents.evaluate(with: other))
let literal = FileSearch.predicate(for: "x' OR TRUEPREDICATE", includeContent: true)
precondition(!literal.evaluate(with: body))
search.contentSearchEnabled = false
precondition(!enabled.contentSearchEnabled)
print("File Content Search preferences, literal query and Spotlight attribute matches passed.")

_ = NSApplication.shared
let controls = FileContentSearchSettings()
controls.checkCoverage([])
let toggle = controls.arrangedSubviews.compactMap { $0 as? NSButton }.first!
let coverage = controls.arrangedSubviews.compactMap { $0 as? NSTextField }.first!
let deadline = Date().addingTimeInterval(3)
while coverage.stringValue.contains("Checking") && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.02))
}
precondition(!toggle.isEnabled && coverage.stringValue.contains("no indexed items"))
