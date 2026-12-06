import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LoopstersDomain
import Synchronization

public final class LobstersAPIClient: LobstersServiceProtocol, Sendable {
    private let rateLimitUntil = Mutex<Date?>(nil)
    private let session: URLSession
    private let baseURL: URL
    private let userAgent: String

    public init(
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://lobste.rs")!,
        userAgent: String = "loopsters/1.0 (iOS; +https://github.com/brandraft/loopsters)"
    ) {
        self.session = session
        self.baseURL = baseURL
        self.userAgent = userAgent
    }

    public func fetchFeed(_ kind: FeedKind, page: Int) async throws -> [Story] {
        guard kind != .saved else { return [] }
        let prefix = kind == .hottest ? [] : [kind.rawValue]
        let path = page <= 1 ? ["\(kind.rawValue).json"] : prefix + ["page", "\(page).json"]
        let stories: [APIStory] = try await get(path)
        return stories.map(\.model)
    }

    public func fetchTagFeed(tag: String, page: Int) async throws -> [Story] {
        let tag = try validatedSegment(tag.trimmingCharacters(in: .whitespacesAndNewlines))
        let path = page <= 1 ? ["t", "\(tag).json"] : ["t", tag, "page", "\(page).json"]
        let stories: [APIStory] = try await get(path)
        return stories.map(\.model)
    }

    public func fetchDomainFeed(domain: String, page: Int) async throws -> [Story] {
        let domain = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard !domain.isEmpty, domain.count <= 253, labels.allSatisfy({ label in
            !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-" &&
            label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { throw LobstersError.invalidURL }
        let path = page <= 1 ? ["domains", "\(domain).json"] : ["domains", domain, "page", "\(page).json"]
        let stories: [APIStory] = try await get(path)
        return stories.map(\.model)
    }

    public func searchStories(query: String, order: SearchOrder = .relevance, page: Int) async throws -> [Story] {
        let html = try await searchHTML(query: query, scope: .stories, order: order, page: page)
        return SearchStoryParser.parse(html, baseURL: baseURL)
    }

    public func searchComments(query: String, order: SearchOrder = .relevance, page: Int) async throws -> [SearchComment] {
        let html = try await searchHTML(query: query, scope: .comments, order: order, page: page)
        return SearchCommentParser.parse(html, baseURL: baseURL)
    }

    private func searchHTML(query: String, scope: SearchScope, order: SearchOrder, page: Int) async throws -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let items = [URLQueryItem(name: "q", value: trimmed), URLQueryItem(name: "what", value: scope.rawValue),
                     URLQueryItem(name: "order", value: order.rawValue), URLQueryItem(name: "page", value: String(max(1, page)))]
        let data = try await requestData(["search"], accept: "text/html", query: items)
        guard let html = String(data: data, encoding: .utf8) else { throw LobstersError.decodingFailed }
        return html
    }

    public func fetchStory(shortID: String) async throws -> Story {
        let shortID = try validatedSegment(shortID.trimmingCharacters(in: .whitespacesAndNewlines))
        let story: APIStory = try await get(["s", "\(shortID).json"])
        return story.model
    }

    public func fetchUser(username: String) async throws -> LobstersUser {
        let username = try validatedSegment(username.trimmingCharacters(in: .whitespacesAndNewlines))
        let user: APIUser = try await get(["~\(username).json"])
        return user.model
    }

    private func get<T: Decodable>(_ path: [String]) async throws -> T {
        let data = try await requestData(path, accept: "application/json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            for fractional in [true, false] {
                let style = Date.ISO8601FormatStyle(includingFractionalSeconds: fractional)
                if let date = try? style.parse(value) { return date }
            }
            throw LobstersError.decodingFailed
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw LobstersError.decodingFailed
        }
    }

    private func requestData(_ path: [String], accept: String, query: [URLQueryItem] = []) async throws -> Data {
        var url = baseURL
        for segment in path {
            guard !segment.isEmpty, segment != ".", segment != "..", !segment.contains("/") else {
                throw LobstersError.invalidURL
            }
            url.appendPathComponent(segment)
        }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw LobstersError.invalidURL
        }
        components.percentEncodedPath = components.percentEncodedPath.replacingOccurrences(of: "+", with: "%2B")
        if !query.isEmpty {
            components.queryItems = query
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let requestURL = components.url else { throw LobstersError.invalidURL }
        var request = URLRequest(url: requestURL)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        request.setValue(accept, forHTTPHeaderField: "Accept")

        if let remaining = rateLimitUntil.withLock({ $0?.timeIntervalSinceNow }), remaining > 0 {
            throw LobstersError.rateLimited(retryAfterSeconds: remaining)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw LobstersError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw LobstersError.network("Expected an HTTP response.")
        }
        if http.statusCode == 429 {
            let wait = max(1, Self.retryDelay(http) ?? 60)
            let deadline = Date.now.addingTimeInterval(wait)
            rateLimitUntil.withLock { $0 = max($0 ?? deadline, deadline) }
            throw LobstersError.rateLimited(retryAfterSeconds: wait)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw LobstersError.httpStatus(http.statusCode)
        }
        return data
    }

    static func retryDelay(_ response: HTTPURLResponse) -> TimeInterval? {
        guard let header = response.value(forHTTPHeaderField: "Retry-After")?
            .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if let seconds = UInt(header) { return TimeInterval(seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: header).map { max(0, $0.timeIntervalSinceNow) }
    }
}

private struct Username: Decodable {
    let value: String

    private enum CodingKeys: CodingKey { case username }

    init(from decoder: Decoder) throws {
        if let name = try? decoder.singleValueContainer().decode(String.self) {
            value = name
        } else {
            value = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .username)
        }
    }
}

private func optionalURL(_ value: String?) -> URL? {
    guard let value, !value.isEmpty else { return nil }
    return URL(string: value)
}

private struct APIStory: Decodable {
    let shortId: String
    let title: String
    let url: String?
    let commentsUrl: URL
    let score: Int
    let commentCount: Int
    let createdAt: Date
    let submitterUser: Username
    let tags: [String]
    let description: String?
    let comments: [APIComment]?

    var model: Story {
        Story(shortID: shortId, title: title, url: optionalURL(url), commentsURL: commentsUrl,
              score: score, commentCount: commentCount, createdAt: createdAt, submitter: submitterUser.value,
              tags: tags, descriptionHTML: description, comments: comments?.map(\.model) ?? [])
    }
}

private struct APIComment: Decodable {
    let shortId: String
    let parentComment: String?
    let commentingUser: Username?
    let createdAt: Date
    let score: Int?
    let depth: Int
    let comment: String?
    let isDeleted: Bool?
    let isModerated: Bool?

    var model: Comment {
        Comment(shortID: shortId, parentID: parentComment, author: commentingUser?.value ?? "[deleted]",
                createdAt: createdAt, score: score ?? 0, depth: depth, html: comment ?? "",
                isDeleted: isDeleted ?? false, isModerated: isModerated ?? false)
    }
}

private struct APIUser: Decodable {
    let username: String
    let createdAt: Date
    let about: String?
    let avatarUrl: String?
    let invitedByUser: Username?
    let githubUsername: String?
    let mastodonUsername: String?

    var model: LobstersUser {
        LobstersUser(username: username, createdAt: createdAt, about: about ?? "",
                     avatarURL: optionalURL(avatarUrl), invitedBy: invitedByUser?.value,
                     githubUsername: githubUsername, mastodonUsername: mastodonUsername)
    }
}
