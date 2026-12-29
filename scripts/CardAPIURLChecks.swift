import Foundation

@main
struct CardAPIURLChecks {
    static func main() {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else { fatalError("FAIL: \(label)") }
            count += 1
        }
        let base = CardOnCueAPIURL.validatedBase("https://cardoncue.nathanfennel.com/api/")!
        let name = "AT&T + Café #1"
        let website = "https://example.com/a?offer=1&next=C++#terms"
        let query = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "locationName", value: "A&B"),
            URLQueryItem(name: "website", value: website),
        ]
        let url = CardOnCueAPIURL.make(base: base, path: ["v1", "brands", "resolve"], query: query)!
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        check(parts.path == "/api/v1/brands/resolve", "base path retained")
        check(parts.fragment == nil, "value cannot create fragment")
        check(parts.queryItems == query, "query round-trips exactly")
        check(url.absoluteString.contains("AT%26T%20%2B%20Caf%C3%A9%20%231"), "merchant punctuation/Unicode encoded")
        check(url.absoluteString.contains("C%2B%2B%23terms"), "nested website query/fragment encoded")
        check(!url.absoluteString.contains("+"), "form-style parser cannot convert plus to space")
        for raw in ["relative/api", "http://example.com/api", "https://user:pass@example.com/api",
                    "https://example.com/api?other=1", "https://example.com/api#extra",
                    "https://example.com/a/../api", "https:///api"] {
            check(CardOnCueAPIURL.validatedBase(raw) == nil, "reject unsafe base \(raw)")
        }
        check(CardOnCueAPIURL.validatedBase("http://localhost:3000/api") == nil, "release rejects HTTP")
        check(CardOnCueAPIURL.validatedBase("http://localhost:3000/api", allowLocalHTTP: true) != nil, "debug local HTTP")
        check(CardOnCueAPIURL.validatedBase("http://example.com/api", allowLocalHTTP: true) == nil, "debug rejects remote HTTP")
        for unsafe in ["", ".", "..", "abc/def", "abc\\def"] {
            check(CardOnCueAPIURL.make(base: base, path: ["v1", "cards", unsafe, "locations"]) == nil, "reject unsafe route segment")
        }
        let routed = CardOnCueAPIURL.make(base: base, path: ["v1", "networks", "local?branch#A", "locations"], query: [
            URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "near", value: "52.01,4.35")
        ])!
        check(routed.absoluteString == "https://cardoncue.nathanfennel.com/api/v1/networks/local%3Fbranch%23A/locations?limit=50&near=52.01%2C4.35", "dynamic route and coordinates")
        let plain = CardOnCueAPIURL.make(base: base, path: ["auth", "apple"])!
        check(plain.absoluteString == "https://cardoncue.nathanfennel.com/api/auth/apple", "plain auth endpoint unchanged")
        print("PASS \(count) CardOnCue API URL checks")
    }
}
