import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LoopstersData
import LoopstersDomain
import Testing

private final class SessionFixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private func body() -> String {
        if let data = request.httpBody { return String(decoding: data, as: UTF8.self) }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 512)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return String(decoding: data, as: UTF8.self)
    }

    override func startLoading() {
        let url = request.url!
        var destination = url
        var status = 200
        var content = ""
        var headers: [String: String] = [:]
        let path = url.path
        let mode = url.host!.components(separatedBy: ".")[0]
        if request.value(forHTTPHeaderField: "User-Agent") != "Fixture" {
            status = 400
        } else if request.httpMethod == "GET" {
            if mode == "twofactor" && path == "/login" {
                headers["Set-Cookie"] = "lobster_trap=anonymous; Path=/; HttpOnly"
            }
            let token = "token+/"
            if mode != "missing", ["/login", "", "/", "/s/story"].contains(path) {
                content = "<meta content='\(token)' name='csrf-token'>"
            }
        } else if request.value(forHTTPHeaderField: "Content-Type") != "application/x-www-form-urlencoded" {
            status = 400
        } else if path == "/login" {
            let email = mode == "email" ? "ada%40example.com" : "ada"
            if body() != "authenticity_token=token%2B%2F&email=\(email)&password=p%2B%26+word" {
                status = 400
                content = "Invalid e-mail address and/or password"
            } else {
                content = "<body data-username='ada'><meta name='csrf-token' content='token+/'></body>"
                if mode == "email" { content = "<body data-username=\"ada\"><a href='/settings'>ada</a></body>" }
                if mode == "unconfirmed" { content = "<body data-username=\"\"><article><a href='/~someone'>Someone</a></article></body>" }
                if mode != "loginpath" && mode != "unavailable" { destination = url.deletingLastPathComponent() }
                if mode == "invalid" { content = "Invalid e-mail address and/or password" }
                if mode == "unavailable" { status = 503 }
                if mode == "loginlimit" { status = 429 }
                if mode == "twofactor" { destination = url.appendingPathComponent("2fa") }
                if mode != "twofactor" && mode != "nocookie" { headers["Set-Cookie"] = "lobster_trap=fixture; Path=/; HttpOnly" }
            }
        } else {
            let token = "token+/"
            if request.value(forHTTPHeaderField: "X-CSRF-Token") != token
                || request.value(forHTTPHeaderField: "X-Requested-With") != "XMLHttpRequest" {
                status = 400
            } else {
                switch path {
                case "/stories/up/upvote", "/stories/down/unvote", "/stories/hidden/hide",
                     "/comments/cu/upvote", "/comments/cd/unvote":
                    if body() != "authenticity_token=token%2B%2F" { status = 400 }
                case "/comments":
                    switch mode {
                    case "json": content = #"{"error":"Parent not found","status":400}"#
                    case "commentbox": content = #"<div class="commentbox"><textarea name="comment"></textarea></div>"#
                    case "flash": content = #"<div id="c_old"></div><div class="flash-error">Failed</div>"#
                    default: content = #"<div id="c_abc123">Posted</div>"#
                    }
                    let comment = "authenticity_token=token%2B%2F&comment=a%2Bb+%26+c"
                    let parent = mode == "reply" ? "&parent_comment_short_id=parent" : ""
                    if body() != comment + parent + "&story_id=story" { status = 400 }
                case "/stories/limit/upvote":
                    status = 429
                    headers["Retry-After"] = "42"
                case "/stories/forbidden/upvote": status = 403
                case "/stories/bad/upvote":
                    status = 400
                    content = "not logged in"
                case "/stories/missing/upvote":
                    status = 400
                    content = "can't find story"
                default: status = 500
                }
            }
        }
        let response = HTTPURLResponse(url: destination, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(content.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private struct SessionFixture {
    let suite = "SessionFixture.\(UUID())"
    let client: LobstersSessionClient
    let url: URL
    let cookies: HTTPCookieStorage

    init(_ mode: String = "success") {
        url = URL(string: "https://\(mode).\(UUID().uuidString.lowercased()).invalid")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionFixtureProtocol.self]
        cookies = configuration.httpCookieStorage!
        client = LobstersSessionClient(session: URLSession(configuration: configuration), baseURL: url,
                                       userAgent: "Fixture", defaults: UserDefaults(suiteName: suite)!)
    }

    @discardableResult
    func login() async throws -> AuthSession {
        try await client.signIn(username: " ada ", password: "p+& word")
    }

    func clean() { UserDefaults.standard.removePersistentDomain(forName: suite) }
}

@Test func csrfMarkup() {
    #expect(LobstersSessionClient.extractCSRFToken(from: "<META CONTENT='a&amp;b' NAME='csrf-token'>") == "a&b")
    #expect(LobstersSessionClient.extractCSRFToken(from: "<input type=hidden name=authenticity_token value='a+/='>") == "a+/=")
    #expect(LobstersSessionClient.extractCSRFToken(from: "<input name=unrelated value=wrong>") == nil)
}

@Test func loginAndLogout() async throws {
    let fixture = SessionFixture()
    defer { fixture.clean() }
    #expect(try await fixture.login() == AuthSession(username: "ada"))
    #expect(fixture.client.currentSession() == AuthSession(username: "ada"))
    let cookies = fixture.cookies.cookies(for: fixture.url) ?? []
    #expect(cookies.contains { $0.name == "lobster_trap" })
    for cookie in cookies { fixture.cookies.deleteCookie(cookie) }
    #expect(fixture.client.currentSession() == nil)
    for cookie in cookies { fixture.cookies.setCookie(cookie) }
    fixture.client.signOut()
    #expect(fixture.cookies.cookies(for: fixture.url)?.isEmpty != false)
    for cookie in cookies { fixture.cookies.setCookie(cookie) }
    #expect(fixture.client.currentSession() == nil)
}

@Test func loginFailures() async {
    for (mode, expected) in [("invalid", LobstersAuthError.invalidCredentials), ("loginpath", .invalidCredentials),
                             ("twofactor", .network("Two-factor authentication on lobste.rs isn't supported yet.")),
                             ("unavailable", .network("Lobsters returned HTTP 503.")),
                             ("loginlimit", .network("Lobsters asked us to slow down.")),
                             ("unconfirmed", .sessionNotEstablished), ("nocookie", .sessionNotEstablished), ("missing", .missingCSRFToken)] {
        let fixture = SessionFixture(mode)
        defer { fixture.clean() }
        await #expect(throws: expected) { try await fixture.login() }
        #expect(fixture.client.currentSession() == nil)
    }
    let fixture = SessionFixture()
    defer { fixture.clean() }
    await #expect(throws: LobstersAuthError.invalidCredentials) { try await fixture.client.signIn(username: " ", password: "") }
}

@Test func authenticatedActionRequests() async throws {
    let fixture = SessionFixture()
    defer { fixture.clean() }
    let client = fixture.client
    await #expect(throws: LobstersError.unauthenticated) { try await client.upvoteStory(shortID: "up") }
    try await fixture.login()
    try await client.upvoteStory(shortID: "up")
    try await client.unvoteStory(shortID: "down")
    try await client.hideStory(shortID: "hidden")
    try await client.upvoteComment(shortID: "cu")
    try await client.unvoteComment(shortID: "cd")
    try await client.submitComment(storyShortID: "story", parentCommentShortID: nil, body: " a+b & c ")
    await #expect(throws: LobstersError.actionRejected(nil)) { try await client.upvoteStory(shortID: "unknown") }
    await #expect(throws: LobstersError.unauthenticated) { try await client.upvoteStory(shortID: "forbidden") }
    await #expect(throws: LobstersError.invalidURL) { try await client.upvoteComment(shortID: "..") }
    await #expect(throws: LobstersError.actionRejected("Comment cannot be empty.")) {
        try await client.submitComment(storyShortID: "story", parentCommentShortID: nil, body: " ")
    }

    let reply = SessionFixture("reply")
    defer { reply.clean() }
    try await reply.login()
    try await reply.client.submitComment(storyShortID: "story", parentCommentShortID: "parent", body: " a+b & c ")
}

@Test func actionCooldownBlocksFollowingRequest() async throws {
    let fixture = SessionFixture()
    defer { fixture.clean() }
    try await fixture.login()
    await #expect(throws: LobstersError.rateLimited(retryAfterSeconds: 42)) {
        try await fixture.client.upvoteStory(shortID: "limit")
    }
    do {
        try await fixture.client.upvoteStory(shortID: "up")
        Issue.record("Expected cached cooldown")
    } catch LobstersError.rateLimited(let remaining) {
        #expect((remaining ?? 0) > 0 && (remaining ?? 43) <= 42)
    }
}

