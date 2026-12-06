import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LoopstersData
import LoopstersDomain
import Testing

private enum Fixtures {
    static let list = #"""
    [{"short_id":"abc123","title":"Reading structured logs","url":"https://example.org/logs",
      "comments_url":"https://lobste.rs/s/abc123","score":17,"comment_count":2,
      "created_at":"2026-12-02T14:49:41.304-06:00","submitter_user":"ada","tags":["programming"]}]
    """#
    static let story = #"""
    {"short_id":"abc123","title":"Reading structured logs","url":"",
     "comments_url":"https://lobste.rs/s/abc123","score":17,"comment_count":2,
     "created_at":"2026-12-02T14:49:41-06:00","submitter_user":{"username":"ada"},
     "tags":["programming"],"description":"<p>Discussion</p>","comments":[
      {"short_id":"first","parent_comment":null,"commenting_user":{"username":"sam"},
       "created_at":"2026-12-02T21:12:10Z","score":4,"depth":0,"comment":"<p>Example?</p>",
       "is_deleted":false,"is_moderated":false},
      {"short_id":"reply","parent_comment":"first","commenting_user":"ada",
       "created_at":"2026-12-02T21:13:11.001Z","score":1,"depth":1,"comment":"<p>Yes.</p>",
       "is_deleted":false,"is_moderated":true}]}
    """#
    static let search = #"""
    <ol class="stories">
      <li id="story_abc123" data-shortid="abc123" class="story">
        <div class="voters"><a class="upvoter" href="/login">17</a></div>
        <h2 class="link h-cite"><a class="u-url" href="https://www.example.org/logs?a=1&amp;b=2">
          Logs &amp; traces &#x2014; <em>revisited</em></a></h2>
        <ul class="tags"><li><a class="tag tag_debug" href="/t/debug">debug</a></li>
          <li><a class="tag tag_swift" href="/t/swift">swift</a></li></ul>
        <a class="domain" href="/domains/example.org">example.org</a>
        <div class="byline"><a class="u-author h-card" href="/~ada">ada</a>
        <time datetime="2026-12-02T20:49:41Z"></time>
        <span class="comments_label"><span aria-hidden="true"> | </span>
          <a href="/s/abc123/logs">12 comments</a></span></div>
      </li>
      <li id="story_def456" data-shortid="def456">
        <h2><a class="u-url" href="/s/def456/ask">Ask Lobsters</a></h2>
        <time datetime="2026-12-03 10:04:45" data-at-unix="1796313885"></time>
        <span class="comments_label"><a href="/s/def456/ask">discuss</a></span>
      </li>
      <li id="story_ghi789" data-shortid="ghi789" class="story">
        <a class="upvoter" href="/login">9</a>
        <h2><a class="u-url" href="https://github.com/samhenrigold/tool">Tool</a></h2>
        <a class="domain" href="/origins/github.com%2Fsamhenrigold">github.com/samhenrigold</a>
        <a class="u-author" href="/~sam">sam</a>
        <time datetime="2026-12-03T10:00:00Z">1d</time>
      </li>
    </ol>
    """#
    static let user = #"""
    {"username":"ada","created_at":"2024-01-01T12:00:00Z","about":"Systems programmer",
     "avatar_url":"https://lobste.rs/avatars/ada.png","invited_by_user":{"username":"sam"},
     "github_username":"ada-dev","mastodon_username":"ada@example.org"}
    """#
}

// Each session uses its own base path, so parallel tests need no mutable request handler.
private final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let path = url.pathComponents.dropFirst()
        let expected = path.first?.replacingOccurrences(of: "|", with: "/")
        let actual = path.dropFirst().joined(separator: "/")
        if actual == "~unexpected.json" { Issue.record("Cooldown allowed a second network request") }
        var status = 200
        var body = ""
        var headers: [String: String] = [:]
        let accept = actual == "search" ? "text/html" : "application/json"
        if actual != expected || request.value(forHTTPHeaderField: "Accept") != accept || request.timeoutInterval != 15
            || request.value(forHTTPHeaderField: "User-Agent") != "LoopstersTests" {
            status = 400
        } else {
            switch actual {
            case "search":
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                if let query = items.first(where: { $0.name == "q" })?.value,
                   query.hasPrefix("route ") {
                    let route = ["what", "order", "page"].compactMap { name in
                        items.first(where: { $0.name == name })?.value
                    }.joined(separator: " ")
                    if query != "route " + route { status = 400 }
                    body = route.hasPrefix("comments ") ? commentSearchFixture : Fixtures.search
                    break
                }
                if !items.contains(URLQueryItem(name: "q", value: "C++ & Swift")) ||
                    !items.contains(URLQueryItem(name: "what", value: "stories")) ||
                    !items.contains(URLQueryItem(name: "order", value: "relevance")) ||
                    !url.absoluteString.contains("C%2B%2B") { status = 400 }
                switch items.first(where: { $0.name == "page" })?.value {
                case "1": body = Fixtures.search
                case "2": body = "<ol class='stories'></ol>"
                default: status = 400
                }
            case "s/abc123.json": body = Fixtures.story
            case "~ada.json": body = Fixtures.user
            case "t/c++.json":
                if url.absoluteString.hasSuffix("/t/c%2B%2B.json") { body = Fixtures.list } else { status = 400 }
            case "~date.json":
                status = 429
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = TimeZone(secondsFromGMT: 0)
                formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
                headers["Retry-After"] = formatter.string(from: Date.now.addingTimeInterval(120))
            case "~fallback.json": status = 429
            case "~limit.json":
                status = 429
                headers["Retry-After"] = "45"
            case "~missing.json": status = 404
            case "~invalid.json": body = "{}"
            default: body = Fixtures.list
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func client(expecting path: String) -> LobstersAPIClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [FixtureProtocol.self]
    let base = URL(string: "https://fixture.invalid")!
        .appendingPathComponent(path.replacingOccurrences(of: "/", with: "|"))
    return LobstersAPIClient(session: URLSession(configuration: configuration), baseURL: base, userAgent: "LoopstersTests")
}

@Test func feedRoutesAndListPayload() async throws {
    let routes: [(FeedKind, Int, String)] = [
        (.hottest, 1, "hottest.json"), (.hottest, 2, "page/2.json"),
        (.active, 1, "active.json"), (.active, 2, "active/page/2.json"),
        (.newest, 1, "newest.json"), (.newest, 2, "newest/page/2.json")
    ]
    for (kind, page, path) in routes {
        let stories = try await client(expecting: path).fetchFeed(kind, page: page)
        let story = try #require(stories.first)
        #expect(story.shortID == "abc123")
        #expect(story.title == "Reading structured logs")
        #expect(story.url?.host() == "example.org")
        #expect(story.commentsURL.absoluteString == "https://lobste.rs/s/abc123")
        #expect(story.score == 17 && story.commentCount == 2)
        #expect(story.submitter == "ada" && story.tags == ["programming"])
        let second = try Date.ISO8601FormatStyle().parse("2026-12-02T20:49:41Z")
        #expect(abs(story.createdAt.timeIntervalSince(second) - 0.304) < 0.0001)
        #expect(story.comments.isEmpty)
    }
    let saved = try await client(expecting: "unused").fetchFeed(.saved, page: 1)
    #expect(saved.isEmpty)
}

@Test func tagFeedRoutes() async throws {
    for (page, path) in [(1, "t/swift.json"), (3, "t/swift/page/3.json")] {
        let stories = try await client(expecting: path).fetchTagFeed(tag: "swift", page: page)
        #expect(stories.map(\.shortID) == ["abc123"])
    }
}

@Test func storyAndThreadedComments() async throws {
    let story = try await client(expecting: "s/abc123.json").fetchStory(shortID: "abc123")
    #expect(story.url == nil && story.submitter == "ada")
    #expect(story.descriptionHTML == "<p>Discussion</p>")
    #expect(story.comments.map(\.author) == ["sam", "ada"])
    #expect(story.comments.map(\.depth) == [0, 1])
    let reply = try #require(story.comments.last)
    #expect(reply.parentID == story.comments.first?.shortID)
    #expect(reply.html == "<p>Yes.</p>" && reply.score == 1)
    #expect(reply.isModerated && !reply.isDeleted)
}

@Test func profileFields() async throws {
    let user = try await client(expecting: "~ada.json").fetchUser(username: "ada")
    #expect(user.username == "ada" && user.about == "Systems programmer")
    #expect(user.invitedBy == "sam" && user.avatarURL?.lastPathComponent == "ada.png")
    #expect(user.githubUsername == "ada-dev" && user.mastodonUsername == "ada@example.org")
}

@Test func responseErrors() async {
    for (name, error) in [("limit", LobstersError.rateLimited(retryAfterSeconds: 45)),
                          ("missing", .httpStatus(404)), ("invalid", .decodingFailed)] {
        await #expect(throws: error) {
            try await client(expecting: "~\(name).json").fetchUser(username: name)
        }
    }
}

@Test func rejectsInvalidIdentifiers() async {
    let api = client(expecting: "unused")
    for value in ["", " \t\n", ".", "..", "a/b"] {
        await #expect(throws: LobstersError.invalidURL) { try await api.fetchTagFeed(tag: value, page: 1) }
        await #expect(throws: LobstersError.invalidURL) { try await api.fetchStory(shortID: value) }
        await #expect(throws: LobstersError.invalidURL) { try await api.fetchUser(username: value) }
    }
}

@Test func encodesPlusInTagPath() async throws {
    let stories = try await client(expecting: "t/c++.json").fetchTagFeed(tag: "c++", page: 1)
    #expect(stories.map(\.shortID) == ["abc123"])
}

@Test(arguments: [("limit", 45.0), ("date", 120.0), ("fallback", 60.0)])
func rateLimitStopsSubsequentRequests(name: String, expected: Double) async throws {
    let api = client(expecting: "~\(name).json")
    let start = Date.now
    for username in [name, "unexpected"] {
        do {
            _ = try await api.fetchUser(username: username)
            Issue.record("Expected a rate limit")
        } catch LobstersError.rateLimited(let seconds?) {
            #expect(seconds <= expected)
            #expect(seconds >= expected - Date.now.timeIntervalSince(start) - 1)
        }
    }
}

@Test func domainFeedRoutes() async throws {
    for (page, path) in [(1, "domains/example.org.json"), (2, "domains/example.org/page/2.json")] {
        let stories = try await client(expecting: path).fetchDomainFeed(domain: "Example.ORG", page: page)
        #expect(stories.map(\.shortID) == ["abc123"])
    }
}

@Test func rejectsInvalidDomain() async {
    for domain in ["", " ", "..", "bad..domain", "a/b", "%2F", "domain?query", ".example", "a\\b"] {
        await #expect(throws: LobstersError.invalidURL) {
            try await client(expecting: "unused").fetchDomainFeed(domain: domain, page: 1)
        }
    }
}

@Test func searchResultsAndPagination() async throws {
    let api = client(expecting: "search")
    let hits = try await api.searchStories(query: "C++ & Swift", page: 1)
    #expect(hits.map(\.id) == ["abc123", "def456", "ghi789"])
    let first = try #require(hits.first)
    #expect(first.title == "Logs & traces — revisited")
    #expect(first.url?.absoluteString == "https://www.example.org/logs?a=1&b=2")
    #expect(first.tags == ["debug", "swift"] && first.submitter == "ada")
    #expect(first.displayDomain == "example.org" && first.commentsURL.path == "/s/abc123")
    #expect(first.score == 17 && first.commentCount == 12)
    #expect(first.createdAt == (try Date.ISO8601FormatStyle().parse("2026-12-02T20:49:41Z")))
    let discussion = hits[1]
    #expect(discussion.url == nil && discussion.displayDomain == nil)
    #expect(discussion.commentCount == 0 && discussion.tags.isEmpty)
    #expect(discussion.createdAt.timeIntervalSince1970 == 1796313885)
    let origin = try #require(hits.last)
    #expect(origin.displayDomain == "github.com")
    let empty = try await api.searchStories(query: "C++ & Swift", page: 2)
    #expect(empty.isEmpty)
    #expect(try await client(expecting: "unused").searchStories(query: "   ", page: 1).isEmpty)
}

@Test(arguments: SearchOrder.allCases)
func searchScopeOrderAndPage(order: SearchOrder) async throws {
    let api = client(expecting: "search")
    let stories = try await api.searchStories(query: "route stories " + order.rawValue + " 3", order: order, page: 3)
    #expect(stories.first?.id == "abc123")
    let comments = try await api.searchComments(query: "route comments " + order.rawValue + " 4", order: order, page: 4)
    #expect(comments.first?.id == "tx8ad4")
    #expect(try await client(expecting: "unused").searchComments(query: "  \n ", order: order, page: 1).isEmpty)
}
