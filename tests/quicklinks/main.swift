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