@Test func emailLoginResolvesHeaderUsername() async throws {
    let fixture = SessionFixture("email")
    defer { fixture.clean() }
    let session = try await fixture.client.signIn(username: "ada@example.com", password: "p+& word")
    #expect(session.username == "ada")
    #expect(fixture.client.currentSession() == session)
}

@Test func rejectedCommentBodies() async throws {
    let unconfirmed = "Lobsters did not confirm the comment. Please try again."
    for (mode, message) in [("json", "Parent not found"), ("commentbox", unconfirmed), ("flash", unconfirmed)] {
        let fixture = SessionFixture(mode)
        defer { fixture.clean() }
        try await fixture.login()
        await #expect(throws: LobstersError.actionRejected(message)) {
            try await fixture.client.submitComment(storyShortID: "story", parentCommentShortID: nil, body: "a+b & c")
        }
    }
}

@Test func badRequestClearsSessionOnlyWhenLoggedOut() async throws {
    let fixture = SessionFixture()
    defer { fixture.clean() }
    try await fixture.login()
    await #expect(throws: LobstersError.actionRejected("can't find story")) {
        try await fixture.client.upvoteStory(shortID: "missing")
    }
    #expect(fixture.client.currentSession() == AuthSession(username: "ada"))
    await #expect(throws: LobstersError.unauthenticated) {
        try await fixture.client.upvoteStory(shortID: "bad")
    }
    #expect(fixture.client.currentSession() == nil)
}
