import Foundation

package func validatedSegment(_ value: String) throws -> String {
    guard !value.isEmpty, value != ".", value != "..",
          value.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "-_.~+".unicodeScalars.contains($0) })
    else { throw LobstersError.invalidURL }
    return value
}

public enum LobstersDeepLinkParser {
    public static func parse(_ url: URL) -> DeepLink? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = parts.host?.lowercased(), parts.user == nil, parts.password == nil,
              parts.port == nil, parts.percentEncodedPath.hasPrefix("/") else { return nil }

        var path = parts.percentEncodedPath.dropFirst()
        if path.last == "/" { path = path.dropLast() }
        let raw = path.split(separator: "/", omittingEmptySubsequences: false)
        var segments: [String] = []
        for segment in raw {
            guard let decoded = segment.removingPercentEncoding,
                  (try? validatedSegment(decoded)) != nil else { return nil }
            segments.append(decoded)
        }
        switch parts.scheme?.lowercased() {
        case "loopsters":
            guard segments.count == 1 else { return nil }
            segments.insert(host, at: 0)
        case "http", "https":
            guard host == "lobste.rs" || host == "www.lobste.rs" else { return nil }
            if segments.count == 1, segments[0].hasPrefix("~"),
               let user = try? validatedSegment(String(segments[0].dropFirst())) {
                return .user(username: user)
            }
            if segments.count == 3, segments[0] == "s" { segments.removeLast() }
            guard segments.first != "u" else { return nil }
        default: return nil
        }
        guard segments.count == 2 else { return nil }
        switch segments[0] {
        case "s": return .story(shortID: segments[1])
        case "t": return .tag(segments[1])
        case "u": return .user(username: segments[1])
        default: return nil
        }
    }

    public static func appURL(for link: DeepLink) -> URL? {
        let route: String
        let value: String
        switch link {
        case .story(let id): (route, value) = ("s", id)
        case .tag(let tag): (route, value) = ("t", tag)
        case .user(let username): (route, value) = ("u", username)
        }
        guard (try? validatedSegment(value)) != nil,
              let encoded = value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~")))
        else { return nil }
        return URL(string: "loopsters://\(route)/\(encoded)")
    }
}
