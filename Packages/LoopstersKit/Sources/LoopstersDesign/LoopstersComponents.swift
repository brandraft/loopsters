import SwiftUI

public enum LoopstersMotion {
    public static let reducedFadeDuration: Double = 0.20
    public static let standardTransition: Animation = .easeInOut(duration: 0.25)
}

public struct TagPillView: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    private let tag: String
    private let isSelected: Bool

    private let isDimmed: Bool

    public init(_ tag: String, isSelected: Bool = false, isDimmed: Bool = false) {
        self.isDimmed = isDimmed
        self.tag = tag
        self.isSelected = isSelected
    }

    public var body: some View {
        Text(verbatim: tag)
            .font(theme.body(14))
            .foregroundStyle(isSelected ? theme.paper : (isDimmed ? theme.inkTertiary : theme.ink))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(isSelected ? theme.ink : Color.clear, in: Capsule())
            .overlay {
                Capsule().strokeBorder(theme.rule, lineWidth: 1 / displayScale)
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

public struct FramedSegmentedControl<Selection: Hashable & Identifiable>: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumb
    @Binding private var selection: Selection
    private let items: [Selection]
    private let title: (Selection) -> String

    public init(items: [Selection], selection: Binding<Selection>, title: @escaping (Selection) -> String) {
        self.items = items
        self._selection = selection
        self.title = title
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                Button {
                    selection = item
                } label: {
                    Text(verbatim: title(item))
                        .font(theme.body(16))
                        .foregroundStyle(item == selection ? theme.ink : theme.inkSecondary)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if item == selection {
                                let capsule = Capsule()
                                    .fill(theme.paper)
                                    .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
                                if reduceMotion {
                                    capsule.transition(.opacity)
                                } else {
                                    capsule.matchedGeometryEffect(id: "thumb", in: thumb)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == selection ? .isSelected : [])
            }
        }
        .padding(3)
        .background(theme.surfaceCard, in: Capsule())
        .animation(reduceMotion ? .linear(duration: LoopstersMotion.reducedFadeDuration)
                   : LoopstersMotion.standardTransition, value: selection)
    }
}

public struct HairlineRule: View {
    @Environment(\.loopstersTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    public init() {}

    public var body: some View {
        Rectangle()
            .fill(theme.rule)
            .frame(height: 1 / displayScale)
            .accessibilityHidden(true)
    }
}
