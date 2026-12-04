import LoopstersDomain
import SwiftUI

@MainActor @Observable
final class CommentsViewModel {
    private(set) var story: Story
    private(set) var blocks: [String: [CommentBlock]] = [:]
    private(set) var descriptionBlocks: [CommentBlock] = []
    private(set) var collapsed: Set<String> = []
    private(set) var hasLoaded = false
    private(set) var error: String?
    private(set) var isLoading = false
    @ObservationIgnored private var inFlightTask: Task<Void, Never>?
    private let container: AppContainer
    private var startedGeneration = 0
    private var appliedGeneration = 0

    init(story: Story, container: AppContainer) {
        self.story = story
        self.container = container
    }

    var visibleComments: [Comment] {
        var hidden: Set<String> = []
        let muted = Set(container.mutedUsers.map { $0.lowercased() })
        return story.comments.filter { comment in
            if let parent = comment.parentID, collapsed.contains(parent) || hidden.contains(parent) {
                hidden.insert(comment.id)
                return false
            }
            if muted.contains(comment.author.lowercased()) {
                hidden.insert(comment.id)
                return false
            }
            return true
        }
    }

    func hiddenReplyCount(for commentID: String) -> Int {
        let muted = Set(container.mutedUsers.map { $0.lowercased() })
        var expandedParents: Set<String> = [commentID]
        var count = 0
        for comment in story.comments {
            guard let parent = comment.parentID, expandedParents.contains(parent),
                  !muted.contains(comment.author.lowercased()) else { continue }
            count += 1
            if !collapsed.contains(comment.id) { expandedParents.insert(comment.id) }
        }
        return count
    }

    // Lobsters returns threads in reading order, with each root followed by its descendants.
    func rootID(containing id: String) -> String? {
        guard let index = story.comments.firstIndex(where: { $0.id == id }) else { return nil }
        return story.comments[...index].last(where: { $0.depth == 0 })?.id
    }

    func collapseRoot(containing id: String) {
        guard let root = rootID(containing: id), collapsed.insert(root).inserted else { return }
        Haptics.light()
    }

    func toggle(_ id: String) {
        Haptics.light()
        if !collapsed.insert(id).inserted { collapsed.remove(id) }
    }

    deinit { inFlightTask?.cancel() }

    func loadIfNeeded() {
        guard !hasLoaded, !isLoading else { return }
        startLoad()
    }

    func load() async {
        inFlightTask?.cancel()
        await startLoad().value
    }

    @discardableResult
    private func startLoad() -> Task<Void, Never> {
        startedGeneration += 1
        let generation = startedGeneration
        isLoading = true
        error = nil
        let task = Task { [weak self, container, id = story.shortID] in
            defer {
                if let self, generation == self.startedGeneration {
                    self.isLoading = false
                    self.inFlightTask = nil
                }
            }
            do {
                let requestedAt = ContinuousClock.now
                let result = try await container.apiClient.fetchStory(shortID: id)
                try Task.checkCancellation()
                guard let self, generation == startedGeneration, generation > appliedGeneration else { return }
                container.acceptScores(for: [result], requestedAt: requestedAt)
                appliedGeneration = generation
                var parsed: [String: [CommentBlock]] = [:]
                for comment in result.comments where !comment.isDeleted && !comment.isModerated {
                    parsed[comment.id] = container.htmlParser.parse(comment.html)
                }
                blocks = parsed
                descriptionBlocks = result.descriptionHTML.map(container.htmlParser.parse) ?? []
                story = result
                hasLoaded = true
                await container.markRead(result.shortID)
            } catch {
                if !Task.isCancelled, let self, generation == startedGeneration {
                    self.error = error.localizedDescription
                }
            }
        }
        inFlightTask = task
        return task
    }
}
