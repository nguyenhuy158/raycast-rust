import AppKit

func resolved(_ target: String, query: String = "cà phê & #?") -> URL? {
    Quicklink(name: "Fixture", target: target, application: nil).destination(query: query)
}

let url = resolved("https://example.org/search?q={query}")!
precondition(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems == [URLQueryItem(name: "q", value: "cà phê & #?")])
precondition(resolved("https://{query}/search") == nil)
precondition(resolved("javascript:alert(1)") == nil)
precondition(resolved("https://user:password@example.org/") == nil)
precondition(resolved("/tmp/vault")?.isFileURL == true)
print("Quicklink URL checks passed")

let first = Quicklink(name: "Fixture", target: "/tmp/vault", application: nil)
let data = try PropertyListEncoder().encode([first])
var cache = QuicklinkCache()
let cold = try cache.load(data)
let warm = try cache.load(data)
precondition(cold.first?.name == first.name && warm.first?.name == first.name)
do {
    _ = try cache.load(Data("invalid".utf8))
    preconditionFailure("A corrupt archive must not be silently replaced")
} catch {}
let removed = try cache.load(nil)
let restored = try cache.load(data)
precondition(removed.isEmpty && restored.count == 1)

let templated = Quicklink(name: "Fixture tickets", target: "https://example.org/{query}", application: nil)
let library = [first, templated]
precondition(Quicklink.matching("", in: library).map(\.name) == library.map(\.name))
precondition(Quicklink.matching("  TICKETS ", in: library).map(\.target) == [templated.target])
precondition(Quicklink.matching("example.org", in: library).isEmpty)
precondition(Quicklink.matching("unknown", in: library).isEmpty)
print("Quicklink name filtering preserves destinations and order")

var saved = try cache.load(data)
let source = saved[0]
try QuicklinkChange.edit(source).apply(name: "Renamed", target: source.target, opener: "", to: &saved)
precondition(saved[0].commandIdentity == source.commandIdentity)
let changed = saved[0]
try QuicklinkChange.duplicate(changed).apply(name: "Separate copy", target: changed.target, opener: "", to: &saved)
let persisted = try cache.load(PropertyListEncoder().encode(saved))
precondition(persisted.count == 2 && persisted[0].commandIdentity != persisted[1].commandIdentity)
precondition(persisted[1].savedIndex == 1 && persisted[1].name == "Separate copy")
for stale in [first, source] {
    do {
        try QuicklinkChange.edit(stale).apply(name: "Rejected", target: stale.target, opener: "", to: &saved)
        preconditionFailure("Changed or built-in Quicklink accepted")
    } catch QuicklinkChange.Failure.stale {}
}
print("Quicklink identity, duplicate persistence and stale or built-in edit rejection passed")

