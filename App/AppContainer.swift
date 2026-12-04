import Combine
import LoopstersDesign
import LoopstersData
import LoopstersDomain
import SwiftUI

@MainActor @Observable
final class AppContainer {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    static let userAgent = "loopsters/\(AppContainer.version) (iOS; +https://github.com/brandraft/loopsters)"

    private let sessionClient: any (LobstersAuthProtocol & LobstersActionsProtocol) = LobstersSessionClient(userAgent: AppContainer.userAgent)
    let apiClient: any LobstersServiceProtocol = LobstersAPIClient(
        session: .shared, baseURL: URL(string: "https://lobste.rs")!, userAgent: AppContainer.userAgent
    )
    let htmlParser: any CommentHTMLParsing = CommentHTMLParser()
    let bookmarksStore: any BookmarksStoreProtocol = UserDefaultsBookmarksStore()
    let readStateStore: any ReadStateStoreProtocol = UserDefaultsReadStateStore()
    let settingsStore: any SettingsStoreProtocol = UserDefaultsSettingsStore()

    var colorPalette = ColorPalette.paper {
        didSet { persist { [colorPalette] in await $0.setColorPalette(colorPalette) } }
    }
    var accentPalette = AccentPalette.monochrome {
        didSet { persist { [accentPalette] in await $0.setAccentPalette(accentPalette) } }
    }
    var fontFamily = ReadingFontFamily.serif {
        didSet { persist { [fontFamily] in await $0.setFontFamily(fontFamily) } }
    }
    var textSize = ReadingTextSize.standard {
        didSet { persist { [textSize] in await $0.setTextSize(textSize) } }
    }
    var storyTapAction = StoryTapAction.comments {
        didSet { persist { [storyTapAction] in await $0.setStoryTapAction(storyTapAction) } }
    }
    var appearance = AppAppearance.system { didSet { persist { [appearance] in await $0.setAppearance(appearance) } } }
    var dimReadStories = true { didSet { persist { [dimReadStories] in await $0.setDimReadStories(dimReadStories) } } }
    var showSiteIcons = true { didSet { persist { [showSiteIcons] in await $0.setShowSiteIcons(showSiteIcons) } } }
    var hasCompletedWelcome = false { didSet { persist { [hasCompletedWelcome] in await $0.setHasCompletedWelcome(hasCompletedWelcome) } } }
    var pinnedTags: [String] = [] { didSet { persist { [pinnedTags] in await $0.setPinnedTags(pinnedTags) } } }
    var mutedTags: [String] = [] { didSet { persist { [mutedTags] in await $0.setMutedTags(mutedTags) } } }
    private(set) var authSession: AuthSession?
    private(set) var openInReaderMode = false
    private(set) var iCloudSyncEnabled = false
    private(set) var mutedDomains: [String] = []
    private(set) var mutedUsers: [String] = []
    private struct VoteScore {
        let score: Int
        let updated: ContinuousClock.Instant
    }
    private var storyVoteScores: [String: VoteScore] = [:]
    private var commentVoteScores: [String: VoteScore] = [:]
    private(set) var upvotedStoryIDs: Set<String> = []
    private(set) var upvotedCommentIDs: Set<String> = []
    private(set) var hiddenStoryIDs: Set<String> = []
    var pendingDeepLink: DeepLink?
    @ObservationIgnored private var activeVotes: Set<String> = []
    private(set) var isReady = false
    private(set) var readIDs: Set<String> = []
    private(set) var savedStories: [Story] = []
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?

    @ObservationIgnored private var cloudObserver: AnyCancellable?
    @ObservationIgnored private var preferenceRevision: UInt = 0
    @ObservationIgnored private var applyingCloudSettings = false

    var theme: LoopstersTheme {
        LoopstersTheme(colorPalette: colorPalette, accentPalette: accentPalette, fontFamily: fontFamily, textSize: textSize)
    }

