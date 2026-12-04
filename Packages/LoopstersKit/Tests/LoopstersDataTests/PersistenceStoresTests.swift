import Foundation
@testable import LoopstersData
import LoopstersDomain
import Testing
import Synchronization

private func bookmark(_ id: String) -> Story {
    Story(shortID: id, title: "Story \(id)", url: nil, commentsURL: URL(string: "https://lobste.rs/s/\(id)")!,
          score: 3, commentCount: 0, createdAt: Date(timeIntervalSince1970: 100), submitter: "ada", tags: ["swift"])
}

@Test func bookmarksPersistInRecencyOrder() async {
    let suite = "LoopstersTests.\(UUID())"
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let store = UserDefaultsBookmarksStore(defaults: UserDefaults(suiteName: suite)!)
    let first = bookmark("first")
    let second = bookmark("second")
    let added = await store.toggleBookmark(first)
    #expect(added)
    await store.toggleBookmark(second)
    let reopened = UserDefaultsBookmarksStore(defaults: UserDefaults(suiteName: suite)!)
    let saved = await reopened.allBookmarks()
    #expect(saved == [second, first])
    let removed = await reopened.toggleBookmark(first)
    #expect(!removed)
    let containsFirst = await store.isBookmarked(first.shortID)
    #expect(!containsFirst)
}

@Test func markingReadKeepsTheMostRecentTwoThousandDistinctStories() async {
    let suite = "LoopstersTests.\(UUID())"
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    // Seed a full store in newest-first order to exercise eviction in two writes.
    UserDefaults(suiteName: suite)!.set((0..<2000).map { String($0) }, forKey: "loopsters.readStoryIDs")
    let store = UserDefaultsReadStateStore(defaults: UserDefaults(suiteName: suite)!)
    await store.markRead("1999")
    await store.markRead("new")
    let reopened = UserDefaultsReadStateStore(defaults: UserDefaults(suiteName: suite)!)
    let ids = await reopened.readStoryIDs()
    #expect(ids.count == 2000)
    #expect(ids.contains("1999") && ids.contains("new"))
    #expect(!ids.contains("1998"))
}

@Test func settingsDefaultsAndPersistence() async {
    let suite = "LoopstersTests.\(UUID())"
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let store = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: suite)!)
    let initialAppearance = await store.appearance()
    let initialDimming = await store.dimReadStories()
    let initialWelcome = await store.hasCompletedWelcome()
    #expect(initialAppearance == .system && initialDimming && !initialWelcome)

    #expect(await store.colorPalette() == .paper)
    await store.setColorPalette(.sepia)
    #expect(await store.accentPalette() == .monochrome)
    await store.setAccentPalette(.sage)
    #expect(await store.fontFamily() == .serif)
    await store.setFontFamily(.system)
    #expect(await store.textSize() == .standard)
    await store.setTextSize(.extraLarge)
    #expect(await store.storyTapAction() == .comments)
    await store.setStoryTapAction(.article)
    await store.setAppearance(.dark)
    #expect(await store.showSiteIcons())
    await store.setShowSiteIcons(false)
    await store.setDimReadStories(false)
    await store.setHasCompletedWelcome(true)
    await store.setPinnedTags(["swift", "linux"])
    await store.setMutedTags(["practices"])

    let reopened = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: suite)!)
    #expect(await reopened.colorPalette() == .sepia)
    #expect(await reopened.accentPalette() == .sage)
    #expect(await reopened.fontFamily() == .system)
    #expect(await reopened.textSize() == .extraLarge)
    #expect(await reopened.storyTapAction() == .article)
    let appearance = await reopened.appearance()
    #expect(await reopened.showSiteIcons() == false)
    let dimming = await reopened.dimReadStories()
    let welcome = await reopened.hasCompletedWelcome()
    let pinned = await reopened.pinnedTags()
    let muted = await reopened.mutedTags()
    #expect(appearance == .dark && !dimming && welcome)
    #expect(pinned == ["swift", "linux"] && muted == ["practices"])
}

