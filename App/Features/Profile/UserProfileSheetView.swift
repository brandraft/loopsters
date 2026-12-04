import LoopstersDesign
import LoopstersDomain
import SwiftUI

struct UserProfileSheetView: View {
    @Environment(\.loopstersTheme) private var theme
    let username: String
    @Environment(AppContainer.self) private var container
    @Environment(\.dismiss) private var dismiss
    @State private var user: LobstersUser?
    @State private var errorMessage: String?
    @State private var article: ArticleLink?
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        UserAvatarView(username: username, avatarURL: user?.avatarURL, size: 48)
                        Text("~" + username).font(theme.display(32))
                    }
                    if let user {
                        LabeledContent("Joined", value: user.createdAt.formatted(date: .abbreviated, time: .omitted))
                        if let inviter = user.invitedBy { LabeledContent("Invited by", value: "~" + inviter) }
                        if !user.about.isEmpty { CommentBlocksView(blocks: container.htmlParser.parse(user.about)) }
                        if let name = user.githubUsername, !name.isEmpty {
                            externalLink("GitHub", url: URL(string: "https://github.com")!.appendingPathComponent(name))
                        }
                        if let handle = user.mastodonUsername, let url = mastodonURL(handle) {
                            externalLink("Mastodon", url: url)
                        }
                    } else if let errorMessage {
                        Text(errorMessage)
                        Button("Retry") { attempt += 1 }.buttonStyle(.bordered)
                    } else {
                        ProgressView()
                    }
                }
                .listRowBackground(theme.surfaceCard)
                if container.authSession?.username.lowercased() != username.lowercased() {
                    Section {
                        let muted = container.mutedUsers.contains { $0.lowercased() == username.lowercased() }
                        Button(muted ? "Unmute user" : "Mute user") { container.toggleMuteUser(username) }
                    }
                    .listRowBackground(theme.surfaceCard)
                }
            }
            .font(theme.body(18))
            .scrollContentBackground(.hidden)
            .background(theme.paper)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .environment(\.openURL, OpenURLAction { url in
                guard let link = ArticleLink(url) else { return .discarded }
                article = link
                return .handled
            })
            .articleBrowser($article, reader: container.openInReaderMode)
            .task(id: "\(username)-\(attempt)") {
                errorMessage = nil
                user = nil
                do {
                    let result = try await container.apiClient.fetchUser(username: username)
                    try Task.checkCancellation()
                    user = result
                }
                catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
            }
        }
    }

    private func externalLink(_ title: String, url: URL) -> some View {
        Link(destination: url) { HStack { Text(title); Spacer(); Image(systemName: "arrow.up.right") } }
    }

    private func mastodonURL(_ value: String) -> URL? {
        if let url = URL(string: value), url.scheme == "https", url.host() != nil { return url }
        let parts = value.trimmingPrefix("@").split(separator: "@")
        guard parts.count == 2 else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = String(parts[1])
        components.path = "/@" + parts[0]
        return components.url
    }
}
