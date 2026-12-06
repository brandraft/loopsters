import Foundation
import LoopstersDomain

public struct CommentHTMLParser: CommentHTMLParsing, Sendable {
    private let baseURL: URL

    public init(baseURL: URL = URL(string: "https://lobste.rs")!) {
        self.baseURL = baseURL
    }

    public func parse(_ html: String) -> [CommentBlock] {
        var parser = Parser(baseURL: baseURL)
        return parser.parse(html[...])
    }
}

struct HTMLTag {
    let sourceRange: Range<String.Index>
    var name: String
    var closing: Bool
    var attributes: [String: String] = [:]

    init(_ raw: Substring, sourceRange: Range<String.Index>? = nil) {
        self.sourceRange = sourceRange ?? (raw.startIndex..<raw.endIndex)
        var input = raw.drop(while: \.isWhitespace)
        closing = input.first == "/"
        if closing { input = input.dropFirst() }
        let name = input.prefix { !$0.isWhitespace && $0 != "/" }
        self.name = name.lowercased()
        input = input.dropFirst(name.count)
        while !input.isEmpty {
            input = input.drop(while: \.isWhitespace)
            let key = input.prefix { !$0.isWhitespace && $0 != "=" && $0 != "/" }
            guard !key.isEmpty else { break }
            input = input.dropFirst(key.count).drop(while: \.isWhitespace)
            guard input.first == "=" else { continue }
            input = input.dropFirst().drop(while: \.isWhitespace)
            let value: Substring
            if let quote = input.first, quote == "\"" || quote == "'" {
                input = input.dropFirst()
                value = input.prefix { $0 != quote }
                input = input.dropFirst(value.count).dropFirst()
            } else {
                value = input.prefix { !$0.isWhitespace }
                input = input.dropFirst(value.count)
            }
            attributes[key.lowercased()] = decodeEntities(value)
        }
    }

    func hasClass(_ name: Substring) -> Bool {
        attributes["class"]?.split(whereSeparator: \.isWhitespace).contains(name) == true
    }
}

func decodeEntities(_ raw: Substring) -> String {
    var input = raw
    var output = ""
    while let amp = input.firstIndex(of: "&") {
        output += input[..<amp]
        input = input[input.index(after: amp)...]
        let name = input.prefix { $0.isLetter || $0.isNumber || $0 == "#" }
        guard input[name.endIndex...].first == ";" else {
            output += "&"
            continue
        }
        let decoded: String?
        switch name {
        case "amp": decoded = "&"
        case "lt": decoded = "<"
        case "gt": decoded = ">"
        case "quot": decoded = "\""
        case "apos": decoded = "'"
        case "nbsp": decoded = "\u{00a0}"
        case "mdash": decoded = "—"
        case "ndash": decoded = "–"
        case "hellip": decoded = "…"
        case "lsquo": decoded = "‘"
        case "rsquo": decoded = "’"
        case "ldquo": decoded = "“"
        case "rdquo": decoded = "”"
        default:
            let hex = name.hasPrefix("#x") || name.hasPrefix("#X")
            let number = name.hasPrefix("#") ? UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10) : nil
            decoded = number.flatMap { UnicodeScalar($0) }.map { String($0) }
        }
        output += decoded ?? "&\(name);"
        input = input[input.index(after: name.endIndex)...]
    }
    return output + input
}