    var scheme: ColorScheme? {
        switch appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    func load() async {
        guard !isReady, !isRestoring else { return }
        isRestoring = true
        defer { isRestoring = false }
        cloudObserver = NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor in await self?.reloadCloudSettings() }
            }
        authSession = await sessionClient.currentSession()
        openInReaderMode = await settingsStore.openInReaderMode()
        iCloudSyncEnabled = await settingsStore.iCloudSyncEnabled()
        mutedDomains = await settingsStore.mutedDomains()
        mutedUsers = await settingsStore.mutedUsers()
        colorPalette = await settingsStore.colorPalette()
        accentPalette = await settingsStore.accentPalette()
        fontFamily = await settingsStore.fontFamily()
        textSize = await settingsStore.textSize()
        storyTapAction = await settingsStore.storyTapAction()
        appearance = await settingsStore.appearance()
        dimReadStories = await settingsStore.dimReadStories()
        showSiteIcons = await settingsStore.showSiteIcons()
        hasCompletedWelcome = await settingsStore.hasCompletedWelcome()
        pinnedTags = await settingsStore.pinnedTags()
        mutedTags = await settingsStore.mutedTags()
        readIDs = await readStateStore.readStoryIDs()
        savedStories = await bookmarksStore.allBookmarks()
        isReady = true
        await reloadCloudSettings()
    }

    private func reloadCloudSettings() async {
        guard isReady, iCloudSyncEnabled, let store = settingsStore as? UserDefaultsSettingsStore else { return }
        let revision = preferenceRevision
        await pendingWrite?.value
        await store.reloadFromCloud()
        let reader = await store.openInReaderMode()
        let domains = await store.mutedDomains()
        let users = await store.mutedUsers()
        let colorPalette = await store.colorPalette()
        let accentPalette = await store.accentPalette()
        let fontFamily = await store.fontFamily()
        let textSize = await store.textSize()
        let storyTapAction = await store.storyTapAction()
        let theme = await store.appearance()
        let dim = await store.dimReadStories()
        let icons = await store.showSiteIcons()
        let pinned = await store.pinnedTags()
        let muted = await store.mutedTags()
        guard revision == preferenceRevision else {
            if iCloudSyncEnabled { await reloadCloudSettings() }
            return
        }
        applyingCloudSettings = true
        defer { applyingCloudSettings = false }
        openInReaderMode = reader
        mutedDomains = domains
        mutedUsers = users
        self.colorPalette = colorPalette
        self.accentPalette = accentPalette
        self.fontFamily = fontFamily
        self.textSize = textSize
        self.storyTapAction = storyTapAction
        appearance = theme
        dimReadStories = dim
        showSiteIcons = icons
        pinnedTags = pinned
        mutedTags = muted
    }

    private func persist(_ operation: @escaping @Sendable (any SettingsStoreProtocol) async -> Void) {
        guard isReady, !applyingCloudSettings else { return }
        preferenceRevision &+= 1
        let previous = pendingWrite
        pendingWrite = Task { [settingsStore] in
            await previous?.value
            await operation(settingsStore)
        }
    }

    func visibleStories(_ source: [Story], includeMutedDomains: Bool = false, includeMutedTags: Bool = false) -> [Story] {
        let muted = Set(mutedTags)
        let domains = Set(mutedDomains.map { $0.lowercased().trimmingPrefix("www.") })
        let users = Set(mutedUsers.map { $0.lowercased() })
        return source.filter { story in
            !self.hiddenStoryIDs.contains(story.id) &&
            !users.contains(story.submitter.lowercased()) &&
            (includeMutedDomains || !domains.contains((story.displayDomain ?? "").lowercased().trimmingPrefix("www."))) &&
            (includeMutedTags || muted.isDisjoint(with: story.tags))
        }
    }

    func markRead(_ id: String) async {
        guard readIDs.insert(id).inserted else { return }
        await readStateStore.markRead(id)
    }

    func toggleBookmark(_ story: Story) async {
        _ = await bookmarksStore.toggleBookmark(story)
        Haptics.light()
        savedStories = await bookmarksStore.allBookmarks()
    }

    func signIn(username: String, password: String) async throws {
        authSession = try await sessionClient.signIn(username: username, password: password)
    }

    func signOut() async {
        await sessionClient.signOut()
        clearSession()
    }

    private func clearSession() {
        authSession = nil
        upvotedStoryIDs.removeAll()
        upvotedCommentIDs.removeAll()
        storyVoteScores.removeAll()
        commentVoteScores.removeAll()
        hiddenStoryIDs.removeAll()
    }

    func setOpenInReaderMode(_ value: Bool) {
        openInReaderMode = value
        persist { await $0.setOpenInReaderMode(value) }
    }

    func setICloudSyncEnabled(_ value: Bool) {
        let wasEnabled = iCloudSyncEnabled
        iCloudSyncEnabled = value
        persist { store in
            await store.setICloudSyncEnabled(value)
            // The store already pushes local edits on the disabled-to-enabled transition.
            if value && wasEnabled, let defaultsStore = store as? UserDefaultsSettingsStore {
                await defaultsStore.pushLocalToCloudIfEnabled()
            }
        }
    }

    func setMutedDomains(_ domains: [String]) {
        mutedDomains = domains
        persist { await $0.setMutedDomains(domains) }
    }

    func setMutedUsers(_ users: [String]) {
        mutedUsers = users
        persist { await $0.setMutedUsers(users) }
    }

    func toggleMuteUser(_ username: String) {
        let name = username.lowercased()
        if mutedUsers.contains(where: { $0.lowercased() == name }) {
            setMutedUsers(mutedUsers.filter { $0.lowercased() != name })
        } else {
            setMutedUsers(mutedUsers + [name])
        }
    }

    private func authenticated(_ action: @MainActor () async throws -> Void) async throws {
        guard let session = authSession else { throw LobstersError.unauthenticated }
        do {
            try await action()
        } catch LobstersError.unauthenticated {
            if session == authSession { clearSession() }
            throw LobstersError.unauthenticated
        }
    }

    func submitComment(storyShortID: String, parentCommentShortID: String?, body: String) async throws {
        try await authenticated {
            try await sessionClient.submitComment(storyShortID: storyShortID, parentCommentShortID: parentCommentShortID, body: body)
        }
    }

    func score(for story: Story) -> Int { storyVoteScores[story.id]?.score ?? story.score }
    func score(for comment: Comment) -> Int { commentVoteScores[comment.id]?.score ?? comment.score }

    // A request started before a vote may still return the pre-vote score.
    func acceptScores(for stories: [Story], requestedAt: ContinuousClock.Instant) {
        for story in stories {
            if let previous = storyVoteScores[story.id], requestedAt > previous.updated {
                storyVoteScores[story.id] = VoteScore(score: story.score, updated: requestedAt)
            }
            for comment in story.comments {
                if let previous = commentVoteScores[comment.id], requestedAt > previous.updated {
                    commentVoteScores[comment.id] = VoteScore(score: comment.score, updated: requestedAt)
                }
            }
        }
    }

    func toggleStoryVote(_ story: Story) async throws {
        let id = story.id
        guard let session = authSession else { throw LobstersError.unauthenticated }
        let key = "story/" + id
        guard activeVotes.insert(key).inserted else { return }
        defer { activeVotes.remove(key) }
        let baseScore = score(for: story)
        if upvotedStoryIDs.contains(id) {
            try await authenticated { try await sessionClient.unvoteStory(shortID: id) }
            if session == authSession {
                upvotedStoryIDs.remove(id)
                storyVoteScores[id] = VoteScore(score: baseScore - 1, updated: .now)
            }
        } else {
            try await authenticated { try await sessionClient.upvoteStory(shortID: id) }
            if session == authSession {
                upvotedStoryIDs.insert(id)
                storyVoteScores[id] = VoteScore(score: baseScore + 1, updated: .now)
            }
        }
        if session == authSession { Haptics.light() }
    }

    func hideStory(_ id: String) async throws {
        guard let session = authSession else { throw LobstersError.unauthenticated }
        try await authenticated { try await sessionClient.hideStory(shortID: id) }
        if session == authSession { hiddenStoryIDs.insert(id) }
    }

    func toggleCommentVote(_ comment: Comment) async throws {
        let id = comment.id
        guard let session = authSession else { throw LobstersError.unauthenticated }
        let key = "comment/" + id
        guard activeVotes.insert(key).inserted else { return }
        defer { activeVotes.remove(key) }
        let baseScore = score(for: comment)
        if upvotedCommentIDs.contains(id) {
            try await authenticated { try await sessionClient.unvoteComment(shortID: id) }
            if session == authSession {
                upvotedCommentIDs.remove(id)
                commentVoteScores[id] = VoteScore(score: baseScore - 1, updated: .now)
            }
        } else {
            try await authenticated { try await sessionClient.upvoteComment(shortID: id) }
            if session == authSession {
                upvotedCommentIDs.insert(id)
                commentVoteScores[id] = VoteScore(score: baseScore + 1, updated: .now)
            }
        }
        if session == authSession { Haptics.light() }
    }

    func handleDeepLink(_ url: URL) {
        if let link = LobstersDeepLinkParser.parse(url) { pendingDeepLink = link }
    }
}
