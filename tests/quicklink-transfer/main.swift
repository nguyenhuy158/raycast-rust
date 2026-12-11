import Foundation

let source = #"""
[
  {"name":"Search Example","link":"https://example.org/{argument name=\"org\"}/{argument name=\"org\"}?q={argument}"},
  {"name":"Downloads","link":"~/Downloads","iconName":"folder-16","openWith":"Finder"},
  {"name":"Music","link":"spotify://playlist/demo","openWith":"Music"}
]
"""#
let records = try QuicklinkTransfer.decode(Data(source.utf8))
precondition(records.count == 3 && records[1].iconName == "folder-16" && records[1].openWith == "Finder")
precondition(records[1].opener != nil && records[1].destination(query: "")!.isFileURL)
let template = QuicklinkTemplate(records[0].target)!
precondition(template.fields.count == 2)
let resolved = template.destination(["a/b", "c & d"])!
precondition(resolved.absoluteString == "https://example.org/a%2Fb/a%2Fb?q=c%20%26%20d")
precondition(QuicklinkTemplate("https://example.org/{argument}/{argument}")!.fields.count == 2)
precondition(QuicklinkTemplate("https://example.org/{argument}/{argument}/{argument}/{argument}") == nil)
let existing = Quicklink(name: "Keep", target: "/tmp/fixture", application: nil)
let conflict = Quicklink(name: "Downloads", target: "/tmp/another-fixture", application: nil)
let merged = QuicklinkTransfer.merge(records + [records[0], conflict], existing: [existing], builtIns: [])
precondition(merged.added == 3 && merged.duplicates == 1 && merged.conflicts == 1 && merged.links.first?.name == "Keep")
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }
let file = directory.appendingPathComponent("fixture.json")
try QuicklinkTransfer.export(merged.links, to: file)
let again = try QuicklinkTransfer.decode(Data(contentsOf: file))
let reimport = QuicklinkTransfer.merge(again, existing: merged.links, builtIns: [])
precondition(reimport.added == 0 && reimport.duplicates == 4 && reimport.conflicts == 0)
let legacy = Quicklink(name: "Legacy", target: "https://example.org/{query}/{query}", application: nil)
try QuicklinkTransfer.export([legacy], to: file)
let portable = try QuicklinkTransfer.decode(Data(contentsOf: file))
precondition(QuicklinkTemplate(portable[0].target)!.fields.count == 1 && !portable[0].target.contains("{query}"))
precondition(QuicklinkTransfer.merge(portable, existing: [legacy], builtIns: []).duplicates == 1)
let clipboardTemplate = #"https://example.org/search?q={clipboard | trim | uppercase}"#
let importedClipboard = try QuicklinkTransfer.decode(Data(#"[{"name":"Clipboard","link":"https://example.org/search?q={clipboard | trim | uppercase}"}]"#.utf8))
precondition(importedClipboard.first?.target == clipboardTemplate)
try QuicklinkTransfer.export(importedClipboard, to: file)
let exportedClipboard = try QuicklinkTransfer.decode(Data(contentsOf: file))
precondition(exportedClipboard.first?.target == clipboardTemplate)
for invalid in [
    #"[{"name":"Valid","link":"https://example.org"},{"name":"Invalid","link":"https://example.org/{unsupported}"}]"#,
    #"[{"name":"Invalid","link":"https://{argument}/"}]"#, #"[{"name":"Missing link"}]"#, #"[{"name":"Extra","link":"https://example.org","unknown":true}]"#,
    #"[{"name":"Unsupported file template","link":"~/Downloads/{argument}"}]"#, #"{"name":"Not an array"}"#
] {
    do { _ = try QuicklinkTransfer.decode(Data(invalid.utf8)); fatalError("Accepted invalid input") } catch {}
}
print("Raycast schema, file paths, opener, icon, argument encoding/reuse, conflicts, full validation and idempotent round trip passed")
let taggedInput = #"[{"name":"Guide","link":"https://example.org/guide","tags":[" Project A ","project a","Work",""]}]"#
let tagged = try QuicklinkTransfer.decode(Data(taggedInput.utf8))
precondition(tagged.first?.tags == ["Project A", "Work"] && records[0].tags == nil)
try QuicklinkTransfer.export(tagged, to: file)
let taggedAgain = try QuicklinkTransfer.decode(Data(contentsOf: file))
precondition(taggedAgain == tagged && QuicklinkTransfer.merge(taggedAgain, existing: tagged, builtIns: []).duplicates == 1)
do {
    _ = try QuicklinkTransfer.decode(Data(#"[{"name":"Guide","link":"https://example.org/guide","tags":4}]"#.utf8))
    fatalError("Accepted invalid tag data")
} catch {}
let data = try PropertyListEncoder().encode(tagged)
var cache = QuicklinkCache()
var saved = try cache.load(data)
precondition(cache.tags == ["Project A", "Work"])
let sourceLink = saved[0]
try QuicklinkChange.duplicate(sourceLink).apply(name: "Copy", target: sourceLink.target, opener: "", to: &saved)
precondition(saved[1].tags == sourceLink.tags)
try QuicklinkChange.edit(sourceLink).apply(name: "Edited Guide", target: sourceLink.target, opener: "", tags: ["Home"], to: &saved)
precondition(Quicklink.matching("guide", in: saved, tag: "HOME").map(\.name) == ["Edited Guide"])
precondition(Quicklink.matching("guide", in: saved, tag: "Work").isEmpty)
try QuicklinkChange.edit(saved[0]).apply(name: "Edited Guide", target: sourceLink.target, opener: "", tags: [], to: &saved)
precondition(saved[0].tags == nil)

var reordered = tagged[0]
reordered.tags = ["work", "PROJECT A"]
precondition(QuicklinkTransfer.merge([reordered], existing: tagged, builtIns: []).duplicates == 1)

let customSchemeData = Data(#"[{"name":"Local receiver","link":"fixture-app://document/example"}]"#.utf8)
let customSchemeLinks = try QuicklinkTransfer.decode(customSchemeData)
try QuicklinkTransfer.export(customSchemeLinks, to: file)
let reimportedSchemes = try QuicklinkTransfer.decode(Data(contentsOf: file))
precondition(reimportedSchemes == customSchemeLinks)
