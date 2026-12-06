import Foundation

public enum FeedKind: String, CaseIterable, Identifiable, Sendable, Hashable {
    case hottest
    case active
    case newest
    case saved

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hottest: "Hottest"
        case .active: "Active"
        case .newest: "Newest"
        case .saved: "Saved"
        }
    }
}

public enum ColorPalette: String, Sendable, CaseIterable, Identifiable, Codable, Hashable {
    case paper
    case pure
    case sepia
    case seaGlass
    case slate

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .paper: "Paper"
        case .pure: "Pure / OLED"
        case .sepia: "Sepia"
        case .seaGlass: "Sea-Glass"
        case .slate: "Slate"
        }
    }
}

public enum AccentPalette: String, Sendable, CaseIterable, Identifiable, Codable, Hashable {
    case monochrome
    case coral
    case seaGlass
    case slate
    case sage

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .monochrome: "Monochrome"
        case .coral: "Coral"
        case .seaGlass: "Sea-Glass"
        case .slate: "Slate"
        case .sage: "Sage"
        }
    }
}

public enum ReadingFontFamily: String, Sendable, CaseIterable, Identifiable, Codable, Hashable {
    case serif
    case system

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .serif: "Serif"
        case .system: "System"
        }
    }
}

public enum ReadingTextSize: String, Sendable, CaseIterable, Identifiable, Codable, Hashable {
    case compact
    case standard
    case large
    case extraLarge

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .compact: "Compact"
        case .standard: "Standard"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }

    public var delta: Double {
        switch self {
        case .compact: -1.5
        case .standard: 0
        case .large: 2
        case .extraLarge: 4
        }
    }
}

public enum StoryTapAction: String, Sendable, CaseIterable, Identifiable, Codable, Hashable {
    case comments
    case article

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .comments: "Comments"
        case .article: "Article"
        }
    }
}

public enum AppAppearance: String, CaseIterable, Identifiable, Sendable, Hashable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

public struct Story: Identifiable, Sendable, Hashable, Codable {
    public let shortID: String
    public let title: String
    public let url: URL?
    public let commentsURL: URL
    public let score: Int
    public let commentCount: Int
    public let createdAt: Date
    public let submitter: String
    public let tags: [String]
    public let descriptionHTML: String?
    public var comments: [Comment]

    public var id: String { shortID }

    private let listedDomain: String?

    public var displayDomain: String? {
        if let listedDomain, !listedDomain.isEmpty { return listedDomain }
        guard let host = url?.host() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public init(
        shortID: String,
        title: String,
        url: URL?,
        commentsURL: URL,
        score: Int,
        commentCount: Int,
        createdAt: Date,
        submitter: String,
        tags: [String],
        listedDomain: String? = nil,
        descriptionHTML: String? = nil,
        comments: [Comment] = []
    ) {
        self.shortID = shortID
        self.title = title
        self.url = url
        self.commentsURL = commentsURL
        self.score = score
        self.commentCount = commentCount
        self.createdAt = createdAt
        self.submitter = submitter
        self.tags = tags
        self.listedDomain = listedDomain
        self.descriptionHTML = descriptionHTML
        self.comments = comments
    }
}

public struct Comment: Identifiable, Sendable, Hashable, Codable {
    public let shortID: String
    public let parentID: String?
    public let author: String
    public let createdAt: Date
    public let score: Int
    public let depth: Int
    public let html: String
    public let isDeleted: Bool
    public let isModerated: Bool

    public var id: String { shortID }

    public init(
        shortID: String,
        parentID: String?,
        author: String,
        createdAt: Date,
        score: Int,
        depth: Int,
        html: String,
        isDeleted: Bool = false,
        isModerated: Bool = false
    ) {
        self.shortID = shortID
        self.parentID = parentID
        self.author = author
        self.createdAt = createdAt
        self.score = score
        self.depth = depth
        self.html = html
        self.isDeleted = isDeleted
        self.isModerated = isModerated
    }
}

public struct LobstersUser: Sendable, Hashable, Codable {
    public let username: String
    public let createdAt: Date
    public let about: String
    public let avatarURL: URL?
    public let invitedBy: String?
    public let githubUsername: String?
    public let mastodonUsername: String?

    public init(
        username: String,
        createdAt: Date,
        about: String,
        avatarURL: URL?,
        invitedBy: String?,
        githubUsername: String?,
        mastodonUsername: String?
    ) {
        self.username = username
        self.createdAt = createdAt
        self.about = about
        self.avatarURL = avatarURL
        self.invitedBy = invitedBy
        self.githubUsername = githubUsername
        self.mastodonUsername = mastodonUsername
    }
}

public enum InlineSpan: Sendable, Hashable {
    case text(String)
    case emphasis(String)
    case strong(String)
    case code(String)
    case link(text: String, url: URL)
}

public enum CommentBlock: Sendable, Hashable {
    case paragraph([InlineSpan])
    case blockquote([InlineSpan])
    case codeBlock(String)
    case listItem(ordered: Bool, index: Int, spans: [InlineSpan])

    public var plainText: String {
        switch self {
        case .codeBlock(let code): code
        case .blockquote(let spans), .paragraph(let spans), .listItem(_, _, let spans):
            spans.map { span in
                switch span {
                case .text(let text), .code(let text), .strong(let text), .emphasis(let text), .link(let text, _): text
                }
            }.joined()
        }
    }
}

public struct AuthSession: Sendable, Hashable, Codable {
    public let username: String

    public init(username: String) {
        self.username = username
    }
}

public enum DeepLink: Sendable, Hashable {
    case story(shortID: String)
    case tag(String)
    case user(username: String)
}

public enum LobstersAuthError: Error, LocalizedError, Sendable, Equatable {
    case invalidCredentials
    case missingCSRFToken
    case sessionNotEstablished
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .invalidCredentials:
            "Incorrect username or password."
        case .missingCSRFToken:
            "Could not read the login form from lobste.rs."
        case .sessionNotEstablished:
            "Sign in did not establish a session."
        case .network(let message):
            message
        }
    }
}

public enum LobstersError: Error, LocalizedError, Sendable, Equatable {
    case invalidURL
    case httpStatus(Int)
    case rateLimited(retryAfterSeconds: TimeInterval?)
    case decodingFailed
    case unauthenticated
    case actionRejected(String?)
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Invalid Lobsters URL."
        case .httpStatus(let code):
            "Lobsters returned HTTP \(code)."
        case .rateLimited(let seconds?):
            "Lobsters asked us to slow down. Please wait \(String(format: "%.0f", ceil(seconds)))s and try again."
        case .rateLimited(nil):
            "Lobsters asked us to slow down. Please wait a moment and retry."
        case .decodingFailed:
            "Could not read the response from Lobsters."
        case .unauthenticated:
            "Sign in to your lobste.rs account to do this."
        case .actionRejected(let message):
            message ?? "Lobsters could not complete that action."
        case .network(let message):
            message
        }
    }
}
