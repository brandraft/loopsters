import Foundation
import LoopstersData
import LoopstersDomain
import Synchronization
import Testing

private final class IconProtocol: URLProtocol, @unchecked Sendable {
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    static let paths = Mutex<[String: [String]]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let host = url.host()!
        let count = Self.paths.withLock { store -> Int in
            store[host, default: []].append(url.path)
            return store[host]!.count
        }
        var body = Self.png
        var status = 200
        var headers: [String: String] = [:]
        switch host.components(separatedBy: ".").first {
        case "missing": status = 404
        case "fallback" where url.path == "/apple-touch-icon.png": body = Data("invalid".utf8)
        case "oversized": body.append(Data(count: 512 * 1024))
        case "transient" where count <= 2: status = 503
        case "redirect":
            status = 302
            headers["Location"] = "https://redirect-target.invalid/evil.png"
        default: break
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        if status == 302, let target = headers["Location"].flatMap(URL.init(string:)) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private struct IconFixture {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let url: URL

    init(_ scenario: String, scheme: String = "https") {
        url = URL(string: "\(scheme)://\(scenario).\(UUID().uuidString.lowercased()).invalid/story")!
    }

    func loader() -> SiteIconLoader {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [IconProtocol.self]
        return SiteIconLoader(configuration: config, directory: directory)
    }

    var paths: [String] { IconProtocol.paths.withLock { $0[url.host()!] ?? [] } }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}

@Test func touchIconSurvivesReopeningCache() async {
    let fixture = IconFixture("success")
    defer { fixture.cleanUp() }
    #expect(await fixture.loader().image(for: fixture.url) == IconProtocol.png)
    #expect(await fixture.loader().image(for: fixture.url) == IconProtocol.png)
    #expect(fixture.paths == ["/apple-touch-icon.png"])
}

@Test func newIconTrimsAnOversizedDiskCache() async throws {
    let fixture = IconFixture("eviction")
    defer { fixture.cleanUp() }
    try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
    for index in 0..<260 {
        let key = String(repeating: "0", count: 60) + String(format: "%04x", index)
        try IconProtocol.png.write(to: fixture.directory.appending(path: key))
    }
    #expect(await fixture.loader().image(for: fixture.url) == IconProtocol.png)
    let entries = try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path)
    #expect(entries.count == 250)
    #expect(await fixture.loader().image(for: fixture.url) == IconProtocol.png)
    #expect(fixture.paths.count == 1)
}

@Test func invalidTouchIconFallsBackToFavicon() async {
    let fixture = IconFixture("fallback")
    defer { fixture.cleanUp() }
    #expect(await fixture.loader().image(for: fixture.url) == IconProtocol.png)
    #expect(fixture.paths == ["/apple-touch-icon.png", "/favicon.ico"])
}

@Test func missingIconsAreNegativelyCached() async {
    let fixture = IconFixture("missing")
    let loader = fixture.loader()
    #expect(await loader.image(for: fixture.url) == nil)
    #expect(await loader.image(for: fixture.url.appending(path: "other")) == nil)
    #expect(fixture.paths == ["/apple-touch-icon.png", "/favicon.ico"])
}

@Test func nonHTTPSIconsMakeNoRequests() async {
    let fixture = IconFixture("insecure", scheme: "http")
    #expect(await fixture.loader().image(for: fixture.url) == nil)
    #expect(fixture.paths.isEmpty)
}

@Test func oversizedStreamIsRejectedWithoutContentLength() async {
    let fixture = IconFixture("oversized")
    #expect(await fixture.loader().image(for: fixture.url) == nil)
    #expect(fixture.paths == ["/apple-touch-icon.png", "/favicon.ico"])
}

@Test func concurrentArticlesShareOneHostRequest() async {
    let fixture = IconFixture("concurrent")
    defer { fixture.cleanUp() }
    let loader = fixture.loader()
    await withTaskGroup(of: Data?.self) { group in
        for index in 0..<12 {
            group.addTask { await loader.image(for: fixture.url.appending(path: String(index))) }
        }
        for await result in group { #expect(result == IconProtocol.png) }
    }
    #expect(fixture.paths == ["/apple-touch-icon.png"])
}

@Test func avatarURLsUseOneFirstPartyPathComponent() {
    #expect(LobstersAvatarURL.url(for: "ada_b")?.absoluteString == "https://lobste.rs/avatars/ada_b-100.png")
    for invalid in ["", "..", "a/b", "a\\b", "%2F", "ädä"] { #expect(LobstersAvatarURL.url(for: invalid) == nil) }
}

@Test func apiAvatarsResolveOnlyOnLobsters() {
    #expect(LobstersAvatarURL.firstPartyURL(URL(string: "/avatars/ada.png"))?.absoluteString == "https://lobste.rs/avatars/ada.png")
    #expect(LobstersAvatarURL.firstPartyURL(URL(string: "https://lobste.rs:443/avatars/ada.png"))?.absoluteString == "https://lobste.rs/avatars/ada.png")
    for address in [
        "http://lobste.rs/avatars/a",
        "//external.invalid/a",
        "https://lobste.rs:444/avatars/a",
        "https://lobste.rs/logout",
        "https://lobste.rs/avatars/ada.png?x=1",
        "https://lobste.rs/avatars/ada.png#frag"
    ] {
        #expect(LobstersAvatarURL.firstPartyURL(URL(string: address)) == nil)
    }
}

@Test func localPrivateHostsAndCustomPortsMakeNoRequests() async {
    let fixture = IconFixture("blocked")
    defer { fixture.cleanUp() }
    let loader = fixture.loader()
    let blocked = [
        "https://localhost/story",
        "https://router/story",
        "https://printer.local/story",
        "https://app.internal/story",
        "https://127.0.0.1/story",
        "https://192.168.1.1/story",
        "https://[::1]/story",
        "https://example.com:8443/story"
    ]
    for address in blocked {
        let url = URL(string: address)!
        #expect(await loader.image(for: url) == nil)
        if let host = url.host(percentEncoded: false) {
            #expect(IconProtocol.paths.withLock { $0[host] ?? [] }.isEmpty)
        }
    }
}

@Test func transientServerErrorIsNotCachedAsMiss() async {
    let fixture = IconFixture("transient")
    defer { fixture.cleanUp() }
    let loader = fixture.loader()
    #expect(await loader.image(for: fixture.url) == nil)
    #expect(await loader.image(for: fixture.url) == IconProtocol.png)
    #expect(fixture.paths == ["/apple-touch-icon.png", "/favicon.ico", "/apple-touch-icon.png"])
}

@Test func redirectsAreRejectedWithoutFollowingTarget() async {
    let fixture = IconFixture("redirect")
    defer { fixture.cleanUp() }
    let loader = fixture.loader()
    #expect(await loader.image(for: fixture.url) == nil)
    #expect(IconProtocol.paths.withLock { $0["redirect-target.invalid"] ?? [] }.isEmpty)
}
