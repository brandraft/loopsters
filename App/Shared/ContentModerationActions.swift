import SwiftUI

struct ContentModerationActions: View {
    @Environment(AppContainer.self) private var container
    @Environment(\.openURL) private var openURL
    let author: String
    let permalink: URL

    var body: some View {
        if !author.isEmpty, author.lowercased() != container.authSession?.username.lowercased() {
            let muted = container.mutedUsers.contains { $0.lowercased() == author.lowercased() }
            Button(
                (muted ? "Unmute ~" : "Mute ~") + author,
                systemImage: muted ? "speaker.wave.2" : "speaker.slash"
            ) {
                container.toggleMuteUser(author)
            }
        }
        Menu("Report", systemImage: "flag") {
            Button("Report content", systemImage: "envelope") {
                openURL(reportURL) { accepted in
                    if !accepted, let fallback = URL(string: "https://brandraft.dev") {
                        openURL(fallback)
                    }
                }
            }
            Link("Report on lobste.rs", destination: permalink)
        }
    }

    private var reportURL: URL {
        URL(string: "mailto:hi@brandraft.dev")!.appending(queryItems: [
            URLQueryItem(name: "subject", value: "Content report"),
            URLQueryItem(name: "body", value: "Content: " + permalink.absoluteString + "\n\nReason for reporting: ")
        ])
    }
}
