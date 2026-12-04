import LoopstersDesign
import SwiftUI

struct WelcomeView: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let enter: () -> Void

    var body: some View {
        GeometryReader { geo in
            if geo.size.height >= 520 && !dynamicTypeSize.isAccessibilitySize {
                let markSize = min(132, geo.size.height * 0.15)
                ZStack {
                    ClawFramedMark(size: markSize, showStem: false)
                        .accessibilityHidden(true)
                        .position(x: geo.size.width / 2, y: geo.size.height * 0.382)
                    Text("loopsters")
                        .font(theme.display(38))
                        .position(x: geo.size.width / 2, y: geo.size.height * 0.500)
                    enterButton(width: min(360, geo.size.width * 7 / 9))
                        .position(x: geo.size.width / 2, y: geo.size.height * 8 / 9)
                }
            } else {
                let markSize = min(geo.size.width * 0.34, geo.size.height * 0.24, 132)
                ScrollView {
                    VStack(spacing: 20) {
                        ClawFramedMark(size: markSize, showStem: false)
                            .accessibilityHidden(true)
                        Text("loopsters")
                            .font(theme.display(38))
                        enterButton(width: min(360, geo.size.width * 7 / 9))
                    }
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(theme.paper.ignoresSafeArea())
    }

    private func enterButton(width: CGFloat) -> some View {
        Button(action: enter) {
            Text("Enter")
                .font(theme.body(19, weight: .medium))
                .padding(.vertical, 10)
                .frame(maxWidth: width, minHeight: 50)
                .foregroundStyle(theme.paper)
                .background(theme.ink, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
