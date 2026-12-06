import Foundation

public enum SearchOrder: String, CaseIterable, Identifiable, Sendable {
    case relevance, newest, score
    public var id: Self { self }
    public var title: String {
        switch self {
        case .relevance: "Relevance"
        case .newest: "Newest"
        case .score: "Score"
        }
    }
}

public enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case stories, comments
    public var id: Self { self }
    public var title: String {
        switch self {
        case .stories: "Stories"
        case .comments: "Comments"
        }
    }
}

public enum SearchQueryFormatter {
    private static let operators = ["title:", "domain:", "tag:", "submitter:", "commenter:"]

    public static func titlesOnly(_ query: String) -> String {
        let normalized = query
            .replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{2019}", with: "'")

        var rawTokens: [String] = []
        var token = ""
        var quoted = false

        func flush() {
            guard !token.isEmpty else { return }
            rawTokens.append(token)
            token = ""
        }

        for character in normalized {
            if character.isWhitespace && !quoted {
                flush()
            } else {
                if character == "\"" { quoted.toggle() }
                token.append(character)
            }
        }
        if quoted { token.append("\"") }
        flush()

        var terms: [String] = []
        for raw in rawTokens {
            if raw.hasPrefix("-") {
                if raw.count > 1 { terms.append(normalizeOperatorCase(raw, negated: true)) }
                continue
            }
            let lower = raw.lowercased()
            if let op = operators.first(where: lower.hasPrefix) {
                let value = String(raw.dropFirst(op.count))
                if !value.isEmpty && value != "\"\"" {
                    terms.append(op + value)
                }
                continue
            }
            if raw.hasPrefix("@") || raw.hasPrefix("~") ||
                lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                terms.append(raw)
                continue
            }
            if raw.hasPrefix("\"") && raw.hasSuffix("\"") && raw.count >= 2 {
                let inner = String(raw.dropFirst().dropLast())
                let cleaned = sanitizeTitleWords(inner).joined(separator: " ")
                if !cleaned.isEmpty {
                    terms.append("title:\"\(cleaned)\"")
                }
                continue
            }
            for word in sanitizeTitleWords(raw) {
                terms.append("title:\(word)")
            }
        }
        return terms.joined(separator: " ")
    }

    private static func normalizeOperatorCase(_ token: String, negated: Bool) -> String {
        let prefix = negated ? "-" : ""
        let rest = negated ? String(token.dropFirst()) : token
        let lower = rest.lowercased()
        if let op = operators.first(where: lower.hasPrefix) {
            return prefix + op + rest.dropFirst(op.count)
        }
        return token
    }

    private static func sanitizeTitleWords(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        func flushWord() {
            if current.contains(where: { $0.isLetter || $0.isNumber }) {
                words.append(current)
            }
            current = ""
        }
        for ch in text {
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == "'" {
                current.append(ch)
            } else if !current.isEmpty {
                flushWord()
            }
        }
        if !current.isEmpty { flushWord() }
        return words
    }
}

public struct SearchComment: Identifiable, Hashable, Sendable {
    public let shortID: String
    public let storyShortID: String
    public let storyTitle: String
    public let author: String
    public let score: Int?
    public let createdAt: Date?
    public let snippet: String
    public let commentsURL: URL
    public var id: String { shortID }

    package init(shortID: String, storyShortID: String, storyTitle: String, author: String,
                 score: Int?, createdAt: Date?, snippet: String, commentsURL: URL) {
        self.shortID = shortID
        self.storyShortID = storyShortID
        self.storyTitle = storyTitle
        self.author = author
        self.score = score
        self.createdAt = createdAt
        self.snippet = snippet
        self.commentsURL = commentsURL
    }
}
