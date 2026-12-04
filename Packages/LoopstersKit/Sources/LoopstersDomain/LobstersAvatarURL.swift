import Foundation

public enum LobstersAvatarURL {
    private static let origin = URL(string: "https://lobste.rs")!

    public static func url(for username: String) -> URL? {
        guard !username.isEmpty, username.unicodeScalars.allSatisfy(isAllowedUsernameScalar) else { return nil }
        return origin.appending(path: "avatars").appendingPathComponent(username + "-100.png")
    }

    public static func firstPartyURL(_ candidate: URL?) -> URL? {
        guard let candidate, let resolved = URL(string: candidate.relativeString, relativeTo: origin)?.absoluteURL,
              resolved.scheme?.lowercased() == "https", resolved.host(percentEncoded: false)?.lowercased() == "lobste.rs",
              resolved.port == nil || resolved.port == 443, resolved.user == nil, resolved.password == nil,
              resolved.query == nil, resolved.fragment == nil else { return nil }
        let path = resolved.standardized.path
        guard path.hasPrefix("/avatars/"), path.count > "/avatars/".count else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lobste.rs"
        components.path = path
        return components.url
    }

    private static func isAllowedUsernameScalar(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 48...57, 65...90, 97...122, 45, 95: true
        default: false
        }
    }
}
