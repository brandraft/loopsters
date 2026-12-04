import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LoopstersDomain
import Synchronization

public final class LobstersSessionClient: LobstersAuthProtocol, LobstersActionsProtocol, Sendable {
    private let session: URLSession
    private let baseURL: URL
    private let userAgent: String
    // UserDefaults supports concurrent access.
    private nonisolated(unsafe) let defaults: UserDefaults
    private let usernameKey = "loopsters.session.username"
    private let csrfToken = Mutex<String?>(nil)
    private let rateLimitUntil = Mutex<Date?>(nil)

    public init(
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://lobste.rs")!,
        userAgent: String = "loopsters/1.0 (iOS; +https://github.com/brandraft/loopsters)",
        defaults: UserDefaults = .standard
    ) {
        self.session = session
        self.baseURL = baseURL
        self.userAgent = userAgent
        self.defaults = defaults
    }

    public static func extractCSRFToken(from html: String) -> String? {
        for match in html.matches(of: #/<(?:meta|input)\b(?:[^>"']|"[^"]*"|'[^']*')*>/#.ignoresCase()) {
            let tag = HTMLTag(match.output.dropFirst().dropLast())
            let token: String?
            switch (tag.name, tag.attributes["name"]) {
            case ("meta", "csrf-token"): token = tag.attributes["content"]
            case ("input", "authenticity_token"): token = tag.attributes["value"]
            default: continue
            }
            if let token, !token.isEmpty { return token }
        }
        return nil
    }

    private var hasSessionCookie: Bool {
        let cookies = session.configuration.httpCookieStorage?.cookies(for: baseURL) ?? []
        return cookies.contains {
            ($0.name == "lobster_trap" || $0.name.hasPrefix("_lobster")) && !$0.value.isEmpty
                && ($0.expiresDate.map { $0 > Date.now } ?? true)
        }
    }

    public func currentSession() -> AuthSession? {
        guard let username = defaults.string(forKey: usernameKey), !username.isEmpty, hasSessionCookie else { return nil }
        return AuthSession(username: username)
    }

    public func signIn(username: String, password: String) async throws -> AuthSession {
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty else { throw LobstersAuthError.invalidCredentials }
        let login = request(["login"])
        let (page, _) = try await send(login)
        guard let token = Self.extractCSRFToken(from: page) else { throw LobstersAuthError.missingCSRFToken }
        let credentials = ["authenticity_token": token, "email": username, "password": password]
        let (html, response) = try await send(request(["login"], form: credentials), loginSubmission: true)
        let path = response.url?.path.lowercased() ?? ""
        if Self.isLoginPath(path) {
            if path.contains("2fa") || path.contains("tfa") || html.localizedCaseInsensitiveContains("Two-Factor") {
                throw LobstersAuthError.network("Two-factor authentication on lobste.rs isn't supported yet.")
            }
            throw LobstersAuthError.invalidCredentials
        }
        if html.localizedCaseInsensitiveContains("Invalid e-mail address and/or password") {
            throw LobstersAuthError.invalidCredentials
        }
        guard hasSessionCookie, let resolvedUsername = Self.bodyUsername(in: html) else {
            throw LobstersAuthError.sessionNotEstablished
        }
        csrfToken.withLock { $0 = Self.extractCSRFToken(from: html) }
        defaults.set(resolvedUsername, forKey: usernameKey)
        return AuthSession(username: resolvedUsername)
    }

    private static func isLoginPath(_ path: String) -> Bool {
        path == "/login" || path.hasPrefix("/login/")
    }

