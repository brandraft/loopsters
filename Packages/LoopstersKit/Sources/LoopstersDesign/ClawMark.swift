import SwiftUI

public struct ClawShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 38.2, rect.height / 61.8)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + x * scale, y: rect.midY + y * scale)
        }

        var path = Path()
        path.move(to: point(1.5, -30.9))
        path.addCurve(to: point(-14.8, 22.4), control1: point(-18.5, -24.5), control2: point(-25.2, 1.8))
        path.addCurve(to: point(14.8, 22.4), control1: point(-7.4, 33.4), control2: point(7.4, 33.4))
        path.addCurve(to: point(11.2, -22.5), control1: point(22.2, 11.2), control2: point(20.4, -7.5))
        path.addCurve(to: point(0, 5.5), control1: point(9.2, -9.2), control2: point(5.5, 1.8))
        path.addCurve(to: point(1.5, -30.9), control1: point(-3.8, -3.8), control2: point(-2.8, -17.2))
        path.closeSubpath()
        return path
    }
}

public struct ClawFramedMark: View {
    @Environment(\.loopstersTheme) private var theme
    private let size: CGFloat
    private let showStem: Bool

    public init(size: CGFloat = 120, showStem: Bool = false) {
        self.size = size
        self.showStem = showStem
    }

    public var body: some View {
        let window = size * 0.764
        let height = window * 0.618
        let unit = height / 61.8
        ZStack {
            theme.paper
            ZStack {
                LoopstersPalette.window
                ForEach([CGFloat(0.382), CGFloat(0.618)], id: \.self) { fraction in
                    Rectangle()
                        .fill(LoopstersPalette.windowHairline)
                        .frame(height: size * 0.007)
                        .position(x: window / 2, y: window * fraction)
                }
                ZStack {
                    if showStem {
                        Path { path in
                            path.move(to: CGPoint(x: window / 2, y: window / 2 + 30.8 * unit))
                            path.addLine(to: CGPoint(x: window / 2 + 3.4 * unit, y: window / 2 + 49.5 * unit))
                        }
                        .stroke(LoopstersPalette.clawStem, style: StrokeStyle(lineWidth: 1.35 * unit, lineCap: .round))
                    }
                    ClawShape()
                        .fill(LoopstersPalette.claw)
                        .frame(width: height / 1.618, height: height)
                }
                .rotationEffect(.degrees(11))
            }
            .frame(width: window, height: window)
            .clipped()
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
