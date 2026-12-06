import Foundation

public protocol LobstersServiceProtocol: Sendable {
    func fetchFeed(_ kind: FeedKind, page: Int) async throws -> [Story]
    func fetchTagFeed(tag: String, page: Int) async throws -> [Story]
    func fetchDomainFeed(domain: String, page: Int) async throws -> [Story]
    func searchComments(query: String, order: SearchOrder, page: Int) async throws -> [SearchComment]
    func searchStories(query: String, order: SearchOrder, page: Int) async throws -> [Story]
    func fetchStory(shortID: String) async throws -> Story
    func fetchUser(username: String) async throws -> LobstersUser
}

public protocol CommentHTMLParsing: Sendable {
    func parse(_ html: String) -> [CommentBlock]
}

public protocol BookmarksStoreProtocol: Sendable {
    func allBookmarks() async -> [Story]
    func isBookmarked(_ shortID: String) async -> Bool
    @discardableResult
    func toggleBookmark(_ story: Story) async -> Bool
}

public protocol ReadStateStoreProtocol: Sendable {
    func readStoryIDs() async -> Set<String>
    func markRead(_ shortID: String) async
}

public protocol SettingsStoreProtocol: Sendable {
    func colorPalette() async -> ColorPalette
    func setColorPalette(_ value: ColorPalette) async
    func accentPalette() async -> AccentPalette
    func setAccentPalette(_ value: AccentPalette) async
    func fontFamily() async -> ReadingFontFamily
    func setFontFamily(_ value: ReadingFontFamily) async
    func textSize() async -> ReadingTextSize
    func setTextSize(_ value: ReadingTextSize) async
    func storyTapAction() async -> StoryTapAction
    func setStoryTapAction(_ value: StoryTapAction) async
    func appearance() async -> AppAppearance
    func setAppearance(_ appearance: AppAppearance) async
    func dimReadStories() async -> Bool
    func setDimReadStories(_ value: Bool) async
    func showSiteIcons() async -> Bool
    func setShowSiteIcons(_ value: Bool) async
    func openInReaderMode() async -> Bool
    func setOpenInReaderMode(_ value: Bool) async
    func iCloudSyncEnabled() async -> Bool
    func setICloudSyncEnabled(_ value: Bool) async
    func hasCompletedWelcome() async -> Bool
    func setHasCompletedWelcome(_ value: Bool) async
    func pinnedTags() async -> [String]
    func setPinnedTags(_ tags: [String]) async
    func mutedTags() async -> [String]
    func setMutedTags(_ tags: [String]) async
    func mutedDomains() async -> [String]
    func setMutedDomains(_ domains: [String]) async
    func mutedUsers() async -> [String]
    func setMutedUsers(_ users: [String]) async
}

public protocol LobstersAuthProtocol: Sendable {
    func currentSession() async -> AuthSession?
    func signIn(username: String, password: String) async throws -> AuthSession
    func signOut() async
}

public protocol LobstersActionsProtocol: Sendable {
    func upvoteStory(shortID: String) async throws
    func unvoteStory(shortID: String) async throws
    func hideStory(shortID: String) async throws
    func upvoteComment(shortID: String) async throws
    func unvoteComment(shortID: String) async throws
    func submitComment(storyShortID: String, parentCommentShortID: String?, body: String) async throws
}
