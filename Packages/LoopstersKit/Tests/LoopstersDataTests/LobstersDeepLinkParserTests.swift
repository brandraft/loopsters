import Foundation
import LoopstersDomain
import Testing

@Test func deepLinkRoutesAndAppURLRoundTrips() throws {
    let fixtures: [(String, DeepLink, String)] = [
        ("https://lobste.rs/s/abc123", .story(shortID: "abc123"), "loopsters://s/abc123"),
        ("http://www.lobste.rs/s/abc123/some_title#reply", .story(shortID: "abc123"), "loopsters://s/abc123"),
        ("https://lobste.rs/t/c%2B%2B", .tag("c++"), "loopsters://t/c%2B%2B"),
        ("https://www.lobste.rs/~ada", .user(username: "ada"), "loopsters://u/ada")
    ]
    for (web, link, app) in fixtures {
        #expect(LobstersDeepLinkParser.parse(try #require(URL(string: web))) == link)
        #expect(LobstersDeepLinkParser.parse(try #require(URL(string: web.components(separatedBy: "#")[0] + "/"))) == link)
        #expect(LobstersDeepLinkParser.parse(try #require(URL(string: app + "/"))) == link)
        let url = try #require(LobstersDeepLinkParser.appURL(for: link))
        #expect(url.absoluteString == app)
        #expect(LobstersDeepLinkParser.parse(url) == link)
    }
}

@Test func malformedDeepLinks() throws {
    for input in ["https://elsewhere.example/s/abc", "ftp://lobste.rs/t/swift", "https://lobste.rs/u/ada",
                  "https://lobste.rs/s//slug", "https://lobste.rs/s/abc/a/b", "loopsters://s/abc/slug",
                  "loopsters://s/", "loopsters://t/%20", "loopsters://u/%2E%2E", "loopsters://t/c%2Ffoo",
                  "https://lobste.rs/~.", "https://lobste.rs/~", "https://lobste.rs/t/a%20b"] {
        #expect(LobstersDeepLinkParser.parse(try #require(URL(string: input))) == nil)
    }
    #expect(LobstersDeepLinkParser.appURL(for: .story(shortID: "..")) == nil)
}
