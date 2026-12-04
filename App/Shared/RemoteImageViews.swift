import ImageIO
import LoopstersData
import LoopstersDesign
import LoopstersDomain
import SwiftUI

struct SiteIconView: View {
    let url: URL?
    let size: CGFloat
    var dimmed: Bool = false

    var body: some View {
        FramedImage(
            url: url,
            size: size,
            shape: RoundedRectangle(cornerRadius: size / 5, style: .continuous),
            contentMode: .fit
        ) {
            await SiteIconLoader.shared.image(for: $0)
        } fallback: {
            if let host = url?.host(percentEncoded: false) {
                Text(String(host.lowercased().trimmingPrefix("www.").prefix(1)).uppercased())
            } else {
                Image(systemName: "text.bubble").font(.system(size: size * 0.45))
            }
        }
        .opacity(dimmed ? 0.55 : 1)
    }
}

struct UserAvatarView: View {
    let username: String
    var avatarURL: URL? = nil
    let size: CGFloat

    var body: some View {
        FramedImage(
            url: LobstersAvatarURL.firstPartyURL(avatarURL) ?? LobstersAvatarURL.url(for: username),
            size: size,
            shape: Circle(),
            contentMode: .fill
        ) {
            await AvatarLoader.shared.image(for: $0)
        } fallback: {
            Text(String(username.prefix(1)).uppercased())
        }
    }
}

private struct FramedImage<Frame: InsettableShape, Fallback: View>: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    let url: URL?
    let size: CGFloat
    let shape: Frame
    let contentMode: ContentMode
    let load: @Sendable (URL) async -> Data?
    @ViewBuilder let fallback: () -> Fallback
    @State private var image: CGImage?
    @State private var loadedURL: URL?

    var body: some View {
        ZStack {
            theme.surfaceCard
            if loadedURL == url, let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                fallback()
                    .font(LoopstersTheme(fontFamily: theme.fontFamily).body(size * 0.55, weight: .semibold))
                    .dynamicTypeSize(.medium)
                    .minimumScaleFactor(0.3)
                    .foregroundStyle(theme.inkSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(theme.rule, lineWidth: 1 / displayScale) }
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url, let data = await load(url), !Task.isCancelled else { return }
            let decoded = await Task.detached(priority: .userInitiated) {
                Self.decodeThumbnail(data)
            }.value
            guard !Task.isCancelled, let decoded else { return }
            image = decoded
            loadedURL = url
        }
    }

    private nonisolated static func decodeThumbnail(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 144
        ] as CFDictionary)
    }
}
