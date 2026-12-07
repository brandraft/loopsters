import Foundation
import SwiftUI

public enum LoopstersTypography {
    public static func display(_ size: CGFloat, italic: Bool = false) -> Font {
        .custom(italic ? "InstrumentSerif-Italic" : "InstrumentSerif-Regular", size: size, relativeTo: .title)
    }

    public static func body(_ size: CGFloat, weight: Font.Weight = .regular, italic: Bool = false) -> Font {
        // The bundled variable fonts include the optical size in their PostScript names.
        .custom(italic ? "Newsreader16pt-Italic" : "Newsreader16pt-Regular", size: size, relativeTo: .body)
            .weight(weight)
    }

    public static func mono(_ size: CGFloat) -> Font {
        .custom("IBMPlexMono-Regular", size: size, relativeTo: .body)
    }
}

extension LoopstersTheme {
    private static let minimumFontSize: CGFloat = 11

    func effectiveBodySize(for base: CGFloat) -> CGFloat {
        let opticalScale: CGFloat = fontFamily == .system ? 0.90 : 1
        return max(Self.minimumFontSize, (base + textSize.delta) * opticalScale)
    }

    func effectiveMonoSize(for base: CGFloat) -> CGFloat {
        max(Self.minimumFontSize, base + textSize.delta)
    }

    func effectiveDisplaySize(for base: CGFloat) -> CGFloat {
        fontFamily == .serif ? max(Self.minimumFontSize, base + textSize.delta) : effectiveBodySize(for: base)
    }
}

public extension LoopstersTheme {
    func body(_ base: CGFloat, weight: Font.Weight = .regular, italic: Bool = false) -> Font {
        let size = effectiveBodySize(for: base)
        if fontFamily == .serif { return LoopstersTypography.body(size, weight: weight, italic: italic) }
        let font: Font
        if #available(macOS 26, *) {
            font = .system(.body, weight: weight).scaled(by: size / 17)
        } else {
            font = .system(size: size, weight: weight)
        }
        return italic ? font.italic() : font
    }

    func mono(_ base: CGFloat) -> Font {
        LoopstersTypography.mono(effectiveMonoSize(for: base))
    }

    func display(_ base: CGFloat, italic: Bool = false) -> Font {
        fontFamily == .serif ? LoopstersTypography.display(effectiveDisplaySize(for: base), italic: italic) : body(base, italic: italic)
    }
}