let transformed = QuicklinkTemplate(#"https://example.org/{argument name="term" | trim | uppercase}?lower={argument name="term"|trim|lowercase}&json={argument name="term"|trim|json-stringify}"#)!
precondition(transformed.fields == ["term"])
let destination = transformed.destination([" É/Ab&? "])!
let components = URLComponents(url: destination, resolvingAgainstBaseURL: false)!
precondition(components.percentEncodedPath == "/%C3%89%2FAB%26%3F")
precondition(components.queryItems?.map(\.value) == ["é/ab&?", #""É/Ab&?""#])
precondition(QuicklinkTemplate("https://example.org/{argument | raw}")?.destination(["two/segments"])?.path == "/two/segments")
precondition(QuicklinkTemplate("https://example.org/{argument|percent-encode}")?.destination(["a b"])?.absoluteString == "https://example.org/a%20b")
precondition(QuicklinkTemplate("https://example.org/{argument|unknown}") == nil)
precondition(QuicklinkTemplate("https://{argument|raw}/") == nil)

let privateBoard = NSPasteboard.withUniqueName()
defer { privateBoard.releaseGlobally() }
privateBoard.setString("  Café & {argument}  ", forType: .string)
let mixed = QuicklinkTemplate("https://example.org/find?q={clipboard|trim|uppercase}&again={clipboard|trim}&page={argument}")!
precondition(mixed.fields.count == 1)
var clipboardReads = 0
let mixedURL = mixed.destination(["2"]) {
    clipboardReads += 1
    return privateBoard.string(forType: .string)
}!
precondition(clipboardReads == 1)
precondition(URLComponents(url: mixedURL, resolvingAgainstBaseURL: false)?.queryItems?.map(\.value) == ["CAFÉ & {ARGUMENT}", "Café & {argument}", "2"])
privateBoard.clearContents()
privateBoard.setData(Data([1]), forType: .tiff)
let clipboardOnly = QuicklinkTemplate("https://example.org/{clipboard|json-stringify}")!
precondition(clipboardOnly.fields.isEmpty && clipboardOnly.destination([], clipboard: { privateBoard.string(forType: .string) })?.absoluteString == "https://example.org/")
precondition(QuicklinkTemplate("https://example.org/static")!.destination([], clipboard: { fatalError("Unexpected clipboard access") }) != nil)
precondition(QuicklinkTemplate("https://{clipboard|raw}/") == nil)

let atMidnight = ISO8601DateFormatter().date(from: "2024-02-29T00:15:00Z")!
let utc = TimeZone(secondsFromGMT: 0)!
let mixedDate = QuicklinkTemplate(#"https://example.com/{date format="yyyy-MM-dd" offset=+1d}/{time format="HH:mm"}/{day locale="en-US" | lowercase}?q={argument}"#)!
precondition(mixedDate.fields.count == 1)
precondition(mixedDate.destination(["A B"], at: atMidnight, timeZone: utc)?.absoluteString == "https://example.com/2024-03-01/00%3A15/thursday?q=A%20B")
let frenchDate = QuicklinkTemplate(#"https://example.com/?day={day locale="fr-FR" offset="-1d" | uppercase}"#)!
precondition(frenchDate.fields.isEmpty && frenchDate.destination([], at: atMidnight, timeZone: utc)?.query == "day=MERCREDI")
let parts = QuicklinkTemplate(#"https://example.com/{datetime format="yyyy/MM/dd HH-mm" offset="+1M -1h" | percent-encode}"#)!
precondition(parts.destination([], at: atMidnight, timeZone: utc)?.absoluteString == "https://example.com/2024%2F03%2F28%2023-15")
for invalid in [#"{date format="yyyy" locale="fr-FR"}"#, #"{time locale="xx-Unknown"}"#, "{day offset=1}", "{date offset=+ 2d}", "{time offset=+2h offset=+3h}"] {
    precondition(QuicklinkTemplate("https://example.com/" + invalid)?.destination([], at: atMidnight, timeZone: utc) == nil)
}
precondition(QuicklinkTemplate("https://{date}.example.com/path") == nil)
let westernZone = TimeZone(secondsFromGMT: -8 * 3600)!
let localDay = QuicklinkTemplate(#"https://example.com/{date format="yyyy-MM-dd"}/{time format="HH-mm"}"#)!
precondition(localDay.destination([], at: atMidnight, timeZone: westernZone)?.path == "/2024-02-28/16-15")

let customLink = "fixture+notes://open?title={argument}"
let custom = resolved(customLink, query: "Fictional & private")!
precondition(custom.absoluteString == "fixture+notes://open?title=Fictional%20%26%20private")
precondition(resolved("things:///show?id=test")?.path == "/show")
precondition(resolved("unknown-app://route")?.scheme == "unknown-app")
for rejected in ["{argument}://host/path", "1bad://route", "https:///missing", "app://{argument}/x",
                 "app://user:pass@route", "file://localhost/tmp/example", "javascript://host/path", "data://host/path",
                 "app://", "mailto:fixture@example.invalid"] {
    precondition(resolved(rejected) == nil)
}
var customLibrary = [Quicklink]()
try QuicklinkChange.create.apply(name: "Synthetic Note", target: customLink, opener: "", to: &customLibrary)
let customArchive = try PropertyListEncoder().encode(customLibrary)
var customCache = QuicklinkCache()
let reopenedCustom = try customCache.load(customArchive)
precondition(reopenedCustom.first?.destination(query: "offline")?.absoluteString == "fixture+notes://open?title=offline")
