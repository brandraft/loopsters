import Foundation
import LoopstersDomain

enum SearchStoryParser {
    private struct Result {
        let id: String
        var title = ""
        var link: URL?
        var domain: String?
        var tags: [String] = []
        var author = ""
        var score = 0
        var comments = 0
        var date: Date?

        func story(baseURL: URL) -> Story {
            let discussion = URL(string: "/s/" + id, relativeTo: baseURL)!.absoluteURL
            let isDiscussion = link?.host() == discussion.host() &&
                link?.pathComponents.prefix(3) == discussion.pathComponents.prefix(3)
            return Story(shortID: id, title: title, url: isDiscussion ? nil : link, commentsURL: discussion,
                         score: score, commentCount: comments, createdAt: date ?? .now, submitter: author,
                         tags: tags, listedDomain: domain)
        }
    }

    static func parse(_ html: String, baseURL: URL) -> [Story] {
        var stories: [Story] = []
        var result: Result?
        var listDepth = 0
        var anchor: HTMLTag?
        var label = ""
        var commentsSpanDepth = 0
        scanHTML(html[...], text: { raw in
            if anchor != nil { label += decodeEntities(raw) }
        }, tag: { tag in
            let attributes = tag.attributes
            if tag.name == "li" {
                if !tag.closing, let id = attributes["data-shortid"], attributes["id"] == "story_" + id,
                   !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                    result = Result(id: id)
                    listDepth = 1
                    commentsSpanDepth = 0
                    anchor = nil
                } else if let current = result {
                    listDepth += tag.closing ? -1 : 1
                    if listDepth == 0 {
                        if !current.title.isEmpty { stories.append(current.story(baseURL: baseURL)) }
                        result = nil
                    }
                }
                return
            }
            guard result != nil else { return }
            if tag.name == "time", !tag.closing {
                let value = attributes["datetime"] ?? ""
                result?.date = (try? Date.ISO8601FormatStyle().parse(value))
                    ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
                    ?? attributes["data-at-unix"].flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
            }
            if tag.name == "span" {
                if commentsSpanDepth > 0 { commentsSpanDepth += tag.closing ? -1 : 1 }
                else if !tag.closing, tag.hasClass("comments_label") { commentsSpanDepth = 1 }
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
            if link.hasClass("u-url"), result?.title.isEmpty == true {
                result?.title = text
                if let href = link.attributes["href"], !href.isEmpty,
                   let url = URL(string: href, relativeTo: baseURL)?.absoluteURL,
                   ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                    result?.link = url
                }
            } else if link.hasClass("upvoter") {
                result?.score = Int(text) ?? 0
            } else if link.hasClass("tag") {
                result?.tags.append(text)
            } else if link.hasClass("domain"), !text.isEmpty {
                let host = text.split(separator: "/", maxSplits: 1).first.map(String.init) ?? ""
                if !host.isEmpty { result?.domain = host }
            } else if link.hasClass("u-author") {
                result?.author = text
            } else if commentsSpanDepth > 0 || link.hasClass("comments_label") {
                result?.comments = Int(text.prefix(while: \.isNumber)) ?? 0
            }
        })
        return stories
    }
}

private extension HTMLTag {
    func hasClass(_ name: Substring) -> Bool {
        attributes["class"]?.split(whereSeparator: \.isWhitespace).contains(name) == true
    }
}
