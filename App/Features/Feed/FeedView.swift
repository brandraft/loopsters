import LoopstersData
import LoopstersDesign
import LoopstersDomain
import SwiftUI

struct FeedView: View {
    @Environment(\.loopstersTheme) private var theme
    private enum Sheet: Identifiable {
        case search, tags, settings, login
        var id: String {
            switch self {
            case .search: "search"
            case .login: "login"
            case .tags: "tags"
            case .settings: "settings"
            }
        }
    }

    let model: FeedViewModel
    @State private var actionError: String?
    @State private var article: ArticleLink?
    @State private var sheet: Sheet?
    let openStory: (Story) -> Void

    let openComment: (SearchComment) -> Void

    init(model: FeedViewModel, openComment: @escaping (SearchComment) -> Void, openStory: @escaping (Story) -> Void) {
        self.openComment = openComment
        self.model = model
        self.openStory = openStory
    }

    var body: some View {
        List {
            ForEach(model.stories) { story in
                row(for: story)
            }
            footer
                .listRowBackground(theme.paper)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 64, for: .scrollContent)
        .overlay(alignment: .bottomTrailing) {
            Button { sheet = .search } label: {
                Image(systemName: "magnifyingglass")
                    .frame(width: 48, height: 48)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search stories and comments")
            .padding(12)
        }
        .refreshable { await model.refresh() }
        .background(theme.paper)
        .navigationTitle(currentTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Tags", systemImage: "tag") { sheet = .tags }
            }
            ToolbarItem(placement: .principal) {
                Menu {
                    if model.query.domain != nil {
                        Button("Clear domain", systemImage: "xmark") { model.selectDomain(nil) }
                        Divider()
                    } else if model.query.tag != nil {
                        Button("Clear tag", systemImage: "xmark") { model.selectTag(nil) }
                        Divider()
                    }
                    ForEach(FeedKind.allCases) { kind in
                        Button {
                            model.query = .init(kind: kind, tag: nil)
                        } label: {
                            if model.query.tag == nil && model.query.domain == nil && kind == model.query.kind {
                                Label(kind.title, systemImage: "checkmark")
                            } else {
                                Text(kind.title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(currentTitle)
                            .font(theme.display(22))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Feed, \(currentTitle)")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { sheet = .settings }
            }
        }
        .articleBrowser($article, reader: model.container.openInReaderMode)
        .sheet(item: $sheet) { item in
            switch item {
            case .search:
                SearchSheetView(openStory: openStory, openComment: openComment, selectTag: model.selectTag, selectDomain: model.selectDomain)
            case .login: LoginSheetView()
            case .tags: TagsSheetView { model.selectTag($0) }
            case .settings: SettingsView()
            }
        }
        .actionError($actionError)
        .task(id: model.query) { await model.loadIfNeeded() }
    }

    private var currentTitle: String { model.query.tag.map { "#" + $0 } ?? model.query.domain ?? model.query.kind.title }

    @ViewBuilder private var footer: some View {
        if let error = model.error {
            VStack(alignment: .leading) {
                Text(error)
                Button("Retry") { Task { await model.retry() } }.buttonStyle(.bordered)
            }
        } else if let page = model.nextPage {
            ProgressView().frame(maxWidth: .infinity)
                .task(id: page) { await model.loadMoreIfNeeded() }
        } else if model.isLoading {
            ProgressView().frame(maxWidth: .infinity)
        } else if model.stories.isEmpty {
            Text(model.query.kind == .saved ? "No saved stories" : "No stories")
                .foregroundStyle(theme.inkSecondary)
        }
    }

    private func row(for story: Story) -> some View {
        let saved = model.container.savedStories.contains { $0.id == story.id }
        func openArticle(_ link: ArticleLink) {
            article = link
            Task { await model.container.markRead(story.shortID) }
        }
        return StoryRowView(
            story: story, score: model.container.score(for: story),
            dimmed: model.container.dimReadStories && model.container.readIDs.contains(story.id),
            showSiteIcons: model.container.showSiteIcons,
            titleOpensArticle: model.container.storyTapAction == .article && ArticleLink(story.url) != nil,
            openStory: { openStory(story) }, selectTag: model.selectTag,
            openLink: { if let link = ArticleLink(story.url) { openArticle(link) } }
        )
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowBackground(theme.paper)
        .listRowSeparator(.hidden)
        .contextMenu {
            ContentModerationActions(author: story.submitter, permalink: story.commentsURL)
            if let domain = story.displayDomain {
                Button("More from " + domain, systemImage: "globe") { model.selectDomain(domain) }
            }
        }
        .swipeActions(edge: .leading) {
            let voted = model.container.upvotedStoryIDs.contains(story.id)
            Button(voted ? "Unvote" : "Upvote", systemImage: voted ? "arrow.up.circle.fill" : "arrow.up.circle") {
                guard model.container.authSession != nil else { sheet = .login; return }
                Task {
                    do { try await model.container.toggleStoryVote(story) }
                    catch { actionError = error.localizedDescription }
                }
            }
            .tint(theme.swipeTint)
        }
        .swipeActions(edge: .trailing) {
            Button(saved ? "Remove bookmark" : "Bookmark", systemImage: saved ? "bookmark.slash" : "bookmark") {
                Task { await model.container.toggleBookmark(story) }
            }
            .tint(theme.swipeTint)
            if model.container.authSession != nil {
                Button("Hide story", systemImage: "eye.slash") {
                    Task {
                        do { try await model.container.hideStory(story.id) }
                        catch { actionError = error.localizedDescription }
                    }
                }
                .tint(theme.swipeTint)
            }
            if let link = ArticleLink(story.url) {
                Button("Open link", systemImage: "arrow.up.right") { openArticle(link) }
                    .tint(theme.swipeTint)
            }
        }
    }
}

struct StoryRowView: View {
    @Environment(\.loopstersTheme) private var theme
    let story: Story
    let score: Int
    let dimmed: Bool
    let showSiteIcons: Bool
    let titleOpensArticle: Bool
    let openStory: () -> Void
    let selectTag: (String) -> Void
    let openLink: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                if showSiteIcons {
                    if let link = ArticleLink(story.url) {
                        Button(action: openLink) {
                            SiteIconView(url: link.url, size: 38, dimmed: dimmed)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityHidden(true)
                    } else {
                        SiteIconView(url: nil, size: 38, dimmed: dimmed)
                            .frame(width: 44, height: 44)
                            .allowsHitTesting(false)
                    }
                }
                storyDetails
            }
            .background {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(perform: openStory)
                    .accessibilityHidden(true)
            }
            HairlineRule()
        }
        .padding(.top, 8)
        .buttonStyle(.plain)
    }

    private var storyDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: titleOpensArticle ? openLink : openStory) {
                Text(story.title)
                    .font(theme.body(19, weight: .medium))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(dimmed ? theme.inkTertiary : theme.ink)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(story.tags, id: \.self) { tag in
                        Button { selectTag(tag) } label: {
                            TagPillView(tag, isDimmed: dimmed)
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    domain
                    if story.displayDomain != nil { Text("·").accessibilityHidden(true) }
                    metadata
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 0) { domain; metadata }
            }
            .font(theme.body(14))
            .foregroundStyle(dimmed ? theme.inkTertiary : theme.inkSecondary)
        }
    }

    @ViewBuilder private var domain: some View {
        if let name = story.displayDomain {
            Button(action: openLink) {
                HStack(spacing: 3) {
                    Text(name)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "arrow.up.right")
                        .font(.caption2)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
        }
    }

    private var metadata: some View {
        let comments = "\(story.commentCount) \(story.commentCount == 1 ? "comment" : "comments")"
        let points = Text("▲\u{00A0}\(score)").foregroundStyle(dimmed ? theme.inkTertiary : theme.ink)
        return Button(action: openStory) {
            Text("\(points) · \(comments) · \(RelativeAgeFormatter.string(from: story.createdAt))")
                .monospacedDigit()
                .multilineTextAlignment(.leading)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(score) \(score == 1 ? "point" : "points"), \(comments), \(story.createdAt.formatted(.relative(presentation: .named)))")
    }
}
