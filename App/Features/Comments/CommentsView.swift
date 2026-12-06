import LoopstersData
import LoopstersDesign
import LoopstersDomain
import SwiftUI

struct CommentsView: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(AppContainer.self) private var container
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @State private var model: CommentsViewModel
    @State private var visibleIDs: Set<String> = []
    @State private var lastJump: String?
    @State private var article: ArticleLink?
    @State private var sheet: Sheet?
    @State private var actionError: String?
    @State private var highlightedCommentID: String?
    @State private var handledTargetRequest: UUID?
    @State private var missingTargetNotice = false

    private struct TargetScrollKey: Equatable {
        let loaded: Bool
        let targetID: String?
        let requestID: UUID?
    }

    private enum Sheet: Identifiable {
        case login, profile(String), reply(Comment?)
        var id: String {
            switch self {
            case .login: "login"
            case .profile(let name): "profile/" + name
            case .reply(let parent): "reply/" + (parent?.id ?? "")
            }
        }
    }

    let targetCommentID: String?
    let targetCommentRequest: UUID?

    init(story: Story, container: AppContainer, targetCommentID: String? = nil, targetCommentRequest: UUID? = nil) {
        self.targetCommentID = targetCommentID
        self.targetCommentRequest = targetCommentRequest
        _model = State(initialValue: CommentsViewModel(story: story, container: container))
    }

    var body: some View {
        let comments = model.visibleComments
        let roots = comments.filter { $0.depth == 0 }.map(\.id)
        ScrollViewReader { proxy in
            List {
                Group {
                    if !model.story.title.isEmpty { storyHeader.buttonStyle(.plain) }
                    if missingTargetNotice {
                        Text("Matched comment is hidden or unavailable.")
                            .font(theme.body(14))
                            .foregroundStyle(theme.inkSecondary)
                            .padding(.vertical, 6)
                    }
                    if let error = model.error {
                        VStack(alignment: .leading) {
                            Text(error)
                            retryButton
                        }.padding(.vertical)
                    } else if !model.hasLoaded && !model.isLoading {
                        retryButton.padding(.vertical)
                    } else if !model.hasLoaded {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    } else if comments.isEmpty {
                        Text("No comments").padding(.vertical)
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .listRowBackground(theme.paper)
                .listRowSeparator(.hidden)

                ForEach(comments) { comment in
                    discussionRow(comment)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        .listRowBackground(
                            ZStack {
                                theme.paper
                                if comment.id == highlightedCommentID {
                                    theme.accent.opacity(0.08)
                                }
                            }
                        )
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .contentMargins(.top, 16, for: .scrollContent)
            .contentMargins(.bottom, roots.count > 1 ? 64 : 16, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .task(id: TargetScrollKey(loaded: model.hasLoaded, targetID: targetCommentID, requestID: targetCommentRequest)) {
                guard let targetID = targetCommentID else {
                    highlightedCommentID = nil
                    missingTargetNotice = false
                    handledTargetRequest = nil
                    return
                }
                guard model.hasLoaded else { return }
                let request = targetCommentRequest
                if request != nil && handledTargetRequest == request { return }
                let currentComments = model.visibleComments
                guard currentComments.contains(where: { $0.id == targetID }) else {
                    handledTargetRequest = request
                    highlightedCommentID = nil
                    missingTargetNotice = true
                    return
                }
                missingTargetNotice = false
                highlightedCommentID = targetID
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                handledTargetRequest = request
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    proxy.scrollTo(targetID, anchor: .top)
                }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { lastJump = nil }
            }
            .overlay(alignment: .bottomTrailing) {
                if roots.count > 1 {
                    Button {
                        jumpToNextRoot(in: comments, roots: roots, proxy: proxy)
                    } label: {
                        Image(systemName: "arrow.down")
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next top-level comment")
                    .padding(12)
                }
            }
        }
        .background(theme.paper)
        .navigationTitle("Comments")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.story.title.isEmpty {
                ToolbarItem(placement: .principal) { toolbarTitle }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                let saved = container.savedStories.contains { $0.id == model.story.id }
                Button(saved ? "Remove bookmark" : "Bookmark",
                       systemImage: saved ? "bookmark.fill" : "bookmark") {
                    Task { await container.toggleBookmark(model.story) }
                }
                .disabled(model.story.title.isEmpty)
                Menu {
                    ShareLink(item: model.story.commentsURL)
                    ContentModerationActions(author: model.story.submitter, permalink: model.story.commentsURL)
                } label: {
                    Label("Story actions", systemImage: "ellipsis.circle")
                }
            }
        }
        .refreshable { await model.load() }
        .onAppear { loadOnAppearance() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { loadOnAppearance() }
        }
        .articleBrowser($article, reader: container.openInReaderMode)
        .sheet(item: $sheet) { destination in
            switch destination {
            case .login: LoginSheetView()
            case .profile(let name): UserProfileSheetView(username: name)
            case .reply(let parent):
                CommentComposerSheet(story: model.story, parentComment: parent, context: parent.flatMap { model.blocks[$0.id]?.first }) {
                    Task { await model.load() }
                }
            }
        }
        .actionError($actionError)
    }

    private var retryButton: some View {
        Button("Retry") { Task { await model.load() } }
            .buttonStyle(.bordered)
    }

    private func loadOnAppearance() {
        if model.error == nil { model.loadIfNeeded() }
    }

    private func discussionRow(_ comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(comment.depth == 0 ? theme.ruleStrong : theme.rule)
                .frame(height: 1 / displayScale)
                .accessibilityHidden(true)
            if comment.id == highlightedCommentID {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption2)
                        .accessibilityHidden(true)
                    Text("Search match")
                }
                .font(theme.mono(12))
                .foregroundStyle(theme.accent)
                .padding(.top, 8)
            }
            commentRow(comment).padding(.top, comment.id == highlightedCommentID ? 4 : (comment.depth == 0 ? 12 : 6))
        }
        .id(comment.id)
        .onScrollVisibilityChange(threshold: 0.01) { visible in
            if visible { visibleIDs.insert(comment.id) } else { visibleIDs.remove(comment.id) }
        }
        .onDisappear { visibleIDs.remove(comment.id) }
        .swipeActions(edge: .leading) {
            if !comment.isDeleted && !comment.isModerated {
                let voted = container.upvotedCommentIDs.contains(comment.id)
                Button(voted ? "Unvote" : "Upvote", systemImage: voted ? "arrow.up.circle.fill" : "arrow.up.circle") {
                    vote { try await container.toggleCommentVote(comment) }
                }
                .tint(theme.swipeTint)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !comment.isDeleted && !comment.isModerated {
                Button("Reply", systemImage: "arrowshape.turn.up.left") { reply(to: comment) }
                    .tint(theme.swipeTint)
            }
            let root = model.rootID(containing: comment.id) ?? comment.id
            let rootCollapsed = model.collapsed.contains(root)
            Button(
                rootCollapsed ? "Expand thread" : "Collapse thread",
                systemImage: rootCollapsed ? "rectangle.expand.vertical" : "rectangle.compress.vertical"
            ) {
                if rootCollapsed {
                    model.toggle(root)
                } else {
                    model.collapseRoot(containing: comment.id)
                }
            }
            .tint(theme.swipeTint)
        }
    }

    private func jumpToNextRoot(in comments: [Comment], roots: [String], proxy: ScrollViewProxy) {
        let firstVisible = comments.first { visibleIDs.contains($0.id) }
        let current = lastJump ?? firstVisible.flatMap { model.rootID(containing: $0.id) }
        let next = current.flatMap { roots.firstIndex(of: $0) }.map { ($0 + 1) % roots.count } ?? 0
        lastJump = roots[next]
        Haptics.light()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            proxy.scrollTo(roots[next], anchor: .top)
        }
    }

    private var toolbarTitle: some View {
        let maxWidth: CGFloat = horizontalSizeClass == .regular ? 360 : 184
        return Group {
            if let link = ArticleLink(model.story.url) {
                Button { openArticle(link) } label: {
                    HStack(spacing: 6) {
                        if container.showSiteIcons { SiteIconView(url: link.url, size: 20) }
                        Text(model.story.title)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: maxWidth, minHeight: 36)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open article, \(model.story.title)")
            } else {
                Text(model.story.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: maxWidth)
            }
        }
        .font(theme.body(14, weight: .medium))
    }

    private func openArticle(_ link: ArticleLink) {
        let id = model.story.shortID
        article = link
        Task { await container.markRead(id) }
    }

    private var articleAction: OpenURLAction {
        OpenURLAction { url in
            if let route = LobstersDeepLinkParser.parse(url) {
                container.pendingDeepLink = route
                return .handled
            }
            guard let link = ArticleLink(url) else { return .discarded }
            article = link
            return .handled
        }
    }

    private func reply(to comment: Comment?) {
        sheet = container.authSession == nil ? .login : .reply(comment)
    }

    private func replyButton(_ comment: Comment?) -> some View {
        Button {
            reply(to: comment)
        } label: {
            Label("Reply", systemImage: "arrowshape.turn.up.left")
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private func vote(_ action: @escaping @MainActor () async throws -> Void) {
        guard container.authSession != nil else { sheet = .login; return }
        Task {
            do { try await action() }
            catch { actionError = error.localizedDescription }
        }
    }

    private func voteButton(score: Int, voted: Bool, action: @escaping @MainActor () async throws -> Void) -> some View {
        Button {
            vote(action)
        } label: {
            Text("▲ \(score)")
                .monospacedDigit()
                .fontWeight(voted ? .bold : .regular)
                .underline(voted)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(voted ? "Unvote" : "Upvote")
        .accessibilityValue("\(score) points")
    }

    private var storyHeader: some View {
        let story = model.story
        return VStack(alignment: .leading, spacing: 8) {
            Text(story.title).font(theme.body(26, weight: .medium))
            if let domain = story.displayDomain, let link = ArticleLink(story.url) {
                Button {
                    openArticle(link)
                } label: {
                    HStack(spacing: 4) {
                        Text(domain)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: 44)
            }
            ScrollView(.horizontal) {
                HStack { ForEach(story.tags, id: \.self) { TagPillView($0) } }
            }.scrollIndicators(.hidden)
            HStack {
                if !story.submitter.isEmpty {
                    Button { sheet = .profile(story.submitter) } label: {
                        HStack(spacing: 5) {
                            UserAvatarView(username: story.submitter, size: 20)
                            Text("by ~" + story.submitter)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Submitted by \(story.submitter)")
                }
                Spacer()
                voteButton(score: container.score(for: story), voted: container.upvotedStoryIDs.contains(story.id)) {
                    try await container.toggleStoryVote(story)
                }
                replyButton(nil)
            }
            .foregroundStyle(theme.inkSecondary)
            if !model.descriptionBlocks.isEmpty {
                CommentBlocksView(blocks: model.descriptionBlocks)
                    .environment(\.openURL, articleAction)
            }
        }
        .font(theme.body(16))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surfaceCard, in: RoundedRectangle(cornerRadius: 11))
        .padding(.bottom, 12)
    }

    private func commentRow(_ comment: Comment) -> some View {
        let depth = min(max(0, comment.depth), 6)
        let collapsed = model.collapsed.contains(comment.id)
        let replyCount = collapsed ? model.hiddenReplyCount(for: comment.id) : 0
        return HStack(alignment: .top, spacing: 0) {
            ForEach(0..<depth, id: \.self) { level in
                Capsule().fill(theme.depthRailColor(for: level == depth - 1 ? comment.depth : level + 1))
                    .frame(width: 2.5)
                    .frame(width: 12, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        author(comment, replyCount: replyCount)
                        commentActions(comment)
                    }
                    VStack(alignment: .leading) {
                        author(comment, replyCount: replyCount)
                        commentActions(comment)
                    }
                }
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { model.toggle(comment.id) }
                        .accessibilityHidden(true)
                }
                .buttonStyle(.plain)
                .font(theme.body(13))
                .foregroundStyle(theme.inkSecondary)
                if !collapsed {
                    if comment.isDeleted || comment.isModerated {
                        Text(comment.isDeleted ? "Deleted" : "Moderated")
                            .font(theme.body(16, italic: true))
                    } else {
                        CommentBlocksView(blocks: model.blocks[comment.id] ?? [])
                            .environment(\.openURL, articleAction)
                    }
                }
            }
        }
        .padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: collapsed ? "Expand thread" : "Collapse thread") { model.toggle(comment.id) }
        .contextMenu {
            commentMenu(comment)
        }
    }

    @ViewBuilder
    private func commentMenu(_ comment: Comment) -> some View {
        if let url = permalink(for: comment) {
            ContentModerationActions(author: comment.isDeleted || comment.isModerated ? "" : comment.author, permalink: url)
        }
    }

    private func permalink(for comment: Comment) -> URL? {
        var components = URLComponents(url: model.story.commentsURL, resolvingAgainstBaseURL: false)
        components?.fragment = "c_" + comment.shortID
        return components?.url
    }

    private func author(_ comment: Comment, replyCount: Int) -> some View {
        let authorDisabled = comment.author.isEmpty || comment.isDeleted || comment.isModerated
        return VStack(alignment: .leading, spacing: 2) {
            Button { sheet = .profile(comment.author) } label: {
                HStack(spacing: 5) {
                    if !authorDisabled { UserAvatarView(username: comment.author, size: 22) }
                    Text(comment.author)
                    if !authorDisabled && !model.story.submitter.isEmpty &&
                        comment.author.lowercased() == model.story.submitter.lowercased() {
                        Text("OP").font(theme.mono(11)).foregroundStyle(theme.accent)
                            .padding(.horizontal, 4).padding(.vertical, 2)
                            .overlay { Capsule().strokeBorder(theme.accent) }
                            .accessibilityLabel("Original poster")
                    }
                }
                .contentShape(Rectangle())
            }
            .disabled(authorDisabled)
            .allowsHitTesting(!authorDisabled)
            .font(theme.body(16, weight: .medium))
            HStack {
                Text(RelativeAgeFormatter.string(from: comment.createdAt))
                    .allowsHitTesting(false)
                if model.collapsed.contains(comment.id) {
                    Button {
                        model.toggle(comment.id)
                    } label: {
                        Text(replyCount == 0 ? "▸ collapsed" : "▸ \(replyCount) \(replyCount == 1 ? "reply" : "replies")")
                            .foregroundStyle(theme.inkSecondary)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .frame(minHeight: 32)
                            .background(theme.surfaceCard, in: Capsule())
                            .overlay { Capsule().strokeBorder(theme.ruleStrong) }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(replyCount == 0 ? "Expand thread" : "Expand thread, \(replyCount) \(replyCount == 1 ? "reply" : "replies")")
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func commentActions(_ comment: Comment) -> some View {
        HStack(spacing: 0) {
            if !comment.isDeleted && !comment.isModerated {
                voteButton(score: container.score(for: comment), voted: container.upvotedCommentIDs.contains(comment.id)) {
                    try await container.toggleCommentVote(comment)
                }
                replyButton(comment)
            }
            Menu {
                commentMenu(comment)
            } label: {
                Label("Comment actions", systemImage: "ellipsis").labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
            }
        }
    }

}

struct CommentBlocksView: View {
    @Environment(\.loopstersTheme) private var theme
    let blocks: [CommentBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let spans):
                    Text(inline(spans))
                case .blockquote(let spans):
                    HStack(spacing: 10) {
                        Rectangle().fill(theme.ruleStrong).frame(width: 2)
                        Text(inline(spans, italic: true))
                    }
                case .codeBlock(let code):
                    ScrollView(.horizontal) {
                        Text(verbatim: code).font(theme.mono(12.5)).padding(10)
                    }
                    .background(theme.surfaceCard, in: RoundedRectangle(cornerRadius: 6))
                case .listItem(let ordered, let index, let spans):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ordered ? "\(index)." : "•").monospacedDigit()
                        Text(inline(spans))
                    }
                }
            }
        }
        .font(theme.body(17))
        .lineSpacing(3)
        .textSelection(.enabled)
    }

    private func inline(_ spans: [InlineSpan], italic: Bool = false) -> AttributedString {
        spans.reduce(into: AttributedString()) { result, span in
            var piece: AttributedString
            switch span {
            case .text(let value): piece = AttributedString(value)
            case .emphasis(let value):
                piece = AttributedString(value)
                piece.font = theme.body(17, italic: true)
            case .strong(let value):
                piece = AttributedString(value)
                piece.font = theme.body(17, weight: .bold, italic: italic)
            case .code(let value):
                piece = AttributedString(value)
                piece.font = theme.mono(12.5)
                piece.backgroundColor = theme.surfaceCard
            case .link(let text, let url):
                piece = AttributedString(text)
                piece.link = url
                piece.foregroundColor = theme.accent
                piece.underlineStyle = .single
            }
            if piece.font == nil { piece.font = theme.body(17, italic: italic) }
            result.append(piece)
        }
    }
}
