import Foundation
import LoopstersDomain

public actor UserDefaultsBookmarksStore: BookmarksStoreProtocol {
    private nonisolated(unsafe) let defaults: UserDefaults
    private let key = "loopsters.bookmarks"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func allBookmarks() -> [Story] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Story].self, from: data)) ?? []
    }

    public func isBookmarked(_ shortID: String) -> Bool {
        allBookmarks().contains { $0.shortID == shortID }
    }

    @discardableResult
    public func toggleBookmark(_ story: Story) -> Bool {
        var stories = allBookmarks()
        let adding: Bool
        if let index = stories.firstIndex(where: { $0.shortID == story.shortID }) {
            stories.remove(at: index)
            adding = false
        } else {
            var stripped = story
            stripped.comments = []
            stories.insert(stripped, at: 0)
            adding = true
        }
        guard let data = try? JSONEncoder().encode(stories) else { return !adding }
        defaults.set(data, forKey: key)
        return adding
    }
}

public actor UserDefaultsReadStateStore: ReadStateStoreProtocol {
    private nonisolated(unsafe) let defaults: UserDefaults
    private let key = "loopsters.readStoryIDs"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func readStoryIDs() -> Set<String> {
        Set((defaults.stringArray(forKey: key) ?? []).prefix(2000))
    }

    public func markRead(_ shortID: String) {
        var ids = defaults.stringArray(forKey: key) ?? []
        ids.removeAll { $0 == shortID }
        defaults.set([shortID] + Array(ids.prefix(1999)), forKey: key)
    }
}

protocol SettingsKeyValueMirror: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

#if canImport(Darwin)
extension NSUbiquitousKeyValueStore: SettingsKeyValueMirror {}
#endif