    private static func bodyUsername(in html: String) -> String? {
        for match in html.matches(of: #/<body\b(?:[^>"']|"[^"]*"|'[^']*')*>/#.ignoresCase()) {
            let tag = HTMLTag(match.output.dropFirst().dropLast())
            if let raw = tag.attributes["data-username"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty,
               let name = try? validatedSegment(raw) {
                return name
            }
        }
        return nil
    }

    private func clearSession() {
        defaults.removeObject(forKey: usernameKey)
        csrfToken.withLock { $0 = nil }
    }

    public func signOut() {
        if let storage = session.configuration.httpCookieStorage {
            for cookie in storage.cookies(for: baseURL) ?? [] { storage.deleteCookie(cookie) }
        }
        clearSession()
    }

    public func upvoteStory(shortID: String) async throws { _ = try await action(["stories", validatedSegment(shortID), "upvote"]) }
    public func unvoteStory(shortID: String) async throws { _ = try await action(["stories", validatedSegment(shortID), "unvote"]) }
    public func hideStory(shortID: String) async throws { _ = try await action(["stories", validatedSegment(shortID), "hide"]) }
    public func upvoteComment(shortID: String) async throws { _ = try await action(["comments", validatedSegment(shortID), "upvote"]) }
    public func unvoteComment(shortID: String) async throws { _ = try await action(["comments", validatedSegment(shortID), "unvote"]) }

    public func submitComment(storyShortID: String, parentCommentShortID: String?, body: String) async throws {
        let story = try validatedSegment(storyShortID)
        let comment = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !comment.isEmpty else { throw LobstersError.actionRejected("Comment cannot be empty.") }
        var form = ["story_id": story, "comment": comment]
        form["parent_comment_short_id"] = try parentCommentShortID.map(validatedSegment)
        let html = try await action(["comments"], form: form, tokenPage: ["s", story])
        struct Rejection: Decodable { let error: String }
        if let rejection = try? JSONDecoder().decode(Rejection.self, from: Data(html.utf8)) {
            throw LobstersError.actionRejected(rejection.error)
        }
        guard html.contains(#"id="c_"#), !html.contains(#"class="flash-error""#),
              !html.contains(#"name="comment""#) else {
            throw LobstersError.actionRejected("Lobsters did not confirm the comment. Please try again.")
        }
    }

    private func action(_ path: [String], form: [String: String] = [:], tokenPage: [String] = []) async throws -> String {
        guard currentSession() != nil else {
            clearSession()
            throw LobstersError.unauthenticated
        }
        let token: String
        if let cached = csrfToken.withLock({ $0 }) {
            token = cached
        } else {
            let (html, _) = try await send(request(tokenPage), authenticated: true)
            guard let fresh = Self.extractCSRFToken(from: html) else { throw LobstersAuthError.missingCSRFToken }
            token = fresh
            csrfToken.withLock { $0 = fresh }
        }
        var fields = form
        fields["authenticity_token"] = token
        var post = request(path, form: fields)
        post.setValue(token, forHTTPHeaderField: "X-CSRF-Token")
        post.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        return try await send(post, authenticated: true).0
    }

    private func request(_ path: [String], form: [String: String]? = nil) -> URLRequest {
        var url = baseURL
        for part in path { url.appendPathComponent(part) }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let form {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            func encode(_ value: String) -> String {
                value.utf8.map { byte in
                    switch byte {
                    case 48...57, 65...90, 97...122, 42, 45, 46, 95: String(UnicodeScalar(byte))
                    case 32: "+"
                    default: String(format: "%%%02X", byte)
                    }
                }.joined()
            }
            request.httpBody = Data(form.sorted { $0.key < $1.key }.map { "\(encode($0.key))=\(encode($0.value))" }.joined(separator: "&").utf8)
        }
        return request
    }

    private func send(_ request: URLRequest, loginSubmission: Bool = false, authenticated: Bool = false) async throws -> (String, HTTPURLResponse) {
        if let wait = rateLimitUntil.withLock({ $0?.timeIntervalSinceNow }), wait > 0 {
            throw LobstersError.rateLimited(retryAfterSeconds: wait)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LobstersError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw LobstersError.network("Expected an HTTP response.") }
        if http.statusCode == 429 {
            let wait = max(1, LobstersAPIClient.retryDelay(http) ?? 60)
            let until = Date.now.addingTimeInterval(wait)
            rateLimitUntil.withLock { $0 = max($0 ?? until, until) }
            if loginSubmission { throw LobstersAuthError.network("Lobsters asked us to slow down.") }
            throw LobstersError.rateLimited(retryAfterSeconds: wait)
        }
        let bodyText = String(decoding: data, as: UTF8.self)
        if authenticated {
            if [401, 403].contains(http.statusCode) || Self.isLoginPath(http.url?.path.lowercased() ?? "") {
                clearSession()
                throw LobstersError.unauthenticated
            }
            if http.statusCode == 400 {
                let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.lowercased() == "not logged in" {
                    clearSession()
                    throw LobstersError.unauthenticated
                }
                throw LobstersError.actionRejected(trimmed.isEmpty ? nil : trimmed)
            }
            if http.statusCode == 422 {
                csrfToken.withLock { $0 = nil }
                throw LobstersError.actionRejected(nil)
            }
        }
        if loginSubmission {
            guard (200..<300).contains(http.statusCode) else {
                throw LobstersAuthError.network("Lobsters returned HTTP \(http.statusCode).")
            }
        } else {
            if [401, 403].contains(http.statusCode) { throw LobstersError.unauthenticated }
            guard (200..<300).contains(http.statusCode) else { throw LobstersError.actionRejected(nil) }
        }
        // Custom URLProtocol sessions may deliver Set-Cookie without updating storage.
        if session.configuration.httpShouldSetCookies, let url = http.url, url.host == baseURL.host,
           let header = http.value(forHTTPHeaderField: "Set-Cookie") {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: url)
            session.configuration.httpCookieStorage?.setCookies(cookies, for: url, mainDocumentURL: baseURL)
        }
        return (bodyText, http)
    }
}
