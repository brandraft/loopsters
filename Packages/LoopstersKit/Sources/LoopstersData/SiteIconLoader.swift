import CryptoKit
import Foundation
import ImageIO
import LoopstersDomain
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct SiteIconLoader: Sendable {
    public static let shared = SiteIconLoader()
    private static let blockedSuffixes = [".local", ".localhost", ".internal", ".home.arpa", ".lan", ".home", ".corp", ".localdomain"]
    private let cache: ImageDataCache

    public init(configuration: URLSessionConfiguration = .ephemeral, directory: URL = URL.cachesDirectory.appending(path: "SiteIcons")) {
        cache = ImageDataCache(configuration: configuration, directory: directory)
    }

    public func image(for storyURL: URL?) async -> Data? {
        guard let base = Self.normalizedPublicOrigin(for: storyURL) else { return nil }
        let candidates = ["apple-touch-icon.png", "favicon.ico"].map { base.appendingPathComponent($0) }
        return await cache.image(key: base, candidates: candidates)
    }

    private static func normalizedPublicOrigin(for storyURL: URL?) -> URL? {
        guard let url = storyURL, url.scheme?.lowercased() == "https",
              url.port == nil || url.port == 443,
              let rawHost = url.host(percentEncoded: false)?.lowercased(), !rawHost.isEmpty else { return nil }
        let trimmed = rawHost.hasSuffix(".") ? String(rawHost.dropLast()) : rawHost
        guard !trimmed.isEmpty, trimmed.contains("."), trimmed != "localhost",
              !blockedSuffixes.contains(where: { trimmed.hasSuffix($0) }),
              !isIPAddress(trimmed) else { return nil }
        var origin = URLComponents()
        origin.scheme = "https"
        origin.host = trimmed
        return origin.url
    }

    private static func isIPAddress(_ host: String) -> Bool {
        let bare = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
        var ipv4 = in_addr()
        var ipv6 = in6_addr()
        return bare.withCString { cString in
            inet_pton(AF_INET, cString, &ipv4) == 1 || inet_pton(AF_INET6, cString, &ipv6) == 1
        }
    }
}

public struct AvatarLoader: Sendable {
    public static let shared = AvatarLoader()
    private let cache = ImageDataCache(configuration: .ephemeral, directory: URL.cachesDirectory.appending(path: "Avatars"))

    public func image(for url: URL?) async -> Data? {
        guard let url = LobstersAvatarURL.firstPartyURL(url) else { return nil }
        return await cache.image(key: url, candidates: [url])
    }
}

private final class RejectImageRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private enum FetchOutcome: Sendable {
    case data(Data)
    case definitiveMiss
    case transientFailure
}

private actor ImageDataCache {
    private static let byteLimit = 512 * 1024
    private static let missTTL: TimeInterval = 600
    private static let maxMissCount = 512
    private let directory: URL
    private let session: URLSession
    private let hits = NSCache<NSURL, NSData>()
    private var misses: [URL: Date] = [:]
    private var pending: [URL: Task<FetchOutcome, Never>] = [:]

    init(configuration: URLSessionConfiguration, directory: URL) {
        self.directory = directory
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 6
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: RejectImageRedirects(), delegateQueue: nil)
        hits.totalCostLimit = 8 * 1024 * 1024
    }

    deinit {
        session.invalidateAndCancel()
    }

    func image(key: URL, candidates: [URL]) async -> Data? {
        if let hit = hits.object(forKey: key as NSURL) { return hit as Data }
        let now = Date()
        if let recordedAt = misses[key] {
            if now.timeIntervalSince(recordedAt) < Self.missTTL { return nil }
            misses[key] = nil
        }
        if let task = pending[key] {
            if case .data(let data) = await task.value { return data }
            return nil
        }

        let directory = self.directory
        let session = self.session
        let task = Task {
            let (outcome, writtenFile) = await Self.load(key: key, candidates: candidates, directory: directory, session: session)
            if let writtenFile { self.trimDiskCache(keeping: writtenFile) }
            return outcome
        }
        pending[key] = task
        let outcome = await task.value
        pending[key] = nil
        switch outcome {
        case .data(let data):
            hits.setObject(data as NSData, forKey: key as NSURL, cost: data.count)
            misses[key] = nil
            return data
        case .definitiveMiss:
            recordMiss(key, at: Date())
            return nil
        case .transientFailure:
            return nil
        }
    }

    private func recordMiss(_ key: URL, at now: Date) {
        misses[key] = now
        guard misses.count > Self.maxMissCount else { return }
        misses = misses.filter { now.timeIntervalSince($0.value) < Self.missTTL }
        while misses.count > Self.maxMissCount, let oldest = misses.min(by: { $0.value < $1.value })?.key {
            misses[oldest] = nil
        }
    }

    private nonisolated static func load(
        key: URL,
        candidates: [URL],
        directory: URL,
        session: URLSession
    ) async -> (FetchOutcome, URL?) {
        let digest = SHA256.hash(data: Data(key.absoluteString.utf8))
        let file = directory.appending(path: digest.map { String(format: "%02x", $0) }.joined())
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe), valid(data) { return (.data(data), nil) }
        var sawTransientFailure = false
        for url in candidates {
            switch await fetch(url, session: session) {
            case .data(let data):
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
                return (.data(data), file)
            case .transientFailure:
                sawTransientFailure = true
            case .definitiveMiss:
                continue
            }
        }
        return (sawTransientFailure ? .transientFailure : .definitiveMiss, nil)
    }

    private func trimDiskCache(keeping file: URL) {
        guard let entries = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [],
                                                                         options: .skipsHiddenFiles) else { return }
        let files = entries.filter {
            let name = $0.lastPathComponent
            return name.count == 64 && name.allSatisfy(\.isHexDigit)
        }
        guard files.count > 250 else { return }
        let keepName = file.lastPathComponent
        // Evict by directory order to keep the cache bounded without reading file-timestamp APIs.
        for victim in files.lazy.filter({ $0.lastPathComponent != keepName }).prefix(files.count - 250) {
            try? FileManager.default.removeItem(at: victim)
        }
    }

    private nonisolated static func fetch(_ url: URL, session: URLSession) async -> FetchOutcome {
        do {
            let (bytes, response) = try await session.bytes(from: url)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { return .transientFailure }
            if (500..<600).contains(http.statusCode) { return .transientFailure }
            guard (200..<300).contains(http.statusCode) else { return .definitiveMiss }
            guard http.expectedContentLength <= Self.byteLimit else { return .definitiveMiss }
            var data = Data()
            for try await byte in bytes {
                guard data.count < Self.byteLimit else { return .definitiveMiss }
                data.append(byte)
            }
            return valid(data) ? .data(data) : .definitiveMiss
        } catch {
            return .transientFailure
        }
    }

    private nonisolated static func valid(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count <= Self.byteLimit,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, (1...2048).contains(width),
              let height = properties[kCGImagePropertyPixelHeight] as? Int, (1...2048).contains(height) else { return false }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 128
        ] as CFDictionary) != nil
    }
}
