import Foundation
import LoopstersDomain

enum SearchCommentParser {
    private struct Result {
        let id: String
        var storyID = ""
        var title = ""
        var author = ""
        var score: Int?
        var date: Date?
        var snippet = ""
    }

    private static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    private static func sameHostPath(for href: String, baseURL: URL) -> String? {
        if href.hasPrefix("/") { return href }
        guard let url = URL(string: href),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host()?.lowercased(),
              let baseHost = baseURL.host()?.lowercased(),
              host == baseHost else { return nil }
        return url.path
    }

    static func parse(_ html: String, baseURL: URL) -> [SearchComment] {
        let parser = CommentHTMLParser(baseURL: baseURL)
        var hits: [SearchComment] = []
        var result: Result?
        var depth = 0
        var bylineDepth: Int?
        var bodyDepth: Int?
        var bodyStart: String.Index?
        var anchor: HTMLTag?
        var label = ""

        scanHTML(html[...], text: { raw in
            if anchor != nil { label += decodeEntities(raw) }
        }, tag: { tag in
            let attributes = tag.attributes
            if tag.name == "div", !tag.closing, tag.hasClass("comment") {
                result = nil
                if let id = attributes["data-shortid"], validID(id), attributes["id"] == "c_" + id {
                    result = Result(id: id)
                }
                depth = 1
                bylineDepth = nil
                bodyDepth = nil
                bodyStart = nil
                anchor = nil
                return
            }
            guard result != nil else { return }
            if tag.name == "div" {
                if tag.closing {
                    if bodyDepth == depth {
                        if let start = bodyStart, start <= tag.sourceRange.lowerBound {
                            let blocks = parser.parse(String(html[start..<tag.sourceRange.lowerBound]))
                            result?.snippet = blocks.map(\.plainText).joined(separator: "\n\n")
                        }
                        bodyDepth = nil
                        bodyStart = nil
                    }
                    if bylineDepth == depth { bylineDepth = nil }
                    depth -= 1
                    if depth == 0, let current = result {
                        if !current.storyID.isEmpty, !current.title.isEmpty, !current.author.isEmpty,
                           !current.snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            hits.append(SearchComment(shortID: current.id, storyShortID: current.storyID,
                                storyTitle: current.title, author: current.author, score: current.score,
                                createdAt: current.date, snippet: current.snippet,
                                commentsURL: baseURL.appendingPathComponent("c").appendingPathComponent(current.id)))
                        }
                        result = nil
                    }
                } else {
                    depth += 1
                    if bylineDepth == nil, tag.hasClass("byline") { bylineDepth = depth }
                    if bodyDepth == nil, tag.hasClass("comment_text") {
                        bodyDepth = depth
                        bodyStart = tag.sourceRange.upperBound
                    }
                }
                return
            }
            guard bodyDepth == nil else { return }
            if tag.name == "time", !tag.closing, bylineDepth != nil {
                if let unix = attributes["data-at-unix"].flatMap(Int.init) {
                    result?.date = Date(timeIntervalSince1970: Double(unix))
                } else if let date = attributes["datetime"] {
                    result?.date = (try? Date.ISO8601FormatStyle().parse(date))
                        ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(date))
                }
            }
            guard tag.name == "a" else { return }
            if !tag.closing {
                anchor = tag
                label = ""
                return
            }
            guard let link = anchor else { return }
            anchor = nil
            let text = label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if link.hasClass("upvoter") {
                result?.score = Int(text) ?? link.attributes["title"].flatMap(Int.init)
            } else if bylineDepth != nil, !text.isEmpty, let href = link.attributes["href"],
                      let path = sameHostPath(for: href, baseURL: baseURL) {
                if path.hasPrefix("/~"), result?.author.isEmpty == true { result?.author = text }
                if path.hasPrefix("/s/"), result?.storyID.isEmpty == true {
                    let id = String(path.dropFirst(3).prefix { $0 != "/" && $0 != "?" && $0 != "#" })
                    if validID(id) {
                        result?.storyID = id
                        result?.title = text
                    }
                }
            }
        })
        return hits
    }
}
