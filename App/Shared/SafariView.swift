import SafariServices
import SwiftUI

struct ArticleLink: Identifiable, Equatable {
    let url: URL
    var id: URL { url }

    init?(_ url: URL?) {
        guard let url, let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host() != nil else { return nil }
        self.url = url
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL

    var entersReaderIfAvailable = false

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = entersReaderIfAvailable
        return SFSafariViewController(url: url, configuration: config)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

extension View {
    func articleBrowser(_ link: Binding<ArticleLink?>, reader: Bool) -> some View {
        modifier(ArticleBrowser(link: link, reader: reader))
    }
}

private struct ArticleBrowser: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var link: ArticleLink?
    let reader: Bool
    @State private var presentedFullScreen: ArticleLink?
    @State private var presentedSheet: ArticleLink?

    func body(content: Content) -> some View {
        content
            .onChange(of: link) { _, newValue in
                guard let newValue else {
                    presentedFullScreen = nil
                    presentedSheet = nil
                    return
                }
                if sizeClass == .regular {
                    presentedFullScreen = newValue
                } else {
                    presentedSheet = newValue
                }
            }
            .fullScreenCover(item: $presentedFullScreen, onDismiss: { link = nil }) { item in
                SafariView(url: item.url, entersReaderIfAvailable: reader)
                    .ignoresSafeArea()
            }
            .sheet(item: $presentedSheet, onDismiss: { link = nil }) { item in
                SafariView(url: item.url, entersReaderIfAvailable: reader)
            }
    }
}