func scanHTML(_ raw: Substring, text: (Substring) -> Void, tag: (HTMLTag) -> Void) {
    var input = raw
    while let opening = input.firstIndex(of: "<") {
        text(input[..<opening])
        input = input[input.index(after: opening)...]
        if input.hasPrefix("!--"), let end = input.range(of: "-->") {
            input = input[end.upperBound...]
            continue
        }
        guard let first = input.first, first.isLetter || first == "/" else {
            text("<")
            continue
        }
        var quote: Character?
        let closing = input.firstIndex { character in
            if let delimiter = quote {
                if character == delimiter { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == ">" {
                return true
            }
            return false
        }
        guard let closing else {
            text("<")
            break
        }
        let next = input.index(after: closing)
        tag(HTMLTag(input[..<closing], sourceRange: opening..<next))
        input = input[next...]
    }
    text(input)
}

private struct Parser {
    let baseURL: URL
    private var pendingSpaceTags: [HTMLTag]?
    private var pendingBreaks = 0
    private var sawParagraph = false

    init(baseURL: URL) { self.baseURL = baseURL }

    private var blocks: [CommentBlock] = []
    private var spans: [InlineSpan] = []
    private var inlineTags: [HTMLTag] = []
    private var code: String?
    private var quoteDepth = 0
    private var lists: [(ordered: Bool, index: Int)] = []
    private var item: (ordered: Bool, index: Int)?

    mutating func parse(_ raw: Substring) -> [CommentBlock] {
        scanHTML(raw, text: { appendText(decodeEntities($0)) }, tag: { handle($0) })
        if let code { blocks.append(.codeBlock(code)) }
        flush()
        return blocks
    }

    private mutating func handle(_ tag: HTMLTag) {
        if code != nil {
            if tag.name == "pre", tag.closing, let content = code {
                blocks.append(.codeBlock(content.hasSuffix("\n") ? String(content.dropLast()) : content))
                code = nil
            } else if tag.name == "br" {
                code?.append("\n")
            }
            return
        }

        switch tag.name {
        case "pre":
            if !tag.closing { flush(); code = "" }
        case "blockquote":
            flush()
            quoteDepth = max(0, quoteDepth + (tag.closing ? -1 : 1))
        case "ol", "ul":
            flush()
            item = nil
            if tag.closing {
                _ = lists.popLast()
            } else {
                lists.append((tag.name == "ol", Int(tag.attributes["start"] ?? "") ?? 1))
            }
        case "li":
            flush()
            item = nil
            if !tag.closing, let list = lists.last {
                item = list
                if list.index < Int.max { lists[lists.count - 1].index += 1 }
            }
        case "p":
            if item != nil || quoteDepth > 0 {
                if !tag.closing {
                    if sawParagraph { queueBreak() }
                    sawParagraph = true
                }
            } else {
                flush()
            }
        case "br":
            queueBreak()
        case "a", "code", "em", "i", "strong", "b":
            if tag.closing {
                if let index = inlineTags.lastIndex(where: { $0.name == tag.name }) {
                    inlineTags.removeSubrange(index...)
                }
            } else {
                inlineTags.append(tag)
            }
        default:
            break
        }
    }

    private mutating func appendText(_ text: String) {
        guard !text.isEmpty else { return }
        if code != nil { code?.append(text); return }
        if let first = text.first, Self.isHTMLWhitespace(first),
           !spans.isEmpty, pendingBreaks == 0, pendingSpaceTags == nil {
            pendingSpaceTags = inlineTags
        }
        let words = text.split(whereSeparator: Self.isHTMLWhitespace)
        guard !words.isEmpty else { return }
        if pendingBreaks > 0 {
            appendSpan(String(repeating: "\n", count: pendingBreaks), tags: [])
            pendingBreaks = 0
        }
        if let tags = pendingSpaceTags {
            appendSpan(" ", tags: tags)
            pendingSpaceTags = nil
        }
        appendSpan(words.joined(separator: " "), tags: inlineTags)
        if let last = text.last, Self.isHTMLWhitespace(last) {
            pendingSpaceTags = inlineTags
        }
    }

    private static func isHTMLWhitespace(_ character: Character) -> Bool {
        character == " " || character == "\t" || character == "\r" || character == "\n" || character == "\r\n"
    }

    private mutating func queueBreak() {
        pendingSpaceTags = nil
        if !spans.isEmpty { pendingBreaks += 1 }
    }

    private mutating func appendSpan(_ text: String, tags: [HTMLTag]) {
        if let href = tags.last(where: { $0.name == "a" })?.attributes["href"],
           let url = URL(string: href, relativeTo: baseURL)?.absoluteURL, !href.isEmpty {
            if case .link(let previous, let previousURL) = spans.last, previousURL == url {
                spans[spans.count - 1] = .link(text: previous + text, url: url)
            } else {
                spans.append(.link(text: text, url: url))
            }
            return
        }
        switch tags.last?.name {
        case "code":
            if case .code(let previous) = spans.last {
                spans[spans.count - 1] = .code(previous + text)
            } else {
                spans.append(.code(text))
            }
        case "em", "i":
            if case .emphasis(let previous) = spans.last {
                spans[spans.count - 1] = .emphasis(previous + text)
            } else {
                spans.append(.emphasis(text))
            }
        case "strong", "b":
            if case .strong(let previous) = spans.last {
                spans[spans.count - 1] = .strong(previous + text)
            } else {
                spans.append(.strong(text))
            }
        default:
            if case .text(let previous) = spans.last {
                spans[spans.count - 1] = .text(previous + text)
            } else {
                spans.append(.text(text))
            }
        }
    }

    private mutating func flush() {
        pendingSpaceTags = nil
        pendingBreaks = 0
        sawParagraph = false
        defer { spans.removeAll(keepingCapacity: true) }
        guard !spans.isEmpty else { return }
        if spans.count == 1, case .text(let value) = spans[0], value.allSatisfy(\.isWhitespace) { return }
        if let item {
            blocks.append(.listItem(ordered: item.ordered, index: item.index, spans: spans))
        } else if quoteDepth > 0 {
            blocks.append(.blockquote(spans))
        } else {
            blocks.append(.paragraph(spans))
        }
    }
}
