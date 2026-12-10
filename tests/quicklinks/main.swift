import Foundation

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