@Test func bookmarkOmitsCommentPayload() async {
    let suite = "LoopstersTests.\(UUID())"
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let store = UserDefaultsBookmarksStore(defaults: UserDefaults(suiteName: suite)!)
    let summary = bookmark("discussion")
    var full = summary
    full.comments = [Comment(shortID: "reply", parentID: nil, author: "ada", createdAt: .now,
                             score: 1, depth: 0, html: "<p>Reply</p>")]
    await store.toggleBookmark(full)
    let reopened = UserDefaultsBookmarksStore(defaults: UserDefaults(suiteName: suite)!)
    let saved = await reopened.allBookmarks()
    #expect(saved == [summary])
}

@Test func readerSyncAndMutePreferencesPersist() async {
    let suite = "LoopstersTests.\(UUID())"
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let settings = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: suite)!)
    #expect(await settings.iCloudSyncEnabled())
    #expect(await settings.openInReaderMode() == false)
    #expect(await settings.mutedUsers().isEmpty)
    #expect(await settings.mutedDomains().isEmpty)
    await settings.setOpenInReaderMode(true)
    await settings.setICloudSyncEnabled(false)
    await settings.setMutedDomains([" Example.ORG ", "example.org.", "", " https://www.SECOND.org./path "])
    await settings.setMutedUsers([" Ada ", "", "ADA", "SAM"])
    let reopened = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: suite)!)
    #expect(await reopened.openInReaderMode())
    #expect(await reopened.iCloudSyncEnabled() == false)
    #expect(await reopened.mutedDomains() == ["example.org", "second.org"])
    #expect(await reopened.mutedUsers() == ["ada", "sam"])
}

private final class FixtureSettingsMirror: SettingsKeyValueMirror, Sendable {
    private let values = Mutex<[String: Data]>([:])

    func object(forKey key: String) -> Any? { values.withLock { $0[key] } }
    func set(_ value: Any?, forKey key: String) {
        let data = value as? Data
        values.withLock { $0[key] = data }
    }
    func synchronize() -> Bool { true }
}

@Test func settingsMirrorPreservesUnreadableRemoteAndRespectsSyncPreference() async {
    let suite = "LoopstersTests.\(UUID())"
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let mirror = FixtureSettingsMirror()
    let malformed = Data("bad JSON".utf8)
    mirror.set(malformed, forKey: "loopsters.mutedUsers")
    mirror.set(Data("true".utf8), forKey: "loopsters.openInReaderMode")
    let store = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: suite)!, mirror: mirror)
    #expect(await store.openInReaderMode())
    await store.setMutedUsers(["ada"])
    #expect(await store.mutedUsers() == ["ada"])
    await store.setICloudSyncEnabled(false)
    await store.setOpenInReaderMode(false)
    #expect(await store.openInReaderMode() == false)
    await store.setICloudSyncEnabled(true)
    #expect(await store.openInReaderMode() == false)
    #expect(mirror.object(forKey: "loopsters.openInReaderMode") as? Data == Data("false".utf8))
    mirror.set(Data("true".utf8), forKey: "loopsters.openInReaderMode")
    await store.reloadFromCloud()
    #expect(UserDefaults(suiteName: suite)!.bool(forKey: "loopsters.openInReaderMode"))
    #expect(mirror.object(forKey: "loopsters.mutedUsers") as? Data == malformed)
}

@Test func readingPreferencesRoundTripThroughMirror() async {
    let sourceSuite = "LoopstersTests.\(UUID())"
    let targetSuite = "LoopstersTests.\(UUID())"
    defer {
        UserDefaults.standard.removePersistentDomain(forName: sourceSuite)
        UserDefaults.standard.removePersistentDomain(forName: targetSuite)
    }
    let mirror = FixtureSettingsMirror()
    let source = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: sourceSuite)!, mirror: mirror)
    await source.setICloudSyncEnabled(false)
    await source.setColorPalette(.sepia)
    await source.setAccentPalette(.sage)
    await source.setFontFamily(.system)
    await source.setTextSize(.extraLarge)
    await source.setStoryTapAction(.article)
    await source.setICloudSyncEnabled(true)
    let target = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: targetSuite)!, mirror: mirror)
    await target.reloadFromCloud()
    await target.setICloudSyncEnabled(false)
    #expect(await target.colorPalette() == .sepia)
    #expect(await target.accentPalette() == .sage)
    #expect(await target.fontFamily() == .system)
    #expect(await target.textSize() == .extraLarge)
    #expect(await target.storyTapAction() == .article)
}
