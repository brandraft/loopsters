import LoopstersDesign
import LoopstersDomain
import SwiftUI

struct SearchSheetView: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container
    @AppStorage("recentStorySearches") private var recentData = Data()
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
    let selectTag: (String) -> Void
    let selectDomain: (String) -> Void

    private var recent: [String] {
        (try? JSONDecoder().decode([String].self, from: recentData)) ?? []
    }

    var body: some View {
        let visibleResults = container.visibleStories(results)
        NavigationStack {
            List {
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
                    if submitted.isEmpty && recent.isEmpty {
                        ContentUnavailableView("Search Lobsters stories", systemImage: "magnifyingglass")
                    } else if loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if let error {
                        Text(error)
                        Button("Retry", action: requestPage).buttonStyle(.bordered)
                    } else if hasMore {
                        Button("Load more", action: requestPage).buttonStyle(.bordered)
                    } else if !submitted.isEmpty && visibleResults.isEmpty {
                        ContentUnavailableView.search(text: submitted)
                    }
                }
                .listRowBackground(theme.paper)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.paper)
            .navigationTitle("Search stories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .searchable(text: $input, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Lobsters")
            .onSubmit(of: .search) { submit(input) }
            .onChange(of: input) { _, value in
                if value.isEmpty {
                    requestID = nil
                    submitted = ""
                    results = []
                    loading = false
                    hasMore = false
                    error = nil
                }
            }
            .task(id: requestID) {
                guard loading, let id = requestID else { return }
                do {
                    let requestedAt = ContinuousClock.now
                    let hits = try await container.apiClient.searchStories(query: submitted, page: page)
                    guard !Task.isCancelled, id == requestID else { return }
                    container.acceptScores(for: hits, requestedAt: requestedAt)
                    var known = Set(results.map(\.id))
                    let fresh = hits.filter { known.insert($0.id).inserted }
                    results.append(contentsOf: fresh)
                    hasMore = hits.count >= 20 && !fresh.isEmpty
                    page += 1
                } catch {
                    guard !Task.isCancelled, id == requestID else { return }
                    self.error = error.localizedDescription
                }
                loading = false
            }
            .articleBrowser($article, reader: container.openInReaderMode)
        }
    }

    private func submit(_ value: String) {
        let term = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        input = term
        submitted = term
        let history = [term] + recent.filter { $0.caseInsensitiveCompare(term) != .orderedSame }.prefix(7)
        if let data = try? JSONEncoder().encode(history) { recentData = data }
        results = []
        page = 1
        requestPage()
    }

    private func requestPage() {
        loading = true
        error = nil
        requestID = UUID()
    }
}
