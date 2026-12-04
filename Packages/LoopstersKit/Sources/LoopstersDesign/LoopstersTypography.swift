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

public extension LoopstersTheme {
    func body(_ base: CGFloat, weight: Font.Weight = .regular, italic: Bool = false) -> Font {
        let size = base + textSize.delta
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
        LoopstersTypography.mono(base + textSize.delta)
    }

    func display(_ base: CGFloat, italic: Bool = false) -> Font {
        fontFamily == .serif ? LoopstersTypography.display(base + textSize.delta, italic: italic) : body(base, italic: italic)
    }
}
