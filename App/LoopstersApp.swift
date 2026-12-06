import LoopstersDesign
import LoopstersDomain
import SwiftUI

@main
struct LoopstersApp: App {
    @State private var container = AppContainer()

    var body: some Scene {
        WindowGroup { RootView(container: container) }
    }
}

private struct RootView: View {
    let container: AppContainer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if !container.isReady {
                container.theme.paper.ignoresSafeArea()
            } else if container.hasCompletedWelcome {
                RootSplitView(container: container)
            } else {
                WelcomeView { container.hasCompletedWelcome = true }
            }
        }
        .animation(reduceMotion ? nil : LoopstersMotion.standardTransition, value: container.hasCompletedWelcome)
        .environment(container)
        .environment(\.loopstersTheme, container.theme)
        .font(container.theme.body(17))
        .tint(container.theme.accent)
        .foregroundStyle(container.theme.ink)
        .preferredColorScheme(container.scheme)
        .onOpenURL { container.handleDeepLink($0) }
        .task { await container.load() }
    }
}

private struct RootSplitView: View {
    @Environment(\.loopstersTheme) private var theme
    let container: AppContainer
    @State private var feed: FeedViewModel
    @State private var profile: ProfileRoute?
    private struct ProfileRoute: Identifiable {
        let id: String
    }

    init(container: AppContainer) {
        self.container = container
        _feed = State(initialValue: FeedViewModel(container: container))
    }

    @State private var targetCommentID: String?
    @State private var targetCommentRequest: UUID?
    @State private var selectedStory: Story?
    @State private var compactColumn = NavigationSplitViewColumn.sidebar

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            FeedView(model: feed, openComment: { hit in
                openThread(hit.storyShortID, commentID: hit.id)
            }) { story in
                targetCommentID = nil
                targetCommentRequest = nil
                selectedStory = story
                compactColumn = .detail
            }
        } detail: {
            if let selectedStory {
                CommentsView(
                    story: selectedStory,
                    container: container,
                    targetCommentID: targetCommentID,
                    targetCommentRequest: targetCommentRequest
                )
                .id(selectedStory.id)
            } else {
                ContentUnavailableView("Select a story", systemImage: "text.bubble")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.paper)
            }
        }
        .sheet(item: $profile) { UserProfileSheetView(username: $0.id) }
        .onChange(of: container.pendingDeepLink, initial: true) { _, link in
            guard let link else { return }
            container.pendingDeepLink = nil
            profile = nil
            switch link {
            case .story(let id):
                openThread(id, commentID: nil)
            case .tag(let tag):
                selectedStory = nil
                targetCommentID = nil
                targetCommentRequest = nil
                feed.selectTag(tag)
                compactColumn = .sidebar
            case .user(let username):
                profile = ProfileRoute(id: username)
            }
        }
    }

    private func openThread(_ id: String, commentID: String?) {
        targetCommentID = commentID
        targetCommentRequest = commentID == nil ? nil : UUID()
        selectedStory = (feed.stories + container.savedStories).first { $0.id == id } ??
            Story(shortID: id, title: "", url: nil,
                  commentsURL: URL(string: "https://lobste.rs/s/")!.appendingPathComponent(id),
                  score: 0, commentCount: 0, createdAt: .now, submitter: "", tags: [])
        compactColumn = .detail
    }
}
