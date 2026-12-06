import LoopstersData
import LoopstersDesign
import LoopstersDomain
import SwiftUI

struct SearchSheetView: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @AppStorage("recentStorySearches") private var recentData = Data()
    @State private var scope: SearchScope = .stories
    @State private var order: SearchOrder = .relevance
    @State private var titlesOnly = false
    @FocusState private var searchFocused: Bool
    @State private var comments: [SearchComment] = []
    @State private var input = ""
    @State private var submitted = ""
    @State private var page = 1
    @State private var requestID: UUID?
    @State private var results: [Story] = []
    @State private var loading = false
    @State private var hasMore = false
    @State private var error: String?
    @State private var article: ArticleLink?
    let openStory: (Story) -> Void
    let openComment: (SearchComment) -> Void
    let selectTag: (String) -> Void
    let selectDomain: (String) -> Void

    private var recent: [String] {
        (try? JSONDecoder().decode([String].self, from: recentData)) ?? []
    }

    var body: some View {
        let visibleResults = container.visibleStories(results)
        let muted = Set(container.mutedUsers.map { $0.lowercased() })
        let visibleComments = comments.filter {
            !muted.contains($0.author.lowercased()) && !container.hiddenStoryIDs.contains($0.storyShortID)
        }
        let id = requestID
        NavigationStack {
            List {
                searchOptions
                if submitted.isEmpty && !recent.isEmpty {
                    Section {
                        ForEach(recent, id: \.self) { term in
                            Button(term) { submit(term) }
                        }
                        .onDelete { offsets in
                            var updated = recent
                            updated.remove(atOffsets: offsets)
                            if let data = try? JSONEncoder().encode(updated) { recentData = data }
                        }
                        .listRowBackground(theme.paper)
                    } header: {
                        HStack {
                            Text("Recent searches")
                            Spacer()
                            Button("Clear") { recentData = Data() }
                                .font(theme.body(14))
                        }
                    }
                }
                if submitted.isEmpty { syntaxTips }
                ForEach(visibleComments) { comment in
                    commentRow(comment)
                }
                ForEach(visibleResults) { story in
                    StoryRowView(story: story, score: container.score(for: story),
                                 dimmed: container.dimReadStories && container.readIDs.contains(story.id),
                                 showSiteIcons: container.showSiteIcons,
                                 titleOpensArticle: container.storyTapAction == .article && ArticleLink(story.url) != nil,
                                 openStory: { dismiss(); openStory(story) },
                                 selectTag: { dismiss(); selectTag($0) },
                                 openLink: {
                                     if let link = ArticleLink(story.url) {
                                         article = link
                                         Task { await container.markRead(story.id) }
                                     }
                                 })
                        .listRowSeparator(.hidden)
                        .listRowBackground(theme.paper)
                        .contextMenu {
                            ContentModerationActions(author: story.submitter, permalink: story.commentsURL)
                            if let domain = story.displayDomain {
                                Button("More from " + domain, systemImage: "globe") { dismiss(); selectDomain(domain) }
                            }
                        }
                }
                Group {
                    if loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if let error {
                        Text(error)
                        Button("Retry", action: requestPage).buttonStyle(.bordered)
                    } else if hasMore {
                        Button("Load more", action: requestPage).buttonStyle(.bordered)
                    } else if !submitted.isEmpty && visibleResults.isEmpty && visibleComments.isEmpty {
                        ContentUnavailableView.search(text: submitted)
                    }
                }
                .listRowBackground(theme.paper)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.paper)
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .searchable(text: $input, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Lobsters")
            .searchFocused($searchFocused)
            .onChange(of: scope) { restart() }
            .onChange(of: order) { restart() }
            .onChange(of: titlesOnly) { restart() }
            .onSubmit(of: .search) { submit(input) }
            .onChange(of: input) { _, value in
                if value.isEmpty {
                    requestID = nil
                    submitted = ""
                    comments = []
                    results = []
                    loading = false
                    hasMore = false
                    error = nil
                }
            }
            .task(id: id) {
                if let id { await loadPage(id) }
            }
            .articleBrowser($article, reader: container.openInReaderMode)
        }
    }

    private var searchOptions: some View {
        VStack(alignment: .leading, spacing: 10) {
            FramedSegmentedControl(items: SearchScope.allCases, selection: $scope) { $0.title }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    sortMenu
                    if scope == .stories { titlesOnlyButton }
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 6) {
                    sortMenu
                    if scope == .stories { titlesOnlyButton }
                }
            }
        }
        .padding(.top, 4)
        .listRowBackground(theme.paper)
        .listRowSeparator(.hidden)
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $order) {
                ForEach(SearchOrder.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.caption)
                    .accessibilityHidden(true)
                Text(order.title)
                    .font(theme.body(14))
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .overlay {
                Capsule().strokeBorder(theme.rule, lineWidth: 1 / displayScale)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Sort by, \(order.title)")
    }

    private var titlesOnlyButton: some View {
        Button {
            titlesOnly.toggle()
        } label: {
            TagPillView("Titles only", isSelected: titlesOnly)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(titlesOnly ? .isSelected : [])
        .accessibilityHint("Limits search to story titles")
    }

    private var syntaxTips: some View {
        let examples = scope == .stories
            ? ["\"exact phrase\"", "title:zig", "domain:example.com", "tag:rust", "submitter:alice"]
            : ["\"exact phrase\"", "commenter:alice"]
        return Section("Search syntax") {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(examples, id: \.self) { example in
                        Button {
                            input = example
                            searchFocused = true
                        } label: {
                            TagPillView(example)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Fills the search field")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .listRowSeparator(.hidden)
        }
        .listRowBackground(theme.paper)
    }

    private func commentRow(_ comment: SearchComment) -> some View {
        Button {
            dismiss()
            openComment(comment)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        commentMetaView(comment)
                        Spacer()
                        if let score = comment.score { commentScoreView(score) }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        commentMetaView(comment)
                        if let score = comment.score { commentScoreView(score) }
                    }
                }
                Text(comment.snippet)
                    .font(theme.body(17))
                    .foregroundStyle(theme.ink)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                Text("on \(comment.storyTitle)")
                    .font(theme.body(14, weight: .medium))
                    .foregroundStyle(theme.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HairlineRule()
                    .padding(.top, 4)
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(theme.paper)
        .listRowSeparator(.hidden)
        .contextMenu {
            ContentModerationActions(author: comment.author, permalink: comment.commentsURL)
        }
    }

    private func commentMetaView(_ comment: SearchComment) -> some View {
        Text(commentMeta(comment))
            .font(theme.mono(13))
            .foregroundStyle(theme.inkSecondary)
            .multilineTextAlignment(.leading)
    }

    private func commentScoreView(_ score: Int) -> some View {
        Text("▲ \(score)")
            .font(theme.body(14))
            .monospacedDigit()
            .foregroundStyle(theme.inkSecondary)
            .fixedSize()
            .accessibilityLabel("\(score) \(score == 1 ? "point" : "points")")
    }

    private func commentMeta(_ comment: SearchComment) -> String {
        if let createdAt = comment.createdAt {
            return "~\(comment.author) · \(RelativeAgeFormatter.string(from: createdAt))"
        }
        return "~\(comment.author)"
    }

    private func loadPage(_ id: UUID) async {
        guard loading, id == requestID else { return }
        do {
            switch scope {
            case .stories:
                let query = titlesOnly ? SearchQueryFormatter.titlesOnly(submitted) : submitted
                let requestedAt = ContinuousClock.now
                let hits = try await container.apiClient.searchStories(query: query, order: order, page: page)
                guard !Task.isCancelled, id == requestID else { return }
                container.acceptScores(for: hits, requestedAt: requestedAt)
                hasMore = append(hits, to: &results)
            case .comments:
                let hits = try await container.apiClient.searchComments(query: submitted, order: order, page: page)
                guard !Task.isCancelled, id == requestID else { return }
                hasMore = append(hits, to: &comments)
            }
            page += 1
        } catch {
            guard !Task.isCancelled, id == requestID else { return }
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func append<T: Identifiable>(_ hits: [T], to results: inout [T]) -> Bool {
        var known = Set(results.map(\.id))
        let fresh = hits.filter { known.insert($0.id).inserted }
        results.append(contentsOf: fresh)
        return hits.count >= 20 && !fresh.isEmpty
    }

    private func submit(_ value: String) {
        let term = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        input = term
        submitted = term
        let history = [term] + recent.filter { $0.caseInsensitiveCompare(term) != .orderedSame }.prefix(7)
        if let data = try? JSONEncoder().encode(history) { recentData = data }
        restart()
    }

    private func restart() {
        guard !submitted.isEmpty else { return }
        results = []
        comments = []
        hasMore = false
        page = 1
        requestPage()
    }

    private func requestPage() {
        loading = true
        error = nil
        requestID = UUID()
    }
}