public actor UserDefaultsSettingsStore: SettingsStoreProtocol {
    private nonisolated(unsafe) let defaults: UserDefaults

    private let iCloudKeyValueMirror: (any SettingsKeyValueMirror)?

    #if canImport(Darwin)

    public init(defaults: UserDefaults = .standard, ubiquitousStore: NSUbiquitousKeyValueStore? = nil) {
        self.init(defaults: defaults, mirror: ubiquitousStore ?? (defaults === UserDefaults.standard ? .default : nil))
    }
    #else
    public init(defaults: UserDefaults = .standard) {
        self.init(defaults: defaults, mirror: nil)
    }
    #endif

    init(defaults: UserDefaults, mirror: (any SettingsKeyValueMirror)?) {
        self.defaults = defaults
        self.iCloudKeyValueMirror = mirror
        if defaults.object(forKey: "loopsters.iCloudSyncEnabled") as? Bool ?? true {
            mirror?.synchronize()
        }
    }

    private func setting<T: Codable>(_ key: String, fallback: T) -> T {
        if iCloudSyncEnabled(), let data = iCloudKeyValueMirror?.object(forKey: key) as? Data,
           let remote = try? JSONDecoder().decode(T.self, from: data) {
            defaults.set(remote, forKey: key)
            return remote
        }
        return defaults.object(forKey: key) as? T ?? fallback
    }

    private func setSetting<T: Codable>(_ value: T, forKey key: String) {
        defaults.set(value, forKey: key)
        guard iCloudSyncEnabled(), let mirror = iCloudKeyValueMirror else { return }
        if let existing = mirror.object(forKey: key) {
            guard let data = existing as? Data, (try? JSONDecoder().decode(T.self, from: data)) != nil else { return }
        }
        if let data = try? JSONEncoder().encode(value) { mirror.set(data, forKey: key) }
    }

    public func openInReaderMode() -> Bool {
        setting("loopsters.openInReaderMode", fallback: false)
    }

    public func setOpenInReaderMode(_ value: Bool) {
        setSetting(value, forKey: "loopsters.openInReaderMode")
    }

    public func iCloudSyncEnabled() -> Bool {
        defaults.object(forKey: "loopsters.iCloudSyncEnabled") as? Bool ?? true
    }

    public func setICloudSyncEnabled(_ value: Bool) {
        let wasEnabled = iCloudSyncEnabled()
        defaults.set(value, forKey: "loopsters.iCloudSyncEnabled")
        if value && !wasEnabled { pushLocalToCloudIfEnabled() }
    }

    public func pushLocalToCloudIfEnabled() {
        guard iCloudSyncEnabled(), let mirror = iCloudKeyValueMirror else { return }
        func push<T: Codable>(_ key: String, as type: T.Type) {
            if let value = defaults.object(forKey: key) as? T { setSetting(value, forKey: key) }
        }
        push("loopsters.openInReaderMode", as: Bool.self)
        push("loopsters.dimReadStories", as: Bool.self)
        push("loopsters.showSiteIcons", as: Bool.self)
        push("loopsters.colorPalette", as: String.self)
        push("loopsters.accentPalette", as: String.self)
        push("loopsters.fontFamily", as: String.self)
        push("loopsters.textSize", as: String.self)
        push("loopsters.storyTapAction", as: String.self)
        push("loopsters.appearance", as: String.self)
        for key in ["loopsters.pinnedTags", "loopsters.mutedTags", "loopsters.mutedDomains", "loopsters.mutedUsers"] {
            push(key, as: [String].self)
        }
        mirror.synchronize()
    }

    public func reloadFromCloud() {
        guard iCloudSyncEnabled(), iCloudKeyValueMirror != nil else { return }
        _ = openInReaderMode()
        _ = dimReadStories()
        _ = showSiteIcons()
        _ = colorPalette()
        _ = accentPalette()
        _ = fontFamily()
        _ = textSize()
        _ = storyTapAction()
        _ = appearance()
        _ = pinnedTags()
        _ = mutedTags()
        _ = mutedDomains()
        _ = mutedUsers()
    }

    public func colorPalette() -> ColorPalette {
        ColorPalette(rawValue: setting("loopsters.colorPalette", fallback: ColorPalette.paper.rawValue)) ?? .paper
    }

    public func setColorPalette(_ value: ColorPalette) {
        setSetting(value.rawValue, forKey: "loopsters.colorPalette")
    }

    public func accentPalette() -> AccentPalette {
        AccentPalette(rawValue: setting("loopsters.accentPalette", fallback: AccentPalette.monochrome.rawValue)) ?? .monochrome
    }

    public func setAccentPalette(_ value: AccentPalette) {
        setSetting(value.rawValue, forKey: "loopsters.accentPalette")
    }

    public func fontFamily() -> ReadingFontFamily {
        ReadingFontFamily(rawValue: setting("loopsters.fontFamily", fallback: ReadingFontFamily.serif.rawValue)) ?? .serif
    }

    public func setFontFamily(_ value: ReadingFontFamily) {
        setSetting(value.rawValue, forKey: "loopsters.fontFamily")
    }

    public func textSize() -> ReadingTextSize {
        ReadingTextSize(rawValue: setting("loopsters.textSize", fallback: ReadingTextSize.standard.rawValue)) ?? .standard
    }

    public func setTextSize(_ value: ReadingTextSize) {
        setSetting(value.rawValue, forKey: "loopsters.textSize")
    }

    public func storyTapAction() -> StoryTapAction {
        StoryTapAction(rawValue: setting("loopsters.storyTapAction", fallback: StoryTapAction.comments.rawValue)) ?? .comments
    }

    public func setStoryTapAction(_ value: StoryTapAction) {
        setSetting(value.rawValue, forKey: "loopsters.storyTapAction")
    }

    public func appearance() -> AppAppearance {
        AppAppearance(rawValue: setting("loopsters.appearance", fallback: "system")) ?? .system
    }

    public func setAppearance(_ appearance: AppAppearance) {
        setSetting(appearance.rawValue, forKey: "loopsters.appearance")
    }

    public func dimReadStories() -> Bool {
        setting("loopsters.dimReadStories", fallback: true)
    }

    public func setDimReadStories(_ value: Bool) {
        setSetting(value, forKey: "loopsters.dimReadStories")
    }

    public func showSiteIcons() -> Bool {
        setting("loopsters.showSiteIcons", fallback: true)
    }

    public func setShowSiteIcons(_ value: Bool) {
        setSetting(value, forKey: "loopsters.showSiteIcons")
    }

    public func hasCompletedWelcome() -> Bool {
        defaults.bool(forKey: "loopsters.hasCompletedWelcome")
    }

    public func setHasCompletedWelcome(_ value: Bool) {
        defaults.set(value, forKey: "loopsters.hasCompletedWelcome")
    }

    public func pinnedTags() -> [String] {
        setting("loopsters.pinnedTags", fallback: [])
    }

    public func setPinnedTags(_ tags: [String]) {
        setSetting(tags, forKey: "loopsters.pinnedTags")
    }

    public func mutedTags() -> [String] {
        setting("loopsters.mutedTags", fallback: [])
    }

    public func setMutedTags(_ tags: [String]) {
        setSetting(tags, forKey: "loopsters.mutedTags")
    }

    public func mutedDomains() -> [String] {
        normalizeDomains(setting("loopsters.mutedDomains", fallback: []))
    }

    public func setMutedDomains(_ domains: [String]) {
        setSetting(normalizeDomains(domains), forKey: "loopsters.mutedDomains")
    }

    private func normalizeDomains(_ domains: [String]) -> [String] {
        normalized(domains.map(Self.normalizeDomain))
    }

    public static func normalizeDomain(_ raw: String) -> String {
        let entry = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = entry.contains("://") ? entry : "https://" + entry
        guard var host = URLComponents(string: url)?.host?.lowercased(),
              !host.contains(where: { $0.isWhitespace }) else { return "" }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        while host.last == "." { host.removeLast() }
        return host
    }

    public func mutedUsers() -> [String] {
        normalized(setting("loopsters.mutedUsers", fallback: []))
    }

    public func setMutedUsers(_ users: [String]) {
        setSetting(normalized(users), forKey: "loopsters.mutedUsers")
    }

    private func normalized(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.compactMap {
            let value = $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !value.isEmpty && seen.insert(value).inserted ? value : nil
        }
    }
}
