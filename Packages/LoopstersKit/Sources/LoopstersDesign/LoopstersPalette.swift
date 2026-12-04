import LoopstersDomain
import SwiftUI

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

public enum LoopstersPalette {
    public static let paper = adaptive(0xF5F1E8, 0x161513)
    public static let paperSecondary = adaptive(0xEAE4D8, 0x22201C)
    public static let surfaceCard = adaptive(0xEFEAE0, 0x1E1C19)
    public static let segTrack = adaptive(0xEAE4D8, 0x1E1C19)
    public static let segThumb = adaptive(0xF5F1E8, 0x322E29)
    public static let controlTint: Color = adaptive(0x1F1E1C, 0x4A453E)
    public static let toggleTint: Color = adaptive(0x1F1E1C, 0xA69F95)
    public static let ink = adaptive(0x1F1E1C, 0xECE7DE)
    public static let inkSecondary = adaptive(0x57534C, 0xA69F95)
    public static let inkTertiary = adaptive(0x736E66, 0x878077)
    public static let rule = adaptive(0x1F1E1C, 0xECE7DE, lightAlpha: 0.12, darkAlpha: 0.13)
    public static let ruleStrong = adaptive(0x1F1E1C, 0xECE7DE, lightAlpha: 0.24, darkAlpha: 0.26)
    public static let window = adaptive(0xC7D8D6, 0x1E2D2F)
    public static let claw = adaptive(0xC85636, 0xE87654)
    public static let windowHairline = adaptive(0xFFFFFF, 0xECE7DE, lightAlpha: 0.52, darkAlpha: 0.14)
    public static let clawStem = adaptive(0x1F1E1C, 0xECE7DE, lightAlpha: 0.55, darkAlpha: 0.45)

    fileprivate static func adaptive(
        _ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1
    ) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let rgb = isDark ? dark : light
            return UIColor(red: channel(rgb >> 16), green: channel(rgb >> 8),
                           blue: channel(rgb), alpha: isDark ? darkAlpha : lightAlpha)
        })
        #else
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(srgbRed: channel(rgb >> 16), green: channel(rgb >> 8),
                           blue: channel(rgb), alpha: isDark ? darkAlpha : lightAlpha)
        })
        #endif
    }

    private static func channel(_ value: UInt32) -> CGFloat {
        CGFloat(value & 0xFF) / 255
    }
}

public struct LoopstersTheme: Sendable, Equatable {
    public var colorPalette: ColorPalette
    public var accentPalette: AccentPalette
    public var fontFamily: ReadingFontFamily
    public var textSize: ReadingTextSize

    public init(colorPalette: ColorPalette = .paper, accentPalette: AccentPalette = .monochrome,
                fontFamily: ReadingFontFamily = .serif, textSize: ReadingTextSize = .standard) {
        self.colorPalette = colorPalette
        self.accentPalette = accentPalette
        self.fontFamily = fontFamily
        self.textSize = textSize
    }

    public var paper: Color {
        switch colorPalette {
        case .paper: LoopstersPalette.paper
        case .pure: LoopstersPalette.adaptive(0xFFFFFF, 0x000000)
        case .sepia: LoopstersPalette.adaptive(0xF4ECD8, 0x1B1714)
        case .seaGlass: LoopstersPalette.adaptive(0xEFF4F3, 0x131B1C)
        case .slate: LoopstersPalette.adaptive(0xF2F4F8, 0x141923)
        }
    }

    public var surfaceCard: Color {
        switch colorPalette {
        case .paper: LoopstersPalette.surfaceCard
        case .pure: LoopstersPalette.adaptive(0xF4F4F6, 0x141416)
        case .sepia: LoopstersPalette.adaptive(0xEAE0C8, 0x241F1A)
        case .seaGlass: LoopstersPalette.adaptive(0xE3ECEA, 0x1C2729)
        case .slate: LoopstersPalette.adaptive(0xE6EAF2, 0x1D2432)
        }
    }

    public var ink: Color {
        switch colorPalette {
        case .paper: LoopstersPalette.ink
        case .pure: LoopstersPalette.adaptive(0x111111, 0xF2F2F5)
        case .sepia: LoopstersPalette.adaptive(0x2B2219, 0xEDE4D5)
        case .seaGlass: LoopstersPalette.adaptive(0x172426, 0xE5EFEF)
        case .slate: LoopstersPalette.adaptive(0x19202C, 0xE6ECF5)
        }
    }

    public var inkSecondary: Color { ink.opacity(0.82) }
    public var inkTertiary: Color { ink.opacity(0.72) }
    public var rule: Color { ink.opacity(0.14) }
    public var ruleStrong: Color { ink.opacity(0.26) }

    public func depthRailColor(for depth: Int) -> Color {
        let colors: [(UInt32, UInt32)] = [(0xAD6150, 0xD89783), (0x477A78, 0x86B8B5),
                                          (0x536A8D, 0x96AACA), (0x547455, 0x9AB59A),
                                          (0x856D3F, 0xC9AF7F)]
        let (light, dark) = colors[(max(1, depth) - 1) % colors.count]
        return LoopstersPalette.adaptive(light, dark).opacity(0.68)
    }

    public var accentTint: Color {
        switch accentPalette {
        case .monochrome: ink
        case .coral: LoopstersPalette.claw
        case .seaGlass: LoopstersPalette.adaptive(0x2A6F73, 0x6BB7BA)
        case .slate: LoopstersPalette.adaptive(0x3B5B8C, 0x7EA4DC)
        case .sage: LoopstersPalette.adaptive(0x3D6B4F, 0x7DB894)
        }
    }

    public var accent: Color {
        // Darken these foregrounds to keep text above 4.5:1 on the card as well as the page.
        switch (accentPalette, colorPalette) {
        case (.coral, _): LoopstersPalette.adaptive(0xA84127, 0xE87654)
        case (.seaGlass, .sepia): LoopstersPalette.adaptive(0x296C70, 0x6BB7BA)
        default: accentTint
        }
    }

    public var toggleTint: Color { accentPalette == .monochrome ? LoopstersPalette.toggleTint : accentTint }

    public var swipeTint: Color {
        switch accentPalette {
        case .monochrome: LoopstersPalette.controlTint
        case .coral: LoopstersPalette.adaptive(0xA84127, 0xA84127)
        case .seaGlass: LoopstersPalette.adaptive(0x2A6F73, 0x2A6F73)
        case .slate: LoopstersPalette.adaptive(0x3B5B8C, 0x3B5B8C)
        case .sage: LoopstersPalette.adaptive(0x3D6B4F, 0x3D6B4F)
        }
    }
}

public extension EnvironmentValues {
    @Entry var loopstersTheme = LoopstersTheme()
}
