import LoopstersDomain
import SwiftUI

@MainActor @Observable
final class FeedViewModel {
    struct FeedQuery: Hashable {
        let kind: FeedKind
        let tag: String?
        let domain: String?

        init(kind: FeedKind = .hottest, tag: String? = nil, domain: String? = nil) {
            self.kind = kind
            self.domain = domain
            self.tag = domain == nil ? tag : nil
        }
    }

    private struct CachedPage {
        let stories: [Story]
        let hasMore: Bool
        let expires: ContinuousClock.Instant
    }

    var query = FeedQuery() {
        didSet {
            guard query != oldValue else { return }
            generation = UUID()
            isLoading = false
            error = nil
            failedPage = nil
            loadedQuery = nil
            fetched = []
            nextPage = nil
            if let cached = cache[Self.cacheKey(for: query)], cached.expires > .now {
                fetched = cached.stories
                loadedQuery = query
                nextPage = cached.hasMore && !stories.isEmpty ? 2 : nil
            }
        }
    }
    @ObservationIgnored private var cache: [FeedQuery: CachedPage] = [:]
    private(set) var nextPage: Int?
    private(set) var error: String?
    private(set) var isLoading = false
    private var failedPage: Int?
    private var fetched: [Story] = []
    private var generation = UUID()
    private var loadedQuery: FeedQuery?
    let container: AppContainer

    private static func cacheKey(for query: FeedQuery) -> FeedQuery {
        query.tag == nil && query.domain == nil ? query : FeedQuery(tag: query.tag, domain: query.domain)
    }

    init(container: AppContainer) { self.container = container }

    var stories: [Story] {
        let source = query.kind == .saved ? container.savedStories : (query == loadedQuery ? fetched : [])
        return container.visibleStories(source, includeMutedDomains: query.kind == .saved || query.domain != nil,
                                        includeMutedTags: query.kind == .saved || query.tag != nil)
    }

    func selectTag(_ tag: String?) {
        query = FeedQuery(kind: query.kind == .saved ? .hottest : query.kind, tag: tag)
    }

    func selectDomain(_ domain: String?) {
        query = FeedQuery(kind: query.kind == .saved ? .hottest : query.kind, domain: domain)
    }

    func loadIfNeeded() async {
        guard loadedQuery != query, error == nil else { return }
        await refresh()
    }

    func refresh() async {
        generation = UUID()
        if loadedQuery != query { fetched = [] }
        nextPage = nil
        failedPage = nil
        error = nil
        isLoading = false
        guard query.kind != .saved else { loadedQuery = query; return }
        await load(page: 1)
    }

    func retry() async {
        guard !isLoading else { return }
        if let failedPage, failedPage > 1, loadedQuery == query {
            await load(page: failedPage)
        } else {
            await refresh()
        }
    }

    func loadMoreIfNeeded() async {
        guard !isLoading, let nextPage, loadedQuery == query else { return }
        guard !stories.isEmpty else { self.nextPage = nil; return }
        await load(page: nextPage)
    }

    private func load(page: Int) async {
        let token = generation
        let requested = query
        isLoading = true
        error = nil
        defer { if generation == token { isLoading = false } }
        do {
            let requestedAt = ContinuousClock.now
            let results: [Story]
            if let domain = requested.domain {
                results = try await container.apiClient.fetchDomainFeed(domain: domain, page: page)
            } else if let tag = requested.tag {
                results = try await container.apiClient.fetchTagFeed(tag: tag, page: page)
            } else {
                results = try await container.apiClient.fetchFeed(requested.kind, page: page)
            }
            try Task.checkCancellation()
            guard generation == token, requested == query else { return }
            container.acceptScores(for: results, requestedAt: requestedAt)
            loadedQuery = requested
            failedPage = nil
            if page == 1 { fetched = [] }
            var known = Set(fetched.map(\.id))
            let fresh = results.filter { known.insert($0.id).inserted }
            fetched.append(contentsOf: fresh)
            let hasMore = results.count >= 25 && !fresh.isEmpty
            nextPage = hasMore && !stories.isEmpty ? page + 1 : nil
            if page == 1 {
                let now = ContinuousClock.now
                cache = cache.filter { $0.value.expires > now }
                cache[Self.cacheKey(for: requested)] = CachedPage(stories: fetched, hasMore: hasMore, expires: now.advanced(by: .seconds(60)))
            }
        } catch {
            guard !Task.isCancelled, generation == token, requested == query else { return }
            self.error = error.localizedDescription
            self.failedPage = page
        }
    }
}
